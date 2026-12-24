"""Local HTTP + Playwright headless Chromium smoke check for Godot Web export."""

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


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--docs", default=os.path.join(os.path.dirname(__file__), "docs"))
    parser.add_argument("--screenshot", required=True)
    parser.add_argument("--wait-ms", type=int, default=2000)
    args = parser.parse_args()

    os.makedirs(os.path.dirname(os.path.abspath(args.screenshot)), exist_ok=True)
    port = find_free_port()

    srv = subprocess.Popen(
        [
            sys.executable,
            "-m",
            "http.server",
            str(port),
            "--bind",
            "127.0.0.1",
            "--directory",
            args.docs,
        ],
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )

    try:
        for _ in range(50):
            try:
                with socket.create_connection(("127.0.0.1", port), timeout=0.2):
                    break
            except OSError:
                time.sleep(0.1)

        console_msgs = []
        console_errors = []
        page_errors = []
        failed_reqs = []

        with sync_playwright() as p:
            browser = p.chromium.launch(headless=True)
            try:
                context = browser.new_context(viewport={"width": 1280, "height": 720})
                page = context.new_page()
                page.on(
                    "console",
                    lambda m: (
                        console_msgs.append((m.type, m.text)),
                        console_errors.append(m.text) if m.type == "error" else None,
                    ),
                )
                page.on("pageerror", lambda e: page_errors.append(str(e)))
                page.on("requestfailed", lambda r: failed_reqs.append((r.url, r.failure)))

                url = f"http://127.0.0.1:{port}/index.html"
                print(f"Opening: {url}")
                resp = page.goto(url, wait_until="domcontentloaded", timeout=30000)
                print(f"HTTP status: {resp.status if resp else None}")

                # Godot removes #status from the DOM once engine.startGame() resolves.
                page.wait_for_function(
                    "() => !document.getElementById('status')",
                    timeout=30000,
                )
                page.wait_for_timeout(args.wait_ms)
                page.screenshot(path=args.screenshot)
            finally:
                browser.close()

        print(f"Console messages ({len(console_msgs)}):")
        for t, txt in console_msgs:
            print(f"  [{t}] {txt}")
        print(f"Console errors: {len(console_errors)}")
        print(f"Page errors: {len(page_errors)}")
        for e in page_errors:
            print(f"  [pageerror] {e}")
        print(f"Failed requests: {len(failed_reqs)}")
        for u, f in failed_reqs:
            print(f"  [reqfailed] {u} -> {f}")
        sz = os.path.getsize(args.screenshot)
        print(f"Screenshot: {args.screenshot} ({sz} bytes)")

        if console_errors or page_errors or failed_reqs:
            return 1
        return 0
    finally:
        srv.terminate()
        try:
            srv.wait(timeout=5)
        except subprocess.TimeoutExpired:
            srv.kill()
            srv.wait()


if __name__ == "__main__":
    raise SystemExit(main())
