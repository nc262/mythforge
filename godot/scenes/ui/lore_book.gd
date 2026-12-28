extends Control
## The Lore Book (Sprint M-C, Issues 1+3) — a fully illustrated encyclopedia
## that writes itself. It aggregates what the game already knows — the world's
## places, cast, bestiary, campaigns, the quests you've sworn, the chapters
## you've closed — into a paginated book, and paints any missing art on demand
## (skin-styled via the World Skin). Opened in play as the world's codex, and
## from the Hall's Chronicles as a campaign's history.

signal closed
## A chapter's "resume from here" — the play screen owns the actual recall
## (it re-streams the tale), so the book only asks.
signal resume_requested(snapshot_id: String)

const CATS := ["Places", "The Cast", "Bestiary", "Campaigns", "Discoveries", "Quests", "Chronicle"]

var _world := {}
var _host: VBoxContainer
var _tabs := {}
var _active := "Places"
var _art_targets := {}   # art key → [TextureRect…] awaiting the paint
var _title_l: Label


## Round-5 blocker: the book is a plain Control, so Escape was never wired and
## "Close the book" — a small text label — was the only way out. A player who
## misses it twice believes the game has trapped them. Escape now closes the
## topmost surface here as everywhere else.
func _unhandled_key_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
		accept_event()
		closed.emit()
		queue_free()   # as the button does; the play screen never listened, so Escape did nothing


func _ready() -> void:
	theme = Ui.theme
	# R6 BUG-05 / BLANK-09 / AES-24 — the book had NO background. It is a plain
	# Control laid over the play screen, so the toolbar, the input box and the
	# tale's own title all showed through the "page" and two UIs shared the same
	# pixels. An opaque backing also stops clicks falling through to the game.
	#
	# ORDER MATTERS, and I got it wrong first time: both mount() and
	# panel_backing() move themselves to child 0, so backing-then-mount buried the
	# journal painting UNDERNEATH the opaque plate and the book went flat black.
	# Mount the art first; the backing then settles beneath it.
	MythEnvironment.mount(self, "env-journal", "dust", [Vector2(0.12, 0.86), Vector2(0.88, 0.86)])
	Ui.panel_backing(self)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for m in ["margin_left", "margin_right"]:
		margin.add_theme_constant_override(m, Ui.SPACE["xl"] * 2)
	margin.add_theme_constant_override("margin_top", Ui.SPACE["l"])
	margin.add_theme_constant_override("margin_bottom", Ui.SPACE["l"])
	add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", Ui.SPACE["m"])
	margin.add_child(col)
	# Header: the book's title + the way out.
	var head := HBoxContainer.new()
	_title_l = Label.new()
	_title_l.theme_type_variation = "TitleLabel"
	_title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_l.text = "The Lore Book"
	head.add_child(_title_l)
	var close := Button.new()
	close.theme_type_variation = "GhostButton"
	close.text = "Close the book"
	close.pressed.connect(func(): closed.emit(); queue_free())
	head.add_child(close)
	col.add_child(head)
	# The category rail — on a scrim strip so it never fights the lamp art.
	var rail_bed := PanelContainer.new()
	var bed_sb := StyleBoxFlat.new()
	bed_sb.bg_color = Color(Ui.c("night"), 0.62)
	bed_sb.set_corner_radius_all(Ui.RADIUS["m"])
	bed_sb.set_content_margin_all(Ui.SPACE["xs"])
	rail_bed.add_theme_stylebox_override("panel", bed_sb)
	var rail := HBoxContainer.new()
	rail.add_theme_constant_override("separation", Ui.SPACE["xs"])
	for cat in CATS:
		var b := Button.new()
		b.text = cat
		b.custom_minimum_size = Vector2(140, 40)
		b.pressed.connect(_show_cat.bind(cat))
		_tabs[cat] = b
		rail.add_child(b)
	rail_bed.add_child(rail)
	col.add_child(rail_bed)
	var line := ColorRect.new()
	line.color = Color(Ui.c("border"), 0.6)
	line.custom_minimum_size = Vector2(0, 1)
	col.add_child(line)
	# The pages.
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_host = VBoxContainer.new()
	_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_host.add_theme_constant_override("separation", Ui.SPACE["m"])
	scroll.add_child(_host)
	# A fade at the page's foot: the scroll affordance — more waits below.
	var fade_wrap := Control.new()
	fade_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fade_wrap.add_child(scroll)
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	var fgrad := Gradient.new()
	fgrad.colors = PackedColorArray([Color(Ui.c("night"), 0.0), Color(Ui.c("night"), 0.8)])
	fgrad.offsets = PackedFloat32Array([0.0, 1.0])
	var fgt := GradientTexture2D.new()
	fgt.gradient = fgrad
	fgt.fill_from = Vector2(0, 0)
	fgt.fill_to = Vector2(0, 1)
	var fade := TextureRect.new()
	fade.texture = fgt
	fade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	fade.offset_top = -28
	fade_wrap.add_child(fade)
	col.add_child(fade_wrap)
	Art.art_ready.connect(_on_art)
	await _load_world()
	_title_l.text = "The Lore of %s" % str(_world.get("name", GameState.character.get("world_id", "the world"))).capitalize()
	_show_cat(_active)


func _load_world() -> void:
	var wid := GameState.world_id()
	for w in Rules.builtin_worlds():
		if str(w.get("id", "")) == wid:
			_world = w
			return
	var cw: Array = GameState.global_get("cworlds", [])
	for w in cw:
		if w is Dictionary and str(w.get("id", "")) == wid:
			_world = w
			return


func _show_cat(cat: String) -> void:
	if _active != cat:
		Sfx.ui("page")  # the book turns
	_active = cat
	for k in _tabs:
		_style_tab(_tabs[k], k == cat)
	for ch in _host.get_children():
		_host.remove_child(ch)  # off-tree now; queue_free alone double-draws one frame
		ch.queue_free()
	match cat:
		"Places":
			_places()
		"The Cast":
			_cast()
		"Bestiary":
			_bestiary()
		"Campaigns":
			_campaigns()
		"Discoveries":
			_discoveries()
		"Quests":
			_quests()
		"Chronicle":
			await _chronicle()
	if _host.get_child_count() == 0:
		_host.add_child(_empty("These pages are still blank — they fill as you explore, meet, fight, and remember."))
	Ui.reveal_children(_host, 0.03)


func _style_tab(btn: Button, active: bool) -> void:
	var sb := StyleBoxFlat.new()
	sb.set_content_margin_all(Ui.SPACE["s"])
	sb.corner_radius_top_left = Ui.RADIUS["m"]
	sb.corner_radius_top_right = Ui.RADIUS["m"]
	sb.bg_color = Color(Ui.c("surface2"), 0.85) if active else Color(Ui.c("surface"), 0.0)
	if active:
		sb.border_width_bottom = 2
		sb.border_color = Ui.c("gold")
	for st in ["normal", "hover", "pressed", "focus"]:
		btn.add_theme_stylebox_override(st, sb)
	btn.add_theme_color_override("font_color", Ui.c("gold") if active else Ui.c("ink_dim"))


# ── Category builders ────────────────────────────────────────────────────────
func _places() -> void:
	var locs: Array = GameState.places()
	for l in locs:
		if not (l is Dictionary):
			continue
		var nm := str(l.get("name", "?"))
		var key := Art.map_key(nm)
		var body := str(l.get("desc", l.get("lore", l.get("blurb", ""))))
		# The kind rides as a world-skinned chip (drawn icon + skinned label) —
		# never the raw lowercase engine taxonomy.
		var pk := WorldSkin.place_kind(GameState.world_id(), str(l.get("kind", "")))
		var chip := ""
		if not pk.is_empty():
			chip = "%s [color=%s]%s[/color]" % [Ui.ico(str(pk["icon"]), 16), Ui.c("gold_soft").to_html(false), str(pk["label"])]
		var e := _entry(nm, body, key,
			"top-down illustrated map vignette of %s, %s, painted, no text" % [nm, Art.world_flavor()], chip)
		e.get_child(0).get_child(-1).add_child(_note_box(nm))   # under the entry's text
		_host.add_child(e)


## AT-16: the player's own note on a place; the map card shows it too. Saved when
## the box loses focus and when it leaves the page, so Escape keeps what was typed.
func _note_box(place: String) -> TextEdit:
	var box := TextEdit.new()
	box.placeholder_text = "Your notes on this place…"
	box.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	box.scroll_fit_content_height = true
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.text = GameState.place_note(place)
	var keep := func(): GameState.set_place_note(place, box.text)
	box.focus_exited.connect(keep)
	box.tree_exiting.connect(keep)
	return box


func _cast() -> void:
	var seen := {}
	for c in (_world.get("cast") if _world.get("cast") is Array else []):
		if c is Dictionary and str(c.get("name", "")) != "":
			var nm := str(c["name"])
			seen[nm.to_lower()] = true
			var key := Art.npc_key(nm)
			_host.add_child(_entry(nm, str(c.get("role", "")) + ("\n" + str(c.get("persona", "")) if str(c.get("persona", "")) != "" else "") + _npc_extra(nm),
				key, "character portrait of %s, %s, %s, dramatic rim light, dark background, no text" % [nm, str(c.get("role", "a figure of this world")), Art.world_flavor()]))
	# The cast you've actually met (codex), beyond the world's authored roster.
	for n in (GameState.state.get("codex") if GameState.state.get("codex") is Array else []):
		if n is Dictionary and str(n.get("name", "")) != "" and not seen.has(str(n["name"]).to_lower()):
			seen[str(n["name"]).to_lower()] = true
			var nm2 := str(n["name"])
			var key2 := Art.npc_key(nm2)
			_host.add_child(_entry(nm2, str(n.get("role", "")) + ("\n" + str(n.get("note", "")) if str(n.get("note", "")) != "" else "") + _npc_extra(nm2), key2, ""))
	# Characters the GM has inscribed as structured resources ([[npc]]) but who
	# aren't in the authored roster or codex yet.
	for nm3 in GameState.cast():
		if not seen.has(str(nm3).to_lower()):
			var e: Dictionary = GameState.cast()[nm3]
			_host.add_child(_entry(str(nm3), str(e.get("role", "")) + _npc_extra(str(nm3)), Art.npc_key(str(nm3)), ""))


## The player-facing structured facts about an NPC (secrets stay GM-only).
func _npc_extra(name: String) -> String:
	var e = GameState.cast().get(name)
	if not (e is Dictionary) or e.is_empty():
		return ""
	var bits: Array[String] = []
	for pair in [["faction", "Faction"], ["goal", "Wants"], ["fear", "Fears"], ["feeling", "Toward you"]]:
		if str(e.get(pair[0], "")) != "":
			bits.append("%s: %s" % [pair[1], str(e[pair[0]])])
	if int(e.get("bond", 0)) != 0:
		bits.append("Bond: %+d" % int(e["bond"]))
	return ("\n" + "\n".join(bits)) if not bits.is_empty() else ""


func _bestiary() -> void:
	for b in (_world.get("creatures") if _world.get("creatures") is Array else []):
		if not (b is Dictionary):
			continue
		var nm := str(b.get("name", "?"))
		var slug := str(b.get("slug", nm.to_lower().replace(" ", "-")))
		_host.add_child(_entry(nm, str(b.get("desc", b.get("art", ""))), Art.beast_key(slug),
			str(b.get("art", "a %s" % nm)) + ", painted creature portrait, dark background, no text"))


func _campaigns() -> void:
	for st in (_world.get("stories") if _world.get("stories") is Array else Rules.world_stories(GameState.world_id())):
		if st is Dictionary and str(st.get("title", "")) != "":
			_host.add_child(_entry(str(st["title"]), str(st.get("premise", "")) + ("\n\n[i]" + str(st.get("hook", "")) + "[/i]" if str(st.get("hook", "")) != "" else ""), "", ""))


func _discoveries() -> void:
	var lore = GameState.state.get("lore")
	var entries: Array = lore.get("entries", []) if lore is Dictionary else []
	for e in entries:
		if e is Dictionary and str(e.get("title", "")) != "":
			_host.add_child(_entry(str(e["title"]),
				"[i]%s · day %d[/i]\n%s" % [str(e.get("category", "")), int(e.get("day", 1)), str(e.get("note", ""))], "", ""))


func _quests() -> void:
	for q in (GameState.state.get("quests") if GameState.state.get("quests") is Array else []):
		if q is Dictionary and str(q.get("title", "")) != "":
			_host.add_child(_entry(Chronicle.quest_mark(q) + " " + str(q["title"]), str(q.get("desc", "")), "", ""))


func _chronicle() -> void:
	for sn in Chronicle.chapters():
		if sn is Dictionary:
			var e := _entry(str(sn.get("title", "A chapter")), str(sn.get("summary", sn.get("text", ""))), "", "")
			var sid := str(sn.get("id", ""))
			if sid != "":
				var resume := Button.new()
				resume.theme_type_variation = "GhostButton"
				resume.text = "▶ Resume from this chapter"
				resume.pressed.connect(func(): resume_requested.emit(sid))
				e.get_child(0).add_child(resume)  # the entry's row
			_host.add_child(e)


# ── One illustrated entry ────────────────────────────────────────────────────
## `chip` is TRUSTED BBCode (built from our own vocab, never model text).
func _entry(title: String, body: String, art_key := "", ensure_prompt := "", chip := "") -> Control:
	var panel := PanelContainer.new()
	# Entries sit on the book's own material — aged page in fantasy-kin worlds,
	# lit glass on a cyber datapad (user request: real surfaces, not flat fills).
	panel.add_theme_stylebox_override("panel", Ui.material_sb("page"))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Ui.SPACE["m"])
	if art_key != "":
		var art := TextureRect.new()
		art.custom_minimum_size = Vector2(150, 150)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.clip_contents = true
		# R6 BLANK-29/30, FUN-18 — ask the COMPILER first. A baked world already
		# painted every beast and every face; this used to look only in the art
		# cache, miss, and then commission the same portrait again at ~25 s on the
		# player's GPU. The encyclopedia was blank and expensive at the same time.
		var tex: Texture2D = Compiler.roster_art(GameState.world_id(), art_key)
		if tex == null:
			tex = Art.round_tex(art_key, 150) if art_key.begins_with("npc-") or art_key.begins_with("beast-") else Art.texture_for(art_key)
		if tex != null:
			art.texture = tex
		elif ensure_prompt != "":
			if not _art_targets.has(art_key):
				_art_targets[art_key] = []
			_art_targets[art_key].append(art)
			Art.ensure(art_key, ensure_prompt)
		row.add_child(art)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var t := Label.new()
	t.theme_type_variation = "HeaderLabel"
	t.text = title
	text.add_child(t)
	if chip != "":
		var ch := RichTextLabel.new()
		ch.bbcode_enabled = true
		ch.fit_content = true
		ch.text = chip
		text.add_child(ch)
	if body.strip_edges() != "":
		var b := RichTextLabel.new()
		b.bbcode_enabled = true
		b.fit_content = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.add_theme_color_override("default_color", Ui.c("ink_soft"))
		b.text = body.replace("[", "[lb]").replace("[lb]i]", "[i]").replace("[lb]/i]", "[/i]")
		text.add_child(b)
	row.add_child(text)
	panel.add_child(row)
	return panel


func _empty(text: String) -> Label:
	var l := Label.new()
	l.theme_type_variation = "HintLabel"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.text = text
	return l


func _on_art(key: String) -> void:
	if not _art_targets.has(key):
		return
	for tr in _art_targets[key]:
		if is_instance_valid(tr):
			tr.texture = Art.round_tex(key, 150) if key.begins_with("npc-") or key.begins_with("beast-") else Art.texture_for(key)
			Ui.pulse(tr)
	_art_targets.erase(key)
