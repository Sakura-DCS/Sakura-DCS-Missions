return {
["group"] = {
[1] = {
["name"] = "CVN-74 Stennis group",
["groupId"] = 501,
["units"] = {
[1] = {
["name"] = "CVN-74 Stennis",
["type"] = "Stennis",
["unitId"] = 501,
["skill"] = "Excellent",
["x"] = -337000,
["y"] = 572000,
["frequency"] = 127500000,
["modulation"] = 0,
["heading"] = 5.588447030982883,
},
},
["x"] = -337000,
["y"] = 572000,
["start_time"] = 0,
["visible"] = false,
["hidden"] = false,
["uncontrollable"] = false,
["tasks"] = {
},
["route"] = {
["points"] = {
[1] = {
["name"] = "",
["x"] = -337000,
["y"] = 572000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 0,
["ETA_locked"] = true,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
[1] = {
["number"] = 1,
["enabled"] = true,
["auto"] = false,
["id"] = "WrappedAction",
["params"] = {
["action"] = {
["id"] = "ActivateBeacon",
["params"] = {
["unitId"] = 501,
["type"] = 4,
["system"] = 3,
["AA"] = false,
["bearing"] = true,
["modeChannel"] = "X",
["channel"] = 74,
["frequency"] = 1161000000,
["callsign"] = "STN",
},
},
},
},
[2] = {
["number"] = 2,
["enabled"] = true,
["auto"] = false,
["id"] = "WrappedAction",
["params"] = {
["action"] = {
["id"] = "ActivateICLS",
["params"] = {
["unitId"] = 501,
["type"] = 131584,
["name"] = "ICLS",
["channel"] = 11,
},
},
},
},
[3] = {
["number"] = 3,
["enabled"] = true,
["auto"] = false,
["id"] = "WrappedAction",
["params"] = {
["action"] = {
["id"] = "ActivateLink4",
["params"] = {["unitId"] = 501, ["frequency"] = 331000000},
},
},
},
[4] = {
["number"] = 4,
["enabled"] = true,
["auto"] = false,
["id"] = "WrappedAction",
["params"] = {
["action"] = {
["id"] = "ActivateACLS",
["params"] = {["unitId"] = 501},
},
},
},
},
},
},
},
[2] = {
["name"] = "",
["x"] = -331000,
["y"] = 567000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 624.8199740725323,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[3] = {
["name"] = "",
["x"] = -331000,
["y"] = 539000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 2864.819974072532,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[4] = {
["name"] = "",
["x"] = -329000,
["y"] = 537000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 3091.0941440522274,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[5] = {
["name"] = "",
["x"] = -321000,
["y"] = 537000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 3731.0941440522274,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[6] = {
["name"] = "",
["x"] = -319000,
["y"] = 539000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 3957.3683140319226,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[7] = {
["name"] = "",
["x"] = -319000,
["y"] = 567000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 6197.368314031923,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[8] = {
["name"] = "",
["x"] = -321000,
["y"] = 569000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 6423.642484011618,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[9] = {
["name"] = "",
["x"] = -329000,
["y"] = 569000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 7063.642484011618,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[10] = {
["name"] = "",
["x"] = -331000,
["y"] = 567000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 7289.916653991313,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[11] = {
["name"] = "",
["x"] = -331000,
["y"] = 539000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 9529.916653991313,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[12] = {
["name"] = "",
["x"] = -329000,
["y"] = 537000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 9756.190823971008,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[13] = {
["name"] = "",
["x"] = -321000,
["y"] = 537000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 10396.190823971008,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[14] = {
["name"] = "",
["x"] = -319000,
["y"] = 539000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 10622.464993950704,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[15] = {
["name"] = "",
["x"] = -319000,
["y"] = 567000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 12862.464993950704,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[16] = {
["name"] = "",
["x"] = -321000,
["y"] = 569000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 13088.739163930399,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
},
},
},
},
[17] = {
["name"] = "",
["x"] = -329000,
["y"] = 569000,
["alt"] = 0,
["alt_type"] = "BARO",
["speed"] = 12.5,
["action"] = "Turning Point",
["type"] = "Turning Point",
["formation_template"] = "",
["ETA"] = 13728.739163930399,
["ETA_locked"] = false,
["speed_locked"] = true,
["task"] = {
["id"] = "ComboTask",
["params"] = {
["tasks"] = {
[1] = {
["number"] = 1,
["enabled"] = true,
["auto"] = false,
["id"] = "GoToWaypoint",
["params"] = {
["fromWaypointIndex"] = 17,
["nWaypointIndx"] = 2,
},
},
},
},
},
},
},
},
},
},
}
