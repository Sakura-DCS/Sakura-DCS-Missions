local build=dofile("build/route.lua")
RadioPlan=dofile("data/radios.lua")
coalition={side={BLUE=2,RED=1}}
local countries={}
for _,name in ipairs({"USA","Russia"}) do
    local spec=dofile("data/"..name.."-ship.lua")
    local side=name=="USA" and "blue" or "red"
    local country={ship=build(spec,RadioPlan.carrier[side])}
    local g=country.ship.group[1]
    local unit,r=g.units[1],g.route.points
    assert(unit.heading==0 and unit.frequency==RadioPlan.carrier[side]*1000000)
    assert(unit.x==(name=='USA' and -337000 or -256000) and unit.y==(name=='USA' and 549000 or 478000))
    assert(unit.x==g.x and unit.y==g.y and unit.x==r[1].x and unit.y==r[1].y)
    assert(r[17].x==r[1].x and r[17].y==r[1].y)
    local jump=r[17].task.params.tasks[1]
    assert(jump.id=="GoToWaypoint" and jump.params.fromWaypointIndex==17 and jump.params.nWaypointIndx==2)
    for i,p in ipairs(r) do
        assert(p.speed_locked and p.speed==unit.speed and math.abs(p.speed*3600/1852-25)<0.001)
        if i>1 then
            local dx,dy=p.x-r[i-1].x,p.y-r[i-1].y
            local d=math.sqrt(dx*dx+dy*dy)
            assert(math.abs((p.ETA-r[i-1].ETA)*p.speed-d)<0.01)
            if i==2 or i==10 then
                assert(dy==0 and dx==(i==2 and 24000 or -24000))
            else
                assert(math.abs(d-8000*math.sin(math.pi/14))<2)
            end
        end
    end
    countries[name]={country={country}}
end
local stennis=countries.USA.country[1].ship.group[1]
local cmds=stennis.route.points[1].task.params.tasks
for i,id in ipairs({"ActivateBeacon","ActivateICLS","ActivateLink4","ActivateACLS"}) do
    local action=cmds[i].params.action
    assert(action.id==id and action.params.unitId==stennis.units[1].unitId)
end
assert(cmds[3].params.action.params.frequency==331000000)
env={mission={coalition={blue=countries.USA,red=countries.Russia}},info=function() end}
world={addEventHandler=function() end}
local unit=stennis.units[1]
local tasks={}
local controller={setTask=function(_,task) tasks[#tasks+1]=task end}
local speed,life,surface=0,100,3
land={getSurfaceType=function() return surface end}
local ship={
    isExist=function() return true end,
    getPoint=function() return {x=unit.x,y=0,z=unit.y} end,
    getPosition=function() return {x={x=1,z=0}} end,
    getVelocity=function() return {x=speed,z=0} end,
    getLife=function() return life end,getLife0=function() return 100 end,
    getGroup=function() return {getController=function() return controller end} end,
}
Unit={getByName=function(name) if name==unit.name then return ship end end}
timer={getTime=function() return 100 end}
atmosphere={getWind=function() return {x=0,z=0} end}
local source=dofile("tests/source.lua")
local c=source.module("Carrier")
c.init()
c.update(0)
c.update(59)
assert(#tasks==0)
c.update(60)
c.update(120)
assert(#tasks==1 and tasks[1].id=="Mission" and #tasks[1].params.route.points==17)
speed=unit.speed
c.update(130)
assert(c.report(2):find("25.0 kt",1,true) and c.report(2):find("31.1",1,true))
speed,life=0,50
c.update(500)
c.update(600)
assert(#tasks==1)
surface,life=1,100
c=source.module("Carrier")
c.init()
c.update(0)
c.update(100)
assert(#tasks==2 and tasks[2].id=="ShipHoldPoint")
print("PASS: both fixed carrier circuits, restart, deck report and safety hold")

-- Navigate the same home circuit after repeated requests under shifting winds.
local now,wind,axis=0,{x=0,z=0},{x=1,z=0}
local pos={x=unit.x,y=0,z=unit.y}
ship.getPoint=function() return pos end
ship.getPosition=function() return {x=axis} end
ship.getVelocity=function() return {x=speed*axis.x,z=speed*axis.z} end
timer.getTime=function() return now end
atmosphere.getWind=function() return wind end
local calls={}
trigger={action={outTextForCoalition=function(side,msg)
    assert(side==2)
    calls[#calls+1]=msg
end}}
local function tick(dt)
    now=now+dt
    c.update(now)
end
surface,speed=3,unit.speed
c=source.module("Carrier")
c.init()
tick(1)
local count=#tasks
assert(c.request(1):find("unavailable"))
surface=1
assert(c.request(2):find("No safe"))
surface=3
assert(#tasks==count)
local staged=0
for dir=0,359 do
    local a=math.rad(dir)
    wind={x=-5*math.cos(a),z=-5*math.sin(a)}
    assert(c.request(2):find("Positioning"))
    local task=tasks[#tasks]
    local track=task.params.route.points
    for _,wp in ipairs(track) do
        assert((wp.x+325000)^2+(wp.y-553000)^2<=24000^2)
        assert(wp.speed==unit.speed)
    end
    if #track==4 then
        staged=staged+1
        tick(5)
        assert(c.request(2):find("Positioning"))
    end
    local start,finish=track[#track-2],track[#track-1]
    assert(math.abs(finish.x-start.x+4000*wind.x)<0.01)
    assert(math.abs(finish.y-start.y+4000*wind.z)<0.01)
    pos.x,pos.z=start.x,start.y
    axis={x=math.cos(a),z=math.sin(a)}
    tick(5)
    tick(20)
    assert(c.report(2):find("Recovery open"))
    wind={x=1,z=5}
    pos.x,pos.z=start.x+15000*axis.x,start.y+15000*axis.z
    tick(1180)
    assert(c.request(2):find("Recovery open") and tasks[#tasks]==task)
    tick(20)
    local back=tasks[#tasks]
    local legs=back.params.route.points
    assert(#legs==2 and legs[2].x==unit.x and legs[2].y==unit.y)
    assert(c.request(2):find("Recovery closed") and tasks[#tasks]==back)
    pos.x,pos.z=unit.x,unit.y
    tick(300)
    assert(calls[#calls]:find("Patrol resumed"))
    assert(#tasks[#tasks].params.route.points==17)
end
assert(staged>0 and staged<360)
pos.x=-325000+26001
tick(5)
assert(tasks[#tasks].id=="ShipHoldPoint" and c.request(2):find("unavailable"))
print("PASS: 360 recovery headings, staging, duplicate requests, timed close, return and boundary hold")
