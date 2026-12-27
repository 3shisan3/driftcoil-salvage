class_name HazardQuotaSystem
extends RefCounted

# 碎星牵引站 · 主系统 B：碎星障碍、船体损伤与限时配额模块（M2-2）
# 纯逻辑无节点依赖，与 TowingSystem 联动完成：
# 1) 三级碎星障碍与弹性碰撞/牵引站防堵偏转
# 2) 船体损伤、速度冲撞加成、无敌冷却与健康状态分级
# 3) 拖曳货舱撞礁崩断（联动 TowingSystem.snap_at）
# 4) 限时倒计时、紧急预警、配额交付与连交加分（联动 TowingSystem.remove_delivered）

const TowingScript = preload("res://scripts/towing.gd")

const DEFAULT_QUOTA_GOAL := 5
const DEFAULT_ROUND_TIME := 90.0
const DEFAULT_HULL_MAX := 100.0
const DEFAULT_INVULN_DURATION := 1.1
const DEFAULT_URGENT_THRESHOLD := 15.0
const DEFAULT_BASE_SCORE := 100
const DEFAULT_STREAK_BONUS := 25
const DEFAULT_STREAK_WINDOW := 6.0

const ROCK_TIERS := {
	"small": {
		"scale_min": 0.40,
		"scale_max": 0.49,
		"speed_min": 28.0,
		"speed_max": 46.0,
		"damage": 12.0,
		"mass": 0.7,
	},
	"medium": {
		"scale_min": 0.50,
		"scale_max": 0.61,
		"speed_min": 18.0,
		"speed_max": 34.0,
		"damage": 20.0,
		"mass": 1.0,
	},
	"large": {
		"scale_min": 0.62,
		"scale_max": 0.74,
		"speed_min": 10.0,
		"speed_max": 22.0,
		"damage": 28.0,
		"mass": 1.6,
	},
}

var rock_tiers: Dictionary = ROCK_TIERS.duplicate(true)

var quota_goal: int = DEFAULT_QUOTA_GOAL
var round_length: float = DEFAULT_ROUND_TIME
var hull_max: float = DEFAULT_HULL_MAX
var invuln_duration: float = DEFAULT_INVULN_DURATION
var urgent_threshold: float = DEFAULT_URGENT_THRESHOLD
var base_delivery_score: int = DEFAULT_BASE_SCORE
var streak_bonus_score: int = DEFAULT_STREAK_BONUS
var streak_window: float = DEFAULT_STREAK_WINDOW

# M3 动态修饰因子（由 FieldDirector 随阶段/路线/事件实时下发，默认 1.0/0.0 兼容 M2 单测）
var damage_mult: float = 1.0
var score_mult_bonus: float = 1.0
var streak_window_bonus: float = 0.0
var rock_speed_mult: float = 1.0

var elapsed: float = 0.0
var time_left: float = DEFAULT_ROUND_TIME
var hull: float = DEFAULT_HULL_MAX
var hit_cooldown: float = 0.0
var quota: int = 0
var score: int = 0
var deliveries_streak: int = 0
var last_delivery_elapsed: float = -99.0
var urgent_triggered: bool = false

var hits_taken: int = 0
var damage_taken_total: float = 0.0
var snaps_by_rock: int = 0


func reset(new_round_length: float = -1.0, new_quota_goal: int = -1) -> void:
	if new_round_length > 0.0:
		round_length = new_round_length
	if new_quota_goal > 0:
		quota_goal = new_quota_goal
	elapsed = 0.0
	time_left = round_length
	hull = hull_max
	hit_cooldown = 0.0
	quota = 0
	score = 0
	deliveries_streak = 0
	last_delivery_elapsed = -99.0
	urgent_triggered = false
	hits_taken = 0
	damage_taken_total = 0.0
	snaps_by_rock = 0
	damage_mult = 1.0
	score_mult_bonus = 1.0
	streak_window_bonus = 0.0
	rock_speed_mult = 1.0


func set_rock_tiers(tiers: Dictionary) -> void:
	if tiers.is_empty():
		return
	rock_tiers = tiers.duplicate(true)


func make_rock_spec(rng: RandomNumberGenerator, tier: String = "") -> Dictionary:
	var chosen := tier
	if chosen == "" or not rock_tiers.has(chosen):
		var names: Array = rock_tiers.keys()
		names.sort()
		var total_w := 0.0
		var default_weights := {"small": 0.30, "medium": 0.48, "large": 0.22}
		for n in names:
			var tcfg: Dictionary = rock_tiers[n]
			total_w += maxf(0.01, float(tcfg.get("weight", default_weights.get(n, 0.33))))
		var roll := rng.randf() * total_w
		var accum := 0.0
		chosen = str(names[0])
		for n in names:
			var tcfg: Dictionary = rock_tiers[n]
			accum += maxf(0.01, float(tcfg.get("weight", default_weights.get(n, 0.33))))
			if roll <= accum:
				chosen = str(n)
				break
	var cfg: Dictionary = rock_tiers[chosen]
	var scale_factor := rng.randf_range(float(cfg.scale_min), float(cfg.scale_max))
	var speed := rng.randf_range(float(cfg.speed_min), float(cfg.speed_max))
	var sprite_indices = cfg.get("sprite_indices", [])
	return {
		"tier": chosen,
		"label": str(cfg.get("label", chosen)),
		"scale": scale_factor,
		"radius": 64.0 * scale_factor * 0.78,
		"speed": speed,
		"damage": float(cfg.damage),
		"mass": float(cfg.mass),
		"spin": rng.randf_range(-0.32, 0.32),
		"sprite_indices": sprite_indices.duplicate() if sprite_indices is Array else [],
		"emp_slow_sec": float(cfg.get("emp_slow_sec", 0.0)),
		"emp_slow_mult": float(cfg.get("emp_slow_mult", 1.0)),
	}


func get_hull_state() -> String:
	if hull <= 0.0:
		return "destroyed"
	var ratio := hull / maxf(hull_max, 1.0)
	if ratio < 0.35:
		return "critical"
	if ratio < 0.70:
		return "damaged"
	return "nominal"


func is_time_critical() -> bool:
	return time_left <= urgent_threshold and time_left > 0.0


func step_timer(delta: float) -> Dictionary:
	elapsed += delta
	time_left -= delta
	hit_cooldown = maxf(0.0, hit_cooldown - delta)

	var urgent_just_entered := false
	if not urgent_triggered and time_left <= urgent_threshold and time_left > 0.0:
		urgent_triggered = true
		urgent_just_entered = true

	var timed_out := false
	if time_left <= 0.0:
		time_left = 0.0
		timed_out = true

	return {
		"timed_out": timed_out,
		"urgent_just_entered": urgent_just_entered,
		"time_left": time_left,
	}


func step_drifters(items: Array, delta: float, play_rect: Rect2, default_radius: float = 26.0, speed_scale: float = 1.0) -> void:
	for item in items:
		var pos: Vector2 = item.pos
		var vel: Vector2 = item.vel
		var radius: float = float(item.get("radius", default_radius))
		pos += vel * (delta * speed_scale)
		var min_x := play_rect.position.x + radius
		var max_x := play_rect.end.x - radius
		var min_y := play_rect.position.y + radius
		var max_y := play_rect.end.y - radius
		if pos.x < min_x:
			pos.x = min_x
			vel.x = absf(vel.x)
		elif pos.x > max_x:
			pos.x = max_x
			vel.x = -absf(vel.x)
		if pos.y < min_y:
			pos.y = min_y
			vel.y = absf(vel.y)
		elif pos.y > max_y:
			pos.y = max_y
			vel.y = -absf(vel.y)
		item.pos = pos
		item.vel = vel
		item.rot = float(item.get("rot", 0.0)) + float(item.get("spin", 0.0)) * delta


func deflect_rocks_from_station(rocks: Array, station_pos: Vector2, keepout_radius: float, delta: float) -> void:
	for rock in rocks:
		var r: float = float(rock.get("radius", 24.0))
		var safe_dist := keepout_radius + r
		var away: Vector2 = rock.pos - station_pos
		var d := away.length()
		if d < safe_dist and d > 0.001:
			var n := away / d
			rock.pos = station_pos + n * safe_dist
			var inward: float = rock.vel.dot(n)
			if inward < 0.0:
				rock.vel -= n * inward * 1.65
			rock.vel += n * 36.0 * delta


func resolve_rock_rock_collisions(rocks: Array) -> int:
	var collisions := 0
	var n := rocks.size()
	for i in range(n):
		var a: Dictionary = rocks[i]
		for j in range(i + 1, n):
			var b: Dictionary = rocks[j]
			var diff: Vector2 = b.pos - a.pos
			var min_dist: float = float(a.radius) + float(b.radius)
			var dist_sq := diff.length_squared()
			if dist_sq < min_dist * min_dist:
				var dist := sqrt(dist_sq)
				var normal := diff / dist if dist > 0.001 else Vector2.RIGHT
				var overlap := min_dist - dist
				var ma: float = maxf(float(a.get("mass", 1.0)), 0.1)
				var mb: float = maxf(float(b.get("mass", 1.0)), 0.1)
				var inv_a := 1.0 / ma
				var inv_b := 1.0 / mb
				var inv_sum := inv_a + inv_b
				a.pos -= normal * overlap * (inv_a / inv_sum)
				b.pos += normal * overlap * (inv_b / inv_sum)

				var rel_vel: Vector2 = b.vel - a.vel
				var sep_speed := rel_vel.dot(normal)
				if sep_speed < 0.0:
					var restitution := 0.85
					var impulse := -(1.0 + restitution) * sep_speed / inv_sum
					a.vel -= normal * (impulse * inv_a)
					b.vel += normal * (impulse * inv_b)
				collisions += 1
	return collisions


func resolve_rock_pod_collisions(rocks: Array, pods: Array) -> int:
	var collisions := 0
	for rock in rocks:
		for pod in pods:
			var diff: Vector2 = pod.pos - rock.pos
			var min_dist: float = float(rock.radius) + float(pod.get("radius", 26.0))
			var dist_sq := diff.length_squared()
			if dist_sq < min_dist * min_dist:
				var dist := sqrt(dist_sq)
				var normal := diff / dist if dist > 0.001 else Vector2.RIGHT
				pod.pos = rock.pos + normal * min_dist
				var rel_vel: Vector2 = pod.vel - rock.vel
				var inward := rel_vel.dot(normal)
				if inward < 0.0:
					pod.vel -= normal * inward * 1.45
				pod.vel += normal * 24.0
				if pod.vel.length() > 120.0:
					pod.vel = pod.vel.normalized() * 120.0
				collisions += 1
	return collisions


func resolve_tug_rock_collision(
	tug_pos: Vector2,
	tug_vel: Vector2,
	tug_radius: float,
	rocks: Array
) -> Dictionary:
	if hit_cooldown > 0.0:
		return {"hit": false, "cooldown": hit_cooldown}

	for i in range(rocks.size()):
		var rock: Dictionary = rocks[i]
		var min_dist: float = float(rock.radius) + tug_radius
		var diff: Vector2 = tug_pos - rock.pos
		if diff.length() < min_dist:
			var push := diff.normalized() if diff.length() > 0.001 else Vector2.RIGHT
			var rel_speed: float = maxf(0.0, -(tug_vel - rock.vel).dot(push))
			var base_dmg: float = float(rock.get("damage", 20.0))
			var speed_bonus: float = clampf((rel_speed - 180.0) * 0.04, 0.0, 8.0)
			var total_dmg := maxf(1.0, roundf((base_dmg + speed_bonus) * damage_mult))
			hull = maxf(0.0, hull - total_dmg)
			hit_cooldown = invuln_duration
			hits_taken += 1
			damage_taken_total += total_dmg

			var rock_mass: float = maxf(float(rock.get("mass", 1.0)), 0.5)
			var tug_impulse := push * (220.0 + 30.0 * rock_mass)
			var rock_impulse := -push * (65.0 / rock_mass)
			rock.vel += rock_impulse
			var new_tug_vel := tug_vel + tug_impulse
			var shake_amt := clampf(9.0 + total_dmg * 0.25, 10.0, 18.0)

			return {
				"hit": true,
				"rock_index": i,
				"tier": str(rock.get("tier", "medium")),
				"damage": total_dmg,
				"hull": hull,
				"hull_state": get_hull_state(),
				"new_tug_vel": new_tug_vel,
				"push_pos": rock.pos + push * min_dist,
				"shake": shake_amt,
				"destroyed": hull <= 0.0,
				"emp_slow_sec": float(rock.get("emp_slow_sec", 0.0)),
				"emp_slow_mult": float(rock.get("emp_slow_mult", 1.0)),
			}

	return {"hit": false}


func resolve_towed_rock_collisions(
	towing: TowingScript,
	rocks: Array,
	pods: Array,
	rng: RandomNumberGenerator = null
) -> Array:
	var events: Array = []
	var i := towing.towed.size() - 1
	while i >= 0:
		var pod: Dictionary = towing.towed[i]
		var pod_r: float = float(pod.get("radius", towing.pod_radius))
		for rock in rocks:
			var hit_dist: float = float(rock.radius) + pod_r * 0.82
			var diff: Vector2 = pod.pos - rock.pos
			if diff.length() < hit_dist:
				var push_dir := diff.normalized() if diff.length() > 0.001 else Vector2.RIGHT
				pod.pos = rock.pos + push_dir * hit_dist
				var rock_mass: float = maxf(float(rock.get("mass", 1.0)), 0.5)
				rock.vel -= push_dir * (38.0 / rock_mass)
				var snap_res := towing.snap_at(i, push_dir, 150.0, pods, rng)
				if snap_res.get("ok", false):
					snaps_by_rock += 1
					events.append({
						"pod": pod,
						"rock": rock,
						"tier": str(rock.get("tier", "medium")),
						"remaining": towing.towed.size(),
					})
				break
		i -= 1
	return events


func process_deliveries(
	towing: TowingScript,
	station_pos: Vector2,
	deliver_radius: float
) -> Dictionary:
	var delivered: Array = []
	var i := towing.towed.size() - 1
	while i >= 0:
		var pod: Dictionary = towing.towed[i]
		if pod.pos.distance_to(station_pos) <= deliver_radius:
			var rem := towing.remove_delivered(i)
			if rem.get("ok", false):
				var eff_streak_win := streak_window + streak_window_bonus
				if elapsed - last_delivery_elapsed <= eff_streak_win:
					deliveries_streak += 1
				else:
					deliveries_streak = 1
				last_delivery_elapsed = elapsed
				var bonus := (deliveries_streak - 1) * streak_bonus_score
				var score_mult: float = clampf(float(pod.get("score_mult", 1.0)), 0.25, 5.0)
				var points := int(roundf(float(base_delivery_score) * score_mult * score_mult_bonus)) + bonus
				quota += 1
				score += points
				delivered.append({
					"pod": pod,
					"points": points,
					"bonus": bonus,
					"streak": deliveries_streak,
				})
				if quota >= quota_goal:
					break
		i -= 1

	return {
		"delivered": delivered,
		"won": quota >= quota_goal,
		"quota": quota,
		"score": score,
	}


func evaluate_outcome() -> Dictionary:
	if quota >= quota_goal:
		return {"finished": true, "won": true, "reason": ""}
	if hull <= 0.0:
		return {"finished": true, "won": false, "reason": "船体破损归零"}
	if time_left <= 0.0:
		return {"finished": true, "won": false, "reason": "时间耗尽，未达配额"}
	return {"finished": false, "won": false, "reason": ""}
