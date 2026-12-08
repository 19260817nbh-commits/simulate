extends RefCounted

const CAD = preload("res://scripts/cad_armor.gd")

const DEFAULT_EXTENT = 0.550
const MAX_EXTENT = 0.600
const DEFAULT_LOWER_EDGE = 0.200

const ROBOTS = {
	"infantry_3_2026": {"type": "armor", "year": 2026, "label": "步兵 3（2026）", "number": "3", "width": 0.135, "height": 0.125,
		"module_width": 0.140, "module_height": 0.125, "max_health": 350,
		"sticker": "res://assets/stickers/infantry_3.png", "sticker_region": Rect2(110, 30, 330, 440)},
	"infantry_4_2026": {"type": "armor", "year": 2026, "label": "步兵 4（2026）", "number": "4", "width": 0.135, "height": 0.125,
		"module_width": 0.140, "module_height": 0.125, "max_health": 350,
		"sticker": "res://assets/stickers/infantry_4.png", "sticker_region": Rect2(110, 30, 335, 445)},
	"infantry_5_2026": {"type": "armor", "year": 2026, "label": "步兵 5（2026）", "number": "5", "width": 0.135, "height": 0.125,
		"module_width": 0.140, "module_height": 0.125, "max_health": 350,
		"sticker": "res://assets/stickers/infantry_5.png", "sticker_region": Rect2(110, 30, 330, 445)},
	"hero_2026": {"type": "armor", "year": 2026, "label": "一号小装甲（2026）", "number": "1", "width": 0.135, "height": 0.125,
		"module_width": 0.140, "module_height": 0.125, "max_health": 350,
		"sticker": "res://assets/stickers/hero.png", "sticker_region": Rect2(220, 45, 360, 370)},
	"sentry_2026": {"type": "armor", "year": 2026, "label": "哨兵 7（2026）", "number": "7", "width": 0.135, "height": 0.125,
		"module_width": 0.140, "module_height": 0.125, "max_health": 400,
		"sticker": "res://assets/stickers/sentry.png", "sticker_region": Rect2(110, 85, 400, 375)},
	"outpost_2026": {"type": "outpost", "year": 2026, "label": "前哨站（2026）", "number": "outpost", "max_health": 1500},
	"small_rune_2025": {"type": "rune", "year": 2025, "size": "small", "label": "小能量机关（2025）", "number": "", "max_health": 0},
	"big_rune_2025": {"type": "rune", "year": 2025, "size": "big", "label": "大能量机关（2025）", "number": "", "max_health": 0},
	"small_rune_2027": {"type": "rune", "year": 2027, "size": "small", "label": "小能量机关（2027）", "number": "", "max_health": 0},
	"big_rune_2027": {"type": "rune", "year": 2027, "size": "big", "label": "大能量机关（2027）", "number": "", "max_health": 0},
}


static func apply_robot(settings: Dictionary, robot: String) -> void:
	if ROBOTS[robot].type != "armor":
		settings.appearance.robot = robot
		return
	var lower = lower_edge(settings.target)
	settings.appearance.robot = robot
	settings.target.armor_width = ROBOTS[robot].width
	settings.target.armor_height = ROBOTS[robot].height
	settings.target.module_width = ROBOTS[robot].module_width
	settings.target.module_height = ROBOTS[robot].module_height
	settings.target.max_health = ROBOTS[robot].max_health
	settings.target.lightbar_spacing = ROBOTS[robot].width
	settings.target.center.z = lower + vertical_half_height(settings.target)
	settings.target.radius = radius_for_extent(DEFAULT_EXTENT, settings.target)


static func vertical_half_height(target: Dictionary) -> float:
	return target.module_height * absf(cos(target.armor_tilt)) * 0.5


static func lower_edge(target: Dictionary) -> float:
	return target.center.z - vertical_half_height(target)


static func module_boxes(target: Dictionary) -> Array[Dictionary]:
	return CAD.bounds_boxes(target)


static func _outline(target: Dictionary) -> Array[Vector3]:
	var vertices: Array[Vector3] = []
	var sine = sin(target.armor_tilt)
	var cosine = cos(target.armor_tilt)
	for part in module_boxes(target):
		for x in [-1, 1]:
			for y in [-1, 1]:
				for z in [-1, 1]:
					var point: Vector3 = part.position + part.size * Vector3(x, y, z) * 0.5
					vertices.append(Vector3(-point.y * sine + point.z * cosine,
						point.x, point.y * cosine + point.z * sine))
	return vertices


static func extent(target: Dictionary) -> float:
	var outer = 0.0
	for point in _outline(target):
		var radial: float = target.radius + point.x
		outer = maxf(outer, sqrt(radial * radial + point.y * point.y))
	return outer * 2.0


static func radius_for_extent(diameter: float, target: Dictionary) -> float:
	var radius = INF
	for point in _outline(target):
		var squared = diameter * diameter * 0.25 - point.y * point.y
		if squared < 0.0:
			return -1.0
		radius = minf(radius, sqrt(squared) - point.x)
	return radius


static func minimum_radius(target: Dictionary) -> float:
	var inward = 0.0
	var tangent = 0.0
	var facing = 0.0
	var sine = sin(target.armor_tilt)
	var cosine = cos(target.armor_tilt)
	for point in _outline(target):
		inward = minf(inward, point.x)
		tangent = maxf(tangent, absf(point.y))
		facing = maxf(facing, absf(point.y) * cosine + point.z * sine)
	# Keep adjacent modules disjoint and behind each other's front planes, including the height offset.
	var visible = (facing + absf(target.height_difference * sine) + 0.001) / cosine
	return maxf(tangent - inward + 0.001, visible)


static func team_color(team: String) -> Color:
	return Color("ff1000") if team == "red" else Color("0028ff")


static func is_rune(robot: String) -> bool:
	return ROBOTS.has(robot) and ROBOTS[robot].type == "rune"


static func resolve_name(robot: String) -> String:
	# Unversioned saved configurations predate seasonal presets.
	const LEGACY = {"infantry_3": "infantry_3_2026", "infantry_4": "infantry_4_2026",
		"infantry_5": "infantry_5_2026", "hero": "hero_2026", "sentry": "sentry_2026",
		"small_rune": "small_rune_2027", "big_rune": "big_rune_2027"}
	return LEGACY.get(robot, robot)


static func is_outpost(robot: String) -> bool:
	return ROBOTS.has(robot) and ROBOTS[robot].type == "outpost"
