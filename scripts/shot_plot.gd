extends Control

var recorder: RefCounted


func _draw() -> void:
	var panel = Rect2(Vector2(12, 24), size - Vector2(24, 52))
	draw_style_box(_background(), panel)
	var font = get_theme_default_font()
	if recorder == null:
		return
	var visible_samples: Array[Dictionary] = []
	var span = 0.1
	for index in range(maxi(0, recorder.records.size() - 500), recorder.records.size()):
		var row: Dictionary = recorder.records[index]
		if row.sample.is_empty():
			continue
		visible_samples.append(row)
		span = maxf(span, maxf(absf(row.sample.uv[0]), absf(row.sample.uv[1])) * 1.1)
	var origin = panel.get_center()
	var scale_value = minf(panel.size.x, panel.size.y) / (2.0 * span)
	draw_line(Vector2(panel.position.x, origin.y), Vector2(panel.end.x, origin.y), Color("345060"))
	draw_line(Vector2(origin.x, panel.position.y), Vector2(origin.x, panel.end.y), Color("345060"))
	for row in visible_samples:
		var uv = Vector2(row.sample.uv[0], -row.sample.uv[1])
		draw_circle(origin + uv * scale_value, 3.0, Color("50d6a4") if row.result == "hit" else Color("ff866b"))
	if not visible_samples.is_empty():
		var half: Array = visible_samples.back().half_size
		if half.size() == 2:
			var extent = Vector2(half[0], half[1]) * scale_value
			draw_rect(Rect2(origin - extent, extent * 2.0), Color("7ea5b5"), false)
	draw_string(font, Vector2(12, 16), "穿靶平面散布 · 最近 500 发", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("d5e2e9"))
	draw_string(font, Vector2(12, size.y - 8), "±%.0f mm   绿：命中   橙：未命中" % (span * 1000), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color("91acbb"))
	if visible_samples.is_empty():
		draw_string(font, origin + Vector2(-65, -6), "暂无平面穿越记录", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("91acbb"))


func _background() -> StyleBoxFlat:
	var style = StyleBoxFlat.new()
	style.bg_color = Color("0b1821")
	return style
