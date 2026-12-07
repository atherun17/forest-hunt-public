extends SceneTree

const Profile := preload("res://village_profile.gd")
var directory := ""
var checks := 0
var failures := 0

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print(("PASS " if ok else "FAIL ") + label)

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--evidence-dir="):
			directory = arg.trim_prefix("--evidence-dir=").trim_suffix("/") + "/"
	if directory.is_empty():
		push_error("Pass an independent writable --evidence-dir")
		quit(2)
		return
	var path := directory + "village.json"
	var profile := Profile.new(path)
	check(profile.store_run_rewards(11, {"boar_tusk": 5, "slime_gel": 3}, {"horn_boar": 4}), "Collected rewards are committed immediately")
	var saved := Profile.new(path)
	check(saved.data.gold == 11 and saved.stock("boar_tusk") == 5 and saved.stock("slime_gel") == 3
		and saved.data.codex_kills.horn_boar == 4, "Wallet readback includes full loot, gold and codex")
	var blueprint: String = Profile.Slice.DATA.data.pool.blueprints.keys()[0]
	profile.data.borg_blueprints[blueprint] = true
	check(profile.complete_run(true, "meadow") and profile.data.gold == 0 and profile.stock("boar_tusk") == 5,
		"Wardstone loss clears run gold but keeps collected materials")
	var restarted := Profile.new(path)
	check(restarted.data.gold == 0 and restarted.stock("slime_gel") == 3 and restarted.data.borg_blueprints.has(blueprint)
		and restarted.data.codex_kills.horn_boar == 4, "Durable loss preserves blueprints, materials and codex, not gold")
	check(not profile.store_run_rewards(-1, {}, {}) and profile.data.gold == 0, "New run wallet rejects an overdraw")
	check(profile.store_run_rewards(11, {}, {}) and profile.store_run_rewards(-3, {}, {}) and Profile.new(path).data.gold == 8,
		"New run earns and spends coins normally")
	var durable := FileAccess.get_file_as_string(path)
	var before := profile.data.duplicate(true)
	profile._path = directory + "missing/village.json"
	check(not profile.store_run_rewards(30, {"boar_tusk": 2}, {"horn_boar": 2}) and profile.data == before
		and FileAccess.get_file_as_string(path) == durable, "Failed write preserves in-memory and durable wallet")
	profile._path = path
	check(profile.store_run_rewards(30, {"boar_tusk": 2}, {"horn_boar": 2}), "Recoverable write can be retried")
	check(Profile.new(path).data.gold == 38 and Profile.new(path).stock("boar_tusk") == 7, "Retry credits the exact reward once")
	var directory_target := directory + "blocked.json"
	DirAccess.make_dir_absolute(directory_target)
	profile._path = directory_target
	before = profile.data.duplicate(true)
	check(not profile.complete_run(true, "meadow") and profile.data == before, "A blocked rename leaves the result retryable")
	profile._path = path
	check(profile.complete_run(true, "meadow") and Profile.new(path).settled_expeditions() == 2 and Profile.new(path).data.gold == 0, "Successful retry stores one loss and clears its wallet")
	print("R3 wallet checks=%d failures=%d" % [checks, failures])
	quit(int(failures > 0))
