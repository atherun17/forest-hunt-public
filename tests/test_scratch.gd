extends RefCounted

static func create(suite: String) -> String:
	var path := ProjectSettings.globalize_path("user://qa-%s-%d-%d/" % [suite, OS.get_process_id(), Time.get_ticks_usec()])
	if DirAccess.make_dir_recursive_absolute(path) != OK:
		push_error("Could not create test directory")
	return path

static func clear(path: String) -> void:
	var directory := DirAccess.open(path)
	if directory == null:
		return
	for filename in directory.get_files():
		directory.remove(filename)
	DirAccess.remove_absolute(path)
