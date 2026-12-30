-- Place defenders on dry ground clear of native runways and aircraft stands.
local SiteLayout = {}
do
    local occupied = {}
    function SiteLayout.prepare(site, spec)
        local base = site.base
        local center = base:getPoint()
        local strips = base:getRunways() or {}
        site.nativeStrips = strips
        local _, strip = next(strips)
        local axis = strip and -strip.course or 0
        site.stands = {}
        for _, slot in pairs(base:getParking(false) or {}) do
            if slot.vTerminalPos then site.stands[#site.stands+1] = slot.vTerminalPos end
        end
        local function clear(x,z)
            if land.getSurfaceType({x=x,y=z}) ~= land.SurfaceType.LAND then return false end
            for _, r in pairs(strips) do
                local dx,dz = x-r.position.x,z-r.position.z
                local c,s = math.cos(r.course),-math.sin(r.course)
                if math.abs(dx*c+dz*s)<r.length/2+160 and math.abs(dz*c-dx*s)<r.width/2+130 then return false end
            end
            for _, p in ipairs(site.stands) do
                if (p.x-x)^2+(p.z-z)^2 < 110^2 then return false end
            end
            for _, p in ipairs(occupied) do
                if (p[1]-x)^2+(p[2]-z)^2 < 95^2 then return false end
            end
            local h = land.getHeight({x=x,y=z})
            for _, a in ipairs({0,math.pi/2,math.pi,3*math.pi/2}) do
                local p = {x=x+25*math.cos(a),y=z+25*math.sin(a)}
                if land.getSurfaceType(p)~=land.SurfaceType.LAND or math.abs(land.getHeight(p)-h)>2 then return false end
            end
            local free = true
            world.searchObjects(Object.Category.SCENERY,
                {id=world.VolumeType.SPHERE,params={point={x=x,y=h,z=z},radius=42}},
                function() free=false return false end)
            return free
        end
        local function position(i)
            for j=0,959 do
                local a = axis + i*2.4 + (j%32)*math.pi/16
                local d = 520+math.floor(j/32)*125
                local x,z = center.x+d*math.cos(a), center.z+d*math.sin(a)
                if clear(x,z) then
                    local p = {x,z}
                    occupied[#occupied+1] = p
                    return p
                end
            end
            error("No clear defender position at "..site.name.." #"..i)
        end
        spec.aa, site.positions = {}, {}
        for i=1,3 do spec.aa[i]=position(i) end
        if spec.owner=="RED" then
            for i=2,8 do site.positions[i]=position(2+i) end
            -- Keep the new garrison clear of the previous owner's wrecks.
            site.replacements = {aa={}}
            for i=1,3 do site.replacements.aa[i]=position(10+i) end
        end
    end
end
