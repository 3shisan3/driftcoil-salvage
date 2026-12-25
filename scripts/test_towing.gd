extends SceneTree

# M2-1 单元测试：scripts/towing.gd
# 运行方式：godot --headless --path . -s res://scripts/test_towing.gd

const TowingScript = preload("res://scripts/towing.gd")
const PLAY_RECT := Rect2(24.0, 78.0, 1232.0, 606.0)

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


func _make_pod(pos: Vector2, vel: Vector2 = Vector2.ZERO, mass: float = 1.0) -> Dictionary:
	return {
		"pos": pos,
		"vel": vel,
		"spin": 0.2,
		"rot": 0.0,
		"radius": 26.0,
		"mass": mass,
	}


func _initialize() -> void:
	_test_launch_miss_and_hit()
	_test_rope_length_and_adjust()
	_test_tension_and_constraint()
	_test_dual_tow_queue_and_load_penalty()
	_test_detach_last_all_and_reanchor()
	_test_overload_snap()
	_test_rock_blocking_cable()
	_test_station_tractor()

	print("TEST_TOWING_SUMMARY passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _test_launch_miss_and_hit() -> void:
	var tow = TowingScript.new()
	var tug_pos := Vector2(200.0, 360.0)
	var pods: Array = []

	# 1) 空放应超过最大长度后结束
	var res: Dictionary = tow.launch_cable(tug_pos, 0.0)
	_assert(res.ok and tow.cable_active, "launch_cable_starts_active")
	# 飞行中重复抛缆被拒绝
	var dup: Dictionary = tow.launch_cable(tug_pos, 0.0)
	_assert(not dup.ok and dup.reason == "active", "launch_cable_rejects_while_active")

	var missed := false
	for _i in range(40):
		var step: Dictionary = tow.step_cable(0.02, tug_pos, Vector2.ZERO, pods)
		if step.event == "miss":
			missed = true
			break
	_assert(missed and not tow.cable_active, "cable_miss_after_max_length")

	# 2) 抛缆命中货舱
	pods.append(_make_pod(Vector2(360.0, 360.0)))
	var res2: Dictionary = tow.launch_cable(tug_pos, 0.0)
	_assert(res2.ok, "launch_cable_second_shot")
	var hit_ev: Dictionary = {}
	for _i in range(25):
		var step2: Dictionary = tow.step_cable(0.016, tug_pos, Vector2(50.0, 0.0), pods)
		if step2.event == "hit":
			hit_ev = step2
			break
	_assert(hit_ev.get("event", "") == "hit", "cable_hits_pod_in_line")
	_assert(tow.towed.size() == 1 and pods.is_empty(), "pod_moves_from_world_to_towed")
	_assert(is_equal_approx(float(tow.towed[0].rope_len), 160.0), "rope_len_initializes_from_distance", "got=%s" % str(tow.towed[0].rope_len))


func _test_rope_length_and_adjust() -> void:
	var tow = TowingScript.new()
	var tug_pos := Vector2(300.0, 360.0)
	# 极近货舱命中应钳位到 rope_min
	var pods: Array = [_make_pod(Vector2(345.0, 360.0))]
	tow.launch_cable(tug_pos, 0.0)
	for _i in range(10):
		if tow.step_cable(0.016, tug_pos, Vector2.ZERO, pods).event == "hit":
			break
	_assert(is_equal_approx(float(tow.towed[0].rope_len), tow.rope_min), "rope_len_clamps_to_min")

	# 放缆到上限
	var changed_out: bool = tow.adjust_rope_length(300.0)
	_assert(changed_out and is_equal_approx(float(tow.towed[0].rope_len), tow.rope_max), "adjust_rope_length_extends_to_max")
	# 再放缆无变化
	_assert(not tow.adjust_rope_length(50.0), "adjust_rope_length_noop_at_max")
	# 收缆回下限
	var changed_in: bool = tow.adjust_rope_length(-500.0)
	_assert(changed_in and is_equal_approx(float(tow.towed[0].rope_len), tow.rope_min), "adjust_rope_length_reels_to_min")


func _test_tension_and_constraint() -> void:
	var tow = TowingScript.new()
	var tug_pos := Vector2(400.0, 360.0)
	var pods: Array = [_make_pod(Vector2(520.0, 360.0))]
	tow.launch_cable(tug_pos, 0.0)
	for _i in range(20):
		if tow.step_cable(0.016, tug_pos, Vector2.ZERO, pods).event == "hit":
			break
	var rope_len: float = float(tow.towed[0].rope_len)

	# 松弛状态：拖船靠近货舱，张力应为 0
	tow.step_towed(0.016, Vector2(480.0, 360.0), Vector2.ZERO, PLAY_RECT, pods)
	_assert(float(tow.towed[0].tension) < 0.01, "slack_rope_has_zero_tension", "tension=%s" % str(tow.towed[0].tension))

	# 紧绷拉伸：拖船高速向左拉开超过 rope_len，张力为 1 且距离被约束在 rope_len 内
	var tug_far := Vector2(200.0, 360.0)
	tow.step_towed(0.016, tug_far, Vector2(-280.0, 0.0), PLAY_RECT, pods)
	var dist_after: float = tug_far.distance_to(tow.towed[0].pos)
	_assert(float(tow.towed[0].tension) >= 0.99, "taut_rope_reaches_full_tension", "tension=%s" % str(tow.towed[0].tension))
	_assert(dist_after <= rope_len + 0.5, "taut_rope_constrains_pod_distance", "dist=%s rope=%s" % [str(dist_after), str(rope_len)])


func _test_dual_tow_queue_and_load_penalty() -> void:
	var tow = TowingScript.new()
	var tug_pos := Vector2(200.0, 360.0)
	var pods: Array = [
		_make_pod(Vector2(330.0, 360.0), Vector2.ZERO, 1.0),
		_make_pod(Vector2(450.0, 360.0), Vector2.ZERO, 1.0),
		_make_pod(Vector2(560.0, 360.0), Vector2.ZERO, 1.0),
	]

	var accel_0: float = tow.get_accel_multiplier()
	var speed_0: float = tow.get_max_speed_multiplier()

	# 挂 1 号舱
	tow.launch_cable(tug_pos, 0.0)
	for _i in range(30):
		if tow.step_cable(0.016, tug_pos, Vector2.ZERO, pods).event == "hit":
			break
	var accel_1: float = tow.get_accel_multiplier()
	var speed_1: float = tow.get_max_speed_multiplier()

	# 挂 2 号舱
	tow.launch_cable(tug_pos, 0.0)
	for _i in range(40):
		if tow.step_cable(0.016, tug_pos, Vector2.ZERO, pods).event == "hit":
			break
	var accel_2: float = tow.get_accel_multiplier()
	var speed_2: float = tow.get_max_speed_multiplier()

	_assert(tow.towed.size() == 2 and tow.is_full(), "dual_tow_queue_reaches_capacity")
	_assert(tow.towed[0].slot == 0 and tow.towed[1].slot == 1, "dual_tow_queue_slot_order")
	_assert(accel_0 > accel_1 and accel_1 > accel_2, "load_penalty_reduces_accel_monotonically")
	_assert(speed_0 > speed_1 and speed_1 > speed_2, "load_penalty_reduces_max_speed_monotonically")

	# 满载后再抛缆被拒绝
	var full_res: Dictionary = tow.launch_cable(tug_pos, 0.0)
	_assert(not full_res.ok and full_res.reason == "full", "launch_rejected_when_queue_full")

	# 模拟拖船拖动双舱队列向前移动，检查链式队列两段缆绳都保持约束
	var pos := tug_pos
	for _step in range(90):
		pos += Vector2(180.0, 0.0) * 0.016
		tow.step_towed(0.016, pos, Vector2(180.0, 0.0), PLAY_RECT, pods)

	var d0: float = pos.distance_to(tow.towed[0].pos)
	var d1: float = tow.towed[0].pos.distance_to(tow.towed[1].pos)
	_assert(d0 <= float(tow.towed[0].rope_len) + 1.0, "chain_slot0_within_rope_len", "d0=%s" % str(d0))
	_assert(d1 <= float(tow.towed[1].rope_len) + 1.0, "chain_slot1_within_rope_len", "d1=%s" % str(d1))

	var segs: Array = tow.get_rope_segments(pos, 0.0)
	_assert(segs.size() == 2 and segs[1].from.is_equal_approx(tow.towed[0].pos), "rope_segments_chain_from_slot0_to_slot1")


func _test_detach_last_all_and_reanchor() -> void:
	var tow = TowingScript.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var tug_pos := Vector2(200.0, 360.0)
	var pods: Array = [
		_make_pod(Vector2(310.0, 360.0)),
		_make_pod(Vector2(420.0, 360.0)),
	]
	for _k in range(2):
		tow.launch_cable(tug_pos, 0.0)
		for _i in range(40):
			if tow.step_cable(0.016, tug_pos, Vector2.ZERO, pods).event == "hit":
				break

	# 解开队尾（slot 1）
	var pod0_ref: Dictionary = tow.towed[0]
	var pod1_ref: Dictionary = tow.towed[1]
	var d_res: Dictionary = tow.detach_last(tug_pos, Vector2(100.0, 0.0), pods, rng)
	_assert(d_res.ok and d_res.pod == pod1_ref and tow.towed.size() == 1, "detach_last_releases_tail_pod")
	_assert(tow.towed[0] == pod0_ref and pods.size() == 1, "detach_last_keeps_head_pod")

	# 重新挂回第二个，然后模拟队首撞礁脱钩，验证二号舱自动晋升为 slot 0
	tow.launch_cable(tug_pos, 0.0)
	for _i in range(45):
		if tow.step_cable(0.016, tug_pos, Vector2.ZERO, pods).event == "hit":
			break
	_assert(tow.towed.size() == 2, "reattach_second_pod_for_snap_test")
	var promoted_pod: Dictionary = tow.towed[1]
	var snap_res: Dictionary = tow.snap_at(0, Vector2.UP, 150.0, pods, rng)
	_assert(snap_res.ok and tow.towed.size() == 1 and tow.towed[0] == promoted_pod, "snap_head_promotes_slot1_to_slot0")
	_assert(tow.towed[0].slot == 0, "promoted_pod_has_slot_0")

	# 一键全解缆
	var all_detached: Array = tow.detach_all(tug_pos, Vector2.ZERO, pods, rng)
	_assert(all_detached.size() == 1 and tow.towed.is_empty() and pods.size() == 2, "detach_all_empties_queue")
	# 空队列解缆安全返回 false
	_assert(not tow.detach_last(tug_pos, Vector2.ZERO, pods, rng).ok, "detach_last_on_empty_returns_false")


func _test_overload_snap() -> void:
	var tow = TowingScript.new()
	tow.overload_snap_time = 0.5
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var tug_pos := Vector2(300.0, 360.0)
	var pods: Array = [_make_pod(Vector2(420.0, 360.0))]
	tow.launch_cable(tug_pos, 0.0)
	for _i in range(20):
		if tow.step_cable(0.016, tug_pos, Vector2.ZERO, pods).event == "hit":
			break

	# 持续制造超高张力与大幅相对速度冲击，应触发过载崩断
	var snapped_total := 0
	for _step in range(50):
		tug_pos += Vector2(-340.0, 0.0) * 0.02
		if not tow.towed.is_empty():
			tow.towed[0].pos = tug_pos + Vector2(tow.towed[0].rope_len + 30.0, 0.0)
			tow.towed[0].vel = Vector2(220.0, 0.0)
		var out: Dictionary = tow.step_towed(0.02, tug_pos, Vector2(-340.0, 0.0), PLAY_RECT, pods, rng)
		snapped_total += out.overload_snapped.size()
		if snapped_total > 0:
			break
	_assert(snapped_total == 1 and tow.towed.is_empty() and tow.total_overload_snaps == 1, "sustained_overload_snaps_cable")


func _test_rock_blocking_cable() -> void:
	var tow = TowingScript.new()
	var tug_pos := Vector2(200.0, 360.0)
	var pods: Array = [_make_pod(Vector2(460.0, 360.0))]
	var rocks: Array = [{"pos": Vector2(320.0, 360.0), "radius": 32.0}]

	tow.launch_cable(tug_pos, 0.0)
	var ev_name := ""
	for _i in range(30):
		var ev: Dictionary = tow.step_cable(0.016, tug_pos, Vector2.ZERO, pods, rocks, true)
		if ev.event != "flying":
			ev_name = ev.event
			break
	_assert(ev_name == "blocked" and not tow.cable_active and tow.towed.is_empty(), "rock_blocks_cable_before_pod")


func _test_station_tractor() -> void:
	var tow = TowingScript.new()
	var tug_pos := Vector2(920.0, 152.0)
	var pods: Array = [_make_pod(Vector2(1010.0, 152.0))]
	tow.launch_cable(tug_pos, 0.0)
	for _i in range(25):
		if tow.step_cable(0.016, tug_pos, Vector2.ZERO, pods).event == "hit":
			break
	var affected: int = tow.apply_station_tractor(0.1, Vector2(1088.0, 152.0), 128.0, 300.0)
	_assert(affected == 1 and tow.towed[0].vel.x > 10.0, "station_tractor_pulls_towed_pod_toward_center")
