extends Node
## WINDOWED pictures of every start page, for a person to look at. Asserts nothing.
##   Godot --path godot --audio-driver Dummy --log-file x.log res://tests/menu_shots.tscn -- --out=C:/some/folder
## Then a strip of the buttons in every state, because a screenshot has no mouse in it.

var _dir := "user://shots/menu"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--out="):
			_dir = str(a).trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(_dir)
	Engine.set_meta("mf_cine_played", true)
	var menu: Control = load("res://scenes/main_menu.tscn").instantiate()
	add_child(menu)
	await _shot("title", 1.5)
	for page in ["_show_forges", "_show_worlds", "_show_campaigns", "_open_chronicles", "_show_companions", "_show_settings", "_show_music"]:
		menu.call(page)
		await _shot(page.trim_prefix("_show_").trim_prefix("_open_"), 0.9)
	menu.call("_show_detail", Rules.builtin_worlds()[0])
	await _shot("world", 0.9)
	menu.queue_free()
	for scene in ["adventure_forge", "character_forge", "world_forge"]:
		var f: Control = load("res://scenes/forge/%s.tscn" % scene).instantiate()
		add_child(f)
		await _shot(scene, 1.5)
		f.queue_free()
	await _states()
	get_tree().quit()


func _shot(stem: String, wait: float) -> void:
	await get_tree().create_timer(wait).timeout
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_dir, stem])
	print("SHOT ", stem)


func _states() -> void:
	Ui.apply("")
	for wid in ["", "neonspire", "brasshaven"]:
		Ui.apply(wid)
		var page := PanelContainer.new()
		page.theme = Ui.theme
		page.set_anchors_preset(Control.PRESET_FULL_RECT)
		var grid := GridContainer.new()
		grid.columns = 5
		grid.add_theme_constant_override("h_separation", 12)
		grid.add_theme_constant_override("v_separation", 12)
		page.add_child(grid)
		add_child(page)
		for kind in ["", "AccentButton", "GhostButton", "steel", "oak", "leather", "brass"]:
			for state in ["normal", "hover", "pressed", "focus", "disabled"]:
				var b: Button
				if kind in ["steel", "oak", "leather", "brass"]:
					b = MythButton.new(state.to_upper(), "anvil", kind, "what it does")
					b.custom_minimum_size.x = 235
				else:
					b = Button.new()
					b.theme_type_variation = kind
					b.text = "%s %s" % [kind if kind != "" else "Button", state]
				grid.add_child(b)
				b.disabled = state == "disabled"
				if state in ["hover", "pressed"]:      # wear the state's own plate and ink
					b.add_theme_stylebox_override("normal", b.get_theme_stylebox(state))
					b.add_theme_color_override("font_color", b.get_theme_color("font_%s_color" % state))
				if state == "focus":
					b.draw.connect(func(): b.draw_style_box(b.get_theme_stylebox("focus"), Rect2(Vector2.ZERO, b.size)))
		await _shot("states_%s" % (wid if wid != "" else "hall"), 0.8)
		page.queue_free()
