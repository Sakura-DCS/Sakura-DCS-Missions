local module=dofile("tests/source.lua").module
BLUE=2
HeavyStands={}
Sectors=dofile("data/airspace.lua")
Airspace=module("Airspace")
AirOps=module("AirOps")
StandNumbers=module("StandNumbers")
assert(StandNumbers.lookup(22,{x=-356069.625,z=618234.9375})=="06")
assert(StandNumbers.lookup(29,{x=-315166.34375,z=897212.5})=="36")
assert(not StandNumbers.lookup(22,{x=-315166.34375,z=897212.5}))
local lookup=StandNumbers.lookup
StandNumbers.lookup=function(field,pos)
    if pos.x==0 then return lookup(field,{x=-315166.34375,z=897212.5}) end
    if pos.x==420 then return "09" end
end
local Parking=module("Parking")
local site={id=29,name="test",label="测试",owner=2,base={},reserved={[1]=true},shelters={[4]={}},stands={},
    strips={{p={x=0,z=0},dx=1,dz=0,length=2000,width=45}}}
local slots={}
for i=0,6 do
    local p={x=i*70,y=0,z=300}
    site.stands[#site.stands+1]=p
    slots[i+1]={Term_Index=i,Term_Type=i==4 and 68 or 104,vTerminalPos=p}
end
function site.base:getPoint() return {x=0,z=0} end
function site.base:getCoalition() return 2 end
function site.base:getParking(free) assert(free) return slots end
local active={[{base=site,parkingBase=site,stands={[2]=true},originStands={wing=3}}]=true}
AirTasking={active=function() return pairs(active) end,room=function() return 4 end}
local msgs,marks,guides,traffic={},{},{},nil
env={warning=error,info=function() end}
trigger={action={
    outTextForUnit=function(id,text) msgs[id]=text end,
    markToGroup=function(index,text,pos,group) marks[index]=text end,
    removeMark=function(index) marks[index]=nil end}}
Unit={Category={AIRPLANE=0}}
Object={Category={UNIT=1,SCENERY=2,STATIC=3}}
world={VolumeType={SPHERE=1},searchObjects=function(cat,vol,visit)
    if cat==1 and traffic and math.abs(traffic-vol.params.point.x)<vol.params.radius then
        visit({getID=function() return 80 end})
    end
end}
country={id={USA=2}}
land={getHeight=function() return 0 end,getSurfaceType=function() return 5 end,SurfaceType={LAND=1,RUNWAY=5}}
coalition={addStaticObject=function(nation,o)
    assert(nation==2 and o.type=="us carrier tech" and math.abs(o.x)==13)
    function o:isExist() return not self.gone end
    function o:destroy() self.gone=true end
    guides[#guides+1]=o
    return o
end}
local function plane(id,x)
    local u={pos={x=x,y=0,z=0},air=true,speed=2}
    function u:getDesc() return {category=0} end
    function u:getTypeName() return id==1 and "F-14B" or "FA-18C_hornet" end
    function u:getGroup() return {getID=function() return id+10 end} end
    function u:getPlayerName() return "pilot"..id end
    function u:isExist() return true end
    function u:getLife() return 100 end
    function u:inAir() return self.air end
    function u:getVelocity() return {x=0,z=self.speed} end
    function u:getPosition() return {x={x=0,z=1}} end
    function u:getPoint() return self.pos end
    return u
end
local a,b,c=plane(1,0),plane(2,70),plane(3,0)
local flights={{plane=a},{plane=b},{plane=c}}
local function tick(t) Parking.update({site},flights,t) end
c.air=false
tick(0)
a.air,b.air=false,false
tick(1)
assert(not next(msgs))
a.pos.z=100
tick(2)
assert(site.playerParking[0].key==1 and msgs[1]:find("机位 36") and not msgs[3])
assert(marks[7810001]:find("pilot1 → 36"))
msgs[1]=nil
b.pos.z=100
tick(3)
assert(site.playerParking[3].key==2 and msgs[2]:find("F10") and marks[7810002]:find("→ 停机位"))
-- Only bay 0 is reported free by DCS. The actual AI staging path must refuse it.
local all=slots
slots={all[1]}
local data={name="test",units={{}}}
assert(not AirOps.stage(site,2,2,data,false,3) and not data.uncontrolled)
slots=all
a.pos.z=275
tick(4)
assert(#guides==1 and not msgs[1])
traffic=35
tick(5)
assert(guides[1].gone and site.playerParking[0])
traffic=nil
a.pos.x=3
tick(6)
assert(not msgs[1])
a.pos.x,a.pos.z,a.speed=0,299,0
tick(7)
assert(not msgs[1] and site.playerParking[0].parked)
slots={all[7]}
tick(9)
assert(not site.playerParking[3] and msgs[2]:find("冲突"))
tick(16)
assert(site.playerParking[6].key==2 and msgs[2]:find("机位 09") and marks[7810003]:find("→ 09"))
flights[2]=nil
tick(17)
assert(not site.playerParking[6] and not next(marks))
a.air=true
tick(18)
assert(not site.playerParking[0])
a.pos.z,a.air=0,false
tick(19)
a.pos.z=120
tick(20)
assert(site.playerParking[6])
tick(930)
assert(not next(site.playerParking) and not next(marks))
print("PASS: runway exit, live AI, released origin, two pilots, traffic, silent taxi and stop, reallocation and timeout")
