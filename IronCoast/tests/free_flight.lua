-- Run from IronCoast with Lua 5.1. Simulate DCS, including the runway shot timer.
local function noop() end
local now,flags,units,statics,pilots,bases,handlers=0,{},{},{},{},{},{}
local shot
timer={getTime=function() return now end,scheduleFunction=function(fn,arg,t)
    if arg then shot=function() fn(arg,t) end end
end}
env={info=noop,error=error,warning=error}
trigger={action={outTextForCoalition=noop,outTextForGroup=noop,
    setUserFlag=function(k,v) flags[k]=v end}}
missionCommands=nil  -- The mission must run with no custom F10 commands.
Object={Category={SCENERY=1}}
Weapon={Category={BOMB=3,ROCKET=2,MISSILE=1}}
world={VolumeType={SPHERE=1},event={S_EVENT_BIRTH=1,S_EVENT_SHOT=2,S_EVENT_HIT=3},searchObjects=noop,
    addEventHandler=function(h) handlers[#handlers+1]=h end,getAirbases=function() return bases end}
Airbase={Category={AIRDROME=0}}
country={id={USA=2,RUSSIA=0}}
atmosphere={getWind=function() return {x=0,z=0} end}
land={SurfaceType={LAND=1},getSurfaceType=function() return 1 end,getHeight=function() return 0 end,
    getIP=function(p) return p end,getClosestPointOnRoads=function(_,x,y) return x,y end,
    findPathOnRoads=function(_,x,y,u,v) return {{x=x,y=y},{x=u,y=v}} end}
Group={Category={GROUND=2,AIRPLANE=0}}
Unit={getByName=function(n) return units[n] end}
StaticObject={getByName=function(n) return statics[n] end}
coalition={side={BLUE=2,RED=1},getPlayers=function(side) assert(side==2) return pilots end}
local function object(row)
    local o={life=100,pos={x=row.x,y=0,z=row.y}}
    function o:isExist() return not self.removed end
    function o:getLife() return self.life end
    function o:getLife0() return 100 end
    function o:getPoint() return self.pos end
    function o:getFuel() return 1 end
    function o:getVelocity() return {x=0,y=0,z=0} end
    function o:inAir() return false end
    function o:destroy() assert(self.life>0,"destroying wreck") self.removed=true end
    return o
end
function coalition.addStaticObject(side,row)
    assert(not statics[row.name],"reused static")
    statics[row.name]=object(row)
    return statics[row.name]
end
function coalition.addGroup(side,category,data)
    local ctrl={setOption=noop,setOnOff=function(c,v) c.on=v end,setTask=function(c,t) c.task=t end}
    local g={units={},getController=function() return ctrl end,isExist=function() return true end}
    function g:destroy()
        for _,u in ipairs(self.units) do if u.life>0 then u:destroy() end end
    end
    function g:getUnits() return self.units end
    for i,row in ipairs(data.units) do
        assert(not units[row.name],"reused unit")
        local u=object(row)
        units[row.name],g.units[i]=u,u
    end
    return g
end

FieldConfig=dofile("data/fields.lua")
FieldOrder,AirfieldData,HeavyStands={}, {}, {}
Scenario,MissionTitle={log="test",start=0},"Iron Coast"
for id,spec in pairs(FieldConfig) do
    FieldOrder[spec.rank]=id
    local b={id=id,pos={x=50000*id,y=0,z=0},autoCapture=noop}
    function b:getName() return "base"..self.id end
    function b:getID() return self.id end
    function b:getDesc() return {category=0} end
    function b:getPoint() return self.pos end
    function b:getCoalition() return self.side end
    function b:setCoalition(v) self.side=v end
    function b:getRunways() return {{course=0,position=self.pos,length=2500,width=45}} end
    function b:getParking()
        local p={}
        for i=1,6 do
            p[i]={Term_Index=i,Term_Type=72,vTerminalPos={x=self.pos.x+40*i,y=0,z=150}}
        end
        return p
    end
    bases[id]=b
    AirfieldData[id]={id=id,name=b:getName(),zh=b:getName(),icao="T"..id,length_m=2500}
end
local function modules()
    local scripts={}
    for _,name in ipairs({"SiteLayout","AirTasking","AirOps","AirLoads","Patrol","Runway","Awacs","Carrier","Ground","Convoy","Coastline"}) do
        local f=assert(io.open(name..".lua"))
        scripts[#scripts+1]=f:read("*a")
        f:close()
    end
    return table.concat(scripts,"\n")
end
local script=... or modules()
local fields,tick=assert(loadstring(script.."\nreturn fields,tick"))()
local sites={}
for _,s in ipairs(fields) do
    sites[s.id]=s
    assert(s.aaCount==3 and s.capacity==FieldConfig[s.id].hangars)
    assert(s.owner==((s.id==29 or s.id==30 or s.id==31) and 2 or 1))
end
assert(#fields==21)
assert(sites[29].patrol and not sites[12].patrol)
local function advance(dt)
    for i=5,dt,5 do now=now+5 tick(now) end
end
local function addPilot(id,base)
    local u=object({})
    u.pos=bases[base].pos
    function u:getID() return id end
    function u:getTypeName() return "F-14B" end
    function u:getGroup() return self end
    function u:getPlayerName() return "pilot"..id end
    pilots[#pilots+1]=u
    return u
end
local function bomb(s,mass,target,offset,category)
    local pos=target and statics[target.name].pos or s.base.pos
    local w=object({x=pos.x,y=pos.z+(offset or 0)})
    w.pos.y=1
    function w:getVelocity() return {x=0,y=-20,z=0} end
    function w:getDesc()
        local warhead=type(mass)=="table" and mass or {explosiveMass=mass}
        return {category=category or 3,warhead=warhead,mass=9999}
    end
    shot=nil
    for _,h in ipairs(handlers) do h:onEvent({id=2,weapon=w}) end
    if not shot then return false end
    if target and not offset then
        local hit={id=3,weapon=w,target={getName=function() return target.name end}}
        for _,h in ipairs(handlers) do h:onEvent(hit) h:onEvent(hit) end
    end
    w.removed=true
    shot()
    return true
end
local function clear(s)
    for _,d in ipairs(s.defenses) do units[d.name].life=0 end
    for _,n in ipairs(s.guards) do units[n].life=0 end
    if s.patrol then
        for _,u in ipairs(s.patrol.group:getUnits()) do u.life=0 end
    end
end

local a,b,c=sites[12],sites[20],sites[18]
local p,q=addPilot(1,29),addPilot(2,30)
local denied=addPilot(3,25)
assert(IronCoastCheckSpawns():match("^DENY"))
advance(30)
assert(not sites[25].guards)
table.remove(pilots)
p.pos,q.pos=a.base.pos,b.base.pos
advance(10)
assert(a.guards and b.guards and not sites[25].guards)
local ruins=statics["Hangar-12-1"]
local h=a.hangars[1]
assert(not bomb(a,nil) and not bomb(a,0))
bomb(a,1500,nil,50)
assert(a.runway==1200 and not a.closed)
bomb(a,100,h)
assert(h.hp==150 and a.capacity==7 and a.hangars[2].hp==250)
ruins.life=0
advance(5)
assert(h.hp==150 and a.capacity==7 and statics[h.name].life==100)
bomb(a,{shapedExplosiveMass=149},h,10,2)
assert(h.hp==1 and a.capacity==7)
bomb(a,1,h,0,1)
assert(h.lost and h.hp==0 and a.capacity==6)
bomb(c,250,c.hangars[1])
for i=1,10 do bomb(a,100) end
bomb(a,199)
assert(a.runway==1 and not a.closed and flags.COASTLINE_ANAPA_CLOSED==0)
bomb(a,1)
advance(10)
assert(a.closed and a.capacity==6 and not a.patrol and c.capacity==3 and c.guards)
assert(flags.COASTLINE_ANAPA_CLOSED==1 and a.convoy.count==6)
local relief=a.convoy
local wreck=units[a.defenses[1].name]
clear(a)
clear(b)
advance(5)
assert(a.holdStart and b.holdStart)
q.pos=bases[30].pos
advance(20)
assert(not b.holdStart and b.halt and a.holdStart)
local truck=units[relief.members[1].name]
truck.pos=a.base.pos
advance(5)
assert(not a.holdStart and not a.halt and relief.arrived==1)
truck.life=0
advance(60)
assert(a.owner==1 and a.holdStart and relief.count==5)
advance(5)
assert(a.owner==2 and a.base.side==2 and a.capacity==7 and a.aaCount==3 and not a.closed)
assert((not a.patrol or a.patrol.owner==2) and a.convoy.side==2 and a.convoy.count==6)
assert(relief.group:getController().task.id=="Mission" and truck:isExist())
assert(flags.COASTLINE_ANAPA_CLOSED==0 and flags.IRON_RUNWAY_12==1 and flags.IRON_CAPACITY_12==8)
assert(flags[1012]==2 and flags.IRON_FREE_12==8 and not flags[900])
assert(wreck:isExist() and ruins:isExist() and ruins.life==0)
assert(a.runway==1200 and h.hp==250 and not h.lost)
local fresh=statics[a.hangars[1].name]
assert(fresh.life>0 and (fresh.pos.x-ruins.pos.x)^2+(fresh.pos.z-ruins.pos.z)^2>=95^2)
assert(c.capacity==3 and b.owner==1 and b.halt)
addPilot(4,12)
assert(IronCoastCheckSpawns()=="OK")
bomb(a,1200)
addPilot(5,12)
assert(IronCoastCheckSpawns():match("^DENY"))
table.remove(pilots)
-- Destroy all hangars while the field still has ground defenders. The
-- replacement pair must stay grounded even after the normal loss timer.
for _,h in ipairs(c.hangars) do if not h.lost then bomb(c,250,h) end end
if c.patrol then for _,u in ipairs(c.patrol.group:getUnits()) do u.life=0 end end
advance(15)
bomb(a,5)
bomb(b,100)
advance(895)
assert(a.closed and flags.IRON_FREE_12==1)
assert(c.capacity==0 and not c.patrol and not c.halt)
advance(5)
assert(not a.closed and flags.IRON_FREE_12==7 and a.runway==1200 and b.runway==1200)
for _,h in ipairs(a.hangars) do bomb(a,250,h) end
advance(5)
assert(a.capacity==0 and flags.IRON_FREE_12==1 and IronCoastCheckSpawns()=="OK")
addPilot(6,12)
assert(IronCoastCheckSpawns():match("^DENY"))
table.remove(pilots)
-- Finish out of order. The last field is not Anapa.
for _,s in ipairs(fields) do
    if s.owner==1 then
        assert(not flags[900])
        p.pos=s.base.pos
        advance(5)
        clear(s)
        advance(65)
        assert(s.owner==2 and s.base.side==2 and s.capacity==FieldConfig[s.id].hangars)
    end
end
assert(flags[900]==1 and flags[910]==1 and ruins:isExist() and wreck:isExist())
print("PASS: free flight, two fronts, relief interruption, bomb/repair, local refresh, wrecks and 21-field victory")
