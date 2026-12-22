extends CanvasLayer
## Autoload "ScrollTransition" — full-screen parchment page transition.
## 1:1 with nav()/drawScroll() in reference/prototype.html:
##   unroll top→down 720 ms (ease-in-out cubic) → switch page while covered → wax seal stamps (340 ms)
##   → hold 520 ms → roll back up bottom→top 720 ms (ease-out cubic).
## Paper, roll and seal are drawn in a LOW-RES SubViewport (same resolution as the 3D view, 16-level colour +
## Bayer dither). The page name is crisp text above it so it stays readable at any graphics setting.
##
## Usage:  ScrollTransition.play("The Duel", func(): get_tree().change_scene_to_file(...))

const UNROLL_MS := 720.0
const HOLD_MS := 520.0
const ROLLUP_MS := 720.0
const STAMP_MS := 340.0
## A transition older than this is stuck (a freed tween, a failed scene load): released by force.
const WATCHDOG_MS := 25000
const BAY := [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
const PAPER_PATH := "res://ps1/scroll/paper_720x1600.png"
const SEAL_PATH := "res://ps1/scroll/wax_seal_512.png"
const FONT_PATH := "res://ps1/fonts/fredoka-latin-700-normal.woff2"

## Emitted when the paper has rolled back up (the new page is fully visible).
signal revealed

var busy := false
var _dirty := true  # paper / sizes need rebuilding (built lazily on the next play: audit #3)
var _p := 0.0
var _stamp_ms := -1.0
var _W := 1
var _H := 1
var _u := 1.0  # prototype "u" in low-res pixels
var _rh := 8

var _root: Control
var _vp: SubViewport
var _present: TextureRect
var _clip: Control
var _paper: TextureRect
var _seal: TextureRect
var _seal_shadow: TextureRect
var _dark: Array[ColorRect] = []
var _roll: ColorRect
var _shade: Array[ColorRect] = []
var _label_clip: Control
var _label: Label


func _ready() -> void:
	layer = 100
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP  # swallow taps while animating
	add_child(_root)
	_vp = SubViewport.new()
	_vp.transparent_bg = true
	_vp.disable_3d = true
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED  # only while playing (audit #3)
	_root.add_child(_vp)
	_present = TextureRect.new()
	_present.texture = _vp.get_texture()
	_present.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_present.stretch_mode = TextureRect.STRETCH_SCALE
	_present.set_anchors_preset(Control.PRESET_FULL_RECT)
	_present.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_present)
	_clip = Control.new()
	_clip.clip_contents = true
	_vp.add_child(_clip)
	_paper = TextureRect.new()
	_clip.add_child(_paper)
	for i in 3:
		var d := ColorRect.new()
		d.color = Color(110 / 255.0, 65 / 255.0, 25 / 255.0, 0.07 * (i + 1))
		_clip.add_child(d)
		_dark.append(d)
	_seal_shadow = TextureRect.new()
	_seal = TextureRect.new()
	_clip.add_child(_seal_shadow)
	_clip.add_child(_seal)
	_roll = ColorRect.new()
	var sm := ShaderMaterial.new()
	sm.shader = load("res://ps1/shaders/scroll_roll.gdshader")
	_roll.material = sm
	_vp.add_child(_roll)
	for i in 3:
		var s := ColorRect.new()
		s.color = Color(0, 0, 0, 0.3 - i * 0.09)
		_vp.add_child(s)
		_shade.append(s)
	_label_clip = Control.new()
	_label_clip.clip_contents = true
	_label_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_label_clip)
	_label = Label.new()
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_override("font", load(FONT_PATH))
	_label.add_theme_color_override("font_color", Color("#5a3216"))
	_label.add_theme_color_override("font_shadow_color", Color(0.965, 0.902, 0.769, 0.67))
	_label.add_theme_constant_override("shadow_offset_y", 1)
	_label.add_theme_constant_override("shadow_offset_x", 0)
	_label_clip.add_child(_label)
	visible = false
	get_viewport().size_changed.connect(_mark_dirty)
	PS1Settings.changed.connect(_mark_dirty)


func _mark_dirty() -> void:
	_dirty = true


## Page change under the scroll: swaps to `path` while the paper covers the screen.
## `force` (network-driven swaps such as the LAN DUEL_START): if a transition is already running,
## the swap is queued (latest wins) and plays right after it instead of being dropped.
## An unknown path is refused up front, so a typo can never leave the screen covered.
func go(path: String, title: String, force := false) -> void:
	if not ResourceLoader.exists(path):
		push_warning("ScrollTransition: scene %s does not exist" % path)
		return
	_request(
		title,
		func() -> void:
			var err: Error = get_tree().change_scene_to_file(path)
			if err != OK:
				push_warning("ScrollTransition: change_scene_to_file(%s) failed (%d)" % [path, err]),
		force
	)


## Plays the page transition and reloads the current scene while covered (rematch, restart),
## so a restart looks like every other page change instead of a hard cut.
func reload(title: String, force := false) -> void:
	_request(
		title,
		func() -> void:
			var err: Error = get_tree().reload_current_scene()
			if err != OK:
				push_warning("ScrollTransition: reload_current_scene failed (%d)" % err),
		force
	)


## Battle page title: the arena map's name (prototype nav(): MAPS[MAP][0]).
func duel_title() -> String:
	return PS1Settings.map_name(PS1Settings.current_arena())


## Plays the transition with `on_covered` run while the paper covers the screen.
func play(title: String, on_covered: Callable) -> void:
	_request(title, on_covered, false)


## Latest forced request while busy; plays when the running transition has revealed.
var _queued: Dictionary = {}
## Bumped by every start and by cancel(): an old coroutine that wakes up sees a different
## generation and quits without touching the state.
var _gen := 0
var _started_ms := 0


func _request(title: String, on_covered: Callable, force: bool) -> void:
	if busy:
		if force:
			_queued = {"title": title, "covered": on_covered}
		return  # a normal tap while a page is turning is swallowed (the paper blocks input anyway)
	_play(title, on_covered)


## Releases everything at once: the paper is hidden and busy is false again. Used by the
## watchdog and when a scene change makes the running coroutine meaningless.
func cancel() -> void:
	_gen += 1
	_queued = {}
	busy = false
	_stamp_ms = -1.0
	visible = false
	if _vp:
		_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED


func _alive(gen: int) -> bool:
	return gen == _gen and is_inside_tree()


func _play(title: String, on_covered: Callable) -> void:
	busy = true
	_gen += 1
	var gen := _gen
	_started_ms = Time.get_ticks_msec()
	if _dirty:
		_dirty = false
		_rebuild()
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_label.text = title
	_label.modulate.a = 0.0
	_stamp_ms = -1.0
	_set_p(0.0)
	visible = true
	var reduced := false  # wire to an accessibility setting if the game has one (prototype: prefers-reduced-motion)
	var tw := create_tween()
	tw.tween_method(_set_p, 0.0, 1.0, (120.0 if reduced else UNROLL_MS) / 1000.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	await tw.finished
	if not _alive(gen):
		return
	if on_covered.is_valid():
		on_covered.call()
	# The new page's first frames can be long (scene load, first-use shader compiles: >1 s
	# measured on desktop). The prototype's swap is instant, so start the stamp once frames are
	# steady again and count the hold in capped frame time; otherwise one hitch eats the hold.
	var waited := 0
	await get_tree().process_frame
	if not _alive(gen):
		return
	while get_process_delta_time() > 0.1 and waited < 3000:
		var t := Time.get_ticks_msec()
		await get_tree().process_frame
		if not _alive(gen):
			return
		waited += Time.get_ticks_msec() - t
	_stamp_ms = Time.get_ticks_msec() - (400.0 if reduced else 0.0)
	var held := 0.0
	while held < (60.0 if reduced else HOLD_MS) / 1000.0:
		await get_tree().process_frame
		if not _alive(gen):
			return
		held += minf(get_process_delta_time(), 0.05)
	tw = create_tween()
	tw.tween_method(_set_p, 1.0, 0.0, (120.0 if reduced else ROLLUP_MS) / 1000.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await tw.finished
	if not _alive(gen):
		return
	visible = false
	_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_stamp_ms = -1.0
	busy = false
	if not _queued.is_empty():
		var next: Dictionary = _queued
		_queued = {}
		_play(String(next["title"]), next["covered"])
		return
	revealed.emit()


func _set_p(v: float) -> void:
	_p = v
	_layout()


func _process(_dt: float) -> void:
	if busy and Time.get_ticks_msec() - _started_ms > WATCHDOG_MS:
		push_warning("ScrollTransition: watchdog released a stuck transition")
		cancel()
		revealed.emit()
		return
	if visible:
		_layout()


func _layout() -> void:
	var cy := int(round(_p * _H))
	_clip.position = Vector2.ZERO
	_clip.size = Vector2(_W, cy)
	for i in 3:
		_dark[i].position = Vector2(0, cy - round(_rh * (1.6 - i * 0.45)))
		_dark[i].size = Vector2(_W, round(_rh * 0.45))
	# seal stamp: scale 1.5→0.94→1, rotation -6°→1°→0°, fade in over the first 35 %
	var show_seal := _stamp_ms >= 0.0
	_seal.visible = show_seal
	_seal_shadow.visible = show_seal
	if show_seal:
		var t := clampf((Time.get_ticks_msec() - _stamp_ms) / STAMP_MS, 0.0, 1.0)
		var sc := lerpf(1.5, 0.94, t / 0.6) if t < 0.6 else lerpf(0.94, 1.0, (t - 0.6) / 0.4)
		var rot := lerpf(-6.0, 1.0, t / 0.6) if t < 0.6 else lerpf(1.0, 0.0, (t - 0.6) / 0.4)
		var n := _seal.size.x
		var c := Vector2(round(_W / 2.0), round(_H * 0.45))
		for spr: TextureRect in [_seal_shadow, _seal]:
			spr.pivot_offset = Vector2(n, n) / 2.0
			spr.scale = Vector2(sc, sc)
			spr.rotation = deg_to_rad(rot)
			spr.modulate.a = minf(1.0, t / 0.35)
		_seal.position = c - Vector2(n, n) / 2.0
		_seal_shadow.position = _seal.position + Vector2(round(_u * 0.6), round(_u * 1.6))
		_label.modulate.a = move_toward(_label.modulate.a, 1.0 if Time.get_ticks_msec() - _stamp_ms > 170.0 else 0.0, get_process_delta_time() / 0.2)
	# paper roll: thins as it unrolls; centre rides the paper's edge
	var h := maxi(3, int(round(_rh * (1.0 - 0.45 * _p))))
	var top := cy - int(round(h / 2.0))
	_roll.position = Vector2(0, top)
	_roll.size = Vector2(_W, h)
	for i in 3:
		_shade[i].position = Vector2(0, top + h + round(i * _u * 1.1))
		_shade[i].size = Vector2(_W, round(_u * 1.1))
	# crisp title, clipped to the unrolled paper (in screen pixels)
	var screen := _root.size
	_label_clip.position = Vector2.ZERO
	_label_clip.size = Vector2(screen.x, _p * screen.y)


func _rebuild() -> void:
	var screen := get_viewport().get_visible_rect().size
	if screen.x <= 0.0:
		return
	var k := float(PS1Settings.low_res_short_side()) / minf(screen.x, screen.y)
	_W = int(round(screen.x * k))
	_H = int(round(screen.y * k))
	_vp.size = Vector2i(_W, _H)
	_u = minf(screen.x * 0.01, screen.y * 0.0045) * k
	_rh = maxi(8, int(round(16.0 * _u)))
	# paper: cover-crop the 720x1600 export to the screen aspect, downsample, crush
	var img: Image = (load(PAPER_PATH) as Texture2D).get_image()
	img.convert(Image.FORMAT_RGBA8)
	var aspect := float(_W) / float(_H)
	var cw := img.get_width()
	var ch := int(round(cw / aspect))
	if ch > img.get_height():
		ch = img.get_height()
		cw = int(round(ch * aspect))
	img = img.get_region(Rect2i((img.get_width() - cw) / 2, (img.get_height() - ch) / 2, cw, ch))
	img.resize(_W, _H, Image.INTERPOLATE_LANCZOS)
	_crush(img, false)
	_paper.texture = ImageTexture.create_from_image(img)
	_paper.size = Vector2(_W, _H)
	# seal sprite + silhouette shadow
	var n := int(round(44.0 * _u))
	var s_img: Image = (load(SEAL_PATH) as Texture2D).get_image()
	s_img.convert(Image.FORMAT_RGBA8)
	s_img.resize(n, n, Image.INTERPOLATE_LANCZOS)
	_crush(s_img, true)
	var shadow := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			if s_img.get_pixel(x, y).a > 0.5:
				shadow.set_pixel(x, y, Color(60 / 255.0, 25 / 255.0, 10 / 255.0, 0.45))
	_seal.texture = ImageTexture.create_from_image(s_img)
	_seal_shadow.texture = ImageTexture.create_from_image(shadow)
	_seal.size = Vector2(n, n)
	_seal_shadow.size = Vector2(n, n)
	(_roll.material as ShaderMaterial).set_shader_parameter("quantize", 1.0)
	# crisp label metrics use CSS-style units in screen pixels
	var U := minf(screen.x * 0.01, screen.y * 0.0045)
	_label.add_theme_font_size_override("font_size", int(round(5.6 * U)))
	_label.position = Vector2(0, screen.y * 0.45 + 27.0 * U)
	_label.size = Vector2(screen.x, 8.0 * U)
	_layout()


## 16 levels per channel + 4x4 ordered dither (prototype crush()).
static func _crush(img: Image, alpha_cut: bool) -> void:
	var st := 255.0 / 15.0
	for y in img.get_height():
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			var dt := (float(BAY[(x & 3) + ((y & 3) << 2)]) / 16.0 - 0.47) * st
			var r := clampf(round((c.r * 255.0 + dt) / st) * st, 0.0, 255.0) / 255.0
			var g := clampf(round((c.g * 255.0 + dt) / st) * st, 0.0, 255.0) / 255.0
			var b := clampf(round((c.b * 255.0 + dt) / st) * st, 0.0, 255.0) / 255.0
			var a := (1.0 if c.a > 0.5 else 0.0) if alpha_cut else c.a
			img.set_pixel(x, y, Color(r, g, b, a))
