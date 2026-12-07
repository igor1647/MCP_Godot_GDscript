[Русский](README.ru.md) | **English**

# Godot MCP Bridge

A lightweight, two-component MCP bridge connecting AI agents (Antigravity or any stdio MCP client) to the standard Godot 4.2+ editor. The Godot side is written strictly in pure GDScript (no C# or .NET required), and the MCP side is a compact Python `FastMCP` stdio server.

## Architecture

```mermaid
flowchart LR
    A["Antigravity / MCP client"] -- "stdio JSON-RPC" --> B["godot_mcp_server.py"]
    B -- "TCP NDJSON 127.0.0.1:9080" --> C["Godot editor plugin"]
    C --> D["EditorInterface"]
```

## Available Tools

| Tool | Parameters | Description |
| --- | --- | --- |
| `get_scene_tree` | — | Returns the node hierarchy of the currently open scene (`name`, `class`, `global_position`, `global_rotation_degrees`, `script`). |
| `run_scene` | `scene_path: str = ""` | Runs a scene (`res://...`); if omitted, runs the project's main scene. |
| `stop_scene` | — | Stops the scene currently running from the editor. |
| `get_viewport_screenshot` | `save_path: str = "user://mcp_viewport.png"` | Captures the active 3D editor viewport to PNG and returns the absolute file path. |
| `get_editor_logs` | `lines: int = 50` | Reads the last `N` lines from `user://logs/godot.log`. |
| `run_editor_script` | `gdscript_code: str` | Wraps GDScript into a function body (`EditorInterface` is available) and executes it; use `return <value>` to return data. |

## Requirements

- **Godot 4.2+** (standard build, GDScript only)
- **Python 3.10+**
- **`mcp` Python package (1.x)** — pinned to `<2` in `mcp_server/requirements.txt` because `mcp` 2.x renamed `FastMCP` to `MCPServer`

## Installation

### 1. Godot Plugin

1. Copy `addons/godot_mcp` into `<your_godot_project>/addons/godot_mcp`.
2. Open your project in Godot and go to **Project → Project Settings → Plugins**.
3. Enable **Godot MCP**.
4. Check the **Output** panel — you should see:
   ```text
   [GodotMCP] Listening on 127.0.0.1:9080
   ```

### 2. Python MCP Server

Clone this repository anywhere on your machine and install the dependency (optionally inside a virtual environment):

```bash
git clone <REPO_URL>
cd godot_mcp
pip install -r mcp_server/requirements.txt
```

If you use a `venv`, point `"command"` in your MCP config to that virtual environment's `python` executable.

### 3. Verify the TCP Connection

With Godot open and the plugin enabled, run:

```bash
python mcp_server/test_connection.py
```

On success it prints JSON with the current scene tree and log tail. If you see `Godot editor not running or plugin disabled`, make sure the Godot editor is open and **Godot MCP** is enabled.

### 4. Configure Antigravity

Edit your global Antigravity MCP config file:
- **Windows:** `%USERPROFILE%\.gemini\config\mcp_config.json`
- **macOS / Linux:** `~/.gemini/config/mcp_config.json`

> [!WARNING]
> Do **not** put it into `~/.gemini/antigravity/mcp_config.json` — that is a legacy copy and is not read by Antigravity.

Merge the `"godot"` entry from [`mcp_config.example.json`](mcp_config.example.json) into the existing `"mcpServers"` object (do not overwrite your other servers):

```json
"godot": {
  "command": "python",
  "args": [
    "/ABSOLUTE/PATH/TO/godot_mcp/mcp_server/godot_mcp_server.py"
  ],
  "env": {
    "PYTHONUTF8": "1",
    "PYTHONIOENCODING": "utf-8",
    "PYTHONUNBUFFERED": "1"
  }
}
```

Path notes:
- Always use an **absolute path** in `"args"`. On Windows, escape backslashes (`C:\\path\\to\\...`) or use forward slashes (`C:/path/to/...`).
- If `python` is not on your `PATH`, set `"command"` to the full path of your Python interpreter (find it with `where python` on Windows or `which python3` on macOS/Linux). On Windows, avoid the `WindowsApps\python.exe` Microsoft Store stub.
- After saving, open **Additional Options (...) → MCP Servers** in Antigravity and refresh (or restart Antigravity).

### Other MCP Clients

Any stdio-capable MCP client (such as Claude Desktop or Cursor) can use the same `"command"`, `"args"`, and `"env"` block in its MCP configuration file.

## Protocol (NDJSON over TCP)

- Transport: TCP on `127.0.0.1:9080`, newline-delimited JSON (`\n` at the end of each message).
- Request: `{"command": "<name>", "params": {...}}\n`
- Response: `{"ok": true, "result": ...}\n` or `{"ok": false, "error": "..."}\n`
- The Python server opens one TCP connection per tool call with a 5-second timeout.

## Troubleshooting

- **Server does not appear in Antigravity's MCP list:** Check that you edited `.gemini/config/mcp_config.json` (not `.gemini/antigravity/mcp_config.json`), validate JSON syntax, and test the command directly in a terminal (`<command> <args>`). It should wait silently for stdin (press `Ctrl+C` to exit).
- **`Error: cannot connect to Godot editor at 127.0.0.1:9080`:** Godot is closed or the **Godot MCP** plugin is disabled in Project Settings.
- **Port 9080 is already in use:** Godot Output will log an error on enable. Change `PORT` in both `addons/godot_mcp/plugin.gd` and `mcp_server/godot_mcp_server.py`.
- **`Viewport image is empty`:** Switch to the **3D** viewport tab in the Godot editor and try again.
- **`Log file not found`:** Enable **Project → Project Settings → Debug → File Logging**.
- **`ModuleNotFoundError: No module named 'mcp.server.fastmcp'`:** `mcp` 2.x was installed instead of 1.x; reinstall with `pip install -r mcp_server/requirements.txt`.

## Security

- The plugin binds strictly to `127.0.0.1` (localhost only).
- `run_editor_script` executes arbitrary GDScript inside the editor — only enable the plugin in projects where you trust the connected agent.
- Runtime errors inside `run_editor_script` cannot be caught by GDScript; they appear in editor logs (`get_editor_logs`) and the tool returns `null`.

## License

[MIT](LICENSE)
