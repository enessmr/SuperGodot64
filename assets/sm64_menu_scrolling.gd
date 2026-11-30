extends RefCounted
## ingame_menu.c: handle_menu_scrolling, on the 30 Hz menu clock.
var previous := 0
var timer := 0

func step(axis: float) -> int:
	var held := 2 if axis > 0.75 else (1 if axis < -0.75 else 0)
	var pressed := (held ^ previous) & held
	var direction := 1 if pressed == 2 else (-1 if pressed == 1 else 0)
	if timer == 10:
		timer = 8
		previous = 0
	else:
		timer += 1
		previous = held
	if held == 0:
		timer = 0
	return direction
