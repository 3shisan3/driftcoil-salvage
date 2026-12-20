# 碎星牵引站

驾驶拖船在碎星带抛缆回收漂流货舱，限时内未达配额或船体破损归零即失败。

> 项目 ID：`driftcoil-salvage` · C 轨大型长周期项目 · 技术栈：Godot 4.7.2 + GDScript (2D, Web + Windows)

## 玩法

- 目标：
- 核心循环：
- 失败/胜利条件：
- 主要系统：

## 操作

| 输入 | 行为 |
|---|---|
| 方向键 / WASD | |
| 鼠标 / 触摸 | |
| Esc | 暂停 |

## 构建与导出

```bash
# 本地 headless 自检
godot --headless --path . --quit

# Web 导出（产物提交到 docs/，Pages 源为 main + /docs）
godot --headless --export-release "Web" docs/index.html
```

- 引擎：Godot 4.7.2（工具链见 `E:\Dev\Games\ops\toolchain.json`）
- 线上：https://3shisan3.github.io/driftcoil-salvage/
- 健康检查：在 `E:\Dev\Games` 下运行 `python ops\check_health.py`

## 许可

代码与素材许可清单见 [LICENSES.md](LICENSES.md)。仅接受原创或 MIT / Apache-2.0 / CC0 / CC-BY / OFL 等可商用许可。
