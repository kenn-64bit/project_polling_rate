class_name WorldAnchor
extends RefCounted
## Read-only helpers that place 2D HUD pieces over the 3D arena: where a
## wizard's head and body appear on screen. They only read the camera and the
## wizards; nothing in the 3D scene changes.

## Height (wizard-local units, before the wizard's scale) of the top of the hat.
## PS1 wizard model (Wizard.use_ps1_body): hat top at y 3.0, body radius 1.0.
const HEAD_Y: float = 3.0
## Wizard footprint on screen, in local units: half width and height.
const BODY_HALF_WIDTH: float = 1.0
const BODY_HEIGHT: float = 3.0


## Screen position (arena container's global coordinates) of a world point, or
## null when the arena has no camera or the point is behind it.
static func to_screen(arena: SubViewportContainer, camera: Camera3D, world: Vector3) -> Variant:
	if arena == null or camera == null or camera.is_position_behind(world):
		return null
	var viewport: SubViewport = camera.get_viewport() as SubViewport
	if viewport == null or viewport.size.x <= 0 or viewport.size.y <= 0:
		return null
	var vp_size := Vector2(viewport.size)
	var p: Vector2
	if camera.projection == Camera3D.PROJECTION_FRUSTUM:
		p = _frustum_project(camera, world, vp_size)
	else:
		p = camera.unproject_position(world)
	var rect: Rect2 = arena.get_global_rect()
	return rect.position + p * rect.size / vp_size


## Projects through a frustum (lens-shifted) camera the way the renderer does.
## Camera3D.unproject_position does not apply keep_aspect to frustum cameras,
## so for the arena's KEEP_WIDTH lens shift it stretches the vertical axis.
## camera.size is the near-plane width (KEEP_WIDTH) or height (KEEP_HEIGHT).
static func _frustum_project(camera: Camera3D, world: Vector3, vp_size: Vector2) -> Vector2:
	var v: Vector3 = camera.global_transform.affine_inverse() * world
	var aspect: float = vp_size.x / vp_size.y
	var half := Vector2(camera.size * 0.5, camera.size * 0.5 / aspect)
	if camera.keep_aspect == Camera3D.KEEP_HEIGHT:
		half = Vector2(camera.size * 0.5 * aspect, camera.size * 0.5)
	# Point on the near plane, relative to the shifted frustum centre.
	var depth: float = maxf(-v.z, 1e-5)
	var near_point := Vector2(v.x, v.y) * camera.near / depth - camera.frustum_offset
	var ndc := near_point / half
	return Vector2((ndc.x * 0.5 + 0.5) * vp_size.x, (0.5 - ndc.y * 0.5) * vp_size.y)


## Top of a wizard's hat on screen (Vector2), or null.
static func head(arena: Arena, side: int) -> Variant:
	if arena == null or not arena.is_node_ready():
		return null
	var w: Wizard = arena.wizard(side)
	if w == null:
		return null
	return to_screen(arena, arena.get_camera(), w.global_transform * Vector3(0.0, HEAD_Y, 0.0))


## Screen rectangle covering a wizard's body (for "drag back to cancel"), or an
## empty rect.
static func body_rect(arena: Arena, side: int) -> Rect2:
	if arena == null or not arena.is_node_ready():
		return Rect2()
	var w: Wizard = arena.wizard(side)
	var camera: Camera3D = arena.get_camera()
	if w == null or camera == null:
		return Rect2()
	var out := Rect2()
	var first: bool = true
	for corner: Vector3 in [Vector3(-BODY_HALF_WIDTH, 0.0, 0.0), Vector3(BODY_HALF_WIDTH, 0.0, 0.0),
			Vector3(-BODY_HALF_WIDTH, BODY_HEIGHT, 0.0), Vector3(BODY_HALF_WIDTH, BODY_HEIGHT, 0.0)]:
		var p: Variant = to_screen(arena, camera, w.global_transform * corner)
		if p == null:
			continue
		if first:
			out = Rect2(p as Vector2, Vector2.ZERO)
			first = false
		else:
			out = out.expand(p as Vector2)
	return out
