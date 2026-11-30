extends Node

var failures := 0

func check(value: bool, message: String) -> void:
	if not value:
		failures += 1
		push_error(message)

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		push_error("Run with an isolated XDG_DATA_HOME under /tmp.")
		get_tree().quit(1)
		return
	SaveManager.delete_file("a")
	SaveManager.delete_file("b")
	check(SaveManager.select_file("a"), "select empty slot A")
	CustomGlobals.select_character(CustomGlobals.Character.LUIGI)
	check(SaveManager.file_exists("a") and SaveManager.selected_new_game, "Luigi choice persists without starting progress")
	check(not SaveManager.has_save_data("a"), "character only does not start a saved game")
	check(SaveManager.select_file("b") and CustomGlobals.selected_character == CustomGlobals.Character.MARIO, "empty slot B starts as Mario")
	check(SaveManager.select_file("a") and CustomGlobals.selected_character == CustomGlobals.Character.LUIGI, "slot A reloads Luigi")
	check(SaveManager.stage_star_collected("a", 1, 1, 10), "star progress stages")
	CustomGlobals.select_character(CustomGlobals.Character.MARIO)
	check(not SaveManager.has_save_data("a"), "character switch does not commit pending star")
	SaveManager.discard_pending_save()
	check(CustomGlobals.selected_character == CustomGlobals.Character.MARIO and int(SaveManager.active_save.get("selected_character", -1)) == CustomGlobals.Character.MARIO, "discarding star keeps the character choice")
	check(SaveManager.select_file("a") and CustomGlobals.selected_character == CustomGlobals.Character.MARIO, "Mario choice survives reload")
	SaveManager.save_file("b", {"empty": false, "stars": 3, "coins": 0, "lives": 4, "course_stars": {}})
	check(SaveManager.select_file("b") and CustomGlobals.selected_character == CustomGlobals.Character.MARIO, "legacy save defaults to Mario")
	SaveManager.delete_file("a")
	SaveManager.delete_file("b")
	print("Character choice save: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
