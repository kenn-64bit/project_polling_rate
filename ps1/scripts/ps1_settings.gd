extends Node
## Autoload "PS1Settings". One fixed PS1 presentation (no per-part or per-effect toggles):
## world and wizards drawn in a low-res nearest-upscaled pass with vertex snap, affine warp,
## 15-bit dither and fog; spells, impacts and floating text in a full-resolution overlay
## (Arena FxView); the page transition pixelated like the world.
## The only variable is the internal resolution tier, picked from the device (RAM / GPU, then
## a frame-rate probe on the home screen): "standard" 240 px / 60 fps, or "low" 160 px / 30 fps
## for weak phones. There is no setting for it. Owns every global shader uniform.

signal changed

const TIERS := {
	# short side of the low-res 3D viewport, FPS cap, particle share, fog distance scale
	"low": {"res": 160, "fps": 30, "particles": 0.5, "fog": 0.8},
	"standard": {"res": 240, "fps": 60, "particles": 1.0, "fog": 1.0},  # = the prototype's default look
}
## Device tier, kept between runs (the arena choice lives in the profile).
const CFG := "user://ps1_settings.cfg"

## Map table (prototype: MAPS, FOGS, NAMES). Fog = clear colour, near, far.
const MAP_INFO := {
	"home": {"name": "The Lakeside", "desc": "", "fog": [Color(0.93, 0.80, 0.64), 45.0, 300.0]},
	"clearing": {"name": "Jungle Clearing", "desc": "Map 1/2 · sunbeams", "fog": [Color(0.27, 0.40, 0.26), 26.0, 62.0]},
	"town": {"name": "Town Square", "desc": "Map 2/2 · taverns", "fog": [Color(0.74, 0.69, 0.60), 34.0, 80.0]},
}
const ARENA_MAPS: Array[String] = ["clearing", "town"]
const LOBBY_TITLE := "Hotspot Circle"
## Render layer of the spell visuals (= SpellFx.FX_LAYER): drawn by the arena's HD overlay camera.
const SPELL_LAYER := 1 << 19

var tier := "standard"
var linear_out := false  # measured in the integration guide (§4a): stays false
## A LAN client plays the host's arena instead of its own pick.
var session_map := ""
var _probed := false

var _fog := {"color": Color(0.27, 0.40, 0.26), "near": 26.0, "far": 62.0}


func _ready() -> void:
	var cfg := ConfigFile.new()
	var saved: String = ""
	if cfg.load(CFG) == OK:
		saved = str(cfg.get_value("ps1", "tier", cfg.get_value("ps1", "preset", "")))
	# "medium" / "high" of older builds are the standard tier now.
	if saved == "low" or saved == "standard":
		tier = saved
	elif saved == "medium" or saved == "high":
		tier = "standard"
	else:
		tier = auto_detect()
	apply()


func auto_detect() -> String:
	# No brand/model lists: decide from RAM, then let the runtime probe step down if needed.
	var mem: Dictionary = OS.get_memory_info()
	var gb := float(mem.get("physical", 8 << 30)) / float(1 << 30)
	if gb > 0.0 and gb < 4.5:
		return "low"
	if SaveManager.detect_low_end():  # weak GPU on a bigger-RAM phone (audit #5)
		return "low"
	return "standard"


## Call once ~3 s after the home screen appears: drops to the low tier if the device cannot hold 60 fps.
func probe_and_adjust() -> void:
	if _probed:
		return
	var scene := get_tree().current_scene
	if ScrollTransition.busy or scene == null or not scene.scene_file_path.ends_with("home_screen.tscn"):
		return  # only measure a settled home screen (audit #5)
	_probed = true
	var fps := Engine.get_frames_per_second()
	var target: int = TIERS[tier]["fps"]
	if fps < target * 0.8 and tier != "low":
		tier = "low"
		apply()
		save()


func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("ps1", "tier", tier)
	cfg.save(CFG)


## The arena for the next lobby / duel: the host's pick on a LAN client, else this phone's.
func current_arena() -> String:
	return session_map if ARENA_MAPS.has(session_map) else SaveManager.profile.arena_map


func set_arena_map(id: String) -> void:
	if ARENA_MAPS.has(id):
		SaveManager.set_setting("arena_map", id)


func map_name(id: String) -> String:
	return String(MAP_INFO[id]["name"]) if MAP_INFO.has(id) else ""


## Fog of a map, pushed to the shaders; returns the clear colour (= fog colour) for the environment.
func use_map_fog(id: String) -> Color:
	var f: Array = MAP_INFO[id]["fog"]
	set_fog(f[0], f[1], f[2])
	return f[0]


func low_res_short_side() -> int:
	return int(TIERS[tier]["res"])


func particle_share() -> float:
	return float(TIERS[tier]["particles"])


## Per-map fog (values from the prototype: FOGS). Distance is scaled by the tier.
func set_fog(color: Color, near: float, far: float) -> void:
	_fog = {"color": color, "near": near, "far": far}
	_push_fog()


func apply() -> void:
	if not TIERS.has(tier):
		tier = "standard"
	Engine.max_fps = int(TIERS[tier]["fps"])
	RenderingServer.global_shader_parameter_set("ps1_snap", 1.0)
	RenderingServer.global_shader_parameter_set("ps1_affine", 1.0)
	RenderingServer.global_shader_parameter_set("ps1_dither", 1.0)
	RenderingServer.global_shader_parameter_set("ps1_linear_out", 1.0 if linear_out else 0.0)
	_push_fog()
	changed.emit()


func _push_fog() -> void:
	var k: float = TIERS[tier]["fog"]
	var c: Color = _fog["color"]
	RenderingServer.global_shader_parameter_set("ps1_fog_color", Vector3(c.r, c.g, c.b))
	RenderingServer.global_shader_parameter_set("ps1_fog_near", float(_fog["near"]) * k)
	RenderingServer.global_shader_parameter_set("ps1_fog_far", float(_fog["far"]) * k)
