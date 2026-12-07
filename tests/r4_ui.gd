extends SceneTree

const HUD := preload("res://hud.gd")
const Hub := preload("res://village_screen.gd")
const Profile := preload("res://village_profile.gd")
const Words := preload("res://village_text.gd")
const Scratch := preload("test_scratch.gd")

var checks := 0
var failures := 0
var picked: Array = []
var returns: Array = []

func check(ok: bool, description: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(description)

func _initialize() -> void:
	call_deferred("run")

func has_caption(node: Node, caption: String) -> bool:
	for label in node.find_children("*","Label",true,false):
		if label.text == caption:
			return true
	return false

func action(name: String) -> InputEventAction:
	var e := InputEventAction.new()
	e.action = name
	e.pressed = true
	return e

func run() -> void:
	root.size = Vector2i(1280,720)
	root.content_scale_size = root.size
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var hud := HUD.new()
	layer.add_child(hud)
	var card := {"id":"slash", "name":"A", "category":"B", "description":"C", "detail":"D", "level":1}
	hud.choice_picked.connect(func(index): picked.append(index))
	hud.retry_requested.connect(func(): returns.append("retry"))
	hud.show_choices([card,card],2)
	check(hud.screens.options.size() == 2 and hud.screens.options[0].has_focus(),"Only the two available upgrades become native focusable cards")
	hud.screens.options[0].pressed.emit()
	hud._input(action("card_3"))
	check(picked.is_empty(),"Opening card press is discarded")
	while Time.get_ticks_msec() < hud.input_after_msec + 5:
		await process_frame
	hud._input(action("card_3"))
	check(picked.is_empty(),"Missing third candidate cannot be selected")
	hud._input(action("card_2"))
	check(picked == [1],"Second card accepts its InputMap action after 350 ms")
	hud._input(action("card_2"))
	check(picked.size() == 1,"Repeated activation is ignored")
	hud.close_choices()
	hud._input(action("pause"))
	check(paused and hud.screens.mode == "pause" and root.gui_get_focus_owner() is Button,"Pause stops time with native default focus")
	check((hud.screens.sheet.get_node_or_null("Feedback") == null) == hud.screens.feedback_url().is_empty(),"Feedback button appears only when a form is configured")
	check(hud.screens.feedback_url({"form_url": ""}).is_empty(),"An empty form address hides feedback")
	var form: String = hud.screens.feedback_url({"form_url": "https://forms.example/viewform?usp=pp_url", "build": "t1",
		"fields": {"build": "entry.1", "where": "entry.2"}})
	check(form.begins_with("https://forms.example/viewform?usp=pp_url&entry.1=t1%20") and form.contains("&entry.2=")
		and not form.contains(" "),"Feedback link prefills the build and the run with encoded values")
	var share: String = hud.screens.feedback_url({"form_url": "https://t.me/share/url", "build": "t2",
		"text_format": "[fb] {build} / {where}", "fields": {"text": "url"}})
	check(share.begins_with("https://t.me/share/url?url=%5Bfb%5D%20t2%20") and share.contains("%20%2F%20")
		and not share.contains("{"),"Telegram share link carries one composed line")
	hud.screens.settings()
	check(hud.screens.sheet.find_children("*","HSlider",true,false).size() == 2,"Music and effects expose distinct sliders")
	hud._input(action("ui_cancel"))
	check(hud.screens.mode == "pause" and paused,"Back from settings preserves pause")
	hud._input(action("pause"))
	check(not paused and hud.panel == HUD.ViewMode.FIELD,"Resume returns control to the field")
	hud.show_result(false,105,12,[])
	var restart := hud.screens.sheet.get_node("RestartRun") as Button
	check(restart.has_focus(), "The single restart action receives default focus")
	restart.pressed.emit()
	check(returns.is_empty(), "Result rejects an immediate press")
	while Time.get_ticks_msec() < hud.input_after_msec + 5:
		await process_frame
	restart.pressed.emit()
	check(returns == ["retry"], "Restart emits once after the input guard")
	hud.free()
	var scratch := Scratch.create("r4-ui")
	var p := Profile.new(scratch + "save.json")
	p.data.seen_village_tutorial = true
	var hub := Hub.new()
	layer.add_child(hub)
	for lang in ["ko","en"]:
		var words := Words.new(lang)
		for place in Hub.TABS:
			hub.open_at(p,words,place)
			await process_frame
			var drawer := hub.get_node("FacilityDrawer")
			check(hub.size == Vector2(480,720) and hub.global_position == Vector2(800,0),"%s %s drawer geometry" % [lang,place])
			check(drawer.is_ancestor_of(root.gui_get_focus_owner()),"%s %s drawer owns focus" % [lang,place])
			check((place == "guild" or drawer.has_node("MainAction")) and drawer.has_node("Entries"), "Facility controls and scroll list are present")
			if place == "forge":
				hub._select_tab("facilities")
				for fixture in [["alchemy_lab", 1, {"spore_sac":10, "wisp_ash":14}], ["blacksmith", 1, {"corrupted_iron":24}], ["blacksmith", 2, {"stonekin_chunk":18}]]:
					var facility: String = fixture[0]
					p.data.facility_levels[facility] = fixture[1]
					hub._select_item("facilities", facility)
					var recipe: Dictionary = p.quote("facilities", facility).materials
					for material: String in fixture[2]:
						var counts := words.get_text("ui.r4.cost_held", {"held":0, "need":int(recipe[material])})
						var price := words.get_text("ui.r4.market_unit_price", {"gold":fixture[2][material]})
						check(has_caption(hub.get_node("FacilityDrawer"), counts + "\n" + price), lang + " recipe quotes market price for " + material)
					p.data.facility_levels[facility] = 0
			if place == "inn":
				var quote: Dictionary = p.service_quote("cook","hunter_stew")
				var id: String = str(quote.materials.keys()[0])
				var needed: int = int(quote.materials[id])
				check(has_caption(drawer,words.get_text("materials."+id+".name")),"Recipe shows localized material name")
				check(has_caption(drawer,words.get_text("ui.r4.cost_held",{"held":0,"need":needed})),"Recipe shows owned and required counts")
				var cta: Button = drawer.get_node("MainAction")
				check(cta.disabled and cta.text.contains(words.get_text("materials."+id+".name")),"Disabled recipe names its missing ingredient")
				p.data.materials[id] = needed
				hub.refresh()
				cta = hub.get_node("FacilityDrawer/MainAction")
				check(not cta.disabled,"Exact ingredients enable cook")
				cta.pressed.emit()
				check(p.data.queued_meal == "hunter_stew" and int(p.data.materials.get(id,0)) == 0,"Cooking uses existing transaction and refreshes")
				p.data.queued_meal = ""
			if place == "hearth":
				hub._input(action("tab_next"))
				check(hub.active_tab == "pity","Shoulder/Tab cycles between this facility's services")
			hub._input(action("interact"))
			check(not hub.visible,"Interaction closes the facility")
	hub.purchase_sound.stop()
	hub.purchase_sound.stream = null
	var settle := Time.get_ticks_msec() + 160
	while Time.get_ticks_msec() < settle:
		await process_frame
	hub.free()
	layer.free()
	Scratch.clear(scratch)
	print("R4 UI checks=",checks," failures=",failures)
	quit(0 if failures == 0 else 1)
