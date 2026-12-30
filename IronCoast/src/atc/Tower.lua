-- Optional group radio queries. DCS ATC still issues taxi and runway clearances.
local Tower = {}
do
    local BLUE=coalition.side.BLUE
    local menus,players,sites={},{},{}
    local function playerGroup(u)
        if not u or not u:isExist() or u:getLife()<=0 or not u:getPlayerName()
            or u:getCoalition()~=BLUE then return end
        local g=u:getGroup()
        if g then return g:getID() end
    end
    local function height(m)
        return string.format("%.0f m / %.0f ft",m,m/0.3048)
    end
    local function bearing(origin)
        -- Caucasus grid north differs from true north. Measure the local meridian.
        local north,label=0,"网格方位"
        if coord and coord.LOtoLL and coord.LLtoLO then
            local lat,lon=coord.LOtoLL(origin)
            local p=coord.LLtoLO(lat+0.01,lon,origin.y)
            north,label=math.atan2(p.z-origin.z,p.x-origin.x),"真方位"
        end
        return function(p,d)
            if d<50 then return "本位" end
            local a=math.atan2(p.z-origin.z,p.x-origin.x)-north
            return string.format("%s %03d°  %.1f km / %.1f NM",label,
                math.floor(math.deg(a)+0.5)%360,d/1000,d/1852)
        end
    end
    local function nearest(u)
        local p=u:getPoint()
        local flight=players[u:getID()]
        local origin=flight and flight.site
        if origin and not u:inAir() and not origin.closed and origin.owner==BLUE and origin.base:getCoalition()==BLUE then
            local d=AirOps.distance(p,origin.base:getPoint())
            if d<=3000 then return origin,origin,d end
        end
        local closest,open,near,dist=nil,nil,math.huge,math.huge
        for _,s in ipairs(sites) do
            if s.owner==BLUE and s.base:getCoalition()==BLUE then
                local d=AirOps.distance(p,s.base:getPoint())
                if d<near then closest,near=s,d end
                if not s.closed and d<dist then open,dist=s,d end
            end
        end
        return closest,open,dist
    end
    local function airfield(u)
        local p=u:getPoint()
        local closest,open,dist=nearest(u)
        local rows={}
        if closest and closest.closed then
            rows[1]=closest.label.." 跑道关闭，请勿起降。"
        end
        if not open then
            rows[#rows+1]="暂无开放的蓝方机场。"
            return table.concat(rows,"\n")
        end
        local a=AirfieldData[open.id]
        local info=closest==open and "最近机场" or "最近开放备降场"
        rows[#rows+1]=info.."  "..open.label.." "..a.icao.."  "..bearing(p)(open.base:getPoint(),dist)
        local runway=a.rwy..((a.rwy2 and a.rwy2~="") and "、"..a.rwy2 or "")
        rows[#rows+1]=string.format("跑道 %s  场高 %s  塔台 %s / %s MHz AM",runway,height(a.elev_m),a.vhf,a.uhf)
        rows[#rows+1]=Airspace.traffic(open,timer.getTime())
        if AirTasking and AirTasking.fleet then rows[#rows+1]=AirTasking.fleet.report(open) end
        rows[#rows+1]="以上仅供参考。滑行、起飞和着陆许可请调频联系 DCS 塔台。"
        return table.concat(rows,"\n")
    end
    local function announce(u)
        local closest,s,d=nearest(u)
        local air,now=u:inAir(),timer.getTime()
        if not s or s~=closest or d>(air and 35000 or 3000) then
            return "请在开放友场地面或距目的地 35 km 内报告。"..airfield(u)
        end
        local a=AirfieldData[s.id]
        local req=s.request
        if req and now<req.untilTime then
            return s.label.."已有玩家报告，剩余 "..math.ceil(req.untilTime-now).." 秒。请联系塔台确认间隔。"
        end
        local busy=Airspace.busy(s,now)
        local kind=air and "进场" or "离场"
        local delay=air and 240 or 180
        s.request={id=u:getID(),air=air,kind=kind,untilTime=now+delay}
        return string.format("%s已登记%s，暂停新 AI 出动最多 %d 秒。%s\n请调 %s / %s MHz AM 向塔台申请许可。",
            s.label,kind,delay,busy and ("注意 "..busy.."。") or "",a.vhf,a.uhf)
    end
    -- Estimate closest horizontal approach over the next minute at current
    -- velocities. Only flag a convergence if vertical spacing is also small.
    local function convergence(p,v,q,w)
        local x,z=q.x-p.x,q.z-p.z
        local dx,dz=w.x-v.x,w.z-v.z
        local speed2=dx*dx+dz*dz
        if speed2<1 then return false end
        local t=-(x*dx+z*dz)/speed2
        return t>0 and t<=60 and (x+t*dx)^2+(z+t*dz)^2<3000^2 and math.abs(q.y-p.y+t*(w.y-v.y))<300
    end
    local function traffic(u)
        local p,v=u:getPoint(),u:getVelocity()
        local direction,tracks,seen=bearing(p),{},{[u:getID()]=true}
        local function add(other)
            if not other:isExist() or other:getLife()<=0 or other:getCoalition()~=BLUE or not other:inAir() then return end
            local id=other:getID()
            if seen[id] then return end
            seen[id]=true
            local q=other:getPoint()
            local d=AirOps.distance(p,q)
            if d>40000 then return end
            tracks[#tracks+1]={kind=other:getTypeName(),p=q,d=d,
                alert=convergence(p,v,q,other:getVelocity())}
        end
        for _,other in ipairs(coalition.getPlayers(BLUE) or {}) do
            local f=other:isExist() and players[other:getID()]
            if f and not f.denied then add(other) end
        end
        for f in AirTasking.active() do
            if f.owner==BLUE then
                for _,other in ipairs(AirOps.members(f)) do add(other) end
            end
        end
        table.sort(tracks,function(a,b)
            if a.alert~=b.alert then return a.alert end
            return a.d<b.d
        end)
        local rows={string.format("40 km 内空中友机 %d 架  |  海拔高度，优先提示预计 60 秒内接近的友机",#tracks)}
        for i=1,math.min(4,#tracks) do
            local t=tracks[i]
            rows[#rows+1]=(t.alert and "注意间隔  " or "")..t.kind.."  "..direction(t.p,t.d).."  "..height(t.p.y)
        end
        return table.concat(rows,"\n")
    end
    local function sectors(u)
        local p=u:getPoint()
        local direction=bearing(p)
        local rows={"己方防空巡逻 · 方位与距离指向计划航线中心"}
        for _,s in ipairs(sites) do
            local f=s.patrol
            if s.owner==BLUE and f and f.owner==BLUE and not f.reason and not f.landed then
                local o=f.orbit.params
                local course=math.deg(math.atan2(o.point2.y-o.point.y,o.point2.x-o.point.x))%360
                rows[#rows+1]=string.format("%s %s  %s  %s",s.label,f.call,f.phase,
                    direction(f.center,AirOps.distance(p,f.center)))
                rows[#rows+1]=string.format("网格轴向 %03d°/%03d°  长边 %.0f km  海拔 %s",
                    math.floor(course+0.5)%360,math.floor(course+180.5)%360,Sectors.halfLeg/500,height(o.altitude))
            end
        end
        if #rows==1 then rows[2]="暂无己方防空巡逻架次。" end
        return table.concat(rows,"\n")
    end
    local commands={
        {"最近机场与进离场",airfield},
        {"报告准备滑行或进场",announce},
        {"附近友机与接近提示",traffic},
        {"防空巡逻航线与高度",sectors},
        {"预警机值班与频率",function() return Awacs.report(BLUE) end},
        {"加油区与值班机",function() return Awacs.tankers(BLUE) end},
        {"Carrier Status",function() return Carrier.report(BLUE) end},
        {"Request Carrier Recovery",function() return Carrier.request(BLUE) end},
    }
    local function query(request)
        local menu=request.menu
        local f=players[menu.id]
        if not menu.ready or menus[menu.group]~=menu or not f or f.denied or playerGroup(f.plane)~=menu.group then return end
        local ok,msg=pcall(request.report,f.plane)
        if not ok then
            env.warning("[IronAir] radio query "..tostring(msg))
            msg="管制信息暂不可用，请联系 DCS 塔台。"
        end
        trigger.action.outTextForGroup(menu.group,msg,18,false)
    end
    local function sync(m)
        local now=timer.getTime()
        for _,s in ipairs(sites) do
            local r=s.request
            if r then
                local f=players[r.id]
                if now>=r.untilTime or s.closed or s.owner~=BLUE or not f or f.denied
                    or not playerGroup(f.plane) or f.plane:inAir()~=r.air
                    or AirOps.distance(f.plane:getPoint(),s.base:getPoint())>(r.air and 40000 or 4000) then
                    s.request=nil
                end
            end
        end
        -- F10 commands operate on groups. Use one stable reference per group
        -- and never send a group message to a rejected slot.
        local current,blocked={},{}
        for id,f in pairs(players) do
            local g=playerGroup(f.plane)
            if g then
                if f.denied then blocked[g]=true
                elseif not current[g] or id<current[g] then current[g]=id end
            end
        end
        for g,menu in pairs(menus) do
            if current[g]~=menu.id or blocked[g] or not menu.ready then
                menus[g]=nil
                m.removeItemForGroup(g,menu.path)
            end
        end
        for g,id in pairs(current) do
            if not menus[g] and not blocked[g] then
                local path=m.addSubMenuForGroup(g,"机场与空中管制",nil)
                if path then
                    local menu={group=g,id=id,path=path}
                    menus[g]=menu
                    for _,c in ipairs(commands) do m.addCommandForGroup(g,c[1],path,query,{menu=menu,report=c[2]}) end
                    menu.ready=true
                end
            end
        end
    end
    local retry=0
    function Tower.update(launches,fields,now)
        players,sites=launches,fields
        local m=missionCommands
        if not (m and m.addSubMenuForGroup and m.addCommandForGroup and m.removeItemForGroup
            and trigger and trigger.action and trigger.action.outTextForGroup) or now<retry then return end
        -- A disappearing dynamic group must not interrupt the campaign tick.
        local ok,why=pcall(sync,m)
        if not ok then
            retry=now+30
            env.warning("[IronAir] radio menu "..tostring(why))
        end
    end
end
