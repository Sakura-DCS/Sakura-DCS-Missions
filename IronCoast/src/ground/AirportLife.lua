-- A small blue perimeter post. Never register these groups as defenders.
local AirportLife = {}
do
    local active, retry, serial, nextCheck = {}, {}, 0, 0
    local function distance(p,q)
        return (p.x-q.x)^2+(p.z-q.z)^2
    end

    -- Project the entire airport onto the outward normal. The post and
    -- both parallel tracks lie beyond every stand and runway corner.
    local function candidate(site,index)
        local _,strip=next(site.nativeStrips)
        if not strip then return end
        local a=math.pi/2-strip.course+(index%2)*math.pi+math.floor(index/2)*math.pi/8
        local c,s=math.cos(a),math.sin(a)
        local edge,anchor=-math.huge
        for _,p in ipairs(site.stands) do
            local d=p.x*c+p.z*s
            if d>edge then edge,anchor=d,p end
        end
        if not anchor then return end
        for _,r in pairs(site.nativeStrips) do
            local extent=r.length/2*math.abs(math.cos(a+r.course))+
                         r.width/2*math.abs(math.sin(a+r.course))
            if r.position.x*c+r.position.z*s+extent>edge-120 then return end
        end
        return {x=anchor.x+165*c,z=anchor.z+165*s,c=c,s=s}
    end

    local function offset(p,across,along)
        return {x=p.x+p.c*across-p.s*along,z=p.z+p.s*across+p.c*along}
    end

    local function clear(p,fields)
        for _,site in ipairs(fields) do
            if distance(p,site.base:getPoint())<6000^2 then
                for _,q in ipairs(site.stands) do
                    if distance(p,q)<160^2 then return false end
                end
                for _,r in pairs(site.nativeStrips) do
                    local dx,dz=p.x-r.position.x,p.z-r.position.z
                    local c,s=math.cos(r.course),-math.sin(r.course)
                    if math.abs(dx*c+dz*s)<r.length/2+400 and
                       math.abs(dz*c-dx*s)<r.width/2+260 then return false end
                end
            end
        end
        local h=land.getHeight({x=p.x,y=p.z})
        for i=-20,20,5 do
            for j=-40,40,5 do
                local q=offset(p,i,j)
                local v={x=q.x,y=q.z}
                if land.getSurfaceType(v)~=land.SurfaceType.LAND or
                   math.abs(land.getHeight(v)-h)>1.5 then return false end
            end
        end
        local free=true
        local volume={id=world.VolumeType.SPHERE,params={point={x=p.x,y=h,z=p.z},radius=80}}
        for _,category in ipairs({Object.Category.SCENERY,Object.Category.STATIC,Object.Category.UNIT}) do
            world.searchObjects(category,volume,function() free=false return false end)
            if not free then return false end
        end
        return true
    end

    local function waypoint(p,speed)
        return {x=p.x,y=p.z,type="Turning Point",action="Off Road",speed=speed,
            speed_locked=true,ETA_locked=false,task={id="ComboTask",params={tasks={}}}}
    end

    local function spawn(post,kind,lane,speed)
        serial=serial+1
        local name="Iron-Life-"..serial
        local start=offset(post.p,lane,speed and -30 or 0)
        local units={{name=name.."-1",type=kind,x=start.x,y=start.z,skill="Average",
            heading=math.atan2(post.p.c,-post.p.s),playerCanDrive=false}}
        if not speed then
            local q=offset(post.p,lane,6)
            units[2]={name=name.."-2",type=kind,x=q.x,y=q.z,skill="Average",
                heading=units[1].heading,playerCanDrive=false}
        end
        local group=assert(coalition.addGroup(country.id.USA,Group.Category.GROUND,{
            name=name,task="Ground Nothing",start_time=0,hidden=true,hiddenOnMFD=true,
            visible=false,x=start.x,y=start.z,units=units,tasks={},route={}}))
        post[#post+1]={group=group,speed=speed,start=start,goal=offset(post.p,lane,30)}
    end

    local function maintain(post)
        for _,v in ipairs(post) do
            if not v.group:isExist() then return false end
            local ctrl=v.group:getController()
            if not v.ready then
                ctrl:setOption(0,4) -- hold fire
                ctrl:setOption(8,0) -- no dispersal
                ctrl:setCommand({id="SetInvisible",params={value=true}})
                v.ready=true
            end
            local units=v.group:getUnits()
            if not units[1] then return false end
            for _,u in ipairs(units) do
                if distance(u:getPoint(),post.p)>40^2 then return false end
            end
            if v.speed then
                local here=units[1]:getPoint()
                if distance(here,v.goal)<5^2 then
                    v.start,v.goal=v.goal,v.start
                    v.moving=false
                end
                if not v.moving then
                    ctrl:setTask({id="Mission",params={route={points={
                        waypoint(here,v.speed),waypoint(v.goal,v.speed)}}}})
                    v.moving=true
                end
            end
        end
        return true
    end

    local function remove(site,post,now)
        for _,v in ipairs(post) do
            if v.group:isExist() then v.group:destroy() end
        end
        active[site],retry[site]=nil,now+60
    end

    local function update(fields,points,now)
        if now<nextCheck then return end
        nextCheck=now+5
        local count,best,nearest=0,nil,4000^2
        for _,site in ipairs(fields) do
            local post=active[site]
            local d,approaching=math.huge,false
            if site.owner==BLUE and not site.closed then
                local center=site.base:getPoint()
                for _,q in ipairs(points) do
                    d=math.min(d,distance(q,center)+(q.y-center.y)^2)
                    if post and distance(q,post.p)<150^2 then approaching=true end
                end
            end
            if post then
                local ok,live=true,false
                if d<6000^2 and not approaching then ok,live=pcall(maintain,post) end
                if not ok then env.warning("[IronLife] "..tostring(live)) end
                if live and ok then count=count+1 else remove(site,post,now) end
            elseif d<nearest and now>=(retry[site] or 0) then
                best,nearest=site,d
            end
        end
        if not best or count>=3 then return end
        -- One candidate per tick, including failed terrain probes.
        local index=best.lifeIndex or 0
        best.lifeIndex=(index+1)%16
        retry[best]=now+(index==15 and 300 or 10)
        local p=candidate(best,index)
        if not p then return end
        for _,q in ipairs(points) do
            if distance(q,p)<150^2 then return end
        end
        if not clear(p,fields) then return end
        local post={p=p}
        active[best]=post
        local ok,why=pcall(function()
            spawn(post,"Soldier M4",-10)
            spawn(post,"Soldier M4",0,1.3)
            spawn(post,"M 818",10,3)
        end)
        if not ok then
            remove(best,post,now)
            env.warning("[IronLife] "..tostring(why))
        end
    end

    function AirportLife.update(fields,points,now)
        local ok,why=pcall(update,fields,points,now)
        if not ok then env.warning("[IronLife] "..tostring(why)) end
    end
end
