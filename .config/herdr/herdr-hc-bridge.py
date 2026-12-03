#!/usr/bin/env python3
"""Show the agents of every running herdr (TUI) session in the Herdr desktop app (hc).

  sync [--once]             keep one read-only mirror terminal per herdr agent,
                            each in its own app Space named "<session> · <dir>"
  mirror <session> <agent>  (run by sync) report the agent's state to hc and
                            show its screen; exits when the agent is gone

Mirrors never send input to the agent. The app lists only terminals placed in
a Space of its layout document (hc doc "herdr-app"), so sync adds a Space for
each mirror and removes it once the mirror has ended. The IDs of the Spaces it
created are kept in STATE, so Spaces made by hand are never touched.
"""
import hashlib
import json
import os
import re
import secrets
import subprocess
import sys
import time

HERDR = "/opt/homebrew/bin/herdr"
HC = os.path.expanduser("~/.local/bin/herdr-core")
STATE = os.path.expanduser("~/.local/state/herdr-hc-bridge/spaces.json")
LAYOUT_DOC = "herdr-app"
STATES = {"idle", "working", "done", "blocked"}


def run_json(argv):
    out = subprocess.run(argv, capture_output=True, text=True, timeout=20)
    if out.returncode != 0:
        return None
    try:
        return json.loads(out.stdout)
    except json.JSONDecodeError:
        return None


def hc_rpc(method, params):
    request = json.dumps({"jsonrpc": "2.0", "id": 1, "method": method, "params": params})
    proc = subprocess.Popen([HC, "connect"], stdin=subprocess.PIPE,
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    try:
        out, _ = proc.communicate(request + "\n", timeout=20)
    except subprocess.TimeoutExpired:
        proc.kill()
        return None
    for line in out.splitlines():
        reply = json.loads(line)
        if reply.get("id") == 1:
            return reply.get("result")
    return None


def herdr_agents():
    sessions = (run_json([HERDR, "session", "list", "--json"]) or {}).get("sessions", [])
    for session in (s["name"] for s in sessions if s.get("running")):
        data = run_json([HERDR, "--session", session, "agent", "list"])
        for agent in (data or {}).get("result", {}).get("agents", []):
            yield session, agent


def live_terminal(name):
    data = run_json([HC, "get", name, "--json"])
    return data if data and data.get("state") == "live" else None


def ensure_mirrors():
    """Start missing mirrors; return {terminal address: (space name, folder)}."""
    mirrors = {}
    for session, agent in herdr_agents():
        cwd = agent.get("cwd") or os.path.expanduser("~")
        base = os.path.basename(cwd) or agent["name"]
        digest = hashlib.sha1(f"{session}/{agent['name']}".encode()).hexdigest()[:4]
        name = re.sub(r"[^a-z0-9_-]", "-", f"{session}-{base}".lower())[:27] + "-" + digest
        if not live_terminal(name):
            subprocess.run(
                [HC, "run", "--bg", "--no-parent", "--no-notify", "--rm",
                 "--name", name, "--cwd", cwd,
                 "--", sys.executable, os.path.abspath(__file__),
                 "mirror", session, agent["name"]],
                capture_output=True, timeout=20,
            )
        terminal = live_terminal(name)
        if terminal:
            mirrors[terminal["address"]] = (f"{session} · {base}", cwd)
    return mirrors


def new_space(terminal, space_name, folder):
    tab_id = "tb" + secrets.token_hex(16)
    block = {"content": {"terminal": terminal}, "id": "p" + secrets.token_hex(16), "type": "block"}
    return {"folder": folder, "id": "sp" + secrets.token_hex(16), "name": space_name,
            "tabs": [{"id": tab_id, "name": "",
                      "root": {"children": [block], "id": tab_id, "type": "row"}}]}


def terminals_in(space):
    return {block.get("content", {}).get("terminal")
            for tab in space.get("tabs", []) for block in tab["root"].get("children", [])}


def sync_layout(mirrors):
    doc = hc_rpc("doc.get", {"name": LAYOUT_DOC})
    if not doc or not isinstance(doc.get("value"), dict):
        return
    try:
        with open(STATE) as handle:
            owned = set(json.load(handle))
    except (OSError, ValueError):
        owned = set()
    layout = doc["value"]
    spaces = layout.get("spaces", [])
    kept = [s for s in spaces if s["id"] not in owned or terminals_in(s) & mirrors.keys()]
    placed = set().union(*map(terminals_in, kept))
    added = [new_space(t, n, f) for t, (n, f) in mirrors.items() if t not in placed]
    if len(kept) < len(spaces) or added:
        layout["spaces"] = kept + added
        if not hc_rpc("doc.set", {"name": LAYOUT_DOC, "value": layout, "version": doc["version"]}):
            return
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE, "w") as handle:
        json.dump(sorted(owned & {s["id"] for s in kept} | {s["id"] for s in added}), handle)


def sync(once):
    while True:
        sync_layout(ensure_mirrors())
        if once:
            return
        time.sleep(5)


def mirror(session, name):
    reported = None
    while True:
        data = run_json([HERDR, "--session", session, "agent", "get", name])
        agent = (data or {}).get("result", {}).get("agent")
        if not agent:
            return
        state = agent.get("agent_status")
        state = state if state in STATES else "idle"
        if state != reported:
            app = agent.get("agent") or "agent"
            sys.stdout.write(f"\033]7501;state={state}:app={app}\007")
            reported = state
        screen = subprocess.run(
            [HERDR, "--session", session, "agent", "read", name,
             "--source", "visible", "--format", "ansi"],
            capture_output=True, text=True, timeout=20,
        ).stdout
        header = f"[{session}] {agent.get('terminal_title_stripped') or name} | {state} | read-only"
        sys.stdout.write("\033[H\033[2J" + header + "\n" + screen)
        sys.stdout.flush()
        time.sleep(2)


def main(args):
    if args[:1] == ["mirror"] and len(args) == 3:
        mirror(args[1], args[2])
    elif args[:1] == ["sync"]:
        sync("--once" in args)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
