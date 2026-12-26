-- Modified for Prospect Atlas (Apache-2.0): replace browser output with native map and hotkeys.
local function modDir()
    local src = debug.getinfo(1, "S").source:gsub("^@", "")
    return src:match("^(.*)[/\\][Ss]cripts[/\\]") or "."
end

local function log(msg) print("[ProspectAtlas] " .. msg .. "\n") end
require("atlaslang").init(modDir(),log)
local Overlay = require("overlay")
local Identity = require("identity")
local Settings = require("settings")
local Window = require("window")
local Compass = require("compass")

local Atlas = require("atlas")
local Bearing = require("atlasbearing")
local lastError = nil

Overlay.log = log
Identity.log = log
Settings.log = log
Window.log = log
require("fonts").log = log
Compass.log = log
Settings.load(modDir() .. "\\settings.txt")

Atlas.init(modDir(),log)

local function valid(o) return o ~= nil and o.IsValid ~= nil and o:IsValid() end

-- Prefers the in-game character name (ActiveCharacter.CharacterName on the Icarus
-- player state), then the Steam name.
local function playerName(ps)
    for _, get in ipairs({
        function() return ps.ActiveCharacter.CharacterName:ToString() end,
        function() return ps:GetActiveCharacter().CharacterName:ToString() end,
    }) do
        local okC, n = pcall(get)
        if okC and type(n) == "string" and n ~= "" then return n end
    end
    local ok, name = pcall(function() return ps.PlayerNamePrivate:ToString() end)
    if ok and name and name ~= "" then return name end
    ok, name = pcall(function() return ps:GetPlayerName():ToString() end)
    if ok and name then return name end
    return "?"
end

-- UEHelpers.GetPlayerController() returns the first player controller, which on a
-- hosted game can belong to another player, so find the local one.
-- Never keep UObject references between frames: the game frees actors on map changes,
-- respawns and loads, and touching a freed object crashes the game (IsValid can't
-- catch it). Everything is looked up fresh on each call instead.
-- The engine object lives as long as the game, so it is the one reference that is
-- safe to keep. Walking Engine -> viewport -> local player each frame is cheap,
-- unlike scanning every object with FindAllOf.
local engine = nil
local function localController()
    if not valid(engine) then engine = FindFirstOf("GameEngine") end
    if valid(engine) then
        local ok, pc = pcall(function()
            return engine.GameViewport.GameInstance.LocalPlayers[1].PlayerController
        end)
        if ok and valid(pc) then return pc end
    end
    local all = FindAllOf("PlayerController")
    if all then
        for _, c in ipairs(all) do
            if valid(c) and c:IsLocalPlayerController() then return c end
        end
    end
    return nil
end

-- Tamed animals (mounts, pets and livestock are all IcarusMountCharacter actors).
-- Tracked by name (tracker.lua), so there's no per-frame scan of every object and no
-- actor kept between frames.
local Tracker = require("tracker")
local Buildings = require("buildings")
local Infra = require("infrastructure")
Tracker.log = log
Buildings.log = log
Infra.log = log
Tracker.add("tames", "/Script/Icarus.IcarusMountCharacter", "IcarusMountCharacter")
-- The achievement (accolade) popup, so the minimap can step aside while it shows.
local POPUP_CLASS = "UMG_AccoladePopup_C"
-- Map waypoints that players place (the game replicates everyone's).
Tracker.add("waypoints", "/Script/Icarus.IcarusWaypointActor", "IcarusWaypointActor")
Tracker.add("popup", "/Script/UMG.UserWidget", POPUP_CLASS, function(cls) return cls == POPUP_CLASS end)

local loggedTame = {}
local function str(v)
    if v == nil then return nil end
    local ok, s = pcall(function() return v:ToString() end)
    if ok and type(s) == "string" and s ~= "" then return s end
    if type(v) == "string" and v ~= "" then return v end
    return nil
end
local function tameName(a, cls)
    for _, get in ipairs({
        function() return a.MountName end,
        function() return a.ActorState.MountName end,
    }) do
        local ok, v = pcall(get)
        local s = ok and str(v)
        if s then return s end
    end
    -- Fall back to the species from the class name, e.g. BP_Mount_Horse_C -> Horse.
    local n = cls:gsub("_C$", ""):gsub("^BP_", ""):gsub("^Mount_", ""):gsub("^Tame_", "")
    return (n:gsub("_", " "))
end
local function readTames()
    local list = {}
    Tracker.each("tames", function(a)
        local okC, cls = pcall(function() return a:GetClass():GetFName():ToString() end)
        cls = okC and cls or "?"
        local l = a:K2_GetActorLocation()
        local name = tameName(a, cls)
        if not loggedTame[cls] then
            loggedTame[cls] = true
            log(string.format("tame found: %s name=%s", cls, name))
        end
        local okR, r = pcall(function() return a:K2_GetActorRotation() end)
        list[#list + 1] = { name = name, x = l.X, y = l.Y, z = l.Z, yaw = okR and r.Yaw or 0 }
    end)
    return list
end

-- True while a widget is actually on screen: it and every parent are visible.
local function widgetShown(w, depth)
    depth = depth or 0
    if depth > 12 or not valid(w) then return false end
    local ok, vis = pcall(function() return w:IsVisible() end)
    if not ok or not vis then return false end
    local okO, op = pcall(function() return w:GetRenderOpacity() end)
    if okO and type(op) == "number" and op < 0.05 then return false end
    local okP, parent = pcall(function() return w:GetParent() end)
    if okP and valid(parent) then return widgetShown(parent, depth + 1) end
    -- Top of this widget's own tree: in the viewport, or inside another user widget.
    local okV, inVp = pcall(function() return w:IsInViewport() end)
    if okV and inVp then return true end
    local okT, tree = pcall(function() return w:GetOuter() end)
    if okT and valid(tree) then
        local okU, owner = pcall(function() return tree:GetOuter() end)
        if okU and valid(owner) then return widgetShown(owner, depth + 1) end
    end
    return false
end

-- A popup lasts a few seconds. If one seems to stay up much longer, it's probably a
-- hidden-but-"visible" container rather than a real popup, so stop hiding for it.
local POPUP_MAX_SECONDS = 20
local popupWasShown, popupSince, popupIgnored = false, 0, false
local function achievementShowing()
    local shown = false
    Tracker.each("popup", function(w) if not shown and widgetShown(w) then shown = true end end)
    if shown ~= popupWasShown then
        popupWasShown, popupSince, popupIgnored = shown, os.time(), false
        log("achievement popup " .. (shown and "shown, hiding minimap" or "gone, minimap back"))
    end
    if shown and not popupIgnored and os.time() - popupSince > POPUP_MAX_SECONDS then
        popupIgnored = true
        log("achievement popup still 'visible' after " .. POPUP_MAX_SECONDS .. " s, showing the minimap anyway")
    end
    return shown and not popupIgnored
end

local seededWorld = nil
local function onWorld(world)
    if world == seededWorld then return end
    seededWorld = world
    for _, key in ipairs({ "tames", "popup", "waypoints" }) do
        Tracker.clear(key)
        local ok, err = pcall(Tracker.seed, key)
        if not ok then log("seed " .. key .. " failed: " .. tostring(err)) end
    end
end

-- Reads everything both outputs need. Returns nil when not in a game world.
local function gather()
    local pc = localController()
    if not valid(pc) then return nil end
    local world = pc:GetWorld()
    local info = {
        pc = pc, enabled = Settings.get("minimap"), zoom = Settings.get("zoom"),
        playerNames = Settings.get("playerNames"), tameNames = Settings.get("animalNames"),
    }
    Infra.enabled = Settings.get("infrastructure")
    info.world = valid(world) and world:GetAddress() or nil
    info.map = valid(world) and world:GetFName():ToString() or "unknown"
    local pawn = pc.Pawn
    if not valid(pawn) then info.noPawn = true; return info end

    -- Menus, inventory and other windows show the mouse cursor. The settings window does
    -- too, but the map stays up behind it so you see what each option does.
    local okM, cursor = pcall(function() return pc.bShowMouseCursor end)
    info.menuOpen = okM and cursor == true and not Window.isOpen()

    local loc = pawn:K2_GetActorLocation()
    local rot = pc:GetControlRotation()
    info.x, info.y, info.z, info.yaw = loc.X, loc.Y, loc.Z, rot.Yaw
    local myPs = nil
    pcall(function() myPs = pc.PlayerState end)

    if info.world then onWorld(info.world) end
    local okT, list = pcall(readTames)
    info.tames = okT and list or {}
    local okP, popup = pcall(achievementShowing)
    info.popup = okP and popup or false
    if info.world then
        local okB, b = pcall(Buildings.get, info.world, info.x, info.y)
        if okB then info.buildings = b
        elseif not loggedTame["!bld"] then loggedTame["!bld"] = true; log("building outlines failed: " .. tostring(b)) end
        local okI, inf = pcall(Infra.get, info.world, info.x, info.y)
        if okI then info.infra = inf
        elseif not loggedTame["!infra"] then loggedTame["!infra"] = true; log("infrastructure failed: " .. tostring(inf)) end
    end

    info.others = {}
    local mySlot = 1
    local slotByPs = {}
    local okGs, gs = pcall(function() return world.GameState end)
    if okGs and valid(gs) then
        local me = pawn:GetAddress()
        local myPsAddr = valid(myPs) and myPs:GetAddress() or nil
        local slot = 0
        slotByPs = {}
        gs.PlayerArray:ForEach(function(_, elem)
            slot = slot + 1
            local ps = elem:get()
            if not valid(ps) then return end
            if ps:GetAddress() == myPsAddr then mySlot = slot end
            slotByPs[ps:GetAddress()] = slot
            local p = ps.PawnPrivate
            if valid(p) and p:GetAddress() ~= me then
                local l = p:K2_GetActorLocation()
                local okR, r = pcall(function() return p:K2_GetActorRotation() end)
                info.others[#info.others + 1] = {
                    name = playerName(ps), x = l.X, y = l.Y, z = l.Z,
                    yaw = okR and r.Yaw or 0,
                    color = { Identity.color({ ps = ps, pawn = p, name = playerName(ps) }, slot) },
                }
            end
        end)
    end
    -- Your own colour: the game's identity for you, or your place in the player list.
    info.color = { Identity.color({ ps = myPs, pawn = pawn, pc = pc, name = "you" }, mySlot) }

    -- Waypoints, coloured like the player who placed them.
    info.waypoints = {}
    pcall(Tracker.each, "waypoints", function(wp)
        local l = wp:K2_GetActorLocation()
        local okO, owner = pcall(function() return wp:GetOwningPlayerState() end)
        local w = { x = l.X, y = l.Y, z = l.Z, name = "Waypoint" }
        if okO and valid(owner) then
            w.name = playerName(owner)
            w.color = { Identity.color({ ps = owner, name = w.name }, slotByPs[owner:GetAddress()] or 1) }
        else
            w.color = { 255, 255, 255 }
        end
        info.waypoints[#info.waypoints + 1] = w
    end)
    return info
end

local function reportError(where, err)
    local msg = where .. ": " .. tostring(err)
    if msg ~= lastError then
        lastError = msg
        log(msg)
    end
end

-- Overlay: update every frame when possible, otherwise ~60 times a second.
local function overlayTick()
    local ok, info = pcall(gather)
    if not ok then return reportError("gather failed", info) end
    local pc = info and info.pc
    local ok2, err = pcall(Window.update, pc, info and info.world, info ~= nil and not info.noPawn)
    if not ok2 then reportError("settings window failed", err) end
    Compass.update(pc, Settings.get("compass"))
    ok2, err = pcall(Atlas.update, info)
    if not ok2 then
        pcall(Atlas.hide)
        reportError("atlas failed",err)
    end
    ok2,err=pcall(Bearing.update,info,Atlas.target(),Settings.get("compass") and not Window.isOpen())
    if not ok2 then reportError("navigation failed",err) end
    ok2, err = pcall(Overlay.update, info)
    if not ok2 then reportError("overlay failed", err) end
end
if EngineTickAvailable then
    LoopInGameThreadAfterFrames(1, overlayTick)
else
    LoopInGameThreadWithDelay(16, overlayTick)
end

RegisterKeyBind(Key.M, Atlas.onMapKey)
RegisterKeyBind(Key.F6, Atlas.onOriginal)
RegisterKeyBind(Key.F5, Atlas.onCenter)
RegisterKeyBind(Key.ESCAPE, function() Atlas.onEscape(); Window.requestClose() end)
RegisterKeyBind(Key.F8, Window.requestToggle)
RegisterKeyBind(Key.F9, function()
    ExecuteInGameThread(function() Settings.toggle("minimap") end)
end)
RegisterKeyBind(Key.F10, function()
    ExecuteInGameThread(function() if Settings.get("minimap") then Settings.previousZoom() end end)
end)
RegisterKeyBind(Key.F3, function() Atlas.zoom(1) end)
RegisterKeyBind(Key.F4, function() Atlas.zoom(-1) end)
RegisterKeyBind(Key.F7, function()
    ExecuteInGameThread(function() if Settings.get("minimap") then Settings.nextZoom() end end)
end)

-- These only do something while the settings window is open.

local NUMBER_KEYS = { Key.ONE, Key.TWO, Key.THREE, Key.FOUR, Key.FIVE, Key.SIX }
for n = 1, Window.KEY_COUNT do
    RegisterKeyBind(NUMBER_KEYS[n], function() Window.requestNumber(n) end)
end

-- Right mouse is observed only while our own map is open.
if Key.RIGHT_MOUSE_BUTTON then
    local ok=pcall(RegisterKeyBind,Key.RIGHT_MOUSE_BUTTON,Atlas.onRight)
    if not ok then log("right button not available, use F2") end
end
RegisterKeyBind(Key.F2,Atlas.onRight)
log("loaded: native offline atlas v1.0.0")
