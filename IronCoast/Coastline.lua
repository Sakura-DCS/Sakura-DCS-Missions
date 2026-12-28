-- Two opposing flights can cooperate or fight over the same front.
local BLUE, RED = coalition.side.BLUE, coalition.side.RED
local act = trigger.action
local menuTitle = MissionTitle .. " · 任务中心"
local directory = {
    {"作战机场",22,24,25,23,20,21},
    {"西北部",12,13,14,15,16,17,18},
    {"其他机场",19,26,27,28,29,30,31,32},
}
local function airportCard(a)
    local base = Airbase.getByName(a.name)
    local position = "F10 MAP"
    if base and coord and coord.LOtoLL then
        local lat, lon = coord.LOtoLL(base:getPoint())
        local function ddm(v)
            local minutes = math.floor(v*60000+0.5)
            return math.floor(minutes/60000), (minutes%60000)/1000
        end
        local n, nm = ddm(lat)
        local e, em = ddm(lon)
        position = string.format("N %02d°%06.3f'  E %03d°%06.3f'", n,nm,e,em)
    end
    return table.concat({a.icao .. "  " .. a.zh .. "  /  " .. a.name,
        position, "TACAN  " .. (a.tacan ~= "" and a.tacan or "—") ..
        "     VOR  " .. (a.vor ~= "" and a.vor or "—")}, "\n")
end
local radius, alertRadius, holdSeconds, step = 6000, 25000, 60, 5
local blueTypes = {"M-2 Bradley","M 818","M-113","M-1 Abrams","M1126 Stryker ICV","M-2 Bradley","M 818"}
local redTypes = {"BMP-2","Ural-4320-31","BTR-80","T-72B","BRDM-2","BMP-2","Ural-4320-31"}
local aaTypes = {
    [BLUE]={"M1097 Avenger","Vulcan","Vulcan"},
    [RED]={"Strela-1 9P31","ZSU-23-4 Shilka","Ural-375 ZU-23"},
}
local fields = {
    {id=22, name="Batumi", label="巴统", owner=BLUE},
    {id=24, name="Kobuleti", label="科布列季", owner=BLUE, positions={
        {-317303,634760}, {-318026,634408}, {-317381,634836}, {-318106,634506},
        {-317247,634850}, {-317949,634350}, {-317412,634719}, {-318206,634398}}},
    {id=25, name="Kutaisi", label="库塔伊西", owner=BLUE, positions={
        {-286191,684370}, {-285631,685757}, {-283413,682416}, {-286116,684288},
        {-285735,685816}, {-283351,682326}, {-283491,682511}, {-286272,684310}}},
    {id=23, name="Senaki-Kolkhi", label="塞纳基", owner=RED, positions={
        {-282230,646774}, {-280581,646183}, {-281253,648650}, {-282355,646811},
        {-280683,646137}, {-281142,648608}, {-282199,646656}, {-280621,646274}}},
    {id=20, name="Sukhumi-Babushara", label="苏呼米", owner=RED, positions={
        {-220760,563550}, {-220365,562700}, {-219104,564375}, {-219185,563560},
        {-221730,565380}, {-220850,563485}, {-219184,564440}, {-220440,562610}}},
    {id=21, name="Gudauta", label="古达乌塔", owner=RED},
}
local sides = {[BLUE]="蓝方", [RED]="红方"}
local winner
local repairTime = 15 * 60
local homeFlags = {[22]="COASTLINE_BATUMI_CLOSED", [21]="COASTLINE_GUDAUTA_CLOSED"}
-- Send a complete snapshot only when an airfield changes. The server hook
-- combines these limits with its live slot list, including pending requests.
local lastState
local function syncAirStarts()
    local rows = {"机场出动｜机库与巡逻"}
    for _, s in ipairs(fields) do
        rows[#rows+1] = s.label .. " " .. sides[s.owner] .. " 机库" .. s.capacity ..
            " 巡逻" .. Patrol.count(s) .. (s.closed and " 关闭" or " 开放")
    end
    rows[#rows+1] = "航母 蓝方" .. (Carrier.alive(BLUE) and "开放" or "沉没") ..
        " 红方" .. (Carrier.alive(RED) and "开放" or "沉没")
    local state = table.concat(rows, "\n")
    if state ~= lastState then
        act.outText(state, 4, false)
        lastState = state
    end
end
local function notice(text)
    for _, side in ipairs({BLUE, RED}) do act.outTextForCoalition(side, text, 10, false) end
end

local function onHit(site)
    local wasClosed = site.closed
    site.closed, site.reopen = true, timer.getTime() + repairTime
    if homeFlags[site.id] then
        act.setUserFlag(homeFlags[site.id], 1)
    end
    if not wasClosed then
        syncAirStarts()
        notice(site.label .. "跑道关闭。暂停起飞，最后一次命中 15 分钟后修复。")
        env.info("[Coastline] runway closed " .. site.name)
    end
end

local function rebuildHangar(site, hangar)
    local data = {dead=false}
    for k, v in pairs(HangarTemplates[hangar.name]) do data[k] = v end
    local nation = site.owner == BLUE and country.id.USA or country.id.RUSSIA
    local old = StaticObject.getByName(hangar.name)
    if old and old:isExist() then old:destroy() end
    return coalition.addStaticObject(nation, data)
end

local function infrastructure(site, now)
    if site.closed and now >= site.reopen then
        site.closed = false
        if homeFlags[site.id] then
            act.setUserFlag(homeFlags[site.id], 0)
        end
        notice(site.label .. "跑道已修复。")
        env.info("[Coastline] runway repaired " .. site.name)
    end
    local capacity = 0
    for i, hangar in ipairs(site.hangars) do
        if not hangar.lost then
            if hangar.rebuild and now >= hangar.rebuild then
                local ok, obj = pcall(rebuildHangar, site, hangar)
                if ok and obj then
                    hangar.rebuild = nil
                else
                    hangar.rebuild = now + 15
                    env.warning("[Coastline] retry rebuild " .. hangar.name .. " " .. tostring(obj))
                end
            end
            local obj = not hangar.rebuild and StaticObject.getByName(hangar.name)
            if obj and obj:isExist() and obj:getLife() > 0 then
                hangar.seen = true
                capacity = capacity + 1
                if not winner and hangar.owner ~= site.owner then
                    if hangar.owner then act.removeMark(hangar.mark) end
                    act.markToCoalition(hangar.mark, site.label .. " 机库 " .. i,
                        obj:getPoint(), site.owner == BLUE and RED or BLUE, true)
                    hangar.owner = site.owner
                end
            elseif hangar.seen then
                hangar.lost = true
                if hangar.owner then act.removeMark(hangar.mark) end
                hangar.owner = nil
                env.info("[Coastline] hangar lost " .. hangar.name)
            end
        end
    end
    if capacity < site.capacity then
        notice(site.label .. "机库受损。本场玩家与 AI 合计上限降至 " .. capacity .. " 架。")
    end
    site.capacity = capacity
end

-- Only a change of ownership resets the facilities. Recreate even surviving
-- buildings so DCS assigns all targets and kill credit to the new coalition.
local function refreshFacilities(site, now)
    site.closed, site.reopen, site.capacity = false, nil, 0
    for _, h in ipairs(site.hangars) do
        if h.owner then act.removeMark(h.mark) end
        h.owner, h.seen, h.lost, h.rebuild = nil, false, false, now
    end
    infrastructure(site, now)
end

local function living(name)
    local u = Unit.getByName(name)
    if u and u:isExist() and u:getLife() > 0 then return u end
end

local function spawnVehicle(site, name, kind, pos, i, isAA)
    local x, y = pos[1], pos[2]
    local nation = site.owner == BLUE and country.id.USA or country.id.RUSSIA
    local data = {
        name=name .. "-grp", task="Ground Nothing", start_time=0, x=x, y=y,
        hidden=false, visible=false, route={}, tasks={}, units={{
            name=name, type=kind, skill="Average", x=x, y=y,
            heading=(i*2.3)%6.28, playerCanDrive=false,
        }},
    }
    local group = assert(coalition.addGroup(nation, Group.Category.GROUND, data), "Cannot create " .. name)
    Ground.register(site, group, name, kind, isAA == true)
end

-- These units persist even when the front moves or there are no players nearby.
local function deployAA(site)
    site.defenses = {}
    for i, pos in ipairs(FieldConfig[site.id].aa) do
        local name = "Coast-AA-" .. site.id .. "-" .. i
        local kind = aaTypes[site.owner][i]
        spawnVehicle(site, name, kind, pos, i, true)
        site.defenses[i] = {name=name, kind=kind, mark=9000+site.id*10+i}
    end
end

local function updateAA(site)
    local n = 0
    for i, g in ipairs(site.defenses) do
        local u = living(g.name)
        if u then n = n + 1 end
        if u and not winner then
            if not g.shown then
                act.markToCoalition(g.mark, site.label .. " 防空 " .. i .. "  " .. g.kind,
                    u:getPoint(), site.owner == BLUE and RED or BLUE, true)
                g.shown = true
            end
        elseif g.shown then
            act.removeMark(g.mark)
            g.shown = false
        end
    end
    site.aaCount = n
    return n
end

-- Count airframes once by launch slot. Flying over another field never
-- transfers a berth. Deck aircraft have no entry in SlotOrigin.
local function countPlayers()
    local occupied, seen = {[BLUE]={}, [RED]={}}, {}
    for _, side in ipairs({BLUE, RED}) do
        for _, u in ipairs(coalition.getPlayers(side) or {}) do
            if u:isExist() and u:getLife() > 0 and u:getPlayerName() then
                local id = u:getID()
                local origin = SlotOrigin[u:getName()] or SlotOrigin[id]
                if origin and not seen[id] then
                    seen[id] = true
                    occupied[side][origin] = (occupied[side][origin] or 0) + 1
                end
            end
        end
    end
    for _, site in ipairs(fields) do
        site.players = occupied[site.owner][site.id] or 0
    end
end

local function fieldReport()
    local lines = {"机场状态  |  每场独立，玩家与巡逻机共用机库"}
    for _, s in ipairs(fields) do
        local state = s.closed and ("关闭，剩 " .. math.max(0, math.ceil(s.reopen - timer.getTime())) .. " 秒") or "开放"
        local ai = Patrol.count(s)
        local free = s.closed and 0 or math.max(0, s.capacity - ai - s.players)
        lines[#lines+1] = sides[s.owner] .. " " .. s.label .. "  |  机库" .. s.capacity ..
            " 玩家" .. s.players .. " 巡逻" .. ai .. " 可出动" .. free .. " 常驻防空" .. s.aaCount ..
            (s.convoy and " 进驻" .. s.convoy.arrived or "") .. " " .. state .. (s.halt and "  巡逻停补" or "")
    end
    return table.concat(lines, "\n")
end

local function setOwner(field, side)
    field:autoCapture(false)
    field:setCoalition(side)
end

local function controlReport(side, showAI)
    local rows = {showAI and "己方巡逻与警戒" or "己方塔台  |  VHF / UHF MHz AM  ·  跑道由原生 ATC 指定"}
    for _, site in ipairs(fields) do
        if site.owner == side then
            local a = AirfieldData[site.id]
            if showAI then
                rows[#rows+1] = site.label .. "  " .. Patrol.status(site) .. "  |  " .. Ground.report(site)
            else
                local nav = a.tacan ~= "" and ("TCN " .. a.tacan) or ("NDB " .. a.ndb)
                rows[#rows+1] = site.label .. "  " .. a.vhf .. " / " .. a.uhf .. "  " .. nav ..
                    (site.closed and "  [封场]" or "")
            end
        end
    end
    if not showAI then
        rows[#rows+1] = "调至可用频段 → 无线电 ATC → 机场 → Inbound。接受指令后按提示报告五边或复飞。"
        rows[#rows+1] = "机场资料以 DCS 原版地图和航图为准。任务封场限制优先于原生 ATC。"
    end
    return table.concat(rows, "\n")
end

local function weatherReport()
    local sec = math.floor((Scenario.start + timer.getTime()) % 86400)
    return string.format("本局时钟 %02d:%02d:%02d  |  %s\n%s\n%s", math.floor(sec/3600),
        math.floor(sec/60)%60, sec%60, Scenario.clock, Scenario.summary, Scenario.note)
end

local function front(side)
    for i=2,#fields-1 do
        local site = fields[side == BLUE and i or #fields + 1 - i]
        if site.owner ~= side then return site end
    end
end

local function rivalInside(side, site)
    local center = site.base:getPoint()
    for _, u in ipairs(coalition.getPlayers(side == BLUE and RED or BLUE) or {}) do
        if u:isExist() and u:getLife() > 0 and u:getPlayerName() then
            local p = u:getPoint()
            if (p.x-center.x)^2 + (p.z-center.z)^2 <= radius^2 then return true end
        end
    end
    return false
end

-- Private closures isolate radio commands, marker IDs and scores by coalition.
local function newTeam(side)
    local team, target, guards, holdStart, lastCount = {}, nil, {}, nil, nil
    local marker = 7000 + side*100
    local function tell(s)
        act.outTextForCoalition(side, MissionTitle .. "  |  " .. sides[side] .. "  " .. s, 10, false)
    end

    -- Every client group has one aircraft. Its crew shares one radio menu and one contract.
    local jobs = {
        {name="前线侦察", points=80, rule="本机进入机场 10 公里内连续 15 秒。"},
        {name="清除防空", points=150, rule="协同清除全部防空车，最后一辆被击毁时本机在 25 公里内。"},
        {name="清除装甲", points=150, rule="协同清除全部装甲车和坦克，最后一辆被击毁时本机在 25 公里内。"},
        {name="截断补给", points=100, rule="协同清除全部补给及通用车辆，最后一辆被击毁时本机在 25 公里内。"},
        {name="接管机场", points=200, rule="全队清场并守圈 60 秒，机场易主时本机在 6 公里圈内。"},
        {name="拦截巡逻", points=120, rule="清除本场巡逻队，最后一架消失时本机在 25 公里内。"},
        {name="封锁跑道", points=160, rule="使目标场跑道关闭，封场时本机在 25 公里内。"},
        {name="摧毁机库", points=100, rule="摧毁一座 F10 标记的目标场机库，结算时本机在 25 公里内。"},
    }
    local categories = {["M 818"]=4, ["Ural-4320-31"]=4}
    local flights, records = {}, {}
    local function garrison(ids, job)
        if target.convoy then
            for _, v in ipairs(target.convoy.members) do
                if v.job == job and v.inside and living(v.name) then ids[#ids+1] = "驻" .. v.index end
            end
        end
        return ids
    end
    local function targets(job)
        if job == 2 then
            local ids = {}
            for i, g in ipairs(target.defenses) do
                if living(g.name) then ids[#ids+1] = tostring(i) end
            end
            return garrison(ids, job)
        end
        if job == 7 then return target.closed and {} or {"跑道"} end
        if job == 8 then
            local ids = {}
            for i, h in ipairs(target.hangars) do
                if h.seen and not h.lost then ids[#ids+1] = tostring(i) end
            end
            return ids
        end
        if job == 6 then
            local ids = {}
            for i=1,Patrol.count(target) do ids[i] = tostring(i) end
            return ids
        end
        if job == 1 or job == 5 or not lastCount then return nil end
        local ids = {}
        for _, g in ipairs(guards) do
            if g.job == job and living(g.name) then ids[#ids+1] = tostring(g.index) end
        end
        return garrison(ids, job)
    end

    local function send(f, msg)
        act.outTextForGroup(f.id, MissionTitle .. "  |  " .. msg, 14, false)
    end

    local function leaderboard(f)
        local rows, lines = {}, {"本局积分  /  以飞行员昵称记录"}
        for pilot, rec in pairs(records) do
            rows[#rows+1] = {name=pilot, score=rec.score}
        end
        table.sort(rows, function(a, b)
            if a.score == b.score then return a.name < b.name end
            return a.score > b.score
        end)
        for i=1, math.min(#rows, 8) do
            lines[#lines+1] = i .. ".  " .. rows[i].name .. "  " .. rows[i].score .. " 分"
        end
        lines[#lines+1] = "我的积分  " .. f.rec.score .. " 分"
        send(f, table.concat(lines, "\n"))
    end

    local function board(f)
        if not target then return leaderboard(f) end
        local lines = {sides[side] .. "  " .. target.label .. "  |  无线电 → 领取任务"}
        for i, job in ipairs(jobs) do
            local names, ids = {}, targets(i)
            for _, other in pairs(flights) do
                if other.job == i then names[#names+1] = other.pilot end
            end
            table.sort(names)
            local state = "可领取"
            if f.rec.done[i] then state = "已完成"
            elseif ids and #ids == 0 then state = "已结束"
            elseif f.job == i then state = "进行中"
            elseif i == 8 then state = "剩 " .. #ids .. " 座"
            elseif ids and i ~= 7 then state = "剩 " .. #ids .. (i == 6 and " 架" or " 辆") end
            lines[#lines+1] = job.name .. "  +" .. job.points .. "  " .. state ..
                (#names > 0 and ("  /  " .. table.concat(names, "、")) or "")
        end
        lines[#lines+1] = "每机一次一项。可以与队友同领，每站每项只结算一次。"
        send(f, table.concat(lines, "\n"))
    end

    local function details(f, prefix)
        if not f.job then return send(f, "未领取任务。选择“任务看板”查看分工。") end
        local job = jobs[f.job]
        local lines = {(prefix or "进行中") .. "  " .. target.label .. "  /  " ..
            job.name .. "  +" .. job.points, job.rule}
        local ids = targets(f.job)
        if f.job == 7 then
            lines[#lines+1] = target.closed and "跑道已关闭" or "跑道开放"
        elseif f.job == 2 then
            lines[#lines+1] = "F10 防空编号  " .. table.concat(ids, "、") .. (target.convoy and "（驻为进驻车队）" or "")
        elseif f.job == 8 then
            lines[#lines+1] = "F10 机库编号  " .. table.concat(ids, "、")
        elseif f.job == 6 then
            lines[#lines+1] = "该场巡逻机剩余 " .. #ids .. " 架"
        elseif ids then
            lines[#lines+1] = #ids > 0 and "F10 守军编号  " .. table.concat(ids, "、") ..
                (target.convoy and "（驻为进驻车队）" or "") or "正在结算"
        elseif f.job == 1 then
            lines[#lines+1] = "连续侦察  " .. (f.since and math.floor(timer.getTime()-f.since) or 0) .. "/15 秒"
        elseif holdStart then
            lines[#lines+1] = "全队守圈  " .. math.floor(timer.getTime()-holdStart) .. "/60 秒"
        elseif not lastCount then
            lines[#lines+1] = "防空已就位。距机场 25 公里内激活其余守军。"
        else
            lines[#lines+1] = "剩余守军  " .. lastCount .. " 辆"
        end
        send(f, table.concat(lines, "\n"))
    end

    local function command(arg)
        local f, key = arg.flight, arg.key
        -- A stale radio callback must never control the next occupant of the same slot.
        if flights[f.id] ~= f or not f.plane:isExist() or f.plane:getPlayerName() ~= f.pilot then return end
        if key == "scores" then return leaderboard(f) end
        if key == "fields" then return send(f, fieldReport()) end
        if key == "convoys" then return send(f, Convoy.report(side)) end
        if key == "awacs" then return send(f, Awacs.report(side)) end
        if key == "carrier" then return send(f, Carrier.report(side)) end
        if key == "atc" then return send(f, controlReport(side, false)) end
        if key == "ai" then return send(f, controlReport(side, true)) end
        if type(key) == "string" and key:sub(1,3) == "ad:" then
            return send(f, airportCard(AirfieldData[tonumber(key:sub(4))]))
        end
        if key == "wx" then return send(f, weatherReport()) end
        if not target then return send(f, "战役已结束，可查看本局积分。") end
        if key == "board" then return board(f) end
        if key == "mine" then return details(f) end
        if key == "cancel" then
            if not f.job then return details(f) end
            local old = jobs[f.job].name
            f.job, f.since = nil, nil
            return send(f, "已放弃  " .. old .. "。可以领取新任务。")
        end
        if f.job == key then return details(f, "已领取") end
        if f.job then return send(f, "请先放弃当前任务，再领取其他任务。") end
        if f.rec.done[key] then return send(f, "本站已完成该任务，请选择其他任务。") end
        local ids = targets(key)
        if ids and #ids == 0 then return send(f, "该任务已结束，请选择其他任务。") end
        f.job, f.since, f.capacity = key, nil, target.capacity
        details(f, "已领取")
    end

    local function addMenu(f)
        local root = missionCommands.addSubMenuForGroup(f.id, menuTitle)
        f.menu = root
        local function add(path, text, key)
            missionCommands.addCommandForGroup(f.id, text, path, command, {flight=f, key=key})
        end
        add(root, "任务看板", "board")
        local sub = missionCommands.addSubMenuForGroup(f.id, "领取任务", root)
        for i, job in ipairs(jobs) do add(sub, job.name .. "  +" .. job.points, i) end
        add(root, "我的任务", "mine")
        add(root, "机场状态", "fields")
        local list = missionCommands.addSubMenuForGroup(f.id, "机场资料", root)
        for _, section in ipairs(directory) do
            local page = missionCommands.addSubMenuForGroup(f.id, section[1], list)
            for i = 2, #section do
                local a = AirfieldData[section[i]]
                add(page, a.icao .. " " .. a.zh, "ad:" .. a.id)
            end
        end
        add(root, "驻军车队", "convoys")
        local nav = missionCommands.addSubMenuForGroup(f.id, "飞行管制与导航", root)
        add(nav, "预警机", "awacs")
        add(nav, "航母", "carrier")
        add(nav, "机场管制", "atc")
        add(nav, "巡逻状态", "ai")
        add(nav, "天气与时间", "wx")
        add(root, "放弃任务", "cancel")
        add(root, "本局积分", "scores")
        send(f, "无线电 F10 其他 → " .. menuTitle .. " → 领取任务。\n" ..
            (target and "当前机场  " .. target.label .. "  " .. target.name or "战役已结束"))
    end

    -- Use the same five-second sample for multiplayer menus, scaling and capture.
    local function playersNear(site)
        local center, seen = site and site.base:getPoint(), {}
        local n, closest = 0, math.huge
        for _, plane in ipairs(coalition.getPlayers(side) or {}) do
            if plane:isExist() and plane:getLife() > 0 then
                local pilot, group = plane:getPlayerName(), plane:getGroup()
                local id = group and group:getID()
                if pilot and id and not seen[id] then
                    seen[id] = true
                    local f = flights[id]
                    if not f or f.pilot ~= pilot or f.unitId ~= plane:getID() then
                        if f and f.menu then missionCommands.removeItemForGroup(id, f.menu) end
                        if not records[pilot] then
                            local rec = {score=0, done={}, completed={}}
                            if target then rec.completed[target.id] = rec.done end
                            records[pilot] = rec
                        end
                        f = {id=id, pilot=pilot, rec=records[pilot], plane=plane, unitId=plane:getID()}
                        flights[id] = f
                        addMenu(f)
                    end
                    f.plane = plane
                    if center then
                        local p = plane:getPoint()
                        f.distance = math.sqrt((p.x-center.x)^2 + (p.z-center.z)^2)
                        closest = math.min(closest, f.distance)
                    end
                    n = n + 1
                end
            end
        end
        for id, f in pairs(flights) do
            if not seen[id] then
                if f.menu then missionCommands.removeItemForGroup(id, f.menu) end
                flights[id] = nil
            end
        end
        return n, closest <= alertRadius, closest <= radius
    end

    local function settle(f, earned)
        local i = f.job
        f.job, f.since = nil, nil
        if not earned then return send(f, jobs[i].name .. "已结束，未满足范围或时间要求。") end
        if f.rec.done[i] then return end
        f.rec.done[i] = true
        f.rec.score = f.rec.score + jobs[i].points
        send(f, "已完成  " .. jobs[i].name .. "  +" .. jobs[i].points ..
            "  |  本局 " .. f.rec.score .. " 分")
    end

    local function updateJobs(now)
        for _, f in pairs(flights) do
            if f.job == 1 then
                if f.distance > 10000 then f.since = nil
                elseif not f.since then f.since = now
                elseif now - f.since >= 15 then settle(f, true) end
            elseif f.job == 8 and target.capacity < f.capacity then
                settle(f, f.distance <= alertRadius)
            elseif f.job and f.job ~= 5 then
                local ids = targets(f.job)
                if ids and #ids == 0 then settle(f, f.distance <= alertRadius) end
            end
        end
    end

    local function activate(site, planes)
        local count = 2 + math.max(2, math.min(5, planes))
        local types = site.owner == BLUE and blueTypes or redTypes
        for i = 2, count+1 do
            local name = "Coast-" .. site.id .. "-" .. i
            local kind = types[i-1]
            spawnVehicle(site, name, kind, site.positions[i], i)
            guards[#guards+1] = {name=name, index=i, kind=kind, job=categories[kind] or 3, mark=marker+10+i}
        end
        lastCount = count + site.aaCount
        tell(site.label .. "守军已出现，共 " .. lastCount .. " 辆。F10 地图已标出目标。")
        env.info("[Coastline] " .. site.name .. " activated, aircraft=" .. planes .. ", guards=" .. lastCount)
    end

    local function remaining()
        local n = target.aaCount + (target.convoy and target.convoy.arrived or 0)
        for _, g in ipairs(guards) do
            local u = living(g.name)
            if u then
                n = n + 1
                if not g.shown then
                    act.markToCoalition(g.mark, "守军 " .. g.index .. "  " .. g.kind .. "  /  " ..
                        jobs[g.job].name, u:getPoint(), side, true)
                    g.shown = true
                end
            elseif g.shown then
                act.removeMark(g.mark)
                g.shown = false
            end
        end
        return n
    end

    local function status()
        if winner then return tell(sides[winner] .. "控制全部四座争夺机场，战役结束。") end
        if not target then return end
        local head = target.label .. "  " .. target.name .. "  |  敌机 " .. Patrol.count(target) .. " 架  |  "
        if not lastCount then
            tell(head .. "常驻防空 " .. target.aaCount .. " 辆。进入 25 公里内激活其余守军。")
        elseif lastCount > 0 then
            tell(head .. "剩余守军 " .. lastCount .. " 辆。查看 F10 目标标记。")
        elseif Patrol.count(target) > 0 then
            tell(head .. "地面已清。击落该场剩余巡逻机。")
        elseif holdStart then
            tell(head .. "守圈还需 " .. math.max(0, math.ceil(holdSeconds - timer.getTime() + holdStart)) .. " 秒。")
        else
            tell(head .. "6 公里圈内只留己方玩家飞机，连续 60 秒即可占领。")
        end
    end

    function team.focus(site)
        if target == site and not winner then return end
        if target then
            act.removeMark(marker)
            act.removeMark(marker+1)
            target.halt = false
            for _, g in ipairs(guards) do
                if g.shown then act.removeMark(g.mark) end
                local u = living(g.name)
                if u then u:destroy() end
            end
            for _, f in pairs(flights) do
                if f.job then
                    send(f, "前线已变化，原任务已结束。" .. (winner and "" or "请重新领取。"))
                    f.job, f.since = nil, nil
                end
            end
        end
        target, guards, holdStart, lastCount = site, {}, nil, nil
        if not site then return status() end
        -- A captured field relies on its real convoy, even after a total loss.
        if site.convoy then lastCount = site.aaCount + site.convoy.arrived end
        for _, record in pairs(records) do
            record.done = record.completed[site.id] or {}
            record.completed[site.id] = record.done
        end
        local point = site.base:getPoint()
        act.markToCoalition(marker, "进攻  " .. site.label .. "  " .. site.name .. "  |  清场后守圈 60 秒", point, side, true)
        act.circleToAll(side, marker+1, point, radius, {1,0.55,0.1,1}, {1,0.55,0.1,0.05}, 2, true)
        tell("当前目标  " .. site.label .. "  " .. site.name .. "。打开无线电 F10 任务中心领取任务。")
    end

    local function capture(site, now)
        setOwner(site.base, side)
        if site.base:getCoalition() ~= side then return end
        for _, f in pairs(flights) do
            if f.job then settle(f, f.job == 5 and f.distance <= radius) end
        end
        site.owner, site.halt = side, false
        refreshFacilities(site, now)
        Convoy.replace(site)
        countPlayers()
        deployAA(site)
        updateAA(site)
        act.setUserFlag(1000 + site.id, side)
        Patrol.update(site, now)
        env.info("[Coastline] " .. site.name .. " captured by " .. side .. " hangars=" .. site.capacity ..
            " defenses=" .. site.aaCount .. " patrol=" .. Patrol.count(site))
        notice(site.label .. "已被" .. sides[side] .. "占领。跑道已开放，机库 " .. site.capacity ..
            "/" .. #site.hangars .. "，防空 " .. site.aaCount .. "，巡逻 " .. Patrol.count(site) .. "。")
    end

    function team.tick(now)
        local planes, close, inside = playersNear(target)
        if winner or not target then return end
        if not lastCount then
            if not close then return updateJobs(now) end
            activate(target, planes)
        end
        local old = lastCount
        lastCount = remaining()
        target.halt = lastCount == 0
        updateJobs(now)
        local blocked = lastCount > 0 or Patrol.count(target) > 0 or not inside or rivalInside(side, target)
        if blocked then
            if holdStart then tell("圈内失去独占，占领计时已重置。")
            elseif old ~= lastCount then status() end
            holdStart = nil
        elseif not holdStart then
            holdStart = now
            tell(target.label .. "已清场。保持圈内只有己方玩家飞机，60 秒后占领。")
        elseif now - holdStart >= holdSeconds then
            capture(target, now)
        elseif now - holdStart == 30 or now - holdStart == 50 then
            status()
        end
    end

    missionCommands.addCommandForCoalition(side, MissionTitle .. "  |  查看当前目标与进度", nil, status)
    return team
end

for _, site in ipairs(fields) do
    site.base = assert(Airbase.getByName(site.name), "Missing airbase " .. site.name)
    setOwner(site.base, site.owner)
    site.hangars = {}
    site.capacity, site.players = 0, 0
    deployAA(site)
    if homeFlags[site.id] then act.setUserFlag(homeFlags[site.id], 0) end
    for i=1,FieldConfig[site.id].hangars do
        site.hangars[i] = {name="Hangar-" .. site.id .. "-" .. i, mark=8000 + 10*site.id+i}
    end
end
Runway.init(fields, onHit)
Carrier.init()
Awacs.init()
Convoy.init(fields, living, radius)
local teams = {[BLUE]=newTeam(BLUE), [RED]=newTeam(RED)}
teams[BLUE].focus(front(BLUE))
teams[RED].focus(front(RED))
local announced = false
local function tick(now)
    local airborne, hangars, defenses = 0, 0, 0
    Carrier.update(now)
    Awacs.update(now)
    Ground.update(now)
    countPlayers()
    for _, site in ipairs(fields) do
        infrastructure(site, now)
        hangars = hangars + site.capacity
        defenses = defenses + updateAA(site)
        Convoy.update(site, now, winner)
        airborne = airborne + Patrol.update(site, now)
    end
    if not announced or (now >= 60 and announced == "initial") then
        local ships = 0
        for _, name in ipairs({"CVN-74 Stennis", "CV Admiral Kuznetsov"}) do
            local ship = Unit.getByName(name)
            if ship and ship:isExist() then ships = ships + 1 end
        end
        env.info("[Coastline] airfields=" .. #fields .. " CAP=" .. airborne ..
            " carriers=" .. ships .. " hangars=" .. hangars .. " defenses=" .. defenses ..
            " AWACS=" .. Awacs.count() .. " t=" .. math.floor(now))
        announced = now >= 60 and "verified" or "initial"
    end
    -- Resolve both attacks before reassigning objectives so a simultaneous exchange is fair.
    teams[BLUE].tick(now)
    teams[RED].tick(now)
    syncAirStarts()
    Convoy.dispatchPending(now)
    if winner then return end
    if not front(BLUE) then winner = BLUE elseif not front(RED) then winner = RED end
    if winner then
        act.setUserFlag(900, winner == BLUE and 1 or 2)
        act.setUserFlag(winner == BLUE and 910 or 920, 1)
        teams[BLUE].focus(nil)
        teams[RED].focus(nil)
        for _, site in ipairs(fields) do
            updateAA(site)
            Convoy.update(site, now, winner)
            for _, h in ipairs(site.hangars) do
                if h.owner then act.removeMark(h.mark); h.owner = nil end
            end
        end
    else
        teams[BLUE].focus(front(BLUE))
        teams[RED].focus(front(RED))
    end
end
local function run(_, now)
    local ok, why = pcall(tick, now)
    if not ok then
        env.error("[Coastline] " .. tostring(why))
        return now + 30
    end
    return now + (winner and 15 or step)
end
env.info("[Coastline] ready: " .. MissionTitle .. ", two sides, six fields, two carriers")
env.info("[Coastline] weather " .. Scenario.log)
timer.scheduleFunction(run, nil, run(nil, timer.getTime()))
