extends Node2D

# 碎星牵引站 · 核心玩法垂直切片（M1）
# 状态机：title（标题）→ playing（对局，可暂停）→ won / lost（结算）→ 重开 / 返回标题

const VIEW_SIZE := Vector2(1280.0, 720.0)
const PLAY_RECT := Rect2(24.0, 78.0, 1232.0, 606.0)
const QUOTA_GOAL := 5
const DEFAULT_ROUND_TIME := 90.0
const MAX_TOW := 2

const TUG_ACCEL := 1250.0
const TUG_DRAG := 2.6
const TUG_MAX_SPEED := 340.0
const TUG_RADIUS := 24.0
const LOAD_ACCEL_FACTOR := 0.16
const LOAD_SPEED_FACTOR := 0.07

const CABLE_SPEED := 1150.0
const CABLE_MAX_LEN := 420.0
const CABLE_HIT_RADIUS := 36.0
const CABLE_START_OFFSET := 32.0

const ROPE_MIN := 84.0
const ROPE_MAX := 230.0
const ROPE_REEL_SPEED := 320.0
const ROPE_MIN_DIST := 46.0
const SLACK_PER_TENSION := 2.6

const STATION_POS := Vector2(1088.0, 152.0)
const STATION_DELIVER_RADIUS := 70.0
const POD_COUNT := 5
const ROCK_COUNT := 7
const HULL_MAX := 100.0
const ROCK_DAMAGE := 20.0
const POD_RADIUS := 26.0

const TEX_TUG := preload("res://assets/sprites/tug.png")
const TEX_STATION := preload("res://assets/sprites/station.png")
const TEX_PODS := [
	preload("res://assets/sprites/pod_orange.png"),
	preload("res://assets/sprites/pod_orange_b.png"),
	preload("res://assets/sprites/crate_blue.png"),
	preload("res://assets/sprites/crate_orange.png"),
]
const TEX_ROCKS := [
	preload("res://assets/sprites/rock_a.png"),
	preload("res://assets/sprites/rock_b.png"),
	preload("res://assets/sprites/rock_c.png"),
	preload("res://assets/sprites/rock_d.png"),
	preload("res://assets/sprites/rock_e.png"),
	preload("res://assets/sprites/rock_f.png"),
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

var rng := RandomNumberGenerator.new()
var state := "title"
var paused := false
var elapsed := 0.0
var round_length := DEFAULT_ROUND_TIME
var time_left := DEFAULT_ROUND_TIME
var hull := HULL_MAX
var quota := 0
var score := 0
var round_num := 0
var hit_cooldown := 0.0
var shake := 0.0
var message := ""
var message_timer := 0.0
var stars: Array = []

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
var towed: Array = []

var tug_pos := Vector2.ZERO
var tug_vel := Vector2.ZERO
var tug_angle := 0.0
var ai_move := Vector2.ZERO

var cable_active := false
var cable_pos := Vector2.ZERO
var cable_dir := Vector2.RIGHT
var cable_len := 0.0

var hud_layer: CanvasLayer
var overlay_layer: CanvasLayer
var quota_label: Label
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
var pause_root: Control
var result_root: Control
var result_label: Label
var result_sub: Label
var result_stats: Label
var result_icon: TextureRect

var sfx := {}


func _ready() -> void:
	rng.seed = 20261224
	_build_stars()
	_build_world()
	_build_hud()
	_build_overlays()
	_build_audio()
	_parse_test_params()
	if start_immediately:
		start_game()
	else:
		show_title()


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
	station_sprite.position = STATION_POS
	station_sprite.scale = Vector2(1.18, 1.18)
	world.add_child(station_sprite)

	station_label = _make_label(world, "牵引站", STATION_POS + Vector2(-42.0, 80.0), 22, Color(0.72, 0.9, 1.0))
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
	sb.content_margin_left = 18.0
	sb.content_margin_right = 18.0
	sb.content_margin_top = 8.0
	sb.content_margin_bottom = 12.0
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
	btn.add_theme_stylebox_override("normal", _button_style(TEX_BTN_FLAT, tint))
	btn.add_theme_stylebox_override("hover", _button_style(TEX_BTN_GLOSS, tint.lightened(0.18)))
	btn.add_theme_stylebox_override("pressed", _button_style(TEX_BTN_FLAT, tint.darkened(0.22)))
	btn.add_theme_stylebox_override("disabled", _button_style(TEX_BTN_FLAT, tint.darkened(0.4)))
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
	for i in range(QUOTA_GOAL):
		var star := _make_icon(hud_layer, TEX_STAR, Vector2(206.0 + i * 27.0, 22.0), Vector2(24.0, 23.0), Color(0.34, 0.4, 0.52, 0.75))
		quota_stars.append(star)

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

	hint_label = _make_label(hud_layer, "WASD/方向键 驾驶拖船 · 空格 抛缆 · X 解缆 · 拖回右上角牵引站 · Esc 暂停 · R 重开", Vector2(24.0, 691.0), 16, Color(0.62, 0.72, 0.86))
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
	dim.color = Color(0.01, 0.02, 0.05, 0.58)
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
	title_root = _make_overlay_root()
	var title_card := Panel.new()
	title_card.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.06, 0.12, 0.96), Color(0.35, 0.62, 0.92, 0.75), 2, 14))
	title_card.position = Vector2(290.0, 96.0)
	title_card.size = Vector2(700.0, 528.0)
	title_root.add_child(title_card)

	var title_text := _make_label(title_card, "碎星牵引站", Vector2(0.0, 24.0), 64, Color(1.0, 0.87, 0.55))
	title_text.size = Vector2(700.0, 80.0)
	title_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var sub_text := _make_label(title_card, "D R I F T C O I L   S A L V A G E", Vector2(0.0, 110.0), 18, Color(0.55, 0.76, 1.0))
	sub_text.size = Vector2(700.0, 26.0)
	sub_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var line := ColorRect.new()
	line.color = Color(0.32, 0.58, 0.9, 0.45)
	line.position = Vector2(140.0, 146.0)
	line.size = Vector2(420.0, 2.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_card.add_child(line)
	var tagline := _make_label(title_card, "90 秒内抛缆回收 5 个漂流货舱，拖回右上角牵引站", Vector2(0.0, 162.0), 22, Color(0.88, 0.94, 1.0))
	tagline.size = Vector2(700.0, 32.0)
	tagline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var controls_text := "WASD / 方向键　驾驶拖船（带惯性）\n空格　向船头方向抛缆，命中货舱即挂缆（最多 2 个）\nX　解开最近挂上的缆绳 · 缆绳过载或缠礁时先解缆\nEsc 暂停 · R 重开 · 碎星撞击会损失船体"
	var controls := _make_label(title_card, controls_text, Vector2(76.0, 212.0), 18, Color(0.72, 0.82, 0.96))
	controls.size = Vector2(548.0, 130.0)
	controls.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	controls.add_theme_constant_override("line_spacing", 8)
	_make_button(title_card, "开 始 任 务", Rect2(210.0, 372.0, 280.0, 64.0), _on_start_pressed, Color(0.26, 0.55, 0.88), 28)
	var start_hint := _make_label(title_card, "按 Enter / 空格 开始", Vector2(0.0, 456.0), 17, Color(0.6, 0.72, 0.88))
	start_hint.size = Vector2(700.0, 26.0)
	start_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# ---------- 暂停界面 ----------
	pause_root = _make_overlay_root()
	var pause_card := Panel.new()
	pause_card.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.06, 0.12, 0.96), Color(0.35, 0.62, 0.92, 0.75), 2, 14))
	pause_card.position = Vector2(400.0, 158.0)
	pause_card.size = Vector2(480.0, 390.0)
	pause_root.add_child(pause_card)
	var pause_title := _make_label(pause_card, "已 暂 停", Vector2(0.0, 28.0), 48, Color(1.0, 0.9, 0.62))
	pause_title.size = Vector2(480.0, 62.0)
	pause_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var pause_sub := _make_label(pause_card, "计时已冻结，随时可以继续", Vector2(0.0, 104.0), 19, Color(0.72, 0.84, 1.0))
	pause_sub.size = Vector2(480.0, 28.0)
	pause_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_make_button(pause_card, "继 续", Rect2(110.0, 156.0, 260.0, 58.0), _on_resume_pressed, Color(0.26, 0.55, 0.88), 24)
	_make_button(pause_card, "重新开始", Rect2(110.0, 226.0, 260.0, 54.0), _on_restart_pressed, Color(0.34, 0.42, 0.55), 22)
	_make_button(pause_card, "返回标题", Rect2(110.0, 292.0, 260.0, 54.0), _on_title_pressed, Color(0.32, 0.36, 0.45), 22)
	var pause_hint := _make_label(pause_card, "Esc 继续", Vector2(0.0, 352.0), 15, Color(0.55, 0.66, 0.82))
	pause_hint.size = Vector2(480.0, 24.0)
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
	result_stats = _make_label(result_card, "", Vector2(0.0, 214.0), 23, Color(0.9, 0.94, 1.0))
	result_stats.size = Vector2(660.0, 130.0)
	result_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_stats.add_theme_constant_override("line_spacing", 8)
	_make_button(result_card, "再来一局", Rect2(80.0, 366.0, 240.0, 60.0), _on_restart_pressed, Color(0.24, 0.58, 0.8), 25)
	_make_button(result_card, "返回标题", Rect2(344.0, 368.0, 236.0, 56.0), _on_title_pressed, Color(0.32, 0.36, 0.45), 22)
	var result_hint := _make_label(result_card, "按 R / Enter 快速重开", Vector2(0.0, 444.0), 16, Color(0.58, 0.7, 0.86))
	result_hint.size = Vector2(660.0, 26.0)
	result_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _make_sfx(stream: AudioStream, db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = stream
	p.volume_db = db
	add_child(p)
	return p


func _build_audio() -> void:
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


func _play_sfx(key: String) -> void:
	if sfx.has(key):
		var p: AudioStreamPlayer = sfx[key]
		p.play()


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
			round_length = max(1.0, float(value))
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
			round_length = max(1.0, float(arg.get_slice("=", 1)))


func _publish_state() -> void:
	if not OS.has_feature("web"):
		return
	var payload := {
		"state": state,
		"paused": paused,
		"quota": quota,
		"quota_goal": QUOTA_GOAL,
		"score": score,
		"hull": hull,
		"time_left": time_left,
		"round_length": round_length,
		"towed": towed.size(),
		"tension": _max_tension(),
		"cable_active": cable_active,
		"tug_x": tug_pos.x,
		"tug_y": tug_pos.y,
		"round": round_num,
		"autoplay": autoplay,
		"title_visible": title_root.visible,
		"pause_visible": pause_root.visible,
		"result_visible": result_root.visible,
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
	_update_hud()
	_publish_state()
	queue_redraw()


func start_game() -> void:
	round_num += 1
	_setup_round()
	state = "playing"
	paused = false
	hud_layer.visible = true
	title_root.visible = false
	pause_root.visible = false
	result_root.visible = false
	_update_hud()
	_publish_state()
	queue_redraw()


func _setup_round() -> void:
	rng.seed = 20261224
	elapsed = 0.0
	time_left = round_length
	hull = HULL_MAX
	quota = 0
	score = 0
	hit_cooldown = 0.0
	shake = 0.0
	message = ""
	message_timer = 0.0
	cable_active = false
	cable_len = 0.0
	ai_move = Vector2.ZERO
	tug_pos = Vector2(240.0, 480.0)
	tug_vel = Vector2.ZERO
	tug_angle = 0.0
	tug_sprite.position = tug_pos
	tug_sprite.rotation = tug_angle
	world.position = Vector2.ZERO

	for pod in pods:
		pod.node.queue_free()
	for rock in rocks:
		rock.node.queue_free()
	for pod in towed:
		pod.node.queue_free()
	pods.clear()
	rocks.clear()
	towed.clear()

	for i in range(POD_COUNT):
		_spawn_pod()
	for i in range(ROCK_COUNT):
		_spawn_rock()


func _spawn_pod() -> void:
	var pos := _random_field_pos(170.0, 180.0)
	var angle := rng.randf_range(0.0, TAU)
	var speed := rng.randf_range(18.0, 46.0)
	var sprite := Sprite2D.new()
	var tex: Texture2D = TEX_PODS[rng.randi_range(0, TEX_PODS.size() - 1)]
	sprite.texture = tex
	sprite.position = pos
	sprite.scale = Vector2(0.56, 0.56)
	var rot := rng.randf_range(-PI, PI)
	sprite.rotation = rot
	world.add_child(sprite)
	pods.append({
		"node": sprite,
		"pos": pos,
		"vel": Vector2.RIGHT.rotated(angle) * speed,
		"spin": rng.randf_range(-0.45, 0.45),
		"rot": rot,
		"radius": POD_RADIUS,
	})


func _spawn_rock() -> void:
	var pos := _random_field_pos(100.0, 190.0)
	var angle := rng.randf_range(0.0, TAU)
	var speed := rng.randf_range(14.0, 38.0)
	var sprite := Sprite2D.new()
	var tex: Texture2D = TEX_ROCKS[rng.randi_range(0, TEX_ROCKS.size() - 1)]
	sprite.texture = tex
	sprite.position = pos
	var scale_factor := rng.randf_range(0.42, 0.72)
	sprite.scale = Vector2(scale_factor, scale_factor)
	var rot := rng.randf_range(-PI, PI)
	sprite.rotation = rot
	world.add_child(sprite)
	rocks.append({
		"node": sprite,
		"pos": pos,
		"vel": Vector2.RIGHT.rotated(angle) * speed,
		"spin": rng.randf_range(-0.3, 0.3),
		"rot": rot,
		"radius": 64.0 * scale_factor * 0.78,
	})


func _random_field_pos(min_station_dist: float, min_tug_dist: float) -> Vector2:
	var inset := 72.0
	for attempt in range(60):
		var candidate := Vector2(
			rng.randf_range(PLAY_RECT.position.x + inset, PLAY_RECT.end.x - inset),
			rng.randf_range(PLAY_RECT.position.y + inset, PLAY_RECT.end.y - inset)
		)
		if candidate.distance_to(STATION_POS) < min_station_dist:
			continue
		if candidate.distance_to(Vector2(240.0, 480.0)) < min_tug_dist:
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
		_play_sfx("pause")
	else:
		_play_sfx("resume")
	_publish_state()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key := (event as InputEventKey).keycode
	if key == KEY_ESCAPE:
		if state == "playing":
			_toggle_pause()
		elif state == "title":
			pass
		else:
			_on_title_pressed()
	elif key == KEY_R:
		if state != "title":
			_on_restart_pressed()
	elif key == KEY_ENTER or key == KEY_KP_ENTER:
		if state == "title" or state == "won" or state == "lost":
			_on_restart_pressed()
	elif key == KEY_SPACE:
		if state == "title":
			_on_start_pressed()
		elif state == "won" or state == "lost":
			_on_restart_pressed()
		elif state == "playing" and not paused:
			_launch_cable()
	elif key == KEY_X:
		if state == "playing" and not paused:
			_detach_last()


# ---------------------------------------------------------------- 主循环

func _process(delta: float) -> void:
	if state == "title":
		elapsed += delta
		_update_pods(delta)
		_update_rocks(delta)
		queue_redraw()
		return

	if state == "playing" and not paused:
		elapsed += delta
		time_left -= delta
		hit_cooldown = max(0.0, hit_cooldown - delta)
		shake = max(0.0, shake - 34.0 * delta)
		message_timer = max(0.0, message_timer - delta)
		if message_timer <= 0.0:
			message = ""
		if shake > 0.5:
			world.position = Vector2(rng.randf_range(-shake, shake), rng.randf_range(-shake, shake))
		else:
			world.position = Vector2.ZERO
		if autoplay:
			_autoplay_control()
		_update_tug(delta)
		if state == "playing":
			_update_cable(delta)
			_update_towed(delta)
			_update_pods(delta)
			_update_rocks(delta)
			_check_delivery()
		if state == "playing" and time_left <= 0.0:
			time_left = 0.0
			_finish_round(false, "时间耗尽，未达配额")
		_update_hud()
		publish_accum += delta
		if publish_accum >= 0.2:
			publish_accum = 0.0
			_publish_state()
	elif paused:
		pass
	queue_redraw()


func _update_tug(delta: float) -> void:
	var input_dir := Vector2.ZERO
	if autoplay:
		input_dir = ai_move
	else:
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			input_dir.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			input_dir.x += 1.0
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			input_dir.y -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			input_dir.y += 1.0

	var load_n := float(towed.size())
	if input_dir.length_squared() > 0.0:
		tug_vel += input_dir.normalized() * TUG_ACCEL / (1.0 + LOAD_ACCEL_FACTOR * load_n) * delta
	tug_vel *= exp(-TUG_DRAG * delta)
	var max_speed := TUG_MAX_SPEED * (1.0 - LOAD_SPEED_FACTOR * load_n)
	if tug_vel.length() > max_speed:
		tug_vel = tug_vel.normalized() * max_speed
	tug_pos += tug_vel * delta

	var min_x := PLAY_RECT.position.x + TUG_RADIUS
	var max_x := PLAY_RECT.end.x - TUG_RADIUS
	var min_y := PLAY_RECT.position.y + TUG_RADIUS
	var max_y := PLAY_RECT.end.y - TUG_RADIUS
	if tug_pos.x < min_x:
		tug_pos.x = min_x
		tug_vel.x = abs(tug_vel.x) * 0.35
	elif tug_pos.x > max_x:
		tug_pos.x = max_x
		tug_vel.x = -abs(tug_vel.x) * 0.35
	if tug_pos.y < min_y:
		tug_pos.y = min_y
		tug_vel.y = abs(tug_vel.y) * 0.35
	elif tug_pos.y > max_y:
		tug_pos.y = max_y
		tug_vel.y = -abs(tug_vel.y) * 0.35

	if tug_vel.length() > 24.0:
		tug_angle = lerp_angle(tug_angle, tug_vel.angle(), clamp(9.0 * delta, 0.0, 1.0))
	else:
		# 静止时仍缓慢朝向输入方向，便于原地瞄准
		if input_dir.length_squared() > 0.0:
			tug_angle = lerp_angle(tug_angle, input_dir.angle(), clamp(7.0 * delta, 0.0, 1.0))
	tug_sprite.position = tug_pos
	tug_sprite.rotation = tug_angle

	if hit_cooldown <= 0.0:
		for rock in rocks:
			if tug_pos.distance_to(rock.pos) < rock.radius + TUG_RADIUS:
				hull = max(0.0, hull - ROCK_DAMAGE)
				hit_cooldown = 1.1
				shake = 12.0
				_play_sfx("hit")
				var push: Vector2 = (tug_pos - rock.pos).normalized()
				tug_vel += push * 240.0
				rock.vel -= push * 60.0
				if sim_log: print("[%.1f] HIT rock hull=%.0f" % [elapsed, hull])
				message = "船体受损 -%d" % int(ROCK_DAMAGE)
				message_timer = 1.4
				if hull <= 0.0:
					_finish_round(false, "船体破损归零")
				break


func _launch_cable() -> void:
	if state != "playing" or paused:
		return
	if cable_active:
		return
	if towed.size() >= MAX_TOW:
		message = "拖缆已满载（%d/%d），按 X 解缆" % [towed.size(), MAX_TOW]
		message_timer = 1.1
		_play_sfx("miss")
		return
	cable_active = true
	cable_dir = Vector2.RIGHT.rotated(tug_angle)
	cable_pos = tug_pos + cable_dir * CABLE_START_OFFSET
	cable_len = 0.0
	_play_sfx("cable")


func _update_cable(delta: float) -> void:
	if not cable_active:
		return
	var step := CABLE_SPEED * delta
	var prev := cable_pos
	var next := cable_pos + cable_dir * step
	cable_len += step
	for i in range(pods.size()):
		var pod: Dictionary = pods[i]
		var closest: Vector2 = Geometry2D.get_closest_point_to_segment(pod.pos, prev, next)
		if closest.distance_to(pod.pos) <= CABLE_HIT_RADIUS:
			cable_active = false
			cable_pos = next
			pods.remove_at(i)
			var dist_to_tug: float = tug_pos.distance_to(pod.pos)
			pod["rope_len"] = clamp(dist_to_tug, ROPE_MIN, ROPE_MAX)
			pod["tension"] = 0.0
			pod["spin"] = 0.0
			pod["vel"] = pod.vel * 0.3 + tug_vel * 0.35
			towed.append(pod)
			_play_sfx("attach")
			if sim_log: print("[%.1f] attach pod -> tow=%d quota=%d" % [elapsed, towed.size(), quota])
			message = "缆绳命中货舱！拖曳 %d/%d" % [towed.size(), MAX_TOW]
			message_timer = 1.2
			return
	cable_pos = next
	if cable_len >= CABLE_MAX_LEN:
		cable_active = false
		_play_sfx("miss")
		if sim_log: print("[%.1f] cable MISS" % elapsed)
		message = "缆绳空放"
		message_timer = 0.9


func _detach_last() -> void:
	if state != "playing" or paused:
		return
	if towed.is_empty():
		message = "当前没有挂缆"
		message_timer = 0.9
		return
	var pod: Dictionary = towed.pop_back()
	pod["spin"] = rng.randf_range(-0.4, 0.4)
	var away: Vector2 = pod.pos - tug_pos
	if away.length() > 0.01:
		pod["vel"] = pod.vel * 0.5 + away.normalized() * 40.0 + tug_vel * 0.25
	pod["tension"] = 0.0
	pods.append(pod)
	_play_sfx("detach")
	message = "已解缆 · 拖曳 %d/%d" % [towed.size(), MAX_TOW]
	message_timer = 1.1


func _update_towed(delta: float) -> void:
	var i := towed.size() - 1
	while i >= 0:
		var pod: Dictionary = towed[i]
		var rope_len: float = pod.rope_len
		if rope_len > ROPE_MAX:
			rope_len = max(ROPE_MAX, rope_len - ROPE_REEL_SPEED * delta)
			pod.rope_len = rope_len

		var to_pod: Vector2 = pod.pos - tug_pos
		var dist := to_pod.length()
		var rope_dir := to_pod / dist if dist > 0.001 else Vector2.RIGHT
		var ratio: float = dist / maxf(rope_len, 1.0)
		pod.tension = clamp((ratio - 0.82) / 0.18, 0.0, 1.0)

		# 缆绳张力：绷紧时把货舱拽向拖船、并把它拉向拖船速度
		if ratio > 0.86:
			var pull: float = (ratio - 0.86) / 0.14
			pod.vel += (-rope_dir) * 520.0 * pull * delta
		if dist > rope_len:
			pod.pos = tug_pos + rope_dir * rope_len
			var radial_out: float = pod.vel.dot(rope_dir)
			if radial_out > 0.0:
				pod.vel -= rope_dir * radial_out
			pod.vel = pod.vel.lerp(tug_vel, clamp(5.0 * delta, 0.0, 1.0))
			pod.tension = 1.0

		pod.vel *= exp(-1.6 * delta)
		var next_pos: Vector2 = pod.pos + pod.vel * delta
		next_pos.x = clamp(next_pos.x, PLAY_RECT.position.x + POD_RADIUS, PLAY_RECT.end.x - POD_RADIUS)
		next_pos.y = clamp(next_pos.y, PLAY_RECT.position.y + POD_RADIUS, PLAY_RECT.end.y - POD_RADIUS)
		var after_vec: Vector2 = next_pos - tug_pos
		var after_dist := after_vec.length()
		if after_dist > rope_len:
			next_pos = tug_pos + after_vec / after_dist * rope_len
			var radial2: float = pod.vel.dot(after_vec / after_dist)
			if radial2 > 0.0:
				pod.vel -= after_vec / after_dist * radial2
		pod.pos = next_pos

		# 被拖曳的货舱撞上碎星：缆绳崩断，货舱脱钩漂流
		var snapped := false
		for rock in rocks:
			if pod.pos.distance_to(rock.pos) < rock.radius + POD_RADIUS * 0.82:
				var push_dir: Vector2 = (pod.pos - rock.pos).normalized()
				pod.pos = rock.pos + push_dir * (rock.radius + POD_RADIUS * 0.82)
				pod.vel = pod.vel * 0.4 + push_dir * 150.0
				pod.spin = rng.randf_range(-0.5, 0.5)
				pod.tension = 0.0
				towed.remove_at(i)
				pods.append(pod)
				if sim_log: print("[%.1f] SNAP pod-rock" % elapsed)
				message = "货舱撞上碎星，缆绳崩断！"
				message_timer = 1.4
				_play_sfx("hit")
				snapped = true
				break
		if snapped:
			i -= 1
			continue

		if pod.vel.length() > 26.0:
			pod.rot = lerp_angle(pod.rot, pod.vel.angle(), clamp(4.5 * delta, 0.0, 1.0))
		pod.node.position = pod.pos
		pod.node.rotation = pod.rot
		i -= 1


func _update_pods(delta: float) -> void:
	for pod in pods:
		_move_drifter(pod, delta, POD_RADIUS)


func _update_rocks(delta: float) -> void:
	for rock in rocks:
		_move_drifter(rock, delta, rock.radius)


func _move_drifter(item: Dictionary, delta: float, radius: float) -> void:
	var pos: Vector2 = item.pos
	var vel: Vector2 = item.vel
	pos += vel * delta
	var min_x := PLAY_RECT.position.x + radius
	var max_x := PLAY_RECT.end.x - radius
	var min_y := PLAY_RECT.position.y + radius
	var max_y := PLAY_RECT.end.y - radius
	if pos.x < min_x:
		pos.x = min_x
		vel.x = abs(vel.x)
	elif pos.x > max_x:
		pos.x = max_x
		vel.x = -abs(vel.x)
	if pos.y < min_y:
		pos.y = min_y
		vel.y = abs(vel.y)
	elif pos.y > max_y:
		pos.y = max_y
		vel.y = -abs(vel.y)
	item.pos = pos
	item.vel = vel
	item.rot += item.spin * delta
	item.node.position = pos
	item.node.rotation = item.rot


func _check_delivery() -> void:
	var i := towed.size() - 1
	while i >= 0:
		var pod: Dictionary = towed[i]
		if pod.pos.distance_to(STATION_POS) <= STATION_DELIVER_RADIUS:
			pod.node.queue_free()
			towed.remove_at(i)
			quota += 1
			score += 100
			_play_sfx("salvage")
			if sim_log: print("[%.1f] deliver quota=%d score=%d" % [elapsed, quota + 1, score + 100])
			message = "回收成功 +100"
			message_timer = 1.4
			if quota >= QUOTA_GOAL:
				_finish_round(true, "")
				return
			_spawn_pod()
		i -= 1


func _finish_round(won: bool, reason: String) -> void:
	state = "won" if won else "lost"
	paused = false
	cable_active = false
	ai_move = Vector2.ZERO
	if won:
		_play_sfx("win")
	else:
		_play_sfx("lose")
	result_root.visible = true
	pause_root.visible = false
	title_root.visible = false
	result_label.text = "回收完成！" if won else "任务失败"
	result_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.55) if won else Color(1.0, 0.55, 0.48))
	result_sub.text = "配额达标，拖船安全返航" if won else reason
	result_icon.modulate = Color(1.0, 0.84, 0.45) if won else Color(0.6, 0.68, 0.8, 0.8)
	result_stats.text = "得分 %d　　配额 %d / %d\n船体 %d　　剩余时间 %.1f 秒\n本局用时 %.1f 秒　　第 %d 局" % [
		score, quota, QUOTA_GOAL, int(ceil(hull)), max(time_left, 0.0), elapsed, round_num
	]
	_update_hud()
	_publish_state()
	queue_redraw()
	if auto_quit:
		print("DRIFTCOIL_RESULT state=%s quota=%d score=%d hull=%.1f time_left=%.2f elapsed=%.2f round=%d" % [state, quota, score, hull, time_left, elapsed, round_num])
		get_tree().quit(0 if won else 1)


func _max_tension() -> float:
	var m := 0.0
	for pod in towed:
		m = max(m, float(pod.get("tension", 0.0)))
	return m


func _update_hud() -> void:
	quota_label.text = "配额 %d / %d" % [quota, QUOTA_GOAL]
	for i in range(quota_stars.size()):
		var star: TextureRect = quota_stars[i]
		if i < quota:
			star.modulate = Color(1.0, 0.82, 0.35)
		else:
			star.modulate = Color(0.34, 0.4, 0.52, 0.75)
	hull_label.text = "船体 %d" % int(ceil(hull))
	hull_bar.max_value = HULL_MAX
	hull_bar.value = hull
	if hull < 45.0:
		hull_bar.tint_progress = Color(1.0, 0.45, 0.42)
		hull_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.42))
	else:
		hull_bar.tint_progress = Color(0.5, 0.95, 0.78)
		hull_label.add_theme_color_override("font_color", Color(0.75, 0.95, 0.85))
	time_label.text = "时间 %.1f s" % max(time_left, 0.0)
	time_bar.max_value = round_length
	time_bar.value = max(time_left, 0.0)
	if time_left < 15.0:
		time_bar.tint_progress = Color(1.0, 0.55, 0.35)
		time_label.add_theme_color_override("font_color", Color(1.0, 0.62, 0.4))
	else:
		time_bar.tint_progress = Color(0.5, 0.82, 1.0)
		time_label.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	tow_label.text = "拖曳 %d / %d" % [towed.size(), MAX_TOW]
	if towed.is_empty():
		tension_label.text = "张力 --"
		tension_label.add_theme_color_override("font_color", Color(0.62, 0.7, 0.82))
	else:
		var t := _max_tension()
		tension_label.text = "张力 %d%%" % int(round(t * 100.0))
		tension_label.add_theme_color_override("font_color", Color(0.92, 0.95, 0.75).lerp(Color(1.0, 0.5, 0.35), t))
	msg_label.text = message


# ---------------------------------------------------------------- 自动试玩（M1-5 冒烟 / 本地自检）

func _autoplay_control() -> void:
	var target_pod_idx := -1
	if towed.size() < MAX_TOW:
		var best := INF
		for i in range(pods.size()):
			var d: float = tug_pos.distance_to(pods[i].pos)
			if d < best:
				best = d
				target_pod_idx = i

	var go_station := false
	if towed.size() >= MAX_TOW:
		go_station = true
	elif towed.size() > 0:
		if target_pod_idx == -1:
			go_station = true
		else:
			var near_pod: float = tug_pos.distance_to(pods[target_pod_idx].pos)
			if near_pod > 300.0 or time_left < 28.0:
				go_station = true
	if towed.is_empty() and target_pod_idx == -1:
		go_station = true

	var target_pos := STATION_POS
	var pod: Dictionary = {}
	if not go_station and target_pod_idx >= 0:
		pod = pods[target_pod_idx]
		target_pos = pod.pos
	elif not towed.is_empty():
		# 拖曳中：朝牵引站方向冲过去，让身后的货舱扫过牵引站
		var to_station: Vector2 = STATION_POS - tug_pos
		if to_station.length() < 260.0:
			target_pos = STATION_POS + to_station.normalized() * 150.0

	var desired: Vector2 = target_pos - tug_pos
	var to_target := desired.normalized() if desired.length() > 0.01 else Vector2.RIGHT
	var move := to_target

	# 靠近货舱时按距离收油门，缓慢逼近避免冲过头
	var dist0 := 1e9
	if not pod.is_empty():
		var to_pod0: Vector2 = pod.pos - tug_pos
		dist0 = to_pod0.length()
		var throttle: float = clampf((dist0 - 55.0) / 220.0, 0.12, 1.0)
		move = to_pod0.normalized() * throttle

	# 避开碎星：前方有礁石时向侧面绕行，贴太近再叠加径向外推
	var perp := to_target.rotated(PI * 0.5)
	for rock in rocks:
		var rel: Vector2 = rock.pos - tug_pos
		var d := rel.length()
		var safe: float = rock.radius + (62.0 if towed.is_empty() else 76.0)
		var along: float = rel.dot(to_target)
		var lateral: float = rel.dot(perp)
		if along > -30.0 and along < 140.0 and absf(lateral) < safe and d > 0.01:
			var side: float = -1.0 if lateral >= 0.0 else 1.0
			move += perp * side * (1.0 - absf(lateral) / safe) * 2.2
		if d < rock.radius + 42.0 and d > 0.01:
			move += (tug_pos - rock.pos).normalized() * 2.6
	ai_move = move.normalized() if move.length() > 0.01 else to_target

	if not pod.is_empty() and not cable_active and towed.size() < MAX_TOW:
		var to_pod: Vector2 = pod.pos - tug_pos
		var dist := to_pod.length()
		var aim_err: float = absf(angle_difference(tug_angle, to_pod.angle())) * dist
		if dist > 8.0 and dist < CABLE_MAX_LEN - 20.0 and aim_err < 20.0:
			_launch_cable()


# ---------------------------------------------------------------- 绘制

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0.035, 0.045, 0.085))
	draw_circle(Vector2(210.0, 190.0), 260.0, Color(0.12, 0.18, 0.36, 0.20))
	draw_circle(Vector2(1060.0, 560.0), 320.0, Color(0.24, 0.12, 0.28, 0.16))
	draw_circle(Vector2(660.0, 400.0), 200.0, Color(0.08, 0.22, 0.28, 0.14))
	for s in stars:
		var twinkle: float = 0.4 + 0.45 * sin(elapsed * s.speed + s.phase)
		draw_circle(s.pos, s.r, Color(0.82, 0.88, 1.0, clamp(twinkle, 0.15, 0.95)))
	draw_rect(PLAY_RECT, Color(0.35, 0.55, 0.85, 0.16), false, 2.0)

	var pulse := 0.5 + 0.5 * sin(elapsed * 2.2)
	draw_arc(STATION_POS, STATION_DELIVER_RADIUS, 0.0, TAU, 48, Color(0.45, 0.85, 1.0, 0.45 + 0.2 * pulse), 3.0)
	draw_arc(STATION_POS, STATION_DELIVER_RADIUS + 10.0 + 4.0 * pulse, 0.0, TAU, 48, Color(0.45, 0.85, 1.0, 0.16), 2.0)

	# 拖曳缆绳：松弛时下垂，绷紧时笔直并变红
	for pod in towed:
		var tug_hook := tug_pos + Vector2.RIGHT.rotated(tug_angle) * 12.0
		var dist: float = tug_hook.distance_to(pod.pos)
		var rope_len: float = max(float(pod.rope_len), 1.0)
		var slack: float = max(0.0, rope_len - dist)
		var dir: Vector2 = (pod.pos - tug_hook).normalized() if dist > 0.01 else Vector2.RIGHT
		var side: Vector2 = dir.rotated(PI * 0.5)
		var sag: float = clamp(slack * 0.42, 0.0, 64.0)
		var tension: float = float(pod.get("tension", 0.0))
		var rope_color := Color(0.95, 0.8, 0.45, 0.78).lerp(Color(1.0, 0.46, 0.26, 1.0), tension)
		var rope_width: float = 2.6 + tension * 1.6
		var pts := PackedVector2Array([
			tug_hook,
			tug_hook.lerp(pod.pos, 0.5) + side * sag,
			pod.pos,
		])
		draw_polyline(pts, rope_color, rope_width, true)
		if tension > 0.75:
			draw_circle(tug_hook, 4.0 + 1.5 * pulse, Color(1.0, 0.6, 0.35, 0.9))

	# 抛出的缆绳
	if cable_active:
		draw_line(tug_pos + cable_dir * 30.0, cable_pos, Color(1.0, 0.85, 0.45, 0.96), 4.0, true)
		draw_circle(cable_pos, 10.0, Color(1.0, 0.85, 0.45, 0.28))
		draw_circle(cable_pos, 5.5, Color(1.0, 0.92, 0.65, 0.98))

	# 推进尾焰
	if state == "playing" and not paused and tug_vel.length() > 60.0:
		var back := Vector2.RIGHT.rotated(tug_angle) * -1.0
		var side2 := back.rotated(PI * 0.5)
		var flame_len: float = clamp(tug_vel.length() * 0.09, 6.0, 26.0) * (0.85 + 0.15 * sin(elapsed * 28.0))
		var base: Vector2 = tug_pos + back * 20.0
		draw_polyline(PackedVector2Array([
			base + side2 * 6.0,
			base + back * flame_len,
			base - side2 * 6.0,
		]), Color(0.55, 0.82, 1.0, 0.75), 3.0, true)
