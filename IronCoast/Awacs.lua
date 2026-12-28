-- Part of the mission chunk. Use DCS's native AWACS radio service and sensor
-- contacts, never the opposing coalition's unit list. No independent scheduler.
local Awacs = {}
do
    local BLUE, RED = coalition.side.BLUE, coalition.side.RED
    local aircraft = {
        [BLUE] = {kind="E-3A", call="Overlord 1-1", mhz=252.5, alt=9144,
            x=-354000, y=543000, nation=country.id.USA},
        [RED] = {kind="A-50", call="701", mhz=132.5, alt=9000,
            x=-171000, y=446000, nation=country.id.RUSSIA},
    }
    local leg, speed, cooldown = 50000, 185, 600
    local serial = 0

    local function radio(a)
        return a.kind .. "  " .. a.call .. "  |  " .. string.format("%.3f MHz AM", a.mhz)
    end

    local function live(a)
        if not a.group or not a.group:isExist() then return nil end
        local units = a.group:getUnits()
        local u = units and units[1]
        if u and u:isExist() and u:getLife() > 0 then return u end
    end

    local function retire(a)
        if a.group and a.group:isExist() then a.group:destroy() end
        a.group = nil
    end

    -- DCS mission editor Group.frequency is in MHz. SetFrequency takes Hz.
    local function station(a)
        local tasks = {{id="AWACS", auto=true, enabled=true, number=1, params={}}}
        local function action(id, params)
            local n = #tasks+1
            tasks[n] = {id="WrappedAction", auto=false, enabled=true, number=n,
                params={action={id=id, params=params}}}
        end
        action("SetFrequency", {frequency=a.mhz*1000000, modulation=0, power=10})
        action("Option", {name=3, value=3}) -- continuous radar search
        action("Option", {name=1, value=2}) -- DCS Evade Fire
        if a.nation == country.id.USA then action("EPLRS", {value=true}) end
        local n = #tasks+1
        tasks[n] = {id="Orbit", enabled=true, auto=false, number=n, params={
            pattern="Race-Track", speed=speed, altitude=a.alt, speedEdited=true,
            point={x=a.x, y=a.y}, point2={x=a.x, y=a.y+leg},
        }}
        return {id="ComboTask", params={tasks=tasks}}
    end

    local function launch(side, a, now)
        serial = serial+1
        local blue = side == BLUE
        local name = "Coast-AWACS-" .. side .. "-" .. serial
        local function waypoint(offset, task)
            return {x=a.x, y=a.y+offset, alt=a.alt, alt_type="BARO", speed=speed,
                type="Turning Point", action="Turning Point", formation_template="", name="",
                ETA=offset/speed, ETA_locked=offset==0, speed_locked=offset~=0, task=task}
        end
        local unit = {
            name=name .. "-1", type=a.kind, skill="High", speed=speed,
            x=a.x, y=a.y, alt=a.alt, alt_type="BARO", heading=math.pi/2, psi=-math.pi/2,
            callsign=blue and {1,1,1,name="Overlord11"} or 701, onboard_num=blue and "011" or "701",
            payload={pylons={}, gun=100, fuel=blue and 65000 or 70000,
                flare=blue and 60 or 192, chaff=blue and 120 or 192},
        }
        local data = {
            name=name, units={unit}, x=a.x, y=a.y, task="AWACS", taskSelected=true,
            tasks={}, start_time=0, hidden=false, uncontrolled=false,
            radioSet=true, communication=true, modulation=0, frequency=a.mhz,
            route={points={waypoint(0, station(a)), waypoint(leg, {id="ComboTask",params={tasks={}}})}},
        }
        -- A bad template must not stop the other side or retry every frame.
        a.due = now + 60
        local ok, group = pcall(coalition.addGroup, a.nation, Group.Category.AIRPLANE, data)
        if not ok or not group then
            env.warning("[Coastline] AWACS spawn failed " .. name .. " " .. tostring(group))
            return
        end
        a.group, a.due, a.check = group, nil, now + 60
        a.settle = now + 15
        env.info("[Coastline] AWACS " .. name .. " " .. radio(a))
        if now > 0 then
            trigger.action.outTextForCoalition(side, "预警机已接班  |  " .. radio(a), 10, false)
        end
    end

    local function update(side, a, now)
        if not a.group then
            if now >= (a.due or 0) then launch(side, a, now) end
            return
        end
        local u = live(a)
        -- The first server frame can expose the group before its member or
        -- fuel value. A loading frame must not trigger a ten-minute outage.
        local fuel = u and u:getFuel()
        if now < a.settle and (not fuel or fuel < 0.20) then return end
        a.settle = 0
        if not u then
            retire(a)
            a.due = now + cooldown
            trigger.action.outTextForCoalition(side, a.call .. " 预警机离线，10 分钟后补充。", 10, false)
            env.info("[Coastline] AWACS lost " .. a.kind .. " due=" .. math.floor(a.due))
        elseif fuel and fuel < 0.20 then
            -- One support aircraft per side. Relieve the old group before
            -- creating the next one, preserving the frequency and callsign.
            retire(a)
            launch(side, a, now)
        elseif now >= a.check then
            a.check = now + 60
            local pos = u:getPoint()
            local along = math.max(a.y, math.min(pos.z, a.y+leg))
            if (pos.x-a.x)^2 + (pos.z-along)^2 > 35000^2 then
                -- Rejoin with the AWACS service still assigned after a diversion.
                local ctrl = a.group:getController()
                if ctrl then ctrl:setTask(station(a)) end
                a.check = now + 300
            end
        end
    end

    function Awacs.update(now)
        for _, side in ipairs({BLUE, RED}) do
            local ok, err = pcall(update, side, aircraft[side], now)
            if not ok then env.warning("[Coastline] AWACS " .. side .. " " .. tostring(err)) end
        end
    end

    function Awacs.init()
        Awacs.update(timer.getTime())
    end

    function Awacs.count()
        return (live(aircraft[BLUE]) and 1 or 0) + (live(aircraft[RED]) and 1 or 0)
    end

    function Awacs.report(side)
        local a = aircraft[side]
        if not a then return "无法查询该阵营预警机。" end
        local u = live(a)
        local lines = {"己方预警机  |  " .. radio(a)}
        if u and u:getFuel() then
            lines[2] = ("在位  |  高度 %d 米  ·  余油 %d%%"):format(
                math.floor(u:getPoint().y+0.5), math.floor(u:getFuel()*100+0.5))
            lines[3] = "调至上述 AM 频率，打开无线电菜单 → AWACS。"
            lines[4] = "Request PICTURE 查空情  ·  Request BOGEY DOPE 查最近敌机。"
            lines[5] = "请用对应电台呼叫。菜单与数据链显示取决于所飞机型。"
        elseif a.due then
            lines[2] = "离线  |  距下一次出动约 " .. math.max(0, math.ceil(a.due-timer.getTime())) .. " 秒。"
        else
            lines[2] = "离线  |  正在确认状态。"
        end
        return table.concat(lines, "\n")
    end
end
