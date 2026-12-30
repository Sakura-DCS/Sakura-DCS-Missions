local airbases = {}
for _,base in pairs(world.getAirbases()) do
    if base:getDesc().category == Airbase.Category.AIRDROME then airbases[base:getID()] = base end
end
for _, site in ipairs(fields) do
    site.base = assert(airbases[site.id] or Airbase.getByName(site.name), "Missing airbase " .. site.name)
    site.name = site.base:getName()
    setOwner(site.base, site.owner)
    SiteLayout.prepare(site, FieldConfig[site.id])
    site.players,site.runway=0,runwayHP
    deployAA(site)
    if homeFlags[site.id] then act.setUserFlag(homeFlags[site.id], 0) end
end
world.addEventHandler({onEvent=function(_, event)
    if event.id == world.event.S_EVENT_BIRTH and event.initiator and event.initiator.getID then
        launches[event.initiator:getID()] = nil
    end
end})
Carrier.init()
AirOps.init(fields)
Runway.init(fields,onHit,Fleet.shelterHit)
Patrol.init(fields)
Fleet.init(fields)
Awacs.init(fields)
Convoy.init(fields, living, radius)
local nextReport = 0
local function tick(now)
    local total, airborne, stands, defenses = 0, 0, 0, 0
    Fleet.update(now)
    Patrol.training(now)
    Carrier.update(now)
    Awacs.update(now)
    Ground.update(now)
    countPlayers()
    Tower.update(launches,fields,now)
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
        stands = stands + site.capacity
        defenses = defenses + site.aaCount
        total = total + Patrol.count(site)
        if site.patrol then airborne = airborne + site.patrol.airCount end
    end
    if now >= nextReport then
        env.info("[Coastline] airfields=" .. #fields .. " stands=" .. stands .. " defenses=" .. defenses ..
            " CAP(total/air)=" .. total .. "/" .. airborne ..
            " support(total/air/station) AWACS=" .. Awacs.count(true) .. " tanker=" .. Awacs.count(false) ..
            " t=" .. math.floor(now))
        env.info("[Coastline] carriers "..Carrier.summary())
        env.info("[IronAir] BLUE "..Patrol.report(BLUE).." RED "..Patrol.report(RED))
        nextReport=now+(now<1200 and 60 or 300)
    end
    Patrol.sorties(now)
    Fleet.sync()
    syncAirfields()
    Convoy.dispatchPending(now)
    AirportLife.update(fields,points,now)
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
-- Remove stand objects promptly on first motion, independently of the campaign tick.
timer.scheduleFunction(function(_,now)
    local safe,err=pcall(Parking.update,fields,launches,now)
    if not safe then env.warning("[IronParking] "..tostring(err)) end
    local ok,why=pcall(StandCrew.update,fields,launches,now)
    if not ok then env.warning("[StandCrew] "..tostring(why)) end
    return now+1
end,nil,timer.getTime()+1)
