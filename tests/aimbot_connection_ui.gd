extends SceneTree

const Settings = preload("res://scripts/aimbot_settings.gd")
var checks = 0
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures.append(message)
		push_error(message)


func wait_for(condition: Callable, seconds: float) -> bool:
	var deadline = Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < deadline:
		await process_frame
		if condition.call():
			return true
	return false


func _run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var panel = main.aim_connection_panel
	check(panel != null, "connection editor is inside existing simulator")
	check(not panel.visible, "connection form initially collapsed")
	main.aim_connection_toggle.button_pressed = true
	check(panel.visible, "existing control panel expands path editor")
	check(Settings.resolve("build_sim/sim_mpc", "/tmp/code") == "/tmp/code/build_sim/sim_mpc", "relative program path uses selected repo")
	check(Settings.resolve("~/sim_ws", "/tmp") == OS.get_environment("HOME") + "/sim_ws", "home abbreviation resolves")
	var original = Settings.load_settings().settings
	var saved_program: String = panel.program_input.text
	panel.project_input.text = "/does-not-exist-aimbot"
	panel.save_only()
	check(panel.feedback.text.contains("不存在"), "missing folder produces visible error")
	check(Settings.load_settings().settings == original, "invalid path cannot replace saved settings")
	panel.project_input.text = Settings.workspace().path_join("JNU_vision_26_OrinNX")
	# The caller creates this link to exercise quoted paths through a real launch.
	var quoted_program = Settings.workspace().path_join(".logs/connection-ui-test/program 'space'/sim_mpc")
	panel.pick_target = panel.program_input
	panel.picker.file_selected.emit(quoted_program)
	check(panel.program_input.text == quoted_program, "file picker fills selected program path")
	panel.config_input.text = "configs/sim.yaml"
	panel.debug_input.button_pressed = false
	panel.save_only()
	check(Settings.load_settings().settings.program == quoted_program, "GUI saves selected executable to file")
	var resolved = main.jnu_aim_runner.locate()
	check(resolved.get("ok", false) and resolved.get("binary") == quoted_program, "runner uses configured program instead of hardcoded default")
	panel.connect_program(false)
	var connected: bool = await wait_for(func():
		return not panel.busy and main.bridge.telemetry.get("frames", 0) > 30 and main.bridge.telemetry.get("has_target", false), 12)
	check(connected, "save and connect consumes real pixels using selected executable")
	check(main.model.stats.fired == 0, "connection preserves operator no-auto-fire setting")
	main.aim_connection_toggle.button_pressed = false
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(Settings.workspace().path_join(".logs/gui-main.png"))
	check(main.jnu_manual_fire_btn.get_global_rect().end.y < main.ui_root.size.y - 90, "primary fire control stays above footer")
	main.aim_connection_toggle.button_pressed = true
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(Settings.workspace().path_join(".logs/gui-connection.png"))
	panel.program_input.text = saved_program
	panel.build_input.text = "bash \"$AIMBOT_BUILD_SCRIPT\""
	panel.connect_program(true)
	var build_connected: bool = await wait_for(func():
		return not panel.busy and main.jnu_aim_runner.is_running() and main.bridge.telemetry.get("frames", 0) > 30, 40)
	check(build_connected, "build and connect runs real incremental build without blocking GUI")
	check(panel.build_log.text.contains("Built target sim_mpc"), "build output is visible in existing simulator")
	panel.build_input.text = "echo intentional-build-failure; exit 7"
	panel.connect_program(true)
	var failed: bool = await wait_for(func(): return not panel.busy, 10)
	check(failed and panel.feedback.text.contains("失败"), "failed build reports failure")
	check(not main.jnu_aim_runner.is_running(), "failed build does not start stale program")
	panel.project_input.text = original.project_dir
	panel.program_input.text = original.program
	panel.config_input.text = original.config
	panel.build_input.text = original.build_command
	panel.debug_input.button_pressed = original.debug_draw
	panel.save_only()
	check(Settings.load_settings().settings == original, "settings can be edited back and saved")
	main.aim_connection_toggle.button_pressed = false
	root.size = Vector2i(1100, 740)
	await process_frame
	await process_frame
	check(main.jnu_manual_fire_btn.get_global_rect().end.y < main.ui_root.size.y - 90, "fire control remains reachable at minimum window height")
	check(main.aim_connection_toggle.get_global_rect().end.x <= main.ui_root.size.x, "connection settings remains inside narrow window")
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(Settings.workspace().path_join(".logs/gui-compact.png"))
	root.size = Vector2i(1440, 900)
	main.aim_connection_toggle.button_pressed = true
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(Settings.workspace().path_join(".logs/connection-ui-test/interface.png"))
	main.queue_free()
	await process_frame
	print("CONNECTION_UI_RESULT " + JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)
