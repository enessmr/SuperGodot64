extends Node

var active_slot := "a"
var active_save: Dictionary = {}
var _pending_save := false
var selected_new_game := false
signal save_selected
signal save_committed

const SAVE_DIR := "user://saves/"
const ROM_PATH := SAVE_DIR + "resource.z64"

const SAVE_PATHS := {
	"a": SAVE_DIR + "save_a.dat",
	"b": SAVE_DIR + "save_b.dat",
	"c": SAVE_DIR + "save_c.dat",
	"d": SAVE_DIR + "save_d.dat"
}


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)


# ============================================================
# ROM
# ============================================================

func has_cached_rom() -> bool:
	return FileAccess.file_exists(ROM_PATH)


func get_rom_path() -> String:
	return ROM_PATH


func get_rom_data() -> PackedByteArray:
	if not has_cached_rom():
		return PackedByteArray()

	var file := FileAccess.open(ROM_PATH, FileAccess.READ)

	if file == null:
		push_error("SaveManager: Failed to open cached ROM.")
		return PackedByteArray()

	return file.get_buffer(file.get_length())


func set_rom_from_picker(source_path: String) -> bool:
	if source_path.is_empty():
		return false

	var source := FileAccess.open(source_path, FileAccess.READ)

	if source == null:
		push_error("SaveManager: Could not open selected ROM: " + source_path)
		return false

	var rom_data := source.get_buffer(source.get_length())
	source.close()

	if rom_data.is_empty():
		push_error("SaveManager: Selected ROM is empty.")
		return false

	var destination := FileAccess.open(ROM_PATH, FileAccess.WRITE)

	if destination == null:
		push_error("SaveManager: Could not create cached ROM.")
		return false

	destination.store_buffer(rom_data)
	destination.close()

	print("SaveManager: Cached ROM at ", ROM_PATH)

	return true


# ============================================================
# SAVE FILES
# ============================================================

func is_valid_slot(slot: String) -> bool:
	return SAVE_PATHS.has(slot.to_lower())


func get_save_path(slot: String) -> String:
	slot = slot.to_lower()

	if not is_valid_slot(slot):
		return ""

	return SAVE_PATHS[slot]


func file_exists(slot: String) -> bool:
	var path := get_save_path(slot)

	if path.is_empty():
		return false

	return FileAccess.file_exists(path)


func save_file(slot: String, data: Variant) -> bool:
	var path := get_save_path(slot)

	if path.is_empty():
		push_error("SaveManager: Invalid save slot: " + slot)
		return false

	var file := FileAccess.open(path, FileAccess.WRITE)

	if file == null:
		push_error("SaveManager: Could not open save file for writing: " + path)
		return false

	file.store_var(data)
	file.close()

	print("SaveManager: Saved File ", slot.to_upper())

	return true


func load_file(slot: String) -> Variant:
	var path := get_save_path(slot)

	if path.is_empty():
		push_error("SaveManager: Invalid save slot: " + slot)
		return null

	if not FileAccess.file_exists(path):
		return null

	var file := FileAccess.open(path, FileAccess.READ)

	if file == null:
		push_error("SaveManager: Could not open save file: " + path)
		return null

	var data: Variant = file.get_var()
	file.close()

	return data


func empty_record() -> Dictionary:
	return {"empty": true, "stars": 0, "coins": 0, "lives": 4, "course_stars": {}, "castle_welcome_seen": false, "no_hat": false, "selected_character": CustomGlobals.Character.MARIO}

func _record_or_empty(slot: String) -> Dictionary:
	var data: Variant = load_file(slot)
	var record: Dictionary = data.duplicate(true) if data is Dictionary else empty_record()
	if bool(record.get("force_no_hat_on_reload", false)):
		record["no_hat"] = true
	return record

func ensure_save_file(slot: String) -> bool:
	slot = slot.to_lower()

	if not is_valid_slot(slot):
		push_error("SaveManager: Invalid save slot: " + slot)
		return false

	# Progress stays in memory until accepted. A character choice may have
	# created an empty record without marking the slot as a started game.
	return true


func delete_file(slot: String) -> bool:
	var path := get_save_path(slot)

	if path.is_empty():
		push_error("SaveManager: Invalid save slot: " + slot)
		return false
	var luigi_coins_path := SAVE_DIR + "luigi_coins_%s.dat" % slot.to_lower()
	if FileAccess.file_exists(luigi_coins_path):
		DirAccess.remove_absolute(luigi_coins_path)

	if not FileAccess.file_exists(path):
		return true

	var error := DirAccess.remove_absolute(path)

	if error != OK:
		push_error("SaveManager: Failed to delete " + path)
		return false

	print("SaveManager: Deleted File ", slot.to_upper())

	return true


# ============================================================
# STAR PROGRESS
# ============================================================

func is_star_collected(slot: String, course: int, star_id: int) -> bool:
	var data = active_save if slot.to_lower() == active_slot else load_file(slot)

	if data == null or not data.has("course_stars"):
		return false

	var collected: Array = data["course_stars"].get(course, [])

	return collected.has(star_id)


func set_star_collected(slot: String, course: int, star_id: int) -> bool:
	slot = slot.to_lower()
	if slot != active_slot:
		if not is_valid_slot(slot):
			return false
		var saved: Variant = _record_or_empty(slot)
		if not saved is Dictionary:
			return false
		_apply_star_to_data(saved, course, star_id)
		return save_file(slot, saved)
	if not _stage_star_collected(slot, course, star_id):
		return false
	return commit_pending_save()

func _stage_star_collected(slot: String, course: int, star_id: int) -> bool:
	slot = slot.to_lower()
	if not is_valid_slot(slot):
		return false
	var data = active_save if slot == active_slot and not active_save.is_empty() else _record_or_empty(slot)

	if not data is Dictionary:
		return false

	if not data.has("course_stars"):
		data["course_stars"] = {}

	_apply_star_to_data(data, course, star_id)
	active_save = data.duplicate(true)
	_pending_save = true
	return true

func _apply_star_to_data(data: Dictionary, course: int, star_id: int) -> void:
	if not data.has("course_stars"):
		data["course_stars"] = {}
	var collected: Array = data["course_stars"].get(course, [])
	var is_new := not collected.has(star_id)
	if is_new:
		collected.append(star_id)
	data["course_stars"][course] = collected
	var total := 0
	for course_list in data["course_stars"].values():
		total += course_list.size()
	data["stars"] = maxi(total, int(data.get("stars", 0)) + (1 if is_new else 0))
	data["empty"] = false

func stage_star_collected(slot: String, course: int, star_id: int, coin_score: int) -> bool:
	if not _stage_star_collected(slot, course, star_id):
		return false
	# Keep a saved lifetime coin total separate from the current course counter.
	# The pending save is discarded if the player chooses not to save the star.
	active_save["coins"] = maxi(0, int(active_save.get("coins", 0))) + maxi(0, coin_score)
	var scores: Dictionary = active_save.get("course_coin_scores", {})
	var score := clampi(coin_score, 0, 255)
	if score > int(scores.get(course, 0)):
		scores[course] = score
		active_save["course_coin_scores"] = scores
	return true

func commit_pending_save() -> bool:
	if not _pending_save:
		return true
	# Mark a new game as started only after the player accepts a progress save.
	if selected_new_game:
		active_save["empty"] = false
	var previous: Variant = load_file(active_slot)
	# A confirmed save also consumes the first-entry Bowser greeting.
	# Persist it with this write, and change the session only after success.
	var welcome_was_seen: bool = bool(active_save.get("castle_welcome_seen", false))
	active_save["castle_welcome_seen"] = true
	if not save_file(active_slot, active_save):
		active_save["castle_welcome_seen"] = welcome_was_seen
		return false
	CustomGlobals.castle_welcome_pending = false
	selected_new_game = false
	for course in range(1, 16):
		var old_score := int(previous.get("course_coin_scores", {}).get(course, 0)) if previous is Dictionary else 0
		if int(active_save.get("course_coin_scores", {}).get(course, 0)) > old_score:
			_touch_score_age(active_slot, course)
	_save_score_ages()
	_pending_save = false
	save_committed.emit()
	return true

func discard_pending_save() -> void:
	if not _pending_save:
		return
	active_save = _record_or_empty(active_slot)
	_pending_save = false

# Load progress into the session. Opening an empty file creates a new game.
func select_file(slot: String) -> bool:
	slot = slot.to_lower()
	if not is_valid_slot(slot):
		return false
	selected_new_game = not has_save_data(slot)
	active_slot = slot
	active_save = _record_or_empty(slot)
	_pending_save = false
	var saved_character := int(active_save.get("selected_character", CustomGlobals.Character.MARIO))
	if saved_character != CustomGlobals.Character.LUIGI:
		saved_character = CustomGlobals.Character.MARIO
	CustomGlobals.select_character(saved_character, false)
	save_selected.emit()
	return true

func set_selected_character(character: int) -> bool:
	if character != CustomGlobals.Character.MARIO and character != CustomGlobals.Character.LUIGI:
		return false
	if active_save.is_empty():
		return true
	# Write only the committed record so a pending star save stays pending.
	var committed := _record_or_empty(active_slot)
	committed["selected_character"] = character
	if not save_file(active_slot, committed):
		return false
	active_save["selected_character"] = character
	return true

func apply_to_mario(mario: LibSM64Mario) -> void:
	if active_save.is_empty():
		return
	# numLives is initialized by init_mario_from_save_file once per game.
	# Course loading restores progress without replacing session lives.
	mario.load_star_count(int(active_save.get("stars", 0)))
	mario.coin_count = 0
	mario.lives_changed.emit()
	mario.coins_changed.emit()

signal no_hat_changed(lost: bool)

func no_hat() -> bool:
	return bool(active_save.get("no_hat", false))

func set_no_hat(lost: bool) -> bool:
	if no_hat() == lost:
		return true
	var previous := no_hat()
	active_save["no_hat"] = lost
	if file_exists(active_slot) and not _pending_save and not save_file(active_slot, active_save):
		active_save["no_hat"] = previous
		return false
	no_hat_changed.emit(lost)
	return true

# Decomp save flags: Wing, Metal, Vanish, plus per-course cannon access.
signal cap_switch_changed(kind: int)
signal cannon_unlocked(course: int)

func cap_enabled(kind: int) -> bool:
	return (int(active_save.get("cap_switches", 0)) & (1 << kind)) != 0

func yoshi_interacted() -> bool:
	return bool(active_save.get("yoshi_interacted", false))

func yoshi_ride_unlocked() -> bool:
	return yoshi_ride_requirements_met()

func yoshi_ride_requirements_met() -> bool:
	# 120 original stars plus the planned 18 Purple Coin stars. The two
	# Purple Coin missions currently playable are also checked explicitly.
	return int(active_save.get("stars", 0)) >= 138 \
		and int(active_save.get("coins", 0)) >= 100 \
		and (int(active_save.get("cap_switches", 0)) & 0b111) == 0b111 \
		and is_star_collected(active_slot, 1, 8) \
		and is_star_collected(active_slot, 21, 2)

func mark_yoshi_interacted() -> bool:
	if yoshi_interacted():
		return true
	return _stage_unlock("yoshi_interacted", true) and commit_pending_save()

func bowser_defeated(index: int) -> bool:
	return index in active_save.get("bowser_defeats", [])

func mark_bowser_defeated(index: int) -> bool:
	if index < 1 or index > 3:
		return false
	if bowser_defeated(index):
		return true
	var defeats: Array = active_save.get("bowser_defeats", []).duplicate()
	defeats.append(index)
	return _stage_unlock("bowser_defeats", defeats) and commit_pending_save()

func purple_switch_entry_unlocked() -> bool:
	return int(active_save.get("stars", 0)) >= 120 \
		and yoshi_interacted() \
		and bowser_defeated(1) and bowser_defeated(2) and bowser_defeated(3)

func purple_switch_enabled() -> bool:
	return bool(active_save.get("purple_switch_enabled", false))

func enable_purple_switch() -> bool:
	if purple_switch_enabled():
		return true
	return _stage_unlock("purple_switch_enabled", true) and commit_pending_save()

func unlock_cap(kind: int) -> bool:
	if kind < 0 or kind > 2:
		return false
	if not _stage_unlock("cap_switches", int(active_save.get("cap_switches", 0)) | (1 << kind)):
		return false
	cap_switch_changed.emit(kind)
	return true

func is_cannon_unlocked(course: int) -> bool:
	return course in active_save.get("cannons", [])

func unlock_cannon(course: int) -> bool:
	var courses: Array = active_save.get("cannons", []).duplicate()
	if course not in courses:
		courses.append(course)
	if not _stage_unlock("cannons", courses):
		return false
	cannon_unlocked.emit(course)
	return true

func _stage_unlock(key: String, value: Variant) -> bool:
	if not is_valid_slot(active_slot):
		return false
	var data: Variant = active_save.duplicate(true) if not active_save.is_empty() else _record_or_empty(active_slot)
	if not data is Dictionary:
		return false
	data[key] = value
	data["empty"] = false
	# save_file_set_flags / save_file_set_cannon_unlocked modify RAM. A star
	# save or the cap-switch Yes response flushes that buffer to disk.
	active_save = data.duplicate(true)
	_pending_save = true
	return true



# Per-course coin records shown by the native act selector.
func get_course_coin_score(slot: String, course: int) -> int:
	var data: Variant = active_save if slot.to_lower() == active_slot else load_file(slot)
	if not data is Dictionary:
		return 0
	return clampi(int(data.get("course_coin_scores", {}).get(course, 0)), 0, 255)

func record_course_coin_score(slot: String, course: int, score: int) -> void:
	score = clampi(score, 0, 255)
	if score <= get_course_coin_score(slot, course) or not is_valid_slot(slot):
		return
	var data: Dictionary = _record_or_empty(slot)
	if not data.has("course_coin_scores"):
		data["course_coin_scores"] = {}
	data["course_coin_scores"][course] = score
	if save_file(slot, data):
		_touch_score_age(slot.to_lower(), course)
		_save_score_ages()
		if slot.to_lower() == active_slot:
			active_save = data

# File-select operations use committed records, never the selected game's
# pending star-save buffer. A physically present empty slot is not a save.
func has_save_data(slot: String) -> bool:
	var data: Variant = load_file(slot)
	return data is Dictionary and not bool(data.get("empty", false))

func copy_file(source: String, destination: String) -> bool:
	source = source.to_lower()
	destination = destination.to_lower()
	if not is_valid_slot(source) or not is_valid_slot(destination) or source == destination:
		return false
	if not has_save_data(source) or has_save_data(destination):
		return false
	var data: Dictionary = load_file(source).duplicate(true)
	if not save_file(destination, data):
		return false
	_touch_high_score_ages(destination)
	if destination == active_slot:
		active_save = data.duplicate(true)
		_pending_save = false
		CustomGlobals.select_character(
			CustomGlobals.Character.LUIGI if int(data.get("selected_character", 0)) == CustomGlobals.Character.LUIGI else CustomGlobals.Character.MARIO,
			false)
	return true

func erase_save(slot: String) -> bool:
	slot = slot.to_lower()
	if not is_valid_slot(slot) or not has_save_data(slot):
		return false
	var empty := empty_record()
	if not delete_file(slot):
		return false
	_touch_high_score_ages(slot)
	if slot == active_slot:
		active_save = empty.duplicate(true)
		selected_new_game = true
		_pending_save = false
		CustomGlobals.select_character(CustomGlobals.Character.MARIO, false)
	return true

const SCORE_AGES_PATH := SAVE_DIR + "menu_coin_score_ages.dat"
var _coin_score_ages: Dictionary = {}
var _ages_loaded := false

func _load_score_ages() -> void:
	if _ages_loaded:
		return
	_ages_loaded = true
	if FileAccess.file_exists(SCORE_AGES_PATH):
		var file := FileAccess.open(SCORE_AGES_PATH, FileAccess.READ)
		if file != null:
			var data: Variant = file.get_var()
			if data is Dictionary:
				_coin_score_ages = data

func _score_ages(course: int) -> Array:
	_load_score_ages()
	if not _coin_score_ages.has(course):
		# wipe_main_menu_data: A oldest, then B, C, D.
		_coin_score_ages[course] = [3, 2, 1, 0]
	return _coin_score_ages[course]

func _touch_score_age(slot: String, course: int) -> void:
	var index := ["a", "b", "c", "d"].find(slot)
	if index < 0:
		return
	var ages := _score_ages(course)
	var age: int = ages[index]
	for i in 4:
		if ages[i] < age:
			ages[i] += 1
	ages[index] = 0

func _save_score_ages() -> void:
	var file := FileAccess.open(SCORE_AGES_PATH, FileAccess.WRITE)
	if file != null:
		file.store_var(_coin_score_ages)

func _touch_high_score_ages(slot: String) -> void:
	for course in range(1, 16):
		_touch_score_age(slot, course)
	_save_score_ages()

func get_max_coin_score(course: int) -> Dictionary:
	var best := {"score": 0, "slot": ""}
	var best_score := -1
	var best_age := -1
	var ages := _score_ages(course)
	for index in 4:
		var slot: String = ["a", "b", "c", "d"][index]
		var data: Variant = load_file(slot)
		if not data is Dictionary or data.get("empty", false):
			continue
		# save_file_get_max_coin_score ignores courses without any star flags.
		if data.get("course_stars", {}).get(course, []).is_empty():
			continue
		var score := clampi(int(data.get("course_coin_scores", {}).get(course, 0)), 0, 255)
		if score > best_score or (score == best_score and ages[index] > best_age):
			best_score = score
			best_age = ages[index]
			best = {"score": score, "slot": slot}
	return best
