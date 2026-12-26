-- Modified for Prospect Atlas (Apache-2.0): use a rectangular full-screen panel, omit dedicated cairn drawing.
-- Small helpers around the game's UMG widgets, shared by the atlas and the minimap layer.

local UI = {
    log = function(_) end,
    CAIRN_ICON = "/Game/Assets/2DArt/UI/Items/Item_Icons/Deployables/T_ITEM_Stone_Cairn.T_ITEM_Stone_Cairn",
    Z_FOG = 1, Z_PLAYER = 2, Z_ME = 3, Z_CAIRN = 4, Z_LABEL = 5,
}

local VIS_COLLAPSED, VIS_HIT_TEST_INVISIBLE = 1, 3
local warned = {}

function UI.valid(o) return o ~= nil and o.IsValid ~= nil and o:IsValid() end

function UI.warnOnce(key, msg)
    if not warned[key] then warned[key] = true; UI.log(msg) end
end

function UI.class(name)
    local c = StaticFindObject("/Script/UMG." .. name)
    if not UI.valid(c) then error("missing UMG class " .. name) end
    return c
end

local nameCounter = 0
function UI.construct(cls, outer, base)
    nameCounter = nameCounter + 1
    return StaticConstructObject(UI.class(cls), outer, FName(string.format("ProspectAtlas_%s_%d", base, nameCounter)))
end

function UI.loadTexture(path)
    local tex = StaticFindObject(path)
    if not UI.valid(tex) then
        pcall(LoadAsset, path)
        tex = StaticFindObject(path)
    end
    if UI.valid(tex) then return tex end
    UI.warnOnce(path, "could not load " .. path)
end

function UI.add(parent, child, z)
    local slot = parent:AddChildToCanvas(child)
    slot:SetAnchors({ Minimum = { X = 0, Y = 0 }, Maximum = { X = 0, Y = 0 } })
    slot:SetAlignment({ X = 0, Y = 0 })
    if z then slot:SetZOrder(z) end
    return slot
end

function UI.place(slot, x, y, w, h)
    slot:SetPosition({ X = x, Y = y })
    slot:SetSize({ X = w, Y = h })
end

function UI.show(w, on) w:SetVisibility(on and VIS_HIT_TEST_INVISIBLE or VIS_COLLAPSED) end

function UI.newImage(u, parent, base, path, z)
    local img = UI.construct("Image", u.tree, base)
    local slot = UI.add(parent, img, z)
    local tex = path and UI.loadTexture(path)
    if tex then img:SetBrushFromTexture(tex, false) end
    img:SetRenderTransformPivot({ X = 0.5, Y = 0.5 })
    return img, slot
end

-- Small text with a dark outline.
function UI.newLabel(u, fontSize)
    local tb = UI.construct("TextBlock", u.tree, "Label")
    local slot = UI.add(u.panel, tb, UI.Z_LABEL)
    slot:SetAutoSize(true)
    pcall(function()
        local f = tb.Font
        tb:SetFont({ FontObject = f.FontObject, TypefaceFontName = FName("Regular"),
            Size = fontSize,
            OutlineSettings = { OutlineSize = 1, OutlineColor = { R = 0, G = 0, B = 0, A = 1 } } })
    end)
    tb:SetColorAndOpacity({ SpecifiedColor = { R = 0.83, G = 0.75, B = 0.58, A = 1 }, ColorUseRule = 0 })
    return tb, slot
end

-- Shortens a name without cutting a UTF-8 character in half.
function UI.shorten(s, max)
    local cut = utf8.offset(s, max + 1)
    if not cut or cut > #s then return s end
    return s:sub(1, cut - 1) .. "..."
end

-- Screen size in widget (DPI-scaled) units, or nil when not known yet.
function UI.screen(pc)
    local layout = UI.class("Default__WidgetLayoutLibrary")
    local px, scale = layout:GetViewportSize(pc), layout:GetViewportScale(pc)
    if not px or not scale or scale <= 0 or px.X <= 0 then return nil end
    return px.X / scale, px.Y / scale
end

-- An on-screen widget with a clipped panel at the given place. Never blocks mouse clicks.
-- frame > 0 adds a dark border of that thickness.
function UI.newPanel(info, left, top, size, frame, z)
    local outer = FindFirstOf("GameInstance")
    if not UI.valid(outer) then outer = info.pc end
    local u = { worldId = info.worldId, size = size, cairns = {} }
    u.widget = UI.construct("UserWidget", outer, "Widget")
    u.tree = UI.construct("WidgetTree", u.widget, "Tree")
    u.widget.WidgetTree = u.tree
    local root = UI.construct("CanvasPanel", u.tree, "Root")
    u.tree.RootWidget = root
    if frame > 0 then
        local bg, bgSlot = UI.newImage(u, root, "Frame")
        bg:SetColorAndOpacity({ R = 0.02, G = 0.03, B = 0.04, A = 0.85 })
        UI.place(bgSlot, left - frame, top - frame, size + 2 * frame, size + 2 * frame)
    end
    u.panel = UI.construct("CanvasPanel", u.tree, "Panel")
    UI.place(UI.add(root, u.panel), left, top, size, info.panelHeight or size)
    u.panel:SetClipping(1) -- ClipToBounds
    UI.show(u.widget, true)
    u.widget:AddToViewport(z)
    return u
end

return UI
