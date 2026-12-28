local ADDON_NAME, ns = ...

local pcall = pcall
local pairs = pairs
local ipairs = ipairs
local type = type
local tostring = tostring
local string_format = string.format
local string_lower = string.lower
local string_match = string.match

local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local C_EditMode = C_EditMode
local C_CVar = C_CVar
local C_Timer = C_Timer
local GetCVar = GetCVar
local SetCVar = SetCVar
local SetActionBarToggles = SetActionBarToggles
local GetActionBarToggles = GetActionBarToggles
local DEFAULT_CHAT_FRAME = DEFAULT_CHAT_FRAME
local issecretvalue = issecretvalue

ns.ADDON_NAME = ADDON_NAME
ns.VERSION = "0.1.2"
ns.PRINT_PREFIX = "|cff6bd9ff[RG's Simple Profiles]|r "

ns.DEFAULTS = {
    enabled = true,
    autoApply = true,
    applyEditMode = true,
    applyActionBars = true,
    applyCVars = true,
    applySuitePositions = true,
    editModeLayoutName = nil,
    actionBars = { true, true, true, true }, -- Bar 2, 3, 4, 5
    cvars = {},
    suitePositions = {},
}

local TRACKED_CVARS = {
    "autoLootDefault",
    "alwaysShowActionBars",
    "lockActionBars",
    "showTargetOfTarget",
    "autoSelfCast",
    "ActionButtonUseKeyDown",
    "nameplateShowAll",
}

local pendingApply = false

function ns.IsSecret(value)
    return value ~= nil and issecretvalue and issecretvalue(value) or false
end

function ns.SafeString(v)
    if v == nil or ns.IsSecret(v) or type(v) ~= "string" then return nil end
    return v
end

function ns.SafeNumber(v)
    if v == nil or ns.IsSecret(v) or type(v) ~= "number" then return nil end
    return v
end

function ns.Print(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage(ns.PRINT_PREFIX .. tostring(msg))
    end
end

local function SafeGetCVar(name)
    local fn = (C_CVar and C_CVar.GetCVar) or GetCVar
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn, name)
    if ok and not ns.IsSecret(v) and v ~= nil then
        return tostring(v)
    end
    return nil
end

local function SafeSetCVar(name, val)
    if InCombatLockdown and InCombatLockdown() then return false end
    local fn = (C_CVar and C_CVar.SetCVar) or SetCVar
    if type(fn) ~= "function" then return false end
    local ok = pcall(fn, name, tostring(val))
    return ok and true or false
end

-- Get current active Blizzard Edit Mode layout name (12.x / Dragonflight+).
function ns.GetActiveEditModeLayoutName()
    if not C_EditMode or not C_EditMode.GetLayouts then
        return nil
    end
    local ok, info = pcall(C_EditMode.GetLayouts)
    if not ok or type(info) ~= "table" then return nil end
    local activeIdx = ns.SafeNumber(info.activeLayout)
    if not activeIdx then return nil end
    -- Preset layouts are 1..2 (Modern=1, Classic=2); custom layouts follow at index 3+.
    if activeIdx == 1 then return "Modern" end
    if activeIdx == 2 then return "Classic" end
    local customIdx = activeIdx - 2
    if type(info.layouts) == "table" and info.layouts[customIdx] then
        return ns.SafeString(info.layouts[customIdx].layoutName)
    end
    return nil
end

function ns.GetAvailableEditModeLayouts()
    local out = { "Modern", "Classic" }
    if C_EditMode and C_EditMode.GetLayouts then
        local ok, info = pcall(C_EditMode.GetLayouts)
        if ok and type(info) == "table" and type(info.layouts) == "table" then
            for i = 1, #info.layouts do
                local l = info.layouts[i]
                local nm = l and ns.SafeString(l.layoutName)
                if nm and nm ~= "" then
                    out[#out + 1] = nm
                end
            end
        end
    end
    return out
end

function ns.ApplyEditModeLayout(targetName)
    if not targetName or targetName == "" then return false end
    if InCombatLockdown and InCombatLockdown() then
        pendingApply = true
        return false
    end
    if not C_EditMode or not C_EditMode.GetLayouts or not C_EditMode.SetActiveLayout then
        return false
    end
    local ok, info = pcall(C_EditMode.GetLayouts)
    if not ok or type(info) ~= "table" then return false end

    local desiredIdx = nil
    if targetName == "Modern" then
        desiredIdx = 1
    elseif targetName == "Classic" then
        desiredIdx = 2
    elseif type(info.layouts) == "table" then
        for i = 1, #info.layouts do
            local l = info.layouts[i]
            if l and ns.SafeString(l.layoutName) == targetName then
                desiredIdx = i + 2
                break
            end
        end
    end

    if not desiredIdx then
        return false
    end
    if ns.SafeNumber(info.activeLayout) == desiredIdx then
        return true
    end
    local emm = _G.EditModeManagerFrame
    local okSet, errSet = pcall(C_EditMode.SetActiveLayout, desiredIdx)
    if emm then
        if emm.SelectLayout then
            local okSel, errSel = pcall(emm.SelectLayout, emm, desiredIdx)
            if not okSel and errSel then
                ns.Print("SelectLayout error: " .. tostring(errSel))
            end
        end
        if emm.UpdateLayoutInfo then
            local okFresh, freshInfo = pcall(C_EditMode.GetLayouts)
            if okFresh and type(freshInfo) == "table" then
                pcall(emm.UpdateLayoutInfo, emm, freshInfo, true)
            end
        end
    end
    if not okSet and errSet then
        ns.Print("SetActiveLayout error: " .. tostring(errSet))
        return false
    end
    ns.Print(string_format("Switched Edit Mode layout to '%s' (idx=%d).", targetName, desiredIdx))
    return true
end

function ns.SaveCurrentProfile()
    if not ns.db then ns.InitDB() end
    -- 1. Edit Mode layout
    local layout = ns.GetActiveEditModeLayoutName()
    if layout then
        ns.db.editModeLayoutName = layout
    end
    -- 2. Action Bar toggles (Bars 2-5)
    if GetActionBarToggles then
        local ok, b1, b2, b3, b4 = pcall(GetActionBarToggles)
        if ok then
            ns.db.actionBars = { b1 and true or false, b2 and true or false, b3 and true or false, b4 and true or false }
        end
    end
    -- 3. Tracked CVars
    ns.db.cvars = {}
    for i = 1, #TRACKED_CVARS do
        local name = TRACKED_CVARS[i]
        local v = SafeGetCVar(name)
        if v ~= nil then
            ns.db.cvars[name] = v
        end
    end
    -- 4. RG's Simple Suite window positions (never overwrites collected data!)
    local pos = {}
    if type(_G.WoWQuestsDB) == "table" then
        pos.questsTracker = {
            point = _G.WoWQuestsDB.trackerPoint,
            relPoint = _G.WoWQuestsDB.trackerRelPoint,
            x = _G.WoWQuestsDB.trackerX,
            y = _G.WoWQuestsDB.trackerY,
        }
    end
    if type(_G.WoWWaypointsDB) == "table" then
        pos.waypointsArrow = {
            point = _G.WoWWaypointsDB.point,
            relPoint = _G.WoWWaypointsDB.relPoint,
            x = _G.WoWWaypointsDB.x,
            y = _G.WoWWaypointsDB.y,
        }
    end
    if type(_G.RGFishingDB) == "table" then
        pos.fishingHUD = {
            point = _G.RGFishingDB.hudPoint,
            relPoint = _G.RGFishingDB.hudRelPoint,
            x = _G.RGFishingDB.hudX,
            y = _G.RGFishingDB.hudY,
        }
    end
    ns.db.suitePositions = pos
    ns.Print("Saved current character profile (Edit Mode: " .. tostring(layout or "none") .. ", action bars, CVars, and window positions).")
end

function ns.ApplyDefaultProfile()
    if not ns.db or not ns.db.enabled then return end
    if InCombatLockdown and InCombatLockdown() then
        pendingApply = true
        return
    end

    -- 1. Edit Mode layout
    if ns.db.applyEditMode and ns.db.editModeLayoutName then
        ns.ApplyEditModeLayout(ns.db.editModeLayoutName)
    end

    -- 2. Action Bar toggles (Bars 2-5)
    if ns.db.applyActionBars and type(ns.db.actionBars) == "table" and SetActionBarToggles then
        local b = ns.db.actionBars
        pcall(SetActionBarToggles, b[1] and true or false, b[2] and true or false, b[3] and true or false, b[4] and true or false)
    end

    -- 3. CVars
    if ns.db.applyCVars and type(ns.db.cvars) == "table" then
        for name, val in pairs(ns.db.cvars) do
            SafeSetCVar(name, val)
        end
    end

    -- 4. RG's Simple Suite window positions
    if ns.db.applySuitePositions and type(ns.db.suitePositions) == "table" then
        local pos = ns.db.suitePositions
        if pos.questsTracker and type(_G.WoWQuestsDB) == "table" then
            local qt = pos.questsTracker
            if qt.point and qt.relPoint and qt.x and qt.y then
                _G.WoWQuestsDB.trackerPoint = qt.point
                _G.WoWQuestsDB.trackerRelPoint = qt.relPoint
                _G.WoWQuestsDB.trackerX = qt.x
                _G.WoWQuestsDB.trackerY = qt.y
                local f = _G.WoWQuestsTracker
                if f and f.ClearAllPoints and f.SetPoint then
                    f:ClearAllPoints()
                    f:SetPoint(qt.point, UIParent, qt.relPoint, qt.x, qt.y)
                end
            end
        end
        if pos.waypointsArrow and type(_G.WoWWaypointsDB) == "table" then
            local wa = pos.waypointsArrow
            if wa.point and wa.relPoint and wa.x and wa.y then
                _G.WoWWaypointsDB.point = wa.point
                _G.WoWWaypointsDB.relPoint = wa.relPoint
                _G.WoWWaypointsDB.x = wa.x
                _G.WoWWaypointsDB.y = wa.y
                local f = _G.WoWWaypointsArrowFrame
                if f and f.ClearAllPoints and f.SetPoint then
                    f:ClearAllPoints()
                    f:SetPoint(wa.point, UIParent, wa.relPoint, wa.x, wa.y)
                end
            end
        end
        if pos.fishingHUD and type(_G.RGFishingDB) == "table" then
            local fh = pos.fishingHUD
            if fh.point and fh.relPoint and fh.x and fh.y then
                _G.RGFishingDB.hudPoint = fh.point
                _G.RGFishingDB.hudRelPoint = fh.relPoint
                _G.RGFishingDB.hudX = fh.x
                _G.RGFishingDB.hudY = fh.y
                local f = _G.RGFishingHUD
                if f and f.ClearAllPoints and f.SetPoint then
                    f:ClearAllPoints()
                    f:SetPoint(fh.point, UIParent, fh.relPoint, fh.x, fh.y)
                end
            end
        end
    end
end

function ns.InitDB()
    if type(RGProfilesDB) ~= "table" then
        RGProfilesDB = {}
    end
    for k, v in pairs(ns.DEFAULTS) do
        if RGProfilesDB[k] == nil then
            if type(v) == "table" then
                local copy = {}
                for tk, tv in pairs(v) do copy[tk] = tv end
                RGProfilesDB[k] = copy
            else
                RGProfilesDB[k] = v
            end
        end
    end
    ns.db = RGProfilesDB
end

SLASH_RGPROFILES1 = "/rp"
SLASH_RGPROFILES2 = "/rgprofiles"
SlashCmdList["RGPROFILES"] = function(msg)
    if not ns.db then ns.InitDB() end
    local cmd = string_lower(string_match(msg or "", "^%s*(%S*)") or "")
    if cmd == "save" then
        ns.SaveCurrentProfile()
    elseif cmd == "apply" then
        ns.ApplyDefaultProfile()
        ns.Print("Applied default profile.")
    elseif cmd == "debug" then
        if C_EditMode and C_EditMode.GetLayouts then
            local ok, info = pcall(C_EditMode.GetLayouts)
            if ok and type(info) == "table" then
                ns.Print("activeLayout=" .. tostring(info.activeLayout) .. " saved=" .. tostring(ns.db.editModeLayoutName))
                for i, l in ipairs(info.layouts or {}) do
                    ns.Print(string_format("  custom[%d] (idx=%d): name=%s type=%s", i, i + 2, tostring(l.layoutName), tostring(l.layoutType)))
                end
            else
                ns.Print("GetLayouts failed: " .. tostring(info))
            end
        else
            ns.Print("C_EditMode.GetLayouts unavailable")
        end
        local emm = _G.EditModeManagerFrame
        ns.Print("EditModeManagerFrame=" .. tostring(emm ~= nil) .. " SelectLayout=" .. tostring(emm and emm.SelectLayout ~= nil) .. " UpdateLayoutInfo=" .. tostring(emm and emm.UpdateLayoutInfo ~= nil))
    elseif cmd == "status" then
        ns.Print(string_format("Edit Mode: saved=%s active=%s | bars=%s,%s,%s,%s",
            tostring(ns.db.editModeLayoutName or "none"),
            tostring(ns.GetActiveEditModeLayoutName() or "none"),
            tostring(ns.db.actionBars[1]), tostring(ns.db.actionBars[2]),
            tostring(ns.db.actionBars[3]), tostring(ns.db.actionBars[4])))
    else
        if ns.Options and ns.Options.Open then
            ns.Options.Open()
        end
    end
end

local evFrame = CreateFrame("Frame")
evFrame:RegisterEvent("ADDON_LOADED")
evFrame:RegisterEvent("PLAYER_LOGIN")
evFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
evFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" then
        if ns.SafeString(arg1) == ADDON_NAME then
            ns.InitDB()
        end
    elseif event == "PLAYER_LOGIN" then
        if not ns.db then ns.InitDB() end
        if ns.Options and ns.Options.Init then
            ns.Options.Init()
        end
        if ns.db.autoApply then
            if C_Timer and C_Timer.After then
                -- Short delay so Edit Mode and all suite addons finish initializing.
                C_Timer.After(1.0, ns.ApplyDefaultProfile)
            else
                ns.ApplyDefaultProfile()
            end
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingApply then
            pendingApply = false
            ns.ApplyDefaultProfile()
        end
    end
end)
