-- Modified for Prospect Atlas (Apache-2.0) from icarus-minimap: bilingual controls, live resize, drag placement, zoom.
-- Version 0.3.0: grouped controls, fixed-width actions and keyboard hints.
-- The settings window: a small panel with checkboxes, built at runtime from plain UMG
-- widgets in the style of the game's own panels. While it is open the mouse belongs to the window, through the same calls the
-- game uses for its own menus (PushUIInput and PopUIInput), so clicks don't reach the game.
-- Every option also has a number key, which works while the window is open.

local Settings = require("settings")
local Fonts = require("fonts")
local Identity = require("identity")
local Lang = require("atlaslang")

local Window = { log = function(_) end }

-- needsMap: part of the minimap, so it is disabled while the minimap is off.
local ROWS = {
    { key = "minimap",        text = "Minimap anzeigen", hint = "F9  /  1" },
    { key = "playerNames",    text = "Spielernamen", needsMap = true },
    { key = "animalNames",    text = "Tiernamen", needsMap = true },
    { key = "infrastructure", text = "Bohrer, Pumpen, Generatoren und Sender", needsMap = true },
    { key = "zoom",           text = "Ausschnitt", needsMap = true },
    { key = "compass",        text = "Ziel und Entfernungen im Kompass" },
}
Window.KEY_COUNT = #ROWS   -- number keys in use, one per row
local english = {
    ["Minimap anzeigen"]="Show minimap", ["Spielernamen"]="Player names", ["Tiernamen"]="Animal names",
    ["Bohrer, Pumpen, Generatoren und Sender"]="Drills, pumps, generators and beacons",
    ["Ziel und Entfernungen im Kompass"]="Target and distances on compass",
    ["Kartenbreite   [5]"]="Map width   [5]", ["ZOOM UND GRÖSSE"]="ZOOM AND SIZE",
    ["Minimap-Größe"]="Minimap size", ["Kleiner"]="Smaller", ["Größer"]="Larger",
    ["Links oben"]="Top left", ["Rechts oben"]="Top right",
    ["Links unten"]="Bottom left", ["Rechts unten"]="Bottom right",
    ["Frei platzieren"]="Move freely", ["Layout zurücksetzen"]="Reset layout",
    ["Fertig"]="Done", ["F8   Schließen"]="F8   Close",
    ["Minimap mit der Maus platzieren     ·     F8 Abbrechen"]="Drag to place the minimap     ·     F8 Cancel",
}

local function enabled(row) return not row.needsMap or Settings.get("minimap") end

local FONT_SIZE, TITLE_SIZE, SMALL_SIZE = 13, 15, 11
local BOX_SIZE = 16             -- the square of a checkbox, in widget units
local Z_IN_VIEWPORT = 50
local LOCK_NONE = 0             -- EMouseLockMode::DoNotLock

local function color(r, g, b, a)
    local c = Identity.linear(r, g, b)
    c.A = a or 1
    return c
end
-- Matching the Atlas colour scheme.
local AMBER, SKY, INK = color(255, 190, 69), color(86, 186, 245), color(14, 22, 33)
local BACK, ROW, ROW_HOVER = color(14, 22, 33, 0.99), color(27, 42, 59), color(41, 69, 94)
local CREAM, MUTED, DISABLED = color(235, 243, 251), color(163, 187, 207), color(104, 124, 144)
local SELECTED, KEY_BG = color(45, 59, 71), color(17, 30, 45)

local VIS_VISIBLE, VIS_HIDDEN, VIS_HIT_TEST_INVISIBLE = 0, 2, 3
local CENTER = 2                -- EVerticalAlignment and EHorizontalAlignment
local FILL = { Value = 1, SizeRule = 1 }

local function valid(o) return o ~= nil and o.IsValid ~= nil and o:IsValid() end

-- The open window's widgets, or nil while closed. The viewport keeps them alive, and they
-- are forgotten without being touched when the world changes.
local ui = nil

-- Set by the key binds, which run outside the game thread, and handled in update().
local wantToggle, wantClose, pressedNumbers = false, false, {}
function Window.requestToggle() wantToggle = true end
-- For Esc. The game can react to the same key press and open its own menu, so the window
-- makes room for that menu instead of staying open behind it.
function Window.requestClose() if ui then wantClose = true end end
function Window.requestNumber(n) if ui then pressedNumbers[#pressedNumbers + 1] = n end end
function Window.isOpen() return ui ~= nil end

local count = 0
local function construct(class, outer)
    count = count + 1
    local cls = StaticFindObject("/Script/UMG." .. class)
    if not valid(cls) then error("missing UMG class " .. class) end
    return StaticConstructObject(cls, outer, FName("IcarusMinimapSettings_" .. class .. "_" .. count))
end

local function pad(l, t, r, b) return { Left = l, Top = t, Right = r, Bottom = b } end

local function setColor(tb, c) tb:SetColorAndOpacity({ SpecifiedColor = c, ColorUseRule = 0 }) end

local function newLabel(tree, str, use, size, c)
    local tb = construct("TextBlock", tree)
    Fonts.apply(tb, use, size)
    setColor(tb, c)
    tb:SetText(FText(str))
    return tb
end

local function fixedWidth(tree, child, width)
    local box = construct("SizeBox", tree)
    box:SetWidthOverride(width)
    box:AddChild(child)
    return box
end

-- A box of one colour around some content.
local function block(tree, c, padding, content)
    local b = construct("Border", tree)
    b:SetBrushColor(c)
    b:SetPadding(padding)
    if content then b:AddChild(content) end
    return b
end

-- Adds a widget to a horizontal box, centred on the line. fill: take the free space.
local function addTo(line, child, padding, fill)
    local slot = line:AddChildToHorizontalBox(child)
    slot:SetVerticalAlignment(CENTER)
    if padding then slot:SetPadding(padding) end
    if fill then slot:SetSize(FILL) end
end

-- Hides the engine's own checkbox pictures and lets the content fill the whole checkbox,
-- so all of it can be clicked.
local STYLE_IMAGES = {
    "UncheckedImage", "UncheckedHoveredImage", "UncheckedPressedImage",
    "CheckedImage", "CheckedHoveredImage", "CheckedPressedImage",
}
local function clearStyle(cb)
    local ok, err = pcall(function()
        cb.WidgetStyle.CheckBoxType = 1                                         -- toggle button
        for _, name in ipairs(STYLE_IMAGES) do cb.WidgetStyle[name].DrawAs = 0 end  -- draw nothing
        if cb.WidgetStyle.CheckBoxType ~= 1 or cb.WidgetStyle.CheckedImage.DrawAs ~= 0 then
            error("the change didn't stick")
        end
    end)
    if not ok then Window.log("could not restyle a checkbox: " .. tostring(err)) end
end

-- A checkbox drawn in the game's style: a dark row with a square that fills with amber.
-- keyHint: the number key, shown at the right end.
local function checkbox(tree, str, keyHint, label)
    local mark = construct("Image", tree)
    mark:SetColorAndOpacity(AMBER)
    local square = construct("SizeBox", tree)
    square:SetWidthOverride(BOX_SIZE)
    square:SetHeightOverride(BOX_SIZE)
    square:AddChild(block(tree, MUTED, pad(1, 1, 1, 1), block(tree, INK, pad(3, 3, 3, 3), mark)))
    local text = label(tree, str, "body", FONT_SIZE, CREAM)

    local line = construct("HorizontalBox", tree)
    addTo(line, square)
    addTo(line, text, pad(12, 0, 24, 0), true)
    local hints = {}   -- text next to the checkbox that is dimmed along with it
    if keyHint then
        hints[1] = { tb = label(tree, keyHint, "body", SMALL_SIZE, MUTED), color = MUTED }
        addTo(line, block(tree, KEY_BG, pad(7, 1, 7, 1), hints[1].tb))
    end
    local row = block(tree, ROW, pad(12, 5, 10, 5), line)

    local cb = construct("CheckBox", tree)
    cb.IsFocusable = false   -- keeps the keyboard focus on the window
    clearStyle(cb)
    cb:AddChild(row)
    return { cb = cb, mark = mark, text = text, row = row, hints = hints }
end

-- Shows the state of a checkbox: the mark, the colours and the mouse being over it. A
-- disabled one keeps its mark, because the choice comes back with the minimap.
local function paint(b)
    local on = enabled(b.option)
    if b.painted ~= b.shown or b.enabled ~= on then
        b.painted, b.enabled = b.shown, on
        b.cb:SetIsEnabled(on)
        if b.mark then
            b.mark:SetVisibility(b.shown and VIS_HIT_TEST_INVISIBLE or VIS_HIDDEN)
            b.mark:SetColorAndOpacity(on and AMBER or DISABLED)
        end
        setColor(b.text, not on and DISABLED or b.primary and INK or b.shown and AMBER or CREAM)
        for _, h in ipairs(b.hints) do setColor(h.tb, on and h.color or DISABLED) end
    end
    local hovered = on and b.cb:IsHovered()
    local bg = b.primary and (hovered and CREAM or SKY)
        or hovered and ROW_HOVER or on and b.shown and not b.mark and SELECTED or ROW
    if b.background ~= bg then
        b.background = bg
        b.row:SetBrushColor(bg)
    end
end

local function build(pc)
    local outer = FindFirstOf("GameInstance")
    if not valid(outer) then outer = pc end
    local widget = construct("UserWidget", outer)
    local tree = construct("WidgetTree", widget)
    widget.WidgetTree = tree
    widget.bIsFocusable = true
    local root = construct("CanvasPanel", tree)
    tree.RootWidget = root

    local u = { widget = widget, boxes = {}, labels = {} }
    -- Update static F8 text in place without interrupting mouse capture or
    -- recreating the whole dialog while a checkbox still holds focus.
    local function label(owner, str, use, size, c)
        local en=english[str]
        local tb=newLabel(owner,en and Lang.t(str,en) or str,use,size,c)
        if en then u.labels[#u.labels+1]={tb=tb,de=str,en=en} end
        return tb
    end
    local function addBox(b, option, wanted, click)
        b.option, b.wanted, b.click, b.shown = option, wanted, click, wanted()
        b.cb:SetIsChecked(b.shown)
        paint(b)
        u.boxes[#u.boxes + 1] = b
        return b.cb
    end

    local list = construct("VerticalBox", tree)
    local function append(line, top)
        list:AddChildToVerticalBox(line):SetPadding(pad(0, top or 0, 0, 3))
    end
    local function section(title)
        append(label(tree, title, "title", SMALL_SIZE, SKY), 8)
    end
    -- UMG checkboxes keep very short clicks until the next game tick.
    local function action(line,str,click,isOn,option,width,primary)
        local text = label(tree,str,"body",FONT_SIZE,CREAM)
        pcall(function() text:SetJustification(1) end)
        local row = block(tree,ROW,pad(0,6,0,6),fixedWidth(tree,text,width or 112))
        local cb = construct("CheckBox",tree)
        cb.IsFocusable = false
        clearStyle(cb)
        cb:AddChild(row)
        local b = {cb=cb,text=text,row=row,hints={},primary=primary}
        addTo(line,addBox(b,option or ROWS[5],isOn or function() return false end,click),pad(4,0,0,0))
    end
    local function valueLine(key,name,a,b,minus,plus)
        local line = construct("HorizontalBox",tree)
        addTo(line,label(tree,name,"body",FONT_SIZE,CREAM),pad(12,0,12,0),true)
        u[key] = label(tree,"","body",FONT_SIZE,AMBER)
        addTo(line,u[key],pad(0,0,8,0))
        action(line,a,minus,nil,nil,78)
        action(line,b,plus,nil,nil,78)
        return line
    end
    -- Keep number-key and button bindings stable while grouping their visuals.
    local zoomLine
    for i, row in ipairs(ROWS) do
        local key = row.key
        if key == "zoom" then
            zoomLine=valueLine("zoom","Kartenbreite   [5]","F10   −","F7   +",
                function() Settings.zoomBy(1,false) end,function() Settings.zoomBy(-1,false) end)
        else
            append(addBox(checkbox(tree,row.text,row.hint or tostring(i),label),row,
                function() return Settings.get(key) end,function() Settings.toggle(key) end))
        end
    end
    section("ZOOM UND GRÖSSE")
    append(zoomLine)
    append(valueLine("size","Minimap-Größe","Kleiner","Größer",
        function() Settings.set("size",Settings.get("size")-1) end,
        function() Settings.set("size",Settings.get("size")+1) end))
    section("POSITION")
    local anchors = construct("HorizontalBox",tree)
    for _,v in ipairs({{"tl","Links oben"},{"tr","Rechts oben"},{"bl","Links unten"},{"br","Rechts unten"}}) do
        local k=v[1]
        action(anchors,v[2],function() Settings.set("anchor",k) end,
            function() return Settings.get("anchor")==k end)
    end
    append(anchors)
    local tools = construct("HorizontalBox",tree)
    action(tools,"Frei platzieren",function() u.move=true end,
        function() return Settings.get("anchor")=="free" end)
    action(tools,"Layout zurücksetzen",Settings.resetLayout,nil,ROWS[1],178)
    addTo(tools,label(tree,"","body",SMALL_SIZE,MUTED),nil,true)
    action(tools,"Fertig",Window.requestClose,nil,ROWS[1],112,true)
    append(tools)
    u.note=label(tree,"","body",SMALL_SIZE,MUTED)
    list:AddChildToVerticalBox(u.note):SetPadding(pad(4,4,0,0))
    local title = construct("HorizontalBox", tree)
    addTo(title, label(tree, "MINIMAP", "title", TITLE_SIZE, SKY), nil, true)
    for _,entry in ipairs({{"auto","Auto",64},{"de","Deutsch",80},{"en","English",80}}) do
        local code=entry[1]
        action(title,entry[2],function()
            Lang.set(code)
            u.revision=nil
        end,function() return Lang.mode()==code end,ROWS[1],entry[3])
    end
    addTo(title, label(tree, "F8   Schließen", "body", SMALL_SIZE, MUTED),pad(12,0,0,0))

    local window = construct("VerticalBox", tree)
    window:AddChildToVerticalBox(block(tree, SKY, pad(0, 2, 0, 0),
        block(tree, BACK, pad(16, 9, 16, 7), title)))
    window:AddChildToVerticalBox(block(tree, BACK, pad(12, 0, 12, 10), list))
    local slot = root:AddChildToCanvas(window)
    slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } })
    slot:SetAlignment({ X = 0.5, Y = 0.5 })
    slot:SetAutoSize(true)

    u.window=window
    u.layout=StaticFindObject("/Script/UMG.Default__WidgetLayoutLibrary")
    u.board=construct("Button",tree)
    u.board.IsFocusable=false
    u.board:SetRenderOpacity(.002)
    local surface=root:AddChildToCanvas(u.board)
    surface:SetAnchors({ Minimum={X=0,Y=0},Maximum={X=1,Y=1} })
    surface:SetOffsets(pad(0,0,0,0))
    u.board:SetVisibility(VIS_HIDDEN)
    u.banner=block(tree,BACK,pad(16,9,16,9),label(tree,
        "Minimap mit der Maus platzieren     ·     F8 Abbrechen","body",FONT_SIZE,CREAM))
    local head=root:AddChildToCanvas(u.banner)
    head:SetAnchors({ Minimum={X=.5,Y=.1},Maximum={X=.5,Y=.1} })
    head:SetAlignment({X=.5,Y=.5})
    head:SetAutoSize(true)
    u.banner:SetVisibility(VIS_HIDDEN)
    widget:SetVisibility(VIS_VISIBLE)
    widget:AddToViewport(Z_IN_VIEWPORT)
    return u
end

local function takeMouse(pc, u)
    local ok, err = pcall(function() pc:PushUIInput(u.widget, false, true) end)
    if ok then u.pushed = true; return end
    Window.log("PushUIInput failed (" .. tostring(err) .. "), taking the mouse directly")
    StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary")
        :SetInputMode_UIOnlyEx(pc, u.widget, LOCK_NONE)
    pc.bShowMouseCursor = true
end

local function giveMouseBack(pc, u)
    if u.pushed then
        pc:PopUIInput()
    else
        StaticFindObject("/Script/UMG.Default__WidgetBlueprintLibrary"):SetInputMode_GameOnly(pc)
        pc.bShowMouseCursor = false
    end
end

local function close(pc, why)
    local u = ui
    Settings.finishMove(false)
    ui = nil
    pcall(function() u.widget:RemoveFromParent() end)
    local ok, err = pcall(giveMouseBack, pc, u)
    if not ok then Window.log("could not give the mouse back: " .. tostring(err)) end
    Window.log("settings window closed (" .. why .. "), mouse cursor " .. (pc.bShowMouseCursor and "still showing" or "hidden"))
end

local function open(pc, world)
    -- Not on top of the game's own menus.
    if pc.bShowMouseCursor then return Window.log("settings window not opened: another menu is open") end
    ui = build(pc)
    ui.world, ui.pc = world, pc:GetAddress()
    takeMouse(pc, ui)
    Window.log("settings window open, mouse cursor " .. (pc.bShowMouseCursor and "showing" or "NOT showing"))
end

local function moving(u,on)
    u.move=on
    u.window:SetVisibility(on and VIS_HIDDEN or VIS_VISIBLE)
    u.board:SetVisibility(on and VIS_VISIBLE or VIS_HIDDEN)
    u.banner:SetVisibility(on and VIS_HIT_TEST_INVISIBLE or VIS_HIDDEN)
end
local function applyInput(pc)
    if not ui.widget:IsInViewport() then error("the game removed it") end
    if ui.move then
        local held=ui.board:IsPressed()
        if not Settings.get("minimap") then
            Settings.finishMove(false)
            moving(ui,false)
        elseif held or ui.dragged then
            local px=ui.layout:GetViewportSize(pc)
            local scale=ui.layout:GetViewportScale(pc)
            local pos=ui.layout:GetMousePositionOnViewport(pc)
            if px and scale and scale>0 and pos then Settings.preview(px.X/scale,px.Y/scale,pos.X,pos.Y) end
            if not held then
                Settings.finishMove(true)
                moving(ui,false)
            end
            ui.dragged=held
        end
        return
    end
    for _, n in ipairs(pressedNumbers) do
        local row = ROWS[n]
        if row and enabled(row) then
            if row.key == "zoom" then Settings.nextZoom() else Settings.toggle(row.key) end
        end
    end
    for _, b in ipairs(ui.boxes) do
        local now = b.cb:IsChecked()
        if now ~= b.shown then
            b.shown = now
            if not ui.clicked then ui.clicked = true; Window.log("mouse click received") end
            if enabled(b.option) then b.click() end
        end
    end
    if ui.move then moving(ui,true);return end
    if ui.language~=Lang.revision then
        ui.language,ui.revision=Lang.revision,nil
        for _,v in ipairs(ui.labels) do v.tb:SetText(FText(Lang.t(v.de,v.en))) end
    end
    if ui.revision~=Settings.revision then
        ui.revision=Settings.revision
        ui.zoom:SetText(FText(Settings.get("zoom").." m"))
        ui.size:SetText(FText(Settings.get("size").." %"))
        local saved=Settings.saved and Lang.saved
        setColor(ui.note, saved and MUTED or AMBER)
        ui.note:SetText(FText(saved and Lang.t("Änderungen werden automatisch gespeichert.","Changes are saved automatically.")
            or Lang.t("Speichern fehlgeschlagen. Änderungen gelten nur bis zum Neustart.","Save failed. Changes will last until restart.")))
    end
    for _, b in ipairs(ui.boxes) do
        local wanted = b.wanted()
        if b.shown ~= wanted then b.shown = wanted; b.cb:SetIsChecked(wanted) end
        paint(b)
    end
end

-- Call every frame. pc: the local player controller, world: the address of its world,
-- playing: true while the player has a character.
function Window.update(pc, world, playing)
    local toggle, shut = wantToggle, wantClose
    wantToggle, wantClose = false, false
    if ui and (not pc or ui.world ~= world or ui.pc ~= pc:GetAddress()) then Settings.finishMove(false); ui = nil end
    if pc then
        Lang.detect()
        if ui and (toggle or shut or not playing) then
            close(pc, toggle and "F8" or shut and "Esc" or "no character")
        elseif ui then
            local ok, err = pcall(applyInput,pc)
            if not ok then
                Window.log("settings window failed: " .. tostring(err))
                close(pc, "error")
            end
        elseif toggle and playing then
            local ok, err = pcall(open, pc, world)
            if not ok then
                Window.log("could not open the settings window: " .. tostring(err))
                if ui then close(pc, "error") end
            end
        end
    end
    pressedNumbers = {}
end

return Window
