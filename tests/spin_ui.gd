extends SceneTree

const CAD = preload("res://scripts/cad_armor.gd")
var main: Node
var checks = 0
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("run")


func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures.append(message)
		push_error(message)


func select_target(name: String) -> void:
	for index in range(main.robot_select.item_count):
		if main.robot_select.get_item_metadata(index) == name:
			main.robot_select.select(index)
			main.robot_select.item_selected.emit(index)
			return
	check(false, "target exists: " + name)


func capture(name: String) -> void:
	main.world.update_world()
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.tools/verification/ui-refresh/" + name + ".png")


func key(code: Key, pressed: bool) -> void:
	var event = InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)


func run() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	main.no_ipc = true
	root.add_child(main)
	main.model.paused = true
	DirAccess.make_dir_recursive_absolute("res://.tools/verification/ui-refresh")
	await process_frame
	check(main.ui_tabs.get_tab_count() == 3 and main.ui_tabs.current_tab == 0, "training is the default of three tabs")
	check(main.aim_button.is_visible_in_tree() and main.fire_button.is_visible_in_tree(), "primary actions visible without scrolling or opening advanced settings")
	check(not main.fields["target.module_width"].is_visible_in_tree(), "geometry is folded by default")
	check(not main.fields["weapon.speed"].is_visible_in_tree(), "ballistics are on settings page")
	check(not main.spin_controls.visible, "spin settings hidden while disabled")
	await capture("training")
	var calibration: Array = main.model.camera_observation().K.duplicate()
	select_target("hero_2026")
	check(CAD.model_name(main.model.settings.target) == "AM02", "number one renders actual small CAD module")
	check(main.model.settings.target.armor_width == 0.135 and main.model.settings.target.module_height == 0.125,
		"number one scoring and module sizes are small")
	check(main.world.plates.size() == 4, "number one retains four armor plates")
	check(main.world.plates[0].get_node("ArmorSticker").texture != null, "number one retains sticker")
	main.fields["target.rotate"].button_pressed = true
	check(main.spin_controls.is_visible_in_tree() and not main.harmonic_controls.visible, "uniform mode shows speed only")
	var choice: OptionButton = main.fields["target.rotation_mode"]
	var angle: float = main.model.target_pose(main.model.time).angle
	choice.select(1)
	choice.item_selected.emit(1)
	check(main.model.settings.target.rotation_mode == "sine" and main.harmonic_controls.is_visible_in_tree(), "sine mode applies immediately and exposes waveform controls")
	check(is_equal_approx(main.model.target_pose(main.model.time).angle, angle), "UI mode edit preserves current angle")
	main.fields["target.omega_phase"].value = 90.0
	check(is_equal_approx(main.model.target_angular_velocity(main.model.time), 6.0), "cosine phase uses degrees in UI and radians in model")
	var old_period: float = main.model.settings.target.omega_period
	main.fields["target.omega_period"].get_line_edit().text = "1.2345"
	main.fields["target.omega_period"].get_line_edit().text_changed.emit("1.2345")
	await process_frame
	check(is_equal_approx(main.model.settings.target.omega_period, 1.23), "waveform numeric entry uses two decimals")
	main.fields["target.omega_period"].value = old_period
	var profile: Dictionary = main.model.settings.target.duplicate(true)
	select_target("small_rune_2027")
	check(main.rune_controls.visible and not main.armor_controls.visible, "rune keeps independent controls")
	select_target("outpost_2026")
	check(main.outpost_controls.visible and not main.armor_controls.visible, "outpost keeps independent controls")
	select_target("hero_2026")
	check(main.model.settings.target == profile, "returning to number one restores waveform and geometry")
	check(main.model.camera_observation().K == calibration, "all target and waveform switches preserve calibration")
	main._update_status()
	await capture("sine-number-one")
	root.size = Vector2i(1100, 740)
	await process_frame
	await process_frame
	check(main.fields["target.omega_period"].get_global_rect().end.x < 378, "waveform inputs stay inside the sidebar at minimum size")
	check(main.stats_label.get_global_rect().end.x <= main.ui_root.size.x - 18, "statistics fit minimum window width")
	await capture("sine-1100x740")
	main.ui_tabs.current_tab = 1
	await process_frame
	check(main.fields["weapon.speed"].is_visible_in_tree() and main.camera_resolution.is_visible_in_tree(), "settings tab exposes ballistics and camera")
	check(not main.fields["camera.width"].is_visible_in_tree(), "custom resolution folded by default")
	await capture("settings-1100x740")
	main.ui_tabs.current_tab = 0
	root.size = Vector2i(1440, 900)
	main.fields["target.rotate"].button_pressed = false
	main._reset_current()
	main.model.paused = false
	root.grab_focus()
	key(KEY_F, true)
	await create_timer(1.0).timeout
	check(main.tracking_held, "F tracks with simplified controls")
	key(KEY_SPACE, true)
	await create_timer(1.2).timeout
	key(KEY_SPACE, false)
	key(KEY_F, false)
	await create_timer(0.5).timeout
	check(main.model.stats.fired > 0 and main.model.stats.hit > 0, "keyboard shooting hits number one small armor")
	check(not main.tracking_held, "releasing F stops tracking")
	main.model.paused = true
	await capture("number-one-hit")
	print("PASS: %d spin UI checks" % checks if failures.is_empty() else "FAILED spin UI: " + str(failures))
	main.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
