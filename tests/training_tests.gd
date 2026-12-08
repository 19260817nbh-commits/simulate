extends SceneTree

const Settings = preload("res://scripts/settings.gd")
const Simulation = preload("res://scripts/simulation.gd")
const RotationFunction = preload("res://scripts/rotation_function.gd")
const Assist = preload("res://scripts/aim_assist.gd")
var failures: Array[String] = []
var checks = 0


func _initialize() -> void:
	call_deferred("run")


func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures.append(message)
		push_error(message)


func near(actual: float, expected: float, message: String, tolerance: float = 0.000001) -> void:
	check(absf(actual - expected) < tolerance, message + ": %.9f / %.9f" % [actual, expected])


func advance(sim: RefCounted, seconds: float) -> void:
	for i in range(int(ceil(seconds * 240))):
		sim.step(1.0 / 240.0)


func run() -> void:
	var function = RotationFunction.new()
	check(function.configure("4 + 2*sin(2*PI*t/3)").is_empty(), "custom expression compiles")
	near(function.speed(0.75), 6, "custom angular speed")
	near(function.angle(0.75), 3 + 3 / PI, "custom speed integrates into angle")
	near(function.angle(0.12), 4 * 0.12 + 3 / PI * (1 - cos(2 * PI * 0.12 / 3)), "earlier queries reuse cache accurately")
	near(function.angle(0.751), 4 * 0.751 + 3 / PI * (1 - cos(2 * PI * 0.751 / 3)), "fractional cache interval integrates accurately")
	var alternate = RotationFunction.new()
	alternate.configure("4 + 2*sin(2*PI*t/3)")
	for t in [0.001, 0.2, 0.63, 0.81, 1.234]:
		near(function.angle(t), alternate.angle(t), "custom trajectory independent of query order")
	check(not function.configure("load('file')").is_empty(), "object and file calls are rejected")
	check(not function.configure("randf()").is_empty(), "nondeterministic expressions rejected")
	check(not function.configure("sin(").is_empty(), "invalid syntax rejected")
	function.configure("1000")
	near(function.speed(1), 50, "positive speed clamp")
	function.configure("-1000")
	near(function.angle(0.2), -10, "negative speed clamp integrated consistently")
	var s = Settings.defaults()
	s.target.rotate = true
	s.target.rotation_mode = "custom"
	s.target.rotation_function = "4 + 2*sin(2*PI*t/3)"
	check(Settings.validate(s).is_empty(), "custom configuration validates")
	var sim = Simulation.new(s)
	advance(sim, 0.12)
	var angle: float = sim.target_pose(sim.time).angle
	var changed = sim.settings.duplicate(true)
	changed.target.rotation_function = "2*cos(t)"
	sim.apply_settings(changed)
	near(sim.target_pose(sim.time).angle, angle, "function edit preserves current pose")
	advance(sim, 0.1)
	near(sim.target_pose(sim.time).angle, angle + 2*sin(0.1), "new function advances from edit time")
	var config_path = "user://training_test.cfg"
	check(Settings.save_file(changed, config_path) == OK, "custom settings save")
	var loaded = Settings.load_file(config_path)
	check(loaded.ok and loaded.settings.target.rotation_function == "2*cos(t)", "custom expression round trips")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(config_path))
	s = Settings.defaults()
	s.target.armor_tilt = 0.0
	s.target.center.z = 0.25
	s.target.max_health = 10000
	s.weapon.gravity = 0.0
	sim = Simulation.new(s)
	sim.command.source = "manual"
	var aim: Dictionary = Assist.solve(sim, false)
	sim._spawn(0, aim.yaw, aim.pitch)
	advance(sim, 0.5)
	check(sim.recorder.records.size() == 1 and sim.recorder.hits == 1, "one collision creates one shot record")
	near(sim.recorder.summary().rmse_m, 0, "centered shot has zero center error", 0.00001)
	var point = sim.recorder.records[0].position
	near(point[0], s.target.center.x - s.target.radius, "record stores true contact position", 0.00001)
	sim._spawn(sim.time, aim.yaw + 0.05, aim.pitch)
	advance(sim, 0.5)
	check(sim.recorder.records.size() == 2 and sim.recorder.hits == 1, "miss participates in accuracy denominator")
	check(not sim.recorder.records.back().sample.is_empty(), "near miss retains plane crossing outside armor")
	check(sim.recorder.summary().maximum_uv_m[0] - sim.recorder.summary().minimum_uv_m[0] > 0.1, "spread range includes missed shot")
	near(sim.recorder.summary().hit_rate, 0.5, "recorder accuracy reflects physical results")
	sim._spawn(sim.time, aim.yaw + PI, aim.pitch)
	advance(sim, 0.5)
	check(sim.recorder.summary().no_plane_sample == 1, "shot away from target has no fabricated plane point")
	check(sim.recorder.summary().plane_samples == 2, "unmeasurable shot excluded from spread only")
	near(sim.recorder.summary().hit_rate, 1.0 / 3.0, "unmeasurable miss still counts in hit rate")
	var csv = "user://training_shots.csv"
	check(sim.recorder.save_csv(csv) == OK, "records export to CSV")
	var file = FileAccess.open(csv, FileAccess.READ)
	var header = file.get_csv_line()
	check(header.has("plane_u_m") and header.has("end_z_m"), "export distinguishes plane points and physical terminal points")
	for i in range(2):
		file.get_csv_line()
	var no_sample = file.get_csv_line()
	check(no_sample[11] == "" and no_sample[12] == "", "missing plane coordinates export as blank")
	file.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(csv))
	changed = sim.settings.duplicate(true)
	changed.recording.enabled = false
	sim.apply_settings(changed)
	sim._spawn(sim.time, aim.yaw, aim.pitch)
	advance(sim, 0.5)
	check(sim.recorder.records.size() == 3 and sim.stats.fired == 4, "disabled recorder never changes physical firing or scoring")
	sim.reset(s)
	check(sim.recorder.records.is_empty(), "round reset clears recorder")
	s.weapon.yaw_std = deg_to_rad(1.0)
	s.weapon.pitch_std = deg_to_rad(1.0)
	s.weapon.speed_std = 0.6
	var noisy = Simulation.new(s)
	var repeat = Simulation.new(s)
	aim = Assist.solve(noisy, false)
	for i in range(80):
		noisy._spawn(0.0, aim.yaw, aim.pitch)
		repeat._spawn(0.0, aim.yaw, aim.pitch)
		check(noisy.projectiles[i].velocity == repeat.projectiles[i].velocity, "same seed reproduces shot error")
	advance(noisy, 0.5)
	check(noisy.stats.hit > 0 and noisy.stats.hit < 80, "physical dispersion creates hits and misses with unchanged hit geometry")
	check(noisy.recorder.summary().rmse_m > 0.02, "recorder measures actual dispersed shot pattern")
	check(noisy.stats.fired == noisy.metrics().resolved + noisy.metrics().in_flight, "recorder preserves projectile accounting")
	print("NOISY_RESULTS " + JSON.stringify(noisy.recorder.summary()))
	var rates: Array[float] = []
	for predict in [false, true]:
		s = Settings.defaults()
		s.target.rotate = true
		s.target.max_health = 10000
		sim = Simulation.new(s)
		for i in range(720):
			var solution = Assist.solve(sim, predict)
			if not solution.is_empty():
				solution.control = true
				solution.fire = i >= 168
				solution.source = "truth_prediction" if predict else "current_point"
				sim.set_command(solution)
			sim.step(1.0 / 240.0)
		sim.stop()
		advance(sim, 3.5)
		rates.append(sim.metrics().hit_rate)
		check(sim.recorder.summary().hits == sim.stats.hit and sim.recorder.records.size() == sim.metrics().resolved,
			"recorder agrees with physical counts in tracking modes")
		print("TRACKING_COMPARE %s %s" % ["truth" if predict else "current", JSON.stringify(sim.recorder.summary())])
	check(rates[1] > rates[0], "future-truth advantage is measurable without changing collision geometry")
	print("PASS: %d training checks" % checks if failures.is_empty() else "FAILED training: " + str(failures))
	quit(0 if failures.is_empty() else 1)
