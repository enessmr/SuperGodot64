extends Node

var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _ready() -> void:
	if not ProjectSettings.globalize_path("user://").begins_with("/tmp/"):
		get_tree().quit(1)
		return
	var ordinary := SaveManager.empty_record()
	ordinary["empty"] = false
	SaveManager.save_file("a", ordinary)
	var permanent := ordinary.duplicate(true)
	permanent["no_hat"] = true
	permanent["force_no_hat_on_reload"] = true
	SaveManager.save_file("d", permanent)
	SaveManager.select_file("d")
	check(SaveManager.no_hat(), "File D loads without a hat")
	check(SaveManager.set_no_hat(false) and not SaveManager.no_hat(), "Toad can return the hat for this session")
	SaveManager.select_file("a")
	check(not SaveManager.no_hat(), "ordinary save is unaffected")
	SaveManager.select_file("d")
	check(SaveManager.no_hat(), "File D loses the hat again on reload")
	SaveManager.set_no_hat(false)
	SaveManager._pending_save = true
	SaveManager.discard_pending_save()
	check(SaveManager.no_hat(), "discarding pending progress also restores lost hat")
	print("No-hat reload: %d failures" % failures)
	get_tree().quit(1 if failures else 0)
