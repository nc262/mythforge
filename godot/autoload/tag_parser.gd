extends Node
## Tags — the structured GM protocol. The model ends replies with lines like
## [[check ability=DEX skill=Stealth dc=13]]; we parse them here and strip
## them from the displayed narration. detect_check() is the prose fallback
## (a straight port of the web client's _detectCheck) for non-compliant turns.

var _tag_re := RegEx.create_from_string("\\[\\[(\\w[\\w-]*)([^\\]]*)\\]\\]")
var _attr_re := RegEx.create_from_string("(\\w[\\w-]*)\\s*=\\s*(?:\"([^\"]*)\"|(\\S+))")
var _dice_re := RegEx.create_from_string("(?i)\\b(\\d{1,2})d(\\d{1,3})\\b\\s*([+-]\\s*\\d+)?")

## UI-1 - TAG DEBRIS. `_tag_re` needs a closing `]]`, so a model that writes
## `[[Perception` (never closed) or `[Active Perception]` (single brackets)
## produces something the parser can neither act on NOR remove: it carries no
## reliable meaning, so it is not a tag, and it lands in the bubble verbatim.
##
## Two shapes, deliberately narrow. An unclosed `[[` is unambiguous debris and
## dies to the end of its line. A SINGLE-bracket span is debris only when it
## reads as game-speak - a tag name or a skill word - because prose is allowed
## to contain a bracket and the player's own aside has to survive.
var _open_tag_re := RegEx.create_from_string("\\[\\[[^\\]\\n]*(?=\\n|$)")
var _pseudo_tag_re := RegEx.create_from_string(
	"(?i)\\[\\s*(?:active\\s+|passive\\s+)?(?:check|attack|spell-attack|roll|save|initiative|damage|heal|gold|loot|spell-learned|time|xp|"
	+ "combat-start|combat-end|scene|companion|npc|terrain|mood|music|lore|portrait|"
	+ "athletics|acrobatics|sleight of hand|stealth|arcana|history|investigation|nature|religion|"
	+ "animal handling|insight|medicine|perception|survival|deception|intimidation|performance|persuasion)"
	# PY-2 - WIDENED after a played session showed a player raw markup twice:
	# `dc=15]` alone on a line, then all of `[check ability=WIS insight dc=15]`.
	# Measured against the old pattern, three shapes escaped it, and each renders
	# as visible text AND silently loses the roll it was asking for:
	#   a tag split across a line - the old [^\]\n] cannot cross the newline
	#   attributes over 40 chars  - one reason="..." is enough to exceed it
	#   an orphan tail            - dc=15] has no [ for anything to anchor on
	# So: 80 characters, and a SINGLE newline may sit inside a tag - never a
	# blank line, because a tag has no paragraph break in it and prose does. That
	# one lookahead is what keeps the player's own multi-paragraph aside alive.
	+ "(?:[^\\]\\n]|\\n(?!\\s*\\n)){0,80}\\]")
## The tail a split tag leaves once its head is taken, and what a model writes
## when it forgets the opening bracket: an attribute fragment alone on its own
## line. Narrow on purpose - key=value then ] and nothing else on the line -
## because that shape is game-speak and prose almost never is.
var _tag_tail_re := RegEx.create_from_string("(?m)^[ \\t]*\\w[\\w-]*\\s*=\\s*[^\\]\\n]{0,40}\\]\\s*$")
## Left behind once spans are cut: doubled spaces and orphaned blank lines.
var _gap_re := RegEx.create_from_string("[ \\t]{2,}")
var _blank_re := RegEx.create_from_string("\\n{3,}")


## `[check ability=DEX]` is the tag with a bracket missing: it is read, not only hidden.
var _half_tag_re := RegEx.create_from_string("(?i)(?<!\\[)\\[(check|attack|damage|heal|combat-start|combat-end|gold|loot|scene)\\s+([^\\[\\]\\n]*=[^\\[\\]\\n]*)\\](?!\\])")


## Is this bracketed piece game-speak the player should never see?
func is_debris(piece: String) -> bool:
	return _pseudo_tag_re.sub(piece, "", true).strip_edges() == ""


## → {"clean": narration without tags, "tags": [{name, attrs:{k:v}}]}
func parse(text: String) -> Dictionary:
	var tags: Array = []
	text = _half_tag_re.sub(text, "[[$1 $2]]", true)
	for m in _tag_re.search_all(text):
		var attrs := {}
		for a in _attr_re.search_all(m.get_string(2)):
			attrs[a.get_string(1)] = a.get_string(2) if a.get_string(2) != "" else a.get_string(3)
		tags.append({"name": m.get_string(1), "attrs": attrs})
	var clean := _tag_re.sub(text, "", true)
	# Whatever the tag regex could not claim, but which is plainly not narration.
	clean = _open_tag_re.sub(clean, "", true)
	clean = _pseudo_tag_re.sub(clean, "", true)
	clean = _tag_tail_re.sub(clean, "", true)
	clean = _gap_re.sub(clean, " ", true)
	clean = _blank_re.sub(clean, "\n\n", true)
	return {"clean": clean.strip_edges(), "tags": tags}


## First roll-requiring tag → a check dict Rules.resolve_check understands, or {}.
func check_from_tags(tags: Array) -> Dictionary:
	for t in tags:
		var a: Dictionary = t["attrs"]
		match str(t["name"]):
			"check":
				var c := {"ability": str(a.get("ability", "")).to_upper(), "skill": str(a.get("skill", ""))}
				if a.has("dc"):
					c["dc"] = int(a["dc"])
				c["adv"] = "adv" if a.has("adv") else ("dis" if a.has("dis") else "")
				c["trouble"] = a.has("trouble")   # the roll works against the town's trouble
				if c["ability"] == "" and Rules.SKILL2AB.has(c["skill"].to_lower()):
					c["ability"] = Rules.SKILL2AB[c["skill"].to_lower()]
				return c
			"attack":
				var c2 := {"type": "attack", "adv": "adv" if a.has("adv") else ("dis" if a.has("dis") else "")}
				if a.has("ac"):
					c2["ac"] = int(a["ac"])
				return c2
			"damage", "heal":
				var d := _dice(str(a.get("roll", "")))
				if not d.is_empty():
					d["heal"] = t["name"] == "heal"
					return d
	return {}


func _dice(expr: String) -> Dictionary:
	var m := _dice_re.search(expr)
	if m == null:
		return {}
	var bonus := 0
	if m.get_string(3) != "":
		bonus = int(m.get_string(3).replace(" ", ""))
	return {"type": "damage", "n": int(m.get_string(1)), "sides": int(m.get_string(2)), "bonus": bonus}


# ── Prose fallback (port of _detectCheck) ───────────────────────────────────
const _AB_FULL := {
	"strength": "STR", "dexterity": "DEX", "constitution": "CON",
	"intelligence": "INT", "wisdom": "WIS", "charisma": "CHA",
	"str": "STR", "dex": "DEX", "con": "CON", "int": "INT", "wis": "WIS", "cha": "CHA",
}

var _init_re := RegEx.create_from_string("(?i)\\broll(?:ing)?\\s+(?:for\\s+)?initiative\\b")
var _atk_re := RegEx.create_from_string("(?i)\\b(attack roll|roll to hit|make an attack|roll an attack)\\b")
var _dmg_word_re := RegEx.create_from_string("(?i)\\b(damage|dmg|healing|heal|hit points|hp)\\b")
var _heal_word_re := RegEx.create_from_string("(?i)\\b(healing|heal)\\b")
var _ab_check_re := RegEx.create_from_string("(?i)\\b(strength|dexterity|constitution|intelligence|wisdom|charisma|str|dex|con|int|wis|cha)\\b\\s*(?:\\(([^)]{2,40})\\))?\\s*(check|saving throw|save)\\b")
var _skill_re := RegEx.create_from_string("(?i)\\b(athletics|acrobatics|sleight of hand|stealth|arcana|history|investigation|nature|religion|animal handling|insight|medicine|perception|survival|deception|intimidation|performance|persuasion)\\b\\s*(?:check)?")
var _checkroll_re := RegEx.create_from_string("(?i)check|roll")
var _dc_re := RegEx.create_from_string("(?i)\\bDC\\s*(\\d+)")
var _ac_re := RegEx.create_from_string("(?i)\\bAC\\s*(\\d+)")


func _find(re: RegEx, text: String) -> Variant:
	var m := re.search(text)
	return int(m.get_string(1)) if m else null


func _adv_mode(text: String) -> String:
	if text.matchn("*disadvantage*"):
		return "dis"
	if text.matchn("*advantage*"):
		return "adv"
	return ""


# ── Combat-start prose fallback (port of _detectCombatStart) ────────────────
const _COMBAT_VERBS := "attacks?|lunges?|charges?|strikes? at you|swings? at you|springs?|pounces?|snarls?|growls?|roars?|blocks? your|bars? your|emerges?|draws? (?:a |its |his |her )?(?:weapon|blade|sword)|rushes? (?:at |toward )you|ambush(?:es)?|attacks!"
var _init_call_re := RegEx.create_from_string("(?i)\\broll(?:ing)?\\s+(?:for\\s+)?initiative\\b|combat begins|the fight is on|battle is joined")
var _foe_re := RegEx.create_from_string("(?i)\\b(?:a|an|the)\\s+([a-z][a-z' -]{2,32}?)\\s+(?:%s)" % _COMBAT_VERBS)
var _foe_adj_re := RegEx.create_from_string("(?i)^(?:sudden|nearby|massive|huge|towering|hulking|snarling|angry|hostile|great|dark|shadowy|looming|fierce|wild)\\s+")
var _foe_bad_re := RegEx.create_from_string("(?i)\\b(?:who|which|spell|strain|attack|attempt|effort|roll|save|check|throw|note|failure|failed|aid|magic|blow|strike|swing|turn|round|damage|scene|story|moment|option|chance|way|plan|idea|question|opportunity|reaction|advantage|disadvantage|initiative|inspiration|perception|surprise|condition|action|bonus|movement|challenge|threat|danger|risk|memory|thought|feeling|instinct|your|my|this|that|these|those|to|will|would|could|can|you|i|we|as|and|but|with|into|from|near|upon|while|when|where|here|there|is|are|was|were|has|have|had|air|wind|door|gate|voice|silence|tension|figure|shape|sound|noise|smell|shiver|chill|storm|world|ground|floor|shaft|entrance|wall|ceiling|corridor|chamber|doorway|realization)\\b")


## The PLAYER declaring violence is also a combat start.
##
## R8-07 — `detect_combat_start` only ever listens to the GM, so nothing the
## player typed could open a fight. In the R8 playtest three deliberate attacks
## ("I attack the hooded figure", "I charge the thing in the corridor") produced
## narration and a lone d20 and never once rolled initiative, which put the whole
## tactical layer — board, line of sight, cover, adjacency — out of reach.
##
## Deliberately does NOT apply `_foe_bad_re`. That blacklist exists to stop the
## GM's *incidental* nouns ("an opportunity attack", "a sudden chill") becoming
## combatants; it also blocks `figure`, `shape` and `form`, which are exactly
## what a player calls a foe they cannot see yet. "I attack X" is a declaration
## of intent, not a guess about prose — take the player at their word.
var _player_atk_re := RegEx.create_from_string(
	"(?i)\\bI\\s+(?:\\w+\\s+){0,6}?(?:attack|strike|stab|slash|swing at|lunge at|charge|shoot|loose an arrow at|fire at)\\s+(?:at\\s+)?(?:the|a|an|my|his|her|its|their)?\\s*([a-z][a-z' -]{2,32})")


## Might this be an attack? Wide on purpose: it only decides whether the model is asked
## to read the turn (`Chronicle.read_foes`), and that costs half a second.
var _violent_re := RegEx.create_from_string(
	"(?i)\\b(?:attack|strik|stab|slash|swing|lung|charg|shoot|fir(?:e|ing)\\b|loos(?:e|ing)|hit|punch|kick|tackl|throw|hurl|cast|kill|slay|fight|ambush|cut|smash|bash|grappl|shov|slam|thrust|jab|cleav|headbutt|chok|behead|blast|club|whack|pounc|rush|hack|burn|flip|chop|bring down|torch|knife|bit(?:e|ing)|claw|draw|throat|skull|dagger|sword|blade|arrow|axe|mace|hammer|spear|staff|gun|let fly|go for|run (?:him|her|it|them) through)")


func sounds_violent(text: String) -> bool:
	return not text.strip_edges().ends_with("?") and (_violent_re.search(text) != null or points_at_someone(text))


const _BODIES := "bandit|thug|goblin|orc|ogre|troll|wolf|wolves|bear|boar|rat|bat|spider|snake|hound|dog|dragon|giant|skeleton|zombie|ghoul|wraith|ghost|cultist|guard|soldier|knight|captain|sergeant|mercenary|mercenaries|raider|pirate|sailor|smuggler|thief|thieves|robber|assassin|archer|brute|warrior|warlord|chief|leader|man|men|woman|women|boy|figure|stranger|creature|beast|monster|thing|demon|devil|imp|kobold|gnoll|hobgoblin|minotaur|golem|construct|drone|robot|enforcer|ganger|punk|scavenger|priest|witch|wizard|mage|shaman|merchant|farmer|villager|noble|lord|king|queen|figure|shape|jotun|troop|trooper|agent|officer|scout|hunter|slaver|marauder|jackal|vampire|slime|wyrm|harpy|harpies|crow|lizard|crab|shark|keeper|magistrate|gunner|sniper|brigand|outlaw|[a-z]+(?:hand|master|keeper|monger|smith|guard|walker|lord|spawn|kin)"
const _NUMBERS := {"two": 2, "both": 2, "pair of": 2, "couple of": 2, "three": 3, "trio of": 3, "few": 3, "several": 3, "some": 3, "four": 4, "handful of": 4,
	"five": 5, "six": 6, "half a dozen": 6, "dozen": 6, "2": 2, "3": 3, "4": 4, "5": 5, "6": 6}
var _maybe_re := RegEx.create_from_string("(?i)\\?|\\b(?:if|unless|would|could|should|how|ask|tell|say|warn|threaten|don't|do not|never|won't|pretend|want to|cast (?:a|an|my) (?:glance|look|eye))\\b")
var _plain_re := RegEx.create_from_string("(?i)\\b(?:(?:throw|swing|hurl|lunge|loose|let fly|fire|thrust|cast|aim|shoot|slash|stab|strike|kick|jab|chop|hack|flip|bring)\\b[^.!?;]{0,40}?\\b(?:at|into|onto|on|upon)\\s+"
	+ "|(?:attack|stab|slash|punch|kick|hit|strike|kill|slay|shoot|fight|tackle|charge|rush|smash|ambush|headbutt|bash|slam|cut down|behead|burn|shove|grapple)\\s+(?:at |into |down )?)"
	+ "(the|that|this|a|an|one of the|all the|both|him|her|it|them)\\b((?:\\s+[a-z'-]+){0,3})")
var _body_re := RegEx.create_from_string("(?i)\\b(?:%s)(?:e?s)?\\b" % _BODIES)
var _named_re := RegEx.create_from_string("(?<=[a-z,;] )[A-Z][a-z']+(?: [A-Z][a-z']+)?")


## Everybody a scene has in it, each once: "thug", "farmer", "Vex".
func bodies(scene: String) -> Array:
	var out: Array = []
	var all := _body_re.search_all(scene)
	for i in all.size():
		if i + 1 < all.size() and all[i].get_end() + 1 == all[i + 1].get_start():
			continue      # "giant spider" is a spider, "bandit captain" a captain
		var w := singular(all[i].get_string().to_lower())
		if not out.has(w):
			out.append(w)
	for m in _named_re.search_all(scene):
		if not out.has(m.get_string()):
			out.append(m.get_string())
	return out


## The plain ones, with no model: "I shoot an arrow at the bandit". → the word for who is
## attacked, "nobody" for somebody the scene does not have, "" when it takes reading.
func plain_target(text: String, scene: String) -> String:
	if _maybe_re.search(text) != null:
		return ""
	var m := _plain_re.search(text)
	if m == null:
		return ""
	var hay := scene.to_lower()
	if m.get_string(1).to_lower() in ["him", "her", "it", "them"]:      # "...behind the bandit and attack him"
		var before := bodies(text.left(m.get_start())).filter(func(b): return hay.contains(b.to_lower()))
		return before[-1] if before.size() == 1 else ""
	var aimed := m.get_string(2).to_lower()
	for b in bodies(aimed):
		if hay.contains(b) or bodies(hay).has(b):
			return b
	if Array(aimed.split(" ", false)).any(func(w): return (w.length() > 3 and hay.contains(w)) or w in ["one", "ones", "guy", "guys", "other", "others", "rest", "lot", "pair", "group", "gang", "bastard", "fool", "idiot"]):
		return ""      # "the biggest one": there, but which takes reading
	return "nobody"


## A blow no reader can doubt, at somebody only pointed to: "I cut his throat", "I throw
## my axe at the other one". Shoving or pulling her out of the way is not one.
var _pointed_re := RegEx.create_from_string("(?i)\\b(?:(?:throw|swing|hurl|lunge|fire|thrust|shoot|slash|stab|strike)\\b(?:(?! and |[.!?;,]).){0,30}?\\bat\\s+|(?:attack|stab|slash|punch|kick|hit|strike|kill|slay|shoot|tackle|charge|rush|smash|slam|headbutt|bash|behead|cut|slit|break)\\s+(?:at |down )?)"
	+ "(?:(?:him|them|her|both(?: of them)?)(?!\\s+(?:a|an|some|out|to|over|away|inside|home|back|off|free|loose|extra|up|that|the)\\b)(?!\\s+[a-z]+\\s+(?:free|loose))\\b|(?:his|her|their)\\s+(?:[a-z]+\\s+)?(?:throat|nose|head|face|jaw|skull|neck|arm|leg|knee|chest|back|belly|gut|hand|teeth|ribs)s?\\b"
	+ "|(?:the|that|this)\\s+(?:[a-z]+\\s+){0,2}(?:one|ones|guy|guys|bastard|fool)\\b)"
	+ "|\\b(?:crack|drive|smash|swing|break|bring|slam|ram|plant|bury|sink|stick|throw|hurl|shatter)\\b(?:(?! and |[.!?;,]).){0,30}?\\b(?:over|across|into|in|against|through|down on)\\s+(?:his|her|their|the\\s+(?:[a-z]+\\s+){0,2}[a-z]+'s)\\s+(?:[a-z]+\\s+)?(?:throat|nose|head|face|jaw|skull|neck|arm|leg|knee|chest|back|belly|gut|stomach|hand|teeth|ribs)s?\\b")
var _look_re := RegEx.create_from_string("(?i)\\b(?:shoot|throw|fire|cast)\\s+(?:him|her|them|it|the [a-z]+)\\s+an?\\s+(?:[a-z]+\\s+){0,2}(?:look|glance|glare|smile|grin|wink|question)\\b")
var _thing_re := RegEx.create_from_string("(?i)\\b(?:hit|strike|kick|punch|attack|slash|stab|smash|chop|bash|shoot|burn|break|cut|hack)\\s+(?:at |down |into )?(?:the|a|an|my|this|that)\\s+(?:[a-z]+\\s+){0,2}?(?:dummy|target|bullseye|door|gate|chest|lock|table|chair|barrel|crate|wall|window|tree|rope|post|statue|bottle|lamp|lantern|sign|log|rock|anvil|bag)\\b")


## Words meant to end a fight → "spare", "threaten", "give up" or "".
var _giveup_re := RegEx.create_from_string("(?i)\\b(?:i|we)(?:'ll| will)? (?:surrender|yield|give up|give in)\\b|\\b(?:i|we) (?:drop|throw down|lay down) (?:my|our) (?:weapon|sword|blade|axe|bow|gun|staff|mace|dagger)s?\\b|\\b(?:please )?(?:don't kill me|spare me|take my (?:gold|money|purse))\\b")
var _spare_re := RegEx.create_from_string("(?i)\\b(?:spare (?:him|her|them|you|your|the|his|their)|mercy|quarter|let (?:you|him|her|them|the [a-z]+) (?:live|go|walk|leave)|(?:won't|will not) (?:hurt|kill|harm)|(?:no one|nobody)(?: else)? (?:has|needs) to die|(?:doesn't|don't|does not|do not) have to (?:die|end)|truce|walk away|you can (?:still )?(?:leave|go|live))\\b")
var _threat_re := RegEx.create_from_string("(?i)\\b(?:surrender|yield|give (?:up|it up|in)|stand down|threaten|intimidate|scare|frighten|(?:drop|throw down|lay down|put down) (?:your|his|her|their|the) (?:weapon|sword|blade|axe|bow|club|gun|knife|knives|dagger)s?|run (?:while|now|or|away)|leave (?:now|while|or)|or (?:die|you die|i'll|i will|else)|you're next|you will die|you'll die)\\b")


func words_of(text: String) -> String:
	return "give up" if _giveup_re.search(text) != null else "spare" if _spare_re.search(text) != null else "threaten" if _threat_re.search(text) != null else ""


func points_at_someone(text: String) -> bool:
	return _maybe_re.search(text) == null and _pointed_re.search(text) != null


func hits_a_thing(text: String) -> bool:
	if _look_re.search(text) != null:
		return true      # a dirty look hits nobody either
	return _thing_re.search(text) != null and _pointed_re.search(text) == null and _body_re.search(text) == null


## Whoever of these the page is mostly about.
func most_named(who: Array, scene: String) -> String:
	var hay := scene.to_lower()
	var best := ""
	for w in who:
		if best == "" or hay.count(w.to_lower()) > hay.count(best.to_lower()):
			best = w
	return best


func singular(nm: String) -> String:
	var low := nm.to_lower()      # "Wolves" stood up as a Wolve, which the bestiary has never heard of
	for end in [["wolves", 3, "f"], ["thieves", 3, "f"], ["elves", 3, "f"], ["dwarves", 3, "f"], ["men", 2, "an"], ["zombies", 1, ""], ["pixies", 1, ""], ["ies", 3, "y"],
			["ches", 2, ""], ["shes", 2, ""], ["sses", 2, ""]]:
		if low.ends_with(end[0]):
			return nm.left(-int(end[1])) + str(end[2])
	return nm.trim_suffix("s") if nm.length() > 3 and nm.ends_with("s") and not nm.ends_with("ss") else nm


## How many of them the scene says there are, six at the most. No number given is two.
func how_many(one: String, scene: String) -> int:
	var stem := one.trim_suffix("f").trim_suffix("man").trim_suffix("y")
	var all := stem + ("(?:ves|fs)" if one.ends_with("f") else "men" if one.ends_with("man") else "(?:ies|ys)" if one.ends_with("y") else "e?s")
	var most := 1
	if RegEx.create_from_string("(?i)\\b(?:single|lone|solitary) (?:[a-z-]+ )?(?:figure|%s)\\b" % one).search(scene) != null:
		return 1
	if RegEx.create_from_string("(?i)\\b%s\\b(?!['’])" % all).search(scene) != null:      # "the bandits' tents" is nobody
		most = 2
		var said := RegEx.create_from_string("(?i)\\b(%s)\\s+(?:of the |of |the )?(?:[a-z'-]+\\s+){0,2}?%s\\b" % ["|".join(_NUMBERS.keys()), all]).search_all(scene)
		if said.is_empty():
			said = RegEx.create_from_string("(?i)\\b(%s) of them\\b" % "|".join(_NUMBERS.keys())).search_all(scene)
		if not said.is_empty():
			most = said.map(func(x): return int(_NUMBERS[x.get_string(1).to_lower()])).max()
	return most


var _creeps_re := RegEx.create_from_string("(?i)\\b(?:creep|crept|sneak|snuck|ambush|unseen|unheard|silently|quietly|asleep|sleeping|from behind|from hiding|from the shadows|back is turned|before (?:he|she|it|they) (?:see|notice|hear|wake))")
var _shoots_re := RegEx.create_from_string("(?i)\\b(?:shoot|arrow|bow|crossbow|rifle|snipe|sling|open fire|from (?:the |my )?(?:bushes|trees|cover|rooftop|ledge|window|balcony))\\b")
var _afar_re := RegEx.create_from_string("(?i)\\bfrom (?:afar|far away|far off|a distance|a long way)\\b|\\bat (?:long )?range\\b")


## How the player says they start it → {"how": close / open / far, "creeps"}. What comes
## of the creeping is a roll.
func opening_of(text: String) -> Dictionary:
	return {"how": "far" if _afar_re.search(text) != null else "open" if _shoots_re.search(text) != null else "close",
		"creeps": _creeps_re.search(text) != null}


func detect_player_attack(text: String) -> String:
	if text == "":
		return ""
	var m := _player_atk_re.search(text)
	if m == null:
		return ""
	var who := _foe_adj_re.sub(m.get_string(1).strip_edges(), "").strip_edges()
	# Trailing clause ("the figure lurking in the corridor") — keep the head noun.
	for tail in [" lurking", " standing", " waiting", " that ", " who ", " which ", " with ", " in ", " near ", " by "]:
		var cut := who.findn(tail)
		if cut > 0:
			who = who.substr(0, cut).strip_edges()
	if who == "" or who.split(" ").size() > 4:
		return "Enemy"
	return who.capitalize()


func detect_combat_start(text: String) -> String:
	if text == "":
		return ""
	var initiative := _init_call_re.search(text) != null
	var m := _foe_re.search(text)
	var enemy := m.get_string(1).strip_edges() if m else ""
	enemy = _foe_adj_re.sub(enemy, "").strip_edges()
	if enemy != "" and (enemy.split(" ").size() > 3 or _foe_bad_re.search(enemy)):
		enemy = ""
	if enemy == "":
		return "Enemy" if initiative else ""
	return enemy.capitalize()


func detect_check(text: String) -> Dictionary:
	if text == "":
		return {}
	var adv := _adv_mode(text)
	if _init_re.search(text):
		return {"ability": "DEX", "skill": "Initiative", "adv": adv}
	if _atk_re.search(text):
		var c := {"type": "attack", "adv": adv}
		var ac = _find(_ac_re, text)
		if ac != null:
			c["ac"] = ac
		return c
	var dm := _dice_re.search(text)
	if dm and _dmg_word_re.search(text):
		var d := _dice(dm.get_string(0))
		d["heal"] = _heal_word_re.search(text) != null
		return d
	var m := _ab_check_re.search(text)
	if m:
		var skill := m.get_string(2).strip_edges()
		if skill == "" and m.get_string(3).to_lower().contains("sav"):
			skill = "saving throw"
		var c2 := {"ability": _AB_FULL[m.get_string(1).to_lower()], "skill": skill, "adv": adv}
		var dc = _find(_dc_re, text)
		if dc != null:
			c2["dc"] = dc
		return c2
	m = _skill_re.search(text)
	if m and _checkroll_re.search(text):
		var skill2 := m.get_string(1).to_lower()
		var c3 := {"ability": Rules.SKILL2AB.get(skill2, ""), "skill": m.get_string(1), "adv": adv}
		var dc2 = _find(_dc_re, text)
		if dc2 != null:
			c3["dc"] = dc2
		return c3
	return {}
