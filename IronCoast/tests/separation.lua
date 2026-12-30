-- Lua 5.1, from IronCoast. DCS coordinates, velocities and sim time.
Sectors=dofile("data/airspace.lua")
local Airspace=dofile("tests/source.lua").module("Airspace")
local function point(x,z) return {x=x,y=0,z=z or 0} end
local function unit(x,vx)
    local u={p=point(x),v=point(vx),alive=true,air=true}
    function u:getPoint() return self.p end
    function u:getVelocity() return self.v end
    function u:inAir() return self.air end
    function u:getLife() return 100 end
    function u:isExist() return self.alive end
    return u
end
local players,roster={},{}
coalition={side={BLUE=2},getPlayers=function() return players end}
AirTasking={active=function() return pairs(roster) end}
local s={owner=2,base={}}
function s.base:getParking() return {} end
function s.base:getRunways()
    return {{position=point(0),course=0,length=3000,width=45},
        {position=point(5000,5000),course=-math.pi/2,length=2500,width=45}}
end
local jet={kind="F-16C_50"}
local awacs={kind="E-3A",big=true}
local tanker={kind="KC-135",big=true}
local function busy(t,nextFlight) return Airspace.busy(s,t,nil,nextFlight) end
local function lift(f,u,t,m)
    Airspace.liftoff(s,f,m or {},u,t)
end
Airspace.init(s)
assert(Airspace.onRunway(s,point(0)) and not Airspace.onRunway(s,point(0,100)))
assert(Airspace.onRunway(s,point(5000,6000)) and not Airspace.onRunway(s,point(5000,6500)))
local player=unit(5000,0)
player.air,player.p=false,point(5000,6000)
players={player}
assert(Airspace.playerTraffic(s)=="玩家占用跑道")
players={}

-- A dormant group never locks the runway. An arrival queued without an
-- approach clearance keeps priority over new activations.
local staged={staged=true,base=s,name="reserve"}
local inbound={holding=s,dest=s,queueNo=1}
roster[staged]=true
assert(not busy(0,jet))
roster[inbound]=true
assert(busy(0,staged)=="进场等待" and not Airspace.busy(s,0,inbound))
roster={}

-- Formation clearance covers every member in either direction. Crossing
-- 6000 ft from the takeoff threshold needs no generic 60-second timer.
for _,sign in ipairs({1,-1}) do
    Airspace.init(s)
    local pair={base=s,kind="F-15C",name="pair"}
    roster[pair]=true
    lift(pair,unit(sign*2000,sign*95),10)
    assert(busy(80,jet)=="离场 pair")
    local wing=unit(sign*328,sign*90)
    lift(pair,wing,85)
    pair.departed=true
    assert(busy(85,jet)=="前机离场间距不足")
    wing.p=point(sign*329)
    assert(not busy(86,jet) and #s.departures==0)
    roster[pair]=nil
end
-- An unknown direction cannot use a 6000 ft reduction.
lift(jet,unit(1501,0),90)
assert(not busy(90,jet))
local slow=unit(1450,0)
lift(jet,slow,95)
assert(busy(95,jet))
slow.alive=false
assert(not busy(96,jet))

-- First fast on-strip observation, never a taxi or a transverse crossing.
local function runwayRoll(f,offset)
    local m={}
    Airspace.roll(s,f,m,point(-1300,200),5,point(20))
    Airspace.roll(s,f,m,point(-1300),10,point(1,24))
    Airspace.roll(s,f,m,point(-1500+offset),15,point(8))
    Airspace.roll(s,f,m,point(-1400+offset),20,point(25))
    Airspace.roll(s,f,m,point(-1100+offset),25,point(50))
    lift(f,unit(1700,90),35,m)
end
for _,kind in ipairs({"E-3A","A-50","IL-78M"}) do
    Airspace.init(s)
    runwayRoll({kind=kind,big=true},80)
    assert(busy(139,jet)=="尾流间隔剩余 1 秒" and busy(139,tanker))
    assert(not Airspace.busy(s,139,inbound))
    assert(not busy(140,awacs) and not busy(140,jet))
end
-- C->heavy is exempt, C->tactical is not. The tower shows the more
-- restrictive result when the next type is unknown.
for _,kind in ipairs({"KC-135","KC135MPRS"}) do
    Airspace.init(s)
    lift({kind=kind,big=true},unit(1900,90),15)
    assert(not busy(20,tanker) and not busy(20,awacs) and busy(20))
    assert(busy(134,jet) and not busy(135,jet))
end
-- Distinct wake records survive a loss and a later liftoff.
Airspace.init(s)
local lead=unit(1600,95)
lift(awacs,lead,5)
lead.alive=false
lift(tanker,unit(1800,95),20)
assert(busy(124,tanker) and not busy(125,tanker))
assert(busy(139,jet) and not busy(140,jet))
assert(not busy(200) and #s.departures==0)
-- On observed intermediate starts, measure 180 s from liftoff.
Airspace.init(s)
runwayRoll(awacs,650)
assert(busy(214,jet) and not busy(215,jet))
Airspace.init(s)
assert(not busy(0) and #s.departures==0)
runwayRoll(awacs,80)
assert(not busy(140,jet))
print("PASS: runway geometry, player occupancy, staged flights, formation and CWT departure intervals")
