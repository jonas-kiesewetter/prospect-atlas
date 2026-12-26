-- Prospect Atlas | Apache-2.0
-- Read-only HUD for a local Atlas destination. Never creates a game waypoint.
local Lang=require("atlaslang")
local UI = require("atlasui")
local Bearing = {}
local current, failedWorld

-- ICARUS 161811: adjacent cardinal directions are 300 px apart at 1440p,
-- or 225 viewport units. Stop a little before the faded ends of the bar.
local PER_DEGREE, LIMIT = 2.5, 216
local GOLD = { R = 1, G = 0.63, B = 0.095, A = 1 }
local INK = { R = 0.006, G = 0.013, B = 0.028, A = 0.87 }
local LIGHT = { R = 0.94, G = 0.96, B = 1, A = 1 }
local WAYPOINT = "/Game/Assets/2DArt/UI/Icons/MapIcons/Icon_Map_Waypoint.Icon_Map_Waypoint"

-- The map's axes are east (+X) and south (+Y). Increasing yaw turns right.
-- Return horizontal displacement in UMG units, rounded metres, and signed
-- angular error. Marker altitude may be unknown, so match the atlas's 2D range.
function Bearing.project(info, point)
    local dx, dy = point.x - info.x, point.y - info.y
    local metres = math.floor(math.sqrt(dx*dx + dy*dy) / 100 + 0.5)
    if metres == 0 then return 0, 0, 0 end
    local angle = (math.deg(math.atan(dy, dx)) - info.yaw + 180) % 360 - 180
    return math.max(-LIMIT, math.min(LIMIT, angle * PER_DEGREE)), metres, angle
end

local function path(obj)
    return assert(obj:GetFullName():match("^%S+%s+(.+)$"), "Missing widget path")
end

local function find(name)
    local obj = StaticFindObject(name)
    if UI.valid(obj) then return obj end
end

local function rectangle(u, x, y, w, h, color, z)
    local img, slot = UI.newImage(u, u.panel, "BearingLine", nil, z)
    img:SetColorAndOpacity(color)
    UI.place(slot, x, y, w, h)
    return img
end

local function label(u, x, y, size, color)
    local tb, slot = UI.newLabel(u, size)
    slot:SetAlignment({ X = 0.5, Y = 0.5 })
    slot:SetPosition({ X = x, Y = y })
    tb:SetColorAndOpacity({ SpecifiedColor = color, ColorUseRule = 0 })
    return tb
end

local function build(info)
    local u = UI.newPanel({ pc=info.pc, worldId=info.world, panelHeight=118 }, 0, 0, 320, 0, 8)
    UI.show(u.widget, false)
    -- Anchor to the viewport centre even if the player changes resolution.
    local slot = u.panel.Slot
    slot:SetAnchors({ Minimum={X=0.5,Y=0}, Maximum={X=0.5,Y=0} })
    slot:SetAlignment({ X=0.5, Y=0 })
    slot:SetPosition({ X=0, Y=0 })
    rectangle(u, 159, 49, 2, 14, GOLD, 0)
    rectangle(u, 156.5, 50, 7, 7, GOLD, 1):SetRenderTransformAngle(45)
    rectangle(u, 45, 63, 230, 41, INK, 1)
    rectangle(u, 139, 63, 42, 2, GOLD, 2)
    local icon, iconSlot = UI.newImage(u, u.panel, "BearingPin", WAYPOINT, 3)
    icon:SetColorAndOpacity(GOLD)
    UI.place(iconSlot, 51, 72, 21, 21)
    local name = label(u, 169, 75, 11, LIGHT)
    local distance = label(u, 169, 93, 10, GOLD)
    -- Keep paths only. A stale UObject handle must never cross a level load.
    current = { world=info.world, widget=path(u.widget), name=path(name),
        distance=path(distance), visible=false }
    return u.widget
end

local function hide()
    if not current or not current.visible then return end
    local widget = find(current.widget)
    if widget then UI.show(widget, false) end
    current.visible = false
end

local function draw(info, point, enabled)
    if not enabled or not point or info.menuOpen or info.popup or info.noPawn
        or not info.x or not info.y or not info.yaw or not UI.valid(info.pc)
        or info.pc.bShowMouseCursor then return hide() end
    local hud = info.pc.UserInterface
    if not UI.valid(hud) then return hide() end
    local compass = hud.UMG_IcarusCompassWidget
    if not UI.valid(compass) or not compass:IsVisible() then return hide() end

    local widget = current and find(current.widget)
    if not widget or not widget:IsInViewport() then widget = build(info) end
    local offset, metres, angle = Bearing.project(info, point)
    -- Keep the same turn direction inside the rear blind spot to avoid flicker.
    if math.abs(angle) > 177 and math.abs(current.offset or 0) == LIMIT then
        offset = current.offset
    end
    offset = math.floor(offset * 2 + 0.5) / 2
    if current.offset ~= offset then
        widget:SetRenderTranslation({ X = offset, Y = 0 })
        current.offset = offset
    end
    local title = point.note and point.note ~= "" and point.note or Lang.name(point) or Lang.t("Wegpunkt","Waypoint")
    if current.title ~= title then
        find(current.name):SetText(FText(UI.shorten(title:gsub("%c", " "), 19)))
        current.title = title
    end
    local range = metres .. " m"
    if point.cell and point.cell ~= "" then range = point.cell .. "   /   " .. range end
    if math.abs(angle) * PER_DEGREE > LIMIT then
        range = offset < 0 and ("<<   " .. range) or (range .. "   >>")
    end
    if current.range ~= range then
        find(current.distance):SetText(FText(range))
        current.range = range
    end
    if not current.visible then UI.show(widget, true); current.visible = true end
end

function Bearing.update(info, activePoint, enabled)
    if not info or not info.world then current, failedWorld = nil, nil; return end
    if current and current.world ~= info.world then current = nil end
    if failedWorld == info.world then return end
    local ok, err = pcall(draw, info, activePoint, enabled)
    if not ok then
        pcall(hide)
        failedWorld = info.world
        UI.warnOnce("bearing", "Atlas compass unavailable: " .. tostring(err))
    end
end

return Bearing
