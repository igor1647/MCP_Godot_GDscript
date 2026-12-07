"""Godot MCP server: stdio FastMCP <-> NDJSON TCP bridge to the Godot editor plugin (127.0.0.1:9080)."""
import json
import os
import socket
import sys

if sys.platform == "win32":
    # Force UTF-8 and binary (no \n -> \r\n translation) std streams so JSON-RPC framing stays intact.
    try:
        import msvcrt
        for stream in (sys.stdin, sys.stdout, sys.stderr):
            msvcrt.setmode(stream.fileno(), os.O_BINARY)
    except Exception:
        pass
    for stream in (sys.stdin, sys.stdout, sys.stderr):
        try:
            stream.reconfigure(encoding="utf-8", errors="replace", newline="\n" if stream is not sys.stdin else "")
        except Exception:
            pass

from mcp.server.fastmcp import FastMCP

HOST = "127.0.0.1"
PORT = 9080
TIMEOUT = 5.0
MAX_RESPONSE = 32 * 1024 * 1024

mcp = FastMCP("godot")


def _call_godot(command: str, params: dict | None = None) -> str:
    payload = (json.dumps({"command": command, "params": params or {}}, ensure_ascii=False) + "\n").encode("utf-8")
    buf = bytearray()
    try:
        with socket.create_connection((HOST, PORT), timeout=TIMEOUT) as sock:
            sock.settimeout(TIMEOUT)
            sock.sendall(payload)
            while b"\n" not in buf:
                chunk = sock.recv(65536)
                if not chunk:
                    break
                buf.extend(chunk)
                if len(buf) > MAX_RESPONSE:
                    return "Error: response from Godot is too large."
    except ConnectionRefusedError:
        return (f"Error: cannot connect to Godot editor at {HOST}:{PORT}. "
                "Make sure the Godot editor is open and the 'Godot MCP' plugin is enabled "
                "(Project > Project Settings > Plugins).")
    except (socket.timeout, TimeoutError):
        return f"Error: Godot editor did not respond within {TIMEOUT:.0f} s."
    except OSError as e:
        return f"Error: connection to Godot failed: {e}"
    line = bytes(buf).split(b"\n", 1)[0].decode("utf-8", errors="replace").strip()
    if not line:
        return "Error: empty response from Godot (connection closed)."
    try:
        resp = json.loads(line)
    except json.JSONDecodeError:
        return f"Error: invalid JSON from Godot: {line[:500]}"
    if not resp.get("ok"):
        return f"Godot error: {resp.get('error', 'unknown error')}"
    result = resp.get("result")
    return result if isinstance(result, str) else json.dumps(result, ensure_ascii=False, indent=2)


@mcp.tool()
def get_scene_tree() -> str:
    """Return the node hierarchy of the scene open in the Godot editor (name, class, global_position, global_rotation_degrees, script)."""
    return _call_godot("get_scene_tree")


@mcp.tool()
def run_scene(scene_path: str = "") -> str:
    """Run a scene in Godot. scene_path like 'res://levels/main.tscn'; empty runs the project's main scene."""
    return _call_godot("run_scene", {"scene_path": scene_path})


@mcp.tool()
def stop_scene() -> str:
    """Stop the scene currently running from the Godot editor."""
    return _call_godot("stop_scene")


@mcp.tool()
def get_viewport_screenshot(save_path: str = "user://mcp_viewport.png") -> str:
    """Save the active 3D editor viewport to PNG and return the absolute file path."""
    return _call_godot("get_viewport_screenshot", {"path": save_path})


@mcp.tool()
def get_editor_logs(lines: int = 50) -> str:
    """Return the last N lines of user://logs/godot.log (errors, warnings, print output)."""
    return _call_godot("get_editor_logs", {"lines": lines})


@mcp.tool()
def run_editor_script(gdscript_code: str) -> str:
    """Execute GDScript inside the Godot editor. The code becomes the body of a function
    (EditorInterface is available); use `return <value>` to get a result back."""
    return _call_godot("run_editor_script", {"gdscript_code": gdscript_code})


if __name__ == "__main__":
    mcp.run(transport="stdio")
