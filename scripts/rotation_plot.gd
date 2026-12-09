extends Control

var points = PackedVector2Array()
var limit = 1.0


func preview(source: String) -> String:
	points.clear()
	limit = 1.0
	var function = preload("res://scripts/rotation_function.gd").new()
	var problem = function.configure(source)
	if problem.is_empty():
		for index in range(181):
			var t = index / 30.0
			var speed: float = function.speed(t)
			points.append(Vector2(t, speed))
			limit = maxf(limit, absf(speed))
		problem = function.error
	queue_redraw()
	return problem


func _draw() -> void:
	var area = Rect2(42, 24, size.x - 60, size.y - 55)
	draw_rect(area, Color("0a1a27"))
	var middle = area.get_center().y
	draw_line(Vector2(area.position.x, middle), Vector2(area.end.x, middle), Color("567181"))
	if points.size() > 1:
		var line = PackedVector2Array()
		for point in points:
			line.append(Vector2(area.position.x + point.x / 6.0 * area.size.x, middle - point.y / limit * area.size.y * 0.44))
		draw_polyline(line, Color("5be2d4"), 2, true)
	var font = get_theme_default_font()
	draw_string(font, Vector2(6, 18), "ω(t)  rad/s", HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
	draw_string(font, Vector2(4, area.position.y + 15), "%.2f" % limit, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
	draw_string(font, Vector2(4, area.end.y), "%.2f" % -limit, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
	draw_string(font, Vector2(area.position.x, size.y - 8), "0 s                 局部时间 t（应用时重新开始）                 6 s", HORIZONTAL_ALIGNMENT_LEFT, -1, 13)
