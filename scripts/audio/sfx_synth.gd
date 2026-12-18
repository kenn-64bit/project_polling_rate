class_name SfxSynth
extends RefCounted
## Procedural placeholder audio: every sound is synthesized at runtime into an
## AudioStreamWAV, so the game ships with no audio files and works fully offline.
## Cozy palette: soft plucks, glassy rune chimes, puffy thumps, a breeze loop,
## birdsong chirps and a gentle pentatonic music loop.

const RATE: int = 22050


static func build_library() -> Dictionary:
	var lib: Dictionary = {}
	lib[&"rune_fire"] = chime([784.0, 988.0, 1175.0], 0.32, 0.9)
	lib[&"rune_water"] = chime([659.0, 880.0], 0.4, 0.7, 6.0)
	lib[&"rune_lightning"] = chime([1319.0, 1760.0, 2637.0], 0.22, 0.6)
	lib[&"rune_earth"] = chime([392.0, 587.0], 0.35, 0.9)
	lib[&"rune_aegis"] = chime([1047.0, 1568.0], 0.45, 0.7)
	lib[&"fizzle"] = _mix([noise(0.18, 0.35, 0.5), sweep(420.0, 180.0, 0.18, 0.4)])
	lib[&"cast"] = noise(0.22, 0.6, 0.55, true)
	lib[&"shield"] = _mix([chime([880.0, 1319.0], 0.5, 0.5, 3.0), noise(0.3, 0.15, 0.2, true)])
	lib[&"impact"] = _mix([sweep(150.0, 48.0, 0.22, 0.9), noise(0.12, 0.25, 0.5)])
	lib[&"clash"] = _mix([sweep(320.0, 90.0, 0.2, 0.6), noise(0.2, 0.5, 0.6)])
	lib[&"parry"] = chime([1319.0, 1976.0], 0.5, 0.75)
	lib[&"perfect"] = arpeggio([1047.0, 1319.0, 1568.0, 2093.0], 0.06, 0.45, 0.6)
	lib[&"reaction"] = arpeggio([659.0, 988.0, 1319.0], 0.05, 0.3, 0.6)
	lib[&"backfire"] = _mix([noise(0.5, 0.1, 0.8), sweep(200.0, 55.0, 0.4, 0.7)])
	lib[&"tick"] = chime([1760.0], 0.05, 0.45)
	lib[&"count"] = chime([880.0], 0.18, 0.6)
	lib[&"duel"] = arpeggio([523.0, 659.0, 784.0, 1047.0], 0.05, 0.4, 0.7)
	lib[&"overdrive"] = arpeggio([523.0, 659.0, 784.0, 1047.0, 1319.0], 0.08, 0.6, 0.75)
	lib[&"overtime"] = arpeggio([440.0, 415.0, 440.0, 523.0], 0.1, 0.5, 0.7)
	lib[&"drain"] = sweep(660.0, 110.0, 1.2, 0.5)
	lib[&"win"] = arpeggio([523.0, 659.0, 784.0, 1047.0, 1319.0, 1568.0], 0.09, 0.8, 0.7)
	lib[&"lose"] = arpeggio([659.0, 587.0, 523.0, 392.0], 0.14, 0.7, 0.6)
	lib[&"draw"] = arpeggio([523.0, 659.0, 587.0, 523.0], 0.12, 0.6, 0.6)
	lib[&"click"] = chime([1175.0], 0.06, 0.4)
	lib[&"denied"] = sweep(240.0, 200.0, 0.1, 0.4)
	lib[&"chirp"] = birdsong()
	return lib


static func to_wav(samples: PackedFloat32Array, _loop: bool = false) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for i: int in samples.size():
		bytes.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = bytes
	# Keep LOOP_DISABLED: AudioStreamWAV.LOOP_FORWARD crashes Godot's native
	# WAV resampler on Android when wrapping at loop_end. AudioManager loops
	# music and ambience via AudioStreamPlayer.finished instead.
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	return wav


## Soft bell: summed partials with a fast attack and exponential decay.
## vibrato_hz > 0 adds a gentle wobble (water).
static func chime(freqs: Array, dur: float, gain: float, vibrato_hz: float = 0.0) -> AudioStreamWAV:
	return to_wav(_chime_samples(freqs, dur, gain, vibrato_hz))


static func _chime_samples(freqs: Array, dur: float, gain: float, vibrato_hz: float = 0.0) -> PackedFloat32Array:
	var n: int = int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var k: float = 1.0 / float(freqs.size())
	for i: int in n:
		var t: float = float(i) / RATE
		var env: float = minf(t / 0.006, 1.0) * exp(-t * 5.5 / dur)
		var wob: float = 1.0 + (0.01 * sin(TAU * vibrato_hz * t) if vibrato_hz > 0.0 else 0.0)
		var s: float = 0.0
		for f: float in freqs:
			s += sin(TAU * f * wob * t) + 0.25 * sin(TAU * f * 2.0 * t) * exp(-t * 12.0)
		out[i] = s * k * env * gain * 0.6
	return out


## Notes played one after another (fanfares, jingles).
static func arpeggio(freqs: Array, step: float, tail: float, gain: float) -> AudioStreamWAV:
	var total: float = step * float(freqs.size()) + tail
	var out := PackedFloat32Array()
	out.resize(int(total * RATE))
	for j: int in freqs.size():
		var note: PackedFloat32Array = _chime_samples([freqs[j]], tail, gain)
		var offset: int = int(step * float(j) * RATE)
		for i: int in note.size():
			if offset + i < out.size():
				out[offset + i] += note[i]
	return to_wav(out)


## Filtered noise burst. brightness 0..1 = one-pole lowpass amount.
## swell: fades in then out (whoosh) instead of a hit.
static func noise(dur: float, brightness: float, gain: float, swell: bool = false) -> AudioStreamWAV:
	var n: int = int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var lp: float = 0.0
	var a: float = clampf(brightness, 0.02, 1.0)
	for i: int in n:
		var t: float = float(i) / float(n)
		lp += a * (rng.randf_range(-1.0, 1.0) - lp)
		var env: float = sin(PI * t) if swell else exp(-t * 6.0) * minf(t * 80.0, 1.0)
		out[i] = lp * env * gain
	return to_wav(out)


## Pitch sweep (thumps, poofs, drains).
static func sweep(f0: float, f1: float, dur: float, gain: float) -> AudioStreamWAV:
	var n: int = int(dur * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var phase: float = 0.0
	for i: int in n:
		var t: float = float(i) / float(n)
		var f: float = lerpf(f0, f1, t)
		phase += TAU * f / RATE
		out[i] = sin(phase) * exp(-t * 3.0) * minf(t * 200.0, 1.0) * gain
	return to_wav(out)


static func birdsong() -> AudioStreamWAV:
	var notes: Array[Vector2] = [Vector2(2800.0, 3600.0), Vector2(3400.0, 2900.0), Vector2(3000.0, 3900.0)]
	var out := PackedFloat32Array()
	var gap: int = int(0.05 * RATE)
	for v: Vector2 in notes:
		var n: int = int(0.07 * RATE)
		var phase: float = 0.0
		for i: int in n:
			var t: float = float(i) / float(n)
			phase += TAU * lerpf(v.x, v.y, t) / RATE
			out.append(sin(phase) * sin(PI * t) * 0.18)
		for i: int in gap:
			out.append(0.0)
	return to_wav(out)


## Seamless 4 s breeze: lowpassed noise with a slow swell (period = loop length).
static func breeze_loop() -> AudioStreamWAV:
	var n: int = 4 * RATE
	var out := PackedFloat32Array()
	out.resize(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var lp: float = 0.0
	var lp2: float = 0.0
	for i: int in n:
		lp += 0.04 * (rng.randf_range(-1.0, 1.0) - lp)
		lp2 += 0.08 * (lp - lp2)
		var swell: float = 0.55 + 0.45 * sin(TAU * float(i) / float(n))
		out[i] = lp2 * swell * 2.2
	# Crossfade the seam.
	var fade: int = int(0.05 * RATE)
	for i: int in fade:
		var w: float = float(i) / float(fade)
		out[i] = out[i] * w + out[n - fade + i] * (1.0 - w)
	return to_wav(out, true)


## Gentle 8-beat pentatonic pluck loop (100 bpm). The AudioManager raises its
## pitch_scale for the faster Overdrive tempo.
static func music_loop() -> AudioStreamWAV:
	var beat: float = 0.6
	var beats: int = 8
	var n: int = int(beat * float(beats) * RATE)
	var out := PackedFloat32Array()
	out.resize(n)
	var melody: Array[float] = [523.0, 659.0, 784.0, 659.0, 880.0, 784.0, 659.0, 587.0]
	var bass: Array[float] = [131.0, 131.0, 175.0, 175.0, 147.0, 147.0, 196.0, 196.0]
	for b: int in beats:
		var start: int = int(float(b) * beat * RATE)
		var len_samples: int = int(beat * RATE)
		for i: int in len_samples:
			var t: float = float(i) / RATE
			var pluck: float = sin(TAU * melody[b] * t) * exp(-t * 6.0) * 0.16
			var low: float = sin(TAU * bass[b] * t) * exp(-t * 2.5) * 0.14
			var idx: int = (start + i) % n
			out[idx] += pluck + low
			# A soft echo half a beat later.
			var echo_idx: int = (start + i + int(beat * 0.5 * RATE)) % n
			out[echo_idx] += pluck * 0.3
	return to_wav(out, true)


static func _mix(streams: Array) -> AudioStreamWAV:
	var longest: int = 0
	var decoded: Array[PackedFloat32Array] = []
	for s: AudioStreamWAV in streams:
		var data: PackedByteArray = s.data
		var f := PackedFloat32Array()
		f.resize(data.size() / 2)
		for i: int in f.size():
			f[i] = float(data.decode_s16(i * 2)) / 32767.0
		decoded.append(f)
		longest = maxi(longest, f.size())
	var out := PackedFloat32Array()
	out.resize(longest)
	for f: PackedFloat32Array in decoded:
		for i: int in f.size():
			out[i] += f[i]
	return to_wav(out)
