extends Node
## Rules — deterministic dice + check resolution, ported from characterStudio.js.
## The LLM never rolls; it asks (via tags), we resolve, it narrates.

const ABILITIES := ["STR", "DEX", "CON", "INT", "WIS", "CHA"]
const AB_NAME := {
	"STR": "Strength", "DEX": "Dexterity", "CON": "Constitution",
	"INT": "Intelligence", "WIS": "Wisdom", "CHA": "Charisma",
}
const SKILL2AB := {
	"athletics": "STR", "acrobatics": "DEX", "sleight of hand": "DEX", "stealth": "DEX",
	"arcana": "INT", "history": "INT", "investigation": "INT", "nature": "INT", "religion": "INT",
	"animal handling": "WIS", "insight": "WIS", "medicine": "WIS", "perception": "WIS", "survival": "WIS",
	"deception": "CHA", "intimidation": "CHA", "performance": "CHA", "persuasion": "CHA",
}

# Extracted game data (scripts/extract_studio_data.mjs → res://data/*.json):
# tables = classes/heritages/conditions/feats/…, spells + bestiary separate.
var tables: Dictionary = {}
var spells: Array = []
var bestiary: Array = []


var worlds_json: Dictionary = {}
var class_lore: Dictionary = {}


func _ready() -> void:
	tables = _load_json("res://data/tables.json")
	spells = _load_json("res://data/spells.json").get("spells", [])
	bestiary = _load_json("res://data/bestiary.json").get("entries", [])
	worlds_json = _load_json("res://data/worlds.json")
	class_lore = _load_json("res://data/class_lore.json")


func builtin_worlds() -> Array:
	return worlds_json.get("worlds", [])


func world_stories(wid: String) -> Array:
	return worlds_json.get("stories", {}).get(wid, [])


func world_locations(wid: String) -> Array:
	return worlds_json.get("locations", {}).get(wid, [])


## The regions a SHIPPED world is divided into. A forged world carries its own
## (the Worldsmith authors them); these are the hand-written ones for the six
## that ship, so the GM's place-creation has somewhere to attach in the worlds
## people actually play rather than only in worlds they forge themselves.
func world_regions(wid: String) -> Array:
	return worlds_json.get("regions", {}).get(wid, [])


## The named roads a SHIPPED world begins with. Empty for every world today —
## the chart infers a web from proximity and that still works — but a road named
## here is a road the story can close, and one a player can be turned back from.
func world_roads(wid: String) -> Array:
	return worlds_json.get("roads", {}).get(wid, [])


## The save-slot id for one tale in one world. Every caller used to read
## `story.slug` with "freeroam" as the fallback — but the built-in stories in
## worlds.json carry a title and NO slug, so every tale in a world collapsed
## onto "dm-<world>-freeroam": one save, one GM session and one chronicle
## shared by all of them, and picking a different tale changed nothing. Fall
## back to the title before surrendering to "freeroam" (which now means only
## Free Roam itself).
func adventure_id(world_id: String, story: Dictionary) -> String:
	var slug := str(story.get("slug", "")).strip_edges()
	if slug == "":
		slug = str(story.get("title", "")).to_lower().replace(" ", "-").validate_filename()
	if slug == "":
		slug = "freeroam"
	return "dm-%s-%s" % [world_id.validate_filename(), slug]


func _load_json(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func spell_named(nm: String) -> Dictionary:
	var want := nm.strip_edges()
	for sp in spells:
		if str(sp.get("name", "")).nocasecmp_to(want) == 0:
			return sp
	# "Firebolt" and "fire-bolt" are still Fire Bolt — match with spacing stripped.
	var squeezed := want.to_lower().replace(" ", "").replace("-", "")
	for sp in spells:
		if str(sp.get("name", "")).to_lower().replace(" ", "").replace("-", "") == squeezed:
			return sp
	return {}


# ── Items (ports of _weaponDie / _armorAcBonus / _mkItem / _itemValue) ──────
var _weapon_re := RegEx.create_from_string("(?i)dagger|knife|sickle|dart|greatsword|greataxe|maul|halberd|glaive|pike|claymore|longsword|battleaxe|warhammer|morningstar|flail|longbow|trident|crossbow|broadsword|shortsword|scimitar|rapier|shortbow|handaxe|mace|spear|whip|club|staff|quarterstaff|sword|axe|bow|blade|pistol|rifle|blaster")
var _shield_re := RegEx.create_from_string("(?i)shield|buckler")
var _armor_re := RegEx.create_from_string("(?i)plate|chain ?mail|chain shirt|splint|banded|scale|brigandine|ring mail|hide armor|leather|padded|studded|breastplate|armor|cuirass")


func weapon_die(nm: String) -> String:
	var n := nm.to_lower()
	for pat in [["dagger|knife|sickle|dart|\\bfists?\\b", "1d4"], ["greatsword|greataxe|maul|halberd|glaive|pike|claymore", "1d12"],
			["longsword|battleaxe|warhammer|morningstar|flail|longbow|trident|crossbow|broadsword", "1d8"]]:
		if RegEx.create_from_string("(?i)" + pat[0]).search(n):
			return pat[1]
	return "1d6"


func armor_ac_bonus(nm: String) -> int:
	var n := nm.to_lower()
	for pat in [["full plate|^plate|plate armor", 6], ["half.?plate|breastplate|chain ?mail|splint|banded", 4],
			["scale|chain shirt|brigandine|ring mail|hide", 3], ["leather|padded|studded", 2],
			["shield|buckler", 2], ["cloak|robe|cloth", 1]]:
		if RegEx.create_from_string("(?i)" + str(pat[0])).search(n):
			return pat[1]
	return 2


## ── Heritage size and body ────────────────────────────────────────────────
##
## SIZE is a rules category; BODY is a render profile. Keeping them apart is the
## point, and the Dwarf is why: mechanically **Medium** in 5e, but visibly short
## and broad. Conflate them and you get either a Dwarf that plays as Small
## (wrong rules) or one drawn at Human height (wrong look).

## Fallback for anything with no heritage entry — monsters, homebrew, reskins.
## This pattern used to be the ONLY test, inline in combat.gd, which meant a
## world that renamed Halfling silently made them Medium and lost the
## heavy-weapon rule. Data wins now; this only catches what the table has never
## heard of.
## HOW SAFE IS IT TO SLEEP HERE?
##
## CN-3 — two long rests inside an opened barrow, a hostile figure watching, and
## nothing happened either night: the interrupt was a flat 1-in-4 wherever you
## lay down, so a tavern bed and a monster's tomb carried identical risk. Where
## you sleep is the single most obvious thing a rest should care about.
##
## Keyed on the location `kind` the worlds already carry. Unknown or unnamed is
## treated as the wilds, because "I don't know where I am" is not a safe bed.
const REST_RISK := {
	"tavern": 0.05, "home": 0.05, "settlement": 0.08, "shop": 0.10,
	"landmark": 0.25, "ruin": 0.45, "wilds": 0.40,
}
const REST_RISK_UNKNOWN := 0.35


## The chance a long rest is interrupted in this place, and the reason, so the GM
## can run an encounter that fits the ground rather than a generic ambush.
func rest_risk(world_id_: String, here: String) -> Dictionary:
	if here == "":
		return {"risk": REST_RISK_UNKNOWN, "kind": "", "shelter": "in the open, with no roof you trust"}
	for l in world_locations(world_id_):
		if l is Dictionary and str(l.get("name", "")) == here:
			var k := str(l.get("kind", ""))
			if REST_RISK.has(k):
				return {"risk": float(REST_RISK[k]), "kind": k, "shelter": _shelter_word(k)}
			break
	return {"risk": REST_RISK_UNKNOWN, "kind": "", "shelter": "somewhere you do not know well"}


func _shelter_word(kind: String) -> String:
	match kind:
		"tavern": return "under a roof, among people"
		"home": return "somewhere you are welcome"
		"settlement": return "inside a settlement's walls"
		"shop": return "on someone else's floor"
		"landmark": return "at a place others also know how to find"
		"ruin": return "inside a ruin that something else may still consider home"
		"wilds": return "in the open wilds"
	return "somewhere you do not know well"


## ── Roads ────────────────────────────────────────────────────────────────────
## What a named road DOES, so an edge on the chart is a rule and not an
## illustration. `cost` multiplies the journey's hours; `peril` is the chance the
## road meets you with something.
##
## The default when two places have no named road between them is `open` — 1.0
## and the 0.20 the game already used. That is deliberate: roads MODIFY travel,
## they never gate it. Requiring a road to move would let a GM that forgot to
## build one strand the player in a room with no doors, and "the model forgot" is
## not a failure mode the engine may have.
##
## `blocked` is the single exception, and it refuses out loud with a reason.
const ROAD := {
	"open":      {"cost": 1.0, "peril": 0.20, "col": "ink_soft",     "why": "open"},
	"hard":      {"cost": 1.7, "peril": 0.30, "col": "ink_dim",      "why": "slow going"},
	"dangerous": {"cost": 1.0, "peril": 0.60, "col": "ember",        "why": "dangerous"},
	"blocked":   {"cost": 0.0, "peril": 0.00, "col": "danger",       "why": "impassable"},
}
const ROAD_DEFAULT := "open"


func road_rule(state: String) -> Dictionary:
	return ROAD.get(state, ROAD[ROAD_DEFAULT])


func road_states() -> Array:
	return ROAD.keys()


## ── THE BODY THE PLAYER CHOOSES ──────────────────────────────────────────────
## Heritage and sex set a starting shape; these are what the player moves on top
## of it. Each knob reads 0–100 with **50 as "whatever your heritage says"**, so
## a Dwarf who touches nothing is still short and broad — the knobs modify the
## profile, they never replace it. Same rule `body_profile` already applies to
## sex, for the same reason.
##
## `span` is how far the knob can push the underlying factor either way. Kept
## modest on purpose: a slider that can make any heritage into any other makes
## heritage meaningless, and the geometry stops deforming cleanly well before
## the extremes anyway.
const BUILD_KNOBS := {
	"height": {"label": "Height",  "span": 0.14, "hint": "shorter · taller"},
	"build":  {"label": "Build",   "span": 0.18, "hint": "lean · powerful"},
	"frame":  {"label": "Frame",   "span": 0.16, "hint": "narrow · broad shoulders"},
	"weight": {"label": "Weight",  "span": 0.18, "hint": "spare · heavy"},
	# ── SOFT TISSUE ──────────────────────────────────────────────────────────
	# The four above move BONES THAT ALREADY EXIST, and a bone is a lever: a
	# little goes a long way, because it drags a whole limb or a whole ribcage.
	# These three move bones added for the purpose (scripts/add_jiggle_bones.py),
	# each of which owns a hand-sized patch of flesh and nothing else — so the
	# same 0.16 span that broadens a torso convincingly is invisible on a bust.
	# 0.45 is the swell you can actually see, measured off a render sweep, and
	# it reaches genuinely flat at 0 and genuinely full at 100.
	"chest":  {"label": "Chest",   "span": 0.45, "hint": "flat · full"},
	"seat":   {"label": "Seat",    "span": 0.45, "hint": "flat · full"},
	"belly":  {"label": "Belly",   "span": 0.45, "hint": "trim · soft"},
}
const BUILD_NEUTRAL := 50


## A knob's 0–100 reading as a multiplier around 1.0.
func build_factor(knob: String, value: int) -> float:
	var span := float(BUILD_KNOBS.get(knob, {}).get("span", 0.15))
	return 1.0 + (clampf(float(value), 0.0, 100.0) - float(BUILD_NEUTRAL)) / float(BUILD_NEUTRAL) * span


## The FINAL shape of one hero: heritage, then sex, then the player's own hand.
## Returns the same keys `body_profile` does plus the knob-driven ones, so a
## renderer has one dictionary to read and no idea where any of it came from.
func hero_body(sheet: Dictionary) -> Dictionary:
	var out := body_profile(str(sheet.get("race", "Human")), str(sheet.get("sex", "")))
	var knobs = sheet.get("build")
	if not (knobs is Dictionary):
		knobs = {}
	# height and girth already carry heritage+sex, so the knob MULTIPLIES rather
	# than overwrites — this is what keeps a heavy Halfling still a Halfling.
	out["height"] = float(out.get("height", 1.0)) * build_factor("height", int(knobs.get("height", BUILD_NEUTRAL)))
	out["girth"] = float(out.get("girth", 1.0)) * build_factor("weight", int(knobs.get("weight", BUILD_NEUTRAL)))
	out["shoulder"] = float(out.get("shoulder", 1.0)) * build_factor("frame", int(knobs.get("frame", BUILD_NEUTRAL)))
	out["torso"] = build_factor("build", int(knobs.get("build", BUILD_NEUTRAL)))
	out["chest"] = build_factor("chest", int(knobs.get("chest", BUILD_NEUTRAL)))
	out["seat"] = build_factor("seat", int(knobs.get("seat", BUILD_NEUTRAL)))
	out["belly"] = build_factor("belly", int(knobs.get("belly", BUILD_NEUTRAL)))
	return out


## A fresh hero's knobs: every one neutral, so an untouched hero is exactly what
## their heritage and sex describe.
func default_build() -> Dictionary:
	var out := {}
	for k in BUILD_KNOBS:
		out[k] = BUILD_NEUTRAL
	return out


const SMALL_NAME_HINT := "(?i)halfling|gnome|goblin|kobold|imp|sprite|fairy|pixie|homunculus"

const DEFAULT_BODY := {"height": 1.0, "girth": 1.0, "head": 1.0, "leg": 1.0, "arm": 1.0}


func heritage(race: String) -> Dictionary:
	var h = tables.get("heritages", {}).get(race, {})
	return h if h is Dictionary else {}


## "small" | "medium". Anything larger belongs to the bestiary, not a heritage.
func heritage_size(race: String) -> String:
	var sz := str(heritage(race).get("size", ""))
	if sz != "":
		return sz
	return "small" if RegEx.create_from_string(SMALL_NAME_HINT).search(race) != null else "medium"


func is_small(race: String) -> bool:
	return heritage_size(race) == "small"


## Bone-scale multipliers for the ONE shared skeleton. Race and sex are data
## here, never separate geometry — equipment is skinned to the same bones, so it
## follows the scaling for free. That is why nine heritages times two sexes does
## not mean eighteen armour sets.
func body_profile(race: String, sex := "") -> Dictionary:
	var out := DEFAULT_BODY.duplicate()
	var b = heritage(race).get("body", {})
	if b is Dictionary:
		for k in out:
			out[k] = float(b.get(k, out[k]))
	var sx = tables.get("body_sexes", {}).get(sex, {})
	if sx is Dictionary and not sx.is_empty():
		# Sex modifies the heritage profile rather than replacing it — a female
		# dwarf is still short and broad.
		out["height"] *= float(sx.get("height", 1.0))
		out["girth"] *= float(sx.get("girth", 1.0))
		out["shoulder"] = float(sx.get("shoulder", 1.0))
		out["hip"] = float(sx.get("hip", 1.0))
	return out


## Which authored body an armour piece is fitted against. Equipment multiplies by
## TIER, not by race — see godot/docs/CharacterRender.md.
func body_tier(race: String) -> String:
	return str(heritage(race).get("tier", "regular"))


## EVERY CLASS FEATURE A HERO OF THIS LEVEL HAS EARNED.
##
## PS-1 — a level-1 Fighter had no class features at all. The forge wrote the
## HERITAGE traits into `sheet.features`, the sheet rendered that list under the
## header "Class Features", and the Story page rendered the same traits again
## from the heritage table: mislabelled in one place, duplicated in the other,
## and Second Wind nowhere. Level-up only ever granted features for the level
## just reached, so level 1's were lost the moment the hero was forged.
##
## The data was there the whole time (tables.json class_features."Fighter"."1").
## Nothing asked for it.
func class_features_upto(cls: String, level: int) -> Array:
	var out: Array = []
	var by_level: Dictionary = tables.get("class_features", {}).get(cls, {})
	for l in range(1, maxi(1, level) + 1):
		for f in by_level.get(str(l), []):
			var name := str(f)
			if not out.has(name):
				out.append(name)
	return out


# ── Geography: scope, regions, and where a new place lands ──────────────────
## THE WORLD GROWS, BUT NOT ANYWHERE AND NOT ALL AT ONCE.
##
## The GM is the world's mini-god: when the story walks somewhere nobody planned,
## a place should come into being. The engine's job is not to stop that — it is
## to keep it honest. Three constraints, and only three, because they are the
## only ones this game can actually check:
##
##   REGISTER — a space world gets a moon, not a hamlet. Carried by the world's
##              family and its reskins; nothing here needs to re-derive it.
##   BIOME    — one of the six the compiler already bakes art for. A place whose
##              biome is not in that set has no picture and never will.
##   DISTANCE — a number, owned here.
##
## Deliberately NOT checked: geological plausibility. There is no terrain model —
## x/y are percentages of a painted chart, not positions on ground. Enforcing
## "a fjord may not border a desert" would be the same drawn lie as a scale bar.

## How far a quest may reach, and the level that earns it.
##
## Scope belongs to the QUEST, not to the player's level: if distance were a
## function of level the world would inflate on a schedule, every campaign
## expanding at the same rate regardless of its story. The GM proposes a scope;
## this table says whether the party has earned it. Same boundary as everywhere
## else — the model proposes, the engine disposes.
const SCOPE_LEVEL := {"local": 1, "regional": 3, "far": 7}
## Chart-percent distance a place of each scope sits from its region's heart.
const SCOPE_RING := {"local": 9.0, "regional": 22.0, "far": 38.0}
## Time steps a journey of each scope costs. Travel used to be one tick to
## anywhere, so crossing a realm cost what crossing a street did.
const SCOPE_TIME := {"local": 1, "regional": 3, "far": 6}

## Past this many places, a region is full and the GM must reuse or nest rather
## than add. The danger with a GM that CAN create places is not distance, it is
## density: one new place a session and twenty sessions later the chart is noise.
const REGION_PLACE_CAP := 8


func scope_allowed(scope: String, level: int) -> bool:
	return level >= int(SCOPE_LEVEL.get(scope, 99))


## The furthest scope this party has earned — what the GM is told it may use.
func scope_for_level(level: int) -> String:
	var best := "local"
	for s in SCOPE_LEVEL:
		if level >= int(SCOPE_LEVEL[s]) and float(SCOPE_RING[s]) > float(SCOPE_RING[best]):
			best = str(s)
	return best


## Positions are pure functions of their inputs, so they are memoised rather than
## recomputed. `mini_map._draw` calls `GameState.places()` EVERY FRAME, and
## places() positions every place that has no coordinates — a terrain search per
## place per frame would be roughly 170k score() calls a second.
var _pos_memo := {}


## WHERE A NEW PLACE LANDS.
##
## THE RING SAYS HOW FAR OUT; THE GROUND SAYS WHERE ON IT.
##
## This used to be `hash(name)` alone: an angle and a radius, with a little
## jitter. Deterministic, which was the point, and completely blind to the world
## — so a fishing village could land on a mountaintop and a keep in the sea, and
## nothing could notice, because nothing compared a pin to the ground beneath it.
## Measured 2026-08-26: three of the twenty hand-authored pins stood in open
## water and Saltmarsh, which is 46 % sea, placed all three of its places by hash.
##
## Now the scope ring still decides the BAND a place sits in — that is a fact
## about the story's reach, not about geography — and `WorldTerrain.score` picks
## the cell within that band. A tavern takes the coast, a landmark the high
## ground, a ruin the drowned shoal.
##
## The tie-break is hashed per (name, cell) rather than a spacing pass over
## already-placed pins. Two places of the same kind in the same region would
## otherwise both take the single best-scoring cell and stack on top of each
## other; a spacing term would fix that too, but it would make the answer depend
## on WHAT ELSE has been placed, which is exactly what stops this being a pure
## function and therefore memoisable. `self_check` asserts no two places share a
## cell, which is the property the spacing term would have been bought for.
##
## The model is never asked for coordinates. It is bad at them, they carry no
## meaning it can reason about, and a wrong number here is invisible until the
## chart looks wrong.
func place_position(place_name: String, scope: String, region_at: Vector2,
		kind := "", wid := "") -> Vector2:
	var key := "p|%s|%s|%s|%s|%.1f,%.1f" % [wid, place_name, scope, kind, region_at.x, region_at.y]
	if _pos_memo.has(key):
		return _pos_memo[key]
	var ring := float(SCOPE_RING.get(scope, 9.0))
	var out := _ring_position(place_name, ring, region_at)
	if wid != "":
		var ter := WorldTerrain.for_world(wid)
		var h: int = absi(hash(place_name))
		var best := -INF
		# Pass one: inside the scope band. Pass two, only if nothing there scored
		# — a region whose heart sits offshore has no suitable band, and falling
		# back to the blind ring would put the place in the sea, which is the
		# whole defect.
		for pass_n in 2:
			var near: float = ring * 0.35 if pass_n == 0 else 0.0
			var far: float = ring * 1.5 if pass_n == 0 else 200.0
			for cy in WorldTerrain.H:
				for cx in WorldTerrain.W:
					var c := Vector2i(cx, cy)
					var pct := ter.pct_of(c)
					var d := pct.distance_to(region_at)
					if d < near or d > far:
						continue
					var sc := ter.score(kind, c)
					if sc <= 0.0:
						continue
					sc += float((h ^ (cx * 73856093) ^ (cy * 19349663)) % 1000) / 1000.0 * 0.35
					if sc > best:
						best = sc
						out = pct
			if best > -INF:
				break
	out = Vector2(clampf(out.x, 6.0, 94.0), clampf(out.y, 8.0, 92.0))
	_pos_memo[key] = out
	return out


## The old blind ring — kept as the answer when there is no world to ask, which
## is every caller that has not been given one and the tests that predate terrain.
func _ring_position(place_name: String, ring: float, region_at: Vector2) -> Vector2:
	var h: int = absi(hash(place_name))
	var ang := float(h % 3600) / 3600.0 * TAU
	var r := ring * (0.72 + 0.56 * float((h >> 12) % 100) / 100.0)
	return region_at + Vector2(cos(ang), sin(ang)) * r


## Where a REGION sits. Regions spread around the chart's heart rather than
## clustering, because they are the coarse structure everything else hangs on —
## so the SPOKE still decides the direction, and the ground decides how far along
## it the region's heart lands. A region centred in open water would drag every
## place it holds out to sea with it.
func region_position(region_name: String, index: int, total: int, wid := "") -> Vector2:
	var key := "r|%s|%s|%d|%d" % [wid, region_name, index, total]
	if _pos_memo.has(key):
		return _pos_memo[key]
	var h: int = absi(hash(region_name))
	var span := maxi(total, 1)
	var ang := (float(index) / float(span)) * TAU + float(h % 100) / 100.0 * 0.6
	var dir := Vector2(cos(ang), sin(ang))
	var out := Vector2(50.0, 50.0) + dir * (20.0 + float(h % 14))
	if wid != "":
		var ter := WorldTerrain.for_world(wid)
		var best := -INF
		# Along the spoke, and a little either side of it, at the radii regions
		# have always used. A region wants habitable ground at its heart, which is
		# what the settlement score already means.
		for step in 26:
			var r := 12.0 + float(step) * 1.4
			for off in [-0.30, -0.15, 0.0, 0.15, 0.30]:
				var a2 := ang + float(off)
				var pct := Vector2(50.0, 50.0) + Vector2(cos(a2), sin(a2)) * r
				var c := ter.cell_of(pct)
				var sc := ter.score("settlement", c)
				if sc <= 0.0:
					continue
				sc += float((h ^ (step * 83492791)) % 1000) / 1000.0 * 0.20
				if sc > best:
					best = sc
					out = pct
	out = Vector2(clampf(out.x, 12.0, 88.0), clampf(out.y, 14.0, 86.0))
	_pos_memo[key] = out
	return out


## UI-7 — NAME THE SILHOUETTE, using only the item's own words.
##
## A diffusion model given "Shortblade" has nothing to hold: the word is not a
## real object, so it falls back to its prior for "blade" and draws a cruciform
## arming sword — which is precisely the reported bug. Told the shape, it draws
## the shape.
##
## Every clause here is derived from a word already IN the name. Nothing is
## invented about the item, so this cannot contradict what the item is; it can
## only stop the model guessing. An unmatched name returns "" and the prompt is
## unchanged, because a wrong shape would be worse than no shape.
## NO SIZE WORDS. This list held "short", "great" and "long" and they did two
## kinds of damage, both measured on 2026-08-04.
##
## First, they did not work. An icon is ONE object centred on an empty
## background: there is no forearm in frame and no sword to be shorter than, so
## there is nothing to measure against. Three strategies were rendered for
## "Shortblade" — the relative clause, "a gladius: a short broad stabbing
## sword", and "a wakizashi" — and all three came back a full-length sword. The
## last drew TWO of them. Naming a real short-sword class does not help; the
## model has one strong prior for "sword" and it wins.
##
## Second, and far worse, they matched BEFORE the category noun and shadowed it.
## `Shortbow` resolved to "a SHORT blade", `Longbow` to "a long straight blade",
## `Great Axe` to "an oversized two-handed weapon" and `Long Spear` to a blade
## again. The clause added to stop wrong silhouettes was the thing producing
## them, on four of the commonest names in the game.
##
## So every entry left is a CATEGORY — an object the model can draw because it
## is a thing, not a comparison. Size within a category is the ceiling, and it
## is written down in KnownIssues rather than papered over with a clause that
## reads as though it works.
const SHAPE_WORDS := [
	["dagger", "a small dagger, blade no longer than a hand"],
	["knife", "a small knife"],
	["axe", "an axe: a single bit on a haft"],
	["hammer", "a hammer: a blunt head on a haft"],
	["maul", "a heavy two-handed hammer"],
	["mace", "a mace: a flanged head on a short haft"],
	["spear", "a spear: a point on a long shaft"],
	["bow", "a curved bow, strung"],
	["staff", "a long straight wooden staff"],
	["wand", "a short slender wand"],
	["shield", "a shield seen face-on"],
	["helm", "a helmet, empty, seen three-quarter"],
	["boot", "a pair of boots"],
	["cloak", "a hanging cloak"],
	["ring", "a single finger ring"],
	["potion", "a small stoppered glass bottle"],
	["scroll", "a rolled parchment scroll"],
]


func shape_clause(item_name: String) -> String:
	var low := item_name.to_lower()
	for pair in SHAPE_WORDS:
		if low.find(str(pair[0])) >= 0:
			return str(pair[1])
	return ""


## WHAT EVERY ADVENTURER CARRIES, whatever their class or world.
##
## PS-2 — a forged hero started with a weapon and nothing else: no armour, no
## pack, no rations. Two paths produce a starting kit and both could legitimately
## return one item — a compiled world whose asset language happened to invent no
## armour forms yields `[weapon]`, and neither path has ever granted sundries at
## all. So this is a FLOOR under both rather than a fix to either.
##
## Family-flavoured, because a cyberpunk runner does not carry a tinderbox.
func starting_sundries(fam: String) -> Array:
	var by_fam: Dictionary = tables.get("starting_sundries", {})
	var got = by_fam.get(fam, by_fam.get("_", []))
	return got if got is Array else []


## The gear a hero is still missing after their kit was applied: a weapon, body
## armour, and any sundry they do not already carry. Names only — the caller
## decides how they enter the pack.
func kit_gaps(items: Array, fam: String) -> Array:
	var have_type := {}
	var have_name := {}
	for it in items:
		if not (it is Dictionary):
			continue
		have_type[str(it.get("type", ""))] = true
		have_name[str(it.get("name", "")).to_lower()] = true
	var out: Array = []
	if not have_type.has("weapon"):
		out.append("Club")            # humble, but a hero is never unarmed
	if not have_type.has("armor"):
		out.append("Traveler's Leathers")
	for nm in starting_sundries(fam):
		if not have_name.has(str(nm).to_lower()):
			out.append(str(nm))
	return out


## Extra meshes parented to a bone (ears, horns, tail, snout). These do not
## affect armour fitting — the one real exception is helm versus horns.
func heritage_features(race: String) -> Array:
	var f = heritage(race).get("features", [])
	return f if f is Array else []


## The doll `look` a heritage implies — the missing wire between the table and
## the rig (PY-21). `heritage_features()` above has declared `["horns", "tail"]`
## for a Tiefling since it was written and had **no callers at all**, while
## `modular_doll` carried four horn styles and a tail in both sexes, grown on
## purpose by `scripts/author_horns.py` because no free pack ships them. So a
## Tiefling previewed in the forge as a plain human, and the 2D portrait — which
## goes to the image model and does read the heritage — came back with horns.
## Two pictures of one character, disagreeing on the same screen.
##
## Absent and empty mean different things to `apply_look`: absent falls back to
## the rig default, empty is an explicit "none". Every key is therefore stated,
## so a Human is bald of horns because we said so and not by omission.
func heritage_look(race: String) -> Dictionary:
	var f := heritage_features(race)
	return {
		"horns": "swept" if f.has("horns") else "",
		"tail": "drake" if f.has("tail") else "",
	}


## Every worn slot the paper doll knows (key, label). Rings are two slots.
const EQUIP_SLOTS := [
	["head", "Head"], ["neck", "Neck"], ["cloak", "Cloak"], ["armor", "Chest"],
	["hands", "Hands"], ["waist", "Waist"], ["legs", "Legs"], ["feet", "Feet"],
	["ring1", "Ring"], ["ring2", "Ring"], ["weapon", "Main Hand"],
	["offhand", "Off Hand"], ["shield", "Shield"],
]
## Item type → the slot key(s) it can occupy.
const TYPE_SLOTS := {
	"weapon": ["weapon", "offhand"], "offhand": ["offhand"], "shield": ["shield"],
	"armor": ["armor"], "head": ["head"], "neck": ["neck"], "cloak": ["cloak"],
	"hands": ["hands"], "waist": ["waist"], "legs": ["legs"], "feet": ["feet"],
	"ring": ["ring1", "ring2"],
}
const WEARABLE := ["weapon", "armor", "shield", "head", "neck", "cloak", "hands", "waist", "legs", "feet", "ring"]


func item_type(nm: String) -> String:
	if _shield_re.search(nm):
		return "shield"
	if _weapon_re.search(nm):
		return "weapon"
	var n := nm.to_lower()
	# Worn gear beyond armour — checked before the generic armour test so
	# "leather boots" is feet, not chest (the paper doll's many slots, Issue 5).
	for pat in [["head", "helmet|helm\\b|\\bcap\\b|\\bhat\\b|hood|crown|circlet|coif|\\bmask\\b|visor"],
			["neck", "amulet|necklace|pendant|torc|medallion|locket|\\bcollar"],
			["ring", "\\bring\\b|signet"],
			["hands", "glove|gauntlet|bracer|vambrace|\\bmitt"],
			["waist", "\\bbelt\\b|\\bsash\\b|girdle"],
			["feet", "boot|sabaton|\\bshoe|sandal|\\bgreave"],
			["legs", "pants|trouser|legging|breeches|\\bkilt\\b|chausses|\\bskirt"],
			["cloak", "cloak|cape|mantle|\\brobe\\b|shawl"]]:
		if RegEx.create_from_string("(?i)" + str(pat[1])).search(n):
			return str(pat[0])
	if _armor_re.search(nm):
		return "armor"
	return "gear"


## The keeper's stock for the ACTIVE world's family — a cyber corner sells
## stim-patches, not daggers. Families without their own table (steam, pirate,
## norse, horror) fit the fantasy base well enough and fall back to it.
func vendor_stock() -> Dictionary:
	return vendor_stock_for(WorldSkin.family_for_id(GameState.world_id()))


## Same table by family, for the compiler — it bakes the shelves before there is
## an active world to ask about (Performance §7 A1).
func vendor_stock_for(fam: String) -> Dictionary:
	return tables.get("vendor_stock_" + fam, tables.get("vendor_stock", {}))


## Every ware name a keeper of this family can stock, flattened. Constant per
## family, so it is build-time work, never play-time work.
func vendor_stock_names(fam: String) -> Array:
	var out: Array = []
	for cat in vendor_stock_for(fam).values():
		if cat is Array:
			for gd in cat:
				if gd is Array and gd.size() >= 1 and not out.has(str(gd[0])):
					out.append(str(gd[0]))
	return out


func item_value(rarity: String) -> int:
	return {"common": 6, "uncommon": 20, "rare": 65, "epic": 175, "legendary": 500}.get(rarity, 6)


func sell_value(rarity: String) -> int:
	return maxi(1, item_value(rarity) / 2)


## Full item from a bare name — weapon dice, magic atk bonus, armor AC.
func mk_item(nm: String, rarity := "common", qty := 1) -> Dictionary:
	var it := {"id": "it-%d" % (randi() % 1000000), "name": nm.strip_edges(), "qty": qty,
		"type": item_type(nm), "rarity": rarity}
	if it["type"] == "weapon":
		it["dmg"] = weapon_die(nm)
		it["atk"] = {"rare": 1, "epic": 1, "legendary": 2}.get(rarity, 0)
	elif it["type"] in ["armor", "shield"]:
		var ac := 2 if it["type"] == "shield" else armor_ac_bonus(nm)
		ac += {"epic": 1, "legendary": 2}.get(rarity, 0)
		it["acBonus"] = ac
	elif it["type"] in ["head", "neck", "cloak", "hands", "waist", "legs", "feet", "ring"]:
		# Worn accessories are cosmetic until they're magical — keeps AC sane.
		it["acBonus"] = {"epic": 1, "legendary": 2}.get(rarity, 0)
	return it


# ── AC (port of _baseAC/_effAC: DEX caps by armor weight, unarmored defense) ─
func eff_ac(s: Dictionary, inv: Dictionary) -> int:
	var equipped: Dictionary = inv.get("equipped", {})
	var items: Array = inv.get("items", [])
	var find := func(id):
		for it in items:
			if str(it.get("id", "")) == str(id):
				return it
		return null
	var body = find.call(equipped.get("armor"))
	var dex := ability_mod(int(s["abilities"].get("DEX", 10)))
	if body != null:
		var b := int(body.get("acBonus", 0))
		if b >= 6:
			dex = 0
		elif b >= 3:
			dex = mini(dex, 2)
	var ac := 10 + dex
	if body == null:
		# Unarmored defense follows ANY class on the sheet (multiclass-aware).
		var names: Array = sheet_classes(s).map(func(c): return str(c.get("cls", "")))
		if "Barbarian" in names:
			ac += maxi(0, ability_mod(int(s["abilities"].get("CON", 10))))
		elif "Monk" in names:
			ac += maxi(0, ability_mod(int(s["abilities"].get("WIS", 10))))
	for key in equipped:
		var it = find.call(equipped[key])
		if it != null:
			ac += int(it.get("acBonus", 0))
	return ac


# ── Casting / XP ─────────────────────────────────────────────────────────────
const CAST_ABIL := {"Wizard": "INT", "Cleric": "WIS", "Druid": "WIS", "Bard": "CHA",
	"Sorcerer": "CHA", "Warlock": "CHA", "Paladin": "CHA", "Ranger": "WIS", "Artificer": "INT"}


## The order a class wants its scores in, best first (PY-9).
##
## The forge promised "the best land where your class wants them" and then sorted
## the dice descending and poured them into STR, DEX, CON, INT, WIS, CHA - so a
## WARLOCK was handed 15 STR and a 9 in the CHA every one of its spells keys off.
## Right by accident for a Fighter, exactly backwards for the seven casters.
##
## `class_prime` already knows every primary, casters and martials both, so this
## only has to say what comes after it: CON, because nobody wants to be
## fragile, then DEX for the armour class, then whatever is left in the canonical
## order so the result is stable rather than arbitrary.
func ability_priority(cls: String) -> Array:
	var want: Array = [class_prime(cls)]
	for ab in ["CON", "DEX"]:
		if not want.has(ab):
			want.append(ab)
	for ab in ABILITIES:
		if not want.has(ab):
			want.append(ab)
	return want


# ── Multiclass ───────────────────────────────────────────────────────────────
## A sheet's classes as [{cls, level, subclass}]. Legacy single-class sheets
## derive one entry from cls/level/subclass — no migration pass ever needed.
## classes[0] is the PRIMARY (drives portraits, prose, the hit-die pool).
func sheet_classes(s: Dictionary) -> Array:
	var cl = s.get("classes")
	if cl is Array and not cl.is_empty():
		return cl
	return [{"cls": str(s.get("cls", "Adventurer")), "level": int(s.get("level", 1)),
		"subclass": str(s.get("subclass", ""))}]


## "Fighter 3" or "Fighter 2 / Wizard 1" — the sheet line and the GM envelope.
func class_label(s: Dictionary) -> String:
	var bits: Array[String] = []
	for c in sheet_classes(s):
		bits.append("%s %d" % [GameState.class_title(str(c.get("cls", "?"))), int(c.get("level", 1))])
	return " / ".join(bits)


func class_hit_die(cls: String) -> int:
	return int(tables.get("class_presets", {}).get(cls, {}).get("hitDie", 8))


## Combined caster level across classes: full casters count whole,
## the half-casters (Ranger/Paladin) count half, floored.
func caster_level(s: Dictionary) -> int:
	var full := 0
	var half := 0
	for c in sheet_classes(s):
		var cls := str(c.get("cls", ""))
		var lv := int(c.get("level", 0))
		if bool(tables.get("class_presets", {}).get(cls, {}).get("caster", false)):
			full += lv
		elif cls in ["Ranger", "Paladin"]:
			half += lv
	@warning_ignore("integer_division")
	return full + half / 2


## The ability a class leans on — the multiclass prerequisite (13+ to cross).
func class_prime(cls: String) -> String:
	if CAST_ABIL.has(cls):
		return str(CAST_ABIL[cls])
	return str({"Barbarian": "STR", "Fighter": "STR", "Monk": "DEX", "Rogue": "DEX"}.get(cls, "STR"))


func can_multiclass_into(s: Dictionary, cls: String) -> bool:
	return int(s.get("abilities", {}).get(class_prime(cls), 10)) >= 13


## The best casting class on the sheet decides the casting ability.
func cast_ability(s: Dictionary) -> String:
	var best := ""
	var best_lv := -1
	for c in sheet_classes(s):
		var cls := str(c.get("cls", ""))
		if CAST_ABIL.has(cls) and int(c.get("level", 0)) > best_lv:
			best = str(CAST_ABIL[cls])
			best_lv = int(c.get("level", 0))
	return best


func spell_save_dc(s: Dictionary) -> int:
	var ab := cast_ability(s)
	if ab == "":
		return -1
	return 8 + prof_bonus(s) + ability_mod(int(s["abilities"].get(ab, 10)))


## Foes carry no ability scores — their saving-throw bonus is derived from tier,
## the same way AC/HP are. Used when a spell forces a save (Fireball, Hold, …).
func foe_save_mod(tier: String) -> int:
	match tier.to_lower():
		"minor": return 1
		"tough": return 4
		"elite": return 5
		"boss", "legendary": return 7
	return 2  # standard/unknown


func spell_attack(s: Dictionary) -> int:
	var ab := cast_ability(s)
	if ab == "":
		return -1
	return prof_bonus(s) + ability_mod(int(s["abilities"].get(ab, 10)))


func xp_for_level(lvl: int) -> int:
	var t := 0
	for i in range(1, lvl):
		t += i * 100
	return t


func level_for_xp(xp: int) -> int:
	var lvl := 1
	while xp >= xp_for_level(lvl + 1):
		lvl += 1
	return lvl


## Highest spell circle a class reaches at a level (port of _maxCircle).
func max_circle(cls: String, level: int) -> int:
	var preset: Dictionary = tables.get("class_presets", {}).get(cls, {})
	if bool(preset.get("caster", false)):
		return mini(5, ceili(clampi(level, 1, 9) / 2.0))
	if cls in ["Ranger", "Paladin"]:
		return 3 if level >= 9 else (2 if level >= 5 else (1 if level >= 2 else 0))
	return 0


## Spells this hero could learn right now — every casting class on the sheet
## contributes, each at its OWN class level's reachable circle.
func learnable_spells(s: Dictionary) -> Array:
	var known := {}
	for sp in s.get("spells", []):
		known[str(sp.get("name", "")).to_lower()] = true
	var out: Array = []
	var seen := {}
	for c in sheet_classes(s):
		var cls := str(c.get("cls", ""))
		var circle := max_circle(cls, int(c.get("level", 1)))
		if circle == 0:
			continue
		for sp in spells:
			var nm := str(sp.get("name", "")).to_lower()
			if sp.get("classes", []).has(cls) and int(sp.get("level", 9)) <= circle \
					and not known.has(nm) and not seen.has(nm):
				seen[nm] = true
				out.append(sp)
	return out


func full_caster_slots(level: int) -> Dictionary:
	var m: Dictionary = tables.get("caster_slots", {}).get(str(clampi(level, 1, 9)), {})
	var out := {}
	for l in [1, 2, 3, 4, 5]:
		out[str(l)] = {"max": int(m.get(str(l), 0)), "used": 0}
	return out


# ── Mana ────────────────────────────────────────────────────────────────────
## One pool a character, on that character's own sheet: every question here takes the
## sheet it is about. The size is worked out from the caster levels, never stored.
## Big spells cost far more than small ones, or a day is all Fireballs.
const MANA_COST := [0, 2, 4, 8, 13, 20]


func mana_cost(circle: int) -> int:
	return MANA_COST[clampi(circle, 0, 5)]


## Tuned on simulated days of three fights (2026-12-28): a caster wins as often as with
## the spell slots this replaced, whether they spread it out or spend it all at once.
func mana_max(s: Dictionary) -> int:
	var lv := caster_level(s)
	return ceili(lv * (lv + 6) / 2.0)


## The highest circle this character can pay for at all.
func top_circle(s: Dictionary) -> int:
	return mini(5, ceili(caster_level(s) / 2.0))


## A save from before mana: as full as its spell slots were.
func mana_from_slots(s: Dictionary) -> int:
	var had := 0.0
	var left := 0.0
	for l in s.get("slots", {}):
		var sl = s["slots"][l]
		if sl is Dictionary:
			had += int(sl.get("max", 0)) * mana_cost(int(str(l)))
			left += maxi(0, int(sl.get("max", 0)) - int(sl.get("used", 0))) * mana_cost(int(str(l)))
	return mana_max(s) if had <= 0.0 else roundi(mana_max(s) * left / had)


# ── Stamina ─────────────────────────────────────────────────────────────────
## What effort costs, for anyone. Like mana it is one pool on the character's own
## sheet, its size worked out here; unlike mana an hour's rest fills it.
const STAMINA_COST := {"hard": 2, "shove": 2, "sprint": 3,
	"Second Wind": 4, "Rage": 4, "Action Surge": 4, "Combat Maneuver": 2,
	"flurry": 2, "patient": 2, "wind": 2, "stun": 2, "Shadow Step": 3, "frenzy": 2, "zeal": 2}


## Four, a tough body's share, and a point for each level of a class that lives by
## its body; half for the two that also cast.
func stamina_max(s: Dictionary) -> int:
	var lv := 0.0
	for c in sheet_classes(s):
		lv += int(c.get("level", 0)) * float({"Fighter": 1, "Barbarian": 1, "Rogue": 1, "Monk": 1, "Ranger": 0.5, "Paladin": 0.5}.get(str(c.get("cls", "")), 0))
	return 4 + maxi(0, ability_mod(int(s.get("abilities", {}).get("CON", 10)))) + floori(lv)


func ability_mod(score: int) -> int:
	return floori((score - 10) / 2.0)


func prof_bonus(sheet: Dictionary) -> int:
	return 2 + floori((int(sheet.get("level", 1)) - 1) / 4.0)


## The ability a check REALLY uses. `SKILL2AB` has always known that Insight is
## WIS, and only `is_proficient` ever asked it: `check_mod` took `check.ability`
## from the tag at face value, so when the narrator wrote
## `[[check ability=INT skill=Insight]]` the table rolled Insight off INTELLIGENCE
## while the player's own Skills tab, three clicks away, read "Insight (WIS) +0"
## (PY-3, seen in play — the bar said d20 +1 and resolved 16 +1 = 17).
##
## The model is allowed to be wrong about which ability a skill uses; it is not
## allowed to change the sheet. So a named skill the engine recognises wins, and
## `ability` is honoured only for bare ability checks and saves — which is where
## the tag is the only source there is.
## BT-18: WHAT THE NARRATOR MAY ASK FOR. It calls for the roll; the sheet, the number to
## beat and the size of a wound are the engine's. A played hour had it ask for "PER",
## "Bardic" and "WIS,", and leave out the number, so that it decided who succeeded.
## → a roll the sheet knows, or {} when there is none in what it said.
const SKILL_WORDS := {"barter": "persuasion", "haggl": "persuasion", "charm": "persuasion", "diplom": "persuasion", "bluff": "deception", "lie": "deception", "lying": "deception",
	"threat": "intimidation", "spot": "perception", "search": "investigation", "listen": "perception", "aware": "perception", "sneak": "stealth", "hide": "stealth",
	"climb": "athletics", "jump": "athletics", "swim": "athletics", "dodge": "acrobatics", "balance": "acrobatics", "lore": "history", "magic": "arcana", "bard": "performance",
	"sing": "performance", "track": "survival", "heal": "medicine", "lockpick": "sleight of hand", "steal": "sleight of hand", "pickpocket": "sleight of hand"}
const DC_USUAL := 12

func legal_check(check: Dictionary, hp_max: int) -> Dictionary:
	if check.is_empty() or str(check.get("type", "")) in ["attack", "death"]:
		return check
	var c := check.duplicate()
	if str(c.get("type", "")) == "damage":
		c["most"] = maxi(1, ceili(hp_max / 2.0))      # a page may hurt you, not kill you
		return c
	var skill := str(c.get("skill", "")).to_lower().replace("-", " ").replace("_", " ").strip_edges()
	if skill.contains("sav"):
		skill = "saving throw"
	elif skill != "" and skill != "initiative":
		skill = _skill_in(skill)
	var ab := RegEx.create_from_string("[^A-Z]").sub(str(c.get("ability", "")).to_upper(), "", true)
	if not AB_NAME.has(ab.left(3)) or (ab.length() > 3 and str(AB_NAME[ab.left(3)]).to_upper() != ab):
		if skill == "" and ab.length() >= 3:
			skill = _skill_in(ab.to_lower())      # "PER"
		ab = ""
	if ab == "" and SKILL2AB.has(skill):
		ab = str(SKILL2AB[skill])
	if ab == "":
		return {}
	c["ability"] = ab.left(3)
	c["skill"] = skill.capitalize().replace(" Of ", " of ") if skill != "saving throw" else skill
	c["dc"] = clampi(int(c["dc"]), 5, 25) if int(c.get("dc", 0)) > 0 else DC_USUAL
	return c


func _skill_in(said: String) -> String:
	var named: Array = SKILL2AB.keys().filter(func(s): return said.contains(s) or (said.length() >= 3 and s.begins_with(said)))
	if not named.is_empty():      # "Perception or Insight": the first it says
		named.sort_custom(func(a, b): return said.find(a) < said.find(b))
		return named[0]
	for w in SKILL_WORDS:
		if said.contains(w):
			return SKILL_WORDS[w]
	return ""


func check_ability(check: Dictionary) -> String:
	var skill := str(check.get("skill", "")).to_lower()
	if skill != "" and not skill.contains("sav") and SKILL2AB.has(skill):
		return str(SKILL2AB[skill])
	return str(check.get("ability", ""))


func is_proficient(sheet: Dictionary, check: Dictionary) -> bool:
	var skill := str(check.get("skill", "")).to_lower()
	if skill.contains("sav"):
		return str(check.get("ability", "")) in sheet.get("profSaves", [])
	if skill != "" and SKILL2AB.has(skill):
		return skill in sheet.get("profSkills", [])
	return false


func check_mod(sheet: Dictionary, check: Dictionary) -> int:
	var ab := check_ability(check)
	var abilities: Dictionary = sheet.get("abilities", {})
	var mod := ability_mod(int(abilities.get(ab, 10))) if ab != "" else 0
	if is_proficient(sheet, check):
		mod += prof_bonus(sheet)
	return mod


# `inv` is required on purpose. It used to default to {}, which meant a caller
# who forgot it got the unarmed number back with no error — the weapon bonus
# just quietly went missing. Pass {} explicitly to mean "no gear".
func attack_mod(sheet: Dictionary, inv: Dictionary) -> int:
	var abilities: Dictionary = sheet.get("abilities", {})
	var s := ability_mod(int(abilities.get("STR", 10)))
	var d := ability_mod(int(abilities.get("DEX", 10)))
	var m := maxi(s, d) + prof_bonus(sheet)
	var wid = inv.get("equipped", {}).get("weapon")
	if wid != null:
		for it in inv.get("items", []):
			if str(it.get("id", "")) == str(wid):
				m += int(it.get("atk", 0))
				break
	return m


func passive_perception(sheet: Dictionary) -> int:
	var wis := ability_mod(int(sheet.get("abilities", {}).get("WIS", 10)))
	var prof := prof_bonus(sheet) if "perception" in sheet.get("profSkills", []) else 0
	return 10 + wis + prof


## mode: "" | "adv" | "dis" → {roll, rolls, mode}
## Worn out, poisoned, afraid: the table has said "check: dis" of them all along, and
## nothing ever read it. A tired hero rolled as well as a rested one.
func hampered(sheet: Dictionary) -> bool:
	return int(sheet.get("exhaustion", 0)) > 0 or sheet.get("conditions", []).any(func(cd):
		var word := str(cd.get("name", "") if cd is Dictionary else cd).to_lower().get_slice(" ", 0)
		return str(tables.get("condition_fx", {}).get(word, {}).get("check", "")) == "dis")


func roll_d20(mode: String) -> Dictionary:
	var a := randi_range(1, 20)
	if mode == "adv" or mode == "dis":
		var b := randi_range(1, 20)
		return {"roll": maxi(a, b) if mode == "adv" else mini(a, b), "rolls": [a, b], "mode": mode}
	return {"roll": a, "rolls": [a], "mode": ""}


func d20_text(r: Dictionary) -> String:
	if str(r["mode"]) != "":
		var pair: Array = r["rolls"]
		return "d20 %s (%s/%s→%s)" % ["adv" if r["mode"] == "adv" else "dis", pair[0], pair[1], r["roll"]]
	return "d20 %s" % r["roll"]


func check_label(c: Dictionary) -> String:
	# The corrected ability, or the label lies about the number beside it.
	var raw_ab := check_ability(c)
	var ab: String = AB_NAME.get(raw_ab, raw_ab)
	var skill := str(c.get("skill", ""))
	if skill == "":
		return "%s check" % ab
	if skill.to_lower().contains("sav"):
		return "%s saving throw" % ab
	if skill == "Initiative":
		return "Initiative (Dexterity)"
	return "%s (%s)" % [ab, skill]


## Resolve any check dict (from a [[tag]] or the prose fallback) against the
## sheet. Returns {"text": markdown line for the GM, "total": int}. Message
## formats mirror the web client so the GM reads them identically.
func resolve_check(check: Dictionary, sheet: Dictionary, inv: Dictionary = {}) -> Dictionary:
	var mode := str(check.get("adv", ""))
	if check.get("type", "") == "attack":
		var am := attack_mod(sheet, inv)
		var r := roll_d20(mode)
		var total: int = r["roll"] + am
		var verdict := ""
		if r["roll"] == 20:
			verdict = " — **critical hit!**"
		elif r["roll"] == 1:
			verdict = " — **critical miss!**"
		elif check.get("ac") != null:
			var ac := int(check["ac"])
			verdict = (" — **hit!** (AC %d)" if total >= ac else " — **miss** (AC %d)") % ac
		return {"text": "*attack roll* → %s %+d = **%d**%s" % [d20_text(r), am, total, verdict], "total": total, "roll": r["roll"], "sides": 20}
	if check.get("type", "") == "damage":
		var n := int(check.get("n", 1))
		var sides := int(check.get("sides", 6))
		var bonus := int(check.get("bonus", 0))
		var rolls: Array[int] = []
		for i in n:
			rolls.append(randi_range(1, sides))
		var sum := bonus
		for v in rolls:
			sum += v
		var total := clampi(sum, 0, int(check.get("most", 9999)))
		var expr := "%dd%d (%s)%s" % [n, sides, ", ".join(rolls.map(func(x): return str(x))),
			(" + %d" % bonus) if bonus > 0 else ((" − %d" % absi(bonus)) if bonus < 0 else "")]
		var kind := "healing" if check.get("heal", false) else "damage"
		return {"text": "*%s* → %s = **%d** %s" % [kind, expr, total, ("healed" if check.get("heal", false) else "damage") + (", and no more than that" if total < sum else "")], "total": total, "roll": total, "sides": sides}
	# Plain ability/skill check or save.
	if hampered(sheet):
		mode = "" if mode == "adv" else "dis"
	var mod := check_mod(sheet, check)
	var prof := is_proficient(sheet, check)
	var r2 := roll_d20(mode)
	var total2: int = r2["roll"] + mod
	var verdict2 := ""
	if check.get("dc") != null:
		var dc := int(check["dc"])
		verdict2 = (" — **success!** (DC %d)" if total2 >= dc else " — **failure** (DC %d)") % dc
	return {"text": "*%s%s* → %s %+d = **%d**%s" % [check_label(check),
		" (proficient)" if prof else "", d20_text(r2), mod, total2, verdict2], "total": total2, "roll": r2["roll"], "sides": 20}
