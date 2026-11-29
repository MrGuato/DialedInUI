-- DialedInUI: one-click layouts for Blizzard's own UI.
--
-- A layout is saved as a normal Edit Mode layout called "DialedInUI", so after
-- applying one you can open Edit Mode and keep adjusting it like any other.
-- Before the first change the addon writes down where you were (your active
-- layout, and any setting it is about to change), and Undo puts all of it
-- back.

local ADDON, ns = ...

local PREFIX = "|cff4fc3f7DialedInUI|r: "
local LOG_MAX = 200

local DEFAULTS = { gameSettings = true, debug = false }

local db, char
local me = "?"           -- "Name-Realm" of the logged in character, set at login
local loggedIn, orphanChecked = false, false

local function say(msg)
    print(PREFIX .. tostring(msg))
end
ns.Say = say

local function log(fmt, ...)
    if not (db and db.debug) then
        return
    end
    local ok, msg = pcall(string.format, fmt, ...)
    local list = db.log
    list[#list + 1] = date("%H:%M:%S ") .. (ok and msg or fmt)
    if #list > LOG_MAX then
        table.remove(list, 1)
    end
end
ns.Log = log

function ns.DB()
    return db
end

function ns.Reload()
    if C_UI and C_UI.Reload then
        C_UI.Reload()
    else
        ReloadUI()
    end
end

local function currentStyle()
    if InputUtil and InputUtil.GetCurrentInterfaceStyle then
        return InputUtil.GetCurrentInterfaceStyle()
    end
    return Enum.InputDeviceInterfaceType and Enum.InputDeviceInterfaceType.Mkb or 0
end

-- Whether a layout can be applied right now, and if not, why.
function ns.CanApply(preset)
    if InCombatLockdown() then
        return false, "Layouts can't be changed in combat."
    end
    if EditModeManagerFrame and EditModeManagerFrame.IsEditModeActive and EditModeManagerFrame:IsEditModeActive() then
        return false, "Close Edit Mode first."
    end
    if not (C_EditMode and C_EditMode.SaveLayouts and C_EditMode.GetLayouts) then
        return false, "Edit Mode is not available."
    end
    if preset then
        local gamepad = Enum.InputDeviceInterfaceType and Enum.InputDeviceInterfaceType.Gamepad
        local onGamepad = gamepad ~= nil and currentStyle() == gamepad
        if preset.needsGamepad and not onGamepad then
            return false, "Turn on the gamepad UI first (Options, Controls, Gamepad)."
        elseif not preset.needsGamepad and onGamepad then
            return false, "This layout is for mouse and keyboard. Turn the gamepad UI off first."
        end
    end
    return true
end

-- Applies a preset. Returns true when the UI should be reloaded.
function ns.Apply(key, withSettings)
    local preset = ns.Presets.Get(key)
    if not preset then
        say("no layout called " .. tostring(key) .. ". Type /dialed list.")
        return false
    end
    local ok, why = ns.CanApply(preset)
    if not ok then
        say(why)
        return false
    end

    local layout, problems = ns.Layout.Build(preset)
    if not layout then
        say(problems[1])
        return false
    end
    for _, p in ipairs(problems) do
        log("%s: %s", key, p)
    end

    -- The undo point is kept per character: the active Edit Mode layout and
    -- the action bars belong to the character, so a character that never
    -- applied anything must not undo to another character's starting point.
    if not char.undo then
        local snapshot = ns.Layout.Snapshot()
        if ns.Layout.ActiveIsOwned() then
            snapshot = { preset = 1 }
        end
        char.undo = { layout = snapshot, at = time() }
    end
    if char.undoBars == nil and GetActionBarToggles then
        char.undoBars = { GetActionBarToggles() }
    end
    if withSettings then
        ns.Tweaks.Remember(preset, char.undo)
    end

    local index, err = ns.Layout.Save(layout)
    if not index then
        say(err)
        return false
    end
    log("%s saved as layout %d", key, index)
    db.holders[me] = true

    ns.Tweaks.ApplyBars(preset)
    if withSettings then
        local changed, skipped = ns.Tweaks.Apply(preset)
        log("%s: %d setting(s) changed, skipped: %s", key, changed, table.concat(skipped, ", "))
    end

    db.applied = key
    db.notice = ("%s applied. Open Edit Mode to fine tune it, or type /dialed undo to go back."):format(preset.name)
    return true
end

-- Puts this character back the way it was before its first layout. The
-- DialedInUI layout is shared by the whole account, so it is only deleted
-- when no other character is still using it (or when forced by Remove).
local function restore(forceRemove)
    db.holders[me] = nil
    local others = not forceRemove and next(db.holders) ~= nil
    ns.Layout.Restore(char.undo.layout, others)
    ns.Tweaks.Restore(char.undo, char)
    char.undo = nil
    if not others then
        db.applied = nil
        db.holders = {}
    end
end

function ns.Undo()
    local ok, why = ns.CanApply()
    if not ok then
        say(why)
        return false
    end
    if not char.undo then
        if ns.Layout.FindOwned() then
            say("nothing to undo on this character. Type /dialed remove to delete the DialedInUI layout.")
        else
            say("nothing to undo.")
        end
        return false
    end
    restore(false)
    db.notice = "your previous layout and settings are back."
    return true
end

-- Deletes the DialedInUI layout for every character. For when the addon has
-- lost track of it (saved data reset, or applied on a character since
-- deleted) and Undo has nothing to go back to.
function ns.Remove()
    local ok, why = ns.CanApply()
    if not ok then
        say(why)
        return false
    end
    if not ns.Layout.FindOwned() then
        say("there is no DialedInUI layout in Edit Mode.")
        return false
    end
    if char.undo then
        -- Undo this character fully while at it.
        restore(true)
    else
        ns.Layout.RemoveOwned()
        db.applied = nil
        db.holders = {}
    end
    db.notice = "the DialedInUI layout is gone."
    return true
end

function ns.HasUndo()
    return char ~= nil and char.undo ~= nil
end

function ns.Applied()
    return db and db.applied
end

-- Builds every preset against the running client and reports anything that
-- did not map, without saving anything.
local function check()
    local bad = 0
    for _, preset in ipairs(ns.Presets.list) do
        local layout, problems = ns.Layout.Build(preset)
        if not layout or #problems > 0 then
            bad = bad + 1
            say(preset.name .. ":")
            for _, p in ipairs(problems) do
                say("  " .. p)
            end
        end
    end
    if bad == 0 then
        say(("all %d layouts build cleanly on this client."):format(#ns.Presets.list))
    end
end

local function onSlash(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$")
    local cmd, rest = msg:match("^(%S+)%s*(.*)$")
    cmd = cmd and cmd:lower() or ""
    rest = rest and rest:lower() or ""

    if cmd == "" or cmd == "show" then
        ns.Picker.Toggle()
    elseif cmd == "list" then
        for _, preset in ipairs(ns.Presets.list) do
            say(("%s  (%s) %s"):format(preset.name, preset.key, preset.bestFor))
        end
    elseif cmd == "apply" then
        local key, flag = rest:match("^(%S+)%s*(%S*)$")
        if ns.Apply(key, flag ~= "layoutonly") then
            ns.Reload()
        end
    elseif cmd == "undo" then
        if ns.Undo() then
            ns.Reload()
        end
    elseif cmd == "remove" then
        if ns.Remove() then
            ns.Reload()
        end
    elseif cmd == "status" then
        local owned = ns.Layout.FindOwned()
        local preset = owned and db.applied and ns.Presets.Get(db.applied)
        if preset then
            say("using " .. preset.name .. ".")
        elseif owned then
            say("Edit Mode has a DialedInUI layout, but the addon has no record of which one.")
        else
            say("no DialedInUI layout applied.")
        end
        if char.undo then
            say("undo is available on this character.")
        elseif owned then
            say("nothing to undo on this character. /dialed remove deletes the DialedInUI layout.")
        else
            say("nothing to undo.")
        end
    elseif cmd == "check" then
        check()
    elseif cmd == "debug" then
        if rest == "on" or rest == "off" then
            db.debug = (rest == "on")
        end
        say("debug log is " .. (db.debug and "on" or "off") .. ".")
    else
        say("/dialed  open the layout picker")
        say("/dialed list  all layouts")
        say("/dialed apply <name>  apply one, add layoutonly to skip game settings")
        say("/dialed undo  go back to how things were")
        say("/dialed remove  delete the DialedInUI layout when there is nothing to undo")
        say("/dialed status, /dialed check, /dialed debug on|off")
    end
end

local function initDB()
    if type(DialedInUIDB) ~= "table" then
        DialedInUIDB = {}
    end
    db = DialedInUIDB
    for key, value in pairs(DEFAULTS) do
        if db[key] == nil then
            db[key] = value
        end
    end
    db.log = db.log or {}
    -- Characters with an undo point that still use the DialedInUI layout.
    db.holders = db.holders or {}

    if type(DialedInUICharDB) ~= "table" then
        DialedInUICharDB = {}
    end
    char = DialedInUICharDB
end

local function characterKey()
    local name = UnitName and UnitName("player")
    local realm = GetRealmName and GetRealmName()
    return tostring(name or "?") .. "-" .. tostring(realm or "?")
end

-- Runs at login, once the character is known.
local function migrate()
    me = characterKey()
    -- 0.1.0 kept one undo point for the whole account. It goes to the first
    -- character that logs in, which is almost always the one that applied it.
    if db.undo then
        if not char.undo then
            char.undo = db.undo
        end
        db.undo = nil
    end
    if char.undo then
        db.holders[me] = true
    end
    db.version = 2
end

-- Edit Mode has a DialedInUI layout that nobody can undo. Say so once.
-- Edit Mode's data arrives at a different point on login and on /reload, so
-- this runs at login, on entering the world and when Edit Mode updates, and
-- only counts once Edit Mode has handed over any layouts at all.
local function checkOrphan()
    if orphanChecked or not loggedIn or not (C_EditMode and C_EditMode.GetLayouts) then
        return
    end
    local data = C_EditMode.GetLayouts()
    if not (data and data.layouts and #data.layouts > 0) then
        return
    end
    orphanChecked = true
    if ns.Layout.FindOwned() and not char.undo and next(db.holders) == nil then
        say("Edit Mode has a DialedInUI layout with nothing saved to undo it. "
            .. "/dialed remove deletes it, or apply a layout from /dialed to take it over.")
    end
end

-- Called by the addon compartment button next to the minimap.
function DialedInUI_OnAddonCompartmentClick()
    ns.Picker.Toggle()
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON then
            return
        end
        self:UnregisterEvent("ADDON_LOADED")
        initDB()
        self:RegisterEvent("PLAYER_LOGIN")
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        self:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
        SLASH_DIALEDINUI1 = "/dialed"
        SLASH_DIALEDINUI2 = "/dialedinui"
        SlashCmdList["DIALEDINUI"] = onSlash
    elseif event == "PLAYER_LOGIN" then
        migrate()
        loggedIn = true
        if db.notice then
            say(db.notice)
            db.notice = nil
        elseif not db.welcomed then
            say("type /dialed to pick a layout.")
        end
        db.welcomed = true
        checkOrphan()
    elseif event == "PLAYER_ENTERING_WORLD" or event == "EDIT_MODE_LAYOUTS_UPDATED" then
        checkOrphan()
        if orphanChecked then
            self:UnregisterEvent("PLAYER_ENTERING_WORLD")
            self:UnregisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
        end
    end
end)
