extends Node2D

# 碎星牵引站 · M3 完整主循环
# 接入：系统 A 抛缆拖曳物理（towing.gd）+ 系统 B 碎星/船体/配额（hazards_quota.gd）
# + M2-3 存档与读档（save_manager.gd）+ M2-4 设置与输入（settings_manager.gd）
# + M2-5 数据驱动配置表（config_loader.gd + data/game_config.json）
# + M3-1/M3-2 场域导演（field_director.gd：5 类货舱、5 类碎星、牵引站 3 级升级、4 种空间事件、3 条路线与前中后期曲线）
# 状态机：title（标题）→ playing（对局，可暂停）→ won / lost（结算）→ 重开 / 返回标题

const TowingScript = preload("res://scripts/towing.gd")
const HazardQuotaScript = preload("res://scripts/hazards_quota.gd")
const ConfigLoaderScript = preload("res://scripts/config_loader.gd")
const SaveManagerScript = preload("res://scripts/save_manager.gd")
const SettingsManagerScript = preload("res://scripts/settings_manager.gd")
const FieldDirectorScript = preload("res://scripts/field_director.gd")

const VIEW_SIZE := Vector2(1280.0, 720.0)
const PLAY_RECT := Rect2(24.0, 78.0, 1232.0, 606.0)

const REBINDABLE_ACTIONS := [
	"move_up",
	"move_down",
	"move_left",
	"move_right",
	"launch_cable",
	"reel_in",
	"reel_out",
	"detach",
	"restart",
	"quick_save",
	"quick_load",
]

const TEX_TUG := preload("res://assets/sprites/tug.png")
const TEX_STATION := preload("res://assets/sprites/station.png")
const TEX_STATION_LV2 := preload("res://assets/sprites/station_lv2.png")
const TEX_STATION_LV3 := preload("res://assets/sprites/station_lv3.png")
const TEX_STATIONS := [
	TEX_STATION,
	TEX_STATION_LV2,
	TEX_STATION_LV3,
]
const TEX_PODS := [
	preload("res://assets/sprites/pod_orange.png"),
	preload("res://assets/sprites/pod_orange_b.png"),
	preload("res://assets/sprites/crate_blue.png"),
	preload("res://assets/sprites/crate_orange.png"),
	preload("res://assets/sprites/pod_core.png"),
	preload("res://assets/sprites/pod_repair.png"),
	preload("res://assets/sprites/pod_chrono.png"),
]
const TEX_ROCKS := [
	preload("res://assets/sprites/rock_a.png"),
	preload("res://assets/sprites/rock_b.png"),
	preload("res://assets/sprites/rock_c.png"),
	preload("res://assets/sprites/rock_d.png"),
	preload("res://assets/sprites/rock_e.png"),
	preload("res://assets/sprites/rock_f.png"),
	preload("res://assets/sprites/rock_ion.png"),
	preload("res://assets/sprites/rock_magma.png"),
]
const TEX_BTN_FLAT := preload("res://assets/ui/button_rectangle_depth_flat.png")
const TEX_BTN_GLOSS := preload("res://assets/ui/button_rectangle_depth_gloss.png")
const TEX_SLIDE_GREY := preload("res://assets/ui/slide_horizontal_grey.png")
const TEX_SLIDE_COLOR := preload("res://assets/ui/slide_horizontal_color.png")
const TEX_STAR := preload("res://assets/icons/star.png")
const ICON_TARGET := preload("res://assets/icons/target.png")
const ICON_PAUSE := preload("res://assets/icons/pause.png")
const ICON_TROPHY := preload("res://assets/icons/trophy.png")

const FONT_MAIN := preload("res://assets/fonts/NotoSansSC-Medium.otf")
const SFX_CABLE := preload("res://assets/audio/cable_launch.ogg")
const SFX_ATTACH := preload("res://assets/audio/pluck_002.ogg")
const SFX_SALVAGE := preload("res://assets/audio/salvage_ok.ogg")
const SFX_HIT := preload("res://assets/audio/hull_hit.ogg")
const SFX_PAUSE := preload("res://assets/audio/open_001.ogg")
const SFX_RESUME := preload("res://assets/audio/close_001.ogg")
const SFX_WIN := preload("res://assets/audio/confirmation_002.ogg")
const SFX_LOSE := preload("res://assets/audio/error_004.ogg")
const SFX_DETACH := preload("res://assets/audio/toggle_001.ogg")
const SFX_CLICK := preload("res://assets/audio/click_001.ogg")
const SFX_MISS := preload("res://assets/audio/drop_001.ogg")
const SFX_UPGRADE := preload("res://assets/audio/station_upgrade.ogg")
const SFX_EVENT := preload("res://assets/audio/event_alert.ogg")
const SFX_REPAIR := preload("res://assets/audio/repair_ok.ogg")

var config_loader: ConfigLoaderScript = ConfigLoaderScript.new()
var save_mgr: SaveManagerScript = SaveManagerScript.new()
var settings_mgr: SettingsManagerScript = SettingsManagerScript.new()
var towing: TowingScript = TowingScript.new()
var hazards: HazardQuotaScript = HazardQuotaScript.new()
var director: FieldDirectorScript = FieldDirectorScript.new()

# 数据驱动配置字段（由 data/game_config.json 下发）
var quota_goal: int = 5
var default_round_time: float = 90.0
var pod_count: int = 5
var rock_count: int = 7
var pod_radius: float = 26.0
var station_pos: Vector2 = Vector2(1088.0, 152.0)
var station_deliver_radius: float = 70.0
var station_rock_keepout: float = 112.0
var station_tractor_extra_radius: float = 58.0
var station_tractor_strength: float = 300.0
var tug_accel: float = 1250.0
var tug_drag: float = 2.6
var tug_max_speed: float = 340.0
var tug_radius: float = 24.0
var tug_spawn_pos: Vector2 = Vector2(240.0, 480.0)
var autosave_interval: float = 15.0
var autosave_on_delivery: bool = true
var autosave_on_pause: bool = true

var rng := RandomNumberGenerator.new()
var type_rng := RandomNumberGenerator.new()
var state := "title"
var paused := false
var bg_elapsed := 0.0
var round_length := 90.0
var round_time_override := -1.0
var config_path_override := ""
var route_override := ""
var round_num := 0
var shake := 0.0
var message := ""
var message_timer := 0.0
var stars: Array = []

# 存档与生涯状态
var career: Dictionary = SaveManagerScript.default_career()
var cached_save: Dictionary = {}
var has_valid_save := false
var has_active_save := false
var last_save_ok := false
var autosave_accum := 0.0

# 设置面板状态
var settings_return_to := "title"
var rebinding_action := ""

# 测试钩子（URL 查询参数或命令行用户参数）
var autoplay := false
var start_immediately := false
var auto_quit := false
var sim_log := false
var publish_accum := 0.0

var world: Node2D
var tug_sprite: Sprite2D
var station_sprite: Sprite2D
var station_label: Label
var pods: Array = []
var rocks: Array = []

var tug_pos := Vector2.ZERO
var tug_vel := Vector2.ZERO
var tug_angle := 0.0
var ai_move := Vector2.ZERO

var hud_layer: CanvasLayer
var overlay_layer: CanvasLayer
var quota_label: Label
var field_label: Label
var field_mods: Dictionary = {}
var route_buttons: Dictionary = {}
var hull_label: Label
var time_label: Label
var tow_label: Label
var tension_label: Label
var hint_label: Label
var msg_label: Label
var hull_bar: TextureProgressBar
var time_bar: TextureProgressBar
var quota_stars: Array = []
var pause_button: Button

var title_root: Control
var title_tagline: Label
var title_controls: Label
var title_save_label: Label
var title_continue_btn: Button
var title_settings_btn: Button

var pause_root: Control
var pause_save_label: Label
var pause_save_btn: Button
var pause_load_btn: Button
var pause_settings_btn: Button

var result_root: Control
var result_label: Label
var result_sub: Label
var result_stats: Label
var result_icon: TextureRect

var settings_root: Control
var settings_status_label: Label
var master_vol_bar: TextureProgressBar
var master_vol_val: Label
var sfx_vol_bar: TextureProgressBar
var sfx_vol_val: Label
var mute_btn: Button
var keybind_buttons: Dictionary = {}
var settings_reset_btn: Button
var settings_close_btn: Button
var master_dec_btn: Button
var master_inc_btn: Button
var sfx_dec_btn: Button
var sfx_inc_btn: Button
var sfx_test_btn: Button

var sfx := {}


func _ready() -> void:
	rng.seed = 20261224
	_parse_test_params()
	_load_game_config()
	settings_mgr.load_settings()
	_build_stars()
	_build_world()
	_build_hud()
	_build_overlays()
	_build_audio()
	_refresh_save_cache()
	_refresh_control_hints()
	_refresh_settings_ui()
	_refresh_save_ui()
	if start_immediately:
		start_game()
	else:
		show_title()


# ---------------------------------------------------------------- 数据驱动配置（M2-5）

func _load_game_config() -> void:
	if config_path_override != "":
		config_loader.load_from_file(config_path_override)
	else:
		config_loader.load_default_with_override()
	_apply_config()


func _apply_config() -> void:
	var cfg: Dictionary = config_loader.config
	var r: Dictionary = cfg.get("round", {})
	var t: Dictionary = cfg.get("tug", {})
	var av: Dictionary = cfg.get("autosave", {})

	quota_goal = int(r.get("quota_goal", 5))
	default_round_time = float(r.get("default_round_time", 90.0))
	pod_count = int(r.get("pod_count", 5))
	rock_count = int(r.get("rock_count", 7))
	pod_radius = float(r.get("pod_radius", 26.0))
	station_pos = config_loader.get_vec2("round", "station_pos", Vector2(1088.0, 152.0))
	station_deliver_radius = float(r.get("station_deliver_radius", 70.0))
	station_rock_keepout = float(r.get("station_rock_keepout", 112.0))
	station_tractor_extra_radius = float(r.get("station_tractor_extra_radius", 58.0))
	station_tractor_strength = float(r.get("station_tractor_strength", 300.0))

	tug_accel = float(t.get("accel", 1250.0))
	tug_drag = float(t.get("drag", 2.6))
	tug_max_speed = float(t.get("max_speed", 340.0))
	tug_radius = float(t.get("radius", 24.0))
	tug_spawn_pos = config_loader.get_vec2("tug", "spawn_pos", Vector2(240.0, 480.0))

	autosave_interval = float(av.get("interval_sec", 15.0))
	autosave_on_delivery = bool(av.get("on_delivery", true))
	autosave_on_pause = bool(av.get("on_pause", true))

	config_loader.apply_to_towing(towing)
	config_loader.apply_to_hazards(hazards)
	config_loader.apply_to_director(director)
	if route_override != "":
		director.set_route(route_override)
	_sync_field_modifiers()

	round_length = round_time_override if round_time_override > 0.0 else default_round_time
	hazards.round_length = round_length
	hazards.quota_goal = quota_goal

	if station_sprite != null and is_instance_valid(station_sprite):
		station_sprite.position = station_pos
	if station_label != null and is_instance_valid(station_label):
		station_label.position = station_pos + Vector2(-42.0, 80.0)
	if hud_layer != null and is_instance_valid(hud_layer):
		_rebuild_quota_stars()
	if title_tagline != null and is_instance_valid(title_tagline):
		title_tagline.text = "%d 秒内抛缆回收 %d 个漂流货舱，拖回右上角牵引站" % [int(roundf(round_length)), quota_goal]


# ---------------------------------------------------------------- 场景构建

func _build_stars() -> void:
	var star_rng := RandomNumberGenerator.new()
	star_rng.seed = 20261224
	for i in range(160):
		stars.append({
			"pos": Vector2(star_rng.randf_range(0.0, VIEW_SIZE.x), star_rng.randf_range(0.0, VIEW_SIZE.y)),
			"r": star_rng.randf_range(0.7, 2.1),
			"phase": star_rng.randf_range(0.0, TAU),
			"speed": star_rng.randf_range(0.6, 2.2),
		})


func _build_world() -> void:
	world = Node2D.new()
	world.name = "World"
	add_child(world)

	station_sprite = Sprite2D.new()
	station_sprite.texture = TEX_STATION
	station_sprite.position = station_pos
	station_sprite.scale = Vector2(1.18, 1.18)
	world.add_child(station_sprite)

	station_label = _make_label(world, "牵引站", station_pos + Vector2(-42.0, 80.0), 22, Color(0.72, 0.9, 1.0))
	station_label.size = Vector2(84.0, 30.0)
	station_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	tug_sprite = Sprite2D.new()
	tug_sprite.texture = TEX_TUG
	tug_sprite.scale = Vector2(0.62, 0.62)
	world.add_child(tug_sprite)


func _make_label(parent: Node, text: String, pos: Vector2, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.position = pos
	label.add_theme_font_override("font", FONT_MAIN)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.95))
	label.add_theme_constant_override("outline_size", max(4, int(font_size / 5.0)))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label


func _panel_style(bg: Color, border: Color, border_w: int = 2, radius: int = 12) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	sb.shadow_size = 14
	return sb


func _button_style(tex: Texture2D, tint: Color) -> StyleBoxTexture:
	var sb := StyleBoxTexture.new()
	sb.texture = tex
	sb.modulate_color = tint
	sb.texture_margin_left = 16.0
	sb.texture_margin_top = 12.0
	sb.texture_margin_right = 16.0
	sb.texture_margin_bottom = 16.0
	sb.content_margin_left = 14.0
	sb.content_margin_right = 14.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 10.0
	return sb


func _make_button(parent: Node, text: String, rect: Rect2, on_press: Callable, tint: Color, font_size: int = 24) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.position = rect.position
	btn.size = rect.size
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_font_override("font", FONT_MAIN)
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(0.92, 0.96, 1.0))
	btn.add_theme_color_override("font_focus_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_hover_pressed_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_disabled_color", Color(0.55, 0.62, 0.72, 0.8))
	btn.add_theme_stylebox_override("normal", _button_style(TEX_BTN_FLAT, tint))
	btn.add_theme_stylebox_override("hover", _button_style(TEX_BTN_GLOSS, tint.lightened(0.18)))
	btn.add_theme_stylebox_override("pressed", _button_style(TEX_BTN_FLAT, tint.darkened(0.22)))
	btn.add_theme_stylebox_override("disabled", _button_style(TEX_BTN_FLAT, tint.darkened(0.45)))
	btn.pressed.connect(on_press)
	parent.add_child(btn)
	return btn


func _make_bar(parent: Node, pos: Vector2, size: Vector2, tint: Color) -> TextureProgressBar:
	var bar := TextureProgressBar.new()
	bar.texture_under = TEX_SLIDE_GREY
	bar.texture_progress = TEX_SLIDE_COLOR
	bar.nine_patch_stretch = true
	bar.stretch_margin_left = 5
	bar.stretch_margin_top = 5
	bar.stretch_margin_right = 5
	bar.stretch_margin_bottom = 5
	bar.position = pos
	bar.size = size
	bar.tint_under = Color(0.55, 0.62, 0.75, 0.75)
	bar.tint_progress = tint
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(bar)
	return bar


func _make_icon(parent: Node, tex: Texture2D, pos: Vector2, size: Vector2, modulate: Color = Color(1, 1, 1)) -> TextureRect:
	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = tex
	icon.modulate = modulate
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(icon)
	icon.position = pos
	icon.size = size
	return icon


func _rebuild_quota_stars() -> void:
	for s in quota_stars:
		if is_instance_valid(s):
			s.queue_free()
	quota_stars.clear()
	var count := clampi(hazards.quota_goal, 1, 6)
	for i in range(count):
		var star := _make_icon(hud_layer, TEX_STAR, Vector2(206.0 + i * 27.0, 22.0), Vector2(24.0, 23.0), Color(0.34, 0.4, 0.52, 0.75))
		quota_stars.append(star)


func _build_hud() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.name = "HUD"
	hud_layer.layer = 1
	add_child(hud_layer)

	var bar := Panel.new()
	bar.add_theme_stylebox_override("panel", _panel_style(Color(0.03, 0.05, 0.1, 0.88), Color(0.3, 0.52, 0.8, 0.5), 0, 0))
	bar.position = Vector2.ZERO
	bar.size = Vector2(VIEW_SIZE.x, 66.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(bar)

	var bottom_bar := Panel.new()
	bottom_bar.add_theme_stylebox_override("panel", _panel_style(Color(0.03, 0.05, 0.1, 0.82), Color(0.3, 0.52, 0.8, 0.35), 0, 0))
	bottom_bar.position = Vector2(0.0, 684.0)
	bottom_bar.size = Vector2(VIEW_SIZE.x, 36.0)
	bottom_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(bottom_bar)

	_make_icon(hud_layer, ICON_TARGET, Vector2(20.0, 15.0), Vector2(36.0, 36.0), Color(1.0, 0.84, 0.45))
	quota_label = _make_label(hud_layer, "", Vector2(62.0, 12.0), 28, Color(1.0, 0.86, 0.55))
	quota_label.add_theme_constant_override("outline_size", 4)
	field_label = _make_label(hud_layer, "", Vector2(24.0, 72.0), 16, Color(0.68, 0.94, 0.96))
	field_label.add_theme_constant_override("outline_size", 3)
	_rebuild_quota_stars()

	hull_label = _make_label(hud_layer, "", Vector2(378.0, 6.0), 20, Color(0.75, 0.95, 0.85))
	hull_bar = _make_bar(hud_layer, Vector2(378.0, 38.0), Vector2(172.0, 14.0), Color(0.5, 0.95, 0.78))

	time_label = _make_label(hud_layer, "", Vector2(596.0, 6.0), 20, Color(0.8, 0.9, 1.0))
	time_bar = _make_bar(hud_layer, Vector2(596.0, 38.0), Vector2(172.0, 14.0), Color(0.5, 0.82, 1.0))

	tow_label = _make_label(hud_layer, "", Vector2(806.0, 6.0), 20, Color(0.92, 0.88, 0.72))
	tension_label = _make_label(hud_layer, "", Vector2(806.0, 36.0), 17, Color(0.75, 0.82, 0.92))
	tension_label.add_theme_constant_override("outline_size", 3)

	pause_button = Button.new()
	pause_button.position = Vector2(1192.0, 11.0)
	pause_button.size = Vector2(68.0, 44.0)
	pause_button.focus_mode = Control.FOCUS_NONE
	pause_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	pause_button.add_theme_stylebox_override("normal", _button_style(TEX_BTN_FLAT, Color(0.22, 0.36, 0.56)))
	pause_button.add_theme_stylebox_override("hover", _button_style(TEX_BTN_GLOSS, Color(0.32, 0.5, 0.75)))
	pause_button.add_theme_stylebox_override("pressed", _button_style(TEX_BTN_FLAT, Color(0.16, 0.27, 0.42)))
	pause_button.pressed.connect(_toggle_pause)
	hud_layer.add_child(pause_button)
	_make_icon(hud_layer, ICON_PAUSE, Vector2(1214.0, 21.0), Vector2(24.0, 24.0), Color(0.92, 0.96, 1.0))

	hint_label = _make_label(hud_layer, "", Vector2(24.0, 691.0), 15, Color(0.62, 0.72, 0.86))
	hint_label.add_theme_constant_override("outline_size", 3)

	msg_label = _make_label(hud_layer, "", Vector2(0.0, 628.0), 26, Color(1.0, 0.9, 0.6))
	msg_label.size = Vector2(VIEW_SIZE.x, 40.0)
	msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg_label.add_theme_constant_override("outline_size", 6)

	hud_layer.visible = false


func _make_overlay_root() -> Control:
	var root := Control.new()
	root.name = "OverlayRoot"
	root.position = Vector2.ZERO
	root.size = VIEW_SIZE
	root.mouse_filter = Control.MOUSE_FILTER_STOP
	root.visible = false
	var dim := ColorRect.new()
	dim.color = Color(0.01, 0.02, 0.05, 0.60)
	dim.position = Vector2.ZERO
	dim.size = VIEW_SIZE
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(dim)
	overlay_layer.add_child(root)
	return root


func _build_overlays() -> void:
	overlay_layer = CanvasLayer.new()
	overlay_layer.name = "Overlays"
	overlay_layer.layer = 2
	add_child(overlay_layer)

	# ---------- 标题界面 ----------
	# 保持「开始任务」按钮中心位于 (640, 500) 以兼容既定交互热区
	title_root = _make_overlay_root()
	var title_card := Panel.new()
	title_card.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.06, 0.12, 0.96), Color(0.35, 0.62, 0.92, 0.75), 2, 14))
	title_card.position = Vector2(290.0, 68.0)
	title_card.size = Vector2(700.0, 584.0)
	title_root.add_child(title_card)

	var title_text := _make_label(title_card, "碎星牵引站", Vector2(0.0, 20.0), 62, Color(1.0, 0.87, 0.55))
	title_text.size = Vector2(700.0, 76.0)
	title_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sub_text := _make_label(title_card, "D R I F T C O I L   S A L V A G E", Vector2(0.0, 100.0), 18, Color(0.55, 0.76, 1.0))
	sub_text.size = Vector2(700.0, 26.0)
	sub_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var line := ColorRect.new()
	line.color = Color(0.32, 0.58, 0.9, 0.45)
	line.position = Vector2(140.0, 134.0)
	line.size = Vector2(420.0, 2.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_card.add_child(line)
	title_tagline = _make_label(title_card, "%d 秒内抛缆回收 %d 个漂流货舱，拖回右上角牵引站" % [int(roundf(round_length)), quota_goal], Vector2(0.0, 148.0), 21, Color(0.88, 0.94, 1.0))
	title_tagline.size = Vector2(700.0, 30.0)
	title_tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_controls = _make_label(title_card, "", Vector2(56.0, 184.0), 16, Color(0.72, 0.82, 0.96))
	title_controls.size = Vector2(588.0, 106.0)
	title_controls.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	title_controls.add_theme_constant_override("line_spacing", 5)

	# 战术路线切换（M3-2：均衡 / 疾航 / 重载，支持鼠标点击或 1/2/3 键）
	var route_x := 64.0
	var route_specs := [
		["balanced", "1 均衡航道"],
		["swift", "2 疾航快运"],
		["heavy", "3 重载双拖"],
	]
	for idx in range(route_specs.size()):
		var rid: String = route_specs[idx][0]
		var rtxt: String = route_specs[idx][1]
		var rbtn := _make_button(title_card, rtxt, Rect2(route_x + idx * 194.0, 294.0, 184.0, 38.0), _on_select_route.bind(rid), Color(0.24, 0.38, 0.56), 17)
		route_buttons[rid] = rbtn
	_refresh_route_buttons()

	title_save_label = _make_label(title_card, "暂无存档记录", Vector2(40.0, 344.0), 16, Color(0.75, 0.9, 0.78))
	title_save_label.size = Vector2(620.0, 34.0)
	title_save_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# 主按钮：局部 (210, 400, 280, 64) → 全局中心 (640, 500)
	_make_button(title_card, "开 始 任 务", Rect2(210.0, 400.0, 280.0, 64.0), _on_start_pressed, Color(0.26, 0.55, 0.88), 28)
	# 次级按钮行：继续任务 + 设置
	title_continue_btn = _make_button(title_card, "继续任务", Rect2(124.0, 476.0, 216.0, 50.0), _on_continue_pressed, Color(0.22, 0.62, 0.48), 21)
	title_settings_btn = _make_button(title_card, "设 置", Rect2(360.0, 476.0, 216.0, 50.0), _on_open_settings_from_title, Color(0.32, 0.42, 0.58), 21)

	var start_hint := _make_label(title_card, "Enter / 抛缆键开始 · 快捷存档/读档支持刷新后恢复", Vector2(0.0, 540.0), 15, Color(0.6, 0.72, 0.88))
	start_hint.size = Vector2(700.0, 26.0)
	start_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# ---------- 暂停界面 ----------
	# 保持「继续」按钮中心位于 (640, 343)
	pause_root = _make_overlay_root()
	var pause_card := Panel.new()
	pause_card.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.06, 0.12, 0.96), Color(0.35, 0.62, 0.92, 0.75), 2, 14))
	pause_card.position = Vector2(360.0, 108.0)
	pause_card.size = Vector2(560.0, 504.0)
	pause_root.add_child(pause_card)
	var pause_title := _make_label(pause_card, "已 暂 停", Vector2(0.0, 24.0), 48, Color(1.0, 0.9, 0.62))
	pause_title.size = Vector2(560.0, 60.0)
	pause_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var pause_sub := _make_label(pause_card, "计时已冻结，可随时手动存档或调整设置", Vector2(0.0, 96.0), 18, Color(0.72, 0.84, 1.0))
	pause_sub.size = Vector2(560.0, 28.0)
	pause_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pause_save_label = _make_label(pause_card, "", Vector2(24.0, 142.0), 16, Color(0.75, 0.92, 0.80))
	pause_save_label.size = Vector2(512.0, 44.0)
	pause_save_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# 局部 (150, 206, 260, 58) → 全局 (510..770, 314..372)，中心 (640, 343)
	_make_button(pause_card, "继 续", Rect2(150.0, 206.0, 260.0, 58.0), _on_resume_pressed, Color(0.26, 0.55, 0.88), 24)
	pause_save_btn = _make_button(pause_card, "手动存档", Rect2(44.0, 276.0, 226.0, 52.0), _on_manual_save_pressed, Color(0.22, 0.58, 0.46), 20)
	pause_load_btn = _make_button(pause_card, "读取存档", Rect2(290.0, 276.0, 226.0, 52.0), _on_load_save_pressed, Color(0.26, 0.48, 0.66), 20)
	pause_settings_btn = _make_button(pause_card, "设 置", Rect2(44.0, 340.0, 226.0, 52.0), _on_open_settings_from_pause, Color(0.32, 0.42, 0.58), 20)
	_make_button(pause_card, "重新开始", Rect2(290.0, 340.0, 226.0, 52.0), _on_restart_pressed, Color(0.34, 0.42, 0.55), 20)
	_make_button(pause_card, "返回标题", Rect2(150.0, 404.0, 260.0, 50.0), _on_title_pressed, Color(0.32, 0.36, 0.45), 20)
	var pause_hint := _make_label(pause_card, "Esc 继续 · F5 存档 · F9 读档", Vector2(0.0, 466.0), 15, Color(0.55, 0.66, 0.82))
	pause_hint.size = Vector2(560.0, 24.0)
	pause_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# ---------- 结算界面 ----------
	result_root = _make_overlay_root()
	var result_card := Panel.new()
	result_card.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.06, 0.12, 0.97), Color(0.35, 0.62, 0.92, 0.8), 2, 14))
	result_card.position = Vector2(310.0, 116.0)
	result_card.size = Vector2(660.0, 492.0)
	result_root.add_child(result_card)
	result_icon = _make_icon(result_card, ICON_TROPHY, Vector2(300.0, 22.0), Vector2(60.0, 60.0), Color(1.0, 0.84, 0.45))
	result_label = _make_label(result_card, "", Vector2(0.0, 82.0), 50, Color(1.0, 0.9, 0.6))
	result_label.size = Vector2(660.0, 66.0)
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_sub = _make_label(result_card, "", Vector2(0.0, 152.0), 21, Color(0.78, 0.88, 1.0))
	result_sub.size = Vector2(660.0, 30.0)
	result_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var result_line := ColorRect.new()
	result_line.color = Color(0.32, 0.58, 0.9, 0.4)
	result_line.position = Vector2(120.0, 196.0)
	result_line.size = Vector2(420.0, 2.0)
	result_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result_card.add_child(result_line)
	result_stats = _make_label(result_card, "", Vector2(0.0, 214.0), 21, Color(0.9, 0.94, 1.0))
	result_stats.size = Vector2(660.0, 140.0)
	result_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_stats.add_theme_constant_override("line_spacing", 7)
	_make_button(result_card, "再来一局", Rect2(80.0, 366.0, 240.0, 60.0), _on_restart_pressed, Color(0.24, 0.58, 0.8), 25)
	_make_button(result_card, "返回标题", Rect2(344.0, 368.0, 236.0, 56.0), _on_title_pressed, Color(0.32, 0.36, 0.45), 22)
	var result_hint := _make_label(result_card, "按 R / Enter 快速重开", Vector2(0.0, 444.0), 16, Color(0.58, 0.7, 0.86))
	result_hint.size = Vector2(660.0, 26.0)
	result_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# ---------- 设置界面（M2-4：音量与键位改绑） ----------
	settings_root = _make_overlay_root()
	var scard := Panel.new()
	scard.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.06, 0.12, 0.98), Color(0.38, 0.66, 0.95, 0.85), 2, 14))
	scard.position = Vector2(210.0, 44.0)
	scard.size = Vector2(860.0, 632.0)
	settings_root.add_child(scard)

	var stitle := _make_label(scard, "游戏设置（音量 · 键位）", Vector2(0.0, 18.0), 34, Color(1.0, 0.88, 0.56))
	stitle.size = Vector2(860.0, 46.0)
	stitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# 音量区
	_make_label(scard, "主音量", Vector2(44.0, 82.0), 20, Color(0.86, 0.93, 1.0))
	master_dec_btn = _make_button(scard, "-", Rect2(150.0, 76.0, 48.0, 38.0), _on_master_dec, Color(0.28, 0.4, 0.58), 22)
	master_vol_bar = _make_bar(scard, Vector2(210.0, 88.0), Vector2(240.0, 14.0), Color(0.45, 0.86, 1.0))
	master_vol_bar.max_value = 100.0
	master_vol_val = _make_label(scard, "100%", Vector2(462.0, 82.0), 19, Color(0.95, 0.98, 1.0))
	master_inc_btn = _make_button(scard, "+", Rect2(534.0, 76.0, 48.0, 38.0), _on_master_inc, Color(0.28, 0.4, 0.58), 22)
	mute_btn = _make_button(scard, "静音：关", Rect2(606.0, 76.0, 210.0, 38.0), _on_toggle_mute, Color(0.3, 0.46, 0.64), 18)

	_make_label(scard, "音效音量", Vector2(44.0, 134.0), 20, Color(0.86, 0.93, 1.0))
	sfx_dec_btn = _make_button(scard, "-", Rect2(150.0, 128.0, 48.0, 38.0), _on_sfx_dec, Color(0.28, 0.4, 0.58), 22)
	sfx_vol_bar = _make_bar(scard, Vector2(210.0, 140.0), Vector2(240.0, 14.0), Color(0.48, 0.92, 0.72))
	sfx_vol_bar.max_value = 100.0
	sfx_vol_val = _make_label(scard, "85%", Vector2(462.0, 134.0), 19, Color(0.95, 0.98, 1.0))
	sfx_inc_btn = _make_button(scard, "+", Rect2(534.0, 128.0, 48.0, 38.0), _on_sfx_inc, Color(0.28, 0.4, 0.58), 22)
	sfx_test_btn = _make_button(scard, "试听音效", Rect2(606.0, 128.0, 210.0, 38.0), _on_test_sfx, Color(0.22, 0.54, 0.48), 18)

	var sdiv := ColorRect.new()
	sdiv.color = Color(0.32, 0.58, 0.9, 0.42)
	sdiv.position = Vector2(44.0, 182.0)
	sdiv.size = Vector2(772.0, 2.0)
	sdiv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scard.add_child(sdiv)

	settings_status_label = _make_label(scard, "点击右侧键位按钮后按新按键改绑（实时生效并自动保存）", Vector2(44.0, 194.0), 16, Color(0.72, 0.86, 1.0))
	settings_status_label.size = Vector2(772.0, 28.0)

	# 键位 2 列 × 6 行网格
	for i in range(REBINDABLE_ACTIONS.size()):
		var act: String = REBINDABLE_ACTIONS[i]
		var col := i % 2
		var row := int(i / 2)
		var base_x := 44.0 if col == 0 else 448.0
		var base_y := 234.0 + row * 48.0
		var lbl_text := str(SettingsManagerScript.ACTION_LABELS.get(act, act))
		_make_label(scard, lbl_text, Vector2(base_x, base_y + 7.0), 18, Color(0.86, 0.92, 1.0))
		var b := _make_button(scard, "", Rect2(base_x + 178.0, base_y, 188.0, 40.0), _on_keybind_btn_pressed.bind(act), Color(0.24, 0.38, 0.56), 18)
		keybind_buttons[act] = b

	# 暂停固定提示（右下空位）
	_make_label(scard, "暂停/返回", Vector2(448.0, 234.0 + 5 * 48.0 + 7.0), 18, Color(0.65, 0.75, 0.88))
	var esc_tag := _make_label(scard, "Esc（固定）", Vector2(626.0, 234.0 + 5 * 48.0 + 7.0), 18, Color(0.75, 0.85, 0.95))
	esc_tag.size = Vector2(188.0, 32.0)
	esc_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	settings_reset_btn = _make_button(scard, "恢复默认", Rect2(140.0, 554.0, 240.0, 50.0), _on_settings_reset, Color(0.42, 0.36, 0.34), 21)
	settings_close_btn = _make_button(scard, "保存并关闭", Rect2(480.0, 554.0, 240.0, 50.0), _on_settings_close, Color(0.24, 0.56, 0.86), 21)


func _make_sfx(stream: AudioStream, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	p.bus = SettingsManagerScript.SFX_BUS_NAME
	add_child(p)
	return p


func _build_audio() -> void:
	settings_mgr.ensure_sfx_bus()
	settings_mgr.apply_audio()
	sfx["cable"] = _make_sfx(SFX_CABLE, -4.0)
	sfx["attach"] = _make_sfx(SFX_ATTACH, -3.0)
	sfx["salvage"] = _make_sfx(SFX_SALVAGE, -2.0)
	sfx["hit"] = _make_sfx(SFX_HIT, -2.0)
	sfx["pause"] = _make_sfx(SFX_PAUSE, -8.0)
	sfx["resume"] = _make_sfx(SFX_RESUME, -8.0)
	sfx["win"] = _make_sfx(SFX_WIN, -2.0)
	sfx["lose"] = _make_sfx(SFX_LOSE, -3.0)
	sfx["detach"] = _make_sfx(SFX_DETACH, -4.0)
	sfx["click"] = _make_sfx(SFX_CLICK, -8.0)
	sfx["miss"] = _make_sfx(SFX_MISS, -6.0)
	sfx["upgrade"] = _make_sfx(SFX_UPGRADE, -2.0)
	sfx["event"] = _make_sfx(SFX_EVENT, -5.0)
	sfx["repair"] = _make_sfx(SFX_REPAIR, -3.0)


func _play_sfx(key: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if settings_mgr.muted or settings_mgr.master_volume <= 0.001 or settings_mgr.sfx_volume <= 0.001:
		return
	if sfx.has(key):
		var p: AudioStreamPlayer = sfx[key]
		p.play()


# ---------------------------------------------------------------- 设置与输入 UI（M2-4）

func _refresh_control_hints() -> void:
	var k_up := settings_mgr.get_key_name("move_up")
	var k_left := settings_mgr.get_key_name("move_left")
	var k_down := settings_mgr.get_key_name("move_down")
	var k_right := settings_mgr.get_key_name("move_right")
	var k_cable := settings_mgr.get_key_name("launch_cable")
	var k_in := settings_mgr.get_key_name("reel_in")
	var k_out := settings_mgr.get_key_name("reel_out")
	var k_det := settings_mgr.get_key_name("detach")
	var k_rst := settings_mgr.get_key_name("restart")
	var k_qs := settings_mgr.get_key_name("quick_save")
	var k_ql := settings_mgr.get_key_name("quick_load")

	if hint_label != null:
		hint_label.text = "%s%s%s%s/方向键 驾驶 · %s 抛缆 · %s/%s 收放缆 · %s 解缆 · %s 存档 · %s 读档 · Esc 暂停 · %s 重开" % [
			k_up, k_left, k_down, k_right, k_cable, k_in, k_out, k_det, k_qs, k_ql, k_rst
		]
	if title_controls != null:
		title_controls.text = "%s%s%s%s / 方向键　驾驶拖船（带惯性，满载减速）\n%s　向船头抛缆，串联挂缆最多 %d 个 · %s / %s 收放缆\n%s　解开队尾缆绳（Shift+%s 全解）· 双舱连交额外加分\n%s 手动存档 · %s 读档 · Esc 暂停 · %s 重开" % [
			k_up, k_left, k_down, k_right, k_cable, towing.max_tow, k_in, k_out, k_det, k_det, k_qs, k_ql, k_rst
		]


func _refresh_settings_ui() -> void:
	if master_vol_bar == null:
		return
	var m_pct := int(roundf(settings_mgr.master_volume * 100.0))
	var s_pct := int(roundf(settings_mgr.sfx_volume * 100.0))
	master_vol_bar.value = m_pct
	master_vol_val.text = "%d%%" % m_pct
	sfx_vol_bar.value = s_pct
	sfx_vol_val.text = "%d%%" % s_pct
	mute_btn.text = "静音：开" if settings_mgr.muted else "静音：关"
	for act in REBINDABLE_ACTIONS:
		var btn: Button = keybind_buttons[act]
		if rebinding_action == act:
			btn.text = "请按键..."
		else:
			btn.text = settings_mgr.get_key_name(act)
	if rebinding_action != "":
		var lbl := str(SettingsManagerScript.ACTION_LABELS.get(rebinding_action, rebinding_action))
		settings_status_label.text = "正在改绑「%s」：请按下新按键（按 Esc 取消）" % lbl
		settings_status_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.45))
	else:
		settings_status_label.text = "点击右侧键位按钮后按新按键改绑（实时生效并自动保存）"
		settings_status_label.add_theme_color_override("font_color", Color(0.72, 0.86, 1.0))


func _open_settings(return_to: String) -> void:
	settings_return_to = return_to
	rebinding_action = ""
	title_root.visible = false
	pause_root.visible = false
	settings_root.visible = true
	_refresh_settings_ui()
	_play_sfx("click")
	_publish_state()


func _close_settings() -> void:
	rebinding_action = ""
	settings_root.visible = false
	settings_mgr.save_settings()
	if settings_return_to == "pause" and state == "playing":
		pause_root.visible = true
	else:
		title_root.visible = true
	_refresh_control_hints()
	_play_sfx("resume")
	_publish_state()


func _on_open_settings_from_title() -> void:
	_open_settings("title")


func _on_open_settings_from_pause() -> void:
	_open_settings("pause")


func _on_master_dec() -> void:
	settings_mgr.set_master_volume(settings_mgr.master_volume - 0.1)
	settings_mgr.save_settings()
	_refresh_settings_ui()
	_play_sfx("click")
	_publish_state()


func _on_master_inc() -> void:
	settings_mgr.set_master_volume(settings_mgr.master_volume + 0.1)
	settings_mgr.save_settings()
	_refresh_settings_ui()
	_play_sfx("click")
	_publish_state()


func _on_sfx_dec() -> void:
	settings_mgr.set_sfx_volume(settings_mgr.sfx_volume - 0.1)
	settings_mgr.save_settings()
	_refresh_settings_ui()
	_play_sfx("click")
	_publish_state()


func _on_sfx_inc() -> void:
	settings_mgr.set_sfx_volume(settings_mgr.sfx_volume + 0.1)
	settings_mgr.save_settings()
	_refresh_settings_ui()
	_play_sfx("click")
	_publish_state()


func _on_toggle_mute() -> void:
	settings_mgr.toggle_muted()
	settings_mgr.save_settings()
	_refresh_settings_ui()
	_play_sfx("click")
	_publish_state()


func _on_test_sfx() -> void:
	_play_sfx("salvage")


func _on_keybind_btn_pressed(action: String) -> void:
	rebinding_action = action
	_refresh_settings_ui()
	_play_sfx("click")
	_publish_state()


func _on_settings_reset() -> void:
	rebinding_action = ""
	settings_mgr.reset_defaults(true)
	settings_mgr.save_settings()
	_refresh_control_hints()
	_refresh_settings_ui()
	settings_status_label.text = "已恢复默认音量与键位并保存"
	settings_status_label.add_theme_color_override("font_color", Color(0.65, 0.95, 0.78))
	_play_sfx("attach")
	_publish_state()


func _on_settings_close() -> void:
	_close_settings()


# ---------------------------------------------------------------- 存档与读档（M2-3）

func _refresh_save_cache() -> void:
	var res: Dictionary = save_mgr.load_data()
	if res.get("ok", false):
		cached_save = res.data
		has_valid_save = true
		var c: Dictionary = cached_save.get("career", {})
		career["best_score"] = maxi(int(career.get("best_score", 0)), int(c.get("best_score", 0)))
		career["total_delivered"] = maxi(int(career.get("total_delivered", 0)), int(c.get("total_delivered", 0)))
		career["rounds_played"] = maxi(int(career.get("rounds_played", 0)), int(c.get("rounds_played", 0)))
		career["rounds_won"] = maxi(int(career.get("rounds_won", 0)), int(c.get("rounds_won", 0)))
		var run: Dictionary = cached_save.get("run", {})
		has_active_save = bool(run.get("active", false))
	else:
		cached_save = {}
		has_valid_save = false
		has_active_save = false


func _refresh_save_ui() -> void:
	var best := int(career.get("best_score", 0))
	var total_del := int(career.get("total_delivered", 0))
	var wins := int(career.get("rounds_won", 0))
	if title_save_label != null:
		if has_active_save:
			var run: Dictionary = cached_save.get("run", {})
			var stype := "手动" if str(cached_save.get("save_type", "")) == "manual" else "自动"
			title_save_label.text = "%s存档可续玩：配额 %d/%d · 得分 %d · 船体 %d · 剩 %.1fs（生涯最高 %d）" % [
				stype,
				int(run.get("quota", 0)),
				int(run.get("quota_goal", quota_goal)),
				int(run.get("score", 0)),
				int(ceil(float(run.get("hull", 100.0)))),
				float(run.get("time_left", 0.0)),
				best,
			]
			title_save_label.add_theme_color_override("font_color", Color(0.68, 0.96, 0.78))
		elif has_valid_save:
			title_save_label.text = "生涯记录：最高分 %d · 累计回收 %d 舱 · 胜利 %d 局" % [best, total_del, wins]
			title_save_label.add_theme_color_override("font_color", Color(0.72, 0.85, 0.98))
		else:
			title_save_label.text = "尚未创建存档（对局中自动存档，支持 F5 手动存档）"
			title_save_label.add_theme_color_override("font_color", Color(0.60, 0.70, 0.84))

	if title_continue_btn != null:
		title_continue_btn.disabled = not has_active_save

	if pause_save_label != null:
		if has_active_save:
			var run2: Dictionary = cached_save.get("run", {})
			var stype2 := "手动" if str(cached_save.get("save_type", "")) == "manual" else "自动"
			pause_save_label.text = "最新%s存档：配额 %d/%d · 得分 %d · 剩 %.1fs" % [
				stype2,
				int(run2.get("quota", 0)),
				int(run2.get("quota_goal", quota_goal)),
				int(run2.get("score", 0)),
				float(run2.get("time_left", 0.0)),
			]
		else:
			pause_save_label.text = "当前尚无已保存对局进度"
	if pause_load_btn != null:
		pause_load_btn.disabled = not has_active_save


func _perform_save(save_type: String, run_active: bool) -> bool:
	var snap: Dictionary = SaveManagerScript.build_run_snapshot(
		run_active,
		round_num,
		tug_pos,
		tug_vel,
		tug_angle,
		towing,
		hazards,
		pods,
		rocks,
		director.serialize_state()
	)
	var res: Dictionary = save_mgr.save_data(career, snap, save_type)
	last_save_ok = bool(res.get("ok", false))
	if last_save_ok:
		cached_save = res.data
		has_valid_save = true
		has_active_save = run_active
		autosave_accum = 0.0
	_refresh_save_ui()
	_publish_state()
	return last_save_ok


func _manual_save() -> void:
	if state != "playing":
		return
	var ok := _perform_save("manual", true)
	if ok:
		_play_sfx("attach")
		message = "已手动存档（配额 %d/%d · 得分 %d）" % [hazards.quota, hazards.quota_goal, hazards.score]
		message_timer = 1.6
	else:
		_play_sfx("miss")
		message = "存档失败：%s" % save_mgr.last_error
		message_timer = 1.8
	_update_hud()
	_publish_state()


func _auto_save() -> void:
	if state != "playing":
		return
	_perform_save("auto", true)


func _load_saved_game() -> bool:
	var res: Dictionary = save_mgr.load_data()
	if not res.get("ok", false):
		_play_sfx("miss")
		message = "读档失败：%s" % str(res.get("error", "unknown"))
		message_timer = 1.8
		_refresh_save_cache()
		_refresh_save_ui()
		_publish_state()
		return false

	var data: Dictionary = res.data
	var run: Dictionary = data.get("run", {})
	if not bool(run.get("active", false)):
		_play_sfx("miss")
		message = "当前没有可继续的进行中存档"
		message_timer = 1.6
		_refresh_save_cache()
		_refresh_save_ui()
		_publish_state()
		return false

	# 清理旧实体节点
	_clear_world_entities()

	# 恢复生涯与系统状态
	var c: Dictionary = data.get("career", {})
	career["best_score"] = int(c.get("best_score", career.get("best_score", 0)))
	career["total_delivered"] = int(c.get("total_delivered", career.get("total_delivered", 0)))
	career["rounds_played"] = int(c.get("rounds_played", career.get("rounds_played", 0)))
	career["rounds_won"] = int(c.get("rounds_won", career.get("rounds_won", 0)))

	round_num = maxi(1, int(run.get("round_num", 1)))
	round_length = maxf(5.0, float(run.get("round_length", default_round_time)))
	var saved_goal := clampi(int(run.get("quota_goal", quota_goal)), 1, 20)
	hazards.reset(round_length, saved_goal)
	hazards.hull_max = maxf(20.0, float(run.get("hull_max", hazards.hull_max)))
	hazards.quota = maxi(0, int(run.get("quota", 0)))
	hazards.score = maxi(0, int(run.get("score", 0)))
	hazards.hull = clampf(float(run.get("hull", hazards.hull_max)), 0.0, hazards.hull_max)
	hazards.hit_cooldown = maxf(0.0, float(run.get("hit_cooldown", 0.0)))
	hazards.elapsed = maxf(0.0, float(run.get("elapsed", 0.0)))
	var saved_field = run.get("field_state", {})
	if saved_field is Dictionary and not saved_field.is_empty():
		director.deserialize_state(saved_field)
	else:
		director.reset(int(run.get("weather_seed", 0)), director.route_id)
	_sync_field_modifiers()
	_refresh_route_buttons()
	hazards.time_left = clampf(float(run.get("time_left", round_length)), 0.0, round_length)
	hazards.deliveries_streak = maxi(0, int(run.get("deliveries_streak", 0)))
	hazards.last_delivery_elapsed = float(run.get("last_delivery_elapsed", -99.0))
	hazards.urgent_triggered = bool(run.get("urgent_triggered", false))
	hazards.hits_taken = maxi(0, int(run.get("hits_taken", 0)))
	hazards.damage_taken_total = maxf(0.0, float(run.get("damage_taken_total", 0.0)))
	hazards.snaps_by_rock = maxi(0, int(run.get("snaps_by_rock", 0)))
	_rebuild_quota_stars()

	towing.reset()
	var tstats: Dictionary = run.get("towing_stats", {})
	towing.total_launches = maxi(0, int(tstats.get("total_launches", 0)))
	towing.total_attaches = maxi(0, int(tstats.get("total_attaches", 0)))
	towing.total_detaches = maxi(0, int(tstats.get("total_detaches", 0)))
	towing.total_overload_snaps = maxi(0, int(tstats.get("total_overload_snaps", 0)))

	var tug_d: Dictionary = run.get("tug", {})
	var tp = tug_d.get("pos", [tug_spawn_pos.x, tug_spawn_pos.y])
	var tv = tug_d.get("vel", [0.0, 0.0])
	tug_pos = Vector2(float(tp[0]), float(tp[1]))
	tug_vel = Vector2(float(tv[0]), float(tv[1]))
	tug_angle = float(tug_d.get("angle", 0.0))
	tug_sprite.position = tug_pos
	tug_sprite.rotation = tug_angle
	tug_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)
	world.position = Vector2.ZERO
	shake = 0.0
	ai_move = Vector2.ZERO

	# 重建漂流货舱、拖曳队列货舱、碎星
	for raw_p in run.get("pods", []):
		if raw_p is Dictionary:
			pods.append(_instantiate_pod_from_dict(SaveManagerScript.deserialize_entity_pod(raw_p)))
	for raw_tp in run.get("towed", []):
		if raw_tp is Dictionary:
			towing.towed.append(_instantiate_pod_from_dict(SaveManagerScript.deserialize_entity_pod(raw_tp)))
	for raw_r in run.get("rocks", []):
		if raw_r is Dictionary:
			rocks.append(_instantiate_rock_from_dict(SaveManagerScript.deserialize_entity_rock(raw_r)))

	cached_save = data
	has_valid_save = true
	has_active_save = true
	autosave_accum = 0.0

	state = "playing"
	paused = false
	hud_layer.visible = true
	title_root.visible = false
	pause_root.visible = false
	result_root.visible = false
	settings_root.visible = false
	message = "已读取存档（配额 %d/%d · 剩余 %.1fs）" % [hazards.quota, hazards.quota_goal, hazards.time_left]
	message_timer = 1.8
	_play_sfx("attach")
	_refresh_save_ui()
	_update_hud()
	_publish_state()
	queue_redraw()
	return true


func _on_continue_pressed() -> void:
	_play_sfx("click")
	_load_saved_game()


func _on_manual_save_pressed() -> void:
	_manual_save()


func _on_load_save_pressed() -> void:
	_load_saved_game()


# ---------------------------------------------------------------- 测试钩子

func _parse_test_params() -> void:
	var query := ""
	if OS.has_feature("web"):
		var raw = JavaScriptBridge.eval("window.location.search", true)
		if raw is String:
			query = raw
	if query.begins_with("?"):
		query = query.substr(1)
	for part in query.split("&"):
		if part == "":
			continue
		var kv := part.split("=")
		var key := kv[0]
		var value := kv[1] if kv.size() > 1 else ""
		if key == "autoplay" and value != "0":
			autoplay = true
		elif key == "start" and value != "0":
			start_immediately = true
		elif key == "round_time":
			round_time_override = maxf(1.0, float(value))
		elif key == "config":
			config_path_override = value
		elif key == "route":
			route_override = value
	for arg in OS.get_cmdline_user_args():
		if arg == "--autoplay":
			autoplay = true
		elif arg == "--start":
			start_immediately = true
		elif arg == "--auto-quit":
			auto_quit = true
		elif arg == "--sim-log":
			sim_log = true
		elif arg.begins_with("--round-time="):
			round_time_override = maxf(1.0, float(arg.get_slice("=", 1)))
		elif arg.begins_with("--config="):
			config_path_override = arg.get_slice("=", 1)
		elif arg.begins_with("--route="):
			route_override = arg.get_slice("=", 1)


func _rect_center(ctrl: Control) -> Array:
	if ctrl == null or not is_instance_valid(ctrl):
		return [0.0, 0.0]
	var r := ctrl.get_global_rect()
	var c := r.position + r.size * 0.5
	return [roundf(c.x), roundf(c.y)]


func _publish_state() -> void:
	if not OS.has_feature("web"):
		return
	var ui_points := {
		"title_continue": _rect_center(title_continue_btn),
		"title_settings": _rect_center(title_settings_btn),
		"pause_save": _rect_center(pause_save_btn),
		"pause_load": _rect_center(pause_load_btn),
		"pause_settings": _rect_center(pause_settings_btn),
		"master_dec": _rect_center(master_dec_btn),
		"master_inc": _rect_center(master_inc_btn),
		"sfx_dec": _rect_center(sfx_dec_btn),
		"sfx_inc": _rect_center(sfx_inc_btn),
		"mute": _rect_center(mute_btn),
		"settings_reset": _rect_center(settings_reset_btn),
		"settings_close": _rect_center(settings_close_btn),
	}
	for rk in route_buttons.keys():
		ui_points["route_" + rk] = _rect_center(route_buttons[rk])
	for act in REBINDABLE_ACTIONS:
		if keybind_buttons.has(act):
			ui_points["bind_" + act] = _rect_center(keybind_buttons[act])

	var payload := {
		"state": state,
		"paused": paused,
		"quota": hazards.quota,
		"quota_goal": hazards.quota_goal,
		"score": hazards.score,
		"hull": hazards.hull,
		"hull_state": hazards.get_hull_state(),
		"time_left": hazards.time_left,
		"round_length": hazards.round_length,
		"towed": towing.towed.size(),
		"max_tow": towing.max_tow,
		"tension": towing.max_tension(),
		"overload": towing.max_overload_ratio(),
		"rope_len": towing.average_rope_length(),
		"cable_active": towing.cable_active,
		"hits_taken": hazards.hits_taken,
		"snaps_by_rock": hazards.snaps_by_rock,
		"streak": hazards.deliveries_streak,
		"tug_x": tug_pos.x,
		"tug_y": tug_pos.y,
		"round": round_num,
		"autoplay": autoplay,
		"title_visible": title_root.visible,
		"pause_visible": pause_root.visible,
		"result_visible": result_root.visible,
		"settings_visible": settings_root.visible,
		"rebinding_action": rebinding_action,
		"master_volume": settings_mgr.master_volume,
		"sfx_volume": settings_mgr.sfx_volume,
		"muted": settings_mgr.muted,
		"keybinds": settings_mgr.get_keybind_strings(),
		"has_save": has_valid_save,
		"has_active_save": has_active_save,
		"save_type": save_mgr.last_save_type,
		"last_save_ok": last_save_ok,
		"userfs_persistent": OS.is_userfs_persistent(),
		"career_best_score": int(career.get("best_score", 0)),
		"career_total_delivered": int(career.get("total_delivered", 0)),
		"career_rounds_won": int(career.get("rounds_won", 0)),
		"config_source": config_loader.source_path,
		"config_version": int(config_loader.config.get("schema_version", 1)),
		"station_level": director.station_level,
		"station_energy": director.station_energy,
		"station_name": str(field_mods.get("station_name", "基础阵列")),
		"route_id": director.route_id,
		"phase_id": director.phase_id,
		"active_event": director.active_event,
		"events_triggered": director.events_triggered,
		"emp_active": director.emp_timer > 0.0,
		"pod_type_count": (config_loader.config.get("pod_types", []) as Array).size(),
		"rock_tier_count": (config_loader.config.get("hazards", {}).get("rock_tiers", {}) as Dictionary).size(),
		"ui": ui_points,
	}
	JavaScriptBridge.eval("window.__driftcoil = %s; window.__driftcoilReady = true;" % JSON.stringify(payload), true)


# ---------------------------------------------------------------- 流程

func show_title() -> void:
	_setup_round()
	state = "title"
	paused = false
	round_num = 0
	hud_layer.visible = false
	title_root.visible = true
	pause_root.visible = false
	result_root.visible = false
	settings_root.visible = false
	_refresh_save_cache()
	_refresh_save_ui()
	_update_hud()
	_publish_state()
	queue_redraw()


func start_game() -> void:
	round_num += 1
	_setup_round()
	state = "playing"
	paused = false
	autosave_accum = 0.0
	hud_layer.visible = true
	title_root.visible = false
	pause_root.visible = false
	result_root.visible = false
	settings_root.visible = false
	_update_hud()
	_publish_state()
	queue_redraw()


func _clear_world_entities() -> void:
	for pod in pods:
		if pod.has("node") and is_instance_valid(pod.node):
			pod.node.queue_free()
	for rock in rocks:
		if rock.has("node") and is_instance_valid(rock.node):
			rock.node.queue_free()
	for pod in towing.towed:
		if pod.has("node") and is_instance_valid(pod.node):
			pod.node.queue_free()
	pods.clear()
	rocks.clear()


func _setup_round() -> void:
	rng.seed = 20261224
	type_rng.seed = 20261224
	_clear_world_entities()

	towing.reset()
	hazards.reset(round_length, quota_goal)
	var wseed := (20261227 + round_num * 97) if autoplay else randi_range(1, 65535)
	director.reset(wseed, director.route_id)
	_sync_field_modifiers()
	_rebuild_quota_stars()

	shake = 0.0
	message = ""
	message_timer = 0.0
	ai_move = Vector2.ZERO
	tug_pos = tug_spawn_pos
	tug_vel = Vector2.ZERO
	tug_angle = 0.0
	tug_sprite.position = tug_pos
	tug_sprite.rotation = tug_angle
	tug_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)
	world.position = Vector2.ZERO

	for i in range(pod_count):
		_spawn_pod()
	for i in range(rock_count):
		_spawn_rock()


func _instantiate_pod_from_dict(pod_data: Dictionary) -> Dictionary:
	var sprite := Sprite2D.new()
	var tex_idx: int = clampi(int(pod_data.get("tex_idx", 0)), 0, TEX_PODS.size() - 1)
	sprite.texture = TEX_PODS[tex_idx]
	sprite.position = pod_data.pos
	match str(pod_data.get("type_id", "")):
		"core":
			sprite.modulate = Color(1.0, 0.92, 0.58, 1.0)
		"repair", "med":
			sprite.modulate = Color(0.72, 1.0, 0.80, 1.0)
		"chrono":
			sprite.modulate = Color(0.72, 0.94, 1.0, 1.0)
	sprite.scale = Vector2(0.56, 0.56)
	sprite.rotation = float(pod_data.get("rot", 0.0))
	world.add_child(sprite)
	pod_data["node"] = sprite
	pod_data["tex_idx"] = tex_idx
	return pod_data


func _spawn_pod() -> void:
	var pos := _random_field_pos(170.0, 180.0)
	var angle := rng.randf_range(0.0, TAU)
	var base_speed := rng.randf_range(18.0, 46.0)
	var tex_idx: int = rng.randi_range(0, 3)
	var rot := rng.randf_range(-PI, PI)
	var spin := rng.randf_range(-0.45, 0.45)
	var ptype: Dictionary = config_loader.pick_pod_type(type_rng, director.get_pod_weight_multipliers())
	var indices: Array = ptype.get("sprite_indices", [tex_idx])
	if not indices.is_empty():
		tex_idx = clampi(int(indices[type_rng.randi_range(0, indices.size() - 1)]), 0, TEX_PODS.size() - 1)
	var spd_min: float = float(ptype.get("speed_min", 18.0))
	var spd_max: float = float(ptype.get("speed_max", 46.0))
	var speed := clampf(base_speed, spd_min, spd_max)
	var pod_data := {
		"pos": pos,
		"vel": Vector2.RIGHT.rotated(angle) * speed,
		"spin": spin,
		"rot": rot,
		"radius": float(ptype.get("radius", pod_radius)),
		"mass": float(ptype.get("mass", 1.0)),
		"score_mult": float(ptype.get("score_mult", 1.0)),
		"type_id": str(ptype.get("id", "standard")),
		"label": str(ptype.get("label", "标准货舱")),
		"repair_hull": float(ptype.get("repair_hull", 0.0)),
		"bonus_time": float(ptype.get("bonus_time", 0.0)),
		"station_energy": int(ptype.get("station_energy", 1)),
		"tex_idx": tex_idx,
	}
	pods.append(_instantiate_pod_from_dict(pod_data))


func _instantiate_rock_from_dict(rock_data: Dictionary) -> Dictionary:
	var sprite := Sprite2D.new()
	var tex_idx: int = clampi(int(rock_data.get("tex_idx", 0)), 0, TEX_ROCKS.size() - 1)
	sprite.texture = TEX_ROCKS[tex_idx]
	sprite.position = rock_data.pos
	var scale_factor: float = float(rock_data.get("scale", 0.55))
	sprite.scale = Vector2(scale_factor, scale_factor)
	var tier := str(rock_data.get("tier", "medium"))
	if tier == "large":
		sprite.modulate = Color(1.0, 0.86, 0.80, 1.0)
	elif tier == "small":
		sprite.modulate = Color(0.86, 0.94, 1.0, 1.0)
	elif tier == "ion":
		sprite.modulate = Color(0.90, 0.72, 1.0, 1.0)
	elif tier == "magma":
		sprite.modulate = Color(1.0, 0.68, 0.56, 1.0)
	sprite.rotation = float(rock_data.get("rot", 0.0))
	world.add_child(sprite)
	rock_data["node"] = sprite
	rock_data["tex_idx"] = tex_idx
	return rock_data


func _spawn_rock() -> void:
	var pos := _random_field_pos(140.0, 190.0)
	var angle := rng.randf_range(0.0, TAU)
	var spec: Dictionary = hazards.make_rock_spec(rng)
	var tex_idx: int = rng.randi_range(0, 5)
	var spec_indices: Array = spec.get("sprite_indices", [])
	if not spec_indices.is_empty():
		tex_idx = clampi(int(spec_indices[type_rng.randi_range(0, spec_indices.size() - 1)]), 0, TEX_ROCKS.size() - 1)
	var rot := rng.randf_range(-PI, PI)
	var rock_data := {
		"pos": pos,
		"vel": Vector2.RIGHT.rotated(angle) * float(spec.speed),
		"spin": float(spec.spin),
		"rot": rot,
		"radius": float(spec.radius),
		"damage": float(spec.damage),
		"mass": float(spec.mass),
		"tier": str(spec.tier),
		"scale": float(spec.scale),
		"tex_idx": tex_idx,
		"emp_slow_sec": float(spec.get("emp_slow_sec", 0.0)),
		"emp_slow_mult": float(spec.get("emp_slow_mult", 1.0)),
	}
	rocks.append(_instantiate_rock_from_dict(rock_data))


func _random_field_pos(min_station_dist: float, min_tug_dist: float) -> Vector2:
	var inset := 72.0
	for attempt in range(60):
		var candidate := Vector2(
			rng.randf_range(PLAY_RECT.position.x + inset, PLAY_RECT.end.x - inset),
			rng.randf_range(PLAY_RECT.position.y + inset, PLAY_RECT.end.y - inset)
		)
		if candidate.distance_to(station_pos) < min_station_dist:
			continue
		if candidate.distance_to(tug_spawn_pos) < min_tug_dist:
			continue
		var ok := true
		for pod in pods:
			if candidate.distance_to(pod.pos) < 118.0:
				ok = false
				break
		if ok:
			for rock in rocks:
				if candidate.distance_to(rock.pos) < 112.0:
					ok = false
					break
		if ok:
			return candidate
	return Vector2(
		rng.randf_range(PLAY_RECT.position.x + inset, PLAY_RECT.end.x - inset),
		rng.randf_range(PLAY_RECT.position.y + inset, PLAY_RECT.end.y - inset)
	)


func _on_start_pressed() -> void:
	_play_sfx("click")
	start_game()


func _on_restart_pressed() -> void:
	_play_sfx("click")
	start_game()


func _on_title_pressed() -> void:
	_play_sfx("click")
	show_title()


func _on_resume_pressed() -> void:
	_toggle_pause()


func _toggle_pause() -> void:
	if state != "playing":
		return
	paused = not paused
	pause_root.visible = paused
	if paused:
		if autosave_on_pause:
			_auto_save()
		_refresh_save_ui()
		_play_sfx("pause")
	else:
		settings_root.visible = false
		_play_sfx("resume")
	_publish_state()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key_event := event as InputEventKey
	var key := key_event.keycode

	# 设置界面优先接管键盘（支持按键改绑）
	if settings_root.visible:
		if rebinding_action != "":
			if key == KEY_ESCAPE:
				rebinding_action = ""
				_refresh_settings_ui()
				_play_sfx("click")
				_publish_state()
				return
			var res: Dictionary = settings_mgr.rebind_action(rebinding_action, key)
			if res.get("ok", false):
				var done_act := rebinding_action
				rebinding_action = ""
				settings_mgr.save_settings()
				_refresh_control_hints()
				_refresh_settings_ui()
				var lbl := str(SettingsManagerScript.ACTION_LABELS.get(done_act, done_act))
				var msg_txt := "已将「%s」改绑为 %s 并保存" % [lbl, str(res.key)]
				if str(res.get("swapped_with", "")) != "":
					var sw_lbl := str(SettingsManagerScript.ACTION_LABELS.get(res.swapped_with, res.swapped_with))
					msg_txt += "（与「%s」互换）" % sw_lbl
				settings_status_label.text = msg_txt
				settings_status_label.add_theme_color_override("font_color", Color(0.65, 0.96, 0.78))
				_play_sfx("attach")
				_publish_state()
			else:
				settings_status_label.text = "该按键不可绑定，请按其他字母/数字/功能键"
				settings_status_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
				_play_sfx("miss")
			return
		if key == KEY_ESCAPE:
			_close_settings()
		return

	if event.is_action_pressed("pause") or key == KEY_ESCAPE:
		if state == "playing":
			_toggle_pause()
		elif state == "title":
			pass
		else:
			_on_title_pressed()
	elif event.is_action_pressed("quick_save"):
		if state == "playing":
			_manual_save()
	elif event.is_action_pressed("quick_load"):
		if state == "playing" or state == "title":
			_load_saved_game()
	elif event.is_action_pressed("restart"):
		if state != "title":
			_on_restart_pressed()
	elif key == KEY_ENTER or key == KEY_KP_ENTER:
		if state == "title" or state == "won" or state == "lost":
			_on_restart_pressed()
	elif event.is_action_pressed("launch_cable"):
		if state == "title":
			_on_start_pressed()
		elif state == "won" or state == "lost":
			_on_restart_pressed()
		elif state == "playing" and not paused:
			_launch_cable()
	elif event.is_action_pressed("detach"):
		if state == "playing" and not paused:
			if key_event.shift_pressed:
				_detach_all()
			else:
				_detach_last()
	elif key == KEY_1:
		if state == "title" or (state == "playing" and not paused):
			_on_select_route("balanced")
	elif key == KEY_2:
		if state == "title" or (state == "playing" and not paused):
			_on_select_route("swift")
	elif key == KEY_3:
		if state == "title" or (state == "playing" and not paused):
			_on_select_route("heavy")


# ---------------------------------------------------------------- 主循环

func _process(delta: float) -> void:
	if state == "title":
		bg_elapsed += delta
		hazards.step_drifters(pods, delta, PLAY_RECT, pod_radius)
		hazards.step_drifters(rocks, delta, PLAY_RECT, 28.0)
		hazards.deflect_rocks_from_station(rocks, station_pos, station_rock_keepout, delta)
		hazards.resolve_rock_rock_collisions(rocks)
		_sync_sprites(pods)
		_sync_sprites(rocks)
		queue_redraw()
		return

	if state == "playing" and not paused:
		bg_elapsed += delta
		var timer_ev: Dictionary = hazards.step_timer(delta)
		if timer_ev.urgent_just_entered:
			message = "警告：剩余不足 %d 秒！" % int(roundf(hazards.urgent_threshold))
			message_timer = 1.6
			_play_sfx("miss")

		var dir_ev: Dictionary = director.step(delta, hazards.quota, hazards.quota_goal, hazards.elapsed, hazards.round_length)
		_sync_field_modifiers()
		if str(dir_ev.get("event_started", "")) != "":
			_play_sfx("event")
			message = "空间事件：%s（%.0fs）" % [director.active_event_label, director.event_time_left]
			message_timer = 2.0
		elif bool(dir_ev.get("phase_changed", false)):
			message = "进入 %s" % director.phase_label
			message_timer = 1.6

		shake = maxf(0.0, shake - 34.0 * delta)
		message_timer = maxf(0.0, message_timer - delta)
		if message_timer <= 0.0:
			message = ""
		if shake > 0.5:
			world.position = Vector2(rng.randf_range(-shake, shake), rng.randf_range(-shake, shake))
		else:
			world.position = Vector2.ZERO

		if autoplay:
			_autoplay_control(delta)
		else:
			_handle_rope_adjust_input(delta)

		_update_tug(delta)
		if state == "playing":
			_update_cable(delta)
			_update_towed(delta)
			_update_drifters(delta)
			_check_delivery()

		if state == "playing":
			var outcome: Dictionary = hazards.evaluate_outcome()
			if outcome.finished:
				_finish_round(outcome.won, str(outcome.reason))
			else:
				autosave_accum += delta
				if autosave_accum >= autosave_interval:
					_auto_save()

		_update_hud()
		publish_accum += delta
		if publish_accum >= 0.2:
			publish_accum = 0.0
			_publish_state()
	queue_redraw()


func _handle_rope_adjust_input(delta: float) -> void:
	if towing.towed.is_empty():
		return
	var adjust := 0.0
	if Input.is_action_pressed("reel_in"):
		adjust -= towing.rope_adjust_speed * delta
	if Input.is_action_pressed("reel_out"):
		adjust += towing.rope_adjust_speed * delta
	if not is_zero_approx(adjust):
		towing.adjust_rope_length(adjust)


func _update_tug(delta: float) -> void:
	var input_dir := Vector2.ZERO
	if autoplay:
		input_dir = ai_move
	else:
		if Input.is_action_pressed("move_left"):
			input_dir.x -= 1.0
		if Input.is_action_pressed("move_right"):
			input_dir.x += 1.0
		if Input.is_action_pressed("move_up"):
			input_dir.y -= 1.0
		if Input.is_action_pressed("move_down"):
			input_dir.y += 1.0

	if input_dir.length_squared() > 0.0:
		var drive := input_dir if input_dir.length() <= 1.0 else input_dir.normalized()
		tug_vel += drive * tug_accel * towing.get_accel_multiplier() * delta
	var wind_f: Vector2 = field_mods.get("wind_force", Vector2.ZERO)
	if wind_f.length_squared() > 0.01:
		tug_vel += wind_f * delta
	tug_vel *= exp(-tug_drag * delta)
	var max_speed := tug_max_speed * towing.get_max_speed_multiplier()
	if tug_vel.length() > max_speed:
		tug_vel = tug_vel.normalized() * max_speed
	tug_pos += tug_vel * delta

	var min_x := PLAY_RECT.position.x + tug_radius
	var max_x := PLAY_RECT.end.x - tug_radius
	var min_y := PLAY_RECT.position.y + tug_radius
	var max_y := PLAY_RECT.end.y - tug_radius
	if tug_pos.x < min_x:
		tug_pos.x = min_x
		tug_vel.x = absf(tug_vel.x) * 0.35
	elif tug_pos.x > max_x:
		tug_pos.x = max_x
		tug_vel.x = -absf(tug_vel.x) * 0.35
	if tug_pos.y < min_y:
		tug_pos.y = min_y
		tug_vel.y = absf(tug_vel.y) * 0.35
	elif tug_pos.y > max_y:
		tug_pos.y = max_y
		tug_vel.y = -absf(tug_vel.y) * 0.35

	if tug_vel.length() > 24.0:
		tug_angle = lerp_angle(tug_angle, tug_vel.angle(), clampf(9.0 * delta, 0.0, 1.0))
	elif input_dir.length_squared() > 0.0:
		tug_angle = lerp_angle(tug_angle, input_dir.angle(), clampf(7.0 * delta, 0.0, 1.0))

	tug_sprite.position = tug_pos
	tug_sprite.rotation = tug_angle
	if hazards.hit_cooldown > 0.0:
		var blink := 0.55 + 0.45 * sin(bg_elapsed * 28.0)
		tug_sprite.modulate = Color(1.0, 0.45 + 0.55 * blink, 0.45 + 0.55 * blink, 1.0)
	elif director.emp_timer > 0.0:
		var emp_pulse := 0.65 + 0.35 * sin(bg_elapsed * 18.0)
		tug_sprite.modulate = Color(0.75 + 0.25 * emp_pulse, 0.65, 1.0, 1.0)
	else:
		tug_sprite.modulate = Color(1.0, 1.0, 1.0, 1.0)

	var hit_res: Dictionary = hazards.resolve_tug_rock_collision(tug_pos, tug_vel, tug_radius, rocks)
	if hit_res.get("hit", false):
		tug_vel = hit_res.new_tug_vel
		shake = maxf(shake, float(hit_res.shake))
		_play_sfx("hit")
		var emp_hit := director.apply_emp_from_rock(hit_res)
		if emp_hit:
			_sync_field_modifiers()
		var dmg := int(roundf(float(hit_res.damage)))
		if sim_log:
			print("[%.1f] HIT rock tier=%s dmg=%d hull=%.0f emp=%s" % [hazards.elapsed, str(hit_res.tier), dmg, hazards.hull, str(emp_hit)])
		message = "离子减速！船体受损 -%d" % dmg if emp_hit else "船体受损 -%d" % dmg
		message_timer = 1.4
		if hit_res.destroyed:
			_finish_round(false, "船体破损归零")


func _launch_cable() -> void:
	if state != "playing" or paused:
		return
	var res: Dictionary = towing.launch_cable(tug_pos, tug_angle)
	if not res.ok:
		if res.reason == "full":
			message = "拖缆已满载（%d/%d），按 %s 解缆" % [towing.towed.size(), towing.max_tow, settings_mgr.get_key_name("detach")]
			message_timer = 1.1
			_play_sfx("miss")
		return
	_play_sfx("cable")


func _update_cable(delta: float) -> void:
	var ev: Dictionary = towing.step_cable(delta, tug_pos, tug_vel, pods, rocks, true)
	match ev.event:
		"hit":
			_play_sfx("attach")
			if sim_log:
				print("[%.1f] attach pod -> tow=%d quota=%d" % [hazards.elapsed, towing.towed.size(), hazards.quota])
			message = "缆绳命中货舱！拖曳 %d/%d" % [towing.towed.size(), towing.max_tow]
			message_timer = 1.2
		"blocked":
			_play_sfx("miss")
			if sim_log:
				print("[%.1f] cable BLOCKED by rock" % hazards.elapsed)
			message = "缆绳被碎星弹开"
			message_timer = 1.0
		"miss":
			_play_sfx("miss")
			if sim_log:
				print("[%.1f] cable MISS" % hazards.elapsed)
			message = "缆绳空放"
			message_timer = 0.9


func _detach_last() -> void:
	if state != "playing" or paused:
		return
	var res: Dictionary = towing.detach_last(tug_pos, tug_vel, pods, rng)
	if not res.ok:
		message = "当前没有挂缆"
		message_timer = 0.9
		return
	_play_sfx("detach")
	message = "已解缆 · 拖曳 %d/%d" % [towing.towed.size(), towing.max_tow]
	message_timer = 1.1


func _detach_all() -> void:
	if state != "playing" or paused:
		return
	var detached: Array = towing.detach_all(tug_pos, tug_vel, pods, rng)
	if detached.is_empty():
		message = "当前没有挂缆"
		message_timer = 0.9
		return
	_play_sfx("detach")
	message = "已全部解缆（%d 个）" % detached.size()
	message_timer = 1.1


func _on_select_route(rid: String) -> void:
	if not director.set_route(rid):
		return
	_sync_field_modifiers()
	_refresh_route_buttons()
	_play_sfx("click")
	if state == "playing":
		message = "切换航道：%s" % str(field_mods.get("route_label", rid))
		message_timer = 1.3
		_update_hud()
	_publish_state()


func _refresh_route_buttons() -> void:
	for rid in route_buttons.keys():
		var btn: Button = route_buttons[rid]
		if not is_instance_valid(btn):
			continue
		var selected: bool = (rid == director.route_id)
		var tint := Color(0.22, 0.62, 0.52) if selected else Color(0.24, 0.36, 0.52)
		btn.add_theme_stylebox_override("normal", _button_style(TEX_BTN_GLOSS if selected else TEX_BTN_FLAT, tint))
		btn.add_theme_stylebox_override("hover", _button_style(TEX_BTN_GLOSS, tint.lightened(0.15)))


func _sync_field_modifiers() -> void:
	field_mods = director.get_effective_modifiers(config_loader.config)
	station_tractor_extra_radius = float(field_mods.get("tractor_extra_radius", station_tractor_extra_radius))
	station_tractor_strength = float(field_mods.get("tractor_strength", station_tractor_strength))
	tug_accel = float(field_mods.get("tug_accel", tug_accel))
	tug_max_speed = float(field_mods.get("tug_max_speed", tug_max_speed))
	towing.cable_speed = float(field_mods.get("cable_speed", towing.cable_speed))
	towing.load_accel_factor = float(field_mods.get("load_accel_factor", towing.load_accel_factor))
	towing.load_speed_factor = float(field_mods.get("load_speed_factor", towing.load_speed_factor))
	towing.overload_snap_time = float(field_mods.get("overload_snap_time", towing.overload_snap_time))
	hazards.damage_mult = float(field_mods.get("damage_mult", 1.0))
	hazards.rock_speed_mult = float(field_mods.get("rock_speed_mult", 1.0))
	hazards.score_mult_bonus = float(field_mods.get("score_mult", 1.0))
	hazards.streak_window_bonus = float(field_mods.get("streak_window_bonus", 0.0))

	if station_sprite != null and is_instance_valid(station_sprite):
		var st_idx := clampi(director.station_level - 1, 0, TEX_STATIONS.size() - 1)
		station_sprite.texture = TEX_STATIONS[st_idx]
	if station_label != null and is_instance_valid(station_label):
		station_label.text = "牵引站 Lv.%d" % director.station_level
	if field_label != null and is_instance_valid(field_label):
		var ev_str := director.active_event_label
		if director.active_event != "calm" and director.event_time_left > 0.0:
			ev_str = "%s %.0fs" % [director.active_event_label, ceilf(director.event_time_left)]
		var emp_str := "  [EMP减速]" if director.emp_timer > 0.0 else ""
		field_label.text = "站 Lv.%d %s  ·  %s  ·  事件:%s  ·  路线:%s(1/2/3)%s" % [
			director.station_level,
			str(field_mods.get("station_name", "基础阵列")),
			director.phase_label,
			ev_str,
			str(field_mods.get("route_short", "均衡")),
			emp_str,
		]
		if director.active_event == "ion_storm":
			field_label.add_theme_color_override("font_color", Color(0.95, 0.62, 1.0))
		elif director.active_event == "salvage_rush":
			field_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.48))
		elif director.active_event == "solar_wind":
			field_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.52))
		elif director.active_event == "tractor_surge":
			field_label.add_theme_color_override("font_color", Color(0.55, 0.96, 1.0))
		else:
			field_label.add_theme_color_override("font_color", Color(0.68, 0.94, 0.96))


func _update_towed(delta: float) -> void:
	towing.apply_station_tractor(delta, station_pos, station_deliver_radius + station_tractor_extra_radius, station_tractor_strength)
	var tow_ev: Dictionary = towing.step_towed(delta, tug_pos, tug_vel, PLAY_RECT, pods, rng)
	if not tow_ev.overload_snapped.is_empty():
		_play_sfx("hit")
		shake = maxf(shake, 7.0)
		message = "缆绳持续过载崩断！"
		message_timer = 1.4
		if sim_log:
			print("[%.1f] SNAP overload" % hazards.elapsed)

	var snap_events: Array = hazards.resolve_towed_rock_collisions(towing, rocks, pods, rng)
	if not snap_events.is_empty():
		_play_sfx("hit")
		shake = maxf(shake, 8.0)
		message = "货舱撞上碎星，缆绳崩断！"
		message_timer = 1.4
		if sim_log:
			print("[%.1f] SNAP pod-rock count=%d" % [hazards.elapsed, snap_events.size()])

	_sync_sprites(towing.towed)


func _update_drifters(delta: float) -> void:
	var wind_f: Vector2 = field_mods.get("wind_force", Vector2.ZERO)
	if wind_f.length_squared() > 0.01:
		for pod in pods:
			pod.vel = (pod.vel + wind_f * 0.25 * delta).limit_length(95.0)
	hazards.step_drifters(pods, delta, PLAY_RECT, pod_radius, 1.0)
	hazards.step_drifters(rocks, delta, PLAY_RECT, 28.0, hazards.rock_speed_mult)
	hazards.deflect_rocks_from_station(rocks, station_pos, station_rock_keepout, delta)
	hazards.resolve_rock_rock_collisions(rocks)
	hazards.resolve_rock_pod_collisions(rocks, pods)
	_sync_sprites(pods)
	_sync_sprites(rocks)


func _sync_sprites(items: Array) -> void:
	for item in items:
		if item.has("node") and is_instance_valid(item.node):
			item.node.position = item.pos
			item.node.rotation = float(item.get("rot", 0.0))


func _check_delivery() -> void:
	var res: Dictionary = hazards.process_deliveries(towing, station_pos, station_deliver_radius)
	if res.delivered.is_empty():
		return
	for entry in res.delivered:
		var pod: Dictionary = entry.pod
		var dir_res: Dictionary = director.on_pod_delivered(pod, hazards)
		_sync_field_modifiers()
		if pod.has("node") and is_instance_valid(pod.node):
			pod.node.queue_free()
		if bool(dir_res.get("upgraded", false)):
			_play_sfx("upgrade")
		elif float(dir_res.get("repaired_hull", 0.0)) > 0.5:
			_play_sfx("repair")
		else:
			_play_sfx("salvage")
		var pts: int = int(entry.points)
		var streak: int = int(entry.streak)
		var extras: PackedStringArray = []
		if streak >= 2:
			extras.append("连交×%d" % streak)
		if float(dir_res.get("repaired_hull", 0.0)) > 0.5:
			extras.append("船体+%d" % int(roundf(float(dir_res.repaired_hull))))
		if float(dir_res.get("time_added", 0.0)) > 0.2:
			extras.append("时间+%.0fs" % float(dir_res.time_added))
		if bool(dir_res.get("upgraded", false)):
			extras.append("牵引站升至Lv.%d!" % int(dir_res.station_level))
		if sim_log:
			print("[%.1f] deliver type=%s quota=%d score=%d streak=%d st_lv=%d" % [
				hazards.elapsed, str(pod.get("type_id", "standard")), hazards.quota, hazards.score, streak, director.station_level
			])
		if extras.is_empty():
			message = "回收%s +%d" % [str(pod.get("label", "货舱")), pts]
		else:
			message = "回收%s +%d（%s）" % [str(pod.get("label", "货舱")), pts, " · ".join(extras)]
		message_timer = 1.8
		if not res.won:
			_spawn_pod()
	if res.won:
		_finish_round(true, "")
	elif autosave_on_delivery:
		_auto_save()


func _finish_round(won: bool, reason: String) -> void:
	state = "won" if won else "lost"
	paused = false
	towing.cancel_cable()
	ai_move = Vector2.ZERO
	career["rounds_played"] = int(career.get("rounds_played", 0)) + 1
	if won:
		career["rounds_won"] = int(career.get("rounds_won", 0)) + 1
	career["best_score"] = maxi(int(career.get("best_score", 0)), hazards.score)
	career["total_delivered"] = int(career.get("total_delivered", 0)) + hazards.quota
	_perform_save("auto", false)

	if won:
		_play_sfx("win")
	else:
		_play_sfx("lose")
	result_root.visible = true
	pause_root.visible = false
	title_root.visible = false
	settings_root.visible = false
	result_label.text = "回收完成！" if won else "任务失败"
	result_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.55) if won else Color(1.0, 0.55, 0.48))
	result_sub.text = "配额达标，拖船安全返航" if won else reason
	result_icon.modulate = Color(1.0, 0.84, 0.45) if won else Color(0.6, 0.68, 0.8, 0.8)
	result_stats.text = "得分 %d（生涯最高 %d）　　配额 %d / %d\n船体 %d　　剩余时间 %.1f 秒\n受撞 %d 次 · 断缆 %d 次　　用时 %.1f 秒（第 %d 局）" % [
		hazards.score, int(career.get("best_score", 0)), hazards.quota, hazards.quota_goal,
		int(ceil(hazards.hull)), maxf(hazards.time_left, 0.0),
		hazards.hits_taken, hazards.snaps_by_rock + towing.total_overload_snaps,
		hazards.elapsed, round_num
	]
	_update_hud()
	_publish_state()
	queue_redraw()
	if auto_quit:
		for p in sfx.values():
			(p as AudioStreamPlayer).stop()
		print("DRIFTCOIL_RESULT state=%s quota=%d score=%d hull=%.1f time_left=%.2f elapsed=%.2f round=%d hits=%d snaps=%d" % [
			state, hazards.quota, hazards.score, hazards.hull, hazards.time_left, hazards.elapsed, round_num,
			hazards.hits_taken, hazards.snaps_by_rock + towing.total_overload_snaps
		])
		get_tree().quit(0 if won else 1)


func _exit_tree() -> void:
	for p in sfx.values():
		if is_instance_valid(p):
			(p as AudioStreamPlayer).stop()
	towing.reset()
	pods.clear()
	rocks.clear()


func _update_hud() -> void:
	quota_label.text = "配额 %d / %d" % [hazards.quota, hazards.quota_goal]
	for i in range(quota_stars.size()):
		var star: TextureRect = quota_stars[i]
		if i < hazards.quota:
			star.modulate = Color(1.0, 0.82, 0.35)
		else:
			star.modulate = Color(0.34, 0.4, 0.52, 0.75)

	hull_label.text = "船体 %d" % int(ceil(hazards.hull))
	hull_bar.max_value = hazards.hull_max
	hull_bar.value = hazards.hull
	var hull_state := hazards.get_hull_state()
	if hull_state == "critical" or hull_state == "destroyed":
		hull_bar.tint_progress = Color(1.0, 0.42, 0.38)
		hull_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.42))
	elif hull_state == "damaged":
		hull_bar.tint_progress = Color(1.0, 0.78, 0.40)
		hull_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.52))
	else:
		hull_bar.tint_progress = Color(0.5, 0.95, 0.78)
		hull_label.add_theme_color_override("font_color", Color(0.75, 0.95, 0.85))

	time_label.text = "时间 %.1f s" % maxf(hazards.time_left, 0.0)
	time_bar.max_value = hazards.round_length
	time_bar.value = maxf(hazards.time_left, 0.0)
	if hazards.is_time_critical() or hazards.time_left <= 0.0:
		time_bar.tint_progress = Color(1.0, 0.55, 0.35)
		time_label.add_theme_color_override("font_color", Color(1.0, 0.62, 0.4))
	else:
		time_bar.tint_progress = Color(0.5, 0.82, 1.0)
		time_label.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))

	tow_label.text = "拖曳 %d / %d" % [towing.towed.size(), towing.max_tow]
	if towing.towed.is_empty():
		tension_label.text = "张力 --"
		tension_label.add_theme_color_override("font_color", Color(0.62, 0.7, 0.82))
	else:
		var t := towing.max_tension()
		var ov := towing.max_overload_ratio()
		var avg_len := int(roundf(towing.average_rope_length()))
		if ov > 0.35:
			tension_label.text = "缆%d · 过载 %d%%!" % [avg_len, int(roundf(ov * 100.0))]
			tension_label.add_theme_color_override("font_color", Color(1.0, 0.38, 0.32))
		else:
			tension_label.text = "缆%d · 张力 %d%%" % [avg_len, int(roundf(t * 100.0))]
			tension_label.add_theme_color_override("font_color", Color(0.92, 0.95, 0.75).lerp(Color(1.0, 0.5, 0.35), t))
	msg_label.text = message


# ---------------------------------------------------------------- 自动试玩（冒烟 / 本地自检）

func _is_line_blocked_by_rock(from_pt: Vector2, to_pt: Vector2) -> bool:
	for rock in rocks:
		var closest := Geometry2D.get_closest_point_to_segment(rock.pos, from_pt, to_pt)
		if closest.distance_to(rock.pos) <= float(rock.radius) * 0.95:
			return true
	return false


func _autoplay_control(delta: float) -> void:
	var target_pod_idx := -1
	if not towing.is_full():
		var best := INF
		for i in range(pods.size()):
			var d: float = tug_pos.distance_to(pods[i].pos)
			if d < best:
				best = d
				target_pod_idx = i

	var go_station := false
	if towing.is_full():
		go_station = true
	elif not towing.towed.is_empty():
		if target_pod_idx == -1:
			go_station = true
		else:
			var near_pod: float = tug_pos.distance_to(pods[target_pod_idx].pos)
			if near_pod > 300.0 or hazards.time_left < 28.0:
				go_station = true
	if towing.towed.is_empty() and target_pod_idx == -1:
		go_station = true

	var target_pos := station_pos
	var pod: Dictionary = {}
	if not go_station and target_pod_idx >= 0:
		pod = pods[target_pod_idx]
		target_pos = pod.pos
	elif not towing.towed.is_empty():
		towing.adjust_rope_length(-towing.rope_adjust_speed * delta)
		var dist_to_station := tug_pos.distance_to(station_pos)
		if dist_to_station < 165.0:
			var orbit_angle := fmod(hazards.elapsed * 2.1, TAU)
			target_pos = station_pos + Vector2(cos(orbit_angle) * 95.0, sin(orbit_angle) * 95.0)
			target_pos.x = clampf(target_pos.x, PLAY_RECT.position.x + 60.0, PLAY_RECT.end.x - 60.0)
			target_pos.y = clampf(target_pos.y, PLAY_RECT.position.y + 48.0, PLAY_RECT.end.y - 60.0)
		else:
			target_pos = station_pos

	var desired: Vector2 = target_pos - tug_pos
	var to_target := desired.normalized() if desired.length() > 0.01 else Vector2.RIGHT
	var move := to_target

	var throttle := 1.0
	if not pod.is_empty():
		var to_pod0: Vector2 = pod.pos - tug_pos
		var dist0 := to_pod0.length()
		throttle = clampf((dist0 - 48.0) / 200.0, 0.25, 1.0)
		move = to_pod0.normalized()

	var perp := to_target.rotated(PI * 0.5)
	var avoiding := false
	for rock in rocks:
		var rel: Vector2 = rock.pos - tug_pos
		var d := rel.length()
		var safe: float = float(rock.radius) + (64.0 if towing.towed.is_empty() else 82.0)
		var along: float = rel.dot(to_target)
		var lateral: float = rel.dot(perp)
		if along > -30.0 and along < 150.0 and absf(lateral) < safe and d > 0.01:
			var side: float = -1.0 if lateral >= 0.0 else 1.0
			move += perp * side * (1.0 - absf(lateral) / safe) * 2.3
			avoiding = true
		if d < float(rock.radius) + 46.0 and d > 0.01:
			move += (tug_pos - rock.pos).normalized() * 2.8
			avoiding = true
	var dir_out := move.normalized() if move.length() > 0.01 else to_target
	ai_move = dir_out * (1.0 if avoiding else throttle)

	if not pod.is_empty() and not towing.cable_active and not towing.is_full():
		var to_pod: Vector2 = pod.pos - tug_pos
		var dist := to_pod.length()
		var aim_err: float = absf(angle_difference(tug_angle, to_pod.angle())) * dist
		if dist > 8.0 and dist < towing.cable_max_len - 20.0 and (aim_err < 24.0 or (dist < 72.0 and absf(angle_difference(tug_angle, to_pod.angle())) < 0.45)):
			if not _is_line_blocked_by_rock(tug_pos, pod.pos):
				_launch_cable()


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0.035, 0.045, 0.085))
	draw_circle(Vector2(210.0, 190.0), 260.0, Color(0.12, 0.18, 0.36, 0.20))
	draw_circle(Vector2(1060.0, 560.0), 320.0, Color(0.24, 0.12, 0.28, 0.16))
	draw_circle(Vector2(660.0, 400.0), 200.0, Color(0.08, 0.22, 0.28, 0.14))
	for s in stars:
		var twinkle: float = 0.4 + 0.45 * sin(bg_elapsed * s.speed + s.phase)
		draw_circle(s.pos, s.r, Color(0.82, 0.88, 1.0, clampf(twinkle, 0.15, 0.95)))
	draw_rect(PLAY_RECT, Color(0.35, 0.55, 0.85, 0.16), false, 2.0)

	var pulse := 0.5 + 0.5 * sin(bg_elapsed * 2.2)
	# M3-1 空间事件环境视觉反馈（程序化粒子/波纹特效）
	if director.active_event == "solar_wind":
		var wf: Vector2 = field_mods.get("wind_force", Vector2(62.0, -34.0)).normalized()
		for i in range(10):
			var base_x := fmod(i * 137.0 + bg_elapsed * 95.0, PLAY_RECT.size.x) + PLAY_RECT.position.x
			var base_y := PLAY_RECT.position.y + 42.0 + fmod(i * 67.0, PLAY_RECT.size.y - 84.0)
			var p0 := Vector2(base_x, base_y)
			draw_line(p0, p0 + wf * 44.0, Color(1.0, 0.72, 0.36, 0.20), 2.0, true)
	elif director.active_event == "ion_storm":
		draw_rect(PLAY_RECT, Color(0.68, 0.34, 0.96, 0.06 + 0.04 * pulse), true)
	elif director.active_event == "salvage_rush":
		draw_arc(station_pos, station_deliver_radius + 24.0 + 10.0 * pulse, 0.0, TAU, 56, Color(1.0, 0.88, 0.36, 0.36), 3.0)

	var tractor_col := Color(0.38, 0.78, 0.98, 0.14)
	if director.active_event == "tractor_surge":
		tractor_col = Color(0.42, 1.0, 0.86, 0.28 + 0.12 * pulse)
	elif director.active_event == "ion_storm":
		tractor_col = Color(0.76, 0.46, 0.98, 0.22)
	draw_arc(station_pos, station_deliver_radius + station_tractor_extra_radius, 0.0, TAU, 56, tractor_col, 2.0)
	draw_arc(station_pos, station_deliver_radius, 0.0, TAU, 48, Color(0.45, 0.85, 1.0, 0.45 + 0.2 * pulse), 3.0)
	draw_arc(station_pos, station_deliver_radius + 10.0 + 4.0 * pulse, 0.0, TAU, 48, Color(0.45, 0.85, 1.0, 0.16), 2.0)

	# 特殊货舱与特殊碎星的识别光环（程序化特效辅助真实素材）
	for pod in pods:
		_draw_pod_aura(pod, pulse)
	for pod in towing.towed:
		_draw_pod_aura(pod, pulse)
	for rock in rocks:
		var rtier := str(rock.get("tier", "medium"))
		if rtier == "ion":
			draw_arc(rock.pos, float(rock.radius) + 4.0 + 2.0 * pulse, 0.0, TAU, 24, Color(0.78, 0.46, 1.0, 0.45), 2.0)
		elif rtier == "magma":
			draw_arc(rock.pos, float(rock.radius) + 3.0, 0.0, TAU, 24, Color(1.0, 0.42, 0.26, 0.40), 2.0)

	for seg in towing.get_rope_segments(tug_pos, tug_angle):
		var from_pt: Vector2 = seg.from
		var to_pt: Vector2 = seg.to
		var dist: float = float(seg.dist)
		var slack: float = float(seg.slack)
		var tension: float = float(seg.tension)
		var ov: float = float(seg.overload_ratio)
		var dir: Vector2 = (to_pt - from_pt).normalized() if dist > 0.01 else Vector2.RIGHT
		var side: Vector2 = dir.rotated(PI * 0.5)
		var sag: float = clampf(slack * 0.42, 0.0, 64.0)
		var base_col := Color(0.95, 0.8, 0.45, 0.78).lerp(Color(1.0, 0.46, 0.26, 1.0), tension)
		if ov > 0.25:
			base_col = base_col.lerp(Color(1.0, 0.2, 0.18, 1.0), clampf(ov, 0.0, 1.0))
		var rope_width: float = 2.6 + tension * 1.6 + ov * 1.2
		var pts := PackedVector2Array([
			from_pt,
			from_pt.lerp(to_pt, 0.5) + side * sag,
			to_pt,
		])
		draw_polyline(pts, base_col, rope_width, true)
		if tension > 0.75 or ov > 0.25:
			draw_circle(from_pt, 4.0 + 1.8 * pulse, Color(1.0, 0.52, 0.30, 0.92))

	if towing.cable_active:
		draw_line(tug_pos + towing.cable_dir * 30.0, towing.cable_pos, Color(1.0, 0.85, 0.45, 0.96), 4.0, true)
		draw_circle(towing.cable_pos, 10.0, Color(1.0, 0.85, 0.45, 0.28))
		draw_circle(towing.cable_pos, 5.5, Color(1.0, 0.92, 0.65, 0.98))

	if state == "playing" and not paused and tug_vel.length() > 60.0:
		var back := Vector2.RIGHT.rotated(tug_angle) * -1.0
		var side2 := back.rotated(PI * 0.5)
		var flame_len: float = clampf(tug_vel.length() * 0.09, 6.0, 26.0) * (0.85 + 0.15 * sin(bg_elapsed * 28.0))
		var base: Vector2 = tug_pos + back * 20.0
		draw_polyline(PackedVector2Array([
			base + side2 * 6.0,
			base + back * flame_len,
			base - side2 * 6.0,
		]), Color(0.55, 0.82, 1.0, 0.75), 3.0, true)


func _draw_pod_aura(pod: Dictionary, pulse: float) -> void:
	var tid := str(pod.get("type_id", "standard"))
	var pr := float(pod.get("radius", pod_radius)) + 5.0 + 2.0 * pulse
	if tid == "core":
		draw_arc(pod.pos, pr, 0.0, TAU, 28, Color(1.0, 0.84, 0.28, 0.52), 2.2)
	elif tid == "repair" or tid == "med":
		draw_arc(pod.pos, pr, 0.0, TAU, 28, Color(0.38, 0.98, 0.62, 0.48), 2.0)
	elif tid == "chrono":
		draw_arc(pod.pos, pr, 0.0, TAU, 28, Color(0.42, 0.88, 1.0, 0.48), 2.0)
