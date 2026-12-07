extends Node

const Profile := preload("res://village_profile.gd")
const Escape := preload("res://prologue/escape.gd")
const Main := preload("res://main.tscn")
const Slots := preload("res://save_slots.gd")
const Title := preload("res://ui/title_screen.gd")

var profile: Profile
var slots := Slots.new()


func _ready() -> void:
	if profile != null:
		_start_campaign()
		return
	if OS.is_debug_build():
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--chapter="):
				var value := arg.trim_prefix("--chapter=")
				if value.is_valid_int() and start_chapter(value.to_int()) != null:
					return
				push_warning("Expected --chapter=1..%d" % Escape.CHAPTERS.size())
	_show_title()


func _show_title() -> void:
	var title := Title.new()
	title.name = "TitleScreen"
	title.slots = slots
	title.campaign_picked.connect(_select_campaign.bind(title), CONNECT_ONE_SHOT)
	add_child(title)


## Start a fresh practice scene without opening or updating a campaign slot.
func start_chapter(number: int) -> Escape:
	if number < 1 or number > Escape.CHAPTERS.size() or has_node("Cradle"):
		return null
	var title := get_node_or_null("TitleScreen")
	if title:
		remove_child(title)
		title.queue_free()
	var escape := Escape.new()
	escape.name = "Cradle"
	escape.start_chapter = number
	escape.completed.connect(func():
		escape.queue_free()
		_clear_gate_transition()
		_show_title.call_deferred()
	, CONNECT_ONE_SHOT)
	add_child(escape)
	return escape


func _select_campaign(slot: int, selected: Profile, resume_saved: bool, title: Control) -> void:
	profile = selected
	get_tree().set_meta(Slots.ACTIVE_PATH, slots.path_for(slot))
	get_tree().set_meta(Slots.RESUME_SELECTED, resume_saved)
	title.queue_free()
	_start_campaign()


func _start_campaign() -> void:
	if profile.has_save() and profile.data.get("prologue_complete", true) == true:
		_enter_brent()
		return
	var escape := Escape.new()
	escape.name = "Cradle"
	escape.player_name = profile.data.player_name
	escape.camera_distance = profile.data.camera_distance
	escape.completed.connect(_finish_prologue)
	add_child(escape)


# The descent ends at the bend overlooking Brent, before the first-day clock starts.
func _finish_prologue() -> void:
	if not profile.mark_prologue_complete():
		push_warning("Could not save prologue completion.")
	_enter_brent()


func _enter_brent() -> void:
	get_tree().change_scene_to_packed.call_deferred(Main)
func _clear_gate_transition() -> void:
	if get_tree().has_meta(&"gate_transition"):
		var layer: CanvasLayer = get_tree().get_meta(&"gate_transition")
		get_tree().remove_meta(&"gate_transition")
		layer.queue_free()
