#!/usr/bin/env python3
"""A tiny stdio MCP server for the real-Codex checks: one tool, `ping`, with no `readOnlyHint` — so
Codex asks the person before each call (codex 0.160, measured 12-01). Answers `pong <n>`.

    probe-mcp.py
"""
import json
import sys

calls = 0
for line in sys.stdin:
    try:
        message = json.loads(line)
    except ValueError:
        continue
    if message.get("id") is None:
        continue
    method = message.get("method")
    if method == "initialize":
        result = {"protocolVersion": (message.get("params") or {}).get("protocolVersion", "2025-06-18"),
                  "capabilities": {"tools": {}}, "serverInfo": {"name": "probe", "version": "1.0.0"}}
    elif method == "tools/list":
        result = {"tools": [{"name": "ping", "description": "Answers pong and a number.",
                             "inputSchema": {"type": "object", "properties": {}}}]}
    elif method == "tools/call":
        calls += 1
        result = {"content": [{"type": "text", "text": "pong %d" % calls}]}
    elif method == "ping":
        result = {}
    else:
        sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": message["id"],
                                     "error": {"code": -32601, "message": "no method " + str(method)}}) + "\n")
        sys.stdout.flush()
        continue
    sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": message["id"], "result": result}) + "\n")
    sys.stdout.flush()
