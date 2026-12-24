# 碎星牵引站

驾驶拖船在碎星带抛缆回收漂流货舱，限时内未达配额或船体破损归零即失败。

> 项目 ID：`driftcoil-salvage` · C 轨大型长周期项目 · 技术栈：Godot 4.7.2 + GDScript (2D, Web + Windows)

## 玩法

- 目标：90 秒内用拖船抛缆回收 5 个漂流货舱并拖回右上角「牵引站」。
- 核心循环：驾驶拖船靠近货舱 → 空格抛缆勾住货舱 → 拖回牵引站交付 +100 分 → 继续回收下一批；途中避开漂移碎星。
- 失败/胜利条件：配额达到 5 个即胜利；计时归零仍未达配额或船体耐久归零即失败；结算后按 R 重开。
- 主要系统：拖船惯性移动与转向、缆绳发射/命中判定、最多 2 个货舱的拖曳队列、碎星漂移碰撞与船体损伤、限时配额与结算。

当前进度：M0 立项骨架已完成（最小可玩主循环 + 真实素材 + Web 导出上线）。M1 将细化手感、完整 UI、音效与冒烟用例。

## 操作

| 输入 | 行为 |
|---|---|
| WASD / 方向键 | 推进拖船（带惯性，船头跟随移动方向） |
| 空格 | 向船头方向抛缆；命中货舱即挂上拖缆（最多同时拖 2 个） |
| Esc | 暂停 / 继续 |
| R | 重新开始本局 |
| 鼠标 / 触摸 | M1 接入 |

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
python tools\smoke_check.py --docs docs --screenshot "E:\Dev\Games\ops\evidence\driftcoil-salvage-YYYYMMDD.png"
```

- 引擎：Godot 4.7.2（工具链见 `E:\Dev\Games\ops\toolchain.json`，导出模板 `%APPDATA%\Godot\export_templates\4.7.2.stable`）
- 线上：https://3shisan3.github.io/driftcoil-salvage/
- 健康检查：在 `E:\Dev\Games` 下运行 `python ops\check_health.py`

## 目录结构

| 路径 | 说明 |
|---|---|
| `project.godot` / `main.tscn` | 项目配置与主场景 |
| `scripts/main.gd` | 主循环：拖船、抛缆、拖曳、碎星、配额/船体/计时与 HUD |
| `scripts/build_web.cmd` | 一键导入 + Web 导出到 `docs/` |
| `tools/smoke_check.py` | 本地 HTTP + Playwright 冒烟脚本 |
| `assets/sprites/` `assets/audio/` `assets/fonts/` | 真实素材（Kenney CC0 + Noto Sans SC OFL） |
| `docs/` | Web 导出产物（GitHub Pages 源） |
| `PLAN.md` / `status.json` / `LICENSES.md` | 里程碑计划、进度状态、许可清单 |

## 许可

代码与素材许可清单见 [LICENSES.md](LICENSES.md)。仅接受原创或 MIT / Apache-2.0 / CC0 / CC-BY / OFL 等可商用许可。
