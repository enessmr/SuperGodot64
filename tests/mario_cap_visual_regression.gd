extends Node3D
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
	check(LibSM64Global.load_rom_file("res://Super Mario 64 (USA).z64") and LibSM64Global.init(), "native library starts")
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(80, 1, 80)
	floor_mesh.mesh = box
	floor_mesh.position.y = -0.5
	add_child(floor_mesh)
	floor_mesh.add_to_group("libsm64_static_surfaces")
	var handler := LibSM64StaticSurfacesHandler.new()
	add_child(handler)
	handler.load_static_surfaces()
	var mario := LibSM64Mario.new()
	add_child(mario)
	mario.set_process(false)
	mario.set_physics_process(false)
	mario.interpolate = false
	var camera := Node3D.new()
	add_child(camera)
	mario.camera = camera
	mario.create()
	mario.action = LibSM64.ACT_IDLE
	var normal_atlas := LibSM64Global.mario_texture.get_image()
	var metal_atlas := LibSM64Global.mario_metal_wing_texture.get_image()
	var wing := preload("res://addons/libsm64_godot/libsm64_mario/textures/mario_metal_wing_unused.rgba16.png").get_image()
	var tip := preload("res://addons/libsm64_godot/libsm64_mario/textures/mario_metal_wing_tip_unused.rgba16.png").get_image()
	wing.convert(metal_atlas.get_format())
	tip.convert(metal_atlas.get_format())
	check(metal_atlas.get_region(Rect2i(576, 0, 32, 64)).get_data() == wing.get_data(), "metal wing atlas contains the exact unused wing texture")
	check(metal_atlas.get_region(Rect2i(640, 0, 32, 64)).get_data() == tip.get_data(), "metal wing atlas contains the exact unused wing tip")
	check(metal_atlas.get_region(Rect2i(0, 0, 576, 64)).get_data() == normal_atlas.get_region(Rect2i(0, 0, 576, 64)).get_data(), "metal wing atlas preserves all body textures")
	check(mario._metal_wing_material.next_pass.albedo_texture == LibSM64Global.mario_metal_wing_texture and mario._metal_wing_vanish_material.next_pass.albedo_texture == LibSM64Global.mario_metal_wing_texture, "both metal wing variants use the unused textures")
	check(mario._wing_material.next_pass.albedo_texture == LibSM64Global.mario_texture and mario._wing_vanish_material.next_pass.albedo_texture == LibSM64Global.mario_texture, "normal wings retain their original texture")
	check(not mario._metal_wing_material.next_pass.vertex_color_use_as_albedo and not mario._metal_wing_vanish_material.next_pass.vertex_color_use_as_albedo, "textured passes show wings despite the native base-pass vertex alpha mask")
	var clear_pixels := 0
	var opaque_pixels := 0
	for y in 64:
		for x in 32:
			var pixel := metal_atlas.get_pixel(576 + x, y)
			clear_pixels += 1 if is_zero_approx(pixel.a) else 0
			opaque_pixels += 1 if is_equal_approx(pixel.a, 1.0) else 0
	check(clear_pixels > 0 and opaque_pixels > 0, "metal wing texture preserves transparent edges and opaque feathers")
	check(mario._metal_wing_material.next_pass.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR and is_equal_approx(mario._metal_wing_material.next_pass.alpha_scissor_threshold, 0.5), "metal wings discard transparent texture pixels")
	for caps in [LibSM64.MARIO_METAL_CAP | LibSM64.MARIO_WING_CAP, LibSM64.MARIO_METAL_CAP | LibSM64.MARIO_WING_CAP | LibSM64.MARIO_VANISH_CAP]:
		mario.flags = caps | LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD
		mario._tick()
		mario._update_mesh(1.0)
		var selected: StandardMaterial3D = mario._mesh_instance.get_surface_override_material(0)
		check(selected.next_pass.albedo_texture == LibSM64Global.mario_metal_wing_texture, "native cap combination renders with the metal wing atlas")
		var uses_wings := false
		var base_masks_wings := true
		var triangles: Array = mario._mario_interpolator.array_mesh_triangles_current
		for i in triangles[Mesh.ARRAY_TEX_UV].size():
			var uv: Vector2 = triangles[Mesh.ARRAY_TEX_UV][i]
			uses_wings = uses_wings or (uv.x >= 9.0 / 11.0 and uv.x <= 10.5 / 11.0)
			if uv.x >= 9.0 / 11.0 and uv.x <= 10.5 / 11.0:
				base_masks_wings = base_masks_wings and is_zero_approx(triangles[Mesh.ARRAY_COLOR][i].a)
		check(uses_wings, "native wing geometry addresses the replaced atlas slots")
		var visible_vertices := 0
		var body_uses_reflections := true
		for i in triangles[Mesh.ARRAY_COLOR].size():
			if triangles[Mesh.ARRAY_COLOR][i].a > 0.5:
				body_uses_reflections = body_uses_reflections and triangles[Mesh.ARRAY_TEX_UV][i].is_equal_approx(Vector2.ONE)
		check(body_uses_reflections, "metal face/body use the reflection material, never flat face/wing atlas UVs")
		for color in triangles[Mesh.ARRAY_COLOR]:
			visible_vertices += 1 if color.a > 0.5 else 0
		check(visible_vertices == triangles[Mesh.ARRAY_COLOR].size() - 24, "Metal Wing Mario body remains opaque")
		check(base_masks_wings, "base metal pass cannot fill transparent wing edges")
	# Exercise cap changes with render interpolation, not just isolated ticks.
	var longest_tick_us := 0
	var body_stays_visible := true
	mario.interpolate = true
	for frame in 600:
		if frame % 30 == 0:
			mario.flags = LibSM64.MARIO_NORMAL_CAP | LibSM64.MARIO_CAP_ON_HEAD | (LibSM64.MARIO_METAL_CAP | LibSM64.MARIO_WING_CAP | LibSM64.MARIO_VANISH_CAP if (frame / 30) % 2 == 0 else 0)
		var started := Time.get_ticks_usec()
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
		mario._update_mesh(0.5)
		if (mario.flags & LibSM64.MARIO_WING_CAP) != 0:
			var transparent_vertices := 0
			for color in mario._mario_interpolator.array_mesh_triangles_current[Mesh.ARRAY_COLOR]:
				transparent_vertices += 1 if is_zero_approx(color.a) else 0
			body_stays_visible = body_stays_visible and transparent_vertices == 24
		longest_tick_us = maxi(longest_tick_us, Time.get_ticks_usec() - started)
	check(body_stays_visible, "repeated cap frames mask only the 24 wing vertices and keep the body visible")
	check(longest_tick_us < 100000, "combined-cap tick and mesh updates stay below 100 ms")
	print("Longest combined-cap update: ", longest_tick_us, " us")
	mario.interpolate = false
	# Match VCUTM's silent grant: no pickup animation or audio.
	mario.flags = LibSM64.MARIO_VANISH_CAP | LibSM64.MARIO_CAP_ON_HEAD
	mario.extend_cap(2.0)
	check((mario.flags & LibSM64.MARIO_NORMAL_CAP) != 0, "special cap grant keeps the normal cap")
	for material in [mario._vanish_material, mario._wing_vanish_material, mario._metal_vanish_material, mario._metal_wing_vanish_material]:
		check(material.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_HASH and is_equal_approx(material.albedo_color.a, 0.5), "vanish body uses hashed half opacity")
		check(material.next_pass.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_HASH and is_equal_approx(material.next_pass.albedo_color.a, 0.5), "textured vanish pass uses matching hashed opacity")
	var normal_frames := 0
	var vanish_frames := 0
	var matched := true
	for frame in 60:
		mario._tick()
		mario._update_non_lerped_members_from_mario_state()
		mario._update_mesh(1.0)
		var expected := mario._vanish_material if (mario.flags & LibSM64.MARIO_VANISH_CAP) != 0 and not mario._cap_flickers_normal() else mario._default_material
		matched = matched and mario._mesh_instance.visible and mario._mesh_instance.get_surface_override_material(0) == expected
		if expected == mario._default_material:
			normal_frames += 1
		else:
			vanish_frames += 1
	check(matched and normal_frames > 0 and vanish_frames > 0, "final native ticks alternate normal/vanish materials without hiding Mario")
	check((mario.flags & LibSM64.MARIO_SPECIAL_CAPS) == 0 and (mario.flags & LibSM64.MARIO_NORMAL_CAP) != 0 and (mario.flags & LibSM64.MARIO_CAP_ON_HEAD) != 0, "native expiry restores normal cap on head")
	check(mario._cap_timer_ticks == 0, "visual timer expires with native cap timer")
	check(mario._default_material.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR and mario._default_material.next_pass.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, "normal body and textured passes have no alpha hashing after expiry")
	mario.alpha_set(0.4)
	check(is_equal_approx(mario._vanish_material.albedo_color.a, 0.2) and is_equal_approx(mario._vanish_material.next_pass.albedo_color.a, 0.2), "external fade applies to both vanish passes")
	mario.alpha_reset()
	check(is_equal_approx(mario._default_material.albedo_color.a, 1.0) and is_equal_approx(mario._vanish_material.next_pass.albedo_color.a, 0.5), "reset preserves normal and vanish opacity")
	check(mario._default_material.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR and mario._default_material.next_pass.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR and mario._vanish_material.next_pass.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_HASH, "fade reset removes normal dithering and keeps vanish hashing")
	var second := LibSM64Mario.new()
	add_child(second)
	second.set_process(false)
	second.set_physics_process(false)
	mario.alpha_set(0.2)
	check(is_equal_approx(second._default_material.albedo_color.a, 1.0), "Mario instances do not share mutable fade materials")
	mario.alpha_reset()
	mario.action = LibSM64.ACT_IDLE
	mario.invincibility_time = 10.0 / 30.0
	var hidden_ticks := 0
	var shown_ticks := 0
	for frame in 12:
		mario._tick()
		var state := mario._mario_interpolator.mario_state_current
		var timer := int(round(state.invincibility_time / LibSM64.tick_delta_time))
		for fraction in [0.0, 0.5, 1.0]:
			mario._update_mesh(fraction)
			check(mario._mesh_instance.visible == (timer < 3 or (mario._visual_tick & 1) == 0), "damage invincibility follows decomp timer threshold and tick parity without render-rate flicker")
		if mario._mesh_instance.visible:
			shown_ticks += 1
		else:
			hidden_ticks += 1
	check(hidden_ticks > 0 and shown_ticks > 0 and mario._mesh_instance.visible, "damage invincibility alternates visibility and ends fully visible")
	check(mario._mesh_instance.get_surface_override_material(0) == mario._default_material, "damage blinking preserves normal material rather than granting vanish-cap transparency")
	mario.teleport(Vector3.ZERO)
	mario.velocity = Vector3.ZERO
	mario.action = LibSM64.ACT_IDLE
	mario.take_damage(1, 0, Vector3(0, 0, 2))
	var recovery_blinked := false
	for frame in 120:
		mario._tick()
		mario._update_mesh(1.0)
		if not mario._mesh_instance.visible:
			recovery_blinked = true
	check(recovery_blinked, "native enemy knockback grants invincibility that blinks during recovery")
	check(mario._mesh_instance.visible, "Mario returns to visible after native damage recovery expires")
	mario.delete()
	LibSM64Global.terminate()
	print("Mario cap visuals: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
