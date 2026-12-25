TeamMap = TeamMap or {}

TeamMap.MOD_ID = "TeamMap"
TeamMap.VERSION = "1.0.0"

TeamMap.CMD_REQUEST_SYNC = "requestSync"
TeamMap.CMD_SYNC = "sync"

TeamMap.MODE_FACTION = 1
TeamMap.MODE_SAFEHOUSE = 2
TeamMap.MODE_BOTH = 3
TeamMap.MODE_ALL = 4

-- High-contrast palette readable on both parchment and dark maps
TeamMap.PALETTE = {
    { r = 0.22, g = 0.85, b = 0.45 }, -- emerald
    { r = 0.20, g = 0.72, b = 1.00 }, -- sky blue
    { r = 1.00, g = 0.68, b = 0.18 }, -- amber
    { r = 0.96, g = 0.36, b = 0.56 }, -- rose
    { r = 0.66, g = 0.46, b = 1.00 }, -- violet
    { r = 0.16, g = 0.88, b = 0.82 }, -- teal
    { r = 1.00, g = 0.90, b = 0.24 }, -- gold
    { r = 0.98, g = 0.46, b = 0.24 }, -- orange
    { r = 0.52, g = 0.94, b = 0.26 }, -- lime
    { r = 0.48, g = 0.66, b = 1.00 }, -- periwinkle
}

TeamMap.DEAD_COLOR = { r = 0.90, g = 0.24, b = 0.24 }

function TeamMap.getOption(name, fallback)
    if SandboxVars and SandboxVars.TeamMap and SandboxVars.TeamMap[name] ~= nil then
        return SandboxVars.TeamMap[name]
    end
    return fallback
end

function TeamMap.getTeamMode()
    local mode = tonumber(TeamMap.getOption("TeamMode", TeamMap.MODE_BOTH))
    if mode ~= 1 and mode ~= 2 and mode ~= 3 and mode ~= 4 then
        return TeamMap.MODE_BOTH
    end
    return mode
end

function TeamMap.getUpdateIntervalMs()
    local ms = tonumber(TeamMap.getOption("UpdateIntervalMs", 1000)) or 1000
    if ms < 250 then ms = 250 end
    if ms > 5000 then ms = 5000 end
    return ms
end

function TeamMap.hashString(str)
    local h = 5381
    if not str then return 0 end
    for i = 1, #str do
        h = (h * 33 + string.byte(str, i)) % 2147483647
    end
    return h
end

function TeamMap.getPlayerColor(username)
    local idx = (TeamMap.hashString(username) % #TeamMap.PALETTE) + 1
    local c = TeamMap.PALETTE[idx]
    return c.r, c.g, c.b
end

function TeamMap.clamp(val, minVal, maxVal)
    if val < minVal then return minVal end
    if val > maxVal then return maxVal end
    return val
end

function TeamMap.round1(val)
    return math.floor(val * 10 + 0.5) / 10
end

function TeamMap.round2(val)
    return math.floor(val * 100 + 0.5) / 100
end

function TeamMap.distance2D(x1, y1, x2, y2)
    local dx = x2 - x1
    local dy = y2 - y1
    return math.sqrt(dx * dx + dy * dy)
end

function TeamMap.formatDistance(dist)
    local unitM = getTextOrNull and getTextOrNull("IGUI_TeamMap_Meters") or "m"
    local unitKm = getTextOrNull and getTextOrNull("IGUI_TeamMap_Kilometers") or "km"
    if dist < 1000 then
        return tostring(math.floor(dist + 0.5)) .. unitM
    end
    return string.format("%.1f%s", dist / 1000, unitKm)
end

function TeamMap.getDisplayName(entry)
    if entry.n and entry.n ~= "" then
        return entry.n
    end
    return entry.u or "?"
end

function TeamMap.getModeLabel(mode)
    if mode == TeamMap.MODE_FACTION then
        return getTextOrNull("IGUI_TeamMap_Mode_Faction") or "Faction"
    elseif mode == TeamMap.MODE_SAFEHOUSE then
        return getTextOrNull("IGUI_TeamMap_Mode_Safehouse") or "Safehouse"
    elseif mode == TeamMap.MODE_ALL then
        return getTextOrNull("IGUI_TeamMap_Mode_All") or "Everyone"
    end
    return getTextOrNull("IGUI_TeamMap_Mode_Both") or "Faction & Safehouse"
end
