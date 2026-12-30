-- Build a native DCS racetrack. Coordinates are metres north/east.
local speed = 25 * 1852 / 3600
local halfLeg, radius, arcSteps = 12000, 4000, 7

local function task(number, id, params)
    return {number=number, enabled=true, auto=false, id=id, params=params}
end

local function circuit(spec)
    local points = {}
    local function append(north, east)
        local x = math.floor(spec.center.x + north + 0.5)
        local y = math.floor(spec.center.y + east + 0.5)
        local prev = points[#points]
        local eta = prev and prev.ETA + math.sqrt((x-prev.x)^2 + (y-prev.y)^2) / speed or 0
        points[#points+1] = {
            x=x, y=y, alt=0, alt_type="BARO", speed=speed, speed_locked=true,
            ETA=eta, ETA_locked=not prev, name="", formation_template="",
            action="Turning Point", type="Turning Point",
            task={id="ComboTask", params={tasks={}}},
        }
    end
    append(-halfLeg, -radius)
    for sign=1,-1,-2 do
        for k=0,arcSteps do
            local a = k * math.pi / arcSteps
            append(sign * (halfLeg + radius * math.sin(a)), -sign * radius * math.cos(a))
        end
    end
    -- The final point repeats the first. Skip beacon activation on later laps.
    for i,action in ipairs(spec.actions) do
        points[1].task.params.tasks[i] = task(i, "WrappedAction", {action=action})
    end
    points[#points].task.params.tasks[1] = task(1, "GoToWaypoint", {
        fromWaypointIndex=#points, nWaypointIndx=2,
    })
    return points
end

return function(spec, mhz)
    local points = circuit(spec)
    local start = points[1]
    local unit = {
        unitId=spec.id, name=spec.name, type=spec.type, skill="Excellent",
        x=start.x, y=start.y, speed=speed, heading=0, frequency=mhz*1000000, modulation=0,
    }
    local group = {
        groupId=spec.id, name=spec.name.." group", units={unit}, route={points=points},
        x=start.x, y=start.y, speed=speed, start_time=0, tasks={},
        visible=false, hidden=false, uncontrollable=false,
    }
    return {group={group}}
end
