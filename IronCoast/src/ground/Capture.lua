local function setOwner(field, side)
    field:autoCapture(false)
    field:setCoalition(side)
end

-- launches is keyed by aircraft ID, so additional crew do not count twice.
local function samplePlayers()
    local points={}
    for _,flight in pairs(launches) do
        points[#points+1]=flight.plane:getPoint()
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
    Fleet.capture(site)
    site.closed,site.reopen,site.runway=false,nil,runwayHP
    if homeFlags[site.id] then act.setUserFlag(homeFlags[site.id],0) end
    deployAA(site, site.replacements.aa)
    updateAA(site)
    Convoy.replace(site)
    act.setUserFlag(1000+site.id, BLUE)
    Patrol.plan()
    Patrol.update(site, now)
    env.info("[Coastline] " .. site.name .. " captured by blue stands=" .. site.capacity ..
        " defenses=" .. site.aaCount .. " patrol=" .. Patrol.count(site))
    notice(site.label .. "已由蓝方接管。跑道开放，机位 " .. site.capacity .. "/" .. site.nativeCapacity ..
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
