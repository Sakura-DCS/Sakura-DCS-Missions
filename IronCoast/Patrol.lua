-- Prepended to Coastline.lua by the mission builder. No separate scheduler.
local Patrol = {}
do
    local serial, reliefDelay = 0, 180
    local fields, profiles = {}, {}
    local zoneRadius, scanPeriod = 15000, 15
    local function distance2(a,b)
        return (a.x-b.x)^2 + (a.z-b.z)^2
    end

    -- One terrain survey per airport, never per aircraft or per simulation frame.
    local function profile(site)
        if profiles[site.id] then return profiles[site.id] end
        local c, top = site.base:getPoint(), 0
        if land and land.getHeight then
            for i=-4,4 do
                for j=-4,4 do
                    top = math.max(top, land.getHeight({x=c.x+i*3000,y=c.z+j*3000}))
                end
            end
        end
        local layer = site.id % 6
        local angle = layer * math.pi/6
        local dx, dy = math.cos(angle), math.sin(angle)
        local function along(m)
            return {x=c.x+m*dx, y=c.z+m*dy}
        end
        local r = {alt=math.max(4100,top+1600) + layer*300, angle=angle, dx=dx, dy=dy,
                   start=along(-7800), a=along(-3900), b=along(3900)}
        profiles[site.id] = r
        return r
    end

    local function payload(blue)
        local p = {}
        local function equip(a, b, clsid)
            p[a], p[b] = {CLSID=clsid}, {CLSID=clsid}
        end
        if blue then
            equip(3, 9, "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}")
            equip(4, 7, "{8D399DDA-FF81-4F14-904D-099B34FE7918}")
            return {fuel=6103, gun=100, chaff=120, flare=60, pylons=p}
        end
        equip(2, 9, "{FBC29BFE-3D24-4C64-B81D-941239D12249}")
        equip(4, 7, "{E8069896-8435-4B90-95C0-01A03AE6E400}")
        return {fuel=7800, gun=100, chaff=96, flare=96, pylons=p}
    end

    local function waypoint(x, y, alt, eta, tasks)
        return {x=x, y=y, alt=alt, speed=195, alt_type="BARO", name="",
            action="Turning Point", type="Turning Point", ETA=eta,
            ETA_locked=eta==0, speed_locked=eta~=0, formation_template="",
            task={id="ComboTask", params={tasks=tasks}}}
    end

    local function option(order, name, value)
        return {id="WrappedAction", enabled=true, auto=false, number=order,
                params={action={id="Option", params={name=name, value=value}}}}
    end

    local function launch(site, capacity, now)
        serial = serial + 1
        local id, center = site.id, site.base:getPoint()
        local blue = site.owner == coalition.side.BLUE
        local nation = blue and country.id.USA or country.id.RUSSIA
        local name = "Coast-CAP-" .. id .. "-" .. serial
        local r = profile(site)
        local alt = r.alt
        local point = {x=center.x, y=center.z}
        local x, y = r.start.x, r.start.y
        local flight = 1 + (id % 9)
        local units = {}
        for i=1,capacity do
            local call = blue and {6, flight, i, name="Ford" .. flight .. i} or 500 + 2*id + i
            units[i] = {
                type=blue and "F-15C" or "Su-27", name=name .. "-" .. i, callsign=call,
                skill="Average", onboard_num=tostring(600 + 2*id + i), payload=payload(blue),
                x=x-(i-1)*(150*r.dx+180*r.dy), y=y+(i-1)*(180*r.dx-150*r.dy),
                alt=alt, alt_type="BARO", speed=195, heading=r.angle, psi=-r.angle,
            }
        end
        -- Only designated targets. A general CAP search would pull neighbouring pairs away.
        local defend = {id="EngageTargetsInZone", enabled=true, auto=false, number=2,
            params={point=point, x=point.x, y=point.y, zoneRadius=zoneRadius,
                targetTypes={"Planes","Helicopters"}, priority=0}}
        -- DCS Mission Editor me_action_db and rts_point_tasks option IDs:
        -- designated only, local CAP, evade fire, radar as needed, echelon right.
        local rules = {option(1,0,2), defend, option(3,1,2), option(4,3,2), option(5,5,262146)}
        local orbit = {id="Orbit", enabled=true, auto=false, number=1,
            params={pattern="Race-Track", point=r.a, point2=r.b, altitude=alt, speed=190}}
        local data = {
            name=name, units=units, x=x, y=y, start_time=0, task="CAP", tasks={},
            taskSelected=true, radioSet=false, frequency=blue and 263 or 128, modulation=0,
            communication=false, hidden=false, uncontrolled=false,
            route={points={
                waypoint(x, y, alt, 0, rules),
                waypoint(r.a.x, r.a.y, alt, 20, {orbit}),
                waypoint(r.b.x, r.b.y, alt, 60, {}),
            }},
        }
        local group = coalition.addGroup(nation, Group.Category.AIRPLANE, data)
        if not group then error("Cannot create " .. name) end
        site.patrol = {owner=site.owner, group=group, orbit=orbit, rules=rules,
                       nextScan=now+5+2*(id%6)}
    end

    -- Detection belongs to the individual AI units. Do not supply the controller
    -- with undiscovered units or substitute a scan of the world for its sensors.
    local function contacts(u, c, owner)
        local ctrl = u.getController and u:getController()
        if not ctrl or not ctrl.getDetectedTargets then return 0 end
        local level = 0
        for _, d in ipairs(ctrl:getDetectedTargets() or {}) do
            local o = d.object
            if o and o:isExist() and o.getCategoryEx and o.getCoalition and o.inAir and o:inAir()
               and o:getCoalition() == 3-owner then
                local category = o:getCategoryEx()
                if (category == 0 or category == 1) and (d.visible or d.distance)
                   and distance2(o:getPoint(),c) <= zoneRadius^2 then
                    if d.type then return 2 end
                    level = 1
                end
            end
        end
        return level
    end

    local function spent(u)
        -- Both preset loads carry only air-to-air missiles and a gun.
        local ammo = u.getAmmo and u:getAmmo()
        if not ammo then return false end
        for _, store in ipairs(ammo) do
            if (store.count or 0) > 0 and store.desc and store.desc.category == 1 then return false end
        end
        return true
    end

    local function members(p)
        if p and p.group and p.group:isExist() then return p.group:getUnits() or {} end
        return {}
    end

    function Patrol.count(site)
        local n = 0
        for _, u in ipairs(members(site.patrol)) do
            if u:isExist() and u:getLife() > 0 then n = n + 1 end
        end
        return n
    end

    local function inspect(site, p, now)
        local c, n, far, reason = site.base:getPoint(), 0, 0, nil
        local lead, airborne, exhausted, contact = nil, false, true, 0
        local scan = not p.recovery and now >= p.nextScan
        for _, u in ipairs(members(p)) do
            if u:isExist() and u:getLife() > 0 then
                n = n+1
                local pos = u:getPoint()
                lead = lead or pos
                far = math.max(far, distance2(pos,c))
                if p.recovery then
                    airborne = airborne or not u.inAir or u:inAir()
                else
                    if u:getFuel() < 0.20 then reason = reason or "低油" end
                    if u.getLife0 and u:getLife() < 0.4*u:getLife0() then reason = "受损" end
                    if scan then
                        exhausted = exhausted and spent(u)
                        -- Detection lists can contain handles removed on this simulation tick.
                        local ok, level = pcall(contacts,u,c,p.owner)
                        if ok then contact = math.max(contact, level) end
                    end
                end
            end
        end
        if scan then
            p.nextScan, p.contact = now + scanPeriod, contact
            if exhausted and n > 0 then reason = reason or "弹尽" end
        end
        return n, reason, far, lead, airborne
    end

    local function usable(s, owner)
        return s and s.owner == owner and not s.closed and not s.halt
    end

    -- A closed runway still permits the flight to divert. A missing destination
    -- sends the flight out of the area instead of landing at a hostile field.
    local function recover(site, p, now, pos, reason)
        local dest, best = nil, math.huge
        for _, field in pairs(fields) do
            if usable(field, p.owner) then
                local d = distance2(pos,field.base:getPoint())
                if field == site then dest = site; break end
                if d < best then dest,best = field,d end
            end
        end
        local finish = dest and dest.base:getPoint() or {x=pos.x,y=pos.y,z=pos.z-24000}
        local seconds = math.sqrt(distance2(pos,finish))/195
        local start = waypoint(pos.x,pos.z,pos.y,0,{option(1,0,3)})
        local final = waypoint(finish.x,finish.z,finish.y,seconds,{})
        if dest then
            final.action, final.type, final.airdromeId = "Landing", "Land", dest.id
            final.speed = 140
        end
        local ctrl = p.group:getController()
        if ctrl.setOption then ctrl:setOption(0,3) end
        ctrl:setTask({id="Mission", params={airborne=true, route={points={start,final}}}})
        p.recovery = {dest=dest, reason=reason, deadline=now + (dest and seconds+360 or seconds)}
    end

    local function canLaunch(site)
        local capacity = math.max(0, math.min(2, (site.capacity or 2) - (site.players or 0)))
        return capacity > 0 and not site.closed and not site.halt, capacity
    end

    function Patrol.status(site)
        local p = site.patrol
        if not p or not p.group or not p.group:isExist() then
            if not canLaunch(site) then return "停飞" end
            return p and p.relieve and "待补" or "待命"
        end
        if p.recovery then
            local dest = p.recovery.dest
            return p.recovery.reason .. (dest == site and "返航" or dest and "备降" or "退出")
        end
        if p.recalled then return "脱离" end
        if p.contact == 2 then return "拦截" end
        if p.contact == 1 then return "识别" end
        return p.relieve and "单机巡逻" or "巡逻"
    end

    function Patrol.clear(site)
        local p = site.patrol
        if p and p.group and p.group:isExist() then p.group:destroy() end
        site.patrol = nil
    end

    function Patrol.update(site, now)
        fields[site.id] = site
        local p = site.patrol
        if p and site.owner ~= p.owner then Patrol.clear(site); p = nil end
        if site.owner ~= coalition.side.BLUE and site.owner ~= coalition.side.RED then return 0 end
        local open, capacity = canLaunch(site)
        if not p then
            if not open then return 0 end
            launch(site, capacity, now)
            return Patrol.count(site)
        end
        local n, reason, far, lead, airborne = inspect(site,p,now)
        -- Hangar damage affects future launches, never a healthy airborne flight.
        -- A surviving aircraft can already satisfy the new one-aircraft limit.
        if n < capacity then
            p.relieve = p.relieve or now + reliefDelay
        else
            p.relieve = nil
        end
        if open and p.relieve and now >= p.relieve then
            Patrol.clear(site)
            launch(site, capacity, now)
            return Patrol.count(site)
        end
        if n == 0 then return 0 end
        if p.recovery then
            local rt = p.recovery
            if not airborne or now >= rt.deadline then
                -- Free the slot only after landing/exit, with a timeout for stuck AI.
                p.group:destroy()
                p.group, p.recovery = nil, nil
                if p.relieve then return 0 end
                site.patrol = nil
                if not open then return 0 end
                launch(site, capacity, now)
                return Patrol.count(site)
            end
            if rt.dest and not usable(rt.dest, p.owner) then recover(site,p,now,lead,rt.reason) end
            return n
        elseif reason then
            recover(site,p,now,lead,reason)
            return n
        end
        -- Explicitly stop a long pursuit, then restore the zone task back at the field.
        if far > 22000^2 and not p.recalled then
            local ctrl = p.group:getController()
            if ctrl.setOption then ctrl:setOption(0,3) end
            ctrl:setTask(p.orbit)
            p.recalled = true
        elseif p.recalled and far < 10000^2 then
            local tasks = {}
            for i,v in ipairs(p.rules) do tasks[i]=v end
            tasks[#tasks+1] = {id="Orbit", enabled=true, auto=false, number=#tasks+1, params=p.orbit.params}
            p.group:getController():setTask({id="ComboTask", params={tasks=tasks}})
            p.recalled = nil
        end
        return n
    end
end
