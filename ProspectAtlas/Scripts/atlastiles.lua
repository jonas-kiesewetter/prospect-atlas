-- SPDX-License-Identifier: Apache-2.0
-- Optional offline PNG layer for Prospect Atlas. All UObject work happens in
-- the existing game-thread tick. The game's own map stays behind this layer.
local UI = require("atlasui")
local Tiles = { enabled = true }
local limits = { atlas = 16, mini = 6 }
local MIN, MAX, EDGE = 4, 7, 1024
local views, warned, nextImport = {}, {}, 0
local root, log

function Tiles.init(dir, logger)
    root = dir:gsub("\\", "/"):gsub("/+$", "") .. "/detail/"
    log = logger or function() end
end

local function once(key, msg)
    if not warned[key] then warned[key] = true; log("offline tiles: " .. msg) end
end

function Tiles.level(name)
    return Tiles.enabled and views[name] and views[name].level or 0
end

-- Level travel can invalidate every old UObject. Never visit old slots then.
function Tiles.forget(name) views[name] = nil end

-- For a still-live panel, detach images and release the brush references.
-- UE owns transient textures and reclaims them on its normal GC pass.
function Tiles.hide(name)
    local v = views[name]
    if not v then return end
    views[name] = nil
    for _, item in ipairs(v.pool) do
        pcall(UI.show, item.img, false)
        pcall(function() item.img:SetBrushFromTexture(nil, false) end)
        pcall(function() item.img:RemoveFromParent() end)
    end
end

-- Check dimensions, format and completion before letting UE allocate a
-- transient. In particular do not import half-written files during a build.
local signature = "\137PNG\r\n\26\n\0\0\0\13IHDR" .. string.pack(">I4I4B", EDGE, EDGE, 8)
local function png(path)
    local f = io.open(path, "rb")
    if not f then return false end
    local h = f:read(26)
    local n = f:seek("end")
    local ok = n and n > 56 and n <= 6 * 1024 * 1024 and h and #h == 26 and
        h:sub(1, 25) == signature and (h:byte(26) == 2 or h:byte(26) == 6) and
        f:seek("end", -8) and f:read(8) == "IEND\174B\96\130"
    f:close()
    if not ok then once("invalid", "skipping incomplete or unsupported PNG " .. path) end
    return ok
end

local function import(pc, path)
    local lib = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    if not UI.valid(lib) then error("KismetRenderingLibrary is unavailable") end
    local tex = lib:ImportFileAsTexture2D(pc, path)
    if UI.valid(tex) then return tex end
    once("import", "engine could not decode " .. path)
end

-- The UMG brush, not a Lua UObject wrapper, owns the texture. Reusing the
-- least recently visible slot drops the old reference without forcing a GC.
local function bind(v, cell, tex)
    local item
    if #v.pool < v.limit then
        local img, slot = UI.newImage(v.u, v.u.panel, "Detail", nil, cell.z - 8)
        UI.show(img, false)
        item = { img = img, slot = slot }
        v.pool[#v.pool + 1] = item
    else
        for _, p in ipairs(v.pool) do
            if not p.pinned and (not item or p.last < item.last) then item = p end
        end
        -- At most limit-1 other resolved cells can be pinned during a load.
        if not item then return end
        v.cache[item.cell.path] = nil
        item.slot:SetZOrder(cell.z - 8)
    end
    item.img:SetBrushFromTexture(tex, false)
    item.cell, item.last, item.x = cell, v.tick, nil
    v.cache[cell.path] = item
    once("level" .. cell.z, "active at L" .. cell.z .. " (" .. cell.path .. ")")
end

-- Clip in map coordinates, using an exclusive right/bottom edge. Drop one
-- level if the entire requested rectangle would not fit within this budget.
local function bounds(v, x, y, pixels, l, t, r, b)
    local px = pixels * v.dpi
    if px < 4096 then return end
    local z = MIN
    while z < MAX and px > EDGE * (1 << z) do z = z + 1 end
    while z >= MIN do
        local n = 1 << z
        local step = pixels / n
        local x0, y0 = math.max(0, math.floor((l - x) / step)), math.max(0, math.floor((t - y) / step))
        local x1, y1 = math.min(n - 1, math.ceil((r - x) / step) - 1), math.min(n - 1, math.ceil((b - y) / step) - 1)
        if x1 < x0 or y1 < y0 then return end
        if (x1 - x0 + 1) * (y1 - y0 + 1) <= v.limit then return z, x0, y0, x1, y1 end
        z = z - 1
    end
end

-- Cache addresses only for the current rectangle. Each visible leaf can
-- resolve to a different ancestor, so sparse high levels do not create holes.
local function plan(v, z, x0, y0, x1, y1, cx, cy, now)
    v.z, v.x0, v.y0, v.x1, v.y1 = z, x0, y0, x1, y1
    v.jobs, v.missing, v.next, v.retry = {}, {}, 1, math.huge
    if not z then return end
    for row = y0, y1 do
        for col = x0, x1 do
            local job = { dist = (col + .5 - cx)^2 + (row + .5 - cy)^2 }
            for level = z, MIN, -1 do
                local a, b = col >> (z - level), row >> (z - level)
                local path = string.format("%s%d/%d_%d.png", v.dir, level, a, b)
                job[#job + 1] = { z = level, a = a, b = b, path = path }
            end
            v.jobs[#v.jobs + 1] = job
        end
    end
    table.sort(v.jobs, function(a,b) return a.dist < b.dist end)
    v.wait = now + .10
end

-- Reuse loaded parents while finer tiles stream in. Pin only definitive
-- matches, leaving at least one slot for any outstanding request.
local function selectVisible(v)
    for _, item in ipairs(v.pool) do item.pinned, item.wanted = false, false end
    v.level = 0
    for _, job in ipairs(v.jobs) do
        local exact = true
        for _, cell in ipairs(job) do
            local item = v.cache[cell.path]
            if item then
                item.wanted, item.last = true, v.tick
                item.pinned = item.pinned or exact
                v.level = math.max(v.level, cell.z)
                break
            end
            if not v.missing[cell.path] then exact = false end
        end
    end
end

-- Kismet's importer is synchronous. Do no work during zoom/drag or base
-- construction, then decode at most one visible file per shared time slice.
local function pump(v, info, now)
    if v.next > #v.jobs or now < v.wait or now < nextImport then return end
    local job = v.jobs[v.next]
    v.next = v.next + 1
    for _, cell in ipairs(job) do
        if v.cache[cell.path] then break end
        if not v.missing[cell.path] then
            local available = png(cell.path)
            if available then
                local tex = import(info.pc, cell.path)
                nextImport = os.clock() + .085
                if tex then bind(v, cell, tex); break end
            end
            v.missing[cell.path] = true
            v.retry = math.min(v.retry, now + 20)
            if available then
                -- A bad image consumed the decode budget. Resume its parent
                -- next time rather than making two expensive calls this frame.
                v.next = v.next - 1
                break
            end
        end
    end
    selectVisible(v)
end

local function draw(v, x, y, pixels)
    for _, item in ipairs(v.pool) do
        if item.wanted then
            local c = item.cell
            local d = pixels / (1 << c.z)
            local ax, ay = x + c.a * d, y + c.b * d
            if ax ~= item.x or ay ~= item.y then
                item.slot:SetPosition({ X = ax, Y = ay })
                item.x, item.y = ax, ay
            end
            local edge = d + .5 / v.dpi
            if item.edge ~= edge then
                item.slot:SetSize({ X = edge, Y = edge })
                item.edge = edge
            end
        end
        if item.shown ~= item.wanted then
            UI.show(item.img, item.wanted)
            item.shown = item.wanted
        end
    end
end

local function update(name, u, info, x, y, pixels, l, t, r, b, dpi)
    local v = views[name]
    if v and (v.u ~= u or v.world ~= info.world) then Tiles.forget(name); v = nil end
    if v and v.map ~= info.map then Tiles.hide(name); v = nil end
    if not Tiles.enabled or not root or not info.map:match("^[%w_%-]+$") then
        if v then Tiles.hide(name) end
        return
    end
    if u.tileQueue and #u.tileQueue > 0 then return end
    if not v then
        v = { u = u, map = info.map, world = info.world, dir = root .. info.map .. "/",
              limit = limits[name], pool = {}, cache = {}, tick = 0, retry = 0 }
        views[name] = v
    end
    if not dpi and not v.dpi then dpi = UI.class("Default__WidgetLayoutLibrary"):GetViewportScale(info.pc) end
    v.dpi = dpi and dpi > 0 and dpi or v.dpi or 1
    v.tick = v.tick + 1
    local now = os.clock()
    local z, x0, y0, x1, y1 = bounds(v, x, y, pixels, l, t, r, b)
    if z ~= v.z or x0 ~= v.x0 or y0 ~= v.y0 or x1 ~= v.x1 or y1 ~= v.y1 or now >= v.retry then
        local step = z and pixels / (1 << z) or 1
        plan(v, z, x0, y0, x1, y1, ((l+r)*.5-x)/step, ((t+b)*.5-y)/step, now)
        selectVisible(v)
    end
    if pixels ~= v.pixels or (name == "atlas" and (u.drag or x ~= v.x or y ~= v.y)) then
        v.wait = now + .10
    end
    v.pixels, v.x, v.y = pixels, x, y
    pump(v, info, now)
    draw(v, x, y, pixels)
end

-- x/y and pixels describe the entire map in panel units. l/t/r/b are the
-- visible panel edges, excluding the sidebar. A failed layer never breaks HUD.
function Tiles.update(name, ...)
    if not limits[name] or warned["failed_" .. name] then return end
    local ok, err = pcall(update, name, ...)
    if not ok then
        Tiles.hide(name)
        once("failed_" .. name, name .. " using base map: " .. tostring(err))
    end
end

return Tiles
