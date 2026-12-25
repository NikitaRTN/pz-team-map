require "TeamMap_Shared"
require "ISUI/Maps/ISWorldMap"
require "ISUI/Maps/ISMiniMap"

TeamMap.Client = TeamMap.Client or {}
local Client = TeamMap.Client

local PREFS_FILE = "TeamMap_client.ini"
local STALE_TIMEOUT_MS = 12000
local SNAP_DISTANCE = 150
local LERP_SPEED = 8.0

Client.members = Client.members or {}
Client.memberList = Client.memberList or {}
Client.dataVersion = Client.dataVersion or 0
Client.serverMode = TeamMap.MODE_BOTH
Client.lastTickMs = 0
Client.lastRequestMs = 0
Client.hoveredMember = nil
Client.hooksInstalled = false

Client.prefs = Client.prefs or {
    showWorldMap = true,
    showMiniMap = true,
    showNames = true,
    showMiniMapPointers = true,
    hideVanillaRemote = false,
}

local function parseBool(str, fallback)
    if str == "true" or str == "1" then return true end
    if str == "false" or str == "0" then return false end
    return fallback
end

function Client.loadPrefs()
    if not getFileReader then return end
    local reader = getFileReader(PREFS_FILE, false)
    if not reader then return end
    local line = reader:readLine()
    while line do
        local key, val = string.match(line, "^([%w_]+)%s*=%s*(.+)$")
        if key and val and Client.prefs[key] ~= nil then
            Client.prefs[key] = parseBool(val, Client.prefs[key])
        end
        line = reader:readLine()
    end
    reader:close()
end

function Client.savePrefs()
    if not getFileWriter then return end
    local writer = getFileWriter(PREFS_FILE, true, false)
    if not writer then return end
    writer:write("showWorldMap=" .. tostring(Client.prefs.showWorldMap) .. "\n")
    writer:write("showMiniMap=" .. tostring(Client.prefs.showMiniMap) .. "\n")
    writer:write("showNames=" .. tostring(Client.prefs.showNames) .. "\n")
    writer:write("showMiniMapPointers=" .. tostring(Client.prefs.showMiniMapPointers) .. "\n")
    writer:write("hideVanillaRemote=" .. tostring(Client.prefs.hideVanillaRemote) .. "\n")
    writer:close()
end

function Client.applyVanillaVisibility()
    if not isClient() then return end
    local showVanilla = not Client.prefs.hideVanillaRemote
    if ISWorldMap_instance and ISWorldMap_instance.mapAPI then
        if ISWorldMap_instance.mapAPI:getBoolean("RemotePlayers") ~= showVanilla then
            ISWorldMap_instance.mapAPI:setBoolean("RemotePlayers", showVanilla)
        end
    end
    local playerNum = 0
    if getPlayerMiniMap then
        local mm = getPlayerMiniMap(playerNum)
        if mm and mm.inner and mm.inner.mapAPI then
            if mm.inner.mapAPI:getBoolean("RemotePlayers") ~= showVanilla then
                mm.inner.mapAPI:setBoolean("RemotePlayers", showVanilla)
            end
        end
    end
end

function Client.requestSync(force)
    if not isClient() then return end
    local player = getPlayer()
    if not player then return end
    local now = getTimestampMs()
    if not force and (now - Client.lastRequestMs < 1000) then return end
    Client.lastRequestMs = now
    sendClientCommand(player, TeamMap.MOD_ID, TeamMap.CMD_REQUEST_SYNC, {})
end

function Client.rebuildSortedList()
    local list = {}
    for _, m in pairs(Client.members) do
        list[#list + 1] = m
    end
    table.sort(list, function(a, b)
        local na = string.lower(TeamMap.getDisplayName(a))
        local nb = string.lower(TeamMap.getDisplayName(b))
        if na == nb then
            return (a.u or "") < (b.u or "")
        end
        return na < nb
    end)
    Client.memberList = list
    Client.dataVersion = (Client.dataVersion or 0) + 1
end

function Client.onServerCommand(module, command, args)
    if module ~= TeamMap.MOD_ID then return end
    if command ~= TeamMap.CMD_SYNC then return end
    if not args then return end

    local now = getTimestampMs()
    if args.mode then
        Client.serverMode = tonumber(args.mode) or TeamMap.MODE_BOTH
    end

    local seen = {}
    local players = args.players or {}
    for i = 1, #players do
        local p = players[i]
        if p and p.u then
            seen[p.u] = true
            local existing = Client.members[p.u]
            local r, g, b = TeamMap.getPlayerColor(p.u)
            local tx = tonumber(p.x) or 0
            local ty = tonumber(p.y) or 0

            if existing then
                local moveDist = TeamMap.distance2D(existing.targetX, existing.targetY, tx, ty)
                -- Derive smooth heading from movement when player moves noticeably (great for vehicles)
                if moveDist > 0.35 then
                    local mdx = (tx - existing.targetX) / moveDist
                    local mdy = (ty - existing.targetY) / moveDist
                    existing.moveDx = mdx
                    existing.moveDy = mdy
                    existing.lastMoveMs = now
                end

                if TeamMap.distance2D(existing.x, existing.y, tx, ty) > SNAP_DISTANCE then
                    existing.x = tx
                    existing.y = ty
                end

                existing.targetX = tx
                existing.targetY = ty
                existing.z = tonumber(p.z) or 0
                existing.n = p.n or p.u
                existing.dx = tonumber(p.dx) or 0
                existing.dy = tonumber(p.dy) or 0
                existing.d = p.d == true
                existing.v = p.v == true
                existing.t = p.t
                existing.fc = p.fc
                existing.rel = p.rel or "all"
                existing.lastSeenMs = now
                existing.r = r
                existing.g = g
                existing.b = b
            else
                Client.members[p.u] = {
                    u = p.u,
                    n = p.n or p.u,
                    x = tx,
                    y = ty,
                    targetX = tx,
                    targetY = ty,
                    z = tonumber(p.z) or 0,
                    dx = tonumber(p.dx) or 0,
                    dy = tonumber(p.dy) or 0,
                    moveDx = 0,
                    moveDy = 0,
                    lastMoveMs = 0,
                    d = p.d == true,
                    v = p.v == true,
                    t = p.t,
                    fc = p.fc,
                    rel = p.rel or "all",
                    lastSeenMs = now,
                    r = r,
                    g = g,
                    b = b,
                }
            end
        end
    end

    for u in pairs(Client.members) do
        if not seen[u] then
            Client.members[u] = nil
        end
    end

    Client.rebuildSortedList()
end

local function onTick()
    if not isClient() then return end
    local now = getTimestampMs()
    if Client.lastTickMs == 0 then
        Client.lastTickMs = now
        return
    end
    local dt = (now - Client.lastTickMs) / 1000.0
    Client.lastTickMs = now
    if dt <= 0 or dt > 1.0 then
        dt = 0.016
    end

    local alpha = TeamMap.clamp(dt * LERP_SPEED, 0, 1)
    local removed = false

    for u, m in pairs(Client.members) do
        if now - m.lastSeenMs > STALE_TIMEOUT_MS then
            Client.members[u] = nil
            removed = true
        else
            m.x = m.x + (m.targetX - m.x) * alpha
            m.y = m.y + (m.targetY - m.y) * alpha
        end
    end

    if removed then
        Client.rebuildSortedList()
    end
end

function Client.getHeading(m, now)
    local dx = m.dx or 0
    local dy = m.dy or 0
    if m.v and m.lastMoveMs and (now - m.lastMoveMs < 3500) then
        local mlen = math.sqrt((m.moveDx or 0) * (m.moveDx or 0) + (m.moveDy or 0) * (m.moveDy or 0))
        if mlen > 0.1 then
            dx = m.moveDx / mlen
            dy = m.moveDy / mlen
        end
    end
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 0.01 then
        return 0, 0, false
    end
    return dx / len, dy / len, true
end

function Client.getScreenDirection(mapAPI, m, sx, sy, now)
    if not TeamMap.getOption("ShowDirection", true) or m.d then
        return 0, 0, false
    end
    local dx, dy, valid = Client.getHeading(m, now)
    if not valid then
        return 0, 0, false
    end
    local fx = mapAPI:worldToUIX(m.x + dx * 2, m.y + dy * 2)
    local fy = mapAPI:worldToUIY(m.x + dx * 2, m.y + dy * 2)
    local vx = fx - sx
    local vy = fy - sy
    local vlen = math.sqrt(vx * vx + vy * vy)
    if vlen < 0.001 then
        return 0, 0, false
    end
    return vx / vlen, vy / vlen, true
end

function Client.drawChevron(ui, sx, sy, ux, uy, size, r, g, b, a)
    local px = -uy
    local py = ux

    local outline = size + 2.0
    local otipX = sx + ux * outline
    local otipY = sy + uy * outline
    local oleftX = sx - ux * outline * 0.72 + px * outline * 0.70
    local oleftY = sy - uy * outline * 0.72 + py * outline * 0.70
    local onotchX = sx - ux * outline * 0.20
    local onotchY = sy - uy * outline * 0.20
    local orightX = sx - ux * outline * 0.72 - px * outline * 0.70
    local orightY = sy - uy * outline * 0.72 - py * outline * 0.70
    ui:drawPolygon(nil, otipX, otipY, oleftX, oleftY, onotchX, onotchY, orightX, orightY, 0.04, 0.05, 0.07, a * 0.92)

    local tipX = sx + ux * size
    local tipY = sy + uy * size
    local leftX = sx - ux * size * 0.72 + px * size * 0.68
    local leftY = sy - uy * size * 0.72 + py * size * 0.68
    local notchX = sx - ux * size * 0.24
    local notchY = sy - uy * size * 0.24
    local rightX = sx - ux * size * 0.72 - px * size * 0.68
    local rightY = sy - uy * size * 0.72 - py * size * 0.68
    ui:drawPolygon(nil, tipX, tipY, leftX, leftY, notchX, notchY, rightX, rightY, r, g, b, a)
end

function Client.drawDiamond(ui, sx, sy, size, r, g, b, a)
    local o = size + 2.0
    ui:drawPolygon(nil, sx, sy - o, sx + o, sy, sx, sy + o, sx - o, sy, 0.04, 0.05, 0.07, a * 0.92)
    ui:drawPolygon(nil, sx, sy - size, sx + size, sy, sx, sy + size, sx - size, sy, r, g, b, a)
end

function Client.drawDeadCross(ui, sx, sy, size, a)
    local o = size + 1.0
    ui:drawPolygon(nil, sx, sy - o, sx + o, sy, sx, sy + o, sx - o, sy, 0.08, 0.04, 0.04, a * 0.85)
    local s = size * 0.65
    ui.javaObject:DrawLine(nil, sx - s, sy - s, sx + s, sy + s, 2.5, 0.96, 0.24, 0.24, a)
    ui.javaObject:DrawLine(nil, sx + s, sy - s, sx - s, sy + s, 2.5, 0.96, 0.24, 0.24, a)
end

function Client.drawVehicleBadge(ui, bx, by, r, g, b, a)
    -- Compact stylized car silhouette
    ui:drawRect(bx - 1, by + 2, 12, 6, a * 0.88, 0.05, 0.07, 0.09)
    ui:drawRect(bx + 1, by, 8, 4, a * 0.88, 0.05, 0.07, 0.09)
    ui:drawRect(bx, by + 3, 10, 4, a, r, g, b)
    ui:drawRect(bx + 2, by + 1, 6, 3, a, math.min(1, r + 0.15), math.min(1, g + 0.15), math.min(1, b + 0.15))
    -- Wheels
    ui:drawRect(bx + 1, by + 6, 2, 2, a, 0.92, 0.95, 0.98)
    ui:drawRect(bx + 7, by + 6, 2, 2, a, 0.92, 0.95, 0.98)
end

function Client.getMarkerColor(m)
    if m.d then
        return TeamMap.DEAD_COLOR.r, TeamMap.DEAD_COLOR.g, TeamMap.DEAD_COLOR.b
    end
    return m.r or 0.22, m.g or 0.85, m.b or 0.45
end

function Client.getLabelText(m, localPlayer)
    local name = TeamMap.getDisplayName(m)
    if m.t and m.t ~= "" then
        name = "[" .. m.t .. "] " .. name
    end
    local showDist = TeamMap.getOption("ShowDistance", true)
    if showDist and localPlayer then
        local dist = TeamMap.distance2D(localPlayer:getX(), localPlayer:getY(), m.x, m.y)
        return name .. " - " .. TeamMap.formatDistance(dist)
    end
    return name
end

local function drawTooltip(ui, m, localPlayer, mx, my)
    local font = UIFont.Small
    local tm = getTextManager()
    local lineH = tm:getFontHeight(font)
    local lines = {}

    local title = TeamMap.getDisplayName(m)
    if m.t and m.t ~= "" then
        title = "[" .. m.t .. "] " .. title
    end
    lines[#lines + 1] = title

    if m.u and m.u ~= m.n then
        lines[#lines + 1] = m.u
    end

    local relKey = "IGUI_TeamMap_Rel_" .. (m.rel or "all")
    local relText = getTextOrNull(relKey) or (m.rel or "all")
    if m.d then
        relText = relText .. " - " .. (getTextOrNull("IGUI_TeamMap_Dead") or "Dead")
    elseif m.v then
        relText = relText .. " - " .. (getTextOrNull("IGUI_TeamMap_InVehicle") or "In vehicle")
    end
    lines[#lines + 1] = relText

    if localPlayer then
        local dist = TeamMap.distance2D(localPlayer:getX(), localPlayer:getY(), m.x, m.y)
        local coords = string.format("%d, %d", math.floor(m.x), math.floor(m.y))
        if m.z and m.z ~= 0 then
            coords = coords .. " - " .. (getText("IGUI_TeamMap_Floor", m.z) or ("Z" .. m.z))
        end
        lines[#lines + 1] = TeamMap.formatDistance(dist) .. " - " .. coords
    end

    lines[#lines + 1] = getTextOrNull("IGUI_TeamMap_ClickCenter") or "LMB: center on player"

    local maxW = 0
    for i = 1, #lines do
        local w = tm:MeasureStringX(font, lines[i])
        if w > maxW then maxW = w end
    end

    local padX = 10
    local padY = 6
    local bw = math.ceil(maxW) + padX * 2 + 12
    local bh = #lines * (lineH + 2) + padY * 2 - 2

    local bx = mx + 16
    local by = my - bh * 0.5
    if bx + bw > ui.width - 10 then
        bx = mx - bw - 14
    end
    if by < 10 then by = 10 end
    if by + bh > ui.height - 10 then by = ui.height - bh - 10 end

    local r, g, b = Client.getMarkerColor(m)
    ui:drawRect(bx, by, bw, bh, 0.90, 0.05, 0.07, 0.10)
    ui:drawRectBorder(bx, by, bw, bh, 0.85, 0.25, 0.30, 0.36)
    ui:drawRect(bx, by, 3, bh, 1.0, r, g, b)

    local ty = by + padY
    for i = 1, #lines do
        if i == 1 then
            ui:drawText(lines[i], bx + padX + 2, ty, 1.0, 1.0, 1.0, 1.0, font)
        elseif i == #lines then
            ui:drawText(lines[i], bx + padX + 2, ty, 0.65, 0.82, 0.98, 0.92, font)
        else
            ui:drawText(lines[i], bx + padX + 2, ty, 0.80, 0.84, 0.88, 0.95, font)
        end
        ty = ty + lineH + 2
    end
end

function Client.renderWorldMap(ui)
    Client.hoveredMember = nil
    if not isClient() then return end
    if not Client.prefs.showWorldMap then return end
    if not ui or not ui.mapAPI then return end
    local list = Client.memberList
    if #list == 0 then return end

    local now = getTimestampMs()
    local mapAPI = ui.mapAPI
    local localPlayer = ui.character or getSpecificPlayer(ui.playerNum or 0)
    local mx, my = ui:getMouseX(), ui:getMouseY()
    local overChild = ui.isMouseOverChild and ui:isMouseOverChild() or false

    local font = UIFont.Small
    local tm = getTextManager()
    local fontH = tm:getFontHeight(font)
    local hovered = nil
    local hoveredDistSq = 18 * 18
    local placedLabels = {}

    for i = 1, #list do
        local m = list[i]
        local sx = mapAPI:worldToUIX(m.x, m.y)
        local sy = mapAPI:worldToUIY(m.x, m.y)

        if sx >= -40 and sy >= -40 and sx <= ui.width + 40 and sy <= ui.height + 40 then
            local r, g, b = Client.getMarkerColor(m)

            -- Optional faction tag accent halo
            if m.fc and not m.d then
                ui:drawPolygon(nil,
                    sx, sy - 12,
                    sx + 12, sy,
                    sx, sy + 12,
                    sx - 12, sy,
                    m.fc.r, m.fc.g, m.fc.b, 0.28)
            end

            if m.d then
                Client.drawDeadCross(ui, sx, sy, 8.5, 0.95)
            else
                local ux, uy, hasDir = Client.getScreenDirection(mapAPI, m, sx, sy, now)
                if hasDir then
                    Client.drawChevron(ui, sx, sy, ux, uy, 9.5, r, g, b, 1.0)
                else
                    Client.drawDiamond(ui, sx, sy, 7.5, r, g, b, 1.0)
                end
            end

            -- Track hover target for tooltip & click-to-center
            if not overChild then
                local dx = mx - sx
                local dy = my - sy
                local d2 = dx * dx + dy * dy
                if d2 <= hoveredDistSq then
                    hoveredDistSq = d2
                    hovered = m
                end
            end

            if Client.prefs.showNames then
                local label = Client.getLabelText(m, localPlayer)
                local tw = math.ceil(tm:MeasureStringX(font, label))
                local vehPad = (m.v and not m.d) and 15 or 0
                local bw = tw + 20 + vehPad
                local bh = fontH + 4
                local bx = math.floor(sx - bw * 0.5)
                local by = math.floor(sy - 13 - bh)

                -- Simple vertical overlap nudge so stacked teammates stay readable
                for j = 1, #placedLabels do
                    local p = placedLabels[j]
                    if bx < p.x2 and bx + bw > p.x1 and by < p.y2 and by + bh > p.y1 then
                        by = p.y1 - bh - 2
                    end
                end
                placedLabels[#placedLabels + 1] = { x1 = bx, y1 = by, x2 = bx + bw, y2 = by + bh }

                ui:drawRect(bx, by, bw, bh, 0.78, 0.04, 0.06, 0.09)
                ui:drawRect(bx, by, 3, bh, 0.98, r, g, b)

                local textX = bx + 9
                if m.v and not m.d then
                    Client.drawVehicleBadge(ui, textX, by + math.floor((bh - 8) * 0.5), r, g, b, 1.0)
                    textX = textX + vehPad
                end
                ui:drawText(label, textX, by + 2, 1.0, 1.0, 1.0, 0.98, font)
            end
        end
    end

    if hovered then
        Client.hoveredMember = hovered
        drawTooltip(ui, hovered, localPlayer, mx, my)
    end
end

function Client.renderMiniMap(ui)
    if not isClient() then return end
    if not Client.prefs.showMiniMap then return end
    if not ui or not ui.mapAPI then return end
    local list = Client.memberList
    if #list == 0 then return end

    local now = getTimestampMs()
    local mapAPI = ui.mapAPI
    local localPlayer = getSpecificPlayer(ui.playerNum or 0)
    local w = ui.width
    local h = ui.height
    if w <= 10 or h <= 10 then return end

    local cx = w * 0.5
    local cy = h * 0.5
    local edgePad = 12
    local allowPointers = Client.prefs.showMiniMapPointers and TeamMap.getOption("AllowMiniMapPointers", true)
    local showDist = TeamMap.getOption("ShowDistance", true)
    local font = UIFont.Small
    local tm = getTextManager()
    local fontH = tm:getFontHeight(font)

    ui:setStencilRect(0, 0, w, h)

    for i = 1, #list do
        local m = list[i]
        local sx = mapAPI:worldToUIX(m.x, m.y)
        local sy = mapAPI:worldToUIY(m.x, m.y)
        local r, g, b = Client.getMarkerColor(m)

        local inside = sx >= edgePad and sx <= w - edgePad and sy >= edgePad and sy <= h - edgePad
        if inside then
            if m.d then
                Client.drawDeadCross(ui, sx, sy, 6.0, 0.92)
            else
                local ux, uy, hasDir = Client.getScreenDirection(mapAPI, m, sx, sy, now)
                if hasDir then
                    Client.drawChevron(ui, sx, sy, ux, uy, 6.8, r, g, b, 1.0)
                else
                    Client.drawDiamond(ui, sx, sy, 5.5, r, g, b, 1.0)
                end
            end

            if Client.prefs.showNames then
                local name = TeamMap.getDisplayName(m)
                local tw = math.ceil(tm:MeasureStringX(font, name))
                local nw = tw + 12
                local bx = math.floor(sx - nw * 0.5)
                local by = math.floor(sy - 9 - fontH - 2)
                if bx >= 2 and bx + nw <= w - 2 and by >= 2 then
                    ui:drawRect(bx, by, nw, fontH + 2, 0.68, 0.04, 0.06, 0.09)
                    ui:drawText(name, bx + 6, by + 1, 1.0, 1.0, 1.0, 0.95, font)
                end
            end
        elseif allowPointers then
            local vx = sx - cx
            local vy = sy - cy
            local vlen = math.sqrt(vx * vx + vy * vy)
            if vlen > 0.01 then
                local ux = vx / vlen
                local uy = vy / vlen
                local maxX = cx - edgePad
                local maxY = cy - edgePad
                local tx = math.abs(ux) > 0.001 and (maxX / math.abs(ux)) or 999999
                local ty = math.abs(uy) > 0.001 and (maxY / math.abs(uy)) or 999999
                local t = math.min(tx, ty)
                local px = cx + ux * t
                local py = cy + uy * t

                Client.drawChevron(ui, px, py, ux, uy, 6.5, r, g, b, 0.92)

                if showDist and localPlayer then
                    local dist = TeamMap.distance2D(localPlayer:getX(), localPlayer:getY(), m.x, m.y)
                    local dText = TeamMap.formatDistance(dist)
                    local tw = math.ceil(tm:MeasureStringX(font, dText))
                    local lx = TeamMap.clamp(px - ux * 16 - tw * 0.5, 5, w - tw - 7)
                    local ly = TeamMap.clamp(py - uy * 16 - fontH * 0.5, 4, h - fontH - 4)
                    ui:drawRect(lx - 4, ly - 1, tw + 8, fontH + 2, 0.68, 0.04, 0.06, 0.09)
                    ui:drawText(dText, lx, ly, 0.95, 0.98, 1.0, 0.92, font)
                end
            end
        end
    end

    ui:clearStencilRect()
end

local function installHooks()
    if Client.hooksInstalled then return end
    Client.hooksInstalled = true

    local origWorldMapPrerender = ISWorldMap.prerender
    function ISWorldMap:prerender()
        origWorldMapPrerender(self)
        Client.renderWorldMap(self)
    end

    local origWorldMapShow = ISWorldMap.ShowWorldMap
    function ISWorldMap.ShowWorldMap(playerNum, centerX, centerY, zoom)
        origWorldMapShow(playerNum, centerX, centerY, zoom)
        if isClient() then
            Client.applyVanillaVisibility()
            Client.requestSync(true)
        end
    end

    local origWorldMapMouseUp = ISWorldMap.onMouseUp
    function ISWorldMap:onMouseUp(x, y)
        local wasDragging = self.dragging
        local dragMoved = self.dragMoved
        local handled = origWorldMapMouseUp(self, x, y)
        if wasDragging and not dragMoved and isClient() and Client.hoveredMember then
            if not (self.symbolsUI and self.symbolsUI.currentTool) then
                local m = Client.hoveredMember
                self.mapAPI:transitionTo(m.x, m.y, self.mapAPI:getZoomF())
                return true
            end
        end
        return handled
    end

    local origMiniMapPrerender = ISMiniMapInner.prerender
    function ISMiniMapInner:prerender()
        origMiniMapPrerender(self)
        Client.renderMiniMap(self)
    end

    local origMiniMapInit = ISMiniMap.InitPlayer
    function ISMiniMap.InitPlayer(playerNum)
        local mm = origMiniMapInit(playerNum)
        if mm and mm.inner and mm.inner.mapAPI and isClient() and Client.prefs.hideVanillaRemote then
            mm.inner.mapAPI:setBoolean("RemotePlayers", false)
        end
        return mm
    end
end

local function onGameStart()
    Client.loadPrefs()
    Client.members = {}
    Client.memberList = {}
    Client.lastTickMs = 0
    Client.lastRequestMs = 0
    if isClient() then
        Client.applyVanillaVisibility()
        Client.requestSync(true)
    end
end

installHooks()
Events.OnGameStart.Add(onGameStart)
Events.OnServerCommand.Add(Client.onServerCommand)
Events.OnTick.Add(onTick)
