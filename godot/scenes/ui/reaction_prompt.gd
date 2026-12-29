extends AcceptDialog
## ⚡ Reaction! The enemy's blow pends while the player chooses: Shield /
## Uncanny Dodge / Parry / take the hit. Extracted from game.gd (A0 split):
## the reaction mechanics (slot spend, damage halving, parry die) live here
## via the autoloads; the play screen hears resolved(dmg, note) and owns the
## actual hit resolution + narration + round resume.

signal resolved(dmg: int, note: String)

var pend: Dictionary = {}     # {enemy, total, ac, dmg, crit}
var reactions: Array = []     # subset of ["shield", "dodge", "parry", "mock", "deflect", "luck", "mist"]


func _ready() -> void:
	# PY-12 — dressed like every other dialog. Three of five never were, and
	# Session Zero was the worst of them: an unstyled grey box over a skinned screen.
	Ui.dress_dialog(self)
	get_theme_stylebox("panel").set_content_margin_all(20)
	title = "Reaction!"
	ok_button_text = "Take the hit"
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	var enemy: Dictionary = pend["enemy"]
	var lbl := Label.new()
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.custom_minimum_size = Vector2(380, 0)
	lbl.text = "The %s's blow is coming in — %d vs your AC %d, %d damage%s." % [
		str(enemy.get("name", "?")), int(pend["total"]), int(pend["ac"]), int(pend["dmg"]),
		" (CRIT)" if bool(pend["crit"]) else ""]
	box.add_child(lbl)
	var resolve := func(dmg: int, note: String):
		queue_free()
		resolved.emit(dmg, note)
	if reactions.has("shield"):
		var b1 := _ico_button("shield", "Shield — +5 AC, costs %d %s" % [Rules.mana_cost(1), GameState.mana_word()])
		b1.pressed.connect(func():
			GameState.cast_spell("Shield")
			if int(pend["total"]) < int(pend["ac"]) + 5:
				resolve.call(0, "your Shield flares — the blow glances off")
			else:
				resolve.call(int(pend["dmg"]), "even the ward can't stop this one"))
		box.add_child(b1)
	if reactions.has("dodge"):
		var b2 := _ico_button("swirl", "Uncanny Dodge — halve the damage")
		b2.pressed.connect(func(): resolve.call(ceili(int(pend["dmg"]) / 2.0), "you twist away at the last instant"))
		box.add_child(b2)
	if reactions.has("parry"):
		var b3 := _ico_button("medal", "Parry — 1d8 and your best of STR or DEX off the damage, costs %d %s" % [Rules.STAMINA_COST["Combat Maneuver"], GameState.stamina_word()])
		b3.pressed.connect(func():
			GameState.use_feature("Combat Maneuver")
			var s := GameState.sheet()
			var red := randi_range(1, 8) + maxi(Rules.ability_mod(int(s["abilities"].get("STR", 10))), Rules.ability_mod(int(s["abilities"].get("DEX", 10))))
			resolve.call(maxi(0, int(pend["dmg"]) - red), "your parry turns %d of it aside" % red))
		box.add_child(b3)
	if reactions.has("mock"):
		var b4 := _ico_button("quill", "Cutting Words — 1d%d off its roll, or off the damage (%d left)" % [GameState._bard_die(GameState.sheet()), GameState.feature_uses_left("Cutting Words")])
		b4.pressed.connect(func():
			GameState.use_feature("Cutting Words")
			var off := randi_range(1, GameState._bard_die(GameState.sheet()))
			if int(pend["total"]) - off < int(pend["ac"]) and not bool(pend["crit"]):
				resolve.call(0, "your mockery takes %d off its roll, and it misses" % off)
			else:
				resolve.call(maxi(0, int(pend["dmg"]) - off), "your mockery takes %d off the blow" % off))
		box.add_child(b4)
	if reactions.has("deflect"):
		var b5 := _ico_button("swirl", "Deflect — knock the shot aside: 1d10 + your DEX + your level off the damage")
		b5.pressed.connect(func():
			var s := GameState.sheet()
			var off := randi_range(1, 10) + Rules.ability_mod(int(s["abilities"].get("DEX", 10))) + int(s.get("level", 1))
			resolve.call(maxi(0, int(pend["dmg"]) - off), "your palm knocks %d off the shot" % off))
		box.add_child(b5)
	if reactions.has("luck"):
		var b6 := _ico_button("star", "Lucky — it rolls again (%d left)" % GameState.feature_uses_left("Lucky"))
		b6.pressed.connect(func():
			GameState.spend_use("Lucky")
			var die := randi_range(1, 20)
			if die < 20 and (die == 1 or die + int(pend.get("mod", 0)) < int(pend["ac"])):
				resolve.call(0, "your luck holds, and the blow finds nothing")
			else:
				resolve.call(int(pend["dmg"]), "you push your luck, and it hits all the same"))
		box.add_child(b6)
	if reactions.has("mist"):
		var b7 := _ico_button("moon", "Misty Escape — take it, and be up to 60 ft away, unseen")
		b7.pressed.connect(func():
			GameState.spend_use("Misty Escape")
			Combat.save(Combat.data().merged({"_mist": true}, true))
			resolve.call(int(pend["dmg"]), "it lands, and you let go of your shape"))
		box.add_child(b7)
	add_child(box)
	confirmed.connect(func(): resolve.call(int(pend["dmg"]), ""))
	# Escape or the X used to void the blow and leave the round waiting for ever.
	canceled.connect(func(): resolve.call(int(pend["dmg"]), ""))


## A button that leads with hand-drawn art instead of an emoji glyph.
func _ico_button(glyph: String, label: String) -> Button:
	var b := Button.new()
	b.icon = Ui.ico_tex(glyph)
	b.expand_icon = false
	b.add_theme_constant_override("icon_max_width", 20)
	b.add_theme_color_override("icon_normal_color", Ui.c("gold"))
	b.text = label
	return b
