-- Native patrol with a bounded recovery track for blue players.
local Carrier = {}
do
    local blue, red = coalition.side.BLUE, coalition.side.RED
    -- Distances in metres, times in mission seconds.
    local planRadius, stopRadius, homeRadius = 24000, 26000, 500
    local runLength, windowSeconds, positioningTimeout = 20000, 20*60, 90*60
    local ships = {
        [blue] = {name="CVN-74 Stennis", team="blue", frequency=RadioPlan.carrier.blue},
        [red] = {name="CV Admiral Kuznetsov", team="red", frequency=RadioPlan.carrier.red},
    }

    local function routeFor(s)
        local teams = env.mission and env.mission.coalition
        for _, nation in ipairs(teams and teams[s.team] and teams[s.team].country or {}) do
            for _, group in ipairs(nation.ship and nation.ship.group or {}) do
                if group.units[1].name == s.name then return group.route.points end
            end
        end
    end

    local function deepWater(points)
        if not points or not land or not land.getSurfaceType then return nil end
        local water = land.SurfaceType and land.SurfaceType.WATER or 3
        -- WP17 repeats WP1. Recovery tracks are open paths.
        for i=1,#points-1 do
            local p,q=points[i],points[i+1]
            local dx, dy = q.x-p.x, q.y-p.y
            local length = math.sqrt(dx*dx + dy*dy)
            if length < 1 then return false end
            local n = math.ceil(length / 400)
            for k=0,n do
                local x, y = p.x + dx*k/n, p.y + dy*k/n
                for offset=-800,800,800 do
                    local pt = {x=x-dy*offset/length, y=y+dx*offset/length}
                    if land.getSurfaceType(pt) ~= water then return false end
                end
            end
        end
        return true
    end

    local function onDeath(_, event)
        if not event or not event.initiator or not world.event.S_EVENT_DEAD
           or event.id ~= world.event.S_EVENT_DEAD then return end
        local ok, name = pcall(function() return event.initiator:getName() end)
        if not ok then return end
        for _, s in pairs(ships) do
            if s.name == name then s.death = true end
        end
    end

    function Carrier.init()
        world.addEventHandler({onEvent=onDeath})
        for _, s in pairs(ships) do
            local ok, water = pcall(function()
                s.route = routeFor(s)
                -- Opposite corners of the closed racetrack.
                local a,b=s.route[1],s.route[(#s.route+1)/2]
                s.center={x=(a.x+b.x)/2,y=(a.y+b.y)/2}
                return deepWater(s.route)
            end)
            s.unsafe = not ok or water ~= true
            env.info("[Coastline] " .. s.name .. " water=" ..
                (not s.unsafe and "verified" or (water == false and "unsafe" or "unavailable")))
        end
    end

    local function distance(a,b)
        return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)
    end

    local function waypoint(s,x,y)
        return {x=x,y=y,type="Turning Point",action="Turning Point",
            speed=s.route[1].speed,speed_locked=true,task={id="ComboTask",params={tasks={}}}}
    end

    local function assign(ship,points)
        ship:getGroup():getController():setTask({id="Mission",params={route={points=points}}})
    end

    local function status(r,now)
        if r.returning then return "Recovery closed. Returning to the patrol circuit." end
        if r.untilTime then
            return string.format("Recovery open | %03d° grid | %.1f min left. Contact ATC for clearance.",
                r.course,math.max(0,r.untilTime-now)/60)
        end
        return string.format("Positioning for recovery on %03d° grid. Wait for the opening call.",r.course)
    end

    local function announce(s,text)
        trigger.action.outTextForCoalition(blue,s.name.." | "..text,15,false)
    end

    local function recoveryAxis(ship,p)
        local wind=atmosphere.getWind({x=p.x,y=p.y+20,z=p.z})
        local speed=math.sqrt(wind.x^2+wind.z^2)
        if speed>=1 then return -wind.x/speed,-wind.z/speed end
        local axis=ship:getPosition().x
        return axis.x,axis.z
    end

    local function recoveryTrack(s,here,u,v)
        local points={here}
        local staging
        local finish=waypoint(s,here.x+runLength*u,here.y+runLength*v)
        if distance(finish,s.center)>planRadius then
            -- Recenter on the original patrol area, never on the last request.
            local half=runLength/2
            staging=waypoint(s,s.center.x-half*u,s.center.y-half*v)
            finish=waypoint(s,s.center.x+half*u,s.center.y+half*v)
            points[#points+1]=staging
        end
        points[#points+1]=finish
        local home=s.route[1]
        if distance(finish,home)>homeRadius then points[#points+1]=waypoint(s,home.x,home.y) end
        return points,staging,finish
    end

    function Carrier.request(side)
        local s=ships[side]
        if side~=blue or not s or s.sunk or s.unsafe or s.held or not s.unit or not s.unit:isExist() then
            return "Carrier recovery unavailable."
        end
        local now=timer.getTime()
        if s.run then return status(s.run,now) end
        local ship=s.unit
        if ship:getLife()<ship:getLife0() then return "Recovery unavailable. Ship damaged." end
        local p=ship:getPoint()
        local here=waypoint(s,p.x,p.z)
        here.task=s.route[1].task
        if distance(here,s.center)>planRadius then return "Outside the recovery area." end
        local u,v=recoveryAxis(ship,p)
        local points,staging,finish=recoveryTrack(s,here,u,v)
        if not deepWater(points) then return "No safe recovery track. Continuing patrol." end
        assign(ship,points)
        s.run={staging=staging,finish=finish,u=u,v=v,requested=now,
            course=math.floor(math.deg(math.atan2(v,u))+0.5)%360}
        s.stopped=nil
        return status(s.run,now)
    end

    local function returnHome(s,ship,pos,now)
        local r=s.run
        -- Turn home when the window closes. Keep the original checked
        -- route via the end of the straight if the shortcut crosses land.
        r.returning=true
        local home=s.route[1]
        if distance(pos,home)>homeRadius and distance(pos,s.center)<=planRadius then
            local back={waypoint(s,pos.x,pos.y),waypoint(s,home.x,home.y)}
            back[1].task=home.task
            if deepWater(back) then assign(ship,back) end
        end
        announce(s,status(r,now))
    end

    local function updateRun(s,ship,now,pos)
        local r=s.run
        if r.returning then
            if distance(pos,s.route[1])<homeRadius then
                assign(ship,s.route)
                s.run=nil
                announce(s,"Patrol resumed.")
            end
            return
        end
        if r.staging and now-r.requested<positioningTimeout then
            if distance(pos,r.staging)>1500 then return end
            r.staging=nil
        end
        local dx,dy=r.finish.x-pos.x,r.finish.y-pos.y
        local left=dx*r.u+dy*r.v
        local axis,vel=ship:getPosition().x,ship:getVelocity()
        local aligned=axis.x*r.u+axis.z*r.v>math.cos(math.rad(3))
            and vel.x*r.u+vel.z*r.v>11 and now>=(s.turnUntil or 0)
            and math.abs(dx*r.v-dy*r.u)<600
        if r.untilTime then
            if now<r.untilTime and aligned and left>700 then return end
        elseif now-r.requested>=15 and aligned and left<=runLength+1
               and left>=s.route[1].speed*windowSeconds+1000 then
            r.untilTime=now+windowSeconds
            announce(s,status(r,now))
            return
        elseif distance(pos,r.finish)>800 and now-r.requested<positioningTimeout then
            return
        end
        returnHome(s,ship,pos,now)
    end

    -- If native looping stops at the shared start/finish, retry one lap.
    -- Never redirect a damaged ship or cut across the circuit mid-leg.
    local function resume(s,ship,now,pos)
        local v=ship:getVelocity()
        if v.x^2+v.z^2>=1 or distance(pos,s.route[1])>homeRadius
           or ship:getLife()<ship:getLife0() then
            s.stopped=nil
            return
        end
        s.stopped=s.stopped or now
        if now-s.stopped<60 or now<(s.retry or 0) then return end
        s.retry=now+300
        assign(ship,s.route)
        env.info("[Coastline] "..s.name.." restarting patrol at circuit start")
    end

    local function observe(s, now)
        if s.sunk then return end
        local ship = Unit.getByName(s.name)
        if ship and ship:isExist() then
            s.seen, s.missing, s.unit = true, nil, ship
            local nose = ship:getPosition().x
            local heading = math.atan2(nose.z,nose.x)
            if s.heading then
                local delta = math.abs((heading-s.heading+math.pi)%(2*math.pi)-math.pi)
                if delta>math.rad(0.5) then s.turnUntil=now+15 end
            end
            s.heading=heading
            -- A burning ship may have zero life while still afloat.
            local p=ship:getPoint()
            local pos={x=p.x,y=p.z}
            if not s.unsafe and distance(pos,s.center)>=stopRadius then
                s.unsafe=true
                s.run=nil
                env.info("[Coastline] "..s.name.." outside patrol boundary")
            end
            if s.unsafe and not s.held then
                ship:getGroup():getController():setTask({id="ShipHoldPoint", params={}})
                s.held = true
                env.info("[Coastline] " .. s.name .. " holding due to unsafe route")
            elseif not s.unsafe then
                if s.run then updateRun(s,ship,now,pos) else resume(s,ship,now,pos) end
            end
            return
        end
        s.unit = nil
        if not s.seen and not s.death then return end
        local group = Group.getByName(s.name .. " group")
        if group and group:isExist() and group:getSize() > 0 and not s.death then
            s.missing = nil
            return
        end
        s.missing = s.missing or now
        -- A confirmed destruction still requires two absent samples. If the
        -- event was lost, require sustained absence of both unit and group.
        if now - s.missing >= (s.death and 5 or 30) then
            s.sunk = true
            env.info("[Coastline] carrier lost " .. s.name)
            trigger.action.outTextForCoalition(s.team == "blue" and blue or red,
                s.name .. " has sunk. Divert to a friendly airfield.", 15, false)
        end
    end

    function Carrier.update(now)
        for _, s in pairs(ships) do
            local ok, why = pcall(observe, s, now)
            if not ok and not s.warned then
                env.info("[Coastline] carrier check " .. s.name .. " " .. tostring(why))
                s.warned = true
            end
        end
    end

    function Carrier.summary()
        local lines = {}
        for _,side in ipairs({blue,red}) do
            local s=ships[side]
            if s.unit and s.unit:isExist() then
                local v=s.unit:getVelocity()
                lines[#lines+1]=string.format("%s %.1fkt",s.name,math.sqrt(v.x*v.x+v.z*v.z)*1.943844)
            else
                lines[#lines+1]=s.name..(s.sunk and " sunk" or " missing")
            end
        end
        return table.concat(lines,", ")
    end

    -- Estimate remaining straight-line time from the current bow vector.
    -- Do not call this a landing clearance: a ship may turn before the waypoint.
    local function recovery(s)
        if s.held or not s.unit or not s.route then return nil end
        local p,v,axis=s.unit:getPoint(),s.unit:getVelocity(),s.unit:getPosition().x
        local wind=atmosphere.getWind({x=p.x,y=p.y+20,z=p.z})
        local head=((v.x-wind.x)*axis.x+(v.z-wind.z)*axis.z)*1.943844
        local speed=math.sqrt(v.x*v.x+v.z*v.z)
        local state="Changing legs"
        if s.run then state=status(s.run,timer.getTime())
        elseif speed<1 then state="Stopped or slow"
        elseif timer.getTime()<(s.turnUntil or 0) then state="Turning. Hold approach."
        else
            local remaining=math.huge
            for _,wp in ipairs(s.route) do
                local dx,dz=wp.x-p.x,wp.y-p.z
                local forward=dx*axis.x+dz*axis.z
                if forward>0 and math.abs(dx*axis.z-dz*axis.x)<600 then
                    remaining=math.min(remaining,forward)
                end
            end
            if remaining<math.huge then
                state=string.format("Next waypoint in about %.1f min",remaining/speed/60)
            end
        end
        return string.format("%s  |  %s %.1f kt",state,head>=0 and "Headwind" or "Tailwind",math.abs(head))
    end

    local function navigation(ship)
        local p, axes, velocity = ship:getPoint(), ship:getPosition(), ship:getVelocity()
        local hdg = math.floor(math.deg(math.atan2(axes.x.z, axes.x.x)) + 0.5) % 360
        local knots = math.sqrt(velocity.x^2 + velocity.z^2) * 1.943844
        local position = string.format("Map X %.0f  Z %.0f", p.x, p.z)
        if coord and coord.LOtoLL then
            local lat, lon = coord.LOtoLL(p)
            position = string.format("N %.4f°  E %.4f°", lat, lon)
        end
        local state = "Operational"
        if ship.getLife0 and ship:getLife() < ship:getLife0() then state = "Damaged" end
        return string.format("%s\n%s  |  Grid heading %03d°  Speed %.1f kt",
                             state, position, hdg, knots)
    end

    function Carrier.report(side)
        local s = ships[side]
        if not s then return "Select a coalition first." end
        if s.sunk then return s.name .. " has sunk. Divert to a friendly airfield." end
        local ok, data = pcall(navigation, s.unit)
        local lines = {
            s.name .. "  |  " .. (ok and data or "Position pending"),
            string.format("ATC %.3f MHz AM  |  Radio > ATC > Carrier > Inbound", s.frequency),
        }
        local good,info=pcall(recovery,s)
        if good and info then lines[#lines+1]=info end
        if s.held then lines[#lines+1] = "Safety hold. Patrol boundary or water check failed." end
        if side == blue then
            lines[#lines+1] = "TACAN 74X STN (T/R)  |  ICLS 11"
            lines[#lines+1]="Link 4A 331.000 MHz  |  ACLS"
            lines[#lines+1] = "F/A-18C: tune TCN and ILS on the UFC, then select guidance on the HSI."
        else
            lines[#lines+1] = "Su-33: select Kuznetsov in return or landing mode and follow the HUD."
        end
        if not s.held then
            lines[#lines+1] = "Check heading before approach. Wait for steady course."
        end
        return table.concat(lines, "\n")
    end
end
-- End Carrier
