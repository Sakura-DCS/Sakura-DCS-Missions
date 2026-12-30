-- Run from IronCoast with Lua 5.1. DCS native controller and aircraft states are mocked.
local module=dofile("tests/source.lua").module
local now,groups,warnings = 0,{},{}
timer={getTime=function() return now end}
env={info=function() end,warning=function(s) warnings[#warnings+1]=s end}
trigger={action={outTextForCoalition=function() end}}
atmosphere={getWind=function() return {x=0,z=0} end}
land={getHeight=function() return 150 end}
Group={Category={AIRPLANE=0}}
country={id={USA=2,RUSSIA=0,CJTF_RED=81}}
coalition={side={BLUE=2,RED=1}}
HeavyStands=dofile("data/stands.lua")
RadioPlan=dofile("data/radios.lua")
Sectors=dofile("data/airspace.lua")
Airspace=module("Airspace")
AirfieldData={}
local spec=dofile("data/fields.lua")
-- Synthetic stress case: three blue bases must handle six fighters,
-- staggered support departures and diversions when two bases close.
for id,s in pairs(spec) do s.owner=id>=29 and id<=31 and "BLUE" or "RED" end
local fields,byId={},{}
for i,s in pairs(spec) do
    local site={name="base"..i,label="test"..i,id=i,owner=s.owner=="BLUE" and 2 or 1}
    fields[s.rank],byId[i]=site,site
    AirfieldData[i]={length_m=2800}
    local pos={x=-315000+12000*(i-29),z=896000,y=500}
    site.base={
        getCoalition=function() return site.owner end,
        getPoint=function() return pos end,
        getRunways=function() return {{course=0,position=pos,length=2800,width=45}} end,
        getParking=function()
            local p={}
            -- The mock apron must be clear of the runway. Offer a shelter
            -- beyond the first open stands at one of the patrol bases.
            for j=0,12 do
                p[j+1]={Term_Index=j,Term_Type=i==30 and j==12 and 68 or 104,
                    vTerminalPos={x=pos.x+60*j,y=500,z=pos.z+150}}
            end
            for _,xy in ipairs(HeavyStands[i]) do
                p[#p+1]={Term_Index=100+#p,Term_Type=104,vTerminalPos={x=xy[1],y=500,z=xy[2]}}
            end
            -- Runway starts and helicopter pads do not add fixed-wing capacity.
            p[#p+1]={Term_Index=90,Term_Type=16,vTerminalPos=pos}
            p[#p+1]={Term_Index=91,Term_Type=40,vTerminalPos={x=pos.x,y=500,z=pos.z-150}}
            return p
        end
    }
end

local function initAirfields(sites)
    AirOps.init(sites)
    for _,s in ipairs(sites) do
        -- Airspace indexes the native apron by terminal ID, including zero.
        local capacity=0
        for _ in pairs(s.apron) do capacity=capacity+1 end
        assert(capacity==13+#HeavyStands[s.id] and not s.apron[90] and not s.apron[91])
        s.capacity=capacity
    end
end

function coalition.addGroup(nation,cat,data)
    assert(data.uncontrolled and not data.lateActivation)
    local ctrl={options={},commands={}}
    local g={data=data,ctrl=ctrl,units={},alive=true,born=now}
    function ctrl:setCommand(cmd)
        if cmd.id=="Start" then
            assert(g.alive and not g.started and #self.commands==0 and type(cmd.params)=="table")
            g.started=now
        end
        assert(g.started)
        self.commands[#self.commands+1]=cmd
    end
    function ctrl:setTask(task) assert(g.started); self.task=task end
    function ctrl:setOption(id,v) assert(g.started); self.options[id]=v end
    function g:getController() assert(now>=self.born+5); return ctrl end
    function g:isExist() return g.alive end
    function g:getUnits() return g.units end
    function g:destroy() self.alive=false end
    for _,row in ipairs(data.units) do
        assert(row.skill=="High" and row.speed==0 and row.parking~=nil)
        assert(row.parking_landing==nil)
        local u={air=false,fuel=1,speed=0,point={x=row.x,y=row.alt,z=row.y}}
        function u:getName() return row.name end
        function u:getFuel() return self.fuel end
        function u:getVelocity() return {x=self.speed,y=0,z=0} end
        function u:getPoint() return self.point end
        function u:inAir() return self.air end
        function u:isExist() return g.alive end
        function u:getLife0() return 1 end
        function u:getLife() return 1 end
        g.units[#g.units+1]=u
    end
    local dep=data.route.points[1]
    assert(dep.type=="TakeOffParking" and dep.action=="From Parking Area" and dep.airdromeId)
    assert(dep.task.params.tasks[1].params.action.params.name==6)
    local points=data.route.points
    assert(points[2].name=="DEP-CLIMB" and points[3].name=="DEP-EXIT")
    assert(points[2].alt<points[3].alt and points[3].alt<points[4].alt)
    local opts=dep.task.params.tasks
    assert(opts[4].params.action.params.value==0 and opts[5].params.action.params.value==false)
    assert(points[4].task.params.tasks[1].params.pattern=="Race-Track")
    if data.task=="CAP" then
        local a,b=points[4],points[5]
        local c=byId[dep.airdromeId].base:getPoint()
        assert(math.abs(math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)-42000)<1)
        if dep.airdromeId>=29 and dep.airdromeId<=31 and byId[dep.airdromeId].owner==2 then
            for _,wp in ipairs({a,b}) do
                assert(wp.y<c.z and wp.x>c.x)
                assert(AirOps.distance(c,{x=wp.x,z=wp.y})<75000)
            end
        else
            assert(math.abs(AirOps.distance(c,{x=(a.x+b.x)/2,z=(a.y+b.y)/2})-42000)<1)
        end
    end
    groups[#groups+1]=g
    return g
end

AirTasking=module("AirTasking")
-- High-capacity regression profile. Exercise all 21 fields and every type.
for _,limit in pairs(AirTasking.limits) do
    limit.cap,limit.sweep,limit.attack=22,28,16
end
AirLoads=module("AirLoads")
AirOps=module("AirOps")
AirfieldData[29].x,AirfieldData[29].z=-315671,896630
local Patrol,Awacs=module("Patrol"),module("Awacs")
initAirfields(fields)
Patrol.init(fields)
Awacs.init(fields)
-- Never teleport a parked AI onto its orbit before the controller starts it.
local function station(g)
    assert(g.alive and g.started and g.ctrl.commands[1].id=="Start",g.data.name)
    local p=g.data.route.points[4]
    for _,u in pairs(g.units) do u.air=true; u.point={x=p.x,z=p.y,y=p.alt} end
end
local function supportTick(t)
    now=t
    Awacs.update(t)
    assert(#warnings==0,table.concat(warnings,"\n"))
end
local function tick(t)
    supportTick(t)
    for _,site in ipairs(fields) do Patrol.update(site,t) end
    assert(#warnings==0,table.concat(warnings,"\n"))
end
local function checkDeparture(g,radar)
    local awacs,search,frequency,link=false,false,false,false
    for i,t in ipairs(g.data.route.points[1].task.params.tasks) do
        assert(t.number==i and t.id~="Orbit" and t.id~="Tanker")
        if t.id=="AWACS" then awacs=true end
        local a=t.params.action
        if a and a.id=="Option" and a.params.name==3 and a.params.value==3 then search=true end
        if a and a.id=="SetFrequency" then frequency=a.params.frequency==g.data.frequency*1000000 end
        if a and a.id=="EPLRS" then link=a.params.value end
    end
    assert(awacs==radar and search==radar and frequency==radar)
    assert(link==(radar and g.data.units[1].type=="E-3A"))
end
assert(now==0 and #groups==6)
for _,g in ipairs(groups) do
    local base=g.data.route.points[1].airdromeId
    if g.data.task=="Refueling" then assert(base==29 or base==12) end
    checkDeparture(g,g.data.task=="AWACS")
end
tick(0)
assert(#groups==27 and Awacs.count(true)=="2/0/0" and Awacs.count(false)=="4/0/0")
tick(4)
for _,g in ipairs(groups) do assert(not g.started and #g.ctrl.commands==0) end
for _,site in ipairs(fields) do assert(site.patrol.staged and site.patrol.phase=="冷机待命") end
tick(5)
local firstRelease={}
for _,g in ipairs(groups) do
    if g.started then
        local id=g.data.route.points[1].airdromeId
        assert(g.started==5 and not firstRelease[id])
        firstRelease[id]=g
    end
end
for _,site in ipairs(fields) do assert(firstRelease[site.id]) end
for i=1,4 do assert(groups[i].started==5) end
for i=5,6 do assert(not groups[i].started and groups[i].data.units[1].type=="KC-135") end
tick(30)
assert(#groups==27 and not groups[5].started and not groups[6].started)
for i=1,4 do station(groups[i]) end
tick(40)
-- The C follower can follow a clear C departure. The counterpart behind
-- an IL-78M (D) waits for wake separation. Both precede the local patrol.
assert(groups[5].started==40 and not groups[6].started)
tick(159)
assert(not groups[6].started and not byId[12].patrol.started and not byId[29].patrol.started)
tick(160)
assert(groups[6].started==160 and not byId[12].patrol.started)
for i=5,6 do station(groups[i]) end
tick(175)
tick(294)
assert(not byId[12].patrol.started and not byId[29].patrol.started)
tick(300)
assert(#groups==27)
local occupied={}
for _,g in ipairs(groups) do
    local base=g.data.route.points[1].airdromeId
    for _,unit in ipairs(g.data.units) do
        local key=base.."/"..unit.parking
        assert(not occupied[key],key)
        occupied[key]=true
    end
end
local seen={}
for _,site in ipairs(fields) do
    local f=site.patrol
    assert(f.size==site.capSize and f.airCount==0 and f.phase=="冷启动")
    if f.size==2 then assert(f.group.data.units[1].parking~=f.group.data.units[2].parking) end
    if site.id==22 then assert(f.group.data.units[1].parking==0) end
    if site.id==30 then assert(f.group.data.units[1].parking==12) end
    if site.owner==2 then
        assert(not seen[f.orbit.params.altitude])
        seen[f.orbit.params.altitude]=true
    end
    f.group.units[1].speed=8
end
tick(310)
local cap=byId[30].patrol
assert(cap.phase=="滑行")
cap.group.units[1].air=true
tick(315)
assert(cap.phase=="分批离地")
for _,g in ipairs(groups) do station(g) end
tick(320)
assert(Awacs.count(true)=="2/2/2" and Awacs.count(false)=="4/4/4")
assert(cap.phase=="巡逻" and cap.joined)
local tanker
for _,g in ipairs(groups) do
    if g.data.task=="Refueling" then
        assert(g.ctrl.task.params.tasks[1].id=="Tanker")
        assert(g.ctrl.commands[2].id=="ActivateBeacon")
        if g.data.frequency==RadioPlan.drogue.blue then tanker=g end
    elseif g.data.task=="AWACS" then
        assert(g.ctrl.task.params.tasks[1].id=="AWACS")
    end
end
assert(tanker.ctrl.commands[2].params.channel==41)
cap.group.units[2].fuel=0.20
byId[30].closed=true
tick(405)
assert(cap.reason and cap.dest~=byId[30] and cap.dest.owner==2)
assert(cap.group.ctrl.options[36]==0)
local arrival=cap.group.ctrl.task.params.route.points
assert(arrival[#arrival].type=="Land" and arrival[#arrival-1].name=="ARR-INTERCEPT")
assert(arrival[#arrival-2].name=="ARR-INITIAL" and arrival[#arrival-2].alt>=arrival[#arrival-1].alt)
for i,u in ipairs(cap.group.units) do u.air=false; u.speed=0; u.point=cap.dest.apron[i] end
tick(410)
tick(475)
assert(not cap.group.alive)
tanker.units[1].fuel=0.56
tick(510)
assert(#groups==27)
tanker.units[1].fuel=0.55
tick(515)
assert(#groups==28 and tanker.ctrl.task.id=="ComboTask")
assert(groups[28].data.route.points[4].alt==6096+610)
tanker.units[1].fuel=0.47
tick(525)
assert(not groups[28].started and not groups[28].ctrl.task and #groups[28].ctrl.commands==0)
tanker.units[1].fuel=0.46
tick(530)
assert(groups[28].started==530 and #groups[28].ctrl.commands==1)
station(groups[28])
tick(600)
assert(tanker.ctrl.task.id=="Mission" and tanker.ctrl.commands[3].id=="DeactivateBeacon")
assert(groups[28].ctrl.commands[2].params.channel==41)
-- AWACS duty began at 40. A replacement parks ten minutes before the
-- 9600-second handover, then remains cold past the ground timeout.
byId[30].closed=false
supportTick(9039)
assert(Awacs.count(true)=="2/2/2")
local beforeRelief=#groups
supportTick(9040)
local relief=groups[beforeRelief+1]
assert(relief.data.task=="AWACS" and groups[1].ctrl.task.id=="ComboTask")
checkDeparture(relief,false)
supportTick(9639)
assert(relief.alive and not relief.started and #relief.ctrl.commands==0)
supportTick(9640)
assert(relief.started==9640)
station(relief)
supportTick(9650)
assert(groups[1].ctrl.task.id=="Mission" and relief.ctrl.task.id=="ComboTask")
print("PASS: 21 cold-start patrols, 6 support tracks, taxi/join, diversion, tanker and AWACS handover")

-- A second mission with rounded Caucasus positions (metres). Only the
-- eastern sector is needed to test the switch from Beslan to Kutaisi.
local east={
    [29]={-315671,896630},[30]={-317828,895407},[31]={-319065,903149},
    [32]={-148590,843669},[28]={-83450,834462},[25]={-284887,683859},
    [12]={-55000,223000}
}
local sector={}
for _,s in ipairs(fields) do
    local xy=east[s.id]
    if xy then
        local p=s.base:getPoint()
        p.x,p.z=xy[1],xy[2]
        s.closed=false
        sector[#sector+1]=s
    end
end
now,groups=0,{}
AirTasking=module("AirTasking")
-- High-capacity regression profile. Exercise all 21 fields and every type.
for _,limit in pairs(AirTasking.limits) do
    limit.cap,limit.sweep,limit.attack=22,28,16
end
AirLoads=module("AirLoads")
AirOps=module("AirOps")
initAirfields(sector)
Awacs=module("Awacs")
Awacs.init(sector)
local blue,red=groups[1],groups[2]
assert(red.data.route.points[1].airdromeId==28)
local first=blue.data.route.points[1].airdromeId
assert(byId[first].owner==2)
supportTick(5)
for _,g in ipairs({blue,red}) do
    local a,b=g.data.route.points[4],g.data.route.points[5]
    local center={x=(a.x+b.x)/2,z=(a.y+b.y)/2}
    local target=byId[g==blue and 32 or 29].base:getPoint()
    local range=AirOps.distance(center,target)
    if g==blue then
        assert(center.x==-280671 and center.z==835630)
        assert(range>120000 and range<140000)
    else
        assert(range>180000 and range<250000)
    end
    assert(math.abs(math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)-58000)<1)
    station(g)
end
for i=3,#groups do if groups[i].started then station(groups[i]) end end
supportTick(10)
-- The E-3 now departs from the same base as both blue tankers.
assert(not groups[5].started)
local function launchTankers(t)
    supportTick(t)
    for _,g in ipairs(groups) do
        if g.alive and g.started and not g.units[1].air and g.data.task=="Refueling" then station(g) end
    end
end
local original=red.ctrl.task
byId[25].nearby=1
supportTick(60)
assert(red.ctrl.task==original)
byId[first].closed=true
blue.units[1].fuel=0.45
supportTick(100)
local function latestBlue()
    for i=#groups,1,-1 do
        if groups[i].data.units[1].type=="E-3A" then return groups[i] end
    end
end
local nextBlue=latestBlue()
assert(nextBlue.data.route.points[1].airdromeId~=first)
checkDeparture(nextBlue,false)
local blocked=byId[nextBlue.data.route.points[1].airdromeId]
blocked.closed=true
launchTankers(110)
assert(not nextBlue.alive and not nextBlue.started)
supportTick(140)
nextBlue=latestBlue()
local alternate=nextBlue.data.route.points[1].airdromeId
assert(alternate~=first and alternate~=blocked.id)
checkDeparture(nextBlue,false)
for t=145,155,5 do launchTankers(t) end
station(nextBlue)
supportTick(190)
assert(red.ctrl.task~=original and blue.ctrl.task.id=="ComboTask")
assert(nextBlue.ctrl.task.id=="Orbit" and nextBlue.ctrl.task.params.altitude==9754)
local leg=nextBlue.ctrl.task.params.point
local other=nextBlue.ctrl.task.params.point2
assert((leg.x+other.x)/2==-286671 and (leg.y+other.y)/2==813630)
nextBlue.units[1].point={x=leg.x,y=9754,z=leg.y}
supportTick(195)
assert(nextBlue.ctrl.task.id=="ComboTask" and blue.ctrl.task.id=="Mission")
local old=red.ctrl.task
byId[25].owner,byId[25].nearby=2,nil
supportTick(390)
assert(red.ctrl.task~=old and #warnings==0,table.concat(warnings,"\n"))
print("PASS: eastern coverage, closed field fallback, live rerouting, silent relief and capture")


-- Stress the planner with spare native stands on both sides.
now,groups,warnings=0,{},{}
AirTasking=module("AirTasking")
-- High-capacity regression profile. Exercise all 21 fields and every type.
for _,limit in pairs(AirTasking.limits) do
    limit.cap,limit.sweep,limit.attack=22,28,16
end
AirOps=module("AirOps")
Patrol=module("Patrol")
for _,s in ipairs(fields) do
    s.closed,s.patrol,s.nextLaunch,s.nearby=false,nil,0,nil
    s.owner=spec[s.id].owner=="BLUE" and 2 or 1
    local p=s.base:getPoint()
    p.x,p.z=12000*s.id,0
end
initAirfields(fields)
Patrol.init(fields)
for side=1,2 do
    for i=1,6 do AirTasking.register({owner=side,role="Support",size=1}) end
    assert(AirTasking.room(side,"Support")==0)
end
for _,s in ipairs(fields) do Patrol.update(s,now) end
assert(AirTasking.count(1).CAP==22 and AirTasking.count(2).CAP==6)
now=5
for _,s in ipairs(fields) do Patrol.update(s,now) end
local target={isExist=function() return true end,getCoalition=function() return 1 end,
    getDesc=function() return {category=0} end,inAir=function() return true end,
    getPoint=function() return byId[29].base:getPoint() end}
Controller={Detection={RADAR=4}}
Object={Category={WEAPON=2}}
Group.Category.HELICOPTER,Group.Category.GROUND,Group.Category.SHIP=1,2,3
function target:getCategory() return 1 end
function target:getID() return 7000 end
function target:getTypeName() return "Su-27" end
function target:getVelocity() return {x=0,z=100} end
local sensor=byId[29].patrol
function coalition.getGroups(side,cat)
    return side==2 and cat==0 and {sensor.group} or {}
end
function coalition.getPlayers() return {} end
station(sensor.group)
local contact={object=target,type=true,distance=true}
for _,u in ipairs(sensor.group.units) do
    function u:getCoalition() return 2 end
    function u:isActive() return true end
    function u:getID() return 12 end
    function u:getController() return {
        getDetectedTargets=function(_,method) assert(method==4); return {contact} end,
        isTargetDetected=function(_,o,method) return method==4 and o==target and contact.type end} end
end
now=100
for _,s in ipairs(fields) do
    station(s.patrol.group)
    Patrol.update(s,now)
end
assert(#AirTasking.picture(2)==1 and #AirTasking.picture(1)==0)
now=150
Patrol.sorties(now)
assert(#groups==23)
assert(groups[23].data.name:find("Intercept") and groups[23].data.route.points[1].airdromeId~=29)
now=179
Patrol.sorties(now)
assert(not groups[22].started and not groups[23].started)
now=180
Patrol.sorties(now)
assert(groups[22].started==180 and groups[23].started==180)
contact.type=false
now=now+0.01
assert(#AirTasking.picture(2)==0)
coalition.getGroups=nil
for t=210,900,30 do
    now=t
    for i=22,#groups do if groups[i].started then station(groups[i]) end end
    Patrol.sorties(t)
    for side=1,2 do
        local n=AirTasking.count(side)
        assert(n.air<=28 and n.ground<=16 and n.support<=6 and n.total<=50)
    end
end
assert(#warnings==0,table.concat(warnings,"\n"))
for side=1,2 do
    local n=AirTasking.count(side)
    print("AI",side,n.air,n.ground,n.support,n.total)
    assert(n.total==50 and AirTasking.room(side,"Strike")==0)
    assert(Patrol.report(side,true):find("50/50"))
end
local stns,ids,types,roles={},{},{},{}
local strike,watch
for _,g in ipairs(groups) do
    local data=g.data
    local role=data.name:match("^Coast%-(%a+)%-")
    roles[role]=true
    local zone=data.route.points[3].task.params.tasks[2]
    local ground=role=="Strike" or role=="Watch"
    local a,b=data.route.points[4],data.route.points[5]
    local length=math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)
    local expectedLength={CAP=42000,Watch=24000,Strike=18000,Sweep=40000,Intercept=40000}
    assert(math.abs(length-expectedLength[role])<1 and a.alt==b.alt)
    if role~="CAP" then assert(a.alt==(ground and 3200 or 8534)) end
    if role=="Watch" then
        local home=byId[data.route.points[1].airdromeId].base:getPoint()
        assert(math.abs(AirOps.distance(home,{x=(a.x+b.x)/2,z=(a.y+b.y)/2})-42000)<1)
    end
    if role=="Sweep" or role=="Intercept" then
        local opts,search={},{}
        for i,t in ipairs(data.route.points[1].task.params.tasks) do
            assert(t.number==i)
            local a=t.params.action
            if a and a.id=="Option" then opts[a.params.name]=a.params.value end
            if t.id=="EngageTargets" then search[t.params.targetTypes[1]]=t end
        end
        assert(not zone and opts[0]==1 and opts[3]==3 and opts[17]==true)
        assert(opts[18]==(role=="Sweep" and 0 or 2))
        assert(search.Planes.key=="FighterSweep" and search.Planes.params.maxDist==80000)
        assert(search.Planes.params.priority<search.Helicopters.params.priority)
    else
        assert(zone.id=="EngageTargetsInZone" and zone.params.targetTypes[1]==(ground and "Ground Units" or "Planes"))
    end
    if role=="Strike" then strike=g elseif role=="Watch" then watch=g end
    for i,u in ipairs(data.units) do
        types[u.type]=true
        assert(next(u.payload.pylons))
        if u.type=="F-16C_50" or u.type=="FA-18C_hornet" then
            local stn=u.AddPropAircraft.STN_L16
            assert(stn:match("^[0-7][0-7][0-7][0-7][0-7]$") and not stns[stn] and not ids[u.unitId])
            stns[stn],ids[u.unitId]=true,true
            local dl=u.datalinks.Link16
            for j,v in ipairs(data.units) do assert(dl.network.teamMembers[j].missionUnitId==v.unitId) end
            if u.type=="F-16C_50" then assert(dl.settings.flightLead==(i==1)) end
            local tasks=data.route.points[1].task.params.tasks
            assert(tasks[#tasks].params.action.id=="EPLRS")
        else assert(not u.datalinks) end
    end
end
assert(roles.CAP and roles.Sweep and roles.Strike and roles.Watch and roles.Intercept)
for _,pool in pairs(AirLoads.types) do
    for role,list in pairs(pool) do
        for _,kind in ipairs(list) do
            assert(next(AirLoads.payload(role,kind).pylons))
            assert(types[kind],kind)
        end
    end
end
for _,g in ipairs({strike,watch}) do
    station(g)
    for _,u in ipairs(g.units) do
        function u:getAmmo() return {{count=2,desc={category=1,missileCategory=1}}} end
    end
end
now=915
Patrol.sorties(now)
assert(strike.ctrl.task.id=="Mission" and watch.ctrl.task.id=="Mission")
strike:destroy()
watch:destroy()
now=920
Patrol.sorties(now)
assert(AirTasking.count(1).total+AirTasking.count(2).total==96)
print("PASS: independent 50-aircraft caps, datalinks, threat interception, concurrent tasks, ammunition and release")

-- Exercise the independent planner without a fixed fleet.
now,groups,warnings=0,{},{}
AirTasking=module("AirTasking")
AirOps=module("AirOps")
Awacs=module("Awacs")
Patrol=module("Patrol")
for _,s in ipairs(fields) do
    s.patrol,s.nextLaunch,s.closed=nil,0,false
end
initAirfields(fields)
Patrol.init(fields)
Awacs.init(fields)
tick(0)
assert(#groups==10)
for side=1,2 do
    local n=AirTasking.count(side)
    assert(n.total==5 and n.reserve==45 and n.airborne==0)
end
Patrol.sorties(0)
assert(#groups==12)
for _,g in ipairs(groups) do assert(not g.started) end
tick(5)
local cleared={}
for _,g in ipairs(groups) do
    if g.started then
        local id=g.data.route.points[1].airdromeId
        assert(not cleared[id])
        cleared[id]=true
    end
end
for t=30,600,30 do
    for _,g in ipairs(groups) do if g.started then station(g) end end
    tick(t)
    Patrol.sorties(t)
    if t<180 then
        for i=11,#groups do assert(not groups[i].started) end
    end
end
for side=1,2 do
    local n=AirTasking.count(side)
    assert(n.total==11 and n.airborne==9 and n.staged==2 and n.reserve==39 and n.air==6 and n.ground==2 and n.support==3,
        Patrol.report(side,true))
    assert(AirTasking.room(side,"Sweep")==0 and AirTasking.room(side,"Intercept")==0)
end
local capSite
for _,s in ipairs(fields) do if s.owner==2 and s.patrol then capSite=s end end
local previous=capSite.patrol.group
previous:destroy()
tick(605)
assert(not capSite.patrol and AirTasking.count(2).servicing==1)
tick(610)
assert(capSite.patrol and capSite.patrol.group~=previous and capSite.patrol.staged)
local n=AirTasking.count(2)
assert(n.total==11 and n.reserve==38 and n.servicing==1)
tick(615)
assert(capSite.patrol.group.started==615)
station(capSite.patrol.group)
tick(620)
now=906
assert(AirTasking.count(2).reserve==39)
local awacs=groups[1]
assert(awacs.data.units[1].type=="E-3A")
awacs:destroy()
tick(910)
assert(AirTasking.count(2).support==3 and AirTasking.count(2).servicing==1)
local replacement=groups[#groups]
assert(replacement.data.units[1].type=="E-3A" and not replacement.started)
tick(915)
assert(replacement.started==915)
-- Force a different response sector. A stale contact may not activate a
-- parked pair when player traffic clears, or create a second group.
local alert
for f in AirTasking.active() do
    if f.role=="Intercept" and f.owner==2 then alert=f end
end
assert(alert and alert.staged and not alert.group.started)
local backup
for _,s in ipairs(fields) do
    if s.owner==2 and s~=alert.base and s~=alert.target then backup=s end
end
local original=alert.group
station(replacement)
tick(920)
backup.base:getPoint().z=60000
local track={ground=false,pos=backup.base:getPoint()}
local visible=true
function AirTasking.picture(side) return side==2 and visible and {track} or {} end
alert.base.request={kind="离场",untilTime=1050}
now=1045
Patrol.sorties(now)
assert(alert.ticket and alert.staged and not original.started)
visible=false
now=1050
Patrol.sorties(now)
assert(not alert.ticket and alert.staged and not original.started)
visible=true
now=1055
Patrol.sorties(now)
assert(alert.group==original and original.started==1055 and alert.target==backup and alert.redirect)
station(original)
now=1060
Patrol.sorties(now)
assert(alert.airborne and alert.joined and not alert.redirect and original.ctrl.task.id=="Mission")
-- A remote incursion outside the standby pair's coverage should mobilise
-- the nearest eligible field, without exceeding the two-interceptor limit.
local distant
for f in AirTasking.active() do
    if f.role=="Intercept" and f.owner==1 then distant=f end
end
assert(distant and distant.staged and distant.base.id~=12 and distant.base.id~=13)
byId[12].base:getPoint().x=-800000
byId[13].base:getPoint().x=-720000
function AirTasking.picture(side)
    return side==1 and {{ground=false,pos=byId[12].base:getPoint()}} or {}
end
local parking=byId[13].base.getParking
byId[13].base.getParking=function() return {} end
now=1100
Patrol.sorties(now)
assert(distant.group.alive and distant.staged and AirTasking.count(1).Intercept==2)
byId[13].base.getParking=parking
now=1130
Patrol.sorties(now)
local localPair
for f in AirTasking.active() do
    if f.role=="Intercept" and f.owner==1 then localPair=f end
end
assert(not distant.group.alive and localPair and localPair.base.id==13 and localPair.staged)
assert(AirTasking.count(1).Intercept==2)
now=1135
Patrol.sorties(now)
assert(localPair.started==now and localPair.group==groups[#groups])
print("PASS: 9 airborne, 2 on cold alert, 39 reserve per side, contact recheck, replacements")
