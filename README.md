# 碎星牵引站

驾驶拖船在碎星带抛缆回收漂流货舱，限时内未达配额或船体破损归零即失败。

> 项目 ID：`driftcoil-salvage` · C 轨大型长周期项目 · 技术栈：Godot 4.7.2 + GDScript (2D, Web + Windows)

## 玩法

- 目标：90 秒内用拖船抛缆回收 5 个漂流货舱并拖回右上角「牵引站」。
- 核心循环：标题界面开始任务 → 驾驶拖船靠近货舱 → 空格抛缆勾住货舱 → 拖回牵引站交付 +100 分 → 继续回收下一批；途中避开漂移碎星。
- 失败/胜利条件：配额达到 5 个即胜利；计时归零仍未达配额或船体耐久归零即失败；结算后可重开或返回标题。
- 手感要点：拖船惯性加速/滑行，船头跟随速度方向；货舱挂在缆绳末端按张力牵引（松弛时缆绳下垂、绷紧时变红并显示张力百分比），拖曳越多加速越慢；货舱撞上碎星会崩断缆绳，可按 X 主动解缆。

当前进度：M0 立项骨架、M1 核心玩法垂直切片已完成（核心操作手感、开始→结算→重开闭环、HUD/暂停/结算 UI、真实素材美术音效、核心流程自动化冒烟）。下一里程碑 M2 系统完整度。

## 操作

| 输入 | 行为 |
|---|---|
| WASD / 方向键 | 推进拖船（带惯性，船头跟随移动方向） |
| 空格 | 向船头方向抛缆；命中货舱即挂上拖缆（最多同时拖 2 个）；标题/结算界面开始或重开 |
| X | 解开最近挂上的缆绳（拖曳满载或缠礁时先解缆） |
| Esc | 暂停 / 继续；结算界面返回标题 |
| R | 重新开始本局 |
| Enter | 标题界面开始任务 / 结算界面再来一局 |
| 鼠标 / 触摸 | 标题「开始任务」、右上角暂停按钮、暂停/结算面板按钮 |

## 构建与导出

```bash
# 本地 headless 自检（退出码 0、无脚本错误）
"D:\Dev\Godot\godot.cmd" --headless --path . --quit-after 300

# 首次导入资产（新增/替换素材后执行）
"D:\Dev\Godot\godot.cmd" --headless --path . --import

# Web 导出（产物提交到 docs/，Pages 源为 main + /docs）
"D:\Dev\Godot\godot.cmd" --headless --path . --export-release "Web"

# 或使用一键脚本（导入 + 导出）
scripts\build_web.cmd
```

- 导出配置：`export_presets.cfg` 的 `Web` preset（`variant/thread_support=false`、`progressive_web_app/ensure_cross_origin_isolation_headers=false`、`html/export_icon=true`、`export_path=docs/index.html`）；渲染器 `gl_compatibility`；`docs/.gdignore` 防止二次导入回扫产物。
- 本地冒烟（自动挑空闲端口起 `http.server` + Playwright 无头 Chromium，校验 0 console error / 0 pageerror / 0 failed request 并截图）：

```bash
# 基础冒烟（加载页面 + 截图）
python tools\smoke_check.py --docs docs --screenshot "E:\Dev\Games\ops\evidence\driftcoil-salvage-YYYYMMDD.png"

# M1-5 核心流程冒烟：标题→开始→抛缆/拖曳/解缆→通关→重开→暂停冻结/恢复；超时失败→重开→鼠标暂停/继续
python tools\smoke_flow.py --docs docs --date YYYYMMDD
```

- 测试钩子（仅测试用，不影响正常游玩）：URL 查询参数 `?autoplay=1`（内置自动试玩）、`?start=1`（跳过标题）、`?round_time=8`（改本局时长）；命令行用户参数 `-- --autoplay --start --auto-quit --sim-log --round-time=8`（headless 自检，`DRIFTCOIL_RESULT` 输出结果）。Web 端会把状态写入 `window.__driftcoil` 供冒烟脚本断言。

- 引擎：Godot 4.7.2（工具链见 `E:\Dev\Games\ops\toolchain.json`，导出模板 `%APPDATA%\Godot\export_templates\4.7.2.stable`）
- 线上：https://3shisan3.github.io/driftcoil-salvage/
- 健康检查：在 `E:\Dev\Games` 下运行 `python ops\check_health.py`

## 目录结构

| 路径 | 说明 |
|---|---|
| `project.godot` / `main.tscn` | 项目配置与主场景 |
| `scripts/main.gd` | 主循环：状态机、拖船惯性、缆绳/张力拖曳、解缆、碎星、配额/船体/计时、HUD/暂停/结算 UI 与自动试玩 |
| `scripts/build_web.cmd` | 一键导入 + Web 导出到 `docs/` |
| `tools/smoke_check.py` | 本地 HTTP + Playwright 基础冒烟脚本 |
| `tools/smoke_flow.py` | 核心流程冒烟：开始→通关/失败→重开→暂停恢复，0 报错并截图 |
| `assets/sprites/` `assets/ui/` `assets/icons/` `assets/audio/` `assets/fonts/` | 真实素材（Kenney Sci-Fi RTS / UI Pack / Game Icons / Interface Sounds，CC0；Noto Sans SC OFL） |
| `docs/` | Web 导出产物（GitHub Pages 源） |
| `PLAN.md` / `status.json` / `LICENSES.md` | 里程碑计划、进度状态、许可清单 |

## 许可

代码与素材许可清单见 [LICENSES.md](LICENSES.md)。仅接受原创或 MIT / Apache-2.0 / CC0 / CC-BY / OFL 等可商用许可。
