extends SceneTree

# M2-3 单元测试：scripts/save_manager.gd
# 运行方式：godot --headless --path . -s res://scripts/test_save_manager.gd

const TowingScript = preload("res://scripts/towing.gd")
const HazardQuotaScript = preload("res://scripts/hazards_quota.gd")
const SaveManagerScript = preload("res://scripts/save_manager.gd")

const TEST_SAVE_PATH := "user://test_driftcoil_save_m2_3.json"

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
	_test_manual_and_auto_roundtrip()
	_test_version_and_game_id_validation()
	_test_checksum_and_corruption_rejection()
	_test_career_only_inactive_save()

	# 清理测试临时存档
	var cleanup := SaveManagerScript.new(TEST_SAVE_PATH)
	cleanup.delete_save()

	print("TEST_SAVE_MANAGER_SUMMARY passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_manual_and_auto_roundtrip() -> void:
	var mgr := SaveManagerScript.new(TEST_SAVE_PATH)
	mgr.delete_save()
	_assert(not mgr.has_save(), "save_starts_clean")

	var tow := TowingScript.new()
	var hq := HazardQuotaScript.new()
	hq.reset(90.0, 5)
	hq.quota = 2
	hq.score = 225
	hq.hull = 72.0
	hq.elapsed = 31.5
	hq.time_left = 58.5
	hq.deliveries_streak = 2
	hq.last_delivery_elapsed = 29.0
	hq.hits_taken = 1
	hq.damage_taken_total = 28.0
	hq.snaps_by_rock = 1

	var pods: Array = [
		{"pos": Vector2(450.0, 310.0), "vel": Vector2(20.0, -10.0), "spin": 0.2, "rot": 0.5, "radius": 26.0, "mass": 1.0, "tex_idx": 1, "type_id": "standard", "score_mult": 1.0},
	]
	tow.towed.append({
		"pos": Vector2(360.0, 420.0), "vel": Vector2(40.0, 10.0), "spin": 0.0, "rot": 0.1,
		"radius": 25.0, "mass": 0.9, "rope_len": 115.0, "tension": 0.45, "overload": 0.2,
		"slot": 0, "tex_idx": 2, "type_id": "crate", "score_mult": 1.25,
	})
	tow.total_launches = 5
	tow.total_attaches = 3
	var rocks: Array = [
		{"pos": Vector2(700.0, 260.0), "vel": Vector2(-15.0, 12.0), "spin": -0.1, "rot": 1.1, "radius": 34.0, "damage": 28.0, "mass": 1.6, "tier": "large", "scale": 0.68, "tex_idx": 4},
	]
	var career := {"best_score": 550, "total_delivered": 9, "rounds_played": 3, "rounds_won": 2}
	var snap := SaveManagerScript.build_run_snapshot(
		true, 2, Vector2(512.25, 388.5), Vector2(85.0, -32.5), -0.35, tow, hq, pods, rocks
	)

	var save_res := mgr.save_data(career, snap, "manual")
	_assert(save_res.ok and mgr.has_save(), "manual_save_writes_to_userfs", "err=%s" % str(save_res.get("error", "")))
	_assert(int(save_res.bytes) > 100, "manual_save_has_valid_payload_size")

	# 用新实例读回验证跨会话恢复
	var mgr2 := SaveManagerScript.new(TEST_SAVE_PATH)
	var load_res := mgr2.load_data()
	_assert(load_res.ok, "manual_save_loads_back_cleanly", "err=%s" % str(load_res.get("error", "")))
	var d: Dictionary = load_res.data
	_assert(str(d.save_type) == "manual" and int(d.version) == SaveManagerScript.SAVE_VERSION, "save_metadata_preserved")
	_assert(int(d.career.best_score) == 550 and int(d.career.total_delivered) == 9, "career_stats_preserved")
	var r: Dictionary = d.run
	_assert(bool(r.active) and int(r.quota) == 2 and int(r.score) == 225, "run_quota_and_score_preserved")
	_assert(is_equal_approx(float(r.hull), 72.0) and is_equal_approx(float(r.time_left), 58.5), "run_hull_and_timer_preserved")
	_assert(is_equal_approx(float(r.tug.pos[0]), 512.25) and is_equal_approx(float(r.tug.pos[1]), 388.5), "tug_position_preserved")
	_assert(r.towed.size() == 1 and r.pods.size() == 1 and r.rocks.size() == 1, "entities_count_preserved")

	var restored_towed := SaveManagerScript.deserialize_entity_pod(r.towed[0])
	_assert(is_equal_approx(restored_towed.rope_len, 115.0) and restored_towed.tex_idx == 2 and restored_towed.type_id == "crate", "towed_pod_fields_restored")
	var restored_rock := SaveManagerScript.deserialize_entity_rock(r.rocks[0])
	_assert(restored_rock.tier == "large" and is_equal_approx(restored_rock.damage, 28.0) and restored_rock.tex_idx == 4, "rock_fields_restored")

	# 自动存档覆盖验证
	hq.quota = 3
	hq.score = 350
	var snap_auto := SaveManagerScript.build_run_snapshot(true, 2, Vector2(600.0, 300.0), Vector2.ZERO, 0.0, tow, hq, pods, rocks)
	var auto_res := mgr.save_data(career, snap_auto, "auto")
	var load_auto := mgr2.load_data()
	_assert(auto_res.ok and load_auto.ok and str(load_auto.data.save_type) == "auto" and int(load_auto.data.run.quota) == 3, "autosave_updates_slot_cleanly")


func _test_version_and_game_id_validation() -> void:
	var mgr := SaveManagerScript.new(TEST_SAVE_PATH)
	var valid_env := mgr.build_envelope(SaveManagerScript.default_career(), {"active": false}, "manual")
	_assert(mgr.validate_envelope(valid_env).ok, "valid_envelope_passes_validation")

	# 错误 game_id
	var bad_game := valid_env.duplicate(true)
	bad_game["game_id"] = "other-game"
	var r_game := mgr.validate_envelope(bad_game)
	_assert(not r_game.ok and r_game.error == "wrong_game", "rejects_wrong_game_id")

	# 未来版本拒绝
	var future := valid_env.duplicate(true)
	future["version"] = SaveManagerScript.SAVE_VERSION + 5
	var r_fut := mgr.validate_envelope(future)
	_assert(not r_fut.ok and r_fut.error == "unsupported_future_version", "rejects_unsupported_future_version")

	# 非法版本 0 拒绝
	var zero_ver := valid_env.duplicate(true)
	zero_ver["version"] = 0
	var r_zero := mgr.validate_envelope(zero_ver)
	_assert(not r_zero.ok and r_zero.error == "invalid_version", "rejects_zero_version")


func _test_checksum_and_corruption_rejection() -> void:
	var mgr := SaveManagerScript.new(TEST_SAVE_PATH)
	var env := mgr.build_envelope({"best_score": 300, "total_delivered": 5, "rounds_played": 1, "rounds_won": 1}, {"active": false}, "manual")
	# 篡改分数但未更新校验和
	var tampered := env.duplicate(true)
	tampered["career"]["best_score"] = 999999
	var r_tamp := mgr.validate_envelope(tampered)
	_assert(not r_tamp.ok and r_tamp.error == "checksum_mismatch", "rejects_tampered_checksum")

	# 写入损坏 JSON 文本
	var f := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
	f.store_string("{corrupted json...")
	f.close()
	var r_corrupt := mgr.load_data()
	_assert(not r_corrupt.ok and r_corrupt.error == "parse_error", "rejects_corrupted_json_file")


func _test_career_only_inactive_save() -> void:
	var mgr := SaveManagerScript.new(TEST_SAVE_PATH)
	var career := {"best_score": 625, "total_delivered": 15, "rounds_played": 4, "rounds_won": 3}
	var save_res := mgr.save_data(career, {"active": false}, "auto")
	var load_res := mgr.load_data()
	_assert(save_res.ok and load_res.ok, "inactive_career_save_succeeds")
	_assert(not bool(load_res.data.run.active) and int(load_res.data.career.best_score) == 625, "inactive_save_keeps_career_and_marks_run_inactive")
