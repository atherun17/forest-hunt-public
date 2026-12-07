extends RefCounted

const Profile := preload("res://village_profile.gd")
const COUNT := 3
const ACTIVE_PATH := &"campaign_save_path"
const RESUME_SELECTED := &"campaign_resume_selected"
const LEGACY_FILENAME := "village.json"

enum State { EMPTY, SAVED, UNREADABLE }

var directory: String


class NewProfile extends "res://village_profile.gd":
	func _init(path: String) -> void:
		super(path)

	func create(chosen_name: String) -> bool:
		var pending := data.duplicate(true)
		pending.player_name = normalize_player_name(chosen_name)
		pending.prologue_complete = false
		return _commit(pending)


func _init(folder := "user://") -> void:
	directory = folder


func path_for(slot: int) -> String:
	assert(slot >= 1 and slot <= COUNT)
	return directory.path_join(LEGACY_FILENAME if slot == 1 else "village_%d.json" % slot)


func read(slot: int) -> Dictionary:
	var path := path_for(slot)
	if not _occupied(path):
		return {"state": State.EMPTY}
	var profile := Profile.new(path)
	if not profile.has_save():
		return {"state": State.UNREADABLE}
	return {"state": State.SAVED, "profile": profile}


func start_new(slot: int, chosen_name := "예준") -> Profile:
	if read(slot).state != State.EMPTY:
		return null
	var profile := NewProfile.new(path_for(slot))
	return profile if profile.create(chosen_name) else null


static func _occupied(path: String) -> bool:
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(path))
