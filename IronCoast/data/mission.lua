-- DCS Caucasus v23. The assembler adds aircraft, ships, scenery and weather.
local sides = {
    blue = {
        1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 13, 15, 16,
        20, 21, 22, 23, 25, 26, 28, 29, 30, 31, 32, 33, 36, 40,
        41, 42, 44, 45, 46, 51, 52, 54, 55, 56, 57, 59, 60, 61,
        63, 64, 65, 71, 72, 73, 74, 75, 77, 79, 80, 82, 83, 84,
        85, 87, 88, 89, 90, 92,
    },
    red = {
        0, 7, 17, 18, 19, 24, 27, 34, 35, 37, 38, 39, 43, 47,
        48, 49, 50, 53, 58, 62, 66, 67, 68, 69, 70, 76, 78, 81,
        86, 91,
    },
    neutrals = {},
}

local function coalition(name, countries)
    return {
        name = name, country = countries, nav_points = {},
        bullseye = {x = -284887, y = 683859},
    }
end

local control = {isPilotControlVehicles = false, passwords = {}, roles = {}}
for role, label in pairs({
    artillery_commander = "GROUND FORCE CMD", instructor = "GAME MASTER",
    forward_observer = "JTAC", observer = "OBSERVER",
}) do
    control.passwords[role] = {}
    control.roles[role] = {blue = 0, red = 0, neutrals = 0, name = label}
end

local goals = {}
local result = {total = 2, offline = {conditions = {}, actions = {}, func = {}}}
for _, side in ipairs({"blue", "red"}) do
    local flag = side == "blue" and "910" or "920"
    goals[#goals + 1] = {
        rules = {{predicate = "c_flag_is_true", flag = flag, text = ""}},
        side = side:upper(), comment = side .. " wins", predicate = "score", score = 100,
    }
    local key = "mission.result." .. side
    result[side] = {
        conditions = {'return(c_flag_is_true("' .. flag .. '") )'},
        actions = {"a_set_mission_result(100)"},
        func = {"if " .. key .. ".conditions[1]() then " .. key .. ".actions[1]() end"},
    }
end

return {
    version = 23, theatre = "Caucasus", currentKey = 100, maxDictId = 6,
    map = {centerX = -312000, centerY = 823000, zoom = 400000},
    sortie = "DictKey_sortie_1",
    descriptionText = "DictKey_descriptionText_2",
    descriptionBlueTask = "DictKey_descriptionBlueTask_3",
    descriptionRedTask = "DictKey_descriptionRedTask_4",
    descriptionNeutralsTask = "DictKey_descriptionNeutralsTask_5",
    pictureFileNameR = {}, pictureFileNameB = {}, pictureFileNameN = {},
    pictureFileNameServer = {}, requiredModules = {}, failures = {},
    coalitions = sides,
    coalition = {
        -- CJTF Blue includes aircraft from all national inventories.
        blue = coalition("blue", {{id = 2, name = "USA"}, {id = 80, name = "CJTF Blue"}}),
        red = coalition("red", {{id = 0, name = "Russia"}, {id = 27, name = "China"}}),
        neutrals = coalition("neutrals", {}),
    },
    groundControl = control, goals = goals, result = result,
    triggers = {zones = {}},
    trigrules = {{
        comment = "Coastline", eventlist = "", predicate = "triggerStart", rules = {},
        actions = {{predicate = "a_do_script_file", file = "ResKey_Action_6"}},
    }},
    trig = {
        custom = {}, customStartup = {}, events = {}, func = {}, flag = {true},
        conditions = {"return(true)"},
        actions = {'a_do_script_file(getValueResourceByKey("ResKey_Action_6"));'},
        funcStartup = {"if mission.trig.conditions[1]() then mission.trig.actions[1]() end"},
    },
}
