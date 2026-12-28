-- Shared runway, parking and recovery logic. All clocks use DCS mission seconds.
local AirOps = {}
do
    local bases, reserved, departures = {}, {}, {}
    local function log(text) env.info("[IronAir] "..text) end
    AirOps.log = log
    -- Names follow DCS me_action_db. These are mission editor option values.
    AirOps.id = {roe=0, reaction=1, radar=3, formation=5, bingo=6, prohibitAG=17, missileAttack=18, landing=36}
    AirOps.value = {priorityTargets=1, maxRange=0, midRange=2, assigned=2, returnFire=3, hold=4, evade=2, search=2, continuous=3,
        echelonOpen=262146, trailOpen=131074, rtbWithoutAAR=2, landInSequence=3}
    local id, value = AirOps.id, AirOps.value
    function AirOps.option(order, name, setting)
        return {id="WrappedAction", enabled=true, auto=false, number=order,
            params={action={id="Option",params={name=name,value=setting}}}}
    end
    -- Minimum terrain clearance for scripted transit points. Native ATC owns
    -- runway selection, taxi clearances, takeoff and the final approach.
    function AirOps.floorMSL(x,z,clearance)
        local top=0
        for dx=-3000,3000,1500 do
            for dz=-3000,3000,1500 do
                top=math.max(top,land.getHeight({x=x+dx,y=z+dz}))
            end
        end
        return math.ceil((top+clearance)/100)*100
    end
    function AirOps.init(fields)
        for _,s in ipairs(fields) do bases[s.id]=s end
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
    -- At Batumi, adjacent 08/09 share a tight taxi exit. Prefer the main
    -- apron (01,04) and leave the two marked heavy stands available.
    local batumiRank = {[6]=1,[10]=2,[8]=3,[11]=4,[9]=5,[7]=6}
    function AirOps.launch(s,side,nation,data,big,now,start)
        -- The initial support flights start engines together on separate
        -- stands. DCS ATC still sequences taxi and runway clearances.
        local role=big and "Support" or (start and start.role or "CAP")
        if AirTasking.room(side,role)<#data.units then return end
        local opening=start and start.opening
        if not AirOps.available(s,side) or (not opening and now<(departures[s.id] or 0)) then return end
        local stands={}
        local locks=reserved[s.id] or {}
        reserved[s.id]=locks
        for _,slot in pairs(s.base:getParking(true) or {}) do
            local id,pos,k=slot.Term_Index,slot.vTerminalPos,slot.Term_Type
            if id and pos and (k==68 or k==72 or k==104) and now>=(locks[id] or 0) then
                local wide=large(s,pos) or (not heavy[s.id] and k==104)
                if not big or wide then
                    local rank=(wide and 10000 or 0)+id
                    if s.id==22 and not big then rank=batumiRank[id] or (rank+100) end
                    stands[#stands+1]={id=id,pos=pos,rank=rank}
                end
            end
        end
        table.sort(stands,function(a,b) return a.rank<b.rank end)
        if #stands<#data.units then
            if now>=(s.nextParkingLog or 0) then
                log(data.name.." parking wait at "..s.name.." suitable="..#stands)
                s.nextParkingLog=now+120
            end
            return
        end
        for i,u in ipairs(data.units) do
            local stand=stands[i]
            u.x,u.y,u.alt,u.speed=stand.pos.x,stand.pos.z,stand.pos.y,0
            u.parking=stand.id
            u.heading,u.psi=0,0
        end
        local p=stands[1].pos
        data.x,data.y=p.x,p.z
        local fighter=role=="Sweep" or role=="Intercept"
        local departure={
            AirOps.option(1,id.bingo,value.rtbWithoutAAR),
            AirOps.option(2,id.reaction,value.evade),
            AirOps.option(3,id.roe,big and value.hold or (fighter and value.priorityTargets or value.returnFire)),
        }
        if not big then
            departure[4]=AirOps.option(4,id.formation,value.echelonOpen)
            departure[5]=AirOps.option(5,id.landing,value.landInSequence)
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
        table.insert(data.route.points,1,dep)
        local ok,g=pcall(coalition.addGroup,nation,Group.Category.AIRPLANE,data)
        if not ok or not g then
            env.warning("[IronAir] spawn rejected "..data.name.." "..tostring(g))
            return
        end
        for i=1,#data.units do locks[stands[i].id]=now+90 end
        if not opening then departures[s.id]=now+35 end
        log(data.name.." cold "..s.name.." count="..#data.units.." stand="..stands[1].id)
        local f={role=role,link=linked,radar=data.task=="AWACS",name=data.name,owner=side,base=s,group=g,born=now,big=big,phase="冷启动",size=#data.units,airCount=0}
        AirTasking.register(f)
        return f
    end
    function AirOps.home(side) return bases[side==coalition.side.BLUE and 29 or 12] end
    function AirOps.members(f)
        if f and f.group and f.group:isExist() then return f.group:getUnits() or {} end
        return {}
    end
    local function suitable(f,s)
        if not AirOps.available(s,f.owner) then return false end
        if not f.big or s==f.base then return true end
        -- Do not send an AWACS or tanker into a short strip or a full apron.
        if AirfieldData[s.id].length_m < 2400 then return false end
        for _,slot in pairs(s.base:getParking(true) or {}) do
            if slot.vTerminalPos and (large(s,slot.vTerminalPos) or
                (not heavy[s.id] and slot.Term_Type==104)) then return true end
        end
        return false
    end
    local function divert(f,pos,now)
        local dest,best=nil,math.huge
        for _,s in pairs(bases) do
            if suitable(f,s) then
                local d=AirOps.distance(pos,s.base:getPoint())
                if s==f.base and not f.emergency then d=0 end
                if d<best then dest,best=s,d end
            end
        end
        local route={AirOps.point(pos.x,pos.z,pos.y,f.big and 155 or 185)}
        if dest then
            local a=dest.base:getPoint()
            local distance=AirOps.distance(pos,a)
            if distance>45000 then
                -- Transition from the long return leg before handing off to ATC.
                local x,z=a.x+(pos.x-a.x)*30000/distance,a.z+(pos.z-a.z)*30000/distance
                route[#route+1]=AirOps.point(x,z,math.max(AirOps.floorMSL(x,z,1200),a.y+2400),155)
            end
            local last=AirOps.point(a.x,a.z,a.y,120)
            last.type,last.action,last.airdromeId="Land","Landing",dest.id
            route[#route+1]=last
        else
            local h=AirOps.home(f.owner).base:getPoint()
            local x,z=h.x,h.z-27000
            local altitude=math.max(AirOps.floorMSL(x,z,1500),f.big and 3900 or 3300)
            route[2]=AirOps.point(x,z,altitude,155,
                {{id="Orbit",enabled=true,auto=false,number=1,params={pattern="Circle",
                point={x=x,y=z},altitude=altitude,speed=155}}})
        end
        local ctrl=f.group:getController()
        if not ctrl then return end
        ctrl:setOption(id.roe,value.hold)
        if not f.big then
            ctrl:setOption(id.formation,value.trailOpen)
            ctrl:setOption(id.landing,value.landInSequence)
        end
        ctrl:setTask({id="Mission",params={airborne=true,route={points=route}}})
        f.dest,f.nextCheck=dest,now+30
        f.phase=dest and ((dest==f.base and "返航 " or "备降 ")..dest.label) or "等待开放"
        log(f.name.." "..f.reason.." "..f.phase)
    end
    function AirOps.rtb(f,reason,now)
        if not f.airborne or f.reason then return end
        f.reason=reason
        f.emergency=(f.health or 1)<0.75 or (f.fuel or 1)<0.15
        divert(f,f.pos,now)
    end
    -- Use the lowest fuel fraction in the formation. Extend the reserve for
    -- long transits and holding. This is a simulation policy, not aircraft data.
    function AirOps.reserve(f)
        local nearest=math.huge
        for _,s in pairs(bases) do
            if AirOps.available(s,f.owner) and (not f.big or AirfieldData[s.id].length_m>=2400) then
                nearest=math.min(nearest,AirOps.distance(f.pos,s.base:getPoint()))
            end
        end
        local distance=AirOps.available(f.base,f.owner) and AirOps.distance(f.pos,f.base.base:getPoint()) or nearest
        return (f.big and 0.24 or 0.27)+math.min(0.15,math.max(0,distance-50000)/1000000)
    end

    -- Do not recycle a flight on a timer while it is still flying or taxiing.
    -- DCS may remove parked AI after shutdown. If retained, release only
    -- stationary aircraft after turnaround on the ground.
    local function poll(f,now)
        local previous=f.count or f.size
        local n,air,stationary,fuel,health=0,0,true,1,1
        for _,u in ipairs(AirOps.members(f)) do
            if u:isExist() and u:getLife()>0 then
                n=n+1
                local v=u:getVelocity()
                if v.x^2+v.y^2+v.z^2>1 then stationary=false end
                if u:inAir() then
                    air=air+1
                    if air==1 then f.pos=u:getPoint() end
                end
                fuel=math.min(fuel,u:getFuel() or 1)
                health=math.min(health,u:getLife()/math.max(1,u:getLife0()))
            end
        end
        f.fuel,f.health,f.count,f.airCount=fuel,health,n,air
        if n==0 then
            if now-f.born<20 then f.count=previous; return true end
            f.lost=not f.landed
            log(f.name..(f.lost and " lost" or " parked"))
            return false
        end
        if health<0.94 then f.damaged=true end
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
            f.landed,f.stopped=nil,nil
            if f.reason and (not f.dest or not AirOps.available(f.dest,f.owner)) and now>=(f.nextCheck or 0) then
                divert(f,f.pos,now)
            end
        elseif f.airborne then
            if not f.landed then log(f.name.." landed") end
            f.landed=f.landed or now
            f.phase="落地滑行"
            f.stopped=stationary and (f.stopped or now) or nil
            if f.stopped and now-f.stopped>=180 then
                f.group:destroy()
                log(f.name.." ground service")
                return false
            end
        else
            local hold=not AirOps.available(f.base,f.owner)
            if hold~= (f.held or false) then
                local ctrl=f.group:getController()
                if ctrl then
                    ctrl:setOnOff(not hold)
                    f.held=hold
                    f.phase=hold and "封场等待" or "等待滑行"
                end
            end
            if not f.held then
                if not stationary and not f.taxi then
                    f.taxi=now
                    log(f.name.." taxi "..f.base.name)
                end
                f.phase=not f.taxi and "冷启动" or (stationary and "等待放行" or "滑行")
                if now-f.born>1200 and not f.delayed then
                    log(f.name.." departure delayed "..f.base.name)
                    f.delayed=true
                end
            end
        end
        return true
    end
    function AirOps.poll(f,now)
        local before=f.count or f.size
        local alive=poll(f,now)
        if not alive then
            AirTasking.service(f,before,now+AirOps.turnaround(f))
            AirTasking.release(f)
        elseif f.count<before then
            AirTasking.service(f,before-f.count,now+(f.big and 600 or 300))
        end
        return alive
    end
    function AirOps.turnaround(f)
        if f.lost then return f.big and 600 or 300 end
        return (f.big and 900 or 600)+(f.damaged and 900 or 0)
    end
end
