extends Node

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var mario := LibSM64Mario.new()
	add_child(mario)
	mario.play_mode = LibSM64Mario.PlayMode.PAUSED
	CustomGlobals.transition.bind_mario(mario)
	CustomGlobals.transition.start("color", 4, Color.BLACK)
	for i in 12:
		await get_tree().physics_frame
	var passed: bool = not CustomGlobals.transition.active
	if not passed:
		push_error("A fade bound to paused Mario must complete on the transition clock")
	mario.play_mode = LibSM64Mario.PlayMode.NORMAL
	CustomGlobals.transition.start("color", 4, Color.WHITE, true)
	for i in 12:
		await get_tree().physics_frame
	var inactive_native_passed: bool = not CustomGlobals.transition.active and not CustomGlobals.transition.rect.visible
	if not inactive_native_passed:
		push_error("A reveal must finish when Mario has no native simulation instance")
	passed = passed and inactive_native_passed
	print("Paused warp transition regression: ", "PASS" if passed else "FAIL")
	get_tree().quit(0 if passed else 1)
