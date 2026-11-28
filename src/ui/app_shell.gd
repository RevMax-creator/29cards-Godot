extends Control

## Application navigation shell. Screens are built from native Godot Controls so
## the project stays asset-light and scales with the portrait viewport.

const GAMEPLAY_SCENE: PackedScene = preload("res://src/ui/main_table_screen.tscn")
const LOGO_CARD_TWO: Texture2D = preload("res://assets/playable/Cards/simplecard_spade_2.png")
const LOGO_CARD_NINE: Texture2D = preload("res://assets/playable/Cards/simplecard_heart_9.png")
const MENU_BACK_BLUE: Texture2D = preload("res://assets/playable/Cards/card backs/blue_back_intricate.png")
const MENU_BACK_BLACK: Texture2D = preload("res://assets/playable/Cards/card backs/black_back_intricate.png")
const MENU_CHIP_STACK_RED: Texture2D = preload("res://assets/playable/Chips/chips_stacked_red.png")
const MENU_CHIP_STACK_BLUE: Texture2D = preload("res://assets/playable/Chips/chips_stacked_blue.png")
const MENU_CHIP_STACK_GREEN: Texture2D = preload("res://assets/playable/Chips/chips_stacked_green.png")
const MENU_CHIP_FLAT_ORANGE: Texture2D = preload("res://assets/playable/Chips/chips_flat_orange.png")
const MENU_CHIP_FLAT_RED: Texture2D = preload("res://assets/playable/Chips/chips_flat_red.png")
const MENU_CHIP_FLAT_BLUE: Texture2D = preload("res://assets/playable/Chips/chips_flat_blue.png")
const MENU_CHIP_FLAT_WHITE: Texture2D = preload("res://assets/playable/Chips/chips_flat_white.png")
const MENU_DIE_RED: Texture2D = preload("res://assets/playable/Dice/die_red_5.png")
const MENU_DIE_WHITE: Texture2D = preload("res://assets/playable/Dice/die_white_2.png")
const SETTINGS_PATH: String = "user://29card_settings.cfg"

var _page: Control
var _selected_difficulty: int = AIController.Difficulty.STANDARD
var _selected_avatar_id: String = "byte"
var _profile_name_input: LineEdit
var _profile_avatar_buttons: Dictionary = {}
var _settings := {
	"master_volume": 0.8,
	"sound_enabled": true,
	"haptics_enabled": true
}
var _results_session_revision: int = -1
var _lobby_status_label: Label
var _lobby_seats_label: Label
var _lobby_discovered_box: VBoxContainer
var _join_ip_input: LineEdit
var _selected_transport: String = "enet"
var _selected_lobby_mode: int = NetworkSession.LobbyMode.TWO_HUMAN_TEAMMATES
var _local_lobby_ready: bool = true
var _in_multiplayer_lobby: bool = false
var _discovered_rooms: Array[Dictionary] = []

func _ready() -> void:
	_load_settings()
	MultiplayerManager.player_view_updated.connect(_on_player_view_updated)
	MultiplayerManager.room_ready.connect(_on_mp_room_ready)
	MultiplayerManager.room_discovered.connect(_on_mp_room_discovered)
	MultiplayerManager.joined_room.connect(_on_mp_joined_room)
	MultiplayerManager.seat_connection_changed.connect(_on_mp_seat_changed)
	MultiplayerManager.lobby_updated.connect(_on_mp_lobby_updated)
	MultiplayerManager.connection_error.connect(_on_mp_connection_error)
	_show_main_menu()

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_show_main_menu()

func _clear_page() -> VBoxContainer:
	for child in get_children():
		child.queue_free()
	_page = null

	var background := ColorRect.new()
	background.color = ThemePalette.BG_MIDNIGHT_NAVY
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_top", 14)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_child(scroll)

	var page := VBoxContainer.new()
	page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override("separation", 10)
	scroll.add_child(page)
	_page = page
	return page

func _add_heading(page: VBoxContainer, eyebrow: String, title: String, subtitle: String) -> void:
	var eyebrow_label := _label(eyebrow.to_upper(), 13, ThemePalette.ACCENT_CYAN)
	eyebrow_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(eyebrow_label)

	var title_label := _label(title, 32, ThemePalette.TEXT_PRIMARY)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(title_label)

	var subtitle_label := _label(subtitle, 16, ThemePalette.TEXT_MUTED)
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	page.add_child(subtitle_label)

func _label(text_value: String, font_size: int = 22, color: Color = ThemePalette.TEXT_PRIMARY) -> Label:
	var label := Label.new()
	label.text = text_value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label

func _button(text_value: String, callback: Callable, primary: bool = false, icon_path: String = "") -> Button:
	var button := Button.new()
	button.text = text_value
	if not icon_path.is_empty():
		button.icon = load(icon_path) as Texture2D
		button.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size = Vector2(0, 54)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 16)
	var bg := ThemePalette.ACCENT_CYAN.darkened(0.72) if primary else ThemePalette.SURFACE_CHARCOAL
	var border := ThemePalette.ACCENT_CYAN if primary else ThemePalette.TABLE_BORDER_EMERALD
	button.add_theme_stylebox_override("normal", ThemePalette.create_button_style(bg, border, 18))
	button.add_theme_stylebox_override("hover", ThemePalette.create_button_style(bg.lightened(0.12), ThemePalette.ACCENT_CYAN, 18))
	button.add_theme_stylebox_override("pressed", ThemePalette.create_button_style(bg.darkened(0.15), ThemePalette.ACCENT_WARM_GOLD, 18))
	button.add_theme_color_override("font_color", ThemePalette.TEXT_PRIMARY)
	button.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", 0.02, 0.75)
		callback.call()
	)
	return button

func _panel(page: VBoxContainer) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", ThemePalette.create_panel_style(ThemePalette.SURFACE_CHARCOAL, ThemePalette.TABLE_BORDER_EMERALD, 20, 1))
	page.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	panel.add_child(content)
	return content

func _add_back_button(page: VBoxContainer, callback: Callable = Callable()) -> void:
	var action := callback if callback.is_valid() else Callable(self, "_show_main_menu")
	var row := HBoxContainer.new()
	var back := Button.new()
	back.text = "‹"
	back.tooltip_text = "Back"
	back.custom_minimum_size = Vector2(48, 48)
	back.add_theme_font_size_override("font_size", 36)
	back.add_theme_stylebox_override("normal", ThemePalette.create_button_style(ThemePalette.SURFACE_CHARCOAL, ThemePalette.TABLE_BORDER_EMERALD, 16))
	back.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", 0.02, 0.75)
		action.call()
	)
	row.add_child(back)
	page.add_child(row)

func _build_logo_fan() -> Control:
	# Stable two-card mark: the 2 sits behind/left and the 9 of hearts
	# sits in front/right. Preloaded textures and centered anchors prevent
	# startup pop-in or deferred layout lag.
	var fan := Control.new()
	fan.name = "LogoFan"
	fan.custom_minimum_size = Vector2(0, 640)
	fan.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fan.mouse_filter = Control.MOUSE_FILTER_PASS

	var card_two := TextureRect.new()
	card_two.name = "LogoTwo"
	card_two.texture = LOGO_CARD_TWO
	card_two.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card_two.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	card_two.anchor_left = 0.5
	card_two.anchor_right = 0.5
	card_two.anchor_top = 0.0
	card_two.anchor_bottom = 0.0
	card_two.offset_left = -168.0
	card_two.offset_top = 18.0
	card_two.offset_right = -168.0 + 412.5
	card_two.offset_bottom = 18.0 + 514.5
	card_two.size = Vector2(412.5, 514.5)
	card_two.pivot_offset = card_two.size * 0.5
	card_two.mouse_filter = Control.MOUSE_FILTER_STOP
	card_two.rotation = deg_to_rad(-12.0)
	fan.add_child(card_two)

	var card_nine := TextureRect.new()
	card_nine.name = "LogoNine"
	card_nine.texture = LOGO_CARD_NINE
	card_nine.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	card_nine.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	card_nine.anchor_left = 0.5
	card_nine.anchor_right = 0.5
	card_nine.anchor_top = 0.0
	card_nine.anchor_bottom = 0.0
	card_nine.offset_left = -58.0
	card_nine.offset_top = 92.0
	card_nine.offset_right = -58.0 + 412.5
	card_nine.offset_bottom = 92.0 + 514.5
	card_nine.size = Vector2(412.5, 514.5)
	card_nine.pivot_offset = card_nine.size * 0.5
	card_nine.mouse_filter = Control.MOUSE_FILTER_STOP
	card_nine.rotation = deg_to_rad(9.0)
	# Added second so the 9 is visibly in front of the 2.
	fan.add_child(card_nine)

	var animate_card := func(card: TextureRect, rest_rotation: float) -> void:
		var tween := card.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		tween.tween_property(card, "scale", Vector2(1.06, 1.06), 0.12)
		tween.tween_property(card, "rotation", rest_rotation + deg_to_rad(4.0), 0.12)
		tween.tween_property(card, "scale", Vector2.ONE, 0.16)
		tween.tween_property(card, "rotation", rest_rotation, 0.16)

	card_two.gui_input.connect(func(event: InputEvent) -> void:
		if (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed):
			animate_card.call(card_two, deg_to_rad(-12.0))
	)
	card_nine.gui_input.connect(func(event: InputEvent) -> void:
		if (event is InputEventScreenTouch and event.pressed) or (event is InputEventMouseButton and event.pressed):
			animate_card.call(card_nine, deg_to_rad(9.0))
	)
	return fan

func _add_flexible_space(page: VBoxContainer) -> void:
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(spacer)

func _show_main_menu() -> void:
	var page := _clear_page()
	var margin_node: Node = page.get_parent().get_parent()
	_add_main_menu_backdrop(margin_node)

	# Top breathing room + semicircular capsule player identity pill
	var top_pad := Control.new()
	top_pad.custom_minimum_size = Vector2(0, 52)
	page.add_child(top_pad)

	var pill_center := CenterContainer.new()
	pill_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(pill_center)
	var id_pill := PanelContainer.new()
	var pill_style := ThemePalette.create_panel_style(Color(0.06, 0.10, 0.16, 0.90), ThemePalette.TABLE_BORDER_EMERALD, 48, 2)
	pill_style.content_margin_left = 24
	pill_style.content_margin_right = 32
	pill_style.content_margin_top = 12
	pill_style.content_margin_bottom = 12
	id_pill.add_theme_stylebox_override("panel", pill_style)
	pill_center.add_child(id_pill)
	var id_row := HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 14)
	id_pill.add_child(id_row)
	var id_avatar := TextureRect.new()
	id_avatar.custom_minimum_size = Vector2(58, 58)
	id_avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	id_avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	id_avatar.texture = PlayerProfile.get_avatar_texture()
	id_row.add_child(id_avatar)
	var id_name := _label(PlayerProfile.display_name, 28, ThemePalette.TEXT_PRIMARY)
	id_name.autowrap_mode = TextServer.AUTOWRAP_OFF
	id_row.add_child(id_name)

	_add_flexible_space(page)

	# Hero composition: card backs + 2/9 card fan + flanking poker chips & dice
	var hero := _build_main_menu_hero()
	page.add_child(hero)

	_add_flexible_space(page)

	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 16)
	page.add_child(actions)
	var single := _menu_button("SINGLE PLAYER", Callable(self, "_show_solo_difficulty"), true, "res://src/ui/icons/single_player.svg")
	single.custom_minimum_size.y = 108
	actions.add_child(single)
	if SaveManager.has_valid_solo_save():
		var resume := _menu_button("CONTINUE", Callable(self, "_continue_solo_match"), false, "res://src/ui/icons/play.svg")
		resume.custom_minimum_size.y = 98
		actions.add_child(resume)
	var multiplayer_button := _menu_button("MULTIPLAYER", Callable(self, "_show_multiplayer_lobby"), false, "res://src/ui/icons/groups.svg")
	multiplayer_button.custom_minimum_size.y = 98
	actions.add_child(multiplayer_button)
	var settings_button := _menu_button("SETTINGS", Callable(self, "_show_settings"), false, "res://src/ui/icons/settings.svg")
	settings_button.custom_minimum_size.y = 98
	actions.add_child(settings_button)

	var help := _menu_button("HOW TO PLAY", Callable(self, "_show_rules_help"), false, "res://src/ui/icons/info.svg")
	help.custom_minimum_size.y = 88
	actions.add_child(help)

	var bottom_pad := Control.new()
	bottom_pad.custom_minimum_size = Vector2(0, 24)
	page.add_child(bottom_pad)

func _add_main_menu_backdrop(margin_node: Node) -> void:
	# Emerald felt table frame, visible corner suit watermarks, and top-right poker chip pattern.
	var felt_frame := Panel.new()
	felt_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	felt_frame.offset_left = 22
	felt_frame.offset_right = -22
	felt_frame.offset_top = 42
	felt_frame.offset_bottom = -22
	felt_frame.clip_contents = true
	felt_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var felt_style := StyleBoxFlat.new()
	felt_style.bg_color = Color("#08291F")
	felt_style.border_color = Color("#1B6B52")
	felt_style.set_border_width_all(3)
	felt_style.set_corner_radius_all(36)
	felt_style.shadow_color = Color(0, 0, 0, 0.45)
	felt_style.shadow_size = 24
	felt_frame.add_theme_stylebox_override("panel", felt_style)
	add_child(felt_frame)
	# Insert immediately before the active MarginContainer so it never falls behind the old queued nodes.
	move_child(felt_frame, margin_node.get_index())

	var corner_suits := [
		{"sym": "♠", "col": Color(0.88, 0.96, 0.92, 0.24), "ax": 0.0, "ay": 0.0, "ox": 42.0, "oy": 40.0},
		{"sym": "♥", "col": Color(0.95, 0.28, 0.38, 0.25), "ax": 1.0, "ay": 0.0, "ox": -132.0, "oy": 40.0},
		{"sym": "♣", "col": Color(0.88, 0.96, 0.92, 0.22), "ax": 0.0, "ay": 1.0, "ox": 42.0, "oy": -132.0},
		{"sym": "♦", "col": Color(0.95, 0.28, 0.38, 0.25), "ax": 1.0, "ay": 1.0, "ox": -132.0, "oy": -132.0},
	]
	for cs in corner_suits:
		var lbl := Label.new()
		lbl.text = str(cs["sym"])
		lbl.anchor_left = float(cs["ax"])
		lbl.anchor_right = float(cs["ax"])
		lbl.anchor_top = float(cs["ay"])
		lbl.anchor_bottom = float(cs["ay"])
		lbl.offset_left = float(cs["ox"])
		lbl.offset_top = float(cs["oy"])
		lbl.offset_right = float(cs["ox"]) + 90.0
		lbl.offset_bottom = float(cs["oy"]) + 90.0
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 82)
		lbl.add_theme_color_override("font_color", cs["col"])
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		felt_frame.add_child(lbl)

	# Corner sweep of poker chips bleeding cleanly across the top-right felt edge
	var corner_chips := [
		{"tex": MENU_CHIP_FLAT_ORANGE, "x": -215.0, "y": -30.0, "sz": 112.0, "rot": -22.0},
		{"tex": MENU_CHIP_STACK_GREEN, "x": -118.0, "y": -32.0, "sz": 168.0, "rot": -8.0},
		{"tex": MENU_CHIP_FLAT_BLUE,   "x": -82.0,  "y": 112.0, "sz": 120.0, "rot": 26.0},
		{"tex": MENU_CHIP_FLAT_WHITE,  "x": -46.0,  "y": 212.0, "sz": 90.0,  "rot": -14.0},
	]
	for cc in corner_chips:
		var chip := TextureRect.new()
		chip.texture = cc["tex"]
		chip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		chip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		chip.anchor_left = 1.0
		chip.anchor_right = 1.0
		chip.anchor_top = 0.0
		chip.anchor_bottom = 0.0
		var sz: float = float(cc["sz"])
		chip.offset_left = float(cc["x"])
		chip.offset_top = float(cc["y"])
		chip.offset_right = float(cc["x"]) + sz
		chip.offset_bottom = float(cc["y"]) + sz
		chip.pivot_offset = Vector2(sz * 0.5, sz * 0.5)
		chip.rotation = deg_to_rad(float(cc["rot"]))
		chip.modulate = Color(1, 1, 1, 0.92)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		felt_frame.add_child(chip)

	# Yo-yo poker chip: rests in the top-right cluster, drops down on a gold string,
	# then reels smoothly back to the exact same starting position.
	var yoyo_home_x: float = -186.0
	var yoyo_home_y: float = 54.0
	var yoyo_sz: float = 98.0
	var yoyo_drop: float = 210.0

	var yoyo_string := ColorRect.new()
	yoyo_string.color = Color(0.83, 0.69, 0.22, 0.78)
	yoyo_string.anchor_left = 1.0
	yoyo_string.anchor_right = 1.0
	yoyo_string.anchor_top = 0.0
	yoyo_string.anchor_bottom = 0.0
	yoyo_string.offset_left = yoyo_home_x + yoyo_sz * 0.5 - 1.5
	yoyo_string.offset_top = 0.0
	yoyo_string.offset_right = yoyo_home_x + yoyo_sz * 0.5 + 1.5
	yoyo_string.offset_bottom = yoyo_home_y + yoyo_sz * 0.5
	yoyo_string.mouse_filter = Control.MOUSE_FILTER_IGNORE
	felt_frame.add_child(yoyo_string)
	felt_frame.move_child(yoyo_string, 4)

	var yoyo_chip := TextureRect.new()
	yoyo_chip.texture = MENU_CHIP_FLAT_RED
	yoyo_chip.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	yoyo_chip.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	yoyo_chip.anchor_left = 1.0
	yoyo_chip.anchor_right = 1.0
	yoyo_chip.anchor_top = 0.0
	yoyo_chip.anchor_bottom = 0.0
	yoyo_chip.offset_left = yoyo_home_x
	yoyo_chip.offset_top = yoyo_home_y
	yoyo_chip.offset_right = yoyo_home_x + yoyo_sz
	yoyo_chip.offset_bottom = yoyo_home_y + yoyo_sz
	yoyo_chip.pivot_offset = Vector2(yoyo_sz * 0.5, yoyo_sz * 0.5)
	yoyo_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	felt_frame.add_child(yoyo_chip)

	var yoyo_tw: Tween = yoyo_chip.create_tween().set_loops()
	yoyo_tw.tween_interval(1.0)
	# Drop down like a yo-yo while spinning
	yoyo_tw.set_parallel(true)
	yoyo_tw.tween_property(yoyo_chip, "offset_top", yoyo_home_y + yoyo_drop, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	yoyo_tw.tween_property(yoyo_chip, "offset_bottom", yoyo_home_y + yoyo_sz + yoyo_drop, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	yoyo_tw.tween_property(yoyo_chip, "rotation", TAU, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	yoyo_tw.tween_property(yoyo_string, "offset_bottom", yoyo_home_y + yoyo_sz * 0.5 + yoyo_drop, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	yoyo_tw.set_parallel(false)
	yoyo_tw.tween_interval(0.15)
	# Reel back up to exact home position
	yoyo_tw.set_parallel(true)
	yoyo_tw.tween_property(yoyo_chip, "offset_top", yoyo_home_y, 0.65).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	yoyo_tw.tween_property(yoyo_chip, "offset_bottom", yoyo_home_y + yoyo_sz, 0.65).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	yoyo_tw.tween_property(yoyo_chip, "rotation", 0.0, 0.65).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	yoyo_tw.tween_property(yoyo_string, "offset_bottom", yoyo_home_y + yoyo_sz * 0.5, 0.65).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	yoyo_tw.set_parallel(false)
	yoyo_tw.tween_interval(1.6)

func _build_main_menu_hero() -> Control:
	var hero := Control.new()
	hero.name = "MainMenuHero"
	hero.custom_minimum_size = Vector2(0, 640)
	hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero.mouse_filter = Control.MOUSE_FILTER_PASS

	# Flanking card backs behind the 2/9 fan
	var back_left := TextureRect.new()
	back_left.texture = MENU_BACK_BLUE
	back_left.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back_left.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	back_left.anchor_left = 0.5
	back_left.anchor_right = 0.5
	back_left.offset_left = -330.0
	back_left.offset_top = 80.0
	back_left.offset_right = -330.0 + 300.0
	back_left.offset_bottom = 80.0 + 380.0
	back_left.pivot_offset = Vector2(150.0, 190.0)
	back_left.rotation = deg_to_rad(-24.0)
	back_left.modulate = Color(1, 1, 1, 0.85)
	back_left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(back_left)

	var back_right := TextureRect.new()
	back_right.texture = MENU_BACK_BLACK
	back_right.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back_right.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	back_right.anchor_left = 0.5
	back_right.anchor_right = 0.5
	back_right.offset_left = 108.0
	back_right.offset_top = 64.0
	back_right.offset_right = 108.0 + 300.0
	back_right.offset_bottom = 64.0 + 380.0
	back_right.pivot_offset = Vector2(150.0, 190.0)
	back_right.rotation = deg_to_rad(28.0)
	back_right.modulate = Color(1, 1, 1, 0.85)
	back_right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(back_right)

	# Existing interactive 2/9 card fan
	var fan := _build_logo_fan()
	fan.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hero.add_child(fan)

	# Poker chips & dice flanking the bottom of the card spread
	var chip_left := _make_menu_prop(MENU_CHIP_STACK_RED, Vector2(-360.0, 390.0), Vector2(140.0, 140.0), -10.0)
	var chip_flat := _make_menu_prop(MENU_CHIP_FLAT_ORANGE, Vector2(-245.0, 470.0), Vector2(104.0, 104.0), 14.0)
	var chip_right := _make_menu_prop(MENU_CHIP_STACK_BLUE, Vector2(225.0, 385.0), Vector2(140.0, 140.0), 8.0)
	var die_red := _make_menu_prop(MENU_DIE_RED, Vector2(-315.0, 265.0), Vector2(88.0, 88.0), -16.0)
	var die_white := _make_menu_prop(MENU_DIE_WHITE, Vector2(295.0, 230.0), Vector2(88.0, 88.0), 18.0)
	hero.add_child(chip_left)
	hero.add_child(chip_flat)
	hero.add_child(chip_right)
	hero.add_child(die_red)
	hero.add_child(die_white)

	# Lively floating bob on the two flanking chip stacks
	for prop: TextureRect in [chip_left, chip_right]:
		var base_y: float = prop.offset_top
		var tw: Tween = prop.create_tween().set_loops().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		tw.tween_property(prop, "offset_top", base_y - 24.0, 1.35)
		tw.tween_property(prop, "offset_top", base_y, 1.35)

	return hero

func _make_menu_prop(tex: Texture2D, pos_offset: Vector2, prop_size: Vector2, rot_deg: float) -> TextureRect:
	var prop := TextureRect.new()
	prop.texture = tex
	prop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	prop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	prop.anchor_left = 0.5
	prop.anchor_right = 0.5
	prop.offset_left = pos_offset.x
	prop.offset_top = pos_offset.y
	prop.offset_right = pos_offset.x + prop_size.x
	prop.offset_bottom = pos_offset.y + prop_size.y
	prop.pivot_offset = prop_size * 0.5
	prop.rotation = deg_to_rad(rot_deg)
	prop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return prop

func _menu_button(text_value: String, callback: Callable, primary: bool = false, icon_path: String = "") -> Button:
	var button := _button(text_value, callback, primary, icon_path)
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", 36)
	button.add_theme_font_size_override("font_size", 36)
	var bg := ThemePalette.TABLE_FELT_EMERALD if primary else Color("#121D2B")
	var border := ThemePalette.ACCENT_WARM_GOLD if primary else ThemePalette.TABLE_BORDER_EMERALD
	button.add_theme_stylebox_override("normal", ThemePalette.create_button_style(bg, border, 20))
	button.add_theme_stylebox_override("hover", ThemePalette.create_button_style(bg.lightened(0.12), ThemePalette.ACCENT_CYAN, 20))
	button.add_theme_stylebox_override("pressed", ThemePalette.create_button_style(bg.darkened(0.15), ThemePalette.ACCENT_WARM_GOLD, 20))
	return button

func _show_solo_difficulty() -> void:
	var page := _clear_page()

	# Header: a visually unboxed back arrow at the left and a truly centred
	# mode title, independent of the arrow's width.
	var header := Control.new()
	header.custom_minimum_size = Vector2(0, 58)
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(header)

	var header_row := HBoxContainer.new()
	header_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	header_row.add_theme_constant_override("separation", 8)
	header.add_child(header_row)
	var back := Button.new()
	back.text = "‹"
	back.tooltip_text = "Back to main menu"
	back.flat = true
	back.custom_minimum_size = Vector2(52, 52)
	back.add_theme_font_size_override("font_size", 38)
	back.add_theme_color_override("font_color", ThemePalette.TEXT_PRIMARY)
	back.add_theme_color_override("font_hover_color", ThemePalette.ACCENT_CYAN)
	back.add_theme_color_override("font_pressed_color", ThemePalette.ACCENT_WARM_GOLD)
	back.pressed.connect(Callable(self, "_show_main_menu"))
	header_row.add_child(back)

	var mode_label := _label("SINGLE PLAYER", 19, ThemePalette.ACCENT_CYAN)
	mode_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	mode_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mode_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header_row.add_child(mode_label)

	var title := _label("Choose difficulty", 30, ThemePalette.TEXT_PRIMARY)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	page.add_child(title)

	# Expandable space above and below the choices keeps the group around the
	# visual centre, while Start Match remains in the lower thumb zone.
	_add_flexible_space(page)

	var choices: Array[Dictionary] = [
		{"name": "CASUAL", "icon": "🌱", "value": AIController.Difficulty.CASUAL},
		{"name": "STANDARD", "icon": "⚔️", "value": AIController.Difficulty.STANDARD},
		{"name": "MASTER", "icon": "👑", "value": AIController.Difficulty.MASTER}
	]

	var difficulty_group := VBoxContainer.new()
	difficulty_group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	difficulty_group.add_theme_constant_override("separation", 26)
	page.add_child(difficulty_group)

	var first_row := HBoxContainer.new()
	first_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	first_row.add_theme_constant_override("separation", 18)
	difficulty_group.add_child(first_row)
	for index in range(2):
		first_row.add_child(_difficulty_tile(choices[index]))

	var second_row := CenterContainer.new()
	second_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	difficulty_group.add_child(second_row)
	var master_width: float = clampf(get_viewport_rect().size.x * 0.58, 190.0, 360.0)
	var master := _difficulty_tile(choices[2])
	master.custom_minimum_size = Vector2(master_width, 116)
	master.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	second_row.add_child(master)

	_add_flexible_space(page)
	var start := _button("START MATCH", Callable(self, "_start_solo_match"), true)
	start.custom_minimum_size.y = 62
	page.add_child(start)

func _difficulty_tile(choice: Dictionary) -> Button:
	var value: int = int(choice["value"])
	var selected: bool = value == _selected_difficulty
	var tile := Button.new()
	tile.text = str(choice["icon"]) + "\n" + str(choice["name"])
	tile.custom_minimum_size = Vector2(0, 112)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.focus_mode = Control.FOCUS_ALL
	tile.add_theme_font_size_override("font_size", 18)
	tile.add_theme_color_override("font_color", ThemePalette.ACCENT_CYAN if selected else ThemePalette.TEXT_PRIMARY)
	var edge: Color = ThemePalette.ACCENT_CYAN if selected else ThemePalette.TABLE_BORDER_EMERALD
	var fill: Color = ThemePalette.SURFACE_CHARCOAL
	tile.add_theme_stylebox_override("normal", ThemePalette.create_button_style(fill, edge, 18))
	tile.add_theme_stylebox_override("hover", ThemePalette.create_button_style(fill.lightened(0.12), ThemePalette.ACCENT_CYAN, 18))
	tile.add_theme_stylebox_override("pressed", ThemePalette.create_button_style(fill.darkened(0.08), ThemePalette.ACCENT_WARM_GOLD, 18))
	tile.pressed.connect(Callable(self, "_set_difficulty").bind(value))
	return tile

func _set_difficulty(value: int) -> void:
	_selected_difficulty = clampi(value, AIController.Difficulty.CASUAL, AIController.Difficulty.MASTER)
	_save_settings()
	_show_solo_difficulty()

func _start_solo_match() -> void:
	MultiplayerManager.start_solo_ai_match(_selected_difficulty, false)
	_open_gameplay()

func _continue_solo_match() -> void:
	MultiplayerManager.start_solo_ai_match(_selected_difficulty, true)
	_open_gameplay()

func _open_gameplay() -> void:
	for child in get_children():
		child.queue_free()
	var game := GAMEPLAY_SCENE.instantiate() as MainTableScreen
	add_child(game)
	game.return_to_menu.connect(_show_main_menu)
	_results_session_revision = -1
	MultiplayerManager._broadcast_state_from_host()

func _show_multiplayer_lobby() -> void:
	_in_multiplayer_lobby = true
	_discovered_rooms.clear()
	var page := _clear_page()
	_add_back_button(page, func() -> void:
		_in_multiplayer_lobby = false
		MultiplayerManager.leave_multiplayer_room()
		_show_main_menu()
	)
	_add_heading(page, "PEER-TO-PEER", "Multiplayer", "Internet P2P, Wi-Fi LAN, Hotspot, Wi-Fi Direct, or Nearby.")

	var identity_panel := _panel(page)
	identity_panel.add_child(_label("YOUR PLAYER ID", 15, ThemePalette.ACCENT_CYAN))
	var identity_row := HBoxContainer.new()
	identity_row.alignment = BoxContainer.ALIGNMENT_CENTER
	identity_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity_row.add_theme_constant_override("separation", 14)
	identity_panel.add_child(identity_row)
	var identity_avatar := TextureRect.new()
	identity_avatar.custom_minimum_size = Vector2(52, 52)
	identity_avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	identity_avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	identity_avatar.texture = PlayerProfile.get_avatar_texture()
	identity_row.add_child(identity_avatar)
	var identity_name := _label(PlayerProfile.display_name, 20, ThemePalette.TEXT_PRIMARY)
	identity_name.name = "MultiplayerPlayerName"
	identity_name.autowrap_mode = TextServer.AUTOWRAP_OFF
	identity_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	identity_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	identity_name.clip_text = true
	identity_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	identity_name.custom_minimum_size = Vector2(0, 52)
	identity_row.add_child(identity_name)

	var transport_panel := _panel(page)
	transport_panel.add_child(_label("CONNECTION MODE", 18, ThemePalette.ACCENT_CYAN))
	var transports: Array[Dictionary] = MultiplayerManager.get_transport_availability()
	var selected_note := ""
	for tr in transports:
		var tid: String = str(tr["id"])
		var is_avail: bool = bool(tr["available"])
		var is_sel: bool = tid == _selected_transport
		var suffix: String = "" if is_avail else " (Unavailable)"
		var btn := _button(str(tr["name"]) + suffix, func() -> void:
			_selected_transport = tid
			_show_multiplayer_lobby()
		, is_sel)
		btn.custom_minimum_size.y = 48
		if is_sel:
			btn.add_theme_stylebox_override("normal", ThemePalette.create_button_style(Color("#123946"), ThemePalette.ACCENT_CYAN, 16))
			btn.add_theme_color_override("font_color", Color("#E9FCFF"))
		transport_panel.add_child(btn)
		if is_sel:
			selected_note = str(tr["note"])
	transport_panel.add_child(_label(selected_note, 13, ThemePalette.TEXT_MUTED))

	var host_panel := _panel(page)
	host_panel.add_child(_label("TEAM CONFIGURATION & HOST", 20, ThemePalette.ACCENT_CYAN))
	var mode_choices := [
		{"id": NetworkSession.LobbyMode.FOUR_HUMAN, "label": "4 Human Players"},
		{"id": NetworkSession.LobbyMode.TWO_HUMAN_TEAMMATES, "label": "2 Human Teammates vs 2 AI"},
		{"id": NetworkSession.LobbyMode.TWO_HUMAN_OPPONENTS, "label": "2 Human Opponents + AI Teammates"},
	]
	for mc in mode_choices:
		var mid: int = int(mc["id"])
		var is_msel: bool = mid == _selected_lobby_mode
		var mbtn := _button(str(mc["label"]), func() -> void:
			if MultiplayerManager.is_authoritative_host and MultiplayerManager._session != null:
				if not MultiplayerManager.set_lobby_mode(mid as NetworkSession.LobbyMode):
					_lobby_status_label.text = "Cannot switch to 2-human mode while >2 humans are connected."
					return
			_selected_lobby_mode = mid
			_show_multiplayer_lobby()
		, is_msel)
		mbtn.custom_minimum_size.y = 44
		if is_msel:
			mbtn.add_theme_stylebox_override("normal", ThemePalette.create_button_style(Color("#123946"), ThemePalette.ACCENT_CYAN, 16))
			mbtn.add_theme_color_override("font_color", Color("#E9FCFF"))
		host_panel.add_child(mbtn)

	host_panel.add_child(_button("CREATE ROOM", Callable(self, "_host_room"), true))
	_lobby_seats_label = _label(_format_lobby_seats(), 14, ThemePalette.TEXT_PRIMARY)
	host_panel.add_child(_lobby_seats_label)
	var host_actions := HBoxContainer.new()
	host_actions.add_theme_constant_override("separation", 10)
	host_panel.add_child(host_actions)
	var ready_btn := _button("READY: " + ("ON" if _local_lobby_ready else "OFF"), Callable(self, "_toggle_lobby_ready"))
	ready_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_actions.add_child(ready_btn)
	var start_btn := _button("START MATCH", Callable(self, "_start_multiplayer_match"), true)
	start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host_actions.add_child(start_btn)

	var join_panel := _panel(page)
	join_panel.add_child(_label("JOIN A ROOM", 20, ThemePalette.ACCENT_WARM_GOLD))
	_join_ip_input = LineEdit.new()
	_join_ip_input.placeholder_text = "Room Code (WebRTC) or Host IP (LAN / Hotspot)"
	_join_ip_input.custom_minimum_size.y = 50
	join_panel.add_child(_join_ip_input)
	var join_btns := HBoxContainer.new()
	join_btns.add_theme_constant_override("separation", 10)
	join_panel.add_child(join_btns)
	var scan_btn := _button("SCAN NEARBY", Callable(self, "_scan_nearby_rooms"))
	scan_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_btns.add_child(scan_btn)
	var conn_btn := _button("CONNECT", Callable(self, "_join_room"))
	conn_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_btns.add_child(conn_btn)
	_lobby_discovered_box = VBoxContainer.new()
	_lobby_discovered_box.add_theme_constant_override("separation", 6)
	join_panel.add_child(_lobby_discovered_box)

	_lobby_status_label = _label("Ready. Choose a connection mode above.", 15, ThemePalette.TEXT_MUTED)
	page.add_child(_lobby_status_label)
	page.add_child(_button("DISCONNECT", Callable(self, "_disconnect_lobby")))

func _format_lobby_seats() -> String:
	var snap: Dictionary = MultiplayerManager.latest_lobby_snapshot
	if not snap.is_empty() and snap.has("seats"):
		var lines: PackedStringArray = []
		for s in snap["seats"]:
			var seat_idx: int = int(s.get("seat", 0))
			var team_num: int = int(s.get("team", 0)) + 1
			var st: int = int(s.get("status", 0))
			var sname: String = str(s.get("name", ""))
			var tag: String = "OPEN"
			if st == NetworkSession.SeatStatus.AI:
				tag = "AI"
			elif st == NetworkSession.SeatStatus.HUMAN:
				tag = "READY" if bool(s.get("ready", false)) else "NOT READY"
			elif st == NetworkSession.SeatStatus.SUSPENDED:
				tag = "RECONNECTING"
			var display: String = sname if not sname.is_empty() else "Waiting..."
			lines.append("Seat %d (Team %d): %s — %s" % [seat_idx + 1, team_num, display, tag])
		return "\n".join(lines)

	var seats: Array[Dictionary] = MultiplayerManager.get_lobby_seat_summary()
	var parts: PackedStringArray = []
	for s in seats:
		parts.append("Seat %d: %s" % [int(s["seat"]) + 1, str(s["status"])])
	return " | ".join(parts)

func _host_room() -> void:
	_local_lobby_ready = true
	var err: Error = MultiplayerManager.host_room_with_transport(_selected_transport, {"lobby_mode": _selected_lobby_mode})
	if err == OK:
		_lobby_status_label.text = "Hosting via %s on port %d..." % [_selected_transport.to_upper(), MultiplayerManager.GAME_PORT]
		_refresh_lobby_seats()
	else:
		_lobby_status_label.text = "Could not start host: %s" % error_string(err)

func _toggle_lobby_ready() -> void:
	_local_lobby_ready = not _local_lobby_ready
	MultiplayerManager.set_local_ready(_local_lobby_ready)
	_refresh_lobby_seats()

func _start_multiplayer_match() -> void:
	if not MultiplayerManager.is_authoritative_host or MultiplayerManager.authoritative_state == null:
		_lobby_status_label.text = "Create a room first before starting."
		return
	if not MultiplayerManager.can_start_multiplayer_match():
		_lobby_status_label.text = "Waiting for all required human players to join and mark Ready."
		return
	_in_multiplayer_lobby = false
	MultiplayerManager.start_multiplayer_match(_selected_difficulty)
	_open_gameplay_without_recreating()

func _open_gameplay_without_recreating() -> void:
	for child in get_children():
		child.queue_free()
	var game := GAMEPLAY_SCENE.instantiate()
	add_child(game)
	_page = game
	game.return_to_menu.connect(_show_main_menu)
	_results_session_revision = -1
	if not MultiplayerManager.latest_player_view.is_empty():
		game._on_player_view_updated(MultiplayerManager.latest_player_view)

func _scan_nearby_rooms() -> void:
	_discovered_rooms.clear()
	if _lobby_discovered_box != null:
		for c in _lobby_discovered_box.get_children():
			c.queue_free()
	MultiplayerManager.start_room_discovery(_selected_transport)
	_lobby_status_label.text = "Scanning for rooms via %s..." % _selected_transport.to_upper()

func _join_room() -> void:
	var target := _join_ip_input.text.strip_edges()
	if target.is_empty():
		_lobby_status_label.text = "Enter a Room Code or Host IP, or tap SCAN NEARBY."
		return
	var room_info: Dictionary = {"host_ip": target, "room_code": target.to_upper()}
	var err: Error = MultiplayerManager.join_room_with_transport(_selected_transport, room_info)
	if err == OK:
		_lobby_status_label.text = "Connecting to %s via %s..." % [target, _selected_transport.to_upper()]
	else:
		_lobby_status_label.text = "Could not start connection: %s" % error_string(err)

func _disconnect_lobby() -> void:
	MultiplayerManager.leave_multiplayer_room()
	_refresh_lobby_seats()
	_lobby_status_label.text = "Disconnected. You can create or join another room."

func _refresh_lobby_seats() -> void:
	if _lobby_seats_label != null and is_instance_valid(_lobby_seats_label):
		_lobby_seats_label.text = _format_lobby_seats()

func _on_mp_room_ready(info: Dictionary) -> void:
	if _lobby_status_label != null and is_instance_valid(_lobby_status_label):
		if info.has("room_code"):
			_lobby_status_label.text = "Room Code: %s — share with players." % str(info["room_code"])
		elif info.has("session_id"):
			_lobby_status_label.text = "Host ready (%s). Waiting for players..." % str(info["session_id"])

func _on_mp_room_discovered(info: Dictionary) -> void:
	if not _in_multiplayer_lobby or _lobby_discovered_box == null or not is_instance_valid(_lobby_discovered_box):
		return
	if info.get("host", false):
		return
	var key := str(info.get("host_ip", info.get("endpoint_id", info.get("mac_address", info.get("room_code", "")))))
	for existing in _discovered_rooms:
		if str(existing.get("_key", "")) == key:
			return
	var entry := info.duplicate()
	entry["_key"] = key
	_discovered_rooms.append(entry)
	var label_txt := "%s (%s)" % [str(info.get("room_name", "Room")), key]
	var join_btn := _button("JOIN " + label_txt, func() -> void:
		MultiplayerManager.join_room_with_transport(_selected_transport, info)
		if _lobby_status_label != null and is_instance_valid(_lobby_status_label):
			_lobby_status_label.text = "Joining %s..." % label_txt
	)
	join_btn.custom_minimum_size.y = 46
	_lobby_discovered_box.add_child(join_btn)

func _on_mp_joined_room(seat: int) -> void:
	_refresh_lobby_seats()
	if _lobby_status_label != null and is_instance_valid(_lobby_status_label) and not MultiplayerManager.is_authoritative_host:
		_lobby_status_label.text = "Joined at Seat %d! Waiting for host to start..." % (seat + 1)

func _on_mp_seat_changed(_seat: int, _is_human: bool) -> void:
	_refresh_lobby_seats()

func _on_mp_lobby_updated(_snap: Dictionary) -> void:
	_refresh_lobby_seats()

func _on_mp_connection_error(desc: String) -> void:
	if _lobby_status_label != null and is_instance_valid(_lobby_status_label):
		_lobby_status_label.text = "Connection notice: %s" % desc

func _show_settings() -> void:
	var page := _clear_page()
	_add_back_button(page)
	_add_flexible_space(page)
	_add_heading(page, "PREFERENCES", "Settings", "Saved on this device.")
	var profile_panel := _panel(page)
	profile_panel.add_child(_label("PLAYER PROFILE", 22, ThemePalette.ACCENT_CYAN))
	var profile_row := HBoxContainer.new()
	profile_row.add_theme_constant_override("separation", 14)
	profile_panel.add_child(profile_row)
	var profile_portrait := TextureRect.new()
	profile_portrait.custom_minimum_size = Vector2(72, 72)
	profile_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	profile_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	profile_portrait.texture = PlayerProfile.get_avatar_texture()
	profile_row.add_child(profile_portrait)
	var profile_copy := VBoxContainer.new()
	profile_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	profile_copy.alignment = BoxContainer.ALIGNMENT_CENTER
	profile_copy.add_child(_label(PlayerProfile.display_name, 19, ThemePalette.TEXT_PRIMARY))
	profile_copy.add_child(_label(PlayerProfile.get_avatar_name(PlayerProfile.avatar_id), 13, ThemePalette.TEXT_MUTED))
	profile_row.add_child(profile_copy)
	profile_panel.add_child(_button("EDIT PLAYER PROFILE", Callable(self, "_show_player_profile"), false))

	var audio_panel := _panel(page)
	audio_panel.add_child(_label("AUDIO", 22, ThemePalette.ACCENT_CYAN))
	var volume_label := _label("Volume  %d%%" % roundi(float(_settings["master_volume"]) * 100.0), 18)
	audio_panel.add_child(volume_label)
	var volume := HSlider.new()
	volume.min_value = 0.0
	volume.max_value = 1.0
	volume.step = 0.05
	volume.value = float(_settings["master_volume"])
	volume.value_changed.connect(func(value: float) -> void:
		_settings["master_volume"] = value
		volume_label.text = "Volume  %d%%" % roundi(value * 100.0)
		_apply_audio_settings()
		_save_settings()
	)
	audio_panel.add_child(volume)
	audio_panel.add_child(_button("SOUND  " + ("ON" if bool(_settings["sound_enabled"]) else "OFF"), func() -> void:
		_settings["sound_enabled"] = not bool(_settings["sound_enabled"])
		_save_settings()
		_show_settings()
	))
	var play_panel := _panel(page)
	play_panel.add_child(_label("GAMEPLAY", 22, ThemePalette.ACCENT_CYAN))
	play_panel.add_child(_button("HAPTICS  " + ("ON" if bool(_settings["haptics_enabled"]) else "OFF"), func() -> void:
		_settings["haptics_enabled"] = not bool(_settings["haptics_enabled"])
		HapticsManager.set_haptics_enabled(bool(_settings["haptics_enabled"]))
		_save_settings()
		_show_settings()
	))
	page.add_child(_button("RESTORE DEFAULTS", Callable(self, "_reset_settings")))
	_add_flexible_space(page)

func _show_player_profile() -> void:
	var page := _clear_page()
	_add_back_button(page, Callable(self, "_show_settings"))
	_add_heading(page, "PLAYER IDENTITY", "Choose your avatar", "Pick a portrait and a player name.")
	_selected_avatar_id = PlayerProfile.avatar_id
	_profile_avatar_buttons.clear()

	var preview_row := HBoxContainer.new()
	preview_row.alignment = BoxContainer.ALIGNMENT_CENTER
	preview_row.add_theme_constant_override("separation", 16)
	page.add_child(preview_row)
	var preview := TextureRect.new()
	preview.custom_minimum_size = Vector2(112, 112)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.texture = PlayerProfile.get_avatar_texture(_selected_avatar_id)
	preview.name = "ProfilePreview"
	preview_row.add_child(preview)
	var preview_copy := VBoxContainer.new()
	preview_copy.alignment = BoxContainer.ALIGNMENT_CENTER
	preview_copy.add_child(_label(PlayerProfile.get_avatar_name(_selected_avatar_id), 20, ThemePalette.ACCENT_CYAN))
	preview_copy.add_child(_label("PLAYER AVATAR", 12, ThemePalette.TEXT_MUTED))
	preview_row.add_child(preview_copy)

	page.add_child(_label("PLAYER NAME", 13, ThemePalette.TEXT_MUTED))
	_profile_name_input = LineEdit.new()
	_profile_name_input.text = PlayerProfile.display_name
	_profile_name_input.placeholder_text = "Enter your player name"
	_profile_name_input.max_length = 16
	_profile_name_input.custom_minimum_size.y = 54
	page.add_child(_profile_name_input)

	page.add_child(_label("SELECT AVATAR", 14, ThemePalette.TEXT_MUTED))
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 10)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(grid)

	for avatar in PlayerProfile.get_avatar_catalog():
		var avatar_id: String = str(avatar["id"])
		var card := Button.new()
		card.custom_minimum_size = Vector2(0, 112)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.focus_mode = Control.FOCUS_NONE
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		var content := VBoxContainer.new()
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content.alignment = BoxContainer.ALIGNMENT_CENTER
		content.add_theme_constant_override("separation", 4)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(content)
		var portrait := TextureRect.new()
		portrait.custom_minimum_size = Vector2(58, 58)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.texture = PlayerProfile.get_avatar_texture(avatar_id)
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(portrait)
		var name_label := _label(str(avatar["name"]), 11, ThemePalette.TEXT_PRIMARY)
		content.add_child(name_label)
		card.pressed.connect(Callable(self, "_select_profile_avatar").bind(avatar_id))
		_profile_avatar_buttons[avatar_id] = card
		grid.add_child(card)

	_refresh_profile_avatar_buttons()
	var save_button := _button("SAVE PROFILE", Callable(self, "_save_player_profile"), true)
	save_button.custom_minimum_size.y = 60
	page.add_child(save_button)

func _select_profile_avatar(avatar_id: String) -> void:
	if not PlayerProfile.is_valid_avatar(avatar_id):
		return
	_selected_avatar_id = avatar_id
	_refresh_profile_avatar_buttons()
	for child in _page.get_children():
		if child is HBoxContainer:
			for item in child.get_children():
				if item is TextureRect and item.name == "ProfilePreview":
					item.texture = PlayerProfile.get_avatar_texture(_selected_avatar_id)
				elif item is VBoxContainer and item.get_child_count() > 0 and item.get_child(0) is Label:
					(item.get_child(0) as Label).text = PlayerProfile.get_avatar_name(_selected_avatar_id)

func _refresh_profile_avatar_buttons() -> void:
	for avatar_id in _profile_avatar_buttons.keys():
		var button: Button = _profile_avatar_buttons[avatar_id]
		var selected: bool = str(avatar_id) == _selected_avatar_id
		var border: Color = ThemePalette.ACCENT_CYAN if selected else ThemePalette.TABLE_BORDER_EMERALD
		var fill: Color = Color("#17313A") if selected else ThemePalette.SURFACE_CHARCOAL
		button.add_theme_stylebox_override("normal", ThemePalette.create_button_style(fill, border, 14))
		button.add_theme_stylebox_override("hover", ThemePalette.create_button_style(fill.lightened(0.1), ThemePalette.ACCENT_CYAN, 14))

func _save_player_profile() -> void:
	var requested_name: String = _profile_name_input.text if is_instance_valid(_profile_name_input) else PlayerProfile.display_name
	PlayerProfile.set_profile(requested_name, _selected_avatar_id)
	_show_settings()

func _reset_settings() -> void:
	_settings = {"master_volume": 0.8, "sound_enabled": true, "haptics_enabled": true}
	_save_settings()
	_apply_audio_settings()
	_show_settings()

func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) == OK:
		_settings["master_volume"] = clampf(float(config.get_value("audio", "master_volume", 0.8)), 0.0, 1.0)
		_settings["sound_enabled"] = bool(config.get_value("audio", "sound_enabled", true))
		_settings["haptics_enabled"] = bool(config.get_value("gameplay", "haptics_enabled", true))
		_selected_difficulty = clampi(int(config.get_value("gameplay", "ai_difficulty", AIController.Difficulty.STANDARD)), AIController.Difficulty.CASUAL, AIController.Difficulty.MASTER)
	_apply_audio_settings()
	HapticsManager.set_haptics_enabled(bool(_settings["haptics_enabled"]))

func _save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("audio", "master_volume", _settings["master_volume"])
	config.set_value("audio", "sound_enabled", _settings["sound_enabled"])
	config.set_value("gameplay", "haptics_enabled", _settings["haptics_enabled"])
	config.set_value("gameplay", "ai_difficulty", _selected_difficulty)
	config.save(SETTINGS_PATH)

func _apply_audio_settings() -> void:
	var master_index := AudioServer.get_bus_index("Master")
	if master_index >= 0:
		AudioServer.set_bus_mute(master_index, not bool(_settings["sound_enabled"]))
		var volume: float = float(_settings["master_volume"])
		AudioServer.set_bus_volume_db(master_index, linear_to_db(maxf(volume, 0.001)))

func _show_rules_help() -> void:
	var page := _clear_page()
	_add_back_button(page)
	_add_heading(page, "RULEBOOK", "How to play 29", "Standard four-player rules")

	var rules := _panel(page)
	_add_rule_section(rules, "Rank of cards",
		"The Jack card has the highest rank. The next-highest rank is the 9 card, followed by Ace, 10, King, Queen, 8 and 7 (lowest). Once the trump suit has been declared, cards in the trump suit outrank all other cards.")

	_add_rule_section(rules, "Objective",
		"The objective is to be the first team to reach 6 game points. A team that reaches −6 game points loses.")

	_add_rule_section(rules, "Deal",
		"A random player is chosen to be the dealer. Each player is dealt a hand of 4 cards from a deck containing only A, K, Q, J, 10, 9, 8 and 7 of each suit. Everyone gets 4 more cards after bidding and the Double/Redouble decision.")

	_add_rule_section(rules, "Bid",
		"Starting with the player to the dealer's left and proceeding clockwise around the table, each player places a bid. The bid is a guess at how many points they think their team can take. Players may choose to pass instead of bidding. If not passing, they must bid at least 15, up to a maximum of 28.")

	_add_rule_paragraph(rules,
		"If one player makes a bid, the next player must bid higher than that or pass. Bidding continues either until a player bids 28 or until 3 consecutive players pass. If a bid has already been made, the passes end the bidding and the highest bid wins. If the first three players pass before anyone has bid, the dealer is forced to bid 15.")

	_add_rule_section(rules, "Choosing trump",
		"The player who bid highest chooses the trump suit. Cards in the trump suit outrank cards of all other suits. When the trump suit is chosen, it remains hidden from everyone. It is known only to the player who chose it and is revealed later in the game.")

	_add_rule_section(rules, "Double / redouble",
		"After the bid has been won and trump has been chosen, either player on the defending team may call Double before the remaining cards are dealt. A Double makes the hand worth 2 game points instead of 1. In response, either player on the declaring team may call Redouble, making the hand worth 4 game points instead of 2.")

	_add_rule_section(rules, "Second deal",
		"After the Double/Redouble decision is complete, 4 more cards are dealt to each player, for a total of 8 cards in hand.")

	_add_rule_section(rules, "Play",
		"The player to the dealer's left starts the trick by playing any card from their hand. Play continues in clockwise order until 4 cards are in the middle pile. You must play a card of the same suit as the lead card if you have one.")

	_add_rule_paragraph(rules,
		"The trick is taken by whoever played the highest card with the same suit as the lead card. The Jack is worth 3 points and the 9 is worth 2 points. Ace and 10 are worth 1 point each. Other cards are not counted. For example, a pile containing 1 Jack, 2 Aces and a 7 is worth 5 points. The trick-taker receives the points in the pile. The team that takes the last trick gets an extra point, so the total is always 29. The trick winner starts the next trick.")

	_add_rule_paragraph(rules,
		"As soon as a player cannot play a card with the same suit as the lead card, the trump suit is declared immediately. That player may play any other card in their hand. Even after trump is declared, players must always follow the lead suit if they have one. Each trick is normally won by the highest card of the lead suit. If one or more trump cards are played, the highest trump wins instead.")

	_add_rule_section(rules, "TRAM — The rest are mine",
		"When you lead a trick and every card you hold is a sure winner, you may call TRAM to take all remaining tricks at once. This is the case when each of your cards is the highest card left in its suit and either all your cards are trumps or no other player has a trump left.")

	_add_rule_paragraph(rules,
		"TRAM is not offered on the first or last trick. If you can only win every trick by playing your cards in the right order — for example, by drawing out the last trumps first — the button does not appear, so play the tricks out.")

	_add_rule_section(rules, "Score",
		"After each hand, scores are calculated for each team by adding up the teammates' card points. The team that took the last trick gets an extra point so that the total is 29. The player who chose trump is part of the declaring team. The other team is the defending team.")

	_add_rule_paragraph(rules,
		"If the declaring team makes at least the number of points they bid, they receive 1 game point. Otherwise, they lose 1 game point. The defending team does not score game points. Double changes the result to +2 or −2; Redouble changes it to +4 or −4.")

	_add_rule_section(rules, "Royal Pair",
		"The King and Queen of the trump suit are called the Royal Pair. After trump has been declared, the player who holds both cards in their hand can announce the Pair immediately after they or their partner wins a trick. It is possible that no one holds the Royal Pair, in which case this rule is never active.")

	_add_rule_paragraph(rules,
		"Announcing the Royal Pair affects the requirements for the bid. If a member of the declaring team announces it, their bid is reduced by 4 points, to a minimum of 15. If a member of the defending team announces it, 4 points are added to the bid, up to a maximum of 28.")

	_add_rule_section(rules, "Seventh card — optional variant",
		"The Seventh Card option is not enabled in the standard game. In games where it is allowed, the high bidder may choose trump to be determined by the suit of the seventh card dealt to them. This seventh card is kept out of their hand and may not be played until they cannot follow suit during a trick. It cannot be used to lead a trick unless it is the only card the bidder has left.")

	_add_rule_paragraph(rules,
		"If the Seventh Card option is used, trump-suit cards already in your hand do not have the power to trump until the trump suit is declared. Do not expect a trump-suit card to win a trick while trump is hidden. When you play the seventh card, trump is declared automatically. Trump is also declared if another player cannot follow suit, as usual.")

	_add_rule_paragraph(rules,
		"When trump is declared, the seventh card is moved into the declarer's hand. It may then be played according to the usual rules.")

	_add_rule_section(rules, "Game end",
		"The first team to reach 6 game points wins. If a team reaches −6 game points, it loses.")

	_add_flexible_space(page)

func _add_rule_section(parent: VBoxContainer, heading_text: String, body_text: String) -> void:
	var heading := _label(heading_text, 21, ThemePalette.ACCENT_CYAN)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	parent.add_child(heading)
	_add_rule_paragraph(parent, body_text)

func _add_rule_paragraph(parent: VBoxContainer, body_text: String) -> void:
	var body := _label(body_text, 16, ThemePalette.TEXT_PRIMARY)
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(body)

func _on_player_view_updated(view: Dictionary) -> void:
	var p: int = int(view.get("phase", -1))
	if _in_multiplayer_lobby and not MultiplayerManager.is_offline_solo and p != GameState.Phase.WAITING_FOR_PLAYERS and p != GameState.Phase.MATCH_OVER:
		_in_multiplayer_lobby = false
		_open_gameplay_without_recreating()
		return
	if p != GameState.Phase.MATCH_OVER:
		return
	var revision := int(view.get("state_revision", -1))
	if revision == _results_session_revision:
		return
	_results_session_revision = revision
	# Defer transition slightly to ensure any final trick collection animation
	# on the active table has completed gracefully.
	get_tree().create_timer(1.4).timeout.connect(func() -> void:
		_show_match_results(view.duplicate(true))
	)

func _show_match_results(view: Dictionary) -> void:
	var page := _clear_page()
	var winning_team := int(view.get("winning_team", -1))
	var viewer_seat := int(view.get("viewer_seat", 0))
	var player_team := GameState.get_team(viewer_seat)
	var player_won := winning_team == player_team
	var summary: Dictionary = view.get("last_hand_summary", {})
	var scores: Array = view.get("match_game_points", [0, 0])

	# 1. Hero Header
	var title_text := "🏆 VICTORY!" if player_won else "DEFEAT"
	var subtitle_text := "Congratulations! Your partnership conquered the table!" if player_won else "Defending team claimed victory. Better luck in the next match!"
	var title_color := ThemePalette.ACCENT_WARM_GOLD if player_won else Color("#FF6E6E")
	
	_add_heading(page, "MATCH RESULTS", title_text, subtitle_text)
	
	# 2. Main Match Score Hero Panel
	var hero_panel := _panel(page)
	hero_panel.add_child(_label("FINAL MATCH OUTCOME", 14, ThemePalette.ACCENT_CYAN))

	var team_row := HBoxContainer.new()
	team_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	team_row.add_theme_constant_override("separation", 16)
	hero_panel.add_child(team_row)

	# Team 1 (Blue) Card
	var t1_card := PanelContainer.new()
	t1_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var t1_border := ThemePalette.ACCENT_WARM_GOLD if winning_team == 0 else Color("#1A4B6E")
	t1_card.add_theme_stylebox_override("panel", ThemePalette.create_panel_style(Color("#0B2236"), t1_border, 14, 2))
	var t1_box := VBoxContainer.new()
	t1_box.alignment = BoxContainer.ALIGNMENT_CENTER
	t1_box.add_theme_constant_override("separation", 4)
	t1_card.add_child(t1_box)
	t1_box.add_child(_label("TEAM 1 (BLUE)" + (" 👑" if winning_team == 0 else ""), 13, Color("#64B5F6")))
	t1_box.add_child(_label("%+d" % int(scores[0]), 36, ThemePalette.ACCENT_WARM_GOLD if winning_team == 0 else ThemePalette.TEXT_PRIMARY))
	t1_box.add_child(_label("WINNER" if winning_team == 0 else "RUNNER UP", 11, ThemePalette.TEXT_MUTED))
	team_row.add_child(t1_card)

	# Team 2 (Coral) Card
	var t2_card := PanelContainer.new()
	t2_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var t2_border := ThemePalette.ACCENT_WARM_GOLD if winning_team == 1 else Color("#6E2B2B")
	t2_card.add_theme_stylebox_override("panel", ThemePalette.create_panel_style(Color("#2B1214"), t2_border, 14, 2))
	var t2_box := VBoxContainer.new()
	t2_box.alignment = BoxContainer.ALIGNMENT_CENTER
	t2_box.add_theme_constant_override("separation", 4)
	t2_card.add_child(t2_box)
	t2_box.add_child(_label("TEAM 2 (CORAL)" + (" 👑" if winning_team == 1 else ""), 13, Color("#FF6E6E")))
	t2_box.add_child(_label("%+d" % int(scores[1]), 36, ThemePalette.ACCENT_WARM_GOLD if winning_team == 1 else ThemePalette.TEXT_PRIMARY))
	t2_box.add_child(_label("WINNER" if winning_team == 1 else "RUNNER UP", 11, ThemePalette.TEXT_MUTED))
	team_row.add_child(t2_card)

	# 3. 4 Players Grid with Avatars & Team Indicators
	var roster_panel := _panel(page)
	roster_panel.add_child(_label("TABLE PLAYERS", 14, ThemePalette.ACCENT_CYAN))

	var player_grid := GridContainer.new()
	player_grid.columns = 2
	player_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_grid.add_theme_constant_override("h_separation", 10)
	player_grid.add_theme_constant_override("v_separation", 10)
	roster_panel.add_child(player_grid)

	for rel_seat in range(4):
		var abs_seat := posmod(viewer_seat + rel_seat, 4)
		var team := GameState.get_team(abs_seat)
		var p_profile: Dictionary = PlayerProfile.get_profile() if rel_seat == 0 else PlayerProfile.get_ai_profile(rel_seat)

		var p_card := PanelContainer.new()
		p_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var card_bg := Color("#0F283E") if team == 0 else Color("#38171C")
		var card_edge := Color("#4FA2E8") if team == 0 else Color("#FF6E6E")
		p_card.add_theme_stylebox_override("panel", ThemePalette.create_panel_style(card_bg, card_edge, 10, 1))

		var p_row := HBoxContainer.new()
		p_row.add_theme_constant_override("separation", 8)
		p_card.add_child(p_row)

		var p_avatar := TextureRect.new()
		p_avatar.custom_minimum_size = Vector2(44, 44)
		p_avatar.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		p_avatar.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		p_avatar.texture = PlayerProfile.get_avatar_texture(str(p_profile.get("avatar_id", "byte")))
		p_row.add_child(p_avatar)

		var p_details := VBoxContainer.new()
		p_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p_details.alignment = BoxContainer.ALIGNMENT_CENTER
		var display_str: String = str(p_profile.get("display_name", "Player"))
		if rel_seat == 0:
			display_str += " (You)"
		var p_name := _label(display_str, 14, ThemePalette.TEXT_PRIMARY)
		p_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		p_details.add_child(p_name)
		var team_str: String = "Team 1 (Blue)" if team == 0 else "Team 2 (Coral)"
		var p_team_lbl := _label(team_str, 11, Color("#64B5F6") if team == 0 else Color("#FF6E6E"))
		p_team_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		p_details.add_child(p_team_lbl)
		p_row.add_child(p_details)

		player_grid.add_child(p_card)

	# 4. Final Hand Breakdown Card
	if not summary.is_empty():
		var breakdown_panel := _panel(page)
		breakdown_panel.add_child(_label("FINAL HAND BREAKDOWN", 14, ThemePalette.ACCENT_CYAN))

		var contract_made: bool = bool(summary.get("contract_succeeded", false))
		var bidding_team: int = int(summary.get("bidding_team", 0))
		var target: int = int(summary.get("final_target", 0))
		var captured: int = int(summary.get("bidder_points", 0))
		var defenders: int = int(summary.get("defender_points", 0))
		var delta: int = int(summary.get("game_point_delta", 0))

		var status_str: String = "CONTRACT %s (%+d GAME POINTS)" % ["MADE" if contract_made else "MISSED", delta]
		var status_color := ThemePalette.ACCENT_WARM_GOLD if contract_made else Color("#FF6E6E")
		breakdown_panel.add_child(_label(status_str, 16, status_color))

		var detail_grid := GridContainer.new()
		detail_grid.columns = 2
		detail_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail_grid.add_theme_constant_override("h_separation", 16)
		detail_grid.add_theme_constant_override("v_separation", 4)
		breakdown_panel.add_child(detail_grid)

		detail_grid.add_child(_label("Contract Target:", 13, ThemePalette.TEXT_MUTED))
		detail_grid.add_child(_label("%d Points" % target, 13, ThemePalette.TEXT_PRIMARY))
		detail_grid.add_child(_label("Declaring Team Captured:", 13, ThemePalette.TEXT_MUTED))
		detail_grid.add_child(_label("%d / 29 Points" % captured, 13, ThemePalette.TEXT_PRIMARY))
		detail_grid.add_child(_label("Defending Team Captured:", 13, ThemePalette.TEXT_MUTED))
		detail_grid.add_child(_label("%d / 29 Points" % defenders, 13, ThemePalette.TEXT_PRIMARY))

	# 5. Actions
	_add_flexible_space(page)
	var play_again := _button("PLAY AGAIN", Callable(self, "_show_solo_difficulty"), true)
	play_again.custom_minimum_size.y = 60
	page.add_child(play_again)
	
	var main_menu := _button("MAIN MENU", Callable(self, "_show_main_menu"))
	main_menu.custom_minimum_size.y = 54
	page.add_child(main_menu)
