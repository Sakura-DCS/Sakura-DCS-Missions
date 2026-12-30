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
        local ok,moved=pcall(network.force_player_slot,player,0,"")
        if not ok or moved==false then
            report("red slot removal deferred to next check")
            return
        end
        pcall(network.send_chat_to,blueOnly,player)
    end
end

function hooks.onPlayerChangeCoalition(player, side)
    if active() then enforceSide(player, side) end
end

function hooks.onPlayerChangeSlot(player)
    if active() then enforceSide(player) end
end

-- DCS owns native parking and dynamic spawn placement. Only enforce side.
function hooks.onSimulationFrame()
    local now = sim.getRealTime()
    if now < nextCheck then return end
    nextCheck = now + 1
    if not active() then return end
    for _, player in ipairs(network.get_player_list()) do
        local present,side = pcall(network.get_slot,player)
        -- The client picks a coalition before it has an aircraft slot.
        -- Check both states during polling, outside the slot-change callback.
        if present and tonumber(side) == 0 and network.get_coalition then
            local ok, selected = pcall(network.get_coalition, player)
            if ok and selected then side = selected end
        end
        if present and side~=nil then enforceSide(player,side) end
    end
end
function hooks.onMissionLoadBegin() nextCheck = 0 end
sim.setUserCallbacks(hooks)
report("loaded, red coalition and slot joins blocked")
