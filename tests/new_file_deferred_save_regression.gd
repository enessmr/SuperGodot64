extends Node3D

var checks: int = 0
var failures: int = 0

func _ready() -> void:
	_run.call_deferred()

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)

func _run() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		push_error("Use isolated XDG_DATA_HOME under /tmp.")
		get_tree().quit(1)
		return
	SaveManager.delete_file("d")
	check(SaveManager.select_file("d"), "new slot can be selected")
	check(not SaveManager.file_exists("d") and SaveManager.selected_new_game, "selection creates no disk file")
	check(SaveManager.stage_star_collected("d", 1, 1, 42), "new slot progress stages in memory")
	check(not SaveManager.file_exists("d"), "staged progress waits for explicit confirmation")
	check(SaveManager.commit_pending_save(), "explicit progress commit succeeds")
	check(SaveManager.file_exists("d") and SaveManager.has_save_data("d"), "confirmed save creates populated file")
	check(not SaveManager.selected_new_game, "successful commit ends new-game state")
	SaveManager.delete_file("d")
	SaveManager.select_file("d")
	check(SaveManager.ensure_save_file("d") and not SaveManager.file_exists("d"), "initializing an unused slot creates no placeholder")
	check(SaveManager.unlock_cannon(1), "cannon unlock stages in session")
	check(not SaveManager.file_exists("d"), "cannon dialog does not write EEPROM")
	check(SaveManager.unlock_cap(0) and SaveManager.cap_enabled(0), "cap switch activates immediately in session")
	check(not SaveManager.file_exists("d"), "cap activation waits for save response")
	check(SaveManager.commit_pending_save(), "cap switch Yes saves zero-star file")
	check(SaveManager.has_save_data("d") and SaveManager.load_file("d").stars == 0, "zero-star cap progress counts as an existing file")
	check(SaveManager.select_file("d") and not SaveManager.selected_new_game, "saved zero-star game skips new-game intro")
	check(SaveManager.cap_enabled(0) and SaveManager.is_cannon_unlocked(1), "zero-star file restores cap and cannon")
	check(SaveManager.erase_save("d") and not SaveManager.file_exists("d"), "erasing removes disk file")
	check(SaveManager.select_file("d") and SaveManager.selected_new_game, "erased slot begins a new intro")
	print("Deferred saves: %d checks, %d failures" % [checks, failures])
	get_tree().quit(1 if failures else 0)
