-- Run in IronCoast with DCS luae.exe or Lua 5.1.
local Runway=dofile("tests/source.lua").module("Runway")

local function point(x,z,y) return {x=x,y=y or 0,z=z} end
local handler,finish
Object={Category={SCENERY=5,UNIT=1,STATIC=3}}
Weapon={Category={BOMB=3,ROCKET=2,MISSILE=1}}
world={event={S_EVENT_SHOT=1,S_EVENT_HIT=2},addEventHandler=function(h) handler=h end}
env={info=function() end,warning=error}
land={getHeight=function() return 0 end,getIP=function(p) return point(p.x,p.z) end}
timer={getTime=function() return 0 end,scheduleFunction=function(fn,t,when)
    finish=function() t.weapon.live=false; fn(t,when) end
end}

local function field(id,x)
    local base={getRunways=function()
        return {{position=point(x,0),length=2300,width=45,course=0}}
    end}
    return {id=id,name="field"..id,base=base}
end
local function shelter(id,x)
    return {id=id,pos=point(x,300),hp=250,lost=false}
end
local a,b,c=field(29,0),field(30,5000),field(31,10000)
a.shelters={[7]=shelter(7,0),[0]=shelter(0,20)}
b.shelters={[7]=shelter(7,5000)}
local hits,runway={},0
local function onShelter(s,h,damage)
    assert(s.shelters[h.id]==h and not h.lost)
    hits[#hits+1]=h
    h.hp=math.max(0,h.hp-damage)
    h.lost=h.hp==0
end
local function onHit(s,d) assert(s==a); runway=runway+d end
local fields={a,b,c}
Runway.init(fields,onHit,onShelter)
local serial=0
local function fire(x,z,damage,alt)
    serial=serial+1
    finish=nil
    local w={id_=serial,live=true}
    function w:isExist() return self.live end
    function w:getPoint() return point(x,z,alt or 1) end
    function w:getVelocity() return point(0,0,-100) end
    function w:getDesc() return {category=3,warhead={explosiveMass=damage}} end
    handler:onEvent({id=1,weapon=w})
    return function(category,p)
        local target={}
        function target:getCategory() return category end
        function target:getPoint() return p end
        handler:onEvent({id=2,weapon=w,target=target})
    end
end

-- One nearest shelter per weapon, inclusive 15 m boundary, stable tie.
fire(-15.01,300,100); finish()
fire(0,300,100,150); finish()
fire(10000,300,100); finish()
fire(0,300,0); assert(not finish)
assert(#hits==0)
fire(-15,300,25); finish()
fire(10,300,30); finish()
fire(11,300,40); finish()
assert(#hits==3 and hits[1]==a.shelters[7] and hits[2]==a.shelters[0] and hits[3]==hits[2])
assert(a.shelters[7].hp==225 and a.shelters[0].hp==180)

-- Scenery HIT wins over a later inferred ground point, even when the
-- reported second target has the same terminal ID at another airport.
local hit=fire(20,300,80)
hit(5,point(5000,300))
hit(5,point(5000,300))
hit(5,point(0,300))
finish()
assert(#hits==4 and hits[4]==b.shelters[7] and hits[4].hp==170)
-- Direct aircraft or static hits do not imply a building impact.
for _,category in ipairs({1,3}) do
    hit=fire(0,300,250)
    hit(category,point(0,300))
    finish()
end
assert(#hits==4)
-- Hit a ruin in the overlap. Its intact neighbour takes no damage.
fire(8,300,225); finish()
assert(#hits==5 and a.shelters[7].lost)
hit=fire(20,300,250)
hit(5,point(8,300))
finish()
assert(#hits==5 and a.shelters[0].hp==180)

-- Runway damage is independent of the optional shelter callback.
fire(0,0,44); finish()
assert(runway==44 and #hits==5)
Runway.init(fields,onHit)
hit=fire(20,300,250)
hit(5,point(20,300))
finish()
fire(0,0,25); finish()
assert(runway==69 and #hits==5)
print("PASS: native shelter proximity, direct HIT, object exclusion, single-weapon damage and runway impacts")
