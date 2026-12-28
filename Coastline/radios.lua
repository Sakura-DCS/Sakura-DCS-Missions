return function(m)
    for _,side in ipairs({"red","blue"}) do
        for _,nation in ipairs(m.coalition[side].country) do
            for _,g in ipairs(nation.plane.group) do
                g.radioSet=false
                assert(g.route.points[1].type=="TakeOffParking")
                for _,u in ipairs(g.units) do u.Radio=nil end
            end
        end
    end
end
