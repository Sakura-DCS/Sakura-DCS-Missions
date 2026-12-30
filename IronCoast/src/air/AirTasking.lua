-- Campaign AI only. A flight occupies its allocation through taxi, RTB and recovery.
local AirTasking={}
do
    local BLUE,RED=coalition.side.BLUE,coalition.side.RED
    AirTasking.limits={
        [BLUE]={total=50,air=28,ground=16,support=6,cap=2,sweep=2,intercept=2,attack=2},
        [RED] ={total=50,air=28,ground=16,support=6,cap=2,sweep=2,intercept=2,attack=2},
    }
    local roster,links={},0
    local service={[BLUE]={},[RED]={}}
    local function category(role)
        if role=="Support" then return "support" end
        return (role=="Strike" or role=="Watch") and "ground" or "air"
    end
    function AirTasking.count(side)
        local n={air=0,ground=0,support=0,total=0,CAP=0,Sweep=0,Intercept=0,training=0,linked=0,airborne=0,staged=0,servicing=0,held={air=0,ground=0,support=0}}
        for f in pairs(roster) do
            if f.owner==side then
                local size=f.count or f.size
                local key=category(f.role)
                n[key],n.total=n[key]+size,n.total+size
                if key=="air" then
                    -- The training pair counts against the fleet and airframe
                    -- totals but has an independent slot from ordinary sweeps.
                    local role=f.training and "training" or f.role
                    n[role]=n[role]+size
                end
                n.airborne=n.airborne+(f.airCount or 0)
                if f.staged then n.staged=n.staged+size end
                if f.link then n.linked=n.linked+size end
            end
        end
        if AirTasking.fleet then
            local stock=AirTasking.fleet.stats(side)
            n.reserve,n.servicing,n.held=stock.ready,stock.service,stock.held
            n.lost,n.pending,n.parked=stock.lost,stock.pending,stock.parked
            return n
        end
        local queue=service[side]
        local now=timer.getTime()
        for i=#queue,1,-1 do
            local item=queue[i]
            if now>=item.ready then table.remove(queue,i)
            else
                n.held[item.key]=n.held[item.key]+item.size
                n.servicing=n.servicing+item.size
            end
        end
        n.reserve=AirTasking.limits[side].total-n.total-n.servicing
        return n
    end
    function AirTasking.room(side,role)
        local limit,n,key=AirTasking.limits[side],AirTasking.count(side),category(role)
        local free=math.min(n.reserve,limit[key]-n[key]-n.held[key])
        if role=="CAP" then free=math.min(free,limit.cap-n.CAP)
        elseif role=="Sweep" then free=math.min(free,limit.sweep-n.Sweep)
        elseif role=="Intercept" then free=math.min(free,limit.intercept-n.Intercept)
        elseif key=="ground" then free=math.min(free,limit.attack-n.ground) end
        return math.max(0,free)
    end
    function AirTasking.register(f) roster[f]=true end
    function AirTasking.active() return pairs(roster) end
    function AirTasking.service(f,size,ready)
        if size>0 then
            local queue=service[f.owner]
            queue[#queue+1]={key=category(f.role),size=size,ready=ready}
        end
    end
    function AirTasking.release(f) roster[f]=nil end

    -- Use the DCS aircraft-specific Link16 descriptor defaults. Keep one
    -- mission member list per aircraft and keep STNs separate from unit IDs.
    function AirTasking.link(data,departure)
        local kind=data.units[1].type
        local viper=kind=="F-16C_50"
        if not viper and kind~="FA-18C_hornet" then return end
        links=links+1
        local first=9000000-links*4
        for i,u in ipairs(data.units) do
            u.unitId=first+i
            u.AddPropAircraft={STN_L16=string.format("%05o",16384+(links*4+i)%8192)}
            local members={}
            for j=1,#data.units do
                members[j]={missionUnitId=first+j}
                if viper then members[j].TDOA=true end
            end
            local settings=viper and {missionChannel=1,fighterChannel=1,specialChannel=1,
                transmitPower=3,flightLead=i==1} or {AIC_Channel=1,FF1_Channel=2,FF2_Channel=3,
                VOCA_Channel=4,VOCB_Channel=5,transmitPower=0}
            u.datalinks={Link16={settings=settings,network={teamMembers=members,donors={}}}}
        end
        departure[#departure+1]={id="WrappedAction",enabled=true,auto=false,number=#departure+1,
            params={action={id="EPLRS",params={value=true}}}}
        return true
    end

    -- One scan per simulation instant, shared by the hook and both planners.
    -- Each scan starts empty. Do not extrapolate or retain lost plots.
    local plots={[RED]={},[BLUE]={}}
    local sampled=-math.huge
    -- Weapon handles are candidates, never evidence of an enemy radar return.
    local flying={}
    local function onShot(event)
        local w=event.weapon
        if event.id~=world.event.S_EVENT_SHOT or not w or w:getDesc().category~=Weapon.Category.MISSILE then return end
        local side=event.initiator and event.initiator:getCoalition() or w:getCoalition()
        local id=tonumber(w.id_)
        if id and plots[side] then flying["m-"..id]={weapon=w,side=side} end
    end
    if world and world.addEventHandler and world.event then
        world.addEventHandler({onEvent=function(_,event) pcall(onShot,event) end})
    end
    local function sampleMissile(key,shot)
        local w=shot.weapon
        if not w:isExist() then return false end
        local p,v=w:getPoint(),w:getVelocity()
        shot.track={id=key,missile=true,model="Unknown",pos=p,stamp=sampled,
            heading=math.deg(math.atan2(v.z,v.x))%360,speed=math.sqrt(v.x*v.x+v.z*v.z)}
        return true
    end
    local function confirm(side,c,method,key,shot)
        local detected,visible=c:isTargetDetected(shot.weapon,method)
        if detected and visible~=false then plots[side][key]=shot.track end
    end
    local function detect(side,c,method,d)
        local o=d.object
        if not o or not o:isExist() or o:getCoalition()~=3-side then return end
        local id=tonumber(o.id_ or o:getID())
        if not id then return end
        local weapon=o:getCategory()==Object.Category.WEAPON
        local cat=o:getDesc().category
        if weapon then
            if cat~=Weapon.Category.MISSILE then return end
        elseif cat~=2 and not ((cat==0 or cat==1) and o:inAir()) then return end
        local key=(weapon and "m-" or cat==2 and "g-" or "r-")..id
        local previous=plots[side][key]
        local detected,visible,lastTime,known,ranged=c:isTargetDetected(o,method)
        if not detected or visible==false or d.visible==false then return end
        if not weapon and not (ranged or (ranged==nil and d.distance)) then return end
        local model=(known or d.type) and o:getTypeName() or "Unknown"
        if previous and (previous.model~="Unknown" or model=="Unknown") then return end
        local p,v=o:getPoint(),o:getVelocity()
        plots[side][key]={id=key,stamp=tonumber(lastTime) or 0,ground=not weapon and cat==2,missile=weapon,
            pos={x=p.x,y=p.y,z=p.z},model=model:gsub("%c",""),
            heading=math.deg(math.atan2(v.z,v.x))%360,speed=math.sqrt(v.x*v.x+v.z*v.z)}
    end
    local function scan(u,side,category,seen)
        if not u:isExist() or not u:isActive() or u:getLife()<=0 or u:getCoalition()~=side then return end
        if category==Group.Category.GROUND then
            if not (u:hasAttribute("Air Defence") or u:hasAttribute("EWR") or u:hasAttribute("SAM SR")
                or u:hasAttribute("SAM TR") or u:hasAttribute("AAA")) then return end
        elseif category~=Group.Category.SHIP and not u:inAir() then return end
        local id=u:getID()
        if seen[id] then return end
        seen[id]=true
        local c=u:getController()
        local method=Controller.Detection.RADAR
        if not c or not method or not c.getDetectedTargets or not c.isTargetDetected then return end
        for _,d in pairs(c:getDetectedTargets(method) or {}) do
            pcall(detect,side,c,method,d)
        end
        -- The bulk list can omit weapons. Check only live, unconfirmed enemy missiles.
        for key,shot in pairs(flying) do
            if side~=shot.side and not plots[side][key] then pcall(confirm,side,c,method,key,shot) end
        end
    end
    local function refresh()
        local now=timer.getTime()
        if sampled==now then return end
        sampled=now
        plots={[RED]={},[BLUE]={}}
        for key,shot in pairs(flying) do
            local ok,live=pcall(sampleMissile,key,shot)
            if not ok or not live then flying[key]=nil end
        end
        if not coalition.getGroups then return end
        for side in pairs(plots) do
            local seen={}
            for _,category in ipairs({Group.Category.AIRPLANE,Group.Category.HELICOPTER,
                Group.Category.SHIP,Group.Category.GROUND}) do
                for _,g in pairs(coalition.getGroups(side,category) or {}) do
                    if g:isExist() then
                        for _,u in pairs(g:getUnits() or {}) do pcall(scan,u,side,category,seen) end
                    end
                end
            end
            -- Some DCS versions omit dynamic player slots from getGroups.
            for _,u in pairs(coalition.getPlayers(side) or {}) do
                pcall(scan,u,side,Group.Category.AIRPLANE,seen)
            end
        end
    end
    function AirTasking.picture(side)
        local tracks={}
        refresh()
        for _,t in pairs(plots[side]) do
            if not t.missile then tracks[#tracks+1]=t end
        end
        return tracks
    end
    -- The hook and mission have separate globals. Send a single frame via
    -- numeric flags, using the same channel as the airfield reports.
    if timer.scheduleFunction and trigger and trigger.action.setUserFlag then
        local set=trigger.action.setUserFlag
        local models={}
        local function writeTrack(i,key,side,t,launch,confirmed)
            local prefix="IRON_R_"..i.."_"
            local lat,lon=coord.LOtoLL(t.pos)
            local id=tonumber(key:sub(3))
            set(prefix.."HI",math.floor(id/65536))
            set(prefix.."LO",id%65536)
            set(prefix.."SIDE",side)
            -- 1 aircraft, 2 ground, 3 missile report, 4 launch, 5 both.
            set(prefix.."KIND",launch and (confirmed and 5 or 4) or t.missile and 3 or t.ground and 2 or 1)
            set(prefix.."LAT",math.floor((lat+90)*100000+0.5))
            set(prefix.."LON",math.floor((lon+180)*100000+0.5))
            set(prefix.."HDG",math.floor(t.heading+0.5)%360)
            if t.missile then return end
            set(prefix.."ALT",math.max(0,math.floor(t.pos.y+1000.5)))
            set(prefix.."SPD",math.floor(t.speed*10+0.5))
            -- Three bytes per flag fit exactly in a single-precision number.
            local model=t.model
            if #model>96 or model=="" then model="Unknown" end
            if models[i]~=model then
                for j=1,#model,3 do
                    local x,y,z=model:byte(j,j+2)
                    set(prefix.."T"..j,x*65536+(y or 0)*256+(z or 0))
                end
                set(prefix.."LEN",#model)
                models[i]=model
            end
        end
        local function publish(now)
            refresh()
            local n=0
            for key,shot in pairs(flying) do
                if shot.track and n<128 then
                    n=n+1
                    writeTrack(n,key,shot.side,shot.track,true,plots[3-shot.side][key])
                end
            end
            for source,tracks in pairs(plots) do
                for key,t in pairs(tracks) do
                    if not flying[key] and n<512 then
                        n=n+1
                        writeTrack(n,key,3-source,t)
                    end
                end
            end
            set("IRON_R_TIME",math.floor(now*10))
            set("IRON_R_COUNT",n+1)
        end
        timer.scheduleFunction(function(_,now)
            local ok,err=pcall(publish,now)
            if not ok then
                set("IRON_R_COUNT",0)
                env.warning("[IronAir] Radar report unavailable: "..tostring(err))
            end
            return now+0.5
        end,nil,timer.getTime()+0.5)
    end
end
