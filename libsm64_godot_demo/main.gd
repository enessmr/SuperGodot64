
extends Control

var _text_backing: ColorRect

func _ready() -> void:
	CustomGlobals.TitleWindow = false
	_text_backing = ColorRect.new()
	_text_backing.name = "TextBacking"
	_text_backing.color = Color(0.008, 0.018, 0.075, 0.09)
	_text_backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	$Frame.add_child(_text_backing)
	$Frame.move_child(_text_backing, 0)
	_layout_rom_panel()
	get_viewport().size_changed.connect(_layout_rom_panel)
	if SaveManager.has_cached_rom() and LibSM64Global.load_rom_file(SaveManager.get_rom_path()):
		call_deferred("_switch_to_intro_logo")


func _layout_rom_panel() -> void:
	var viewport_size := get_viewport().get_visible_rect().size
	var width := minf(680.0, viewport_size.x * 0.72)
	%RomContent.custom_minimum_size.x = width
	%RomLogo.custom_minimum_size = Vector2(width, minf(width * 0.28, viewport_size.y * 0.26))
	var small_screen := viewport_size.x < 700.0
	$Frame/ScreenCenter/RomContent/Heading.add_theme_font_size_override("font_size", 20 if small_screen else 32)
	$Frame/ScreenCenter/RomContent/Instructions.add_theme_font_size_override("font_size", 18 if small_screen else 32)
	%ChooseRomButton.add_theme_font_size_override("font_size", 20 if small_screen else 24)


func _process(_delta: float) -> void:
	var heading: Label = $Frame/ScreenCenter/RomContent/Heading
	var instructions: Label = $Frame/ScreenCenter/RomContent/Instructions
	var text_rect := heading.get_global_rect().merge(instructions.get_global_rect())
	_text_backing.position = text_rect.position - $Frame.global_position - Vector2(12, 6)
	_text_backing.size = text_rect.size + Vector2(24, 12)


func return_to_menu() -> void:
	%LevelContainer.get_child(0).queue_free()
	show()


func load_level(scene: PackedScene) -> void:
	hide()
	%LevelContainer.add_child(scene.instantiate())


func _on_pick_rom_button_pressed() -> void:
	%RomPickerDialog.show()
	%RomPickerDialog.pick_rom()


func _on_rom_loaded() -> void:
	%RomStatus.text = "ROM ready. Starting game..."
	%RomStatus.show()
	%ChooseRomButton.disabled = true
	call_deferred("_switch_to_intro_logo")


func _switch_to_intro_logo() -> void:
	get_tree().change_scene_to_packed(preload("res://models/Nintendo 64 - Super Mario 64 - Miscellaneous - Logo/Logo/intro_logo.tscn"))


func _on_initial_scenario_button_pressed() -> void:
	load_level(preload(
		"res://libsm64_godot_demo/demo_scenes/initial_scenario/initial_scenario.tscn"
	))


func _on_many_marios_button_pressed():
	load_level(preload(
		"res://libsm64_godot_demo/demo_scenes/many_marios/many_marios.tscn"
	))


func _on_flying_range_button_pressed() -> void:
	load_level(preload(
		"res://libsm64_godot_demo/demo_scenes/flying_range/flying_range.tscn"
	))


func _on_bob_omb_battlefield_button_pressed():
	load_level(preload(
		"res://libsm64_godot_demo/demo_scenes/bob_omb_battlefield/bob_omb_battlefield.tscn"
	))
