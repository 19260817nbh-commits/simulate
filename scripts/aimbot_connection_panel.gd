extends VBoxContainer

const Settings = preload("res://scripts/aimbot_settings.gd")
var host: Node
var project_input: LineEdit
var program_input: LineEdit
var config_input: LineEdit
var build_input: TextEdit
var advanced_toggle: Button
var debug_input: CheckButton
var feedback: Label
var build_log: TextEdit
var picker: FileDialog
var pick_target: LineEdit
var actions: Array[Button] = []
var busy = false
var build_pid = -1
var status_file = ""
var poll_elapsed = 0.0


func setup(main: Node) -> void:
	host = main
	add_theme_constant_override("separation", 10)
	project_input = _path_row("代码目录", true)
	program_input = _path_row("启动程序", false)
	config_input = _path_row("配置文件", false)
	config_input.placeholder_text = "可留空"
	_label("选择程序路径后，保存并连接。")
	var connect_button = _button("保存并连接", func(): connect_program(false))
	host._accent_button(connect_button)
	var action_row = HBoxContainer.new()
	action_row.add_theme_constant_override("separation", 8)
	add_child(action_row)
	_button("仅保存", save_only, action_row)
	_button("构建并连接", func(): connect_program(true), action_row)
	feedback = _label("")
	feedback.add_theme_color_override("font_color", Color("91acbb"))
	advanced_toggle = Button.new()
	advanced_toggle.text = "▸ 构建与调试"
	advanced_toggle.toggle_mode = true
	advanced_toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	add_child(advanced_toggle)
	actions.append(advanced_toggle)
	var advanced = VBoxContainer.new()
	advanced.add_theme_constant_override("separation", 8)
	advanced.visible = false
	add_child(advanced)
	advanced_toggle.toggled.connect(func(opened: bool):
		advanced.visible = opened
		advanced_toggle.text = "▾ 构建与调试" if opened else "▸ 构建与调试")
	var build_label = Label.new()
	build_label.text = "构建命令 · 不需编译时留空"
	build_label.add_theme_font_size_override("font_size", 12)
	advanced.add_child(build_label)
	build_input = TextEdit.new()
	build_input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	build_input.custom_minimum_size.y = 86
	advanced.add_child(build_input)
	debug_input = CheckButton.new()
	debug_input.text = "显示检测窗口"
	advanced.add_child(debug_input)
	_button("打开代码目录", func():
		var path: String = Settings.paths(_values()).repo
		if DirAccess.dir_exists_absolute(path):
			OS.shell_open(path), advanced)
	var compatibility = Label.new()
	compatibility.text = "连接程序需支持仿真接口；相对路径以代码目录为基准。"
	compatibility.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	compatibility.add_theme_font_size_override("font_size", 12)
	compatibility.add_theme_color_override("font_color", Color("829aab"))
	compatibility.tooltip_text = "程序需实现 rm_aim_sim/2 协议，并支持 --channel、--no-fire；检测窗口使用 --debug-draw。"
	advanced.add_child(compatibility)
	build_log = TextEdit.new()
	build_log.editable = false
	build_log.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	build_log.custom_minimum_size.y = 140
	build_log.visible = false
	advanced.add_child(build_log)
	picker = FileDialog.new()
	picker.visible = false
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.dir_selected.connect(_picked)
	picker.file_selected.connect(_picked)
	add_child(picker)
	var loaded = Settings.load_settings()
	var values: Dictionary = loaded.get("settings", Settings.defaults())
	project_input.text = values.project_dir
	program_input.text = values.program
	config_input.text = values.config
	build_input.text = values.build_command
	debug_input.button_pressed = values.debug_draw
	feedback.text = "连接配置已载入" if loaded.ok else loaded.message
	feedback.tooltip_text = Settings.settings_path()


func _label(text: String) -> Label:
	var label = Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 12)
	add_child(label)
	return label


func _path_row(title: String, directory: bool) -> LineEdit:
	_label(title)
	var row = HBoxContainer.new()
	add_child(row)
	var field = LineEdit.new()
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.custom_minimum_size.x = 100
	field.text_changed.connect(func(value: String): field.tooltip_text = value)
	row.add_child(field)
	var browse = Button.new()
	browse.text = "浏览"
	browse.pressed.connect(func():
		pick_target = field
		picker.file_mode = FileDialog.FILE_MODE_OPEN_DIR if directory else FileDialog.FILE_MODE_OPEN_FILE
		var base = Settings.resolve(project_input.text, Settings.workspace())
		picker.current_dir = base if DirAccess.dir_exists_absolute(base) else Settings.workspace()
		picker.popup_centered_ratio(0.7))
	row.add_child(browse)
	actions.append(browse)
	return field


func _button(text: String, action: Callable, parent: Node = null) -> Button:
	var button = Button.new()
	button.text = text
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(action)
	(parent if parent != null else self).add_child(button)
	actions.append(button)
	return button


func _picked(path: String) -> void:
	if pick_target != null:
		pick_target.text = path


func _values() -> Dictionary:
	return {"project_dir": project_input.text.strip_edges(), "program": program_input.text.strip_edges(),
		"config": config_input.text.strip_edges(), "build_command": build_input.text.strip_edges(),
		"debug_draw": debug_input.button_pressed}


func _save(require_program: bool) -> bool:
	var values = _values()
	var problem = Settings.validate(values, require_program)
	if not problem.is_empty():
		feedback.text = problem
		return false
	var error = Settings.save_settings(values)
	if error != OK:
		feedback.text = "无法保存连接配置，错误码：%d" % error
		return false
	feedback.text = "已保存 · 下次连接生效"
	return true


func save_only() -> void:
	_save(false)


func _set_busy(value: bool) -> void:
	busy = value
	for button in actions:
		button.disabled = value
	for field in [project_input, program_input, config_input, build_input]:
		field.editable = not value
	debug_input.disabled = value


func connect_program(build: bool) -> void:
	if busy or not _save(not build):
		return
	if not host.bridge.bound:
		feedback.text = "当前没有可用的 Linux 本机 IPC。"
		return
	_set_busy(true)
	host._set_jnu_aim(false)
	# Stop the old client before replacing its binary or claiming its channel.
	await get_tree().create_timer(0.25).timeout
	if build:
		advanced_toggle.button_pressed = true
		var directory = Settings.workspace().path_join(".logs")
		DirAccess.make_dir_recursive_absolute(directory)
		status_file = directory.path_join("aimbot-build-%d.json" % Time.get_ticks_usec())
		build_pid = OS.create_process("python3", [Settings.helper("aimbot_connection.py"),
			"--settings", Settings.settings_path(), "--status-file", status_file])
		if build_pid <= 0:
			feedback.text = "无法启动构建工具。"
			_set_busy(false)
			return
		feedback.text = "正在构建，界面仍可操作…"
		build_log.visible = true
		build_log.text = ""
	else:
		_connect_now()


func _connect_now() -> void:
	host._set_jnu_aim(true)
	if host.jnu_aim_toggle != null:
		host.jnu_aim_toggle.set_pressed_no_signal(host.jnu_aim_runner.is_running())
	feedback.text = "正在连接…" if host.jnu_aim_runner.is_running() else host.message_label.text
	_set_busy(false)


func _process(dt: float) -> void:
	if build_pid <= 0:
		if host != null and feedback != null and feedback.text == "正在连接…":
			var live: bool = not host.bridge.telemetry.is_empty() and (Time.get_ticks_usec() - host.bridge.last_telemetry_usec) < 1200000
			if live:
				feedback.text = "已连接 · 设置已保存"
			elif host.jnu_aim_runner.was_started and not host.jnu_aim_runner.is_running():
				feedback.text = "程序已退出，请检查配置与启动日志。"
		return
	poll_elapsed += dt
	if poll_elapsed < 0.3:
		return
	poll_elapsed = 0.0
	var status: Dictionary = {}
	if FileAccess.file_exists(status_file):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(status_file))
		if parsed is Dictionary:
			status = parsed
	var path: String = status.get("log_path", "")
	if FileAccess.file_exists(path):
		var file = FileAccess.open(path, FileAccess.READ)
		if file != null:
			file.seek(maxi(0, file.get_length() - 8000))
			var tail = file.get_as_text()
			if tail != build_log.text:
				build_log.text = tail
				build_log.set_v_scroll(build_log.get_line_count())
	if OS.is_process_running(build_pid):
		return
	build_pid = -1
	if status.get("phase") == "done":
		_connect_now()
	else:
		feedback.text = status.get("message", "构建工具意外退出，请查看日志。")
		_set_busy(false)


func _exit_tree() -> void:
	if build_pid > 0 and OS.is_process_running(build_pid):
		OS.execute("kill", ["-TERM", str(build_pid)])
