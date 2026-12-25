extends SceneTree

# M2-4 单元测试：scripts/settings_manager.gd
# 运行方式：godot --headless --path . -s res://scripts/test_settings_manager.gd

const SettingsManagerScript = preload("res://scripts/settings_manager.gd")

const TEST_SETTINGS_PATH := "user://test_driftcoil_settings_m2_4.json"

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
	_test_defaults_and_audio_bus_application()
	_test_keybind_rebind_conflict_swap_and_input_map()
	_test_persistence_roundtrip()
	_test_corrupted_file_fallback()

	# 清理临时测试文件
	if FileAccess.file_exists(TEST_SETTINGS_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SETTINGS_PATH))

	print("TEST_SETTINGS_MANAGER_SUMMARY passed=%d failed=%d" % [passed, failed])
	quit(0 if failed == 0 else 1)


func _action_has_key(action: String, keycode: int) -> bool:
	if not InputMap.has_action(action):
		return false
	for ev in InputMap.action_get_events(action):
		if ev is InputEventKey and (ev as InputEventKey).keycode == keycode:
			return true
	return false


func _test_defaults_and_audio_bus_application() -> void:
	var sm := SettingsManagerScript.new(TEST_SETTINGS_PATH)
	sm.apply_all()
	var master_idx := AudioServer.get_bus_index("Master")
	var sfx_idx := AudioServer.get_bus_index(SettingsManagerScript.SFX_BUS_NAME)
	_assert(master_idx >= 0 and sfx_idx >= 0, "audio_buses_master_and_sfx_exist")
	_assert(not AudioServer.is_bus_mute(master_idx) and not AudioServer.is_bus_mute(sfx_idx), "audio_buses_unmuted_by_default")

	# 调整主音量与音效音量，验证 AudioServer dB 真实变化
	sm.set_master_volume(0.5)
	sm.set_sfx_volume(0.4)
	_assert(absf(AudioServer.get_bus_volume_db(master_idx) - linear_to_db(0.5)) < 0.05, "master_volume_updates_audio_server_db")
	_assert(absf(AudioServer.get_bus_volume_db(sfx_idx) - linear_to_db(0.4)) < 0.05, "sfx_volume_updates_audio_server_db")

	# 静音生效
	sm.set_muted(true)
	_assert(AudioServer.is_bus_mute(master_idx) and AudioServer.is_bus_mute(sfx_idx), "mute_mutes_audio_buses")
	sm.set_muted(false)
	_assert(not AudioServer.is_bus_mute(master_idx), "unmute_restores_master_bus")


func _test_keybind_rebind_conflict_swap_and_input_map() -> void:
	var sm := SettingsManagerScript.new(TEST_SETTINGS_PATH)
	sm.apply_all()
	_assert(_action_has_key("launch_cable", KEY_SPACE), "default_launch_cable_is_space")
	_assert(_action_has_key("move_right", KEY_D) and _action_has_key("move_right", KEY_RIGHT), "default_move_right_has_d_and_arrow")

	# 改绑抛缆为 J，验证 InputMap 立即生效
	var r1 := sm.rebind_action("launch_cable", KEY_J)
	_assert(r1.ok and r1.key == "J", "rebind_launch_cable_to_j")
	_assert(_action_has_key("launch_cable", KEY_J) and not _action_has_key("launch_cable", KEY_SPACE), "input_map_updates_immediately_after_rebind")

	# 冲突自动互换：把 launch_cable 改绑为 Q（原 reel_in），reel_in 应自动换为 J
	var r2 := sm.rebind_action("launch_cable", KEY_Q)
	_assert(r2.ok and r2.swapped_with == "reel_in", "rebind_conflict_swaps_with_existing_action")
	_assert(_action_has_key("launch_cable", KEY_Q) and _action_has_key("reel_in", KEY_J), "swapped_actions_both_reflected_in_input_map")

	# 拒绝修饰键单独绑定
	var r_bad := sm.rebind_action("launch_cable", KEY_SHIFT)
	_assert(not r_bad.ok and r_bad.error == "modifier_key_not_allowed", "rejects_modifier_only_keybind")

	# 恢复默认
	sm.reset_defaults(true)
	_assert(_action_has_key("launch_cable", KEY_SPACE) and _action_has_key("reel_in", KEY_Q), "reset_defaults_restores_keybinds")


func _test_persistence_roundtrip() -> void:
	var sm := SettingsManagerScript.new(TEST_SETTINGS_PATH)
	sm.set_master_volume(0.6)
	sm.set_sfx_volume(0.35)
	sm.set_muted(true)
	sm.rebind_action("launch_cable", KEY_J)
	sm.rebind_action("move_right", KEY_L)
	var save_res := sm.save_settings()
	_assert(save_res.ok and int(save_res.bytes) > 40, "settings_save_writes_file")

	# 新实例加载并核验 AudioServer 与 InputMap
	var sm2 := SettingsManagerScript.new(TEST_SETTINGS_PATH)
	var load_res := sm2.load_settings()
	_assert(load_res.ok and not load_res.used_defaults, "settings_load_restores_saved_file")
	_assert(is_equal_approx(sm2.master_volume, 0.6) and is_equal_approx(sm2.sfx_volume, 0.35) and sm2.muted, "settings_volumes_and_mute_persisted")
	_assert(sm2.get_key_name("launch_cable") == "J" and sm2.get_key_name("move_right") == "L", "settings_keybinds_persisted")
	_assert(_action_has_key("launch_cable", KEY_J) and _action_has_key("move_right", KEY_L), "loaded_settings_applied_to_input_map")
	_assert(AudioServer.is_bus_mute(AudioServer.get_bus_index("Master")), "loaded_settings_applied_to_audio_server")


func _test_corrupted_file_fallback() -> void:
	var f := FileAccess.open(TEST_SETTINGS_PATH, FileAccess.WRITE)
	f.store_string("not valid json")
	f.close()
	var sm := SettingsManagerScript.new(TEST_SETTINGS_PATH)
	var res := sm.load_settings()
	_assert(not res.ok and res.used_defaults and is_equal_approx(sm.master_volume, 1.0), "corrupted_settings_falls_back_to_defaults")
	_assert(_action_has_key("launch_cable", KEY_SPACE), "fallback_restores_default_input_map")
