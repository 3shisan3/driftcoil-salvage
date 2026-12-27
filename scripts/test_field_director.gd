extends SceneTree

# M3-1 单元测试：5类货舱、5类碎星、牵引站3级升级、4种空间事件、3条路线与存档恢复
# 运行方式：godot --headless --path . -s res://scripts/test_field_director.gd

const ConfigLoaderScript = preload("res://scripts/config_loader.gd")
const FieldDirectorScript = preload("res://scripts/field_director.gd")
const TowingScript = preload("res://scripts/towing.gd")
const HazardQuotaScript = preload("res://scripts/hazards_quota.gd")
const SaveManagerScript = preload("res://scripts/save_manager.gd")

const TEST_SAVE_PATH := "user://test_driftcoil_m3_save.json"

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
	_test_m3_content_counts_in_config()
	_test_pod_special_effects_and_station_upgrades()
	_test_rock_variants_and_ion_emp_slow()
	_test_space_events_cycle_and_determinism()
	_test_routes_and_phase_progression()
	_test_m3_save_and_restore_roundtrip()

	if FileAccess.file_exists(TEST_SAVE_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE_PATH))

	print("TEST_FIELD_DIRECTOR_SUMMARY passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_m3_content_counts_in_config() -> void:
	var loader := ConfigLoaderScript.new()
	var res := loader.load_from_file(ConfigLoaderScript.DEFAULT_CONFIG_PATH)
	_assert(res.ok, "m3_config_loads_cleanly")

	var pods: Array = loader.config.get("pod_types", [])
	var rocks: Dictionary = loader.config.get("hazards", {}).get("rock_tiers", {})
	var ups: Array = loader.config.get("station_upgrades", [])
	var routes: Dictionary = loader.config.get("routes", {})
	var events: Dictionary = loader.config.get("space_events", {}).get("types", {})
	var phases: Array = loader.config.get("progression_phases", [])

	_assert(pods.size() >= 5, "m3_has_5_pod_types", "got=%d" % pods.size())
	_assert(rocks.size() >= 5, "m3_has_5_rock_tiers", "got=%d" % rocks.size())
	_assert(ups.size() >= 3, "m3_has_3_station_upgrade_levels", "got=%d" % ups.size())
	_assert(routes.size() >= 3, "m3_has_3_tactical_routes", "got=%d" % routes.size())
	_assert(events.size() >= 4, "m3_has_4_space_event_types", "got=%d" % events.size())
	_assert(phases.size() >= 3, "m3_has_3_progression_phases", "got=%d" % phases.size())


func _test_pod_special_effects_and_station_upgrades() -> void:
	var loader := ConfigLoaderScript.new()
	loader.load_from_file(ConfigLoaderScript.DEFAULT_CONFIG_PATH)
	var dir := FieldDirectorScript.new()
	loader.apply_to_director(dir)
	dir.reset(101, "balanced")

	var hq := HazardQuotaScript.new()
	loader.apply_to_hazards(hq)
	hq.reset(90.0, 5)
	hq.hull = 60.0
	hq.time_left = 40.0

	# 交付金核舱：+2 站能量，直接升至 Lv.2
	var mods_lv1 := dir.get_effective_modifiers(loader.config)
	var core_res := dir.on_pod_delivered({"type_id": "core", "station_energy": 2, "repair_hull": 0.0, "bonus_time": 0.0}, hq)
	_assert(core_res.upgraded and dir.station_level == 2, "core_pod_upgrades_station_to_lv2", "lv=%d" % dir.station_level)
	var mods_lv2 := dir.get_effective_modifiers(loader.config)
	_assert(float(mods_lv2.tractor_extra_radius) > float(mods_lv1.tractor_extra_radius) + 20.0 and float(mods_lv2.tractor_strength) > float(mods_lv1.tractor_strength) + 80.0, "lv2_boosts_station_tractor")

	# 交付维修舱：船体回复 +16
	var rep_res := dir.on_pod_delivered({"type_id": "repair", "station_energy": 1, "repair_hull": 16.0, "bonus_time": 0.0}, hq)
	_assert(is_equal_approx(float(rep_res.repaired_hull), 16.0) and is_equal_approx(hq.hull, 76.0), "repair_pod_restores_hull", "hull=%.1f" % hq.hull)

	# 交付时序信标舱：剩余时间 +6s，且总能量达 4 升至 Lv.3（附带交付微量修船 +4）
	var chr_res := dir.on_pod_delivered({"type_id": "chrono", "station_energy": 1, "repair_hull": 0.0, "bonus_time": 6.0}, hq)
	_assert(chr_res.upgraded and dir.station_level == 3, "energy_4_upgrades_station_to_lv3", "lv=%d" % dir.station_level)
	_assert(is_equal_approx(float(chr_res.time_added), 6.0) and is_equal_approx(hq.time_left, 46.0), "chrono_pod_extends_time", "t=%.1f" % hq.time_left)
	_assert(is_equal_approx(hq.hull, 80.0), "lv3_grants_delivery_auto_repair", "hull=%.1f" % hq.hull)


func _test_rock_variants_and_ion_emp_slow() -> void:
	var loader := ConfigLoaderScript.new()
	loader.load_from_file(ConfigLoaderScript.DEFAULT_CONFIG_PATH)
	var hq := HazardQuotaScript.new()
	loader.apply_to_hazards(hq)
	hq.reset(90.0, 5)
	var dir := FieldDirectorScript.new()
	loader.apply_to_director(dir)
	dir.reset(202, "balanced")

	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var ion_spec := hq.make_rock_spec(rng, "ion")
	var magma_spec := hq.make_rock_spec(rng, "magma")
	_assert(float(ion_spec.emp_slow_sec) > 0.5 and float(ion_spec.emp_slow_mult) < 0.9, "ion_rock_has_emp_slow_spec")
	_assert(float(magma_spec.damage) >= 28.0 and float(magma_spec.mass) > 1.6, "magma_rock_has_high_damage_and_mass")

	var rocks := [{
		"pos": Vector2(200.0, 200.0),
		"vel": Vector2.ZERO,
		"radius": float(ion_spec.radius),
		"damage": float(ion_spec.damage),
		"mass": float(ion_spec.mass),
		"tier": "ion",
		"emp_slow_sec": float(ion_spec.emp_slow_sec),
		"emp_slow_mult": float(ion_spec.emp_slow_mult),
	}]
	var base_speed := float(dir.get_effective_modifiers(loader.config).tug_max_speed)
	var hit := hq.resolve_tug_rock_collision(Vector2(210.0, 200.0), Vector2(-100.0, 0.0), 24.0, rocks)
	_assert(hit.hit and dir.apply_emp_from_rock(hit), "ion_hit_triggers_emp")
	var slowed_speed := float(dir.get_effective_modifiers(loader.config).tug_max_speed)
	_assert(slowed_speed < base_speed * 0.85, "emp_reduces_tug_max_speed", "base=%.1f slowed=%.1f" % [base_speed, slowed_speed])

	# 经过 2 秒后 EMP 自动解除
	dir.step(2.0, 0, 5, 2.0, 90.0)
	var recovered_speed := float(dir.get_effective_modifiers(loader.config).tug_max_speed)
	_assert(is_equal_approx(recovered_speed, base_speed), "emp_recovers_after_duration")


func _test_space_events_cycle_and_determinism() -> void:
	var loader := ConfigLoaderScript.new()
	loader.load_from_file(ConfigLoaderScript.DEFAULT_CONFIG_PATH)
	var d1 := FieldDirectorScript.new()
	var d2 := FieldDirectorScript.new()
	loader.apply_to_director(d1)
	loader.apply_to_director(d2)
	d1.reset(777, "balanced")
	d2.reset(777, "balanced")

	var seen_events := {}
	var seq1: Array = []
	var seq2: Array = []
	for i in range(180):
		var t := float(i + 1) * 0.5
		var q := mini(4, int(t / 18.0))
		var e1 := d1.step(0.5, q, 5, t, 90.0)
		var e2 := d2.step(0.5, q, 5, t, 90.0)
		if e1.event_started != "":
			seen_events[e1.event_started] = true
			seq1.append(e1.event_started)
		if e2.event_started != "":
			seq2.append(e2.event_started)

	_assert(seq1.size() >= 4, "events_trigger_repeatedly_across_round", "count=%d" % seq1.size())
	_assert(seq1 == seq2, "same_weather_seed_produces_deterministic_events", "%s vs %s" % [str(seq1), str(seq2)])

	# 多组种子应覆盖全部 4 种空间事件类型
	for seed_i in range(1, 20):
		var dt := FieldDirectorScript.new()
		loader.apply_to_director(dt)
		dt.reset(seed_i * 31, "balanced")
		for k in range(120):
			var ev := dt.step(0.5, 3, 5, float(k) * 0.5 + 35.0, 90.0)
			if ev.event_started != "":
				seen_events[ev.event_started] = true
	_assert(seen_events.size() == 4, "all_4_space_events_reachable", "seen=%s" % str(seen_events.keys()))


func _test_routes_and_phase_progression() -> void:
	var loader := ConfigLoaderScript.new()
	loader.load_from_file(ConfigLoaderScript.DEFAULT_CONFIG_PATH)
	var dir := FieldDirectorScript.new()
	loader.apply_to_director(dir)
	dir.reset(12, "balanced")
	var m_bal := dir.get_effective_modifiers(loader.config)
	dir.set_route("swift")
	var m_swf := dir.get_effective_modifiers(loader.config)
	dir.set_route("heavy")
	var m_hvy := dir.get_effective_modifiers(loader.config)

	_assert(float(m_swf.tug_max_speed) > float(m_bal.tug_max_speed) and float(m_bal.tug_max_speed) > float(m_hvy.tug_max_speed), "route_speed_ordering_swift_gt_bal_gt_heavy")
	_assert(float(m_hvy.load_accel_factor) < float(m_bal.load_accel_factor), "heavy_route_reduces_load_penalty")
	_assert(float(m_hvy.damage_mult) < float(m_bal.damage_mult) and float(m_swf.damage_mult) > float(m_bal.damage_mult), "route_survivability_tradeoff")

	# 验证前/中/后期阶段演进
	dir.set_route("balanced")
	dir.step(0.1, 0, 5, 5.0, 90.0)
	_assert(dir.phase_id == "early", "starts_in_early_phase")
	var early_rspd := float(dir.get_effective_modifiers(loader.config).rock_speed_mult)
	dir.step(0.1, 2, 5, 35.0, 90.0)
	_assert(dir.phase_id == "mid", "advances_to_mid_phase")
	var mid_rspd := float(dir.get_effective_modifiers(loader.config).rock_speed_mult)
	dir.step(0.1, 4, 5, 65.0, 90.0)
	_assert(dir.phase_id == "late", "advances_to_late_phase")
	var late_rspd := float(dir.get_effective_modifiers(loader.config).rock_speed_mult)
	_assert(early_rspd < mid_rspd and mid_rspd < late_rspd, "phase_rock_speed_scales_monotonically")


func _test_m3_save_and_restore_roundtrip() -> void:
	var loader := ConfigLoaderScript.new()
	loader.load_from_file(ConfigLoaderScript.DEFAULT_CONFIG_PATH)
	var dir := FieldDirectorScript.new()
	loader.apply_to_director(dir)
	dir.reset(888, "heavy")
	dir.station_energy = 3
	dir.station_level = 2
	dir.phase_id = "mid"
	dir.phase_label = "中期·增密"
	dir.active_event = "salvage_rush"
	dir.active_event_label = "共振窗口"
	dir.event_time_left = 4.25
	dir.events_triggered = 2
	dir.emp_timer = 0.8
	dir.emp_slow_mult = 0.72

	var tow := TowingScript.new()
	var hq := HazardQuotaScript.new()
	hq.reset(90.0, 5)
	hq.quota = 2
	hq.score = 390
	var pods := [{"pos": Vector2(300, 400), "vel": Vector2(10, -5), "type_id": "chrono", "label": "时序信标舱", "bonus_time": 6.0, "repair_hull": 0.0, "station_energy": 1, "score_mult": 1.15, "tex_idx": 6}]
	var rocks := [{"pos": Vector2(500, 300), "vel": Vector2(-30, 15), "tier": "ion", "emp_slow_sec": 1.5, "emp_slow_mult": 0.72, "tex_idx": 6, "damage": 16.0, "mass": 0.85, "radius": 25.0, "scale": 0.5}]

	var sm := SaveManagerScript.new(TEST_SAVE_PATH)
	var snap := SaveManagerScript.build_run_snapshot(true, 1, Vector2(410, 320), Vector2(20, -10), 0.3, tow, hq, pods, rocks, dir.serialize_state())
	var sres := sm.save_data(SaveManagerScript.default_career(), snap, "manual")
	_assert(sres.ok, "m3_save_succeeds")

	var lres := sm.load_data()
	_assert(lres.ok, "m3_load_validates_checksum")
	var loaded_run: Dictionary = lres.data.run
	var dir2 := FieldDirectorScript.new()
	loader.apply_to_director(dir2)
	dir2.deserialize_state(loaded_run.get("field_state", {}))

	_assert(dir2.route_id == "heavy" and dir2.station_level == 2 and dir2.station_energy == 3, "m3_restores_route_and_station_upgrade")
	_assert(dir2.active_event == "salvage_rush" and absf(dir2.event_time_left - 4.25) < 0.02, "m3_restores_active_space_event")
	_assert(dir2.phase_id == "mid" and absf(dir2.emp_timer - 0.8) < 0.02, "m3_restores_phase_and_emp_state")

	var restored_pod := SaveManagerScript.deserialize_entity_pod(loaded_run.pods[0])
	var restored_rock := SaveManagerScript.deserialize_entity_rock(loaded_run.rocks[0])
	_assert(restored_pod.type_id == "chrono" and is_equal_approx(float(restored_pod.bonus_time), 6.0), "m3_restores_pod_special_fields")
	_assert(restored_rock.tier == "ion" and is_equal_approx(float(restored_rock.emp_slow_sec), 1.5), "m3_restores_rock_emp_fields")
