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
	var general := hud.get_node("HUD_general") as Control
	check(general.find_children("*", "AnimatedSprite2D", true, false).is_empty(), "status HUD uses Control glyphs without AnimatedSprite2D")
	var life_icon := hud.get_node("HUD_general/Lives/Mario") as TextureRect
	var camera_status := general.get_node("CameraStatus") as Control
	var original_sprite_width: float = life_icon.get_global_rect().size.x
	var original_camera_width: float = (camera_status.get_node("Camera") as TextureRect).get_global_rect().size.x
	hud.hud_scale = 2.0
	hud._configure_hud_scale()
	check(is_equal_approx(life_icon.get_global_rect().size.x, original_sprite_width * 2.0), "Control HUD glyphs inherit the HUD scale")
	check(is_equal_approx((camera_status.get_node("Camera") as TextureRect).get_global_rect().size.x, original_camera_width * 2.0), "camera glyphs inherit the HUD scale")
	check(is_equal_approx(general.size.x * general.scale.x, hud.get_viewport().get_visible_rect().size.x), "right anchored HUD layout spans the viewport at any scale")
	check(is_equal_approx(hud._viewport_hud_scale(Vector2(576, 648)), 2.0), "counter layout can stack instead of shrinking to fit one row")
	check(is_equal_approx(hud._viewport_hud_scale(Vector2(1152, 324)), 1.0), "short viewport limits HUD scale by height")
	check(hud._viewport_hud_scale(Vector2(270, 621)) > 0.9, "portrait HUD glyphs remain legible")
	hud._layout_counter_groups(280.0)
	var life_group := general.get_node("Lives") as Control
	var coin_group := general.get_node("Coins") as Control
	var star_group := general.get_node("Stars") as Control
	check(life_group.position.y < coin_group.position.y and coin_group.position.y < star_group.position.y, "portrait HUD counters occupy separate rows")
	check(star_group.position.x + hud._glyph_bounds(star_group).end.x <= 280.0, "portrait star counter fits inside the screen")
	hud._update_power_meter_animation(0.0)
	var star_bottom: float = (star_group.position.y + hud._glyph_bounds(star_group).end.y) * general.scale.y
	check(hud.power_meter.position.y - 32.0 * hud.power_meter.scale.y > star_bottom, "portrait health meter clears the stacked counters")
	hud._layout_counter_groups(general.size.x)
	var camera_rect := (camera_status.get_node("Camera") as TextureRect).get_global_rect()
	var viewport_rect := hud.get_viewport().get_visible_rect()
	check(viewport_rect.encloses(camera_rect) and camera_rect.position.x > viewport_rect.size.x * 0.5 and camera_rect.position.y > viewport_rect.size.y * 0.5, "camera glyph remains in the bottom right of the viewport")
	hud.hud_scale = 1.0
	hud._configure_hud_scale()
	var portrait := SubViewport.new()
	portrait.size = Vector2i(270, 621)
	add_child(portrait)
	var portrait_hud = HUD.instantiate()
	portrait_hud._mario = mario
	portrait.add_child(portrait_hud)
	check(portrait_hud._stacked_counters and (portrait_hud.get_node("HUD_general/Lives/Mario") as TextureRect).get_global_rect().size.x >= 30.0, "actual portrait viewport uses readable stacked counters")
	portrait.free()
	var native_view := SubViewport.new()
	native_view.size = Vector2i(1152, 648)
	add_child(native_view)
	var native_hud = HUD.instantiate()
	native_hud._mario = mario
	native_view.add_child(native_hud)
	var unit: float = native_hud.HUD_UNIT
	check(is_equal_approx(native_hud._glyph_visible_rect(native_hud.get_node("HUD_general/Lives/Mario")).position.x, 22.0 * unit)
		and is_equal_approx(native_hud._glyph_visible_rect(native_hud.get_node("HUD_general/Coins/Coin")).position.x, 168.0 * unit)
		and is_equal_approx(native_hud._glyph_visible_rect(native_hud.get_node("HUD_general/Stars/Star")).position.x, 1152.0 - 78.0 * unit), "visible HUD art uses Render96ex glyph coordinates")
	var x_glyph := native_hud.get_node("HUD_general/Lives/XM") as TextureRect
	check(x_glyph.position.x < 38.0 * unit and is_equal_approx(native_hud._glyph_visible_rect(x_glyph).position.x, 38.0 * unit), "X alpha padding does not displace its visible artwork")
	var one_glyph := native_hud.get_node("HUD_general/Lives/Counter1") as TextureRect
	one_glyph.texture = native_hud.DIGIT_TEXTURES[1]
	native_hud._layout_counter_groups(native_hud.get_node("HUD_general").size.x)
	check(one_glyph.position.x < 54.0 * unit and is_equal_approx(native_hud._glyph_visible_rect(one_glyph).position.x, 54.0 * unit), "digit alpha padding does not displace its visible artwork")
	check(not native_hud._stacked_counters, "normal Render96ex layout stays on one row without a collision")
	native_view.free()
	var medium_view := SubViewport.new()
	medium_view.size = Vector2i(658, 679)
	add_child(medium_view)
	var medium_hud = HUD.instantiate()
	medium_hud._mario = mario
	medium_view.add_child(medium_hud)
	var medium_lives := medium_hud.get_node("HUD_general/Lives") as Control
	var medium_coins := medium_hud.get_node("HUD_general/Coins") as Control
	var medium_stars := medium_hud.get_node("HUD_general/Stars") as Control
	check(medium_lives.position.y == 0.0 and medium_coins.position.y == 0.0 and medium_stars.position.y > 0.0, "only the colliding Render96ex star group moves down")
	check(not medium_hud._groups_touch(medium_lives, medium_stars) and not medium_hud._groups_touch(medium_coins, medium_stars), "moved star glyphs no longer touch other HUD textures")
	medium_view.free()
	var rig := preload("res://libsm64_godot_demo/shared/camera_rig/camera_rig.gd").new()
	mario.camera = rig
	rig._current_view = {"movement_flags": 0}
	hud._update_camera_status()
	check(camera_status.visible and hud._camera_mode_icon.texture == hud.LAKITU_TEXTURE, "camera HUD displays Lakitu mode")
	check(is_equal_approx(hud._glyph_visible_rect(hud._camera_mode_icon).position.x, hud.CAMERA_GLYPH_SIZE), "camera mode artwork aligns despite texture padding")
	rig.camera_mode = rig.CameraMode.MARIO
	rig._current_view = {"movement_flags": 0x0002}
	hud._update_camera_status()
	check(hud._camera_mode_icon.texture == hud.MARIO_TEXTURE and hud._camera_arrow.texture == hud.DOWN_TEXTURE, "Mario camera and zoom out arrow follow native status")
	check(is_equal_approx(hud._glyph_visible_rect(hud._camera_arrow).position.y, 16.0 * hud.HUD_UNIT), "camera arrow artwork aligns after the texture changes")
	rig._current_view = {"movement_flags": 0x2000}
	hud._update_camera_status()
	check(hud._camera_arrow.texture == hud.UP_TEXTURE, "look up mode displays the up arrow")
	mario.camera = null
	rig.free()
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
