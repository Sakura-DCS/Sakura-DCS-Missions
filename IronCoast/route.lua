-- Build-time only. Rotate each offshore circuit.
local outline={{-14000,-6000},{14000,-6000},{16000,-4000},{16000,4000},
               {14000,6000},{-14000,6000},{-16000,4000},{-16000,-4000}}
local function distance(a,b)
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)
end
local function place(obj,x,y) obj.x,obj.y=x,y end
local function times(points,speed)
    for i=2,#points do
        points[i].ETA=points[i-1].ETA+distance(points[i],points[i-1])/speed
    end
end
return function(nation, direction)
    local group=nation.ship.group[1]
    local ship=group.units[1]
    local a=math.rad(direction+180)
    local u,v=math.cos(a),math.sin(a)
    local cx=ship.x+(ship.unitId==501 and 12000 or -12000)
    local cy=ship.y-19000
    local loop={}
    for i,offset in ipairs(outline) do
        local x,y=unpack(offset)
        loop[i]={x=math.floor(cx+x*u-y*v+0.5), y=math.floor(cy+x*v+y*u+0.5)}
    end
    local best,start=math.huge
    for i,p in ipairs(loop) do
        local q=loop[i%#loop+1]
        local d=distance(p,ship)
        local alignment=((p.x-ship.x)*(q.x-p.x)+(p.y-ship.y)*(q.y-p.y))/(d*distance(p,q))
        local cost=d+40000*(1-alignment)
        if cost<best then best,start=cost,i end
    end
    local route=group.route.points
    for i=2,#route do
        local p=loop[(start+i-3)%#loop+1]
        place(route[i],p.x,p.y)
    end
    times(route,12.5)
    ship.heading=math.atan2(route[2].y-ship.y,route[2].x-ship.x)%(2*math.pi)
end
