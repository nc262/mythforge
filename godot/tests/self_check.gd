extends Node
## Headless self-check for Rules + Tags. Run:
##   godot --headless --path godot res://tests/self_check.tscn
## Prints SELF-CHECK OK and exits 0, or asserts.

func _ready() -> void:
	var sheet := {
		"level": 5, "abilities": {"STR": 8, "DEX": 16, "WIS": 14},
		"profSkills": ["stealth", "perception"], "profSaves": ["DEX"],
	}
	# Modifiers
	assert(Rules.ability_mod(16) == 3)
	assert(Rules.ability_mod(8) == -1)
	assert(Rules.ability_mod(9) == -1)  # floor, not trunc
	assert(Rules.prof_bonus(sheet) == 3)  # level 5 → +3
	assert(Rules.check_mod(sheet, {"ability": "DEX", "skill": "Stealth"}) == 6)  # 3 + prof
	assert(Rules.check_mod(sheet, {"ability": "DEX", "skill": "save"}) == 6)     # save prof
	assert(Rules.check_mod(sheet, {"ability": "WIS", "skill": "Insight"}) == 2)  # untrained
	# PY-3 - THE SHEET OWNS WHICH ABILITY A SKILL USES, not the narrator. Seen in
	# play: the GM wrote Insight against INT, the bar read d20 +1 and resolved
	# 16 +1 = 17, while the player's own Skills tab said "Insight (WIS) +0" three
	# clicks away. SKILL2AB had known the right answer since it was written and
	# only is_proficient ever asked it.
	#
	# The wrong ability is passed DELIBERATELY here, because that is what the
	# defect looked like - a check that only ever passed the right one would go
	# green with the bug still in.
	assert(Rules.check_ability({"ability": "INT", "skill": "Insight"}) == "WIS",
		"check ability: a named skill overrules the ability the narrator asked for")
	assert(Rules.check_mod(sheet, {"ability": "INT", "skill": "Insight"})
		== Rules.check_mod(sheet, {"ability": "WIS", "skill": "Insight"}),
		"check ability: ...and the modifier is the same either way")
	assert(Rules.check_label({"ability": "INT", "skill": "Insight"}).begins_with("Wisdom"),
		"check ability: ...and the label does not still say Intelligence")
	# A bare ability check and a saving throw have no skill to appeal to, so the
	# tag stays the only source and must be honoured.
	assert(Rules.check_ability({"ability": "STR"}) == "STR",
		"check ability: a bare ability check keeps the ability it was given")
	assert(Rules.check_ability({"ability": "CHA", "skill": "save"}) == "CHA",
		"check ability: a saving throw keeps its ability")
	assert(Rules.check_ability({"ability": "INT", "skill": "Hotwiring"}) == "INT",
		"check ability: a skill the engine does not know keeps the narrator's ability")
	assert(Rules.passive_perception(sheet) == 15)  # 10 + 2 + prof 3
	assert(Rules.attack_mod(sheet, {}) == 6)  # max(STR,DEX) + prof; {} = no gear, said out loud

	# d20 bounds + advantage takes the max
	for i in 200:
		var r := Rules.roll_d20("adv")
		assert(r["roll"] >= 1 and r["roll"] <= 20)
		assert(r["roll"] == maxi(r["rolls"][0], r["rolls"][1]))

	# Check resolution verdicts
	var res := Rules.resolve_check({"ability": "DEX", "skill": "Stealth", "dc": 1}, sheet)
	assert(str(res["text"]).contains("success"))
	assert(res["total"] >= 7)  # 1 + 6 minimum
	res = Rules.resolve_check({"ability": "DEX", "skill": "Stealth", "dc": 99}, sheet)
	assert(str(res["text"]).contains("failure"))
	res = Rules.resolve_check({"type": "damage", "n": 2, "sides": 6, "bonus": 3}, sheet)
	assert(res["total"] >= 5 and res["total"] <= 15)

	# Tag parsing + stripping
	var p := Tags.parse("You slip toward the door.\n[[check ability=DEX skill=Stealth dc=13 adv=1]]")
	assert(p["tags"].size() == 1)
	assert(not str(p["clean"]).contains("[["))
	var c := Tags.check_from_tags(p["tags"])

	# PY-2 - TAG DEBRIS THE PLAYER ACTUALLY SAW. A played session put raw markup
	# in the chat twice: `dc=15]` alone on a line, then all of
	# `[check ability=WIS insight dc=15]`. The model had used SINGLE brackets, so
	# the parser correctly declined to act on it and then showed it verbatim - the
	# player reads markup AND loses the roll. Three shapes escaped the old
	# scrubber; these are the exact strings, not paraphrases of them.
	for debris in [
			"The console hums.
[check ability=WIS insight
dc=15]",
			"Vex leans in with interest.

dc=15]",
			"Echo looks up. [check ability=WIS insight dc=15]",
			"You steady your hand. [check ability=WIS skill=Insight adv=1 reason=\"reading the ledger\" dc=15]",
			"[Active Perception]"]:
		var scrubbed := str(Tags.parse(str(debris))["clean"])
		assert(not scrubbed.contains("dc=15]") and not scrubbed.contains("[check")
			and not scrubbed.contains("[Active"),
			"tag debris: %s survived into the bubble" % scrubbed)
	# ...and PROSE MUST SURVIVE. A scrubber that eats a bracketed aside is a worse
	# bug than the one it fixes, and the blank-line guard is what protects it.
	assert(Tags.parse("He paused [he always did] and looked up.")["clean"].contains("[he always did]"),
		"tag debris: a bracketed aside in prose was eaten")
	assert(Tags.parse("She left.

[I never saw her again.]

The rain kept on.")["clean"].contains("[I never saw her again.]"),
		"tag debris: an aside across paragraphs was eaten")
	assert(Tags.parse("the sign read [VEX'S] in faded letters")["clean"].contains("[VEX'S]"),
		"tag debris: a bracketed sign in prose was eaten")
	# The real protocol still parses, including across a newline.
	assert(Tags.parse("[[check ability=DEX skill=Stealth dc=13]]")["tags"].size() == 1,
		"tag debris: the widened scrubber must not stop a real tag parsing")

	# PY-1 - THE NARRATOR IS NOT TOLD THE NUMBER. Seen in play: the engine handed
	# the GM "bought a Shock Blade (25 credits)" and asked it to colour the
	# exchange, and it wrote "your purse is 30 credits lighter" - a figure nothing
	# in the engine ever produced, in a game whose contract is that the table owns
	# every number. The player keeps the exact amount; only the model's copy loses
	# it, and only parentheticals carrying a digit.
	assert(Composer.without_amounts("bought a Shock Blade (25 credits)") == "bought a Shock Blade",
		"amounts: the price still reaches the narrator")
	assert(Composer.without_amounts("sold a Mono-Knife (3 credits); haggled (won a fifth off)")
		== "sold a Mono-Knife; haggled (won a fifth off)",
		"amounts: a parenthetical WITHOUT a number is flavour and must survive")
	assert(not Composer.without_amounts("At the trader: bought a Shock Blade (25 credits).").contains("25"),
		"amounts: a digit survived into the narrator's copy")
	# The play screen must actually USE it - the helper existing proves nothing.
	var shop_src := FileAccess.get_file_as_string("res://scripts/game.gd")
	var told_at := shop_src.find("Briefly color the exchange")
	assert(told_at >= 0, "amounts: the counter-left prompt is gone")
	assert(shop_src.substr(maxi(0, told_at - 400), 800).contains("without_amounts"),
		"amounts: the counter-left prompt hands the narrator the raw summary again")

	# PY-4 - THE ENGINE MUST NOT TELL THE NARRATOR THE WRONG WORD. The sheet
	# summary hardcoded "Purse: %d gold" for every world, so Neon Spire handed the
	# GM "Purse: 95 gold" and it duly charged the player "50 gold pieces" in a city
	# whose HUD, merchant and starting kit all say credits. The model was
	# repeating us, not inventing. Asserted per world, because a summary that said
	# "credits" everywhere would be the same bug pointing the other way.
	var world_was = GameState.character.get("world_id", "")
	for pair in [["embervale", "gold"], ["neonspire", "credits"]]:
		GameState.character["world_id"] = str(pair[0])
		assert(GameState.currency() == str(pair[1]),
			"currency: %s should trade in %s" % [pair[0], pair[1]])
		var told := Composer.sheet_summary(GameState.sheet())
		assert(told.contains("Purse: %d %s" % [int(GameState.sheet().get("gold", 0)), str(pair[1])]),
			"currency: the narrator is not told %s calls its money %s" % [pair[0], pair[1]])
	GameState.character["world_id"] = "neonspire"
	assert(not Composer.sheet_summary(GameState.sheet()).contains(" gold."),
		"currency: the sheet still says gold in a credits world")

	# PY-6 - THE BANNER FOLLOWS THE PURSE. Buying a 25-credit blade left the
	# merchant reading "Your purse: 4 credits" while the chip row above it still
	# said 29 - two truths on one screen for as long as the player kept shopping.
	# Announced from add_gold, which every delta goes through, so a [[gold]] tag
	# and a sale are covered too and not just the case that was noticed.
	var purse_fired := [0, -1]
	GameState.purse_changed.connect(func(t): purse_fired[0] += 1; purse_fired[1] = t)
	# A known purse first: add_gold clamps at zero, so a delta bigger than the
	# balance would make the arithmetic here wrong rather than the code.
	var s_purse := GameState.sheet()
	s_purse["gold"] = 40
	GameState.set_sheet(s_purse)
	GameState.add_gold(-25)
	assert(purse_fired[0] == 1, "purse: add_gold did not announce the change")
	assert(purse_fired[1] == 15, "purse: announced %d, the sheet says 15" % purse_fired[1])
	assert(int(GameState.sheet().get("gold", 0)) == 15, "purse: the sheet itself did not move")
	GameState.add_gold(5)
	assert(purse_fired[0] == 2 and purse_fired[1] == 20, "purse: a credit does not announce")
	# ...and the play screen must actually listen, or the signal is decoration.
	var chips_src := FileAccess.get_file_as_string("res://scripts/game.gd")
	assert(chips_src.contains("GameState.purse_changed.connect("),
		"purse: the play screen does not listen for a purse change")
	# PY-9 - THE NATURE PAGE MUST SHOW THE ORDER THE SHEET WILL USE. It displayed
	# the sorted roll against the canonical STR..CHA order while new_hero_sheet
	# assigned by class priority, so a Warlock read "15 STR / 9 CHA" on the one
	# page whose promise is "the best land where your class wants them" - and a
	# player rerolls off that screen. The numbers committed were always right; the
	# screen was the lie, which is why this asserts the two AGREE rather than
	# asserting either alone.
	for cls_ab in [["Warlock", "CHA"], ["Wizard", "INT"], ["Cleric", "WIS"], ["Fighter", "STR"], ["Rogue", "DEX"]]:
		var prio_now := Rules.ability_priority(str(cls_ab[0]))
		assert(str(prio_now[0]) == str(cls_ab[1]),
			"nature: a %s wants its best score in %s, not %s" % [cls_ab[0], cls_ab[1], prio_now[0]])
		var built := GameState.new_hero_sheet("Probe", "Human", str(cls_ab[0]), [15, 14, 13, 12, 10, 8] as Array[int])
		var abil: Dictionary = built.get("abilities", {})
		var best := ""
		for ab_k in abil:
			if best == "" or int(abil[ab_k]) > int(abil[best]):
				best = str(ab_k)
		assert(best == str(cls_ab[1]),
			"nature: a %s committed its best score to %s, but the page shows %s" % [cls_ab[0], best, cls_ab[1]])
	# The forge must READ that same order rather than keeping its own copy.
	var forge_src := FileAccess.get_file_as_string("res://scenes/forge/character_forge.gd")
	assert(forge_src.contains("Rules.ability_priority(str(draft[\"cls\"]))"),
		"nature: the forge displays the roll against its own order again")
	# PY-10 - the standard array can no longer be built into an illegal state. The
	# refusal on Strike is real and stays; the pickers swap so it is unreachable.
	assert(forge_src.contains("SWAP, do not duplicate"),
		"nature: the standard-array pickers no longer swap")
	assert(forge_src.contains("must be used exactly once"),
		"nature: the array refusal was removed — the swap is a convenience, not the guard")
	GameState.character["world_id"] = world_was
	assert(c["ability"] == "DEX" and c["skill"] == "Stealth" and int(c["dc"]) == 13 and c["adv"] == "adv")
	c = Tags.check_from_tags(Tags.parse('The blade bites. [[damage roll=2d6+3]]')["tags"])
	assert(c["type"] == "damage" and c["n"] == 2 and c["sides"] == 6 and c["bonus"] == 3)
	c = Tags.check_from_tags(Tags.parse("[[heal roll=1d8]]")["tags"])
	assert(c["heal"] == true)
	c = Tags.check_from_tags(Tags.parse("[[attack ac=14]]")["tags"])
	assert(c["type"] == "attack" and int(c["ac"]) == 14)

	# Prose fallback
	c = Tags.detect_check("Make a Dexterity (Stealth) check, DC 13 — you have advantage.")
	assert(c["ability"] == "DEX" and int(c["dc"]) == 13 and c["adv"] == "adv")
	c = Tags.detect_check("Roll for initiative!")
	assert(c["skill"] == "Initiative")
	c = Tags.detect_check("Make an attack roll against AC 15.")
	assert(c["type"] == "attack" and int(c["ac"]) == 15)
	c = Tags.detect_check("The arrow deals 1d8+2 damage.")
	assert(c["type"] == "damage" and c["sides"] == 8)
	c = Tags.detect_check("Make a Wisdom saving throw.")
	assert(c["ability"] == "WIS" and str(c["skill"]).contains("sav"))
	assert(Tags.detect_check("You walk into the tavern.").is_empty())

	# Extracted data tables loaded and queryable
	assert(Rules.spells.size() > 50)
	assert(Rules.bestiary.size() > 50)
	for t in ["class_presets", "heritages", "condition_fx", "feats", "caster_slots", "vendor_stock"]:
		assert(Rules.tables.has(t), "missing table " + t)
	assert(not Rules.spell_named("misty step").is_empty())  # case-insensitive
	assert(Rules.spell_named("Totally Fake Spell").is_empty())

	# Phase 2b: items, AC, XP, casting math
	var dagger := Rules.mk_item("Rusty Dagger", "rare")
	assert(dagger["type"] == "weapon" and dagger["dmg"] == "1d4" and dagger["atk"] == 1)
	var plate := Rules.mk_item("Full Plate", "common")
	assert(plate["type"] == "armor" and plate["acBonus"] == 6)
	assert(Rules.mk_item("Oak Shield")["acBonus"] == 2)
	assert(Rules.sell_value("rare") == 32)
	# eff_ac: plate (+6, DEX zeroed) + shield (+2) on a DEX 16 sheet = 18
	var s2 := {"cls": "Fighter", "abilities": {"DEX": 16, "CON": 14, "WIS": 10}}
	var inv2 := {"items": [plate, Rules.mk_item("Oak Shield")], "equipped": {"armor": plate["id"], "shield": Rules.mk_item("Oak Shield")["id"]}}
	inv2["equipped"]["shield"] = inv2["items"][1]["id"]
	assert(Rules.eff_ac(s2, inv2) == 18)
	# Unarmored Barbarian: 10 + DEX 3 + CON 2 = 15
	assert(Rules.eff_ac({"cls": "Barbarian", "abilities": {"DEX": 16, "CON": 14}}, {"items": [], "equipped": {}}) == 15)
	# Weapon atk feeds attack_mod
	var winv := {"items": [dagger], "equipped": {"weapon": dagger["id"]}}
	assert(Rules.attack_mod(sheet, winv) == 7)  # 6 + rare dagger's +1
	# XP curve: level 2 at 100, level 3 at 300
	assert(Rules.xp_for_level(2) == 100 and Rules.xp_for_level(3) == 300)
	assert(Rules.level_for_xp(299) == 2 and Rules.level_for_xp(300) == 3)
	# Caster slots at level 5 include L3
	var slots5 := Rules.full_caster_slots(5)
	assert(int(slots5["3"]["max"]) > 0 and int(slots5["4"]["max"]) == 0)
	# Spell save DC: level 5 Wizard INT 16 → 8 + 3 + 3 = 14
	assert(Rules.spell_save_dc({"cls": "Wizard", "level": 5, "abilities": {"INT": 16}}) == 14)

	# PS-1 — A LEVEL-1 HERO HAS THEIR CLASS FEATURE.
	#
	# The forge wrote HERITAGE traits into sheet.features, which the sheet renders
	# under "Class Features" and which feature_action_key() matches to put a
	# usable action on the HUD. So a level-1 Fighter had no Second Wind, a
	# Barbarian no Rage, and the "Class Features" list was their heritage —
	# repeated again on the Story page. Level-up only grants the level just
	# reached, so level 1's features were lost the moment the hero was forged.
	assert(Rules.class_features_upto("Fighter", 1).any(func(f): return str(f).begins_with("Second Wind")))
	assert(Rules.class_features_upto("Barbarian", 1).any(func(f): return str(f).begins_with("Rage")))
	assert(Rules.class_features_upto("Paladin", 1).any(func(f): return str(f).begins_with("Lay on Hands")))
	# It must ACCUMULATE, not report only the newest level.
	var f5 := Rules.class_features_upto("Fighter", 5)
	assert(f5.any(func(f): return str(f).begins_with("Second Wind")))     # still there at 5
	assert(f5.any(func(f): return str(f).begins_with("Action Surge")))    # level 2
	assert(f5.size() > Rules.class_features_upto("Fighter", 1).size())
	# No heritage trait may masquerade as a class feature.
	for race in ["Human", "Half-Orc", "Elf"]:
		for t in Rules.tables.get("heritages", {}).get(race, {}).get("traits", []):
			assert(not Rules.class_features_upto("Fighter", 5).has(str(t)))
	# And the feature must actually REACH the HUD, or it is a line of text.
	assert(GameState.feature_action_key(str(Rules.class_features_upto("Fighter", 1)[0])) == "Second Wind")

	# PS-2 — NO HERO LEAVES THE FORGE WITH A SWORD AND NOTHING ELSE.
	#
	# Both kit paths can hand back exactly one weapon (a compiled world whose
	# asset language invented no armour forms does), and neither ever granted
	# sundries. The floor fills only what is MISSING.
	var lone_sword := [{"name": "Longsword", "type": "weapon"}]
	var gaps := Rules.kit_gaps(lone_sword, "fantasy")
	assert(not gaps.has("Club"))                            # already armed
	assert(gaps.has("Traveler's Leathers"))                 # but unarmoured
	assert(gaps.any(func(g): return str(g).begins_with("Rations")))
	# A generous kit is left alone apart from sundries.
	var full := [{"name": "Longsword", "type": "weapon"}, {"name": "Chain Shirt", "type": "armor"}]
	var gaps2 := Rules.kit_gaps(full, "fantasy")
	assert(not gaps2.has("Club") and not gaps2.has("Traveler's Leathers"))
	# Nothing is added twice.
	var already := [{"name": "Torch", "type": "misc"}]
	assert(not Rules.kit_gaps(already, "fantasy").has("Torch"))
	# An empty-handed hero gets armed.
	assert(Rules.kit_gaps([], "fantasy").has("Club"))
	# Family-flavoured: a runner carries no tinderbox.
	var cyber := Rules.kit_gaps([], "cyber")
	assert(not cyber.has("Tinderbox"))
	assert(cyber.any(func(g): return str(g).begins_with("Ration Bars")))
	assert(Rules.starting_sundries("nonesuch") == Rules.starting_sundries("_"))

	# UI-1 — TAG DEBRIS NEVER REACHES THE BUBBLE.
	#
	# `_tag_re` needs a closing "]]", so an unclosed "[[Perception" and a
	# single-bracket "[Active Perception]" were invisible to the parser: it could
	# neither act on them nor strip them, and they rendered verbatim.
	var d1 := Tags.parse("You edge along the ledge.
[[Perception")
	assert(not d1["clean"].contains("[["))
	assert(d1["clean"].contains("You edge along the ledge."))
	var d2 := Tags.parse("The lock clicks. [Active Perception] The hall is quiet.")
	assert(not d2["clean"].contains("["))
	assert(d2["clean"].contains("The lock clicks.") and d2["clean"].contains("The hall is quiet."))
	# A real tag still parses AND still leaves clean prose behind it.
	var d3 := Tags.parse("You slip past. [[check ability=DEX skill=Stealth dc=13]]")
	assert(d3["tags"].size() == 1 and str(d3["tags"][0]["name"]) == "check")
	assert(d3["clean"] == "You slip past.")
	# PROSE MUST SURVIVE. A bracket is legal English, and eating the player's
	# aside would be a worse bug than the one being fixed.
	var d4 := Tags.parse("She hands you the ledger [it is warm] and says nothing.")
	assert(d4["clean"].contains("[it is warm]"))
	var d5 := Tags.parse("The sign reads [CLOSED].")
	assert(d5["clean"].contains("[CLOSED]"))
	# And the cut must not leave a scar.
	assert(not Tags.parse("A step. [[loot name=\"Rope\"]] Another.")["clean"].contains("  "))

	# UI-2 — no two Destiny monuments may share a name. Five nodes all reading
	# "Gift of Growth" is five nodes the player cannot tell apart. Asked of the
	# REAL node list — a check that builds its own list proves nothing about the
	# screen it is named for.
	var keep_st := GameState.state
	GameState.state = {"sheet": {"cls": "Fighter", "level": 20, "race": "Human",
		"abilities": {"STR": 14, "DEX": 12, "CON": 13, "INT": 10, "WIS": 10, "CHA": 10}}}
	var tree = load("res://scenes/ui/skill_tree.gd").new()
	tree._build()
	var labels := {}
	var dupes: Array[String] = []
	for n in tree._nodes:
		if str(n.get("kind", "")) != "milestone":
			continue
		var lbl := str(n.get("label", ""))
		if labels.has(lbl):
			dupes.append(lbl)
		labels[lbl] = true
	tree.free()
	GameState.state = keep_st
	assert(dupes.is_empty())          # every monument is nameable
	assert(labels.size() >= 6)        # 5 ASI + subclass + apotheosis, all distinct

	# ── THE WORLD GROWS: places, regions, scope ─────────────────────────────
	#
	# The map was three disagreeing answers to "what places exist", and for a
	# FORGED world every pin defaulted to (50,50) and stacked on the chart's
	# centre — the Worldsmith is never asked for x/y and nothing added them.
	var keep_c := GameState.character
	var keep_s := GameState.state
	GameState.character = {"id": "dm-geo-probe", "world_id": "cw-geo-probe"}
	GameState.state = {"sheet": {"name": "Probe", "level": 1,
		"abilities": {"STR": 10, "DEX": 10, "CON": 10, "INT": 10, "WIS": 10, "CHA": 10}},
		"world": {"here": "", "regions": [{"name": "The Reach"}, {"name": "The Deeps"}],
			"places": [{"name": "Hollowmere", "kind": "settlement", "region": "The Reach"},
				{"name": "Gull's Rest", "kind": "tavern", "region": "The Reach"},
				{"name": "The Drowned Stair", "kind": "ruin", "region": "The Deeps"}]}}
	# NO TWO PLACES MAY SHARE A PIXEL. This is the bug that made a forged world's
	# Atlas one dot: assert the failure, not that coordinates merely exist.
	var pts := {}
	for pl in GameState.places():
		var k := "%d,%d" % [int(pl["x"]), int(pl["y"])]
		assert(not pts.has(k))          # stacked pins = the chart is a lie
		pts[k] = true
	assert(pts.size() == 3)
	# Places of different regions must not land on top of each other either.
	var reach := GameState.region_at("The Reach")
	var deeps := GameState.region_at("The Deeps")
	assert(reach.distance_to(deeps) > 5.0)
	# Deterministic: the same world laid out twice is the same map.
	var first := GameState.places()
	var again := GameState.places()
	for i in first.size():
		assert(first[i]["x"] == again[i]["x"] and first[i]["y"] == again[i]["y"])

	# SCOPE IS EARNED. A level-1 party may charter next door, not a continent.
	assert(Rules.scope_allowed("local", 1))
	assert(not Rules.scope_allowed("regional", 1))
	assert(not Rules.scope_allowed("far", 1))
	assert(Rules.scope_allowed("far", 7))
	assert(Rules.scope_for_level(1) == "local")
	assert(Rules.scope_for_level(20) == "far")
	# The GM's power, and the engine's veto.
	assert(GameState.add_place({"name": "Saltwick", "kind": "settlement",
		"scope": "local", "region": "The Reach"}) == "")
	assert(GameState.places().size() == 4)
	assert(GameState.add_place({"name": "Saltwick"}) != "")        # no duplicates
	assert(GameState.add_place({"name": ""}) != "")                # no nameless places
	assert(GameState.add_place({"name": "The Far Waste", "scope": "far"}) != "")  # unearned
	assert(GameState.add_region({"name": "Beyond"}) != "")         # regions are far-gated
	# ...and a level-7 party opens the frontier.
	GameState.state["sheet"]["level"] = 7
	assert(GameState.add_place({"name": "The Far Waste", "scope": "far"}) == "")
	assert(GameState.add_region({"name": "Beyond"}) == "")
	assert(GameState.regions().size() == 3)
	# DENSITY: a region fills up, or twenty sessions of GM whim become noise.
	GameState.state["sheet"]["level"] = 20
	var refused := ""
	for i in 20:
		var why := GameState.add_place({"name": "Filler %d" % i, "region": "The Reach"})
		if why != "":
			refused = why
			break
	assert(refused != "")
	assert(GameState.region_place_count("The Reach") <= Rules.REGION_PLACE_CAP)
	# DISTANCE COSTS TIME. It used to be one tick to anywhere.
	GameState.state["world"]["here"] = "Hollowmere"
	assert(GameState.travel_cost("Gull's Rest") >= 1)
	# The GM is TOLD its reach, or it invents a continent and gets refused.
	var geo := Composer.geography_context()
	assert(geo.contains("The Reach") and geo.contains("REGIONS"))
	assert(geo.contains("YOUR REACH"))
	GameState.character = keep_c
	GameState.state = keep_s

	# EVERY SHIPPED WORLD HAS REGIONS, AND EVERY SHIPPED PLACE STANDS IN ONE.
	#
	# Place-creation attaches a new place to a region. Without regions in the six
	# worlds people actually play, the whole mechanic is dead in exactly the
	# content that ships — new places would hang off nothing and pile onto the
	# chart's centre ring.
	#
	# Three of the six also had NO x/y at all (saltmarsh, fimbulreach,
	# brasshaven), so they stacked before any of this was built.
	var keep_c2 := GameState.character
	var keep_s2 := GameState.state
	for wid in ["embervale", "neonspire", "everyday", "saltmarsh", "fimbulreach", "brasshaven"]:
		var regs: Array = Rules.world_regions(wid)
		assert(regs.size() >= 2)                     # a world with one region has no shape
		var rnames := {}
		for r in regs:
			assert(str(r.get("name", "")) != "" and str(r.get("lore", "")) != "")
			rnames[str(r["name"])] = true
		assert(rnames.size() == regs.size())          # no two regions share a name
		# Every shipped place names a region that exists.
		for l in Rules.world_locations(wid):
			var rg := str(l.get("region", ""))
			assert(rg != "")
			assert(rnames.has(rg))
		# ...and laid out through GameState, no two places share a pixel.
		GameState.character = {"id": "dm-layout-%s" % wid, "world_id": wid}
		GameState.state = {"sheet": {"level": 1}, "world": {}}
		var pts2 := {}
		for pl in GameState.places():
			var k2 := "%d,%d" % [int(pl["x"]), int(pl["y"])]
			assert(not pts2.has(k2))                  # stacked pins = the chart is a lie
			pts2[k2] = true
		assert(pts2.size() == Rules.world_locations(wid).size())
	GameState.character = keep_c2
	GameState.state = keep_s2

	# THE SHIPPED WORLDS MUST BE FINDABLE BESIDE THE EXE, not only inside it.
	# The zips are no longer bundled (a 3.02 GB single file cannot be published),
	# so `res://baked` does not exist in an export and the game would ship with
	# NO WORLDS if this search were pck-only. No other harness covers this: they
	# all run from source, where res://baked is right there.
	var dirs: Array[String] = Compiler.baked_dirs()
	assert(dirs.has("res://baked"))                   # editor and harnesses
	assert(dirs.size() >= 2)                          # and somewhere beside the exe
	var beside := false
	for dd in dirs:
		if not dd.begins_with("res://") and dd.ends_with("baked"):
			beside = true
	assert(beside)

	# UI-7 — THE ITEM PROMPT MUST NAME THE THING, NOT THE WEATHER.
	#
	# Measured against the real image engine, one item, three prompts:
	#   "…, high fantasy oil painting, candlelit"  → a lit CANDLE on a hilt
	#   the same with "candlelit" removed          → a blade, wrong silhouette
	#   plus a shape clause                        → a blade
	#
	# The atmosphere clause becomes the SUBJECT on a 512 px icon; the compiler
	# learned that the hard way ("…lantern light" turned a sword into a lantern)
	# and the legacy per-name path had to learn it too.
	#
	# The third line originally read "a correct short blade". It was not. Rendered
	# again on 2026-08-04 it is a full-length cruciform sword, and so are a
	# gladius clause and a wakizashi clause — see KI-5 below. The clause helps
	# when it names a CATEGORY and cannot help when it names a size.
	assert(Rules.shape_clause("Iron Dagger").contains("dagger"))
	assert(Rules.shape_clause("Greataxe").contains("axe"))
	assert(Rules.shape_clause("Healing Potion").contains("bottle"))
	# Every clause must be derived from a word IN the name — a shape the item
	# does not claim would be worse than no shape at all.
	for pair in Rules.SHAPE_WORDS:
		assert(str(pair[1]) != "")
	assert(Rules.shape_clause("Widget of Nonsense") == "")   # unknown → say nothing
	# And the item flavour must drop the atmosphere while keeping the medium.
	var keep_w := GameState.character
	GameState.character = {"id": "dm-flavor-probe", "world_id": "embervale"}
	var flav_full := Art.world_flavor()
	var item_f := Art.item_flavor()
	assert(item_f != "")
	assert(not item_f.contains(","))          # medium only, no trailing weather
	assert(flav_full.begins_with(item_f))     # and it is genuinely the head of it
	# …and every key whose PROMPT carries that flavour must carry the world in
	# the KEY too, or one world is served another's paintings. `race-tiefling.png`
	# sat in the cache with no family on it while `_race_prompt` fed it
	# `world_flavor()` — so a Tiefling painted in Embervale was handed straight
	# back in Neonspire. Fantasy stays unsuffixed on purpose; every other family
	# must differ from it AND from each other.
	var fam_keys := {}
	for probe in [["embervale", "fantasy"], ["neonspire", "cyber"], ["brasshaven", "steam"]]:
		GameState.character = {"id": "dm-key-probe", "world_id": str(probe[0])}
		for k in [Art.race_key("Tiefling"), Art.item_key("Healing Potion"),
				Art.beast_key("ogre"), Art.map_key("The Ember & Oak"),
				Art.npc_key("Cael Mercer"), Art.foe_key("Samuel Jenkins"),
				Art.class_key("Wizard"), Art.bg_key("Acolyte")]:
			assert(not fam_keys.has(k),
				"art key '%s' is reused across worlds — its prompt is world-flavored, so the first world to paint it wins" % k)
			fam_keys[k] = true
	GameState.character = {"id": "dm-key-probe", "world_id": "embervale"}
	assert(Art.race_key("Tiefling") == "race-tiefling")        # fantasy: unsuffixed, as shipped
	assert(Art.fam_base(Art.beast_key("ogre")) == "beast-ogre")
	GameState.character = {"id": "dm-key-probe", "world_id": "neonspire"}
	assert(Art.fam_base(Art.beast_key("ogre")) == "beast-ogre")  # the slug survives the round trip
	GameState.character = keep_w
	# …and every SHIPPED world must resolve to its own family without anyone
	# having entered it first. A world absent from BUILTIN falls through to the
	# "fantasy" default, and because art keys are family-scoped it then eats
	# Embervale's paintings whole. saltmarsh shipped that way and it took a
	# real warm run to notice: 0 pictures painted, 0.0 minutes, everything it
	# asked for already on disk.
	var shipped: Array = Rules.worlds_json.get("worlds", [])
	for w in shipped:
		var wid := str(w.get("id", ""))
		if wid == "":
			continue
		assert(WorldSkin.BUILTIN.has(wid),
			"shipped world '%s' is not in WorldSkin.BUILTIN — it resolves to the fantasy default and will be served Embervale's art" % wid)

	# Phase 3: combat helpers
	assert(Combat.weapon_dmg_type("Warhammer") == "bludgeoning")
	assert(Combat.weapon_dmg_type("Longbow") == "piercing")
	assert(Combat.weapon_dmg_type("Greatsword") == "slashing")
	assert(Combat.bestiary_for("a rattling skeleton warrior")["vuln"].has("bludgeoning"))
	assert(Combat.weapon_props("Rapier")["finesse"] == true)
	assert(Combat.weapon_props("Longbow")["ranged"] == true)
	assert(str(Combat.weapon_props("Longsword")["versatile"]) == "1d10")
	var hp := Combat.enemy_hp_guess("goblin")
	assert(hp >= 3 and hp <= 30, "a first goblin has %d health" % hp)      # 6 to 12, at the pace of level 1
	# Combat-start prose fallback
	assert(Tags.detect_combat_start("A goblin lunges from the shadows!") == "Goblin")
	assert(Tags.detect_combat_start("Roll for initiative!") == "Enemy")
	assert(Tags.detect_combat_start("You notice that the thieves who attacked you have taken 9 gold.") == "", "a memory of thieves is a fight")
	assert(Tags.detect_combat_start("An opportunity attack strikes at you") == "")
	assert(Tags.detect_combat_start("You walk into the tavern.") == "")
	# R8-07 — the player declaring an attack must open a fight. `figure` is on the
	# GM-prose blacklist on purpose; a player naming it is intent, not a false hit.
	assert(Tags.detect_player_attack("I draw my blade and attack the hooded figure.") == "Hooded Figure")
	assert(Tags.detect_player_attack("I tear down the veils and charge the thing lurking in the corridor.") == "Thing")
	assert(Tags.detect_player_attack("I look around, taking in the details.") == "")
	assert(Tags.detect_player_attack("I ask the keeper about the road north.") == "")
	assert(LocalGM.runs_blank('{ "events": [' + " \r\n\n ".repeat(12)) and not LocalGM.runs_blank('{\n        "events": [\n            "A cart lost a wheel."'), "blank lines are not caught, or an indent is")
	assert(Composer.without_signoff("She waits.\n\nTo act on?") == "She waits." and Composer.without_signoff("She waits.\nWhat do you do next?") == "She waits." and Composer.without_signoff("\"What do you want?\" she asks.") == "\"What do you want?\" she asks.", "the last page is handed back with its sign-off, or without its speech")
	# BT-18: a roll the sheet knows, against a number the engine set, or none at all.
	for ask in [[{"ability": "PER", "skill": ""}, "WIS", "Perception", 12], [{"ability": "WIS,", "skill": "", "dc": 15}, "WIS", "", 15], [{"ability": "INT", "skill": "Bardic"}, "INT", "Performance", 12],
			[{"ability": "", "skill": "Perception or Insight", "dc": 90}, "WIS", "Perception", 25], [{"ability": "DEX", "skill": "Sleight-of-Hand"}, "DEX", "Sleight of Hand", 12], [{"ability": "", "skill": "save"}, "", "", 0], [{"ability": "", "skill": "", "dc": 13}, "", "", 0]]:
		var lc := Rules.legal_check(ask[0], 12)
		assert(str(lc.get("ability", "")) == ask[1] and str(lc.get("skill", "")) == ask[2] and int(lc.get("dc", 0)) == ask[3], "asked for %s, the engine rolls %s" % [ask[0], lc])
	for i in 20:
		assert(int(Rules.resolve_check(Rules.legal_check({"type": "damage", "n": 9, "sides": 12, "bonus": 5}, 12), GameState.sheet())["total"]) <= 6, "a page took more than half your health")
	assert(str(Tags.parse("He lunges. [check ability=DEX]")["tags"][0]["attrs"]["ability"]) == "DEX" and Tags.parse("A door. [spell-attack +7]")["clean"] == "A door." and Tags.parse("She winks [as ever].")["clean"].contains("[as ever]"), "a tag short of a bracket is on the page")
	assert(Chronicle.in_scene("man", "Two men sit by a fire.") and not Chronicle.in_scene("wolf", "Two men sit by a fire."), "men by the fire, and no man to fight")
	for said in ["I cut his throat", "I throw my axe at the other one", "I rush both of them", "I slam his head on the bar", "I smash a bottle over his head", "I crack my mug across the closest guy's jaw"]:
		assert(Tags.points_at_someone(said), "not read as a blow: %s" % said)
	for said in ["I shoot her a smile", "I shove her behind the bar", "I cut her free", "I cut him loose", "I rush her out of the door", "Should I kill him?", "I kick a chair and walk up to him", "I threaten to cut his throat", "I throw a coin on the bar and stare at them"]:
		assert(not Tags.points_at_someone(said), "read as a blow: %s" % said)
	assert(Tags.hits_a_thing("I hit the dummy with my sword") and not Tags.hits_a_thing("I hit the guard by the door"), "a thing and a person are mixed up")
	# BT-14: the plain ones need no model; the rest are left to it ("") or refused.
	var _yard := "Three thugs have the keeper backed against the bar. A giant spider watches. The nearest deckhand of two deckhands yawns."
	for said in {"I shoot an arrow at the thugs": "Thug x3", "I swing my cutlass at the nearest deckhand!": "Deckhand x2", "I kick the giant spider": "Spider",
			"I creep up behind the thug and stab him": "Thug x3", "I attack the ice jotun": "", "I hit the bar with my fist": "", "If they move I attack the thug": "", "I throw a coin to the keeper": ""}.keys():
		var want: String = {"I shoot an arrow at the thugs": "Thug x3", "I swing my cutlass at the nearest deckhand!": "Deckhand x2", "I kick the giant spider": "Spider", "I creep up behind the thug and stab him": "Thug x3"}.get(said, "")
		var got := Chronicle.foes_from(Tags.plain_target(said, _yard), _yard, said)
		assert(got == want, "'%s' opens a fight with '%s', not '%s'" % [said, got, want])
	for many in {"Wolves": "Wolf", "dire wolves": "dire wolf", "Thieves": "Thief", "Dwarves": "Dwarf", "Guardsmen": "Guardsman", "Mercenaries": "Mercenary", "Harpies": "Harpy", "Witches": "Witch", "Zombies": "Zombie", "Orcs": "Orc", "boss": "boss", "Wolf": "Wolf", "Harpy": "Harpy"}:
		var one := Tags.singular(many)
		assert(one == {"Wolves": "Wolf", "dire wolves": "dire wolf", "Thieves": "Thief", "Dwarves": "Dwarf", "Guardsmen": "Guardsman", "Mercenaries": "Mercenary", "Harpies": "Harpy", "Witches": "Witch", "Zombies": "Zombie", "Orcs": "Orc"}.get(many, many), "one of the %s is a %s" % [many, one])
		assert(one == many or Tags.how_many(one, "Three %s step out." % many) == 3, "three %s are counted as %d" % [many, Tags.how_many(one, "Three %s step out." % many)])
	var leap := "Two wolves slip out of the ferns. The wolves attack!"
	assert(Chronicle.foes_from(Tags.detect_combat_start(leap), leap) == "Wolf x2", "two wolves come out as %s" % Chronicle.foes_from(Tags.detect_combat_start(leap), leap))
	assert(Tags.bodies("Three mercenaries and two harpies.") == ["mercenary", "harpy"], "mercenaries are not in the scene")
	assert(Tags.how_many("bandit", "The bandits' tents sag. A single figure sits by the fire.") == 1 and Tags.how_many("wolf", "Wolves howl.") == 2 and Tags.how_many("guard", "Behind them, half a dozen armed guards.") == 6, "the story's own count is not the one on the board")
	assert(not Tags.sounds_violent("How many could we kill?") and Tags.sounds_violent("I put my dagger to his throat"), "the gate before the model is wrong")
	# PY-31: the narrator is given its own last page, right before the language pin.
	var _was_t: Array = Chronicle.transcript
	Chronicle.transcript = [{"role": "user", "content": "I open the crypt."}, {"role": "assistant", "content": "The lid grinds aside."}]
	var _env := Composer.envelope("I wait.")
	assert(_env.find("The lid grinds aside.") > _env.find(Composer.PROTOCOL) and _env.find("The lid grinds aside.") < _env.find("[LANGUAGE:"), "the narrator no longer sees what it last said")
	Chronicle.transcript = _was_t
	# PY-32: the turn moves the pin, but never to a place it did not name.
	var _was_c = GameState.character
	var _was_s = GameState.state
	GameState.character = {"id": "dm-stand", "world_id": "embervale"}
	GameState.state = {"world": {"here": "Hearthwood Market"}}
	GameState.stand("The Old Chapel", "a dark cave", "I crawl down the hole.")
	assert(GameState.here() == "Hearthwood Market" and GameState.state["world"]["away"] and Composer.scene_context().contains("a dark cave (near Hearthwood Market)"), "a turn that names no place moved the pin")
	GameState.stand("The Ember & Oak", "common room", "We step into the Ember & Oak.")
	assert(GameState.here() == "Hearthwood Market" and not GameState.state["world"]["away"] and Combat.stencil_for("Hearthwood Market", "settlement", GameState.spot()) == "hall", "the town's own tavern is not fought in as a tavern")
	assert(GameState.whereabouts() == "The Ember & Oak, Hearthwood Market", "in the tavern, the header says %s" % GameState.whereabouts())
	for at in [["none of these", "the ground of a tavern common room"], ["Hearthwood Market", "tavern common room"]]:
		GameState.stand(at[0], at[1], "The thug falls.")
		assert(GameState.spot() == "The Ember & Oak, tavern common room" and not GameState.out_of_town(), "still in the tavern, and it reads '%s'" % GameState.spot())
	GameState.stand("Hearthwood Market", "market square", "Out into the market.")
	assert(GameState.whereabouts() == "Hearthwood Market", "out of the tavern, the header keeps you in it")
	GameState.stand("none of these", "muddy road", "I leave town.")
	assert(Combat.stencil_for("", "", GameState.spot()) == "clearing" and Combat.stencil_for("Hearthwood Market", "settlement", "muddy road") == "street" and Combat.stencil_for("", "", "narrow alley") == "street", "a country road has houses along it, or a town's has none")
	GameState.stand("none of these", "roadside inn", "I step into the inn.")
	assert(GameState.whereabouts() == "Roadside Inn", "an inn on the road is taken for the town's")
	GameState.stand("The Old Chapel", "nave", "I walk to the old chapel.")
	assert(GameState.here() == "The Old Chapel" and GameState.spot() == "nave", "the story no longer moves the pin")
	GameState.character = _was_c
	GameState.state = _was_s
	# R11-01 — the parser must still SEE an attack roll in GM prose. Suppressing
	# it is game.gd's job (a generic d20 has no reach, target, AC or damage, so a
	# natural 20 landed at 55 ft and left the foe on full HP); the parser reports
	# what it read. If this ever returns {} the suppression has moved into the
	# wrong layer and out-of-combat attack rolls will have gone silent too.
	assert(str(Tags.detect_check("Make an attack roll against AC 14.").get("type", "")) == "attack",
		"the parser still reports an attack roll")
	# Tag: combat-start foes parse via check_from_tags path
	var ct := Tags.parse('[[combat-start foes="goblin x3, goblin boss"]]')
	assert(ct["tags"][0]["name"] == "combat-start" and str(ct["tags"][0]["attrs"]["foes"]).contains("x3"))

	# Full simulated fight: enter, swing until victory, finish, collect XP.
	GameState.character = {"id": "godot-selfcheck", "name": "Test"}
	GameState.state = {"sheet": {"name": "Test Fighter", "cls": "Fighter", "level": 3, "hp": 24, "hpMax": 24,
		"xp": 300, "abilities": {"STR": 16, "DEX": 12, "CON": 14}, "profSkills": [], "profSaves": [],
		"hitDie": 10, "conditions": [], "spells": [], "features": [], "gold": 0}}
	assert(Combat.enter("Goblin") != "")
	assert(Combat.active())
	var cdat := Combat.data()
	assert(cdat["combatants"].size() == 2)
	var gob_id := ""
	for m in cdat["combatants"]:
		if m["side"] == "enemy":
			gob_id = str(m["id"])
	var won := false
	Combat.ensure_positions()
	var toe_to_toe := Combat.positions()
	toe_to_toe[gob_id] = [int(toe_to_toe["pc"][0]) + 1, int(toe_to_toe["pc"][1])]
	Combat.save_positions(toe_to_toe)
	_hero_turn()
	for i in 200:
		var r: Dictionary = Combat.player_attack(gob_id)
		if bool(r["won"]):
			won = true
			break
		if not bool(r["spent"]):
			Combat.next_turn()  # cycle the round so the action budget refreshes
			Combat.next_turn()
	assert(won, "fighter should eventually drop a goblin")
	# Battle grid: seating, distance, movement budget, enemy approach
	_hero_turn(true)
	Combat.combatant(gob_id)["hp"] = 7   # the fallen block nothing, so stand him up
	Combat.save_positions({})
	var pos := Combat.ensure_positions()
	assert(pos.has("pc") and pos.has(gob_id), "everyone gets a seat")
	assert(Combat.distance([0, 0], [3, 4]) == 4)  # Chebyshev
	var start_cell: Array = Combat.cell_of("pc")
	var budget0 := int(Combat.move_budget(Combat.data()).get("left", 0))
	assert(budget0 >= 5, "hero has a real move budget")
	assert(Combat.move_pc([start_cell[0] + 1, start_cell[1]]), "one step is legal")
	assert(int(Combat.move_budget(Combat.data()).get("left", 0)) == budget0 - 1)
	assert(not Combat.move_pc(Combat.cell_of(gob_id)), "occupied squares refuse")
	var d0 := Combat.distance(Combat.cell_of(gob_id), Combat.cell_of("pc"))
	if d0 > 1:
		Combat.walk(gob_id, Combat.plan(gob_id)["path"])
		assert(Combat.distance(Combat.cell_of(gob_id), Combat.cell_of("pc")) < d0, "foes close in")

	# R9-01 — reach is enforced in Combat.player_attack itself, not only on the
	# token-click path. The playtest landed a melee blow at 50 ft by using the
	# action-bar link, which reached the function directly and skipped the guard.
	if Combat.distance(Combat.cell_of(gob_id), Combat.cell_of("pc")) > 1:
		var revived := Combat.data()
		var was_hp := 0
		for x in revived["combatants"]:
			if str(x.get("id", "")) == gob_id:
				was_hp = int(x.get("hp", 0))
				x["hp"] = maxi(was_hp, 7)   # earlier asserts may have felled him
		Combat.save(revived)
		var far_swing: Dictionary = Combat.player_attack(gob_id)
		assert(str(far_swing["msg"]).contains("ft away"), "melee out of reach is refused")
		assert(not bool(far_swing["spent"]), "a refused swing costs no action")
		var restored := Combat.data()   # leave the board exactly as we found it
		for x in restored["combatants"]:
			if str(x.get("id", "")) == gob_id:
				x["hp"] = was_hp
		Combat.save(restored)

	# Terrain: the engine lays the field. Every square gets a role, the same
	# (stencil, world, seed) lays the same field twice, and a role means what
	# ROLES says it means.
	Combat.lay_battlefield("shore", "fimbulreach", 7)
	var every_cell_laid := true
	for x in Combat.field_size().x:
		for y in Combat.field_size().y:
			if Combat.role_at([x, y]) == "":
				every_cell_laid = false
	assert(every_cell_laid, "a laid battlefield leaves no square without a role")
	# Every world's default ground must be walkable at full speed, and every role
	# it names must exist. "mud" as saltmarsh's open ground made 90% of a clearing
	# difficult; a world id typo'd against world.json silently borrowed another
	# world's ground (saltmarsh-reach -> embervale's grass).
	for wid in Combat.WORLD_GROUND:
		var ground: Dictionary = Combat.WORLD_GROUND[wid]
		for slot in ["open", "rough", "floor"]:
			assert(Combat.ROLES.has(str(ground[slot])),
				"%s's %s ground is a real role" % [wid, slot])
		assert(int(Combat.ROLES[str(ground["open"])]["move"]) == 1,
			"%s's open ground is walkable at full speed" % wid)
	# Every kind of ground and every wall names a material that is on the sheet, and the
	# sheet holds as many pictures as there are names: one short and all after it shift.
	var board := load("res://scenes/combat/board_3d.gd")
	var props := load("res://scenes/combat/board_props.gd")
	var pictures: int = props.MATS.find("r_blocks")      # from here on the battle room's, on sheets of their own
	assert(board.GROUND_ART.get_layers() == pictures, "ground.webp holds %d pictures for %d names" % [board.GROUND_ART.get_layers(), pictures])
	var room_code := FileAccess.get_file_as_string("res://scenes/combat/room_solid.gdshader")
	for k in [["REAL", "r_blocks"], ["METAL", "r_metal"], ["STEEL", "steel"]]:
		assert(room_code.contains("const int %s = %d;" % [k[0], props.MATS.find(k[1])]), "room_solid.gdshader has the wrong number for %s" % k[1])
	for map in ["diff", "nor", "arm"]:
		assert(load("res://assets3d/room/mats_%s.webp" % map).get_layers() == props.MATS.size() - pictures - 1, "mats_%s.webp is a picture short" % map)
	for role in Combat.ROLES:
		assert(board.MADE_OF.has(role) and props.MATS.has(board.MADE_OF[role]) or board.OBJECTS.has(role), "nothing to draw %s with" % role)
	for who in board.LIKE:
		assert(ResourceLoader.exists(board.SCULPT % board.LIKE[who]), "%s borrows a figure nobody made" % who)
	for stuff in ["wood", "brick", "stone", "concrete", "steel"]:
		assert(props.MATS.has(props.STUFF_MAT[stuff]) and Combat.TOUGH.has(stuff), "a wall of %s looks like nothing" % stuff)
	var first_lay: Dictionary = Combat.data().get("cells", {}).duplicate()
	Combat.lay_battlefield("shore", "fimbulreach", 7)
	assert(Combat.data().get("cells", {}) == first_lay, "the same seed lays the same field")

	# Hand-place three roles and check the mechanics read them, not a colour.
	var tc := Combat.data()
	var tcells: Dictionary = tc["cells"]
	tcells["6,9"] = "snow"
	tcells["1,9"] = "shallows"     # difficult
	tcells["8,9"] = "thicket"      # impassable and sight-blocking
	tcells["14,9"] = "crates"      # cover
	tcells["6,5"] = "snow"         # plain open ground
	Combat.save(tc)
	assert(Combat._difficult([1, 9]), "shallows are difficult ground")
	assert(Combat._impassable([8, 9]), "a thicket is impassable")
	assert(not Combat._sees_through([8, 9]), "a thicket fills the sight line too")
	assert(not Combat._impassable([6, 5]) and not Combat._difficult([6, 5]), "snow is open ground")
	assert(not Combat.move_pc([8, 9]), "impassable squares refuse entry")

	# Everything below wants a known field, not a stencil: open ground to test
	# borders on, a wet strip in the south-west to wade into, and a stand of
	# undergrowth to hide in (passable, half cover — you cannot stand inside a
	# thicket, which is what the old "cover" terrain kind let you do).
	var flat := Combat.data()
	var fc := {}
	for x in Combat.MAP_COLS:
		for y in Combat.MAP_ROWS:
			fc["%d,%d" % [x, y]] = "snow"
	for x in 5:                      # cols 0-4, rows 8-9
		fc["%d,8" % x] = "shallows"
		fc["%d,9" % x] = "shallows"
	for x in [8, 9]:                 # cols 8-9, rows 8-9
		fc["%d,8" % x] = "undergrowth"
		fc["%d,9" % x] = "undergrowth"
	flat["cells"] = fc
	flat["size"] = [Combat.MAP_COLS, Combat.MAP_ROWS]
	Combat.save(flat)

	# ── R10: walls are borders, not squares ──────────────────────────────────
	# Park the hero in open ground and wall off his eastern neighbour.
	var epos := Combat.positions()
	epos["pc"] = [3, 3]
	Combat.save_positions(epos)
	assert(Combat.can_step([3, 3], [4, 3]), "open border is passable")
	assert(Combat.has_los([3, 3], [6, 3]), "open ground sees across")
	Combat.set_edge([3, 3], [4, 3], "wall")
	assert(not Combat.can_step([3, 3], [4, 3]), "a wall on the border stops the step")
	assert(not Combat.has_los([3, 3], [6, 3]), "a wall on the border stops the eye")
	assert(not Combat._impassable([4, 3]), "the square beyond a wall is still open ground")
	# Corner-cutting: one wall stops a diagonal step and a blow, but not the eye; two stop all.
	assert(not Combat.can_step([3, 3], [4, 2]) and not Combat.touches([[3, 3]], [[4, 2]], 1), "through the corner of a wall")
	assert(Combat.has_los([3, 3], [4, 2]), "you can look round the end of a wall")
	Combat.set_edge([3, 3], [3, 2], "wall")
	assert(not Combat.has_los([3, 3], [4, 2]), "two walls pinch the corner shut")
	# Rock, houses and pillars are walls too, though they fill a square.
	assert(Combat.can_step([12, 3], [13, 4]))
	var rocky := Combat.data()
	rocky["cells"]["13,3"] = "solid"
	Combat.save(rocky)
	assert(not Combat.can_step([12, 3], [13, 4]) and not Combat.touches([[12, 3]], [[13, 4]], 1) and Combat.has_los([12, 3], [13, 4]), "through the corner of a rock")
	rocky["cells"]["12,4"] = "building"
	Combat.save(rocky)
	assert(not Combat.has_los([12, 3], [13, 4]), "between two of them")
	assert(Combat.move_pc([3, 4]) and Combat.trails["pc"] == [[3, 3], [3, 4]], "the board is told the way")
	# A window stops the body but not the eye; a curtain does the reverse.
	Combat.set_edge([3, 3], [4, 3], "window")
	assert(not Combat.can_step([3, 3], [4, 3]), "you cannot walk through a window")
	assert(Combat.has_los([3, 3], [6, 3]), "you can see through a window")
	Combat.set_edge([3, 3], [4, 3], "curtain")
	assert(Combat.can_step([3, 3], [4, 3]), "you can push through a curtain")
	assert(not Combat.has_los([3, 3], [6, 3]), "you cannot see through a curtain")
	# A door is stateful.
	Combat.set_edge([3, 3], [4, 3], "door_shut")
	assert(Combat.step_cost([3, 3], [4, 3]) == Combat.step_cost([3, 3], [2, 3]) + Combat.OPENING, "a shut door takes some opening")
	assert(not Combat.has_los([3, 3], [6, 3]) and not Combat.touches([[3, 3]], [[4, 3]], 1), "nobody sees or strikes through one")
	Combat.set_edge([3, 3], [4, 3], "door_open")
	assert(Combat.step_cost([3, 3], [4, 3]) == Combat.step_cost([3, 3], [2, 3]) and Combat.touches([[3, 3]], [[4, 3]], 1), "an open door is a doorway")
	# Vaulting a rail costs extra; open ground does not.
	Combat.set_edge([3, 3], [4, 3], "railing")
	assert(Combat.step_cost([3, 3], [4, 3]) == Combat.step_cost([3, 3], [3, 4]) + 1, "vaulting costs")
	# Reachability is a PATH question — a walled cell is unreachable however near.
	Combat.set_edge([3, 3], [4, 3], "")
	Combat.set_edge([3, 3], [3, 2], "")
	for wy in Combat.MAP_ROWS:      # a full north-south wall down column 4/5
		Combat.set_edge([4, wy], [5, wy], "wall")
	var routes := Combat.reachable([3, 3], 6)
	assert(routes.has("4,3"), "near side of the wall is reachable")
	assert(not routes.has("5,3"), "far side of the wall is not, though it is 2 cells away")
	assert(Combat.distance([3, 3], [5, 3]) == 2, "...and Chebyshev distance still says 2, which is the bug")
	# Adjacency must mean REACHABLE: no stabbing through a wall.
	var apos := Combat.positions()
	apos["pc"] = [4, 3]
	apos[gob_id] = [5, 3]
	Combat.save_positions(apos)
	assert(Combat.distance([4, 3], [5, 3]) == 1, "the two stand a square apart")
	assert(not Combat.adjacent("pc", gob_id), "a wall between them is not adjacency")
	assert(Combat.cover_between([4, 3], [7, 3]) == "blocked", "a wall is total cover")
	# R9-02 — and the ATTACK must actually ask. cover_between was correct and
	# asserted here for a whole round while player_attack never called it, so an
	# arrow crossed a wall as happily as open air. Assert the caller, not just
	# the rule.
	# The goblin died in the fight above, and a dead target short-circuits
	# player_attack before any guard runs — so stand him up for the test, then
	# put him back exactly as he was.
	var wall_dat := Combat.data()
	var gob_hp := 0
	for x in wall_dat["combatants"]:
		if str(x.get("id", "")) == gob_id:
			gob_hp = int(x.get("hp", 0))
			x["hp"] = 7
	Combat.save(wall_dat)
	var blind := Combat.player_attack(gob_id)
	assert(not bool(blind["spent"]), "an attack through a wall costs no action")
	assert(str(blind["msg"]) != "", "...and says why rather than failing silently")
	var wall_back := Combat.data()
	for x in wall_back["combatants"]:
		if str(x.get("id", "")) == gob_id:
			x["hp"] = gob_hp
	Combat.save(wall_back)
	# With a melee weapon the REACH guard answers first, and its message is the
	# better one ("move in"). The sight gate is what catches the ranged case, so
	# prove that separately, straight against the rule the attack now consults.
	assert(Combat.cover_between(Combat.cell_of("pc"), Combat.cell_of(gob_id)) == "blocked",
		"the attack's own sight test sees the wall between them")
	for wy in Combat.MAP_ROWS:
		Combat.set_edge([4, wy], [5, wy], "")
	assert(Combat.adjacent("pc", gob_id), "with the wall gone they are adjacent again")
	# Water costs double: fresh round, teleport beside the shore, wade in
	_hero_turn(true)
	var pos_t := Combat.positions()
	pos_t["pc"] = [6, 9]
	Combat.save_positions(pos_t)
	var left0 := int(Combat.move_budget(Combat.data()).get("left", 0))
	assert(Combat.move_pc([4, 9]), "wading is legal")
	# R10 — cost is now per STEP, not per destination. [6,9]→[5,9] is dry ground
	# (1) and [5,9]→[4,9] enters the shallows (2), so wading two squares to the
	# water's edge costs 3, not 4. The old model doubled the WHOLE distance
	# whenever the destination happened to be wet, which charged you double for
	# crossing dry land. (The previous code said as much: "destination-based
	# difficult terrain; per-step path costs later".)
	assert(int(Combat.move_budget(Combat.data()).get("left", 0)) == left0 - 3, "only the wet steps cost double")
	assert(Combat.cover_between([12, 5], [6, 5]) == "none", "open ground hides nobody")
	assert(Combat.cover_between([12, 8], [8, 8]) == "half", "standing in the undergrowth grants cover")
	_battle_rules()
	_sculpts()
	_mana()
	_stamina()
	_brought_low()
	_class_features()
	_running_away()
	_check_music()
	_high_ground()
	_dying_and_back()
	_aid_and_control()
	_monk()
	_waking_features()
	_lasting_spells()
	_control_spells()
	_foes_cast()
	_area_spells()
	_board_objects()

	# Combat casting: engine-resolved, slot-enforced, one action a round
	GameState.state["sheet"]["cls"] = "Wizard"
	GameState.state["sheet"]["abilities"]["INT"] = 16
	GameState.state["sheet"]["spells"] = [{"name": "Fire Bolt", "level": 0}, {"name": "Magic Missile", "level": 1}]
	GameState.state["sheet"]["mana"] = 5
	Combat.add_foe("Bandit")
	var bid := ""
	for m2 in Combat.data()["combatants"]:
		if str(m2.get("name", "")) == "Bandit":
			bid = str(m2["id"])
			m2["hp"] = 99      # the missiles must not kill him before the second spell
	assert(bid != "")
	Combat.set_the_field("a clearing")
	_hero_turn(true)  # fresh round, fresh action
	var sp := Combat.player_spell(bid, "Magic Missile")
	assert(bool(sp["spent"]) and str(sp["msg"]).contains("damage"), "missiles land")
	assert(int(GameState.sheet()["mana"]) == 3, "the mana burned")
	var sp2 := Combat.player_spell(bid, "Fire Bolt")
	assert(not bool(sp2["spent"]), "casting spends the whole action")

	# R8-28 — no XP was ever awarded in play. Never a bug in award_xp: `finish()`
	# pays for the slain and always has, but it only runs when a fight ENDS. Until
	# R8-07 the player could not start one; then until R11-01 the GM's dice path
	# resolved attacks without ever applying damage, so nothing died and there was
	# nothing to pay for. Both fixed — so assert the whole chain reaches the sheet,
	# because "it should work now" is not evidence.
	Combat.combatant(gob_id)["hp"] = 0
	var xp_before := int(GameState.sheet().get("xp", 0))
	var fin := Combat.finish()
	assert(int(fin["xp"]) >= 25)
	assert(not Combat.active())
	assert(Combat.positions().is_empty(), "the board clears with the field")
	assert(int(GameState.sheet()["xp"]) == xp_before + int(fin["xp"]),
		"the XP a won fight pays actually lands on the sheet")
	assert(int(GameState.sheet()["xp"]) > 300)  # victory XP landed

	# Table rules (Campaign Forge C2): engine levers read from world.rules
	assert(GameState.rule("difficulty", 1.0) == 1.0, "rule default")
	assert(Combat.difficulty() == 1.0)
	GameState.state["world"] = {"rules": {"difficulty": 1.5, "fog": false, "companions": false, "permadeath": true, "house": "no resurrection"}}
	assert(float(GameState.rule("difficulty", 1.0)) == 1.5)
	assert(Combat.difficulty() == 1.5)
	assert(GameState.rule("fog", true) == false)
	assert(GameState.rule("companions", true) == false)
	assert(GameState.rule("permadeath", false) == true)
	assert(Composer.house_rules_text().contains("no resurrection"))
	GameState.state["world"] = {"rules": {"difficulty": 9.0}}
	assert(Combat.difficulty() == 2.0, "difficulty clamps sane")
	GameState.state.erase("world")
	assert(Combat.difficulty() == 1.0, "no rules block = the intended fight")

	# FSM: transitions, action gating, busy blocking
	assert(Mode.state == "Boot")
	Mode.enter("MainMenu")
	assert(Mode.can("start_adventure") and not Mode.can("send_message"))
	assert(Mode.can_enter("Settings") and not Mode.can_enter("Combat"))
	Mode.enter("Loading")
	Mode.enter("Exploration")
	assert(Mode.can("send_message") and Mode.can("rest") and not Mode.can("combat_action"))
	Mode.busy = true
	assert(not Mode.can("send_message"), "busy blocks every action")
	Mode.busy = false
	Mode.enter("Combat")
	assert(Mode.can("combat_action") and not Mode.can("rest"))
	Mode.enter("Death")
	assert(Mode.can("death_save") and not Mode.can("combat_action"))
	assert(Mode.can_enter("GameOver") and Mode.can_enter("Combat"))
	Mode.enter("GameOver")
	assert(not Mode.can("roll") and not Mode.can("rest"), "a night's sleep undoes a final death")
	for st in Mode.STATES:  # every declared exit leads to a declared state
		for nxt in Mode.STATES[st]["to"]:
			assert(Mode.STATES.has(nxt), "undeclared target %s from %s" % [nxt, st])

	# ── IF YOU CAN STILL TALK, A FIGHT CAN STILL START ───────────────────────
	# The GM answers any message, and one of the answers is an ambush. So every
	# state that allows send_message has to declare Combat as a legal exit, or
	# the fight that follows is an undeclared transition the renderer forces
	# while Mode.enter logs a warning — which is exactly how Dialogue, Merchant,
	# Victory and Camp sat broken.
	#
	# DERIVED, NOT LISTED. A hardcoded list of four states would pass forever
	# while a fifth state added next year quietly repeats the bug. This reads the
	# machine and re-derives the rule, so the new state fails the day it lands.
	for st in Mode.STATES:
		var acts: Array = Mode.STATES[st]["allowed"]
		if not acts.has("send_message") or st == "GameOver":
			continue   # the run is over — see state_manager
		if st != "Combat":
			assert(Mode.STATES[st]["to"].has("Combat"),
				"%s lets the player speak but cannot enter Combat — a fight declared there is an undeclared transition" % st)
		# ...and the same reply can award XP. Combat → LevelUp is the one that
		# fired in practice: killing the last enemy levels you mid-fight, and the
		# ceremony forced an undeclared transition every time.
		if st != "LevelUp":
			assert(Mode.STATES[st]["to"].has("LevelUp"),
				"%s lets the player speak but cannot enter LevelUp — XP awarded there is an undeclared transition" % st)
	# And the converse, so "just add Combat everywhere" is not the fix: a state
	# where nothing can be said must not reach Combat either.
	assert(not Mode.STATES["MainMenu"]["to"].has("Combat"), "the menu is not a place a fight can start")
	assert(not Mode.STATES["GameOver"]["to"].has("Combat"), "the dead do not get ambushed")
	assert(not Mode.STATES["GameOver"]["to"].has("LevelUp"), "no level-up ceremony over an epitaph")
	# ...and the screen must agree with the map, or the transition is merely
	# forced with a warning instead of declared — which is how it was.
	var gsrc_lvl := FileAccess.get_file_as_string("res://scripts/game.gd")
	var cer := str(gsrc_lvl.split("func _level_up_ceremony")[1]).substr(0, 500)
	assert(cer.find("GameOver") >= 0 and cer.find("GameOver") < cer.find('Mode.enter("LevelUp")'),
		"the level-up ceremony opens over a finished run — it must refuse before changing mode")

	# ── ONE FLAG FOR "A REPLY IS IN FLIGHT" ──────────────────────────────────
	# `Mode.busy` is an autoload and survives a scene change, so a path that
	# stops a stream without clearing it strands the game: `Mode.can()`
	# short-circuits on busy, so the NEXT adventure refuses every message the
	# player types until the app restarts. That is exactly what happened while a
	# private `_streaming` mirrored it — `_leave_to_hall` cleared the copy and
	# forgot the original.
	#
	# A SOURCE CHECK, deliberately, and the repo distrusts those for good reason.
	# It is right here only because the defect IS a fact about the source: the
	# existence of a second flag. Nothing about behaviour is being inferred from
	# a string — the behaviour is asserted above, at "busy blocks every action".
	var gsrc_busy := FileAccess.get_file_as_string("res://scripts/game.gd")
	assert(not gsrc_busy.contains("var _streaming"),
		"a second streaming flag is back; Mode.busy is the one source and a copy will drift from it")
	# Whatever cancels a stream must say the game is no longer waiting on one.
	var parts := gsrc_busy.split("Api.cancel_stream()")
	for i in range(1, parts.size()):
		assert(str(parts[i]).substr(0, 220).contains("Mode.busy = false"),
			"a stream is cancelled without clearing Mode.busy — the next adventure will refuse every message")

	# ── RESUMING A SAVED FIGHT MUST NOT LAND IN EXPLORATION ──────────────────
	# `_boot` renders a persisted fight — which enters Combat — and then used to
	# call `Mode.enter("Exploration")` unconditionally ten lines later, throwing
	# that away. The player resumed a saved battle into a mode where
	# `can("combat_action")` is false and every attack refused until a click
	# healed it. Nothing warned, because Combat → Exploration is legal.
	for st in Mode.FIGHT_OWNED:
		Mode.state = st
		assert(Mode.fight_owned(), "%s owns the fight and must not be overridden" % st)
	for st in ["Exploration", "Dialogue", "Merchant", "Camp", "Victory"]:
		Mode.state = st
		assert(not Mode.fight_owned(), "%s does not own a fight and may be entered normally" % st)
	# ── THE DICE MENU'S ID BLOCKS MUST NOT COLLIDE ───────────────────────────
	# A renumbering here does not crash: a colliding item falls through to the
	# ability-check path and rolls a d20 at the player instead of doing what the
	# menu said. Silent wrong behaviour, which is the kind this repo asserts.
	var Play := preload("res://scripts/game.gd")
	# The expression item sits one below the tray, and the tray is tested FIRST
	# with `>=`. Move it above and "Roll an expression…" silently becomes a die.
	assert(Play.DICE_EXPRESSION < Play.DICE_TRAY_BASE,
		"the raw-dice tray starts at or below the expression item and would swallow it")
	# Recipes carry an index, so the block has to end before the ask-the-GM ids.
	assert(Play.DICE_RECIPE_END <= Play.DICE_LEARN_SPELL,
		"the recipe block runs into the ask-the-GM ids")
	for a in [Play.DICE_LEARN_SPELL, Play.DICE_RECRUIT, Play.DICE_CRAFT, Play.DICE_INSPIRATION]:
		assert(a < Play.DICE_EXPRESSION, "an ask-the-GM id collides with the dice items")
		assert(a >= Play.DICE_RECIPE_END, "an ask-the-GM id falls inside the recipe block")
	# Skills and raw abilities take small sequential ids; the gap to the special
	# blocks is what keeps a long skill list from reaching them.
	assert(Play.DICE_RECIPE_BASE > 200,
		"the special id blocks are too close to the sequential skill/ability ids")

	# ── THE BOOT STAYS A LIST OF PHASES ──────────────────────────────────────
	# `_ready` was 215 lines, and that is not a style complaint: PL-4 lived in it.
	# `_render_combat()` entered Combat and a `Mode.enter("Exploration")` ten
	# lines later threw it away — invisible in a wall of code, obvious in a list
	# of five named calls. The ceiling is what protects that, so it is asserted:
	# the day someone inlines a sixth thing back into the boot, this fails.
	var gsrc_ready := FileAccess.get_file_as_string("res://scripts/game.gd")
	var ready_body := str(gsrc_ready.split("func _ready() -> void:")[1]).split("\nfunc ")[0]
	assert(ready_body.split("\n").size() < 30,
		"_ready is growing back into a wall (%d lines) — the boot is a list of phases, put the work in one" % ready_body.split("\n").size())
	var phase_order := ["_wire_signals()", "_build_chrome()", "_open_the_room()", "_open_the_adventure()"]
	var at := -1
	for ph in phase_order:
		var here := ready_body.find(ph)
		assert(here > at, "the boot phases are out of order at %s — chrome builds what the room paints into" % ph)
		at = here

	# The boot path itself: the resume must ASK before forcing Exploration. This
	# is structural — the bug was a correct decision overwritten a few lines
	# later, which no value check can see, only the order of the two statements.
	var gsrc_boot := FileAccess.get_file_as_string("res://scripts/game.gd")
	var after_forge := str(gsrc_boot.split("_open_character_forge()")[1]).substr(0, 900)
	var guard_at := after_forge.find("Mode.fight_owned()")
	var force_at := after_forge.find('Mode.enter("Exploration")')
	assert(guard_at >= 0 and force_at >= 0 and guard_at < force_at,
		"the resume forces Exploration without asking whether a saved fight is still on")
	# PY-22 — EVERY SHIPPED WORLD'S KIT MUST RESOLVE. A kit id that misses is not
	# a cosmetic miss: `kit_for` returns an empty array, `character_forge` falls
	# back to its hardcoded FANTASY kit, and a Warlock in a neon city is handed a
	# Quarterstaff, Traveler's Leathers and a Healing Potion. Found by playing the
	# game, not by any harness. Measured at the time: 66 ids across five worlds did
	# not resolve — neonspire, everyday and fimbulreach 16 of 20 each — and the
	# fallback was SILENT, which is why it survived to a played session.
	#
	# A world shipping no kits.json is skipped; a world that has one must resolve
	# every id in it.
	for wid in ["embervale", "neonspire", "brasshaven", "everyday", "fimbulreach"]:
		var kp := "%s/data/kits.json" % Compiler.world_dir(wid)
		if not FileAccess.file_exists(kp):
			continue
		var kdata = JSON.parse_string(FileAccess.get_file_as_string(kp))
		if not (kdata is Dictionary):
			continue
		for arch in kdata:
			var want_n := int((kdata[arch].get("items", []) as Array).size())
			var got_n := int(Compiler.kit_for(wid, str(arch)).size())
			assert(got_n == want_n,
				"world kit: %s/%s resolved %d of %d items — the forge falls back to the generic FANTASY kit" % [wid, arch, got_n, want_n])
	print("  world kits: every archetype in every shipped world resolves to real catalogue items")

	# PL-9, and structural for the same reason: the narrator must be woken BEHIND
	# the curtain. Its nodes are built lazily by the first `stream()`, so the
	# ~4.6 GB load used to land on the player's first sentence — `bench_gm`
	# measured turn 1 at 9.0 s against 2-4 s after. Warming under `MythLoading`
	# put 4.5 s of labelled progress on the loading screen and brought turn 1 to
	# 3.6 s. The seconds did not vanish; they became visible. Nothing offline can
	# measure that (no model under `Api.test_mode`), but the wiring is exactly
	# what would rot: reorder these two and the load walks back into turn 1 with
	# every harness still green.
	var warm_at := gsrc_boot.find("await LocalGM.warm()")
	var lift_at := gsrc_boot.find("MythLoading.lift()")
	assert(warm_at >= 0, "boot: the narrator is never warmed — turn 1 pays the model load again (PL-9)")
	assert(lift_at >= 0, "boot: the loading curtain is never lifted")
	assert(warm_at < lift_at,
		"boot: the curtain lifts BEFORE the narrator is warm — the load moves back into the player's first sentence")
	# THE IMAGE ENGINE MUST NOT TAKE THE CARD FIRST. sd-server loads its whole
	# checkpoint into VRAM at startup, before it listens - its own log says
	# "total params memory size = 6624.11MB (VRAM 6624.11MB, RAM 0.00MB)" - and its
	# small working set is system RAM, which is what made "it loads per request"
	# look true for so long. llama.cpp fixes its GPU/CPU split once, at load, and
	# the engine's first image takes 6.6 GB it never gives back - 19.3 s per turn
	# against 3.7 s for the whole session. Warming first is what keeps the engine
	# from ever generating before the narrator has its split. Structural, like the
	# curtain above: the order is the fix, and the order is what rots.
	var eng_at := gsrc_boot.find("Services.ensure_engine()")
	assert(eng_at >= 0, "boot: nothing starts the image engine — art will never appear")
	assert(warm_at < eng_at,
		"boot: the image engine is started BEFORE the narrator warms — its first image takes 6.6 GB it never returns, and the narrator would keep the worse split all session")
	var svc_src := FileAccess.get_file_as_string("res://autoload/services.gd")
	assert(not svc_src.contains("call_deferred(\"ensure_engine\")"),
		"boot: Services starts the engine at boot again — that is before the narrator loads")

	# PY-15. EVERY shipped world must be able to produce an establishing prompt,
	# and it must fit inside SDXL's first 77-token chunk — past that, text still
	# reaches cross-attention but never touches the POOLED embedding that carries
	# global style, so a long prompt gives each world a different amount of
	# style-bearing text. Three of six worlds had no prompt at all and `request()`
	# returned silently for them. ~1.3 CLIP tokens per English word.
	for w in Rules.builtin_worlds():
		var pw := Art.world_prompt(str(w.get("id", "")))
		assert(pw != "",
			"world '%s' can produce no establishing prompt — its card will be a bare glyph for ever" % str(w.get("id", "")))
		var approx := int(float(pw.split(" ").size()) * 1.3) + pw.count(",")
		assert(approx <= 75,
			"world '%s' prompt is ~%d tokens — past chunk 0, where SDXL's style vector stops looking" % [str(w.get("id", "")), approx])

	# INVARIANTS.MD IS CHECKED AGAINST REALITY. Three of its rows went stale within
	# an hour of it being written - listed as gaps while their checks were being
	# committed in the same session. A tracker that drifts is worse than none,
	# because it reads as information; that is why this repo deleted a 107-row
	# feature matrix. So every check NAME quoted in the Enforced table must exist
	# in this file or in verify.ps1. Claiming a check you did not write is red.
	#
	# The separators are BUILT from char(), not escaped. Writing them as escapes
	# is how the first version of this block shipped a string literal containing a
	# real newline and parsed zero rows while reporting success.
	var NEWLINE := char(10)
	var OPENQ := "*" + char(34)
	var CLOSEQ := char(34) + "*"
	var inv := FileAccess.get_file_as_string("res://docs/Invariants.md")
	assert(inv != "", "Invariants.md is missing - CLAUDE.md points every change at it")
	var vps := FileAccess.get_file_as_string("res://../scripts/verify.ps1")
	# EVERY HARNESS, not just this one. The parser read self_check.gd and the gate
	# script alone, so an invariant enforced anywhere else could not be declared —
	# which quietly pushed new checks INTO this file to satisfy the parser rather
	# than into the harness they belong to. `town_probe` was the first row that hit
	# it, and the row is not wrong; the reader was too narrow.
	var me := ""
	for f in DirAccess.get_files_at("res://tests"):
		if str(f).ends_with(".gd"):
			me += FileAccess.get_file_as_string("res://tests/" + str(f))
	var in_enforced := false
	var claims := 0
	for line in inv.split(NEWLINE):
		if line.begins_with("## "):
			in_enforced = line.begins_with("## Enforced")
			continue
		if not in_enforced or not line.begins_with("| "):
			continue
		var q := line.split(OPENQ)
		if q.size() < 2:
			continue
		var needle := str(q[1]).split(CLOSEQ)[0]
		if needle.strip_edges() == "":
			continue
		claims += 1
		assert(me.contains(needle) or vps.contains(needle),
			"Invariants.md claims a check that does not exist: '%s' - write the check, or move the row to Not yet enforced" % needle)
	assert(claims >= 8, "Invariants.md: only %d enforced rows parsed - the table shape changed and this check went blind" % claims)
	print("  invariants: %d enforced rows, every claimed check found" % claims)

	# A SHIPPED WORLD KEEPS ITS AUTHORED ACCENT. Every builtin is compiled, and
	# the pack accent was replacing all four hand-tuned palettes. Two came out
	# visibly wrong: brasshaven — "brass, soot and secrets" — rendered PALE BLUE
	# (#c9d3f5 over an authored #d69a52), and Neon Spire rendered ORANGE (#ff8400
	# over an authored #2de2e6 cyan). A forged world has no authored palette and
	# still needs its pack's accent, so the split is exactly BUILTIN.
	var pal_keep2 := Ui.pal.duplicate(true)
	var wid_keep2 := Ui.world_id
	for probe2 in ["neonspire", "brasshaven", "embervale"]:
		Ui.apply(probe2)
		var authored: Dictionary = Ui.PALETTES.get(str(WorldSkin.skin_for_id(probe2).get("palette", "arcane")), {})
		if authored.has("gold"):
			assert(Ui.c("gold").is_equal_approx(authored["gold"]),
				"a shipped world's authored accent was overruled by its generated pack — %s wanted %s, got %s (Invariants.md)" % [
					probe2, Color(authored["gold"]).to_html(false), Ui.c("gold").to_html(false)])
	Ui.apply(str(wid_keep2))
	Ui.pal = pal_keep2

	# PY-14, THE REAL ONE. Measured from a windowed screenshot, not from source:
	# `Ui.c("gold")` came back #ff8706 on Neon Spire while its palette says
	# #2de2e6. The world is COMPILED, so `_overlay_world_palette` replaces the
	# primary accent with the pack's (#ff8400) — and left the SECONDARY at the
	# palette's magenta. Orange beside magenta, neither of them the authored cyan:
	# "two accents on one screen". The earlier repaint_on_skin fix was for a real
	# but different bug and never touched this.
	var pal_keep := Ui.pal.duplicate(true)
	var wid_keep := Ui.world_id
	if Compiler.is_compiled("neonspire"):
		Ui.apply("neonspire")
		# TEST THE DERIVATION, not a distance. The first version of this asserted
		# the two hues sat 0.18-0.5 apart on the wheel — and orange-to-magenta,
		# which IS the bug, measures 0.196. It passed the mutation. A band that
		# admits the failure it was written for is not a check.
		var acc_h := Ui.c("gold").h
		var want_h := fposmod(acc_h + 0.38, 1.0)
		var got_h := Ui.c("amethyst").h
		var off := absf(want_h - got_h)
		off = minf(off, 1.0 - off)   # around the wheel, not across it
		assert(off < 0.04,
			"PY-14: the secondary accent is not derived from the world's own — expected hue %.3f, got %.3f. A compiled world that overlays only its primary leaves two unrelated accents on one screen (Invariants.md)" % [want_h, got_h])
	Ui.apply(str(wid_keep))
	Ui.pal = pal_keep

	# PY-26. A CITY IS NOT A RIVER VALLEY. The chart asked every world for "open
	# country — terrain, water, forest, hills and coast", so Neon Spire's minimap
	# during a scene in The Undercity was a neon-tinted wilderness. The Atlas rule
	# it cites ("nothing that claims a position") is about POSITION, not biome.
	var keep26 := GameState.character
	GameState.character = {"id": "dm-chart-probe", "world_id": "neonspire"}
	var cyber_ground := Art.chart_ground("neonspire")
	GameState.character = {"id": "dm-chart-probe", "world_id": "embervale"}
	var fant_ground := Art.chart_ground("embervale")
	GameState.character = keep26
	assert(cyber_ground != fant_ground, "PY-26: a megacity and a green valley get the same chart ground")
	assert(cyber_ground.contains("blocks") or cyber_ground.contains("districts"),
		"PY-26: the cyber chart does not describe a city")
	assert(fant_ground.contains("forest") or fant_ground.contains("hills"),
		"PY-26: the fantasy chart lost its open country")
	assert(Art.chart_ground("no-such-world") == fant_ground,
		"PY-26: an unknown world must fall back to open country, not to nothing")
	# …and the prompt must DESCRIBE, not forbid. This exact prompt is the one
	# `ensure_item_icon`'s RCA is about: it forbade buildings and text and the
	# bake produced "a painted city and two misspelled cartouches".
	var chart_src := FileAccess.get_file_as_string("res://autoload/art_cache.gd")
	var chart_at := chart_src.find("painted in %s style, seen straight down")
	assert(chart_at >= 0, "PY-26: the chart prompt is gone — this check has gone blind")
	var chart_txt := chart_src.substr(chart_at, 320)
	# AND THE BAKE MUST NOT KEEP ITS OWN COPY. world_compiler carried a hand-copy
	# labelled "the runtime twin of this prompt", so PY-26 fixed the twin and the
	# bake — which is what a COMPILED world actually draws — kept painting
	# wilderness. Re-baking would have reproduced the bug faithfully.
	var wc_src := FileAccess.get_file_as_string("res://autoload/world_compiler.gd")
	assert(wc_src.contains("Art.chart_prompt("),
		"PY-26: the bake does not use Art.chart_prompt — a second copy of that prompt is how the runtime fix missed every compiled world (Invariants.md)")
	assert(not wc_src.contains("overhead view of open country"),
		"PY-26: world_compiler still spells the chart prompt by hand")
	for forbid in ["no buildings", "no settlements", "no text labels", "no border"]:
		assert(not chart_txt.contains(forbid),
			"PY-26: the chart prompt still says \"%s\" — a negative inside a positive prompt does not work, and this prompt is the RCA (Invariants.md)" % forbid)

	# PY-23. A world may be plain; it may not be MEDIEVAL by accident. Forms carry
	# "a shape prompt only" on the theory that the world's anchor makes them
	# world-true — which holds for a circlet and fails for a halberd. Neon Spire
	# shipped halberds, mail coifs and kite shields and offered no pistol at all.
	var fantasy_forms: Array = Compiler._forms({})
	var cyber_forms: Array = Compiler._forms({"family": "cyber"})
	assert(fantasy_forms.size() > 40, "PY-23: the base form spine collapsed")
	var fids := {}
	for f in fantasy_forms:
		fids[str(f.get("id", ""))] = true
	var cids := {}
	for f in cyber_forms:
		cids[str(f.get("id", ""))] = true
	# The era-locked shapes must be GONE from a cyber world…
	for banned in ["halberd", "glaive", "pike", "coif", "mail_chausses", "greaves",
			"kite_shield", "targe", "mail_gloves", "gauntlets", "sandals", "parry_dagger"]:
		if fids.has(banned):
			assert(not cids.has(banned),
				"PY-23: a cyber world is still offered '%s' — no prompt anchor makes that cyberpunk (Invariants.md)" % banned)
	# …and it must actually have something of its own to swing and shoot.
	for want in ["monoblade", "service_pistol", "deck"]:
		assert(cids.has(want), "PY-23: a cyber world has no '%s' — the override table is not reaching _forms()" % want)
	# A family with no overrides keeps the universal spine, unchanged.
	var norse_forms: Array = Compiler._forms({"family": "norse"})
	assert(norse_forms.size() == fantasy_forms.size(),
		"PY-23: a family with no overrides must keep the universal shapes, not lose them")

	# PY-7. AN INSTRUCTION THAT DOES NOT MOVE THE PLAYER MUST SAY SO. The location
	# is already in the envelope, near the top — and a trailing "briefly color the
	# exchange" or "narrate the outcome" is an open invitation to invent a scene.
	# Recency wins in a long context. `GameState.here_pin()` was written for CN-1
	# (camped at a barrow-mound, woke in a mead-hall) and applied ONLY to the rest
	# paths, so the merchant counter and the roll result — PY-7's two symptoms —
	# never carried it. Travel and resume must NOT be pinned: they move on purpose.
	var g7 := FileAccess.get_file_as_string("res://scripts/game.gd")
	# WINDOWED, not line-by-line. The counter-left statement wraps, so `here_pin()`
	# sits on the continuation line — the first version of this check demanded it
	# on the SAME line and failed against correct code.
	var stay := ["Briefly color the exchange", "Narrate the outcome — set a DC",
		"Narrate the making briefly", "Narrate the aftermath of the battle"]
	var moves := ["I travel to %s — but something finds me", "We resume from this saved chapter"]
	for s in stay:
		var pin_at := g7.find(s)
		assert(pin_at >= 0, "PY-7: the stay-put instruction \"%s\" is gone — this check has gone blind" % s)
		assert(g7.substr(pin_at, 340).contains("here_pin()"),
			"PY-7: \"%s\" is a stay-put instruction with no location pin — the GM will invent a place (Invariants.md)" % s)
	for m in moves:
		var move_at := g7.find(m)
		if move_at < 0:
			continue
		assert(not g7.substr(move_at, 340).contains("here_pin()"),
			"PY-7: a TRAVEL instruction must not be pinned in place — the player is moving on purpose")
	# …and the pin has to actually name somewhere.
	var keep7 := GameState.state
	GameState.state = {"world": {"here": "Mercer's clinic"}}
	assert(GameState.here_pin().contains("Mercer's clinic"), "PY-7: the pin does not name where the player is")
	assert(GameState.here_pin().contains("not travelled"), "PY-7: the pin does not forbid moving them")
	GameState.state = {}
	assert(GameState.here_pin().contains("do not relocate"), "PY-7: with no location the pin must still forbid a move")
	GameState.state = keep7

	# PY-14. A CONTROL THAT PAINTS ITSELF MUST ASK TO BE REPAINTED. Godot re-runs
	# `_draw()` only on `queue_redraw()`, so a widget reading `Ui.c()` inside
	# `_draw()` keeps whatever palette was live when it last painted. 13 of 14
	# self-drawn controls never asked: the title, input border and buttons are
	# THEMED and went magenta in Neon Spire while the toolbar, the Session Zero
	# sliders and the HP bar are SELF-DRAWN and stayed gold. Two accents, one
	# screen. `backdrop.gd` is the one that always did it right.
	var NL14 := char(10)
	for df in ["res://scenes/combat/battle_grid.gd", "res://scenes/ui/mini_map.gd",
			"res://scenes/ui/skill_tree.gd", "res://scenes/ui/world_map.gd",
			"res://scenes/ui/cinematic.gd", "res://ui/myth_environment.gd",
			"res://ui/myth_gauge.gd", "res://ui/myth_icon.gd",
			"res://ui/myth_portrait.gd", "res://ui/myth_stage_rail.gd",
			"res://ui/forge_flow.gd"]:
		var dsrc2 := FileAccess.get_file_as_string(df)
		assert(dsrc2 != "", "self_check: %s could not be read" % df)
		var self_drawn := false
		for dl in dsrc2.split(NL14):
			if dl.begins_with("func _draw("):
				self_drawn = true
				break
		if not self_drawn:
			continue
		assert(dsrc2.contains("Ui.repaint_on_skin(self)") or dsrc2.contains("Ui.changed.connect"),
			"%s paints itself but never repaints on a skin change — it will hold the old world's accent (Invariants.md)" % df)

	# PY-12. EVERY dialog is dressed, and a dressed dialog carries the THEME. In
	# Godot 4 a Window starts a new theme context, so a PanelContainer inside an
	# undressed dialog renders in the engine default — hard-edged, borderless,
	# unrounded, "a grey debug-looking box over a fully skinned neon screen".
	# Three of five dialogs never called dress_dialog at all, and dress_dialog
	# itself never set `theme`, which is why even the dressed ones had unstyled
	# innards.
	var skn := FileAccess.get_file_as_string("res://autoload/skin.gd")
	assert(skn.contains("dlg.theme = theme"),
		"PY-12: dress_dialog does not give the dialog the theme — every panel inside it falls back to engine grey (Invariants.md)")
	for dlgf in ["res://scenes/ui/gm_tuner.gd", "res://scenes/ui/levelup_window.gd",
			"res://scenes/ui/reaction_prompt.gd", "res://scenes/ui/character_screen.gd",
			"res://scenes/ui/merchant_window.gd"]:
		var dsrc := FileAccess.get_file_as_string(dlgf)
		assert(dsrc != "", "self_check: %s could not be read" % dlgf)
		assert(dsrc.contains("Ui.dress_dialog("),
			"%s is a dialog that never gets dressed — it renders in the engine default theme (Invariants.md)" % dlgf)

	# PY-11. Card prose was cut with `.left(N)`, which severs mid-word and gives no
	# sign it happened: "quiet adventu", "stolen blueprt", "answer them i", on four
	# separate screens. Ui.trim cuts at a word and says so.
	assert(Ui.trim("a short one", 60) == "a short one", "trim: text that fits is untouched")
	var t11 := Ui.trim("A snug realm of hearth-fires, hedge-magic, and quiet adventure.", 60)
	assert(t11.ends_with("…"), "PY-11: a trimmed line must SAY it was trimmed")
	assert(not t11.contains("adventu…"), "PY-11: trimmed mid-word — the whole point is to cut at a space")
	assert(t11.length() <= 61, "PY-11: trim overshot its budget")
	# One very long word still has to be cut, or the line collapses to nothing.
	assert(Ui.trim("Supercalifragilisticexpialidocious", 10).ends_with("…"))
	assert(Ui.trim("Supercalifragilisticexpialidocious", 10).length() > 3, "PY-11: an early space must not eat the line")
	# …and no card payload may go back to raw truncation. LINE-AWARE: `.left(1)`
	# for a name's initial is fine and common, so the file-wide test this started
	# as fired on innocent code. Only a line that builds a card FIELD counts.
	var NEWLINE2 := char(10)
	for cf in ["res://scenes/forge/adventure_forge.gd", "res://scenes/forge/character_forge.gd"]:
		var csrc := FileAccess.get_file_as_string(cf)
		assert(csrc != "", "self_check: %s could not be read" % cf)
		for cline in csrc.split(NEWLINE2):
			var is_payload := cline.contains("\"body\":") or cline.contains("\"title\":") or cline.contains("\"foot\":")
			assert(not (is_payload and cline.contains(".left(")),
				"%s truncates card prose with .left() — use Ui.trim(), which cuts at a word (Invariants.md)" % cf)

	# PY-27. THE WORLD IS CHOSEN BEFORE THE HERO. Everything the character forge
	# commits — kit, body, portrait, heritage art — is world-flavored, so a hero
	# forged before the world is known is dressed for the wrong one. That is the
	# upstream half of PY-21, PY-22 and PY-23. The menu already announced
	# "world > campaign > hero"; only this rail disagreed.
	var afsrc := FileAccess.get_file_as_string("res://scenes/forge/adventure_forge.gd")
	assert(afsrc != "", "self_check: adventure_forge.gd could not be read")
	var af_stages := afsrc.split("const STAGES := [")
	assert(af_stages.size() > 1, "PY-27: adventure_forge has no STAGES to check")
	var af_first := str(af_stages[1]).split("]")[0]
	assert(af_first.find("The Campaign") < af_first.find("The Hero"),
		"PY-27: the Adventure Forge asks for the hero before the world — the kit is then committed for a world nobody has chosen (Invariants.md)")
	# …and the child forge must be TOLD which world, not left to read a stale one.
	assert(afsrc.contains("GameState.character = {\"id\": \"forge-draft\", \"world_id\""),
		"PY-27: the hero forge is spawned without publishing the chosen world, so world_flavor() reads whatever was last played")

	# PY-28, structural. The npc-/foe- prefixes were spelled by hand at FOURTEEN
	# sites, which is how they stayed unscoped while race-/item-/beast-/map- were
	# fixed. A cast portrait's prompt is world-flavored (lore_book appends
	# world_flavor(); a foe's carries subject_style("char")), so the first world
	# to paint a name owned that face everywhere. Art.npc_key/foe_key are the
	# only spellings now — a prefix TEST (begins_with) is still fine.
	for kf in ["res://scripts/game.gd", "res://scenes/ui/lore_book.gd",
			"res://scenes/forge/campaign_forge.gd", "res://scenes/forge/persona_forge.gd"]:
		var ksrc := FileAccess.get_file_as_string(kf)
		assert(ksrc != "", "self_check: %s could not be read" % kf)
		for pre in ["\"npc-\" +", "\"foe-\" +"]:
			assert(not ksrc.contains(pre),
				"%s builds a cast art key by hand — use Art.npc_key()/foe_key(), which carry the world (Invariants.md)" % kf)

	# PY-15, structural. A world's key art lives in TWO places — the compiled
	# package (`art/key.png`) and the art cache — and the fallback between them
	# was spelled out by hand at five call sites in three different spellings.
	# Two were wrong, in opposite directions: world_forge asked the cache only
	# (so a compiled world's baked art never showed) and adventure_forge asked
	# the package only (so an uncompiled world's painted art never showed). That
	# is the fifth appearance of the RCA art_cache.gd already carries for
	# `roster_art`. `Art.world_tex` is the one spelling now.
	for f in ["res://scripts/main_menu.gd", "res://scripts/game.gd",
			"res://scenes/forge/world_forge.gd", "res://scenes/forge/adventure_forge.gd"]:
		var wsrc := FileAccess.get_file_as_string(f)
		assert(wsrc != "", "self_check: %s could not be read" % f)
		assert(not wsrc.contains("Compiler.key_art("),
			"%s spells the key-art fallback by hand — use Art.world_tex(), which asks the package before the cache" % f)

	Mode.state = "Boot"  # leave the machine as the game boots it

	# Language guard (Issue 4): English passes, wholesale drift is caught,
	# a stray accent or a short fragment never false-positives.
	assert(not Composer.looks_like_drift("You slip into the moonlit chapel, blade drawn.", "English"))
	assert(not Composer.looks_like_drift("The café owner, Renée, nods coolly.", "English"))  # Latin-1 accents ok
	assert(Composer.looks_like_drift("你推开门，寒风扑面而来，火把在墙上摇曳。", "English"))  # CJK drift
	assert(Composer.looks_like_drift("Вы входите в тёмный зал, где горят свечи.", "English"))  # Cyrillic drift
	assert(not Composer.looks_like_drift("你好", "English"))  # too short to judge
	assert(not Composer.looks_like_drift("你推开门，寒风扑面而来。", "Chinese"))  # non-English campaign opts out

	# World Skin (M-B): deterministic family resolution, built-ins + keywords.
	assert(WorldSkin.family_of({"id": "embervale"}) == "fantasy")
	assert(WorldSkin.family_of({"id": "neonspire"}) == "cyber")
	assert(WorldSkin.family_of({"id": "cw-a", "kind": "cyberpunk sci-fi", "tagline": "neon and rain"}) == "cyber")
	assert(WorldSkin.family_of({"id": "cw-b", "kind": "space opera", "tagline": "starfaring salvage crews"}) == "space")
	assert(WorldSkin.family_of({"id": "cw-c", "kind": "steampunk", "tagline": "brass and clockwork"}) == "steam")
	assert(WorldSkin.family_of({"id": "cw-d", "kind": "swashbuckling", "tagline": "pirate havens, buccaneer ports"}) == "pirate")
	assert(WorldSkin.family_of({"id": "cw-e", "kind": "high fantasy", "tagline": "banners and old dragons"}) == "fantasy")
	assert(WorldSkin.family_of({"id": "cw-f", "skin_family": "norse", "kind": "whatever"}) == "norse")  # stored family wins
	assert(WorldSkin.skin("cyber")["currency"] == "credits" and WorldSkin.skin("pirate")["currency"] == "doubloons")
	assert(Ui.PALETTES.has(WorldSkin.skin("space")["palette"]))  # every family's palette exists

	# M-F: expanded equipment slots — the paper doll's item types.
	assert(Rules.item_type("Leather Boots") == "feet")
	assert(Rules.item_type("Iron Helmet") == "head")
	assert(Rules.item_type("Gold Ring of Power") == "ring")
	assert(Rules.item_type("Silver Amulet") == "neck")
	assert(Rules.item_type("Leather Gloves") == "hands")
	assert(Rules.item_type("Traveler's Cloak") == "cloak")
	assert(Rules.item_type("Studded Belt") == "waist")
	assert(Rules.item_type("Padded Leggings") == "legs")
	assert(Rules.item_type("Studded Leather") == "armor")  # still chest armour
	assert(Rules.item_type("Longsword") == "weapon" and Rules.item_type("Oak Shield") == "shield")
	assert("ring1" in Rules.TYPE_SLOTS["ring"] and "ring2" in Rules.TYPE_SLOTS["ring"])

	# World Skin legibility guard: ink and accent must read on every palette's
	# surface (the contrast floor that a future LLM-refined palette gets clamped
	# to; the eight authored palettes must already clear it).
	var lum := func(col: Color) -> float: return 0.299 * col.r + 0.587 * col.g + 0.114 * col.b
	for fam in WorldSkin.FAMILIES:
		var pal: Dictionary = Ui.PALETTES[WorldSkin.FAMILIES[fam]["palette"]]
		var surf: float = lum.call(pal["surface"])
		assert(absf(lum.call(pal["ink"]) - surf) > 0.35, "low ink contrast: " + str(fam))
		assert(absf(lum.call(pal["gold"]) - surf) > 0.12, "low accent contrast: " + str(fam))

	# A1 World Style Guide: every family carries generative + voice descriptors.
	assert(WorldSkin.STYLE.size() == WorldSkin.FAMILIES.size())
	for fam in WorldSkin.FAMILIES:
		for k in ["char", "beast", "item", "dialogue", "lore_tone"]:
			assert(WorldSkin.STYLE[fam].has(k), "style missing %s in %s" % [k, fam])
	assert(WorldSkin.style_for_id("neonspire")["dialogue"] != WorldSkin.style_for_id("embervale")["dialogue"])
	assert(WorldSkin.style_of({"id": "cw-x", "kind": "steampunk", "tagline": "brass towers"})["beast"] == WorldSkin.STYLE["steam"]["beast"])

	# ── EVERY FAMILY FILLS EVERY SOCKET, AND NO TWO FILL THEM THE SAME ───────
	#
	# The town generator asks `WorldSkin.ward_name(family, key)` for what this
	# world calls its square, its inn, its docks. That is only plug-and-play if
	# every family answers every key — and only worth having if the answers
	# DIFFER.
	#
	# This check exists because the vocabulary used to live in `local_map` as a
	# string match against the family's prose `world` line ("contains cyber or
	# steam"). Eight families produced two vocabularies: a steampunk foundry
	# town was given a Noodle Bar, and a fantasy village and a pirate port came
	# out with byte-identical ward names on the same sheet. Nothing failed —
	# it took looking at two renders side by side to see it.
	var seen_wards := {}
	for fam in WorldSkin.FAMILIES:
		var words: Dictionary = WorldSkin.FAMILIES[fam].get("wards", {})
		for k in WorldSkin.WARD_KEYS:
			assert(words.has(k) and str(words[k]).strip_edges() != "",
				"world family '%s' has no word for the '%s' ward - the town generator asks every family for every key" % [fam, k])
			assert(WorldSkin.ward_name(fam, k) == str(words[k]),
				"ward_name('%s', '%s') does not return the family's own word" % [fam, k])
			# NO ARTICLE IN THE WORD. `local_map` writes "The %s", so a word that
			# carries its own "The" renders as "The The Plaza" — which is exactly
			# what the cyber and everyday sheets said.
			assert(not str(words[k]).to_lower().begins_with("the "),
				"world family '%s' spells the '%s' ward as '%s' - the generator adds \"The\", so this renders as \"The %s\"" % [
					fam, k, str(words[k]), str(words[k])])
		var fingerprint := ""
		for k2 in WorldSkin.WARD_KEYS:
			fingerprint += str(words[k2]) + "|"
		assert(not seen_wards.has(fingerprint),
			"world families '%s' and '%s' name their wards IDENTICALLY - two worlds would draw the same town under different skies" % [
				fam, str(seen_wards.get(fingerprint, ""))])
		seen_wards[fingerprint] = fam
	# EVERY KIND THE GM MAY INVENT IS ONE THE MAP CAN DRAW. `SITE_KINDS` is a
	# closed enum precisely so this can be true — the model never names a kind,
	# it picks one, and the engine guarantees a mark for each. Leave a kind out
	# of `SITE_MARK` and that site renders as a bare dot with no silhouette.
	var pm: GDScript = load("res://scenes/ui/place_map.gd")
	var site_mark: Dictionary = pm.get("SITE_MARK")
	for k in GameState.SITE_KINDS:
		assert(site_mark.has(k),
			"GameState.SITE_KINDS carries '%s' and place_map.SITE_MARK has no mark for it - the GM could create a site the map cannot draw" % k)
	print("  sites: %d kinds, every one has a mark" % GameState.SITE_KINDS.size())
	# ── A QUARTER AND A BUSINESS MAY NOT SHARE A NAME ────────────────────────
	# The town draws both: "The Chandlery" the ward and "The Chandlery" the shop
	# stood on the same sheet, and only `_add`'s de-duplicator kept them apart —
	# as "The Chandlery (2)". Four families collided (space on Galley, steam on
	# Guildhall, pirate on Chandlery AND Tavern, norse on Mead-Hall), and nothing
	# failed; it took reading a probe's node list to see it.
	for fam2 in WorldSkin.FAMILIES:
		var wrd: Dictionary = WorldSkin.FAMILIES[fam2].get("wards", {})
		var trd: Dictionary = WorldSkin.FAMILIES[fam2].get("trades", {})
		for tk in WorldSkin.TRADE_KEYS:
			assert(trd.has(tk) and str(trd[tk]).strip_edges() != "",
				"world family '%s' has no name for the '%s' trade" % [fam2, tk])
			assert(not str(trd[tk]).to_lower().begins_with("the "),
				"world family '%s' spells the '%s' trade as '%s' - the generator adds \"The\"" % [fam2, tk, str(trd[tk])])
			for wk in WorldSkin.WARD_KEYS:
				assert(str(wrd[wk]) != str(trd[tk]),
					"world family '%s' calls both a WARD and a TRADE '%s' - the map would draw two places with one name" % [
						fam2, str(trd[tk])])
	# Size gates what a place can offer, and a bigger place never offers less.
	var prev := 0
	for tier in 4:
		var got: Array = WorldSkin.trades_at(tier)
		assert(got.size() > prev, "settlement tier %d offers no more trades than tier %d - the size gate does nothing" % [tier, tier - 1])
		prev = got.size()
	assert(WorldSkin.trades_at(0).size() < WorldSkin.trades_at(3).size(),
		"a hamlet offers as much as a city")
	print("  trades: %d kinds, %d..%d by size, none shares a ward's name" % [
		WorldSkin.TRADE_KEYS.size(), WorldSkin.trades_at(0).size(), WorldSkin.trades_at(3).size()])
	# THE CHART IS INK ON PAPER — NO DARK-PANEL UI COLOURS ON IT. The hover lore,
	# the you-are-here ring and the travel dots were still drawn in `gold_soft`
	# after the chart became parchment, and measured 1.05-1.23:1 against the paper
	# on five of six worlds: the player's own position was the least visible mark
	# on the sheet. Ink is asserted at 4.5:1 per family already; this keeps the
	# chart from quietly reaching back for a UI colour.
	var parchment_src := FileAccess.get_file_as_string("res://scenes/ui/world_map.gd")
	for banned in ['Ui.c("gold_soft")']:
		assert(not parchment_src.contains(banned),
			"world_map draws %s on the parchment chart - a dark-panel colour that measured ~1.1:1 against the paper; use _ink()" % banned)
	# WHAT THE PLAYER SEES OF A TROUBLE IS WHAT THEY KNOW. Both maps read
	# `trouble_at`, which returns secrets too, so a conspiracy was printed on the
	# Atlas card before a single clue. A screen goes through `trouble_known`.
	for trouble_screen in ["res://scenes/ui/world_map.gd", "res://scenes/ui/place_map.gd"]:
		assert(not FileAccess.get_file_as_string(trouble_screen).contains("GameState.trouble_at("),
			"%s shows GameState.trouble_at - that includes SECRET troubles; use trouble_known" % trouble_screen)
	# ── ONE ROOF HAS ROOMS, and every world names them ───────────────────────
	# The scale a place is drawn at comes from its kind, and the room words come
	# from the family. A family missing a kind would silently fall back to
	# fantasy's cottage, which is how a Noodle Bar got a Scullery.
	assert(LocalMap.BUILDING_KINDS == WorldSkin.ROOM_KINDS,
		"LocalMap.BUILDING_KINDS and WorldSkin.ROOM_KINDS disagree about what is one building")
	for fam_id in WorldSkin.FAMILIES:
		for bk in WorldSkin.ROOM_KINDS:
			var rws: Array = WorldSkin.FAMILIES[fam_id].get("rooms", {}).get(bk, [])
			assert(rws.size() >= WorldSkin.ROOM_KEYS.size(),
				"%s has %d room words for a %s, and a building can have %d rooms" % [
					fam_id, rws.size(), bk, WorldSkin.ROOM_KEYS.size()])
			for rw in rws:
				assert(str(rw).strip_edges() != "" and not str(rw).begins_with("The "),
					"%s/%s room '%s' is empty or carries an article" % [fam_id, bk, rw])
	# THE CONSTANT, NOT AN INSTANCE. `new()` on a Control here leaked a CanvasItem
	# RID on every run — a warning in a passing gate is still a warning.
	var marks: Dictionary = (load("res://scenes/ui/place_map.gd") as GDScript).get_script_constant_map()["ROLE_MARK"]
	for rk in WorldSkin.ROOM_KEYS:
		assert(marks.has(rk), "a room role '%s' has no mark on the plan — it would draw as a dot" % rk)
	for fam_id2 in WorldSkin.FAMILIES:
		assert(WorldSkin.ROOFS.has(str(WorldSkin.FAMILIES[fam_id2].get("roof", ""))),
			"%s has no roof style, so its town draws fantasy's pitched ridge" % fam_id2)
	print("  rooms: %d families x %d building kinds, every room socket named and marked" % [
		WorldSkin.FAMILIES.size(), WorldSkin.ROOM_KINDS.size()])
	print("  wards: %d families, %d sockets each, all distinct" % [
		WorldSkin.FAMILIES.size(), WorldSkin.WARD_KEYS.size()])

	# INVARIANT: never paint while the narrator talks. Measured three ways - a
	# resident engine at narrator load costs NOTHING (3.3/3.6/3.5 s against
	# 3.0/3.5/3.5), but generating 1024x1024 DURING the turns takes them to 6.1 s
	# by the sixth. Peak VRAM there was 15310 MB of 16384, so nothing was evicted:
	# the two processes contend for shaders, not memory. `Art.hold` around the
	# stream is the whole fix, and until now nothing asserted it existed.
	# LINE-AWARE, because `contains` matched the guard COMMENTED OUT. Mutation-
	# testing this check is what found that: the first version passed against
	# "# Art.hold = true MUTATION", which is exactly the change it must catch.
	var hsrc := FileAccess.get_file_as_string("res://scripts/game.gd")
	var hold_on := 0
	var hold_off := 0
	for line in hsrc.split("
"):
		var t := line.strip_edges()
		if t.begins_with("Art.hold = true"):
			hold_on += 1
		elif t.begins_with("Art.hold = false"):
			hold_off += 1
	assert(hold_on >= 1,
		"invariant: nothing holds the art queue while the narrator streams - turns go 3.5 s to 6.1 s (Invariants.md)")
	assert(hold_off >= 3,
		"invariant: every exit from a stream must release Art.hold - done, cancel and leaving the table are three paths")

	# INVARIANT: Godot's RegEx is PCRE2, where a \u escape does NOT exist. A
	# pattern using one compiles clean and then silently matches nothing, which is
	# the worst failure shape available: no error, no match, no clue.
	# The needle is BUILT, not escaped: char(92) is a backslash, so this line
	# cannot itself trip the very parse error it is looking for. It did, once.
	var u_esc := char(92) + "u"
	for rf in ["res://autoload/tag_parser.gd", "res://autoload/prompt_composer.gd",
			"res://autoload/rules_engine.gd", "res://autoload/world_skin.gd"]:
		var rsrc2 := FileAccess.get_file_as_string(rf)
		for line in rsrc2.split("\n"):
			assert(not (line.contains(".compile(") and line.contains(u_esc)),
				"invariant: %s uses a backslash-u escape in a RegEx - PCRE2 does not know it, so the pattern matches nothing (Invariants.md)" % rf)

	# PY-16 / PY-17 both turn on ONE primitive: the difference between "not
	# painted" and "being painted". `Art.status` is the only thing that knows it.
	Art._generating["unit-inflight"] = true
	assert(Art.status("unit-inflight") == "queued",
		"art: a commission in flight must not look the same as one never asked for")
	assert(Art.status("unit-never") == "", "art: an unasked key is empty, not queued")
	Art._generating.erase("unit-inflight")

	# PY-16: the codex sweep narrated "Painting X…" once per UPDATE rather than
	# once per commission, because it asked `has_art` — true only when the paint
	# FINISHES, ~20 s later. The work was never duplicated; the line was.
	var gsrc5 := FileAccess.get_file_as_string("res://scripts/game.gd")
	assert(gsrc5.contains("if Art.status(key) == \"\":"),
		"PY-16: _auto_portrait must skip a portrait already in flight, or it narrates the same one twice")

	# PY-17: the forge's re-strike went silent for the ~25 s it paints, and left
	# itself pressable. It must say so AND come back — including when the paint
	# fails, which never emits art_ready at all.
	var cfsrc := FileAccess.get_file_as_string("res://scenes/forge/character_forge.gd")
	assert(cfsrc.contains("restrike.text = \"The forge paints…\""),
		"PY-17: the re-strike must say it is working — 25 s of silence reads as failure")
	assert(cfsrc.contains("func _on_quench_progress"),
		"PY-17: a failed paint emits no art_ready, so the button would stay dead for ever without a progress handler")

	# PY-13. Banking a hero must PIN THEIR FACE, and the hero the forge just
	# painted is exactly the one it failed for. `hero_portrait_key` refuses the
	# shared "heroprev" scratch key by design, and `bank_hero` asked IT for the
	# copy source — so a menu-forged hero (portrait_key == "heroprev") yielded
	# "", the copy never ran, and the roster card asked the same refusing
	# function and got "" for ever. Real save: 2 of 4 heroes stranded that way.
	var pin_keep := Art._manifest.duplicate(true)
	Art._manifest_loaded = true
	var pin_img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	pin_img.fill(Color.RED)
	pin_img.save_png(Art.path_for("heroprev"))
	var pin_hero := {"name": "Unit Pin", "id": null, "portrait_key": "heroprev"}
	GameState.bank_hero(pin_hero)
	var pinned: Array = GameState.banked_heroes().filter(func(h): return str(h.get("name", "")) == "Unit Pin")
	assert(pinned.size() == 1, "PY-13: the banked hero was not written")
	var pk := str(pinned[0].get("portrait_key", ""))
	assert(pk != "heroprev",
		"PY-13: a banked hero is still pinned to the shared scratch key — the next forging overwrites their face")
	assert(Art.has_art(pk), "PY-13: the banked hero's portrait key names no file")
	assert(GameState.hero_portrait_key(pinned[0]) != "",
		"PY-13: the roster card will show a glyph for a hero who has a portrait")
	GameState.unbank_hero("Unit Pin")
	Art.forget(pk)
	Art.forget("heroprev")
	Art._manifest = pin_keep
	print("  PY-13: banking pins the forge's scratch portrait to the hero's own key")

	# A2 art manifest: an asset is noted, and NOTHING removes it behind the
	# player's back. `_evict` used to live here.
	Art._manifest_loaded = true  # skip the disk scan in this unit check
	Art._manifest = {"unit-old": {"size": 100, "used": 1.0}, "unit-new": {"size": 100, "used": 9.0}}
	assert(not Art.has_method("_evict"),
		"art: _evict is back — paintings must never be deleted to make room, there is no path that regenerates one")
	Art._manifest = {}

	# A4 Character Resources: structured NPCs + a clamped relationship bond.
	GameState.state = {}
	GameState.record_npc({"name": "Aldric", "role": "knight", "goal": "reclaim his keep", "feeling": "wary"})
	GameState.relate("Aldric", 2, "the player spared him")
	var cst := GameState.cast()
	assert(cst.has("Aldric") and str(cst["Aldric"]["role"]) == "knight" and int(cst["Aldric"]["bond"]) == 2)
	GameState.relate("Aldric", 10, "")  # bond clamps at +5
	assert(int(GameState.cast()["Aldric"]["bond"]) == 5)
	assert(GameState.cast_summary().contains("Aldric"))
	GameState.state = {}

	# A6 Director scene context: reflects the location and the known cast.
	GameState.state = {"world": {"here": "the drowned chapel"}, "cast": {"Mara": {"role": "priestess"}}}
	var sctx := Composer.scene_context()
	assert(sctx.contains("drowned chapel") and sctx.contains("Mara"))
	GameState.state = {}
	assert(Composer.scene_context().contains("not yet established"))

	# CN-2 — the envelope must forbid INVENTING A CAUSE for a number.
	#
	# The GM narrated "the vitality you lost in battle" with no battle fought. It
	# could see HP below max and supplied a reason, which is what storytellers do
	# with unexplained numbers. The sheet states what is true and never why, so
	# the envelope has to say out loud that the why is not the model's to invent.
	GameState.state = {"sheet": {"name": "Drao", "level": 3, "hp": 7, "hpMax": 22,
		"abilities": {"STR": 12, "DEX": 12, "CON": 12, "INT": 10, "WIS": 10, "CHA": 10}}}
	var env := Composer.envelope("I look around.")
	assert(env.contains("7/22"))                       # the fact is stated
	assert(env.contains("CAUSES are not yours to invent"))
	assert(env.contains("Never explain a number by inventing an event"))
	GameState.state = {}

	# CN-4 — the backdrop key must carry the MOOD, or one painting serves a place
	# forever: the reported symptom was a single plate across four days and three
	# weather states. Buckets are coarse on purpose (3 light x 3 sky = 9 max per
	# place, not 7 x 6 = 42), so this asserts they SEPARATE, not that they enumerate.
	GameState.state = {"clock": {"day": 1, "ti": 1, "wx": {"ico": "*", "name": "clear skies"}}}
	var noon := GameState.scene_mood()
	GameState.state = {"clock": {"day": 1, "ti": 6, "wx": {"ico": "*", "name": "a brewing storm"}}}
	var night := GameState.scene_mood()
	assert(noon != night)                     # the same place must not key the same
	assert(noon == "day-clear")
	assert(night == "night-wet")
	GameState.state = {"clock": {"day": 1, "ti": 5, "wx": {"ico": "*", "name": "low mist"}}}
	assert(GameState.scene_mood() == "dusk-misty")
	# An hour inside one afternoon is NOT a repaint; dusk falling is.
	GameState.state = {"clock": {"day": 1, "ti": 1, "wx": {"ico": "*", "name": "clear skies"}}}
	var m0 := GameState.scene_mood()
	GameState.state["clock"]["ti"] = 2
	assert(GameState.scene_mood() == m0)
	# And the words a painter gets must differ with it.
	assert(GameState.scene_mood_words() != "")
	GameState.state = {"clock": {"day": 1, "ti": 6, "wx": {"ico": "*", "name": "a brewing storm"}}}
	assert(GameState.scene_mood_words().contains("night"))
	GameState.state = {}

	# Persistence: save_kind updates local state AND lands on disk, immediately.
	# The check that matters is the one that reads it back — asserting a write was
	# merely QUEUED is how three features silently never persisted.
	var keep_char := GameState.character
	GameState.character = {"id": "dm-selfcheck-persist"}
	GameState.state = {}
	GameState.save_kind("unit_kind", {"v": 7})
	assert(GameState.state.get("unit_kind") == {"v": 7}, "local state updates instantly")
	assert(GameState.state_for("dm-selfcheck-persist").get("unit_kind") == {"v": 7},
		"...and it is on disk before the next line runs")
	GameState.wipe_adventure("dm-selfcheck-persist")
	assert(GameState.state_for("dm-selfcheck-persist").is_empty(), "wiping a tale removes its save")
	GameState.character = keep_char
	GameState.state = {}

	# Stage 2 — the in-process narrator must be INERT until it is genuinely
	# usable. Both halves are required: the GDExtension (so the class exists at
	# all) and a GGUF on disk. If `available()` ever returns true with one of
	# them missing, every GM turn silently stops reaching a narrator.
	assert(LocalGM.available() == (ClassDB.class_exists("NobodyWhoChat")
		and ClassDB.class_exists("NobodyWhoModel") and LocalGM.model_file() != ""),
		"LocalGM is available exactly when the extension AND a model are present")
	if not LocalGM.available():
		assert(LocalGM.why_unavailable() != "", "an unusable narrator says why")
		assert(not LocalGM.stream("hello", ""), "an unusable narrator refuses rather than hanging the turn")
	# A local turn has no session, so the world framing must travel with it. If
	# this comes back empty the GM keeps the tag protocol and the live sheet but
	# loses the world, its cast and its voice — which is most of what makes it
	# this game's narrator rather than a generic assistant.
	var keep_world = GameState.character.get("world_id", "")
	GameState.character["world_id"] = "fimbulreach"
	var sysp := Composer.system_prompt()
	assert(sysp.contains("Fimbulreach"), "the local narrator is told which world it runs")
	assert(sysp.contains("CRAFT:") and sysp.contains("VOICE:"), "...and how to narrate it")
	# This one line is what stopped the GM opening every reply on the weather —
	# measured 3/3 atmosphere openings before it, 0/3 after (bench_gm). It reads
	# like ordinary prose in a long directive and is exactly the kind of thing a
	# later tidy-up deletes as redundant, so it is pinned.
	assert(sysp.contains("OPEN ON WHAT CHANGED"),
		"the GM is told to open on what changed, not on the weather")
	# A world's own word for a class is read wherever a class is named, and the rules
	# still go by the plain one. A world without any says "Monk", and says nothing more.
	GameState.character["world_id"] = "embervale"
	assert(GameState.class_title("Monk", true) == "Monk" and Composer.powers_text({"id": "embervale"}) == "" and not Composer.system_prompt().contains("HOW POWER"))
	GameState.character["world_id"] = "neonspire"
	assert(GameState.class_title("Monk") == "Chrome Ascetic" and GameState.class_title("Monk", true) == "Chrome Ascetic (Monk)" and GameState.class_title("Adventurer") == "Adventurer")
	assert(Rules.class_label({"cls": "Monk", "level": 5}) == "Chrome Ascetic 5" and not Rules.class_features_upto("Monk", 5).is_empty())
	assert(Composer.system_prompt().contains("Chrome Ascetic for a monk") and Composer.system_prompt().contains("HOW POWER LOOKS HERE"))
	assert(Composer.powers_text({"id": "new", "reskins": {"flavor": "Salt.", "names": {"Bard": "Tidecaller"}}}).contains("Tidecaller for a bard"), "a world still on the anvil brings its own")
	GameState.character["world_id"] = keep_world

	# The Worldsmith's class reskins are PARSED out of prose rather than extracted
	# by a schema — a nested twelve-key object burned the whole 180 s deadline
	# every run. That makes the parser load-bearing, and it is the kind of regex
	# that quietly stops matching when a model changes its bullet style, so it is
	# checked here against the shapes actually observed rather than only against
	# whatever the model happens to emit on the day.
	var sample := """**PART 1**
In Aquari's Repose, power seeps from ancient stones as an energy called "Echovox".

**PART 2**
The term for spell slots is "Echoes."

**PART 3**
- Fighter: Kraelion
1. Barbarian — Vorgathor
**Rogue**: Shadewalker
- Ranger: Tidesinger
- Monk: Kyrium
- Paladin: Solaire
- Wizard: Aetherbinder
- Sorcerer: Dreamweaver
- Cleric: Elyrian
- Druid: Terrakai
- Bard: Melodist
- Warlock: Umbrawyn"""
	var rs := Worldsmith.parse_reskins(sample)
	assert(rs.get("names", {}).size() == 12, "all twelve class titles parse out of prose")
	assert(str(rs["names"]["Fighter"]) == "Kraelion", "a plain bullet parses")
	assert(str(rs["names"]["Barbarian"]) == "Vorgathor", "a numbered line with an em dash parses")
	assert(str(rs["names"]["Rogue"]) == "Shadewalker", "a bolded class name parses")
	assert(str(rs["slots"]) == "Echoes", "the spell-slot term is unwrapped from its sentence")
	assert(str(rs["flavor"]).contains("Echovox"), "the flavor line survives")
	# A class named inside PART 1's prose must NOT be mistaken for an entry.
	var decoy := "**PART 3**\n- Fighter: Kraelion"
	assert(Worldsmith.parse_reskins(decoy).get("names", {}).size() == 1,
		"a partial answer yields only what it actually said")
	# GT-2: real-model probes cannot set test_mode, so they wrote into the player's
	# saves. A launch from res://tests/ is a harness on its own.
	assert(GameState.is_harness(PackedStringArray(["--headless", "--path", "godot", "res://tests/town_probe.tscn"])),
		"a scene launched from res://tests/ saves to the test drawer")
	assert(GameState.is_harness(PackedStringArray(["--headless", "-s", "res://tests/x.gd"])), "so does a -s script")
	assert(not GameState.is_harness(PackedStringArray(["--mf-worlds"])), "the shipped exe is not a harness")
	assert(GameState._harness, "self_check itself counts as a harness")
	# PL-13: the real model filed every place under "Aquari Coast" beside a region
	# named "The Aquari Coast", and 0/7 places sat in a region GameState could find.
	var placed := Worldsmith.place_in_regions(
		[{"name": "Elysium's Edge", "region": "Aquari Coast"}, {"name": "Grotto", "region": "Aquari Caves"}],
		[{"name": "The Aquari Coast", "lore": ""}])
	assert(str(placed[0]["region"]) == "The Aquari Coast", "a place's region resolves to the name the region list holds")
	assert(str(placed[1]["region"]) == "The Aquari Coast", "with one region listed, an orphan joins it")
	# PL-15: "which the game draws with its own quarters" read as a request to list
	# them; one settlement came back as five places and crowded four others out.
	assert(Worldsmith.CORE_TASK.contains("DO NOT list its quarters") and not Worldsmith.CORE_TASK.contains("own quarters and trades"),
		"the world prompt tells the model not to list a settlement's quarters")
	# PL-16: a world with no settlement gets one, the place people live in; a world
	# that has one is left alone. And the draft is asked for each place's kind: it
	# never was, so the copy step guessed, and one world came back all landmarks.
	var townless := Worldsmith.with_a_town([{"name": "The Spire", "kind": "landmark", "lore": "A tower."},
		{"name": "The Wastes", "kind": "landmark", "lore": "A sprawling slum of shacks."}, {"name": "Wood", "kind": "wilds", "lore": "Near a village."}])
	assert(townless.map(func(l): return l["kind"]) == ["landmark", "settlement", "wilds"], "the place people live in was not made the town")
	assert(Worldsmith.with_a_town([{"name": "Inn", "kind": "tavern", "lore": ""}])[0]["kind"] == "settlement", "a world of single buildings still needs a town")
	assert(Worldsmith.with_a_town([{"name": "A", "kind": "landmark", "lore": "a town"}, {"name": "B", "kind": "settlement", "lore": ""}])[0]["kind"] == "landmark", "a world with a town was changed")
	for lk in Worldsmith.LOC_KINDS:
		assert(Worldsmith.CORE_TASK.contains(lk), "the world prompt never names the place kind '%s'" % lk)
	# The first prose call of a session went out under the JSON grammar.
	var gm_src := FileAccess.get_file_as_string("res://autoload/local_gm.gd")
	assert(not gm_src.contains("await complete_json(prompt)"), "prose() answers through the JSON grammar when the background chat is missing")
	# PL-14: orphans were blank, "city", or the place's own name; each goes to the
	# emptiest listed region, never onto the chart as a region of its own.
	var orphans := Worldsmith.place_in_regions([{"name": "P", "region": "North"}, {"name": "Q", "region": "city"},
		{"name": "R", "region": ""}, {"name": "S", "region": "Q"}], [{"name": "North"}, {"name": "South"}, {"name": "East"}])
	assert(orphans.map(func(l): return l["region"]) == ["North", "South", "East", "North"],
		"an orphaned place goes to the emptiest listed region, in list order")
	assert(str(Worldsmith.place_in_regions([{"name": "Z", "region": "city"}], [])[0]["region"]) == "city",
		"a world with no regions is legal and assigns nothing")
	assert(str(Worldsmith._clean_regions([{"name": "The Spine (the central district)"}])[0]["name"]) == "The Spine",
		"a region's name loses the prose's aside")
	assert(str(Worldsmith._clean_locs([{"name": "Kairos Square (Settlement - City)"}])[0]["name"]) == "Kairos Square",
		"a place's name loses the prose's aside")
	assert(str(Worldsmith.place_in_regions([{"name": "P", "region": "Spine (downtown)"}], [{"name": "The Spine"}])[0]["region"]) == "The Spine",
		"an aside does not hide the region it names")
	# PL-13: llguidance allows unbounded whitespace by default, and the cast call
	# spent 180 s writing nothing else. Every schema is sent on one line, still valid,
	# integers still integers; and a Worldsmith object cannot grow keys it lacks
	# (the story call invented them until the deadline).
	for sc in [Worldsmith.core_schema(), "{}", '{"type":"object","properties":{"n":{"type":"array","minItems":3}}}']:
		var cs := LocalGM.compact_schema(sc)
		assert(JSON.parse_string(cs) is Dictionary and JSON.parse_string(cs)["x-guidance"]["whitespace_flexible"] == false,
			"a schema is sent with whitespace pinned at its root: %s" % cs.left(80))
	assert(LocalGM.compact_schema('{"a":{"type":"array","minItems":3}}').contains('"minItems":3}'), "integers survive the splice")
	# A raw tab inside a JSON string is invalid JSON; Godot's parser forgives it, llguidance's does not.
	assert(not LocalGM.compact_schema("{}").contains("\t") and not LocalGM.compact_schema("{}").contains("\n"),
		"the whitespace pattern is escaped, not raw control characters")
	assert(FileAccess.get_file_as_string("res://autoload/worldsmith.gd").contains("LocalGM.compact_schema(schema)"),
		"the Worldsmith's copy step sends its schema on one line")
	assert(Worldsmith.core_schema().count('"additionalProperties":false') == 3, "world, location and region objects are closed")

	# The World Compiler's stages think in prose and are shaped afterwards, so
	# the coercion is load-bearing: measured, the style stage returned eleven
	# good materials inside ONE string where an array was wanted.
	var arr_schema := '{"type":"object","required":["materials","visual_language"],' \
		+ '"properties":{"materials":{"type":"array","minItems":10,"items":{"type":"string"}},' \
		+ '"visual_language":{"type":"string"},' \
		+ '"colors":{"type":"array","minItems":2,"items":{"type":"object"}}}}'
	var coerced := Compiler._coerce({
		"materials": "Weathered wood, rusting iron, bleached bone, tarred rope",
		"visual_language": ["salt-bleached", "low sun"],
		"colors": "not, recoverable",
	}, arr_schema)
	assert(coerced["materials"] is Array and (coerced["materials"] as Array).size() == 4,
		"a comma-joined list becomes the array the stage asked for")
	# The shape actually observed: valid JSON, whole list inside ONE element.
	# It parses, it IS an array, and it is still wrong.
	var one_elem := Compiler._coerce({"materials":
		["Weathered wood, rusting iron, bleached bone, tarred rope"],
		"visual_language": "salt and rust"}, arr_schema)
	assert((one_elem["materials"] as Array).size() == 4,
		"a list smuggled inside a single array element is unpacked")
	assert(str((coerced["materials"] as Array)[1]) == "rusting iron", "…trimmed")
	assert(coerced["visual_language"] is String, "a list where prose was wanted is joined")
	assert(coerced["colors"] is String,
		"an array of OBJECTS is left alone — it is not hiding in a sentence")
	# The gate that decides whether a second call is worth paying for.
	assert(not Compiler._satisfies({"materials": ["one"]}, arr_schema),
		"a stage missing a required key is not accepted")
	assert(Compiler._satisfies({"materials": ["a", "b", "c", "d", "e"],
		"visual_language": "salt and rust"}, arr_schema),
		"…but an under-filled list still beats falling back to generic content")

	# The smith's ask-back copies prose lines faithfully, label and all, so the
	# label is stripped on this side. Pinned here because the pattern holds
	# literal dash characters — PCRE2 has no \u escape, and getting that wrong
	# once already shipped a parser that silently matched nothing.
	assert(Worldsmith._strip_label("A: A sea goddess's silent compact.", "A")
		== "A sea goddess's silent compact.", "a colon label comes off")
	assert(Worldsmith._strip_label("**B** — Her own potential", "B")
		== "Her own potential", "a bolded em-dash label comes off")
	assert(Worldsmith._strip_label("Ashen tide", "A") == "Ashen tide",
		"an answer that merely starts with the letter is left alone")
	# PL-13: the copy step swaps the two answers, labels and all.
	assert(Worldsmith._strip_label("B: Eternal, maddening servitude.", "[AB]") == "Eternal, maddening servitude.",
		"B's label comes off an answer filed under a")
	assert(Worldsmith._strip_label("A pact for power.", "[AB]") == "A pact for power.", "the article A is not a label")
	assert(FileAccess.get_file_as_string("res://autoload/worldsmith.gd").count('"kind"), "[AB]")') == 2,
		"ask_back strips either label from either answer")

	# The World Forge's question pool. The whole point is that two different
	# worlds get asked different things, so that is what gets asserted — a pool
	# that quietly returns the same five every time would look fine in a
	# screenshot and be exactly the bug it replaced.
	const WQ := preload("res://scenes/forge/world_questions.gd")
	var sea := WQ.pick("a drowned city where the tide keeps the dead polite", {})
	var stars := WQ.pick("a starfaring frontier of salvage crews and cold void",
		{"title": "Sci-Fi"})
	var sea_ids := sea.map(func(q): return str(q["id"]))
	var star_ids := stars.map(func(q): return str(q["id"]))
	assert(sea_ids != star_ids, "two different worlds are asked different questions")
	assert(sea_ids.has("the_water"), "a drowned world is asked what the water takes")
	assert(not star_ids.has("the_water"), "...and a starfaring one is not")
	assert(star_ids.has("machine_cost"), "a machine world is asked what the machines run on")
	# The conflict pair leads every world — they are what make it playable rather
	# than merely described.
	for ids in [sea_ids, star_ids]:
		assert(ids.has("scarcity") and ids.has("authority"),
			"every world is asked what is scarce and who decides")
	assert(sea.size() <= WQ.ASK, "never more questions than the interaction budget")
	# "Different six" must actually be different, or the button is a lie.
	var p0 := WQ.premises(0)
	var p1 := WQ.premises(1)
	assert(p0.size() == 6 and p1.size() == 6, "the Spark offers six premises")
	for prem in p0:
		assert(not p1.has(prem), "a second page repeats nothing from the first")
		assert(str(prem).length() > 40, "a premise is specific enough to be worth picking")
	# Never ask what the player already told you.
	var mundane := WQ.pick("a world with no magic at all, just mud and politics", {})
	assert(not mundane.map(func(q): return str(q["id"])).has("magic_cost"),
		"a premise that rules out magic is not asked what magic costs")
	# Options carry consequences, not categories — the option text becomes prompt
	# text, so an empty rule would hand the model an adjective and nothing else.
	for q in sea:
		for o in q["options"]:
			assert(str(o.get("rule", "")).strip_edges() != "",
				"every option states the rule it puts into the world")

	# ── STAGE C: the modular doll ────────────────────────────────────────────
	# Driven against the REAL CC0 body in the repo, not a stub — the whole point
	# is that the slot wiring and the body-zone occlusion agree with geometry
	# that actually exists.
	if ResourceLoader.exists("res://spike3d/models/Knight.glb"):
		var doll := ModularDoll.new()
		doll.rig = "kaykit"   # the legacy fixture, kept because it proves the
		add_child(doll)       # in-scene "unhide a part" path the new rig does not use
		doll.build(load(doll.body_path()))
		assert(doll.skeleton != null, "doll: the body must bring a skeleton")
		# A doll starts BARE, whatever the source scene shipped wearing.
		assert(doll.hidden_zones().is_empty(), "doll: nothing is covered before anything is worn")
		assert(doll.worn("head") == "", "doll: the head slot starts empty")

		# A helm covers the head; the head mesh goes away so it cannot poke out.
		assert(doll.equip("head", "knight_helm"), "doll: the helm should go on")
		assert(doll.hidden_zones() == ["head"], "doll: a helm hides the head zone")
		# Two pieces, two zones — and taking one off must not un-hide the other.
		assert(doll.equip("cloak", "knight_cape"), "doll: the cape should go on")
		assert(doll.equip("head", ""), "doll: the helm should come off")
		assert(doll.hidden_zones().is_empty(), "doll: bare head shows again once the helm is off")

		# The order-of-undressing bug the refresh exists to prevent: recomputing
		# from the whole loadout, never toggling per change.
		doll.equip("head", "knight_helm")
		doll.equip("cloak", "")
		assert(doll.hidden_zones() == ["head"], "doll: removing the cape must not reveal a helmeted head")

		# One slot holds ONE thing: a second weapon replaces the first.
		assert(doll.equip("weapon", "sword_1h"), "doll: a sword should draw")
		assert(doll.equip("weapon", "sword_2h"), "doll: a greatsword should replace it")
		assert(doll.worn("weapon") == "sword_2h", "doll: the slot holds the newer weapon")
		assert(not doll.equip("weapon", "not_a_thing"), "doll: an unknown part is refused, not drawn")
		assert(doll.worn("weapon") == "sword_2h", "doll: ...and a refusal leaves the slot alone")

		# Every rendered slot the game can fill must be a slot this rig answers
		# for, or a player equips something and nothing happens on the doll.
		var prof: Dictionary = doll.profile()
		for slot in ["head", "cloak", "weapon", "offhand", "shield"]:
			assert(prof["parts"].has(slot) or prof["sockets"].has(slot),
				"doll: rig '%s' has no answer for the '%s' slot" % [doll.rig, slot])
		# Sockets must name bones the skeleton actually has — a typo here fails
		# silently, hanging the sword on nothing.
		for slot2 in prof.get("sockets", {}):
			var bone := str(prof["sockets"][slot2])
			assert(doll.skeleton.find_bone(bone) >= 0,
				"doll: socket bone '%s' for '%s' is not on this skeleton" % [bone, slot2])
		# An ITEM NAME must reach the right mesh. Specific before generic — the
		# same ordering trap SHAPE_WORDS fell into, where a prefix shadowed the
		# category noun and a shortbow was described as a blade.
		assert(doll.part_for("weapon", "Greatsword") == "sword_2h", "doll: a greatsword is two-handed")
		assert(doll.part_for("weapon", "Iron Sword") == "sword_1h", "doll: a plain sword is one-handed")
		assert(doll.part_for("weapon", "Oak Staff") == "staff", "doll: a staff is a staff")
		assert(doll.part_for("weapon", "Wand of Sparks") == "wand", "doll: a wand is a wand")
		assert(doll.part_for("weapon", "Nonsense Thing") == "sword_1h",
			"doll: an unknown weapon still arms the hand rather than emptying it")
		assert(doll.part_for("shield", "Round Shield") == "round", "doll: a round shield is round")
		assert(doll.part_for("shield", "Tower Shield") == "rect", "doll: a tower shield is the big one")
		assert(doll.part_for("head", "Leather Hood") == "mage_hat", "doll: a hood is soft headgear")
		assert(doll.part_for("head", "Iron Helm") == "knight_helm", "doll: a helm is hard headgear")
		assert(doll.part_for("armor", "Chain Shirt") == "",
			"doll: a slot this rig has no geometry for resolves to nothing, not to a guess")

		# Dressed from the REAL inventory shape the game keeps, not a bespoke one.
		doll.build(load("res://spike3d/models/Knight.glb"))
		doll.wear_inventory({
			"items": [{"id": "w1", "name": "Greatsword"}, {"id": "h1", "name": "Iron Helm"}],
			"equipped": {"weapon": "w1", "head": "h1"}})
		assert(doll.worn("weapon") == "sword_2h", "doll: the equipped greatsword reaches the figurine")
		assert(doll.worn("head") == "knight_helm", "doll: the equipped helm reaches the figurine")
		assert(doll.hidden_zones() == ["head"], "doll: ...and wearing it still hides the head")
		# Unequipping in the game must bare the figurine.
		doll.wear_inventory({"items": [{"id": "w1", "name": "Greatsword"}], "equipped": {}})
		assert(doll.worn("weapon") == "" and doll.worn("head") == "",
			"doll: an empty loadout strips the figurine")
		assert(doll.hidden_zones().is_empty(), "doll: ...and gives the head back")
		doll.queue_free()
		print("  doll: helm/cape/weapon slots wired, body zones hide, sockets resolve, items map")

	# ── The SHIPPING rig: separate garment files, skinned onto one skeleton ───
	if ResourceLoader.exists("res://assets3d/bodies/Base Characters/Godot - UE/Superhero_Male_FullBody.gltf"):
		var qd := ModularDoll.new()
		qd.rig = "quaternius"
		add_child(qd)
		qd.build(load(qd.body_path()))
		# 65 shipped, plus the five soft-tissue bones scripts/add_jiggle_bones.py
		# adds. Named individually as well as counted, because a count alone
		# passes if the exporter renames one — and a renamed jiggle bone does not
		# error, it silently stops being simulated.
		assert(qd.skeleton != null and qd.skeleton.get_bone_count() == 75,
			"q-doll: 65 shipped, five for soft tissue, five for the tail")
		for jb in ModularDoll.JIGGLE:
			assert(qd.skeleton.find_bone(str(jb)) >= 0,
				"q-doll: the body carries the '%s' bone" % jb)
		var sim := qd.skeleton.get_node_or_null("Jiggle")
		assert(sim != null, "q-doll: a spring simulator is hung off the skeleton")
		assert(not sim.active, "q-doll: ...and it is OFF until something asks to be alive")
		assert(sim.get_setting_count() == ModularDoll.JIGGLE.size() + ModularDoll.JIGGLE_CHAINS.size(),
			"q-doll: every soft-tissue bone and every chain gets a spring")
		# EVERY GESTURE CLIP MUST EXIST AND MUST END. A name that is not in the
		# library is a gesture that never plays; a name that LOOPS is worse, because
		# `animation_finished` never fires for it and the director stops dead —
		# the figure freezes on the last thing it did and idles no more. Neither
		# is visible from the table, since Godot's glTF importer decides loop mode
		# from a `_Loop` suffix that it then strips off the name.
		var qap: AnimationPlayer = qd._find_anim(qd._body)
		assert(qap != null, "q-doll: the shipping rig has an AnimationPlayer")
		var pools: Dictionary = qd.profile().get("gestures", {})
		assert(not pools.is_empty(), "q-doll: the figure has gestures to play")
		for pool in pools:
			assert(not pools[pool].is_empty(), "q-doll: the '%s' pool is not empty" % pool)
			for seq in pools[pool]:
				for nm in seq:
					var clip := qap.get_animation(str(nm))
					assert(clip != null, "q-doll: gesture clip '%s' is in the library" % nm)
					assert(clip.loop_mode == Animation.LOOP_NONE,
						"q-doll: gesture clip '%s' ends — a looping one stops the director dead" % nm)
		# And the idle must be the opposite: a loop, or the figure plays it once
		# and stands frozen until the next gesture.
		var idles := 0
		for w in qd.profile().get("live", []):
			var idle := qap.get_animation(str(w))
			assert(idle != null, "q-doll: idle clip '%s' is in the library" % w)
			assert(idle.loop_mode != Animation.LOOP_NONE,
				"q-doll: live idle '%s' loops" % w)
			idles += 1
		assert(idles >= 3, "q-doll: several idles to choose between, got %d" % idles)
		# BOTH libraries attached, not just the first. They arrive under
		# different names and a clip from the second resolving to nothing is
		# silent — Godot matches tracks by name and a track that hits nothing is
		# not an error, so the figure would just never leave its idle.
		assert(qap.get_animation_library_list().size() >= 2,
			"q-doll: both animation libraries are attached")
		assert(qap.get_animation("ual1/Idle") != null,
			"q-doll: the retargeted library is reachable")
		# The spell set is for casters ONLY, so it must not be in either of the
		# pools that every hero draws from.
		# ── HAIR ─────────────────────────────────────────────────────────────
		# Five styles and a beard sat in this repo, rigged and imported, wired to
		# NOTHING — every figurine ever rendered here was bald and nobody noticed,
		# because bald is a perfectly plausible thing for a character to be.
		var hair: Dictionary = qd.profile().get("hair", {})
		assert(hair.size() >= 3, "q-doll: several hairstyles, got %d" % hair.size())
		for style in hair:
			var entry = hair[style]
			var paths: Array = []
			if entry is Dictionary:
				for k in entry:
					paths.append(entry[k])
			else:
				paths.append(entry)
			for path in paths:
				assert(ResourceLoader.exists(str(path)),
					"q-doll: hairstyle '%s' resolves to a real file" % style)
		var bald := qd._all_meshes(qd).size()
		qd.apply_look({"hair": "long", "beard": ""})
		assert(qd._all_meshes(qd).size() > bald, "q-doll: hair adds geometry")
		assert(qd.worn("hair") == "long", "q-doll: ...and the doll knows it wears it")
		# A HOOD EATS THE HAIR, and this is a boolean rather than a mask, so it is
		# the cheapest thing in the world to break silently.
		qd.equip("head", "hood")
		assert(not qd._extern["hair"].visible, "q-doll: a hood hides the hair under it")
		qd.equip("head", "")
		assert(qd._extern["hair"].visible, "q-doll: ...and taking it off gives it back")
		qd.apply_look({"hair": "", "beard": ""})
		assert(qd.worn("hair") == "", "q-doll: an empty style is honoured, not defaulted")
		assert(qd._all_meshes(qd).size() == bald, "q-doll: ...and the geometry goes")
		assert(ModularDoll.HAIR_COLORS.has(ModularDoll.DEFAULT_HAIR),
			"q-doll: the default hair colour is one of the palette")
		# ── HORNS ────────────────────────────────────────────────────────────
		# Grown by scripts/author_horns.py and skinned entirely to the Head bone,
		# so they are a garment as far as the doll is concerned. Paired by sex,
		# because the two skulls sit 43 mm apart and a horn seeded off one floats
		# above the other.
		var horns: Dictionary = qd.profile().get("horns", {})
		assert(horns.size() >= 3, "q-doll: several horn styles, got %d" % horns.size())
		for style in horns:
			var pair = horns[style]
			assert(pair is Dictionary and pair.has("male") and pair.has("female"),
				"q-doll: horn '%s' is cut for both skulls" % style)
			for k in pair:
				assert(ResourceLoader.exists(str(pair[k])),
					"q-doll: horn '%s' (%s) resolves to a real file" % [style, k])
		# Hair pinned OFF at both ends of the comparison. `apply_look` falls back
		# to the sex default for anything the dictionary does not mention, so a
		# baseline taken without saying `hair: ""` silently includes a wig and
		# the counts never match.
		qd.apply_look({"hair": "", "beard": "", "horns": ""})
		var plain := qd._all_meshes(qd).size()
		qd.apply_look({"hair": "", "beard": "", "horns": "ram"})
		assert(qd._all_meshes(qd).size() > plain, "q-doll: horns add geometry")
		assert(qd.worn("horns") == "ram", "q-doll: ...and the doll knows it wears them")
		# A HOOD DOES NOT REMOVE THEM. Hair is hidden under a hood; horns are part
		# of the head, and a tiefling who loses their horns to a hat is not a
		# tiefling. This is the assertion that stops someone "fixing" that.
		qd.equip("head", "hood")
		assert(qd._extern["horns"].visible, "q-doll: a hood does not take the horns off")
		qd.equip("head", "")
		qd.apply_look({"hair": "", "beard": "", "horns": ""})
		assert(qd._all_meshes(qd).size() == plain, "q-doll: and they come off again")
		# PY-21 — THE HERITAGE MUST REACH THE RIG, not just the proportions. The
		# table has declared `features: ["horns", "tail"]` for a Tiefling since it
		# was written, `Rules.heritage_features()` was built to read it, and it had
		# ZERO callers — so a Tiefling previewed as a plain human while the 2D
		# portrait, which does read the heritage, came back with horns. Found by
		# playing the game and looking at the two pictures side by side.
		#
		# Asserted through the DOLL, not just the table, or this passes while the
		# wire is cut again: a lookup returning the right dictionary proves nothing
		# if nobody applies it.
		assert(Rules.heritage_look("Human")["horns"] == "", "heritage look: a Human grows no horns")
		assert(Rules.heritage_look("Human")["tail"] == "", "heritage look: a Human grows no tail")
		assert(str(Rules.heritage_look("Tiefling")["horns"]) != "", "heritage look: a Tiefling has horns")
		assert(str(Rules.heritage_look("Tiefling")["tail"]) != "", "heritage look: a Tiefling has a tail")
		assert(str(Rules.heritage_look("Dragonborn")["tail"]) != "", "heritage look: a Dragonborn has a tail")
		qd.apply_look(Rules.heritage_look("Human"))
		var human_meshes := qd._all_meshes(qd).size()
		assert(qd.worn("horns") == "", "heritage look: a Human doll wears no horns")
		qd.apply_look(Rules.heritage_look("Tiefling"))
		assert(qd.worn("horns") != "", "heritage look: a Tiefling doll actually WEARS its horns")
		assert(qd.worn("tail") != "", "heritage look: ...and its tail")
		assert(qd._all_meshes(qd).size() > human_meshes,
			"heritage look: a Tiefling carries more geometry than a Human — the features are really on the rig")
		qd.apply_look({"hair": "", "beard": "", "horns": ""})
		print("  heritage look: horns and tail reach the rig from the heritage table")
		# PY-25 - the counter's nouns follow the world, as its currency already did.
		# A Neon Spire fixer sold Mono-Knives for credits from behind "The trading
		# post", and the Record said those credits were "in the purse". Found by
		# playing it. Asserted as a DIFFERENCE, not a spelling: a lexicon that
		# returns the fantasy word for every family would pass a spelling check.
		assert(WorldSkin.shop_word("embervale", "post") == "The trading post",
			"shop words: a fantasy world keeps the fantasy default")
		for fam_world in ["neonspire", "everyday"]:
			for key in ["post", "keeper", "wares", "purse"]:
				assert(WorldSkin.shop_word(str(fam_world), key) != WorldSkin.shop_word("embervale", key),
					"shop words: %s still says the fantasy '%s'" % [fam_world, key])
		assert(WorldSkin.shop_word("embervale", "nonsense") == "nonsense",
			"shop words: an unknown key returns itself rather than an empty label")
		print("  shop words: the counter speaks each world's own vocabulary")
		# PY-24 - a skinned room prompt must not name medieval furniture. These read
		# "a %s merchant's STALL interior ... on WORN SHELVES, warm LAMPLIGHT", so
		# Neon Spire painted a wooden market and stood it behind a counter selling
		# Pulse Rifles. Asserted as a WORD BAN rather than by rendering, because
		# rendering costs a GPU minute per room and the defect is in the text.
		var period_nouns := ["stall", "lamplight", "curio", "torch", "parchment",
			"tavern", "hearth", "candle", "scroll", "pouch"]
		for role_key in Art.ENV_ROLE:
			var tmpl := str(Art.ENV_ROLE[role_key]).to_lower()
			for noun in period_nouns:
				assert(not tmpl.contains(noun),
					"env prompt: the skinned '%s' names '%s' - every world gets that furniture" % [role_key, noun])
		# ...and the skinned key must move when the words do, or a player who has
		# already painted the room keeps it for ever.
		assert(Art.ENV_SKIN_REV >= 2, "env prompt: the skinned cache key was not revved after a prompt change")
		print("  env prompts: no skinned room names period furniture")
		assert(ModularDoll.HORN_COLORS.has(ModularDoll.DEFAULT_HORN),
			"q-doll: the default horn colour is one of the palette")
		assert(ModularDoll.SKIN_TONES.has(ModularDoll.DEFAULT_SKIN),
			"q-doll: the default skin tone is one of the palette")

		var spell_pool: Array = pools.get("caster", [])
		assert(not spell_pool.is_empty(), "q-doll: a caster has something to cast")
		for seq in spell_pool:
			for nm in seq:
				var clip := qap.get_animation(str(nm))
				assert(clip != null and clip.loop_mode == Animation.LOOP_NONE,
					"q-doll: caster clip '%s' exists and ends" % nm)
			assert(not pools["armed"].has(seq) and not pools["bare"].has(seq),
				"q-doll: a non-caster is never handed a spell")
		# THE SLOTS THAT WERE MISSING. These are the whole reason for the pack —
		# on the old fixture every one of them resolved to nothing.
		for slot in ["armor", "hands", "legs", "feet"]:
			assert(qd.equip(slot, "ranger"), "q-doll: '%s' must have geometry now" % slot)
			assert(qd.worn(slot) == "ranger", "q-doll: '%s' stays worn" % slot)
		assert(qd.equip("head", "hood"), "q-doll: a hood goes on")
		# A garment is its own FILE here, so wearing it must actually add meshes
		# to the doll — and taking it off must remove them, or the figurine keeps
		# every shirt it ever wore, invisibly stacked.
		var meshes_on := qd._all_meshes(qd).size()
		assert(meshes_on > 3, "q-doll: garments add real geometry, got %d meshes" % meshes_on)
		qd.equip("armor", "")
		assert(qd._all_meshes(qd).size() < meshes_on, "q-doll: undressing REMOVES the garment")
		assert(qd.worn("armor") == "", "q-doll: ...and the slot reads bare")
		# Swapping within a slot must not stack either.
		qd.equip("armor", "ranger")
		var one := qd._all_meshes(qd).size()
		qd.equip("armor", "peasant")
		assert(qd._all_meshes(qd).size() <= one,
			"q-doll: swapping a garment replaces it rather than layering it")
		# Item names must reach the right archetype.
		assert(qd.part_for("armor", "Studded Leather") == "ranger", "q-doll: leather reads as the ranger")
		assert(qd.part_for("armor", "Homespun Tunic") == "peasant", "q-doll: cloth reads as the peasant")
		assert(qd.part_for("feet", "Riding Boots") == "ranger", "q-doll: boots are boots")
		# Sockets must name real bones on THIS skeleton, or a sword hangs on air.
		for qslot in qd.profile().get("sockets", {}):
			var bn := str(qd.profile()["sockets"][qslot])
			assert(qd.skeleton.find_bone(bn) >= 0,
				"q-doll: socket '%s' -> bone '%s' is not on this rig" % [qslot, bn])
		# And it must STAND — the clips live in a separate file on this rig, so a
		# broken attach shows up as a T-posed mannequin and nothing else.
		var posed2 := 0
		for bi2 in qd.skeleton.get_bone_count():
			if not qd.skeleton.get_bone_pose_rotation(bi2).is_equal_approx(
					qd.skeleton.get_bone_rest(bi2).basis.get_rotation_quaternion()):
				posed2 += 1
		assert(posed2 > 0, "q-doll: the borrowed animation library never reached the skeleton")
		# NOBODY STANDS IN THEIR UNDERWEAR. An empty slot falls back to the rig's
		# underclothes, because a hero who has not found trousers yet is dressed
		# poorly, not undressed — and that is most of act one.
		qd.wear_inventory({"items": [], "equipped": {}})
		for bare_slot in ["armor", "legs", "feet", "hands"]:
			assert(qd.worn(bare_slot) != "",
				"q-doll: '%s' must fall back to underclothes, not skin" % bare_slot)
		assert(qd.worn("head") == "", "q-doll: bare-headed is fine and stays bare")

		# ── Rigid props: weapons and shields ─────────────────────────────────
		# A different attach path from garments — one bone, no skin weights —
		# which is why a weapon pack built for no particular rig works at all.
		assert(qd.equip("weapon", "sword"), "q-doll: a sword goes in the hand")
		assert(qd.equip("shield", "heater"), "q-doll: a shield goes on the arm")
		assert(qd.worn("weapon") == "sword" and qd.worn("shield") == "heater",
			"q-doll: both hands hold what they were given")
		assert(qd.part_for("weapon", "Greataxe") == "axe_big", "q-doll: a greataxe is the big axe")
		assert(qd.part_for("weapon", "Hand Axe") == "axe", "q-doll: ...and a hand axe is not")
		assert(qd.part_for("weapon", "Oak Longbow") == "bow", "q-doll: a longbow is a bow, not a sword")
		assert(qd.part_for("weapon", "Rusty Thing") == "sword", "q-doll: an unknown weapon still arms the hand")
		assert(qd.part_for("shield", "Tower Shield") == "heater", "q-doll: a tower shield is the big one")
		# A prop is SCALED FROM ITS OWN MESH to a target length. The first version
		# used a fixed factor and produced a sword taller than the man; a pack's
		# authored units are not something you can reason about from here.
		var fitw: Dictionary = qd.profile().get("prop_fit", {}).get("weapon", {})
		assert(fitw.has("len") and not fitw.has("scale"),
			"q-doll: props are fitted by target LENGTH, never by a guessed scale factor")
		# SIZE WITHIN A CATEGORY, which the icon pipeline provably cannot draw
		# (KnownIssues #5) and geometry gets for nothing. A dagger that is as long
		# as a sword is the same failure, just in 3D.
		var plen: Dictionary = qd.profile().get("prop_len", {})
		assert(float(plen.get("dagger", 9.0)) < float(plen.get("sword", 0.0)),
			"q-doll: a dagger must be shorter than a sword")
		assert(float(plen.get("claymore", 0.0)) > float(plen.get("sword", 9.0)),
			"q-doll: a claymore must be longer than a sword")
		assert(float(plen.get("spear", 0.0)) > float(plen.get("claymore", 9.0)),
			"q-doll: a spear outreaches every blade")
		# And the stance must not hide them. Folded arms tucks both hands into the
		# chest, which makes a figurine that shows your gear show nothing.
		var stance: Array = qd.profile().get("stand", [])
		assert(stance.size() > 0 and str(stance[0]).to_lower() != "idle_foldarms",
			"q-doll: the default stance must leave the hands visible")
		qd.queue_free()
		print("  q-doll: chest/hands/legs/feet wear real garments, swap cleanly, and stand")

		# ── Both sexes, both wardrobes ───────────────────────────────────────
		# The pack ships a full garment set per body and the female cut is not
		# the male one scaled, so every path carries a {S} token. A template that
		# silently resolves to a file that does not exist leaves a slot empty and
		# says nothing, so every one is checked for real.
		var qf := ModularDoll.new()
		qf.rig = "quaternius"
		qf.sex = "female"
		add_child(qf)
		assert(ResourceLoader.exists(qf.body_path()), "q-doll: the female body resolves")
		assert(qf.body_path() != qd.body_path(), "q-doll: the sexes are different bodies")
		qf.build(load(qf.body_path()))
		for fslot in ["armor", "hands", "legs", "feet"]:
			assert(qf.equip(fslot, "ranger"), "q-doll(f): '%s' must resolve for the female cut" % fslot)
		assert(qf.equip("head", "hood"), "q-doll(f): the hood resolves")
		# The pack's own naming diverges on exactly one file (Feet_Boots vs
		# Feet), which a pure template cannot cover — this is the assertion that
		# caught it.
		assert(qf.worn("feet") == "ranger", "q-doll(f): boots stay on despite the odd filename")
		# The body the player shaped must actually MOVE bones. A build that does
		# nothing is a slider that lies.
		var before_pose := qf.skeleton.get_bone_pose(qf.skeleton.find_bone("spine_03"))
		qf.apply_build(Rules.hero_body({"race": "Human", "sex": "female",
			"build": {"chest": 100, "frame": 100, "weight": 100, "height": 100, "build": 100}}))
		assert(qf.skeleton.get_bone_pose(qf.skeleton.find_bone("spine_03")) != before_pose,
			"q-doll: the build knobs must reach the skeleton")
		# ...and dragging twice must not double it. apply_build restores the bind
		# pose first, because bone scale compounds.
		var once := qf.skeleton.get_bone_pose(qf.skeleton.find_bone("spine_03"))
		qf.apply_build(Rules.hero_body({"race": "Human", "sex": "female",
			"build": {"chest": 100, "frame": 100, "weight": 100, "height": 100, "build": 100}}))
		assert(qf.skeleton.get_bone_pose(qf.skeleton.find_bone("spine_03")).is_equal_approx(once),
			"q-doll: applying the same build twice must not compound it")
		# SOFT TISSUE IS A MORPH, NOT A BONE, and the entire point of it is that
		# the CLOTH moves with the skin. So the assertion is not "the body has a
		# chest" — it is that the body and the garment over it carry the same key
		# at the same value. The failure this catches is a body-only morph: a full
		# chest inside a flat tunic, which is worse than having neither.
		var chest_keys := 0
		for mi in qf._all_meshes(qf):
			var bi: int = mi.find_blend_shape_by_name("Chest")
			if bi < 0:
				continue
			chest_keys += 1
			assert(is_equal_approx(mi.get_blend_shape_value(bi), 1.0),
				"q-doll: %s carries Chest but was not driven to it" % mi.name)
		assert(chest_keys >= 2,
			"q-doll: the Chest morph must reach the body AND what it wears, got %d" % chest_keys)
		qf.queue_free()

		# ── The world's cloth ────────────────────────────────────────────────
		# Four families have no wardrobe of their own and wear the fantasy cut
		# in the world's substance instead. Whether that looks GOOD is a picture
		# (tests/doll_shot.gd renders the sheet); whether it is plugged in at all
		# is this, and the two are not the same question — the first version of
		# this feature rendered five identical rangers and nothing said so.
		var qc := ModularDoll.new()
		qc.rig = "quaternius"
		add_child(qc)
		qc.build(load(qc.body_path()))
		for fam in ModularDoll.CLOTH:
			assert(ResourceLoader.exists(str(ModularDoll.CLOTH[fam])),
				"cloth: the %s cloth must actually be in the export" % fam)
		assert(ResourceLoader.exists(ModularDoll.CLOTH_SHADER), "cloth: the shader ships too")
		# A dyed family overrides the garment's material; an undyed one must NOT,
		# because the pack's own leather is already right for it and pouring over
		# a good texture only costs the detail painted into it.
		qc.family = "cyber"
		assert(qc.cloth_tex() != null, "cloth: a dyed family resolves a texture")
		assert(qc.equip("armor", "ranger"), "cloth: the garment still wears")
		var dyed_mat := _first_override(qc)
		assert(dyed_mat is ShaderMaterial, "cloth: a dyed family must reach the garment's material")
		# ...and the poured texture must be the one that family named, not simply
		# SOME shader — a single hardcoded cloth would pass a weaker assertion
		# while every world wore the same jumpsuit.
		assert((dyed_mat as ShaderMaterial).get_shader_parameter("cloth") != null,
			"cloth: the poured texture must reach the shader")
		qc.family = "fantasy"
		assert(qc.cloth_tex() == null, "cloth: fantasy keeps the pack's own leather")
		assert(qc.equip("armor", "ranger"), "cloth: the garment still wears undyed")
		assert(not (_first_override(qc) is ShaderMaterial),
			"cloth: an undyed family keeps the pack's own material, not a shader")
		qc.queue_free()
		print("  cloth: four families dye the garment, the other four are left alone")

		# ── Hidden surface removal ───────────────────────────────────────────
		# EVERY garment needs its mask, because a garment without one hides no
		# skin and the skin then tears through it — which is a picture, not an
		# error, so nothing would report it. The forged trousers were doing
		# exactly that while the pack's own were clean, because equip_scene did
		# not record the file its mask is named after.
		var qm := ModularDoll.new()
		qm.rig = "quaternius"
		add_child(qm)
		var scenes: Dictionary = qm.profile().get("scenes", {})
		var checked := 0
		for msex in ["male", "female"]:
			qm.sex = msex
			for mslot in scenes:
				for pid in scenes[mslot]:
					var entry = scenes[mslot][pid]
					var gp := qm._sexed(str(entry.get(msex, entry.get("male", "")))
						if entry is Dictionary else str(entry))
					if not ResourceLoader.exists(gp):
						continue
					checked += 1
					assert(qm._mask_for(gp) != null,
						"mask: %s has no baked hidden-surface mask" % gp)
		assert(checked >= 16, "mask: expected the whole wardrobe, only saw %d" % checked)
		# Dressed, the skin is masked; bare, it is untouched. The undress half is
		# the one that rots — a mask left on after a garment comes off is a hero
		# with a hole in them.
		qm.sex = "male"
		qm.build(load(qm.body_path()))
		# WHAT THE MASK CONTAINS, not whether one is present. The skin now always
		# wears its own shader — bare included, because that is where the skin
		# tone and the PBR maps live — so "is there an override" stopped meaning
		# anything. How much of the body it hides still does.
		var bare_sm := _skin_override(qm)
		assert(bare_sm is ShaderMaterial, "mask: the skin always wears its own shader")
		assert(_mask_white(bare_sm) <= 0.001, "mask: a bare body is covered nowhere")
		# THE PBR MAPS SURVIVE IT. This shader replaced a StandardMaterial that
		# carries a normal map and a roughness map, and for months sampled albedo
		# alone — so putting on a shirt turned a hero's skin to plastic, on every
		# surface in the game, and nothing failed.
		assert(bool(bare_sm.get_shader_parameter("has_normal")),
			"mask: the skin keeps its normal map")
		assert(bool(bare_sm.get_shader_parameter("has_rough")),
			"mask: the skin keeps its roughness map")
		assert(qm.equip("armor", "ranger"), "mask: the garment wears")
		assert(_mask_white(_skin_override(qm)) > 0.02, "mask: dressing must hide skin")
		assert(qm.equip("armor", ""), "mask: the garment comes off")
		assert(_mask_white(_skin_override(qm)) <= 0.001,
			"mask: undressing must give the skin back")
		qm.queue_free()
		print("  mask: %d garments carry a hidden-surface mask; dressing hides skin, undressing returns it" % checked)

	# ── The knobs themselves ─────────────────────────────────────────────────
	# 50 means "whatever heritage and sex say", so an untouched hero is exactly
	# what the rules already describe — the sliders modify, never replace.
	assert(is_equal_approx(Rules.build_factor("height", Rules.BUILD_NEUTRAL), 1.0),
		"build: the neutral notch changes nothing")
	assert(Rules.build_factor("height", 100) > 1.0 and Rules.build_factor("height", 0) < 1.0,
		"build: the knob runs both ways")
	assert(Rules.build_factor("height", 999) == Rules.build_factor("height", 100),
		"build: a knob past its end is clamped, not extrapolated")
	# A Dwarf who drags Height to the top is a TALL DWARF, not an Elf — the knob
	# multiplies the heritage profile rather than overwriting it.
	var dwarf_tall := Rules.hero_body({"race": "Dwarf", "sex": "male", "build": {"height": 100}})
	var human_mid := Rules.hero_body({"race": "Human", "sex": "male", "build": {}})
	assert(float(dwarf_tall["height"]) < float(human_mid["height"]),
		"build: a maxed-out Dwarf is still shorter than an average Human")
	assert(Rules.default_build().size() == Rules.BUILD_KNOBS.size(),
		"build: a fresh hero gets every knob, all neutral")
	for k in Rules.default_build().values():
		assert(int(k) == Rules.BUILD_NEUTRAL, "build: a fresh hero starts neutral everywhere")
	# The forge must ASK, and the answer must reach the sheet.
	var fsrc := FileAccess.get_file_as_string("res://scenes/forge/character_forge.gd")
	assert(fsrc.contains("draft[\"sex\"] = opt"), "forge: the anvil asks for a hero's sex")
	assert(fsrc.contains("Rules.BUILD_KNOBS"), "forge: ...and offers every build knob")
	# ...AND IT IS ASSERTED BY BUILDING ONE. This used to grep game.gd for
	# `s["sex"]`, which broke the day the construction moved to GameState with no
	# behaviour changed — the tell that it was testing where the code lived. A
	# grep also passes when the value is assigned and then thrown away.
	var rolls: Array[int] = [15, 14, 13, 12, 10, 8]
	var forged := GameState.new_hero_sheet("Test", "Dwarf", "Fighter", rolls, "",
		{"sex": "female", "appearance": "a scarred jaw"})
	assert(str(forged.get("sex", "")) == "female", "forge: the hero's sex reaches the sheet")
	assert(forged.get("build") is Dictionary
		and (forged["build"] as Dictionary).size() == Rules.BUILD_KNOBS.size(),
		"forge: every build knob reaches the sheet")
	assert(str(forged.get("look", "")) == "a scarred jaw",
		"forge: the look is persisted, not handed to one portrait and dropped")
	# PS-1 — the table had Second Wind at level 1 the whole time and nothing asked.
	assert(not (forged.get("features", []) as Array).is_empty(),
		"forge: a level-1 hero leaves with no class features (PS-1)")
	# Preset + heritage + background can grant the same skill, and the sheet then
	# reads "athletics, perception, athletics, perception".
	#
	# THE COMBINATION IS CHOSEN, NOT CONVENIENT. The Dwarf Fighter above shares no
	# skill with anything, so deleting the dedup left it green — measured, not
	# assumed. Fighter+Elf collides on perception through heritage and Fighter+
	# Soldier collides on athletics through background, so this one exercises both
	# sources. 238 of the table's combinations overlap; this check would be
	# decoration if it used one of the few that do not.
	var dupe := GameState.new_hero_sheet("Test3", "Elf", "Fighter", rolls, "Soldier")
	var seen_sk := {}
	for sk in dupe.get("profSkills", []):
		assert(not seen_sk.has(sk), "forge: %s is listed twice — the skill dedup is gone" % sk)
		seen_sk[sk] = true
	assert(seen_sk.has("perception") and seen_sk.has("athletics"),
		"forge: this case no longer collides — pick another, or the dedup check proves nothing")
	# The best roll goes where the class wants it: a Fighter is STR-first, and a
	# caster leads with its casting ability instead.
	var abil: Dictionary = forged.get("abilities", {})
	assert(int(abil.get("STR", 0)) >= int(abil.get("CHA", 0)),
		"forge: a Fighter's best scores are not going to STR")
	var wiz := GameState.new_hero_sheet("Test2", "Human", "Wizard", rolls)
	assert(int(wiz.get("mana", 0)) == 4, "forge: a caster leaves the anvil with no mana")
	assert(int((wiz["abilities"] as Dictionary).get("INT", 0)) >= int(abil.get("STR", 0)) - 2,
		"forge: a Wizard's best score is not going to its casting ability")
	assert(int(forged.get("hp", 0)) == int(forged.get("hpMax", 0)) and int(forged.get("hp", 0)) > 0,
		"forge: a new hero does not start at full health")
	print("  build: sex + %d knobs, neutral means heritage, and a tall Dwarf is still a Dwarf"
		% Rules.BUILD_KNOBS.size())

	# The Gear page shows the FIGURINE, not a commissioned painting — the whole
	# point is that equipping answers now instead of queueing a GPU job.
	var cs_src := FileAccess.get_file_as_string("res://scenes/ui/character_screen.gd")
	assert(cs_src.contains("DollView.new("), "gear: the Gear page builds the live figurine")
	assert(cs_src.contains("figurine.wear(inv)"), "gear: ...and dresses it from the real inventory")

	# DRESSING BEFORE THE VIEW IS IN THE TREE. The Gear page calls wear() the
	# statement after new(), which is before _ready — so the doll does not exist
	# and the loadout used to vanish in silence. The hero held a dagger and the
	# figurine stood empty-handed, and the source-string assertion above passed
	# happily through it. Drive the real order.
	if ResourceLoader.exists("res://spike3d/models/Knight.glb"):
		var dv := DollView.new()
		# Chest and boots, because those are slots the SHIPPING rig has geometry
		# for. Weapons are not among them — see the note in ModularDoll — so
		# asserting on a sword here would only test the fixture.
		dv.wear({"items": [{"id": "a1", "name": "Studded Leather"}, {"id": "b1", "name": "Riding Boots"}],
			"equipped": {"armor": "a1", "feet": "b1"}})   # BEFORE add_child, as the page does
		add_child(dv)
		assert(dv.doll != null, "gear: the view must own a doll once it enters the tree")
		assert(dv.doll.worn("armor") == "ranger",
			"gear: a loadout set before _ready must still reach the figurine")
		assert(dv.doll.worn("feet") == "ranger", "gear: ...for every slot, not just one")
		# And it must STAND, not hang in the bind pose like a mannequin on a rack.
		# Asserted on the skeleton rather than on AnimationPlayer bookkeeping:
		# "some bone is off its rest transform" is the actual property, and it
		# cannot be satisfied by a player that reports a clip it never applied.
		var sk: Skeleton3D = dv.doll.skeleton
		var posed := 0
		for bi in sk.get_bone_count():
			if not sk.get_bone_pose_rotation(bi).is_equal_approx(sk.get_bone_rest(bi).basis.get_rotation_quaternion()):
				posed += 1
		assert(posed > 0, "gear: the figurine is still in its rest pose — no stance was applied")
		dv.queue_free()
		print("  gear: figurine dressed from a pre-tree loadout, standing, framed")

	# ── The board token ──────────────────────────────────────────────────────
	# The mini is re-rendered per LOADOUT, so the key has to move when the gear
	# does. A key that ignores a slot means you swap your shield and the figurine
	# on the table keeps the old one — and nothing anywhere would report it.
	var kit_a := {"items": [{"id": "w1", "name": "Iron Sword"}, {"id": "s1", "name": "Round Shield"}],
		"equipped": {"weapon": "w1"}}
	var kit_b := {"items": [{"id": "w1", "name": "Iron Sword"}, {"id": "s1", "name": "Round Shield"}],
		"equipped": {"weapon": "w1", "shield": "s1"}}
	assert(Art._loadout_key(kit_a) != Art._loadout_key(kit_b),
		"figurine: taking up a shield must produce a different token")
	assert(Art._loadout_key(kit_a) == Art._loadout_key(kit_a.duplicate(true)),
		"figurine: the same kit must reuse its token rather than re-render forever")
	# The helm has to be IN the pack. Equipping an id the pack does not hold is
	# not a loadout, it is a corrupt save — and the key rightly ignores it, which
	# is what the first version of this assertion mistook for a bug.
	var kit_c := {"items": kit_a["items"] + [{"id": "h1", "name": "Iron Helm"}],
		"equipped": {"weapon": "w1", "head": "h1"}}
	assert(Art._loadout_key(kit_a) != Art._loadout_key(kit_c), "figurine: a helm changes the token")
	var kit_ghost := kit_a.duplicate(true)
	kit_ghost["equipped"] = {"weapon": "w1", "head": "nonesuch"}
	assert(Art._loadout_key(kit_a) == Art._loadout_key(kit_ghost),
		"figurine: wearing an item the pack does not hold changes nothing")
	# Headless cannot render, so it must decline rather than cache a blank square
	# and call it a token — the harnesses would then "pass" on an empty mini.
	assert(Art.figurine_tex(kit_a) == null, "figurine: headless declines instead of caching a blank")
	var asrc := FileAccess.get_file_as_string("res://autoload/art_cache.gd")
	assert(asrc.contains("figurine_tex(GameState.inv())"),
		"figurine: the board's PC token actually asks for the figurine")
	assert(asrc.contains("UPDATE_DISABLED"),
		"figurine: the offscreen viewport is not left rendering forever")
	# A face that lands LATE must reach the initiative rail too. The board
	# repaints every frame and picks it up alone; the rail is built once per
	# roster change, so without this the same combatant wore a figurine on the
	# board and a letter on the rail, on the same screen.
	var gsrc4 := FileAccess.get_file_as_string("res://scripts/game.gd")
	assert(gsrc4.contains("Art.art_ready.connect(func(_k):"),
		"figurine: late art must refresh the initiative rail, not just the board")
	print("  figurine: loadout key tracks gear, headless declines, board and rail agree")

	# ── THE PAINTINGS ARE PERMANENT ──────────────────────────────────────────
	# There was a 700 MB LRU here that deleted the least-recently-used art to
	# stay under budget, defended by "evicted art self-heals: the next
	# ensure(key, prompt) simply repaints it". Nothing in this repo regenerates
	# from a sidecar — every `_meta_path` reference writes one or deletes one —
	# and a hero's face cannot be repainted at all, because its source is the
	# shared `heroprev` scratch key the next forging overwrites. So these assert
	# that a total far past the ceiling costs NOTHING, and that the size is still
	# named out loud, because a runaway generator is real (R10 queued ~1.3 GB).
	var art_keep: Dictionary = Art._manifest.duplicate(true)
	var art_loaded: bool = Art._manifest_loaded
	var art_warned: bool = Art.size_warned
	Art._manifest_loaded = true
	Art.size_warned = false
	var GB := 1024 * 1024 * 1024

	# Twelve GB against a 10 GB warning mark: it complains, and it keeps both.
	Art._manifest = {"stale": {"size": 6 * GB, "used": 100.0},
		"fresh": {"size": 6 * GB, "used": 900.0}}
	Art._enforce_budget()
	assert(Art._manifest.has("stale"), "art: the oldest painting must SURVIVE — nothing regenerates it")
	assert(Art._manifest.has("fresh"), "art: the painting in use survives")
	assert(Art._manifest.size() == 2, "art: going over the mark must delete nothing at all")
	assert(Art.size_warned, "art: passing the mark is said out loud, once")

	# A shipped terrain tile is a library asset and is not even counted.
	Art._manifest = {}
	Art._note_asset("tile-grass-01")
	assert(Art._manifest.is_empty(), "art: a shipped terrain tile is never counted")

	Art._manifest = art_keep
	Art._manifest_loaded = art_loaded
	Art.size_warned = art_warned
	Art._save_manifest()
	print("  art: paintings are permanent, size named once past the mark, tiles exempt")

	# ── THE CONTRAST GATE ────────────────────────────────────────────────────
	# InteractionLanguage.md has always required body text at >= 4.5:1 "measured
	# per palette". Nothing measured it, and `horror` shipped `danger` at 3.74:1
	# on surface2 — the colour of an error message, at the moment it matters.
	#
	# EVERY palette, not the six the shipped worlds happen to use. The first draft
	# of this gate walked world ids and so never touched `horror` — the only one
	# that was broken. A gate that misses the failing case is decoration.
	var pal_checked := 0
	for pkey in Ui.PALETTES:
		var clamped: Dictionary = Ui.clamp_palette(Ui.PALETTES[pkey])
		var lightest: Color = clamped[Ui.SURFACE_ROLES[0]]
		for s in Ui.SURFACE_ROLES:
			if Ui.relative_luminance(clamped[s]) > Ui.relative_luminance(lightest):
				lightest = clamped[s]
		for t in Ui.TEXT_ROLES:
			if not clamped.has(t):
				continue
			var want: float = Ui.LARGE_MIN if t == "amethyst_deep" else Ui.TEXT_MIN
			var got := Ui.contrast_ratio(clamped[t], lightest)
			assert(got >= want - 0.01,
				"contrast: '%s' on the lightest surface of '%s' is %.2f:1, under %.1f" % [t, pkey, got, want])
		pal_checked += 1
	assert(pal_checked >= 8, "contrast: every palette must be gated, checked %d" % pal_checked)
	print("  contrast: %d palettes clamped and measured against 4.5:1 body / 3.0:1 large" % pal_checked)

	# The clamp must be a no-op on a colour that already passes — a gate that
	# repaints everything is a restyle wearing a gate's clothes.
	var fine := Color("efeafb")
	var dark := Color("0c0a1c")
	assert(Ui.readable_on(fine, dark) == fine, "contrast: a passing colour is left alone")
	# ...and must actually move one that does not.
	var faint := Color("1a1636")
	assert(Ui.contrast_ratio(faint, dark) < Ui.TEXT_MIN, "contrast: the probe colour should start too faint")
	assert(Ui.contrast_ratio(Ui.readable_on(faint, dark), dark) >= Ui.TEXT_MIN,
		"contrast: a failing colour is walked until it reads")

	# A world may choose the HUE and never the darkness — otherwise a model that
	# names a bright dominant washes the whole app pale.
	var deep := Color.from_hsv(0.7, 0.4, 0.12)
	var glare := Color.from_hsv(0.1, 1.0, 1.0)
	var mixed := Ui._hued(deep, glare)
	assert(is_equal_approx(mixed.v, deep.v), "skin: a world's colour must not change a surface's darkness")
	assert(is_equal_approx(mixed.h, glare.h), "skin: ...but it does set the hue")
	assert(mixed.s <= Ui.WORLD_SAT_CAP + 0.001, "skin: saturation is capped so surfaces stay surfaces")

	# ── AT-3: the region tier is drawn AND wired ─────────────────────────────
	var wm := FileAccess.get_file_as_string("res://scenes/ui/world_map.gd")
	var drew_regions := false
	for raw3 in wm.split("\n"):
		if raw3.strip_edges() == "_draw_regions(font)":
			drew_regions = true
	assert(drew_regions, "the chart actually draws its region names")
	assert(wm.contains("_in_focus("), "focusing a region actually changes what is drawn")
	# Roads must be ROUTED across the land, not ruled between the pins. Every
	# road-drawing site goes through _route(); a bare draw_line between two place
	# positions is the straight-line spider-web this replaced.
	assert(wm.contains("_draw_path(_route(pair[0], pair[1])"), "the inferred web follows the land")
	assert(wm.contains("_route(pa, pb)"), "a named road follows the land")
	assert(wm.contains("_route(here_p, target)"), "the hovered road follows the land")
	assert(wm.contains("AStarGrid2D"), "routing uses the engine's own grid solver")
	# The read is COSMETIC. If a pixel ever decides a journey's cost or peril,
	# the Terrain.md heuristic is back and it is back in the place that matters.
	var gs_src := FileAccess.get_file_as_string("res://autoload/game_state.gd")
	for fn in ["func travel_cost", "func travel_peril", "func travel_blocked"]:
		var seg := gs_src.substr(gs_src.find(fn), 900)
		assert(not seg.contains("get_pixel") and not seg.contains("chart_art"),
			"%s decides from rules, never from the painting" % fn)
	# The tier is worthless if nobody hands it the regions — the exact way the
	# GM-model picker stayed broken for weeks, writing to a key nothing read.
	var gsrc3 := FileAccess.get_file_as_string("res://scripts/game.gd")
	assert(gsrc3.contains("map.regions = GameState.regions()"),
		"the Atlas is given the world's regions, not just its places")

	# ── KI-5: a size word must never shadow the category noun ────────────────
	# `Shortbow` used to resolve to "a SHORT blade" and `Great Axe` to "an
	# oversized two-handed weapon", because the size prefix matched first. The
	# clause meant to fix wrong silhouettes was causing them.
	for pair in Rules.SHAPE_WORDS:
		assert(not str(pair[0]) in ["short", "long", "great", "greater", "lesser", "small", "large"],
			"'%s' is a size, not a shape — it shadows the category noun" % str(pair[0]))
	assert(Rules.shape_clause("Shortbow").contains("bow"), "a shortbow is a BOW")
	assert(Rules.shape_clause("Longbow").contains("bow"), "a longbow is a BOW")
	assert(Rules.shape_clause("Great Axe").contains("axe"), "a great axe is an AXE")
	assert(Rules.shape_clause("Long Spear").contains("spear"), "a long spear is a SPEAR")
	# No clause at all beats a wrong one: nothing in the picture gives scale.
	assert(Rules.shape_clause("Shortblade") == "", "a size-only name earns no clause")

	# ── AT-4: every shipped package carries its own chart plate ──────────────
	# Without art/chart.png the Atlas falls through to the biome-0 TACTICAL map,
	# which is painted with buildings because a battlefield wants them — and then
	# the pins disagree with the paper. Skipped on a fresh clone, which has no
	# baked/ at all (it is generated output, and gitignored).
	var bdir := DirAccess.open("res://baked")
	if bdir != null:
		var checked_pkgs := 0
		for zf in bdir.get_files():
			if not zf.ends_with(".zip"):
				continue
			var zrr := ZIPReader.new()
			if zrr.open("res://baked/" + zf) != OK:
				continue
			assert(zrr.file_exists("art/chart.png"),
				"%s ships an Atlas plate of its own (else the chart is a battle map)" % zf)
			zrr.close()
			checked_pkgs += 1
		if checked_pkgs > 0:
			print("  chart plates verified in %d package(s)" % checked_pkgs)

	# ── AT-2: named roads ────────────────────────────────────────────────────
	# A road is only worth naming if it CHANGES something, so every assertion
	# here is about travel, not about storage.
	GameState.state["world"] = {"here": "Alpha", "seen": ["Alpha", "Beta"], "roads": [],
		"places": [{"name": "Alpha", "kind": "tavern", "x": 20, "y": 20},
			{"name": "Beta", "kind": "ruin", "x": 60, "y": 60}]}
	var open_cost := GameState.travel_cost("Beta")
	assert(open_cost >= 1, "a journey is never free")
	assert(is_equal_approx(GameState.travel_peril("Beta"), 0.20), "an unnamed way carries the old 1-in-5")
	assert(GameState.travel_blocked("Beta") == "", "no road means no obstacle — roads modify travel, never gate it")

	# Both ends must already exist, or [[road]] becomes a second way to create a
	# place that skips add_place's veto.
	assert(GameState.set_road({"from": "Alpha", "to": "Atlantis"}) != "", "a road to nowhere is refused")
	assert(GameState.set_road({"from": "Alpha", "to": "Alpha"}) != "", "a road must join two different places")
	assert(GameState.set_road({"from": "Alpha", "to": "Beta", "state": "nonsense"}) != "", "an unknown state is refused")

	assert(GameState.set_road({"from": "Alpha", "to": "Beta", "state": "hard", "name": "the Weir Road"}) == "",
		"the GM may name a road between two known places")
	assert(GameState.travel_cost("Beta") > open_cost, "a hard road costs more hours than an open one")
	assert(GameState.road_between("Beta", "Alpha").get("state") == "hard",
		"a road is the same road from either end")

	assert(GameState.set_road({"from": "Beta", "to": "Alpha", "state": "dangerous"}) == "",
		"the story may spoil a road, naming its ends in either order")
	assert(GameState.roads().size() == 1, "...and that updates the road rather than adding a second")
	assert(GameState.travel_peril("Beta") > 0.5, "a dangerous road is far likelier to meet you")
	assert(GameState.travel_blocked("Beta") == "", "dangerous is not impassable")

	assert(GameState.set_road({"from": "Alpha", "to": "Beta", "state": "blocked"}) == "", "a road can close")
	var shut_why := GameState.travel_blocked("Beta")
	assert(shut_why != "" and shut_why.contains("Beta"), "a closed road turns you back, and says where to")
	assert(GameState.set_road({"from": "Alpha", "to": "Beta", "state": "blocked"}) == "already",
		"closing a closed road is not an event")
	assert(GameState.set_road({"from": "Alpha", "to": "Beta", "state": "open"}) == "", "and a road can reopen")
	assert(GameState.travel_blocked("Beta") == "", "...which lets the player through again")

	# Wired, not merely defined — the same trap as the Atlas roads check.
	var rsrc := FileAccess.get_file_as_string("res://scripts/game.gd")
	assert(rsrc.contains("GameState.travel_blocked("), "travel actually consults the road")
	assert(rsrc.contains("GameState.travel_peril("), "the encounter roll actually consults the road")
	assert(not rsrc.contains("randf() < 0.2"), "the hard-coded 1-in-5 is gone, not shadowed")
	assert(rsrc.contains("_gm_makes_road("), "the [[road]] tag is handled")
	var msrc2 := FileAccess.get_file_as_string("res://scenes/ui/world_map.gd")
	var drew := false
	for raw2 in msrc2.split("\n"):
		if raw2.strip_edges() == "_draw_named_roads()":
			drew = true
	assert(drew, "the chart actually draws named roads")
	assert(Composer.PROTOCOL.contains("[[road"), "the GM is told the road tag exists")
	# The kinds a [[site]] may take are spelled out in the prompt by hand; the engine refuses any other.
	assert(Composer.PROTOCOL.contains("kind: " + "/".join(GameState.SITE_KINDS)), "the [[site]] kinds the GM is taught are not GameState.SITE_KINDS")
	for trouble_reach in GameState.TROUBLE_REACH:
		assert(Composer.PROTOCOL.contains("%s (" % trouble_reach), "the GM is never taught trouble reach=%s" % trouble_reach)
	assert(Composer.PROTOCOL.contains("[[uncover]]"), "the GM is never taught [[uncover]] - a secret trouble could never be found out")
	# THE TURN-READ IS WHAT FEEDS A TROUBLE IN REAL PLAY: the narrator wrote 0 [[clue]] in
	# four investigating turns (town_gm_probe). Nothing offline can run it - the model is
	# not there - so this pins the one line that calls it after every recorded turn.
	var chron_src := FileAccess.get_file_as_string("res://autoload/chronicle.gd")
	var rec_body := chron_src.substr(chron_src.find("func record("), 900)
	assert(rec_body.contains("_after_turn(") and chron_src.contains("await read_trouble(player_msg, gm_reply)"),
		"Chronicle.record no longer reads the turn for the trouble - leads and effort would only ever come from tags the real narrator does not write")
	# AT-18: A CALM TOWN'S TURN IS READ FOR A NEW TROUBLE. 8 calm turns, 0 [[trouble]]
	# tags, 3 that set one up in prose (town_gm_probe -- calm).
	assert(chron_src.contains("return await read_new_trouble(player_msg, gm_reply)"),
		"read_trouble no longer falls through to read_new_trouble - a town with no trouble never gets one, because the narrator does not write the tag")
	var _nt_char = GameState.character
	var _nt_state = GameState.state
	GameState.character = {"id": "dm-new-trouble", "world_id": "embervale"}
	GameState.state = {"world": {"here": "Hearthwood Market"}}
	for junk in ["trouble", "You overhear mentions of trouble on the road"]:
		Chronicle.apply_new_trouble("Hearthwood Market", {"started": true, "what": junk, "fallout": "law"})
		assert(GameState.trouble_at("Hearthwood Market").is_empty(),
			"a read of '%s' became the town's trouble - the constrained call returned exactly that, measured" % junk)
	var nt := Chronicle.apply_new_trouble("Hearthwood Market",
		{"started": true, "what": "a bandit gang is taking the trade road,", "fallout": "road", "title": "The Bandit Problem"})
	var rec_t := GameState.trouble_at("Hearthwood Market")
	assert(str(nt.get("why", "?")) == "" and str(rec_t.get("what", "")) == "a bandit gang is taking the trade road"
		and str(rec_t.get("reach", "")) == "town",
		"a sound read did not land as a known town trouble, trimmed: %s / %s" % [nt, rec_t])
	# AT-18: a town is calm the day you arrive and open to trouble the day after.
	GameState.state = {"world": {"here": "Hearthwood Market"}, "clock": {"day": 3, "ti": 1, "at": 0}}
	GameState.note_arrival("Hearthwood Market")
	LocalMap.forget()
	var hm := LocalMap.for_place("embervale", "Hearthwood Market", "settlement")
	assert(GameState.calm_day("Hearthwood Market") and hm.brief().contains("AN ORDINARY DAY HERE"), "the day of arrival is not calm")
	GameState.state["clock"]["day"] = 4
	GameState.note_arrival("Hearthwood Market")
	assert(not GameState.calm_day("Hearthwood Market") and not hm.brief().contains("AN ORDINARY DAY HERE"), "a town stays calm forever")
	# AT-16: a place note survives, and clearing the box removes it.
	GameState.set_place_note("Hearthwood Market", "Talia owes me 5 gold")
	assert(GameState.place_note("Hearthwood Market") == "Talia owes me 5 gold" and GameState.place_note("The Old Chapel") == "", "a place note was not kept")
	GameState.set_place_note("Hearthwood Market", " ")
	assert(not GameState.state["world"]["place_notes"].has("Hearthwood Market"), "a cleared note is still stored")
	# AT-17: one tavern per town. Every shipped tavern in a town's region is the one
	# on that town's map, and no two towns claim the same one.
	for tw_world in Rules.builtin_worlds():
		GameState.character = {"id": "dm-new-trouble", "world_id": str(tw_world["id"])}
		GameState.state = {"world": {}}
		LocalMap.forget()
		var claimed := {}
		for tp in GameState.places():
			if not LocalMap.TOWN_KINDS.has(str(tp.get("kind", ""))):
				continue
			var own := GameState.tavern_of(str(tp["name"]))
			var pours: Array = LocalMap.for_place(str(tw_world["id"]), str(tp["name"]), str(tp["kind"])).trades.filter(func(t): return t["kind"] == "tavern")
			assert(own == "" or (pours.size() == 1 and str(pours[0]["name"]) == own), "%s has a second tavern beside %s: %s" % [tp["name"], own, pours])
			assert(own == "" or not claimed.has(own), "two towns claim %s" % own)
			claimed[own] = true
		for tv in GameState.places():
			if str(tv.get("kind", "")) == "tavern" and GameState.places().any(func(q): return LocalMap.TOWN_KINDS.has(str(q.get("kind", ""))) and q.get("region") == tv.get("region")):
				assert(claimed.has(str(tv["name"])), "%s stands beside a town that does not know it" % tv["name"])
				print("one tavern: %s / %s" % [tw_world["id"], tv["name"]])
	LocalMap.forget()
	GameState.character = _nt_char
	GameState.state = _nt_state
	# THE EXAMPLE IS NOT THE STORY. With "press-gangs are taking men off the quay" as
	# the [[trouble]] example, 8 of 16 calm turns told the player about press-gangs —
	# an inland market town included. A placeholder took that to 0 of 8.
	assert(not Composer.PROTOCOL.contains("press-gang"),
		"the [[trouble]] example is concrete again - the narrator tells it as news in every town")
	GameState.state.erase("world")

	# ── The first-run tutorial ───────────────────────────────────────────────
	# Fires once per player, survives a reset, and is actually WIRED.
	GameState.coach_reset()
	assert(GameState.coach_once("probe"), "a first-time hint fires the first time")
	assert(not GameState.coach_once("probe"), "...and never again")
	assert(GameState.coach_once("probe2"), "each beat is taught on its own")
	GameState.coach_reset()
	assert(GameState.coach_once("probe"), "Settings can bring the hints back")
	GameState.coach_reset()

	# The lesson from the Atlas roads check: `src.find("_coach(")` matches the
	# FUNCTION DEFINITION too, so deleting every call site still passes. Count
	# lines whose stripped form STARTS a call, and require the four beats by key.
	var gsrc := FileAccess.get_file_as_string("res://scripts/game.gd")
	assert(gsrc != "", "game.gd is readable")
	var calls := 0
	for raw in gsrc.split("\n"):
		if raw.strip_edges().begins_with("_coach("):
			calls += 1
	assert(calls >= 4, "every teaching beat is wired, not merely defined (found %d)" % calls)
	# `_coach("<key>"` cannot match `func _coach(key: String`, so this is exact.
	for beat in ["check", "combat", "travel", "contract"]:
		assert(gsrc.contains("_coach(\"%s\"" % beat), "the '%s' beat is taught" % beat)
	# A hint nobody can replay is a bug for the second player on one machine.
	var msrc := FileAccess.get_file_as_string("res://scripts/main_menu.gd")
	assert(msrc.contains("coach_reset()"), "Settings can replay the hints")

	# ── THE GROUND IS DATA, AND THE PINS STAND ON IT ─────────────────────────
	#
	# The chart used to be an SDXL painting and the road router read terrain back
	# out of its PIXELS. Measured 2026-08-26: that gave Neon Spire a cost field
	# 73.2 % "expensive" (night shadow read as mountain) while finding 0.2 % water
	# in a world whose prompt asks for canals, and three of the twenty authored
	# pins stood in open water — `Your Apartment` at wet=1.00.
	#
	# Nothing ever compared a pin against the ground beneath it, so nothing could
	# fail. These are the comparisons.
	for fam in WorldSkin.FAMILIES.keys():
		# THE RENDERER MUST NOT CONTRADICT THE WORLD'S STATED GROUND. One natural
		# ramp for all eight families drew Neon Spire — "dense city blocks and
		# arterial roads" in CHART_GROUND's own words — as grass and hills, which
		# is PY-26 relocated from the prompt into the shader.
		assert(WorldTerrain.PAPER.has(fam),
			"WorldTerrain.PAPER has no colours for the '%s' family - its chart would render in fantasy green whatever Art.CHART_GROUND says it is" % fam)
		for role in ["paper", "dark", "ink", "land"]:
			assert(WorldTerrain.PAPER[fam].has(role),
				"WorldTerrain.PAPER['%s'] is missing '%s' - the shader would take the previous world's colour for it" % [fam, role])
		assert(WorldTerrain.GROUND.has(fam),
			"WorldTerrain.GROUND has no ground for the '%s' family - it would silently fall back to fantasy, which is how a megacity got a river valley (PY-26)" % fam)
	var _seen_terrain := 0
	for w in Rules.builtin_worlds():
		var twid := str(w.get("id", ""))
		if twid == "":
			continue
		WorldTerrain.forget(twid)
		var ter := WorldTerrain.for_world(twid)
		_seen_terrain += 1
		var wf := ter.water_fraction()
		assert(wf > 0.001 and wf < 0.999,
			"%s terrain is degenerate (%.1f%% water) - all-land or all-sea passes every other check for the wrong reason" % [twid, wf * 100.0])
		# THE BUG ITSELF: a place standing somewhere its kind cannot stand.
		for l in Rules.world_locations(twid):
			if not (l is Dictionary) or not (l.has("x") and l.has("y")):
				continue
			var lc := ter.cell_of(Vector2(float(l["x"]), float(l["y"])))
			var lk := str(l.get("kind", ""))
			var lclass: String = ["deep", "shoal", "coast", "plain", "hill", "peak"][ter.klass(lc)]
			assert(ter.suits(lk, lc),
				"%s: '%s' (%s) stands on %s - the seed search failed to find ground that suits the authored pins" % [
					twid, str(l.get("name", "")), lk, lclass])
			# SCORE, NOT JUST `suits`. Asserting only `suits` is asserting "not
			# drowned", which the very first candidate seed satisfies for every
			# pin - so the check passed while Hearthwood Market, a shop, sat on a
			# glacier at score 0.00. The bug was never that pins were underwater;
			# it was that nothing compared a pin to the ground at all.
			assert(ter.score(lk, lc) > 0.15,
				"%s: '%s' (%s) scores %.2f on %s - possible ground, but not ground of its kind; the seed search is not searching" % [
					twid, str(l.get("name", "")), lk, ter.score(lk, lc), lclass])
		# DETERMINISM. The Atlas, the minimap and the compiler each ask for this
		# world's ground separately; if two calls disagree, the pins and the paper
		# disagree, which is the whole defect being fixed here.
		WorldTerrain.forget(twid)
		var ter_again := WorldTerrain.for_world(twid)
		assert(ter_again.seed_used == ter.seed_used and is_equal_approx(ter_again.sea, ter.sea),
			"%s terrain is not deterministic - two calls gave seeds %d and %d" % [twid, ter.seed_used, ter_again.seed_used])
	assert(_seen_terrain >= 6, "only %d worlds had terrain built - the loop went blind" % _seen_terrain)
	# A PLACE WITH NO AUTHORED COORDINATES IS PLACED BY THE GROUND, NOT BY A HASH.
	#
	# `Rules.place_position` was `hash(name)` on a ring: deterministic, which was
	# the point, and blind to the world. Saltmarsh is 46 % sea and positioned all
	# three of its places that way, so each had roughly a 2-in-5 chance of
	# standing in open water - the same way every playthrough, since the hash
	# never changes.
	var _char_was = GameState.character
	for w2 in Rules.builtin_worlds():
		var ter_wid := str(w2.get("id", ""))
		if ter_wid == "":
			continue
		GameState.character = {"id": "dm-selfcheck", "world_id": ter_wid}
		var ter_g := WorldTerrain.for_world(ter_wid)
		var occupied := {}
		var searched := 0
		for l in GameState.places():
			if not (l is Dictionary) or not (l.has("x") and l.has("y")):
				continue
			var ter_cell := ter_g.cell_of(Vector2(float(l["x"]), float(l["y"])))
			var ter_kind := str(l.get("kind", ""))
			var ter_name := str(l.get("name", ""))
			# TWO PINS ON ONE CELL. The tie-break is hashed per (name, cell)
			# instead of a spacing pass over already-placed pins, because a
			# spacing term makes the answer depend on what else has been placed
			# and that is what stops it being memoisable - and it must be
			# memoisable, since mini_map._draw calls places() every frame. This
			# assertion is the property that spacing pass would have bought.
			var ter_ck := "%d,%d" % [ter_cell.x, ter_cell.y]
			assert(not occupied.has(ter_ck),
				"%s: '%s' and '%s' stand on the same cell %s - the placement tie-break has stopped spreading them" % [
					ter_wid, str(occupied.get(ter_ck, "")), ter_name, ter_ck])
			occupied[ter_ck] = ter_name
			assert(ter_g.suits(ter_kind, ter_cell),
				"%s: '%s' (%s) was placed on %s" % [ter_wid, ter_name, ter_kind,
					["deep", "shoal", "coast", "plain", "hill", "peak"][ter_g.klass(ter_cell)]])
			# A SEARCHED place must land WELL, not merely legally. An authored pin
			# is what it is and the terrain fits around it; a place the engine
			# positions itself has no excuse for poor ground.
			var authored := false
			for al in Rules.world_locations(ter_wid):
				if al is Dictionary and al.has("x") and str(al.get("name", "")) == ter_name:
					authored = true
			if not authored:
				searched += 1
				assert(ter_g.score(ter_kind, ter_cell) > 0.5,
					"%s: '%s' (%s) was SEARCHED for and still only scores %.2f on %s - the search is not reading the ground" % [
						ter_wid, ter_name, ter_kind, ter_g.score(ter_kind, ter_cell), ["deep", "shoal", "coast", "plain", "hill", "peak"][ter_g.klass(ter_cell)]])
		assert(occupied.size() > 0, "%s placed no pins at all - places() went blind" % ter_wid)
	GameState.character = _char_was

	# ── AT-6: KNOWING OF A PLACE IS NOT HAVING BEEN THERE ────────────────────
	#
	# Fog was two-state and the table rule said so: "the map hides what you
	# haven't walked". In a game narrated by an LLM that produces one specific,
	# severe failure — the GM says "word reaches you of the Sunken Fort", the
	# player opens the Atlas, and there is no such place. The map calls the
	# narrator a liar.
	#
	# Unlike the two rows below this, these are BEHAVIOURAL: hear_of/heard_of/
	# visited are pure data, so the states can be driven and read directly.
	var _fog_char = GameState.character
	var _fog_state = GameState.state
	GameState.character = {"id": "dm-fog", "world_id": "embervale"}
	GameState.state = {"world": {"here": "", "seen": [], "heard": []}}
	assert(not GameState.heard_of("Nowhere At All"), "an unmentioned place is not heard of")
	assert(not GameState.visited("Nowhere At All"), "an unmentioned place is not visited")
	GameState.hear_of("The Sunken Fort")
	assert(GameState.heard_of("The Sunken Fort"),
		"a place the tale NAMED is not on the chart - this is the exact contradiction AT-6 exists to end")
	assert(not GameState.visited("The Sunken Fort"),
		"hearing of a place must not count as having stood in it, or there are two states again")
	# VISITING IMPLIES HEARING OF, and this is the row that matters most.
	# Every save written before `heard` existed carries a `seen` list and no
	# `heard` at all. A place the player has STOOD IN must never come back as a
	# rumour because the format changed underneath them.
	GameState.state = {"world": {"here": "", "seen": ["Gallows Quay"]}}
	assert(GameState.visited("Gallows Quay"), "a seen place is visited")
	assert(GameState.heard_of("Gallows Quay"),
		"an OLD SAVE with `seen` and no `heard` demoted a visited place back to a rumour")
	# `here` counts on its own: a tale can open somewhere before anything is
	# written to either list.
	GameState.state = {"world": {"here": "The Ember & Oak", "seen": []}}
	assert(GameState.visited("The Ember & Oak") and GameState.heard_of("The Ember & Oak"),
		"where the player is STANDING must be the most known place on the chart")
	GameState.character = _fog_char
	GameState.state = _fog_state

	# ── AT-5 / AT-6: THE LOCAL TIER, AND FOG THAT LEAVES A CHOICE ────────────
	#
	# AT-3 cut this and was right to at the time: "a street tier would mean
	# inventing the data and then painting it". Both halves died with the painted
	# chart — the data is generated and there is nothing to paint.
	var _loc_char = GameState.character
	var _loc_state = GameState.state
	GameState.character = {"id": "dm-local", "world_id": "saltmarsh"}
	GameState.state = {"world": {"here": "", "seen": [], "heard": []}}
	LocalMap.forget()
	var town := LocalMap.for_place("saltmarsh", "Gallows Quay", "settlement")
	var barrow := LocalMap.for_place("fimbulreach", "The Barrow-Field", "ruin")
	assert(town.settled and not barrow.settled,
		"a settlement is settled and a ruin is not - the whole fog rule hangs off this")
	for lm in [town, barrow]:
		assert(lm.nodes.size() >= 4, "%s generated only %d rooms" % [lm.place, lm.nodes.size()])
		assert(not lm.edges.is_empty(), "%s generated no ways between its rooms" % lm.place)
		# EVERY ROOM REACHABLE FROM THE WAY IN. A node with no edge is a room the
		# player can see and never enter, which reads as a broken map.
		var seen_idx := {0: true}
		var queue := [0]
		while not queue.is_empty():
			var cur: int = queue.pop_front()
			for nb in lm.exits_of(cur):
				if not seen_idx.has(nb):
					seen_idx[nb] = true
					queue.append(nb)
		assert(seen_idx.size() == lm.nodes.size(),
			"%s: %d of %d rooms are cut off from the entrance" % [
				lm.place, lm.nodes.size() - seen_idx.size(), lm.nodes.size()])
		# Unique names: the fog lists are lists of NAMES, so a duplicate would
		# reveal two rooms at once.
		var names := {}
		for nd in lm.nodes:
			var nn := str(nd.get("name", ""))
			assert(not names.has(nn), "%s has two rooms called '%s'" % [lm.place, nn])
			names[nn] = true
	# AT-17: A TRADE HAS A PROPER NAME. "The Tavern" lost to a chart tavern's
	# proper name in the real narrator's reply — a role word is not a place.
	assert(not town.trades.is_empty(), "Gallows Quay sells nothing - the trade-name checks below would pass vacuously")
	var owners := {}
	for t in town.trades:
		var who := str(t["name"]).get_slice("'s ", 0)
		if str(t["name"]).contains("'s "):
			assert(not owners.has(who), "%s has two trades run by %s - one family, two shops, and the narrator cannot tell which is meant" % [town.place, who])
			owners[who] = true
		assert(str(t["name"]) != "The %s" % t["word"],
			"%s's %s is called '%s' - a role word, which the narrator cannot tell from any other %s" % [town.place, t["kind"], t["name"], t["word"]])
		assert(town.brief().contains("%s (%s)" % [t["name"], t["word"]]),
			"the brief names %s without saying it is a %s" % [t["name"], t["word"]])
	for k in WorldSkin.TRADE_KEYS:
		assert(int(WorldSkin._SIGN_TRADES.has(k)) + int(WorldSkin._CIVIC_TRADES.has(k)) + int(WorldSkin._OWNER_TRADES.has(k)) == 1,
			"trade '%s' is in %s naming styles - it needs exactly one" % [k, "no" if not (WorldSkin._SIGN_TRADES + WorldSkin._CIVIC_TRADES + WorldSkin._OWNER_TRADES).has(k) else "two"])
	for fam in WorldSkin.FAMILIES:
		var sg: Dictionary = WorldSkin.SIGNS.get(fam, {})
		for part in ["adj", "noun", "folk"]:
			assert(sg.get(part) is Array and not (sg[part] as Array).is_empty(),
				"world family '%s' has no '%s' words for trade names - it would borrow fantasy's" % [fam, part])
		var titles := {}
		for tw in ["Ashby", "Brack", "Corve", "Dunmere", "Eskholm", "Fallow"]:
			titles[WorldSkin.trade_title(fam, "tavern", tw)] = true
		assert(titles.size() > 2, "family '%s' gives six towns %d tavern name(s) - the seed is not reaching the name" % [fam, titles.size()])
	# A FRIENDLY TOWN IS NEVER FOGGED. People live there, there is signage, and
	# you can ask; fogging one means walking it to reveal streets, which is
	# busywork wearing exploration's clothes.
	for i in town.nodes.size():
		assert(town.state_of(i, 0, []) > 0,
			"'%s' in a SETTLED place is hidden - a town you have just walked into is not a dungeon" % str(town.nodes[i]["name"]))
	# ...and the DRAWING has to honour that. The screen treats state 1 as "a
	# doorway, not a room" — right for a barrow, wrong for a town, where the
	# footer promises "every street in sight". The first version drew five
	# unnamed rings under that promise.
	var pm_src := FileAccess.get_file_as_string("res://scenes/ui/place_map.gd")
	# A COASTAL TOWN MUST DRAW ITS WATER. The shore block was deleted by a
	# careless slice while removing something next to it, and Gallows Quay — a
	# QUAY — rendered landlocked. Nothing failed; the shot simply had no sea in
	# it, and only looking caught it.
	assert(pm_src.contains("lm.water_dir") and pm_src.contains("draw_colored_polygon(pts"),
		"place_map no longer draws the shore - a coastal town renders landlocked and nothing else notices")
	assert(pm_src.contains("if lm.settled:"),
		"place_map draws every un-walked room the same way - a settled place must still show its names, or the map contradicts its own footer")
	# A BARROW IS. And the fog must leave a CHOICE: standing in a room scouts the
	# rooms it opens onto. Reveal only where you are and exploring is a random
	# walk; reveal the neighbours and the player picks between visible options.
	var hidden := 0
	for i in barrow.nodes.size():
		if barrow.state_of(i, 0, []) == 0:
			hidden += 1
	assert(hidden > 0, "an UNSETTLED site hides nothing - fog is not applying where it should")
	for nb in barrow.exits_of(0):
		assert(barrow.state_of(nb, 0, []) == 1,
			"standing at the way in does not scout what it opens onto - exploring is a coin flip")
	assert(barrow.state_of(0, 0, []) == 2, "the room the player is standing in is not known")
	# PERMANENCE: a room walked stays known after moving on.
	var far := barrow.nodes.size() - 1
	assert(barrow.state_of(far, 0, [str(barrow.nodes[far]["name"])]) == 2,
		"a room already walked came back as unknown - fog is re-shrouding, which is an RTS convention")
	# DETERMINISM, the same rule the terrain follows: the Atlas, the screen and
	# any bake must each get the same town.
	LocalMap.forget()
	var town2 := LocalMap.for_place("saltmarsh", "Gallows Quay", "settlement")
	assert(town2.nodes.size() == town.nodes.size()
		and str(town2.nodes[0]["name"]) == str(town.nodes[0]["name"]),
		"the same place generated two different towns")
	GameState.character = _loc_char
	GameState.state = _loc_state

	var wm_src := FileAccess.get_file_as_string("res://scenes/ui/world_map.gd")

	# AT-7 / AT-8 — THE ATLAS READS WHAT THE PLACES ACTUALLY CARRY.
	#
	# `shop` sat on every place for the life of the project and `world_map.gd`
	# never once read it: "shop" appeared there only as a KIND, so a settlement
	# with a keeper behind a counter drew the same mark as one without. Regions
	# had the same shape of bug — real in the data, drawn as floating text.
	#
	# THESE ARE MECHANISM CHECKS AND THAT IS WORTH SAYING. They prove the Atlas
	# still ASKS for the field, not that what it draws is right; judging a badge
	# or a border is `screen_shots` work. They would not have caught the original
	# defect either, because the original defect was that nobody looked. What they
	# do catch is the field being quietly dropped again in a refactor.
	assert(wm_src.contains("l.get(\"shop\"") or wm_src.contains("get(\"shop\", \"\")"),
		"world_map.gd no longer reads a place's `shop` field - trade is invisible on the chart again (AT-7)")
	assert(wm_src.contains("region_at") and wm_src.contains("region_of"),
		"world_map.gd stopped handing its places' regions to the ground - regions are back to floating text (AT-8)")
	# EVERY FAMILY HAS EXACTLY ONE KIND OF MAP: a city, painted country, or space.
	# One with none would draw bare city ground with nothing on it.
	var wm_class = load("res://scenes/ui/world_map.gd")
	for fam3 in WorldSkin.FAMILIES:
		var maps := int(wm_class.MapCity.STYLE.has(fam3)) + int(wm_class.MapLand.LOOK.has(fam3)) + int(fam3 == "space")
		assert(maps == 1, "the '%s' family has %d kinds of map, not one" % [fam3, maps])
		assert(wm_class.MapCity.STYLE.has(fam3) or wm_class.MapPlace.PAINT.has(fam3),
			"places in a '%s' world have no picture" % fam3)
	# ONE FACE AND ONE SYMBOL SET ACROSS BOTH TIERS. `place_map` carried its own
	# `_draw_mark` with four shapes of its own before `MapInk` existed, and the
	# Atlas lettered in the theme default while the reference is a book map. Two
	# tiers of one atlas that letter differently read as two documents.
	var pm2_src := FileAccess.get_file_as_string("res://scenes/ui/place_map.gd")
	for pair in [[wm_src, "world_map"], [pm2_src, "place_map"]]:
		var src2: String = pair[0]
		assert(src2.contains("Ui.display"),
			"%s letters in its own font instead of Ui.display - the two map tiers must read as one document" % str(pair[1]))
		assert(src2.contains("MapInk."),
			"%s draws its own marks instead of MapInk - two answers to what a ruin looks like is how a legend stops describing the map" % str(pair[1]))
		assert(not src2.contains("get_theme_default_font()"),
			"%s fell back to the theme default font" % str(pair[1]))

	# AT-6, the drawing half: no question-mark cloud. A "?" is a promise, and a
	# point-crawl has no surface to sweep — a place either has a pin or it does
	# not — so clouds would import a busywork failure this design cannot produce.
	assert(not wm_src.contains("var q := \"?\""),
		"the Atlas is drawing question marks for unknown places again (AT-6)")
	assert(wm_src.contains("_state_of") and wm_src.contains("HEARD"),
		"world_map.gd has lost the heard-of state - fog is back to two states")
	# ...and the feature must have something to show, or it is dead code that
	# passes every grep. At least one shipped world has to carry a trader.
	var traders := 0
	for tw in Rules.builtin_worlds():
		for tl in Rules.world_locations(str(tw.get("id", ""))):
			if tl is Dictionary and str(tl.get("shop", "")) != "":
				traders += 1
	assert(traders > 0,
		"no shipped world has a place with a `shop` - the trade badge can never appear, so nothing would notice it breaking")

	# NOTHING READS TERRAIN OUT OF A PAINTING.
	#
	# `world_map._ensure_land` used to open chart.png and call blue "water" and
	# dark "steep". That is a colour heuristic over generated art, and it was
	# wrong in the way generated art is always wrong to read: Neon Spire's neon
	# strips became rivers, its night became mountains, and the top of every plate
	# was sky, because the plates are oblique illustrations with a horizon rather
	# than maps.
	#
	# This is a grep, and a grep is the honest shape here — the invariant is
	# literally a statement about what this file may touch, not a proxy for one.
	assert(wm_src != "", "world_map.gd is missing")
	for forbidden in ["get_pixel(", "get_image("]:
		assert(not wm_src.contains(forbidden),
			"world_map.gd calls %s - the road router is reading terrain out of the painting again (AT-4, and Invariants.md)" % forbidden)
	# ...and it must still be routing over SOMETHING, or the grep above passes on
	# a file that simply draws straight lines.
	assert(wm_src.contains("WorldTerrain.for_world"),
		"world_map.gd no longer asks WorldTerrain for its ground - roads have quietly gone back to straight lines")

	# ROUGH GROUND COSTS WHAT ITS WORLD'S RELIEF SAYS IT COSTS.
	#
	# This first compared MEAN cost across two whole worlds - and that check was
	# worthless, proven by mutation: hardcoding the HILL and PEAK constants so
	# `relief` no longer entered `cost()` at all left SELF-CHECK OK. The mean is
	# dominated by how much water and high country each world has, which
	# `_classify` decides, so the assertion was re-testing `_classify` (already
	# covered above) and saying nothing about `cost`.
	#
	# The claim `cost()` actually makes is per-class: the SAME kind of ground is
	# dearer in a world with more relief. So compare like with like.
	var _class_cost := func(wid2: String, want: int) -> float:
		var t2 := WorldTerrain.for_world(wid2)
		for yy in WorldTerrain.H:
			for xx in WorldTerrain.W:
				if t2.klass(Vector2i(xx, yy)) == want:
					return t2.cost(Vector2i(xx, yy))
		return -1.0
	# INK MUST READ ON ITS PAPER. The stock is per family and hand-picked, so the
	# one thing that can silently go wrong is a pairing nobody can read — pale ink
	# on pale vellum, or dark ink on a dark blueprint. Contrast is checkable where
	# taste is not, and below it the map is unusable.
	#
	# THROUGH `Ui.contrast_ratio`, not a hand-rolled one. The first version of
	# this computed luminance from `Color.get_luminance()`, which works on
	# GAMMA-ENCODED channels and is not the WCAG formula — it failed the fantasy
	# stock at "3.9:1" when the real ratio is 9.0:1. The repo already had the
	# right function, used by the palette checks a few hundred lines up, and
	# reaching past it to write a second one is how two answers to one question
	# get into a codebase.
	for fam2 in WorldTerrain.PAPER.keys():
		var ink_paper := Color(str(WorldTerrain.PAPER[fam2]["paper"]))
		var ink_ink := Color(str(WorldTerrain.PAPER[fam2]["ink"]))
		var got_ratio := Ui.contrast_ratio(ink_ink, ink_paper)
		assert(got_ratio >= Ui.TEXT_MIN,
			"'%s' draws %s ink on %s paper - %.1f:1, under the %.1f:1 the rest of this game is held to" % [
				fam2, ink_ink.to_html(false), ink_paper.to_html(false), got_ratio, Ui.TEXT_MIN])

	var city_hill: float = _class_cost.call("neonspire", WorldTerrain.HILL)
	var fjord_hill: float = _class_cost.call("fimbulreach", WorldTerrain.HILL)
	assert(city_hill > 0.0 and fjord_hill > 0.0,
		"no hill found in neonspire (%.2f) or fimbulreach (%.2f) - the class search went blind" % [city_hill, fjord_hill])
	assert(city_hill < fjord_hill * 0.8,
		"a rise in a megacity costs %.2f and one in a fjord world %.2f - relief has stopped driving cost()" % [city_hill, fjord_hill])

	print("SELF-CHECK OK")
	get_tree().quit(0)


## The first surface-override material on any mesh the doll is currently
## WEARING. Walked rather than looked up by path, because the holder's shape is
## ModularDoll's business and a test that hardcodes it breaks on every rig swap
## while proving nothing about the dye.
##
## Scoped to the worn pieces, not the whole doll: once hidden-surface removal
## landed, the BODY carries an override too, and walking everything found the
## skin's mask material first and asserted the dye against it.
## Give the hero the turn (`fresh` = a new one, with a new action and new legs).
func _hero_turn(fresh := false) -> void:
	if fresh:
		Combat.next_turn()
	while str(Combat.current(Combat.data()).get("id", "")) != "pc":
		Combat.next_turn()


## Two foes and the hero on bare open ground, exactly where the rule needs them.
## BT-23: a blast goes through a wall it is strong enough for, and no other.
func _check_breaking() -> void:
	GameState.sheet()["spells"].append({"name": "Fireball", "level": 3})
	var wall_off := func(floor_role: String):
		_stage([4, 5], {"Goblin": [8, 5], "Ogre": [12, 5]})
		var c := Combat.data()
		for k in c["cells"]:
			c["cells"][k] = floor_role
		for y in Combat.MAP_ROWS:
			c["edges"]["10,%d,W" % y] = "wall"
		Combat.save(c)
	var pow_at := func(rolled: int) -> int: return int(Combat._shatter("Fireball", Combat.blast("Fireball", [9, 5]), rolled)["n"])
	assert(Combat.TOUGH["wood"] < Combat.TOUGH["brick"] and Combat.TOUGH["stone"] < Combat.TOUGH["concrete"] and Combat.TOUGH["concrete"] < Combat.TOUGH["steel"])
	wall_off.call("wood_floor")
	assert(not Combat.blast("Fireball", [9, 5])["hit"].has("Ogre"), "a wall that stands keeps the fire out")
	assert(pow_at.call(9) == 0, "nine points of fire do not break timber")
	assert(pow_at.call(10) > 0, "ten do")
	var few := Combat.edges().values().count("breach")
	assert(Combat.can_step([9, 5], [10, 5]) and Combat.has_los([8, 5], [12, 5]) and Combat.blast("Fireball", [9, 5])["hit"].has("Ogre"), "a hole to walk, see and burn through")
	wall_off.call("wood_floor")
	pow_at.call(30)
	assert(Combat.edges().values().count("breach") > few, "a stronger blast opens a wider hole")
	wall_off.call("stone_floor")
	assert(pow_at.call(30) == 0 and pow_at.call(32) > 0, "stone wants a stronger one")
	# Cast for real, with nobody in sight: out through the wall, and half of it for the ogre.
	wall_off.call("wood_floor")
	Combat.combatant("Goblin")["hp"] = 0
	var out := Combat.player_blast("Fireball", [9, 5])
	assert(bool(out["spent"]) and int(out.get("broke", 0)) > 0 and str(out["msg"]).contains("timber wall") and str(out["msg"]).contains("Ogre"), str(out["msg"]))
	assert(is_equal_approx(Combat.dice_odds(2, 6, 0, 12), 1.0 / 36.0) and Combat.dice_odds(8, 6, 0, 8) > 0.999)


## BT-24: the storyteller hears what the dice decided, not the dice.
func _check_plain_blows() -> void:
	for p in [["✦ *You cast **Fire Bolt** at the Goblin — d20 10 +5 = **15** vs AC 14 (+2 cover) → **10 fire damage** — **the Goblin falls!**.*", "You cast the spell Fire Bolt at the Goblin (it hits: a deep fire wound) — the Goblin falls!."],
			["*The Goblin hits you for **3 damage** (5/8 left).*", "The Goblin hits you (it hits: a light wound)."],
			["*The Goblin swings its Club — d20 4 +3 = 7 vs AC 14 → misses.*", "The Goblin swings its Club (it misses)."]]:
		assert(Composer.plain_blow(p[0]) == p[1], Composer.plain_blow(p[0]))
	assert(Composer.one_breath("\"It lands. He reels! Then more.\"\n\nAnd more.") == "It lands. He reels!")
	assert(Composer.one_breath("cut off in the mid") == "")


## BT-20: the game has one way out, and it waits for the model.
func _check_way_out() -> void:
	for dir in ["autoload", "scripts", "scenes/ui", "scenes/forge", "scenes/combat"]:
		for f in DirAccess.get_files_at("res://" + dir):
			if f.ends_with(".gd") and not f in ["local_gm.gd", "world_compiler.gd"]:      # that one is --mf-worlds, with no model
				for line in FileAccess.get_file_as_string("res://%s/%s" % [dir, f]).split("\n"):
					assert(not line.get_slice("#", 0).contains("get_tree().quit("), "%s/%s closes the game under the model's feet: use LocalGM.quit()" % [dir, f])


## BT-18: three of a kind are told apart by a mark, and stay what they are.
func _check_marks() -> void:
	var names := {}
	for i in 6:
		names[Combat.one_of("Thug", i)] = true
	assert(names.size() == 6 and Combat.one_of("Thug", 0) == Combat.one_of("Thug", 0), "two thugs share a name")
	for e in Rules.bestiary:
		var nm := str(e["name"])
		for mark in Combat.MARKS:
			var one := "%s %s" % [mark, nm]
			assert(Combat._kind_of({"name": one}) == nm and Combat.bestiary_for(one).get("name") == nm and Combat.traits_of(one) == Combat.traits_of(nm), "a %s is no longer a %s" % [one, nm])


## BT-16: threats, mercy and giving up.
func _check_words() -> void:
	for w in [["Surrender and I'll let you live!", "spare"], ["Drop your weapons and nobody else has to die", "spare"], ["I offer them mercy", "spare"], ["I tell him he can still walk away", "spare"], ["I'll spare your life", "spare"],
			["Drop the knife or I'll gut you!", "threaten"], ["I threaten the bandit", "threaten"], ["Give it up, you're next", "threaten"], ["Run while you can!", "threaten"], ["I try to intimidate them", "threaten"],
			["I surrender", "give up"], ["I drop my sword and put my hands up", "give up"], ["Please don't kill me, take my gold", "give up"],
			["I swing at his legs", ""], ["I run to the door", ""], ["I look for a way out", ""], ["Hold on, Talia!", ""], ["I leave my cover and shoot", ""]]:
		assert(Tags.words_of(w[0]) == w[1], "\"%s\" is heard as '%s'" % [w[0], Tags.words_of(w[0])])
	var was := GameState.state.duplicate(true)
	var s := GameState.sheet()
	s.merge({"gold": 20, "level": 1, "xp": 0, "exhaustion": 0, "conditions": [], "hp": 24, "hpMax": 24, "abilities": {"STR": 16, "DEX": 10, "CON": 14, "INT": 10, "WIS": 10, "CHA": 10}, "profSkills": []}, true)
	GameState.set_sheet(s)
	var fresh := func():
		_stage([5, 5], {"Bandit 1": [7, 5], "Bandit 2": [8, 5], "Skeleton 1": [9, 5], "Wolf 1": [5, 8]})
		Combat._budget(Combat.data())["bonusUsed"] = false
	fresh.call()
	assert(Combat.words_dc("Skeleton 1", "threaten") == 0 and Combat.words_dc("Wolf 1", "spare") == 0 and Combat.words_dc("Wolf 1", "threaten") > 0, "you can bargain with a skeleton, or offer a wolf terms")
	var sure := Combat.words_dc("Bandit 1", "threaten")
	assert(Combat.words_dc("Bandit 1", "spare") > sure, "mercy means nothing from somebody who is not winning")
	Combat.combatant("Bandit 1")["hp"] = 50
	assert(Combat.words_dc("Bandit 1", "threaten") == sure - 6 and Combat.words_dc("Bandit 1", "spare") == sure - 6, "bleeding, it listens no better")
	Combat.combatant("pc")["hp"] = 5
	assert(Combat.words_dc("Bandit 1", "threaten") == sure - 2, "it does not smell your blood")
	Combat.combatant("pc")["hp"] = 0
	assert(Combat.words_why("Bandit 1", "threaten") != "", "the dying drive a bargain")
	var came := {}
	var odds := 0
	for i in 300:
		fresh.call()
		Combat.combatant("Bandit 1")["hp"] = 90
		odds = Combat.words_odds("Bandit 1", "spare")
		var gold := int(GameState.sheet()["gold"])
		var r := Combat.parley("Bandit 1", "spare")
		came[r["came"]] = int(came.get(r["came"], 0)) + 1
		assert(Combat.parley("Bandit 2", "spare").has("why"), "two speeches in one turn")
		Combat._budget(Combat.data())["bonusUsed"] = false
		assert(Combat.words_why("Bandit 1", "spare") != "", "asked again, with nothing changed")
		if r["came"] == "yields":
			assert(not Combat.positions().has("Bandit 1") and int(Combat._spoils()["gold"]) >= 2 and int(GameState.sheet()["gold"]) > gold, "it yielded and kept its purse")
		else:
			Combat.combatant("Bandit 1")["hp"] = 40
			assert(Combat.words_why("Bandit 1", "spare") == "", "worse off, and it still will not listen")
	assert(absf(int(came.get("yields", 0)) / 300.0 - odds / 100.0) < 0.12 and int(came.get("laughs", 0)) > 0 and not came.has("runs"), "the card says %d%%: %s" % [odds, came])
	print("  words: mercy to a hurt bandit works %d%% of the time: %s" % [odds, came])
	# Giving up: they take what a lost fight would, and no blood.
	fresh.call()
	assert(Combat.takes_surrender() == "Bandit", "nobody to give up to")
	assert(Combat.listener("You there, Bandit 2, drop it!", "threaten") == "Bandit 2" and Combat.listener("Drop it!", "threaten") == "Bandit 1", "the words went to somebody else")
	GameState.state = was


## BT-17: what a fight leaves behind, won or lost.
func _check_spoils() -> void:
	var was := GameState.state.duplicate(true)
	for w in [["Bandit", "coin"], ["Pirate", "coin"], ["Wererat", "coin"], ["Giant Rat", "meat"], ["Zombie Hound", "meat"], ["Scav Drone", "parts"], ["Slime", ""]]:
		assert(Combat.leaves_behind(w[0]) == w[1], "%s leaves %s" % [w[0], Combat.leaves_behind(w[0])])
	var s := GameState.sheet()
	s.merge({"gold": 0, "level": 1, "xp": 0, "exhaustion": 0, "conditions": []}, true)
	GameState.set_sheet(s)
	GameState.save_kind("inv", {"slots": 24, "items": [Rules.mk_item("Dagger"), Rules.mk_item("Fine Rope", "uncommon")], "equipped": {}})
	var things := 0
	for i in 200:
		_stage([5, 5], {"Bandit 1": [6, 5], "Wolf 1": [7, 5]})
		Combat.combatant("Bandit 1")["hp"] = 0
		Combat.combatant("Wolf 1")["hp"] = 0
		var sp: Dictionary = Combat._spoils()
		assert(int(sp["gold"]) >= 2 and int(sp["gold"]) <= 16 and sp["items"].any(func(it): return it["name"] == "Meat Cut"), "a bandit and a wolf left %s" % [sp])
		things += int(sp["items"].size() > 1)
	assert(things > 25 and things < 80, "%d of 200 bandits had something on them" % things)
	print("  spoils: a level 1 bandit leaves %.1f gold, and %d of 200 had a thing worth taking" % [int(GameState.sheet()["gold"]) / 200.0, things])
	# It got away with what it was carrying.
	_stage([5, 5], {"Bandit 1": [6, 5]})
	Combat.combatant("Bandit 1").merge({"hp": 0, "gone": true}, true)
	assert(int(Combat._spoils()["gold"]) == 0, "you robbed a bandit who had left")
	# Beaten: robbed, worn out, and hours later. Then you find another of them.
	s = GameState.sheet()
	s["gold"] = 31
	GameState.set_sheet(s)
	_stage([5, 5], {"Thug 1": [6, 5], "Thug 2": [7, 5]})
	GameState.save_kind("inv", {"slots": 24, "items": [Rules.mk_item("Dagger").merged({"id": "it-d"}, true), Rules.mk_item("Fine Rope", "uncommon")], "equipped": {"weapon": "it-d"}})
	s = GameState.sheet()
	s["hp"] = 0
	GameState.set_sheet(s)
	var r := Combat.finish(false)
	s = GameState.sheet()
	assert(int(s["hp"]) == 1 and int(s["gold"]) == 15 and int(s["exhaustion"]) == 1 and str(r["robbed"]).contains("16"), "robbed: %s" % [r])
	assert(GameState.inv()["items"].size() == 1 and str(GameState.inv()["items"][0]["name"]) == "Dagger", "they took what was in your hand")
	assert(Rules.hampered(s) and str(Rules.resolve_check({"ability": "DEX", "skill": "Stealth"}, s)["text"]).contains("dis"), "worn out, and rolling as if rested")
	assert(GameState.state["quests"].any(func(q): return q.has("taken") and str(q["status"]) == "active"), "nothing says how to get it back")
	assert(Chronicle.merge_quests(GameState.state["quests"], []).any(func(q): return q.has("taken")), "the narrator threw that quest away")
	assert(GameState.take_back("Goblin") == "" and GameState.take_back("Thug").contains("Fine Rope") and int(GameState.sheet()["gold"]) == 31 and GameState.take_back("Thug") == "", "not given back, or given twice")
	GameState.lay_low("pc")
	assert(GameState.on_loan() and not GameState.left_for_dead("Bandit").contains("took") and int(GameState.sheet()["gold"]) == 31, "robbed of the price of your life")
	GameState.state["world"].erase("fallen")
	# A wolf has no use for a purse, and whoever ran keeps theirs.
	for lost in [["Wolf", 0, 1], ["Bandit", 9, 0]]:
		s = GameState.sheet()
		s.merge({"exhaustion": 0, "hp": lost[1]}, true)
		GameState.set_sheet(s)
		_stage([5, 5], {lost[0]: [6, 5]})
		s = GameState.sheet()
		s["hp"] = lost[1]
		GameState.set_sheet(s)
		Combat.finish(false)
		assert(int(GameState.sheet()["gold"]) == 31 and int(GameState.sheet()["exhaustion"]) == lost[2], "%s: %s" % [lost, GameState.sheet()["gold"]])
	GameState.state = was


func _stage(pc: Array, foes: Dictionary, weapon := "Longsword") -> void:
	var bare := {}
	for x in Combat.MAP_COLS:
		for y in Combat.MAP_ROWS:
			bare["%d,%d" % [x, y]] = "snow"
	var who: Array = [{"id": "pc", "name": "Test", "hp": 24, "hpMax": 24, "ac": 12, "init": 30, "side": "ally", "conditions": []}]
	var pos := {"pc": pc}
	for nm in foes:
		who.append({"id": nm, "name": nm, "hp": 200, "hpMax": 200, "ac": 12, "init": 5, "side": "enemy", "conditions": []})
		pos[nm] = foes[nm]
	GameState.state["sheet"]["hp"] = 24
	GameState.state["inv"] = {"items": [{"id": "w", "name": weapon, "slot": "weapon"}], "equipped": {"weapon": "w"}}
	Combat.save({"active": true, "round": 1, "turn": 0, "combatants": who, "cells": bare, "edges": {}})
	Combat.save_positions(pos)


## Spells that hold their ground, the storm you can call on again, and the one that splits.
func _lasting_spells() -> void:
	var was: Dictionary = GameState.sheet().duplicate(true)
	GameState.state["sheet"].merge({"cls": "Wizard", "level": 9, "features": [], "feats": [], "subclass": "", "conditions": [], "hpMax": 200, "mana": 99999,
		"spells": ["Wall of Fire", "Spirit Guardians", "Call Lightning", "Insect Plague", "Scorching Ray", "Bless", "Spiritual Weapon", "Guiding Bolt"].map(func(n): return {"name": n, "level": Rules.spell_named(n)["level"]})}, true)
	var again := func(): Combat._budget(Combat.data())["attacksLeft"] = 1
	var to_turn := func(id: String):
		while str(Combat.current(Combat.data())["id"]) != id:
			Combat.next_turn()
	# A wall lies across your line of sight and has no gap in it, whichever way it runs.
	_stage([4, 5], {"Goblin": [12, 5], "Ogre": [16, 5]})
	assert(Combat.blast("Wall of Fire", [12, 5])["cells"].keys().all(func(k): return absi(int(str(k).get_slice(",", 0)) - 12) <= 1), "a wall you look straight at runs straight across, and burns a square to either side")
	for aim in [[12, 9], [10, 11], [14, 7], [7, 12]]:
		var cells: Dictionary = Combat.blast("Wall of Fire", aim)["cells"]
		for k in cells:
			var x := int(str(k).get_slice(",", 0))
			var y := int(str(k).get_slice(",", 1))
			for d in [-1, 1]:
				assert(not cells.has("%d,%d" % [x + 1, y + d]) or cells.has("%d,%d" % [x + 1, y]) or cells.has("%d,%d" % [x, y + d]), "you can slip through a slanting wall at %s" % k)
	# It burns whoever it goes up under, and again if they end their turn there. Once a turn.
	GameState.state["sheet"]["hp"] = 200
	var cast := Combat.player_blast("Wall of Fire", [12, 5])
	assert(bool(cast["spent"]) and Combat.holding() == "Wall of Fire" and int(Combat.combatant("Goblin")["hp"]) < 200 and int(Combat.combatant("Ogre")["hp"]) == 200, "the wall burns what it stands on: " + str(cast["msg"]))
	assert(str(Combat.burn("Goblin")["msg"]) == "", "...once in a turn")
	to_turn.call("Goblin")
	var hp := int(Combat.combatant("Goblin")["hp"])
	assert(str(Combat.burn("Goblin")["msg"]).contains("Wall of Fire") and int(Combat.combatant("Goblin")["hp"]) < hp and str(Combat.burn("Goblin")["msg"]) == "", "...and again on its own turn, if it stays")
	# Stepping through costs a burn, and what cannot afford one goes round.
	to_turn.call("Ogre")
	var w := Combat.walk("Ogre", [[16, 5], [15, 5], [14, 5], [13, 5], [12, 6]])
	assert(int(w["moved"]) == 4 and int(Combat.combatant("Ogre")["hp"]) < 200 and str(w["lines"]).contains("Wall of Fire"), "nobody walks through fire for nothing")
	_stage([4, 5], {"Goblin": [14, 5]})
	Combat.player_blast("Wall of Fire", [10, 5])
	to_turn.call("Goblin")
	Combat.combatant("Goblin")["hp"] = 1
	var gone := Combat.walk("Goblin", [[14, 5], [13, 5], [12, 5], [11, 5], [10, 5]])
	assert((bool(gone["fell"]) and Combat.cell_of("Goblin") == [11, 5] and bool(gone["won"])) or int(Combat.combatant("Goblin")["hp"]) == 1, "it falls where it burned, and that can win a fight")
	_stage([4, 2], {"Goblin": [12, 2]})
	Combat.player_blast("Wall of Fire", [10, 2])      # open at its lower end
	Combat.combatant("Goblin")["hp"] = 8
	assert(Combat.walks_into("Goblin", Combat.plan("Goblin")["path"]) < 0, "a goblin that would burn to death looks for the end of the wall")
	Combat.combatant("Goblin")["hp"] = 2000
	assert(not Combat.plan("Goblin")["path"].is_empty(), "...and a troll does not stand and wait")
	assert(Combat.walks_into("pc", Combat.pc_route([8, 2])["path"]) < 0, "you are not led through your own fire")
	# Shoved into it.
	Combat.save_positions({"pc": [7, 5], "Goblin": [8, 5]})
	assert(Combat.walks_into("Goblin", [[8, 5]] + Combat.pushed([7, 5], "Goblin")["path"]) == 1, "you can shove one into your own fire")
	# Pain can end it.
	assert(str(Combat._hurt_pc(999)["lost"]).contains("Wall of Fire") and Combat.zones().is_empty() and Combat.hot("Goblin").is_empty(), "down, and the fire is out")
	# Spirits go where you go, know their friends, and slow what they burn.
	_stage([4, 5], {"Goblin": [8, 5]})
	Combat.data()["combatants"].append({"id": "cmp0", "name": "Kara", "hp": 200, "hpMax": 200, "ac": 12, "init": 5, "side": "ally", "conditions": []})
	Combat.save_positions(Combat.positions().merged({"cmp0": [5, 5]}, true))
	assert(bool(Combat.player_blast("Spirit Guardians", [4, 5])["spent"]) and int(Combat.combatant("Goblin")["hp"]) == 200, "you may raise them with nobody near")
	assert(Combat.hot("cmp0").is_empty() and Combat.hot("pc").is_empty() and not Combat.hot("Goblin").has(Vector2i(8, 5)), "they know their friends")
	Combat.save_positions(Combat.positions().merged({"pc": [6, 5]}, true))
	assert(Combat.hot("Goblin").has(Vector2i(8, 5)), "...and come along")
	to_turn.call("Goblin")
	for i in 60:
		Combat.zones()[0]["burnt"].clear()
		Combat.combatant("Goblin")["hp"] = 200
		Combat.burn("Goblin")
		if Combat.has_cond("Goblin", "slowed"):
			break
	assert(Combat.has_cond("Goblin", "slowed"), "whoever fails is slowed")
	# The storm answers every turn and is paid for once.
	_stage([4, 5], {"Goblin": [12, 5]})
	assert(bool(Combat.player_blast("Call Lightning", [12, 5])["spent"]))
	var had := int(GameState.sheet()["mana"])
	assert(not bool(Combat.player_blast("Call Lightning", [12, 5])["spent"]), "one bolt a turn")
	again.call()
	hp = int(Combat.combatant("Goblin")["hp"])
	assert(Combat.would_end("Call Lightning") == "" and bool(Combat.player_blast("Call Lightning", [12, 5])["spent"]) and int(GameState.sheet()["mana"]) == had and int(Combat.combatant("Goblin")["hp"]) < hp and Combat.zones().size() == 1, "the second bolt is free")
	again.call()
	Combat.player_aid("Bless", "pc")
	assert(Combat.zones().is_empty() and not Combat.called("Call Lightning"), "another spell to keep up, and the storm is over")
	# BT-21: a spectral weapon keeps its card's word. A bonus action, your modifier, no
	# mana after the first blow, no trouble with a foe on top of you, and it outlasts Bless.
	_stage([4, 5], {"Ogre": [5, 5]})
	var ghost := Combat.forecast("pc", "Ogre", "Spiritual Weapon")
	var knack := Rules.spell_attack(GameState.sheet()) - Rules.prof_bonus(GameState.sheet())
	assert(int(ghost["lo"]) == 1 + knack and int(ghost["hi"]) == 8 + knack and str(ghost["mode"]) != "dis" and str(ghost["atk"]["type"]) == "force", "1d8+%d force: %s" % [knack, ghost])
	assert(bool(Combat.player_spell("Ogre", "Spiritual Weapon")["spent"]) and not Combat.spent(""), "it is a bonus action")
	had = int(GameState.sheet()["mana"])
	assert(not bool(Combat.player_spell("Ogre", "Spiritual Weapon")["spent"]), "one blow a turn")
	Combat.player_aid("Bless", "pc")
	had = int(GameState.sheet()["mana"])
	Combat._budget(Combat.data())["bonusUsed"] = false
	assert(Combat.called("Spiritual Weapon") and bool(Combat.player_spell("Ogre", "Spiritual Weapon")["spent"]) and int(GameState.sheet()["mana"]) == had and Combat.zones().size() == 1, "still there beside you, and free")
	# Guiding Bolt lights them up for the next attack, whoever makes it, and no longer.
	_stage([4, 5], {"Ogre": [9, 5]})
	for i in 40:
		again.call()
		Combat.player_spell("Ogre", "Guiding Bolt")
		if Combat.has_cond("Ogre", "outlined"):
			break
	Combat.shake_off("Ogre")
	assert(Combat.has_cond("Ogre", "outlined") and Combat.forecast("pc", "Ogre", "Guiding Bolt")["mode"] == "adv", "it burns through the foe's own turn")
	again.call()
	Combat.player_spell("Ogre", "Spiritual Weapon")
	assert(not Combat.has_cond("Ogre", "outlined"), "one attack, and it is dark again")
	Combat._inflict("Ogre", "mocked", "Vicious Mockery")
	assert(Combat.forecast("Ogre", "pc", "", [5, 5])["mode"] == "dis", "words hurt")
	Combat.shake_off("Ogre")
	assert(not Combat.has_cond("Ogre", "mocked"), "for one turn")
	_check_breaking()
	_check_plain_blows()
	# Three rays, each with its own target, paid for once and gone with the turn.
	_stage([4, 5], {"Goblin": [8, 5], "Ogre": [10, 8]})
	had = int(GameState.sheet()["mana"])
	Combat.set_power(1)
	for who in ["Goblin", "Ogre", "Goblin", "Ogre"]:
		assert(bool(Combat.player_spell(who, "Scorching Ray")["spent"]), "three rays, and one more for the stronger circle")
		Combat.set_power(0)
	assert(int(GameState.sheet()["mana"]) == had - Rules.mana_cost(3) and not bool(Combat.player_spell("Ogre", "Scorching Ray")["spent"]), "...and not one after that")
	assert(int(Combat.forecast("pc", "Ogre", "Scorching Ray")["hi"]) == 12, "a ray is 2d6")
	again.call()
	Combat.player_spell("Goblin", "Scorching Ray")
	Combat.next_turn()
	assert(Combat.rays_left("Scorching Ray") == 0, "what you have not thrown is lost with the turn")
	GameState.state["sheet"] = was


## A monk's hands, legs and breath, and slipping what others take.
func _monk() -> void:
	var was: Dictionary = GameState.sheet().duplicate(true)
	var be := func(lv: int, sub := ""):
		GameState.state["sheet"].merge({"cls": "Monk", "classes": [], "subclass": sub, "level": lv, "race": "Human", "features": Rules.class_features_upto("Monk", lv), "feats": [], "featUses": {}, "conditions": [],
			"spells": [], "stamina": 20, "mana": 0, "hpMax": 200, "abilities": {"STR": 10, "DEX": 18, "CON": 12, "INT": 10, "WIS": 16, "CHA": 10}}, true)
	var stage := func(foes: Dictionary, weapon := "Quarterstaff"):
		_stage([4, 5], foes, weapon)
		GameState.state["sheet"]["hp"] = 200
		Combat.combatant("pc").merge({"hp": 200, "hpMax": 200}, true)
	# Dexterous, and the staff no worse than the hands. One blow with them after the action.
	be.call(5)
	stage.call({"Ogre": [5, 5]})
	var f := Combat.forecast("pc", "Ogre")
	assert(int(f["atk"]["mod"]) == 7 and int(f["hi"]) == 12, "a staff on DEX: %s" % [f["atk"]])
	assert(Combat.pc_move_cells() == 8, "10 ft more of walk")
	for i in 3:
		assert(bool(Combat.player_attack("Ogre")["spent"]), "two blows and a third, not %d" % i)
	assert(Combat.spent("") and not bool(Combat.player_attack("Ogre")["spent"]), "...and no fourth")
	# A flurry: two for two stamina and the bonus action, once.
	stage.call({"Ogre": [5, 5]}, "Shortsword")
	assert(bool(Combat.maneuver("flurry")["spent"]) and int(GameState.sheet()["stamina"]) == 18 and not bool(Combat.maneuver("flurry")["spent"]) and not bool(Combat.maneuver("patient")["spent"]) and int(GameState.sheet()["stamina"]) == 18, "one bonus action")
	assert(str(Combat.forecast("pc", "Ogre")["atk"]["name"]) == "Shortsword", "the blade first")
	for i in 2:
		Combat.player_attack("Ogre")
	assert(str(Combat.forecast("pc", "Ogre")["atk"]["name"]) == "bare fists", "then the hands")
	for i in 2:
		assert(bool(Combat.player_attack("Ogre")["spent"]))
	assert(Combat.spent(""))
	# Legs and guard.
	stage.call({"Ogre": [5, 5]})
	var left := int(Combat.move_budget(Combat.data())["left"])
	assert(bool(Combat.maneuver("wind")["spent"]) and Combat.provokers("pc", [[4, 5], [3, 5], [2, 5]]).is_empty() and not Combat.spent(""), "past anyone, with your action still in hand")
	assert(int(Combat.move_budget(Combat.data())["left"]) == left + 8, "%d ft further" % left)
	stage.call({"Ogre": [5, 5]})
	Combat.maneuver("patient")
	assert(str(Combat.forecast("Ogre", "pc")["mode"]) == "dis" and not Combat.spent(""), "on guard, and still swinging")
	# Mail and a shield spoil it, leather does not; nobody else has it.
	for pair in [["Chain Mail", 6, false], ["Traveler's Leathers", 2, true]]:
		stage.call({"Ogre": [5, 5]})
		GameState.state["inv"]["items"].append({"id": "a", "name": pair[0], "slot": "armor", "acBonus": pair[1]})
		GameState.state["inv"]["equipped"]["armor"] = "a"
		assert(Combat.martial() == pair[2], pair[0])
	# Stunning: paid for when it lands, once a turn, and it costs the foe its turn.
	var hits := 0
	var stuns := 0
	for i in 200:
		be.call(5)
		stage.call({"Ogre": [5, 5]})
		Combat.set_way("stun")
		var r := Combat.player_attack("Ogre")
		var hit: bool = str(r["msg"]).contains("damage")
		assert(int(GameState.sheet()["stamina"]) == (18 if hit else 20) and Combat.ways().has("stun") != hit, "a miss is free: %s" % r["msg"])
		hits += int(hit)
		if Combat.has_cond("Ogre", "stunned"):
			stuns += 1
			assert(Combat._incapable(Combat.combatant("Ogre")) and str(Combat.forecast("pc", "Ogre")["mode"]) == "adv")
			Combat.shake_off("Ogre")
			assert(not Combat.has_cond("Ogre", "stunned"), "for one turn")
	assert(stuns > hits / 5 and stuns < hits, "%d stunned of %d hit" % [stuns, hits])
	# The Open Hand's flurry trips; the Shadow's step lands you unseen, for one blow.
	be.call(5, "Way of the Open Hand")
	stage.call({"Ogre": [5, 5]})
	Combat.maneuver("flurry")
	assert(str(Combat.forecast("pc", "Ogre")["atk"]["leaves"]) == "")
	Combat._budget(Combat.data())["attacksLeft"] = 0
	assert(str(Combat.forecast("pc", "Ogre")["atk"]["leaves"]) == "prone", "an open hand trips")
	be.call(5, "Way of Shadow")
	stage.call({"Ogre": [14, 5]})
	assert(bool(Combat.player_blast("Shadow Step", [13, 5])["spent"]) and Combat.cell_of("pc") == [13, 5] and int(GameState.sheet()["stamina"]) == 17, "a step of 45 ft")
	assert(str(Combat.forecast("pc", "Ogre")["mode"]) == "adv")
	Combat.player_attack("Ogre")
	assert(str(Combat.forecast("pc", "Ogre")["mode"]) == "", "it has seen you now")
	assert(not Rules.spells.any(func(sp): return sp["name"] == "Shadow Step" and not sp["classes"].is_empty()), "nobody learns it as a spell")
	# Arrows, not clubs. Then a clear head, and fire that finds nobody there.
	assert(Combat.available_reactions(15, 12, true) == ["deflect"] and Combat.available_reactions(15, 12).is_empty())
	be.call(7)
	stage.call({"Hellhound": [5, 5]})
	Combat._lay_on("pc", {"name": "frightened", "by": "the fear", "from": "Hellhound", "save": "WIS", "dc": 99, "left": 3})
	Combat.shake_off("pc")
	assert(not Combat.has_cond("pc", "frightened"), "stillness of mind")
	var a := Combat.attack_of(Combat.combatant("Hellhound"), "breath")
	assert(Combat._slip("pc", a, true, 9) == 0 and Combat._slip("pc", a, false, 18) == 9 and Combat._slip("Hellhound", a, false, 18) == 18, "evasion")
	var odds := float(Combat.forecast("Hellhound", "pc", "breath")["chance"])
	GameState.state["sheet"]["features"].append("Danger Sense (…)")
	assert(absf(float(Combat.forecast("Hellhound", "pc", "breath")["chance"]) - odds * odds) < 0.001, "danger sense")
	be.call(5)
	GameState.state["sheet"]["features"] = []
	stage.call({"Ogre": [5, 5]})
	assert(Combat.hands(Combat._budget(Combat.data())) == 0 and Combat.maneuver("flurry")["spent"] == false and int(Combat.attack_of(Combat.combatant("pc"))["mod"]) == 3, "a clerk with a staff")
	GameState.state["sheet"] = was


## The features that were on the sheet and did nothing in a fight.
func _waking_features() -> void:
	var was: Dictionary = GameState.sheet().duplicate(true)
	var be := func(cls: String, lv: int, sub: String, feats: Array, more := {}):
		GameState.state["sheet"].merge({"cls": cls, "classes": [], "subclass": sub, "level": lv, "race": "Human", "features": feats, "feats": [], "featUses": {}, "conditions": [], "companions": [],
			"spells": [], "stamina": 20, "mana": 40, "hp": 200, "hpMax": 200, "abilities": {"STR": 16, "DEX": 10, "CON": 12, "INT": 10, "WIS": 10, "CHA": 18}}, true)
		GameState.state["sheet"].merge(more, true)
	var stage := func(foes: Dictionary, weapon := "Longsword"):
		_stage([4, 5], foes, weapon)
		GameState.state["sheet"]["hp"] = 200
		Combat.combatant("pc").merge({"hp": 200, "hpMax": 200}, true)
	var act := func(): Combat._budget(Combat.data())["attacksLeft"] = 5
	# One more blow for the bonus action: in a rage, or for the god of war.
	be.call("Barbarian", 3, "Berserker", ["Rage (…)", "Frenzy"])
	stage.call({"Ogre": [5, 5]})
	assert(not bool(Combat.maneuver("frenzy")["spent"]), "no frenzy without the rage")
	GameState.state["sheet"]["conditions"] = [{"name": "raging (…)", "rounds": 10}]
	assert(bool(Combat.maneuver("frenzy")["spent"]) and int(GameState.sheet()["stamina"]) == 18 and not bool(Combat.maneuver("frenzy")["spent"]))
	for i in 2:
		assert(bool(Combat.player_attack("Ogre")["spent"]), "blow %d of 2" % i)
	assert(not bool(Combat.player_attack("Ogre")["spent"]), "...and no third")
	# A vow falls on whoever you strike first, and on nobody else.
	be.call("Paladin", 3, "Oath of Vengeance", ["Vow of Enmity"])
	stage.call({"Ogre": [5, 5], "Goblin": [5, 6]})
	assert(GameState.use_feature("Vow of Enmity") != "" and GameState.feature_why("Vow of Enmity") != "")
	assert(str(Combat.forecast("pc", "Goblin")["mode"]) == "adv" and str(Combat.forecast("pc", "Ogre")["mode"]) == "adv")
	Combat.player_attack("Ogre")
	assert(str(Combat.forecast("pc", "Ogre")["mode"]) == "adv" and str(Combat.forecast("pc", "Goblin")["mode"]) == "", "sworn against one")
	# Light on the blade, and the aura.
	be.call("Paladin", 6, "Oath of Devotion", ["Sacred Weapon"])
	stage.call({"Ogre": [5, 5]})
	var mod := int(Combat.forecast("pc", "Ogre")["atk"]["mod"])
	GameState.use_feature("Sacred Weapon")
	assert(int(Combat.forecast("pc", "Ogre")["atk"]["mod"]) == mod + 4)
	var plain := Combat._save_mod("pc", "DEX")
	GameState.state["sheet"]["features"].append("Aura of Protection (…)")
	assert(Combat._save_mod("pc", "DEX") == plain + 4 and Combat.aura("Ogre") == 0, "your own side only")
	# A god's hand and plain luck: paid for only when they change a miss.
	for pair in [["guided", "Channel Divinity"], ["lucky", "Lucky"]]:
		be.call("Cleric", 6, "War Domain", ["Channel Divinity (1/rest)", "Guided Strike"], {"feats": ["Lucky"], "abilities": {"STR": 10, "DEX": 10, "CON": 12, "INT": 10, "WIS": 10, "CHA": 10}})
		stage.call({"Ogre": [5, 5]})
		var p := float(Combat.forecast("pc", "Ogre")["chance"])
		Combat.set_way(pair[0])
		assert(float(Combat.forecast("pc", "Ogre")["chance"]) > p, pair[0])
		var paid := 0
		var hits := 0
		for i in 400:
			GameState.state["sheet"]["featUses"] = {}
			Combat.combatant("Ogre")["hp"] = 900
			act.call()
			Combat.set_way(pair[0])
			hits += int(str(Combat.player_attack("Ogre")["msg"]).contains("damage"))
			paid += int(not GameState.sheet()["featUses"].is_empty())
		assert(paid > 40 and paid < 360 and hits / 400.0 > p + 0.08, "%s: paid %d, hit %d of 400, plainly %.2f" % [pair[0], paid, hits, p])
	assert(Combat.available_reactions(15, 12).has("luck"))
	# Awe takes the near ones; tides are for one roll, and a real spell brings them back.
	be.call("Warlock", 5, "The Archfey", ["Fey Presence"])
	stage.call({"Ogre": [5, 5], "Goblin": [12, 5]})
	assert(Combat.near_foes().size() == 1 and GameState.use_feature("Fey Presence").contains("Ogre") and Combat.spent(""), "an action, on the ogre alone")
	be.call("Sorcerer", 5, "Wild Magic", ["Tides of Chaos"], {"spells": [{"name": "Fire Bolt", "level": 0}, {"name": "Chromatic Orb", "level": 1}]})
	stage.call({"Ogre": [8, 5]})
	assert(GameState.use_feature("Tides of Chaos") != "" and not Combat.spent("") and str(Combat.forecast("pc", "Ogre", "Fire Bolt")["mode"]) == "adv")
	assert(not str(Combat.player_spell("Ogre", "Fire Bolt")["msg"]).contains("surge") and str(Combat.forecast("pc", "Ogre", "Fire Bolt")["mode"]) == "", "for one roll")
	act.call()
	assert(str(Combat.player_spell("Ogre", "Chromatic Orb")["msg"]).contains("surge") and GameState.feature_uses_left("Tides of Chaos") == 1)
	# Quickened: both in one turn. Twinned: two of them, never the same one twice.
	be.call("Sorcerer", 5, "", ["Metamagic (…)"], {"spells": [{"name": "Fire Bolt", "level": 0}, {"name": "Chromatic Orb", "level": 1}, {"name": "Fireball", "level": 3}]})
	stage.call({"Ogre": [8, 5], "Goblin": [8, 8]})
	assert(Combat.bends("Fireball") == ["quick"] and Combat.bends("Fire Bolt") == ["quick", "twin"] and Combat.bends("Shadow Step").is_empty())
	Combat.set_bend("quick")
	assert(bool(Combat.player_spell("Ogre", "Fire Bolt")["spent"]) and Combat.bend() == "" and int(GameState.sheet()["mana"]) == 37 and not Combat.spent("Fire Bolt"), "a bonus action")
	Combat.combatant("Goblin")["hp"] = 900
	Combat.combatant("Ogre")["hp"] = 900
	Combat.set_bend("twin")
	assert(bool(Combat.player_spell("Ogre", "Chromatic Orb")["spent"]) and int(GameState.sheet()["mana"]) == 33 and Combat.rays_left("Chromatic Orb") == 1, "twice the price")
	assert(not bool(Combat.player_spell("Ogre", "Chromatic Orb")["spent"]) and bool(Combat.player_spell("Goblin", "Chromatic Orb")["spent"]) and int(GameState.sheet()["mana"]) == 33 and Combat.spent("Chromatic Orb"), "on another")
	be.call("Sorcerer", 5, "", ["Metamagic (…)"], {"mana": 3, "spells": [{"name": "Chromatic Orb", "level": 1}]})
	stage.call({"Ogre": [8, 5]})
	assert(Combat.bends("Chromatic Orb").is_empty(), "you cannot pay for either")
	# Marks: no save, a d6 on each hit, moved for nothing when the first one falls.
	for nm in ["Hex", "Hunter's Mark"]:
		be.call("Warlock", 5, "", [], {"mana": 10, "spells": [{"name": nm, "level": 1}, {"name": "Eldritch Blast", "level": 0}]})
		stage.call({"Ogre": [5, 5], "Goblin": [5, 6]})
		var hi := int(Combat.forecast("pc", "Ogre")["hi"])
		var beam := int(Combat.forecast("pc", "Ogre", "Eldritch Blast")["hi"])
		assert(bool(Combat.player_spell("Ogre", nm)["spent"]) and not Combat.spent("") and int(GameState.sheet()["mana"]) == 8, nm)
		assert(int(Combat.forecast("pc", "Ogre")["hi"]) == hi + 6 and int(Combat.forecast("pc", "Goblin")["hi"]) == hi, nm)
		assert(int(Combat.forecast("pc", "Ogre", "Eldritch Blast")["hi"]) == beam + (6 if nm == "Hex" else 0), "%s on a beam" % nm)
		Combat.player_attack("Ogre")
		assert(int(GameState.sheet()["mana"]) == 8 and Combat.holding() == nm and not Combat.called(nm), "a mark is no smite")
		Combat._hurt("Ogre", 999)
		Combat._budget(Combat.data())["bonusUsed"] = false
		assert(Combat.called(nm) and bool(Combat.player_spell("Goblin", nm)["spent"]) and int(GameState.sheet()["mana"]) == 8 and Combat.has_cond("Goblin", Combat.does(nm)), "%s moves on" % nm)
	# A save failed is rolled again, once.
	be.call("Fighter", 9, "", ["Indomitable (…)"])
	stage.call({"Ogre": [5, 5]})
	assert(Combat._save({"mode": "", "save_mod": 0, "dc": 99, "bless": 0}, "pc").has("again") and not Combat._save({"mode": "", "save_mod": 0, "dc": 99, "bless": 0}, "pc").has("again"))
	# A bard's die, for a friend: theirs until they swing.
	be.call("Bard", 5, "", ["Bardic Inspiration d6 (…)"], {"companions": [{"name": "Brakka", "cls": "Fighter", "level": 5, "ac": 15, "hp": 40, "hpMax": 40}]})
	stage.call({"Ogre": [6, 5]})
	var pal := ""
	for m in Combat.data()["combatants"]:
		if m["side"] == "ally" and m["id"] != "pc":
			pal = str(m["id"])
	if pal == "":
		pal = "cmp0"
		var c := Combat.data()
		c["combatants"].append({"id": pal, "name": "Brakka", "hp": 40, "hpMax": 40, "ac": 15, "init": 1, "side": "ally", "conditions": [], "cls": "Fighter"})
		Combat.save(c)
	var pos := Combat.positions()
	pos[pal] = [5, 5]
	Combat.save_positions(pos)
	assert(bool(Combat.player_aid("Bardic Inspiration", pal)["spent"]) and int(Combat.forecast(pal, "Ogre")["bless"]) == 8 and GameState.feature_uses_left("Bardic Inspiration") == 2 and not Combat.spent(""), "given")
	assert(int(Combat.forecast("pc", "Ogre")["bless"]) == 0, "and not kept")
	Combat.npc_blow(Combat.combatant(pal), "Ogre")
	assert(int(Combat.forecast(pal, "Ogre")["bless"]) == 0, "for one blow")
	# From the College of Valor the same die is on the damage too, for the same one blow.
	var hurts := int(Combat.forecast(pal, "Ogre")["hi"])
	GameState.state["sheet"]["subclass"] = "College of Valor"
	Combat._budget(Combat.data())["bonusUsed"] = false
	Combat.player_aid("Bardic Inspiration", pal)
	assert(int(Combat.forecast(pal, "Ogre")["hi"]) == hurts + 8)
	Combat.npc_blow(Combat.combatant(pal), "Ogre")
	assert(int(Combat.forecast(pal, "Ogre")["hi"]) == hurts)
	# No fear within 10 ft of the oath or the aura, while the paladin is up. The ogre's own fear is not theirs.
	for oath in [["Oath of Devotion", []], ["", ["Aura of Courage (…)"]]]:
		GameState.state["sheet"].merge({"cls": "Paladin", "subclass": oath[0], "features": oath[1]}, true)
		assert(Combat.fearless("pc") and Combat.fearless(pal) and not Combat.fearless("Ogre"), str(oath))
		pos[pal] = [9, 5]
		Combat.save_positions(pos)
		assert(not Combat.fearless(pal), "out of reach")
		pos[pal] = [5, 5]
		Combat.save_positions(pos)
	Combat._lay_on(pal, {"name": "frightened", "by": "the fear", "from": "Ogre", "save": "WIS", "dc": 99, "left": 3})
	Combat.shake_off(pal)
	assert(not Combat.has_cond(pal, "frightened"), "and what was there goes")
	GameState.state["sheet"]["features"] = []
	assert(not Combat.fearless(pal))
	# Preserve Life: five a level to the worst hurt, nobody past half, for a Channel Divinity.
	GameState.state["sheet"].merge({"cls": "Cleric", "subclass": "Life Domain", "level": 5, "features": ["Channel Divinity (1/rest)"], "featUses": {}, "hp": 90}, true)
	Combat.combatant("pc")["hp"] = 90
	Combat._budget(Combat.data())["attacksLeft"] = Combat._budget(Combat.data())["attacksMax"]
	assert(GameState.sheet()["features"].has("Preserve Life"))
	Combat.combatant(pal)["hp"] = 0
	assert(GameState.feature_uses_left("Preserve Life") == 1 and GameState.use_feature("Preserve Life") != "")
	assert(int(Combat.combatant(pal)["hp"]) == 20 and int(GameState.sheet()["hp"]) == 95 and Combat.spent(""), "20 brings the friend to half, the 5 left over are yours")
	assert(GameState.feature_uses_left("Channel Divinity") == 0 and GameState.feature_uses_left("Preserve Life") == 0)
	# Misty Escape: out of reach and out of sight, once a rest, and only on your feet.
	be.call("Warlock", 5, "The Archfey", [])
	stage.call({"Ogre": [5, 5]})
	assert(not Combat.available_reactions(15, 12).has("mist"), "from level 6")
	GameState.state["sheet"]["level"] = 6
	assert(Combat.available_reactions(15, 12).has("mist"))
	for dmg in [10, 999]:
		GameState.state["sheet"].merge({"hp": 199, "conditions": []}, true)
		Combat.combatant("pc")["conditions"] = []
		pos = Combat.positions()
		pos["pc"] = [4, 5]
		Combat.save_positions(pos)
		Combat.save(Combat.data().merged({"_mist": true}, true))
		var told := Combat.resolve_enemy_hit(Combat.combatant("Ogre"), dmg, false, "")
		var off := Combat.distance(Combat.cell_of("pc"), [5, 5])
		assert((off >= 6 and Combat.has_cond("pc", "invisible") and str(told["msg"]).contains("mist")) if dmg == 10 else (off == 1 and not Combat.has_cond("pc", "invisible")), "%d: %d squares off" % [dmg, off])
		assert(not Combat.data().has("_mist"))
	GameState.spend_use("Misty Escape")
	assert(not Combat.available_reactions(15, 12).has("mist"), "once a rest")
	GameState.state["sheet"] = was


## Haste, vanishing, banishing and new shapes.
func _control_spells() -> void:
	var was: Dictionary = GameState.sheet().duplicate(true)
	GameState.state["sheet"].merge({"cls": "Wizard", "level": 9, "features": [], "feats": [], "subclass": "", "conditions": [], "hp": 200, "hpMax": 200, "mana": 99999,
		"spells": ["Haste", "Greater Invisibility", "Banishment", "Polymorph", "Bless"].map(func(n): return {"name": n, "level": Rules.spell_named(n)["level"]})}, true)
	var again := func(): Combat._budget(Combat.data())["attacksLeft"] = 1
	var to_turn := func(id: String):
		while str(Combat.current(Combat.data())["id"]) != id:
			Combat.next_turn()
	var stage := func(foes: Dictionary):
		_stage([4, 5], foes)
		Combat.data()["combatants"].append({"id": "cmp0", "name": "Kara", "hp": 60, "hpMax": 60, "ac": 12, "init": 5, "side": "ally", "conditions": []})
		Combat.save_positions(Combat.positions().merged({"cmp0": [5, 5]}, true))
	# Haste on you: from this moment, one more blow than your action buys, and the crash after.
	stage.call({"Goblin": [5, 6]})
	var feet := Combat.pc_move_cells()
	var left := int(Combat.move_budget(Combat.data())["left"])
	var ac := int(Combat.forecast("Goblin", "pc")["ac"])
	assert(bool(Combat.player_aid("Haste", "pc")["spent"]) and Combat.holding() == "Haste", "haste is cast")
	assert(Combat.pc_move_cells() == feet * 2 and int(Combat.move_budget(Combat.data())["left"]) == left + feet and int(Combat.forecast("Goblin", "pc")["ac"]) == ac + 2, "twice as fast, now, and harder to hit")
	assert(Combat.spent("Bless") and not Combat.spent("") and bool(Combat.player_attack("Goblin")["spent"]) and Combat.spent(""), "the spell was your action, and haste leaves you one blow")
	Combat._let_go()
	assert(Combat.pc_move_cells() == 0 and Combat.spent("Bless") and not bool(Combat.maneuver("dodge")["spent"]), "worn out: nothing more this turn")
	Combat.shake_off("pc")
	assert(Combat.has_cond("pc", "weary"), "...nor the next")
	Combat.next_turn()
	to_turn.call("pc")
	Combat.shake_off("pc")
	assert(not Combat.has_cond("pc", "weary"), "...and then it passes")
	# On a friend: two blows, and a turn lost when it runs out by itself.
	again.call()
	Combat.player_aid("Haste", "cmp0")
	assert(Combat.strikes_again("cmp0", "Goblin") == "Goblin" and Combat.strikes_again("Goblin", "cmp0") == "", "a quick friend strikes twice, nobody else does")
	to_turn.call("cmp0")
	Combat.combatant("cmp0")["conditions"][0]["left"] = 1
	Combat.shake_off("cmp0")
	assert(Combat.has_cond("cmp0", "weary") and Combat._incapable(Combat.combatant("cmp0")), "worn out")
	Combat.shake_off("cmp0")
	assert(not Combat.has_cond("cmp0", "weary"), "for one turn")
	# Nobody sees you: they miss, you do not, and there is no parting blow.
	stage.call({"Goblin": [5, 6]})
	assert(not Combat.provokers("pc", [[4, 5], [3, 5], [2, 5]]).is_empty())
	Combat.player_aid("Greater Invisibility", "pc")
	assert(str(Combat.forecast("Goblin", "pc")["mode"]) == "dis" and str(Combat.forecast("pc", "Goblin")["mode"]) == "adv" and Combat.provokers("pc", [[4, 5], [3, 5], [2, 5]]).is_empty(), "vanished")
	assert(Combat.aid_why("Greater Invisibility", "pc").contains("already"))
	# Out of this world: no body, no turn, no target, and back where it stood.
	stage.call({"Ogre": [8, 5], "Goblin": [12, 5]})
	Combat._inflict("Ogre", "banished", "Banishment")
	Combat.save(Combat.data().merged({"_conc": "Banishment"}, true))
	assert(not Combat.positions().has("Ogre") and not Combat._taken().values().has("Ogre") and Combat._incapable(Combat.combatant("Ogre")) and Combat.hostiles("pc").size() == 1, "it is nowhere")
	assert(not bool(Combat.forecast("pc", "Ogre")["ok"]) and not Combat.won() and Combat.holding() == "Banishment")
	Combat.ensure_positions()
	assert(not Combat.positions().has("Ogre"), "nothing seats it again")
	assert(not Combat.all_routed())
	Combat.depart("Goblin")
	assert(Combat.hostiles("pc").is_empty() and Combat.all_routed() and str(Combat.plan("cmp0")["target"]) == "", "you may leave it there, and a friend with nobody to hit stands easy")
	Combat.save_positions(Combat.positions().merged({"pc": [8, 5]}, true))
	Combat._let_go()
	assert(Combat.positions().has("Ogre") and not Combat.combatant("Ogre").has("was_at") and Combat.hostiles("pc").size() == 1 and not Combat.cells_of("Ogre").has([8, 5]), "back, beside whoever took its place")
	# A rat until it is hurt; friends leave it be while there is anyone else.
	stage.call({"Ogre": [7, 5], "Goblin": [5, 6]})
	assert(not Combat.helps("Polymorph", "Ogre") and Combat.helps("Polymorph", "cmp0") and Combat.aid_why("Polymorph", "pc") != "")
	Combat._inflict("Goblin", "turned", "Polymorph")
	assert(Combat._incapable(Combat.combatant("Goblin")) and str(Combat.plan("cmp0")["target"]) == "Ogre", "the goblin is a rat, and Kara goes for the ogre")
	Combat._hurt("Goblin", 1)
	assert(not Combat.has_cond("Goblin", "turned"), "...until something hurts it")
	# A friend in a wolf's shape: its hit points first, its jaws, its legs.
	Combat.player_aid("Polymorph", "cmp0")
	var jaws := Combat.attack_of(Combat.combatant("cmp0"))
	assert(str(jaws["name"]) == "jaws" and int(Combat.body(Combat.combatant("cmp0"))["speed"]) == 8 and Combat.shake_off("cmp0") == "", "a great wolf, and she does not fight it")
	Combat._hurt("cmp0", Combat.beast_soak() - 1)
	assert(int(Combat.combatant("cmp0")["hp"]) == 60 and Combat.has_cond("cmp0", "beast"))
	Combat._hurt("cmp0", 5)
	assert(int(Combat.combatant("cmp0")["hp"]) == 56 and not Combat.has_cond("cmp0", "beast"), "herself again, and the rest is hers")
	GameState.state["sheet"] = was


## What some foes have besides their blow.
func _foes_cast() -> void:
	var was: Dictionary = GameState.sheet().duplicate(true)
	GameState.state["sheet"].merge({"cls": "Wizard", "level": 9, "features": [], "feats": [], "subclass": "", "conditions": [], "hp": 200, "hpMax": 200, "mana": 99999, "spells": []}, true)
	for pair in [["Hellhound", "breath"], ["Goblin Shaman", "mend"], ["Swamp Witch", "bind"], ["Fire Mage", "burst"], ["Goblin", ""], ["Wolf", ""], ["Ogre", ""]]:
		assert(str(Combat.traits_of(pair[0])["casts"]) == pair[1], "%s casts %s" % [pair[0], Combat.traits_of(pair[0])["casts"]])
	# A breath takes everyone in front of it but its own side, and needs time to come back.
	_stage([4, 5], {"Hellhound": [6, 5]})
	Combat.data()["combatants"].append({"id": "cmp0", "name": "Kara", "hp": 60, "hpMax": 60, "ac": 12, "init": 5, "side": "ally", "conditions": []})
	Combat.save_positions(Combat.positions().merged({"cmp0": [4, 6]}, true))
	var p := Combat.plan("Hellhound")
	assert(str(p.get("cast", "")) == "breath" and str(p["target"]) == "", "two in front of it: it breathes %s" % [p])
	Combat.walk("Hellhound", p["path"])
	var r := Combat.foe_cast("Hellhound", "breath", p["aim"])
	assert(int(GameState.sheet()["hp"]) < 200 and int(Combat.combatant("cmp0")["hp"]) < 60 and str(r["msg"]).contains("breathes fire") and not r["cells"].is_empty(), str(r["msg"]))
	assert(not Combat.plan("Hellhound").has("cast"), "spent, it bites")
	for i in 200:
		Combat.recharge("Hellhound")
	assert(Combat.plan("Hellhound").has("cast"), "...until it has its breath back")
	assert(Combat.cast_says(Combat.combatant("Hellhound")).contains("Breathes fire"))
	# Not through its own friends for the sake of one of you.
	_stage([4, 5], {"Fire Mage": [12, 5], "Goblin": [5, 5], "Goblin Boss": [4, 6], "Goblin Scout": [5, 6]})
	assert(not Combat.plan("Fire Mage").has("cast"), "it does not burn three of its own to get you")
	# Bonds hold you until you tear loose, or whoever made them falls.
	_stage([4, 5], {"Swamp Witch": [10, 5], "Goblin": [15, 5]})
	assert(not Combat.plan("Swamp Witch").has("cast"), "nobody near you to make use of it: she strikes")
	_stage([4, 5], {"Swamp Witch": [10, 5], "Goblin": [5, 5], "Goblin Boss": [4, 6]})
	assert(str(Combat.plan("Swamp Witch").get("cast", "")) == "bind", "two at your throat, and she holds you for them")
	for i in 60:
		Combat.foe_cast("Swamp Witch", "bind", "pc")
		if Combat.has_cond("pc", "restrained"):
			break
	assert(Combat.has_cond("pc", "restrained") and Combat.pc_move_cells() == 0 and str(Combat.plan("Swamp Witch").get("cast", "")) == "", "bound")
	Combat._hurt("Swamp Witch", 9999)
	assert(not Combat.has_cond("pc", "restrained"), "she is dead, and so are the bonds")
	# The healer first is good advice.
	_stage([4, 5], {"Goblin Shaman": [12, 5], "Ogre": [14, 5]})
	Combat.combatant("Ogre")["hp"] = 20
	p = Combat.plan("Goblin Shaman")
	assert(str(p.get("cast", "")) == "mend" and str(p["aim"]) == "Ogre")
	Combat.foe_cast("Goblin Shaman", "mend", "Ogre")
	assert(int(Combat.combatant("Ogre")["hp"]) > 20)
	# Strangled mid-word: it costs a reaction and mana, and it works on words only.
	Combat.recharge("Goblin Shaman")
	assert(not Combat.can_counter("Goblin Shaman"), "you do not know how")
	GameState.state["sheet"]["spells"] = [{"name": "Counterspell", "level": 3}]
	var had := int(GameState.sheet()["mana"])
	assert(Combat.can_counter("Goblin Shaman") and Combat.counter("Goblin Shaman").contains("Counterspell"))
	assert(int(GameState.sheet()["mana"]) == had - Rules.mana_cost(3) and not Combat.can_counter("Goblin Shaman"), "once a round, and paid for")
	_stage([4, 5], {"Hellhound": [10, 5]})
	assert(not Combat.can_counter("Hellhound"), "fire has no words")
	GameState.state["sheet"] = was


## An area spell: the squares it covers, who is in them, and that the roll keeps the
## preview's word for every one of them.
func _area_spells() -> void:
	var was: Dictionary = GameState.sheet().duplicate(true)
	GameState.state["sheet"].merge({"cls": "Wizard", "level": 5, "features": [], "spells": [{"name": "Fireball", "level": 3}],
		"mana": 99999}, true)
	for sp in Rules.spells:
		if sp.has("shape") and not sp.has("does"):
			var a := Combat.attack_of(Combat.combatant("pc"), str(sp["name"]))
			assert(sp["shape"] in ["ball", "line", "cone", "wall", "aura"] and int(a["size"]) > 0 and str(a["save"]) != "" and bool(a["dice"]) and bool(a["half"]),
				"%s has a shape and no save, size or damage to go with it" % sp["name"])
	var foes := {"Goblin": [12, 5], "Ogre": [14, 6], "Bandit": [20, 5]}
	_stage([4, 5], foes)
	assert(Combat.blast("Fireball", [13, 5])["hit"] == ["Goblin", "Ogre"], "a 20 ft ball catches the two inside it")
	assert(Combat.blast("Fireball", [8, 5])["hit"] == ["Goblin", "pc"], "...and you, if you stand in it")
	var ray: Array = Combat.blast("Lightning Bolt", [12, 5])["hit"]
	assert(ray.has("Goblin") and ray.has("Bandit") and not ray.has("Ogre"), "a line goes on past the first, and is one square wide")
	var cone: Array = Combat.blast("Cone of Cold", [5, 5])["hit"]
	assert(cone.has("Goblin") and cone.has("Ogre") and not cone.has("Bandit") and not cone.has("pc"), "a cone widens, and stops at 60 ft")
	assert(Combat.blast("Cone of Cold", [3, 5])["hit"].is_empty(), "...and leaves what is behind you alone")
	var had := int(GameState.sheet()["mana"])
	assert(not bool(Combat.player_blast("Fireball", [2, 1])["spent"]) and int(GameState.sheet()["mana"]) == had, "a blast that catches no enemy costs nothing")
	for y in Combat.MAP_ROWS:
		Combat.set_edge([10, y], [11, y], "wall")
	assert(not bool(Combat.blast("Fireball", [13, 5])["ok"]), "you cannot put one behind a wall")
	assert(Combat.blast("Fireball", [9, 5])["hit"].is_empty() and Combat.blast("Lightning Bolt", [12, 5])["hit"].is_empty(), "...and a wall stops what bursts in front of it")
	# The odds shown are the odds rolled, for a friend and for the hero as for a foe.
	_stage([10, 5], foes)
	Combat.data()["combatants"].append({"id": "cmp0", "name": "Kara", "hp": 200, "hpMax": 200, "ac": 12, "init": 5, "side": "ally", "conditions": []})
	var pos := Combat.positions()
	pos["cmp0"] = [13, 4]
	Combat.save_positions(pos)
	var b := Combat.blast("Fireball", [12, 5])
	assert(b["hit"].size() == 4 and b["hit"].has("cmp0") and b["hit"].back() == "pc", "friends are in it too: %s" % [b["hit"]])
	var says := {}
	for id in b["hit"]:
		says[{"pc": "You", "cmp0": "Kara"}.get(id, id)] = Combat.forecast("pc", str(id), "Fireball", b["origin"])
	assert(absf(float(says["You"]["chance"]) - float(int(says["You"]["dc"]) - 1 - int(says["You"]["save_mod"])) / 20.0) < 0.001, "the hero saves with the hero's own bonus")
	var line := RegEx.create_from_string("(?m)^(?:The )?(\\w+) rolls? \\*\\*(-?\\d+)\\*\\* and (save|fail)s? → \\*\\*(\\d+) fire")
	for i in 40:
		for m in Combat.data()["combatants"]:
			m["hp"] = 200
		GameState.state["sheet"]["hp"] = 200
		GameState.state["sheet"]["hpMax"] = 200
		Combat._budget(Combat.data())["attacksLeft"] = 1
		var res := Combat.player_blast("Fireball", [12, 5])
		var told := line.search_all(str(res["msg"]))
		assert(told.size() == 4, "everyone in it is told about: " + str(res["msg"]))
		var full := {}
		for t in told:
			var f: Dictionary = says[t.get_string(1)]
			var die := int(t.get_string(2)) - int(f["save_mod"])
			var saved := t.get_string(3) == "save"
			assert(die >= 1 and die <= 20 and saved == (int(t.get_string(2)) >= int(f["dc"])), "the board and the dice disagree: " + t.get_string(0))
			full[saved] = int(t.get_string(4))
		@warning_ignore("integer_division")
		assert(full.size() < 2 or full[true] == full[false] / 2, "one roll of damage for all, and half of it on a save")
	Combat.combatant("cmp0")["hp"] = 1
	assert(str(Combat._hurt("cmp0", 5)["left"]) == " — Kara falls!", "a friend is not \"the Kara\"")
	# The narrator has no memory of the last turn: each one must say a fight is on.
	Combat.combatant("Goblin")["hp"] = 0
	var told_to := Composer.fight_turn("*blow*")
	assert(told_to.contains("A FIGHT IS HAPPENING") and told_to.contains("Fallen: Goblin") and told_to.ends_with("\nblow"), "the narrator is not told who it is fighting")
	assert(told_to.count("A FIGHT IS HAPPENING") == 1, "...once")
	# Caught in your own fire: you can go down, but not on the blow that wins the fight.
	_stage([10, 5], {"Goblin": [12, 5]})
	Combat._hurt_pc(23)
	assert(bool(Combat.player_blast("Fireball", [12, 5])["down"]), "8d6 to one hit point puts you down")
	_stage([10, 5], {"Goblin": [12, 5]})
	Combat._hurt_pc(23)
	Combat.combatant("Goblin")["hp"] = 1
	var last := Combat.player_blast("Fireball", [12, 5])
	assert(bool(last["won"]) and not bool(last["down"]) and int(GameState.sheet()["hp"]) == 1, "the winning blow leaves you standing")
	GameState.state["sheet"] = was


## Every sculpted foe is somebody the game knows, wears its skin, and stands on the table.
func _sculpts() -> void:
	for e in Rules.bestiary:
		assert(Combat.bestiary_for(str(e["name"])).get("name") == e["name"], "%s is taken for %s" % [e["name"], Combat.bestiary_for(str(e["name"])).get("name")])
	assert(Combat.bestiary_for("Two Goblins").get("slug") == "goblin" and Combat.bestiary_for("Dock Enforcer").is_empty(), "a foe's name is read wrong")
	var hero := preload("res://scenes/combat/hero_figure.gd")
	for pair in [["Quarterstaff", "prop-staff"], ["Silvered Dagger", "prop-dagger"], ["Enchanted Longsword", "prop-sword"],
			["Light Crossbow", "prop-crossbow"], ["Longbow", "prop-bow"], ["Balanced Sword", "prop-sword"], ["Warhammer", "prop-mace"], ["Greataxe", "prop-axe"], ["Wand of Sparks", "prop-staff"], ["Halberd", "prop-spear"]]:
		assert(hero.held(pair[0])[1] == pair[1], "a %s is shown as a %s" % [pair[0], hero.held(pair[0])[1]])
	var was = GameState.character.get("world_id", "")
	GameState.character["world_id"] = "embervale"
	var kit := {"items": [{"id": "a", "name": "Traveler's Leathers"}, {"id": "w", "name": "Quarterstaff"}], "equipped": {"armor": "a", "weapon": "w"}}
	assert(hero.body_of({"sex": "female"}, kit) == "hero-leather-female" and hero.body_of({}, kit) == "hero-leather-male", "leather has no body")
	for worn in [["Robes", "cloth"], ["Leather Armor", "leather"], ["Chain Mail", "mail"], ["Plate Armor", "plate"]]:
		for sex in ["male", "female"]:
			kit["items"][0]["name"] = worn[0]
			assert(hero.body_of({"sex": sex}, kit) == "hero-%s-%s" % [worn[1], sex], "%s has no body for %s" % [worn[0], sex])
	kit["items"][0]["name"] = "Traveler's Leathers"
	for row in hero.HELD:
		assert(ResourceLoader.exists("res://assets3d/sculpts/%s.res" % row[1]), "%s was never sculpted" % row[1])
	assert(hero.body_of({"look": {"horns": "ram"}}, kit) == "", "a horned hero lost their horns")
	var dressed: Node3D = hero.build("hero-leather-male", {}, kit)
	assert(dressed.get_child_count() == 2, "the staff is not in the hero's hand")
	dressed.free()
	var board := preload("res://scenes/combat/board_3d.gd")
	for id in WorldSkin.BUILTIN:
		GameState.character["world_id"] = id
		var plain: bool = WorldSkin.BUILTIN[id] == "fantasy"
		assert(board.sculpt_of("Goblin Raider").ends_with("/goblin.res") == plain, "%s has the wrong world's goblin" % id)
		for nm in ["Weathered Thug", "Bandit", "City Guards", "Cutpurse"]:
			assert(ResourceLoader.exists(board.sculpt_of(nm)), "%s has no figure for a %s" % [id, nm])
	GameState.character["world_id"] = was
	# What a forged world invents: a body for each, by its words, and always one there is.
	for row in [["A hulking rat with a visor like a machine", "giant-rat"], ["A massive eel-like creature", "serpent"], ["Pigeons with copper leg bands", "razor-gull"],
			["Small, ethereal wisps that swarm", "specter"], ["Colossal treant with bark as hard as stone", "twig-blight"], ["Nobody has seen it", "ogre"]]:
		assert(board.shape_of({"desc": row[0]}) == row[1], "%s took the body of a %s" % [row[0], board.shape_of({"desc": row[0]})])
	# One the storyteller makes up on the spot has no page, only a name.
	assert(board.sculpt_of("Kelp Horror", true).ends_with("/horror.res") and ResourceLoader.exists(board.sculpt_of("Old Velm", true)), "a made-up foe is a flat card")
	assert(not ResourceLoader.exists(board.sculpt_of("Raven")), "a companion called Raven became a bird")
	for shape in board.SHAPES.keys() + board.NEON.values() + board.LIKE.values() + ["ogre", "wolf"]:
		assert(ResourceLoader.exists(board.SCULPT % shape), "nobody has sculpted the %s that others borrow" % shape)
	assert(board.tint_of({"name": "Frost Stalker"}) != Color.WHITE and board.tint_of({"name": "Stalker"}) == Color.WHITE, "a frost beast is not frosty")
	# An animal the sculptor hands back at an angle is stood straight; a straight one is left be.
	var maker := preload("res://scripts/figure_maker.gd")
	# Turned twice, because the second turn starts from a file the first one saved.
	var spun := OS.get_temp_dir().path_join("mythforge-turned-%d" % OS.get_process_id())
	var painted: bool = maker.quarter("res://assets3d/sculpts/wolf.res", spun + "a.res") and maker.quarter(spun + "a.res", spun + "b.res")
	for end in ["a.res", "b.res"]:
		DirAccess.remove_absolute(spun + end)
	assert(painted, "a figure turned in the Beast Forge loses its paint")
	assert((load("res://scenes/forge/beast_forge.gd") as GDScript).can_instantiate(), "the Beast Forge does not compile")
	var askew := PackedVector3Array()
	for p in (load("res://assets3d/sculpts/wolf.res") as Mesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		askew.append(Basis(Vector3.UP, deg_to_rad(35)) * p)
	assert(absf(maker.straighten(askew) + 35.0) < 8.0, "a wolf at an angle stays at one: %.0f" % maker.straighten(askew))
	assert(absf(maker.straighten((load("res://assets3d/sculpts/giant-spider.res") as Mesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX])) < 8.0, "a straight spider is turned")
	var tabletop := preload("res://scenes/combat/board_3d.gd")
	assert(not tabletop.flies("user://worlds/x/figures/gullymaw.res", {"name": "Gullet Worm", "desc": "A burrowing worm."}) \
		and tabletop.flies("user://worlds/x/figures/steambird.res", {"name": "Wind Dancer", "desc": "Pigeons with copper bands."}) \
		and tabletop.flies("res://assets3d/sculpts/combat-drone-cyber.res", {}), "a worm flies, or a bird does not")
	var mine := {"name": "Candle Toad", "slug": "candle_toad", "made": true}
	assert(Combat._beast_match("toad 2", mine) > 0 and Combat._beast_match("candle toad", mine) > 4 and Combat._beast_match("toadstool", mine) == 0
		and Combat._beast_match("rat", {"name": "Glimmer Rat", "slug": "glowrat"}) == 0, "the toad you attack is not the toad you forged")
	# A scene that wants a monster gets one of this world's, and an evening by the fire gets none.
	var herd := [{"name": "Candle Toad", "desc": "A bloated toad with candles on its back.", "made": true}]
	assert(Composer.beast_near("I follow the blood into the reeds.", herd).contains("the Candle Toad. A bloated toad"), "the narrator never hears of the world's beasts")
	for quiet in ["I order an ale and ask for news.", "I mend my cloak by the fire.", "I follow the road to Gallows Quay."]:
		assert(Composer.beast_near(quiet, herd) == "", "a monster is offered to: " + quiet)
	assert(Composer.beast_near("I hunt the beast.", []) == "", "a world without beasts offers one")
	# The picture it is made from: posed for its shape, and only of itself.
	var words := Sculptor.prompt_for({"name": "Gullymaw", "desc": "A burrowing worm with a gaping maw, dragging sailors off their ships."}, "pirate")
	assert(words.contains("burrowing worm") and words.contains("coiled once") and not words.contains("sail"), "a worm is posed like a person: " + words)
	words = Sculptor.prompt_for({"name": "Candle Toad", "desc": "A bloated toad, with a crown of candles, spitting wax.", "made": true}, "pirate")
	assert(words.contains("candles, spitting wax") and words.contains("no weapon"), "the player's own words are cut, or a toad gets a knife: " + words)
	var known: Array = Rules.bestiary.map(func(e): return str(e.get("slug", ""))) + board.FOLK.keys() + board.SHAPES.keys()
	var files := Array(ResourceLoader.list_directory("res://assets3d/sculpts"))
	assert(files.size() >= 40, "sculpts are missing: %s" % [files])
	for f in files:
		assert(f.begins_with("hero-") or f.begins_with("prop-") or known.any(func(s): return s != "" and (f.get_basename() == s or f.begins_with(s + "-"))), "%s is nobody in the bestiary, so nobody will ever see it" % f)
		var m: Mesh = load("res://assets3d/sculpts/" + f)
		if f.begins_with("hero-"):
			var r: Vector3 = m.get_meta("right")
			var l: Vector3 = m.get_meta("left")
			assert(r.x < -0.08 and l.x > 0.08 and absf(r.y - l.y) < 0.12, "%s would hold a sword in the wrong place: %s %s" % [f, r, l])
		var box := m.get_aabb()
		assert(absf(box.position.y) < 0.01 and absf(box.size.y - 1.0) < 0.01, "%s does not stand on the table: %s" % [f, box])
		assert((m.surface_get_material(0) as BaseMaterial3D).albedo_texture.get_width() >= 512, "%s has no skin and will be bright pink" % f)
		assert(FileAccess.get_file_as_bytes("res://assets3d/sculpts/" + f).size() < 6_000_000, "%s was never slimmed" % f)


## Mana: one pool a character, worked out from the sheet it is asked about.
func _mana() -> void:
	var was: Dictionary = GameState.sheet().duplicate(true)
	var table: Dictionary = Rules.tables["caster_slots"]
	for lv in range(1, 10):
		var s := {"cls": "Wizard", "level": lv}
		assert(Rules.mana_max(s) >= Rules.mana_cost(Rules.top_circle(s)), "a wizard of level %d cannot pay for their best spell" % lv)
		assert(Rules.top_circle(s) == table[str(lv)].size(), "circle %d opens at the wrong level" % Rules.top_circle(s))
	assert(Rules.mana_max({"cls": "Fighter", "level": 9}) == 0 and Rules.mana_max({"cls": "Paladin", "level": 9}) == 20, "steel has none, and a paladin half")
	# A save from before mana opens as full as its slots were, once.
	var old := was.duplicate(true)
	old.erase("mana")
	old.merge({"cls": "Wizard", "classes": [], "level": 5, "features": ["Pact Magic (slots return on a short rest)"], "spells": [{"name": "Fireball", "level": 3}, {"name": "Shield", "level": 1}, {"name": "Sleep", "level": 1}],
		"slots": {"1": {"max": 4, "used": 4}, "2": {"max": 3, "used": 0}, "3": {"max": 2, "used": 1}}}, true)
	GameState.state["sheet"] = old
	assert(int(GameState.sheet()["mana"]) == roundi(28 * 20.0 / 36.0) and not GameState.sheet().has("slots"), "an old save opens with %s" % GameState.sheet()["mana"])
	assert(GameState.sheet()["features"] == ["Pact Magic (spell power returns on a short rest)"], "an old sheet still talks about slots")
	GameState.state["sheet"]["features"] = []
	assert(GameState.cast_spell("Fireball").contains("8/28 left"), "8 mana for a third-circle spell")
	assert(GameState.cast_spell("Fireball").contains("0/28 left"), "...down to the last drop")
	assert(GameState.cast_spell("Shield").begins_with("✋") and int(GameState.sheet()["mana"]) == 0, "what you cannot pay for costs nothing")
	assert(int(GameState.sheet()["mana"]) == 0 and not GameState.state["sheet"].has("slots"), "...and the old slots do not come back")
	GameState.long_rest()
	assert(int(GameState.sheet()["mana"]) == 28, "a night fills it")
	# An hour gives some back to those whose class says so, never past full.
	var s2 := GameState.sheet()
	s2["mana"] = 0
	GameState.set_sheet(s2)
	GameState.short_rest()
	assert(int(GameState.sheet()["mana"]) == 0, "an hour gives a plain caster nothing")
	for hour in [["Pact Magic (…)", 14], ["Arcane Recovery (…)", 21], ["Arcane Recovery (…)", 28], ["Arcane Recovery (…)", 28]]:
		s2 = GameState.sheet()
		s2["features"] = [hour[0]]
		GameState.set_sheet(s2)
		GameState.short_rest()
		assert(int(GameState.sheet()["mana"]) == hour[1], "%s: %s after an hour, not %d" % [hour[0], GameState.sheet()["mana"], hour[1]])
	# Stronger costs more and hits harder, and the board, the dice and the bill agree.
	_stage([4, 5], {"Goblin": [12, 5]})
	assert(Combat.powers("Sleep") == 2 and Combat.powers("Fireball") == 0 and Combat.powers("Shield") == 0, "stronger: as far as you have learned, and only what has dice")
	var weak := Combat.sleep_odds(["Goblin"])
	Combat.combatant("Goblin")["hp"] = 30
	weak = Combat.sleep_odds(["Goblin"])
	Combat.set_power(2)
	assert(int(Combat.attack_of(Combat.combatant("pc"), "Sleep")["n"]) == 11 and float(Combat.sleep_odds(["Goblin"])["Goblin"]) > float(weak["Goblin"]) + 0.5, "two circles up, Sleep reaches a tougher goblin")
	assert(bool(Combat.player_blast("Sleep", [12, 5])["spent"]) and int(GameState.sheet()["mana"]) == 28 - Rules.mana_cost(3), "...and is paid for")
	assert(int(Combat.attack_of(Combat.combatant("Goblin"))["n"]) == int(Combat.attack_of({"id": "x", "name": "Goblin", "side": "enemy"})["n"]), "your power is yours alone")
	# A forged world's own word reaches the player, from where forged worlds are kept.
	var worlds = GameState.global_all().get("cworlds")
	GameState.global_all()["cworlds"] = [{"id": GameState.world_id(), "reskins": {"slots": "Echoes"}}]
	assert(GameState.mana_word() == "Echoes", "the world's own word for it is lost")
	GameState.global_all()["cworlds"] = [] if worlds == null else worlds
	GameState.state["sheet"] = was


## Stamina: what it buys, that the board and the dice agree on it, and that nothing
## you were refused is charged for.
func _stamina() -> void:
	var was: Dictionary = GameState.sheet().duplicate(true)
	var con := {"CON": 14}
	assert(Rules.stamina_max({"cls": "Fighter", "level": 5, "abilities": con}) == 11 and Rules.stamina_max({"cls": "Wizard", "level": 5, "abilities": con}) == 6 \
		and Rules.stamina_max({"cls": "Paladin", "level": 5, "abilities": con}) == 8, "a pool is the wrong size")
	var old := was.duplicate(true)
	old.erase("stamina")
	old.merge({"cls": "Fighter", "classes": [], "level": 5, "hp": 24, "hpMax": 60, "conditions": [], "race": "Human", "abilities": {"STR": 16, "DEX": 10, "CON": 14, "INT": 10, "WIS": 10, "CHA": 10},
		"featUses": {"Second Wind": 1}, "features": ["Second Wind (bonus action: recover 1d10+level HP, once per rest)", "Action Surge (one extra action, once per rest)", "Rage (bonus damage, resist physical, advantage on STR — 2/rest)"]}, true)
	GameState.state["sheet"] = old
	assert(int(GameState.sheet()["stamina"]) == 11 and not str(GameState.sheet()["features"]).contains("rest"), "an old save opens as %s, %s" % [GameState.sheet()["stamina"], GameState.sheet()["features"]])
	for cls in Rules.tables["class_features"]:
		for lv in Rules.tables["class_features"][cls]:
			for f in Rules.tables["class_features"][cls][lv]:
				assert(not (Rules.STAMINA_COST.has(GameState.feature_action_key(str(f))) and str(f).contains("rest)")), "%s says it is counted by rests and is paid for in stamina" % f)
	Combat.save({"active": false, "round": 1, "turn": 0, "combatants": []})
	assert(GameState.feature_why("Second Wind") != "" and GameState.use_feature("Second Wind") == "" and int(GameState.sheet()["stamina"]) == 11, "free healing between fights")
	var pool := func(n: int):
		var s := GameState.sheet()
		s["stamina"] = n
		GameState.set_sheet(s)
	# A hard blow: one more die on the card, and in the dice, and paid for even when it misses.
	_stage([4, 5], {"Goblin": [5, 5]})
	var plain := Combat.forecast("pc", "Goblin")
	Combat.set_way("hard")
	var hard := Combat.forecast("pc", "Goblin")
	assert(int(hard["hi"]) == int(plain["hi"]) + 10 and is_equal_approx(float(hard["chance"]), float(plain["chance"])), "a hard blow is not one more die")
	assert(int(Combat.forecast("Goblin", "pc")["hi"]) == int(Combat.attack_of(Combat.combatant("Goblin"))["n"]) * int(Combat.attack_of(Combat.combatant("Goblin"))["sides"]) + int(Combat.attack_of(Combat.combatant("Goblin"))["plus"]), "your effort is yours alone")
	assert(bool(Combat.player_attack("Goblin")["spent"]) and int(GameState.sheet()["stamina"]) == 9 and Combat.way() == "hard", "a hard blow costs two and stays chosen")
	assert(not bool(Combat.player_attack("Goblin")["spent"]) and int(GameState.sheet()["stamina"]) == 9, "a blow you had no action for was charged")
	Combat.next_turn()
	assert(Combat.way() == "", "a hard blow left on for the foe's turn")
	# A shove: two squares and down, stopped short by walls and bodies.
	pool.call(400)
	var sent := 0
	for i in 200:
		_stage([4, 5], {"Goblin": [5, 5]})
		Combat.set_way("shove")
		var f := Combat.forecast("pc", "Goblin")
		assert(int(f["dc"]) == 14 and int(f["lo"]) <= 1, "a shove of STR +3 at level 5 is against 14, not %s" % f["dc"])
		Combat.player_attack("Goblin")
		assert(Combat.cell_of("Goblin") in [[5, 5], [7, 5]] and int(Combat.combatant("Goblin")["hp"]) == 200, "shoved to %s" % [Combat.cell_of("Goblin")])
		sent += int(Combat.cell_of("Goblin") == [7, 5])
		if i == 0:
			plain = f
	assert(absf(sent / 200.0 - float(plain["chance"])) < 0.15, "the card says %.2f and %d in 200 went" % [plain["chance"], sent])
	assert(int(GameState.sheet()["stamina"]) == 0 and Combat.way() == "", "200 shoves cost 400")
	assert(not Combat.spent(""), "a shove took the action, not the bonus action")
	pool.call(9)
	Combat.set_way("shove")
	assert(not bool(Combat.player_attack("Goblin")["spent"]) and int(GameState.sheet()["stamina"]) == 9, "two bonus actions in a turn")
	pool.call(9)
	_stage([4, 5], {"Goblin": [5, 5], "Wolf": [7, 5]})
	assert(Combat.pushed([4, 5], "Goblin")["path"] == [[6, 5]], "through the one behind")
	_stage([4, 5], {"Goblin": [5, 5], "Wolf": [6, 5]})
	assert(Combat.pushed([4, 5], "Goblin")["path"].is_empty() and bool(Combat.forecast("pc", "Goblin")["ok"]), "with nowhere to go it can still be put down")
	_stage([4, 5], {"Ogre": [5, 5]})
	assert(Combat.pushed([4, 5], "Ogre")["path"] == [[6, 5], [7, 5]], "a big one goes straight back: %s" % [Combat.pushed([4, 5], "Ogre")])
	# A sprint is more ground and keeps the action, once.
	_stage([4, 5], {"Goblin": [12, 5]})
	var ground := int(Combat.move_budget(Combat.data())["left"])
	assert(bool(Combat.maneuver("sprint")["spent"]) and int(Combat.move_budget(Combat.data())["left"]) == ground * 2 and not Combat.spent(""), "a sprint")
	assert(not bool(Combat.maneuver("sprint")["spent"]) and int(GameState.sheet()["stamina"]) == 6, "...once a turn")
	# The class features draw on the same pool, one bonus action between them.
	pool.call(20)
	assert(GameState.use_feature("Second Wind") != "" and GameState.use_feature("Second Wind") == "" and GameState.use_feature("Rage") == "", "one bonus action a turn")
	assert(int(Combat.combatant("pc")["hp"]) == int(GameState.sheet()["hp"]), "the board missed the healing")
	var swings := int(Combat._budget(Combat.data())["attacksLeft"])
	assert(GameState.use_feature("Action Surge") != "" and GameState.use_feature("Action Surge") == "" and int(Combat._budget(Combat.data())["attacksLeft"]) == swings * 2, "a surge, once a turn")
	assert(int(GameState.sheet()["stamina"]) == 12, "wind and surge cost 8, and what was refused nothing")
	Combat.next_turn()
	assert(GameState.use_feature("Rage") == "", "on the foe's turn")
	Combat.next_turn()
	assert(GameState.use_feature("Rage") != "" and GameState.feature_why("Rage").contains("already"), "rage, and not twice")
	pool.call(1)
	Combat.set_way("hard")
	assert(Combat.way() == "" and not bool(Combat.maneuver("sprint")["spent"]) and int(GameState.sheet()["stamina"]) == 1, "what you cannot pay for")
	Combat.save({"active": false, "round": 1, "turn": 0, "combatants": []})
	GameState.short_rest()
	assert(int(GameState.sheet()["stamina"]) == 11, "an hour fills it")
	GameState.state["sheet"] = was


## Down, slowed, afraid: what each does to the odds and the legs, how it is got, how it
## ends, on a foe and on the hero alike.
func _brought_low() -> void:
	var was := GameState.sheet().duplicate(true)
	var s := GameState.sheet()
	s.merge({"cls": "Fighter", "level": 5, "race": "Human", "conditions": [], "features": [], "feats": [], "spells": [], "stamina": 9,
		"hp": 400, "hpMax": 400, "abilities": {"STR": 16, "DEX": 10, "CON": 12, "INT": 10, "WIS": 10, "CHA": 10}}, true)
	GameState.set_sheet(s)
	for nm in Combat.LEAVES:
		assert(Rules.tables["condition_fx"].has(nm) and Rules.tables["condition_desc"].has(nm), "%s is in no table" % nm)
	for e in Rules.bestiary:
		assert(not e.has("leaves") or Combat.LEAVES.has(e["leaves"]), "%s leaves something that is no condition" % e["slug"])
	# Down: easy to hit from beside it, hard from afar, and up again for half its walk.
	_stage([4, 5], {"Goblin": [5, 5]})
	var even := float(Combat.forecast("pc", "Goblin")["chance"])
	var legs := int(Combat.body(Combat.combatant("Goblin"))["speed"])
	Combat._lay_on("Goblin", {"name": "prone"})
	assert(str(Combat.forecast("pc", "Goblin")["mode"]) == "adv" and float(Combat.forecast("pc", "Goblin")["chance"]) > even, "a foe on its back is no easier to hit")
	assert(str(Combat.forecast("Goblin", "pc")["mode"]) == "dis", "it fights as well lying down")
	assert(int(Combat.body(Combat.combatant("Goblin"))["speed"]) == legs / 2, "getting up is free")
	Combat.positions()["Goblin"] = [9, 5]
	assert(str(Combat.forecast("pc", "Goblin", "Fire Bolt")["mode"]) == "dis", "lying down hides it from nobody")
	assert(str(Combat.walk("Goblin", [[9, 5]])["lines"]).contains("gets up") and not Combat.has_cond("Goblin", "prone") and int(Combat.body(Combat.combatant("Goblin"))["speed"]) == legs, "it never got up")
	# Off a ledge, into a fire, or just over: the card and the push ask the same thing.
	_stage([4, 5], {"Goblin": [5, 5]})
	Combat.set_edge([5, 5], [6, 5], "cliff")
	assert(Combat.pushed([4, 5], "Goblin") == {"path": [[6, 5]], "into": "cliff"}, "the ledge: %s" % [Combat.pushed([4, 5], "Goblin")])
	_stage([4, 5], {"Goblin": [5, 5]})
	Combat.data()["cells"]["6,5"] = "firepit"
	Combat._grid_stale = true
	assert(Combat.pushed([4, 5], "Goblin") == {"path": [], "into": "firepit"}, "the fire: %s" % [Combat.pushed([4, 5], "Goblin")])
	var burnt := 0
	for i in 30:
		Combat._shove("Goblin", {"save_mod": 0, "dc": 99, "mode": "", "bless": 0})
	burnt = 200 - int(Combat.combatant("Goblin")["hp"])
	assert(burnt >= 30 and burnt <= 180 and Combat.cell_of("Goblin") == [5, 5], "30 shoves into the fire did %d" % burnt)
	assert(Combat.combatant("Goblin")["conditions"].size() == 1, "down thirty times over")
	# A foe's blow puts you there; you get up when your turn comes, and pay for it.
	_stage([4, 5], {"Wolf": [5, 5]})
	var wolf := Combat.combatant("Wolf")
	assert(str(Combat.attack_of(wolf)["leaves"]) == "prone", "a wolf drags nobody down")
	assert(str(Combat.traits_of("Street Thug")["leaves"]) == "", "dangerous in numbers is not a numbing touch")
	for i in 60:
		if not Combat.has_cond("pc", "prone"):
			Combat._leave_mark(wolf, "pc")
	assert(Combat.has_cond("pc", "prone") and str(Combat.forecast("Wolf", "pc")["mode"]) == "adv", "60 bites and still standing")
	var full := 6
	while str(Combat.current(Combat.data())["id"]) == "pc":
		Combat.next_turn()
	while str(Combat.current(Combat.data())["id"]) != "pc":
		Combat.next_turn()
	assert(not Combat.has_cond("pc", "prone") and int(Combat.move_budget(Combat.data())["left"]) == full / 2 and Combat.pc_move_cells() == full, "you stood up with %d of %d" % [int(Combat.move_budget(Combat.data())["left"]), full])
	Combat._lay_on("pc", {"name": "prone"})
	Combat.move_budget(Combat.data())["left"] = 0
	assert(bool(Combat.maneuver("sprint")["spent"]) and int(Combat.move_budget(Combat.data())["left"]) == full / 2 and not Combat.has_cond("pc", "prone"), "scrambling up on a sprint")
	# Slowed: half your walk, for one turn of yours.
	Combat._lay_on("pc", {"name": "slowed", "by": "", "from": "Wolf", "save": "", "dc": 12, "left": 1})
	assert(Combat.pc_move_cells() == full / 2, "slowed, and as quick as ever")
	assert(Combat.shake_off("pc") == "" and Combat.pc_move_cells() == full, "still slowed after the turn it cost")
	# Afraid: a shaky arm, no step nearer, and once shaken off it stays off.
	_stage([4, 5], {"Demon": [9, 5]})
	var demon := Combat.combatant("Demon")
	for i in 60:
		if not Combat.has_cond("pc", "frightened"):
			Combat._leave_mark(demon, "pc")
	assert(Combat.dreads("pc") == ["Demon"] and str(Combat.forecast("pc", "Demon", "Fire Bolt")["mode"]) == "dis", "afraid of %s" % [Combat.dreads("pc")])
	var gap0 := Combat.gap(Combat.cells_of("pc"), Combat.cells_of("Demon"))
	var ways := Combat.reachable(Combat.cell_of("pc"), 6)
	assert(ways.size() > 5, "too afraid to move at all")
	for k in ways:
		assert(Combat.gap([[int(k.get_slice(",", 0)), int(k.get_slice(",", 1))]], Combat.cells_of("Demon")) >= gap0, "you walked toward it: %s" % k)
	for i in 4:
		Combat.shake_off("pc")
	assert(not Combat.has_cond("pc", "frightened"), "afraid for ever")
	for i in 60:
		Combat._leave_mark(demon, "pc")
	assert(not Combat.has_cond("pc", "frightened"), "afraid again of what you had faced down")
	# A frightened foe with nobody in reach backs off, and a spell can do it.
	_stage([4, 5], {"Goblin": [7, 5]})
	Combat._inflict("Goblin", "frightened", "Fear")
	var run := Combat.plan("Goblin")
	assert(run.has("flees") and int(run["path"].back()[0]) > 7, "a frightened goblin: %s" % [run])
	# A foe wakes a sleeping friend it can walk to, and nobody else's.
	_stage([4, 5], {"Goblin": [14, 5], "Wolf": [16, 5]})
	Combat._inflict("Wolf", "unconscious", "Sleep")
	var kind := Combat.plan("Goblin")
	assert(str(kind.get("wake", "")) == "Wolf", "left asleep: %s" % [kind])
	Combat.rouse("Goblin", "Wolf")
	assert(not Combat._incapable(Combat.combatant("Wolf")) and not Combat.plan("Goblin").has("wake"), "shaken and still asleep")
	Combat.save({"active": false, "round": 1, "turn": 0, "combatants": []})
	GameState.state["sheet"] = was


## What a class says it does in a fight, it does: on the card, in the dice, and once.
func _class_features() -> void:
	var was := GameState.sheet().duplicate(true)
	var be := func(cls: String, sub: String, feats: Array, more := {}):
		var s := GameState.sheet()
		s.merge({"cls": cls, "subclass": sub, "classes": [], "level": 5, "race": "Human", "conditions": [], "feats": [], "featUses": {}, "spells": [], "stamina": 99, "mana": 99,
			"features": feats, "hp": 40, "hpMax": 40, "abilities": {"STR": 16, "DEX": 16, "CON": 12, "INT": 14, "WIS": 16, "CHA": 14}}, true)
		s.merge(more, true)
		GameState.set_sheet(s)
	var stage := func(foes: Dictionary, weapon := "Longsword"):
		_stage([4, 5], foes, weapon)
		var s := GameState.sheet()
		s["hp"] = 40
		GameState.set_sheet(s)
		Combat.combatant("pc").merge({"hp": 40, "hpMax": 40}, true)
	var why := func(f: Dictionary) -> Array: return f["atk"]["extras"].map(func(e): return e["why"])

	# BT-19: no single blow takes the unhurt from full health to the ground, and the next
	# one does. Foes never grow tougher faster than they did the level before by much: a
	# hero hits no harder from 1 to 4, and 3 used to be the worst level of all.
	be.call("Fighter", "", [], {"race": "Human"})
	stage.call({"Goblin": [5, 5]})
	assert(int(Combat._hurt_pc(99)["hp"]) == 1 and int(Combat._hurt_pc(99)["hp"]) == 0, "felled in one blow, or never")
	var last := 0.0
	for lv in range(1, 12):
		be.call("Fighter", "", [], {"level": lv})
		var pace := Combat._foe_pace()
		assert(pace > last and (lv >= 5 or lv == 1 or pace - last < 0.21), "level %d: foes jump from %.2f to %.2f" % [lv, last, pace])
		last = pace

	# Sneak Attack: the biggest one you have, with a friend beside it, nobody left on your
	# side or advantage, a light weapon, once a round, and the dice keep the card's word.
	var pal := func(at: Array):
		var cc := Combat.data()
		cc["combatants"].append({"id": "cmp0", "name": "Pal", "hp": 9, "hpMax": 9, "ac": 12, "init": 1, "side": "ally", "conditions": []})
		Combat.save(cc)
		Combat.save_positions(Combat.positions().merged({"cmp0": at}))
	be.call("Rogue", "", ["Sneak Attack 1d6 (…)", "Sneak Attack 3d6"])
	stage.call({"Goblin": [5, 5]}, "Shortsword")
	assert(why.call(Combat.forecast("pc", "Goblin")) == ["Sneak Attack"], "a rogue on their own has no sneak attack")
	pal.call([1, 5])
	var alone := Combat.forecast("pc", "Goblin")
	assert(why.call(alone).is_empty(), "a sneak attack with your friend across the room")
	Combat._lay_on("Goblin", {"name": "prone"})
	var f := Combat.forecast("pc", "Goblin")
	assert(why.call(f) == ["Sneak Attack"] and int(f["hi"]) == int(alone["hi"]) + 18 and int(f["lo"]) == int(alone["lo"]) + 3, "sneak attack adds 3d6: %s to %s" % [alone["hi"], f["hi"]])
	for i in 300:
		var n := Combat._damage(f["atk"])
		assert(n >= int(f["lo"]) and n <= int(f["hi"]), "%d damage, and the card says %d to %d" % [n, f["lo"], f["hi"]])
	Combat._use_extras(f["atk"])
	assert(why.call(Combat.forecast("pc", "Goblin")).is_empty(), "two sneak attacks in a round")
	stage.call({"Goblin": [5, 5]}, "Shortsword")
	pal.call([6, 5])
	assert(why.call(Combat.forecast("pc", "Goblin")) == ["Sneak Attack"], "a friend beside it is not enough")
	Combat._lay_on("pc", {"name": "prone"})
	assert(why.call(Combat.forecast("pc", "Goblin")).is_empty(), "a sneak attack at disadvantage")
	stage.call({"Goblin": [5, 5]}, "Greatsword")
	Combat._lay_on("Goblin", {"name": "prone"})
	assert(why.call(Combat.forecast("pc", "Goblin")).is_empty(), "a sneak attack with a greatsword")
	# Hunter and Assassin.
	be.call("Ranger", "Hunter", [])
	stage.call({"Goblin": [5, 5]})
	assert(why.call(Combat.forecast("pc", "Goblin")).is_empty(), "Colossus Slayer on an unhurt foe")
	Combat._hurt("Goblin", 5)
	assert(why.call(Combat.forecast("pc", "Goblin")) == ["Colossus Slayer"], "Colossus Slayer")
	be.call("Rogue", "Assassin", [])
	stage.call({"Goblin": [5, 5]})
	assert(str(Combat.forecast("pc", "Goblin")["mode"]) == "adv", "an assassin with no eye for who has not moved")
	Combat.next_turn()
	assert(str(Combat.forecast("pc", "Goblin")["mode"]) == "", "...it is moving now")

	# Rage: half from a foe's blow, not from fire unless you are the bear; over with the fight.
	be.call("Barbarian", "", ["Rage (…)", "Reckless Attack (…)", "Brutal Critical (…)"], {"spells": [{"name": "Fireball", "level": 3}]})
	stage.call({"Ogre": [5, 5]}, "Greataxe")
	var hit := int(Combat.forecast("Ogre", "pc")["hi"])
	var burn := int(Combat.forecast("pc", "pc", "Fireball", [4, 5])["hi"])
	assert(GameState.use_feature("Rage") != "" and Combat.shown(Combat.combatant("pc")).contains("raging"), "rage")
	assert(absi(int(Combat.forecast("Ogre", "pc")["hi"]) * 2 - hit) <= 1, "raging, an ogre still does %d of %d" % [int(Combat.forecast("Ogre", "pc")["hi"]), hit])
	assert(int(Combat.forecast("pc", "pc", "Fireball", [4, 5])["hi"]) == burn, "rage does not put out fires")
	be.call("Barbarian", "Totem Warrior (Bear)", ["Rage (…)"], {"conditions": [{"name": "raging", "rounds": 9}], "spells": [{"name": "Fireball", "level": 3}]})
	assert(int(Combat.forecast("pc", "pc", "Fireball", [4, 5])["hi"]) * 2 <= burn + 1, "the bear's does")
	# Reckless: yours at advantage, theirs too, until your next turn.
	be.call("Barbarian", "", ["Reckless Attack (…)", "Brutal Critical (…)", "Extra Attack"])
	stage.call({"Ogre": [5, 5]}, "Greataxe")
	assert(Combat.ways() == ["hard", "shove", "reckless"] and str(Combat.forecast("Ogre", "pc")["mode"]) == "", "ways: %s" % [Combat.ways()])
	Combat.set_way("reckless")
	assert(str(Combat.forecast("pc", "Ogre")["mode"]) == "adv", "reckless")
	Combat.player_attack("Ogre")
	Combat.set_way("hard")
	assert(str(Combat.forecast("pc", "Ogre")["mode"]) == "adv" and str(Combat.forecast("Ogre", "pc")["mode"]) == "adv", "the second blow, and the ogre's")
	while str(Combat.current(Combat.data())["id"]) == "pc":
		Combat.next_turn()
	assert(str(Combat.forecast("Ogre", "pc")["mode"]) == "adv", "it forgot how open you are")
	while str(Combat.current(Combat.data())["id"]) != "pc":
		Combat.next_turn()
	assert(str(Combat.forecast("Ogre", "pc")["mode"]) == "" and str(Combat.forecast("pc", "Ogre")["mode"]) == "", "reckless for ever")
	var top := 0
	for i in 400:
		top = maxi(top, Combat._damage(Combat.forecast("pc", "Ogre")["atk"], true))
	assert(top > 12 * 2 + 3 and top <= 12 * 3 + 3, "a brutal critical is three dice: %d" % top)

	Combat.set_way("reckless")
	GameState.sheet()["conditions"].append({"name": "wild shape (9 left)", "soak": 9, "rounds": 9})
	assert(Combat.way() == "" and Combat.ways() == ["hard", "shove"], "a reckless wolf")

	# A smite: mana, only when it lands, more against the undead. All-out: worse odds, +10.
	be.call("Paladin", "", ["Divine Smite (…)"], {"feats": ["Great Weapon Master"], "mana": 5})
	stage.call({"Goblin": [5, 5], "Skeleton": [4, 6]}, "Greatsword")
	alone = Combat.forecast("pc", "Goblin")
	Combat.set_way("smite")
	assert(int(Combat.forecast("pc", "Goblin")["hi"]) == int(alone["hi"]) + 16 and int(Combat.forecast("pc", "Skeleton")["atk"]["extras"][0]["n"]) == 3, "a smite is 2d8, 3d8 on the dead")
	var before := int(Combat.combatant("Goblin")["hp"])
	Combat.player_attack("Goblin")
	var landed := int(Combat.combatant("Goblin")["hp"]) < before
	assert(int(GameState.sheet()["mana"]) == (3 if landed else 5), "a smite that %s left %d mana" % ["landed" if landed else "missed", int(GameState.sheet()["mana"])])
	Combat.set_way("allout")
	assert(int(Combat.forecast("pc", "Goblin")["lo"]) == int(alone["lo"]) + 10 and absf(float(alone["chance"]) - float(Combat.forecast("pc", "Goblin")["chance"]) - 0.25) < 0.001, "all-out")

	# A ward, a beast's hide: hurt before you are. The beast bites, runs, cannot cast, can be shed.
	be.call("Wizard", "Abjurer", ["Arcane Ward"])
	stage.call({"Goblin": [5, 5]})
	assert(GameState.use_feature("Arcane Ward") != "" and GameState.soaking() == 12 and GameState.feature_why("Arcane Ward") != "", "a ward of %d" % GameState.soaking())
	var said := str(Combat._hurt_pc(5)["lost"])
	assert(int(GameState.sheet()["hp"]) == 40 and GameState.soaking() == 7 and said.contains("5 of it"), "through the ward: %s" % said)
	Combat._hurt_pc(10)
	assert(int(GameState.sheet()["hp"]) == 37 and GameState.soaking() == 0 and not Combat.shown(Combat.combatant("pc")).contains("warded"), "a spent ward")
	be.call("Druid", "", ["Wild Shape (…)"], {"spells": [{"name": "Fire Bolt", "level": 0}]})
	stage.call({"Goblin": [5, 5]})
	var legs := Combat.pc_move_cells()
	assert(GameState.use_feature("Wild Shape") != "" and GameState.in_form() and Combat.spent("") and Combat.pc_move_cells() == legs + 2, "a wolf")
	f = Combat.forecast("pc", "Goblin")
	assert(str(f["atk"]["name"]) == "jaws" and int(f["hi"]) == 19 and str(f["atk"]["leaves"]) == "prone" and GameState.cast_spell("Fire Bolt").begins_with("✋"), "its jaws: %s" % [f["atk"]])
	Combat._hurt_pc(18)
	assert(not GameState.in_form() and int(GameState.sheet()["hp"]) == 37 and Combat.pc_move_cells() == legs, "the shape takes 15 and falls away")
	Combat.next_turn()
	while str(Combat.current(Combat.data())["id"]) != "pc":
		Combat.next_turn()
	assert(GameState.use_feature("Wild Shape") != "" and GameState.feature_uses_left("Wild Shape") == 1 and GameState.use_feature("Wild Shape") != "" and not GameState.in_form(), "you cannot stop being a wolf")

	# The bard's die is for one roll; mockery is offered when a blow lands; the dead are turned.
	be.call("Bard", "College of Lore", ["Bardic Inspiration d6 (…)", "Cutting Words"])
	stage.call({"Goblin": [5, 5]})
	assert(GameState.use_feature("Bardic Inspiration") != "" and int(Combat.forecast("pc", "Goblin")["bless"]) == 8, "inspired")
	Combat.player_attack("Goblin")
	assert(int(Combat.forecast("pc", "Goblin")["bless"]) == 0 and Combat.available_reactions(15, 12) == ["mock"], "one die, one roll; %s" % [Combat.available_reactions(15, 12)])
	be.call("Cleric", "Life Domain", ["Channel Divinity (1/rest) — Turn Undead"], {"spells": [{"name": "Cure Wounds", "level": 1}]})
	stage.call({"Goblin": [5, 5]})
	assert(GameState.feature_why("Channel Divinity").contains("no undead") and int(Combat.heal_dice("Cure Wounds")[2]) == 6, "nobody to turn; life mends %s" % [Combat.heal_dice("Cure Wounds")])
	stage.call({"Zombie": [6, 5], "Goblin": [5, 5], "Skeleton": [20, 5]})
	assert(Combat.turnable().map(func(m): return m["id"]) == ["Zombie"], "the near dead only: %s" % [Combat.turnable()])
	var turned := 0
	for i in 40:
		Combat.combatant("Zombie")["conditions"] = []
		Combat.turn_undead()
		turned += int(Combat.dreads("Zombie") == ["pc"])
	assert(turned > 10 and turned < 40, "40 holy words turned it %d times" % turned)
	Combat.combatant("Zombie")["conditions"] = []
	assert(GameState.use_feature("Channel Divinity").contains("Turn Undead") and Combat.spent(""), "a holy word is your action")
	# A surge is a whole extra action, whatever the first one was.
	be.call("Paladin", "", ["Action Surge (…)", "Lay on Hands (…)", "Extra Attack"], {"spells": [{"name": "Fire Bolt", "level": 0}]})
	for first in ["Lay on Hands", "Fire Bolt", "dash"]:
		stage.call({"Goblin": [5, 5]})
		GameState.apply_hp(-30)
		assert(GameState.use_feature("Action Surge") != "" and int(Combat._budget(Combat.data())["attacksLeft"]) == 4, "a surge")
		match first:
			"Lay on Hands": GameState.use_feature(first)
			"Fire Bolt": Combat.player_spell("Goblin", first)
			"dash": Combat.maneuver(first)
		assert(int(Combat._budget(Combat.data())["attacksLeft"]) == 2, "%s ate the surge: %d attacks left" % [first, int(Combat._budget(Combat.data())["attacksLeft"])])
	# What blood gives: a half-orc does not fall the first time, a halfling is brave.
	be.call("Fighter", "", [], {"race": "Half-Orc"})
	stage.call({"Demon": [5, 5]})
	assert(int(Combat._hurt_pc(99)["hp"]) == 1 and int(Combat._hurt_pc(99)["hp"]) == 0, "relentless, once")
	be.call("Fighter", "", [], {"race": "Halfling"})
	assert(GameState.has_trait("Brave") and not GameState.has_trait("Relentless"), "gifts of blood")
	be.call("Barbarian", "", ["Rage (…)"], {"conditions": [{"name": "raging", "rounds": 9}]})
	stage.call({"Goblin": [5, 5]})
	Combat.finish()
	assert(not GameState.raging(), "still raging at breakfast")
	Combat.save({"active": false, "round": 1, "turn": 0, "combatants": []})
	GameState.state["sheet"] = was


## A fight can end with feet as well as steel: theirs when their nerve goes, yours by
## the edge of the field.
## Up is worth something, down is where a shove sends you; a friend behind the target;
## a door between you; and a companion who does as told.
## Anyone can die, a friend can stop it, and the way back has a price and an end.
func _dying_and_back() -> void:
	var keep := GameState.state.duplicate(true)
	GameState.state["sheet"].merge({"features": [], "conditions": [], "race": "Human", "feats": [], "hp": 20, "hpMax": 20, "level": 1, "gold": 100, "spells": [],
		"companions": [{"name": "Brenna", "role": "guard", "cls": "Fighter", "level": 1, "ac": 14, "hpMax": 12, "hp": 12}]}, true)
	GameState.state["world"] = {"here": "Nowhere"}
	GameState.state["quests"] = []
	var ends := {"stable": 0, "dead": 0, "revived": 0}
	var lay := func() -> Dictionary:
		_stage([4, 5], {"Goblin": [9, 5]})
		Combat.data()["combatants"].append({"id": "cmp0", "name": "Brenna", "hp": 0, "hpMax": 12, "ac": 14, "init": 20, "side": "ally", "conditions": []})
		Combat.positions()["cmp0"] = [5, 5]
		return Combat.combatant("cmp0")
	for i in 400:
		var b: Dictionary = lay.call()
		assert(Combat.dying(b) and not Combat.is_dead(b), "down is dying, not dead")
		while Combat.dying(b):
			var r := Combat.death_save("cmp0")
			for k in ends:
				ends[k] += int(r[k])
		assert(Combat.death_save("cmp0").is_empty(), "a save after it is settled")
	assert(ends["stable"] + ends["dead"] + ends["revived"] == 400 and ends["dead"] > 120 and ends["dead"] < 205, "left alone, about four in ten die: %s" % ends)
	# Steadied by hand: it costs the action, and only from beside them.
	var held := 0
	for i in 200:
		var b: Dictionary = lay.call()
		assert(Combat.steady("pc", "cmp0") != "", "beside her, and it cannot be tried")
		held += int(bool(b.get("ds", {}).get("stable", false)))
		assert(Combat.steady("pc", "cmp0") == "", "twice in one turn")
	assert(absi(held * 100 / 200 - Combat.steady_odds("pc")) < 14, "said %d%%, was %d of 200" % [Combat.steady_odds("pc"), held])
	lay.call()
	Combat.positions()["cmp0"] = [8, 9]
	assert(Combat.steady("pc", "cmp0") == "", "steadied from across the room")
	# Healing gets up the dying, never the dead.
	var b: Dictionary = lay.call()
	b["ds"] = {"s": 0, "f": 2}
	Combat._mend("cmp0", 4)
	assert(int(b["hp"]) == 4 and not b.has("ds"), "healed, and still counting failures")
	b["hp"] = 0
	b["ds"] = {"s": 0, "f": 3, "dead": true}
	assert(Combat.aid_why("Cure Wounds", "cmp0").contains("dead"), "a cure for death")
	# The fight ends: she leaves the party, and a quest with an end is on the books.
	assert(Combat.finish(true)["died"] == ["Brenna"], "nobody noticed")
	assert(GameState.sheet()["companions"].is_empty() and GameState.fallen().has("Brenna"), "the dead walk on")
	var q: Dictionary = GameState.state["quests"].back()
	assert(str(q["fallen"]) == "Brenna" and str(q["status"]) == "active", "no way back was offered")
	assert(Chronicle.merge_quests(GameState.state["quests"], []).any(func(x): return x.has("fallen")), "the narrator threw her quest away")
	assert(GameState.fallen_text().contains("Brenna is DEAD"), "the narrator was not told")
	GameState.add_companion("Brenna", "guard")
	assert(GameState.sheet()["companions"].is_empty(), "the narrator talked her back to life")
	# The rite: in the right place, paid for, and won.
	var rec: Dictionary = GameState.fallen()["Brenna"]
	rec["place"] = "Elsewhere"
	assert(GameState.begin_rite("Brenna").has("why"), "held anywhere")
	rec["place"] = "Nowhere"
	GameState.state["sheet"]["gold"] = 10
	assert(GameState.begin_rite("Brenna").has("why") and int(GameState.sheet()["gold"]) == 10, "held on credit")
	GameState.state["sheet"]["gold"] = 100
	assert(GameState.begin_rite("Brenna").has("foes") and int(GameState.sheet()["gold"]) == 60, "the price was not taken")
	assert(GameState.end_rite(false) != "" and GameState.fallen().has("Brenna"), "a lost rite brings her back")
	GameState.begin_rite("Brenna")
	assert(GameState.end_rite(true) != "" and int(GameState.sheet()["companions"][0]["hp"]) == 6 and GameState.fallen().is_empty(), "won, and she is not back on half her health")
	assert(str(GameState.state["quests"].back()["status"]) == "done" and GameState.end_rite(true) == "", "...once")
	# Your own death: borrowed time, half a life, and it runs out.
	GameState.lay_low("pc")
	GameState.apply_hp(9999)
	assert(GameState.on_loan() and int(GameState.sheet()["hp"]) == 10, "a whole life on borrowed time")
	assert(GameState.fall_on_loan() and int(GameState.fallen()["pc"]["until"]) == int(GameState.clock().get("day", 1)) + 5, "falling again costs nothing")
	GameState.lay_low("Brenna")
	GameState.state["clock"] = GameState.clock().merged({"day": int(GameState.clock().get("day", 1)) + 6}, true)
	GameState._creep_fallen()
	assert(GameState.tale_over() and GameState.fallen().has("Brenna"), "your days ran out before hers")
	# Gone for good, and the twin at the door: hers for her, yours for you.
	GameState.fallen()["Brenna"]["until"] = 0
	var seen := {}
	for i in 60:
		GameState._fallen_book()["Brenna"].merge({"status": "waiting", "until": 0}, true)
		GameState._fallen_book()["Brenna"].erase("twin")
		GameState._creep_fallen()
		seen[GameState.twin_of("Brenna")] = true
	assert(seen.has("") and seen.size() > 2 and not seen.has("Brenna"), "the twin always comes, or never: %s" % [seen.keys()])
	GameState._fallen_book()["Brenna"].merge({"twin": "Drenna", "was": {"name": "Brenna", "role": "guard", "level": 1, "hpMax": 12, "hp": 0}}, true)
	GameState.take_twin("Brenna")
	var dr: Dictionary = GameState.sheet()["companions"].back()
	assert(str(dr["name"]) == "Drenna" and int(dr["hp"]) == 12 and GameState.twins().is_empty(), "the twin did not join")
	assert(GameState.fallen_text().contains("Drenna is the living twin of the dead Brenna"), "the narrator does not know who that is")
	GameState.state["sheet"]["name"] = "Sir Oswin"
	assert(GameState.twin_name("Sir Oswin").begins_with("Sir ") and GameState.twin_name("Sir Oswin").ends_with("oswin"), GameState.twin_name("Sir Oswin"))
	GameState._fallen_book()["pc"]["twin"] = "Sir Boswin"
	GameState.take_twin("pc")
	assert(not GameState.tale_over() and str(GameState.sheet()["name"]) == "Sir Boswin" and int(GameState.sheet()["hp"]) == 20 and int(GameState.sheet()["gold"]) == 20, "not the same person in all but name")
	assert(GameState.fallen_text().contains("Sir Oswin is DEAD") and GameState.fallen_text().contains("I am the living twin"), "nobody remembers Oswin")
	GameState.lay_low("pc")
	GameState.fallen()["pc"].merge({"until": 0, "twin": "Sir Koswin"}, true)
	assert(GameState.twin_line("pc").contains("The triplet"), "a twin's twin is a triplet")
	GameState.make_way()
	assert(GameState.sheet()["companions"].size() == 1 and str(GameState.sheet()["name"]) == "" and GameState.inv()["items"].is_empty() and not GameState.tale_over(), "the table was not cleared for a new hero")
	# A permadeath table has no way back; and every world has a rite whose guards exist.
	GameState.state["world"] = {"here": "Nowhere", "rules": {"permadeath": true}}
	GameState.lay_low("pc")
	assert(GameState.tale_over(), "permadeath with a second chance")
	for fam in WorldSkin.FAMILIES:
		for foe in Rules.tables["rites"][fam]["guards"]:
			assert(Rules.bestiary.any(func(m): return str(m["name"]) == str(foe)), "%s: no such guard as %s" % [fam, foe])
	Combat.save({"active": false, "round": 1, "turn": 0, "combatants": []})
	GameState.state = keep
	print("  dying: of 400 left alone %d died, %d steadied, %d got up; steadied by hand %d of 200" % [ends["dead"], ends["stable"], ends["revived"], held])


func _high_ground() -> void:
	var was := GameState.sheet().duplicate(true)
	GameState.state["sheet"].merge({"features": [], "conditions": [], "race": "Human", "feats": []}, true)
	var raise := func(high: Dictionary) -> void:
		Combat.save(Combat.data().merged({"high": high}, true))
	var mod := func(a: String, b: String) -> int: return int(Combat.forecast(a, b)["atk"]["mod"])
	# A ledge: the hero above it at 5,5, the goblin below it at 6,5.
	_stage([5, 5], {"Goblin": [6, 5]})
	var level_mod: int = mod.call("pc", "Goblin")
	var its_mod: int = mod.call("Goblin", "pc")
	Combat.set_edge([5, 5], [6, 5], "cliff")
	raise.call({"5,5": 1})
	assert(mod.call("pc", "Goblin") == level_mod + Combat.EDGE and str(Combat.forecast("pc", "Goblin")["cover"]) == "none", "nothing gained from above")
	assert(mod.call("Goblin", "pc") == its_mod and str(Combat.forecast("Goblin", "pc")["cover"]) == "half", "the lip hides nobody")
	assert(Combat.step_cost([6, 5], [5, 5]) == 2 and Combat.step_cost([5, 5], [6, 5]) == 1, "up costs, down does not")
	assert(Combat.pushed([4, 5], "Goblin")["into"] == "" and Combat.pushed([7, 5], "Goblin")["path"].is_empty(), "shoved up a ledge")
	raise.call({"6,5": 3})
	assert(Combat.pushed([5, 5], "Goblin")["into"] == "", "falling along the flat")
	Combat.set_edge([6, 5], [7, 5], "cliff")
	assert(Combat.pushed([5, 5], "Goblin") == {"path": [[7, 5]], "into": "cliff"}, "...and off the edge")
	Combat._shove("Goblin", {"save_mod": 0, "dc": 99, "mode": "", "bless": 0})
	var fell := 200 - int(Combat.combatant("Goblin")["hp"])
	assert(fell >= 3 and fell <= 18 and Combat.cell_of("Goblin") == [7, 5], "15 ft is 3d6, not %d" % fell)
	# Flanked: a friend straight across from you, close and on its feet.
	var befriend := func(at: Array, foe: String) -> Dictionary:
		_stage([4, 5], {foe: [5, 5]})
		Combat.data()["combatants"].append({"id": "Brenna", "name": "Brenna", "hp": 30, "hpMax": 30, "ac": 14, "init": 20, "side": "ally", "conditions": []})
		Combat.positions()["Brenna"] = at
		return Combat.combatant("Brenna")
	befriend.call([6, 5], "Goblin")
	assert(mod.call("pc", "Goblin") == level_mod + Combat.EDGE and mod.call("Brenna", "Goblin") > 0, "a friend behind it is worth nothing")
	assert(mod.call("Goblin", "pc") == its_mod, "it flanks you alone")
	Combat._lay_on("Brenna", {"name": "unconscious"})
	assert(mod.call("pc", "Goblin") == level_mod, "a sleeper flanks")
	for at in [[5, 4], [4, 4], [7, 5]]:
		befriend.call(at, "Goblin")
		assert(mod.call("pc", "Goblin") == level_mod, "flanked from %s" % [at])
	_stage([5, 5], {"Goblin": [4, 5], "Bandit": [6, 5]})
	assert(mod.call("Goblin", "pc") == its_mod + Combat.EDGE, "they do not do it to you")
	# Orders: hold still, stay by you, hit who you hit.
	for told in ["hold", "close", "mine"]:
		befriend.call([4, 6], "Goblin")
		Combat.data()["combatants"].append({"id": "Orc", "name": "Orc", "hp": 90, "hpMax": 90, "ac": 5, "init": 4, "side": "enemy", "conditions": []})
		Combat.positions()["Orc"] = [4, 11]
		Combat.positions()["Goblin"] = [9, 5]
		Combat.combatant("Brenna")["order"] = told
		Combat.save(Combat.data().merged({"mark": "Goblin"}, true))
		var p := Combat.plan("Brenna")
		match told:
			"hold": assert(p["path"].size() <= 1, "told to hold, and walks %s" % [p])
			"close": assert(Combat.distance(p["path"].back(), [4, 5]) <= Combat.CLOSE and str(p["target"]) == "", "told to stay close: %s" % [p])
			"mine": assert(str(p["target"]) == "Goblin", "told to hit your target: %s" % [p])
	var seen := {}
	for i in Combat.ORDERS.size():
		Combat.next_order("Brenna")
		seen[Combat.combatant("Brenna")["order"]] = true
	assert(seen.size() == Combat.ORDERS.size(), "an order nobody can give")
	# A door in a wall right across the field: shut, it hides you; walked through, it stands open.
	_stage([4, 5], {"Bandit": [6, 5]})
	for y in Combat.MAP_ROWS:
		Combat.set_edge([4, y], [5, y], "wall" if y != 5 else "door_open")
	assert(bool(Combat.forecast("Bandit", "pc", "", [5, 5])["ok"]) and not Combat.door_by("pc").is_empty(), "nothing in the way yet")
	var left := int(Combat.move_budget(Combat.data())["left"])
	assert(Combat.swing_door() != "" and int(Combat.move_budget(Combat.data())["left"]) == left - 1, "the door does not shut")
	assert(not Combat.has_los([4, 5], [6, 5]) and not bool(Combat.forecast("Bandit", "pc", "", [5, 5])["ok"]), "it strikes through a shut door")
	assert(Combat._walk_from([5, 5], 9, 1)["cost"][Vector2i(4, 5)] == 1 + Combat.OPENING, "a shut door costs nothing to open")
	Combat.positions()["pc"] = [2, 5]
	var in_by := Combat.plan("Bandit")
	assert(not in_by["path"].is_empty() and int(in_by["path"].back()[0]) <= 4, "a shut door keeps it out for good: %s" % [in_by])
	Combat.walk("Bandit", in_by["path"])
	assert(Combat.edge_between([4, 5], [5, 5]) == "door_open", "it walked through a shut door")
	GameState.set_sheet(was)


func _running_away() -> void:
	var was := GameState.sheet().duplicate(true)
	GameState.state["sheet"].merge({"features": [], "conditions": [], "race": "Human", "feats": []}, true)
	var nerve := func(nm: String) -> String: return str(Combat.traits_of(nm)["nerve"])
	assert(nerve.call("Goblin") == "low" and nerve.call("Skeleton") == "none" and nerve.call("Hobgoblin") == "some" and nerve.call("Combat Drone") == "none", "the bestiary's nerve: %s" % [["Goblin", "Skeleton", "Hobgoblin", "Combat Drone"].map(nerve)])
	assert(nerve.call("Clockwork Sentry") == "none" and nerve.call("Cowardly Poacher") == "low" and nerve.call("Border Rider") == "some", "...and an invented foe's, by its words: %s" % [["Clockwork Sentry", "Cowardly Poacher", "Border Rider"].map(nerve)])
	# Asked once for each reason, never while it is whole and in company.
	var ran := {"Goblin": 0, "Hobgoblin": 0, "Zombie": 0}
	for nm in ran:
		for i in 60:
			_stage([4, 5], {nm: [8, 5], "Bandit": [9, 2]})
			assert(Combat.lose_heart(nm) == "", "%s ran from nothing" % nm)
			Combat._hurt("Bandit", 999)
			var said := Combat.lose_heart(nm)
			assert((said != "") == Combat.has_cond(nm, "routed") and Combat.lose_heart(nm) == "", "asked twice for one reason")
			ran[nm] += int(said != "")
	assert(ran["Zombie"] == 0 and ran["Goblin"] > ran["Hobgoblin"] and ran["Hobgoblin"] > 4 and ran["Goblin"] < 60, "who ran, of 60: %s" % [ran])
	_stage([4, 5], {"Goblin": [8, 5]})
	Combat._hurt("Goblin", 140)
	assert(Combat.lose_heart("Goblin") == "" and Combat.combatant("Goblin")["asked"].is_empty(), "it is still well enough")
	Combat._hurt("Goblin", 20)
	Combat.lose_heart("Goblin")
	assert(Combat.combatant("Goblin")["asked"] == ["hurt"], "badly hurt is a reason")
	_check_spoils()
	_check_words()
	_check_marks()
	_check_way_out()
	# It runs without a blow, for the nearest rim that is not past you, twice its walk a turn.
	_stage([4, 5], {"Goblin": [5, 5]})
	Combat._lay_on("Goblin", {"name": "routed"})
	assert(Combat.all_routed() and Combat.shown(Combat.combatant("Goblin")) == "fleeing", "routed")
	var p := Combat.plan("Goblin")
	assert(p.has("flees") and str(p["target"]) == "" and p["path"].back() == Combat.OFF and int(p["path"][-2][0]) >= 5, "its way out: %s" % [p])
	assert(Combat.provokers("Goblin", p["path"]) == ["pc"], "it turns its back on you for nothing")
	Combat.spend_reaction("pc")
	var w := Combat.walk("Goblin", p["path"])
	assert(w.has("out") and Combat.cell_of("Goblin") == p["path"][-2] and not Combat.won(), "it stands at the rim: %s" % [w])
	Combat.depart("Goblin")
	assert(Combat.won() and Combat.hostiles("pc").is_empty() and not Combat.ensure_positions().has("Goblin"), "gone, and off the board")
	var worth := roundi(400 * Combat._full_pace() / Combat._foe_pace())      # before it levels you up
	assert(Combat.finish()["xp"] == worth, "driving it off teaches as much as killing it")
	# Boxed in, it has nothing to lose.
	_stage([4, 5], {"Goblin": [6, 5]})
	var c := Combat.data()
	for x in range(3, 9):
		for y in range(3, 8):
			if x in [3, 8] or y in [3, 7]:
				c["cells"]["%d,%d" % [x, y]] = "outcrop"
	Combat.save(c)
	Combat._lay_on("Goblin", {"name": "routed"})
	assert(Combat.way_out("Goblin").is_empty() and str(Combat.plan("Goblin")["target"]) == "pc", "cornered, it fights")
	assert(Combat.way_out("pc", true).is_empty(), "...and so are you")
	# Your own way: as far as your legs go, and out only with a step to spare.
	_stage([8, 5], {"Orc": [9, 5]})
	var way := Combat.way_out("pc")
	var cost := int(way["costs"].back())
	assert(cost > 0 and not bool(Combat.leg(way, cost)["out"]) and bool(Combat.leg(way, cost + 1)["out"]) and Combat.leg(way, cost - 1)["path"].size() == way["path"].size() - 1, "a leg of %s" % [way])
	assert(Combat.provokers("pc", [Combat.cell_of("pc"), Combat.OFF]) == ["Orc"], "stepping off beside a foe is free")
	Combat.save({"active": false, "round": 1, "turn": 0, "combatants": []})
	GameState.state["sheet"] = was


## Mending, blessing, stepping away, and spells that take hold.
func _aid_and_control() -> void:
	var was: Dictionary = GameState.sheet().duplicate(true)
	var fx: Dictionary = Rules.tables["condition_fx"]
	var known: Array = []
	for sp in Rules.spells:
		if sp.has("does"):
			known.append({"name": sp["name"], "level": sp["level"]})
			assert(sp["does"] in ["heal", "step"] or fx.has(sp["does"]), "%s does something no rule knows: %s" % [sp["name"], sp["does"]])
			assert(sp["does"] in ["step", "unconscious"] or Combat.is_aid(str(sp["name"])) or Combat.is_mark(str(sp["name"])) or str(Combat.attack_of({"id": "pc"}, str(sp["name"]))["save"]) != "", "%s takes hold and names no save" % sp["name"])
	GameState.state["sheet"].merge({"cls": "Cleric", "level": 9, "features": [], "spells": known, "mana": 99999, "conditions": [], "hpMax": 24}, true)
	var fresh := func(foes: Dictionary, friend: Array):
		_stage([4, 5], foes)
		Combat.data()["combatants"].append({"id": "cmp0", "name": "Kara", "hp": 5, "hpMax": 20, "ac": 12, "init": 5, "side": "ally", "conditions": []})
		var pos := Combat.positions()
		pos["cmp0"] = friend
		Combat.save_positions(pos)
	var put := func(key: String, v):
		var c := Combat.data()
		c[key] = v
		Combat.save(c)
	var turn := func(): put.call("_pcb", {"round": 1, "attacksLeft": 1, "attacksMax": 1})
	# Mending: the dice shown, the reach shown, and nothing spent on a refusal.
	fresh.call({"Goblin": [5, 5], "Ogre": [14, 6]}, [4, 6])
	var d := Combat.heal_dice("Cure Wounds")
	var r := Combat.player_aid("Cure Wounds", "cmp0")
	var got := int(Combat.combatant("cmp0")["hp"]) - 5
	assert(bool(r["spent"]) and got >= int(d[0]) + int(d[2]) and got <= int(d[0]) * int(d[1]) + int(d[2]), "a touch mends what its dice say: " + str(r["msg"]))
	assert(Combat.spent("Cure Wounds") and not Combat.spent("Healing Word"), "a word of healing is a bonus action, a touch is not")
	turn.call()
	assert(not bool(Combat.player_aid("Cure Wounds", "pc")["spent"]) and not Combat.spent(""), "mending the unhurt costs nothing")
	Combat._hurt_pc(10)
	Combat.player_aid("Healing Word", "pc")
	assert(int(GameState.sheet()["hp"]) > 14 and int(Combat.combatant("pc")["hp"]) == int(GameState.sheet()["hp"]), "the hero's sheet and the board agree")
	# A friend who fell gets up, and not inside whoever is standing there now.
	fresh.call({"Goblin": [8, 5]}, [8, 5])
	Combat.combatant("cmp0")["hp"] = 0
	assert(not bool(Combat.player_aid("Cure Wounds", "cmp0")["spent"]), "a touch does not reach 20 ft")
	Combat.player_aid("Healing Word", "cmp0")
	assert(int(Combat.combatant("cmp0")["hp"]) > 0 and Combat.gap(Combat.cells_of("cmp0"), Combat.cells_of("Goblin")) >= 1, "raised beside the foe, not in it")
	# Bless: the odds shown count the die, and are the odds rolled.
	fresh.call({"Goblin": [5, 5], "Ogre": [14, 6]}, [4, 6])
	Combat.combatant("Goblin")["ac"] = 16
	var plain := float(Combat.forecast("pc", "Goblin")["chance"])
	Combat.player_aid("Bless")
	var f := Combat.forecast("pc", "Goblin")
	assert(is_equal_approx(float(f["chance"]), plain + 0.125) and Combat.has_cond("cmp0", "bless"), "a d4 is worth 12.5%% to hit, for you and yours: %s to %s" % [plain, f["chance"]])
	var hits := 0
	for i in 4000:
		hits += int(Combat._roll(f)["hit"])
	assert(absf(hits / 4000.0 - float(f["chance"])) < 0.04, "...and that is what the dice do")
	# One such spell at a time, and pain can end it.
	turn.call()
	while not Combat.has_cond("Goblin", "paralyzed"):
		turn.call()
		assert(bool(Combat.player_spell("Goblin", "Hold Person")["spent"]), "a goblin can be held")
	assert(Combat.holding() == "Hold Person" and not Combat.has_cond("pc", "bless"), "a second such spell ends the first")
	f = Combat.forecast("pc", "Goblin")
	assert(str(f["mode"]) == "adv" and bool(f["sure_crit"]), "held: advantage, and a blow from beside it is critical")
	for i in 200:
		var hit := Combat._roll(f)
		assert(not bool(hit["hit"]) or (bool(hit["crit"]) and int(hit["dmg"]) >= int(f["lo"]) and int(hit["dmg"]) <= int(f["hi"])), "the blow on a held foe is not the one shown")
	assert(int(Combat.body(Combat.combatant("Goblin"))["speed"]) == 0 and Combat.threat("Goblin").is_empty() and Combat.provokers("pc", [[4, 5], [3, 5], [2, 5]]).is_empty(), "held, it goes nowhere and strikes nobody")
	assert(int(Combat.traits_of("Goblin")["speed"]) > 0, "...and the next goblin still can")
	turn.call()
	GameState.state["sheet"]["spells"].append({"name": "Call Lightning", "level": 3})
	assert(str(Combat.player_spell("Ogre", "Call Lightning")["msg"]).contains("Your Hold Person ends") and not Combat.has_cond("Goblin", "paralyzed"), "the log says what a new spell cost you")
	Combat._inflict("Goblin", "paralyzed", "Hold Person")
	turn.call()
	assert(not bool(Combat.player_spell("Ogre", "Hold Person")["spent"]), "an ogre is no person")
	var said := ""
	for i in 11:
		said += Combat.shake_off("Goblin")
	assert(not Combat.has_cond("Goblin", "paralyzed") and said.contains("no longer held") and Combat.holding() == "Call Lightning", "it tears free in the end")
	Combat._inflict("Goblin", "paralyzed", "Hold Person")
	put.call("_conc", "Hold Person")
	assert(str(Combat._hurt_pc(999)["lost"]).contains("Hold Person") and not Combat.has_cond("Goblin", "paralyzed"), "down, you let go of it")
	# Sleep: weakest first, at the odds shown, until something hurts.
	var slept := {"Goblin": 0, "Ogre": 0}
	var odds := {}
	for i in 400:
		_stage([4, 5], {"Goblin": [12, 5], "Ogre": [14, 6]})
		Combat.combatant("Goblin")["hp"] = 10
		Combat.combatant("Ogre")["hp"] = 14
		if odds.is_empty():
			odds = Combat.sleep_odds(Combat.blast("Sleep", [13, 5])["hit"])
		Combat.player_blast("Sleep", [13, 5])
		for nm in slept:
			slept[nm] += int(Combat.has_cond(nm, "unconscious"))
	for nm in slept:
		assert(absf(slept[nm] / 400.0 - float(odds[nm])) < 0.1, "%s: shown %.2f to sleep, slept %.2f" % [nm, odds[nm], slept[nm] / 400.0])
	Combat._inflict("Ogre", "unconscious", "Sleep")
	assert(str(Combat._hurt("Ogre", 1)["left"]).contains("no longer asleep") and not Combat.has_cond("Ogre", "unconscious"), "a blow wakes it")
	# A cantrip grows; a spell that costs a slot does not.
	for step in [[1, 1], [4, 1], [5, 2], [11, 3], [17, 4]]:
		GameState.state["sheet"]["level"] = step[0]
		assert(int(Combat.attack_of({"id": "pc"}, "Fire Bolt")["n"]) == step[1] and int(Combat.attack_of({"id": "pc"}, "Fireball")["n"]) == 8, "Fire Bolt at level %d rolls %d dice" % step)
	GameState.state["sheet"]["level"] = 9
	# Weeds hold the feet, not the hands; nobody is caught in their own.
	_stage([12, 6], {"Goblin": [12, 5]})
	assert(Combat.blast("Entangle", [12, 5])["hit"] == ["Goblin"], "your own weeds let you be")
	Combat._inflict("Goblin", "restrained", "Entangle")
	assert(str(Combat.forecast("Goblin", "pc")["mode"]) == "dis" and not Combat._incapable(Combat.combatant("Goblin")) and Combat.shown(Combat.combatant("Goblin")) == "tangled", "tangled, it still fights, badly")
	assert(str(Combat.forecast("pc", "Goblin", "Fireball", [12, 5])["mode"]) == "dis", "...and dodges badly")
	# The step: open ground in sight, and no parting blow.
	for y in Combat.MAP_ROWS:
		Combat.set_edge([14, y], [15, y], "wall")
	turn.call()
	assert(not bool(Combat.player_blast("Misty Step", [16, 6])["spent"]) and not bool(Combat.player_blast("Misty Step", [12, 5])["spent"]), "no stepping through what you cannot see past, or into somebody")
	assert(bool(Combat.player_blast("Misty Step", [8, 6])["spent"]) and Combat.cell_of("pc") == [8, 6] and not Combat.spent(""), "a step, and your action is still yours")
	GameState.state["sheet"] = was


## The rules of the battlefield, each on the smallest field that shows it. The
## board's preview, the dice and the enemy all ask `Combat.forecast`, so these
## check the forecast, and then that the other two really do ask it.
## The board must not lie: whatever blocks a square, or hides you, is a thing you can
## see there, as tall as its rule says, and inside its own square, in every world.
func _board_objects() -> void:
	const Props := preload("res://scenes/combat/board_props.gd")
	for what in Props.MODEL:
		for look in Props.MODEL[what]:
			for piece in look:
				assert(not Props.model(str(piece[0])).is_empty(), "board: %s needs a model that is not there: %s" % [what, piece[0]])
	for fam in Props.HANG:
		for path in Props.HANG[fam]:
			assert(not Props.model(path).is_empty(), "board: no model for the wall of a %s hall: %s" % [fam, path])
	for fam in WorldSkin.FAMILIES:
		for role in Combat.ROLES:
			var r: Dictionary = Combat.ROLES[role]
			if role in ["deep_water", "chasm", "solid", "building"] or (int(r["move"]) > 0 and str(r["cover"]) == "none"):
				continue
			assert(Props.KIT.has(role), "board: %s blocks or hides and has no object" % role)
			for what in Props.KIT[role].get(fam, Props.KIT[role]["_"]) + Props.KIT[role].get(fam + "_in", []):
				assert(Props.WORDS.has(what), "board: %s has no name" % what)
				var p := Props.new(fam)
				var wide := 2 if role == "wreck" else 1
				p.place(what, 0, 0, wide)
				var box := p.bounds()
				var need := 0.6 if not bool(r["los"]) else 0.3
				assert(box.end.y >= need, "board: %s (%s, %s) is %.2f tall and its rule needs %.2f" % [what, role, fam, box.end.y, need])
				var lean := 0.65 if role == "thicket" or role == "outcrop" else 0.4   # a crown may overhang
				assert(box.position.x > -lean and box.end.x < wide + lean and box.end.z < 1.0 + lean, "board: %s spills out of its square: %s" % [what, box])


func _battle_rules() -> void:
	var held: Array = [Combat.data().duplicate(true), Combat.positions().duplicate(true),
		GameState.state.get("inv", {}).duplicate(true), GameState.sheet().duplicate(true)]
	# Reach and range.
	_stage([4, 5], {"Bandit": [6, 5]})
	assert(not bool(Combat.forecast("pc", "Bandit")["ok"]), "a sword does not reach 10 ft")
	_stage([4, 5], {"Bandit": [6, 5]}, "Halberd")
	assert(bool(Combat.forecast("pc", "Bandit")["ok"]), "a halberd reaches 10 ft")
	_stage([0, 5], {"Bandit": [12, 5]}, "Sling")
	assert(str(Combat.forecast("pc", "Bandit")["mode"]) == "dis", "past its range a shot is at disadvantage")
	_stage([0, 5], {"Bandit": [3, 5]}, "Sling")
	assert(str(Combat.forecast("pc", "Bandit")["mode"]) == "", "inside its range it is not")
	var clear_shot := float(Combat.forecast("pc", "Bandit")["chance"])
	# Cover belongs to a side: the wall that stops this shot does nothing from behind.
	Combat.set_edge([2, 5], [3, 5], "low_wall")
	var f := Combat.forecast("pc", "Bandit")
	assert(str(f["cover"]) == "half" and is_equal_approx(float(f["chance"]), clear_shot - 0.10), "a low wall is +2 AC against a weapon")
	assert(Combat.cover_between([9, 5], [3, 5]) == "none", "...and nothing to a shot from the other side")
	Combat.set_edge([2, 5], [3, 5], "wall")
	assert(not bool(Combat.forecast("pc", "Bandit")["ok"]), "no shot through a wall")
	assert(not bool(Combat.forecast("Bandit", "pc")["ok"]), "...for them either")
	assert(not bool(Combat.forecast("pc", "Bandit", "Fire Bolt")["ok"]), "...nor a spell")
	# A shooter with a blade at its throat.
	_stage([4, 5], {"Bandit": [5, 5], "Ogre": [15, 5]}, "Longbow")
	assert(str(Combat.forecast("pc", "Ogre")["mode"]) == "dis", "threatened, a bow is at disadvantage")
	# What the preview promises is what the dice do.
	_stage([4, 5], {"Bandit": [5, 5]})
	f = Combat.forecast("pc", "Bandit")
	var hits := 0
	for i in 4000:
		var r := Combat._roll(f)
		if bool(r["hit"]):
			hits += 1
			assert(bool(r["crit"]) or (int(r["dmg"]) >= int(f["lo"]) and int(r["dmg"]) <= int(f["hi"])), "damage outside what was shown")
	assert(absf(hits / 4000.0 - float(f["chance"])) < 0.04, "the odds shown are the odds rolled")
	# Footprints.
	_stage([2, 5], {"Ogre": [10, 5]})
	assert(Combat.cells_of("Ogre").size() == 4, "an ogre fills 2x2")
	for y in Combat.MAP_ROWS:
		if y != 5:
			Combat.set_edge([6, y], [7, y], "wall")
	assert(Combat.reachable([10, 5], 99, "pc").has("5,5"), "a man fits a one-square door")
	assert(not Combat.reachable([10, 5], 99, "Ogre").has("4,5"), "an ogre does not")
	# What a foe threatens is what it can walk to and strike, and not through a wall.
	_stage([4, 5], {"Bandit": [10, 5]})
	var red := Combat.threat("Bandit")
	assert(red.has("3,5") and not red.has("2,5"), "a 30 ft foe with 5 ft of reach threatens 35 ft")
	for y in Combat.MAP_ROWS:
		Combat.set_edge([6, y], [7, y], "wall")
	assert(not Combat.threat("Bandit").has("6,5"), "...and nothing behind a wall")
	# Leaving a foe's reach is struck, once a round, unless you break away.
	_stage([4, 5], {"Bandit": [5, 5], "Orc": [20, 1]})
	var flee := [[4, 5], [3, 5], [2, 5]]
	assert(Combat.provokers("pc", flee) == ["Bandit"], "leaving reach provokes the one who holds it")
	assert(Combat.provokers("pc", [[4, 5], [4, 4]]).is_empty(), "circling a foe does not")
	Combat.spend_reaction("Bandit")
	assert(Combat.provokers("pc", flee).is_empty(), "one reaction a round")
	_stage([4, 5], {"Bandit": [5, 5]})
	assert(bool(Combat.maneuver("disengage")["spent"]) and Combat.provokers("pc", flee).is_empty(), "breaking away is safe")
	assert(not bool(Combat.player_attack("Bandit")["spent"]), "...and costs the attack")
	GameState.state["sheet"]["features"] = ["Uncanny Dodge"]
	assert(Combat.available_reactions(15, 12) == ["dodge"], "a reaction in hand is offered")
	Combat.spend_reaction("pc")
	assert(Combat.available_reactions(15, 12).is_empty(), "a spent one is not")
	# The enemy plays the same board: it stops in reach, and a shooter keeps its distance.
	_stage([4, 5], {"Bandit": [9, 5]})
	var p := Combat.plan("Bandit")
	assert(str(p["target"]) == "pc", "a foe in walking range comes and strikes")
	Combat.walk("Bandit", p["path"])
	assert(bool(Combat.forecast("Bandit", "pc")["ok"]), "...from where it can")
	_stage([4, 5], {"Combat Drone": [7, 5]})
	p = Combat.plan("Combat Drone")
	assert(str(p["target"]) == "pc" and Combat.distance(p["path"].back(), [4, 5]) > 3, "a shooter backs off and fires")
	# One that beat your initiative is owed its turn; you are not owed theirs.
	_stage([4, 5], {"Bandit": [5, 5]})
	Combat.combatant("Bandit")["init"] = 40
	assert(Combat.waiting(), "a quicker foe is waiting to act")
	assert(not bool(Combat.player_attack("Bandit")["spent"]), "...and you cannot swing on its turn")
	# Every ground, many ways: everyone seated on their feet, apart, with a way to meet.
	var slowest := 0
	var slow_who := ""
	var stuck := 0
	var cornered := 0
	var runs: Array = []
	var way_ms := 0
	var sizes := {}
	for stencil in Combat.STENCILS:
		for sd in 12:
			_stage([0, 0], {"Ogre": [0, 0], "Bandit": [0, 0], "Combat Drone": [0, 0], "Hydra": [0, 0]})
			Combat.save_positions({})
			Combat.lay_battlefield(stencil, "embervale", sd)
			Combat.ensure_positions()
			var at := "%s %d" % [stencil, sd]
			sizes[Combat.field_size()] = true
			assert(Combat.field_fits(), "%s: a square without a role" % at)
			var ways := Combat._walk_from(Combat.cell_of("pc"), 999, 1)     # past bodies: an ogre in a corridor moves on
			var seen := {}
			for m in Combat.data()["combatants"]:
				var id := str(m["id"])
				assert(Combat.can_stand(Combat.cell_of(id), int(Combat.body(m)["span"])), "%s: %s stands in something" % [at, id])
				for c in Combat.cells_of(id):
					assert(not seen.has(c), "%s: %s shares a square" % [at, id])
					seen[c] = true
				if id == "pc":
					continue
				assert(Combat.gap(Combat.cells_of("pc"), Combat.cells_of(id)) >= 5, "%s: %s starts on top of you" % [at, id])
				if id == "Ogre":       # it does not fit where you do: seat it on YOUR side of a narrow door
					var wide: Dictionary = Combat._walk_from(Combat.cell_of("pc"), 999, 2)["cost"]
					var its := Combat.cell_of(id)
					stuck += int(not wide.has(Vector2i(int(its[0]), int(its[1]))))
				var theirs := Combat.cells_of(id)
				assert(ways["cost"].keys().any(func(k): return Combat.gap([[k.x, k.y]], theirs) <= 1 and Combat.touches([[k.x, k.y]], theirs, 1)),
					"%s: no way to reach %s" % [at, id])
				var t0 := Time.get_ticks_msec()
				Combat.plan(id)
				if Time.get_ticks_msec() - t0 > slowest:
					slowest = Time.get_ticks_msec() - t0
					slow_who = "%s, %s" % [id, at]
				cornered += int(id != "Hydra" and Combat.way_out(id, true).is_empty())
			# Nobody is laid a trap: there is a way off every field, and not only a mousehole.
			var t1 := Time.get_ticks_msec()
			var off := Combat.way_out("pc", true)
			way_ms = maxi(way_ms, Time.get_ticks_msec() - t1)
			assert(not off.is_empty(), "%s: no way out" % at)
			runs.append(int(off["costs"].back()))
			# No square you could stand on is walled off from the rest.
			var walk: Dictionary = Combat._walk_from(Combat.cell_of("pc"), 9999, 1)["cost"]
			for x in Combat.field_size().x:
				for y in Combat.field_size().y:
					assert(Combat._impassable([x, y]) or walk.has(Vector2i(x, y)), "%s: nobody can get to %d,%d" % [at, x, y])
	# BT-15: begun where the story had them, they start near, in sight, and not touching.
	var opened_ms := Time.get_ticks_msec()
	var lost := 0
	for stencil in Combat.STENCILS:
		for how in ["close", "open"]:
			for sd in 6:
				_stage([0, 0], {"Bandit 1": [0, 0], "Bandit 2": [0, 0], "Archer": [0, 0]})
				Combat.save_positions({})
				Combat.open_as(how)
				Combat.lay_battlefield(stencil, "embervale", sd)
				Combat.ensure_positions()
				for id in ["Bandit 1", "Bandit 2", "Archer"]:
					var off := Combat.gap(Combat.cells_of("pc"), Combat.cells_of(id))
					assert(off >= 2, "%s %s %d: %s starts within reach of you" % [stencil, how, sd, id])
					lost += int(off > (8 if how == "close" else 12) or not Combat.has_los(Combat.cell_of("pc"), Combat.cell_of(id)))
	assert(lost <= 5, "%d foes of 252 you were talking to start far off or out of sight" % lost)
	print("  openings: %d of 252 foes out of sight or far off; 84 fields in %d ms" % [lost, Time.get_ticks_msec() - opened_ms])
	_stage([0, 0], {"Bandit 1": [5, 0], "Bandit 2": [6, 0]})
	assert(Combat.open_as("close", 1).contains("hear you") and not Combat.has_cond("Bandit 1", "surprised"), "a clumsy step still surprised them")
	assert(Combat.open_as("close", 30).contains("never hear") and Combat._incapable(Combat.combatant("Bandit 2")) and str(Combat.order(Combat.data())[0]["id"]) == "pc", "unheard, and they are ready for you all the same")
	Combat.shake_off("Bandit 1")
	assert(not Combat.has_cond("Bandit 1", "surprised"), "the surprise outlasts their first turn")
	assert(Tags.opening_of("I creep up behind him and stab him") == {"how": "close", "creeps": true} and Tags.opening_of("I shoot her from the bushes")["how"] == "open", "how a fight begins is not read from the words")
	assert(cornered <= 3, "%d foes of 252 have nowhere to run" % cornered)
	runs.sort()
	assert(runs[0] >= 1 and runs[42] >= 6, "you start on the doorstep: %s" % [runs])
	print("  ways out: %d to %d squares off, %d as a rule; %d of 252 foes cornered; found in %d ms at worst" % [runs[0], runs[-1], runs[42], cornered, way_ms])
	assert(stuck <= 2, "an ogre is seated where it can never reach you in %d of 84 fights" % stuck)
	assert(sizes.size() > 60, "two fights in a row should not be on the same size of field (%d sizes)" % sizes.size())
	for said in [["The Old Tavern", "", "", "hall"], ["Frosthold", "settlement", "", "street"], ["Frosthold", "settlement", "The Cellar", "dungeon"],
			["Whispering Wood", "wilds", "", "clearing"], ["The Sunken Mines", "landmark", "", "cave"], ["Vael", "", "", "clearing"]]:
		var got := Combat.stencil_for(str(said[0]), str(said[1]), str(said[2]))
		assert(got == said[3], "a fight at %s is laid as a %s" % [said, got])
	print("  battle rules: 84 fields seated; slowest enemy plan %d ms (%s); %d ogres that cannot reach you" % [slowest, slow_who, stuck])
	Combat.save(held[0])
	Combat.save_positions(held[1])
	GameState.state["inv"] = held[2]
	GameState.state["sheet"] = held[3]


func _first_override(doll: ModularDoll) -> Material:
	var worn: Array[MeshInstance3D] = []
	for slot in doll._extern:
		if is_instance_valid(doll._extern[slot]):
			worn.append_array(_meshes_under(doll._extern[slot]))
	for n in worn:
		if n.mesh == null:
			continue
		for i in n.mesh.get_surface_count():
			var m := n.get_surface_override_material(i)
			if m != null:
				return m
	return null


func _meshes_under(n: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if n is MeshInstance3D:
		out.append(n)
	for c in n.get_children():
		out.append_array(_meshes_under(c))
	return out


## The override on the BODY's skin surface, or null. Separate from
## _first_override, which walks what the doll is wearing — this walks what it is.
## What fraction of the coverage mask is white — how much of the skin it hides.
## Sampled every 8th texel; the answer is a proportion and does not need all
## 262,144 of them.
func _mask_white(m: Material) -> float:
	if not (m is ShaderMaterial):
		return -1.0
	var tex = m.get_shader_parameter("cover_mask")
	if not (tex is Texture2D):
		return -1.0
	var img: Image = tex.get_image()
	if img == null or img.is_empty():
		return -1.0
	var hit := 0
	var seen := 0
	for y in range(0, img.get_height(), 8):
		for x in range(0, img.get_width(), 8):
			seen += 1
			if img.get_pixel(x, y).r > 0.5:
				hit += 1
	return float(hit) / float(maxi(seen, 1))


func _skin_override(doll: ModularDoll) -> Material:
	var want := str(doll.profile().get("skin_mat", ""))
	for n in _meshes_under(doll._body):
		if n.mesh == null:
			continue
		for i in n.mesh.get_surface_count():
			var src = n.mesh.surface_get_material(i)
			if src is StandardMaterial3D and src.resource_name.contains(want):
				return n.get_surface_override_material(i)
	return null


## The score. Before this, five kinds of world out of eight shared one synthesized drone
## on a loop, and nothing would have said so.
func _check_music() -> void:
	var on_disk: Array = Array(DirAccess.get_files_at("res://assets/music")).filter(func(f): return f.ends_with(".ogg")).map(func(f): return f.trim_suffix(".ogg"))
	var credited := FileAccess.get_file_as_string("res://assets/music/SOURCE.md")
	for id in Sfx.tracks:
		var t: Dictionary = Sfx.tracks[id]
		assert(on_disk.has(id), "music: %s is listed and its file is missing" % id)
		assert(str(t.get("licence", "")) in ["CC0", "CC BY 4.0"], "music: %s has no licence we may ship" % id)
		for k in ["title", "author", "source"]:
			assert(str(t.get(k, "")) != "", "music: %s has no %s recorded" % [id, k])
		assert(credited.contains("`%s.ogg`" % id) and credited.contains(str(t["source"])), "music: %s is not in SOURCE.md" % id)
		for mood in t["moods"]:
			assert(Sfx.MOODS.has(mood), "music: %s is for '%s', a mood nothing asks for" % [id, mood])
	for f in on_disk:
		assert(Sfx.tracks.has(f), "music: %s.ogg ships with no source or licence" % f)
	for family in WorldSkin.FAMILIES:
		for mood in Sfx.MOODS:
			var want := 3 if mood in ["title", "tavern", "town", "travel", "dungeon", "battle"] else 2
			assert(Sfx.pool(mood, family).size() >= want, "music: %s in a %s world has %d of %d tracks" % [mood, family, Sfx.pool(mood, family).size(), want])
	for word in Sfx.CUES:
		assert(Sfx.CUES[word] in Sfx.MOODS, "music: the cue '%s' asks for nothing" % word)
	assert(ResourceLoader.list_directory("res://assets/sfx").has("dice.wav") and not Array(ResourceLoader.list_directory("res://assets/sfx")).any(func(f): return f.begins_with("amb_")), "a drone is back")
	# What the story says, what plays.
	var was: Dictionary = GameState.state.duplicate(true)
	var who: Dictionary = GameState.character.duplicate(true)
	GameState.state["combat"] = {"active": false}
	for row in [["embervale", "Hearthwood Market", "market stall", false, "town"], ["embervale", "Hearthwood Market", "tavern common room", false, "tavern"],
			["embervale", "The Mournwood", "", false, "travel"], ["embervale", "Hearthwood Market", "muddy road", true, "travel"],
			["embervale", "Hearthwood Market", "wet cave", true, "dungeon"], ["fimbulreach", "The Barrow-Field", "", false, "dungeon"],
			["neonspire", "Corp Plaza", "", false, "town"], ["neonspire", "The Undercity", "", false, "dungeon"], ["neonspire", "Corp Plaza", "noodle bar", false, "tavern"]]:
		GameState.character = {"id": "dm-check", "world_id": row[0]}
		GameState.state["world"] = {"here": row[1], "spot": row[2], "away": row[3]}
		assert(Sfx.mood_here() == row[4], "music: %s should be %s, not %s" % [row, row[4], Sfx.mood_here()])
	for foe in [["Goblin", "battle"], ["Grim Ogre 2", "boss"]]:
		GameState.state["combat"] = {"active": true, "combatants": [{"id": foe[0], "name": foe[0], "side": "enemy", "hp": 9}]}
		assert(Sfx.mood_here() == foe[1], "music: a fight with a %s should be %s" % foe)
	GameState.state["combat"] = {"active": false}
	GameState.state["world"] = {"here": "Hearthwood Market"}
	GameState.character = {"id": "dm-check", "world_id": "embervale"}
	# The battle room: what is won, once, and by whom.
	BattleRoom._data = {}
	var kind := func(m): return {"key": str(m["name"]).to_lower(), "name": m["name"], "path": "res://assets3d/sculpts/wolf.res", "tint": "ffffff"}
	var big := func(m): return {"span": 2 if m["name"] == "Ogre" else 1}
	var pack := [{"name": "Wolf", "hp": 0}, {"name": "Wolf", "hp": 0}, {"name": "Ogre", "hp": 0, "gone": true}]
	var news := BattleRoom.after(pack, true, 5, 20, big, kind)
	var room := BattleRoom.data()
	assert(room["wins"] == 1 and room["kills"].keys() == ["wolf"] and room["kills"]["wolf"]["n"] == 2, "battle room: %s" % room)
	assert(room["deeds"].keys() == ["first", "mercy"], "battle room: the wrong trophies: %s" % [room["deeds"]])      # the ogre only ran away
	assert(news.size() == 3, "battle room: %s" % [news])
	BattleRoom.after([{"name": "Ogre", "hp": 0}, {"name": "Wolf", "hp": 9}], false, 0, 20, big, kind)
	assert(room["wins"] == 1 and room["kills"].has("ogre") and not room["deeds"].has("giant"), "battle room: a trophy for a fight that was lost")
	assert(not BattleRoom.choose("cloth", 4) and BattleRoom.look("cloth")[0] == "Crimson", "battle room: gold cloth after one win")
	room["wins"] = 30
	assert(BattleRoom.choose("cloth", 4) and BattleRoom.look("cloth")[0] == "Cloth of gold")
	room["kills"]["wolf"]["path"] = "res://../../elsewhere.res"
	assert(BattleRoom.figure("wolf") == "" and BattleRoom.plinth(10)[1] == "bronze" and BattleRoom.plinth(9)[1] == "wood")
	BattleRoom._data = {}
	# Forty in a row: never the same twice running, and more than two of them.
	var heard := {}
	var last := ""
	for i in 40:
		var id := Sfx.pick("town", "fantasy")
		assert(id != last, "music: %s twice running" % id)
		last = id
		heard[id] = true
		Sfx.play_track(id)
	assert(heard.size() == Sfx.pool("town", "fantasy").size(), "music: only %s were ever heard" % [heard.keys()])
	# A cue lasts one track; the scene it coloured is still there after it.
	Sfx.music("town", "fantasy")
	Sfx.cue("victory")
	assert(Sfx.now in Sfx.pool("victory", "fantasy"), "music: the cue did not play")
	Sfx._on_track_end(Sfx._music_a if Sfx._front_is_a else Sfx._music_b)
	assert(Sfx.now in Sfx.pool("town", "fantasy"), "music: the scene did not come back after the cue")
	# Winning a fight ends it in the same breath: the victory must outlive the battle.
	Sfx.music("battle", "fantasy")
	Sfx.cue("victory")
	Sfx.music("town", "fantasy")
	assert(Sfx.now in Sfx.pool("victory", "fantasy"), "music: the fight ended and took the victory with it")
	Sfx.music("travel", "fantasy")
	assert(Sfx.now in Sfx.pool("travel", "fantasy"), "music: a victory followed you out of town")
	# Off is off, and on again is not silence.
	Sfx.set_ambient(false, 0.6)
	assert(Sfx.now == "", "music: switched off and still playing %s" % Sfx.now)
	Sfx.set_ambient(true, 0.6)
	assert(Sfx.now != "", "music: switched on again to silence")
	Sfx.music("", "")
	GameState.state = was
	GameState.character = who
