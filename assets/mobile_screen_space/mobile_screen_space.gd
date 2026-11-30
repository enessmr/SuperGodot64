@tool
extends CompositorEffect
class_name MobileScreenSpace
## One compositor effect with independent AO, indirect-light and reflection passes.

const SHADERS := {
	"ssao": "res://assets/mobile_screen_space/ssao.glsl",
	"ssil": "res://assets/mobile_screen_space/ssil.glsl",
	"ssr": "res://assets/mobile_screen_space/ssr.glsl",
	"composite": "res://assets/mobile_screen_space/composite.glsl",
}
const CONTEXT := &"mobile_screen_space"
const EFFECT_USAGE := RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT | RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT

@export_group("SSAO")
@export var ssao_enabled := true
@export_range(0.0, 3.0, 0.05) var ssao_strength := 0.65
@export_range(0.1, 4.0, 0.05) var ao_radius := 1.2
@export_range(0.0, 1.0, 0.01) var ssao_bias := 0.17
@export_range(1, 24, 1) var ssao_samples := 6

@export_group("SSIL")
@export var ssil_enabled := false
@export_range(0.0, 2.0, 0.05) var ssil_strength := 0.2
@export_range(0.1, 4.0, 0.05) var ssil_radius := 1.2
@export_range(0.0, 1.0, 0.01) var ssil_max_added_light := 0.12
@export_range(1, 24, 1) var ssil_samples := 6

@export_group("SSR")
@export var ssr_enabled := false
@export_range(0.0, 1.0, 0.01) var ssr_strength := 0.3
@export_range(0.1, 25.0, 0.1) var reflection_distance := 8.0
@export_range(0.01, 2.0, 0.01) var reflection_thickness := 0.4
@export_range(1, 48, 1) var reflection_steps := 12

@export_group("General")
@export_range(0.25, 1.0, 0.05) var resolution_scale := 0.4
@export var mobile_only := true

var _rd: RenderingDevice
var _shaders: Dictionary = {}
var _pipelines: Dictionary = {}
var _linear_sampler: RID
var _nearest_sampler: RID
var _vertex_format := -1
var _vertex_array: RID
var _targets: Dictionary = {}
var _buffer_sizes: Dictionary = {}
var _mask_mutex := Mutex.new()
var _roughness_texture: RID

func set_roughness_texture(texture: RID) -> void:
	_mask_mutex.lock()
	_roughness_texture = texture
	_mask_mutex.unlock()

func _init() -> void:
	# Transparent surfaces generally do not write depth. Finish opaque lighting
	# first, then let Godot draw particles, water and other alpha materials over it.
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true

func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE or _rd == null:
		return
	var framebuffers: Array[RID] = []
	for target in _targets.values():
		for key in ["ssao_fb", "ssil_fb", "ssr_fb", "color_fb", "effect_framebuffer", "color_framebuffer"]:
			if target.has(key):
				framebuffers.append(target[key])
	var resources: Array[RID] = []
	for rid in _pipelines.values():
		resources.append(rid)
	for rid in _shaders.values():
		resources.append(rid)
	resources.append_array([_vertex_array, _linear_sampler, _nearest_sampler])
	# Compositor callbacks use the render thread. Free their RIDs there too, after
	# any callback already queued for this frame has finished.
	RenderingServer.call_on_render_thread(MobileScreenSpace._free_gpu_resources.bind(_rd, framebuffers, resources))

static func _free_gpu_resources(rd: RenderingDevice, framebuffers: Array[RID], resources: Array[RID]) -> void:
	for rid in framebuffers:
		if rid.is_valid() and rd.framebuffer_is_valid(rid):
			rd.free_rid(rid)
	for rid in resources:
		if rid.is_valid():
			rd.free_rid(rid)

func _shader_from_file(path: String) -> RID:
	var file := load(path) as RDShaderFile
	if file == null:
		push_error("Missing screen space shader: " + path)
		return RID()
	var spirv := file.get_spirv()
	if not spirv.compile_error_vertex.is_empty() or not spirv.compile_error_fragment.is_empty():
		push_error("Screen space shader %s: %s %s" % [path, spirv.compile_error_vertex, spirv.compile_error_fragment])
		return RID()
	return _rd.shader_create_from_spirv(spirv)

func _ensure_resources(active: Array[String]) -> bool:
	if _rd == null:
		_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return false
	for name in active + ["composite"]:
		if not _shaders.has(name):
			var shader := _shader_from_file(SHADERS[name])
			if not shader.is_valid():
				return false
			_shaders[name] = shader
	if not _vertex_array.is_valid():
		var linear := RDSamplerState.new()
		linear.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		linear.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
		_linear_sampler = _rd.sampler_create(linear)
		_nearest_sampler = _rd.sampler_create(RDSamplerState.new())
		_vertex_format = _rd.vertex_format_create([])
		_vertex_array = _rd.vertex_array_create(3, _vertex_format, [])
	return true

func _pipeline(name: String, framebuffer: RID) -> RID:
	var format: int = _rd.framebuffer_get_format(framebuffer)
	var key := "%s:%d" % [name, format]
	if _pipelines.has(key):
		return _pipelines[key]
	var blend := RDPipelineColorBlendState.new()
	var attachment := RDPipelineColorBlendStateAttachment.new()
	if name == "composite":
		# Add indirect/reflected light and multiply the old color by AO visibility.
		attachment.enable_blend = true
		attachment.src_color_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
		attachment.dst_color_blend_factor = RenderingDevice.BLEND_FACTOR_SRC_ALPHA
		attachment.src_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ZERO
		attachment.dst_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
	blend.attachments = [attachment]
	var raster := RDPipelineRasterizationState.new()
	raster.cull_mode = RenderingDevice.POLYGON_CULL_DISABLED
	var pipeline := _rd.render_pipeline_create(_shaders[name], format, _vertex_format,
		RenderingDevice.RENDER_PRIMITIVE_TRIANGLES, raster, RDPipelineMultisampleState.new(),
		RDPipelineDepthStencilState.new(), blend)
	_pipelines[key] = pipeline
	return pipeline

func _free_target(target: Dictionary) -> void:
	for key in ["ssao_fb", "ssil_fb", "ssr_fb", "color_fb", "effect_framebuffer", "color_framebuffer"]:
		if target.has(key) and _rd.framebuffer_is_valid(target[key]):
			_rd.free_rid(target[key])

func _target_for(buffers: RenderSceneBuffersRD, view: int, half: Vector2i, color: RID, active: Array[String]) -> Dictionary:
	var key := "%d:%d" % [buffers.get_instance_id(), view]
	var target: Dictionary = _targets.get(key, {})
	if target.get("color", RID()) != color:
		if not target.is_empty():
			_free_target(target)
		target = {"color": color, "color_fb": _rd.framebuffer_create([color]), "size": half}
		_targets[key] = target
	for name in active:
		if target.has(name):
			continue
		var format := RenderingDevice.DATA_FORMAT_R16_SFLOAT if name == "ssao" else RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
		var texture := buffers.create_texture(CONTEXT, StringName("%s_%d" % [name, view]), format,
			EFFECT_USAGE, RenderingDevice.TEXTURE_SAMPLES_1, half, 1, 1, false, false)
		target[name] = texture
		target[name + "_fb"] = _rd.framebuffer_create([texture])
	return target

func _texture_uniform(binding: int, sampler: RID, texture: RID) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	uniform.binding = binding
	uniform.add_id(sampler)
	uniform.add_id(texture)
	return uniform

func _pass_constants(projection: Projection, size: Vector2i, half: Vector2i, params: PackedFloat32Array) -> PackedByteArray:
	var inverse := projection.inverse()
	var values := PackedFloat32Array()
	for column in 4:
		for row in 4:
			values.append(inverse[column][row])
	values.append_array(PackedFloat32Array([projection[0][0], projection[1][1], projection[2][2], projection[3][2]]))
	values.append_array(params)
	values.append_array(PackedFloat32Array([float(size.x), float(size.y), float(half.x), float(half.y)]))
	return values.to_byte_array()

func _draw_pass(name: String, target: Dictionary, color: RID, depth: RID, roughness: RID,
		projection: Projection, size: Vector2i, params: PackedFloat32Array) -> void:
	var framebuffer: RID = target[name + "_fb"]
	var pipeline := _pipeline(name, framebuffer)
	if not pipeline.is_valid():
		return
	var uniforms: Array[RDUniform] = []
	if name != "ssao":
		uniforms.append(_texture_uniform(0, _linear_sampler, color))
		uniforms.append(_texture_uniform(1, _nearest_sampler, depth))
		if name == "ssr":
			uniforms.append(_texture_uniform(2, _nearest_sampler, roughness))
	else:
		uniforms.append(_texture_uniform(0, _nearest_sampler, depth))
	var input_set := UniformSetCacheRD.get_cache(_shaders[name], 0, uniforms)
	var draw_list := _rd.draw_list_begin(framebuffer, RenderingDevice.DRAW_CLEAR_COLOR_ALL, PackedColorArray([Color.BLACK]))
	_rd.draw_list_bind_render_pipeline(draw_list, pipeline)
	_rd.draw_list_bind_vertex_array(draw_list, _vertex_array)
	_rd.draw_list_bind_uniform_set(draw_list, input_set, 0)
	var settings := _pass_constants(projection, size, target.size, params)
	_rd.draw_list_set_push_constant(draw_list, settings, settings.size())
	_rd.draw_list_draw(draw_list, false, 1, 3)
	_rd.draw_list_end()

func _render_callback(callback_type: int, render_data: RenderData) -> void:
	if callback_type != EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT or (mobile_only and RenderingServer.get_current_rendering_method() != "mobile"):
		return
	_mask_mutex.lock()
	var roughness := _roughness_texture
	_mask_mutex.unlock()
	var active: Array[String] = []
	if ssao_enabled and ssao_strength > 0.0:
		active.append("ssao")
	if ssil_enabled and ssil_strength > 0.0:
		active.append("ssil")
	if ssr_enabled and ssr_strength > 0.0 and roughness.is_valid():
		active.append("ssr")
	if active.is_empty() or not _ensure_resources(active):
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene := render_data.get_render_scene_data()
	if buffers == null or scene == null:
		return
	var size := buffers.get_internal_size()
	if size.x <= 0 or size.y <= 0:
		return
	var half := Vector2i(maxi(1, roundi(size.x * resolution_scale)), maxi(1, roundi(size.y * resolution_scale)))
	var buffer_id := buffers.get_instance_id()
	if _buffer_sizes.get(buffer_id, Vector2i.ZERO) != half:
		for key in _targets.keys():
			if key is int or str(key).begins_with("%d:" % buffer_id):
				_free_target(_targets[key])
				_targets.erase(key)
		buffers.clear_context(CONTEXT)
		_buffer_sizes[buffer_id] = half
	for view in buffers.get_view_count():
		var color := buffers.get_color_layer(view)
		var depth := buffers.get_depth_layer(view)
		if not color.is_valid() or not depth.is_valid():
			continue
		var target := _target_for(buffers, view, half, color, active)
		var projection := scene.get_view_projection(view)
		if "ssao" in active:
			_draw_pass("ssao", target, color, depth, roughness, projection, size,
				PackedFloat32Array([ssao_strength, ao_radius, ssao_bias, float(ssao_samples)]))
		if "ssil" in active:
			_draw_pass("ssil", target, color, depth, roughness, projection, size,
				PackedFloat32Array([ssil_strength, ssil_radius, ssil_max_added_light, float(ssil_samples)]))
		if "ssr" in active:
			_draw_pass("ssr", target, color, depth, roughness, projection, size,
				PackedFloat32Array([ssr_strength, reflection_distance, reflection_thickness, float(reflection_steps)]))
		var color_fb: RID = target.color_fb
		var composite_pipeline := _pipeline("composite", color_fb)
		if not composite_pipeline.is_valid():
			continue
		var composite_set := UniformSetCacheRD.get_cache(_shaders["composite"], 0, [
			_texture_uniform(0, _nearest_sampler, target.get("ssao", depth)),
			_texture_uniform(1, _nearest_sampler, target.get("ssil", depth)),
			_texture_uniform(2, _nearest_sampler, target.get("ssr", depth)),
			_texture_uniform(3, _nearest_sampler, depth),
		])
		var composite_list := _rd.draw_list_begin(color_fb)
		_rd.draw_list_bind_render_pipeline(composite_list, composite_pipeline)
		_rd.draw_list_bind_vertex_array(composite_list, _vertex_array)
		_rd.draw_list_bind_uniform_set(composite_list, composite_set, 0)
		var settings := _pass_constants(projection, size, half,
			PackedFloat32Array([float("ssao" in active), float("ssil" in active), float("ssr" in active), 0.0]))
		_rd.draw_list_set_push_constant(composite_list, settings, settings.size())
		_rd.draw_list_draw(composite_list, false, 1, 3)
		_rd.draw_list_end()
