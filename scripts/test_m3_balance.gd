extends SceneTree

# M3-2 可复现多阶段/多路线数值平衡测试
# 使用真实 TowingSystem + HazardQuotaSystem + FieldDirector + GameConfigLoader
# 在固定种子集上完整模拟前/中/后期 × 3 条路线（balanced / swift / heavy），校验：
# 1) 全路线、全阶段均有可行解（通关率 100%、剩余船体 > 0、用时在健康区间）
# 2) 前→中→后期压力曲线单调演进且牵引站升级有效对冲后期压力
# 3) 多路线存在真实取舍，无绝对碾压解（swift 机动最快 / heavy 抗撞与重载最优 / balanced 居中稳健）
# 4) 改表灵敏度：修改配置表数值即刻改变平衡仿真结果，证明完全数据驱动
# 运行方式：godot --headless --path . -s res://scripts/test_m3_balance.gd

const ConfigLoaderScript = preload("res://scripts/config_loader.gd")
const FieldDirectorScript = preload("res://scripts/field_director.gd")
const TowingScript = preload("res://scripts/towing.gd")
const HazardQuotaScript = preload("res://scripts/hazards_quota.gd")

const PLAY_RECT := Rect2(24.0, 78.0, 1232.0, 606.0)
const SEEDS := [20261224, 20261225, 20261226, 20261227, 20261228]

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
	var loader := ConfigLoaderScript.new()
	var res := loader.load_from_file(ConfigLoaderScript.DEFAULT_CONFIG_PATH)
	_assert(res.ok, "balance_loads_game_config")

	# 1) 前/中/后期三阶段独立压力曲线与单阶段可行性验证
	_test_phase_curve_balance(loader)

	# 2) 多路线完整整局可复现仿真（balanced / swift / heavy × 5 种子）
	var summary := {}
	for route_id: String in ["balanced", "swift", "heavy"]:
		var wins := 0
		var total_time := 0.0
		var total_score := 0.0
		var total_hull := 0.0
		var total_lv := 0.0
		var dual_pref: bool = (route_id == "heavy")
		for s in SEEDS:
			var sim := _simulate_full_round(loader, route_id, s, dual_pref)
			if sim.won:
				wins += 1
			total_time += float(sim.elapsed)
			total_score += float(sim.score)
			total_hull += float(sim.hull)
			total_lv += float(sim.station_level)
		var n := float(SEEDS.size())
		summary[route_id] = {
			"wins": wins,
			"avg_time": total_time / n,
			"avg_score": total_score / n,
			"avg_hull": total_hull / n,
			"avg_level": total_lv / n,
		}
		print("ROUTE_BALANCE route=%s wins=%d/%d avg_time=%.2fs avg_score=%.1f avg_hull=%.1f avg_st_lv=%.2f" % [
			route_id, wins, SEEDS.size(), summary[route_id].avg_time, summary[route_id].avg_score, summary[route_id].avg_hull, summary[route_id].avg_level
		])
		_assert(wins == SEEDS.size(), "route_%s_100pct_feasible_across_seeds" % route_id, "wins=%d/%d" % [wins, SEEDS.size()])
		_assert(summary[route_id].avg_time >= 10.0 and summary[route_id].avg_time <= 75.0, "route_%s_clear_time_in_healthy_band" % route_id, "avg=%.2fs" % summary[route_id].avg_time)
		_assert(summary[route_id].avg_hull >= 40.0, "route_%s_hull_margin_healthy" % route_id, "hull=%.1f" % summary[route_id].avg_hull)
		_assert(summary[route_id].avg_level >= 2.6, "route_%s_reaches_station_upgrades" % route_id, "lv=%.2f" % summary[route_id].avg_level)

	# 3) 多路线差异化与无碾压解校验（物理与数值模型直接验证 + 实战仿真验证）
	_test_route_tradeoffs_no_dominant_strategy(loader, summary)

	# 4) 数据驱动改表灵敏度校验
	_test_config_sensitivity_changes_balance(loader)

	print("TEST_M3_BALANCE_SUMMARY passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_phase_curve_balance(loader: ConfigLoaderScript) -> void:
	var dir := FieldDirectorScript.new()
	loader.apply_to_director(dir)
	dir.reset(20261227, "balanced")

	# Early
	dir.step(0.1, 0, 5, 5.0, 90.0)
	var m_early := dir.get_effective_modifiers(loader.config)
	# Mid (假设已交付 2 舱 -> 牵引站 Lv.2)
	dir.station_energy = 2
	dir.station_level = 2
	dir.step(0.1, 2, 5, 36.0, 90.0)
	var m_mid := dir.get_effective_modifiers(loader.config)
	# Late (假设已交付 4 舱 -> 牵引站 Lv.3)
	dir.station_energy = 4
	dir.station_level = 3
	dir.step(0.1, 4, 5, 68.0, 90.0)
	var m_late := dir.get_effective_modifiers(loader.config)

	_assert(float(m_early.rock_speed_mult) < float(m_mid.rock_speed_mult) and float(m_mid.rock_speed_mult) < float(m_late.rock_speed_mult), "phase_threat_speed_increases_early_mid_late")
	_assert(float(m_early.damage_mult) < float(m_mid.damage_mult) and float(m_mid.damage_mult) < float(m_late.damage_mult), "phase_threat_damage_increases_early_mid_late")
	_assert(float(m_early.tractor_strength) < float(m_mid.tractor_strength) and float(m_mid.tractor_strength) < float(m_late.tractor_strength), "station_upgrades_scale_with_late_pressure")
	_assert(float(m_early.score_mult) < float(m_mid.score_mult) and float(m_mid.score_mult) < float(m_late.score_mult), "score_reward_scales_with_phase_upgrades")

	# 验证后期（Late）高威胁下依然存在稳健可行解（从 Late 阶段参数开局跑 2 舱冲刺）
	var late_sim := _simulate_late_phase_sprint(loader, "balanced", 20261227)
	_assert(late_sim.won and float(late_sim.hull) > 0.0, "late_phase_high_pressure_has_feasible_solution", "time=%.1f hull=%.1f" % [late_sim.elapsed, late_sim.hull])


func _test_route_tradeoffs_no_dominant_strategy(loader: ConfigLoaderScript, summary: Dictionary) -> void:
	var dir := FieldDirectorScript.new()
	loader.apply_to_director(dir)
	var tow := TowingScript.new()
	loader.apply_to_towing(tow)

	# 评估空载/单轻舱机动速度 vs 双金核重载速度 vs 承受大型碎星冲撞次数
	dir.reset(1, "swift")
	var ms := dir.get_effective_modifiers(loader.config)
	dir.reset(1, "balanced")
	var mb := dir.get_effective_modifiers(loader.config)
	dir.reset(1, "heavy")
	var mh := dir.get_effective_modifiers(loader.config)

	var swift_light_speed := float(ms.tug_max_speed) * (1.0 - float(ms.load_speed_factor) * 0.85)
	var heavy_light_speed := float(mh.tug_max_speed) * (1.0 - float(mh.load_speed_factor) * 0.85)
	_assert(swift_light_speed > heavy_light_speed * 1.10, "swift_excels_in_light_sprint_speed", "swift=%.1f heavy=%.1f" % [swift_light_speed, heavy_light_speed])

	# 双金核（mass 2.7）拖曳时，heavy 的负载加速度保留率与过载耐受显著领先
	var swift_heavy_accel_ratio := 1.0 / (1.0 + float(ms.load_accel_factor) * 2.7)
	var heavy_heavy_accel_ratio := 1.0 / (1.0 + float(mh.load_accel_factor) * 2.7)
	_assert(heavy_heavy_accel_ratio > swift_heavy_accel_ratio * 1.12, "heavy_excels_in_dual_core_load_retention")
	_assert(float(mh.overload_snap_time) > float(ms.overload_snap_time) * 1.35, "heavy_has_superior_cable_overload_resilience")

	# 承受中型碎星（20伤）次数：heavy > balanced > swift
	var hits_heavy := int(floor(100.0 / roundf(20.0 * float(mh.damage_mult))))
	var hits_bal := int(floor(100.0 / roundf(20.0 * float(mb.damage_mult))))
	var hits_swift := int(floor(100.0 / roundf(20.0 * float(ms.damage_mult))))
	_assert(hits_heavy > hits_bal and hits_bal > hits_swift, "survivability_hierarchy_heavy_gt_bal_gt_swift", "%d/%d/%d" % [hits_heavy, hits_bal, hits_swift])

	# 实战整局平均分：各路线得分差距处于合理竞争区间（不出现某路线得分翻倍碾压）
	var sc_bal: float = float(summary["balanced"].avg_score)
	var sc_swf: float = float(summary["swift"].avg_score)
	var sc_hvy: float = float(summary["heavy"].avg_score)
	var sc_min := minf(sc_bal, minf(sc_swf, sc_hvy))
	var sc_max := maxf(sc_bal, maxf(sc_swf, sc_hvy))
	_assert(sc_max / maxf(sc_min, 1.0) <= 1.45, "route_scores_within_balanced_spread", "bal=%.0f swf=%.0f hvy=%.0f" % [sc_bal, sc_swf, sc_hvy])


func _test_config_sensitivity_changes_balance(loader: ConfigLoaderScript) -> void:
	var base_sim := _simulate_full_round(loader, "balanced", 20261224, false)
	var mod_cfg := loader.config.duplicate(true)
	mod_cfg["routes"]["balanced"]["tug_speed_mult"] = 1.25
	mod_cfg["routes"]["balanced"]["tug_accel_mult"] = 1.25
	mod_cfg["hazards"]["base_delivery_score"] = 150

	var loader2 := ConfigLoaderScript.new()
	var r2 := loader2.load_from_json_string(JSON.stringify(mod_cfg), "balance_override")
	_assert(r2.ok, "balance_override_config_loads")
	var fast_sim := _simulate_full_round(loader2, "balanced", 20261224, false)
	_assert(fast_sim.won and fast_sim.score > base_sim.score, "config_score_override_reflects_in_sim", "base=%d fast=%d" % [base_sim.score, fast_sim.score])
	# 对比多组种子平均耗时，验证加速配置在整体上缩短通关时间
	var base_sum := 0.0
	var fast_sum := 0.0
	for s in SEEDS:
		base_sum += float(_simulate_full_round(loader, "balanced", s, false).elapsed)
		fast_sum += float(_simulate_full_round(loader2, "balanced", s, false).elapsed)
	_assert(fast_sum < base_sum, "config_speed_override_shortens_clear_time", "base_sum=%.2fs fast_sum=%.2fs" % [base_sum, fast_sum])


func _simulate_late_phase_sprint(loader: ConfigLoaderScript, route_id: String, seed_val: int) -> Dictionary:
	return _simulate_full_round(loader, route_id, seed_val, false, 3, 4, 62.0)


func _simulate_full_round(
	loader: ConfigLoaderScript,
	route_id: String,
	seed_val: int,
	prefer_dual: bool,
	start_quota: int = 0,
	start_energy: int = 0,
	start_elapsed: float = 0.0
) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var type_rng := RandomNumberGenerator.new()
	type_rng.seed = seed_val + 17

	var tow := TowingScript.new()
	var hq := HazardQuotaScript.new()
	var dir := FieldDirectorScript.new()
	loader.apply_to_towing(tow)
	loader.apply_to_hazards(hq)
	loader.apply_to_director(dir)

	var r: Dictionary = loader.config.round
	var station_pos := loader.get_vec2("round", "station_pos", Vector2(1088.0, 152.0))
	var deliver_r := float(r.station_deliver_radius)
	var keepout_r := float(r.station_rock_keepout)
	var pod_count := int(r.pod_count)
	var rock_count := int(r.rock_count)
	var tug_pos := loader.get_vec2("tug", "spawn_pos", Vector2(240.0, 480.0))
	var tug_vel := Vector2.ZERO
	var tug_angle := 0.0
	var tug_drag := float(loader.config.tug.drag)
	var tug_radius := float(loader.config.tug.radius)

	hq.reset(float(r.default_round_time), int(r.quota_goal))
	hq.quota = start_quota
	hq.elapsed = start_elapsed
	hq.time_left = maxf(20.0, hq.round_length - start_elapsed)
	dir.reset(seed_val, route_id)
	dir.station_energy = start_energy
	dir.station_level = int(dir.get_station_upgrade_cfg().get("level", 1))

	var pods: Array = []
	var rocks: Array = []
	for _i in range(pod_count):
		pods.append(_make_sim_pod(loader, dir, rng, type_rng, station_pos, tug_pos))
	for _j in range(rock_count):
		rocks.append(_make_sim_rock(hq, rng, station_pos, tug_pos))

	var dt := 1.0 / 30.0
	var max_steps := int(ceil(hq.round_length / dt)) + 300
	var won := false

	for _step in range(max_steps):
		var tev := hq.step_timer(dt)
		dir.step(dt, hq.quota, hq.quota_goal, hq.elapsed, hq.round_length)
		var mods := dir.get_effective_modifiers(loader.config)
		tow.cable_speed = float(mods.cable_speed)
		tow.load_accel_factor = float(mods.load_accel_factor)
		tow.load_speed_factor = float(mods.load_speed_factor)
		tow.overload_snap_time = float(mods.overload_snap_time)
		hq.damage_mult = float(mods.damage_mult)
		hq.rock_speed_mult = float(mods.rock_speed_mult)
		hq.score_mult_bonus = float(mods.score_mult)
		hq.streak_window_bonus = float(mods.streak_window_bonus)

		# 简单确定性 AI 控制（按策略选择单舱快送或双拖连交）
		var desired_tow := tow.max_tow if prefer_dual else 1
		var target_pod_idx := -1
		if tow.towed.size() < desired_tow and not tow.is_full():
			var best_d := INF
			for i in range(pods.size()):
				var d := tug_pos.distance_to(pods[i].pos)
				if d < best_d:
					best_d = d
					target_pod_idx = i

		var go_station := (tow.towed.size() >= desired_tow) or (not tow.towed.is_empty() and (target_pod_idx == -1 or tug_pos.distance_to(pods[target_pod_idx].pos) > 320.0 or hq.time_left < 24.0))
		var target_pos := station_pos
		var pod_target: Dictionary = {}
		if not go_station and target_pod_idx >= 0:
			pod_target = pods[target_pod_idx]
			target_pos = pod_target.pos
		elif not tow.towed.is_empty():
			tow.adjust_rope_length(-tow.rope_adjust_speed * dt)
			if tug_pos.distance_to(station_pos) < 160.0:
				var oa := fmod(hq.elapsed * 2.2, TAU)
				target_pos = station_pos + Vector2(cos(oa) * 90.0, sin(oa) * 90.0)

		var diff := target_pos - tug_pos
		var to_t := diff.normalized() if diff.length() > 0.01 else Vector2.RIGHT
		var move := to_t
		var throttle := 1.0
		if not pod_target.is_empty():
			throttle = clampf((diff.length() - 48.0) / 180.0, 0.25, 1.0)
		var perp := to_t.rotated(PI * 0.5)
		var avoiding := false
		for rock in rocks:
			var rel: Vector2 = rock.pos - tug_pos
			var d := rel.length()
			var safe: float = float(rock.radius) + 74.0
			var along := rel.dot(to_t)
			var lateral := rel.dot(perp)
			if along > -25.0 and along < 150.0 and absf(lateral) < safe and d > 0.01:
				var side := -1.0 if lateral >= 0.0 else 1.0
				move += perp * side * (1.0 - absf(lateral) / safe) * 2.4
				avoiding = true
			if d < float(rock.radius) + 46.0 and d > 0.01:
				move += (tug_pos - rock.pos).normalized() * 2.8
				avoiding = true
		var ai_dir := (move.normalized() if move.length() > 0.01 else to_t) * (1.0 if avoiding else throttle)

		tug_vel += ai_dir * float(mods.tug_accel) * tow.get_accel_multiplier() * dt
		var wf: Vector2 = mods.wind_force
		if wf.length_squared() > 0.01:
			tug_vel += wf * dt
		tug_vel *= exp(-tug_drag * dt)
		var max_s := float(mods.tug_max_speed) * tow.get_max_speed_multiplier()
		if tug_vel.length() > max_s:
			tug_vel = tug_vel.normalized() * max_s
		tug_pos += tug_vel * dt
		tug_pos.x = clampf(tug_pos.x, PLAY_RECT.position.x + tug_radius, PLAY_RECT.end.x - tug_radius)
		tug_pos.y = clampf(tug_pos.y, PLAY_RECT.position.y + tug_radius, PLAY_RECT.end.y - tug_radius)
		if tug_vel.length() > 16.0:
			tug_angle = lerp_angle(tug_angle, tug_vel.angle(), clampf(9.0 * dt, 0.0, 1.0))

		if not pod_target.is_empty() and not tow.cable_active and not tow.is_full():
			var tp: Vector2 = pod_target.pos - tug_pos
			var dist_p := tp.length()
			var aim_e := absf(angle_difference(tug_angle, tp.angle()))
			if dist_p > 8.0 and dist_p < tow.cable_max_len - 20.0 and (aim_e * dist_p < 24.0 or (dist_p < 72.0 and aim_e < 0.45)):
				tow.launch_cable(tug_pos, tug_angle)

		var hit := hq.resolve_tug_rock_collision(tug_pos, tug_vel, tug_radius, rocks)
		if hit.get("hit", false):
			tug_vel = hit.new_tug_vel
			dir.apply_emp_from_rock(hit)

		tow.step_cable(dt, tug_pos, tug_vel, pods, rocks, true)
		tow.apply_station_tractor(dt, station_pos, deliver_r + float(mods.tractor_extra_radius), float(mods.tractor_strength))
		tow.step_towed(dt, tug_pos, tug_vel, PLAY_RECT, pods, rng)
		hq.resolve_towed_rock_collisions(tow, rocks, pods, rng)
		hq.step_drifters(pods, dt, PLAY_RECT, 26.0, 1.0)
		hq.step_drifters(rocks, dt, PLAY_RECT, 28.0, hq.rock_speed_mult)
		hq.deflect_rocks_from_station(rocks, station_pos, keepout_r, dt)
		hq.resolve_rock_rock_collisions(rocks)
		hq.resolve_rock_pod_collisions(rocks, pods)

		var deliv := hq.process_deliveries(tow, station_pos, deliver_r)
		for entry in deliv.delivered:
			dir.on_pod_delivered(entry.pod, hq)
			if not deliv.won:
				pods.append(_make_sim_pod(loader, dir, rng, type_rng, station_pos, tug_pos))

		var outcome := hq.evaluate_outcome()
		if outcome.finished:
			won = bool(outcome.won)
			break
		if tev.timed_out:
			break

	return {
		"won": won,
		"elapsed": hq.elapsed - start_elapsed,
		"score": hq.score,
		"hull": hq.hull,
		"quota": hq.quota,
		"station_level": dir.station_level,
		"hits": hq.hits_taken,
	}


func _make_sim_pod(loader: ConfigLoaderScript, dir: FieldDirectorScript, rng: RandomNumberGenerator, type_rng: RandomNumberGenerator, station_pos: Vector2, tug_pos: Vector2) -> Dictionary:
	var pos := Vector2(rng.randf_range(120.0, 960.0), rng.randf_range(150.0, 620.0))
	for _a in range(25):
		var c := Vector2(rng.randf_range(96.0, 1160.0), rng.randf_range(148.0, 620.0))
		if c.distance_to(station_pos) >= 170.0 and c.distance_to(tug_pos) >= 150.0:
			pos = c
			break
	var ptype := loader.pick_pod_type(type_rng, dir.get_pod_weight_multipliers())
	var ang := rng.randf_range(0.0, TAU)
	var spd := rng.randf_range(float(ptype.speed_min), float(ptype.speed_max))
	return {
		"pos": pos,
		"vel": Vector2.RIGHT.rotated(ang) * spd,
		"spin": 0.1,
		"rot": 0.0,
		"radius": float(ptype.radius),
		"mass": float(ptype.mass),
		"score_mult": float(ptype.score_mult),
		"type_id": str(ptype.id),
		"label": str(ptype.label),
		"repair_hull": float(ptype.get("repair_hull", 0.0)),
		"bonus_time": float(ptype.get("bonus_time", 0.0)),
		"station_energy": int(ptype.get("station_energy", 1)),
	}


func _make_sim_rock(hq: HazardQuotaScript, rng: RandomNumberGenerator, station_pos: Vector2, tug_pos: Vector2) -> Dictionary:
	var pos := Vector2(rng.randf_range(140.0, 980.0), rng.randf_range(160.0, 610.0))
	for _a in range(25):
		var c := Vector2(rng.randf_range(96.0, 1160.0), rng.randf_range(148.0, 620.0))
		if c.distance_to(station_pos) >= 160.0 and c.distance_to(tug_pos) >= 180.0:
			pos = c
			break
	var spec := hq.make_rock_spec(rng)
	var ang := rng.randf_range(0.0, TAU)
	return {
		"pos": pos,
		"vel": Vector2.RIGHT.rotated(ang) * float(spec.speed),
		"spin": float(spec.spin),
		"rot": 0.0,
		"radius": float(spec.radius),
		"damage": float(spec.damage),
		"mass": float(spec.mass),
		"tier": str(spec.tier),
		"emp_slow_sec": float(spec.get("emp_slow_sec", 0.0)),
		"emp_slow_mult": float(spec.get("emp_slow_mult", 1.0)),
	}
