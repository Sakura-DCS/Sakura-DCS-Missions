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

    local function payload(blue)
        local p = {}
        local function equip(a, b, clsid)
            p[a], p[b] = {CLSID=clsid}, {CLSID=clsid}
        end
        if blue then
            equip(3, 9, "{6CEB49FC-DED8-4DED-B053-E1F033FF72D3}")
            equip(4, 7, "{8D399DDA-FF81-4F14-904D-099B34FE7918}")
            return {fuel=6103, gun=100, chaff=120, flare=60, pylons=p}
        end
        equip(2, 9, "{FBC29BFE-3D24-4C64-B81D-941239D12249}")
        equip(4, 7, "{E8069896-8435-4B90-95C0-01A03AE6E400}")
        return {fuel=7800, gun=100, chaff=96, flare=96, pylons=p}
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
        local name = "Coast-CAP-" .. id .. "-" .. serial
        local r = profile(site)
        local alt = r.alt
        local point = {x=center.x, y=center.z}
        local x, y = r.start.x, r.start.y
        local units = {}
        for i=1,capacity do
            local call = blue and callFor(id,i) or 500 + 2*id + i
            units[i] = {
                type=blue and "F-15C" or "Su-27", name=name .. "-" .. i, callsign=call,
                skill="High", onboard_num=tostring(600 + 2*id + i), payload=payload(blue),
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
            site.patrol=f
        end
    end

    -- Detection belongs to the individual AI units. Do not supply the controller
    -- with undiscovered units or substitute a scan of the world for its sensors.
    local function contacts(u, c, owner)
        local ctrl = u.getController and u:getController()
        if not ctrl or not ctrl.getDetectedTargets then return 0 end
        local level = 0
        for _, d in ipairs(ctrl:getDetectedTargets() or {}) do
            local o = d.object
            if o and o:isExist() and o.getDesc and o.getCoalition and o.inAir and o:inAir()
               and o:getCoalition() == 3-owner then
                local category = o:getDesc().category
                if (category == 0 or category == 1) and (d.visible or d.distance)
                   and distance2(o:getPoint(),c) <= zoneRadius^2 then
                    if d.type then return 2 end
                    level = 1
                end
            end
        end
        return level
    end

    local function spent(u)
        -- Both preset loads carry only air-to-air missiles and a gun.
        local ammo = u.getAmmo and u:getAmmo()
        if not ammo then return false end
        for _, store in ipairs(ammo) do
            if (store.count or 0) > 0 and store.desc and store.desc.category == 1 then return false end
        end
        return true
    end

    function Patrol.init(sites)
        for _,s in ipairs(sites) do fields[s.id]=s end
    end
    function Patrol.count(site)
        local f=site.patrol
        return f and not f.landed and f.owner==site.owner and (f.count or f.size) or 0
    end
    function Patrol.status(site)
        local f=site.patrol
        if not f then
            if site.closed or site.halt then return "停飞" end
            return (site.nextLaunch or 0)>timer.getTime() and "地勤整备" or "待命"
        end
        local phase = f.phase
        if f.airborne and not f.reason and not f.landed then
            if f.recalled then phase="脱离归队"
            elseif f.contact==2 then phase="拦截"
            elseif f.contact==1 then phase="识别"
            elseif not f.joined then phase="分批离地" end
        end
        return string.format("%s %s  空中%d/%d  最低油量%d%%",f.call,phase,f.airCount,
            f.count or f.size,math.floor((f.fuel or 1)*100))
    end
    function Patrol.update(site,now)
        local f=site.patrol
        if not f then
            local n=math.min(2,(site.capacity or 0)-(site.players or 0))
            if n>0 and not site.halt and now>=(site.nextLaunch or 0) and AirOps.available(site,site.owner) then
                site.nextLaunch=now+20
                local ok,err=pcall(launch,site,n,now)
                if not ok then env.warning("[IronAir] CAP "..tostring(err)) end
            end
            return Patrol.count(site)
        end
        if not AirOps.poll(f,now) then
            site.nextLaunch=now+AirOps.turnaround(f)
            site.patrol=nil
            return 0
        end
        if not f.airborne or f.reason or f.landed then return Patrol.count(site) end
        local center=site.base:getPoint()
        local far=distance2(center,f.pos)
        local reason
        if f.owner~=site.owner then reason="易主"
        elseif f.health<0.75 then reason="受损"
        elseif f.fuel<AirOps.reserve(f) then reason="返航油量"
        elseif now-f.takeoff>3600 then reason="换班" end
        if now>=f.nextScan then
            f.nextScan,f.contact=now+scanPeriod,0
            for _,u in ipairs(AirOps.members(f)) do
                if u:isExist() and u:inAir() then
                    if spent(u) then reason=reason or "弹尽" end
                    local ok,level=pcall(contacts,u,center,f.owner)
                    if ok then f.contact=math.max(f.contact,level) end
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
