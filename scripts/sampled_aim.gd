extends RefCounted

const Assist = preload("res://scripts/aim_assist.gd")
var next_sample = 0.0
var queue: Array[Dictionary] = []
var observation: Dictionary = {}
var previous: Dictionary = {}
var random = RandomNumberGenerator.new()
var signature: Array = []


func update(model: RefCounted) -> void:
	var config: Dictionary = model.settings.control
	var current_signature = [model.session_id, config.sample_hz, config.observation_delay, config.position_noise,
		model.settings.appearance.robot, model.settings.target, model.settings.rune, model.settings.outpost]
	if signature != current_signature or (not observation.is_empty() and observation.time > model.time):
		signature = current_signature
		queue.clear()
		observation.clear()
		previous.clear()
		next_sample = model.time
		random.seed = 20261209
	while next_sample <= model.time + 1e-9:
		var targets: Dictionary = {}
		var indices = model.rune.targets if model.is_rune() else range(model.armor_count())
		for index in indices:
			var pose: Dictionary = model.rune_pose(index, next_sample) if model.is_rune() else model.armor_pose(index, next_sample)
			if not model.is_rune() and not model.armor_light_on(index):
				continue
			var origin: Vector3 = model.camera_pose().origin
			if (origin - pose.center).dot(pose.normal) <= 0.2 or not model.has_line_of_sight(origin, pose.center):
				continue
			var center: Vector3 = pose.center + Vector3(random.randfn(0, config.position_noise),
				random.randfn(0, config.position_noise), random.randfn(0, config.position_noise))
			targets[index] = {"center": center, "normal": pose.normal, "velocity": Vector3.ZERO}
		queue.append({"time": next_sample, "targets": targets})
		next_sample += 1.0 / config.sample_hz
	while not queue.is_empty() and queue.front().time + config.observation_delay <= model.time + 1e-9:
		previous = observation
		observation = queue.pop_front()
		if previous.is_empty():
			continue
		var elapsed: float = observation.time - previous.time
		for index in observation.targets:
			if not previous.targets.has(index) or elapsed <= 0.0:
				continue
			var raw: Vector3 = (observation.targets[index].center - previous.targets[index].center) / elapsed
			observation.targets[index].velocity = previous.targets[index].velocity.lerp(raw, 0.35)


func solve(model: RefCounted) -> Dictionary:
	update(model)
	if observation.is_empty() or model.time - observation.time > model.settings.control.observation_delay + 2.0 / model.settings.control.sample_hz:
		return {}
	var best: Dictionary = {}
	var distance = INF
	var age: float = model.time - observation.time
	for index in observation.targets:
		var observed: Dictionary = observation.targets[index]
		var flight = 0.0
		var result: Dictionary = {}
		for iteration in range(8):
			# Only past sampled positions/estimated velocity enter the prediction.
			var point: Vector3 = observed.center + observed.velocity * (age + model.settings.weapon.delay + flight)
			result = Assist._ballistic(model.settings, point - model.settings.gimbal.origin)
			if result.is_empty():
				break
			if absf(result.flight_time - flight) < 1e-5:
				break
			flight = result.flight_time
		if result.is_empty() or result.pitch < model.settings.gimbal.pitch_min or result.pitch > model.settings.gimbal.pitch_max:
			continue
		var d: float = observed.center.distance_squared_to(model.settings.gimbal.origin)
		if d < distance:
			distance = d
			best = result
			best.armor_id = index
			best.observation_age = age
	return best
