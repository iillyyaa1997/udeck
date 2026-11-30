"""One VNC action on a machine's screen, in a process of its own.

    python -m udeck_e2e.vnc_client move X Y
    python -m udeck_e2e.vnc_client click X Y
    python -m udeck_e2e.vnc_client rightclick X Y
    python -m udeck_e2e.vnc_client key NAME
    python -m udeck_e2e.vnc_client capture PATH

Started by `udeck_e2e.vnc`, never by a person: the server, the password and the
deadline arrive in the environment. A capture prints what it saved as one JSON
object — width, height, and how much of the frame one colour covers. Exit 0 when
the action was done, 1 when it could not be, with the reason as the last line
on stderr, and 2 when the client was started wrongly.
"""

from __future__ import annotations

import json
import os
import sys
import warnings
from pathlib import Path

from udeck_e2e.vnc import PASSWORD_VARIABLE, SECONDS_VARIABLE, SERVER_VARIABLE

USAGE = (
    "usage: python -m udeck_e2e.vnc_client move X Y | click X Y | doubleclick X Y | rightclick X Y "
    "| drag X Y TO_X TO_Y | key NAME | capture PATH "
    "(run by the lab)"
)

# A frame is measured on a small copy of itself: the question is only whether
# anything is drawn, and 640×360 answers it in milliseconds.
SAMPLE = (640, 360)

# A disconnect waits on its own; it must not double the client's deadline.
DISCONNECT_SECONDS = 5.0


def frame_of(path: Path) -> dict[str, object]:
    from PIL import Image

    with Image.open(path) as image:
        small = image.convert("RGB").resize(SAMPLE)
        pixels = SAMPLE[0] * SAMPLE[1]
        colours = small.getcolors(maxcolors=pixels) or [(pixels, (0, 0, 0))]
        return {
            "width": image.width,
            "height": image.height,
            "uniform": round(max(count for count, _ in colours) / pixels, 4),
        }


def parse_action(args: list[str]) -> tuple[str, list[str]] | None:
    if len(args) == 3 and args[0] in ("move", "click", "doubleclick", "rightclick") and all(a.isdigit() for a in args[1:]):
        return args[0], args[1:]
    if len(args) == 5 and args[0] == "drag" and all(a.isdigit() for a in args[1:]):
        return "drag", args[1:]
    if len(args) == 2 and args[0] == "key" and args[1]:
        return "key", args[1:]
    if len(args) == 2 and args[0] == "capture" and args[1]:
        return "capture", args[1:]
    return None


def main(argv: list[str] | None = None) -> int:
    action = parse_action(sys.argv[1:] if argv is None else argv)
    server = os.environ.get(SERVER_VARIABLE)
    password = os.environ.get(PASSWORD_VARIABLE)
    try:
        seconds = float(os.environ.get(SECONDS_VARIABLE, "20"))
    except ValueError:
        seconds = -1.0
    if action is None or not server or password is None or seconds <= 0:
        print(USAGE, file=sys.stderr)
        return 2

    # vncdotool reaches for a cipher `cryptography` marks deprecated. That
    # warning would become the last line of stderr, where the lab looks for a reason.
    warnings.filterwarnings("ignore", module=r"vncdotool(\.|$)")
    from vncdotool import api

    kind, values = action
    client = None
    code = 0
    try:
        client = api.connect(server, password=password, timeout=seconds)
        if kind == "move":
            client.mouseMove(int(values[0]), int(values[1]))
        elif kind == "click":
            # Where a person would click: the pointer goes there, then the button
            # goes down and up through the machine's own pointing device.
            client.mouseMove(int(values[0]), int(values[1]))
            client.mousePress(1)
        elif kind == "doubleclick":
            # Two clicks in one connection, as fast as a person's double-click.
            client.mouseMove(int(values[0]), int(values[1]))
            client.mousePress(1)
            client.mousePress(1)
        elif kind == "drag":
            # The button held from one point to another, the pointer moved in
            # small steps on the way — a handle dragged as a hand drags it.
            x, y, to_x, to_y = (int(value) for value in values)
            client.mouseMove(x, y)
            client.mouseDown(1)
            steps = 12
            for step in range(1, steps + 1):
                client.pause(0.03)
                client.mouseMove(x + (to_x - x) * step // steps, y + (to_y - y) * step // steps)
            client.pause(0.1)
            client.mouseUp(1)
        elif kind == "rightclick":
            # The same with the other button: vncdotool counts buttons from 1,
            # and 3 is the right one. Measured in the guest on 2026-09-27: it
            # reached uDeck as a right mouse-down and opened the context menu
            # of the tab under it, 5 times of 5
            # (.build/e2e/kept/20260927-193950Z and -194310Z).
            client.mouseMove(int(values[0]), int(values[1]))
            client.mousePress(3)
        elif kind == "key":
            # The key goes down and up on the machine's own keyboard, wherever
            # the guest happens to be sending keystrokes. `values[0]` is
            # vncdotool's name for it — `esc`, `a`, `super-space`.
            client.keyPress(values[0])
        else:
            # The one full frame this connection gets; see udeck_e2e.vnc.
            client.captureScreen(values[0])
            print(json.dumps(frame_of(Path(values[0]))))
    except Exception as error:  # noqa: BLE001 — the reason is the output
        text = str(error).strip().replace("\n", " ") or "no details"
        print(f"{type(error).__name__}: {text}", file=sys.stderr)
        code = 1
    finally:
        # The reason goes out before anything else waits: an action that used up
        # the client's deadline leaves none for a disconnect to wait as well, and
        # the lab would kill the client with nothing said.
        sys.stdout.flush()
        sys.stderr.flush()
        # Only a connection that was made: vncdotool's disconnect otherwise waits
        # out the whole deadline for one that never will be.
        if client is not None and client.protocol is not None:
            client.timeout = min(DISCONNECT_SECONDS, seconds)
            try:
                client.disconnect()
            except Exception:  # noqa: BLE001 — the action's outcome is what matters
                pass
        api.shutdown()
    return code


if __name__ == "__main__":
    code = main()
    sys.stdout.flush()
    sys.stderr.flush()
    # Straight out: nothing left in Twisted's threads may keep the process — and
    # so the lab's deadline — waiting.
    os._exit(code)
