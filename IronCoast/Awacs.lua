-- AWACS follow the front. Tankers keep their published corridors.
local Awacs = {}
do
    local BLUE,RED=coalition.side.BLUE,coalition.side.RED
    local tracks,serial,fields={},0,{}
    local opt,val=AirOps.id,AirOps.value
    local function track(side,role,kind,call,mhz,x,y,alt,speed,fuel,channel,ident)
        local t={side=side,role=role,kind=kind,call=call,mhz=mhz,x=x,y=y,alt=alt,
            speed=speed,fuel=fuel,channel=channel,ident=ident,slots={},awacs=role=="预警"}
        tracks[#tracks+1]=t
        for i=1,2 do
            t.slots[i]={index=i,ready=0}
        end
    end
    track(BLUE,"预警","E-3A","Overlord",252.5,-304000,862000,9144,185,65000)
    track(RED,"预警","A-50",700,132.5,-55000,223000,9000,185,70000)
    track(BLUE,"软管","KC135MPRS","Shell",253,-340000,887000,6096,160,78000,41,"SHL")
    track(RED,"软管","IL-78M",710,133,-95000,242000,6096,160,82000,43,"ILM")
    track(BLUE,"硬管","KC-135","Texaco",254,-365000,890000,7315,170,78000,42,"TEX")
    track(RED,"硬管","KC-135","Texaco",134,-125000,244000,7315,170,78000,44,"TXR")
    local function callsign(t,i)
        if type(t.call)=="number" then return t.call+i end
        return {t.call=="Shell" and 3 or 1,i,1,name=t.call..i.."1"}
    end
    local function label(t,i)
        local c=callsign(t,i)
        return type(c)=="table" and c.name or tostring(c)
    end
    -- Prefer the sector under attack, otherwise the closest opposing fields.
    -- Use campaign events only, never the positions of undetected aircraft.
    local function front()
        local blue,red,best=nil,nil,math.huge
        for _,r in ipairs(fields) do
            if r.owner==RED then
                for _,b in ipairs(fields) do
                    if b.owner==BLUE then
                        local score=AirOps.distance(b.base:getPoint(),r.base:getPoint())
                        if (r.nearby or 0)>0 then score=score-250000 end
                        if r.holdStart then score=score-100000 end
                        if score<best then blue,red,best=b,r,score end
                    end
                end
            end
        end
        return blue,red
    end
    local function clearance(t,x,z)
        local d=math.huge
        for _,s in ipairs(fields) do
            if s.owner~=t.side then
                d=math.min(d,AirOps.distance({x=x,z=z},s.base:getPoint()))
            end
        end
        return d
    end
    local function plan(t,now)
        if now<(t.review or 0) then return end
        t.review=now+30
        local b,r=front()
        if not b then return end
        local own,enemy=b,r
        if t.side==RED then own,enemy=r,b end
        local safe=clearance(t,t.x,t.y)>=155000
        if t.own==own and t.enemy==enemy and safe then return end
        local p,q=own.base:getPoint(),enemy.base:getPoint()
        local bearing=math.atan2(p.z-q.z,p.x-q.x)
        local best,x,z,dx,dz=math.huge
        -- Search behind the friendly field. Allow 29 km for either leg
        -- plus room for turns, even when a second enemy field flanks it.
        for i=-6,6 do
            local a=bearing+i*math.pi/12
            local u,v=math.cos(a),math.sin(a)
            for depth=35000,175000,20000 do
                local cx,cz=p.x+depth*u,p.z+depth*v
                local range=AirOps.distance({x=cx,z=cz},q)
                local score=math.abs(range-215000)+math.abs(i)*6500+depth*0.15
                    +8*math.max(0,165000-clearance(t,cx,cz))
                if score<best then best,x,z,dx,dz=score,cx,cz,-v,u end
            end
        end
        local shift=math.sqrt((x-t.x)^2+(z-t.y)^2)
        if t.version then
            if safe and now<t.nextMove then return end
            if shift<20000 and math.abs(dx*t.dx+dz*t.dz)>0.94 then
                t.own,t.enemy=own,enemy
                return
            end
        end
        t.own,t.enemy,t.x,t.y,t.dx,t.dz=own,enemy,x,z,dx,dz
        t.version,t.nextMove=(t.version or 0)+1,now+180
        AirOps.log(string.format("%s orbit %s / %s x=%.0f z=%.0f",t.kind,own.name,enemy.name,x,z))
    end
    local function legs(t,alt)
        local wind=atmosphere.getWind({x=t.x,y=alt,z=t.y})
        local dx,dz=t.dx or 0,t.dz or 1
        local leg=wind.x*dx+wind.z*dz>0 and -29000 or 29000
        return {x=t.x-leg*dx,y=t.y-leg*dz},{x=t.x+leg*dx,y=t.y+leg*dz}
    end
    local function orbit(t,alt,order)
        local a,b=legs(t,alt)
        return {id="Orbit",enabled=true,auto=false,number=order,params={pattern="Race-Track",
            speed=t.speed,altitude=alt,speedEdited=true,point=a,point2=b}}
    end
    local function service(t)
        local tasks={{id=t.awacs and "AWACS" or "Tanker",enabled=true,auto=true,number=1,params={}}}
        local function action(id,params)
            tasks[#tasks+1]={id="WrappedAction",enabled=true,auto=false,number=#tasks+1,
                params={action={id=id,params=params}}}
        end
        action("SetFrequency",{frequency=t.mhz*1000000,modulation=0,power=10})
        if t.awacs then
            action("Option",{name=opt.radar,value=val.continuous})
            if t.side==BLUE then action("EPLRS",{value=true}) end
        end
        return tasks
    end
    local function station(t)
        local tasks=service(t)
        tasks[#tasks+1]=AirOps.option(#tasks+1,opt.reaction,val.evade)
        tasks[#tasks+1]=AirOps.option(#tasks+1,opt.roe,val.hold)
        tasks[#tasks+1]=orbit(t,t.alt,#tasks+1)
        return {id="ComboTask",params={tasks=tasks}}
    end
    local function launchFrom(t,slot,now,opening,base)
        if not AirOps.available(base,t.side) then return end
        local nation=t.side==BLUE and country.id.USA or country.id.RUSSIA
        if t.side==RED and t.kind=="KC-135" then nation=country.id.CJTF_RED or 81 end
        serial=serial+1
        local name=(t.awacs and "Coast-AWACS-" or "Coast-Tanker-")..t.side.."-"..serial
        local alt=t.alt+(t.active and 610 or 0)
        local a,b=legs(t,alt)
        local start=base.base:getPoint()
        -- Leave room for a heavy to climb even when the upwind end of the
        -- racetrack is almost over the departure field.
        local x,z=(start.x+a.x)/2,(start.z+a.y)/2
        if (x-start.x)^2+(z-start.z)^2 < 20000^2 then
            x,z=start.x+(t.side==BLUE and -21000 or 21000),start.z+11000
        end
        local gate=AirOps.point(x,z,math.max(AirOps.floorMSL(x,z,1200),start.y+2200),155)
        local data={name=name,task=t.awacs and "AWACS" or "Refueling",taskSelected=true,
            tasks={},start_time=0,hidden=false,uncontrolled=false,radioSet=true,
            communication=true,modulation=0,frequency=t.mhz,
            units={{name=name.."-1",type=t.kind,skill="High",alt_type="BARO",
                callsign=callsign(t,slot.index),onboard_num=tostring(710+serial%200),
                payload={pylons={},gun=100,fuel=t.fuel,flare=60,chaff=120}}},
            route={points={gate,AirOps.point(a.x,a.y,alt,t.speed,{orbit(t,alt,1)}),
                AirOps.point(b.x,b.y,alt,t.speed)}}}
        -- DCS applies the AWACS enroute task at the departure waypoint.
        -- A relief must not assume the active radio until the handover.
        local start={opening=opening}
        if t.awacs and not t.active then start.enroute=service(t) end
        slot.flight=AirOps.launch(base,t.side,nation,data,true,now,start)
        if slot.flight then
            slot.flight.alt=alt
            slot.flight.version=t.version
            slot.flight.silent=t.awacs and t.active~=nil
            AirOps.log(name.." "..t.kind.." "..label(t,slot.index).." "..t.mhz.." MHz"..
                (start.enroute and " AWACS enroute" or ""))
        end
    end
    local function launch(t,slot,now,opening)
        slot.ready=now+25
        if not t.awacs then return launchFrom(t,slot,now,opening,AirOps.home(t.side)) end
        local candidates={}
        for _,s in ipairs(fields) do
            if AirOps.available(s,t.side) and AirfieldData[s.id].length_m>=2400
                and not s.halt and (s.nearby or 0)==0 then
                local p=s.base:getPoint()
                local score=AirOps.distance(p,{x=t.x,z=t.y})
                    +3*math.max(0,120000-clearance(t,p.x,p.z))
                candidates[#candidates+1]={site=s,score=score}
            end
        end
        table.sort(candidates,function(a,b)
            if a.score==b.score then return a.site.id<b.site.id end
            return a.score<b.score
        end)
        for _,c in ipairs(candidates) do
            launchFrom(t,slot,now,opening,c.site)
            if slot.flight then return end
        end
    end
    local function outside(t,f,width,length)
        local x,z=f.pos.x-t.x,f.pos.z-t.y
        local dx,dz=t.dx or 0,t.dz or 1
        return math.abs(x*dz-z*dx)>width or math.abs(x*dx+z*dz)>length
    end
    local function inZone(t,f)
        return f.airborne and not f.landed and not outside(t,f,12000,39000)
           and math.abs(f.pos.y-f.alt)<350
    end
    -- Match the editor's tanker Y-mode system and frequency for channels 1–63.
    -- Only the on-duty flight transmits, including during a change of watch.
    local function beacon(t,f,on)
        if not t.channel or not f.group:isExist() then return end
        local ctrl=f.group:getController()
        if not ctrl then return end
        local cmd=on and {id="ActivateBeacon",params={type=4,system=5,channel=t.channel,
            frequency=(1087+t.channel)*1000000,modeChannel="Y",AA=false,bearing=true,
            callsign=t.ident}} or {id="DeactivateBeacon",params={}}
        local ok,err=pcall(ctrl.setCommand,ctrl,cmd)
        if not ok then env.warning("[IronAir] "..f.name.." TACAN "..tostring(err)) end
    end
    local function activate(t,slot,now)
        local f=slot.flight
        local ctrl=f.group:getController()
        if not ctrl then return end
        local old=t.active and t.active.flight
        ctrl:setTask(station(t))
        if old and old~=f then
            beacon(t,old,false)
            AirOps.rtb(old,"换班",now)
        end
        beacon(t,f,true)
        f.silent=false
        f.phase,f.since,f.check,f.alt="值班",now,now+180,t.alt
        t.active=slot
        local msg=t.role.."在位  "..label(t,slot.index).."  "..t.mhz.." MHz AM"
        if t.channel then msg=msg.."  TACAN "..t.channel.."Y "..t.ident end
        trigger.action.outTextForCoalition(t.side,msg,10,false)
        AirOps.log(f.name.." on station "..msg)
    end
    local function update(t,now,opening)
        if t.awacs then plan(t,now) end
        local inbound,ready=nil,nil
        for _,s in ipairs(t.slots) do
            local f=s.flight
            if f then
                if not AirOps.poll(f,now) then
                    s.ready=now+AirOps.turnaround(f)
                    s.flight=nil
                elseif t.awacs and not f.airborne and f.held then
                    f.group:destroy()
                    AirTasking.release(f)
                    s.flight,s.ready=nil,now
                elseif not f.reason and f.airborne and not f.landed then
                    if f.health<0.85 or f.fuel<AirOps.reserve(f) then
                        AirOps.rtb(f,f.health<0.85 and "受损" or "低油",now)
                    elseif (f.version~=t.version or (f.silent and not t.active)) and f.pos.y>=2000 then
                        local ctrl=f.group:getController()
                        if ctrl then
                            -- A relief stays radio silent at its offset altitude.
                            f.silent=t.active~=nil and t.active~=s
                            if not f.silent then f.alt=t.alt end
                            ctrl:setTask(f.silent and orbit(t,f.alt,1) or station(t))
                            f.version,f.check,f.phase=t.version,now+300,"转场"
                        end
                    elseif t.active==s then
                        if inZone(t,f) then f.phase="值班" end
                        if now>=f.check and outside(t,f,24000,55000) then
                            f.group:getController():setTask(station(t))
                            beacon(t,f,true)
                            f.check=now+300
                        end
                    elseif inZone(t,f) then
                        activate(t,s,now)
                    else
                        f.phase=t.active and "接班途中" or (t.awacs and "爬升预警" or "爬升转场")
                    end
                end
                if t.active==s and (not s.flight or f.reason or f.landed) then
                    if s.flight then beacon(t,f,false) end
                    t.active=nil
                end
            end
        end
        for _,s in ipairs(t.slots) do
            local f=s.flight
            if f and not f.reason and not f.landed and s~=t.active then inbound=s end
            if not f and now>=s.ready and (not ready or s.ready<ready.ready) then ready=s end
        end
        local current=t.active and t.active.flight
        -- Start the relief while the outgoing aircraft is still providing service.
        local due=current and (current.fuel<=0.46 or now-current.since>=(t.awacs and 9600 or 4500))
        if ready and not inbound and (not current or due) then
            launch(t,ready,now,opening)
        end
    end
    function Awacs.update(now,opening)
        for _,t in ipairs(tracks) do
            local ok,err=pcall(update,t,now,opening)
            if not ok and now>=(t.retryLog or 0) then
                env.warning("[IronAir] "..t.kind.." "..tostring(err))
                t.retryLog=now+60
            end
        end
    end
    function Awacs.init(sites)
        fields=sites
        Awacs.update(timer.getTime(),true)
    end
    function Awacs.count(radar)
        local active,total,air=0,0,0
        for _,t in ipairs(tracks) do
            if t.awacs==radar then
                if t.active then active=active+1 end
                for _,s in ipairs(t.slots) do
                    if s.flight then
                        total=total+1
                        air=air+s.flight.airCount
                    end
                end
            end
        end
        return string.format("%d/%d/%d",total,air,active)
    end
    local function report(side,radar)
        local rows={radar and "己方预警机" or "己方加油区  |  软管与硬管分别交班"}
        for _,t in ipairs(tracks) do
            if t.side==side and t.awacs==radar then
                rows[#rows+1]=string.format("%s %s  %.3f MHz AM  %d m",t.role,t.kind,t.mhz,t.alt)
                if radar and side==BLUE then rows[#rows+1]="F-14 Link 4A  ON / TAC，按膝板选择 E-3A 链路频率" end
                if t.channel then rows[#rows+1]="值班台 TACAN "..t.channel.."Y "..t.ident end
                if coord and coord.LOtoLL then
                    local lat,lon=coord.LOtoLL({x=t.x,y=t.alt,z=t.y})
                    rows[#rows+1]=string.format("航线中心 N %.3f E %.3f  |  %d kt TAS",lat,lon,t.speed*1.94384)
                end
                for _,s in ipairs(t.slots) do
                    local f=s.flight
                    local delay=math.ceil((s.ready-timer.getTime())/60)
                    local status=f and f.phase or (delay>0 and "待命/整备 "..delay.." 分钟" or "地面预备")
                    if f and radar then status=status.."  出发场 "..f.base.label end
                    if f and f.fuel then status=status..string.format(" 余油 %d%%",f.fuel*100) end
                    if f and f.airCount>0 then
                        status=status..string.format("  高度 %d m",f.pos.y)
                    end
                    rows[#rows+1]=label(t,s.index).."  "..status
                end
            end
        end
        rows[#rows+1]=radar and "调频后请求 PICTURE 或 BOGEY DOPE。" or "调频后呼叫值班机。请按机型选择加油接口。"
        return table.concat(rows,"\n")
    end
    function Awacs.report(side) return report(side,true) end
    function Awacs.tankers(side) return report(side,false) end
end
