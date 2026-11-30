extends RefCounted
## Member-list field selection, following Kizzey's StatusRoll behavior.
## 0 = activity title, 1 = status/state, 2 = details. Text itself never rotates.
static func candidates(selected: Array, present: Array) -> Array[int]:
	var result: Array[int] = []
	for field in 3:
		if selected[field] and present[field]: result.append(field)
	return result

static func first(selected: Array, present: Array) -> int:
	var fields := candidates(selected, present)
	return fields[0] if not fields.is_empty() else 0

static func next(current: int, selected: Array, present: Array, steps := 1) -> int:
	var fields := candidates(selected, present)
	if fields.is_empty(): return 0
	var index := fields.find(current)
	return fields[posmod(index + steps, fields.size())]
