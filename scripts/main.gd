extends Node3D

const Settings = preload("res://scripts/settings.gd")
const Simulation = preload("res://scripts/simulation.gd")
const Bridge = preload("res://scripts/bridge.gd")
const WorldView = preload("res://scripts/world_view.gd")
const Reticle = preload("res://scripts/reticle.gd")
const Presets = preload("res://scripts/presets.gd")
const AimAssist = preload("res://scripts/aim_assist.gd")
const CameraStream = preload("res://scripts/camera_stream.gd")
const ShotPlot = preload("res://scripts/shot_plot.gd")
const SampledAim = preload("res://scripts/sampled_aim.gd")
const RotationFunction = preload("res://scripts/rotation_function.gd")
const JnuAimRunner = preload("res://scripts/jnu_aim_runner.gd")
const AimbotConnectionPanel = preload("res://scripts/aimbot_connection_panel.gd")
var sampled_aim = SampledAim.new()
var function_dialog: Window
var function_editor: TextEdit
var function_preview: Control
var function_feedback: Label
var function_state: Label
const ANGLE_FIELDS = ["target.heading", "rune.heading", "target.omega_phase", "target.phase",
	"target.armor_tilt", "weapon.yaw_std", "weapon.pitch_std", "weapon.yaw_bias", "weapon.pitch_bias"]
# Millimeter geometry cannot be rounded to centimeters; ordinary controls use two decimals.
const GEOMETRY_FIELDS = ["target.module_width", "target.module_height", "target.armor_width",
	"target.armor_height", "target.lightbar_spacing", "target.radius", "target.center.z", "target.height_difference"]
const CAMERA_RESOLUTIONS = [Vector2i(640, 480), Vector2i(960, 600), Vector2i(1280, 720),
	Vector2i(1280, 1024), Vector2i(1440, 1080), Vector2i(1920, 1080)]

var model: RefCounted
var bridge: RefCounted
var camera_stream: RefCounted
var world: Node3D
var fields: Dictionary = {}
var slider_labels: Dictionary = {}
var armor_controls: VBoxContainer
var rune_controls: VBoxContainer
var outpost_controls: VBoxContainer
var outpost_rebuild: Button
var armor_model_controls: VBoxContainer
var spin_controls: VBoxContainer
var harmonic_controls: VBoxContainer
var function_controls: VBoxContainer
var control_label: Label
var recording_label: Label
var recording_detail: Label
var shot_plot: Control
var ui_tabs: TabContainer
var rune_start: Button
var armor_profiles: Dictionary = {}
var robot_select: OptionButton
var team_select: OptionButton
var camera_resolution: OptionButton
var remote: CheckButton
var jnu_aim_toggle: CheckButton
var jnu_aim_switch: CheckButton
var jnu_fire_select: OptionButton
var jnu_fire_gate_spin: SpinBox
var jnu_manual_fire_btn: Button
var jnu_telemetry_label: Label
var jnu_status_badge: Label
var jnu_aim_runner = JnuAimRunner.new()
var aim_connection_panel: VBoxContainer
var aim_connection_toggle: Button
var pause_button: Button
var status_label: Label
var stats_label: Label
var health_label: Label
var event_label: Label
var message_label: Label
var fire_button: Button
var aim_button: Button
var tracking_held = false
var tracking_armor = -1
var main_reticle: Control
var ui_root: Control
var yaw_input: SpinBox
var pitch_input: SpinBox
var model_dialog: FileDialog
var armor_label: Label
var selected_armor = ""
var capture_path = ""
var quit_after = -1.0
var wall_elapsed = 0.0
var capture_requested = false
var no_ipc = false
var first_person_image: TextureRect
var start_remote = false
var start_jnu_aim = false
var jnu_auto_fire = true
var has_graphics = true
var _ui_elapsed = 0.0
var _updating_fields = false


func _ready() -> void:
	var config_path = "res://configs/default.cfg"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--config="):
			config_path = arg.trim_prefix("--config=")
		elif arg == "--remote":
			start_remote = true
		elif arg == "--jnu-aim":
			start_jnu_aim = true
			start_remote = true
		elif arg == "--no-fire":
			jnu_auto_fire = false
		elif arg in ["--no-ipc", "--no-network"]:
			no_ipc = true
		elif arg.begins_with("--capture="):
			capture_path = arg.trim_prefix("--capture=")
		elif arg.begins_with("--quit-after-seconds="):
			quit_after = arg.trim_prefix("--quit-after-seconds=").to_float()
	var loaded = Settings.load_file(config_path)
	if not loaded.ok:
		push_error(loaded.error)
		get_tree().quit(2)
		return
	model = Simulation.new(loaded.settings)
	bridge = Bridge.new()
	if not no_ipc:
		var error = bridge.setup(model)
		if error != OK:
			set_process(false)
			set_physics_process(false)
			push_error(bridge.status + " · 请关闭同通道仿真或选择其他 ipc.channel")
			get_tree().quit(2)
			return
	else:
		bridge.model = model
	bridge.jnu_fire_mode = "auto" if jnu_auto_fire else "off"
	bridge.set_enabled(start_remote)
	has_graphics = DisplayServer.get_name() != "headless"
	if has_graphics:
		world = WorldView.new()
		add_child(world)
		world.build(model)
		if not no_ipc:
			camera_stream = CameraStream.new()
			camera_stream.setup(model, bridge, world.sensor_viewport)
		_build_ui()
		_load_fields()
		_connect_live_controls()
	if start_jnu_aim and bridge.bound:
		_set_jnu_aim(true)
	print("Aim Lab ready | session=%s | local_ipc=%s | remote=%s" % [
		model.session_id, bridge.ipc.directory, bridge.enabled])


func _physics_process(dt: float) -> void:
	if model != null:
		if has_graphics and not bridge.enabled:
			_local_command(dt)
		model.step(dt)


func _process(dt: float) -> void:
	if model == null:
		return
	wall_elapsed += dt
	if jnu_manual_fire_btn != null:
		var focus = get_viewport().gui_get_focus_owner()
		var typing = focus is LineEdit or focus is TextEdit
		var dialog_open = model_dialog.visible or (function_dialog != null and function_dialog.visible)
		var space_pressed = not typing and not dialog_open and Input.is_physical_key_pressed(KEY_SPACE)
		var manual_pressed = DisplayServer.window_is_focused() and (jnu_manual_fire_btn.button_pressed or space_pressed)
		if bridge.jnu_manual_fire != manual_pressed:
			bridge.jnu_manual_fire = manual_pressed
			bridge.publish_state()
	if not no_ipc:
		bridge.poll(dt)
	if has_graphics:
		if bridge.enabled:
			tracking_held = false
			tracking_armor = -1
		world.update_world()
		if camera_stream != null:
			camera_stream.poll()
		_ui_elapsed += dt
		if _ui_elapsed > 0.05:
			_update_status()
			_ui_elapsed = 0.0
		if not capture_path.is_empty() and not capture_requested and wall_elapsed > 1.0:
			capture_requested = true
			_capture(capture_path)
	if quit_after > 0 and wall_elapsed >= quit_after:
		print("FINAL_STATS " + JSON.stringify(model.metrics()))
		get_tree().quit()


func _exit_tree() -> void:
	if jnu_aim_runner != null:
		jnu_aim_runner.stop()
	if camera_stream != null:
		camera_stream.close()
	if bridge != null:
		bridge.close()


func _local_command(dt: float) -> void:
	if model.paused or bridge.enabled:
		tracking_held = false
		tracking_armor = -1
		return
	var focus = get_viewport().gui_get_focus_owner()
	var typing = focus is LineEdit or focus is TextEdit
	var focused = DisplayServer.window_is_focused()
	var was_tracking = tracking_held
	sampled_aim.update(model)
	tracking_held = focused and (aim_button.button_pressed or (not typing and Input.is_physical_key_pressed(KEY_F)))
	tracking_armor = -1
	var solution: Dictionary = {}
	if tracking_held:
		solution = sampled_aim.solve(model) if model.settings.control.aim_mode == "estimated" else AimAssist.solve(model, model.settings.control.aim_mode == "truth")
	if not solution.is_empty():
		tracking_armor = solution.armor_id
		yaw_input.value = rad_to_deg(solution.yaw)
		pitch_input.value = rad_to_deg(solution.pitch)
	elif not typing:
		var direction = Input.get_axis("ui_right", "ui_left")
		var elevation = Input.get_axis("ui_up", "ui_down")
		yaw_input.value += direction * 30.0 * dt
		pitch_input.value += elevation * 20.0 * dt
	var fire = fire_button.button_pressed or (not typing and Input.is_physical_key_pressed(KEY_SPACE))
	if not focused:
		fire = false
	var command = {"control": true, "fire": fire,
		"yaw": deg_to_rad(yaw_input.value), "pitch": deg_to_rad(pitch_input.value),
		"source": {"truth": "truth_prediction", "current": "current_point", "estimated": "sampled_estimate"}[model.settings.control.aim_mode] if tracking_held else "manual"}
	for key in ["yaw", "pitch", "yaw_vel", "pitch_vel"]:
		if solution.has(key):
			command[key] = solution[key]
	model.set_command(command)
	if was_tracking and not tracking_held:
		message_label.text = "已结束连续跟踪 · 保留最后瞄准角"


func _input(event: InputEvent) -> void:
	if not has_graphics or not event is InputEventKey or model_dialog.visible or (function_dialog != null and function_dialog.visible):
		return
	if event.physical_keycode not in [KEY_SPACE, KEY_F]:
		return
	var focus = get_viewport().gui_get_focus_owner()
	if focus is LineEdit and focus.get_parent() is SpinBox:
		# Finish a numeric edit before polling fire/tracking; Space must not get trapped in the field.
		if event.pressed:
			focus.get_parent().apply()
	elif focus is LineEdit or focus is TextEdit:
		return
	# Reserve these keys for the simulator, including key-up, so a focused Reset/Pause button cannot activate.
	get_viewport().gui_release_focus()
	get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not has_graphics:
		return
	var focus = get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit or (function_dialog != null and function_dialog.visible):
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_P:
				_toggle_pause()
			KEY_R:
				_reset_current()
			KEY_V:
				_toggle_view()
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		world.orbit_angle -= event.relative.x * 0.005
		world.orbit_elevation = clampf(world.orbit_elevation + event.relative.y * 0.004, 0.08, 1.3)
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			world.orbit_distance = maxf(2.0, world.orbit_distance - 0.7)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			world.orbit_distance = minf(28.0, world.orbit_distance + 0.7)


func _build_ui() -> void:
	var canvas = CanvasLayer.new()
	add_child(canvas)
	ui_root = Control.new()
	ui_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(ui_root)
	var theme_value = Theme.new()
	var font = SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC", "DejaVu Sans"])
	theme_value.default_font = font
	theme_value.default_font_size = 14
	theme_value.set_color("font_color", "Label", Color("d5e2e9"))
	for type_name in ["Button", "OptionButton", "SpinBox", "CheckButton"]:
		theme_value.set_color("font_color", type_name, Color("d5e2e9"))
	for state in ["normal", "hover", "pressed", "focus"]:
		var style = _panel_style(Color("1b2a39") if state != "hover" else Color("263b4d"))
		style.content_margin_left = 12
		style.content_margin_right = 12
		style.content_margin_top = 6
		style.content_margin_bottom = 6
		theme_value.set_stylebox(state, "Button", style)
		theme_value.set_stylebox(state, "OptionButton", style)
	var tab_style = _panel_style(Color("203343"))
	tab_style.content_margin_left = 12
	tab_style.content_margin_right = 12
	theme_value.set_stylebox("tab_selected", "TabContainer", tab_style)
	theme_value.set_stylebox("tab_unselected", "TabContainer", _panel_style(Color("121e2a")))
	theme_value.set_stylebox("panel", "TabContainer", StyleBoxEmpty.new())
	for type_name in ["LineEdit", "TextEdit", "SpinBox"]:
		theme_value.set_color("font_color", type_name, Color("d5e2e9"))
		theme_value.set_color("caret_color", type_name, Color("5bd6c4"))
	var edit_style = _panel_style(Color("0c1721"))
	edit_style.content_margin_top = 6
	edit_style.content_margin_bottom = 6
	theme_value.set_stylebox("normal", "LineEdit", edit_style)
	theme_value.set_stylebox("normal", "TextEdit", edit_style)
	ui_root.theme = theme_value
	first_person_image = TextureRect.new()
	first_person_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	first_person_image.texture = world.raw_sensor_viewport.get_texture()
	first_person_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	first_person_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	first_person_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui_root.add_child(first_person_image)
	_sync_view()
	var sidebar = PanelContainer.new()
	sidebar.position = Vector2(18, 18)
	sidebar.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	sidebar.offset_top = 18
	sidebar.offset_bottom = -18
	sidebar.offset_left = 18
	sidebar.offset_right = 338
	sidebar.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.07, 0.11, 0.97)))
	ui_root.add_child(sidebar)
	var margin = MarginContainer.new()
	for name in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(name, 14)
	sidebar.add_child(margin)
	ui_tabs = TabContainer.new()
	margin.add_child(ui_tabs)
	var column = _tab_column(ui_tabs, "训练")
	var settings_column = _tab_column(ui_tabs, "设置")
	var record_column = _tab_column(ui_tabs, "记录")
	column.add_child(_label("AIM LAB", 22, Color("e4eff4")))
	column.add_child(_label("仿真训练场", 12, Color("829aab")))
	_section(column, "目标")
	robot_select = OptionButton.new()
	for robot in Presets.ROBOTS:
		robot_select.add_item(Presets.ROBOTS[robot].label)
		robot_select.set_item_metadata(robot_select.item_count - 1, robot)
	robot_select.item_selected.connect(_robot_selected)
	column.add_child(robot_select)
	team_select = OptionButton.new()
	team_select.add_item("蓝方目标")
	team_select.add_item("红方目标")
	column.add_child(team_select)
	armor_controls = VBoxContainer.new()
	column.add_child(armor_controls)
	armor_controls.add_theme_constant_override("separation", 6)
	_add_number(armor_controls, "target.center.x", "前后位置 / m", -25, 25, 0.1)
	_add_toggle(armor_controls, "target.rotate", "开启小陀螺")
	spin_controls = VBoxContainer.new()
	armor_controls.add_child(spin_controls)
	_add_choice(spin_controls, "target.rotation_mode", ["匀速小陀螺", "正余弦小陀螺", "自定义函数"], ["constant", "sine", "custom"])
	_add_number(spin_controls, "target.omega", "基础转速 / rad·s⁻¹", -25, 25, 0.1)
	harmonic_controls = VBoxContainer.new()
	spin_controls.add_child(harmonic_controls)
	_add_number(harmonic_controls, "target.omega_amplitude", "波动幅度 / rad·s⁻¹", 0, 25, 0.1)
	_add_number(harmonic_controls, "target.omega_period", "波动周期 / s", 0.1, 60, 0.1)
	_add_number(harmonic_controls, "target.omega_phase", "波动相位 / °", -3600, 3600, 1)
	harmonic_controls.add_child(_label("角速度 = 基础转速 + 幅度 × sin(相位)\n相位 0° 为正弦，90° 为余弦。", 12, Color("91acbb"), true))
	function_controls = VBoxContainer.new()
	spin_controls.add_child(function_controls)
	function_controls.add_child(_label("ω(t) / rad·s⁻¹，t 为秒", 13))
	var function_input = LineEdit.new()
	function_input.placeholder_text = "4 + 2*sin(2*PI*t/3)"
	function_input.tooltip_text = "支持 t、PI、TAU、sin、cos、abs、sqrt、pow、min、max、clamp；角速度限幅 ±50 rad/s"
	function_controls.add_child(function_input)
	fields["target.rotation_function"] = function_input
	_add_button(function_controls, "应用转动函数", func(): _apply_fields("target.rotation_function"))
	_add_button(function_controls, "展开函数编辑与曲线预览", _open_function_editor)
	function_state = _label("", 12, Color("91acbb"), true)
	function_controls.add_child(function_state)
	function_input.text_changed.connect(_check_function_draft)
	function_controls.add_child(_label("回车或按钮应用；函数从 t=0 开始。\n角速度限幅 ±50 rad/s。", 12, Color("91acbb"), true))
	var orientation = _foldout(armor_controls, "装甲姿态角")
	_add_number(orientation, "target.phase", "初始朝向 / °", -3600, 3600, 1)
	_add_number(orientation, "target.armor_tilt", "装甲倾角 / °", -45, 45, 1)
	var translation = _foldout(armor_controls, "平移设置")
	_add_toggle(translation, "target.translate", "开启往返平移")
	_add_number(translation, "target.speed", "速度 / m·s⁻¹", 0, 10, 0.1)
	_add_number(translation, "target.acceleration", "加速度 / m·s⁻²", 0.1, 50, 0.1)
	_add_number(translation, "target.heading", "方向 / °", -3600, 3600, 1)
	_add_number(translation, "target.travel", "往返半程 / m", 0.1, 10, 0.1)
	var geometry = _foldout(armor_controls, "装甲与血量")
	_add_number(geometry, "target.max_health", "血量 / HP", -1, 10000, 1)
	_add_slider(geometry, "target.center.z", "基准装甲下沿 / m", 0, 0.4)
	_add_slider(geometry, "target.radius", "装甲伸展 / m", 0, Presets.MAX_EXTENT)
	_add_slider(geometry, "target.height_difference", "两组装甲高度差 / m", -0.1, 0.1)
	var dimensions = _foldout(geometry, "自定义几何")
	_add_number(dimensions, "target.module_width", "模块外宽 / m", 0.05, 0.3, 0.001)
	_add_number(dimensions, "target.module_height", "模块外高 / m", 0.04, 0.3, 0.001)
	_add_number(dimensions, "target.armor_width", "命中区宽 / m", 0.05, 0.3, 0.005)
	_add_number(dimensions, "target.armor_height", "命中区高 / m", 0.04, 0.3, 0.001)
	_add_number(dimensions, "target.lightbar_spacing", "理想观测灯距 / m", 0.05, 0.3, 0.005)
	outpost_controls = VBoxContainer.new()
	column.add_child(outpost_controls)
	_add_number(outpost_controls, "outpost.forward", "前哨站距初始相机 / m", 1, 20, 0.1)
	_add_number(outpost_controls, "outpost.lateral", "左右偏移（左正）/ m", -15, 15, 0.1)
	_add_number(outpost_controls, "outpost.base_height", "底座高度 / m", 0, 2, 0.05)
	_add_toggle(outpost_controls, "outpost.opponent_base_open", "对方基地护甲已展开（触发停转）")
	outpost_controls.add_child(_label("2026 前哨站 · 三装甲 · 1500 HP\n17mm：普通 20 / 中心暴击 30；方向每轮随机。\n3 分钟后停转，重建不恢复旋转。", 12, Color("91acbb"), true))
	outpost_rebuild = _add_button(outpost_controls, "模拟重建 · 750 HP（训练触发）", _rebuild_outpost)
	rune_controls = VBoxContainer.new()
	column.add_child(rune_controls)
	_add_number(rune_controls, "rune.forward", "符距初始相机前后 / m", 1, 20, 0.1)
	_add_number(rune_controls, "rune.lateral", "符左右偏移（左正）/ m", -15, 15, 0.1)
	_add_number(rune_controls, "rune.heading", "符面朝向角 / °", -180, 180, 1)
	_add_number(rune_controls, "rune.height", "符心离地高度 / m", 0.9, 5, 0.05)
	rune_controls.add_child(_label("符位置固定；朝向 0° 正对相机。\n扇叶按所选年份规则转动，不使用靶车运动参数。", 12, Color("91acbb"), true))
	rune_start = _add_button(rune_controls, "开始打符 / 重新开始", _start_rune)
	_section(settings_column, "发射与响应")
	_add_number(settings_column, "weapon.speed", "弹速 / m·s⁻¹", 1, 100, 0.5)
	_add_number(settings_column, "weapon.damage", "单发伤害 / HP", 0, 10000, 1)
	_add_number(settings_column, "weapon.rate", "射频 / Hz", 0.1, 50, 0.5)
	_add_number(settings_column, "weapon.delay", "发射延迟 / ms", 0, 1000, 1)
	_add_number(settings_column, "gimbal.max_speed", "云台限速 / rad·s⁻¹", 0.1, 20, 0.1)
	_add_number(settings_column, "gimbal.max_acceleration", "角加速度 / rad·s⁻²", 0.1, 500, 1)
	var shot_errors = _foldout(settings_column, "弹道误差与散布")
	shot_errors.add_child(_label("默认 0 为理想弹道；按实测值设置。\n示例仅用于训练，不代表实车标定。", 12, Color("91acbb"), true))
	_add_number(shot_errors, "weapon.yaw_std", "水平散布 σ / °", 0, rad_to_deg(0.1), 0.01)
	_add_number(shot_errors, "weapon.pitch_std", "垂直散布 σ / °", 0, rad_to_deg(0.1), 0.01)
	_add_number(shot_errors, "weapon.speed_std", "弹速波动 σ / m·s⁻¹", 0, 10, 0.1)
	_add_number(shot_errors, "weapon.yaw_bias", "水平零偏 / °", -rad_to_deg(0.1), rad_to_deg(0.1), 0.01)
	_add_number(shot_errors, "weapon.pitch_bias", "垂直零偏 / °", -rad_to_deg(0.1), rad_to_deg(0.1), 0.01)
	_add_number(shot_errors, "weapon.random_seed", "随机种子", 0, 2147483647, 1)
	_add_button(shot_errors, "载入误差训练示例", _load_error_example)
	_section(settings_column, "相机")
	camera_resolution = OptionButton.new()
	for size in CAMERA_RESOLUTIONS:
		camera_resolution.add_item("%d × %d" % [size.x, size.y])
		camera_resolution.set_item_metadata(camera_resolution.item_count - 1, size)
	camera_resolution.item_selected.connect(_camera_resolution_selected)
	settings_column.add_child(camera_resolution)
	var custom_camera = _foldout(settings_column, "自定义分辨率与视场角")
	_add_number(custom_camera, "camera.width", "图像宽 / px", 160, 3840, 1)
	_add_number(custom_camera, "camera.height", "图像高 / px", 120, 2160, 1)
	_add_number(custom_camera, "camera.vertical_fov", "垂直视场角 / °", 10, 120, 1)
	_add_slider(settings_column, "camera.brightness_gain", "相机曝光增益 / ×", 0, 4)
	fields["camera.brightness_gain"].value_changed.connect(func(value: float):
		slider_labels["camera.brightness_gain"].text = "相机曝光增益 %.2f×" % value)
	settings_column.add_child(_label("修改分辨率或视场角后，请同步自瞄内参。", 12, Color("91acbb"), true))
	armor_model_controls = VBoxContainer.new()
	settings_column.add_child(armor_model_controls)
	_section(armor_model_controls, "装甲模型")
	armor_label = _label("装甲：内置灯条与贴图", 13, Color("91acbb"))
	armor_model_controls.add_child(armor_label)
	_add_button(armor_model_controls, "选择装甲 GLB / glTF", _choose_model)
	_add_button(armor_model_controls, "恢复内置外观", func():
		selected_armor = ""
		_update_model_labels()
		_apply_fields())
	armor_model_controls.add_child(_label("参数修改立即生效；修改血量会设置当前血量。", 12, Color("91acbb"), true))
	_section(column, "操作")
	var manual_column = column
	_add_choice(column, "control.aim_mode", ["观测估计（延迟采样）", "当前点跟踪（不预测）", "未来真值（上限对照）"], ["estimated", "current", "truth"])
	control_label = _label("", 12, Color("ffcf88"), true)
	column.add_child(control_label)
	var observation_options = _foldout(settings_column, "模拟观测条件")
	_add_number(observation_options, "control.sample_hz", "采样频率 / Hz", 5, 120, 1)
	_add_number(observation_options, "control.observation_delay", "观测延迟 / ms", 0, 500, 1)
	_add_number(observation_options, "control.position_noise", "位置噪声 σ / mm", 0, 100, 1)
	observation_options.add_child(_label("仅用于观测估计模式。使用历史位置模拟采样，并非图像检测器。默认 30 Hz / 60 ms / 5 mm 是训练条件。", 12, Color("91acbb"), true))
	var manual_angles = _foldout(settings_column, "手动云台角度")
	yaw_input = _manual_angle(manual_angles, "Yaw / °", -180, 180)
	pitch_input = _manual_angle(manual_angles, "Pitch / ° · 上负", rad_to_deg(model.settings.gimbal.pitch_min), rad_to_deg(model.settings.gimbal.pitch_max))
	aim_button = Button.new()
	aim_button.text = "按住跟踪 / F"
	aim_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	aim_button.keep_pressed_outside = true
	manual_column.add_child(aim_button)
	fire_button = Button.new()
	fire_button.text = "按住发射 / Space"
	fire_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	fire_button.keep_pressed_outside = true
	manual_column.add_child(fire_button)
	remote = CheckButton.new()
	remote.text = "本机外部 IPC 控制"
	remote.button_pressed = bridge.enabled
	remote.disabled = not bridge.bound
	remote.toggled.connect(func(value):
		if not value and jnu_aim_runner.is_running():
			jnu_aim_runner.stop()
			if jnu_aim_toggle != null:
				jnu_aim_toggle.set_pressed_no_signal(false)
		bridge.set_enabled(value)
	)
	settings_column.add_child(remote)
	var quick_actions = HBoxContainer.new()
	quick_actions.add_theme_constant_override("separation", 6)
	column.add_child(quick_actions)
	pause_button = Button.new()
	pause_button.text = "暂停 P"
	pause_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pause_button.pressed.connect(_toggle_pause)
	quick_actions.add_child(pause_button)
	for action in [["重置 R", _reset_current], ["视角 V", _toggle_view]]:
		var button = Button.new()
		button.text = action[0]
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(action[1])
		quick_actions.add_child(button)
	_section(settings_column, "保存与导出")
	_add_button(settings_column, "保存当前配置", _save_config)
	_add_button(settings_column, "导出统计与事件", _export_stats)
	_add_button(settings_column, "保存云台图像", _capture_sensor)
	_add_toggle(record_column, "recording.enabled", "记录本轮射击")
	recording_label = _label("", 14, Color("5be2d4"), true)
	record_column.add_child(recording_label)
	shot_plot = ShotPlot.new()
	shot_plot.recorder = model.recorder
	shot_plot.custom_minimum_size = Vector2(270, 280)
	record_column.add_child(shot_plot)
	recording_detail = _label("", 12, Color("91acbb"), true)
	record_column.add_child(recording_detail)
	record_column.add_child(_label("绿点是实际命中；橙点是穿过目标平面后未命中。没有平面交点的弹丸不计入散布，仍计入命中率分母。\n每点使用碰撞时的装甲局部坐标；外框为最近一发的装甲尺寸。", 12, Color("91acbb"), true))
	_add_button(record_column, "导出逐发记录 CSV + JSON", _export_recording)
	record_column.add_child(_label("本轮统计在 R 重置时清空，请先导出。\n离靶终止点不是实际地面落点。", 12, Color("ffcf88"), true))
	column.add_child(_label("方向键调云台 · 右键拖动 · 滚轮缩放", 12, Color("91acbb"), true))
	var header = PanelContainer.new()
	header.position = Vector2(356, 18)
	header.set_anchors_preset(Control.PRESET_TOP_WIDE)
	header.offset_left = 356
	header.offset_right = -18
	header.offset_top = 18
	header.offset_bottom = 130
	header.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.07, 0.11, 0.92)))
	ui_root.add_child(header)
	var header_column = VBoxContainer.new()
	header_column.add_theme_constant_override("separation", 6)
	header.add_child(header_column)
	status_label = _label("", 14, Color("5be2d4"))
	header_column.add_child(status_label)
	stats_label = _label("", 19)
	header_column.add_child(stats_label)
	health_label = _label("", 14, Color("5be2d4"))
	header_column.add_child(health_label)
	var picture = PanelContainer.new()
	picture.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	picture.offset_left = -338
	picture.offset_right = -18
	picture.offset_top = 148
	picture.offset_bottom = 394
	picture.add_theme_stylebox_override("panel", _panel_style(Color("0c1b2a")))
	ui_root.add_child(picture)
	var picture_column = VBoxContainer.new()
	picture.add_child(picture_column)
	picture_column.add_child(_label("云台相机", 12, Color("91acbb")))
	var frame = TextureRect.new()
	frame.texture = world.sensor_viewport.get_texture()
	frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.custom_minimum_size = Vector2(290, 196)
	picture_column.add_child(frame)
	var sensor_reticle = Reticle.new()
	sensor_reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.add_child(sensor_reticle)
	_build_jnu_panel()
	main_reticle = Reticle.new()
	main_reticle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	main_reticle.visible = world.first_person
	ui_root.add_child(main_reticle)
	var footer = PanelContainer.new()
	footer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_left = 356
	footer.offset_right = -18
	footer.offset_top = -86
	footer.offset_bottom = -18
	footer.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.07, 0.11, 0.94)))
	ui_root.add_child(footer)
	var footer_column = VBoxContainer.new()
	footer.add_child(footer_column)
	event_label = _label("", 14)
	settings_column.add_child(event_label)
	event_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	footer_column.add_child(_label("P 暂停   ·   R 重置   ·   V 视角", 12, Color("829aab"), true))
	message_label = _label("RM 坐标：x 前 / y 左 / z 上 · Pitch 向下为正", 13, Color("91acbb"), true)
	footer_column.add_child(message_label)
	model_dialog = FileDialog.new()
	model_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	model_dialog.access = FileDialog.ACCESS_FILESYSTEM
	model_dialog.filters = PackedStringArray(["*.glb,*.gltf ; 3D glTF model"])
	model_dialog.file_selected.connect(_model_selected)
	ui_root.add_child(model_dialog)
	_build_function_editor()


func _load_fields() -> void:
	_updating_fields = true
	# Remove the previous profile's coupled limits before loading the next profile.
	fields["target.center.z"].min_value = 0.0
	fields["target.center.z"].max_value = 0.4
	fields["target.height_difference"].min_value = -0.1
	fields["target.height_difference"].max_value = 0.1
	fields["target.radius"].min_value = 0.0
	for path in fields:
		var value = _setting_get(model.settings, path)
		var input: Control = fields[path]
		if input is CheckButton:
			input.button_pressed = value
		elif input is LineEdit:
			input.text = value
		elif input is OptionButton:
			for index in range(input.item_count):
				if input.get_item_metadata(index) == value:
					input.select(index)
		else:
			if path in ANGLE_FIELDS:
				value = rad_to_deg(value)
			elif path == "weapon.delay":
				value *= 1000.0
			elif path in ["control.observation_delay", "control.position_noise"]:
				value *= 1000.0
			elif path == "target.max_health":
				value = model.max_health
			elif path == "target.radius":
				value = Presets.extent(model.settings.target)
			elif path == "target.center.z":
				value = Presets.lower_edge(model.settings.target)
			input.value = value
			var number: SpinBox = input if input is SpinBox else input.get_parent().get_child(1)
			number.get_line_edit().caret_column = 0
	for i in range(robot_select.item_count):
		if robot_select.get_item_metadata(i) == model.settings.appearance.robot:
			robot_select.select(i)
	team_select.select(0 if model.settings.appearance.team == "blue" else 1)
	_sync_camera_resolution()
	selected_armor = model.settings.appearance.armor_model
	_update_model_labels()
	_update_height_limits()
	_update_spacing_limits(model.settings.target)
	_updating_fields = false
	_sync_target_controls()
	yaw_input.value = rad_to_deg(model.yaw)
	pitch_input.value = rad_to_deg(model.pitch)


func _connect_live_controls() -> void:
	for path in fields:
		var input: Control = fields[path]
		if input is CheckButton:
			input.toggled.connect(_field_changed.bind(path))
		elif input is LineEdit:
			input.text_submitted.connect(_field_changed.bind(path))
		elif input is OptionButton:
			input.item_selected.connect(_field_changed.bind(path))
		else:
			input.value_changed.connect(_field_changed.bind(path))
	team_select.item_selected.connect(func(_index): _apply_fields())


func _field_changed(_value: Variant, path: String) -> void:
	_apply_fields(path)


func _camera_resolution_selected(index: int) -> void:
	if _updating_fields:
		return
	var size: Vector2i = camera_resolution.get_item_metadata(index)
	_updating_fields = true
	fields["camera.width"].value = size.x
	fields["camera.height"].value = size.y
	_updating_fields = false
	_apply_fields("camera")


func _sync_camera_resolution() -> void:
	var size = Vector2i(model.settings.camera.width, model.settings.camera.height)
	for index in range(camera_resolution.item_count):
		if camera_resolution.get_item_metadata(index) == size:
			camera_resolution.select(index)
			return
	if camera_resolution.item_count > CAMERA_RESOLUTIONS.size():
		camera_resolution.remove_item(camera_resolution.item_count - 1)
	camera_resolution.add_item("自定义 %d × %d" % [size.x, size.y])
	camera_resolution.set_item_metadata(camera_resolution.item_count - 1, size)
	camera_resolution.select(camera_resolution.item_count - 1)


func _apply_fields(changed_path: String = "") -> void:
	if _updating_fields:
		return
	var height_changed = changed_path in ["target.center.z", "target.height_difference", "target.module_height", "target.armor_tilt"]
	var geometry_changed = height_changed or changed_path in ["target.radius", "target.module_width", "target.lightbar_spacing"]
	if height_changed and not model.is_rune():
		_update_height_limits()
	var s = model.settings.duplicate(true)
	for path in fields:
		if path == "target.radius" or ((model.is_rune() or model.is_outpost()) and path.begins_with("target.")) \
				or (not model.is_rune() and path.begins_with("rune.")) \
				or (not model.is_outpost() and path.begins_with("outpost.")):
			continue
		# Editing a control must not round-trip untouched settings through UI conversions.
		if path != changed_path and not (changed_path == "camera" and path in ["camera.width", "camera.height"]):
			continue
		var input: Control = fields[path]
		var value: Variant
		if input is CheckButton:
			value = input.button_pressed
		elif input is LineEdit:
			value = input.text
		elif input is OptionButton:
			value = input.get_selected_metadata()
		else:
			value = input.value
		if path in ANGLE_FIELDS:
			value = deg_to_rad(value)
		elif path == "weapon.delay":
			value /= 1000.0
		elif path in ["control.observation_delay", "control.position_noise"]:
			value /= 1000.0
		_setting_set(s, path, value)
	if height_changed and not model.is_rune():
		s.target.center.z = fields["target.center.z"].value + Presets.vertical_half_height(s.target)
		s.target.height_difference = fields["target.height_difference"].value
	if geometry_changed and not model.is_rune():
		var spacing_error = _update_spacing_limits(s.target)
		if not spacing_error.is_empty():
			message_label.text = spacing_error
			return
		s.target.radius = Presets.radius_for_extent(fields["target.radius"].value, s.target)
	s.appearance.robot = robot_select.get_selected_metadata()
	s.appearance.team = "blue" if team_select.selected == 0 else "red"
	s.appearance.armor_model = selected_armor
	for path in [selected_armor]:
		if not path.is_empty():
			var test_model = preload("res://scripts/visual_assets.gd").load_model(path)
			if test_model == null:
				message_label.text = "模型加载失败，参数未应用：" + path.get_file()
				return
			test_model.free()
	var error = Settings.validate(s)
	if not error.is_empty():
		message_label.text = error
		return
	var rebuild: bool = s.appearance != model.settings.appearance
	if model.is_outpost():
		rebuild = rebuild or s.outpost.base_height != model.settings.outpost.base_height
	for key in ["module_width", "module_height", "lightbar_spacing", "lightbar_length"]:
		rebuild = rebuild or s.target[key] != model.settings.target[key]
	model.apply_settings(s, changed_path in ["target.max_health", "robot"])
	_sync_target_controls()
	_sync_camera_resolution()
	if rebuild:
		world.rebuild_target()
	world.update_world()
	_update_status()
	message_label.text = "参数已生效 · " + Presets.ROBOTS[s.appearance.robot].label
	if changed_path == "target.rotation_function":
		_check_function_draft(fields[changed_path].text)


func _reset_current() -> void:
	model.reset()
	bridge.reset_session()
	if has_graphics:
		world.rebuild_target()
		pause_button.text = "暂停 P"
		yaw_input.value = rad_to_deg(model.yaw)
		pitch_input.value = rad_to_deg(model.pitch)


func _toggle_pause() -> void:
	model.paused = not model.paused
	model.stop()
	model.session_id = "%d-%d" % [Time.get_ticks_usec(), randi()]
	bridge.reset_session()
	pause_button.text = "继续 P" if model.paused else "暂停 P"


func _toggle_view() -> void:
	world.first_person = not world.first_person
	main_reticle.visible = world.first_person
	_sync_view()


func _sync_view() -> void:
	first_person_image.visible = world.first_person
	get_viewport().disable_3d = world.first_person


func _robot_selected(index: int) -> void:
	var previous: String = model.settings.appearance.robot
	if Presets.ROBOTS[previous].type == "armor":
		armor_profiles[previous] = model.settings.target.duplicate(true)
	var name: String = robot_select.get_item_metadata(index)
	var s = model.settings.duplicate(true)
	if Presets.ROBOTS[name].type == "armor" and armor_profiles.has(name):
		s.target = armor_profiles[name].duplicate(true)
		s.appearance.robot = name
	else:
		Presets.apply_robot(s, name)
	var error = Settings.validate(s)
	if not error.is_empty():
		message_label.text = error
		return
	model.apply_settings(s, Presets.ROBOTS[name].type == "armor")
	if Presets.ROBOTS[previous].type != "armor" or Presets.ROBOTS[name].type != "armor":
		bridge.reset_session()
	world.rebuild_target()
	_load_fields()
	_update_status()


func _sync_target_controls() -> void:
	var enabled: bool = model.is_rune()
	var vehicle: bool = Presets.ROBOTS[model.settings.appearance.robot].type == "armor"
	armor_controls.visible = vehicle
	armor_model_controls.visible = vehicle
	outpost_controls.visible = model.is_outpost()
	rune_controls.visible = enabled
	# Damage is an armor-only setting; ballistics and launch response remain shared.
	fields["weapon.damage"].get_parent().visible = vehicle
	spin_controls.visible = model.settings.target.rotate
	harmonic_controls.visible = model.settings.target.rotation_mode == "sine"
	function_controls.visible = model.settings.target.rotation_mode == "custom"
	fields["target.omega"].get_parent().visible = not function_controls.visible
	aim_button.text = "未来真值跟踪 / F" if model.settings.control.aim_mode == "truth" else "按住跟踪 / F"
	control_label.text = {"current": "当前真值点跟踪，无运动提前量。", "truth": "直接读取未来位置与速度：这是理论上限，不是算法命中率。", "estimated": "历史采样 → 匀速估计，无未来轨迹信息。"}[model.settings.control.aim_mode]


func _rebuild_outpost() -> void:
	if not model.paused and model.rebuild_outpost():
		message_label.text = "前哨站已重建：750 HP，保留本轮停转状态"
		world.update_world()
		_update_status()


func _start_rune() -> void:
	if model.is_rune() and not model.paused:
		message_label.text = "激活开始" if model.rune.start(model.time) else "当前无法开始"
		_update_status()


func _update_status() -> void:
	var s = model.metrics()
	var health_input: SpinBox = fields["target.max_health"]
	if get_viewport().gui_get_focus_owner() != health_input.get_line_edit():
		_updating_fields = true
		health_input.value = model.health
		_updating_fields = false
	status_label.text = "%s  ·  %.2f s  ·  %d FPS" % [
		"已暂停" if model.paused else "运行中", model.time, Engine.get_frames_per_second()]
	status_label.tooltip_text = bridge.status
	if not model.is_rune() and not model.is_outpost():
		status_label.text += "  ·  " + ("静止" if not model.settings.target.rotate else {"constant": "匀速", "sine": "正余弦", "custom": "自定义函数"}[model.settings.target.rotation_mode])
		if model.settings.target.rotate:
			status_label.text += "  ω %+.2f rad/s" % model.target_angular_velocity(model.time)
	if jnu_aim_toggle != null and jnu_aim_toggle.button_pressed != jnu_aim_runner.is_running():
		jnu_aim_toggle.set_pressed_no_signal(jnu_aim_runner.is_running())
	_update_jnu_telemetry()
	var control_text = "自瞄控制" if (bridge.enabled and (jnu_aim_runner.is_running() or not bridge.telemetry.is_empty())) else ("外部控制" if bridge.enabled else {"current": "当前点", "truth": "未来真值·理论上限", "estimated": "历史观测估计"}[model.settings.control.aim_mode])
	status_label.text += "  ·  " + control_text
	status_label.tooltip_text = bridge.status + " · " + ("无阻力·零散布" if _ideal_ballistics() else "无阻力·含散布")
	status_label.clip_text = true
	health_label.clip_text = true
	stats_label.text = "命中 %d / %d    %.1f%%     发射 %d    在途 %d" % [
		s.hit, s.resolved, s.hit_rate * 100.0, s.fired, s.in_flight]
	stats_label.tooltip_text = "本轮累计统计，切换模式不会清空。记录页按来源分组；独立对照请先导出，再按 R 重置。"
	health_label.text = "生命 %d / %d HP  ·  %s  ·  伤害 %d  ·  击毁 %d" % [
		model.health, model.max_health, "存活" if model.health > 0 else "已击毁 / 灯条熄灭", s.damage, s.kills]
	health_label.add_theme_color_override("font_color", Color("5be2d4") if model.health > 0 else Color("ff6a72"))
	if model.is_outpost():
		var state = model.outpost.snapshot(model.time)
		var states = {"rotating": "旋转中", "returning": "停转归位中", "stopped": "已停转"}
		health_label.text = "  前哨站（2026） · %d/%d HP · %.2f s · %s · ω %+.2f rad/s" % [model.health, model.max_health, state.elapsed, states[state.state], state.angular_velocity]
		outpost_rebuild.disabled = model.paused or model.health > 0 or state.elapsed >= 300
	if model.is_rune():
		var rune_state = model.rune.snapshot()
		health_label.text = "  %s（%d） · %s · 组 %d/5 · 击中 %d · %s" % [
			"大符" if model.rune.big else "小符", model.rune.year, rune_state.state,
			rune_state.groups, rune_state.hits, rune_state.outcome]
		health_label.add_theme_color_override("font_color", Color("5be2d4"))
		rune_start.disabled = model.paused

	event_label.text = "  落地 %d  ·  离靶/超时 %d  ·  命中/秒 %.2f\n  实际 Yaw %.2f°  /  Pitch %.2f°    本机指令 %d / 拒绝 %d" % [
		s.ground, s.expired, s.hits_per_second, rad_to_deg(model.yaw),
		rad_to_deg(model.pitch), bridge.received, bridge.rejected]
	if tracking_held:
		message_label.text = "F 连续跟踪 · 目标 %d · Space 发射" % tracking_armor if tracking_armor >= 0 else "F 连续跟踪 · 暂无有效点亮目标"
	if model.settings.target.rotation_mode == "custom" and not model.rotation_function.error.is_empty():
		message_label.text = model.rotation_function.error
	_update_recording()


func _choose_model() -> void:
	model_dialog.popup_centered_ratio(0.7)


func _check_function_draft(source: String) -> void:
	if function_state == null:
		return
	var probe = RotationFunction.new()
	var problem = probe.configure(source)
	function_state.text = problem if not problem.is_empty() else ("已应用 · 角速度函数" if source == model.settings.target.rotation_function else "草稿有效，尚未应用")
	function_state.add_theme_color_override("font_color", Color("ff866b") if not problem.is_empty() else Color("91acbb"))


func _build_function_editor() -> void:
	function_dialog = Window.new()
	function_dialog.visible = false
	function_dialog.title = "自定义角速度 ω(t)"
	function_dialog.size = Vector2i(680, 560)
	function_dialog.min_size = Vector2i(580, 490)
	function_dialog.transient = true
	function_dialog.exclusive = true
	function_dialog.close_requested.connect(func(): function_dialog.hide())
	add_child(function_dialog)
	var margin = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	function_dialog.add_child(margin)
	var column = VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.theme = ui_root.theme
	margin.add_child(column)
	column.add_child(_label("输入角速度 ω(t)，单位 rad/s；t 是应用后的秒数。", 15))
	function_editor = TextEdit.new()
	function_editor.custom_minimum_size.y = 80
	function_editor.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	column.add_child(function_editor)
	function_editor.text_changed.connect(_preview_function)
	var examples = OptionButton.new()
	examples.add_item("选择示例（只填入草稿）")
	for example in ["4", "4 + 2*sin(2*pi*t/3)", "3*cos(t)", "min(2*t, 6)", "1/2 + sin(t)^2"]:
		examples.add_item(example)
	examples.item_selected.connect(func(index: int):
		if index > 0:
			function_editor.text = examples.get_item_text(index)
			_preview_function())
	column.add_child(examples)
	function_feedback = _label("", 13, Color("91acbb"), true)
	column.add_child(function_feedback)
	function_preview = preload("res://scripts/rotation_plot.gd").new()
	function_preview.custom_minimum_size = Vector2(520, 200)
	function_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(function_preview)
	column.add_child(_label("支持 pi / π、科学计数法、^ 幂运算；1/2 按 0.5 计算。\n仅支持数学表达式，速度限制 ±50 rad/s；修改草稿不影响正在运行的轨迹。", 12, Color("91acbb"), true))
	_add_button(column, "应用函数并关闭", func():
		var probe = RotationFunction.new()
		var problem = probe.configure(function_editor.text)
		if not problem.is_empty():
			function_feedback.text = problem
			return
		fields["target.rotation_function"].text = function_editor.text.strip_edges()
		_apply_fields("target.rotation_function")
		if model.settings.target.rotation_function == fields["target.rotation_function"].text:
			function_dialog.hide())


func _open_function_editor() -> void:
	function_editor.text = fields["target.rotation_function"].text
	_preview_function()
	function_dialog.popup_centered()
	function_editor.grab_focus()


func _preview_function() -> void:
	var problem: String = function_preview.preview(function_editor.text)
	function_feedback.text = problem if not problem.is_empty() else "草稿有效 · 0–6 秒速度曲线预览 · 尚未应用"
	function_feedback.add_theme_color_override("font_color", Color("ff866b") if not problem.is_empty() else Color("5be2d4"))


func _ideal_ballistics() -> bool:
	var weapon: Dictionary = model.settings.weapon
	return weapon.yaw_std == 0.0 and weapon.pitch_std == 0.0 and weapon.speed_std == 0.0 \
		and weapon.yaw_bias == 0.0 and weapon.pitch_bias == 0.0


func _load_error_example() -> void:
	var updated: Dictionary = model.settings.duplicate(true)
	updated.weapon.yaw_std = deg_to_rad(0.25)
	updated.weapon.pitch_std = deg_to_rad(0.25)
	updated.weapon.speed_std = 0.6
	model.apply_settings(updated)
	_load_fields()
	_update_status()
	message_label.text = "已加载训练示例：水平/垂直散布 σ=0.25°，弹速 σ=0.60 m/s；请按实测值校准。"


func _update_recording() -> void:
	var summary: Dictionary = model.recorder.summary()
	recording_label.text = "本轮记录 %d 发 · 命中 %d\n命中率 %.2f%% · 可测穿靶点 %d" % [
		summary.resolved, summary.hits, summary.hit_rate * 100, summary.plane_samples]
	var lines = ""
	if summary.plane_samples:
		lines += "水平范围：%+.2f ～ %+.2f mm\n垂直范围：%+.2f ～ %+.2f mm\n中心偏差：(%+.2f, %+.2f) mm\n中心距 RMSE：%.2f mm\n" % [
			summary.minimum_uv_m[0] * 1000, summary.maximum_uv_m[0] * 1000,
			summary.minimum_uv_m[1] * 1000, summary.maximum_uv_m[1] * 1000,
			summary.mean_uv_m[0] * 1000, summary.mean_uv_m[1] * 1000, summary.rmse_m * 1000]
	lines += "无穿靶平面记录：%d 发\n" % summary.no_plane_sample
	if summary.ground_count:
		lines += "实际落地 %d 发\n地面 x：%.2f ～ %.2f m\n地面 y：%.2f ～ %.2f m\n" % [summary.ground_count,
			summary.ground_minimum_xy_m[0], summary.ground_maximum_xy_m[0],
			summary.ground_minimum_xy_m[1], summary.ground_maximum_xy_m[1]]
	var names = {"truth_prediction": "未来真值上限", "sampled_estimate": "历史观测估计", "current_point": "当前点跟踪", "manual": "手动", "external": "外部控制", "external_or_script": "脚本"}
	for source in summary.sources:
		var counts: Dictionary = summary.sources[source]
		lines += "%s：%d/%d，%.2f%%\n" % [names.get(source, source), counts.hits, counts.resolved, float(counts.hits) / counts.resolved * 100]
	if not model.recorder.records.is_empty():
		var last: Dictionary = model.recorder.records.back()
		var result_names = {"hit": "装甲命中", "body": "结构碰撞", "ground": "实际落地", "expired": "离靶/超时终止"}
		lines += "最近 #%d：%s\n终点 (%.3f, %.3f, %.3f) m" % [last.id, result_names[last.result], last.position[0], last.position[1], last.position[2]]
		lines += "\n飞行 %.2f ms · 初速 %.2f m/s" % [last.flight_time * 1000.0, last.actual_speed]
		if not last.sample.is_empty():
			lines += "\n板内坐标 (%+.2f, %+.2f) mm" % [last.sample.uv[0] * 1000, last.sample.uv[1] * 1000]
	recording_detail.text = lines
	shot_plot.recorder = model.recorder
	shot_plot.queue_redraw()


func _export_recording() -> void:
	DirAccess.make_dir_recursive_absolute("res://captures")
	var base = "res://captures/shots_%d" % Time.get_ticks_usec()
	var error = model.recorder.save_csv(base + ".csv")
	if error != OK:
		message_label.text = "记录导出失败：CSV 无法写入"
		return
	var file = FileAccess.open(base + ".json", FileAccess.WRITE)
	if file == null:
		message_label.text = "CSV 已保存，JSON 无法写入"
		return
	file.store_string(JSON.stringify({"summary": model.recorder.summary(), "shots": model.recorder.records,
		"scenario": _json_settings(model.settings), "stats": model.metrics(),
		"notes": "position is the physical contact or termination point, not a predicted landing. sample is the panel-local plane crossing in meters; absent samples are excluded from spread statistics."}, "  "))
	message_label.text = "已导出 CSV + JSON：" + ProjectSettings.globalize_path(base)


func _model_selected(path: String) -> void:
	selected_armor = path
	_update_model_labels()
	_apply_fields()


func _update_model_labels() -> void:
	armor_label.text = "装甲：" + (selected_armor.get_file() if not selected_armor.is_empty() else "内置灯条与贴图")


func _save_config() -> void:
	var path = "user://last_scenario.cfg"
	var error = Settings.save_file(model.settings, path)
	message_label.text = "配置已保存：" + ProjectSettings.globalize_path(path) if error == OK else "保存配置失败"


func _export_stats() -> void:
	DirAccess.make_dir_recursive_absolute("res://captures")
	var path = "res://captures/round_%s.json" % Time.get_datetime_string_from_system().replace(":", "-")
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		message_label.text = "导出失败：无法写入 captures/"
		return
	var result = model.snapshot()
	result["scenario"] = _json_settings(model.settings)
	result["events"] = model.events
	result["shots"] = model.recorder.records
	file.store_string(JSON.stringify(result, "  "))
	message_label.text = "统计已导出：" + ProjectSettings.globalize_path(path)


func _capture_sensor() -> void:
	DirAccess.make_dir_recursive_absolute("res://captures")
	await RenderingServer.frame_post_draw
	var path = "res://captures/camera_%d.png" % Time.get_ticks_msec()
	var error = world.sensor_viewport.get_texture().get_image().save_png(path)
	message_label.text = "相机图像已保存：" + ProjectSettings.globalize_path(path) if error == OK else "保存图像失败"


func _capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	var error = get_viewport().get_texture().get_image().save_png(path)
	print("SCREENSHOT %s error=%d" % [path, error])


func _json_settings(s: Dictionary) -> Dictionary:
	var result = s.duplicate(true)
	for section in result:
		for key in result[section]:
			if result[section][key] is Vector3:
				result[section][key] = model.vec(result[section][key])
	return result


func _setting_get(s: Dictionary, path: String) -> Variant:
	var parts = path.split(".")
	var value = s[parts[0]][parts[1]]
	if parts.size() == 3:
		return value.x if parts[2] == "x" else value.z
	return value


func _setting_set(s: Dictionary, path: String, value: Variant) -> void:
	var parts = path.split(".")
	if parts.size() == 3:
		var vector: Vector3 = s[parts[0]][parts[1]]
		if parts[2] == "x":
			vector.x = value
		else:
			vector.z = value
		s[parts[0]][parts[1]] = vector
	else:
		s[parts[0]][parts[1]] = value


func _add_number(parent: VBoxContainer, path: String, text: String, minimum: float, maximum: float, step: float) -> void:
	var row = HBoxContainer.new()
	parent.add_child(row)
	var label = _label(text, 13)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var input = SpinBox.new()
	input.min_value = minimum
	input.max_value = maximum
	input.step = 1.0 if path in Settings.INTEGER_FIELDS else (0.001 if path in GEOMETRY_FIELDS else 0.01)
	input.custom_arrow_step = step
	input.update_on_text_changed = true
	input.custom_minimum_size.x = 106
	row.add_child(input)
	fields[path] = input


func _add_slider(parent: VBoxContainer, path: String, text: String, minimum: float, maximum: float) -> void:
	var label = _label(text, 13)
	parent.add_child(label)
	var slider = HSlider.new()
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = 0.001 if path in GEOMETRY_FIELDS else 0.01
	slider.custom_minimum_size = Vector2(80, 24)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var row = HBoxContainer.new()
	parent.add_child(row)
	row.add_child(slider)
	var input = SpinBox.new()
	input.custom_arrow_step = slider.step
	input.update_on_text_changed = true
	input.custom_minimum_size.x = 130
	row.add_child(input)
	slider.share(input)
	fields[path] = slider
	slider_labels[path] = label


func _update_height_limits() -> void:
	var previous = _updating_fields
	_updating_fields = true
	var height: HSlider = fields["target.center.z"]
	var difference: HSlider = fields["target.height_difference"]
	# The UI edits lower-edge height directly; the model stores the tilted module's center.
	height.min_value = maxf(0.0, -difference.value)
	height.max_value = 0.4 - maxf(0.0, difference.value)
	var lower = height.value
	difference.min_value = maxf(-0.1, -lower)
	difference.max_value = minf(0.1, 0.4 - lower)
	slider_labels["target.center.z"].text = "基准装甲下沿 %.0f mm" % (lower * 1000.0)
	slider_labels["target.height_difference"].text = "两组装甲高度差 %+.0f mm" % (difference.value * 1000.0)
	_updating_fields = previous


func _update_spacing_limits(target: Dictionary) -> String:
	var probe = target.duplicate()
	probe.radius = Presets.minimum_radius(target)
	var minimum = ceil((Presets.extent(probe) - 1e-9) * 1000.0) / 1000.0
	if minimum > Presets.MAX_EXTENT:
		return "当前装甲尺寸和高度差无法在 600 mm 内保持间隙，请减小尺寸或高度差。"
	var previous = _updating_fields
	_updating_fields = true
	var spacing: HSlider = fields["target.radius"]
	spacing.min_value = minimum
	spacing.max_value = Presets.MAX_EXTENT
	slider_labels["target.radius"].text = "装甲伸展 %.0f mm · 上限 600 mm" % (spacing.value * 1000.0)
	_updating_fields = previous
	return ""


func _manual_angle(parent: VBoxContainer, text: String, minimum: float, maximum: float) -> SpinBox:
	_add_number(parent, text, text, minimum, maximum, 0.1)
	var result: SpinBox = fields[text]
	result.step = 0.01
	fields.erase(text)
	return result


func _add_toggle(parent: VBoxContainer, path: String, text: String) -> void:
	var button = CheckButton.new()
	button.text = text
	parent.add_child(button)
	fields[path] = button


func _add_choice(parent: VBoxContainer, path: String, labels: Array, values: Array) -> void:
	var input = OptionButton.new()
	for index in range(labels.size()):
		input.add_item(labels[index])
		input.set_item_metadata(index, values[index])
	parent.add_child(input)
	fields[path] = input


func _tab_column(tabs: TabContainer, title: String) -> VBoxContainer:
	var scroll = ScrollContainer.new()
	scroll.name = title
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tabs.add_child(scroll)
	var column = VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	scroll.add_child(column)
	return column


func _foldout(parent: VBoxContainer, title: String) -> VBoxContainer:
	var toggle = Button.new()
	toggle.text = "▸  " + title
	toggle.toggle_mode = true
	toggle.alignment = HORIZONTAL_ALIGNMENT_LEFT
	parent.add_child(toggle)
	var content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 6)
	content.visible = false
	parent.add_child(content)
	toggle.toggled.connect(func(open: bool):
		content.visible = open
		toggle.text = ("▾  " if open else "▸  ") + title)
	return content


func _section(parent: VBoxContainer, text: String) -> void:
	var separator = HSeparator.new()
	parent.add_child(separator)
	parent.add_child(_label(text, 14, Color("5be2d4")))


func _add_button(parent: VBoxContainer, text: String, action: Callable) -> Button:
	var button = Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _label(text: String, font_size: int, color: Color = Color("d5e2e9"), wrap: bool = false) -> Label:
	var label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


func _panel_style(color: Color) -> StyleBoxFlat:
	var style = StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color("253646")
	style.set_border_width_all(1)
	style.set_corner_radius_all(12)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	return style


func _set_jnu_aim(value: bool) -> void:
	if value:
		bridge.set_enabled(true)
		if remote != null:
			remote.set_pressed_no_signal(bridge.enabled)
		var result = jnu_aim_runner.start(model.settings.ipc.channel, jnu_auto_fire)
		var ok = result.get("ok", false)
		if not ok:
			bridge.set_enabled(false)
			if remote != null:
				remote.set_pressed_no_signal(false)
			if jnu_aim_toggle != null:
				jnu_aim_toggle.set_pressed_no_signal(false)
			push_warning(result.get("message", "启动 JNU 自瞄失败"))
		if message_label != null:
			message_label.text = result.get("message", "")
	else:
		jnu_aim_runner.stop()
		bridge.set_enabled(false)
		if remote != null:
			remote.set_pressed_no_signal(false)
		if jnu_aim_toggle != null:
			jnu_aim_toggle.set_pressed_no_signal(false)
		if message_label != null:
			message_label.text = "已停止 JNU 自瞄，切回本地控制"
	_update_jnu_telemetry()


func _accent_button(button: Button) -> void:
	for state in ["normal", "hover", "pressed"]:
		var style = _panel_style(Color("153e43") if state == "normal" else Color("1e5559"))
		style.border_color = Color("367a7d")
		style.content_margin_top = 8
		style.content_margin_bottom = 8
		button.add_theme_stylebox_override(state, style)
	button.add_theme_color_override("font_color", Color("d4fff5"))


func _build_jnu_panel() -> void:
	var panel = PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.offset_left = -338
	panel.offset_right = -18
	panel.offset_top = 404
	panel.anchor_bottom = 1.0
	panel.offset_bottom = -110
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.04, 0.075, 0.11, 0.97)))
	ui_root.add_child(panel)
	var scroll = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	var box = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 10)
	scroll.add_child(box)
	var heading = HBoxContainer.new()
	heading.add_theme_constant_override("separation", 8)
	box.add_child(heading)
	var title = _label("自瞄", 16, Color("e4eff4"))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	jnu_status_badge = _label("未连接", 12, Color("829aab"))
	heading.add_child(jnu_status_badge)
	aim_connection_toggle = Button.new()
	aim_connection_toggle.text = "连接设置"
	aim_connection_toggle.tooltip_text = "修改程序路径、配置与构建命令"
	aim_connection_toggle.toggle_mode = true
	heading.add_child(aim_connection_toggle)

	aim_connection_panel = AimbotConnectionPanel.new()
	box.add_child(aim_connection_panel)
	aim_connection_panel.setup(self)
	aim_connection_panel.visible = false
	var controls = VBoxContainer.new()
	controls.add_theme_constant_override("separation", 10)
	box.add_child(controls)
	aim_connection_toggle.toggled.connect(func(opened: bool):
		aim_connection_panel.visible = opened
		controls.visible = not opened
		aim_connection_toggle.text = "返回" if opened else "连接设置"
		panel.offset_top = 150 if opened else 404)

	var connection_row = HBoxContainer.new()
	controls.add_child(connection_row)
	jnu_aim_toggle = CheckButton.new()
	jnu_aim_toggle.text = "连接程序"
	jnu_aim_toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	jnu_aim_toggle.button_pressed = jnu_aim_runner.is_running()
	jnu_aim_toggle.disabled = not bridge.bound
	jnu_aim_toggle.toggled.connect(func(value: bool): _set_jnu_aim(value))
	connection_row.add_child(jnu_aim_toggle)
	jnu_aim_switch = CheckButton.new()
	jnu_aim_switch.text = "瞄准跟随"
	jnu_aim_switch.button_pressed = bridge.jnu_aim
	jnu_aim_switch.disabled = not bridge.bound
	jnu_aim_switch.toggled.connect(func(value: bool):
		bridge.jnu_aim = value
		bridge.publish_state())
	connection_row.add_child(jnu_aim_switch)

	jnu_fire_select = OptionButton.new()
	jnu_fire_select.add_item("自动发射")
	jnu_fire_select.set_item_metadata(0, "auto")
	jnu_fire_select.add_item("手动发射")
	jnu_fire_select.set_item_metadata(1, "off")
	jnu_fire_select.add_item("持续连发")
	jnu_fire_select.set_item_metadata(2, "force")
	jnu_fire_select.tooltip_text = "手动模式只在按住发射按钮时射击；自动模式由程序判断开火时机。"
	jnu_fire_select.selected = 0 if jnu_auto_fire else 1
	jnu_fire_select.disabled = not bridge.bound
	jnu_fire_select.item_selected.connect(func(idx: int):
		bridge.jnu_fire_mode = str(jnu_fire_select.get_item_metadata(idx))
		bridge.publish_state())
	controls.add_child(jnu_fire_select)

	jnu_manual_fire_btn = Button.new()
	jnu_manual_fire_btn.text = "按住发射"
	jnu_manual_fire_btn.tooltip_text = "保持瞄准跟随，按住发射；松开立即停火。"
	jnu_manual_fire_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	jnu_manual_fire_btn.keep_pressed_outside = true
	jnu_manual_fire_btn.disabled = not bridge.bound
	_accent_button(jnu_manual_fire_btn)
	controls.add_child(jnu_manual_fire_btn)
	jnu_telemetry_label = _label("", 12, Color("91acbb"), true)
	controls.add_child(jnu_telemetry_label)
	var options = _foldout(controls, "高级控制")
	var gate_row = HBoxContainer.new()
	gate_row.add_child(_label("开火误差 / °", 12, Color("91acbb")))
	jnu_fire_gate_spin = SpinBox.new()
	jnu_fire_gate_spin.min_value = 0.1
	jnu_fire_gate_spin.max_value = 10.0
	jnu_fire_gate_spin.step = 0.1
	jnu_fire_gate_spin.value = bridge.jnu_fire_gate_deg
	jnu_fire_gate_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	jnu_fire_gate_spin.editable = bridge.bound
	jnu_fire_gate_spin.value_changed.connect(func(val: float):
		bridge.jnu_fire_gate_deg = val
		bridge.publish_state())
	gate_row.add_child(jnu_fire_gate_spin)
	options.add_child(gate_row)
	_update_jnu_telemetry()


func _update_jnu_telemetry() -> void:
	if jnu_telemetry_label == null:
		return
	if jnu_status_badge != null:
		var active = not bridge.telemetry.is_empty() and (Time.get_ticks_usec() - bridge.last_telemetry_usec) < 1200000
		jnu_status_badge.text = "已连接" if active else ("连接中" if jnu_aim_runner.is_running() else "未连接")
		jnu_status_badge.add_theme_color_override("font_color", Color("5bd6c4") if active else Color("829aab"))
	if not bridge.bound:
		jnu_telemetry_label.text = "本机 IPC 未启用"
		jnu_telemetry_label.add_theme_color_override("font_color", Color("91acbb"))
		return
	var fresh_telemetry = not bridge.telemetry.is_empty() and (Time.get_ticks_usec() - bridge.last_telemetry_usec) < 1200000
	if bridge.enabled and fresh_telemetry:
		var t = bridge.telemetry
		var st = str(t.get("status", "-"))
		if st == "loading_engine":
			jnu_telemetry_label.text = "模型加载中，首次启动需要一些时间…"
			jnu_telemetry_label.add_theme_color_override("font_color", Color("ffcf88"))
			return
		var err = float(t.get("err_deg", 999.0))
		var err_str = "%.2f°" % err if err < 180.0 else "--"
		var state_name: String = {"tracking": "正在跟踪", "detecting": "搜索目标", "temp_lost": "短暂丢失", "lost": "搜索目标"}.get(st, st)
		jnu_telemetry_label.text = "%s  ·  %.0f FPS\n检测 %d  ·  误差 %s  ·  %s" % [
			state_name, float(t.get("fps", 0.0)), int(t.get("last_det", 0)), err_str,
			"发射中" if bool(t.get("fire", false)) else "停火"]
		jnu_telemetry_label.add_theme_color_override("font_color", Color("5be2d4") if st == "tracking" else Color("ffcf88"))
		return
	if jnu_aim_runner.was_started and not jnu_aim_runner.is_running():
		var tail = jnu_aim_runner.tail_log(2)
		jnu_telemetry_label.text = "sim_mpc 已退出" + (":\n" + tail if not tail.is_empty() else "（查看 /tmp/sim_mpc_*.log）")
		jnu_telemetry_label.add_theme_color_override("font_color", Color("ff866b"))
		return
	if bridge.enabled:
		jnu_telemetry_label.text = "等待视觉程序连接…"
		jnu_telemetry_label.add_theme_color_override("font_color", Color("ffcf88"))
	else:
		jnu_telemetry_label.text = "打开「连接程序」开始检测与跟踪。"
		jnu_telemetry_label.add_theme_color_override("font_color", Color("91acbb"))
