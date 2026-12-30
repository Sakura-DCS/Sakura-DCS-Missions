-- Lua 5.1, run from IronCoast. Exercise the shipped fleet manifest and all
-- planners against an apron that really loses each occupied parking spot.
local function read(path)
    local file=assert(io.open(path))
    local src=file:read("*a")
    file:close()
    return src
end
local module=dofile("tests/source.lua").module
local now,groups,units,warnings=0,{},{},{}
local overflow=...=="overflow"
local delayed=...=="pending"
local relaunch=...=="relaunch"
local birth=delayed and 60 or 0
local returning,rebuilt
local tails={}
timer={getTime=function() return now end}
env={info=function() end,warning=function(msg) warnings[#warnings+1]=msg end}
trigger={action={outTextForCoalition=function() end}}
atmosphere={getWind=function() return {x=0,z=0} end}
land={getHeight=function() return 150 end}
Group={Category={AIRPLANE=0}}
country={id={USA=2,RUSSIA=0,CJTF_RED=81}}
coalition={side={BLUE=2,RED=1},getPlayers=function() return {} end}
FieldConfig=dofile("data/fields.lua")
HeavyStands=dofile("data/stands.lua")
RadioPlan=dofile("data/radios.lua")
Sectors=dofile("data/airspace.lua")
AirfieldData={}
local fields,byId={},{}
-- Conservative counts of fixed-wing stands at least 26 x 22 m in
-- tools/fieldwork/airports.py, including the actual heavy stand coordinates.
local capacity={[12]=68,[13]=39,[14]=34,[15]=49,[16]=20,[17]=3,[18]=50,
    [19]=19,[20]=5,[21]=31,[22]=8,[23]=64,[24]=26,[25]=46,[26]=28,
    [27]=15,[28]=39,[29]=70,[30]=5,[31]=81,[32]=5}
local function airfield(info)
    local id=info.id
    local spec=FieldConfig[id]
    local site={id=id,name=info.name,label=info.name,owner=coalition.side[spec.owner],
        capacity=capacity[id],players=0,base={},slots={},occupied={}}
    local center={x=info.x,y=info.elev_m,z=info.z}
    local angle=math.rad(tonumber(info.rwy:sub(1,2))*10)
    local dx,dz=math.cos(angle),math.sin(angle)
    local function stand(kind,x,z)
        local idx=#site.slots+1
        site.slots[idx]={Term_Index=idx,Term_Type=kind,vTerminalPos={x=x,y=center.y,z=z},fDistToRW=idx*50}
    end
    for _,p in ipairs(HeavyStands[id]) do stand(104,p[1],p[2]) end
    -- The light apron is synthetic. Keep its rows away from the real heavy
    -- stands, clear of the runway, and leave the fixture's full capacity.
    local i=0
    while #site.slots<capacity[id] do
        local along,right=(i%20-10)*50,400+math.floor(i/20)*70
        local x,z=center.x+dx*along-dz*right,center.z+dz*along+dx*right
        local clear=true
        for _,p in ipairs(HeavyStands[id]) do
            if (x-p[1])^2+(z-p[2])^2<80^2 then clear=false end
        end
        if clear then stand(delayed and id==30 and 100 or i%2==0 and 68 or 72,x,z) end
        i=i+1
    end
    function site.base:getPoint() return center end
    function site.base:getCoalition() return site.owner end
    function site.base:getRunways()
        return {{position=center,course=-angle,length=info.length_m,width=45}}
    end
    function site.base:getParking(free)
        local list={}
        if free and (now<birth or (overflow and id==30)) then return list end
        for idx,slot in ipairs(site.slots) do
            local u=site.occupied[idx]
            if not free or not u or not u:isExist() or u:inAir() then list[#list+1]=slot end
        end
        return list
    end
    fields[spec.rank],byId[id]=site,site
end
-- airfields.json is a flat array. Only read the scalar fields used here.
for record in read("airfields.json"):gmatch("%b{}") do
    local info={}
    for key,v in record:gmatch('"([%w_]+)"%s*:%s*([%-%.%d]+)') do info[key]=tonumber(v) end
    for key,v in record:gmatch('"([%w_]+)"%s*:%s*"([^"]*)"') do info[key]=v end
    AirfieldData[info.id]=info
    airfield(info)
end
assert(#fields==21)

local function signature(site,kind,size) return site.."/"..kind.."/"..size end
local expected,counts,parked={},{{n=0,groups=0},{n=0,groups=0}},{}
for side=1,2 do
    for _,entry in ipairs(Sectors.fleet[side]) do
        assert(byId[entry.site].owner==side)
        local key=signature(overflow and entry.site==30 and 29 or entry.site,entry.kind,entry.size)
        expected[key]=(expected[key] or 0)+1
    end
end
local started,firstStart={}
function coalition.addGroup(nation,category,data)
    assert(category==Group.Category.AIRPLANE and not groups[data.name],data.name)
    if now~=birth and relaunch then
        assert(now==675 and #data.units==2)
        assert(data.units[1].onboard_num=="225" and data.units[2].onboard_num=="226")
    elseif now~=birth then
        assert(returning and not rebuilt and #data.units==1)
        assert(data.units[1].onboard_num==returning.tail and data.units[1].type==returning.kind)
        rebuilt=data.units[1]
    end
    assert(data.uncontrolled and not data.lateActivation,data.name)
    local dep=data.route.points[1]
    assert(dep.type=="TakeOffParking" and dep.action=="From Parking Area")
    local site=assert(byId[dep.airdromeId])
    assert((nation==country.id.USA)==(site.owner==2))
    local kind=data.units[1].type
    if site.owner==2 and ((data.task=="CAP" and site.id>=29 and site.id<=31) or kind=="E-3A" or data.task=="Refueling") then
        local function cross(a,b,p)
            return (b.x-a.x)*(p.y-a.z)-(b.z-a.z)*(p.x-a.x)
        end
        local a,b,c=AirfieldData[29],AirfieldData[22],AirfieldData[32]
        for i=4,5 do
            local p=data.route.points[i]
            assert(cross(a,b,p)>0 and cross(b,c,p)>0 and cross(c,a,p)>0,data.name)
        end
    end
    local key=signature(site.id,kind,#data.units)
    assert((expected[key] or 0)>0,"unexpected allocation "..key)
    expected[key]=expected[key]-1
    local n=counts[site.owner]
    n.groups,n.n=n.groups+1,n.n+#data.units
    parked[site.id]=(parked[site.id] or 0)+#data.units
    local ctrl={}
    local g={units={},site=site,name=data.name}
    groups[g.name]=g
    function ctrl:setCommand(cmd)
        if cmd.id~="Start" then return end
        assert(now>=5 and groups[g.name]==g and not g.started)
        assert(not started[site.id],"concurrent departures at "..site.name)
        firstStart=firstStart or g
        started[site.id],g.started=g,now
    end
    function ctrl:setOption() end
    function ctrl:setTask() end
    function g:getController() return ctrl end
    function g:getUnits() return self.units end
    function g:getName() return self.name end
    function g:isExist() return true end
    function g:destroy() error("unexpected group removal "..self.name) end
    for _,row in ipairs(data.units) do
        if now==birth then assert(not tails[row.onboard_num]); tails[row.onboard_num]=true end
        assert(row.skill=="High" and row.type==kind and row.speed==0 and not units[row.name])
        local slot=assert(site.slots[row.parking])
        local p=slot.vTerminalPos
        assert(row.x==p.x and row.y==p.z and row.parking_landing==nil)
        assert(not site.occupied[row.parking],"double booking at "..site.name)
        if Sectors.separation.cwt[kind] then assert(slot.Term_Type==104) end
        local u={name=row.name,p=p,air=false}
        function u:getName() return self.name end
        function u:getTypeName() return kind end
        function u:isExist() return true end
        function u:getLife() return 1 end
        function u:getLife0() return 1 end
        function u:getFuel() return 1 end
        function u:getPoint() return self.p end
        function u:getVelocity() return {x=0,y=0,z=0} end
        function u:inAir() return self.air end
        function u:destroy() error("unexpected airframe removal "..self.name) end
        g.units[#g.units+1],units[row.name],site.occupied[row.parking]=u,u,u
    end
    return g
end

AirTasking=module("AirTasking")
Airspace=module("Airspace")
AirOps=module("AirOps")
AirLoads=module("AirLoads")
Patrol=module("Patrol")
Awacs=module("Awacs")
Fleet=module("Fleet")
AirOps.init(fields)
Patrol.init(fields)
Fleet.init(fields)
Awacs.init(fields)
local function tick(t)
    now=t
    Fleet.update(now)
    Patrol.training(now)
    Awacs.update(now)
    for _,site in ipairs(fields) do Patrol.update(site,now) end
    Patrol.sorties(now)
    assert(#warnings==0,table.concat(warnings,"\n"))
end
tick(0)
local report=Awacs.tankers(2)
assert(report:find("以西 134 km、以北 52 km",1,true))
assert(report:find("以西 134 km、以北 22 km",1,true))
if delayed then
    tick(30)
    tick(55)
    assert(not next(groups) and not next(started))
    for side=1,2 do
        local stats=Fleet.stats(side)
        assert(stats.pending==50 and stats.parked==0 and stats.lost==0)
    end
    tick(birth)
end
assert(not next(started))
for key,remaining in pairs(expected) do assert(remaining==0,"missing allocation "..key) end
for side=1,2 do
    local stats=Fleet.stats(side)
    assert(counts[side].groups==37 and counts[side].n==50)
    assert(stats.total==50 and stats.parked==50 and stats.lost==0 and stats.pending==0 and stats.service==0)
end
if overflow then
    assert(parked[29]==16 and not parked[30] and parked[31]==10)
    assert(byId[32].patrol and byId[18].patrol and byId[30].capSize==0)
    print("PASS: native overflow to the nearest friendly airport with all 100 airframes preserved")
    return
end
assert(parked[29]==14 and parked[30]==2 and parked[31]==10)
if delayed then
    assert(byId[30].nativeCapacity==5 and not next(byId[30].shelters))
    print("PASS: no forced spawns or losses while full, all 100 placed on retry including small shelters")
    return
end
for _,site in ipairs(fields) do
    assert(#site.base:getParking(true)==capacity[site.id]-(parked[site.id] or 0))
end
local pair=assert(Fleet.training())
assert(pair.count==2 and pair.base.id==29 and pair.kind=="FA-18C_hornet")
assert(pair.frames[pair.group.units[1].name].tail=="225" and pair.frames[pair.group.units[2].name].tail=="226")
assert(Fleet.pick(pair.base,"Sweep",2,pair.kind)~=pair and Fleet.pick(pair.base,"Intercept",2,pair.kind)~=pair)
tick(5)
assert(firstStart==pair.group and started[29]==pair.group and pair.started==5)
local active=AirTasking.count(2)
assert(active.training==2 and active.Sweep+AirTasking.room(2,"Sweep")==2)
local airborne={0,0}
for id,g in pairs(started) do
    assert(g.started==5 and g.site==byId[id])
    local center=g.site.base:getPoint()
    airborne[g.site.owner]=airborne[g.site.owner]+#g.units
    for _,u in ipairs(g.units) do
        u.air,u.p=true,{x=center.x+12000,y=center.y+1800,z=center.z+8000}
    end
end
assert(airborne[1]>0 and airborne[2]>0)
if relaunch then
    -- Retain the same two airframes. Leave an older AWACS request in the queue.
    local s=pair.base
    local waiting
    for f in AirTasking.active() do
        if f.base==s and f.radar and f.ticket then waiting=f end
    end
    assert(waiting and waiting.staged)
    local function priority(t)
        now=t
        Fleet.update(t)
        Patrol.training(t)
    end
    priority(10)
    assert(pair.joined and pair.airCount==2)
    for _,u in ipairs(pair.group.units) do
        u.air,u.p=false,s.slots[pair.originStands[u.name]].vTerminalPos
        function u:isExist() return not self.removed end
    end
    function pair.group:destroy()
        for _,u in ipairs(self.units) do
            u.removed=true
            s.occupied[pair.originStands[u.name]]=nil
        end
    end
    priority(15)
    priority(75)
    assert(Fleet.stats(2).service==2 and not Fleet.training())
    started[s.id]=nil
    expected[signature(s.id,pair.kind,2)]=1
    priority(675)
    local nextPair=assert(Fleet.training())
    assert(nextPair~=pair and nextPair.count==2)
    assert(AirOps.poll(waiting,now,true) and not started[s.id])
    s.request={kind="进场",untilTime=685}
    priority(680)
    assert(nextPair.ticket>waiting.ticket and not started[s.id])
    priority(685)
    assert(started[s.id]==nextPair.group and nextPair.started==685 and waiting.staged)
    assert(AirOps.poll(waiting,now,true) and not waiting.started)
    print("PASS: lead and wing recover together, respect player traffic and restart ahead of older AWACS ticket")
    return
end
-- Block additional clearances well beyond both taxi and engine-start
-- timeouts. All cold aircraft must still be present in their original groups.
for _,site in ipairs(fields) do site.request={kind="进场",untilTime=1000} end
for t=10,610,5 do tick(t) end
for side=1,2 do
    local stats=Fleet.stats(side)
    assert(stats.total==50 and stats.lost==0 and stats.service==0 and stats.pending==0)
    assert(stats.parked==50-airborne[side])
end
print("PASS: 100 cold aircraft, 74 original groups, fixed base/type allocations, exclusive starts and prolonged standby")

-- Destroy the departure shelter after takeoff. Only the native stand is
-- lost. Recover to another stand and verify the same tail after service.
local cap
for f in AirTasking.active() do
    if f.owner==2 and f.role=="CAP" and f.airborne then cap=f; break end
end
local s=assert(cap).base
local jet=cap.group.units[1]
returning=cap.frames[jet.name]
local id=cap.originStands[jet.name]
local h=assert(s.shelters[id])
Fleet.shelterHit(s,h,250)
assert(h.lost and jet:isExist() and Fleet.stats(2).lost==0)
local vacant
for _,stand in ipairs(s.base:getParking(true)) do
    if stand.Term_Index~=id then vacant=stand; break end
end
jet.air,jet.p=false,assert(vacant).vTerminalPos
function cap.group:destroy() jet.removed=true end
function jet:isExist() return not self.removed end
now=615
assert(AirOps.poll(cap,now))
now=675
assert(not AirOps.poll(cap,now) and Fleet.stats(2).service==1 and Fleet.stats(2).lost==0)
now=1274
Fleet.update(now)
assert(not rebuilt and returning.state=="service")
now=1275
expected[signature(s.id,returning.kind,1)]=1
Fleet.update(now)
assert(rebuilt and rebuilt.parking~=id and returning.state=="idle" and Fleet.stats(2).service==0)
-- A DCS casualty in a parked pair must not remove its wingman or return
-- when the previous campaign's five-minute replenishment would have elapsed.
local pair=assert(Fleet.pick(byId[31],"Strike",2))
local dead,wing=pair.group.units[1],pair.group.units[2]
function dead:getLife() return 0 end
now=1300
Fleet.update(now)
assert(Fleet.stats(2).lost==1 and pair.count==1 and wing:isExist())
now=2200
Fleet.update(now)
assert(Fleet.stats(2).lost==1 and pair.count==1)
print("PASS: empty shelter after launch, same-tail turnaround and permanent single-member loss")
