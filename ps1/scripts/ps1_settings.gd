extends Node
## Autoload "PS1Settings". Quality presets (from the Godot PS1 optimisation guide) + the PS1 look toggles.
## Owns every global shader uniform; nothing else should write them.

signal changed

const PRESETS := {
	# short side of the low-res 3D viewport, FPS cap, particle share, fog distance scale
	"low": {"res": 160, "fps": 30, "particles": 0.5, "fog": 0.8},
	"medium": {"res": 240, "fps": 60, "particles": 1.0, "fog": 1.0},   # = the prototype's default look
	"high": {"res": 360, "fps": 60, "particles": 1.0, "fog": 1.15},
}
const CFG := "user://ps1_settings.cfg"

## Map table (prototype: MAPS, FOGS, NAMES). Fog = clear colour, near, far.
const MAP_INFO := {
	"home": {"name": "The Lakeside", "desc": "", "fog": [Color(0.93, 0.80, 0.64), 45.0, 300.0]},
	"clearing": {"name": "Jungle Clearing", "desc": "Map 1/2 · sunbeams", "fog": [Color(0.27, 0.40, 0.26), 26.0, 62.0]},
	"town": {"name": "Town Square", "desc": "Map 2/2 · taverns", "fog": [Color(0.74, 0.69, 0.60), 34.0, 80.0]},
}
const ARENA_MAPS: Array[String] = ["clearing", "town"]
const LOBBY_TITLE := "Hotspot Circle"
const _BOOL_KEYS: Array[String] = ["enabled", "world_ps1", "wizards_ps1", "spells_ps1", "scroll_ps1", "snap", "affine", "dither", "fog"]
## Visual layers: parts that may render in the second (HD or low-res) view.
const WIZARD_LAYER := 1 << 18
const SPELL_LAYER := 1 << 19   # = SpellFx.FX_LAYER

var preset := "medium"
## Settings > Retro (PS1). `enabled` is the master switch; each part below only counts while it is on.
## A part "in PS1" is drawn in the low-res pass; otherwise at the screen's real pixels.
var enabled := true
var world_ps1 := true        # map / background
var wizards_ps1 := true      # the two wizards
var spells_ps1 := false      # spells, impacts, wind-ups (HD by default: readable on Low)
var scroll_ps1 := true       # pixelated page transition
var snap := true             # vertex wobble
var affine := true           # texture warp
var dither := true           # 15-bit dither
var fog := true
var linear_out := false      # set by the calibration step in the integration guide (§4a: measured, stays false)
## Arena picked on the home menu (saved). A LAN client plays the host's pick instead (session_map).
var arena_map := "clearing"
var session_map := ""
var _probed := false

var _fog := {"color": Color(0.27, 0.40, 0.26), "near": 26.0, "far": 62.0}


func _ready() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CFG) == OK:
		preset = cfg.get_value("ps1", "preset", preset)
		if not PRESETS.has(preset):
			preset = auto_detect()
		for k: String in _BOOL_KEYS:
			set(k, bool(cfg.get_value("ps1", k, get(k))))
		if cfg.has_section_key("ps1", "effects") and not bool(cfg.get_value("ps1", "effects", true)):
			snap = false # pre-0.11 "Retro effects" off
			affine = false
			dither = false
		var m: String = cfg.get_value("ps1", "arena_map", arena_map)
		arena_map = m if ARENA_MAPS.has(m) else ARENA_MAPS[0]
	else:
		preset = auto_detect()
	apply()


func auto_detect() -> String:
	# No brand/model lists: decide from RAM, then let the runtime probe step down if needed.
	var mem: Dictionary = OS.get_memory_info()
	var gb := float(mem.get("physical", 8 << 30)) / float(1 << 30)
	if gb > 0.0 and gb < 4.5:
		return "low"
	if SaveManager.detect_low_end(): # weak GPU on a bigger-RAM phone (audit #5)
		return "low"
	if gb < 7.0:
		return "medium"
	return "high"


## Call once ~3 s after the home screen appears: drops one preset if the device cannot hold its target.
func probe_and_adjust() -> void:
	if _probed:
		return
	var scene := get_tree().current_scene
	if ScrollTransition.busy or scene == null or not scene.scene_file_path.ends_with("home_screen.tscn"):
		return # only measure a settled home screen (audit #5)
	_probed = true
	var fps := Engine.get_frames_per_second()
	var target: int = PRESETS[preset]["fps"]
	if fps < target * 0.8 and preset != "low":
		preset = "medium" if preset == "high" else "low"
		apply()
		save()


func set_preset(p: String) -> void:
	preset = p
	apply()
	save()


## Sets one of the Retro (PS1) switches by name (see _BOOL_KEYS).
func set_option(key: String, on: bool) -> void:
	if _BOOL_KEYS.has(key):
		set(key, on)
		apply()
		save()


## "All PS1": every part and effect on.
func set_all(on: bool) -> void:
	for k: String in _BOOL_KEYS:
		set(k, on)
	if on:
		spells_ps1 = true
	apply()
	save()


func all_ps1() -> bool:
	for k: String in _BOOL_KEYS:
		if not bool(get(k)):
			return false
	return true


## Effective switches (master included).
func world_low_res() -> bool:
	return enabled and world_ps1


func wizards_low_res() -> bool:
	return enabled and wizards_ps1


func spells_low_res() -> bool:
	return enabled and spells_ps1


func scroll_low_res() -> bool:
	return enabled and scroll_ps1


## Old name: any PS1 vertex / texture effect on.
var ps1_effects: bool:
	get:
		return enabled and (snap or affine or dither)


## Layers drawn by the second view (the one at the other resolution from the world).
func second_view_layers(with_spells: bool = true) -> int:
	var w: bool = world_low_res()
	var m := 0
	if wizards_low_res() != w:
		m |= WIZARD_LAYER
	if with_spells and spells_low_res() != w:
		m |= SPELL_LAYER
	return m


func save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("ps1", "preset", preset)
	for k: String in _BOOL_KEYS:
		cfg.set_value("ps1", k, get(k))
	cfg.set_value("ps1", "arena_map", arena_map)
	cfg.save(CFG)


## The arena for the next lobby / duel: the host's pick on a LAN client, else this phone's.
func current_arena() -> String:
	return session_map if ARENA_MAPS.has(session_map) else arena_map


func set_arena_map(id: String) -> void:
	if ARENA_MAPS.has(id):
		arena_map = id
		save()


func map_name(id: String) -> String:
	return String(MAP_INFO[id]["name"]) if MAP_INFO.has(id) else ""


## Fog of a map, pushed to the shaders; returns the clear colour (= fog colour) for the environment.
func use_map_fog(id: String) -> Color:
	var f: Array = MAP_INFO[id]["fog"]
	set_fog(f[0], f[1], f[2])
	return f[0]


func low_res_short_side() -> int:
	return int(PRESETS[preset]["res"])


func particle_share() -> float:
	return float(PRESETS[preset]["particles"])


## Per-map fog (values from the prototype: FOGS). Distance is scaled by the preset.
func set_fog(color: Color, near: float, far: float) -> void:
	_fog = {"color": color, "near": near, "far": far}
	_push_fog()


func apply() -> void:
	if not PRESETS.has(preset):
		preset = "medium"
	Engine.max_fps = int(PRESETS[preset]["fps"])
	var save := get_node_or_null("/root/SaveManager")
	if save and save.get("profile"):
		save.get("profile").set("low_graphics", preset == "low") # one quality system (audit #5)
	RenderingServer.global_shader_parameter_set("ps1_snap", 1.0 if enabled and snap else 0.0)
	RenderingServer.global_shader_parameter_set("ps1_affine", 1.0 if enabled and affine else 0.0)
	RenderingServer.global_shader_parameter_set("ps1_dither", 1.0 if enabled and dither else 0.0)
	RenderingServer.global_shader_parameter_set("ps1_linear_out", 1.0 if linear_out else 0.0)
	_push_fog()
	changed.emit()


func _push_fog() -> void:
	var k: float = PRESETS[preset]["fog"] if enabled and fog else 1000.0
	var c: Color = _fog["color"]
	RenderingServer.global_shader_parameter_set("ps1_fog_color", Vector3(c.r, c.g, c.b))
	RenderingServer.global_shader_parameter_set("ps1_fog_near", float(_fog["near"]) * k)
	RenderingServer.global_shader_parameter_set("ps1_fog_far", float(_fog["far"]) * k)
