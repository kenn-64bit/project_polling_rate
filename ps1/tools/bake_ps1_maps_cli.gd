extends SceneTree
## Headless variant of bake_ps1_maps.gd (same steps):
##   godot --headless --path . -s res://ps1/tools/bake_ps1_maps_cli.gd

const MAPS := ["home", "clearing", "town"]


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute("res://ps1/maps")
	var failed := false
	for id: String in MAPS:
		var loader: Script = load("res://ps1/scripts/ps1_scene_loader.gd")
		var root: Node3D = loader.call("build", "res://ps1/meshes/%s.json" % id, "res://ps1/meshes/%s.bin" % id)
		root.set_script(load("res://ps1/scripts/ps1_map_anim.gd"))
		root.set("map_id", id)
		_own(root, root)
		var ps := PackedScene.new()
		var err := ps.pack(root)
		if err == OK:
			err = ResourceSaver.save(ps, "res://ps1/maps/%s.scn" % id, ResourceSaver.FLAG_COMPRESS)
		print("PS1 map baked: ", id, " -> ", error_string(err))
		failed = failed or err != OK
		root.free()
	quit(1 if failed else 0)


func _own(n: Node, owner_node: Node) -> void:
	for c in n.get_children():
		c.owner = owner_node
		_own(c, owner_node)
