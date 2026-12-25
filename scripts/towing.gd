class_name TowingSystem
extends RefCounted

# 碎星牵引站 · 主系统 A：抛缆与拖曳物理模块（M2-1）
# 纯逻辑无节点依赖，覆盖：抛缆射出/命中/空放/阻挡、双拖曳链式队列、
# 缆绳长度收放、张力与过载崩断、负载减速系数、主动解缆与外力脱钩。

const DEFAULT_MAX_TOW := 2
const DEFAULT_CABLE_SPEED := 1150.0
const DEFAULT_CABLE_MAX_LEN := 420.0
const DEFAULT_CABLE_HIT_RADIUS := 36.0
const DEFAULT_CABLE_START_OFFSET := 32.0

const DEFAULT_ROPE_MIN := 76.0
const DEFAULT_ROPE_MAX := 190.0
const DEFAULT_ROPE_REEL_SPEED := 320.0
const DEFAULT_ROPE_ADJUST_SPEED := 180.0
const DEFAULT_SECONDARY_ROPE_SCALE := 0.72

const DEFAULT_LOAD_ACCEL_FACTOR := 0.16
const DEFAULT_LOAD_SPEED_FACTOR := 0.07
const DEFAULT_POD_RADIUS := 26.0

const DEFAULT_OVERLOAD_TENSION := 0.92
const DEFAULT_OVERLOAD_REL_SPEED := 155.0
const DEFAULT_OVERLOAD_SNAP_TIME := 2.6

var max_tow: int = DEFAULT_MAX_TOW
var cable_speed: float = DEFAULT_CABLE_SPEED
var cable_max_len: float = DEFAULT_CABLE_MAX_LEN
var cable_hit_radius: float = DEFAULT_CABLE_HIT_RADIUS
var cable_start_offset: float = DEFAULT_CABLE_START_OFFSET

var rope_min: float = DEFAULT_ROPE_MIN
var rope_max: float = DEFAULT_ROPE_MAX
var rope_reel_speed: float = DEFAULT_ROPE_REEL_SPEED
var rope_adjust_speed: float = DEFAULT_ROPE_ADJUST_SPEED
var secondary_rope_scale: float = DEFAULT_SECONDARY_ROPE_SCALE

var load_accel_factor: float = DEFAULT_LOAD_ACCEL_FACTOR
var load_speed_factor: float = DEFAULT_LOAD_SPEED_FACTOR
var pod_radius: float = DEFAULT_POD_RADIUS

var overload_tension_threshold: float = DEFAULT_OVERLOAD_TENSION
var overload_rel_speed_threshold: float = DEFAULT_OVERLOAD_REL_SPEED
var overload_snap_time: float = DEFAULT_OVERLOAD_SNAP_TIME

var towed: Array = []
var cable_active: bool = false
var cable_pos: Vector2 = Vector2.ZERO
var cable_dir: Vector2 = Vector2.RIGHT
var cable_len: float = 0.0

var total_launches: int = 0
var total_attaches: int = 0
var total_detaches: int = 0
var total_overload_snaps: int = 0


func reset() -> void:
	towed.clear()
	cable_active = false
	cable_pos = Vector2.ZERO
	cable_dir = Vector2.RIGHT
	cable_len = 0.0
	total_launches = 0
	total_attaches = 0
	total_detaches = 0
	total_overload_snaps = 0


func is_full() -> bool:
	return towed.size() >= max_tow


func get_slot_rope_bounds(slot_index: int) -> Vector2:
	var scale := 1.0 if slot_index <= 0 else secondary_rope_scale
	return Vector2(rope_min * scale, rope_max * scale)


func get_total_load_mass() -> float:
	var total := 0.0
	for pod in towed:
		total += float(pod.get("mass", 1.0))
	return total


func get_accel_multiplier() -> float:
	return 1.0 / (1.0 + load_accel_factor * get_total_load_mass())


func get_max_speed_multiplier() -> float:
	return maxf(0.45, 1.0 - load_speed_factor * get_total_load_mass())


func launch_cable(tug_pos: Vector2, tug_angle: float) -> Dictionary:
	if cable_active:
		return {"ok": false, "reason": "active"}
	if towed.size() >= max_tow:
		return {"ok": false, "reason": "full", "count": towed.size(), "max": max_tow}
	cable_active = true
	cable_dir = Vector2.RIGHT.rotated(tug_angle)
	cable_pos = tug_pos + cable_dir * cable_start_offset
	cable_len = 0.0
	total_launches += 1
	return {"ok": true, "reason": "launched", "pos": cable_pos, "dir": cable_dir}


func cancel_cable() -> void:
	cable_active = false
	cable_len = 0.0


func step_cable(
	delta: float,
	tug_pos: Vector2,
	tug_vel: Vector2,
	pods: Array,
	rocks: Array = [],
	block_by_rocks: bool = false
) -> Dictionary:
	if not cable_active:
		return {"event": "idle"}

	var step := cable_speed * delta
	var prev := cable_pos
	var next := cable_pos + cable_dir * step
	cable_len += step

	# 检测本步线段上最近的命中货舱
	var hit_pod_idx := -1
	var hit_pod_dist := INF
	for i in range(pods.size()):
		var pod: Dictionary = pods[i]
		var closest := Geometry2D.get_closest_point_to_segment(pod.pos, prev, next)
		var hit_r: float = maxf(cable_hit_radius, float(pod.get("radius", pod_radius)) + 10.0)
		if closest.distance_to(pod.pos) <= hit_r:
			var d := prev.distance_to(closest)
			if d < hit_pod_dist:
				hit_pod_dist = d
				hit_pod_idx = i

	# 可选：碎星阻挡缆绳（先于货舱命中则偏折弹回）
	if block_by_rocks and not rocks.is_empty():
		var hit_rock_idx := -1
		var hit_rock_dist := INF
		for j in range(rocks.size()):
			var rock: Dictionary = rocks[j]
			var closest_r := Geometry2D.get_closest_point_to_segment(rock.pos, prev, next)
			var block_r: float = float(rock.get("radius", 24.0)) * 0.85
			if closest_r.distance_to(rock.pos) <= block_r:
				var dr := prev.distance_to(closest_r)
				if dr < hit_rock_dist:
					hit_rock_dist = dr
					hit_rock_idx = j
		if hit_rock_idx >= 0 and hit_rock_dist < hit_pod_dist:
			var blocker: Dictionary = rocks[hit_rock_idx]
			cable_active = false
			cable_pos = next
			return {"event": "blocked", "rock": blocker, "pos": next}

	if hit_pod_idx >= 0:
		var pod: Dictionary = pods[hit_pod_idx]
		cable_active = false
		cable_pos = next
		pods.remove_at(hit_pod_idx)
		var slot_idx := towed.size()
		var anchor_pos: Vector2 = tug_pos if slot_idx == 0 else towed[slot_idx - 1].pos
		var bounds := get_slot_rope_bounds(slot_idx)
		var dist_to_anchor: float = anchor_pos.distance_to(pod.pos)
		pod["rope_len"] = clampf(dist_to_anchor, bounds.x, bounds.y)
		pod["tension"] = 0.0
		pod["overload"] = 0.0
		pod["spin"] = 0.0
		pod["slot"] = slot_idx
		pod["vel"] = pod.vel * 0.3 + tug_vel * 0.35
		towed.append(pod)
		total_attaches += 1
		return {"event": "hit", "pod": pod, "count": towed.size(), "slot": slot_idx}

	cable_pos = next
	if cable_len >= cable_max_len:
		cable_active = false
		return {"event": "miss", "pos": next}

	return {"event": "flying", "prev": prev, "next": next, "cable_len": cable_len}


func adjust_rope_length(delta_len: float) -> bool:
	if towed.is_empty() or is_zero_approx(delta_len):
		return false
	var changed := false
	for idx in range(towed.size()):
		var pod: Dictionary = towed[idx]
		var bounds := get_slot_rope_bounds(idx)
		var old_len: float = float(pod.get("rope_len", bounds.x))
		var new_len := clampf(old_len + delta_len, bounds.x, bounds.y)
		if not is_equal_approx(old_len, new_len):
			pod["rope_len"] = new_len
			changed = true
	return changed


func apply_station_tractor(
	delta: float,
	station_pos: Vector2,
	tractor_radius: float,
	pull_strength: float = 280.0
) -> int:
	var affected := 0
	for pod in towed:
		var to_center: Vector2 = station_pos - pod.pos
		var d := to_center.length()
		if d > 1.0 and d <= tractor_radius:
			var factor := 1.0 - clampf(d / maxf(tractor_radius, 1.0), 0.0, 1.0)
			pod.vel += (to_center / d) * pull_strength * (0.45 + 0.55 * factor) * delta
			affected += 1
	return affected


func step_towed(
	delta: float,
	tug_pos: Vector2,
	tug_vel: Vector2,
	play_rect: Rect2,
	pods: Array,
	rng: RandomNumberGenerator = null
) -> Dictionary:
	var overload_indices: Array = []

	for idx in range(towed.size()):
		var pod: Dictionary = towed[idx]
		pod["slot"] = idx
		var bounds := get_slot_rope_bounds(idx)
		var rope_len: float = float(pod.get("rope_len", bounds.x))
		if rope_len > bounds.y:
			rope_len = maxf(bounds.y, rope_len - rope_reel_speed * delta)
			pod["rope_len"] = rope_len
		elif rope_len < bounds.x:
			rope_len = minf(bounds.x, rope_len + rope_reel_speed * delta)
			pod["rope_len"] = rope_len

		var anchor_pos: Vector2 = tug_pos if idx == 0 else towed[idx - 1].pos
		var anchor_vel: Vector2 = tug_vel if idx == 0 else towed[idx - 1].vel

		var to_pod: Vector2 = pod.pos - anchor_pos
		var dist := to_pod.length()
		var rope_dir := to_pod / dist if dist > 0.001 else Vector2.RIGHT
		var ratio: float = dist / maxf(rope_len, 1.0)
		var tension := clampf((ratio - 0.82) / 0.18, 0.0, 1.0)

		# 缆绳张力：绷紧时把货舱拽向锚点，并拉向锚点速度
		if ratio > 0.86:
			var pull: float = (ratio - 0.86) / 0.14
			pod.vel += (-rope_dir) * 520.0 * pull * delta
			# 后舱绷紧时给前舱施加适度反作用拉力
			if idx > 0:
				var front: Dictionary = towed[idx - 1]
				front.vel += rope_dir * 130.0 * pull * delta

		if dist > rope_len:
			pod.pos = anchor_pos + rope_dir * rope_len
			var radial_out: float = pod.vel.dot(rope_dir)
			if radial_out > 0.0:
				pod.vel -= rope_dir * radial_out
			pod.vel = pod.vel.lerp(anchor_vel, clampf(5.0 * delta, 0.0, 1.0))
			tension = 1.0

		pod["tension"] = tension

		# 过载检测：高张力且相对拉扯速度大时累计过载计时，否则衰减
		var rel_speed: float = (pod.vel - anchor_vel).length()
		var overload: float = float(pod.get("overload", 0.0))
		if tension >= overload_tension_threshold and rel_speed >= overload_rel_speed_threshold:
			overload += delta
		else:
			overload = maxf(0.0, overload - 1.6 * delta)
		pod["overload"] = overload
		if overload >= overload_snap_time:
			overload_indices.append(idx)

		pod.vel *= exp(-1.6 * delta)
		var next_pos: Vector2 = pod.pos + pod.vel * delta
		var r: float = float(pod.get("radius", pod_radius))
		next_pos.x = clampf(next_pos.x, play_rect.position.x + r, play_rect.end.x - r)
		next_pos.y = clampf(next_pos.y, play_rect.position.y + r, play_rect.end.y - r)

		var after_vec: Vector2 = next_pos - anchor_pos
		var after_dist := after_vec.length()
		if after_dist > rope_len:
			var after_dir := after_vec / after_dist
			next_pos = anchor_pos + after_dir * rope_len
			var radial2: float = pod.vel.dot(after_dir)
			if radial2 > 0.0:
				pod.vel -= after_dir * radial2

		pod.pos = next_pos
		if pod.vel.length() > 26.0:
			pod["rot"] = lerp_angle(float(pod.get("rot", 0.0)), pod.vel.angle(), clampf(4.5 * delta, 0.0, 1.0))

	# 倒序处理过载崩断，避免遍历中移位
	var overload_snapped: Array = []
	for k in range(overload_indices.size() - 1, -1, -1):
		var snap_idx: int = overload_indices[k]
		if snap_idx >= 0 and snap_idx < towed.size():
			var p: Dictionary = towed[snap_idx]
			var away: Vector2 = (p.pos - tug_pos)
			var push_dir := away.normalized() if away.length() > 0.01 else Vector2.RIGHT
			var res := snap_at(snap_idx, push_dir, 90.0, pods, rng)
			if res.get("ok", false):
				total_overload_snaps += 1
				overload_snapped.append(res.pod)

	return {"overload_snapped": overload_snapped}


func detach_last(
	tug_pos: Vector2,
	tug_vel: Vector2,
	pods: Array,
	rng: RandomNumberGenerator = null
) -> Dictionary:
	if towed.is_empty():
		return {"ok": false, "reason": "empty"}
	var pod: Dictionary = towed.pop_back()
	pod["spin"] = rng.randf_range(-0.4, 0.4) if rng != null else 0.25
	var away: Vector2 = pod.pos - tug_pos
	if away.length() > 0.01:
		pod["vel"] = pod.vel * 0.5 + away.normalized() * 40.0 + tug_vel * 0.25
	pod["tension"] = 0.0
	pod["overload"] = 0.0
	pod["slot"] = -1
	pods.append(pod)
	total_detaches += 1
	_reindex_slots()
	return {"ok": true, "pod": pod, "remaining": towed.size()}


func detach_all(
	tug_pos: Vector2,
	tug_vel: Vector2,
	pods: Array,
	rng: RandomNumberGenerator = null
) -> Array:
	var detached: Array = []
	while not towed.is_empty():
		var res := detach_last(tug_pos, tug_vel, pods, rng)
		if res.get("ok", false):
			detached.append(res.pod)
		else:
			break
	return detached


func snap_at(
	index: int,
	push_dir: Vector2,
	push_speed: float,
	pods: Array,
	rng: RandomNumberGenerator = null
) -> Dictionary:
	if index < 0 or index >= towed.size():
		return {"ok": false, "reason": "out_of_range"}
	var pod: Dictionary = towed[index]
	var dir := push_dir.normalized() if push_dir.length() > 0.001 else Vector2.RIGHT
	pod["vel"] = pod.vel * 0.4 + dir * push_speed
	pod["spin"] = rng.randf_range(-0.5, 0.5) if rng != null else -0.3
	pod["tension"] = 0.0
	pod["overload"] = 0.0
	pod["slot"] = -1
	towed.remove_at(index)
	pods.append(pod)
	_reindex_slots()
	return {"ok": true, "pod": pod, "remaining": towed.size()}


func remove_delivered(index: int) -> Dictionary:
	if index < 0 or index >= towed.size():
		return {"ok": false}
	var pod: Dictionary = towed[index]
	towed.remove_at(index)
	_reindex_slots()
	return {"ok": true, "pod": pod, "remaining": towed.size()}


func _reindex_slots() -> void:
	for idx in range(towed.size()):
		var pod: Dictionary = towed[idx]
		pod["slot"] = idx
		var bounds := get_slot_rope_bounds(idx)
		pod["rope_len"] = clampf(float(pod.get("rope_len", bounds.x)), bounds.x, bounds.y)


func max_tension() -> float:
	var m := 0.0
	for pod in towed:
		m = maxf(m, float(pod.get("tension", 0.0)))
	return m


func max_overload_ratio() -> float:
	if overload_snap_time <= 0.0:
		return 0.0
	var m := 0.0
	for pod in towed:
		m = maxf(m, clampf(float(pod.get("overload", 0.0)) / overload_snap_time, 0.0, 1.0))
	return m


func average_rope_length() -> float:
	if towed.is_empty():
		return 0.0
	var total := 0.0
	for pod in towed:
		total += float(pod.get("rope_len", rope_min))
	return total / float(towed.size())


func get_rope_segments(tug_pos: Vector2, tug_angle: float) -> Array:
	var segments: Array = []
	var tug_hook := tug_pos + Vector2.RIGHT.rotated(tug_angle) * 12.0
	for idx in range(towed.size()):
		var pod: Dictionary = towed[idx]
		var from_pt: Vector2 = tug_hook if idx == 0 else towed[idx - 1].pos
		var to_pt: Vector2 = pod.pos
		var dist := from_pt.distance_to(to_pt)
		var r_len: float = maxf(float(pod.get("rope_len", rope_min)), 1.0)
		var slack := maxf(0.0, r_len - dist)
		var tension: float = float(pod.get("tension", 0.0))
		var overload_ratio := clampf(float(pod.get("overload", 0.0)) / maxf(overload_snap_time, 0.01), 0.0, 1.0)
		segments.append({
			"slot": idx,
			"from": from_pt,
			"to": to_pt,
			"dist": dist,
			"rope_len": r_len,
			"slack": slack,
			"tension": tension,
			"overload_ratio": overload_ratio,
		})
	return segments
