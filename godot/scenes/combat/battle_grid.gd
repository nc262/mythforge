extends Control
## The tactical board: `board_3d.gd` models the place and everyone in it, and this
## lays the questions over the top — the path, the line of fire, health and names —
## and routes clicks. The table knows where a square is on the page. Movement and reach math live in Combat.
##
## Point at anything on your turn and the board says what would happen: the way
## there, who would strike you as you leave, what you would be standing behind,
## the odds and the damage. It is `Combat.forecast`, the same one the dice use.

signal cell_clicked(cell: Array)
signal token_clicked(id: String)

## The part of the page nothing floats over: the fight is kept inside it. No size = all of it.
var clear := Rect2():
	set(v):
		clear = v
		queue_redraw()

var map_key := ""  # Art cache key of the underlay ("" = scrimmed scene art)
const Board3D := preload("res://scenes/combat/board_3d.gd")
var _table: Board3D = null
var _shown := ""       # what the table last showed, so a hover does not re-render it
var _hover := [-1, -1]
var _disp := {}        # id -> where its figure is on the table (eases toward the square)
var _hp_seen := {}     # id -> last hp, for damage/heal feedback
var _shake := Vector2.ZERO
var _lunge_id := ""
var _lunge_off := Vector3.ZERO
var _drag_pc := false          # your token lifts and rides the cursor
var _drag_pt := Vector2.ZERO
var _press_cell: Array = [-1, -1]
var _pv := {}                  # what pointing here would do: {path, to, ok, title, rows}
var _reach := {}               # squares the hero can still walk to, "x,y" -> cost
var _reach_stale := true
var _burst := {}               # a spell going off: {cells, from, ink, t 0..1}
var _threat := {}              # foe id -> squares it can strike next turn
var _card: Control = null
# The camera. A field is bigger than the page, so the board shows part of it.
const ACROSS := 32.0           # squares across the middle of the view, once a fight has opened
const LOW := deg_to_rad(16.0)  # from the edge of the table, and straight down
const HIGH := deg_to_rad(80.0)
const CLOSEST := 12.0          # ...and at the nearest zoom
var _px := 0.0                 # pixels a square is wide in the middle; 0 = not chosen yet
var _lean := 0.0               # ...and what it is gliding to, from the whole table; 0 = there
var _eye := Vector2.ZERO       # the square in the middle of the view
var _goal := Vector2.ZERO      # where the camera is gliding to
var _field_sig := ""           # which field the camera was last set up for
var _panning := false
var _turning := false
var _turn := 0.0:              # how far round the table you have walked, and...
	set(v):
		_turn = v
		queue_redraw()
var _walk: Tween
var _tip := 0.0                # ...how much more, or less, you lean over it than it would by itself
var _far_out := false          # looking at the whole table, whatever size it is from here
var _zoomed := false           # the player chose the zoom; keep it when the page changes
var _followed := ""            # whose turn the camera last went to
var _zone_sig := 0
var _reach_sig := 0
var armed := "":               # a spell waiting for its target
	set(v):
		armed = v
		_look()


var way_out: Array = []      # the square you would leave the field by, [] for none


var _caption: PanelContainer

## The narrator's last breath, along the foot of the board, where you are looking.
func caption(text: String) -> void:
	if _caption != null and is_instance_valid(_caption):
		_caption.queue_free()
	_caption = PanelContainer.new()
	_caption.mouse_filter = MOUSE_FILTER_IGNORE
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(0.03, 0.02, 0.05, 0.78)
	plate.set_corner_radius_all(6)
	plate.content_margin_left = 22
	plate.content_margin_right = 22
	plate.content_margin_top = 10
	plate.content_margin_bottom = 10
	_caption.add_theme_stylebox_override("panel", plate)
	var l := Label.new()
	l.text = text
	l.mouse_filter = MOUSE_FILTER_IGNORE
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 18)
	l.add_theme_color_override("font_color", Ui.c("ink"))
	_caption.add_child(l)
	add_child(_caption)
	var room := _room()
	_caption.offset_left = room.position.x + room.size.x * 0.08
	_caption.offset_right = room.position.x + room.size.x * 0.92
	_caption.offset_bottom = room.end.y - 12
	_caption.offset_top = room.end.y - 12
	_caption.grow_vertical = GROW_DIRECTION_BEGIN
	var t := _caption.create_tween()
	if not Ui.reduce_motion:
		l.visible_ratio = 0.0
		t.tween_property(l, "visible_ratio", 1.0, minf(1.2, text.length() / 110.0))
	t.tween_interval(4.0 + text.length() / 18.0)      # time to read it
	t.tween_property(_caption, "modulate:a", 0.0, 0.8)
	t.tween_callback(_caption.queue_free)


func _ready() -> void:
	# PY-14 — self-drawn: a theme change does not repaint us, so ask.
	Ui.repaint_on_skin(self)
	# The cover-fit underlay overshoots the rect on purpose — clip it, or the
	# painting floods the whole chat column (RCA'd: "only map, no text").
	clip_contents = true
	_table = Board3D.new()
	add_child(_table)
	mouse_filter = Control.MOUSE_FILTER_STOP
	Combat.changed.connect(_on_combat_changed)
	Art.art_ready.connect(func(_k): queue_redraw())
	# The movement overlay keys off the hover cell, so the cursor leaving the
	# board has to put it away — otherwise "only while choosing" becomes "always,
	# after the first time you touched it".
	mouse_exited.connect(func():
		_hover = [-1, -1]
		_look())


## Tokens slide, blows land: diff the state, spawn the feedback, ease frames.
func _on_combat_changed() -> void:
	var c := Combat.data()
	_reach_stale = true
	_threat = {}
	_look.call_deferred()
	if not bool(c.get("active", false)):
		_disp.clear()
		_hp_seen.clear()
		set_process(false)
		queue_redraw()
		return
	set_process(not Ui.reduce_motion)
	var cur_id := str(Combat.current(c).get("id", ""))
	for m in c.get("combatants", []):
		var id := str(m.get("id", ""))
		var hp := int(m.get("hp", 0))
		if m.has("gone"):      # it left; nobody struck it
			_hp_seen.erase(id)
			continue
		if _hp_seen.has(id) and hp != int(_hp_seen[id]) and not Ui.reduce_motion:
			var at := _shown_at(id)
			var delta := hp - int(_hp_seen[id])
			Ui.rise_text(self, ("%+d" if delta > 0 else "%d") % delta,
				Ui.c("gold") if delta > 0 else Ui.c("danger"), at + Vector2(-12, -34))
			if delta < 0:
				_impact(at)
				_lunge(cur_id, id)
				if id == "pc":
					_shudder()
		_hp_seen[id] = hp
	_follow(c, cur_id)
	queue_redraw()


## The middle of a square, or of a body on it: on the table, and on the page.
func _spot(cell: Array, span := 1) -> Vector3:
	return Vector3(int(cell[0]) + span * 0.5, _top(cell, span), int(cell[1]) + span * 0.5)


func _cell_center(cell: Array, span := 1) -> Vector2:
	_framed()
	return _table.on_page(_spot(cell, span))


func _top(cell: Array, span := 1) -> float:
	var best := 0.0
	for c in Combat.footprint(cell, span):
		best = maxf(best, _table.top(c))
	return best


## The outline of a square, or of a body's squares, on the page. `off` is how far inside it.
func _quad(cell: Array, span := 1, off := 0.0) -> PackedVector2Array:
	_framed()
	var at := _spot(cell, span)
	var r := span * 0.5 - off
	var out := PackedVector2Array()
	for c in [[-r, -r], [r, -r], [r, r], [-r, r], [-r, -r]]:
		out.append(_table.on_page(at + Vector3(c[0], 0, c[1])))
	return out


## ...and the rectangle that holds it.
func _rect(cell: Array, span := 1) -> Rect2:
	var q := _quad(cell, span)
	return Rect2(q[0], Vector2.ZERO).expand(q[1]).expand(q[2]).expand(q[3])


func _token_r(m: Dictionary) -> float:
	var bod := Combat.body(m)
	return _table.wide(_disp.get(str(m["id"]), _stand(str(m["id"])))) * (0.36 if str(bod["size"]) == "small" else 0.46 * int(bod["span"]))


## The middle of everything a combatant stands on.
func _stand(id: String) -> Vector3:
	return _spot(Combat.cell_of(id), int(Combat.body(Combat.combatant(id)).get("span", 1)))


func _seat(id: String) -> Vector2:
	_framed()
	return _table.on_page(_stand(id))


## Where its figure is right now, on its way there.
func _shown_at(id: String) -> Vector2:
	_framed()
	return _table.on_page(_disp.get(id, _stand(id)) + (_lunge_off if id == _lunge_id else Vector3.ZERO))


# ── The camera ──────────────────────────────────────────────────────────────

## Go to whoever's turn it is; then only when they walk out of the middle of the view.
func _follow(c: Dictionary, who: String) -> void:
	if not Combat.positions().has(who) or not _framed():
		return
	var turn := "%s|%s" % [Combat._turn_key(c), _field_sig]
	var span := float(Combat.body(Combat.combatant(who))["span"])
	var at := Vector2(int(Combat.cell_of(who)[0]), int(Combat.cell_of(who)[1])) + Vector2.ONE * span * 0.5
	var cs := _cell_size()
	var off: Vector2 = (_table.on_page(Vector3(at.x, 0, at.y)) - _table.on_page(Vector3(_goal.x, 0, _goal.y))).abs()
	if turn != _followed or off.x > _room().size.x * 0.3 or off.y > _room().size.y * 0.28:
		_look_to(at, _followed == "")
	_followed = turn


func _room() -> Rect2:
	return clear if clear.size.x > 8.0 else Rect2(Vector2.ZERO, size)


func _look_to(at: Vector2, at_once := false) -> void:
	_goal = at
	if at_once or Ui.reduce_motion or not is_processing():
		_eye = at
	queue_redraw()


## Set the camera up for this field and this page. False while there is no page yet.
## A fight opens on the whole table, and leans in.
func _framed() -> bool:
	if size.x < 8.0 or size.y < 8.0:
		return false
	var n := Combat.field_size()
	var room := _room()
	var sig := "%s|%s|%s|%d" % [n, size, room, Combat._field("cells").size()]
	if sig != _field_sig:
		if _field_sig.get_slice("|", 0) != str(n):
			_zoomed = false
			_followed = ""
			_px = 0.0
		var opening := _px == 0.0 and not Ui.reduce_motion
		opening = opening or _lean > 0.0      # the page is still settling
		_field_sig = sig
		_zoom_to(_px if _zoomed else room.size.x / ACROSS)
		if opening and _whole() < _px:
			_lean = _px
			_px = _whole()
	if _far_out and _lean == 0.0:
		_px = _whole()
	# From further off it sees less of the hero and more of the table, and from lower down.
	var n2 := Vector2(n)
	var near := clampf(inverse_lerp(_whole(), room.size.x / CLOSEST, _px), 0.0, 1.0)
	var eye := _eye.clamp(Vector2.ZERO, n2).lerp(n2 * 0.5 + Vector2(0, -0.14 * n2.y).rotated(-_turn), 1.0 - smoothstep(0.0, 0.25, near))
	var down := clampf(lerpf(Board3D.FAR, Board3D.NEAR, sqrt(near)) + _tip, LOW, HIGH)
	_table.look(size, eye, _px, down, _turn)
	var aside: Vector3 = _table.under(size * 0.5) - _table.under(room.get_center())
	_table.look(size, eye + Vector2(aside.x, aside.z), _px, down, _turn)
	return true


## The zoom at which the whole field is on the page, and the room behind it.
func _whole() -> float:
	var n := Vector2(Combat.field_size())
	var c := absf(cos(_turn))
	var s := absf(sin(_turn))
	return minf(_room().size.x / ((n.x * c + n.y * s) * 1.25), _room().size.y / ((n.y * c + n.x * s) * 0.66))


func _zoom_to(px: float) -> void:
	_lean = 0.0
	_px = clampf(px, _whole(), maxf(_whole(), _room().size.x / CLOSEST))
	_far_out = _px <= _whole() + 0.01
	queue_redraw()


## The wheel: closer or further, holding still the square under the cursor.
func _wheel(by: float, at: Vector2) -> void:
	_framed()
	var was := _table.under(at)
	_zoomed = true
	_zoom_to(_px * by)
	_framed()
	_shift(was - _table.under(at))
	_look()


## Walk round the table, and lean over it or crouch down to it.
func turn(by: float, tip := 0.0) -> void:
	if _walk != null:
		_walk.kill()
	_turn = wrapf(_turn + by, -PI, PI)
	var down := _table._down + tip
	_tip += clampf(down, LOW, HIGH) - _table._down
	queue_redraw()


## A few steps round the table, the short way: `to` is where you end up.
func walk_to(to: float) -> void:
	if _walk != null:
		_walk.kill()
	_walk = create_tween().set_trans(Tween.TRANS_SINE)
	_walk.tween_property(self, "_turn", _turn + angle_difference(_turn, to), 0.01 if Ui.reduce_motion else 0.35)


## On to the next corner or side of it, that way round.
func step(way: int) -> void:
	walk_to((roundf(_turn / (PI / 4)) + way) * PI / 4)


## Back to your own chair.
func sit() -> void:
	_tip = 0.0
	walk_to(0.0)


## Move the view across the table, no further than the field goes.
func _shift(by: Vector3) -> void:
	_eye = (_eye + Vector2(by.x, by.z)).clamp(Vector2.ZERO, Vector2(Combat.field_size()))
	_goal = _eye
	queue_redraw()


func _process(delta: float) -> void:
	var moving := false
	var stick := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
	if stick.length() > 0.25 and is_visible_in_tree():
		turn(-stick.x * delta * 2.0, stick.y * delta)
	if _eye.distance_to(_goal) > 0.02:
		_eye = _eye.lerp(_goal, 1.0 - exp(-6.0 * delta))
		moving = true
	if _lean > 0.0:
		_px = lerpf(_px, _lean, 1.0 - exp(-2.2 * delta))
		if _lean - _px < 0.3:
			_px = _lean
			_lean = 0.0
		moving = true
	var pos := Combat.positions()
	for id in pos:
		var target := _stand(id)
		var at: Vector3 = _disp.get(id, target)
		var trail: Array = Combat.trails.get(id, [])
		if not trail.is_empty():
			# Step by step along the way it took, quicker the further it has to go.
			if Combat.distance(trail.back(), pos[id]) > 0 or Ui.reduce_motion:      # it has been moved since
				Combat.trails.erase(id)
			else:
				var go := delta * maxf(9.0, trail.size() / 0.6)
				while go > 0.0 and not trail.is_empty():
					var next := _spot(trail[0], int(Combat.body(Combat.combatant(id))["span"]))
					var off := at.distance_to(next)
					at = at.move_toward(next, go)
					go -= off
					if go >= 0.0:
						trail.pop_front()
				if trail.is_empty():
					Combat.trails.erase(id)
			_disp[id] = at
			moving = true
		elif at.distance_to(target) > 0.015:
			_disp[id] = at.lerp(target, 1.0 - exp(-10.0 * delta))
			moving = true
		else:
			_disp[id] = target
	if moving or _shake != Vector2.ZERO or _lunge_off != Vector3.ZERO:
		queue_redraw()


## A radial bloom where the blow landed.
func _impact(at: Vector2) -> void:
	var flash := TextureRect.new()
	flash.texture = Ui.glow_tex()
	flash.modulate = Color(Ui.c("danger"), 0.85)
	flash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var s := 26.0
	flash.position = at - Vector2(s, s) / 2.0
	flash.size = Vector2(s, s)
	flash.pivot_offset = Vector2(s, s) / 2.0
	add_child(flash)
	var tw := flash.create_tween().set_parallel(true)
	tw.tween_property(flash, "scale", Vector2.ONE * 3.2, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(flash, "modulate:a", 0.0, 0.32)
	tw.chain().tween_callback(flash.queue_free)


## The attacker leans into the blow and settles back.
func _lunge(attacker_id: String, victim_id: String) -> void:
	if attacker_id == "" or attacker_id == victim_id:
		return
	var a: Vector3 = _disp.get(attacker_id, _stand(attacker_id))
	var v: Vector3 = _disp.get(victim_id, _stand(victim_id))
	var dir := (v - a).normalized() * minf(a.distance_to(v) * 0.35, 0.6)
	_lunge_id = attacker_id
	var tw := create_tween()
	tw.tween_method(func(t): _lunge_off = dir * t; queue_redraw(), 0.0, 1.0, 0.09).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(t): _lunge_off = dir * t; queue_redraw(), 1.0, 0.0, 0.16).set_ease(Tween.EASE_IN_OUT)
	tw.tween_callback(func(): _lunge_id = "")


## The board itself shudders when the hero takes the hit.
func _shudder() -> void:
	var tw := create_tween()
	for i in 4:
		var off := Vector2(randf_range(-5, 5), randf_range(-4, 4)) * (1.0 - i / 4.0)
		tw.tween_method(func(t): _shake = off * t; queue_redraw(), 1.0, 0.0, 0.05)
	tw.tween_callback(func(): _shake = Vector2.ZERO)


## A square in the middle of the page: how wide, and how tall it looks from up here.
func _cell_size() -> Vector2:
	_framed()
	var s := _px if _px > 0.0 else 24.0
	return Vector2(s, s * sin(_table._down))


## The square at a point of the page; [-1, -1] is the table, or the room.
func _cell_at(p: Vector2) -> Array:
	_framed()
	# A miniature stands up over the square behind it. Its lower part answers for
	# it; the rest of that square is still yours to walk to. An area spell is aimed at
	# the ground, or the squares behind an ogre could never be chosen.
	if not _drag_pc and Combat.shape_of(armed) == "":
		for m in Combat.data().get("combatants", []):
			if int(m.get("hp", 0)) <= 0:
				continue
			var at := _seat(str(m.get("id", "")))
			var k: float = _table.wide(_stand(str(m["id"]))) * float(Combat.body(m)["span"])
			if absf(p.x - at.x) < k * 0.42 and p.y <= at.y and p.y > at.y - k * 0.66:
				return Combat.cell_of(str(m["id"])).duplicate()
	var n := Combat.field_size()
	var foot := _table.under(p)
	# Down the line of sight to the first ground it meets: high ground hides what is behind
	# it, and the face of a ledge belongs to whatever stands on it.
	if not Combat._field("high").is_empty():
		var high := _table.under(p, 4 * Board3D.RISE)
		for i in 120:
			var q := high.lerp(foot, i / 120.0)
			if q.x >= 0.0 and q.z >= 0.0 and q.x < n.x and q.z < n.y and q.y <= _table.top([int(q.x), int(q.z)]) + 0.01:
				return [int(q.x), int(q.z)]
	if foot.x < -0.5 or foot.z < -0.5 or foot.x > n.x + 0.5 or foot.z > n.y + 0.5:
		return [-1, -1]
	return [clampi(int(foot.x), 0, n.x - 1), clampi(int(foot.z), 0, n.y - 1)]


## Pad cursor (controller): the d-pad steers the hover cell; accept clicks it —
## the same signals a mouse click emits, so the engine can't tell them apart.
func pad_move(dx: int, dy: int) -> void:
	var n := Combat.field_size()
	if _hover[0] < 0:      # start from yourself, not from the middle of nowhere
		_hover = Combat.cell_of("pc").duplicate()
	else:
		var way := Vector2(dx, dy).rotated(-roundf(_turn / (PI / 2)) * PI / 2)      # up is away from you, wherever you stand
		dx = roundi(way.x)
		dy = roundi(way.y)
		_hover = [clampi(int(_hover[0]) + dx, 0, n.x - 1), clampi(int(_hover[1]) + dy, 0, n.y - 1)]
	var at := Vector2(int(_hover[0]) + 0.5, int(_hover[1]) + 0.5)
	_framed()
	var off: Vector2 = (_table.on_page(Vector3(at.x, 0, at.y)) - _table.on_page(Vector3(_goal.x, 0, _goal.y))).abs()
	if off.x > _room().size.x * 0.34 or off.y > _room().size.y * 0.3:
		_look_to(_goal.lerp(at, 0.5))
	_look()


## A pad has no cursor until it moves one: start it on the nearest foe.
func pad_aim() -> void:
	var foes := Combat.hostiles("pc")
	if Combat.is_aid(armed):   # on whoever needs it most
		foes = Combat.data()["combatants"].filter(func(m): return m.get("side") == "ally")
		foes.sort_custom(func(a, b): return Combat._missing(str(a["id"])) > Combat._missing(str(b["id"])))
		_hover = Combat.cell_of(str(foes[0]["id"])).duplicate()
		_look()
		return
	if int(_hover[0]) >= 0 or foes.is_empty():
		return
	var me := Combat.cells_of("pc")
	foes.sort_custom(func(a, b): return Combat.gap(me, Combat.cells_of(str(a["id"]))) < Combat.gap(me, Combat.cells_of(str(b["id"]))))
	_hover = Combat.cell_of(str(foes[0]["id"])).duplicate()
	_look()


func pad_activate() -> void:
	if _hover[0] >= 0:
		_pick([int(_hover[0]), int(_hover[1])])


## An area spell is aimed at a square, whoever stands on it. Everything else is
## aimed at whoever stands there, or is a place to walk.
func _pick(cell: Array) -> void:
	var who := "" if Combat.shape_of(armed) != "" else _who_at(cell)
	if who != "":
		token_clicked.emit(who)
	else:
		cell_clicked.emit(cell)


## Whoever stands on this square. A large body answers for all of its squares; the
## fallen answer for none, so you can walk over them.
func _who_at(cell: Array) -> String:
	var who := str(Combat._taken().get(Vector2i(int(cell[0]), int(cell[1])), ""))
	if who == "" and Combat.does(armed) == "heal":   # ...unless you can put them back on their feet
		for m in Combat.data().get("combatants", []):
			if m.get("side") == "ally" and Combat.cell_of(str(m["id"])) == [int(cell[0]), int(cell[1])]:
				return str(m["id"])
	return who


## Work out the preview for the square under the cursor.
func _look() -> void:
	_pv = _preview()
	if _card != null:
		_card.queue_free()
		_card = null
	if not _pv.is_empty():
		_card = MythTooltip.build(str(_pv["title"]), _pv["rows"])
		_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_card)
		_card.reset_size()
		_card.position = _card_spot(_card.size)
	queue_redraw()


## Where the card goes: beside what you point at, wherever it hides the least of
## anyone else, and never over the thing itself.
func _card_spot(card: Vector2) -> Vector2:
	var cs := _cell_size()
	var on := str(_pv.get("to", _who_at(_hover)))
	var span := int(Combat.body(Combat.combatant(on))["span"]) if on != "" else 1
	var sq: Array = Combat.cell_of(on) if on != "" else _hover
	var me := _rect(sq, span).grow(cs.x * 0.5)
	var others: Array[Rect2] = []
	for m in Combat.data().get("combatants", []):
		if str(m["id"]) != on and int(m.get("hp", 0)) > 0:
			var r := _token_r(m)
			others.append(Rect2(_seat(str(m["id"])), Vector2.ZERO).grow_individual(r, r * 1.5, r, r + 20.0))
	var best := Vector2.ZERO
	var least := INF
	var right := me.end.x
	var left := me.position.x - card.x
	var mid := me.get_center() - card * 0.5
	for at: Vector2 in [Vector2(right, mid.y), Vector2(left, mid.y), Vector2(right, me.position.y - card.y), Vector2(right, me.end.y),
			Vector2(left, me.position.y - card.y), Vector2(left, me.end.y), Vector2(mid.x, me.position.y - card.y), Vector2(mid.x, me.end.y)]:
		var spot := at.clamp(_room().position, (_room().end - card).max(_room().position))
		var box := Rect2(spot, card)
		var hides := box.intersection(me).get_area() * 4.0
		for o in others:
			hides += box.intersection(o).get_area()
		if hides < least:
			least = hides
			best = spot
	return best


func _preview() -> Dictionary:
	var c := Combat.data()
	if _hover[0] < 0 or not bool(c.get("active", false)) or int(Combat.combatant("pc").get("hp", 0)) <= 0:
		return {}
	var mine: bool = str(Combat.current(c).get("id", "")) == "pc"
	if mine and Combat.shape_of(armed) != "":
		return _preview_blast()
	var who := _who_at(_hover)
	if mine and ((who != "" and Combat.helps(armed, who)) or Combat.is_for_all(armed)):
		return _preview_aid(who)
	if who == "pc":
		return {}
	if who != "":
		return _preview_body(who, mine)
	if not mine:
		return {}
	var route := Combat.pc_route(_hover)
	if route.is_empty():
		var what := str(_table.things.get("%d,%d" % [int(_hover[0]), int(_hover[1])], ""))
		if what == "" or not Combat._impassable(_hover):
			return {}
		var see := bool(Combat.ROLES.get(str(Combat._field("cells").get("%d,%d" % [int(_hover[0]), int(_hover[1])], "")), {}).get("los", true))
		return {"title": what, "rows": [["You cannot stand here", "ink_dim"], ["You can see over it" if see else "Nobody can see or shoot past it", "ink_dim"]]}
	var left := int(Combat.move_budget(c)["left"]) - int(route["cost"])
	var rows: Array = []
	var into := Combat.walks_into("pc", route["path"])
	if into > 0:
		rows.append(["Through your own %s: a save, or burn" % _zone_at(route["path"][into]), "danger"])
	if _zone_at(_hover) != "" and Combat.hot("pc").has(Vector2i(int(_hover[0]), int(_hover[1]))):
		rows.append(["End your turn there and it burns you", "danger"])
	var up := Combat.level([_hover]) - Combat.level([Combat.cell_of("pc")])
	if up != 0:
		rows.append(["%d ft %s than you are" % [absi(up) * Combat.FEET_PER_CELL, "higher" if up > 0 else "lower"], "gold" if up > 0 else "ink_dim"])
	for h in Combat.provokers("pc", route["path"]):
		rows.append(["The %s strikes as you leave" % str(Combat.combatant(h).get("name", "foe")), "danger"])
	# What you would be standing behind, from each of them.
	for h in Combat.hostiles("pc").slice(0, 4):
		var cover := Combat.cover_from(Combat.cells_of(str(h["id"])), [_hover])
		rows.append(["%s from the %s" % [Combat.COVER_WORD[cover], str(h.get("name", "foe"))] if cover != "none" \
			else "In the open to the %s" % str(h.get("name", "foe")), "ink_dim" if cover == "none" else "gold"])
	return {"path": route["path"], "ok": true, "title": "Move %d ft · %d left" % [int(route["cost"]) * Combat.FEET_PER_CELL, left * Combat.FEET_PER_CELL], "rows": rows}


## The spell that stays on this square, by name.
func _zone_at(cell: Array) -> String:
	for z in Combat.zones():
		if Combat.zone_cells(z).has("%d,%d" % [int(cell[0]), int(cell[1])]):
			return str(z["spell"])
	return ""


## What casting it now would cost you besides the slot.
func _cost_rows(nm: String) -> Array:
	var rows: Array = []
	var lv := int(Rules.spell_named(nm).get("level", 0))
	if Combat.stays(nm) != "" and not Combat.called(nm):
		rows.append([{"cloud": "It stays: whoever steps in or ends a turn there burns again", "around": "It goes where you go, and spares your friends",
			"calls": "It strikes again every turn, for a bonus action and nothing more" if Combat._bonus(nm) else "Another bolt every turn, for an action and nothing more"}[Combat.stays(nm)], "gold"])
	if Rules.spell_named(nm).has("rays"):
		var n := Combat.rays_left(nm) if Combat.rays_left(nm) > 0 else Combat.rays(nm)
		rows.append(["%d %s, one for each click" % [n, "rays"] if n > 1 else "The last ray", "gold"])
	if Combat.called(nm) or Combat.rays_left(nm) > 0:
		rows.append(["Already paid for", "ink_soft"])
	elif Rules.STAMINA_COST.has(nm):
		rows.append(["Costs %d of your %d %s" % [Rules.STAMINA_COST[nm], int(GameState.sheet()["stamina"]), GameState.stamina_word()], "ink_soft"])
	elif Combat.does(nm) == "bardic":
		rows.append(["%d left until you rest" % GameState.feature_uses_left(nm), "ink_soft"])
	elif lv > 0 or Combat.bend() != "":
		rows.append(["Costs %d of your %d %s" % [Rules.mana_cost(lv + Combat.power()) + Combat.bend_price(nm, Combat.power()), int(GameState.sheet()["mana"]), GameState.mana_word()], "ink_soft"])
	if Combat.bend() == "twin":
		rows.append(["Then once more, on another target", "gold"])
	if Combat.spent(nm):
		rows.append(["Your %s is spent this turn" % ("bonus action" if Combat._bonus(nm) else "action"), "ink_soft"])
	elif Combat._bonus(nm):
		rows.append(["Bonus action", "ink_soft"])
	if Combat.would_end(nm) != "":
		rows.append(["Your %s ends" % Combat.holding(), "danger"])
	return rows


## A spell for your own side: who gets it, and what.
func _preview_aid(who: String) -> Dictionary:
	var ids := Combat.aided(armed, who)
	var rows: Array = []
	if ids.is_empty():
		return {"title": armed, "ok": false, "rows": [["Nobody near you needs it" if Combat.is_for_all(armed) else Combat.aid_why(armed, who), "danger"]]}
	var d := Combat.heal_dice(armed)
	rows.append(["Gives back %d–%d HP" % [int(d[0]) + int(d[2]), int(d[0]) * int(d[1]) + int(d[2])] if Combat.does(armed) == "heal" else Combat.aid_says(armed).left(1).to_upper() + Combat.aid_says(armed).substr(1), "gold"])
	for id in ids:
		var m := Combat.combatant(str(id))
		rows.append(["%s   %d/%d" % ["You" if id == "pc" else str(m["name"]), int(m["hp"]), int(m["hpMax"])], "ink"])
	return {"title": armed, "ok": true, "rows": rows + _cost_rows(armed)}


## The spell in your hand, as it would land on the square you point at.
func _preview_blast() -> Dictionary:
	var b := Combat.blast(armed, _hover)
	var out := {"title": armed, "ok": b["ok"], "blast": b["cells"], "hit": b["hit"], "rows": []}
	var does := Combat.does(armed)
	if not b["ok"]:
		out["rows"].append([str(b["why"]), "danger"])
	elif does == "step":
		out["rows"].append(["%d ft, and nobody gets a parting blow" % (Combat.distance(Combat.cell_of("pc"), _hover) * Combat.FEET_PER_CELL), "gold"])
	elif does == "unconscious":
		out["rows"].append(["%dd8 hit points of them fall asleep, weakest first" % int(Combat.attack_of(Combat.combatant("pc"), armed)["n"]), "ink"])
	elif does != "":
		out["rows"].append(["%s save or be %s" % [Combat.attack_of(Combat.combatant("pc"), armed)["save"], Combat._shown_word(does)], "ink"])
	else:
		var any := Combat.forecast("pc", "pc", armed, b["origin"])
		out["rows"].append(["%d–%d %s damage · %s save for half" % [int(any["lo"]), int(any["hi"]), any["atk"]["type"], any["atk"]["save"]], "ink"])
		# What it would do to the walls: the best chance there is of each kind of them.
		var walls := {}
		for w in Combat.in_the_way(armed, b):
			walls[w["stuff"]] = mini(int(w["need"]), int(walls.get(w["stuff"], 999)))
		var a := Combat.attack_of(Combat.combatant("pc"), armed)
		for stuff in walls:
			var odds := roundi(Combat.dice_odds(int(a["n"]), int(a["sides"]), int(a["plus"]), int(walls[stuff])) * 100.0)
			out["rows"].append(["%s: %s" % [str(Combat.STUFF_WORD[stuff]).capitalize(), "too strong for this" if odds == 0 else "%d%% to break" % odds], "gold" if odds > 0 else "ink_dim"])
	if b["ok"]:
		out["rows"].append_array(_cost_rows(armed))
	if does == "step":
		return out
	var sleepy: Dictionary = Combat.sleep_odds(b["hit"]) if does == "unconscious" else {}
	var fate := "to fall asleep" if does == "unconscious" else "to fail"
	# Your own side first: that is the line you must not miss.
	var ids: Array = b["hit"].duplicate()
	ids.sort_custom(func(p, q): return Combat.combatant(str(p)).get("side") == "ally" and Combat.combatant(str(q)).get("side") != "ally")
	for i in ids.size():
		if i == 6 and ids.size() > 7:
			out["rows"].append(["and %d more" % (ids.size() - 6), "ink_dim"])
			break
		var id := str(ids[i])
		var f := Combat.forecast("pc", id, armed, b["origin"])
		var odds := roundi(float(sleepy.get(id, f["chance"])) * 100.0)
		if id == "pc":
			out["rows"].append(["You are in it   %d%% to fail the save" % odds, "danger"])
		elif Combat.combatant(id).get("side") == "ally":
			out["rows"].append(["Your friend %s is in it   %d%% %s" % [str(Combat.combatant(id).get("name", "?")), odds, fate], "danger"])
		else:
			out["rows"].append(["%s   %d%% %s" % [str(Combat.combatant(id).get("name", "?")), odds, fate], "ink_soft"])
	if b["ok"]:
		out["title"] = "%s   catches %s" % [armed, ids.size() if not ids.is_empty() else "nobody yet"]
	return out


const BURST_INK := {"fire": Color(1.0, 0.55, 0.2), "cold": Color(0.6, 0.86, 1.0), "lightning": Color(0.78, 0.84, 1.0)}


## A cast going off: a wave of light through its squares, from where it burst.
func burst(cells: Dictionary, from: Array, type: String) -> void:
	if Ui.reduce_motion or cells.is_empty():
		return
	_burst = {"cells": cells, "from": Vector2(int(from[0]), int(from[1])), "ink": BURST_INK.get(type, Ui.c("gold")), "t": 0.0}
	var tw := create_tween()
	tw.tween_method(func(t): _burst["t"] = t; queue_redraw(), 0.0, 1.0, 0.6)
	tw.tween_callback(func(): _burst = {}; queue_redraw())


func _draw_burst(cs: Vector2) -> void:
	var at: Array[Vector2] = []
	var far := 1.0
	for k in _burst["cells"]:
		var p := Vector2(int(str(k).get_slice(",", 0)), int(str(k).get_slice(",", 1)))
		at.append(p)
		far = maxf(far, p.distance_to(_burst["from"]))
	for p in at:
		var late := float(_burst["t"]) * 1.6 - p.distance_to(_burst["from"]) / far * 0.7   # 0 when the wave gets here
		var glow := clampf(late * 8.0, 0.0, 1.0) * clampf(1.0 - late * 1.2, 0.0, 1.0)
		if glow > 0.0:
			draw_texture_rect(Ui.glow_tex(), _rect([p.x, p.y]).grow(cs.x * 0.7), false, Color(_burst["ink"], glow * 0.8))


func _preview_body(id: String, mine: bool) -> Dictionary:
	var m := Combat.combatant(id)
	var nm := str(m.get("name", "?"))
	var b := Combat.body(m)
	var state := Combat.shown(m)
	var traits := "%s · moves %d ft · %s" % [str(b["size"]).capitalize(), int(b["speed"]) * Combat.FEET_PER_CELL,
		("shoots %d ft" % (int(b["range"]) * Combat.FEET_PER_CELL)) if int(b["range"]) > 0 else ("reaches %d ft" % (int(b["reach"]) * Combat.FEET_PER_CELL))]
	if m.get("side") == "enemy" and Combat._incapable(m):
		traits += "\nIt is %s and cannot act" % state
	elif m.get("side") == "enemy":
		traits += "\nRed: where it can %s next turn" % ("walk" if int(b["range"]) > 0 else "strike")
		var mark := str(b["leaves"])
		if mark != "":
			traits += "\nIts blow can %s: %s save %d" % [{"prone": "knock you down", "slowed": "slow you", "frightened": "frighten you"}[mark],
				Combat.LEAVES[mark], 8 + int(Combat.attack_of(m)["mod"])]
		if Combat.casts(id) != "":
			traits += "\n" + Combat.cast_says(m)
	if m.get("side") != "enemy" or not mine:
		return {"title": nm, "rows": [[traits, "ink_dim"]]}
	if Combat.spent(armed):
		return {"title": nm, "rows": [["Your %s is spent this turn" % ("bonus action" if armed == "" and Combat.way() == "shove" else "action"), "ink_soft"], [traits, "ink_dim"]]}
	var f := Combat.forecast("pc", id, armed)
	var path: Array = []
	var rows: Array = []
	if not bool(f["ok"]) and armed == "":
		var st := Combat.best_stance("pc", id, int(Combat.move_budget(Combat.data())["left"]))
		if not st.is_empty():
			f = st["f"]
			path = st["path"]
			if Combat.walks_into("pc", path) > 0:
				rows.append(["Through your own fire: a save, or burn", "danger"])
			rows.append(["Move %d ft first" % (int(st["cost"]) * Combat.FEET_PER_CELL), "ink_soft"])
			for h in st["provokes"]:
				rows.append(["The %s strikes as you leave" % str(Combat.combatant(h).get("name", "foe")), "danger"])
	if not bool(f["ok"]):
		return {"title": nm, "ok": false, "to": id, "path": [], "rows": [[str(f["why"]), "danger"], [traits, "ink_dim"]]}
	var a: Dictionary = f["atk"]
	var grip := Combat.does(armed)
	rows.push_front([_shove_word(Combat.pushed(path.back() if not path.is_empty() else Combat.cell_of("pc"), id), id) if str(a["name"]) == "shove" else "%s · %s" % [str(a["name"]), ("%d–%d damage" % [int(f["lo"]), int(f["hi"])]) if bool(a.get("dice", true)) \
		else ("+1d6 on every hit of yours" if Combat.is_mark(armed) else "%s save or be %s" % [a["save"], Combat._shown_word(grip)] if grip != "" else "no damage")], "ink"])
	if str(a["leaves"]) != "":
		rows.append(["Leaves it %s" % Combat._shown_word(str(a["leaves"])), "gold"])
	rows.append_array(f["notes"])
	if armed != "":
		rows.append_array(_cost_rows(armed))
	elif Combat.way() != "":
		var p := Combat.way_price(Combat.way())
		if int(p["n"]) > 0:
			rows.append(["%s: costs %d of your %d %s%s" % [Combat.WAYS[Combat.way()], p["n"], p["have"], p["of"],
				{"shove": ", and your bonus action", "smite": ", if it lands", "stun": ", if it lands: CON save or its turn is lost", "guided": ", and only if you would have missed", "lucky": ", and only if you miss"}.get(Combat.way(), "")], "ink_soft"])
	rows.append([traits, "ink_dim"])
	return {"title": "%s   %d%%" % [nm, roundi(float(f["chance"]) * 100.0)], "ok": true, "to": id, "path": path, "rows": rows}


func _shove_word(p: Dictionary, id: String) -> String:
	var how: Array[String] = []
	if not p["path"].is_empty():
		how.append("driven back %d ft" % (p["path"].size() * Combat.FEET_PER_CELL))
	if str(p["into"]) != "":
		how.append("%s, 1–6 damage" % Combat.HAZARDS[p["into"]])
	elif not p["path"].is_empty() and Combat.walks_into(id, [Combat.cell_of(id)] + p["path"]) > 0:
		how.append("into your %s" % _zone_at(p["path"].back()))
	return "Shove · STR save or be %s and knocked down" % " ".join(how) if not how.is_empty() else "Shove · STR save or be knocked down"


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]:
		_turning = event.pressed and (event.button_index == MOUSE_BUTTON_MIDDLE or event.shift_pressed)
		_panning = event.pressed and not _turning
		mouse_default_cursor_shape = Control.CURSOR_DRAG if event.pressed else Control.CURSOR_ARROW
		accept_event()
		return
	if event is InputEventMouseButton and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if event.pressed:
			_wheel(1.12 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.12, event.position)
		accept_event()
		return
	if event is InputEventMouseMotion and _turning:
		turn(-event.relative.x * 0.006, event.relative.y * 0.004)
		return
	if event is InputEventMouseMotion and _panning:
		_framed()
		_shift(_table.under(event.position - event.relative) - _table.under(event.position))
		return
	if event is InputEventMouseMotion:
		var c := _cell_at(event.position)
		if _drag_pc:
			_drag_pt = event.position
		if c != _hover:
			_hover = c
			_look()
		elif _drag_pc:
			queue_redraw()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		var cell := _cell_at(event.position)
		var pos := Combat.positions()
		if event.pressed:
			_press_cell = cell
			# Your own token lifts under the press — drop it to move, tap it to
			# select. Foes and floor keep the immediate click (attack / move).
			if Combat.shape_of(armed) == "" and pos.has("pc") and int(pos["pc"][0]) == cell[0] and int(pos["pc"][1]) == cell[1]:
				_drag_pc = true
				_drag_pt = event.position
				queue_redraw()
				return
			if cell[0] >= 0:
				_pick(cell)
		elif _drag_pc:
			_drag_pc = false
			queue_redraw()
			if cell[0] < 0:
				pass                          # dropped on the table: it goes back where it was
			elif cell != _press_cell:
				cell_clicked.emit(cell)   # the drop IS the move order
			else:
				token_clicked.emit("pc")  # a tap in place selects, as before


## Which way a figure looks: at the nearest one it is fighting.
func _facing(m: Dictionary) -> float:
	var id := str(m["id"])
	if int(m.get("hp", 0)) <= 0:
		return 0.6
	var here := _stand(id)
	var at := Vector2(here.x, here.z)
	var best := Vector2(0, 1)
	var near := INF
	for h in Combat.hostiles(id):
		var there := _stand(str(h["id"]))
		var d := Vector2(there.x, there.z) - at
		if d.length_squared() < near and Combat.positions().has(str(h["id"])):
			near = d.length_squared()
			best = d
	return atan2(best.x, best.y)


## Bring the table up to date, and re-render it only if something on it changed.
func _set_table(c: Dictionary, laid: Dictionary, reach: Dictionary, ink: Color, fill: float) -> void:
	var cs := _cell_size()
	var who: Array = []
	var sig := "%s|%s|%s|%d|%d|%d" % [size, GameState.world_id(), Ui.c("gold"), laid.hash(), Combat.edges().hash(), hash([reach, ink])]
	sig += "%s|%s|%s|%s|%d" % [_table._eye, _px, _table._down, _turn, BattleRoom.sig()]
	var zones: Array = Combat.zones().map(func(z): return {"type": Combat.attack_of(Combat.combatant("pc"), str(z["spell"]))["type"], "cells": Combat.zone_cells(z)})
	sig += str(zones.hash())
	var pos := Combat.positions()
	for m in c.get("combatants", []):
		var id := str(m.get("id", ""))
		if not pos.has(id):
			continue
		var bod := Combat.body(m)
		var w := {"id": id, "name": str(m.get("name", "?")), "span": int(bod["span"]), "small": str(bod["size"]) == "small",
			"at": Vector3(_disp.get(id, _stand(id))) + (_lunge_off if id == _lunge_id else Vector3.ZERO),
			"ally": m.get("side") == "ally", "up": int(m.get("hp", 0)) > 0, "flat": Combat.has_cond(id, "prone"), "now": id == str(Combat.current(c).get("id", "")),
			"face": _facing(m), "art": Art.combatant_tex(m)}
		if Combat.has_cond(id, "invisible"):
			w["ghost"] = true
		if id == "pc" and GameState.in_form():
			w["as"] = "Wolf"
		for shape in {"turned": "Giant Rat", "beast": "Wolf"}:
			if Combat.has_cond(id, shape):
				w["as"] = {"turned": "Giant Rat", "beast": "Wolf"}[shape]
		who.append(w)
		sig += str(w)
	if sig == _shown:
		return
	_shown = sig
	_table.aim(clampf(get_screen_transform().get_scale().x, 1.0, 2.0))
	_table.build(laid, Combat.edges(), str(c.get("stencil", "")))
	var burning := hash([zones, snappedf(_turn, 0.2)]) if not zones.is_empty() else 0      # flames are flat, and face you
	if burning != _zone_sig or _table.fresh:
		_zone_sig = burning
		_table.show_zones(zones)
	if hash([reach, ink]) != _reach_sig or _table.fresh:
		_reach_sig = hash([reach, ink])
		_table.fresh = false
		_table.show_reach(reach, ink, fill)
	_table.stand(who)


## Whoever is off the page gets a marker at its edge, so nobody is simply missing.
func _point_out(c: Dictionary, pos: Dictionary, cs: Vector2) -> void:
	var font := get_theme_default_font()
	var view := _room()
	var tags: Array[Rect2] = []
	for m in c.get("combatants", []):
		var id := str(m.get("id", ""))
		if not pos.has(id) or int(m.get("hp", 0)) <= 0:
			continue
		var at := _shown_at(id)
		if view.has_point(at):
			continue
		var p := at.clamp(view.position + Vector2(18, 18), view.end - Vector2(18, 18))
		var way := (at - p).normalized() if at.distance_to(p) > 1.0 else Vector2.RIGHT
		var col: Color = Ui.c("gold") if m.get("side") == "ally" else Ui.c("danger")
		var side := way.orthogonal()
		draw_circle(p, 15.0, Color(Ui.c("night"), 0.8))
		draw_colored_polygon(PackedVector2Array([p + way * 12.0, p - way * 6.0 + side * 8.0, p - way * 6.0 - side * 8.0]), col)
		var nm := "%s · %d ft" % [str(m.get("name", "?")), Combat.distance(Combat.cell_of("pc"), Combat.cell_of(id)) * Combat.FEET_PER_CELL]
		var wide := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var np := Vector2(clampf(p.x - wide * 0.5, view.position.x + 6.0, view.end.x - wide - 6.0), p.y + (30.0 if p.y < view.get_center().y else -20.0))
		var tag := Rect2(np + Vector2(-4, -11), Vector2(wide + 8, 15))
		while tags.any(func(t): return t.intersects(tag)):      # two at one edge: one name under the other
			np.y += 16.0 if p.y < view.get_center().y else -16.0
			tag.position.y = np.y - 11.0
		tags.append(tag)
		draw_rect(tag, Color(Ui.c("night"), 0.75))
		draw_string(font, np, nm, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Ui.c("ink"))
	if armed != "" or (_px > _whole() + 1.0 and int(c.get("round", 1)) == 1):
		var tip := "Right button: move the view · Middle, or Shift: walk round the table · Wheel: closer" if armed == "" else "%s in hand · Esc puts it away" % armed
		var tw := font.get_string_size(tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 12).x
		var tp := Vector2(view.end.x - tw - 12.0, view.position.y + 20.0)
		draw_rect(Rect2(tp + Vector2(-5, -12), Vector2(tw + 10, 17)), Color(Ui.c("night"), 0.7))
		draw_string(font, tp, tip, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Ui.c("ink_dim") if armed == "" else Ui.c("gold_soft"))


## An arrow off the field where you would leave it.
func _mark_way_out(cs: Vector2) -> void:
	var f := Combat.field_size()
	var x := int(way_out[0])
	var y := int(way_out[1])
	var way := Vector2.LEFT if x == 0 else (Vector2.UP if y == 0 else (Vector2.RIGHT if x == f.x - 1 else Vector2.DOWN))
	var at := _cell_center(way_out)
	way = (_table.on_page(_spot(way_out) + Vector3(way.x, 0, way.y)) - at).normalized()
	var side := way.orthogonal()
	for ink in [[Color(Ui.c("night"), 0.8), 1.25], [Ui.c("gold"), 1.0]]:
		var k: float = cs.x * float(ink[1])
		draw_colored_polygon(PackedVector2Array([at + way * k * 0.38, at - way * k * 0.12 + side * k * 0.3, at - way * k * 0.12 + side * k * 0.1,
			at - way * k * 0.36 + side * k * 0.1, at - way * k * 0.36 - side * k * 0.1, at - way * k * 0.12 - side * k * 0.1, at - way * k * 0.12 - side * k * 0.3]), ink[0])


func _draw() -> void:
	var cs := _cell_size()
	var pos := Combat.positions()
	var c := Combat.data()
	var pc_cell: Array = pos.get("pc", [0, 0])
	var my_turn: bool = str(Combat.current(c).get("id", "")) == "pc"
	var left := int(Combat.move_budget(c)["left"]) if bool(c.get("active", false)) else 0
	# Where you can WALK, shown while you are asking (your turn, cursor on the board):
	# reachability is a question, not something the ground always wears.
	var reach := {}
	if my_turn and left > 0 and (_drag_pc or _hover[0] >= 0):
		if _reach_stale:
			_reach = Combat.reachable(pc_cell, left)
			_reach_stale = false
		reach = _reach
	# Pointing at a foe asks the other question: what can IT get to?
	var tone: Color = Ui.c("gold")
	var foe := _who_at(_hover) if _hover[0] >= 0 and not _drag_pc else ""
	if foe != "" and Combat.combatant(foe).get("side") == "enemy" and int(Combat.combatant(foe).get("hp", 0)) > 0:
		if not _threat.has(foe):
			_threat[foe] = Combat.threat(foe)
		reach = _threat[foe]
		tone = Ui.c("danger")
	var fill := 0.09
	if _pv.has("blast"):
		reach = _pv["blast"]
		tone = Ui.c("gold" if Combat.does(armed) == "step" else "danger")
		fill = 0.12 if Combat.does(armed) == "step" else 0.3
	var laid: Dictionary = c.get("cells", {}) if c.get("cells") is Dictionary else {}
	if not laid.is_empty():
		_set_table(c, laid, reach, tone, fill)
		draw_texture_rect(_table.get_texture(), Rect2(_shake, size), false)
	draw_set_transform(_shake, 0.0, Vector2.ONE)  # the whole field shudders
	var under := Art.texture_for(map_key) if map_key != "" and laid.is_empty() else null
	if under == null and laid.is_empty():
		under = Art.texture_for(GameState.world_id())
	if under != null:
		# Cover-fit the painting.
		var tsize := Vector2(under.get_width(), under.get_height())
		var scale := maxf(size.x / tsize.x, size.y / tsize.y)
		var draw_size := tsize * scale
		var offset := (size - draw_size) / 2.0
		draw_texture_rect(under, Rect2(offset, draw_size), false, Color(0.92, 0.9, 0.95))
		draw_rect(Rect2(Vector2.ZERO, size), Color(Ui.c("night"), 0.32))
	elif laid.is_empty():
		draw_rect(Rect2(Vector2.ZERO, size), Color(Ui.c("night2"), 0.7))
	if _hover[0] >= 0:
		draw_polyline(_quad(_hover), Color(Ui.c("gold"), 0.5), 2.0, true)
	# ── The preview: the way there, and the line to whoever you are aiming at ──
	if not _pv.is_empty():
		var way: Array = _pv.get("path", [])
		for i in range(1, way.size()):
			draw_line(_cell_center(way[i - 1]), _cell_center(way[i]), Color(Ui.c("night"), 0.8), 6.0)
			draw_line(_cell_center(way[i - 1]), _cell_center(way[i]), Ui.c("gold"), 3.0)
		if way.size() > 1:
			draw_circle(_cell_center(way.back()), cs.x * 0.16, Ui.c("gold"))
		for id in _pv.get("hit", []):      # everyone the spell would catch, your own side in gold
			var m := Combat.combatant(str(id))
			var at := Combat.cell_of(str(id))
			draw_polyline(_quad(at, int(Combat.body(m)["span"]), 0.05), Ui.c("gold") if m.get("side") == "ally" else Ui.c("danger"), 3.0, true)
		if _pv.has("to"):
			var eye := _cell_center(way.back() if not way.is_empty() else pc_cell)
			var aim := _seat(str(_pv["to"]))
			var ink: Color = Ui.c("gold_soft") if bool(_pv["ok"]) else Ui.c("danger")
			draw_line(eye, aim, Color(Ui.c("night"), 0.7), 4.0)
			draw_dashed_line(eye, aim, ink, 2.0, 8.0)
	if my_turn and not way_out.is_empty():
		_mark_way_out(cs)
	if not _burst.is_empty():
		_draw_burst(cs)
	# ── Health and names, over everything that stands on the table ──
	var font := get_theme_default_font()
	for m in c.get("combatants", []):
		var id := str(m.get("id", ""))
		var alive := int(m.get("hp", 0)) > 0
		if not pos.has(id) or (laid.is_empty() and not alive):
			continue
		var r := _token_r(m)
		var drop := r * sin(_table._down)      # to the near edge of its base
		var center := _shown_at(id)
		var nm := str(m.get("name", ""))
		if alive and Combat.shown(m) != "":
			nm += " · " + Combat.shown(m)
		var nsz := font.get_string_size(nm, HORIZONTAL_ALIGNMENT_CENTER, -1, 12)
		var np := center + Vector2(-nsz.x / 2, drop + 17)
		if alive:
			var bar := Rect2(center + Vector2(-r, drop + 1), Vector2(r * 2.0, 4))
			var frac := clampf(float(m.get("hp", 0)) / maxf(1.0, float(m.get("hpMax", 1))), 0.0, 1.0)
			draw_rect(bar.grow(1), Color(Ui.c("night"), 0.9))
			draw_rect(Rect2(bar.position, Vector2(bar.size.x * frac, bar.size.y)), Ui.c("gold") if m.get("side") == "ally" else Ui.c("danger"))
		draw_rect(Rect2(np + Vector2(-4, -11), Vector2(nsz.x + 8, 15)), Color(Ui.c("night"), 0.72 if alive else 0.5))
		draw_string(font, np, nm, HORIZONTAL_ALIGNMENT_CENTER, -1, 12, Ui.c("ink") if alive else Ui.c("ink_dim"))
	_point_out(c, pos, cs)
	# The lifted token rides the cursor as a ghost until it's dropped.
	if _drag_pc:
		var gr := minf(cs.x, cs.y) * 0.46
		var ghost := Art.combatant_tex({"id": "pc"})
		if ghost != null:
			draw_texture_rect(ghost, Rect2(_drag_pt - Vector2(gr, gr), Vector2(gr * 2, gr * 2)), false, Color(1, 1, 1, 0.6))
		else:
			draw_circle(_drag_pt, gr, Color(Ui.c("gold"), 0.4))
		draw_arc(_drag_pt, gr, 0, TAU, 40, Color(Ui.c("gold"), 0.8), 2.0)
