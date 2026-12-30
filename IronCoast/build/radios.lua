-- DCS provides dynamic slots' module-specific presets. Publish the voice
-- channels used by the AI and reject clashes even at fields captured later.
return function(fields,plan,brief)
    local used={}
    for _,field in ipairs(fields) do
        used[tonumber(field.vhf)]=field.name
        used[tonumber(field.uhf)]=field.name
    end
    for role,channels in pairs(plan) do
        for _,side in ipairs({"blue","red"}) do
            local mhz=assert(channels[side],side.." "..role.." frequency missing")
            assert(not used[mhz],side.." "..role.." conflicts on "..mhz.." MHz with "..tostring(used[mhz]))
            used[mhz]=side.." "..role
        end
    end
    local function frequency(role)
        return string.format("%.3f",assert(plan[role],"Unknown radio role "..role).blue)
    end
    for _,key in ipairs({"DictKey_descriptionText_2","DictKey_descriptionBlueTask_3"}) do
        brief[key]=brief[key]:gsub("{(%a+)}",frequency)
    end
end
