class_name MapPicker
extends RivalPicker
## Home screen map picker (PS1 look, 01_home.png): the rival picker's bar and ‹ › tiles,
## switching the arena between Jungle Clearing / Town Square (PS1Settings.ARENA_MAPS).
## Emits map_changed; tier stays unused.

signal map_changed(id: String)

var map_id: String = "clearing"


func setup_map(p_u: float, p_map: String) -> void:
	map_id = p_map
	setup(p_u, 0)
	_hat.kind = "houses"
	_hat.custom_minimum_size = Vector2(28.0, 24.0) * u
	refresh()


func _step(d: int) -> void:
	var maps: Array[String] = PS1Settings.ARENA_MAPS
	map_id = maps[(maps.find(map_id) + d + maps.size()) % maps.size()]
	refresh()
	map_changed.emit(map_id)


func refresh() -> void:
	if _hat == null or _hat.kind != "houses":
		return # setup() calls refresh before the icon is switched
	_hat.color = Color.WHITE
	_name.text = PS1Settings.map_name(map_id)
	_desc.text = String(PS1Settings.MAP_INFO[map_id]["desc"])
