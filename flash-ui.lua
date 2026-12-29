--[[
    Flashware UI  —  Roblox menu library
    Drop-in, Rayfield-compatible API with the "Flashware" aesthetic:
      dark translucent panel · lowercase wordmark · left icon sidebar + profile card
      top active-tab pill + gear · two-column flat sections · pink pill toggles
      sliders / dropdowns / keybinds / inputs / buttons · HUD widgets

    Host this file at a raw URL and load it with:
        local Flashware = loadstring(game:HttpGet("<YOUR_RAW_URL>"))()

    API (matches the old Flashware UI, so it is a straight swap):
        local Window = Flashware:CreateWindow({ Name = "Flashware", Version = "v2.1" })
        local Tab = Window:CreateTab("Movement", icon?)
        Tab:CreateSection("Main")
        Tab:CreateToggle({ Name=, CurrentValue=, Flag=, Callback=function(v) end })
        Tab:CreateSlider({ Name=, Range={0,100}, Increment=1, Suffix="", CurrentValue=, Callback=function(v) end })
        Tab:CreateDropdown({ Name=, Options={}, CurrentOption={}, Callback=function(arr) end })
        Tab:CreateButton({ Name=, Callback=function() end })
        Tab:CreateKeybind({ Name=, CurrentKeybind="E", Callback=function(key) end })
        Tab:CreateInput({ Name=, PlaceholderText=, Callback=function(text) end })
        Tab:CreateLabel("text", iconId, Color3, bold)
      HUD:
        Window:CreateHotkeys({ {name="Menu", key="INS"}, ... })
        local stats = Window:CreateStats({ {name="Points", value="0"}, ... })  -- stats:Set("Points","12")
        local vel = Window:CreateVelocityGraph()                               -- vel:Set(63)
]]

local TweenService     = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local RunService       = game:GetService("RunService")
local Players          = game:GetService("Players")
local LocalPlayer      = Players.LocalPlayer

----------------------------------------------------------------------
-- theme
----------------------------------------------------------------------
local THEME = {
    panel    = Color3.fromRGB(28, 21, 38),   -- main surface (purple)
    panelTop = Color3.fromRGB(40, 29, 54),   -- gradient top (lighter purple)
    panelBot = Color3.fromRGB(20, 15, 28),   -- gradient bottom
    panel2   = Color3.fromRGB(38, 29, 50),   -- raised (dropdown/input)
    sidebar  = Color3.fromRGB(22, 16, 30),
    active   = Color3.fromRGB(54, 42, 72),   -- subtle raised
    accent   = Color3.fromRGB(226, 112, 162),-- flashware pink
    accentDim= Color3.fromRGB(150, 74, 110),
    glow     = Color3.fromRGB(150, 90, 190),  -- purple rim glow
    txt      = Color3.fromRGB(240, 236, 246),
    sub      = Color3.fromRGB(162, 152, 176),
    dim      = Color3.fromRGB(122, 112, 138),
    section  = Color3.fromRGB(146, 134, 164),
    line     = Color3.fromRGB(255, 255, 255),-- used with high transparency
    trackOff = Color3.fromRGB(46, 38, 60),
    knob     = Color3.fromRGB(242, 239, 247),
}
local FAST   = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local SPRING = TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
local FONT   = Enum.Font.Gotham
local FONTM  = Enum.Font.GothamMedium
local FONTB  = Enum.Font.GothamBold

----------------------------------------------------------------------
-- helpers
----------------------------------------------------------------------
local function make(class, props, children)
    local inst = Instance.new(class)
    for k, v in pairs(props or {}) do inst[k] = v end
    for _, c in ipairs(children or {}) do c.Parent = inst end
    return inst
end
local function corner(r) return make("UICorner", { CornerRadius = UDim.new(0, r) }) end
local function stroke(color, thickness, transparency)
    return make("UIStroke", { Color = color or THEME.line, Thickness = thickness or 1,
        Transparency = transparency == nil and 0 or transparency,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
end
local function pad(all, l, t, r, b)
    return make("UIPadding", {
        PaddingLeft = UDim.new(0, l or all or 0), PaddingRight = UDim.new(0, r or all or 0),
        PaddingTop = UDim.new(0, t or all or 0), PaddingBottom = UDim.new(0, b or all or 0) })
end
local function tween(obj, info, goal)
    local t = TweenService:Create(obj, info, goal); t:Play(); return t
end
local function getParentGui()
    local ok, hui = pcall(function() return gethui() end)
    if ok and hui then return hui end
    local okp, pg = pcall(function() return LocalPlayer:WaitForChild("PlayerGui") end)
    if okp and pg then return pg end
    return game:GetService("CoreGui")
end
-- generic drag: pointer-down on `handle` moves `frame`
local function dragify(frame, handle)
    local dragging, startIn, startPos = false, nil, nil
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true; startIn = input.Position; startPos = frame.Position
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch) then
            local d = input.Position - startIn
            frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
                                       startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then dragging = false end
    end)
end
-- small round "icon" dot (placeholder for Flashware's line icons)
local function iconDot(color, size)
    return make("Frame", { BackgroundColor3 = color or THEME.sub, BorderSizePixel = 0,
        AnchorPoint = Vector2.new(0, 0.5), Size = UDim2.new(0, size or 6, 0, size or 6),
        Position = UDim2.new(0, 0, 0.5, 0) }, { corner(99) })
end
-- the "..." options affordance on a row
local function optDots(parent, rightOffset)
    local f = make("TextLabel", { BackgroundTransparency = 1, Text = "•••", TextColor3 = THEME.dim,
        TextSize = 12, Font = FONTB, TextXAlignment = Enum.TextXAlignment.Right,
        AnchorPoint = Vector2.new(1, 0.5), Size = UDim2.new(0, 22, 1, 0),
        Position = UDim2.new(1, -(rightOffset or 50), 0.5, 0) })
    f.Parent = parent
    return f
end

----------------------------------------------------------------------
-- Tab object  (two-column flat sections)
----------------------------------------------------------------------
local Tab = {}
Tab.__index = Tab

-- choose the shorter column so sections balance left/right like Flashware
function Tab:_pick()
    if self.h[1] <= self.h[2] then return 1 else return 2 end
end
function Tab:_add(side, height)
    self.h[side] = self.h[side] + height
    self._order[side] = self._order[side] + 1
    return self.cols[side], self._order[side]
end

function Tab:CreateSection(name)
    local side = self:_pick()
    local col, order = self:_add(side, 26)
    self.cur = side
    make("TextLabel", { BackgroundTransparency = 1, Text = name or "",
        TextColor3 = THEME.section, TextSize = 11, Font = FONTB,
        TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, 0, 0, 26),
        LayoutOrder = order }, { pad(nil, 2, 8, 0, 0) }).Parent = col
    return { Set = function() end }
end

-- resolve which column upcoming controls belong to (same as last section)
function Tab:_col(height)
    local side = self.cur or self:_pick()
    return self:_add(side, height)
end

function Tab:CreateToggle(cfg)
    local value = cfg.CurrentValue and true or false
    local col, order = self:_col(32)
    local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 32),
        LayoutOrder = order })
    make("TextLabel", { BackgroundTransparency = 1, Text = cfg.Name or "", TextColor3 = THEME.txt,
        TextSize = 13, Font = FONTM, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -70, 1, 0), Position = UDim2.new(0, 2, 0, 0) }).Parent = row
    optDots(row, 52)

    local sw = make("Frame", { BackgroundColor3 = value and THEME.accent or THEME.trackOff,
        BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0.5), Size = UDim2.new(0, 38, 0, 20),
        Position = UDim2.new(1, 0, 0.5, 0) }, { corner(10) })
    local glow = make("UIStroke", { Color = THEME.accent, Thickness = 5,
        Transparency = value and 0.5 or 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
    glow.Parent = sw
    local knob = make("Frame", { BackgroundColor3 = THEME.knob, BorderSizePixel = 0,
        Size = UDim2.new(0, 14, 0, 14),
        Position = value and UDim2.new(1, -17, 0.5, -7) or UDim2.new(0, 3, 0.5, -7) }, { corner(7) })
    knob.Parent = sw
    sw.Parent = row

    local btn = make("TextButton", { BackgroundTransparency = 1, Text = "", Size = UDim2.new(1, 0, 1, 0) })
    btn.Parent = row
    row.Parent = col

    local function set(v, fire)
        value = v
        tween(sw, FAST, { BackgroundColor3 = v and THEME.accent or THEME.trackOff })
        tween(knob, SPRING, { Position = v and UDim2.new(1, -17, 0.5, -7) or UDim2.new(0, 3, 0.5, -7) })
        tween(glow, FAST, { Transparency = v and 0.5 or 1 })
        if fire and cfg.Callback then
            task.spawn(function()
                local ok, err = pcall(cfg.Callback, v)
                if not ok then warn("[Flashware] toggle error:", err) end
            end)
        end
    end
    btn.MouseButton1Click:Connect(function() set(not value, true) end)
    local handle = { Set = function(_, v) set(v and true or false, true) end, CurrentValue = value }
    if cfg.Flag then self.flags[cfg.Flag] = handle end
    return handle
end

function Tab:CreateSlider(cfg)
    local range = cfg.Range or { 0, 100 }
    local minV, maxV = range[1], range[2]
    local inc = cfg.Increment or 1
    local value = cfg.CurrentValue or minV
    local suffix = cfg.Suffix or ""
    local col, order = self:_col(46)

    local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 46),
        LayoutOrder = order })
    make("TextLabel", { BackgroundTransparency = 1, Text = cfg.Name or "", TextColor3 = THEME.txt,
        TextSize = 13, Font = FONTM, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -60, 0, 18), Position = UDim2.new(0, 2, 0, 2) }).Parent = row
    local function fmt(v) return tostring(v) .. (suffix ~= "" and " " .. suffix or "") end
    local valLbl = make("TextLabel", { BackgroundTransparency = 1, Text = fmt(value),
        TextColor3 = THEME.sub, TextSize = 12, Font = FONT, TextXAlignment = Enum.TextXAlignment.Right,
        Size = UDim2.new(0, 56, 0, 18), Position = UDim2.new(1, -56, 0, 2) })
    valLbl.Parent = row

    local track = make("Frame", { BackgroundColor3 = THEME.trackOff, BorderSizePixel = 0,
        Size = UDim2.new(1, -2, 0, 4), Position = UDim2.new(0, 2, 0, 30) }, { corner(2) })
    local function pct(v) if maxV == minV then return 0 end return (v - minV) / (maxV - minV) end
    local fill = make("Frame", { BackgroundColor3 = THEME.accent, BorderSizePixel = 0,
        Size = UDim2.new(pct(value), 0, 1, 0) }, { corner(2), stroke(THEME.accent, 3, 0.55) })
    fill.Parent = track
    local handle = make("Frame", { BackgroundColor3 = THEME.knob, BorderSizePixel = 0,
        Size = UDim2.new(0, 11, 0, 11), AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(pct(value), 0, 0.5, 0) }, { corner(6) })
    handle.Parent = track
    track.Parent = row

    local function setFromX(absX, fire)
        local rel = math.clamp((absX - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
        local raw = minV + (maxV - minV) * rel
        local snapped = math.floor((raw / inc) + 0.5) * inc
        snapped = math.clamp(snapped, math.min(minV, maxV), math.max(minV, maxV))
        snapped = math.floor(snapped * 1000 + 0.5) / 1000
        value = snapped
        local pp = pct(value)
        fill.Size = UDim2.new(pp, 0, 1, 0)
        handle.Position = UDim2.new(pp, 0, 0.5, 0)
        valLbl.Text = fmt(value)
        if fire and cfg.Callback then
            task.spawn(function()
                local ok, err = pcall(cfg.Callback, value)
                if not ok then warn("[Flashware] slider error:", err) end
            end)
        end
    end

    local hit = make("TextButton", { BackgroundTransparency = 1, Text = "",
        Size = UDim2.new(1, 0, 0, 22), Position = UDim2.new(0, 0, 0, 22), ZIndex = 2 })
    hit.Parent = row
    local dragging = false
    hit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true; setFromX(UserInputService:GetMouseLocation().X, true)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
            or input.UserInputType == Enum.UserInputType.Touch) then
            setFromX(UserInputService:GetMouseLocation().X, true)
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
            or input.UserInputType == Enum.UserInputType.Touch then dragging = false end
    end)
    row.Parent = col

    local handleTbl = { Set = function(_, v) value = tonumber(v) or value
        local pp = pct(value); fill.Size = UDim2.new(pp, 0, 1, 0)
        handle.Position = UDim2.new(pp, 0, 0.5, 0); valLbl.Text = fmt(value) end, CurrentValue = value }
    if cfg.Flag then self.flags[cfg.Flag] = handleTbl end
    return handleTbl
end

function Tab:CreateDropdown(cfg)
    local options = cfg.Options or {}
    local current = (cfg.CurrentOption and cfg.CurrentOption[1]) or options[1] or ""
    local open = false
    local rowH, itemH = 30, 26
    local listH = #options * (itemH + 2) + 6
    local col, order = self:_col(rowH + 6)

    local wrapper = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, rowH),
        AutomaticSize = Enum.AutomaticSize.None, LayoutOrder = order })
    local head = make("TextButton", { BackgroundTransparency = 1, Text = "",
        Size = UDim2.new(1, 0, 0, rowH) })
    make("TextLabel", { BackgroundTransparency = 1, Text = cfg.Name or "", TextColor3 = THEME.txt,
        TextSize = 13, Font = FONTM, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(0.5, 0, 1, 0), Position = UDim2.new(0, 2, 0, 0) }).Parent = head
    local valLbl = make("TextLabel", { BackgroundTransparency = 1, Text = tostring(current),
        TextColor3 = THEME.sub, TextSize = 12, Font = FONT, TextXAlignment = Enum.TextXAlignment.Right,
        Size = UDim2.new(0.5, -20, 1, 0), Position = UDim2.new(0.5, 0, 0, 0) })
    valLbl.Parent = head
    local arrow = make("TextLabel", { BackgroundTransparency = 1, Text = "v", TextColor3 = THEME.sub,
        TextSize = 11, Font = FONTB, TextXAlignment = Enum.TextXAlignment.Right,
        AnchorPoint = Vector2.new(1, 0.5), Size = UDim2.new(0, 14, 1, 0), Position = UDim2.new(1, 0, 0.5, 0) })
    arrow.Parent = head
    head.Parent = wrapper

    local listFrame = make("Frame", { BackgroundColor3 = THEME.panel2, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, listH), Position = UDim2.new(0, 0, 0, rowH + 2), Visible = false,
        ClipsDescendants = true }, { corner(8), stroke(THEME.line, 1, 0.9), pad(4) })
    make("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }).Parent = listFrame

    local function choose(opt, fire)
        current = opt
        valLbl.Text = tostring(opt)
        if fire and cfg.Callback then
            task.spawn(function()
                local ok, err = pcall(cfg.Callback, { opt })
                if not ok then warn("[Flashware] dropdown error:", err) end
            end)
        end
    end
    local function setOpen(o)
        open = o
        listFrame.Visible = o
        arrow.Text = o and "^" or "v"
        wrapper.Size = UDim2.new(1, 0, 0, o and (rowH + 2 + listH) or rowH)
    end
    for i, opt in ipairs(options) do
        local o = make("TextButton", { BackgroundColor3 = THEME.active, BackgroundTransparency = 0.4,
            AutoButtonColor = false, BorderSizePixel = 0, Text = tostring(opt), TextColor3 = THEME.txt,
            TextSize = 12, Font = FONT, Size = UDim2.new(1, 0, 0, itemH), LayoutOrder = i }, { corner(6) })
        o.Parent = listFrame
        o.MouseButton1Click:Connect(function() choose(opt, true); setOpen(false) end)
    end
    listFrame.Parent = wrapper
    wrapper.Parent = col
    head.MouseButton1Click:Connect(function() setOpen(not open) end)

    local handleTbl = { Set = function(_, v) choose(v, true) end }
    if cfg.Flag then self.flags[cfg.Flag] = handleTbl end
    return handleTbl
end

function Tab:CreateKeybind(cfg)
    local key = cfg.CurrentKeybind or cfg.Default or "None"
    local col, order = self:_col(30)
    local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = order })
    make("TextLabel", { BackgroundTransparency = 1, Text = cfg.Name or "", TextColor3 = THEME.txt,
        TextSize = 13, Font = FONTM, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -80, 1, 0), Position = UDim2.new(0, 2, 0, 0) }).Parent = row
    local box = make("TextButton", { BackgroundColor3 = THEME.active, BackgroundTransparency = 0.35,
        AutoButtonColor = false, BorderSizePixel = 0, Text = "[" .. tostring(key) .. "]",
        TextColor3 = THEME.sub, TextSize = 11, Font = FONTM, AnchorPoint = Vector2.new(1, 0.5),
        Size = UDim2.new(0, 74, 0, 22), Position = UDim2.new(1, 0, 0.5, 0) }, { corner(6) })
    box.Parent = row
    row.Parent = col

    local listening = false
    box.MouseButton1Click:Connect(function()
        listening = true; box.Text = "[...]"; box.TextColor3 = THEME.accent
    end)
    UserInputService.InputBegan:Connect(function(input, gpe)
        if not listening then return end
        if input.UserInputType == Enum.UserInputType.Keyboard then
            listening = false
            key = input.KeyCode.Name
            box.Text = "[" .. key .. "]"; box.TextColor3 = THEME.sub
            if cfg.Callback then task.spawn(function() pcall(cfg.Callback, input.KeyCode) end) end
        end
    end)
    return { Set = function(_, k) key = tostring(k); box.Text = "[" .. key .. "]" end }
end

function Tab:CreateInput(cfg)
    local col, order = self:_col(30)
    local row = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = order })
    make("TextLabel", { BackgroundTransparency = 1, Text = cfg.Name or "", TextColor3 = THEME.txt,
        TextSize = 13, Font = FONTM, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(0.42, 0, 1, 0), Position = UDim2.new(0, 2, 0, 0) }).Parent = row
    local box = make("TextBox", { BackgroundColor3 = THEME.active, BackgroundTransparency = 0.35,
        BorderSizePixel = 0, Text = cfg.CurrentValue or "", PlaceholderText = cfg.PlaceholderText or "...",
        PlaceholderColor3 = THEME.dim, TextColor3 = THEME.txt, TextSize = 12, Font = FONT,
        ClearTextOnFocus = false, AnchorPoint = Vector2.new(1, 0.5),
        Size = UDim2.new(0.55, 0, 0, 24), Position = UDim2.new(1, 0, 0.5, 0) },
        { corner(6), pad(nil, 8, 0, 8, 0) })
    box.Parent = row
    row.Parent = col
    box.FocusLost:Connect(function()
        if cfg.Callback then task.spawn(function() pcall(cfg.Callback, box.Text) end) end
    end)
    return { Set = function(_, t) box.Text = tostring(t) end }
end

function Tab:CreateButton(cfg)
    local col, order = self:_col(36)
    local btn = make("TextButton", { BackgroundColor3 = THEME.active, BackgroundTransparency = 0.45,
        AutoButtonColor = false, BorderSizePixel = 0, Text = "", Size = UDim2.new(1, 0, 0, 30),
        LayoutOrder = order }, { corner(7), stroke(THEME.line, 1, 0.9) })
    make("TextLabel", { BackgroundTransparency = 1, Text = cfg.Name or "", TextColor3 = THEME.txt,
        TextSize = 12.5, Font = FONTM, Size = UDim2.new(1, 0, 1, 0) }).Parent = btn
    btn.Parent = col
    btn.MouseEnter:Connect(function() tween(btn, FAST, { BackgroundTransparency = 0.2 }) end)
    btn.MouseLeave:Connect(function() tween(btn, FAST, { BackgroundTransparency = 0.45 }) end)
    btn.MouseButton1Click:Connect(function()
        if cfg.Callback then
            task.spawn(function()
                local ok, err = pcall(cfg.Callback)
                if not ok then warn("[Flashware] button error:", err) end
            end)
        end
    end)
    return { Set = function() end }
end

function Tab:CreateLabel(text, iconId, color, bold)
    local col, order = self:_col(30)
    local lbl = make("TextLabel", { BackgroundTransparency = 1, Text = tostring(text or ""),
        TextColor3 = color or THEME.sub, TextSize = 12, Font = bold and FONTB or FONT,
        TextXAlignment = Enum.TextXAlignment.Left, TextWrapped = true,
        Size = UDim2.new(1, 0, 0, 28), LayoutOrder = order }, { pad(nil, 2, 0, 2, 0) })
    lbl.Parent = col
    return { Set = function(_, t) lbl.Text = tostring(t) end }
end

----------------------------------------------------------------------
-- Window object
----------------------------------------------------------------------
local Window = {}
Window.__index = Window

function Window:CreateTab(name, image)
    local tab = setmetatable({ flags = self.flags, h = { 0, 0 }, _order = { 0, 0 }, cur = nil }, Tab)

    -- sidebar entry
    local btn = make("TextButton", { BackgroundColor3 = THEME.active, BackgroundTransparency = 1,
        AutoButtonColor = false, BorderSizePixel = 0, Text = "", Size = UDim2.new(1, 0, 0, 34),
        LayoutOrder = #self.tabs + 1 }, { corner(8) })
    local ic = iconDot(THEME.dim, 7); ic.Position = UDim2.new(0, 12, 0.5, 0); ic.Parent = btn
    local nameLbl = make("TextLabel", { Name = "TabName", BackgroundTransparency = 1, Text = name or "",
        TextColor3 = THEME.dim, TextSize = 12.5, Font = FONTM, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -30, 1, 0), Position = UDim2.new(0, 28, 0, 0) })
    nameLbl.Parent = btn
    btn.Parent = self.sidebar

    -- content page: scrolling frame -> holder -> two columns
    local page = make("ScrollingFrame", { Name = name, BackgroundTransparency = 1, BorderSizePixel = 0,
        Visible = false, Size = UDim2.new(1, 0, 1, 0), ScrollBarThickness = 3,
        ScrollBarImageColor3 = THEME.active, ScrollBarImageTransparency = 0.3,
        CanvasSize = UDim2.new(0, 0, 0, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y })
    make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder }).Parent = page
    pad(nil, 20, 16, 16, 16).Parent = page
    local holder = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y })
    local leftCol = make("Frame", { Name = "Left", BackgroundTransparency = 1,
        Size = UDim2.new(0.5, -10, 0, 0), Position = UDim2.new(0, 0, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y })
    make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }).Parent = leftCol
    local rightCol = make("Frame", { Name = "Right", BackgroundTransparency = 1,
        Size = UDim2.new(0.5, -10, 0, 0), Position = UDim2.new(0.5, 10, 0, 0),
        AutomaticSize = Enum.AutomaticSize.Y })
    make("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }).Parent = rightCol
    leftCol.Parent = holder; rightCol.Parent = holder
    holder.Parent = page
    page.Parent = self.content

    tab.cols = { leftCol, rightCol }
    tab.page = page
    tab.button = btn
    tab.nameLabel = nameLbl
    tab.iconDot = ic

    local function activate()
        for _, t in ipairs(self.tabs) do
            t.page.Visible = false
            t.nameLabel.TextColor3 = THEME.dim
            t.iconDot.BackgroundColor3 = THEME.dim
        end
        page.Visible = true
        nameLbl.TextColor3 = THEME.txt
        ic.BackgroundColor3 = THEME.accent
        -- top bar pill reflects the active tab
        self.topPillLabel.Text = name or ""
        self.topPillDot.BackgroundColor3 = THEME.accent
    end
    btn.MouseButton1Click:Connect(activate)
    btn.MouseEnter:Connect(function()
        if not page.Visible then nameLbl.TextColor3 = THEME.sub end
    end)
    btn.MouseLeave:Connect(function()
        if not page.Visible then nameLbl.TextColor3 = THEME.dim end
    end)

    table.insert(self.tabs, tab)
    if #self.tabs == 1 then activate() end
    return tab
end

----------------------------------------------------------------------
-- HUD widgets
----------------------------------------------------------------------
function Window:CreateHotkeys(list)
    local f = make("Frame", { Name = "Hotkeys", BackgroundColor3 = THEME.panel,
        BackgroundTransparency = 0.1, BorderSizePixel = 0, Size = UDim2.new(0, 150, 0, 0),
        Position = UDim2.new(0, 16, 0, 320), AutomaticSize = Enum.AutomaticSize.Y, ZIndex = 2 },
        { corner(10), stroke(THEME.line, 1, 0.9), pad(10) })
    make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }).Parent = f
    local head = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16), LayoutOrder = 0, ZIndex = 2 })
    local hd = iconDot(THEME.accent, 7); hd.Position = UDim2.new(0, 0, 0.5, 0); hd.ZIndex = 2; hd.Parent = head
    make("TextLabel", { BackgroundTransparency = 1, Text = "Hotkeys", TextColor3 = THEME.txt,
        TextSize = 12, Font = FONTB, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 2,
        Size = UDim2.new(1, -16, 1, 0), Position = UDim2.new(0, 14, 0, 0) }).Parent = head
    head.Parent = f
    for i, item in ipairs(list or {}) do
        local r = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 15), LayoutOrder = i, ZIndex = 2 })
        make("TextLabel", { BackgroundTransparency = 1, Text = item.name or "", TextColor3 = THEME.sub,
            TextSize = 11, Font = FONT, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 2,
            Size = UDim2.new(1, -46, 1, 0) }).Parent = r
        make("TextLabel", { BackgroundTransparency = 1, Text = "[" .. (item.key or "") .. "]",
            TextColor3 = THEME.dim, TextSize = 11, Font = FONTM, TextXAlignment = Enum.TextXAlignment.Right,
            ZIndex = 2, Size = UDim2.new(0, 46, 1, 0), Position = UDim2.new(1, -46, 0, 0) }).Parent = r
        r.Parent = f
    end
    f.Parent = self.gui
    dragify(f, f)
    return f
end

function Window:CreateStats(list)
    local holder = make("Frame", { Name = "Stats", BackgroundTransparency = 1,
        Size = UDim2.new(0, 120, 0, 0), Position = UDim2.new(0, 16, 0, 470),
        AutomaticSize = Enum.AutomaticSize.Y, ZIndex = 2 })
    make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }).Parent = holder
    local map = {}
    for i, item in ipairs(list or {}) do
        local chip = make("Frame", { BackgroundColor3 = THEME.panel, BackgroundTransparency = 0.1,
            BorderSizePixel = 0, Size = UDim2.new(1, 0, 0, 26), LayoutOrder = i, ZIndex = 2 },
            { corner(8), stroke(THEME.line, 1, 0.9) })
        local d = iconDot(THEME.accent, 6); d.Position = UDim2.new(0, 10, 0.5, 0); d.ZIndex = 2; d.Parent = chip
        make("TextLabel", { BackgroundTransparency = 1, Text = item.name or "", TextColor3 = THEME.sub,
            TextSize = 11, Font = FONT, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 2,
            Size = UDim2.new(1, -60, 1, 0), Position = UDim2.new(0, 22, 0, 0) }).Parent = chip
        local val = make("TextLabel", { BackgroundTransparency = 1, Text = tostring(item.value or ""),
            TextColor3 = THEME.txt, TextSize = 11, Font = FONTB, TextXAlignment = Enum.TextXAlignment.Right,
            ZIndex = 2, Size = UDim2.new(0, 46, 1, 0), Position = UDim2.new(1, -54, 0, 0) })
        val.Parent = chip
        chip.Parent = holder
        map[item.name or tostring(i)] = val
    end
    holder.Parent = self.gui
    return { Set = function(_, name, value)
        local v = map[name]; if v then v.Text = tostring(value) end
    end, frame = holder }
end

function Window:CreateVelocityGraph(cfg)
    cfg = cfg or {}
    local bars = cfg.Bars or 46
    local maxSpeed = cfg.MaxSpeed or 120
    local f = make("Frame", { Name = "Velocity", BackgroundColor3 = THEME.panel,
        BackgroundTransparency = 0.1, BorderSizePixel = 0, Size = UDim2.new(0, 170, 0, 72),
        AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -40), ZIndex = 2 },
        { corner(10), stroke(THEME.line, 1, 0.9), pad(10) })
    make("TextLabel", { BackgroundTransparency = 1, Text = "Velocity", TextColor3 = THEME.txt,
        TextSize = 11, Font = FONTB, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 2,
        Size = UDim2.new(1, -40, 0, 14) }).Parent = f
    local valLbl = make("TextLabel", { BackgroundTransparency = 1, Text = "0", TextColor3 = THEME.accent,
        TextSize = 11, Font = FONTB, TextXAlignment = Enum.TextXAlignment.Right, ZIndex = 2,
        Size = UDim2.new(0, 40, 0, 14), Position = UDim2.new(1, -40, 0, 0) })
    valLbl.Parent = f
    local graph = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34),
        Position = UDim2.new(0, 0, 0, 18), ClipsDescendants = true, ZIndex = 2 })
    make("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 1),
        VerticalAlignment = Enum.VerticalAlignment.Bottom, SortOrder = Enum.SortOrder.LayoutOrder }).Parent = graph
    local barObjs = {}
    local bw = 1 / bars
    for i = 1, bars do
        local b = make("Frame", { BackgroundColor3 = THEME.accent, BackgroundTransparency = 0.15,
            BorderSizePixel = 0, Size = UDim2.new(bw, -1, 0, 1), LayoutOrder = i, ZIndex = 2 }, { corner(1) })
        b.Parent = graph
        barObjs[i] = b
    end
    graph.Parent = f
    f.Parent = self.gui
    local samples = {}
    for i = 1, bars do samples[i] = 0 end
    return { Set = function(_, speed)
        speed = tonumber(speed) or 0
        valLbl.Text = tostring(math.floor(speed + 0.5))
        table.remove(samples, 1)
        samples[bars] = speed
        for i = 1, bars do
            local h = math.clamp(samples[i] / maxSpeed, 0, 1)
            barObjs[i].Size = UDim2.new(bw, -1, h, 0)
            barObjs[i].BackgroundTransparency = 0.5 - h * 0.35
        end
    end, frame = f }
end

----------------------------------------------------------------------
-- Library
----------------------------------------------------------------------
local Library = {}
Library.__index = Library

function Library:CreateWindow(cfg)
    cfg = cfg or {}
    local gui = make("ScreenGui", { Name = "FlashwareUI", ResetOnSpawn = false,
        IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        DisplayOrder = 9999 })
    gui.Parent = getParentGui()

    local root = make("Frame", { Name = "Root", BackgroundTransparency = 1, BorderSizePixel = 0,
        Size = UDim2.new(0, 620, 0, 400), Position = UDim2.new(0.5, -310, 0.5, -200) })
    root.Parent = gui

    local main = make("Frame", { Name = "Main", BackgroundColor3 = THEME.panel,
        BackgroundTransparency = 0.05, BorderSizePixel = 0, Size = UDim2.new(1, 0, 1, 0),
        ClipsDescendants = true }, {
            corner(12),
            make("UIGradient", {
                Rotation = 90,
                Color = ColorSequence.new({
                    ColorSequenceKeypoint.new(0, THEME.panelTop),
                    ColorSequenceKeypoint.new(0.55, THEME.panel),
                    ColorSequenceKeypoint.new(1, THEME.panelBot),
                }),
            }),
            stroke(THEME.glow, 1.5, 0.35),   -- purple rim glow
        })
    main.Parent = root
    -- faint twinkling sparkles in the background
    local sparkle = make("Frame", { Name = "Sparkle", BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, 0), ClipsDescendants = true, ZIndex = 0 })
    sparkle.Parent = main
    do
        local stars = {}
        for _ = 1, 14 do
            local s = math.random(2, 4)
            local st = make("Frame", { BackgroundColor3 = Color3.fromRGB(230, 210, 245),
                BorderSizePixel = 0, Size = UDim2.new(0, s, 0, s), ZIndex = 0,
                Position = UDim2.new(math.random(), 0, math.random(), 0),
                BackgroundTransparency = 0.6 + math.random() * 0.3 }, { corner(99) })
            st.Parent = sparkle
            stars[#stars + 1] = { o = st, base = st.BackgroundTransparency, ph = math.random() * 6.28 }
        end
        task.spawn(function()
            while sparkle.Parent do
                local t = os.clock()
                for _, s in ipairs(stars) do
                    s.o.BackgroundTransparency = math.clamp(s.base + math.sin(t * 1.5 + s.ph) * 0.25, 0.4, 0.95)
                end
                RunService.Heartbeat:Wait()
            end
        end)
    end

    -- intro pop
    root.Size = UDim2.new(0, 610, 0, 392)
    tween(root, TweenInfo.new(0.24, Enum.EasingStyle.Quad), { Size = UDim2.new(0, 620, 0, 400) })

    ----------------------------------------------------------------
    -- top bar
    ----------------------------------------------------------------
    local bar = make("Frame", { Name = "Bar", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 46) })
    local logoText = tostring(cfg.Name or "flashware"):gsub("[^%a]", ""):lower()
    if logoText == "" then logoText = "flashware" end
    make("TextLabel", { Name = "Logo", BackgroundTransparency = 1, Text = logoText,
        TextColor3 = THEME.txt, TextSize = 18, Font = FONTB, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(0, 150, 1, 0), Position = UDim2.new(0, 18, 0, 0) }).Parent = bar

    -- active-tab pill (shows current tab, like Flashware's top sub-tab)
    local topPill = make("Frame", { BackgroundColor3 = THEME.active, BackgroundTransparency = 0.4,
        BorderSizePixel = 0, Size = UDim2.new(0, 120, 0, 26), Position = UDim2.new(0, 168, 0.5, -13) },
        { corner(8) })
    local topPillDot = iconDot(THEME.accent, 6); topPillDot.Position = UDim2.new(0, 12, 0.5, 0); topPillDot.Parent = topPill
    local topPillLabel = make("TextLabel", { BackgroundTransparency = 1, Text = "", TextColor3 = THEME.txt,
        TextSize = 12, Font = FONTM, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -28, 1, 0), Position = UDim2.new(0, 24, 0, 0) })
    topPillLabel.Parent = topPill
    topPill.Parent = bar

    -- gear + min + close on the right
    local gear = make("TextLabel", { BackgroundTransparency = 1, Text = utf8.char(0x2699),
        TextColor3 = THEME.sub, TextSize = 16, Font = FONT, Size = UDim2.new(0, 26, 1, 0),
        Position = UDim2.new(1, -94, 0, 0) })
    gear.Parent = bar
    local minBtn = make("TextButton", { BackgroundTransparency = 1, Text = "–", TextColor3 = THEME.sub,
        TextSize = 18, Font = FONTB, Size = UDim2.new(0, 26, 1, 0), Position = UDim2.new(1, -64, 0, 0) })
    minBtn.Parent = bar
    local closeBtn = make("TextButton", { BackgroundTransparency = 1, Text = utf8.char(0x2715),
        TextColor3 = THEME.sub, TextSize = 13, Font = FONTB, Size = UDim2.new(0, 26, 1, 0),
        Position = UDim2.new(1, -34, 0, 0) })
    closeBtn.Parent = bar
    make("Frame", { BackgroundColor3 = THEME.line, BackgroundTransparency = 0.88, BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 1), Position = UDim2.new(0, 0, 1, -1) }).Parent = bar
    bar.Parent = main

    ----------------------------------------------------------------
    -- body: sidebar | content
    ----------------------------------------------------------------
    local body = make("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 1, -46),
        Position = UDim2.new(0, 0, 0, 46) })
    body.Parent = main

    local sideWrap = make("Frame", { Name = "SideWrap", BackgroundTransparency = 1,
        Size = UDim2.new(0, 150, 1, 0) })
    sideWrap.Parent = body
    local sidebar = make("Frame", { Name = "Sidebar", BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 1, -56), Position = UDim2.new(0, 0, 0, 4) })
    make("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }).Parent = sidebar
    pad(nil, 10, 6, 10, 0).Parent = sidebar
    sidebar.Parent = sideWrap

    -- profile card (bottom of sidebar)
    local profile = make("Frame", { Name = "Profile", BackgroundTransparency = 1,
        Size = UDim2.new(1, -16, 0, 44), Position = UDim2.new(0, 8, 1, -52) })
    local av = make("ImageLabel", { BackgroundColor3 = THEME.active, BorderSizePixel = 0,
        Image = "", Size = UDim2.new(0, 32, 0, 32), Position = UDim2.new(0, 2, 0.5, -16) }, { corner(8) })
    av.Parent = profile
    make("TextLabel", { BackgroundTransparency = 1, Text = LocalPlayer and LocalPlayer.DisplayName or "Player",
        TextColor3 = THEME.txt, TextSize = 12, Font = FONTB, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -44, 0, 15), Position = UDim2.new(0, 42, 0, 7) }).Parent = profile
    make("TextLabel", { BackgroundTransparency = 1, Text = "Unknown", TextColor3 = THEME.dim,
        TextSize = 10, Font = FONT, TextXAlignment = Enum.TextXAlignment.Left,
        Size = UDim2.new(1, -44, 0, 12), Position = UDim2.new(0, 42, 0, 22) }).Parent = profile
    profile.Parent = sideWrap
    task.spawn(function()
        if not LocalPlayer then return end
        local ok, url = pcall(function()
            return Players:GetUserThumbnailAsync(LocalPlayer.UserId,
                Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
        end)
        if ok and url then av.Image = url end
    end)

    -- vertical divider
    make("Frame", { Name = "Divider", BackgroundColor3 = THEME.line, BackgroundTransparency = 0.9,
        BorderSizePixel = 0, Size = UDim2.new(0, 1, 1, 0), Position = UDim2.new(0, 150, 0, 0) }).Parent = body

    local content = make("Frame", { Name = "Content", BackgroundTransparency = 1,
        Size = UDim2.new(1, -151, 1, 0), Position = UDim2.new(0, 151, 0, 0) })
    content.Parent = body

    ----------------------------------------------------------------
    -- dragging (top bar) + open/close + reopen bubble + keybind
    ----------------------------------------------------------------
    local barHit = make("TextButton", { BackgroundTransparency = 1, Text = "",
        Size = UDim2.new(1, -110, 1, 0) })
    barHit.Parent = bar
    dragify(root, barHit)

    local reopen = make("TextButton", { Name = "Reopen", BackgroundColor3 = THEME.panel,
        AutoButtonColor = false, BorderSizePixel = 0, Text = "", Visible = false,
        Size = UDim2.new(0, 50, 0, 50), Position = UDim2.new(0, 24, 0.5, 0), ZIndex = 60 },
        { corner(25), stroke(THEME.accent, 1.5, 0.2) })
    make("UIStroke", { Color = THEME.accent, Thickness = 6, Transparency = 0.6,
        ApplyStrokeMode = Enum.ApplyStrokeMode.Border }).Parent = reopen
    make("TextLabel", { BackgroundTransparency = 1, Text = "W", TextColor3 = THEME.accent,
        TextSize = 22, Font = FONTB, Size = UDim2.new(1, 0, 1, 0), ZIndex = 61 }).Parent = reopen
    reopen.Parent = gui

    local isOpen = true
    local function setOpen(o) isOpen = o; root.Visible = o; reopen.Visible = not o end
    minBtn.MouseButton1Click:Connect(function() setOpen(false) end)
    closeBtn.MouseButton1Click:Connect(function()
        tween(main, FAST, { BackgroundTransparency = 1 })
        tween(root, FAST, { Size = UDim2.new(0, 610, 0, 392) })
        task.wait(0.16); gui:Destroy()
    end)
    do
        local dg, moved, sm, sp = false, false, nil, nil
        reopen.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch then
                dg = true; moved = false; sm = input.Position; sp = reopen.Position
            end
        end)
        UserInputService.InputChanged:Connect(function(input)
            if dg and (input.UserInputType == Enum.UserInputType.MouseMovement
                or input.UserInputType == Enum.UserInputType.Touch) then
                local d = input.Position - sm
                if d.Magnitude > 5 then moved = true end
                reopen.Position = UDim2.new(sp.X.Scale, sp.X.Offset + d.X, sp.Y.Scale, sp.Y.Offset + d.Y)
            end
        end)
        UserInputService.InputEnded:Connect(function(input)
            if dg and (input.UserInputType == Enum.UserInputType.MouseButton1
                or input.UserInputType == Enum.UserInputType.Touch) then
                dg = false; if not moved then setOpen(true) end
            end
        end)
    end
    local toggleKey = cfg.ToggleKey or Enum.KeyCode.Insert
    UserInputService.InputBegan:Connect(function(input, gpe)
        if gpe then return end
        if input.KeyCode == toggleKey or input.KeyCode == Enum.KeyCode.K then
            setOpen(not isOpen)
        end
    end)

    local win = setmetatable({ gui = gui, root = root, main = main, sidebar = sidebar,
        content = content, tabs = {}, flags = {},
        topPillLabel = topPillLabel, topPillDot = topPillDot, setOpen = function(_, o) setOpen(o) end },
        Window)
    Library.Flags = win.flags
    return win
end

-- no-op compatibility stubs
function Library:Notify() end
function Library:LoadConfiguration() end
function Library:Destroy() end

return Library
