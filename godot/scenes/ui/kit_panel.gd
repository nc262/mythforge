extends PanelContainer
## The one bar: what is still on its way to this PC, on the title screen. Gone when all is here.

const WIDE := 380.0

var _head := Label.new()
var _bar := ProgressBar.new()
var _foot := Label.new()
var _go := Button.new()
var _page: Control


func _init(page: Control) -> void:
	_page = page


func _ready() -> void:
	custom_minimum_size.x = WIDE
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, Ui.SPACE["l"])
	grow_horizontal = Control.GROW_DIRECTION_BEGIN
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", Ui.SPACE["s"])
	add_child(box)
	_bar.custom_minimum_size.y = 14
	_bar.show_percentage = false
	for l in [_head, _foot]:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_foot.theme_type_variation = "HintLabel"
	_go.size_flags_horizontal = Control.SIZE_SHRINK_END
	_go.pressed.connect(func(): Kit.pause() if Kit.on else Kit.start())
	for c in [_head, _bar, _foot, _go]:
		box.add_child(c)
	Kit.changed.connect(_tell)
	_page.visibility_changed.connect(_tell)
	_tell()


func _tell() -> void:
	var miss := Kit.missing()
	visible = _page.visible and not miss.is_empty()
	if not visible:
		return
	var left := Kit.left()
	var all := Kit.total()
	_bar.max_value = 1000
	_bar.value = 1000.0 * (all - left) / all
	var brings := []
	for p in miss:
		if not brings.has(Kit.SAYS[p["brings"]]):
			brings.append(Kit.SAYS[p["brings"]])
	var rest := ", ".join(brings.slice(0, -1)) + (" and " if brings.size() > 1 else "") + str(brings[-1])
	if Kit.line != "":
		_head.text = Kit.line
	else:
		_head.text = "Still to come: %s." % rest
	var s := Kit.seconds_left()
	_foot.text = "%s of %s" % [_gb(all - left), _gb(all)] + ("" if s < 0 else " · %s left" % _span(s)) \
		+ ("\n" + ("You can play as soon as the storyteller is here." if Kit.story_coming() else "You can play while the rest arrives.") if Kit.on
			else "\nIt is fetched once, checked, and carries on where it stopped.")
	_go.text = "Pause" if Kit.on else ("Fetch it, %s" % _gb(left) if left > all * 0.95 or left < 1e9 else "Carry on, %s to go" % _gb(left))


static func _gb(n: int) -> String:
	return "%.1f GB" % (n / 1e9) if n >= 1e9 else "%d MB" % ceili(n / 1e6)


static func _span(s: int) -> String:
	return "%d h %d min" % [s / 3600, s / 60 % 60] if s >= 3600 else ("%d min" % ceili(s / 60.0) if s >= 60 else "under a minute")
