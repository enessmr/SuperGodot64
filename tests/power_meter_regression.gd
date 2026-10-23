extends Node
const HUD := preload("res://assets/power_meter/hud_healthbar.tscn")
var checks := 0
var failures := 0

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	for fps in [30, 60, 120]:
		var mario := LibSM64Mario.new()
		mario._health = LibSM64Mario.FULL_HEALTH
		mario._action = LibSM64.ACT_IDLE
		var hud = HUD.instantiate()
		hud.set_script(preload("res://tests/health_sound_hud_stub.gd"))
		hud.power_meter = hud.get_node("Control")
		hud._mario = mario
		# Simulate legacy editor offsets before the HUD initializes.
		hud.get_node("Control/TextureRect").position = Vector2(517, -284.5)
		hud.get_node("Control/TextureRect2").position = Vector2(557, -284.5)
		hud.get_node("Control/Control").position = Vector2(540, -171)
		add_child(hud)
		hud.set_process(false)
		hud._update_power_meter_animation(1.0)
		check(hud._state == hud.HIDDEN and not hud.power_meter.visible, "full health begins with hidden power meter")
		mario._health = 0x700
		for frame in fps:
			hud._update_power_meter_animation(1.0 / fps)
		check(hud._state == hud.EMPHASIZED and hud._visible_ticks == 30 and hud._power_meter_y == 166, "damage remains emphasized for 45 native ticks at %d FPS" % fps)
		for frame in fps:
			hud._update_power_meter_animation(1.0 / fps)
		check(hud._state == hud.VISIBLE and hud._power_meter_y == 200, "decomp movement arrives at normal position at %d FPS" % fps)
		var left: Rect2 = hud.get_node("Control/TextureRect").get_global_rect()
		var right: Rect2 = hud.get_node("Control/TextureRect2").get_global_rect()
		var fill: Rect2 = hud.get_node("%bar_full").get_global_rect()
		check(hud.power_meter.get_viewport_rect().encloses(left.merge(right)), "visible power meter stays fully inside the viewport despite old scene offsets")
		check(hud.get_node("Control/TextureRect2").position == Vector2(-1, -32), "right frame half shifts left one texture pixel")
		check(hud.get_node("Control/Control").position == Vector2(-1, 0), "all health segments shift left one texture pixel")
		check(is_equal_approx(fill.size.y * 2, left.size.y), "frame and health segment retain their native size ratio")
		hud._update_health_bar()
		check(hud.recovery_sounds == 0, "initial binding and damage do not play recovery sound")
		mario._health = 0x780
		check(hud.recovery_sounds == 0, "partial wedge healing stays silent")
		mario._health = LibSM64Mario.FULL_HEALTH
		check(hud.recovery_sounds == 1, "gaining a displayed wedge plays recovery sound once")
		hud._update_health_bar()
		check(hud.recovery_sounds == 1, "redrawing unchanged health does not repeat recovery sound")
		for frame in int(fps * 1.5):
			hud._update_power_meter_animation(1.0 / fps)
		check(hud._state == hud.VISIBLE, "full health keeps meter visible through its hide delay")
		for frame in int(fps * 0.5):
			hud._update_power_meter_animation(1.0 / fps)
		check(hud._state == hud.HIDDEN and not hud.power_meter.visible, "full-health meter hides on elapsed time at %d FPS" % fps)
		mario._action = LibSM64.ACT_WATER_IDLE
		for frame in fps * 3:
			hud._update_power_meter_animation(1.0 / fps)
		check(hud._state == hud.VISIBLE and hud.power_meter.visible, "swimming holds meter visible even at full health")
		mario._action = LibSM64.ACT_IDLE
		for frame in fps * 2:
			hud._update_power_meter_animation(1.0 / fps)
		check(hud._state == hud.HIDDEN, "leaving water restores normal hide delay")
		hud.free()
		mario.free()
	var hud = HUD.instantiate()
	var mario := LibSM64Mario.new()
	hud._mario = mario
	add_child(hud)
	hud.set_process(false)
	check(hud.visible and hud.get_node("HUD_general").visible, "lives, coins and stars stay visible independently of the health meter")
	check(hud.get_node("HUD_general/Lives/Mario").visible and hud.get_node("HUD_general/Coins/Coin").visible and hud.get_node("HUD_general/Stars/Star").visible, "all three status counters render at zero progress")
	mario._health = 0x700
	hud._update_power_meter_animation(46.0 / 30.0)
	check(hud._state == hud.DEEMPHASIZING and hud._power_meter_y == 166, "emphasis ends at the decomp's exact tick")
	var expected := [171, 176, 181, 184, 187, 190, 193, 195, 197, 198, 199, 200, 200]
	for y in expected:
		hud._update_power_meter_animation(1.0 / 30.0)
		check(hud._power_meter_y == y, "movement follows decomp's 5/3/2/1 step curve")
	hud.free()
	mario.free()
	print("POWER METER REGRESSION: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
