extends FileDialog

signal rom_loaded

var _file_access_web: FileAccessWeb
var _android_picker: Object
@onready var correct := get_node_or_null("/root/Main/Frame/ScreenCenter/RomContent/RomInfo") as Label

func _ready() -> void:
	hide()
	if OS.get_name() == "Android":
		if Engine.has_singleton("GodotFilePicker"):
			_android_picker = Engine.get_singleton("GodotFilePicker")
			_android_picker.file_picked.connect(_on_android_file_picked)


func pick_rom() -> void:
	if OS.get_name() == "Web":
		_file_access_web = FileAccessWeb.new()
		_file_access_web.loaded.connect(_on_file_access_web_loaded)
		_file_access_web.open(".n64, .z64")
	elif OS.get_name() == "Android":
		if not is_instance_valid(_android_picker):
			push_error("AndroidFilePicker singleton is unavailable; cannot select a ROM.")
			return
		# AndroidFilePicker exposes the GodotFilePicker singleton. Its result is
		# a temporary local copy of the chosen document.
		_android_picker.openFilePicker("*/*")
	else:
		popup_centered_ratio(0.7)

func _on_android_file_picked(temp_path: String, _mime_type: String) -> void:
	_load_selected_rom(temp_path, true)


func _on_file_selected(path: String) -> void:
	_load_selected_rom(path)


func _load_selected_rom(path: String, temporary := false) -> void:
	var valid := LibSM64Global.load_rom_file(path)
	var cached := valid and SaveManager.set_rom_from_picker(path)
	if temporary and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	if not cached:
		if correct:
			correct.text = "Your ROM is wrong. This game accepts SM64 US ROMs, not Japan or any other regions."
		else:
			%InvalidRomDialog.popup_centered()
		return
	rom_loaded.emit()
	if CustomGlobals.TitleWindow:
		if correct:
			correct.text = "ROM loading successful! Switching to the logo..."
		await get_tree().create_timer(1.0).timeout
		get_tree().change_scene_to_packed(preload("res://models/Nintendo 64 - Super Mario 64 - Miscellaneous - Logo/Logo/intro_logo.tscn"))

func _on_file_access_web_loaded(_file_name: String, _type: String, base64_data: String) -> void:
	if LibSM64Global.load_rom_from_base64_string(base64_data):
		rom_loaded.emit()
	else:
		if correct:
			correct.text = "Your ROM is wrong. This game accepts SM64 US ROMs, not Japan or any other regions."
		else:
			%InvalidRomDialog.popup_centered()
