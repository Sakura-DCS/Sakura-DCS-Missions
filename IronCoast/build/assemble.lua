-- Receives plain data from the packer. No filesystem or network access.
local data, fields, buildShip, scenario, rules, encode, radios = ...
local m, config = data.mission, data.fields
local airports, sequence = {}, {}
for _,field in ipairs(fields) do
    airports[field.id]=field
    local warehouse = assert(data.warehouses.airports[field.id])
    local spec = assert(config[field.id])
    assert(not sequence[spec.rank] and warehouse.dynamicSpawn)
    sequence[spec.rank]=field.id
    warehouse.coalition=spec.owner
    assert(warehouse.unlimitedAircrafts and not next(warehouse.aircrafts),
        "Dynamic airfield must allow all aircraft: "..field.name)
end
assert(#sequence==21)
-- Prevent an outdated generated fleet from parking on an enemy airfield.
for side,owner in ipairs({"RED","BLUE"}) do
    for _,batch in ipairs(data.airspace.fleet[side]) do
        assert(config[batch.site].owner==owner, "Invalid "..owner.." home field: "..batch.site)
    end
end
for _,side in ipairs({"blue","red"}) do
    for _,nation in ipairs(m.coalition[side].country) do
        -- DCS creates player aircraft at the selected airport or ship.
        nation.plane={group={}}
        local spec=data[nation.name.."-ship"]
        if spec then
            nation.ship=buildShip(spec,data.radios.carrier[side])
            data.warehouses.warehouses[spec.id]=assert(data.carrierWarehouses[spec.id])
        end
    end
end
radios(fields,data.radios,data.brief)
m.weather,m.date,m.start_time=scenario.weather,scenario.date,scenario.start
-- F2 cycles units visible under the F10 policy. Fog of War includes
-- detected enemies, so use Allies Only for own and friendly aircraft.
rules.optionsView="optview_onlyallies"
rules.externalViews=true
-- Realistic tuning and no assistant voice cues. Native ATC and AWACS stay on.
rules.easyCommunication=false
rules.radio=false
m.forcedOptions=rules
-- DCS's coalition picker reads spectatorExternalViews from mission options.
-- Unlike externalViews, this is not an enforceable mission difficulty key.
local difficulty={map=true,spectatorExternalViews=false}
for k,v in pairs(rules) do if k~="accidental_failures" then difficulty[k]=v end end
local options={difficulty=difficulty,miscellaneous={
    accidental_failures=rules.accidental_failures,
    f5_nearest_ac=false,f11_free_camera=false,f10_awacs=true,
}}
local brief=data.brief
for _,id in ipairs(sequence) do
    if config[id].owner=="BLUE" then
        local f=airports[id]
        brief.DictKey_descriptionText_2=brief.DictKey_descriptionText_2.."\n"..f.zh.."　"..f.vhf.." / "..f.uhf
    end
end
brief.DictKey_descriptionText_2=brief.DictKey_descriptionText_2.."\n\n八、本局天气与时间\n"..
    table.concat({scenario.clock,scenario.summary,scenario.note},"\n")
local info={}
for _,k in ipairs({"start","clock","log","summary","note"}) do info[k]=scenario[k] end
local prefix={"local Sectors = "..encode(data.airspace)}
for _,pair in ipairs({{"HeavyStands",data.stands},{"MissionTitle",brief.DictKey_sortie_1},{"AirfieldData",airports},
    {"Scenario",info},{"FieldConfig",config},{"FieldOrder",sequence},{"RadioPlan",data.radios}}) do
    prefix[#prefix+1]="local "..pair[1].." = "..encode(pair[2])
end
return {mission="mission = "..encode(m), options="options = "..encode(options),
    theatre=m.theatre, warehouses="warehouses = "..encode(data.warehouses),
    ["l10n/DEFAULT/dictionary"]="dictionary = "..encode(brief),
    ["l10n/DEFAULT/mapResource"]='mapResource = {["ResKey_Action_6"]="Coastline.lua"}',
    ["l10n/DEFAULT/Coastline.lua"]=table.concat(prefix,"\n").."\n"}
