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

AirOps=module("AirOps")
local Patrol,Awacs=module("Patrol"),module("Awacs")
AirOps.init(fields)
Patrol.init(fields)
Awacs.init()
-- Both sides start one AWACS and both tanker variants immediately, all cold.
local expected={[29]={["E-3A"]=1,KC135MPRS=1,["KC-135"]=1},
                [12]={["A-50"]=1,["IL-78M"]=1,["KC-135"]=1}}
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
assert(not next(expected[29]) and not next(expected[12]))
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
    assert(f.size==2 and f.airCount==0 and f.phase=="冷启动")
    assert(f.group.data.units[1].parking~=f.group.data.units[2].parking)
    if site.id==22 then assert(f.group.data.units[1].parking==6 and f.group.data.units[2].parking==10) end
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
print("PASS: 21 cold-start pairs, 6 support tracks, taxi/join, diversion, tanker and AWACS handover")

