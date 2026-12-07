extends RefCounted
# Optional durable evidence destination; normal runs retain root's disposable QA paths.
const BASE = preload("test_scratch.gd")

static func artifact_dir(fallback: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="):
			return arg.trim_prefix("--evidence-dir=").trim_suffix("/") + "/"
	return fallback

static func create(suite: String) -> String:
	var base := artifact_dir("")
	if base.is_empty():
		return BASE.create(suite)
	var path := base + "qa-%s-%d-%d/" % [suite, OS.get_process_id(), Time.get_ticks_usec()]
	if DirAccess.make_dir_recursive_absolute(path) != OK:
		push_error("Could not create test evidence directory")
	return path

static func clear(path: String) -> void:
	BASE.clear(path)
