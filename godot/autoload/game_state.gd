extends Node
## GameState — the selected adventure and its world state (kinds: sheet, inv,
## clock, combat, …). **A file on this machine is the source of truth**; every
## mutation writes `user://saves/<cid>.json`. Formulas live in Rules; this file
## owns state + the ported game procedures (rests, time).
## See docs/Architecture.md.

const DEFAULT_SHEET := {
	"name": "", "cls": "Adventurer", "level": 1, "xp": 0, "hp": 10, "hpMax": 10,
	"ac": 10, "gold": 0,
	"abilities": {"STR": 10, "DEX": 10, "CON": 10, "INT": 10, "WIS": 10, "CHA": 10},
	"inventory": [], "conditions": [], "notes": "", "spells": [],
	"profSkills": [], "profSaves": [], "hitDie": 8, "hitDiceUsed": 0, "exhaustion": 0,
	# WHAT THIS HERO LOOKS LIKE — the words the player wrote at the forge, and the
	# brush they chose. Carried on the SHEET rather than passed to the one
	# commission that first needed them, because every later render needs them
	# too: the paper doll, a re-render with new gear, a portrait in a new
	# adventure. Derived at the point of use, a hero grows a different face per
	# surface (see Art.hero_look).
	"look": "", "brush": "painted",
}
const TIMES := ["Dawn", "Morning", "Midday", "Afternoon", "Dusk", "Nightfall", "Deep Night"]
## Eight hours of sleep, in a day of seven steps. See long_rest().
const LONG_REST_STEPS := 3
const WEATHERS := {
	"embervale": [["☀️", "clear skies"], ["🌤", "drifting clouds"], ["🌧", "soft valley rain"], ["🌫", "low mist"], ["💨", "cold wind off the hills"], ["⛈", "a brewing storm"]],
	"neonspire": [["🌧", "steady rain"], ["🌧", "acid drizzle"], ["🌫", "smog haze"], ["⛈", "an electric storm"], ["🌤", "a rare dry spell"]],
	"everyday": [["☀️", "sunshine"], ["🌤", "partly cloudy"], ["🌧", "light rain"], ["💨", "a breezy day"], ["❄️", "a cold snap"]],
	"_": [["☀️", "clear weather"], ["🌤", "scattered clouds"], ["🌧", "rain"], ["🌫", "fog"], ["💨", "strong wind"], ["⛈", "a storm"]],
}

signal leveled_up(from_level: int, to_level: int)
## The light or the weather changed enough that the room should look different.
## Carries the new mood bucket (see scene_mood).
signal mood_changed(mood: String)
## PS-5 — a NEW DAY dawned. The engine owns the clock, so the engine says so.
##
## The day divider was printed only by the `[[time]]` TAG handler, which means it
## appeared when the GM remembered to emit one. Rests advance time inside
## GameState and printed nothing, so a player who slept saw the day silently
## change — and the reported "divider on the first long rest only" is exactly
## what that looks like: the GM tagged time once and then stopped bothering.
##
## Every path that moves the clock goes through advance_time(), so this fires
## from all of them for free: rests, travel, tags, the world tick.
signal day_changed(day: int, time_of_day: String)
## PY-6 - the purse moved and the banner did not. Buying a 25-credit blade left
## the merchant reading "Your purse: 4 credits" while the chip row above it still
## said 29: two truths on one screen for as long as the player kept shopping,
## because the banner only repainted when the counter closed. Announced from
## `add_gold`, which every delta in the game goes through, so a `[[gold]]` tag or
## a sale fixes the banner too - not just the case that was noticed.
signal purse_changed(total: int)
## Something about a town's trouble the player should hear, already worded.
## Emitted by the engine the moment it happens - arrival, a clue, a clock that
## ran out overnight - so no caller has to remember to announce it.
signal trouble_news(line: String)

var character: Dictionary = {}
var state: Dictionary = {}
var pending_hero: Dictionary = {}   # a banked hero chosen to fill the next adventure's Quenching


# ── Banked heroes: a persistent roster forged at the anvil ───────────────────
## Heroes survive shutdown and being played — a forged legend is a reusable
## template you can begin many adventures with (fixes the "my hero vanished"
## data loss: the old single-file draft was deleted the moment it was used).
const HERO_ROSTER := "user://heroes.json"


## The art key a banked hero's face actually lives under.
##
## Director caught this from a screenshot: the roster cards in the Adventure
## Forge showed a flag glyph and no portrait, for heroes that demonstrably HAVE
## portraits (the same face renders in play). The cards were asking for
## "hero-<id>" — "hero-corin vale" — while the file on disk is
## "hero-dm-fimbulreach-freeroam", which the roster records correctly in
## `portrait_key` and nobody read. `bank_hero` tries to copy the art to the
## id-shaped key and, when that copy fails, honestly leaves the original key in
## place; the readers then ignored it. Ask here, not at each call site.
func hero_portrait_key(h: Dictionary) -> String:
	var stored := str(h.get("portrait_key", ""))
	if stored != "" and stored != "heroprev" and Art.has_art(stored):
		return stored   # the real file, wherever it ended up
	var by_id := "hero-" + str(h.get("id", "")).validate_filename()
	if Art.has_art(by_id):
		return by_id
	# "heroprev" is the forge's SHARED scratch key — the next forging overwrites
	# it, so a hero pinned to it would wear a stranger's face. Better no face.
	return ""


func banked_heroes() -> Array:
	var arr: Array = []
	if FileAccess.file_exists(HERO_ROSTER):
		var p = JSON.parse_string(FileAccess.get_file_as_string(HERO_ROSTER))
		if p is Array:
			arr = p
	# Migrate (once) the legacy single-file banked hero into the roster.
	if FileAccess.file_exists("user://forged_hero.json"):
		var d = JSON.parse_string(FileAccess.get_file_as_string("user://forged_hero.json"))
		if d is Dictionary and str(d.get("name", "")) != "":
			arr = _roster_upsert(arr, d)
			_write_roster(arr)
		DirAccess.remove_absolute(ProjectSettings.globalize_path("user://forged_hero.json"))
	return arr


func bank_hero(d: Dictionary) -> void:
	if d.is_empty() or str(d.get("name", "")) == "":
		return
	# A banked legend needs a face of its own. The forge paints its preview into
	# the shared scratch key "heroprev", which the NEXT forging overwrites — so
	# pin a copy to this hero's own id, or the roster shows a stranger's face
	# (and blank cards, since the roster art key is "hero-<id>").
	var h := d.duplicate(true)
	# `null` is not `""`. A hero saved with an explicit null id read back as the
	# string "<null>" here, sailed past this guard, and became the art key
	# "hero-<null>". heroes.json on this machine has one (Quin).
	if h.get("id") == null or str(h["id"]).strip_edges() == "":
		h["id"] = str(h["name"]).validate_filename().to_lower()
	var own := "hero-" + str(h["id"]).validate_filename()
	# Prefer the hero's OWN pinned key, but only claim it if the copy really
	# happened — the previous code left `portrait_key` pointing at the source on
	# failure, which was honest, and then every reader ignored the field anyway
	# (see hero_portrait_key). If the copy fails we keep the working key rather
	# than a dangling one.
	# THE ONE PLACE "heroprev" MUST BE HONOURED, and it was the one place asking
	# a function that can never return it. `hero_portrait_key` refuses the shared
	# scratch key on purpose — a hero pinned to it wears the NEXT forging's face
	# — but banking is precisely the act of copying AWAY from it, so the source
	# lookup cannot be the reader lookup. A hero forged from the menu carries
	# portrait_key == "heroprev" (character_forge, menu_mode), so `src` came back
	# "", the copy never ran, portrait_key stayed "heroprev", and the roster card
	# asked the same refusing function and got "" for ever: a generic glyph on a
	# hero painted seconds earlier. Two of the four heroes in heroes.json here.
	var src := hero_portrait_key(h)
	if src == "":
		var raw := str(h.get("portrait_key", ""))
		if raw != "" and Art.has_art(raw):
			src = raw
	if src != "" and Art.copy(src, own):
		h["portrait_key"] = own
	elif src != "":
		h["portrait_key"] = src
	_write_roster(_roster_upsert(banked_heroes(), h))


func unbank_hero(hero_name: String) -> void:
	_write_roster(banked_heroes().filter(func(h): return str(h.get("name", "")).nocasecmp_to(hero_name) != 0))


func _roster_upsert(arr: Array, d: Dictionary) -> Array:
	var out: Array = arr.filter(func(h): return str(h.get("name", "")).nocasecmp_to(str(d.get("name", ""))) != 0)
	out.append(d)
	return out


func _write_roster(arr: Array) -> void:
	var f := FileAccess.open(HERO_ROSTER, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(arr))
		f.close()


func cid() -> String:
	return str(character.get("id", ""))


func world_id() -> String:
	return str(character.get("world_id", ""))


## The campaign's narration language (default English) — the language guard
## keeps the GM inside it. Settable via world.rules.language at the Forge.
func language() -> String:
	var l := str(rule("language", "English"))
	return l if l != "" else "English"


## One number, many names: gold, credits, doubloons, cogs… from the World WorldSkin.
func currency() -> String:
	return str(WorldSkin.skin_for_id(world_id()).get("currency", "gold"))


## DM adventures carry the game systems; everything else is pure conversation.
func is_dm() -> bool:
	return cid().begins_with("dm-")


## The save, from disk. There is nowhere else it could be.
func hydrate() -> void:
	state = _read_local(cid())


# ── The Adventure Index (_global.adventures) ────────────────────────────────
## Playtest #1 RCA: "Continue" matched the last-played id against a list of
## PRESET TEMPLATES rather than the player's own adventures, so any tale forged
## on a custom world could never match and Continue went dead. Every byte of
## state was safe on disk. The save was never lost; the INDEX never existed.
##
## This is that index: one record per adventure the player has actually opened,
## newest first, so the Hall can offer Continue AND a real list of tales.
## Records are small and self-describing — no second fetch to caption them.
const ADVENTURES := "adventures"

var _index_cache: Array = []


func adventures() -> Array:
	return _index_cache


## Read the index (once per Hall visit). Newest first.
## The Hall's shelf. This index is the single most load-bearing record in the
## game — it is what CONTINUE is built from. Index and shelf follow the same
## drawer as the saves.
func _index_path() -> String:
	return save_dir() + "/adventures.json"


func load_index() -> Array:
	var arr = null
	if FileAccess.file_exists(_index_path()):
		arr = JSON.parse_string(FileAccess.get_file_as_string(_index_path()))
	if not (arr is Array):
		arr = []
	_index_cache = arr if arr is Array else []
	_index_cache.sort_custom(func(a, b): return int(a.get("updated_at", 0)) > int(b.get("updated_at", 0)))
	return _index_cache


func _save_index() -> void:
	_write_json(_index_path(), _index_cache)


## Upsert this adventure's record and stamp it. Called when a tale opens and at
## every milestone worth resuming from — so "the latest valid autosave" is a
## thing the Hall can actually name.
func remember_adventure(extra := {}) -> void:
	if cid() == "" or not is_dm():
		return
	var s := sheet()
	var c := clock()
	var rec := {
		"id": cid(),
		"name": str(character.get("name", "")),
		"world_id": world_id(),
		"hero": str(s.get("name", "")),
		"level": int(s.get("level", 1)),
		"day": int(c.get("day", 1)),
		"done": bool(c.get("done", false)),
		"updated_at": int(Time.get_unix_time_from_system()),
	}
	for k in extra:
		rec[k] = extra[k]
	var out: Array = []
	for a in _index_cache:
		if a is Dictionary and str(a.get("id", "")) != cid():
			out.append(a)
	out.push_front(rec)
	_index_cache = out
	_save_index()


## ── Persistence: a file, on this machine ────────────────────────────────────
##
## The harness plays `dm-embervale-freeroam` — a REAL adventure id, because it is
## meant to exercise the shipped scenes. The first headless run overwrote a live
## save, replacing Drao at day 6 with the harness's Testwyn.
##
## So test runs get their own drawer. The alternative — teaching every harness to
## use fake ids — is a rule someone has to keep remembering, and this is one they
## cannot forget.
const SAVE_DIR := "user://saves"
const TEST_SAVE_DIR := "user://saves_test"


## GT-2: `test_mode` alone missed every probe that drives the REAL model, since
## those cannot turn it on — town_probe rewrote saves/dm-probe.json on every run,
## and nine probe ids had piled up among the player's saves. Any scene or script
## launched from res://tests/ is a harness, whatever mode it runs in.
static func is_harness(args: PackedStringArray) -> bool:
	return Array(args).any(func(a): return str(a).begins_with("res://tests/"))


var _harness := is_harness(OS.get_cmdline_args())


func save_dir() -> String:
	return TEST_SAVE_DIR if Api.test_mode or _harness else SAVE_DIR


## A harness must start from nothing. Saves persisting between runs is how three
## checks began failing the moment persistence became real: the canned seed was
## being overwritten by whatever the PREVIOUS run left behind, so the run under
## test was never the run that was set up. Called by the harnesses at boot.
func reset_test_saves() -> void:
	if not Api.test_mode:
		push_warning("reset_test_saves refused: not in test_mode")
		return
	var d := DirAccess.open(TEST_SAVE_DIR)
	if d != null:
		for f in d.get_files():
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE_DIR + "/" + f))
	_index_cache = []
	_global_cache = null
	state = {}


func _save_path(for_cid: String) -> String:
	return "%s/%s.json" % [save_dir(), for_cid.validate_filename()]


func save_kind(kind: String, value) -> void:
	state[kind] = value
	_flush()


## Write, then rename — killed mid-save, a truncated JSON would replace a good
## save with an unreadable one. Under a temp name it simply isn't there yet.
func _flush() -> void:
	if cid() == "":
		return
	_write_json(_save_path(cid()), state)


## ── The shared shelf (`_global`) ─────────────────────────────────────────────
## Custom worlds, GMs and personas are not owned by any one adventure, so they
## live here. One store, one door — ten screens each reading and writing their
## own copy is exactly how a shared record drifts out of step, with no single
## place that knows what was written.
func _global_path() -> String:
	return save_dir() + "/_global.json"

var _global_cache = null


func global_all() -> Dictionary:
	if _global_cache is Dictionary:
		return _global_cache
	var parsed = null
	if FileAccess.file_exists(_global_path()):
		parsed = JSON.parse_string(FileAccess.get_file_as_string(_global_path()))
	_global_cache = parsed if parsed is Dictionary else {}
	return _global_cache


func global_get(key: String, default_value = []) -> Variant:
	var v = global_all().get(key)
	return v if v != null else default_value


func global_set(key: String, value) -> void:
	var g := global_all()
	g[key] = value
	_global_cache = g
	_write_json(_global_path(), g)


## ── Teaching once ────────────────────────────────────────────────────────────
## True the FIRST time a beat happens to this player, false ever after.
##
## Global, not per-campaign, and that is the whole design: the thing being taught
## is how Mythforge works, which you learn once. Storing it on the save would
## re-teach the d20 bar at the top of every new adventure, which is how a
## tutorial turns into nagging.
##
## The forge ritual already teaches hero-making. What nothing taught was the
## moment the narrator first asks for a roll — see `Game._coach`.
func coach_once(key: String) -> bool:
	var seen: Array = global_get("coached", [])
	if not (seen is Array) or seen.has(key):
		return false
	seen.append(key)
	global_set("coached", seen)
	return true


## Settings' "show the first-time hints again" — the second person to play on one
## machine is not the same player as the first.
func coach_reset() -> void:
	global_set("coached", [])


## Another adventure's whole save, for captioning the Chronicles shelf.
func state_for(adv_id: String) -> Dictionary:
	return state if adv_id == cid() and not state.is_empty() else _read_local(adv_id)


## Start this tale over. The old code PUT null into ten kinds one at a time and
## hoped; a save is one file, so deleting it is the whole operation — and it
## cannot half-succeed the way ten round trips could.
func wipe_adventure(adv_id: String) -> void:
	if adv_id == "":
		return
	var path := _save_path(adv_id)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	# Campaign memory lives in its own file (Stage 3, LocalMemory), so deleting
	# the save alone would leave the beats behind — and a new adventure reusing
	# the id would inherit a stranger's history as canon.
	LocalMemory.wipe(adv_id)
	if adv_id == cid():
		state = {}


## Read one kind out of ANOTHER adventure's save, without loading it as the
## current one — the forges look at a tale's prior `world` before rewriting it.
func kind_for(adv_id: String, kind: String) -> Variant:
	if adv_id == cid() and state.has(kind):
		return state[kind]
	return _read_local(adv_id).get(kind)


## Write one kind into ANOTHER adventure's save — the forges set up a tale's
## `gm` and `world` before it is ever opened.
func set_kind_for(adv_id: String, kind: String, value) -> void:
	if adv_id == "":
		return
	var blob := _read_local(adv_id)
	blob[kind] = value
	_write_json(_save_path(adv_id), blob)
	if adv_id == cid():
		state[kind] = value


func _write_json(path: String, value) -> void:
	DirAccess.make_dir_recursive_absolute(save_dir())
	var tmp := path + ".part"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("GameState: cannot write %s" % path)
		return
	f.store_string(JSON.stringify(value))
	f.close()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp),
		ProjectSettings.globalize_path(path))


## Is there a save on this machine for this adventure? The save is a file; ask
## the file — never some other system's opinion about whether it should exist.
func has_save(for_cid: String) -> bool:
	return FileAccess.file_exists(_save_path(for_cid))


func _read_local(for_cid: String) -> Dictionary:
	var path := _save_path(for_cid)
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func _merged(kind: String, defaults: Dictionary) -> Dictionary:
	var d := defaults.duplicate(true)
	var stored = state.get(kind)
	if stored is Dictionary:
		d.merge(stored, true)
	return d


## Build a level-1 sheet from the forge's answers. PURE — it reads the rules
## tables and returns a Dictionary, touching no saved state and no screen, so
## `self_check` can assert character creation directly instead of hoping a
## playthrough happens to cover it.
##
## Moved out of `game.gd._create_hero` on 2026-08-14. It landed HERE rather
## than in `Rules` on purpose: GameState owns DEFAULT_SHEET, and Rules reaching
## into GameState is the upward dependency EngineLayers already wants unwound.
## Calling Rules from here is the sanctioned direction.
func new_hero_sheet(nm: String, race: String, cls: String, rolled: Array[int],
		background := "", extra := {}) -> Dictionary:
	var preset: Dictionary = Rules.tables.get("class_presets", {}).get(cls, {"hitDie": 8})
	var heritage: Dictionary = Rules.tables.get("heritages", {}).get(race, {})
	# ONE source for "where does the class want its best score" (PY-9). This built
	# its own priority list and the forge displayed the roll against the canonical
	# STR..CHA order, so the Nature page showed a Warlock 15 STR and 9 CHA while
	# the sheet it would actually commit put the 15 on CHA. The numbers were never
	# wrong; the screen the player rerolls from was. Both ends ask Rules now.
	var prio: Array = Rules.ability_priority(cls)
	var abilities := {}
	if extra.get("assign") is Dictionary and not extra["assign"].is_empty():
		for a2 in Rules.ABILITIES:
			abilities[a2] = int(extra["assign"].get(a2, 10))
	else:
		for i in 6:
			abilities[prio[i]] = rolled[i] if i < rolled.size() else 10
	for a in heritage.get("abil", {}):
		abilities[a] = int(abilities.get(a, 10)) + int(heritage["abil"][a])
	var s: Dictionary = GameState.DEFAULT_SHEET.duplicate(true)
	s["name"] = nm
	s["race"] = race
	s["cls"] = cls
	# The body the player shaped at the anvil. It sits on the sheet beside race
	# because it is the same KIND of fact — what this hero IS, not what they
	# carry — and every renderer reads it through Rules.hero_body.
	s["sex"] = str(extra.get("sex", "male"))
	s["build"] = extra.get("build") if extra.get("build") is Dictionary else Rules.default_build()
	s["abilities"] = abilities
	s["hitDie"] = int(preset.get("hitDie", 8))
	s["hpMax"] = int(preset.get("hitDie", 8)) + Rules.ability_mod(int(abilities.get("CON", 10)))
	s["hp"] = s["hpMax"]
	s["gold"] = 10 + randi_range(1, 20)
	s["profSaves"] = preset.get("saves", [])
	var bgd: Dictionary = Rules.tables.get("backgrounds", {}).get(background, {})
	s["background"] = background
	# Preset + heritage + background can grant the same skill — dedup or the
	# sheet reads "insight, religion, insight, religion".
	var skills: Array = []
	for sk in preset.get("skills", []) + heritage.get("skills", []) + bgd.get("skills", []):
		if not skills.has(sk):
			skills.append(sk)
	s["profSkills"] = skills
	# CLASS features, not heritage traits. `features` is rendered on the sheet
	# under "Class Features" and is what GameState.feature_action_key() matches to
	# put a usable action on the HUD — so writing heritage traits here gave a
	# level-1 Fighter no Second Wind, a Barbarian no Rage, and a "Class Features"
	# list that was actually their heritage, repeated again on the Story page.
	# Heritage traits are not lost: the Story page reads them from the heritage
	# table, which is where they live (PS-1).
	s["features"] = Rules.class_features_upto(cls, int(s.get("level", 1)))
	# The player's own class/background story — the GM reinterprets it inside
	# whatever world this hero was dropped into (adventure_forge / world card).
	var story := {}
	if str(extra.get("cls_story", "")) != "":
		story["class"] = str(extra["cls_story"])
	if str(extra.get("bg_story", "")) != "":
		story["background"] = str(extra["bg_story"])
	if not story.is_empty():
		s["story"] = story
	# THE LOOK GOES ON THE SHEET. It used to be handed to the first portrait
	# commission and dropped, so nothing downstream could ask what this hero looks
	# like — the paper doll invented its own person. Persisted here, one identity
	# serves every render, in this adventure and any later one (Art.hero_look).
	s["look"] = str(extra.get("appearance", "")).strip_edges()
	var brush := str(extra.get("style", "")).strip_edges()
	s["brush"] = brush if brush != "" else "painted"
	if bool(preset.get("caster", false)):
		s["mana"] = Rules.mana_max(s)
		var seed: Array = Rules.tables.get("class_spells", {}).get(cls, [])
		s["spells"] = []
		for sp in seed:
			if sp is Array and sp.size() >= 2 and int(sp[1]) <= 1:
				s["spells"].append({"name": str(sp[0]), "level": int(sp[1])})
	return s


# ── Sheet ───────────────────────────────────────────────────────────────────
func sheet() -> Dictionary:
	var s := _merged("sheet", DEFAULT_SHEET)
	for k in DEFAULT_SHEET["abilities"]:
		if not s["abilities"].has(k):
			s["abilities"][k] = 10
	if not s.has("mana"):
		s["mana"] = Rules.mana_from_slots(s)
		s["features"] = s.get("features", []).map(func(f): return str(f).replace("slots return", "spell power returns").replace("regain slots", "regain spell power"))
	s.erase("slots")
	if str(s.get("subclass", "")) == "Life Domain" and not s.get("features", []).has("Preserve Life"):   # chosen before it did anything
		s["features"] = s.get("features", []) + ["Preserve Life"]
	if not s.has("stamina"):   # a save from before it opens rested
		s["stamina"] = Rules.stamina_max(s)
		s["features"] = s.get("features", []).map(func(f): return str(f).replace("level HP, once per rest", "level HP, for stamina").replace("extra action, once per rest", "extra action, for stamina").replace("on STR — 2/rest", "on STR, for stamina"))
	return s


## What this world calls the power its spells cost.
func mana_word() -> String:
	return _world_word("slots", "mana")


func stamina_word() -> String:
	return _world_word("stamina", "stamina")


func _world_word(key: String, plain: String) -> String:
	var word := str(reskin(world_id()).get(key, "")).strip_edges()
	return word if word != "" else plain


## A world's own words: {flavor, slots, stamina, names{class → title}}, or {}. Only words:
## every rule still goes by the plain class on the sheet.
func reskin(wid: String) -> Dictionary:
	for w in global_get("cworlds"):
		if w is Dictionary and str(w.get("id", "")) == wid and w.get("reskins") is Dictionary:
			return w["reskins"]
	return Rules.tables.get("class_reskins", {}).get(wid, {})


## "Chrome Ascetic", where a monk is called that; "Monk" where nobody says otherwise.
## `both` for where somebody has to choose: "Chrome Ascetic (Monk)".
func class_title(cls: String, both := false, wid := world_id()) -> String:
	var names = reskin(wid).get("names")
	var made := str(names.get(cls, "")).strip_edges() if names is Dictionary else ""
	if made == "" or made == cls:
		return cls
	return "%s (%s)" % [made, cls] if both else made


## Pay for an effort. → false, and nothing taken, when there is too little left.
func spend_stamina(what: String) -> bool:
	var s := sheet()
	var cost: int = Rules.STAMINA_COST[what]
	if int(s["stamina"]) < cost:
		return false
	s["stamina"] = int(s["stamina"]) - cost
	set_sheet(s)
	return true


func set_sheet(s: Dictionary) -> void:
	if on_loan():
		s["hp"] = mini(int(s.get("hp", 0)), ceili(int(s.get("hpMax", 1)) / 2.0))      # half a life is all you have
	save_kind("sheet", s)


## delta < 0 = damage, > 0 = healing. Returns the saved sheet.
func apply_hp(delta: int) -> Dictionary:
	var s := sheet()
	if delta < 0:      # a ward, or a beast's hide, is hurt before you are
		for cd in s.get("conditions", []):
			if cd is Dictionary and cd.has("soak"):
				var eaten := mini(int(cd["soak"]), -delta)
				cd["soak"] = int(cd["soak"]) - eaten
				cd["name"] = "%s (%d left)" % [str(cd["name"]).get_slice(" (", 0), int(cd["soak"])]
				delta += eaten
		s["conditions"] = s.get("conditions", []).filter(func(cd): return not (cd is Dictionary and cd.has("soak") and int(cd["soak"]) <= 0))
	var was := int(s["hp"])
	s["hp"] = clampi(was + delta, 0, int(s["hpMax"]))
	if was > 0 and int(s["hp"]) == 0 and has_trait("Relentless Endurance") and not s.get("featUses", {}).has("Relentless"):
		s["hp"] = 1
		s["featUses"] = s.get("featUses", {}).merged({"Relentless": 1})
	set_sheet(s)
	return s


## A class feature or a gift of blood, by how its line begins.
func has_trait(prefix: String) -> bool:
	var s := sheet()
	return (s.get("features", []) + Rules.heritage(str(s.get("race", ""))).get("traits", [])).any(func(f): return str(f).begins_with(prefix))


func _under(what: String) -> bool:
	return sheet().get("conditions", []).any(func(cd): return Combat._cond_name(cd).begins_with(what))


func raging() -> bool:
	return _under("raging")


func in_form() -> bool:
	return _under("wild shape")


## Damage that something else will take before you do.
func soaking() -> int:
	var n := 0
	for cd in sheet().get("conditions", []):
		n += int(cd.get("soak", 0)) if cd is Dictionary else 0
	return n


func add_gold(delta: int) -> int:
	var s := sheet()
	s["gold"] = maxi(0, roundi(int(s.get("gold", 0)) + delta))
	set_sheet(s)
	purse_changed.emit(int(s["gold"]))
	return s["gold"]


func learn_spell(nm: String) -> bool:
	var known := Rules.spell_named(nm)
	if known.is_empty():
		return false
	var s := sheet()
	for sp in s.get("spells", []):
		if str(sp.get("name", "")).nocasecmp_to(nm) == 0:
			return false
	s["spells"].append({"name": str(known.get("name", nm)), "level": int(known.get("level", 1))})
	set_sheet(s)
	return true


func grant_inspiration() -> bool:
	var s := sheet()
	if bool(s.get("inspiration", false)):
		return false
	s["inspiration"] = true
	set_sheet(s)
	return true


func spend_inspiration() -> bool:
	var s := sheet()
	if not bool(s.get("inspiration", false)):
		return false
	s["inspiration"] = false
	set_sheet(s)
	return true


# ── Inventory ───────────────────────────────────────────────────────────────
func inv() -> Dictionary:
	return _merged("inv", {"slots": 24, "items": [], "equipped": {}})


func add_item(nm: String, rarity := "common", qty := 1) -> void:
	var v := inv()
	for it in v["items"]:
		if str(it.get("name", "")).nocasecmp_to(nm) == 0:
			it["qty"] = int(it.get("qty", 1)) + qty
			save_kind("inv", v)
			return
	v["items"].append(Rules.mk_item(nm, rarity, qty))
	save_kind("inv", v)


## Add a compiled World Compiler catalogue item — keeps its material-true icon
## (`art`), rarity glow and form/material identity, on top of the combat stats
## the rules derive from its name. This is how world-true loot enters the pack.
func add_catalogue_item(rec: Dictionary, qty := 1) -> void:
	if rec.is_empty():
		return
	var v := inv()
	var it: Dictionary = Rules.mk_item(str(rec.get("name", "")), str(rec.get("rarity", "common")), qty)
	for k in ["art", "glow", "form", "material", "value", "kind", "catalogue_id"]:
		if rec.has(k):
			it[k] = rec[k]
	# The catalogue's kind is authoritative over the name-sniffed type.
	if rec.has("kind") and str(rec["kind"]) in ["weapon", "armor"]:
		it["type"] = str(rec["kind"]) if str(rec["kind"]) == "weapon" else it.get("type", "armor")
	v["items"].append(it)
	save_kind("inv", v)


## Crafting v2 — typed components, consumed on craft. Recipes live in
## tables.json; the GM seeds components through ordinary [[loot]] tags.
func recipe_ready(r: Dictionary) -> bool:
	for comp in r.get("components", []):
		var found := false
		for it in inv().get("items", []):
			if str(it.get("name", "")).nocasecmp_to(str(comp)) == 0 and int(it.get("qty", 1)) > 0:
				found = true
				break
		if not found:
			return false
	return true


func craft(recipe_name: String) -> String:
	for r in Rules.tables.get("recipes", []):
		if not (r is Dictionary) or str(r.get("name", "")).nocasecmp_to(recipe_name) != 0:
			continue
		if not recipe_ready(r):
			return ""
		var v := inv()
		for comp in r["components"]:
			for it in v["items"]:
				if str(it.get("name", "")).nocasecmp_to(str(comp)) == 0:
					it["qty"] = int(it.get("qty", 1)) - 1
					break
		v["items"] = v["items"].filter(func(it): return int(it.get("qty", 1)) > 0)
		save_kind("inv", v)
		add_item(str(r["name"]), str(r.get("rarity", "common")))
		return "*You craft a %s from %s.*" % [str(r["name"]), ", ".join(r["components"])]
	return ""


func item_by_id(id: String) -> Dictionary:
	for it in inv().get("items", []):
		if str(it.get("id", "")) == id:
			return it
	return {}


## Equip into its type slot (weapon/armor/shield); same id again unequips.
## → note text, or "" if the item can't be worn.
func toggle_equip(id: String) -> String:
	var v := inv()
	var it := {}
	for x in v["items"]:
		if str(x.get("id", "")) == id:
			it = x
			break
	if it.is_empty():
		return ""
	var typ := str(it.get("type", "gear"))
	if not typ in Rules.WEARABLE:
		return ""
	var eq: Dictionary = v.get("equipped", {})
	var slot := typ
	# Rings fill either finger; a worn ring toggles off from whichever it holds.
	if typ == "ring":
		if str(eq.get("ring1", "")) == id or str(eq.get("ring2", "")) == id:
			eq.erase("ring1" if str(eq.get("ring1", "")) == id else "ring2")
			v["equipped"] = eq
			save_kind("inv", v)
			return "You slip off the %s." % it["name"]
		slot = "ring1" if str(eq.get("ring1", "")) == "" else "ring2"
	# A second light weapon slips into the off-hand (two-weapon fighting).
	elif typ == "weapon" and str(eq.get("weapon", "")) != "" and str(eq.get("weapon", "")) != id:
		var light_re := RegEx.create_from_string("(?i)dagger|shortsword|handaxe|hatchet|scimitar|club|sickle|knife")
		if light_re.search(str(it.get("name", ""))) != null:
			slot = "offhand"
	if str(eq.get(slot, "")) == id:
		eq.erase(slot)
		v["equipped"] = eq
		save_kind("inv", v)
		return "You put away the %s." % it["name"]
	eq[slot] = id
	v["equipped"] = eq
	save_kind("inv", v)
	return "You ready the %s%s." % [it["name"],
		(" (%s, %+d to hit)" % [it.get("dmg", ""), int(it.get("atk", 0))]) if slot in ["weapon", "offhand"] and int(it.get("atk", 0)) > 0
		else (" (+%d AC)" % int(it.get("acBonus", 0))) if int(it.get("acBonus", 0)) > 0 else ""]


## Sell one of the item at half value. → note text.
func sell_item(id: String) -> String:
	var v := inv()
	for i in v["items"].size():
		var it: Dictionary = v["items"][i]
		if str(it.get("id", "")) == id:
			var price := Rules.sell_value(str(it.get("rarity", "common")))
			if int(it.get("qty", 1)) > 1:
				it["qty"] = int(it["qty"]) - 1
			else:
				var eq: Dictionary = v.get("equipped", {})
				for k in eq.keys():
					if str(eq[k]) == id:
						eq.erase(k)
				v["items"].remove_at(i)
			save_kind("inv", v)
			var total := add_gold(price)
			return "You sell the %s for %d gold — purse now %d." % [it["name"], price, total]
	return ""


## A table rule set at the Campaign Forge (world.rules) — engine-enforced:
## difficulty scales foes, permadeath archives the save, fog hides the map,
## companions gates recruiting, house feeds the envelope.
func rule(key: String, dflt = null):
	var w = state.get("world")
	if w is Dictionary and w.get("rules") is Dictionary:
		return w["rules"].get(key, dflt)
	return dflt


## Cast a known spell and pay for it, `stronger` circles above its own. → note, "✋ …"
## when there is not enough, or "" for a spell nobody taught you.
func cast_spell(nm: String, stronger := 0) -> String:
	var s := sheet()
	var known := {}
	for sp in s.get("spells", []):
		if str(sp.get("name", "")).nocasecmp_to(nm) == 0:
			known = sp
			break
	if known.is_empty():
		return ""
	if in_form():
		return "✋ *A beast has no words to cast with. Shed the shape first.*"
	var lv := int(known.get("level", 0))
	var cast_note := ""
	if lv > 0:
		var cost := Rules.mana_cost(lv + stronger)
		if int(s["mana"]) < cost:
			return "✋ *Not enough %s for %s: it costs %d and you have %d. A long rest restores it.*" % [mana_word(), nm, cost, int(s["mana"])]
		s["mana"] = int(s["mana"]) - cost
		set_sheet(s)
		cast_note = " (%d %s, %d/%d left)" % [cost, mana_word(), int(s["mana"]), Rules.mana_max(s)]
	var dc := Rules.spell_save_dc(s)
	var stat := (" Spell save DC %d, spell attack %+d." % [dc, Rules.spell_attack(s)]) if dc > 0 else ""
	return "*You cast **%s**%s.%s*" % [known.get("name", nm), cast_note, stat]


## Port of _awardXp: average hit-die HP per level, full heal, auto-features.
## → {note, leveled: bool}
func award_xp(amount: int, reason := "") -> Dictionary:
	if amount <= 0:
		return {"note": "", "leveled": false}
	var s := sheet()
	var before := int(s.get("level", 1))
	s["xp"] = int(s.get("xp", 0)) + amount
	var after := Rules.level_for_xp(int(s["xp"]))
	var note := "*Gained %d XP%s.*" % [amount, (" — " + reason) if reason != "" else ""]
	if after > before:
		# New levels land on the PRIMARY class by default; the level-up ceremony
		# may redirect them into another class (redirect_level) afterwards.
		var classes: Array = Rules.sheet_classes(s).duplicate(true)
		var primary: Dictionary = classes[0]
		var con := Rules.ability_mod(int(s["abilities"].get("CON", 10)))
		@warning_ignore("integer_division")
		var die_avg := Rules.class_hit_die(str(primary.get("cls", ""))) / 2 + 1
		for l in range(before, after):
			s["hpMax"] = int(s["hpMax"]) + maxi(1, die_avg + con)
		s["level"] = after
		primary["level"] = int(primary.get("level", 1)) + (after - before)
		s["classes"] = classes
		s["hp"] = s["hpMax"]
		# Auto-grant the primary's class features at its OWN class levels.
		var gained: Array[String] = []
		var feats_map: Dictionary = Rules.tables.get("class_features", {}).get(str(primary.get("cls", "")), {})
		var cl_after := int(primary["level"])
		for l in range(cl_after - (after - before) + 1, cl_after + 1):
			for f in feats_map.get(str(l), []):
				gained.append(str(f))
		if not gained.is_empty():
			var have: Array = s.get("features", [])
			have.append_array(gained)
			s["features"] = have
		s["mana"] = Rules.mana_max(s)   # by COMBINED caster level; half-casters count half
		s["stamina"] = Rules.stamina_max(s)
		note += "\n*LEVEL UP — you are now level %d! HP restored to %d.%s*" % [after, int(s["hpMax"]),
			(" New: " + ", ".join(gained)) if not gained.is_empty() else ""]
	set_sheet(s)
	if after > before:
		leveled_up.emit(before, after)
	return {"note": note, "leveled": after > before, "from": before, "to": after}


func inv_text() -> String:
	var v := inv()
	var items: Array = v.get("items", [])
	if items.is_empty():
		return ""
	var names: Array[String] = []
	for it in items:
		var q := int(it.get("qty", 1))
		names.append(str(it.get("name", "")) + (" ×%d" % q if q > 1 else ""))
	return "The player's pack holds: %s." % ", ".join(names)


func spell_text() -> String:
	var s := sheet()
	var spells: Array = s.get("spells", [])
	if spells.is_empty():
		return ""
	var known: Array[String] = []
	for sp in spells:
		known.append(str(sp.get("name", "")) + ((" (lvl %d)" % int(sp["level"])) if int(sp.get("level", 0)) > 0 else " (cantrip)"))
	var t := "The player knows these spells: %s." % ", ".join(known)
	var looks := str(reskin(world_id()).get("flavor", ""))
	if looks != "":      # beside the spells, not only in the world's page: far from them it was read past
		t += " Those are only their names in the rules. Show each one the way this world does it: %s" % looks
	if Rules.mana_max(s) > 0:
		t += " They have %d of %d %s left. Don't let them cast a spell that costs more than that: %s." % [int(s["mana"]), Rules.mana_max(s), mana_word(),
			", ".join(range(1, Rules.top_circle(s) + 1).map(func(l): return "level %d costs %d" % [l, Rules.mana_cost(l)]))]
	return t


## A lasting world fact the player discovered — inscribed into the Lore Book
## (M-C). Deduped by title. → true if newly added.
func add_lore(category: String, title: String, note: String) -> bool:
	if title == "":
		return false
	var lore = state.get("lore")
	var entries: Array = lore.get("entries", []) if lore is Dictionary else []
	for e in entries:
		if e is Dictionary and str(e.get("title", "")).nocasecmp_to(title) == 0:
			return false
	entries.append({"category": category if category != "" else "Discoveries",
		"title": title, "note": note, "day": int(clock().get("day", 1))})
	save_kind("lore", {"entries": entries})
	return true


# ── The Cast: structured Character Resources (A4) ────────────────────────────
## Data-driven NPCs the GM inscribes via [[npc]]/[[relate]] — identity, goal,
## fear, faction, secret, feeling, and a relationship bond — persisted in the
## `cast` kind and fed to the Director as structured context, not a prose blob.
func cast() -> Dictionary:
	var c = state.get("cast")
	return c if c is Dictionary else {}


func record_npc(fields: Dictionary) -> void:
	var nm := str(fields.get("name", "")).strip_edges()
	if nm == "":
		return
	var c := cast()
	var e: Dictionary = c.get(nm, {})
	for k in ["role", "goal", "fear", "faction", "secret", "feeling", "voice"]:
		if str(fields.get(k, "")).strip_edges() != "":
			e[k] = str(fields[k]).strip_edges()
	c[nm] = e
	save_kind("cast", c)


## Shift a relationship bond (−5..+5) and remember why.
func relate(npc_name: String, delta: int, note := "") -> void:
	var nm := npc_name.strip_edges()
	if nm == "":
		return
	var c := cast()
	var e: Dictionary = c.get(nm, {})
	e["bond"] = clampi(int(e.get("bond", 0)) + delta, -5, 5)
	if note.strip_edges() != "":
		var notes: Array = e.get("notes", [])
		notes.append(note.strip_edges())
		e["notes"] = notes.slice(-4)
	c[nm] = e
	save_kind("cast", c)


## The cast as structured context for the envelope — canon the GM must honor.
func cast_summary() -> String:
	var c := cast()
	if c.is_empty():
		return ""
	var parts: Array[String] = []
	for nm in c:
		var e: Dictionary = c[nm]
		var bits: Array[String] = [str(nm)]
		if str(e.get("role", "")) != "":
			bits.append(str(e["role"]))
		if str(e.get("faction", "")) != "":
			bits.append("of " + str(e["faction"]))
		if str(e.get("goal", "")) != "":
			bits.append("wants " + str(e["goal"]))
		if str(e.get("fear", "")) != "":
			bits.append("fears " + str(e["fear"]))
		if str(e.get("feeling", "")) != "":
			bits.append("feels %s toward the player" % str(e["feeling"]))
		if str(e.get("voice", "")) != "":
			bits.append("speaks in a %s voice — keep their dialogue in it" % str(e["voice"]))
		if int(e.get("bond", 0)) != 0:
			bits.append("relationship %+d" % int(e["bond"]))
		if str(e.get("secret", "")) != "":
			bits.append("(secret, not yet known to the player: %s)" % str(e["secret"]))
		parts.append(" — ".join(bits))
	return "The cast you know (their goals, fears, feelings, and secrets are CANON — keep them consistent): %s." % "; ".join(parts)


## Infer a companion's class/AC/durability from the GM-supplied role, so a
## "temple healer" isn't statted as a plate-clad Fighter. Keyword → kit.
func infer_companion_kit(role: String) -> Dictionary:
	var r := role.to_lower()
	for kit in [
		["heal|cleric|priest|medic|acolyte", "Cleric", 15, 2],
		["mage|wizard|sorc|arcane|warlock|witch", "Wizard", 12, 1],
		["rogue|thief|scout|assassin|spy|burglar", "Rogue", 14, 1],
		["rang|arch|hunt|bowman|marksman", "Ranger", 14, 2],
		["bard|song|minstrel|skald", "Bard", 13, 2],
		["paladin|knight|guard|templar|sentinel", "Paladin", 16, 3],
		["barb|berserk|raider|reaver", "Barbarian", 13, 3],
		["monk|martial", "Monk", 14, 2],
		["druid|shaman|warden", "Druid", 13, 2]]:
		if RegEx.create_from_string("(?i)%s" % kit[0]).search(r) != null:
			return {"cls": kit[1], "ac": int(kit[2]), "hpb": int(kit[3])}
	return {"cls": "Fighter", "ac": 14, "hpb": 2}


## The multiclass turn: move the level just gained from the primary class into
## another class. Called by the level-up ceremony after award_xp applied the
## default — deterministic engine math; the ceremony only asks. Returns a note
## for the chat, or "" if the prerequisites refuse it.
func redirect_level(to_cls: String) -> String:
	var s := sheet()
	if not Rules.can_multiclass_into(s, to_cls):
		return ""
	var classes: Array = Rules.sheet_classes(s).duplicate(true)
	var primary: Dictionary = classes[0]
	if int(primary.get("level", 1)) <= 1 or str(primary.get("cls", "")) == to_cls:
		return ""
	var from_cls := str(primary.get("cls", ""))
	# Strip the features the default grant just added at the primary's top level.
	var lost_lv := int(primary["level"])
	var have: Array = s.get("features", [])
	for f in Rules.tables.get("class_features", {}).get(from_cls, {}).get(str(lost_lv), []):
		have.erase(str(f))
	primary["level"] = lost_lv - 1
	# Find or begin the new class, and grant its features at ITS new level.
	var entry: Dictionary = {}
	for c in classes:
		if str(c.get("cls", "")) == to_cls:
			entry = c
	if entry.is_empty():
		entry = {"cls": to_cls, "level": 0, "subclass": ""}
		classes.append(entry)
	entry["level"] = int(entry.get("level", 0)) + 1
	for f in Rules.tables.get("class_features", {}).get(to_cls, {}).get(str(int(entry["level"])), []):
		have.append(str(f))
	s["features"] = have
	s["classes"] = classes
	# HP: swap the die averages between the class that lost and the one that gained.
	@warning_ignore("integer_division")
	var delta := (Rules.class_hit_die(to_cls) / 2 + 1) - (Rules.class_hit_die(from_cls) / 2 + 1)
	s["hpMax"] = maxi(1, int(s["hpMax"]) + delta)
	s["hp"] = s["hpMax"]  # the level-up full heal still stands
	s["mana"] = Rules.mana_max(s)
	s["stamina"] = Rules.stamina_max(s)
	set_sheet(s)
	return "*The road forks — you take a level of %s (%s).*" % [class_title(to_cls), Rules.class_label(s)]


## An NPC joins the party (port of _toggleCompanion's recruit half).
func add_companion(nm: String, role := "") -> String:
	var s := sheet()
	var comps: Array = s.get("companions", [])
	for c in comps:
		if str(c.get("name", "")).nocasecmp_to(nm) == 0:
			return ""
	if _fallen_key(nm) != "":
		return ""      # the narrator cannot talk the dead back into the party
	var level := int(s.get("level", 1))
	var kit := infer_companion_kit(role)
	var hp_max := 8 + int(kit["hpb"]) * level
	comps.append({"name": nm, "role": role, "cls": str(kit["cls"]), "level": level,
		"ac": int(kit["ac"]), "hpMax": hp_max, "hp": hp_max})
	s["companions"] = comps
	set_sheet(s)
	return "*%s joins your party — a level %d %s!*" % [nm, level, class_title(str(kit["cls"])).to_lower()]


# ── Class feature actions (port of FEATURE_ACTIONS) ─────────────────────────
## Feature name (matched by prefix against sheet.features) → uses per rest, or
## nothing for one that is paid for in stamina (Rules.STAMINA_COST).
const FEATURE_ACTIONS := {
	"Second Wind": {},
	"Rage": {},
	"Action Surge": {},
	"Combat Maneuver": {},
	"Arcane Ward": {"rest": "long", "uses": 1},
	"Cutting Words": {"rest": "long", "uses": 3},
	"Lay on Hands": {"rest": "long", "uses": 3},
	"Bardic Inspiration": {"rest": "short", "uses": 3},
	"Channel Divinity": {"rest": "short", "uses": 1},
	"Wild Shape": {"rest": "short", "uses": 2},
	"Vow of Enmity": {"rest": "short", "uses": 1},
	"Sacred Weapon": {"rest": "short", "uses": 1},
	"Fey Presence": {"rest": "short", "uses": 1},
	"Tides of Chaos": {"rest": "long", "uses": 1},
	"Indomitable": {"rest": "long", "uses": 1},
	"Lucky": {"rest": "long", "uses": 3},
	"Preserve Life": {"uses": 1},      # paid for with a Channel Divinity
	"Misty Escape": {"rest": "short", "uses": 1},
}


## Asked for when a blow comes in (reaction_prompt.gd), never on your own turn.
const ANSWERS := ["Combat Maneuver", "Cutting Words", "Indomitable", "Misty Escape"]
## What the rest take of your turn in a fight.
const FEATURE_TURN := {"Second Wind": "bonus action", "Rage": "bonus action", "Arcane Ward": "bonus action", "Bardic Inspiration": "bonus action",
	"Vow of Enmity": "bonus action", "Sacred Weapon": "bonus action", "Fey Presence": "action", "Preserve Life": "action",
	"Lay on Hands": "action", "Channel Divinity": "action", "Wild Shape": "action"}


func feature_turn(key: String) -> String:
	return "bonus action" if key == "Wild Shape" and (in_form() or str(sheet().get("subclass", "")) == "Circle of the Moon") else str(FEATURE_TURN.get(key, ""))


## The action a sheet feature string maps to ("Rage (bonus damage…)") → "Rage".
func feature_action_key(feature: String) -> String:
	for k in FEATURE_ACTIONS:
		if feature.begins_with(k):
			return k
	return ""


func feature_uses_left(key: String) -> int:
	if key == "Preserve Life":
		return feature_uses_left("Channel Divinity")
	if Rules.STAMINA_COST.has(key):
		@warning_ignore("integer_division")
		return int(sheet()["stamina"]) / int(Rules.STAMINA_COST[key])
	var meta: Dictionary = FEATURE_ACTIONS.get(key, {})
	if meta.is_empty():
		return 0
	var left := int(meta["uses"]) + int(key == "Channel Divinity" and has_trait("Channel Divinity (2/rest)")) - int(sheet().get("featUses", {}).get(key, 0))
	return maxi(1, left) if key == "Wild Shape" and in_form() else left   # shedding it is always yours to do


## Why a feature cannot be used now, or "". One pool pays for several of these, so
## what keeps you from doing it four times in a breath is the turn, not a counter.
func feature_why(key: String) -> String:
	if feature_uses_left(key) <= 0:
		return "Not enough %s for %s: it costs %d and you have %d. An hour's rest restores it." % [stamina_word(), key, Rules.STAMINA_COST[key], int(sheet()["stamina"])] \
			if Rules.STAMINA_COST.has(key) else "%s is spent until you rest." % key
	if key in ANSWERS:
		return ""
	var s := sheet()
	if key == "Rage" and raging():
		return "You are already raging."
	if key == "Arcane Ward" and _under("arcane ward"):
		return "Your ward still stands."
	if not Combat.active():      # or an hour's rest would be worth several of them
		return "%s is for the thick of a fight." % key if key in ["Second Wind", "Action Surge", "Vow of Enmity", "Sacred Weapon", "Fey Presence", "Tides of Chaos", "Preserve Life"] else ""
	if str(Combat.current(Combat.data()).get("id", "")) != "pc" or int(s["hp"]) <= 0:
		return "It is not your turn."
	var b := Combat._budget(Combat.data())
	if key == "Tides of Chaos":
		return ""
	if key == "Action Surge":
		return "You can surge once a turn." if bool(b.get("surged", false)) else ""
	if bool(b.get("bonusUsed", false)) if feature_turn(key) == "bonus action" else int(b.get("attacksLeft", 0)) < int(b.get("attacksMax", 1)):
		return "Your %s is spent this turn." % feature_turn(key)
	if key == "Channel Divinity" and Combat.turnable().is_empty():
		return "There are no undead within 30 ft to turn."
	if key == "Preserve Life" and Combat._wanting().is_empty():
		return "Nobody within 30 ft is below half."
	if key == "Fey Presence" and Combat.near_foes().is_empty():
		return "Nobody is within 10 ft to see it."
	return "You are not hurt." if key in ["Second Wind", "Lay on Hands"] and int(s["hp"]) >= int(s["hpMax"]) else ""


## An Archfey warlock, from level 6, once a rest.
func misty() -> bool:
	return str(sheet().get("subclass", "")) == "The Archfey" and int(sheet().get("level", 1)) >= 6 and feature_uses_left("Misty Escape") > 0


func spend_use(key: String) -> void:
	var s := sheet()
	s["featUses"] = s.get("featUses", {}).merged({key: int(s.get("featUses", {}).get(key, 0)) + 1}, true)
	set_sheet(s)


## Pay for it and apply the effect. → in-fiction note for the GM, "" if it cannot be used.
func use_feature(key: String) -> String:
	if feature_why(key) != "":
		return ""
	var s := sheet()
	var shed := key == "Wild Shape" and in_form()
	if Rules.STAMINA_COST.has(key):
		s["stamina"] = int(s["stamina"]) - int(Rules.STAMINA_COST[key])
	elif not shed:
		var used: Dictionary = s.get("featUses", {})
		var purse := "Channel Divinity" if key == "Preserve Life" else key
		used[purse] = int(used.get(purse, 0)) + 1
		s["featUses"] = used
	if Combat.active() and FEATURE_TURN.has(key):
		var fight := Combat.data()
		if feature_turn(key) == "bonus action":
			Combat._budget(fight)["bonusUsed"] = true
		else:
			var b := Combat._budget(fight)
			b["attacksLeft"] = maxi(0, int(b["attacksLeft"]) - int(b["attacksMax"]))
		Combat.save(fight)
	var note := ""
	match key:
		"Second Wind":
			var heal := randi_range(1, 10) + int(s.get("level", 1))
			s["hp"] = mini(int(s["hpMax"]), int(s.get("hp", 0)) + heal)
			note = "*Second Wind — you steady yourself and recover **%d HP** (now %d/%d).*" % [heal, int(s["hp"]), int(s["hpMax"])]
		"Rage":
			s["conditions"] = s.get("conditions", []) + [{"name": "raging (+2 melee damage, resist physical)", "rounds": 10}]
			note = "*You RAGE — advantage on Strength, resistance to physical damage, +2 melee damage while it lasts.*"
		"Action Surge":
			var c: Dictionary = Combat.data()
			if bool(c.get("active", false)):
				var mine := Combat._budget(c)      # makes this round's, if a surge is the first thing you do
				mine["surged"] = true
				mine["attacksLeft"] = int(mine["attacksLeft"]) + int(mine["attacksMax"])
				Combat.save(c)
			note = "*Action Surge — you push past your limits and act again this turn.*"
		"Combat Maneuver":
			note = "*A maneuver — trip, disarm, riposte, or feint for **+%d** to the effect. Tell the GM which maneuver.*" % randi_range(1, 8)
		"Arcane Ward":
			var ward := 2 * int(s.get("level", 1)) + maxi(0, Rules.ability_mod(int(s["abilities"].get("INT", 10))))
			s["conditions"] = s.get("conditions", []) + [{"name": "arcane ward (%d left)" % ward, "soak": ward, "rounds": 99}]
			note = "*A woven ward of abjuration surrounds you — it absorbs the next **%d** damage before your HP does.*" % ward
		"Cutting Words":
			note = "*Cutting Words — your mockery lands where armor doesn't: **−%d** from an enemy's attack, check, or damage roll.*" % randi_range(1, 8)
		"Lay on Hands":
			var lh := 3 * int(s.get("level", 1))
			s["hp"] = mini(int(s["hpMax"]), int(s.get("hp", 0)) + lh)
			note = "*Lay on Hands — divine warmth flows from your palms, restoring **%d HP** (now %d/%d).*" % [lh, int(s["hp"]), int(s["hpMax"])]
		"Bardic Inspiration":
			s["conditions"] = s.get("conditions", []) + [{"name": "bardic inspiration (+1d%d to your next attack)" % _bard_die(s), "bless": _bard_die(s), "rounds": 100}]
			note = "*Bardic Inspiration — a rousing word, and a **1d%d** on your next attack.*" % _bard_die(s)
		"Vow of Enmity":
			Combat.save(Combat.data().merged({"_vow": "?"}, true))
			note = "*Vow of Enmity — the next foe you strike at is the one: advantage on every attack against it until it falls.*"
		"Sacred Weapon":
			var shine := maxi(1, Rules.ability_mod(int(s["abilities"].get("CHA", 10))))
			s["conditions"] = s.get("conditions", []) + [{"name": "sacred weapon (+%d to hit)" % shine, "rounds": 10}]
			note = "*Sacred Weapon — your weapon burns with quiet light: **+%d** to hit for ten rounds.*" % shine
		"Fey Presence":
			note = Combat.fey_presence()
		"Preserve Life":
			note = Combat.preserve_life()
			s["hp"] = sheet()["hp"]
		"Tides of Chaos":
			Combat.save(Combat.data().merged({"_tides": true}, true))
			note = "*Tides of Chaos — luck bends your way: advantage on your next attack. Your next real spell will go strange.*"
		"Channel Divinity":
			note = Combat.turn_undead() if Combat.active() else "*Channel Divinity — you invoke your deity's power: turn undead, a sacred weapon, or your oath's channel. Tell the GM which.*"
		"Wild Shape":
			s["conditions"] = s.get("conditions", []).filter(func(cd): return not Combat._cond_name(cd).begins_with("wild shape"))
			if shed:
				note = "*You let the beast go and stand in your own skin again.*"
			else:
				var thp := (2 * int(s.get("level", 1)) + 5) * (2 if str(s.get("subclass", "")) == "Circle of the Moon" else 1)
				s["conditions"].append({"name": "wild shape (%d left)" % thp, "soak": thp, "rounds": 100})
				note = "*Wild Shape — your body flows into a wolf's: jaws, speed, and a hide that takes the first **%d** damage. No spells until you shed it.*" % thp
	set_sheet(s)
	if Combat.active():
		Combat.combatant("pc")["hp"] = s["hp"]
	return note


func _bard_die(s: Dictionary) -> int:
	var lv := int(s.get("level", 1))
	return 10 if lv >= 10 else (8 if lv >= 5 else 6)


func _recharge_features(rest_kind: String) -> void:
	var s := sheet()
	var used: Dictionary = s.get("featUses", {})
	for k in FEATURE_ACTIONS:
		if rest_kind == "long" or str(FEATURE_ACTIONS[k].get("rest", "")) == "short":
			used.erase(k)
	if rest_kind == "long":
		used.erase("Relentless")
	s["featUses"] = used
	set_sheet(s)


# ── Clock / weather (port of _advanceTime) ──────────────────────────────────
func clock() -> Dictionary:
	return _merged("clock", {"day": 1, "ti": 1, "at": 0})


## HOW THIS PLACE LOOKS RIGHT NOW — a coarse bucket of light and weather.
##
## CN-4: one backdrop plate held across four days, three weather states and four
## locations, because the scene key was the PLACE alone. The same tavern at dawn
## in clear light and at deep night in a storm shared one painting, so the world
## never visibly moved.
##
## Deliberately coarse. Seven times of day times six weathers would be 42
## paintings per location; three by three is nine, and in a real campaign far
## fewer. Cheap enough to be free, different enough to be seen.
func scene_mood() -> String:
	var c := clock()
	var ti := clampi(int(c.get("ti", 0)), 0, TIMES.size() - 1)
	var light := "day"
	if ti >= 6:
		light = "night"
	elif ti >= 4:
		light = "dusk"
	var wx := ""
	if c.get("wx") is Dictionary:
		wx = str(c["wx"].get("name", "")).to_lower()
	var sky := "clear"
	for wet in ["rain", "drizzle", "storm", "snow"]:
		if wx.find(wet) >= 0:
			sky = "wet"
	for dim in ["mist", "fog", "haze", "smog"]:
		if wx.find(dim) >= 0:
			sky = "misty"
	return "%s-%s" % [light, sky]


## The same mood, as words a painter can use.
func scene_mood_words() -> String:
	var m := scene_mood()
	var light := m.split("-")[0]
	var sky := m.split("-")[1]
	var lw := str({"day": "in full daylight", "dusk": "at dusk, the light going",
		"night": "deep in the night, lit only by what burns"}.get(light, "in daylight"))
	var sw := str({"clear": "under a clear sky", "wet": "in the rain, everything slick and running",
		"misty": "in thick mist that swallows the distance"}.get(sky, "under a clear sky"))
	return "%s, %s" % [lw, sw]


func advance_time(steps := 1) -> Dictionary:
	var mood_before := scene_mood()
	var c := clock()
	var prev_day := int(c.get("day", 1))
	c["ti"] = int(c.get("ti", 0)) + steps
	while int(c["ti"]) >= TIMES.size():
		c["ti"] = int(c["ti"]) - TIMES.size()
		c["day"] = int(c.get("day", 1)) + 1
	if not (c.get("wx") is Dictionary) or int(c["day"]) != prev_day:
		var list: Array = WEATHERS.get(world_id(), WEATHERS["_"])
		var w: Array = list[randi() % list.size()]
		c["wx"] = {"ico": w[0], "name": w[1]}
	save_kind("clock", c)
	# Only when the LOOK of the world actually changed. An hour passing inside one
	# afternoon is not worth a repaint; dusk falling, or rain starting, is.
	var mood_now := scene_mood()
	if mood_now != mood_before:
		mood_changed.emit(mood_now)
	if int(c.get("day", 1)) != prev_day:
		# A TOWN MOVES WHILE YOU ARE ELSEWHERE. This is the half of the clock that
		# was missing: it only ever advanced when the GM said so, which makes it a
		# counter the narrator keeps rather than a world that keeps going. The day
		# rollover already exists and already fires `world_tick`, so the trouble
		# creeps on the same heartbeat as everything else off-screen.
		_creep_troubles(prev_day)
		_creep_fallen()
		day_changed.emit(int(c["day"]),
			TIMES[clampi(int(c.get("ti", 0)), 0, TIMES.size() - 1)])
	# Timed sheet conditions wane as in-world time passes.
	var s := sheet()
	var conds: Array = s.get("conditions", [])
	if conds.any(func(x): return x is Dictionary and x.get("rounds") != null):
		var kept: Array = []
		for x in conds:
			if x is Dictionary and x.get("rounds") != null:
				x["rounds"] = int(x["rounds"]) - 1
				if int(x["rounds"]) > 0:
					kept.append(x)
			else:
				kept.append(x)
		s["conditions"] = kept
		set_sheet(s)
	return c


## WHERE THE PLAYER IS. One answer, because the rest instructions, the shop gate
## and the scene context all need it and each used to dig it out of `world`.
## The few words for the ground the player stands on, read from the story each turn.
func spot() -> String:
	return str(state["world"].get("spot", "")) if state.get("world") is Dictionary else ""


## Out of the last named place, on ground the chart has no name for.
func out_of_town() -> bool:
	return spot() != "" and bool(state["world"].get("away", false))


## Where you are, as the header and the narrator should hear it.
func whereabouts() -> String:
	if out_of_town():
		return spot().capitalize()
	var inn := tavern_of(here())
	return "%s, %s" % [inn, here()] if inn != "" and spot().begins_with(inn) else here()


## The party is at `place`, which the chart has. → did it move?
func arrive(place: String) -> bool:
	var world: Dictionary = state.get("world") if state.get("world") is Dictionary else {}
	if str(world.get("here", "")) == place and not world.get("away", false):
		return false
	world["here"] = place
	world.erase("spot")      # that was the last place's ground
	world.erase("away")
	var seen: Array = world.get("seen") if world.get("seen") is Array else []
	if not seen.has(place):
		seen.append(place)
	world["seen"] = seen
	save_kind("world", world)
	notice_troubles()
	return true


## PY-32: where the last exchange left the player. `place` is one on the chart, or
## anything else for "nowhere it names".
func stand(place: String, ground: String, told := "") -> void:
	var known: bool = places().any(func(l): return str(l.get("name", "")) == place)
	# It may not send you to a place the turn never named: out of a cave, it picked the market.
	if place != here() and told != "" and not told.containsn(place.trim_prefix("The ")) and not Array(place.to_lower().split(" ", false)).any(func(w): return w.length() >= 5 and told.containsn(w)):
		known = false
	ground = RegEx.create_from_string("(?i)^(?:the )?(?:ground|floor) (?:of|in) (?:the |an? )?").sub(ground.strip_edges(), "")
	# In town, "a tavern" is its tavern, also when the reading named the town or nothing.
	var inn := tavern_of(here())
	if inn != "" and not out_of_town() and (not known or place == here()) and RegEx.create_from_string("(?i)\\b(?:tavern|taproom|common room|inn)\\b").search(ground) != null:
		place = inn
		known = true
	var room: bool = known and place == inn      # AT-17: inside the town
	if known and not room:
		arrive(place)
	var world: Dictionary = state.get("world") if state.get("world") is Dictionary else {}
	world["spot"] = ((place + ", ") if room else "") + ground.strip_edges().left(60)
	world["away"] = not known
	save_kind("world", world)


func here() -> String:
	var world: Dictionary = state.get("world", {}) if state.get("world") is Dictionary else {}
	return str(world.get("here", ""))


## A clause pinning the GM to the place the player actually stands.
##
## CN-1: the player camped at the barrow-mound and woke in the mead-hall guest
## room, with no travel in between. The location IS in the envelope — but it sits
## near the top, and the rest instruction that arrives last said only "narrate
## the new morning and what's changed", which is an open invitation to move
## someone. Recency wins in a long context, so the pin has to travel WITH the
## instruction, not sit above it.
func here_pin() -> String:
	var h := whereabouts()
	if h == "":
		return " I am where the last scene left me; do not relocate me."
	return " I am at %s and I have not travelled — I wake exactly there. Do not move me to another place; if travel happens, it happens because I choose it." % h


# ── The world's geography: one store, one writer ────────────────────────────
## EVERY PLACE THIS WORLD HAS, authored or discovered, in one list.
##
## There were three answers to "what places exist" and they disagreed:
##   * `Rules.world_locations()` — the built-in gazetteer, which knows only the
##     six shipped worlds and returns [] for anything the player forged.
##   * `cworlds[].locations` — a forged world's places, carrying no x/y at all,
##     so every pin defaulted to (50,50) and stacked on the chart's centre.
##   * `state.world.places` — read by the minimap, written by NOTHING. The
##     comment there describes a save the old backend produced; on this build it
##     is always empty, so the minimap silently fell back to the gazetteer.
##
## This is the one answer. It merges the authored gazetteer with whatever the
## story has since created, gives every entry coordinates, and is the only thing
## any screen should ask.
func places() -> Array:
	var world: Dictionary = state.get("world", {}) if state.get("world") is Dictionary else {}
	var made: Array = world.get("places") if world.get("places") is Array else []
	var out: Array = []
	var seen_names := {}
	# Authored first, so a GM-created place can never shadow a shipped one.
	for l in _authored_places():
		if not (l is Dictionary):
			continue
		var nm := str(l.get("name", ""))
		if nm == "" or seen_names.has(nm.to_lower()):
			continue
		seen_names[nm.to_lower()] = true
		out.append(_with_position(l, world))
	for l in made:
		if not (l is Dictionary):
			continue
		var nm2 := str(l.get("name", ""))
		if nm2 == "" or seen_names.has(nm2.to_lower()):
			continue
		seen_names[nm2.to_lower()] = true
		out.append(_with_position(l, world))
	return out


## AT-17: ONE TAVERN PER TOWN. A world's own tavern (The Ember & Oak) stands beside
## its town (Hearthwood Market), and the town's map used to invent a second one. The
## tavern belongs to the nearest town in its region, and that town's map uses its
## name. Authored places only: one the GM charters later must not rename a tavern
## the player already knows.
func tavern_of(town: String) -> String:
	var world: Dictionary = state.get("world", {}) if state.get("world") is Dictionary else {}
	var all: Array = _authored_places().filter(func(l): return l is Dictionary and str(l.get("region", "")) != "") \
		.map(func(l): return _with_position(l, world))
	for t in all:
		if str(t.get("kind", "")) != "tavern":
			continue
		var towns: Array = all.filter(func(l): return LocalMap.TOWN_KINDS.has(str(l.get("kind", ""))) and l["region"] == t["region"])
		var far := func(l) -> float: return Vector2(float(l["x"]) - float(t["x"]), float(l["y"]) - float(t["y"])).length()
		towns.sort_custom(func(a, b): return far.call(a) < far.call(b))
		if not towns.is_empty() and str(towns[0]["name"]) == town:
			return str(t["name"])
	return ""


## The places the world SHIPPED with — gazetteer for a built-in, the forged
## record for a custom world.
func _authored_places() -> Array:
	var built := Rules.world_locations(world_id())
	if not built.is_empty():
		return built
	for w in global_get("cworlds", []):
		if w is Dictionary and str(w.get("id", "")) == world_id():
			return w.get("locations") if w.get("locations") is Array else []
	return []


## Give a place coordinates if it has none.
##
## A forged world's locations arrive with name/kind/lore/shop and nothing else,
## because the Worldsmith is never asked for x/y — correctly, since a model is
## bad at coordinates and a wrong one is invisible until the chart looks wrong.
## The engine places them instead: deterministically, from the name, on their
## region's ring.
func _with_position(l: Dictionary, world: Dictionary) -> Dictionary:
	if l.has("x") and l.has("y"):
		return l
	var out := l.duplicate(true)
	var reg := str(l.get("region", ""))
	var at := region_at(reg, world)
	# KIND AND WORLD, or the search has nothing to score with: `kind` is what
	# decides a tavern wants a coast and a ruin a drowned shoal, and `wid` is how
	# it reaches the ground at all. Omitting either silently falls back to the old
	# blind ring, which is the bug rather than a safe default.
	var pos := Rules.place_position(str(l.get("name", "")), str(l.get("scope", "local")),
		at, str(l.get("kind", "")), world_id())
	out["x"] = pos.x
	out["y"] = pos.y
	return out


## The regions this world is divided into — authored by the forge, extended by
## the GM at the frontier. Empty is legal: a world with no regions behaves as
## one unnamed region centred on the chart.
func regions() -> Array:
	var world: Dictionary = state.get("world", {}) if state.get("world") is Dictionary else {}
	var made: Array = world.get("regions") if world.get("regions") is Array else []
	# Authored first (shipped gazetteer, or the ones a forged world rode in
	# with), then whatever the story has since opened. Same order and the same
	# reason as places(): a GM-created region can never shadow an authored one.
	var rs: Array = []
	var seen := {}
	for src in [_authored_regions(), made]:
		for r in src:
			if not (r is Dictionary):
				continue
			var nm := str(r.get("name", ""))
			if nm == "" or seen.has(nm.to_lower()):
				continue
			seen[nm.to_lower()] = true
			rs.append(r)
	var out: Array = []
	for i in rs.size():
		var r = rs[i]
		if not (r is Dictionary) or str(r.get("name", "")) == "":
			continue
		var e: Dictionary = r.duplicate(true)
		if not (e.has("x") and e.has("y")):
			var p := Rules.region_position(str(e["name"]), i, rs.size(), world_id())
			e["x"] = p.x
			e["y"] = p.y
		out.append(e)
	return out


## The regions this world SHIPPED with — the hand-written set for a built-in,
## the Worldsmith's for a forged one.
func _authored_regions() -> Array:
	var built := Rules.world_regions(world_id())
	if not built.is_empty():
		return built
	for w in global_get("cworlds", []):
		if w is Dictionary and str(w.get("id", "")) == world_id():
			return w.get("regions") if w.get("regions") is Array else []
	return []


## Where a named region sits on the chart, or the chart's heart if it is unknown.
## `world` is accepted and ignored — callers had it to hand and passing it read
## naturally, but the answer must come from the merged region list either way.
func region_at(region_name: String, _world := {}) -> Vector2:
	if region_name == "":
		return Vector2(50, 50)
	# The MERGED list, not raw state — the shipped regions live in the gazetteer
	# and a forged world's rode in with it, so reading state alone found neither
	# and every authored region silently positioned at the chart's centre.
	var rs: Array = regions()
	for i in rs.size():
		var r = rs[i]
		if r is Dictionary and str(r.get("name", "")).nocasecmp_to(region_name) == 0:
			if r.has("x") and r.has("y"):
				return Vector2(float(r["x"]), float(r["y"]))
			return Rules.region_position(region_name, i, rs.size(), world_id())
	return Vector2(50, 50)


## How many places a region already holds — the density budget's numerator.
func region_place_count(region_name: String) -> int:
	var n := 0
	for p in places():
		if p is Dictionary and str(p.get("region", "")).nocasecmp_to(region_name) == 0:
			n += 1
	return n


## What a journey to this place costs in time steps.
##
## Measured from where the party stands, on the chart's own percent scale, and
## bucketed through the same scope rings the GM builds with — so the number the
## clock spends and the number the engine validates come from one table.
## ── Roads ────────────────────────────────────────────────────────────────────
## AT-2. The chart used to infer its roads: a spanning tree over known places,
## redrawn every frame. That is a picture of "these places are near each other",
## which cannot be blocked, cannot be dangerous, and cannot change when the story
## changes it. A named road can.
##
## Authored first, then the story's — same order and the same reason as places():
## a GM cannot overwrite a shipped road, only add to the map.
func _authored_roads() -> Array:
	var built := Rules.world_roads(world_id())
	if not built.is_empty():
		return built
	for w in global_get("cworlds", []):
		if w is Dictionary and str(w.get("id", "")) == world_id():
			return w.get("roads") if w.get("roads") is Array else []
	return []


## An unordered pair key: a road from A to B is the same road as B to A. Getting
## this wrong would let the GM block one direction and leave the other open,
## which is not a road, it is a turnstile.
func _road_key(a: String, b: String) -> String:
	var x := a.strip_edges().to_lower()
	var y := b.strip_edges().to_lower()
	return "%s%s" % [x, y] if x <= y else "%s%s" % [y, x]


func roads() -> Array:
	var world: Dictionary = state.get("world", {}) if state.get("world") is Dictionary else {}
	var made: Array = world.get("roads") if world.get("roads") is Array else []
	var out: Array = []
	var seen := {}
	for src in [_authored_roads(), made]:
		for r in src:
			if not (r is Dictionary):
				continue
			var a := str(r.get("from", "")).strip_edges()
			var b := str(r.get("to", "")).strip_edges()
			if a == "" or b == "" or a.nocasecmp_to(b) == 0:
				continue
			var k := _road_key(a, b)
			var st := str(r.get("state", Rules.ROAD_DEFAULT))
			if not Rules.ROAD.has(st):
				st = Rules.ROAD_DEFAULT
			# A later entry UPDATES an earlier one rather than being dropped —
			# that is how the story closes a shipped road for the winter.
			if seen.has(k):
				out[seen[k]]["state"] = st
				continue
			seen[k] = out.size()
			out.append({"from": a, "to": b, "state": st, "name": str(r.get("name", ""))})
	return out


## The road joining two places, or {} if the map never named one.
func road_between(a: String, b: String) -> Dictionary:
	if a == "" or b == "":
		return {}
	var k := _road_key(a, b)
	for r in roads():
		if _road_key(str(r["from"]), str(r["to"])) == k:
			return r
	return {}


## THE GM NAMES OR CHANGES A ROAD. Returns "" on success, else the refusal.
## Both ends must already be on the chart — a road to nowhere is how the model
## invents a place through the back door, bypassing add_place's veto entirely.
func set_road(spec: Dictionary) -> String:
	var a := str(spec.get("from", "")).strip_edges()
	var b := str(spec.get("to", "")).strip_edges()
	if a == "" or b == "":
		return "A road needs both ends named."
	if a.nocasecmp_to(b) == 0:
		return "A road must join two different places."
	var st := str(spec.get("state", Rules.ROAD_DEFAULT)).strip_edges().to_lower()
	if not Rules.ROAD.has(st):
		return "A road is %s." % ", ".join(Rules.road_states())
	var known := {}
	for p in places():
		if p is Dictionary:
			known[str(p.get("name", "")).to_lower()] = true
	for end_ in [a, b]:
		if not known.has(end_.to_lower()):
			return "%s is not on the chart yet — put it there before joining a road to it." % end_
	var world: Dictionary = state.get("world", {}) if state.get("world") is Dictionary else {}
	var made: Array = world.get("roads") if world.get("roads") is Array else []
	var k := _road_key(a, b)
	for r in made:
		if r is Dictionary and _road_key(str(r.get("from", "")), str(r.get("to", ""))) == k:
			if str(r.get("state", "")) == st:
				return "already"      # not worth a line; the world simply knew
			r["state"] = st
			world["roads"] = made
			save_kind("world", world)
			return ""
	made.append({"from": a, "to": b, "state": st, "name": str(spec.get("name", ""))})
	world["roads"] = made
	save_kind("world", world)
	return ""


func travel_cost(place_name: String) -> int:
	var from := Vector2(50, 50)
	var to := Vector2(50, 50)
	var h := here()
	var found_to := false
	for p in places():
		if not (p is Dictionary):
			continue
		var nm := str(p.get("name", ""))
		var at := Vector2(float(p.get("x", 50)), float(p.get("y", 50)))
		if nm == h:
			from = at
		if nm.nocasecmp_to(place_name) == 0:
			to = at
			found_to = true
	if not found_to:
		return 1
	var d := from.distance_to(to)
	# Nearest ring wins; a journey is never free.
	var best := "local"
	var best_gap := INF
	for sc in Rules.SCOPE_RING:
		var gap: float = absf(d - float(Rules.SCOPE_RING[sc]))
		if gap < best_gap:
			best_gap = gap
			best = str(sc)
	var hours := float(Rules.SCOPE_TIME.get(best, 1))
	# AT-2 — a named road changes what the distance costs. A washed-out pass is
	# further in hours than the map is in inches, which is the whole reason a
	# road is worth naming.
	var road := road_between(h, place_name)
	if not road.is_empty():
		hours *= float(Rules.road_rule(str(road["state"]))["cost"])
	return maxi(1, int(round(hours)))


## The chance this journey meets something, from the road rather than a constant.
func travel_peril(place_name: String) -> float:
	var road := road_between(here(), place_name)
	if road.is_empty():
		return float(Rules.ROAD[Rules.ROAD_DEFAULT]["peril"])
	return float(Rules.road_rule(str(road["state"]))["peril"])


## Why this journey cannot be made, or "" if it can. Only a road explicitly
## named `blocked` refuses — see the note on Rules.ROAD.
func travel_blocked(place_name: String) -> String:
	var road := road_between(here(), place_name)
	if road.is_empty() or str(road["state"]) != "blocked":
		return ""
	var nm := str(road.get("name", ""))
	return "%s is closed — there is no way through to %s from here." % [
		nm if nm != "" else "The road", place_name]


## THE GM CREATES A PLACE. Returns "" on success, or why it was refused.
##
## This is the mini-god's actual power, and the engine's veto is what keeps it
## a power rather than a mess. Refusals are specific so the GM's next attempt
## can be better — a bare "no" teaches it nothing.
func add_place(spec: Dictionary) -> String:
	var nm := str(spec.get("name", "")).strip_edges()
	if nm == "":
		return "a place needs a name"
	for p in places():
		if p is Dictionary and str(p.get("name", "")).nocasecmp_to(nm) == 0:
			return "%s is already on the chart" % nm
	var scope := str(spec.get("scope", "local")).to_lower()
	if not Rules.SCOPE_LEVEL.has(scope):
		scope = "local"
	var lv := int(sheet().get("level", 1))
	if not Rules.scope_allowed(scope, lv):
		return "%s is beyond this tale's reach for now (%s needs level %d)" % [
			nm, scope, int(Rules.SCOPE_LEVEL[scope])]
	var reg := str(spec.get("region", "")).strip_edges()
	if reg != "" and region_place_count(reg) >= Rules.REGION_PLACE_CAP:
		return "%s is full — %d places already stand there" % [reg, Rules.REGION_PLACE_CAP]
	var world: Dictionary = state.get("world", {}) if state.get("world") is Dictionary else {}
	var made: Array = world.get("places") if world.get("places") is Array else []
	var at := region_at(reg, world)
	var pos := Rules.place_position(nm, scope, at, str(spec.get("kind", "landmark")), world_id())
	# HOW BIG, when the place is one people live in. The size was a dice roll in
	# the generator, so the tale could charter "the capital of the Reach" and get a
	# hamlet. The GM says; the engine keeps the word only if it knows it, and the
	# generator falls back to its roll when nothing was said.
	var sized := str(spec.get("size", "")).strip_edges().to_lower()
	made.append({
		"name": nm,
		"kind": str(spec.get("kind", "landmark")),
		"size": sized if SETTLEMENT_SIZES.has(sized) else "",
		"lore": str(spec.get("lore", "")),
		"shop": str(spec.get("shop", "")),
		"region": reg,
		"scope": scope,
		"x": pos.x, "y": pos.y,
		"origin": "gm",   # authored places never carry this; the chart can tell them apart
	})
	world["places"] = made
	# A place the GM has just CHARTERED is one the tale has named out loud, so it
	# is heard of by construction. Without this the [[place]] tag would put a pin
	# on the map that the fog then hid, which is the contradiction AT-6 exists to
	# end — and the loudest possible version of it.
	var hrd: Array = world.get("heard") if world.get("heard") is Array else []
	if not hrd.has(nm):
		hrd.append(nm)
	world["heard"] = hrd
	save_kind("world", world)
	return ""


## ── A SITE: WHAT THE GM PUTS INSIDE A TOWN ───────────────────────────────────
##
## `site_probe` measured the gap this closes. The GM could charter a place on
## the world chart and have it ACCEPTED, and the town the player was standing in
## came back byte-identical — the plan is generated from (world, name) and never
## read any of this, so nothing the story invented could appear in a settlement.
##
## THE SHAPE IS THE SAME AS `add_place` AND DELIBERATELY SO: the model proposes,
## the engine disposes, and every refusal says which rule it broke. That pattern
## is the one thing the research on LLM game masters agrees about — the systems
## that gate world-writes stay coherent and the one famous for not gating it is
## famous for incoherence.
##
## FOUR CHECKS, and no more:
##   · the settlement must already be on the chart — otherwise this is a second
##     way to create a place, the way a road to Atlantis would have been
##   · the ward must exist in that settlement's generated plan
##   · the kind must be one the engine can actually render and price
##   · the name must be free inside that town
##
## NO LEVEL GATE. `add_place` refuses a distant kingdom because scope is how the
## tale's reach is earned; a shop inside a town the party is already standing in
## is not that, and importing the check would be the wrong rule at this
## granularity.
##
## The GM never says WHERE in the ward. It names the ward; the engine places it
## on a lot the town plan already produced. The model is good at naming things
## and bad at coordinates, and the spatial-grounding literature is unanimous
## about the second half of that.
## 0 hamlet, 1 village, 2 town, 3 city — the index IS `LocalMap.size_tier`, and
## what a settlement can offer is gated on it (WorldSkin.TRADE_TIERS).
const SETTLEMENT_SIZES := ["hamlet", "village", "town", "city"]

const SITE_KINDS := ["inn", "tavern", "store", "smith", "alchemist", "temple",
	"fence", "sage", "guild", "home", "landmark"]


func add_site(spec: Dictionary) -> String:
	var nm := str(spec.get("name", "")).strip_edges()
	if nm == "":
		return "a site needs a name"
	var town := str(spec.get("settlement", "")).strip_edges()
	if town == "":
		return "a site needs the settlement it stands in"
	var host := {}
	for p in places():
		if p is Dictionary and str(p.get("name", "")).nocasecmp_to(town) == 0:
			host = p
			break
	if host.is_empty():
		return "%s is not on the chart — name a settlement that is" % town
	if not LocalMap.SETTLED_KINDS.has(str(host.get("kind", ""))):
		return "%s is not a place anyone lives in — a site needs a settlement" % town
	var knd := str(spec.get("kind", "landmark")).to_lower()
	if not SITE_KINDS.has(knd):
		return "kind must be one of: %s" % ", ".join(SITE_KINDS)
	var lm := LocalMap.for_place(world_id(), town, str(host.get("kind", "settlement")))
	var ward := int(spec.get("ward", -1))
	if ward < 0 or ward >= lm.wards.size():
		return "%s has wards 0-%d — ward %d is not one of them" % [
			town, lm.wards.size() - 1, ward]
	for ex in town_sites(town):
		if ex is Dictionary and str(ex.get("name", "")).nocasecmp_to(nm) == 0:
			return "%s already stands in %s" % [nm, town]
	# A SIZE GATE, and only for a settlement. Every published system ties what a
	# place can offer to how big it is — a hamlet has no guildhall — so a trade
	# above this town's tier is refused with the size named, which is a fact the
	# model can act on. A BUILDING is exempt: a fence in a tavern's back room is
	# exactly right, and a single roof has no tier to speak of.
	if lm.scale == "town" and WorldSkin.TRADE_KEYS.has(knd) and not WorldSkin.trades_at(lm.size_tier).has(knd):
		return "%s is a %s — too small for %s; it would take a %s" % [town,
			SETTLEMENT_SIZES[clampi(lm.size_tier, 0, 3)], WorldSkin.trade_name(WorldSkin.family_for_id(world_id()), knd),
			SETTLEMENT_SIZES[clampi(_tier_for_trade(knd), 0, 3)]]
	var world: Dictionary = state.get("world", {}) if state.get("world") is Dictionary else {}
	var all: Dictionary = world.get("sites") if world.get("sites") is Dictionary else {}
	var mine: Array = all.get(town) if all.get(town) is Array else []
	mine.append({
		"name": nm,
		"kind": knd,
		"ward": ward,
		"lore": str(spec.get("lore", "")),
		"shop": str(spec.get("shop", "")),
		"origin": "gm",
	})
	all[town] = mine
	world["sites"] = all
	save_kind("world", world)
	# The plan is memoised per (world, name) and now has a new tenant.
	LocalMap.forget("%s|%s" % [world_id(), town])
	return ""


## ── A TOWN'S LIVE PROBLEM, ON A CLOCK ────────────────────────────────────────
##
## The one thing every acclaimed settlement has that a generated one did not.
## The 2024 DMG's settlement entry is a population, an economy cap, one physical
## trait, one reputation and one CURRENT CALAMITY — and the calamity is the only
## one of those a generator cannot fake, because it has to be about this tale.
##
## THE CLOCK IS WHAT MAKES IT A LIFE RATHER THAN A SENTENCE. Blades in the Dark
## and Apocalypse World's fronts arrived at the same mechanism independently:
## segmented state that persists and ADVANCES WHETHER OR NOT THE PLAYER IS
## THERE. A rumour table describes a town; a clock means the town moved while you
## were away, and that is the difference the research is unanimous about.
##
## The engine owns the clock — how many segments, how they fill, when it runs
## out, who hears of it, what it costs when it does. The GM owns what it IS.
const CLOCK_MIN := 4
const CLOCK_MAX := 8
## ── WHO KNOWS ABOUT IT ───────────────────────────────────────────────────────
## A famine is not a secret and a cult in the cellars is nothing else. So the
## trouble's REACH is a socket, and the engine — not the narrator's memory —
## decides when the player learns of it:
##   town   — everyone here feels it; the player hears the moment they are there.
##   region — every town in the region feels it; heard anywhere in the region.
##   secret — cloak and dagger; found out by CLUES_TO_UNCOVER clues, by
##            [[uncover]], or when it comes to a head where the player stands.
## Before this the map printed every trouble to anyone who had visited the town,
## so a conspiracy was spoiled on the Atlas card before a single clue.
const TROUBLE_REACH := ["town", "region", "secret"]
## ── WHAT IT COSTS IF NOBODY STOPS IT ─────────────────────────────────────────
## Chosen by the GM when the trouble starts, APPLIED by the engine when the clock
## fills. A clock that filled and changed nothing was a counter; skipping a
## trouble cost exactly what doing it did. Every one of these is something the
## game can actually do, because a consequence only the narrator remembers is a
## consequence the narrator forgets.
##   road   — every road out of the place turns dangerous (AT-2's peril roll)
##   trade  — the shops shut: the counter will not open there
##   prices — everything costs half as much again there
##   law    — every quarter of the town drops a step of law on its plan
const TROUBLE_FALLOUT := ["road", "trade", "prices", "law"]
## The Three Clue Rule (Justin Alexander): any conclusion the player must reach
## needs at least three routes to it, because they will miss some. So a secret is
## exposed by the THIRD clue, not the first, and not by the one the GM planned.
const CLUES_TO_UNCOVER := 3


func _trouble_book() -> Dictionary:
	if not (state.get("world") is Dictionary):
		state["world"] = {}
	if not (state["world"].get("trouble") is Dictionary):
		state["world"]["trouble"] = {}
	return state["world"]["trouble"]


func _trouble_key(place_name: String) -> String:
	for k in _trouble_book().keys():
		if str(k).nocasecmp_to(place_name.strip_edges()) == 0:
			return str(k)
	return ""


func _commit_troubles() -> void:
	save_kind("world", state["world"])


## `more` carries the optional parts: thread (a quest or the campaign it bears
## on), fallout (TROUBLE_FALLOUT) and title (the quest's name).
func set_trouble(place_name: String, what: String, size: int, reach := "town", more := {}) -> String:
	var nm := place_name.strip_edges()
	var txt := what.strip_edges()
	if nm == "" or txt == "":
		return "a trouble needs a place and a description"
	var found := false
	for p in places():
		if p is Dictionary and str(p.get("name", "")).nocasecmp_to(nm) == 0:
			nm = str(p.get("name", ""))
			found = true
			break
	if not found:
		return "%s is not on the chart — name a place that is" % nm
	if size < CLOCK_MIN or size > CLOCK_MAX:
		return "a clock runs %d to %d segments, not %d" % [CLOCK_MIN, CLOCK_MAX, size]
	if not TROUBLE_REACH.has(reach):
		return "reach must be one of: %s" % ", ".join(TROUBLE_REACH)
	if reach == "region" and region_of_place(nm) == "":
		return "%s belongs to no region — use reach=town" % nm
	# No fallout named is not a refusal: every trouble costs something, so the
	# engine picks the one its reach implies.
	var fall := str(more.get("fallout", "")).strip_edges().to_lower()
	if fall == "":
		fall = str({"town": "prices", "region": "road", "secret": "law"}[reach])
	if not TROUBLE_FALLOUT.has(fall):
		return "fallout must be one of: %s" % ", ".join(TROUBLE_FALLOUT)
	var book := _trouble_book()
	# A NEW TROUBLE DOES NOT RESET AN OLD ONE'S PROGRESS silently. If the town
	# already has one RUNNING, say so — two live calamities in one village is the
	# GM losing track, not the world getting worse.
	#
	# RUNNING, not merely present. This refused on any record at all, and nothing
	# ever removed one, so a town whose trouble had come to a head could never be
	# troubled again: "already has a trouble running" about a clock that had
	# stopped. A spent trouble is history, and the next one replaces it.
	var key := _trouble_key(nm)
	var old: Dictionary = book.get(key, {}) if key != "" else {}
	var same := str(old.get("what", "")) == txt
	if not old.is_empty() and not same and not trouble_spent(old):
		return "%s already has a trouble running — see it through or resolve it first" % nm
	if same:
		return ""   # the GM restating it; the record already says so
	if key != "":
		book.erase(key)
	book[nm] = {"what": txt, "size": size, "filled": 0, "reach": reach, "known": false,
		"fallout": fall, "thread": _thread_named(str(more.get("thread", ""))),
		"title": str(more.get("title", "")).strip_edges().left(80),
		"clues": [], "worked_day": -1}
	_commit_troubles()
	LocalMap.forget("%s|%s" % [world_id(), nm])   # a replaced trouble may lift a fallout
	return ""


## WHAT A TROUBLE MAY TIE INTO: the quests on the log and the campaign itself.
## The GM decides whether it is relevant; the engine only checks that the thing
## it named exists. A name that matches nothing leaves a SIDE matter — being
## wrong about relevance is not a reason to lose the trouble.
func quest_threads() -> Array[String]:
	var out: Array[String] = []
	var tale := str(Composer.campaign_story().get("title", ""))
	if tale != "":
		out.append(tale)
	for q in (state.get("quests") if state.get("quests") is Array else []):
		if q is Dictionary and str(q.get("status", "active")) == "active" and str(q.get("title", "")) != "" \
				and not q.has("trouble") and not q.has("fallen") and not q.has("taken"):
			out.append(str(q["title"]))
	return out


func _thread_named(said: String) -> String:
	var s := said.strip_edges()
	for t in quest_threads():
		if s != "" and t.nocasecmp_to(s) == 0:
			return t
	return ""


## Advance (or wind back) a town's clock. Returns "" or the reason it could not.
func tick_trouble(place_name: String, by: int) -> String:
	var key := _trouble_key(place_name)
	if key == "":
		return "%s has no trouble running" % place_name
	var t: Dictionary = _trouble_book()[key]
	if trouble_spent(t):
		return "%s's trouble has already come to a head" % key
	t["filled"] = clampi(int(t.get("filled", 0)) + by, 0, int(t.get("size", 6)))
	# PUSHED BACK TO NOTHING IS RESOLVED, and a resolved trouble is gone — it
	# stayed as an empty clock that blocked the town's next one forever.
	if by < 0 and int(t["filled"]) <= 0:
		_end_trouble(key, t, "done", "Resolved: %s." % t.get("what", ""),
			"%s breathes easier — %s is over." % [key, t.get("what", "")])
		_trouble_book().erase(key)
	elif trouble_spent(t):
		_fall(key, t)
	else:
		_sync_trouble_quest(key)
		if bool(t.get("known", true)) and by != 0:
			trouble_news.emit("%s %s: %s (%d of %d)." % [key, "worsens" if by > 0 else "eases",
				t.get("what", ""), int(t["filled"]), int(t.get("size", 6))])
	_commit_troubles()
	return ""


## The player did something that bears directly on the trouble where they stand:
## a check the GM marked trouble=1. Success pushes the clock back, failure forward,
## and either way the day counts as worked — see `_creep_troubles`.
func work_trouble(place_name: String, succeeded: bool) -> String:
	var key := _trouble_key(place_name)
	if key == "" or trouble_spent(_trouble_book()[key]):
		return "%s has no trouble running" % place_name
	_trouble_book()[key]["worked_day"] = int(clock().get("day", 1))
	return tick_trouble(key, -1 if succeeded else 1)


## What `Chronicle.read_trouble` concluded about the turn just played: a lead to
## record, and whether the player was working the trouble — which counts the day
## as worked, and makes the next roll here count against the clock.
func apply_trouble_read(place_name: String, read: Dictionary) -> void:
	var key := _trouble_key(place_name)
	if key == "" or trouble_spent(_trouble_book()[key]):
		return
	# Set either way: the flag describes THIS turn, so a turn spent elsewhere
	# clears one left over from an earlier turn's unrolled check.
	_trouble_book()[key]["engaged"] = bool(read.get("working_it", false))
	if bool(read.get("working_it", false)):
		_trouble_book()[key]["worked_day"] = int(clock().get("day", 1))
	_commit_troubles()
	var lead := str(read.get("lead", "")).strip_edges()
	if lead != "":
		add_clue(key, lead)


## Was the player working this place's trouble when the pending roll was called?
## Read once: the flag belongs to that roll, not to every roll after it.
func take_engaged(place_name: String) -> bool:
	var key := _trouble_key(place_name)
	if key == "" or not bool(_trouble_book()[key].get("engaged", false)):
		return false
	_trouble_book()[key].erase("engaged")
	return true


## [[clue]] — the player found a lead. Recorded on the trouble (and so on its
## quest), and the third one exposes a secret.
func add_clue(place_name: String, note: String) -> String:
	var key := _trouble_key(place_name)
	var n := note.strip_edges().left(160)
	if key == "":
		return "%s has no trouble to find clues about" % place_name
	if n == "":
		return "a clue needs a note"
	var t: Dictionary = _trouble_book()[key]
	if trouble_spent(t):
		return "%s's trouble has already come to a head" % key
	var clues: Array = t.get("clues") if t.get("clues") is Array else []
	for c in clues:
		if str(c).nocasecmp_to(n) == 0:
			return ""
	clues.append(n)
	t["clues"] = clues
	t["worked_day"] = int(clock().get("day", 1))
	if not bool(t.get("known", true)):
		if clues.size() >= CLUES_TO_UNCOVER:
			t["known"] = true
			trouble_news.emit("You piece it together — in %s, %s." % [key, t.get("what", "")])
		else:
			# The player learns the CLUE, never what it points at.
			trouble_news.emit("Something is not right in %s: %s" % [key, n])
	else:
		trouble_news.emit("A lead on the trouble in %s: %s" % [key, n])
	_sync_trouble_quest(key)
	_commit_troubles()
	return ""


## ── A DAY PASSES, AND TROUBLE GETS WORSE WHERE NOBODY IS WORKING IT ──────────
##
## Every running clock advances one segment EXCEPT one somebody worked that day —
## a clue found or a check made against it. This was "except where the party is
## standing", which made sleeping in a troubled town the same as saving it.
##
## A clock that has already run out stays run out; its fallout is applied once.
func _creep_troubles(day_ended := -1) -> void:
	var book := _trouble_book()
	if book.is_empty():
		return
	var moved := false
	for k in book.keys():
		var t: Dictionary = book[k]
		if trouble_spent(t) or (day_ended >= 0 and int(t.get("worked_day", -1)) >= day_ended):
			continue
		t["filled"] = int(t.get("filled", 0)) + 1
		moved = true
		if trouble_spent(t):
			_fall(str(k), t)
		else:
			_sync_trouble_quest(str(k))
	if moved:
		_commit_troubles()


## THE CLOCK RAN OUT. Apply the fallout the GM chose, close the quest as failed,
## and say so if the player knows the trouble exists — the road turns dangerous
## either way, and they find out when they walk it.
func _fall(key: String, t: Dictionary) -> void:
	var fall := str(t.get("fallout", "prices"))
	if fall == "road":
		# THE WAYS IN, not only the roads somebody drew. The shipped worlds carry no
		# authored roads at all (measured: saltmarsh and embervale, `roads()` == []),
		# so "every road out turns dangerous" changed nothing — and travel peril is
		# read per journey from `road_between`. So the roads to its three nearest
		# neighbours are named dangerous too, which is what a traveller would meet.
		var ends: Array[String] = []
		for r in roads():
			if str(r["from"]) == key and str(r["state"]) != "blocked":
				ends.append(str(r["to"]))
			elif str(r["to"]) == key and str(r["state"]) != "blocked":
				ends.append(str(r["from"]))
		var at := Vector2.INF
		var near: Array = []
		for p in places():
			if p is Dictionary and p.has("x") and p.has("y"):
				if str(p.get("name", "")) == key:
					at = Vector2(float(p["x"]), float(p["y"]))
				else:
					near.append(p)
		if at != Vector2.INF:
			near.sort_custom(func(l, r): return Vector2(float(l["x"]), float(l["y"])).distance_to(at) < Vector2(float(r["x"]), float(r["y"])).distance_to(at))
			for p in near.slice(0, 3):
				if not ends.has(str(p["name"])) and str(road_between(key, str(p["name"])).get("state", "")) != "blocked":
					ends.append(str(p["name"]))
		for other in ends:
			set_road({"from": key, "to": other, "state": "dangerous", "name": str(road_between(key, other).get("name", ""))})
	LocalMap.forget("%s|%s" % [world_id(), key])
	var cost := fallout_line(key, fall)
	_end_trouble(key, t, "failed", "It came to a head: %s. %s." % [t.get("what", ""), cost.capitalize()],
		"In %s, it has come to a head: %s. %s." % [key, t.get("what", ""), cost.capitalize()])


func fallout_line(place_name: String, fall: String) -> String:
	var lines := {"road": "the roads out of %s are dangerous now",
		"trade": "the shops of %s have shut their doors",
		"prices": "everything in %s costs half as much again",
		"law": "the watch has lost its grip on the streets of %s"}
	return str(lines.get(fall, "%s is changed")) % place_name


## The fallout standing in a place now, or "". It lasts until a new trouble there
## replaces the spent one. ponytail: no separate aftermath clock; add one when a
## town needs to recover without a new trouble arriving.
func fallout_at(place_name: String) -> String:
	var key := _trouble_key(place_name)
	if key == "":
		return ""
	var t: Dictionary = _trouble_book()[key]
	return str(t.get("fallout", "")) if trouble_spent(t) else ""


func _end_trouble(key: String, t: Dictionary, status: String, desc: String, news: String) -> void:
	var q := _trouble_quest(key, t)
	if not q.is_empty():
		q["status"] = status
		q["desc"] = desc.left(240)
		save_kind("quests", state["quests"])
	if bool(t.get("known", true)):
		trouble_news.emit(news)


## ── A TROUBLE THE PLAYER KNOWS OF IS A QUEST ─────────────────────────────────
## Filed the moment it is known, kept in step with the clock and the clues, and
## closed by the engine — done when resolved, failed when it came to a head. The
## quest carries `trouble` so the model's quest-log rewrite cannot drop or
## re-status it (see `Chronicle._update_quests`), and `thread` says whether it
## bears on the tale or is a side matter.
func _trouble_quest(key: String, t: Dictionary) -> Dictionary:
	var id := "%s|%s" % [key, t.get("what", "")]
	for q in (state.get("quests") if state.get("quests") is Array else []):
		if q is Dictionary and str(q.get("trouble", "")) == id:
			return q
	return {}


func _sync_trouble_quest(key: String) -> void:
	var t: Dictionary = _trouble_book().get(key, {})
	if t.is_empty() or not bool(t.get("known", true)):
		return
	if not (state.get("quests") is Array):
		state["quests"] = []
	var q := _trouble_quest(key, t)
	if q.is_empty():
		q = {"trouble": "%s|%s" % [key, t.get("what", "")], "status": "active"}
		state["quests"].append(q)
	var title := str(t.get("title", ""))
	q["title"] = title if title != "" else "Trouble in %s" % key
	var thread := str(t.get("thread", ""))
	q["thread"] = thread
	var clues: Array = t.get("clues") if t.get("clues") is Array else []
	q["desc"] = ("%s (%d of %d).%s %s" % [t.get("what", ""), int(t.get("filled", 0)), int(t.get("size", 6)),
		(" Leads: %s." % "; ".join(clues)) if not clues.is_empty() else "",
		("Bears on: %s." % thread) if thread != "" else "A side matter."]).left(240)
	save_kind("quests", state["quests"])


## Every town with something going wrong in it, worst first — what the world tick
## should be talking about.
func running_troubles() -> Array:
	var out: Array = []
	var book := _trouble_book()
	for k in book.keys():
		var t: Dictionary = book[k]
		if trouble_spent(t):
			continue   # it came to a head; the world tick narrates what is moving
		out.append({"place": str(k), "what": str(t.get("what", "")),
			"filled": int(t.get("filled", 0)), "size": int(t.get("size", 6)),
			"reach": str(t.get("reach", "town"))})
	out.sort_custom(func(a, b):
		return float(a["filled"]) / maxf(float(a["size"]), 1.0) > float(b["filled"]) / maxf(float(b["size"]), 1.0))
	return out


# ── The dead, and earning them back ─────────────────────────────────────────
## Anyone can die. The dead stay dead until the party earns their return, by one road
## the engine owns: DAYS_TO_RETURN days, a named place to reach, a price in gold, and a
## fight with whatever is holding on to them. `rites` in tables.json words it per world.
##
## You too: you wake on borrowed time, half your health at most, with the same quest for
## your own life. Falling again costs LOAN_FALL days of it. When the days run out the dead
## are gone for good. If that is you, the world goes on: a new hero can step into it. Now
## and then the dead turn out to have a twin. A permadeath table has none of this.
##
## `world.fallen` = {name or "pc": {status: waiting | back | lost, died, until, place,
## price, was: the companion as they were, twin: who has turned up, hero: they were yours}}.
const DAYS_TO_RETURN := 7
const LOAN_FALL := 2
const TWIN_CHANCE := 0.34
const BORN := ["twin", "triplet", "quadruplet", "quintuplet"]


func _fallen_book() -> Dictionary:
	var w = state.get("world")
	return w["fallen"] if w is Dictionary and w.get("fallen") is Dictionary else {}


## Who by this name is dead now, waiting or gone.
func _fallen_key(nm: String) -> String:
	for k in _fallen_book():
		if str(k).nocasecmp_to(nm.strip_edges()) == 0 and str(_fallen_book()[k]["status"]) != "back":
			return str(k)
	return ""


## Those who can still be brought back, by name.
func fallen() -> Dictionary:
	var out := {}
	for k in _fallen_book():
		if str(_fallen_book()[k]["status"]) == "waiting":
			out[k] = _fallen_book()[k]
	return out


func on_loan() -> bool:
	return str(_fallen_book().get("pc", {}).get("status", "")) == "waiting"


func tale_over() -> bool:
	return str(_fallen_book().get("pc", {}).get("status", "")) == "lost"


func rite() -> Dictionary:
	var all: Dictionary = Rules.tables.get("rites", {})
	return all.get(WorldSkin.family_for_id(world_id()), all.get("fantasy", {}))


## Somebody has died: a companion by name, or "pc". They leave the party, and the road
## back is filed as a quest.
func lay_low(nm: String) -> void:
	var s := sheet()
	var today := int(clock().get("day", 1))
	var rec := {"status": "waiting", "died": today, "until": today + DAYS_TO_RETURN, "place": _rite_place(),
		"price": 40 * int(s.get("level", 1)), "was": {}}
	if nm != "pc":
		var comps: Array = s.get("companions", [])
		for c in comps:
			if str(c.get("name", "")) == nm:
				rec["was"] = c
		s["companions"] = comps.filter(func(c): return str(c.get("name", "")) != nm)
		set_sheet(s)
	if bool(rule("permadeath", false)):
		rec["status"] = "lost"
	var w: Dictionary = state["world"] if state.get("world") is Dictionary else {}
	w["fallen"] = _fallen_book().merged({nm: rec}, true)
	save_kind("world", w)
	if rec["status"] == "waiting":
		_file_fallen(nm)
		trouble_news.emit("%s %s in %s can hold %s: %d %s, before day %d is out." % ["You are dead, and walking on borrowed time." if nm == "pc" else "%s is dead. It need not be the end." % nm,
			str(rite()["keeper"]).left(1).to_upper() + str(rite()["keeper"]).substr(1), rec["place"], rite()["rite"], rec["price"], currency(), rec["until"]])


## Somewhere else that can be reached: one of the three nearest. Those who fell today
## are all brought back in one place.
func _rite_place() -> String:
	for rec in fallen().values():
		if int(rec["died"]) == int(clock().get("day", 1)):
			return str(rec["place"])
	var near: Array = places().map(func(p): return str(p.get("name", ""))).filter(func(n): return n != "" and n != here() and travel_blocked(n) == "")
	near.sort_custom(func(a, b): return travel_cost(a) < travel_cost(b))
	return str(near[randi() % mini(3, near.size())]) if not near.is_empty() else here()


func _file_fallen(nm: String, status := "active", how := "") -> void:
	var quests: Array = state["quests"] if state.get("quests") is Array else []
	var rec: Dictionary = _fallen_book()[nm]
	var q := {}
	for x in quests:
		if x is Dictionary and str(x.get("fallen", "")) == nm and str(x.get("status", "")) == "active":
			q = x
	if q.is_empty():
		q = {"fallen": nm}
		quests.append(q)
	q["title"] = "Earn your life back" if nm == "pc" else "Bring %s back" % nm
	q["status"] = status
	q["desc"] = how if how != "" else ("%s in %s can hold %s for %d %s. Something there will fight to keep %s. It must be done by the end of day %d." % [rite()["keeper"], rec["place"], rite()["rite"],
		rec["price"], currency(), "you" if nm == "pc" else "them", rec["until"]]).left(240)
	q["desc"] = str(q["desc"]).left(1).to_upper() + str(q["desc"]).substr(1)
	save_kind("quests", quests)


## Whose rite could be held where the party stands. Someone who knows Raise Dead can
## hold it anywhere, and Revivify does it on the day they died.
func rite_here() -> Array:
	var knows: Array = sheet().get("spells", []).map(func(sp): return str(sp.get("name", "")))
	var today := int(clock().get("day", 1))
	return _fallen_book().keys().filter(func(k):
		var rec: Dictionary = _fallen_book()[k]
		return str(rec["status"]) == "waiting" and ("Raise Dead" in knows or ("Revivify" in knows and int(rec["died"]) == today) or str(rec["place"]).nocasecmp_to(here()) == 0))


## Pay for the rite and call up what is holding on to them. → {why} or {foes, line}
func begin_rite(nm: String) -> Dictionary:
	if not nm in rite_here():
		return {"why": "It cannot be done here."}
	var rec: Dictionary = _fallen_book()[nm]
	if int(sheet().get("gold", 0)) < int(rec["price"]):
		return {"why": "The rite costs %d %s, and you have %d." % [rec["price"], currency(), int(sheet().get("gold", 0))]}
	add_gold(-int(rec["price"]))
	rec["open"] = true
	save_kind("world", state["world"])
	var foes := rite_guard(int(sheet().get("level", 1)), 1 + sheet().get("companions", []).size())
	return {"foes": foes, "line": "%s begins %s. What is holding on to %s will not let go: %s." % [str(rite()["keeper"]).left(1).to_upper() + str(rite()["keeper"]).substr(1), rite()["rite"],
		"you" if nm == "pc" else nm, foes]}


## What guards the dead, for `many` people of this level. Measured: a fighter wins 83-100%
## of these, and 55-91% on the half health of borrowed time. The strong one alone beat a lone level 3 in 99 fights of 100, and after a
## death a party is short-handed by definition, so it only comes for two or more.
func rite_guard(level: int, many: int) -> String:
	var g: Array = rite()["guards"]
	var n := maxi(1, many - 1 + int(level >= 3) + int(level >= 5))
	if level >= 5 and many > 1:
		return str(g[1]) + ("" if many == 2 else ", %s x%d" % [g[0], many - 2])
	return "%s x%d" % [g[0], n] if n > 1 else str(g[0])


## The fight at the rite is over. → what to say, or "" if there was no rite
func end_rite(beaten: bool) -> String:
	for nm in _fallen_book():
		var rec: Dictionary = _fallen_book()[nm]
		if not bool(rec.get("open", false)):
			continue
		rec.erase("open")
		if not beaten or str(rec["status"]) != "waiting":
			save_kind("world", state["world"])
			return "The rite is broken, and the price with it. There is still until the end of day %d." % int(rec["until"])
		rec["status"] = "back"
		rec["until"] = int(clock().get("day", 1))
		save_kind("world", state["world"])
		_file_fallen(nm, "done", "%s back from the dead, by %s in %s." % ["You are" if nm == "pc" else "%s is" % nm, rite()["rite"], rec["place"]])
		if nm != "pc":
			var s := sheet()
			var c: Dictionary = rec["was"]
			c["hp"] = ceili(int(c.get("hpMax", 1)) / 2.0)
			s["companions"] = s.get("companions", []) + [c]
			set_sheet(s)
		return "Your life is your own again." if nm == "pc" else "%s draws a breath, and is back with you." % nm
	return ""


## Tamsin's twin is Bamsin. Parents run out of ideas.
func twin_name(nm: String) -> String:
	var words := nm.strip_edges().split(" ", false)
	if words.is_empty():
		return "Bob"
	var at := 1 if words.size() > 1 and words[0].to_lower().trim_suffix(".") in ["sir", "lady", "lord", "dame", "captain", "brother", "sister", "old", "the", "dr"] else 0
	var rest := words[at]
	while rest.length() > 2 and not rest.left(1).to_lower() in ["a", "e", "i", "o", "u", "y"]:
		rest = rest.substr(1)
	var letters := ["B", "D", "F", "K", "M", "R", "T", "Z"]
	letters.shuffle()
	for l in letters:
		var out := words.duplicate()
		out[at] = l + rest.to_lower()
		var said := " ".join(out)
		if said != nm and not _fallen_book().has(said) and not sheet().get("companions", []).any(func(c): return str(c.get("name", "")) == said):
			return said
	return nm + " the Other"


## What kind of sibling turns up for `nm`: the twin of a twin is a triplet.
func _born(nm: String) -> int:
	var who: Dictionary = sheet() if nm == "pc" else _fallen_book()[nm].get("was", {})
	return mini(int(who.get("born", 0)) + 1, BORN.size())


func twin_line(nm: String) -> String:
	return "Someone is at the door with the same face, the same boots and the same bad haircut. \"%s. The %s. You're telling me it never came up?\"" % [_fallen_book()[nm]["twin"], BORN[_born(nm) - 1]]


func twin_of(nm: String) -> String:
	return str(_fallen_book().get(nm, {}).get("twin", ""))


## Companions whose twin is waiting for an answer.
func twins() -> Array:
	return _fallen_book().keys().filter(func(k): return k != "pc" and _fallen_book()[k].has("twin"))


## The twin takes the place of the dead: same skills, same everything. → who came
func take_twin(nm: String) -> String:
	var rec: Dictionary = _fallen_book()[nm]
	var who := str(rec["twin"])
	var born := _born(nm)
	rec.erase("twin")
	if nm == "pc":
		var of := str(sheet().get("name", ""))
		bury_hero()
		var s := sheet()
		s.merge({"name": who, "born": born, "twin_of": of, "conditions": [], "hp": int(s["hpMax"]), "mana": Rules.mana_max(s), "stamina": Rules.stamina_max(s)}, true)
		set_sheet(s)
		return who
	var c: Dictionary = rec["was"].duplicate(true)
	c.merge({"name": who, "born": born, "twin_of": nm, "hp": int(c.get("hpMax", 1))}, true)
	var s := sheet()
	s["companions"] = s.get("companions", []) + [c]
	set_sheet(s)
	save_kind("world", state["world"])
	return who


## The hero is gone for good and the world is not. They are remembered under their own
## name, and somebody else may be the hero now.
func bury_hero() -> void:
	var nm := str(sheet().get("name", "The old hero"))
	var rec: Dictionary = _fallen_book()["pc"]
	_fallen_book().erase("pc")
	rec.merge({"hero": true, "was": {"born": int(sheet().get("born", 0))}}, true)
	rec["until"] = int(clock().get("day", 1))
	_fallen_book()[nm] = rec
	for q in state.get("quests", []):
		if str(q.get("fallen", "")) == "pc" and str(q.get("status", "")) == "failed":
			q.merge({"fallen": nm, "title": "The end of %s" % nm, "desc": "%s's days ran out on day %d." % [nm, rec["until"]]}, true)
	save_kind("quests", state.get("quests", []))
	save_kind("world", state["world"])


## Clear the table for a hero made from nothing. Whoever travelled with the last one stays,
## and the pack is buried with its owner.
func make_way() -> void:
	bury_hero()
	var s := sheet()
	set_sheet({"companions": s.get("companions", [])})
	save_kind("inv", {"slots": 24, "items": [], "equipped": {}})


## You fell again on borrowed time: it costs you days. → is there any left?
func fall_on_loan() -> bool:
	var rec: Dictionary = _fallen_book()["pc"]
	rec["until"] = int(rec["until"]) - LOAN_FALL
	rec.erase("open")
	save_kind("world", state["world"])
	_file_fallen("pc")
	_creep_fallen()
	return not tale_over()


# ── Robbed, and getting it back (BT-17) ─────────────────────────────────────
## The worst of a lost fight you live through: half the purse and the best thing that is
## in the pack and not on you, held by `by`; "" for something with no use for money.
func left_for_dead(by: String) -> String:
	var s := sheet()
	s["exhaustion"] = maxi(1, int(s.get("exhaustion", 0)))      # one: further along the engine does not enforce
	set_sheet(s)
	var lost := "" if on_loan() else robbed_by(by)      # that purse is the price of your life
	advance_time(2)
	return "You come round hours later on 1 HP, worn out: your skill rolls are at disadvantage until a long rest.%s" % (
		" The %s took %s. Beat one of their kind to get it back." % [by, lost] if lost != "" else "")


## What `by` takes off you, and the quest to get it back. → "7 gold and your rope", or ""
func robbed_by(by: String) -> String:
	var s := sheet()
	if by != "":
		var gold := ceili(int(s.get("gold", 0)) / 2.0)
		var v := inv()
		var worn: Array = v.get("equipped", {}).values().map(func(x): return str(x))
		var loose: Array = v["items"].filter(func(it): return not str(it.get("id", "")) in worn)
		loose.sort_custom(func(a, b): return Rules.item_value(str(a.get("rarity", ""))) > Rules.item_value(str(b.get("rarity", ""))))
		var rec := {"by": by, "gold": gold, "items": [], "place": here()}
		if not loose.is_empty():
			var it: Dictionary = loose[0]
			rec["items"].append(it.merged({"qty": 1}, true))
			it["qty"] = int(it.get("qty", 1)) - 1
			v["items"] = v["items"].filter(func(x): return int(x.get("qty", 1)) > 0)
			save_kind("inv", v)
		if gold > 0:
			add_gold(-gold)
		if gold > 0 or not loose.is_empty():
			var words := _loot_words(rec)      # before it is added to what they had already
			_file_taken(rec)
			return words
	return ""


func _loot_words(rec: Dictionary) -> String:
	var out: Array = ["%d %s" % [int(rec["gold"]), currency()]] if int(rec["gold"]) > 0 else []
	return " and ".join(out + rec["items"].map(func(it): return "your " + str(it["name"])))


## One quest for each kind of thief, however often they catch you.
func _file_taken(rec: Dictionary) -> void:
	var quests: Array = state["quests"] if state.get("quests") is Array else []
	var q := {}
	for x in quests:
		if x is Dictionary and x.has("taken") and str(x.get("status", "")) == "active" and str(x["taken"]["by"]) == str(rec["by"]):
			q = x
			rec["gold"] = int(rec["gold"]) + int(x["taken"]["gold"])
			rec["items"] = x["taken"]["items"] + rec["items"]
	if q.is_empty():
		quests.append(q)
	q.merge({"taken": rec, "status": "active", "title": "Get back what the %s took" % rec["by"],
		"desc": "They have %s%s. Beating any of their kind gets it back." % [_loot_words(rec), ", taken near %s" % rec["place"] if str(rec["place"]) != "" else ""]}, true)
	save_kind("quests", quests)


## You beat a `kind`. If theirs was the kind that robbed you, it is yours again. → a line, or "".
func take_back(kind: String) -> String:
	var quests: Array = state["quests"] if state.get("quests") is Array else []
	for q in quests:
		if not (q is Dictionary and q.has("taken") and str(q.get("status", "")) == "active" and str(q["taken"]["by"]).nocasecmp_to(kind) == 0):
			continue
		var rec: Dictionary = q["taken"]
		var v := inv()
		v["items"].append_array(rec["items"])
		save_kind("inv", v)
		add_gold(int(rec["gold"]))
		q["status"] = "done"
		q["desc"] = "You have it back: %s." % _loot_words(rec)
		save_kind("quests", quests)
		return "And you have back what they took: %s." % _loot_words(rec)
	return ""


func _creep_fallen() -> void:
	var today := int(clock().get("day", 1))
	for nm in _fallen_book():
		var rec: Dictionary = _fallen_book()[nm]
		if str(rec["status"]) != "waiting" or bool(rec.get("open", false)):
			continue
		if today > int(rec["until"]):
			rec["status"] = "lost"
			if randf() < TWIN_CHANCE:
				rec["twin"] = twin_name(str(sheet().get("name", "")) if nm == "pc" else nm)
			save_kind("world", state["world"])
			_file_fallen(nm, "failed", "The days ran out. %s gone for good." % ("You are" if nm == "pc" else "%s is" % nm))
			trouble_news.emit("Your borrowed time is up." if nm == "pc" else "The days have run out. %s is gone for good." % nm)
			if nm != "pc" and rec.has("twin"):
				trouble_news.emit(twin_line(nm))
		elif today == int(rec["until"]):
			trouble_news.emit("This is the last day %s can be brought back." % ("you" if nm == "pc" else nm))


## For the narrator: who is dead, and that it is not theirs to undo.
func fallen_text() -> String:
	var out: Array[String] = []
	for nm in _fallen_book():
		var rec: Dictionary = _fallen_book()[nm]
		match str(rec["status"]):
			"back":
				if int(rec["until"]) == int(clock().get("day", 1)):
					out.append("%s brought back from the dead today by %s." % ["I was" if nm == "pc" else "%s was" % nm, rite()["rite"]])
			"waiting":
				out.append("I died on day %d and walk on borrowed time: cold, half alive, and people notice. Only %s can end that." % [rec["died"], rite()["rite"]] if nm == "pc" else "%s is DEAD since day %d and is not here: no words, no deeds, no return. Only %s can bring them back, and the game says when it does." % [nm, rec["died"], rite()["rite"]])
			"lost":
				out.append("My time is up: I am DEAD for good. Tell my end, and nothing after it." if nm == "pc" else ("%s is DEAD for good, and can only be remembered." % nm) + (" They were the hero of this tale before me: what is remembered up to day %d is their doing, not mine." % int(rec["until"]) if rec.has("hero") else ""))
	for c in [sheet()] + sheet().get("companions", []):
		if c.has("twin_of"):
			out.append("%s the living %s of the dead %s: same face, same skills, not the same person." % ["I am" if not c.has("role") else "%s is" % c["name"], BORN[int(c["born"]) - 1], c["twin_of"]])
	return "THE DEAD: %s" % " ".join(out) if not out.is_empty() else ""


## A clock that has run out. It stays on the record — the fallout is real — but
## it no longer blocks a new trouble and it no longer creeps.
func trouble_spent(t: Dictionary) -> bool:
	return int(t.get("filled", 0)) >= int(t.get("size", 6))


func region_of_place(place_name: String) -> String:
	for p in places():
		if p is Dictionary and str(p.get("name", "")).nocasecmp_to(place_name) == 0:
			return str(p.get("region", ""))
	return ""


## Does the player know about this place's trouble? A record written before reach
## existed counts as known — the map was already showing it to them.
func trouble_known(place_name: String) -> Dictionary:
	var t := trouble_at(place_name)
	return t if not t.is_empty() and bool(t.get("known", true)) else {}


## THE ENGINE DECIDES WHEN WORD REACHES THE PLAYER. Called whenever the party's
## place changes and whenever a trouble starts. Emits one `trouble_news` per
## trouble learned just now, files its quest, and returns how many.
func notice_troubles() -> int:
	var book := _trouble_book()
	var at := here()
	var my_region := region_of_place(at)
	var heard := 0
	for k in book.keys():
		var t: Dictionary = book[k]
		if bool(t.get("known", true)):
			continue
		var reach := str(t.get("reach", "town"))
		var line := ""
		if str(k).nocasecmp_to(at) == 0 and (reach == "town" or trouble_spent(t)):
			line = "All of %s is talking about it: %s." % [k, t.get("what", "")]
		elif reach == "region" and my_region != "" and region_of_place(str(k)) == my_region:
			line = "Word is on every road in %s — in %s, %s." % [my_region, k, t.get("what", "")]
		if line == "":
			continue
		t["known"] = true
		heard += 1
		trouble_news.emit(line)
		_sync_trouble_quest(str(k))
	if heard > 0:
		_commit_troubles()
	return heard


## [[uncover]] — the player has found out a secret trouble outright (a confession,
## a caught conspirator). Clues are the usual road; this is the decisive one.
func uncover_trouble(place_name: String) -> String:
	var key := _trouble_key(place_name)
	if key == "":
		return "%s has no trouble to uncover" % place_name
	var t: Dictionary = _trouble_book()[key]
	if bool(t.get("known", true)):
		return ""
	t["known"] = true
	trouble_news.emit("You have uncovered what is really happening in %s: %s." % [key, t.get("what", "")])
	_sync_trouble_quest(key)
	_commit_troubles()
	return ""


## AT-18: A TOWN IS CALM THE DAY YOU ARRIVE. Asking for news started a trouble on 6
## of 8 calm turns, so every town was in crisis within a minute of walking in.
func calm_day(place_name: String) -> bool:
	var today := int(clock().get("day", 1))
	var w: Dictionary = state.get("world") if state.get("world") is Dictionary else {}
	var met: Dictionary = w.get("met") if w.get("met") is Dictionary else {}
	return today <= int(met.get(place_name, today))


func note_arrival(place_name: String) -> void:
	var w: Dictionary = state.get("world") if state.get("world") is Dictionary else {}
	var met: Dictionary = w.get("met") if w.get("met") is Dictionary else {}
	if place_name == "" or met.has(place_name):
		return
	met[place_name] = int(clock().get("day", 1))
	w["met"] = met
	save_kind("world", w)


## AT-16: the player's own words about a place. Never sent to the narrator.
func place_note(place_name: String) -> String:
	var w: Dictionary = state.get("world") if state.get("world") is Dictionary else {}
	var notes: Dictionary = w.get("place_notes") if w.get("place_notes") is Dictionary else {}
	return str(notes.get(place_name, ""))


func set_place_note(place_name: String, text: String) -> void:
	if place_name == "" or text == place_note(place_name):
		return
	var w: Dictionary = state.get("world") if state.get("world") is Dictionary else {}
	var notes: Dictionary = w.get("place_notes") if w.get("place_notes") is Dictionary else {}
	if text.strip_edges() == "":
		notes.erase(place_name)
	else:
		notes[place_name] = text
	w["place_notes"] = notes
	save_kind("world", w)


## What is going wrong here, and how far along it is. {} if nothing.
func trouble_at(place_name: String) -> Dictionary:
	var key := _trouble_key(place_name)
	return _trouble_book()[key] if key != "" else {}


## The smallest settlement tier that offers this trade.
func _tier_for_trade(knd: String) -> int:
	for t in WorldSkin.TRADE_TIERS.size():
		if WorldSkin.TRADE_TIERS[t].has(knd):
			return t
	return 0


## ── THE PLAYER ASKS A TOWN FOR SOMETHING THAT IS NOT ON ITS MAP ──────────────
##
## "Is there an apothecary here?" The GM decides whether this place has one —
## the story's call, not a lookup — and the engine decides whether the answer is
## legal: a real kind, a real ward, a name nobody else has, and a trade this
## size of settlement could plausibly carry. Propose-and-validate, the same
## shape as every other tag: the model invents inside a socket, the engine
## refuses with a reason.
##
## Returns what to tell the player. `found` says whether the map changed.
func answer_ask(town: String, query: String, said: Dictionary) -> Dictionary:
	var q := query.strip_edges()
	if q == "":
		return {"found": false, "line": ""}
	if said.is_empty() or not _ask_is_sane(said):
		# A SCHEMA CALL RUNS WITH NO SAMPLER CHAIN (LocalLLM-Tuning.md), so a bad turn
		# does not come back wrong, it comes back as rubble: measured once in five, an
		# object carrying invented keys and a paragraph of noise. Rubble is not an
		# answer, and the player gets the honest version of that.
		return {"found": false, "line": "You ask after %s, and get nowhere." % q}
	# THE SCHEMA CUTS AT ITS CEILING, mid-word: "jars of tea that c". Trim back to
	# the last sentence that finished, or to the last whole word.
	var answer := _last_sentence(str(said.get("answer", "")).strip_edges().left(240))
	var knd := str(said.get("kind", "")).to_lower()
	if bool(said.get("here", false)) and not SITE_KINDS.has(knd):
		# It said yes and could not say what the thing IS. Not an answer either.
		return {"found": false, "line": answer if answer != "" else "There is nothing like %s here." % q}
	if not bool(said.get("here", false)):
		return {"found": false, "line": answer if answer != "" else "There is nothing like %s here." % q}
	var why := add_site({
		"name": str(said.get("name", "")),
		"kind": str(said.get("kind", "landmark")),
		"ward": int(said.get("ward", -1)),
		"settlement": town,
		"lore": str(said.get("lore", "")),
	})
	if why != "":
		# The refusal is the truth the player gets, in the engine's own words —
		# "too small for a Guildhall" IS the answer to "is there a guildhall here".
		return {"found": false, "line": why}
	return {"found": true, "line": "%s %s" % [answer if answer != "" else
		"%s stands in %s." % [said.get("name", ""), town], "(It is on the map now.)"]}


## The keys an ask may carry. Anything else means the call came apart.
const ASK_KEYS := ["here", "kind", "name", "ward", "lore", "answer"]


func _last_sentence(t: String) -> String:
	var s := t.strip_edges()
	if s == "" or s.ends_with(".") or s.ends_with("!") or s.ends_with("?"):
		return s
	var cut := maxi(maxi(s.rfind("."), s.rfind("!")), s.rfind("?"))
	if cut > 40:
		return s.left(cut + 1)
	var sp := s.rfind(" ")
	return (s.left(sp) + "…") if sp > 20 else s


func _ask_is_sane(said: Dictionary) -> bool:
	for k in said.keys():
		if not ASK_KEYS.has(str(k)):
			return false
	return true


## Everything the GM has put inside one town. Empty for a town it has not touched.
func town_sites(town: String) -> Array:
	var world: Dictionary = state.get("world", {}) if state.get("world") is Dictionary else {}
	var all: Dictionary = world.get("sites") if world.get("sites") is Dictionary else {}
	return all.get(town) if all.get(town) is Array else []


## ── AT-6: KNOWING OF A PLACE IS NOT HAVING BEEN THERE ────────────────────────
##
## Fog was two-state — `seen` or hidden — and the table rule said so in as many
## words: "the map hides what you haven't walked". That collapses two different
## kinds of knowledge, and in THIS game the collapse has a specific and severe
## failure: the GM names a place in prose, the player opens the Atlas, and the
## place is not there. The map contradicts the narrator. In a game whose whole
## premise is an LLM Game Master, prose is the primary channel and the chart's
## job is to corroborate it, never to argue with it.
##
## So a place is UNKNOWN, HEARD OF, or VISITED. The precedent is exact: Baldur's
## Gate II prints "Your world map has been updated" when an NPC mentions an area
## you have never travelled to, Pillars of Eternity greys the icon of a location
## learned through dialogue, and Skyrim draws a known-unvisited marker black
## against a visited marker's white.
##
## `heard` is a plain list beside `seen`, and permanent for the same reason
## `seen` is: re-shrouding exists to hide LIVE MOVING UNITS from an opponent, and
## there is no adversary here and nothing that moves. Even RTS games keep terrain
## revealed once seen.
func hear_of(place_name: String) -> void:
	var nm := place_name.strip_edges()
	if nm == "":
		return
	var world: Dictionary = state.get("world", {}) if state.get("world") is Dictionary else {}
	var h: Array = world.get("heard") if world.get("heard") is Array else []
	if h.has(nm):
		return
	h.append(nm)
	world["heard"] = h
	save_kind("world", world)


## Has the tale mentioned this place, by any route — prose, a tag, or a road?
## Visiting implies hearing of: a save written before `heard` existed carries a
## `seen` list and no `heard` at all, and a place the player has STOOD IN must
## never come back as a rumour because the format changed under them.
func heard_of(place_name: String) -> bool:
	var world: Dictionary = state.get("world", {}) if state.get("world") is Dictionary else {}
	var h: Array = world.get("heard") if world.get("heard") is Array else []
	var sn: Array = world.get("seen") if world.get("seen") is Array else []
	return h.has(place_name) or sn.has(place_name) or str(world.get("here", "")) == place_name


func visited(place_name: String) -> bool:
	var world: Dictionary = state.get("world", {}) if state.get("world") is Dictionary else {}
	var sn: Array = world.get("seen") if world.get("seen") is Array else []
	return sn.has(place_name) or str(world.get("here", "")) == place_name


## THE GM CREATES A REGION. Rare on purpose — see Rules.SCOPE_LEVEL.
##
## A new region is the frontier opening, which should be an event in the story
## rather than a Tuesday. Gating it at `far` is what makes it feel earned; the
## alternative (regions on demand at any level) is how a chart becomes noise.
func add_region(spec: Dictionary) -> String:
	var nm := str(spec.get("name", "")).strip_edges()
	if nm == "":
		return "a region needs a name"
	for r in regions():
		if r is Dictionary and str(r.get("name", "")).nocasecmp_to(nm) == 0:
			return "%s is already charted" % nm
	var lv := int(sheet().get("level", 1))
	if not Rules.scope_allowed("far", lv):
		return "the frontier is out of reach for now (a new region needs level %d)" % int(Rules.SCOPE_LEVEL["far"])
	var world: Dictionary = state.get("world", {}) if state.get("world") is Dictionary else {}
	var rs: Array = world.get("regions") if world.get("regions") is Array else []
	var p := Rules.region_position(nm, rs.size(), rs.size() + 1, world_id())
	rs.append({"name": nm, "lore": str(spec.get("lore", "")),
		"biome": str(spec.get("biome", "")), "x": p.x, "y": p.y, "origin": "gm"})
	world["regions"] = rs
	save_kind("world", world)
	return ""


## Is there anyone HERE to trade with?
##
## R8-15 — the pack offered "Sell — 3 silver" inside a sealed barrow four days'
## walk from the nearest keeper. The shop system already gates on a location
## carrying a `shop`; the sell affordance simply never asked.
func shop_here() -> bool:
	var h := here()
	if h == "":
		return false
	for l in places():
		if l is Dictionary and str(l.get("name", "")) == h and str(l.get("shop", "")) != "":
			return true
	return false


func clock_text() -> String:
	var c := clock()
	var wx := (", under " + str(c["wx"]["name"])) if c.get("wx") is Dictionary else ""
	return "In-world time: %s, day %d of the adventure%s. Keep time's passage and weather consistent and let them color the scene (light, who's about, what's open)." % [
		TIMES[clampi(int(c.get("ti", 0)), 0, TIMES.size() - 1)], int(c.get("day", 1)), wx]


# ── Rests (ports of _shortRest / _longRest) ─────────────────────────────────
## → {note: player-visible line, gm: bracketed instruction for the GM}
func short_rest() -> Dictionary:
	var s := sheet()
	var pool := int(s.get("level", 1))
	var used := int(s.get("hitDiceUsed", 0))
	var con := Rules.ability_mod(int(s["abilities"].get("CON", 10)))
	var heal := 0
	var note: String
	var why := ""
	if int(s.get("hp", 0)) >= int(s["hpMax"]):
		# R8-08 — the rest fired at 12/12, reported "recover 4 HP, now 12/12" and
		# left the pool at 0/1. A Hit Die is the only healing a level-1 hero owns;
		# never spend one for nothing. Resting unhurt is still a rest — the hour
		# passes, features recharge — it just costs no dice.
		note = "*You take an hour's rest. Unhurt already, you keep your Hit Dice — %d/%d still in hand.*" % [pool - used, pool]
		why = " though I am unhurt and spend no Hit Dice"
	elif used < pool:
		var die := int(s.get("hitDie", 8))
		heal = maxi(1, randi_range(1, die) + con)
		s["hp"] = mini(int(s["hpMax"]), int(s.get("hp", 0)) + heal)
		s["hitDiceUsed"] = used + 1
		note = "*You take a short rest — spend a Hit Die (d%d%+d CON) and recover **%d HP**, now %d/%d. Hit Dice left: %d/%d.*" % [
			die, con, heal, int(s["hp"]), int(s["hpMax"]), pool - int(s["hitDiceUsed"]), pool]
		why = ", recovering %d HP" % heal
	else:
		note = "*You rest an hour, but you're out of Hit Dice (%d/%d spent) — a long rest is what you need to heal.*" % [pool, pool]
		why = " but I am out of Hit Dice"
	var share := _mana_on_short_rest(s)
	if share > 0.0 and int(s["mana"]) < Rules.mana_max(s):
		s["mana"] = mini(Rules.mana_max(s), int(s["mana"]) + ceili(Rules.mana_max(s) * share))
		note = note.trim_suffix("*") + " Your %s: %d/%d.*" % [mana_word(), int(s["mana"]), Rules.mana_max(s)]
	if int(s["stamina"]) < Rules.stamina_max(s):
		s["stamina"] = Rules.stamina_max(s)
		note = note.trim_suffix("*") + " Your %s is back.*" % stamina_word()
	_rest_companions(s, 0.5)
	set_sheet(s)
	_recharge_features("short")
	advance_time(1)
	var gm := "[I take a short rest%s.%s Briefly narrate the pause, then continue.]" % [why, here_pin()]
	return {"note": note, "gm": gm}


## Who gets magic back from an hour's rest, and how much of it.
func _mana_on_short_rest(s: Dictionary) -> float:
	if s.get("features", []).any(func(f): return str(f).begins_with("Pact Magic")):
		return 0.5
	return 0.25 if str(s.get("subclass", "")) == "Circle of the Land" or s.get("features", []).any(func(f): return str(f).begins_with("Arcane Recovery")) else 0.0


## Those who travel with you rest when you do. Nothing healed them before, which
## did not matter while nothing in a fight could hit them; now it can.
func _rest_companions(s: Dictionary, share: float) -> void:
	for cmp in s.get("companions", []):
		var full := int(cmp.get("hpMax", 1))
		var hp := int(cmp.get("hp", full))
		cmp["hp"] = mini(full, hp + ceili((full - hp) * share))


func long_rest() -> Dictionary:
	var s := sheet()
	# The night is not guaranteed, and WHERE you lie down decides how likely that
	# is. This was a flat 1-in-4 anywhere, so a tavern bed and an opened barrow
	# carried the same risk — two rests in a tomb with a hostile figure watching
	# passed without incident (CN-3). Rules owns the odds; this owns the night.
	var risk: Dictionary = Rules.rest_risk(world_id(), here())
	var interrupted := randf() < float(risk["risk"])
	if interrupted:
		s["hp"] = mini(int(s["hpMax"]), int(s.get("hp", 0)) + maxi(1, ceili((int(s["hpMax"]) - int(s.get("hp", 0))) / 2.0)))
		s["hitDiceUsed"] = maxi(0, int(s.get("hitDiceUsed", 0)) - ceili(int(s.get("level", 1)) / 2.0))
	else:
		s["hp"] = int(s["hpMax"])
		s["conditions"] = []
		s["concentration"] = null
		s["hitDiceUsed"] = 0
	s["mana"] = Rules.mana_max(s)
	s["stamina"] = Rules.stamina_max(s)
	if int(s.get("exhaustion", 0)) > 0:
		s["exhaustion"] = int(s["exhaustion"]) - 1
	_rest_companions(s, 0.5 if interrupted else 1.0)
	set_sheet(s)
	_recharge_features("long")
	var c := clock()
	# PS-4 — A LONG REST IS EIGHT HOURS, NOT "UNTIL DAWN".
	#
	# This advanced to the next Dawn from wherever you were, so a rest begun at
	# Midday burned the entire afternoon, evening and night and handed back a
	# fresh day. There was no way to rest and keep the day you were having —
	# which also meant every rest reset the clock to the same hour, so time of
	# day stopped meaning anything across a campaign.
	#
	# Seven steps make a day here, so three is about eight hours. Rest at
	# Midday and you wake at Nightfall with the day still yours; rest at Dusk
	# and you wake at Dawn as before, because that is where three steps land.
	advance_time(LONG_REST_STEPS)
	var woke: String = TIMES[clampi(int(clock().get("ti", 0)), 0, TIMES.size() - 1)]
	var note := ("*You make camp — but something finds you in the night. You wake half-rested at %d/%d HP.*" % [int(s["hp"]), int(s["hpMax"])]) if interrupted \
		else ("*You make camp and sleep. You wake at %s, %s — %d/%d HP.*" % [woke.to_lower(), "as whole as borrowed time allows" if on_loan() else "fully restored", int(s["hp"]), int(s["hpMax"])])
	var gm := ("[My rest is interrupted in the night — I slept %s, so run a short encounter that fits that ground.%s I woke at %d/%d HP, only half-rested. Open on the moment I startle awake.]" % [str(risk["shelter"]), here_pin(), int(s["hp"]), int(s["hpMax"])]) if interrupted \
		else ("[I take a long rest, %s, and wake at %s fully healed.%s Narrate the waking and what has changed while I slept, then continue.]" % [str(risk["shelter"]), woke.to_lower(), here_pin()])
	return {"note": note, "gm": gm}
