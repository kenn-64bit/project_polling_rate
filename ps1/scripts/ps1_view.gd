extends Control
## The low-res 3D window. Scene layout (full-rect Control):
##   PS1View (this script)
##     ├─ SubViewport "World3D"   (3D world: map scene + camera; msaa off, scaling off)
##     │    └─ CanvasLayer "Overlay3D"  (home sun rays ColorRect lives here so it is pixelated too)
##     └─ TextureRect "Present"   (viewport texture, full rect, texture_filter = NEAREST, stretch = SCALE)
## All crisp UI (menus/HUD) is a sibling ABOVE this node in the main viewport, so text never gets pixelated.

@onready var vp: SubViewport = $World3D
@onready var present: TextureRect = $Present
@onready var cam: Camera3D = $World3D/Camera3D
@onready var sun_rays: ColorRect = $World3D/Overlay3D/SunRays

const SUN_EXPORT := Vector3(40, 36, -264) # the export's sun glow point (prototype HOME_RAYS)
const SUN_WORLD := Vector3(40, 62, -264)   # home sun: the prototype HOME_RAYS point raised into open sky (the disc sat on the castle)
var map_root: Node3D
var map_id := ""


## Swaps the map: res://ps1/maps/<id>.scn, its fog / clear colour, camera mode, home sun rays.
func load_map(id: String, screen := "battle") -> Node3D:
	if map_root:
		map_root.queue_free()
	map_id = id
	map_root = (load("res://ps1/maps/%s.scn" % id) as PackedScene).instantiate() as Node3D
	vp.add_child(map_root)
	if id != "home":
		map_root.call("set_screen", screen)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = PS1Settings.use_map_fog(id)
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	($World3D/WorldEnvironment as WorldEnvironment).environment = env
	cam.call("cut_to", 0 if id == "home" else 1)
	sun_rays.visible = id == "home"
	if id == "home":
		_move_sun_glow()
	_fit()
	return map_root


## The export's one-point sun glow moves up with SUN_WORLD, so rays, disc and glow share one sun.
func _move_sun_glow() -> void:
	for mi: Node in map_root.find_children("*", "MeshInstance3D", true, false):
		var m := (mi as MeshInstance3D).mesh as ArrayMesh
		if m == null or m.get_surface_count() != 1 or m.surface_get_primitive_type(0) != Mesh.PRIMITIVE_POINTS:
			continue
		var v: PackedVector3Array = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		if v.size() == 1 and v[0].is_equal_approx(SUN_EXPORT):
			(mi as Node3D).position += SUN_WORLD - SUN_EXPORT
			(mi as GeometryInstance3D).extra_cull_margin = 64.0


func _process(_dt: float) -> void:
	if not sun_rays.visible:
		return
	var p := cam.unproject_position(SUN_WORLD) / Vector2(vp.size)
	var m := sun_rays.material as ShaderMaterial
	m.set_shader_parameter("sun_uv", Vector2(p.x, 1.0 - p.y))
	m.set_shader_parameter("aspect", float(vp.size.x) / float(vp.size.y))


func _ready() -> void:
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	present.texture = vp.get_texture()
	present.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	present.stretch_mode = TextureRect.STRETCH_SCALE
	present.set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(_fit)
	PS1Settings.changed.connect(_fit)
	_fit()


func _fit() -> void:
	var s := size
	if s.x <= 0.0 or s.y <= 0.0:
		return
	# prototype resize(): the SHORT side gets the retro resolution (240 = classic), keep aspect.
	var low := PS1Settings.world_low_res()
	var sh := float(PS1Settings.low_res_short_side()) if low else minf(minf(s.x, s.y) * minf(DisplayServer.screen_get_scale(), 2.0), 1080.0)
	var k := sh / minf(s.x, s.y)
	present.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if low else CanvasItem.TEXTURE_FILTER_LINEAR
	var lw := int(round(s.x * k))
	var lh := int(round(s.y * k))
	vp.size = Vector2i(lw, lh)
	var kl := float(PS1Settings.low_res_short_side()) / minf(s.x, s.y)
	RenderingServer.global_shader_parameter_set("ps1_snap_res", Vector2(round(s.x * kl), round(s.y * kl)))
	var cam := vp.get_camera_3d()
	if cam:
		cam.fov = 56.0 if s.x < s.y else 40.0         # vertical FOV, keep_aspect = KEEP_HEIGHT
		RenderingServer.global_shader_parameter_set("ps1_point_scale", lh / (2.0 * tan(deg_to_rad(cam.fov) * 0.5)))
