extends SceneTree

# M2-2 单元与系统 A/B 联动测试：scripts/hazards_quota.gd + scripts/towing.gd
# 运行方式：godot --headless --path . -s res://scripts/test_hazards_quota.gd

const TowingScript = preload("res://scripts/towing.gd")
const HazardQuotaScript = preload("res://scripts/hazards_quota.gd")
const PLAY_RECT := Rect2(24.0, 78.0, 1232.0, 606.0)
const STATION_POS := Vector2(1088.0, 152.0)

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


func _make_pod(pos: Vector2, vel: Vector2 = Vector2.ZERO) -> Dictionary:
	return {
		"pos": pos,
		"vel": vel,
		"spin": 0.1,
		"rot": 0.0,
		"radius": 26.0,
		"mass": 1.0,
	}


func _make_rock(pos: Vector2, vel: Vector2, tier: String, hq) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 101
	var spec: Dictionary = hq.make_rock_spec(rng, tier)
	return {
		"pos": pos,
		"vel": vel,
		"spin": spec.spin,
		"rot": 0.0,
		"radius": spec.radius,
		"damage": spec.damage,
		"mass": spec.mass,
		"tier": spec.tier,
	}


func _initialize() -> void:
	_test_rock_tiers_and_collisions()
	_test_station_deflection()
	_test_hull_damage_cooldown_and_destruction()
	_test_timer_urgent_and_timeout()
	_test_system_ab_towed_rock_snap_and_reanchor()
	_test_system_ab_dual_delivery_streak_and_win()

	print("TEST_HAZARDS_QUOTA_SUMMARY passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_rock_tiers_and_collisions() -> void:
	var hq = HazardQuotaScript.new()
	var small := _make_rock(Vector2(300.0, 300.0), Vector2(40.0, 0.0), "small", hq)
	var large := _make_rock(Vector2(335.0, 300.0), Vector2(-20.0, 0.0), "large", hq)
	_assert(float(small.damage) < float(large.damage), "rock_tiers_differentiate_damage")
	_assert(float(small.radius) < float(large.radius), "rock_tiers_differentiate_radius")

	var rocks: Array = [small, large]
	var cols: int = hq.resolve_rock_rock_collisions(rocks)
	_assert(cols == 1, "rock_rock_collision_detected")
	_assert(small.pos.distance_to(large.pos) >= float(small.radius) + float(large.radius) - 0.5, "rock_rock_separated_after_collision")
	_assert(small.vel.x < 0.0, "rock_rock_reverses_light_rock_velocity")

	var pods: Array = [_make_pod(large.pos + Vector2(float(large.radius) + 10.0, 0.0), Vector2(-30.0, 0.0))]
	var pcols: int = hq.resolve_rock_pod_collisions(rocks, pods)
	_assert(pcols == 1 and pods[0].vel.x > 0.0, "rock_pod_collision_pushes_pod_away")


func _test_station_deflection() -> void:
	var hq = HazardQuotaScript.new()
	var rock := _make_rock(STATION_POS + Vector2(-40.0, 0.0), Vector2(30.0, 0.0), "medium", hq)
	var rocks: Array = [rock]
	hq.deflect_rocks_from_station(rocks, STATION_POS, 110.0, 0.016)
	_assert(rock.pos.distance_to(STATION_POS) >= 110.0 + float(rock.radius) - 0.5, "station_keepout_pushes_rock_outside")
	_assert(rock.vel.x < 0.0, "station_keepout_deflects_inward_velocity")


func _test_hull_damage_cooldown_and_destruction() -> void:
	var hq = HazardQuotaScript.new()
	hq.reset(90.0, 5)
	var rock := _make_rock(Vector2(400.0, 360.0), Vector2(-40.0, 0.0), "large", hq)
	var rocks: Array = [rock]

	# 首次高速正面撞击大型碎星：扣血 + 无敌冷却
	var res1: Dictionary = hq.resolve_tug_rock_collision(Vector2(380.0, 360.0), Vector2(260.0, 0.0), 24.0, rocks)
	_assert(res1.hit and float(res1.damage) >= 28.0, "large_rock_deals_tier_plus_speed_damage", "dmg=%s" % str(res1.get("damage", 0)))
	_assert(hq.hull < 75.0 and hq.hit_cooldown > 0.5, "hull_reduced_and_invuln_started")

	# 冷却期内重复碰撞免疫
	var hull_after_1: float = hq.hull
	var res_cd: Dictionary = hq.resolve_tug_rock_collision(Vector2(380.0, 360.0), Vector2(100.0, 0.0), 24.0, rocks)
	_assert(not res_cd.hit and is_equal_approx(hq.hull, hull_after_1), "invuln_cooldown_blocks_repeat_hit")

	# 冷却结束后继续撞击直到船体归零
	var destroyed := false
	for _k in range(5):
		hq.step_timer(1.5)
		var res_k: Dictionary = hq.resolve_tug_rock_collision(rock.pos + Vector2(-10.0, 0.0), Vector2(180.0, 0.0), 24.0, rocks)
		if res_k.get("destroyed", false):
			destroyed = true
			break
	var outcome: Dictionary = hq.evaluate_outcome()
	_assert(destroyed and hq.get_hull_state() == "destroyed", "hull_reaches_destroyed_state")
	_assert(outcome.finished and not outcome.won and outcome.reason == "船体破损归零", "destroyed_hull_triggers_loss_outcome")


func _test_timer_urgent_and_timeout() -> void:
	var hq = HazardQuotaScript.new()
	hq.reset(20.0, 5)
	var t1: Dictionary = hq.step_timer(4.0)
	_assert(not t1.urgent_just_entered and not t1.timed_out, "timer_normal_phase")

	var t2: Dictionary = hq.step_timer(2.0) # 剩 14s <= 15s
	_assert(t2.urgent_just_entered and hq.is_time_critical(), "timer_triggers_urgent_warning_once")

	var t3: Dictionary = hq.step_timer(1.0) # 剩 13s，不再重复触发 just_entered
	_assert(not t3.urgent_just_entered and hq.is_time_critical(), "timer_urgent_does_not_retrigger")

	var t4: Dictionary = hq.step_timer(20.0)
	var outcome: Dictionary = hq.evaluate_outcome()
	_assert(t4.timed_out and is_equal_approx(hq.time_left, 0.0), "timer_clamps_to_zero_on_timeout")
	_assert(outcome.finished and not outcome.won and outcome.reason == "时间耗尽，未达配额", "timeout_triggers_loss_outcome")


func _test_system_ab_towed_rock_snap_and_reanchor() -> void:
	var tow = TowingScript.new()
	var hq = HazardQuotaScript.new()
	hq.reset(90.0, 5)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026

	var tug_pos := Vector2(200.0, 360.0)
	var pods: Array = [
		_make_pod(Vector2(320.0, 360.0)),
		_make_pod(Vector2(430.0, 360.0)),
	]
	for _k in range(2):
		tow.launch_cable(tug_pos, 0.0)
		for _i in range(40):
			if tow.step_cable(0.016, tug_pos, Vector2.ZERO, pods).event == "hit":
				break
	_assert(tow.towed.size() == 2, "ab_setup_dual_tow_attached")

	# 让队首货舱撞上碎星，验证系统 B 联动系统 A 崩断队首并把队尾晋升为 slot 0
	var tail_pod: Dictionary = tow.towed[1]
	var rocks: Array = [_make_rock(tow.towed[0].pos + Vector2(10.0, 0.0), Vector2.ZERO, "medium", hq)]
	var snaps: Array = hq.resolve_towed_rock_collisions(tow, rocks, pods, rng)
	_assert(snaps.size() == 1 and hq.snaps_by_rock == 1, "ab_towed_rock_collision_snaps_pod")
	_assert(tow.towed.size() == 1 and tow.towed[0] == tail_pod and tow.towed[0].slot == 0, "ab_remaining_pod_reanchors_to_slot0")
	_assert(pods.size() == 1, "ab_snapped_pod_returns_to_drifting_pods")


func _test_system_ab_dual_delivery_streak_and_win() -> void:
	var tow = TowingScript.new()
	var hq = HazardQuotaScript.new()
	hq.reset(90.0, 2)

	var tug_pos := STATION_POS + Vector2(-120.0, 0.0)
	var pods: Array = [
		_make_pod(STATION_POS + Vector2(-15.0, 0.0)),
		_make_pod(STATION_POS + Vector2(15.0, 0.0)),
	]
	for _k in range(2):
		tow.launch_cable(tug_pos, 0.0)
		for _i in range(40):
			if tow.step_cable(0.016, tug_pos, Vector2.ZERO, pods).event == "hit":
				break
	_assert(tow.towed.size() == 2, "ab_delivery_dual_attached")

	hq.step_timer(1.0)
	var res: Dictionary = hq.process_deliveries(tow, STATION_POS, 70.0)
	var outcome: Dictionary = hq.evaluate_outcome()
	_assert(res.delivered.size() == 2 and tow.towed.is_empty(), "ab_dual_delivery_clears_towed_queue")
	_assert(hq.quota == 2 and hq.score == 225, "ab_dual_delivery_awards_streak_bonus", "score=%d" % hq.score)
	_assert(res.won and outcome.finished and outcome.won, "ab_quota_goal_triggers_win")
