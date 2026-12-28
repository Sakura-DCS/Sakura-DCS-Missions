local data, fields, route, scenario, rules, encode, radios = ...
local config=data.fields
local m={version=23,theatre="Caucasus",date=scenario.date,start_time=scenario.start,weather=scenario.weather,
    currentKey=100,maxDictId=6,requiredModules={},map={centerX=-233000,centerY=680000,zoom=455000},
    sortie="DictKey_sortie_1",descriptionText="DictKey_descriptionText_2",
    descriptionBlueTask="DictKey_descriptionBlueTask_3",descriptionRedTask="DictKey_descriptionRedTask_4",
    descriptionNeutralsTask="DictKey_descriptionNeutralsTask_5",pictureFileNameB={},pictureFileNameR={},pictureFileNameN={},
    triggers={zones={}},result={blue={conditions={},actions={},func={}},red={conditions={},actions={},func={}},offline={conditions={},actions={},func={}}},
    failures={},forcedOptions=rules,drawings={layers={}},resourceCounter=1,coalitions={red={},blue={},neutrals={}},
    groundControl={isPilotControlVehicles=false,roles={}},coalition={}}
for _,role in ipairs({"instructor","artillery_commander","forward_observer","observer"}) do
    m.groundControl.roles[role]={blue=0,red=0,neutrals=0}
end
for _,side in ipairs({"red","blue","neutrals"}) do
    m.coalition[side]={name=side,country={},bullseye={x=-284582,y=685030},nav_points={}}
end
local east={}
for _,id in ipairs({0,7,17,18,19,24,27,33,34,35,37,38,39,43,47,48,49,50,53,58,62,66,67,68,69,70,76,78,79,81,90,91}) do east[id]=true end
for id=0,92 do
    if id~=14 then table.insert(m.coalitions[east[id] and "red" or "blue"],id) end
end
local usa={id=2,name="USA",plane={group={}}}
local ru={id=0,name="Russia",plane={group={}}}
local cn={id=27,name="China",plane={group={}}}
m.coalition.blue.country={usa}
m.coalition.red.country={ru,cn}
local warehouses={airports={},warehouses={}}
local function warehouse(team)
    local w={coalition=team,aircrafts={},weapons={},suppliers={},unlimitedAircrafts=true,
        unlimitedMunitions=true,unlimitedFuel=true,allowHotStart=false,dynamicSpawn=false,dynamicCargo=false,
        operatingLevel_Air=10,operatingLevel_Eqp=10,operatingLevel_Fuel=10,periodicity=30,size=100,
        speed=16.666,capacity=100,jet_fuel={InitFuel=100},gasoline={InitFuel=100},diesel={InitFuel=100},methanol_mixture={InitFuel=100}}
    return w
end
local function callsign(id,dir)
    if dir<0 then return id+300 end
    local i,j=math.floor(id/4)%9+1,id%4+1
    return {1,i,j,name="Enfield"..i..j}
end
local airports, origins, roster, ordered = {}, {}, {}, {}
for _,field in ipairs(fields) do
    airports[field.id]=field
    local spec=assert(config[field.id])
    warehouses.airports[field.id]=warehouse(spec.owner)
    ordered[spec.rank]=field
end

-- One client per distinct terminal, even across opposing coalitions.
local function parkingFlight(spec, field, slot, preset, direction)
    local _,id,terminal,label,x,y=unpack(slot)
    local name=field.name.." | "..preset.label.." | "..preset.role.." | COLD"
    local alt=field.elev_m
    local unit={unitId=id,name=name.." pilot",type=preset.type,skill="Client",payload=preset.payload,
        callsign=callsign(id,direction), onboard_num=tostring(id+100),livery_id=preset.livery_id,
        parking=terminal,parking_id=label,x=x,y=y,alt=alt,alt_type="BARO",speed=preset.speed,heading=0,psi=0}
    local points={}
    local function add(title,px,py,height,kind,action,base)
        local prev=points[#points]
        local eta=prev and prev.ETA+math.sqrt((px-prev.x)^2+(py-prev.y)^2)/preset.speed or 0
        points[#points+1]={name=title,x=px,y=py,alt=height,alt_type="BARO",speed=preset.speed,
            action=action,type=kind,airdromeId=base,ETA=eta,ETA_locked=not prev,speed_locked=prev~=nil,
            task={id="ComboTask",params={tasks={}}}}
    end
    add("PARK",x,y,alt,"TakeOffParking","From Parking Area",field.id)
    local dest=ordered[spec.rank+direction]
    if spec.rank<=3 and direction==1 then dest=ordered[4] end
    if spec.rank>=4 and direction==-1 then dest=ordered[3] end
    if dest then
        local d=config[dest.id]
        add(dest.name,d.x,d.y,5200,"Turning Point","Turning Point")
    end
    add("RTB",spec.x,spec.y,alt,"Land","Landing",field.id)
    assert(not origins[id] and not origins[unit.name],name)
    origins[id],origins[unit.name]=field.id,field.id
    return {name=name,groupId=id,units={unit},route={points=points},x=x,y=y,start_time=0,
        task=preset.task,tasks={},taskSelected=true,communication=true,radioSet=false,
        frequency=preset.frequency,modulation=0,uncontrolled=false,hidden=false}
end

local weapons={
    ["FA-18C_hornet"]={4900,60,60},["F-14B"]={7348,60,60},["F-16C_50"]={3249,60,60},
    ["Su-25T"]={3790,128,128},["Su-33"]={6100,48,48},["Su-27"]={7500,48,48},["J-11A"]={7500,48,48}}
local function payload(kind)
    local a=weapons[kind]
    return {pylons={},fuel=a[1],flare=a[2],chaff=a[3],gun=100}
end
local function bank(first,last,kind,nation)
    for k=first,last do
        local dir=nation==usa and 1 or -1
        roster[k]={target=nation.plane.group,dir=dir,preset={type=kind,label=kind.." "..(k-first+1),
            role="PARK",task=kind=="Su-25T" and "CAS" or "CAP",frequency=dir==1 and 251 or 124,
            speed=180,payload=payload(kind)}}
    end
end
bank(1,5,"FA-18C_hornet",usa)
bank(6,8,"F-14B",usa)
bank(9,10,"F-16C_50",usa)
bank(11,15,"Su-25T",ru)
bank(16,18,"Su-33",ru)
bank(19,20,"Su-27",ru)
bank(21,22,"J-11A",cn)
bank(241,242,"FA-18C_hornet",usa)
bank(243,243,"F-14B",usa)
bank(244,244,"F-16C_50",usa)
bank(245,246,"Su-25T",ru)
bank(247,247,"Su-33",ru)
bank(248,248,"J-11A",cn)
for _,field in ipairs(ordered) do
    local spec=config[field.id]
    local used={}
    for _,slot in ipairs(spec.parking) do
        local p=assert(roster[slot[1]])
        assert(not used[slot[3]])
        used[slot[3]]=true
        table.insert(p.target,parkingFlight(spec,field,slot,p.preset,p.dir))
    end
    spec.parking=nil
end
route(usa,ru,scenario.weather.wind.atGround.dir,payload,callsign)
warehouses.warehouses[501]=warehouse("blue")
warehouses.warehouses[511]=warehouse("red")
radios(m)
m.trig={actions={'a_do_script_file("ResKey_Action_6");'},conditions={"return(true)"},custom={},customStartup={},
    events={},flag={true},func={},funcStartup={"if mission.trig.conditions[1]() then mission.trig.actions[1]() end"}}
m.trigrules={{comment="Operation Iron Coast",predicate="triggerStart",eventlist="",rules={},
    actions={{predicate="a_do_script_file",file="ResKey_Action_6"}}}}
local brief=data.brief
brief.DictKey_descriptionText_2=brief.DictKey_descriptionText_2.."\n\n"..table.concat({scenario.clock,scenario.summary,scenario.note},"\n")
local prefix="local FieldConfig="..encode(config).."\nlocal AirfieldData="..encode(airports)..
    "\nlocal SlotOrigin="..encode(origins).."\nlocal Scenario="..encode(scenario).."\n"
return {mission="mission = "..encode(m),options="options = "..encode({difficulty=rules,miscellaneous={accidental_failures=true}}),
    theatre=m.theatre,warehouses="warehouses = "..encode(warehouses),
    ["l10n/DEFAULT/dictionary"]="dictionary = "..encode(brief),
    ["l10n/DEFAULT/mapResource"]='mapResource = {["ResKey_Action_6"]="Coastline.lua"}',
    ["l10n/DEFAULT/Coastline.lua"]=prefix}
