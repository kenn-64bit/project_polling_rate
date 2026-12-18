class_name ClothPanel
extends Container
## Reusable cloth banner panel (GUI spec v2): a wooden pole with gold knobs,
## brown cloth with tabs over the pole and a dashed stitch border. Its child
## controls are laid out (stacked, full width) inside the stitching.
## docked: hangs at the bottom edge with no bottom border, plus `bottom_inset`
## for the safe area. Set `u` (pixels per point) for scale.

var u: float = 1.0:
	set(value):
		u = value
		update_minimum_size()
		queue_sort()
		queue_redraw()
var docked: bool = false:
	set(value):
		docked = value
		update_minimum_size()
		queue_sort()
		queue_redraw()
var bottom_inset: float = 0.0:
	set(value):
		bottom_inset = value
		update_minimum_size()
		queue_sort()
		queue_redraw()


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _content_rect() -> Rect2:
	var chrome: Vector2 = UiKit.cloth_chrome(u, docked, bottom_inset)
	var side: float = (HudTheme.CLOTH_INSET + 6.0) * u + HudTheme.BANNER_PAD.w * u
	return Rect2(Vector2(side, chrome.x), Vector2(maxf(size.x - side * 2.0, 0.0), maxf(size.y - chrome.x - chrome.y, 0.0)))


func _get_minimum_size() -> Vector2:
	var chrome: Vector2 = UiKit.cloth_chrome(u, docked, bottom_inset)
	var h: float = 0.0
	var w: float = 0.0
	for child: Node in get_children():
		var c := child as Control
		if c and c.visible and not c.top_level:
			var m: Vector2 = c.get_combined_minimum_size()
			h = maxf(h, m.y)
			w = maxf(w, m.x)
	var side: float = (HudTheme.CLOTH_INSET + 6.0) * u + HudTheme.BANNER_PAD.w * u
	return Vector2(w + side * 2.0, h + chrome.x + chrome.y)


func _notification(what: int) -> void:
	if what == NOTIFICATION_SORT_CHILDREN:
		var r: Rect2 = _content_rect()
		for child: Node in get_children():
			var c := child as Control
			if c and not c.top_level:
				fit_child_in_rect(c, r)


func _draw() -> void:
	UiKit.draw_cloth(self, size, u, docked, bottom_inset)
