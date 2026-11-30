@tool
extends Resource
## Configure this resource in the Inspector, then save it to apply in the game.
@export_group("Connection")
## Paste the exact Discord application ID as text; numeric Inspector fields can round it.
## Empty or "0" leaves Discord disconnected.
@export var application_id := ""
@export var editor_enabled := false
@export var game_enabled := true
@export_range(2.0, 60.0) var update_interval := 5.0
@export var show_elapsed_time := true
@export_group("Editor")
@export var editor_details := "Developing SuperGodot64"
@export var editor_state := "Editing"
@export var show_editor_scene := true
@export_group("Game")
@export var game_details := "Playing SuperGodot64"
@export var game_state := "Exploring"
@export var show_game_scene := true
@export_group("Android Companion")
@export var android_activity_title := "Super Godot 64"
@export_group("Images")
## Asset keys uploaded to your Discord application's Rich Presence art assets.
@export var large_image := ""
@export var large_image_text := "SuperGodot64"
@export var small_image := ""
@export var small_image_text := ""

@export_group("Scene Presence")
@export var automatic_scene_images := true
## Scene filename without .tscn -> uploaded Discord asset key.
@export var scene_images: Dictionary[String, String] = {
	"bob_omb_battlefield": "bob_omb_battlefield",
	"castle_courtyard": "eternal_luigi_place",
	"castle_courtyard_course": "eternal_luigi_place",
	"file_select": "file_select_dc",
	"peach_castle": "peach_castle_dc",
	"peachcastle": "peach_castle_dc",
	"new_game_intro": "peach_castle_dc",
	"castle_interior": "peach_interior_1f_dc",
	"title_screen": "mario_head",
	"game_over": "mario_head",
	"intro_logo": "title_screen",
	"logo": "title_screen",
}
@export var scene_titles: Dictionary[String, String] = {
	"bob_omb_battlefield": "Bob-omb Battlefield",
	"castle_courtyard": "Castle Courtyard",
	"castle_courtyard_course": "Castle Courtyard",
	"file_select": "File Select",
	"peach_castle": "Peach's Castle Grounds",
	"peachcastle": "Peach's Castle Grounds",
	"new_game_intro": "Peach's Castle Grounds",
	"castle_interior": "Peach's Castle — First Floor",
	"title_screen": "Mario Head",
	"game_over": "Game Over",
	"intro_logo": "Title Screen",
	"logo": "Title Screen",
}
