local fields = {}
for i,id in ipairs(FieldOrder) do
    local a = AirfieldData[id]
    fields[i] = {id=id, name=a.name, label=a.zh, owner=FieldConfig[id].owner=="BLUE" and BLUE or RED}
end
local winner
local runwayHP = 1200
local repairTime = 15 * 60
local homeFlags = {[29]="COASTLINE_TBILISI_CLOSED", [12]="COASTLINE_ANAPA_CLOSED"}
-- Keep telemetry out of chat and off the players' HUDs. Zero means no data.
local function availableSlots(s)
    if s.owner ~= BLUE or s.closed then return 0 end
    local free=0
    for _,slot in pairs(s.base:getParking(true) or {}) do
        local id=slot.Term_Index
        if s.apron[id] and not (s.playerParking and s.playerParking[id])
            and not (s.shelters[id] and s.shelters[id].lost) then free=free+1 end
    end
    return math.min(s.capacity,free)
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
        notice(site.label .. "跑道关闭。暂停 AI 放行，最后一次有效命中 15 分钟后修复。")
    end
    syncAirfields()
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
