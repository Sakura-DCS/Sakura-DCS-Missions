-- Runtime DCS adapter. All distances are metres in the terrain x/z plane.
-- Airfield direction is an estimate. Only DCS knows its actual runway clearance.
local Airspace = {}
do
    function Airspace.floorMSL(x,z,clearance)
        local top=0
        for dx=-3000,3000,1500 do
            for dz=-3000,3000,1500 do
                top=math.max(top,land.getHeight({x=x+dx,y=z+dz}))
            end
        end
        return math.ceil((top+clearance)/100)*100
    end

    -- Sample the full leg, including the shoulders, not just the turn points.
    function Airspace.legFloor(a,b,clearance)
        local dx,dz=b.x-a.x,b.y-a.y
        local steps=math.max(1,math.ceil(math.sqrt(dx*dx+dz*dz)/5000))
        local top=0
        for i=0,steps do
            top=math.max(top,Airspace.floorMSL(a.x+dx*i/steps,a.y+dz*i/steps,clearance))
        end
        return top
    end

    -- Native airplane stands, including small shelters. Runway starts
    -- (16) and helicopter-only pads (40) cannot hold a parked fixed wing.
    function Airspace.fixedWing(kind)
        return kind==68 or kind==72 or kind==100 or kind==104
    end
    function Airspace.init(site)
        site.strips,site.apron,site.clearAt,site.departures={},{},0,{}
        site.reserved,site.shelters,site.nativeCapacity={},{},0
        for _,r in pairs(site.base:getRunways() or {}) do
            if r.position and r.course and (r.length or 0)>0 then
                site.strips[#site.strips+1]={p=r.position,dx=math.cos(r.course),dz=-math.sin(r.course),
                    length=r.length,width=r.width or 45}
            end
        end
        if not site.strips[1] then
            local field=AirfieldData[site.id]
            local hdg=math.rad(10*tonumber(field.rwy:sub(1,2)))
            site.strips[1]={p=site.base:getPoint(),dx=math.cos(hdg),dz=math.sin(hdg),length=field.length_m,width=45}
        end
        for _,slot in pairs(site.base:getParking(false) or {}) do
            local id=slot.Term_Index
            if id and slot.vTerminalPos and not site.apron[id] and
                Airspace.fixedWing(slot.Term_Type) then
                site.apron[id]=slot.vTerminalPos
                site.nativeCapacity=site.nativeCapacity+1
                if slot.Term_Type==68 then
                    site.shelters[id]={id=id,pos=slot.vTerminalPos,hp=250}
                end
            end
        end
        site.capacity=site.nativeCapacity
    end

    function Airspace.nearestStand(s,p,radius)
        local nearest,best=nil,radius^2
        for id,stand in pairs(s.apron) do
            local d=(p.x-stand.x)^2+(p.z-stand.z)^2
            if d<best or (d==best and (not nearest or id<nearest)) then nearest,best=id,d end
        end
        return nearest
    end
    function Airspace.parked(s,p)
        return Airspace.nearestStand(s,p,20)~=nil
    end

    local function runway(site)
        local best=site.strips[1]
        for _,r in ipairs(site.strips) do
            if r.length>best.length then best=r end
        end
        local p=best.p
        local wind=atmosphere.getWind({x=p.x,y=p.y+10,z=p.z})
        local sign=(wind.x*best.dx+wind.z*best.dz)>0 and -1 or 1
        return p,sign*best.dx,sign*best.dz
    end

    local function project(r,p)
        local x,z=p.x-r.p.x,p.z-r.p.z
        return x*r.dx+z*r.dz,math.abs(z*r.dx-x*r.dz)
    end
    local function inside(r,along,across)
        return math.abs(along)<r.length/2+100 and across<r.width/2+20
    end
    function Airspace.onRunway(s,p)
        for _,r in ipairs(s.strips) do
            if inside(r,project(r,p)) then return true end
        end
        return false
    end

    -- Protect a player on either end of any strip, plus an inbound aircraft
    -- closing on its extended centreline. Parked players do not close the field.
    function Airspace.playerTraffic(s)
        if s.owner~=coalition.side.BLUE or not coalition.getPlayers then return end
        for _,u in pairs(coalition.getPlayers(s.owner) or {}) do
            if u:isExist() and u:getLife()>0 then
                local p,v=u:getPoint(),u:getVelocity()
                for _,r in ipairs(s.strips) do
                    local along,across=project(r,p)
                    if not u:inAir() then
                        if inside(r,along,across) then return "玩家占用跑道" end
                        if v.x^2+v.z^2>4 and math.abs(along)<r.length/2+800 and across<650 then
                            return "玩家滑行"
                        end
                    elseif p.y-r.p.y<900 and math.abs(along)<12000 and across<1500 and
                        v.y<2 and along*(v.x*r.dx+v.z*r.dz)<0 then return "玩家进近" end
                end
            end
        end
    end

    -- Distances, wake categories and applicable pairs from the Rust planner.
    local rules=Sectors.separation
    local function heavy(f)
        return f and (rules.cwt[f.kind] or (f.big and "D"))
    end

    -- Native ATC owns takeoff roll. Sample the first sustained direction of
    -- fast runway motion, never time a clearance from engine start or taxi.
    function Airspace.roll(s,f,m,p,now,v)
        local prev=m.runwaySample
        if not v and prev and now>prev.t then
            v={x=(p.x-prev.p.x)/(now-prev.t),z=(p.z-prev.p.z)/(now-prev.t)}
        end
        m.runwaySample=nil
        for _,r in ipairs(s.strips) do
            local along,across=project(r,p)
            if math.abs(along)<=r.length/2 and across<=r.width/2 then
                m.runwaySample={p=p,t=now,r=r}
                local speed=v and (v.x*r.dx+v.z*r.dz) or 0
                if math.abs(speed)>=18 and math.abs(v.z*r.dx-v.x*r.dz)<math.abs(speed)*0.2 then
                    local sign=speed<0 and -1 or 1
                    if not m.roll or m.roll.r~=r or m.roll.sign~=sign or not prev or now-prev.t>15 then
                        m.roll={r=r,sign=sign,t=now}
                        if prev and prev.r==r and now-prev.t<=15 then
                            -- DCS does not publish the next taxi entry. Infer
                            -- intermediate starts only from observed lineups.
                            local offset=r.length/2+sign*project(r,prev.p)
                            r.intersection=r.intersection or {}
                            r.intersection[sign]=offset>300
                        end
                    end
                    return
                end
            end
        end
        m.roll=nil
    end

    function Airspace.liftoff(s,f,m,u,now)
        local roll=m.roll
        if not m.runwaySample or now-m.runwaySample.t>15 then roll=nil end
        local r=roll and roll.r
        if not r then
            -- A tick may miss the entire roll. Pick the nearest runway
            -- segment and start the wake clock conservatively at liftoff.
            local nearest=math.huge
            local p=u:getPoint()
            for _,strip in ipairs(s.strips) do
                local along,across=project(strip,p)
                local d=math.max(0,math.abs(along)-strip.length/2)^2+across^2
                if d<nearest then r,nearest=strip,d end
            end
        end
        local v=u:getVelocity()
        local speed=v.x*r.dx+v.z*r.dz
        local sign=roll and roll.sign or (math.abs(speed)>=18 and (speed<0 and -1 or 1))
        s.departures[#s.departures+1]={unit=u,r=r,sign=sign,roll=roll and roll.t or now,
            lift=now,wake=heavy(f)}
    end

    -- JO 7110.65 3-9-6. All mission jets are runway separation category III.
    -- Use the takeoff threshold as the follower position for full-length
    -- starts. If uncertain or using an intersection, require the runway end.
    local function clearOfStrip(s,d,intersection)
        local u,r=d.unit,d.r
        if not u:isExist() or u:getLife()<=0 then return true end
        local p=u:getPoint()
        if not u:inAir() then return not Airspace.onRunway(s,p) end
        local along,across=project(r,p)
        if (d.sign and d.sign*along or math.abs(along))>=r.length/2
            or math.abs(along)>=r.length/2+rules.runway or across>=rules.runway then return true end
        return d.sign and not intersection and r.length/2+d.sign*along>=rules.runway
    end

    local function separation(s,now,arrival,departing)
        local blocked,untilTime=false,now
        for i=#s.departures,1,-1 do
            local d=s.departures[i]
            local intermediate=d.r.intersection and d.r.intersection[d.sign]
            if not d.clear then d.clear=clearOfStrip(s,d,intermediate) end
            if not d.clear then blocked=true end
            -- JO 7110.65 3-9-6(f) and 3-9-7(a). The longer interval
            -- applies to an intersection FOLLOWER, measured from liftoff.
            local wake=rules.wake[d.wake]
            local pair=wake and wake[heavy(departing) or "T"]
            if not arrival and pair then
                untilTime=math.max(untilTime,intermediate and d.lift+pair.intersection or d.roll+pair.full)
            end
            if d.clear and (not wake or now>=d.lift+wake.T.intersection) then table.remove(s.departures,i) end
        end
        if blocked then return "前机离场间距不足" end
        if now<untilTime then return "尾流间隔剩余 "..math.ceil(untilTime-now).." 秒" end
    end

    function Airspace.busy(s,now,self,departing)
        if s.closed then return "封场" end
        for f in AirTasking.active() do
            if f~=self and f~=departing then
                if f.base==s and not f.staged and not f.departed then return "离场 "..(f.call or f.name) end
                if f.approach==s then return "回收 "..(f.call or f.name) end
                if f.holding==s and f.dest==s and (not self or f.queueNo<self.queueNo) then return "进场等待" end
            end
        end
        if now<s.clearAt then return "间隔剩余 "..math.ceil(s.clearAt-now).." 秒" end
        local delay=separation(s,now,self,departing)
        if delay then return delay end
        -- An announced player movement delays new AI launches only.
        -- Existing flights still recover under native ATC.
        if not self and s.request and now<s.request.untilTime then
            return "玩家"..s.request.kind.."协调剩余 "..math.ceil(s.request.untilTime-now).." 秒"
        end
        return Airspace.playerTraffic(s)
    end

    local function fix(p,dx,dz,along,right,above,margin)
        local x,z=p.x+dx*along-dz*right,p.z+dz*along+dx*right
        return {x=x,y=z,alt=math.max(p.y+above,Airspace.floorMSL(x,z,margin))}
    end
    function Airspace.gates(s)
        local p,dx,dz=runway(s)
        local climb=fix(p,dx,dz,8000,0,750,450)
        local exit=fix(p,dx,dz,18000,6000,1800,850)
        local intercept=fix(p,dx,dz,-18000,0,1000,600)
        local initial=fix(p,dx,dz,-32000,-7000,2000,900)
        initial.alt=math.max(initial.alt,intercept.alt,Airspace.legFloor(initial,intercept,600))
        exit.alt=math.max(exit.alt,climb.alt,Airspace.legFloor(climb,exit,450))
        return climb,exit,initial,intercept,math.deg(math.atan2(dz,dx))%360
    end

    function Airspace.traffic(s,now)
        local a,b,c,d,heading=Airspace.gates(s)
        return string.format("%s · 预计跑道轴向 %03d°（地图网格）\n离场 8/18 km 约 %d/%d m，进场 32/18 km 约 %d/%d m（海拔）",
            Airspace.busy(s,now) or "暂无已知冲突",math.floor(heading+0.5)%360,a.alt,b.alt,c.alt,d.alt)
    end

    function Airspace.hold(s,f)
        local p,dx,dz=runway(s)
        local level=0
        local used={}
        for other in AirTasking.active() do
            if other~=f and other.holding==s then used[other.holdLevel]=true end
        end
        while used[level] do level=level+1 end
        f.holdLevel=level
        local a=fix(p,dx,dz,-36000,-24000,0,1000)
        local b=fix(p,dx,dz,-12000,-24000,0,1000)
        local alt=math.max(3100,Airspace.legFloor(a,b,1000))+610*level
        return {id="Orbit",enabled=true,auto=false,number=1,params={pattern="Race-Track",
            point={x=a.x,y=a.y},point2={x=b.x,y=b.y},altitude=alt,speed=155}}
    end
end
