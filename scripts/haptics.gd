class_name Haptics
extends RefCounted
## Handheld vibration that respects the Haptics setting. No-op on desktop.


static func vibrate(ms: int) -> void:
	if not SaveManager.profile.haptics_enabled:
		return
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)
