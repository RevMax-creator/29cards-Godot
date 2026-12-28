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
enum SettingsTab {
	PROFILE = 0,
	AUDIO = 1,
	GAMEPLAY = 2,
	DISPLAY = 3
}
const SHELL_MARGIN_BASE := {"left": 40.0, "top": 14.0, "right": 40.0, "bottom": 20.0}
var _shell_margin: MarginContainer
var _shell_cutout_push: Dictionary = {"top": 0.0, "bottom": 0.0}
## Which screen is showing, for the Android back button: menu | mp | game | other
var _screen: String = "other"

var _settings := {
	"master_volume": 0.8,
	"sound_enabled": true,
	"music_enabled": true,
	"sfx_enabled": true,
	"voice_enabled": true,
	"haptics_enabled": true,
	"hand_layout": "fan"
}
var _active_settings_tab: int = SettingsTab.PROFILE
var _settings_tab_panels: Array[Control] = []
var _settings_tab_buttons: Array[Button] = []
var _settings_refresh_fn: Callable = Callable()
var _active_rules_tab: int = 0
var _rules_tab_panels: Array[Control] = []
var _rules_tab_buttons: Array[Button] = []
var _results_session_revision: int = -1
var _lobby_status_label: Label
var _lobby_seats_label: Label
var _lobby_discovered_box: VBoxContainer
var _join_ip_input: LineEdit
var _join_ssid_input: LineEdit
var _join_pass_input: LineEdit
var _selected_transport: String = "enet"
var _selected_lobby_mode: int = NetworkSession.LobbyMode.TWO_HUMAN_TEAMMATES
var _local_lobby_ready: bool = true
var _in_multiplayer_lobby: bool = false
var _discovered_rooms: Array[Dictionary] = []
enum MpStep {
	CONNECTION = 0,
	ACTION = 1,
	HOST_SETUP = 2,
	JOIN_ROOM = 3,
	LOBBY_ROOM = 4
}
var _mp_step: int = MpStep.CONNECTION
var _mp_status_text: String = ""

func _ready() -> void:
	_load_settings()
	get_viewport().size_changed.connect(_schedule_shell_safe_area)
	get_tree().create_timer(0.35).timeout.connect(_apply_shell_safe_area)
	get_tree().create_timer(1.2).timeout.connect(_apply_shell_safe_area)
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
		# quit_on_go_back is disabled in project settings so back navigates
		# within the app; only the main menu exits.
		match _screen:
			"menu":
				get_tree().quit()
			"mp":
				_mp_step_back()
			_:
				_show_main_menu()

func _clear_page() -> VBoxContainer:
	for child in get_children():
		child.queue_free()
	_page = null
	_screen = "other"

	var background := ColorRect.new()
	background.color = ThemePalette.BG_MIDNIGHT_NAVY
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shell_margin = margin
	_set_shell_margins(_shell_cutout_push)
	add_child(margin)
	_schedule_shell_safe_area()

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

func _apply_shell_safe_area() -> void:
	if not is_instance_valid(_shell_margin) or not is_inside_tree():
		return
	# Only move the page when a camera cutout would cover its text or buttons;
	# the decorative felt frame stays where it is.
	var rects: Array[Rect2] = UiPrefs.get_cutout_rects(get_viewport())
	var push: Dictionary = {"top": 0.0, "bottom": 0.0}
	if not rects.is_empty():
		push = UiPrefs.cutout_push(UiPrefs.collect_content(_shell_margin, []), rects, _shell_cutout_push)
	_shell_cutout_push = push
	_set_shell_margins(push)

func _set_shell_margins(push: Dictionary) -> void:
	if not is_instance_valid(_shell_margin):
		return
	for side in ["left", "top", "right", "bottom"]:
		var base: float = float(SHELL_MARGIN_BASE[side])
		_shell_margin.add_theme_constant_override("margin_" + side, int(round(base + float(push.get(side, 0.0)))))

## Re-checks once the new page's containers have laid out (two frames).
func _schedule_shell_safe_area() -> void:
	if not is_inside_tree():
		return
	get_tree().process_frame.connect(func() -> void:
		if is_inside_tree():
			get_tree().process_frame.connect(_apply_shell_safe_area, CONNECT_ONE_SHOT)
	, CONNECT_ONE_SHOT)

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
	_screen = "menu"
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
	_add_table_felt_backdrop(margin_node)

func _add_table_felt_backdrop(margin_node: Node) -> void:
	# Emerald felt table frame, visible corner suit watermarks, and top-right poker chip yo-yo.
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
	var margin_node: Node = page.get_parent().get_parent()
	_add_table_felt_backdrop(margin_node)

	# 1. Top safe spacing + standalone back arrow + Main Menu player profile pill
	var top_pad := Control.new()
	top_pad.custom_minimum_size = Vector2(0, 44)
	page.add_child(top_pad)

	var nav_row := HBoxContainer.new()
	nav_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_row.alignment = BoxContainer.ALIGNMENT_CENTER
	page.add_child(nav_row)

	var back := Button.new()
	back.text = "‹"
	back.tooltip_text = "Back to main menu"
	back.flat = true
	back.focus_mode = Control.FOCUS_NONE
	back.custom_minimum_size = Vector2(96, 96)
	back.add_theme_font_size_override("font_size", 68)
	back.add_theme_color_override("font_color", ThemePalette.TEXT_PRIMARY)
	back.add_theme_color_override("font_hover_color", ThemePalette.ACCENT_CYAN)
	back.add_theme_color_override("font_pressed_color", ThemePalette.ACCENT_WARM_GOLD)
	back.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	back.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", 0.02, 0.75)
		_show_main_menu()
	)
	nav_row.add_child(back)

	var pill_center := CenterContainer.new()
	pill_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_row.add_child(pill_center)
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
	id_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	id_row.add_child(id_name)

	var nav_right_pad := Control.new()
	nav_right_pad.custom_minimum_size = Vector2(96, 96)
	nav_row.add_child(nav_right_pad)

	# 2. Screen heading
	var heading_box := VBoxContainer.new()
	heading_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading_box.add_theme_constant_override("separation", 6)
	page.add_child(heading_box)

	var eyebrow := _label("SINGLE PLAYER", 24, ThemePalette.ACCENT_CYAN)
	eyebrow.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading_box.add_child(eyebrow)

	var title := _label("Choose Difficulty", 58, ThemePalette.TEXT_PRIMARY)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading_box.add_child(title)

	var subtitle := _label("Select AI opponent bidding and play strength", 28, ThemePalette.TEXT_MUTED)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading_box.add_child(subtitle)

	var header_rule_gap := Control.new()
	header_rule_gap.custom_minimum_size = Vector2(0, 18)
	page.add_child(header_rule_gap)
	page.add_child(_settings_divider())

	_add_flexible_space(page)

	# 3. 3x3 (9-cell) borderless triangle grid: [1,1]=Casual, [1,3]=Standard, [3,2]=Master
	var choices: Array[Dictionary] = [
		{"name": "Casual", "desc": "Relaxed", "icon": "res://src/ui/icons/casual.svg", "value": AIController.Difficulty.CASUAL},
		{"name": "Standard", "desc": "Balanced", "icon": "res://src/ui/icons/standard.svg", "value": AIController.Difficulty.STANDARD},
		{"name": "Master", "desc": "Sharp", "icon": "res://src/ui/icons/master.svg", "value": AIController.Difficulty.MASTER},
	]

	var tri_grid := GridContainer.new()
	tri_grid.columns = 3
	tri_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tri_grid.add_theme_constant_override("h_separation", 20)
	tri_grid.add_theme_constant_override("v_separation", 24)
	page.add_child(tri_grid)

	# 1-indexed positions in 3x3 grid: [1,1] -> idx 0, [1,3] -> idx 2, [3,2] -> idx 7
	var cell_map := {0: choices[0], 2: choices[1], 7: choices[2]}
	for cell_idx in range(9):
		if cell_map.has(cell_idx):
			tri_grid.add_child(_difficulty_tile(cell_map[cell_idx] as Dictionary))
		else:
			var blank := Control.new()
			blank.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			# Row 2 (indices 3..5) provides vertical triangle separation
			blank.custom_minimum_size = Vector2(0, 96 if cell_idx >= 3 and cell_idx <= 5 else 0)
			blank.mouse_filter = Control.MOUSE_FILTER_IGNORE
			tri_grid.add_child(blank)

	_add_flexible_space(page)

	var start := _menu_button("START MATCH", Callable(self, "_start_solo_match"), true, "res://src/ui/icons/play.svg")
	start.custom_minimum_size.y = 108
	page.add_child(start)

	var bottom_pad := Control.new()
	bottom_pad.custom_minimum_size = Vector2(0, 24)
	page.add_child(bottom_pad)

func _difficulty_tile(choice: Dictionary) -> Button:
	var value: int = int(choice["value"])
	var selected: bool = (value == _selected_difficulty)
	var tile := Button.new()
	tile.flat = true
	tile.custom_minimum_size = Vector2(0, 310)
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.focus_mode = Control.FOCUS_NONE

	var sel_bg := StyleBoxFlat.new()
	sel_bg.bg_color = Color(0.08, 0.22, 0.18, 0.55)
	sel_bg.set_corner_radius_all(32)
	var hov_bg := StyleBoxFlat.new()
	hov_bg.bg_color = Color(0.08, 0.18, 0.20, 0.40)
	hov_bg.set_corner_radius_all(32)

	tile.add_theme_stylebox_override("normal", sel_bg if selected else StyleBoxEmpty.new())
	tile.add_theme_stylebox_override("hover", sel_bg if selected else hov_bg)
	tile.add_theme_stylebox_override("pressed", sel_bg)
	tile.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	tile.pressed.connect(Callable(self, "_set_difficulty").bind(value))

	var tvbox := VBoxContainer.new()
	tvbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tvbox.alignment = BoxContainer.ALIGNMENT_CENTER
	tvbox.add_theme_constant_override("separation", 16)
	tvbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(tvbox)

	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(124, 124)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.texture = load(str(choice["icon"])) as Texture2D
	icon.modulate = ThemePalette.ACCENT_WARM_GOLD if selected else ThemePalette.TEXT_MUTED
	tvbox.add_child(icon)

	var name_lbl := _label(str(choice["name"]), 42, ThemePalette.ACCENT_WARM_GOLD if selected else ThemePalette.TEXT_PRIMARY)
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tvbox.add_child(name_lbl)

	var desc_lbl := _label(str(choice["desc"]), 28, ThemePalette.ACCENT_CYAN if selected else ThemePalette.TEXT_MUTED)
	desc_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	desc_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	desc_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tvbox.add_child(desc_lbl)

	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(84, 5)
	bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bar.color = ThemePalette.ACCENT_WARM_GOLD if selected else Color(0, 0, 0, 0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tvbox.add_child(bar)

	return tile

func _set_difficulty(value: int) -> void:
	AudioManager.play_sfx("ui_click", 0.02, 0.75)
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
	_screen = "game"
	add_child(game)
	game.return_to_menu.connect(_show_main_menu)
	_results_session_revision = -1
	MultiplayerManager._broadcast_state_from_host()

func _show_multiplayer_lobby(reset_step: bool = true) -> void:
	_in_multiplayer_lobby = true
	if reset_step:
		_mp_step = MpStep.CONNECTION
		_mp_status_text = ""
		_discovered_rooms.clear()
	_render_multiplayer_step()

func _mp_step_back() -> void:
	AudioManager.play_sfx("ui_click", 0.02, 0.75)
	match _mp_step:
		MpStep.CONNECTION:
			_in_multiplayer_lobby = false
			MultiplayerManager.leave_multiplayer_room()
			_show_main_menu()
		MpStep.ACTION:
			_mp_step = MpStep.CONNECTION
			_mp_status_text = ""
			_render_multiplayer_step()
		MpStep.HOST_SETUP, MpStep.JOIN_ROOM:
			_mp_step = MpStep.ACTION
			_mp_status_text = ""
			_render_multiplayer_step()
		MpStep.LOBBY_ROOM:
			_disconnect_lobby()

func _render_multiplayer_step() -> void:
	var page := _clear_page()
	_screen = "mp"
	var margin_node: Node = page.get_parent().get_parent()
	_add_table_felt_backdrop(margin_node)

	_lobby_discovered_box = null
	_join_ip_input = null
	_join_ssid_input = null
	_join_pass_input = null
	_lobby_seats_label = null

	# 1. Top safe spacing + standalone back arrow + compact player identity pill
	var top_pad := Control.new()
	top_pad.custom_minimum_size = Vector2(0, 44)
	page.add_child(top_pad)

	var nav_row := HBoxContainer.new()
	nav_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_row.alignment = BoxContainer.ALIGNMENT_CENTER
	page.add_child(nav_row)

	var back := Button.new()
	back.text = "‹"
	back.tooltip_text = "Back"
	back.flat = true
	back.focus_mode = Control.FOCUS_NONE
	back.custom_minimum_size = Vector2(96, 96)
	back.add_theme_font_size_override("font_size", 68)
	back.add_theme_color_override("font_color", ThemePalette.TEXT_PRIMARY)
	back.add_theme_color_override("font_hover_color", ThemePalette.ACCENT_CYAN)
	back.add_theme_color_override("font_pressed_color", ThemePalette.ACCENT_WARM_GOLD)
	back.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	back.pressed.connect(Callable(self, "_mp_step_back"))
	nav_row.add_child(back)

	var pill_center := CenterContainer.new()
	pill_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nav_row.add_child(pill_center)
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
	id_name.name = "MultiplayerPlayerName"
	id_name.autowrap_mode = TextServer.AUTOWRAP_OFF
	id_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	id_row.add_child(id_name)

	var nav_right_pad := Control.new()
	nav_right_pad.custom_minimum_size = Vector2(96, 96)
	nav_row.add_child(nav_right_pad)

	# 2. Step Heading
	var step_eyebrow := "STEP 1 OF 3"
	var step_title := "Connection Mode"
	var step_subtitle := "Choose how you want to connect with players"
	match _mp_step:
		MpStep.ACTION:
			step_eyebrow = "STEP 2 OF 3"
			step_title = "Host or Join"
			step_subtitle = "Create a new table or join an existing room"
		MpStep.HOST_SETUP:
			step_eyebrow = "STEP 3 OF 3"
			step_title = "Configure Table"
			step_subtitle = "Select team setup and launch your room"
		MpStep.JOIN_ROOM:
			step_eyebrow = "STEP 3 OF 3"
			step_title = "Join a Room"
			step_subtitle = "Scan nearby rooms or enter a code or IP"
		MpStep.LOBBY_ROOM:
			step_eyebrow = "ROOM LOBBY"
			step_title = "Table Lobby"
			step_subtitle = "Waiting for players to join and ready up"

	var heading_box := VBoxContainer.new()
	heading_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading_box.add_theme_constant_override("separation", 6)
	page.add_child(heading_box)

	var eyebrow := _label(step_eyebrow, 24, ThemePalette.ACCENT_CYAN)
	eyebrow.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading_box.add_child(eyebrow)

	var title := _label(step_title, 58, ThemePalette.TEXT_PRIMARY)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading_box.add_child(title)

	var subtitle := _label(step_subtitle, 28, ThemePalette.TEXT_MUTED)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading_box.add_child(subtitle)

	var header_rule_gap := Control.new()
	header_rule_gap.custom_minimum_size = Vector2(0, 18)
	page.add_child(header_rule_gap)
	page.add_child(_settings_divider())

	var content_gap := Control.new()
	content_gap.custom_minimum_size = Vector2(0, 28)
	page.add_child(content_gap)

	# 3. Step Content Body
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 20)
	page.add_child(body)

	var transports: Array[Dictionary] = MultiplayerManager.get_transport_availability()
	var selected_transport_name := _selected_transport.to_upper()
	for tr in transports:
		if str(tr["id"]) == _selected_transport:
			selected_transport_name = str(tr["name"])
			break

	match _mp_step:
		MpStep.CONNECTION:
			for idx in range(transports.size()):
				var tr: Dictionary = transports[idx]
				var tid: String = str(tr["id"])
				var tname: String = str(tr["name"])
				var tnote: String = str(tr["note"])
				var is_avail: bool = bool(tr["available"])
				var icon_path := "res://src/ui/icons/groups.svg" if tid == "webrtc" else "res://src/ui/icons/play.svg"
				var badge_txt := "Select" if is_avail else "Unavailable"
				var row_btn := _mp_step_row(
					tname,
					tnote,
					icon_path,
					badge_txt,
					is_avail,
					func() -> void:
						if not is_avail:
							_mp_status_text = "%s is unavailable on this device." % tname
							if _lobby_status_label != null and is_instance_valid(_lobby_status_label):
								_lobby_status_label.text = _mp_status_text
							return
						_selected_transport = tid
						_mp_status_text = ""
						_mp_step = MpStep.ACTION
						_render_multiplayer_step()
				)
				body.add_child(row_btn)
				if idx < transports.size() - 1:
					body.add_child(_settings_divider())

		MpStep.ACTION:
			var via_lbl := _label("Connection:  %s" % selected_transport_name, 28, ThemePalette.ACCENT_CYAN)
			via_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			via_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
			body.add_child(via_lbl)
			if _selected_transport == "webrtc":
				var server_lbl := _label("Game server address", 26, ThemePalette.TEXT_PRIMARY)
				server_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
				server_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
				body.add_child(server_lbl)
				var server_input := _mp_text_input("e.g. play.yourdomain.com")
				server_input.text = WebRtcConfig.get_signaling_url()
				server_input.text_changed.connect(func(t: String) -> void: WebRtcConfig.set_signaling_url(t))
				body.add_child(server_input)
			body.add_child(_settings_divider())

			var host_row := _mp_step_row(
				"Create a Room",
				"Configure team setup, host a table, and invite players",
				"res://src/ui/icons/play.svg",
				"Next",
				true,
				func() -> void:
					_mp_status_text = ""
					_mp_step = MpStep.HOST_SETUP
					_render_multiplayer_step()
			)
			body.add_child(host_row)
			body.add_child(_settings_divider())

			var join_row := _mp_step_row(
				"Join a Room",
				"Scan nearby tables or connect with a room code / IP",
				"res://src/ui/icons/groups.svg",
				"Next",
				true,
				func() -> void:
					_mp_status_text = ""
					_discovered_rooms.clear()
					_mp_step = MpStep.JOIN_ROOM
					_render_multiplayer_step()
			)
			body.add_child(join_row)
			body.add_child(_settings_divider())

			var change_row := _mp_step_row(
				"Change Connection Mode",
				"Pick a different way to connect",
				"res://src/ui/icons/settings.svg",
				"Back",
				true,
				func() -> void:
					_mp_status_text = ""
					_mp_step = MpStep.CONNECTION
					_render_multiplayer_step()
			)
			body.add_child(change_row)

		MpStep.HOST_SETUP:
			var via_lbl := _label("Hosting via %s" % selected_transport_name, 28, ThemePalette.ACCENT_CYAN)
			via_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			via_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
			body.add_child(via_lbl)
			body.add_child(_settings_divider())

			var mode_choices := [
				{"id": NetworkSession.LobbyMode.FOUR_HUMAN, "label": "4 Human Players", "desc": "All four seats played by live players"},
				{"id": NetworkSession.LobbyMode.TWO_HUMAN_TEAMMATES, "label": "2 Human Teammates vs 2 AI", "desc": "Partner up with a friend against two AI bots"},
				{"id": NetworkSession.LobbyMode.TWO_HUMAN_OPPONENTS, "label": "2 Human Opponents + AI Teammates", "desc": "Play head-to-head with AI partners"},
			]
			for idx in range(mode_choices.size()):
				var mc: Dictionary = mode_choices[idx]
				var mid: int = int(mc["id"])
				var is_msel: bool = (mid == _selected_lobby_mode)
				var mrow := _mp_step_row(
					str(mc["label"]),
					str(mc["desc"]),
					"res://src/ui/icons/single_player.svg" if is_msel else "res://src/ui/icons/groups.svg",
					"Selected" if is_msel else "Choose",
					true,
					func() -> void:
						_selected_lobby_mode = mid
						_render_multiplayer_step(),
					is_msel
				)
				body.add_child(mrow)
				if idx < mode_choices.size() - 1:
					body.add_child(_settings_divider())

			var host_spacer := Control.new()
			host_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
			body.add_child(host_spacer)

			var create_btn := _menu_button("Create Room", Callable(self, "_host_room"), true, "res://src/ui/icons/play.svg")
			create_btn.custom_minimum_size.y = 104
			create_btn.add_theme_font_size_override("font_size", 34)
			body.add_child(create_btn)

		MpStep.JOIN_ROOM:
			var via_lbl := _label("Joining via %s" % selected_transport_name, 28, ThemePalette.ACCENT_CYAN)
			via_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			via_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
			body.add_child(via_lbl)

			if _selected_transport == "hotspot" and Engine.has_singleton("LocalHotspot"):
				_join_ssid_input = _mp_text_input("Hotspot name (shown on the host)")
				body.add_child(_join_ssid_input)
				_join_pass_input = _mp_text_input("Hotspot password")
				body.add_child(_join_pass_input)

			var join_hint := "Room Code (WebRTC) or Host IP (LAN / Hotspot)"
			match _selected_transport:
				"webrtc":
					join_hint = "Room Code from the host"
				"hotspot":
					join_hint = "Or: Host IP (manual hotspot)"
				"wifi_direct", "nearby":
					join_hint = "Tap Scan Nearby to find the table"
				_:
					join_hint = "Host IP (or tap Scan Nearby)"
			_join_ip_input = _mp_text_input(join_hint)
			body.add_child(_join_ip_input)

			var join_btns := HBoxContainer.new()
			join_btns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			join_btns.add_theme_constant_override("separation", 16)
			body.add_child(join_btns)

			var scan_btn := _menu_button("Scan Nearby", Callable(self, "_scan_nearby_rooms"), false, "res://src/ui/icons/info.svg")
			scan_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			scan_btn.custom_minimum_size.y = 94
			scan_btn.add_theme_font_size_override("font_size", 30)
			join_btns.add_child(scan_btn)

			var conn_btn := _menu_button("Connect", Callable(self, "_join_room"), true, "res://src/ui/icons/play.svg")
			conn_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			conn_btn.custom_minimum_size.y = 94
			conn_btn.add_theme_font_size_override("font_size", 30)
			join_btns.add_child(conn_btn)

			body.add_child(_settings_divider())

			var nearby_hdr := _label("Discovered Rooms", 28, ThemePalette.ACCENT_WARM_GOLD)
			nearby_hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			nearby_hdr.autowrap_mode = TextServer.AUTOWRAP_OFF
			body.add_child(nearby_hdr)

			var disc_scroll := ScrollContainer.new()
			disc_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			disc_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
			disc_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
			body.add_child(disc_scroll)

			_lobby_discovered_box = VBoxContainer.new()
			_lobby_discovered_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_lobby_discovered_box.add_theme_constant_override("separation", 12)
			disc_scroll.add_child(_lobby_discovered_box)

		MpStep.LOBBY_ROOM:
			var seats_hdr := _label("Table Seats", 30, ThemePalette.ACCENT_CYAN)
			seats_hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			seats_hdr.autowrap_mode = TextServer.AUTOWRAP_OFF
			body.add_child(seats_hdr)
			body.add_child(_settings_divider())

			var snap: Dictionary = MultiplayerManager.latest_lobby_snapshot
			var seat_items: Array = []
			if not snap.is_empty() and snap.has("seats"):
				seat_items = snap["seats"]
			else:
				for s in MultiplayerManager.get_lobby_seat_summary():
					var idx_s: int = int(s["seat"])
					seat_items.append({"seat": idx_s, "team": idx_s % 2, "status": -1, "raw_status": str(s["status"]), "name": "", "ready": false})

			for s_idx in range(seat_items.size()):
				var s: Dictionary = seat_items[s_idx]
				var seat_num: int = int(s.get("seat", s_idx)) + 1
				var team_num: int = int(s.get("team", s_idx % 2)) + 1
				var st_val: int = int(s.get("status", -1))
				var sname: String = str(s.get("name", ""))
				var tag := "OPEN"
				var is_ready := false
				if st_val == -1:
					tag = str(s.get("raw_status", "OPEN"))
					is_ready = (tag == "HOST" or tag == "READY")
				elif st_val == NetworkSession.SeatStatus.AI:
					tag = "AI"
					is_ready = true
				elif st_val == NetworkSession.SeatStatus.HUMAN:
					is_ready = bool(s.get("ready", false))
					tag = "READY" if is_ready else "NOT READY"
				elif st_val == NetworkSession.SeatStatus.SUSPENDED:
					tag = "RECONNECTING"
				var disp_name := sname if not sname.is_empty() else ("AI Player" if tag == "AI" else ("Host" if tag == "HOST" else "Waiting for player..."))
				var seat_row := _mp_step_row(
					"Seat %d  •  %s" % [seat_num, disp_name],
					"Team %d" % team_num,
					"res://src/ui/icons/single_player.svg" if tag != "AI" else "res://src/ui/icons/difficulty.svg",
					tag,
					is_ready,
					Callable(),
					is_ready and tag != "AI"
				)
				seat_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
				body.add_child(seat_row)
				if s_idx < seat_items.size() - 1:
					body.add_child(_settings_divider())

			var lobby_spacer := Control.new()
			lobby_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
			body.add_child(lobby_spacer)

			var lobby_actions := HBoxContainer.new()
			lobby_actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lobby_actions.add_theme_constant_override("separation", 16)
			body.add_child(lobby_actions)

			var ready_btn := _menu_button("Ready: " + ("ON" if _local_lobby_ready else "OFF"), Callable(self, "_toggle_lobby_ready"), false)
			ready_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			ready_btn.custom_minimum_size.y = 98
			ready_btn.add_theme_font_size_override("font_size", 32)
			lobby_actions.add_child(ready_btn)

			if MultiplayerManager.is_authoritative_host:
				var start_btn := _menu_button("Start Match", Callable(self, "_start_multiplayer_match"), true, "res://src/ui/icons/play.svg")
				start_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				start_btn.custom_minimum_size.y = 98
				start_btn.add_theme_font_size_override("font_size", 32)
				lobby_actions.add_child(start_btn)

			var leave_btn := Button.new()
			leave_btn.text = "Leave Room"
			leave_btn.focus_mode = Control.FOCUS_NONE
			leave_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			leave_btn.custom_minimum_size = Vector2(340, 74)
			leave_btn.add_theme_font_size_override("font_size", 28)
			leave_btn.add_theme_color_override("font_color", ThemePalette.DANGER_ROSE)
			var leave_norm := ThemePalette.create_button_style(Color(0.20, 0.06, 0.09, 0.45), Color(0.88, 0.32, 0.38, 0.55), 37)
			leave_norm.set_border_width_all(1)
			leave_norm.shadow_size = 0
			leave_btn.add_theme_stylebox_override("normal", leave_norm)
			leave_btn.add_theme_stylebox_override("hover", leave_norm)
			leave_btn.add_theme_stylebox_override("pressed", leave_norm)
			leave_btn.pressed.connect(Callable(self, "_disconnect_lobby"))
			body.add_child(leave_btn)

	# 4. Persistent Footer Status Line (hidden when empty to avoid dead bottom gap)
	_lobby_status_label = _label(_mp_status_text, 26, ThemePalette.ACCENT_CYAN if not _mp_status_text.is_empty() else ThemePalette.TEXT_MUTED)
	_lobby_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lobby_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lobby_status_label.visible = not _mp_status_text.is_empty()
	page.add_child(_lobby_status_label)

	var bottom_pad := Control.new()
	bottom_pad.custom_minimum_size = Vector2(0, 14)
	page.add_child(bottom_pad)

func _mp_text_input(placeholder: String) -> LineEdit:
	var input := LineEdit.new()
	input.placeholder_text = placeholder
	input.custom_minimum_size.y = 92
	input.add_theme_font_size_override("font_size", 30)
	var input_style := ThemePalette.create_panel_style(Color(0.06, 0.11, 0.16, 0.85), ThemePalette.TABLE_BORDER_EMERALD, 18, 2)
	input_style.content_margin_left = 20
	input_style.content_margin_right = 20
	input.add_theme_stylebox_override("normal", input_style)
	input.add_theme_stylebox_override("focus", ThemePalette.create_panel_style(Color(0.06, 0.12, 0.18, 0.95), ThemePalette.ACCENT_CYAN, 18, 2))
	return input

func _mp_show_status(text: String) -> void:
	_mp_status_text = text
	if _lobby_status_label != null and is_instance_valid(_lobby_status_label):
		_lobby_status_label.text = _mp_status_text
		_lobby_status_label.visible = true

func _mp_step_row(title_text: String, subtitle_text: String, icon_path: String, badge_text: String, enabled: bool, callback: Callable, highlighted: bool = false) -> Button:
	var btn := Button.new()
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 138)
	var hover_bg := StyleBoxFlat.new()
	hover_bg.bg_color = Color(0.08, 0.16, 0.22, 0.45)
	hover_bg.set_corner_radius_all(16)
	btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("hover", hover_bg)
	btn.add_theme_stylebox_override("pressed", hover_bg)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", 0.02, 0.75)
		callback.call()
	)

	var hbox := HBoxContainer.new()
	hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hbox.add_theme_constant_override("separation", 20)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(hbox)

	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(42, 42)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.texture = load(icon_path) as Texture2D
	icon.modulate = ThemePalette.ACCENT_WARM_GOLD if highlighted else (ThemePalette.ACCENT_CYAN if enabled else ThemePalette.TEXT_MUTED)
	hbox.add_child(icon)

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_col.add_theme_constant_override("separation", 6)
	text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(text_col)

	var lbl := _label(title_text, 34, ThemePalette.ACCENT_WARM_GOLD if highlighted else (ThemePalette.TEXT_PRIMARY if enabled else ThemePalette.TEXT_MUTED))
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(lbl)

	var sub := _label(subtitle_text, 24, ThemePalette.TEXT_MUTED)
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(sub)

	var pill := PanelContainer.new()
	pill.custom_minimum_size = Vector2(156, 54)
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p_bg := ThemePalette.TABLE_FELT_EMERALD if highlighted else (Color(0.06, 0.16, 0.20, 0.80) if enabled else Color(0.08, 0.11, 0.16, 0.70))
	var p_bd := ThemePalette.ACCENT_WARM_GOLD if highlighted else (ThemePalette.ACCENT_CYAN if enabled else Color(0.28, 0.34, 0.42, 0.65))
	var pst := ThemePalette.create_panel_style(p_bg, p_bd, 27, 2 if highlighted else 1)
	pst.content_margin_left = 14
	pst.content_margin_right = 14
	pill.add_theme_stylebox_override("panel", pst)
	hbox.add_child(pill)

	var pill_lbl := _label(badge_text, 24, ThemePalette.ACCENT_WARM_GOLD if highlighted else (ThemePalette.ACCENT_CYAN if enabled else ThemePalette.TEXT_MUTED))
	pill_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pill_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pill_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	pill_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(pill_lbl)

	return btn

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
		parts.append("Seat %d (Team %d): %s" % [int(s["seat"]) + 1, (int(s["seat"]) % 2) + 1, str(s["status"])])
	return "\n".join(parts)

func _host_room() -> void:
	if _selected_transport == "webrtc" and not WebRtcConfig.is_signaling_configured():
		_mp_show_status("Enter the game server address first (Change Connection Mode > Internet P2P).")
		return
	_local_lobby_ready = true
	_mp_status_text = ""
	var err: Error = MultiplayerManager.host_room_with_transport(_selected_transport, {"lobby_mode": _selected_lobby_mode})
	if err == OK:
		# Keep any room code / host IP the transport already reported.
		if _mp_status_text.is_empty():
			_mp_status_text = "Room created. Waiting for players to join..."
		_mp_step = MpStep.LOBBY_ROOM
		_render_multiplayer_step()
	else:
		_mp_status_text = "Could not create room. Please try again."
		if _lobby_status_label != null and is_instance_valid(_lobby_status_label):
			_lobby_status_label.text = _mp_status_text
			_lobby_status_label.visible = true

func _toggle_lobby_ready() -> void:
	_local_lobby_ready = not _local_lobby_ready
	MultiplayerManager.set_local_ready(_local_lobby_ready)
	_render_multiplayer_step()

func _start_multiplayer_match() -> void:
	if not MultiplayerManager.is_authoritative_host or MultiplayerManager.authoritative_state == null:
		_mp_status_text = "Create a room first before starting."
		if _lobby_status_label != null and is_instance_valid(_lobby_status_label):
			_lobby_status_label.text = _mp_status_text
			_lobby_status_label.visible = true
		return
	if not MultiplayerManager.can_start_multiplayer_match():
		_mp_status_text = "Waiting for all required human players to join and mark Ready."
		if _lobby_status_label != null and is_instance_valid(_lobby_status_label):
			_lobby_status_label.text = _mp_status_text
			_lobby_status_label.visible = true
		return
	_in_multiplayer_lobby = false
	MultiplayerManager.start_multiplayer_match(_selected_difficulty)
	_open_gameplay_without_recreating()

func _open_gameplay_without_recreating() -> void:
	for child in get_children():
		child.queue_free()
	var game := GAMEPLAY_SCENE.instantiate()
	_screen = "game"
	add_child(game)
	_page = game
	game.return_to_menu.connect(_show_main_menu)
	_results_session_revision = -1
	if not MultiplayerManager.latest_player_view.is_empty():
		game._on_player_view_updated(MultiplayerManager.latest_player_view)

func _scan_nearby_rooms() -> void:
	_discovered_rooms.clear()
	if _lobby_discovered_box != null and is_instance_valid(_lobby_discovered_box):
		for c in _lobby_discovered_box.get_children():
			c.queue_free()
	MultiplayerManager.start_room_discovery(_selected_transport)
	_mp_status_text = "Scanning for nearby tables..."
	if _lobby_status_label != null and is_instance_valid(_lobby_status_label):
		_lobby_status_label.text = _mp_status_text
		_lobby_status_label.visible = true

func _join_room() -> void:
	if _join_ip_input == null or not is_instance_valid(_join_ip_input):
		return
	var target := _join_ip_input.text.strip_edges()
	var ssid := ""
	if _join_ssid_input != null and is_instance_valid(_join_ssid_input):
		ssid = _join_ssid_input.text.strip_edges()
	if _selected_transport == "webrtc" and not WebRtcConfig.is_signaling_configured():
		_mp_show_status("Enter the game server address first (Change Connection Mode > Internet P2P).")
		return
	if target.is_empty() and ssid.is_empty():
		_mp_show_status("Enter a Room Code or Host IP, or tap Scan Nearby.")
		return
	var room_info: Dictionary = {"host_ip": target, "room_code": target.to_upper()}
	if not ssid.is_empty():
		room_info["hotspot_ssid"] = ssid
		room_info["hotspot_passphrase"] = _join_pass_input.text if _join_pass_input != null and is_instance_valid(_join_pass_input) else ""
	var err: Error = MultiplayerManager.join_room_with_transport(_selected_transport, room_info)
	if err == OK:
		_mp_status_text = "Joining the hotspot... Android may ask you to confirm." if not ssid.is_empty() else "Connecting to room..."
	else:
		_mp_status_text = "Could not connect to room. Check the code or IP."
	if _lobby_status_label != null and is_instance_valid(_lobby_status_label):
		_lobby_status_label.text = _mp_status_text
		_lobby_status_label.visible = true

func _disconnect_lobby() -> void:
	MultiplayerManager.leave_multiplayer_room()
	_mp_status_text = ""
	_mp_step = MpStep.ACTION
	_render_multiplayer_step()

func _refresh_lobby_seats() -> void:
	if _in_multiplayer_lobby and _mp_step == MpStep.LOBBY_ROOM:
		_render_multiplayer_step()
	elif _lobby_seats_label != null and is_instance_valid(_lobby_seats_label):
		_lobby_seats_label.text = _format_lobby_seats()

func _on_mp_room_ready(info: Dictionary) -> void:
	if info.has("hotspot_ssid"):
		_mp_status_text = "Hotspot: %s\nPassword: %s\nPlayers: choose Mobile Hotspot > Join a Room and enter these." % [str(info["hotspot_ssid"]), str(info.get("hotspot_passphrase", ""))]
		if info.has("host_ip"):
			_mp_status_text += "\nHost IP: %s" % str(info["host_ip"])
	elif info.has("room_code"):
		_mp_status_text = "Room Code: %s — share with players." % str(info["room_code"])
	elif info.has("room_name"):
		_mp_status_text = str(info["room_name"])
	elif info.has("host_ip"):
		_mp_status_text = "Room ready. Players on the same Wi-Fi can tap Scan Nearby, or enter this IP: %s" % str(info["host_ip"])
	else:
		_mp_status_text = "Room ready. Waiting for players to join..."
	if _lobby_status_label != null and is_instance_valid(_lobby_status_label):
		_lobby_status_label.text = _mp_status_text
		_lobby_status_label.visible = true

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
	var join_btn := _mp_step_row(
		label_txt,
		"Tap to join this table",
		"res://src/ui/icons/play.svg",
		"Join",
		true,
		func() -> void:
			MultiplayerManager.join_room_with_transport(_selected_transport, info)
			_mp_status_text = "Joining %s..." % label_txt
			if _lobby_status_label != null and is_instance_valid(_lobby_status_label):
				_lobby_status_label.text = _mp_status_text
	)
	_lobby_discovered_box.add_child(join_btn)

func _on_mp_joined_room(seat: int) -> void:
	if not MultiplayerManager.is_authoritative_host:
		_mp_status_text = "Joined at Seat %d! Waiting for host to start..." % (seat + 1)
		_mp_step = MpStep.LOBBY_ROOM
		_render_multiplayer_step()
	else:
		_refresh_lobby_seats()

func _on_mp_seat_changed(_seat: int, _is_human: bool) -> void:
	_refresh_lobby_seats()

func _on_mp_lobby_updated(_snap: Dictionary) -> void:
	_refresh_lobby_seats()

func _on_mp_connection_error(desc: String) -> void:
	_mp_status_text = "Connection notice: %s" % desc
	if _lobby_status_label != null and is_instance_valid(_lobby_status_label):
		_lobby_status_label.text = _mp_status_text

func _show_settings() -> void:
	var page := _clear_page()
	var margin_node: Node = page.get_parent().get_parent()
	_add_table_felt_backdrop(margin_node)

	_settings_tab_panels.clear()
	_settings_tab_buttons.clear()

	# 1. Top safe spacing + standalone back arrow (no rectangular box)
	var top_pad := Control.new()
	top_pad.custom_minimum_size = Vector2(0, 44)
	page.add_child(top_pad)

	var nav_row := HBoxContainer.new()
	nav_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(nav_row)
	var back := Button.new()
	back.text = "‹"
	back.tooltip_text = "Back to main menu"
	back.flat = true
	back.focus_mode = Control.FOCUS_NONE
	back.custom_minimum_size = Vector2(96, 96)
	back.add_theme_font_size_override("font_size", 68)
	back.add_theme_color_override("font_color", ThemePalette.TEXT_PRIMARY)
	back.add_theme_color_override("font_hover_color", ThemePalette.ACCENT_CYAN)
	back.add_theme_color_override("font_pressed_color", ThemePalette.ACCENT_WARM_GOLD)
	back.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	back.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", 0.02, 0.75)
		_show_main_menu()
	)
	nav_row.add_child(back)

	# 2. Screen heading
	var heading_box := VBoxContainer.new()
	heading_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading_box.add_theme_constant_override("separation", 6)
	page.add_child(heading_box)
	var eyebrow := _label("PREFERENCES", 24, ThemePalette.ACCENT_CYAN)
	eyebrow.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading_box.add_child(eyebrow)
	var title := _label("Settings", 60, ThemePalette.TEXT_PRIMARY)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading_box.add_child(title)
	var subtitle := _label("Saved automatically on this device", 30, ThemePalette.TEXT_MUTED)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading_box.add_child(subtitle)

	var header_rule_gap := Control.new()
	header_rule_gap.custom_minimum_size = Vector2(0, 18)
	page.add_child(header_rule_gap)
	page.add_child(_settings_divider())

	var content_gap := Control.new()
	content_gap.custom_minimum_size = Vector2(0, 24)
	page.add_child(content_gap)

	# 3. Main Content Area (conditionally renders active tab)
	var content_host := VBoxContainer.new()
	content_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_host.add_theme_constant_override("separation", 20)
	page.add_child(content_host)

	# --- TAB 0: PROFILE ---
	var profile_tab := VBoxContainer.new()
	profile_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	profile_tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	profile_tab.add_theme_constant_override("separation", 24)
	content_host.add_child(profile_tab)

	var prof_sec := _label("Player Profile", 32, ThemePalette.ACCENT_CYAN)
	prof_sec.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	prof_sec.autowrap_mode = TextServer.AUTOWRAP_OFF
	profile_tab.add_child(prof_sec)

	var prof_top_spacer := Control.new()
	prof_top_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	prof_top_spacer.size_flags_stretch_ratio = 0.45
	profile_tab.add_child(prof_top_spacer)

	var profile_hero := VBoxContainer.new()
	profile_hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	profile_hero.alignment = BoxContainer.ALIGNMENT_CENTER
	profile_hero.add_theme_constant_override("separation", 22)
	profile_tab.add_child(profile_hero)

	var profile_portrait := TextureRect.new()
	profile_portrait.custom_minimum_size = Vector2(248, 248)
	profile_portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	profile_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	profile_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	profile_portrait.texture = PlayerProfile.get_avatar_texture()
	profile_hero.add_child(profile_portrait)

	var p_name_lbl := _label(PlayerProfile.display_name, 54, ThemePalette.TEXT_PRIMARY)
	p_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p_name_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	p_name_lbl.clip_text = true
	profile_hero.add_child(p_name_lbl)

	var p_av_lbl := _label(PlayerProfile.get_avatar_name(PlayerProfile.avatar_id), 34, ThemePalette.ACCENT_WARM_GOLD)
	p_av_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p_av_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	profile_hero.add_child(p_av_lbl)

	var p_hint_lbl := _label("Displayed on local and online tables", 26, ThemePalette.TEXT_MUTED)
	p_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p_hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	profile_hero.add_child(p_hint_lbl)

	profile_tab.add_child(_settings_divider())

	var edit_prof_btn := _menu_button("Edit Profile", Callable(self, "_show_player_profile"), true, "res://src/ui/icons/single_player.svg")
	edit_prof_btn.custom_minimum_size.y = 108
	edit_prof_btn.add_theme_font_size_override("font_size", 34)
	profile_tab.add_child(edit_prof_btn)

	var prof_bot_spacer := Control.new()
	prof_bot_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	prof_bot_spacer.size_flags_stretch_ratio = 0.55
	profile_tab.add_child(prof_bot_spacer)

	# --- TAB 1: AUDIO ---
	var audio_tab := VBoxContainer.new()
	audio_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audio_tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	audio_tab.add_theme_constant_override("separation", 12)
	content_host.add_child(audio_tab)

	var audio_sec := _label("Audio Controls", 32, ThemePalette.ACCENT_CYAN)
	audio_sec.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	audio_sec.autowrap_mode = TextServer.AUTOWRAP_OFF
	audio_tab.add_child(audio_sec)

	var vol_box := VBoxContainer.new()
	vol_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vol_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vol_box.alignment = BoxContainer.ALIGNMENT_CENTER
	vol_box.add_theme_constant_override("separation", 16)
	audio_tab.add_child(vol_box)

	var vol_header := HBoxContainer.new()
	vol_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vol_header.add_theme_constant_override("separation", 18)
	vol_box.add_child(vol_header)

	var vol_icon := TextureRect.new()
	vol_icon.custom_minimum_size = Vector2(38, 38)
	vol_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vol_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	vol_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vol_icon.texture = load("res://src/ui/icons/volume_on.svg") as Texture2D
	vol_icon.modulate = ThemePalette.ACCENT_CYAN
	vol_header.add_child(vol_icon)

	var vol_title_col := VBoxContainer.new()
	vol_title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vol_title_col.add_theme_constant_override("separation", 4)
	vol_header.add_child(vol_title_col)

	var vol_title := _label("Master Volume", 36, ThemePalette.TEXT_PRIMARY)
	vol_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	vol_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	vol_title_col.add_child(vol_title)

	var vol_sub := _label("Overall game audio level", 24, ThemePalette.TEXT_MUTED)
	vol_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	vol_sub.autowrap_mode = TextServer.AUTOWRAP_OFF
	vol_title_col.add_child(vol_sub)

	var vol_pct_lbl := _label("%d%%" % roundi(float(_settings["master_volume"]) * 100.0), 34, ThemePalette.ACCENT_WARM_GOLD)
	vol_pct_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vol_pct_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vol_pct_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	vol_header.add_child(vol_pct_lbl)

	var volume := HSlider.new()
	volume.min_value = 0.0
	volume.max_value = 1.0
	volume.step = 0.05
	volume.custom_minimum_size.y = 72
	volume.value = float(_settings["master_volume"])
	var slider_track := StyleBoxFlat.new()
	slider_track.bg_color = Color(0.10, 0.17, 0.24, 0.90)
	slider_track.set_corner_radius_all(8)
	slider_track.content_margin_top = 8
	slider_track.content_margin_bottom = 8
	var slider_fill := StyleBoxFlat.new()
	slider_fill.bg_color = ThemePalette.ACCENT_CYAN
	slider_fill.set_corner_radius_all(8)
	volume.add_theme_stylebox_override("slider", slider_track)
	volume.add_theme_stylebox_override("grabber_area", slider_fill)
	volume.add_theme_stylebox_override("grabber_area_highlight", slider_fill)
	volume.value_changed.connect(func(value: float) -> void:
		_settings["master_volume"] = value
		vol_pct_lbl.text = "%d%%" % roundi(value * 100.0)
		_apply_audio_settings()
		_save_settings()
	)
	vol_box.add_child(volume)

	audio_tab.add_child(_settings_divider())

	var sound_row: Dictionary = _settings_action_row(
		"Sound",
		"Mute or unmute all game audio",
		"res://src/ui/icons/volume_on.svg",
		func() -> void:
			_settings["sound_enabled"] = not bool(_settings["sound_enabled"])
			_apply_audio_settings()
			_save_settings()
			_settings_refresh_fn.call()
	)
	audio_tab.add_child(sound_row["button"] as Button)
	audio_tab.add_child(_settings_divider())

	var music_row: Dictionary = _settings_action_row(
		"Music",
		"Background table soundtrack",
		"res://src/ui/icons/music.svg",
		func() -> void:
			_settings["music_enabled"] = not bool(_settings["music_enabled"])
			_apply_audio_settings()
			_save_settings()
			_settings_refresh_fn.call()
	)
	audio_tab.add_child(music_row["button"] as Button)
	audio_tab.add_child(_settings_divider())

	var sfx_row: Dictionary = _settings_action_row(
		"Sound Effects",
		"Card deals, plays, and UI clicks",
		"res://src/ui/icons/sfx.svg",
		func() -> void:
			_settings["sfx_enabled"] = not bool(_settings["sfx_enabled"])
			_apply_audio_settings()
			_save_settings()
			_settings_refresh_fn.call()
	)
	audio_tab.add_child(sfx_row["button"] as Button)
	audio_tab.add_child(_settings_divider())

	var voice_row: Dictionary = _settings_action_row(
		"Voice",
		"Bid callouts and announcements",
		"res://src/ui/icons/mic.svg",
		func() -> void:
			_settings["voice_enabled"] = not bool(_settings["voice_enabled"])
			_apply_audio_settings()
			_save_settings()
			_settings_refresh_fn.call()
	)
	audio_tab.add_child(voice_row["button"] as Button)

	var audio_bot_spacer := Control.new()
	audio_bot_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	audio_bot_spacer.size_flags_stretch_ratio = 0.35
	audio_tab.add_child(audio_bot_spacer)

	# --- TAB 2: GAMEPLAY ---
	var gameplay_tab := VBoxContainer.new()
	gameplay_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gameplay_tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gameplay_tab.add_theme_constant_override("separation", 24)
	content_host.add_child(gameplay_tab)

	var gp_sec := _label("Gameplay Preferences", 32, ThemePalette.ACCENT_CYAN)
	gp_sec.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	gp_sec.autowrap_mode = TextServer.AUTOWRAP_OFF
	gameplay_tab.add_child(gp_sec)

	var haptics_row: Dictionary = _settings_action_row(
		"Haptics",
		"Vibration feedback on card plays and bids",
		"res://src/ui/icons/haptics.svg",
		func() -> void:
			_settings["haptics_enabled"] = not bool(_settings["haptics_enabled"])
			HapticsManager.set_haptics_enabled(bool(_settings["haptics_enabled"]))
			_save_settings()
			_settings_refresh_fn.call()
	)
	gameplay_tab.add_child(haptics_row["button"] as Button)
	gameplay_tab.add_child(_settings_divider())

	# AI Difficulty 3-way segmented selector
	var diff_block := VBoxContainer.new()
	diff_block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diff_block.size_flags_vertical = Control.SIZE_EXPAND_FILL
	diff_block.alignment = BoxContainer.ALIGNMENT_CENTER
	diff_block.add_theme_constant_override("separation", 22)
	gameplay_tab.add_child(diff_block)

	var diff_header := HBoxContainer.new()
	diff_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diff_header.add_theme_constant_override("separation", 18)
	diff_block.add_child(diff_header)

	var diff_icon := TextureRect.new()
	diff_icon.custom_minimum_size = Vector2(38, 38)
	diff_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	diff_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	diff_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	diff_icon.texture = load("res://src/ui/icons/difficulty.svg") as Texture2D
	diff_icon.modulate = ThemePalette.ACCENT_CYAN
	diff_header.add_child(diff_icon)

	var diff_title_col := VBoxContainer.new()
	diff_title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diff_title_col.add_theme_constant_override("separation", 4)
	diff_header.add_child(diff_title_col)

	var diff_title := _label("AI Difficulty", 36, ThemePalette.TEXT_PRIMARY)
	diff_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	diff_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	diff_title_col.add_child(diff_title)

	var diff_sub := _label("Computer opponent bidding and play strength", 24, ThemePalette.TEXT_MUTED)
	diff_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	diff_sub.autowrap_mode = TextServer.AUTOWRAP_OFF
	diff_title_col.add_child(diff_sub)

	var diff_seg_row := HBoxContainer.new()
	diff_seg_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diff_seg_row.add_theme_constant_override("separation", 14)
	diff_block.add_child(diff_seg_row)

	var diff_seg_buttons: Array[Button] = []
	var diff_defs := [
		{"idx": 0, "name": "Casual", "desc": "Relaxed"},
		{"idx": 1, "name": "Standard", "desc": "Balanced"},
		{"idx": 2, "name": "Master", "desc": "Sharp"},
	]
	for dd in diff_defs:
		var didx: int = int(dd["idx"])
		var dbtn := Button.new()
		dbtn.focus_mode = Control.FOCUS_NONE
		dbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		dbtn.custom_minimum_size = Vector2(0, 112)
		var dvbox := VBoxContainer.new()
		dvbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		dvbox.alignment = BoxContainer.ALIGNMENT_CENTER
		dvbox.add_theme_constant_override("separation", 4)
		dvbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dbtn.add_child(dvbox)

		var dname := _label(str(dd["name"]), 30, ThemePalette.TEXT_PRIMARY)
		dname.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		dname.autowrap_mode = TextServer.AUTOWRAP_OFF
		dname.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dvbox.add_child(dname)

		var ddesc := _label(str(dd["desc"]), 22, ThemePalette.TEXT_MUTED)
		ddesc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ddesc.autowrap_mode = TextServer.AUTOWRAP_OFF
		ddesc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dvbox.add_child(ddesc)

		dbtn.set_meta("dname", dname)
		dbtn.set_meta("ddesc", ddesc)
		dbtn.pressed.connect(func() -> void:
			AudioManager.play_sfx("ui_click", 0.02, 0.75)
			_selected_difficulty = didx
			_save_settings()
			_settings_refresh_fn.call()
		)
		diff_seg_buttons.append(dbtn)
		diff_seg_row.add_child(dbtn)

	gameplay_tab.add_child(_settings_divider())

	# Player Hand Layout 2-way segmented selector (Card Fan vs 4x2 Grid)
	var layout_block := VBoxContainer.new()
	layout_block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout_block.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout_block.alignment = BoxContainer.ALIGNMENT_CENTER
	layout_block.add_theme_constant_override("separation", 18)
	gameplay_tab.add_child(layout_block)

	var layout_header := HBoxContainer.new()
	layout_header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout_header.add_theme_constant_override("separation", 18)
	layout_block.add_child(layout_header)

	var layout_icon := TextureRect.new()
	layout_icon.custom_minimum_size = Vector2(38, 38)
	layout_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	layout_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	layout_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	layout_icon.texture = load("res://src/ui/icons/gamepad.svg") as Texture2D
	layout_icon.modulate = ThemePalette.ACCENT_CYAN
	layout_header.add_child(layout_icon)

	var layout_title_col := VBoxContainer.new()
	layout_title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout_title_col.add_theme_constant_override("separation", 4)
	layout_header.add_child(layout_title_col)

	var layout_title := _label("Card Layout", 36, ThemePalette.TEXT_PRIMARY)
	layout_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	layout_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	layout_title_col.add_child(layout_title)

	var layout_sub := _label("Arrange your hand as a fan or 4×2 grid", 24, ThemePalette.TEXT_MUTED)
	layout_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	layout_sub.autowrap_mode = TextServer.AUTOWRAP_OFF
	layout_title_col.add_child(layout_sub)

	var layout_seg_row := HBoxContainer.new()
	layout_seg_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout_seg_row.add_theme_constant_override("separation", 14)
	layout_block.add_child(layout_seg_row)

	var layout_seg_buttons: Array[Button] = []
	var layout_defs := [
		{"mode": "fan", "name": "Card Fan", "desc": "Curved arc"},
		{"mode": "grid", "name": "4×2 Grid", "desc": "Spaced rows"},
	]
	for ld in layout_defs:
		var lmode: String = str(ld["mode"])
		var lbtn := Button.new()
		lbtn.focus_mode = Control.FOCUS_NONE
		lbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbtn.custom_minimum_size = Vector2(0, 108)
		var lvbox := VBoxContainer.new()
		lvbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		lvbox.alignment = BoxContainer.ALIGNMENT_CENTER
		lvbox.add_theme_constant_override("separation", 4)
		lvbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lbtn.add_child(lvbox)

		var lname := _label(str(ld["name"]), 30, ThemePalette.TEXT_PRIMARY)
		lname.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lname.autowrap_mode = TextServer.AUTOWRAP_OFF
		lname.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lvbox.add_child(lname)

		var ldesc := _label(str(ld["desc"]), 22, ThemePalette.TEXT_MUTED)
		ldesc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ldesc.autowrap_mode = TextServer.AUTOWRAP_OFF
		ldesc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lvbox.add_child(ldesc)

		lbtn.set_meta("lmode", lmode)
		lbtn.set_meta("lname", lname)
		lbtn.set_meta("ldesc", ldesc)
		lbtn.pressed.connect(func() -> void:
			AudioManager.play_sfx("ui_click", 0.02, 0.75)
			_settings["hand_layout"] = lmode
			_save_settings()
			_settings_refresh_fn.call()
		)
		layout_seg_buttons.append(lbtn)
		layout_seg_row.add_child(lbtn)

	gameplay_tab.add_child(_settings_divider())

	var rules_row := HBoxContainer.new()
	rules_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rules_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rules_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rules_row.add_theme_constant_override("separation", 18)
	gameplay_tab.add_child(rules_row)

	var rules_icon := TextureRect.new()
	rules_icon.custom_minimum_size = Vector2(36, 36)
	rules_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rules_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	rules_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rules_icon.texture = load("res://src/ui/icons/info.svg") as Texture2D
	rules_icon.modulate = ThemePalette.TEXT_MUTED
	rules_row.add_child(rules_icon)

	var rules_copy := VBoxContainer.new()
	rules_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rules_copy.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rules_copy.add_theme_constant_override("separation", 6)
	rules_row.add_child(rules_copy)

	var rules_title := _label("Table Rules", 32, ThemePalette.TEXT_PRIMARY)
	rules_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	rules_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	rules_copy.add_child(rules_title)

	var rules_sub := _label("32-card deck (7 to Ace)  •  Bids 15–28  •  Automatic trump reveal  •  Royal Pair (±4)", 24, ThemePalette.TEXT_MUTED)
	rules_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	rules_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rules_copy.add_child(rules_sub)

	var gp_bot_spacer := Control.new()
	gp_bot_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gp_bot_spacer.size_flags_stretch_ratio = 0.45
	gameplay_tab.add_child(gp_bot_spacer)

	# --- TAB 3: DISPLAY ---
	var display_tab := VBoxContainer.new()
	display_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	display_tab.size_flags_vertical = Control.SIZE_EXPAND_FILL
	display_tab.add_theme_constant_override("separation", 24)
	content_host.add_child(display_tab)

	var disp_sec := _label("Display & Accessibility", 32, ThemePalette.ACCENT_CYAN)
	disp_sec.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	disp_sec.autowrap_mode = TextServer.AUTOWRAP_OFF
	display_tab.add_child(disp_sec)

	var cutout_row: Dictionary = _settings_action_row(
		"Avoid Camera Cutout",
		"Keep the table clear of punch-hole cameras.\nTurn off to use the full screen.",
		"res://src/ui/icons/menu.svg",
		func() -> void:
			UiPrefs.avoid_cutout = not UiPrefs.avoid_cutout
			_save_settings()
			_apply_shell_safe_area()
			_settings_refresh_fn.call()
	)
	display_tab.add_child(cutout_row["button"] as Button)
	display_tab.add_child(_settings_divider())

	var size_block := VBoxContainer.new()
	size_block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_block.add_theme_constant_override("separation", 18)
	display_tab.add_child(size_block)

	var size_header := HBoxContainer.new()
	size_header.add_theme_constant_override("separation", 18)
	size_block.add_child(size_header)
	var size_icon := TextureRect.new()
	size_icon.custom_minimum_size = Vector2(38, 38)
	size_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	size_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	size_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size_icon.texture = load("res://src/ui/icons/info.svg") as Texture2D
	size_icon.modulate = ThemePalette.ACCENT_CYAN
	size_header.add_child(size_icon)
	var size_title_col := VBoxContainer.new()
	size_title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_title_col.add_theme_constant_override("separation", 4)
	size_header.add_child(size_title_col)
	var size_title := _label("Bid & Button Size", 36, ThemePalette.TEXT_PRIMARY)
	size_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	size_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	size_title_col.add_child(size_title)
	var size_sub := _label("Bigger bid numbers, game buttons and result screens", 24, ThemePalette.TEXT_MUTED)
	size_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	size_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	size_title_col.add_child(size_sub)

	var size_seg_row := HBoxContainer.new()
	size_seg_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_seg_row.add_theme_constant_override("separation", 14)
	size_block.add_child(size_seg_row)
	var size_seg_buttons: Array[Button] = []
	var size_sample_fonts := [30, 38, 46]
	for sidx in range(3):
		var sbtn := Button.new()
		sbtn.focus_mode = Control.FOCUS_NONE
		sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sbtn.custom_minimum_size = Vector2(0, 124)
		var svbox := VBoxContainer.new()
		svbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		svbox.alignment = BoxContainer.ALIGNMENT_CENTER
		svbox.add_theme_constant_override("separation", 2)
		svbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sbtn.add_child(svbox)
		var ssample := _label("A", int(size_sample_fonts[sidx]), ThemePalette.TEXT_PRIMARY)
		ssample.autowrap_mode = TextServer.AUTOWRAP_OFF
		ssample.mouse_filter = Control.MOUSE_FILTER_IGNORE
		svbox.add_child(ssample)
		var sname := _label(UiPrefs.CONTROL_SIZE_NAMES[sidx], 24, ThemePalette.TEXT_MUTED)
		sname.autowrap_mode = TextServer.AUTOWRAP_OFF
		sname.mouse_filter = Control.MOUSE_FILTER_IGNORE
		svbox.add_child(sname)
		sbtn.set_meta("ssample", ssample)
		sbtn.set_meta("sname", sname)
		var chosen_size: int = sidx
		sbtn.pressed.connect(func() -> void:
			AudioManager.play_sfx("ui_click", 0.02, 0.75)
			UiPrefs.control_size = chosen_size
			_save_settings()
			_settings_refresh_fn.call()
		)
		size_seg_buttons.append(sbtn)
		size_seg_row.add_child(sbtn)

	var disp_bot_spacer := Control.new()
	disp_bot_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	display_tab.add_child(disp_bot_spacer)

	_settings_tab_panels = [profile_tab, audio_tab, gameplay_tab, display_tab]

	var tex_vol_on := load("res://src/ui/icons/volume_on.svg") as Texture2D
	var tex_vol_off := load("res://src/ui/icons/volume_off.svg") as Texture2D

	_settings_refresh_fn = func() -> void:
		volume.set_value_no_signal(float(_settings["master_volume"]))
		vol_pct_lbl.text = "%d%%" % roundi(float(_settings["master_volume"]) * 100.0)
		var snd_on := bool(_settings["sound_enabled"])
		(sound_row["icon"] as TextureRect).texture = tex_vol_on if snd_on else tex_vol_off
		_settings_set_pill(sound_row, "ON" if snd_on else "OFF", snd_on)
		var mus_on := bool(_settings["music_enabled"])
		_settings_set_pill(music_row, "ON" if mus_on else "OFF", mus_on)
		var sfx_on := bool(_settings["sfx_enabled"])
		_settings_set_pill(sfx_row, "ON" if sfx_on else "OFF", sfx_on)
		var voc_on := bool(_settings["voice_enabled"])
		_settings_set_pill(voice_row, "ON" if voc_on else "OFF", voc_on)
		var hap_on := bool(_settings["haptics_enabled"])
		_settings_set_pill(haptics_row, "ON" if hap_on else "OFF", hap_on)
		for i in range(diff_seg_buttons.size()):
			var dbtn: Button = diff_seg_buttons[i]
			var active_d: bool = (i == _selected_difficulty)
			var dbg := ThemePalette.TABLE_FELT_EMERALD if active_d else Color(0.06, 0.11, 0.16, 0.55)
			var dborder := ThemePalette.ACCENT_WARM_GOLD if active_d else Color(0.16, 0.30, 0.28, 0.65)
			var dst := ThemePalette.create_button_style(dbg, dborder, 22)
			dst.set_border_width_all(2 if active_d else 1)
			dst.shadow_size = 0
			dbtn.add_theme_stylebox_override("normal", dst)
			dbtn.add_theme_stylebox_override("hover", dst)
			dbtn.add_theme_stylebox_override("pressed", dst)
			(dbtn.get_meta("dname") as Label).add_theme_color_override("font_color", ThemePalette.ACCENT_WARM_GOLD if active_d else ThemePalette.TEXT_PRIMARY)
			(dbtn.get_meta("ddesc") as Label).add_theme_color_override("font_color", ThemePalette.ACCENT_CYAN if active_d else ThemePalette.TEXT_MUTED)
		_settings_set_pill(cutout_row, "ON" if UiPrefs.avoid_cutout else "OFF", UiPrefs.avoid_cutout)
		for si in range(size_seg_buttons.size()):
			var sbtn: Button = size_seg_buttons[si]
			var active_s: bool = (si == UiPrefs.control_size)
			var sst := ThemePalette.create_button_style(ThemePalette.TABLE_FELT_EMERALD if active_s else Color(0.06, 0.11, 0.16, 0.55), ThemePalette.ACCENT_WARM_GOLD if active_s else Color(0.16, 0.30, 0.28, 0.65), 22)
			sst.set_border_width_all(2 if active_s else 1)
			sst.shadow_size = 0
			sbtn.add_theme_stylebox_override("normal", sst)
			sbtn.add_theme_stylebox_override("hover", sst)
			sbtn.add_theme_stylebox_override("pressed", sst)
			(sbtn.get_meta("ssample") as Label).add_theme_color_override("font_color", ThemePalette.ACCENT_WARM_GOLD if active_s else ThemePalette.TEXT_PRIMARY)
			(sbtn.get_meta("sname") as Label).add_theme_color_override("font_color", ThemePalette.ACCENT_CYAN if active_s else ThemePalette.TEXT_MUTED)
		var current_layout: String = str(_settings.get("hand_layout", "fan"))
		for lbtn in layout_seg_buttons:
			var active_l: bool = (str(lbtn.get_meta("lmode")) == current_layout)
			var lbg := ThemePalette.TABLE_FELT_EMERALD if active_l else Color(0.06, 0.11, 0.16, 0.55)
			var lborder := ThemePalette.ACCENT_WARM_GOLD if active_l else Color(0.16, 0.30, 0.28, 0.65)
			var lst := ThemePalette.create_button_style(lbg, lborder, 22)
			lst.set_border_width_all(2 if active_l else 1)
			lst.shadow_size = 0
			lbtn.add_theme_stylebox_override("normal", lst)
			lbtn.add_theme_stylebox_override("hover", lst)
			lbtn.add_theme_stylebox_override("pressed", lst)
			(lbtn.get_meta("lname") as Label).add_theme_color_override("font_color", ThemePalette.ACCENT_WARM_GOLD if active_l else ThemePalette.TEXT_PRIMARY)
			(lbtn.get_meta("ldesc") as Label).add_theme_color_override("font_color", ThemePalette.ACCENT_CYAN if active_l else ThemePalette.TEXT_MUTED)

	_settings_refresh_fn.call()

	# Understated Restore Defaults pill above bottom tab bar
	var reset_btn := Button.new()
	reset_btn.text = "Restore Defaults"
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	reset_btn.custom_minimum_size = Vector2(360, 74)
	reset_btn.add_theme_font_size_override("font_size", 28)
	reset_btn.add_theme_color_override("font_color", ThemePalette.DANGER_ROSE)
	reset_btn.add_theme_color_override("font_hover_color", Color(1.0, 0.72, 0.76))
	reset_btn.add_theme_color_override("font_pressed_color", ThemePalette.TEXT_PRIMARY)
	var reset_norm := ThemePalette.create_button_style(Color(0.20, 0.06, 0.09, 0.45), Color(0.88, 0.32, 0.38, 0.55), 37)
	reset_norm.set_border_width_all(1)
	reset_norm.shadow_size = 0
	var reset_hov := ThemePalette.create_button_style(Color(0.28, 0.08, 0.12, 0.65), ThemePalette.DANGER_ROSE, 37)
	reset_hov.set_border_width_all(1)
	reset_hov.shadow_size = 0
	reset_btn.add_theme_stylebox_override("normal", reset_norm)
	reset_btn.add_theme_stylebox_override("hover", reset_hov)
	reset_btn.add_theme_stylebox_override("pressed", reset_hov)
	reset_btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", 0.02, 0.75)
		_reset_settings()
	)
	page.add_child(reset_btn)

	var pre_tab_gap := Control.new()
	pre_tab_gap.custom_minimum_size = Vector2(0, 12)
	page.add_child(pre_tab_gap)

	# 4. Persistent Borderless Bottom Tab Bar with top hairline divider
	page.add_child(_settings_divider())

	var tab_row := HBoxContainer.new()
	tab_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_row.add_theme_constant_override("separation", 8)
	page.add_child(tab_row)

	var tab_defs := [
		{"idx": SettingsTab.PROFILE, "label": "Profile", "icon": "res://src/ui/icons/single_player.svg"},
		{"idx": SettingsTab.AUDIO, "label": "Audio", "icon": "res://src/ui/icons/volume_on.svg"},
		{"idx": SettingsTab.GAMEPLAY, "label": "Gameplay", "icon": "res://src/ui/icons/gamepad.svg"},
		{"idx": SettingsTab.DISPLAY, "label": "Display", "icon": "res://src/ui/icons/settings.svg"},
	]
	for td in tab_defs:
		var tidx: int = int(td["idx"])
		var tbtn := Button.new()
		tbtn.flat = true
		tbtn.custom_minimum_size = Vector2(0, 108)
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbtn.focus_mode = Control.FOCUS_NONE
		tbtn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		tbtn.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
		tbtn.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
		tbtn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

		var tvbox := VBoxContainer.new()
		tvbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tvbox.alignment = BoxContainer.ALIGNMENT_CENTER
		tvbox.add_theme_constant_override("separation", 8)
		tvbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tbtn.add_child(tvbox)

		var tbar := ColorRect.new()
		tbar.custom_minimum_size = Vector2(68, 4)
		tbar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		tbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tvbox.add_child(tbar)

		var ticon := TextureRect.new()
		ticon.custom_minimum_size = Vector2(36, 36)
		ticon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ticon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ticon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		ticon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ticon.texture = load(str(td["icon"])) as Texture2D
		tvbox.add_child(ticon)

		var tlbl := _label(str(td["label"]), 26, ThemePalette.TEXT_MUTED)
		tlbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tlbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		tlbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tvbox.add_child(tlbl)

		tbtn.set_meta("tab_bar", tbar)
		tbtn.set_meta("tab_icon", ticon)
		tbtn.set_meta("tab_label", tlbl)
		tbtn.pressed.connect(func() -> void:
			AudioManager.play_sfx("ui_click", 0.02, 0.75)
			_select_settings_tab(tidx)
		)
		_settings_tab_buttons.append(tbtn)
		tab_row.add_child(tbtn)

	var bottom_pad := Control.new()
	bottom_pad.custom_minimum_size = Vector2(0, 12)
	page.add_child(bottom_pad)

	_select_settings_tab(_active_settings_tab)

func _settings_divider() -> ColorRect:
	var div := ColorRect.new()
	div.custom_minimum_size = Vector2(0, 1)
	div.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	div.color = Color(0.11, 0.42, 0.32, 0.48)
	div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return div

func _settings_action_row(title_text: String, subtitle_text: String, icon_path: String, callback: Callable, pill_width: int = 132) -> Dictionary:
	var btn := Button.new()
	btn.flat = true
	btn.focus_mode = Control.FOCUS_NONE
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 118)
	var hover_bg := StyleBoxFlat.new()
	hover_bg.bg_color = Color(0.08, 0.16, 0.22, 0.45)
	hover_bg.set_corner_radius_all(14)
	btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	btn.add_theme_stylebox_override("hover", hover_bg)
	btn.add_theme_stylebox_override("pressed", hover_bg)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", 0.02, 0.75)
		callback.call()
	)

	var hbox := HBoxContainer.new()
	hbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hbox.add_theme_constant_override("separation", 18)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(hbox)

	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2(38, 38)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.texture = load(icon_path) as Texture2D
	hbox.add_child(icon)

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_col.add_theme_constant_override("separation", 4)
	text_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(text_col)

	var lbl := _label(title_text, 36, ThemePalette.TEXT_PRIMARY)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_col.add_child(lbl)

	if not subtitle_text.is_empty():
		var sub_lbl := _label(subtitle_text, 24, ThemePalette.TEXT_MUTED)
		sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		sub_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		sub_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_col.add_child(sub_lbl)

	var pill := PanelContainer.new()
	pill.custom_minimum_size = Vector2(pill_width, 54)
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(pill)

	var pill_lbl := _label("", 24, ThemePalette.TEXT_PRIMARY)
	pill_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pill_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pill_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	pill_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(pill_lbl)

	return {"button": btn, "icon": icon, "label": lbl, "pill": pill, "pill_label": pill_lbl}

func _settings_set_pill(row: Dictionary, text_value: String, active: bool, is_value_pill: bool = false) -> void:
	var icon: TextureRect = row["icon"] as TextureRect
	var pill: PanelContainer = row["pill"] as PanelContainer
	var pill_lbl: Label = row["pill_label"] as Label
	pill_lbl.text = text_value
	icon.modulate = ThemePalette.ACCENT_CYAN if active else ThemePalette.TEXT_MUTED
	var bg: Color
	var border: Color
	var txt_col: Color
	if is_value_pill:
		bg = Color(0.06, 0.22, 0.20, 0.85)
		border = ThemePalette.ACCENT_CYAN
		txt_col = ThemePalette.ACCENT_CYAN
	elif active:
		bg = ThemePalette.TABLE_FELT_EMERALD
		border = ThemePalette.ACCENT_WARM_GOLD
		txt_col = ThemePalette.ACCENT_WARM_GOLD
	else:
		bg = Color(0.08, 0.11, 0.16, 0.85)
		border = Color(0.28, 0.34, 0.42, 0.70)
		txt_col = ThemePalette.TEXT_MUTED
	var st := ThemePalette.create_panel_style(bg, border, 26, 2)
	st.content_margin_left = 14
	st.content_margin_right = 14
	st.content_margin_top = 4
	st.content_margin_bottom = 4
	pill.add_theme_stylebox_override("panel", st)
	pill_lbl.add_theme_color_override("font_color", txt_col)

func _select_settings_tab(tab_idx: int) -> void:
	_active_settings_tab = clampi(tab_idx, SettingsTab.PROFILE, SettingsTab.DISPLAY)
	for i in range(_settings_tab_panels.size()):
		if is_instance_valid(_settings_tab_panels[i]):
			_settings_tab_panels[i].visible = (i == _active_settings_tab)
	for i in range(_settings_tab_buttons.size()):
		var btn: Button = _settings_tab_buttons[i]
		if not is_instance_valid(btn):
			continue
		var selected: bool = (i == _active_settings_tab)
		var tbar: ColorRect = btn.get_meta("tab_bar") as ColorRect
		var ticon: TextureRect = btn.get_meta("tab_icon") as TextureRect
		var tlbl: Label = btn.get_meta("tab_label") as Label
		var col := ThemePalette.ACCENT_WARM_GOLD if selected else ThemePalette.TEXT_MUTED
		tbar.color = ThemePalette.ACCENT_WARM_GOLD if selected else Color(0, 0, 0, 0)
		ticon.modulate = col
		tlbl.add_theme_color_override("font_color", col)

func _show_player_profile() -> void:
	var page := _clear_page()
	var margin_node: Node = page.get_parent().get_parent()
	_add_table_felt_backdrop(margin_node)

	_selected_avatar_id = PlayerProfile.avatar_id
	_profile_avatar_buttons.clear()

	# 1. Top safe spacing + standalone back arrow (no rectangular box)
	var top_pad := Control.new()
	top_pad.custom_minimum_size = Vector2(0, 44)
	page.add_child(top_pad)

	var nav_row := HBoxContainer.new()
	nav_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(nav_row)
	var back := Button.new()
	back.text = "‹"
	back.tooltip_text = "Back to Settings"
	back.flat = true
	back.focus_mode = Control.FOCUS_NONE
	back.custom_minimum_size = Vector2(96, 96)
	back.add_theme_font_size_override("font_size", 68)
	back.add_theme_color_override("font_color", ThemePalette.TEXT_PRIMARY)
	back.add_theme_color_override("font_hover_color", ThemePalette.ACCENT_CYAN)
	back.add_theme_color_override("font_pressed_color", ThemePalette.ACCENT_WARM_GOLD)
	back.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	back.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", 0.02, 0.75)
		_show_settings()
	)
	nav_row.add_child(back)

	# 2. Screen heading (tightly grouped)
	var heading_vbox := VBoxContainer.new()
	heading_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading_vbox.add_theme_constant_override("separation", 8)
	page.add_child(heading_vbox)
	var eyebrow := _label("PLAYER IDENTITY", 28, ThemePalette.ACCENT_CYAN)
	eyebrow.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading_vbox.add_child(eyebrow)
	var title := _label("Choose your avatar", 62, ThemePalette.TEXT_PRIMARY)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading_vbox.add_child(title)
	var subtitle := _label("Pick a portrait and a player name.", 36, ThemePalette.TEXT_MUTED)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	heading_vbox.add_child(subtitle)

	_add_flexible_space(page)

	# 3. Borderless Vertical Identity Preview (tightly grouped)
	var preview_vbox := VBoxContainer.new()
	preview_vbox.name = "ProfilePreviewBox"
	preview_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	preview_vbox.add_theme_constant_override("separation", 20)
	page.add_child(preview_vbox)

	var preview_av_lbl := _label(PlayerProfile.get_avatar_name(_selected_avatar_id), 38, ThemePalette.ACCENT_CYAN)
	preview_av_lbl.name = "ProfilePreviewAvatarName"
	preview_av_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_av_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	preview_vbox.add_child(preview_av_lbl)

	var preview_center := CenterContainer.new()
	preview_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_vbox.add_child(preview_center)

	var preview := TextureRect.new()
	preview.name = "ProfilePreview"
	preview.custom_minimum_size = Vector2(240, 240)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	preview.texture = PlayerProfile.get_avatar_texture(_selected_avatar_id)
	preview_center.add_child(preview)

	var preview_name_lbl := _label(PlayerProfile.display_name, 52, ThemePalette.TEXT_PRIMARY)
	preview_name_lbl.name = "ProfilePreviewPlayerName"
	preview_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	preview_name_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	preview_name_lbl.clip_text = true
	preview_vbox.add_child(preview_name_lbl)

	_add_flexible_space(page)

	# 4. Player Name Group (tightly paired header + input)
	var name_group := VBoxContainer.new()
	name_group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_group.add_theme_constant_override("separation", 10)
	page.add_child(name_group)

	var name_header_row := HBoxContainer.new()
	name_header_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_group.add_child(name_header_row)

	var name_sec_lbl := _label("PLAYER NAME", 32, ThemePalette.TEXT_MUTED)
	name_sec_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_sec_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_header_row.add_child(name_sec_lbl)

	var name_spacer := Control.new()
	name_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_header_row.add_child(name_spacer)

	var edit_icon_btn := Button.new()
	edit_icon_btn.text = "✎"
	edit_icon_btn.tooltip_text = "Edit player name"
	edit_icon_btn.flat = true
	edit_icon_btn.focus_mode = Control.FOCUS_NONE
	edit_icon_btn.custom_minimum_size = Vector2(56, 48)
	edit_icon_btn.add_theme_font_size_override("font_size", 36)
	edit_icon_btn.add_theme_color_override("font_color", ThemePalette.ACCENT_CYAN)
	edit_icon_btn.add_theme_color_override("font_hover_color", ThemePalette.ACCENT_WARM_GOLD)
	edit_icon_btn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	edit_icon_btn.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	edit_icon_btn.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	edit_icon_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	name_header_row.add_child(edit_icon_btn)

	_profile_name_input = LineEdit.new()
	_profile_name_input.text = PlayerProfile.display_name
	_profile_name_input.placeholder_text = "Enter your player name"
	_profile_name_input.max_length = 16
	_profile_name_input.custom_minimum_size.y = 104
	_profile_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_profile_name_input.add_theme_font_size_override("font_size", 42)
	_profile_name_input.add_theme_color_override("font_color", ThemePalette.TEXT_PRIMARY)
	_profile_name_input.add_theme_color_override("font_placeholder_color", ThemePalette.TEXT_MUTED)
	_profile_name_input.add_theme_stylebox_override("normal", ThemePalette.create_panel_style(Color("#0C1622"), ThemePalette.TABLE_BORDER_EMERALD, 18, 2))
	_profile_name_input.add_theme_stylebox_override("focus", ThemePalette.create_panel_style(Color("#0F1D2C"), ThemePalette.ACCENT_CYAN, 18, 2))
	_profile_name_input.text_changed.connect(func(new_txt: String) -> void:
		var clean := new_txt.strip_edges()
		preview_name_lbl.text = clean if not clean.is_empty() else PlayerProfile.get_avatar_name(_selected_avatar_id)
	)
	edit_icon_btn.pressed.connect(func() -> void:
		if is_instance_valid(_profile_name_input):
			_profile_name_input.grab_focus()
			_profile_name_input.caret_column = _profile_name_input.text.length()
	)
	name_group.add_child(_profile_name_input)

	# 5. Avatar Selection Group (generous gap above, cohesive label + spaced grid)
	var av_top_gap := Control.new()
	av_top_gap.custom_minimum_size = Vector2(0, 56)
	page.add_child(av_top_gap)

	var av_group := VBoxContainer.new()
	av_group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	av_group.add_theme_constant_override("separation", 24)
	page.add_child(av_group)

	var av_sec_lbl := _label("SELECT AVATAR", 32, ThemePalette.TEXT_MUTED)
	av_sec_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	av_sec_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	av_group.add_child(av_sec_lbl)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 88)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	av_group.add_child(grid)

	for avatar in PlayerProfile.get_avatar_catalog():
		var avatar_id: String = str(avatar["id"])
		var card := Button.new()
		card.flat = true
		card.custom_minimum_size = Vector2(0, 204)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.focus_mode = Control.FOCUS_NONE
		card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		card.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		card.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
		card.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
		card.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

		var content := VBoxContainer.new()
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content.alignment = BoxContainer.ALIGNMENT_CENTER
		content.add_theme_constant_override("separation", 10)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(content)

		var ring_wrap := CenterContainer.new()
		ring_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(ring_wrap)

		var ring := PanelContainer.new()
		ring.name = "AvatarRing"
		ring.custom_minimum_size = Vector2(128, 128)
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring_wrap.add_child(ring)

		var portrait := TextureRect.new()
		portrait.custom_minimum_size = Vector2(106, 106)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		portrait.texture = PlayerProfile.get_avatar_texture(avatar_id)
		portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring.add_child(portrait)

		var name_label := _label(str(avatar["name"]), 32, ThemePalette.TEXT_PRIMARY)
		name_label.name = "AvatarNameLabel"
		name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
		name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(name_label)

		card.pressed.connect(Callable(self, "_select_profile_avatar").bind(avatar_id))
		_profile_avatar_buttons[avatar_id] = card
		grid.add_child(card)

	_refresh_profile_avatar_buttons()

	var save_gap := Control.new()
	save_gap.custom_minimum_size = Vector2(0, 20)
	page.add_child(save_gap)

	# 6. Save Action
	var save_button := _menu_button("SAVE", Callable(self, "_save_player_profile"), true)
	save_button.custom_minimum_size.y = 108
	page.add_child(save_button)

	var bottom_pad := Control.new()
	bottom_pad.custom_minimum_size = Vector2(0, 24)
	page.add_child(bottom_pad)

func _select_profile_avatar(avatar_id: String) -> void:
	if not PlayerProfile.is_valid_avatar(avatar_id):
		return
	_selected_avatar_id = avatar_id
	_refresh_profile_avatar_buttons()
	var preview := _page.find_child("ProfilePreview", true, false) as TextureRect
	if preview != null:
		preview.texture = PlayerProfile.get_avatar_texture(_selected_avatar_id)
	var av_lbl := _page.find_child("ProfilePreviewAvatarName", true, false) as Label
	if av_lbl != null:
		av_lbl.text = PlayerProfile.get_avatar_name(_selected_avatar_id)

func _refresh_profile_avatar_buttons() -> void:
	for avatar_id in _profile_avatar_buttons.keys():
		var button: Button = _profile_avatar_buttons[avatar_id]
		var selected: bool = str(avatar_id) == _selected_avatar_id
		var ring := button.find_child("AvatarRing", true, false) as PanelContainer
		if ring != null:
			var ring_style := StyleBoxFlat.new()
			ring_style.bg_color = Color(0.0, 0.90, 1.0, 0.14) if selected else Color(0, 0, 0, 0)
			ring_style.border_color = ThemePalette.ACCENT_CYAN if selected else Color(0, 0, 0, 0)
			ring_style.set_border_width_all(4 if selected else 0)
			ring_style.set_corner_radius_all(64)
			ring_style.content_margin_left = 10
			ring_style.content_margin_right = 10
			ring_style.content_margin_top = 10
			ring_style.content_margin_bottom = 10
			if selected:
				ring_style.shadow_color = Color(0.0, 0.90, 1.0, 0.45)
				ring_style.shadow_size = 12
			ring.add_theme_stylebox_override("panel", ring_style)
		var name_lbl := button.find_child("AvatarNameLabel", true, false) as Label
		if name_lbl != null:
			name_lbl.add_theme_color_override("font_color", ThemePalette.ACCENT_CYAN if selected else ThemePalette.TEXT_PRIMARY)

func _save_player_profile() -> void:
	var requested_name: String = _profile_name_input.text if is_instance_valid(_profile_name_input) else PlayerProfile.display_name
	PlayerProfile.set_profile(requested_name, _selected_avatar_id)
	_show_settings()

func _reset_settings() -> void:
	_settings = {
		"master_volume": 0.8,
		"sound_enabled": true,
		"music_enabled": true,
		"sfx_enabled": true,
		"voice_enabled": true,
		"haptics_enabled": true,
		"hand_layout": "fan"
	}
	_selected_difficulty = AIController.Difficulty.STANDARD
	UiPrefs.reset()
	_apply_shell_safe_area()
	HapticsManager.set_haptics_enabled(true)
	_save_settings()
	_apply_audio_settings()
	if _settings_refresh_fn.is_valid():
		_settings_refresh_fn.call()
	else:
		_show_settings()

func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) == OK:
		_settings["master_volume"] = clampf(float(config.get_value("audio", "master_volume", 0.8)), 0.0, 1.0)
		_settings["sound_enabled"] = bool(config.get_value("audio", "sound_enabled", true))
		_settings["music_enabled"] = bool(config.get_value("audio", "music_enabled", true))
		_settings["sfx_enabled"] = bool(config.get_value("audio", "sfx_enabled", true))
		_settings["voice_enabled"] = bool(config.get_value("audio", "voice_enabled", true))
		_settings["haptics_enabled"] = bool(config.get_value("gameplay", "haptics_enabled", true))
		var saved_layout := str(config.get_value("gameplay", "hand_layout", "fan"))
		_settings["hand_layout"] = "grid" if saved_layout == "grid" else "fan"
		_selected_difficulty = clampi(int(config.get_value("gameplay", "ai_difficulty", AIController.Difficulty.STANDARD)), AIController.Difficulty.CASUAL, AIController.Difficulty.MASTER)
	UiPrefs.ensure_loaded()
	_apply_audio_settings()
	HapticsManager.set_haptics_enabled(bool(_settings["haptics_enabled"]))

func _save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("audio", "master_volume", _settings["master_volume"])
	config.set_value("audio", "sound_enabled", _settings["sound_enabled"])
	config.set_value("audio", "music_enabled", _settings["music_enabled"])
	config.set_value("audio", "sfx_enabled", _settings["sfx_enabled"])
	config.set_value("audio", "voice_enabled", _settings["voice_enabled"])
	config.set_value("gameplay", "haptics_enabled", _settings["haptics_enabled"])
	config.set_value("gameplay", "hand_layout", _settings["hand_layout"])
	config.set_value("gameplay", "ai_difficulty", _selected_difficulty)
	UiPrefs.write_to(config)
	config.save(SETTINGS_PATH)

func _apply_audio_settings() -> void:
	var master_index := AudioServer.get_bus_index("Master")
	if master_index >= 0:
		AudioServer.set_bus_mute(master_index, not bool(_settings["sound_enabled"]))
		var volume: float = float(_settings["master_volume"])
		AudioServer.set_bus_volume_db(master_index, linear_to_db(maxf(volume, 0.001)))
	var music_idx := AudioServer.get_bus_index(AudioManager.BUS_MUSIC)
	if music_idx >= 0:
		AudioServer.set_bus_mute(music_idx, not bool(_settings["music_enabled"]))
	var sfx_idx := AudioServer.get_bus_index(AudioManager.BUS_SFX)
	if sfx_idx >= 0:
		AudioServer.set_bus_mute(sfx_idx, not bool(_settings["sfx_enabled"]))
	var voice_idx := AudioServer.get_bus_index(AudioManager.BUS_VOICE)
	if voice_idx >= 0:
		AudioServer.set_bus_mute(voice_idx, not bool(_settings["voice_enabled"]))

func _show_rules_help() -> void:
	var page := _clear_page()
	var margin_node: Node = page.get_parent().get_parent()
	_add_table_felt_backdrop(margin_node)

	_rules_tab_panels.clear()
	_rules_tab_buttons.clear()

	# 1. Top safe spacing + standalone back arrow (no rectangular box)
	var top_pad := Control.new()
	top_pad.custom_minimum_size = Vector2(0, 44)
	page.add_child(top_pad)

	var nav_row := HBoxContainer.new()
	nav_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.add_child(nav_row)
	var back := Button.new()
	back.text = "‹"
	back.tooltip_text = "Back to main menu"
	back.flat = true
	back.focus_mode = Control.FOCUS_NONE
	back.custom_minimum_size = Vector2(96, 96)
	back.add_theme_font_size_override("font_size", 68)
	back.add_theme_color_override("font_color", ThemePalette.TEXT_PRIMARY)
	back.add_theme_color_override("font_hover_color", ThemePalette.ACCENT_CYAN)
	back.add_theme_color_override("font_pressed_color", ThemePalette.ACCENT_WARM_GOLD)
	back.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	back.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	back.pressed.connect(func() -> void:
		AudioManager.play_sfx("ui_click", 0.02, 0.75)
		_show_main_menu()
	)
	nav_row.add_child(back)

	# 2. Screen heading
	var heading_box := VBoxContainer.new()
	heading_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading_box.add_theme_constant_override("separation", 6)
	page.add_child(heading_box)
	var eyebrow := _label("RULEBOOK", 24, ThemePalette.ACCENT_CYAN)
	eyebrow.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading_box.add_child(eyebrow)
	var title := _label("How to Play 29", 60, ThemePalette.TEXT_PRIMARY)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading_box.add_child(title)
	var subtitle := _label("Standard four-player partnership rules", 30, ThemePalette.TEXT_MUTED)
	subtitle.autowrap_mode = TextServer.AUTOWRAP_OFF
	heading_box.add_child(subtitle)

	var header_rule_gap := Control.new()
	header_rule_gap.custom_minimum_size = Vector2(0, 18)
	page.add_child(header_rule_gap)
	page.add_child(_settings_divider())

	var content_gap := Control.new()
	content_gap.custom_minimum_size = Vector2(0, 32)
	page.add_child(content_gap)

	# 3. Scrollable Tab Content Area
	var content_scroll := ScrollContainer.new()
	content_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(content_scroll)

	var content_host := VBoxContainer.new()
	content_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_scroll.add_child(content_host)

	# --- TAB 0: BASICS ---
	var basics_tab := VBoxContainer.new()
	basics_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	basics_tab.add_theme_constant_override("separation", 38)
	content_host.add_child(basics_tab)

	_add_rule_section(basics_tab, "Objective",
		"Two partnerships of two players compete to reach +6 game points first. A team that drops to −6 game points loses the match.")

	basics_tab.add_child(_settings_divider())

	var rank_block := VBoxContainer.new()
	rank_block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rank_block.add_theme_constant_override("separation", 18)
	basics_tab.add_child(rank_block)

	var rank_head := _label("Card Ranks & Point Values", 42, ThemePalette.ACCENT_CYAN)
	rank_head.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	rank_head.autowrap_mode = TextServer.AUTOWRAP_OFF
	rank_block.add_child(rank_head)

	var rank_desc := _label("28 card points in the 32-card deck plus +1 for the last trick (29 total). Trumps outrank all other suits.", 34, ThemePalette.TEXT_PRIMARY)
	rank_desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	rank_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rank_desc.add_theme_constant_override("line_spacing", 12)
	rank_block.add_child(rank_desc)

	var rank_grid := GridContainer.new()
	rank_grid.columns = 4
	rank_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rank_grid.add_theme_constant_override("h_separation", 14)
	rank_grid.add_theme_constant_override("v_separation", 14)
	rank_block.add_child(rank_grid)

	var rank_defs := [
		{"rank": "J", "pts": "3 pts", "highlight": true},
		{"rank": "9", "pts": "2 pts", "highlight": true},
		{"rank": "A", "pts": "1 pt", "highlight": true},
		{"rank": "10", "pts": "1 pt", "highlight": true},
		{"rank": "K", "pts": "0 pts", "highlight": false},
		{"rank": "Q", "pts": "0 pts", "highlight": false},
		{"rank": "8", "pts": "0 pts", "highlight": false},
		{"rank": "7", "pts": "0 pts", "highlight": false},
	]
	for rd in rank_defs:
		var rcard := PanelContainer.new()
		rcard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		rcard.custom_minimum_size = Vector2(0, 148)
		var is_hi := bool(rd["highlight"])
		var rbg := ThemePalette.TABLE_FELT_EMERALD if is_hi else Color(0.06, 0.11, 0.16, 0.60)
		var rbd := ThemePalette.ACCENT_WARM_GOLD if is_hi else Color(0.16, 0.30, 0.28, 0.65)
		var rst := ThemePalette.create_panel_style(rbg, rbd, 20, 2 if is_hi else 1)
		rcard.add_theme_stylebox_override("panel", rst)
		rank_grid.add_child(rcard)

		var rvbox := VBoxContainer.new()
		rvbox.alignment = BoxContainer.ALIGNMENT_CENTER
		rvbox.add_theme_constant_override("separation", 6)
		rcard.add_child(rvbox)

		var r_lbl := _label(str(rd["rank"]), 46, ThemePalette.ACCENT_WARM_GOLD if is_hi else ThemePalette.TEXT_PRIMARY)
		r_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		r_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		rvbox.add_child(r_lbl)

		var p_lbl := _label(str(rd["pts"]), 27, ThemePalette.ACCENT_CYAN if is_hi else ThemePalette.TEXT_MUTED)
		p_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		p_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		rvbox.add_child(p_lbl)

	basics_tab.add_child(_settings_divider())

	_add_rule_section(basics_tab, "The Deal",
		"A random dealer is chosen first. Each player receives 4 cards initially from the 32-card deck (7 through Ace), and 4 more cards after bidding and Double/Redouble (8 cards total).")

	# --- TAB 1: BIDDING ---
	var bidding_tab := VBoxContainer.new()
	bidding_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bidding_tab.add_theme_constant_override("separation", 38)
	content_host.add_child(bidding_tab)

	var bid_block := _add_rule_section(bidding_tab, "Placing Bids (15–28)",
		"Starting left of the dealer and moving clockwise, players bid (15 to 28) on how many points their team can take, or Pass. Each bid must beat the previous bid.")

	_add_rule_paragraph(bid_block,
		"Bidding ends at 28 or after 3 consecutive passes. If the first three players pass, the dealer is forced to bid 15.")

	bidding_tab.add_child(_settings_divider())

	_add_rule_section(bidding_tab, "Choosing Trump",
		"The highest bidder secretly chooses the trump suit. It remains hidden from all other players until revealed during play.")

	bidding_tab.add_child(_settings_divider())

	var dbl_block := _add_rule_section(bidding_tab, "Double & Redouble",
		"Before the final 4 cards are dealt, either defender may call Double, and either member of the declaring team may respond with Redouble.")

	var stakes_row := HBoxContainer.new()
	stakes_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stakes_row.add_theme_constant_override("separation", 12)
	dbl_block.add_child(stakes_row)
	for st_item in [
		{"title": "Normal", "val": "±1 pt", "col": ThemePalette.TEXT_PRIMARY},
		{"title": "Double", "val": "±2 pts", "col": ThemePalette.ACCENT_CYAN},
		{"title": "Redouble", "val": "±4 pts", "col": ThemePalette.ACCENT_WARM_GOLD},
	]:
		var scard := PanelContainer.new()
		scard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scard.custom_minimum_size = Vector2(0, 124)
		var sst := ThemePalette.create_panel_style(Color(0.06, 0.11, 0.16, 0.65), Color(0.16, 0.30, 0.28, 0.70), 18, 1)
		scard.add_theme_stylebox_override("panel", sst)
		stakes_row.add_child(scard)
		var sv := VBoxContainer.new()
		sv.alignment = BoxContainer.ALIGNMENT_CENTER
		sv.add_theme_constant_override("separation", 6)
		scard.add_child(sv)
		var st_lbl := _label(str(st_item["title"]), 28, ThemePalette.TEXT_MUTED)
		st_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		st_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		sv.add_child(st_lbl)
		var sv_lbl := _label(str(st_item["val"]), 36, st_item["col"] as Color)
		sv_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sv_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		sv.add_child(sv_lbl)

	bidding_tab.add_child(_settings_divider())

	_add_rule_section(bidding_tab, "Second Deal",
		"Once Double/Redouble decisions finish, 4 more cards are dealt to every player so each holds 8 cards.")

	# --- TAB 2: PLAY ---
	var play_tab := VBoxContainer.new()
	play_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play_tab.add_theme_constant_override("separation", 38)
	content_host.add_child(play_tab)

	var play_block := _add_rule_section(play_tab, "Following Suit & Trump Reveal",
		"The player left of the dealer leads the first trick. Players must follow the lead suit whenever they hold a card of that suit.")

	_add_rule_paragraph(play_block,
		"As soon as a player cannot follow the lead suit, the hidden trump suit is revealed automatically and that player may play any card. The highest trump wins the trick; if no trump is played, the highest card of the lead suit wins.")

	var play_pills := HBoxContainer.new()
	play_pills.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	play_pills.add_theme_constant_override("separation", 12)
	play_block.add_child(play_pills)
	for pp_item in [
		{"title": "Lead Suit", "val": "Must follow if able", "col": ThemePalette.ACCENT_CYAN},
		{"title": "Trump Reveal", "val": "Auto on first void", "col": ThemePalette.ACCENT_WARM_GOLD},
	]:
		var pcard := PanelContainer.new()
		pcard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pcard.custom_minimum_size = Vector2(0, 120)
		var pst := ThemePalette.create_panel_style(Color(0.06, 0.11, 0.16, 0.65), Color(0.16, 0.30, 0.28, 0.70), 18, 1)
		pcard.add_theme_stylebox_override("panel", pst)
		play_pills.add_child(pcard)
		var pv := VBoxContainer.new()
		pv.alignment = BoxContainer.ALIGNMENT_CENTER
		pv.add_theme_constant_override("separation", 6)
		pcard.add_child(pv)
		var pt_lbl := _label(str(pp_item["title"]), 27, ThemePalette.TEXT_MUTED)
		pt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pt_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		pv.add_child(pt_lbl)
		var pv_lbl := _label(str(pp_item["val"]), 31, pp_item["col"] as Color)
		pv_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pv_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		pv.add_child(pv_lbl)

	play_tab.add_child(_settings_divider())

	_add_rule_section(play_tab, "TRAM — The Rest Are Mine",
		"When leading a trick, if every card in your hand is a guaranteed winner (highest remaining in its suit and no opponent can trump it), you may call TRAM to claim all remaining tricks at once. Not offered on Trick 1 or Trick 8.")

	play_tab.add_child(_settings_divider())

	_add_rule_section(play_tab, "Seventh Card (Optional Variant)",
		"Disabled in standard play. When enabled, the bidder's 7th dealt card sets trump and stays out of hand until they are void in the lead suit or it is their last card.")

	# --- TAB 3: SCORING ---
	var scoring_tab := VBoxContainer.new()
	scoring_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scoring_tab.add_theme_constant_override("separation", 38)
	content_host.add_child(scoring_tab)

	var score_block := _add_rule_section(scoring_tab, "Hand Scoring",
		"Teammates sum the card points from all tricks they won, plus +1 point for winning the 8th (last) trick. Total points in every hand always equal 29.")

	_add_rule_paragraph(score_block,
		"If the declaring team meets or beats its bid, it scores +1 game point (+2 Doubled, +4 Redoubled); otherwise it loses −1 (−2 / −4). Defenders do not score game points directly.")

	scoring_tab.add_child(_settings_divider())

	var pair_block := _add_rule_section(scoring_tab, "Royal Pair (±4)",
		"After trump is revealed, whoever holds both the King and Queen of trump may announce the Royal Pair immediately after their team wins a trick.")

	var pair_row := HBoxContainer.new()
	pair_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pair_row.add_theme_constant_override("separation", 12)
	pair_block.add_child(pair_row)
	for pr_item in [
		{"team": "Declaring Team", "effect": "−4 to bid (min 15)", "col": ThemePalette.ACCENT_CYAN},
		{"team": "Defending Team", "effect": "+4 to bid (max 28)", "col": ThemePalette.ACCENT_WARM_GOLD},
	]:
		var pcard := PanelContainer.new()
		pcard.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pcard.custom_minimum_size = Vector2(0, 124)
		var pst := ThemePalette.create_panel_style(Color(0.06, 0.11, 0.16, 0.65), Color(0.16, 0.30, 0.28, 0.70), 18, 1)
		pcard.add_theme_stylebox_override("panel", pst)
		pair_row.add_child(pcard)
		var pv := VBoxContainer.new()
		pv.alignment = BoxContainer.ALIGNMENT_CENTER
		pv.add_theme_constant_override("separation", 6)
		pcard.add_child(pv)
		var pt_lbl := _label(str(pr_item["team"]), 27, ThemePalette.TEXT_MUTED)
		pt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pt_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		pv.add_child(pt_lbl)
		var pe_lbl := _label(str(pr_item["effect"]), 32, pr_item["col"] as Color)
		pe_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		pe_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		pv.add_child(pe_lbl)

	scoring_tab.add_child(_settings_divider())

	_add_rule_section(scoring_tab, "Winning the Match",
		"The first team to reach +6 game points wins the match. Reaching −6 game points loses immediately.")

	_rules_tab_panels = [basics_tab, bidding_tab, play_tab, scoring_tab]

	var pre_tab_gap := Control.new()
	pre_tab_gap.custom_minimum_size = Vector2(0, 12)
	page.add_child(pre_tab_gap)

	# 4. Persistent Borderless Bottom Tab Bar
	page.add_child(_settings_divider())

	var tab_row := HBoxContainer.new()
	tab_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_row.add_theme_constant_override("separation", 6)
	page.add_child(tab_row)

	var tab_defs := [
		{"idx": 0, "label": "Basics", "icon": "res://src/ui/icons/info.svg"},
		{"idx": 1, "label": "Bidding", "icon": "res://src/ui/icons/lightbulb.svg"},
		{"idx": 2, "label": "Play", "icon": "res://src/ui/icons/gamepad.svg"},
		{"idx": 3, "label": "Scoring", "icon": "res://src/ui/icons/difficulty.svg"},
	]
	for td in tab_defs:
		var tidx: int = int(td["idx"])
		var tbtn := Button.new()
		tbtn.flat = true
		tbtn.custom_minimum_size = Vector2(0, 132)
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbtn.focus_mode = Control.FOCUS_NONE
		tbtn.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		tbtn.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
		tbtn.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
		tbtn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

		var tvbox := VBoxContainer.new()
		tvbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tvbox.alignment = BoxContainer.ALIGNMENT_CENTER
		tvbox.add_theme_constant_override("separation", 10)
		tvbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tbtn.add_child(tvbox)

		var tbar := ColorRect.new()
		tbar.custom_minimum_size = Vector2(72, 5)
		tbar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		tbar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tvbox.add_child(tbar)

		var ticon := TextureRect.new()
		ticon.custom_minimum_size = Vector2(42, 42)
		ticon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ticon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		ticon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		ticon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ticon.texture = load(str(td["icon"])) as Texture2D
		tvbox.add_child(ticon)

		var tlbl := _label(str(td["label"]), 28, ThemePalette.TEXT_MUTED)
		tlbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tlbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		tlbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tvbox.add_child(tlbl)

		tbtn.set_meta("tab_bar", tbar)
		tbtn.set_meta("tab_icon", ticon)
		tbtn.set_meta("tab_label", tlbl)
		tbtn.pressed.connect(func() -> void:
			AudioManager.play_sfx("ui_click", 0.02, 0.75)
			content_scroll.scroll_vertical = 0
			_select_rules_tab(tidx)
		)
		_rules_tab_buttons.append(tbtn)
		tab_row.add_child(tbtn)

	var bottom_pad := Control.new()
	bottom_pad.custom_minimum_size = Vector2(0, 12)
	page.add_child(bottom_pad)

	_select_rules_tab(_active_rules_tab)

func _select_rules_tab(tab_idx: int) -> void:
	_active_rules_tab = clampi(tab_idx, 0, maxi(0, _rules_tab_panels.size() - 1))
	for i in range(_rules_tab_panels.size()):
		if is_instance_valid(_rules_tab_panels[i]):
			_rules_tab_panels[i].visible = (i == _active_rules_tab)
	for i in range(_rules_tab_buttons.size()):
		var btn: Button = _rules_tab_buttons[i]
		if not is_instance_valid(btn):
			continue
		var selected: bool = (i == _active_rules_tab)
		var tbar: ColorRect = btn.get_meta("tab_bar") as ColorRect
		var ticon: TextureRect = btn.get_meta("tab_icon") as TextureRect
		var tlbl: Label = btn.get_meta("tab_label") as Label
		var col := ThemePalette.ACCENT_WARM_GOLD if selected else ThemePalette.TEXT_MUTED
		tbar.color = ThemePalette.ACCENT_WARM_GOLD if selected else Color(0, 0, 0, 0)
		ticon.modulate = col
		tlbl.add_theme_color_override("font_color", col)

func _add_rule_section(parent: VBoxContainer, heading_text: String, body_text: String) -> VBoxContainer:
	var block := VBoxContainer.new()
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.add_theme_constant_override("separation", 16)
	parent.add_child(block)
	var heading := _label(heading_text, 42, ThemePalette.ACCENT_CYAN)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	heading.autowrap_mode = TextServer.AUTOWRAP_OFF
	block.add_child(heading)
	_add_rule_paragraph(block, body_text)
	return block

func _add_rule_paragraph(parent: VBoxContainer, body_text: String) -> void:
	var body := _label(body_text, 34, ThemePalette.TEXT_PRIMARY)
	body.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_constant_override("line_spacing", 12)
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
	var opponent_team := 1 - player_team
	var player_won := winning_team == player_team
	var summary: Dictionary = view.get("last_hand_summary", {})
	var scores: Array = view.get("match_game_points", [0, 0])

	var bidding_team: int = int(summary.get("bidding_team", 0))
	var captured: int = int(summary.get("bidder_points", 0))
	var defenders: int = int(summary.get("defender_points", 0))
	var our_hand_pts: int = captured if bidding_team == player_team else defenders
	var opp_hand_pts: int = defenders if bidding_team == player_team else captured

	# 1. Hero Header
	var title_text := "🏆 VICTORY!" if player_won else "DEFEAT"
	var subtitle_text := "Congratulations! Your team won the match!" if player_won else "Opponents won the match. Better luck next time!"
	var title_color := ThemePalette.ACCENT_WARM_GOLD if player_won else Color("#FF6E6E")
	
	var top_gap := Control.new()
	top_gap.custom_minimum_size = Vector2(0, 40)
	page.add_child(top_gap)
	var eyebrow_lbl := _label("MATCH RESULTS", _rs(13), ThemePalette.ACCENT_CYAN)
	page.add_child(eyebrow_lbl)
	var title_lbl := _label(title_text, _rs(36), title_color)
	page.add_child(title_lbl)
	var subtitle_lbl := _label(subtitle_text, _rs(15), ThemePalette.TEXT_MUTED)
	page.add_child(subtitle_lbl)
	
	# 2. Main Match Score Hero Panel (Our Team vs Opponents)
	var hero_panel := _panel(page)
	hero_panel.add_child(_label("FINAL MATCH SCORE", _rs(14), ThemePalette.ACCENT_CYAN))

	var team_row := HBoxContainer.new()
	team_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	team_row.add_theme_constant_override("separation", 24)
	hero_panel.add_child(team_row)

	var team_specs := [
		{
			"team": player_team,
			"role": "OUR TEAM",
			"hand_pts": our_hand_pts,
		},
		{
			"team": opponent_team,
			"role": "OPPONENTS",
			"hand_pts": opp_hand_pts,
		},
	]
	for spec in team_specs:
		var t_idx: int = int(spec["team"])
		var is_winner: bool = (winning_team == t_idx)
		var is_blue: bool = (t_idx == 0)
		var card := PanelContainer.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var bg_color := Color("#0B2236") if is_blue else Color("#2B1214")
		var border_color := ThemePalette.ACCENT_WARM_GOLD if is_winner else (Color("#1A4B6E") if is_blue else Color("#6E2B2B"))
		card.add_theme_stylebox_override("panel", ThemePalette.create_panel_style(bg_color, border_color, 14, 2))
		var box := VBoxContainer.new()
		box.alignment = BoxContainer.ALIGNMENT_CENTER
		box.add_theme_constant_override("separation", 6)
		card.add_child(box)
		var color_name := "BLUE" if is_blue else "CORAL"
		var header_color := Color("#64B5F6") if is_blue else Color("#FF6E6E")
		box.add_child(_label("%s · %s%s" % [str(spec["role"]), color_name, " 👑" if is_winner else ""], _rs(13), header_color))
		box.add_child(_label("%+d" % int(scores[t_idx]), _rs(36), ThemePalette.ACCENT_WARM_GOLD if is_winner else ThemePalette.TEXT_PRIMARY))
		box.add_child(_label("GAME POINTS · %s" % ("WINNER" if is_winner else "RUNNER UP"), _rs(11), ThemePalette.TEXT_MUTED))
		if not summary.is_empty():
			box.add_child(_label("Last Hand: %d / 29 pts" % int(spec["hand_pts"]), _rs(11), ThemePalette.TEXT_PRIMARY))
		team_row.add_child(card)

	# 3. 4 Players Grid with Avatars & Team Indicators
	var roster_panel := _panel(page)
	roster_panel.add_child(_label("TABLE PLAYERS", _rs(14), ThemePalette.ACCENT_CYAN))

	var player_grid := GridContainer.new()
	player_grid.columns = 2
	player_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	player_grid.add_theme_constant_override("h_separation", 18)
	player_grid.add_theme_constant_override("v_separation", 18)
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
		p_row.add_theme_constant_override("separation", 16)
		p_card.add_child(p_row)

		var p_avatar := TextureRect.new()
		p_avatar.custom_minimum_size = Vector2(_rs(44), _rs(44))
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
		var p_name := _label(display_str, _rs(14), ThemePalette.TEXT_PRIMARY)
		p_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		p_details.add_child(p_name)
		var team_str: String = "Team 1 (Blue)" if team == 0 else "Team 2 (Coral)"
		var p_team_lbl := _label(team_str, _rs(11), Color("#64B5F6") if team == 0 else Color("#FF6E6E"))
		p_team_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		p_details.add_child(p_team_lbl)
		p_row.add_child(p_details)

		player_grid.add_child(p_card)

	# 4. Final Hand Breakdown Card
	if not summary.is_empty():
		var breakdown_panel := _panel(page)
		breakdown_panel.add_child(_label("FINAL HAND BREAKDOWN", _rs(14), ThemePalette.ACCENT_CYAN))

		var contract_made: bool = bool(summary.get("contract_succeeded", false))
		var target: int = int(summary.get("final_target", 0))
		var delta: int = int(summary.get("game_point_delta", 0))
		var our_hand_win: bool = contract_made if bidding_team == player_team else not contract_made
		var bidder_label: String = "OUR TEAM" if bidding_team == player_team else "OPPONENTS"

		var status_str: String = "%s %s CONTRACT (%+d GAME PTS)" % [bidder_label, "MADE" if contract_made else "MISSED", delta]
		var status_color := ThemePalette.ACCENT_WARM_GOLD if our_hand_win else Color("#FF6E6E")
		breakdown_panel.add_child(_label(status_str, _rs(16), status_color))

		var detail_grid := GridContainer.new()
		detail_grid.columns = 2
		detail_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail_grid.add_theme_constant_override("h_separation", 24)
		detail_grid.add_theme_constant_override("v_separation", 12)
		breakdown_panel.add_child(detail_grid)

		detail_grid.add_child(_label("Contract Target:", _rs(13), ThemePalette.TEXT_MUTED))
		detail_grid.add_child(_label("%d Points (%s)" % [target, "Our Bid" if bidding_team == player_team else "Opponent Bid"], _rs(13), ThemePalette.TEXT_PRIMARY))
		detail_grid.add_child(_label("Our Team Hand Score:", _rs(13), ThemePalette.TEXT_MUTED))
		detail_grid.add_child(_label("%d / 29 Points" % our_hand_pts, _rs(13), ThemePalette.TEXT_PRIMARY))
		detail_grid.add_child(_label("Opponent Hand Score:", _rs(13), ThemePalette.TEXT_MUTED))
		detail_grid.add_child(_label("%d / 29 Points" % opp_hand_pts, _rs(13), ThemePalette.TEXT_PRIMARY))
		detail_grid.add_child(_label("Final Match Score:", _rs(13), ThemePalette.TEXT_MUTED))
		detail_grid.add_child(_label("Our Team %+d  ·  Opponents %+d" % [int(scores[player_team]), int(scores[opponent_team])], _rs(13), ThemePalette.ACCENT_WARM_GOLD if player_won else ThemePalette.TEXT_PRIMARY))

	# 5. Actions
	_add_flexible_space(page)
	var play_again := _button("PLAY AGAIN", Callable(self, "_show_solo_difficulty"), true)
	play_again.custom_minimum_size.y = maxi(112, _rs(56))
	play_again.add_theme_font_size_override("font_size", _rs(18))
	page.add_child(play_again)
	
	var main_menu := _button("MAIN MENU", Callable(self, "_show_main_menu"))
	main_menu.custom_minimum_size.y = maxi(100, _rs(50))
	main_menu.add_theme_font_size_override("font_size", _rs(17))
	var bottom_gap := Control.new()
	bottom_gap.custom_minimum_size = Vector2(0, 24)
	page.add_child(bottom_gap)
	page.add_child(main_menu)

## Results-screen font scale: the original sizes were designed for a ~540px
## wide layout; the game renders at 1080px, so double them, then apply the
## player's Bid & Button Size preference (capped to keep rows on screen).
func _rs(value: float) -> int:
	return int(round(value * minf(2.0 * UiPrefs.control_scale(), 2.6)))
