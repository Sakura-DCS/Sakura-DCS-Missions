-- Host only, in Saved Games/<server>/Scripts/Hooks. Never read chat as mission state.
local sim = DCS or Sim
local network = net or require("net")
local mission = "caucasus-coastline-2-5.miz"
local header = "机场出动｜机库与巡逻"
local BLUE, RED = 2, 1
local sides = {["蓝方"]=BLUE, ["红方"]=RED}
local ids = {["巴统"]=22, ["科布列季"]=24, ["库塔伊西"]=25, ["塞纳基"]=23, ["苏呼米"]=20, ["古达乌塔"]=21}
local hooks, fields, pending, released, decks = {}, {}, {}, {}, {}

local function report(s)
    network.log("[CoastlineSlots] " .. s)
end

local function active()
    if not sim.isServer() or not sim.isMultiplayer() then return false end
    local ok, path = pcall(sim.getMissionFilename)
    return ok and type(path) == "string" and path:lower():match("[^\\/]+$") == mission
end

function hooks.onMissionLoadBegin()
    fields, pending, released, decks = {}, {}, {}, {}
end
hooks.onSimulationStop = hooks.onMissionLoadBegin

function hooks.onTriggerMessage(message)
    if type(message) ~= "string" or message:find(header .. "\n", 1, true) ~= 1 or not active() then return end
    local snapshot, count, deckState = {}, 0, nil
    for line in message:gmatch("[^\n]+") do
        if line:find("航母 ", 1, true) == 1 then
            local blue, red = line:match("^航母 蓝方(%S+) 红方(%S+)$")
            if deckState or (blue ~= "开放" and blue ~= "沉没") or (red ~= "开放" and red ~= "沉没") then return end
            deckState = {[BLUE]=blue == "开放", [RED]=red == "开放"}
        elseif line ~= header then
            local label, faction, capacity, ai, state = line:match("^(%S+) (%S+) 机库(%d+) 巡逻(%d+) (%S+)$")
            local id, side = ids[label], sides[faction]
            if not id or not side or snapshot[id] or (state ~= "开放" and state ~= "关闭")
                or tonumber(ai) > 2 or tonumber(capacity) > ((id == 21 or id == 22) and 7 or 4) then return end
            snapshot[id] = {label=label, side=side, capacity=tonumber(capacity), ai=tonumber(ai), closed=state=="关闭"}
            count = count + 1
        end
    end
    if count == 6 and deckState then
        fields, decks = snapshot, deckState
        report("sync 6 fields")
    end
end

-- Only pilot seats consume aircraft. DCS routes crew seat suffixes through
-- its multislot hook. The six carrier positions are outside these blocks.
local function origin(slot)
    local id = tonumber(tostring(slot):match("^%d+$") or "")
    if not id then return end
    if id >= 1 and id <= 10 then return 22, BLUE end
    if id >= 11 and id <= 22 then return 21, RED end
    local base, offset = math.floor(id/10), id%10
    if (base == 20 or base == 23 or base == 24 or base == 25) and offset >= 1 and offset <= 8 then
        return base, offset <= 4 and BLUE or RED
    end
end

local function otherPlanes(player, base, side, now)
    local used = {}
    for _, pid in ipairs(network.get_player_list()) do
        if pid ~= player then
            local team, slot = network.get_slot(pid)
            if tonumber(team) == side and origin(slot) == base and released[pid] ~= tostring(slot) then
                used[pid] = true
            end
        end
    end
    for pid, request in pairs(pending) do
        if request.expires <= now then
            pending[pid] = nil
        elseif pid ~= player and request.base == base and request.side == side then
            used[pid] = true
        end
    end
    local n = 0
    for _ in pairs(used) do n = n + 1 end
    return n
end

local function deny(player, reason)
    pcall(network.send_chat_to, reason .. " 可选其他己方机场或航母 HOT 机位。", player)
    return false
end

function hooks.onPlayerTryChangeSlot(player, side, slot)
    local base, team = origin(slot)
    side = tonumber(side)
    local id = tonumber(tostring(slot):match("^%d+$") or "")
    local ship = id and ((id >= 502 and id <= 504 and BLUE) or (id >= 512 and id <= 514 and RED))
    if ship and side ~= 0 and active() then
        if ship ~= side or decks[ship] ~= true then
            local why = ship ~= side and "非己方舰艇" or (decks[ship] == false and "航母已沉没" or "航母状态同步中")
            pcall(network.send_chat_to, why .. "，HOT 机位不可用。请改选己方机场。", player)
            return false
        end
        return
    end
    if not base or (side ~= BLUE and side ~= RED) or not active() then return end
    local f = fields[base]
    if not f then return deny(player, "机场状态同步中，请稍后再试。") end
    if f.side ~= side or team ~= side then return deny(player, f.label .. "的该机位不属于己方。") end
    if f.closed then return deny(player, f.label .. "跑道关闭，暂停出动。") end
    local now = sim.getRealTime()
    local n = otherPlanes(player, base, side, now)
    if n + f.ai >= f.capacity then
        return deny(player, f.label .. "名额已满。完好机库" .. f.capacity .. "，巡逻" .. f.ai .. "，其他玩家机" .. n .. "。")
    end
    -- Cover the gap between a successful request and the network slot list
    -- changing. A later hook can still decline the request, so it expires.
    pending[player] = {base=base, side=side, expires=now+10}
    -- A nil return preserves the remaining callback chain.
end

function hooks.onPlayerChangeSlot(player)
    pending[player], released[player] = nil, nil
end
hooks.onPlayerDisconnect = hooks.onPlayerChangeSlot

function hooks.onGameEvent(event, a, b, c, d)
    local pid
    if event == "kill" then pid = d
    elseif event == "crash" or event == "pilot_death" or event == "eject" or event == "self_kill" then pid = a end
    if type(pid) ~= "number" or pid <= 0 or not active() then return end
    local _, slot = network.get_slot(pid)
    if origin(slot) then
        released[pid], pending[pid] = tostring(slot), nil
    end
end

sim.setUserCallbacks(hooks)
report("loaded")
