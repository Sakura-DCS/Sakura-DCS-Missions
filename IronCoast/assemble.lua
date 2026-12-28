-- Receives plain data from the packer. No filesystem or network access.
local data, fields, route, scenario, rules, encode, radios = ...
local m, config = data.mission, data.fields
local airports, sequence = {}, {}
for _,field in ipairs(fields) do
    airports[field.id]=field
    local warehouse = assert(data.warehouses.airports[field.id])
    local spec = assert(config[field.id])
    assert(not sequence[spec.rank] and warehouse.dynamicSpawn)
    sequence[spec.rank]=field.id
    warehouse.coalition=spec.owner
    if warehouse.dynamicSpawn then
        assert(warehouse.unlimitedAircrafts and not next(warehouse.aircrafts),
            "Dynamic airfield must allow all aircraft: "..field.name)
    end
end
assert(#sequence==21)
for _,side in ipairs({"blue","red"}) do
    for _,nation in ipairs(m.coalition[side].country) do
        nation.ship=data[nation.name.."-ship"]
        -- DCS creates player aircraft at the selected airport.
        nation.plane={group={}}
        if nation.ship then
            local id = nation.ship.group[1].units[1].unitId
            data.warehouses.warehouses[id] = assert(data.carrierWarehouses[id])
            route(nation, scenario.weather.wind.atGround.dir)
        end
    end
end
radios(m,fields,data.radios)
m.weather,m.date,m.start_time=scenario.weather,scenario.date,scenario.start
-- DCS uses optview_allies for Fog of War. Keep this override local to Iron Coast.
rules.optionsView="optview_allies"
rules.externalViews=true
-- Native radio menus suppress absent flight/wingman recipients in Easy
-- Communication. Scope auto-tuning to this mission, not all server missions.
rules.easyCommunication=true
m.forcedOptions=rules
local difficulty={map=true}
for k,v in pairs(rules) do if k~="accidental_failures" then difficulty[k]=v end end
local options={difficulty=difficulty,miscellaneous={accidental_failures=rules.accidental_failures}}
local brief=data.brief
brief.DictKey_descriptionText_2=brief.DictKey_descriptionText_2.."\n\n五、空中支援\n双方各一架预警机、一架软管和一架硬管加油机开局同时冷启动，按塔台顺序滑行起飞。各机场双机巡逻也从停机坪出发。F10 使用战争迷雾，只显示友军与已探测的敌军。蓝方加油区内，软管 6096 米、硬管 7315 米，分别轮换。蓝方软管 253 MHz AM / TACAN 41Y，硬管 254 MHz AM / TACAN 42Y。各机型使用 DCS 原版膝板。简易通信开启，单机时隐藏空的编队和僚机项。请在 F10 飞行管制与导航中确认值班机、航线中心和余油。"
brief.DictKey_descriptionText_2=brief.DictKey_descriptionText_2.."\n\n六、本局天气与时间\n"..
    table.concat({scenario.clock,scenario.summary,scenario.note},"\n")
local info={}
for _,k in ipairs({"start","clock","log","summary","note"}) do info[k]=scenario[k] end
local prefix={}
for _,pair in ipairs({{"HeavyStands",data.stands},{"MissionTitle",brief.DictKey_sortie_1},{"AirfieldData",airports},
    {"Scenario",info},{"FieldConfig",config},{"FieldOrder",sequence}}) do
    prefix[#prefix+1]="local "..pair[1].." = "..encode(pair[2])
end
return {mission="mission = "..encode(m), options="options = "..encode(options),
    theatre=m.theatre, warehouses="warehouses = "..encode(data.warehouses),
    ["l10n/DEFAULT/dictionary"]="dictionary = "..encode(brief),
    ["l10n/DEFAULT/mapResource"]='mapResource = {["ResKey_Action_6"]="Coastline.lua"}',
    ["l10n/DEFAULT/Coastline.lua"]=table.concat(prefix,"\n").."\n"}
