-- Ground movements use the Caucasus road network in the running simulator.
-- Cache only the start formation and endpoint, not thousands of path vertices.
local Convoy = {}
do
    local BLUE = coalition.side.BLUE
    local speed, serial = 50/3.6, 0
    local fields, living, radius
    local routes, dispatchAfter = {}, {}
    local blue = {"M1126 Stryker ICV", "M-113", "M 818", "M 818", "Hummer", "M1097 Avenger"}
    local red = {"BTR-80", "BTR-80", "Ural-4320-31", "KAMAZ Truck", "UAZ-469", "Strela-1 9P31"}
    local act = trigger.action
    local function info(text) env.info("[Coastline] convoy " .. text) end
    local function say(c, text) act.outTextForCoalition(c.side, "驻军车队  |  " .. text, 10, false) end
    local function point(p) return {x=p.x, y=p.z} end
    local function distance(a, b)
        return math.sqrt((a.x-b.x)^2 + (a.y-b.y)^2)
    end
    local function roadNear(a, b, offset)
        local f = offset / distance(a, b)
        local x, y = land.getClosestPointOnRoads("roads", a.x+(b.x-a.x)*f, a.y+(b.y-a.y)*f)
        if x and y then return {x=x, y=y} end
    end

    local function makeRoute(a, b, offset)
        local p, q = roadNear(a, b, offset), roadNear(b, a, offset)
        if not p or not q or distance(p, a) > 3500 or distance(q, b) > 3500 then return end
        local path = land.findPathOnRoads("roads", p.x, p.y, q.x, q.y)
        if not path or #path < 2 or distance(path[1], a) > 4000 or distance(path[#path], b) > 4000 then return end
        -- Put the entire column on the first section of the polyline, facing forward.
        local length, start, n = 0, {}, 6
        for i=2,#path do
            local x, y = path[i-1], path[i]
            local d = distance(x, y)
            while d > 0 and n > 0 and length+d >= 15+(6-n)*22 do
                local f = (15+(6-n)*22-length)/d
                local h = math.atan2(y.y-x.y, y.x-x.x)
                start[n] = {x=x.x+(y.x-x.x)*f, y=x.y+(y.y-x.y)*f, heading=h}
                n = n-1
            end
            length = length+d
        end
        if n > 0 or length < 1000 or length > 4*distance(a, b) then return end
        for i=1,6 do
            for j=1,i-1 do
                if distance(start[i], start[j]) < 10 then return end
            end
        end
        return {start=start, finish=path[#path], length=length, minutes=math.ceil(length/speed/60)}
    end

    local function routeFor(src, dst, now)
        local key = src.id*100 + dst.id
        local cached = routes[key]
        if cached and cached.start then return cached end
        if cached and cached.retry > now then return end
        local a, b = point(src.base:getPoint()), point(dst.base:getPoint())
        for _, offset in ipairs({0, 900, 2100}) do
            local ok, r = pcall(makeRoute, a, b, offset)
            if ok and r then
                routes[key] = r
                info("road " .. src.name .. " -> " .. dst.name .. " km=" ..
                    math.floor(r.length/1000+0.5) .. " nominal_min=" .. r.minutes)
                return r
            end
        end
        routes[key] = {retry=now+60}
        env.warning("[Coastline] convoy no road " .. src.name .. " -> " .. dst.name)
    end

    function Convoy.init(sites, alive, captureRadius)
        fields, living, radius = sites, alive, captureRadius
    end

    local function nearest(site, now)
        local candidates, endPoint = {}, point(site.base:getPoint())
        for _, src in ipairs(fields) do
            if src ~= site and src.owner == site.owner and not src.halt then
                candidates[#candidates+1] = {site=src, d=distance(point(src.base:getPoint()), endPoint)}
            end
        end
        -- An isolated field has no source. There is no failed route to report.
        if #candidates == 0 then return nil, nil, now+60 end
        table.sort(candidates, function(a, b)
            if a.d == b.d then return a.site.id < b.site.id end
            return a.d < b.d
        end)
        for _, option in ipairs(candidates) do
            local r = routeFor(option.site, site, now)
            if r then
                -- Parallel fights may use the same road entrance.
                local ready = dispatchAfter[option.site.id] or 0
                if now < ready then return nil, nil, ready end
                return option.site, r
            end
        end
    end

    local function roadTask(p, q)
        local function waypoint(v)
            return {x=v.x, y=v.y, speed=speed, speed_locked=true, ETA_locked=false,
                action="On Road", type="Turning Point", name="", formation_template="",
                task={id="ComboTask",params={tasks={}}}}
        end
        return {points={waypoint(p), waypoint(q)}}
    end

    local function dispatch(site, c, now)
        local src, route, retryAt = nearest(site, now)
        if not src then return false, retryAt end
        serial = serial+1
        local name = "Coast-Convoy-" .. site.id .. "-" .. serial
        local nation = c.side == BLUE and country.id.USA or country.id.RUSSIA
        local kinds = c.side == BLUE and blue or red
        local units, members = {}, {}
        for i, kind in ipairs(kinds) do
            local p = route.start[i]
            local unit = name .. "-" .. i
            units[i] = {name=unit, type=kind, skill="Average", playerCanDrive=false,
                x=p.x, y=p.y, heading=p.heading, transportable={randomTransportable=false}}
            members[i] = {name=unit}
        end
        local lead = units[1]
        local group = coalition.addGroup(nation, Group.Category.GROUND, {
            name=name, task="Ground Nothing", start_time=0, visible=false, hidden=false,
            x=lead.x, y=lead.y, units=units, tasks={}, route=roadTask(lead, route.finish),
        })
        if not group then return end
        dispatchAfter[src.id] = now + 60
        c.group, c.members, c.src, c.route = group, members, src, route
        c.count, c.started, c.check, c.anchor = #members, now, now+180, route.start[1]
        say(c, src.label .. " → " .. site.label .. "，6 辆出发。按公路限速约 " ..
            route.minutes .. " 分钟，实际以车辆位置为准。")
        info("sent " .. name .. " from " .. src.name .. " to " .. site.name)
        return true
    end

    local function unmark(c)
        if c.shown then act.removeMark(c.mark); c.shown = nil end
    end

    -- A relief column still on the road when its destination falls withdraws.
    -- Do not destroy the group or replace killed vehicles.
    local function withdraw(c)
        if c.count == 0 or not c.group or not c.group:isExist() then return end
        local ctrl = c.group:getController()
        if not ctrl then return end
        for _, v in ipairs(c.members) do
            local unit = living(v.name)
            if unit then
                if c.src.owner == c.side then
                    ctrl:setTask({id="Mission", params={route=roadTask(point(unit:getPoint()), c.route.start[1])}})
                else
                    ctrl:setTask({id="Hold", params={}})
                end
                return
            end
        end
    end

    -- At most one reinforcement per defending side per airfield.
    function Convoy.replace(site)
        local old = site.convoy
        if old then
            if old.side == site.owner then return end
            unmark(old)
            local ok, err = pcall(withdraw, old)
            if not ok then env.warning("[Coastline] convoy withdrawal "..tostring(err)) end
        end
        site.convoy = {side=site.owner, mark=10000+site.id*10, members={}, count=0, arrived=0, retry=0}
    end

    function Convoy.dispatchPending(now)
        for _, site in ipairs(fields) do
            local c = site.convoy
            if c and not c.started and c.retry <= now then
                local ok, sent, retryAt = pcall(dispatch, site, c, now)
                if ok and retryAt then
                    c.retry = retryAt
                elseif not ok or not sent then
                    if c.retry == 0 then say(c, site.label .. "车队调度暂缓，稍后自动重试。") end
                    c.retry = now + 60
                    env.warning("[Coastline] convoy retry " .. site.name .. " " .. tostring(sent))
                end
                -- Bound pathfinding work when several fields are attacked together.
                return
            end
        end
    end

    local function progress(site, c, now, front)
        -- Sample the same living vehicle between checks. On bends the
        -- vehicle nearest to the field is not necessarily leading the group.
        local p = point(front.pos)
        if c.leader and c.leader ~= front.name then
            c.anchor, c.check, c.stalled = p, now+180, false
        end
        c.leader = front.name
        if c.arrived > 0 then
            c.stalled = false
            return
        end
        if now < c.check then return end
        c.check = now+180
        c.stalled = distance(c.anchor, p) < 75
        c.anchor = p
        if not c.stalled or (c.retries or 0) >= 2 then return end
        c.retries = (c.retries or 0)+1
        local task = {id="Mission",params={route=roadTask(p, c.route.finish)}}
        local ctrl = c.group:getController()
        if ctrl and ctrl.setTask then
            local ok = pcall(ctrl.setTask, ctrl, task)
            if ok then
                -- Reapply native AI options if the new route cleared them.
                c.roe, c.alarm = nil, nil
                info("reroute " .. site.name .. " try=" .. c.retries)
            end
        end
    end

    -- Only the original, surviving vehicles inside the capture zone defend it.
    -- They remain in their DCS group and keep their damage and ammunition.
    local function track(site, c, now, finished)
        local center = point(site.base:getPoint())
        local count, inside, lead, front = 0, 0, nil, nil
        local damaged, atEnd = 0, true
        local refresh = not c.nextMark or now >= c.nextMark
        if refresh then c.nextMark = now+30 end
        for _, v in ipairs(c.members) do
            local u = living(v.name)
            if u then
                local p = u:getPoint()
                local d = distance(point(p), center)
                v.pos = p
                front = front or v
                if distance(point(p), c.route.finish) > 350 then atEnd = false end
                if u.getLife then
                    local life = u:getLife()
                    v.initial = v.initial or (u.getLife0 and u:getLife0()) or life
                    if life < (v.life or v.initial) then c.alert = now+90 end
                    if life < v.initial then damaged = damaged+1 end
                    v.life = life
                end
                count = count+1
                if d <= radius then
                    inside = inside+1
                elseif not lead then
                    lead = p
                end
            end
        end
        if count == 0 and now < c.started+10 then return end
        if count == 0 and c.count > 0 then
            say(c, site.label .. "驻军车队全损。")
            info("lost at " .. site.name)
        elseif inside > 0 and (c.arrived == 0 or (count == inside and c.arrived < c.count)) then
            say(c, site.label .. "已进驻 " .. inside .. " 辆，途中 " .. (count-inside) .. " 辆。")
            info("stationed at " .. site.name .. " " .. inside .. "/" .. count)
        end
        if count < c.count then c.alert = now+90 end
        c.count, c.arrived, c.damaged = count, inside, damaged
        c.km = lead and math.ceil(distance(point(lead), center)/1000) or nil
        c.stationed = count > 0 and count == inside and atEnd
        if front then progress(site, c, now, front) end
        if Ground then Ground.column(c, now) end
        if finished or not lead then unmark(c) end
        if not lead then return end
        if not finished and (refresh or not c.shown) then
            unmark(c)
            act.markToCoalition(c.mark, "驻军车队 → " .. site.label .. "  在途 " .. (count-inside) .. " 辆",
                lead, c.side, true)
            c.shown = true
        end
    end

    function Convoy.update(site, now, finished)
        local c = site.convoy
        if c and c.started and c.count > 0 then track(site, c, now, finished) end
    end

    function Convoy.report(side)
        local lines = {"驻军车队  |  己方调动  ·  接近目标场 6 公里开始进驻"}
        for _, site in ipairs(fields) do
            local c = site.convoy
            if c and c.side == side then
                local text
                if not c.started then text = "等待调度"
                elseif c.count == 0 then text = "全损"
                else
                    text = "进驻 " .. c.arrived .. "  在途 " .. (c.count-c.arrived) .. "  损失 " .. (6-c.count)
                    if (c.damaged or 0) > 0 then text = text .. "  受损 " .. c.damaged end
                    if c.stationed then text = text .. "  终点驻防"
                    elseif c.arrived > 0 then text = text .. "  进场警戒"
                    elseif c.alert and timer.getTime() < c.alert then text = text .. "  遇袭警戒"
                    else text = text .. "  行进自卫" end
                    if c.count > c.arrived then
                        text = text .. (c.km and ("  距场约 " .. c.km .. " 公里") or "  刚出发")
                        if c.stalled then text = text .. "  行进受阻" end
                    end
                end
                lines[#lines+1] = (c.src and c.src.label .. " → " or "") .. site.label .. "  |  " .. text
            end
        end
        if #lines == 1 then lines[2] = "当前无调动。占领或夺回机场后，最近可通车的友方机场自动派车。" end
        return table.concat(lines, "\n")
    end
end
