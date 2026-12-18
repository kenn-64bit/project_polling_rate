class_name CnnRecognizer
extends RefCounted
## Offline rune classifier: a tiny 1D CNN trained in ml_training/ and run here
## in pure GDScript. Pure (no scene tree), so it is headless-testable.
##
## preprocess() mirrors ml_training/common.py exactly (tests/test_cnn_parity.gd
## checks both it and the forward pass against Python):
## 1. the strokes, in drawing order, resampled to N points evenly spaced along
##    the path (no points in the gaps between strokes), with a pen-up flag on
##    the point nearest each stroke's end;
## 2. centred on their bounding box and divided by its longer side (the aspect
##    ratio is kept);
## 3. 5 channels per point: x, y, dx, dy (x delta_scale), pen_up.
## The model file (JSON) holds the classes, N, the softmax temperature, the
## suggested gates and the layers (conv / pool_avg_max / dense) as flat floats.
##
## Speed: GDScript pays per operation, not per multiply. Activations are kept
## as 4-channel Vector4 blocks (PackedVector4Array, zero-padded on both ends so
## there are no bounds checks) and each conv tap's weights as 4x4 Projection
## matrices, so one native Projection * Vector4 does 16 multiply-adds. The
## ~44k multiply-adds of a glyph take about 3k GDScript operations.

const DEFAULT_MODEL_PATH: String = "res://assets/models/rune_cnn.json"

## Parsed models, shared by every recognizer (path -> _Model).
static var _cache: Dictionary = {}

var model_path: String
var _model: _Model


class _Layer extends RefCounted:
	var type: String
	var cin: int
	var cout: int
	var k: int
	var stride: int
	var pad: int
	var w: PackedFloat32Array
	var b: PackedFloat32Array
	## Conv only: input / output channel blocks of 4, the weights as one 4x4
	## matrix per (out block, in block, tap) and the biases per out block.
	var in_blocks: int
	var out_blocks: int
	var mats: Array[Projection] = []
	var bias4: PackedVector4Array


class _Model extends RefCounted:
	var classes: Array[StringName] = []
	var n: int = 32
	var channels: int = 5
	var delta_scale: float = 8.0
	var temperature: float = 1.0
	var gates: Dictionary = {}
	var layers: Array[_Layer] = []


func _init(path: String = DEFAULT_MODEL_PATH) -> void:
	model_path = path
	_model = _load(path)


func is_loaded() -> bool:
	return _model != null


## Points per resampled glyph (the model's N).
func points() -> int:
	return _model.n if _model else 0


func classes() -> Array[StringName]:
	var none: Array[StringName] = []
	return _model.classes if _model else none


## A gate from the model file (min_confidence, margin, early_confidence,
## early_margin), or `fallback`.
func gate(gate_name: String, fallback: float) -> float:
	return float(_model.gates.get(gate_name, fallback)) if _model else fallback


## Class probabilities for a glyph (same order as classes()), or empty if the
## glyph has no length or no model is loaded.
func predict(strokes: Array[PackedVector2Array]) -> PackedFloat32Array:
	if _model == null:
		return PackedFloat32Array()
	var x: PackedFloat32Array = preprocess(strokes, _model.n, _model.delta_scale)
	if x.is_empty():
		return x
	return forward(x)


## Probabilities for a preprocessed input ([channels][n], channel-major).
func forward(x: PackedFloat32Array) -> PackedFloat32Array:
	var length: int = _model.n
	var h: PackedVector4Array = _to_blocks(x, _model.channels, length)
	var pooled := PackedFloat32Array()
	for layer: _Layer in _model.layers:
		match layer.type:
			"conv":
				h = _conv_relu(layer, h, length)
				length = (length + 2 * layer.pad - layer.k) / layer.stride + 1
			"pool_avg_max":
				pooled = _pool_avg_max(h, h.size() / (length + 2), length)
			"dense":
				pooled = _dense(layer, pooled)
	return _softmax(pooled, _model.temperature)


# --- Preprocessing -----------------------------------------------------------------

## [5 * n] floats (channel-major: x, y, dx, dy, pen_up), or empty.
static func preprocess(strokes: Array[PackedVector2Array], n: int = 32, delta_scale: float = 8.0) -> PackedFloat32Array:
	var points := PackedVector2Array()
	var pen := PackedFloat32Array()
	if not _resample_with_pen(strokes, n, points, pen):
		return PackedFloat32Array()
	var lo: Vector2 = points[0]
	var hi: Vector2 = points[0]
	for p: Vector2 in points:
		lo = lo.min(p)
		hi = hi.max(p)
	var center: Vector2 = (lo + hi) * 0.5
	var scale: float = maxf(hi.x - lo.x, hi.y - lo.y)
	if scale <= 0.0:
		scale = 1.0
	var out := PackedFloat32Array()
	out.resize(5 * n)
	var px: float = 0.0
	var py: float = 0.0
	for i: int in n:
		var x: float = (float(points[i].x) - center.x) / scale
		var y: float = (float(points[i].y) - center.y) / scale
		out[i] = x
		out[n + i] = y
		if i > 0:
			out[2 * n + i] = (x - px) * delta_scale
			out[3 * n + i] = (y - py) * delta_scale
		out[4 * n + i] = pen[i]
		px = x
		py = y
	return out


## Mirrors common.resample_with_pen(). Fills `points` and `pen`; false if the
## glyph has no length.
static func _resample_with_pen(strokes: Array[PackedVector2Array], n: int, points: PackedVector2Array, pen: PackedFloat32Array) -> bool:
	# Segments in drawing order: start arc length, a, b, length.
	var seg_start := PackedFloat64Array()
	var seg_a := PackedVector2Array()
	var seg_b := PackedVector2Array()
	var seg_len := PackedFloat64Array()
	var stroke_ends := PackedFloat64Array()
	var acc: float = 0.0
	for s: PackedVector2Array in strokes:
		if s.is_empty():
			continue
		for i: int in range(1, s.size()):
			var d: float = s[i - 1].distance_to(s[i])
			if d > 0.0:
				seg_start.append(acc)
				seg_a.append(s[i - 1])
				seg_b.append(s[i])
				seg_len.append(d)
				acc += d
		stroke_ends.append(acc)
	var total: float = acc
	if seg_len.is_empty() or total <= 0.0:
		return false
	var interval: float = total / float(n - 1)
	points.resize(n)
	var k: int = 0
	var last: int = seg_len.size() - 1
	for j: int in n:
		var target: float = minf(float(j) * interval, total)
		while k < last and seg_start[k] + seg_len[k] < target:
			k += 1
		var t: float = clampf((target - seg_start[k]) / seg_len[k], 0.0, 1.0)
		points[j] = seg_a[k].lerp(seg_b[k], t)
	pen.resize(n)
	pen.fill(0.0)
	for end: float in stroke_ends:
		pen[mini(n - 1, int(floor(end / interval + 0.5)))] = 1.0
	return true


# --- Layers -------------------------------------------------------------------------
# Activation layout: block b (channels 4b..4b+3) of a length-L signal sits at
# [b * (L + 2) + 1 + t]; the slots at t = -1 and t = L stay zero (padding 1).

## [channels][length] floats -> padded Vector4 blocks.
static func _to_blocks(x: PackedFloat32Array, channels: int, length: int) -> PackedVector4Array:
	var blocks: int = (channels + 3) / 4
	var stride: int = length + 2
	var out := PackedVector4Array()
	out.resize(blocks * stride)
	for b: int in blocks:
		for t: int in length:
			var v := Vector4.ZERO
			for c: int in 4:
				var ch: int = b * 4 + c
				if ch < channels:
					v[c] = x[ch * length + t]
			out[b * stride + 1 + t] = v
	return out


## Conv1d (padding 1) + ReLU on padded Vector4 blocks.
static func _conv_relu(layer: _Layer, h: PackedVector4Array, length: int) -> PackedVector4Array:
	var k: int = layer.k
	var s: int = layer.stride
	var in_stride: int = length + 2
	var out_len: int = (length + 2 * layer.pad - k) / s + 1
	var out_stride: int = out_len + 2
	var out := PackedVector4Array()
	out.resize(layer.out_blocks * out_stride)
	var mats: Array[Projection] = layer.mats
	var in_blocks: int = layer.in_blocks
	# Padded input index of tap 0 for output t: t*s + 1 - pad (pad = 1 here).
	var shift: int = 1 - layer.pad
	for ob: int in layer.out_blocks:
		var bias: Vector4 = layer.bias4[ob]
		var m_ob: int = ob * in_blocks * k
		for t: int in out_len:
			var acc: Vector4 = bias
			var tap0: int = t * s + shift
			for ib: int in in_blocks:
				var base: int = ib * in_stride + tap0
				var m: int = m_ob + ib * k
				for kk: int in k:
					acc += mats[m + kk] * h[base + kk]
			out[ob * out_stride + 1 + t] = acc.max(Vector4.ZERO)
	return out


## Global average then global max per channel: blocks -> [2 * 4 * blocks].
static func _pool_avg_max(h: PackedVector4Array, blocks: int, length: int) -> PackedFloat32Array:
	var channels: int = blocks * 4
	var out := PackedFloat32Array()
	out.resize(channels * 2)
	var stride: int = length + 2
	for b: int in blocks:
		var total := Vector4.ZERO
		var best := Vector4(-INF, -INF, -INF, -INF)
		for t: int in length:
			var v: Vector4 = h[b * stride + 1 + t]
			total += v
			best = best.max(v)
		total /= float(length)
		for c: int in 4:
			out[b * 4 + c] = total[c]
			out[channels + b * 4 + c] = best[c]
	return out


## Packs a conv layer's weights into 4x4 matrices (input channels padded with
## zeros to a multiple of 4). Projection columns are input channels, rows are
## output channels: (M * v)[o] = sum_i w[o][i] * v[i].
static func _pack_conv(layer: _Layer) -> void:
	layer.in_blocks = (layer.cin + 3) / 4
	layer.out_blocks = layer.cout / 4
	layer.mats.clear()
	for ob: int in layer.out_blocks:
		for ib: int in layer.in_blocks:
			for kk: int in layer.k:
				var cols: Array[Vector4] = []
				for c: int in 4:
					var i: int = ib * 4 + c
					var col := Vector4.ZERO
					if i < layer.cin:
						for r: int in 4:
							var o: int = ob * 4 + r
							col[r] = layer.w[(o * layer.cin + i) * layer.k + kk]
					cols.append(col)
				layer.mats.append(Projection(cols[0], cols[1], cols[2], cols[3]))
	layer.bias4 = PackedVector4Array()
	for ob: int in layer.out_blocks:
		layer.bias4.append(Vector4(layer.b[ob * 4], layer.b[ob * 4 + 1], layer.b[ob * 4 + 2], layer.b[ob * 4 + 3]))


static func _dense(layer: _Layer, h: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(layer.cout)
	for o: int in layer.cout:
		var acc: float = layer.b[o]
		var row: int = o * layer.cin
		for i: int in layer.cin:
			acc += layer.w[row + i] * h[i]
		out[o] = acc
	return out


static func _softmax(logits: PackedFloat32Array, temperature: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(logits.size())
	var top: float = -INF
	for v: float in logits:
		top = maxf(top, v / temperature)
	var total: float = 0.0
	for i: int in logits.size():
		var e: float = exp(logits[i] / temperature - top)
		out[i] = e
		total += e
	for i: int in out.size():
		out[i] /= total
	return out


# --- Loading ------------------------------------------------------------------------

static func _load(path: String) -> _Model:
	if _cache.has(path):
		return _cache[path]
	if not FileAccess.file_exists(path):
		push_warning("CnnRecognizer: no model at %s" % path)
		return null
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		push_error("CnnRecognizer: unreadable model %s" % path)
		return null
	var d: Dictionary = parsed
	var m := _Model.new()
	for c: Variant in d.get("classes", []):
		m.classes.append(StringName(str(c)))
	m.n = int(d.get("n", 32))
	m.channels = int(d.get("channels", 5))
	m.delta_scale = float(d.get("delta_scale", 8.0))
	m.temperature = maxf(float(d.get("temperature", 1.0)), 1e-3)
	var gates: Variant = d.get("gates", {})
	m.gates = gates if gates is Dictionary else {}
	for entry: Variant in d.get("layers", []):
		var ld: Dictionary = entry
		var layer := _Layer.new()
		layer.type = str(ld.get("type", ""))
		layer.cin = int(ld.get("in", 0))
		layer.cout = int(ld.get("out", 0))
		layer.k = int(ld.get("k", 1))
		layer.stride = int(ld.get("stride", 1))
		layer.pad = int(ld.get("pad", 0))
		layer.w = PackedFloat32Array(ld.get("w", []) as Array)
		layer.b = PackedFloat32Array(ld.get("b", []) as Array)
		if layer.type == "conv":
			if layer.cout % 4 != 0 or layer.pad != 1:
				push_error("CnnRecognizer: conv layers need out channels in 4s and padding 1 (%s)" % path)
				return null
			_pack_conv(layer)
		m.layers.append(layer)
	_cache[path] = m
	return m
