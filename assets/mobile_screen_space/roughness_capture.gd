extends WorldEnvironment
## Renders opaque material roughness and depth for mobile screen space effects.
## Mobile has no normal/roughness G-buffer for compositor effects.

const MASK_SHADER = preload("res://assets/mobile_screen_space/roughness_mask.gdshader")
const REFLECTIVE_LIMIT := 0.8

var _viewport: SubViewport
var _camera: Camera3D
var _main_camera: Camera3D
var _tracked: Dictionary = {}
var _last_rid: RID
var _scan_timer := 0.0
var _setup_pending := false
var _native_state := Vector3i(-1, -1, -1)
var reflection_suppressed := false:
	set(value):
		if reflection_suppressed == value:
			return
		reflection_suppressed = value
		_native_state = Vector3i(-1, -1, -1)
		_sync_native_effects()

func _ready() -> void:
	_configure_jrb_lighting()
	_sync_native_effects()
	set_process(true)

func _effect() -> MobileScreenSpace:
	if compositor == null or compositor.compositor_effects.is_empty():
		return null
	return compositor.compositor_effects[0] as MobileScreenSpace

func _configure_jrb_lighting() -> void:
	var scene := get_tree().current_scene
	if scene == null or not scene.scene_file_path.ends_with("jolly_roger_bay.tscn"):
		return
	# Give JRB local compositor settings: the shared compositor is used by other
	# levels too. Indirect light from this pass is the unwanted wash/glow in the bay.
	if compositor != null:
		compositor = compositor.duplicate(true) as Compositor
		var effect := _effect()
		if effect != null:
			effect.ssil_enabled = false
	if environment != null:
		environment.glow_enabled = false

func _sync_native_effects() -> void:
	if environment == null:
		return
	var effect := _effect()
	if effect == null:
		return
	var native := RenderingServer.get_current_rendering_method() != "mobile"
	var desired := Vector3i(int(native and effect.ssao_enabled), int(native and effect.ssil_enabled), int(native and effect.ssr_enabled and not reflection_suppressed))
	if desired == _native_state:
		return
	_native_state = desired
	environment.ssao_enabled = desired.x != 0
	environment.ssil_enabled = desired.y != 0
	environment.ssr_enabled = desired.z != 0

func _setup() -> void:
	_setup_pending = false
	if not is_inside_tree() or is_instance_valid(_viewport) or not _mask_active():
		return
	_viewport = SubViewport.new()
	_viewport.name = "RoughnessCapture"
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_viewport.positional_shadow_atlas_size = 0
	_viewport.size = Vector2i(320, 180)
	add_child(_viewport)
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.background_intensity = 1.0
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	_viewport.add_child(world_environment)
	_camera = Camera3D.new()
	_viewport.add_child(_camera)
	_camera.current = true
	_scan()
	_sync_camera()

func _ssr_active() -> bool:
	var effect := _effect()
	if effect == null:
		return false
	return effect.ssr_enabled and effect.ssr_strength > 0.0 and not reflection_suppressed

func _mask_active() -> bool:
	return _ssr_active()

func _process(delta: float) -> void:
	_sync_native_effects()
	if RenderingServer.get_current_rendering_method() != "mobile":
		return
	if not _mask_active():
		if is_instance_valid(_viewport):
			_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		if _last_rid.is_valid():
			_last_rid = RID()
			var effect := _effect()
			if effect != null:
				effect.set_roughness_texture(RID())
		return
	if not is_instance_valid(_viewport):
		if not _setup_pending:
			_setup_pending = true
			call_deferred("_setup")
		return
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_sync_camera()
	var stale: Array = []
	for source in _tracked:
		var replica: MeshInstance3D = _tracked[source]
		if not is_instance_valid(source) or not is_instance_valid(replica):
			if is_instance_valid(replica):
				replica.queue_free()
			stale.append(source)
			continue
		replica.global_transform = source.global_transform
		replica.visible = source.is_visible_in_tree()
	for source in stale:
		_tracked.erase(source)
	_scan_timer += delta
	if _scan_timer >= 2.0:
		_scan_timer = 0.0
		_scan()
	var viewport_texture := _viewport.get_texture()
	if viewport_texture != null:
		var rd_texture := RenderingServer.texture_get_rd_texture(viewport_texture.get_rid())
		if rd_texture.is_valid() and rd_texture != _last_rid:
			_last_rid = rd_texture
			var effect := _effect()
			if effect != null:
				effect.set_roughness_texture(rd_texture)

func _sync_camera() -> void:
	_main_camera = get_viewport().get_camera_3d()
	if not is_instance_valid(_main_camera):
		return
	var size := get_viewport().get_visible_rect().size
	var target_size := Vector2i(maxi(1, roundi(size.x * 0.5)), maxi(1, roundi(size.y * 0.5)))
	if _viewport.size != target_size:
		_viewport.size = target_size
	_camera.global_transform = _main_camera.global_transform
	_camera.projection = _main_camera.projection
	_camera.fov = _main_camera.fov
	_camera.size = _main_camera.size
	_camera.near = _main_camera.near
	_camera.far = _main_camera.far
	_camera.keep_aspect = _main_camera.keep_aspect
	_camera.frustum_offset = _main_camera.frustum_offset
	_camera.h_offset = _main_camera.h_offset
	_camera.v_offset = _main_camera.v_offset

func _scan() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	for source_node in scene.find_children("*", "MeshInstance3D", true, false):
		var source := source_node as MeshInstance3D
		if _viewport.is_ancestor_of(source) or _tracked.has(source) or source.mesh == null:
			continue
		var selected_mesh := ArrayMesh.new()
		var materials: Array[Material] = []
		for surface in source.mesh.get_surface_count():
			var material: Material = source.get_active_material(surface)
			var roughness := 1.0
			var texture: Texture2D
			var channel := Vector4(1, 0, 0, 0)
			if material is BaseMaterial3D:
				if material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					continue
				roughness = material.roughness
				texture = material.get_texture(BaseMaterial3D.TEXTURE_ROUGHNESS)
				channel = _channel_vector(material.roughness_texture_channel)
				if texture == null:
					texture = material.get_texture(BaseMaterial3D.TEXTURE_ORM)
					if texture != null:
						channel = Vector4(0, 1, 0, 0)
			elif source.has_meta("ssr_roughness"):
				roughness = float(source.get_meta("ssr_roughness"))
			else:
				continue
			if roughness >= REFLECTIVE_LIMIT and texture == null:
				continue
			var arrays: Array = source.mesh.surface_get_arrays(surface)
			if arrays.is_empty():
				continue
			var primitive := (source.mesh as ArrayMesh).surface_get_primitive_type(surface) if source.mesh is ArrayMesh else Mesh.PRIMITIVE_TRIANGLES
			selected_mesh.add_surface_from_arrays(primitive, arrays)
			var mask := ShaderMaterial.new()
			mask.shader = MASK_SHADER
			mask.set_shader_parameter("material_roughness", roughness)
			if texture != null:
				mask.set_shader_parameter("has_roughness_texture", true)
				mask.set_shader_parameter("roughness_texture", texture)
				mask.set_shader_parameter("roughness_channel", channel)
			materials.append(mask)
		if selected_mesh.get_surface_count() == 0:
			continue
		var replica := MeshInstance3D.new()
		replica.mesh = selected_mesh
		for surface in materials.size():
			replica.set_surface_override_material(surface, materials[surface])
		_viewport.add_child(replica)
		replica.global_transform = source.global_transform
		replica.visible = source.is_visible_in_tree()
		_tracked[source] = replica

func _channel_vector(channel: int) -> Vector4:
	match channel:
		BaseMaterial3D.TEXTURE_CHANNEL_GREEN: return Vector4(0, 1, 0, 0)
		BaseMaterial3D.TEXTURE_CHANNEL_BLUE: return Vector4(0, 0, 1, 0)
		BaseMaterial3D.TEXTURE_CHANNEL_ALPHA: return Vector4(0, 0, 0, 1)
		BaseMaterial3D.TEXTURE_CHANNEL_GRAYSCALE: return Vector4(0.3333, 0.3333, 0.3333, 0)
		_: return Vector4(1, 0, 0, 0)

func _exit_tree() -> void:
	if _last_rid.is_valid():
		var effect := _effect()
		if effect != null:
			effect.set_roughness_texture(RID())
