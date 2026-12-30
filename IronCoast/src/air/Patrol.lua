-- Prepended to Coastline.lua by the mission builder. No separate scheduler.
local Patrol = {}
do
    local serial = 0
    local opt, val, option = AirOps.id, AirOps.value, AirOps.option
    local fields = {}
    local zoneRadius, scanPeriod = 55000, 15
    local function distance2(a,b)
        return (a.x-b.x)^2 + (a.z-b.z)^2
    end

    -- Select the front-facing sector calculated by the Rust planner, then
    -- account for live wind and terrain across both ends and the straight leg.
    local function nearestEnemy(site)
        local c=site.base:getPoint()
        local enemy,nearest=nil,math.huge
        for _,other in pairs(fields) do
            if other.owner~=site.owner then
                local d=distance2(c,other.base:getPoint())
                if d<nearest or (d==nearest and other.id<enemy.id) then enemy,nearest=other,d end
            end
        end
        return enemy,nearest
    end
    local function sectorAxis(site)
        local enemy=nearestEnemy(site)
        return enemy and Sectors[site.id].bearings[enemy.id] or 0
    end
    -- Tbilisi's three bases share one approach sector. Give the first
    -- two patrols separate north and west lanes and Vaziani a cross-leg.
    -- Start offsets in metres from each runway (north, east, grid degrees).
    local lanes={
        [29]={north=27000, east=-12000, heading=337},
        [30]={north=5000, east=-29000, heading=275},
        [31]={north=22000, east=-52000, heading=27},
    }
    local function profile(site)
        local c=site.base:getPoint()
        local sector=Sectors[site.id]
        local lane=site.owner==coalition.side.BLUE and lanes[site.id]
        local angle=lane and math.rad(lane.heading) or sectorAxis(site)+math.pi/2
        local dx,dy=math.cos(angle),math.sin(angle)
        local cx,cy
        if lane then
            cx,cy=c.x+lane.north+Sectors.halfLeg*dx,c.z+lane.east+Sectors.halfLeg*dy
        else
            cx,cy=c.x+Sectors.offset*dy,c.z-Sectors.offset*dx
        end
        local function along(m) return {x=cx+m*dx,y=cy+m*dy} end
        local a,b=along(-Sectors.halfLeg),along(Sectors.halfLeg)
        local alt=math.floor(0.3048*(14000+2000*sector.layer)+0.5)
        local floor=Airspace.legFloor(a,b,2300)
        while alt<floor do alt=alt+1829 end
        local wind=atmosphere.getWind({x=cx,y=alt,z=cy})
        if wind.x*dx+wind.z*dy>0 then angle=angle+math.pi;dx,dy=-dx,-dy;a,b=b,a end
        return {alt=alt,angle=angle,dx=dx,dy=dy,a=a,b=b,center={x=cx,z=cy}}
    end
    local calls = {"Enfield","Springfield","Uzi","Colt","Dodge","Ford","Chevy","Pontiac"}
    local function callFor(id,i)
        local prefix = 1+math.floor((id-12)/8)
        local number = 1+((id-12)%8)
        return {prefix,number,i,name=calls[prefix]..number..i}
    end

    local function launch(site, capacity, now, batch)
        local fleet=AirTasking.fleet
        if fleet and not batch then
            local f=fleet.take(fleet.pick(site,"CAP",capacity),"CAP")
            if f then site.patrol=f end
            return f
        end
        serial = serial + 1
        local id, center = site.id, site.base:getPoint()
        local blue = site.owner == coalition.side.BLUE
        local nation = blue and country.id.USA or country.id.RUSSIA
        local types=AirLoads.types[site.owner].CAP
        local kind=batch and batch.kind or types[(id+(site.capCycle or 0))%#types+1]
        local callId=batch and 11+batch.index or id
        local name = "Coast-CAP-" .. id .. "-" .. serial
        local r = profile(site)
        local alt = r.alt
        local point = {x=center.x, y=center.z}
        local x, y = r.a.x, r.a.y
        local units = {}
        for i=1,capacity do
            local call = blue and callFor(callId,i) or 500 + 2*callId + i
            units[i] = {
                type=kind, name=name .. "-" .. i, callsign=call,
                skill="High", onboard_num=tostring(600 + 2*id + i), payload=AirLoads.payload("CAP",kind),
                x=x-(i-1)*(150*r.dx+180*r.dy), y=y+(i-1)*(180*r.dx-150*r.dy),
                alt=alt, alt_type="BARO", speed=195, heading=r.angle, psi=-r.angle,
            }
        end
        -- Only designated targets. A general CAP search would pull neighbouring pairs away.
        local defend = {id="EngageTargetsInZone", enabled=true, auto=false, number=2,
            params={point=point, x=point.x, y=point.y, zoneRadius=zoneRadius,
                targetTypes={"Planes","Helicopters"}, priority=0}}
        -- The departure remains defensive. Join the local patrol after climb.
        local rules = {option(1,opt.roe,val.assigned), defend, option(3,opt.reaction,val.evade),
            option(4,opt.radar,val.search), option(5,opt.formation,val.echelonOpen)}
        local orbit = {id="Orbit", enabled=true, auto=false, number=1,
            params={pattern="Race-Track", point=r.a, point2=r.b, altitude=alt, speed=155}}
        local data = {
            name=name, units=units, x=x, y=y, start_time=0, task="CAP", tasks={},
            taskSelected=true, radioSet=true, frequency=blue and RadioPlan.combat.blue or RadioPlan.combat.red, modulation=0,
            communication=true, hidden=false,
            route={points={
                AirOps.point(r.a.x,r.a.y,alt,155,{orbit}),
                AirOps.point(r.b.x,r.b.y,alt,155),
            }},
        }
        local f=AirOps.stage(site,site.owner,nation,data,false,now,{join=rules,batch=batch})
        if f then
            f.orbit,f.rules,f.nextScan,f.center=orbit,rules,now+15,r.center
            f.call=blue and callFor(callId,1).name or tostring(501+2*callId)
            f.kind=kind
            if batch then return f end
            site.capCycle=(site.capCycle or 0)+1
            site.patrol=f
        end
    end

    -- Local status uses the same coalition plots as task allocation.
    local function contacts(center,side)
        local level=0
        for _,t in ipairs(AirTasking.picture(side)) do
            if not t.ground and distance2(t.pos,center)<=zoneRadius^2 then
                if t.model~="Unknown" then return 2 end
                level=1
            end
        end
        return level
    end

    local function spent(u)
        -- All local CAP presets carry only air-to-air missiles and a gun as weapons.
        local ammo = u.getAmmo and u:getAmmo()
        if not ammo then return false end
        for _, store in ipairs(ammo) do
            if (store.count or 0) > 0 and store.desc and store.desc.category == 1 then return false end
        end
        return true
    end

    local labels={Intercept="增援拦截",Sweep="对空进攻",Strike="对地进攻",Watch="对地巡逻"}
    local commands,retired={},{}
    -- FighterSweep is an enroute task. The group task name alone does not
    -- create it for dynamically spawned aircraft. Set it before the climb gate.
    local function fighterOrders(intercept)
        return {
            option(1,opt.radar,val.continuous),
            option(2,opt.prohibitAG,true),
            option(3,opt.missileAttack,intercept and val.midRange or val.maxRange),
            {id="EngageTargets",key="FighterSweep",enabled=true,auto=true,number=4,
                params={targetTypes={"Planes"},priority=0,maxDistEnabled=true,maxDist=80000}},
            {id="EngageTargets",enabled=true,auto=false,number=5,
                params={targetTypes={"Helicopters"},priority=1,maxDistEnabled=true,maxDist=25000}},
        }
    end
    local function missionPlan(site,enemy,role,kind)
        local ground=role=="Watch" or role=="Strike"
        local home,dest=site.base:getPoint(),enemy.base:getPoint()
        local watch=role=="Watch"
        local intercept=role=="Intercept"
        -- Both defensive assignments use the screened sector, including
        -- intercepts launched to support a different friendly airport.
        local defended=watch and site or (intercept and enemy)
        local angle=defended and sectorAxis(defended) or math.atan2(dest.z-home.z,dest.x-home.x)
        local dx,dz=math.cos(angle),math.sin(angle)
        local center=dest
        if defended then
            local p=defended.base:getPoint()
            center={x=p.x+Sectors.offset*dx,z=p.z+Sectors.offset*dz}
        end
        local offset=(watch or intercept) and 0 or (ground and 4000 or 12000)
        local function leg(m)
            return {x=center.x-offset*dx-m*dz,y=center.z-offset*dz+m*dx}
        end
        local half=role=="Strike" and 9000 or (ground and 12000 or 20000)
        local a,b=leg(-half),leg(half)
        local alt=math.max(ground and 3200 or 8534,Airspace.legFloor(a,b,1600))
        local speed=(kind=="A-10A" or kind=="Su-25T") and 135 or 190
        local radius=role=="Strike" and 11000 or 22000
        local search={id="EngageTargetsInZone",enabled=true,auto=false,number=2,
            params={point={x=center.x,y=center.z},x=center.x,y=center.z,zoneRadius=radius,
                targetTypes=ground and {"Ground Units"} or {"Planes","Helicopters"},priority=0}}
        local rules={option(1,opt.roe,val.assigned),search,option(3,opt.reaction,val.evade)}
        local start={role=role}
        if not ground then
            start.enroute=fighterOrders(intercept)
            rules={} -- do not switch back to designated-only ROE at the climb gate
        end
        local orbit={id="Orbit",enabled=true,auto=false,number=1,
            params={pattern="Race-Track",point=a,point2=b,altitude=alt,speed=speed}}
        start.join=rules
        return {AirOps.point(a.x,a.y,alt,speed,{orbit}),AirOps.point(b.x,b.y,alt,speed)},start,center,radius
    end
    local function taskParked(f,enemy,now)
        local _,_,center,radius=missionPlan(f.base,enemy,f.role,f.kind)
        f.target,f.center,f.radius=f.role=="Watch" and f.base or enemy,center,radius
        f.nextScan,f.redirect=now+15,true
        return f
    end
    local function dispatch(site,enemy,n,role,now,kind,slot,replacing)
        local fleet=AirTasking.fleet
        if fleet then
            local f=fleet.take(fleet.pick(site,role,n,kind),role)
            if not f then return end
            if replacing then fleet.standDown(replacing) end
            return taskParked(f,enemy,now)
        end
        local blue=site.owner==coalition.side.BLUE
        local watch,intercept=role=="Watch",role=="Intercept"
        local ground=watch or role=="Strike"
        local route,start,center,radius=missionPlan(site,enemy,role,kind)
        start.replacing=replacing
        serial=serial+1
        local name="Coast-"..role.."-"..site.id.."-"..serial
        local units={}
        for i=1,n do
            units[i]={type=kind,name=name.."-"..i,skill="High",onboard_num=tostring(670+slot*2+i),
                callsign=blue and callFor(32+slot,i) or 600+slot*2+i,alt_type="BARO",
                payload=AirLoads.payload(intercept and "Sweep" or role,kind)}
        end
        local data={name=name,units=units,start_time=0,task=ground and "CAS" or "Fighter Sweep",tasks={},
            taskSelected=true,radioSet=true,frequency=blue and RadioPlan.combat.blue or RadioPlan.combat.red,modulation=0,
            communication=true,hidden=false,
            route={points=route}}
        local f=AirOps.stage(site,site.owner,blue and country.id.USA or country.id.RUSSIA,data,false,now,start)
        if f then
            f.role,f.target,f.center,f.radius=role,watch and site or enemy,center,radius
            f.call=blue and units[1].callsign.name or tostring(units[1].callsign)
            f.kind,f.nextScan=kind,now+15
            AirOps.log(name.." "..labels[role].." "..f.target.name)
        end
        return f
    end

    -- Preload the actual aircraft, weapons and native departure leg. The
    -- live objective is assigned after departure, without respawning.
    function Patrol.park(site,batch,now)
        local n,kind,role=#batch.ready,batch.kind,batch.role
        if role=="CAP" then return launch(site,n,now,batch) end
        serial=serial+1
        local blue=batch.side==coalition.side.BLUE
        local name="Coast-"..role.."-"..site.id.."-"..serial
        local units={}
        for i=1,n do
            units[i]={type=kind,name=name.."-"..i,skill="High",alt_type="BARO",
                callsign=blue and callFor(11+batch.index,i) or 600+2*batch.index+i,
                payload=AirLoads.payload(role,kind)}
        end
        local r=profile(site)
        local orbit={id="Orbit",number=1,enabled=true,auto=false,params={
            pattern="Race-Track",point=r.a,point2=r.b,altitude=r.alt,speed=155}}
        local data={name=name,units=units,start_time=0,task=role=="Sweep" and "Fighter Sweep" or "CAS",
            tasks={},taskSelected=true,radioSet=true,communication=true,modulation=0,
            frequency=blue and RadioPlan.combat.blue or RadioPlan.combat.red,
            route={points={AirOps.point(r.a.x,r.a.y,r.alt,155,{orbit}),AirOps.point(r.b.x,r.b.y,r.alt,155)}}}
        local f=AirOps.stage(site,batch.side,blue and country.id.USA or country.id.RUSSIA,
            data,false,now,{role=role,batch=batch})
        if f then f.call=blue and units[1].callsign.name or tostring(units[1].callsign) end
        return f
    end
    local aam=Weapon and Weapon.MissileCategory and Weapon.MissileCategory.AAM or 1
    local function armed(f)
        for _,u in ipairs(AirOps.members(f)) do
            if u:isExist() then
                local ammo=u.getAmmo and u:getAmmo()
                if not ammo then return true end
                for _,item in ipairs(ammo) do
                    local d=item.desc
                    if d and (item.count or 0)>0 then
                        if f.role=="Strike" and d.category==3 then return true end
                        if d.category==1 and (f.role=="Sweep" or f.role=="Intercept" or
                            (f.role=="Watch" and d.missileCategory~=aam)) then return true end
                    end
                end
            end
        end
        return false
    end
    local function threat(tracks,pos,radius,ground)
        local n=0
        for _,t in ipairs(tracks) do
            if t.ground==ground and distance2(pos,t.pos)<=radius^2 then n=n+1 end
        end
        return math.min(n,6)
    end
    -- Cold alert pairs need a live radar plot at dispatch. The threatened
    -- field can differ from the sector that was planned before engine start.
    local function alertTarget(f)
        local tracks=AirTasking.picture(f.owner)
        local choice,best=nil,-math.huge
        for _,t in pairs(fields) do
            if t.owner==f.owner and t~=f.base then
                local p=t.base:getPoint()
                local count=threat(tracks,p,40000,false)
                local d=AirOps.distance(f.base.base:getPoint(),p)
                local score=count*15-d/4000
                if count>0 and d<180000 and (score>best or (score==best and t.id<choice.id)) then
                    choice,best=t,score
                end
            end
        end
        return choice
    end
    local function maintain(f,now)
        local defend=f.role=="Watch" or f.role=="Intercept"
        local invalid=f.base.owner~=f.owner or (f.target.owner==f.owner)~=defend
        local requested=now>=f.orderAt
        local target
        if f.staged then
            f.withdrawn=invalid or (f.role=="Strike" and f.target.halt)
            if f.role=="Intercept" and requested then
                target=alertTarget(f)
                requested=target~=nil
            end
        end
        if not AirOps.poll(f,now,requested) then return false end
        if f.started and target and target~=f.target then
            f.target,f.key,f.redirect=target,"Intercept"..target.id,true
        end
        if f.landed or f.reason then return true end
        if not f.airborne then
            if invalid and not f.batch then f.group:destroy(); AirTasking.release(f); return false end
            return true
        end
        -- Leave the native departure intact. Apply a new intercept route
        -- only beyond the departure corridor, never on a parking stand.
        if f.redirect and not invalid and f.joined and AirOps.distance(f.pos,f.base.base:getPoint())>=18000 then
            local ctrl=f.group:getController()
            if ctrl then
                local route,start,center=missionPlan(f.base,f.target,f.role,f.kind)
                table.insert(route,1,AirOps.point(f.pos.x,f.pos.z,f.pos.y,route[1].speed,start.enroute or start.join))
                ctrl:setTask({id="Mission",params={airborne=true,route={points=route}}})
                if f.batch then AirTasking.fleet.order(f,"mission",route[2]) end
                f.center,f.redirect=center,nil
            end
        end
        local dist=AirOps.distance(f.pos,f.center)
        if dist<=f.radius and not f.arrived then f.arrived=now end
        f.phase=not f.joined and "分批离地" or (dist<=f.radius and "搜索" or "前往任务区")
        local reason
        if invalid then reason="机场易主"
        elseif f.health<0.75 then reason="受损"
        elseif f.fuel<AirOps.reserve(f) then reason="返航油量"
        elseif now-f.takeoff>=3600 or (f.arrived and now-f.arrived>=720) then reason="任务结束"
        elseif f.arrived and dist>((f.role=="Sweep" or f.role=="Intercept") and 95000 or f.radius+15000) then reason="脱离任务区"
        elseif now>=f.nextScan then
            f.nextScan=now+scanPeriod
            if not armed(f) then reason="任务弹药耗尽" end
        end
        if reason then AirOps.rtb(f,reason,now) end
        return true
    end
    -- This pair has its own sortie slot. Poll it before all normal departures,
    -- including on the first tick after both airframes finish servicing.
    function Patrol.training(now)
        local fleet=AirTasking.fleet
        local flights=commands[coalition.side.BLUE].flights
        local f=flights.training
        if not f then
            f=fleet.training()
            if not f or now-f.born<5 then return end
            local enemy,range2=nearestEnemy(f.base)
            if not enemy or range2>=300000^2 then return end
            if not fleet.take(f,"Sweep") then return end
            f.orderAt=now
            flights.training=taskParked(f,enemy,now)
            AirOps.log(f.name.." training priority count="..f.count.." "..f.base.name)
        end
        if not maintain(f,now) then flights.training=nil end
    end

    -- Price all viable routes. Each objective can receive one flight of each
    -- role. A failed parking request falls through to another departure field.
    local function assign(side,r,now)
        local tracks=AirTasking.picture(side)
        r.contacts=#tracks
        local choices,used,active={},{},{Intercept=0,Sweep=0,Strike=0,Watch=0}
        local slot,relocate=1,nil
        for i,f in pairs(r.flights) do
            if not f.reason and not f.landed then
                used[f.role..f.target.id]=true
                if not f.training then active[f.role]=active[f.role]+1 end
                if f.staged and f.role=="Intercept" and not f.ticket and not alertTarget(f) then
                    relocate={flight=f,index=i}
                end
            end
        end
        while r.flights[slot] do slot=slot+1 end
        local function offer(s,t,role,score,n,axis)
            if used[role..t.id] or n<1 then return end
            if AirTasking.fleet and not AirTasking.fleet.pick(s,role,n) then return end
            local key=role..t.id
            if now<(r.ready[key] or 0) then return end
            choices[#choices+1]={base=s,target=t,role=role,n=n,key=key,axis=axis,
                score=score-26*active[role]+math.min(25,(now-(r.last[key] or 0))/90)}
        end
        local air,ground=AirTasking.room(side,"Sweep"),AirTasking.room(side,"Strike")
        local intercept=AirTasking.room(side,"Intercept")
        for _,s in pairs(fields) do
            local n=0
            if not s.halt and AirOps.available(s,side) then
                n=2
            end
            if n>0 then
                local home=s.base:getPoint()
                local nearest,best=nil,300000
                for _,t in pairs(fields) do
                    if t.owner==side then
                        local dest=t.base:getPoint()
                        local d=AirOps.distance(home,dest)
                        local contacts=threat(tracks,dest,40000,false)
                        if d>0 and d<180000 then
                            -- Park a reserve pair after routine flights are assigned.
                            local score=contacts>0 and 150+contacts*15-d/4000
                                or -100-math.sqrt(t.front)/4000-d/4000
                            -- An idle pair at the other end of the map must
                            -- not consume the only alert allocation forever.
                            local room=intercept
                            if contacts>0 and room==0 and relocate then room=relocate.flight.count end
                            offer(s,t,"Intercept",score,math.min(n,room))
                        end
                    else
                        local dest=t.base:getPoint()
                        local d=AirOps.distance(home,dest)
                        if d<best then best,nearest=d,t end
                        if d<300000 then
                            local score=100-d/4000+4*n
                            local airThreat=threat(tracks,dest,40000,false)
                            local groundThreat=threat(tracks,dest,16000,true)
                            offer(s,t,"Sweep",score+airThreat*18+8,math.min(n,air))
                            if not t.halt then
                                offer(s,t,"Strike",score+groundThreat*15-airThreat*3+
                                    (used["Sweep"..t.id] and 20 or 0),math.min(n,ground))
                            end
                        end
                    end
                end
                if nearest then
                    local danger=threat(tracks,home,36000,true)
                    -- Ground watch protects the approach to its departure field.
                    local score=92-best/4000+danger*24+(s.attacked and 18 or 0)
                    offer(s,s,"Watch",score,math.min(n,ground),nearest)
                end
            end
        end
        table.sort(choices,function(a,b)
            if a.score~=b.score then return a.score>b.score end
            if a.key~=b.key then return a.key<b.key end
            return a.base.id<b.base.id
        end)
        local tried={}
        for _,c in ipairs(choices) do
            if not tried[c.base] then
                tried[c.base]=true
                local types=AirLoads.types[side][c.role=="Intercept" and "Sweep" or c.role]
                local index=(r.sequence[c.role] or 0)%#types+1
                local swap=c.role=="Intercept" and intercept==0 and relocate
                local f=dispatch(c.base,c.axis or c.target,c.n,c.role,now,types[index],slot,swap and swap.flight)
                if f then
                    if swap then r.flights[swap.index]=nil end
                    r.sequence[c.role],r.last[c.key]=index,now
                    f.key=c.key
                    f.orderAt=math.max(r.opening,now+5)
                    r.flights[slot]=f
                    return
                end
            end
        end
    end
    function Patrol.retire(site)
        if site.patrol then
            site.patrol.withdrawn=true
            retired[site.patrol]=true
            site.patrol=nil
        end
    end
    function Patrol.sorties(now)
        for f in pairs(retired) do
            if not AirOps.poll(f,now) then retired[f]=nil end
        end
        for side=1,2 do
            local r=commands[side]
            for i,f in pairs(r.flights) do
                if not f.training and not maintain(f,now) then
                    r.flights[i]=nil
                    r.ready[f.key]=now+(f.lost and 0 or 90)
                end
            end
            if now>=r.next then
                r.next=now+30
                local ok,err=pcall(assign,side,r,now)
                if not ok then env.warning("[IronAir] sortie "..tostring(err)) end
            end
        end
    end
    function Patrol.report(side,detail)
        local r,n,max=commands[side],AirTasking.count(side),AirTasking.limits[side]
        local rows={string.format("AI 在册 %d/%d  冷机 %d  空中 %d  备用 %d  整备 %d",
            n.total,max.total,n.staged,n.airborne,n.reserve,n.servicing)}
        if n.lost then
            rows[1]=string.format("AI 编制 %d  冷机 %d  空中 %d  整备 %d  损失 %d  待安置 %d",
                max.total,n.parked,n.airborne,n.servicing,n.lost,n.pending)
        end
        if detail then
            rows[2]=string.format("在册 / 备用   制空 %d/%d   对地 %d/%d   支援 %d/%d",
                n.air,max.air-n.air-n.held.air,n.ground,max.ground-n.ground-n.held.ground,
                n.support,max.support-n.support-n.held.support)
            rows[3]=string.format("本场巡逻 %d  Link 16 配置 %d  共享目标 %d",n.CAP,n.linked,r.contacts or 0)
            for _,f in pairs(r.flights) do
                rows[#rows+1]=string.format("%s %s ×%d  %s → %s  %s %s",labels[f.role],f.kind,
                    f.count or f.size,f.base.label,f.target.label,f.call,f.phase)
            end
        end
        return table.concat(rows,"\n")
    end

    -- Ownership determines front distance. Reuse that order as actual
    -- aircraft move to alternates, are serviced or are lost.
    local priority={}
    function Patrol.allocate()
        for side,sites in pairs(priority) do
            local limit=AirTasking.limits[side]
            local cap=math.min(limit.air,limit.cap)
            local left=cap
            for i,s in ipairs(sites) do
                s.capSize=0
                if left>0 and not s.halt and AirOps.available(s,side)
                    and (s.patrol or not AirTasking.fleet or AirTasking.fleet.pick(s,"CAP",2)) then
                    -- Offer pairs only when there is room after giving each
                    -- field a single. Never merge distinct parked groups.
                    s.capSize=i<=cap-#sites and 2 or 1
                    left=left-s.capSize
                end
            end
        end
    end
    function Patrol.plan()
        for side=1,2 do
            local sites={}
            for _,s in pairs(fields) do
                if s.owner==side then
                    s.front=math.huge
                    for _,t in pairs(fields) do
                        if t.owner~=side then
                            s.front=math.min(s.front,distance2(s.base:getPoint(),t.base:getPoint()))
                        end
                    end
                    sites[#sites+1]=s
                end
            end
            table.sort(sites,function(a,b)
                if a.front==b.front then return a.id<b.id end
                return a.front<b.front
            end)
            priority[side]=sites
        end
        Patrol.allocate()
    end
    local function logCombat(_,event)
        if not event or not event.initiator then return end
        local shot=event.id==world.event.S_EVENT_SHOT
        if not shot and event.id~=world.event.S_EVENT_KILL then return end
        local u=event.initiator
        if not u:isExist() then return end
        local name=u:getName()
        if not (name:match("^Coast%-Sweep%-") or name:match("^Coast%-Intercept%-")) then return end
        local weapon=event.weapon
        if shot and (not weapon or not weapon:isExist() or weapon:getDesc().category~=Weapon.Category.MISSILE) then return end
        local kind=weapon and weapon:isExist() and weapon:getTypeName() or event.weapon_name or "unknown"
        AirOps.log(name..(shot and " missile launch " or " kill ")..kind)
    end
    function Patrol.init(sites)
        if world and world.addEventHandler then
            world.addEventHandler({onEvent=function(_,event) pcall(logCombat,nil,event) end})
        end
        fields={}
        for side=1,2 do
            commands[side]={flights={},sequence={},ready={},last={},next=timer.getTime(),opening=timer.getTime()+180}
        end
        for _,s in ipairs(sites) do fields[s.id]=s end
        Patrol.plan()
    end
    function Patrol.count(site)
        local f=site.patrol
        return f and not f.landed and f.owner==site.owner and (f.count or f.size) or 0
    end
    function Patrol.status(site)
        local f=site.patrol
        if not f then
            if site.closed or site.halt then return "停飞" end
            if site.capSize==0 then return "后备机场" end
            return (site.nextLaunch or 0)>timer.getTime() and "地勤整备" or "待命"
        end
        local phase = f.phase
        if f.airborne and not f.reason and not f.landed then
            if f.recalled then phase="脱离归队"
            elseif f.contact==2 then phase="拦截"
            elseif f.contact==1 then phase="识别"
            elseif not f.joined then phase="分批离地" end
        end
        return string.format("对空巡逻 %s %s %s  空中%d/%d  最低油量%d%%",f.kind,f.call,phase,f.airCount,
            f.count or f.size,math.floor((f.fuel or 1)*100))
    end
    function Patrol.update(site,now)
        local f=site.patrol
        if not f then
            if site.capSize==0 or site.halt or site.closed then return 0 end
            local n=math.min(site.capSize,AirTasking.room(site.owner,"CAP"))
            if n>0 and now>=(site.nextLaunch or 0) and AirOps.available(site,site.owner) then
                site.nextLaunch=now+20
                local ok,err=pcall(launch,site,n,now)
                if not ok then env.warning("[IronAir] CAP "..tostring(err)) end
            end
            return Patrol.count(site)
        end
        if f.staged then
            f.withdrawn=site.capSize==0
        end
        if not AirOps.poll(f,now,site.capSize>0) then
            site.nextLaunch=now+5
            site.patrol=nil
            return 0
        end
        if not f.airborne or f.reason or f.landed then return Patrol.count(site) end
        local center=site.base:getPoint()
        f.contact=contacts(center,f.owner)
        local far=distance2(center,f.pos)
        local reason
        if f.owner~=site.owner then reason="易主"
        elseif f.health<0.75 then reason="受损"
        elseif f.fuel<AirOps.reserve(f) then reason="返航油量"
        elseif now-f.takeoff>3600 then reason="换班" end
        if now>=f.nextScan then
            f.nextScan=now+scanPeriod
            for _,u in ipairs(AirOps.members(f)) do
                if u:isExist() and u:inAir() then
                    if spent(u) then reason=reason or "弹尽" end
                end
            end
        end
        if reason then
            AirOps.rtb(f,reason,now)
        elseif far>75000^2 and not f.recalled and now-f.takeoff>120 then
            local ctrl=f.group:getController()
            ctrl:setOption(opt.roe,val.returnFire)
            ctrl:setTask(f.orbit)
            f.recalled=true
        elseif f.recalled and distance2(f.center,f.pos)<30000^2 then
            local tasks={}
            for i,v in ipairs(f.rules) do tasks[i]=v end
            tasks[#tasks+1]={id="Orbit",enabled=true,auto=false,number=#tasks+1,params=f.orbit.params}
            f.group:getController():setTask({id="ComboTask",params={tasks=tasks}})
            f.recalled=nil
        elseif not f.joined then
            f.phase="分批离地"
        elseif f.pos.y<f.orbit.params.altitude-500 then
            f.phase="集合爬升"
        elseif distance2(f.center,f.pos)<=35000^2 then
            if not f.onStation then
                f.onStation=now
                AirOps.log(f.name.." patrol "..site.name.." altitude="..math.floor(f.pos.y))
            end
            f.phase="巡逻"
        else
            f.phase="返回防区"
        end
        return Patrol.count(site)
    end
end
