#!/usr/bin/env python3
"""A stand-in for `claude` in stream-json mode, for uDeck's chat tests and the lab's screenshots.

It speaks the protocol as Claude Code 2.1.330 does (shapes taken from the recordings in
Plugins/Agents/Tests/AgentsCoreTests/Fixtures): it answers `initialize` and `interrupt`, and for every user
message plays one turn — the answer streamed word by word, a Bash call that asks for permission,
its result, and a closing sentence. A message that mentions "question" asks an AskUserQuestion
instead. Nothing here touches the network or the user's files. It exits when stdin closes.

A message that comes while a turn runs is taken as claude 2.1.332 takes one (measured 11-25): one
that came while a step ran is taken right after the step's result — echoed there, and played on
in the same turn, which ends with one result for both; one that comes after the last step starts
the next turn once this one has its result.

Its account is the folder `CLAUDE_CONFIG_DIR` names (`~/.claude` without it). `get_usage`
answers what `fake-usage.json` there says — `{"five_hour": {"utilization": 40, "resets_at": …},
"seven_day": …}` — or a little of both. A `fake-context` file there, a number, is the prompt's tokens before the first
call (20000 without it). A `fake-limited` file there makes every turn hit the
limit, as the real one reports it: a `rate_limit_event` rejected, then an error result. A
`fake-limited-wait` file there makes it meet a week's limit as claude 2.1.332 does in a program's
session (measured 11-26): the limit said at once, then «retry in 6 h» again and again, and no result
until an interrupt. A message with "[hang]" in it waits for an interrupt the same way, without a
limit — a model call that takes long. One with "[notice-limit]" is answered, and then a turn of its own for a
background task's notice meets a week's limit that way, the notice echoed only when interrupted; "[notice-retry]"
the same with only the retries said, as after being attached again in the middle of such a turn. One with "[think]" thinks first, `FAKE_CLAUDE_THINK` seconds (3),
as the real one does: no text, only its size every second. «[say-status words]» says the model's own line
through uDeck's server, the one its --mcp-config names; «[offer-fresh]» offers a new
chat with a summary the same way; «[busy N]» runs a build of N seconds; «[fg N]» a command of N seconds
the turn waits for, a task in the foreground, which a `background_tasks` request sends to the background as claude 2.1.332
does (measured 12-04): the call returns at once, the messages waiting are taken, the command ends later with its notice. An interrupt's turn ends with the message echoed, «[Request
interrupted by user]» and an error result of two turns; the messages that came meanwhile start the
next turn, unless the interrupt cancelled them (`cancel_queued`).

    fake-claude.py [--resume SESSION_ID] [anything else the real CLI takes]
"""
import json
import os
import queue
import sys
import threading
import time

DELAY = float(os.environ.get("FAKE_CLAUDE_DELAY", "0.02"))
# The models initialize answers with: a `fake-models.json` beside this script — the real one's fourteen, say — or
# the three of its own.
try:
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "fake-models.json")) as models_file:
        MODELS = json.load(models_file)
except (OSError, ValueError):
    MODELS = None
args = sys.argv[1:]
SESSION = args[args.index("--resume") + 1] if "--resume" in args else "fake-session-0001"
# A session id of its own for each new session in a folder that asks for it (11-29, session groups: several
# sessions in one folder, each kept apart by its id).
if "--resume" not in args and os.path.exists(".fake-unique-session"):
    SESSION = "fake-session-%d-%d" % (os.getpid(), time.time_ns() % 1000000)
REPLAY = "--replay-user-messages" in args
# A run that only names a conversation (the plugin's namer): no tools, nothing kept. It answers a
# name for a message that asks for one with "[name-me]", and nothing for any other — the other
# tests' sessions keep the names they have.
NAMING = "--no-session-persistence" in args and "--tools" in args
# A `fake-claude-log` file in the account's folder gets every run's arguments, one JSON line each.
LOG = os.path.join(os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(os.path.expanduser("~"), ".claude"),
                   "fake-claude-log")
if os.path.exists(LOG):
    with open(LOG, "a") as log:
        log.write(json.dumps(args) + "\n")
CONFIG = os.environ.get("CLAUDE_CONFIG_DIR") or os.path.join(os.path.expanduser("~"), ".claude")

# `auth status --json` and `auth login` (Q254, the sign-in Agents renews): the status is what `fake-auth.json` in
# the account's folder says, signed in until 2099 without it; a login moves the end thirty days on and is logged.
AUTH_COMMAND = args[args.index("auth") + 1] if "auth" in args and args.index("auth") + 1 < len(args) else None
if AUTH_COMMAND == "status":
    AUTH = os.path.join(CONFIG, "fake-auth.json")
    status = {"loggedIn": True, "authMethod": "claude.ai", "loginExpiresAt": "2099-01-01T00:00:00.000Z",
              "email": "me@example.com"}
    if os.path.exists(AUTH):
        with open(AUTH) as kept:
            status.update(json.load(kept))
    print(json.dumps(status, indent=2))
    sys.exit(0)
if AUTH_COMMAND == "login":
    AUTH = os.path.join(CONFIG, "fake-auth.json")
    status = {}
    if os.path.exists(AUTH):
        with open(AUTH) as kept:
            status = json.load(kept)
    if os.path.exists(os.path.join(CONFIG, "fake-login-fails")):
        print("Login failed: the page was closed")
        sys.exit(1)
    status["loggedIn"] = True
    status["loginExpiresAt"] = time.strftime("%Y-%m-%dT%H:%M:%S.000Z", time.gmtime(time.time() + 30 * 86400))
    with open(AUTH, "w") as kept:
        json.dump(status, kept)
    print("Login successful.")
    sys.exit(0)
waiting = []  # lines read while waiting for a particular answer, handled afterwards
finishing = []  # commands sent to the background: (task id, when it ends)
counter = {"turn": 0}
# What it says, in the language of the message it answers — as the real one does.
EN = {"look": "I'll look at the folder first.", "found": "There is one file here, notes.md, 42 bytes.",
      "declined": "You declined, so I left the folder alone.", "ask": "Let me ask you one thing first.",
      "chose": "You chose %s, so the badge will be %s."}
RU = {"look": "Сначала посмотрю, что в папке.", "found": "Здесь один файл — notes.md, 42 байта.",
      "declined": "Вы отказали, так что папку я не трогал.", "ask": "Сначала один вопрос.",
      "chose": "Вы выбрали %s — значок будет таким: %s."}


def out(obj):
    sys.stdout.write(json.dumps(obj, ensure_ascii=False) + "\n")
    sys.stdout.flush()


# Every line of stdin, read on a thread of its own: a turn that waits can look for one now and then.
lines = queue.Queue()


def reader():
    for line in sys.stdin:
        lines.put(line)
    lines.put(None)


threading.Thread(target=reader, daemon=True).start()


def next_line(timeout=None):
    """The next line of stdin; None once it has closed — for every reader after, too."""
    line = lines.get(timeout=timeout)
    if line is None:
        lines.put(None)
    return line


def read():
    if waiting:
        return waiting.pop(0)
    line = next_line()
    if not line:
        return None
    try:
        return json.loads(line)
    except ValueError:
        return {}


def answer_to(request_id):
    """Read until the control_response for `request_id`, keeping anything else for later."""
    while True:
        line = next_line()
        if not line:
            return None
        try:
            obj = json.loads(line)
        except ValueError:
            continue
        if obj.get("type") == "control_response" and obj.get("response", {}).get("request_id") == request_id:
            return obj["response"].get("response", {})
        # What only reads is answered at once, mid-turn, as the real one answers it (12-06: a card asks for the
        # context and the usage as it attaches to a chat in the middle of a turn).
        if obj.get("type") == "control_request" and obj.get("request", {}).get("subtype") in ("get_context_usage", "get_usage"):
            control_answer(obj)
            continue
        waiting.append(obj)


def transcript(text):
    """With a `fake-transcripts` file in the account's folder (the lab's), the session's transcript where the real
    one keeps it — projects/<the folder, / and . as ->/<session>.jsonl — for a plugin to continue it from."""
    if not os.path.exists(os.path.join(CONFIG, "fake-transcripts")):
        return
    folder = os.path.join(CONFIG, "projects", os.getcwd().replace("/", "-").replace(".", "-"))
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, SESSION + ".jsonl"), "a", encoding="utf-8") as f:
        f.write(json.dumps({"type": "user", "sessionId": SESSION, "cwd": os.getcwd(), "entrypoint": "sdk-cli",
                            "message": {"role": "user", "content": text},
                            "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}, ensure_ascii=False) + "\n")


def calling():
    """A call to the model goes out (claude 2.1.332 says so before each)."""
    out({"type": "system", "subtype": "status", "status": "requesting", "session_id": SESSION})


def tokens(count):
    """The call's own count of the tokens it returned, said at its end (measured 11-26)."""
    out({"type": "stream_event", "event": {"type": "message_delta", "delta": {"stop_reason": "end_turn"},
         "usage": {"output_tokens": count}}, "parent_tool_use_id": None, "session_id": SESSION})


def held():
    """A test that looks at a passing step keeps it there, however late it looks: while `.fake-hold` is in the
    session's folder."""
    return os.path.exists(".fake-hold")


def think(seconds):
    """Thinking as claude 2.1.332 streams it (measured 11-27): no text, an empty delta and the size so far
    about every second, the signature at the end."""
    out({"type": "stream_event", "event": {"type": "content_block_start", "index": 0,
         "content_block": {"type": "thinking", "thinking": "", "signature": ""}}, "parent_tool_use_id": None,
         "session_id": SESSION})
    second = 0
    while second < seconds or held():
        time.sleep(1)
        second += 1
        out({"type": "system", "subtype": "thinking_tokens", "estimated_tokens": 150 * second,
             "estimated_tokens_delta": 150, "session_id": SESSION})
        out({"type": "stream_event", "event": {"type": "content_block_delta", "index": 0,
             "delta": {"type": "thinking_delta", "thinking": ""}}, "parent_tool_use_id": None, "session_id": SESSION})
    out({"type": "stream_event", "event": {"type": "content_block_delta", "index": 0,
         "delta": {"type": "signature_delta", "signature": "fake"}}, "parent_tool_use_id": None, "session_id": SESSION})
    out({"type": "stream_event", "event": {"type": "content_block_stop", "index": 0}, "parent_tool_use_id": None,
         "session_id": SESSION})


def first_prompt():
    """The prompt's tokens before the first call: what `fake-context` in the account's folder says, or 20000 — a chat
    near its line, for the context's window as it is when something is best now."""
    try:
        with open(os.path.join(CONFIG, "fake-context"), encoding="utf-8") as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return 20000


PROMPT = first_prompt()


def call_usage(output):
    """A call's tokens, as claude 2.1.332 says them with each answer: the prompt grows by what came in between."""
    global PROMPT
    PROMPT += 3000
    return {"input_tokens": 2, "cache_read_input_tokens": PROMPT - 500, "cache_creation_input_tokens": 498,
            "output_tokens": output, "cache_creation": {"ephemeral_1h_input_tokens": 498, "ephemeral_5m_input_tokens": 0}}


def say(text):
    """The answer streamed word by word, then whole — as with --include-partial-messages."""
    words = text.split(" ")
    out({"type": "stream_event", "event": {"type": "content_block_start", "index": 0,
         "content_block": {"type": "text", "text": ""}}, "parent_tool_use_id": None, "session_id": SESSION})
    for index, word in enumerate(words):
        piece = word if index == 0 else " " + word
        out({"type": "stream_event", "event": {"type": "content_block_delta", "index": 0,
             "delta": {"type": "text_delta", "text": piece}}, "parent_tool_use_id": None, "session_id": SESSION})
        time.sleep(DELAY)
    out({"type": "assistant", "message": {"id": "msg-%d" % time.time_ns(), "model": "claude-fake-1-0", "role": "assistant",
         "content": [{"type": "text", "text": text}], "usage": call_usage(len(words) * 2)}, "parent_tool_use_id": None,
         "session_id": SESSION})
    tokens(len(words) * 2)


def tool_call(tool_id, name, tool_input):
    out({"type": "stream_event", "event": {"type": "content_block_start", "index": 1,
         "content_block": {"type": "tool_use", "id": tool_id, "name": name, "input": {}}},
         "parent_tool_use_id": None, "session_id": SESSION})
    out({"type": "assistant", "message": {"id": "msg-%d" % time.time_ns(), "model": "claude-fake-1-0", "role": "assistant",
         "content": [{"type": "tool_use", "id": tool_id, "name": name, "input": tool_input}], "usage": call_usage(40)},
         "parent_tool_use_id": None, "session_id": SESSION})


def tool_result(tool_id, text, is_error=False):
    out({"type": "user", "message": {"role": "user", "content": [{"type": "tool_result", "tool_use_id": tool_id,
         "content": text, "is_error": is_error}]}, "parent_tool_use_id": None, "session_id": SESSION})


def limited():
    return os.path.exists(os.path.join(CONFIG, "fake-limited"))


def usage():
    if limited():
        return {"five_hour": {"utilization": 100, "resets_at": "2099-01-01T00:00:00Z"},
                "seven_day": {"utilization": 60, "resets_at": "2099-01-07T00:00:00Z"}}
    try:
        with open(os.path.join(CONFIG, "fake-usage.json"), encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return {"five_hour": {"utilization": 5, "resets_at": "2099-01-01T00:00:00Z"},
                "seven_day": {"utilization": 20, "resets_at": "2099-01-07T00:00:00Z"}}


def hit_the_limit():
    resets = int(time.time()) + 3600
    out({"type": "system", "subtype": "init", "session_id": SESSION, "model": "claude-fake-1-0",
         "permissionMode": "default", "cwd": os.getcwd(), "claude_code_version": "2.1.330",
         "slash_commands": [], "capabilities": []})
    out({"type": "rate_limit_event", "rate_limit_info": {"status": "rejected", "rateLimitType": "five_hour",
         "utilization": 1.0, "resetsAt": resets}, "session_id": SESSION})
    out({"type": "result", "subtype": "success", "is_error": True, "num_turns": 1,
         "result": "Claude AI usage limit reached|%d" % resets, "session_id": SESSION, "total_cost_usd": 0})


def limited_wait():
    return os.path.exists(os.path.join(CONFIG, "fake-limited-wait"))


def control_answer(message):
    """The answer to a control request that is not an interrupt."""
    request = message.get("request", {})
    body = {}
    subtype = request.get("subtype")
    if subtype == "initialize":
        body = {"commands": [
            # As claude 2.1.332 lists them (measured 11-27): its own, the skills it comes with, the person's.
            {"name": "compact", "description": "Free up context by summarizing the conversation so far",
             "argumentHint": "<optional custom summarization instructions>", "builtin": True},
            {"name": "context", "description": "Show current context usage", "argumentHint": "", "builtin": True},
            {"name": "model", "description": "Set the AI model for Claude Code", "argumentHint": "<model>", "builtin": True},
            {"name": "effort", "description": "Set the model's effort level", "argumentHint": "<low|medium|high>",
             "builtin": True},
            {"name": "clear", "description": "Start a new session with empty context", "argumentHint": "[name]",
             "builtin": True},
            {"name": "color", "description": "Set the prompt bar color for this session", "argumentHint": "", "builtin": True},
            {"name": "ultrareview", "description": "Start a cloud agent that finds bugs (~5-15 min, $5-$25 USD)",
             "argumentHint": "", "builtin": True},
            {"name": "code-review", "description": "Review the current diff for correctness bugs. More after this.",
             "argumentHint": "[low|medium|high]", "builtin": True},
            {"name": "planning-workflow", "description": "Lightweight planning utility. Drives an interview.",
             "argumentHint": ""}],
            "models": MODELS or [
            {"value": "default", "displayName": "Default (recommended)", "resolvedModel": "claude-fake-1-0",
             "supportedEffortLevels": ["low", "medium", "high", "xhigh", "max"]},
            {"value": "fake", "displayName": "Fake 1.0", "resolvedModel": "claude-fake-1-0",
             "supportedEffortLevels": ["low", "medium", "high", "xhigh", "max"]},
            {"value": "quick", "displayName": "Quick 1.0", "resolvedModel": "claude-quick-1-0",
             "supportedEffortLevels": ["low", "medium", "high"]}]}
    elif subtype == "get_context_usage":
        # With `fake-context`, what the calls said last, as the real one's agrees with them.
        near = os.path.exists(os.path.join(CONFIG, "fake-context"))
        full = int(os.environ.get("FAKE_CLAUDE_CONTEXT", str(PROMPT if near else 28000)))
        used = 4000 if COMPACTED else full
        body = {"totalTokens": used, "maxTokens": 200000, "percentage": used * 100 // 200000, "model": "claude-fake-1-0",
                "autoCompactThreshold": 193000, "isAutoCompactEnabled": True,
                "categories": [{"id": "system_prompt", "name": "System prompt", "tokens": 3000, "kind": "used"},
                               {"id": "skills", "name": "Skills", "tokens": 1000, "kind": "used"},
                               {"id": "messages", "name": "Messages", "tokens": max(0, used - 4000), "kind": "used"},
                               {"id": "mcp_tools_deferred", "name": "MCP tools (deferred)", "tokens": 9000, "kind": "deferred"},
                               {"id": "autocompact_buffer", "name": "Autocompact buffer", "tokens": 7000, "kind": "buffer"},
                               {"id": "free_space", "name": "Free space", "tokens": 100000, "kind": "free"}]}
        if request.get("detail") != "summary":
            # The full answer: MCP's tools, loaded or not, and the servers' instructions.
            body["mcpTools"] = [{"name": "mcp__plane__workitem", "serverName": "plane", "tokens": 612, "isLoaded": True},
                                {"name": "mcp__plane__cycle", "serverName": "plane", "tokens": 301, "isLoaded": True},
                                {"name": "mcp__plane__label", "serverName": "plane", "tokens": 250, "isLoaded": False}]
            body["mcpInstructions"] = [{"serverName": "plane", "tokens": 400}]
    elif subtype == "stop_task":
        out({"type": "system", "subtype": "task_notification", "task_id": request.get("task_id"), "status": "stopped",
             "output_file": "/tmp/x", "summary": "stopped", "uuid": "u-stop", "session_id": SESSION})
        out({"type": "system", "subtype": "background_tasks_changed", "tasks": [], "uuid": "u-none", "session_id": SESSION})
        body = None
    elif subtype == "get_task_output":
        body = {"output": "line one\nnew message: how is the print?"}
    elif subtype == "mcp_status":
        body = {"mcpServers": mcp_list()}
    elif subtype == "mcp_toggle":
        name = request.get("serverName")
        if name in MCP:
            MCP[name]["status"] = "connected" if request.get("enabled") else "disabled"
        body = None
    elif subtype == "mcp_reconnect":
        name = request.get("serverName")
        # The sign-in of a claude.ai connector holds; a server that refuses still does.
        if name in MCP and MCP[name]["scope"] == "claudeai":
            MCP[name]["status"] = "connected"
        body = None
    elif subtype == "get_usage":
        body = {"subscription_type": "max", "rate_limits": usage()}
    elif subtype == "interrupt":
        body = {"still_queued": []}
    reply = {"subtype": "success", "request_id": message.get("request_id")}
    if body is not None:
        reply["response"] = body
    out({"type": "control_response", "response": reply})


def wait_for_interrupt(message, limit, said=True):
    """A turn that goes nowhere until it is interrupted: at a week's limit, or a long model call. `said`: the limit
    told at the start — not when attached again in the middle of such a turn, where only «retry in 6 h» comes."""
    out({"type": "system", "subtype": "init", "session_id": SESSION, "model": "claude-fake-1-0",
         "permissionMode": "default", "cwd": os.getcwd(), "claude_code_version": "2.1.332",
         "slash_commands": [], "capabilities": []})
    out({"type": "system", "subtype": "status", "status": "requesting", "session_id": SESSION})
    if limit and said:
        time.sleep(0.5)  # as long as the real one took to say it
        out({"type": "rate_limit_event", "rate_limit_info": {"status": "rejected", "rateLimitType": "seven_day",
             "resetsAt": int(time.time()) + 6 * 86400, "overageStatus": "rejected", "isUsingOverage": False},
             "session_id": SESSION})
    queued = []
    while True:
        if limit:
            out({"type": "system", "subtype": "api_retry", "attempt": 1, "max_retries": 300,
                 "retry_delay_ms": 21600000, "error_status": 429, "error": "rate_limit", "session_id": SESSION})
        try:
            line = next_line(timeout=0.2)
        except queue.Empty:
            continue
        if not line:
            return
        try:
            obj = json.loads(line)
        except ValueError:
            continue
        if obj.get("type") == "user":
            queued.append(obj)
            continue
        if obj.get("type") != "control_request":
            continue
        request = obj.get("request", {})
        if request.get("subtype") != "interrupt":
            control_answer(obj)
            continue
        cancel = request.get("cancel_queued") is True
        out({"type": "control_response", "response": {"subtype": "success", "request_id": obj.get("request_id"),
             "response": {"still_queued": [], **({"cancelled": []} if cancel else {})}}})
        if limit:
            echo(message)
        out({"type": "user", "message": {"role": "user", "content": [{"type": "text", "text": "[Request interrupted by user]"}]},
             "parent_tool_use_id": None, "session_id": SESSION})
        out({"type": "result", "subtype": "error_during_execution", "is_error": True, "num_turns": 2, "result": None,
             "session_id": SESSION, "total_cost_usd": 0})
        if not cancel:
            waiting[:0] = queued
        return


SYSTEM_PROMPT = args[args.index("--system-prompt") + 1] if "--system-prompt" in args else ""


def name(text):
    russian = any("а" <= ch.lower() <= "я" for ch in text)
    if "Reply with one line: «Group: »" in SYSTEM_PROMPT:
        # Placing only (Q276 «1»): one line, the group by what the chat is about — told by its reply line, for
        # the naming call puts the chat in a group by the same steps (12-06).
        group = "Warren" if "Warren" in text else "Заметки"
        out({"type": "result", "subtype": "success", "is_error": False, "num_turns": 1, "result": "Group: " + group,
             "session_id": SESSION, "total_cost_usd": 0})
        return
    if "three different names" in SYSTEM_PROMPT:
        # «Предложить имя» (Q247): three names, one per line, as Haiku gives them.
        out({"type": "result", "subtype": "success", "is_error": False, "num_turns": 1,
             "result": "1. Осмотр папки\n2. Заметки в папке\n3. Папка с заметками", "session_id": SESSION,
             "total_cost_usd": 0})
        return
    if text.startswith("«"):
        # Asked again about a name that would not do.
        words = "Заметки в папке" if "Продолжение" in text else "Notes in the folder"
    elif "[name-bad]" in text:
        words = "Продолжение работы над папкой заметок" if russian else "Continuing the work on the notes"
    else:
        words = ("Осмотр папки с заметками" if russian else "Looking at the notes folder") if "[name-me]" in text else ""
    # As Haiku answers since the side rail (Q246): the square's two letters on a line of their own; since the
    # chats' sounds (Q256), the sound's JSON — "[sound-bad]": one with uDeck's own timbre, which will not do.
    if words:
        # Asked for a group in the same call (groups_haiku): the line after the name.
        if "«Group: »" in SYSTEM_PROMPT:
            words += "\nGroup: " + ("Warren" if "Warren" in text else "Заметки")
        words += "\nLetters: " + words[:2]
        timbre = "glass" if "[sound-bad]" in text else "kalimba"
        words += '\nSound: {"mode": "lydian", "root": "F4", "motif": [1, 3, 5], "timbre": "%s", "tempo": 120}' % timbre
    out({"type": "result", "subtype": "success", "is_error": False, "num_turns": 1, "result": words,
         "session_id": SESSION, "total_cost_usd": 0})


COMPACTED = False

# Its MCP servers, as claude 2.1.332 reports them (measured 11-28): one that works, one waiting for a sign-in, one
# failed. FAKE_CLAUDE_MCP=0 — none.
MCP = {} if os.environ.get("FAKE_CLAUDE_MCP") == "0" else {
    "plane": {"status": "connected", "scope": "project", "tools": ["workitem", "cycle", "label"]},
    "claude.ai Gmail": {"status": "needs-auth", "scope": "claudeai", "tools": []},
    "home-assistant": {"status": "failed", "scope": "user", "tools": [], "error": "HTTP 403"},
}


if os.path.exists(os.path.join(os.getcwd(), ".fake-mcp-many")):
    # Nine, as on the operator's Mac (11-28): long errors, more than the list shows at once. A file in the folder
    # the session runs in, as the environment may be one read before the test set anything.
    for index in range(6):
        MCP["windows-mcp-%d" % index] = {"status": "failed", "scope": "project", "tools": [],
                                         "error": "getaddrinfo ENOTFOUND desktop-%d — a long error line that went on" % index}


def mcp_list():
    return [{"name": name, "status": server["status"], "scope": server["scope"],
             "tools": [{"name": tool} for tool in server["tools"]], **({"error": server["error"]} if "error" in server else {})}
            for name, server in MCP.items()]
LAST_LOCAL = None


def local_command(text):
    """A built-in command as claude 2.1.332 answers it (measured 11-27): never repeated back; `/cost` prints
    through a `<synthetic>` message, `/compact` says it compacts, compacts, says the last command's output again;
    a result of no turns either way."""
    global COMPACTED, LAST_LOCAL
    if text.startswith("/compact"):
        out({"type": "system", "subtype": "status", "status": "compacting", "session_id": SESSION})
        time.sleep(float(os.environ.get("FAKE_CLAUDE_COMPACT", "1")))
        out({"type": "system", "subtype": "status", "status": None, "session_id": SESSION})
        out({"type": "system", "subtype": "compact_boundary", "session_id": SESSION,
             "compact_metadata": {"trigger": "manual", "pre_tokens": 28000, "post_tokens": 4000}})
        COMPACTED = True
        out({"type": "user", "isSynthetic": True, "session_id": SESSION, "uuid": "sum-%d" % time.time_ns(),
             "message": {"role": "user", "content": "This session is being continued from a previous conversation "
                                                    "that ran out of context. The summary below covers it."}})
        if LAST_LOCAL:
            out({**LAST_LOCAL, "uuid": "again-%d" % time.time_ns()})
        out({"type": "user", "isReplay": True, "session_id": SESSION, "uuid": "out-%d" % time.time_ns(),
             "message": {"role": "user", "content": "<local-command-stdout>Compacted </local-command-stdout>"}})
        result = ""
    else:
        result = "You are currently using your subscription to power your Claude Code usage"
        LAST_LOCAL = {"type": "assistant", "parent_tool_use_id": None, "session_id": SESSION,
                      "uuid": "cost-%d" % time.time_ns(), "local_command_run": {"command": "usage", "args": ""},
                      "local_command_source": "<local-command-stdout>%s</local-command-stdout>" % result,
                      "message": {"id": "cost", "model": "<synthetic>", "role": "assistant",
                                  "content": [{"type": "text", "text": result}]}}
        out(LAST_LOCAL)
    out({"type": "result", "subtype": "success", "is_error": False, "num_turns": 0, "result": result,
         "session_id": SESSION, "total_cost_usd": 0})


def echo(message):
    if REPLAY:
        out({**message, "isReplay": True, "uuid": "echo-%d" % time.time_ns(), "session_id": SESSION})


def said(message):
    """A user message's text and how many pictures came with it."""
    content = message.get("message", {}).get("content", [])
    text = " ".join(part.get("text", "") for part in content if isinstance(part, dict) and part.get("type") == "text")
    return text, sum(1 for part in content if isinstance(part, dict) and part.get("type") == "image")


def take_waiting():
    """The messages that came while a step ran, taken after its result: echoed now, played on in this turn."""
    taken = [message for message in waiting if message.get("type") == "user"]
    for message in taken:
        waiting.remove(message)
        echo(message)
    return [said(message) for message in taken]


def turn(text, pictures=0):
    if NAMING:
        name(text)
        return
    if limited():
        hit_the_limit()
        return
    out({"type": "system", "subtype": "init", "session_id": SESSION, "model": "claude-fake-1-0",
         "permissionMode": "default", "cwd": os.getcwd(), "claude_code_version": "2.1.330",
         "slash_commands": ["compact", "review"], "capabilities": [],
         "mcp_servers": [{"name": name, "status": server["status"]} for name, server in MCP.items()]})
    if "[task]" in text:
        # A monitor left running in the background (11-29): started, and live.
        tool_call("toolu_task%d" % counter["turn"], "Monitor", {"command": "tail -f chat.log", "description": "Listens to the chat"})
        tool_result("toolu_task%d" % counter["turn"], "Monitor started")
        out({"type": "system", "subtype": "task_started", "task_id": "bg1", "tool_use_id": "toolu_task%d" % counter["turn"],
             "description": "Listens to the chat", "is_backgrounded": True, "uuid": "u-task", "session_id": SESSION})
        out({"type": "system", "subtype": "background_tasks_changed", "tasks": [
            {"task_id": "bg1", "task_type": "local_bash", "description": "Listens to the chat"}], "uuid": "u-tasks", "session_id": SESSION})
    if "[mcp]" in text:
        # A call of an MCP tool (11-28): counted by /mcp.
        tool_call("toolu_mcp%d" % counter["turn"], "mcp__plane__workitem", {"action": "list"})
        tool_result("toolu_mcp%d" % counter["turn"], "3 items")
    if "[retry]" in text:
        # The call failed and is tried again: overloaded, as the API says it.
        calling()
        out({"type": "system", "subtype": "api_retry", "attempt": 1, "max_retries": 10, "retry_delay_ms": 8000,
             "error_status": 529, "error": "overloaded_error", "session_id": SESSION})
        time.sleep(float(os.environ.get("FAKE_CLAUDE_RETRY", "1.5")))
        while held():
            time.sleep(0.02)
    calling()
    if "[think]" in text:
        think(int(os.environ.get("FAKE_CLAUDE_THINK", "3")))
    playing = [(text, pictures)]
    while playing:
        playing += play(*playing.pop(0))
    out({"type": "result", "subtype": "success", "is_error": False, "num_turns": 2, "result": "done",
         "session_id": SESSION, "total_cost_usd": 0.0012})
    while finishing:
        task, end = finishing.pop(0)
        time.sleep(max(0, end - time.time()))
        out({"type": "system", "subtype": "task_updated", "task_id": task, "patch": {"status": "completed"},
             "session_id": SESSION})
        out({"type": "system", "subtype": "task_notification", "task_id": task, "status": "completed",
             "summary": "Long tests", "session_id": SESSION})
        out({"type": "system", "subtype": "background_tasks_changed", "tasks": [], "session_id": SESSION})


RICH = """## What came out today
| What | Status | When |
|---|---|---|
| Live line | out in 0.9.24 | 13:20 |
| Suggestions | out in 0.9.25 | 13:55 |
| Smooth panel | building 0.9.26 | 14:40 |

The notes are in notes.md:1 — and `notes.md` again.

> A quote: the feed draws it with a bar.

```swift
let greeting = "hello" // a comment
```
---
- a point
  - a nested point"""


OFFERED = """Делаем релиз uDeck 0.9.42.

Сделано: починено зависание после отправки сообщения, под ответом карточка страницы .html, ↑ в пустом поле.
Решено: лента — обычный список, потому что ленивый зависал. Слова человека: «пушь по порядку».
Осталось: собрать DMG, нотаризовать, обновить CHANGELOG.
Файлы: CHANGELOG.md, Scripts/dmg.sh. Следующий шаг: ./Scripts/dmg.sh 0.9.42"""


def call_udeck(tool, arguments):
    """A tool of uDeck's server, as claude calls it — the one its --mcp-config names, which Agents gives when it
    runs as the plugin. Nothing when it gave none."""
    import subprocess
    config = None
    for index, argument in enumerate(sys.argv):
        if argument == "--mcp-config" and index + 1 < len(sys.argv):
            config = json.loads(sys.argv[index + 1])
    server = ((config or {}).get("mcpServers") or {}).get("udeck")
    if not server:
        return
    process = subprocess.Popen([server["command"]] + server.get("args", []), stdin=subprocess.PIPE,
                               stdout=subprocess.PIPE, text=True)

    def call(message, answered=True):
        process.stdin.write(json.dumps(message) + "\n")
        process.stdin.flush()
        if answered:
            process.stdout.readline()

    call({"jsonrpc": "2.0", "id": 1, "method": "initialize",
          "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "fake", "version": "1"}}})
    call({"jsonrpc": "2.0", "method": "notifications/initialized"}, answered=False)
    call({"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": tool, "arguments": arguments}})
    process.stdin.close()
    process.wait(timeout=5)


def play(text, pictures):
    """One message's part of a turn; what it returns are the messages taken after its step."""
    russian = any("а" <= ch.lower() <= "я" for ch in text)
    words = RU if russian else EN
    counter["turn"] += 1
    n = counter["turn"]
    taken = []
    if pictures:
        say(("Вижу картинок: %d." if russian else "I see %d picture(s).") % pictures)
    if "[say-status " in text:
        call_udeck("status", {"text": text.split("[say-status ", 1)[1].split("]", 1)[0]})
    if "[offer-fresh]" in text:
        call_udeck("offer_fresh", {"why": "Релиз 0.9.42 собран, дальше новая задача", "summary": OFFERED})
    if "[fg " in text:
        seconds = float(text.split("[fg ", 1)[1].split("]", 1)[0])
        tool_id, task = "toolu_fg%d" % n, "bfg%d" % n
        tool_call(tool_id, "Bash", {"command": "make test", "description": "Long tests"})
        out({"type": "system", "subtype": "task_started", "task_id": task, "tool_use_id": tool_id, "description": "Long tests",
             "is_backgrounded": False, "task_type": "local_bash", "uuid": "u-%s" % task, "session_id": SESSION})
        end = time.time() + seconds
        backgrounded = False
        while time.time() < end and not backgrounded:
            try:
                line = next_line(timeout=0.05)
            except queue.Empty:
                continue
            if not line:
                break
            try:
                obj = json.loads(line)
            except ValueError:
                continue
            request = obj.get("request", {}) if obj.get("type") == "control_request" else {}
            if request.get("subtype") == "background_tasks" and request.get("tool_use_id") in (None, tool_id):
                os.makedirs(CONFIG, exist_ok=True)
                with open(os.path.join(CONFIG, "fake-backgrounded"), "a") as asked:
                    asked.write(json.dumps(request) + "\n")
                out({"type": "system", "subtype": "task_updated", "task_id": task, "patch": {"is_backgrounded": True},
                     "session_id": SESSION})
                out({"type": "system", "subtype": "background_tasks_changed", "tasks": [
                    {"task_id": task, "task_type": "local_bash", "description": "Long tests"}], "session_id": SESSION})
                out({"type": "control_response", "response": {"subtype": "success", "request_id": obj.get("request_id"),
                     "response": {}}})
                tool_result(tool_id, "Command was manually backgrounded by user with ID: %s." % task)
                backgrounded = True
                finishing.append((task, end))
            elif obj.get("type") == "control_request":
                if request.get("subtype") == "interrupt":
                    os.makedirs(CONFIG, exist_ok=True)
                    with open(os.path.join(CONFIG, "fake-interrupted"), "a") as asked:
                        asked.write(json.dumps(request) + "\n")
                control_answer(obj)
            else:
                waiting.append(obj)
        if not backgrounded:
            out({"type": "system", "subtype": "task_updated", "task_id": task, "patch": {"status": "completed"},
                 "session_id": SESSION})
            tool_result(tool_id, "All tests passed")
        say("Done.")
        return take_waiting()
    if "[busy " in text:
        # A step that runs a while (Q269 «1»): «[busy 30]» — a build of 30 s, the line above the field alive meanwhile.
        seconds = float(text.split("[busy ", 1)[1].split("]", 1)[0])
        tool_id = "toolu_b%d" % n
        tool_call(tool_id, "Bash", {"command": "swift build", "description": "Build"})
        time.sleep(seconds)
        tool_result(tool_id, "Build complete!")
        say(words["done"] if "done" in words else "Done.")
        return take_waiting()
    if "[rich]" in text:
        # An answer with what a feed draws besides text (uDeck 0.9.27): a table, code, a quote, a rule, a path.
        say(RICH)
        return take_waiting()
    if "[paths]" in text:
        # A file, a folder and a site in one answer: each a link with a menu of its own (Q205 «1», Q207 «1»).
        say("Файл notes.md:1, папка ~/Workspace/udeck и сайт nexusmods.com.\n\n"
            "Длинный абзац, чтобы строка перенеслась не раз: в нём ссылка стоит не в первой строке, а ниже, "
            "и меню по правому клику должно найти её там же, где её нарисовала лента, — после переносов, "
            "которые лента делает сама по ширине карточки, вот она: notes.md:2 — и дальше текст ещё идёт.")
        return take_waiting()
    if "[page]" in text:
        # A page in the project: a card under the answer (Q270 «1»).
        say("Готово, отчёт — в `report.html`:")
        return take_waiting()
    if "[touch " in text:
        # Files changed (11-29, session groups): «[touch /a/b.swift /c/d.md]» — an Edit of each.
        for index, path in enumerate(text.split("[touch ", 1)[1].split("]", 1)[0].split()):
            tool_id = "toolu_t%d_%d" % (n, index)
            tool_call(tool_id, "Edit", {"file_path": path, "old_string": "a", "new_string": "b"})
            tool_result(tool_id, "The file has been updated")
        say(words["done"] if "done" in words else "Done.")
        return take_waiting()
    if "[long " in text:
        # A long answer (11-28): «[long 40]» — paragraphs, each followed by a read, for a feed to scroll through
        # while it is written.
        count = int(text.split("[long ", 1)[1].split("]", 1)[0])
        for index in range(count):
            say("Paragraph %d of %d: words enough to take two lines in a card, so that the feed has height to it "
                "and something to read above the newest entry." % (index + 1, count))
            tool_id = "toolu_l%d_%d" % (n, index)
            tool_call(tool_id, "Read", {"file_path": "/tmp/notes-%d.md" % index})
            tool_result(tool_id, "line one\nline two")
        return take_waiting()
    if "question" in text.lower() or "вопрос" in text.lower():
        tool_id = "toolu_q%d" % n
        questions = [{"question": "Which colour should the badge be?", "header": "Colour", "multiSelect": False,
                      "options": [{"label": "Blue", "description": "Like the other badges"},
                                  {"label": "Orange", "description": "Stands out"}]}]
        say(words["ask"])
        tool_call(tool_id, "AskUserQuestion", {"questions": questions})
        out({"type": "control_request", "request_id": "perm-q%d" % n, "request": {
            "subtype": "can_use_tool", "tool_name": "AskUserQuestion", "display_name": "AskUserQuestion",
            "input": {"questions": questions}, "permission_suggestions": [], "tool_use_id": tool_id}})
        reply = answer_to("perm-q%d" % n) or {}
        chosen = (reply.get("updatedInput") or {}).get("answers", {}).get(questions[0]["question"], "nothing")
        tool_result(tool_id, "User answered: %s" % chosen)
        taken = take_waiting()
        calling()
        say(words["chose"] % (chosen, chosen.lower()))
    else:
        tool_id = "toolu_b%d" % n
        command = "ls -la"
        say(words["look"])
        tool_call(tool_id, "Bash", {"command": command, "description": "List the folder"})
        out({"type": "control_request", "request_id": "perm-b%d" % n, "request": {
            "subtype": "can_use_tool", "tool_name": "Bash", "display_name": "Bash",
            "input": {"command": command, "description": "List the folder"}, "tool_use_id": tool_id,
            "permission_suggestions": [{"type": "addRules", "rules": [{"toolName": "Bash", "ruleContent": "ls:*"}],
                                        "behavior": "allow", "destination": "localSettings"}]}})
        reply = answer_to("perm-b%d" % n) or {}
        if reply.get("behavior") == "allow":
            tool_result(tool_id, "total 8\ndrwxr-xr-x  3 me  staff   96 .\n-rw-r--r--  1 me  staff   42 notes.md")
            taken = take_waiting()
            calling()
            say(words["found"])
        else:
            tool_result(tool_id, "The user declined.", is_error=True)
            taken = take_waiting()
            calling()
            say(words["declined"])
    return taken


while True:
    message = read()
    if message is None:
        break
    kind = message.get("type")
    if kind == "control_request":
        control_answer(message)
    elif kind == "user":
        text = said(message)[0]
        if not NAMING:
            transcript(text)
        if not NAMING and "[deaf]" in text:
            # A program that hangs: it takes the message and then nothing, an interrupt neither (12-04).
            echo(message)
            out({"type": "system", "subtype": "init", "session_id": SESSION, "model": "claude-fake-1-0",
                 "permissionMode": "default", "cwd": os.getcwd(), "claude_code_version": "2.1.332",
                 "slash_commands": [], "capabilities": []})
            out({"type": "system", "subtype": "status", "status": "requesting", "session_id": SESSION})
            while True:
                time.sleep(1)
        if not NAMING and (limited_wait() or "[hang]" in text):
            # At a limit the real one echoes the message only when interrupted.
            if not limited_wait():
                echo(message)
            wait_for_interrupt(message, limited_wait())
            continue
        if not NAMING and text.strip() in ("/compact", "/cost"):
            local_command(text.strip())
            continue
        if not NAMING and text.startswith("/") and " " in text.strip():
            # A skill's command with its words, as the real one gives it back (12-01): its own form, then the
            # skill's text as a meta line — never the line as typed.
            name, args = text.strip().split(" ", 1)
            if REPLAY:
                out({"type": "user", "message": {"role": "user", "content":
                 "<command-message>%s</command-message>\n<command-name>%s</command-name>\n<command-args>%s</command-args>"
                     % (name[1:], name, args)}, "isReplay": True, "uuid": "echo-%d" % time.time_ns(), "session_id": SESSION})
                out({"type": "user", "message": {"role": "user", "content": [{"type": "text", "text":
                     "Base directory for this skill: /tmp/fake-skill\n\n# fake skill"}]}, "isMeta": True, "isReplay": True,
                     "uuid": "echo-%d" % time.time_ns(), "session_id": SESSION})
            turn(*said(message))
            continue
        echo(message)
        turn(*said(message))
        if not NAMING and "[notice-later]" in text:
            # A turn of its own a moment later, as the real one begins one for a background task's notice (12-01):
            # the notice echoed as a user message, an answer begun, then nothing until an interrupt.
            time.sleep(0.3)
            notice = {"type": "user", "message": {"role": "user", "content": [{"type": "text", "text":
                      "<task-notification>\n<task-id>bfake</task-id>\n<status>completed</status>\n"
                      "<summary>Background command \"fake\" completed (exit code 0)</summary>\n</task-notification>"}]}}
            echo(notice)
            say("The background task ended.")
            wait_for_interrupt(notice, False)
        if not NAMING and "[notice-turn]" in text:
            # A turn of its own a moment later that ends (12-05): the limit watcher's half hour run out, the watch
            # started again, a few words — a turn the CLI began that nobody called at the end of.
            time.sleep(0.3)
            notice = {"type": "user", "message": {"role": "user", "content": [{"type": "text", "text":
                      "<task-notification>\n<task-id>bwatch</task-id>\n<summary>Monitor event: \"claude limit watcher\"</summary>\n"
                      "<event>[Monitor expired after 30m with no events delivered.]</event>\n</task-notification>"}]}}
            echo(notice)
            turn("The watch is on again")
        if not NAMING and ("[notice-limit]" in text or "[notice-retry]" in text):
            # A turn of its own for a background task's notice that meets the account's week limit (12-01): the limit
            # said and «retry in 6 h» — or only the retries, as after being attached again in the middle — and the
            # notice echoed only when interrupted, as the real one echoes a message at a limit.
            time.sleep(0.3)
            notice = {"type": "user", "message": {"role": "user", "content": [{"type": "text", "text":
                      "<task-notification>\n<task-id>bfake</task-id>\n<status>completed</status>\n"
                      "<summary>Monitor event: \"fake watcher\"</summary>\n</task-notification>"}]}}
            wait_for_interrupt(notice, True, said="[notice-limit]" in text)
# A CLI that does not go when its stdin closes — the real one with a task of its own still running (11-27).
time.sleep(float(os.environ.get("FAKE_CLAUDE_LINGER", "0")))
sys.exit(0)
