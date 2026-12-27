class_name SaveManager
extends RefCounted

# 碎星牵引站 · M2-3 存档与读档模块
# 覆盖：手动/自动存档、user:// 持久化（Web 端由 Godot Emscripten IDBFS/IndexedDB 持久落盘）、
# 版本校验与校验和防损坏、完整对局状态 + 生涯统计序列化与恢复。

const GAME_ID := "driftcoil-salvage"
const SAVE_VERSION := 1
const DEFAULT_SAVE_PATH := "user://driftcoil_save.json"

var save_path: String = DEFAULT_SAVE_PATH
var last_error: String = ""
var last_save_type: String = ""
var last_saved_unix: int = 0


func _init(custom_path: String = DEFAULT_SAVE_PATH) -> void:
	if custom_path != "":
		save_path = custom_path


static func default_career() -> Dictionary:
	return {
		"best_score": 0,
		"total_delivered": 0,
		"rounds_played": 0,
		"rounds_won": 0,
	}


static func serialize_entity_pod(pod: Dictionary) -> Dictionary:
	var pos: Vector2 = pod.get("pos", Vector2.ZERO)
	var vel: Vector2 = pod.get("vel", Vector2.ZERO)
	return {
		"pos": [pos.x, pos.y],
		"vel": [vel.x, vel.y],
		"spin": float(pod.get("spin", 0.0)),
		"rot": float(pod.get("rot", 0.0)),
		"radius": float(pod.get("radius", 26.0)),
		"mass": float(pod.get("mass", 1.0)),
		"rope_len": float(pod.get("rope_len", 100.0)),
		"tension": float(pod.get("tension", 0.0)),
		"overload": float(pod.get("overload", 0.0)),
		"slot": int(pod.get("slot", -1)),
		"tex_idx": int(pod.get("tex_idx", 0)),
		"type_id": str(pod.get("type_id", "standard")),
		"label": str(pod.get("label", "标准货舱")),
		"score_mult": float(pod.get("score_mult", 1.0)),
		"repair_hull": float(pod.get("repair_hull", 0.0)),
		"bonus_time": float(pod.get("bonus_time", 0.0)),
		"station_energy": int(pod.get("station_energy", 1)),
	}


static func deserialize_entity_pod(raw: Dictionary) -> Dictionary:
	var pos_arr = raw.get("pos", [0.0, 0.0])
	var vel_arr = raw.get("vel", [0.0, 0.0])
	var pos := Vector2(float(pos_arr[0]), float(pos_arr[1])) if (pos_arr is Array and pos_arr.size() >= 2) else Vector2.ZERO
	var vel := Vector2(float(vel_arr[0]), float(vel_arr[1])) if (vel_arr is Array and vel_arr.size() >= 2) else Vector2.ZERO
	return {
		"pos": pos,
		"vel": vel,
		"spin": float(raw.get("spin", 0.0)),
		"rot": float(raw.get("rot", 0.0)),
		"radius": clampf(float(raw.get("radius", 26.0)), 10.0, 80.0),
		"mass": clampf(float(raw.get("mass", 1.0)), 0.2, 10.0),
		"rope_len": clampf(float(raw.get("rope_len", 100.0)), 20.0, 500.0),
		"tension": clampf(float(raw.get("tension", 0.0)), 0.0, 1.0),
		"overload": maxf(0.0, float(raw.get("overload", 0.0))),
		"slot": int(raw.get("slot", -1)),
		"tex_idx": maxi(0, int(raw.get("tex_idx", 0))),
		"type_id": str(raw.get("type_id", "standard")),
		"label": str(raw.get("label", "标准货舱")),
		"score_mult": clampf(float(raw.get("score_mult", 1.0)), 0.25, 5.0),
		"repair_hull": clampf(float(raw.get("repair_hull", 0.0)), 0.0, 100.0),
		"bonus_time": clampf(float(raw.get("bonus_time", 0.0)), 0.0, 45.0),
		"station_energy": clampi(int(raw.get("station_energy", 1)), 1, 5),
	}


static func serialize_entity_rock(rock: Dictionary) -> Dictionary:
	var pos: Vector2 = rock.get("pos", Vector2.ZERO)
	var vel: Vector2 = rock.get("vel", Vector2.ZERO)
	return {
		"pos": [pos.x, pos.y],
		"vel": [vel.x, vel.y],
		"spin": float(rock.get("spin", 0.0)),
		"rot": float(rock.get("rot", 0.0)),
		"radius": float(rock.get("radius", 28.0)),
		"damage": float(rock.get("damage", 20.0)),
		"mass": float(rock.get("mass", 1.0)),
		"tier": str(rock.get("tier", "medium")),
		"scale": float(rock.get("scale", 0.55)),
		"tex_idx": int(rock.get("tex_idx", 0)),
		"emp_slow_sec": float(rock.get("emp_slow_sec", 0.0)),
		"emp_slow_mult": float(rock.get("emp_slow_mult", 1.0)),
	}


static func deserialize_entity_rock(raw: Dictionary) -> Dictionary:
	var pos_arr = raw.get("pos", [0.0, 0.0])
	var vel_arr = raw.get("vel", [0.0, 0.0])
	var pos := Vector2(float(pos_arr[0]), float(pos_arr[1])) if (pos_arr is Array and pos_arr.size() >= 2) else Vector2.ZERO
	var vel := Vector2(float(vel_arr[0]), float(vel_arr[1])) if (vel_arr is Array and vel_arr.size() >= 2) else Vector2.ZERO
	return {
		"pos": pos,
		"vel": vel,
		"spin": float(raw.get("spin", 0.0)),
		"rot": float(raw.get("rot", 0.0)),
		"radius": clampf(float(raw.get("radius", 28.0)), 10.0, 120.0),
		"damage": clampf(float(raw.get("damage", 20.0)), 1.0, 200.0),
		"mass": clampf(float(raw.get("mass", 1.0)), 0.2, 10.0),
		"tier": str(raw.get("tier", "medium")),
		"scale": clampf(float(raw.get("scale", 0.55)), 0.2, 2.0),
		"tex_idx": maxi(0, int(raw.get("tex_idx", 0))),
		"emp_slow_sec": clampf(float(raw.get("emp_slow_sec", 0.0)), 0.0, 8.0),
		"emp_slow_mult": clampf(float(raw.get("emp_slow_mult", 1.0)), 0.35, 1.0),
	}


static func build_run_snapshot(
	active: bool,
	round_num: int,
	tug_pos: Vector2,
	tug_vel: Vector2,
	tug_angle: float,
	towing,
	hazards,
	pods: Array,
	rocks: Array,
	field_state: Dictionary = {}
) -> Dictionary:
	var ser_pods: Array = []
	for p in pods:
		ser_pods.append(serialize_entity_pod(p))
	var ser_towed: Array = []
	for tp in towing.towed:
		ser_towed.append(serialize_entity_pod(tp))
	var ser_rocks: Array = []
	for r in rocks:
		ser_rocks.append(serialize_entity_rock(r))
	return {
		"active": active,
		"round_num": maxi(1, round_num),
		"round_length": hazards.round_length,
		"quota_goal": hazards.quota_goal,
		"quota": hazards.quota,
		"score": hazards.score,
		"hull": hazards.hull,
		"hull_max": hazards.hull_max,
		"hit_cooldown": hazards.hit_cooldown,
		"elapsed": hazards.elapsed,
		"time_left": hazards.time_left,
		"deliveries_streak": hazards.deliveries_streak,
		"last_delivery_elapsed": hazards.last_delivery_elapsed,
		"urgent_triggered": hazards.urgent_triggered,
		"hits_taken": hazards.hits_taken,
		"damage_taken_total": hazards.damage_taken_total,
		"snaps_by_rock": hazards.snaps_by_rock,
		"tug": {
			"pos": [tug_pos.x, tug_pos.y],
			"vel": [tug_vel.x, tug_vel.y],
			"angle": tug_angle,
		},
		"towing_stats": {
			"total_launches": towing.total_launches,
			"total_attaches": towing.total_attaches,
			"total_detaches": towing.total_detaches,
			"total_overload_snaps": towing.total_overload_snaps,
		},
		"towed": ser_towed,
		"pods": ser_pods,
		"rocks": ser_rocks,
		"field_state": field_state.duplicate(true),
	}


static func _canonicalize(val) -> String:
	if val == null:
		return "null"
	if val is bool:
		return "true" if val else "false"
	if val is int:
		return str(val)
	if val is float:
		var r := roundf(val)
		if absf(val - r) < 0.00005:
			return str(int(r))
		return "%.4f" % val
	if val is String:
		return JSON.stringify(val)
	if val is Array:
		var parts: PackedStringArray = []
		for item in val:
			parts.append(_canonicalize(item))
		return "[" + ",".join(parts) + "]"
	if val is Dictionary:
		var keys: Array = val.keys()
		keys.sort()
		var parts: PackedStringArray = []
		for k in keys:
			parts.append("%s:%s" % [JSON.stringify(str(k)), _canonicalize(val[k])])
		return "{" + ",".join(parts) + "}"
	return JSON.stringify(str(val))


static func compute_checksum(payload_without_checksum: Dictionary) -> String:
	return _canonicalize(payload_without_checksum).sha256_text()


func build_envelope(career: Dictionary, run_snapshot: Dictionary, save_type: String = "manual") -> Dictionary:
	var now_unix := int(Time.get_unix_time_from_system())
	var body := {
		"game_id": GAME_ID,
		"version": SAVE_VERSION,
		"save_type": save_type,
		"saved_at_unix": now_unix,
		"career": {
			"best_score": maxi(0, int(career.get("best_score", 0))),
			"total_delivered": maxi(0, int(career.get("total_delivered", 0))),
			"rounds_played": maxi(0, int(career.get("rounds_played", 0))),
			"rounds_won": maxi(0, int(career.get("rounds_won", 0))),
		},
		"run": run_snapshot,
	}
	var envelope := body.duplicate(true)
	envelope["checksum"] = compute_checksum(body)
	return envelope


func validate_envelope(raw_data) -> Dictionary:
	if not (raw_data is Dictionary):
		return {"ok": false, "error": "invalid_structure"}
	var d: Dictionary = raw_data
	if str(d.get("game_id", "")) != GAME_ID:
		return {"ok": false, "error": "wrong_game"}
	if not d.has("version"):
		return {"ok": false, "error": "invalid_version"}
	var ver_raw = d["version"]
	if not (ver_raw is int or ver_raw is float):
		return {"ok": false, "error": "invalid_version"}
	var ver := int(ver_raw)
	if ver <= 0:
		return {"ok": false, "error": "invalid_version"}
	if ver > SAVE_VERSION:
		return {"ok": false, "error": "unsupported_future_version", "version": ver}
	if not d.has("career") or not (d["career"] is Dictionary):
		return {"ok": false, "error": "missing_career"}
	if not d.has("run") or not (d["run"] is Dictionary):
		return {"ok": false, "error": "missing_run"}

	# 校验和检查（防截断/篡改）
	var stored_sum := str(d.get("checksum", ""))
	if stored_sum == "":
		return {"ok": false, "error": "missing_checksum"}
	var body_check := d.duplicate(true)
	body_check.erase("checksum")
	var expected_sum := compute_checksum(body_check)
	if stored_sum != expected_sum:
		return {"ok": false, "error": "checksum_mismatch"}

	var run: Dictionary = d["run"]
	if bool(run.get("active", false)):
		if not (run.get("tug", null) is Dictionary):
			return {"ok": false, "error": "invalid_tug"}
		var tug_pos = run["tug"].get("pos", null)
		if not (tug_pos is Array and tug_pos.size() >= 2):
			return {"ok": false, "error": "invalid_tug_pos"}
		if float(run.get("hull", -1.0)) < 0.0 or float(run.get("time_left", -1.0)) < 0.0:
			return {"ok": false, "error": "invalid_run_numbers"}
		if not (run.get("pods", null) is Array and run.get("rocks", null) is Array and run.get("towed", null) is Array):
			return {"ok": false, "error": "invalid_entities"}

	return {"ok": true, "data": d}


func save_data(career: Dictionary, run_snapshot: Dictionary, save_type: String = "manual") -> Dictionary:
	last_error = ""
	var envelope := build_envelope(career, run_snapshot, save_type)
	var text := JSON.stringify(envelope)
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f == null:
		last_error = "io_write_failed"
		return {"ok": false, "error": last_error, "path": save_path}
	f.store_string(text)
	f.flush()
	f.close()
	last_save_type = save_type
	last_saved_unix = int(envelope.saved_at_unix)
	return {
		"ok": true,
		"path": save_path,
		"save_type": save_type,
		"saved_at_unix": last_saved_unix,
		"bytes": text.to_utf8_buffer().size(),
		"persistent": OS.is_userfs_persistent(),
		"data": envelope,
	}


func has_save() -> bool:
	return FileAccess.file_exists(save_path)


func load_data() -> Dictionary:
	last_error = ""
	if not FileAccess.file_exists(save_path):
		last_error = "not_found"
		return {"ok": false, "error": last_error}
	var f := FileAccess.open(save_path, FileAccess.READ)
	if f == null:
		last_error = "io_read_failed"
		return {"ok": false, "error": last_error}
	var text := f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(text) != OK or json.data == null:
		last_error = "parse_error"
		return {"ok": false, "error": last_error}
	var check := validate_envelope(json.data)
	if not check.ok:
		last_error = str(check.error)
		return check
	var data: Dictionary = check.data
	last_save_type = str(data.get("save_type", ""))
	last_saved_unix = int(data.get("saved_at_unix", 0))
	return {"ok": true, "data": data}


func delete_save() -> bool:
	if not FileAccess.file_exists(save_path):
		return true
	var abs_path := ProjectSettings.globalize_path(save_path)
	var err := DirAccess.remove_absolute(abs_path)
	return err == OK
