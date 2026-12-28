-- Let DCS select each aircraft's own radio configuration, including deck starts.
return function(m)
    for _,side in ipairs({"blue","red"}) do
        for _,nation in ipairs(m.coalition[side].country) do
            for _,group in ipairs(nation.plane.group) do
                for _,unit in ipairs(group.units) do
                    if unit.skill=="Client" then
                        group.radioSet=false
                        unit.Radio=nil
                    end
                end
            end
        end
    end
end
