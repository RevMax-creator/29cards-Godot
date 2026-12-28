extends SceneTree
## Generates the Android launcher icons (legacy + adaptive + monochrome) and the
## project icon from the 2/9 card logo.
##
## Run from the repository root:
##   godot --headless --path . --script res://tools/generate_app_icons.gd

const SOURCE := "res://assets/boot_splash_logo.png"
const OUT_DIR := "res://assets/app_icon"

const FELT_CENTER := Color("#0F5A43")
const FELT_EDGE := Color("#07291F")
const RIM := Color("#D4AF37")


func _init() -> void:
	var src := Image.load_from_file(ProjectSettings.globalize_path(SOURCE))
	if src == null or src.is_empty():
		push_error("Cannot load " + SOURCE)
		quit(1)
		return
	src.convert(Image.FORMAT_RGBA8)
	var logo := src.get_region(src.get_used_rect())
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))

	# Adaptive background: felt-green radial gradient, full bleed (432 = 108dp @4x).
	var background := _felt(432, false)
	_save(background, "icon_background_432.png")

	# Adaptive foreground: logo inside the 66dp safe circle (264 px of 432, with margin for circular masks).
	var foreground := Image.create_empty(432, 432, false, Image.FORMAT_RGBA8)
	_blit_fitted(foreground, logo, 236)
	_save(foreground, "icon_foreground_432.png")

	# Monochrome (Android 13 themed icons): card bodies opaque, the 2, 9 and
	# heart cut out so the design still reads when tinted a single colour.
	var mono := Image.create_empty(432, 432, false, Image.FORMAT_RGBA8)
	_blit_fitted(mono, _monochrome(logo), 236)
	_save(mono, "icon_monochrome_432.png")

	# Legacy / round-less launchers: rounded felt tile with the logo.
	var legacy := _felt(192, true)
	_blend_fitted(legacy, logo, 150)
	_save(legacy, "icon_192.png")

	# Project icon (desktop window / editor), higher resolution.
	var project_icon := _felt(512, true)
	_blend_fitted(project_icon, logo, 400)
	_save(project_icon, "icon_512.png")

	print("App icons written to ", OUT_DIR)
	quit(0)


func _felt(size: int, rounded: bool) -> Image:
	var img := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	var c := Vector2(size, size) * 0.5
	var radius := size * 0.22
	var rim_w := maxf(2.0, size * 0.025)
	for y in range(size):
		for x in range(size):
			var p := Vector2(x + 0.5, y + 0.5)
			var t := clampf(p.distance_to(c - Vector2(0, size * 0.08)) / (size * 0.75), 0.0, 1.0)
			var col := FELT_CENTER.lerp(FELT_EDGE, t * t)
			if rounded:
				var d := _rounded_rect_distance(p, c, Vector2(size, size) * 0.5, radius)
				if d > 0.0:
					col.a = clampf(1.0 - d, 0.0, 1.0)
					if col.a <= 0.0:
						img.set_pixel(x, y, Color(0, 0, 0, 0))
						continue
				if d > -rim_w:
					col = col.lerp(RIM, 0.85)
			img.set_pixel(x, y, col)
	return img


func _rounded_rect_distance(p: Vector2, center: Vector2, half: Vector2, r: float) -> float:
	var q := (p - center).abs() - half + Vector2(r, r)
	return Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - r


func _fit(logo: Image, box: int) -> Image:
	var scaled := logo.duplicate() as Image
	var s := float(box) / float(maxi(logo.get_width(), logo.get_height()))
	scaled.resize(maxi(1, int(round(logo.get_width() * s))), maxi(1, int(round(logo.get_height() * s))), Image.INTERPOLATE_LANCZOS)
	return scaled


func _blit_fitted(dst: Image, logo: Image, box: int) -> void:
	var scaled := _fit(logo, box)
	var pos := Vector2i((dst.get_width() - scaled.get_width()) / 2, (dst.get_height() - scaled.get_height()) / 2)
	dst.blit_rect(scaled, Rect2i(Vector2i.ZERO, scaled.get_size()), pos)


func _blend_fitted(dst: Image, logo: Image, box: int) -> void:
	var scaled := _fit(logo, box)
	var pos := Vector2i((dst.get_width() - scaled.get_width()) / 2, (dst.get_height() - scaled.get_height()) / 2)
	dst.blend_rect(scaled, Rect2i(Vector2i.ZERO, scaled.get_size()), pos)


func _monochrome(logo: Image) -> Image:
	var out := Image.create_empty(logo.get_width(), logo.get_height(), false, Image.FORMAT_RGBA8)
	for y in range(logo.get_height()):
		for x in range(logo.get_width()):
			var px := logo.get_pixel(x, y)
			var lum := px.r * 0.299 + px.g * 0.587 + px.b * 0.114
			# White card faces stay; dark/red glyphs become holes.
			var keep := smoothstep(0.55, 0.75, lum)
			out.set_pixel(x, y, Color(1, 1, 1, px.a * keep))
	return out


func _save(img: Image, file_name: String) -> void:
	var path := ProjectSettings.globalize_path(OUT_DIR.path_join(file_name))
	var err := img.save_png(path)
	if err != OK:
		push_error("Failed to save %s: %s" % [path, error_string(err)])
