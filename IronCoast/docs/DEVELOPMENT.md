# Iron Coast 开发指南

## 任务从哪里开始运行

Rust 打包器读取 [campaign.json](../campaign.json)，用 [assemble.lua](../build/assemble.lua) 生成任务、天气、简报和 Lua 数据前缀。它按清单顺序拼接 Lua 源码，写入任务内部的 `l10n/DEFAULT/Coastline.lua`。各文件共享同一个 Lua 作用域，后面的文件可以使用前面声明的局部变量。添加模块时同时更新清单，避免按文件名排序或单独加载主循环。

[Campaign.lua](../src/core/Campaign.lua) 绑定机场、注册事件、初始化各系统并启动定时器。每轮先更新机队、航母、支援机和地面单位，再统计玩家并更新塔台。每座机场先结算设施和守军状态，再更新巡逻和占领。最后调度出击、同步机位、派出车队并检查胜利。蓝方控制全部 21 场后置位 900 和 910。调整调用顺序可能影响同一轮的补机与占领。

## 修改位置

| 内容 | 源码和参数 | 相关测试 |
| --- | --- | --- |
| 占领半径、警戒半径、占领秒数、更新间隔、守军与防空车型 | [Rules.lua](../config/Rules.lua)、[Capture.lua](../src/ground/Capture.lua) | free_flight |
| 机场归属、顺序、布局、耐久与维修 | [fields.lua](../data/fields.lua)、[SiteLayout.lua](../src/core/SiteLayout.lua)、[Airfields.lua](../src/core/Airfields.lua) | free_flight、shelters |
| 玩家计数与阵营限制 | [Players.lua](../src/core/Players.lua) 负责机体计数，[CoastlineSlots.lua](../hooks/CoastlineSlots.lua) 在主机进程执行 | slots、free_flight |
| 编制和出动 | [AirTasking](../src/air/AirTasking.lua) 管配额与任务，[Fleet](../src/air/Fleet.lua) 管机体生命周期，[AirOps](../src/air/AirOps.lua) 管飞行流程，[AirLoads](../src/air/AirLoads.lua) 管挂载 | fleet、air_ops |
| 巡逻、支援航线与频率 | [Patrol](../src/air/Patrol.lua)、[Awacs](../src/air/Awacs.lua)、[radios.lua](../data/radios.lua) | air_ops、approach |
| 跑道损伤、放行间隔、F10 塔台 | [Runway、Airspace、Tower](../src/atc/) | shelters、separation、traffic、tower |
| 车队、地面交战、航母 | [ground](../src/ground/)、[Carrier](../src/naval/Carrier.lua) | free_flight、air_ops |

距离以米计，时间以秒计。修改占领条件时同步检查通知文字、简报和飞行速查。修改编制时核对空域规划器与任务配额。规划器从 [airfields.json](../airfields.json) 生成 [airspace.lua](../data/airspace.lua)，天气服务直接使用这份数据。不要手改生成表。构建脚本与运行时无线电数据分别位于 [build/radios.lua](../build/radios.lua) 和 [data/radios.lua](../data/radios.lua)。

## 回归测试

在战役目录使用 Python 3 和带 Lua 5.1 的 Lupa。每个场景使用独立虚拟机。仅有公开源码时运行前两条命令。完整测试另需 Rust 工具链和同级的 services 仓库。

```sh
python -m pip install lupa
python tests/run.py --source-only
python tests/run.py
```

完整测试会在临时目录调用 Rust pack，核对任务中的脚本与清单源码，并检查视角、无线电、机位和航线。退出后自动删除临时任务。已有本地构建时可运行 `python tests/run.py --miz 路径`。单独复现可使用 Lua 5.1，例如 `lua tests/fleet.lua pending` 和 `lua tests/fleet.lua overflow`。

联调时从工作区根目录运行 `cargo test --locked --manifest-path services/backend/Cargo.toml` 和 `services/server/hooks/tests/` 下的 Lua 5.1 脚本。共享雷达测试也会加载 Faultline。离线模拟无法验证真实联机选位、原生滑行、空战或服务器重启。
