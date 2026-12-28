-- Host only, in Saved Games/<server>/Scripts/Hooks. Never read chat as mission state.
local sim = DCS or Sim
local network = net or require("net")
local mission = "caucasus-coastline-2-5.miz"
local hooks, nextCheck = {}, 0

local function report(s)
    network.log("[CoastlineSlots] " .. s)
end

local function active()
    if not sim.isServer() or not sim.isMultiplayer() then return false end
    local ok, path = pcall(sim.getMissionFilename)
    return ok and type(path) == "string" and path:lower():match("[^\\/]+$") == mission
end

local blueOnly = "红方禁止加入。请选择蓝方动态出生。"
local function denyRed(player, side)
    if tonumber(side) == 1 and active() then
        pcall(network.send_chat_to, blueOnly, player)
        report("red join denied")
        return false
    end
end
-- The coalition picker calls net.set_coalition before a slot is selected.
-- Leave other sides to DCS and any additional server rules.
hooks.onPlayerTryChangeCoalition = denyRed
hooks.onPlayerTryChangeSlot = denyRed

-- Some DCS dynamic joins skip the pre-selection callback.
local function enforceSide(player, side)
    side = side or network.get_slot(player)
    if tonumber(side) == 1 then
        network.force_player_slot(player, 0, "")
        network.send_chat_to(blueOnly, player)
    end
end

function hooks.onPlayerChangeCoalition(player, side)
    if active() then enforceSide(player, side) end
end

function hooks.onPlayerChangeSlot(player)
    if active() then enforceSide(player) end
end

-- Dynamic slots have no stable airport ID before birth. Query the live
-- mission after spawn. Never interpolate player input into a Lua command.
local query = "return IronCoastCheckSpawns and IronCoastCheckSpawns() or 'OK'"
function hooks.onSimulationFrame()
    local now = sim.getRealTime()
    if now < nextCheck then return end
    nextCheck = now + 1
    if not active() then return end
    for _, player in ipairs(network.get_player_list()) do enforceSide(player) end
    local ok, result = pcall(network.dostring_in, "scripting", query)
    if not ok or type(result) ~= "string" or (result ~= "OK" and result:sub(1,5) ~= "DENY ") then
        ok, result = pcall(network.dostring_in, "mission", "return a_do_script([=[" .. query .. "]=])")
    end
    if not ok or type(result) ~= "string" then return end
    local reason, pilot = result:match("^DENY ([^\n]+)\n(.+)$")
    if not pilot then return end
    local player
    for _, pid in ipairs(network.get_player_list()) do
        if network.get_player_info(pid, "name") == pilot then
            if player then return end -- ambiguous display name
            player = pid
        end
    end
    if player and tonumber((network.get_slot(player))) == 2 then
        network.force_player_slot(player, 0, "")
        network.send_chat_to(reason .. " 请动态出生到其他己方开放机场。", player)
    end
end

function hooks.onMissionLoadBegin() nextCheck = 0 end
sim.setUserCallbacks(hooks)
report("loaded, red coalition and slot joins blocked")
