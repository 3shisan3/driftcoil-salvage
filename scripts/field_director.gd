class_name FieldDirector
extends RefCounted

# 碎星牵引站 · M3-1 / M3-2 场域导演与数值曲线模块
# 纯逻辑无节点依赖，全部由 data/game_config.json 驱动：
# 1) 牵引站 3 级升级体系（由交付能量推进：Lv.1 基础阵列 -> Lv.2 增压阵列 -> Lv.3 超导核心）
# 2) 3 条可玩战术路线（balanced 均衡 / swift 疾航 / heavy 重载）
# 3) 4 种随机空间事件（tractor_surge / ion_storm / solar_wind / salvage_rush + calm）
# 4) 前/中/后期 3 阶段动态曲线（碎星速度、伤害、事件与货舱权重随进度演进）
# 5) 离子星减速扰动（EMP）与完整存档序列化/恢复支持

const ROUTE_ORDER := ["balanced", "swift", "heavy"]

var station_upgrades: Array = []
var routes: Dictionary = {}
var space_events_cfg: Dictionary = {}
var progression_phases: Array = []

var weather_seed: int = 0
var route_id: String = "balanced"
var station_energy: int = 0
var station_level: int = 1
var phase_id: String = "early"
var phase_label: String = "前期·外环"

var active_event: String = "calm"
var active_event_label: String = "星域平静"
var event_time_left: float = 0.0
var next_event_in: float = 8.0
var event_cycle: int = 0
var events_triggered: int = 0

var emp_timer: float = 0.0
var emp_slow_mult: float = 1.0


func _init() -> void:
	apply_config({})


func apply_config(cfg: Dictionary) -> void:
	var raw_up = cfg.get("station_upgrades", [])
	if raw_up is Array and not raw_up.is_empty():
		station_upgrades = raw_up.duplicate(true)
	else:
		station_upgrades = [
			{"level": 1, "name": "基础阵列", "energy_req": 0, "tractor_radius_bonus": 0.0, "tractor_strength_bonus": 0.0, "streak_window_bonus": 0.0, "score_mult": 1.0, "delivery_repair": 0.0, "overload_resilience": 1.0},
			{"level": 2, "name": "增压阵列", "energy_req": 2, "tractor_radius_bonus": 26.0, "tractor_strength_bonus": 95.0, "streak_window_bonus": 1.2, "score_mult": 1.1, "delivery_repair": 0.0, "overload_resilience": 1.12},
			{"level": 3, "name": "超导核心", "energy_req": 4, "tractor_radius_bonus": 54.0, "tractor_strength_bonus": 190.0, "streak_window_bonus": 2.4, "score_mult": 1.2, "delivery_repair": 4.0, "overload_resilience": 1.25},
		]
	station_upgrades.sort_custom(func(a, b): return int(a.get("energy_req", 0)) < int(b.get("energy_req", 0)))

	var raw_routes = cfg.get("routes", {})
	if raw_routes is Dictionary and not raw_routes.is_empty():
		routes = raw_routes.duplicate(true)
	else:
		routes = {
			"balanced": {"label": "均衡航道", "short": "均衡", "tug_accel_mult": 1.0, "tug_speed_mult": 1.0, "cable_speed_mult": 1.0, "load_penalty_mult": 1.0, "overload_resilience": 1.0, "damage_taken_mult": 1.0, "score_mult": 1.0, "repair_bonus": 0.0},
			"swift": {"label": "疾航快运", "short": "疾航", "tug_accel_mult": 1.16, "tug_speed_mult": 1.12, "cable_speed_mult": 1.15, "load_penalty_mult": 1.15, "overload_resilience": 0.9, "damage_taken_mult": 1.15, "score_mult": 1.05, "repair_bonus": 0.0},
			"heavy": {"label": "重载双拖", "short": "重载", "tug_accel_mult": 0.96, "tug_speed_mult": 0.92, "cable_speed_mult": 0.95, "load_penalty_mult": 0.65, "overload_resilience": 1.35, "damage_taken_mult": 0.82, "score_mult": 1.08, "repair_bonus": 4.0},
		}
	if not routes.has(route_id):
		route_id = "balanced" if routes.has("balanced") else str(routes.keys()[0])

	var raw_ev = cfg.get("space_events", {})
	if raw_ev is Dictionary and raw_ev.has("types") and raw_ev["types"] is Dictionary and not raw_ev["types"].is_empty():
		space_events_cfg = raw_ev.duplicate(true)
	else:
		space_events_cfg = {
			"first_event_delay": 8.0,
			"period_sec": 16.0,
			"duration_sec": 7.5,
			"types": {
				"tractor_surge": {"label": "引力潮汐", "tractor_radius_delta": 36.0, "tractor_strength_delta": 180.0, "rock_speed_mult": 1.0, "overload_rate_mult": 0.9, "score_mult": 1.0, "streak_window_bonus": 0.0, "wind_force": [0.0, 0.0]},
				"ion_storm": {"label": "离子磁暴", "tractor_radius_delta": -12.0, "tractor_strength_delta": -100.0, "rock_speed_mult": 1.16, "overload_rate_mult": 1.22, "score_mult": 1.12, "streak_window_bonus": 0.0, "wind_force": [0.0, 0.0]},
				"solar_wind": {"label": "太阳风流", "tractor_radius_delta": 0.0, "tractor_strength_delta": 20.0, "rock_speed_mult": 1.06, "overload_rate_mult": 1.05, "score_mult": 1.05, "streak_window_bonus": 0.5, "wind_force": [62.0, -34.0]},
				"salvage_rush": {"label": "共振窗口", "tractor_radius_delta": 18.0, "tractor_strength_delta": 60.0, "rock_speed_mult": 1.02, "overload_rate_mult": 0.95, "score_mult": 1.35, "streak_window_bonus": 2.0, "wind_force": [0.0, 0.0]},
			},
		}

	var raw_phases = cfg.get("progression_phases", [])
	if raw_phases is Array and not raw_phases.is_empty():
		progression_phases = raw_phases.duplicate(true)
	else:
		progression_phases = [
			{"id": "early", "label": "前期·外环", "min_progress": 0.0, "rock_speed_mult": 0.95, "damage_mult": 0.92, "event_period_mult": 1.15, "event_weights": {"tractor_surge": 0.45, "salvage_rush": 0.35, "solar_wind": 0.20, "ion_storm": 0.0}, "pod_weight_mults": {}},
			{"id": "mid", "label": "中期·增密", "min_progress": 0.34, "rock_speed_mult": 1.08, "damage_mult": 1.0, "event_period_mult": 1.0, "event_weights": {"tractor_surge": 0.28, "salvage_rush": 0.27, "solar_wind": 0.25, "ion_storm": 0.20}, "pod_weight_mults": {}},
			{"id": "late", "label": "后期·冲刺", "min_progress": 0.67, "rock_speed_mult": 1.20, "damage_mult": 1.08, "event_period_mult": 0.88, "event_weights": {"tractor_surge": 0.24, "salvage_rush": 0.30, "solar_wind": 0.22, "ion_storm": 0.24}, "pod_weight_mults": {}},
		]
	progression_phases.sort_custom(func(a, b): return float(a.get("min_progress", 0.0)) < float(b.get("min_progress", 0.0)))


func reset(seed_val: int = 0, selected_route: String = "") -> void:
	weather_seed = seed_val
	if selected_route != "" and routes.has(selected_route):
		route_id = selected_route
	station_energy = 0
	station_level = 1
	phase_id = str(progression_phases[0].get("id", "early"))
	phase_label = str(progression_phases[0].get("label", "前期·外环"))
	active_event = "calm"
	active_event_label = "星域平静"
	event_time_left = 0.0
	next_event_in = maxf(2.0, float(space_events_cfg.get("first_event_delay", 8.0)))
	event_cycle = 0
	events_triggered = 0
	emp_timer = 0.0
	emp_slow_mult = 1.0


func set_route(new_route: String) -> bool:
	if not routes.has(new_route):
		return false
	route_id = new_route
	return true


func cycle_route() -> String:
	var idx := ROUTE_ORDER.find(route_id)
	if idx < 0:
		route_id = "balanced"
		return route_id
	for offset in range(1, ROUTE_ORDER.size() + 1):
		var cand: String = ROUTE_ORDER[(idx + offset) % ROUTE_ORDER.size()]
		if routes.has(cand):
			route_id = cand
			return route_id
	return route_id


func get_route_cfg() -> Dictionary:
	if routes.has(route_id):
		return routes[route_id]
	return routes.values()[0]


func get_station_upgrade_cfg() -> Dictionary:
	var best: Dictionary = station_upgrades[0]
	for up in station_upgrades:
		if station_energy >= int(up.get("energy_req", 0)):
			best = up
	return best


func get_phase_cfg() -> Dictionary:
	for ph in progression_phases:
		if str(ph.get("id", "")) == phase_id:
			return ph
	return progression_phases[0]


func get_active_event_cfg() -> Dictionary:
	if active_event == "calm":
		return {
			"label": "星域平静",
			"tractor_radius_delta": 0.0,
			"tractor_strength_delta": 0.0,
			"rock_speed_mult": 1.0,
			"overload_rate_mult": 1.0,
			"score_mult": 1.0,
			"streak_window_bonus": 0.0,
			"wind_force": [0.0, 0.0],
		}
	var types: Dictionary = space_events_cfg.get("types", {})
	if types.has(active_event):
		return types[active_event]
	return {
		"label": "星域平静",
		"tractor_radius_delta": 0.0,
		"tractor_strength_delta": 0.0,
		"rock_speed_mult": 1.0,
		"overload_rate_mult": 1.0,
		"score_mult": 1.0,
		"streak_window_bonus": 0.0,
		"wind_force": [0.0, 0.0],
	}


func get_pod_weight_multipliers() -> Dictionary:
	var ph := get_phase_cfg()
	var m = ph.get("pod_weight_mults", {})
	return m if m is Dictionary else {}


func compute_progress(quota: int, quota_goal: int, elapsed: float, round_length: float) -> float:
	var q_ratio := float(quota) / maxf(float(quota_goal), 1.0)
	var t_ratio := elapsed / maxf(round_length, 1.0)
	return clampf(maxf(q_ratio, t_ratio), 0.0, 1.0)


func step(delta: float, quota: int, quota_goal: int, elapsed: float, round_length: float) -> Dictionary:
	var out := {
		"phase_changed": false,
		"event_started": "",
		"event_ended": "",
	}

	# 1) 更新 EMP 减速计时
	if emp_timer > 0.0:
		emp_timer = maxf(0.0, emp_timer - delta)
		if emp_timer <= 0.0:
			emp_slow_mult = 1.0

	# 2) 更新前/中/后期阶段
	var prog := compute_progress(quota, quota_goal, elapsed, round_length)
	var target_ph: Dictionary = progression_phases[0]
	for ph in progression_phases:
		if prog >= float(ph.get("min_progress", 0.0)):
			target_ph = ph
	var new_pid := str(target_ph.get("id", "early"))
	if new_pid != phase_id:
		phase_id = new_pid
		phase_label = str(target_ph.get("label", new_pid))
		out["phase_changed"] = true

	# 3) 更新空间事件周期
	if active_event != "calm":
		event_time_left -= delta
		if event_time_left <= 0.0:
			out["event_ended"] = active_event
			active_event = "calm"
			active_event_label = "星域平静"
			event_time_left = 0.0
			var period_base := maxf(4.0, float(space_events_cfg.get("period_sec", 16.0)))
			var dur_base := maxf(2.0, float(space_events_cfg.get("duration_sec", 7.5)))
			var p_mult := clampf(float(target_ph.get("event_period_mult", 1.0)), 0.5, 2.0)
			next_event_in = maxf(3.0, (period_base - dur_base) * p_mult)
	else:
		next_event_in -= delta
		if next_event_in <= 0.0:
			event_cycle += 1
			events_triggered += 1
			var chosen := _pick_event_for_cycle(event_cycle, target_ph)
			active_event = chosen
			var ev_cfg := get_active_event_cfg()
			active_event_label = str(ev_cfg.get("label", chosen))
			event_time_left = maxf(2.5, float(space_events_cfg.get("duration_sec", 7.5)))
			next_event_in = 0.0
			out["event_started"] = active_event

	return out


func _pick_event_for_cycle(cycle: int, phase_cfg: Dictionary) -> String:
	var types: Dictionary = space_events_cfg.get("types", {})
	if types.is_empty():
		return "calm"
	var names: Array = types.keys()
	names.sort()
	var weights_map = phase_cfg.get("event_weights", {})
	var total_w := 0.0
	var eligible: Array = []
	for n in names:
		var w := 1.0
		if weights_map is Dictionary and weights_map.has(n):
			w = maxf(0.0, float(weights_map[n]))
		if w > 0.0:
			eligible.append({"id": str(n), "w": w})
			total_w += w
	if eligible.is_empty() or total_w <= 0.0:
		return str(names[cycle % names.size()])
	var det_rng := RandomNumberGenerator.new()
	det_rng.seed = int(weather_seed * 1315423911 + cycle * 2654435761) & 0x7fffffff
	var roll := det_rng.randf() * total_w
	var accum := 0.0
	for item in eligible:
		accum += float(item.w)
		if roll <= accum:
			return str(item.id)
	return str(eligible[eligible.size() - 1].id)


func on_pod_delivered(pod: Dictionary, hazards) -> Dictionary:
	var energy_gain := maxi(1, int(pod.get("station_energy", 1)))
	var old_level := station_level
	station_energy += energy_gain
	var up := get_station_upgrade_cfg()
	station_level = int(up.get("level", 1))
	var upgraded := station_level > old_level

	var route_cfg := get_route_cfg()
	var repair_total := maxf(0.0, float(pod.get("repair_hull", 0.0)))
	if repair_total > 0.0:
		repair_total += maxf(0.0, float(route_cfg.get("repair_bonus", 0.0)))
	repair_total += maxf(0.0, float(up.get("delivery_repair", 0.0)))

	var actual_repaired := 0.0
	if repair_total > 0.0 and hazards != null:
		var before_h: float = hazards.hull
		hazards.hull = minf(hazards.hull_max, hazards.hull + repair_total)
		actual_repaired = hazards.hull - before_h

	var bonus_time := maxf(0.0, float(pod.get("bonus_time", 0.0)))
	var actual_time_added := 0.0
	if bonus_time > 0.0 and hazards != null:
		var before_t: float = hazards.time_left
		hazards.time_left = minf(hazards.round_length, hazards.time_left + bonus_time)
		actual_time_added = hazards.time_left - before_t

	return {
		"energy_gain": energy_gain,
		"station_energy": station_energy,
		"station_level": station_level,
		"station_name": str(up.get("name", "基础阵列")),
		"upgraded": upgraded,
		"repaired_hull": actual_repaired,
		"time_added": actual_time_added,
	}


func apply_emp_from_rock(hit_res: Dictionary) -> bool:
	var sec := maxf(0.0, float(hit_res.get("emp_slow_sec", 0.0)))
	var mult := clampf(float(hit_res.get("emp_slow_mult", 1.0)), 0.35, 1.0)
	if sec > 0.0 and mult < 0.99:
		emp_timer = maxf(emp_timer, sec)
		emp_slow_mult = minf(emp_slow_mult, mult)
		return true
	return false


func get_effective_modifiers(base_cfg: Dictionary) -> Dictionary:
	var r: Dictionary = base_cfg.get("round", {})
	var t: Dictionary = base_cfg.get("tug", {})
	var tw: Dictionary = base_cfg.get("towing", {})
	var up := get_station_upgrade_cfg()
	var rt := get_route_cfg()
	var ev := get_active_event_cfg()
	var ph := get_phase_cfg()

	var emp_mult := emp_slow_mult if emp_timer > 0.0 else 1.0
	var wind_arr = ev.get("wind_force", [0.0, 0.0])
	var wind_vec := Vector2(float(wind_arr[0]), float(wind_arr[1])) if (wind_arr is Array and wind_arr.size() >= 2) else Vector2.ZERO

	var overload_res := maxf(0.5, float(up.get("overload_resilience", 1.0)) * float(rt.get("overload_resilience", 1.0)))
	var overload_ev := maxf(0.5, float(ev.get("overload_rate_mult", 1.0)))
	var base_snap := float(tw.get("overload_snap_time", 2.6))

	return {
		"station_level": station_level,
		"station_name": str(up.get("name", "基础阵列")),
		"station_energy": station_energy,
		"route_id": route_id,
		"route_label": str(rt.get("label", route_id)),
		"route_short": str(rt.get("short", route_id)),
		"phase_id": phase_id,
		"phase_label": phase_label,
		"active_event": active_event,
		"active_event_label": active_event_label,
		"event_time_left": event_time_left,
		"tractor_extra_radius": maxf(10.0, float(r.get("station_tractor_extra_radius", 58.0)) + float(up.get("tractor_radius_bonus", 0.0)) + float(ev.get("tractor_radius_delta", 0.0))),
		"tractor_strength": maxf(60.0, float(r.get("station_tractor_strength", 300.0)) + float(up.get("tractor_strength_bonus", 0.0)) + float(ev.get("tractor_strength_delta", 0.0))),
		"tug_accel": float(t.get("accel", 1250.0)) * float(rt.get("tug_accel_mult", 1.0)) * emp_mult,
		"tug_max_speed": float(t.get("max_speed", 340.0)) * float(rt.get("tug_speed_mult", 1.0)) * emp_mult,
		"cable_speed": float(tw.get("cable_speed", 1150.0)) * float(rt.get("cable_speed_mult", 1.0)),
		"load_accel_factor": float(tw.get("load_accel_factor", 0.16)) * float(rt.get("load_penalty_mult", 1.0)),
		"load_speed_factor": float(tw.get("load_speed_factor", 0.07)) * float(rt.get("load_penalty_mult", 1.0)),
		"overload_snap_time": clampf(base_snap * overload_res / overload_ev, 0.8, 12.0),
		"damage_mult": clampf(float(ph.get("damage_mult", 1.0)) * float(rt.get("damage_taken_mult", 1.0)), 0.4, 2.0),
		"rock_speed_mult": clampf(float(ph.get("rock_speed_mult", 1.0)) * float(ev.get("rock_speed_mult", 1.0)), 0.6, 2.0),
		"score_mult": clampf(float(up.get("score_mult", 1.0)) * float(rt.get("score_mult", 1.0)) * float(ev.get("score_mult", 1.0)), 0.5, 4.0),
		"streak_window_bonus": maxf(0.0, float(up.get("streak_window_bonus", 0.0)) + float(ev.get("streak_window_bonus", 0.0))),
		"wind_force": wind_vec,
		"emp_active": emp_timer > 0.0,
		"emp_timer": emp_timer,
	}


func serialize_state() -> Dictionary:
	return {
		"weather_seed": weather_seed,
		"route_id": route_id,
		"station_energy": station_energy,
		"station_level": station_level,
		"phase_id": phase_id,
		"phase_label": phase_label,
		"active_event": active_event,
		"active_event_label": active_event_label,
		"event_time_left": event_time_left,
		"next_event_in": next_event_in,
		"event_cycle": event_cycle,
		"events_triggered": events_triggered,
		"emp_timer": emp_timer,
		"emp_slow_mult": emp_slow_mult,
	}


func deserialize_state(raw: Dictionary) -> void:
	if raw.is_empty():
		return
	weather_seed = int(raw.get("weather_seed", 0))
	var r_id := str(raw.get("route_id", "balanced"))
	if routes.has(r_id):
		route_id = r_id
	station_energy = maxi(0, int(raw.get("station_energy", 0)))
	var up := get_station_upgrade_cfg()
	station_level = maxi(1, int(raw.get("station_level", int(up.get("level", 1)))))
	phase_id = str(raw.get("phase_id", "early"))
	phase_label = str(raw.get("phase_label", str(get_phase_cfg().get("label", "前期·外环"))))
	active_event = str(raw.get("active_event", "calm"))
	active_event_label = str(raw.get("active_event_label", str(get_active_event_cfg().get("label", "星域平静"))))
	event_time_left = maxf(0.0, float(raw.get("event_time_left", 0.0)))
	next_event_in = maxf(0.0, float(raw.get("next_event_in", 8.0)))
	event_cycle = maxi(0, int(raw.get("event_cycle", 0)))
	events_triggered = maxi(0, int(raw.get("events_triggered", 0)))
	emp_timer = maxf(0.0, float(raw.get("emp_timer", 0.0)))
	emp_slow_mult = clampf(float(raw.get("emp_slow_mult", 1.0)), 0.35, 1.0)
