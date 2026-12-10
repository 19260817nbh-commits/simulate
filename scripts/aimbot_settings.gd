extends RefCounted


static func workspace() -> String:
	return ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()


static func helper(name: String) -> String:
	return ProjectSettings.globalize_path("res://tools/linux/").path_join(name)


static func settings_path() -> String:
	var custom = OS.get_environment("AIMBOT_SETTINGS")
	return resolve(custom, workspace()) if not custom.is_empty() else workspace().path_join("aimbot_connection.json")


static func defaults() -> Dictionary:
	return {"project_dir": "JNU_vision_26_OrinNX", "program": "build_sim/sim_mpc",
		"config": "configs/sim.yaml", "build_command": "bash \"$AIMBOT_BUILD_SCRIPT\"", "debug_draw": false}


static func load_settings() -> Dictionary:
	var path = settings_path()
	if not FileAccess.file_exists(path):
		return {"ok": true, "settings": defaults()}
	var parser = JSON.new()
	if parser.parse(FileAccess.get_file_as_string(path)) != OK or not parser.data is Dictionary:
		return {"ok": false, "message": "连接配置不是有效 JSON：" + path}
	var value: Dictionary = defaults()
	value.merge(parser.data, true)
	for key in ["project_dir", "program", "config", "build_command"]:
		if not value[key] is String:
			return {"ok": false, "message": "连接配置字段必须是文本：" + key}
	if not value.debug_draw is bool:
		return {"ok": false, "message": "debug_draw 必须是 true 或 false"}
	return {"ok": true, "settings": value}


static func resolve(value: String, base: String) -> String:
	if value.is_empty():
		return ""
	if value == "~" or value.begins_with("~/"):
		value = OS.get_environment("HOME") + value.substr(1)
	return (value if value.is_absolute_path() else base.path_join(value)).simplify_path()


static func paths(value: Dictionary) -> Dictionary:
	var repo = resolve(value.project_dir.strip_edges(), workspace())
	return {"repo": repo, "program": resolve(value.program.strip_edges(), repo),
		"config": resolve(value.config.strip_edges(), repo)}


static func validate(value: Dictionary, require_program: bool = true) -> String:
	var found = paths(value)
	if value.project_dir.strip_edges().is_empty() or not DirAccess.dir_exists_absolute(found.repo):
		return "代码目录不存在：" + found.repo
	if value.program.strip_edges().is_empty():
		return "请选择要连接的程序。"
	if require_program and not FileAccess.file_exists(found.program):
		return "程序不存在；请检查路径或点击构建并连接：" + found.program
	if not found.config.is_empty() and not FileAccess.file_exists(found.config):
		return "配置文件不存在：" + found.config
	return ""


static func save_settings(value: Dictionary) -> Error:
	var path = settings_path()
	var file = FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(value, "  ") + "\n")
	file.close()
	return DirAccess.rename_absolute(path + ".tmp", path)
