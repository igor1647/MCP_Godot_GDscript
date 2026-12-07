"""Standalone TCP connectivity check for the Godot MCP editor plugin."""
import argparse
import json
import socket
import sys

HOST = "127.0.0.1"
TIMEOUT = 5.0


def send_command(port: int, command: str, params: dict) -> dict:
    payload = (json.dumps({"command": command, "params": params}, ensure_ascii=False) + "\n").encode("utf-8")
    buf = bytearray()
    with socket.create_connection((HOST, port), timeout=TIMEOUT) as sock:
        sock.settimeout(TIMEOUT)
        sock.sendall(payload)
        while b"\n" not in buf:
            chunk = sock.recv(65536)
            if not chunk:
                break
            buf.extend(chunk)
    line = bytes(buf).split(b"\n", 1)[0].decode("utf-8", errors="replace").strip()
    if not line:
        raise ValueError("Empty response from Godot (connection closed)")
    return json.loads(line)


def main() -> int:
    parser = argparse.ArgumentParser(description="Check NDJSON TCP bridge to Godot MCP plugin.")
    parser.add_argument("--port", type=int, default=9080, help="TCP port (default: 9080)")
    args = parser.parse_args()

    try:
        for cmd, params in [("get_scene_tree", {}), ("get_editor_logs", {"lines": 10})]:
            resp = send_command(args.port, cmd, params)
            print(f"--- {cmd} ---")
            print(json.dumps(resp, ensure_ascii=False, indent=2))
        return 0
    except (ConnectionRefusedError, TimeoutError, socket.timeout):
        print(
            f"Godot editor not running or plugin disabled (failed to connect to {HOST}:{args.port}).",
            file=sys.stderr,
        )
        return 1
    except OSError as exc:
        print(f"TCP error connecting to {HOST}:{args.port}: {exc}", file=sys.stderr)
        return 1
    except ValueError as exc:
        print(f"Invalid response from {HOST}:{args.port}: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
