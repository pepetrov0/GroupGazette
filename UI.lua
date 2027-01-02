local addonName, GG = ...

local lower, find, format = string.lower, string.find, string.format

local ROW_H, NUM_ROWS = 40, 8
local FRAME_W = 640             -- panel art is 384 wide, stretched in the middle
local LIST_W = FRAME_W - 59     -- art margins: 19 left, 40 right
local ROW_W = LIST_W - 30       -- leaves room for the scrollbar

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function FormatAge(s)
    s = math.floor(s)
    if s < 60 then return s .. "s" end
    return math.floor(s / 60) .. "m"
end

local function NewButton(parent, text, w, h)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetWidth(w)
    b:SetHeight(h)
    b:SetText(text)
    return b
end

local function NewRowFS(parent, w, h, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("MIDDLE")
    fs:SetWidth(w)
    fs:SetHeight(h)
    return fs
end

---------------------------------------------------------------------------
-- Tooltip
---------------------------------------------------------------------------
local function ShowTooltip(row)
    local e = row.entry
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:ClearLines()
    local c = e.class and RAID_CLASS_COLORS[e.class]
    if c then
        GameTooltip:AddLine(e.name, c.r, c.g, c.b)
    else
        GameTooltip:AddLine(e.name, 1, 0.82, 0)
    end
    GameTooltip:AddLine(e.clean, 1, 1, 1, true)
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Channel", e.channel or "?", 0.6, 0.6, 0.6, 1, 1, 1)
    GameTooltip:AddDoubleLine("Posted", FormatAge(GetTime() - e.time) .. " ago", 0.6, 0.6, 0.6, 1, 1, 1)
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: whisper", 0.5, 1, 0.5)
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- View building / row updating
---------------------------------------------------------------------------
local function SortByMessage(a, b)
    if a.l ~= b.l then return a.l < b.l end
    return a.key < b.key
end

GG.view = {}

function GG:BuildView()
    local search = self.state.search
    local view, total = self.view, 0
    wipe(view)                  -- reused: this runs twice a second

    for _, e in pairs(self.entries) do
        total = total + 1
        if search == "" or find(e.haystack, search, 1, true) then
            view[#view + 1] = e
        end
    end

    -- Alphabetical by message text (ties broken by name) so rows keep
    -- their place instead of reshuffling every time someone reposts.
    table.sort(view, SortByMessage)
    self.total = total
end

function GG:UpdateRows()
    local view = self.view
    FauxScrollFrame_Update(self.scroll, #view, NUM_ROWS, ROW_H)
    local offset = FauxScrollFrame_GetOffset(self.scroll)
    local now = GetTime()

    for i = 1, NUM_ROWS do
        local row = self.rows[i]
        local e = view[i + offset]
        if e then
            row.entry = e
            -- like the mailbox: time left, green then red
            local left = max(0, (self.db and self.db.expire or 60) - (now - e.time))
            row.age:SetText(left >= 120 and format("%d min", ceil(left / 60)) or format("%d sec", ceil(left)))
            local col = left > 30 and GREEN_FONT_COLOR or RED_FONT_COLOR
            row.age:SetTextColor(col.r, col.g, col.b)

            local c = e.class and RAID_CLASS_COLORS[e.class]
            if c then row.name:SetTextColor(c.r, c.g, c.b)
            elseif self.vanilla then row.name:SetTextColor(0.8, 0.55, 0) -- darker gold, readable on parchment
            else row.name:SetTextColor(1, 0.82, 0) end
            row.name:SetText(e.name)

            row.msg:SetText(e.clean)

            row.bg:SetVertexColor(1, 1, 1, (not self.vanilla and (i + offset) % 2 == 0) and 0.06 or 0)
            row:Show()
            if GameTooltip:IsOwned(row) then ShowTooltip(row) end
        else
            row.entry = nil
            row:Hide()
        end
    end
end

-- Shared scroll callback, so scrolling doesn't create a closure per event.
local function OnScrollUpdate()
    GG:UpdateRows()
end

-- True while the mouse is resting on one of our rows.
local function MouseOverRow()
    local focus = GetMouseFocus()
    return focus and focus.ggRow and focus:IsShown()
end

-- Rebuilds the panel. While the user hovers an entry the panel is frozen
-- (no new rows, no reordering, no expiry, no timer changes) so the message
-- can be read in peace. Pass force = true for user-driven changes such as
-- dismissing an entry or typing in the search box.
function GG:Refresh(force)
    local f = self.frame
    if not f or not f:IsShown() then return end

    if self.frozen and not force then
        if MouseOverRow() then return end
        self.frozen = false     -- safety net: the row we were hovering is gone
    end

    self:BuildView()
    self:UpdateRows()
    f.count:SetText(format("%d / %d groups", #self.view, self.total))
    f.footer:SetText(format("Expire after %ds", self.db and self.db.expire or 60))
end

-- 3.3.5 can leave children beneath their parent: take the leader's strata and level (one up
-- if it is the parent) and restack them all. leader == frame restacks in place.
local function Follow(frame, leader)
    local function Place(f, strata, level)
        local old, children, offsets = f:GetFrameLevel(), { f:GetChildren() }, {}
        for i, child in ipairs(children) do -- read before moving anything
            offsets[i] = child:GetFrameLevel() - old
            -- backdrops (ElvUI's, or marked .below) belong underneath
            if child ~= f.backdrop and not child.below then offsets[i] = math.max(offsets[i], 1) end
        end
        f:SetFrameStrata(strata)
        f:SetFrameLevel(level)
        for i, child in ipairs(children) do Place(child, strata, math.max(level + offsets[i], 0)) end
    end
    local strata, level = leader:GetFrameStrata(), leader:GetFrameLevel()
    if leader ~= frame then -- above everything in the leader's window, not only its panel
        local function Top(f)
            for _, child in ipairs({ f:GetChildren() }) do
                if child ~= frame and child:IsShown() and child:GetFrameStrata() == strata then
                    level = math.max(level, child:GetFrameLevel())
                    Top(child)
                end
            end
        end
        Top(leader)
        level = level + 1
    end
    Place(frame, strata, level)
end

---------------------------------------------------------------------------
-- Frame construction (built lazily the first time the board is opened,
-- which also guarantees ElvUI is fully initialised before we skin it)
---------------------------------------------------------------------------
function GG:CreateUI()
    if self.frame then return end

    -- Same shell as the character panel: its art and portrait, managed by
    -- the UIPanel system so it docks next to the game's own windows.
    local f = CreateFrame("Frame", "GroupGazetteFrame", UIParent)
    f:SetWidth(FRAME_W)
    f:SetHeight(512)
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetHitRectInsets(0, 30, 0, 75)
    f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, -104)
    f:Hide()
    self.frame = f
    -- High pushable: other panels take the left slot, the board sits beside them.
    UIPanelWindows["GroupGazetteFrame"] = { area = "left", pushable = 5, whileDead = 1 }

    f:SetScript("OnShow", function() GroupGazetteLFDTab:SetChecked(1) GG.frozen = false GG:Refresh(true) end)
    f:SetScript("OnHide", function() GroupGazetteLFDTab:SetChecked(nil) GG.frozen = false GG.withLFD = false end)

    -- Default (non-ElvUI) look
    f.portrait = f:CreateTexture(nil, "BACKGROUND")
    f.portrait:SetWidth(60)
    f.portrait:SetHeight(60)
    f.portrait:SetPoint("TOPLEFT", f, "TOPLEFT", 7, -6)
    SetPortraitToTexture(f.portrait, "Interface\\Icons\\INV_Misc_Note_01")

    f.art = {}
    local function Art(name, w, point, x)
        local t = f:CreateTexture(nil, "BORDER")
        t:SetTexture("Interface\\PaperDollInfoFrame\\UI-Character-General-" .. name)
        t:SetWidth(w)
        t:SetHeight(256)
        t:SetPoint(point, f, point, x or 0, 0)
        f.art[#f.art + 1] = t
        return t
    end
    Art("TopLeft", 256, "TOPLEFT")
    Art("TopRight", 128, "TOPRIGHT")
    Art("BottomLeft", 256, "BOTTOMLEFT")
    Art("BottomRight", 128, "BOTTOMRIGHT")
    -- Middle filler: the plain right half of each left piece, stretched.
    -- Two tiles per side (not stretched): the first mirrored so it continues the left piece's edge, the second continues the mirror.
    local half = (FRAME_W - 384) / 2
    Art("TopLeft", half, "TOPLEFT", 256):SetTexCoord(1, 0.5, 0, 1)
    Art("TopLeft", half, "TOPLEFT", 256 + half):SetTexCoord(0.5, 1, 0, 1)
    Art("BottomLeft", half, "BOTTOMLEFT", 256):SetTexCoord(1, 0.5, 0, 1)
    Art("BottomLeft", half, "BOTTOMLEFT", 256 + half):SetTexCoord(0.5, 1, 0, 1)

    -- Vanilla look: the mail window's parchment art (as in Blizzard's MailFrame.xml); ElvUI keeps its template.
    local vanilla = not (self.db and self.db.skin and type(ElvUI) == "table")
    self.vanilla = vanilla
    if vanilla then
        for i, tex in ipairs({
            "Interface\\ItemTextFrame\\UI-ItemText-TopLeft",
            "Interface\\Spellbook\\UI-SpellbookPanel-TopRight",
            "Interface\\ItemTextFrame\\UI-ItemText-BotLeft",
            "Interface\\Spellbook\\UI-SpellbookPanel-BotRight",
            "Interface\\ItemTextFrame\\UI-ItemText-TopLeft",
            "Interface\\ItemTextFrame\\UI-ItemText-TopLeft",
            "Interface\\ItemTextFrame\\UI-ItemText-BotLeft",
            "Interface\\ItemTextFrame\\UI-ItemText-BotLeft",
        }) do f.art[i]:SetTexture(tex) end
    end

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOP", f, "TOP", 6, -18)
    f.title:SetText("Group Gazette")

    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetPoint("CENTER", f, "TOPRIGHT", -43, -25)  -- seated in the art's corner notch

    ---------------------------------------------------------------- search row
    f.clear = NewButton(f, "Clear", 80, 22)
    f.clear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -46, -43)
    f.clear:SetScript("OnClick", function() GG:Clear() end)

    local sb = CreateFrame("EditBox", "GroupGazetteSearch", f, "InputBoxTemplate")
    sb:SetHeight(20)
    sb:SetPoint("LEFT", f, "TOPLEFT", 82, -54)      -- clear of the portrait
    sb:SetPoint("RIGHT", f.clear, "LEFT", -6, 0)
    sb:SetAutoFocus(false)
    sb:SetMaxLetters(40)
    sb:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    sb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    sb:SetScript("OnTextChanged", function(self)
        GG.state.search = lower(self:GetText() or "")
        GG:Refresh(true)
    end)
    f.search = sb

    ---------------------------------------------------------------- list
    local list = CreateFrame("Frame", nil, f)
    list:SetPoint("TOPLEFT", f, "TOPLEFT", 19, -73)
    list:SetWidth(LIST_W)
    list:SetHeight(NUM_ROWS * ROW_H + 8)
    list:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    list:SetBackdropColor(0, 0, 0, 0.55)
    list:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    if vanilla then list:SetBackdrop(nil) end -- the parchment is the background
    list:EnableMouseWheel(true)
    f.list = list

    local sf = CreateFrame("ScrollFrame", "GroupGazetteScroll", list, "FauxScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", list, "TOPLEFT", 2, -4)
    sf:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -24, 4)
    sf:SetScript("OnVerticalScroll", function(self, offset)
        FauxScrollFrame_OnVerticalScroll(self, offset, ROW_H, OnScrollUpdate)
    end)
    self.scroll = sf

    local function OnWheel(_, delta)
        local bar = _G["GroupGazetteScrollScrollBar"]
        if bar then bar:SetValue(bar:GetValue() - delta * ROW_H * 3) end
    end
    list:SetScript("OnMouseWheel", OnWheel)

    -- Each entry: poster and age on top, full-width message below.
    self.rows = {}
    for i = 1, NUM_ROWS do
        local row = CreateFrame("Button", nil, list)
        row:SetWidth(ROW_W)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", list, "TOPLEFT", 4, -4 - (i - 1) * ROW_H)
        row.ggRow = true
        row:RegisterForClicks("LeftButtonUp")
        row:EnableMouseWheel(true)
        row:SetScript("OnMouseWheel", OnWheel)

        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()           -- same box as the hover highlight
        row.bg:SetTexture("Interface\\Buttons\\WHITE8X8")
        row.bg:SetVertexColor(1, 1, 1, 0)

        row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
        row.hl = row:GetHighlightTexture()
        row.hl:SetVertexColor(1, 0.82, 0, 0.18)
        if vanilla then -- mailbox: quest-title highlight and a thin rule under each entry
            row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
            row.hl = row:GetHighlightTexture()
            row.rule = row:CreateTexture(nil, "ARTWORK")
            row.rule:SetTexture(0.35, 0.2, 0.05, 0.4)
            row.rule:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
            row.rule:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
            row.rule:SetHeight(1)
        end

        -- Both lines hang off the row's middle, so the padding stays symmetric
        -- whatever the font size.
        row.name = NewRowFS(row, ROW_W - 74, 12, "GameFontNormalSmall")
        row.name:SetPoint("LEFT", row, "LEFT", 8, 8)

        row.age = NewRowFS(row, 50, 12, "GameFontDisableSmall")
        row.age:SetPoint("RIGHT", row, "RIGHT", -8, 8)
        row.age:SetJustifyH("RIGHT")

        row.msg = NewRowFS(row, ROW_W - 16, 12, "GameFontHighlightSmall")
        row.msg:SetPoint("LEFT", row, "LEFT", 8, -8)

        row:SetScript("OnClick", function(self)
            local e = self.entry
            if e then ChatFrame_SendTell(e.name) end
        end)
        row:SetScript("OnEnter", function(self)
            GG.frozen = true
            f.footer:SetText("|cffffd100Paused|r while hovering")
            ShowTooltip(self)
        end)
        row:SetScript("OnLeave", function()
            -- Don't refresh here: moving from one row straight onto the next
            -- would shift rows under the cursor. The 0.5s ticker catches up.
            GG.frozen = false
            GameTooltip:Hide()
        end)

        row:Hide()
        self.rows[i] = row
    end

    ---------------------------------------------------------------- footer
    f.footer = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    f.footer:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 8, -11)

    f.count = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.count:SetPoint("TOPRIGHT", list, "BOTTOMRIGHT", -8, -11)

    if self.ApplyElvUISkin then self:ApplyElvUISkin() end
    f:HookScript("OnShow", function(self) Follow(self, LFDParentFrame) end)
end

---------------------------------------------------------------------------
-- Side tab on the dungeon finder; only one of Gazette / Banner is docked at a time
---------------------------------------------------------------------------
local tab = CreateFrame("CheckButton", "GroupGazetteLFDTab", LFDParentFrame)
tab:SetWidth(32)
tab:SetHeight(32)
if BannerLFDTab then    -- Banner loads first (alphabetical): sit below it
    tab:SetPoint("TOPLEFT", BannerLFDTab, "BOTTOMLEFT", 0, -17)
else
    tab:SetPoint("TOPLEFT", LFDParentFrame, "TOPRIGHT", -2, -100)
end
local bg = tab:CreateTexture(nil, "BACKGROUND")
bg:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
bg:SetWidth(64)
bg:SetHeight(64)
bg:SetPoint("TOPLEFT", tab, "TOPLEFT", -3, 11)
tab:SetNormalTexture("Interface\\Icons\\INV_Misc_Note_01")
tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
tab:SetCheckedTexture("Interface\\Buttons\\CheckButtonHilight")
tab:GetCheckedTexture():SetBlendMode("ADD")
tab:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Group Gazette")
end)
tab:SetScript("OnLeave", function() GameTooltip:Hide() end)
tab:SetScript("OnClick", function()
    PlaySound("igCharacterInfoTab")
    if GG.frame and GG.frame:IsShown() then return HideUIPanel(GG.frame) end
    GG:CreateUI()
    HideUIPanel(BannerFrame)
    ShowUIPanel(GG.frame)
    GG.withLFD = GG.frame:IsShown()
    tab:SetChecked(GG.withLFD)
end)

LFDParentFrame:HookScript("OnShow", function(self)
    if not self.sideTabs then -- once, shared with the other addon: make docked panels clear the tabs
        self.sideTabs = true
        self:SetAttribute("UIPanelLayout-width", (self:GetAttribute("UIPanelLayout-width") or self:GetWidth()) + 34)
        UpdateUIPanelPositions(self)
    end
    -- skinned late so ElvUI is ready
    if not tab.skinned and GG.db and GG.db.skin and ElvUI and tab.SetTemplate then
        tab.skinned = true
        bg:Hide()
        local p, rel, rp, x, y = tab:GetPoint()
        if rel == LFDParentFrame then tab:SetPoint(p, rel, rp, x - 1, y) end -- close the 1px gap to ElvUI's backdrop (Gazette follows Banner)
        tab:StyleButton(nil, true) -- flat hover/checked, like ElvUI's spellbook tabs
        tab:SetTemplate("Default", true)
        local t = tab:GetNormalTexture()
        t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        t:SetInside() -- same inset as ElvUI's spellbook tabs
    end
end)
LFDParentFrame:HookScript("OnHide", function()
    -- Only close a board opened from the dungeon finder.
    if GG.withLFD then HideUIPanel(GG.frame) end
end)
