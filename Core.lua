local addonName, GG = ...
_G.GroupGazette = GG

GG.entries = {}
GG.state = { search = "" }

local lower, find, match, gsub, format = string.lower, string.find, string.match, string.gsub, string.format
local GetTime = GetTime
local TAG = "|cff33ff99Group Gazette|r"
local ADDON_VERSION = GetAddOnMetadata("GroupGazette", "Version") or "?"

local function Log(msg)
    DEFAULT_CHAT_FRAME:AddMessage(TAG .. " " .. msg)
end

local function Print(msg)
    Log(msg)
end
GG.Print = Print

local function LogLoad(hint)
    Log("v" .. ADDON_VERSION .. " loaded." .. (hint and (" " .. hint) or ""))
end

---------------------------------------------------------------------------
-- Saved variables
---------------------------------------------------------------------------
local defaults = {
    expire  = 60,       -- seconds before a listing disappears
    hide    = false,    -- hide LFM messages from the chat frames
    sound   = true,     -- play a sound on watch-keyword hits
    skin    = true,     -- apply the ElvUI skin (if ElvUI is loaded)
    watch   = {},       -- keywords that trigger an alert
}

local function CopyDefaults(src, dst)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            CopyDefaults(v, dst[k])
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

---------------------------------------------------------------------------
-- Message parsing
---------------------------------------------------------------------------

-- Strip colour codes, hyperlinks (keeping "[Name]") and raid-target tags.
local function Clean(msg)
    msg = gsub(msg, "|c%x%x%x%x%x%x%x%x", "")
    msg = gsub(msg, "|r", "")
    msg = gsub(msg, "|H.-|h%[?(.-)%]?|h", "[%1]")
    msg = gsub(msg, "%b{}", "")
    return msg
end

-- Only genuine LFM messages: "LFM ...", or the LF1M / LF2M / LF3M variants.
local function IsLFM(l)
    if find(l, "%f[%w]lfm%f[%W]") then return true end
    if find(l, "%f[%w]lf%s*%d+%s*m%f[%W]") then return true end
    return false
end

-- Returns clean, lowercased text for an LFM message, or nil if it is not one.
function GG:Parse(msg)
    if type(msg) ~= "string" or msg == "" then return end
    -- Skip ordinary chatter before building any strings; Clean only alters
    -- text containing "|" or "{".
    if not find(msg, "[Ll][Ff]") and not find(msg, "[|{]") then return end
    local clean = Clean(msg)
    local l = lower(clean)
    if not find(l, "lf", 1, true) then return end      -- cheap early-out
    if not IsLFM(l) then return end
    return clean, l
end

---------------------------------------------------------------------------
-- Entry store
---------------------------------------------------------------------------
local function WatchMatch(e)
    local watch = GG.db and GG.db.watch
    if not watch then return end
    for _, kw in ipairs(watch) do
        if find(e.l, kw, 1, true) then return kw end
    end
end

function GG:OnChat(event, msg, author, channelString, guid)
    if not self.db then return end
    local clean, l = self:Parse(msg)
    if not clean then return end

    local name = match(author or "", "^([^-]+)") or author
    if not name or name == "" then return end

    local key = lower(name)
    local old = self.entries[key]
    local e = old or { key = key, name = name }

    local class = e.class
    if guid and guid ~= "" and GetPlayerInfoByGUID then
        local _, c = GetPlayerInfoByGUID(guid)
        if c then class = c end
    end

    local channel
    if event == "CHAT_MSG_SAY" then
        channel = "Say"
    elseif event == "CHAT_MSG_YELL" then
        channel = "Yell"
    else
        channel = gsub(channelString or "", "^%d+%.%s*", "")
    end

    local isNew = (not old) or (old.clean ~= clean)

    e.class   = class
    e.time    = GetTime()
    e.clean   = clean
    e.l       = l               -- lowercase message text, used for ordering
    e.channel = channel
    self.entries[key] = e

    if isNew then
        e.haystack = l .. " " .. key   -- search target, built once per text
        local kw = WatchMatch(e)
        if kw then
            Print(format("|Hplayer:%s|h[%s]|h: %s (watching \"%s\")",
                name, name, e.clean, kw))
            if self.db.sound then PlaySound("TellMessage") end
        end
    end
end

function GG:Prune()
    if not self.db then return end
    local now, expire = GetTime(), self.db.expire
    for key, e in pairs(self.entries) do
        if now - e.time > expire then self.entries[key] = nil end
    end
end

function GG:Clear()
    for key in pairs(self.entries) do self.entries[key] = nil end
    self:Refresh(true)
end

function GG:Toggle()
    self:CreateUI()
    if self.frame:IsShown() then self.frame:Hide() else self.frame:Show() end
end

-- Stub so Core can call it before UI.lua defines the real one.
function GG:Refresh() end

---------------------------------------------------------------------------
-- Optional: hide LFM spam from the chat frames
---------------------------------------------------------------------------
local function ChatFilter(self, event, msg, author)
    if GG.db and GG.db.hide and GG:Parse(msg) then
        local name = match(author or "", "^([^-]+)") or author
        if name ~= UnitName("player") then
            return true
        end
    end
    return false
end
ChatFrame_AddMessageEventFilter("CHAT_MSG_CHANNEL", ChatFilter)
ChatFrame_AddMessageEventFilter("CHAT_MSG_SAY", ChatFilter)
ChatFrame_AddMessageEventFilter("CHAT_MSG_YELL", ChatFilter)

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("CHAT_MSG_CHANNEL")
frame:RegisterEvent("CHAT_MSG_SAY")
frame:RegisterEvent("CHAT_MSG_YELL")

frame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... == addonName then
            GroupGazetteDB = GroupGazetteDB or {}
            CopyDefaults(defaults, GroupGazetteDB)
            GG.db = GroupGazetteDB
        end
    elseif event == "PLAYER_LOGIN" then
        LogLoad("Type |cffffff00/gazette|r to open the board.")
    else
        local msg, author, _, channelString, _, _, _, _, _, _, _, guid = ...
        GG:OnChat(event, msg, author, channelString, guid)
    end
end)

local acc = 0
frame:SetScript("OnUpdate", function(self, elapsed)
    acc = acc + elapsed
    if acc < 0.5 then return end
    acc = 0
    GG:Prune()
    if GG.frame and GG.frame:IsShown() then GG:Refresh() end
end)

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
local function OnOff(v) return v and "|cff33ff33on|r" or "|cffff4040off|r" end

local function Help()
    Print("commands:")
    print("  |cffffff00/gazette|r - open / close the board")
    print("  |cffffff00/gazette clear|r - empty the board")
    print("  |cffffff00/gazette expire <seconds>|r - how long listings stay (30-900)")
    print("  |cffffff00/gazette watch <keyword>|r - alert when a new LFM mentions it (toggle); |cffffff00/gazette watch|r lists")
    print("  |cffffff00/gazette sound|r - toggle the alert sound")
    print("  |cffffff00/gazette hide|r - toggle hiding LFM messages from chat")
    print("  |cffffff00/gazette skin|r - toggle the ElvUI skin (needs /reload)")
    print("  |cffffff00/gazette reset|r - reset window position")
end

SLASH_GROUPGAZETTE1 = "/gazette"
SLASH_GROUPGAZETTE2 = "/groupgazette"
SlashCmdList["GROUPGAZETTE"] = function(input)
    local db = GG.db
    if not db then return end
    local cmd, rest = match(input or "", "^(%S*)%s*(.-)%s*$")
    cmd = lower(cmd or "")

    if cmd == "" or cmd == "toggle" or cmd == "show" then
        GG:Toggle()
    elseif cmd == "clear" then
        GG:Clear()
        Print("board cleared.")
    elseif cmd == "expire" then
        local s = tonumber(rest)
        if s then
            db.expire = math.max(30, math.min(900, s))
            Print("listings now expire after " .. db.expire .. " seconds.")
        else
            Print("listings expire after " .. db.expire .. " seconds. Use /gazette expire <seconds>.")
        end
    elseif cmd == "watch" then
        rest = lower(rest or "")
        if rest == "" then
            if #db.watch == 0 then
                Print("no watch keywords. Example: |cffffff00/gazette watch icc|r")
            else
                Print("watching: " .. table.concat(db.watch, ", "))
            end
        elseif rest == "clear" then
            wipe(db.watch)
            Print("watch list cleared.")
        else
            for i, kw in ipairs(db.watch) do
                if kw == rest then
                    table.remove(db.watch, i)
                    Print("no longer watching \"" .. rest .. "\".")
                    return
                end
            end
            db.watch[#db.watch + 1] = rest
            Print("now watching \"" .. rest .. "\".")
        end
    elseif cmd == "sound" then
        db.sound = not db.sound
        Print("alert sound " .. OnOff(db.sound))
    elseif cmd == "hide" then
        db.hide = not db.hide
        Print("hiding LFM messages from chat: " .. OnOff(db.hide))
    elseif cmd == "skin" then
        db.skin = not db.skin
        Print("ElvUI skin " .. OnOff(db.skin) .. " - type |cffffff00/reload|r to apply.")
    elseif cmd == "reset" then
        db.pos = nil
        if GG.frame then
            GG.frame:ClearAllPoints()
            GG.frame:SetPoint("CENTER")
        end
        Print("window position reset.")
    else
        Help()
    end
end
