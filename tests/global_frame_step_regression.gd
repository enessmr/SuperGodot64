extends Node
var ticks := 0
var failures := 0
func _physics_process(_delta: float) -> void:
	ticks += 1
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	await get_tree().physics_frame
	check(DebugFrameStepper.set_active(true), "debug step mode activates")
	var before := ticks
	for i in 4: await get_tree().physics_frame
	check(ticks == before, "gameplay remains frozen between requested steps")
	# The engine samples time scale once per render iteration. Let the
	# iteration that entered debug mode finish before testing a new timer.
	await get_tree().process_frame
	await get_tree().process_frame
	var timer_fired := [false]
	get_tree().create_timer(0.1).timeout.connect(func(): timer_fired[0] = true)
	for i in 12: await get_tree().physics_frame
	check(not timer_fired[0], "default SceneTree timers remain frozen while stepping is stopped")
	check(DebugFrameStepper.step_forward(), "global forward step is accepted")
	check(not DebugFrameStepper.step_forward(), "duplicate step requests cannot run extra ticks")
	await DebugFrameStepper.frame_advanced
	check(ticks == before + 1 and get_tree().paused, "all gameplay runs exactly one physics frame and stops")
	before = ticks
	for i in 4: await get_tree().physics_frame
	check(ticks == before, "simulation remains stopped after a step")
	check(DebugFrameStepper.set_active(false), "toggle exits stepping")
	check(not get_tree().paused and is_equal_approx(Engine.time_scale, 1.0), "normal time and pause state are restored")
	for i in 4: await get_tree().physics_frame
	check(ticks > before, "gameplay resumes normally")
	print("Global frame stepping: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
