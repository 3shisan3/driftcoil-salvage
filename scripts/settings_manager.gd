class_name SettingsManager
extends RefCounted

# 碎星牵引站 · M2-4 设置与输入（键位、音量）持久化模块
# 管理主音量/音效音量/静音与核心键位映射，写入 user://driftcoil_settings.json，
# 并实时同步至 Godot AudioServer 与 InputMap。

const SETTINGS_VERSION := 1
const DEFAULT_SETTINGS_PATH := "user://driftcoil_settings.json"
const SFX_BUS_NAME := "SFX"

const ACTION_ORDER := [
	"move_up",
	"move_down",
	"move_left",
	"move_right",
	"launch_cable",
	"reel_in",
	"reel_out",
	"detach",
	"restart",
	"quick_save",
	"quick_load",
	"pause",
]

const ACTION_LABELS := {
	"move_up": "上移推进",
	"move_down": "下移推进",
	"move_left": "左移推进",
	"move_right": "右移推进",
	"launch_cable": "抛缆",
	"reel_in": "收缆",
	"reel_out": "放缆",
	"detach": "解缆",
	"restart": "重开本局",
	"quick_save": "快捷存档",
	"quick_load": "快捷读档",
	"pause": "暂停/继续",
}

const DEFAULT_KEYBINDS := {
	"move_up": KEY_W,
	"move_down": KEY_S,
	"move_left": KEY_A,
	"move_right": KEY_D,
	"launch_cable": KEY_SPACE,
	"reel_in": KEY_Q,
	"reel_out": KEY_E,
	"detach": KEY_X,
	"restart": KEY_R,
	"quick_save": KEY_F5,
	"quick_load": KEY_F9,
	"pause": KEY_ESCAPE,
}

const SECONDARY_KEYBINDS := {
	"move_up": [KEY_UP],
	"move_down": [KEY_DOWN],
	"move_left": [KEY_LEFT],
	"move_right": [KEY_RIGHT],
}

var settings_path: String = DEFAULT_SETTINGS_PATH
var master_volume: float = 1.0
var sfx_volume: float = 0.85
var muted: bool = false
var keybinds: Dictionary = {}
var last_error: String = ""


func _init(custom_path: String = DEFAULT_SETTINGS_PATH) -> void:
	if custom_path != "":
		settings_path = custom_path
	reset_defaults(false)


func reset_defaults(apply_now: bool = true) -> void:
	master_volume = 1.0
	sfx_volume = 0.85
	muted = false
	keybinds = DEFAULT_KEYBINDS.duplicate(true)
	if apply_now:
		apply_all()


func set_master_volume(val: float) -> void:
	master_volume = clampf(snappedf(val, 0.05), 0.0, 1.0)
	apply_audio()


func set_sfx_volume(val: float) -> void:
	sfx_volume = clampf(snappedf(val, 0.05), 0.0, 1.0)
	apply_audio()


func set_muted(val: bool) -> void:
	muted = val
	apply_audio()


func toggle_muted() -> bool:
	muted = not muted
	apply_audio()
	return muted


func get_key_for_action(action: String) -> int:
	return int(keybinds.get(action, DEFAULT_KEYBINDS.get(action, KEY_NONE)))


func get_key_name(action: String) -> String:
	var code := get_key_for_action(action)
	if code == KEY_SPACE:
		return "Space"
	if code == KEY_ESCAPE:
		return "Esc"
	var text := OS.get_keycode_string(code)
	return text if text != "" else "?"


func get_keybind_strings() -> Dictionary:
	var out := {}
	for act in ACTION_ORDER:
		out[act] = get_key_name(act)
	return out


func rebind_action(action: String, new_keycode: int) -> Dictionary:
	if not DEFAULT_KEYBINDS.has(action):
		return {"ok": false, "error": "unknown_action"}
	if new_keycode <= 0 or new_keycode == KEY_UNKNOWN:
		return {"ok": false, "error": "invalid_key"}
	if new_keycode == KEY_SHIFT or new_keycode == KEY_CTRL or new_keycode == KEY_ALT or new_keycode == KEY_META:
		return {"ok": false, "error": "modifier_key_not_allowed"}

	var prev_key: int = get_key_for_action(action)
	var swapped_with := ""
	for other in ACTION_ORDER:
		if other != action and int(keybinds.get(other, KEY_NONE)) == new_keycode:
			keybinds[other] = prev_key
			swapped_with = other
			break
	keybinds[action] = new_keycode
	apply_input_map()
	return {
		"ok": true,
		"action": action,
		"key": get_key_name(action),
		"swapped_with": swapped_with,
	}


func ensure_sfx_bus() -> int:
	var idx := AudioServer.get_bus_index(SFX_BUS_NAME)
	if idx == -1:
		var count := AudioServer.get_bus_count()
		AudioServer.add_bus(count)
		idx = count
		AudioServer.set_bus_name(idx, SFX_BUS_NAME)
		AudioServer.set_bus_send(idx, "Master")
	return idx


func apply_audio() -> void:
	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		AudioServer.set_bus_mute(master_idx, muted or master_volume <= 0.001)
		AudioServer.set_bus_volume_db(master_idx, _linear_to_bus_db(master_volume))
	var sfx_idx := ensure_sfx_bus()
	if sfx_idx >= 0:
		AudioServer.set_bus_mute(sfx_idx, muted or sfx_volume <= 0.001)
		AudioServer.set_bus_volume_db(sfx_idx, _linear_to_bus_db(sfx_volume))


func _linear_to_bus_db(linear_val: float) -> float:
	if linear_val <= 0.001:
		return -80.0
	return linear_to_db(clampf(linear_val, 0.001, 1.0))


func apply_input_map() -> void:
	var primary_used := {}
	for act in ACTION_ORDER:
		primary_used[get_key_for_action(act)] = act

	for act in ACTION_ORDER:
		if not InputMap.has_action(act):
			InputMap.add_action(act)
		else:
			InputMap.action_erase_events(act)

		var primary_ev := InputEventKey.new()
		primary_ev.keycode = get_key_for_action(act)
		InputMap.action_add_event(act, primary_ev)

		if SECONDARY_KEYBINDS.has(act):
			for sec_code in SECONDARY_KEYBINDS[act]:
				# 如果某个次键已被玩家显式改绑给其他动作，则不再重复占用
				if primary_used.has(sec_code) and primary_used[sec_code] != act:
					continue
				var sec_ev := InputEventKey.new()
				sec_ev.keycode = int(sec_code)
				InputMap.action_add_event(act, sec_ev)


func apply_all() -> void:
	apply_audio()
	apply_input_map()


func to_dict() -> Dictionary:
	var kb_str := {}
	for act in ACTION_ORDER:
		kb_str[act] = OS.get_keycode_string(get_key_for_action(act))
	return {
		"version": SETTINGS_VERSION,
		"audio": {
			"master_volume": master_volume,
			"sfx_volume": sfx_volume,
			"muted": muted,
		},
		"keybinds": kb_str,
	}


func from_dict(data) -> Dictionary:
	if not (data is Dictionary):
		return {"ok": false, "error": "invalid_structure"}
	var ver := int(data.get("version", 0))
	if ver <= 0 or ver > SETTINGS_VERSION:
		return {"ok": false, "error": "unsupported_version", "version": ver}

	reset_defaults(false)
	if data.has("audio") and data["audio"] is Dictionary:
		var a: Dictionary = data["audio"]
		master_volume = clampf(float(a.get("master_volume", 1.0)), 0.0, 1.0)
		sfx_volume = clampf(float(a.get("sfx_volume", 0.85)), 0.0, 1.0)
		muted = bool(a.get("muted", false))

	if data.has("keybinds") and data["keybinds"] is Dictionary:
		var kb: Dictionary = data["keybinds"]
		for act in ACTION_ORDER:
			if kb.has(act):
				var raw_k = kb[act]
				var parsed_code := KEY_NONE
				if raw_k is String:
					parsed_code = OS.find_keycode_from_string(raw_k)
				elif raw_k is int or raw_k is float:
					parsed_code = int(raw_k)
				if parsed_code > 0 and parsed_code != KEY_UNKNOWN:
					keybinds[act] = parsed_code

	apply_all()
	return {"ok": true}


func save_settings() -> Dictionary:
	last_error = ""
	var text := JSON.stringify(to_dict())
	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	if f == null:
		last_error = "io_write_failed"
		return {"ok": false, "error": last_error, "path": settings_path}
	f.store_string(text)
	f.flush()
	f.close()
	return {
		"ok": true,
		"path": settings_path,
		"bytes": text.to_utf8_buffer().size(),
		"persistent": OS.is_userfs_persistent(),
	}


func load_settings() -> Dictionary:
	last_error = ""
	if not FileAccess.file_exists(settings_path):
		reset_defaults(true)
		return {"ok": false, "error": "not_found", "used_defaults": true}
	var f := FileAccess.open(settings_path, FileAccess.READ)
	if f == null:
		last_error = "io_read_failed"
		reset_defaults(true)
		return {"ok": false, "error": last_error, "used_defaults": true}
	var text := f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(text) != OK or json.data == null:
		last_error = "parse_error"
		reset_defaults(true)
		return {"ok": false, "error": last_error, "used_defaults": true}
	var res := from_dict(json.data)
	if not res.ok:
		last_error = str(res.error)
		reset_defaults(true)
		return {"ok": false, "error": last_error, "used_defaults": true}
	return {"ok": true, "used_defaults": false}
