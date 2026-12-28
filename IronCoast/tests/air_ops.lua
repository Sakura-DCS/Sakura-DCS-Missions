-- Run from IronCoast with Lua 5.1. DCS native controller and aircraft states are mocked.
local function module(name)
    return assert(loadstring(assert(io.open(name..".lua")):read("*a").."\nreturn "..name))()
end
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
AirfieldData={}
local spec=dofile("data/fields.lua")
local fields,byId={},{}
for i,s in pairs(spec) do
    local site={name="base"..i,label="test"..i,id=i,owner=s.owner=="BLUE" and 2 or 1,capacity=s.hangars}
    fields[s.rank],byId[i]=site,site
    AirfieldData[i]={length_m=2800}
    local pos={x=-315000+12000*(i-29),z=896000,y=500}
    site.base={
        getCoalition=function() return site.owner end,
        getPoint=function() return pos end,
        getParking=function()
            local p={}
            for j=0,12 do p[j+1]={Term_Index=j,Term_Type=104,vTerminalPos={x=pos.x+60*j,y=500,z=pos.z}} end
            return p
        end
    }
end

function coalition.addGroup(nation,cat,data)
    local ctrl={options={},commands={}}
    function ctrl:setCommand(cmd) self.commands[#self.commands+1]=cmd end
    function ctrl:setTask(task) self.task=task end
    function ctrl:setOption(id,v) self.options[id]=v end
    function ctrl:setOnOff(v) self.on=v end
    local g={data=data,ctrl=ctrl,units={},alive=true}
    function g:getController() return ctrl end
    function g:isExist() return g.alive end
    function g:getUnits() return g.units end
    function g:destroy() self.alive=false end
    for _,row in ipairs(data.units) do
        assert(row.skill=="High" and row.speed==0 and row.parking~=nil)
        local u={air=false,fuel=1,speed=0,point={x=row.x,y=row.alt,z=row.y}}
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
local Patrol,Awacs=module("Patrol"),module("Awacs")
AirOps.init(fields)
Patrol.init(fields)
Awacs.init(fields)
-- Both sides start one AWACS and both tanker variants immediately, all cold.
local expected={[29]={KC135MPRS=1,["KC-135"]=1},
                [12]={["IL-78M"]=1,["KC-135"]=1},
                [30]={["E-3A"]=1},[19]={["A-50"]=1}}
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
    local types=expected[g.data.route.points[1].airdromeId]
    local kind=g.data.units[1].type
    assert(#g.data.units==1 and types[kind]==1)
    checkDeparture(g,g.data.task=="AWACS")
    types[kind]=nil
end
for _,types in pairs(expected) do assert(not next(types)) end
local function tick(t)
    now=t
    Awacs.update(t)
    for _,site in ipairs(fields) do Patrol.update(site,t) end
    assert(#warnings==0,table.concat(warnings,"\n"))
end
tick(0)
assert(#groups==27 and Awacs.count(true)=="2/0/0" and Awacs.count(false)=="4/0/0")
local occupied={}
for _,g in ipairs(groups) do
    local base=g.data.route.points[1].airdromeId
    for _,unit in ipairs(g.data.units) do
        local key=base.."/"..unit.parking
        assert(not occupied[key],key)
        occupied[key]=true
    end
end
for _,t in ipairs({35,75,150}) do tick(t) end
assert(#groups==27)
local seen={}
for _,site in ipairs(fields) do
    local f=site.patrol
    assert(f.size==site.capSize and f.airCount==0 and f.phase=="冷启动")
    if f.size==2 then assert(f.group.data.units[1].parking~=f.group.data.units[2].parking) end
    if site.id==22 then assert(f.group.data.units[1].parking==6) end
    if site.owner==2 then
        assert(not seen[f.orbit.params.altitude])
        seen[f.orbit.params.altitude]=true
    end
    f.group.units[1].speed=8
end
tick(160)
local cap=byId[30].patrol
assert(cap.phase=="滑行")
cap.group.units[1].air=true
tick(165)
assert(cap.phase=="分批离地")
local function station(g)
    local p=g.data.route.points[3]
    for _,u in pairs(g.units) do u.air=true; u.point={x=p.x,z=p.y,y=p.alt} end
end
for _,g in ipairs(groups) do station(g) end
tick(300)
assert(Awacs.count(true)=="2/2/2" and Awacs.count(false)=="4/4/4")
assert(cap.phase=="巡逻" and cap.joined)
local tanker
for _,g in ipairs(groups) do
    if g.data.task=="Refueling" then
        assert(g.ctrl.task.params.tasks[1].id=="Tanker")
        assert(g.ctrl.commands[1].id=="ActivateBeacon")
        if g.data.frequency==253 then tanker=g end
    elseif g.data.task=="AWACS" then
        assert(g.ctrl.task.params.tasks[1].id=="AWACS")
    end
end
assert(tanker.ctrl.commands[1].params.channel==41)
cap.group.units[2].fuel=0.20
byId[30].closed=true
tick(305)
assert(cap.reason and cap.dest~=byId[30] and cap.dest.owner==2)
assert(cap.group.ctrl.options[36]==3)
assert(cap.group.ctrl.task.params.route.points[2].type=="Land")
tanker.units[1].fuel=0.44
tick(315)
assert(#groups==28 and tanker.ctrl.task.id=="ComboTask")
assert(groups[28].data.route.points[3].alt==6096+610)
station(groups[28])
tick(600)
assert(tanker.ctrl.task.id=="Mission" and tanker.ctrl.commands[2].id=="DeactivateBeacon")
assert(groups[28].ctrl.commands[1].params.channel==41)
tick(9900)
local relief=groups[29]
assert(relief.data.task=="AWACS" and groups[1].ctrl.task.id=="ComboTask")
checkDeparture(relief,false)
station(relief)
tick(9910)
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
AirOps.init(sector)
Awacs=module("Awacs")
Awacs.init(sector)
local blue,red=groups[1],groups[2]
assert(red.data.route.points[1].airdromeId==28)
local first=blue.data.route.points[1].airdromeId
assert(byId[first].owner==2)
for _,g in ipairs({blue,red}) do
    local a,b=g.data.route.points[3],g.data.route.points[4]
    local center={x=(a.x+b.x)/2,z=(a.y+b.y)/2}
    local target=byId[g==blue and 32 or 29].base:getPoint()
    local range=AirOps.distance(center,target)
    assert(range>180000 and range<250000)
    assert(math.abs(math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)-58000)<1)
    station(g)
end
Awacs.update(10)
local original=red.ctrl.task
byId[25].nearby=1
Awacs.update(60)
assert(red.ctrl.task==original)
byId[first].closed=true
blue.units[1].fuel=0.45
Awacs.update(100)
local nextBlue=groups[7]
assert(nextBlue.data.route.points[1].airdromeId~=first)
checkDeparture(nextBlue,false)
local blocked=byId[nextBlue.data.route.points[1].airdromeId]
blocked.closed=true
Awacs.update(110)
assert(not nextBlue.alive)
nextBlue=groups[8]
local alternate=nextBlue.data.route.points[1].airdromeId
assert(alternate~=first and alternate~=blocked.id)
checkDeparture(nextBlue,false)
station(nextBlue)
Awacs.update(190)
assert(red.ctrl.task~=original and blue.ctrl.task.id=="ComboTask")
assert(nextBlue.ctrl.task.id=="Orbit" and nextBlue.ctrl.task.params.altitude==9754)
local leg=nextBlue.ctrl.task.params.point
nextBlue.units[1].point={x=leg.x,y=9754,z=leg.y}
Awacs.update(195)
assert(nextBlue.ctrl.task.id=="ComboTask" and blue.ctrl.task.id=="Mission")
local old=red.ctrl.task
byId[25].owner,byId[25].nearby=2,nil
Awacs.update(390)
assert(red.ctrl.task~=old and #warnings==0,table.concat(warnings,"\n"))
print("PASS: eastern coverage, closed field fallback, live rerouting, silent relief and capture")


-- Stress the planner with spare stands and hangars on both sides.
now,groups,warnings=0,{},{}
AirTasking=module("AirTasking")
-- High-capacity regression profile. Exercise all 21 fields and every type.
for _,limit in pairs(AirTasking.limits) do
    limit.cap,limit.sweep,limit.attack=22,28,16
end
AirOps=module("AirOps")
Patrol=module("Patrol")
for _,s in ipairs(fields) do
    s.closed,s.patrol,s.nextLaunch,s.capacity,s.nearby=false,nil,0,24,nil
    s.owner=spec[s.id].owner=="BLUE" and 2 or 1
    local p=s.base:getPoint()
    p.x,p.z=12000*s.id,0
end
AirOps.init(fields)
Patrol.init(fields)
for side=1,2 do
    for i=1,6 do AirTasking.register({owner=side,role="Support",size=1}) end
    assert(AirTasking.room(side,"Support")==0)
end
for _,s in ipairs(fields) do Patrol.update(s,now) end
assert(AirTasking.count(1).CAP==22 and AirTasking.count(2).CAP==6)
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
Patrol.update(byId[29],100)
assert(#AirTasking.picture(2)==1 and #AirTasking.picture(1)==0)
Patrol.sorties(179)
assert(#groups==21)
Patrol.sorties(180)
assert(groups[23].data.name:find("Intercept") and groups[23].data.route.points[1].airdromeId~=29)
contact.type=false
now=now+0.01
assert(#AirTasking.picture(2)==0)
coalition.getGroups=nil
for t=210,1800,30 do
    now=t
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
    local zone=data.route.points[2].task.params.tasks[2]
    local ground=role=="Strike" or role=="Watch"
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
Patrol.sorties(1805)
assert(strike.ctrl.task.id=="Mission" and watch.ctrl.task.id=="Mission")
strike:destroy()
watch:destroy()
Patrol.sorties(1810)
assert(AirTasking.count(1).total+AirTasking.count(2).total==96)
print("PASS: independent 50-aircraft caps, datalinks, threat interception, concurrent tasks, ammunition and release")

-- Shipping profile. Reserve capacity must never create parked DCS units.
now,groups,warnings=0,{},{}
AirTasking=module("AirTasking")
AirOps=module("AirOps")
Awacs=module("Awacs")
Patrol=module("Patrol")
for _,s in ipairs(fields) do
    s.patrol,s.nextLaunch,s.capacity,s.closed=nil,0,spec[s.id].hangars,false
end
AirOps.init(fields)
Patrol.init(fields)
Awacs.init(fields)
tick(0)
assert(#groups==10)
for side=1,2 do
    local n=AirTasking.count(side)
    assert(n.total==5 and n.reserve==45 and n.airborne==0 and n.CAP==2)
end
for t=30,600,30 do
    tick(t)
    Patrol.sorties(t)
end
for side=1,2 do
    local n=AirTasking.count(side)
    assert(n.total==9 and n.reserve==41 and n.air==4 and n.ground==2 and n.support==3,Patrol.report(side,true))
    assert(AirTasking.room(side,"Sweep")==0 and AirTasking.room(side,"Intercept")==2)
end
local capSite
for _,s in ipairs(fields) do if s.owner==2 and s.patrol then capSite=s end end
local previous=capSite.patrol.group
previous:destroy()
tick(605)
assert(not capSite.patrol and AirTasking.count(2).servicing==1)
tick(610)
assert(capSite.patrol and capSite.patrol.group~=previous)
local n=AirTasking.count(2)
assert(n.total==9 and n.reserve==40 and n.servicing==1)
now=906
assert(AirTasking.count(2).reserve==41)
local awacs=groups[1]
assert(awacs.data.units[1].type=="E-3A")
awacs:destroy()
tick(910)
assert(AirTasking.count(2).support==3 and AirTasking.count(2).servicing==1)
assert(groups[#groups].data.units[1].type=="E-3A")
local ship=dofile("data/USA-ship.lua").group[1]
local cmds=ship.route.points[1].task.params.tasks
for i,id in ipairs({"ActivateBeacon","ActivateICLS","ActivateLink4","ActivateACLS"}) do
    local action=cmds[i].params.action
    assert(action.id==id and action.params.unitId==ship.units[1].unitId)
end
assert(cmds[3].params.action.params.frequency==331000000)
print("PASS: default 9 active / 41 reserve per side, cold replacements, recovery, CVN-74 Link 4 and ACLS")
