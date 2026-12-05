local addonName, GG = ...

---------------------------------------------------------------------------
-- ElvUI skin
--
-- Called from GG:CreateUI() right after the board is built. Because the
-- board is created lazily (first /gazette), ElvUI and its Skins module are
-- guaranteed to be fully initialised by then.
--
-- Everything is wrapped in pcall so a different ElvUI version can never
-- break the addon: worst case you get the default Blizzard look.
-- Disable with /gazette skin (then /reload).
--
-- Fonts are left alone: the standard Blizzard font objects are used, which
-- ElvUI already restyles globally.
---------------------------------------------------------------------------

local function try(fn, ...)
    if type(fn) == "function" then
        local ok, err = pcall(fn, ...)
        if not ok then GG.skinError = err end
    end
end

local function DoSkin()
    local E = unpack(ElvUI)
    local S = E:GetModule("Skins", true)
    if not S then error("ElvUI Skins module not found") end

    local f = GG.frame

    -- Accent colour = ElvUI's value colour (used for the row hover highlight)
    local c = E.media and E.media.rgbvaluecolor
    if c then
        GG.accent = { c[1], c[2], c[3] }
    else
        GG.accent = { 0.2, 0.6, 1 }
    end

    -- Main window --------------------------------------------------------
    for _, t in ipairs(f.art) do t:Hide() end
    f.portrait:Hide()
    try(f.CreateBackdrop, f, "Transparent")
    if f.backdrop then
        -- cover only the visible part of the panel art
        f.backdrop:ClearAllPoints()
        f.backdrop:SetPoint("TOPLEFT", f, "TOPLEFT", 11, -12)
        f.backdrop:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -32, 76)
    end

    try(S.HandleCloseButton, S, f.close)
    f.close:ClearAllPoints()
    f.close:SetPoint("CENTER", f, "TOPRIGHT", -44, -25)     -- standard panel spot
    f.title:ClearAllPoints()
    f.title:SetPoint("TOP", f, "TOP", -10, -18)     -- centred on the backdrop

    -- Controls -----------------------------------------------------------
    try(S.HandleButton, S, f.clear)
    try(S.HandleEditBox, S, f.search)
    f.search:SetHeight(22)
    -- No art border or portrait here, so the search row lines up with the list edges.
    f.clear:ClearAllPoints()
    f.clear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -40, -43)
    f.search:ClearAllPoints()
    f.search:SetPoint("LEFT", f, "TOPLEFT", 21, -54)
    f.search:SetPoint("RIGHT", f.clear, "LEFT", -6, 0)

    -- List area + scrollbar ----------------------------------------------
    f.list:SetBackdrop(nil)
    try(f.list.SetTemplate, f.list, "Transparent")
    try(S.HandleScrollBar, S, _G["GroupGazetteScrollScrollBar"])

    -- Rows: accent-coloured hover highlight --------------------------------
    for _, row in ipairs(GG.rows) do
        row.hl:SetVertexColor(GG.accent[1], GG.accent[2], GG.accent[3], 0.25)
    end
end

function GG:ApplyElvUISkin()
    if self.skinned or not self.frame then return end
    if not (self.db and self.db.skin) then return end
    if type(ElvUI) ~= "table" then return end

    local ok, err = pcall(DoSkin)
    if ok then
        self.skinned = true
        if self.skinError then
            self.Print("ElvUI skin applied with minor issues: " .. tostring(self.skinError))
        end
    else
        self.Print("ElvUI skin failed, using default look: " .. tostring(err))
    end
end
