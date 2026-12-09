extends RefCounted

# Manages launching and stopping JNU_vision_26_OrinNX's sim_mpc auto-aim client from rm_aim_sim.

var pid: int = -1
var repo_path: String = ""
var binary_path: String = ""
var config_path: String = ""
var last_error: String = ""


func _candidate_repos() -> Array[String]:
	var candidates: Array[String] = []
	var env_repo = OS.get_environment("JNU_REPO")
	if not env_repo.is_empty():
		candidates.append(env_repo)
	var sim_root = ProjectSettings.globalize_path("res://").simplify_path()
	if sim_root.ends_with("/"):
		sim_root = sim_root.substr(0, sim_root.length() - 1)
	var parent_dir = sim_root.get_base_dir()
	if not parent_dir.is_empty():
		candidates.append(parent_dir.path_join("JNU_vision_26_OrinNX"))
	var home_dir = OS.get_environment("HOME")
	if not home_dir.is_empty():
		candidates.append(home_dir.path_join("sim_ws/JNU_vision_26_OrinNX"))
	candidates.append("/mnt/d/simulation/JNU_vision_26_OrinNX")
	return candidates


func locate() -> Dictionary:
	repo_path = ""
	binary_path = ""
	config_path = ""
	for candidate in _candidate_repos():
		var cfg = candidate.path_join("configs/sim.yaml")
		if not FileAccess.file_exists(cfg):
			continue
		repo_path = candidate
		config_path = cfg
		for rel in ["build_sim/sim_mpc", "build/sim_mpc"]:
			var bin = candidate.path_join(rel)
			if FileAccess.file_exists(bin):
				binary_path = bin
				return {"ok": true, "repo": repo_path, "binary": binary_path, "config": config_path}
		return {
			"ok": false,
			"message": "找到自瞄工程但尚未编译 sim_mpc：%s（请先运行 tools/linux/build_sim.sh）" % candidate
		}
	return {"ok": false, "message": "未找到 JNU_vision_26_OrinNX/configs/sim.yaml，可设置环境变量 JNU_REPO"}


func is_running() -> bool:
	if pid <= 0:
		return false
	if not OS.is_process_running(pid):
		pid = -1
		return false
	return true


func start(channel: String, auto_fire: bool = true) -> Dictionary:
	if OS.get_name() != "Linux":
		last_error = "仅支持在 Linux (Ubuntu) 下拉起 sim_mpc"
		return {"ok": false, "message": last_error}
	if is_running():
		return {"ok": true, "message": "JNU 自瞄运行中 (PID %d)" % pid}
	var found = locate()
	if not found.get("ok", false):
		last_error = found.get("message", "未找到 sim_mpc")
		return {"ok": false, "message": last_error}
	var safe_repo = repo_path.replace("'", "'\\''")
	var safe_bin = binary_path.replace("'", "'\\''")
	var safe_channel = channel.replace("'", "'\\''")
	var fire_flag = "" if auto_fire else " --no-fire"
	var cmd = "cd '%s' && exec '%s' configs/sim.yaml --channel='%s'%s" % [
		safe_repo, safe_bin, safe_channel, fire_flag]
	pid = OS.create_process("bash", ["-lc", cmd])
	if pid <= 0:
		last_error = "启动 sim_mpc 进程失败"
		return {"ok": false, "message": last_error}
	last_error = ""
	return {"ok": true, "message": "已启动 JNU 自瞄 (PID %d)" % pid}


func stop() -> void:
	if pid > 0:
		if OS.is_process_running(pid):
			OS.kill(pid)
		pid = -1
