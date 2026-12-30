-- Shared runway, parking and recovery logic. All clocks use DCS mission seconds.
local AirOps = {}
do
    local bases = {}
    local function log(text) env.info("[IronAir] "..text) end
    AirOps.log = log
    -- Names follow DCS me_action_db. These are mission editor option values.
    AirOps.id = {roe=0, reaction=1, radar=3, formation=5, bingo=6, prohibitAG=17, missileAttack=18, landing=36, lineup=37}
    AirOps.value = {priorityTargets=1, maxRange=0, midRange=2, assigned=2, returnFire=3, hold=4, evade=2, search=2, continuous=3,
        echelonOpen=262146, trailOpen=131074, rtbWithoutAAR=2, straightIn=0, overheadBreak=3}
    local id, value = AirOps.id, AirOps.value
    function AirOps.option(order, name, setting)
        return {id="WrappedAction", enabled=true, auto=false, number=order,
            params={action={id="Option",params={name=name,value=setting}}}}
    end
    -- Minimum terrain clearance for scripted transit points. Native ATC owns
    -- runway selection, taxi clearances, takeoff and the final approach.
    AirOps.floorMSL=Airspace.floorMSL
    function AirOps.init(fields)
        for _,s in ipairs(fields) do
            bases[s.id]=s
            Airspace.init(s)
        end
    end
    function AirOps.available(s,side)
        return s and s.owner==side and not s.closed and s.base:getCoalition()==side
    end
    function AirOps.distance(a,b)
        return math.sqrt((a.x-b.x)^2+(a.z-b.z)^2)
    end
    function AirOps.point(x,y,alt,speed,tasks)
        return {x=x,y=y,alt=alt,alt_type="BARO",speed=speed,name="",type="Turning Point",
            action="Turning Point",speed_locked=true,ETA_locked=false,formation_template="",
            task={id="ComboTask",params={tasks=tasks or {}}}}
    end
    -- Large open stands on Caucasus fields. Match by coordinates as
    -- well as by terminal type, since type 104 also includes smaller aprons.
    local heavy = HeavyStands
    local function large(s,p)
        for _,xy in ipairs(heavy[s.id] or {}) do
            if (p.x-xy[1])^2+(p.z-xy[2])^2 < 20^2 then return true end
        end
        return false
    end
    -- Only parked, departing and terminal aircraft hold stands. Dynamic player
    -- spawns are controlled by DCS, so always recheck its live availability.
    local function parking(s,big,flight,now)
        local stands,locks={},{}
        for other in AirTasking.active() do
            if other~=flight and other.parkingBase==s then
                for id in pairs(other.stands) do locks[id]=true end
            end
        end
        for _,slot in pairs(s.base:getParking(true) or {}) do
            local id,pos,k=slot.Term_Index,slot.vTerminalPos,slot.Term_Type
            local closed=s.shelters[id] and s.shelters[id].lost
            if id and pos and Airspace.fixedWing(k) and not locks[id] and not s.reserved[id]
                and not (s.playerParking and s.playerParking[id])
                and not closed then
                local wide=large(s,pos)
                if not big or k==104 then
                    -- The surveyed heavy apron is a preference, not a whitelist.
                    local rank=slot.fDistToRW or 0
                    if big then rank=rank+(wide and 0 or 300000)
                    else rank=rank+(wide and 300000 or k==68 and 0 or k==72 and 100000 or 200000) end
                    if flight and flight.parkingBase==s and flight.stands[id] then rank=-1 end
                    stands[#stands+1]={id=id,pos=pos,rank=rank,kind=k,heavy=wide}
                end
            end
        end
        table.sort(stands,function(a,b)
            if a.rank==b.rank then return a.id<b.id end
            return a.rank<b.rank
        end)
        return stands
    end
    function AirOps.playerOptions(s)
        local options={}
        for _,slot in ipairs(parking(s,false)) do
            if not s.shelters[slot.id] and not Airspace.onRunway(s,slot.pos) then
                options[#options+1]=slot
            end
        end
        return options
    end
    local function reserveStands(f,s,stands,n)
        f.parkingBase,f.stands=s,{}
        for i=1,n do f.stands[stands[i].id]=true end
    end
    function AirOps.stage(s,side,nation,data,big,now,start)
        local role=big and "Support" or (start and start.role or "CAP")
        local batch=start and start.batch
        if AirTasking.fleet and not batch then return end
        local old=start and start.replacing
        if old and (not old.staged or old.ticket or old.owner~=side or old.role~=role or old.base==s) then return end
        local places=batch and #batch.ready or old and old.count or AirTasking.room(side,role)
        if places<#data.units or not AirOps.available(s,side) or s.halt then return end
        local stands=parking(s,big,nil,now)
        if #stands<#data.units then
            if now>=(s.nextParkingLog or 0) then
                log(data.name.." parking wait at "..s.name.." suitable="..#stands)
                s.nextParkingLog=now+120
            end
            return
        end
        data.uncontrolled=true
        for i,u in ipairs(data.units) do
            u.skill="High"
            if batch then
                assert(u.type==batch.kind and side==batch.side)
                u.onboard_num=batch.ready[i].tail
            end
            local stand=stands[i]
            u.x,u.y,u.alt,u.speed=stand.pos.x,stand.pos.z,stand.pos.y,0
            u.parking,u.parking_landing=stand.id,nil
            u.heading,u.psi=0,0
        end
        local p=stands[1].pos
        data.x,data.y=p.x,p.z
        local fighter=role=="Sweep" or role=="Intercept"
        local departure={
            AirOps.option(1,id.bingo,value.rtbWithoutAAR),
            AirOps.option(2,id.reaction,value.evade),
            AirOps.option(3,id.roe,big and value.hold or (fighter and value.priorityTargets or value.returnFire)),
            AirOps.option(4,id.landing,value.straightIn),
            AirOps.option(5,id.lineup,false),
        }
        if not big then
            departure[6]=AirOps.option(6,id.formation,value.echelonOpen)
        end
        if start and start.enroute then
            for _,task in ipairs(start.enroute) do
                task.number=#departure+1
                departure[#departure+1]=task
            end
        end
        local linked=AirTasking.link(data,departure)
        local dep=AirOps.point(p.x,p.z,p.y,0,departure)
        dep.type,dep.action,dep.airdromeId="TakeOffParking","From Parking Area",s.id
        dep.ETA,dep.ETA_locked,dep.speed_locked=0,true,false
        local climb,exit=Airspace.gates(s)
        local route=data.route.points
        local speed=math.min(165,route[1].speed)
        local out=AirOps.point(exit.x,exit.y,exit.alt,speed,start and start.join)
        out.name="DEP-EXIT"
        local up=AirOps.point(climb.x,climb.y,climb.alt,speed)
        up.name="DEP-CLIMB"
        table.insert(route,1,out)
        table.insert(route,1,up)
        table.insert(route,1,dep)
        local ok,g=pcall(coalition.addGroup,nation,Group.Category.AIRPLANE,data)
        if not ok or not g then
            env.warning("[IronAir] spawn rejected "..data.name.." "..tostring(g))
            return
        end
        log(data.name.." standby "..s.name.." count="..#data.units.." stand="..stands[1].id)
        local f={role=role,link=linked,radar=data.task=="AWACS",name=data.name,owner=side,base=s,
            group=g,born=now,big=big,kind=data.units[1].type,staged=true,phase="冷机待命",
            size=#data.units,count=#data.units,airCount=0}
        reserveStands(f,s,stands,#data.units)
        f.ground,f.originStands={},{}
        for _,unit in ipairs(data.units) do f.originStands[unit.name]=unit.parking end
        -- Transfer an uncommitted alert allocation only once the replacement
        -- physically exists. No sortie or maintenance cycle took place.
        if old then
            if old.group:isExist() then old.group:destroy() end
            AirTasking.release(old)
            log(old.name.." alert allocation transferred to "..s.name)
        end
        if batch then AirTasking.fleet.bind(f,batch,data)
        else AirTasking.register(f) end
        return f
    end
    function AirOps.home(side) return bases[side==coalition.side.BLUE and 29 or 12] end
    function AirOps.members(f)
        if f and f.group and f.group:isExist() then return f.group:getUnits() or {} end
        return {}
    end
    -- The planner must still want this sortie when a runway window opens.
    -- A parked flight owns its stands but neither the runway nor a taxi timer.
    local ticket=0
    local function standby(f,now,requested)
        local s=f.base
        if f.withdrawn or s.halt or not AirOps.available(s,f.owner) then
            f.cancelled=true
        elseif now-f.born<5 then
            return true -- DCS has not necessarily constructed the controller yet.
        else
            local n=0
            for _,u in ipairs(AirOps.members(f)) do
                if u:isExist() and u:getLife()>0 then n=n+1 end
            end
            if n==0 then
                if now-f.born<20 then return true end
                f.lost=true
                return false
            end
            f.count=n
            if not requested then
                f.ticket,f.phase=nil,"冷机待命"
                return true
            end
            if not f.ticket then
                ticket=ticket+1
                f.ticket=ticket
            end
            f.phase="机位等待放行"
            if Airspace.busy(s,now,nil,f) then return true end
            if not f.training then
                -- Reserve only the brief controller initialization window.
                -- Once assigned, the pair jumps older AI tickets at this field.
                local pending=AirTasking.fleet and AirTasking.fleet.training()
                if pending and pending.base==s and now-pending.born<5 then return true end
                for other in AirTasking.active() do
                    if other.base==s and other.staged and other.ticket
                        and (other.training or other.ticket<f.ticket) then return true end
                end
            end
            local ctrl=f.group:getController()
            local ok,err=false,"controller unavailable"
            if ctrl then ok,err=pcall(ctrl.setCommand,ctrl,{id="Start",params={}}) end
            if ok and err~=false then
                f.staged,f.ticket,f.started,f.phase=nil,nil,now,"冷启动"
                if f.batch then AirTasking.fleet.order(f,"start") end
                log(f.name.." start "..s.name.." native ATC")
                return true
            end
            f.retries=(f.retries or 0)+1
            if f.retries<3 then return true end
            env.warning("[IronAir] start failed "..f.name.." "..tostring(err))
            f.cancelled=true
        end
        if f.batch then
            AirTasking.fleet.standDown(f)
        elseif f.group:isExist() then f.group:destroy() end
        log(f.name.." standby cancelled "..s.name)
        return false
    end
    local function suitable(f,s)
        if not AirOps.available(s,f.owner) then return end
        local stands=parking(s,f.big,f)
        if #stands<f.airCount then return end
        return stands
    end
    local arrivalSerial=0
    -- Barksdale AFBI 11-250 4.1.2 is a simulation reference for the visual
    -- pattern, not published minima for the Caucasus. Only DCS flies the break.
    local function visualPattern(site)
        local weather=env.mission and env.mission.weather
        local clouds=weather and weather.clouds
        local visibility=weather and weather.visibility and weather.visibility.distance
        if not clouds or type(visibility)~="number" or not timer or not timer.getAbsTime then return false end
        -- Conservative local daylight window for this map, including winter.
        local hour=timer.getAbsTime()%86400/3600
        if hour<9 or hour>=16 or weather.enable_dust then return false end
        local preset=clouds.preset or ""
        if (clouds.iprecptns or 0)>0 or preset:lower():find("rain",1,true) then return false end
        if preset~="" or clouds.density~=0 then
            if not clouds.base or clouds.base<site.base:getPoint().y+2000*0.3048 then return false end
        end
        -- Live fog overrides the initial mission fog, including a cleared layer.
        local api=world and world.weather
        if api and api.getFogVisibilityDistance then
            local ok,fog=pcall(api.getFogVisibilityDistance)
            if not ok or type(fog)~="number" then return false end
            if fog>0 then visibility=math.min(visibility,fog) end
        elseif weather.enable_fog then
            visibility=math.min(visibility,weather.fog and weather.fog.visibility or 0)
        end
        return visibility>=3*1609.344
    end
    local function canBreak(f,site,now)
        if f.big or f.airCount<2 or f.airCount~=f.count or f.damaged or f.health<0.94
           or f.fuel<AirOps.reserve(f) or (site.request and now<site.request.untilTime)
           or not visualPattern(site) then return false end
        -- FAA Pilot/Controller Glossary, standard formation. A roster alone
        -- does not establish that the wingmen have rejoined after combat.
        local together=0
        for _,u in ipairs(AirOps.members(f)) do
            if u:isExist() and u:inAir() and u:getLife()>0 then
                local p=u:getPoint()
                if AirOps.distance(f.pos,p)>1852 or math.abs(f.pos.y-p.y)>100*0.3048 then return false end
                together=together+1
            end
        end
        return together==f.airCount
    end
    local function divert(f,pos,now)
        local ctrl=f.group:getController()
        if not ctrl then return end
        local emergency=f.health<0.75 or f.fuel<0.15
        local dest,spots,best=nil,nil,math.huge
        for _,s in pairs(bases) do
            local d=AirOps.distance(pos,s.base:getPoint())
            if not emergency and s==f.base then d=0 end
            if d<best then
                local free=suitable(f,s)
                if free then
                    if emergency and Airspace.busy(s,now,f) then d=d+65000 end
                    if d<best then dest,spots,best=s,free,d end
                end
            end
        end
        f.nextCheck=now+10
        local field=dest or (AirOps.available(f.base,f.owner) and f.base) or AirOps.home(f.owner)
        local far=dest and AirOps.distance(pos,dest.base:getPoint())>65000
        local wait=not dest or (not far and Airspace.busy(dest,now,f))
        -- Do not restart an orbit every poll: native AI needs time to turn.
        if wait and f.holding==field and f.dest==dest then return end
        local route={AirOps.point(pos.x,pos.z,pos.y,f.big and 155 or 185)}
        local function add(fix,name,speed)
            local p=AirOps.point(fix.x,fix.y,fix.alt,speed)
            p.name=name
            route[#route+1]=p
        end
        f.dest,f.approach,f.holding=dest,nil,nil
        f.parkingBase,f.stands=nil,{}
        if wait then
            local orbit=Airspace.hold(field,f)
            local a,b=orbit.params.point,orbit.params.point2
            route[2]=AirOps.point(a.x,a.y,orbit.params.altitude,155,{orbit})
            route[3]=AirOps.point(b.x,b.y,orbit.params.altitude,155)
            f.holding=field
            f.phase=dest and "进场等待 "..dest.label or "等待开放"
        else
            local a=dest.base:getPoint()
            local _,_,initial,intercept=Airspace.gates(dest)
            if far then
                -- Keep long transits out of the runway queue. Re-evaluate
                -- availability and parking at the terminal area boundary.
                local d=AirOps.distance(pos,a)
                local x,z=a.x+(pos.x-a.x)*50000/d,a.z+(pos.z-a.z)*50000/d
                add({x=x,y=z,alt=math.max(3900,AirOps.floorMSL(x,z,1200))},"RTB",175)
            else
                reserveStands(f,dest,spots,f.airCount)
                f.approach=dest
            end
            if not emergency then
                add(initial,"ARR-INITIAL",155)
                add(intercept,"ARR-INTERCEPT",135)
            end
            local last=AirOps.point(a.x,a.z,a.y,120)
            last.type,last.action,last.airdromeId="Land","Landing",dest.id
            route[#route+1]=last
            f.phase=(dest==f.base and "返航 " or "备降 ")..dest.label
        end
        -- Decide on terminal admission, after any transit or hold. Keep the
        -- native Land task so DCS owns the runway and individual break turns.
        local overhead=f.approach and canBreak(f,dest,now)
        f.overhead=overhead
        if f.approach then f.phase=f.phase..(overhead and " 编队上空脱离" or " 直线进近") end
        ctrl:setOption(id.roe,value.hold)
        ctrl:setOption(id.landing,overhead and value.overheadBreak or value.straightIn)
        if not f.big then ctrl:setOption(id.formation,overhead and value.echelonOpen or value.trailOpen) end
        ctrl:setTask({id="Mission",params={airborne=true,route={points=route}}})
        if f.batch then AirTasking.fleet.order(f,wait and "hold" or "return",route[2]) end
        log(f.name.." "..f.reason.." "..f.phase)
    end
    function AirOps.rtb(f,reason,now)
        if not f.airborne or f.reason then return end
        arrivalSerial=arrivalSerial+1
        f.queueNo=arrivalSerial
        f.reason=reason
        divert(f,f.pos,now)
    end
    -- Use the lowest fuel fraction in the formation. Extend the reserve for
    -- long transits and holding. This is a simulation policy, not aircraft data.
    function AirOps.reserve(f)
        local nearest=math.huge
        for _,s in pairs(bases) do
            if AirOps.available(s,f.owner) then
                nearest=math.min(nearest,AirOps.distance(f.pos,s.base:getPoint()))
            end
        end
        local distance=AirOps.available(f.base,f.owner) and AirOps.distance(f.pos,f.base.base:getPoint()) or nearest
        return (f.big and 0.24 or 0.27)+math.min(0.15,math.max(0,distance-50000)/1000000)
    end

    -- Track progress per member. A stationary wingman must not cancel an
    -- airborne leader, or be kept alive forever by a moving one.
    local function groundState(f,u,p,moving,now,v)
        local key=u.getName and u:getName() or u
        local m=f.ground[key]
        if not m then m={since=f.started or now,p=p}; f.ground[key]=m end
        if u:inAir() then
            if not m.flew and not f.departed then
                Airspace.liftoff(f.base,f,m,u,now)
                if not f.approach and f.parkingBase==f.base then
                    local origin=f.originStands[key]
                    if origin then f.stands[origin]=nil end
                end
            end
            m.flew,m.since,m.p=true,now,p
            return "air"
        end
        local site=m.flew and (f.dest or f.base) or f.base
        local runway=Airspace.onRunway(site,p)
        local atStand=not runway and Airspace.parked(site,p)
        local area=runway and "runway" or atStand and "stand" or "off-stand"
        local progress=moving or AirOps.distance(p,m.p)>5
        if progress or (m.area and m.area~=area) then m.since,m.p=now,p end
        m.area=area
        if m.flew then
            f.approach=site
            if not m.touch then
                m.touch,m.since=now,now
                log(f.name.." landed "..site.name)
            end
            if not moving and atStand then
                if now-m.since>=60 then return "parked" end
                return "service"
            end
        elseif not AirOps.available(site,f.owner) then
            return "cancelled"
        elseif progress then
            m.taxi=true
            if moving then Airspace.roll(site,f,m,p,now,v) end
        end
        -- DCS exposes runway geometry and stands, not taxiway centre lines
        -- or hold-short clearances. Do not time out an observed traffic hold.
        if not runway and not moving and (Airspace.playerTraffic(site)
            or (site.request and now<site.request.untilTime)) then m.since=now end
        local timeout=(atStand or (not m.flew and not m.taxi and not runway)) and 480 or 180
        if now-m.since>=timeout then
            log(f.name.." "..tostring(key).." stalled "..area.." seconds="..math.floor(now-m.since))
            return m.flew and "blocked arrival" or "blocked departure"
        end
        return m.flew and "inbound" or "departure"
    end
    local function poll(f,now)
        local previous=f.count or f.size
        local n,air,out,stationary,fuel,health=0,0,0,true,1,1
        local remove,cancelled={},0
        local parked=true
        for _,u in ipairs(AirOps.members(f)) do
            if u:isExist() and u:getLife()>0 then
                local p,v=u:getPoint(),u:getVelocity()
                local moving=v.x^2+v.y^2+v.z^2>1
                local state=groundState(f,u,p,moving,now,v)
                if state=="air" or state=="departure" or state=="inbound" or state=="service" then
                    n=n+1
                    if state=="air" then
                        air=air+1
                        if air==1 then f.pos=p end
                    elseif state=="departure" then
                        out=out+1
                        if moving then stationary=false end
                    elseif state=="inbound" then parked=false end
                    fuel=math.min(fuel,u:getFuel() or 1)
                    health=math.min(health,u:getLife()/math.max(1,u:getLife0()))
                else
                    log(f.name.." "..state)
                    if state=="blocked arrival" then f.obstruction=true end
                    if state=="cancelled" or state=="blocked departure" then
                        cancelled=cancelled+1
                        local stand=u.getName and f.originStands[u:getName()]
                        if stand and f.parkingBase==f.base then f.stands[stand]=nil end
                    end
                    if f.batch then AirTasking.fleet.recover(f,u,state,now) end
                    remove[#remove+1]=u
                end
            end
        end
        if #remove>0 then
            -- Only units created by AirOps are in this roster.
            if n==0 then f.group:destroy()
            else for _,u in ipairs(remove) do u:destroy() end end
        end
        f.fuel,f.health,f.count,f.airCount=fuel,health,n,air
        if n==0 then
            if #remove==0 and now-f.born<20 then f.count=previous; return true end
            f.cancelled=not f.airborne and cancelled>0
            f.lost=not f.landed and not f.cancelled and #remove==0
            local s=f.approach or (not f.departed and f.base)
            -- Parked arrivals have already vacated the strip. Retain the
            -- short cleanup margin only after a failure or obstruction.
            if s and (not f.landed or f.obstruction) then s.clearAt=math.max(s.clearAt,now+30) end
            log(f.name..(f.lost and " lost" or " released"))
            return false
        end
        if health<0.94 then f.damaged=true end
        if out==0 and not f.departed then
            f.departed=true
        end
        if air>0 then
            if not f.airborne then
                f.takeoff=now
                f.phase="爬升"
                log(f.name.." airborne")
            end
            if not f.joined and n==air then
                f.joined=true
                if f.size>1 then log(f.name.." all airborne count="..n) end
            end
            f.airborne=true
            f.landed=nil
            if f.reason and now>=(f.nextCheck or 0) then
                local dist=f.dest and AirOps.distance(f.pos,f.dest.base:getPoint()) or math.huge
                local recheck=f.holding or not AirOps.available(f.dest,f.owner)
                if not recheck and f.approach and dist>20000 and air==n then
                    -- Recheck parking before handing off to native final.
                    -- Do not reset an approach once inside the final gate.
                    local available=suitable(f,f.dest)
                    recheck=not available
                    if available then reserveStands(f,f.dest,available,air) end
                    if f.overhead and not canBreak(f,f.dest,now) then recheck=true end
                end
                if recheck or (not f.approach and dist<=65000) then
                    divert(f,f.pos,now)
                else
                    f.nextCheck=now+10
                end
            end
        elseif out==0 then
            f.landed=f.landed or now
            f.phase=parked and "停机坪整备" or "落地滑行"
        else
            if not stationary and not f.taxi then
                f.taxi=now
                log(f.name.." taxi "..f.base.name)
            end
            f.phase=not f.taxi and "冷启动" or (stationary and "等待放行" or "滑行")
        end
        return true
    end
    function AirOps.poll(f,now,requested)
        local before=f.count or f.size
        local alive
        if f.staged then alive=standby(f,now,requested)
        else alive=poll(f,now) end
        if f.batch then
            if not alive then
                AirTasking.fleet.finish(f,now)
                AirTasking.release(f)
            end
        elseif not alive then
            AirTasking.service(f,before,now+AirOps.turnaround(f))
            AirTasking.release(f)
        elseif f.count<before then
            AirTasking.service(f,before-f.count,now+(f.big and 600 or 300))
        end
        return alive
    end
    function AirOps.turnaround(f)
        if f.cancelled then return 30 end
        if f.lost then return f.big and 600 or 300 end
        return (f.big and 900 or 600)+(f.damaged and 900 or 0)
    end
end
