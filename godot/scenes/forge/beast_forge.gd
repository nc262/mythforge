extends ForgeFlow
## The Beast Forge: describe a creature, see it painted, see it turn in 3D, and keep it or
## make it again. It joins the world the moment it is painted, and fights in a borrowed
## body until its own is done. The player judges what no check can: a wrong leg, a wrong side.

const STAGES := ["The Words", "The Painting", "The Figure"]
## The engine owns what these mean (Combat.TIER_STATS); the player only picks one.
const TOUGH := [
	{"title": "Minor", "tier": "minor", "body": "Comes in packs. One good blow or two.", "glyph": "•"},
	{"title": "Standard", "tier": "standard", "body": "A fair fight for one hero.", "glyph": "••"},
	{"title": "Dire", "tier": "dire", "body": "Hits hard and will not fall. Bring friends.", "glyph": "•••"}]

var world: Dictionary
var wid := ""
var beast: Dictionary
var _painting_now := false
var _view: FigureView
var _said: Label
var _at := 0


func _init(w: Dictionary, e: Dictionary) -> void:
	world = w
	wid = str(w.get("id", ""))
	beast = e.duplicate(true) if not e.is_empty() else {"name": "", "desc": "", "tier": "standard", "weakness": "",
		"tactics": "", "habitat": "", "art": "", "generated": true, "made": true}


func _ready() -> void:
	super()
	Sculptor.changed.connect(_tell)
	_status.hide()               # the line under the button says it; twice is a stutter


func _stages() -> Array:
	return STAGES


func _env() -> Array:
	return ["env-wartable", "embers", [Vector2(0.08, 0.34), Vector2(0.92, 0.34)]]


func _leave_label() -> String:
	return "back to %s" % str(world.get("name", "the world"))


func _slug() -> String:
	return str(beast.get("slug", ""))


func _key() -> String:
	return Sculptor.picture_key(wid, _slug())


func _has_figure() -> bool:
	return _slug() != "" and FileAccess.file_exists(Sculptor.figure_path(wid, _slug()))


func _initial_stage() -> int:
	return 2 if _has_figure() else (1 if _slug() != "" and Art.has_art(_key()) else 0)


func _build_stage(i: int) -> void:
	_view = null
	if i > 0 and _slug() == "":       # the rail can be clicked ahead of itself
		i = 0
		_rail.set_stage(0)
	_at = i
	[_stage_words, _stage_painting, _stage_figure][i].call()


# ── 1: what it is ────────────────────────────────────────────────────────────
func _stage_words() -> void:
	_title_label("What Hunts Here?" if _slug() == "" else str(beast["name"]))
	var before := str(beast["name"]) + str(beast["desc"])
	var nm := LineEdit.new()
	nm.placeholder_text = "Its name, as people whisper it"
	nm.max_length = 40
	nm.text = str(beast["name"])
	nm.text_changed.connect(func(t):
		beast["name"] = t.strip_edges()
		_nav_hint.text = "")
	var desc := TextEdit.new()
	desc.placeholder_text = "What it looks like, and how it fights. A bloated toad the size of a cart, with a crown of candles growing from its back. It spits burning wax."
	desc.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	desc.text = str(beast["desc"])
	desc.text_changed.connect(func():
		beast["desc"] = desc.text.strip_edges().replace("\n", " ").left(400)
		_nav_hint.text = "")
	var weak := LineEdit.new()
	weak.placeholder_text = "Its weakness, if you know one: afraid of bells"
	weak.max_length = 160
	weak.text = str(beast.get("weakness", ""))
	weak.text_changed.connect(func(t): beast["weakness"] = t.strip_edges())
	for f in [[nm, 0], [desc, 110], [weak, 0]]:
		f[0].custom_minimum_size = Vector2(620, f[1])
		f[0].size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_stage_box.add_child(f[0])
	var now: Array = TOUGH.filter(func(t): return t["tier"] == str(beast.get("tier", "standard")))
	_card_grid(TOUGH, 3, str(now[0]["title"]) if not now.is_empty() else "", func(t): beast["tier"] = t["tier"])
	var painted := _slug() != "" and Art.has_art(_key())
	_nav(-1, "Paint it ›" if not painted else "To its painting ›", func():
		if str(beast["name"]) == "" or str(beast["desc"]).length() < 12:
			_refuse("It needs a name, and a few words on what it looks like.")
			return
		beast = Compiler.save_creature(wid, beast)
		var changed := before != str(beast["name"]) + str(beast["desc"])
		_enter_stage(1)
		if changed or not painted:
			_paint())
	_unmake_button()


# ── 2: its picture ───────────────────────────────────────────────────────────
func _stage_painting() -> void:
	_title_label(str(beast["name"]))
	_picture()
	_say_line()
	if not _painting_now:
		_buttons([["Paint again", _paint]])
	_nav(0, "To its figure ›" if _has_figure() else "Sculpt it ›", func():
		if _painting_now or not Art.has_art(_key()):
			_refuse("Wait for the painting. The figure is made from it.")
			return
		if not _has_figure():
			Sculptor.make(wid, beast)
		_enter_stage(2))


func _picture() -> void:
	var pic := TextureRect.new()
	pic.custom_minimum_size = Vector2(440, 440)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	pic.texture = Art.texture_for(_key()) if not _painting_now else null
	_stage_box.add_child(pic)


func _paint() -> void:
	if _painting_now:
		return
	_painting_now = true
	_enter_stage(1)
	var wrong := await Sculptor.paint(wid, beast)
	_painting_now = false
	if not is_inside_tree():
		return
	if _at == 1:
		_enter_stage(1)
	if wrong != "":
		_refuse("The painter did not answer. Try again in a moment.")


# ── 3: its figure ────────────────────────────────────────────────────────────
func _stage_figure() -> void:
	_title_label(str(beast["name"]))
	if _has_figure():
		_view = FigureView.new()
		_stage_box.add_child(_view)
		_view.show_figure(Sculptor.figure_path(wid, _slug()))
	else:
		_picture()               # something to look at for two minutes
	_say_line()
	if _has_figure() and not Sculptor.making(wid, _slug()):
		_buttons([["Turn it a quarter", func():
				Sculptor.turn(wid, _slug())
				_view.show_figure(Sculptor.figure_path(wid, _slug()))],
			["Sculpt again", func():
				Sculptor.make(wid, beast)
				_enter_stage(2)]])
	_nav(1, "Keep it", func(): closed.emit())
	_unmake_button()


# ── What is happening ────────────────────────────────────────────────────────
func _say_line() -> void:
	_said = Label.new()
	_said.theme_type_variation = "HintLabel"
	_said.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_said.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_said.add_theme_color_override("font_color", Ui.c("gold_soft"))
	var plate := StyleBoxFlat.new()          # the war table behind it is as busy as a map
	plate.bg_color = Color(0.03, 0.03, 0.05, 0.85)
	plate.set_corner_radius_all(4)
	plate.set_content_margin_all(Ui.SPACE["s"])
	_said.add_theme_stylebox_override("normal", plate)
	_stage_box.add_child(_said)
	_tell()


func _tell() -> void:
	if not is_instance_valid(_said) or not _said.is_inside_tree():
		return
	var busy := Sculptor.making(wid, _slug())
	if _at == 1:
		_said.text = "" if not _painting_now else ("Painting it. A few seconds." if not Art.aside else "%s first, then your painting." % Sculptor.line)
	elif busy:
		_said.set_meta("waits", true)
		_said.text = ("Sculpting it, about two minutes." if Sculptor.line.ends_with(str(beast["name"])) else "Waiting its turn.") + " You can leave; it carries on at the menu."
	elif _said.has_meta("waits"):
		_enter_stage(2)              # it just finished: show it, and its buttons
	else:
		_said.text = "Drag to turn it. This is what you will meet on the board. The gold mark is its front." if _has_figure() \
			else "The sculptor could not make this one. It will fight in a borrowed body."
	_said.visible = _said.text != ""


func _buttons(what: Array) -> void:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", Ui.SPACE["m"])
	for b in what:
		var btn := Button.new()
		btn.text = b[0]
		btn.pressed.connect(b[1])
		row.add_child(btn)
	_stage_box.add_child(row)


## Only what the player made can be unmade; the world's own are not theirs to lose by a slip.
func _unmake_button() -> void:
	if _slug() == "" or not bool(beast.get("made", false)):
		return
	var btn := Button.new()
	btn.theme_type_variation = "GhostButton"
	btn.text = "Unmake this beast"
	btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn.pressed.connect(func():
		var ask := ConfirmationDialog.new()
		ask.title = "Unmake %s?" % str(beast["name"])
		ask.dialog_text = "Its words, its painting and its figure are gone for good."
		ask.ok_button_text = "Unmake it"
		ask.confirmed.connect(func():
			Sculptor.leave(wid, _slug())
			Compiler.drop_creature(wid, _slug())
			closed.emit())
		add_child(ask)
		ask.popup_centered()
		ask.get_cancel_button().grab_focus())        # Enter must not be what unmakes it
	_stage_box.add_child(btn)
