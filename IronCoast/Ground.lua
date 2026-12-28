-- Native DCS ground options. Values match MissionEditor's me_action_db and
-- rts_point_tasks. The simulator still owns detection, targeting and damage.
local Ground = {}
do
    local ROE, DISPERSE, ALARM = 0, 8, 9
    local FIRE, RETURN, HOLD, AUTO, RED = 2, 3, 4, 0, 2
    local sites, alertTime, reported = {}, 90, false
    local cargo = {["M 818"]=true, ["Ural-4320-31"]=true}

    -- Never ask a freshly created ground group for an individual controller.
    -- Apply changes on a later tick and keep unchanged orders intact.
    local function apply(record, alarm, roe)
        if record.alarm == alarm and record.roe == roe then return end
        local group = record.group
        if not group or not group:isExist() then return end
        local ctrl = group:getController()
        if not ctrl or not ctrl.setOption then return end
        -- Airport positions must stay clear of taxiways. Keep the moving
        -- group on its road as well, including while crossing bridges.
        if not record.alarm then ctrl:setOption(DISPERSE, 0) end
        if record.alarm ~= alarm then ctrl:setOption(ALARM, alarm) end
        if record.roe ~= roe then ctrl:setOption(ROE, roe) end
        record.alarm, record.roe = alarm, roe
    end

    local function orders(record, alarm, roe)
        local ok, reason = pcall(apply, record, alarm, roe)
        if not ok and not record.warned then
            env.warning("[Coastline] ground options " .. tostring(reason))
            record.warned = true
        end
    end

    function Ground.register(site, group, name, kind, isAA)
        local g = sites[site]
        if not g or g.side ~= site.owner then
            g = {side=site.owner, cars={}, alert=0}
            sites[site] = g
        end
        g.cars[name] = {group=group, aa=isAA, cargo=cargo[kind], ready=timer.getTime()+1}
    end

    -- DCS may return no inventory for an unarmed vehicle. Mark a vehicle as
    -- empty only after observing ammunition, and honor subsequent resupply.
    local function ammo(v, u, now)
        if v.cargo or not u.getAmmo or (v.nextAmmo and v.nextAmmo > now) then return false end
        v.nextAmmo = now+15
        local ok, stores = pcall(u.getAmmo, u)
        if not ok or type(stores) ~= "table" then return false end
        local n = 0
        for _, item in pairs(stores) do n = n + (item.count or 0) end
        local fired = v.stock and n < v.stock
        if n > 0 or v.stock then
            v.stock, v.empty = n, n == 0
        end
        return fired
    end

    local function sample(g, now)
        local total, damaged, empty = 0, 0, 0
        for name, v in pairs(g.cars) do
            local u = Unit.getByName(name)
            local life = u and u:isExist() and u:getLife() or 0
            if life <= 0 then
                -- One immediately destroyed battery can put its surviving
                -- neighbors on alert. Scripted cleanup of a wave cannot.
                if v.aa and v.life then g.alert = now+alertTime end
                if v.life or now > v.ready+10 then g.cars[name] = nil end
            else
                total = total+1
                v.initial = v.initial or (u.getLife0 and u:getLife0()) or life
                local fired = ammo(v, u, now)
                if fired or life < (v.life or v.initial) then g.alert = now+alertTime end
                v.life = life
                if life < v.initial then damaged = damaged+1 end
                if v.empty then empty = empty+1 end
            end
        end
        local active = now < g.alert
        for _, v in pairs(g.cars) do
            if now >= v.ready and v.life then
                if v.cargo or v.empty then
                    orders(v, AUTO, HOLD)
                elseif v.life < v.initial*0.35 then
                    orders(v, AUTO, RETURN)
                else
                    orders(v, active and RED or AUTO, (active or v.aa) and FIRE or RETURN)
                end
            end
        end
        g.status = total == 0 and "无固定守军" or active and "加强警戒" or "常规警戒"
        if damaged > 0 then g.status = g.status .. " 受损" .. damaged end
        if empty > 0 then g.status = g.status .. " 缺弹" .. empty end
    end

    function Ground.update(now)
        for site, g in pairs(sites) do
            if g.side == site.owner then sample(g, now) else sites[site] = nil end
        end
        -- One startup check allows the host to confirm actual controller
        -- acceptance without printing a log line per vehicle or per tick.
        if not reported and now >= 10 then
            local seen, configured = 0, 0
            for _, g in pairs(sites) do
                for _, v in pairs(g.cars) do
                    if v.aa then
                        seen = seen+1
                        if v.roe then configured = configured+1 end
                    end
                end
            end
            env.info("[Coastline] ground AA options=" .. configured .. "/" .. seen)
            reported = true
        end
    end

    function Ground.report(site)
        local g = sites[site]
        return g and g.side == site.owner and (g.status or "部署中") or "无固定守军"
    end

    -- A convoy is one DCS group. Red alarm can immobilize some mobile
    -- vehicles, so reserve it for the end of the actual road route.
    function Ground.column(c, now)
        if now < c.started+1 or c.count == 0 then return end
        local active = c.stationed or c.arrived > 0 or now < (c.alert or 0)
        orders(c, c.stationed and RED or AUTO, active and FIRE or RETURN)
    end
end
