extends SceneTree
## Renders every SfxSynth sound to assets/audio/<key>.wav, so the game loads
## ready-made files instead of synthesizing at boot (that synthesis crashed
## low-end phones). Run after changing SfxSynth:
##   godot --headless --path . -s res://tools/bake_audio.gd
## Loops (music, breeze) are flagged in AudioManager after loading.
## Only SfxSynth keys are written here. The custom spell / shield WAVs (fire_*, earth_*,
## water_*, lightning_*, shield_*) come from tools/process_sfx.py and are never touched.


func _init() -> void:
	var dir: String = "res://assets/audio"
	DirAccess.make_dir_recursive_absolute(dir)
	var lib: Dictionary = SfxSynth.build_library()
	lib[&"breeze"] = SfxSynth.breeze_loop()
	var n: int = 0
	for key: StringName in lib:
		var wav: AudioStreamWAV = lib[key]
		var err: Error = wav.save_to_wav("%s/%s.wav" % [dir, key])
		if err != OK:
			push_error("bake failed for %s: %s" % [key, error_string(err)])
			quit(1)
			return
		n += 1
	print("baked %d sounds into %s" % [n, dir])
	quit(0)
