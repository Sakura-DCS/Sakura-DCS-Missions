Sectors=dofile('data/airspace.lua')
local module=dofile("tests/source.lua").module
Airspace=module("Airspace")
BLUE=2
local crew=module("StandCrew")
local spawned,nearby,blocked,fail,warnings={},false,false,false,0
env={warning=function() warnings=warnings+1 end}
Object={Category={UNIT=1,SCENERY=2,STATIC=3}}
country={id={USA=2}}
land={SurfaceType={LAND=1,ROAD=4,RUNWAY=5},getHeight=function() return 0 end,
    getSurfaceType=function() return 5 end}
local u={kind="F-14B",speed=0,pos={x=0,y=2,z=0}}
function u:getID() return 1 end
function u:isExist() return true end
function u:getPlayerName() return "player" end
function u:getTypeName() return self.kind end
function u:getLife() return 100 end
function u:inAir() return false end
function u:getPoint() return self.pos end
function u:getPosition() return {x={x=0,z=1}} end
function u:getVelocity() return {x=self.speed,z=0} end
world={VolumeType={SPHERE=1},searchObjects=function(cat,vol,visit)
    if cat==1 then
        visit(u)
        if nearby then visit({getID=function() return 2 end}) end
    elseif blocked and (blocked=="both" or vol.params.point.x>0) then visit({}) end
end}
coalition={addStaticObject=function(nation,spec)
    assert(nation==2)
    if fail and spec.type=="AM32a-60_01" then return nil end
    function spec:isExist() return not self.gone end
    function spec:destroy() self.gone=true end
    spawned[#spawned+1]=spec
    return spec
end}
local site={owner=2,base={getPoint=function() return u.pos end},apron={[1]=u.pos},
    stands={u.pos},shelters={},strips={{p={x=300,z=0},dx=0,dz=1,width=45,length=2500}}}
local function tick(now,empty)
    crew.update({site},empty and {} or {{plane=u}},now)
end
tick(0)
tick(9)
assert(#spawned==0)
tick(10)
assert(#spawned==3 and math.abs(spawned[1].x-10)<0.01 and spawned[1].y==10)
assert(spawned[2].type=="us carrier tech" and spawned[3].type=="AM32a-60_01")
u.speed=0.2
tick(11)
assert(spawned[1].gone and spawned[2].gone and spawned[3].gone)
u.speed=0
u.kind="FA-18C_hornet"
blocked=true
tick(42)
tick(52)
assert(#spawned==6 and math.abs(spawned[4].x+8)<0.01 and spawned[4].y==9)
nearby=true
tick(53)
assert(spawned[6].gone)
nearby,blocked=false,false
u.kind="F-16C_50"
tick(90)
tick(101)
u.kind="F-14A-135-GR"
site.shelters[1]={}
tick(102)
tick(113)
site.shelters[1]=nil
site.strips[1].p.x=0
tick(115)
tick(126)
assert(#spawned==6)
site.strips[1].p.x=300
blocked="both"
tick(130)
tick(140)
assert(#spawned==6)
blocked,fail=false,true
tick(171)
tick(181)
assert(#spawned==8 and spawned[7].gone and spawned[8].gone and warnings==1)
fail=false
tick(215)
tick(225)
assert(#spawned==11)
tick(226,true)
assert(spawned[11].gone)
print("PASS: F-14 and Hornet stand crews, rotation, motion, exclusions, traffic, rollback and disconnect")
