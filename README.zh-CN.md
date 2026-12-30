# Sakura DCS 任务

[English](README.md) · **简体中文**

[服务器官网](https://dcs.romimax.com/) · [战术地图](https://dcs.romimax.com/tactical) · [Sakura DCS 组织主页](https://github.com/Sakura-DCS)

## Operation Iron Coast

这套高加索战役可以单飞，推荐 2–5 人组队。玩家都在蓝方，对手是红方 AI。开局蓝方有 11 座机场，再拿下红方的 10 座就赢了，先打哪座都行。

你可以从开放的蓝方机场或斯坦尼斯号起飞。拿下一座机场，下次就能从那里出发。几个人分头打不同的机场时，每座机场单独计时。

[战役说明](IronCoast/README.zh-CN.md) · [飞行速查与电台频率](IronCoast/FLIGHT.md)

## 想打红蓝对抗？

[高加索分界线](https://github.com/Sakura-DCS/Sakura-DCS-Faultline/blob/main/README.zh-CN.md) 在另一个仓库。玩家可以选边，双方都有 AI 支援。红方从西部 10 座机场出发，目标是瓦兹亚尼。蓝方从东部 11 座机场出发，目标是阿纳帕-维迪泽瓦。谁先拿下对方的主基地谁就赢。

[分界线的构建与主机安装](https://github.com/Sakura-DCS/Sakura-DCS-Faultline/blob/main/README.zh-CN.md#主机安装)

## 源码和测试

[IronCoast/](IronCoast/) 存放战役的 Lua 脚本、配置和测试。[Coastline/](Coastline/) 是另一套战役。两套任务生成的文件都叫 `Caucasus-Coastline-2-5.miz`，请分目录保存。

Iron Coast 的源码模拟用 Python 3 和 Lupa 自带的 Lua 5.1，无需启动 DCS。在本仓库根目录执行以下命令。

```sh
python -m pip install lupa
python IronCoast/tests/run.py --source-only
```

## 主机安装

本仓库只发布源码。打包 `.miz` 需要 Rust，以及私有服务端仓库中的打包器和配置。有权限时，将本仓库放在 `missions/`，服务端仓库放在 `services/`，从两者的共同上级目录运行以下命令。

```sh
cargo run --locked --manifest-path services/backend/Cargo.toml --bin pack -- missions/IronCoast services/server/config ./Caucasus-Coastline-2-5.miz
```

1. 将 `Caucasus-Coastline-2-5.miz` 放入 `Saved Games/<server>/Missions/`。保留原文件名，主机脚本靠它识别任务。
2. 在联机主机上，将 [CoastlineSlots.lua](IronCoast/hooks/CoastlineSlots.lua) 放入 `Saved Games/<server>/Scripts/Hooks/`。即使选边界面显示红方可选，主机也会拒绝玩家加入红方。

玩家进服不用装脚本。其他设置见[主机与客户端说明](IronCoast/docs/DEVELOPMENT.md#主机与客户端)。
