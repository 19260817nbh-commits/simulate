extends RefCounted

# Pure scalar math only. No objects, member calls or random/time-dependent built-ins.
const ALLOWED = ["t", "PI", "TAU", "sin", "cos", "tan", "abs", "sqrt", "pow", "min", "max", "clamp", "floor", "ceil"]
const STEP = 0.002
const SPEED_LIMIT = 50.0
var expression = Expression.new()
var error = ""
var samples = PackedFloat64Array()
var areas = PackedFloat64Array([0.0])
var speed_bounds = PackedFloat64Array()
var normalized = ""


static func normalize(source: String) -> String:
	var value = source.strip_edges().replace("π", "PI").replace("×", "*").replace("÷", "/").replace("−", "-").replace("，", ",")
	var assignment = RegEx.new()
	assignment.compile("^(?:ω|omega|w)\\s*\\(\\s*t\\s*\\)\\s*=\\s*")
	value = assignment.sub(value, "")
	var tokens = RegEx.new()
	tokens.compile("(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?|[A-Za-z_][A-Za-z_0-9]*|.")
	var result = ""
	for token in tokens.search_all(value):
		var text = token.get_string()
		if text == "pi":
			text = "PI"
		elif text == "tau":
			text = "TAU"
		elif text[0] in "0123456789.":
			# Expression uses integer division for 1/2; all user numbers are real scalars.
			if text.is_valid_float():
				var exponent = text.to_lower().split("e")
				if not exponent[0].contains("."):
					exponent[0] += ".0"
				text = "e".join(exponent)
		result += text
	return result.replace("^", "**")


func configure(source: String) -> String:
	error = ""
	samples.clear()
	areas = PackedFloat64Array([0.0])
	speed_bounds.clear()
	if source.is_empty() or source.length() > 256:
		return "转动函数长度须为 1–256 字符"
	normalized = normalize(source)
	var identifiers = RegEx.new()
	identifiers.compile("[A-Za-z_][A-Za-z_0-9]*")
	# Scientific notation has already been validated as numeric by the tokenizer.
	var numbers = RegEx.new()
	numbers.compile("(?:[0-9]+(?:\\.[0-9]*)?|\\.[0-9]+)(?:[eE][+-]?[0-9]+)?")
	for token in identifiers.search_all(numbers.sub(normalized, " ", true)):
		if token.get_string() not in ALLOWED:
			return "转动函数不支持：" + token.get_string()
	var characters = RegEx.new()
	characters.compile("[^A-Za-z_0-9+*/%()., \\t\\r\\n-]")
	if characters.search(normalized) != null:
		return "转动函数只支持 t、数学函数与算术运算"
	if expression.parse(normalized, PackedStringArray(["t"])) != OK:
		return "转动函数语法错误：" + expression.get_error_text()
	for t in [0.0, 0.25, 0.5, 1.0, 2.0, 5.0, 10.0]:
		speed(t)
		if not error.is_empty():
			return error
	return ""


func speed(t: float) -> float:
	var result = expression.execute([t], null, false, true)
	if expression.has_execute_failed() or not (result is int or result is float) or not is_finite(float(result)):
		error = "转动函数在 t=%.3f s 无有效值，该处按 0 rad/s 处理" % t
		return 0.0
	return clampf(float(result), -SPEED_LIMIT, SPEED_LIMIT)


func angle(t: float) -> float:
	t = maxf(t, 0.0)
	var index = int(floor(t / STEP))
	_ensure_cells(index)
	var a = samples[index * 2]
	var b = samples[index * 2 + 1]
	var c = samples[index * 2 + 2]
	var fraction = (t - index * STEP) / STEP
	# Integral of the quadratic through start/mid/end (composite Simpson rule).
	return areas[index] + STEP * (a * fraction + (-3.0 * a + 4.0 * b - c) * fraction * fraction / 2.0
		+ (2.0 * a - 4.0 * b + 2.0 * c) * fraction * fraction * fraction / 3.0)


# Bound the derivative of the same interpolated trajectory used by angle().
# Checking only speed() at the step endpoints can miss peaks and reversals.
func max_speed(from: float, to: float) -> float:
	var first = int(floor(maxf(minf(from, to), 0.0) / STEP))
	var last = int(floor(maxf(maxf(from, to), 0.0) / STEP))
	_ensure_cells(last)
	var bound = 0.0
	for cell in range(first, last + 1):
		bound = maxf(bound, speed_bounds[cell])
	return bound


func _ensure_cells(index: int) -> void:
	if samples.is_empty():
		samples.append(speed(0.0))
	# Fixed sampling makes future queries and collision substeps share the same trajectory.
	while areas.size() <= index + 1:
		var cell = areas.size() - 1
		var start = samples[cell * 2]
		var middle = speed((cell + 0.5) * STEP)
		var end = speed((cell + 1.0) * STEP)
		samples.append(middle)
		samples.append(end)
		areas.append(areas[cell] + STEP * (start + 4.0 * middle + end) / 6.0)
		# q(u) = start + linear*u + quadratic*u², u in [0, 1].
		# Its absolute maximum is at an endpoint or its interior vertex.
		var linear = -3.0 * start + 4.0 * middle - end
		var quadratic = 2.0 * start - 4.0 * middle + 2.0 * end
		var bound = maxf(absf(start), absf(end))
		if quadratic != 0.0:
			var vertex = -linear / (2.0 * quadratic)
			if vertex > 0.0 and vertex < 1.0:
				bound = maxf(bound, absf(start + vertex * (linear + quadratic * vertex)))
		speed_bounds.append(bound)
