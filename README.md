# 碎星牵引站

驾驶拖船在碎星带抛缆回收漂流货舱，限时内未达配额或船体破损归零即失败。

> 项目 ID：`driftcoil-salvage` · C 轨大型长周期项目 · 技术栈：Godot 4.7.2 + GDScript (2D, Web + Windows)

## 玩法

- 目标：90 秒内用拖船抛缆回收 5 个漂流货舱并拖回右上角「牵引站」。
- 核心循环：标题界面开始任务 → 驾驶拖船靠近货舱 → 空格抛缆勾住货舱 → 拖回牵引站交付 +100 分 → 继续回收下一批；途中避开漂移碎星。
- 失败/胜利条件：配额达到 5 个即胜利；计时归零仍未达配额或船体耐久归零即失败；结算后可重开或返回标题。
- 手感要点：拖船惯性加速/滑行，船头跟随速度方向；货舱挂在缆绳末端按张力牵引（松弛时缆绳下垂、绷紧时变红并显示张力百分比），拖曳越多加速越慢；货舱撞上碎星会崩断缆绳，可按 X 主动解缆。

当前进度：M0 立项骨架、M1 核心玩法垂直切片、M2 系统完整度已全部完成，当前推进 M3 内容与数值（已完成 M3-1 5 类货舱/5 类碎星/牵引站 3 级升级/4 种空间事件、M3-2 前中后期 3 阶段 × 3 战术路线数据驱动数值平衡与可复现单测）。

## 操作

| 输入 | 行为 |
|---|---|
| WASD / 方向键 | 推进拖船（带惯性，满载减速，船头跟随移动方向；可在设置中改绑） |
| 空格 | 向船头方向抛缆；命中货舱即挂上拖缆（链式队列最多同时拖 2 个，碎星会阻挡缆绳）；标题/结算界面开始或重开 |
| Q / E | 拖曳时收缆 / 放缆，手动微调缆绳长度 |
| X / Shift+X | 解开队尾缆绳 / 紧急一键全解缆 |
| 1 / 2 / 3 | 切换战术航道（均衡航道 / 疾航快运 / 重载双拖），标题与局内实时生效 |
| F5 / F9 | 手动存档 / 快速读档（支持刷新或重进后在标题页点「继续任务」恢复真实进度） |
| Esc | 暂停 / 继续；关闭设置；结算界面返回标题 |
| R | 重新开始本局 |
| Enter | 标题界面开始任务 / 结算界面再来一局 |
| 鼠标 / 触摸 | 标题「开始任务 / 继续任务 / 设置」、右上角暂停按钮、暂停面板手动存档/读档/设置、设置面板音量与键位改绑 |

## 构建与导出

```bash
# 本地 headless 自检（退出码 0、无脚本错误）
"D:\Dev\Godot\godot.cmd" --headless --path . --quit-after 300

# M2 + M3 全部单元与数值平衡测试（共 7 套、181 项断言，全通过退出码 0）
"D:\Dev\Godot\godot.cmd" --headless --path . -s res://scripts/test_towing.gd
"D:\Dev\Godot\godot.cmd" --headless --path . -s res://scripts/test_hazards_quota.gd
"D:\Dev\Godot\godot.cmd" --headless --path . -s res://scripts/test_save_manager.gd
"D:\Dev\Godot\godot.cmd" --headless --path . -s res://scripts/test_settings_manager.gd
"D:\Dev\Godot\godot.cmd" --headless --path . -s res://scripts/test_config_loader.gd
"D:\Dev\Godot\godot.cmd" --headless --path . -s res://scripts/test_field_director.gd
"D:\Dev\Godot\godot.cmd" --headless --path . -s res://scripts/test_m3_balance.gd

# 首次导入资产（新增/替换素材后执行）
"D:\Dev\Godot\godot.cmd" --headless --path . --import

# Web 导出（产物提交到 docs/，Pages 源为 main + /docs）
"D:\Dev\Godot\godot.cmd" --headless --path . --export-release "Web"

# 或使用一键脚本（导入 + 导出）
scripts\build_web.cmd
```

- 导出配置：`export_presets.cfg` 的 `Web` preset（`variant/thread_support=false`、`progressive_web_app/ensure_cross_origin_isolation_headers=false`、`html/export_icon=true`、`include_filter="data/*.json"`、`export_path=docs/index.html`）；渲染器 `gl_compatibility`；`docs/.gdignore` 防止二次导入回扫产物。
- 本地冒烟（自动挑空闲端口起 `http.server` + Playwright 无头 Chromium，校验 0 console error / 0 pageerror / 0 failed request 并截图）：

```bash
# 基础冒烟（加载页面 + 截图）
python tools\smoke_check.py --docs docs --screenshot "E:\Dev\Games\ops\evidence\driftcoil-salvage-YYYYMMDD.png"

# 核心流程冒烟：标题→开始→抛缆/拖曳/解缆→通关→重开→暂停冻结/恢复；超时失败→重开→鼠标暂停/继续
python tools\smoke_flow.py --docs docs --date YYYYMMDD

# M2 持久化与 60s 稳态验收：数据配置加载、手动/自动存档 IndexedDB 刷新恢复、设置音量/改绑刷新生效、60s 稳态运行
python tools\smoke_m2_persistence.py --docs docs --date YYYYMMDD

# M3 内容与存档恢复验收：5 类货舱/5 类碎星、牵引站升级、路线切换、空间事件与刷新读档恢复
python tools\smoke_m3_features.py --docs docs --date YYYYMMDD
```

- 测试钩子（仅测试用，不影响正常游玩）：URL 查询参数 `?autoplay=1`（内置自动试玩）、`?start=1`（跳过标题）、`?round_time=8`（改本局时长）、`?config=<path>`（指定配置表）；命令行用户参数 `-- --autoplay --start --auto-quit --sim-log --round-time=8 --config=<path>`（headless 自检，`DRIFTCOIL_RESULT` 输出结果）。Web 端会把状态写入 `window.__driftcoil` 供冒烟脚本断言。

- 引擎：Godot 4.7.2（工具链见 `E:\Dev\Games\ops\toolchain.json`，导出模板 `%APPDATA%\Godot\export_templates\4.7.2.stable`）
- 线上：https://3shisan3.github.io/driftcoil-salvage/
- 健康检查：在 `E:\Dev\Games` 下运行 `python ops\check_health.py`

## 目录结构

| 路径 | 说明 |
|---|---|
| `project.godot` / `main.tscn` | 项目配置与主场景 |
| `data/game_config.json` | M2-5 数据驱动配置表（配额/时长/拖船物理/缆绳/碎星分级/货舱类型/自动存档参数，改表即生效） |
| `scripts/main.gd` | 主循环与 UI 集成：状态机、拖船惯性、HUD/暂停/结算/设置面板、存档续玩、渲染与自动试玩 |
| `scripts/towing.gd` | M2-1 主系统 A：抛缆射出/阻挡、链式双拖曳队列、缆长收放、张力与过载崩断、牵引光束与解缆 |
| `scripts/hazards_quota.gd` | M2-2 主系统 B：三级碎星障碍与弹性碰撞、船体损伤/无敌冷却、限时配额、连交加分与系统 A 联动 |
| `scripts/save_manager.gd` | M2-3 存档与读档：手动/自动存档、`user://`（含 Web IndexedDB）持久化、版本与 SHA-256 校验和 |
| `scripts/settings_manager.gd` | M2-4 设置与输入：主音量/音效/静音（AudioServer）与键位改绑/冲突互换（InputMap）持久化 |
| `scripts/config_loader.gd` | M2-5 数据驱动配置加载器：读取 `data/game_config.json` 与覆盖表，校验钳位并下发给各子系统 |
| `scripts/test_*.gd` | 5 套 GDScript 单元测试（`test_towing` 32 / `test_hazards_quota` 26 / `test_save_manager` 21 / `test_settings_manager` 22 / `test_config_loader` 19，共 120 项断言） |
| `scripts/build_web.cmd` | 一键导入 + Web 导出到 `docs/` |
| `tools/smoke_check.py` / `tools/smoke_flow.py` / `tools/smoke_m2_persistence.py` | Playwright 冒烟、核心流程、M2 刷新持久化与 60s 稳态脚本 |
| `assets/sprites/` `assets/ui/` `assets/icons/` `assets/audio/` `assets/fonts/` | 真实素材（Kenney Sci-Fi RTS / UI Pack / Game Icons / Interface Sounds，CC0；Noto Sans SC OFL） |
| `docs/` | Web 导出产物（GitHub Pages 源） |
| `PLAN.md` / `status.json` / `LICENSES.md` | 里程碑计划、进度状态、许可清单 |

## 许可

代码与素材许可清单见 [LICENSES.md](LICENSES.md)。仅接受原创或 MIT / Apache-2.0 / CC0 / CC-BY / OFL 等可商用许可。
