-- Run from IronCoast using Lua 5.1. Observe the options sent to DCS for a
-- returning flight, without depending on the departure scheduler.
local module=dofile("tests/source.lua").module
local p={x=0,z=0,y=500}
local site={id=29,owner=2,name="home",label="home",base={}}
local slots={}
HeavyStands={[29]={}}
for i=1,4 do
    slots[i]={Term_Index=i,Term_Type=104,vTerminalPos={x=300,z=100*i,y=p.y}}
    HeavyStands[29][i]={300,100*i}
end
function site.base:getPoint() return p end
function site.base:getRunways() return {{position=p,course=0,length=3000}} end
function site.base:getParking() return slots end
function site.base:getCoalition() return site.owner end
AirfieldData={[29]={length_m=3000}}
coalition={side={BLUE=2,RED=1}}
land={getHeight=function() return p.y end}
atmosphere={getWind=function() return {x=0,z=0} end}
env={info=function() end}
timer={}
Sectors=dofile("data/airspace.lua")
Airspace=module("Airspace")
AirTasking=module("AirTasking")
AirOps=module("AirOps")
AirOps.init({site})

local function recover(o)
    local field=site
    field.request=o.request and {untilTime=200,kind="进场"} or nil
    field.clearAt=o.wait and 110 or 0
    timer.getAbsTime=function() return (o.hour or 12)*3600 end
    world={weather={getFogVisibilityDistance=o.liveFog}}
    env.mission={weather={visibility={distance=o.vis or 80000},
        clouds={base=o.base or 1500,preset=o.preset or "Preset15",density=0,iprecptns=o.rain or 0},
        enable_fog=o.fog~=nil,fog={visibility=o.fog or 25},enable_dust=o.dust}}
    if o.unknown then env.mission=nil end
    local ctrl={calls=0}
    function ctrl:setOption(id,value) self[id]=value end
    function ctrl:setTask(task) self.route=task.params.route.points; self.calls=self.calls+1 end
    local n=o.n or 2
    local group={units={}}
    function group:isExist() return true end
    function group:getUnits() return self.units end
    function group:getController() return ctrl end
    for i=1,n do
        local u={pos={x=o.dist or 40000,z=(i-1)*(o.lateral or 20),y=3000+(i-1)*(o.vertical or 5)}}
        function u:isExist() return true end
        function u:inAir() return not o.split or self==group.units[1] end
        function u:getPoint() return self.pos end
        function u:getVelocity() return {x=-150,y=0,z=0} end
        function u:getLife() return o.health or 1 end
        function u:getLife0() return 1 end
        function u:getFuel() return o.fuel or 0.6 end
        group.units[i]=u
    end
    local lead=group.units[1]
    local f={name="flight",base=field,owner=field.owner,group=group,big=o.big,
        size=n,count=n,airCount=o.split and 1 or n,airborne=true,departed=true,joined=true,ground={},
        health=lead:getLife(),fuel=lead:getFuel(),pos=lead.pos}
    AirOps.rtb(f,"test",100)
    assert(ctrl.calls==1)
    return f,ctrl
end

local function expect(option,o)
    local f,c=recover(o)
    assert(f.approach==site and c[36]==option)
    if not o.big then assert(c[5]==(option==3 and AirOps.value.echelonOpen or AirOps.value.trailOpen)) end
    assert(c.route[#c.route].type=="Land" and c.route[#c.route].airdromeId==site.id)
    assert(f.phase:find(option==3 and "编队上空脱离" or "直线进近",1,true))
end
expect(3,{n=4,hour=33}) -- 09:00 on the next mission day
expect(3,{base=1109.6,vis=4828.032,lateral=1852,vertical=30})
expect(3,{preset="",base=300}) -- clear sky with unused low base
expect(3,{fog=500,liveFog=function() return 0 end})
for _,o in ipairs({
    {n=1},{split=true},{big=true},{fuel=0.24},{health=0.90},{lateral=1853},{vertical=31},{request=true},
    {base=1109},{vis=4828},{rain=1},{preset="RainyPreset1"},{hour=16},{hour=8.99},
    {dust=true},{unknown=true},{fog=4000},{liveFog=function() return 4000 end},
    {liveFog=function() error("unavailable") end}
}) do expect(0,o) end

-- Never commit to a visual pattern from a transit or hold. Apply the weather
-- at actual admission and do not reset the controller on successive polls.
local f,c=recover({wait=true,vis=1000})
assert(f.holding and not f.approach and c[36]==0)
env.mission.weather.visibility.distance=80000
assert(AirOps.poll(f,110) and f.approach==site and c[36]==3)
assert(AirOps.poll(f,120) and c.calls==2)
f,c=recover({dist=90000})
assert(not f.approach and c.route[2].name=="RTB" and c[36]==0)
for _,u in ipairs(f.group.units) do u.pos.x=50000 end
assert(AirOps.poll(f,110) and f.approach==site and c[36]==3)
env.mission.weather.clouds.preset="RainyPreset1"
assert(AirOps.poll(f,120) and not f.overhead and c[36]==0)
assert(AirOps.poll(f,130) and c.calls==3)
print("PASS: visual formation recovery, weather, separation and terminal admission")
