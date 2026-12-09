extends SceneTree

var main: Node
var checks = 0
var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		push_error(message)


func run() -> void:
	DirAccess.make_dir_recursive_absolute("res://.tools/verification/ballistics")
	main = load("res://scenes/main.tscn").instantiate()
	main.no_ipc = true
	root.add_child(main)
	main.model.paused = true
	check(main.model.settings.control.aim_mode == "estimated", "new session uses sampled estimation")
	main.fields["target.rotate"].button_pressed = true
	var mode: OptionButton = main.fields["target.rotation_mode"]
	mode.select(2)
	mode.item_selected.emit(2)
	main._open_function_editor()
	await process_frame
	check(main.function_dialog.visible and main.function_editor.has_focus(), "large editor opens focused")
	var active: String = main.model.settings.target.rotation_function
	main.function_editor.text = "ω(t) = 1/2 + sin(2*pi*t/3)^2"
	main.function_editor.text_changed.emit()
	check(main.function_preview.points.size() == 181, "preview plots the entire draft")
	check(main.model.settings.target.rotation_function == active, "preview does not change active trajectory")
	check(main.function_feedback.text.contains("有效"), "supported math forms validated")
	var event = InputEventKey.new()
	event.physical_keycode = KEY_R
	event.pressed = true
	main.model.time = 2.0
	main._unhandled_input(event)
	check(main.model.time == 2.0, "typing in editor cannot reset round")
	await process_frame
	await RenderingServer.frame_post_draw
	check(main.function_dialog.get_texture().get_image().save_png("res://.tools/verification/ballistics/function-editor.png") == OK,
		"editor screenshot saves")
	var column = main.function_editor.get_parent()
	var apply_button: Button = column.get_child(column.get_child_count() - 1)
	apply_button.pressed.emit()
	check(not main.function_dialog.visible, "apply closes editor")
	check(main.model.settings.target.rotation_function == "ω(t) = 1/2 + sin(2*pi*t/3)^2", "applied expression retained for editing")
	check(absf(main.model.target_angular_velocity(main.model.time) - 0.5) < 1e-9, "applied math uses real division at new epoch")
	check(main.function_state.text.contains("已应用"), "inline status shows applied formula")
	main._open_function_editor()
	main.function_editor.text = "sin("
	main.function_editor.text_changed.emit()
	apply_button.pressed.emit()
	check(main.function_dialog.visible, "invalid expression cannot close or replace active function")
	check(main.model.settings.target.rotation_function != "sin(", "invalid draft never reaches physics")
	main.function_dialog.hide()
	main.fields["control.observation_delay"].value = 80
	check(absf(main.model.settings.control.observation_delay - 0.08) < 1e-9, "observation delay is edited in ms")
	main.fields["control.position_noise"].value = 7
	check(absf(main.model.settings.control.position_noise - 0.007) < 1e-9, "observation noise is edited in mm")
	main._update_status()
	await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.tools/verification/ballistics/estimated-mode.png")
	print("PASS: %d function editor UI checks" % checks if failures.is_empty() else "FAILED function UI: " + str(failures))
	main.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
