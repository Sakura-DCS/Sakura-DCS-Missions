-- Prepended to Coastline.lua by the mission builder. No separate scheduler.
local Patrol = {}
do
    local serial = 0
    local opt, val, option = AirOps.id, AirOps.value, AirOps.option
    local fields = {}
    local zoneRadius, scanPeriod = 15000, 15
    local function distance2(a,b)
        return (a.x-b.x)^2 + (a.z-b.z)^2
    end

    -- One terrain survey per airport, never per aircraft or per simulation frame.
    local function profile(site)
        local c = site.base:getPoint()
        local enemy,nearest=nil,math.huge
        for _,f in pairs(fields) do
            if f.owner~=site.owner then
                local pos=f.base:getPoint()
                local d=distance2(pos,c)
                if d<nearest then enemy,nearest=pos,d end
            end
        end
        if not enemy then enemy=AirOps.home(3-site.owner).base:getPoint() end
        -- Run the long leg across the nearest hostile approach. Offset the
        -- centre away from local traffic and keep a terrain clearance floor.
        local axis=math.atan2(enemy.z-c.z,enemy.x-c.x)
        local angle=axis+math.pi/2
        local dx,dy=math.cos(angle),math.sin(angle)
        local cx,cy=c.x+5700*math.cos(axis),c.z+5700*math.sin(axis)
        local top=0
        for i=-5,5 do
            for j=-5,5 do
                top=math.max(top,land.getHeight({x=c.x+i*3000,y=c.z+j*3000}))
            end
        end
        -- Separate overlapping sectors, especially the three Tbilisi departures.
        local alt=math.max(4200+((site.id-29)%3)*600, math.ceil((top+1500)/300)*300)
        local wind=atmosphere.getWind({x=cx,y=alt,z=cy})
        if wind.x*dx+wind.z*dy>0 then angle=angle+math.pi;dx,dy=-dx,-dy end
        local function along(m) return {x=cx+m*dx,y=cy+m*dy} end
        local r={alt=alt,angle=angle,dx=dx,dy=dy,start=along(-7800),a=along(-7800),b=along(7800)}

        return r
    end

    local calls = {"Enfield","Springfield","Uzi","Colt","Dodge","Ford","Chevy","Pontiac"}
    local function callFor(id,i)
        local prefix = 1+math.floor((id-12)/8)
        local number = 1+((id-12)%8)
        return {prefix,number,i,name=calls[prefix]..number..i}
    end

    local function launch(site, capacity, now)
        serial = serial + 1
        local id, center = site.id, site.base:getPoint()
        local blue = site.owner == coalition.side.BLUE
        local nation = blue and country.id.USA or country.id.RUSSIA
        local types=AirLoads.types[site.owner].CAP
        local kind=types[(id+(site.capCycle or 0))%#types+1]
        local name = "Coast-CAP-" .. id .. "-" .. serial
        local r = profile(site)
        local alt = r.alt
        local point = {x=center.x, y=center.z}
        local x, y = r.start.x, r.start.y
        local units = {}
        for i=1,capacity do
            local call = blue and callFor(id,i) or 500 + 2*id + i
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
        local joinX,joinZ=center.x-1.1*(r.a.x-center.x),center.z-1.1*(r.a.y-center.z)
        local joinAlt=math.max(center.y+1600,AirOps.floorMSL(joinX,joinZ,1000))
        local orbit = {id="Orbit", enabled=true, auto=false, number=1,
            params={pattern="Race-Track", point=r.a, point2=r.b, altitude=alt, speed=155}}
        local data = {
            name=name, units=units, x=x, y=y, start_time=0, task="CAP", tasks={},
            taskSelected=true, radioSet=true, frequency=blue and 263 or 128, modulation=0,
            communication=true, hidden=false, uncontrolled=false,
            route={points={
                AirOps.point(joinX,joinZ,joinAlt,175,rules),
                AirOps.point(r.a.x,r.a.y,alt,155,{orbit}),
                AirOps.point(r.b.x,r.b.y,alt,155),
            }},
        }
        local f=AirOps.launch(site,site.owner,nation,data,false,now)
        if f then
            f.orbit,f.rules,f.nextScan=orbit,rules,now+15
            f.call=blue and callFor(id,1).name or tostring(501+2*id)
            f.kind=kind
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
    local function dispatch(site,enemy,n,role,now,kind,slot)
        local blue=site.owner==coalition.side.BLUE
        local ground=role=="Watch" or role=="Strike"
        local home,dest=site.base:getPoint(),enemy.base:getPoint()
        local angle=math.atan2(dest.z-home.z,dest.x-home.x)
        local dx,dz=math.cos(angle),math.sin(angle)
        -- Watch the friendly approach. Offensive searches are centred on the hostile field.
        local watch=role=="Watch"
        local intercept=role=="Intercept"
        local center=watch and {x=home.x+14000*dx,z=home.z+14000*dz} or dest
        local offset=(watch or intercept) and 0 or (ground and 4000 or 12000)
        local function leg(m)
            return {x=center.x-offset*dx-m*dz,y=center.z-offset*dz+m*dx}
        end
        local a,b=leg(-6000),leg(6000)
        local alt=math.max(ground and 3200 or 6600,AirOps.floorMSL(a.x,a.y,1600),AirOps.floorMSL(b.x,b.y,1600))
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
        serial=serial+1
        local name="Coast-"..role.."-"..site.id.."-"..serial
        local units={}
        for i=1,n do
            units[i]={type=kind,name=name.."-"..i,skill="High",onboard_num=tostring(670+slot*2+i),
                callsign=blue and callFor(32+slot,i) or 600+slot*2+i,alt_type="BARO",
                payload=AirLoads.payload(intercept and "Sweep" or role,kind)}
        end
        local x,z=home.x+6000*dx,home.z+6000*dz
        local data={name=name,units=units,start_time=0,task=ground and "CAS" or "Fighter Sweep",tasks={},
            taskSelected=true,radioSet=true,frequency=blue and 263 or 128,modulation=0,
            communication=true,hidden=false,uncontrolled=false,
            route={points={AirOps.point(x,z,math.max(alt,AirOps.floorMSL(x,z,1400)),speed,rules),
                AirOps.point(a.x,a.y,alt,speed,{orbit}),AirOps.point(b.x,b.y,alt,speed)}}}
        local f=AirOps.launch(site,site.owner,blue and country.id.USA or country.id.RUSSIA,data,false,now,start)
        if f then
            f.role,f.target,f.center,f.radius=role,watch and site or enemy,center,radius
            f.call=blue and units[1].callsign.name or tostring(units[1].callsign)
            f.kind,f.nextScan=kind,now+15
            AirOps.log(name.." "..labels[role].." "..f.target.name)
        end
        return f
    end

    function Patrol.extra(site)
        local total=0
        for _,f in pairs(commands[site.owner].flights) do
            if f.base==site and not f.landed then total=total+(f.count or f.size) end
        end
        return total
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
    local function maintain(f,now)
        if not AirOps.poll(f,now) then return false end
        if f.landed or f.reason then return true end
        local defend=f.role=="Watch" or f.role=="Intercept"
        local invalid=f.base.owner~=f.owner or (f.target.owner==f.owner)~=defend
        if not f.airborne then
            if invalid then f.group:destroy(); AirTasking.release(f); return false end
            return true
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
    local function threat(tracks,pos,radius,ground)
        local n=0
        for _,t in ipairs(tracks) do
            if t.ground==ground and distance2(pos,t.pos)<=radius^2 then n=n+1 end
        end
        return math.min(n,6)
    end
    -- Price all viable routes. Each objective can receive one flight of each
    -- role. A failed parking request falls through to another departure field.
    local function assign(side,r,now)
        local tracks=AirTasking.picture(side)
        r.contacts=#tracks
        local choices,used,active={},{},{Intercept=0,Sweep=0,Strike=0,Watch=0}
        local slot=1
        for i,f in pairs(r.flights) do
            if not f.reason and not f.landed then
                used[f.role..f.target.id]=true
                active[f.role]=active[f.role]+1
            end
        end
        while r.flights[slot] do slot=slot+1 end
        local function offer(s,t,role,score,n,axis)
            if used[role..t.id] or n<1 then return end
            local key=role..t.id
            if now<(r.ready[key] or 0) then return end
            choices[#choices+1]={base=s,target=t,role=role,n=n,key=key,axis=axis,
                score=score-26*active[role]+math.min(25,(now-(r.last[key] or 0))/90)}
        end
        local air,ground=AirTasking.room(side,"Sweep"),AirTasking.room(side,"Strike")
        local intercept=AirTasking.room(side,"Intercept")
        for _,s in pairs(fields) do
            local reserve=side==coalition.side.BLUE and 1 or 0
            local n=0
            if not s.halt and AirOps.available(s,side) then
                local localCAP=math.max(s.capSize,Patrol.count(s))
                n=math.min(2,s.capacity-(s.players or 0)-Patrol.extra(s)-localCAP-reserve)
            end
            if n>0 then
                local home=s.base:getPoint()
                local nearest,best=nil,300000
                for _,t in pairs(fields) do
                    if t.owner==side then
                        local dest=t.base:getPoint()
                        local d=AirOps.distance(home,dest)
                        local contacts=threat(tracks,dest,40000,false)
                        if contacts>0 and d>0 and d<180000 then
                            offer(s,t,"Intercept",150+contacts*15-d/4000,math.min(n,intercept))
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
                local f=dispatch(c.base,c.axis or c.target,c.n,c.role,now,types[index],slot)
                if f then
                    r.sequence[c.role],r.last[c.key]=index,now
                    f.key=c.key
                    r.flights[slot]=f
                    return
                end
            end
        end
    end
    function Patrol.retire(site)
        if site.patrol then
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
                if not maintain(f,now) then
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
        local rows={string.format("AI 在勤 %d/%d  空中 %d  备用 %d  整备 %d",
            n.total,max.total,n.airborne,n.reserve,n.servicing)}
        if detail then
            rows[2]=string.format("在勤 / 备用   制空 %d/%d   对地 %d/%d   支援 %d/%d",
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

    -- Reserve one defender per field first, then pair the closest sectors.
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
            local limit=AirTasking.limits[side]
            local cap=math.min(limit.air,limit.cap)
            for i,s in ipairs(sites) do
                s.capSize=i>cap and 0 or (i<=cap-#sites and 2 or 1)
            end
        end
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
            commands[side]={flights={},sequence={},ready={},last={},next=timer.getTime()+180}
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
            local n=math.min(site.capSize,AirTasking.room(site.owner,"CAP"),(site.capacity or 0)-(site.players or 0)-Patrol.extra(site))
            if n>0 and now>=(site.nextLaunch or 0) and AirOps.available(site,site.owner) then
                site.nextLaunch=now+20
                local ok,err=pcall(launch,site,n,now)
                if not ok then env.warning("[IronAir] CAP "..tostring(err)) end
            end
            return Patrol.count(site)
        end
        if not AirOps.poll(f,now) then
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
        elseif far>22000^2 and not f.recalled and now-f.takeoff>120 then
            local ctrl=f.group:getController()
            ctrl:setOption(opt.roe,val.returnFire)
            ctrl:setTask(f.orbit)
            f.recalled=true
        elseif f.recalled and far<11000^2 then
            local tasks={}
            for i,v in ipairs(f.rules) do tasks[i]=v end
            tasks[#tasks+1]={id="Orbit",enabled=true,auto=false,number=#tasks+1,params=f.orbit.params}
            f.group:getController():setTask({id="ComboTask",params={tasks=tasks}})
            f.recalled=nil
        elseif not f.joined then
            f.phase="分批离地"
        elseif f.pos.y<f.orbit.params.altitude-500 then
            f.phase="集合爬升"
        elseif far<=zoneRadius^2 then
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
