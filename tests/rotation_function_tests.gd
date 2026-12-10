extends SceneTree

const RotationFunction = preload("res://scripts/rotation_function.gd")
const Settings = preload("res://scripts/settings.gd")
const Simulation = preload("res://scripts/simulation.gd")
var checks = 0
var failures: Array[String] = []

class SubstepProbe extends Simulation:
	var substeps = 0
	var largest_angle_step = 0.0

	func _substep(dt: float) -> void:
		substeps += 1
		largest_angle_step = maxf(largest_angle_step,
			absf(target_pose(time + dt).angle - target_pose(time).angle))
		super._substep(dt)


func _initialize() -> void:
	call_deferred("run")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		push_error(message)


func run() -> void:
	var function = RotationFunction.new()
	function.configure("4")
	check(is_equal_approx(function.max_speed(0, 0.1), 4.0), "slow function uses its own speed, not global limit")
	function.configure("-4")
	check(is_equal_approx(function.max_speed(0.1, 0), 4.0), "negative speeds and reversed intervals are bounded")
	function.configure("0")
	check(function.max_speed(-0.2, 0.1) == 0.0, "reconfigure clears previous bounds and clamps negative time")
	function.configure("50*sin(500*PI*t)")
	check(function.max_speed(0, 0.002) >= 50.0 - 1e-9, "interior peak is included even with zero endpoint speeds")
	function.configure("-50*sin(500*PI*t)")
	check(function.max_speed(0, 0.002) >= 50.0 - 1e-9, "interior negative peak is included")
	function.configure("clamp(-50 + 50*(t/0.001)*(t/0.001-1), -50, 50)")
	check(is_equal_approx(function.max_speed(0, 0.0019), 62.5), "bound includes interpolation overshoot beyond clamped samples")
	for source in ["4 + 2*sin(2*PI*t/3)", "50*sin(500*PI*t)", "50*cos(750*PI*t)", "1000", "-1000"]:
		function.configure(source)
		var other = RotationFunction.new()
		other.configure(source)
		var bounded = true
		for cell in range(25):
			var from = cell * RotationFunction.STEP
			var to = from + RotationFunction.STEP
			var limit = function.max_speed(from, to)
			for i in range(20):
				var at = from + (i + 0.5) * RotationFunction.STEP / 20.0
				var velocity = (function.angle(at + 1e-8) - function.angle(at - 1e-8)) / 2e-8
				bounded = bounded and absf(velocity) <= limit + 1e-5
		check(bounded, "bound covers trajectory derivative: " + source)
		check(absf(function.angle(0.031) - other.angle(0.031)) < 1e-12,
			"bound queries leave trajectory unchanged: " + source)

	var s = Settings.defaults()
	s.target.rotate = true
	s.target.rotation_mode = "custom"
	s.target.rotation_function = "4"
	s.recording.enabled = false
	var probe = SubstepProbe.new(s)
	probe.step(1.0 / 240)
	check(probe.substeps == 5, "4 rad/s custom function needs five substeps per physics tick, not 63")
	s.target.rotation_function = "50*sin(500*PI*t)"
	probe = SubstepProbe.new(s)
	for i in range(48):
		probe.step(1.0 / 240)
	check(probe.largest_angle_step <= 0.005 + 1e-9, "fast reversals retain the collision angular resolution")

	# Compare physical contacts against a much finer time step, including fast rotation.
	for source in ["4", "4 + 2*sin(2*PI*t/3)", "50*sin(500*PI*t)"]:
		s.target.rotation_function = source
		s.target.center = Vector3(6, 0, 0.65)
		s.target.armor_tilt = 0.0
		s.target.max_health = 1000000
		s.weapon.gravity = 0.0
		var adaptive = Simulation.new(s)
		var reference = Simulation.new(s)
		for sim in [adaptive, reference]:
			sim.set_command({"control": true, "fire": true, "yaw": 0.0, "pitch": 0.0})
		for i in range(144):
			adaptive.step(1.0 / 240)
			for j in range(64):
				reference.step(1.0 / (240 * 64))
		check(adaptive.stats == reference.stats, "shot outcomes match fine collision stepping: " + source)
		check(adaptive.stats.fired > 0, "collision comparison includes live shots: " + source)
	print("ROTATION_FUNCTION_RESULT " + JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)
