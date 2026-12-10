extends RefCounted

# 管理自瞄进程 sim_mpc 的启动、停止与日志诊断（Linux 专用）。

const AimSettings = preload("res://scripts/aimbot_settings.gd")

var debug_draw = false
var pid: int = -1
var was_started: bool = false
var repo_path: String = ""
var binary_path: String = ""
var config_path: String = ""
var log_path: String = ""
var last_error: String = ""


func locate() -> Dictionary:
	var loaded = AimSettings.load_settings()
	if not loaded.ok:
		return loaded
	var problem: String = AimSettings.validate(loaded.settings)
	if not problem.is_empty():
		return {"ok": false, "message": problem}
	var found: Dictionary = AimSettings.paths(loaded.settings)
	repo_path = found.repo
	binary_path = found.program
	config_path = found.config
	debug_draw = loaded.settings.debug_draw
	return {"ok": true, "repo": repo_path, "binary": binary_path, "config": config_path}


func _quote(value: String) -> String:
	return "'" + value.replace("'", "'\\''") + "'"


func is_running() -> bool:
	if pid <= 0:
		return false
	if not OS.is_process_running(pid):
		pid = -1
		return false
	return true


func start(channel: String, auto_fire: bool = true) -> Dictionary:
	if OS.get_name() != "Linux":
		last_error = "仅支持在 Ubuntu (Linux) 下启动 sim_mpc"
		return {"ok": false, "message": last_error}
	if is_running():
		return {"ok": true, "message": "JNU 自瞄运行中 (PID %d)" % pid}
	var found = locate()
	if not found.get("ok", false):
		last_error = found.get("message", "未找到 sim_mpc")
		return {"ok": false, "message": last_error}
	log_path = "/tmp/sim_mpc_%s.log" % channel
	var arguments: Array[String] = []
	if binary_path.ends_with(".py"):
		arguments.append("python3")
	arguments.append(binary_path)
	if not config_path.is_empty():
		arguments.append(config_path)
	arguments.append("--channel=" + channel)
	if not auto_fire:
		arguments.append("--no-fire")
	if debug_draw:
		arguments.append("--debug-draw")
	var quoted: Array[String] = []
	for argument in arguments:
		quoted.append(_quote(argument))
	var environment = AimSettings.helper("env.sh")
	var prefix = "source %s && " % _quote(environment) if FileAccess.file_exists(environment) else ""
	var cmd = "%scd %s && exec %s > %s 2>&1" % [prefix, _quote(repo_path), " ".join(quoted), _quote(log_path)]
	pid = OS.create_process("bash", ["-c", cmd])
	if pid <= 0:
		last_error = "启动 sim_mpc 进程失败"
		was_started = false
		return {"ok": false, "message": last_error}
	last_error = ""
	was_started = true
	return {"ok": true, "message": "已启动 JNU 自瞄 (PID %d)，日志: %s" % [pid, log_path]}


func stop() -> void:
	was_started = false
	if pid > 0:
		if OS.is_process_running(pid):
			OS.kill(pid)
		pid = -1


func tail_log(max_lines: int = 2) -> String:
	if log_path.is_empty() or not FileAccess.file_exists(log_path):
		return ""
	var file = FileAccess.open(log_path, FileAccess.READ)
	if file == null:
		return ""
	var text = file.get_as_text()
	file.close()
	var lines = text.split("\n", false)
	var kept: Array[String] = []
	for i in range(lines.size() - 1, -1, -1):
		var line = lines[i].strip_edges()
		if line.is_empty():
			continue
		kept.push_front(line)
		if kept.size() >= max_lines:
			break
	return "\n".join(kept)
