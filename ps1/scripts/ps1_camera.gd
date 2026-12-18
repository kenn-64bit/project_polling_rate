extends Camera3D
## Camera behaviour from the prototype (VIEWS + frame()). Put this on the Camera3D inside PS1View/World3D.

enum Mode { HOME, ARENA }
var mode := Mode.HOME
const HOME_POS := Vector3(0, 9, 24)
const HOME_LOOK := Vector3(0, -4, -30)
const ARENA_POS := Vector3(0, 24, 18.5)      # lobby + battle, both maps
const ARENA_LOOK := Vector3(0, 0, -0.4)
var _p := ARENA_POS
var _t := ARENA_LOOK


func _ready() -> void:
	near = 0.3
	far = 420.0
	keep_aspect = Camera3D.KEEP_HEIGHT


## Call while the scroll transition fully covers the screen.
func cut_to(m: Mode) -> void:
	mode = m
	if m == Mode.ARENA:
		_p = ARENA_POS + Vector3(0, 6, 4)   # prototype starts slightly higher and settles in
		_t = ARENA_LOOK


func _process(dt: float) -> void:
	var t := Time.get_ticks_msec() / 1000.0
	if mode == Mode.HOME:
		global_position = HOME_POS
		look_at(HOME_LOOK)
		return
	var k := 1.0 - exp(-dt * 2.6)
	_p = _p.lerp(ARENA_POS + Vector3(sin(t * 0.12) * 0.12, sin(t * 0.2) * 0.02, cos(t * 0.1) * 0.08), k)
	_t = _t.lerp(ARENA_LOOK, k)
	global_position = _p
	look_at(_t)
