extends SceneTree

const Settings = preload("res://scripts/settings.gd")
const Simulation = preload("res://scripts/simulation.gd")
const Assist = preload("res://scripts/aim_assist.gd")
const Sampled = preload("res://scripts/sampled_aim.gd")
const Function = preload("res://scripts/rotation_function.gd")
var failures: Array[String] = []
var checks = 0


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		push_error(message)


func run() -> void:
	var maximum_residual = 0.0
	for speed in [5.0, 10.0, 23.0, 50.0]:
		for distance in [0.3, 0.5, 1.0, 4.5, 10.0, 20.0]:
			for height in [-0.6, 0.0, 0.6, 2.0]:
				var s = Settings.defaults()
				s.weapon.speed = speed
				var target = Vector3(distance, 0.0, height)
				var aim = Assist._ballistic(s, target)
				if aim.is_empty():
					continue
				# Independent forward equation, no collision or helper trajectory function.
				var ray = Vector3(cos(aim.pitch), 0.0, -sin(aim.pitch))
				var t: float = aim.flight_time
				var actual = ray * (s.gimbal.barrel_length + speed * t) + Vector3(0, 0, -0.5 * s.weapon.gravity * t * t)
				var residual = actual.distance_to(target)
				maximum_residual = maxf(maximum_residual, residual)
				check(residual < 0.00001, "independent ballistic residual: %s" % [target])
	print("MAX_BALLISTIC_RESIDUAL_M ", maximum_residual)
	for specification in [{"formula": "1/2", "value": 0.5}, {"formula": "2e-3", "value": 0.002},
		{"formula": "sin(2*pi*t)", "value": 1.0}, {"formula": "t^2", "value": 0.0625},
		{"formula": "ω(t)=3+sin(π*t)", "value": 3.0 + sin(PI / 4.0)}]:
		var f = Function.new()
		check(f.configure(specification.formula).is_empty(), "accept natural expression: " + specification.formula)
		check(absf(f.speed(0.25) - specification.value) < 1e-9, "correct real arithmetic: " + specification.formula)
	var s = Settings.defaults()
	s.target.armor_tilt = 0.0
	s.target.center = Vector3(4.5, 0.0, 0.4)
	s.target.height_difference = 0.0
	s.weapon.gravity = 0.0
	s.target.phase = PI
	for y in [0.0, 0.067, 0.069]:
		var sim = Simulation.new(s)
		var hit_plane_x: float = s.target.center.x - s.target.radius
		var muzzle_to_target = Vector3(hit_plane_x, y, 0.4 - s.gimbal.origin.z)
		var aim = Assist._ballistic(s, muzzle_to_target)
		sim._spawn(0, aim.yaw, aim.pitch)
		sim.step(0.3)
		check(sim.stats.hit == (1 if y <= 0.0675 else 0), "independent panel edge: %.3f m" % y)
		if sim.stats.hit == 1:
			var record: Dictionary = sim.recorder.records[0]
			check(absf(record.sample.uv[0]) <= s.target.armor_width / 2.0 + 1e-6, "every scored hit is inside panel width")
			var p = Vector3(record.origin[0], record.origin[1], record.origin[2])
			var v = Vector3(record.velocity[0], record.velocity[1], record.velocity[2])
			var terminal = p + v * record.flight_time + Vector3(0, 0, -0.5 * record.gravity * record.flight_time * record.flight_time)
			check(terminal.distance_to(Vector3(record.position[0], record.position[1], record.position[2])) < 1e-5,
				"scored hit matches recorded launch trajectory")
	var frozen = Simulation.new(s)
	frozen._spawn(0, 0, 0)
	var before: Vector3 = frozen.bullet_position(frozen.projectiles[0], 0.1)
	var changed = s.duplicate(true)
	changed.weapon.gravity = 20.0
	frozen.apply_settings(changed)
	check(before == frozen.bullet_position(frozen.projectiles[0], 0.1), "live gravity edit cannot move an in-flight shot")
	var rates = {}
	for mode in ["current", "estimated", "truth"]:
		s = Settings.defaults()
		s.target.center.x = 4.5
		s.target.max_health = 10000
		s.target.rotate = true
		s.target.omega = 3.0
		s.target.omega_amplitude = 2.0
		s.target.omega_period = 2.0
		s.target.rotation_mode = "sine"
		var sim = Simulation.new(s)
		var sampler = Sampled.new()
		for i in range(1440):
			sampler.update(sim)
			var aim = sampler.solve(sim) if mode == "estimated" else Assist.solve(sim, mode == "truth")
			if not aim.is_empty():
				aim.control = true
				aim.fire = i > 240
				aim.source = mode
				sim.set_command(aim)
			sim.step(1.0 / 240.0)
		sim.stop()
		sim.step(0.5)
		rates[mode] = sim.metrics().hit_rate
		print("SCREENSHOT_SCENARIO ", mode, " ", JSON.stringify(sim.metrics()))
		if mode == "estimated":
			check(sampler.observation.time <= sim.time - s.control.observation_delay + 1e-7, "estimator cannot see undelayed observations")
	check(rates.estimated < rates.truth, "sampled estimator does not inherit oracle accuracy")
	# Build the same sampled history, then mutate only the future trajectory function.
	s = Settings.defaults()
	s.target.rotate = true
	s.target.rotation_mode = "custom"
	var sim = Simulation.new(s)
	var sampler = Sampled.new()
	for i in range(100):
		sampler.update(sim)
		sim.step(1.0 / 240.0)
	var prediction: Dictionary = sampler.solve(sim)
	sim.rotation_function.configure("-50")
	var same: Dictionary = sampler.solve(sim)
	check(prediction == same, "estimator is independent of unobserved future function")
	print("PASS: %d ballistics audit checks" % checks if failures.is_empty() else "FAILED audit: " + str(failures))
	quit(0 if failures.is_empty() else 1)
