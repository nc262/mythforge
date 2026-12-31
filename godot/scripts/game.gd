extends Control
## The adventure screen: bubbled narration, streamed tokens, structured
## [[tag]] mechanics, the dice moment, and generated art as a living backdrop.

# `Mode.busy` IS the "a reply is in flight" flag. There used to be a `_streaming`
# beside it holding the same fact, and the copy is what made the bug below
# possible: `_leave_to_hall` cleared `_streaming` and forgot `Mode.busy`, which
# is an AUTOLOAD and survives the scene change. Leaving to the Hall mid-reply
# therefore stranded `busy = true` forever — and since `Mode.can()` short-circuits
# on busy, the next adventure refused every message the player typed, shaking the
# box and denying, until the app was restarted. One flag cannot disagree with
# itself, so the bug is now unrepresentable rather than fixed.
var _acc := ""          # full raw GM reply
var _shown := 0         # chars of _acc already printed (tags are held back)
var _lang_gate := false     # holding the opening back until its language is judged
var _lang_drifted := false  # opening was non-target language — retry on done
var _lang_retry := 0        # at most one silent retry per player turn
var _gm_started := false    # the waiting state has given way to real content
var _thinking: MythThinking = null   # the composed "GM is thinking" wait
var _empty_retry := 0       # a silent reply gets one quiet second attempt
const _GATE_MIN := 40       # visible chars to see before judging the language
var _pending_check := {}
var _last_player_msg := ""  # the visible player line, paired into memory beats
var _last_scene := ""       # the GM's last prose — the scene the player can see
var _suggest: HFlowContainer = null   # contextual verbs above the input (R6 PLAY-04)
var _suggest_plate: PanelContainer = null   # its backing, hidden with it
var _conjuring := false
var _gm_rt: RichTextLabel = null  # the bubble currently receiving tokens
var _panel_mode := "sheet"  # what the right panel shows: sheet | codex
var _sheet_sig := ""        # last-rendered HUD content; unchanged → no repaint
var _shop_markup := 1.0  # haggling moves the keeper's prices
var _insp_armed := false  # spend Inspiration on the next roll
var _turns_since_tick := 0  # the clock walks every 3 player turns

@onready var _thread: VBoxContainer = $Margin/Split/ChatBox/Scroll/Thread
@onready var _scroll: ScrollContainer = $Margin/Split/ChatBox/Scroll
@onready var _combat_panel: RichTextLabel = $Margin/Split/ChatBox/Field/Side/CombatPanel
@onready var _battle_grid: Control = $BattleGrid      # the whole page; the rest of it floats over the table
@onready var _clear: Control = $Margin/Split/ChatBox/Field/Clear      # the part of it nothing floats over
@onready var _roll_bar: Button = $Margin/Split/ChatBox/RollBar
@onready var _msg: LineEdit = $Margin/Split/ChatBox/Input/Msg
@onready var _send_btn: Button = $Margin/Split/ChatBox/Input/Send
@onready var _sheet_panel: RichTextLabel = $Margin/Split/Sheet
@onready var _scene_art: TextureRect = $SceneArt
@onready var _battle_tint: ColorRect = $BattleTint
@onready var _die_layer: CenterContainer = $DieLayer
var _mood_layer: ColorRect = null   # A3: the presentation mood wash (never touches state)


func _ready() -> void:
	theme = Ui.theme
	# THE BOOT IS A LIST OF PHASES, AND THE ORDER IS THE POINT. This was one
	# 215-line function, which is how PL-4 happened: `_open_the_adventure`
	# renders a persisted fight — entering Combat — and then decided the mode a
	# few lines later and threw that away. Ten lines apart in a wall of code is
	# invisible; two named phases in a list are not.
	#
	# Each phase is self-contained: no local crosses between them, which is what
	# made the split safe to do verbatim. They must run in THIS order — chrome
	# builds the nodes the room paints into, and the room seats the hero the
	# adventure then hydrates.
	_wire_signals()
	_build_chrome()
	_open_the_room()
	# Companion chat (non-DM persona): a quiet table for two — no dice, no HUD.
	# THE BOOT ENDS HERE for that persona; there is no adventure to hydrate.
	if not GameState.is_dm():
		_open_companion_table()
		return
	await _open_the_adventure()


## Engine and panel signals, and every button on the input bar.
func _wire_signals() -> void:
	Api.sse_delta.connect(_on_delta)
	Api.sse_event.connect(_on_event)
	Api.sse_done.connect(_on_done)
	# No model, no narrator, and no server to quietly cover for it. Say so.
	Api.narrator_missing.connect(_on_narrator_missing)
	# CN-4 — the room follows the clock. Standing still through dusk and a
	# gathering storm used to leave the same noon painting up: the backdrop only
	# ever repainted on a [[scene]] tag, so a player who did not MOVE never saw
	# the world change. GameState fires this only when the look actually shifts.
	GameState.mood_changed.connect(_on_mood_changed)
	# PS-5 — the day divider, from the engine that actually moved the clock.
	GameState.day_changed.connect(_on_day_changed)
	GameState.trouble_news.connect(_on_trouble_news)
	_send_btn.pressed.connect(func(): _send(_msg.text))
	_msg.text_submitted.connect(func(_t): _send(_msg.text))
	_build_suggestions()   # R6 PLAY-04 — verbs above the box, before the box is empty
	# They depend on the mode (a fight has its own controls), and _render_sheet
	# runs at boot BEFORE the mode settles on Exploration — so without this the
	# row builds once, decides it is hidden, and never reconsiders.
	Mode.changed.connect(func(_p, _n): _render_suggestions())
	# A face that lands LATE has to reach the rail. The board repaints every
	# frame and picked the hero's figurine up on its own; the rail is built once
	# per roster change and kept the letter, so one combatant wore two different
	# faces on the same screen until the next turn rebuilt it.
	Art.art_ready.connect(func(_k):
		if Combat.active():
			_render_combat())
	# The Sheet button opens THE MENU (the Record and its tabs) — the sidebar
	# stays as the at-a-glance HUD, toggled with Ctrl+S.
	var sheet_btn: Button = $Margin/Split/ChatBox/Input/SheetBtn
	sheet_btn.toggle_mode = false
	sheet_btn.tooltip_text = "The Record — your character sheet and its pages"
	sheet_btn.pressed.connect(func(): _open_character_screen())
	$Margin/Split/ChatBox/Input/CodexBtn.toggled.connect(func(on):
		_panel_mode = "codex" if on else "sheet"
		$Margin/Split/ChatBox/Input/SheetBtn.set_pressed_no_signal(false)
		_sheet_panel.visible = on
		if on:
			_render_codex())
	# PY-6 - the banner follows the purse. It used to repaint only when the shop
	# closed, so a player mid-purchase read 4 credits in the counter and 29 above
	# it. `_render_chips` is cheap and the signal only fires on a real delta.
	GameState.purse_changed.connect(_on_purse_changed)
	Chronicle.chronicle_updated.connect(func():
		Sfx.follow()      # the story may have walked somewhere
		if _panel_mode == "codex" and _sheet_panel.visible:
			_render_codex()
		_render_chips()
		_auto_portrait())
	$Margin/Split/ChatBox/Input/ShortRest.pressed.connect(func(): _rest("short"))
	$Margin/Split/ChatBox/Input/LongRest.pressed.connect(func(): _rest("long"))
	$Margin/Split/ChatBox/Input/Scene.pressed.connect(_conjure_scene)
	$Margin/Split/ChatBox/Input/Lore.pressed.connect(_open_lore_book)
	$Margin/Split/ChatBox/Input/Shop.pressed.connect(_open_shop)
	$Margin/Split/ChatBox/Input/Bag.pressed.connect(_open_inventory)
	$Margin/Split/ChatBox/Input/Retell.pressed.connect(_regen)
	_roll_bar.pressed.connect(_roll_pending)
	_roll_bar.expand_icon = false
	_roll_bar.add_theme_constant_override("icon_max_width", 22)
	for st in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		_roll_bar.add_theme_color_override(st, Ui.c("gold"))
	_sheet_panel.meta_clicked.connect(_on_sheet_action)
	_combat_panel.meta_clicked.connect(_on_combat_action)
	_battle_grid.cell_clicked.connect(_on_grid_move)
	# A floor, not a wish: the page gives it whatever is left. Asking for 40 px a
	# square pushed the actions and the message box off a 16:9 screen.
	_clear.custom_minimum_size = Vector2(Combat.MAP_COLS, Combat.MAP_ROWS) * 24
	_clear.item_rect_changed.connect(_show_clear)
	resized.connect(_show_clear)
	_stand_round()
	preload("res://scenes/combat/table_room.gd").warm()
	_battle_grid.token_clicked.connect(_on_grid_token)
	Combat.changed.connect(_render_combat)
	GameState.leveled_up.connect(_level_up_ceremony)


## The widgets this screen owns outright: the initiative rail, the mood wash,
## and the toolbar buttons that are built rather than placed in the scene.
func _build_chrome() -> void:
	_init_rail = HFlowContainer.new()   # beside the board, so it wraps
	_init_rail.name = "InitRail"
	_init_rail.add_theme_constant_override("h_separation", Ui.SPACE["s"])
	_init_rail.add_theme_constant_override("v_separation", Ui.SPACE["s"])
	_init_rail.visible = false
	var chatbox: VBoxContainer = $Margin/Split/ChatBox
	_combat_panel.add_sibling(_init_rail)
	_init_rail.get_parent().move_child(_init_rail, 0)
	# The play screen already stands inside SceneArt + Backdrop + scrim; a
	# per-frame mote overlay on top of streaming text read as flicker, so the
	# adventure screen wears no atmosphere overlay (rooms/forges still do).
	_iconify_toolbar()
	_add_leave_button()
	_add_mic_button()
	# A3: a full-screen mood wash the AI can SUGGEST via presentation tags —
	# above the scene art, below the UI, transparent until a mood lands.
	_mood_layer = ColorRect.new()
	_mood_layer.color = Color(0, 0, 0, 0)
	_mood_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mood_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_mood_layer)
	move_child(_mood_layer, $ArtScrim.get_index() + 1)


## The room the player sits in: the campaign name, the hero in her seat and the
## world's key art. The title music plays on until hydrate says where we are.
func _open_the_room() -> void:
	Chronicle.reset()
	# The campaign name already carries the world — never show the raw world_id.
	$Margin/Split/ChatBox/Header.text = "✦ %s" % str(GameState.character.get("name", "?"))
	_seat_the_hero()
	# The world's key art is the room you sit in from the first breath.
	#
	# R6 BLANK-01 — and this is root cause #1 of the whole audit in one line.
	# This looked the key art up in the ART CACHE under the bare world_id, but a
	# baked world writes its establishing shot into its PACKAGE as art/key.png.
	# The cache lookup therefore missed for every shipped world, `world_tex` came
	# back null, and the play screen — the screen the player spends the entire
	# game on — rendered ~60% empty void. Six worlds, ~1800 painted images, and
	# the reason none of them showed up here was the wrong lookup. Ask the
	# compiler first; keep the cache as the fallback for uncompiled worlds.
	var world_tex: Texture2D = Art.world_tex(GameState.world_id())
	if world_tex != null:
		_scene_art.texture = world_tex
		# Empty-state: before any words exist the scene IS the screen — bright.
		# The first bubble eases it back behind the text (see _bubble).
		_scene_art.modulate.a = 0.6
		_ken_burns()


## A conversation, not a bare chat log: the fireside, the companion's painted
## face at the table, and a way to sweep it clean.
func _open_companion_table() -> void:
	Mode.enter("Dialogue")
	Sfx.music("calm", WorldSkin.family_for_id(GameState.world_id()))
	for btn in ["SheetBtn", "CodexBtn", "Dice", "Shop", "Bag", "ShortRest", "LongRest", "Scene"]:
		$Margin/Split/ChatBox/Input.get_node(btn).visible = false
	# EAS: the fireside room behind the talk, and the companion's painted
	# face at the table — a conversation, not a bare chat log.
	var comp_name := str(GameState.character.get("name", "?")).split(":")[0]
	Art.ensure_environment("env-fireside")
	var fire := Art.texture_for(Art.env_resolved("env-fireside"))
	if fire != null:
		_scene_art.texture = fire
		_scene_art.modulate.a = 0.5
		_ken_burns()
	var slug := Art.npc_key(comp_name)
	if not Art.has_art(slug):
		Art.ensure(slug, "character portrait of %s, %s, warm firelight, painted head-and-shoulders portrait, dark background, no text" % [comp_name, Art.subject_style("char")], "1024x1024", true)
	var face := MythPortrait.new(132, "gold", true)
	face.set_portrait(Art.round_tex(slug, 132), comp_name.left(1))
	face.anchor_left = 1.0
	face.anchor_right = 1.0
	face.offset_left = -164
	face.offset_top = 18
	face.offset_right = -32
	face.offset_bottom = 150
	add_child(face)
	Ui.breathe(face)
	_comp_face = face
	_comp_slug = slug
	_comp_initial = comp_name.left(1)
	if not Art.art_ready.is_connected(_on_comp_art):
		Art.art_ready.connect(_on_comp_art)
	# Clear-chat: sweep the table and start the talk fresh.
	var clear_b := Button.new()
	clear_b.theme_type_variation = "GhostButton"
	clear_b.text = "Clear the table"
	clear_b.anchor_left = 1.0
	clear_b.anchor_right = 1.0
	clear_b.offset_left = -196
	clear_b.offset_top = 158
	clear_b.offset_right = -32
	clear_b.offset_bottom = 192
	clear_b.pressed.connect(func():
		for r in _thread.get_children():
			r.queue_free()
		Chronicle.reset()
		_say_system("The table is cleared — speak fresh."))
	add_child(clear_b)
	_say_system("You sit down with %s." % comp_name)


## The tale itself — hydrate the save, seat the party, build the HUD, and
## settle the machine into the mode the save actually left it in.
func _open_the_adventure() -> void:
	MythLoading.mark(0.6, "Recalling the tale…")
	await GameState.hydrate()
	Sfx.follow()
	_seed_forged_party()  # companions chosen at the adventure table ride in on day one
	# The minimap: a corner whisper of the chart; click (or Ctrl+M) → Atlas.
	# Playtest #1: it was pinned at the top-left over the layout and covered the
	# adventure title ("Free Roam" read as "ree Roam"). It belongs where nothing
	# else lives — bottom-left, above the input row, anchored to the corner it
	# actually occupies.
	# R11-03 — and it is hidden outright in combat. It sits over the composer,
	# the dice tray and the action bar (End turn read as "nd turn"), and a chart
	# of the region answers nothing a player needs while a fight is on the table.
	var mini := preload("res://scenes/ui/mini_map.gd").new()
	mini.open_atlas.connect(func(): _open_character_screen("Atlas"))
	mini.anchor_top = 1.0
	mini.anchor_bottom = 1.0
	mini.offset_left = 14
	mini.offset_top = -196
	mini.offset_right = 204
	mini.offset_bottom = -72
	add_child(mini)
	_mini_map = mini
	# PY-5 - AND THE CHAT LOG MUST NOT RUN UNDER IT. The comment above says the
	# minimap was moved bottom-left "where nothing else lives"; the transcript
	# lives there. Measured: the chart occupies (14,604)-(204,728) and the scroll
	# (20,131)-(1260,688), so an 84x184 band of GM prose was drawn underneath an
	# opaque chart - "What do you do next?" rendered as "next?" in a played
	# session, and it costs words every turn once the log reaches the bottom.
	#
	# A SIBLING SPACER rather than padding inside the thread: messages are appended
	# from five different places, and a trailing spacer would have to be re-moved to
	# last in all five. The VBox shrinks the expanding scroll to make room, so the
	# overlap becomes impossible by construction rather than by remembering. It
	# mirrors the chart's own visibility, so a fight - where the chart hides itself
	# - gets the height straight back.
	var chatbox := $Margin/Split/ChatBox
	_mini_gap = Control.new()
	_mini_gap.custom_minimum_size = Vector2(0, MINI_GAP_PX)
	_mini_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chatbox.add_child(_mini_gap)
	chatbox.move_child(_mini_gap, _scroll.get_index() + 1)
	_mini_gap.visible = mini.visible
	mini.visibility_changed.connect(_sync_mini_gap)
	_build_dice_menu()
	_render_sheet()
	_render_combat()  # a fight persisted mid-round resumes where it stood
	MythLoading.mark(0.9, "Setting the table…")
	# The Hall must be able to find this tale again — stamp the index the moment
	# it truly opens (playtest #1: Continue had no index to read).
	GameState.load_index()
	GameState.remember_adventure()
	if str(GameState.sheet().get("name", "")) == "":
		Mode.enter("CharacterForge")
		_open_character_forge()  # a fresh adventure begins with a legend
	else:
		# NOT UNCONDITIONALLY. `_render_combat()` ten lines above already put the
		# machine in Combat (or Death) when the save carries a live fight — that
		# is the whole point of "a fight persisted mid-round resumes where it
		# stood" — and this line used to throw that away a moment later.
		#
		# The player resumed a saved battle into Exploration, where
		# `can("combat_action")` is false, so every attack on the board refused
		# until a click reached `_can_fight` and healed it. Combat → Exploration
		# is a DECLARED transition, so nothing ever warned.
		if GameState.tale_over():
			Mode.enter("GameOver")
		if not Mode.fight_owned():
			Mode.enter("Exploration")
		# R6 BUG-31/CUT-07 — this said "The tale of <name> continues…", which is
		# the header two lines above it, restated. Name the PLACE instead: it is
		# the one thing the player cannot already read on screen.
		var _here := str(GameState.state.get("world", {}).get("here", "")) if GameState.state.get("world") is Dictionary else ""
		_say_system(("You are at %s." % _here) if _here != "" else "The tale continues…", "compass")
		_recap()
	_msg.grab_focus()
	# PL-9 — and the narrator is NOT built yet. Its nodes were made lazily by the
	# first `stream()`, so a ~4.6 GB load sat inside the player's first sentence:
	# `bench_gm` measured turn 1 at 9.0 s against 2-4 s for every turn after it.
	# The seconds do not go away — the weights have to be read — but they belong
	# under the curtain, where a line of text can say what is happening, rather
	# than behind an input box that looks frozen. Measured after: 4.5 s of
	# labelled progress here, and turn 1 down to 3.6 s.
	MythLoading.mark(0.95, "Waking the storyteller…")
	Sculptor.rest()                # it can wait; the storyteller needs the card to load
	await LocalGM.warm()
	# ...and ONLY NOW the image engine. Measured on the GPU counter, not inferred:
	# sd-server listening but never asked for a picture costs 127 MB of VRAM; its
	# FIRST image takes 6.6 GB and never returns it while the process lives. So
	# the engine being up is nearly free and the first generation is not, and
	# llama.cpp fixes its GPU/CPU split once, at load - the 19.3 s per turn
	# against 3.7 s in CLAUDE.md. The narrator finished loading on the line above,
	# so nothing it needs can be taken out from under it now.
	Services.ensure_engine()
	# MIL §7 — the screen is genuinely built now; only now does the curtain lift.
	await get_tree().process_frame
	MythLoading.lift()


## Forged companions picked at the adventure table (Party stage → world.rules
## .party) join the sheet ONCE — partySeeded marks the deed so dismissing one
## later doesn't resurrect them on the next boot.
func _seed_forged_party() -> void:
	var wk: Dictionary = GameState.state.get("world", {}) if GameState.state.get("world") is Dictionary else {}
	var party: Array = wk.get("rules", {}).get("party", []) if wk.get("rules") is Dictionary else []
	if party.is_empty() or bool(GameState.sheet().get("partySeeded", false)) \
			or str(GameState.sheet().get("name", "")) == "":
		return
	for p in party:
		if p is Dictionary and str(p.get("name", "")) != "":
			GameState.add_companion(str(p["name"]), str(p.get("role", "")))
	var s := GameState.sheet()
	s["partySeeded"] = true
	GameState.set_sheet(s)


## The action bar wears the hand-drawn Icon Library, never font glyphs or
## emoji (docs/DesignSystem.md, MDL law). Each button keeps its tooltip.
func _iconify_toolbar() -> void:
	var input := $Margin/Split/ChatBox/Input
	# R12-06 — SheetBtn was the one button this loop skipped, so it sat in a row
	# of drawn glyphs wearing the word "Sheet" while CodexBtn wore the SCROLL,
	# which is exactly what a character sheet looks like. The record gets the
	# scroll; the cast-and-quests panel gets the company's banner.
	for pair in [["Retell", "retell"], ["Bag", "pack"], ["SheetBtn", "scroll"],
			["CodexBtn", "banner"],
			["Dice", "die"], ["Scene", "easel"], ["Lore", "book"], ["Shop", "coins"],
			["ShortRest", "moon"], ["LongRest", "tent"]]:
		var btn: Button = input.get_node_or_null(str(pair[0]))
		if btn == null:
			continue
		btn.text = ""
		btn.custom_minimum_size = Vector2(42, 34)
		var ic := MythIcon.new(str(pair[1]), 24, "gold")
		ic.set_anchors_preset(Control.PRESET_FULL_RECT)
		btn.add_child(ic)


## Leave to the Hall — the tale is already saved (every mutation writes the save
## file), so this just returns to the main menu. Blocked mid-stream.
func _add_leave_button() -> void:
	var leave := Button.new()
	leave.flat = true
	leave.tooltip_text = "Leave to the Hall — your tale is saved"
	leave.anchor_left = 1.0
	leave.anchor_right = 1.0
	leave.offset_left = -52
	leave.offset_top = 12
	leave.offset_right = -14
	leave.offset_bottom = 46
	var ic := MythIcon.new("door", 26, "gold_soft")
	ic.set_anchors_preset(Control.PRESET_FULL_RECT)
	leave.add_child(ic)
	leave.pressed.connect(_leave_to_hall)
	add_child(leave)


# ── STT push-to-talk: hold the quill, speak, release — words land in the box.
## In this process (NobodyWhoSTT), on its own whisper GGUF.
var _mic_player: AudioStreamPlayer
var _rec: AudioEffectRecord


func _add_mic_button() -> void:
	var mic := Button.new()
	mic.name = "Mic"
	mic.tooltip_text = "Hold to speak — release to transcribe"
	mic.custom_minimum_size = Vector2(42, 34)
	var ic := MythIcon.new("quill", 24, "gold_soft")
	ic.set_anchors_preset(Control.PRESET_FULL_RECT)
	mic.add_child(ic)
	$Margin/Split/ChatBox/Input.add_child(mic)
	mic.button_down.connect(_mic_start)
	mic.button_up.connect(_mic_stop)


func _mic_start() -> void:
	if _rec == null:
		var idx := AudioServer.get_bus_index("MfRecord")
		if idx == -1:
			AudioServer.add_bus()
			idx = AudioServer.bus_count - 1
			AudioServer.set_bus_name(idx, "MfRecord")
			AudioServer.add_bus_effect(idx, AudioEffectRecord.new())
			AudioServer.set_bus_mute(idx, true)  # never monitor the mic back out
		_rec = AudioServer.get_bus_effect(idx, 0)
		_mic_player = AudioStreamPlayer.new()
		_mic_player.stream = AudioStreamMicrophone.new()
		_mic_player.bus = "MfRecord"
		add_child(_mic_player)
	_mic_player.play()
	_rec.set_recording_active(true)


func _mic_stop() -> void:
	if _rec == null or not _rec.is_recording_active():
		return
	_rec.set_recording_active(false)
	_mic_player.stop()
	var wav: AudioStreamWAV = _rec.get_recording()
	if wav == null:
		return
	wav.save_to_wav("user://stt.wav")
	if not LocalGM.stt_available():
		_say_system("No voice model installed — drop a whisper .gguf into the models folder, or type it.", "quill")
		return
	var text := (await LocalGM.transcribe("user://stt.wav")).strip_edges()
	if text != "":
		_msg.text = text
		_msg.grab_focus()
		_msg.caret_column = _msg.text.length()
	else:
		_say_system("The words didn't carry — try again.", "quill")


func _leave_to_hall() -> void:
	# Round-5 blocker: this refused mid-stream and said so at the BOTTOM of a
	# transcript the player wasn't looking at, so the door read as dead — and a
	# turn runs ~45s, so the refusing window is most of the session. The tale is
	# saved continuously; there is nothing to protect by holding them here.
	if Mode.busy:
		Api.cancel_stream()
		Mode.busy = false   # the reply is cancelled; nothing is in flight any more
		Art.hold = false
		_dismiss_thinking()
	GameState.remember_adventure()   # the Hall remembers where you stopped
	Mode.enter("MainMenu")
	Ui.transition("res://scenes/main_menu.tscn", get_tree())


## "Previously, in <adventure>…" — the campaign memory recalls the thread.
## Composed, not dumped: markdown stripped, each beat cut at a sentence or
## word boundary — never a mid-word transcript truncation.
func _recap() -> void:
	var beats: Array = await Chronicle.recall("the most important recent events of our story")
	if beats.is_empty():
		return
	var lines: Array[String] = []
	for b in beats.slice(0, 3):
		var t := _recap_line(str(b.get("text", "")))
		if t != "":
			lines.append("◆ " + t)
	if not lines.is_empty():
		var rt := _bubble("gm")
		var title := str(GameState.character.get("name", "")).split(":")[0]
		# The recap wears the world's face — a small rounded key-art seal.
		var seal := Art.round_tex(GameState.world_id(), 56)
		if seal != null:
			rt.add_image(seal)
			rt.append_text("  ")
		rt.append_text("[color=%s][b]Previously, in %s…[/b][/color]\n%s" % [
			Ui.c("gold_soft").to_html(false), _bb(title if title != "" else "the tale"), _bb("\n".join(lines))])


func _recap_line(raw: String) -> String:
	var t := raw.replace("*", "").replace("#", "").replace("\n", " ").strip_edges()
	if t.length() <= 170:
		return t
	t = t.left(170)
	var cut := maxi(t.rfind(". "), maxi(t.rfind("! "), t.rfind("? ")))
	if cut > 60:
		return t.left(cut + 1)  # end on the sentence
	var sp := t.rfind(" ")
	return (t.left(sp) if sp > 0 else t) + "…"


# ── The Character Forge (docs/forges/CharacterForge.md) ─────────────────────
## The pillar replaces the old hero-forge dialog: a full-screen ritual.
## A legend banked at the main menu resumes at the Quenching.
## `heir`: the last hero is dead for good, and this one steps into the same world.
func _open_character_forge(heir := false) -> void:
	if heir:
		GameState.pending_hero = {}
	# UI-4 — A LEGEND ALREADY FORGED DOES NOT NEED FORGING.
	#
	# Choosing a banked hero at the Adventure Forge used to open the anvil at the
	# Quenching: a ceremony whose whole purpose is revealing a hero you have just
	# made, staged for one you made weeks ago and have already played. Nothing on
	# that screen is a decision — the name is struck, the face is painted, the
	# numbers are rolled — so it is a toll between the player and the table.
	#
	# Picking them at the Adventure Forge WAS the decision. Honour it. The anvil
	# is still one click away behind "Forge a Hero now" for anyone who wants it.
	var pending := GameState.pending_hero
	if not pending.is_empty() and str(pending.get("name", "")) != "":
		GameState.pending_hero = {}
		GameState.bank_hero(pending)   # keep the roster entry fresh
		_create_hero_forged(pending)
		return
	var forge := preload("res://scenes/forge/character_forge.tscn").instantiate()
	if not pending.is_empty():
		# Incomplete draft (no name yet) — the anvil still has work to do.
		forge.draft = pending.duplicate(true)
		forge.start_at_quench = true
	forge.hero_forged.connect(func(d):
		forge.queue_free()
		GameState.bank_hero(d)       # the legend stays in the roster, playable again
		GameState.pending_hero = {}
		if heir:
			_make_way(d)
		_create_hero_forged(d))
	forge.closed.connect(func():
		forge.queue_free()
		if heir:      # nobody has been replaced yet
			Mode.enter("GameOver")
			return
		Ui.transition("res://scenes/main_menu.tscn", get_tree()))
	add_child(forge)


## Another hero in the same world. The old face is kept under the old name.
func _make_way(d: Dictionary) -> void:
	var old := str(GameState.sheet().get("name", ""))
	Art.copy(Art.hero_key(), Art.npc_key(old))
	var here := "hero-" + GameState.cid().validate_filename()
	if Art.hero_key() == here:      # not one that lives in the roster, and is played elsewhere
		Art.forget(Art.hero_body_key())
	Art.forget(here)
	GameState.make_way()
	Chronicle.transcript = []
	d["heir_of"] = old


func _take_twin(nm: String) -> void:
	if not Mode.can("send_message") or Combat.active():
		return
	var old := str(GameState.sheet().get("name", "")) if nm == "pc" else nm
	var who := GameState.take_twin(nm)
	if nm != "pc":
		Art.copy(Art.npc_key(old), Art.npc_key(who))
		_say_system("%s takes %s's place, and seems to know where everything is." % [who, old], "banner")
		_render_sheet()
		_last_player_msg = "I let %s join us." % who
		_stream(Composer.envelope("[%s, the identical twin of our dead friend %s, joins us today. Comedy scene, 4 sentences: somebody takes %s for a ghost, the twin explains, and nobody believes there ever was a twin.%s]" % [who, old, who, GameState.here_pin()]))
		return
	Chronicle.transcript = []
	Mode.enter("Exploration")
	GameState.remember_adventure()
	_render_sheet()
	_say_system("%s takes up the tale, in %s's boots. They fit." % [who, old], "banner")
	_last_player_msg = "I arrive."
	_stream(Composer.envelope("[%s is dead and buried. I am %s, the identical twin nobody ever mentioned: same face, same clothes, same skills. Comedy scene, 5 sentences: I walk in, somebody screams that %s's ghost is here, I explain that I am the twin, and they refuse to believe there ever was one. End on a choice.%s]" % [old, who, old, GameState.here_pin()]))


## Commit the forged legend through the same engine math as ever, honoring
## the forge's extras: hand-assigned array, chosen kit, appearance, style.
func _create_hero_forged(d: Dictionary) -> void:
	var rolled: Array[int] = []
	for v in d.get("rolled", []):
		rolled.append(int(v))
	_create_hero(str(d.get("name", "The Nameless")), str(d.get("race", "Human")),
		str(d.get("cls", "Fighter")), rolled, str(d.get("bg", "")), d)


func _create_hero(nm: String, race: String, cls: String, rolled: Array[int], background := "", extra := {}) -> void:
	# THE SHEET ITSELF IS NOT THE PLAY SCREEN'S BUSINESS. Ability priority,
	# heritage bonuses, skill dedup, class features and the caster's first slots
	# are rules about what a hero IS, and they lived here only because this is
	# where the forge happened to call. GameState owns DEFAULT_SHEET, so it owns
	# building one — and a pure function returning a Dictionary is finally
	# something self_check can assert without standing up a scene.
	var s := GameState.new_hero_sheet(nm, race, cls, rolled, background, extra)
	if extra.has("heir_of"):
		s.merge({"companions": GameState.sheet().get("companions", []), "partySeeded": true}, true)
	GameState.set_sheet(s)
	# Starting gear. In a compiled world the hero is armed from the world's own
	# catalogue (material-true, world-flavoured) for their class archetype; a
	# world without a compiled kit falls back to the forge's generic loadout.
	var world_kit: Array = Compiler.kit_for(GameState.world_id(), Compiler.archetype_for_class(cls))
	if not world_kit.is_empty():
		for rec in world_kit:
			GameState.add_catalogue_item(rec, 1)
	else:
		for it_nm in extra.get("kit", []):
			GameState.add_item(str(it_nm), "common", 1)
	# PS-2 — THE FLOOR. Both kit paths above can legitimately hand back a single
	# weapon: a compiled world whose asset language invented no armour forms
	# yields exactly that, and neither path has ever granted sundries. A hero who
	# walks out of the forge with a sword and no rations is not equipped, they are
	# half-built. Only what is MISSING is added, so a generous kit is untouched.
	for gap in Rules.kit_gaps(GameState.inv().get("items", []),
			WorldSkin.family_for_id(GameState.world_id())):
		GameState.add_item(str(gap), "common", 1)
	var inv2 := GameState.inv()
	var eq2: Dictionary = inv2.get("equipped", {})
	for it in inv2.get("items", []):
		var t2 := str(it.get("type", ""))
		if t2 in ["weapon", "armor", "shield"] and not eq2.has(t2):
			eq2[t2] = str(it.get("id", ""))
	if not eq2.is_empty():
		inv2["equipped"] = eq2
		GameState.save_kind("inv", inv2)
	# The face the player approved at the forge becomes the hero's face (copied,
	# not re-rolled). Only when none was struck do we commission a fresh one.
	var pkey := str(extra.get("portrait_key", ""))
	if pkey != "" and Art.has_art(pkey):
		Art.copy(pkey, "hero-" + GameState.cid().validate_filename())
	else:
		Art.ensure_hero_portrait(GameState.cid(), s)
	_build_dice_menu()
	_render_sheet()
	# The HP and purse used to be repeated here. The chips bar states both, one
	# row above and permanently — so the opening read as two bars saying the same
	# thing. An arrival line should say who arrived; the numbers have their own
	# home. (Its earlier fix was to make the CURRENCY match the chip; the real
	# problem was saying it twice at all.)
	_say_system("%s the %s %s steps into the tale." % [nm, race, GameState.class_title(cls)], "anvil")
	if extra.has("heir_of"):
		Mode.enter("Exploration")
		GameState.remember_adventure()
		_last_player_msg = "I arrive."
		_stream(Composer.envelope("[%s, the hero of this tale, is dead for good, and people here remember them. I am somebody else: %s, a level 1 %s %s%s. I arrive as a stranger. Open on somebody here grieving for %s; they tell me what was left unfinished, and ask whether I will take it up.%s]" % [extra["heir_of"], nm, race, GameState.class_title(cls),
			(", " + str(Rules.tables.get("backgrounds", {}).get(background, {}).get("line", ""))) if background != "" else "", extra["heir_of"], GameState.here_pin()]))
		return
	# The Campaign Forge already chose the GM's voice? Skip Session Zero and
	# open the tale directly with the forged tone in force.
	if GameState.state.get("gm") is Dictionary and not GameState.state.get("gm", {}).is_empty():
		Mode.enter("Exploration")
		_say_system("The GM speaks in the voice chosen at the forge: %s." % str(GameState.state["gm"].get("style", "as tuned")), "crown")
		_last_player_msg = "I arrive."
		_stream(Composer.envelope("[Session zero: I am %s, a level 1 %s %s%s. Open the adventure — set the very first scene, introduce where I am and why today is different, and end on a choice.]" % [nm, race, GameState.class_title(cls), (", " + str(Rules.tables.get("backgrounds", {}).get(background, {}).get("line", ""))) if background != "" else ""]))
		return
	_session_zero(nm, race, cls, background)


## Session Zero — Step 3 of 3: set the table's tone before the first scene.

func _session_zero(nm: String, race: String, cls: String, background := "") -> void:
	var tuner := preload("res://scenes/ui/gm_tuner.gd").new()
	tuner.session_zero = true
	tuner.tuned.connect(func(_knobs: Dictionary):
		Mode.enter("Exploration")
		_last_player_msg = "I arrive."
		_stream(Composer.envelope("[Session zero: I am %s, a level 1 %s %s%s. Open the adventure — set the very first scene, introduce where I am and why today is different, and end on a choice.]" % [nm, race, GameState.class_title(cls), (", " + str(Rules.tables.get("backgrounds", {}).get(background, {}).get("line", ""))) if background != "" else ""])))
	add_child(tuner)
	tuner.popup_centered()


# ── Bubbles ──────────────────────────────────────────────────────────────────
## kind: "me" (gold, right) | "gm" (parchment, left). Returns the text node.
func _bubble(kind: String) -> RichTextLabel:
	var row := HBoxContainer.new()
	var panel := PanelContainer.new()
	panel.theme_type_variation = "BubbleMe" if kind == "me" else "BubbleGm"
	var rt := RichTextLabel.new()
	rt.bbcode_enabled = true
	rt.fit_content = true
	rt.selection_enabled = true
	rt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rt.add_theme_stylebox_override("normal", StyleBoxEmpty.new())  # the bubble panel is the only frame
	panel.add_child(rt)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if kind == "me":
		spacer.size_flags_stretch_ratio = 1.0
		panel.size_flags_stretch_ratio = 2.6
		row.add_child(spacer)
		row.add_child(panel)
	else:
		panel.size_flags_stretch_ratio = 8.0
		spacer.size_flags_stretch_ratio = 1.0
		row.add_child(panel)
		row.add_child(spacer)
	row.set_meta("kind", kind)  # Ctrl+E finds "your last bubble" by this
	row.modulate.a = 0.0
	_thread.add_child(row)
	create_tween().tween_property(row, "modulate:a", 1.0, 0.35)
	if _scene_art.modulate.a > 0.4:  # the bright empty-state scene steps back once words arrive
		create_tween().tween_property(_scene_art, "modulate:a", 0.35, 1.2)
	_scroll_bottom()
	return rt


func _say_me(bb: String) -> void:
	_bubble("me").append_text(bb)

## How wide a glyph-led system line reads before it wraps. Narrower than the
## thread on purpose: a centred line that spans the full width is a scan, not a
## read, and these are the lines that teach.
const SYS_READ_W := 560.0

func _say_system(text: String, glyph := "") -> void:
	var l := Label.new()
	l.theme_type_variation = "HintLabel"
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if glyph == "":
		# R7-02 — GM and player lines sit on bubble panels, but system lines were
		# bare labels. That was invisible while the play screen was an empty void;
		# restoring the world's key art put small grey text straight onto a bright
		# painting. A quiet plate keeps them legible without pretending to be a
		# bubble. (Regression introduced by the R6 art fix — my own.)
		_thread.add_child(_sys_plate(l))
	else:
		# a hand-drawn glyph leads the line — never an emoji
		#
		# The label was EXPAND_FILL, which ate the whole plate and left the glyph
		# stranded at the far edge with its own text centred hundreds of px away —
		# on every glyph line in the game, not just the long ones. Found by
		# screenshotting a first-run hint; invisible in the code, which reads as
		# though ALIGNMENT_CENTER centres the pair. It cannot: a child that fills
		# leaves nothing to centre.
		#
		# SHRINK is not the fix either — an autowrapped Label's minimum width is
		# its longest WORD, so the text would collapse into a narrow column. Give
		# it an explicit reading width instead and left-align the text inside it,
		# so short lines sit right against the glyph and long ones wrap under it.
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		l.custom_minimum_size.x = SYS_READ_W
		l.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 7)
		row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		row.add_child(MythIcon.new(MythIcon.resolve(glyph), 18, "gold_soft"))
		row.add_child(l)
		_thread.add_child(_sys_plate(row))
	_scroll_bottom()


## ── The first-run tutorial ───────────────────────────────────────────────────
## Not a tutorial scene, and deliberately not one. A guided sandbox teaches you
## its own sandbox; what a new player actually needs is a sentence at the moment
## the thing first happens to them, in the game they chose to play.
##
## This is the same argument the suggestion row already won (see
## `_build_suggestions`): the fix for "the player does not know what is possible"
## was context, not a manual. The forge ritual teaches hero-making well and
## teaches nothing else, because a forge is over before the first check is
## called for.
##
## Each line fires ONCE per player — `coach_once` is global, not per-save, so a
## second campaign does not re-explain the d20 bar. Settings can reset it.
##
## Every line here has one job: say who owns the outcome. A player cannot infer
## from prose that the model is forbidden to decide a roll, and that single fact
## is what makes the numbers on their sheet worth trusting.
func _coach(key: String, text: String, glyph := "die") -> void:
	if GameState.coach_once(key):
		_say_system(text, glyph)


## R6 FUN-20 — the hero the player invented was never on screen while they
## played them. The forge spends ten stages on a face, a voice and a history,
## the portrait is commissioned and cached, and then the whole adventure showed
## the campaign's NAME and nothing else; the only way to see your own character
## was to open a modal. Seat them at the top of the tale, beside the title, and
## repaint when the portrait lands (a freshly forged hero has none for ~25 s).
func _seat_the_hero() -> void:
	if not GameState.is_dm():
		return   # a companion chat has its own face already
	var header: Label = $Margin/Split/ChatBox/Header
	var box: VBoxContainer = $Margin/Split/ChatBox
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Ui.SPACE["s"])
	box.add_child(row)
	box.move_child(row, header.get_index())
	# R8-24 — the ring rendered empty while the SAME face rendered fine on the
	# Record, because this rebuilt `hero-<cid>` instead of asking for the key the
	# hero carries. Art.hero_key() is the one answer.
	var key := Art.hero_key()
	var face := MythPortrait.new(38, "gold", false)
	face.set_portrait(Art.round_tex(key, 38), str(GameState.sheet().get("name", "?")).left(1).to_upper())
	face.tooltip_text = "%s — open the Record" % str(GameState.sheet().get("name", "your hero"))
	row.add_child(face)
	header.reparent(row)
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# R12-08 — this passed "" as the fallback glyph, on the assumption that art
	# being READY means art being THERE. When round_tex comes back null anyway —
	# the painting failed, or the LRU evicted it between the signal and the read —
	# the ring got no texture and no letter, and drew as an empty circle. Keep the
	# initial: it is what MythPortrait falls back to, and it is never wrong.
	var initial := str(GameState.sheet().get("name", "?")).left(1).to_upper()
	_ring_face = face
	_ring_key = key
	_ring_initial = initial
	if not Art.art_ready.is_connected(_on_ring_art):
		Art.art_ready.connect(_on_ring_art)


## ── Suggested actions (R6 PLAY-04 / STR-02 / STR-03, all Critical) ──────────
## The entire interaction model was one empty box captioned "What do you do?".
## An experienced player fills it happily; a new one stares at it, and nothing on
## screen tells them this is a game where "look behind the bar" is a legal move.
## These are the smallest honest fix: a handful of verbs drawn from what is
## ACTUALLY true right now — the place, its shop, a live quest, whoever travels
## with you — that TYPE THEMSELVES INTO THE BOX rather than firing. The player
## still writes the sentence and can edit it, so the freedom is intact and the
## blank page is gone. They are suggestions, never a menu of the only options.
func _build_suggestions() -> void:
	_suggest = HFlowContainer.new()
	_suggest.alignment = FlowContainer.ALIGNMENT_CENTER
	_suggest.add_theme_constant_override("h_separation", Ui.SPACE["xs"])
	_suggest.add_theme_constant_override("v_separation", Ui.SPACE["xs"])
	# Same lesson as the system lines: ghost buttons over a bright painting are
	# barely there. Give the row its own quiet plate so the verbs read.
	var plate := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(Ui.c("night"), 0.55)
	sb.set_corner_radius_all(Ui.RADIUS["s"])
	sb.content_margin_left = Ui.SPACE["s"]
	sb.content_margin_right = Ui.SPACE["s"]
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	plate.add_theme_stylebox_override("panel", sb)
	plate.add_child(_suggest)
	_suggest_plate = plate
	var box: VBoxContainer = $Margin/Split/ChatBox
	box.add_child(plate)
	box.move_child(plate, $Margin/Split/ChatBox/Input.get_index())


func _render_suggestions() -> void:
	if _suggest == null or not is_instance_valid(_suggest):
		return
	for c in _suggest.get_children():
		c.queue_free()
	# Only in ordinary play: a fight has its own controls, and dialogue its own.
	if _suggest_plate != null and is_instance_valid(_suggest_plate):
		_suggest_plate.visible = Mode.state == "Exploration" or (Mode.state == "GameOver" and GameState.tale_over())
	if Mode.state == "GameOver" and GameState.tale_over():
		if GameState.twin_of("pc") != "":
			_way_on("Play %s, the %s" % [GameState.twin_of("pc"), GameState.BORN[GameState._born("pc") - 1]], "Same skills, same level, same pack.", func(): _take_twin("pc"))
		_way_on("Make a new hero for this world", "Everything stays as it was left. You start at level 1, with whoever is still in the party.", func():
			if Mode.can("send_message"):
				Mode.enter("CharacterForge")
				_open_character_forge(true))
	if Mode.state != "Exploration":
		return
	for nm in GameState.twins():
		_way_on("Take in %s" % GameState.twin_of(nm), "%s's %s: same skills, same everything." % [nm, GameState.BORN[GameState._born(nm) - 1]], _take_twin.bind(nm))
	var world: Dictionary = GameState.state.get("world", {}) if GameState.state.get("world") is Dictionary else {}
	var here := str(world.get("here", ""))
	var acts: Array = []
	var roads: Array = []
	for nm in GameState.fallen():      # the dead come first
		var who := "your own life" if nm == "pc" else str(nm)
		var rec: Dictionary = GameState.fallen()[nm]
		var ready: bool = nm in GameState.rite_here()
		if not ready and rec["place"] in roads:
			continue
		roads.append(rec["place"])
		_way_on("Hold %s for %s: %d %s" % [GameState.rite()["rite"], who, int(rec["price"]), GameState.currency()] if ready else "Go to %s for the dead" % rec["place"],
			"Until the end of day %d. %s" % [int(rec["until"]), "Something will fight to keep them: be ready first." if ready else "The rite costs %d %s." % [int(rec["price"]), GameState.currency()]],
			_hold_rite.bind(nm) if ready else _travel_to.bind(str(rec["place"])))
	acts.append(["Look around", "I look around, taking in the details."])
	if GameState.out_of_town():      # not the shop you walked away from
		acts.append(["Search this place", "I search the %s carefully for anything of interest." % GameState.spot()])
	elif here != "":
		acts.append(["Search this place", "I search %s carefully for anything of interest." % here])
		for l in GameState.places():
			if l is Dictionary and str(l.get("name", "")) == here and str(l.get("shop", "")) != "":
				acts.append(["Browse the wares", "I ask to see what the keeper has for sale."])
				break
	for q in (GameState.state.get("quests", []) if GameState.state.get("quests") is Array else []):
		if q is Dictionary and str(q.get("status", "active")) == "active" and str(q.get("title", "")) != "":
			acts.append(["Ask about the task", "I ask around about %s." % str(q["title"])])
			break
	for cmp in GameState.sheet().get("companions", []):
		if cmp is Dictionary and str(cmp.get("name", "")) != "":
			acts.append(["Talk to %s" % str(cmp["name"]).split(" ")[0], "I turn to %s and speak with them." % str(cmp["name"])])
			break
	acts.append(["Press on", "I press on, and see where the road leads."])
	for a in acts.slice(0, 5):
		var b := Button.new()
		b.theme_type_variation = "GhostButton"
		b.text = str(a[0])
		b.add_theme_font_size_override("font_size", 12)
		b.tooltip_text = "Puts this in the box — edit it before you send."
		b.pressed.connect(func():
			_msg.text = str(a[1])
			_msg.grab_focus()
			_msg.caret_column = _msg.text.length())
		_suggest.add_child(b)


## A button that does the thing at once, where the rest only put words in the box.
func _way_on(says: String, hint: String, does: Callable) -> void:
	var b := Button.new()
	b.add_theme_font_size_override("font_size", 12)
	b.text = says
	b.tooltip_text = hint
	b.pressed.connect(does)
	_suggest.add_child(b)


## A thing won: a common dagger shimmers, a legendary stops the world (MIL §9/§13).
func _show_loot(nm: String, rarity: String, rolled := {}) -> void:
	var icon: Texture2D = Art.item_tex_for(rolled) if not rolled.is_empty() else Art.item_tex(nm)
	# MIL §9/§13 — ceremony scales with rarity: a common dagger
	# shimmers, a legendary stops the world.
	if rarity in ["epic", "legendary"]:
		MythCeremony.play(self, {
			"title": nm, "line": "A %s find." % rarity,
			"art": icon, "sound": "loot",
			"weight": "major", "tint": Ui.RARITY.get(rarity, "gold"),
		})
	elif rarity == "rare":
		# R6 FUN-06 — ceremony stopped at epic, so a *rare* drop read
		# exactly like a rusty dagger. Lighter beat, still a moment.
		MythCeremony.play(self, {
			"title": nm, "line": "A rare find.", "art": icon,
			"sound": "loot", "weight": "light",
			"tint": Ui.RARITY.get(rarity, "gold"),
		})
	else:
		Sfx.ui("loot")
		_say_loot(nm, icon, rarity)


## An ordinary drop, but the piece is SHOWN. R6 FUN-04/FUN-05: the bake put
## 1 150+ painted items in each world and a common find announced itself as a
## line of grey text — the art existed and the player never saw it at the one
## moment they cared. The icon is already in hand; put it on screen.
func _say_loot(nm: String, icon: Texture2D, rarity: String) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", Ui.SPACE["s"])
	if icon != null:
		var tr := TextureRect.new()
		tr.texture = icon
		tr.custom_minimum_size = Vector2(34, 34)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		row.add_child(tr)
	var l := Label.new()
	l.theme_type_variation = "HintLabel"
	l.text = "%s added to your pack" % nm
	l.add_theme_color_override("font_color", Ui.rarity_color(rarity))
	row.add_child(l)
	_thread.add_child(_sys_plate(row))
	Ui.pulse(row)
	_scroll_bottom()


## A quiet backing plate for a system line, so it stays readable over the world's
## painting without dressing up as a speech bubble. R7-02.
func _sys_plate(inner: Control) -> Control:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(Ui.c("night"), 0.55)
	sb.set_corner_radius_all(Ui.RADIUS["s"])
	sb.content_margin_left = Ui.SPACE["m"]
	sb.content_margin_right = Ui.SPACE["m"]
	sb.content_margin_top = Ui.SPACE["xs"]
	sb.content_margin_bottom = Ui.SPACE["xs"]
	pc.add_theme_stylebox_override("panel", sb)
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.add_child(inner)
	return pc


func _scroll_bottom() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_scroll.scroll_vertical = int(_scroll.get_v_scroll_bar().max_value)


# ── Sending / streaming ──────────────────────────────────────────────────────
func _send(raw: String) -> void:
	# A die in the air asks the narrator when it lands. Sent before that, both asked at
	# once: the words were lost, and the page blamed the engine.
	if not Mode.can("send_message") or _sweeping or _die_layer.visible:
		# R8-09 — this used to return in silence. The typed words stayed in the
		# box, nothing moved, and the player believed they had acted; I lost a
		# whole action to it mid-playtest. Refusing is fine — refusing quietly
		# is not. Keep the text, say why, and don't pretend.
		if raw.strip_edges() != "":
			Ui.shake(_msg)
			Sfx.ui("deny")
			_say_system("The table is still speaking — your words are held, not lost.")
		return
	var msg := raw.strip_edges()
	if msg == "":
		return
	if not Combat.pc_down().is_empty():      # told so in the prompt, the narrator still let the dying swing a sword
		Ui.shake(_msg)
		_say_system("You are down — roll your death save.", "skull")
		return
	_msg.text = ""
	_set_check({})
	_say_me(_bb(msg))
	_last_player_msg = msg
	_told_round = false
	_lang_retry = 0  # fresh turn: the language guard's one retry is available again
	if not GameState.is_dm():
		_stream(msg)  # companions get your words, not a rules envelope
		return
	# R8-07 — a fight the PLAYER starts is still a fight. Combat used to open only
	# when the GM's own prose happened to match an attack verb, so declaring an
	# attack got you narration and one loose d20 while the board never appeared.
	# Open it here, before the GM answers, so it narrates into a live round.
	# R9-03 — but only against someone who is ACTUALLY THERE. Opening on the
	# declaration alone staged whatever the player named: "I attack the ice
	# jotun" with no jotun in the scene produced a 16/16 Ice Jotun on the tracker
	# while the GM answered "there is no sign of them nearby". A fight against
	# nothing, and my own regression from the R8-07 fix.
	#
	# The scene the player is looking at is the last thing the GM said, so that is
	# what the target must appear in. Deliberately NOT a wider regex — the trigger
	# was never too narrow, it was too credulous.
	var opened := false
	if not Combat.active():
		var foes := await _foes_of(msg, _last_scene)
		if foes != "":
			_start_combat(foes, "", msg)
			opened = Combat.active()
			_told_round = opened      # the page that opens it is told, not asked
			var spell := _names_a_spell(msg)
			if spell != "":      # the one you said waits in your hand, also while a quicker foe moves
				_arm(spell)
				_say_system("✦ %s ready — click your target on the board when it is your turn." % spell)
	_turns_since_tick += 1
	if _turns_since_tick >= 3 and not Combat.active():
		_turns_since_tick = 0
		GameState.advance_time(1)
		_render_chips()
	if Combat.active() and not opened and Tags.words_of(msg) != "":
		if Mode.can("combat_action") and not _sweeping and str(Combat.current(Combat.data()).get("id", "")) == "pc" and await _speak_up(msg):
			return
		msg += "\n[Nobody gives up over it: only the board can say who does.]"
	var beats: Array = await Chronicle.recall(msg)
	if opened:      # or the page tells a hit that the board has not rolled
		msg += "\n[That starts the fight. Tell only the moment before the first blow, in 2 or 3 sentences: nobody is hurt yet, no spell has gone off, and the board rolls the dice, so ask for no roll.]"
	_stream(Composer.envelope(msg, beats))


var _last_framed := ""
## PL-5. `Art` is an autoload that never dies, and Godot drops a connection only
## when the EMITTER dies or the Callable's own OBJECT does. A lambda reaching no
## member of `self` belongs to neither, so it outlived this screen and kept
## firing at freed portraits. These members carry what those lambdas captured,
## so the connections can be METHOD Callables this node owns.
var _comp_face = null
var _comp_slug := ""
var _comp_initial := "?"
var _ring_face = null
var _ring_key := ""
var _ring_initial := "?"


func _on_comp_art(k: String) -> void:
	if str(k) != _comp_slug or not is_instance_valid(_comp_face):
		return
	_comp_face.set_portrait(Art.round_tex(_comp_slug, 132), _comp_initial)


func _on_ring_art(k: String) -> void:
	if str(k) != _ring_key or not is_instance_valid(_ring_face):
		return
	_ring_face.set_portrait(Art.round_tex(_ring_key, 38), _ring_initial)
	Ui.pulse(_ring_face)


func _stream(framed: String) -> void:
	_last_framed = framed
	Art.hold = true    # the GPU belongs to the narrator until the reply lands
	Mode.busy = true
	_acc = ""
	_shown = 0
	_lang_gate = true       # hold the opening until its language is judged
	_lang_drifted = false
	_gm_started = false
	_send_btn.disabled = true
	_gm_rt = _bubble("gm")
	# MIL §7 Tier 3 — the wait belongs to the fiction. A drawn quill and the
	# world's own voice, not three glyphs. Lifted when the first token lands.
	_thinking = MythThinking.new()
	_gm_rt.get_parent().add_child(_thinking)
	Api.stream_chat(framed)


func _on_delta(t: String) -> void:
	_acc += t
	if _lang_drifted:
		return  # a drifted opening is held, hidden; the retry fires on done
	if _lang_gate:
		if str(Tags.parse(_acc)["clean"]).strip_edges().length() >= _GATE_MIN:
			_open_language_gate()
		return  # nothing shows until the gate opens (imperceptible on clean turns)
	_flush_stream()


## Judge the buffered opening: if it drifted to another language, hold it
## hidden for a silent retry; otherwise release it to the screen.
func _open_language_gate() -> void:
	_lang_gate = false
	var visible := str(Tags.parse(_acc)["clean"]).strip_edges()
	if _lang_retry < 1 and Composer.looks_like_drift(visible, GameState.language()):
		_lang_drifted = true
		_log_drift(visible)
		return
	_flush_stream()


## Print new narration, skipping over [[tags]] as they complete so a mid-reply
## tag never freezes the display. Incomplete tags at the tail are held back.
func _flush_stream() -> void:
	if _gm_rt == null:
		return
	if not _gm_started:
		_gm_rt.clear()
		_gm_started = true
		# MIL §7 — the waiting state CROSSFADES into the words; it never pops.
		_dismiss_thinking()
	while true:
		var safe := _acc.substr(_shown)
		var i := safe.find("[")
		if i == -1:
			_gm_rt.append_text(_bb(safe))
			_shown += safe.length()
			_scroll_bottom()
			return
		_gm_rt.append_text(_bb(safe.substr(0, i)))
		_shown += i
		if safe.substr(i, 2) != "[[":
			var piece := safe.substr(i)
			var end := piece.find("]")
			if end == -1 and piece.length() < 100:
				return      # not closed yet: a tag short of a bracket, or somebody's aside
			piece = piece.left(end + 1) if end != -1 else "["
			if not Tags.is_debris(piece):
				_gm_rt.append_text(_bb(piece))
			_shown += piece.length()
			continue
		var j := safe.find("]]", i)
		if j == -1:
			return  # tag still streaming in — hold
		_shown += (j + 2) - i  # skip the completed tag; done() re-parses _acc


## ↻ Retell: drop the last GM reply and stream the same framed message again.
func _regen() -> void:
	if not Mode.can("retell") or _last_framed == "" or _gm_rt == null:
		return
	var row := _gm_rt.get_parent().get_parent()  # rt -> panel -> row
	if row != null and row.get_parent() == _thread:
		row.queue_free()
	_gm_rt = null
	_lang_retry = 0
	_stream(_last_framed)


## Inline edit (Ctrl+E): your last line comes back into the box to be reworded;
## the stale exchange — your bubble and the GM's reply — leaves the thread.
func _edit_last() -> void:
	# No `or busy` clause: Mode.can() already returns false while busy.
	if not Mode.can("send_message") or _last_player_msg == "":
		return
	if _gm_rt != null:
		var row := _gm_rt.get_parent().get_parent()
		if row != null and row.get_parent() == _thread:
			row.queue_free()
		_gm_rt = null
	for i in range(_thread.get_child_count() - 1, -1, -1):
		var r := _thread.get_child(i)
		if str(r.get_meta("kind", "")) == "me":
			r.queue_free()
			break
	if Chronicle.transcript.size() >= 2 and str(Chronicle.transcript[-2]["content"]) == _last_player_msg:
		Chronicle.transcript = Chronicle.transcript.slice(0, -2)      # or the narrator carries on from it
	_msg.text = _last_player_msg
	_msg.grab_focus()
	_msg.caret_column = _msg.text.length()
	_say_system("Reword it and send — the table forgets the old line.", "quill")


## MIL §6 — a dead end is never acceptable. When the storyteller truly can't
## answer, the player gets a way forward in the world's own voice.
func _offer_retry() -> void:
	var again := Button.new()
	again.theme_type_variation = "AccentButton"
	again.text = "Ask the storyteller again"
	again.pressed.connect(func():
		again.queue_free()
		if _last_framed != "":
			_stream(_last_framed))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(again)
	_thread.add_child(row)
	Ui.reveal(row)
	_scroll_bottom()


## Fade the waiting state out, whatever ended it (words, failure, or leaving).
func _dismiss_thinking() -> void:
	if _thinking == null or not is_instance_valid(_thinking):
		_thinking = null
		return
	var t := _thinking
	_thinking = null
	t.set_process(false)
	if Ui.reduce_motion:
		t.queue_free()
		return
	var tw := t.create_tween()
	tw.tween_property(t, "modulate:a", 0.0, Ui.TIME["fast"])
	tw.tween_callback(t.queue_free)


## Silent log of a language-drift incident (Issue 4) — never shown to the player.
func _log_drift(snippet: String) -> void:
	DirAccess.make_dir_recursive_absolute("user://logs")
	var f := FileAccess.open("user://logs/lang_drift.log", FileAccess.READ_WRITE)
	if f == null:
		f = FileAccess.open("user://logs/lang_drift.log", FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line("[%s] cid=%s :: %s" % [Time.get_datetime_string_from_system(), GameState.cid(), snippet.left(140)])
	f.close()


## The narrator's own error channel. Art is never pushed through here: it is
## requested from the GM's `[[scene]]` / `[[portrait]]` tags via Art.ensure(),
## and the GM system prompt does not mention tools at all.
func _on_event(d: Dictionary) -> void:
	if d.get("type", "") == "error" or d.has("error"):
		if _gm_rt != null:
			_gm_rt.append_text("[color=%s]%s[/color]" % [Ui.c("danger").to_html(false), _bb(str(d.get("error", "stream error")))])


## No narrator, no second path — so say so where the player is already looking,
## and name the missing thing and where it goes. Not a push_error only a
## developer reads.
func _on_narrator_missing(reason: String) -> void:
	if _gm_rt == null:
		return
	_gm_rt.append_text("\n[color=%s]The storyteller has no voice yet — %s.[/color]\n" % [
		Ui.c("danger").to_html(false), _bb(reason)])
	_gm_rt.append_text("[color=%s]Drop a .gguf model into %s and restart.[/color]\n" % [
		Ui.c("ink_soft").to_html(false),
		_bb(ProjectSettings.globalize_path(LocalGM.MODEL_DIR))])


func _on_done(_ok: bool) -> void:
	# The stream carries whether it ever STARTED, and this dropped it on the
	# floor: an engine that never came up produced the same message as a model
	# that answered with nothing ("the storyteller loses the thread"). That is a
	# wrong diagnosis pointed at the wrong component — for someone who just ran
	# the installer it is the difference between "wait a moment" and "your engine
	# is not running". Retrying also burns the empty-retry budget for nothing.
	if not _ok and _acc.strip_edges() == "":
		Art.hold = false
		Mode.busy = false
		_send_btn.disabled = false
		_dismiss_thinking()
		if _gm_rt != null:
			_gm_rt.clear()
			_gm_rt.append_text("[color=%s][i]The table is empty — Mythforge cannot reach its engine.[/i][/color]\n%s" % [
				Ui.c("danger").to_html(false),
				"[color=%s]Check that the Mythforge launcher is running, then strike again.[/color]" % Ui.c("ink_dim").to_html(false)])
		_offer_retry()
		return
	# Language guard first: a short reply may never have hit the gate threshold.
	if _lang_gate:
		_open_language_gate()
	if _lang_drifted:
		_lang_drifted = false
		_lang_retry += 1
		# Drop the silent (drifted) bubble and strike again, harder-anchored.
		var row := _gm_rt.get_parent().get_parent() if _gm_rt != null else null
		if row != null and row.get_parent() == _thread:
			row.queue_free()
		_gm_rt = null
		var orig := _last_framed
		_stream("[SYSTEM: your previous reply was in the wrong language. Respond ONLY in %s, from the first word.]\n%s" % [GameState.language(), orig])
		_last_framed = orig  # a later Retell uses the clean framing, not the anchor
		return
	# An EMPTY reply used to end here in a dead bubble — the opening scene of an
	# adventure could simply fail (playtest #14). Only language drift had a
	# retry. Now silence gets one quiet second attempt, and if it fails again
	# the player is handed a way forward instead of a full stop.
	if _acc.strip_edges() == "" and _empty_retry < 1:
		_empty_retry += 1
		var row0 := _gm_rt.get_parent().get_parent() if _gm_rt != null else null
		if row0 != null and row0.get_parent() == _thread:
			row0.queue_free()
		_gm_rt = null
		_stream(_last_framed)
		return
	_empty_retry = 0
	Art.hold = false   # the brush may have the card back
	Mode.busy = false
	_send_btn.disabled = false
	_dismiss_thinking()   # a silent/failed turn must never strand the wait
	var tail: Dictionary = Tags.parse(_acc.substr(_shown))
	if _gm_rt != null:
		if str(tail["clean"]) != "":
			_gm_rt.append_text(_bb(tail["clean"]))
		if _acc.strip_edges() == "":
			_gm_rt.clear()
			_gm_rt.append_text("[color=%s][i]The storyteller loses the thread — the local mind may be busy.[/i][/color]"
				% Ui.c("ink_dim").to_html(false))
			_offer_retry()
	if not GameState.is_dm():
		_scroll_bottom()  # pure conversation: no tags, no rolls, no chronicling
		return
	# The founding contract, once, right after the narrator first speaks — and
	# only for a reply that actually arrived, so a failed engine never teaches.
	if _acc.strip_edges() != "":
		_coach("contract",
			"The narrator writes what happens; the table owns every number. "
			+ "It cannot set your HP, decide a roll or declare a success — which is why the numbers on your sheet can be trusted.",
			"scroll")
	var parsed: Dictionary = Tags.parse(_acc)
	await _apply_world_tags(parsed["tags"])    # state — the deterministic domain
	_apply_presentation_tags(parsed["tags"])   # presentation only — never state
	_last_scene = str(parsed["clean"])
	var check: Dictionary = Tags.check_from_tags(parsed["tags"])
	if check.is_empty():
		check = Tags.detect_check(_last_scene)
	check = Rules.legal_check(check, int(GameState.sheet().get("hpMax", 10)))
	# In a fight the board hurts people, and a page that tells a round asks for nothing.
	if _told_round or (Combat.active() and str(check.get("type", "")) == "damage"):
		check = {}
	# BT-14: the narrator took it for an attack where the read before the turn did not.
	# One loose die with nobody at the end of it is not a fight; the board is.
	if str(check.get("type", "")) == "attack" and not Combat.active() and not _told_round:
		var foes := await _foes_of(_last_player_msg, _last_scene, true)
		if foes != "":
			await _break_out(foes, "", _last_player_msg)
		check = {}      # and with nobody to hit there is nothing to roll
	Chronicle.record(_last_player_msg, str(parsed["clean"]))
	# NOTE: "\b" in a GDScript literal is a backspace char, not a regex word
	# boundary — the pattern must be "\\bTHE END\\b" or completion never fires.
	if RegEx.create_from_string("\\bTHE END\\b").search(str(parsed["clean"])) and not GameState.clock().get("done", false):
		Sfx.play("chime")
		Sfx.play("sting")
		var fin_rt := _bubble("gm")
		fin_rt.append_text("%s [color=%s][b]THE TALE IS COMPLETE[/b][/color]
[i]This campaign has reached its end — the world remembers. Free roam continues if you keep talking, or return to the menu for a new tale.[/i]" % [Ui.ico("banner", 20), Ui.c("gold_soft").to_html(false)])
		var clk := GameState.clock()
		clk["done"] = true  # flags the Chronicles cover with a "complete" badge
		GameState.save_kind("clock", clk)
		_save_snapshot()  # auto-chronicle the finale so the ending is always kept
	_set_check(check)
	_decorate_speaker(_gm_rt, str(parsed["clean"]))
	_scroll_bottom()


## BG3 intimacy (docs/rituals/Dialogue.md): when a codex-known face speaks
## inside the GM's beat — their name near quoted speech — seat their painted
## portrait beside the words. Heuristic, engine-side; first match wins.
func _decorate_speaker(rt: RichTextLabel, clean: String) -> void:
	if rt == null or not (GameState.state.get("codex") is Array):
		return
	var panel := rt.get_parent()
	var row := panel.get_parent() if panel != null else null
	if not (row is HBoxContainer) or row.get_child_count() != 2:
		return
	for n in GameState.state.get("codex", []):
		if not (n is Dictionary):
			continue
		var nm := str(n.get("name", "")).strip_edges()
		if nm.length() < 3:
			continue
		var idx := clean.find(nm)
		if idx < 0:
			continue
		var window := clean.substr(maxi(0, idx - 80), nm.length() + 160)
		if not (window.contains("\"") or window.contains("“") or window.contains("”")):
			continue
		var chip := MythPortrait.new(38, "amethyst")
		chip.set_portrait(Art.round_tex(Art.npc_key(nm)), nm.left(1).to_upper())
		chip.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		chip.tooltip_text = "%s — %s" % [nm, str(n.get("role", ""))] if str(n.get("role", "")) != "" else nm
		row.add_child(chip)
		row.move_child(chip, 0)
		return


# ── World tags → state ───────────────────────────────────────────────────────
func _apply_world_tags(tags: Array) -> void:
	# Rumour first: a place the prose merely NAMES is charted before any tag runs,
	# so a [[scene]] that then moves the player finds it already known rather than
	# creating it twice.
	_hear_named_places()
	var fights: Array = []      # [foes, how]: begun when every tag has had its say on where you are
	for t in tags:
		var a: Dictionary = t["attrs"]
		if _told_round and str(t["name"]) in ["gold", "loot", "xp"]:
			continue      # what a fight pays is counted already: the page only tells it
		match str(t["name"]):
			"gold":
				var delta := int(str(a.get("delta", "0")).replace("+", ""))
				if delta != 0:
					var total := GameState.add_gold(delta)
					Sfx.play("chime")
					_say_system("%s %+d — purse now %d" % [GameState.currency(), delta, total], "coins")
			"loot":
				var nm := str(a.get("name", "")).strip_edges()
				var rarity := str(a.get("rarity", "common"))
				var qty := maxi(1, int(a.get("qty", 1)))
				# World-true loot: a generic drop (empty name, an explicit roll, or
				# a placeholder like "treasure") pulls a real item from the compiled
				# catalogue, so it arrives already painted, named and stat-blocked.
				var rolled := {}
				if nm == "" or str(a.get("roll", "")) != "" or nm.to_lower() in ["treasure", "loot", "salvage", "an item", "some loot"]:
					rolled = Compiler.roll_item(GameState.world_id())
				if not rolled.is_empty():
					nm = str(rolled.get("name", nm))
					rarity = str(rolled.get("rarity", rarity))
					GameState.add_catalogue_item(rolled, qty)
				elif nm != "":
					GameState.add_item(nm, rarity, qty)
					Art.ensure_item_icon(nm)
				if nm != "":
					_show_loot(nm, rarity, rolled)
			"spell-learned":
				var sp := str(a.get("name", "")).strip_edges()
				if sp != "" and GameState.learn_spell(sp):
					_say_system("You learn %s" % sp, "book")
			"lore":
				var lt := str(a.get("title", "")).strip_edges()
				if lt != "" and GameState.add_lore(str(a.get("cat", a.get("category", "Discoveries"))).strip_edges(), lt, str(a.get("note", a.get("body", ""))).strip_edges()):
					_say_system("The Lore Book records a new entry: %s." % lt)
			"npc":
				GameState.record_npc(a)  # a structured Character Resource (A4)
			"relate":
				GameState.relate(str(a.get("name", "")), int(str(a.get("bond", a.get("delta", "0"))).replace("+", "")), str(a.get("note", "")))
			"time":
				# The divider is no longer printed here: advance_time() emits
				# day_changed and _on_day_changed draws it, so a rest and a
				# travel get the same line this tag used to get alone. Time that
				# passes WITHIN a day still says so, because that is news too.
				var before_day := int(GameState.clock().get("day", 1))
				GameState.advance_time(maxi(1, int(a.get("advance", 1))))
				var c: Dictionary = GameState.clock()
				if int(c.get("day", 1)) == before_day:
					_say_system("%s, day %d" % [GameState.TIMES[int(c["ti"])], int(c["day"])], "hourglass")
			"xp":
				var r: Dictionary = GameState.award_xp(int(str(a.get("delta", a.get("amount", "0"))).replace("+", "")), str(a.get("reason", "")))
				if str(r["note"]) != "":
					_say_system(str(r["note"]).replace("*", ""))
			"combat-start":
				if not _told_round:      # telling a round may not bring more of them into it
					fights.append([str(a.get("foes", a.get("foe", "Enemy"))), "open"])
			"combat-end":
				# Yours to talk your way to. Told what the dice did, the narrator may not
				# send home a foe that is still fighting because another one ran.
				if not _told_round or Combat.all_routed():
					_end_combat()
			"scene":
				var place := str(a.get("place", "")).strip_edges()
				if place != "":
					_track_here(place)  # prose moves the pin on the chart
					if not _conjuring:
						_repaint_scene(place)
			# THE GM IS THE WORLD'S MINI-GOD. When the story walks somewhere
			# nobody planned, a place comes into being — and the engine decides
			# whether it may. Deliberately NOT folded into [[scene]]: moving to a
			# place and creating one are different acts, and sharing a code path
			# is how "go to the tavern" would quietly charter a second tavern.
			"place":
				_gm_makes_place(a)
			"site":
				_gm_makes_site(a)
			"trouble":
				_gm_makes_trouble(a)
			"clock":
				_gm_ticks_clock(a)
			"uncover":
				_gm_uncovers(a)
			"clue":
				_gm_finds_clue(a)
			"region":
				_gm_makes_region(a)
			"road":
				_gm_makes_road(a)
			"companion":
				var cn := str(a.get("name", "")).strip_edges()
				if not bool(GameState.rule("companions", true)):
					_say_system("The table rules bar companions — %s walks their own road." % (cn if cn != "" else "the stranger"), "shield")
				elif cn != "":
					var note := GameState.add_companion(cn, str(a.get("role", "")))
					if note != "":
						Sfx.play("chime")
						_say_system(note.replace("*", ""))
	# A page that tells a fight that is over may not open the next: "the thieves who
	# attacked you" stood up as a foe called Thieves Who.
	if not Combat.active() and fights.is_empty() and not _told_round:
		var foe := Tags.detect_combat_start(Tags.parse(_acc)["clean"])
		if foe != "":
			if foe != "Enemy":      # as many as the page says, and never a friend of yours
				foe = Chronicle.foes_from(foe, str(Tags.parse(_acc)["clean"]))
			fights.append([foe, "close"])      # the page has them springing at you
	for f in fights:
		await _break_out(f[0], f[1])
	_render_sheet()


## A3 — presentation tags: the AI SUGGESTS how the moment looks and sounds.
## HARD RULE: this routes ONLY to presentation systems (the mood wash, Sfx).
## It must never touch GameState / Combat / Rules — state stays the sole domain
## of _apply_world_tags, so the determinism guarantee is preserved.
const _MOODS := {
	"calm": Color(0.03, 0.06, 0.12, 0.10), "warm": Color(0.26, 0.12, 0.03, 0.15),
	"tense": Color(0.10, 0.05, 0.15, 0.22), "eerie": Color(0.04, 0.15, 0.09, 0.20),
	"somber": Color(0.05, 0.06, 0.10, 0.28), "dread": Color(0.12, 0.02, 0.05, 0.30),
	"triumphant": Color(0.30, 0.22, 0.05, 0.14), "neutral": Color(0, 0, 0, 0),
}


func _apply_presentation_tags(tags: Array) -> void:
	for t in tags:
		var a: Dictionary = t["attrs"]
		match str(t["name"]):
			"mood":
				_mood_tint(str(a.get("tone", a.get("value", ""))))
			"music":
				Sfx.cue(str(Sfx.CUES.get(str(a.get("cue", a.get("track", ""))).to_lower(), "")))
			"sfx", "sound":
				var s := _sfx_for_cue(str(a.get("cue", a.get("name", ""))))
				if s != "":
					Sfx.play(s)
			# "portrait" / "camera": parsed and reserved — consumers land in a later slice.


func _mood_tint(tone: String) -> void:
	if _mood_layer == null:
		return
	var c: Color = _MOODS.get(tone.to_lower(), Color(0, 0, 0, 0))
	if Ui.reduce_motion:
		_mood_layer.color = c
	else:
		create_tween().tween_property(_mood_layer, "color", c, 1.5)


func _sfx_for_cue(cue: String) -> String:
	var c := cue.to_lower()
	if c in ["impact", "hit", "blow", "strike", "clash"]:
		return "hit"
	if c in ["chime", "reveal", "magic", "shimmer", "discovery"]:
		return "chime"
	if c in ["tension", "sting", "alarm", "danger", "dread"]:
		return "sting"
	return ""  # unknown cue → nothing, rather than a wrong sound


## BT-15: a fight the page itself began. The same page may have walked you there, and the
## ground is laid from where you stand: read that first (half a second), not after.
func _break_out(foes: String, how := "open", said := "") -> void:
	if not Combat.active():
		var tale := GameState.cid()
		Mode.busy = true
		_send_btn.disabled = true
		await Chronicle.read_spot(_last_player_msg, str(Tags.parse(_acc)["clean"]))
		if not is_inside_tree() or GameState.cid() != tale:
			return      # they left while it read
		Mode.busy = false
		_send_btn.disabled = false
	_start_combat(foes, how, said)


## `how`: see `Combat.OPENINGS`. `said`: the player's own words, when they began it.
func _start_combat(foes: String, how := "open", said := "") -> void:
	var crept := -1
	if said != "":
		var o := Tags.opening_of(said)
		how = o["how"]
		if o["creeps"]:
			crept = int(Rules.resolve_check({"ability": "DEX", "skill": "Stealth"}, GameState.sheet(), GameState.inv())["total"])
	var first := true
	_live_said = []
	Combat.mustering = true
	for part in foes.split(","):
		var nm := part.strip_edges()
		var count := 1
		var xm := RegEx.create_from_string("(?i)^(.*?)\\s*[x×]\\s*(\\d+)$").search(nm)
		if xm:
			nm = xm.get_string(1).strip_edges()
			count = clampi(int(xm.get_string(2)), 1, 6)
		if nm == "":
			continue
		for i in count:
			var label := nm.capitalize() if count == 1 else Combat.one_of(nm.capitalize(), i)
			if first:
				Sfx.play("sting")
				var line := Combat.enter(label)
				if line != "":
					_say_system(line.replace("*", ""))
				_coach("combat",
					"Steel is out. From here the board keeps initiative, reach and armour — "
					+ "pick a target on it rather than describing the swing, and the table works out the rest.",
					"sword")
				first = false
			else:
				Combat.add_foe(label)
	var heard := Combat.open_as(how, crept) if not first and Combat.active() else ""
	if heard != "":
		_say_system(heard, "die")
	Combat.mustering = false
	Combat.changed.emit()
	# THE MODE CHANGES HERE, AT THE CAUSE. It used to change only inside
	# `_render_combat`, which made entering Combat a side effect of DRAWING —
	# so the FSM's own map never described how a fight begins, and every
	# transition out of a conversation was logged as undeclared. The renderer
	# keeps its guard as a backstop; from here it is a no-op.
	#
	# Not from Death, GameOver or LevelUp: those already own the fight, or the
	# run is over, and forcing Combat over them steals a death save.
	if Combat.active() and not Mode.fight_owned():
		Mode.enter("Combat")
	_render_combat()


var _left_behind := ""      # what the fight that just ended gave or cost, for the page that tells it


## `tended`: somebody has time for the dying. Not when you ran, or nobody is left up.
func _end_combat(tended := true) -> void:
	Mode.enter("Exploration")
	var beaten := Combat.won()
	var fell := Combat.is_dead(Combat.combatant("pc"))
	var again := GameState.on_loan()
	var hung := BattleRoom.after(Combat.data().get("combatants", []).filter(func(m): return m.get("side") == "enemy"), beaten,
		int(GameState.sheet()["hp"]), int(GameState.sheet()["hpMax"]), Combat.body, preload("res://scenes/combat/board_3d.gd").trophy_of)
	var r: Dictionary = Combat.finish(tended)
	var rite := GameState.end_rite(beaten)
	if rite != "":
		_say_system(rite, "flame")
	if fell and not (beaten and again and not GameState.on_loan()):      # winning your life back outranks losing it
		if again:
			if GameState.fall_on_loan():
				_say_system("You fall, and get up again. It cost you %d of the days you had left." % GameState.LOAN_FALL, "skull")
		else:
			GameState.lay_low("pc")
	if fell and not GameState.tale_over():
		GameState.apply_hp(9999)
	_arm("")   # after it is over: putting a spell away redraws a fight that is still on
	if str(r["note"]) != "":
		_say_system(str(r["note"]).replace("*", ""))
	if beaten:
		Sfx.cue("victory")
	var won: Dictionary = r["spoils"]
	_left_behind = ""
	if str(won.get("line", "")) != "":
		_say_system(str(won["line"]), "coins")
		_left_behind = "\n[%s That is all there is to take.]" % won["line"]
		Sfx.play("chime")
	for it in won.get("items", []):
		if str(it.get("rarity", "common")) != "common":
			_show_loot(str(it["name"]), str(it["rarity"]), it)
	if not hung.is_empty():
		_say_system(" ".join(hung), "medal")
	if str(r["robbed"]) != "":
		_say_system(str(r["robbed"]), "skull")
		_left_behind = "\n[%s]" % str(r["robbed"])
	_render_combat()
	_render_sheet()
	if GameState.tale_over():      # whoever won it
		_epitaph()


## You are down, and so is everyone with you: the last saves decide who wakes up.
func _nobody_left() -> void:
	if not Combat.pc_down().is_empty():
		_render_combat()      # not decided yet: the next save is due
		return
	var died := Combat.is_dead(Combat.combatant("pc"))
	var notes := "\n".join(_round_gm).replace("*", "")
	_round_gm = []
	_end_combat(false)
	var end := "They left me for dead. It is hours later and they are gone. I come round alone where I fell, barely alive%s." % (
		", and the first thing I notice is what they took off me: %s" % _left_behind.get_slice(" took ", 1).get_slice(". Beat", 0).replace("your ", "my ") if _left_behind.contains(" took ") else "")
	var over: bool = Mode.state == "GameOver"      # asked of the mode: a permadeath table has wiped the rest
	if over:
		end = "I am dead, and this time it is for good. Narrate my final moment with the weight it deserves, and nothing after it."
	elif died:
		end = "I am dead. And then my eyes open: something let me go for a few days, and will want me back. Narrate the dying, and the waking."
	_last_player_msg = notes
	_told_round = true
	_stream(Composer.envelope("%s\n[The fight is lost: nobody on my side was left standing. %s%s]" % [notes, end, "" if over else GameState.here_pin()]))


## The tale is over: what this run amounted to. A permadeath table seals the save.
func _epitaph() -> void:
	if Mode.state == "GameOver":
		return
	Mode.enter("Death")
	Mode.enter("GameOver")
	var s := GameState.sheet()
	var c: Dictionary = GameState.clock()
	var rt := _bubble("gm")
	rt.append_text("%s [color=%s][b]HERE ENDS THE TALE OF %s[/b][/color]\nLevel %d %s %s · survived to day %d · %d XP · %d %s in the purse\n[i]The dice remember what the living forget.[/i]" % [Ui.ico("skull", 20),
		Ui.c("danger").to_html(false), _bb(str(s.get("name", "?")).to_upper()),
		int(s.get("level", 1)), _bb(str(s.get("race", ""))), _bb(GameState.class_title(str(s.get("cls", "")))),
		int(c.get("day", 1)), int(s.get("xp", 0)), int(s.get("gold", 0)), GameState.currency()])
	if bool(GameState.rule("permadeath", false)):
		_say_system("Permadeath — this save is being sealed into the archive.", "skull")
		GameState.wipe_adventure(GameState.cid())
		return
	_say_system("The world goes on without them, and has room for another hero." if GameState.twin_of("pc") == "" else GameState.twin_line("pc"), "flame")


## Hold the rite for one of the dead: the price is paid, and what holds them comes.
func _hold_rite(nm: String) -> void:
	if not Mode.can("send_message") or Combat.active():
		return
	var r: Dictionary = GameState.begin_rite(nm)
	if r.has("why"):
		Sfx.ui("ui_deny")
		_say_system(str(r["why"]), "skull")
		return
	_render_sheet()
	_say_system(str(r["line"]), "flame")
	_start_combat(str(r["foes"]))
	_last_player_msg = str(r["line"])
	_stream(Composer.envelope("[%s They are on the field already. Describe the rite and what comes in 3 sentences, and stop before the first blow.]" % r["line"]))


# ── The level-up ceremony — extracted to scenes/ui/levelup_window.gd (A0 #4).
## The play screen keeps the mode bracket and the aftermath: dice menu rebuild,
## re-render, the announcement, and the skill-tree reward beat.
func _level_up_ceremony(from_level: int, to_level: int) -> void:
	# NOT OVER AN EPITAPH. GameOver still allows send_message, so a GM reply after
	# the tale ends can award XP and land here — and the run is finished. The XP is
	# already banked on the sheet by `award_xp`; only the ceremony is refused.
	if Mode.state == "GameOver":
		return
	var prev_mode: StringName = Mode.state
	Mode.enter("LevelUp")
	var win := preload("res://scenes/ui/levelup_window.gd").new()
	win.from_level = from_level
	win.to_level = to_level
	win.sheet_changed.connect(_render_sheet)
	win.ceremony_done.connect(func(lvl: int, gains: Array):
		Mode.enter(prev_mode)
		_build_dice_menu()
		_render_sheet()
		if not gains.is_empty():
			_say_system("Level %d: you gain %s." % [lvl, ", ".join(gains)], "star")
		GameState.remember_adventure()   # a level is worth resuming from
		# MIL §13 — the world stops for this. State is already committed, so a
		# skipped ceremony can never desync; when it ends the Destiny page
		# opens with the new star flaring.
		var s := GameState.sheet()
		var rite := MythCeremony.play(self, {
			"title": "Level %d" % lvl,
			"line": ("You gain %s." % ", ".join(gains)) if not gains.is_empty() else "%s grows stronger." % str(s.get("name", "the hero")),
			"art": Art.round_tex(Art.hero_key(), 256),
			"sound": "levelup",
			"weight": "major",
		})
		rite.finished.connect(func(): _open_character_screen("Destiny", lvl)))
	add_child(win)
	win.popup_centered()


# ── The dice moment ──────────────────────────────────────────────────────────
func _animate_die(sides: int, final_roll: int, caption: String) -> void:
	var num: Label = $DieLayer/DiePanel/Box/Num
	var cap: Label = $DieLayer/DiePanel/Box/Caption
	cap.text = caption
	_die_layer.visible = true
	Sfx.play("dice")
	for i in 11:
		num.text = str(randi_range(1, sides))
		await get_tree().create_timer(0.05 + i * 0.012).timeout
	num.text = str(final_roll)
	await get_tree().create_timer(0.75).timeout
	_die_layer.visible = false


# ── Rolls ────────────────────────────────────────────────────────────────────
func _set_check(check: Dictionary) -> void:
	# The save you owe is not the narrator's to clear: a page told while you lay dying
	# took the bar away, and with it the only way on.
	if _pending_check.get("type", "") == "death" and check.get("type", "") != "death" and not Combat.pc_down().is_empty():
		return
	# R11-01 — while a fight is live, the ENGINE rolls attacks.
	#
	# The GM narrates "make an attack roll"; tag_parser reports an attack check,
	# and this raised a generic d20 bar. A generic check has no target, no reach,
	# no AC, no damage and no action economy — so a natural 20 landed on a foe
	# 55 ft away and left him on full HP. Combat.player_attack() does all of
	# that correctly and was simply never the code that ran.
	#
	# The parser is right to report what it saw; the decision belongs here,
	# where the game knows a fight is on. Suppressed, not silently: the action
	# bar's Attack is the affordance, so say so.
	if not check.is_empty() and str(check.get("type", "")) == "attack" and Combat.active():
		_pending_check = {}
		_roll_bar.visible = false
		_say_system("Choose your target on the board — the table keeps the tally now.")
		return
	_pending_check = check
	_roll_bar.visible = not check.is_empty()
	if check.is_empty():
		return
	# The beat the backlog named: the narrator has just asked for something the
	# player has never been asked for, and a bar appeared. Say who rolls.
	_coach("check",
		"The narrator may ask for a roll — it is not allowed to decide one. "
		+ "Press the bar (or Space): the table rolls the d20 and adds the bonus your sheet earned.")
	var sheet := GameState.sheet()
	if check.get("type", "") == "attack":
		_roll_bar.icon = Ui.ico_tex("sword")
		_roll_bar.text = "Roll to hit  d20 %+d%s" % [Rules.attack_mod(sheet, GameState.inv()),
			("  vs AC %d" % int(check["ac"])) if check.get("ac") != null else ""]
	elif check.get("type", "") == "damage":
		_roll_bar.icon = Ui.ico_tex("die")
		_roll_bar.text = "Roll %s  %dd%d%s" % ["healing" if check.get("heal", false) else "damage",
			int(check["n"]), int(check["sides"]),
			(" %+d" % int(check["bonus"])) if int(check.get("bonus", 0)) != 0 else ""]
	else:
		_roll_bar.icon = Ui.ico_tex("die")
		_roll_bar.text = "Roll %s  d20 %+d%s" % [Rules.check_label(check),
			Rules.check_mod(sheet, check),
			(("  vs DC %d" % int(check["dc"])) if check.get("dc") != null else "") + ("  at disadvantage" if Rules.hampered(sheet) else "")]


func _roll_pending() -> void:
	if _pending_check.is_empty() or not (Mode.can("roll") or Mode.can("death_save")):
		return
	var check := _pending_check
	_pending_check = {}
	_set_check({})
	if check.get("type", "") == "death":
		var dr: Dictionary = Combat.death_save()
		if dr.is_empty():
			return
		await _animate_die(20, 20 if bool(dr["revived"]) else randi_range(1, 20), "death save")
		_render_sheet()
		_say_me(_md(str(dr["msg"])))
		_round_gm.append(str(dr["msg"]))
		if bool(dr["revived"]):
			_render_combat()      # on your feet, and it is still your turn
		elif Combat.standing():
			_run_round()          # the fight goes on around you
		else:
			_nobody_left()
		return
	if _insp_armed and str(check.get("adv", "")) == "" and check.get("type", "") != "damage":
		check["adv"] = "adv"
		_insp_armed = false
		GameState.spend_inspiration()
		_say_system("Inspiration spent — advantage.", "star")
	var res: Dictionary = Rules.resolve_check(check, GameState.sheet(), GameState.inv())
	if int(res.get("roll", 0)) == 20 and GameState.grant_inspiration():
		Sfx.play("chime")
		_say_system("A natural 20 — you gain Inspiration.", "star")
	var caption := "d%d" % int(res.get("sides", 20))
	if check.get("type", "") == "damage":
		caption = "%dd%d" % [int(check["n"]), int(check["sides"])]
	await _animate_die(int(res.get("sides", 20)), int(res.get("roll", res["total"])), caption)
	if check.get("type", "") == "damage":
		GameState.apply_hp(int(res["total"]) if check.get("heal", false) else -int(res["total"]))
		_render_sheet()
	_say_me(_md(str(res["text"])))
	# A ROLL AGAINST THE TOWN'S TROUBLE MOVES ITS CLOCK. The GM marks the check;
	# the dice decide which way. Said before the stream so the GM's next context
	# already carries the clock where the roll left it.
	# `take_engaged` is the fallback the real narrator needs: it does not write
	# trouble=1 (measured, 0 of 4 turns), so a roll made while the turn-read saw the
	# player working the trouble counts too.
	if check.has("dc") and (bool(check.get("trouble", false)) or GameState.take_engaged(GameState.here())):
		GameState.work_trouble(GameState.here(), int(res["total"]) >= int(check["dc"]))
	_last_player_msg = str(res["text"])
	_stream(Composer.envelope(str(res["text"])))


## 🎲 Roll-anything menu: every skill (with your real modifier) + raw abilities.
## THE DICE MENU'S IDS, in one place. `_build_dice_menu` writes them and
## `_free_check` reads them, and until 2026-08-14 both did it with bare integers
## — two functions agreeing on `903` by hand. That is the exact shape that cost
## this project a stranded `Mode.busy` and a clobbered combat mode in the same
## week, and it is worse here because a renumbering would not fail: the menu item
## would simply fall through to the ability-check path and roll a d20 at you.
##
## The two BLOCKS stay ranges rather than becoming enums, because each carries a
## payload: a recipe id is its index into `Rules.tables.recipes`, and a tray id
## is the die's own face count. The arithmetic is the point.
##
## Skills and raw abilities take small sequential ids from `idx`, which is why
## the special blocks start at 700 — self_check asserts that gap rather than
## trusting it.
const DICE_LEARN_SPELL := 900
const DICE_RECRUIT := 901
const DICE_CRAFT := 902
const DICE_INSPIRATION := 903
const DICE_EXPRESSION := 909
const DICE_RECIPE_BASE := 700   # + index into Rules.tables.recipes
const DICE_RECIPE_END := 800
const DICE_TRAY_BASE := 910     # + the die's face count


func _build_dice_menu() -> void:
	var pop: PopupMenu = $Margin/Split/ChatBox/Input/Dice.get_popup()
	pop.clear()
	var s := GameState.sheet()
	var skills := Rules.SKILL2AB.keys()
	skills.sort()
	var idx := 0
	for k in skills:
		var prof: bool = k in s.get("profSkills", [])
		var mod := Rules.ability_mod(int(s["abilities"].get(Rules.SKILL2AB[k], 10))) + (Rules.prof_bonus(s) if prof else 0)
		pop.add_item("%s  %+d%s" % [str(k).capitalize(), mod, "  ●" if prof else ""], idx)
		pop.set_item_metadata(idx, {"skill": k})
		idx += 1
	pop.add_separator("Raw ability")
	idx += 1
	for a in Rules.ABILITIES:
		pop.add_item("%s  %+d" % [a, Rules.ability_mod(int(s["abilities"].get(a, 10)))], idx)
		pop.set_item_metadata(idx, {"abil": a})
		idx += 1
	pop.add_separator("Raw dice")
	idx += 1
	for sides in [4, 6, 8, 10, 12, 20, 100]:
		pop.add_item("d%d" % sides, DICE_TRAY_BASE + sides)
		idx += 1
	pop.add_icon_item(Ui.ico_tex("die"), "Roll an expression… (2d6+3)", DICE_EXPRESSION)
	pop.add_separator("Ask the GM")
	idx += 2
	pop.add_icon_item(Ui.ico_tex("book"), "Learn a spell…", DICE_LEARN_SPELL)
	pop.add_icon_item(Ui.ico_tex("cups"), "Recruit an ally…", DICE_RECRUIT)
	pop.add_icon_item(Ui.ico_tex("hammer"), "Craft something…", DICE_CRAFT)
	# Recipes whose components sit in the pack craft deterministically (v2).
	var recipes: Array = Rules.tables.get("recipes", [])
	for ri in recipes.size():
		if recipes[ri] is Dictionary and GameState.recipe_ready(recipes[ri]):
			pop.add_icon_item(Ui.ico_tex("hammer"), "Craft: %s  (%s)" % [str(recipes[ri]["name"]),
				", ".join(recipes[ri]["components"])], DICE_RECIPE_BASE + ri)
	if bool(GameState.sheet().get("inspiration", false)):
		pop.add_icon_item(Ui.ico_tex("star"), "Spend Inspiration — advantage on your next roll", DICE_INSPIRATION)
	for mi in range(pop.item_count):
		if pop.get_item_icon(mi) != null:
			pop.set_item_icon_max_width(mi, 18)
			pop.set_item_icon_modulate(mi, Ui.c("gold_soft"))
	if not pop.id_pressed.is_connected(_free_check):
		pop.id_pressed.connect(_free_check)


func _free_check(id: int) -> void:
	if not (Mode.can("roll") or Mode.can("ask_gm")):
		return
	if id == DICE_LEARN_SPELL:
		_ask_gm("Learn a spell", "Which spell do you seek?",
			func(x): return "[I want to learn the spell %s. As GM, decide honestly if I could access it here and what it costs — gold, a favor, training time. If you grant it, say clearly that I learn it and tag [[spell-learned name=\"%s\"]].]" % [x, x])
		return
	if id == DICE_INSPIRATION:
		_insp_armed = true
		_say_system("Inspiration armed — your next roll has advantage.", "star")
		return
	# Recipe crafting: the engine consumes components and grants the result —
	# the GM only narrates the making. The id carries the recipe's index.
	if id >= DICE_RECIPE_BASE and id < DICE_RECIPE_END:
		var recipes: Array = Rules.tables.get("recipes", [])
		if id - DICE_RECIPE_BASE < recipes.size():
			var note := GameState.craft(str(recipes[id - DICE_RECIPE_BASE].get("name", "")))
			if note != "":
				Sfx.play("chime")
				_say_me(_md(note))
				_render_sheet()
				_build_dice_menu()  # the crafted recipe may no longer be ready
				_last_player_msg = note
				_stream(Composer.envelope("[%s Narrate the making briefly.%s]" % [note.replace("*", ""), GameState.here_pin()]))
		return
	# Raw dice tray: table candy, resolved and shown — the GM isn't bothered.
	if id >= DICE_TRAY_BASE:
		var sides := id - DICE_TRAY_BASE
		var r := randi_range(1, sides)
		await _animate_die(sides, r, "d%d" % sides)
		_say_system("You roll a d%d: %d." % [sides, r], "die")
		return
	if id == DICE_EXPRESSION:
		_open_dice_expression()
		return
	if id == DICE_CRAFT:
		_ask_gm("Craft something", "What do you try to make (and from what)?",
			func(x): return "[I try to craft: %s. Check my pack in the context — decide honestly if my materials and skills allow it, what it costs (time, gold, a roll), and if I succeed, grant it with [[loot name=\"...\"]] and take costs with [[gold delta=-N]]. You may also award raw crafting components as loot (Healing Herbs, Glass Vial, Oil Flask, Wood Branch, Rag Wick, Herb Bundle, Meat Cut, Bitterleaf, Ash Powder) — the engine crafts known recipes from them.]" % x)
		return
	if id == DICE_RECRUIT:
		_ask_gm("Recruit an ally", "Who do you ask to join you?",
			func(x): return "[I ask %s to join my party as a companion. Decide honestly from our history whether they agree — if they do, tag [[companion name=\"%s\"]].]" % [x, x])
		return
	var pop: PopupMenu = $Margin/Split/ChatBox/Input/Dice.get_popup()
	var meta = pop.get_item_metadata(pop.get_item_index(id))
	if meta == null:
		return
	var check := {}
	var label := ""
	if meta.has("skill"):
		check = {"ability": Rules.SKILL2AB[meta["skill"]], "skill": str(meta["skill"]).capitalize()}
		label = "%s check" % str(meta["skill"]).capitalize()
	else:
		check = {"ability": meta["abil"], "skill": ""}
		label = "%s check" % meta["abil"]
	if _insp_armed:
		check["adv"] = "adv"
		_insp_armed = false
		GameState.spend_inspiration()
		_say_system("Inspiration spent — advantage.", "star")
	var res: Dictionary = Rules.resolve_check(check, GameState.sheet(), GameState.inv())
	if int(res.get("roll", 0)) == 20 and GameState.grant_inspiration():
		Sfx.play("chime")
		_say_system("A natural 20 — you gain Inspiration.", "star")
	await _animate_die(20, int(res.get("roll", res["total"])), label)
	_say_me(_md(str(res["text"])))
	_last_player_msg = str(res["text"])
	# PY-7's first symptom: a successful Insight roll INSIDE Mercer's clinic was
	# answered by "You stand outside the dimly lit entrance of Vex's Den" — a new
	# place, no transition, and the roll's own outcome never narrated. A roll does
	# not move anybody.
	_stream(Composer.envelope("[I make a %s: I rolled %d. Narrate the outcome — set a DC if there was uncertainty.%s]" % [label, int(res["total"]), GameState.here_pin()]))


## The dice tray's free expression — "2d6+3" resolved at the table, which the
## GM is never told about. Thirty lines of dialog that had no business inside a
## menu-id router; it reaches nothing but `_say_system`.
func _open_dice_expression() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "Roll dice"
	dlg.ok_button_text = "Roll"
	var expr_in := LineEdit.new()
	expr_in.placeholder_text = "2d6+3"
	expr_in.custom_minimum_size = Vector2(220, 0)
	dlg.add_child(expr_in)
	add_child(dlg)
	dlg.popup_centered()
	expr_in.grab_focus()
	dlg.confirmed.connect(func():
		var m := RegEx.create_from_string("(?i)^\\s*(\\d*)d(\\d+)\\s*([+-]\\s*\\d+)?\\s*$").search(expr_in.text)
		dlg.queue_free()
		if m == null:
			_say_system("That's not a dice expression — try 2d6+3.")
			return
		var n := maxi(1, int(m.get_string(1)) if m.get_string(1) != "" else 1)
		var die_sides := clampi(int(m.get_string(2)), 2, 1000)
		var mod := int(m.get_string(3).replace(" ", "")) if m.get_string(3) != "" else 0
		var total := mod
		var rolls: Array[String] = []
		for i in mini(n, 40):
			var one := randi_range(1, die_sides)
			total += one
			rolls.append(str(one))
		_say_system("You roll %s: [%s]%s = %d." % [expr_in.text.strip_edges(), ", ".join(rolls),
			(" %+d" % mod) if mod != 0 else "", total], "die"))
	dlg.close_requested.connect(dlg.queue_free)


## A one-line ask that the GM adjudicates (learn a spell, recruit an ally).
func _ask_gm(title: String, placeholder: String, frame: Callable) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = title
	dlg.ok_button_text = "Ask"
	var input := LineEdit.new()
	input.placeholder_text = placeholder
	input.custom_minimum_size = Vector2(360, 0)
	dlg.add_child(input)
	add_child(dlg)
	dlg.popup_centered()
	input.grab_focus()
	dlg.confirmed.connect(func():
		var x := input.text.strip_edges()
		dlg.queue_free()
		if x == "" or Mode.busy:
			return
		_say_me(_bb("I ask about: %s" % x))
		_last_player_msg = "I ask about " + x
		_stream(Composer.envelope(str(frame.call(x)))))


## 🎒 The pack lives in THE MENU's Gear tab now — one place for all of it.
func _open_inventory() -> void:
	_open_character_screen("Gear")


# ── Sheet actions ────────────────────────────────────────────────────────────
func _on_sheet_action(meta) -> void:
	var parts := str(meta).split(":", true, 1)
	if not Mode.can("panels"):
		return
	if parts.size() == 1:
		parts = [parts[0], ""]
	var note := ""
	var tell_gm := false
	match parts[0]:
		"dest":
			_open_character_screen("Destiny")
			return
		"record":
			_open_character_screen()
			return
		"cast":
			if bool(Combat.data().get("active", false)):   # in a fight it is cast by the fight's rules
				if _castable().has(parts[1].uri_decode()):
					_cast_in_combat(parts[1].uri_decode())
				else:
					_say_system("%s is no use in this fight, or you have too little %s." % [parts[1].uri_decode(), GameState.mana_word()])
				return
			note = GameState.cast_spell(parts[1].uri_decode())
			tell_gm = not note.begins_with("✋")
		"equip":
			note = GameState.toggle_equip(parts[1])
		"sell":
			note = GameState.sell_item(parts[1])
			tell_gm = true
		"feat":
			var key := parts[1].uri_decode()
			if Combat.active():
				_on_combat_action(str(meta))
				return
			var why := GameState.feature_why(key)
			note = GameState.use_feature(key) if why == "" else "✋ " + why
			tell_gm = why == ""
		"portrait":
			_conjure_portrait(parts[1].uri_decode())
			return
		# Every one of these is a tab in the menu now — open it there.
		"tune", "snap":
			_open_character_screen("The Table")
			return
		"chron":
			_open_character_screen("Chronicle")
			return
		"atlas", "map":
			_open_character_screen("Atlas")
			return
		"travel":
			_travel_to(parts[1].uri_decode())
			return
		"snaprecall":
			_recall_snapshot(parts[1].uri_decode())
			return
		"haggle":
			var hres: Dictionary = Rules.resolve_check({"ability": "CHA", "skill": "Persuasion", "dc": 12}, GameState.sheet(), GameState.inv())
			await _animate_die(20, int(hres.get("roll", 10)), "Persuasion")
			_shop_markup = 0.8 if int(hres["total"]) >= 12 else 1.1
			_say_me(_md(str(hres["text"])))
			_say_system("The keeper %s." % ("softens — a fifth off everything" if _shop_markup < 1.0 else "bristles — prices nudge up"))
			_open_shop()
			return
		"buy":
			var bits := parts[1].split("|")
			var price := int(bits[1]) if bits.size() > 1 else 0
			if int(GameState.sheet().get("gold", 0)) < price:
				_say_system("Not enough %s for the %s (%d needed)." % [GameState.currency(), bits[0].uri_decode(), price])
				return
			GameState.add_gold(-price)
			GameState.add_item(bits[0].uri_decode())
			note = "*You buy the %s for %d %s.*" % [bits[0].uri_decode(), price, GameState.currency()]
			tell_gm = true
	if note == "":
		return
	_render_sheet()
	if tell_gm:
		_say_me(_md(note))
		_last_player_msg = note
		_stream(Composer.envelope(note))
	else:
		# ✋ is the internal "action failed — don't tell the GM" sentinel; never shown.
		_say_system(note.trim_prefix("✋ ").replace("*", ""))


# ── Combat actions ───────────────────────────────────────────────────────────
var _init_rail: HFlowContainer       # the initiative rail: faces in turn order
var _mini_map: Control              # the corner chart (it hides itself in combat)
## The band the chart occupies above the input row, held out of the transcript so
## no line of GM prose is ever drawn under it (PY-5). A constant rather than
## arithmetic off the chart's anchors, and `click_driver` asserts the two rects
## do not intersect - so if the layout moves and this number goes stale, the
## harness says so instead of the player finding it.
const MINI_GAP_PX := 92
var _mini_gap: Control = null
var _rail_turn_id := ""             # whose chip pulsed last
var _rail_chips := {}               # id → MythPortrait, reused across renders
var _rail_ids: Array = []           # roster signature; rebuild only when it changes
var _armed_spell := ""              # a combat spell waiting for its target click
var _sweeping := false              # others are acting; the board is not yours
var _round_gm: Array[String] = []   # what happened this round, told to the GM once


## The one gate for every combat click. It still catches Mode drift, but the
## drift it was written for is fixed: a fight now enters Combat at `_start_combat`
## and Dialogue/Merchant/Victory/Camp declare Combat as a legal exit, so this
## branch should be unreachable.
##
## SO IT SAYS SO WHEN IT FIRES. It used to heal silently, which is what kept the
## real bug — an undeclared transition — invisible for as long as it was. Left in
## place rather than deleted because the alternative failure is worse: without
## it, a drifted FSM makes the attack button do nothing at all, with no message,
## which is the one thing this gate exists to prevent.
func _can_fight() -> bool:
	if Combat.active() and not Mode.busy and Mode.state not in ["Combat", "Death", "GameOver"]:
		push_warning("Mode drift: a fight is active while the FSM sat in %s — " % Mode.state
			+ "something started combat without entering it. Healing, but this is a bug.")
		Mode.enter("Combat")
	if _sweeping:
		return false
	if Mode.can("combat_action"):
		return true
	if Mode.busy:
		_say_system("The GM is mid-tale — wait for the words to settle.", "hourglass")
	elif Mode.state == "Death":
		_say_system("You are down — roll your death save.", "skull")
	return false


func _on_combat_action(meta) -> void:
	if not _can_fight():
		return
	var m := str(meta)
	if m == "cend":
		_round_gm = []
		if Combat.all_routed():
			for foe in Combat.hostiles("pc"):
				Combat.depart(str(foe["id"]))
			_end_combat()
			_last_player_msg = "I let them run."
			_told_round = true
			_stream(Composer.envelope("[The last of them are running and I let them go. They are alive, and beaten. Narrate the aftermath briefly.%s]%s" % [GameState.here_pin(), _left_behind]))
			return
		_end_combat()
		_last_player_msg = "The fight ends."
		_told_round = true
		_stream(Composer.envelope("[I end the fight here. Narrate the aftermath of the battle briefly.%s]%s" % [GameState.here_pin(), _left_behind]))
		return
	if m == "cnext":
		_run_round()
		return
	if not _my_turn():
		return
	if m == "flee":
		await _flee()
	elif m == "yield":
		_ask_to_yield()
	elif m.begins_with("say:"):
		await _talk_to(m.get_slice(":", 2), m.get_slice(":", 1))
	elif m == "door":
		var swung := Combat.swing_door()
		if swung != "":
			_say_system(swung)
			_round_gm.append(swung)
			_render_combat()
	elif m.begins_with("aid:"):
		var said := Combat.steady("pc", m.substr(4))
		if said == "":
			_say_system("You need a whole action for that, and to be beside them.")
			return
		_say_me(_md(said))
		_round_gm.append(said)
		_render_combat()
	elif m.begins_with("ord:"):
		Combat.next_order(m.substr(4))
		_render_combat()
	elif m.begins_with("spl:"):
		_cast_in_combat(m.substr(4).uri_decode())
	elif m.begins_with("meta:"):
		_bend("" if Combat.bend() == m.substr(5) else m.substr(5))
	elif m == "pow":
		_stronger()
	elif m.begins_with("way:"):
		_choose_way(m.substr(4))
	elif m.begins_with("feat:"):
		var key := m.substr(5).uri_decode()
		var why := GameState.feature_why(key) if not key in GameState.ANSWERS else ("%s works by itself: the first save you fail is rolled again." if key == "Indomitable" else "%s answers a blow: you are asked when one comes.") % key
		if why != "":
			_say_system(why)
			return
		var did_it := GameState.use_feature(key)
		_say_me(_md(did_it))
		_round_gm.append(did_it)     # told with the round, like every blow
		_render_sheet()
		_render_combat()
	elif m.begins_with("man:"):
		var did: Dictionary = Combat.maneuver(m.substr(4))
		if str(did["msg"]) != "":
			_say_system(str(did["msg"]), "boot")
	elif m.begins_with("atk:"):
		_strike(m.substr(4))


## A threat or an offer, rolled. `words`: what the player typed, told at once; from the
## board it is told with the round. → false when nobody could be asked
func _talk_to(id: String, how: String, words := "") -> bool:
	var scene := Composer.fight_text()
	var r: Dictionary = Combat.parley(id, how)
	if r.has("why"):
		_say_system(str(r["why"]))
		return false
	_sweeping = true
	await _animate_die(20, int(r["roll"]), str(Combat.WORDS[how][1]))
	_sweeping = false
	_say_me(_md(str(r["msg"])))
	_round_gm.append(('I say: "%s"\n' % words if words != "" else "") + str(r["msg"]))
	var over: bool = Combat.won()
	if not over:
		_render_combat()
		if words == "":
			return true
	var notes := "\n".join(_round_gm)
	_round_gm = []
	if over:
		_end_combat()
		notes += "\n[The fight is over: nobody is left to fight. Narrate that, then the aftermath.]" + _left_behind
	_last_player_msg = words if words != "" else notes
	_told_round = true
	_stream(Composer.fight_turn(notes, scene))
	return true


## Typed words that could end a fight. → true if that is this turn's page.
func _speak_up(msg: String) -> bool:
	var how := Tags.words_of(msg)
	if how == "give up":
		_ask_to_yield()
		return true
	var id := Combat.listener(msg, how)
	if id == "":
		var foes: Array = Combat.hostiles("pc")
		_say_system(Combat.words_why(str(foes[0]["id"]), how) if foes.size() == 1 else "Nobody here will hear that now.")
		return false
	return await _talk_to(id, how, msg)


## Giving up costs what losing does, but not the blood: ask first.
func _ask_to_yield() -> void:
	var by := Combat.takes_surrender()
	if by == "":
		_say_system("There is nobody here to surrender to, or nothing they would want from you.")
		return
	var dlg := ConfirmationDialog.new()
	Ui.dress_dialog(dlg)
	dlg.get_theme_stylebox("panel").set_content_margin_all(20)
	dlg.title = "Give up?"
	dlg.dialog_text = "They will take half your %s and the best thing in your pack that you are not wearing, and let you go." % GameState.currency()
	dlg.ok_button_text = "Give up"
	dlg.get_cancel_button().text = "Fight on"
	add_child(dlg)
	dlg.popup_centered()
	dlg.canceled.connect(dlg.queue_free)
	dlg.confirmed.connect(func():
		dlg.queue_free()
		if not Combat.active():
			return
		var before := _untold().replace("*", "")
		_arm("")
		_end_combat(false)
		var lost := GameState.robbed_by(by)
		_say_system("You give up. The %s took %s, and lets you go. Beat one of their kind to get it back." % [by, lost], "skull")
		_render_sheet()
		_last_player_msg = "I give up the fight."
		_told_round = true
		_stream(Composer.envelope("%s[I threw down my weapon and gave up. They took %s, gave me my weapon back with a laugh, and left. Nobody was killed over it. Narrate that briefly.%s]" % [before, lost.replace("your ", "my "), GameState.here_pin()])))


func _my_turn() -> bool:
	var cur: Dictionary = Combat.current(Combat.data())
	if str(cur.get("id", "")) == "pc":
		return int(cur["hp"]) > 0
	_say_system(("%s is quicker than you: let that turn play out." if Combat.waiting() \
		else "%s still has the turn. End it to come back to yours.") % Combat._named(cur), "hourglass")
	return false


## Attack someone, walking up to them first if that is what it takes. One click,
## and exactly what the board's preview promised: both ask `Combat.best_stance`.
func _strike(id: String) -> void:
	if not bool(Combat.forecast("pc", id)["ok"]):
		var st: Dictionary = Combat.best_stance("pc", id, int(Combat.move_budget(Combat.data())["left"]))
		if not st.is_empty() and not Combat.spent(""):
			if not await _walk_pc(st["path"]):
				return
			await _beat()
	var res: Dictionary = Combat.player_attack(id)
	# B4: your swing gets the dice moment too — the tracker's math, the
	# table's drama.
	if res.has("roll") and str(res.get("msg", "")) != "":
		_sweeping = true   # the die is in the air; a second click is not a second swing
		await _animate_die(20, int(res["roll"]), str(res.get("caption", "Attack")))
		_sweeping = false
	_deliver_player_hit(res)


## Walk the hero down a path. Anyone whose reach it leaves strikes first, and you
## may answer each blow. One that knocks you down stops you there, until your next
## turn or a dash. → false if the hero never arrived.
func _walk_pc(path: Array) -> bool:
	_sweeping = true
	for h in Combat.provokers("pc", path):
		Combat.spend_reaction(h)
		if await _take_blow(Combat.enemy_turn(Combat.combatant(h), true)):
			_sweeping = false
			_flush_round_gm()
			return false
		if Combat.distance(Combat.cell_of("pc"), path[0]) > 0:      # gone into the mist, and off this road
			_sweeping = false
			return false
		if Combat.has_cond("pc", "prone"):
			_sweeping = false
			var c: Dictionary = Combat.data()
			Combat.move_budget(c)["left"] = 0
			Combat.save(c)
			_say_system("You are down, and go no further.")
			_render_combat()
			return false
	_sweeping = false
	var i := Combat.walks_into("pc", path.filter(func(p): return p != Combat.OFF))
	if i > 0:
		if not Combat.move_pc(path[i]):
			return false
		var b := Combat.burn("pc", path[i])
		_tell_burn(b)
		if bool(b["down"]):
			_flush_round_gm()
			return false
		if i == path.size() - 1:
			return true
	return path.back() == Combat.OFF or Combat.move_pc(path.back())


## A spell that stays has burned somebody.
func _tell_burn(b: Dictionary) -> void:
	if str(b["msg"]) == "":
		return
	Sfx.play("hit")
	_say_me(_md(str(b["msg"])))
	_round_gm.append(str(b["msg"]))
	_render_sheet()
	_render_combat()


## Run for the way out, as far as your legs carry you this turn; from the rim, with a
## step to spare, you are gone. Whoever you turn your back on strikes as for any walk.
func _flee() -> void:
	var way := Combat.way_out("pc")
	if way.is_empty():
		_say_system("There is no way out: they are standing in it, or you dare not go near.")
		return
	var run := Combat.leg(way, int(Combat.move_budget(Combat.data())["left"]))
	if run["path"].size() < 2 and not bool(run["out"]):
		_say_system("You have no more steps in you this turn. End it, and keep running.")
		return
	_arm("")
	if run["path"].size() > 1 and not await _walk_pc(run["path"]):
		return
	if not bool(run["out"]):
		_say_system("You run for it: %d ft to go." % ((int(way["costs"].back()) - int(way["costs"][run["path"].size() - 1]) + 1) * Combat.FEET_PER_CELL), "boot")
		_render_combat()
		return
	if not await _walk_pc([run["path"].back(), Combat.OFF]):
		return
	var behind := ", ".join(Combat.hostiles("pc").map(func(m): return str(m["name"])))
	var before := _untold().replace("*", "")
	_say_system("You get away. The fight is behind you, and so are they: %s." % behind, "boot")
	_end_combat(false)
	_last_player_msg = "I run, and get away."
	_stream(Composer.envelope("%s[I broke off the fight and got clear, with whoever was fighting beside me. Not beaten, and still out there: %s. Narrate the escape briefly.%s]" % [before, behind, GameState.here_pin()]))


## A foe's blow, start to finish: your reaction if you have one, the result on the
## page, a note for the narrator. → true if it put the hero down.
func _take_blow(r: Dictionary) -> bool:
	if r.has("pending"):
		r = await _ask_reaction(r["pending"], r["reactions"])
	if str(r.get("msg", "")).contains("hits you"):
		Sfx.play("hit")
	if str(r.get("msg", "")) != "":
		_say_me(_md(str(r["msg"])))
	if str(r.get("gm", "")) != "":
		_round_gm.append(str(r["gm"]))
	_render_sheet()
	_render_combat()
	return bool(r.get("down", false))


## A breath between actors, so a round reads as things happening in turn.
## `walked`: squares the board is still walking somebody through. Nobody strikes from
## the far side of a wall they have not come round yet.
func _beat(walked := 0) -> void:
	if not Ui.reduce_motion:
		await get_tree().create_timer(maxf(0.35, minf(walked / 9.0, 0.6) + 0.1)).timeout


## End Turn: everyone else acts on their own, then play returns to you. The GM
## hears one combined note per round — your blows and theirs — not one per blow.
func _run_round() -> void:
	_sweeping = true
	await _sweep()
	_sweeping = false


func _sweep() -> void:
	# A foe that beat your initiative has not acted yet: it goes first.
	var due: bool = Combat.waiting()
	var mine := "" if due else Combat.shake_off("pc")
	if mine != "":
		_say_me(_md(mine))
		_round_gm.append(mine)
	if not due:
		_tell_burn(Combat.burn("pc"))
		if not Combat.standing():
			_nobody_left()
			return
	var guard := 0
	while guard < 400:      # with you out of it, your friends may need many rounds
		guard += 1
		if not due:
			Combat.next_turn()
		due = false
		var c: Dictionary = Combat.data()
		if not bool(c.get("active", false)):
			return
		var cur: Dictionary = Combat.current(c)
		if str(cur.get("id", "")) == "pc" and int(cur["hp"]) <= 0 and Combat.pc_down().is_empty():
			continue      # out of it, one way or the other: your friends fight on
		if str(cur.get("id", "")) == "pc":
			_render_combat()
			if Combat.pc_down().is_empty():
				_say_system("Round %d — your turn: %s." % [int(c.get("round", 1)),
					"you get to your feet, with %d ft of movement left" % (int(Combat.move_budget(c)["left"]) * Combat.FEET_PER_CELL) if bool(c.get("_rose", false)) \
						else ("you are %s and can do nothing" % Combat.shown(cur) if Combat._incapable(cur) else "move on the board, attack, or cast")], "sword")
			_flush_round_gm()
			return
		Combat.mark_acted()
		if int(cur.get("hp", 0)) <= 0:
			var ds: Dictionary = Combat.death_save(str(cur["id"]))
			if not ds.is_empty():
				_say_me(_md(str(ds["msg"])))
				_round_gm.append(str(ds["msg"]))
				_render_combat()
				await _beat()
			continue
		if await _npc_acts(cur):
			return
		if not Combat.standing():
			_nobody_left()
			return
		var tore := Combat.shake_off(str(cur["id"]))
		if tore != "":
			_say_me(_md(tore))
			_round_gm.append(tore)
			_render_combat()
		var b := Combat.burn(str(cur["id"]))
		if bool(b["won"]):
			_say_me(_md(str(b["msg"])))
			_render_combat()
			_how_do_you_want_to_do_this(str(b["msg"]), true)
			return
		_tell_burn(b)
		await _beat()


## One foe or companion takes its turn. → true if the round stops here.
func _npc_acts(cur: Dictionary) -> bool:
	var id := str(cur["id"])
	if Combat._incapable(cur):
		_say_system("%s is %s and cannot act." % [Combat._named(cur), Combat.shown(cur)])
		return false
	var broke := Combat.lose_heart(id)
	if broke != "":
		_say_me(_md(broke))
		_round_gm.append(broke)
	Combat.recharge(id)
	var plan: Dictionary = Combat.plan(id)
	var w: Dictionary = Combat.walk(id, plan["path"])
	for line in w["lines"]:
		_say_me(_md(str(line)))
		_round_gm.append(str(line))
	if bool(w["won"]):
		var last := str(w["lines"].back())
		_render_combat()
		_how_do_you_want_to_do_this(last, true)
		return true
	if bool(w["fell"]):
		return false
	if int(w["moved"]) > 0:
		await _beat(int(w["moved"]))
	if w.has("out"):
		var gone := "%s gets away." % Combat._named(cur)
		Combat.depart(id)
		_say_system(gone, "boot")
		_round_gm.append(gone)
		_render_combat()
		if not Combat.won():
			return false
		var told := Composer.fight_text()
		var notes := _untold()
		_end_combat()
		_last_player_msg = notes
		_stream(Composer.fight_turn(notes + "\n[The fight is over: nobody is left to fight. Narrate that, then the aftermath.]" + _left_behind, told))
		return true
	if plan.has("wake") or plan.has("tend"):
		var line := Combat.rouse(id, str(plan["wake"])) if plan.has("wake") else Combat.steady(id, str(plan["tend"]))
		_say_me(_md(line))
		_round_gm.append(line)
		_render_combat()
		return false
	if plan.has("cast"):
		await _foe_casts(id, str(plan["cast"]), plan["aim"])
		return false
	var target := str(plan["target"])
	if target == "":
		if int(w["moved"]) > 0:
			_say_system("%s %s." % [Combat._named(cur), ("runs for the way out" if Combat.has_cond(id, "routed") else "backs away, afraid") if plan.has("flees") else "closes in"])
		return false
	if target == "pc":
		await _take_blow(Combat.enemy_turn(cur))
		return false
	var won := false
	var quick := false
	while target != "" and not won:
		var r: Dictionary = Combat.npc_blow(cur, target)
		won = bool(r["won"])
		if str(r["msg"]) != "":
			_say_me(_md(str(r["msg"])))
			_round_gm.append(str(r["msg"]))
		_render_combat()
		if won or quick:
			break
		quick = true
		target = Combat.strikes_again(id, target)
	if won:
		_end_combat()
		_round_gm.append("[Victory — the last foe falls to %s. Narrate the finish, then the aftermath.]%s" % [str(cur.get("name", "my companion")), _left_behind])
		_flush_round_gm()
		return true
	return false


## A foe's breath, burst, binding or mending, which you may strangle if you know how.
func _foe_casts(id: String, kind: String, aim) -> void:
	if Combat.can_counter(id) and await _ask_counter(id):
		_tell_burn({"msg": Combat.counter(id)})
		return
	var r: Dictionary = Combat.foe_cast(id, kind, aim)
	if not r["cells"].is_empty():
		_battle_grid.burst(r["cells"], r["origin"], str(r["type"]))
		await _beat()
	_tell_burn(r)


func _ask_counter(id: String) -> bool:
	var dlg := ConfirmationDialog.new()
	Ui.dress_dialog(dlg)
	dlg.get_theme_stylebox("panel").set_content_margin_all(20)
	dlg.title = "Reaction!"
	dlg.dialog_text = "%s begins to cast. Strangle it mid-word?" % Combat._named(Combat.combatant(id))
	dlg.ok_button_text = "Counterspell, %d %s" % [Rules.mana_cost(3), GameState.mana_word()]
	dlg.cancel_button_text = "Let it come"
	var said := [-1]
	dlg.confirmed.connect(func(): said[0] = 1)
	dlg.canceled.connect(func(): said[0] = 0)
	add_child(dlg)
	dlg.popup_centered()
	while said[0] < 0:
		await get_tree().process_frame
	dlg.queue_free()
	return said[0] == 1


var _told_round := false      # the narrator is telling what the dice did, not answering you


## BT-24: the fight is told while it happens. Each line the dice settle becomes a breath of
## story about a second later, on the board and in the tale, and nobody waits for it. The
## full page is kept for a finishing blow and for the end.
var _live_n := 0            # how many of `_round_gm` have been told
var _live_on := false
var _live_said: Array = []  # this fight's breaths, newest last
var _live_page := ""        # and this round's

func _process(_delta: float) -> void:
	_tell_live()


func _tell_live() -> void:
	_live_n = mini(_live_n, _round_gm.size())
	if _live_on or _live_n == _round_gm.size() or Mode.busy or not Combat.active() or not LocalGM.available() or not GameState.is_dm():
		return
	_live_on = true
	Art.hold = true
	var lines := _round_gm.slice(maxi(_live_n, _round_gm.size() - 4))      # far behind: what is freshest
	_live_n = _round_gm.size()
	var page := Composer.one_breath(await LocalGM.prose(Composer.live_beat(lines, _live_said)))
	_live_on = false
	Art.hold = Mode.busy      # a page that began meanwhile still has the card
	if page == "" or Mode.busy or not Combat.active():
		return
	_live_said.append(page)
	_live_page += page + " "
	_bubble("gm").append_text(_bb(page))
	_battle_grid.caption(page)


## What the dice did that nobody has told yet, taken off the list.
func _untold() -> String:
	_remember_live()
	var rest := _round_gm
	_round_gm = []
	return "" if rest.is_empty() else "\n".join(rest) + "\n"


## What was told live goes into the tale's memory, and off the list.
func _remember_live() -> void:
	if _live_page != "":
		Chronicle.record("\n".join(_round_gm.slice(0, _live_n)).replace("*", ""), _live_page, false)
	_live_page = ""
	_round_gm = _round_gm.slice(_live_n)
	_live_n = 0


func _flush_round_gm() -> void:
	if LocalGM.available() and GameState.is_dm() and Combat.active():
		_remember_live()
		return
	if _round_gm.is_empty():
		return
	var notes := "\n".join(_round_gm)
	_round_gm = []
	_last_player_msg = notes
	_told_round = true
	_stream(Composer.fight_turn(notes))


## Deliver a player attack/cast result: sound, message, victory, GM note.
func _deliver_player_hit(r2: Dictionary) -> void:
	if str(r2.get("msg", "")).contains("damage"):
		Sfx.play("hit")
	if not bool(r2["spent"]):
		if str(r2["msg"]) != "":
			_say_system(str(r2["msg"]).replace("*", ""))
		return
	if str(r2["msg"]) == "":
		return
	_say_me(_md(str(r2["msg"])))
	_render_sheet()
	_render_combat()
	if bool(r2["won"]) or bool(r2["fell"]):
		_how_do_you_want_to_do_this(str(r2["msg"]), bool(r2["won"]))
	else:
		# NOT STREAMED HERE. Every blow used to stop the table for a paragraph, so
		# a hero who hit and still had movement waited four seconds to use it. The
		# round is told once, whole, when the sweep comes back to you.
		_round_gm.append(str(r2["msg"]))


## ✦ A combat cast. A cantrip at the only foe goes off at once; anything that costs
## mana goes into your hand first, where the board shows what it does and it can be
## made stronger.
func _cast_in_combat(nm: String) -> void:
	var foes: Array = Combat.hostiles("pc")
	if foes.is_empty() or not _my_turn():
		return
	if _armed_spell == nm:      # the same spell again puts it away
		_arm("")
		_say_system("✦ %s put away." % nm)
		return
	if Combat.shape_of(nm) != "":
		_arm(nm)
		_say_system("✦ %s ready — point at the board to see who it catches, click to cast. Esc puts it away." % nm)
		return
	if Combat.is_aid(nm):
		_arm(nm)
		_say_system("✦ %s ready — click %s. Esc puts it away." % [nm, "the board" if Combat.is_for_all(nm) else "yourself or a friend"])
		return
	if foes.size() == 1 and int(Rules.spell_named(nm).get("level", 0)) == 0 and Combat.bends(nm).is_empty():
		_deliver_player_hit(Combat.player_spell(str(foes[0]["id"]), nm))
		return
	_arm(nm)
	_say_system("✦ %s armed — click your target on the board%s." % [nm, ", foe or friend" if Rules.spell_named(nm).has("friend") else ""])


func _arm(nm: String) -> void:
	_armed_spell = nm
	if Combat.power() != 0:
		Combat.set_power(0)
	if Combat.bend() != "":
		Combat.set_bend("")
	_battle_grid.armed = nm
	if nm != "" and Combat.way() != "":
		Combat.set_way("")
	if Combat.active():
		_render_combat()


## Choose how to swing; choosing it again goes back to a plain blow.
func _choose_way(w: String) -> void:
	if _armed_spell != "":
		_arm("")
	Combat.set_way("" if Combat.way() == w else w)
	_battle_grid._look()
	_render_combat()


## Put more into the spell in your hand; past what you can pay it is back to plain.
## With nothing in hand it goes through the ways to swing.
func _stronger() -> void:
	if _armed_spell == "":
		if _can_fight() and _my_turn():
			var all: Array = [""] + Combat.ways().filter(Combat.can_pay)
			_choose_way(all[(all.find(Combat.way()) + 1) % all.size()])
		return
	Combat.set_power(0 if Combat.power() >= Combat.powers(_armed_spell) else Combat.power() + 1)
	_battle_grid._look()


func _bend(how: String) -> void:
	Combat.set_bend(how)
	_battle_grid._look()
	_render_combat()


## The mending or blessing in your hand, on whoever was clicked.
func _aid(id: String) -> void:
	var r: Dictionary = Combat.player_aid(_armed_spell, id)
	if bool(r["spent"]):
		_arm("")
	_deliver_player_hit(r)


## Let an area spell go at a square.
func _cast_at(cell: Array) -> void:
	var r: Dictionary = Combat.player_blast(_armed_spell, cell)
	if bool(r["spent"]):
		_arm("")
		_battle_grid.burst(r["cells"], r["origin"], str(r["type"]))
		_sweeping = true       # see it land before anything asks a question over it
		await _beat()
		await _beat()
		_sweeping = false
	_deliver_player_hit(r)
	if bool(r.get("down", false)) and not bool(r["fell"]):
		_flush_round_gm()      # a finished foe tells the round itself


## ⚡ Reaction! The blow pends while you choose: Shield / Uncanny Dodge /
## Parry / take the hit. Closing the dialog takes the hit — never voids it.
## ⚡ Reaction! — extracted to scenes/ui/reaction_prompt.gd (A0 #5). The play
## screen owns only the hit resolution + narration + round resume.
func _ask_reaction(pend: Dictionary, reactions: Array) -> Dictionary:
	var win := preload("res://scenes/ui/reaction_prompt.gd").new()
	win.pend = pend
	win.reactions = reactions
	add_child(win)
	win.popup_centered()
	var answer: Array = await win.resolved
	if str(answer[1]) != "":
		Combat.spend_reaction("pc")   # one a round; taking the hit keeps it
	return Combat.resolve_enemy_hit(pend["enemy"], int(answer[0]), bool(pend["crit"]), str(answer[1]))


## Click an open square on your turn: move there (spends the round's budget).
func _on_grid_move(cell: Array) -> void:
	if not _can_fight() or not _my_turn():
		return
	if Combat.shape_of(_armed_spell) != "":
		_cast_at(cell)
		return
	if Combat.is_for_all(_armed_spell):
		_aid("")
		return
	var route: Dictionary = Combat.pc_route(cell)
	if not route.is_empty():
		await _walk_pc(route["path"])
	elif Combat._impassable(cell):
		_say_system("Something solid stands there — no way through.")
	else:
		# A wall on the border refuses a square that looks open, so this can no
		# longer claim "too far" and be sure of it.
		_say_system("No way through from here — blocked, taken, or out of reach." if Combat.dreads("pc").is_empty() \
			else "You are afraid of the %s and will not go nearer, or the way is blocked or too far." % Combat.combatant(Combat.dreads("pc")[0])["name"])


## Click a foe's token: cast what is armed, or attack, walking up if need be.
func _on_grid_token(id: String) -> void:
	if not _can_fight() or not _my_turn():
		return
	if Combat.shape_of(_armed_spell) != "":
		_cast_at(Combat.cell_of(id))
		return
	if Combat.helps(_armed_spell, id):
		_aid(id)
		return
	var m: Dictionary = Combat.combatant(id)
	if m.get("side") != "enemy" or int(m.get("hp", 0)) <= 0:
		return
	if _armed_spell == "":
		_strike(id)
		return
	var r: Dictionary = Combat.player_spell(id, _armed_spell)
	if bool(r["spent"]) and Combat.rays_left(_armed_spell) == 0:
		_arm("")   # a spell you could not aim stays in your hand, and so do the rays you have left
	_deliver_player_hit(r)


## The table's favorite question: the killing blow belongs to the player.
func _how_do_you_want_to_do_this(mech_msg: String, won: bool) -> void:
	var scene := Composer.fight_text() if won else ""   # the fight is over by the time this is told
	if won:
		Sfx.play("chime")
		var flash := create_tween()
		flash.tween_property(_battle_tint, "color", Color(Ui.c("gold"), 0.12), 0.3)
		flash.tween_property(_battle_tint, "color", Color(Ui.c("danger"), 0.0), 1.2)
	var dlg := ConfirmationDialog.new()
	Ui.dress_dialog(dlg)
	dlg.get_theme_stylebox("panel").set_content_margin_all(20)
	dlg.title = "The foe is finished."
	dlg.ok_button_text = "Strike ›"
	dlg.get_cancel_button().text = "Let the GM paint it"
	var input := LineEdit.new()
	input.placeholder_text = "How do you want to do this?"
	input.custom_minimum_size = Vector2(420, 0)
	dlg.add_child(input)
	add_child(dlg)
	dlg.popup_centered()
	input.grab_focus()
	var go := func(flourish: String):
		dlg.queue_free()
		if won:
			_end_combat()
		if flourish != "":
			_say_me(Ui.ico("sword", 16) + " " + _bb(flourish))
		_last_player_msg = mech_msg
		_told_round = true
		var before := _untold()
		var frame := before + "%s\n[%s%s]" % [mech_msg,
			("My finishing flourish: " + flourish + ". ") if flourish != "" else "",
			"Victory — the last foe falls! Narrate the killing blow in full cinema, then the aftermath.%s" % _left_behind.replace("\n[", " ").trim_suffix("]") if won else "The foe falls — narrate the finish with cinema."]
		_stream(Composer.fight_turn(frame, scene))
	dlg.confirmed.connect(func(): go.call(input.text.strip_edges()))
	dlg.canceled.connect(func(): go.call(""))
	input.text_submitted.connect(func(t): dlg.hide(); go.call(t.strip_edges()))


func _show_clear() -> void:
	_battle_grid.clear = Rect2(_clear.global_position - _battle_grid.global_position, _clear.size)


## Ways round the table, in the corner of the board.
func _stand_round() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Ui.SPACE["xs"])
	for b in [["‹", "Walk round the table to the left", _battle_grid.step.bind(-1)], ["›", "Walk round the table to the right", _battle_grid.step.bind(1)],
			["My seat", "Back to your own side of the table", _battle_grid.sit], ["The room", "Look round your battle room, and change it", _open_battle_room]]:
		var btn := Button.new()
		btn.text = b[0]
		btn.tooltip_text = b[1]
		btn.focus_mode = Control.FOCUS_NONE      # the space bar is the next turn
		btn.pressed.connect(b[2])
		row.add_child(btn)
	_clear.add_child(row)
	row.position = Vector2.ONE * Ui.SPACE["s"]      # the top corner: the foot of the board is the narrator's


func _open_battle_room() -> void:
	var v: Control = preload("res://scenes/ui/battle_room_view.gd").new()
	v.closed.connect(func():
		v.queue_free()
		_battle_grid.queue_redraw())
	add_child(v)


func _render_combat() -> void:
	Sfx.follow()
	var c: Dictionary = Combat.data()
	var fighting := bool(c.get("active", false))
	_battle_grid.visible = fighting
	_clear.get_parent().visible = fighting
	_show_clear.call_deferred()
	var plate := StyleBoxFlat.new()      # the tale is read over a forest now
	plate.bg_color = Color(Ui.c("night"), 0.72)
	plate.set_corner_radius_all(6)
	_scroll.add_theme_stylebox_override("panel", plate if fighting else StyleBoxEmpty.new())
	# (R11-03's hide used to live here and never worked: mini_map's own _process
	# reassigns `visible` every frame, so this was overwritten before the next
	# draw. The chart hides itself now — see mini_map.gd.)
	# The living backdrop is the location painting at 0.45, breathing on a Ken
	# Burns loop. Behind a battle board it is a drifting green wash under the
	# composer and the action bar — the "random green blob". During a fight the
	# BOARD is the scene, so the backdrop steps back and holds still.
	if _scene_art != null and _scene_art.texture != null:
		var want := 0.10 if fighting else 0.45
		if not is_equal_approx(_scene_art.modulate.a, want):
			create_tween().tween_property(_scene_art, "modulate:a", want, Ui.TIME["slow"])
	if _init_rail != null and not fighting:
		_init_rail.visible = false
		_rail_ids = []  # next fight rebuilds its own roster of chips
	if fighting:
		var here := str(GameState.state.get("world", {}).get("here", "")) if GameState.state.get("world") is Dictionary else ""
		# R10 — the battlefield is LAID, not sampled. A stencil chosen from where
		# the fiction says we are places ground, obstacles and walls; the world
		# only decides which tiles dress it. Deterministic per fight, so a reload
		# rebuilds the same field.
		var kind := ""
		if GameState.out_of_town():
			here = ""      # out on the road: the town's streets are not the ground here
		for l in GameState.places():
			if l is Dictionary and str(l.get("name", "")) == here:
				kind = str(l.get("kind", ""))
		var inside = GameState.state["world"].get("inside", {}) if here != "" else {}
		var rec = inside.get(here, {}) if inside is Dictionary else {}
		Combat.set_the_field(here, kind, GameState.spot() if GameState.spot() != "" else str(rec.get("here", "")) if rec is Dictionary else "")
		_battle_grid.map_key = ""
	# The room darkens toward ember-red while steel is out — ONCE per state
	# change. (This fired on every combat save: stacked tint tweens pumped
	# the light and the music crossfade restarted constantly — the flicker.)
	if fighting != _was_fighting:
		_was_fighting = fighting
		var tween := create_tween()
		tween.tween_property(_battle_tint, "color:a", 0.05 if fighting else 0.0, 0.8)
	var saving: bool = not Combat.pc_down().is_empty() and (str(Combat.current(c).get("id", "")) == "pc" or not Combat.standing())
	if not saving and _pending_check.get("type", "") == "death":
		_pending_check = {}
		_set_check({})      # helped up, or it is over
	if not fighting:
		return
	if not Mode.fight_owned():
		Mode.enter("Combat")  # steel is out — whatever mode we drifted to yields
	if Mode.state == "Death" and not saving:
		Mode.enter("Combat")
	if saving:
		if Mode.state == "Combat":
			Mode.enter("Death")  # the only roll that matters now is the save
		_pending_check = {"type": "death"}
		_roll_bar.icon = Ui.ico_tex("skull")
		_roll_bar.text = "Roll a death save"
		_roll_bar.visible = true
	var gold := Ui.c("gold_soft").to_html(false)
	var danger := Ui.c("danger").to_html(false)
	var cur: Dictionary = Combat.current(c)
	var lines: Array[String] = []
	var mine: bool = str(cur.get("id", "")) == "pc" and int(cur["hp"]) > 0
	lines.append("%s [color=%s][b]COMBAT — Round %d[/b][/color]\n" % [Ui.ico("sword", 18), gold, int(c.get("round", 1))] + ("You are dying." if saving else "[url=cnext]%s ›[/url]    %s" % [
		"%s moves first" % Combat._named(cur) if Combat.waiting() and not _sweeping else "End turn", _leaving(c, mine)]))
	var door := Combat.door_by("pc") if mine else {}
	var cost := Combat.OPENING if bool(door.get("shut", false)) else 1
	if not door.is_empty() and int(Combat.move_budget(c)["left"]) >= cost:
		lines[-1] += "\n[url=door]%s the door[/url] [color=%s]%d ft[/color]" % ["Open" if door["shut"] else "Shut", Ui.c("ink_dim").to_html(false), cost * Combat.FEET_PER_CELL]
	var srow := _combat_spell_row(c) if not saving else ""   # above the roster: seven fighters push it off the panel
	if srow != "":
		lines.append(srow + "\n")
	for m in Combat.order(c):
		if m.has("gone"):
			continue
		var here := "▶ " if str(m.get("id")) == str(cur.get("id")) else "   "
		var state: String = Combat.shown(m) if int(m.get("hp", 0)) > 0 else ""
		var hp := int(m.get("hp", 0))
		var hp_max := maxi(1, int(m.get("hpMax", 1)))
		var bar_n := clampi(roundi(6.0 * hp / hp_max), 0, 6)
		var color := gold if m.get("side") == "ally" else danger
		var row := "%s[color=%s]%s[/color]  %d/%d\n   [color=%s]%s[/color][color=%s]%s[/color]" % [here, color, _bb(str(m.get("name", "?")) + (" · " + state if state != "" else "")),
			hp, hp_max, color, "▰".repeat(bar_n), Ui.c("ink_dim").to_html(false), "▱".repeat(6 - bar_n)]
		if m.get("side") == "enemy" and hp > 0 and not saving and not m.has("was_at"):
			var odds: Dictionary = Combat.forecast("pc", str(m.get("id"))) if mine else {}
			row += "   [url=atk:%s]%s %s%s[/url]" % [str(m.get("id")), Ui.ico("sword", 16), str(Combat.WAYS.get(Combat.way(), "attack")).to_lower(),
				" %d%%" % roundi(float(odds["chance"]) * 100.0) if bool(odds.get("ok", false)) else ""]
			var words: Array = Combat.WORDS.keys().filter(func(k): return mine and Combat.words_why(str(m["id"]), k) == "")
			if not words.is_empty():
				row += "\n   " + "   ".join(words.map(func(k): return "[url=say:%s:%s]%s %d%%[/url]" % [k, m["id"], str(Combat.WORDS[k][0]).to_lower(), Combat.words_odds(str(m["id"]), k)]))
		elif hp <= 0 and m.get("side") == "enemy":
			row += "   ✝"
		elif hp <= 0:
			var near: bool = mine and Combat.dying(m) and Combat.touches(Combat.cells_of("pc"), Combat.cells_of(str(m["id"])), 1)
			row = "%s[color=%s]%s[/color]  0/%d%s\n   %s" % [here, color, _bb(str(m.get("name", "?"))), hp_max,
				"   [url=aid:%s]steady %d%%[/url]" % [str(m["id"]), Combat.steady_odds("pc")] if near else "", Combat.down_word(m)]
		elif str(m.get("id")) != "pc":
			row += "   " + ("[url=ord:%s]" % m["id"] if mine else "") + str(Combat.ORDERS.get(str(m.get("order", "")), "")) + ("[/url]" if mine else "")
		lines.append(row)
	_combat_panel.text = "\n".join(lines)
	_render_init_rail(c, cur)


## How you can leave from here: let the last of them run, or run yourself. A field
## with no way out at all is one an old save brought with it.
func _leaving(c: Dictionary, mine: bool) -> String:
	_battle_grid.way_out = []
	if Combat.all_routed():
		return "[url=cend]Let them go[/url]"
	if not mine:
		return ""
	var way := Combat.way_out("pc")
	if way.is_empty():
		return "[url=cend]End combat[/url]" if Combat.way_out("pc", true).is_empty() else "[color=%s]No way out[/color]" % Ui.c("ink_dim").to_html(false)
	_battle_grid.way_out = way["path"].back()
	return ("[url=yield]Give up[/url]   " if Combat.takes_surrender() != "" else "") + "[url=flee]%s[/url]" % ("Get out ›" if bool(Combat.leg(way, int(Combat.move_budget(c)["left"]))["out"]) else "Run for it [color=%s]%d ft[/color]" % [Ui.c("ink_dim").to_html(false), (int(way["costs"].back()) + 1) * Combat.FEET_PER_CELL])


## The initiative rail: everyone in the fight as a face, in turn order —
## ally gold, enemy danger, the current actor swollen with a halo and pulsed.
## Reconciled in place: the chips are BUILT once per roster change and then
## only have their vitals/turn-state refreshed. Freeing and re-adding every
## chip on each combat save was the battle-screen flicker.
func _render_init_rail(c: Dictionary, cur: Dictionary) -> void:
	_init_rail.visible = true
	var cur_id := str(cur.get("id", ""))
	var order := Combat.order(c).filter(func(m): return not m.has("gone"))
	var ids: Array = order.map(func(m): return str(m.get("id", "")))
	if ids != _rail_ids:
		for ch in _init_rail.get_children():
			ch.queue_free()
		_rail_chips.clear()
		for m in order:
			var id := str(m.get("id", ""))
			var chip := MythPortrait.new(46, "gold" if m.get("side") == "ally" else "danger", false)
			chip.set_portrait(Art.combatant_tex(m), str(m.get("name", "?")).left(1).to_upper())
			_init_rail.add_child(chip)
			_rail_chips[id] = chip
		_rail_ids = ids
	# The chips are built ONCE per roster change, so a face that arrives later —
	# a commissioned beast portrait, or the hero's figurine, which is rendered
	# asynchronously the first time a loadout is seen — never reached the rail.
	# The board picked it up on its next repaint and the rail kept the letter,
	# so the same combatant wore two different faces on one screen.
	for m in order:
		var id := str(m.get("id", ""))
		var chip: MythPortrait = _rail_chips.get(id)
		if chip == null:
			continue
		var late := Art.combatant_tex(m)
		if late != null:
			chip.set_portrait(late, str(m.get("name", "?")).left(1).to_upper())
		chip.set_vitals(clampf(float(m.get("hp", 0)) / maxf(1.0, float(m.get("hpMax", 1))), 0.0, 1.0), id == cur_id)
		chip.modulate = Color(1, 1, 1, 0.32) if int(m.get("hp", 0)) <= 0 or m.has("was_at") else Color.WHITE
		chip.tooltip_text = "%s — %d/%d" % [str(m.get("name", "?")), int(m.get("hp", 0)), int(m.get("hpMax", 1))]
	if cur_id != _rail_turn_id and _rail_chips.has(cur_id):
		Ui.pulse(_rail_chips[cur_id])
	_rail_turn_id = cur_id


## Spells that do something in a fight and that you can pay for.
func _castable() -> Array[String]:
	var s := GameState.sheet()
	var out: Array[String] = []
	if GameState.in_form():
		return out
	var offensive := RegEx.create_from_string("\\d+d\\d+")
	var soothing := RegEx.create_from_string("(?i)heal|restore|regain|cure|mend")
	if str(s.get("subclass", "")) == "Way of Shadow" and int(s["stamina"]) >= Rules.STAMINA_COST["Shadow Step"]:
		out.append("Shadow Step")
	if GameState.has_trait("Bardic Inspiration") and GameState.feature_uses_left("Bardic Inspiration") > 0:
		out.append("Bardic Inspiration")
	for sp in s.get("spells", []):
		var nm := str(sp.get("name", ""))
		var desc := str(Rules.spell_named(nm).get("desc", ""))
		if Combat.does(nm) == "" and (offensive.search(desc) == null or soothing.search(desc) != null):
			continue
		if int(sp.get("level", 0)) > 0 and not Combat.called(nm) and Combat.rays_left(nm) == 0:
			if int(s["mana"]) < Rules.mana_cost(int(sp["level"])):
				continue
		out.append(nm)
	return out


## The pad's way to the same list: a shoulder button takes the next one in hand,
## past the last one and you are back to your weapon.
func _cycle_spell(step: int) -> void:
	if not _can_fight() or not _my_turn():
		return
	var all: Array[String] = [""]
	all.append_array(_castable())
	_arm(all[posmod(all.find(_armed_spell) + step, all.size())])
	_battle_grid.pad_aim()


## Those spells with what they cost, the pool, and feet left: one tracker row.
func _combat_spell_row(c: Dictionary) -> String:
	var s := GameState.sheet()
	var dim := Ui.c("ink_dim").to_html(false)
	var parts: Array = _castable().map(func(nm):
		var lv := int(Rules.spell_named(nm).get("level", 0))
		return "[url=spl:%s]✦\u00a0%s[/url]" % [nm.uri_encode(), _bb(nm).replace(" ", "\u00a0")] + ("\u00a0[color=%s]%d[/color]" % [dim, 0 if Combat.called(nm) or Combat.rays_left(nm) > 0 else Rules.mana_cost(lv)] if lv > 0 else ("\u00a0[color=%s]%d[/color]" % [dim, Rules.STAMINA_COST[nm]] if Rules.STAMINA_COST.has(nm) else ("\u00a0[color=%s]×%d[/color]" % [dim, GameState.feature_uses_left(nm)] if Combat.does(nm) == "bardic" else ""))))
	var bits: Array[String] = []
	if not parts.is_empty():
		bits.append("   ".join(parts))
	if Rules.mana_max(s) > 0:
		bits.push_front(_pool_bar(GameState.mana_word(), int(s["mana"]), Rules.mana_max(s), "amethyst"))
	if _armed_spell != "" and (Combat.powers(_armed_spell) > 0 or Combat.power() > 0):
		var base := int(Rules.spell_named(_armed_spell).get("level", 0))
		var next := 0 if Combat.power() >= Combat.powers(_armed_spell) else Combat.power() + 1
		bits.append("\n[color=%s]%s for %d[/color]   [url=pow]%s for %d ›[/url]\n" % [Ui.c("gold").to_html(false), _bb(_armed_spell), Rules.mana_cost(base + Combat.power()),
			"Stronger," if next > 0 else "Plain,", Rules.mana_cost(base + next)])
	if _armed_spell != "" and str(Combat.current(c).get("id", "")) == "pc":
		var bend: Array = Combat.bends(_armed_spell).map(func(k):
			var on: bool = Combat.bend() == k
			return "[url=meta:%s]%s%s[/url]\u00a0[color=%s]+%d[/color]" % [k, "▸\u00a0" if on else "", Combat.META[k][0], dim, Combat.bend_price(_armed_spell, Combat.power(), k)])
		if not bend.is_empty():
			bits.append("\n" + "   ".join(bend) + "\n")
	if Combat.holding() != "":
		bits.append("\n[color=%s]Keeping up %s[/color]\n" % [Ui.c("gold").to_html(false), _bb(Combat.holding())])
	if str(Combat.current(c).get("id", "")) == "pc":
		bits.append("\n" + _effort_row(s))
		var verbs: Array = Combat.MANEUVERS.keys().filter(func(k): return not Rules.STAMINA_COST.has(k)).map(func(k): return "[url=man:%s]%s[/url]" % [k, Combat.MANEUVERS[k][0]])
		bits.append("\n" + "    ".join(verbs) + "\n")
		bits.append("[color=%s]%s %d ft left[/color]" % [dim, Ui.ico("boot", 16), int(Combat.move_budget(c).get("left", 0)) * Combat.FEET_PER_CELL])
		var more := Combat.hands(Combat._budget(c))
		if more > 0:
			bits.append("[color=%s]fists\u00a0×%d[/color]" % [dim, more])
		if Combat._budget(c).has("more"):
			bits.append("[color=%s]one\u00a0more\u00a0blow[/color]" % dim)
	return "    ".join(bits)


func _pool_bar(word: String, have: int, top: int, ink: String) -> String:
	var full := clampi(ceili(12.0 * have / maxi(1, top)), 0, 12)
	return "[color=%s]%s %d/%d  %s[/color][color=%s]%s[/color]\n" % [Ui.c(ink).to_html(false), _bb(word.capitalize()), have, top, "▰".repeat(full), Ui.c("ink_dim").to_html(false), "▱".repeat(12 - full)]


## Your stamina and everything it buys, with prices. What you cannot afford is dim.
func _effort_row(s: Dictionary) -> String:
	var dim := Ui.c("ink_dim").to_html(false)
	var used: bool = bool(Combat._budget(Combat.data()).get("bonusUsed", false))
	var buys: Array = Combat.ways().map(func(w): return ["way:" + w, Combat.WAYS[w], w])
	var uses: Array[String] = []
	for k in ["sprint"] + Combat.bonus_moves():
		buys.append(["man:" + k, Combat.MANEUVERS[k][0], k])
	var seen := {}
	for f in s.get("features", []):
		var key := GameState.feature_action_key(str(f))
		if seen.has(key):      # a die that grew is listed twice
			continue
		seen[key] = true
		if key != "Combat Maneuver" and Rules.STAMINA_COST.has(key):   # a maneuver is a parry here, and asks when the blow comes
			buys.append(["feat:" + key.uri_encode(), key, key])
		elif key != "" and not key in GameState.ANSWERS + ["Bardic Inspiration"]:
			var left := GameState.feature_uses_left(key)
			var word := (key if key != "Wild Shape" or not GameState.in_form() else "Shed the shape").replace(" ", "\u00a0")
			uses.append("[url=feat:%s]%s[/url]\u00a0[color=%s]×%d[/color]" % [key.uri_encode(), word, dim, left] if left > 0 else "[color=%s]%s\u00a0×0[/color]" % [dim, word])
	return _pool_bar(GameState.stamina_word(), int(s["stamina"]), Rules.stamina_max(s), "ember") + "   ".join(buys.map(func(b):
		var price := Combat.way_price(b[2])
		var cost := int(price["n"])
		var nm := str(b[1]).replace(" ", "\u00a0")
		if int(price["have"]) < cost or (used and (str(b[2]) in ["shove"] + Combat.BONUS or GameState.feature_turn(str(b[2])) == "bonus action")):
			return "[color=%s]%s\u00a0%d[/color]" % [dim, nm, cost]
		if Combat.way() == str(b[2]):
			nm = "[color=%s]▸\u00a0%s[/color]" % [Ui.c("gold").to_html(false), nm]
		return "[url=%s]%s[/url]\u00a0[color=%s]%s[/color]" % [b[0], nm, dim, "free" if cost == 0 else str(cost)])) + ("\n" + "   ".join(uses) if not uses.is_empty() else "") + "\n"


## A BG3-style gilded section header for the sheet panel.
func _hdr(t: String) -> String:
	return "[center][color=%s]────  ✦  [b]%s[/b]  ✦  ────[/color][/center]" % [Ui.c("gold").to_html(false), t]


# ── Rests ────────────────────────────────────────────────────────────────────
func _rest(kind: String) -> void:
	if not Mode.can("rest"):
		return
	var r: Dictionary = GameState.short_rest() if kind == "short" else GameState.long_rest()
	_render_sheet()
	_say_me(_md(str(r["note"])))
	_last_player_msg = str(r["note"])
	_stream(Composer.envelope(str(r["gm"])))
	if kind == "long":
		_worldtick()


## The living world breathes between days: off-screen events surface as an aside
## and fold into memory. Chronicle owns the model call; this owns the bubble.
func _worldtick() -> void:
	var r := await Chronicle.world_tick()
	var events: Array = r.get("events", [])
	if events.is_empty():
		return
	var tick := " ".join(events)
	var rt := _bubble("gm")
	rt.append_text("[color=%s][i]Meanwhile… %s[/i][/color]" % [Ui.c("ink_dim").to_html(false), _bb(tick.left(400))])
	var nq: Dictionary = r.get("newQuest", {})
	if not nq.is_empty():
		rt.append_text("\n[color=%s][i]New thread: %s — %s[/i][/color]" % [
			Ui.c("gold").to_html(false), _bb(str(nq.get("title", ""))), _bb(str(nq.get("desc", "")))])
	Chronicle.record("(a day passes)", "Meanwhile: " + tick.left(300))


# ── Images ───────────────────────────────────────────────────────────────────
## Paint a cached painting into the tale AND behind it (the living backdrop).
## Takes an Art KEY now, not a URL — the Art Director owns every fetch, so an
## image can no longer arrive from a request this screen didn't make.
func _show_image(key: String) -> void:
	var tex := Art.texture_for(key)
	if tex == null or not is_inside_tree():
		return
	_show_backdrop(key)
	# Then inline, sized to the thread.
	var img := tex.get_image()
	var w := 520
	if img.get_width() > w:
		img.resize(w, img.get_height() * w / img.get_width(), Image.INTERPOLATE_LANCZOS)
	var rt := _bubble("gm")
	rt.add_image(ImageTexture.create_from_image(img))
	_scroll_bottom()


## The GM moved us somewhere new — quietly repaint the backdrop (no inline).
## Through the Art Director like everything else: this used to POST straight to
## /generate and could collide with a queued portrait on the one GPU, which is
## how a stranger's photograph landed in the scene slot (playtest #1). Keyed by
## place, so returning somewhere reuses its painting instead of repainting it.
func _repaint_scene(place: String) -> void:
	# CN-4 — THE MOOD IS PART OF THE KEY. It was the place alone, so the first
	# painting of a location served it forever: one plate across four days, three
	# weather states and every hour of them. The same tavern at dawn in clear
	# light and at deep night in a storm is not the same picture.
	var key := "scene-%s-%s-%s" % [GameState.world_id().validate_filename(),
		place.to_lower().replace(" ", "-").validate_filename().left(48),
		GameState.scene_mood()]
	# R6 FUN-28 / Performance §7 — the room CHANGES the instant you arrive.
	#
	# This used to do one thing: queue a bespoke ~25 s render in the NOW lane and
	# leave the old scene up until it landed. So the world visibly lagged the
	# story by half a minute, on the player's own GPU, competing with the
	# narrator — while six finished biome plates for this very world sat unused
	# in its package. Show the baked plate immediately (free, instant), and let
	# the bespoke painting replace it later from the IDLE lane if the player ever
	# generates one. Nothing waits on the GPU to feel like somewhere new.
	if not Art.has_art(key):
		var kind := ""
		for l in GameState.places():
			if l is Dictionary and str(l.get("name", "")) == place:
				kind = str(l.get("kind", ""))
				break
		var plate: Texture2D = Compiler.biome_art(GameState.world_id(),
			Compiler.biome_for_place(place, kind))
		if plate != null:
			_paint_backdrop(plate)
	var prompt := "%s, in the world of %s, %s. Atmospheric %s establishing scene, cinematic lighting, no people, no text." % [
		place, WorldSkin.world_name(GameState.world_id()),
		GameState.scene_mood_words(), Art.world_flavor()]
	Art.request(key, prompt, {"lane": Art.Lane.IDLE, "owner": self,
		"on_ready": func(k: String): _show_backdrop(k)})


## Fade a cached painting in as the room behind the words.
func _show_backdrop(key: String) -> void:
	var tex := Art.texture_for(key)
	if tex == null:
		return
	_paint_backdrop(tex)


## The actual crossfade, for either source — a baked biome plate on arrival, or
## the bespoke painting once it exists.
func _paint_backdrop(tex: Texture2D) -> void:
	if tex == null or not is_inside_tree():
		return
	_scene_art.texture = tex
	_scene_art.modulate.a = 0.0
	create_tween().tween_property(_scene_art, "modulate:a", 0.45, Ui.TIME["slow"] * 4.0)
	_ken_burns()


## The slow breath of the backdrop — Ken Burns, reduced-motion aware.
func _ken_burns() -> void:
	if Ui.reduce_motion:
		_scene_art.scale = Vector2.ONE
		return
	_scene_art.pivot_offset = _scene_art.size / 2.0
	_scene_art.scale = Vector2(1.03, 1.03)
	var tw := create_tween().set_loops()
	tw.tween_property(_scene_art, "scale", Vector2(1.09, 1.09), 24.0).set_trans(Tween.TRANS_SINE)
	tw.tween_property(_scene_art, "scale", Vector2(1.03, 1.03), 24.0).set_trans(Tween.TRANS_SINE)


func _conjure_scene() -> void:
	if _conjuring:
		return
	var last_gm := str(Tags.parse(_acc)["clean"]).strip_edges()
	if last_gm == "":
		var t: Array = Chronicle.transcript.filter(func(m): return m.get("role") == "assistant")
		if not t.is_empty():
			last_gm = str(t[-1].get("content", ""))
	if last_gm == "":
		_say_system("Nothing to paint yet — play a scene first.")
		return
	_conjuring = true
	_say_system("The scene paints itself…", "easel")
	# Keyed by the moment it depicts, and queued like everything else — the
	# GPU serves one master. A repeat of the same beat reuses its painting.
	var key := "scene-%s-%d" % [GameState.world_id().validate_filename(), abs(last_gm.left(400).hash())]
	var prompt := "The current scene: %s. Cinematic %s illustration, dramatic lighting, no text." % [
		last_gm.left(400), Art.world_flavor()]
	Art.request(key, prompt, {"lane": Art.Lane.NOW, "owner": self,
		"on_ready": func(k: String):
			_conjuring = false
			_show_image(k)})
	# The Director reports honestly: a failure says so instead of hanging.
	if not Art.art_progress.is_connected(_on_art_progress):
		Art.art_progress.connect(_on_art_progress)


func _on_art_progress(key: String, state: String) -> void:
	if state == "failed" and key.begins_with("scene-"):
		_conjuring = false
		_say_system("The art forge sputters — no image this time.")


# ── Sheet panel ──────────────────────────────────────────────────────────────
func _render_sheet() -> void:
	_render_chips()
	if _panel_mode == "codex" and _sheet_panel.visible:
		_render_codex()
		return
	var s := GameState.sheet()
	# The hero's painted face crowns the sheet (commissioned lazily).
	if str(s.get("name", "")) != "" and not Art.has_art("hero-" + GameState.cid().validate_filename()):
		Art.ensure_hero_portrait(GameState.cid(), s)
	var gold := Ui.c("gold_soft").to_html(false)
	var lines: Array[String] = []
	# The old text-link rail is gone — those six destinations are tabs in the
	# menu now (the Sheet button, or Ctrl+H, opens it).
	var dim := Ui.c("ink_dim").to_html(false)
	lines.append("[center][font_size=22][color=%s][b]%s[/b][/color][/font_size]" % [gold, _bb(str(s.get("name", "?")))])
	lines.append("[color=%s]%s %s  ·  Level %d[/color][/center]" % [dim, _bb(str(s.get("race", ""))), _bb(Rules.class_label(s)), int(s.get("level", 1))])
	lines.append("")
	var hp := int(s.get("hp", 10))
	var hp_max := maxi(1, int(s.get("hpMax", 10)))
	lines.append("AC [b]%d[/b]    %s [b]%d[/b]    Perception [b]%d[/b]" % [Rules.eff_ac(s, GameState.inv()),
		GameState.currency().capitalize(), int(s.get("gold", 0)), Rules.passive_perception(s)])
	# Compact HUD: vitals + things you can DO mid-scene. Everything you'd only
	# read (abilities, proficiencies, pack, feats) lives in THE MENU now.
	if int(s.get("exhaustion", 0)) > 0:
		lines.append("[color=%s]Exhaustion level %d[/color]" % [Ui.c("danger").to_html(false), int(s["exhaustion"])])
	var conds: Array = s.get("conditions", [])
	if not conds.is_empty():
		lines.append("[color=%s]%s[/color]" % [Ui.c("danger").to_html(false),
			_bb(", ".join(conds.map(func(c): return str(c.get("name", c)) if c is Dictionary else str(c))))])
	lines.append("%s %d/%d" % [_bb(GameState.stamina_word().capitalize()), int(s["stamina"]), Rules.stamina_max(s)])
	var spells: Array = s.get("spells", [])
	if not spells.is_empty():
		lines.append("")
		lines.append(_hdr("SPELLS"))
		for sp in spells:
			var lv := int(sp.get("level", 0))
			lines.append("  %s %s  [url=cast:%s]✦ cast[/url]" % [_bb(str(sp.get("name", ""))),
				("(%d %s)" % [Rules.mana_cost(lv), _bb(GameState.mana_word())]) if lv > 0 else "(cantrip)", str(sp.get("name", "")).uri_encode()])
		if Rules.mana_max(s) > 0:
			lines.append("  %s %d/%d" % [_bb(GameState.mana_word().capitalize()), int(s["mana"]), Rules.mana_max(s)])
	# Only features with an ACTION earn a HUD row; inert ones read in the menu.
	var acted := false
	for f in s.get("features", []):
		var key := GameState.feature_action_key(str(f))
		if key == "":
			continue
		if not acted:
			acted = true
			lines.append("")
			lines.append(_hdr("ACTIONS"))
		var left := GameState.feature_uses_left(key)
		lines.append("  %s  %s" % [_bb(str(f)),
			"[url=feat:%s]◆ use (%s)[/url]" % [key.uri_encode(), "%d %s" % [Rules.STAMINA_COST[key], _bb(GameState.stamina_word())] if Rules.STAMINA_COST.has(key) \
				else "%d/%d" % [left, int(GameState.FEATURE_ACTIONS[key]["uses"])]] if left > 0
			else "[color=%s]◇ spent[/color]" % Ui.c("ink_dim").to_html(false)])
	lines.append("")
	lines.append("[center][url=record]Open the Record ›[/url][/center]")
	# Same content → don't clear/rebuild (a needless repaint is a visible blink).
	var face := Art.round_tex(Art.hero_key(), 148)
	var sig := "\n".join(lines) + "|" + str(face)
	if sig == _sheet_sig:
		return
	_sheet_sig = sig
	_sheet_panel.clear()
	if face != null:
		_sheet_panel.append_text("[center]")
		_sheet_panel.add_image(face)
		_sheet_panel.append_text("[/center]\n")
	# Name + class, then a DRAWN HP bar (an image, not ▰▱ font glyphs).
	_sheet_panel.append_text(lines[0] + "\n" + lines[1] + "\n\n")
	_sheet_panel.append_text("HP [b]%d / %d[/b]  " % [hp, hp_max])
	_sheet_panel.add_image(_hud_bar(float(hp) / float(hp_max)))
	_sheet_panel.append_text("\n" + "\n".join(lines.slice(2)))


## The HUD's health bar, drawn: a night trough with an ink-thin frame, filled
## gold while healthy, ember-red once past half. Rebuilt per repaint — cheap.
func _hud_bar(ratio: float) -> ImageTexture:
	var w := 150
	var h := 12
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(Color(Ui.c("border"), 0.9))
	img.fill_rect(Rect2i(1, 1, w - 2, h - 2), Ui.c("night").lightened(0.05))
	var fill := int(float(w - 4) * clampf(ratio, 0.0, 1.0))
	if fill > 0:
		var col := Ui.c("gold") if ratio >= 0.5 else Ui.c("danger")
		img.fill_rect(Rect2i(2, 2, fill, h - 4), col)
		img.fill_rect(Rect2i(2, 2, fill, 3), col.lightened(0.25))  # a top light so it reads as a bar, not a stripe
	return ImageTexture.create_from_image(img)


## 🛒 The trading post — extracted to scenes/ui/merchant_window.gd (A0 split).
## The play screen owns only what is its: the Mode transitions, the keeper's
## remembered mood (_shop_markup), and telling the GM about the visit once.
func _open_shop() -> void:
	if not Mode.can("shop"):
		return
	# A TROUBLE THAT CAME TO A HEAD COSTS SOMETHING HERE. The GM chose the fallout
	# when the trouble began; the counter is where two of them are felt.
	var fall := GameState.fallout_at(GameState.here())
	if fall == "trade":
		Sfx.ui("ui_deny")
		_say_system(GameState.fallout_line(GameState.here(), fall).capitalize() + ".", "compass")
		return
	Mode.enter("Merchant")
	var win := preload("res://scenes/ui/merchant_window.gd").new()
	win.markup = _shop_markup * (1.5 if fall == "prices" else 1.0)
	win.haggled.connect(func(m: float): _shop_markup = m)
	win.counter_left.connect(_on_counter_left)
	add_child(win)
	win.popup_centered()


func _on_counter_left(deals: Array) -> void:
	Mode.enter("Exploration")
	_render_sheet()
	if not deals.is_empty():
		var summary := "*At the trader: %s.*" % "; ".join(deals)
		_say_me(_md(summary))
		_last_player_msg = summary
		# PY-1 - THE GM NEVER SEES THE NUMBER. It was handed "bought a Shock Blade
		# (25 credits)", asked to colour the exchange, and wrote "your purse is 30
		# credits lighter" - a figure no part of the engine ever produced, in a game
		# whose whole contract is that the table owns every number. The player has
		# already read the exact amount in the line above, which the engine wrote.
		# PY-7 — AND SAY WHERE THEY ARE. Asking the GM to colour an exchange, with
		# no location riding along, is an open invitation to invent a scene — and
		# the GM took it: leaving the merchant
		# put the player in a Night Market in The Sprawl, with a character from
		# another location somehow present. `here_pin()` already exists and says
		# exactly this — it was written for CN-1 (camped at a barrow-mound, woke
		# in a mead-hall) and applied only to the REST paths. Its own comment has
		# the reason it must ride here: "recency wins in a long context, so the
		# pin has to travel WITH the instruction, not sit above it."
		_stream(Composer.envelope("[%s Briefly color the exchange — the keeper's manner, a passing detail. Do NOT state amounts, prices or totals; the table has already told the player.%s]"
			% [Composer.without_amounts(summary.replace("*", "")), GameState.here_pin()]))


# ── The codex panel: the cast you've met and the threads you're pulling ─────
func _render_codex() -> void:
	_sheet_sig = ""  # the panel now holds codex text; the HUD must rebuild on return
	var gold := Ui.c("gold_soft").to_html(false)
	_sheet_panel.clear()
	_sheet_panel.append_text("%s [color=%s][b]The Cast[/b][/color]\n" % [Ui.ico("scroll", 18), gold])
	var codex = GameState.state.get("codex", [])
	var any := false
	if codex is Array:
		for n in codex:
			if not (n is Dictionary) or str(n.get("name", "")) == "":
				continue
			any = true
			var tex := Art.texture_for(Art.npc_key(str(n["name"])))
			if tex != null:
				var img: Image = tex.get_image()
				img.resize(48, 48 * img.get_height() / maxi(1, img.get_width()))
				_sheet_panel.add_image(ImageTexture.create_from_image(img))
				_sheet_panel.append_text("  ")
			_sheet_panel.append_text("[b]%s[/b] — %s" % [_bb(str(n["name"])), _bb(str(n.get("role", "")))])
			var disp := str(n.get("disposition", ""))
			if disp != "":
				var dcol := gold if disp in ["ally", "friendly", "warm"] else (Ui.c("danger").to_html(false) if disp in ["hostile", "enemy"] else Ui.c("ink_dim").to_html(false))
				_sheet_panel.append_text("  [color=%s]● %s[/color]" % [dcol, disp])
			if tex == null:
				_sheet_panel.append_text("  [url=portrait:%s]%s[/url]" % [str(n["name"]).uri_encode(), Ui.ico("easel", 16)])
			var note := str(n.get("note", ""))
			if note != "":
				_sheet_panel.append_text("\n[color=%s]%s[/color]" % [Ui.c("ink_dim").to_html(false), _bb(note)])
			_sheet_panel.append_text("\n\n")
	if not any:
		_sheet_panel.append_text("[color=%s]No one of note yet — the codex writes itself as you meet people.[/color]\n\n" % Ui.c("ink_dim").to_html(false))
	_sheet_panel.append_text("[color=%s][b]Quests[/b][/color]\n" % gold)
	var quests = GameState.state.get("quests", [])
	var anyq := false
	if quests is Array:
		for q in quests:
			if q is Dictionary and str(q.get("title", "")) != "":
				anyq = true
				_sheet_panel.append_text("%s %s%s\n" % [Chronicle.quest_mark(q), _bb(str(q["title"])),
					(" — " + _bb(str(q.get("desc", "")))) if str(q.get("desc", "")) != "" else ""])
	if not anyq:
		_sheet_panel.append_text("[color=%s]No threads yet — make a promise, take a job, swear revenge.[/color]\n" % Ui.c("ink_dim").to_html(false))


## Quietly give the newest face-less codex NPC a portrait (one per update).
func _auto_portrait() -> void:
	var codex = GameState.state.get("codex", [])
	if not (codex is Array):
		return
	for n in codex:
		if n is Dictionary and str(n.get("name", "")) != "":
			var key := Art.npc_key(str(n["name"]))
			# PY-16. `has_art` is only true once the paint FINISHES, ~20 s later,
			# so every codex update inside that window called this again and said
			# "Painting Cael Mercer…" a second time. `request` refused the
			# duplicate work correctly — it was only the narration that doubled.
			# `Art.status` knows the difference between finished and in flight.
			if Art.status(key) == "":
				_conjure_portrait(str(n["name"]))
				return


## Give a codex NPC a face: generate from their appearance anchor, cache, redraw.
func _conjure_portrait(nm: String) -> void:
	var entry := {}
	for n in GameState.state.get("codex", []):
		if n is Dictionary and str(n.get("name", "")).nocasecmp_to(nm) == 0:
			entry = n
			break
	var look := str(entry.get("appearance", entry.get("note", "")))
	_say_system("Painting %s…" % nm, "easel")
	await Art.ensure(Art.npc_key(nm),
		"portrait of %s, %s. %s character portrait, painterly, head and shoulders" % [nm, look,
		{"neonspire": "cyberpunk", "everyday": "contemporary"}.get(GameState.world_id(), "fantasy")])
	if _panel_mode == "codex":
		_render_codex()


# ── M2: tune / snapshots / atlas ─────────────────────────────────────────────
## Re-open the Session Zero knobs mid-campaign; saved live to the gm kind.
func _session_zero_retune() -> void:
	var tuner := preload("res://scenes/ui/gm_tuner.gd").new()
	tuner.initial = GameState.state.get("gm", {}) if GameState.state.get("gm") is Dictionary else {}
	tuner.tuned.connect(func(_knobs: Dictionary): _say_system("The table's tone shifts.", "tune"))
	add_child(tuner)
	tuner.popup_centered()


## 💾 A chapter marker: the chronicler distills the recent tale, in this process.
func _save_snapshot() -> void:
	if Chronicle.transcript.is_empty():
		_say_system("Nothing to chronicle yet — play a little first.")
		return
	_say_system("The chronicler sets down this chapter…", "save")
	var snap := await Chronicle.save_chapter()
	if not snap.is_empty():
		Sfx.ui("save")   # MIL §5 — saving is visible AND audible, or it isn't trusted
		_say_system("Chapter saved: %s" % str(snap.get("title", "untitled")), "save")
		GameState.remember_adventure()
	else:
		# MIL §6 — the world faltering, never a status code.
		Sfx.ui("ui_deny")
		_say_system("The chronicler's ink ran dry — the chapter didn't set. Try again in a moment.")


## Resume from a chapter: its summary re-anchors the GM's context.
func _recall_snapshot(id: String) -> void:
	for sn in Chronicle.chapters():
		if sn is Dictionary and str(sn.get("id", "")) == id:
			_say_me(_bb("We pick the tale back up at: %s" % str(sn.get("title", ""))))
			_last_player_msg = "We resume from a saved chapter."
			_stream(Composer.envelope("[We resume from this saved chapter — treat it as where the story stands: %s. Re-set the scene and continue.]" % str(sn.get("story_so_far", ""))))
			return


## 🗺 The painted map: the world's key art with its places marked.
## (The old text atlas bubble folded into this — the map IS the atlas.)
func _open_world_map() -> void:
	var locs: Array = GameState.places()
	if locs.is_empty():
		for w in GameState.global_get("cworlds", []):
			if w is Dictionary and str(w.get("id", "")) == GameState.world_id():
				locs = w.get("locations") if w.get("locations") is Array else []
	if locs.is_empty():
		_say_system("No charted places to map yet.")
		return
	var dlg := AcceptDialog.new()
	MythEnvironment.mount(dlg, "env-maptable", "dust", [Vector2(0.93, 0.9)])
	dlg.title = str(GameState.character.get("name", "the world")).split(":")[0]
	dlg.ok_button_text = "Close the map"
	Art.ensure_world_chart(GameState.world_id())
	var map := preload("res://scenes/ui/world_map.gd").new()
	map.locations = locs
	map.regions = GameState.regions()   # AT-3: the tier above a place
	var world_d: Dictionary = GameState.state.get("world") if GameState.state.get("world") is Dictionary else {}
	map.here = str(world_d.get("here", ""))
	map.seen = world_d.get("seen") if world_d.get("seen") is Array else []
	map.fog = bool(GameState.rule("fog", true))
	map.quest_text = Chronicle.quests_text()
	map.travel_requested.connect(func(place):
		dlg.queue_free()
		_travel_to(place))
	map.enter_requested.connect(func(place):
		dlg.queue_free()
		_open_place_map(place))
	dlg.add_child(map)
	add_child(dlg)
	# THE ATLAS DESERVES THE SCREEN. This opened at the map's own 680x430 minimum
	# — a postage stamp of world with a frame round it — which is also why the
	# city grid read as graph paper: at that size there is no room for a district
	# to be a district. Same clamp `character_screen` uses, and for the same
	# reason it needed one: a fixed size never fits every window, and the ceiling
	# has to be the screen or the OK button walks off the bottom.
	var avail := Vector2(get_tree().root.get_visible_rect().size)
	dlg.min_size = Vector2i(mini(1500, int(avail.x) - 8), mini(940, int(avail.y) - 8))
	dlg.max_size = Vector2i(int(avail.x) - 8, int(avail.y) - 8)
	dlg.size = dlg.min_size
	dlg.popup_centered()
	Ui.ritual_open(dlg)


## A new day. Drawn once, by whoever moved the clock — never by the GM
## remembering to tag it.
func _on_day_changed(day: int, time_of_day: String) -> void:
	_say_system("%s — day %d" % [time_of_day, day], "hourglass")
	if GameState.tale_over() and not Combat.active():      # a fight is finished first
		_epitaph()


## The light or the weather turned. Repaint where we already are — no tag, no
## travel, no player action needed. Silent: it is set dressing, not an event.
func _on_mood_changed(_mood: String) -> void:
	if _conjuring or Combat.active:
		return
	var place := GameState.here()
	if place != "":
		_repaint_scene(place)


## [[place name="Saltwick" kind=settlement scope=local region="The Reach"]]
##
## The refusal is spoken, not swallowed. A GM that is told "Saltwick is beyond
## this tale's reach for now" can write around it; a GM whose tag vanished
## silently will keep emitting it, and the player will keep reading about a town
## that never appears on their map.
func _gm_makes_place(a: Dictionary) -> void:
	var nm := str(a.get("name", "")).strip_edges()
	if nm == "":
		return
	var why := GameState.add_place({
		"name": nm,
		"kind": str(a.get("kind", "landmark")),
		"lore": str(a.get("lore", "")),
		"shop": str(a.get("shop", "")),
		"region": str(a.get("region", "")),
		"scope": str(a.get("scope", "local")),
		"size": str(a.get("size", "")),
	})
	if why == "":
		_say_system("%s is added to the chart." % nm, "compass")
		Sfx.play("chime")
	elif not why.begins_with(nm) or why.find("already") < 0:
		# "already on the chart" is not worth a line — the world simply knew it.
		_say_system(why, "compass")


## [[trouble place="Gallows Quay" what="press-gangs are taking men off the quay"
##   clock=6]]   and   [[clock place="Gallows Quay" tick=1]]
##
## What is going wrong here, and how far along it is. The engine owns the clock —
## its size, its filling, when it runs out — and the GM owns what it IS.
##
## A clock rather than a sentence because that is the difference between a town
## that is DESCRIBED and one that is ALIVE: segmented state that persists across
## visits and advances whether or not the player is there. Blades in the Dark and
## Apocalypse World's fronts arrived at it independently, and it is the one
## mechanism the research on this was unanimous about.
func _gm_makes_trouble(a: Dictionary) -> void:
	var where := str(a.get("place", "")).strip_edges()
	if where == "":
		where = GameState.here()
	var why := GameState.set_trouble(where, str(a.get("what", "")), int(a.get("clock", 6)),
		str(a.get("reach", "town")).strip_edges().to_lower(),
		{"fallout": str(a.get("fallout", "")), "thread": str(a.get("thread", "")), "title": str(a.get("title", ""))})
	if why != "":
		_say_system(why, "compass")
		return
	# NOT "trouble is brewing": that told the player about a secret the moment the
	# GM thought of it. Whether they hear is the engine's call — see notice_troubles.
	GameState.notice_troubles()


## Everything the engine says about a trouble — heard of, a lead, worse, eased,
## come to a head — arrives here, worded, from the moment it happened. A METHOD,
## for the reason `_on_purse_changed` is one (PL-5, freed lambda captures).
func _on_trouble_news(line: String) -> void:
	_say_system(line, "compass")
	Chronicle.chronicle_updated.emit()   # the quest log moved with it


## [[uncover place="Gallows Quay"]] — the player has found out a secret trouble.
func _gm_uncovers(a: Dictionary) -> void:
	var where := str(a.get("place", "")).strip_edges()
	var why := GameState.uncover_trouble(where if where != "" else GameState.here())
	if why != "":
		_say_system(why, "compass")


## [[clue place="Gallows Quay" note="..."]] — a lead on a trouble.
func _gm_finds_clue(a: Dictionary) -> void:
	var where := str(a.get("place", "")).strip_edges()
	var why := GameState.add_clue(where if where != "" else GameState.here(), str(a.get("note", "")))
	if why != "":
		_say_system(why, "compass")


func _gm_ticks_clock(a: Dictionary) -> void:
	var where := str(a.get("place", "")).strip_edges()
	var why := GameState.tick_trouble(where if where != "" else GameState.here(), int(a.get("tick", 1)))
	if why != "":
		_say_system(why, "compass")
		return
	GameState.notice_troubles()   # a secret that comes to a head where you stand is out


## [[site name="The Drowned Bell" kind=fence ward=3 settlement="Gallows Quay"
##   lore="Buys what the tide brings in, no questions asked."]]
##
## The tier below [[place]]: a building INSIDE a town, attached to one of the
## quarters the plan already generated. Before this the GM could charter a place
## on the chart and the town the player stood in never moved — `site_probe`
## measured exactly that, and it is the difference between a map the story can
## write on and a map it can only point at.
##
## The refusal is spoken, like every other. It names the rule and, where it can,
## the legal answers — "Gallows Quay has wards 0-6" teaches the next attempt in
## a way "no" never does, and that matters more here than for a hosted model:
## the tool-calling literature is clear that small local models recover from
## vague errors far worse than large ones do.
func _gm_makes_site(a: Dictionary) -> void:
	var nm := str(a.get("name", "")).strip_edges()
	if nm == "":
		return
	var town := str(a.get("settlement", "")).strip_edges()
	if town == "":
		town = GameState.here()          # the town we are standing in, if unsaid
	var why := GameState.add_site({
		"name": nm,
		"kind": str(a.get("kind", "landmark")),
		"ward": int(a.get("ward", -1)),
		"settlement": town,
		"lore": str(a.get("lore", "")),
		"shop": str(a.get("shop", "")),
	})
	if why == "":
		_say_system("%s now stands in %s." % [nm, town], "compass")
		Sfx.play("chime")
	elif why.find("already stands") < 0:
		_say_system(why, "compass")


## [[road from="Hearthwood Market" to="The Drowned Chapel" state="blocked"
##   name="the Weir Road"]] — AT-2. The story closes a road, or opens one, or
## admits that one has gone bad.
##
## Both ends must already be on the chart. Otherwise this is a second way to
## create a place, one that skips add_place's veto entirely — the GM could name
## a road to Atlantis and put Atlantis on the map as a side effect.
func _gm_makes_road(a: Dictionary) -> void:
	var from_ := str(a.get("from", "")).strip_edges()
	var to_ := str(a.get("to", "")).strip_edges()
	if from_ == "" or to_ == "":
		return
	var why := GameState.set_road({
		"from": from_, "to": to_,
		"state": str(a.get("state", Rules.ROAD_DEFAULT)),
		"name": str(a.get("name", "")),
	})
	if why == "already":
		return   # the road was already like that; the world simply knew
	if why != "":
		_say_system(why, "compass")
		return
	var st := str(a.get("state", Rules.ROAD_DEFAULT)).to_lower()
	var road_name := str(a.get("name", ""))
	var subject := road_name if road_name != "" else "The road between %s and %s" % [from_, to_]
	Sfx.play("chime")
	_say_system("%s is %s." % [subject, str(Rules.road_rule(st)["why"])], "compass")


## [[region name="The Ashen Marches" lore="..."]] — the frontier opens.
## Rare by construction (Rules.SCOPE_LEVEL.far), so it reads as an event.
func _gm_makes_region(a: Dictionary) -> void:
	var nm := str(a.get("name", "")).strip_edges()
	if nm == "":
		return
	var why := GameState.add_region({"name": nm, "lore": str(a.get("lore", "")),
		"biome": str(a.get("biome", ""))})
	if why == "":
		_say_system("A new region is charted: %s." % nm, "compass")
		Sfx.play("sting")
	elif why.find("already") < 0:
		_say_system(why, "compass")


## AT-6 — THE TALE NAMING A PLACE PUTS IT ON THE CHART, unvisited.
##
## Baldur's Gate II prints "Your world map has been updated" when an NPC mentions
## somewhere you have never been; this is that, and it is the whole reason the
## three-state fog exists. Without it the GM can say "word reaches you of the
## Sunken Fort", the player opens the Atlas, and the Atlas says there is no such
## place — the map calling the narrator a liar, in a game that is nothing but a
## narrator.
##
## Reads the accumulated reply rather than the [[scene]] tag, because being TOLD
## about somewhere is exactly the case where no tag fires. `_track_here` handles
## the other half: prose that moves you.
##
## FOUR CHARACTERS MINIMUM, and full-name matching only. A gazetteer holds names
## like "The Office" and "Home"; a looser match would have the GM mention a home
## and silently chart someone's apartment across the map.
func _hear_named_places() -> void:
	var prose := _acc.to_lower()
	if prose.strip_edges() == "":
		return
	for l in GameState.places():
		if not (l is Dictionary):
			continue
		var nm := str(l.get("name", ""))
		if nm.length() < 4 or GameState.heard_of(nm):
			continue
		if prose.contains(nm.to_lower()):
			GameState.hear_of(nm)


## AT-5 — THE INSIDE OF A PLACE.
##
## A settled place is never fogged and an unsettled one is; `LocalMap` decides
## which from `kind`, so this does not have to know the rule and cannot disagree
## with the generator about it.
##
## Walking a room is recorded per place, keyed by the place's own name — the
## world's `seen` list is a list of PLACES and would collide with a room called
## "The Way In" the moment two ruins had one.
func _open_place_map(place: String) -> void:
	var kind := ""
	for l in GameState.places():
		if l is Dictionary and str(l.get("name", "")) == place:
			kind = str(l.get("kind", ""))
	var lm := LocalMap.for_place(GameState.world_id(), place, kind)
	if lm.nodes.is_empty():
		_say_system("There is nothing charted inside %s." % place, "compass")
		return
	var world: Dictionary = GameState.state.get("world") if GameState.state.get("world") is Dictionary else {}
	var inside: Dictionary = world.get("inside") if world.get("inside") is Dictionary else {}
	var rec: Dictionary = inside.get(place) if inside.get(place) is Dictionary else {}
	var dlg := AcceptDialog.new()
	dlg.title = place
	dlg.ok_button_text = "Step back out"
	var view := preload("res://scenes/ui/place_map.gd").new()
	view.lm = lm
	view.here_room = str(rec.get("here", str(lm.nodes[0]["name"])))
	view.walked = rec.get("walked") if rec.get("walked") is Array else [str(lm.nodes[0]["name"])]
	# AT-19 — the player asks this place for something the plan does not show. The
	# GM decides whether it is here (the story's call); the engine decides whether
	# that answer is legal (a real kind, a real ward, a free name, a trade a place
	# this size could carry) and puts it on the map.
	view.asked.connect(func(query: String):
		var said: Dictionary = await Chronicle.ask_after(place, kind, query)
		var out: Dictionary = GameState.answer_ask(place, query, said)
		var line := str(out.get("line", ""))
		if bool(out.get("found", false)):
			LocalMap.forget("%s|%s" % [GameState.world_id(), place])
			view.lm = LocalMap.for_place(GameState.world_id(), place, kind)
			Sfx.play("chime")
		view.answered(line)
		view.queue_redraw()
		# The transcript keeps it too: what the town told you is part of the tale.
		_say_system("You ask after %s. %s" % [query, line], "compass"))
	view.enter_room.connect(func(room):
		var w2: Dictionary = GameState.state.get("world") if GameState.state.get("world") is Dictionary else {}
		var ins: Dictionary = w2.get("inside") if w2.get("inside") is Dictionary else {}
		var r2: Dictionary = ins.get(place) if ins.get(place) is Dictionary else {}
		var walked: Array = r2.get("walked") if r2.get("walked") is Array else []
		if not walked.has(room):
			walked.append(room)
		r2["walked"] = walked
		r2["here"] = room
		ins[place] = r2
		w2.erase("spot")
		w2.erase("away")
		w2["inside"] = ins
		GameState.save_kind("world", w2)
		view.here_room = room
		view.walked = walked
		Sfx.ui("travel")
		# The GM narrates arrival, which is what makes a room a place rather than
		# a dot. The map moved the pin; the story says what is there.
		#
		# That comment was true of nothing: this posted a local line and no turn,
		# so walking into the inn on the town map never reached the story. It
		# closes the plan the way travelling from the chart does — the answer is
		# in the transcript, behind the window — and asks for a turn.
		_say_system("You move to %s, within %s." % [room, place], "compass")
		if Mode.can("send_message"):
			dlg.queue_free()
			_last_player_msg = "I go to %s in %s." % [room, place]
			_stream(Composer.envelope("[I walk to %s, within %s. Describe briefly what I find there — who is about, and what they want.]" % [room, place])))
	# THE VIEW GOES IN THE DIALOG, AND THE DIALOG GOES IN THE TREE, BEFORE IT IS
	# DRESSED. This called `dress_dialog(dlg, view)` and then `add_child(dlg)`,
	# and never added `view` to `dlg` at all — `dress_dialog` styles and caps a
	# content node, it does not parent one. So stepping into a town opened a
	# themed, EMPTY window, and dressing it before it had a tree raised
	# "data.tree is null" and abandoned the cap half-way. Every other caller
	# dresses from the dialog's own `_ready`, once it is in the tree. Nobody saw
	# it because nothing could reach this function — the Atlas tab never wired
	# "step inside" (AT-5) — and every harness built the town map on its own.
	dlg.add_child(view)
	add_child(dlg)
	Ui.dress_dialog(dlg, view)
	var lavail := Vector2(get_tree().root.get_visible_rect().size)
	dlg.min_size = Vector2i(mini(1300, int(lavail.x) - 8), mini(860, int(lavail.y) - 8))
	dlg.max_size = Vector2i(int(lavail.x) - 8, int(lavail.y) - 8)
	dlg.size = dlg.min_size
	dlg.popup_centered()
	dlg.confirmed.connect(dlg.queue_free)
	dlg.canceled.connect(dlg.queue_free)


## Auto here-tracking: the GM's [[scene]] prose moves the pin when the place
## matches a charted location — the map follows the story without a click.
func _track_here(place: String) -> void:
	var pl := place.to_lower()
	# AT-17: the town's own tavern is INSIDE the town. Moving the pin to its mark on
	# the chart would walk the player out of the town, and out of its trouble.
	var own := GameState.tavern_of(GameState.here()).to_lower()
	if own != "" and pl.contains(own):
		return
	for l in GameState.places():
		if not (l is Dictionary):
			continue
		var nm := str(l.get("name", ""))
		if nm == "" or not (pl.contains(nm.to_lower()) or nm.to_lower().contains(pl)):
			continue
		GameState.arrive(nm)
		return


func _travel_to(place: String) -> void:
	if not Mode.can("send_message"):
		return
	# AT-2 — a closed road turns you back, and says which road and why. Checked
	# BEFORE the clock moves: a journey you cannot make costs no hours.
	var shut := GameState.travel_blocked(place)
	if shut != "":
		Sfx.ui("ui_deny")
		_say_system(shut, "compass")
		return
	var world = GameState.state.get("world") if GameState.state.get("world") is Dictionary else {}
	world["here"] = place
	world.erase("spot")
	world.erase("away")
	# The map remembers: fog burned away stays away.
	GameState.hear_of(place)
	world = GameState.state.get("world") if GameState.state.get("world") is Dictionary else {}
	var seen: Array = world.get("seen") if world.get("seen") is Array else []
	if not seen.has(place):
		seen.append(place)
	world["seen"] = seen
	GameState.save_kind("world", world)
	# A journey costs what its distance costs. This was one tick to anywhere, so
	# crossing a realm cost exactly what crossing a street did — and the clock is
	# the only thing that made distance mean anything at all.
	GameState.advance_time(GameState.travel_cost(place))
	Sfx.ui("travel")   # MIL — departure has a sound; the road opens
	Sfx.follow()
	_say_system("You set off for %s." % place, "compass")
	GameState.notice_troubles()
	# Distance is the one cost that is invisible in the prose — the clock moved,
	# and nothing on screen says a far road spent more of the day than a near one.
	_coach("travel",
		"The chart remembers every place you reach. Ctrl+M opens the Atlas — "
		+ "and distance is paid in hours, so a far road costs more of the day than a near one.",
		"compass")
	_repaint_scene(place)
	_last_player_msg = "I travel to %s." % place
	# The road is never guaranteed — and how likely is now the ROAD's business:
	# 1-in-5 on an open one, 3-in-5 on a road the story has called dangerous.
	if randf() < GameState.travel_peril(place):
		_stream(Composer.envelope("[I travel to %s — but something finds me on the road. Run a brief encounter (a threat, a stranger, or a wonder), then let me arrive.]" % place))
	else:
		_stream(Composer.envelope("[I travel to %s. Describe the journey briefly and my arrival — who is about, what I notice first.]" % place))


## Dusk cools the scene; deep night darkens it (time-of-day tint).
const _TIME_TINT := [Color(1.0, 0.92, 0.85), Color(1, 1, 1), Color(1, 1, 1), Color(1.0, 0.97, 0.9), Color(0.95, 0.85, 0.85), Color(0.8, 0.78, 0.9), Color(0.62, 0.62, 0.78)]


var _last_tint_ti := -1
var _was_fighting := false


func _apply_time_tint() -> void:
	var ti := clampi(int(GameState.clock().get("ti", 1)), 0, _TIME_TINT.size() - 1)
	if ti == _last_tint_ti:
		return  # stacking a fresh tween every render made the light pump/flicker
	_last_tint_ti = ti
	var target: Color = _TIME_TINT[ti]
	target.a = _scene_art.modulate.a
	create_tween().tween_property(_scene_art, "modulate", target, 1.2)


## The banner chips: time · weather · place · quest · party wounds.
## The chart hides itself in combat; the gap it reserves goes with it.
func _sync_mini_gap() -> void:
	if is_instance_valid(_mini_gap) and is_instance_valid(_mini_map):
		_mini_gap.visible = _mini_map.visible


## The signal carries the new total and `_render_chips` takes none, so this is
## the adaptor. A METHOD rather than a lambda on purpose: PL-5 is open about
## freed lambda captures on autoload signals, and a bound method is dropped
## automatically when the node goes.
func _on_purse_changed(_total: int) -> void:
	_render_chips()


func _render_chips() -> void:
	_apply_time_tint()
	_render_suggestions()   # the verbs track the same state the chips do
	var c: Dictionary = GameState.clock()
	var bits: Array[String] = []
	# R6 PLAY-01 / STR-04 — HP and purse led this row's absence: the two numbers
	# a player needs continuously lived ONLY inside the Record modal, so the
	# honest answer to "am I dying?" was "open a dialog and read". They go first,
	# and HP takes the wound colour as it falls so the state is legible at a
	# glance rather than requiring arithmetic.
	var sh := GameState.sheet()
	var hp := int(sh.get("hp", 0))
	var hp_max := maxi(1, int(sh.get("hpMax", 1)))
	var frac := float(hp) / float(hp_max)
	var hp_col: Color = Ui.c("ink") if frac > 0.5 else (Ui.c("ember") if frac > 0.25 else Ui.c("danger"))
	bits.append("[color=#%s]%s %d/%d[/color]" % [hp_col.to_html(false), Ui.ico("blood", 15), hp, hp_max])
	bits.append("%s %d %s" % [Ui.ico("coins", 15), int(sh.get("gold", 0)), GameState.currency()])
	var wx := str(c.get("wx", {}).get("name", "")) if c.get("wx") is Dictionary else ""
	bits.append("%s %s · Day %d %s" % [Ui.ico("hourglass", 15), GameState.TIMES[clampi(int(c.get("ti", 0)), 0, GameState.TIMES.size() - 1)], int(c.get("day", 1)), wx])
	var here := _bb(GameState.whereabouts())
	if here != "":
		bits.append("%s %s" % [Ui.ico("compass", 15), here])
	var quests = GameState.state.get("quests", [])
	if quests is Array:
		for q in quests:
			if q is Dictionary and str(q.get("status", "active")) == "active" and str(q.get("title", "")) != "":
				bits.append("◈ " + str(q["title"]).left(36))
				break
	if bool(GameState.sheet().get("inspiration", false)):
		bits.append("%s Inspiration" % Ui.ico("star", 15))
	for cmp in GameState.sheet().get("companions", []):
		if cmp is Dictionary:
			var chp := int(cmp.get("hp", 0))
			for m in Combat.data().get("combatants", []) if Combat.active() else []:      # the sheet learns of it when the fight is over
				if m["side"] == "ally" and str(m["name"]) == str(cmp.get("name", "")):
					chp = int(m["hp"])
			var cmax := maxi(1, int(cmp.get("hpMax", 1)))
			var wound := (Ui.ico("blood", 15) + " ") if chp * 3 < cmax else ""
			bits.append("%s%s %s %d/%d" % [wound, Ui.ico("sword", 15), str(cmp.get("name", "")), chp, cmax])
	var chips: RichTextLabel = $Margin/Split/ChatBox/Chips
	chips.add_theme_color_override("default_color", Ui.c("ink_dim"))
	chips.text = "[center]%s[/center]" % "     ".join(bits)


## Keyboard: Ctrl+S sheet · Ctrl+L codex · Ctrl+R retell · Space next turn
## (combat, when not typing) · Esc back to the message box.
## Controller: the pad's app actions (Pad autoload registers them) and the
## combat grid cursor. Focus traversal itself rides the built-in ui_* actions;
## this only covers the play screen's custom surfaces.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("mf_roll") and _roll_bar.visible:
		_roll_pending()
	elif event.is_action_pressed("mf_end_turn") and Mode.is_state("Combat"):
		_on_combat_action("cnext")
	elif event.is_action_pressed("mf_menu"):
		_msg.grab_focus()
	elif Mode.is_state("Combat") and _battle_grid.is_visible_in_tree() and not _msg.has_focus():
		if event.is_action_pressed("mf_spell_next"):
			_cycle_spell(1)
		elif event.is_action_pressed("mf_spell_prev"):
			_cycle_spell(-1)
		elif event.is_action_pressed("mf_roll"):   # no roll is waiting: it puts more into the spell
			_stronger()
		elif event.is_action_pressed("mf_bend"):
			var all: Array = [""] + Combat.bends(_armed_spell)
			_bend(all[(all.find(Combat.bend()) + 1) % all.size()])
		elif event.is_action_pressed("ui_cancel") and _armed_spell != "":
			_arm("")
		elif event.is_action_pressed("ui_left"):
			_battle_grid.pad_move(-1, 0)
		elif event.is_action_pressed("ui_right"):
			_battle_grid.pad_move(1, 0)
		elif event.is_action_pressed("ui_up"):
			_battle_grid.pad_move(0, -1)
		elif event.is_action_pressed("ui_down"):
			_battle_grid.pad_move(0, 1)
		elif event.is_action_pressed("ui_accept"):
			_battle_grid.pad_activate()


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.ctrl_pressed and event.keycode == KEY_S:
		_panel_mode = "sheet"  # Ctrl+S toggles the sidebar HUD; the button opens the menu
		$Margin/Split/ChatBox/Input/CodexBtn.set_pressed_no_signal(false)
		_sheet_panel.visible = not _sheet_panel.visible
		if _sheet_panel.visible:
			_render_sheet()
	elif event.ctrl_pressed and event.keycode == KEY_L:
		var btn2: Button = $Margin/Split/ChatBox/Input/CodexBtn
		btn2.button_pressed = not btn2.button_pressed
	elif event.ctrl_pressed and event.keycode == KEY_R:
		_regen()
	elif event.ctrl_pressed and event.keycode == KEY_E:
		_edit_last()
	elif event.keycode == KEY_SPACE and Mode.is_state("Combat") and not _msg.has_focus():
		_on_combat_action("cnext")
	elif event.ctrl_pressed and event.keycode == KEY_M:
		_open_character_screen("Atlas")
	elif event.ctrl_pressed and event.keycode == KEY_J:
		# The Journal folded into the Lore Book (A0 split) — Quests, The Cast,
		# and Chronicle tabs cover everything the inline manuscript showed.
		_open_lore_book()
	elif event.ctrl_pressed and event.keycode == KEY_I:
		_open_inventory()
	elif event.ctrl_pressed and event.keycode == KEY_K:
		_open_character_screen("Destiny")
	elif event.ctrl_pressed and event.keycode == KEY_H:
		_open_character_screen()
	elif event.keycode == KEY_ESCAPE and _armed_spell != "":
		_arm("")
	elif event.keycode == KEY_ESCAPE:
		_msg.grab_focus()


## ✨ The Constellation of Destiny (docs/rituals/SkillTree.md): the class's
## whole road as a night sky; a fresh level flares alight after the ceremony.
func _open_skill_tree(pulse_level := -1) -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "The %s of %s" % [WorldSkin.tree_title(GameState.world_id()), str(GameState.sheet().get("name", "the hero"))]
	dlg.ok_button_text = "Return to the tale"
	var tree := preload("res://scenes/ui/skill_tree.gd").new()
	tree.pulse_level = pulse_level
	dlg.add_child(tree)
	add_child(dlg)
	dlg.popup_centered()
	Ui.ritual_open(dlg)
	dlg.confirmed.connect(dlg.queue_free)


## 🛡 The Hero's Record (docs/rituals/CharacterScreen.md): identity before
## statistics — a reading surface; actions live in the Pack and side sheet.
## The Lore Book (M-C): the world's illustrated encyclopedia, grown from play.
func _open_lore_book(at := "") -> void:
	if Mode.busy:
		return
	var book := preload("res://scenes/ui/lore_book.tscn").instantiate()
	if at != "":
		book._active = at  # open on a specific tab (e.g. Chronicle)
	book.resume_requested.connect(func(sid: String):
		book.queue_free()
		_recall_snapshot(sid))
	add_child(book)
	Ui.reveal(book)


## THE MENU — one screen, every destination a tab (Record/Gear/Skills/Powers/
## Story/Destiny/Atlas/Chronicle/The Table). Opens on whichever tab you asked
## for, so nothing is buried behind a text link any more.
func _open_character_screen(at := "", pulse := -1) -> void:
	# can_panels() (not can) so the sheet/inventory opens even mid-stream (busy) —
	# viewing is safe; equip/sell inside still honour can("panels").
	if not Mode.can_panels():
		return
	var rec := preload("res://scenes/ui/character_screen.gd").new()
	# R7-03 — the Record is the densest data surface in the game (nine tabs,
	# thirteen equipment wells, stat rows). At the environment's default veil the
	# fireside painting competed with all of it for the eye. A forge screen is
	# mostly empty and can carry a bright room; this one cannot.
	MythEnvironment.mount(rec, "env-fireside", "dust", [Vector2(0.1, 0.2)]).scrim = 0.80
	rec.pulse_level = pulse
	if at != "":
		rec._active = at
	rec.travel_requested.connect(_travel_to)
	rec.enter_requested.connect(_open_place_map)   # AT-5: the Atlas tab's way into a town
	rec.resume_requested.connect(_recall_snapshot)
	rec.save_chapter_requested.connect(_save_snapshot)
	rec.leave_requested.connect(_leave_to_hall)
	# Gear changes (equip/sell) happen inside the menu now — repaint the HUD after.
	rec.tree_exited.connect(func():
		if is_inside_tree():
			_render_sheet())
	add_child(rec)
	rec.popup_centered()
	Ui.ritual_open(rec)


# ── Text helpers ─────────────────────────────────────────────────────────────
## Escape model/user text so it can't inject BBCode.
func _bb(s: String) -> String:
	return s.replace("[", "[lb]")


## Roll-result lines use markdown ** ** — show them bold in our bubbles.
func _md(s: String) -> String:
	var out := _bb(s)
	for mark in [["**", "b"], ["*", "i"]]:
		var parts := out.split(mark[0])
		if parts.size() % 2 == 1:      # an odd one out is a star somebody meant
			out = ""
			for i in parts.size():
				out += ("[%s]%s[/%s]" % [mark[1], parts[i], mark[1]]) if i % 2 == 1 else parts[i]
	return out


## BT-14: whom this attacks, or "". The model reads it, and only when the words might be
## an attack; the old pattern stands behind it for a PC with no model, and so that a plain
## "I attack the bandit" can never be misread. `told`: the narrator already called for a
## roll to hit, so the words do not matter.
func _foes_of(msg: String, scene: String, told := false) -> String:
	if scene.strip_edges() == "" or not (told or Tags.sounds_violent(msg) or _names_a_spell(msg) != ""):
		return ""
	Mode.busy = true
	_send_btn.disabled = true
	var foes := await Chronicle.read_foes(msg, scene, told)
	Mode.busy = false
	_send_btn.disabled = false
	if foes == "":
		var said := Tags.detect_player_attack(msg)
		if said != "" and Chronicle.in_scene(said, scene):
			foes = said
	return foes


## The harming spell of yours these words name, or "".
func _names_a_spell(msg: String) -> String:
	for s in GameState.sheet().get("spells", []):
		var nm := str(s.get("name", ""))
		if nm != "" and msg.containsn(nm) and not Combat.is_aid(nm):
			return nm
	return ""
