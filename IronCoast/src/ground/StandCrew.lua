-- Visual only. DCS handles power, air and all other intercom requests.
local StandCrew = {}
do
    local profiles={
        ["F-14A-95-GR"]=true, ["F-14A-135-GR"]=true,
        ["F-14A-135-GR-Early"]=true, ["F-14B"]=true,
        ["FA-18C_hornet"]=false,
    }
    local records,serial={},0
    local function dist(a,b)
        return (a.x-b.x)^2+(a.z-b.z)^2
    end

    local function parked(u)
        if not u:isExist() or not u:getPlayerName() or u:getLife()<=0 or u:inAir() then return end
        local v=u:getVelocity()
        if v.x*v.x+v.z*v.z>0.1^2 then return end
        return u:getPoint()
    end

    local function stand(fields,p)
        for _,s in ipairs(fields) do
            if s.owner==BLUE and not s.closed and dist(p,s.base:getPoint())<5000^2 then
                local id=Airspace.nearestStand(s,p,6)
                if id and not s.shelters[id] and not Airspace.onRunway(s,p) then return s,id end
            end
        end
    end

    local function empty(p,radius,category,ignore)
        local free=true
        world.searchObjects(category,{id=world.VolumeType.SPHERE,params={point=p,radius=radius}},
            function(o)
                if not ignore or o:getID()~=ignore then free=false return false end
                return true
            end)
        return free
    end

    local function layout(r,sign)
        local p,axis=r.origin,r.unit:getPosition().x
        local heading=math.atan2(axis.z,axis.x)
        local c,s=math.cos(heading),math.sin(heading)
        local list={}
        local function place(forward,side,kind,shape,category)
            side=side*sign
            local x,z=p.x+c*forward-s*side,p.z+s*forward+c*side
            local q={x=x,y=land.getHeight({x=x,y=z}),z=z}
            local surface=land.getSurfaceType({x=x,y=z})
            if surface~=land.SurfaceType.LAND and surface~=land.SurfaceType.ROAD and
                surface~=land.SurfaceType.RUNWAY then return false end
            if dist(q,r.site.apron[r.id])>18^2 or Airspace.onRunway(r.site,q) then return false end
            for _,other in ipairs(r.site.stands) do
                if dist(other,r.site.apron[r.id])>1 and dist(q,other)<22^2 then return false end
            end
            if not empty(q,5,Object.Category.SCENERY) or not empty(q,6,Object.Category.STATIC) then
                return false
            end
            list[#list+1]={type=kind,shape_name=shape,category=category,x=x,y=z,
                heading=category=="Personnel" and math.atan2(p.z-z,p.x-x) or heading,
                dead=false,hidden=true}
            return true
        end
        local f,b=r.tomcat and 10 or 9,r.tomcat and 10 or 8
        if place(f,b,"us carrier tech","carrier_tech_USA","Personnel") and
           place(f+2,b-1,"us carrier tech","carrier_tech_USA","Personnel") and
           place(f-3,b+4,"AM32a-60_01","M92_AM32a-60_01","Fortifications") then
            return list
        end
    end

    local function clear(r)
        for i=#r.objects,1,-1 do
            local o=r.objects[i]
            if o:isExist() then o:destroy() end
            r.objects[i]=nil
        end
    end

    local function service(r,now)
        local p=parked(r.unit)
        if not p or dist(p,r.origin)>0.4^2 or r.site.closed or r.site.owner~=BLUE then return false end
        if now<r.ready then return true end
        if not empty(p,36,Object.Category.UNIT,r.unit:getID()) then return false end
        if #r.objects>0 then return true end
        local data=layout(r,-1) or layout(r,1)
        if not data then return false end
        for _,spec in ipairs(data) do
            serial=serial+1
            spec.name="Iron-Stand-"..serial
            r.objects[#r.objects+1]=assert(coalition.addStaticObject(country.id.USA,spec))
        end
        return true
    end

    local retry={}
    function StandCrew.update(fields,flights,now)
        local count=0
        for id,r in pairs(records) do
            local ok,keep=true,false
            if flights[id] then
                r.unit=flights[id].plane
                ok,keep=pcall(service,r,now)
            end
            if not ok then env.warning("[StandCrew] "..tostring(keep)) end
            if not ok or not keep then
                local removed,why=pcall(clear,r)
                if removed then
                    records[id],retry[id]=nil,now+30
                else
                    env.warning("[StandCrew] cleanup "..tostring(why))
                    count=count+1
                end
            else count=count+1 end
        end
        for id in pairs(retry) do
            if not flights[id] or now>=retry[id] then retry[id]=nil end
        end
        for id,flight in pairs(flights) do
            if count>=5 then break end
            local u=flight.plane
            if not records[id] and not retry[id] and u:isExist() then
                local tomcat=profiles[u:getTypeName()]
                if tomcat~=nil then
                    local p=parked(u)
                    if p then
                        local site,slot=stand(fields,p)
                        if site then
                            records[id]={site=site,id=slot,origin=p,unit=u,tomcat=tomcat,
                                ready=now+10,objects={}}
                            count=count+1
                        end
                    end
                end
            end
        end
    end
end
