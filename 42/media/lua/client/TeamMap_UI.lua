require "TeamMap_Shared"
require "TeamMap_Client"
require "ISUI/Maps/ISWorldMap"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISTickBox"
require "ISUI/ISScrollingListBox"

local FONT_HGT_SMALL = getTextManager():getFontHeight(UIFont.Small)
local FONT_HGT_MEDIUM = getTextManager():getFontHeight(UIFont.Medium)
local UI_BORDER = 8
local BUTTON_HGT = FONT_HGT_SMALL + 8

TeamMapPanel = ISPanel:derive("TeamMapPanel")

function TeamMapPanel:createChildren()
    local pad = UI_BORDER
    local w = self.width

    self.titleLabel = ISLabel:new(pad + 2, pad, FONT_HGT_MEDIUM, getText("IGUI_TeamMap_Title"), 1, 1, 1, 1, UIFont.Medium, true)
    self:addChild(self.titleLabel)

    self.closeBtn = ISButton:new(w - pad - 24, pad - 1, 24, 22, "X", self, self.onCloseClick)
    self.closeBtn.borderColor = { r = 0.4, g = 0.45, b = 0.5, a = 0.7 }
    self.closeBtn.backgroundColor = { r = 0.14, g = 0.16, b = 0.20, a = 0.85 }
    self.closeBtn.backgroundColorMouseOver = { r = 0.55, g = 0.20, b = 0.20, a = 0.9 }
    self:addChild(self.closeBtn)

    local refreshLabel = getText("IGUI_TeamMap_Refresh")
    local refreshW = math.max(72, getTextManager():MeasureStringX(UIFont.Small, refreshLabel) + 16)
    self.refreshBtn = ISButton:new(self.closeBtn.x - 4 - refreshW, pad - 1, refreshW, 22, refreshLabel, self, self.onRefreshClick)
    self.refreshBtn.borderColor = { r = 0.35, g = 0.45, b = 0.55, a = 0.7 }
    self.refreshBtn.backgroundColor = { r = 0.12, g = 0.16, b = 0.22, a = 0.85 }
    self:addChild(self.refreshBtn)

    local y = self.titleLabel:getBottom() + 4
    self.modeLabel = ISLabel:new(pad + 2, y, FONT_HGT_SMALL, "", 0.72, 0.78, 0.86, 1.0, UIFont.Small, true)
    self:addChild(self.modeLabel)

    y = self.modeLabel:getBottom() + 6

    local listH = 140
    self.listBox = ISScrollingListBox:new(pad, y, w - pad * 2, listH)
    self.listBox:initialise()
    self.listBox:instantiate()
    self.listBox.itemheight = FONT_HGT_SMALL * 2 + 8
    self.listBox.selected = 0
    self.listBox.font = UIFont.Small
    self.listBox.drawBorder = true
    self.listBox.borderColor = { r = 0.25, g = 0.30, b = 0.36, a = 0.85 }
    self.listBox.backgroundColor = { r = 0.04, g = 0.05, b = 0.08, a = 0.85 }
    self.listBox.doDrawItem = TeamMapPanel.doDrawMemberItem
    self.listBox:setOnMouseDownFunction(self, self.onMemberClicked)
    self.listBox.ownerPanel = self
    self:addChild(self.listBox)

    y = self.listBox:getBottom() + 8

    local rowH = FONT_HGT_SMALL + 2
    self.optTickBox = ISTickBox:new(pad, y, w - pad * 2, rowH, "", self, self.onOptionChanged)
    self.optTickBox:initialise()
    self.optTickBox:addOption(getText("IGUI_TeamMap_Opt_WorldMap"), "showWorldMap")
    self.optTickBox:addOption(getText("IGUI_TeamMap_Opt_MiniMap"), "showMiniMap")
    self.optTickBox:addOption(getText("IGUI_TeamMap_Opt_Names"), "showNames")
    self.optTickBox:addOption(getText("IGUI_TeamMap_Opt_Pointers"), "showMiniMapPointers")
    self.optTickBox:addOption(getText("IGUI_TeamMap_Opt_HideVanilla"), "hideVanillaRemote")
    self.optTickBox:setWidthToFit()
    local neededW = self.optTickBox:getRight() + pad + 8
    if neededW > self.width then
        self:setWidth(neededW)
        self.closeBtn:setX(neededW - pad - 24)
        self.refreshBtn:setX(self.closeBtn.x - 4 - self.refreshBtn.width)
        self.listBox:setWidth(neededW - pad * 2)
    end
    self:addChild(self.optTickBox)

    self:setHeight(self.optTickBox:getBottom() + pad)
    self.lastDataVersion = -1
    self:syncOptionsUI()
end

function TeamMapPanel:syncOptionsUI()
    local prefs = TeamMap.Client.prefs
    self.optTickBox:setSelected(1, prefs.showWorldMap == true)
    self.optTickBox:setSelected(2, prefs.showMiniMap == true)
    self.optTickBox:setSelected(3, prefs.showNames == true)
    self.optTickBox:setSelected(4, prefs.showMiniMapPointers == true)
    self.optTickBox:setSelected(5, prefs.hideVanillaRemote == true)
end

function TeamMapPanel:onOptionChanged(index, selected)
    local key = self.optTickBox.optionData[index]
    if not key then return end
    TeamMap.Client.prefs[key] = selected == true
    TeamMap.Client.savePrefs()
    if key == "hideVanillaRemote" then
        TeamMap.Client.applyVanillaVisibility()
    end
end

function TeamMapPanel:onCloseClick()
    self:setVisible(false)
end

function TeamMapPanel:onRefreshClick()
    TeamMap.Client.requestSync(true)
end

function TeamMapPanel:onMemberClicked(item)
    if not item or not self.mapUI or not self.mapUI.mapAPI then return end
    local zoom = math.max(self.mapUI.mapAPI:getZoomF(), 15.5)
    self.mapUI.mapAPI:transitionTo(item.x, item.y, zoom)
end

function TeamMapPanel:doDrawMemberItem(y, item, alt)
    local m = item.item
    local w = self:getWidth()
    local h = self.itemheight
    local panel = self.ownerPanel
    local localPlayer = panel and panel.mapUI and (panel.mapUI.character or getSpecificPlayer(panel.mapUI.playerNum or 0))

    if self.mouseoverselected == item.index then
        self:drawRect(0, y, w, h - 1, 0.25, 0.22, 0.45, 0.68)
    elseif alt then
        self:drawRect(0, y, w, h - 1, 0.12, 1, 1, 1)
    end
    self:drawRectBorder(0, y, w, h - 1, 0.25, 0.4, 0.45, 0.52)

    local r, g, b = TeamMap.Client.getMarkerColor(m)
    self:drawRect(0, y, 4, h - 1, 1.0, r, g, b)

    local title = TeamMap.getDisplayName(m)
    if m.t and m.t ~= "" then
        title = "[" .. m.t .. "] " .. title
    end
    self:drawText(title, 10, y + 3, 1.0, 1.0, 1.0, 0.98, self.font)

    local rightText = ""
    if localPlayer then
        local dist = TeamMap.distance2D(localPlayer:getX(), localPlayer:getY(), m.x, m.y)
        rightText = TeamMap.formatDistance(dist)
    end
    if rightText ~= "" then
        self:drawTextRight(rightText, w - 8, y + 3, 0.72, 0.88, 1.0, 0.95, self.font)
    end

    local relKey = "IGUI_TeamMap_Rel_" .. (m.rel or "all")
    local sub = getTextOrNull(relKey) or (m.rel or "all")
    if m.d then
        sub = sub .. " - " .. (getTextOrNull("IGUI_TeamMap_Dead") or "Dead")
    elseif m.v then
        sub = sub .. " - " .. (getTextOrNull("IGUI_TeamMap_InVehicle") or "In vehicle")
    end
    self:drawText(sub, 10, y + FONT_HGT_SMALL + 4, 0.68, 0.74, 0.80, 0.90, self.font)

    return y + h
end

function TeamMapPanel:refreshList(force)
    local list = TeamMap.Client.memberList or {}
    local mode = isClient() and TeamMap.Client.serverMode or TeamMap.getTeamMode()
    local modeText = getText("IGUI_TeamMap_Mode", TeamMap.getModeLabel(mode))
    local titleText = getText("IGUI_TeamMap_Title") .. " (" .. tostring(#list) .. ")"
    if self.modeLabel:getName() ~= modeText then
        self.modeLabel:setName(modeText)
    end
    if self.titleLabel:getName() ~= titleText then
        self.titleLabel:setName(titleText)
    end

    local ver = TeamMap.Client.dataVersion or 0
    if not force and self.lastDataVersion == ver then
        return
    end
    self.lastDataVersion = ver

    local prevSelected = nil
    if self.listBox.selected > 0 and self.listBox.items[self.listBox.selected] then
        prevSelected = self.listBox.items[self.listBox.selected].item.u
    end

    self.listBox:clear()
    for i = 1, #list do
        local m = list[i]
        self.listBox:addItem(TeamMap.getDisplayName(m), m)
        if prevSelected and m.u == prevSelected then
            self.listBox.selected = i
        end
    end
end

function TeamMapPanel:onMouseMove(dx, dy)
    if self.moving then
        self.userDragged = true
    end
    ISPanel.onMouseMove(self, dx, dy)
end

function TeamMapPanel:prerender()
    self:drawRect(0, 0, self.width, self.height, 0.90, 0.05, 0.07, 0.10)
    self:drawRectBorder(0, 0, self.width, self.height, 0.92, 0.28, 0.34, 0.42)
    self:refreshList(false)
    ISPanel.prerender(self)
end

function TeamMapPanel:render()
    ISPanel.render(self)
    local list = TeamMap.Client.memberList or {}
    if #list == 0 then
        local text = isClient() and getText("IGUI_TeamMap_Empty_MP") or getText("IGUI_TeamMap_Empty_SP")
        local y = self.listBox.y + 18
        local pad = self.listBox.x + 12
        local maxW = self.listBox.width - 24
        local tm = getTextManager()
        local lineH = FONT_HGT_SMALL + 2
        for para in string.gmatch(text .. "\n", "(.-)\n") do
            local line = ""
            for word in string.gmatch(para, "%S+") do
                local candidate = (line == "") and word or (line .. " " .. word)
                if tm:MeasureStringX(UIFont.Small, candidate) > maxW and line ~= "" then
                    self:drawTextCentre(line, self.width * 0.5, y, 0.72, 0.76, 0.82, 0.92, UIFont.Small)
                    y = y + lineH
                    line = word
                else
                    line = candidate
                end
            end
            if line ~= "" then
                self:drawTextCentre(line, self.width * 0.5, y, 0.72, 0.76, 0.82, 0.92, UIFont.Small)
                y = y + lineH
            end
        end
    end
end

function TeamMapPanel:new(x, y, width, height, mapUI)
    local o = ISPanel.new(self, x, y, width, height)
    o.mapUI = mapUI
    o.backgroundColor = { r = 0.05, g = 0.07, b = 0.10, a = 0.90 }
    o.borderColor = { r = 0.28, g = 0.34, b = 0.42, a = 0.92 }
    o.moveWithMouse = true
    return o
end

local function updateWorldMapWidgets(mapUI)
    if not mapUI or not mapUI.teamMapBtn or not mapUI.buttonPanel then return end
    local count = isClient() and #(TeamMap.Client.memberList or {}) or 0
    local label = getText("IGUI_TeamMap_Button", count)
    local tm = getTextManager()
    local btnW = math.max(96, tm:MeasureStringX(UIFont.Small, label) + 20)
    local btnH = mapUI.buttonPanel.height > 0 and mapUI.buttonPanel.height or BUTTON_HGT

    if mapUI.teamMapBtn:getTitle() ~= label then
        mapUI.teamMapBtn:setTitle(label)
    end
    mapUI.teamMapBtn:setWidth(btnW)
    mapUI.teamMapBtn:setHeight(btnH)
    mapUI.teamMapBtn:setX(mapUI.buttonPanel.x - 10 - btnW)
    mapUI.teamMapBtn:setY(mapUI.buttonPanel.y)

    if mapUI.teamMapPanel and mapUI.teamMapPanel:isVisible() then
        local px = mapUI.teamMapBtn.x + btnW - mapUI.teamMapPanel.width
        local py = mapUI.teamMapBtn.y - 8 - mapUI.teamMapPanel.height
        if px < 10 then px = 10 end
        if px + mapUI.teamMapPanel.width > mapUI.width - 10 then
            px = mapUI.width - mapUI.teamMapPanel.width - 10
        end
        if py < 10 then py = 10 end
        if not mapUI.teamMapPanel.userDragged then
            mapUI.teamMapPanel:setX(px)
            mapUI.teamMapPanel:setY(py)
        end
    end
end

local origCreateChildren = ISWorldMap.createChildren
function ISWorldMap:createChildren()
    origCreateChildren(self)

    local btn = ISButton:new(0, 0, 110, BUTTON_HGT, getText("IGUI_TeamMap_Button", 0), self, function(mapSelf)
        if not mapSelf.teamMapPanel then return end
        local visible = not mapSelf.teamMapPanel:isVisible()
        mapSelf.teamMapPanel:setVisible(visible)
        if visible then
            mapSelf.teamMapPanel.userDragged = false
            mapSelf.teamMapPanel:syncOptionsUI()
            mapSelf.teamMapPanel:refreshList(true)
            if isClient() then
                TeamMap.Client.requestSync(true)
            end
        end
    end)
    btn:initialise()
    btn:instantiate()
    btn.anchorLeft = false
    btn.anchorRight = true
    btn.anchorTop = false
    btn.anchorBottom = true
    btn.backgroundColor = { r = 0.08, g = 0.14, b = 0.20, a = 0.88 }
    btn.backgroundColorMouseOver = { r = 0.14, g = 0.28, b = 0.38, a = 0.95 }
    btn.borderColor = { r = 0.22, g = 0.72, b = 0.56, a = 0.85 }
    btn.textColor = { r = 0.95, g = 0.98, b = 1.0, a = 1.0 }
    self:addChild(btn)
    self.teamMapBtn = btn

    local panel = TeamMapPanel:new(0, 0, 290, 320, self)
    panel:initialise()
    panel:instantiate()
    panel:setVisible(false)
    self:addChild(panel)
    self.teamMapPanel = panel

    updateWorldMapWidgets(self)
end

local origPrerenderUI = ISWorldMap.prerender
function ISWorldMap:prerender()
    origPrerenderUI(self)
    updateWorldMapWidgets(self)
end
