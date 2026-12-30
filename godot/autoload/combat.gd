extends Node
## Combat — the deterministic fight engine, ported from characterStudio.js
## (_enterCombat/_playerAttack/_enemyTurn/_companionTurn/_finishCombat).
## Combatants live in the `combat` world-state kind:
##   {active, round, turn, combatants: [{id, name, hp, hpMax, ac, init, side, conditions}]}
## Every function returns player-visible/GM lines; the game screen streams them.

signal changed  # combat state mutated — panels re-render

var _incap_re := RegEx.create_from_string("(?i)stunned|paralyz|unconscious|incapacitat|frozen|petrif|banished|turned|weary|surprised")


## True while a list of foes is still arriving. Drawing the board lays the field, and
## a field laid for the first goblin is the wrong size for the ogres behind it.
var mustering := false


func data() -> Dictionary:
	return GameState._merged("combat", {"active": false, "round": 1, "turn": 0, "combatants": []})


func save(c: Dictionary) -> void:
	_grid_stale = true
	GameState.save_kind("combat", c)
	if not mustering:
		changed.emit()


func active() -> bool:
	return bool(data().get("active", false))


func order(c: Dictionary) -> Array:
	var arr: Array = c.get("combatants", []).duplicate()
	arr.sort_custom(func(a, b): return int(a.get("init", 0)) > int(b.get("init", 0)))
	return arr


func current(c: Dictionary) -> Dictionary:
	var ord := order(c)
	return ord[int(c.get("turn", 0)) % ord.size()] if not ord.is_empty() else {}


## The table's difficulty rule, clamped sane. Scales foe HP and damage
## (attack bonus follows HP naturally — no double-dipping).
func difficulty() -> float:
	return clampf(float(GameState.rule("difficulty", 1.0)), 0.5, 2.0)


## Foes keep pace with the hero, +20% health a level, and the first four levels are a
## climb: a hero hits no harder until the fifth, so foes who were already at full health
## made level 3 the worst of all (BT-19: two bandits, 54% 58% 45% 56%, then 94%).
func _foe_pace() -> float:
	var lv := int(GameState.sheet().get("level", 1))
	return {1: 0.55, 2: 0.75, 3: 0.95, 4: 1.15}.get(lv, _full_pace())


func _full_pace() -> float:
	return 1.0 + 0.2 * (int(GameState.sheet().get("level", 1)) - 1)


func enemy_hp_guess(nm: String) -> int:
	var blk := stat_block(nm)
	if not blk.is_empty():
		return maxi(1, roundi(randi_range(int(blk["hp_lo"]), int(blk["hp_hi"])) \
			* _foe_pace() * difficulty()))
	var n := nm.to_lower()
	var hp: int
	if RegEx.create_from_string("(?i)dragon|giant|troll|ogre|golem|demon|wyvern|hydra|behemoth|titan|bear|owlbear|minotaur|elemental").search(n):
		hp = 30 + randi() % 20
	elif RegEx.create_from_string("(?i)knight|warrior|guard|bandit|mercenary|cultist|orc|gnoll|hobgoblin|zombie|ghoul|wolf|boar|construct|enforcer|brute|soldier").search(n):
		hp = 14 + randi() % 12
	elif RegEx.create_from_string("(?i)goblin|kobold|rat|bat|spider|imp|sprite|thug|snake|slime|skeleton|servitor|drone|scavenger").search(n):
		hp = 6 + randi() % 7
	else:
		hp = 12 + randi() % 8
	# Foes keep pace with the hero (+20%/level) and honor the table's rule.
	return maxi(1, roundi(hp * _foe_pace() * difficulty()))


## Bestiary tiers → real stat blocks: a matched entry stats its foe by tier
## (minor/standard/dire) instead of the name-regex guess — flavor WITH numbers.
const TIER_STATS := {
	"minor": {"hp_lo": 6, "hp_hi": 12, "ac": 12, "atk": 3, "dmg": "1d6+1"},
	"standard": {"hp_lo": 14, "hp_hi": 25, "ac": 13, "atk": 4, "dmg": "1d8+2"},
	"dire": {"hp_lo": 30, "hp_hi": 49, "ac": 15, "atk": 6, "dmg": "2d8+3"},
}


# ── What a body brings to the board ─────────────────────────────────────────
## Closed lists. A forged world invents creatures by the dozen and none of them
## carries a number, so the engine reads the words it was given and picks from
## these; a bestiary entry may name `size`, `speed` or `range` (feet) outright.
const SIZES := {"small": 1, "medium": 1, "large": 2, "huge": 3}   # squares a side
const SPEEDS := {"slow": 4, "steady": 6, "fast": 8}               # cells a turn
const SIZE_CAP := {"minor": "medium", "standard": "large"}        # a weak thing is never vast
const CASTERS := ["Wizard", "Sorcerer", "Warlock", "Druid", "Bard"]

var _huge_re := RegEx.create_from_string("(?i)colossal|gigantic|titan|leviathan|behemoth|hydra|galleon|dragon|(frost|fire|stone|hill|storm|ice) giant")
var _large_re := RegEx.create_from_string("(?i)large|hulking|massive|heavy|brute|ogre|troll|\\bgiant|golem|\\bmech|tank|bear\\b|minotaur|manticore|chimera|wyvern|treant|ankheg|horse")
var _small_re := RegEx.create_from_string("(?i)small|tiny|\\brats?\\b|\\bimp\\b|sprite|goblin|kobold|swarm|\\bbat\\b|gull|pigeon|\\bcat\\b|dainty|wisp")
var _slow_re := RegEx.create_from_string("(?i)\\bslow\\b|shambl|lumber|zombie|slime|golem|ponderous|creaking")
var _fast_re := RegEx.create_from_string("(?i)\\bfast|swift|wolf|hound|hover|\\bfly|flier|flyer|wings?\\b|\\bbat\\b|gull|drone|\\bdog\\b|horse|\\bdives?\\b|swoop|circles")
var _shooter_re := RegEx.create_from_string("(?i)archer|sniper|gunner|marksman|bowman|crossbow|rifle|shooter|turret|\\bmage|sorcer|shaman|witch|warlock|wizard|spitter|slinger|drone")
var _shoots_re := RegEx.create_from_string("(?i)\\bshoots?\\b|volley|\\bspits?\\b|arrows?\\b|\\bhurls?\\b|rains spikes|gunfire")
## Looked up once a fight: an enemy choosing a square asks hundreds of times, and
## each ask scanned the whole bestiary. Emptied whenever someone joins a fight, so
## a world still being forged is never remembered half-made.
var _trips_re := RegEx.create_from_string("(?i)\\bpounc|\\btrampl|\\bbowls? (you|them) over|\\bdrags? (you|them|prey) down|\\bgores?\\b|\\bknocks? (you|them) (down|flat)")
var _slows_re := RegEx.create_from_string("(?i)paraly[sz]|\\bnumb(s|ing|ed)?\\b|\\bwebs?\\b|\\bsticky|adhesive|\\bfreez|\\bfrost|\\btaser|\\bstuns?\\b")
var _scares_re := RegEx.create_from_string("(?i)\\bterrif|\\bdread|\\bnightmare|\\bhorrif")
## What a blow can leave behind, and the save that shrugs it off.
const CASTS := {      # "size" and "long" in squares
	"breath": {"shape": "cone", "size": 3, "long": 3, "save": "DEX", "half": true, "says": "breathes %s", "can": "Breathes %s"},
	"burst": {"shape": "ball", "size": 2, "long": 12, "save": "DEX", "half": true, "says": "sets off a burst of %s", "can": "Throws bursts of %s"},
	"bind": {"long": 12, "save": "STR", "dice": false, "says": "binds", "can": "Can bind you where you stand"},
	"mend": {"long": 12, "says": "mends", "can": "Mends its friends"},
}
## A creature nobody wrote `casts` for is read off its name, and a breath off its story.
var _casts_re := {"breath": RegEx.create_from_string("(?i)\\bbreathes (fire|frost|cold|acid|poison|lightning|flame)|\\bbreath weapon"),
	"mend": RegEx.create_from_string("(?i)\\bpriest|\\bshaman|\\bhealer|\\bmedic\\b|\\bacolyte|\\bsurgeon|\\bcleric"),
	"bind": RegEx.create_from_string("(?i)\\bwitch|\\bhag\\b|\\bdruid|\\bdryad|\\bweaver|\\bnetrunner|\\bhexer"),
	"burst": RegEx.create_from_string("(?i)\\bmage\\b|sorcer|wizard|warlock|\\bpyro|grenad|\\bbomb|\\brocket|necromancer|\\blich\\b")}
const LEAVES := {"prone": "STR", "slowed": "CON", "frightened": "WIS"}
## Who never runs, and who runs early. A bestiary entry may say so outright: `nerve`
## is "none" (there is nothing in it to break) or "low".
## A kind is read off the name: a hobgoblin's story mentions goblins.
var _steady_re := RegEx.create_from_string("(?i)golem|construct|automaton|\\bdrones?\\b|\\bmech\\b|robot|turret|\\booze|slime|\\bswarm|clockwork|elemental|\\bdemon")
var _craven_re := RegEx.create_from_string("(?i)scaveng|pickpocket|\\bthug|\\bgoblin|kobold|\\brats?\\b")
var _fearless_re := RegEx.create_from_string("(?i)mindless|fearless|\\bno fear|immune to fear|fanatic|\\bmachine\\b|animated")
var _timid_re := RegEx.create_from_string("(?i)coward|craven|skittish|\\bflees? (when|at|if|the moment)|\\bscatters? (when|at|if)|timid|brittle morale|panicky")
var _traits := {}
var _beasts := {}
var _props := {}


## → {size, span, speed (cells), range (cells, 0 = melee), reach}
func traits_of(nm: String) -> Dictionary:
	var ck := GameState.world_id() + "|" + nm
	if _traits.has(ck):
		return _traits[ck]
	var e := _beast(nm)
	var looks := "%s %s %s" % [nm, str(e.get("name", "")), str(e.get("desc", ""))]
	var acts := looks + " " + str(e.get("tactics", ""))
	var size := str(e.get("size", ""))
	if not SIZES.has(size):
		size = "huge" if _huge_re.search(looks) else ("large" if _large_re.search(looks) else "medium")
		var cap := str(SIZE_CAP.get(str(e.get("tier", "")), "huge"))
		if int(SIZES[size]) > int(SIZES[cap]):
			size = cap
		if int(SIZES[size]) == 1 and _small_re.search(looks):
			size = "small"
	var pace := str(e.get("speed", ""))
	if not SPEEDS.has(pace):
		pace = "slow" if _slow_re.search(acts) else ("fast" if _fast_re.search(acts) else "steady")
	var shoots: bool = _shooter_re.search(nm + " " + str(e.get("name", ""))) != null or _shoots_re.search(acts) != null
	@warning_ignore("integer_division")
	var rng := int(e.get("range", 60 if shoots else 0)) / FEET_PER_CELL
	var leaves := str(e.get("leaves", ""))
	if not e.has("leaves") and not shoots:
		leaves = "prone" if _trips_re.search(acts) else ("slowed" if _slows_re.search(acts) else ("frightened" if _scares_re.search(acts) else ""))
	var nerve := str(e.get("nerve", ""))
	if nerve == "":
		var ways := acts + " " + str(e.get("weakness", ""))
		var called := nm + " " + str(e.get("name", ""))
		nerve = "none" if _steady_re.search(called) or _fearless_re.search(ways) else ("low" if _craven_re.search(called) or _timid_re.search(ways) else "some")
	_traits[ck] = {"size": size, "nerve": nerve, "span": int(SIZES[size]), "speed": int(SPEEDS[pace]),
		"range": rng, "reach": 2 if size == "huge" else 1, "casts": _casts_of(nm, e, acts), "element": _damage_word(looks).replace("force", "fire"), "leaves": leaves if LEAVES.has(leaves) else ""}
	return _traits[ck]


## What magic, breath or machine it has besides its blow: a word of CASTS, or "".
func _casts_of(nm: String, e: Dictionary, acts: String) -> String:
	var says := str(e.get("casts", ""))
	if says == "" and not e.has("casts"):
		for k in _casts_re:
			if (_casts_re[k] as RegEx).search(acts if k == "breath" else nm + " " + str(e.get("name", ""))) != null:
				says = k
				break
	return says if CASTS.has(says) else ""


## The same five facts for anyone in the fight: hero, companion or foe.
func body(m: Dictionary) -> Dictionary:
	var id := str(m.get("id", ""))
	if id == "pc":
		var a := weapon_props(_pc_weapon_name())
		return {"size": Rules.heritage_size(str(GameState.sheet().get("race", ""))), "span": 1,
			"speed": pc_move_cells(), "range": int(a["range"]), "reach": int(a["reach"])}
	if id.begins_with("cmp") and has_cond(id, "beast"):
		return {"size": "medium", "span": 1, "speed": _pace(m, 8), "range": 0, "reach": 1}
	if id.begins_with("cmp"):
		var cls := str(m.get("cls", "Fighter"))
		return {"size": "medium", "span": 1, "speed": _pace(m, 6),
			"range": 16 if cls == "Ranger" else (12 if cls in CASTERS else 0), "reach": 1}
	var t := traits_of(str(m.get("name", "")))
	return t.merged({"speed": _pace(m, int(t["speed"]))}, true)


## `cells` of movement, after what its conditions take away.
func _pace(m: Dictionary, cells: int) -> int:
	for e in _fx(m, true):
		if e.has("still"):
			return 0
		if e.has("half"):
			@warning_ignore("integer_division")
			cells = maxi(1, cells / 2)
		if e.has("quick"):
			cells *= 2
	return cells


func combatant(id: String) -> Dictionary:
	for m in data().get("combatants", []):
		if str(m.get("id", "")) == id:
			return m
	return {}


func _incapable(m: Dictionary) -> bool:
	return m.get("conditions", []).any(func(cd): return _incap_re.search(_cond_name(cd)) != null)


func _cond_name(cd) -> String:
	return str(cd.get("name", cd) if cd is Dictionary else cd)


## What this fighter's conditions do, out of the closed list in `condition_fx`:
## attack / against / save ("adv", "dis"; against "near" helps from beside it and
## hinders from further off), crit (a blow from beside it is critical), still (cannot
## move), half (half its speed), wakes (ends when hurt), bless (a die on rolls and saves).
## `shown` is the word on the board. A spell's grip sits on the combatant, so it
## ends with the fight; the hero's lasting ones are on the sheet.
func _fx(m: Dictionary, sheet_too := false) -> Array:
	var all: Array = m.get("conditions", [])
	if sheet_too and str(m.get("id", "")) == "pc":
		all = all + GameState.sheet().get("conditions", [])
	var table: Dictionary = Rules.tables.get("condition_fx", {})
	return all.map(func(cd):
		var word := _cond_name(cd).to_lower().get_slice(" ", 0)
		var fx: Dictionary = table.get(word, {}).merged({"word": word, "shown": table.get(word, {}).get("shown", word)})
		return fx.merged({"bless": cd["bless"]}, true) if cd is Dictionary and cd.has("bless") else fx)


## "held, tangled", or "". Of what is on the hero's sheet only a `badge` belongs here.
func shown(m: Dictionary) -> String:
	var all := _fx(m)
	if str(m.get("id", "")) == "pc":
		all += _fx({"id": "pc"}, true).filter(func(e): return e.has("badge"))
	return ", ".join(all.map(func(e): return str(e["shown"])))


func has_cond(id: String, word: String) -> bool:
	return combatant(id).get("conditions", []).any(func(cd): return _cond_name(cd) == word)


func _inflict(id: String, word: String, nm: String, turns := 1) -> void:
	if word == "" or has_cond(id, word):
		return
	var once: bool = word in ["banished", "turned", "beast"]      # one save at most, and then only you letting go
	var cd := {"name": word, "by": nm, "from": "pc", "save": "WIS" if word == "frightened" else ("" if once else str(attack_of(combatant("pc"), nm)["save"])), "left": {"slowed": turns, "outlined": 2, "mocked": 1}.get(word, 100 if is_mark(nm) else 10)}
	if word == "beast":
		cd["soak"] = beast_soak()
	if word == "bardic":
		cd.merge({"bless": GameState._bard_die(GameState.sheet()), "save": "", "left": 100}, true)
		if str(GameState.sheet().get("subclass", "")) == "College of Valor":
			cd["valor"] = true
	if word == "haste" and id == "pc":      # you are quick from this moment
		var c := data()
		move_budget(c)["left"] = int(move_budget(c)["left"]) + pc_move_cells()
		save(c)
	_lay_on(id, cd)
	if word == "banished":
		var pos := positions()
		combatant(id)["was_at"] = pos.get(id, [0, 0])
		pos.erase(id)
		save_positions(pos)


## How much a friend turned into a beast can take before they are themselves again.
func beast_soak() -> int:
	return 10 + 4 * int(GameState.sheet().get("level", 1))


## A condition is over. Haste leaves its owner worn out for a turn, and whoever was
## banished stands where they stood.
func _over(id: String, word: String, turns := 0) -> void:
	var m := combatant(id)
	if word == "haste" and int(m.get("hp", 0)) > 0:
		_lay_on(id, {"name": "weary", "by": "the crash", "from": "", "save": "", "left": turns if turns > 0 else 1 + int(str(current(data()).get("id", "")) == id)})
	elif word == "banished" and m.has("was_at"):
		var pos := positions()
		pos[id] = _free_seat(m["was_at"], _standing_seats(), int(body(m)["span"]))
		m.erase("was_at")
		save(data())
		save_positions(pos)


func _standing_seats() -> Dictionary:
	var pos := positions()
	var up := {}
	for k in pos:
		if int(combatant(str(k)).get("hp", 0)) > 0:
			up[k] = pos[k]
	return up


func _lay_on(id: String, cd: Dictionary) -> void:
	var c := data()
	combatant(id)["conditions"] = combatant(id).get("conditions", []) + [cd]
	save(c)


func _save_mod(id: String, ability: String) -> int:
	return aura(id) + (Rules.check_mod(GameState.sheet(), {"skill": "saving throw", "ability": ability}) if id == "pc" else _foe_save(combatant(id)))


## Aura of Protection: your CHA on the saves of everyone of yours within 10 ft, and on yours.
func aura(id: String) -> int:
	if not GameState.has_trait("Aura of Protection") or not _beside(id):
		return 0
	return maxi(1, Rules.ability_mod(int(GameState.sheet()["abilities"].get("CHA", 10))))


## One of yours, within 10 ft of you and you on your feet: where a paladin's auras reach.
func _beside(id: String) -> bool:
	return combatant(id).get("side") == "ally" and int(GameState.sheet()["hp"]) > 0 and not _incapable(combatant("pc")) \
		and gap(cells_of("pc"), cells_of(id)) * FEET_PER_CELL <= 10


## Fear finds no hold on this one: Aura of Courage, the Oath of Devotion, or a monk's own calm.
func fearless(id: String) -> bool:
	if id == "pc" and GameState.has_trait("Stillness of Mind"):
		return true
	return (GameState.has_trait("Aura of Courage") or str(GameState.sheet().get("subclass", "")) == "Oath of Devotion") and _beside(id)


## A blow that landed may leave its mark: a save, or down, slowed, or afraid of it.
## Whoever has shaken a foe's fear off is not afraid of that one again. → what to say
func _leave_mark(att: Dictionary, id: String, a := {}) -> String:
	if a.is_empty():
		a = attack_of(att)
	var word := str(a["leaves"])
	var m := combatant(id)
	var from := str(att.get("id", ""))
	if word == "" or int(m.get("hp", 0)) <= 0 or has_cond(id, word) or (word == "frightened" and (m.get("braved", []).has(from) or (fearless(id) and not GameState.has_trait("Stillness of Mind")))):
		return ""
	var f := {"mode": "", "save_mod": _save_mod(id, LEAVES[word]), "dc": 8 + int(a["mod"]), "bless": 4 if has_cond(id, "bless") else 0}
	if id == "pc" and ((word == "frightened" and GameState.has_trait("Brave")) or (LEAVES[word] == "STR" and GameState.raging())):
		f["mode"] = "adv"
	elif LEAVES[word] == "STR" and _fx(m, true).any(func(e): return str(e.get("save", "")) == "dis"):
		f["mode"] = "dis"
	var sv := _save(f, id)
	var head := "\n*%s — %s save %s %+d = **%d** vs %d → " % [_named(m), LEAVES[word], sv["text"], int(f["save_mod"]), int(sv["total"]), int(f["dc"])]
	if bool(sv["saved"]):
		return head + {"prone": "keeps their feet.*", "slowed": "shakes it off.*", "frightened": "holds their nerve.*"}[word]
	_lay_on(id, {"name": "prone"} if word == "prone" else {"name": word, "by": "the fear" if word == "frightened" else "", "from": from,
		"save": LEAVES[word] if word == "frightened" else "", "dc": int(f["dc"]), "left": 3 if word == "frightened" else 1})
	return head + {"prone": "**knocked down**.*", "slowed": "**slowed**.*", "frightened": "**frightened** of %s.*" % _named(att).replace("The ", "the ")}[word]


## Back on its feet, if it was down and can move at all. → true if it was
func _get_up(id: String) -> bool:
	var m := combatant(id)
	var down := func(cd): return _cond_name(cd).to_lower().get_slice(" ", 0) == "prone"
	var s := GameState.sheet() if id == "pc" else {}
	if int(m.get("hp", 0)) <= 0 or not (m.get("conditions", []) + s.get("conditions", [])).any(down) or int(body(m)["speed"]) <= 0:
		return false
	m["conditions"] = m.get("conditions", []).filter(func(cd): return not down.call(cd))
	if id == "pc" and s.get("conditions", []).any(down):
		s["conditions"] = s["conditions"].filter(func(cd): return not down.call(cd))
		GameState.set_sheet(s)
	save(data())
	return true


## Whoever `id` is afraid of and will not go nearer to.
func dreads(id: String) -> Array:
	return combatant(id).get("conditions", []).filter(func(cd):
		return cd is Dictionary and _cond_name(cd) == "frightened" and int(combatant(str(cd.get("from", ""))).get("hp", 0)) > 0).map(func(cd): return str(cd["from"]))


## Whoever a spell has hold of tries to tear free at the end of its own turn. → what to say
func shake_off(id: String) -> String:
	var m := combatant(id)
	var out: Array[String] = []
	if int(m.get("hp", 0)) <= 0:
		return ""
	var kept: Array = []
	var done: Array = []
	for cd in m.get("conditions", []):
		if cd is Dictionary and cd.has("by"):
			var word := str(_fx({"conditions": [cd]})[0]["shown"])
			cd["left"] = int(cd.get("left", 10)) - 1
			var free: bool = int(cd["left"]) <= 0 or (_cond_name(cd) == "frightened" and fearless(id))
			if str(cd.get("save", "")) != "" and not free:
				var f := {"mode": "", "save_mod": _save_mod(id, str(cd["save"])), "dc": int(cd.get("dc", Rules.spell_save_dc(GameState.sheet()))), "bless": 4 if has_cond(id, "bless") else 0}
				var sv := _save(f, id)
				free = free or bool(sv["saved"])
				out.append("*%s fights %s — %s %+d = **%d** vs DC %d → %s.*" % [_named(m), cd["by"], sv["text"], int(f["save_mod"]), int(sv["total"]), int(f["dc"]),
					"no longer %s" % word if free else "still %s" % word])
			elif free and _cond_name(cd) != "slowed":   # that one is over with the turn it slowed
				out.append("*%s is no longer %s.*" % [_named(m), word])
			if free:
				if _cond_name(cd) == "frightened":
					m["braved"] = m.get("braved", []) + [cd.get("from", "")]
				done.append(_cond_name(cd))
				continue
		kept.append(cd)
	m["conditions"] = kept
	save(data())
	for word in done:
		_over(id, word, 1)
	return "\n".join(out)


## The one spell you are keeping up, or "" — also once nobody is left in its grip.
func holding() -> String:
	var nm := str(data().get("_conc", ""))
	return nm if is_mark(nm) or not _zone_of(nm).is_empty() or data().get("combatants", []).any(func(m): return int(m.get("hp", 0)) > 0 and m.get("conditions", []).any(func(cd): return cd is Dictionary and str(cd.get("by", "")) == nm)) else ""


## It ends, and so does its grip on everyone. → what to say
func _let_go() -> String:
	var nm := holding()
	if nm == "":
		return ""
	var c := data()
	c["_conc"] = ""
	c["zones"] = zones().filter(func(z): return str(z["spell"]) != nm)
	var freed: Array = []
	for m in c["combatants"]:
		for cd in m.get("conditions", []):
			if cd is Dictionary and str(cd.get("by", "")) == nm:
				freed.append([str(m["id"]), _cond_name(cd)])
		m["conditions"] = m.get("conditions", []).filter(func(cd): return not (cd is Dictionary and str(cd.get("by", "")) == nm))
	save(c)
	for f in freed:
		_over(f[0], f[1])
	return "\n*Your %s ends.*" % nm


func _foe_save(m: Dictionary) -> int:
	return Rules.foe_save_mod(str(_beast(str(m.get("name", ""))).get("tier", "standard")))


## Stunning Strike, paid for when it lands, once a turn: a CON save, or its next turn is lost.
func _stun(id: String) -> String:
	if not GameState.spend_stamina("stun"):
		return ""
	var c := data()
	_budget(c)["stunned"] = true
	save(c)
	set_way("")
	var s := GameState.sheet()
	var f := {"mode": "", "save_mod": _save_mod(id, "CON"), "dc": 8 + Rules.prof_bonus(s) + Rules.ability_mod(int(s["abilities"].get("WIS", 10))), "bless": 0}
	var sv := _save(f)
	if not bool(sv["saved"]) and not has_cond(id, "stunned"):
		_lay_on(id, {"name": "stunned", "by": "your blow", "from": "pc", "save": "", "left": 1})
	return "\n*%s — CON save %s %+d = **%d** vs %d → %s.*" % [_named(combatant(id)), sv["text"], int(f["save_mod"]), int(sv["total"]), int(f["dc"]), "shakes it off" if bool(sv["saved"]) else "**stunned**"]


## Evasion: what others take half of, you slip; what others take whole, you take half of.
func _slip(id: String, a: Dictionary, saved: bool, dmg: int) -> int:
	if id != "pc" or str(a["save"]) != "DEX" or not GameState.has_trait("Evasion") or _incapable(combatant("pc")):
		return dmg
	@warning_ignore("integer_division")
	return 0 if saved else dmg / 2


## Everyone standing on the other side.
func hostiles(id: String) -> Array:
	var side := str(combatant(id).get("side", ""))
	return data().get("combatants", []).filter(func(m):
		return str(m.get("side", "")) != side and int(m.get("hp", 0)) > 0 and not m.has("was_at"))


## Trained hands: nothing on you heavier than leather, and no shield.
func martial() -> bool:
	if GameState.in_form() or not GameState.has_trait("Martial Arts"):
		return false
	var worn: Dictionary = GameState.inv().get("equipped", {})
	return int(GameState.item_by_id(str(worn.get("armor", ""))).get("acBonus", 0)) < 3 \
		and not (str(worn.get("shield", "")) + str(GameState.item_by_id(str(worn.get("offhand", ""))).get("name", ""))).to_lower().contains("shield")


## Blows your hands still have this turn, on top of your action: one for your bonus
## action, or the two a flurry bought.
func hands(b: Dictionary) -> int:
	return int(b.get("fists", 0 if bool(b.get("bonusUsed", false)) else 1)) if martial() else 0


## Your next blow is one of those.
func _bare() -> bool:
	var c := data()
	if not bool(c.get("active", false)) or str(current(c).get("id", "")) != "pc":
		return false
	var b := _budget(c)
	return int(b["attacksLeft"]) <= 0 and not _quick(b) and hands(b) > 0


func _pc_weapon() -> Dictionary:
	if _bare():
		return {}
	return GameState.item_by_id(str(GameState.inv().get("equipped", {}).get("weapon", "")))


func _pc_weapon_name() -> String:
	var w := _pc_weapon()
	return str(w.get("name", "bare fists")) if not w.is_empty() else "bare fists"


func stat_block(nm: String) -> Dictionary:
	return TIER_STATS.get(str(_beast(nm).get("tier", "")), {})


func _beast(nm: String) -> Dictionary:
	var ck := GameState.world_id() + "|" + nm
	if not _beasts.has(ck):
		_beasts[ck] = bestiary_for(nm)
	return _beasts[ck]


func bestiary_for(nm: String) -> Dictionary:
	# The active world's own compiled creatures take precedence — a world monster
	# should read as itself, not fall through to a generic global entry.
	for kin in [Compiler.creatures_for(GameState.world_id()), Rules.bestiary]:
		var best := {}
		var most := 0
		for e in kin:
			var n := _beast_match(nm.to_lower(), e)
			if n > most:
				most = n
				best = e
		if not best.is_empty():
			return best
	return {}


## How much of the name this creature accounts for; the most wins, or a Zombie Hound
## is a Zombie. It must start a word: a Hobgoblin is no goblin, nor an enfORCer an orc.
func _beast_match(name_lower: String, e: Dictionary) -> int:
	var most := 0
	for call_it in [str(e.get("slug", "")).replace("-", " ").replace("_", " "), str(e.get("name", "")).to_lower()]:
		if call_it != "" and (" " + name_lower.replace("-", " ")).contains(" " + call_it.replace("-", " ")):
			most = maxi(most, call_it.length())
	# "I attack the toad", when the player forged a Candle Toad: theirs is meant.
	var last := str(e.get("name", "")).to_lower().get_slice(" ", str(e.get("name", "")).get_slice_count(" ") - 1)
	if most == 0 and bool(e.get("made", false)) and last.length() > 2 and last in name_lower.split(" "):
		most = last.length()
	return most


func weapon_dmg_type(nm: String) -> String:
	var n := nm.to_lower()
	if RegEx.create_from_string("(?i)mace|club|hammer|maul|staff|quarterstaff|flail|fist|bare|cudgel|baton|wrench|pipe").search(n):
		return "bludgeoning"
	if RegEx.create_from_string("(?i)dagger|spear|pike|arrow|bow|crossbow|rapier|dart|lance|pick|needle|stiletto|bolt|bullet|gun|pistol|rifle").search(n):
		return "piercing"
	if RegEx.create_from_string("(?i)torch|flame|fire|brand").search(n):
		return "fire"
	return "slashing"


## Effective range in cells; a shot past it is taken at disadvantage out to
## three times that. First match wins, so the long arms come before "bow"/"gun".
const RANGES := [["longbow|rifle|sniper|railgun|musket|arquebus", 24], ["bow|carbine|launcher", 16],
	["shotgun|scatter|dart|javelin|throwing|thrown|bola|harpoon|\\bfrag\\b|\\bcharge\\b|\\bdisc\\b", 5],
	["pistol|revolver|blaster|smg|gun\\b|\\bsling|sidearm", 10]]


func weapon_props(nm: String) -> Dictionary:
	if not _props.has(nm):
		_props[nm] = _read_props(nm)
	return _props[nm]


func _read_props(nm: String) -> Dictionary:
	var n := nm.to_lower()
	var versatile := ""
	for pair in [["longsword", "1d10"], ["battleaxe", "1d10"], ["warhammer", "1d10"], ["quarterstaff", "1d8"], ["trident", "1d8"], ["spear", "1d8"], ["staff", "1d8"]]:
		if n.contains(pair[0]):
			versatile = pair[1]
			break
	var rng := 0
	for r in RANGES:
		if RegEx.create_from_string("(?i)" + str(r[0])).search(n) != null:
			rng = int(r[1])
			break
	return {
		"die": Rules.weapon_die(nm), "versatile": versatile,
		"ranged": rng > 0, "range": rng,
		"reach": 2 if RegEx.create_from_string("(?i)halberd|glaive|\\bpike|\\bwhip|\\blance").search(n) != null else 1,
		"finesse": RegEx.create_from_string("(?i)dagger|rapier|shortsword|whip|scimitar|blade|estoc").search(n) != null,
		"heavy": RegEx.create_from_string("(?i)greatsword|greataxe|maul|halberd|glaive|pike|claymore|heavy crossbow").search(n) != null,
	}


var _dice_re := RegEx.create_from_string("(\\d+)d(\\d+)([+-]\\d+)?")


func _dice_expr(expr: String) -> Dictionary:
	var m := _dice_re.search(expr)
	if m == null:
		return {"n": 1, "sides": 4, "mod": 0}
	return {"n": int(m.get_string(1)), "sides": int(m.get_string(2)),
		"mod": int(m.get_string(3)) if m.get_string(3) != "" else 0}


## Start a fight (or reinforce a running one). → player-visible line.
func enter(enemy: String) -> String:
	_traits.clear()
	_beasts.clear()
	var c := data()
	if bool(c.get("active", false)):
		add_foe(enemy)
		return ""
	var s := GameState.sheet()
	var inv := GameState.inv()
	var pc := {"id": "pc", "name": str(s.get("name", "You")), "hp": int(s.get("hp", 10)),
		"hpMax": int(s.get("hpMax", 10)), "ac": Rules.eff_ac(s, inv),
		"init": int(Rules.roll_d20("adv" if GameState.has_trait("Feral Instinct") else "")["roll"]) + Rules.ability_mod(int(s["abilities"].get("DEX", 10))) \
			+ (5 if s.get("feats", []).has("Alert") else 0),
		"side": "ally", "conditions": []}
	var combatants: Array = [pc]
	var i := 0
	for cmp in s.get("companions", []):
		var chp := int(cmp.get("hp", cmp.get("hpMax", 1)))
		combatants.append({"id": "cmp%d" % i, "name": str(cmp.get("name", "Ally")), "hp": maxi(1, chp),
			"hpMax": int(cmp.get("hpMax", maxi(chp, 1))), "ac": int(cmp.get("ac", 12)),
			"init": randi_range(1, 20), "side": "ally", "conditions": [], "cls": str(cmp.get("cls", "Fighter"))})
		i += 1
	var hp0 := enemy_hp_guess(enemy)
	combatants.append({"id": "e1_" + enemy.replace(" ", ""), "name": enemy, "hp": hp0, "hpMax": hp0,
		"ac": stat_block(enemy).get("ac", 12), "init": randi_range(1, 20), "side": "enemy", "conditions": []})
	save({"active": true, "round": 1, "turn": 0, "combatants": combatants})
	return "*Combat — %s!*" % enemy


func add_foe(enemy: String) -> void:
	var c := data()
	if enemy == "" or enemy == "Enemy":
		return
	for x in c["combatants"]:
		if x.get("side") == "enemy" and str(x.get("name", "")).nocasecmp_to(enemy) == 0:
			return
	var hp := enemy_hp_guess(enemy)
	var holder := str(current(c).get("id", ""))
	c["combatants"].append({"id": "e%d_%s" % [c["combatants"].size(), enemy.replace(" ", "")],
		"name": enemy, "hp": hp, "hpMax": hp, "ac": stat_block(enemy).get("ac", 12), "init": randi_range(1, 20),
		"side": "enemy", "conditions": []})
	# Reinforcements re-sort the order; the turn stays with whoever holds it. In the
	# opening moment nobody does yet, and the quickest of them all goes first.
	if int(c.get("round", 1)) > 1 or int(c.get("turn", 0)) > 0 or c.has("_pcb") or c.has("_done"):
		var ids: Array = order(c).map(func(m): return str(m.get("id", "")))
		c["turn"] = maxi(0, ids.find(holder))
	save(c)


func _budget(c: Dictionary) -> Dictionary:
	var s := GameState.sheet()
	var attacks := 2 if s.get("features", []).any(func(f): return str(f).matchn("*extra attack*")) else 1
	if not (c.get("_pcb") is Dictionary) or int(c["_pcb"].get("round", -1)) != int(c["round"]):
		c["_pcb"] = {"round": int(c["round"]), "attacksLeft": attacks, "attacksMax": attacks}
	return c["_pcb"]


## Your weapon attack. Legality, odds and damage are the forecast's; this spends
## the action, rolls it and says so.
## → {msg, fell, won, spent} — spent=false means the swing never happened, and a
## swing you were never allowed to make costs nothing.
func player_attack(target_id: String) -> Dictionary:
	var c := data()
	var foe := combatant(target_id)
	if foe.is_empty() or int(foe.get("hp", 0)) <= 0:
		return {"msg": "", "fell": false, "won": false, "spent": true}
	if str(current(c).get("id", "")) != "pc":
		return {"msg": "*It is not your turn.*", "fell": false, "won": false, "spent": false}
	var f := forecast("pc", target_id)
	if not bool(f["ok"]):
		return {"msg": "*%s*" % f["why"], "fell": false, "won": false, "spent": false}
	c["mark"] = target_id      # who a companion told to hit your target goes for
	var b := _budget(c)
	if spent(""):
		return {"msg": "*Your %s is spent this turn.*" % ("bonus action" if way() == "shove" else "action"), "fell": false, "won": false, "spent": false}
	var how := way()
	if Rules.STAMINA_COST.has(how) and how != "stun" and not GameState.spend_stamina(how):
		set_way("")
		return {"msg": "*You are too spent for that.*", "fell": false, "won": false, "spent": false}
	if how == "shove":
		b["bonusUsed"] = true
	elif b.has("more"):
		b.erase("more")
	elif _quick(b):
		b["quickUsed"] = true
	elif int(b["attacksLeft"]) <= 0:      # your hands
		b["fists"] = hands(b) - 1
		b["bonusUsed"] = true
	else:
		b["attacksLeft"] = int(b["attacksLeft"]) - 1
	if how == "reckless":      # it helps every blow of yours this turn, and every blow at you until the next
		c["_stance"] = c.get("_stance", {}).merged({"reckless": true}, true)
	if c.get("_stance", {}).has("unseen"):      # good for one blow; `f` has it already
		c["_stance"].erase("unseen")
	save(c)
	set_way("" if how == "shove" else how)   # a hard blow stays chosen while you can pay for the next
	if how == "shove":
		return _shove(target_id, f)
	var a: Dictionary = f["atk"]
	var r := _roll(f)
	var turned := ""
	if how == "lucky" and not bool(r["hit"]):
		GameState.spend_use("Lucky")
		turned = "%s, and **luck** says again: " % r["text"]
		r = _roll(f)
	elif how == "guided" and bool(r["hit"]) and not bool(r["crit"]) and int(r["total"]) - 10 < int(f["ac"]):
		GameState.spend_use("Channel Divinity")
		turned = "a miss, but your god **guides your hand**: "
	r["text"] = turned + str(r["text"])
	if not can_pay(how):
		set_way("")
	_spend_inspiration("pc", target_id)
	var vs_ac := (" vs AC %d%s" % [int(f["ac"]), _cover_tag(f)]) if foe.get("ac") != null else ""
	var head := "You %s the %s with your %s — %s %+d = **%d**%s" % [{"hard": "strike hard at", "reckless": "strike recklessly at", "allout": "put everything into a blow at", "smite": "bring your oath down on"}.get(how, "attack"), foe["name"], a["name"], r["text"], int(a["mod"]), int(r["total"]), vs_ac]
	var out := {"fell": false, "won": false, "spent": true, "roll": int(r["roll"]), "caption": "Attack — %s" % a["name"]}
	if not bool(r["hit"]):
		out["msg"] = "*%s%s → a miss.*" % [head, " — a FUMBLE" if int(r["roll"]) == 1 else ""]
	else:
		_use_extras(a)
		var h := _hurt(target_id, int(r["dmg"]))
		out["fell"] = h["fell"]
		out["won"] = h["won"]
		out["msg"] = "*%s%s → **%d damage**%s%s%s.*" % [head,
			" — **CRITICAL HIT%s!**" % (" (Champion)" if int(r["roll"]) == 19 else "") if bool(r["crit"]) else "",
			int(r["dmg"]), _type_tag(a), "".join(a["extras"].map(func(e): return ", %s" % e["why"])), h["left"]]
		if not bool(h["fell"]):
			out["msg"] += _leave_mark(combatant("pc"), target_id, a)
			if how == "stun":
				out["msg"] += _stun(target_id)
	if not bool(out["fell"]) and not bool(a["ranged"]):
		var off := offhand_followup(target_id, _budget(data()))
		if str(off.get("msg", "")) != "":
			out["msg"] = str(out["msg"]) + "\n" + str(off["msg"])
			out["fell"] = off["fell"]
			out["won"] = off["won"]
	return out


func _cover_tag(f: Dictionary) -> String:
	var n := 0 if bool(f["atk"]["pierce"]) else int(COVER_AC.get(f["cover"], 0))
	return " (+%d cover)" % n if n > 0 else ""


func _type_tag(a: Dictionary) -> String:
	if is_equal_approx(float(a["mult"]), 2.0):
		return " — **vulnerable to %s!**" % a["type"]
	return " *(resists %s)*" % a["type"] if is_equal_approx(float(a["mult"]), 0.5) else ""


## Two-weapon fighting: a light off-hand weapon grants a bonus strike — no
## positive ability mod to its damage (that's the trade). Once per round.
func offhand_followup(target_id: String, budget: Dictionary) -> Dictionary:
	var out := {"msg": "", "fell": false, "won": false}
	if bool(budget.get("bonusUsed", false)):
		return out
	var s := GameState.sheet()
	var inv := GameState.inv()
	var main := GameState.item_by_id(str(inv.get("equipped", {}).get("weapon", "")))
	var off := GameState.item_by_id(str(inv.get("equipped", {}).get("offhand", "")))
	if off.is_empty() or main.is_empty() or martial():      # those hands have their own second blow
		return out
	var main_props := weapon_props(str(main.get("name", "")))
	var off_props := weapon_props(str(off.get("name", "")))
	var light_re := RegEx.create_from_string("(?i)dagger|shortsword|handaxe|hatchet|scimitar|club|sickle|knife")
	if light_re.search(str(main.get("name", ""))) == null or light_re.search(str(off.get("name", ""))) == null:
		return out
	budget["bonusUsed"] = true
	var c := data()
	save(c)
	var foe := {}
	for x in c["combatants"]:
		if str(x.get("id", "")) == target_id:
			foe = x
	if foe.is_empty() or int(foe.get("hp", 0)) <= 0:
		return out
	var dex := Rules.ability_mod(int(s["abilities"].get("DEX", 10)))
	var strn := Rules.ability_mod(int(s["abilities"].get("STR", 10)))
	var abil_mod: int = dex if (off_props["finesse"] and dex > strn) else strn
	var mod: int = abil_mod + Rules.prof_bonus(s)
	var roll := randi_range(1, 20)
	var total := roll + mod
	var target_ac := int(foe["ac"]) if foe.get("ac") != null else 12
	var crit := roll == 20
	if not crit and (roll == 1 or total < target_ac):
		out["msg"] = "*Off-hand %s — d20 %d %+d = %d → misses.*" % [str(off.get("name", "")), roll, mod, total]
		return out
	var de := _dice_expr(str(off.get("dmg", off_props["die"])))
	var dmg: int = int(de["mod"]) + mini(0, abil_mod)
	for i in int(de["n"]) * (2 if crit else 1):
		dmg += randi_range(1, int(de["sides"]))
	if has_cond(target_id, "marked") or has_cond(target_id, "hexed"):
		dmg += randi_range(1, 6)
	dmg = maxi(1, dmg)
	var h := _hurt(target_id, dmg)
	out["msg"] = "*Off-hand %s%s → **%d damage**%s.*" % [str(off.get("name", "")),
		" — **CRIT!**" if crit else "", dmg, h["left"]]
	out["fell"] = h["fell"]
	out["won"] = h["won"]
	return out


## The nearest square to `cell` this body fits on, clear of everyone in `pos`,
## and — when `home` is given — one the hero can walk to, `least` squares' walk away.
## Nowhere at all: `cell` itself, or [] when the caller has somewhere else to try.
func _free_seat(cell: Array, pos: Dictionary, span := 1, home := {}, least := 0, or_none := false, most := 999) -> Array:
	# R10 — search the whole board in rings, not just this column. A column-only
	# scan strands a combatant on rock whenever its own column is solid, which
	# is most of them in a cave.
	var taken := {}
	for id in pos:
		var wide := int(body(combatant(str(id))).get("span", 1))
		# A side comes on in loose order: shoulder to shoulder, an ogre hides a wolf.
		var loose := int(least > 0)
		for c in footprint([int(pos[id][0]) - loose, int(pos[id][1]) - loose], wide + loose * 2):
			taken[Vector2i(c[0], c[1])] = true
	for r in range(0, maxi(field_size().x, field_size().y)):
		for dx in range(-r, r + 1):
			for dy in range(-r, r + 1):
				if maxi(absi(dx), absi(dy)) != r:
					continue
				var cand := [int(cell[0]) + dx, int(cell[1]) + dy]
				if not can_stand(cand, span) or (not home.is_empty() and int(home.get(Vector2i(cand[0], cand[1]), -1)) < least):
					continue
				if most < 999 and (int(home.get(Vector2i(cand[0], cand[1]), 999)) > most or not has_los(pos["pc"], cand)):
					continue
				if least > 0 and distance(cand, pos["pc"]) < mini(5, least - 1) + span:   # a long walk round, but only a wall away
					continue
				if footprint(cand, span).any(func(c): return taken.has(Vector2i(c[0], c[1]))):
					continue
				return cand
	return [] if or_none else cell


## ✦ Cast a damaging spell at a foe: a spell attack against AC, or a save against
## your DC, under the same reach, sight and cover as a weapon. Dice and save come
## from the spell's own description. Spends the whole action and the slot.
func player_spell(target_id: String, nm: String) -> Dictionary:
	var foe := combatant(target_id)
	if foe.is_empty() or int(foe.get("hp", 0)) <= 0:
		return {"msg": "", "fell": false, "won": false, "spent": true}
	if shape_of(nm) != "":
		return player_blast(nm, cell_of(target_id))
	var f := forecast("pc", target_id, nm)
	var ended := would_end(nm)
	var again := called(nm)
	var no := _pay_for(nm, str(f["why"]))
	if no != "":
		return {"msg": no, "fell": false, "won": false, "spent": false}
	if stays(nm) == "calls" and not again:      # it hangs in the air, and strikes again for nothing
		_lay_zone(nm, {"hit": [], "cells": {}})
	save(data().merged({"mark": target_id}, true))
	_twinned(target_id)
	ended += _surged(nm)
	var a: Dictionary = f["atk"]
	if is_mark(nm):
		_inflict(target_id, does(nm), nm)
		return {"msg": "✦ *You cast **%s** on the %s: +1d6 on every hit of yours.*%s" % [nm, foe["name"], ended], "fell": false, "won": false, "spent": true}
	if str(a["save"]) != "":
		var sv := _save(f)
		var saved: bool = sv["saved"]
		var head := "✦ *You cast **%s** — the %s's %s save: %s %+d = **%d** vs DC %d → " % [
			nm, foe["name"], a["save"], sv["text"], int(f["save_mod"]), int(sv["total"]), int(f["dc"])]
		var grip := does(nm)
		if grip != "" and not saved:
			_inflict(target_id, grip, nm)
		if not saved and str(a["leaves"]) != "":
			_inflict(target_id, str(a["leaves"]), nm)
		if not bool(a["dice"]):
			return {"msg": head + ("resists.*" if saved else ("**%s**.*" % _shown_word(grip) if grip != "" else "is caught in it.*")) + ended, "fell": false, "won": false, "spent": true}
		var dmg := _damage(a)
		if saved:
			@warning_ignore("integer_division")
			dmg = dmg / 2 if bool(a["half"]) else 0   # a save halves (Fireball) or negates
		var hs := _hurt(target_id, dmg)
		return {"msg": head + "%s, **%d %s damage**%s%s.*" % ["saves" if saved else "fails", dmg, a["type"], _type_tag(a), hs["left"]] + ended,
			"fell": hs["fell"], "won": hs["won"], "spent": true}
	var r := _roll(f)
	_spend_inspiration("pc", target_id)
	var cast := "You cast **%s**" % nm
	if Rules.spell_named(nm).has("rays"):
		cast += ", %d %s left," % [rays_left(nm), "ray" if rays_left(nm) == 1 else "rays"] if rays_left(nm) > 0 else ", the last ray,"
	var how := "the darts strike unerringly" if bool(a["auto"]) else "%s %+d = **%d** vs AC %d%s" % [r["text"], int(a["mod"]), int(r["total"]), int(f["ac"]), _cover_tag(f)]
	if not bool(r["hit"]):
		return {"msg": "✦ *%s at the %s — %s → the spell goes wide.*" % [cast, foe["name"], how] + ended, "fell": false, "won": false, "spent": true}
	var h := _hurt(target_id, int(r["dmg"]))
	if not bool(h["fell"]):
		_inflict(target_id, str(a["leaves"]), nm)
	return {"msg": "✦ *%s at the %s — %s → **%d %s damage**%s%s%s%s.*" % [cast, foe["name"], how, int(r["dmg"]), a["type"], _type_tag(a), "".join(a["extras"].map(func(e): return ", %s" % e["why"])), h["left"],
			", and it is **%s**" % _shown_word(str(a["leaves"])) if str(a["leaves"]) != "" and not bool(h["fell"]) else ""] + ended,
		"fell": h["fell"], "won": h["won"], "spent": true}


## Everything a cast needs before it happens, asked BEFORE the slot is spent: a
## spell you could not aim (`why`) costs nothing. → "" and it is paid for, or why not.
func _pay_for(nm: String, why: String) -> String:
	var c := data()
	if str(current(c).get("id", "")) != "pc":
		return "✦ *It is not your turn.*"
	var b := _budget(c)
	if spent(nm):
		return "✦ *Your %s is spent this turn.*" % ("bonus action" if _bonus(nm) else "action")
	if why != "":
		return "✦ *%s*" % why
	if rays_left(nm) > 0:      # the rest of what you have already paid for
		c["_rays"]["left"] = rays_left(nm) - 1
		save(c)
		set_bend("")
		return ""
	var again := called(nm)
	var effort: bool = Rules.STAMINA_COST.has(nm)      # Shadow Step is legs, not mana
	if effort and not GameState.spend_stamina(nm):
		return "You are too spent for that."
	var given: bool = does(nm) == "bardic"
	if given and GameState.feature_uses_left(nm) <= 0:
		return "%s is spent until you rest." % nm
	if bend() != "" and not bend() in bends(nm):
		return "✦ *Too little %s for that.*" % GameState.mana_word()
	var extra := bend_price(nm, power())
	var cast := "again" if again or effort or given else GameState.cast_spell(nm, power())
	if cast == "" or cast.begins_with("✋"):
		return cast.trim_prefix("✋ ")
	if given:
		GameState.spend_use(nm)
	if extra > 0:
		GameState.set_sheet(GameState.sheet().merged({"mana": int(GameState.sheet()["mana"]) - extra}, true))
	if _bonus(nm):
		b["bonusUsed"] = true
	else:
		b["attacksLeft"] = maxi(0, int(b["attacksLeft"]) - int(b["attacksMax"]))  # casting is a whole action; a surge leaves you another
	if rays(nm) > 0:
		c["_rays"] = {"spell": nm, "left": rays(nm) - 1, "turn": _turn_key(c)}
	save(c)
	if not again and bool(Rules.spell_named(nm).get("conc", false)):
		_let_go()
		c = data()
		c["_conc"] = nm
		save(c)
	if bend() == "quick":
		set_bend("")
	return ""


## Wild Magic: once you have ridden the tides, your next real spell goes strange, and
## the tides are yours again.
func _surged(nm: String) -> String:
	if not GameState.has_trait("Tides of Chaos") or GameState.feature_uses_left("Tides of Chaos") > 0 or int(Rules.spell_named(nm).get("level", 0)) == 0 \
			or data().get("_tides", false) or rays_left(nm) > 0 and bend() != "twin":
		return ""
	var s := GameState.sheet()
	s["featUses"].erase("Tides of Chaos")
	GameState.set_sheet(s)
	var what := ""
	match randi_range(1, 7):
		1:
			what = _mend("pc", randi_range(1, 8) + randi_range(1, 8))
		2:
			s["mana"] = mini(Rules.mana_max(s), int(s["mana"]) + 4)
			GameState.set_sheet(s)
			what = "4 %s come back to you" % GameState.mana_word()
		3:
			_hurt_pc(mini(randi_range(1, 8), int(s["hp"]) - 1))
			what = "it burns your own fingers (%d/%d left)" % [int(GameState.sheet()["hp"]), int(s["hpMax"])]
		4:
			if not has_cond("pc", "invisible"):
				_lay_on("pc", {"name": "invisible", "by": "the surge", "from": "pc", "save": "", "left": 2})
			what = "you fade from sight until the end of your next turn"
		5:
			if not has_cond("pc", "slowed"):
				_lay_on("pc", {"name": "slowed", "by": "", "from": "pc", "save": "", "left": 2})
			what = "your feet are suddenly very heavy"
		_:
			what = ["your hair turns bright blue", "you hiccup, and a small frog hops away", "everyone smells fresh bread",
				"a trumpet sounds somewhere, badly", "your boots swap feet"].pick_random()
	return "\n*A **surge** of wild magic: %s. The tides are yours again.*" % what


## How many circles above its own the hero is about to cast at. It sits on the
## combatant, so `attack_of` and everything that asks it agree.
func power() -> int:
	return int(combatant("pc").get("power", 0))


func set_power(n: int) -> void:
	var c := data()
	if not combatant("pc").is_empty():
		combatant("pc")["power"] = n
		save(c)


# ── Effort: what stamina buys ───────────────────────────────────────────────
## Ways to swing besides plainly. The one you chose sits on the combatant, as `power`
## does, so the card, the dice and the bill agree. It lasts until your turn ends.
const WAYS := {"hard": "Hard blow", "shove": "Shove", "reckless": "Reckless", "allout": "All-out", "smite": "Smite", "stun": "Stunning", "guided": "Guided", "lucky": "Lucky"}


## The ones this hero has, with what is in their hand. A beast has only its weight.
func ways() -> Array:
	var out: Array = ["hard", "shove"]
	if GameState.in_form():
		return out
	var s := GameState.sheet()
	var props := weapon_props(_pc_weapon_name())
	if not props["ranged"] and GameState.has_trait("Reckless Attack"):
		out.append("reckless")
	if s.get("feats", []).has("Sharpshooter" if props["ranged"] else "Great Weapon Master") and (props["ranged"] or props["heavy"]):
		out.append("allout")
	if not props["ranged"] and GameState.has_trait("Divine Smite"):
		out.append("smite")
	if not props["ranged"] and GameState.has_trait("Stunning Strike") and not _budget(data()).has("stunned"):
		out.append("stun")
	if GameState.has_trait("Guided Strike"):
		out.append("guided")
	if s.get("feats", []).has("Lucky"):
		out.append("lucky")
	return out


## What a way to swing costs, of what, and how much of that you have. A smite is only
## paid for when it lands.
func way_price(w: String) -> Dictionary:
	var s := GameState.sheet()
	if w == "smite":
		return {"n": Rules.mana_cost(1), "of": GameState.mana_word(), "have": int(s["mana"])}
	if w in ["guided", "lucky"]:
		return {"n": 1, "of": "Channel Divinity" if w == "guided" else "luck", "have": GameState.feature_uses_left("Channel Divinity" if w == "guided" else "Lucky")}
	return {"n": int(Rules.STAMINA_COST.get(w, 0)), "of": GameState.stamina_word(), "have": int(s["stamina"])}


func can_pay(w: String) -> bool:
	var p := way_price(w)
	return int(p["have"]) >= int(p["n"])


func way() -> String:
	var w := str(combatant("pc").get("way", ""))
	return w if w == "" or w in ways() else ""      # chosen with an axe in hand; you may be a wolf by now


## "" is a plain swing, and so is anything you cannot pay for.
func set_way(w: String) -> void:
	var c := data()
	if not combatant("pc").is_empty():
		combatant("pc")["way"] = w if w in ways() and can_pay(w) else ""
		save(c)


## What is there to be shoved into, a d6 each.
const HAZARDS := {"cliff": "off the ledge", "firepit": "into the fire", "brazier": "into the fire"}


## Where `id` is driven back to by someone at `from`: two squares, or as far as the
## ground, the walls and the people behind it allow, and what it falls off or into.
## → {path, into: "" or a word of HAZARDS}
func pushed(from: Array, id: String) -> Dictionary:
	var span := int(body(combatant(id))["span"])
	var at := cell_of(id)
	var off := Vector2(at[0], at[1]) + Vector2.ONE * (span - 1) / 2.0 - Vector2(from[0], from[1])
	var d := Vector2i((off / maxf(1.0, maxf(absf(off.x), absf(off.y)))).round())
	var taken := _taken(id)
	var out := {"path": [], "into": ""}
	for i in 2:
		var to := [int(at[0]) + d.x, int(at[1]) + d.y]
		for c in footprint(to, span):
			if HAZARDS.has(role_at(c)):
				out["into"] = role_at(c)
		var up := level(footprint(to, span)) > level(footprint(at, span))      # nobody is shoved up a ledge
		if d == Vector2i.ZERO or up or out["into"] != "" or not can_step(at, to, span) or footprint(to, span).any(func(c): return taken.has(Vector2i(c[0], c[1]))):
			break
		out["path"].append(to)
		if footprint(at, span).any(func(c): return _over_ledge(c, d)):
			out["into"] = "cliff"
			break
		at = to
	return out


## Stepping off `c` that way goes over a ledge, whichever way round the corner you go.
## (A fight saved before ground had a height knows its ledges and not their low side.)
func _over_ledge(c: Array, d: Vector2i) -> bool:
	var to := [int(c[0]) + d.x, int(c[1]) + d.y]
	if level([c]) <= level([to]) and not _field("high").is_empty():
		return false
	var by := func(mid: Array): return edge_between(c, mid) == "cliff" or edge_between(mid, to) == "cliff"
	if d.x == 0 or d.y == 0:
		return edge_between(c, to) == "cliff"
	return by.call([to[0], c[1]]) and by.call([c[0], to[1]])


## → the same shape as player_attack.
func _shove(id: String, f: Dictionary) -> Dictionary:
	var m := combatant(id)
	var sv := _save(f)
	var head := "You shove %s — STR save %s %+d = **%d** vs %d" % [_named(m).replace("The ", "the "), sv["text"], int(f["save_mod"]), int(sv["total"]), int(f["dc"])]
	if bool(sv["saved"]):
		return {"msg": "*%s → it holds its ground.*" % head, "fell": false, "won": false, "spent": true}
	var p := pushed(cell_of("pc"), id)
	var was := level(cells_of(id))
	var singes := walks_into(id, [cell_of(id)] + p["path"]) > 0
	if not p["path"].is_empty():
		var pos := positions()
		pos[id] = p["path"].back()
		save_positions(pos)
	var said := "%s → driven back **%d ft**" % [head, p["path"].size() * FEET_PER_CELL] if not p["path"].is_empty() else head + " → "
	var h := {"fell": false, "won": false, "left": ""}
	if str(p["into"]) != "":
		var dmg := 0
		for i in maxi(1, was - level(cells_of(id))):      # 1d6 for each 5 ft it falls
			dmg += randi_range(1, 6)
		h = _hurt(id, dmg)
		said += "%s%s for **%d damage**%s" % ["" if said.ends_with(" ") else " ", HAZARDS[p["into"]], dmg, h["left"]]
	if not bool(h["fell"]) and not has_cond(id, "prone"):
		_lay_on(id, {"name": "prone"})
		said += "%s**knocked down**" % ("" if said.ends_with(" ") else " and ")
	said = "*%s.*" % said
	if not bool(h["fell"]) and singes:
		h = burn(id)
		said += "\n" + str(h["msg"])
	return {"msg": said, "fell": h["fell"], "won": h["won"], "spent": true}


## How much stronger `nm` could be cast right now: 0 when it has no dice to add to,
## or the mana or the learning is not there.
func powers(nm: String) -> int:
	var lv := int(Rules.spell_named(nm).get("level", 0))
	var s := GameState.sheet()
	if lv == 0 or called(nm) or rays_left(nm) > 0 or not does(nm) in ["", "heal", "unconscious"] or not bool(attack_of(combatant("pc"), nm)["dice"]):
		return 0
	var n := 0
	while lv + n < Rules.top_circle(s) and Rules.mana_cost(lv + n + 1) + bend_price(nm, n + 1) <= int(s["mana"]):
		n += 1
	return n


func _bonus(nm: String) -> bool:
	return bool(Rules.spell_named(nm).get("bonus", false)) or (nm != "" and bend() == "quick")


# ── Metamagic: a sorcerer pays more mana to bend the spell in hand ──────────
const META := {"quick": ["Quicken", "for your bonus action"], "twin": ["Twin", "and once more, on another target"]}


## What may be done to this one, that you can pay for.
func bends(nm: String) -> Array:
	var sp := Rules.spell_named(nm)
	if not GameState.has_trait("Metamagic") or sp.is_empty() or rays_left(nm) > 0 or called(nm) or Rules.STAMINA_COST.has(nm):
		return []
	var out: Array = [] if sp.has("bonus") else ["quick"]
	if shape_of(nm) == "" and not is_for_all(nm) and not sp.has("rays"):
		out.append("twin")
	return out.filter(func(m): return Rules.mana_cost(int(sp["level"]) + power()) + bend_price(nm, power(), m) <= int(GameState.sheet()["mana"]))


func bend() -> String:
	return str(combatant("pc").get("meta", ""))


func set_bend(m: String) -> void:
	if not combatant("pc").is_empty():
		combatant("pc")["meta"] = m
		save(data())


func bend_price(nm: String, up: int, m := "") -> int:
	return {"quick": 3, "twin": maxi(1, Rules.mana_cost(int(Rules.spell_named(nm).get("level", 0)) + up))}.get(m if m != "" else bend(), 0)


## The second casting of a twinned spell is not for the same one again.
func _twinned(id: String) -> void:
	var c := data()
	if bend() == "twin" and c.get("_rays", {}).get("left", 0) == 1:
		c["_rays"]["not"] = id
		save(c)


## Nothing left this turn to do it with. "" asks about your weapon, or the shove you
## have chosen instead: that takes your bonus action.
func spent(nm: String) -> bool:
	if _incapable(combatant("pc")):
		return true
	if nm == "" and way() != "shove" and (_quick(_budget(data())) or _bare()):
		return false
	if rays_left(nm) > 0:
		return false
	var b := _budget(data())
	return bool(b.get("bonusUsed", false)) if _bonus(nm) or (nm == "" and way() == "shove") else int(b.get("attacksLeft", 0)) <= 0


## Haste: one more weapon attack a turn, and it goes first, being good for nothing else.
func _quick(b: Dictionary) -> bool:
	return b.has("more") or (has_cond("pc", "haste") and not bool(b.get("quickUsed", false)))


## Whom a hasted friend strikes next: the same one, or whoever is left in reach. "" = nobody.
func strikes_again(id: String, at: String) -> String:
	if not has_cond(id, "haste") or _incapable(combatant(id)):
		return ""
	for t in [combatant(at)] + hostiles(id):
		if bool(forecast(id, str(t.get("id", "")))["ok"]):
			return str(t["id"])
	return ""


## You can keep up only one spell that needs it: what casting this one costs you.
func would_end(nm: String) -> String:
	return "\n*Your %s ends: you can keep up only one.*" % holding() if holding() != "" and not called(nm) and rays_left(nm) == 0 and bool(Rules.spell_named(nm).get("conc", false)) else ""


## What a spell does besides damage: "heal", "step", or the condition it puts on
## whoever it takes hold of. "" for one that only hurts.
func does(nm: String) -> String:
	return str(Rules.spell_named(nm).get("does", "")) if nm != "" else ""


## Cast on your own side, not at a foe or a square.
func is_aid(nm: String) -> bool:
	return does(nm) in ["heal", "bless", "haste", "invisible", "bardic"]


## What it does to one of your own, if you point it at them: Polymorph makes a rat of a
## foe and a wolf of a friend.
func aid_word(nm: String) -> String:
	return str(Rules.spell_named(nm).get("friend", does(nm)))


func helps(nm: String, id: String) -> bool:
	return is_aid(nm) or (nm != "" and Rules.spell_named(nm).has("friend") and combatant(id).get("side") == "ally")


func aid_says(nm: String) -> String:
	return {"bardic": "+1d%d to their next attack%s, and to every save before it" % [GameState._bard_die(GameState.sheet()), " and its damage" if str(GameState.sheet().get("subclass", "")) == "College of Valor" else ""], "bless": "+1d4 to every attack and save", "haste": "twice as fast, +2 AC and one more attack each turn. Worn out for a turn when it ends",
		"invisible": "hard to hit, strikes with advantage, and nobody gets a parting blow",
		"beast": "a great wolf: %d HP to lose before their own, and jaws that knock down" % beast_soak()}.get(aid_word(nm), "")


## Aid that finds its own people: the nearest, or the worst hurt.
func is_for_all(nm: String) -> bool:
	return is_aid(nm) and Rules.spell_named(nm).has("many")


func _shown_word(word: String) -> String:
	return str(_fx({"conditions": [word]})[0]["shown"])


## Why this friend cannot have it, or "".
func aid_why(nm: String, id: String) -> String:
	var m := combatant(id)
	var who := "You" if id == "pc" else str(m.get("name", "?"))
	var be := "are" if id == "pc" else "is"
	if m.get("side") != "ally":
		return "%s is for your own side." % nm
	if is_dead(m):
		return "%s is dead. That takes more than %s." % [who, nm]
	if does(nm) == "heal" and int(m["hp"]) >= int(m["hpMax"]):
		return "%s %s not hurt." % [who, be]
	if rays_left(nm) > 0 and str(data()["_rays"].get("not", "")) == id:
		return "%s %s had the first of it." % [who, "have" if id == "pc" else "has"]
	if aid_word(nm) != "heal" and has_cond(id, aid_word(nm)):
		return "%s %s already %s." % [who, be, _shown_word(aid_word(nm))]
	if aid_word(nm) != "heal" and int(m["hp"]) <= 0:
		return "%s %s down. Mend them first." % [who, be]
	if id == "pc" and aid_word(nm) == "beast":
		return "You cannot turn yourself: you have to keep the spell up."
	if id == "pc":
		return ""
	var a := attack_of(combatant("pc"), nm)
	var from := cells_of("pc")
	var to := cells_of(id)
	if gap(from, to) > int(a["long"]):
		return "%s is %d ft away — %s" % [who, gap(from, to) * FEET_PER_CELL, ("%s carries %d ft." % [nm, int(a["long"]) * FEET_PER_CELL]) if bool(a["ranged"]) else "you have to be touching."]
	if cover_from(from, to) == "blocked":
		return "Something solid stands between you and %s." % who
	return ""


## Everyone `nm` would reach: the friend you point at, or for a spell on many, its own pick.
func aided(nm: String, id := "") -> Array:
	if not is_for_all(nm):
		return [id] if aid_why(nm, id) == "" else []
	var out: Array = data()["combatants"].map(func(m): return str(m["id"])).filter(func(i): return aid_why(nm, i) == "" and (does(nm) == "heal" or int(combatant(i)["hp"]) > 0))
	var me := cells_of("pc")
	out.sort_custom(func(p, q):
		if does(nm) == "heal":
			return _missing(p) > _missing(q)
		return gap(me, cells_of(p)) < gap(me, cells_of(q)))
	return out.slice(0, int(Rules.spell_named(nm)["many"]))


func _missing(id: String) -> int:
	return int(combatant(id)["hpMax"]) - int(combatant(id)["hp"])


## The dice of a healing spell → [n, sides, plus].
func heal_dice(nm: String) -> Array:
	var a := attack_of(combatant("pc"), nm)
	var s := GameState.sheet()
	var lv := int(Rules.spell_named(nm).get("level", 0)) + power()
	return [int(a["n"]), int(a["sides"]), int(a["plus"]) + (2 + lv if str(s.get("subclass", "")) == "Life Domain" and lv > 0 else 0) + maxi(0, Rules.ability_mod(int(s["abilities"].get(Rules.cast_ability(s), 10))))]


## ✦ Mend or bless your own side. → player_spell's answer.
func player_aid(nm: String, id := "") -> Dictionary:
	var who := aided(nm, id)
	var why := "" if not who.is_empty() else (aid_why(nm, id) if not is_for_all(nm) else ("Nobody near you is hurt." if does(nm) == "heal" else "Everyone near you is blessed already."))
	var ended := would_end(nm)
	var no := _pay_for(nm, why)
	if no != "":
		return {"msg": no, "fell": false, "won": false, "spent": false}
	var got: Array[String] = []
	for i in who:
		if does(nm) != "heal":
			_inflict(i, aid_word(nm), nm)
			got.append("you" if i == "pc" else str(combatant(i)["name"]))
			continue
		var d := heal_dice(nm)
		var n := int(d[2])
		for k in int(d[0]):
			n += randi_range(1, int(d[1]))
		got.append(_mend(i, n))
	var what := ", ".join(got) if does(nm) == "heal" else "%s: %s" % [", ".join(got), aid_says(nm)]
	_twinned(id)
	return {"msg": "✦ *You %s **%s** — %s.*%s" % ["give" if does(nm) == "bardic" else "cast", nm, what, ended + _surged(nm)], "fell": false, "won": false, "spent": true}


## Give it back to the hero or a friend, on their feet again if they were down.
func _mend(id: String, n: int) -> String:
	var c := data()
	var m := combatant(id)
	var was := int(m["hp"])
	if was <= 0:   # somebody may be standing where they fell
		var pos := positions()
		var lay: Array = pos.get(id, [0, 0])
		pos.erase(id)
		var up := {}
		for k in pos:
			if int(combatant(str(k)).get("hp", 0)) > 0:
				up[k] = pos[k]
		pos[id] = _free_seat(lay, up)
		save_positions(pos)
	if id == "pc":
		was = int(GameState.sheet()["hp"])
		m["hp"] = int(GameState.apply_hp(n)["hp"])
	else:
		m["hp"] = mini(int(m["hpMax"]), was + n)
	if int(m["hp"]) > 0:
		m.erase("ds")
	save(c)
	return "%s **%d HP** back (%d/%d)%s" % ["you get" if id == "pc" else str(m["name"]) + " gets", int(m["hp"]) - was, int(m["hp"]), int(m["hpMax"]),
		" and stands up again" if was <= 0 else ""]


## Every square a step through the mist can reach.
func steps(nm: String) -> Dictionary:
	var me := cell_of("pc")
	var far := int(attack_of(combatant("pc"), nm)["long"])
	var taken := _taken()
	var out := {}
	for x in range(int(me[0]) - far, int(me[0]) + far + 1):
		for y in range(int(me[1]) - far, int(me[1]) + far + 1):
			if can_stand([x, y], 1) and not taken.has(Vector2i(x, y)) and has_los(me, [x, y]):
				out["%d,%d" % [x, y]] = true
	return out


## 5d8 hit points of creatures, weakest first: how likely each is to go under. → {id: 0..1}
func sleep_odds(ids: Array) -> Dictionary:
	var a := attack_of(combatant("pc"), "Sleep")
	var p := {0: 1.0}
	for i in int(a["n"]):
		var q := {}
		for t in p:
			for k in range(1, int(a["sides"]) + 1):
				q[t + k] = float(q.get(t + k, 0.0)) + float(p[t]) / int(a["sides"])
		p = q
	var out := {}
	var need := 0
	for id in _weakest(ids):
		need += int(combatant(id)["hp"])
		out[id] = 0.0
		for t in p:
			if t >= need:
				out[id] += float(p[t])
	return out


func _weakest(ids: Array) -> Array:
	var out := ids.duplicate()
	out.sort_custom(func(p, q): return int(combatant(p)["hp"]) < int(combatant(q)["hp"]))
	return out


## "" for a spell with one target; else "ball", "line" or "cone".
func shape_of(nm: String) -> String:
	return str(Rules.spell_named(nm).get("shape", "")) if nm != "" else ""


## Where an area spell lands when aimed at this square, and who is in it. The board
## draws this and `player_blast` rolls it. A ball bursts on the square; a line or a
## cone leaves the hero toward it. Walls stop all three.
## → {ok, why, cells: {"x,y": true}, origin, hit: [ids, the hero last]}
## `by` and `seat`: a foe's, from a square it is not on yet.
func blast(nm: String, aim: Array, by := "pc", seat: Array = []) -> Dictionary:
	var a := attack_of(combatant(by), nm)
	var me := cell_of(by) if seat.is_empty() else seat
	for c in footprint(me, int(body(combatant(by))["span"])):      # out of the corner of it that is nearest
		if distance(c, aim) < distance(me, aim):
			me = c
	var ball: bool = str(a["shape"]) in ["ball", "wall"]      # goes off out there, not from the hero
	var round_me: bool = str(a["shape"]) == "aura"
	var from: Array = [int(aim[0]), int(aim[1])] if ball else me
	var out := {"ok": false, "why": "", "cells": {}, "origin": from, "hit": []}
	if str(a["shape"]) == "spot":
		out["origin"] = [int(aim[0]), int(aim[1])]
		out["cells"] = steps(nm)
		out["ok"] = out["cells"].has("%d,%d" % [int(aim[0]), int(aim[1])])
		out["why"] = "" if out["ok"] else "You cannot step there: open ground you can see, within %d ft." % (int(a["long"]) * FEET_PER_CELL)
		return out
	if ball and distance(me, from) > int(a["long"]):
		out["why"] = "That is %d ft away — %s carries %d ft." % [distance(me, from) * FEET_PER_CELL, nm, int(a["long"]) * FEET_PER_CELL]
		return out
	if ball and (_opaque(from) or not has_los(me, from)):
		out["why"] = "You cannot see that spot from here."
		return out
	if (not ball and not round_me or str(a["shape"]) == "wall") and distance(me, aim) == 0:
		out["why"] = "Point it away from yourself."
		return out
	var dir := Vector2(int(aim[0]) - int(me[0]), int(aim[1]) - int(me[1])).normalized()
	var far := int(a["size"])
	var field := field_size()
	for x in range(maxi(0, int(from[0]) - far), mini(field.x, int(from[0]) + far + 1)):
		for y in range(maxi(0, int(from[1]) - far), mini(field.y, int(from[1]) + far + 1)):
			var off := Vector2(x - int(from[0]), y - int(from[1]))
			if off.length() > far + 0.2:   # the 0.2 rounds the tips off a small circle
				continue
			var along := off.dot(dir)
			if str(a["shape"]) == "wall":      # across your line of sight
				if absf(along) > 1.01:      # it burns a square to either side
					continue
			elif not ball and not round_me and (along <= 0.0 or absf(off.cross(dir)) > (0.5 if str(a["shape"]) == "line" else along * 0.5)):
				continue
			if not _opaque([x, y]) and has_los(from, [x, y]):
				out["cells"]["%d,%d" % [x, y]] = true
	var taken := _taken()
	for sq in taken:
		var id := str(taken[sq])
		if out["cells"].has("%d,%d" % [sq.x, sq.y]) and not out["hit"].has(id):
			out["hit"].append(id)
	if by != "pc":
		out["hit"].erase(by)
		out["ok"] = out["hit"].any(func(id): return combatant(id).get("side") != combatant(by).get("side"))
		return out
	if out["hit"].has("pc"):
		out["hit"].erase("pc")
		if does(nm) == "" and not spares(nm, "pc"):   # your own magic burns you, but its grip knows its maker
			out["hit"].append("pc")
	if does(nm) != "":
		out["hit"] = out["hit"].filter(func(id): return not has_cond(id, does(nm)))
	else:
		out["hit"] = out["hit"].filter(func(id): return not spares(nm, id))
	out["ok"] = stays(nm) in ["cloud", "around"] or out["hit"].any(func(id): return combatant(str(id)).get("side") == "enemy")
	if not out["ok"] and does(nm) == "" and not in_the_way(nm, out).is_empty():      # a way out, or in
		out["ok"] = true
	if not out["ok"]:
		out["why"] = "No enemy is in it."
	return out


func _opaque(c: Array) -> bool:
	return not bool(ROLES.get(role_at(c), {}).get("los", true))


## ✦ Cast an area spell at a square. One roll of damage, a save for everyone inside,
## friends and the hero too. → player_spell's answer, plus {down, cells, origin, type}.
func player_blast(nm: String, aim: Array) -> Dictionary:
	var b := blast(nm, aim)
	var ended := would_end(nm)
	var no := _pay_for(nm, str(b["why"]))
	if no != "":
		return {"msg": no, "fell": false, "won": false, "spent": false}
	ended += _surged(nm)
	var a := attack_of(combatant("pc"), nm)
	var again := called(nm)
	if stays(nm) != "" and not again:
		_lay_zone(nm, b)
	var out := {"fell": false, "won": false, "spent": true, "down": false, "cells": b["cells"], "origin": b["origin"], "type": a["type"]}
	if does(nm) == "step":
		var pos := positions()
		var far := distance(pos["pc"], b["origin"]) * FEET_PER_CELL
		pos["pc"] = b["origin"]
		save_positions(pos)
		out["cells"] = {"%d,%d" % [int(b["origin"][0]), int(b["origin"][1])]: true}
		out["msg"] = "✦ *You cast **%s** — silver mist, and you are %d ft away.*" % [nm, far]
		if Rules.STAMINA_COST.has(nm):
			var c := data()
			c["_stance"] = c.get("_stance", {}).merged({"unseen": true}, true)
			save(c)
			out["msg"] = "*You step into one shadow and out of another, %d ft away.*" % far
		out["msg"] += ended
		return out
	if does(nm) == "unconscious":
		var pool := int(_damage(a))
		var words: Array[String] = []
		out["msg"] = "✦ *You cast **%s** — %d hit points of sleep: " % [nm, pool]
		for id in _weakest(b["hit"]):
			var under: bool = int(combatant(id)["hp"]) <= pool
			pool -= int(combatant(id)["hp"])
			words.append("%s %s" % [_named(combatant(id)), "**falls asleep**" if under else "stays awake"])
			if under:
				_inflict(id, "unconscious", nm)
		out["msg"] += ", ".join(words) + ".*" + ended
		return out
	var rolled := _damage(a)
	var holes := _shatter(nm, b, rolled) if does(nm) == "" else {"n": 0}
	var behind: Array = []      # who the wall was hiding; it took half of it for them
	if int(holes["n"]) > 0:
		behind = blast(nm, aim)["hit"].filter(func(id): return not b["hit"].has(id))
		b["hit"] = b["hit"] + behind
		out["broke"] = holes["n"]
	var lines: Array[String] = ["✦ *You %s **%s** — %s save against DC %d%s." % ["call down" if again else "cast", nm, a["save"], Rules.spell_save_dc(GameState.sheet()),
		{"cloud": ", and it stays", "around": ", and it goes where you go"}.get(stays(nm), "")]]
	if int(holes["n"]) > 0:
		lines.append(str(holes["line"]))
	for id in b["hit"]:
		var f := forecast("pc", str(id), nm, b["origin"])
		var sv := _save(f, str(id))
		var total := int(sv["total"])
		var saved: bool = sv["saved"]
		if does(nm) != "":
			if not saved:
				_inflict(str(id), does(nm), nm)
			lines.append("%s rolls **%d** and %s" % [_named(combatant(str(id))), total, "slips free" if saved else "is **%s**" % _shown_word(does(nm))])
			continue
		var dmg := maxi(1, roundi(rolled * float(f["atk"]["mult"]) * (0.5 if behind.has(id) else 1.0)))
		if saved:
			@warning_ignore("integer_division")
			dmg = dmg / 2 if bool(a["half"]) else 0
		var left := ""
		dmg = _slip(str(id), a, saved, dmg)
		if str(id) == "pc":
			# The last foe burning with you leaves you standing, just: a won fight has
			# no turns left to roll a death save on.
			var after := _hurt_pc(mini(dmg, int(GameState.sheet()["hp"]) - 1) if bool(out["won"]) else dmg)
			out["down"] = int(after["hp"]) <= 0
			left = (" — **you go down!**" if out["down"] else " (%d/%d left)" % [int(after["hp"]), int(after["hpMax"])]) + str(after["lost"]).replace("*", "")
		else:
			var h := _hurt(str(id), dmg)
			left = h["left"]
			if combatant(str(id)).get("side") == "enemy":
				out["fell"] = out["fell"] or h["fell"]
			out["won"] = out["won"] or h["won"]
			if not saved and not bool(h["fell"]):
				_inflict(str(id), str(a["leaves"]), nm)
		lines.append("%s **%d** and %s → **%d %s damage**%s%s" % ["You roll" if str(id) == "pc" else _named(combatant(str(id))) + " rolls",
			total, ("save" if saved else "fail") + ("" if str(id) == "pc" else "s"), dmg, a["type"], _type_tag(f["atk"]), left])
	out["msg"] = "\n".join(lines) + "*" + ended
	return out


## Reactions the hero can take against an incoming hit (port of
## _availableReactions): Shield needs the spell + a slot + the hit inside
## +5; Uncanny Dodge is a feature; Parry rides Combat Maneuver uses. One a round.
func available_reactions(total: int, ac: int, shot := false) -> Array:
	var s := GameState.sheet()
	var out: Array = []
	if not can_react("pc"):
		return out
	var knows_shield: bool = s.get("spells", []).any(func(sp): return str(sp.get("name", "")).nocasecmp_to("Shield") == 0)
	if knows_shield and not GameState.in_form() and int(s["mana"]) >= Rules.mana_cost(1) and total < ac + 5:
		out.append("shield")
	if s.get("features", []).any(func(f): return str(f).matchn("*uncanny dodge*")):
		out.append("dodge")
	var has_maneuver: bool = s.get("features", []).any(func(f): return str(f).begins_with("Combat Maneuver"))
	if has_maneuver and GameState.feature_uses_left("Combat Maneuver") > 0:
		out.append("parry")
	if GameState.has_trait("Cutting Words") and GameState.feature_uses_left("Cutting Words") > 0:
		out.append("mock")
	if shot and GameState.has_trait("Deflect Missiles") and not _incapable(combatant("pc")):
		out.append("deflect")
	if s.get("feats", []).has("Lucky") and GameState.feature_uses_left("Lucky") > 0:
		out.append("luck")
	if GameState.misty():
		out.append("mist")
	return out


## A foe strikes the hero. On a hit with reactions available the blow PENDS:
## → {pending: {enemy,dmg,crit,total,ac}, reactions:[…]} and nothing is applied
## until resolve_enemy_hit. Otherwise → {msg, gm, down}.
func enemy_turn(enemy: Dictionary, free := false) -> Dictionary:
	if _incapable(enemy):
		return {"msg": "*The %s is %s and cannot act.*" % [enemy["name"], shown(enemy)], "gm": "", "down": false}
	var f := forecast(str(enemy["id"]), "pc", "", [], free)
	if not bool(f["ok"]):
		return {"msg": "", "gm": "", "down": false}
	var r := _roll(f)
	var ac := int(f["ac"])
	var how := "strikes as you turn away" if free else ("shoots at you" if bool(f["atk"]["ranged"]) else "strikes at you")
	if not bool(r["hit"]):
		return {"msg": "*The %s %s — %s %+d = %d vs AC %d%s → misses.*" % [enemy["name"], how, r["text"], int(f["atk"]["mod"]), int(r["total"]), ac, _cover_tag(f)],
			"gm": "[The %s attacked me and missed (%d vs my AC %d%s). Narrate the near-miss briefly.]" % [enemy["name"], int(r["total"]), ac,
				", thanks to my cover" if str(f["cover"]) != "none" else ""], "down": false}
	var reactions := available_reactions(int(r["total"]), ac, bool(f["atk"]["ranged"]))
	if not reactions.is_empty():
		return {"pending": {"enemy": enemy, "dmg": int(r["dmg"]), "crit": bool(r["crit"]), "total": int(r["total"]), "ac": ac, "mod": int(r["total"]) - int(r["roll"])},
			"reactions": reactions, "msg": "", "gm": "", "down": false}
	return resolve_enemy_hit(enemy, int(r["dmg"]), bool(r["crit"]), "")


## Apply a landed enemy hit (possibly softened by a reaction). → {msg, gm, down}
func resolve_enemy_hit(enemy: Dictionary, dmg: int, crit: bool, note: String) -> Dictionary:
	dmg = maxi(0, dmg)
	if dmg <= 0:
		return {"msg": "*%s — no damage gets through.*" % (note if note != "" else "You turn the blow aside"),
			"gm": "[The %s's blow was turned aside — no damage. Narrate it briefly.]" % enemy["name"], "down": false}
	var after := _hurt_pc(dmg)
	var down := int(after["hp"]) <= 0
	var mark := "" if down else _leave_mark(enemy, "pc")
	if data().get("_mist", false):
		mark += _to_mist(down)
	return {"msg": "*The %s hits you%s%s for **%d damage** (%d/%d left).%s*" % [enemy["name"],
			" — **CRIT!**" if crit else "", (" — " + note) if note != "" else "", dmg,
			int(after["hp"]), int(after["hpMax"]),
			" — **you go down!**" if down else ""] + str(after["lost"]) + mark,
		"gm": "[The %s hit me for %d (%d/%d HP).%s Narrate the blow briefly.]" % [enemy["name"], dmg,
			int(after["hp"]), int(after["hpMax"]), (" I am down and must roll death saves." if down else "") + (str(after["lost"]) + mark).replace("\n", " ")],
		"down": down}


## Misty Escape: struck, and gone, to wherever within 60 ft is furthest from them all,
## out of their sight if there is such a place. Unseen until the end of your next turn.
func _to_mist(down: bool) -> String:
	var c := data()
	c.erase("_mist")
	save(c)
	if down:
		return ""
	var foes := hostiles("pc").map(func(m): return cells_of(str(m["id"])))
	var best: Array = []
	var top := -INF
	for key in steps("Shadow Step"):      # any step of 60 ft
		var at := [int(str(key).get_slice(",", 0)), int(str(key).get_slice(",", 1))]
		var score := 0.0
		for f in foes:
			score += minf(gap([at], f), 12.0) / foes.size() + (0.0 if has_los(f[0], at) else 4.0)
		if score > top:
			top = score
			best = at
	if best.is_empty():
		return ""
	var pos := positions()
	var far := distance(pos["pc"], best) * FEET_PER_CELL
	pos["pc"] = best
	save_positions(pos)
	if not has_cond("pc", "invisible"):
		_lay_on("pc", {"name": "invisible", "by": "the mist", "from": "pc", "save": "", "left": 1 + int(str(current(data()).get("id", "")) == "pc")})
	return "\n*You come apart into mist, and are %d ft away, where nobody can see you.*" % far


## The hero's wounds live on the sheet and on the board. Being hurt can break the
## spell you are keeping up: a CON save against half the damage, 10 at least.
## → {hp, hpMax, lost: what to say about that spell}
func _hurt_pc(dmg: int) -> Dictionary:
	var held := GameState.soaking()
	var beast := GameState.in_form()
	var was := GameState.sheet()
	var up: bool = not was.get("featUses", {}).has("Relentless")
	var fresh: bool = int(was["hp"]) == int(was["hpMax"]) and int(was["hp"]) > 1
	var s := GameState.apply_hp(-dmg)
	# BT-19: a new hero has 12 HP and a bandit's critical hit does 18. Nobody goes from
	# unhurt to dying before they have had a turn to do something about it.
	var spared: bool = fresh and int(s["hp"]) <= 0
	if spared:
		s = GameState.apply_hp(1)
	var after := {"hp": int(s["hp"]), "hpMax": int(s["hpMax"]), "lost": ""}
	held -= GameState.soaking()
	dmg -= held
	if held > 0:
		after["lost"] = "\n*%d of it never reaches you%s.*" % [held, ", and the beast falls away" if beast and not GameState.in_form() else ""]
	if up and s.get("featUses", {}).has("Relentless"):
		after["lost"] += "\n*You should have fallen. You do not.*"
	if spared:
		after["lost"] += "\n*It would have felled you, but you were fresh: you are still up, just.*"
	var c := data()
	combatant("pc")["hp"] = after["hp"]
	save(c)
	if holding() != "" and dmg > 0:
		@warning_ignore("integer_division")
		var sv := _save({"mode": "adv" if s.get("feats", []).has("War Caster") else "", "save_mod": _save_mod("pc", "CON"), "dc": maxi(10, dmg / 2), "bless": 4 if has_cond("pc", "bless") else 0})
		if after["hp"] <= 0 or not bool(sv["saved"]):
			after["lost"] += _let_go()
	return after


# ── The forecast: one answer for the preview, the dice and the enemy ────────
## What `att` would be rolling against `tgt`, without rolling it. The board shows
## this, `player_attack` resolves it, and every foe and companion chooses its
## square with it — so what the player is told, what happens to them, and what
## the enemy is allowed to do cannot disagree. Add a combat rule HERE and all
## three have it; add it to one caller and it is a lie to the other two.
const COVER_AC := {"none": 0, "half": 2, "three_quarters": 5}
const COVER_WORD := {"none": "In the open", "half": "Half cover", "three_quarters": "Heavy cover", "blocked": "Out of sight"}
const COVER_RANK := ["none", "half", "three_quarters", "blocked"]


## How this combatant attacks → {name, mod, n, sides, plus, mult, range, long,
## reach, ranged, crit, type, heavy, save, auto, pierce}
func attack_of(m: Dictionary, spell := "") -> Dictionary:
	var a := {"name": "blow", "mod": 0, "n": 1, "sides": 6, "plus": 0, "mult": 1.0, "range": 0, "long": 0,
		"reach": 1, "ranged": false, "crit": 20, "type": "", "heavy": false, "save": "", "auto": false, "pierce": false, "shape": "", "size": 0, "leaves": "",
		"extras": [], "crit_dice": 0}   # extras: {n, sides, why, once}, rolled on top; crit_dice: more of the weapon's on a critical
	var b := body(m)
	if str(m.get("id", "")) == "pc":
		var s := GameState.sheet()
		if spell != "":
			var sp := Rules.spell_named(spell)
			var desc := str(sp.get("desc", ""))
			var de := _dice_expr(desc)
			@warning_ignore("integer_division")
			var cells := maxi(1, int(sp.get("range", 5 if desc.to_lower().begins_with("touch") else 60)) / FEET_PER_CELL)
			a.merge({"name": spell, "mod": Rules.spell_attack(s), "n": de["n"], "sides": de["sides"], "plus": de["mod"],
				"range": cells, "long": cells, "ranged": cells > 1, "type": _damage_word(desc),
				"shape": str(sp.get("shape", "")), "leaves": str(sp.get("leaves", "")),
				"size": roundi(float(sp["size"]) / FEET_PER_CELL) if sp.has("size") else cells,
				"auto": spell.nocasecmp_to("Magic Missile") == 0, "pierce": desc.contains("cover offers no protection"),
				"half": RegEx.create_from_string("(?i)for half|half as much|takes half").search(desc) != null,
				"dice": RegEx.create_from_string("\\d+d\\d+").search(desc) != null}, true)
			if int(sp.get("level", 1)) == 0:   # a cantrip grows with you, or foes outgrow it
				var lv := int(s.get("level", 1))
				a["n"] = int(a["n"]) * (1 + int(lv >= 5) + int(lv >= 11) + int(lv >= 17))
			if desc.contains("+modifier"):
				a["plus"] = int(a["plus"]) + maxi(0, Rules.spell_attack(s) - Rules.prof_bonus(s))
			if stays(spell) == "calls" and shape_of(spell) != "" and _stormy():
				a["n"] = int(a["n"]) + 1
			if not sp.has("rays"):   # each circle above its own: half its dice again, or one more ray
				a["n"] = int(a["n"]) + ceili(int(a["n"]) / 2.0) * int(_zone_of(spell).get("power", 0) if called(spell) else m.get("power", 0))
			if bool(a["auto"]):   # every die is a dart, with its own +1
				a["plus"] = int(a["plus"]) * int(a["n"]) * 3
				a["n"] = int(a["n"]) * 3
			var sv := RegEx.create_from_string("(?i)(STR|DEX|CON|INT|WIS|CHA)\\s+save").search(desc)
			if sv != null:
				a["save"] = sv.get_string(1).to_upper()
			if is_mark(spell):
				a.merge({"n": 0, "plus": 0, "auto": true, "dice": false, "save": ""}, true)
			return a
		var wpn := _pc_weapon()
		var wname := _pc_weapon_name()
		var props := weapon_props(wname)
		var dex := Rules.ability_mod(int(s["abilities"].get("DEX", 10)))
		var strn := Rules.ability_mod(int(s["abilities"].get("STR", 10)))
		var trained: bool = martial() and not props["ranged"] and not props["heavy"]
		var abil: int = dex if (props["ranged"] or ((props["finesse"] or trained) and dex > strn)) else strn
		var worn: Dictionary = GameState.inv().get("equipped", {})
		var two_hands: bool = str(worn.get("offhand", "")) in ["", "<null>"] and str(worn.get("shield", "")) in ["", "<null>"]
		var wd := _dice_expr(str(props["versatile"]) if str(props["versatile"]) != "" and two_hands else str(wpn.get("dmg", props["die"])))
		a.merge({"name": wname, "mod": abil + Rules.prof_bonus(s) + int(wpn.get("atk", 0)), "n": wd["n"], "sides": wd["sides"],
			"plus": int(wd["mod"]) + maxi(0, abil), "range": props["range"], "long": int(props["range"]) * 3,
			"reach": props["reach"], "ranged": props["ranged"], "type": weapon_dmg_type(wname), "heavy": props["heavy"],
			"crit": 19 if str(s.get("subclass", "")) == "Champion" else 20,
			"crit_dice": 0 if props["ranged"] else int(GameState.has_trait("Brutal Critical")) + int(GameState.has_trait("Savage Attacks"))}, true)
		if trained:      # six sides, two more at levels 5, 11 and 17
			var lv := int(s.get("level", 1))
			if int(a["n"]) == 1:
				a["sides"] = maxi(int(a["sides"]), 6 + 2 * (int(lv >= 5) + int(lv >= 11) + int(lv >= 17)))
			if _bare() and str(s.get("subclass", "")) == "Way of the Open Hand" and _budget(data()).has("fists"):
				a["leaves"] = "prone"
		if props["ranged"] and s.get("feats", []).has("Sharpshooter"):
			a["pierce"] = true
			a["range"] = a["long"]
		if GameState.in_form():
			var wis := Rules.ability_mod(int(s["abilities"].get("WIS", 10)))
			a.merge({"name": "jaws", "mod": wis + Rules.prof_bonus(s), "n": 1 + int(int(s.get("level", 1)) >= 5) + int(str(s.get("subclass", "")) == "Circle of the Moon"),
				"sides": 8, "plus": maxi(0, wis), "range": 0, "long": 0, "reach": 1, "ranged": false, "type": "piercing", "heavy": false, "leaves": "prone"}, true)
		if s.get("conditions", []).any(func(cd): return _cond_name(cd).begins_with("sacred weapon")):
			a["mod"] = int(a["mod"]) + maxi(1, Rules.ability_mod(int(s["abilities"].get("CHA", 10))))
		if not props["ranged"] and s.get("conditions", []).any(func(cd): return _cond_name(cd).matchn("*raging*")):
			a["plus"] = int(a["plus"]) + 2
		match str(m.get("way", "")):
			"hard":
				a["n"] = int(a["n"]) + 1
			"guided":
				a["mod"] = int(a["mod"]) + 10
			"allout":
				a["mod"] = int(a["mod"]) - 5
				a["plus"] = int(a["plus"]) + 10
			"smite":
				a["extras"].append({"n": 2, "sides": 8, "why": "Divine Smite"})
			"shove":
				a.merge({"name": "shove", "n": 0, "plus": 0, "range": 0, "long": 0, "reach": 1, "ranged": false, "type": "", "heavy": false, "leaves": "",
					"save": "STR", "dc": 8 + Rules.prof_bonus(s) + strn, "dice": false}, true)
		return a
	a["range"] = int(b["range"])
	a["long"] = int(b["range"]) * 2
	a["ranged"] = int(b["range"]) > 0
	a["reach"] = int(b["reach"])
	var hp_max := int(m.get("hpMax", 10))
	if str(m.get("side", "")) == "ally":
		@warning_ignore("integer_division")
		a.merge({"mod": 2 + hp_max / 12, "plus": hp_max / 15}, true)
		if has_cond(str(m["id"]), "beast"):
			a.merge({"name": "jaws", "mod": int(a["mod"]) + 2, "n": 2, "sides": 8, "leaves": "prone"}, true)
		return a
	a["mult"] = difficulty()
	a["leaves"] = str(b["leaves"])
	var blk := stat_block(str(m.get("name", "")))
	if blk.is_empty():
		@warning_ignore("integer_division")
		a.merge({"mod": mini(9, 3 + hp_max / 15), "plus": hp_max / 18}, true)
	else:
		var bd := _dice_expr(str(blk["dmg"]))
		a.merge({"mod": int(blk["atk"]), "n": bd["n"], "sides": bd["sides"], "plus": bd["mod"]}, true)
	if CASTS.has(spell):
		a.merge({"name": spell, "ranged": true, "range": CASTS[spell]["long"], "leaves": "", "type": b["element"], "dc": 8 + int(a["mod"])}, true)
		a.merge(CASTS[spell], true)
		match spell:
			"breath":
				a["n"] = int(a["n"]) * 2
				a["plus"] = int(a["plus"]) * 2
				if int(b["span"]) > 1:
					a["size"] = 6
			"burst":
				a["n"] = int(a["n"]) + 1
			"bind":
				a.merge({"n": 0, "plus": 0}, true)
	return a


func _damage_word(desc: String) -> String:
	var dt := RegEx.create_from_string("(?i)fire|cold|lightning|thunder|acid|poison|necrotic|radiant|force|psychic|piercing").search(desc)
	return dt.get_string(0).to_lower() if dt else "force"


## `at` asks about a square the attacker is not on yet. `free` is a strike of
## opportunity: it happens as the target tears loose, so reach and sight are given.
## For an area spell `at` is where it bursts from; `blast` has said who is inside.
## → {ok, why, chance 0..1, lo, hi, ac, cover, mode, notes: [[text, role]], atk, dist}
func forecast(att_id: String, tgt_id: String, spell := "", at: Array = [], free := false) -> Dictionary:
	var att := combatant(att_id)
	var tgt := combatant(tgt_id)
	var f := {"ok": false, "why": "", "chance": 0.0, "lo": 0, "hi": 0, "ac": 10, "cover": "none", "mode": "", "notes": [], "atk": {}, "dist": 0, "bless": 0, "sure_crit": false}
	if att.is_empty() or tgt.is_empty() or int(tgt.get("hp", 0)) <= 0:
		return f
	var a := attack_of(att, spell)
	f["atk"] = a
	if tgt.has("was_at"):
		f["why"] = "The %s is not in this world just now." % str(tgt.get("name", "foe"))
		return f
	var who := str(tgt.get("name", "foe"))
	var from := footprint(at if not at.is_empty() else cell_of(att_id), int(body(att)["span"]))   # the hero is 1x1, and only the hero casts
	var to := cells_of(tgt_id)
	var d := gap(from, to)
	f["dist"] = d
	if str(a["shape"]) != "":
		f["cover"] = "none" if d == 0 or stays(spell) != "" else COVER_RANK[mini(COVER_RANK.find(cover_from(from, to)), 2)]
	elif not free:
		if bool(a["ranged"]):
			if d > int(a["long"]):
				f["why"] = "The %s is %d ft away — past the %d ft your %s can carry." % [who, d * FEET_PER_CELL, int(a["long"]) * FEET_PER_CELL, a["name"]]
				return f
		elif not touches(from, to, int(a["reach"])):
			f["why"] = ("Something solid stands between you and the %s." % who) if d <= int(a["reach"]) \
				else "The %s is %d ft away — move in, or ready a ranged weapon." % [who, d * FEET_PER_CELL]
			return f
		f["cover"] = cover_from(from, to)
		if str(f["cover"]) == "blocked":
			f["why"] = "No line to the %s — something solid stands between you." % who
			return f
	if spell != "" and bool(Rules.spell_named(spell).get("people", false)) and int(body(tgt)["span"]) > 1:
		f["why"] = "The %s is too big for %s." % [who, spell]
		return f
	if rays_left(spell) > 0 and str(data()["_rays"].get("not", "")) == tgt_id:
		f["why"] = "The %s had the first of it: choose another." % who
		return f
	if spell != "" and str(a["shape"]) == "" and does(spell) != "" and has_cond(tgt_id, does(spell)):
		f["why"] = "The %s is already %s." % [who, _shown_word(does(spell))]
		return f
	if str(a["name"]) == "shove":
		if int(body(tgt)["span"]) > 2:
			f["why"] = "The %s is far too big to shove." % who
			return f
	f["ok"] = true
	var saves: bool = str(a["save"]) != ""
	var helped := false
	var hindered := false
	if not saves and not bool(a["auto"]):
		if bool(a["ranged"]) and not free:
			if d > int(a["range"]):
				hindered = true
				f["notes"].append(["Long range — disadvantage", "danger"])
			if stays(spell) != "calls" and _threatened(att_id, from):      # a weapon that fights beside you has its own arm
				hindered = true
				f["notes"].append(["A foe is on top of you — disadvantage" if att_id == "pc" else "Crowded — disadvantage", "danger"])
		if bool(a["heavy"]) and att_id == "pc" and Rules.is_small(str(GameState.sheet().get("race", ""))):
			hindered = true
			f["notes"].append(["Heavy weapon in small hands — disadvantage", "danger"])
		for e in _fx(att, true):
			match str(e.get("attack", "")):
				"dis":
					hindered = true
					f["notes"].append(["%s — disadvantage" % str(e["shown"]).capitalize(), "danger"])
				"adv":
					helped = true
					f["notes"].append(["%s — advantage" % str(e["shown"]).capitalize(), "gold"])
			if e.has("bless"):
				f["bless"] = int(e["bless"])
				f["notes"].append(["%s — +1d%d" % [str(e["shown"]).capitalize(), int(e["bless"])], "gold"])
		# Only what a spell in this fight did to the target: the narrator can write
		# "paralyzed" on the hero's sheet, and that must not hand every foe a critical.
		for e in _fx(tgt):
			if str(e.get("against", "")) == "near" and d > 1:
				hindered = true
				f["notes"].append(["It is %s, and hard to hit from here — disadvantage" % e["shown"], "danger" if att.get("side") == "ally" else "gold"])
			elif str(e.get("against", "")) == "dis":
				hindered = true
				f["notes"].append(["%s — disadvantage" % str(e["shown"]).capitalize(), "danger" if att.get("side") == "ally" else "gold"])
			elif e.has("against"):
				helped = true
				f["sure_crit"] = f["sure_crit"] or (e.has("crit") and d <= 1)
				f["notes"].append(["It is %s — advantage%s" % [e["shown"], ", every hit critical" if e.has("crit") and d <= 1 else ""], "gold" if att.get("side") == "ally" else "danger"])
		var stance: Dictionary = data().get("_stance", {})
		if tgt_id == "pc" and bool(stance.get("dodge", false)):
			hindered = true
		if tgt_id == "pc" and bool(stance.get("reckless", false)):
			helped = true
		if att_id == "pc" and spell == "" and not bool(a["ranged"]) and (bool(stance.get("reckless", false)) or way() == "reckless"):
			helped = true
			f["notes"].append(["Reckless — advantage, and so have they on you until your next turn" if way() == "reckless" else "Reckless — advantage", "gold"])
		if att_id == "pc" and str(data().get("_vow", "")) in ["?", tgt_id]:
			helped = true
			f["notes"].append(["Your vow — advantage" if data()["_vow"] == tgt_id else "Strike it, and your vow is against this one — advantage", "gold"])
		if att_id == "pc" and data().get("_tides", false):
			helped = true
			f["notes"].append(["Tides of Chaos — advantage", "gold"])
		if att_id == "pc" and spell == "" and stance.has("unseen"):
			helped = true
			f["notes"].append(["Out of the shadows — advantage", "gold"])
		if att_id == "pc" and str(GameState.sheet().get("subclass", "")) == "Assassin" and int(data()["round"]) == 1 \
				and order(data()).map(func(m): return str(m["id"])).find(tgt_id) > int(data()["turn"]):
			helped = true
			f["notes"].append(["It has not acted yet — advantage", "gold"])
		if att_id == "pc" and spell == "":
			_add_extras(f, tgt, to, (helped and not hindered), (hindered and not helped))
		for cd in tgt.get("conditions", []) if att_id == "pc" else []:
			if _cond_name(cd) == "hexed" or (_cond_name(cd) == "marked" and spell == ""):
				a["extras"].append({"n": 1, "sides": 6, "why": cd["by"]})
				f["notes"].append(["%s — +1d6" % cd["by"], "gold"])
		for cd in att.get("conditions", []):
			if _cond_name(cd) == "bardic" and cd.has("valor"):
				a["extras"].append({"n": 1, "sides": int(cd["bless"]), "why": "Valor"})
				f["notes"].append(["Valor — +1d%d damage" % int(cd["bless"]), "gold"])
		if level(from) > level(to):
			a["mod"] = int(a["mod"]) + EDGE
			f["notes"].append(["From above, +%d to hit" % EDGE, "gold" if att.get("side") == "ally" else "danger"])
		if not bool(a["ranged"]) and not free and _flanked(att_id, from, tgt_id, to):
			a["mod"] = int(a["mod"]) + EDGE
			f["notes"].append(["Flanked, +%d to hit" % EDGE, "gold" if att.get("side") == "ally" else "danger"])
	if helped != hindered:
		f["mode"] = "adv" if helped else "dis"
	var cover_ac := 0 if bool(a["pierce"]) else int(COVER_AC[f["cover"]])
	if cover_ac > 0 and (not saves or str(a["save"]) == "DEX"):
		f["notes"].push_front(["%s, +%d to its AC" % [COVER_WORD[f["cover"]], cover_ac], "danger"])
	var ac := Rules.eff_ac(GameState.sheet(), GameState.inv()) if tgt_id == "pc" else (int(tgt["ac"]) if tgt.get("ac") != null else 12)
	f["ac"] = ac + cover_ac + (2 if has_cond(tgt_id, "haste") else 0)
	# The odds, counted off the die rather than estimated.
	if bool(a["auto"]):
		f["chance"] = 1.0
	elif saves:
		var save_mod := _save_mod(tgt_id, str(a["save"]))
		for e in _fx(tgt, true):
			if str(e.get("save", "")) == "dis" and str(a["save"]) in ["STR", "DEX"]:
				f["mode"] = "dis"
			f["bless"] = maxi(int(f["bless"]), int(e.get("bless", 0)))
		if str(a["save"]) == "DEX":
			save_mod += cover_ac
			if tgt_id == "pc" and GameState.has_trait("Danger Sense"):
				f["mode"] = "adv" if str(f["mode"]) == "" else ""
		f["save_mod"] = save_mod
		f["dc"] = int(a.get("dc", Rules.spell_save_dc(GameState.sheet())))
		f["chance"] = _over_bless(f, func(b):
			var p := clampf(float(int(f["dc"]) - 1 - save_mod - b) / 20.0, 0.0, 1.0)
			return p if str(f["mode"]) == "" else (p * p if str(f["mode"]) == "adv" else 1.0 - (1.0 - p) * (1.0 - p)))
	else:
		f["chance"] = _over_bless(f, func(b):
			var p := 0.0
			for r in range(2, 21):
				if r >= int(a["crit"]) or r + int(a["mod"]) + b >= int(f["ac"]):
					p += 0.05
			return p if str(f["mode"]) == "" else (1.0 - (1.0 - p) * (1.0 - p) if str(f["mode"]) == "adv" else p * p))
	if att_id == "pc" and spell == "" and way() == "lucky":
		f["chance"] = 1.0 - pow(1.0 - float(f["chance"]), 2)
	# A foe's blow has no type: it is steel, tooth and club, which is what rage shrugs off.
	if tgt_id == "pc" and GameState.raging() and (str(a["type"]) == "" or str(GameState.sheet().get("subclass", "")).begins_with("Totem Warrior")):
		a["mult"] = float(a["mult"]) * 0.5
	# Typed defences are math, so the preview may say so.
	if str(att.get("side", "")) == "ally" and str(tgt.get("side", "")) == "enemy" and str(a["type"]) != "":
		var e := _beast(who)
		if e.get("vuln", []).has(a["type"]):
			a["mult"] = 2.0
			f["notes"].append(["Vulnerable to %s" % a["type"], "gold"])
		elif e.get("resist", []).has(a["type"]):
			a["mult"] = 0.5
			f["notes"].append(["Resists %s" % a["type"], "danger"])
	var twice := 2 if bool(f["sure_crit"]) and not bool(a["auto"]) else 1
	var dice := int(a["n"]) * twice + (int(a["crit_dice"]) if twice == 2 else 0)
	var lo := dice + int(a["plus"])
	var hi := dice * int(a["sides"]) + int(a["plus"])
	for e in a["extras"]:
		lo += int(e["n"]) * twice
		hi += int(e["n"]) * int(e["sides"]) * twice
	f["lo"] = maxi(1, roundi(lo * float(a["mult"])))
	f["hi"] = maxi(1, roundi(hi * float(a["mult"])))
	return f


const EDGE := 2      # what high ground, or a friend behind your target, adds to the roll


## Is somebody on the attacker's side, close and able, on the far side of the target?
func _flanked(att_id: String, from: Array, tgt_id: String, to: Array) -> bool:
	var mid := _middle(to)
	var off := (_middle(from) - mid).normalized()
	var side := str(combatant(att_id).get("side", ""))
	for m in hostiles(tgt_id):
		var id := str(m["id"])
		if id == att_id or str(m.get("side", "")) != side or int(body(m)["range"]) > 0 or _incapable(m) or not positions().has(id):
			continue
		var at := cells_of(id)
		if (_middle(at) - mid).normalized().dot(off) < -0.9 and touches(at, to, 1):
			return true
	return false


func _middle(at: Array) -> Vector2:
	return Vector2(int(at[0][0]) + int(at.back()[0]) + 1, int(at[0][1]) + int(at.back()[1]) + 1) * 0.5


## What the hero's training adds to this blow at this target. Sneak Attack wants a light
## or ranged weapon, and either advantage, a friend beside the target, or no friend left
## standing (BT-19: a rogue alone never had it, and won less from level 5 than at 4). It
## and Colossus Slayer come once a round.
func _add_extras(f: Dictionary, tgt: Dictionary, at: Array, helped: bool, hindered: bool) -> void:
	var a: Dictionary = f["atk"]
	var used: Dictionary = _budget(data()).get("once", {})
	var s := GameState.sheet()
	var props := weapon_props(_pc_weapon_name())
	var dice := 0
	for t in s.get("features", []):
		if str(t).begins_with("Sneak Attack "):
			dice = maxi(dice, int(str(t).trim_prefix("Sneak Attack ").get_slice("d", 0)))
	if dice > 0 and not used.has("Sneak Attack") and not hindered and not GameState.in_form() and (props["ranged"] or props["finesse"]):
		var pals: Array = data()["combatants"].filter(func(m): return m.get("side") == "ally" and m["id"] != "pc" and int(m.get("hp", 0)) > 0 and not _incapable(m))
		if helped or pals.is_empty() or pals.any(func(m): return gap(cells_of(str(m["id"])), at) <= 1):
			a["extras"].append({"n": dice, "sides": 6, "why": "Sneak Attack", "once": true})
		else:
			f["notes"].append(["No sneak attack: you need advantage, a friend beside it, or to be on your own", "ink_soft"])
	if str(s.get("subclass", "")) == "Hunter" and not used.has("Colossus Slayer") and int(tgt["hp"]) < int(tgt["hpMax"]):
		a["extras"].append({"n": 1, "sides": 8, "why": "Colossus Slayer", "once": true})
	for e in a["extras"]:
		if e["why"] == "Divine Smite" and (undead(tgt) or _fiend_re.search(str(tgt["name"])) != null):
			e["n"] = 3
		f["notes"].append(["%s — +%dd%d" % [e["why"], e["n"], e["sides"]], "gold"])


## The blow landed: what comes once a round is used, and a smite is paid for.
func _use_extras(a: Dictionary) -> void:
	if a["extras"].is_empty():
		return
	var c := data()
	var b := _budget(c)
	for e in a["extras"]:
		if e.has("once"):
			b["once"] = b.get("once", {}).merged({e["why"]: true}, true)
		elif e["why"] == "Divine Smite":
			var s := GameState.sheet()
			s["mana"] = maxi(0, int(s["mana"]) - Rules.mana_cost(1))
			GameState.set_sheet(s)
	save(c)
	if not can_pay(way()):
		set_way("")


## A die somebody gave you is for one roll, and so is the light on whoever you struck at.
func _spend_inspiration(id := "pc", at := "") -> void:
	var c := data()
	combatant(id)["conditions"] = combatant(id).get("conditions", []).filter(func(cd): return _cond_name(cd) != "bardic")
	if not combatant(at).is_empty():
		combatant(at)["conditions"] = combatant(at).get("conditions", []).filter(func(cd): return _cond_name(cd) != "outlined")
	if id != "pc":
		save(c)
		return
	c.erase("_tides")
	if str(c.get("_vow", "")) == "?":
		c["_vow"] = at
	save(c)
	var s := GameState.sheet()
	var left: Array = s.get("conditions", []).filter(func(cd): return not _cond_name(cd).begins_with("bardic inspiration"))
	if left.size() < s.get("conditions", []).size():
		s["conditions"] = left
		GameState.set_sheet(s)


var _undead_re := RegEx.create_from_string("(?i)undead|skeleton|zombie|ghoul|wight|specter|spectre|ghost|wraith|vampire|mummy|\\blich|walking dead|dead warrior|deathless")
var _fiend_re := RegEx.create_from_string("(?i)demon|devil|\\bimp\\b|fiend|hellhound")


func undead(m: Dictionary) -> bool:
	var nm := str(m.get("name", ""))
	return _undead_re.search("%s %s %s" % [nm, str(_beast(nm).get("name", "")), str(_beast(nm).get("desc", ""))]) != null


## The undead within 30 ft that a holy word could turn.
func turnable() -> Array:
	return hostiles("pc").filter(func(m): return undead(m) and not has_cond(str(m["id"]), "frightened") and gap(cells_of("pc"), cells_of(str(m["id"]))) * FEET_PER_CELL <= 30)


## → what to say
func turn_undead() -> String:
	return _awe("Turn Undead — you raise your faith like a torch", turnable(), "the holy word", "WIS", 10, "turned")


func near_foes() -> Array:
	return hostiles("pc").filter(func(m): return gap(cells_of("pc"), cells_of(str(m["id"]))) * FEET_PER_CELL <= 10 and not has_cond(str(m["id"]), "frightened"))


## Preserve Life: five hit points a level, to whoever within 30 ft is worst off, and
## nobody past half of what they can have.
func _wanting() -> Array:
	var out: Array = data()["combatants"].filter(func(m): return m.get("side") == "ally" and not is_dead(m) and _short(m) > 0 \
		and gap(cells_of("pc"), cells_of(str(m["id"]))) * FEET_PER_CELL <= 30)
	out.sort_custom(func(p, q): return float(p["hp"]) / float(p["hpMax"]) < float(q["hp"]) / float(q["hpMax"]))
	return out


func _short(m: Dictionary) -> int:
	@warning_ignore("integer_division")
	return int(m["hpMax"]) / 2 - int(m["hp"])


func preserve_life() -> String:
	var pool := 5 * int(GameState.sheet().get("level", 1))
	var got: Array[String] = []
	for m in _wanting():
		var n := mini(pool, _short(m))
		if n > 0:
			pool -= n
			got.append(_mend(str(m["id"]), n))
	return "*Preserve Life — light goes out from you to the worst hurt: %s.*" % ", ".join(got)


func fey_presence() -> String:
	return _awe("Fey Presence — for a moment they see what your patron sees", near_foes(), "your patron", "", 2, "frightened")


func _awe(says: String, foes: Array, by: String, again: String, left: int, word: String) -> String:
	var dc := Rules.spell_save_dc(GameState.sheet())
	var said: Array[String] = []
	for m in foes:
		var sv := _save({"mode": "", "save_mod": _foe_save(m), "dc": dc, "bless": 0})
		if not bool(sv["saved"]):
			_lay_on(str(m["id"]), {"name": "frightened", "by": by, "from": "pc", "save": again, "left": left})
		said.append("%s rolls **%d** and %s" % [_named(m), int(sv["total"]), "stands" if bool(sv["saved"]) else "is **%s**" % word])
	return "*%s, WIS save against %d. %s.*" % [says, dc, ", ".join(said)]


## Odds averaged over a blessing's die, or just the odds.
func _over_bless(f: Dictionary, odds: Callable) -> float:
	var n := int(f["bless"])
	if n == 0:
		return odds.call(0)
	var sum := 0.0
	for b in range(1, n + 1):
		sum += float(odds.call(b))
	return sum / n


## A shooter with a living, able enemy at arm's length.
func _threatened(id: String, from: Array) -> bool:
	for h in hostiles(id):
		if not _incapable(h) and touches(cells_of(str(h["id"])), from, 1):
			return true
	return false


## Roll a forecast. → {hit, crit, roll, total, dmg, text}
func _roll(f: Dictionary) -> Dictionary:
	var a: Dictionary = f["atk"]
	var die := Rules.roll_d20(str(f["mode"]))
	var roll := int(die["roll"])
	var extra := randi_range(1, int(f["bless"])) if int(f["bless"]) > 0 else 0
	var total := roll + int(a["mod"]) + extra
	var crit: bool = roll >= int(a["crit"])
	var hit: bool = bool(a["auto"]) or crit or (roll != 1 and total >= int(f["ac"]))
	crit = crit or (hit and bool(f["sure_crit"]))
	return {"hit": hit, "crit": crit and not bool(a["auto"]), "roll": roll, "total": total,
		"dmg": _damage(a, crit and not bool(a["auto"])) if hit else 0, "text": Rules.d20_text(die) + (" + d%d %d" % [int(f["bless"]), extra] if extra > 0 else "")}


## The save a forecast describes, rolled. → {total, saved, text}
func _save(f: Dictionary, id := "") -> Dictionary:
	var die := Rules.roll_d20(str(f["mode"]))
	var extra := randi_range(1, int(f["bless"])) if int(f["bless"]) > 0 else 0
	var total := int(die["roll"]) + int(f["save_mod"]) + extra
	if id == "pc" and total < int(f["dc"]) and GameState.has_trait("Indomitable") and GameState.feature_uses_left("Indomitable") > 0:
		GameState.spend_use("Indomitable")      # nobody ever wants to keep it for a worse one
		var again := _save(f)
		return again.merged({"text": "%s, and **Indomitable**: %s" % [Rules.d20_text(die), again["text"]], "again": true}, true)
	return {"total": total, "saved": int(f["dc"]) > 0 and total >= int(f["dc"]), "text": Rules.d20_text(die) + (" + d4 %d" % extra if extra > 0 else "")}


func _damage(a: Dictionary, crit := false) -> int:
	var dmg := int(a["plus"])
	for i in int(a["n"]) * (2 if crit else 1) + (int(a["crit_dice"]) if crit else 0):
		dmg += randi_range(1, int(a["sides"]))
	for e in a["extras"]:
		for i in int(e["n"]) * (2 if crit else 1):
			dmg += randi_range(1, int(e["sides"]))
	return maxi(1, roundi(maxi(1, dmg) * float(a["mult"])))


## Take it off a foe or a companion. → {fell, won, left}
func _hurt(tgt_id: String, dmg: int) -> Dictionary:
	var c := data()
	var m := combatant(tgt_id)
	var woke := ""
	for cd in m.get("conditions", []).filter(func(x): return _cond_name(x) == "beast"):
		var took := mini(dmg, int(cd["soak"]))
		dmg -= took
		cd["soak"] = int(cd["soak"]) - took
		woke = " — the wolf takes %d of it" % took
		if int(cd["soak"]) <= 0:
			m["conditions"].erase(cd)
			woke += ", and is %s again" % str(m.get("name", "itself"))
	m["hp"] = maxi(0, int(m.get("hp", 0)) - dmg)
	var ends := func(e): return e.has("wakes") or e.has("frail")
	if dmg > 0 and _fx(m).any(ends):
		woke = " — no longer " + ", ".join(_fx(m).filter(ends).map(func(e): return str(e["shown"])))
		m["conditions"] = m["conditions"].filter(func(cd): return not ends.call(_fx({"conditions": [cd]})[0]))
	var fell := int(m["hp"]) <= 0
	if fell:      # what it held fast is loose
		for x in c["combatants"]:
			x["conditions"] = x.get("conditions", []).filter(func(cd): return not (cd is Dictionary and _cond_name(cd) == "restrained" and str(cd.get("from", "")) == tgt_id))
	save(c)
	return {"fell": fell, "won": fell and won(),
		"left": (" — %s falls!" % _named(m).replace("The ", "the ")) if fell else " (%d/%d left)%s" % [int(m["hp"]), int(m["hpMax"]), woke]}


func won() -> bool:
	var foes: Array = data().get("combatants", []).filter(func(m): return m.get("side") == "enemy")
	return not foes.is_empty() and foes.all(func(m): return int(m.get("hp", 0)) <= 0)


# ── Moving with a purpose: the same chooser for you, your friends and them ──
## The best square to attack `tgt_id` from within `budget` cells of movement.
## → {at, path, cost, f, provokes} or {}. Staying put is a square like any other.
func best_stance(id: String, tgt_id: String, budget: int, spell := "", fl := {}) -> Dictionary:
	if fl.is_empty():
		fl = _flood(cell_of(id), budget, id)
	var me := combatant(id)
	var span := int(body(me)["span"])
	var a := attack_of(me, spell)
	var to := cells_of(tgt_id)
	var far := int(a["long"]) if bool(a["ranged"]) else int(a["reach"])
	var best := {}
	var best_score := -INF
	var fire := hot(id)
	var hurts := 0.0 if fire.is_empty() else 100.0 * minf(1.0, singe(id) / maxf(1.0, float(me.get("hp", 1))))
	for sq in fl["cost"]:
		var cost := int(fl["cost"][sq])
		var here := footprint([sq.x, sq.y], span)
		var d := gap(here, to)
		if cost > budget or d > far:
			continue
		var f := forecast(id, tgt_id, spell, [sq.x, sq.y])
		if not bool(f["ok"]):
			continue
		var score := float(f["chance"]) * 100.0 - cost
		if bool(a["ranged"]) and id != "pc":
			# A shooter wants something in front of it and distance behind it.
			score += 9.0 * COVER_RANK.find(cover_from(to, here)) + 2.0 * minf(d, 8.0)
		if score <= best_score:
			continue
		var path := _path(fl, sq)
		var risk := provokers(id, path)
		score -= 25.0 * risk.size()
		var burns := not fire.is_empty() and (walks_into(id, path, fire) > 0 or here.any(func(q): return fire.has(Vector2i(q[0], q[1]))))
		if burns:
			score -= hurts
		if score > best_score:
			best_score = score
			best = {"burns": burns, "at": [sq.x, sq.y], "path": path, "cost": cost, "f": f, "provokes": risk, "score": score, "target": tgt_id}
	return best


# ── Spells that stay ────────────────────────────────────────────────────────
## A spell's `stays`: "cloud" keeps its squares, "around" goes where the caster goes and
## knows their friends, "calls" is a storm that sends another bolt each turn for the
## asking, or a weapon that strikes again. It is a zone on the fight for as long as its caster keeps it up:
## {spell, power, cells, burnt: {id: the turn it last burned them}}
func stays(nm: String) -> String:
	return str(Rules.spell_named(nm).get("stays", "")) if nm != "" else ""


func zones() -> Array:
	return data().get("zones", [])


func _zone_of(nm: String) -> Dictionary:
	for z in zones():
		if str(z["spell"]) == nm:
			return z
	return {}


## The storm is already up there: the next bolt is yours for an action and no more.
func called(nm: String) -> bool:
	return (stays(nm) == "calls" and not _zone_of(nm).is_empty()) or (is_mark(nm) and str(data().get("_conc", "")) == nm \
		and not data()["combatants"].any(func(m): return int(m.get("hp", 0)) > 0 and has_cond(str(m["id"]), does(nm))))


## Hex and Hunter's Mark: no roll, a d6 on every hit of yours, and yours to move for
## nothing once the one that had it falls.
func is_mark(nm: String) -> bool:
	return does(nm) in ["hexed", "marked"]


## Under an open sky, with a storm in it.
func _stormy() -> bool:
	var wx = GameState.clock().get("wx")
	return wx is Dictionary and str(wx.get("name", "")).contains("storm") and not str(data().get("stencil", "")) in ["hall", "cave", "dungeon"]


## Magic that goes round this one: spirits know their friends, and Sculpt Spells flows
## past yours.
func spares(nm: String, id: String) -> bool:
	if combatant(id).get("side") != "ally":
		return false
	return stays(nm) == "around" or (id != "pc" and str(GameState.sheet().get("subclass", "")) == "Evoker")


func _lay_zone(nm: String, b: Dictionary) -> void:
	var c := data()
	var burnt := {}
	for id in b["hit"]:
		burnt[id] = _turn_key(c)
	c["zones"] = zones() + [{"spell": nm, "power": power(), "cells": b["cells"] if stays(nm) == "cloud" else {}, "burnt": burnt}]
	save(c)


## The squares it covers now → {"x,y": true}
func zone_cells(z: Dictionary) -> Dictionary:
	return blast(str(z["spell"]), cell_of("pc"))["cells"] if stays(str(z["spell"])) == "around" else z["cells"]


## Ground that burns this one → {square: the zone it belongs to}
func hot(id: String) -> Dictionary:
	var out := {}
	for z in zones():
		if not spares(str(z["spell"]), id):
			var cells := zone_cells(z)
			for k in cells:
				out[Vector2i(int(str(k).get_slice(",", 0)), int(str(k).get_slice(",", 1)))] = z
	return out


## Where on this path it steps into one from outside: the index, or -1.
func walks_into(id: String, path: Array, fire := hot(id)) -> int:
	var was := true
	if not fire.is_empty():
		var span := int(body(combatant(id))["span"])
		for i in path.size():
			var now := footprint(path[i], span).any(func(q): return fire.has(Vector2i(q[0], q[1])))
			if now and not was:
				return i
			was = now
	return -1


## What it would be rolling in there, with the strength the spell was cast at.
func _singed(id: String, z: Dictionary) -> Dictionary:
	var me := combatant("pc")
	var now := power()
	me["power"] = int(z["power"])
	var f := forecast("pc", id, str(z["spell"]), cell_of(id))
	me["power"] = now
	return f


## About how much one burn takes off it.
func singe(id: String) -> float:
	var worst := 0.0
	for z in zones():
		if z["cells"].is_empty() and stays(str(z["spell"])) != "around":
			continue
		var f := _singed(id, z)
		worst = maxf(worst, (int(f["lo"]) + int(f["hi"])) / 2.0 * (0.5 + float(f["chance"]) / 2.0))
	return worst


## It stands in one, or has just stepped or been thrown there (`at`): a save, or burn.
## Once in any one turn. → {msg, fell, won, down}
func burn(id: String, at: Array = []) -> Dictionary:
	var out := {"msg": "", "fell": false, "won": false, "down": false}
	var m := combatant(id)
	var fire := hot(id)
	var z := {}
	for q in footprint(at if not at.is_empty() else cell_of(id), int(body(m)["span"])):
		z = fire.get(Vector2i(q[0], q[1]), z)
	if z.is_empty() or m.has("was_at") or int(m.get("hp", 0)) <= 0 or str(z["burnt"].get(id, "")) == _turn_key(data()):
		return out
	z["burnt"][id] = _turn_key(data())
	save(data())
	var f := _singed(id, z)
	var a: Dictionary = f["atk"]
	var sv := _save(f, id)
	var dmg := _damage(a)
	if bool(sv["saved"]):
		@warning_ignore("integer_division")
		dmg = dmg / 2
	dmg = _slip(id, a, bool(sv["saved"]), dmg)
	var left := ""
	if id == "pc":
		var after := _hurt_pc(dmg)
		out["down"] = int(after["hp"]) <= 0
		left = (" — **you go down!**" if out["down"] else " (%d/%d left)" % [int(after["hp"]), int(after["hpMax"])]) + str(after["lost"]).replace("*", "")
	else:
		var h := _hurt(id, dmg)
		out.merge({"fell": h["fell"], "won": h["won"]}, true)
		left = str(h["left"])
		if not bool(sv["saved"]) and not bool(h["fell"]):      # on its own turn, that turn does not count
			_inflict(id, str(a["leaves"]), str(z["spell"]), 1 + int(not at.is_empty() and str(current(data()).get("id", "")) == id))
	out["msg"] = "*%s in your **%s** — %s save %s %+d = **%d** vs %d → **%d %s damage**%s%s.*" % ["You are" if id == "pc" else _named(m) + " is", z["spell"],
		a["save"], sv["text"], int(f["save_mod"]), int(sv["total"]), int(f["dc"]), dmg, a["type"], _type_tag(a), left]
	return out


# ── Spells that split ───────────────────────────────────────────────────────
## `rays` in spells.json: that many, one more for each circle above its own, each with
## its own roll and its own target. The first pays for them all; they are yours until
## the turn ends.
func rays(nm: String) -> int:
	return int(Rules.spell_named(nm)["rays"]) + power() if Rules.spell_named(nm).has("rays") else (2 if bend() == "twin" else 0)


func rays_left(nm: String) -> int:
	var r: Dictionary = data().get("_rays", {})
	return int(r["left"]) if nm != "" and str(r.get("spell", "")) == nm and str(r["turn"]) == _turn_key(data()) else 0


# ── Getting out of it ───────────────────────────────────────────────────────
## One step past the rim: the last square of a path that leaves the field.
const OFF := [-99, -99]


## The way off the field for `id`: the nearest stretch of rim it can walk to, sooner
## one that does not lead past an enemy. → {path, costs} or {} (cornered).
## `anyway` looks through the bodies in the way: is there a way out at all?
func way_out(id: String, anyway := false) -> Dictionary:
	var span := int(body(combatant(id))["span"])
	var fl := _walk_from(cell_of(id), 999, span) if anyway else _flood(cell_of(id), 999, id)
	var size := field_size()
	var them := hostiles(id).map(func(h): return cells_of(str(h["id"])))
	var best := Vector2i(-1, -1)
	var least := 9999
	for sq in fl["cost"]:
		if sq.x > 0 and sq.y > 0 and sq.x + span < size.x and sq.y + span < size.y:
			continue
		var cost := int(fl["cost"][sq])
		for t in them:
			cost += maxi(0, 6 - gap([[sq.x, sq.y]], t))
		if cost < least:
			least = cost
			best = sq
	if best.x < 0:
		return {}
	var path := _path(fl, best)
	return {"path": path, "costs": path.map(func(p): return int(fl["cost"][Vector2i(p[0], p[1])]))}


## As much of that way as `legs` allow. `out`: with a step to spare at the end of it.
func leg(way: Dictionary, legs: int) -> Dictionary:
	var path: Array = []
	for i in way["path"].size():
		if int(way["costs"][i]) <= legs:
			path.append(way["path"][i])
	return {"path": path, "out": path.size() == way["path"].size() and int(way["costs"].back()) < legs}


## Does this foe's nerve hold? Asked as its turn begins, once when it is down to a
## quarter of its health and once when half its side is gone (for a coward, the first
## of them). Undead, machines and the mindless are never asked, and neither is
## anything with nowhere to run. → what to say, "" while it stands
func lose_heart(id: String) -> String:
	var m := combatant(id)
	var kind := str(traits_of(str(m.get("name", "")))["nerve"])
	if m.get("side") != "enemy" or int(m.get("hp", 0)) <= 0 or kind == "none" or has_cond(id, "routed") or _incapable(m) or undead(m):
		return ""
	var band: Array = data()["combatants"].filter(func(x): return x.get("side") == "enemy")
	var lost := band.filter(func(x): return int(x.get("hp", 0)) <= 0).size()
	var asked: Array = m.get("asked", [])
	var why := ""
	if lost > 0 and (kind == "low" or lost * 2 >= band.size()) and not asked.has("lost"):
		asked.append("lost")
		why = "with its friends falling"
	if int(m["hp"]) * 4 <= int(m["hpMax"]) and not asked.has("hurt"):
		asked.append("hurt")
		why = "badly hurt"
	m["asked"] = asked
	if why == "" or way_out(id).is_empty():
		return ""
	# It smells blood: nobody runs from a hero who is about to drop.
	var you := combatant("pc")
	var f := {"mode": "adv" if int(you.get("hp", 1)) * 3 <= int(you.get("hpMax", 1)) else "", "save_mod": _foe_save(m), "dc": 15 if kind == "low" else 10, "bless": 0}
	var sv := _save(f)
	save(data())
	if bool(sv["saved"]):
		return ""
	_lay_on(id, {"name": "routed"})
	return "*%s, %s, loses its nerve (WIS save %s %+d = **%d** vs %d) and **runs for it**.*" % [_named(m), why, sv["text"], int(f["save_mod"]), int(sv["total"]), int(f["dc"])]


# ── Words in a fight (BT-16) ────────────────────────────────────────────────
## A threat sends them running; mercy has them drop everything and go. Either is a bonus
## action and a roll against how badly it is going for them.
const WORDS := {"threaten": ["Threaten", "Intimidation"], "spare": ["Offer mercy", "Persuasion"]}


## What it takes to talk `id` out of this fight, or 0 for one that cannot be talked to.
func words_dc(id: String, how: String) -> int:
	var m := combatant(id)
	var kind := str(traits_of(str(m.get("name", "")))["nerve"])
	if m.get("side") != "enemy" or int(m.get("hp", 0)) <= 0 or kind == "none" or undead(m) or has_cond(id, "routed") or leaves_behind(_kind_of(m)) in ["", "parts"] \
			or (how == "spare" and leaves_behind(_kind_of(m)) != "coin"):
		return 0
	var all: Array = data()["combatants"]
	var up := func(side: String) -> int: return all.filter(func(x): return x.get("side") == side and int(x.get("hp", 0)) > 0).size()
	var fell: int = all.filter(func(x): return x.get("side") == "enemy" and int(x.get("hp", 0)) <= 0).size()
	var you := combatant("pc")
	var hurt := float(m["hp"]) / maxf(1.0, float(m["hpMax"]))
	var dc := 12 if kind == "low" else 15
	dc -= 6 if hurt <= 0.25 else 3 if hurt <= 0.5 else 0
	dc -= mini(4, 2 * fell)
	dc += 3 if up.call("enemy") > up.call("ally") else -2 if up.call("enemy") < up.call("ally") else 0
	dc += 4 if int(you.get("hp", 1)) * 3 <= int(you.get("hpMax", 1)) else 0
	dc += 3 if how == "spare" and hurt > 0.5 and fell == 0 else 0      # mercy, from somebody who is not winning
	return clampi(dc, 5, 25)


## Why `id` will not hear it now, or "".
func words_why(id: String, how: String) -> String:
	var m := combatant(id)
	var dc := words_dc(id, how)
	if int(combatant("pc").get("hp", 0)) <= 0:
		return "You are down."
	if dc == 0:
		return "%s is past talking to." % _named(m)
	if bool(_budget(data()).get("bonusUsed", false)) or _incapable(combatant("pc")):
		return "Your bonus action is spent this turn."
	if distance(cell_of("pc"), cell_of(id)) > 12 or not has_los(cell_of("pc"), cell_of(id)):
		return "%s cannot hear you from there." % _named(m)
	if dc >= int(m.get("heard", 99)):
		return "%s has heard you. It would have to be going worse for them." % _named(m)
	return ""


func words_odds(id: String, how: String) -> int:
	var p := clampf((21 - words_dc(id, how) + Rules.check_mod(GameState.sheet(), {"skill": WORDS[how][1], "ability": "CHA"})) / 20.0, 0.0, 1.0)
	return roundi(100.0 * (p * p if Rules.hampered(GameState.sheet()) else p))


## → {msg, roll, came: "yields" / "runs" / "stands" / "laughs"}, or {why}
func parley(id: String, how: String) -> Dictionary:
	var why := words_why(id, how)
	if why != "":
		return {"why": why}
	var m := combatant(id)
	var dc := words_dc(id, how)
	var c := data()
	_budget(c)["bonusUsed"] = true
	m["heard"] = dc
	save(c)
	var r: Dictionary = Rules.resolve_check({"skill": WORDS[how][1], "ability": "CHA", "dc": dc}, GameState.sheet(), GameState.inv())
	var by := int(r["total"]) - dc
	var person := leaves_behind(_kind_of(m)) == "coin"
	var came := "laughs" if by <= -5 and person else "stands" if by < 0 else "yields" if person and (how == "spare" or by >= 5 or way_out(id).is_empty()) else "runs"
	var line := "*You %s. %s*" % ["threaten %s" % _named(m).replace("The ", "the ") if how == "threaten" else "offer %s mercy" % _named(m).replace("The ", "the "), str(r["text"]).replace("*", "")]
	match came:
		"yields":
			m["yielded"] = true
			depart(id)
			line += "\n*%s **yields**: drops the weapon, hands over the purse and goes.*" % _named(m)
		"runs":
			_lay_on(id, {"name": "routed"})
			line += "\n*%s **breaks and runs**.*" % _named(m)
		"laughs":
			line += "\n*%s **laughs at you**.*" % _named(m)
		_:
			line += "\n*%s **does not listen**.*" % _named(m)
	return {"msg": line, "roll": int(r["roll"]), "came": came}


## Who typed words are for: the one they name, else the nearest who would hear them.
func listener(text: String, how: String) -> String:
	var ears: Array = hostiles("pc").map(func(m): return str(m["id"])).filter(func(id): return words_why(id, how) == "")
	ears.sort_custom(func(a, b): return distance(cell_of("pc"), cell_of(a)) < distance(cell_of("pc"), cell_of(b)))
	for id in ears:
		if text.containsn(str(combatant(id)["name"])):
			return id
	for id in ears:
		if text.containsn(_kind_of(combatant(id))):
			return id
	return ears[0] if not ears.is_empty() else ""


## Somebody here who would take your purse and let you go, or "".
func takes_surrender() -> String:
	var worn: Array = GameState.inv().get("equipped", {}).values().map(func(x): return str(x))
	var worth: bool = int(GameState.sheet().get("gold", 0)) > 0 or GameState.inv()["items"].any(func(it): return not str(it.get("id", "")) in worn)
	return _robber() if worth and not GameState.on_loan() and int(GameState.sheet()["hp"]) > 0 else ""


## Everyone still standing against you is running.
func all_routed() -> bool:
	var foes: Array = data()["combatants"].filter(func(m): return m.get("side") == "enemy" and int(m.get("hp", 0)) > 0)
	return not foes.is_empty() and foes.all(func(m): return m.has("was_at") or has_cond(str(m["id"]), "routed"))


## Off the field and out of the fight, alive. Out of it is what 0 HP already means to
## everything that counts, so `gone` is only for who asks what became of it.
func depart(id: String) -> void:
	var m := combatant(id)
	m["hp"] = 0
	m["gone"] = true
	m["conditions"] = []
	var pos := positions()
	pos.erase(id)
	save(data())
	save_positions(pos)


## What a foe or companion does with its turn → {target ("" = no attack), path}, and for
## one with something better than its blow, {cast, aim}.
func plan(id: String) -> Dictionary:
	var p := _plan_blow(id)
	return p if p.has("flees") or p.has("wake") or p.has("tend") else p.merged(_cast_for(id, p), true)


# ── Foes that cast ──────────────────────────────────────────────────────────
## Whether its breath, burst, binding or mending is worth more than its blow, from where
## it stands or from where it was going. Weighed in hit points. → {target: "", path, cast, aim} or {}
func _cast_for(id: String, p: Dictionary) -> Dictionary:
	var m := combatant(id)
	var kind := casts(id)
	if kind == "" or bool(m.get("drained", false)):
		return {}
	var a := attack_of(m)
	var blow := (int(a["n"]) * (int(a["sides"]) + 1) / 2.0 + int(a["plus"])) * float(a["mult"])
	var most := 0.0
	if str(p["target"]) != "":
		most = blow * float(forecast(id, str(p["target"]), "", p["path"].back() if not p["path"].is_empty() else [])["chance"])
	var out := {}
	var ways: Array = [[]] if p["path"].size() < 2 else [[], p["path"]]
	for way in ways:
		var seat: Array = cell_of(id) if way.is_empty() else way.back()
		if kind == "mend":
			for x in data()["combatants"]:
				if x.get("side") == m.get("side") and positions().has(str(x["id"])) and int(x["hp"]) > 0 and int(x["hp"]) * 2 <= int(x["hpMax"]) \
						and (x["id"] == id or (distance(seat, cell_of(str(x["id"]))) <= int(CASTS[kind]["long"]) and has_los(seat, cell_of(str(x["id"]))))):
					var gain := minf(blow, int(x["hpMax"]) - int(x["hp"]))
					if gain > most:
						most = gain
						out = {"target": "", "path": way, "cast": kind, "aim": str(x["id"])}
			continue
		for t in hostiles(id):
			var tid := str(t["id"])
			if kind == "bind":
				var f := forecast(id, tid, kind, seat)
				if bool(f["ok"]) and not has_cond(tid, "restrained") and not has_cond(tid, "invisible") and _bind_worth(id, tid) * blow * float(f["chance"]) > most:
					most = _bind_worth(id, tid) * blow * float(f["chance"])
					out = {"target": "", "path": way, "cast": kind, "aim": tid}
				continue
			var b := blast(kind, cell_of(tid), id, seat)
			var worth := 0.0
			for hit in b["hit"] if bool(b["ok"]) else []:
				var f := forecast(id, str(hit), kind, b["origin"])
				var hurts := minf(float(combatant(hit)["hp"]), (int(f["lo"]) + int(f["hi"])) / 2.0 * (0.5 + float(f["chance"]) / 2.0))
				worth += hurts if combatant(hit).get("side") != m.get("side") else -1.5 * hurts
			if worth > most:
				most = worth
				out = {"target": "", "path": way, "cast": kind, "aim": cell_of(tid)}
	return out


## Less than a blow, unless its friends stand round you to make the most of it.
func _bind_worth(id: String, tgt_id: String) -> float:
	var side := str(combatant(id).get("side", ""))
	return 0.8 + 0.5 * hostiles(tgt_id).filter(func(m): return str(m["id"]) != id and str(m.get("side", "")) == side and not _incapable(m) and gap(cells_of(str(m["id"])), cells_of(tgt_id)) <= 2).size()


## A word of CASTS, or "".
func casts(id: String) -> String:
	var m := combatant(id)
	return str(traits_of(str(m.get("name", "")))["casts"]) if m.get("side") == "enemy" else ""


## What the card says of it: "Breathes fire: 6–36, DEX save 14 for half. Ready".
func cast_says(m: Dictionary) -> String:
	var kind := casts(str(m["id"]))
	var a := attack_of(m, kind)
	var out := str(CASTS[kind]["can"])
	if out.contains("%s"):
		out = "%s: %d–%d, DEX save %d for half" % [out % a["type"], int(a["n"]) + int(a["plus"]), int(a["n"]) * int(a["sides"]) + int(a["plus"]), int(a["dc"])]
	elif kind == "bind":
		out += ": STR save %d" % int(a["dc"])
	return out + (". Spent for now" if bool(m.get("drained", false)) else ". Ready")


## Spent, it comes back on a 5 or 6 as its turn begins.
func recharge(id: String) -> void:
	var m := combatant(id)
	if bool(m.get("drained", false)) and randi_range(1, 6) >= 5:
		m["drained"] = false
		save(data())


var _engine_re := RegEx.create_from_string("(?i)tank|drone|mech|turret|robot|grenad|bomb|rocket|medic|surgeon|netrunner")


## You could strangle it mid-word: you know how, can pay, and can see it. A breath is no
## spell, and neither is a rocket.
func can_counter(id: String) -> bool:
	var s := GameState.sheet()
	return casts(id) != "breath" and _engine_re.search(str(combatant(id)["name"])) == null and int(s["hp"]) > 0 and can_react("pc") and not GameState.in_form() and not _incapable(combatant("pc")) \
		and s.get("spells", []).any(func(sp): return str(sp.get("name", "")) == "Counterspell") and int(s["mana"]) >= Rules.mana_cost(3) \
		and gap(cells_of("pc"), cells_of(id)) <= 12 and cover_from(cells_of("pc"), cells_of(id)) != "blocked"


## You do. → what to say
func counter(id: String) -> String:
	spend_reaction("pc")
	GameState.cast_spell("Counterspell")
	combatant(id)["drained"] = true
	save(data())
	return "✦ *%s begins to cast, and your **Counterspell** strangles it mid-word.*" % _named(combatant(id))


## A foe lets go what `plan` chose. → {msg, down, cells, origin, type}
func foe_cast(id: String, kind: String, aim) -> Dictionary:
	var m := combatant(id)
	m["drained"] = true
	save(data())
	var a := attack_of(m, kind)
	var out := {"msg": "", "down": false, "cells": {}, "origin": [], "type": a["type"]}
	var me := _named(m)
	if kind == "mend":
		var x := combatant(aim)
		var n := mini(int(x["hpMax"]) - int(x["hp"]), _damage(attack_of(m)))
		x["hp"] = int(x["hp"]) + n
		save(data())
		out["msg"] = "*%s mends %s: **%d HP** back (%d/%d).*" % [me, "itself" if aim == id else _named(x).replace("The ", "the "), n, int(x["hp"]), int(x["hpMax"])]
		return out
	if kind == "bind":
		var f := forecast(id, aim, kind)
		var sv := _save(f, str(aim))
		out["msg"] = "*%s tries to bind %s — STR save %s %+d = **%d** vs DC %d → " % [me, "you" if aim == "pc" else _named(combatant(aim)).replace("The ", "the "), sv["text"], int(f["save_mod"]), int(sv["total"]), int(f["dc"])]
		if not bool(sv["saved"]):
			_lay_on(aim, {"name": "restrained", "by": "the bonds", "from": id, "save": "STR", "dc": int(f["dc"]), "left": 5})
		out["msg"] += "torn loose.*" if bool(sv["saved"]) else "**tangled**, until it is torn off or %s falls.*" % me.replace("The ", "the ")
		return out
	var b := blast(kind, aim, id)
	out.merge({"cells": b["cells"], "origin": b["origin"]}, true)
	var lines: Array[String] = ["*%s **%s** — DEX save against DC %d." % [me, str(CASTS[kind]["says"]) % a["type"], int(a["dc"])]]
	var rolled := _damage(a)
	var holes := _shatter(kind, b, rolled, id)
	var behind: Array = []
	if int(holes["n"]) > 0:
		lines.append(str(holes["line"]))
		behind = blast(kind, aim, id)["hit"].filter(func(x): return not b["hit"].has(x))
		b["hit"] = b["hit"] + behind
	for hit in b["hit"]:
		var f := forecast(id, str(hit), kind, b["origin"])
		var sv := _save(f, str(hit))
		var dmg := maxi(1, roundi(rolled * float(f["atk"]["mult"]) / float(a["mult"]) * (0.5 if behind.has(hit) else 1.0)))
		if bool(sv["saved"]):
			@warning_ignore("integer_division")
			dmg /= 2
		dmg = _slip(str(hit), a, bool(sv["saved"]), dmg)
		var left := ""
		if str(hit) == "pc":
			var after := _hurt_pc(dmg)
			out["down"] = int(after["hp"]) <= 0
			left = (" — **you go down!**" if out["down"] else " (%d/%d left)" % [int(after["hp"]), int(after["hpMax"])]) + str(after["lost"]).replace("*", "")
		else:
			left = str(_hurt(str(hit), dmg)["left"])
		lines.append("%s **%d** and %s → **%d %s damage**%s" % [("**Indomitable:** you roll again," if sv.has("again") else "You roll") if str(hit) == "pc" else _named(combatant(str(hit))) + " rolls", int(sv["total"]),
			("save" if bool(sv["saved"]) else "fail") + ("" if str(hit) == "pc" else "s"), dmg, a["type"], left])
	out["msg"] = "\n".join(lines) + "*"
	return out


func _plan_blow(id: String) -> Dictionary:
	var here := cell_of(id)
	var speed := int(body(combatant(id))["speed"])
	if has_cond(id, "routed"):
		var way := way_out(id)
		if not way.is_empty():      # cornered, it turns and fights
			var run := leg(way, speed * 2)
			return {"target": "", "path": run["path"] + ([OFF] if bool(run["out"]) else []), "flees": true}
	var told := str(combatant(id).get("order", ""))
	if told == "hold":
		speed = 0
	var fl := _flood(here, speed, id)
	var wake := _friend_for(id, fl)
	if not wake.is_empty():
		return wake
	var foes := hostiles(id)
	if foes.any(func(t): return not has_cond(str(t["id"]), "turned")):      # let the rat be a rat
		foes = foes.filter(func(t): return not has_cond(str(t["id"]), "turned"))
	if told == "mine" and foes.any(func(t): return str(t["id"]) == str(data().get("mark", ""))):
		foes = foes.filter(func(t): return str(t["id"]) == str(data()["mark"]))
	if told == "close":
		var you := cells_of("pc")
		var wide_me := int(body(combatant(id))["span"])
		var off_by := func(sq): return gap(footprint([sq.x, sq.y], wide_me), you)
		var by_you: Array = fl["cost"].keys().filter(func(sq): return off_by.call(sq) <= CLOSE)
		if by_you.is_empty():      # too far off to be any use to you: come back first
			var back: Array = fl["cost"].keys()
			back.sort_custom(func(p, q): return off_by.call(p) < off_by.call(q))
			return {"target": "", "path": _path(fl, back[0])}
		var cost := {}
		for sq in by_you:
			cost[sq] = fl["cost"][sq]
		fl = {"cost": cost, "prev": fl["prev"]}
	var best := {}
	for t in foes:
		var st := best_stance(id, str(t["id"]), speed, "", fl)
		if not st.is_empty() and (best.is_empty() or float(st["score"]) > float(best["score"])):
			best = st
	# It would cost too dear to go through your fire, if there is another way round.
	var dear: bool = not best.is_empty() and told == "" and bool(best["burns"]) and singe(id) * 2.0 >= float(combatant(id).get("hp", 1))
	if not best.is_empty() and not dear:
		return best
	if told == "close":      # nobody to hit from beside you: it waits there
		var near_you := fl["cost"].keys() as Array
		near_you.sort_custom(func(p, q): return int(fl["cost"][p]) < int(fl["cost"][q]))
		return {"target": "", "path": _path(fl, near_you[0])}
	var span := int(body(combatant(id))["span"])
	if not dreads(id).is_empty():      # afraid, and nobody to hit: as far away as it can get
		var scare := cells_of(dreads(id)[0])
		var off := Vector2i(int(here[0]), int(here[1]))
		for sq in fl["cost"]:
			if gap(footprint([sq.x, sq.y], span), scare) > gap(footprint([off.x, off.y], span), scare):
				off = sq
		return {"target": "", "path": _path(fl, off), "flees": true}
	# Nobody in range this turn: walk toward the nearest square that would serve.
	var a := attack_of(combatant(id))
	var far := int(a["long"]) if bool(a["ranged"]) else int(a["reach"])
	var wide := _flood(here, 999, id)
	var squares: Array = wide["cost"].keys()
	squares.sort_custom(func(p, q): return int(wide["cost"][p]) < int(wide["cost"][q]))
	var fire := hot(id)
	for sq in squares:
		if dear and footprint([sq.x, sq.y], span).any(func(q): return fire.has(Vector2i(q[0], q[1]))):
			continue
		for t in foes:
			if gap(footprint([sq.x, sq.y], span), cells_of(str(t["id"]))) > far \
					or not bool(forecast(id, str(t["id"]), "", [sq.x, sq.y])["ok"]):
				continue
			var path := _path(wide, sq)
			if dear and walks_into(id, path, fire) > 0:
				continue
			path = path.filter(func(p): return int(wide["cost"][Vector2i(p[0], p[1])]) <= speed)
			return {"target": "", "path": path}
	if dear:
		return best
	# Walled off, or too big for the door: crowd as near as it can get.
	var near := Vector2i(int(here[0]), int(here[1]))
	var near_d := 999
	for sq in fl["cost"]:
		for t in hostiles(id):
			var d := gap(footprint([sq.x, sq.y], span), cells_of(str(t["id"])))
			if d < near_d:
				near_d = d
				near = sq
	return {"target": "", "path": _path(fl, near)}


## What you can tell a companion, each their own. Kept on the companion, for this fight.
const ORDERS := {"": "fights as they like", "close": "stays by you", "mine": "hits who you hit", "hold": "holds still"}
const CLOSE := 2      # squares from you that count as "by you"


func next_order(id: String) -> void:
	var m := combatant(id)
	var all := ORDERS.keys()
	m["order"] = all[(all.find(str(m.get("order", ""))) + 1) % all.size()]
	save(data())


# ── Doors ───────────────────────────────────────────────────────────────────
## A shut door stops eyes, arrows and blows. Anyone can walk through one, which opens it
## and takes OPENING more steps; shutting one takes a step, and that is the point of it.
const OPENING := 2


## The door at this one's elbow → {a, b, shut} or {}.
func door_by(id: String) -> Dictionary:
	var a := cell_of(id)
	for d in [[0, -1], [1, 0], [0, 1], [-1, 0]]:
		var b := [int(a[0]) + int(d[0]), int(a[1]) + int(d[1])]
		var kind := edge_between(a, b)
		if kind in ["door_open", "door_shut"]:
			return {"a": a, "b": b, "shut": kind == "door_shut"}
	return {}


## You open or shut the door beside you. → what to say; "" when you have not the steps
func swing_door() -> String:
	var at := door_by("pc")
	var c := data()
	var cost := OPENING if bool(at.get("shut", false)) else 1
	if at.is_empty() or int(move_budget(c)["left"]) < cost:
		return ""
	move_budget(c)["left"] = int(move_budget(c)["left"]) - cost
	save(c)
	set_edge(at["a"], at["b"], "door_open" if at["shut"] else "door_shut")
	return "You %s the door." % ("open" if at["shut"] else "shut")


func _open_doors(path: Array) -> void:
	for i in range(1, path.size()):
		if edge_between(path[i - 1], path[i]) == "door_shut":
			set_edge(path[i - 1], path[i], "door_open")


## A friend dying, asleep or entranced that `id` can get to without being struck for it:
## worth its turn, the dying first. → a plan with `tend` or `wake` in it, or {}
func _friend_for(id: String, fl: Dictionary) -> Dictionary:
	var out := {}
	var me := combatant(id)
	var span := int(body(me)["span"])
	for m in data()["combatants"]:
		if m["id"] == id or m.get("side") != me.get("side") or not (dying(m) or (int(m.get("hp", 0)) > 0 and out.is_empty() and _fx(m).any(func(e): return e.has("wakes")))):
			continue
		var best := []
		var least := 999
		for sq in fl["cost"]:
			if int(fl["cost"][sq]) < least and touches(footprint([sq.x, sq.y], span), cells_of(str(m["id"])), 1):
				least = int(fl["cost"][sq])
				best = _path(fl, sq)
		if not best.is_empty() and provokers(id, best).is_empty():
			out = {"target": "", "path": best, ("tend" if dying(m) else "wake"): str(m["id"])}
			if out.has("tend"):
				return out
	return out


## → what to say
func rouse(by: String, id: String) -> String:
	var m := combatant(id)
	m["conditions"] = m["conditions"].filter(func(cd): return not _fx({"conditions": [cd]})[0].has("wakes"))
	save(data())
	return "*%s shakes %s awake.*" % [_named(combatant(by)), _named(m).replace("The ", "the ")]


## Who gets a free strike if `id` walks this path: any able, melee-armed enemy
## whose reach the path leaves, once a round each. Breaking away denies them all.
func provokers(id: String, path: Array) -> Array:
	var out: Array = []
	if path.size() < 2 or has_cond(id, "invisible") or (id == "pc" and bool(data().get("_stance", {}).get("disengage", false))):
		return out
	var span := int(body(combatant(id))["span"])
	for h in hostiles(id):
		var hid := str(h["id"])
		var b := body(h)
		if int(b["range"]) > 0 or _incapable(h) or not can_react(hid):
			continue
		var theirs := cells_of(hid)
		for i in range(1, path.size()):
			if touches(theirs, footprint(path[i - 1], span), int(b["reach"])) \
					and not touches(theirs, footprint(path[i], span), int(b["reach"])):
				out.append(hid)
				break
	return out


## One reaction a round each: a free strike, or your Shield, dodge or parry.
func can_react(id: String) -> bool:
	var r: Dictionary = data().get("_react", {})
	return int(r.get("round", -1)) != int(data()["round"]) or not r.get("used", []).has(id)


func spend_reaction(id: String) -> void:
	var c := data()
	var r: Dictionary = c.get("_react", {})
	if int(r.get("round", -1)) != int(c["round"]):
		r = {"round": int(c["round"]), "used": []}
	r["used"].append(id)
	c["_react"] = r
	save(c)


## Walk a foe or companion along its path, past anyone who can punish it.
## ponytail: strikes land before the first step, not at the square where the path
## breaks contact. Resolve them per square if a mid-path fall ever matters.
## → {lines, moved (cells), fell, won}
func walk(id: String, path: Array) -> Dictionary:
	var out := {"lines": [], "moved": 0, "fell": false, "won": false}
	if _get_up(id):       # its plan already counted the half of its speed this costs
		out["lines"].append("*%s gets up.*" % _named(combatant(id)))
	if path.size() < 2:
		return out
	for h in provokers(id, path):
		spend_reaction(h)
		var r := _free_strike(h, id)
		out["lines"].append(r["msg"])
		out["fell"] = r["fell"]
		out["won"] = r["won"]
		if bool(r["fell"]):
			return out
	var off: bool = path.back() == OFF      # it has the legs to be gone; whoever moves it says `depart`
	if off:
		path = path.slice(0, -1)
	var i := walks_into(id, path)
	if i > 0:
		var b := burn(id, path[i])
		out["lines"].append(b["msg"])
		if bool(b["fell"]):
			out["fell"] = true
			out["won"] = b["won"]
			off = false
			path = path.slice(0, i + 1)
	if off:
		out["out"] = true
	_open_doors(path)
	trails[id] = path.duplicate()
	var pos := positions()
	pos[id] = path.back()
	save_positions(pos)
	out["moved"] = path.size() - 1
	return out


func _free_strike(att_id: String, tgt_id: String) -> Dictionary:
	if att_id != "pc":
		return npc_blow(combatant(att_id), tgt_id, true)
	var f := forecast("pc", tgt_id, "", [], true)
	var r := _roll(f)
	var nm := str(combatant(tgt_id).get("name", "foe"))
	if not bool(r["hit"]):
		return {"msg": "*The %s breaks away — your %s catches only air (%d vs AC %d).*" % [nm, f["atk"]["name"], r["total"], f["ac"]], "fell": false, "won": false}
	_use_extras(f["atk"])
	var h := _hurt(tgt_id, int(r["dmg"]))
	return {"msg": "*The %s breaks away and your %s finds it → **%d damage**%s.*" % [nm, f["atk"]["name"], r["dmg"], h["left"]],
		"fell": h["fell"], "won": h["won"]}


## A blow between two combatants when neither is the hero.
func npc_blow(att: Dictionary, tgt_id: String, free := false) -> Dictionary:
	var f := forecast(str(att["id"]), tgt_id, "", [], free)
	if not bool(f["ok"]) or _incapable(att):
		return {"msg": "", "fell": false, "won": false}
	var r := _roll(f)
	_spend_inspiration(str(att["id"]), tgt_id)
	var me := _named(att)
	var them := _named(combatant(tgt_id))
	var verb: String = "shoots at" if bool(f["atk"]["ranged"]) else "strikes at"
	if not bool(r["hit"]):
		return {"msg": "*%s %s %s — %d vs AC %d → a miss.*" % [me, verb, them, r["total"], f["ac"]], "fell": false, "won": false}
	var h := _hurt(tgt_id, int(r["dmg"]))
	return {"msg": "*%s hits %s for **%d damage**%s.*" % [me, them, r["dmg"], h["left"]] + _leave_mark(att, tgt_id), "fell": h["fell"], "won": h["won"]}


func _named(m: Dictionary) -> String:
	return str(m.get("name", "?")) if m.get("side") == "ally" else "The %s" % str(m.get("name", "?"))


# ── What anyone can do instead of swinging ──────────────────────────────────
const MANEUVERS := {
	"dash": ["Dash", "move again this turn"],
	"disengage": ["Break away", "leave a foe's reach without being struck"],
	"dodge": ["Guard", "attacks against you are at disadvantage until your next turn"],
	"sprint": ["Sprint", "move again and keep your action"],
	"flurry": ["Flurry", "two blows with your bare hands, after your action"],
	"patient": ["Patient guard", "attacks against you are at disadvantage until your next turn"],
	"wind": ["Step of the wind", "move again, and leave any foe's reach without being struck"],
	"frenzy": ["Frenzy", "one more blow this turn"],
	"zeal": ["War strike", "one more blow this turn"],
}
const KI := ["flurry", "patient", "wind"]      # a monk's: stamina and your bonus action
const BONUS := KI + ["frenzy", "zeal"]


## Which of those are yours right now.
func bonus_moves() -> Array:
	var out: Array = KI.duplicate() if martial() and GameState.has_trait("Ki (") else []
	if GameState.raging() and GameState.has_trait("Frenzy"):
		out.append("frenzy")
	if str(GameState.sheet().get("subclass", "")) == "War Domain" and not GameState.in_form():
		out.append("zeal")
	return out


## Costs the whole action — or, with Cunning Action, the bonus action for the two
## that are about footwork. A sprint costs stamina instead, once a turn. → {msg, spent}
func maneuver(kind: String) -> Dictionary:
	var c := data()
	if not MANEUVERS.has(kind) or str(current(c).get("id", "")) != "pc":
		return {"msg": "", "spent": false}
	var b := _budget(c)
	if _incapable(combatant("pc")):
		return {"msg": "You are too worn out to do anything this turn.", "spent": false}
	var nimble: bool = kind in ["dash", "disengage"] and not bool(b.get("bonusUsed", false)) \
		and GameState.sheet().get("features", []).any(func(f): return str(f).begins_with("Cunning Action"))
	if kind in BONUS:
		if not kind in bonus_moves():
			return {"msg": "", "spent": false}
		if bool(b.get("bonusUsed", false)):
			return {"msg": "Your bonus action is spent this turn.", "spent": false}
		if not GameState.spend_stamina(kind):
			return {"msg": "You are too spent for that.", "spent": false}
		b["bonusUsed"] = true
		if kind == "flurry":
			b["fists"] = 2
		elif not kind in KI:
			b["more"] = 1
	elif kind == "sprint":
		if bool(b.get("sprinted", false)):
			return {"msg": "You have already sprinted this turn.", "spent": false}
		if pc_move_cells() == 0 or not GameState.spend_stamina("sprint"):
			return {"msg": "You cannot sprint now.", "spent": false}
		b["sprinted"] = true
	elif nimble:
		b["bonusUsed"] = true
	elif int(b.get("attacksLeft", 0)) < int(b.get("attacksMax", 1)):
		return {"msg": "Your action is already spent this turn.", "spent": false}
	else:
		b["attacksLeft"] = maxi(0, int(b["attacksLeft"]) - int(b["attacksMax"]))
	if kind in ["patient", "wind"]:
		c["_stance"] = c.get("_stance", {}).merged({"dodge" if kind == "patient" else "disengage": true}, true)
	if kind in ["dash", "sprint", "wind"]:
		var mv := move_budget(c)
		mv["left"] = int(mv["left"]) + pc_move_cells()   # half of it, if you are getting up first
	elif not kind in BONUS:
		var st: Dictionary = c.get("_stance", {})
		st[kind] = true
		c["_stance"] = st
	save(c)
	if kind in ["dash", "sprint", "wind"]:
		_get_up("pc")
	return {"msg": "%s — %s." % [MANEUVERS[kind][0], MANEUVERS[kind][1]], "spent": true}


# ── Dying ───────────────────────────────────────────────────────────────────
## Anyone on your side who falls is dying, not dead: a save each time their turn comes.
## 10+ succeeds, 3 steady them, 3 failures kill, a 1 counts twice, a 20 gets them up on
## 1 HP. A friend beside them can steady them (`steady`), and healing gets them up.
const STEADY_DC := 10


func dying(m: Dictionary) -> bool:
	var ds: Dictionary = m.get("ds", {})
	return m.get("side") == "ally" and int(m.get("hp", 1)) <= 0 and not bool(ds.get("stable", false)) and not bool(ds.get("dead", false))


func is_dead(m: Dictionary) -> bool:
	return bool(m.get("ds", {}).get("dead", false))


## How somebody on the ground is doing, in a few words.
func down_word(m: Dictionary) -> String:
	if not dying(m):
		return "dead" if is_dead(m) else "out, but steady"
	return "dying: %d saved, %d failed" % [int(m.get("ds", {}).get("s", 0)), int(m.get("ds", {}).get("f", 0))]


## → {msg, dead, stable, revived} or {} when no save is due.
func death_save(id := "pc") -> Dictionary:
	var m := combatant(id)
	if m.is_empty() or not dying(m):
		return {}
	var you := id == "pc"
	var ds: Dictionary = m.get("ds", {"s": 0, "f": 0})
	m["ds"] = ds
	var roll := randi_range(1, 20)
	var msg := "*%s → " % ("death save" if you else "%s, death save" % str(m["name"]))
	if roll == 20:
		_mend(id, 1)
		msg += "natural 20! %s back to life at 1 HP.*" % ("You gasp" if you else "They gasp")
	elif roll == 1:
		ds["f"] = int(ds["f"]) + 2
		msg += "natural 1 — two failures (%d/3).*" % mini(3, int(ds["f"]))
	elif roll >= 10:
		ds["s"] = int(ds["s"]) + 1
		msg += "%d, a success (%d/3).*" % [roll, mini(3, int(ds["s"]))]
	else:
		ds["f"] = int(ds["f"]) + 1
		msg += "%d, a failure (%d/3).*" % [roll, mini(3, int(ds["f"]))]
	if int(ds["s"]) >= 3:
		ds["stable"] = true
		msg += " **%s**, clinging to life." % ("You stabilize" if you else "%s is steady" % m["name"])
	if int(ds["f"]) >= 3:
		ds["dead"] = true
		msg += " **%s.**" % ("You have fallen" if you else "%s is dead" % m["name"])
	save(data())
	return {"msg": msg, "dead": is_dead(m), "stable": bool(ds.get("stable", false)), "revived": roll == 20}


## The hero needs a death save this beat?
func pc_down() -> Dictionary:
	var m := combatant("pc") if active() else {}
	return m if not m.is_empty() and dying(m) else {}


## Is anybody on your side still on their feet?
func standing() -> bool:
	return data().get("combatants", []).any(func(m): return m.get("side") == "ally" and int(m.get("hp", 0)) > 0)


func _steady_mod(by: String) -> int:
	return Rules.check_mod(GameState.sheet(), {"skill": "Medicine", "ability": "WIS"}) if by == "pc" else 2


## In percent.
func steady_odds(by: String) -> int:
	return clampi(21 - STEADY_DC + _steady_mod(by), 0, 20) * 5


## `by` works on a dying friend: the hero's own knack for it, or +2 for a companion. It
## takes an action. → what to say; "" when it cannot be tried
func steady(by: String, id: String) -> String:
	var m := combatant(id)
	if m.is_empty() or not dying(m) or not touches(cells_of(by), cells_of(id), 1):
		return ""
	if by == "pc":
		var c := data()
		var b := _budget(c)
		if int(b["attacksLeft"]) < int(b["attacksMax"]):
			return ""
		b["attacksLeft"] = 0
		save(c)
	var roll := randi_range(1, 20) + _steady_mod(by)
	var held := roll >= STEADY_DC
	if held:
		m["ds"] = {"s": 3, "f": 0, "stable": true}
	save(data())
	var whom := "you" if id == "pc" else str(m["name"])
	return "*%s %s over %s — **%d** vs %d → %s.*" % ["You" if by == "pc" else str(combatant(by)["name"]), "kneel" if by == "pc" else "kneels", whom, roll, STEADY_DC,
		("%s %s steady" % [whom, "are" if id == "pc" else "is"]) if held else "the bleeding does not stop"]


# ── The battle grid (bmap kind): positions matter — 5 ft per cell ───────────
## Every fight has its own size, kept beside its squares. This is the size of one
## that never recorded any: a fight saved before fields could differ.
const MAP_COLS := 24
const MAP_ROWS := 12
const FEET_PER_CELL := 5


# ── Terrain ─────────────────────────────────────────────────────────────────
## Gone: `bake_terrain()` read the battle-map painting and guessed a cell kind
## from its average colour. It could not work. A 3×3 colour average cannot tell
## a snowfield from a stone wall, and the sampler stretched the whole image over
## 16×10 while the renderer drew it cover-fit — so the mechanics described a
## part of the picture that was never on screen. `lay_battlefield()` builds the
## field from roles instead, and the painting follows the field.
##
## Gone with it: the `[[terrain]]` GM tag. The engine lays the ground now.


# ── R10: the tile roles a battlefield is built from ─────────────────────────
## `move`: 1 normal · 2 difficult · 0 impassable. `los` false = fills the sight
## line too (a pillar, a dense thicket). `tint` is the placeholder colour the
## grid draws until the baked tile for this role+world exists — it is never the
## shipping look, it is how we read the map before spending GPU hours.
const ROLES := {
	# open ground
	"grass":      {"move": 1, "cover": "none", "los": true,  "tint": Color(0.58, 0.72, 0.47)},
	"grass_wild": {"move": 1, "cover": "none", "los": true,  "tint": Color(0.63, 0.77, 0.49)},
	"dirt":       {"move": 1, "cover": "none", "los": true,  "tint": Color(0.69, 0.58, 0.46)},
	"sand":       {"move": 1, "cover": "none", "los": true,  "tint": Color(0.93, 0.84, 0.61)},
	"snow":       {"move": 1, "cover": "none", "los": true,  "tint": Color(0.97, 0.97, 0.97)},
	"ice":        {"move": 1, "cover": "none", "los": true,  "tint": Color(0.97, 0.97, 0.97)},
	"stone_floor":{"move": 1, "cover": "none", "los": true,  "tint": Color(0.76, 0.74, 0.72)},
	"wood_floor": {"move": 1, "cover": "none", "los": true,  "tint": Color(0.74, 0.58, 0.42)},
	"cobble":     {"move": 1, "cover": "none", "los": true,  "tint": Color(0.69, 0.69, 0.67)},
	"leaf_litter":{"move": 1, "cover": "none", "los": true,  "tint": Color(0.65, 0.58, 0.41)},
	# difficult
	"mud":        {"move": 2, "cover": "none", "los": true,  "tint": Color(0.61, 0.51, 0.39)},
	"scree":      {"move": 2, "cover": "none", "los": true,  "tint": Color(0.79, 0.76, 0.70)},
	"snowdrift":  {"move": 2, "cover": "none", "los": true,  "tint": Color(0.97, 0.97, 0.97)},
	"undergrowth":{"move": 2, "cover": "half", "los": true,  "tint": Color(0.51, 0.69, 0.44)},
	"shallows":   {"move": 2, "cover": "none", "los": true,  "tint": Color(0.58, 0.90, 0.97)},
	"rubble":     {"move": 2, "cover": "half", "los": true,  "tint": Color(0.77, 0.72, 0.67)},
	"reeds":      {"move": 2, "cover": "half", "los": true,  "tint": Color(0.69, 0.79, 0.51)},
	"bog":        {"move": 2, "cover": "none", "los": true,  "tint": Color(0.55, 0.60, 0.46)},
	# impassable fills
	"boulder":    {"move": 0, "cover": "none", "los": false, "tint": Color(0.69, 0.67, 0.65)},
	"outcrop":    {"move": 0, "cover": "none", "los": false, "tint": Color(0.63, 0.61, 0.60)},
	"chasm":      {"move": 0, "cover": "none", "los": true,  "tint": Color(0.27, 0.27, 0.32)},
	"deep_water": {"move": 0, "cover": "none", "los": true,  "tint": Color(0.39, 0.60, 0.83)},
	"thicket":    {"move": 0, "cover": "none", "los": false, "tint": Color(0.39, 0.55, 0.37)},
	"wreck":      {"move": 0, "cover": "none", "los": false, "tint": Color(0.67, 0.58, 0.51)},
	# cover objects
	"crates":     {"move": 0, "cover": "none", "los": false, "tint": Color(0.83, 0.65, 0.44)},
	"pillar":     {"move": 0, "cover": "none", "los": false, "tint": Color(0.86, 0.84, 0.81)},
	"statue":     {"move": 0, "cover": "none", "los": false, "tint": Color(0.79, 0.79, 0.76)},
	"table":      {"move": 2, "cover": "half", "los": true,  "tint": Color(0.70, 0.55, 0.39)},
	"brazier":    {"move": 0, "cover": "none", "los": true,  "tint": Color(0.97, 0.61, 0.37)},
	"debris":     {"move": 2, "cover": "half", "los": true,  "tint": Color(0.69, 0.63, 0.58)},
	# features
	"stairs":     {"move": 1, "cover": "none", "los": true,  "tint": Color(0.83, 0.79, 0.74)},
	"bridge":     {"move": 1, "cover": "none", "los": true,  "tint": Color(0.77, 0.61, 0.44)},
	"shore_edge": {"move": 1, "cover": "none", "los": true,  "tint": Color(0.83, 0.77, 0.63)},
	"firepit":    {"move": 0, "cover": "none", "los": true,  "tint": Color(0.77, 0.47, 0.34)},
	# what a place is cut out of: the rock round a dungeon, the houses round a street
	"solid":      {"move": 0, "cover": "none", "los": false, "tint": Color(0.20, 0.19, 0.22)},
	"building":   {"move": 0, "cover": "none", "los": false, "tint": Color(0.30, 0.28, 0.30)},
}


## Straight to the saved field. `data()` merges a fresh dictionary per call, and a
## flood asks what a square is thousands of times.
func _field(key: String) -> Dictionary:
	var c = GameState.state.get("combat")
	var v = c.get(key) if c is Dictionary else null
	return v if v is Dictionary else {}


func field_size() -> Vector2i:
	var c = GameState.state.get("combat")
	var v = c.get("size") if c is Dictionary else null
	return Vector2i(int(v[0]), int(v[1])) if v is Array and v.size() == 2 else Vector2i(MAP_COLS, MAP_ROWS)


# ── The field in numbers ────────────────────────────────────────────────────
## The same squares and borders as `cells` and `edges`, packed so a flood or a line
## of sight over a 50x35 field does not spell out "12,7" fifty thousand times.
## Rebuilt when a save changed them; nothing else may keep a copy.
const DIRS: Array[Vector2i] = [Vector2i(-1, -1), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, -1), Vector2i(0, 1), Vector2i(1, -1), Vector2i(1, 0), Vector2i(1, 1)]
const NO_WALK := 1
const NO_SIGHT := 2
const VAULT := 4
const DOOR := 8       # a shut one
var _gr := {}
var _grid_stale := true


func _grid() -> Dictionary:
	var cells := _field("cells")
	var edg := _field("edges")
	if not _grid_stale and not _gr.is_empty() and is_same(cells, _gr["cells"]) and is_same(edg, _gr["edges"]):
		return _gr
	var size := field_size()
	var high := _field("high")
	var sig := [cells.hash(), edg.hash(), size, high.hash()]
	_grid_stale = false
	if not _gr.is_empty() and _gr["sig"] == sig:
		_gr["cells"] = cells
		_gr["edges"] = edg
		return _gr
	var n := size.x * size.y
	var g := {"cells": cells, "edges": edg, "sig": sig, "w": size.x, "h": size.y, "steps": {}}
	for part in ["move", "see", "north", "west", "high"]:
		var a := PackedByteArray()
		a.resize(n)
		if part == "move" or part == "see":
			a.fill(1)       # an unlaid square is open ground
		g[part] = a
	for k in cells:
		var spec: Dictionary = ROLES.get(str(cells[k]), {})
		var x := int(str(k).get_slice(",", 0))
		var y := int(str(k).get_slice(",", 1))
		if not spec.is_empty() and x < size.x and y < size.y:
			g["move"][y * size.x + x] = int(spec["move"])
			g["see"][y * size.x + x] = int(spec["los"])
	for k in high:
		var x := int(str(k).get_slice(",", 0))
		var y := int(str(k).get_slice(",", 1))
		if x < size.x and y < size.y:
			g["high"][y * size.x + x] = int(high[k])
	for k in edg:
		var kind := str(edg[k])
		var spec: Dictionary = EDGE_KINDS.get(kind, {})
		var x := int(str(k).get_slice(",", 0))
		var y := int(str(k).get_slice(",", 1))
		if x < size.x and y < size.y:
			g["north" if str(k).ends_with("N") else "west"][y * size.x + x] = (0 if bool(spec.get("move", true)) else NO_WALK) \
				| (0 if bool(spec.get("sight", true)) else NO_SIGHT) | (VAULT if kind in EDGE_VAULT else 0) | (DOOR if kind == "door_shut" else 0)
	_gr = g
	return g


## What it costs a body this wide to step from each square in each of the 8 `DIRS`;
## 0 = it cannot. Worked out once per field and size.
func _steps(span: int) -> PackedByteArray:
	var g := _grid()
	if g["steps"].has(span):
		return g["steps"][span]
	var w: int = g["w"]
	var h: int = g["h"]
	var move: PackedByteArray = g["move"]
	var north: PackedByteArray = g["north"]
	var west: PackedByteArray = g["west"]
	var high: PackedByteArray = g["high"]
	var out := PackedByteArray()
	out.resize(w * h * 8)
	if span == 1:
		for y in h:
			for x in w:
				var i := y * w + x
				for d in 8:
					var tx := x + DIRS[d].x
					var ty := y + DIRS[d].y
					if tx < 0 or ty < 0 or tx >= w or ty >= h or move[ty * w + tx] == 0:
						continue
					var add := 0
					if tx == x or ty == y:
						var border: int = north[maxi(y, ty) * w + x] if tx == x else west[y * w + maxi(x, tx)]
						if border & NO_WALK:
							continue
						add = OPENING if border & DOOR else (1 if border & VAULT and high[ty * w + tx] >= high[i] else 0)      # down is free
					elif not _corner(g, x, y, tx, ty, NO_WALK | DOOR):
						continue
					elif high[ty * w + tx] > high[i] and not _corner(g, x, y, tx, ty, VAULT):
						add = 1
					out[i * 8 + d] = (2 if move[ty * w + tx] == 2 else 1) + add
	else:
		var one := _steps(1)
		var fits := PackedByteArray()
		fits.resize(w * h)
		for y in h - span + 1:
			for x in w - span + 1:
				fits[y * w + x] = int(can_stand([x, y], span))
		for y in h - span + 1:
			for x in w - span + 1:
				for d in 8:
					var tx := x + DIRS[d].x
					var ty := y + DIRS[d].y
					if tx < 0 or ty < 0 or tx >= w or ty >= h or fits[ty * w + tx] == 0:
						continue
					var worst := 1
					for oy in span:
						for ox in span:
							var c := one[((y + oy) * w + x + ox) * 8 + d]
							worst = 0 if c == 0 or worst == 0 else maxi(worst, c)
					out[(y * w + x) * 8 + d] = worst
	g["steps"][span] = out
	return out


## A diagonal cuts a corner. Nobody walks or strikes across one that is solid on either
## side: a wall, or a square filled to the ceiling (rock, a house, a pillar). Looking past
## needs only one side open. (Asked of the borders alone, it let 174 pairs of squares on 48
## fields through between two blocks of rock, and 6,575 across the corner of one.)
func _corner(g: Dictionary, ax: int, ay: int, bx: int, by: int, what: int) -> bool:
	var w: int = g["w"]
	var north: PackedByteArray = g["north"]
	var west: PackedByteArray = g["west"]
	var ex := maxi(ax, bx)
	var ey := maxi(ay, by)
	var one: bool = ((west[ay * w + ex] | north[ey * w + bx]) & what) == 0 and (g["move"][ay * w + bx] | g["see"][ay * w + bx]) != 0
	var two: bool = ((north[ey * w + ax] | west[by * w + ex]) & what) == 0 and (g["move"][by * w + ax] | g["see"][by * w + ax]) != 0
	return (one and two) if what & NO_WALK else (one or two)


## How high the ground is under these squares, in steps of 5 ft: the highest of them.
func level(at: Array) -> int:
	var g := _grid()
	var best := 0
	for c in at:
		if int(c[0]) >= 0 and int(c[1]) >= 0 and int(c[0]) < int(g["w"]) and int(c[1]) < int(g["h"]):
			best = maxi(best, g["high"][int(c[1]) * int(g["w"]) + int(c[0])])
	return best


func role_at(cell: Array) -> String:
	return str(_field("cells").get("%d,%d" % [int(cell[0]), int(cell[1])], ""))


func role_spec(cell: Array) -> Dictionary:
	return ROLES.get(role_at(cell), {"move": 1, "cover": "none", "los": true, "tint": Color(0.2, 0.2, 0.22)})


# ── R10: walls live on borders, not in squares ──────────────────────────────
## A wall is not a square you cannot stand in — it is a border you cannot cross.
## Modelling it as a cell fill eats a whole 5 ft square, makes rooms unbuildable
## and makes corners meaningless. See docs/Terrain.md.
##
## Edges are stored on the NORTH and WEST side of a cell only, so every border
## has exactly one owner and there is no duplicate to keep in sync.
## Keys: "x,y,N" and "x,y,W".
const EDGE_KINDS := {
	"wall":       {"move": false, "sight": false, "cover": "none"},
	"low_wall":   {"move": true,  "sight": true,  "cover": "half"},
	"railing":    {"move": true,  "sight": true,  "cover": "half"},
	"fence":      {"move": true,  "sight": true,  "cover": "half"},
	"window":     {"move": false, "sight": true,  "cover": "three_quarters"},
	"arrow_slit": {"move": false, "sight": true,  "cover": "three_quarters"},
	"curtain":    {"move": true,  "sight": false, "cover": "none"},
	"door_shut":  {"move": true,  "sight": false, "cover": "none"},     # walking through opens it
	"door_open":  {"move": true,  "sight": true,  "cover": "none"},
	"cliff":      {"move": true,  "sight": true,  "cover": "half"},
	"breach":     {"move": true,  "sight": true,  "cover": "half"},     # a hole blown in one, with its rubble
}
## Edges you can cross but not for free (vaulting a rail, scrambling a low wall).
const EDGE_VAULT := ["low_wall", "railing", "fence", "cliff", "breach"]


# ── BT-23: what a blast does to a wall ──────────────────────────────────────
## A wall gives when the damage a blast rolled, times how that kind of damage bites this
## stuff, reaches its toughness. Full force in the inner half of a ball, half in the rest:
## a stronger cast breaks harder walls, and a wider one breaks more of them.
const TOUGH := {"cloth": 4, "glass": 6, "wood": 16, "brick": 26, "stone": 32, "concrete": 40, "steel": 52}
const BITE := {"fire": {"cloth": 3.0, "wood": 1.6}, "cold": {"cloth": 0.5, "wood": 0.8, "steel": 0.8},
	"lightning": {}, "thunder": {"glass": 3.0, "wood": 1.5, "brick": 2.0, "stone": 2.0, "concrete": 1.7, "steel": 1.2}, "force": {}, "acid": {"steel": 1.3, "stone": 1.2}}
## What each family of worlds builds in, and which of them build in metal.
const WALL_STUFF := {"fantasy": "stone", "norse": "wood", "cyber": "concrete", "space": "steel", "steam": "brick", "pirate": "wood", "horror": "stone", "everyday": "brick"}
const STUFF_WORD := {"cloth": "cloth", "glass": "glass", "wood": "timber", "brick": "brick", "stone": "stone", "concrete": "concrete", "steel": "steel"}
## Things that fill a square and can be blown to rubble; "" is whatever the walls are.
const FILL_STUFF := {"crates": "wood", "table": "wood", "wreck": "wood", "thicket": "wood", "pillar": "stone", "statue": "stone", "boulder": "stone", "building": "", "solid": "stone"}
const FILL_THICK := {"building": 1.2, "solid": 1.5, "boulder": 1.3}


## What the walls round this square are made of: timber where the floor is boards.
func wall_stuff(cell: Array) -> String:
	var fam: String = WorldSkin.family_for_id(GameState.world_id())
	return "wood" if role_at(cell) == "wood_floor" and not fam in ["cyber", "space"] else str(WALL_STUFF.get(fam, "stone"))


func _edge_stuff(kind: String, cell: Array) -> String:
	match kind:
		"wall", "arrow_slit", "low_wall": return wall_stuff(cell)
		"window": return "glass"
		"curtain": return "cloth"
		"door_shut", "door_open", "fence", "railing": return "steel" if WorldSkin.family_for_id(GameState.world_id()) in ["cyber", "space"] else "wood"
	return ""


## What the hero stands on and what is near, for the one who tells it.
func look_round() -> String:
	if not active():
		return ""
	var here := cell_of("pc")
	var near := {}
	for dx in range(-3, 4):
		for dy in range(-3, 4):
			var r := role_at([here[0] + dx, here[1] + dy])
			if FILL_STUFF.has(r) and r != "solid" or r in ["fire", "campfire", "brazier", "debris", "rubble", "bed", "bar"]:
				near[r.replace("_", " ")] = true
	return "%s underfoot%s" % [role_at(here).replace("_", " "), "; near you: " + ", ".join(near.keys().slice(0, 4)) if not near.is_empty() else ""]


## Everything breakable this blast reaches → [{key, stuff, kind, need: the damage it takes}]
func in_the_way(nm: String, b: Dictionary, by := "pc") -> Array:
	var a := attack_of(combatant(by), nm)
	var out: Array = []
	if not BITE.has(str(a["type"])) or int(a["n"]) == 0 or stays(nm) in ["cloud", "around"]:
		return out
	var bite: Dictionary = BITE[str(a["type"])]
	var inner := float(a["size"]) * 0.5 if str(a["shape"]) == "ball" else INF
	var from: Array = b["origin"]
	var seen := {}
	var add := func(key: String, stuff: String, kind: String, at: Array, thick: float):
		if stuff == "" or seen.has(key):
			return
		seen[key] = true
		var near := 1.0 if Vector2(int(at[0]) - int(from[0]), int(at[1]) - int(from[1])).length() <= inner else 0.5
		out.append({"key": key, "stuff": stuff, "kind": kind, "need": ceili(TOUGH[stuff] * thick / (near * float(bite.get(stuff, 1.0))))})
	var all := edges()
	for k in b["cells"]:
		var c := [int(str(k).get_slice(",", 0)), int(str(k).get_slice(",", 1))]
		for d in [[0, -1], [0, 1], [-1, 0], [1, 0]]:
			var n := [c[0] + d[0], c[1] + d[1]]
			var key := edge_key(c, n)
			if all.has(key):
				add.call(key, _edge_stuff(str(all[key]), c), str(all[key]), c, 1.0)
			elif FILL_STUFF.has(role_at(n)):
				var role := role_at(n)
				add.call("%d,%d" % n, str(FILL_STUFF[role]) if str(FILL_STUFF[role]) != "" else str(WALL_STUFF.get(WorldSkin.family_for_id(GameState.world_id()), "stone")), role, n, float(FILL_THICK.get(role, 1.0)))
	return out


## How likely n dice of this many sides reach `need`.
func dice_odds(n: int, sides: int, plus: int, need: int) -> float:
	var p := {plus: 1.0}
	for i in n:
		var q := {}
		for t in p:
			for k in range(1, sides + 1):
				q[t + k] = float(q.get(t + k, 0.0)) + float(p[t]) / sides
		p = q
	var out := 0.0
	for t in p:
		out += float(p[t]) if int(t) >= need else 0.0
	return out


## The walls that a blast of this much damage goes through are gone, and what is left of
## them lies in the way. → {n, line}
func _shatter(nm: String, b: Dictionary, rolled: int, by := "pc") -> Dictionary:
	var c := data()
	var e: Dictionary = c.get("edges", {}).duplicate()
	var cells: Dictionary = c.get("cells", {}).duplicate()
	var gone := {}
	for w in in_the_way(nm, b, by):
		if rolled < int(w["need"]):
			continue
		if cells.has(w["key"]) and FILL_STUFF.has(str(w["kind"])):
			cells[w["key"]] = "debris" if str(w["stuff"]) == "wood" else "rubble"
		elif str(w["kind"]) in ["wall", "arrow_slit", "window"]:
			e[w["key"]] = "breach"
		else:
			e.erase(w["key"])
		var what: String = {"wall": "%s wall", "arrow_slit": "%s wall", "building": "%s wall", "solid": "solid rock", "low_wall": "low %s wall", "door_shut": "%s door", "door_open": "%s door", "window": "%s window", "crates": "stack of crates", "thicket": "tree"}.get(str(w["kind"]), str(w["kind"]))
		what = what % STUFF_WORD[w["stuff"]] if what.contains("%s") else what
		gone[what] = int(gone.get(what, 0)) + 1
	if gone.is_empty():
		return {"n": 0, "line": ""}
	c["edges"] = e
	c["cells"] = cells
	save(c)
	var n := 0
	for k in gone:
		n += int(gone[k])
	return {"n": n, "line": "**The blast tears through %s.**" % ", ".join(gone.keys().map(func(k): return "%d ft of %s" % [int(gone[k]) * FEET_PER_CELL, k] if str(k).contains("wall") or str(k).contains("rock") else ("the %s" % k if int(gone[k]) == 1 else "%d %s" % [gone[k], "stacks of crates" if k == "stack of crates" else k + "s"])))}


func edges() -> Dictionary:
	return _field("edges")


## The edge key shared by two orthogonally adjacent cells, or "" if they are not
## orthogonal neighbours (diagonals cross no single border — see _corner).
func edge_key(a: Array, b: Array) -> String:
	var ax := int(a[0])
	var ay := int(a[1])
	var bx := int(b[0])
	var by := int(b[1])
	if ax == bx and by == ay - 1:
		return "%d,%d,N" % [ax, ay]        # b is north of a → a's north edge
	if ax == bx and by == ay + 1:
		return "%d,%d,N" % [bx, by]        # a is north of b → b's north edge
	if ay == by and bx == ax - 1:
		return "%d,%d,W" % [ax, ay]        # b is west of a → a's west edge
	if ay == by and bx == ax + 1:
		return "%d,%d,W" % [bx, by]
	return ""


func edge_between(a: Array, b: Array) -> String:
	var k := edge_key(a, b)
	return str(edges().get(k, "")) if k != "" else ""


func set_edge(a: Array, b: Array, kind: String) -> void:
	var k := edge_key(a, b)
	if k == "":
		return
	var c := data()
	var e: Dictionary = c.get("edges", {})
	if kind == "" or kind == "open":
		e.erase(k)
	else:
		e[k] = kind
	c["edges"] = e
	save(c)


func _edge_allows(a: Array, b: Array, what: String) -> bool:
	var kind := edge_between(a, b)
	if kind == "":
		return true
	return bool(EDGE_KINDS.get(kind, {}).get(what, true))


## Cell facts, answered from the laid role. An unlaid cell — a fight saved
## before R10 — is open ground: passable, plain, and see-through.
func _impassable(c: Array) -> bool:
	var r := role_at(c)
	return r != "" and int(ROLES[r]["move"]) == 0


func _difficult(c: Array) -> bool:
	var r := role_at(c)
	return r != "" and int(ROLES[r]["move"]) == 2


func _sees_through(c: Array) -> bool:
	var r := role_at(c)
	return r == "" or bool(ROLES[r]["los"])


## Can a body of this span step from `a` to `b`, the square beside it? Destination
## passable, border passable, and (for diagonals) the corner not pinched between two
## walls. A wide body asks it of every square it fills, so a door can be too small.
func can_step(a: Array, b: Array, span := 1) -> bool:
	return step_cost(a, b, span) > 0


## Movement cost of one step: difficult ground doubles, a vaulted border adds.
func step_cost(a: Array, b: Array, span := 1) -> int:
	var size := field_size()
	var d := DIRS.find(Vector2i(int(b[0]) - int(a[0]), int(b[1]) - int(a[1])))
	if d < 0 or int(a[0]) < 0 or int(a[1]) < 0 or int(a[0]) >= size.x or int(a[1]) >= size.y:
		return 0
	return _steps(span)[(int(a[1]) * size.x + int(a[0])) * 8 + d]


## Line of sight. Walks the segment between cell centres and stops at the first
## border or filled square that blocks it. Endpoints are exempt: standing in
## rubble gives you cover, it does not blind you.
func has_los(a: Array, b: Array) -> bool:
	return _los_pt(Vector2(int(a[0]) + 0.5, int(a[1]) + 0.5),
		Vector2(int(b[0]) + 0.5, int(b[1]) + 0.5), a, b)


func _los_pt(pa: Vector2, pb: Vector2, ca: Array, cb: Array) -> bool:
	var g := _grid()
	var w: int = g["w"]
	var h: int = g["h"]
	var see: PackedByteArray = g["see"]
	var x := floori(pa.x)
	var y := floori(pa.y)
	var tx := floori(pb.x)
	var ty := floori(pb.y)
	var to := pb - pa
	var long := maxf(to.length(), 0.001)
	var sx := signi(tx - x)
	var sy := signi(ty - y)
	# How far along the line the next border lies, across and down.
	var nx := ((x + maxi(sx, 0)) - pa.x) / to.x if sx != 0 else INF
	var ny := ((y + maxi(sy, 0)) - pa.y) / to.y if sy != 0 else INF
	var ax: int = ca[0]
	var ay: int = ca[1]
	var bx: int = cb[0]
	var by: int = cb[1]
	while x != tx or y != ty:
		var px := x
		var py := y
		if sx != 0 and sy != 0 and absf(nx - ny) * long < 0.05:      # through the corner itself
			x += sx
			y += sy
			nx += absf(1.0 / to.x)
			ny += absf(1.0 / to.y)
		elif nx < ny:
			x += sx
			nx += absf(1.0 / to.x)
		else:
			y += sy
			ny += absf(1.0 / to.y)
		if x < 0 or y < 0 or x >= w or y >= h:
			return false
		if x != px and y != py:
			if not _corner(g, px, py, x, y, NO_SIGHT):
				return false
		elif ((g["north"][maxi(y, py) * w + x] if x == px else g["west"][y * w + maxi(x, px)]) & NO_SIGHT) != 0:
			return false
		# A pillar or dense thicket fills its square and the sight line with it.
		if see[y * w + x] == 0 and (x != ax or y != ay) and (x != bx or y != by):
			return false
	return true


## Cover on one square from another. What the shot has to pass (corner to corner,
## 5e's rule), or what the target is standing behind, whichever is better.
func cover_between(a: Array, b: Array) -> String:
	if not has_los(a, b):
		return "blocked"
	if distance(a, b) <= 1:
		if edge_between(a, b) == "cliff" and level([b]) <= level([a]) and not _field("high").is_empty():
			return "none"
		return str(EDGE_KINDS.get(edge_between(a, b), {}).get("cover", "none"))
	var from := Vector2(int(a[0]) + 0.5, int(a[1]) + 0.5)
	var clear := 0
	for c in [Vector2(0.05, 0.05), Vector2(0.95, 0.05), Vector2(0.05, 0.95), Vector2(0.95, 0.95)]:
		if _los_pt(from, Vector2(int(b[0]) + c.x, int(b[1]) + c.y), a, b):
			clear += 1
	var corners := "none" if clear >= 4 else ("half" if clear >= 2 else "three_quarters")
	return COVER_RANK[maxi(COVER_RANK.find(corners), COVER_RANK.find(_shelter(a, b)))]


## The thing at the target's own feet: the ground it crouches in, or a low wall,
## window, table or trunk on the side that faces the shot. A shot from around the
## side finds it open, which is what makes moving worth a turn.
##
## `cover: "half"` sat on eight roles and six borders and only spells ever read it:
## a low wall, a table and a rubble heap gave no protection from a weapon at all.
func _shelter(a: Array, b: Array) -> String:
	var dx := int(a[0]) - int(b[0])
	var dy := int(a[1]) - int(b[1])
	var best := COVER_RANK.find(str(role_spec(b)["cover"]))
	for side in [[signi(dx), 0, absi(dx) * 2 >= absi(dy)], [0, signi(dy), absi(dy) * 2 >= absi(dx)]]:
		if (int(side[0]) == 0 and int(side[1]) == 0) or not bool(side[2]):
			continue
		var n := [int(b[0]) + int(side[0]), int(b[1]) + int(side[1])]
		if edge_between(b, n) != "cliff" or level([b]) > level([n]) or _field("high").is_empty():      # a lip hides whoever is above it
			best = maxi(best, COVER_RANK.find(str(EDGE_KINDS.get(edge_between(b, n), {}).get("cover", "none"))))
		best = maxi(best, COVER_RANK.find("half" if not _sees_through(n) else str(role_spec(n)["cover"])))
	return COVER_RANK[best]


## Cover between two bodies. The attacker picks its best angle, so a big target
## is hard to hide: every square of it has to be covered.
func cover_from(from: Array, to: Array) -> String:
	var best := COVER_RANK.size() - 1
	for a in from:
		for b in to:
			best = mini(best, COVER_RANK.find(cover_between(a, b)))
			if best == 0:
				return "none"
	return COVER_RANK[best]


# ── Footprints ──────────────────────────────────────────────────────────────
## A position is a body's top-left square; a large one fills 2x2, a huge one 3x3.
func footprint(at: Array, span: int) -> Array:
	var out: Array = []
	for dx in span:
		for dy in span:
			out.append([int(at[0]) + dx, int(at[1]) + dy])
	return out


func cells_of(id: String) -> Array:
	return footprint(cell_of(id), int(body(combatant(id)).get("span", 1)))


func gap(from: Array, to: Array) -> int:
	var best := 999
	for a in from:
		for b in to:
			best = mini(best, distance(a, b))
	return best


## Can a blow with this reach land? One square: they must share an open border.
## Further: nothing solid between.
func touches(from: Array, to: Array, reach: int) -> bool:
	for a in from:
		for b in to:
			var d := distance(a, b)
			if d == 0 or (d == 1 and _open_between(a, b)) or (d > 1 and d <= reach and has_los(a, b)):
				return true
	return false


func _open_between(a: Array, b: Array) -> bool:
	if int(a[0]) != int(b[0]) and int(a[1]) != int(b[1]):
		return _corner(_grid(), int(a[0]), int(a[1]), int(b[0]), int(b[1]), NO_WALK | DOOR)
	return _edge_allows(a, b, "move") and edge_between(a, b) != "door_shut"


func can_stand(at: Array, span: int) -> bool:
	var g := _grid()
	var w: int = g["w"]
	var x := int(at[0])
	var y := int(at[1])
	if x < 0 or y < 0 or x + span > w or y + span > int(g["h"]):
		return false
	for oy in span:
		for ox in span:
			var i := (y + oy) * w + x + ox
			if g["move"][i] == 0 or (ox > 0 and g["west"][i] & NO_WALK) or (oy > 0 and g["north"][i] & NO_WALK):
				return false
	return true


# ── R10: laying the battlefield from a stencil ──────────────────────────────
## A fight is built, not sampled. Each stencil is a kind of place, and
## `field_layout.gd` grows a new one every time: its size, its rooms, its lanes. The
## world only decides what it is dressed in, so a cave in Fimbulreach and a cave in
## Brasshaven follow the same rules and share nothing else. See docs/Terrain.md.
const Layout := preload("res://scenes/combat/field_layout.gd")
const STENCILS := ["hall", "dungeon", "cave", "shore", "ridge", "street", "clearing"]

## Which ground a world lays under each stencil. Falls back to the first entry.
const WORLD_GROUND := {
	"fimbulreach": {"open": "snow", "rough": "snowdrift", "floor": "wood_floor", "wall": "timber"},
	"brasshaven": {"open": "cobble", "rough": "rubble", "floor": "stone_floor", "wall": "brass"},
	"neonspire": {"open": "cobble", "rough": "debris", "floor": "stone_floor", "wall": "brass"},
	# The package id is "saltmarsh"; "Saltmarsh Reach" is only the display name.
	# Keyed wrong, this fell through to embervale's default — a marsh of grass.
	#
	# `open` must be a move-1 role. It was "mud" (move 2), which made 90% of a
	# clearing difficult and cut reachable-in-6 from 73 squares to 26: not
	# flavour, just half speed everywhere. Tidal flat underfoot; the marsh comes
	# from reeds, bog and shallows placed as patches.
	"saltmarsh": {"open": "dirt", "rough": "reeds", "floor": "wood_floor", "wall": "timber"},
	"everyday": {"open": "grass", "rough": "undergrowth", "floor": "wood_floor", "wall": "timber"},
	"embervale": {"open": "grass", "rough": "undergrowth", "floor": "wood_floor", "wall": "timber"},
}


## A world the player made has the ground of its own kind, not everybody's grass.
func _ground_for(world: String) -> Dictionary:
	var fam: String = WorldSkin.family_for_id(world)
	if fam == "space":
		return {"open": "dirt", "rough": "scree", "floor": "stone_floor", "wall": "brass"}
	if fam == "horror":
		return {"open": "leaf_litter", "rough": "undergrowth", "floor": "wood_floor", "wall": "timber"}
	return WORLD_GROUND.get(world, WORLD_GROUND[kin(world)])


## The shipped world of the same kind, whose ground a made-up world borrows.
func kin(world: String) -> String:
	if WORLD_GROUND.has(world):
		return world
	var of = WorldSkin.BUILTIN.find_key(WorldSkin.family_for_id(world))
	return str(of) if of != null else "embervale"


## Pick the stencil that matches where the fiction says we are: the room, if the
## party is in one, then the place, then what sort of place the world says it is.
## Names that say nothing get the usual ground of that kind of world.
const PLACE_WORDS := [
	["dungeon", "dungeon|crypt|tomb|barrow|catacomb|vault|cellar|sewer|ruin|temple|prison|bunker|station|ship\\b|deck|lab\\b|laborator|facility|reactor|corridor|undercroft"],
	["cave", "cave|cavern|mine\\b|mines|tunnel|grotto|lair|\\bden\\b|deep"],
	["hall", "hall|\\binn\\b|tavern|keep|house|\\broom|chamber|lodge|mead\\b|castle|manor|mansion|office|school|chapel|church|nave\\b|library|hospital|shop|\\bbar\\b|club|home"],
	["shore", "shore|fjord|coast|beach|dock|harbou?r|river|\\blake|marsh|quay|pier\\b|island|cove\\b"],
	["ridge", "ridge|mountain|\\bhill|cliff|\\bpass\\b|peak|crag|moor\\b|canyon|crater"],
	["street", "street|market|square|town|city|quarter|\\broad\\b|bridge|alley|district|plaza|block|settlement|village"],
	["clearing", "wood|forest|\\btrees?\\b|\\bpath|trail|grove|glade|clearing|field|meadow|wild|park\\b|garden|jungle"]]

func stencil_for(place: String, kind := "", room := "") -> String:
	var wild := WorldSkin.family_for_id(GameState.world_id()) not in ["cyber", "everyday", "steam", "space"]
	if wild and place == "" and RegEx.create_from_string("\\broad\\b").search(room.to_lower()) != null:
		return "clearing"      # a road out of town has no houses along it
	for said in [room, place, kind]:
		for pair in PLACE_WORDS:
			if RegEx.create_from_string(str(pair[1])).search(said.to_lower()) != null:
				return str(pair[0])
	return str({"cyber": "street", "everyday": "street", "steam": "street", "space": "dungeon", "pirate": "shore"} \
		.get(WorldSkin.family_for_id(GameState.world_id()), "clearing"))


## Lay a battlefield: its size, a role for every square, walls on the borders, and
## where the two sides start. Deterministic per (stencil, world, seed, crowd).
func lay_battlefield(stencil: String, world: String, seed_val := 0) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s|%s|%d" % [stencil, world, seed_val])
	var c := data()
	# More and bigger bodies need more ground.
	var bulk := 0
	var widest := 1
	for m in c.get("combatants", []):
		var span := int(body(m).get("span", 1))
		bulk += span * span
		widest = maxi(widest, span)
	var f := Layout.lay(stencil, _ground_for(world), rng, clampf((bulk - 2) / 14.0, 0.0, 1.0))
	for k in ["size", "cells", "edges", "high"]:
		c[k] = f[k]
	c["stencil"] = stencil
	c.erase("terrain")   # the laid field replaces anything the old sampler left
	# Quietly until the starts are known: `changed` draws the board, drawing seats
	# whoever lacks a square, and they would all sit down before there is a place to.
	c.erase("start")
	_grid_stale = true
	GameState.state["combat"] = c
	c["start"] = _starts(rng, widest, stencil)
	save(c)
	# Nobody starts inside a rock: shove any seated combatant to open ground.
	var pos := positions()
	var moved := false
	for id in pos.keys():
		var span := int(body(combatant(str(id))).get("span", 1))
		if not can_stand(pos[id], span):
			var others := pos.duplicate()
			others.erase(id)
			pos[id] = _free_seat(pos[id], others, span)
			moved = true
	if moved:
		save_positions(pos)


## Where the fight begins: your square, and one or two for them, a walk of 8 to 13
## squares away by a road the biggest of them fits down. Two, so a crowd comes from
## more than one side when the place has more than one way in.
const NEAR := 8
const FAR := 13

## BT-15: how a fight opens, by the walk between the two sides: the least and the most.
## `far` is two bands that spot each other. The other two begin in sight of each other,
## where the story had them: three thugs at the bar used to start 65 ft off, outdoors.
const OPENINGS := {"close": [2, 4], "open": [5, 8], "far": [NEAR, FAR]}


func _walk_apart() -> Array:
	return OPENINGS[str(data().get("opening", "far"))]


## Called while they muster, before the field is laid. `crept` is the hero's Stealth, or
## -1 for a fight nobody crept into. Unheard, the hero moves first and they lose their
## first turn. → what to tell the player, or "".
func open_as(how: String, crept := -1) -> String:
	var c := data()
	c["opening"] = how
	save(c)
	if crept < 0 or hostiles("pc").is_empty():
		return ""
	var dc := 10 + int(hostiles("pc").map(func(m): return _foe_save(m)).max())
	if crept < dc:
		return "They hear you coming: Stealth %d against %d." % [crept, dc]
	for m in hostiles("pc"):
		_lay_on(str(m["id"]), {"name": "surprised", "by": "surprise", "save": "", "left": 1})
	c = data()
	combatant("pc")["init"] = int(order(c)[0]["init"]) + 1
	save(c)
	return "They never hear you: Stealth %d against %d. You move first, and they lose their first turn." % [crept, dc]


func _starts(rng: RandomNumberGenerator, widest: int, stencil: String) -> Dictionary:
	var size := field_size()
	var best := {}
	var best_score := -1.0
	var apart := _walk_apart()
	for i in 40:
		var at := [rng.randi_range(1, size.x - 1 - widest), rng.randi_range(1, size.y - 1 - widest)]
		if not can_stand(at, widest):
			continue
		var ways: Dictionary = _walk_from(at, apart[1], widest)["cost"]
		var ring: Array = ways.keys().filter(func(k): return int(ways[k]) >= apart[0] and distance(at, [k.x, k.y]) >= mini(6, apart[0]) \
			and (apart[0] == NEAR or has_los(at, [k.x, k.y])))
		if ring.is_empty():
			continue
		var one: Vector2i = ring[rng.randi() % ring.size()]
		var two: Vector2i = one      # the way in furthest from the first
		for k in ring:
			if (k - one).length_squared() > (two - one).length_squared():
				two = k
		# Room to fight in, a second way in, and something to look at: not a corner.
		var inside: bool = stencil == "hall" and role_at(at) == str(_ground_for(GameState.world_id())["floor"])
		var score := (200.0 if inside else 0.0) + minf(ring.size(), 70.0) + (two - one).length() * 3.0 + (25.0 if has_los(at, [one.x, one.y]) else 0.0)
		if score > best_score:
			best_score = score
			best = {"ally": at, "enemy": [[one.x, one.y], [two.x, two.y]]}
		if i > 20 and best_score > (200.0 if stencil == "hall" else 0.0):
			break
	if best.is_empty() and widest > 1:
		return _starts(rng, widest - 1, stencil)      # nowhere this big fits: it waits at the door
	return best


## Is this fight's field whole? One saved before fields were laid has none, and one
## from before they grew has too few squares; both are laid and seated again.
func field_fits() -> bool:
	return _field("cells").size() == field_size().x * field_size().y


func set_the_field(place: String, kind := "", room := "") -> void:
	if not field_fits():
		save_positions_quietly({})
		lay_battlefield(stencil_for(place, kind, room), GameState.world_id(), randi() % 100000)
	ensure_positions()


func positions() -> Dictionary:
	return GameState._merged("bmap", {"pos": {}}).get("pos", {})


## The squares each of them last walked, for the board to walk them through: drawn as a
## straight line from here to there, they went through the walls they had gone round.
var trails := {}


func save_positions(pos: Dictionary) -> void:
	GameState.save_kind("bmap", {"pos": pos})
	changed.emit()


## Seat everyone who lacks a square. The two sides open 40 to 65 ft of walking
## apart: nobody is struck before they have moved, and nobody spends three turns
## walking. Shooters start behind their own line, and every other foe comes from the
## second way in. Every foe is seated where the hero can walk to it.
## Saves ONLY when seating changed — save emits `changed`, and an
## unconditional save here recursed through every render. (RCA'd live.)
func ensure_positions() -> Dictionary:
	var pos := positions()
	var c := data()
	var dirty := false
	var row := {"ally": 0, "enemy": 0}
	var home := {}
	var start: Dictionary = c.get("start", {})
	if start.is_empty():      # an old field: the seats it was laid for
		start = {"ally": [7, 5], "enemy": [[15, 5], [15, 7]]}
	# The hero first: everyone else is seated within reach of them.
	var roster: Array = c.get("combatants", []).filter(func(m): return str(m.get("id", "")) == "pc") \
		+ order(c).filter(func(m): return str(m.get("id", "")) != "pc")
	for m in roster:
		var id := str(m.get("id", ""))
		if pos.has(id) or m.has("gone") or m.has("was_at"):
			continue
		if home.is_empty() and pos.has("pc"):
			save_positions_quietly(pos)
			home = _flood(pos["pc"], 999, "pc")["cost"]
		var side := str(m.get("side", "enemy"))
		var b := body(m)
		var from: Array = start["ally"]
		if side == "enemy" and pos.has("pc"):
			from = start["enemy"][int(row[side]) % start["enemy"].size()]
			# A big one is seated where it can WALK to you, not where a goblin could.
			var apart := _walk_apart()
			var least: int = apart[0] + (4 if int(b["range"]) > 0 and apart[0] == NEAR else 0)
			var most: int = 999 if apart[0] == NEAR else apart[1] + 4
			var ways: Dictionary = home if int(b["span"]) == 1 else _walk_from(pos["pc"], 999, int(b["span"]))["cost"]
			var seat := _free_seat(from, pos, int(b["span"]), ways, least, true, most)
			if seat.is_empty():
				seat = _free_seat(from, pos, int(b["span"]), home, least)     # you are somewhere it does not fit
			pos[id] = seat
		else:
			pos[id] = _free_seat(from, pos, int(b["span"]), home)
		row[side] = int(row[side]) + 1
		dirty = true
	# Sweep the seats of the fallen-and-removed.
	for id in pos.keys():
		if not c["combatants"].any(func(x): return str(x.get("id", "")) == str(id)):
			pos.erase(id)
			dirty = true
	if dirty:
		save_positions(pos)
	return pos


func save_positions_quietly(pos: Dictionary) -> void:
	GameState.save_kind("bmap", {"pos": pos})


func cell_of(id: String) -> Array:
	return positions().get(id, [0, 0])


## Chebyshev distance in cells (diagonals count 1, like the original board).
func distance(a: Array, b: Array) -> int:
	return maxi(absi(int(a[0]) - int(b[0])), absi(int(a[1]) - int(b[1])))


## "Next to" must mean REACHABLE, not merely neighbouring. Two cells either side
## of a wall are not adjacent — no melee, no opportunity attack. Pure Chebyshev
## distance would let a hero stab straight through a barrack wall. (R10)
func adjacent(id_a: String, id_b: String) -> bool:
	return touches(cells_of(id_a), cells_of(id_b), 1)


## Hero speed in cells per round: heritage, then what training adds and what
## plate takes away from anyone not strong enough to carry it.
func pc_move_cells() -> int:
	var s := GameState.sheet()
	for cd in s.get("conditions", []):
		if _cond_name(cd).to_lower().get_slice(" ", 0) in ["restrained", "grappled", "paralyzed", "petrified", "stunned", "unconscious"]:
			return 0
	var speed := int(Rules.tables.get("heritages", {}).get(str(s.get("race", "")), {}).get("speed", 30))
	if s.get("features", []).any(func(f): return str(f).begins_with("Fast Movement")):
		speed += 10
	if s.get("feats", []).has("Mobile"):
		speed += 10
	if GameState.in_form() or (GameState.has_trait("Ki (") and martial()):
		speed += 10
	var plate := GameState.item_by_id(str(GameState.inv().get("equipped", {}).get("armor", "")))
	if int(plate.get("acBonus", 0)) >= 6 and int(s.get("abilities", {}).get("STR", 10)) < 15:
		speed -= 10
	return _pace({"id": "pc", "conditions": combatant("pc").get("conditions", [])}, maxi(1, speed / FEET_PER_CELL))


func move_budget(c: Dictionary) -> Dictionary:
	if not (c.get("_move") is Dictionary) or int(c["_move"].get("round", -1)) != int(c["round"]):
		c["_move"] = {"round": int(c["round"]), "left": pc_move_cells()}
	return c["_move"]


## Every square somebody is standing on. The fallen do not block the way.
func _taken(except := "") -> Dictionary:
	var out := {}
	var pos := positions()
	for m in data().get("combatants", []):
		var id := str(m.get("id", ""))
		if id == except or not pos.has(id) or (int(m.get("hp", 0)) <= 0 and id != "pc"):
			continue
		for c in footprint(pos[id], int(body(m)["span"])):
			out[Vector2i(c[0], c[1])] = id
	return out


## Everywhere `id` can walk to for `budget`, with what it costs and the way back.
## Obeys borders, difficult ground, bodies and its own size. → {cost, prev}, both
## keyed by Vector2i. Every question about movement is answered here.
func _flood(from: Array, budget: int, id: String) -> Dictionary:
	var no := _taken(id)
	var me := cells_of(id)
	for src in dreads(id):       # no nearer to what it is afraid of
		var them := cells_of(src)
		var far := gap(me, them) - 1
		for x in range(int(them[0][0]) - far, int(them.back()[0]) + far + 1):
			for y in range(int(them[0][1]) - far, int(them.back()[1]) + far + 1):
				no[Vector2i(x, y)] = src
	var span := int(body(combatant(id)).get("span", 1))
	var fire := hot(id)
	if footprint(from, span).any(func(q): return fire.has(Vector2i(q[0], q[1]))):
		fire = {}      # in it already: stepping out costs nothing more
	return _walk_from(from, budget, span, no, fire)


## `fire`: squares it walks round while it can. What cannot be reached clean is still
## there, by way of them.
func _walk_from(from: Array, budget: int, span: int, taken := {}, fire := {}) -> Dictionary:
	var g := _grid()
	var w: int = g["w"]
	var steps := _steps(span)
	var spent := PackedInt32Array()
	spent.resize(w * int(g["h"]))
	spent.fill(budget + 1)
	var shut := func(squares: Dictionary):       # every square this body cannot have its corner on
		var out := []
		for t in squares:
			for ox in span:
				for oy in span:
					if t.x - ox >= 0 and t.y - oy >= 0 and t.x < w and t.y < int(g["h"]):
						out.append((t.y - oy) * w + t.x - ox)
		return out
	var burning: Array = shut.call(fire)
	for i in burning + shut.call(taken):
		spent[i] = -1
	var start := Vector2i(int(from[0]), int(from[1]))
	var cost := {start: 0}
	var prev := {}
	if start.x < 0 or start.y < 0 or start.x >= w or start.y >= int(g["h"]):
		return {"cost": cost, "prev": prev}
	spent[start.y * w + start.x] = 0
	var queue: Array[Vector2i] = [start]
	var head := 0
	var clean := {}      # reached without a burn, and those ways stand
	while head < queue.size() or not burning.is_empty():
		if head == queue.size():
			for i in burning:
				spent[i] = budget + 1
			for i in shut.call(taken):
				spent[i] = -1
			burning = []
			clean = cost.duplicate()
			queue.assign(clean.keys())
			head = 0
		var cur := queue[head]
		head += 1
		var i := cur.y * w + cur.x
		for d in 8:
			var step := steps[i * 8 + d]
			if step == 0:
				continue
			var nxt := cur + DIRS[d]
			var j := nxt.y * w + nxt.x
			if spent[i] + step >= spent[j] or clean.has(nxt):
				continue
			spent[j] = spent[i] + step
			cost[nxt] = spent[j]
			prev[nxt] = cur
			queue.append(nxt)
	return {"cost": cost, "prev": prev}


func _path(fl: Dictionary, to: Vector2i) -> Array:
	var out: Array = [[to.x, to.y]]
	while fl["prev"].has(to):
		to = fl["prev"][to]
		out.push_front([to.x, to.y])
	return out


## Every cell reachable from `from` within `budget` → {"x,y": cost}.
func reachable(from: Array, budget: int, id := "pc") -> Dictionary:
	var fl := _flood(from, budget, id)
	var out := {}
	for k in fl["cost"]:
		if int(fl["cost"][k]) > 0:
			out["%d,%d" % [k.x, k.y]] = fl["cost"][k]
	return out


## Every square a foe can strike on its next turn: where it can walk, and as far from
## there as its weapon goes. A shooter's is only where it can walk, since its shot
## covers most of a field and the card says how far. → {"x,y": true}
func threat(id: String) -> Dictionary:
	var b := body(combatant(id))
	var out := {}
	if _incapable(combatant(id)):
		return out
	var far := int(b["reach"])
	var span := int(b["span"])
	for sq in _flood(cell_of(id), int(b["speed"]), id)["cost"]:
		var from := footprint([sq.x, sq.y], span)
		for c in from:
			out["%d,%d" % [int(c[0]), int(c[1])]] = true
		if int(b["range"]) > 0:
			continue
		for x in range(sq.x - far, sq.x + span + far):
			for y in range(sq.y - far, sq.y + span + far):
				var k := "%d,%d" % [x, y]
				if not out.has(k) and can_stand([x, y], 1) and touches(from, [[x, y]], far):
					out[k] = true
	return out


## The hero's way to a square with the movement left this turn → {path, cost} or {}.
func pc_route(to: Array) -> Dictionary:
	var fl := _flood(cell_of("pc"), int(move_budget(data())["left"]), "pc")
	var k := Vector2i(int(to[0]), int(to[1]))
	if int(fl["cost"].get(k, 0)) <= 0:
		return {}
	return {"path": _path(fl, k), "cost": int(fl["cost"][k])}


## Move the hero if the cell is free and within budget. → true on success.
func move_pc(to: Array) -> bool:
	var route := pc_route(to)
	if route.is_empty():
		return false          # occupied, walled off, or further than the legs allow
	var c := data()
	var budget := move_budget(c)
	budget["left"] = int(budget["left"]) - int(route["cost"])
	save(c)
	_open_doors(route["path"])
	trails["pc"] = route["path"].duplicate()
	var pos := positions()
	pos["pc"] = [int(to[0]), int(to[1])]
	save_positions(pos)
	return true


func _turn_key(c: Dictionary) -> String:
	return "%d:%d" % [int(c.get("round", 1)), int(c.get("turn", 0))]


## Someone other than you holds this turn and has not acted. True when a fight
## opens on a foe that beat your initiative: it used to be skipped outright,
## because End turn always advanced BEFORE anyone acted.
func waiting() -> bool:
	var c := data()
	return str(current(c).get("id", "")) != "pc" and str(c.get("_done", "")) != _turn_key(c)


func mark_acted() -> void:
	var c := data()
	c["_done"] = _turn_key(c)
	save(c)


func next_turn() -> void:
	var c := data()
	var n := order(c).size()
	if n == 0:
		return
	set_way("")
	c["turn"] = (int(c.get("turn", 0)) + 1) % n
	if int(c["turn"]) == 0:
		c["round"] = int(c.get("round", 1)) + 1
	if str(current(c).get("id", "")) == "pc":
		c["_stance"] = {}   # your guard, and your careful feet, last until now
		c["_move"] = {"round": int(c["round"]), "left": pc_move_cells()}   # as you are now, on your back or not
		c["_rose"] = false
		save(c)
		c["_rose"] = _get_up("pc")
	save(c)


## End the fight: XP for the slain, companion wounds persist. `tended`: somebody has time
## for the dying. Otherwise they lie where they fell, and their saves decide it.
## → {note, xp, died: [names]}
func finish(tended := false) -> Dictionary:
	var c := data()
	tended = tended or won()
	var spoils: Dictionary = _spoils() if tended else {}
	# Down and alone, and alive. Whoever ran for it keeps their purse.
	var beaten: bool = not tended and int(GameState.sheet()["hp"]) <= 0 and not combatant("pc").is_empty() and not is_dead(combatant("pc"))
	var by := _robber() if beaten else ""
	var died: Array = []
	for m in c.get("combatants", []):
		while str(m["id"]) != "pc" and dying(m) and not tended:
			death_save(str(m["id"]))
		if str(m["id"]).begins_with("cmp") and is_dead(m):
			died.append(str(m["name"]))
	var slain: Array = c.get("combatants", []).filter(func(m): return m.get("side") == "enemy" and int(m.get("hp", 1)) <= 0)
	var xp := 0
	for m in slain:
		xp += maxi(25, roundi(int(m.get("hpMax", 10)) * 2 * _full_pace() / _foe_pace()))      # an easier start teaches as much
	# Companion wounds carry between fights (synced back to the sheet).
	var s := GameState.sheet()
	s["conditions"] = s.get("conditions", []).filter(func(cd): return not _cond_name(cd).begins_with("raging"))
	GameState.set_sheet(s)
	var comps: Array = s.get("companions", [])
	for m in c.get("combatants", []):
		if str(m.get("id", "")).begins_with("cmp"):
			for cmp in comps:
				if str(cmp.get("name", "")) == str(m.get("name", "")):
					cmp["hp"] = maxi(1, int(m.get("hp", 0)))   # beaten down; the dead leave the party below
	if not comps.is_empty():
		s["companions"] = comps
		GameState.set_sheet(s)
	for nm in died:
		GameState.lay_low(nm)
	if int(GameState.sheet()["hp"]) <= 0 and not combatant("pc").is_empty() and not is_dead(combatant("pc")):
		GameState.apply_hp(1)      # you come round when it is over
	save({"active": false, "round": 1, "turn": 0, "combatants": []})
	save_positions({})  # the board clears with the field
	var note := ""
	if xp > 0:
		note = str(GameState.award_xp(xp, "%d foe%s %s" % [slain.size(), "" if slain.size() == 1 else "s", "beaten or driven off" if slain.any(func(m): return m.has("gone")) else "defeated"])["note"])
	return {"note": note, "xp": xp, "died": died, "spoils": spoils, "robbed": GameState.left_for_dead(by) if beaten else ""}


# ── What a fight leaves behind (BT-17) ──────────────────────────────────────
## Who has no pockets, and what is left of it instead. Everyone else carries coin.
var _wild_re := RegEx.create_from_string("(?i)\\b(?:rat|spider|wolf|wolves|bear|owlbear|boar|stirge|bat|centipede|hound|drake|gull|dog|cockatrice|basilisk|ankheg|wyvern|manticore|chimera|hydra|snake|crab|shark|lizard|crow|jackal|stag|horse|cat|lion|tiger|crocodile|beast)s?\\b")
var _made_re := RegEx.create_from_string("(?i)\\b(?:drone|mech|robot|golem|construct|tank|turret|rig|cyberhound|chrome rat|animated armou?r|gargoyle|warden ai)s?\\b")
var _mindless_re := RegEx.create_from_string("(?i)\\b(?:slime|ooze|cube|blight|shadow|swarm|flock|rust monster|phantom|sprite|mimic|elemental|wisp)s?\\b")
## [dice, sides, chance that it had something worth taking]
const POCKETS := {"minor": [1, 8, 0.12], "standard": [2, 8, 0.25], "dire": [6, 10, 0.8]}


## "coin", "meat", "parts" or "" for the kind of foe it is.
func leaves_behind(nm: String) -> String:
	return "parts" if _made_re.search(nm) != null else "meat" if _wild_re.search(nm) != null else "" if _mindless_re.search(nm) != null else "coin"


## What tells three thugs apart, on the board and in the story: numbered, the narrator
## wrote "Thug 1 sneers". None of these may change what a creature is or does.
const MARKS := ["Scarred", "Lean", "Broad", "Grim", "Ragged", "Crooked", "Weathered", "Quiet"]


## The `i`th of several `kind`. The same all day, so a fight told twice is not joined twice.
func one_of(kind: String, i: int) -> String:
	return "%s %s" % [MARKS[(hash(kind + str(GameState.state.get("clock", {}).get("day", 1))) + i) % MARKS.size()], kind]


## Is anything in this fight of the worst sort? The dead still count, so the music
## does not lose its nerve when the ogre falls.
func has_dire() -> bool:
	return data().get("combatants", []).any(func(m): return m.get("side") == "enemy" and str(_beast(_kind_of(m)).get("tier", "")) == "dire")


func _kind_of(m: Dictionary) -> String:
	return RegEx.create_from_string("^(?:%s)\\s+(?=\\S)|\\s+\\d+$" % "|".join(MARKS)).sub(str(m.get("name", "")), "")


## Coin and things off the ones who fell. Whoever got away kept theirs, except what they
## had taken from you: beaten is beaten. → {gold, items, line}
func _spoils() -> Dictionary:
	var foes: Array = data().get("combatants", []).filter(func(m): return m.get("side") == "enemy")
	var gold := 0
	var empty := 1.0      # the chance that nobody had anything
	var got: Array = []
	var dire := false
	for m in foes.filter(func(m): return int(m.get("hp", 1)) <= 0 and (not m.has("gone") or m.has("yielded"))):
		var nm := _kind_of(m)
		match leaves_behind(nm):
			"coin":
				var tier := str(_beast(nm).get("tier", "minor"))
				var p: Array = POCKETS.get(tier, POCKETS["minor"])
				var sum := 0
				for i in int(p[0]):
					sum += randi_range(1, int(p[1]))
				gold += roundi(sum * (1.0 + 0.25 * (int(GameState.sheet().get("level", 1)) - 1)))
				empty *= 1.0 - float(p[2])
				dire = dire or tier == "dire"
			"meat":
				got.append({"name": "Meat Cut", "rarity": "common"})
			"parts":
				got.append({"name": "Salvaged Parts", "rarity": "common"})
	if randf() >= empty:
		var rec: Dictionary = Compiler.roll_item(GameState.world_id(), null, 0.3 if dire else 0.0)
		if rec.is_empty():      # a world nobody has built the goods for yet: off its shop's shelf
			var shelf: Array = Rules.vendor_stock().get("weapon", []) + Rules.vendor_stock().get("general", [])
			rec = {"name": str(shelf[randi() % shelf.size()][0]), "rarity": "common"} if not shelf.is_empty() else {}
		if not rec.is_empty():
			got.append(rec)
	for it in got:
		if it.has("id"):
			GameState.add_catalogue_item(it)
		else:
			GameState.add_item(str(it["name"]), str(it["rarity"]))
	if gold > 0:
		GameState.add_gold(gold)
	var said: Array = []
	if gold > 0:
		said.append("%d %s" % [gold, GameState.currency()])
	var count := {}
	for it in got:
		count[it["name"]] = int(count.get(it["name"], 0)) + 1
	for nm in count:
		said.append(str(nm).strip_edges() + (" x%d" % count[nm] if count[nm] > 1 else ""))
	var lines: Array = ["You take %s from the beaten." % " and ".join(said)] if not said.is_empty() else []
	for m in foes:
		var back := GameState.take_back(_kind_of(m))
		if back != "":
			lines.append(back)
	return {"gold": gold, "items": got, "line": " ".join(lines)}


## Who goes through your pockets: the first still standing with a use for money, or "".
func _robber() -> String:
	for m in data().get("combatants", []):
		if m.get("side") == "enemy" and int(m.get("hp", 0)) > 0 and leaves_behind(_kind_of(m)) == "coin" and not undead(m):
			return _kind_of(m)
	return ""
