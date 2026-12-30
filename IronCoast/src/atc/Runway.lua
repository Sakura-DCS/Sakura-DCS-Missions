-- DCS mission sandbox. Cache the simulated runway surfaces once per mission.
local Runway = {}
do
    local function indexRunways(fields)
        local strips, covered = {}, 0
        for _, site in ipairs(fields) do
            local before = #strips
            local ok, rows = pcall(function() return site.base:getRunways() end)
            -- DCS can return a zero-based list or both directions of one strip.
            for _, r in pairs(ok and rows or {}) do
                local p = r.position
                if p and p.x and p.z and r.course and (r.length or 0) > 0 and (r.width or 0) > 0 then
                    local c, s = math.cos(r.course), -math.sin(r.course)
                    local duplicate = false
                    for i=before+1,#strips do
                        local a = strips[i]
                        if (p.x-a.x)^2 + (p.z-a.z)^2 < 1 and math.abs(a.c*c + a.s*s) > 0.99999 then
                            duplicate = true
                            break
                        end
                    end
                    if not duplicate then
                        strips[#strips+1] = {site=site, x=p.x, z=p.z, c=c, s=s,
                                             along=r.length/2, across=r.width/2}
                    end
                end
            end
            if #strips > before then
                covered = covered + 1
            else
                env.warning("[Coastline] no runway data for " .. site.name)
            end
        end
        env.info("[Coastline] runways=" .. #strips .. " fields=" .. covered .. "/" .. #fields)
        return strips
    end

    local function findField(strips, point)
        if not point then return end
        for _, r in ipairs(strips) do
            local dx, dz = point.x-r.x, point.z-r.z
            if math.abs(dx*r.c + dz*r.s) <= r.along and math.abs(dz*r.c - dx*r.s) <= r.across then
                return r.site
            end
        end
    end

    -- A terrain strike need not emit a DCS HIT event. Check only the terminal
    -- sample after the object disappears, never a forecast from high altitude.
    local function terminalPoint(t, now)
        if not t.point or t.agl > 100 or t.agl < -3 or t.velocity.y >= 0 then return end
        local v = t.velocity
        local speed = math.sqrt(v.x*v.x + v.y*v.y + v.z*v.z)
        local dir = {x=v.x/speed, y=v.y/speed, z=v.z/speed}
        local distance = speed * math.min(0.25, now-t.last+0.04) + 2
        local hit = land.getIP(t.point, dir, distance)
        if hit then return hit end
        if t.agl <= 2 then return t.point end
    end

    -- Use DCS payload data only. Never substitute the total weapon mass.
    local function payload(desc)
        local w = desc.warhead or {}
        local value = tonumber(w.explosiveMass) or 0
        if value <= 0 then value = tonumber(w.shapedExplosiveMass) or 0 end
        if value > 0 and value < math.huge then return value end
    end

    function Runway.init(fields, onHit, onShelter)
        if not (world and world.event and world.event.S_EVENT_SHOT and world.addEventHandler
             and Weapon and Weapon.Category and land and land.getIP and land.getHeight) then return end
        local strips, active = indexRunways(fields), {}
        local missing = {}
        -- Native type-68 stands can be closer than two damage radii.
        -- Resolve the closest one before checking whether it is already lost.
        local function shelterImpact(t, p)
            if not onShelter or t.shelterResolved or not p or not p.x or not p.z then return end
            local field, nearest, best = nil, nil, 15^2
            for _, site in ipairs(fields) do
                for _, h in pairs(site.shelters or {}) do
                    local d = (p.x-h.pos.x)^2 + (p.z-h.pos.z)^2
                    if d < best or (d == best and (not nearest or h.id < nearest.id)) then
                        field, nearest, best = site, h, d
                    end
                end
            end
            if nearest then
                t.shelterResolved = true
                if not nearest.lost then onShelter(field, nearest, t.damage) end
            end
        end
        local function sample(t, now)
            if now > t.expires then return end
            if not t.weapon:isExist() then
                local p = terminalPoint(t, now)
                local site = findField(strips, p)
                if site then onHit(site, t.damage) end
                if not t.hitObject then shelterImpact(t, p) end
                return
            end
            local p = t.weapon:getPoint()
            t.point, t.velocity, t.last = p, t.weapon:getVelocity(), now
            t.agl = p.y - land.getHeight({x=p.x, y=p.z})
            return now + (t.agl > 500 and 0.4 or t.agl > 120 and 0.12 or 0.04)
        end
        local function tick(t, now)
            local ok, nextTime = pcall(sample, t, now)
            if not ok or not nextTime then active[t.id] = nil end
            if ok then return nextTime end
            env.warning("[Coastline] runway tracking stopped: " .. tostring(nextTime))
        end
        local listener = {}
        function listener:onEvent(event)
            if not event or not event.weapon then return end
            local w = event.weapon
            local id = w.id_ or w
            if event.id == world.event.S_EVENT_HIT then
                local t = active[id]
                if t and onShelter and not t.shelterResolved and event.target then
                    local known, category = pcall(function() return event.target:getCategory() end)
                    if known and category and Object and Object.Category and category == Object.Category.SCENERY then
                        local located, p = pcall(function() return event.target:getPoint() end)
                        if located then shelterImpact(t, p) end
                    else
                        -- A weapon that hit an aircraft above a stand
                        -- must not also count as a projected terrain hit.
                        t.hitObject = true
                    end
                end
                return
            end
            if event.id ~= world.event.S_EVENT_SHOT or active[id] or not w:isExist() then return end
            local desc = w:getDesc()
            if not desc or not desc.category then return end
            local cat = Weapon.Category
            if desc.category ~= cat.BOMB and desc.category ~= cat.ROCKET and desc.category ~= cat.MISSILE then return end
            local damage = payload(desc)
            if not damage then
                local kind = desc.typeName or "unknown"
                if not missing[kind] then
                    missing[kind] = true
                    env.info("[IronCoast] no explosive payload for " .. kind)
                end
                return
            end
            local now = timer.getTime()
            local track = {id=id, weapon=w, expires=now+600, damage=damage}
            active[id] = track
            local nextTime = tick(track, now)
            if nextTime then timer.scheduleFunction(tick, track, nextTime) end
        end
        world.addEventHandler(listener)
    end
end
