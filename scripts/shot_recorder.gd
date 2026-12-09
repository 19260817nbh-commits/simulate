extends RefCounted

var records: Array[Dictionary] = []
var sources: Dictionary = {}
var hits = 0
var sample_count = 0
var sum_uv = Vector2.ZERO
var sum_radius_squared = 0.0
var minimum_uv = Vector2(INF, INF)
var maximum_uv = Vector2(-INF, -INF)
var ground_count = 0
var ground_minimum = Vector2(INF, INF)
var ground_maximum = Vector2(-INF, -INF)


func record(bullet: Dictionary, contact: Dictionary, robot: String, damage: int) -> Dictionary:
	var sample: Dictionary = bullet.get("plane_sample", {})
	# A real panel contact is preferable to a reference plane if a different panel intercepted it.
	if contact.has("uv"):
		sample = {"uv": [contact.uv.x, contact.uv.y], "armor_id": contact.get("armor_id", -1),
			"time": contact.time, "point": [contact.point.x, contact.point.y, contact.point.z]}
	var row = {"id": bullet.id, "robot": robot, "source": bullet.get("source", "external_or_script"),
		"born": bullet.born, "time": contact.time, "result": contact.kind, "damage": damage,
		"position": [contact.point.x, contact.point.y, contact.point.z],
		"origin": [bullet.origin.x, bullet.origin.y, bullet.origin.z],
		"velocity": [bullet.velocity.x, bullet.velocity.y, bullet.velocity.z],
		"sample": sample.duplicate(true), "half_size": bullet.get("half_size", []),
		"flight_time": contact.time - bullet.born, "gravity": bullet.get("gravity", 0.0),
		"reason": contact.get("reason", ""), "actual_speed": bullet.velocity.length()}
	records.append(row)
	if contact.kind == "ground":
		var ground_point = Vector2(contact.point.x, contact.point.y)
		ground_count += 1
		ground_minimum = ground_minimum.min(ground_point)
		ground_maximum = ground_maximum.max(ground_point)
	var hit: bool = contact.kind == "hit"
	hits += int(hit)
	if not sources.has(row.source):
		sources[row.source] = {"resolved": 0, "hits": 0}
	sources[row.source].resolved += 1
	sources[row.source].hits += int(hit)
	if not sample.is_empty():
		var uv = Vector2(sample.uv[0], sample.uv[1])
		sample_count += 1
		sum_uv += uv
		sum_radius_squared += uv.length_squared()
		minimum_uv = minimum_uv.min(uv)
		maximum_uv = maximum_uv.max(uv)
	return row


func summary() -> Dictionary:
	return {"resolved": records.size(), "hits": hits,
		"hit_rate": float(hits) / records.size() if not records.is_empty() else 0.0,
		"plane_samples": sample_count, "no_plane_sample": records.size() - sample_count,
		"mean_uv_m": [sum_uv.x / sample_count, sum_uv.y / sample_count] if sample_count else [],
		"rmse_m": sqrt(sum_radius_squared / sample_count) if sample_count else 0.0,
		"minimum_uv_m": [minimum_uv.x, minimum_uv.y] if sample_count else [],
		"maximum_uv_m": [maximum_uv.x, maximum_uv.y] if sample_count else [],
		"ground_count": ground_count,
		"ground_minimum_xy_m": [ground_minimum.x, ground_minimum.y] if ground_count else [],
		"ground_maximum_xy_m": [ground_maximum.x, ground_maximum.y] if ground_count else [],
		"sources": sources.duplicate(true)}


func save_csv(path: String) -> Error:
	var file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_csv_line(PackedStringArray(["shot_id", "robot", "source", "born_s", "end_s", "result",
		"damage", "end_x_m", "end_y_m", "end_z_m", "plane_armor_id", "plane_u_m", "plane_v_m", "speed_m_s", "reason"]))
	for row in records:
		var sample: Dictionary = row.sample
		file.store_csv_line(PackedStringArray([str(row.id), row.robot, row.source, str(row.born), str(row.time),
			row.result, str(row.damage), str(row.position[0]), str(row.position[1]), str(row.position[2]),
			str(sample.armor_id) if not sample.is_empty() else "", str(sample.uv[0]) if not sample.is_empty() else "",
			str(sample.uv[1]) if not sample.is_empty() else "", str(row.actual_speed), row.reason]))
	return file.get_error()
