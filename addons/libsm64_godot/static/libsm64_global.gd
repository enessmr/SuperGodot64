class_name LibSM64Global
extends Object
## A helper class for managing the global state of the [code]libsm64[/code] library.
##
## Provides functionality to load and initialize the Super Mario 64 ROM file,
## manage the global state of the library, and handle Mario's texture.


## The SHA256 hash of the expected ROM file. [method load_rom_file] will fail if the hash of the loaded ROM file does not match this value.
## The expected ROM file is the US version of Super Mario 64.
## The hash can be calculated using the following command, for example:
## [code]sha256sum "Super Mario 64 (USA).z64"[/code]
const ROM_FILE_SHA256 := "17ce077343c6133f8c9f2d6d6d9a4ab62c8cd2aa57c40aea1f490b4c8bb21d91"

## The SHA256 hash of the base64 encoded string of the expected ROM file. [method load_rom_from_base64_string] will fail if the base64 encoded string of the loaded ROM file does not match this value.
## The expected ROM file is the US version of Super Mario 64.
## This is used when loading the ROM file in the Web export.
const ROM_BASE64_ENCODED_SHA256 := "4a07a7862d48234293aa2c47f1feb4672671c3ffa825f0fa2970b9c14bc75348"

## The loaded ROM file.
## The ROM file should be loaded using [method load_rom_file] or [method load_rom_from_base64_string] before calling [method init].
static var rom: PackedByteArray

## Mario's texture resource. This texture is created when [method init] is called sucessfully. [LibSM64Mario] will automatically use this texture.
static var mario_texture: ImageTexture
static var mario_metal_wing_texture: ImageTexture

static var _audio_init_once := false


## Initializes the global state and the audio systems of the library (ROM file should be loaded before calling this function).
## Returns [code]true[/code] if the global state was initialized successfully.
static func init() -> bool:
	if rom.is_empty():
		push_error("ROM not loaded")
		return false

	var mario_image := LibSM64.global_init(rom)
	var luigi_textures := [
		"custom_luigi_logo.rgba16.png",
		"custom_luigi_logo_blend.rgba16.png",
		"custom_luigi_cap.rgba16.png",
		"custom_luigi_sideburn.rgba16.png",
		"custom_luigi_sideburn_add.rgba16.png",
		"custom_luigi_skin.rgba16.png",
		"custom_luigi_mustache.rgba16.png",
	]
	for index in luigi_textures.size():
		var image : Image = load("res://assets/characters/coopdx_luigi/fast3d/" + luigi_textures[index]).get_image()
		# Coop Deluxe combines these white masks with the current player-part
		# light color. Our single-texture atlas cannot reproduce that two-texture
		# combiner, so bake the matching cap/skin colors into those atlas cells.
		match index:
			1: # L blend: dark pixels form the letter; white is its patch.
				var cap_green := Color8(0, 255, 0)
				for y in image.get_height():
					for x in image.get_width():
						var pixel := image.get_pixel(x, y)
						var white_amount := pixel.r
						image.set_pixel(x, y, Color(
							lerpf(cap_green.r, 1.0, white_amount),
							lerpf(cap_green.g, 1.0, white_amount),
							lerpf(cap_green.b, 1.0, white_amount), pixel.a))
			2: # Cap underneath the white emblem.
				_colorize_white_mask(image, Color8(0, 255, 0))
			5: # Skin underneath the dark sideburn.
				_colorize_white_mask(image, Color8(254, 193, 121))
		image.convert(mario_image.get_format())
		# The source UVs extend outside 0..31. Center the image in its slot,
		# then fill every surrounding pixel from its nearest edge or corner.
		# This preserves those UVs while giving them texture-extend sampling.
		var slot_x := (index + 11) * 64
		for y in 64:
			for x in 64:
				mario_image.set_pixel(slot_x + x, y, image.get_pixel(
					clampi(x - 16, 0, image.get_width() - 1),
					clampi(y - 16, 0, image.get_height() - 1)))
	mario_texture = ImageTexture.create_from_image(mario_image)
	# The atlas uses 64-pixel cells; the two wing images
	# occupy 32x64 pixels in slots 9 and 10. Keep all body textures intact.
	var metal_wing_image := mario_image.duplicate() as Image
	var wing := preload("res://addons/libsm64_godot/libsm64_mario/textures/mario_metal_wing_unused.rgba16.png").get_image()
	var tip := preload("res://addons/libsm64_godot/libsm64_mario/textures/mario_metal_wing_tip_unused.rgba16.png").get_image()
	wing.convert(metal_wing_image.get_format())
	tip.convert(metal_wing_image.get_format())
	metal_wing_image.blit_rect(wing, Rect2i(0, 0, 32, 64), Vector2i(9 * 64, 0))
	metal_wing_image.blit_rect(tip, Rect2i(0, 0, 32, 64), Vector2i(10 * 64, 0))
	mario_metal_wing_texture = ImageTexture.create_from_image(metal_wing_image)

	# Don't initialize audio more than once (it causes a memory leak)
	if not _audio_init_once:
		_audio_init_once = true
		LibSM64.audio_init(rom)

	return true


static func _colorize_white_mask(image: Image, color: Color) -> void:
	for y in image.get_height():
		for x in image.get_width():
			var alpha := image.get_pixel(x, y).a
			image.set_pixel(x, y, Color(color.r, color.g, color.b, alpha))


## Terminates the global state of the library.
static func terminate() -> void:
	# Audio survives global_terminate so it can be reused without reallocating.
	# Discard the previous scene's music queue and SFX banks before its
	# gameplay state (and any cameraToObject pointers they reference) goes.
	if _audio_init_once:
		LibSM64.stop_all_music()
		if LibSM64.has_method("audio_scene_reset"):
			LibSM64.audio_scene_reset()
	LibSM64.global_terminate()
	mario_texture = null
	mario_metal_wing_texture = null


## Loads the ROM file from the given path.
## If [param skip_checksum_validation] is [code]true[/code], the checksum validation will be skipped ([b]Warning[/b]: invalid ROM files will cause the library to crash).
## Returns [code]true[/code] if the ROM file was loaded successfully.
static func load_rom_file(rom_path: String, skip_checksum_validation := false) -> bool:
	if not FileAccess.file_exists(rom_path):
		push_error("ROM file not found")
		return false

	if not skip_checksum_validation:
		var rom_file_sha256 := FileAccess.get_sha256(rom_path)
		if rom_file_sha256 != ROM_FILE_SHA256:
			push_error("ROM file's SHA256 mismatch, expected: ", ROM_FILE_SHA256, " recieved: ", rom_file_sha256)
			return false

	rom = FileAccess.get_file_as_bytes(rom_path)
	if rom.is_empty():
		push_error("Failed to read ROM file, error: ", FileAccess.get_open_error())
		return false

	return true


## Loads the ROM file from the given base64 string. Useful for loading the ROM file in the Web export
## If [param skip_checksum_validation] is [code]true[/code], the checksum validation will be skipped ([b]Warning[/b]: invalid ROM files will cause the library to crash).
## Returns [code]true[/code] if the ROM file was loaded successfully.
static func load_rom_from_base64_string(rom_base64: String, skip_checksum_validation := false) -> bool:
	if not skip_checksum_validation:
		var rom_base64_sha256 := rom_base64.sha256_text()
		if rom_base64_sha256 != ROM_BASE64_ENCODED_SHA256:
			push_error("Base64 encoded ROM's SHA256 mismatch, expected: ", ROM_BASE64_ENCODED_SHA256, " recieved: ", rom_base64_sha256)
			return false

	rom = Marshalls.base64_to_raw(rom_base64)
	if rom.is_empty():
		push_error("Failed to decode base64 encoded ROM")
		return false

	return true
