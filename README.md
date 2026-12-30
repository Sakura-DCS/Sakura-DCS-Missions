# Sakura DCS Missions

[对抗·高加索分界线](https://github.com/Sakura-DCS/Sakura-DCS-Faultline) 支持双方玩家与 AI。红方从西部 10 场进攻瓦兹亚尼，蓝方从东部 11 场进攻阿纳帕-维迪泽瓦。先夺取敌方核心获胜。[下载联机包](https://github.com/Sakura-DCS/Sakura-DCS-Faultline/raw/refs/heads/main/Faultline-Server.zip)。

[Operation Iron Coast](IronCoast/README.md) 是高加索地图上的 2–5 人蓝方合作战役。按[离线重建说明](IronCoast/README.md#离线重建)生成任务。多人主机还需安装[选位脚本](IronCoast/hooks/CoastlineSlots.lua)来限制红方玩家。飞行前可查阅[飞行速查](IronCoast/FLIGHT.md)。

[IronCoast](IronCoast/) 包含该战役的 Lua 脚本、配置和自动化测试。[Coastline](Coastline/) 保留另一套战役源文件。两套清单指定了相同的输出文件名，请分目录保存生成的任务。

运行现成任务无需访问私有服务端仓库。重新打包需要配套的 Rust 打包器和服务器配置。
