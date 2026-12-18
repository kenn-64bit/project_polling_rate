class_name HudPreview
extends Node
## Debug builds: F4 in a duel steps the HUD through its states so each can be
## checked against the GUI spec without playing for it:
##   Idle -> Drawing -> Cast -> Hurt / incoming -> Emote picker -> Emote bubbles
## It drives the HUD directly (and the HUD-only EventBus signals); combat state
## is not touched, so the real HP and stability come back on the next update.

const STATES: Array[String] = ["Idle", "Drawing", "Cast", "Hurt / incoming", "Emote picker", "Emote bubbles"]

var hud: DuelHud
var _state: int = -1


func state_name() -> String:
	return STATES[_state] if _state >= 0 else ""


## Shows the next state; returns its name.
func step() -> String:
	_state = (_state + 1) % STATES.size()
	show_state(_state)
	return STATES[_state]


func show_state(index: int) -> void:
	_state = index
	_reset()
	var zone: Rect2 = hud.stroke_layer.zone()
	var c: Vector2 = zone.get_center()
	var u: float = hud.unit()
	match index:
		1:
			# A spiral in progress, finger still down.
			var pts := PackedVector2Array()
			for i: int in 70:
				var t: float = float(i) / 69.0
				pts.append(c + Vector2.from_angle(-t * 1.6 * TAU) * (12.0 + 80.0 * t) * u)
			hud.stroke_layer.preview_stroke(pts)
		2:
			var water: SpellData = SpellRegistry.for_rune(&"water")
			hud.rune_row.highlight(&"water")
			hud.stroke_layer.preview_ghost(&"water", Rect2(c - Vector2(90.0, 90.0) * u, Vector2(180.0, 180.0) * u))
			hud.rival_plate.show_damage(water.damage if water else 12.0)
			hud.idle_hint.visible = false
			EventBus.stability_changed.emit(GameState.PLAYER, 38.0, StabilitySystem.Zone.FOCUSED)
		3:
			hud.hurt.pulse()
			hud.call("_start_counter", 2.5)
		4:
			hud.toggle_emote_panel()
		5:
			hud.my_bubble.play(&"laugh")
			hud.rival_bubble.play(&"cool")
			hud.call("_anchor_world")


func _reset() -> void:
	hud.stroke_layer.cancel_stroke()
	hud.emote_panel.close_panel()
	hud.cast_banner.clear()
	hud.call("_end_counter")
	hud.my_bubble.stop()
	hud.rival_bubble.stop()
	hud.call("_update_idle_hint")
