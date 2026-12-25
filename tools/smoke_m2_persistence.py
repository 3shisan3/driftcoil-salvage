"""M2-3 / M2-4 / M2-5 Web 持久化、刷新恢复、设置生效与 60s 稳态验证。

覆盖：
1. M2-5：Web 导出包成功加载 res://data/game_config.json 且字段生效。
2. M2-3：手动存档 (F5 / 暂停按钮) + 自动存档 (交付/暂停) 写入 user:// (IndexedDB)，
   整页 reload() 刷新后点击「继续任务」恢复真实进度（配额/得分/拖船位置/时间）。
3. M2-4：设置界面调整主音量、音效音量、静音、改绑抛缆(J)与右移(L)，
   整页 reload() 后持久化保留，且新键位在实局中真实生效，恢复默认正常。
4. 手册 5 稳态：连续运行 >= 60 秒无崩溃，0 console error / 0 pageerror / 0 failed request。
"""

import argparse
import os
import socket
import subprocess
import sys
import time

from playwright.sync_api import sync_playwright


def find_free_port() -> int:
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def state_of(page):
    return page.evaluate("() => window.__driftcoil || null")


def wait_state(page, expr: str, timeout_ms: int = 20000) -> dict:
    js = "() => { const s = window.__driftcoil; return !!(s && (%s)); }" % expr
    page.wait_for_function(js, timeout=timeout_ms)
    return state_of(page)


def click_ui(page, key: str) -> None:
    s = state_of(page)
    pt = s["ui"][key]
    page.mouse.click(float(pt[0]), float(pt[1]))


def log_line(lines, text: str) -> None:
    print(text, flush=True)
    lines.append(text)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--docs", default=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "docs"))
    parser.add_argument("--evidence-dir", default=r"E:\Dev\Games\ops\evidence")
    parser.add_argument("--date", default="20261226")
    parser.add_argument("--soak-sec", type=float, default=61.0)
    args = parser.parse_args()

    os.makedirs(args.evidence_dir, exist_ok=True)
    settings_shot = os.path.join(args.evidence_dir, "driftcoil-salvage-%s-settings.png" % args.date)
    continue_shot = os.path.join(args.evidence_dir, "driftcoil-salvage-%s-continue.png" % args.date)
    log_path = os.path.join(args.evidence_dir, "driftcoil-salvage-m2-%s.log" % args.date)

    lines = []
    failures = []
    check = lambda cond, msg: (None if cond else failures.append(msg))

    port = find_free_port()
    srv = subprocess.Popen(
        [sys.executable, "-m", "http.server", str(port), "--bind", "127.0.0.1", "--directory", args.docs],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )

    console_errors = []
    page_errors = []
    failed_reqs = []

    try:
        for _ in range(50):
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                    break
            except OSError:
                time.sleep(0.1)

        with sync_playwright() as p:
            browser = p.chromium.launch(headless=True)
            try:
                context = browser.new_context(viewport={"width": 1280, "height": 720})
                page = context.new_page()
                page.on("console", lambda m: console_errors.append(m.text) if m.type == "error" else None)
                page.on("pageerror", lambda e: page_errors.append(str(e)))
                page.on("requestfailed", lambda r: failed_reqs.append((r.url, r.failure)))

                base_url = "http://127.0.0.1:%d/index.html" % port
                t0 = time.time()
                page.goto(base_url, wait_until="domcontentloaded", timeout=30000)
                s = wait_state(page, "s.state === 'title' && s.title_visible", 30000)
                boot_s = time.time() - t0
                log_line(lines, "BOOT: %.2fs config=%s v=%s userfs_persistent=%s" % (
                    boot_s, s.get("config_source"), s.get("config_version"), s.get("userfs_persistent")))
                check(boot_s <= 10.0, "启动到主菜单超过 10s (%.2fs)" % boot_s)
                check(s.get("config_source") == "res://data/game_config.json", "M2-5: 未从 data/game_config.json 加载 (%s)" % s.get("config_source"))
                check(s.get("config_version") == 1 and s.get("quota_goal") == 5 and s.get("max_tow") == 2, "M2-5: 配置参数不匹配")
                check(bool(s.get("userfs_persistent")), "M2-3: Web userfs_persistent 为 false")

                # ============ 测试 1：M2-3 手动存档 + 刷新后恢复真实进度 ============
                page.keyboard.press("Enter")
                s = wait_state(page, "s.state === 'playing' && s.round === 1", 5000)
                page.keyboard.down("d")
                page.wait_for_timeout(900)
                page.keyboard.up("d")
                page.wait_for_timeout(300)
                s_pre_save = state_of(page)
                log_line(lines, "SAVE1: moved tug_x=%.1f time_left=%.2f" % (s_pre_save["tug_x"], s_pre_save["time_left"]))
                check(s_pre_save["tug_x"] > 310.0, "SAVE1: 拖船未能向右移动 (%.1f)" % s_pre_save["tug_x"])

                # 按 F5 手动存档
                page.keyboard.press("F5")
                s_saved = wait_state(page, "s.last_save_ok && s.has_active_save && s.save_type === 'manual'", 5000)
                saved_x = s_saved["tug_x"]
                saved_tl = s_saved["time_left"]
                log_line(lines, "SAVE1: F5 manual save ok tug_x=%.1f time_left=%.2f" % (saved_x, saved_tl))
                # 等待 Emscripten IDBFS 同步落盘至 IndexedDB
                page.wait_for_timeout(1200)
                idb_names = page.evaluate("""async () => {
                    if (!indexedDB.databases) return [];
                    const dbs = await indexedDB.databases();
                    return dbs.map(d => d.name);
                }""")
                log_line(lines, "SAVE1: IndexedDB databases=%s" % idb_names)
                check(any("userfs" in str(n).lower() for n in idb_names), "M2-3: IndexedDB 未发现 Godot /userfs 库 (%s)" % idb_names)

                # 整页刷新验证
                page.reload(wait_until="domcontentloaded", timeout=30000)
                s_after_reload = wait_state(page, "s.state === 'title' && s.title_visible", 30000)
                log_line(lines, "SAVE1: after reload has_save=%s has_active_save=%s save_type=%s" % (
                    s_after_reload["has_save"], s_after_reload["has_active_save"], s_after_reload["save_type"]))
                check(s_after_reload["has_active_save"], "M2-3: 刷新后未检测到可继续存档")
                page.wait_for_timeout(300)
                page.screenshot(path=continue_shot)
                log_line(lines, "SAVE1: title-with-continue screenshot %s (%d B)" % (continue_shot, os.path.getsize(continue_shot)))

                # 点击「继续任务」恢复真实对局
                click_ui(page, "title_continue")
                s_resumed = wait_state(page, "s.state === 'playing' && !s.title_visible", 5000)
                log_line(lines, "SAVE1: resumed tug_x=%.1f (saved %.1f) time_left=%.2f (saved %.2f)" % (
                    s_resumed["tug_x"], saved_x, s_resumed["time_left"], saved_tl))
                check(abs(s_resumed["tug_x"] - saved_x) < 40.0 and s_resumed["tug_x"] > 300.0,
                      "M2-3: 读档后拖船位置未恢复 (got=%.1f saved=%.1f)" % (s_resumed["tug_x"], saved_x))
                check(s_resumed["time_left"] <= saved_tl + 0.3 and s_resumed["time_left"] < 89.2,
                      "M2-3: 读档后剩余时间未恢复 (got=%.2f saved=%.2f)" % (s_resumed["time_left"], saved_tl))

                # ============ 测试 2：M2-3 自动存档（交付 + 暂停）+ 刷新恢复真实配额/分数 ============
                page.goto(base_url + "?autoplay=1&start=1", wait_until="domcontentloaded", timeout=30000)
                s_deliv = wait_state(page, "s.state === 'playing' && s.quota >= 1 && s.score >= 100", 30000)
                # 暂停触发自动存档冻结
                page.keyboard.press("Escape")
                wait_state(page, "s.paused && s.has_active_save && s.save_type === 'auto'", 5000)
                page.wait_for_timeout(250)
                s_pause_auto = state_of(page)
                auto_q = s_pause_auto["quota"]
                auto_sc = s_pause_auto["score"]
                log_line(lines, "SAVE2: auto-save on delivery/pause quota=%d score=%d" % (auto_q, auto_sc))
                page.wait_for_timeout(1200)

                # 切回普通页面刷新并续玩，核对配额与分数未丢（若恢复瞬间二号拖曳舱紧邻牵引站可能紧接连交）
                page.goto(base_url, wait_until="domcontentloaded", timeout=30000)
                wait_state(page, "s.state === 'title' && s.has_active_save", 30000)
                click_ui(page, "title_continue")
                s_resumed2 = wait_state(page, "s.state === 'playing'", 5000)
                log_line(lines, "SAVE2: resumed after reload quota=%d (saved %d) score=%d (saved %d)" % (
                    s_resumed2["quota"], auto_q, s_resumed2["score"], auto_sc))
                check(auto_q >= 1 and s_resumed2["quota"] >= auto_q and s_resumed2["score"] >= auto_sc,
                      "M2-3: 自动存档刷新恢复配额/分数不一致")

                # ============ 测试 3：M2-4 设置（音量、静音、改绑键位）持久化 + 实际生效 ============
                page.goto(base_url, wait_until="domcontentloaded", timeout=30000)
                wait_state(page, "s.state === 'title' && s.title_visible", 30000)
                click_ui(page, "title_settings")
                wait_state(page, "s.settings_visible", 3000)
                page.wait_for_timeout(300)
                page.screenshot(path=settings_shot)
                log_line(lines, "SET: settings screenshot %s (%d B)" % (settings_shot, os.path.getsize(settings_shot)))

                # 主音量 -20% (1.0 -> 0.8)，音效 -20% (0.85 -> 0.65)，切换静音
                click_ui(page, "master_dec")
                page.wait_for_timeout(120)
                click_ui(page, "master_dec")
                page.wait_for_timeout(120)
                click_ui(page, "sfx_dec")
                page.wait_for_timeout(120)
                click_ui(page, "sfx_dec")
                page.wait_for_timeout(120)
                click_ui(page, "mute")
                page.wait_for_timeout(150)

                # 改绑 launch_cable -> J，move_right -> L
                click_ui(page, "bind_launch_cable")
                wait_state(page, "s.rebinding_action === 'launch_cable'", 2000)
                page.keyboard.press("j")
                wait_state(page, "s.rebinding_action === '' && s.keybinds.launch_cable === 'J'", 3000)

                click_ui(page, "bind_move_right")
                wait_state(page, "s.rebinding_action === 'move_right'", 2000)
                page.keyboard.press("l")
                s_set = wait_state(page, "s.rebinding_action === '' && s.keybinds.move_right === 'L'", 3000)
                log_line(lines, "SET: configured master=%.2f sfx=%.2f muted=%s cable=%s right=%s" % (
                    s_set["master_volume"], s_set["sfx_volume"], s_set["muted"],
                    s_set["keybinds"]["launch_cable"], s_set["keybinds"]["move_right"]))

                click_ui(page, "settings_close")
                wait_state(page, "!s.settings_visible && s.title_visible", 3000)
                page.wait_for_timeout(1200)

                # 整页刷新核对设置持久化
                page.reload(wait_until="domcontentloaded", timeout=30000)
                s_set_reload = wait_state(page, "s.state === 'title' && s.title_visible", 30000)
                log_line(lines, "SET: after reload master=%.2f sfx=%.2f muted=%s cable=%s right=%s" % (
                    s_set_reload["master_volume"], s_set_reload["sfx_volume"], s_set_reload["muted"],
                    s_set_reload["keybinds"]["launch_cable"], s_set_reload["keybinds"]["move_right"]))
                check(abs(s_set_reload["master_volume"] - 0.8) < 0.02, "M2-4: 主音量未持久化")
                check(abs(s_set_reload["sfx_volume"] - 0.65) < 0.02, "M2-4: 音效音量未持久化")
                check(bool(s_set_reload["muted"]), "M2-4: 静音未持久化")
                check(s_set_reload["keybinds"]["launch_cable"] == "J", "M2-4: 抛缆键位未持久化")
                check(s_set_reload["keybinds"]["move_right"] == "L", "M2-4: 右移键位未持久化")

                # 进入对局验证改绑后的 L 右移与 J 抛缆真实生效，而旧 Space 不再抛缆
                page.keyboard.press("Enter")
                s_play = wait_state(page, "s.state === 'playing'", 5000)
                x_before = s_play["tug_x"]
                page.keyboard.down("l")
                page.wait_for_timeout(700)
                page.keyboard.up("l")
                page.wait_for_timeout(250)
                s_after_l = state_of(page)
                log_line(lines, "SET: hold rebound L tug_x %.1f -> %.1f" % (x_before, s_after_l["tug_x"]))
                check(s_after_l["tug_x"] > x_before + 20.0, "M2-4: 改绑后的 L 右移未生效")

                # 按旧 Space 应无抛缆
                page.keyboard.press("Space")
                page.wait_for_timeout(120)
                s_old_space = state_of(page)
                check(not s_old_space["cable_active"] and s_old_space["towed"] == 0, "M2-4: 旧键 Space 仍触发了抛缆")

                # 按新 J 应触发抛缆
                page.keyboard.press("j")
                saw_j_cable = False
                for _ in range(12):
                    page.wait_for_timeout(60)
                    st = state_of(page)
                    if st and (st["cable_active"] or st["towed"] >= 1):
                        saw_j_cable = True
                        break
                log_line(lines, "SET: press rebound J saw_cable=%s" % saw_j_cable)
                check(saw_j_cable, "M2-4: 改绑后的 J 抛缆未生效")

                # 暂停 -> 打开设置 -> 恢复默认 -> 验证复原
                page.keyboard.press("Escape")
                wait_state(page, "s.pause_visible", 3000)
                click_ui(page, "pause_settings")
                wait_state(page, "s.settings_visible", 3000)
                click_ui(page, "settings_reset")
                s_rst = wait_state(page, "s.keybinds.launch_cable === 'Space' && !s.muted && Math.abs(s.master_volume - 1.0) < 0.02", 3000)
                log_line(lines, "SET: reset defaults ok cable=%s master=%.2f muted=%s" % (
                    s_rst["keybinds"]["launch_cable"], s_rst["master_volume"], s_rst["muted"]))
                click_ui(page, "settings_close")
                wait_state(page, "!s.settings_visible && s.pause_visible", 3000)

                # ============ 测试 4：60 秒连续稳态运行（手册 5） ============
                soak_page = context.new_page()
                soak_page.on("console", lambda m: console_errors.append("[soak] " + m.text) if m.type == "error" else None)
                soak_page.on("pageerror", lambda e: page_errors.append("[soak] " + str(e)))
                soak_page.on("requestfailed", lambda r: failed_reqs.append((r.url, r.failure)))
                soak_page.goto(base_url + "?autoplay=1&start=1", wait_until="domcontentloaded", timeout=30000)
                wait_state(soak_page, "s.state === 'playing'", 30000)
                t_soak = time.time()
                rounds_done = 0
                last_round_counted = 0
                while time.time() - t_soak < args.soak_sec:
                    soak_page.wait_for_timeout(600)
                    st = state_of(soak_page)
                    if st and st["state"] in ("won", "lost"):
                        if st["round"] != last_round_counted:
                            rounds_done += 1
                            last_round_counted = st["round"]
                        soak_page.keyboard.press("Enter")
                soak_elapsed = time.time() - t_soak
                s_end = state_of(soak_page)
                log_line(lines, "SOAK: %.1fs completed rounds=%d final_state=%s career_best=%d career_wins=%d" % (
                    soak_elapsed, rounds_done, s_end["state"] if s_end else "none",
                    s_end.get("career_best_score", 0) if s_end else 0,
                    s_end.get("career_rounds_won", 0) if s_end else 0))
                check(soak_elapsed >= 60.0, "稳态运行不足 60 秒 (%.1fs)" % soak_elapsed)
                check(rounds_done >= 1, "稳态期间未能完成至少 1 局")
            finally:
                browser.close()

        log_line(lines, "console_errors=%d page_errors=%d failed_requests=%d" % (
            len(console_errors), len(page_errors), len(failed_reqs)))
        for e in console_errors:
            log_line(lines, "  [console.error] " + e)
        for e in page_errors:
            log_line(lines, "  [pageerror] " + e)
        for u, f in failed_reqs:
            log_line(lines, "  [reqfailed] %s -> %s" % (u, f))

        check(not console_errors, "存在 console error: %d" % len(console_errors))
        check(not page_errors, "存在 pageerror: %d" % len(page_errors))
        check(not failed_reqs, "存在失败请求: %d" % len(failed_reqs))

        if failures:
            log_line(lines, "RESULT: FAIL")
            for f in failures:
                log_line(lines, "  FAIL: " + f)
        else:
            log_line(lines, "RESULT: PASS")

        with open(log_path, "w", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")
        print("log saved: %s" % log_path)
        return 1 if failures else 0
    finally:
        srv.terminate()
        try:
            srv.wait(timeout=5)
        except subprocess.TimeoutExpired:
            srv.kill()
            srv.wait()


if __name__ == "__main__":
    raise SystemExit(main())
