-- Blue cooperative campaign against AI defenders.
local BLUE, RED = coalition.side.BLUE, coalition.side.RED
local act = trigger.action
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
local runwayHP, hangarHP = 1200, 250
local repairTime = 15 * 60
local homeFlags = {[29]="COASTLINE_TBILISI_CLOSED", [12]="COASTLINE_ANAPA_CLOSED"}
-- Keep telemetry out of chat and off the players' HUDs. Zero means no data.
local function availableSlots(s)
    if s.owner ~= BLUE or s.closed then return 0 end
    return math.max(0, s.capacity - Patrol.count(s) - Patrol.extra(s) - s.players)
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

local function onHit(site, damage)
    local now = timer.getTime()
    if site.reopen and now >= site.reopen then
        site.runway, site.closed = runwayHP, false
        if homeFlags[site.id] then act.setUserFlag(homeFlags[site.id], 0) end
    end
    site.attacked, site.reopen = true, now + repairTime
    site.runway = math.max(0, site.runway - damage)
    env.info("[IronCoast] "..site.name.." runway HP="..site.runway)
    if site.runway == 0 and not site.closed then
        site.closed = true
        if homeFlags[site.id] then act.setUserFlag(homeFlags[site.id], 1) end
        notice(site.label .. "跑道关闭。暂停起飞，最后一次有效命中 15 分钟后修复。")
    end
    syncAirfields()
end

local function onHangar(site, h, damage)
    site.attacked = true
    h.hp = math.max(0, h.hp - damage)
    env.info("[IronCoast] "..h.name.." HP="..h.hp)
    if h.hp > 0 then return end
    h.lost = true
    if h.seen then site.capacity = math.max(0, site.capacity - 1) end
    syncAirfields()
    notice(site.label .. "一座机库失效。本场玩家与 AI 合计上限降至 " .. site.capacity .. " 架。")
    local obj = StaticObject.getByName(h.name)
    if obj and obj:isExist() and obj:getLife() > 0 then obj:destroy() end
end

local function rebuildHangar(site, hangar)
    local data = {dead=false}
    for k, v in pairs(HangarTemplates[hangar.name]) do data[k] = v end
    local nation = site.owner == BLUE and country.id.USA or country.id.RUSSIA
    -- A retry may find that the previous creation actually succeeded.
    local old = StaticObject.getByName(hangar.name)
    if old and old:isExist() then
        if old:getLife() > 0 then return old end
        return nil
    end
    return coalition.addStaticObject(nation, data)
end

local function infrastructure(site, now)
    if site.reopen and now >= site.reopen then
        local closed = site.closed
        site.runway, site.closed, site.reopen = runwayHP, false, nil
        if homeFlags[site.id] then
            act.setUserFlag(homeFlags[site.id], 0)
        end
        if closed then notice(site.label .. "跑道已修复。") end
        env.info("[Coastline] runway repaired " .. site.name)
    end
    local capacity = 0
    for i, hangar in ipairs(site.hangars) do
        if not hangar.lost then
            -- DCS can destroy the visual model before the campaign HP runs out.
            -- Preserve the same logical hangar, HP and slot across model changes.
            local current = StaticObject.getByName(hangar.name)
            if hangar.seen and not hangar.rebuild and
               (not current or not current:isExist() or current:getLife() <= 0) then
                local data = HangarTemplates[hangar.name]
                local ok, point = pcall(site.position, 20 + i)
                if not ok then
                    env.warning("[IronCoast] no free replacement position for "..hangar.name)
                    point = {data.x, data.y}
                end
                HangarTemplates[hangar.name] = nil
                hangar.models = (hangar.models or 0) + 1
                hangar.name = "Hangar-"..site.id.."-"..i.."-"..site.generation.."-m"..hangar.models
                data.name, data.x, data.y = hangar.name, point[1], point[2]
                HangarTemplates[hangar.name] = data
                hangar.rebuild = now
            end
            if hangar.rebuild and now >= hangar.rebuild then
                local ok, obj = pcall(rebuildHangar, site, hangar)
                if ok and obj then
                    hangar.rebuild, hangar.seen = nil, true
                else
                    hangar.rebuild = now + 15
                    env.warning("[Coastline] retry rebuild " .. hangar.name .. " " .. tostring(obj))
                end
            end
            if hangar.seen then capacity = capacity + 1 end
        end
    end
    site.capacity = capacity
end

-- Never reuse a dead object's name or its footprint. Re-flag only intact
-- hangars in place. The original ruins stay outside the active roster.
local function refreshFacilities(site, now)
    site.closed, site.reopen, site.capacity, site.runway = false, nil, 0, runwayHP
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
        h.name = "Hangar-" .. site.id .. "-" .. i .. "-" .. site.generation
        template.name = h.name
        HangarTemplates[h.name] = template
        h.seen, h.lost, h.rebuild, h.hp = false, false, now, hangarHP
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
        elseif s.players + Patrol.count(s) + Patrol.extra(s) >= s.capacity then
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

local function setOwner(field, side)
    field:autoCapture(false)
    field:setCoalition(side)
end

-- launches is keyed by aircraft ID, so additional crew do not count twice.
local function samplePlayers()
    local points={}
    for _,flight in pairs(launches) do
        if not flight.denied then points[#points+1]=flight.plane:getPoint() end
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
    Patrol.retire(site)
    site.nextLaunch, site.nextParkingLog = now, nil
    site.players = 0
    site.generation = site.generation + 1
    refreshFacilities(site, now)
    deployAA(site, site.replacements.aa)
    updateAA(site)
    Convoy.replace(site)
    act.setUserFlag(1000+site.id, BLUE)
    Patrol.plan()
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
    site.generation, site.runway = 0, runwayHP
    site.hangars = {}
    site.capacity, site.players = 0, 0
    deployAA(site)
    if homeFlags[site.id] then act.setUserFlag(homeFlags[site.id], 0) end
    for i=1,FieldConfig[site.id].hangars do
        site.hangars[i] = {name="Hangar-" .. site.id .. "-" .. i, rebuild=0, hp=hangarHP}
    end
end
world.addEventHandler({onEvent=function(_, event)
    if event.id == world.event.S_EVENT_BIRTH and event.initiator and event.initiator.getID then
        launches[event.initiator:getID()] = nil
    end
end})
Runway.init(fields, HangarTemplates, onHit, onHangar)
Carrier.init()
AirOps.init(fields)
Patrol.init(fields)
Awacs.init(fields)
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
        Convoy.update(site, now)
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
        env.info("[IronAir] BLUE "..Patrol.report(BLUE).." RED "..Patrol.report(RED))
        nextReport=now+(now<1200 and 60 or 300)
    end
    Patrol.sorties(now)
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
