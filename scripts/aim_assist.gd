extends RefCounted


# A local ground-truth helper for exercising the simulator before an external aimer is connected.
static func solve(model: RefCounted, predict: bool = true) -> Dictionary:
	if not model.is_rune() and model.health <= 0:
		return {}
	var best: Dictionary = {}
	var closest = INF
	for index in (model.rune.targets if model.is_rune() else range(model.armor_count())):
		var candidate = _candidate(model, index, model.time, predict)
		if not candidate.is_empty() and candidate.distance < closest:
			closest = candidate.distance
			best = candidate
	if best.is_empty():
		return {}
	best.yaw_vel = 0.0
	best.pitch_vel = 0.0
	if predict:
		# Follow the same plate when differentiating; switching plates must not create a velocity spike.
		var delta = 1.0 / 240.0
		var following = _candidate(model, best.armor_id, model.time + delta, true)
		if not following.is_empty():
			var limit: float = model.settings.gimbal.max_speed
			best.yaw_vel = clampf(wrapf(following.yaw - best.yaw, -PI, PI) / delta, -limit, limit)
			best.pitch_vel = clampf((following.pitch - best.pitch) / delta, -limit, limit)
	return best


static func _candidate(model: RefCounted, index: int, at: float, predict: bool) -> Dictionary:
	var origin: Vector3 = model.settings.gimbal.origin
	var armor: Dictionary = model.rune_pose(index, at) if model.is_rune() else model.armor_pose(index, at)
	var flight = armor.center.distance_to(origin) / model.settings.weapon.speed
	var result: Dictionary = {}
	for _iteration in range(12):
		# Commands keep updating during the launch delay; predict flight from the current muzzle pose.
		armor = model.rune_pose(index, at + (flight if predict else 0.0)) if model.is_rune() else model.armor_pose(index, at + (flight if predict else 0.0))
		result = _ballistic(model.settings, armor.center - origin)
		if result.is_empty():
			return {}
		var change = absf(result.flight_time - flight)
		flight = result.flight_time
		if change < 1e-7:
			break
	if not model.has_line_of_sight(origin, armor.center):
		return {}
	if (origin - armor.center).normalized().dot(armor.normal) <= 0.2:
		return {}
	if result.pitch < model.settings.gimbal.pitch_min or result.pitch > model.settings.gimbal.pitch_max \
			or flight > model.settings.weapon.lifetime:
		return {}
	result.armor_id = index
	result.distance = armor.center.distance_squared_to(origin)
	return result


static func _ballistic(settings: Dictionary, delta: Vector3) -> Dictionary:
	var horizontal = Vector2(delta.x, delta.y).length()
	var speed: float = settings.weapon.speed
	var gravity: float = settings.weapon.gravity
	var barrel: float = settings.gimbal.barrel_length
	if delta.length() <= barrel or horizontal < 1e-8:
		return {}
	var flight = (delta.length() - barrel) / speed
	if gravity > 1e-9:
		# Solve |delta + g*t²/2| = barrel + speed*t for the first positive time.
		# Bracket the minimum first: fixed-angle iteration can oscillate near the muzzle.
		var lo = 0.0
		var hi = 2.0 * speed / gravity + sqrt(2.0 * absf(delta.z) / gravity) + 1.0
		for iteration in range(56):
			var t = (lo + hi) * 0.5
			var vertical = delta.z + 0.5 * gravity * t * t
			var derivative = gravity * t * vertical / sqrt(horizontal * horizontal + vertical * vertical) - speed
			if derivative < 0.0:
				lo = t
			else:
				hi = t
		var minimum = (lo + hi) * 0.5
		var vertical = delta.z + 0.5 * gravity * minimum * minimum
		if sqrt(horizontal * horizontal + vertical * vertical) - barrel - speed * minimum > 1e-9:
			return {}
		lo = 0.0
		hi = minimum
		for iteration in range(56):
			var t = (lo + hi) * 0.5
			vertical = delta.z + 0.5 * gravity * t * t
			if sqrt(horizontal * horizontal + vertical * vertical) > barrel + speed * t:
				lo = t
			else:
				hi = t
		flight = (lo + hi) * 0.5
	var elevation = atan2(delta.z + 0.5 * gravity * flight * flight, horizontal)
	return {"yaw": atan2(delta.y, delta.x), "pitch": -elevation, "flight_time": flight}
