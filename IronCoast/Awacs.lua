-- One rear support area per coalition. The two refuelling corridors
-- have distinct horizontal sectors, height blocks and radios.
local Awacs = {}
do
    local BLUE,RED=coalition.side.BLUE,coalition.side.RED
    local tracks,serial={},0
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
    local function legs(t,alt)
        local wind=atmosphere.getWind({x=t.x,y=alt,z=t.y})
        local leg=wind.z>0 and -29000 or 29000
        return {x=t.x,y=t.y-leg},{x=t.x,y=t.y+leg}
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
    local function launch(t,slot,now,opening)
        slot.ready=now+25
        local base=AirOps.home(t.side)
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
            AirOps.log(name.." "..t.kind.." "..label(t,slot.index).." "..t.mhz.." MHz"..
                (start.enroute and " AWACS enroute" or ""))
        end
    end
    local function inZone(t,f)
        return f.airborne and not f.landed and math.abs(f.pos.x-t.x)<12000
           and math.abs(f.pos.z-t.y)<39000 and math.abs(f.pos.y-f.alt)<350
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
        f.phase,f.since,f.check,f.alt="值班",now,now+180,t.alt
        t.active=slot
        local msg=t.role.."在位  "..label(t,slot.index).."  "..t.mhz.." MHz AM"
        if t.channel then msg=msg.."  TACAN "..t.channel.."Y "..t.ident end
        trigger.action.outTextForCoalition(t.side,msg,10,false)
        AirOps.log(f.name.." on station "..msg)
    end
    local function update(t,now,opening)
        local inbound,ready=nil,nil
        for _,s in ipairs(t.slots) do
            local f=s.flight
            if f then
                if not AirOps.poll(f,now) then
                    s.ready=now+AirOps.turnaround(f)
                    if f.lost and t.awacs then t.recover=now+600 end
                    s.flight=nil
                elseif not f.reason and f.airborne and not f.landed then
                    if f.health<0.85 or f.fuel<AirOps.reserve(f) then
                        AirOps.rtb(f,f.health<0.85 and "受损" or "低油",now)
                    elseif t.active==s then
                        if now>=f.check and (math.abs(f.pos.x-t.x)>24000 or math.abs(f.pos.z-t.y)>55000) then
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
        if ready and not inbound and (not current or due) and now>=(t.recover or 0) then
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
    function Awacs.init() Awacs.update(timer.getTime(),true) end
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
                if t.channel then rows[#rows+1]="值班台 TACAN "..t.channel.."Y "..t.ident end
                if coord and coord.LOtoLL then
                    local lat,lon=coord.LOtoLL({x=t.x,y=t.alt,z=t.y})
                    rows[#rows+1]=string.format("航线中心 N %.3f E %.3f  |  %d kt TAS",lat,lon,t.speed*1.94384)
                end
                for _,s in ipairs(t.slots) do
                    local f=s.flight
                    local delay=math.ceil((math.max(s.ready,t.recover or 0)-timer.getTime())/60)
                    local status=f and f.phase or (delay>0 and "待命/整备 "..delay.." 分钟" or "地面预备")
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
