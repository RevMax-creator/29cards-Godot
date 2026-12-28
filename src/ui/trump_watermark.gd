## TrumpWatermark — the faint mark in the centre of the four played cards.
##
## Shows "?" while the trump is hidden and the trump suit once it is revealed.
## The shapes are drawn as vectors (not font glyphs) so they are centred exactly
## on this control's origin on every device; phone fallback fonts and colour
## emoji fonts would otherwise shift or recolour the symbol. Each mark is merged
## into a single outline so its translucent colour stays even.
class_name TrumpWatermark
extends Control

## The open window between the four played cards is 98 x 138 px; every mark
## fits inside it with a small margin.
const HEIGHT: float = 108.0
const MAX_WIDTH: float = 80.0
const SHADOW_OFFSET: Vector2 = Vector2(0, 3)
const SHADOW_COLOR: Color = Color(0.0, 0.0, 0.0, 0.28)

## -1 = trump hidden ("?"), otherwise a CardDefs.Suit value.
var suit: int = -1
var mark_color: Color = Color(0.90, 0.97, 1.0, 0.40)
var _outlines: Array[PackedVector2Array] = []
var _shadow: Array[PackedVector2Array] = []

## What the mark currently shows, as text ("?" or the suit symbol).
var text: String:
	get:
		if suit >= 0 and CardDefs.SUIT_SYMBOLS.has(suit):
			return str(CardDefs.SUIT_SYMBOLS[suit])
		return "?"

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2.ZERO
	_outlines = _build_outlines()
	_shadow = _build_shadow()

func set_mark(new_suit: int, color: Color) -> void:
	suit = new_suit
	mark_color = color
	_outlines = _build_outlines()
	_shadow = _build_shadow()
	queue_redraw()

func _draw() -> void:
	for poly in _shadow:
		draw_colored_polygon(poly, SHADOW_COLOR)
	for poly in _outlines:
		draw_colored_polygon(poly, mark_color)

# ── Outline construction (centred on the origin) ─────────────────────────────

## The drop shadow only where the mark does not cover it, so the translucent
## mark never shows a darker band.
func _build_shadow() -> Array[PackedVector2Array]:
	var pieces: Array[PackedVector2Array] = []
	for poly in _outlines:
		pieces.append(_shift(poly, SHADOW_OFFSET))
	for cutter in _outlines:
		var next: Array[PackedVector2Array] = []
		for piece in pieces:
			for rest in Geometry2D.clip_polygons(piece, cutter):
				if not Geometry2D.is_polygon_clockwise(rest):
					next.append(rest)
		pieces = next
	return pieces

func _build_outlines() -> Array[PackedVector2Array]:
	var parts: Array[PackedVector2Array] = []
	match suit:
		CardDefs.Suit.DIAMONDS:
			parts.append(_diamond())
		CardDefs.Suit.HEARTS:
			parts.append(_heart(false, HEIGHT))
		CardDefs.Suit.SPADES:
			var body_h: float = HEIGHT * 0.80
			parts.append(_shift(_heart(true, body_h), Vector2(0, -HEIGHT * 0.5 + body_h * 0.5)))
			parts.append(_stem(0.62))
		CardDefs.Suit.CLUBS:
			var r: float = HEIGHT * 0.215
			var top: float = -HEIGHT * 0.5
			var c_top := Vector2(0, top + r)
			var c_left := Vector2(-r * 1.08, top + r * 2.55)
			var c_right := Vector2(r * 1.08, top + r * 2.55)
			for c in [c_top, c_left, c_right]:
				parts.append(_circle(c, r))
			parts.append(PackedVector2Array([c_top, c_right, (c_left + c_right) * 0.5 + Vector2(0, r * 0.4), c_left]))
			parts.append(_stem())
		_:
			parts = _question()
	return _fit_width(_merge(parts))

func _diamond() -> PackedVector2Array:
	var h: float = HEIGHT * 0.5
	var w: float = HEIGHT * 0.36
	return PackedVector2Array([Vector2(0, -h), Vector2(w, 0), Vector2(0, h), Vector2(-w, 0)])

## Classic heart curve with its bounding box centred on the origin. Inverted,
## it becomes the top of a spade.
func _heart(inverted: bool, height: float) -> PackedVector2Array:
	var raw := PackedVector2Array()
	var steps: int = 72
	for i in range(steps):
		var t: float = TAU * float(i) / float(steps)
		var x: float = 16.0 * pow(sin(t), 3)
		var y: float = -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
		raw.append(Vector2(x, -y if inverted else y))
	if inverted:
		raw.reverse()   # mirroring flips the winding; keep all parts the same way round
	return _fit_height(raw, height)

## Flared stem; `reach` is how far up from the bottom it starts (it must
## overlap the body so the two merge into one outline).
func _stem(reach: float = 0.38) -> PackedVector2Array:
	var bottom: float = HEIGHT * 0.5
	return PackedVector2Array([
		Vector2(-HEIGHT * 0.05, bottom - HEIGHT * reach),
		Vector2(HEIGHT * 0.05, bottom - HEIGHT * reach),
		Vector2(HEIGHT * 0.20, bottom),
		Vector2(-HEIGHT * 0.20, bottom),
	])

func _question() -> Array[PackedVector2Array]:
	var w: float = HEIGHT * 0.13          # stroke width
	var r: float = HEIGHT * 0.21          # hook radius
	var dot_r: float = HEIGHT * 0.085
	var stem_end: float = r + HEIGHT * 0.16
	var dot_y: float = stem_end + HEIGHT * 0.17
	var stroke := PackedVector2Array()
	for i in range(31):
		var a: float = deg_to_rad(200.0 + 200.0 * float(i) / 30.0)
		stroke.append(Vector2(cos(a), sin(a)) * r)
	stroke.append(Vector2(0, r + HEIGHT * 0.05))
	stroke.append(Vector2(0, stem_end))
	var parts: Array[PackedVector2Array] = []
	for poly in Geometry2D.offset_polyline(stroke, w * 0.5, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND):
		parts.append(poly)
	parts.append(_circle(Vector2(0, dot_y), dot_r))
	# Centre the ink (hook top to dot bottom) vertically.
	var ink_top: float = -r - w * 0.5
	var ink_bottom: float = dot_y + dot_r
	var shift := Vector2(0, -(ink_top + ink_bottom) * 0.5)
	var out: Array[PackedVector2Array] = []
	for p in parts:
		out.append(_shift(p, shift))
	return out

# ── Helpers ──────────────────────────────────────────────────────────────────

func _circle(center: Vector2, radius: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(40):
		var a: float = TAU * float(i) / 40.0
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	return pts

## Unions overlapping parts so no area is painted twice.
func _merge(parts: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	for part in parts:
		var current: PackedVector2Array = part
		var keep: Array[PackedVector2Array] = []
		for existing in result:
			var merged: Array = Geometry2D.merge_polygons(current, existing)
			if merged.size() == 1:
				current = merged[0]
			else:
				keep.append(existing)
		keep.append(current)
		result = keep
	return result

func _shift(points: PackedVector2Array, by: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in points:
		out.append(p + by)
	return out

func _fit_height(points: PackedVector2Array, height: float) -> PackedVector2Array:
	var bounds := _bounds([points])
	var s: float = height / maxf(bounds.size.y, 0.001)
	var mid: Vector2 = bounds.get_center()
	var out := PackedVector2Array()
	for p in points:
		out.append((p - mid) * s)
	return out

## Scales the whole mark down to MAX_WIDTH if needed and centres its bounds.
func _fit_width(polys: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var bounds := _bounds(polys)
	var s: float = minf(1.0, MAX_WIDTH / maxf(bounds.size.x, 0.001))
	var mid: Vector2 = bounds.get_center()
	var out: Array[PackedVector2Array] = []
	for poly in polys:
		var scaled := PackedVector2Array()
		for p in poly:
			scaled.append((p - mid) * s)
		out.append(scaled)
	return out

func _bounds(polys: Array) -> Rect2:
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	for poly in polys:
		for p in poly:
			min_p = min_p.min(p)
			max_p = max_p.max(p)
	return Rect2(min_p, max_p - min_p)
