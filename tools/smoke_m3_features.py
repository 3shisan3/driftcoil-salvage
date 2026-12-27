"""M3-1 / M3-2 实际游戏内容、牵引站升级、路线切换、空间事件与存档恢复 Playwright 验收。"""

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


def wait_state(page, expr: str, timeout_ms: int = 25000) -> dict:
    js = "() => { const s = window.__driftcoil; return !!(s && (%s)); }" % expr
    page.wait_for_function(js, timeout=timeout_ms)
    return state_of(page)


def click_ui(page, key: str) -> None:
    s = state_of(page)
    pt = s["ui"][key]
    page.mouse.click(float(pt[0]), float(pt[1]))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--docs", default=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "docs"))
    parser.add_argument("--evidence-dir", default=r"E:\Dev\Games\ops\evidence")
    parser.add_argument("--date", default="20261227")
    args = parser.parse_args()

    os.makedirs(args.evidence_dir, exist_ok=True)
    m3_shot = os.path.join(args.evidence_dir, "driftcoil-salvage-%s-m3.png" % args.date)
    log_path = os.path.join(args.evidence_dir, "driftcoil-salvage-m3-%s.log" % args.date)

    lines = []
    failures = []
    log = lambda msg: (print(msg, flush=True), lines.append(msg))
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
                page.goto(base_url + "?autoplay=1", wait_until="domcontentloaded", timeout=30000)
                s = wait_state(page, "s.state === 'title' && s.title_visible", 30000)
                boot_s = time.time() - t0
                log("M3_BOOT: %.2fs pods=%s rocks=%s route=%s" % (
                    boot_s, s.get("pod_type_count"), s.get("rock_tier_count"), s.get("route_id")))
                check(boot_s <= 10.0, "启动超过 10s (%.2fs)" % boot_s)
                check(int(s.get("pod_type_count", 0)) >= 5, "货舱类型不足 5 种 (%s)" % s.get("pod_type_count"))
                check(int(s.get("rock_tier_count", 0)) >= 5, "碎星类型不足 5 种 (%s)" % s.get("rock_tier_count"))

                # 在标题页点击切换为「重载双拖」路线
                click_ui(page, "route_heavy")
                s = wait_state(page, "s.route_id === 'heavy'", 4000)
                log("M3_ROUTE: switched to route=%s" % s["route_id"])

                # 开始对局，等待牵引站升级至 Lv.2+ 且触发空间事件或进入中期阶段
                page.keyboard.press("Enter")
                s_prog = wait_state(
                    page,
                    "s.state === 'playing' && s.station_level >= 2 && s.quota >= 2 && (s.events_triggered >= 1 || s.phase_id !== 'early')",
                    45000,
                )
                log("M3_PLAY: quota=%d score=%d st_lv=%d energy=%d phase=%s event=%s ev_cnt=%d route=%s" % (
                    s_prog["quota"], s_prog["score"], s_prog["station_level"], s_prog["station_energy"],
                    s_prog["phase_id"], s_prog["active_event"], s_prog["events_triggered"], s_prog["route_id"]))
                page.screenshot(path=m3_shot)
                log("M3_SHOT: %s (%d B)" % (m3_shot, os.path.getsize(m3_shot)))
                check(os.path.getsize(m3_shot) > 20000, "M3 截图过小")

                # 立即暂停并 F5 手动存档，冻结 M3 状态
                page.keyboard.press("Escape")
                wait_state(page, "s.paused", 4000)
                page.keyboard.press("F5")
                s_saved = wait_state(page, "s.last_save_ok && s.has_active_save && s.save_type === 'manual'", 5000)
                saved_lv = s_saved["station_level"]
                saved_en = s_saved["station_energy"]
                saved_rt = s_saved["route_id"]
                saved_q = s_saved["quota"]
                saved_sc = s_saved["score"]
                log("M3_SAVE: lv=%d energy=%d route=%s quota=%d score=%d" % (
                    saved_lv, saved_en, saved_rt, saved_q, saved_sc))
                page.wait_for_timeout(1200)

                # 整页重载到非 autoplay 普通页面，点击「继续任务」校验 M3 状态精确恢复
                page.goto(base_url, wait_until="domcontentloaded", timeout=30000)
                wait_state(page, "s.state === 'title' && s.has_active_save", 30000)
                click_ui(page, "title_continue")
                s_res = wait_state(page, "s.state === 'playing' && !s.title_visible", 6000)
                log("M3_RESTORE: lv=%d energy=%d route=%s quota=%d score=%d phase=%s" % (
                    s_res["station_level"], s_res["station_energy"], s_res["route_id"],
                    s_res["quota"], s_res["score"], s_res["phase_id"]))
                check(s_res["station_level"] >= saved_lv and saved_lv >= 2, "M3 读档后牵引站等级未恢复")
                check(s_res["station_energy"] >= saved_en and saved_en >= 2, "M3 读档后牵引站能量未恢复")
                check(s_res["route_id"] == saved_rt, "M3 读档后战术路线未恢复 (%s != %s)" % (s_res["route_id"], saved_rt))
                check(s_res["quota"] >= saved_q and s_res["score"] >= saved_sc, "M3 读档后配额/得分未恢复")

                # 在对局中按 2 键切换为疾航路线，验证实时生效
                page.keyboard.press("2")
                s_sw = wait_state(page, "s.route_id === 'swift'", 4000)
                log("M3_INPLAY_ROUTE: switched to %s" % s_sw["route_id"])
                check(s_sw["route_id"] == "swift", "局内快捷键 2 切换路线失败")
            finally:
                browser.close()

        log("console_errors=%d page_errors=%d failed_requests=%d" % (
            len(console_errors), len(page_errors), len(failed_reqs)))
        check(not console_errors, "console_errors=%d" % len(console_errors))
        check(not page_errors, "page_errors=%d" % len(page_errors))
        check(not failed_reqs, "failed_reqs=%d" % len(failed_reqs))

        if failures:
            log("RESULT: FAIL")
            for f in failures:
                log("  FAIL: " + f)
        else:
            log("RESULT: PASS")
        with open(log_path, "w", encoding="utf-8") as fh:
            fh.write("\n".join(lines) + "\n")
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
