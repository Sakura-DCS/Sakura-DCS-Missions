-- Receives plain data from the packer. No filesystem or network access.
local data, fields, route, scenario, rules, encode, radios = ...
local m, config = data.mission, data.fields
local airports, byName, origins, templates = {}, {}, {}, {}
for _,field in ipairs(fields) do
    airports[field.id]=field
    if config[field.id] then
        byName[field.name]=field.id
    end
end
for _,side in ipairs({"blue","red"}) do
    for _,nation in ipairs(m.coalition[side].country) do
        for _,kind in ipairs({"plane","static","ship"}) do
            nation[kind]=data[nation.name.."-"..kind]
        end
        if nation.ship then
            local deckFlights = data[nation.name.."-deck"].group
            for _,flight in ipairs(deckFlights) do
                table.insert(nation.plane.group, flight)
            end
            local id = nation.ship.group[1].units[1].unitId
            data.warehouses.warehouses[id] = assert(data.carrierWarehouses[id])
            route(nation, scenario.weather.wind.atGround.dir, data.deck)
        end
        for _,group in ipairs(nation.static and nation.static.group or {}) do
            local unit=group.units[1]
            local template={}
            for k,v in pairs(unit) do if k~="unitId" then template[k]=v end end
            templates[unit.name]=template
        end
        for _,group in ipairs(nation.plane.group) do
            if group.route.points[1].type=="Turning Point" then
                local unit=group.units[1]
                local field=assert(byName[group.name:match("^(.-) | ")],group.name)
                origins[unit.unitId],origins[unit.name]=field,field
            end
        end
    end
end
radios(m,fields,data.radios)
m.weather,m.date,m.start_time=scenario.weather,scenario.date,scenario.start
m.forcedOptions=rules
local difficulty={map=true}
for k,v in pairs(rules) do if k~="accidental_failures" then difficulty[k]=v end end
local options={difficulty=difficulty,miscellaneous={accidental_failures=rules.accidental_failures}}
local brief=data.brief
brief.DictKey_descriptionText_2=brief.DictKey_descriptionText_2.."\n\n六、本局天气与时间\n"..
    table.concat({scenario.clock,scenario.summary,scenario.note},"\n")
local info={}
for _,k in ipairs({"start","clock","log","summary","note"}) do info[k]=scenario[k] end
local prefix={}
for _,pair in ipairs({{"MissionTitle",brief.DictKey_sortie_1},{"AirfieldData",airports},
    {"Scenario",info},{"FieldConfig",config},{"SlotOrigin",origins},{"HangarTemplates",templates}}) do
    prefix[#prefix+1]="local "..pair[1].." = "..encode(pair[2])
end
return {mission="mission = "..encode(m), options="options = "..encode(options),
    theatre=m.theatre, warehouses="warehouses = "..encode(data.warehouses),
    ["l10n/DEFAULT/dictionary"]="dictionary = "..encode(brief),
    ["l10n/DEFAULT/mapResource"]='mapResource = {["ResKey_Action_6"]="Coastline.lua"}',
    ["l10n/DEFAULT/Coastline.lua"]=table.concat(prefix,"\n").."\n"}
