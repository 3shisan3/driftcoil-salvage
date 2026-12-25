"""M1-5 核心流程冒烟：标题 → 开始 → 抛缆/拖曳 → 胜利/失败 → 重开 → 暂停恢复。

本地起 http.server + Playwright 无头 Chromium 打开导出页，用 URL 测试参数（autoplay / round_time）
驱动真实游戏逻辑，校验状态机、键鼠输入、0 console error / 0 pageerror / 0 failed request，
并输出截图与日志。用完自动关闭浏览器与本地服务。
"""

import argparse
import json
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


def wait_state(page, expr: str, timeout_ms: int = 15000) -> dict:
    """expr 里可用 s 指代 window.__driftcoil。"""
    js = "() => { const s = window.__driftcoil; return !!(s && (%s)); }" % expr
    page.wait_for_function(js, timeout=timeout_ms)
    return state_of(page)


def log_line(lines, text):
    print(text, flush=True)
    lines.append(text)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--docs", default=os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "docs"))
    parser.add_argument("--evidence-dir", default=r"E:\Dev\Games\ops\evidence")
    parser.add_argument("--date", default="20261225")
    parser.add_argument("--wait-ms", type=int, default=800)
    args = parser.parse_args()

    os.makedirs(args.evidence_dir, exist_ok=True)
    main_shot = os.path.join(args.evidence_dir, "driftcoil-salvage-%s.png" % args.date)
    title_shot = os.path.join(args.evidence_dir, "driftcoil-salvage-%s-title.png" % args.date)
    pause_shot = os.path.join(args.evidence_dir, "driftcoil-salvage-%s-pause.png" % args.date)
    result_shot = os.path.join(args.evidence_dir, "driftcoil-salvage-%s-result.png" % args.date)
    loss_shot = os.path.join(args.evidence_dir, "driftcoil-salvage-%s-lost.png" % args.date)
    log_path = os.path.join(args.evidence_dir, "driftcoil-salvage-smoke-%s.log" % args.date)

    lines = []
    failures = []
    port = find_free_port()
    srv = subprocess.Popen(
        [sys.executable, "-m", "http.server", str(port), "--bind", "127.0.0.1", "--directory", args.docs],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )

    console_errors = []
    page_errors = []
    failed_reqs = []
    check = lambda cond, msg: (None if cond else failures.append(msg))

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

                # ============ 用例 A：自动试玩通关 → 结算 → 重开 → 暂停冻结/恢复 ============
                t0 = time.time()
                url_a = "http://127.0.0.1:%d/index.html?autoplay=1" % port
                log_line(lines, "A: open %s" % url_a)
                page.goto(url_a, wait_until="domcontentloaded", timeout=30000)
                s = wait_state(page, "s.state === 'title' && s.title_visible && s.round === 0", 30000)
                load_sec = time.time() - t0
                log_line(lines, "A: title ready in %.2fs state=%s round=%d" % (load_sec, s["state"], s["round"]))
                check(load_sec <= 10.0, "A: 启动到主菜单超过 10 秒 (%.2fs)" % load_sec)
                page.wait_for_timeout(400)
                page.screenshot(path=title_shot)
                log_line(lines, "A: screenshot %s (%d B)" % (title_shot, os.path.getsize(title_shot)))

                # 键盘 Enter 开始
                page.keyboard.press("Enter")
                s = wait_state(page, "s.state === 'playing' && s.round === 1 && !s.title_visible", 5000)
                log_line(lines, "A: Enter -> playing round=%d" % s["round"])
                page.wait_for_timeout(1300)
                page.screenshot(path=main_shot)
                sz = os.path.getsize(main_shot)
                log_line(lines, "A: gameplay screenshot %s (%d B)" % (main_shot, sz))
                check(sz > 20000, "A: 主截图小于 20KB (%d)" % sz)

                # 自动试玩等待通关
                t_win = time.time()
                s = wait_state(page, "s.state === 'won' && s.result_visible", 100000)
                log_line(lines, "A: won in %.1fs quota=%d score=%d hull=%.0f time_left=%.1f towed=%d" % (
                    time.time() - t_win, s["quota"], s["score"], s["hull"], s["time_left"], s["towed"]))
                check(s["quota"] == 5, "A: 胜利时配额不是 5 (%s)" % s["quota"])
                check(s["score"] >= 500, "A: 胜利时得分不足 500 (%s)" % s["score"])
                check(not s["pause_visible"], "A: 结算时暂停层仍可见")
                page.wait_for_timeout(300)
                page.screenshot(path=result_shot)
                log_line(lines, "A: result screenshot %s (%d B)" % (result_shot, os.path.getsize(result_shot)))

                # R 重开
                page.keyboard.press("r")
                s = wait_state(page, "s.state === 'playing' && s.round === 2 && s.quota === 0 && s.score === 0 && !s.result_visible", 5000)
                log_line(lines, "A: R -> playing round=%d quota=%d" % (s["round"], s["quota"]))

                # Esc 暂停，计时冻结
                page.keyboard.press("Escape")
                s = wait_state(page, "s.state === 'playing' && s.paused && s.pause_visible", 3000)
                t_frozen = s["time_left"]
                page.wait_for_timeout(700)
                s2 = state_of(page)
                log_line(lines, "A: paused time_left=%.2f -> %.2f" % (t_frozen, s2["time_left"]))
                check(s2["paused"] and abs(s2["time_left"] - t_frozen) < 0.02, "A: 暂停时计时仍在变化")
                page.screenshot(path=pause_shot)
                log_line(lines, "A: pause screenshot %s (%d B)" % (pause_shot, os.path.getsize(pause_shot)))
                page.keyboard.press("Escape")
                s = wait_state(page, "s.state === 'playing' && !s.paused && !s.pause_visible", 3000)
                page.wait_for_timeout(600)
                s3 = state_of(page)
                log_line(lines, "A: resumed time_left=%.2f -> %.2f" % (s["time_left"], s3["time_left"]))
                check(s3["time_left"] < s["time_left"] - 0.1, "A: 恢复后计时没有前进")

                # ============ 用例 B：鼠标开始 + 手动键鼠输入 + 超时失败 → 重开 → 暂停按钮 ============
                page2 = context.new_page()
                page2.on("console", lambda m: console_errors.append("[B] " + m.text) if m.type == "error" else None)
                page2.on("pageerror", lambda e: page_errors.append("[B] " + str(e)))
                page2.on("requestfailed", lambda r: failed_reqs.append((r.url, r.failure)))
                url_b = "http://127.0.0.1:%d/index.html?round_time=8" % port
                log_line(lines, "B: open %s" % url_b)
                page2.goto(url_b, wait_until="domcontentloaded", timeout=30000)
                wait_state(page2, "s.state === 'title' && s.title_visible", 30000)
                page2.wait_for_timeout(400)
                # 鼠标点击「开始任务」按钮（标题卡 290,96 + 按钮 210,372 中心）
                page2.mouse.click(640, 500)
                s = wait_state(page2, "s.state === 'playing' && s.round === 1", 5000)
                log_line(lines, "B: click start -> playing round=%d tug=(%.0f,%.0f)" % (s["round"], s["tug_x"], s["tug_y"]))
                x0 = s["tug_x"]

                # 空格抛缆：应挂上货舱（最多重试 4 次）
                hit_cable = False
                saw_cable = False
                for attempt in range(4):
                    page2.keyboard.press("Space")
                    for _ in range(16):
                        page2.wait_for_timeout(80)
                        st = state_of(page2)
                        if st and st["cable_active"]:
                            saw_cable = True
                        if st and st["towed"] >= 1:
                            hit_cable = True
                            log_line(lines, "B: Space -> cable_active=%s towed=%d (attempt %d)" % (st["cable_active"], st["towed"], attempt + 1))
                            break
                    if hit_cable:
                        break
                    page2.wait_for_timeout(300)
                if not saw_cable and hit_cable:
                    saw_cable = True
                check(saw_cable, "B: 按空格后没有观察到抛缆")
                check(hit_cable, "B: 抛缆后没有挂上货舱")

                # X 解缆：先测试 Q/E 收放缆，再按 X 解缆使挂缆数归零
                if hit_cable:
                    s_before_reel = state_of(page2)
                    r0 = s_before_reel.get("rope_len", 0.0)
                    page2.keyboard.down("e")
                    page2.wait_for_timeout(450)
                    page2.keyboard.up("e")
                    page2.wait_for_timeout(250)
                    r_ext = state_of(page2).get("rope_len", 0.0)
                    page2.keyboard.down("q")
                    page2.wait_for_timeout(450)
                    page2.keyboard.up("q")
                    page2.wait_for_timeout(250)
                    r_in = state_of(page2).get("rope_len", 0.0)
                    log_line(lines, "B: E/Q reel rope_len %.1f -> %.1f -> %.1f" % (r0, r_ext, r_in))
                    check(r_ext >= r0 and r_in < r_ext - 5.0, "B: Q/E 收放缆未生效 (%.1f -> %.1f -> %.1f)" % (r0, r_ext, r_in))

                    page2.keyboard.press("x")
                    s = wait_state(page2, "s.towed === 0", 2000)
                    log_line(lines, "B: X detach -> towed=%d hull_state=%s" % (s["towed"], s.get("hull_state", "")))
                    check(s["towed"] == 0, "B: 按 X 后没有解缆")
                    check(s.get("hull_state") in ("nominal", "damaged", "critical", "destroyed"), "B: 缺少 hull_state 状态")

                # 按住 D 约 0.7 秒，拖船应向右移动
                s_before = state_of(page2)
                x0 = s_before["tug_x"]
                page2.keyboard.down("d")
                page2.wait_for_timeout(700)
                page2.keyboard.up("d")
                page2.wait_for_timeout(300)
                s = state_of(page2)
                log_line(lines, "B: hold D tug_x %.0f -> %.0f" % (x0, s["tug_x"]))
                check(s["tug_x"] > x0 + 20.0, "B: 按 D 后拖船未向右移动 (%.0f -> %.0f)" % (x0, s["tug_x"]))

                # 等待超时失败（round_time=5）
                s = wait_state(page2, "s.state === 'lost' && s.result_visible", 15000)
                log_line(lines, "B: timeout lost quota=%d score=%d time_left=%.1f" % (s["quota"], s["score"], s["time_left"]))
                check(s["quota"] < 5, "B: 超时应判负")
                page2.screenshot(path=loss_shot)
                log_line(lines, "B: lost screenshot %s (%d B)" % (loss_shot, os.path.getsize(loss_shot)))

                # Enter 重开
                page2.keyboard.press("Enter")
                s = wait_state(page2, "s.state === 'playing' && s.round === 2 && s.quota === 0 && s.time_left > 7.0 && !s.result_visible", 5000)
                log_line(lines, "B: Enter -> playing round=%d tug_x=%.0f" % (s["round"], s["tug_x"]))
                check(abs(s["tug_x"] - 240.0) < 2.0, "B: 重开后拖船未回到起点 (%.0f)" % s["tug_x"])

                # 鼠标点右上角暂停按钮（1192,11 + 68x44 中心 = 1226,33）
                page2.mouse.click(1226, 33)
                s = wait_state(page2, "s.paused && s.pause_visible", 3000)
                log_line(lines, "B: click pause button -> paused=%s" % s["paused"])
                # 鼠标点「继续」按钮（暂停卡 400,158 + 按钮 110,156 中心）
                page2.mouse.click(640, 343)
                s = wait_state(page2, "!s.paused && !s.pause_visible && s.state === 'playing'", 3000)
                log_line(lines, "B: click continue -> paused=%s" % s["paused"])
            finally:
                browser.close()

        log_line(lines, "console_errors=%d page_errors=%d failed_requests=%d" % (len(console_errors), len(page_errors), len(failed_reqs)))
        for e in console_errors:
            log_line(lines, "  [console.error] " + e)
        for e in page_errors:
            log_line(lines, "  [pageerror] " + e)
        for u, f in failed_reqs:
            log_line(lines, "  [reqfailed] %s -> %s" % (u, f))
        check(not console_errors, "存在 console error: %d" % len(console_errors))
        check(not page_errors, "存在 pageerror: %d" % len(page_errors))
        check(not failed_reqs, "存在失败请求: %d" % len(failed_reqs))

        # 截图非空白检查
        try:
            from PIL import Image
            for shot in [main_shot, title_shot, pause_shot, result_shot, loss_shot]:
                im = Image.open(shot).convert("RGB")
                extrema = im.getextrema()
                spread = sum(hi - lo for lo, hi in extrema)
                log_line(lines, "image %s size=%dx%d spread=%d bytes=%d" % (
                    os.path.basename(shot), im.size[0], im.size[1], spread, os.path.getsize(shot)))
                check(spread > 60, "截图疑似空白: %s" % shot)
        except ImportError:
            log_line(lines, "PIL 不可用，跳过截图空白检查")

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
