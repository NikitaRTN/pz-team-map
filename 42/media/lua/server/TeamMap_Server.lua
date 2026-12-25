if not isServer() then return end

require "TeamMap_Shared"

TeamMap.Server = TeamMap.Server or {}
local Server = TeamMap.Server

Server.lastBroadcastMs = 0
Server.lastSentCount = {}
Server.lastRequestMs = {}
Server.lastPruneMs = 0

local function isAdminViewer(player)
    if not player then return false end
    if player.getRole then
        local role = player:getRole()
        if role and Capability and Capability.SeesInvisiblePlayers and role:hasCapability(Capability.SeesInvisiblePlayers) then
            return true
        end
    end
    if player.getAccessLevel then
        local access = player:getAccessLevel()
        if access == "admin" or access == "Admin" then
            return true
        end
    end
    return false
end

local function buildPlayerEntry(player, showInVehicle)
    local username = player:getUsername()
    if not username or username == "" then return nil end

    local displayName = username
    if player.getDisplayName then
        local dn = player:getDisplayName()
        if dn and dn ~= "" then
            displayName = dn
        end
    end

    local dx = 0
    local dy = 0
    if player.getForwardDirectionX and player.getForwardDirectionY then
        dx = player:getForwardDirectionX() or 0
        dy = player:getForwardDirectionY() or 0
    end

    local factionName = nil
    local factionTag = nil
    local fc = nil
    if Faction and Faction.getPlayerFaction then
        local fac = Faction.getPlayerFaction(player)
        if fac then
            factionName = fac:getName()
            local tag = fac:getTag()
            if tag and tag ~= "" then
                factionTag = tag
            end
            local col = fac:getTagColor()
            if col and col.getR then
                fc = {
                    r = TeamMap.round2(col:getR()),
                    g = TeamMap.round2(col:getG()),
                    b = TeamMap.round2(col:getB()),
                }
            end
        end
    end

    local inVehicle = false
    if showInVehicle and player.getVehicle and player:getVehicle() ~= nil then
        inVehicle = true
    end

    return {
        player = player,
        u = username,
        factionName = factionName,
        invisible = player.isInvisible and player:isInvisible() or false,
        dead = player.isDead and player:isDead() or false,
        data = {
            u = username,
            n = displayName,
            x = TeamMap.round1(player:getX() or 0),
            y = TeamMap.round1(player:getY() or 0),
            z = math.floor(player:getZ() or 0),
            dx = TeamMap.round2(dx),
            dy = TeamMap.round2(dy),
            d = (player.isDead and player:isDead()) and true or false,
            v = inVehicle,
            t = factionTag,
            fc = fc,
        }
    }
end

local function getRelation(viewerEntry, targetEntry, mode, viewerIsAdmin, adminsSeeAll, showDead)
    if viewerEntry.u == targetEntry.u then return nil end
    if targetEntry.dead and not showDead then return nil end

    local adminOverride = viewerIsAdmin and adminsSeeAll
    if targetEntry.invisible and not adminOverride then return nil end

    local sameFaction = false
    if viewerEntry.factionName and targetEntry.factionName and viewerEntry.factionName == targetEntry.factionName then
        sameFaction = true
    end

    local sameSafehouse = false
    if SafeHouse and SafeHouse.isInSameSafehouse then
        sameSafehouse = SafeHouse.isInSameSafehouse(viewerEntry.u, targetEntry.u) == true
    end

    if mode == TeamMap.MODE_FACTION then
        if sameFaction then return "faction" end
        if adminOverride then return "admin" end
        return nil
    elseif mode == TeamMap.MODE_SAFEHOUSE then
        if sameSafehouse then return "safehouse" end
        if adminOverride then return "admin" end
        return nil
    elseif mode == TeamMap.MODE_ALL then
        if sameFaction and sameSafehouse then return "both" end
        if sameFaction then return "faction" end
        if sameSafehouse then return "safehouse" end
        return "all"
    end

    -- Default: MODE_BOTH (Faction & Safehouse)
    if sameFaction and sameSafehouse then return "both" end
    if sameFaction then return "faction" end
    if sameSafehouse then return "safehouse" end
    if adminOverride then return "admin" end
    return nil
end

local function sendToViewer(viewerEntry, entries, mode, adminsSeeAll, showDead, force)
    local viewerIsAdmin = adminsSeeAll and isAdminViewer(viewerEntry.player) or false
    local list = {}

    for i = 1, #entries do
        local targetEntry = entries[i]
        local rel = getRelation(viewerEntry, targetEntry, mode, viewerIsAdmin, adminsSeeAll, showDead)
        if rel then
            local src = targetEntry.data
            list[#list + 1] = {
                u = src.u,
                n = src.n,
                x = src.x,
                y = src.y,
                z = src.z,
                dx = src.dx,
                dy = src.dy,
                d = src.d,
                v = src.v,
                t = src.t,
                fc = src.fc,
                rel = rel,
            }
        end
    end

    local count = #list
    local prevCount = Server.lastSentCount[viewerEntry.u]
    if not force and count == 0 and prevCount == 0 then
        return
    end

    Server.lastSentCount[viewerEntry.u] = count
    sendServerCommand(viewerEntry.player, TeamMap.MOD_ID, TeamMap.CMD_SYNC, {
        mode = mode,
        players = list,
        serverTime = getTimestampMs(),
    })
end

function Server.collectEntries()
    local online = getOnlinePlayers()
    if not online then return {} end

    local showInVehicle = TeamMap.getOption("ShowInVehicle", true)
    local entries = {}
    for i = 0, online:size() - 1 do
        local p = online:get(i)
        if p then
            local entry = buildPlayerEntry(p, showInVehicle)
            if entry then
                entries[#entries + 1] = entry
            end
        end
    end
    return entries
end

function Server.broadcastAll()
    local entries = Server.collectEntries()
    if #entries == 0 then return end

    local mode = TeamMap.getTeamMode()
    local adminsSeeAll = TeamMap.getOption("AdminsSeeAll", false)
    local showDead = TeamMap.getOption("ShowDeadTeammates", false)

    for i = 1, #entries do
        sendToViewer(entries[i], entries, mode, adminsSeeAll, showDead, false)
    end
end

function Server.sendSingle(player)
    if not player then return end
    local username = player:getUsername()
    if not username or username == "" then return end

    local now = getTimestampMs()
    local lastReq = Server.lastRequestMs[username] or 0
    if now - lastReq < 400 then return end
    Server.lastRequestMs[username] = now

    local entries = Server.collectEntries()
    local viewerEntry = nil
    for i = 1, #entries do
        if entries[i].u == username then
            viewerEntry = entries[i]
            break
        end
    end
    if not viewerEntry then return end

    local mode = TeamMap.getTeamMode()
    local adminsSeeAll = TeamMap.getOption("AdminsSeeAll", false)
    local showDead = TeamMap.getOption("ShowDeadTeammates", false)

    sendToViewer(viewerEntry, entries, mode, adminsSeeAll, showDead, true)
end

local function pruneState(now)
    if now - Server.lastPruneMs < 30000 then return end
    Server.lastPruneMs = now

    local online = getOnlinePlayers()
    if not online then return end
    local alive = {}
    for i = 0, online:size() - 1 do
        local p = online:get(i)
        if p then
            local u = p:getUsername()
            if u then alive[u] = true end
        end
    end

    for u in pairs(Server.lastSentCount) do
        if not alive[u] then
            Server.lastSentCount[u] = nil
        end
    end
    for u in pairs(Server.lastRequestMs) do
        if not alive[u] then
            Server.lastRequestMs[u] = nil
        end
    end
end

local function onTick()
    local now = getTimestampMs()
    local interval = TeamMap.getUpdateIntervalMs()
    if now - Server.lastBroadcastMs < interval then
        return
    end
    Server.lastBroadcastMs = now
    pruneState(now)
    Server.broadcastAll()
end

local function onClientCommand(module, command, player, args)
    if module ~= TeamMap.MOD_ID then return end
    if command == TeamMap.CMD_REQUEST_SYNC then
        Server.sendSingle(player)
    end
end

Events.OnTick.Add(onTick)
Events.OnClientCommand.Add(onClientCommand)
