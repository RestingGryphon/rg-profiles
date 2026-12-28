local _, ns = ...

local pcall = pcall
local ipairs = ipairs

local Settings = Settings

local Options = {}
ns.Options = Options

local settingsCategory = nil

local function GetRGParentCategory()
    local parentName = "RG's Simple Suite"
    if _G.RGSimpleSuiteOptionsCategory then
        return _G.RGSimpleSuiteOptionsCategory
    end
    if Settings and Settings.GetCategory then
        local ok, existing = pcall(Settings.GetCategory, parentName)
        if ok and existing then
            _G.RGSimpleSuiteOptionsCategory = existing
            return existing
        end
    end
    if Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnCategory then
        local ok, parent = pcall(Settings.RegisterVerticalLayoutCategory, parentName)
        if ok and parent then
            Settings.RegisterAddOnCategory(parent)
            _G.RGSimpleSuiteOptionsCategory = parent
            return parent
        end
    end
    return nil
end

local function AddCheckbox(cat, var, name, tip, def, getter, setter)
    if not Settings or not Settings.RegisterProxySetting then return end
    local fn = Settings.CreateCheckbox or Settings.CreateCheckBox
    if not fn then return end
    local s = Settings.RegisterProxySetting(cat, var, Settings.VarType.Boolean, name, def, getter, setter)
    if s then fn(cat, s, tip) end
end

function Options.Open()
    if settingsCategory and Settings and Settings.OpenToCategory and settingsCategory.GetID then
        pcall(Settings.OpenToCategory, settingsCategory:GetID())
    end
end

function Options.Init()
    if settingsCategory or not Settings or not Settings.RegisterVerticalLayoutCategory then return end
    local rgParent = GetRGParentCategory()
    local cat = (rgParent and Settings.RegisterVerticalLayoutSubcategory)
        and Settings.RegisterVerticalLayoutSubcategory(rgParent, "Simple Profiles")
        or Settings.RegisterVerticalLayoutCategory("RG's Simple Profiles")
    if not cat then return end
    settingsCategory = cat

    AddCheckbox(cat, "RGP_ENABLED", "Enable RG's Simple Profiles", "Turn automatic profile syncing on or off.", ns.DEFAULTS.enabled,
        function() return ns.db.enabled end,
        function(v) ns.db.enabled = not not v end)

    AddCheckbox(cat, "RGP_AUTO_APPLY", "Auto-Apply on Login", "Automatically apply your default profile shortly after logging in on any character.", ns.DEFAULTS.autoApply,
        function() return ns.db.autoApply end,
        function(v) ns.db.autoApply = not not v end)

    AddCheckbox(cat, "RGP_APPLY_BARS", "Auto-Enable Action Bars", "Automatically turn on your saved action bars (Bars 2-5) on every character.", ns.DEFAULTS.applyActionBars,
        function() return ns.db.applyActionBars end,
        function(v) ns.db.applyActionBars = not not v end)

    AddCheckbox(cat, "RGP_APPLY_CVARS", "Sync Key Blizzard CVars", "Apply saved CVars (Auto Loot, Always Show Action Bars, Lock Action Bars, etc.).", ns.DEFAULTS.applyCVars,
        function() return ns.db.applyCVars end,
        function(v) ns.db.applyCVars = not not v end)

    AddCheckbox(cat, "RGP_APPLY_POS", "Sync Suite Window Positions", "Keep RG's Simple Quests, Waypoints, and Fishing HUD windows in the exact same position across all characters.", ns.DEFAULTS.applySuitePositions,
        function() return ns.db.applySuitePositions end,
        function(v) ns.db.applySuitePositions = not not v end)

    if not rgParent then
        Settings.RegisterAddOnCategory(cat)
    end
end
