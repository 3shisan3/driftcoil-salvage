extends SceneTree

# M2-5 单元测试：scripts/config_loader.gd + data/game_config.json
# 运行方式：godot --headless --path . -s res://scripts/test_config_loader.gd

const ConfigLoaderScript = preload("res://scripts/config_loader.gd")
const TowingScript = preload("res://scripts/towing.gd")
const HazardQuotaScript = preload("res://scripts/hazards_quota.gd")

const TEST_CFG_PATH := "user://test_driftcoil_config_m2_5.json"

var passed: int = 0
var failed: int = 0


func _assert(cond: bool, name: String, detail: String = "") -> void:
	if cond:
		passed += 1
		print("[PASS] %s" % name)
	else:
		failed += 1
		push_error("[FAIL] %s %s" % [name, detail])
		print("[FAIL] %s %s" % [name, detail])


func _initialize() -> void:
	_test_loads_project_config_table()
	_test_modifying_table_changes_systems_without_code_change()
	_test_validation_clamping_and_fallback()

	if FileAccess.file_exists(TEST_CFG_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_CFG_PATH))

	print("TEST_CONFIG_LOADER_SUMMARY passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_loads_project_config_table() -> void:
	var loader := ConfigLoaderScript.new()
	var res := loader.load_from_file(ConfigLoaderScript.DEFAULT_CONFIG_PATH)
	_assert(res.ok, "loads_res_data_game_config_json", "err=%s" % str(res.get("error", "")))
	_assert(loader.source_path == ConfigLoaderScript.DEFAULT_CONFIG_PATH, "records_config_source_path")
	_assert(int(loader.config.round.quota_goal) == 5, "default_table_quota_goal_is_5")
	_assert(int(loader.config.towing.max_tow) == 2, "default_table_max_tow_is_2")
	_assert(loader.config.pod_types.size() >= 2, "default_table_has_pod_types")
	_assert(loader.config.hazards.rock_tiers.has("small") and loader.config.hazards.rock_tiers.has("large"), "default_table_has_rock_tiers")


func _test_modifying_table_changes_systems_without_code_change() -> void:
	# 写一份改动过的外部 JSON 配置表，验证无需改代码即直接改变物理/配额/碎星/得分行为
	var custom_table := {
		"schema_version": 1,
		"round": {
			"quota_goal": 8,
			"default_round_time": 120.0,
			"pod_count": 7,
			"rock_count": 9,
			"station_deliver_radius": 95.0,
		},
		"tug": {
			"max_speed": 460.0,
			"accel": 1600.0,
		},
		"towing": {
			"max_tow": 4,
			"cable_max_len": 600.0,
			"rope_min": 60.0,
			"rope_max": 240.0,
		},
		"hazards": {
			"hull_max": 150.0,
			"base_delivery_score": 250,
			"streak_bonus_score": 50,
			"rock_tiers": {
				"large": {
					"weight": 0.5,
					"scale_min": 0.70,
					"scale_max": 0.75,
					"speed_min": 12.0,
					"speed_max": 18.0,
					"damage": 45.0,
					"mass": 2.2,
				},
			},
		},
		"pod_types": [
			{
				"id": "rare_core",
				"label": "高价值核心",
				"weight": 1.0,
				"sprite_indices": [1],
				"mass": 1.4,
				"score_mult": 2.0,
				"radius": 28.0,
				"speed_min": 15.0,
				"speed_max": 25.0,
			},
		],
	}
	var f := FileAccess.open(TEST_CFG_PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(custom_table))
	f.close()

	var loader := ConfigLoaderScript.new()
	var res := loader.load_from_file(TEST_CFG_PATH)
	_assert(res.ok, "loads_custom_table_from_disk")

	var tow := TowingScript.new()
	var hq := HazardQuotaScript.new()
	loader.apply_to_towing(tow)
	loader.apply_to_hazards(hq)
	hq.reset()

	_assert(tow.max_tow == 4 and is_equal_approx(tow.cable_max_len, 600.0), "table_drives_towing_params")
	_assert(is_equal_approx(tow.rope_min, 60.0) and is_equal_approx(tow.rope_max, 240.0), "table_drives_rope_bounds")
	_assert(hq.quota_goal == 8 and is_equal_approx(hq.round_length, 120.0), "table_drives_quota_and_round_time")
	_assert(is_equal_approx(hq.hull_max, 150.0) and is_equal_approx(hq.hull, 150.0), "table_drives_hull_max")

	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var large_spec := hq.make_rock_spec(rng, "large")
	_assert(is_equal_approx(float(large_spec.damage), 45.0) and is_equal_approx(float(large_spec.mass), 2.2), "table_drives_rock_tier_damage_and_mass")

	var pod_type := loader.pick_pod_type(rng)
	_assert(str(pod_type.id) == "rare_core" and is_equal_approx(float(pod_type.score_mult), 2.0), "table_drives_pod_archetype")

	# 验证 score_mult=2.0 与 base_delivery_score=250 联动实际得分 = 500
	tow.towed.append({"pos": Vector2(1088.0, 152.0), "vel": Vector2.ZERO, "score_mult": float(pod_type.score_mult)})
	var deliv := hq.process_deliveries(tow, Vector2(1088.0, 152.0), 95.0)
	_assert(deliv.delivered.size() == 1 and hq.score == 500, "table_score_and_multiplier_apply_in_delivery", "score=%d" % hq.score)


func _test_validation_clamping_and_fallback() -> void:
	var loader := ConfigLoaderScript.new()
	var clamp_res := loader.load_from_json_string('{"schema_version":1,"round":{"quota_goal":999},"towing":{"max_tow":0}}')
	_assert(clamp_res.ok, "clamping_json_loads_safely")
	_assert(int(loader.config.round.quota_goal) == 20 and int(loader.config.towing.max_tow) == 1, "out_of_range_values_clamped")

	var bad_ver := loader.load_from_json_string('{"schema_version":99}')
	_assert(not bad_ver.ok and bad_ver.error == "unsupported_schema_version", "rejects_future_config_schema")
	_assert(int(loader.config.round.quota_goal) == 5, "falls_back_to_defaults_on_bad_schema")

	var bad_json := loader.load_from_json_string('{broken')
	_assert(not bad_json.ok and bad_json.error == "invalid_json", "rejects_invalid_config_json")
