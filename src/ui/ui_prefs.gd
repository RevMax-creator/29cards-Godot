class_name UiPrefs
extends RefCounted
## Display preferences shared by the menu shell and the table screen.
##
## avoid_cutout: keep text and buttons clear of camera punch-holes / notches.
##   Only content that would really be covered is moved, so phones without a
##   cutout, or with a small notch over empty space, keep the full screen.
## control_size: 0 = Standard, 1 = Large, 2 = Extra Large. Scales the bidding
##   panel, in-game action panels and result dialogs for easier reading.

const SETTINGS_PATH := "user://29card_settings.cfg"
const SECTION := "display"

const CONTROL_SIZE_NAMES: Array[String] = ["Standard", "Large", "Extra Large"]

static var avoid_cutout: bool = true
static var control_size: int = 0
static var _loaded: bool = false

## Test hook: when non-empty, used instead of the device's cutout rectangles
## (Rect2 values in viewport units).
static var debug_cutouts_override: Array = []


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) == OK:
		avoid_cutout = bool(config.get_value(SECTION, "avoid_cutout", true))
		control_size = clampi(int(config.get_value(SECTION, "control_size", 0)), 0, 2)


## Writes the display section into an already-populated ConfigFile.
static func write_to(config: ConfigFile) -> void:
	config.set_value(SECTION, "avoid_cutout", avoid_cutout)
	config.set_value(SECTION, "control_size", control_size)


static func reset() -> void:
	avoid_cutout = true
	control_size = 0


## Multiplier for elder-friendly sizing of panels and dialogs.
static func control_scale() -> float:
	ensure_loaded()
	match control_size:
		1:
			return 1.25
		2:
			return 1.5
	return 1.0


## Camera cutout (notch / punch-hole) bounding boxes in canvas (viewport)
## units. Empty when the option is off, on desktop, or when the phone has none.
static func get_cutout_rects(viewport: Viewport) -> Array[Rect2]:
	ensure_loaded()
	var rects: Array[Rect2] = []
	if not avoid_cutout or viewport == null:
		return rects
	if not debug_cutouts_override.is_empty():
		rects.assign(debug_cutouts_override)
		return rects
	if not OS.has_feature("mobile"):
		return rects
	var win_size := Vector2(DisplayServer.window_get_size())
	if win_size.x <= 0.0 or win_size.y <= 0.0:
		return rects
	var vis := viewport.get_visible_rect().size
	var k := Vector2(vis.x / win_size.x, vis.y / win_size.y)
	for r in DisplayServer.get_display_cutouts():
		var rr: Rect2 = r
		if rr.size.x <= 0.0 or rr.size.y <= 0.0:
			continue
		# Ignore absurd reports (e.g. while the window is resizing).
		if rr.size.x * k.x > vis.x * 0.6 or rr.size.y * k.y > vis.y * 0.2:
			continue
		rects.append(Rect2(rr.position * k, rr.size * k))
	return rects


## How far content must move down (top) or up (bottom) so that none of the
## given controls sits under a cutout. Only controls that would actually be
## covered count, so a small centred waterdrop notch above an empty part of the
## screen reserves no space, while a corner punch-hole over the back button
## moves the content clear of it.
## `current` is the push already applied; positions are measured without it.
static func cutout_push(controls: Array[Control], rects: Array[Rect2], current: Dictionary, pad: float = 10.0) -> Dictionary:
	var push := {"top": 0.0, "bottom": 0.0}
	if rects.is_empty():
		return push
	var cur_top: float = float(current.get("top", 0.0))
	var cur_bottom: float = float(current.get("bottom", 0.0))
	for c in controls:
		if not is_instance_valid(c) or not c.is_visible_in_tree():
			continue
		var g: Rect2 = c.get_global_rect()
		if g.size.x <= 0.0 or g.size.y <= 0.0:
			continue
		for cut in rects:
			if g.position.x >= cut.end.x + pad or g.end.x <= cut.position.x - pad:
				continue
			var vis_h: float = c.get_viewport_rect().size.y
			if cut.position.y <= vis_h * 0.5:
				var natural_top: float = g.position.y - cur_top
				push["top"] = maxf(float(push["top"]), cut.end.y + pad - natural_top)
			else:
				var natural_bottom: float = g.end.y + cur_bottom
				push["bottom"] = maxf(float(push["bottom"]), natural_bottom - (cut.position.y - pad))
	return push


## Visible text, buttons, images and inputs under `root`: the things a cutout
## must not cover. Backgrounds, panels and faint decorations are not included.
static func collect_content(root: Node, out: Array[Control]) -> Array[Control]:
	if root == null:
		return out
	for child in root.get_children():
		if child is Control:
			var c: Control = child
			if not c.visible:
				continue
			var faint: bool = c.modulate.a * c.self_modulate.a < 0.3
			if c is Label:
				faint = faint or c.get_theme_color("font_color").a < 0.3
			if not faint and ((c is Label and not (c as Label).text.strip_edges().is_empty()) or c is BaseButton or c is TextureRect or c is LineEdit):
				out.append(c)
				if c is BaseButton:
					continue
		collect_content(child, out)
	return out
