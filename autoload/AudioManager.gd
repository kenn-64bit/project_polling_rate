extends Node
## Cozy audio: synthesized SFX (SfxSynth), a daylight breeze + birdsong ambience
## and a soft music loop, routed to Music / SFX / Ambience buses. Listens to
## EventBus, so gameplay code never calls audio directly.
##
## One-shots play on a small round-robin pool of plain AudioStreamPlayers per
## bus (AudioStreamPolyphonic crashed some Android phones), so rapid casts
## overlap and every voice keeps its own pitch and volume.
##
## The sounds are pre-baked from SfxSynth into assets/audio/*.wav
## (tools/bake_audio.gd) and loaded on the main thread at boot. Runtime
## synthesis on a worker thread crashed low-end Android phones.

const BUS_MUSIC: StringName = &"Music"
const BUS_SFX: StringName = &"SFX"
const BUS_AMBIENCE: StringName = &"Ambience"
const SFX_POLYPHONY: int = 12
const AMBIENCE_POLYPHONY: int = 3
const OVERDRIVE_TEMPO: float = 1.15
const CHIRP_INTERVAL: Vector2 = Vector2(4.0, 11.0)

var _streams: Dictionary = {}
## Bus name -> Array of AudioStreamPlayer for one-shots.
var _voices: Dictionary = {}
## Bus name -> next pool index to try.
var _next_voice: Dictionary = {}
var _music: AudioStreamPlayer
## Background music: "The Green Orbs - Sand Castles" on two players that crossfade over the
## track's tail, so it loops with no gap. It is an autoload, so it keeps playing across screens.
const MUSIC_PATH: String = "res://assets/The Green Orbs - Sand Castles.mp3"
const MUSIC_LOOP_END: float = 142.5 # the music's end; the file then fades to silence
const MUSIC_XFADE: float = 3.0      # seconds the next pass overlaps this one
## Ducking: my own casts lower the music; after a quiet spell it comes back up. Every change is
## a cubic Bezier from the current level (flat at both ends), and the rise only starts after
## DUCK_IDLE_S without casting, so it never dips and jumps back.
const DUCK_GAIN: float = 0.4        # about -8 dB while casting
const DUCK_DOWN_S: float = 0.8
const DUCK_UP_S: float = 2.5
const DUCK_IDLE_S: float = 3.0
var _music_b: AudioStreamPlayer
var _xfade_t: float = -1.0
var _duck: float = 1.0
var _duck_from: float = 1.0
var _duck_to: float = 1.0
var _duck_t: float = 1.0
var _duck_len: float = 1.0
var _idle_left: float = 0.0
var _ambience: AudioStreamPlayer
var _want_music: bool = false
var _want_ambience: bool = false
var _chirp_left: float = 6.0
var _rng := RandomNumberGenerator.new()
## One voice per side for the channel (wind-up) cue, so it can be cut on release / interrupt.
var _channel_players: Array[AudioStreamPlayer] = []
## Process frame of the last spell_hit per side: wizard_damaged for that hit stays silent.
var _hit_frame: Array[int] = [-1, -1]


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_ensure_buses()
	_music = _make_player(BUS_MUSIC)
	_music_b = _make_player(BUS_MUSIC)
	for mp: AudioStreamPlayer in [_music, _music_b]:
		mp.finished.connect(_on_music_finished.bind(mp))
	_ambience = _make_player(BUS_AMBIENCE)
	_ambience.finished.connect(_on_ambience_finished)
	_add_voices(BUS_SFX, SFX_POLYPHONY)
	_add_voices(BUS_AMBIENCE, AMBIENCE_POLYPHONY)
	for side: int in 2:
		_channel_players.append(_make_player(BUS_SFX))
	_load_sounds()
	apply_volumes()
	EventBus.rune_drawn.connect(func(rune: StringName, _c: float, _t: float, _n: int) -> void: play(StringName("rune_" + String(rune))))
	EventBus.rune_failed.connect(func(_g: StringName, _c: float, _t: float) -> void: play(&"fizzle"))
	EventBus.spell_cast.connect(_on_spell_cast)
	EventBus.spell_cast.connect(func(side: int, _s: SpellData, _p: float) -> void: _music_activity(side))
	EventBus.spell_channel_started.connect(func(side: int, _s: SpellData, _c: float) -> void: _music_activity(side))
	EventBus.wizard_damaged.connect(_on_damaged)
	# Perfect parry keeps its cue; a normal block plays shield_hit from _on_spell_hit.
	EventBus.parried.connect(func(_side: int, perfect: bool) -> void:
		if perfect:
			play(&"perfect"))
	EventBus.spell_channel_started.connect(_on_channel_started)
	EventBus.channel_interrupted.connect(_stop_channel)
	EventBus.spell_hit.connect(_on_spell_hit)
	EventBus.barrier_expired.connect(func(_side: int) -> void: play(&"shield_off", 1.0, -3.0))
	EventBus.backfired.connect(func(_side: int) -> void: play(&"backfire"))
	EventBus.projectiles_clashed.connect(func(_w: int) -> void: play(&"clash"))
	EventBus.match_phase_changed.connect(_on_phase)
	EventBus.match_final_tick.connect(func(_s: int) -> void: play(&"tick"))
	EventBus.match_ended.connect(_on_match_ended)
	EventBus.duel_countdown.connect(func(s: int) -> void: play(&"duel" if s == 0 else &"count"))
	EventBus.ui_clicked.connect(func() -> void: play(&"click"))
	EventBus.cast_rejected.connect(func(_side: int, _r: StringName) -> void: play(&"denied", 1.0, -6.0))


func _exit_tree() -> void:
	_voices.clear()
	_streams.clear()
	for mp: AudioStreamPlayer in [_music, _music_b]:
		if mp:
			mp.stream = null
	if _ambience:
		_ambience.stream = null


## True once the synthesized sounds are loaded.
func is_ready() -> bool:
	return not _streams.is_empty()


func play(sound: StringName, pitch: float = 1.0, volume_db: float = 0.0, bus: StringName = BUS_SFX) -> void:
	var stream: AudioStream = _streams.get(sound, null)
	var pool: Array = _voices.get(bus, [])
	if stream == null or pool.is_empty():
		return
	var idx: int = AudioServer.get_bus_index(bus)
	if idx >= 0 and AudioServer.is_bus_mute(idx):
		return
	if is_spell_sound(sound):
		if _spell_gain() <= 0.001:
			return
		volume_db += linear_to_db(_spell_gain())
	# Next idle player; if all are busy, reuse the one after the last used.
	var start: int = _next_voice.get(bus, 0)
	var p: AudioStreamPlayer = pool[start % pool.size()]
	for i: int in pool.size():
		var cand: AudioStreamPlayer = pool[(start + i) % pool.size()]
		if not cand.playing:
			p = cand
			start += i
			break
	_next_voice[bus] = (start + 1) % pool.size()
	p.stop()
	p.stream = stream
	p.pitch_scale = clampf(pitch, 0.25, 4.0)
	p.volume_db = volume_db
	p.play()


## Starts the music if it is not already playing; a screen change never restarts it.
func start_music() -> void:
	_want_music = true
	if _music.stream == null:
		return
	set_overdrive_tempo(false)
	if not _music.playing and not _music_b.playing:
		_xfade_t = -1.0
		_music.play()
		_apply_music_gain()


func stop_music() -> void:
	_want_music = false
	_music.stop()
	_music_b.stop()
	_xfade_t = -1.0


## My cast or wind-up: duck the music and (re)start the idle countdown.
func _music_activity(side: int) -> void:
	if side != GameState.PLAYER:
		return
	_idle_left = DUCK_IDLE_S
	if not is_equal_approx(_duck_to, DUCK_GAIN):
		_duck_toward(DUCK_GAIN, DUCK_DOWN_S)


## Bezier from the current level to `target` (never a jump: it starts where the level is now).
func _duck_toward(target: float, seconds: float) -> void:
	_duck_from = _duck
	_duck_to = target
	_duck_t = 0.0
	_duck_len = maxf(seconds, 0.01)


func _music_process(delta: float) -> void:
	if _idle_left > 0.0:
		_idle_left -= delta
		if _idle_left <= 0.0:
			_duck_toward(1.0, DUCK_UP_S)
	if _duck_t < 1.0:
		_duck_t = minf(_duck_t + delta / _duck_len, 1.0)
		_duck = bezier_interpolate(_duck_from, _duck_from, _duck_to, _duck_to, _duck_t)
	if not _want_music or _music.stream == null:
		return
	# Seamless loop: before the tail, start the other player from the top and crossfade.
	if _xfade_t < 0.0 and _music.playing and _music.get_playback_position() >= MUSIC_LOOP_END - MUSIC_XFADE:
		_music_b.pitch_scale = _music.pitch_scale
		_music_b.play(0.0)
		_xfade_t = 0.0
	if _xfade_t >= 0.0:
		_xfade_t = minf(_xfade_t + delta * _music.pitch_scale / MUSIC_XFADE, 1.0)
		if _xfade_t >= 1.0:
			_music.stop()
			var t: AudioStreamPlayer = _music
			_music = _music_b
			_music_b = t
			_xfade_t = -1.0
	_apply_music_gain()


func _apply_music_gain() -> void:
	var a: float = 1.0
	var b: float = 0.0
	if _xfade_t >= 0.0:
		a = bezier_interpolate(1.0, 1.0, 0.0, 0.0, _xfade_t)
		b = bezier_interpolate(0.0, 0.0, 1.0, 1.0, _xfade_t)
	_music.volume_db = linear_to_db(maxf(a * _duck, 0.0001))
	_music_b.volume_db = linear_to_db(maxf(b * _duck, 0.0001))


func start_ambience() -> void:
	_want_ambience = true
	if _ambience.stream != null and not _ambience.playing:
		_ambience.play()


# --- Loading ----------------------------------------------------------------------

const AUDIO_DIR: String = "res://assets/audio/"
const SOUND_KEYS: Array[StringName] = [
	&"rune_fire", &"rune_water", &"rune_lightning", &"rune_earth", &"rune_aegis",
	&"fizzle", &"cast", &"shield", &"impact", &"clash", &"parry", &"perfect",
	&"reaction", &"backfire", &"tick", &"count", &"duel", &"overdrive", &"overtime",
	&"drain", &"win", &"lose", &"draw", &"click", &"denied", &"chirp",
	# Custom spell / shield SFX (tools/process_sfx.py, SFX_INTEGRATION_PLAN.md).
	&"fire_channel", &"fire_cast", &"fire_hit",
	&"earth_channel", &"earth_cast", &"earth_hit",
	&"lightning_channel", &"lightning_cast", &"lightning_hit",
	&"water_channel", &"water_cast", &"water_hit",
	&"shield_on", &"shield_off", &"shield_hit", &"shield_break",
]
## Left behind by older builds that synthesized at runtime.
const OLD_CACHE_PATH: String = "user://sfx_cache.bin"


func _load_sounds() -> void:
	if FileAccess.file_exists(OLD_CACHE_PATH):
		DirAccess.remove_absolute(OLD_CACHE_PATH)
	for key: StringName in SOUND_KEYS:
		var s: AudioStream = _load_stream(key)
		if s:
			_streams[key] = s
	var music: AudioStream = load(MUSIC_PATH) if ResourceLoader.exists(MUSIC_PATH) else null
	if music is AudioStreamMP3:
		(music as AudioStreamMP3).loop = false # looped by the crossfade above
	_music.stream = music
	_music_b.stream = music
	_ambience.stream = _load_stream(&"breeze")
	CrashLog.mark("audio_loaded")


func _load_stream(key: StringName) -> AudioStream:
	var path: String = AUDIO_DIR + String(key) + ".wav"
	if not ResourceLoader.exists(path):
		push_warning("AudioManager: missing %s" % path)
		return null
	var s: AudioStream = load(path)
	# Never enable AudioStreamWAV.LOOP_FORWARD: looping at loop_end crashes
	# Godot's native AudioStreamPlaybackWAV mixer on Android (e.g. Realme /
	# Transsion phones crash at exactly 4.0 s when breeze.wav wraps). Loop
	# music and ambience via AudioStreamPlayer.finished instead.
	if s is AudioStreamWAV:
		(s as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_DISABLED
	return s


## Safety net (e.g. a hitch skipped the crossfade start): the active player restarts.
func _on_music_finished(p: AudioStreamPlayer) -> void:
	if _want_music and p == _music and p.stream != null and not _music_b.playing:
		_xfade_t = -1.0
		p.play()


func _on_ambience_finished() -> void:
	if _want_ambience and _ambience and _ambience.stream != null:
		_ambience.play()


func set_overdrive_tempo(on: bool) -> void:
	_music.pitch_scale = OVERDRIVE_TEMPO if on else 1.0
	_music_b.pitch_scale = _music.pitch_scale


## Spell sounds (Settings > Spell sounds scales these): wind-ups, casts, hits, shield cues.
static func is_spell_sound(key: StringName) -> bool:
	var k := String(key)
	return k.ends_with("_channel") or k.ends_with("_cast") or k.ends_with("_hit") or k.begins_with("shield_") \
		or k in ["cast", "shield", "impact", "clash", "parry", "perfect", "reaction"]


func _spell_gain() -> float:
	return clampf(SaveManager.profile.spell_sfx_volume, 0.0, 1.0)


## Applies the volume settings from the saved profile to the buses.
func apply_volumes() -> void:
	for cp: AudioStreamPlayer in _channel_players:
		cp.volume_db = linear_to_db(maxf(_spell_gain(), 0.001))
	var p: ProfileData = SaveManager.profile
	_set_bus(BUS_SFX, p.sfx_volume)
	_set_bus(BUS_MUSIC, p.music_volume)
	_set_bus(BUS_AMBIENCE, p.ambience_volume)


func _process(delta: float) -> void:
	_music_process(delta)
	if not _ambience.playing:
		return
	_chirp_left -= delta
	if _chirp_left <= 0.0:
		_chirp_left = _rng.randf_range(CHIRP_INTERVAL.x, CHIRP_INTERVAL.y)
		play(&"chirp", _rng.randf_range(0.85, 1.2), -8.0, BUS_AMBIENCE)


func _set_bus(bus: StringName, linear: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus)
	if idx < 0:
		return
	AudioServer.set_bus_mute(idx, linear <= 0.001)
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(linear, 0.001)))


func _ensure_buses() -> void:
	for bus: StringName in [BUS_MUSIC, BUS_SFX, BUS_AMBIENCE]:
		if AudioServer.get_bus_index(bus) >= 0:
			continue
		AudioServer.add_bus()
		var idx: int = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus)
		AudioServer.set_bus_send(idx, &"Master")


func _make_player(bus: StringName) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus
	add_child(p)
	return p


func _add_voices(bus: StringName, polyphony: int) -> void:
	var pool: Array = []
	for i: int in polyphony:
		pool.append(_make_player(bus))
	_voices[bus] = pool
	_next_voice[bus] = 0


func _on_spell_cast(side: int, spell: SpellData, power: float) -> void:
	_stop_channel(side)
	if spell.kind == SpellData.Kind.BARRIER:
		play(&"shield_on" if _streams.has(&"shield_on") else &"shield")
		return
	var key := StringName(String(spell.rune) + "_cast")
	if _streams.has(key):
		play(key, 0.94 + 0.12 * clampf(power, 0.0, 1.0))
	else:
		play(&"cast", 0.85 + 0.3 * power + (0.0 if spell.speed >= 5.0 else -0.15))


## Wind-up cue on this side's own voice (Aegis stays silent: shield_on plays on release).
func _on_channel_started(side: int, spell: SpellData, _channel_s: float) -> void:
	if spell.kind == SpellData.Kind.BARRIER or side < 0 or side >= _channel_players.size():
		return
	var stream: AudioStream = _streams.get(StringName(String(spell.rune) + "_channel"), null)
	var idx: int = AudioServer.get_bus_index(BUS_SFX)
	if stream == null or (idx >= 0 and AudioServer.is_bus_mute(idx)):
		return
	if _spell_gain() <= 0.001:
		return
	var p: AudioStreamPlayer = _channel_players[side]
	p.stop()
	p.stream = stream
	p.volume_db = linear_to_db(_spell_gain())
	p.play()


func _stop_channel(side: int) -> void:
	if side >= 0 and side < _channel_players.size():
		_channel_players[side].stop()


## Per-element hit cues. A perfect parry is left to `parried` (no double cue).
func _on_spell_hit(target: int, spell: SpellData, damage: float, reaction: StringName, blocked: bool,
		perfect_parry: bool, shield_broken: bool) -> void:
	if target >= 0 and target < 2:
		_hit_frame[target] = Engine.get_process_frames()
	if perfect_parry:
		return
	var key := StringName(String(spell.rune) + "_hit")
	if not _streams.has(key):
		key = &"impact"
	if shield_broken:
		play(&"shield_break")
		play(key, 1.0, -2.0)
	elif blocked:
		play(&"shield_hit")
		return
	else:
		play(key, clampf(1.1 - damage / 80.0, 0.85, 1.1))
	if reaction != &"":
		play(&"reaction")


func _on_damaged(side: int, amount: float, reaction: StringName) -> void:
	if reaction == &"burn" or reaction == &"backfire":
		return
	if side >= 0 and side < 2 and _hit_frame[side] == Engine.get_process_frames():
		return # already voiced by _on_spell_hit
	play(&"impact", clampf(1.3 - amount / 40.0, 0.7, 1.3))
	if reaction != &"":
		play(&"reaction")


func _on_phase(phase: int) -> void:
	match phase:
		MatchTimer.Phase.OVERDRIVE:
			play(&"overdrive")
			set_overdrive_tempo(true)
		MatchTimer.Phase.OVERTIME:
			play(&"overtime")
			set_overdrive_tempo(true)
		MatchTimer.Phase.TIEBREAKER:
			play(&"drain")


func _on_match_ended(result: MatchTimer.Result) -> void:
	set_overdrive_tempo(false)
	_stop_channel(0)
	_stop_channel(1)
	play(jingle_for(result))


## End-of-match jingle: a Draw gets its own neutral one, not the defeat one.
static func jingle_for(result: MatchTimer.Result) -> StringName:
	if result.is_draw():
		return &"draw"
	return &"win" if result.winner == GameState.PLAYER else &"lose"
