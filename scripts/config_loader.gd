class_name GameConfigLoader
extends RefCounted

# 碎星牵引站 · M2-5 数据驱动配置表加载器
# 读取 res://data/game_config.json（支持外部覆盖路径与热重载），
# 做字段校验与范围钳位后统一下发给 main / TowingSystem / HazardQuotaSystem。
# 改表即生效，无需修改代码。

const DEFAULT_CONFIG_PATH := "res://data/game_config.json"
const OVERRIDE_CONFIG_PATH := "user://game_config_override.json"
const SCHEMA_VERSION := 1

var config: Dictionary = {}
var source_path: String = "builtin_defaults"
var last_errors: Array = []


func _init() -> void:
	config = build_defaults()


static func build_defaults() -> Dictionary:
	return {
		"schema_version": SCHEMA_VERSION,
		"round": {
			"quota_goal": 5,
			"default_round_time": 90.0,
			"pod_count": 5,
			"rock_count": 7,
			"pod_radius": 26.0,
			"station_pos": [1088.0, 152.0],
			"station_deliver_radius": 70.0,
			"station_rock_keepout": 112.0,
			"station_tractor_extra_radius": 58.0,
			"station_tractor_strength": 300.0,
		},
		"tug": {
			"accel": 1250.0,
			"drag": 2.6,
			"max_speed": 340.0,
			"radius": 24.0,
			"spawn_pos": [240.0, 480.0],
		},
		"towing": {
			"max_tow": 2,
			"cable_speed": 1150.0,
			"cable_max_len": 420.0,
			"cable_hit_radius": 36.0,
			"cable_start_offset": 32.0,
			"rope_min": 76.0,
			"rope_max": 190.0,
			"rope_reel_speed": 320.0,
			"rope_adjust_speed": 180.0,
			"secondary_rope_scale": 0.72,
			"load_accel_factor": 0.16,
			"load_speed_factor": 0.07,
			"overload_tension_threshold": 0.92,
			"overload_rel_speed_threshold": 155.0,
			"overload_snap_time": 2.6,
		},
		"hazards": {
			"hull_max": 100.0,
			"invuln_duration": 1.1,
			"urgent_threshold": 15.0,
			"base_delivery_score": 100,
			"streak_bonus_score": 25,
			"streak_window": 6.0,
			"rock_tiers": {
				"small": {
					"label": "轻型碎石",
					"weight": 0.24,
					"scale_min": 0.40,
					"scale_max": 0.48,
					"speed_min": 28.0,
					"speed_max": 46.0,
					"damage": 12.0,
					"mass": 0.7,
					"sprite_indices": [0, 1, 2],
					"emp_slow_sec": 0.0,
					"emp_slow_mult": 1.0,
				},
				"medium": {
					"label": "中型陨岩",
					"weight": 0.34,
					"scale_min": 0.50,
					"scale_max": 0.60,
					"speed_min": 18.0,
					"speed_max": 34.0,
					"damage": 20.0,
					"mass": 1.0,
					"sprite_indices": [2, 3, 4],
					"emp_slow_sec": 0.0,
					"emp_slow_mult": 1.0,
				},
				"large": {
					"label": "巨型陨岩",
					"weight": 0.16,
					"scale_min": 0.62,
					"scale_max": 0.72,
					"speed_min": 10.0,
					"speed_max": 22.0,
					"damage": 28.0,
					"mass": 1.6,
					"sprite_indices": [4, 5],
					"emp_slow_sec": 0.0,
					"emp_slow_mult": 1.0,
				},
				"ion": {
					"label": "紫晶离子星",
					"weight": 0.15,
					"scale_min": 0.48,
					"scale_max": 0.56,
					"speed_min": 44.0,
					"speed_max": 62.0,
					"damage": 16.0,
					"mass": 0.85,
					"sprite_indices": [6],
					"emp_slow_sec": 1.5,
					"emp_slow_mult": 0.72,
				},
				"magma": {
					"label": "重铁磁星",
					"weight": 0.11,
					"scale_min": 0.56,
					"scale_max": 0.66,
					"speed_min": 14.0,
					"speed_max": 26.0,
					"damage": 30.0,
					"mass": 1.9,
					"sprite_indices": [7],
					"emp_slow_sec": 0.0,
					"emp_slow_mult": 1.0,
				},
			},
		},
		"pod_types": [
			{
				"id": "standard",
				"label": "标准货舱",
				"weight": 0.30,
				"sprite_indices": [0, 1],
				"mass": 1.0,
				"score_mult": 1.0,
				"radius": 26.0,
				"speed_min": 18.0,
				"speed_max": 44.0,
				"repair_hull": 0.0,
				"bonus_time": 0.0,
				"station_energy": 1,
			},
			{
				"id": "crate",
				"label": "轻型补给箱",
				"weight": 0.22,
				"sprite_indices": [2, 3],
				"mass": 0.85,
				"score_mult": 1.0,
				"radius": 25.0,
				"speed_min": 22.0,
				"speed_max": 48.0,
				"repair_hull": 0.0,
				"bonus_time": 0.0,
				"station_energy": 1,
			},
			{
				"id": "core",
				"label": "金核反应舱",
				"weight": 0.18,
				"sprite_indices": [4],
				"mass": 1.35,
				"score_mult": 1.8,
				"radius": 27.0,
				"speed_min": 12.0,
				"speed_max": 30.0,
				"repair_hull": 0.0,
				"bonus_time": 0.0,
				"station_energy": 2,
			},
			{
				"id": "repair",
				"label": "船体维修舱",
				"weight": 0.16,
				"sprite_indices": [5],
				"mass": 0.90,
				"score_mult": 0.85,
				"radius": 25.0,
				"speed_min": 20.0,
				"speed_max": 42.0,
				"repair_hull": 16.0,
				"bonus_time": 0.0,
				"station_energy": 1,
			},
			{
				"id": "chrono",
				"label": "时序信标舱",
				"weight": 0.14,
				"sprite_indices": [6],
				"mass": 0.95,
				"score_mult": 1.15,
				"radius": 26.0,
				"speed_min": 18.0,
				"speed_max": 38.0,
				"repair_hull": 0.0,
				"bonus_time": 6.0,
				"station_energy": 1,
			},
		],
		"station_upgrades": [
			{"level": 1, "name": "基础阵列", "energy_req": 0, "tractor_radius_bonus": 0.0, "tractor_strength_bonus": 0.0, "streak_window_bonus": 0.0, "score_mult": 1.0, "delivery_repair": 0.0, "overload_resilience": 1.0},
			{"level": 2, "name": "增压阵列", "energy_req": 2, "tractor_radius_bonus": 26.0, "tractor_strength_bonus": 95.0, "streak_window_bonus": 1.2, "score_mult": 1.10, "delivery_repair": 0.0, "overload_resilience": 1.12},
			{"level": 3, "name": "超导核心", "energy_req": 4, "tractor_radius_bonus": 54.0, "tractor_strength_bonus": 190.0, "streak_window_bonus": 2.4, "score_mult": 1.20, "delivery_repair": 4.0, "overload_resilience": 1.25},
		],
		"routes": {
			"balanced": {"label": "均衡航道", "short": "均衡", "tug_accel_mult": 1.0, "tug_speed_mult": 1.0, "cable_speed_mult": 1.0, "load_penalty_mult": 1.0, "overload_resilience": 1.0, "damage_taken_mult": 1.0, "score_mult": 1.0, "repair_bonus": 0.0},
			"swift": {"label": "疾航快运", "short": "疾航", "tug_accel_mult": 1.16, "tug_speed_mult": 1.12, "cable_speed_mult": 1.15, "load_penalty_mult": 1.15, "overload_resilience": 0.90, "damage_taken_mult": 1.15, "score_mult": 1.05, "repair_bonus": 0.0},
			"heavy": {"label": "重载双拖", "short": "重载", "tug_accel_mult": 0.96, "tug_speed_mult": 0.92, "cable_speed_mult": 0.95, "load_penalty_mult": 0.65, "overload_resilience": 1.35, "damage_taken_mult": 0.82, "score_mult": 1.08, "repair_bonus": 4.0},
		},
		"space_events": {
			"first_event_delay": 8.0,
			"period_sec": 16.0,
			"duration_sec": 7.5,
			"types": {
				"tractor_surge": {"label": "引力潮汐", "tractor_radius_delta": 36.0, "tractor_strength_delta": 180.0, "rock_speed_mult": 1.0, "overload_rate_mult": 0.90, "score_mult": 1.0, "streak_window_bonus": 0.0, "wind_force": [0.0, 0.0]},
				"ion_storm": {"label": "离子磁暴", "tractor_radius_delta": -12.0, "tractor_strength_delta": -100.0, "rock_speed_mult": 1.16, "overload_rate_mult": 1.22, "score_mult": 1.12, "streak_window_bonus": 0.0, "wind_force": [0.0, 0.0]},
				"solar_wind": {"label": "太阳风流", "tractor_radius_delta": 0.0, "tractor_strength_delta": 20.0, "rock_speed_mult": 1.06, "overload_rate_mult": 1.05, "score_mult": 1.05, "streak_window_bonus": 0.5, "wind_force": [62.0, -34.0]},
				"salvage_rush": {"label": "共振窗口", "tractor_radius_delta": 18.0, "tractor_strength_delta": 60.0, "rock_speed_mult": 1.02, "overload_rate_mult": 0.95, "score_mult": 1.35, "streak_window_bonus": 2.0, "wind_force": [0.0, 0.0]},
			},
		},
		"progression_phases": [
			{"id": "early", "label": "前期·外环", "min_progress": 0.0, "rock_speed_mult": 0.95, "damage_mult": 0.92, "event_period_mult": 1.15, "event_weights": {"tractor_surge": 0.45, "salvage_rush": 0.35, "solar_wind": 0.20, "ion_storm": 0.0}, "pod_weight_mults": {"standard": 1.20, "crate": 1.15, "core": 0.75, "repair": 1.00, "chrono": 0.85}},
			{"id": "mid", "label": "中期·增密", "min_progress": 0.34, "rock_speed_mult": 1.08, "damage_mult": 1.00, "event_period_mult": 1.00, "event_weights": {"tractor_surge": 0.28, "salvage_rush": 0.27, "solar_wind": 0.25, "ion_storm": 0.20}, "pod_weight_mults": {"standard": 1.00, "crate": 1.00, "core": 1.15, "repair": 1.05, "chrono": 1.10}},
			{"id": "late", "label": "后期·冲刺", "min_progress": 0.67, "rock_speed_mult": 1.20, "damage_mult": 1.08, "event_period_mult": 0.88, "event_weights": {"tractor_surge": 0.24, "salvage_rush": 0.30, "solar_wind": 0.22, "ion_storm": 0.24}, "pod_weight_mults": {"standard": 0.85, "crate": 0.85, "core": 1.45, "repair": 1.15, "chrono": 1.25}},
		],
		"autosave": {
			"interval_sec": 15.0,
			"on_delivery": true,
			"on_pause": true,
		},
	}


func load_default_with_override(primary_path: String = DEFAULT_CONFIG_PATH, override_path: String = OVERRIDE_CONFIG_PATH) -> Dictionary:
	var res := load_from_file(primary_path)
	if override_path != "" and FileAccess.file_exists(override_path):
		var ov_res := load_from_file(override_path, true)
		if ov_res.ok:
			return ov_res
	return res


func load_from_file(path: String, merge_into_current: bool = false) -> Dictionary:
	last_errors.clear()
	if not FileAccess.file_exists(path):
		last_errors.append("file_not_found: %s" % path)
		if not merge_into_current:
			config = build_defaults()
			source_path = "builtin_defaults"
		return {"ok": false, "error": "file_not_found", "path": path, "config": config}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		last_errors.append("io_open_failed: %s" % path)
		if not merge_into_current:
			config = build_defaults()
			source_path = "builtin_defaults"
		return {"ok": false, "error": "io_open_failed", "path": path, "config": config}
	var raw := f.get_as_text()
	f.close()
	var res := load_from_json_string(raw, path, merge_into_current)
	return res


func load_from_json_string(raw: String, origin: String = "memory", merge_into_current: bool = false) -> Dictionary:
	last_errors.clear()
	var json := JSON.new()
	if json.parse(raw) != OK or not (json.data is Dictionary):
		last_errors.append("invalid_json")
		if not merge_into_current:
			config = build_defaults()
			source_path = "builtin_defaults"
		return {"ok": false, "error": "invalid_json", "config": config}

	var data: Dictionary = json.data
	if data.has("schema_version"):
		var sv := int(data.schema_version)
		if sv <= 0 or sv > SCHEMA_VERSION:
			last_errors.append("unsupported_schema_version:%d" % sv)
			if not merge_into_current:
				config = build_defaults()
				source_path = "builtin_defaults"
			return {"ok": false, "error": "unsupported_schema_version", "version": sv, "config": config}

	var base: Dictionary = config.duplicate(true) if merge_into_current else build_defaults()
	config = _merge_and_sanitize(base, data)
	source_path = origin
	return {"ok": true, "source": source_path, "warnings": last_errors.duplicate(), "config": config}


func _merge_and_sanitize(base: Dictionary, incoming: Dictionary) -> Dictionary:
	var out: Dictionary = base.duplicate(true)
	if incoming.has("schema_version"):
		out["schema_version"] = int(incoming["schema_version"])

	if incoming.has("round") and incoming["round"] is Dictionary:
		var r: Dictionary = out["round"]
		var ir: Dictionary = incoming["round"]
		r["quota_goal"] = clampi(int(ir.get("quota_goal", r["quota_goal"])), 1, 20)
		r["default_round_time"] = clampf(float(ir.get("default_round_time", r["default_round_time"])), 5.0, 600.0)
		r["pod_count"] = clampi(int(ir.get("pod_count", r["pod_count"])), 1, 20)
		r["rock_count"] = clampi(int(ir.get("rock_count", r["rock_count"])), 0, 25)
		r["pod_radius"] = clampf(float(ir.get("pod_radius", r["pod_radius"])), 12.0, 60.0)
		r["station_pos"] = _vec2_pair(ir.get("station_pos", r["station_pos"]), r["station_pos"])
		r["station_deliver_radius"] = clampf(float(ir.get("station_deliver_radius", r["station_deliver_radius"])), 30.0, 180.0)
		r["station_rock_keepout"] = clampf(float(ir.get("station_rock_keepout", r["station_rock_keepout"])), 40.0, 260.0)
		r["station_tractor_extra_radius"] = clampf(float(ir.get("station_tractor_extra_radius", r["station_tractor_extra_radius"])), 0.0, 200.0)
		r["station_tractor_strength"] = clampf(float(ir.get("station_tractor_strength", r["station_tractor_strength"])), 0.0, 1000.0)

	if incoming.has("tug") and incoming["tug"] is Dictionary:
		var t: Dictionary = out["tug"]
		var it: Dictionary = incoming["tug"]
		t["accel"] = clampf(float(it.get("accel", t["accel"])), 200.0, 4000.0)
		t["drag"] = clampf(float(it.get("drag", t["drag"])), 0.2, 12.0)
		t["max_speed"] = clampf(float(it.get("max_speed", t["max_speed"])), 80.0, 900.0)
		t["radius"] = clampf(float(it.get("radius", t["radius"])), 12.0, 50.0)
		t["spawn_pos"] = _vec2_pair(it.get("spawn_pos", t["spawn_pos"]), t["spawn_pos"])

	if incoming.has("towing") and incoming["towing"] is Dictionary:
		var tw: Dictionary = out["towing"]
		var itw: Dictionary = incoming["towing"]
		tw["max_tow"] = clampi(int(itw.get("max_tow", tw["max_tow"])), 1, 6)
		tw["cable_speed"] = clampf(float(itw.get("cable_speed", tw["cable_speed"])), 200.0, 3000.0)
		tw["cable_max_len"] = clampf(float(itw.get("cable_max_len", tw["cable_max_len"])), 100.0, 900.0)
		tw["cable_hit_radius"] = clampf(float(itw.get("cable_hit_radius", tw["cable_hit_radius"])), 12.0, 90.0)
		tw["cable_start_offset"] = clampf(float(itw.get("cable_start_offset", tw["cable_start_offset"])), 8.0, 80.0)
		tw["rope_min"] = clampf(float(itw.get("rope_min", tw["rope_min"])), 36.0, 200.0)
		tw["rope_max"] = clampf(float(itw.get("rope_max", tw["rope_max"])), tw["rope_min"] + 10.0, 420.0)
		tw["rope_reel_speed"] = clampf(float(itw.get("rope_reel_speed", tw["rope_reel_speed"])), 40.0, 1200.0)
		tw["rope_adjust_speed"] = clampf(float(itw.get("rope_adjust_speed", tw["rope_adjust_speed"])), 40.0, 800.0)
		tw["secondary_rope_scale"] = clampf(float(itw.get("secondary_rope_scale", tw["secondary_rope_scale"])), 0.35, 1.2)
		tw["load_accel_factor"] = clampf(float(itw.get("load_accel_factor", tw["load_accel_factor"])), 0.0, 1.0)
		tw["load_speed_factor"] = clampf(float(itw.get("load_speed_factor", tw["load_speed_factor"])), 0.0, 0.4)
		tw["overload_tension_threshold"] = clampf(float(itw.get("overload_tension_threshold", tw["overload_tension_threshold"])), 0.5, 1.0)
		tw["overload_rel_speed_threshold"] = clampf(float(itw.get("overload_rel_speed_threshold", tw["overload_rel_speed_threshold"])), 40.0, 600.0)
		tw["overload_snap_time"] = clampf(float(itw.get("overload_snap_time", tw["overload_snap_time"])), 0.3, 15.0)

	if incoming.has("hazards") and incoming["hazards"] is Dictionary:
		var hz: Dictionary = out["hazards"]
		var ihz: Dictionary = incoming["hazards"]
		hz["hull_max"] = clampf(float(ihz.get("hull_max", hz["hull_max"])), 20.0, 500.0)
		hz["invuln_duration"] = clampf(float(ihz.get("invuln_duration", hz["invuln_duration"])), 0.1, 5.0)
		hz["urgent_threshold"] = clampf(float(ihz.get("urgent_threshold", hz["urgent_threshold"])), 3.0, 60.0)
		hz["base_delivery_score"] = clampi(int(ihz.get("base_delivery_score", hz["base_delivery_score"])), 10, 5000)
		hz["streak_bonus_score"] = clampi(int(ihz.get("streak_bonus_score", hz["streak_bonus_score"])), 0, 2000)
		hz["streak_window"] = clampf(float(ihz.get("streak_window", hz["streak_window"])), 1.0, 30.0)
		if ihz.has("rock_tiers") and ihz["rock_tiers"] is Dictionary:
			var tiers: Dictionary = hz["rock_tiers"]
			for tier_name in ihz["rock_tiers"].keys():
				var raw_tier = ihz["rock_tiers"][tier_name]
				if not (raw_tier is Dictionary):
					continue
				var def_tier: Dictionary = tiers.get(tier_name, tiers["medium"]).duplicate(true)
				var smin := clampf(float(raw_tier.get("scale_min", def_tier["scale_min"])), 0.2, 1.5)
				var smax := clampf(float(raw_tier.get("scale_max", def_tier["scale_max"])), smin, 1.8)
				var vmin := clampf(float(raw_tier.get("speed_min", def_tier["speed_min"])), 0.0, 200.0)
				var vmax := clampf(float(raw_tier.get("speed_max", def_tier["speed_max"])), vmin, 260.0)
				var r_indices: Array = []
				var raw_r_indices = raw_tier.get("sprite_indices", def_tier.get("sprite_indices", [0]))
				if raw_r_indices is Array:
					for ridx in raw_r_indices:
						r_indices.append(maxi(0, int(ridx)))
				if r_indices.is_empty():
					r_indices = [0]
				tiers[str(tier_name)] = {
					"label": str(raw_tier.get("label", def_tier.get("label", str(tier_name)))),
					"weight": maxf(0.01, float(raw_tier.get("weight", def_tier.get("weight", 0.3)))),
					"scale_min": smin,
					"scale_max": smax,
					"speed_min": vmin,
					"speed_max": vmax,
					"damage": clampf(float(raw_tier.get("damage", def_tier["damage"])), 1.0, 200.0),
					"mass": clampf(float(raw_tier.get("mass", def_tier["mass"])), 0.2, 10.0),
					"sprite_indices": r_indices,
					"emp_slow_sec": clampf(float(raw_tier.get("emp_slow_sec", def_tier.get("emp_slow_sec", 0.0))), 0.0, 8.0),
					"emp_slow_mult": clampf(float(raw_tier.get("emp_slow_mult", def_tier.get("emp_slow_mult", 1.0))), 0.35, 1.0),
				}

	if incoming.has("pod_types") and incoming["pod_types"] is Array and not incoming["pod_types"].is_empty():
		var cleaned_pods: Array = []
		for entry in incoming["pod_types"]:
			if not (entry is Dictionary):
				continue
			var s_indices: Array = []
			var raw_indices = entry.get("sprite_indices", [0])
			if raw_indices is Array:
				for idx in raw_indices:
					s_indices.append(maxi(0, int(idx)))
			if s_indices.is_empty():
				s_indices = [0]
			var vmin := clampf(float(entry.get("speed_min", 18.0)), 0.0, 180.0)
			var vmax := clampf(float(entry.get("speed_max", 46.0)), vmin, 220.0)
			cleaned_pods.append({
				"id": str(entry.get("id", "standard")),
				"label": str(entry.get("label", "货舱")),
				"weight": maxf(0.01, float(entry.get("weight", 1.0))),
				"sprite_indices": s_indices,
				"mass": clampf(float(entry.get("mass", 1.0)), 0.3, 4.0),
				"score_mult": clampf(float(entry.get("score_mult", 1.0)), 0.25, 5.0),
				"radius": clampf(float(entry.get("radius", 26.0)), 14.0, 48.0),
				"speed_min": vmin,
				"speed_max": vmax,
				"repair_hull": clampf(float(entry.get("repair_hull", 0.0)), 0.0, 100.0),
				"bonus_time": clampf(float(entry.get("bonus_time", 0.0)), 0.0, 45.0),
				"station_energy": clampi(int(entry.get("station_energy", 1)), 1, 5),
			})
		if not cleaned_pods.is_empty():
			out["pod_types"] = cleaned_pods

	if incoming.has("station_upgrades") and incoming["station_upgrades"] is Array and not incoming["station_upgrades"].is_empty():
		var cleaned_ups: Array = []
		for up in incoming["station_upgrades"]:
			if not (up is Dictionary):
				continue
			cleaned_ups.append({
				"level": clampi(int(up.get("level", cleaned_ups.size() + 1)), 1, 10),
				"name": str(up.get("name", "阵列")),
				"energy_req": clampi(int(up.get("energy_req", 0)), 0, 50),
				"tractor_radius_bonus": clampf(float(up.get("tractor_radius_bonus", 0.0)), 0.0, 200.0),
				"tractor_strength_bonus": clampf(float(up.get("tractor_strength_bonus", 0.0)), 0.0, 600.0),
				"streak_window_bonus": clampf(float(up.get("streak_window_bonus", 0.0)), 0.0, 15.0),
				"score_mult": clampf(float(up.get("score_mult", 1.0)), 0.5, 3.0),
				"delivery_repair": clampf(float(up.get("delivery_repair", 0.0)), 0.0, 50.0),
				"overload_resilience": clampf(float(up.get("overload_resilience", 1.0)), 0.5, 3.0),
			})
		if not cleaned_ups.is_empty():
			out["station_upgrades"] = cleaned_ups

	if incoming.has("routes") and incoming["routes"] is Dictionary and not incoming["routes"].is_empty():
		var cleaned_routes: Dictionary = out["routes"].duplicate(true)
		for rkey in incoming["routes"].keys():
			var rraw = incoming["routes"][rkey]
			if not (rraw is Dictionary):
				continue
			var rdef: Dictionary = cleaned_routes.get(rkey, cleaned_routes["balanced"]).duplicate(true)
			cleaned_routes[str(rkey)] = {
				"label": str(rraw.get("label", rdef.get("label", str(rkey)))),
				"short": str(rraw.get("short", rdef.get("short", str(rkey)))),
				"tug_accel_mult": clampf(float(rraw.get("tug_accel_mult", rdef["tug_accel_mult"])), 0.5, 2.0),
				"tug_speed_mult": clampf(float(rraw.get("tug_speed_mult", rdef["tug_speed_mult"])), 0.5, 2.0),
				"cable_speed_mult": clampf(float(rraw.get("cable_speed_mult", rdef["cable_speed_mult"])), 0.5, 2.0),
				"load_penalty_mult": clampf(float(rraw.get("load_penalty_mult", rdef["load_penalty_mult"])), 0.2, 2.0),
				"overload_resilience": clampf(float(rraw.get("overload_resilience", rdef["overload_resilience"])), 0.5, 2.5),
				"damage_taken_mult": clampf(float(rraw.get("damage_taken_mult", rdef["damage_taken_mult"])), 0.4, 2.0),
				"score_mult": clampf(float(rraw.get("score_mult", rdef["score_mult"])), 0.5, 2.5),
				"repair_bonus": clampf(float(rraw.get("repair_bonus", rdef["repair_bonus"])), 0.0, 30.0),
			}
		out["routes"] = cleaned_routes

	if incoming.has("space_events") and incoming["space_events"] is Dictionary:
		var se: Dictionary = out["space_events"]
		var ise: Dictionary = incoming["space_events"]
		se["first_event_delay"] = clampf(float(ise.get("first_event_delay", se["first_event_delay"])), 2.0, 60.0)
		se["period_sec"] = clampf(float(ise.get("period_sec", se["period_sec"])), 6.0, 90.0)
		se["duration_sec"] = clampf(float(ise.get("duration_sec", se["duration_sec"])), 2.5, se["period_sec"] - 1.0)
		if ise.has("types") and ise["types"] is Dictionary:
			var etypes: Dictionary = se["types"]
			for ek in ise["types"].keys():
				var eraw = ise["types"][ek]
				if not (eraw is Dictionary):
					continue
				var edef: Dictionary = etypes.get(ek, {"label": str(ek), "tractor_radius_delta": 0.0, "tractor_strength_delta": 0.0, "rock_speed_mult": 1.0, "overload_rate_mult": 1.0, "score_mult": 1.0, "streak_window_bonus": 0.0, "wind_force": [0.0, 0.0]})
				etypes[str(ek)] = {
					"label": str(eraw.get("label", edef["label"])),
					"tractor_radius_delta": clampf(float(eraw.get("tractor_radius_delta", edef["tractor_radius_delta"])), -80.0, 150.0),
					"tractor_strength_delta": clampf(float(eraw.get("tractor_strength_delta", edef["tractor_strength_delta"])), -250.0, 450.0),
					"rock_speed_mult": clampf(float(eraw.get("rock_speed_mult", edef["rock_speed_mult"])), 0.5, 2.0),
					"overload_rate_mult": clampf(float(eraw.get("overload_rate_mult", edef["overload_rate_mult"])), 0.5, 2.0),
					"score_mult": clampf(float(eraw.get("score_mult", edef["score_mult"])), 0.5, 3.0),
					"streak_window_bonus": clampf(float(eraw.get("streak_window_bonus", edef["streak_window_bonus"])), 0.0, 10.0),
					"wind_force": _vec2_pair(eraw.get("wind_force", edef["wind_force"]), edef["wind_force"]),
				}

	if incoming.has("progression_phases") and incoming["progression_phases"] is Array and not incoming["progression_phases"].is_empty():
		var cleaned_ph: Array = []
		for ph in incoming["progression_phases"]:
			if not (ph is Dictionary):
				continue
			var ew: Dictionary = {}
			if ph.get("event_weights") is Dictionary:
				for k in ph["event_weights"].keys():
					ew[str(k)] = maxf(0.0, float(ph["event_weights"][k]))
			var pw: Dictionary = {}
			if ph.get("pod_weight_mults") is Dictionary:
				for k in ph["pod_weight_mults"].keys():
					pw[str(k)] = clampf(float(ph["pod_weight_mults"][k]), 0.1, 4.0)
			cleaned_ph.append({
				"id": str(ph.get("id", "phase_%d" % cleaned_ph.size())),
				"label": str(ph.get("label", "阶段")),
				"min_progress": clampf(float(ph.get("min_progress", 0.0)), 0.0, 1.0),
				"rock_speed_mult": clampf(float(ph.get("rock_speed_mult", 1.0)), 0.5, 2.0),
				"damage_mult": clampf(float(ph.get("damage_mult", 1.0)), 0.4, 2.0),
				"event_period_mult": clampf(float(ph.get("event_period_mult", 1.0)), 0.5, 2.0),
				"event_weights": ew,
				"pod_weight_mults": pw,
			})
		if not cleaned_ph.is_empty():
			out["progression_phases"] = cleaned_ph

	if incoming.has("autosave") and incoming["autosave"] is Dictionary:
		var av: Dictionary = out["autosave"]
		var iav: Dictionary = incoming["autosave"]
		av["interval_sec"] = clampf(float(iav.get("interval_sec", av["interval_sec"])), 3.0, 120.0)
		av["on_delivery"] = bool(iav.get("on_delivery", av["on_delivery"]))
		av["on_pause"] = bool(iav.get("on_pause", av["on_pause"]))

	return out


func _vec2_pair(val, fallback: Array) -> Array:
	if val is Array and val.size() >= 2:
		return [float(val[0]), float(val[1])]
	return fallback.duplicate()


func get_vec2(section: String, key: String, fallback: Vector2) -> Vector2:
	if config.has(section) and config[section] is Dictionary:
		var arr = config[section].get(key, null)
		if arr is Array and arr.size() >= 2:
			return Vector2(float(arr[0]), float(arr[1]))
	return fallback


func pick_pod_type(rng: RandomNumberGenerator, weight_mults: Dictionary = {}) -> Dictionary:
	var list: Array = config.get("pod_types", [])
	if list.is_empty():
		return {
			"id": "standard",
			"label": "标准货舱",
			"sprite_indices": [0, 1],
			"mass": 1.0,
			"score_mult": 1.0,
			"radius": 26.0,
			"speed_min": 18.0,
			"speed_max": 46.0,
			"repair_hull": 0.0,
			"bonus_time": 0.0,
			"station_energy": 1,
		}
	var total_w := 0.0
	for item in list:
		var pid := str(item.get("id", "standard"))
		var w_mult := maxf(0.1, float(weight_mults.get(pid, 1.0)))
		total_w += maxf(0.01, float(item.get("weight", 1.0)) * w_mult)
	var roll := rng.randf() * total_w
	var accum := 0.0
	for item in list:
		var pid := str(item.get("id", "standard"))
		var w_mult := maxf(0.1, float(weight_mults.get(pid, 1.0)))
		accum += maxf(0.01, float(item.get("weight", 1.0)) * w_mult)
		if roll <= accum:
			return item
	return list[list.size() - 1]


func apply_to_towing(towing) -> void:
	var tw: Dictionary = config.get("towing", {})
	var r: Dictionary = config.get("round", {})
	towing.max_tow = int(tw.get("max_tow", towing.max_tow))
	towing.cable_speed = float(tw.get("cable_speed", towing.cable_speed))
	towing.cable_max_len = float(tw.get("cable_max_len", towing.cable_max_len))
	towing.cable_hit_radius = float(tw.get("cable_hit_radius", towing.cable_hit_radius))
	towing.cable_start_offset = float(tw.get("cable_start_offset", towing.cable_start_offset))
	towing.rope_min = float(tw.get("rope_min", towing.rope_min))
	towing.rope_max = float(tw.get("rope_max", towing.rope_max))
	towing.rope_reel_speed = float(tw.get("rope_reel_speed", towing.rope_reel_speed))
	towing.rope_adjust_speed = float(tw.get("rope_adjust_speed", towing.rope_adjust_speed))
	towing.secondary_rope_scale = float(tw.get("secondary_rope_scale", towing.secondary_rope_scale))
	towing.load_accel_factor = float(tw.get("load_accel_factor", towing.load_accel_factor))
	towing.load_speed_factor = float(tw.get("load_speed_factor", towing.load_speed_factor))
	towing.overload_tension_threshold = float(tw.get("overload_tension_threshold", towing.overload_tension_threshold))
	towing.overload_rel_speed_threshold = float(tw.get("overload_rel_speed_threshold", towing.overload_rel_speed_threshold))
	towing.overload_snap_time = float(tw.get("overload_snap_time", towing.overload_snap_time))
	towing.pod_radius = float(r.get("pod_radius", towing.pod_radius))


func apply_to_hazards(hazards) -> void:
	var hz: Dictionary = config.get("hazards", {})
	var r: Dictionary = config.get("round", {})
	hazards.quota_goal = int(r.get("quota_goal", hazards.quota_goal))
	hazards.round_length = float(r.get("default_round_time", hazards.round_length))
	hazards.hull_max = float(hz.get("hull_max", hazards.hull_max))
	hazards.invuln_duration = float(hz.get("invuln_duration", hazards.invuln_duration))
	hazards.urgent_threshold = float(hz.get("urgent_threshold", hazards.urgent_threshold))
	hazards.base_delivery_score = int(hz.get("base_delivery_score", hazards.base_delivery_score))
	hazards.streak_bonus_score = int(hz.get("streak_bonus_score", hazards.streak_bonus_score))
	hazards.streak_window = float(hz.get("streak_window", hazards.streak_window))
	if hz.has("rock_tiers") and hz["rock_tiers"] is Dictionary:
		hazards.set_rock_tiers(hz["rock_tiers"])


func apply_to_director(director) -> void:
	director.apply_config(config)
