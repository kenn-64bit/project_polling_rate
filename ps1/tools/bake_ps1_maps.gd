@tool
extends EditorScript
## Editor → File → Run (with this script open). Converts the prototype export into binary scenes:
##   res://ps1/meshes/{home,clearing,town}.json/.bin  →  res://ps1/maps/{home,clearing,town}.scn (compressed binary, audit #2; bake with the editor version you ship)
## Re-run whenever the exported data changes. The runtime only loads the .scn files.

const MAPS := ["home", "clearing", "town"]


func _run() -> void:
	DirAccess.make_dir_recursive_absolute("res://ps1/maps")
	for id: String in MAPS:
		var root := PS1SceneLoader.build("res://ps1/meshes/%s.json" % id, "res://ps1/meshes/%s.bin" % id)
		var anim := load("res://ps1/scripts/ps1_map_anim.gd")
		root.set_script(anim)
		root.set("map_id", id)
		_own(root, root)
		var ps := PackedScene.new()
		var err := ps.pack(root)
		assert(err == OK, "pack failed for %s" % id)
		err = ResourceSaver.save(ps, "res://ps1/maps/%s.scn" % id, ResourceSaver.FLAG_COMPRESS)
		print("PS1 map baked: ", id, " -> ", error_string(err))
		root.free()


func _own(n: Node, owner_node: Node) -> void:
	for c in n.get_children():
		c.owner = owner_node
		_own(c, owner_node)
