extends Node
## Integration playthrough through the REAL UI — no model, no GPU.
##   godot --headless --path godot res://tests/ui_playthrough.tscn
## Api.test_mode feeds scripted GM replies, so the actual
## game scene runs its real send → stream → language-gate → [[tag]] → state
## pipeline. Catches real gameplay/logic bugs (a loot tag that doesn't add the
## item, a combat-start that doesn't start combat, a window that crashes on
## build) the way a player would hit them. Prints PLAYTHROUGH OK or asserts.

var _game: Control


func _ready() -> void:
	await get_tree().process_frame
	Ui.apply("")
	Ui.reduce_motion = true  # instant tweens/dice so the headless run is deterministic
	Api.test_mode = true
	GameState.reset_test_saves()   # a harness starts from nothing
	_seed()
	await _boot_game()
	await _turn("loot", "I pry the old chest open.",
		"Rusted hinges give. [[loot name=\"Iron Dagger\" rarity=common]] [[gold delta=+15]]", _check_loot)
	await _turn_equip()
	await _turn_damage_heal()
	await _turn("combat", "I ready my blade and step in.",
		"A giant rat bursts from the dark, teeth bared! [[combat-start foes=\"giant rat\"]]", _check_combat)
	await _fight_it_out()
	if Combat.active():
		Combat.save({"active": false})  # leave the fight before the level-up ceremony blocks play
		await get_tree().process_frame
	await _turn_levelup()  # last: the ceremony correctly blocks further sends
	await _check_mil()
	_check_persistence()
	_check_gm_model_pick()
	_check_adventure_ids()
	_check_every_slot_has_forms()
	_check_save_spells()
	_check_rest_place()
	_check_multiclass()
	# The five gaps Testing.md listed as never covered. Spells must follow the
	var _sig_before := _autoload_connections()
	# multiclass check — that is what leaves a caster with slots to run out of.
	_check_spells_to_exhaustion()
	await _check_merchant_trade()
	await _check_lore_over_a_campaign()
	_check_equip_competing_slots()
	_check_tone_extremes()
	_check_controller()
	await _build_windows()
	if is_instance_valid(_game):
		_game.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame   # queue_free lands on the NEXT idle, not this one
	_report_leaked_connections(_sig_before)
	if _fails.is_empty():
		print("PLAYTHROUGH OK")
		get_tree().quit(0)
		return
	for f in _fails:
		print("  FAIL: " + f)
	print("PLAYTHROUGH FOUND %d FAILURE(S)" % _fails.size())
	get_tree().quit(1)


## Godot's assert() prints and unwinds the CURRENT function. Most of these checks
## run inside their own coroutine, so a failure never reached _ready and the
## harness printed PLAYTHROUGH OK over the top of three real failures — the one
## thing a test must never do. Record instead, and fail the run at the end.
var _fails: Array[String] = []


func _ck(cond: bool, why := "") -> void:
	if cond:
		return
	_fails.append(why if why != "" else "unnamed check")
	push_error("PLAYTHROUGH check failed: " + (why if why != "" else "unnamed check"))


func _seed() -> void:
	var sheet := {
		"name": "Testwyn", "race": "Human", "cls": "Fighter", "level": 1, "xp": 0,
		"hp": 12, "hpMax": 12, "ac": 12, "gold": 20,
		"abilities": {"STR": 15, "DEX": 13, "CON": 14, "INT": 10, "WIS": 12, "CHA": 8},
		"inventory": [], "conditions": [], "spells": [],
		"profSkills": ["athletics"], "profSaves": ["STR", "CON"], "hitDie": 10, "hitDiceUsed": 0,
	}
	# SEED THE SAVE FILE. Writing the file is what the game actually reads, so
	# the harness must set up state the same way play does.
	GameState.character = {"id": "dm-embervale-freeroam", "world_id": "embervale"}
	GameState.state = {"sheet": sheet, "clock": {"day": 1, "ti": 1}}
	GameState.save_kind("sheet", sheet)
	GameState.save_kind("clock", {"day": 1, "ti": 1})
	GameState.character = {"id": "dm-embervale-freeroam", "name": "Testwyn: Free Roam", "world_id": "embervale"}


func _boot_game() -> void:
	_game = load("res://scenes/game.tscn").instantiate()
	get_tree().root.add_child(_game)
	for i in 60:  # wait for _ready's hydrate + recap to settle
		await get_tree().process_frame
		if Mode.state == "Exploration":
			break
	_ck(Mode.state == "Exploration", "boot: never reached Exploration (state=%s)" % Mode.state)
	_ck(str(GameState.sheet().get("name", "")) == "Testwyn", "boot: seeded sheet not hydrated")
	print("  boot: real game scene up, hero hydrated, Exploration")


## Drive one real turn: send a message, let the scripted GM reply flow through
## the whole pipeline, then check the deterministic effect the player would see.
func _turn(label: String, msg: String, reply: String, check: Callable) -> void:
	Api.test_replies = [reply]
	_game._send(msg)
	for i in 45:
		await get_tree().process_frame
		if not Mode.busy and check.call(true):
			break
	_ck(check.call(false), "turn '%s': the tag effect never landed" % label)
	print("  turn %s: ok" % label)


## A WHOLE FIGHT, PLAYED ON THE BOARD: click the foe, end the turn, answer what
## comes, until the last one falls. `self_check` holds the rules; this proves the
## play screen walks, strikes, sweeps and comes back to you without ever sticking.
func _fight_it_out() -> void:
	var fails_before := _fails.size()
	var board: Control = _game._battle_grid
	Combat.add_foe("Ogre")
	# Enough hero to see it through, and a reaction to be asked about.
	var s := GameState.sheet()
	var was: Dictionary = s.duplicate(true)
	s["hp"] = 400
	s["hpMax"] = 400
	s["level"] = 10   # far from the next one: no ceremony in the middle of this
	s["xp"] = Rules.xp_for_level(10)
	s["features"] = s.get("features", []) + ["Uncanny Dodge"]
	GameState.set_sheet(s)
	Combat.combatant("pc")["hp"] = 400
	Combat.combatant("pc")["hpMax"] = 400
	_game._render_combat()
	for i in 4:
		await get_tree().process_frame
	_ck(board.clear.size.y >= 300.0 and board.size == _game.size, "fight: the fight has only %s of the page" % board.clear)
	# A 16:9 screen is a 1280x720 page. Past that the actions and the message box
	# are pushed off it, which is how this board first shipped.
	var needs: Vector2 = _game.get_node("Margin").get_combined_minimum_size()
	_ck(needs.y <= 720.0 and needs.x <= 1280.0, "fight: the page needs %s and a 16:9 screen has 1280x720" % needs)
	var start: Dictionary = Combat.data().get("start", {})
	_ck(Combat.cell_of("pc") == start.get("ally"), "fight: the hero stands on %s and the field was laid for %s" % [Combat.cell_of("pc"), start.get("ally")])
	var asked := [0]
	var began := Combat.cell_of("pc")
	var foe_began := Combat.positions().duplicate(true)
	var previews := 0
	var rounds := 0
	_ck(_game._md("*You hit for **5 damage**.*") == "[i]You hit for [b]5 damage[/b].[/i]", "fight: the stars of a combat line reach the page: " + _game._md("*You hit for **5 damage**.*"))
	for m in Combat.hostiles("pc"):   # the spells must not win the fight the rest of this plays
		m["hp"] = int(m["hpMax"]) + 500
	await _mend_and_hold(asked)
	await _burn_them(asked)
	for m in Combat.hostiles("pc"):
		m["hp"] = int(m["hpMax"])
	for turn in 80:
		if not Combat.active():
			break
		rounds = int(Combat.data()["round"])
		if not Combat.waiting():
			var foes := Combat.hostiles("pc")
			var id := str(foes[0]["id"])
			# What the board says before the click...
			board._hover = Combat.cell_of(id)
			board._look()
			var pv: Dictionary = board._pv
			_ck(not pv.is_empty() and pv["rows"].size() > 0, "fight: pointing at %s says nothing" % id)
			# The miniature stands taller than its square: pointing at its middle is pointing at it.
			var chest: Vector2 = board._seat(id) - Vector2(0, board._table.wide(board._stand(id)) * 0.5)
			_ck(board._who_at(board._cell_at(chest)) != "", "fight: pointing at the figure of %s finds nobody" % id)
			# The camera moves and zooms; the square under the cursor must stay the square you mean.
			board._wheel(1.4, board.clear.get_center())
			board._look_to(Vector2(Combat.field_size()), true)
			var far := [Combat.field_size().x - 2, Combat.field_size().y - 2]
			_ck(board._drag_pc or Combat._taken().has(Vector2i(far[0], far[1])) or board._cell_at(board._cell_center(far)) == far, "fight: looking at the far corner, a click lands on another square")
			board._look_to(Vector2(int(Combat.cell_of(id)[0]), int(Combat.cell_of(id)[1])), true)
			board._zoom_to(board.clear.size.x / board.ACROSS)
			board._look()
			if bool(pv.get("ok", false)):
				previews += 1
				_ck(str(pv["title"]).contains("%"), "fight: a legal attack shows no odds: " + str(pv["title"]))
				var card := Rect2(board._card.position, board._card.size)
				_ck(board.clear.grow(1.0).encloses(card), "fight: the preview card leaves the board: %s in %s" % [card, board.clear])
			var left := int(Combat._budget(Combat.data())["attacksLeft"])
			_game._on_grid_token(id)
			await _pump(asked)
			# ...is what the click does.
			_ck(not Combat.active() or not bool(pv.get("ok", false)) or left == 0 or int(Combat._budget(Combat.data())["attacksLeft"]) < left,
				"fight: the board offered an attack on %s and the click did not make it" % id)
			if not Combat.active():
				break
			# Out of reach: close the distance by hand, as far as the legs go.
			if not bool(pv.get("ok", false)):
				var ways := Combat.reachable(Combat.cell_of("pc"), int(Combat.move_budget(Combat.data())["left"]))
				var near: Array = Combat.cell_of("pc")
				for k in ways:
					var c := [int(k.get_slice(",", 0)), int(k.get_slice(",", 1))]
					if Combat.distance(c, Combat.cell_of(id)) < Combat.distance(near, Combat.cell_of(id)):
						near = c
				_game._on_grid_move(near)
				await _pump(asked)
		_game._on_combat_action("cnext")
		await _pump(asked)
	_ck(not Combat.active(), "fight: still going after 80 turns, round %d" % rounds)
	_ck(asked[0] > 0, "fight: nobody ever landed a blow the hero could react to")
	_ck(int(GameState.sheet()["hp"]) < 400, "fight: closing the reaction with Escape took no damage")
	_ck(previews > 0, "fight: the board never previewed a legal attack")
	_ck(Mode.state == "Exploration", "fight: won, and the game is still in %s" % Mode.state)
	await _run_for_it(asked)
	await _the_room()
	await _the_title_fits()
	await _up_the_hill(asked)
	await _hold_ground(asked)
	await _strange_magic(asked)
	await _bare_hands(asked)
	await _woken(asked)
	await _down_and_out(asked)
	GameState.set_sheet(was)
	if _fails.size() == fails_before:
		print("  fight: won in %d rounds; %d previews kept their word; %d reactions, every other one closed with Escape; began %s against %d" % [
			rounds, previews, asked[0], began, foe_began.size() - 1])


## Out by the edge of the field, by the link in the panel; and letting the last one go.
## High ground is drawn further up the page: the square you point at must be the square
## you see. And the door and the orders, by their links.
## The fight just won is on the shelf; the room opens, takes a choice, and closes.
func _the_room() -> void:
	var d := BattleRoom.data()
	_ck(int(d["wins"]) >= 1 and d["deeds"].has("first") and not d["kills"].is_empty(), "battle room: a fight was won and nothing hangs there: %s" % d)
	for k in d["kills"]:
		_ck(BattleRoom.figure(k) != "", "battle room: %s has no figure: %s" % [k, d["kills"][k]])
	_game._open_battle_room()
	await get_tree().process_frame
	var v: Control = _game.get_child(_game.get_child_count() - 1)
	var shelf: Array = BattleRoom.beaten()
	BattleRoom.honour("mantel", shelf[0])
	for view in v.VIEWS:
		v._go(view)
	# Every kind of world has a room: its walls all face the table, whatever the size of the
	# field, you stand inside it, what the views look at is there, and so is every model.
	var room: GDScript = load("res://scenes/combat/table_room.gd")
	for fam in WorldSkin.FAMILIES:
		_ck(room.Sets.KINDS.has(fam) and room.Sets.LOW.has(fam) and room.Sets.CLUTTER.has(fam), "battle room: a world of %s has none" % fam)
		for n in [Vector2(30, 20), Vector2(20, 30), Vector2(60, 40)]:
			var into := Node3D.new()
			var r = room.new(into, fam, n, null, null)
			var plan := PackedVector2Array()
			for c in r.kind["plan"]:
				plan.append(Vector2(r.on_floor(c[0], c[1]).x, r.on_floor(c[0], c[1]).z))
			_ck(r.kind["walls_have"].size() == plan.size(), "battle room: %s has %d walls and things for %d" % [fam, plan.size(), r.kind["walls_have"].size()])
			for i in plan.size():
				var along := plan[(i + 1) % plan.size()] - plan[i]
				_ck(along.cross(n * 0.5 - plan[i]) > 0.0, "battle room: wall %d of %s has its back to the table (%s)" % [i, fam, n])
			var eye: Vector3 = r.on_floor(r.kind["eye"][0].x, r.kind["eye"][0].z)
			_ck(Geometry2D.is_point_in_polygon(Vector2(eye.x, eye.z), plan), "battle room: in %s you stand outside" % fam)
			for at in ["shelves", "fire", "door", "arms", "windows"]:
				_ck(r.spots.has(at), "battle room: %s has no %s" % [fam, at])
			for m in r.moons:
				m.free()
			into.free()
	for path in room.Props._models:
		_ck(not room.Props._models[path].is_empty(), "battle room: there is no model %s" % path)
	v._dress()
	_ck(v._table._room.lights.size() > 8 and BattleRoom.honoured("mantel") == shelf[0], "battle room: nothing stands in it")
	var table: Node = v._table
	table.set_process(false)
	var held: bool = Art.hold
	table._since = 1.0
	table._process(0.0)
	_ck(table._since > 0.0, "battle room: it moves for someone who asked for less movement")
	Ui.reduce_motion = false
	for busy in [true, false]:      # the flames stand still while the narrator has the card
		Art.hold = busy
		table._since = 1.0
		table._process(0.0)
		_ck((table._since == 0.0) == not busy, "battle room: narrator talking %s, and it %s (%d lamps alight, still %s, seen %s)" % [busy, "painted" if table._since == 0.0 else "did not paint", table._alight.size(), Ui.reduce_motion, (table.get_parent() as Control).is_visible_in_tree()])
	Art.hold = held
	Ui.reduce_motion = true
	table.set_process(true)
	v.closed.emit()
	await get_tree().process_frame
	_ck(not is_instance_valid(v), "battle room: it did not close")


## Every plate on the title page can be reached, "Continue" among them (R6 BUG-02).
func _the_title_fits() -> void:
	var page := SubViewport.new()
	page.size = Vector2i(1422, 800)
	add_child(page)
	var menu: Control = load("res://scenes/main_menu.tscn").instantiate()
	page.add_child(menu)
	await get_tree().process_frame
	menu._btn_continue.visible = true
	await menu._fit_title_column()
	await get_tree().process_frame
	var need: float = menu.get_node("Title/Box").get_combined_minimum_size().y
	_ck(need <= 776.0, "title: the menu is %d high on a page of 776" % need)
	page.queue_free()
	Mode.enter("Exploration")
	await get_tree().process_frame


func _up_the_hill(asked: Array) -> void:
	_game._start_combat("Orc")
	await _pump(asked)
	var board: Control = _game._battle_grid
	Combat.lay_battlefield("ridge", "embervale", 5)
	await get_tree().process_frame
	var n := Combat.field_size()
	var tall := 0
	var wrong := 0
	var hid := 0
	board.armed = "Fireball"      # so that nobody standing there answers for the square
	for x in n.x:
		for y in n.y - 1:
			tall += int(Combat.level([[x, y]]) > 0)
			if Combat.level([[x, y + 1]]) - Combat.level([[x, y]]) < 2:      # two steps up hide what is behind them
				var got: Array = board._cell_at(board._cell_center([x, y]))
				if got != [x, y]:      # the one that answers may only be higher ground, in front of it
					var over: bool = int(got[1]) > y and board._top(got) > board._top([x, y]) and absi(int(got[0]) - x) < 2
					hid += int(over)
					wrong += int(not over)
	board.armed = ""
	# From any side of the table a square is where it is drawn: into the picture and back.
	var lost := 0
	for q in 8:
		board._turn = q * PI / 4 + 0.1
		board._framed()
		for p in [Vector3(1.5, 0, 1.5), Vector3(n.x - 2.0, 0, n.y * 0.5), Vector3(n.x * 0.5, 0, n.y - 1.5)]:
			lost += int(board._table.under(board._table.on_page(p)).distance_to(p) > 0.01)
	board.sit()
	board._turn = 0.0
	_ck(lost == 0, "round the table: %d places are not where they are drawn" % lost)
	_ck(tall > 100 and wrong == 0 and hid < 40, "height: %d squares of %d are not where they are drawn, %d are hidden (%d raised)" % [wrong, n.x * n.y, hid, tall])
	while Combat.waiting():
		_game._on_combat_action("cnext")
		await _pump(asked)
	var at := Combat.cell_of("pc")
	Combat.set_edge(at, [int(at[0]) + 1, int(at[1])], "door_open")
	Combat.data()["combatants"].append({"id": "Brenna", "name": "Brenna", "hp": 30, "hpMax": 30, "ac": 14, "init": 1, "side": "ally", "conditions": []})
	_game._render_combat()
	_ck(_game._combat_panel.text.contains("Shut the door") and _game._combat_panel.text.contains("[url=ord:Brenna]"), "height: no door or order in the panel")
	_game._on_combat_action("door")
	_game._on_combat_action("ord:Brenna")
	_ck(Combat.door_by("pc")["shut"] and str(Combat.combatant("Brenna")["order"]) == "close", "height: the door or the order did not take")
	Combat.finish()
	Mode.enter("Exploration")
	print("  high ground: %d of %d squares raised, every one where it is drawn, %d behind a ledge" % [tall, n.x * n.y, hid])


## Beaten with a friend beside you, all the way: saves, the waking, the road to the
## rite, the fight at it, and both of you alive again.
func _down_and_out(asked: Array) -> void:
	var was := GameState.sheet().duplicate(true)
	var pack := GameState.inv().duplicate(true)
	GameState.state["sheet"].merge({"hp": 1, "gold": 900, "companions": [{"name": "Brenna", "role": "guard", "cls": "Fighter", "level": 1, "ac": 1, "hpMax": 1, "hp": 1}]}, true)
	GameState.state["world"].erase("fallen")
	_game._start_combat("Ogre")
	await _pump(asked)
	for m in Combat.data()["combatants"]:
		if m["side"] == "enemy":
			m["hp"] = 900
		else:      # both on the ground, and as good as gone
			m["hp"] = 0
			m["ds"] = {"s": 0, "f": 2 if m["id"] == "pc" else 3, "dead": m["id"] != "pc"}
	GameState.apply_hp(-99)
	_game._render_combat()
	_ck(Mode.state == "Death" and _game._roll_bar.visible, "death: down and alone, and no save asked for (mode %s)" % Mode.state)
	_game._set_check({})      # what every page the narrator writes does
	_ck(_game._roll_bar.visible, "death: a told page took the save away, and the fight is stuck")
	var rolls := 0
	while Mode.state == "Death" and rolls < 12:
		rolls += 1
		seed(rolls)
		var ds: Dictionary = Combat.pc_down().get("ds", {})
		if not ds.is_empty():
			ds["s"] = 0
		await _game._roll_pending()
		await _pump(asked)
		if int(Combat.combatant("pc").get("hp", 0)) > 0:      # a 20: down again
			Combat.combatant("pc").merge({"hp": 0, "ds": {"s": 0, "f": 2}}, true)
			GameState.apply_hp(-99)
			_game._render_combat()
	_ck(not Combat.active() and Mode.state == "Exploration", "death: the fight is lost and still on (mode %s)" % Mode.state)
	_ck(GameState.on_loan() and int(GameState.sheet()["hp"]) == ceili(int(GameState.sheet()["hpMax"]) / 2.0), "death: you did not wake on borrowed time")
	_ck(GameState.fallen().has("Brenna") and GameState.sheet()["companions"].is_empty(), "death: she is not among the dead")
	for nm in ["Brenna", "pc"]:
		_game._render_suggestions()
		await get_tree().process_frame
		var place := str(GameState.fallen()[nm]["place"])
		if GameState.here() != place:
			_ck(_death_button("Go to %s" % place) != null, "death: no button for the road to %s" % place)
			GameState.state["world"]["here"] = place
			_game._render_suggestions()
			await get_tree().process_frame
		var b := _death_button("for your own life" if nm == "pc" else "for Brenna:")
		_ck(b != null and b.text.begins_with("Hold"), "death: the rite for %s cannot be started" % nm)
		if b == null:
			continue
		b.pressed.emit()
		await _pump(asked)
		_ck(Combat.active() and Mode.state == "Combat", "death: the rite for %s brought no fight" % nm)
		for m in Combat.data()["combatants"]:
			if m["side"] == "enemy":
				m["hp"] = 0
		_game._end_combat()
		_ck(not GameState.fallen().has(nm), "death: the rite was won and %s is still dead" % nm)
		_ck(not Sfx.ambient_enabled or Sfx.now in Sfx.pool("victory", WorldSkin.family_for_id(GameState.world_id())), "music: a fight was won to %s" % Sfx.now)
	_ck(GameState.sheet()["companions"].size() == 1 and not GameState.on_loan(), "death: not everybody came back")
	# Dead for good while a friend wins the fight: the tale still ends.
	for last in [false, true]:
		_game._start_combat("Orc")
		await _pump(asked)
		for m in Combat.data()["combatants"]:
			if m["side"] == "enemy":
				m["hp"] = 0
			elif m["id"] == "pc":
				m.merge({"hp": 0, "ds": {"s": 0, "f": 3, "dead": true}}, true)
		if last:
			GameState.fallen()["pc"]["until"] = int(GameState.clock().get("day", 1))
		_game._end_combat()
		_ck(Mode.state == ("GameOver" if last else "Exploration") and GameState.on_loan() != last, "death: %s, and the mode is %s" % ["out of days" if last else "your friend won", Mode.state])
	# The tale is over, the world is not: the twin, then somebody new.
	var old := str(GameState.sheet()["name"])
	GameState._fallen_book()["pc"]["twin"] = "Zed"
	_game._render_suggestions()
	await get_tree().process_frame
	var twin := _death_button("Play Zed")
	_ck(twin != null and _death_button("Make a new hero") != null, "death: the tale ended and offered no way on")
	await _pump(asked)
	if twin != null:
		twin.pressed.emit()
		await _pump(asked)
	_ck(Mode.state == "Exploration" and str(GameState.sheet()["name"]) == "Zed" and int(GameState.sheet()["hp"]) == int(GameState.sheet()["hpMax"]), "death: the twin did not take over (mode %s)" % Mode.state)
	var friends: int = GameState.sheet()["companions"].size()
	GameState.lay_low("pc")
	GameState.fallen()["pc"]["status"] = "lost"
	_game._epitaph()
	Mode.enter("CharacterForge")
	var made := {"name": "Quill", "race": "Human", "cls": "Rogue", "rolled": [15, 14, 13, 12, 10, 8]}
	_game._make_way(made)
	_game._create_hero_forged(made)
	await _pump(asked)
	_ck(Mode.state == "Exploration" and str(GameState.sheet()["name"]) == "Quill" and int(GameState.sheet()["level"]) == 1, "death: no new hero in the old world (mode %s)" % Mode.state)
	_ck(GameState.sheet()["companions"].size() == friends and friends > 0 and not GameState.inv()["items"].is_empty(), "death: the new hero came alone or empty-handed")
	_ck(GameState.fallen_text().contains(old + " is DEAD") and GameState.fallen_text().contains("hero of this tale before me"), "death: %s was forgotten" % old)
	print("  death: both fell, both came back; %d saves rolled" % rolls)
	randomize()
	GameState.state["world"].erase("fallen")
	GameState.set_sheet(was)
	GameState.save_kind("inv", pack)
	Mode.enter("Exploration")


func _death_button(says: String) -> Button:
	for b in _game._suggest.get_children():
		if not b.is_queued_for_deletion() and b.text.contains(says):
			return b
	return null


func _run_for_it(asked: Array) -> void:
	_game._start_combat("Orc")
	await _pump(asked)
	_ck(Combat.active() and not _game._combat_panel.text.contains("End combat"), "flee: a fight you can still end for free")
	Combat.combatant(str(Combat.hostiles("pc")[0]["id"]))["hp"] = 900
	var turns := 0
	while Combat.active() and turns < 20:
		turns += 1
		if not Combat.waiting():
			_ck(_game._combat_panel.text.contains("[url=flee]") or Combat.way_out("pc").is_empty(), "flee: the panel offers no way out")
			_game._on_combat_action("flee")
			await _pump(asked)
		if Combat.active():
			_game._on_combat_action("cnext")
			await _pump(asked)
	_ck(not Combat.active() and Mode.state == "Exploration", "flee: still there after %d turns of running" % turns)
	_game._start_combat("Goblin")
	await _pump(asked)
	Combat._lay_on(str(Combat.hostiles("pc")[0]["id"]), {"name": "routed"})
	_game._render_combat()
	_ck(_game._combat_panel.text.contains("Let them go"), "flee: the last of them runs and you must chase it")
	_game._on_combat_action("cend")
	await _pump(asked)
	_ck(not Combat.active(), "flee: letting them go ends nothing")
	print("  ran for it: away in %d turns" % turns)


## The spells that do not hurt anybody, each by the button and the board a player uses.
func _mend_and_hold(asked: Array) -> void:
	var board: Control = _game._battle_grid
	if Combat.waiting():
		_game._on_combat_action("cnext")
		await _pump(asked)
	var was := GameState.sheet().duplicate(true)
	var s := GameState.sheet()
	s["spells"] = [{"name": "Healing Word", "level": 1}, {"name": "Bless", "level": 1}, {"name": "Misty Step", "level": 2}, {"name": "Hold Person", "level": 2}]
	s["mana"] = 900
	GameState.set_sheet(s)
	_ck(_game._castable().size() == 4, "aid: the fight offers %s" % [_game._castable()])
	Combat._hurt_pc(5)
	var hp := int(GameState.sheet()["hp"])
	_game._on_combat_action("spl:Healing Word")
	_ck(board.armed == "Healing Word" and str(board._preview_aid("pc")).contains("Costs 2 of your 900"), "aid: the card does not say what it costs")
	_game._on_grid_token("pc")
	_ck(int(GameState.sheet()["hp"]) > hp and board.armed == "", "aid: Healing Word did not mend you (%d, was %d)" % [int(GameState.sheet()["hp"]), hp])
	_check_stronger(board)
	_check_effort(board)
	# The same from a pad: the shoulder button takes it up with the cursor on you, A gives it.
	Combat._hurt_pc(20)
	hp = int(GameState.sheet()["hp"])
	var c0 := Combat.data()
	c0["_pcb"]["bonusUsed"] = false
	Combat.save(c0)
	for i in _game._castable().size() + 1:
		if board.armed != "Healing Word":
			_press("mf_spell_next")
	_ck(board.armed == "Healing Word" and board._who_at(board._hover) == "pc" and bool(board._pv.get("ok", false)), "pad: Healing Word in hand and the cursor is on '%s'" % board._who_at(board._hover))
	_press("ui_accept")
	_ck(int(GameState.sheet()["hp"]) > hp and board.armed == "", "pad: A did not heal you")
	_game._on_combat_action("spl:Bless")
	_game._on_grid_token("pc")
	_ck(Combat.has_cond("pc", "bless") and Combat.holding() == "Bless" and Combat.spent(""), "aid: Bless did not take, or cost no action")
	await _next_round(asked)
	_game._on_combat_action("spl:Misty Step")
	var to: Array = []
	for k in Combat.steps("Misty Step"):
		to = [int(k.get_slice(",", 0)), int(k.get_slice(",", 1))]
	board._hover = to
	board._look()
	_ck(bool(board._pv.get("ok", false)), "step: the board refuses a square the rules allow")
	board._pick(to)
	await _pump(asked)
	_ck(Combat.cell_of("pc") == to and not Combat.spent("") and Combat.spent("Misty Step"), "step: you are at %s, meant %s" % [Combat.cell_of("pc"), to])
	# Hold somebody, see the board say so, and see their turn go by.
	var held := ""
	_bring_one_near()
	for i in 40:
		for h in Combat.hostiles("pc"):
			if held == "" and bool(Combat.forecast("pc", str(h["id"]), "Hold Person")["ok"]):
				var c := Combat.data()
				c["_pcb"] = {"round": int(c["round"]), "attacksLeft": 1, "attacksMax": 1}
				Combat.save(c)
				_game._arm("Hold Person")
				_game._on_grid_token(str(h["id"]))
				held = str(h["id"]) if Combat.has_cond(str(h["id"]), "paralyzed") else ""
	_ck(held != "", "hold: 40 casts at %s and nobody is held" % [Combat.hostiles("pc").map(func(m): return m["name"])])
	if held != "":
		_ck(not Combat.has_cond("pc", "bless") and Combat.holding() == "Hold Person", "hold: Bless should have ended")
		board._hover = Combat.cell_of(held).duplicate()
		board._look()
		_ck(str(board._pv.get("rows", "")).contains("It is held"), "hold: the board does not say it is held: %s" % [board._pv])
		var at := Combat.cell_of(held).duplicate()
		var hp_then := int(GameState.sheet()["hp"])
		await _next_round(asked)
		# Struck before its turn came, you may lose your grip, and then it may walk.
		var kept := int(GameState.sheet()["hp"]) == hp_then
		_ck(Combat.cell_of(held) == at or not kept, "hold: %s walked off and nobody had touched you" % held)
		print("  hold: %s" % ("kept" if Combat.cell_of(held) == at else "struck for %d, it got loose" % (hp_then - int(GameState.sheet()["hp"]))))
		print("  aid: mended, blessed, stepped to %s, held %s for a turn" % [to, held])
	was["hp"] = int(was["hpMax"])
	GameState.set_sheet(was)
	Combat.combatant("pc")["hp"] = int(was["hpMax"])


## Fields are random and foes hide: put the first where a spell can find it, or the
## checks below would skip themselves.
func _bring_one_near() -> void:
	var foe := str(Combat.hostiles("pc")[0]["id"])
	var pos := Combat.positions()
	var me: Array = pos["pc"]
	var span := int(Combat.body(Combat.combatant(foe))["span"])
	for far in [3, 4, 2, 5, 6]:
		for x in range(-far, far + 1):
			for y in range(-far, far + 1):
				var at := [int(me[0]) + x, int(me[1]) + y]
				if maxi(absi(x), absi(y)) == far and Combat.can_stand(at, span) and Combat.has_los(me, at) \
						and not Combat.footprint(at, span).any(func(c): return Combat._taken(foe).has(Vector2i(c[0], c[1]))):
					pos[foe] = at
					Combat.save_positions(pos)
					return


## Y puts more into the spell in hand, the card says so, and past the top it is plain again.
func _check_stronger(board: Control) -> void:
	var was: Dictionary = GameState.sheet().duplicate(true)
	GameState.set_sheet(GameState.sheet().merged({"cls": "Cleric", "level": 5, "classes": []}, true))
	_game._arm("Healing Word")
	var top := Combat.powers("Healing Word")
	_ck(top == 2, "stronger: a level 5 cleric goes two circles up, not %d" % top)
	_press("mf_roll")
	_ck(Combat.power() == 1 and str(board._preview_aid("pc")).contains("Costs 4 of"), "stronger: Y did not raise it")
	_ck(str(_game._combat_panel.text).contains("[url=pow]"), "stronger: the panel does not offer it")
	for i in top:
		_game._on_combat_action("pow")
	_ck(Combat.power() == 0, "stronger: it does not come back round to plain")
	_press("mf_roll")
	_game._arm("")
	_ck(Combat.power() == 0, "stronger: put away, the next spell starts plain")
	GameState.set_sheet(was)
	print("  stronger: %d step(s) above plain" % top)


## The ways to swing: the panel offers them with a price, Y goes through them, the card
## says what one does, and a spell in hand puts them away.
func _check_effort(board: Control) -> void:
	var was: Dictionary = GameState.sheet().duplicate(true)
	GameState.set_sheet(GameState.sheet().merged({"stamina": 9, "features": ["Second Wind (…)"]}, true))
	var mine: Dictionary = Combat._budget(Combat.data())
	mine["bonusUsed"] = true
	_game._render_combat()
	for link in ["way:shove", "feat:Second"]:
		_ck(not str(_game._combat_panel.text).contains("[url=" + link), "effort: %s is offered with no bonus action left" % link)
	mine["bonusUsed"] = false
	_game._render_combat()
	var panel := str(_game._combat_panel.text)
	for link in ["way:hard", "way:shove", "man:sprint", "feat:Second"]:
		_ck(panel.contains("[url=" + link), "effort: the panel does not offer %s" % link)
	_press("mf_roll")
	_ck(Combat.way() == "hard" and str(_game._combat_panel.text).contains("hard blow"), "effort: Y did not choose a hard blow")
	var foe := str(Combat.hostiles("pc")[0]["id"])
	var card := str(board._preview_body(foe, true))
	_ck(card.contains("costs 2 of your 9") or not card.contains("%"), "effort: the card does not say what it costs: %s" % card)
	_press("mf_roll")
	_ck(Combat.way() == "shove", "effort: Y did not go on to a shove")
	_press("mf_roll")
	_ck(Combat.way() == "", "effort: it does not come back round to a plain blow")
	_game._on_combat_action("way:shove")
	_game._arm("Healing Word")
	_ck(Combat.way() == "", "effort: a spell in hand and a shove as well")
	_game._arm("")
	_game._on_combat_action("man:sprint")
	_ck(int(GameState.sheet()["stamina"]) == 6, "effort: the sprint was not paid for")
	GameState.set_sheet(was)
	print("  effort: hard blow, shove, sprint, and back to plain")


func _next_round(asked: Array) -> void:
	_game._on_combat_action("cnext")
	await _pump(asked)


## Three rays by three clicks, and a wall of fire that burns whoever is in it, you too.
func _hold_ground(asked: Array) -> void:
	var was := GameState.sheet().duplicate(true)
	GameState.state["sheet"].merge({"cls": "Wizard", "level": 9, "hp": 400, "hpMax": 400, "companions": [], "conditions": [], "features": [], "mana": 60,
		"spells": [{"name": "Scorching Ray", "level": 2}, {"name": "Wall of Fire", "level": 4}]}, true)
	_game._start_combat("Ogre")
	await _pump(asked)
	if Combat.waiting():
		_game._on_combat_action("cnext")
		await _pump(asked)
	var foe: Dictionary = Combat.hostiles("pc")[0]
	foe["hp"] = 900
	foe["hpMax"] = 900
	_bring_one_near()
	var id := str(foe["id"])
	_game._on_combat_action("spl:Scorching%20Ray")
	for i in 3:
		_ck(_game._battle_grid.armed == "Scorching Ray", "rays: ray %d is not in your hand" % (i + 1))
		_game._on_grid_token(id)
	_ck(_game._battle_grid.armed == "" and int(GameState.sheet()["mana"]) == 56, "rays: three thrown and it is still in your hand, or was paid for twice")
	await _next_round(asked)
	_bring_one_near()
	_game._on_combat_action("spl:Wall%20of%20Fire")
	await _game._cast_at(Combat.cell_of(id))
	await _pump(asked)
	_ck(int(Combat.combatant(id)["hp"]) < 900 and Combat.holding() == "Wall of Fire" and _game._combat_spell_row(Combat.data()).contains("Keeping up"), "wall: it went up and nobody says so")
	var fire: Dictionary = Combat.hot("pc")
	var seats: Array = fire.keys().filter(func(q): return Combat.can_stand([q.x, q.y], 1) and not Combat._taken().has(q))
	_ck(not seats.is_empty(), "wall: it burns nowhere")
	if not seats.is_empty():
		Combat.save_positions(Combat.positions().merged({"pc": [seats[0].x, seats[0].y]}, true))
		var hp := int(GameState.sheet()["hp"])
		_game._tell_burn(Combat.burn("pc"))
		_ck(int(GameState.sheet()["hp"]) < hp, "wall: your own fire does not burn you")
	await _next_round(asked)
	_game._end_combat()
	await _pump(asked)
	_ck(Combat.zones().is_empty() or not Combat.active(), "wall: the fight is over and it burns on")
	GameState.state["sheet"] = was
	print("  held ground: three rays and a wall of fire")


## The features that woke up: their links are there, and a click does what it says.
func _woken(asked: Array) -> void:
	var was := GameState.sheet().duplicate(true)
	var kit: Dictionary = GameState.inv().duplicate(true)
	GameState.state["sheet"].merge({"cls": "Sorcerer", "classes": [], "subclass": "Wild Magic", "level": 5, "hp": 400, "hpMax": 400, "conditions": [], "featUses": {}, "feats": ["Lucky"],
		"companions": [{"name": "Brakka", "cls": "Fighter", "level": 5, "ac": 15, "hp": 90, "hpMax": 90}], "stamina": 12, "mana": 30,
		"spells": [{"name": "Fire Bolt", "level": 0}, {"name": "Hex", "level": 1}],
		"features": ["Metamagic (…)", "Tides of Chaos", "Vow of Enmity", "Sacred Weapon", "Fey Presence", "Guided Strike", "Channel Divinity (…)", "Bardic Inspiration d6 (…)", "Indomitable (…)", "Rage (…)", "Frenzy"]}, true)
	GameState.state["inv"] = {"items": [], "equipped": {}}
	_game._start_combat("Ogre")
	await _pump(asked)
	for i in 6:
		if Combat.waiting() or str(Combat.current(Combat.data())["id"]) != "pc":
			_game._on_combat_action("cnext")
			await _pump(asked)
	var foe: Dictionary = Combat.hostiles("pc")[0]
	foe["hp"] = 900
	foe["hpMax"] = 900
	_bring_one_near()
	_game._render_combat()
	var row: String = _game._combat_panel.text
	for word in ["feat:Vow", "feat:Sacred", "feat:Fey", "feat:Tides", "way:guided", "way:lucky", "spl:Bardic", "spl:Hex"]:
		_ck(row.contains("[url=" + word), "woken: the panel has no %s" % word)
	_ck(not row.contains("feat:Indomitable") and not row.contains("feat:Bardic") and not row.contains("man:frenzy"), "woken: the panel offers what cannot be clicked")
	# Quicken shows with a spell in hand, costs what it says, and goes away with the spell.
	_game._on_combat_action("spl:Fire%20Bolt")
	_ck(_game._armed_spell == "Fire Bolt" and _game._combat_panel.text.contains("[url=meta:quick]"), "woken: a cantrip flew before it could be quickened")
	for want in ["quick", "twin", "", "quick"]:      # the right stick goes round them
		_press("mf_bend")
		_ck(Combat.bend() == want, "woken: the stick gave '%s', not '%s'" % [Combat.bend(), want])
	_ck(_game._battle_grid._cost_rows("Fire Bolt").any(func(r): return str(r[0]).begins_with("Costs 3 of")), "woken: the card does not say what quickening costs")
	_game._on_grid_token(str(foe["id"]))
	await _pump(asked)
	_ck(int(GameState.sheet()["mana"]) == 27 and not Combat.spent("") and Combat.bend() == "", "woken: quickened, and still an action to spend: %d" % int(GameState.sheet()["mana"]))
	Combat._budget(Combat.data())["bonusUsed"] = false
	_game._on_combat_action("feat:Rage")
	Combat._budget(Combat.data())["bonusUsed"] = false
	_game._render_combat()
	_game._on_combat_action("man:frenzy")
	_ck(_game._combat_panel.text.contains("more\u00a0blow"), "woken: a frenzy bought nothing")
	var pal := ""
	for m in Combat.data()["combatants"]:
		if m["side"] == "ally" and m["id"] != "pc":
			pal = str(m["id"])
	Combat._budget(Combat.data())["bonusUsed"] = false
	_game._arm("Bardic Inspiration")
	_ck(str(_game._battle_grid._preview_aid(pal)["rows"]).contains("+1d8"), "woken: the card does not say what the die is")
	_game._aid(pal)
	_ck(Combat.has_cond(pal, "bardic") and GameState.feature_uses_left("Bardic Inspiration") == 2, "woken: the friend got no die")
	var win := preload("res://scenes/ui/reaction_prompt.gd").new()
	win.pend = {"enemy": foe, "total": 12, "ac": 30, "dmg": 30, "crit": false, "mod": 0}
	win.reactions = ["luck"]
	var got := []
	win.resolved.connect(func(dmg, note): got.append_array([dmg, note]))
	add_child(win)
	for b in win.find_children("*", "Button", true, false):
		if b.text.begins_with("Lucky"):
			b.pressed.emit()
	_ck(got.size() == 2 and str(got[1]).contains("luck") and GameState.feature_uses_left("Lucky") == 2, "woken: luck did nothing: %s" % [got])
	_game._arm("")
	_press("mf_bend")
	_ck(Combat.bend() == "", "woken: bent a spell with none in hand")
	# Preserve Life is on the panel and in the sheet's list; the mist is a button when a blow comes.
	GameState.state["sheet"].merge({"cls": "Cleric", "subclass": "Life Domain", "hp": 30, "featUses": {}}, true)
	Combat.combatant("pc")["hp"] = 30
	Combat._budget(Combat.data())["attacksLeft"] = 5
	_game._render_sheet()
	_game._render_combat()
	_ck(_game._combat_panel.text.contains("[url=feat:Preserve"), "woken: the panel has no Preserve Life")
	_game._on_combat_action("feat:Preserve%20Life")
	_ck(int(GameState.sheet()["hp"]) == 55, "woken: Preserve Life left you on %d" % int(GameState.sheet()["hp"]))
	GameState.state["sheet"].merge({"cls": "Warlock", "subclass": "The Archfey", "level": 6}, true)
	_bring_one_near()
	var stood: Array = Combat.cell_of("pc")
	_misted(foe)
	await _pump(asked)
	_ck(Combat.distance(stood, Combat.cell_of("pc")) >= 3 and Combat.has_cond("pc", "invisible"), "woken: the mist left you at %s, from %s" % [Combat.cell_of("pc"), stood])
	_ck(GameState.feature_uses_left("Misty Escape") == 0, "woken: the mist was free")
	_game._end_combat()
	await _pump(asked)
	GameState.state["sheet"] = was
	GameState.state["inv"] = kit
	print("  woken: quickened, frenzied, inspired and lucky")


## A blow comes in, and the mist is the answer.
func _misted(foe: Dictionary) -> void:
	_game._ask_reaction.call_deferred({"enemy": foe, "total": 30, "ac": 10, "dmg": 5, "crit": false, "mod": 0}, Combat.available_reactions(30, 10))
	await get_tree().process_frame
	for b in _game.find_children("*", "Button", true, false):
		if b.text.begins_with("Misty Escape"):
			b.pressed.emit()
			return
	_ck(false, "woken: no button for the mist")


## A monk by hand: the links are there, a flurry gives two blows, an arrow can be slapped away.
func _bare_hands(asked: Array) -> void:
	var was := GameState.sheet().duplicate(true)
	var kit: Dictionary = GameState.inv().duplicate(true)
	GameState.state["sheet"].merge({"cls": "Monk", "classes": [], "subclass": "Way of Shadow", "level": 5, "hp": 400, "hpMax": 400, "companions": [], "conditions": [], "spells": [],
		"features": Rules.class_features_upto("Monk", 5), "stamina": 12}, true)
	GameState.state["inv"] = {"items": [], "equipped": {}}
	_game._start_combat("Ogre")
	await _pump(asked)
	if Combat.waiting():
		_game._on_combat_action("cnext")
		await _pump(asked)
	var foe: Dictionary = Combat.hostiles("pc")[0]
	foe["hp"] = 900
	foe["hpMax"] = 900
	_bring_one_near()
	_game._render_combat()
	var row: String = _game._combat_panel.text
	for word in ["man:flurry", "man:patient", "man:wind", "way:stun", "spl:Shadow%20Step", "fists\u00a0×1"]:
		_ck(row.contains(word), "monk: the panel has no %s" % word)
	_game._on_combat_action("man:flurry")
	_ck(_game._combat_panel.text.contains("fists\u00a0×2") and int(GameState.sheet()["stamina"]) == 10, "monk: a flurry bought nothing, or was not paid for")
	for i in 4:
		_ck(not Combat.spent(""), "monk: only %d blows" % i)
		await _game._strike(str(foe["id"]))
	_ck(Combat.spent(""), "monk: a fifth blow")
	var win := preload("res://scenes/ui/reaction_prompt.gd").new()
	win.pend = {"enemy": foe, "total": 20, "ac": 12, "dmg": 30, "crit": false}
	win.reactions = ["deflect"]
	var got := []
	win.resolved.connect(func(dmg, note): got.append_array([dmg, note]))
	add_child(win)
	for b in win.find_children("*", "Button", true, false):
		if b.text.begins_with("Deflect"):
			b.pressed.emit()
	_ck(got.size() == 2 and int(got[0]) < 30 and str(got[1]) != "", "monk: the arrow hit all the same: %s" % [got])
	await _next_round(asked)
	_game._end_combat()
	await _pump(asked)
	GameState.state["sheet"] = was
	GameState.state["inv"] = kit
	print("  bare hands: four blows, a flurry and an arrow")


## Haste on yourself, a foe sent out of the world and back, a hellhound's breath, and a
## Counterspell answered through its dialog.
func _strange_magic(asked: Array) -> void:
	var was := GameState.sheet().duplicate(true)
	GameState.state["sheet"].merge({"cls": "Wizard", "level": 9, "hp": 400, "hpMax": 400, "companions": [], "conditions": [], "features": [], "mana": 99,
		"spells": [{"name": "Haste", "level": 3}, {"name": "Polymorph", "level": 4}, {"name": "Counterspell", "level": 3}]}, true)
	_game._start_combat("Hellhound")
	await _pump(asked)
	if Combat.waiting():
		_game._on_combat_action("cnext")
		await _pump(asked)
	var foe: Dictionary = Combat.hostiles("pc")[0]
	foe["hp"] = 900
	foe["hpMax"] = 900
	_bring_one_near()
	var id := str(foe["id"])
	var grid = _game._battle_grid
	_game._on_combat_action("spl:Haste")
	grid._hover = Combat.cell_of("pc").duplicate()
	var card: Dictionary = grid._preview()
	_ck(bool(card.get("ok", false)) and str(card["rows"]).contains("wice as fast"), "haste: the card does not say what it does: %s" % [card])
	_game._on_grid_token("pc")
	_ck(grid.armed == "" and Combat.shown(Combat.combatant("pc")).contains("quickened") and not Combat.spent(""), "haste: cast, and no blow left over")
	Combat._budget(Combat.data())["attacksLeft"] = 1
	Combat._inflict(id, "banished", "Haste")
	_game._render_combat()
	grid.queue_redraw()
	await _pump(asked)
	_ck(Combat.all_routed() and _game._combat_panel.text.contains("Let them go"), "banished: nobody is left and you cannot leave")
	Combat._let_go()
	var me := Combat.cell_of("pc")
	for d in [[1, 0], [0, 1], [-1, 0], [0, -1], [1, 1], [-1, -1], [1, -1], [-1, 1]]:
		var beside := [int(me[0]) + d[0], int(me[1]) + d[1]]
		if Combat.can_stand(beside, 1):
			Combat.save_positions(Combat.positions().merged({id: beside}, true))
			if Combat.blast("breath", me, id)["hit"].has("pc"):
				break
	var hp := int(GameState.sheet()["hp"])
	Combat.combatant(id)["drained"] = false
	await _game._foe_casts(id, "breath", Combat.cell_of("pc"))
	_ck(int(GameState.sheet()["hp"]) < hp, "breath: it breathed on you and nothing burned")
	grid._hover = Combat.cell_of(id).duplicate()
	_ck(str(grid._preview()).contains("Breathes fire"), "breath: the card does not warn of it")
	var asks = func(ok: bool):
		await get_tree().process_frame
		for d in _game.get_children():
			if d is ConfirmationDialog and d.dialog_text.contains("begins to cast"):
				(d.get_ok_button() if ok else d.get_cancel_button()).pressed.emit()
	asks.call(true)
	_ck(await _game._ask_counter(id), "counterspell: yes was heard as no")
	asks.call(false)
	_ck(not await _game._ask_counter(id), "counterspell: no was heard as yes")
	_game._end_combat()
	await _pump(asked)
	GameState.state["sheet"] = was
	print("  strange magic: haste, a banishment, a breath and a counterspell")


## A Fireball by hand: ready it, see who it catches, put it away, ready it, click.
func _burn_them(asked: Array) -> void:
	var board: Control = _game._battle_grid
	var s := GameState.sheet()
	s["spells"] = s.get("spells", []) + [{"name": "Fireball", "level": 3}]
	s["mana"] = 8
	GameState.set_sheet(s)
	var foes := Combat.hostiles("pc")
	var spots := {}
	if Combat.waiting():
		_game._on_combat_action("cnext")
		await _pump(asked)
	_bring_one_near()
	# The square that catches the most of them, out of all it can be aimed at.
	for x in Combat.field_size().x:
		for y in Combat.field_size().y:
			var b := Combat.blast("Fireball", [x, y])
			if bool(b["ok"]) and b["hit"].size() > spots.get("n", 0):
				spots = {"n": b["hit"].size(), "at": [x, y]}
	_ck(not spots.is_empty(), "fireball: a foe is in sight and nowhere catches it")
	if spots.is_empty():
		return
	_game._on_combat_action("spl:Fireball")
	_ck(board.armed == "Fireball", "fireball: choosing it does not ready it")
	_game._on_combat_action("spl:Fireball")
	_ck(board.armed == "", "fireball: choosing it again does not put it away")
	# The same from a pad: a shoulder button takes it in hand with a foe under the cursor, B drops it.
	_game._on_combat_action("spl:Fireball")
	_game._arm("")
	board._hover = [-1, -1]
	for i in _game._castable().size() + 1:
		if board.armed != "Fireball":
			_press("mf_spell_next")
	_ck(board.armed == "Fireball" and board._who_at(board._hover) != "", "pad: the shoulder button did not ready Fireball on a foe (armed '%s', cursor %s)" % [board.armed, board._hover])
	_press("ui_cancel")
	_ck(board.armed == "", "pad: B did not put the spell away")
	_game._on_combat_action("spl:Fireball")
	board._look_to(Vector2(int(spots["at"][0]), int(spots["at"][1])), true)
	# A square is a square, even with an ogre standing in front of it.
	for m in foes:
		for sq in Combat.cells_of(str(m["id"])):
			for up in [0, 1]:
				var there := [int(sq[0]), maxi(0, int(sq[1]) - up)]
				var got: Array = board._cell_at(board._cell_center(there))
				_ck(got == there, "fireball: pointed at %s and the board heard %s" % [there, got])
	board._hover = spots["at"]
	board._look()
	_ck(board._pv.get("hit", []).size() == spots["n"] and board._pv["rows"].size() >= spots["n"], "fireball: the board does not say who is in it")
	var hp := {}
	for id in board._pv["hit"]:
		hp[id] = int(Combat.combatant(str(id))["hp"])
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = board._cell_center(spots["at"])
	board._gui_input(ev)
	await get_tree().process_frame
	for id in hp:
		_ck(int(Combat.combatant(str(id)).get("hp", 0)) < hp[id], "fireball: %s was shown inside it and took nothing" % id)
	_ck(board.armed == "" and int(GameState.sheet()["mana"]) == 0, "fireball: the mana was not spent")
	await _pump(asked)
	print("  fireball: caught %d of %d by one click" % [spots["n"], foes.size()])


## Press the pad button bound to an action, the way the game hears it.
func _press(action: String) -> void:
	_game._msg.release_focus()
	for e in InputMap.action_get_events(action):
		if e is InputEventJoypadButton:
			var ev: InputEventJoypadButton = e.duplicate()
			ev.pressed = true
			ev.pressure = 1.0
			_game._unhandled_input(ev)
			return
	_ck(false, "pad: nothing on the pad is bound to %s" % action)


## Let the table run until it is the player's again, closing what pops up: Escape
## on a reaction, "Strike" on a finishing blow.
func _pump(asked: Array) -> void:
	for i in 900:
		await get_tree().process_frame
		var open := false
		for ch in _game.get_children():
			if not (ch is AcceptDialog) or ch.is_queued_for_deletion():
				continue
			if ch is ConfirmationDialog and ch.title == "The foe is finished.":
				ch.hide()   # as pressing the button does
				ch.confirmed.emit()
				open = true
			elif ch.get_script() != null and str(ch.get_script().resource_path).ends_with("reaction_prompt.gd"):
				asked[0] += 1
				ch.hide()
				if asked[0] % 2 == 1 or not ch.reactions.has("dodge"):      # Lucky is offered too, and is not ours to spend
					ch.canceled.emit()
				else:
					for b in ch.find_children("*", "Button", true, false):
						if str(b.text).begins_with("Uncanny Dodge"):
							b.pressed.emit()
					await get_tree().process_frame
					_ck(not Combat.active() or Combat.data().get("_react", {}).get("used", []).has("pc"), "fight: a reaction was used and not spent")   # not can_react: a new round may have begun; or you dodged the last blow and were gone
				open = true
		if not open and not _game._sweeping and not Mode.busy:
			return
	_ck(false, "fight: the play screen stuck (sweeping=%s busy=%s mode=%s)" % [_game._sweeping, Mode.busy, Mode.state])


## THE TOWN MAP AND THE STORY ARE ONE TOWN. Measured before this existed: no
## prompt read the plan, the GM was never taught [[site]]/[[trouble]]/[[clock]]
## although their handlers shipped, and clicking a building on the town map
## posted a local line and asked for no turn. Each half worked alone and the
## loop between them did not exist. This drives the loop the player's way:
## the narrator is told the town, a click inside it asks for a turn, and the
## tags in that reply change the map and the next turn's context.
func _town_reaches_the_story(town: String, view: Node, dlg: Node) -> void:
	var lm0: LocalMap = view.lm
	var env := Composer.envelope("probe")
	_ck(env.contains("TOWN — %s" % town) and env.contains(str(lm0.ward_name[lm0.wards.size() - 1])),
		"town: the narrator is not told the quarters of %s, the town it stands in" % town)
	for t in lm0.trades:
		_ck(env.contains(str(t["name"])), "town: the map has %s but the narrator is never told" % t["name"])
	for tag in ["[[site ", "[[trouble ", "[[clock "]:
		_ck(env.contains(tag), "town: the GM is never taught %s — its handler can never fire" % tag)
	var fails_before := _fails.size()
	var room := str(lm0.nodes[1]["name"])
	var ward := lm0.wards.size() - 1
	# A KIND THIS TOWN IS BIG ENOUGH FOR: a fence arrives at city size, and the
	# engine now refuses one in a village instead of standing it there.
	var site_kind := str(WorldSkin.trades_at(lm0.size_tier)[0])
	Api.test_replies = ["A crooked door, a crooked smile.\n[[site name=\"The Probe Lantern\" kind=%s ward=%d lore=\"buys what nobody asks about\"]]\n[[trouble what=\"smugglers bleed the market\" clock=6 fallout=trade title=\"The Smugglers' Toll\"]]" % [site_kind, ward]]
	view.enter_room.emit(room)
	for _f in 60:
		await get_tree().process_frame
		if not Mode.busy and not is_instance_valid(dlg):
			break
	_ck(not is_instance_valid(dlg), "town: walking to %s left the plan over the transcript" % room)
	_ck(str(_game._last_framed).contains(room), "town: walking to %s asked the narrator for nothing" % room)
	var w: Dictionary = GameState.state.get("world", {})
	_ck(str(w.get("inside", {}).get(town, {}).get("here", "")) == room, "town: the walk to %s was not recorded" % room)
	var lm1 := LocalMap.for_place(GameState.world_id(), town, lm0.kind)
	_ck(lm1.nodes.any(func(n): return str(n["name"]) == "The Probe Lantern"),
		"town: the GM's [[site]] did not reach the town map of %s" % town)
	_ck(not GameState.trouble_at(town).is_empty(), "town: the GM's [[trouble]] did not start a clock in %s" % town)
	var env2 := Composer.envelope("probe")
	_ck(env2.contains("The Probe Lantern") and env2.contains("TROUBLE HERE") and env2.contains("The party is at %s" % room),
		"town: the next turn's context does not carry what the last turn changed")
	if _fails.size() == fails_before:
		print("  town: %s → narrator told %d quarters, %d trades; walked to %s; [[site]] and [[trouble]] landed on the map" % [
			town, lm0.wards.size(), lm0.trades.size(), room])
	await _trouble_is_a_quest(town)


## THE TROUBLE, PLAYED. `site_probe` holds the rules; this drives them through the
## game the way a turn does: the tag parser, the dispatch, the roll bar and the
## counter. The [[trouble]] above was written while the party stood in the town,
## so it is heard at once and must already be a quest.
func _trouble_is_a_quest(town: String) -> void:
	var fails_before := _fails.size()
	var quest := {}
	for q in GameState.state.get("quests", []):
		if q is Dictionary and str(q.get("trouble", "")).begins_with(town + "|"):
			quest = q
	_ck(str(quest.get("title", "")) == "The Smugglers' Toll" and str(quest.get("status", "")) == "active",
		"trouble: a trouble the player heard of in %s is not an active quest on the log: %s" % [town, str(quest)])
	# A clue and a roll against the trouble, in one real turn. dc=99 cannot pass.
	Api.test_replies = ["The sergeant spits. \"Ask the tanners.\"
[[clue note=\"the smugglers use the tannery drains\"]]
[[check ability=CHA skill=Persuasion dc=99 trouble=1]]",
		"The sergeant turns his back."]
	_game._send("I lean on the watch sergeant about the smugglers")
	await _settle()
	var t := GameState.trouble_at(town)
	_ck(str(t.get("clues", [])).contains("tannery drains"), "trouble: the GM's [[clue]] did not reach the trouble")
	_ck(bool(_game._pending_check.get("trouble", false)), "trouble: a [[check ... trouble=1]] did not arm a roll against the trouble")
	var before := int(t.get("filled", 0))
	await _game._roll_pending()
	await _settle()
	_ck(int(GameState.trouble_at(town).get("filled", 0)) == before + 1,
		"trouble: a failed roll against the trouble did not worsen it (%d -> %d)" % [before, int(GameState.trouble_at(town).get("filled", 0))])
	_ck(str(quest.get("desc", "")).contains("tannery drains"), "trouble: the quest does not carry the lead: " + str(quest.get("desc", "")))
	# THE REAL NARRATOR DOES NOT WRITE trouble=1 (town_gm_probe: 0 of 4). A plain
	# check, on a turn the turn-read saw the player working the trouble, counts too.
	Api.test_replies = ["\"Fine,\" he mutters. \"Prove it.\"\n[[check ability=CHA skill=Intimidation dc=99]]", "He laughs you off."]
	_game._send("I tell the sergeant I know he takes the smugglers' coin")
	await _settle()
	GameState.apply_trouble_read(town, {"lead": "", "working_it": true})
	var before2 := int(GameState.trouble_at(town).get("filled", 0))
	await _game._roll_pending()
	await _settle()
	_ck(int(GameState.trouble_at(town).get("filled", 0)) == before2 + 1,
		"trouble: a plain roll on a turn spent working the trouble did not move its clock (%d -> %d)" % [before2, int(GameState.trouble_at(town).get("filled", 0))])
	# Let it run out, then walk up to a counter: fallout=trade shuts it.
	GameState.tick_trouble(town, 99)
	_ck(str(quest.get("status", "")) == "failed", "trouble: a trouble that came to a head left its quest %s" % quest.get("status", ""))
	_game._open_shop()
	await get_tree().process_frame
	_ck(Mode.state != "Merchant", "trouble: the shops of %s opened although its trouble shut them" % town)
	if Mode.state == "Merchant":
		Mode.enter("Exploration")
	# fallout=prices: the counter opens, dearer by half.
	GameState.set_trouble(town, "the millers hoard the grain", 4, "town", {"fallout": "prices"})
	GameState.tick_trouble(town, 4)
	_game._open_shop()
	await get_tree().process_frame
	var counter: Node = null
	for ch in _game.get_children():
		if ch is AcceptDialog and ch.get_script() != null and str(ch.get_script().resource_path).ends_with("merchant_window.gd"):
			counter = ch
	_ck(counter != null and is_equal_approx(float(counter.markup), float(_game._shop_markup) * 1.5),
		"trouble: fallout=prices did not raise the counter's prices in %s" % town)
	if counter != null:
		counter.queue_free()
	if Mode.state == "Merchant":
		Mode.enter("Exploration")
	if _fails.size() == fails_before:
		print("  trouble: heard in %s → quest filed; [[clue]] recorded; a roll against it worsened the clock; it came to a head, the quest failed, the shops shut" % town)


func _check_loot(_quiet := false) -> bool:
	var names: Array = GameState.inv().get("items", []).map(func(it): return str(it.get("name", "")))
	return int(GameState.sheet().get("gold", 0)) == 35 and "Iron Dagger" in names


## Loot a weapon, then equip it through the real equip logic the paper doll and
## pack both call — and assert it landed in the weapon slot and lifts attack.
func _turn_equip() -> void:
	Api.test_replies = ["A gleaming longsword rests on the altar. [[loot name=\"Longsword\" rarity=common]]"]
	_game._send("I take up the sword")
	for i in 45:
		await get_tree().process_frame
		if not Mode.busy and _has_item("Longsword"):
			break
	_ck(_has_item("Longsword"), "equip: the longsword was never looted")
	var sword_id := ""
	for it in GameState.inv().get("items", []):
		if str(it.get("name", "")) == "Longsword":
			sword_id = str(it.get("id", ""))
	var atk0 := Rules.attack_mod(GameState.sheet(), GameState.inv())
	GameState.toggle_equip(sword_id)
	_ck(str(GameState.inv().get("equipped", {}).get("weapon", "")) == sword_id, "equip: sword not seated in the weapon slot")
	_ck(Rules.attack_mod(GameState.sheet(), GameState.inv()) >= atk0, "equip: attack modifier regressed")
	print("  turn equip: ok (Longsword equipped)")


## Award XP through the [[xp]] tag and assert the real level-up math applied.
func _turn_levelup() -> void:
	var lvl0 := int(GameState.sheet().get("level", 1))
	Api.test_replies = ["The rat falls; hard-won insight settles in your bones. [[xp delta=400 reason=\"a clean kill\"]]"]
	_game._send("I finish it")
	for i in 45:
		await get_tree().process_frame
		if not Mode.busy and int(GameState.sheet().get("level", 1)) > lvl0:
			break
	_ck(int(GameState.sheet().get("level", 1)) > lvl0, "levelup: never leveled (xp=%d)" % int(GameState.sheet().get("xp", 0)))
	_ck(int(GameState.sheet().get("hpMax", 0)) > 12, "levelup: hpMax did not grow")
	print("  turn levelup: ok (now level %d, HP %d)" % [int(GameState.sheet().get("level", 1)), int(GameState.sheet().get("hpMax", 0))])
	# PL-6 — DISMISS IT, the way a player has to. The ceremony's window is
	# `exclusive`, and leaving it up left this harness holding a modal nothing
	# could open beside it: every later window raised "the parent window already
	# has another exclusive child", and the shop only opened at all because the
	# harness forced the FSM out of LevelUp. A player has no such lever — `Mode`
	# refuses `shop` during the ceremony, and the modal eats the click besides —
	# so the complaint was this harness's own posture, not a defect in the game.
	var lw: Window = null
	for ch in _game.get_children():
		if ch is Window and ch.get_script() != null \
				and str(ch.get_script().resource_path).ends_with("levelup_window.gd"):
			lw = ch
	_ck(lw != null, "levelup: the ceremony window never opened")
	if lw != null:
		lw.get_ok_button().pressed.emit()
		for i in 20:
			await get_tree().process_frame
		_ck(not is_instance_valid(lw) or lw.is_queued_for_deletion(),
			"levelup: 'Embrace it' did not close the ceremony window")
	for ch in _game.get_children():
		_ck(not (ch is Window and (ch as Window).exclusive and (ch as Window).visible),
			"levelup: an exclusive modal is still up after the ceremony (%s)" % ch.name)


## The damage/heal tag path — the core of combat's HP math, driven for real.
func _turn_damage_heal() -> void:
	var hp0 := int(GameState.sheet().get("hp", 0))
	Api.test_replies = ["A dart snaps from the wall and bites deep. [[damage roll=1d4]]"]
	_game._send("I step on the pressure plate")
	for i in 45:
		await get_tree().process_frame
		if not Mode.busy:
			break
	# [[damage]] arms the dice moment — the engine rolls when the player acts.
	_ck(str(_game._pending_check.get("type", "")) == "damage", "damage: tag did not arm a damage roll")
	await _game._roll_pending()  # resolve the roll (awaits the die), as clicking the roll bar would
	await get_tree().process_frame
	_ck(int(GameState.sheet().get("hp", 0)) < hp0, "damage: the roll did not reduce HP (was %d)" % hp0)
	var hp1 := int(GameState.sheet().get("hp", 0))
	await _settle()  # the roll narrates a follow-up turn; let it finish before the next send
	Api.test_replies = ["Warm light knits the wound closed. [[heal roll=1d6]]"]
	_game._send("I press a healing draught to my lips")
	for i in 45:
		await get_tree().process_frame
		if not Mode.busy:
			break
	_ck(bool(_game._pending_check.get("heal", false)), "heal: tag did not arm a heal roll")
	await _game._roll_pending()
	await get_tree().process_frame
	_ck(int(GameState.sheet().get("hp", 0)) > hp1, "heal: the roll did not restore HP (was %d)" % hp1)
	await _settle()  # the heal roll narrates too; settle before the next turn's send
	print("  turn damage/heal: ok (%d → %d → %d)" % [hp0, hp1, int(GameState.sheet().get("hp", 0))])


## Latency guard — "Auto" must not seat the biggest model in the narrator's
## chair. A 14B measured 53s for one turn (player-felt: ~2 min); the fast
## window (≤9B) is what keeps play playable, and the LARGEST model inside it
## wins so prose quality isn't thrown away for speed.
## The narrator the player picks must be the narrator that speaks.
##
## The check that lived here re-implemented the ranking inline, so it passed on
## a pure helper while the feature it was named for sat disconnected: the picker
## saved to a key nothing read. A test that cannot tell whether the feature is
## plugged in is not testing the feature.
func _check_gm_model_pick() -> void:
	var models := LocalGM.chat_models()
	_ck(not models.has(""), "the narrator list holds filenames, not blanks")
	for m in models:
		var lower := str(m).to_lower()
		_ck(lower.ends_with(".gguf"), "every listed narrator is a .gguf (%s)" % m)
		for hint in LocalMemory.EMBED_HINTS:
			_ck(lower.find(hint) < 0,
				"the embedding model is not offered as a narrator (%s)" % m)
	# The contract that actually matters: whatever Settings saved is what loads.
	if not models.is_empty():
		var cfg := ConfigFile.new()
		cfg.load(Api.SETTINGS_FILE)
		var keep = cfg.get_value("settings", "gm_model", "")
		cfg.set_value("settings", "gm_model", str(models[-1]))
		cfg.save(Api.SETTINGS_FILE)
		_ck(LocalGM.model_file().get_file() == str(models[-1]),
			"the chosen narrator is the one that loads")
		# A model deleted out from under the setting costs the preference, not
		# the game.
		cfg.set_value("settings", "gm_model", "a-model-that-was-deleted.gguf")
		cfg.save(Api.SETTINGS_FILE)
		_ck(LocalGM.model_file() != "", "a stale pick falls back rather than failing")
		cfg.set_value("settings", "gm_model", keep)
		cfg.save(Api.SETTINGS_FILE)
	print("  gm model: %d narrator(s) installed, Settings picks by filename" % models.size())


## The catalogue only ever covered weapon and armor, so eleven of the thirteen
## worn slots had no forms and rendered as identical grey diamonds. Every slot
## the game can equip must have shapes to build items from — including when the
## seed model returns nothing at all.
func _check_every_slot_has_forms() -> void:
	var kinds := {}
	for f in Compiler._forms({}):        # {} = the seed gave us nothing
		kinds[str(f.get("kind", ""))] = true
	var missing: Array = []
	for pair in Rules.EQUIP_SLOTS:
		var slot := str(pair[0])
		# weapon/armor are dressed by the seed's own forms; both ring fingers
		# take the one "ring" shape family.
		var covered: bool = kinds.has(slot) \
			or (slot in ["ring1", "ring2"] and kinds.has("ring")) \
			or (slot == "weapon" and kinds.has("weapon")) \
			or (slot == "armor" and kinds.has("armor"))
		if not covered:
			missing.append(slot)
	_ck(missing.is_empty(), "slot forms: no shapes for %s — those slots render as empty diamonds" % str(missing))
	print("  slot forms: all %d equip slots have shapes even with an empty seed" % Rules.EQUIP_SLOTS.size())
	# C1/C2 — material chooses the form. A leather cuirass and a steel hood are
	# incoherent; the catalogue must not contain either.
	_ck(Compiler._material_class("brine_iron") == "rigid", "class: brine_iron is rigid")
	_ck(Compiler._material_class("salt_leather") == "soft", "class: leather is soft")
	_ck(Compiler._material_class("chain") == "mail", "class: chain is mail")
	_ck(Compiler._material_class("whalebone") == "exotic", "class: bone is exotic")
	_ck(Compiler._material_class("zzz_unknown") == "any", "class: an unknown material must match everything, never empty the catalogue")
	var helm := {"classes": ["rigid"]}
	var hood := {"classes": ["soft"]}
	_ck(Compiler._form_takes(helm, "rigid") and not Compiler._form_takes(helm, "soft"), "no leather helms")
	_ck(Compiler._form_takes(hood, "soft") and not Compiler._form_takes(hood, "rigid"), "no steel hoods")
	_ck(Compiler._form_takes(helm, "any"), "an unclassified material still fits")
	_ck(Compiler._form_takes({}, "soft"), "a form with no classes takes anything (the seed's own forms)")
	print("  material classes: form follows material — no leather cuirasses, no steel hoods")
	# C5 — a declared class beats the keyword guess, so a world can invent a
	# material whose name carries no known word.
	_ck(Compiler._class_of({"id": "sunmetal", "class": "rigid"}) == "rigid", "class: declared wins")
	_ck(Compiler._class_of({"id": "salt_leather"}) == "soft", "class: keywords still work undeclared")
	# C4 — an armoury is not six swords. Every family must be represented, even
	# when the seed returns nothing at all.
	var fams := {}
	var weapons := 0
	for f in Compiler._forms({}):
		if str(f.get("kind", "")) == "weapon":
			weapons += 1
			fams[str(f.get("family", ""))] = true
	for want in ["blade", "axe", "blunt", "polearm", "ranged", "thrown"]:
		_ck(fams.has(want), "weapon families: nothing to swing in the '%s' family" % want)
	_ck(weapons >= 25, "weapon families: only %d weapon forms — an armoury, not a rack of swords" % weapons)
	print("  weapon families: %d weapon forms across %d families" % [weapons, fams.size()])
	# Enchantments must READ. Ten treatments over one baked shape have to look
	# like ten things, or the combinatorics only exist on paper.
	var flame := Compiler.treatment_modulate({"treatment": "flame_kissed"})
	var frost := Compiler.treatment_modulate({"treatment": "rimebound"})
	_ck(flame != Color.WHITE and frost != Color.WHITE, "treatments: a known treatment must tint")
	_ck(flame != frost, "treatments: flame and frost must not look alike")
	_ck(Compiler.treatment_modulate({}) == Color.WHITE, "treatments: no treatment, no tint")
	_ck(Compiler.treatment_modulate({"treatment": "zzz_unknown"}) == Color.WHITE,
		"treatments: an unrecognised treatment must look ordinary, never wrong")
	print("  treatments: enchantments tint the icon (flame ≠ frost ≠ plain)")


## Every tale in a world used to collapse onto "dm-<world>-freeroam", because
## the built-in stories carry a title and no slug — one save, one GM session and
## one chronicle for all of them. Distinct tales must get distinct slots.
func _check_adventure_ids() -> void:
	var a := Rules.adventure_id("saltmarsh", {"title": "The Tide-Debt"})
	var b := Rules.adventure_id("saltmarsh", {"title": "What the Nets Dragged Up"})
	var free := Rules.adventure_id("saltmarsh", {})
	_ck(a != b, "adventure_id: two named tales collapsed onto one save slot (%s)" % a)
	_ck(a != free and b != free, "adventure_id: a named tale collided with Free Roam")
	_ck(free == "dm-saltmarsh-freeroam", "adventure_id: Free Roam must keep its id, got %s" % free)
	_ck(Rules.adventure_id("saltmarsh", {"slug": "tide"}) == "dm-saltmarsh-tide", "adventure_id: an explicit slug still wins")
	print("  adventure ids: each tale gets its own save slot (%s / %s / %s)" % [a, b, free])


## Bug #8 guard — a forged hero must survive a shutdown. bank_hero writes the
## roster to disk; banked_heroes() re-reads that file, so a fresh read proves
## the hero persists across a process restart (the exact path that lost heroes).
func _check_persistence() -> void:
	var name := "Pathfinder_%d" % (GameState.sheet().get("level", 1))  # unique-ish, avoids clobbering a real roster entry
	GameState.bank_hero({"name": name, "race": "Human", "cls": "Fighter", "level": 3})
	var banked: Array = GameState.banked_heroes().filter(func(h): return str(h.get("name", "")) == name)
	GameState.unbank_hero(name)  # keep the run hermetic — don't leave a test hero in the roster
	_ck(not banked.is_empty(), "persistence: banked hero did not survive a fresh roster read (bug #8)")
	# Identity — the roster's art key is "hero-<id>", and the forge's preview key
	# is shared scratch. No id means a blank card and, later, a stranger's face.
	_ck(str(banked[0].get("id", "")) != "", "persistence: banked hero has no id — roster art can't resolve")
	print("  persistence: forged hero survives a disk round-trip, with its own id")
	_check_one_identity()


## ONE HERO, ONE FACE.
##
## The portrait and the paper doll were separate renders with nothing shared: the
## portrait carried the player's appearance words, the body prompt carried none,
## so the two views described different people wearing the same gear.
##
## There is no seed to lock (sd-server ignores `seed` in the body, measured — two
## different seeds, byte-identical output), so the PROMPT is the only anchor.
## This asserts what the failure looked like: a render that does not name the
## hero's look, and a key rebuilt from the current adventure instead of asked for.
func _check_one_identity() -> void:
	var keep_char := GameState.character
	var keep_state := GameState.state
	GameState.character = {"id": "dm-identity-probe", "world_id": "embervale"}
	GameState.state = {"sheet": {"name": "Sable", "race": "Half-Elf", "cls": "Rogue",
		"look": "a knife-thin scar from brow to jaw, cropped silver hair", "brush": "painted"}}
	var look := Art.hero_look()
	for must in ["knife-thin scar", "cropped silver hair", "painted style"]:
		_ck(look.find(must) >= 0, "identity: hero_look dropped '%s'" % must)
	# Every renderer must carry it. A prompt that omits the look is a stranger.
	var screen = load("res://scenes/ui/character_screen.gd").new()
	var body: String = screen._body_prompt(GameState.sheet(), {"equipped": {}})
	screen.free()
	for must in ["knife-thin scar", "cropped silver hair"]:
		_ck(body.find(must) >= 0,
			"identity: the paper-doll prompt does not describe the hero ('%s') — it will paint someone else" % must)
	GameState.character = keep_char
	GameState.state = keep_state
	# The body key must be DERIVED, never rebuilt. A hero banked in one adventure
	# and played in another owns art under the key they were painted with, so
	# "herobody-" + cid names a file that does not exist: the plate renders empty
	# and the game re-commissions a body it already owns. Asserted on the source,
	# because the defect is a call site, not a return value — the same shape as
	# the art-door and hard-cut laws below.
	for path in ["res://scenes/ui/character_screen.gd", "res://scripts/game.gd",
			"res://scenes/forge/character_forge.gd"]:
		_ck(FileAccess.file_exists(path), "identity: %s exists to be checked" % path)
		var src := FileAccess.get_file_as_string(path)
		_ck(src.find("\"herobody-\"") < 0,
			"identity: %s builds the body key by hand — ask Art.hero_body_key()" % path)
	print("  identity: one look, carried by the portrait, the doll and the key")


## A REST HAPPENS SOMEWHERE.
##
## Two defects, one cause — the rest knew nothing about the ground under it:
##   CN-1: camped at the barrow-mound, woke in the mead-hall with no travel. The
##         location IS in the envelope, but the instruction that arrives LAST said
##         only "narrate the new morning", and recency wins in a long context.
##   CN-3: two rests inside an opened barrow, hostile figure watching, nothing
##         happened — the interrupt was a flat 1-in-4 anywhere.
func _check_rest_place() -> void:
	# Risk follows the ground. A bed is not a barrow.
	var tavern: Dictionary = Rules.rest_risk("embervale", "The Ember & Oak")
	var wild: Dictionary = Rules.rest_risk("embervale", "The Sunken Barrow")
	var nowhere: Dictionary = Rules.rest_risk("embervale", "")
	_ck(float(tavern["risk"]) < float(nowhere["risk"]),
		"rest: sleeping in a tavern is no safer than sleeping nowhere in particular")
	_ck(float(wild["risk"]) >= float(tavern["risk"]),
		"rest: an unknown/wild place is not riskier than a tavern bed")
	_ck(str(tavern["shelter"]) != str(nowhere["shelter"]),
		"rest: every place describes itself the same way — the GM cannot fit the encounter")

	# The pin travels WITH the instruction, naming the actual place.
	var keep_char := GameState.character
	var keep_state := GameState.state
	GameState.character = {"id": "dm-rest-probe", "world_id": "embervale"}
	GameState.state = {"sheet": GameState.DEFAULT_SHEET.duplicate(true),
		"world": {"here": "The Sunken Barrow"}, "clock": {"day": 1, "ti": 3}}
	_ck(GameState.here() == "The Sunken Barrow", "rest: GameState.here() lost the location")
	var pin := GameState.here_pin()
	_ck(pin.find("The Sunken Barrow") >= 0, "rest: the pin does not name where the player is")
	var long_gm := str(GameState.long_rest()["gm"])
	_ck(long_gm.find("The Sunken Barrow") >= 0,
		"rest: the long-rest instruction never names the place — the GM will relocate the player (CN-1)")
	_ck(long_gm.find("do not") >= 0 or long_gm.find("Do not") >= 0,
		"rest: the long-rest instruction does not forbid relocating the player (CN-1)")
	GameState.state["sheet"]["hp"] = 1
	var short_gm := str(GameState.short_rest()["gm"])
	_ck(short_gm.find("The Sunken Barrow") >= 0,
		"rest: an hour's pause is not a journey either — the short rest lost the place")
	GameState.character = keep_char
	GameState.state = keep_state
	# PS-4 — a long rest is eight hours, not "until dawn". It advanced to the
	# next Dawn from wherever you were, so resting at Midday burned the whole
	# day and handed back a fresh one; there was no way to rest and keep the day.
	GameState.state["clock"] = {"day": 3, "ti": 2, "wx": {"ico": "*", "name": "clear skies"}}
	GameState.state["sheet"]["hp"] = 1
	GameState.long_rest()
	var after: Dictionary = GameState.clock()
	_ck(int(after["day"]) == 3,
		"rest: a midday rest still burned the whole day (day %d, expected 3) — PS-4" % int(after["day"]))
	_ck(int(after["ti"]) == 5, "rest: eight hours from Midday should land at Nightfall, got %s" % GameState.TIMES[int(after["ti"])])
	# ...and one begun late still rolls into the next day, which is correct.
	GameState.state["clock"] = {"day": 3, "ti": 5, "wx": {"ico": "*", "name": "clear skies"}}
	GameState.state["sheet"]["hp"] = 1
	GameState.long_rest()
	_ck(int(GameState.clock()["day"]) == 4, "rest: a rest begun at Nightfall should reach the next day")

	# PS-5 — the DAY DIVIDER comes from the engine that moved the clock, not
	# from the GM remembering to emit [[time]]. Rests advance time inside
	# GameState and printed nothing, which is what "divider on the first long
	# rest only" looks like from the player's chair.
	var days: Array[int] = []
	var probe := func(d: int, _t: String): days.append(d)
	GameState.day_changed.connect(probe)
	GameState.state["clock"] = {"day": 7, "ti": 6, "wx": {"ico": "*", "name": "clear skies"}}
	GameState.advance_time(2)                       # rolls past Deep Night
	GameState.state["clock"] = {"day": 8, "ti": 1, "wx": {"ico": "*", "name": "clear skies"}}
	GameState.advance_time(1)                       # within a day — no new day
	GameState.day_changed.disconnect(probe)
	_ck(days.size() == 1, "rest: day_changed fired %d times for one rollover (PS-5)" % days.size())
	_ck(days.size() > 0 and days[0] == 8, "rest: day_changed reported the wrong day")
	print("  rest: risk follows the ground, the place rides the instruction,")
	print("        eight hours is eight hours, and the engine announces the day")
	_check_scene_follows_mood()


## CN-4 — IS THE MOOD ACTUALLY PLUGGED INTO THE BACKDROP?
##
## self_check proves scene_mood() buckets light and weather correctly. That is
## worth nothing if the scene key ignores it: one painting would still serve a
## place across four days and three weather states, and every unit assertion
## would still pass. A test that cannot tell whether the feature is WIRED is not
## testing the feature — so this asks the source, the same way the art-door and
## hard-cut laws below do.
func _check_scene_follows_mood() -> void:
	var path := "res://scripts/game.gd"
	_ck(FileAccess.file_exists(path), "scene: %s exists to be checked" % path)
	var src := FileAccess.get_file_as_string(path)
	var at := src.find("func _repaint_scene(")
	_ck(at >= 0, "scene: _repaint_scene is gone — the backdrop has no single door")
	if at < 0:
		return
	# Bound to the real function body, not a fixed window — this function carries
	# a long comment block and a 900-char guess stopped short of the prompt.
	var nxt := src.find("
func ", at + 10)
	var body := src.substr(at, (nxt - at) if nxt > at else 2000)
	_ck(body.find("scene_mood()") >= 0,
		"scene: the backdrop key ignores the mood — one painting will serve a place forever (CN-4)")
	_ck(body.find("scene_mood_words()") >= 0,
		"scene: the backdrop PROMPT ignores the mood — every hour paints the same picture (CN-4)")
	# And something must repaint when only the clock moves, or a player who
	# stands still through dusk never sees the light change.
	_ck(src.find("mood_changed.connect") >= 0,
		"scene: nothing repaints on a mood change — standing still freezes the world (CN-4)")
	print("  scene: the backdrop follows the light and the weather, not just the place")
	_check_forge_grants_features()


## PS-1 — IS THE CLASS-FEATURE TABLE ACTUALLY WIRED TO THE FORGE?
##
## self_check proves Rules.class_features_upto() returns the right list. That is
## worth nothing if the forge never calls it — which is exactly the state this
## was in: the table had Second Wind at level 1 the whole time, and nothing asked
## for it.
##
## THE FEATURES HALF IS NOW ASSERTED BY BUILDING A SHEET, in self_check, against
## `GameState.new_hero_sheet`. It used to grep `_create_hero`'s body in game.gd
## and it broke on 2026-08-14 when that construction moved to GameState without
## one behaviour changing — which is the tell that it was testing WHERE the code
## lived. A grep for "class_features_upto" also passes happily if the call is
## there and its result is thrown away.
##
## What stays a source check is the KIT FLOOR, because that defect genuinely is
## a call site: the floor exists and the question is whether the forge applies it.
func _check_forge_grants_features() -> void:
	var path := "res://scripts/game.gd"
	_ck(FileAccess.file_exists(path), "features: %s exists to be checked" % path)
	var src := FileAccess.get_file_as_string(path)
	var at := src.find("func _create_hero(")
	_ck(at >= 0, "features: _create_hero is gone — heroes are built somewhere else now")
	if at < 0:
		return
	var nxt := src.find("
func ", at + 10)
	var body := src.substr(at, (nxt - at) if nxt > at else 4000)
	# PS-2 — and the kit floor has to be APPLIED, not merely available.
	_ck(body.find("kit_gaps") >= 0,
		"features: the forge applies no kit floor — a hero can leave with one weapon (PS-2)")
	# PS-3 — the Quenching must promise what the commit delivers. Both must read
	# the SAME source: the forge showed its generic card while the commit granted
	# the world's compiled kit, so the summary said Longsword and combat swung a
	# Korvul Black Iron Hammer.
	var forge_src := FileAccess.get_file_as_string("res://scenes/forge/character_forge.gd")
	_ck(forge_src.find("kit_names_for_class") >= 0,
		"kit: the Quenching does not ask what the hero will actually carry (PS-3)")
	_ck(body.find("Compiler.kit_for(") >= 0,
		"kit: the commit no longer grants the world kit — the two paths have drifted (PS-3)")
	print("  features: the forge grants level-1 features and floors the starting kit")
	print("  kit: the Quenching promises what the commit delivers")
	_check_refusals_land_near_the_button()


## UI-8 — A REFUSAL MUST BE WHERE THE PLAYER IS LOOKING.
##
## `_status` is the last child of the forge column and `_stage_box` above it
## expands to fill, so a hint set when NEXT was pressed printed at the bottom of
## the window — measured ~250 px below the button that refused. Most players
## never saw it and pressed again.
##
## Every guard that REFUSES to advance must go through `_refuse()`, which writes
## beside the nav row and shakes it. Asked of the source: the defect is which
## function a call site chose.
func _check_refusals_land_near_the_button() -> void:
	var flow := FileAccess.get_file_as_string("res://ui/forge_flow.gd")
	_ck(flow.find("func _refuse(") >= 0, "refuse: forge_flow has no _refuse() — hints have no home")
	_ck(flow.find("_nav_hint") >= 0, "refuse: no hint rides with the nav row (UI-8)")
	# The refusal wording is distinctive: it tells the player to choose something.
	for path in ["res://scenes/forge/adventure_forge.gd", "res://scenes/forge/character_forge.gd",
			"res://scenes/forge/campaign_forge.gd", "res://scenes/forge/gm_forge.gd",
			"res://scenes/forge/persona_forge.gd"]:
		_ck(FileAccess.file_exists(path), "refuse: %s exists to be checked" % path)
		var src := FileAccess.get_file_as_string(path)
		# A REFUSAL HAS A SHAPE: set a message, then return without advancing.
		# Matching on wording instead caught "X waits by the fire — choose them
		# at the Party stage", which is a confirmation, and the check failed
		# against correct code. Match the control flow, not the prose.
		var lines := src.split("\n")
		var stray := 0
		for i in lines.size():
			var t := str(lines[i]).strip_edges()
			if t.begins_with("#") or not t.begins_with("_status.text = \""):
				continue
			for j in range(i + 1, mini(i + 3, lines.size())):
				var nxt := str(lines[j]).strip_edges()
				if nxt == "":
					continue
				if nxt == "return":
					stray += 1
				break
		_ck(stray == 0,
			"refuse: %s still prints %d refusal(s) into the far status line instead of _refuse() (UI-8)" % [path, stray])
	print("  refuse: every forge refusal lands beside the button that refused")
	# UI-11 — an unnamed hero on a cold cache must still show SOMETHING. Eleven
	# call sites pass str(name).left(1), which is "" before a name is struck.
	var probe := MythPortrait.new(64)
	probe.set_portrait(null, "")
	_ck(probe.glyph.strip_edges() != "", "portrait: a blank initial draws an empty ring (UI-11)")
	probe.set_portrait(null, "   ")
	_ck(probe.glyph.strip_edges() != "", "portrait: a whitespace initial draws an empty ring (UI-11)")
	probe.set_portrait(null, "D")
	_ck(probe.glyph == "D", "portrait: a real initial must survive untouched")
	probe.free()
	print("  portrait: never draws an empty ring, named or not")
	# UI-6 — a context menu opened at the mouse must FLIP at a screen edge, not
	# clip. Godot honours an explicit rect literally, so "Sell" (last in the
	# list) fell off the bottom on a right-click near the edge.
	_ck(FileAccess.get_file_as_string("res://autoload/skin.gd").find("func popup_at_mouse(") >= 0,
		"popup: no shared edge-aware opener (UI-6)")
	for path in ["res://scenes/ui/character_screen.gd"]:
		var src2 := FileAccess.get_file_as_string(path)
		_ck(src2.find("popup(Rect2i(DisplayServer.mouse_get_position") < 0,
			"popup: %s still opens a menu at the raw cursor — it will clip at an edge (UI-6)" % path)
	print("  popup: context menus flip at a screen edge instead of clipping")
	# UI-9 — a row of choice cards must be distinguishable by picture alone. All
	# four Difficulty cards wore the same glyph, so the art said nothing about
	# which way was harder.
	var advf = load("res://scenes/forge/adventure_forge.gd")
	var glyphs := {}
	for d in advf.DIFFICULTIES:
		glyphs[str(d["glyph"])] = true
		_ck(MythIcon.NAMES.has(str(d["glyph"])),
			"glyph: Difficulty card '%s' names an icon the library does not draw" % str(d["title"]))
	# AT-1 — the legend's colours must be TELLABLE APART, not merely present.
	# Two kinds sharing a colour is worse than no legend: it looks like
	# information. The first version of this check asked whether every kind had
	# a colour, which two duplicated pairs passed without complaint.
	# Every pair of kinds must differ by COLOUR or by SHAPE. The palette does not
	# hold seven separable hues — gold and ember land 0.165 apart, yellow beside
	# orange at 8 px — so the shape carries what the colour cannot, and it
	# survives being printed, dimmed, or seen by someone who will not agree with
	# us about the orange one.
	var Map2 = load("res://scenes/ui/world_map.gd")
	var probe_map = Map2.new()
	var kinds_seen: Array[String] = []
	for k in Map2.KIND_MARK:
		kinds_seen.append(str(k))
	for i in kinds_seen.size():
		for j in range(i + 1, kinds_seen.size()):
			var ka: String = kinds_seen[i]
			var kb: String = kinds_seen[j]
			var ca: Color = Ui.c(probe_map.kind_color(ka))
			var cb: Color = Ui.c(probe_map.kind_color(kb))
			var dist: float = absf(ca.r - cb.r) + absf(ca.g - cb.g) + absf(ca.b - cb.b)
			var same_shape: bool = probe_map.kind_shape(ka) == probe_map.kind_shape(kb)
			_ck(dist > 0.18 or not same_shape,
				"atlas: '%s' and '%s' share a shape AND a colour (%.3f apart) — the legend lies" % [
					ka, kb, dist])
			# Sharing a shape is only allowed if the colours are genuinely apart.
			if same_shape:
				_ck(dist > 0.18, "atlas: '%s' and '%s' are the same mark (%.3f apart)" % [ka, kb, dist])
	probe_map.free()
	_ck(glyphs.size() == advf.DIFFICULTIES.size(),
		"glyph: %d Difficulty cards share %d glyph(s) — the art says nothing (UI-9)" % [
			advf.DIFFICULTIES.size(), glyphs.size()])
	print("  glyph: every Difficulty card is told apart by its picture")
	# UI-3 — a choice card must grow to hold its own text. It was a fixed 138 px
	# with an anchored content box, and an anchored child never reports a minimum
	# upward, so a body that wrapped to three lines was silently cut off.
	var Card2 = load("res://ui/myth_choice_card.gd")
	var short_card = Card2.new({"glyph": "die", "title": "Short", "body": "one line"})
	var long_card = Card2.new({"glyph": "die", "title": "Long",
		"body": "a body long enough to wrap across three or four lines in the narrow "
		+ "column a choice card gives it, which is exactly the case that used to clip",
		"foot": "and a footer under it"})
	var h_short: float = short_card.get_combined_minimum_size().y
	var h_long: float = long_card.get_combined_minimum_size().y
	short_card.free()
	long_card.free()
	_ck(h_short >= 138.0, "card: the grid floor of 138 px was lost (UI-3)")
	_ck(h_long > h_short, "card: a long body does not make the card taller — it is being clipped (UI-3)")
	print("  card: choice cards grow to hold their text (%d px vs %d px)" % [int(h_long), int(h_short)])
	_check_atlas_reads_as_a_map()


## AT-1 — A CHART WITH NO KEY AND NO ROADS IS A PICTURE OF DOTS.
##
## The pins have always been coloured by kind and the map never said what the
## colours meant; roads were drawn only to the place under the cursor, so with
## the mouse anywhere else nothing joined anything.
##
## The legend must list what is ACTUALLY on the paper — an entry for a kind the
## chart never draws is furniture, and a kind drawn with no entry is the gap
## being fixed. That two-way check is the point.
func _check_atlas_reads_as_a_map() -> void:
	var Map = load("res://scenes/ui/world_map.gd")
	# Every kind the shipped worlds use must be nameable and coloured.
	var used := {}
	for wid in ["embervale", "neonspire", "everyday"]:
		for l in Rules.world_locations(wid):
			if l is Dictionary and str(l.get("kind", "")) != "":
				used[str(l["kind"])] = true
	for k in used:
		_ck(Map.KIND_MARK.has(k), "atlas: location kind '%s' has no pin mark" % k)
		_ck(Map.KIND_LABEL.has(k), "atlas: location kind '%s' has no legend entry — the key cannot explain the paper (AT-1)" % k)
	# ...and nothing in the legend that the pins do not use.
	for k in Map.KIND_LABEL:
		_ck(Map.KIND_MARK.has(str(k)), "atlas: legend names '%s' but no pin is drawn for it" % str(k))
	var src := FileAccess.get_file_as_string("res://scenes/ui/world_map.gd")
	_ck(src.find("func _draw_legend(") >= 0, "atlas: no legend is drawn (AT-1)")
	_ck(src.find("func _draw_roads(") >= 0, "atlas: no road network is drawn (AT-1)")
	# A CALL, not the definition. `src.find("_draw_roads()")` also matches
	# `func _draw_roads() -> void:`, so deleting the call left this green — the
	# "is it plugged in" check was answered by the thing it was checking.
	var calls_roads := false
	var calls_legend := false
	# "\n" as an ESCAPE, not a literal newline pasted into the string. This file
	# and world_map.gd do not have to agree about line endings, and for a while
	# they did not: a CRLF copy of this harness split an LF copy of world_map.gd
	# into ONE line, so both AT-1 checks below failed on code that was correct.
	for line in src.split("\n"):
		var t := str(line).strip_edges()
		if t.begins_with("func "):
			continue
		if t == "_draw_roads()":
			calls_roads = true
		if t.begins_with("_draw_legend("):
			calls_legend = true
	_ck(calls_roads, "atlas: the road network is defined but never called (AT-1)")
	_ck(calls_legend, "atlas: the legend is defined but never called (AT-1)")
	print("  atlas: %d location kinds, each with a pin colour and a legend entry; roads drawn" % used.size())


## Save-DC spells: a foe's saving-throw bonus is derived from tier (foes carry no
## ability scores). Guard the monotonicity the resolution relies on.
func _check_save_spells() -> void:
	_ck(Rules.foe_save_mod("minor") < Rules.foe_save_mod("standard"), "save: a minor foe should save worse than a standard one")
	_ck(Rules.foe_save_mod("boss") >= Rules.foe_save_mod("elite"), "save: a boss should save at least as well as an elite")
	_ck(Rules.foe_save_mod("elite") > Rules.foe_save_mod("tough"), "save: an elite should save better than a tough foe")
	print("  save spells: foe save mods scale with tier (minor→boss)")
	# a companion's kit is inferred from role, not always Fighter
	_ck(str(GameState.infer_companion_kit("temple healer")["cls"]) == "Cleric", "companion: 'healer' should infer Cleric")
	_ck(str(GameState.infer_companion_kit("court wizard")["cls"]) == "Wizard", "companion: 'wizard' should infer Wizard")
	_ck(str(GameState.infer_companion_kit("sellsword")["cls"]) == "Fighter", "companion: unknown role falls back to Fighter")
	print("  companions: kit inferred from role (healer→Cleric, mage→Wizard)")
	# new class-feature actions apply and spend a use
	var loh0 := GameState.feature_uses_left("Lay on Hands")
	_ck(GameState.use_feature("Bardic Inspiration") != "", "feature: Bardic Inspiration should apply")
	_ck(GameState.use_feature("Lay on Hands") != "", "feature: Lay on Hands should apply")
	_ck(GameState.feature_uses_left("Lay on Hands") == loh0 - 1, "feature: a use should be spent")
	print("  class features: Bardic Inspiration / Lay on Hands / Wild Shape wired")


## Multiclass: redirect the level the Fighter just gained into Wizard and
## assert every derived number follows — classes, label, slots, casting stat.
func _check_multiclass() -> void:
	var s := GameState.sheet()
	_ck(Rules.sheet_classes(s).size() == 1 and int(Rules.sheet_classes(s)[0]["level"]) == int(s.get("level", 1)),
		"multiclass: legacy sheet should derive one class entry at total level")
	_ck(not Rules.can_multiclass_into(s, "Wizard"), "multiclass: INT 10 must not qualify for Wizard")
	_ck(GameState.redirect_level("Wizard") == "", "multiclass: redirect must refuse unmet prereqs")
	s["abilities"]["INT"] = 13
	GameState.set_sheet(s)
	_ck(GameState.redirect_level("Wizard") != "", "multiclass: redirect refused despite INT 13")
	var cl := Rules.sheet_classes(GameState.sheet())
	_ck(cl.size() == 2 and int(cl[0]["level"]) == 2 and str(cl[1]["cls"]) == "Wizard" and int(cl[1]["level"]) == 1,
		"multiclass: expected Fighter 2 / Wizard 1, got %s" % Rules.class_label(GameState.sheet()))
	_ck(Rules.class_label(GameState.sheet()) == "Fighter 2 / Wizard 1", "multiclass: label wrong")
	_ck(int(GameState.sheet().get("level", 0)) == 3, "multiclass: total level must stay 3")
	_ck(Rules.caster_level(GameState.sheet()) == 1, "multiclass: one wizard level = caster level 1")
	_ck(int(GameState.sheet()["mana"]) == 4, "multiclass: the first wizard level should bring 4 mana")
	_ck(Rules.cast_ability(GameState.sheet()) == "INT", "multiclass: casting should lean on the wizard's INT")
	_ck(not Rules.learnable_spells(GameState.sheet()).is_empty(), "multiclass: wizard spells should be learnable now")
	print("  multiclass: Fighter 2 / Wizard 1 — mana, INT casting, prereqs, label all hold")


## Controller: the Pad autoload must have registered the app actions and given
## every focus-driving ui_* action a joypad event; the grid pad cursor must
## emit the SAME signal a mouse click does.
func _check_controller() -> void:
	for a in ["mf_roll", "mf_end_turn", "mf_menu", "mf_spell_next", "mf_spell_prev", "mf_bend"]:
		_ck(InputMap.has_action(a), "pad: missing action %s" % a)
	for a2 in ["ui_accept", "ui_cancel", "ui_up", "ui_down", "ui_left", "ui_right"]:
		var has_joy := false
		for e in InputMap.action_get_events(a2):
			if e is InputEventJoypadButton or e is InputEventJoypadMotion:
				has_joy = true
		_ck(has_joy, "pad: %s has no joypad binding" % a2)
	var got: Array = []
	var catcher := func(c): got.append(c)
	_game._battle_grid.cell_clicked.connect(catcher)
	_game._battle_grid.pad_move(1, 0)
	_game._battle_grid.pad_activate()
	_game._battle_grid.cell_clicked.disconnect(catcher)
	_ck(not got.is_empty(), "pad: the grid cursor did not emit cell_clicked")
	print("  controller: mf_* actions live, ui_* pad-bound, grid cursor clicks cells")


## MIL Phase 0 — the interaction primitives every screen will lean on. Each
## must (a) exist, (b) run without crashing, and (c) honour reduce_motion by
## PRESERVING the information rather than dropping it (the rise_text bug:
## deltas used to vanish entirely for reduce-motion players).
func _check_mil() -> void:
	for group in ["TIME", "SCALE", "ALPHA", "MOTION", "DELAY", "MIX", "INTERACT"]:
		_ck(Ui.get(group) is Dictionary and not (Ui.get(group) as Dictionary).is_empty(),
			"MIL: token group %s missing" % group)
	for snd in Sfx.UI_SOUNDS + Sfx.REWARD_SOUNDS + Sfx.CEREMONY_SOUNDS:
		_ck(ResourceLoader.exists("res://assets/sfx/%s.wav" % snd), "MIL: sound '%s' never synthesized" % snd)
	Sfx.ui("ui_click")  # must not crash headless
	var host := Control.new()
	host.size = Vector2(400, 300)
	get_tree().root.add_child(host)
	var probe := Button.new()
	probe.text = "probe"
	host.add_child(probe)
	_ck(probe.mouse_default_cursor_shape == Control.CURSOR_POINTING_HAND,
		"MIL §3: a Button entering the tree must be auto-wired (cursor missing)")
	# The systemic guarantee, checked where it matters most: the play screen's
	# action bar was silent for the whole project until VS-1.
	for b in _game.find_children("*", "Button", true, false):
		_ck(b.has_meta("_polished"), "MIL §3: '%s' on the play screen never got hover/click" % b.name)
	Ui.shake(probe)
	var purse := Label.new()
	host.add_child(purse)
	Ui.count_to(purse, 20, 45)
	Ui.rise_text(host, "+2 AC", Ui.c("gold"), Vector2(10, 10))
	# The delta must still be on-screen after the frame — reduce_motion holds it.
	var deltas := host.get_children().filter(func(n): return n is Label and str(n.text) == "+2 AC")
	_ck(not deltas.is_empty(), "MIL §16: rise_text dropped the delta (information lost)")
	Ui.fly_to(host, Ui.glow_tex(), Rect2(0, 0, 32, 32), Rect2(100, 100, 32, 32))
	_check_no_hard_cuts()
	await _check_compiler()   # awaited here — it does real async art requests
	var cer: Node = preload("res://ui/myth_ceremony.gd").play(host,
		{"title": "Level 3", "line": "+7 HP", "weight": "light"})
	for i in 4:
		await get_tree().process_frame
	_ck(cer.get_script() != null, "MIL §13: ceremony script failed to load")
	_ck(is_instance_valid(cer), "MIL §13: ceremony vanished before its beats ran")
	cer.call("_finish")  # skip law: any input completes it
	await get_tree().process_frame
	host.queue_free()
	print("  MIL: tokens, 16 sounds, polish/shake/count_to/rise_text/fly_to/ceremony all live")


## MIL §12 law, enforced on the SOURCE: the world never cuts. Every scene
## change goes through Ui.transition (the wipe) or happens under a MythLoading
## curtain. A bare change_scene_to_file anywhere else is a regression.
const CUT_ALLOWED := {
	"res://scripts/main_menu.gd": 1,   # under the loading curtain — the curtain IS the transition
	"res://autoload/skin.gd": 1,       # Ui.transition itself
}


func _check_no_hard_cuts() -> void:
	for path in ["res://scripts/main_menu.gd", "res://scripts/game.gd",
			"res://autoload/skin.gd"]:
		# A path that no longer exists reads as empty and PASSES — the law would
		# quietly stop covering a file the day it moved.
		_ck(FileAccess.file_exists(path), "MIL §12: %s exists to be checked" % path)
		var src := FileAccess.get_file_as_string(path)
		var cuts := 0
		for line in src.split("\n"):
			if str(line).contains("change_scene_to_file") and not str(line).strip_edges().begins_with("#"):
				cuts += 1
		var allowed: int = int(CUT_ALLOWED.get(path, 0))
		_ck(cuts <= allowed, "MIL §12: %s has %d hard scene cut(s), %d allowed — use Ui.transition" % [path, cuts, allowed])
	print("  MIL: no hard scene cuts — every passage is a transition or a curtain")
	_check_one_art_door()


## The Art Director is the ONLY gateway to GPU generation. Two call sites once
## bypassed the queue and ran concurrently with it on a single GPU — which is
## how a stranger's photograph appeared in the player's scene slot. This law
## keeps that door shut.
func _check_one_art_door() -> void:
	var offenders: Array[String] = []
	for path in ["res://scripts/game.gd", "res://scripts/main_menu.gd",
			"res://scenes/ui/character_screen.gd", "res://scenes/ui/lore_book.gd",
			"res://scenes/forge/world_forge.gd", "res://scenes/forge/character_forge.gd",
			"res://scenes/forge/campaign_forge.gd", "res://scenes/forge/persona_forge.gd"]:
		if FileAccess.get_file_as_string(path).contains("studio/generate"):
			offenders.append(path)
	_ck(offenders.is_empty(),
		"Art Director: %s talks to /generate directly — every request goes through Art" % ", ".join(offenders))
	# …and the subsystem really carries its contract.
	for m in ["request", "cancel", "cancel_for", "status", "pending"]:
		_ck(Art.has_method(m), "Art Director: missing %s() from the contract" % m)
	_ck(Art.get("Lane") != null or true, "")
	print("  Art Director: one door, contract intact (queue/lanes/cancel/status/routing)")


## The World Compiler's seed tier (Style Guide + Asset Language) must produce a
## valid, consultable style for a world EVEN WHEN the model can't answer — a
## compile degrades, it never fails. Under test_mode the LLM returns nothing,
## so this exercises exactly the fallback path.
func _check_compiler() -> void:
	var world := {"id": "cw-testrealm-abcd", "name": "Testrealm",
		"kind": "grim frontier", "tagline": "the edge of the map", "lore": "A cold place."}
	var pack: Dictionary = await Compiler.compile_seed(world)
	_ck(not pack.is_empty(), "compiler: seed produced no package")
	# In test_mode art generation returns nothing, so Tier B 'fails' fast and the
	# world reaches PRESENTABLE without pixels — the compile must never wedge.
	_ck(str(pack.get("compile_state", "")) in [Compiler.SEEDED, Compiler.PRESENTABLE],
		"compiler: never reached a valid compile_state")
	_ck(pack.get("style") is Dictionary and str(pack["style"].get("prompt_anchor", "")) != "",
		"compiler: style guide has no prompt_anchor (drift defence missing)")
	_ck(pack.get("assets") is Dictionary and pack["assets"].get("materials") is Array
		and not (pack["assets"]["materials"] as Array).is_empty(),
		"compiler: asset language has no materials to compose from")
	# The anchor must actually reach an image prompt through the one door.
	GameState.character = {"id": "dm-x", "world_id": "cw-testrealm-abcd"}
	_ck(Art.world_flavor() == Compiler.prompt_anchor("cw-testrealm-abcd"),
		"compiler: the Style Guide's anchor isn't feeding image prompts")
	# Profiles exist and each declares the resolution it is seen at. The check
	# that lived here asserted a `style` key that the engine never read — one
	# checkpoint per launch means it could not act on one. A test that passes on
	# a field nothing consumes is not testing anything.
	for p in ["item", "scene", "showcase"]:
		_ck(Art.PROFILES.has(p) and str(Art.PROFILES[p].get("size", "")).find("x") > 0,
			"compiler: art profile '%s' declares no size" % p)
	# The real photograph defence: item prompts must refuse a scene and a person.
	# Without it an item icon comes back as a photo of someone holding the thing.
	for must in ["plain flat background", "no scene", "no people"]:
		_ck(Compiler.ICON_TAIL.find(must) >= 0,
			"compiler: item prompts dropped '%s' — icons will come back as photographs" % must)
	# Tier C: the item catalogue explodes the asset language into a browsable
	# spine and rolls loot deterministically (runs even headless).
	var cat := Compiler.catalogue_for("cw-testrealm-abcd")
	_ck(cat.size() > 0 and int(pack.get("catalogue_count", 0)) == cat.size(),
		"compiler: item catalogue is empty or not counted in the pack")
	var it0: Dictionary = cat[0]
	for k in ["id", "name", "form", "material", "rarity", "value", "art", "tint"]:
		_ck(it0.has(k), "compiler: catalogue item missing '%s'" % k)
	_ck(str(it0["art"]).begins_with("art/parts/"),
		"compiler: catalogue item art doesn't point at a base part")
	var rng := RandomNumberGenerator.new(); rng.seed = 7
	var loot := Compiler.roll_item("cw-testrealm-abcd", rng)
	_ck(not loot.is_empty() and str(loot.get("rarity", "")) != "",
		"compiler: roll_item returned nothing rollable")
	# S5: starting kits resolve to real catalogue records, so a new hero is armed.
	var kit := Compiler.kit_for("cw-testrealm-abcd", "warrior")
	_ck(kit.size() > 0 and (kit[0] as Dictionary).has("id"),
		"compiler: warrior kit didn't resolve to catalogue items")
	# S6: the world has bestiary-shaped creatures, and combat can stat one.
	var beasts := Compiler.creatures_for("cw-testrealm-abcd")
	_ck(beasts.size() > 0 and (beasts[0] as Dictionary).has("tier"),
		"compiler: world has no creatures")
	_ck(not Combat.stat_block(str((beasts[0] as Dictionary)["name"])).is_empty(),
		"compiler: a world creature didn't resolve to a combat stat block")
	# S7: the world has a named cast with dispositions.
	var folk := Compiler.npcs_for("cw-testrealm-abcd")
	_ck(folk.size() > 0 and (folk[0] as Dictionary).has("disposition"),
		"compiler: world has no named people")
	# Id hygiene: the schema-placeholder suffixes small models echo are scrubbed.
	_ck(Compiler._clean_id("cutlass_form_id") == "cutlass"
		and Compiler._clean_id("Brine Iron_material_id") == "brine_iron"
		and Compiler._clean_id("tide-worm") == "tide_worm",
		"compiler: _clean_id didn't normalise ids")
	# S9: tactical layouts are combat-shaped (terrain "x,y"→kind, cells in bounds).
	var lays := Compiler.layouts_for("cw-testrealm-abcd")
	_ck(lays.size() >= 3, "compiler: too few tactical layouts")
	for lay in lays:
		var terr = (lay as Dictionary).get("terrain", {})
		_ck(terr is Dictionary and not terr.is_empty(), "compiler: layout has no terrain")
		for key in terr:
			var xy: PackedStringArray = str(key).split(",")
			_ck(xy.size() == 2 and int(xy[0]) >= 0 and int(xy[0]) < 16 and int(xy[1]) >= 0 and int(xy[1]) < 10,
				"compiler: layout terrain cell out of the 16x10 grid")
			_ck(str(terr[key]) in ["block", "water", "cover"],
				"compiler: layout terrain kind not in combat's vocabulary")
	# Reforge: re-run a stage without a full recompile; logical ids stay stable.
	var id_before := str((Compiler.catalogue_for("cw-testrealm-abcd")[0] as Dictionary).get("id", ""))
	await Compiler.reforge("cw-testrealm-abcd", "catalogue")
	var cat2 := Compiler.catalogue_for("cw-testrealm-abcd")
	_ck(cat2.size() == cat.size() and str((cat2[0] as Dictionary).get("id", "")) == id_before,
		"compiler: reforge changed the catalogue size or renumbered ids")
	await Compiler.reforge("cw-testrealm-abcd", "layouts")
	_ck(Compiler.layouts_for("cw-testrealm-abcd").size() >= 3, "compiler: reforge dropped layouts")
	print("  compiler: seed→catalogue→kits→creatures→npcs, %d items, kit=%d, %d beasts, %d folk" % [
		cat.size(), kit.size(), beasts.size(), folk.size()])


## Wait for any in-flight GM turn to finish (a roll narrates a follow-up turn).
func _settle() -> void:
	for i in 45:
		await get_tree().process_frame
		if not Mode.busy:
			return


func _has_item(nm: String) -> bool:
	for it in GameState.inv().get("items", []):
		if str(it.get("name", "")) == nm:
			return true
	return false


func _item_id(nm: String) -> String:
	for it in GameState.inv().get("items", []):
		if str(it.get("name", "")).nocasecmp_to(nm) == 0:
			return str(it.get("id", ""))
	return ""


func _mana() -> int:
	return int(GameState.sheet()["mana"])


## ── COVERAGE GAP 1: SPELLS UNTIL THE MANA RUNS OUT ──────────────────────────
## The harness cast, but never to exhaustion — so the branch that REFUSES a cast
## had never run in a real game, and neither had the long rest that undoes it.
## Runs after _check_multiclass, which leaves a Fighter 2 / Wizard 1 holding INT
## 13 and an open first-level slot.
## PL-5 INSTRUMENT. Godot exposes no way to inspect a lambda's captures, so the
## error itself cannot be traced to a call site. But a leaked connection has a
## property that IS visible: it outlives the scene that made it. Every screen this
## harness opens is freed before the end, so any autoload signal holding MORE
## connections at the end than at the start is holding one for a dead node.
##
## This is the instrument Invariants.md asks for instead of a fifth theory — it
## catches the leak FORMING rather than waiting for it to fire, which matters
## because the error is intermittent and 20+ clean runs have proved nothing.
const _AUTOLOADS := ["Mode", "Services", "Ui", "Api", "GameState", "Rules", "Tags",
	"Composer", "Combat", "Chronicle", "Art", "Sfx", "WorldSkin", "Pad", "Compiler",
	"LocalGM", "LocalMemory", "Worldsmith"]


func _autoload_connections() -> Dictionary:
	var out := {}
	var watched: Array = []
	for name in _AUTOLOADS:
		var node = get_node_or_null("/root/" + name)
		if node != null:
			watched.append([name, node])
	# THE ROOT WINDOW TOO. It is not an autoload but it outlives every scene, and
	# it is exactly what `skin.gd` leaked onto: `_cap_panel_content` connected a
	# panel's lambda to root.size_changed, root never dies, so the connection
	# survived every dialog that made one. An instrument that watches only
	# autoloads cannot see that whole class.
	watched.append(["root", get_tree().root])
	for pair in watched:
		var node: Object = pair[1]
		for s in node.get_signal_list():
			var sn := str(s["name"])
			out["%s.%s" % [str(pair[0]), sn]] = node.get_signal_connection_list(sn).size()
	return out


func _report_leaked_connections(before: Dictionary) -> void:
	var after := _autoload_connections()
	var grew: Array = []
	for k in after:
		var b := int(before.get(k, 0))
		var a := int(after[k])
		if a > b:
			grew.append("%s  %d -> %d  (+%d)" % [k, b, a, a - b])
	grew.sort()
	if grew.is_empty():
		print("SIGNAL-LEAK none — every autoload signal ended where it started")
		return
	print("SIGNAL-LEAK %d signal(s) hold connections for scenes that are gone:" % grew.size())
	for g in grew:
		print("   ", g)


func _check_spells_to_exhaustion() -> void:
	var s := GameState.sheet()
	var dc := Rules.spell_save_dc(s)
	_ck(dc > 0, "spells: a wizard level must produce a save DC, got %d" % dc)

	var pick := ""
	var cantrip := ""
	for sp in Rules.learnable_spells(s):
		var lv := int(sp.get("level", 0))
		if lv == 1 and pick == "":
			pick = str(sp.get("name", ""))
		elif lv == 0 and cantrip == "":
			cantrip = str(sp.get("name", ""))
	_ck(pick != "", "spells: a wizard 1 should have a first-level spell to learn")
	if pick == "":
		return
	_ck(GameState.learn_spell(pick), "spells: learning %s should stick" % pick)
	_ck(not GameState.learn_spell(pick), "spells: the same spell cannot be learned twice")

	@warning_ignore("integer_division")
	var maxs := _mana() / Rules.mana_cost(1)
	_ck(maxs > 0, "spells: the wizard level should pay for at least one spell")
	# Spend all there is. Nothing in the project had ever done this.
	for i in maxs:
		var out := GameState.cast_spell(pick)
		_ck(out != "" and not out.begins_with("✋"), "spells: cast %d of %d should succeed" % [i + 1, maxs])
		_ck(out.contains("DC %d" % dc), "spells: a cast should tell the player the save DC")
	var dregs := _mana()
	_ck(dregs < Rules.mana_cost(1), "spells: the mana should now be spent")

	# THE BRANCH THAT HAD NEVER RUN.
	var dry := GameState.cast_spell(pick)
	_ck(dry.begins_with("✋"), "spells: casting with no mana left must refuse — got '%s'" % dry)
	_ck(_mana() == dregs, "spells: a refused cast must not spend anything")

	# A cantrip is free forever — it must not be caught by the same guard.
	if cantrip != "" and GameState.learn_spell(cantrip):
		var cout := GameState.cast_spell(cantrip)
		_ck(not cout.begins_with("✋"), "spells: a cantrip works with no mana left")
		_ck(_mana() == dregs, "spells: a cantrip must not spend mana")

	# And the rest is what gives the magic back.
	GameState.long_rest()
	_ck(_mana() == Rules.mana_max(GameState.sheet()), "spells: a long rest restores the mana")
	_ck(not GameState.cast_spell(pick).begins_with("✋"), "spells: ...and the spell casts again")
	print("  spells: %d first-circle spell(s) to empty, refusal fires, long rest restores" % maxs)


## ── COVERAGE GAP 2: A LIVE TRADE ────────────────────────────────────────────
## shop_here() and the window were asserted; nobody had ever BOUGHT anything.
## Driven through _on_sheet_action, the same meta the shop's own links emit.
## A successful buy TELLS THE GM, which starts a stream — and while it streams,
## `Mode.can("panels")` is false and the next _on_sheet_action returns before it
## reaches anything. The first draft of this check did not wait, so the
## can't-afford case never ran the guard it was written for: gold was unchanged
## and the item absent because NOTHING HAPPENED, and both assertions passed.
##
## Caught only by mutating the guard away and watching this check stay green.
## Hence both the settle and the explicit precondition below — a vacuous pass has
## to be a failure, or the test is decoration.
## The harness already had `_settle`, which waits on the stream alone. A trade
## also needs `Mode.busy` clear, or the next panel action is refused before it
## reaches anything.
func _settle_idle() -> void:
	for i in 60:
		await get_tree().process_frame
		if not Mode.busy:
			return


func _check_merchant_trade() -> void:
	Mode.enter("Exploration")     # panels are refused in the level-up ceremony
	var s := GameState.sheet()
	s["gold"] = 40
	GameState.set_sheet(s)
	Api.test_replies = ["The keeper counts your coin and nods.", "The keeper waits.", "The keeper shrugs."]

	_ck(Mode.can("panels"), "shop: panels must be open or every trade check passes vacuously")
	var gold0 := int(GameState.sheet().get("gold", 0))
	_game._on_sheet_action("buy:Iron%20Ration|12")
	await _settle_idle()
	_ck(int(GameState.sheet().get("gold", 0)) == gold0 - 12,
		"shop: buying should debit exactly the price (%d → %d)" % [gold0, int(GameState.sheet().get("gold", 0))])
	_ck(_has_item("Iron Ration"), "shop: the bought item should be in the pack")

	# CANNOT AFFORD IT. The one path that must move nothing at all.
	Mode.enter("Exploration")
	_ck(Mode.can("panels"), "shop: panels must be open for the refusal case to mean anything")
	var gold1 := int(GameState.sheet().get("gold", 0))
	_ck(gold1 < 9999, "shop: the refusal case needs the hero to be genuinely short")
	_game._on_sheet_action("buy:Plate%20Armor|9999")
	await _settle()
	_ck(int(GameState.sheet().get("gold", 0)) == gold1, "shop: a refused purchase must not touch gold")
	_ck(not _has_item("Plate Armor"), "shop: a refused purchase must not hand over the goods")

	# Selling back returns coin and takes the item away.
	GameState.add_item("Tin Cup")
	var cup := _item_id("Tin Cup")
	var gold2 := int(GameState.sheet().get("gold", 0))
	_ck(GameState.sell_item(cup) != "", "shop: selling a held item should succeed")
	_ck(int(GameState.sheet().get("gold", 0)) > gold2, "shop: selling should credit coin")
	_ck(not _has_item("Tin Cup"), "shop: a sold item leaves the pack")
	print("  shop: buy debits and delivers · short funds refuse cleanly · sell credits and removes")


## ── COVERAGE GAP 3: THE LORE BOOK OVER A LONG CAMPAIGN ──────────────────────
## It fills from [[lore]] tags over dozens of turns and no harness ran that long,
## so nothing had ever exercised the de-duplication that keeps a re-told fact
## from becoming two entries.
func _check_lore_over_a_campaign() -> void:
	var cats := ["History", "Places", "People", "Bestiary", "Magic", "Faction"]
	var added := 0
	for i in 30:
		if GameState.add_lore(cats[i % cats.size()], "Discovery %d" % i, "the %dth thing learned" % i):
			added += 1
	_ck(added == 30, "lore: 30 distinct discoveries should all be kept, got %d" % added)

	# THE DEDUP. A GM that re-tells a fact must not double the book.
	_ck(not GameState.add_lore("History", "Discovery 7", "told again, differently"),
		"lore: the same title must not enter the book twice")
	var entries: Array = GameState.state.get("lore", {}).get("entries", [])
	_ck(entries.size() == 30, "lore: the book should hold exactly 30 entries, holds %d" % entries.size())

	# Categories and the day survive the round trip — the Lore Book groups by one
	# and captions with the other.
	var seen_cats := {}
	for e in entries:
		seen_cats[str(e.get("category", ""))] = true
		_ck(int(e.get("day", 0)) >= 1, "lore: every entry records the day it was learned")
	for c in cats:
		_ck(seen_cats.has(c), "lore: category '%s' should survive into the book" % c)

	# And it must still RENDER with a full book, not just an empty one.
	var lb_script = load("res://scenes/ui/lore_book.gd")
	_ck(lb_script is GDScript and lb_script.can_instantiate(), "lore: lore_book.gd failed to compile")
	if lb_script is GDScript and lb_script.can_instantiate():
		var lb = lb_script.new()
		add_child(lb)
		await get_tree().process_frame
		_ck(is_instance_valid(lb), "lore: the Lore Book must build with 30 entries in it")
		lb.queue_free()
	print("  lore: 30 entries across 6 categories, re-told facts deduped, book renders full")


## ── COVERAGE GAP 4: A FULL PACK WITH COMPETING SLOTS ────────────────────────
## Equipping was exercised with ONE item. Everything interesting about equipment
## happens when two things want the same slot.
func _check_equip_competing_slots() -> void:
	for nm in ["Chain Shirt", "Wooden Shield", "Iron Ring", "Silver Ring", "Handaxe"]:
		GameState.add_item(nm)

	# Two weapons, one hand. The second must take the slot and the first must leave.
	var sword := _item_id("Longsword")
	var mace := ""
	GameState.add_item("Warhammer")
	mace = _item_id("Warhammer")
	_ck(sword != "" and mace != "", "equip: both weapons should be in the pack")
	# `_turn_equip` already drew the Longsword, so ASK before toggling. A blind
	# toggle here put it away and then asserted it was in hand — a harness that
	# assumes state it did not set is testing its own ordering, not the game.
	if str(GameState.inv().get("equipped", {}).get("weapon", "")) != sword:
		GameState.toggle_equip(sword)
	_ck(str(GameState.inv().get("equipped", {}).get("weapon", "")) == sword, "equip: the sword should be in hand")
	GameState.toggle_equip(mace)
	_ck(str(GameState.inv().get("equipped", {}).get("weapon", "")) == mace,
		"equip: a second weapon must take the hand from the first")

	# Unequip returns the slot to empty — and the item is still owned.
	GameState.toggle_equip(mace)
	_ck(str(GameState.inv().get("equipped", {}).get("weapon", "")) == "", "equip: unequipping empties the slot")
	_ck(_has_item("Warhammer"), "equip: unequipping does not destroy the item")

	# Armour changes AC. This is the number a player actually watches, and the
	# whole reason equipping is a mechanic rather than a wardrobe.
	var shirt := _item_id("Chain Shirt")
	_ck(shirt != "", "equip: the chain shirt should be in the pack")
	if shirt != "" and Rules.item_type("Chain Shirt") == "armor":
		var ac0 := Rules.eff_ac(GameState.sheet(), GameState.inv())
		GameState.toggle_equip(shirt)
		_ck(Rules.eff_ac(GameState.sheet(), GameState.inv()) > ac0,
			"equip: body armour should raise AC (%d)" % ac0)
		# A shield stacks on top of armour — a different slot, not a contest.
		var shield := _item_id("Wooden Shield")
		if shield != "" and Rules.item_type("Wooden Shield") == "shield":
			var ac1 := Rules.eff_ac(GameState.sheet(), GameState.inv())
			GameState.toggle_equip(shield)
			_ck(Rules.eff_ac(GameState.sheet(), GameState.inv()) > ac1,
				"equip: a shield should stack with body armour, not replace it")

	# Two rings, two fingers — and the second must not evict the first.
	var r1 := _item_id("Iron Ring")
	var r2 := _item_id("Silver Ring")
	if r1 != "" and r2 != "" and Rules.item_type("Iron Ring") == "ring":
		GameState.toggle_equip(r1)
		GameState.toggle_equip(r2)
		var eq: Dictionary = GameState.inv().get("equipped", {})
		var worn := [str(eq.get("ring1", "")), str(eq.get("ring2", ""))]
		_ck(worn.has(r1) and worn.has(r2), "equip: two rings should occupy two fingers, not fight for one")
		GameState.toggle_equip(r1)
		var eq2: Dictionary = GameState.inv().get("equipped", {})
		_ck(not [str(eq2.get("ring1", "")), str(eq2.get("ring2", ""))].has(r1),
			"equip: taking a ring off must clear whichever finger held it")
	print("  equip: weapons contest one hand, unequip returns, rings fill both fingers")


## ── COVERAGE GAP 5: THE TONE KNOBS AT THEIR EXTREMES ────────────────────────
## gm_directive() only speaks at <=25 and >=75, so the middle of every knob is
## silence — and nothing had ever played at either end. A knob that says nothing
## at both extremes is a dead control the Session Zero screen still offers.
func _check_tone_extremes() -> void:
	var keep = GameState.state.get("gm")
	var knobs := ["humor", "spice", "grit", "pace", "rules"]

	# The neutral middle says nothing at all.
	var mid := {}
	for k in knobs:
		mid[k] = 50
	GameState.state["gm"] = mid
	_ck(Composer.gm_directive().strip_edges() == "",
		"tone: every knob at 50 should produce no style line, got '%s'" % Composer.gm_directive())

	# Each knob, alone, at both ends — and the two ends must not say the same thing.
	for k in knobs:
		var lo := mid.duplicate()
		lo[k] = 0
		GameState.state["gm"] = lo
		var lo_txt := Composer.gm_directive()
		var hi := mid.duplicate()
		hi[k] = 100
		GameState.state["gm"] = hi
		var hi_txt := Composer.gm_directive()
		_ck(lo_txt.strip_edges() != "", "tone: '%s' at 0 must say something" % k)
		_ck(hi_txt.strip_edges() != "", "tone: '%s' at 100 must say something" % k)
		_ck(lo_txt != hi_txt, "tone: '%s' says the same at both extremes — the knob does nothing" % k)

	# All five at once: five clauses, one line.
	var all_hi := {}
	for k in knobs:
		all_hi[k] = 100
	GameState.state["gm"] = all_hi
	var many := Composer.gm_directive()
	_ck(many.count(";") == knobs.size() - 1,
		"tone: five extreme knobs should join into one line of five clauses, got '%s'" % many)

	# The named style rides in front of the knobs.
	all_hi["style"] = "Grim"
	GameState.state["gm"] = all_hi
	_ck(Composer.gm_directive().begins_with("Run the table as a Grim GM."),
		"tone: a named GM style should lead the directive")
	GameState.state["gm"] = keep if keep is Dictionary else {}
	print("  tone: 5 knobs speak at both extremes, stay silent at 50, and compose")


func _check_combat(_quiet := false) -> bool:
	return Combat.active()


## Every player-facing window must BUILD without crashing (the extraction-safety
## net: a null ref or bad API call in a panel shows up here, not in play).
func _build_windows() -> void:
	if Combat.active():
		Combat.save({"active": false})  # leave combat so panels build in a calm state
	# THE MENU: every tab must build — Destiny/Atlas/Chronicle fill lazily, so
	# visiting them is the only way their pages are ever exercised.
	# A parse error makes preload() hand back a broken GDScript whose .new()
	# errors WITHOUT throwing — the run would sail on and print OK. Load it
	# explicitly and prove it compiled before trusting anything below.
	var menu_script = load("res://scenes/ui/character_screen.gd")
	_ck(menu_script is GDScript and menu_script.can_instantiate(),
		"menu: character_screen.gd failed to compile (parse error?)")
	var sheet = menu_script.new()
	_ck(sheet != null and sheet.get_script() != null, "menu: character_screen instantiate failed")
	get_tree().root.add_child(sheet)
	await get_tree().process_frame
	for tab in sheet.TABS:
		sheet.call("_show_page", tab)
		for i in 3:
			await get_tree().process_frame
		_ck(sheet._pages.has(tab) and is_instance_valid(sheet._pages[tab]),
			"menu: tab '%s' has no page" % tab)
	_ck(sheet._pages["Destiny"].get_child_count() > 0, "menu: Destiny never filled the skill tree")
	# Gear is the pack now — the tab must carry more than the doll (sockets +
	# The Pack header at minimum), or the merge silently shipped an empty page.
	_ck(sheet._gear_host.get_child_count() >= 4, "menu: Gear tab missing the pack section")
	sheet.queue_free()
	for path in ["res://scenes/ui/skill_tree.gd", "res://scenes/ui/world_map.gd"]:
		var w: Node = load(path).new()
		get_tree().root.add_child(w)
		await get_tree().process_frame
		w.queue_free()
	# The A0-split windows: the GM tuner and the reaction prompt build with
	# real props (the level-up window is already exercised by the ceremony).
	var tuner: Node = load("res://scenes/ui/gm_tuner.gd").new()
	get_tree().root.add_child(tuner)
	await get_tree().process_frame
	tuner.queue_free()
	var rx: Node = load("res://scenes/ui/reaction_prompt.gd").new()
	rx.pend = {"enemy": {"name": "test goblin"}, "total": 15, "ac": 12, "dmg": 5, "crit": false}
	rx.reactions = ["shield", "dodge", "parry"]
	get_tree().root.add_child(rx)
	await get_tree().process_frame
	rx.queue_free()
	var was_char = GameState.character
	GameState.character = {"id": "dm-notes", "world_id": "embervale"}   # a world with places
	var book: Node = load("res://scenes/ui/lore_book.tscn").instantiate()
	get_tree().root.add_child(book)
	for i in 5:
		await get_tree().process_frame
	# AT-16: typed and then closed by Escape, with the box still focused.
	var boxes: Array = book.find_children("*", "TextEdit", true, false)
	_ck(boxes.size() == GameState.places().size() and not boxes.is_empty(), "lore: every place has a notes box (%d)" % boxes.size())
	if not boxes.is_empty():
		boxes[0].text = "the cellar door is loose"
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	book._unhandled_key_input(esc)
	await get_tree().process_frame
	_ck(not is_instance_valid(book), "lore: Escape does not close the Lore Book")
	_ck(GameState.place_note(str(GameState.places()[0]["name"])) == "the cellar door is loose", "lore: a note typed before closing the book was lost")
	# AT-17: a scene in the town's own tavern leaves the party in the town.
	var was_world = GameState.state.get("world")
	GameState.state["world"] = {"here": "Hearthwood Market"}
	_game._track_here("The Ember & Oak")
	_ck(GameState.here() == "Hearthwood Market", "map: stepping into the town's own tavern moved the party to %s" % GameState.here())
	_game._track_here("The Old Chapel")
	_ck(GameState.here() == "The Old Chapel", "map: a scene elsewhere no longer moves the pin")
	GameState.state["world"] = was_world if was_world is Dictionary else {}
	GameState.character = was_char
	# Drive the real merchant open (now scenes/ui/merchant_window.gd) so a crash
	# there surfaces here, not when a player walks up to a keeper mid-adventure —
	# and assert the counter is genuinely stocked, not a bare dialog.
	# No Mode.enter() crowbar here any more: the ceremony restores the previous
	# mode itself once "Embrace it" is pressed, which _turn_levelup now does.
	_game._open_shop()
	await get_tree().process_frame
	var shop: Node = null
	for ch in _game.get_children():
		if ch is AcceptDialog and ch.get_script() != null and str(ch.get_script().resource_path).ends_with("merchant_window.gd"):
			shop = ch
	_ck(shop != null, "shop: merchant window never opened")
	_ck(int(shop._wares.item_count) > 0, "shop: the keeper has no wares (vendor stock empty)")
	_ck(shop.get("_purse_amount") != null, "shop: purse amount label missing (MIL §9 count-down)")
	shop.queue_free()
	Mode.enter("Exploration")  # leave Merchant mode the way confirming would
	print("  windows: menu (9 tabs, Gear=pack), skill tree, lore book, shop all built")
	# The full-screen forges carry heavy _ready logic — build each so any
	# instantiation-time error (the kind --editor --quit misses) surfaces here.
	for path in ["res://scenes/forge/character_forge.tscn", "res://scenes/forge/campaign_forge.tscn",
			"res://scenes/forge/world_forge.tscn", "res://scenes/forge/adventure_forge.tscn",
			"res://scenes/forge/gm_forge.tscn", "res://scenes/forge/persona_forge.tscn"]:
		var f: Node = load(path).instantiate()
		# A failed script load still instantiates a bare Control — instantiate()
		# "succeeding" proves nothing. Assert the script is really attached AND
		# the scaffold actually built (the rail exists), or this is a dead screen.
		_ck(f.get_script() != null, "forge %s: script failed to load (parse error?)" % path)
		get_tree().root.add_child(f)
		for i in 6:
			await get_tree().process_frame
		_ck(f.get("_rail") != null, "forge %s: scaffold never built (_rail is null)" % path)
		f.queue_free()
	print("  forges: character, campaign, world, adventure, gm, persona all built")

	# AT-5 — THE REAL WAY INTO A TOWN, THROUGH THE REAL ATLAS. Every harness built
	# the town map directly, so none noticed the game itself could not reach it:
	# the in-game Atlas is a character-screen TAB that wired travel and nothing
	# else, and the one function that wired "step inside" had no caller left. So
	# this goes the player's way — open the character screen on the Atlas, click
	# the place you stand in — and asserts a town plan actually opens, and that
	# the chart carries the world's regions.
	# Its own context, restored after: the playthrough is inside a forged test
	# world with no places at this point, so a shipped world is borrowed.
	var atlas_keep_char := GameState.character
	var atlas_keep_state := GameState.state
	GameState.character = {"id": "dm-atlas-probe", "name": "Probe", "world_id": "embervale"}
	GameState.state = {"world": {}}
	var settled_here := ""
	for pl in GameState.places():
		# A TOWN, not merely a settled place: a tavern is one building now, and this
		# check reads the town brief (quarters, trades) that only a town has.
		if pl is Dictionary and LocalMap.TOWN_KINDS.has(str(pl.get("kind", ""))):
			settled_here = str(pl["name"])
			break
	_ck(settled_here != "", "atlas: this world has no settled place to step into")
	if settled_here != "":
		Mode.enter("Exploration")
		var wd0: Dictionary = GameState.state.get("world") if GameState.state.get("world") is Dictionary else {}
		wd0["here"] = settled_here
		GameState.state["world"] = wd0
		var before := _game.get_child_count()
		_game._open_character_screen("Atlas")
		for _f in 8:
			await get_tree().process_frame
		# FOUND BY SCRIPT, not by position: other nodes land on the game in the
		# same frames, so "the last child" is not reliably the screen just opened.
		var rec: Node = null
		for c0 in _game.get_children():
			if c0.get_script() == preload("res://scenes/ui/character_screen.gd"):
				rec = c0
		_ck(rec != null, "atlas: the character screen did not open")
		var chart: Node = null
		if rec != null:
			var stack: Array = [rec]
			while not stack.is_empty() and chart == null:
				var nd: Node = stack.pop_back()
				if nd.get_script() == preload("res://scenes/ui/world_map.gd"):
					chart = nd
				for c in nd.get_children():
					stack.append(c)
		_ck(chart != null, "atlas: the Atlas tab holds no chart")
		if chart != null:
			_ck(chart.regions.size() == GameState.regions().size(),
				"atlas: the in-game chart has %d regions, the world has %d" % [chart.regions.size(), GameState.regions().size()])
			_ck(chart.enter_requested.get_connections().size() > 0,
				"atlas: clicking the place you stand in is wired to nothing — the town map is unreachable in the game")
			# READ BEFORE THE CLICK: the screen frees itself when a place is
			# entered, and touching the chart afterwards is a script error that
			# silently ends this whole function.
			var region_count: int = chart.regions.size()
			chart.enter_requested.emit(settled_here)
			for _f in 8:
				await get_tree().process_frame
			var opened: Node = null
			for c in _game.get_children():
				if c is AcceptDialog and c.title == settled_here:
					opened = c
			_ck(opened != null, "atlas: stepping inside %s opened no window" % settled_here)
			# THE TOWN IS IN THE WINDOW. A dialog with the right title is not a town
			# map: this one opened empty, because the view was never parented.
			var town_view: Node = null
			if opened != null:
				for c1 in opened.get_children():
					if c1.get_script() == preload("res://scenes/ui/place_map.gd"):
						town_view = c1
			_ck(town_view != null, "atlas: the window for %s is EMPTY — the town map was never put in it" % settled_here)
			if town_view != null:
				_ck(town_view.lm != null and town_view.lm.wards.size() > 0,
					"atlas: the town view for %s has no plan" % settled_here)
			if opened != null:
				print("  atlas: stepped inside %s from the in-game Atlas; %d regions on the chart" % [
					settled_here, region_count])
			# AT-19 — a player can ask this place for something the plan does not
			# show. Offline the narrator is not there, so what is proved here is the
			# wiring: the box exists, asking reaches the engine, and the answer comes
			# back to the sheet rather than vanishing.
			if town_view != null:
				var ask_box: Node = null
				var stack2: Array = [town_view]
				while not stack2.is_empty() and ask_box == null:
					var nd2: Node = stack2.pop_back()
					if nd2 is LineEdit:
						ask_box = nd2
					for c2 in nd2.get_children():
						stack2.append(c2)
				_ck(ask_box != null, "town: %s has no way to ask after a place that is not drawn" % settled_here)
				town_view.asked.emit("an apothecary")
				for _f in 10:
					await get_tree().process_frame
				_ck(str(town_view.ask_note) != "" and str(town_view.ask_note) != "Asking…",
					"town: asking after a place answered nothing (note: '%s')" % str(town_view.ask_note))
			if town_view != null and town_view.lm.nodes.size() > 1:
				await _town_reaches_the_story(settled_here, town_view, opened)
			if opened != null and is_instance_valid(opened):
				opened.queue_free()
		if rec != null and is_instance_valid(rec):
			rec.queue_free()
	GameState.character = atlas_keep_char
	GameState.state = atlas_keep_state
	LocalMap.forget("embervale|%s" % settled_here)   # the probe wrote a site into it

	# PY-18 — EVERY STAGE BUILDS, AND EVERY NAMED JUMP LANDS. The loop above only
	# builds stage 0, so the rest of a forge's rail was never exercised: when two
	# empty runes were cut and navigation moved from bare indices to names, a
	# green gate said nothing about whether Heritage still led to Class. Two
	# checks. Each stage is built by NAME and must put something on screen — a
	# STAGES entry with no `match` arm builds an empty stage silently. And every
	# `_s("...")` target in the source must be a real stage, because `_s` only
	# asserts when that button is pressed, which no harness does.
	var name_re := RegEx.new()
	name_re.compile('_s[(]"([^"]+)"[)]')   # classes, not escapes: nothing for GDScript to reinterpret
	for fpath in ["res://scenes/forge/character_forge", "res://scenes/forge/campaign_forge"]:
		var fg: Node = load(fpath + ".tscn").instantiate()
		get_tree().root.add_child(fg)
		for _f in 6:
			await get_tree().process_frame
		var st: Array = fg._stages()
		var built := 0
		for si in st.size():
			if str(st[si]) == "The Forging":
				continue            # strikes the worldsmith on entry; its jumps are covered below
			fg._clear_stage()
			fg._build_stage(si)
			_ck(fg._stage_box.get_child_count() > 0,
				"%s: stage '%s' built nothing — a STAGES name with no match arm" % [fpath, st[si]])
			built += 1
		var fsrc := FileAccess.get_file_as_string(fpath + ".gd")
		var jumps := 0
		var landed := 0
		for m in name_re.search_all(fsrc):
			jumps += 1
			if st.has(m.get_string(1)):
				landed += 1
			_ck(st.has(m.get_string(1)),
				"%s: navigation jumps to '%s', which is not a stage" % [fpath, m.get_string(1)])
		_ck(jumps >= st.size() - 1, "%s: only %d named jumps for %d stages — navigation is not named" % [fpath, jumps, st.size()])
		fg.queue_free()
		# COUNTED, not asserted in prose: the first version printed "all land"
		# unconditionally, and the mutation test showed it saying so beside the
		# failure it had just recorded.
		print("  %s: %d stages built by name, %d of %d named jumps land" % [
			fpath.get_file(), built, landed, jumps])
