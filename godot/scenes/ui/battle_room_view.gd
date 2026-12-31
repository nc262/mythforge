extends Control
## The battle room with nobody fighting in it: walk round it, look at what you have won,
## and change how it looks. The room is the very one the fights are held in
## (`table_room.gd`), so what you see here is what you get. What there is to choose from,
## and what has been earned, is `BattleRoom`'s to say.

signal closed

const Board3D := preload("res://scenes/combat/board_3d.gd")
const FIELD := Vector2(30, 20)
const PANEL := 410.0
## name -> [what hangs there, how far off, how high you look from, how high you look at]: the
## room says where it is, for each kind of room is laid out its own way.
const VIEWS := {
	"The room": [],
	"The table": [],
	"Beaten foes": ["shelves", 76.0, 14.0, 8.0],
	"The fire": ["fire", 84.0, 22.0, 8.0],
	"The door": ["door", 100.0, 20.0, 6.0],
	"The arms": ["arms", 84.0, 18.0, 4.0],
}

var _table := Board3D.new()
var _shown := TextureRect.new()
var _rows := VBoxContainer.new()
var _at := Vector3.ZERO
var _far := 88.0
var _down := 0.4
var _turn := 0.0
var _going: Tween


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_table)
	_shown.texture = _table.get_texture()
	_shown.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_shown.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shown.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_shown)
	_panel()
	_doors()
	_table.furnish(FIELD)
	_stand_at(_view("The room"))
	resized.connect(_look)
	_look()
	Ui.polish(self)


func _look() -> void:
	# The panel covers the right of the page, so the middle of what is left is the middle.
	var px := maxf(1.0, _table.focal(size) / _far)
	# You turn your head for that, and do not step aside: there may be a wall there.
	var turn := _turn - atan(PANEL * 0.5 / _table.focal(size))
	var back := Vector3(0, 0, cos(_down) * _far)
	var aside := back.rotated(Vector3.UP, _turn) - back.rotated(Vector3.UP, turn)
	_table.look(size, Vector2(_at.x + aside.x, _at.z + aside.z), px, _down, turn, _at.y)
	_table.aim(1.0)


## [what is in the middle, how far off, how steeply, how far round]
func _view(name_: String) -> Array:
	var room := _table._room
	var v: Array = VIEWS[name_]
	var eye := Vector3(FIELD.x * 0.5, 40, FIELD.y * 0.5 + 62)
	var to := Vector3(FIELD.x * 0.5, 0, FIELD.y * 0.5)
	if name_ == "The room":
		eye = to + room.kind["eye"][0]
		to += room.kind["eye"][1]
	elif not v.is_empty():
		eye = room.spots[v[0]] * Vector3(0, v[2], v[1])
		to = room.spots[v[0]] * Vector3(0, v[3], 0)
	var way := eye - to
	return [to, way.length(), asin(way.y / way.length()), atan2(way.x, way.z)]


func _stand_at(v: Array) -> void:
	_at = v[0]
	_far = v[1]
	_down = v[2]
	_turn = v[3]


func _go(view: String) -> void:
	if _going != null:
		_going.kill()
	var from := [_at, _far, _down, _turn]
	var to := _view(view)
	to[3] = from[3] + angle_difference(from[3], to[3])
	_going = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_going.tween_method(func(t: float):
		_stand_at([from[0].lerp(to[0], t), lerpf(from[1], to[1], t), lerpf(from[2], to[2], t), lerpf(from[3], to[3], t)])
		_look(), 0.0, 1.0, 0.01 if Ui.reduce_motion else 0.7)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and e.button_mask != 0:
		if _going != null:
			_going.kill()
		_turn = wrapf(_turn - e.relative.x * 0.005, -PI, PI)
		_down = clampf(_down + e.relative.y * 0.003, deg_to_rad(2), deg_to_rad(75))
		_look()
	elif e is InputEventMouseButton and e.pressed and e.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		_far = clampf(_far * (0.9 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1), 20.0, 190.0)
		_look()


## Whatever is under this page hears no keys while it is open.
func _unhandled_input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel"):
		closed.emit()
	get_viewport().set_input_as_handled()


## Where to stand, along the bottom.
func _doors() -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Ui.SPACE["s"])
	row.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, Ui.SPACE["l"])
	row.grow_vertical = Control.GROW_DIRECTION_BEGIN
	for v in VIEWS:
		var b := Button.new()
		b.text = v
		b.pressed.connect(_go.bind(v))
		row.add_child(b)
	add_child(row)


func _panel() -> void:
	var plate := PanelContainer.new()
	plate.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	plate.offset_left = -PANEL
	var dark := StyleBoxFlat.new()
	dark.bg_color = Color(Ui.c("night"), 0.93)
	dark.set_content_margin_all(Ui.SPACE["l"])
	plate.add_theme_stylebox_override("panel", dark)
	add_child(plate)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", Ui.SPACE["m"])
	plate.add_child(box)
	box.add_child(MythHeader.new("Your battle room"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows.add_theme_constant_override("separation", Ui.SPACE["s"])
	scroll.add_child(_rows)
	var done := Button.new()
	done.text = "Leave the room"
	done.pressed.connect(func(): closed.emit())
	box.add_child(done)
	_fill()
	done.grab_focus.call_deferred()


func _fill() -> void:
	var d := BattleRoom.data()
	var wins := int(d["wins"])
	var felled := 0
	for k in d["kills"]:
		felled += int(d["kills"][k]["n"])
	_line("%d %s won, %d %s beaten" % [wins, "fight" if wins == 1 else "fights", felled, "creature" if felled == 1 else "creatures"] if wins + felled > 0
		else "Nothing on the shelves yet. Win a fight and what you beat will stand here.")
	for part in BattleRoom.LOOKS:
		var pick := _choice(str(BattleRoom.LOOKS[part][0]))
		var all: Array = BattleRoom.LOOKS[part][1]
		for i in all.size():
			var free := BattleRoom.open(all[i])
			pick.add_item(str(all[i][0]) if free else "%s (%d wins)" % [all[i][0], int(all[i][1])], i)
			pick.set_item_disabled(i, not free)
			if all[i] == BattleRoom.look(part):
				pick.select(i)
		pick.item_selected.connect(func(i: int):
			if BattleRoom.choose(part, i):
				_dress())
	_rows.add_child(MythHeader.new("Places of honour"))
	var keys := BattleRoom.beaten().filter(func(k): return BattleRoom.figure(k) != "")
	for place in BattleRoom.PLACES:
		var pick := _choice(str(BattleRoom.PLACES[place]))
		pick.add_item("Nobody" if not keys.is_empty() else "Nobody beaten yet")
		pick.disabled = keys.is_empty()
		for i in keys.size():
			var k: Dictionary = d["kills"][keys[i]]
			pick.add_item("%s (%d)" % [k["name"], int(k["n"])])
			if keys[i] == BattleRoom.honoured(place):
				pick.select(i + 1)
		pick.item_selected.connect(func(i: int):
			BattleRoom.honour(place, "" if i == 0 else keys[i - 1])
			_dress())
	_rows.add_child(MythHeader.new("Trophies"))
	for deed in BattleRoom.DEEDS:
		var won: bool = d["deeds"].has(deed)
		_line("%s  %s: %s" % ["★" if won else "☆", BattleRoom.DEEDS[deed][0], BattleRoom.DEEDS[deed][1]], "gold_soft" if won else "ink_dim")


func _dress() -> void:
	Sfx.play("chime")
	_table.furnish(FIELD)
	_look()


func _line(text: String, col := "ink") -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Ui.c(col))
	_rows.add_child(l)


func _choice(what: String) -> OptionButton:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = what
	l.custom_minimum_size.x = 132
	row.add_child(l)
	var pick := OptionButton.new()
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick.clip_text = true
	pick.tooltip_text = what
	row.add_child(pick)
	_rows.add_child(row)
	return pick
