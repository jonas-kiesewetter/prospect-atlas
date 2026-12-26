-- Prospect Atlas | Apache-2.0
-- One local measuring path per prospect. Positions are in Unreal centimetres.
local UI = require("atlasui")
local Lang=require("atlaslang")
local tr=Lang.t
local Route = {}
Route.__index = Route
local MAX_POINTS = 128

local function inside(m, x, y)
    return type(x) == "number" and type(y) == "number" and
        x >= m.minX and x <= m.maxX and y >= m.minY and y <= m.maxY
end

local function read(path, m)
    local f = io.open(path, "r")
    if not f then return nil end
    local blob = f:read(8193)
    f:close()
    if not blob or #blob > 8192 then return nil end
    blob = blob:gsub("\r\n", "\n")
    local n, body = blob:match("^route1\t(%d+)\n(.*)$")
    n = tonumber(n)
    if not n or n > MAX_POINTS or (body ~= "" and body:sub(-1) ~= "\n") then return nil end
    local points = {}
    for row in body:gmatch("([^\n]*)\n") do
        local x, y = row:match("^(%-?%d+)\t(%-?%d+)$")
        x, y = tonumber(x), tonumber(y)
        if not inside(m, x, y) or #points >= n then return nil end
        points[#points + 1] = { x = x, y = y }
    end
    if #points == n then return points end
end

function Route.new(j)
    local path = j.path .. ".route"
    local points = read(path, j.m) or read(path .. ".bak", j.m) or {}
    return setmetatable({path = path, m = j.m, points = points}, Route)
end

-- A complete header and a bounded point count make interrupted writes detectable.
-- Do not overwrite the last good copy when recovering a damaged current file.
local function store(route, points)
    local path = route.path
    local temp, backup = path .. ".new", path .. ".bak"
    local rows = {"route1\t" .. #points}
    for _, p in ipairs(points) do rows[#rows + 1] = p.x .. "\t" .. p.y end
    local err = tr("Route nicht gespeichert","Route not saved")
    local out = io.open(temp, "w")
    if not out then return false, err end
    local ok = out:write(table.concat(rows, "\n"), "\n")
    if not out:close() or not ok or not read(temp, route.m) then return false, err end
    local previous = read(path, route.m)
    if previous then
        os.remove(backup)
        if not os.rename(path, backup) then return false, err end
    else
        local old = io.open(path, "r")
        if old then
            old:close()
            local bad = path .. ".broken"
            if not os.rename(path, bad) then return false, err end
        end
    end
    if not os.rename(temp, path) then
        if previous then os.rename(backup, path) end
        return false, err
    end
    route.points = points
    route.cached = nil
    return true
end

function Route:add(x, y)
    if not inside(self.m, x, y) then return false, tr("Außerhalb der Karte","Outside map") end
    local n = #self.points
    if n >= MAX_POINTS then return false, tr("Maximal ","Maximum ") .. MAX_POINTS .. tr(" Punkte"," points") end
    x, y = math.floor(x + 0.5), math.floor(y + 0.5)
    local p = self.points[n]
    if p and p.x == x and p.y == y then return false, tr("Punkt bereits gesetzt","Point already added") end
    local copy = {table.unpack(self.points)}
    copy[n + 1] = {x = x, y = y}
    return store(self, copy)
end

function Route:undo()
    if #self.points == 0 then return false, tr("Keine Messpunkte","No route points") end
    return store(self, {table.unpack(self.points, 1, #self.points - 1)})
end

function Route:clear()
    if #self.points == 0 then return true end
    return store(self, {})
end

function Route:summary()
    if not self.cached or self.lang~=Lang.get() then
        self.lang=Lang.get()
        local cm = 0
        for i = 2, #self.points do
            local a, b = self.points[i - 1], self.points[i]
            cm = cm + math.sqrt((b.x - a.x)^2 + (b.y - a.y)^2)
        end
        local n = #self.points
        self.cached = n .. (n == 1 and tr(" Punkt"," point") or tr(" Punkte"," points")) .. " · " ..
            math.floor(cm / 100 + 0.5) .. " m"
    end
    return self.cached
end

-- Clip the segment in screen space, including lines crossing the viewport with
-- both original endpoints off screen. Do not clamp the individual endpoints.
local function clip(x, y, x2, y2, left, top, right, bottom)
    local low, high = 0, 1
    local dx, dy = x2 - x, y2 - y
    local function slab(start, delta, a, b)
        if delta == 0 then return start >= a and start <= b end
        local first, last = (a - start) / delta, (b - start) / delta
        if first > last then first, last = last, first end
        low, high = math.max(low, first), math.min(high, last)
        return high > low
    end
    if slab(x, dx, left, right) and slab(y, dy, top, bottom) then
        return x + dx * low, y + dy * low, x + dx * high, y + dy * high
    end
end

local edge = {R = 0.003, G = 0.016, B = 0.04, A = 0.93}
local cyan = {R = 0.025, G = 0.86, B = 1, A = 1}
local amber = {R = 1, G = 0.56, B = 0.04, A = 1}
local white = {R = 1, G = 1, B = 1, A = 1}

-- Keep pooled widgets on the current viewport, never on a persistent route.
local function paint(u, i, cx, cy, width, height, angle, tint)
    local r = u.routeWidgets[i]
    if not r then
        r = {}
        r.back, r.bs = UI.newImage(u, u.panel, "RouteBorder", nil, 3)
        r.back:SetColorAndOpacity(edge)
        r.front, r.fs = UI.newImage(u, u.panel, "RouteLine", nil, 4)
        u.routeWidgets[i] = r
    end
    local x, y = cx - width / 2, cy - height / 2
    UI.place(r.bs, x - 1.5, y - 1.5, width + 3, height + 3)
    UI.place(r.fs, x, y, width, height)
    if r.angle ~= angle then
        r.back:SetRenderTransformAngle(angle)
        r.front:SetRenderTransformAngle(angle)
        r.angle = angle
    end
    if r.color ~= tint then r.front:SetColorAndOpacity(tint); r.color = tint end
    if not r.shown then UI.show(r.back, true); UI.show(r.front, true); r.shown = true end
end

function Route:draw(u, xy, visible)
    u.routeWidgets = u.routeWidgets or {}
    local count = 0
    if visible ~= false then
        local left, top, right, bottom = u.side + 3, 3, u.w - 3, u.h - 42
        local prevX, prevY
        local dots = {}
        for i, p in ipairs(self.points) do
            local x, y = xy(p)
            if prevX then
                local ax, ay, bx, by = clip(prevX, prevY, x, y, left, top, right, bottom)
                if ax then
                    local dx, dy = bx - ax, by - ay
                    local length = math.sqrt(dx * dx + dy * dy)
                    if length >= 1 then
                        count = count + 1
                        paint(u, count, (ax + bx) / 2, (ay + by) / 2, length, 2.8,
                            math.deg(math.atan(dy, dx)), cyan)
                    end
                end
            end
            if x >= left + 6 and x <= right - 6 and y >= top + 6 and y <= bottom - 6 then
                dots[#dots + 1] = {x, y, i}
            end
            prevX, prevY = x, y
        end
        for _, d in ipairs(dots) do
            local final = d[3] == #self.points
            local size = (d[3] == 1 or final) and 10 or 7
            count = count + 1
            paint(u, count, d[1], d[2], size, size, 45, final and amber or white)
        end
    end
    for i = count + 1, #u.routeWidgets do
        local r = u.routeWidgets[i]
        if r.shown then UI.show(r.front, false); UI.show(r.back, false); r.shown = false end
    end
end
return Route
