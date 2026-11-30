extends CanvasLayer

signal completed

@export var interpolate := true

const MASKS = {
	"star": preload("res://assets/textures/segment2/segment2.0F458.ia8.png"),
	"circle": preload("res://assets/textures/segment2/segment2.0FC58.ia8.png"),
	"mario": preload("res://assets/textures/segment2/segment2.10458.ia8.png"),
	"bowser": preload("res://assets/textures/segment2/segment2.11458.ia8.png"),
}
var rect: ColorRect
var frame := 0
var duration := 16
var active := false
var opening := false
var kind := "color"
var _accumulator := 0.0
var _rendered_progress := -1.0

func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	rect = ColorRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var material := ShaderMaterial.new()
	material.shader = preload("res://assets/warp_transition.gdshader")
	rect.material = material
	rect.hide()

func bind_mario(_mario: LibSM64Mario) -> void:
	# Keep the public entry point for scene setup. The overlay uses its own
	# clock so it can finish after Mario stops simulating during a scene swap.
	pass

func cover_immediately(color: Color) -> void:
	# Hold a scene black without playing a closing transition. The next
	# start(..., true) can reveal it once the scene is ready.
	active = false
	opening = false
	kind = "color"
	rect.show()
	var material := rect.material as ShaderMaterial
	material.set_shader_parameter("fade_color", color)
	material.set_shader_parameter("color_fade", true)
	material.set_shader_parameter("opening", false)
	_rendered_progress = -1.0
	_set_progress(1.0)

func start(shape: String, ticks: int, color: Color, reveal := false) -> void:
	kind = shape
	duration = maxi(ticks, 1)
	frame = 0
	opening = reveal
	_accumulator = 0.0
	active = true
	rect.show()
	var material := rect.material as ShaderMaterial
	material.set_shader_parameter("mask_texture", MASKS.get(shape, MASKS.star))
	material.set_shader_parameter("fade_color", color)
	material.set_shader_parameter("opening", reveal)
	material.set_shader_parameter("color_fade", shape == "color")
	material.set_shader_parameter("half_mask", shape != "mario")
	material.set_shader_parameter("minimum_radius", 16.0 if shape == "bowser" else 0.0)
	_set_progress(0.0)

func step() -> void:
	if not active:
		return
	frame += 1
	_set_progress(clampf(float(frame) / maxf(duration - 1, 1), 0.0, 1.0))
	if frame >= duration:
		active = false
		if opening:
			rect.hide()
		completed.emit()

func wait_ticks(ticks: int) -> void:
	start("color", ticks, Color.WHITE, true)
	rect.hide()
	await completed

func _render_progress(fraction: float) -> void:
	if not active:
		return
	var tick := lerpf(maxi(frame - 1, 0), frame, clampf(fraction, 0.0, 1.0)) if interpolate else float(frame)
	_set_progress(clampf(tick / maxf(duration - 1, 1), 0.0, 1.0))

func _set_progress(progress: float) -> void:
	if is_equal_approx(_rendered_progress, progress):
		return
	_rendered_progress = progress
	rect.material.set_shader_parameter("progress", progress)

func _process(_delta: float) -> void:
	if not active or frame == 0:
		return
	var fraction := (_accumulator + Engine.get_physics_interpolation_fraction() / Engine.physics_ticks_per_second) / LibSM64.tick_delta_time
	_render_progress(fraction)

func _physics_process(delta: float) -> void:
	if not active:
		return
	_accumulator += delta
	while _accumulator >= LibSM64.tick_delta_time:
		_accumulator -= LibSM64.tick_delta_time
		step()
