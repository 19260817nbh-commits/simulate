extends SceneTree

const Assist = preload("res://scripts/aim_assist.gd")
const Presets = preload("res://scripts/presets.gd")
var main: Node
var failures: Array[String] = []
var checks = 0


func _initialize() -> void:
	call_deferred("run")


func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures.append(message)
		push_error(message)


func capture(name: String) -> void:
	main.world.update_world()
	main._update_status()
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.tools/verification/training/" + name + ".png")


func run() -> void:
	DirAccess.make_dir_recursive_absolute("res://.tools/verification/training")
	main = load("res://scenes/main.tscn").instantiate()
	main.no_ipc = true
	root.add_child(main)
	main.model.paused = true
	check(main.model.settings.control.aim_mode == "current", "current point tracking is the honest default")
	check(main.ui_tabs.get_tab_count() == 3, "recorder is a dedicated third tab")
	var intrinsics: Array = main.model.camera_observation().K.duplicate()
	var lower: float = Presets.lower_edge(main.model.settings.target)
	main.fields["target.phase"].get_parent().get_parent().visible = true
	main.fields["target.phase"].value = 210.0
	main.fields["target.armor_tilt"].value = 20.0
	check(is_equal_approx(main.model.settings.target.phase, deg_to_rad(210)), "orientation field accepts degrees")
	check(is_equal_approx(main.model.settings.target.armor_tilt, deg_to_rad(20)), "installation tilt accepts degrees")
	check(absf(Presets.lower_edge(main.model.settings.target) - lower) < 0.000001, "tilt preserves lower-edge height")
	check(main.model.camera_observation().K == intrinsics, "orientation controls preserve calibration")
	var select: OptionButton = main.fields["target.rotation_mode"]
	select.select(2)
	select.item_selected.emit(2)
	main.fields["target.rotate"].button_pressed = true
	var expression: LineEdit = main.fields["target.rotation_function"]
	check(expression.is_visible_in_tree(), "custom rotation exposes formula field")
	var original: String = main.model.settings.target.rotation_function
	expression.text = "load(t)"
	expression.text_submitted.emit(expression.text)
	check(main.model.settings.target.rotation_function == original, "bad formula leaves active configuration intact")
	expression.text = "3 + 2*cos(1.5*t)"
	expression.text_submitted.emit(expression.text)
	check(main.model.settings.target.rotation_function == expression.text, "enter applies custom formula")
	check(is_equal_approx(main.model.target_angular_velocity(main.model.time), 5), "custom formula controls actual angular velocity")
	await capture("custom-rotation")
	root.size = Vector2i(1100, 740)
	await capture("custom-rotation-small")
	root.size = Vector2i(1440, 900)
	main._load_error_example()
	check(is_equal_approx(main.model.settings.weapon.yaw_std, deg_to_rad(0.25)), "error example sets actual physical dispersion")
	check(main.status_label.text.contains("已加射击误差"), "HUD labels shot error settings")
	var settings: Dictionary = main.model.settings.duplicate(true)
	settings.target.rotate = false
	settings.target.phase = PI
	settings.target.armor_tilt = 0.0
	settings.target.max_health = 10000
	settings.weapon.yaw_std = deg_to_rad(1.0)
	settings.weapon.pitch_std = deg_to_rad(1.0)
	main.model.reset(settings)
	main.model.command.source = "manual"
	var aim: Dictionary = Assist.solve(main.model, false)
	for index in range(80):
		main.model._spawn(0.0, aim.yaw, aim.pitch)
	for index in range(120):
		main.model.step(1.0 / 240.0)
	main.model.paused = true
	main._load_fields()
	main.ui_tabs.current_tab = 2
	main.world.rebuild_target()
	await capture("shot-recorder")
	check(main.recording_label.text.contains("80 发"), "recorder UI shows complete shot count")
	check(main.recording_detail.text.contains("水平范围") and main.recording_detail.text.contains("RMSE"), "recorder shows range and center-distance statistics")
	check(main.shot_plot.recorder == main.model.recorder, "plot follows current round recorder after reset")
	var before = DirAccess.get_files_at("res://captures")
	main._export_recording()
	var json_file = ""
	var csv_file = ""
	for file_name in DirAccess.get_files_at("res://captures"):
		if file_name not in before and file_name.begins_with("shots_"):
			if file_name.ends_with(".json"):
				json_file = "res://captures/" + file_name
			elif file_name.ends_with(".csv"):
				csv_file = "res://captures/" + file_name
	check(not json_file.is_empty() and not csv_file.is_empty(), "GUI exports both CSV and JSON")
	if not json_file.is_empty():
		var data = JSON.parse_string(FileAccess.get_file_as_string(json_file))
		check(data.shots.size() == 80 and data.summary.resolved == 80, "export contains every shot beyond event log truncation")
		check(absf(data.scenario.weapon.yaw_std - settings.weapon.yaw_std) < 1e-12, "export carries reproducible error settings")
	root.size = Vector2i(1100, 740)
	await capture("shot-recorder-small")
	main._reset_current()
	main.model.paused = true
	main._update_status()
	check(main.model.recorder.records.is_empty(), "new round clears prior shot records")
	check(main.recording_label.text.contains("0 发"), "recorder UI updates after round reset")
	print("PASS: %d training UI checks" % checks if failures.is_empty() else "FAILED training UI: " + str(failures))
	main.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
