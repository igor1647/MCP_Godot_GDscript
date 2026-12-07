@tool
extends EditorPlugin

const HOST := "127.0.0.1"
const PORT := 9080
const MAX_BUFFER_BYTES := 4 * 1024 * 1024
const LOG_PATH := "user://logs/godot.log"

var _server: TCPServer = null
var _clients: Array[Dictionary] = []  # {"peer": StreamPeerTCP, "buffer": PackedByteArray}


func _enter_tree() -> void:
	_server = TCPServer.new()
	var err := _server.listen(PORT, HOST)
	if err != OK:
		push_error("[GodotMCP] Cannot listen on %s:%d (error %d). Is the port busy?" % [HOST, PORT, err])
		_server = null
		return
	print("[GodotMCP] Listening on %s:%d" % [HOST, PORT])


func _exit_tree() -> void:
	for client in _clients:
		(client["peer"] as StreamPeerTCP).disconnect_from_host()
	_clients.clear()
	if _server != null:
		_server.stop()
		_server = null
	print("[GodotMCP] Server stopped")


func _process(_delta: float) -> void:
	if _server == null:
		return
	while _server.is_connection_available():
		var new_peer: StreamPeerTCP = _server.take_connection()
		if new_peer != null:
			new_peer.set_no_delay(true)
			_clients.append({"peer": new_peer, "buffer": PackedByteArray()})

	for i in range(_clients.size() - 1, -1, -1):
		var client: Dictionary = _clients[i]
		var peer: StreamPeerTCP = client["peer"]
		peer.poll()
		var status := peer.get_status()
		if status == StreamPeerTCP.STATUS_CONNECTING:
			continue
		if status != StreamPeerTCP.STATUS_CONNECTED:
			_clients.remove_at(i)
			continue
		# PackedByteArray is a value type: copy out, modify, write back.
		var buffer: PackedByteArray = client["buffer"]
		var available := peer.get_available_bytes()
		if available > 0:
			var chunk: Array = peer.get_partial_data(available)
			if chunk[0] == OK:
				buffer.append_array(chunk[1])
		var nl := buffer.find(10)  # '\n'
		while nl != -1:
			var line := buffer.slice(0, nl).get_string_from_utf8().strip_edges()
			buffer = buffer.slice(nl + 1)
			if not line.is_empty():
				_send(peer, _handle_request(line))
			nl = buffer.find(10)
		if buffer.size() > MAX_BUFFER_BYTES:
			_send(peer, _err("Request too large (no newline within %d bytes)" % MAX_BUFFER_BYTES))
			peer.disconnect_from_host()
			_clients.remove_at(i)
			continue
		client["buffer"] = buffer


func _send(peer: StreamPeerTCP, response: Dictionary) -> void:
	peer.put_data((JSON.stringify(response) + "\n").to_utf8_buffer())


func _ok(result: Variant) -> Dictionary:
	return {"ok": true, "result": result}


func _err(message: String) -> Dictionary:
	return {"ok": false, "error": message}


func _handle_request(line: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(line) != OK:
		return _err("Invalid JSON: %s" % json.get_error_message())
	var req = json.data
	if typeof(req) != TYPE_DICTIONARY:
		return _err("Request must be a JSON object")
	var command := str(req.get("command", ""))
	var params: Dictionary = {}
	if typeof(req.get("params")) == TYPE_DICTIONARY:
		params = req["params"]
	match command:
		"get_scene_tree":
			return _cmd_get_scene_tree()
		"run_scene":
			return _cmd_run_scene(params)
		"stop_scene":
			return _cmd_stop_scene()
		"get_viewport_screenshot":
			return _cmd_get_viewport_screenshot(params)
		"get_editor_logs":
			return _cmd_get_editor_logs(params)
		"run_editor_script":
			return _cmd_run_editor_script(params)
	return _err("Unknown command: '%s'" % command)


# 1
func _cmd_get_scene_tree() -> Dictionary:
	var root := EditorInterface.get_edited_scene_root()
	if root == null:
		return _err("No scene is currently open in the editor")
	return _ok({"scene_path": root.scene_file_path, "root": _node_to_dict(root, root)})


func _node_to_dict(node: Node, root: Node) -> Dictionary:
	var d := {
		"name": String(node.name),
		"class": node.get_class(),
		"path": String(root.get_path_to(node)),
	}
	if node.is_inside_tree():
		if node is Node3D:
			var n3 := node as Node3D
			d["global_position"] = _vec3(n3.global_position)
			d["global_rotation_degrees"] = _vec3(n3.global_rotation_degrees)
		elif node is Node2D:
			var n2 := node as Node2D
			d["global_position"] = [n2.global_position.x, n2.global_position.y]
			d["global_rotation_degrees"] = n2.global_rotation_degrees
		elif node is Control:
			var c := node as Control
			d["global_position"] = [c.global_position.x, c.global_position.y]
			d["global_rotation_degrees"] = c.rotation_degrees
	var attached = node.get_script()
	d["script"] = attached.resource_path if attached is Script else ""
	var children: Array = []
	for child in node.get_children():
		children.append(_node_to_dict(child, root))
	if not children.is_empty():
		d["children"] = children
	return d


func _vec3(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


# 2
func _cmd_run_scene(params: Dictionary) -> Dictionary:
	var raw = params.get("scene_path", "")
	var scene_path := "" if raw == null else str(raw).strip_edges()
	if scene_path.is_empty():
		var main_scene := str(ProjectSettings.get_setting("application/run/main_scene", ""))
		if main_scene.is_empty():
			return _err("Main scene is not set (Project Settings > Application > Run > Main Scene). Pass scene_path instead.")
		EditorInterface.play_main_scene()
		return _ok("Playing main scene: %s" % main_scene)
	if not ResourceLoader.exists(scene_path):
		return _err("Scene not found: %s" % scene_path)
	EditorInterface.play_custom_scene(scene_path)
	return _ok("Playing scene: %s" % scene_path)


# 3
func _cmd_stop_scene() -> Dictionary:
	if not EditorInterface.is_playing_scene():
		return _ok("No scene is running")
	EditorInterface.stop_playing_scene()
	return _ok("Scene stopped")


# 4
func _cmd_get_viewport_screenshot(params: Dictionary) -> Dictionary:
	var raw = params.get("path", "")
	var path := "" if raw == null else str(raw).strip_edges()
	if path.is_empty():
		path = "user://mcp_viewport.png"
	var viewport := EditorInterface.get_editor_viewport_3d(0)
	if viewport == null:
		return _err("3D editor viewport is not available")
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty():
		return _err("Viewport image is empty. Open the 3D tab in the editor and try again.")
	var global_path := ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(global_path.get_base_dir())
	var err := image.save_png(global_path)
	if err != OK:
		return _err("Failed to save PNG to %s (error %d)" % [global_path, err])
	return _ok({"path": global_path, "width": image.get_width(), "height": image.get_height()})


# 5
func _cmd_get_editor_logs(params: Dictionary) -> Dictionary:
	var count := clampi(int(params.get("lines", 50)), 1, 5000)
	var global_path := ProjectSettings.globalize_path(LOG_PATH)
	if not FileAccess.file_exists(global_path):
		return _err("Log file not found: %s (enable Project Settings > Debug > File Logging)" % global_path)
	var f := FileAccess.open(global_path, FileAccess.READ)
	if f == null:
		return _err("Cannot open log file %s (error %d)" % [global_path, FileAccess.get_open_error()])
	var text := f.get_as_text()
	f.close()
	return _ok({"path": global_path, "lines": _tail(text, count)})


func _tail(text: String, count: int) -> String:
	var all_lines := text.replace("\r\n", "\n").split("\n")
	if all_lines.size() > 0 and all_lines[all_lines.size() - 1].is_empty():
		all_lines.remove_at(all_lines.size() - 1)
	return "\n".join(all_lines.slice(maxi(0, all_lines.size() - count)))


func _read_log_tail(count: int) -> String:
	var f := FileAccess.open(ProjectSettings.globalize_path(LOG_PATH), FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return _tail(text, count)


# 6
func _cmd_run_editor_script(params: Dictionary) -> Dictionary:
	var raw = params.get("gdscript_code", "")
	var code := "" if raw == null else str(raw).replace("\r\n", "\n")
	if code.strip_edges().is_empty():
		return _err("gdscript_code is empty")
	# Match user's indentation style to avoid 'mixed tabs and spaces' errors.
	var indent := "\t"
	for l in code.split("\n"):
		if l.begins_with(" "):
			indent = "    "
			break
		if l.begins_with("\t"):
			break
	var src := "@tool\nextends RefCounted\n\nfunc run():\n" + indent + "pass\n"
	for l in code.split("\n"):
		src += indent + l + "\n"
	var script := GDScript.new()
	script.source_code = src
	var err := script.reload()
	if err != OK:
		return _err("GDScript compilation failed (error %d).\n--- Log tail ---\n%s\n--- Source ---\n%s" % [err, _read_log_tail(10), src])
	var instance = script.new()
	var result = instance.call("run")
	return _ok(_jsonable(result))


func _jsonable(value: Variant) -> Variant:
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING:
			return value
		TYPE_STRING_NAME, TYPE_NODE_PATH:
			return str(value)
		TYPE_ARRAY:
			var arr: Array = []
			for item in value:
				arr.append(_jsonable(item))
			return arr
		TYPE_DICTIONARY:
			var dict := {}
			for key in value:
				dict[str(key)] = _jsonable(value[key])
			return dict
		TYPE_OBJECT:
			return str(value) if is_instance_valid(value) else null
	return var_to_str(value)
