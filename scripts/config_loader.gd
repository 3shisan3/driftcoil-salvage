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
					"weight": 0.30,
					"scale_min": 0.40,
					"scale_max": 0.49,
					"speed_min": 28.0,
					"speed_max": 46.0,
					"damage": 12.0,
					"mass": 0.7,
				},
				"medium": {
					"weight": 0.48,
					"scale_min": 0.50,
					"scale_max": 0.61,
					"speed_min": 18.0,
					"speed_max": 34.0,
					"damage": 20.0,
					"mass": 1.0,
				},
				"large": {
					"weight": 0.22,
					"scale_min": 0.62,
					"scale_max": 0.74,
					"speed_min": 10.0,
					"speed_max": 22.0,
					"damage": 28.0,
					"mass": 1.6,
				},
			},
		},
		"pod_types": [
			{
				"id": "standard",
				"label": "标准货舱",
				"weight": 0.6,
				"sprite_indices": [0, 1],
				"mass": 1.0,
				"score_mult": 1.0,
				"radius": 26.0,
				"speed_min": 18.0,
				"speed_max": 46.0,
			},
			{
				"id": "crate",
				"label": "补给箱",
				"weight": 0.4,
				"sprite_indices": [2, 3],
				"mass": 0.9,
				"score_mult": 1.0,
				"radius": 25.0,
				"speed_min": 22.0,
				"speed_max": 48.0,
			},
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
				tiers[str(tier_name)] = {
					"weight": maxf(0.01, float(raw_tier.get("weight", def_tier.get("weight", 0.3)))),
					"scale_min": smin,
					"scale_max": smax,
					"speed_min": vmin,
					"speed_max": vmax,
					"damage": clampf(float(raw_tier.get("damage", def_tier["damage"])), 1.0, 200.0),
					"mass": clampf(float(raw_tier.get("mass", def_tier["mass"])), 0.2, 10.0),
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
			})
		if not cleaned_pods.is_empty():
			out["pod_types"] = cleaned_pods

	var field: Dictionary = out.get("field", {"upgrade_at":2,"elite_at":4,"reach_step":22,"power_step":90,"period":16,"duration":7,"surge":180,"fog":100,"repair":14})
	if incoming.get("field") is Dictionary:
		for key in field:
			var value = incoming.field.get(key)
			if value is float or value is int:
				field[key] = clampi(int(value), 1, 500)
	out["field"] = field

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


func pick_pod_type(rng: RandomNumberGenerator) -> Dictionary:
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
		}
	var total_w := 0.0
	for item in list:
		total_w += maxf(0.01, float(item.get("weight", 1.0)))
	var roll := rng.randf() * total_w
	var accum := 0.0
	for item in list:
		accum += maxf(0.01, float(item.get("weight", 1.0)))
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
