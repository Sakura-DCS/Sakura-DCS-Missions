-- DCS native ship routes own navigation. This module verifies the sailing
-- area once, watches both ships and reports the live deck to its own side.
local Carrier = {}
do
    local blue, red = coalition.side.BLUE, coalition.side.RED
    local ships = {
        [blue] = {name="CVN-74 Stennis", team="blue", frequency=127.5},
        [red] = {name="CV Admiral Kuznetsov", team="red", frequency=124.5},
    }

    local function routeFor(s)
        local teams = env.mission and env.mission.coalition
        for _, nation in ipairs(teams and teams[s.team] and teams[s.team].country or {}) do
            for _, group in ipairs(nation.ship and nation.ship.group or {}) do
                if group.units[1].name == s.name then return group.route.points end
            end
        end
    end

    local function deepWater(points)
        if not points or not land or not land.getSurfaceType then return nil end
        local water = land.SurfaceType and land.SurfaceType.WATER or 3
        -- Sample the center track and its two clearances. The closing leg
        -- from the final point back to WP2 must pass the same checks.
        for i, p in ipairs(points) do
            local q = points[i+1] or points[2]
            local dx, dy = q.x-p.x, q.y-p.y
            local length = math.sqrt(dx*dx + dy*dy)
            if length < 1 then return false end
            local n = math.ceil(length / 400)
            for k=0,n do
                local x, y = p.x + dx*k/n, p.y + dy*k/n
                for offset=-800,800,800 do
                    local pt = {x=x-dy*offset/length, y=y+dx*offset/length}
                    if land.getSurfaceType(pt) ~= water then return false end
                end
            end
        end
        return true
    end

    local function onDeath(_, event)
        if not event or not event.initiator or not world.event.S_EVENT_DEAD
           or event.id ~= world.event.S_EVENT_DEAD then return end
        local ok, name = pcall(function() return event.initiator:getName() end)
        if not ok then return end
        for _, s in pairs(ships) do
            if s.name == name then s.death = true end
        end
    end

    function Carrier.init()
        world.addEventHandler({onEvent=onDeath})
        for _, s in pairs(ships) do
            local ok, water = pcall(function() return deepWater(routeFor(s)) end)
            s.unsafe = not ok or water ~= true
            env.info("[Coastline] " .. s.name .. " water=" ..
                (not s.unsafe and "verified" or (water == false and "unsafe" or "unavailable")))
        end
    end

    local function observe(s, now)
        if s.sunk then return end
        local ship = Unit.getByName(s.name)
        if ship and ship:isExist() then
            s.seen, s.missing, s.unit = true, nil, ship
            -- A burning ship may have zero life for a while. Never revoke
            -- HOT slots on a damage/health threshold while the ship exists.
            if s.unsafe and not s.held then
                ship:getGroup():getController():setTask({id="ShipHoldPoint", params={}})
                s.held = true
                env.info("[Coastline] " .. s.name .. " holding due to unsafe route")
            end
            return
        end
        s.unit = nil
        if not s.seen and not s.death then return end
        local group = Group.getByName(s.name .. " group")
        if group and group:isExist() and group:getSize() > 0 and not s.death then
            s.missing = nil
            return
        end
        s.missing = s.missing or now
        -- A confirmed destruction still requires two absent samples. If the
        -- event was lost, require sustained absence of both unit and group.
        if now - s.missing >= (s.death and 5 or 30) then
            s.sunk = true
            env.info("[Coastline] carrier lost " .. s.name)
            trigger.action.outTextForCoalition(s.team == "blue" and blue or red,
                s.name .. " 已沉没。HOT 机位关闭，请改用己方机场。", 15, false)
        end
    end

    function Carrier.update(now)
        for _, s in pairs(ships) do
            local ok, why = pcall(observe, s, now)
            if not ok and not s.warned then
                env.info("[Coastline] carrier check " .. s.name .. " " .. tostring(why))
                s.warned = true
            end
        end
    end

    function Carrier.alive(side)
        return ships[side] ~= nil and not ships[side].sunk
    end

    local function navigation(ship)
        local p, axes, velocity = ship:getPoint(), ship:getPosition(), ship:getVelocity()
        local hdg = math.floor(math.deg(math.atan2(axes.x.z, axes.x.x)) + 0.5) % 360
        local knots = math.sqrt(velocity.x^2 + velocity.z^2) * 1.943844
        local position = string.format("地图 X %.0f  Z %.0f", p.x, p.z)
        if coord and coord.LOtoLL then
            local lat, lon = coord.LOtoLL(p)
            position = string.format("N %.4f°  E %.4f°", lat, lon)
        end
        local state = "在役"
        if ship.getLife0 and ship:getLife() < ship:getLife0() then state = "受损" end
        return string.format("%s，HOT 开放\n%s  |  网格航向 %03d°  航速 %.1f kt",
                             state, position, hdg, knots)
    end

    function Carrier.report(side)
        local s = ships[side]
        if not s then return "请先选择阵营。" end
        if s.sunk then return s.name .. " 已沉没，HOT 机位关闭。请选择己方机场。" end
        local ok, data = pcall(navigation, s.unit)
        local lines = {
            s.name .. "  |  " .. (ok and data or "舰位更新中，HOT 开放"),
            string.format("ATC %.3f MHz AM  |  无线电 → ATC → 本舰 → Inbound（请求进场）", s.frequency),
        }
        if s.held then lines[#lines+1] = "航线水域检查未通过，已下令停船。" end
        if side == blue then
            lines[#lines+1] = "TACAN 74X STN（T/R）  |  ICLS 11"
            lines[#lines+1] = "F/A-18C 可在 UFC 设 TCN 和 ILS，并在 HSI 选择相应导航。"
        else
            lines[#lines+1] = "Su-33 在返航或着陆模式选择库兹涅佐夫号，按 HUD 引导进场。"
        end
        if not s.held then
            lines[#lines+1] = "进场前再次查询航向，等航母直行时再着舰。"
        end
        return table.concat(lines, "\n")
    end
end
-- End Carrier
