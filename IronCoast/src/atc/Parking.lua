-- Advisory only. DCS owns taxi clearance and the native dynamic spawn list.
local Parking={}
do
    local arrivals,airborne={},{}
    local nextMark=7810000
    local function distance(a,b)
        return math.sqrt((a.x-b.x)^2+(a.z-b.z)^2)
    end
    local function say(r,text,seconds)
        trigger.action.outTextForUnit(r.key,r.site.label.." 地面 | "..text,seconds,false)
    end
    local function removeGuide(r)
        if r.guide and r.guide:isExist() then r.guide:destroy() end
        r.guide=nil
    end
    local function release(r)
        local locks=r.site.playerParking
        if r.slot and locks[r.slot.id]==r then locks[r.slot.id]=nil end
        if r.mark then
            pcall(trigger.action.removeMark,r.mark)
            r.mark=nil
        end
        removeGuide(r)
        r.slot,r.nextText,r.check=nil,nil,nil
    end
    local function clear(p,radius,category,ignore)
        local ok=true
        world.searchObjects(category,{id=world.VolumeType.SPHERE,params={point=p,radius=radius}},
            function(o)
                if ignore and o:getID()==ignore then return true end
                ok=false
                return false
            end)
        return ok
    end

    -- Only a side marker inside the bay. Never route a moving group across the apron.
    local function marshal(r,p,along,side,d,speed,now)
        local target=r.slot.pos
        if d<6 or d>32 or along<5 or math.abs(side)>4 or speed>5 or r.span>23 or
            not clear(target,48,Object.Category.UNIT,r.key) then
            removeGuide(r)
            return
        end
        if r.guide or now<(r.tryGuide or 0) then return end
        r.tryGuide=now+5
        local dx,dz=(target.x-p.x)/d,(target.z-p.z)/d
        for _,offset in ipairs({-13,13}) do
            local q={x=target.x+8*dx-offset*dz,z=target.z+8*dz+offset*dx}
            local xy={x=q.x,y=q.z}
            q.y=land.getHeight(xy)
            local surface=land.getSurfaceType(xy)
            local free=surface==land.SurfaceType.LAND or surface==land.SurfaceType.RUNWAY
            for _,other in ipairs(r.site.stands) do
                if distance(other,target)>1 and distance(q,other)<22 then free=false break end
            end
            if free and math.abs(q.y-target.y)<1.5 and not Airspace.onRunway(r.site,q)
                and clear(q,6,Object.Category.SCENERY) and clear(q,6,Object.Category.STATIC) then
                r.guide=coalition.addStaticObject(country.id.USA,{
                    name="Iron-Guide-"..r.key.."-"..now,type="us carrier tech",category="Personnel",
                    shape_name="carrier_tech_USA",x=q.x,y=q.z,hidden=true,dead=false,
                    heading=math.atan2(p.z-q.z,p.x-q.x)})
                return
            end
        end
    end

    local function assign(r,p,now)
        local s=r.site
        local options=AirOps.playerOptions(s)
        for _,slot in ipairs(options) do
            slot.cost=distance(p,slot.pos)+(slot.heavy and 5000 or 0)
        end
        table.sort(options,function(a,b)
            if a.cost==b.cost then return a.id<b.id end
            return a.cost<b.cost
        end)
        for _,slot in ipairs(options) do
            if (slot.kind==104 or (slot.kind==72 and r.span<=15)) and
                (r.span<=25 or slot.heavy) and clear(slot.pos,math.max(21,r.span),Object.Category.UNIT,r.key)
                and clear(slot.pos,7,Object.Category.STATIC) then
                s.playerParking=s.playerParking or {}
                s.playerParking[slot.id]=r
                r.slot,r.check=slot,now+5
                local group=r.unit:getGroup()
                if group and trigger.action.markToGroup then
                    nextMark=nextMark+1
                    local text=s.label.." | "..r.unit:getPlayerName().." → "..slot.id
                    if pcall(trigger.action.markToGroup,nextMark,text,slot.pos,group:getID(),true,"") then
                        r.mark=nextMark
                    end
                end
                return
            end
        end
        r.retry=now+15
        if now>=(r.notice or 0) then
            say(r,"暂无合适的空闲机位，请保持滑行道畅通。",7)
            r.notice=now+60
        end
    end

    local function available(r,d)
        local s,id=r.site,r.slot.id
        if s.reserved[id] then return false end
        -- DCS may mark a bay occupied by the approaching player themselves.
        if d<=40 then return true end
        for _,v in pairs(s.base:getParking(true) or {}) do
            if v.Term_Index==id then return true end
        end
        return false
    end

    local function guide(r,p,now)
        local u,s=r.unit,r.site
        if s.closed or s.owner~=BLUE or distance(p,s.base:getPoint())>6000 then
            return false
        end
        -- Keep the AI exclusion even if DCS briefly lists an occupied stand as free.
        if r.parked then return distance(p,r.slot.pos)<20 end
        if now>=r.expires then return false end
        if Airspace.onRunway(s,p) then
            if r.slot then release(r) end
            return true
        end
        local v=u:getVelocity()
        local speed=math.sqrt(v.x^2+v.z^2)
        if speed>18 then removeGuide(r) return true end
        if not r.slot then
            if now<(r.retry or 0) then return true end
            assign(r,p,now)
            if not r.slot then return true end
        end

        local goal=r.slot.pos
        local d=distance(p,goal)
        if d<=45 or now>=r.check then
            r.check=now+5
            if not available(r,d) or not clear(goal,20,Object.Category.UNIT,r.key) then
                release(r)
                say(r,"原机位有交通冲突，停止引导，请避让并等待重新分配。",5)
                r.retry=now+6
                return true
            end
        end
        local axis=u:getPosition().x
        local x,z=goal.x-p.x,goal.z-p.z
        local along,side=x*axis.x+z*axis.z,z*axis.x-x*axis.z
        local label="机位 "..r.slot.id.." | "
        if d<=2 and speed<0.15 then
            say(r,label.."已停稳，距机位中心 "..string.format("%.1f 米。",d),6)
            removeGuide(r)
            if r.mark then pcall(trigger.action.removeMark,r.mark) r.mark=nil end
            r.parked=true
            return true
        end
        if now>=(r.nextText or 0) or (d<=35 and not r.final) then
            local text,interval
            if d>35 then
                local angle=math.deg(math.atan2(side,along))
                text=string.format("目标在%s %.0f°，直线 %.0f 米。请沿滑行道行驶。",
                    angle<0 and "左侧" or "右侧",math.abs(angle),d)
                interval=8
            elseif d<=2 then
                text="停止！已到机位中心附近。"
                interval=1
            elseif along<0 then
                text=string.format("目标在机后 %.1f 米，请停稳并重新确认位置。",d)
                interval=2
            else
                local lateral=math.abs(side)<0.6 and "已对正" or
                    string.format("目标偏%s %.1f 米",side<0 and "左" or "右",math.abs(side))
                text=string.format("%s，前方 %.1f 米%s",lateral,along,
                    (speed>3 or d<8) and "，减速准备停车" or "")
                interval=1
            end
            r.final=d<=35
            say(r,label..text,interval)
            r.nextText=now+interval
        end
        marshal(r,p,along,side,d,speed,now)
        return true
    end

    local function sample(id,u,fields,now)
        if not u or not u:isExist() or u:getLife()<=0 or not u:getPlayerName() then
            airborne[id]=nil
            return false
        end
        if u:inAir() then
            airborne[id]=true
            return false
        end
        local r=arrivals[id]
        if not r and not airborne[id] then return false end
        local p=u:getPoint()
        if not r then
            airborne[id]=nil
            local desc=u:getDesc()
            if desc.category~=Unit.Category.AIRPLANE then return false end
            for _,s in ipairs(fields) do
                if s.owner==BLUE and not s.closed and Airspace.onRunway(s,p) then
                    local span=desc.box and desc.box.max.z-desc.box.min.z or 24
                    local kind=u:getTypeName()
                    if kind:match("^F%-14") then span=19.55
                    elseif kind=="FA-18C_hornet" then span=12.31 end
                    r={key=id,site=s,expires=now+900,span=span}
                    arrivals[id]=r
                    break
                end
            end
        end
        if not r then return false end
        r.unit=u
        return guide(r,p,now)
    end

    function Parking.update(fields,flights,now)
        for id in pairs(airborne) do if not flights[id] then airborne[id]=nil end end
        for id,r in pairs(arrivals) do
            if not flights[id] then release(r) arrivals[id]=nil end
        end
        for id,f in pairs(flights) do
            local ok,keep=pcall(sample,id,f.plane,fields,now)
            if not ok then env.warning("[IronParking] "..tostring(keep)) end
            if (not ok or not keep) and arrivals[id] then
                release(arrivals[id])
                arrivals[id]=nil
            end
        end
    end
end
