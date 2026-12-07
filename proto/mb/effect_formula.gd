extends RefCounted
## Small expression language shared by targeting, conditions, costs and operations.

const ARITY := {"add": 2, "sub": 2, "mul": 2, "div": 2, "min": 2, "max": 2,
	"clamp": 3, "round": 1, "eq": 2, "lt": 2, "lte": 2, "gt": 2, "gte": 2,
	"and": 2, "or": 2, "not": 1, "in": 2, "choose": 3}


static func valid(expr: Variant, levels: Dictionary) -> bool:
	if expr is Array:
		for child: Variant in expr:
			if not valid(child, levels):
				return false
		return true
	if not expr is Dictionary:
		return expr is float or expr is int or expr is String or expr is bool
	if expr.size() != 1:
		return false
	var key: String = expr.keys()[0]
	var arg: Variant = expr[key]
	if key == "get":
		if not arg is String:
			return false
		var path: PackedStringArray = arg.split(".")
		return path.size() >= 2 and path[0] in ["caster", "target", "event", "skill"]
	if key == "level_field":
		for fields: Dictionary in levels.values():
			if not fields.has(arg):
				return false
		return arg is String and not levels.is_empty()
	return ARITY.has(key) and arg is Array and arg.size() == ARITY[key] and valid(arg, levels)


static func read(expr: Variant, ctx: Dictionary) -> Variant:
	if expr is Array:
		var result := []
		for part: Variant in expr:
			result.append(read(part, ctx))
		return result
	if not expr is Dictionary:
		return expr
	var key: String = expr.keys()[0]
	var arg: Variant = expr[key]
	if key == "level_field":
		return ctx.fields[arg]
	if key == "get":
		var value: Variant = ctx
		for part in arg.split("."):
			if not value is Dictionary or not value.has(part):
				return null
			value = value[part]
		return value
	var a: Variant = read(arg[0], ctx)
	match key:
		"not": return not a
		"and": return a and read(arg[1], ctx)
		"or": return a or read(arg[1], ctx)
		"choose": return read(arg[1] if a else arg[2], ctx)
		"round": return roundf(a) if number(a) else null
	var b: Variant = read(arg[1], ctx)
	match key:
		"eq": return a == b
		"in": return a in b if b is Array or b is Dictionary else false
	if not number(a) or not number(b):
		return null
	match key:
		"add": return float(a) + float(b)
		"sub": return float(a) - float(b)
		"mul": return float(a) * float(b)
		"div": return null if float(b) == 0.0 else float(a) / float(b)
		"min": return minf(float(a), float(b))
		"max": return maxf(float(a), float(b))
		"clamp":
			var top: Variant = read(arg[2], ctx)
			return clampf(a, b, top) if number(top) and b <= top else null
		"lt": return a < b
		"lte": return a <= b
		"gt": return a > b
		"gte": return a >= b
	return null


static func number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(value)
