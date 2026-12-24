extends Node2D

const VIEW_SIZE := Vector2(1280.0, 720.0)
const PLAY_RECT := Rect2(24.0, 76.0, 1232.0, 616.0)
const QUOTA_GOAL := 5
const ROUND_TIME := 90.0
const MAX_TOW := 2

const TUG_ACCEL := 1200.0
const TUG_DRAG := 2.8
const TUG_MAX_SPEED := 330.0
const TUG_RADIUS := 24.0
const CABLE_SPEED := 980.0
const CABLE_MAX_LEN := 400.0
const CABLE_HIT_RADIUS := 32.0
const STATION_POS := Vector2(1088.0, 152.0)
const STATION_DELIVER_RADIUS := 64.0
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
const FONT_MAIN := preload("res://assets/fonts/NotoSansSC-Medium.otf")
const SFX_CABLE := preload("res://assets/audio/cable_launch.ogg")
const SFX_SALVAGE := preload("res://assets/audio/salvage_ok.ogg")
const SFX_HIT := preload("res://assets/audio/hull_hit.ogg")

var rng := RandomNumberGenerator.new()
var state := "playing"
var paused := false
var elapsed := 0.0
var time_left := ROUND_TIME
var hull := HULL_MAX
var quota := 0
var score := 0
var hit_cooldown := 0.0
var shake := 0.0
var message := ""
var message_timer := 0.0
var stars: Array = []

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

var cable_active := false
var cable_pos := Vector2.ZERO
var cable_dir := Vector2.RIGHT
var cable_len := 0.0

var hud_layer: CanvasLayer
var quota_label: Label
var hull_label: Label
var time_label: Label
var hint_label: Label
var msg_label: Label
var overlay_label: Label
var overlay_sub: Label
var sfx_cable: AudioStreamPlayer
var sfx_salvage: AudioStreamPlayer
var sfx_hit: AudioStreamPlayer


func _ready() -> void:
	rng.seed = 20261224
	_build_stars()
	_build_world()
	_build_hud()
	_build_audio()
	start_game()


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


func _build_hud() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.name = "HUD"
	add_child(hud_layer)

	var bar := ColorRect.new()
	bar.color = Color(0.02, 0.03, 0.06, 0.62)
	bar.position = Vector2.ZERO
	bar.size = Vector2(VIEW_SIZE.x, 62.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_layer.add_child(bar)

	quota_label = _make_label(hud_layer, "", Vector2(28.0, 12.0), 30, Color(1.0, 0.86, 0.55))
	hull_label = _make_label(hud_layer, "", Vector2(500.0, 12.0), 30, Color(0.75, 0.95, 0.85))
	time_label = _make_label(hud_layer, "", Vector2(960.0, 12.0), 30, Color(0.8, 0.9, 1.0))

	hint_label = _make_label(hud_layer, "WASD/方向键 驾驶拖船 · 空格 抛缆 · 把货舱拖回牵引站 · Esc 暂停 · R 重开", Vector2(24.0, 678.0), 18, Color(0.62, 0.7, 0.84))
	msg_label = _make_label(hud_layer, "", Vector2(0.0, 626.0), 26, Color(1.0, 0.9, 0.6))
	msg_label.size = Vector2(VIEW_SIZE.x, 40.0)
	msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	overlay_label = _make_label(hud_layer, "", Vector2(0.0, 288.0), 54, Color(1.0, 0.95, 0.82))
	overlay_label.size = Vector2(VIEW_SIZE.x, 76.0)
	overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_label.visible = false
	overlay_sub = _make_label(hud_layer, "", Vector2(0.0, 374.0), 26, Color(0.82, 0.9, 1.0))
	overlay_sub.size = Vector2(VIEW_SIZE.x, 40.0)
	overlay_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	overlay_sub.visible = false


func _build_audio() -> void:
	sfx_cable = AudioStreamPlayer.new()
	sfx_cable.stream = SFX_CABLE
	add_child(sfx_cable)
	sfx_salvage = AudioStreamPlayer.new()
	sfx_salvage.stream = SFX_SALVAGE
	add_child(sfx_salvage)
	sfx_hit = AudioStreamPlayer.new()
	sfx_hit.stream = SFX_HIT
	add_child(sfx_hit)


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


func start_game() -> void:
	rng.seed = 20261224
	state = "playing"
	paused = false
	elapsed = 0.0
	time_left = ROUND_TIME
	hull = HULL_MAX
	quota = 0
	score = 0
	hit_cooldown = 0.0
	shake = 0.0
	message = ""
	message_timer = 0.0
	cable_active = false
	cable_len = 0.0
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

	overlay_label.visible = false
	overlay_sub.visible = false
	_update_hud()
	queue_redraw()


func _spawn_pod() -> void:
	var pos := _random_field_pos(90.0, 170.0)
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
			if candidate.distance_to(pod.pos) < 104.0:
				ok = false
				break
		if ok:
			for rock in rocks:
				if candidate.distance_to(rock.pos) < 92.0:
					ok = false
					break
		if ok:
			return candidate
	return Vector2(
		rng.randf_range(PLAY_RECT.position.x + inset, PLAY_RECT.end.x - inset),
		rng.randf_range(PLAY_RECT.position.y + inset, PLAY_RECT.end.y - inset)
	)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).keycode
		if key == KEY_SPACE:
			if state == "playing" and not paused:
				_launch_cable()
		elif key == KEY_R:
			start_game()
		elif key == KEY_ESCAPE:
			if state == "playing":
				paused = not paused
				overlay_label.visible = paused
				overlay_sub.visible = paused
				if paused:
					overlay_label.text = "已暂停"
					overlay_sub.text = "按 Esc 继续 · 按 R 重新开始"


func _launch_cable() -> void:
	if cable_active:
		return
	if towed.size() >= MAX_TOW:
		message = "拖缆已满载（%d/%d）" % [towed.size(), MAX_TOW]
		message_timer = 1.0
		return
	cable_active = true
	cable_dir = Vector2.RIGHT.rotated(tug_angle)
	cable_pos = tug_pos + cable_dir * 36.0
	cable_len = 0.0
	sfx_cable.play()


func _process(delta: float) -> void:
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
		_update_tug(delta)
		_update_cable(delta)
		_update_towed(delta)
		_update_pods(delta)
		_update_rocks(delta)
		_check_delivery()
		if state == "playing" and time_left <= 0.0:
			time_left = 0.0
			_finish_round(false, "时间耗尽，未达配额")
		_update_hud()
	queue_redraw()


func _update_tug(delta: float) -> void:
	var input_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		input_dir.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		input_dir.x += 1.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		input_dir.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		input_dir.y += 1.0
	if input_dir.length_squared() > 0.0:
		tug_vel += input_dir.normalized() * TUG_ACCEL * delta
	tug_vel *= exp(-TUG_DRAG * delta)
	if tug_vel.length() > TUG_MAX_SPEED:
		tug_vel = tug_vel.normalized() * TUG_MAX_SPEED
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
	tug_sprite.position = tug_pos
	tug_sprite.rotation = tug_angle

	if hit_cooldown <= 0.0:
		for rock in rocks:
			if tug_pos.distance_to(rock.pos) < rock.radius + TUG_RADIUS:
				hull = max(0.0, hull - ROCK_DAMAGE)
				hit_cooldown = 1.1
				shake = 12.0
				sfx_hit.play()
				var push: Vector2 = (tug_pos - rock.pos).normalized()
				tug_vel += push * 240.0
				rock.vel -= push * 60.0
				message = "船体受损 -%d" % int(ROCK_DAMAGE)
				message_timer = 1.4
				if hull <= 0.0:
					_finish_round(false, "船体破损归零")
				break


func _update_cable(delta: float) -> void:
	if not cable_active:
		return
	var step := CABLE_SPEED * delta
	cable_pos += cable_dir * step
	cable_len += step
	for i in range(pods.size()):
		var pod: Dictionary = pods[i]
		if cable_pos.distance_to(pod.pos) <= CABLE_HIT_RADIUS:
			cable_active = false
			pods.remove_at(i)
			pod["spin"] = 0.0
			towed.append(pod)
			message = "缆绳命中货舱！"
			message_timer = 1.2
			return
	if cable_len >= CABLE_MAX_LEN:
		cable_active = false
		message = "缆绳空放"
		message_timer = 0.9


func _update_towed(delta: float) -> void:
	if towed.is_empty():
		return
	var dir := Vector2.RIGHT.rotated(tug_angle)
	if tug_vel.length() > 16.0:
		dir = tug_vel.normalized()
	for i in range(towed.size()):
		var pod: Dictionary = towed[i]
		var anchor := tug_pos - dir * (74.0 + 66.0 * float(i))
		anchor.x = clamp(anchor.x, PLAY_RECT.position.x + POD_RADIUS, PLAY_RECT.end.x - POD_RADIUS)
		anchor.y = clamp(anchor.y, PLAY_RECT.position.y + POD_RADIUS, PLAY_RECT.end.y - POD_RADIUS)
		pod.pos = pod.pos.lerp(anchor, clamp(9.0 * delta, 0.0, 1.0))
		pod.rot = lerp_angle(pod.rot, tug_angle, clamp(5.0 * delta, 0.0, 1.0))
		pod.node.position = pod.pos
		pod.node.rotation = pod.rot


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
			sfx_salvage.play()
			message = "回收成功 +100"
			message_timer = 1.4
			if quota >= QUOTA_GOAL:
				_finish_round(true, "")
				return
			_spawn_pod()
		i -= 1


func _finish_round(won: bool, reason: String) -> void:
	state = "won" if won else "lost"
	cable_active = false
	overlay_label.visible = true
	overlay_sub.visible = true
	if won:
		overlay_label.text = "回收完成！"
		overlay_sub.text = "得分 %d · 剩余 %.1f 秒 · 按 R 重新开始" % [score, int(ceil(time_left))]
	else:
		overlay_label.text = "任务失败"
		overlay_sub.text = "%s · 按 R 重新开始" % reason


func _update_hud() -> void:
	quota_label.text = "配额 %d / %d" % [quota, QUOTA_GOAL]
	hull_label.text = "船体 %d" % int(ceil(hull))
	if hull < 45.0:
		hull_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.42))
	else:
		hull_label.add_theme_color_override("font_color", Color(0.75, 0.95, 0.85))
	time_label.text = "时间 %.1f s" % max(time_left, 0.0)
	if time_left < 15.0:
		time_label.add_theme_color_override("font_color", Color(1.0, 0.62, 0.4))
	else:
		time_label.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	msg_label.text = message


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, VIEW_SIZE), Color(0.035, 0.045, 0.085))
	draw_circle(Vector2(210.0, 190.0), 260.0, Color(0.12, 0.18, 0.36, 0.20))
	draw_circle(Vector2(1060.0, 560.0), 320.0, Color(0.24, 0.12, 0.28, 0.16))
	draw_circle(Vector2(660.0, 400.0), 200.0, Color(0.08, 0.22, 0.28, 0.14))
	for s in stars:
		var twinkle: float = 0.4 + 0.45 * sin(elapsed * s.speed + s.phase)
		draw_circle(s.pos, s.r, Color(0.82, 0.88, 1.0, clamp(twinkle, 0.15, 0.95)))
	draw_arc(STATION_POS, STATION_DELIVER_RADIUS, 0.0, TAU, 48, Color(0.45, 0.85, 1.0, 0.55), 3.0)
	draw_arc(STATION_POS, STATION_DELIVER_RADIUS + 8.0, 0.0, TAU, 48, Color(0.45, 0.85, 1.0, 0.18), 2.0)
	if cable_active:
		draw_line(tug_pos + cable_dir * 30.0, cable_pos, Color(1.0, 0.85, 0.45, 0.95), 4.0)
		draw_circle(cable_pos, 9.0, Color(1.0, 0.85, 0.45, 0.95))
	for pod in towed:
		draw_line(tug_pos, pod.pos, Color(0.95, 0.78, 0.4, 0.8), 3.0)
