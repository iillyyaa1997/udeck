"""The screen and the pointer over VNC, against a fake client process."""

import json
import os
import socket
import subprocess
import sys
from pathlib import Path

import pytest
from PIL import Image

from udeck_e2e import config, probes, vnc_client
from udeck_e2e.errors import LabError
from udeck_e2e.vnc import (
    PASSWORD_VARIABLE,
    SERVER_VARIABLE,
    Address,
    Frame,
    Screen,
    find_address,
    without_password,
)

PASSWORD = "anchor-basket-cider-dune"
LOOPBACK = Address("127.0.0.1", 62979, PASSWORD)


def done(args, rc=0, out="", err=""):
    return subprocess.CompletedProcess(args, rc, out, err)


class Clock:
    def __init__(self):
        self.now = 0.0

    def __call__(self):
        return self.now

    def sleep(self, seconds):
        self.now += seconds


def frame_json(width=2560, height=1440, uniform=0.002):
    return json.dumps({"width": width, "height": height, "uniform": uniform})


class Client:
    """Stands in for `python -m udeck_e2e.vnc_client`: answers in order, records the calls."""

    def __init__(self, *answers):
        self.answers = list(answers)
        self.calls = []

    def __call__(self, args, **kwargs):
        self.calls.append((args, kwargs))
        answer = self.answers.pop(0) if len(self.answers) > 1 else self.answers[0]
        if isinstance(answer, BaseException):
            raise answer
        rc, out, err = answer
        if args[-2] == "capture":
            Path(args[-1]).write_bytes(b"\x89PNG partial")
        return done(args, rc, out, err)


def screen(client, clock=None):
    clock = clock or Clock()
    return Screen(LOOPBACK, python=Path("/venv/bin/python"), run=client, sleep=clock.sleep, clock=clock)


# --- The address ---------------------------------------------------------------------


def test_the_address_is_read_from_tarts_own_line():
    log = f"VNC server is running at vnc://:{PASSWORD}@127.0.0.1:62979\n"
    assert find_address(log) == LOOPBACK


def test_the_last_address_counts_and_a_log_without_one_has_none():
    log = (
        f"VNC server is running at vnc://:{PASSWORD}@127.0.0.1:62979\n"
        "Error: The number of VMs exceeds the system limit\n"
        "VNC server is running at vnc://:other-words-here-now@127.0.0.1:62990\n"
    )
    assert find_address(log).port == 62990
    assert find_address("guest has stopped the virtual machine\n") is None


def test_the_password_never_shows_in_what_the_lab_prints():
    assert PASSWORD not in repr(LOOPBACK) and PASSWORD not in str(LOOPBACK)


def test_a_screen_on_any_address_but_loopback_is_refused():
    with pytest.raises(LabError, match="127.0.0.1 only"):
        Screen(Address("192.168.100.127", 62979, PASSWORD))


# --- One action, one process ----------------------------------------------------------


def test_the_password_travels_in_the_environment_never_on_the_command_line():
    client = Client((0, "", ""))
    screen(client).move(1280, 0, "to the top edge")
    args, kwargs = client.calls[0]
    assert args == ["/venv/bin/python", "-m", "udeck_e2e.vnc_client", "move", "1280", "0"]
    assert not any(PASSWORD in a for a in args)
    assert kwargs["env"][PASSWORD_VARIABLE] == PASSWORD
    assert kwargs["env"][SERVER_VARIABLE] == "127.0.0.1::62979"
    assert kwargs["timeout"] > 0
    assert kwargs["start_new_session"] is True and kwargs["stdin"] is subprocess.DEVNULL


def test_a_capture_lands_at_its_path_only_when_it_completed(tmp_path):
    good = screen(Client((0, frame_json(), "")))
    assert good.capture(tmp_path / "01-desktop.png", "taking") == Frame(2560, 1440, 0.002)
    assert [p.name for p in tmp_path.iterdir()] == ["01-desktop.png"]

    bad = screen(Client((1, "", "TimeoutError: Timeout while waiting for client response")))
    with pytest.raises(LabError, match="capture failed: TimeoutError"):
        bad.capture(tmp_path / "02-after.png", "taking")
    assert [p.name for p in tmp_path.iterdir()] == ["01-desktop.png"]


def test_a_vnc_action_that_hangs_is_a_lab_error_at_its_deadline():
    hangs = Client(subprocess.TimeoutExpired(["python"], 30))
    with pytest.raises(LabError, match="did not finish in 30s"):
        screen(hangs).move(1, 1, "moving")


def test_an_answer_the_lab_cannot_read_is_a_lab_error(tmp_path):
    with pytest.raises(LabError, match="the VNC client answered"):
        screen(Client((0, "saved", ""))).capture(tmp_path / "x.png", "taking")
    assert list(tmp_path.iterdir()) == []


def test_waiting_for_the_screen_passes_over_blank_boot_small_and_failed_frames(tmp_path):
    clock = Clock()
    client = Client(
        (0, frame_json(1280, 720, uniform=1.0), ""),
        (1, "", "ConnectionRefusedError: Connection was refused"),
        (0, frame_json(uniform=1.0), ""),
        # The Apple boot screen: the right size, drawn, and not the desktop.
        (0, frame_json(uniform=0.998), ""),
        (0, frame_json(1024, 768), ""),
        (0, frame_json(), ""),
    )
    frame = screen(client, clock).wait_for_screen(tmp_path / ".probe.png", "waiting")
    assert frame == Frame(2560, 1440, 0.002)
    assert len(client.calls) == 6 and clock.now == 5
    assert list(tmp_path.iterdir()) == []


def test_a_screen_that_never_gets_drawn_gives_up_saying_what_it_last_saw(tmp_path):
    clock = Clock()
    with pytest.raises(LabError, match="99.8% of it one colour"):
        screen(Client((0, frame_json(uniform=0.998), "")), clock).wait_for_screen(
            tmp_path / ".probe.png", "waiting", seconds=10
        )
    assert clock.now >= 10


def test_waiting_for_the_screen_stops_at_once_when_the_machine_has_gone(tmp_path):
    client = Client((0, frame_json(uniform=1.0), ""))

    def gone(step):
        raise LabError(step, "the machine stopped: 'tart run' was killed by SIGTRAP")

    with pytest.raises(LabError, match="SIGTRAP"):
        screen(client).wait_for_screen(tmp_path / ".probe.png", "waiting", alive=gone)
    assert client.calls == []


# --- The client process -----------------------------------------------------------------


def test_the_client_measures_how_much_of_a_frame_is_one_colour(tmp_path):
    Image.new("RGB", (1280, 720), (0, 0, 0)).save(tmp_path / "black.png")
    assert vnc_client.frame_of(tmp_path / "black.png") == {"width": 1280, "height": 720, "uniform": 1.0}

    # The boot screen: a logo and a progress bar on black.
    boot = Image.new("RGB", (2560, 1440), (0, 0, 0))
    boot.paste(Image.new("RGB", (230, 280), (255, 255, 255)), (1165, 580))
    boot.save(tmp_path / "boot.png")
    assert vnc_client.frame_of(tmp_path / "boot.png")["uniform"] > config.SCREEN_MAX_UNIFORM

    # A desktop: a photograph, nothing like one colour.
    desktop = Image.effect_noise((2560, 1440), 60).convert("RGB")
    desktop.save(tmp_path / "desktop.png")
    assert vnc_client.frame_of(tmp_path / "desktop.png")["uniform"] < 0.1


def test_the_client_takes_exactly_one_action():
    assert vnc_client.parse_action(["move", "1280", "0"]) == ("move", ["1280", "0"])
    assert vnc_client.parse_action(["capture", "/r/01.png"]) == ("capture", ["/r/01.png"])
    assert vnc_client.parse_action(["doubleclick", "10", "20"]) == ("doubleclick", ["10", "20"])
    assert vnc_client.parse_action(["drag", "1", "2", "300", "2"]) == ("drag", ["1", "2", "300", "2"])
    assert vnc_client.parse_action(["drag", "1", "2", "300"]) is None
    for wrong in ([], ["move", "-1", "0"], ["move", "1"], ["capture"], ["capture", "a", "b"], ["click", "1"]):
        assert vnc_client.parse_action(wrong) is None


def test_the_client_started_without_its_server_refuses_with_2(monkeypatch):
    monkeypatch.delenv(SERVER_VARIABLE, raising=False)
    monkeypatch.delenv(PASSWORD_VARIABLE, raising=False)
    assert vnc_client.main(["move", "1", "1"]) == 2


def test_the_client_says_why_it_could_not_connect_and_exits_1():
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        port = probe.getsockname()[1]
    # Nothing listens on the port now. A process of its own: Twisted's reactor
    # cannot be started twice in one.
    result = subprocess.run(
        [sys.executable, "-m", "udeck_e2e.vnc_client", "move", "1", "1"],
        env={**os.environ, SERVER_VARIABLE: f"127.0.0.1::{port}", PASSWORD_VARIABLE: "x"},
        capture_output=True,
        text=True,
        timeout=60,
    )
    assert result.returncode == 1
    assert result.stderr.strip().splitlines()[-1].startswith("ConnectionRefusedError")


# --- Where the pointer is ------------------------------------------------------------------


class ExecOnly:
    def __init__(self, answer):
        self.name = "udeck-e2e-x"
        self.tart = self
        self.answer = answer

    def exec(self, name, argv, step, seconds):
        return done(argv, 0, self.answer)


def test_the_pointer_is_read_back_in_pixels_from_the_top_left_corner():
    # What AppKit said after VNC moved the pointer to (1280, 1) on a 1440-high screen.
    at = ExecOnly(json.dumps({"x": 1279.99609375, "y": 1439.01171875, "height": 1440}))
    assert probes.pointer(at) == (1280, 1)
    at = ExecOnly(json.dumps({"x": 2558.98046875, "y": 1.01171875, "height": 1440}))
    assert probes.pointer(at) == (2559, 1439)
    with pytest.raises(LabError, match="unexpected answer"):
        probes.pointer(ExecOnly("execution error: -1743"))


# --- Found by the review of the screen and the pointer -------------------------------------


def test_tarts_line_can_be_quoted_without_the_password():
    line = f"VNC server is running at vnc://:{PASSWORD}@127.0.0.1:62979"
    said = without_password(line)
    assert PASSWORD not in said and "127.0.0.1:62979" in said
    assert without_password("guest has stopped the virtual machine") == "guest has stopped the virtual machine"


class FakeApi:
    """vncdotool's api, as the client uses it: connect, act, disconnect, shutdown."""

    def __init__(self, fails=None):
        self.fails = fails
        self.events = []
        self.client = self

        # the client proxy's own attributes
        self.protocol = object()
        self.timeout = 60 * 60

    def connect(self, server, password=None, timeout=None):
        self.events.append(("connect", timeout))
        return self

    def captureScreen(self, path):  # noqa: N802 — vncdotool's name
        self.events.append(("capture", path))
        if self.fails:
            raise self.fails

    def mouseMove(self, x, y):  # noqa: N802 — vncdotool's name
        self.events.append(("move", x, y))
        if self.fails:
            raise self.fails

    def mousePress(self, button):  # noqa: N802 — vncdotool's name
        self.events.append(("press", button))

    def keyPress(self, name):  # noqa: N802 — vncdotool's name
        self.events.append(("key", name))
        if self.fails:
            raise self.fails

    def disconnect(self):
        self.events.append(("disconnect", self.timeout))

    def shutdown(self):
        self.events.append(("shutdown", None))


def run_client(monkeypatch, capsys, argv, fails=None, seconds="20"):
    api = FakeApi(fails)
    monkeypatch.setitem(sys.modules, "vncdotool.api", api)
    monkeypatch.setenv(SERVER_VARIABLE, "127.0.0.1::62979")
    monkeypatch.setenv(PASSWORD_VARIABLE, PASSWORD)
    monkeypatch.setenv("UDECK_E2E_VNC_SECONDS", seconds)
    code = vnc_client.main(argv)
    return code, api, capsys.readouterr()


def test_the_client_says_why_before_it_waits_for_anything_else(monkeypatch, capsys):
    """A capture that used up the client's deadline leaves none for the disconnect."""
    code, api, output = run_client(
        monkeypatch, capsys, ["capture", "/tmp/x.png"], fails=TimeoutError("Timeout while waiting for client response")
    )
    assert code == 1
    assert "TimeoutError" in output.err
    names = [event[0] for event in api.events]
    assert names == ["connect", "capture", "disconnect", "shutdown"]
    # The disconnect waits a few seconds, not the whole deadline over again.
    assert api.events[2][1] <= vnc_client.DISCONNECT_SECONDS


def test_the_client_that_never_connected_does_not_wait_to_disconnect(monkeypatch, capsys):
    api = FakeApi(ConnectionRefusedError("Connection was refused by other side"))
    api.protocol = None
    monkeypatch.setitem(sys.modules, "vncdotool.api", api)
    monkeypatch.setenv(SERVER_VARIABLE, "127.0.0.1::62979")
    monkeypatch.setenv(PASSWORD_VARIABLE, PASSWORD)
    assert vnc_client.main(["move", "1", "1"]) == 1
    assert [event[0] for event in api.events] == ["connect", "move", "shutdown"]


def test_a_click_goes_through_the_machines_own_pointing_device():
    client = Client((0, "", ""))
    screen(client).click(1280, 720, "the About section")
    args, _ = client.calls[0]
    assert args[-3:] == ["click", "1280", "720"]
    assert vnc_client.parse_action(["click", "10", "20"]) == ("click", ["10", "20"])
    assert vnc_client.parse_action(["click", "-1", "20"]) is None


def test_a_right_click_goes_through_the_same_device_with_the_other_button(monkeypatch, capsys):
    """vncdotool counts buttons from 1, and 3 is the right one — the one that
    opens a context menu. A left click is button 1, and the two must not be
    one action with a flag nobody reads."""
    client = Client((0, "", ""))
    screen(client).right_click(765, 54, "the tab")
    args, _ = client.calls[0]
    assert args[-3:] == ["rightclick", "765", "54"]
    assert vnc_client.parse_action(["rightclick", "765", "54"]) == ("rightclick", ["765", "54"])
    for wrong in (["rightclick", "1"], ["rightclick", "-1", "20"], ["rightclick", "a", "b"]):
        assert vnc_client.parse_action(wrong) is None

    code, api, _ = run_client(monkeypatch, capsys, ["rightclick", "765", "54"])
    assert code == 0
    assert ("move", 765, 54) in api.events and ("press", 3) in api.events
    code, api, _ = run_client(monkeypatch, capsys, ["click", "765", "54"])
    assert code == 0
    assert ("press", 1) in api.events and ("press", 3) not in api.events


def test_a_key_goes_to_the_machines_own_keyboard_by_the_name_vncdotool_uses():
    """The only action that carries no coordinates: where it lands is the guest's
    business. The name travels as it is — `esc`, `a`, `super-space` — because it
    is vncdotool's vocabulary and not the lab's, and a name nothing recognises
    has to reach the client to be refused there."""
    client = Client((0, "", ""))
    screen(client).key("esc", "on the machine's keyboard")
    args, _ = client.calls[0]
    assert args[-2:] == ["key", "esc"]
    assert vnc_client.parse_action(["key", "esc"]) == ("key", ["esc"])
    assert vnc_client.parse_action(["key", "super-space"]) == ("key", ["super-space"])
    for wrong in (["key"], ["key", ""], ["key", "esc", "a"]):
        assert vnc_client.parse_action(wrong) is None


def test_the_key_is_pressed_and_released_on_one_connection_of_its_own(monkeypatch, capsys):
    """`keyPress` is down-and-up, like `mousePress`: a key held down would be a
    different thing entirely, and the connection ends either way."""
    code, api, _ = run_client(monkeypatch, capsys, ["key", "esc"])
    assert code == 0
    assert [event[0] for event in api.events] == ["connect", "key", "disconnect", "shutdown"]
    assert ("key", "esc") in api.events
