-- Run from IronCoast with Lua 5.1. Exercise the real roster and dispatch
-- decisions using simulated DCS unit motion, runway geometry and parking.
local module=dofile("tests/source.lua").module
local BLUE=2
local now,players,logs,serial,wind,home,alternate
timer={getTime=function() return now end}
env={info=function(s) logs[#logs+1]=s end,warning=error}
land={getHeight=function() return 500 end}
atmosphere={getWind=function() return {x=0,z=wind} end}
Group={Category={AIRPLANE=0}}
coalition={side={BLUE=BLUE,RED=1},getPlayers=function() return players end}
HeavyStands=dofile("data/stands.lua")
AirfieldData={[29]={length_m=3000},[31]={length_m=2500},[32]={length_m=3000}}
Sectors=dofile("data/airspace.lua")
Airspace=module("Airspace")

local function point(x,z,y) return {x=x,z=z,y=y or 500} end
local function site(id,x,z)
    local center=point(x,z)
    local s={id=id,owner=BLUE,name="field"..id,label="test"..id,base={},occupied={}}
    local slots={}
    local function add(index,kind,pos,distance)
        slots[#slots+1]={Term_Index=index,Term_Type=kind,vTerminalPos=pos,fDistToRW=distance}
    end
    add(0,16,center,0) -- runway start, never a parking position
    add(1,40,point(x+100,z),20)
    for i=2,5 do add(i,id==32 and 104 or 72,point(x+300,z+100*i),100*i) end
    if id==31 then add(6,68,point(x+500,z+600),1400) end -- distant shelter
    for i,xy in ipairs(HeavyStands[id]) do add(100+i,104,point(xy[1],xy[2]),800+i) end
    function s.base:getPoint() return center end
    function s.base:getCoalition() return s.owner end
    function s.base:getRunways()
        return {[0]={position=center,course=-math.pi/2,length=AirfieldData[id].length_m,width=45}}
    end
    function s.base:getParking(available)
        local result={}
        for _,slot in ipairs(slots) do
            if not available or not s.occupied[slot.Term_Index] then result[#result+1]=slot end
        end
        return result
    end
    return s
end
local function unit(name,p)
    local u={name=name,p=p,v=point(0,0,0),alive=true,air=false}
    function u:getName() return self.name end
    function u:getPoint() return self.p end
    function u:getVelocity() return self.v end
    function u:inAir() return self.air end
    function u:isExist() return self.alive end
    function u:getLife() return 100 end
    function u:getLife0() return 100 end
    function u:getFuel() return 0.6 end
    function u:destroy() self.alive=false end
    return u
end
function coalition.addGroup(_,_,data)
    assert(data.uncontrolled)
    local ctrl={options={},starts=0}
    function ctrl:setCommand(c)
        assert(c.id=="Start" and self.starts==0)
        self.starts=self.starts+1
    end
    function ctrl:setOption(k,v) self.options[k]=v end
    function ctrl:setTask(t) self.route=t.params.route.points end
    local g={data=data,ctrl=ctrl,units={},alive=true}
    function g:getController() return self.ctrl end
    function g:isExist() return self.alive end
    function g:getUnits() return self.units end
    function g:destroy() self.alive=false end
    for i,row in ipairs(data.units) do
        assert(row.parking_landing==nil and row.parking>=2 and row.skill=="High")
        g.units[i]=unit(row.name,point(row.x,row.y,row.alt))
    end
    return g
end

local function reset()
    now,players,logs,serial,wind=0,{},{},0,0
    AirTasking=module("AirTasking")
    AirTasking.limits[BLUE].cap=8 -- permit overlapping sorties in queue tests
    AirOps=module("AirOps")
    home=site(29,-315671,896630)
    alternate=site(31,-319065,903149)
    AirOps.init({home,alternate})
end
local function stage(t,n,big,s)
    now,serial=t,serial+1
    local name="flight"..serial
    local data={name=name,units={},task=big and "AWACS" or "CAP",
        route={points={AirOps.point(-300000,950000,6000,180)}}}
    for i=1,n or 1 do data.units[i]={name=name.."-"..i,type=big and "E-3A" or "F-15C"} end
    return AirOps.stage(s or home,BLUE,2,data,big,t,{})
end
local function poll(f,t,requested)
    now=t
    return AirOps.poll(f,t,requested)
end
-- For motion tests the aircraft are already on standby five seconds before
-- the command. Never simulate a launch until the controller receives Start.
local function launch(t,n,big,s)
    local f=assert(stage(t-5,n,big,s))
    assert(poll(f,t,true) and f.started==t and f.group.ctrl.starts==1)
    return f
end
local function takeoff(f,t,index,range)
    assert(f.started)
    local u=f.group.units[index or 1]
    local p=home.base:getPoint()
    u.air,u.p=true,point(p.x,p.z+(range or 30000),4500)
    assert(poll(f,t))
end
local function returnAt(f,t)
    now=t
    AirOps.rtb(f,"test",t)
    return f.group.ctrl.route
end
local function logged(message)
    return table.concat(logs,"\n"):find(message,1,true)
end

-- Even the opening launch waits for a player on the strip or on short final.
reset()
local c=home.base:getPoint()
local player=unit("client",c)
players={player}
assert(not Airspace.parked(home,c) and not Airspace.parked(home,point(c.x+100,c.z)))
local heavy=assert(stage(0,1,true))
local original=heavy.group
assert(poll(heavy,0,true) and poll(heavy,5,true) and heavy.staged)
player.air,player.p,player.v=true,point(c.x,c.z-9000,1000),point(0,120,-5)
assert(poll(heavy,10,true) and heavy.staged)
player.p,player.v=point(c.x,c.z+9000,1000),point(0,-120,-5)
assert(poll(heavy,15,true) and heavy.staged)
player.air,player.p,player.v=false,home.apron[2],point(0,5,0)
assert(poll(heavy,20,true) and heavy.staged)
player.v=point(0,0,0)
home.occupied[2],home.occupied[101]=true,true
assert(not heavy.started and heavy.group.ctrl.starts==0)
assert(poll(heavy,25,true) and heavy.started==25 and heavy.group==original)
assert(poll(heavy,30,true) and heavy.group.ctrl.starts==1)
local route=heavy.group.data.route.points
assert(route[1].type=="TakeOffParking" and route[2].name=="DEP-CLIMB" and route[3].name=="DEP-EXIT")
assert(route[2].y==c.z+8000 and route[3].y==c.z+18000 and route[3].x<c.x)
local options={}
for _,task in ipairs(route[1].task.params.tasks) do
    local action=task.params.action
    if action and action.id=="Option" then options[action.params.name]=action.params.value end
end
assert(options[36]==0 and options[37]==false)
wind=5
local climb,exit,initial,intercept=Airspace.gates(home)
assert(climb.y<c.z and exit.x>c.x and initial.x<c.x and intercept.y==c.z+18000)
local relief=assert(stage(30,1,true))
assert(heavy.stands[101] and relief.stands[102] and not relief.stands[101])
assert(poll(relief,35,true) and relief.staged)
takeoff(heavy,60)
assert(poll(relief,179,true) and relief.staged)
assert(poll(relief,180,true) and relief.started==180)
local beslan=site(32,-148590,843669)
AirOps.init({beslan})
assert(stage(181,1,true,beslan)) -- an unlisted native 104 is not blacklisted

-- A parked reserve can remain indefinitely. The scheduler can dispatch a
-- different group first. Check player exclusion and cancellation on capture.
reset()
local reserve=assert(stage(0,1,false,alternate))
assert(reserve.stands[6] and reserve.group.data.units[1].skill=="High")
assert(poll(reserve,600) and reserve.staged and not reserve.ticket and not next(reserve.ground))
assert(not Airspace.busy(alternate,600))
local second=assert(stage(600,1,false,alternate))
assert(poll(second,605,true) and second.started and reserve.group.ctrl.starts==0)
alternate.owner=1
assert(not poll(reserve,615,true) and reserve.cancelled and not reserve.group.alive)

-- Rescind one order while the airport is busy. A stale ticket must not
-- start a flight or block a later order.
reset()
local a,b=stage(0),stage(0)
home.request={kind="进场",untilTime=100}
assert(poll(a,5,true) and poll(b,5,true) and a.ticket<b.ticket)
assert(poll(b,100,true) and b.staged)
assert(poll(a,101,false) and not a.ticket)
assert(poll(b,102,true) and b.started and a.group.ctrl.starts==0)
-- An arriving AI must also wait for a player, and resume after a go-around.
reset()
local waiting=assert(launch(0))
takeoff(waiting,20)
players={player}
player.p=c
returnAt(waiting,90)
assert(waiting.holding==home and not waiting.approach)
player.air,player.p,player.v=true,point(c.x,c.z-7000,950),point(0,115,-6)
assert(poll(waiting,100) and waiting.holding==home)
player.v=point(0,115,15)
assert(poll(waiting,110) and waiting.approach==home and not waiting.holding)

-- Start the departure interval only after the last aircraft leaves.
reset()
local pair=assert(launch(0,2))
takeoff(pair,60)
local after=assert(stage(70))
assert(not pair.departed and poll(after,130,true) and after.staged)
takeoff(pair,140,2)
assert(pair.departed and poll(after,140,true) and after.started==140)
-- Treat failure to start, taxi stalls and airfield closure separately.
reset()
local cold=assert(launch(0))
assert(poll(cold,0) and poll(cold,479) and not poll(cold,480))
assert(cold.cancelled and logged("blocked departure"))
assert(AirTasking.count(BLUE).total==0 and Airspace.busy(home,509))
local closed=assert(launch(510))
assert(closed.group.data.units[1].parking==cold.group.data.units[1].parking)
home.closed=true
assert(not poll(closed,515) and closed.cancelled and not closed.group.alive)
assert(not stage(600))

reset()
home.request={kind="离场",untilTime=180}
local delayed=assert(stage(0))
assert(poll(delayed,10,true) and poll(delayed,179,true) and delayed.staged)
assert(poll(delayed,180,true) and delayed.started==180)

-- Stand motion does not shorten the start timeout to 180 seconds.
reset()
local stand=launch(0)
local parked=stand.group.units[1]
parked.v=point(0,2,0)
assert(poll(stand,10))
parked.v=point(0,0,0)
assert(poll(stand,190) and poll(stand,489) and not poll(stand,490))
assert(logged("stalled stand"))

-- A player blocking the runway protects an off-stand hold. Each real
-- movement of more than 5 m resets progress even at a crawl.
reset()
local taxi=launch(0)
local jet=taxi.group.units[1]
jet.p,jet.v=point(c.x+100,c.z),point(0,5,0)
assert(poll(taxi,5))
jet.v=point(0,0,0)
players={unit("client",c)}
assert(poll(taxi,185) and poll(taxi,300))
players={}
jet.p=point(c.x+100,c.z+6)
assert(poll(taxi,350) and poll(taxi,529) and not poll(taxi,530))
assert(logged("stalled off-stand"))
reset()
local mixed=assert(launch(0,2))
local wing=mixed.group.units[2]
wing.v,wing.p=point(0,7,0),point(c.x+100,c.z)
assert(poll(mixed,10))
wing.v=point(0,0,0)
takeoff(mixed,20)
assert(poll(mixed,189) and wing.alive)
assert(poll(mixed,190) and not wing.alive and logged("blocked departure"))
assert(mixed.group.alive and mixed.group.units[1].alive and mixed.airCount==1 and mixed.departed)
assert(not mixed.cancelled and AirOps.turnaround(mixed)==600)
assert(not next(mixed.stands))
assert(AirTasking.count(BLUE).total==1)

-- A stationary arrival on the runway is a blockage, never a parked flight.
reset()
local blocked=assert(launch(0))
takeoff(blocked,10)
returnAt(blocked,80)
local u=blocked.group.units[1]
u.air,u.p=false,home.base:getPoint()
assert(poll(blocked,100) and poll(blocked,279) and Airspace.busy(home,279))
assert(not poll(blocked,280) and logged("blocked arrival") and not logged(" parked"))

-- One landing clearance, two different holding levels. No task reset on a
-- busy recheck. A normal return clears the field when the last member parks.
reset()
local first=assert(launch(0))
takeoff(first,10)
local second=assert(launch(70))
takeoff(second,80)
local third=assert(launch(140))
takeoff(third,150)
local arrival=returnAt(first,210)
assert(first.approach==home and first.group.ctrl.options[36]==0)
assert(arrival[2].name=="ARR-INITIAL" and arrival[3].name=="ARR-INTERCEPT")
assert(arrival[4].type=="Land" and arrival[4].airdromeId==home.id)
local hold=returnAt(second,210)
local nextHold=returnAt(third,210)
local low,high=hold[2].task.params.tasks[1].params,nextHold[2].task.params.tasks[1].params
assert(second.holding==home and third.holding==home and low.pattern=="Race-Track")
assert(low.point2 and high.altitude-low.altitude==610)
assert(poll(second,220) and second.group.ctrl.route==hold)
local landed=first.group.units[1]
landed.air,landed.p=false,home.apron[first.group.data.units[1].parking]
assert(poll(first,225) and poll(first,284) and not poll(first,285))
assert(logged(" parked") and not logged("blocked arrival"))
assert(Airspace.busy(home,285) and poll(third,285) and third.holding==home)
assert(poll(second,285) and second.approach==home and not second.holding)
assert(poll(third,325) and third.holding==home)

-- A pilot taking the assigned spot after an approach is issued should
-- switch to a free slot at home without a diversion.
reset()
local assigned=assert(launch(0))
takeoff(assigned,10)
assert(not next(assigned.stands))
home.playerParking={[2]=true}
returnAt(assigned,80)
assert(not assigned.stands[2] and assigned.stands[3])
home.playerParking=nil
home.occupied[3]=true
home.occupied[2]=true
assert(poll(assigned,90) and assigned.approach==home and assigned.stands[4])

-- Waiting for a heavy stand must not lock the runway for light traffic.
reset()
local waiting=assert(launch(0,1,true))
takeoff(waiting,10)
alternate.closed=true
for i=1,#HeavyStands[29] do home.occupied[100+i]=true end
returnAt(waiting,150)
assert(waiting.holding==home and not waiting.dest)
assert(launch(151))
home.occupied[101]=nil
assert(poll(waiting,160) and waiting.dest==home and waiting.holding==home)

-- During a long transit a player can take the reserved space. Recheck all
-- heavy stands on entering the terminal area and divert to an open airfield.
reset()
local remote=assert(launch(0,1,true))
takeoff(remote,10,1,90000)
local transit=returnAt(remote,150)
assert(not next(remote.stands))
assert(remote.dest==home and not remote.approach and transit[2].name=="RTB")
for i=1,#HeavyStands[29] do home.occupied[100+i]=true end
local inbound=remote.group.units[1]
inbound.p=point(c.x,c.z+50000,3900)
assert(poll(remote,160) and remote.approach==alternate and remote.parkingBase==alternate)
local divert=remote.group.ctrl.route
assert(divert[#divert].airdromeId==alternate.id)
alternate.closed=true
assert(poll(remote,170) and remote.holding and not remote.approach)
home.occupied[103]=nil
assert(poll(remote,180) and remote.approach==home and remote.stands[103])
print("PASS: player traffic, departure intervals, stalls, parking, stacked arrivals and diversion")
