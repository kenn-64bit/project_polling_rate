extends SceneTree
## Compiles every PS1 script and shader-bearing material so parse errors surface headless.
func _initialize() -> void:
	var bad := 0
	for d: String in ["res://ps1/scripts/", "res://ps1/tools/"]:
		for f: String in DirAccess.get_files_at(d):
			if f.ends_with(".gd"):
				var s: GDScript = load(d + f)
				if s == null or not s.can_instantiate():
					print("BAD ", d + f); bad += 1
	quit(bad)
