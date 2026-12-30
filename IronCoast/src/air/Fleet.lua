-- One campaign serial per airframe. A DCS unit name identifies one sortie
-- generation only. Rebuild a serviced airframe with the same tail and type.
local Fleet={}
do
    local fields,batches,inventory={},{},{{},{}}
    -- The training pair shares a DCS controller. Only the original lead is
    -- recorded, even when a new DCS group is built after servicing.
    local selected,flight,plan,metadata
    local generation,notice=0,0
    local set=trigger and trigger.action and trigger.action.setUserFlag
    -- Mission globals are private to this script. Publish only changes via
    -- the existing numeric flag channel. A flag holds exactly three bytes.
    local function publish(key,text)
        if not set then return end
        for i=1,#text,3 do
            local a,b,c=text:byte(i,i+2)
            set(key.."_"..i,a*65536+(b or 0)*256+(c or 0))
        end
        set(key,#text)
    end
    function Fleet.sync()
        if not flight then return end
        local state=table.concat({selected.name,flight.role,flight.phase or "",
            plan and plan.alt or "",plan and plan.speed or "",flight.base.id,
            flight.dest and flight.dest.id or "",flight.reason or ""},"\t")
        if metadata~=state then
            publish("IRON_AI_BIND",state)
            metadata=state
        end
    end
    -- Preserve discrete orders and local events that occur between samples.
    -- Never expose a target, the other flight members, or a controller object.
    local function record(kind,label)
        if not set then return end
        notice=notice+1
        publish("IRON_AI_LOG_"..(notice%16),table.concat({notice,timer.getTime(),kind,label,
            flight.role,plan and plan.alt or "",plan and plan.speed or "",
            flight.dest and flight.dest.id or ""},"\t"))
        set("IRON_AI_HEAD",notice)
    end
    function Fleet.order(f,action,waypoint)
        if not flight or f~=flight then return end
        if waypoint then plan=waypoint end
        Fleet.sync()
        record("action",action)
    end
    local function unbind(a,reason)
        if a~=selected or not flight then return end
        publish("IRON_AI_BIND",reason)
        flight,plan,metadata=nil,nil,nil
    end
    local function listen()
        local events=world and world.event
        if not events or not world.addEventHandler then return end
        local labels={}
        for _,key in ipairs({"TAKEOFF","LAND","SHOT","CRASH","DEAD","EJECTION","HIT"}) do
            local code=events["S_EVENT_"..key]
            if code then labels[code]=key:lower() end
        end
        world.addEventHandler({onEvent=function(_,e)
            local label=labels[e.id]
            if not flight or not label then return end
            local unit=e.initiator
            if label=="hit" then unit=e.target end
            if not unit or not unit.getName then return end
            local ok,name=pcall(unit.getName,unit)
            if ok and name==selected.name then record("event",label) end
        end})
    end
    local function class(role)
        if role=="Support" then return "support" end
        return (role=="Strike" or role=="Watch") and "ground" or "air"
    end
    function Fleet.init(sites)
        AirTasking.fleet=Fleet
        for _,s in ipairs(sites) do fields[s.id]=s end
        for side=1,2 do
            local slots={}
            for index,spec in ipairs(Sectors.fleet[side]) do
                local b={index=index,kind=spec.kind,role=spec.role,side=side,
                    home=assert(fields[spec.site]),frames={},retry=0}
                if b.role=="Support" then
                    slots[b.kind]=(slots[b.kind] or 0)+1
                    b.slot=slots[b.kind]
                end
                for i=1,spec.size do
                    local list=inventory[side]
                    local a={tail=tostring(side*100+#list+1),kind=b.kind,key=class(b.role),
                        side=side,site=b.home,state="pending",batch=b}
                    list[#list+1]=a
                    b.frames[i]=a
                    if spec.training and i==1 then
                        assert(not selected and side==coalition.side.BLUE and b.kind=="FA-18C_hornet"
                            and b.role=="Sweep" and spec.size==2,"invalid training flight")
                        selected=a
                    end
                end
                batches[#batches+1]=b
            end
            assert(#inventory[side]==AirTasking.limits[side].total,"invalid Iron Coast fleet")
        end
        if selected and set then
            set("IRON_AI_GEN",0)
            listen()
        end
    end

    local function unlock(a)
        if a.stand and a.site.reserved[a.stand]==a then a.site.reserved[a.stand]=nil end
        a.stand=nil
    end
    function Fleet.bind(f,b,data)
        f.batch,f.frames,f.idle=b,{},true
        b.flight,b.placed=f,true
        for i,u in ipairs(data.units) do
            local a=b.ready[i]
            a.state,a.site,a.name,a.stand,a.seen="idle",f.base,u.name,u.parking,nil
            f.frames[u.name]=a
            f.base.reserved[u.parking]=a
            if a==selected then
                f.training=true
                generation,notice,flight=generation+1,0,f
                plan=data.route and data.route.points[2] -- departure climb gate
                Fleet.sync()
                if set then
                    set("IRON_AI_HEAD",0)
                    set("IRON_AI_GEN",generation)
                end
            end
        end
    end

    local function lost(a,reason)
        if a.state=="lost" then return end
        if a==selected and flight and flight.idle then flight.training=nil end
        unbind(a,"lost")
        unlock(a)
        a.state,a.name="lost",nil
        AirOps.log("loss side="..a.side.." tail="..a.tail.." "..a.kind.." "..reason)
    end
    -- Identify the missing member, including when another member parked on
    -- the same tick. Scripted recoveries detach the name before destruction.
    local function observe(f,now)
        if now-f.born<5 then return end
        local live={}
        for _,u in ipairs(AirOps.members(f)) do
            if u:isExist() and u:getLife()>0 then live[u:getName()]=true end
        end
        local n=0
        for name,a in pairs(f.frames) do
            if a.name==name then
                if live[name] then a.seen=true end
                if not live[name] and (a.seen or now-f.born>=20) then
                    lost(a,"DCS")
                    if not f.approach and f.parkingBase==f.base then f.stands[f.originStands[name]]=nil end
                else n=n+1 end
            end
        end
        if f.idle then
            f.count=n
            if n==0 then f.batch.flight=nil end
        end
    end
    local function available(f)
        return f and f.idle and f.count>0 and not f.base.halt
            and AirOps.available(f.base,f.owner)
    end
    function Fleet.training()
        if available(flight) then return flight end
    end
    function Fleet.pick(s,role,n,kind)
        local fallback
        for _,b in ipairs(batches) do
            local f=b.flight
            if b.role==(role=="Intercept" and "Sweep" or role) and f and not f.training and f.base==s
                and f.count<=n and available(f) then
                if b.kind==kind then return f end
                fallback=fallback or f
            end
        end
        return fallback
    end
    function Fleet.take(f,role)
        if not available(f) then return end
        f.idle,f.role,f.cancelled,f.withdrawn,f.ticket,f.retries=nil,role,nil,nil,nil,nil
        for name,a in pairs(f.frames) do
            if a.name==name then
                unlock(a)
                a.state="assigned"
            end
        end
        AirTasking.register(f)
        Fleet.order(f,"assign")
        return f
    end
    function Fleet.takeSupport(side,kind,slot)
        for _,b in ipairs(batches) do
            if b.side==side and b.kind==kind and b.slot==slot and available(b.flight) then
                return Fleet.take(b.flight,"Support")
            end
        end
    end

    -- An order rescinded before Start returns the same physical group.
    function Fleet.standDown(f)
        f.idle,f.ticket,f.withdrawn,f.phase=true,nil,nil,"冷机待命"
        f.role,f.redirect,f.target,f.orderAt=f.batch.role,nil,nil,nil
        for name,a in pairs(f.frames) do
            if a.name==name then
                a.state,a.stand="idle",f.originStands[name]
                a.site.reserved[a.stand]=a
            end
        end
        AirTasking.release(f)
        Fleet.order(f,"stand_down")
    end
    function Fleet.recover(f,u,state,now)
        local name=u:getName()
        local a=f.frames[name]
        if not a or a.name~=name then return end
        local inbound=state=="parked" or state=="blocked arrival"
        a.site=inbound and (f.dest or f.base) or f.base
        if a.site.owner~=a.side then lost(a,"captured"); return end
        local damaged=u:getLife()<0.94*math.max(1,u:getLife0())
        local delay=inbound and (f.big and 900 or 600) or 30
        unbind(a,"recovered")
        a.name,a.state,a.ready=nil,"service",now+delay+(damaged and 900 or 0)
    end
    function Fleet.finish(f,now)
        if f.idle then return end
        for name,a in pairs(f.frames) do
            if a.name==name then lost(a,"sortie loss") end
        end
        f.batch.flight=nil
    end

    local function park(b,now)
        if now<b.retry then return end
        b.ready={}
        for _,a in ipairs(b.frames) do
            if a.state=="service" and now>=a.ready then a.state="pending" end
            if a.state=="service" then return end
            if a.state=="pending" then b.ready[#b.ready+1]=a end
        end
        if #b.ready==0 then return end
        b.retry=now+30
        local s=b.ready[1].site
        if s.owner~=b.side then
            for _,a in ipairs(b.ready) do lost(a,"captured") end
            return
        end
        local spawn=b.role=="Support" and Awacs.park or Patrol.park
        if not s.closed and not s.halt and spawn(s,b,now) then return end
        -- The plan identifies preferred bases. If native availability differs
        -- at startup, let other friendly airfields take the overflow.
        if not b.placed then
            local alternatives={}
            for _,other in pairs(fields) do
                if other~=s and not other.halt and AirOps.available(other,b.side) then
                    alternatives[#alternatives+1]={site=other,d=AirOps.distance(s.base:getPoint(),other.base:getPoint())}
                end
            end
            table.sort(alternatives,function(a,b)
                if a.d==b.d then return a.site.id<b.site.id end
                return a.d<b.d
            end)
            b.fallback=alternatives
        end
    end
    function Fleet.update(now)
        for _,b in ipairs(batches) do
            if b.flight then observe(b.flight,now) end
        end
        -- Protect large stands first. Retry only unplaced batches.
        for _,heavy in ipairs({true,false}) do
            for _,b in ipairs(batches) do
                if not b.flight and (b.role=="Support")==heavy then park(b,now) end
            end
            for _,b in ipairs(batches) do
                if b.fallback then
                    local spawn=heavy and Awacs.park or Patrol.park
                    for _,other in ipairs(b.fallback) do
                        if spawn(other.site,b,now) then break end
                    end
                    b.fallback=nil
                end
            end
        end
        Patrol.allocate()
    end

    -- Resolve damage against the actual object location, never the saved
    -- departure/return slot. A dead member cannot be charged a second time.
    local function removeGround(s,shelter)
        local count=0
        for _,b in ipairs(batches) do
            local f=b.flight
            if f and (shelter or f.owner~=s.owner) then
                for _,u in ipairs(AirOps.members(f)) do
                    if u:isExist() and u:getLife()>0 and not u:inAir() then
                        local p,name=u:getPoint(),u:getName()
                        local a=f.frames[name]
                        local here
                        if shelter then
                            here=Airspace.nearestStand(s,p,15)==shelter.id
                        else
                            here=(f.dest or f.base)==s and AirOps.distance(p,s.base:getPoint())<5000
                        end
                        if here and a and a.name==name then
                            lost(a,shelter and "shelter "..s.id.."/"..shelter.id or "captured")
                            if not f.approach and f.parkingBase==f.base then f.stands[f.originStands[name]]=nil end
                            u:destroy()
                            count=count+1
                        end
                    end
                end
            end
        end
        return count
    end
    function Fleet.shelterHit(s,h,damage)
        if h.lost then return end
        h.hp=math.max(0,h.hp-damage)
        s.attacked=true
        if h.hp>0 then return end
        h.lost=true
        s.capacity=math.max(0,s.capacity-1)
        local count=removeGround(s,h)
        AirOps.log("shelter closed "..s.id.."/"..h.id.." losses="..count)
        trigger.action.outTextForCoalition(s.owner,s.label.." 加固机库 "..h.id.." 损毁，库内 AI 损失 "..count.." 架。",10,false)
    end
    function Fleet.capture(s)
        removeGround(s)
        for _,a in ipairs(inventory[3-s.owner]) do
            if a.site==s and (a.state=="service" or a.state=="pending") then lost(a,"captured") end
        end
    end
    function Fleet.stats(side)
        local n={total=#inventory[side],lost=0,parked=0,ready=0,service=0,assigned=0,pending=0,
            held={air=0,ground=0,support=0}}
        for _,a in ipairs(inventory[side]) do
            local key=a.state=="idle" and "ready" or a.state
            n[key]=n[key]+1
            if key=="ready" or (key=="assigned" and a.batch.flight.staged) then n.parked=n.parked+1 end
            if key=="service" or key=="lost" or key=="pending" then n.held[a.key]=n.held[a.key]+1 end
        end
        return n
    end
    function Fleet.report(s)
        local parked,total,damaged=0,0,0
        for _,h in pairs(s.shelters) do
            total=total+1
            if h.lost then damaged=damaged+1 end
        end
        for _,a in ipairs(inventory[s.owner]) do
            if a.site==s and (a.state=="idle" or (a.state=="assigned" and a.batch.flight.staged)) then
                parked=parked+1
            end
        end
        local n=Fleet.stats(s.owner)
        return string.format("本场冷机 %d 架 · 加固机库可用 %d/%d\n己方编制 %d · 损失 %d · 整备 %d · 待安置 %d",
            parked,total-damaged,total,n.total,n.lost,n.service,n.pending)
    end
end
