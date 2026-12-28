-- Blue cooperative campaign against AI defenders.
local BLUE, RED = coalition.side.BLUE, coalition.side.RED
local act = trigger.action
local menuTitle = MissionTitle .. " · 战况与支援"
local directory = {
    {"第比利斯与西线",29,30,31,25,23,24,22},
    {"沿海与北高加索",20,21,18,32,28,27,26},
    {"西北部",16,19,13,15,17,14,12},
}
local function airportCard(a)
    local base = Airbase.getByName(a.name)
    local position = "F10 MAP"
    if base and coord and coord.LOtoLL then
        local lat, lon = coord.LOtoLL(base:getPoint())
        local function ddm(v)
            local minutes = math.floor(v*60000+0.5)
            return math.floor(minutes/60000), (minutes%60000)/1000
        end
        local n, nm = ddm(lat)
        local e, em = ddm(lon)
        position = string.format("N %02d°%06.3f'  E %03d°%06.3f'", n,nm,e,em)
    end
    return table.concat({a.icao .. "  " .. a.zh .. "  /  " .. a.name,
        position, "TACAN  " .. (a.tacan ~= "" and a.tacan or "—") ..
        "     VOR  " .. (a.vor ~= "" and a.vor or "—")}, "\n")
end
local radius, alertRadius, holdSeconds, step = 6000, 25000, 60, 5
local redTypes = {"BMP-2","Ural-4320-31","BTR-80","T-72B","BRDM-2","BMP-2","Ural-4320-31"}
local aaTypes = {
    [BLUE]={"M1097 Avenger","Vulcan","Vulcan"},
    [RED]={"Strela-1 9P31","ZSU-23-4 Shilka","Ural-375 ZU-23"},
}
local fields, HangarTemplates = {}, {}
for i,id in ipairs(FieldOrder) do
    local a = AirfieldData[id]
    fields[i] = {id=id, name=a.name, label=a.zh, owner=FieldConfig[id].owner=="BLUE" and BLUE or RED}
end
local winner
local repairTime = 15 * 60
local homeFlags = {[29]="COASTLINE_TBILISI_CLOSED", [12]="COASTLINE_ANAPA_CLOSED"}
-- Keep telemetry out of chat and off the players' HUDs. Zero means no data.
local function availableSlots(s)
    if s.owner ~= BLUE or s.closed then return 0 end
    return math.max(0, s.capacity - Patrol.count(s) - s.players)
end
local function syncAirfields()
    for _,s in ipairs(fields) do
        local free = availableSlots(s)
        local state = s.closed and 2 or 1
        if s.sentCapacity ~= s.capacity or s.sentFree ~= free or s.sentState ~= state then
            act.setUserFlag("IRON_CAPACITY_"..s.id, s.capacity+1)
            act.setUserFlag("IRON_FREE_"..s.id, free+1)
            act.setUserFlag("IRON_RUNWAY_"..s.id, state)
            s.sentCapacity,s.sentFree,s.sentState = s.capacity,free,state
        end
    end
end
local function notice(text)
    for _, side in ipairs({BLUE, RED}) do act.outTextForCoalition(side, text, 10, false) end
end

local function onHit(site)
    local wasClosed = site.closed
    site.attacked = true
    site.closed, site.reopen = true, timer.getTime() + repairTime
    if homeFlags[site.id] then
        act.setUserFlag(homeFlags[site.id], 1)
    end
    if not wasClosed then
        syncAirfields()
        notice(site.label .. "跑道关闭。暂停起飞，最后一次命中 15 分钟后修复。")
        env.info("[Coastline] runway closed " .. site.name)
    end
end

local function rebuildHangar(site, hangar)
    local data = {dead=false}
    for k, v in pairs(HangarTemplates[hangar.name]) do data[k] = v end
    local nation = site.owner == BLUE and country.id.USA or country.id.RUSSIA
    -- A retry may find that the previous creation actually succeeded.
    local old = StaticObject.getByName(hangar.name)
    if old and old:isExist() then
        if old:getLife() > 0 then return old end
        hangar.lost = true
        return nil
    end
    return coalition.addStaticObject(nation, data)
end

local function infrastructure(site, now)
    if site.closed and now >= site.reopen then
        site.closed = false
        if homeFlags[site.id] then
            act.setUserFlag(homeFlags[site.id], 0)
        end
        notice(site.label .. "跑道已修复。")
        env.info("[Coastline] runway repaired " .. site.name)
    end
    local capacity = 0
    for _, hangar in ipairs(site.hangars) do
        if not hangar.lost then
            if hangar.rebuild and now >= hangar.rebuild then
                local ok, obj = pcall(rebuildHangar, site, hangar)
                if ok and obj then
                    hangar.rebuild = nil
                else
                    hangar.rebuild = now + 15
                    env.warning("[Coastline] retry rebuild " .. hangar.name .. " " .. tostring(obj))
                end
            end
            local obj = not hangar.rebuild and StaticObject.getByName(hangar.name)
            if obj and obj:isExist() and obj:getLife() > 0 then
                hangar.seen = true
                capacity = capacity + 1
            elseif hangar.seen then
                hangar.lost, site.attacked = true, true
                env.info("[Coastline] hangar lost " .. hangar.name)
            end
        end
    end
    if capacity < site.capacity then
        notice(site.label .. "机库受损。本场玩家与 AI 合计上限降至 " .. capacity .. " 架。")
    end
    site.capacity = capacity
end

-- Never reuse a dead object's name or its footprint. Re-flag only intact
-- hangars in place. The original ruins stay outside the active roster.
local function refreshFacilities(site, now)
    site.closed, site.reopen, site.capacity = false, nil, 0
    if homeFlags[site.id] then act.setUserFlag(homeFlags[site.id], 0) end
    for i, h in ipairs(site.hangars) do
        local old = StaticObject.getByName(h.name)
        local template = HangarTemplates[h.name]
        if not h.lost and old and old:isExist() and old:getLife() > 0 then
            old:destroy()
        else
            local point = site.replacements.hangars[i]
            template.x, template.y = point[1], point[2]
        end
        HangarTemplates[h.name] = nil
        h.name = h.name .. "-Blue"
        template.name = h.name
        HangarTemplates[h.name] = template
        h.seen, h.lost, h.rebuild = false, false, now
    end
    infrastructure(site, now)
end

local function living(name)
    local u = Unit.getByName(name)
    if u and u:isExist() and u:getLife() > 0 then return u end
end

local function spawnVehicle(site, name, kind, pos, i, isAA)
    local x, y = pos[1], pos[2]
    local nation = site.owner == BLUE and country.id.USA or country.id.RUSSIA
    local data = {
        name=name .. "-grp", task="Ground Nothing", start_time=0, x=x, y=y,
        hidden=false, visible=false, route={}, tasks={}, units={{
            name=name, type=kind, skill="Average", x=x, y=y,
            heading=(i*2.3)%6.28, playerCanDrive=false,
        }},
    }
    local group = assert(coalition.addGroup(nation, Group.Category.GROUND, data), "Cannot create " .. name)
    Ground.register(site, group, name, kind, isAA == true)
end

-- These units persist even when the front moves or there are no players nearby.
local function deployAA(site, positions)
    site.defenses = {}
    for i, pos in ipairs(positions or FieldConfig[site.id].aa) do
        local name = "Coast-AA-" .. site.id .. "-" .. i .. "-" .. site.owner
        local kind = aaTypes[site.owner][i]
        spawnVehicle(site, name, kind, pos, i, true)
        site.defenses[i] = {name=name, kind=kind}
    end
end

local function updateAA(site)
    local n = 0
    for _, g in ipairs(site.defenses) do
        local u = living(g.name)
        if u then n = n + 1 end
    end
    if site.aaCount and n < site.aaCount then site.attacked = true end
    site.aaCount = n
    return n
end

-- Dynamic aircraft have no preassigned slot IDs. Pin each live airframe
-- to its first parking location, even after takeoff or a change of owner.
local launches = {}
local function departure(u)
    local pos, nearest, limit = u:getPoint(), nil, 120^2
    -- Tbilisi and Soganlug overlap within the capture radius.
    for _, site in ipairs(fields) do
        for _, stand in ipairs(site.stands) do
            local d = (pos.x-stand.x)^2 + (pos.z-stand.z)^2
            if d < limit then nearest, limit = site, d end
        end
    end
    if nearest then return nearest end
    limit = radius * radius
    for _, site in ipairs(fields) do
        local p = site.base:getPoint()
        local d = (pos.x-p.x)^2 + (pos.z-p.z)^2
        if d < limit then nearest, limit = site, d end
    end
    return nearest
end

local function countPlayers()
    local live, fresh = {}, {}
    for _, site in ipairs(fields) do site.players = 0 end
    local side = BLUE
    for _, u in ipairs(coalition.getPlayers(side) or {}) do
        if u:isExist() and u:getLife() > 0 and u:getPlayerName() then
            local id = u:getID()
            if not live[id] then
                local flight = launches[id]
                if not flight then
                    flight = {site=departure(u), side=side}
                    fresh[#fresh+1] = flight
                elseif flight.site and flight.site.owner == side and not flight.denied then
                    flight.site.players = flight.site.players + 1
                end
                flight.pilot, flight.plane = u:getPlayerName(), u
                live[id] = flight
            end
        end
    end
    -- Give existing flights priority when a hangar is lost.
    for _, flight in ipairs(fresh) do
        local s = flight.site
        if not s or s.owner ~= flight.side or s.base:getCoalition() ~= BLUE then
            flight.denied = "请选择己方作战机场。"
        elseif s.closed then
            flight.denied = s.label .. "跑道关闭。"
        elseif s.players + Patrol.count(s) >= s.capacity then
            flight.denied = s.label .. "出动名额已满。"
        else
            s.players = s.players + 1
        end
    end
    launches = live
end

-- Host hooks read these functions in the mission scripting environment.
function IronCoastCheckSpawns()
    countPlayers()
    for _, flight in pairs(launches) do
        if flight.denied then return "DENY " .. flight.denied .. "\n" .. flight.pilot end
    end
    return "OK"
end

function IronCoastPlayers(id, side)
    for _, site in ipairs(fields) do
        if site.id == id and site.owner == side then return site.players end
    end
    return -1
end

local function fieldReport()
    local lines = {"蓝方机场状态  |  玩家与巡逻机共用机库"}
    for _,s in ipairs(fields) do
        if s.owner == BLUE then
            local state = s.closed and ("关闭，剩 " .. math.max(0, math.ceil(s.reopen - timer.getTime())) .. " 秒") or "开放"
            lines[#lines+1] = s.label .. "  |  机库" .. s.capacity .. " 玩家" .. s.players ..
                " 巡逻" .. Patrol.count(s) .. " 可出动" .. availableSlots(s) .. " 防空" .. s.aaCount ..
                (s.convoy and " 进驻" .. s.convoy.arrived or "") .. " " .. state
        end
    end
    return table.concat(lines, "\n")
end

local function setOwner(field, side)
    field:autoCapture(false)
    field:setCoalition(side)
end

local function controlReport(side, showAI)
    local rows = {showAI and "己方巡逻与警戒" or "己方塔台  |  VHF / UHF MHz AM  ·  跑道由原生 ATC 指定"}
    for _, site in ipairs(fields) do
        if site.owner == side then
            local a = AirfieldData[site.id]
            if showAI then
                rows[#rows+1] = site.label .. "  " .. Patrol.status(site) .. "  |  " .. Ground.report(site)
            else
                local nav = a.tacan ~= "" and ("TCN " .. a.tacan) or ("NDB " .. a.ndb)
                rows[#rows+1] = site.label .. "  " .. a.vhf .. " / " .. a.uhf .. "  " .. nav ..
                    (site.closed and "  [封场]" or "")
            end
        end
    end
    if not showAI then
        rows[#rows+1] = "调至可用频段 → 无线电 ATC → 机场 → Inbound。接受指令后按提示报告五边或复飞。"
        rows[#rows+1] = "机场资料以 DCS 原版地图和航图为准。战役封场限制优先于原生 ATC。"
    end
    return table.concat(rows, "\n")
end

local function weatherReport()
    local sec = math.floor((Scenario.start + timer.getTime()) % 86400)
    return string.format("本局时钟 %02d:%02d:%02d  |  %s\n%s\n%s", math.floor(sec/3600),
        math.floor(sec/60)%60, sec%60, Scenario.clock, Scenario.summary, Scenario.note)
end

local function progress()
    local owned, rows = 0, {}
    local now = timer.getTime()
    for _, site in ipairs(fields) do
        if site.owner == BLUE then
            owned = owned + 1
        elseif site.nearby and site.nearby > 0 then
            local state
            if site.holdStart then
                state = "占领中  " .. math.min(holdSeconds, math.floor(now-site.holdStart)) .. "/" .. holdSeconds .. " 秒"
            elseif not site.halt then
                state = "地面守军尚未清除"
            elseif Patrol.count(site) > 0 then
                state = "仍有本场巡逻机"
            else
                state = "已清场，进入 6 公里范围即可开始占领"
            end
            rows[#rows+1] = site.label .. "  |  " .. state
        end
    end
    table.insert(rows, 1, "蓝方机场 " .. owned .. "/" .. #fields .. "  |  可同时争夺多座机场")
    if #rows == 1 then
        rows[2] = owned == #fields and "全部机场已占领。" or "靠近任意红方机场 25 公里内可查看进展。"
    end
    return table.concat(rows, "\n")
end

local flights = {}
local function send(f, msg)
    act.outTextForGroup(f.id, MissionTitle .. "  |  " .. msg, 14, false)
end

local function command(arg)
    local f, key = arg.flight, arg.key
    -- A stale radio callback must never control the next occupant of the same slot.
    if flights[f.id] ~= f or not f.plane:isExist() or f.plane:getPlayerName() ~= f.pilot then return end
    if key == "progress" then return send(f, progress()) end
    if key == "fields" then return send(f, fieldReport()) end
    if key == "convoys" then return send(f, Convoy.report(BLUE)) end
    if key == "tanker" then return send(f, Awacs.tankers(BLUE)) end
    if key == "awacs" then return send(f, Awacs.report(BLUE)) end
    if key == "carrier" then return send(f, Carrier.report(BLUE)) end
    if key == "atc" then return send(f, controlReport(BLUE, false)) end
    if key == "ai" then return send(f, controlReport(BLUE, true)) end
    if type(key) == "string" and key:sub(1,3) == "ad:" then
        return send(f, airportCard(AirfieldData[tonumber(key:sub(4))]))
    end
    if key == "wx" then return send(f, weatherReport()) end
end

local function addMenu(f)
    local root = missionCommands.addSubMenuForGroup(f.id, menuTitle)
    f.menu = root
    local function add(path, text, key)
        missionCommands.addCommandForGroup(f.id, text, path, command, {flight=f, key=key})
    end
    add(root, "占领进度", "progress")
    add(root, "机场状态", "fields")
    local list = missionCommands.addSubMenuForGroup(f.id, "机场资料", root)
    for _, section in ipairs(directory) do
        local page = missionCommands.addSubMenuForGroup(f.id, section[1], list)
        for i = 2, #section do
            local a = AirfieldData[section[i]]
            add(page, a.icao .. " " .. a.zh, "ad:" .. a.id)
        end
    end
    add(root, "驻军车队", "convoys")
    local nav = missionCommands.addSubMenuForGroup(f.id, "飞行管制与导航", root)
    add(nav, "预警机", "awacs")
    add(nav, "空中加油与轮换", "tanker")
    add(nav, "航母", "carrier")
    add(nav, "机场管制", "atc")
    add(nav, "巡逻状态", "ai")
    add(nav, "天气与时间", "wx")
end

-- One sample per live, admitted aircraft. Crew share a menu but never
-- count as extra players or extra aircraft in the capture area.
local function samplePlayers()
    local points, seen = {}, {}
    for unitId, flight in pairs(launches) do
        if not flight.denied then
            local u = flight.plane
            points[#points+1] = u:getPoint()
            local group = u:getGroup()
            local id = group and group:getID()
            if id and not seen[id] then
                seen[id] = true
                local f = flights[id]
                if not f or f.pilot ~= flight.pilot or f.unitId ~= unitId then
                    if f and f.menu then missionCommands.removeItemForGroup(id, f.menu) end
                    f = {id=id, pilot=flight.pilot, unitId=unitId, plane=u}
                    flights[id] = f
                    addMenu(f)
                end
                f.plane = u
            end
        end
    end
    for id, f in pairs(flights) do
        if not seen[id] then
            if f.menu then missionCommands.removeItemForGroup(id, f.menu) end
            flights[id] = nil
        end
    end
    return points
end

-- Each field is independent. Leaving it only resets an unfinished hold.
local function updateDefenders(site, points)
    local center, nearby, inside = site.base:getPoint(), 0, false
    for _, p in ipairs(points) do
        local d = (p.x-center.x)^2 + (p.z-center.z)^2
        if d <= alertRadius^2 then nearby = nearby + 1 end
        if d <= radius^2 then inside = true end
    end
    site.nearby = nearby
    if not site.guards then
        if nearby == 0 and not site.attacked then return false end
        site.guards = {}
        site.guardCount = math.max(4, math.min(#redTypes, 2+nearby))
    end
    if #site.guards < site.guardCount then
        for i=#site.guards+1,site.guardCount do
            local name = "Coast-Guard-" .. site.id .. "-" .. i
            spawnVehicle(site, name, redTypes[i], site.positions[i+1], i+1)
            site.guards[i] = name
        end
        Convoy.replace(site)
        env.info("[Coastline] alerted " .. site.name .. " guards=" .. site.guardCount)
    end
    local remaining = site.aaCount + (site.convoy and site.convoy.arrived or 0)
    for _,name in ipairs(site.guards) do
        if living(name) then remaining = remaining+1 end
    end
    site.halt = remaining == 0
    return inside
end

local function capture(site, now)
    setOwner(site.base, BLUE)
    if site.base:getCoalition() ~= BLUE then return end
    site.owner, site.halt, site.attacked = BLUE, false, nil
    site.guards, site.guardCount, site.nearby, site.holdStart = nil, nil, nil, nil
    -- The departing side's turnaround timer must not delay the new patrol.
    site.patrol, site.nextLaunch, site.nextParkingLog = nil, now, nil
    site.players = 0
    refreshFacilities(site, now)
    deployAA(site, site.replacements.aa)
    updateAA(site)
    Convoy.replace(site)
    act.setUserFlag(1000+site.id, BLUE)
    Patrol.update(site, now)
    env.info("[Coastline] " .. site.name .. " captured by blue hangars=" .. site.capacity ..
        " defenses=" .. site.aaCount .. " patrol=" .. Patrol.count(site))
    notice(site.label .. "已由蓝方接管。跑道开放，机库 " .. site.capacity .. "/" .. #site.hangars ..
        "，防空 " .. site.aaCount .. "。可从此场动态出生。")
end

local function updateCapture(site, now, inside)
    if not inside or not site.halt or Patrol.count(site) > 0 then
        if site.holdStart then notice(site.label .. "占领中断，计时已重置。") end
        site.holdStart = nil
    elseif not site.holdStart then
        site.holdStart = now
        notice(site.label .. "已清场，蓝方在 6 公里内连续停留 60 秒即可接管。")
    elseif now-site.holdStart >= holdSeconds then
        capture(site, now)
    end
end

local airbases = {}
for _,base in pairs(world.getAirbases()) do
    if base:getDesc().category == Airbase.Category.AIRDROME then airbases[base:getID()] = base end
end
for _, site in ipairs(fields) do
    site.base = assert(airbases[site.id] or Airbase.getByName(site.name), "Missing airbase " .. site.name)
    site.name = site.base:getName()
    setOwner(site.base, site.owner)
    SiteLayout.prepare(site, FieldConfig[site.id], HangarTemplates)
    site.hangars = {}
    site.capacity, site.players = 0, 0
    deployAA(site)
    if homeFlags[site.id] then act.setUserFlag(homeFlags[site.id], 0) end
    for i=1,FieldConfig[site.id].hangars do
        site.hangars[i] = {name="Hangar-" .. site.id .. "-" .. i, rebuild=0}
    end
end
world.addEventHandler({onEvent=function(_, event)
    if event.id == world.event.S_EVENT_BIRTH and event.initiator and event.initiator.getID then
        launches[event.initiator:getID()] = nil
    end
end})
Runway.init(fields, onHit)
Carrier.init()
AirOps.init(fields)
Patrol.init(fields)
Awacs.init()
Convoy.init(fields, living, radius)
local nextReport = 0
local function tick(now)
    local total, airborne, hangars, defenses = 0, 0, 0, 0
    Carrier.update(now)
    Awacs.update(now)
    Ground.update(now)
    countPlayers()
    local points, redFields = samplePlayers(), 0
    for _, site in ipairs(fields) do
        infrastructure(site, now)
        updateAA(site)
        Convoy.update(site, now, winner)
        -- Ground losses stop replacement flights before the launch check.
        local inside = site.owner == RED and updateDefenders(site, points)
        Patrol.update(site, now)
        if site.owner == RED then updateCapture(site, now, inside) end
        if site.owner == RED then redFields = redFields + 1 end
        hangars = hangars + site.capacity
        defenses = defenses + site.aaCount
        total = total + Patrol.count(site)
        if site.patrol then airborne = airborne + site.patrol.airCount end
    end
    if now >= nextReport then
        env.info("[Coastline] airfields=" .. #fields .. " hangars=" .. hangars .. " defenses=" .. defenses ..
            " CAP(total/air)=" .. total .. "/" .. airborne ..
            " support(total/air/station) AWACS=" .. Awacs.count(true) .. " tanker=" .. Awacs.count(false) ..
            " t=" .. math.floor(now))
        env.info("[Coastline] carriers "..Carrier.summary())
        nextReport=now+(now<1200 and 60 or 300)
    end
    syncAirfields()
    Convoy.dispatchPending(now)
    if not winner and redFields == 0 then
        winner = BLUE
        act.setUserFlag(900, 1)
        act.setUserFlag(910, 1)
        notice("蓝方已控制全部 21 座机场，战役胜利。")
    end
end
local function run(_, now)
    local ok, why = pcall(tick, now)
    if not ok then
        env.error("[Coastline] " .. tostring(why))
        return now + 30
    end
    return now + (winner and 15 or step)
end
env.info("[Coastline] ready: " .. MissionTitle .. ", blue co-op, 21 fields, two carriers")
env.info("[Coastline] weather " .. Scenario.log)
timer.scheduleFunction(run, nil, run(nil, timer.getTime()))
