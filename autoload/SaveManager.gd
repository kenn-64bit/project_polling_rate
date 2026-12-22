extends Node
## Offline persistence in user://. The profile is plain JSON (never a Godot
## resource, which could carry script code), written atomically: the new data
## goes to a temp file that then replaces the old one, so a crash or OS kill
## mid-save cannot corrupt the profile. Falls back to defaults if the file is
## missing or unreadable. Saves after each match or settings change.
## Never loads Godot resources from user:// (ResourceLoader can run embedded
## scripts), so old profile.tres files from pre-JSON builds are ignored.

const PROFILE_PATH: String = "user://profile.json"
const TEMP_PATH: String = "user://profile.json.tmp"

var profile: ProfileData = ProfileData.new()


func _ready() -> void:
	load_profile()
	apply_frame_cap()


## 60 fps until PS1Settings applies its tier's cap (the device tier owns the frame rate; there
## is no battery-saver setting). Never uncapped (hot, drains weak phones).
func apply_frame_cap() -> void:
	var ps1: Node = get_node_or_null("/root/PS1Settings")
	if ps1:
		ps1.call("apply")
	else:
		Engine.max_fps = 60


func load_profile() -> void:
	profile = ProfileData.new()
	var d: Variant = _read_json(PROFILE_PATH)
	if d == null:
		# A crash between writing the temp file and renaming it leaves it behind.
		d = _read_json(TEMP_PATH)
	if d is Dictionary:
		profile = ProfileData.from_dict(d)
		if not d.has("arena_map"):
			_migrate_arena_map()
		return
	if FileAccess.file_exists(PROFILE_PATH):
		push_warning("SaveManager: %s unreadable, starting a fresh profile" % PROFILE_PATH)


## Profile v1 kept the arena pick in user://ps1_settings.cfg: read it once.
func _migrate_arena_map() -> void:
	var cfg := ConfigFile.new()
	if cfg.load("user://ps1_settings.cfg") == OK:
		var m: String = str(cfg.get_value("ps1", "arena_map", profile.arena_map))
		if ProfileData.ARENA_MAPS.has(m):
			profile.arena_map = m


## The one way to change a saved setting: validates, applies, saves and announces it.
## Booleans, stepped levels (see ProfileData.LEVEL_SETTINGS), the stroke colour, the arena map
## and the last AI tier. Returns false for an unknown key or an out-of-range value.
func set_setting(key: String, value: Variant) -> bool:
	if not ProfileData.SETTING_KEYS.has(key):
		return false
	var current: Variant = profile.get(key)
	if typeof(value) != typeof(current):
		return false
	var v: Variant = value
	if ProfileData.LEVEL_SETTINGS.has(key):
		var count: int = (ProfileData.LEVEL_SETTINGS[key][1] as Array).size()
		v = clampi(int(value), 0, count - 1)
	elif key == "arena_map":
		if not ProfileData.ARENA_MAPS.has(str(value)):
			return false
	elif key == "stroke_color":
		v = clampi(int(value), 0, HudTheme.STROKE_COLORS.size() - 1)
	elif key == "last_ai_tier":
		v = clampi(int(value), 0, ProfileData.AI_TIERS - 1)
	profile.set(key, v)
	save()
	var audio: Node = get_node_or_null("/root/AudioManager")
	if audio and key.ends_with("_level"):
		audio.call("apply_volumes")
	EventBus.settings_changed.emit(key)
	return true


const LOW_END_RAM: int = 4 * 1024 * 1024 * 1024
## GPU families that struggle with the full 3D (older Mali, PowerVR, Adreno 4xx/5xx).
const LOW_END_GPU: PackedStringArray = ["PowerVR", "IMG ", "Mali-T", "Mali-4", "Mali-G5", "Adreno (TM) 4", "Adreno (TM) 5"]


## True on phones with <= 4 GB RAM or a known weak GPU.
static func detect_low_end() -> bool:
	var ram: int = int(OS.get_memory_info().get("physical", -1))
	if ram > 0 and ram <= LOW_END_RAM:
		return true
	var gpu: String = RenderingServer.get_video_adapter_name()
	for name: String in LOW_END_GPU:
		if gpu.contains(name):
			return true
	return false


func save() -> void:
	var err: Error = write_atomic(PROFILE_PATH, TEMP_PATH, JSON.stringify(profile.to_dict(), "\t"))
	if err != OK:
		push_warning("SaveManager: could not save profile (error %d)" % err)


## Writes text to temp, checks the write fully succeeded, then renames temp over
## path. On any failure the temp file is removed and path keeps its old content.
static func write_atomic(path: String, temp: String, text: String) -> Error:
	var f: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.flush()
	var err: Error = f.get_error()
	if err == OK and f.get_length() != text.to_utf8_buffer().size():
		err = ERR_FILE_CANT_WRITE
	f.close()
	if err != OK:
		DirAccess.remove_absolute(temp)
		return err
	return DirAccess.rename_absolute(temp, path)


## Parsed JSON at path, or null if missing or not valid JSON.
func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var text: String = FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if text.is_empty() or json.parse(text) != OK:
		return null
	return json.data


## Records a finished local 1v1 (hotspot / Wi-Fi) match.
func record_lan_match(result: MatchTimer.Result, player_stats: Dictionary) -> void:
	var p: ProfileData = profile
	p.matches_played += 1
	p.spells_cast += int(player_stats.get("casts", 0))
	p.perfect_parries += int(player_stats.get("perfect_parries", 0))
	p.backfires += int(player_stats.get("backfires", 0))
	var outcome: String = "draw"
	if result.is_draw():
		p.lan_draws += 1
	elif result.winner == GameState.PLAYER:
		p.lan_wins += 1
		outcome = "win"
	else:
		p.lan_losses += 1
		outcome = "loss"
	(
		p
		. history
		. push_front(
			{
				"tier": -1,
				"mode": "lan",
				"outcome": outcome,
				"reason": String(result.reason),
				"duration": snappedf(result.duration, 0.1),
				"unix_time": int(Time.get_unix_time_from_system()),
			}
		)
	)
	while p.history.size() > ProfileData.HISTORY_LIMIT:
		p.history.pop_back()
	save()


## Records a finished match against the AI. stats: DuelController.stats[PLAYER].
func record_match(tier: int, result: MatchTimer.Result, player_stats: Dictionary) -> void:
	var p: ProfileData = profile
	tier = clampi(tier, 0, ProfileData.AI_TIERS - 1)
	p.matches_played += 1
	p.spells_cast += int(player_stats.get("casts", 0))
	p.perfect_parries += int(player_stats.get("perfect_parries", 0))
	p.backfires += int(player_stats.get("backfires", 0))
	var outcome: String = "draw"
	if result.is_draw():
		p.ai_draws[tier] += 1
	elif result.winner == GameState.PLAYER:
		p.ai_wins[tier] += 1
		outcome = "win"
	else:
		p.ai_losses[tier] += 1
		outcome = "loss"
	(
		p
		. history
		. push_front(
			{
				"tier": tier,
				"outcome": outcome,
				"reason": String(result.reason),
				"duration": snappedf(result.duration, 0.1),
				"unix_time": int(Time.get_unix_time_from_system()),
			}
		)
	)
	while p.history.size() > ProfileData.HISTORY_LIMIT:
		p.history.pop_back()
	save()
