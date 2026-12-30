extends Node
## Run by scripts/sculpt.py:  godot --headless res://tools/slim_sculpt.tscn -- raw.glb out.res [degrees to turn it]


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	var ok: bool = a.size() >= 2 and preload("res://scripts/figure_maker.gd").slim(a[0], a[1], float(a[2]) if a.size() > 2 else 0.0)
	get_tree().quit(0 if ok else 1)
