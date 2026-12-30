-- Flashware | UI library

local NAME = "flashware"

local ASSETS = {
    Cursor = "rbxassetid://11720549734",
    Title = "",
    BlankIcon = "rbxasset://textures/Blank.png",
}

-- re-running the script unloads the previous copy first (files are kept on a reload)
local ENV: any = (getgenv and getgenv()) or _G
if ENV.flashware_unload then
    pcall(ENV.flashware_unload)
    ENV.flashware_unload = nil
end

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local GuiService = game:GetService("GuiService")
local Lighting = game:GetService("Lighting")
local TeleportService = game:GetService("TeleportService")
local ContextActionService = game:GetService("ContextActionService")
local Stats = game:GetService("Stats")

local Theme = {
    Window = Color3.fromRGB(15, 18, 27),
    Panel = Color3.fromRGB(21, 25, 36),
    Border = Color3.fromRGB(44, 52, 71),
    Accent = Color3.fromRGB(74, 140, 255),
    AccentBright = Color3.fromRGB(150, 190, 255),
    Text = Color3.fromRGB(233, 237, 246),
    Sub = Color3.fromRGB(150, 160, 181),
    Dim = Color3.fromRGB(104, 114, 135),
    Danger = Color3.fromRGB(236, 110, 120),
    Dust = Color3.fromRGB(198, 220, 255),
    ElementCard = Color3.fromRGB(31, 37, 52), -- background card behind naked elements (toggle, slider, keybind, ...)
    ElementCardAlpha = 0.55,                  -- 1 = invisible, 0 = solid
    Font = Enum.Font.Code,
}

-- THEME ENGINE ----------------------------------------------------------------
-- Every color/font passed to New() is matched against the palette. When a theme
-- is applied, all matching instances repaint live; anything that needs a custom
-- repaint (gradients etc.) registers in ThemePaint as {Ref = instance or nil, Fn = fn}.
-- Entries with no Ref are permanent; the rest die with their instance.
local ThemeBound, ThemePaint = {}, {}
local ThemeRev = nil

local function BuildThemeRev()
    local rev = {}
    for k, v in Theme do
        if typeof(v) == "Color3" or typeof(v) == "EnumItem" then
            rev[v] = k
        end
    end
    ThemeRev = rev
end
BuildThemeRev()

-- repaints every theme-bound instance + custom closures (call after merging a theme)
local function RepaintTheme()
    local alive = {}
    for _, b in ThemeBound do
        local inst = b[1]
        if inst and inst.Parent ~= nil then
            alive[#alive + 1] = b
            pcall(function()
                inst[b[2]] = Theme[b[3]]
            end)
        end
    end
    ThemeBound = alive
    local paintAlive = {}
    for _, e in ThemePaint do
        if e.Ref == nil or (e.Ref.Parent ~= nil) then
            paintAlive[#paintAlive + 1] = e
            pcall(e.Fn)
        end
    end
    ThemePaint = paintAlive
end

-- register a custom repaint closure (Ref optional: dies with that instance)
local function OnThemePaint(ref, fn)
    ThemePaint[#ThemePaint + 1] = {Ref = ref, Fn = fn}
end

local TAB_W, DOCK_W, GAP, HEADER_H = 172, 52, 6, 34

-------------------------------------------------
-- HELPERS
-------------------------------------------------
-- every instance goes through cloneref when the executor has it (checked once, no pcall per call)
local HAS_CLONEREF = type(cloneref) == "function"
local function Protect(obj)
    if HAS_CLONEREF then
        return cloneref(obj)
    end
    return obj
end



local function New(class, props, kids)
    local o = Protect(Instance.new(class))
    if class == "ScrollingFrame" then
        -- native scrollbar is hidden by default; NiceScroll draws a custom one
        o.ScrollBarThickness = 0
        o.VerticalScrollBarInset = Enum.ScrollBarInset.None
        o.ScrollBarImageTransparency = 1
    end
    for k, v in props do
        o[k] = v
        -- remember palette-bound values so a theme change can repaint them live
        local tv = typeof(v)
        if ThemeRev and (tv == "Color3" or tv == "EnumItem") then
            local key = ThemeRev[v]
            if key then
                ThemeBound[#ThemeBound + 1] = {o, k, key}
            end
        end
    end
    for _, c in kids or {} do
        c.Parent = o
    end
    return o
end

local function Tween(obj, props, t, style, dir)
    local tw = TweenService:Create(obj, TweenInfo.new(t or 0.15, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
    tw:Play()
    return tw
end

local function Lerp(a, b, t)
    return a + (b - a) * t
end

local function Stroke()
    return New("UIStroke", {Color = Theme.Border, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border})
end

local function NoInput(inst)
    inst.Interactable = false
end

local function SafeCall(fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        warn("[" .. NAME .. "] " .. tostring(err))
    end
end

local function GetGuiParent()
    local cg = game:GetService("CoreGui")
    local ok = pcall(function()
        local f = Instance.new("Folder")
        f.Parent = cg
        f:Destroy()
    end)
    if ok then
        return cg
    end
    return Players.LocalPlayer:WaitForChild("PlayerGui")
end

local function NewScreenGui(name, order, parent)
    local g = New("ScreenGui", {
        Name = name, ResetOnSpawn = false, IgnoreGuiInset = true,
        DisplayOrder = order, ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    })
    g.ScreenInsets = Enum.ScreenInsets.None
    g.Parent = parent
    return g
end

local function CopyText(text)
    if setclipboard then
        return pcall(setclipboard, text)
    end
    return false
end

-- true once an ImageLabel's image has loaded
local function ImageReady(img)
    return img.IsLoaded or img.ContentImageSize.X > 0
end

-- loads an image even while it is hidden (Roblox only loads images that are being drawn)
local function PreloadImage(img)
    local good = false
    game:GetService("ContentProvider"):PreloadAsync({img}, function(_, status)
        if status == Enum.AssetFetchStatus.Success then
            good = true
        end
    end)
    return good or ImageReady(img)
end

-- Soft pink glow hugging the edges (static, subtle)
local GLOW_LAYERS, GLOW_STEP, GLOW_OPACITY = 7, 2.4, 0.024

local function MakeGlow(parent)
    local holder = New("Frame", {Size = UDim2.fromScale(0, 0), BackgroundTransparency = 1, ZIndex = 1, Parent = parent})
    local layers = {}
    for i = 1, GLOW_LAYERS do
        layers[i] = New("Frame", {
            BackgroundColor3 = Theme.Accent, BackgroundTransparency = 1, BorderSizePixel = 0, Parent = holder,
        }, { New("UICorner", {CornerRadius = UDim.new(0, i * GLOW_STEP)}) })
    end
    return {Holder = holder, Layers = layers}
end

local function LayoutGlow(glow, x, w, h)
    glow.Holder.Position = UDim2.fromOffset(x, 0)
    for i, l in glow.Layers do
        local e = i * GLOW_STEP
        l.Position = UDim2.fromOffset(-e, -e + 4)
        l.Size = UDim2.fromOffset(w + e * 2, h + e * 2)
    end
end

local function SetGlow(glow, k)
    for _, l in glow.Layers do
        l.BackgroundTransparency = 1 - GLOW_OPACITY * k
    end
end

-- Accent line with a light band that sweeps across it
local function ShimmerLine(parent)
    local line = New("Frame", {
        Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = Color3.new(1, 1, 1),
        BorderSizePixel = 0, ZIndex = 5, Parent = parent,
    })
    local grad = New("UIGradient", {
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Theme.Accent),
            ColorSequenceKeypoint.new(0.35, Theme.Accent),
            ColorSequenceKeypoint.new(0.5, Theme.AccentBright),
            ColorSequenceKeypoint.new(0.65, Theme.Accent),
            ColorSequenceKeypoint.new(1, Theme.Accent),
        }),
        Parent = line,
    })
    OnThemePaint(line, function()
        grad.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Theme.Accent),
            ColorSequenceKeypoint.new(0.35, Theme.Accent),
            ColorSequenceKeypoint.new(0.5, Theme.AccentBright),
            ColorSequenceKeypoint.new(0.65, Theme.Accent),
            ColorSequenceKeypoint.new(1, Theme.Accent),
        })
    end)
    return grad
end

local function MakeFx(parent)
    local layer = New("Frame", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
        ClipsDescendants = true, ZIndex = 100, Parent = parent,
    })
    NoInput(layer)
    return layer
end

-- Tiny, barely visible dust that slowly falls
local function Particles(layer, w, h, count)
    for _ = 1, count do
        local p = New("Frame", {BackgroundColor3 = Theme.Dust, BorderSizePixel = 0, ZIndex = 100, Parent = layer})
        task.spawn(function()
            local first = true
            while p.Parent do
                local size = math.random() < 0.7 and 1 or 2
                local x = math.random() * w
                local startY = first and math.random() * h or -4
                first = false
                local speed = 18 + math.random() * 16
                local dist = h + 6 - startY
                local sway = (math.random() - 0.5) * 36
                p.Size = UDim2.fromOffset(size, size)
                p.BackgroundTransparency = 0.82 + math.random() * 0.12
                p.Position = UDim2.fromOffset(x, startY)
                local tw = TweenService:Create(p, TweenInfo.new(dist / speed, Enum.EasingStyle.Linear), {
                    Position = UDim2.fromOffset(x + sway, h + 2),
                })
                tw:Play()
                tw.Completed:Wait()
            end
        end)
    end
end

-- template avatar used by Private Mode (gray head + shoulders)
local function MakeSilhouette(parent)
    local f = New("Frame", {
        Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(44, 34, 40), BorderSizePixel = 0,
        ClipsDescendants = true, Visible = false, ZIndex = 5, Parent = parent,
    })
    New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.38), Size = UDim2.fromScale(0.34, 0.34),
        BackgroundColor3 = Theme.Dim, BorderSizePixel = 0, ZIndex = 6, Parent = f,
    }, { New("UICorner", {CornerRadius = UDim.new(1, 0)}) })
    New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0.64), Size = UDim2.fromScale(0.7, 0.6),
        BackgroundColor3 = Theme.Dim, BorderSizePixel = 0, ZIndex = 6, Parent = f,
    }, { New("UICorner", {CornerRadius = UDim.new(0.5, 0)}) })
    return f
end

-- Pink collapse line
local function MakePill(parent, phase)
    local P: any = {Hv = 0, Target = 0, Down = false}
    P.Hit = New("TextButton", {
        Size = UDim2.fromOffset(24, 116), AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1,
        Text = "", AutoButtonColor = false, ZIndex = 8, Parent = parent,
    })
    P.Halo = New("Frame", {
        Size = UDim2.fromOffset(13, 72), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        BackgroundColor3 = Theme.Accent, BackgroundTransparency = 1, BorderSizePixel = 0, ZIndex = 7, Parent = P.Hit,
    }, { New("UICorner", {CornerRadius = UDim.new(1, 0)}) })
    P.Pill = New("Frame", {
        Size = UDim2.fromOffset(5, 64), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, ZIndex = 8, Parent = P.Hit,
    }, { New("UICorner", {CornerRadius = UDim.new(1, 0)}) })

    P.Hit.MouseEnter:Connect(function()
        P.Target = 1
    end)
    P.Hit.MouseLeave:Connect(function()
        P.Target = 0
        P.Down = false
    end)
    P.Hit.MouseButton1Down:Connect(function()
        P.Down = true
    end)
    P.Hit.MouseButton1Up:Connect(function()
        P.Down = false
    end)

    function P.Update(dt, x, y, e, t)
        P.Hv = P.Hv + (P.Target - P.Hv) * (1 - math.exp(-dt * 12))
        local hv = P.Hv
        local breathe = 0.5 + 0.5 * math.sin(t * 2 + phase)
        local alpha = (0.8 + 0.2 * breathe) * (1 - hv) + hv
        local pw = (5 + 2 * hv) * (P.Down and 0.7 or 1)
        local ph = 64 + 24 * hv
        P.Hit.Position = UDim2.fromOffset(x, y)
        P.Pill.Size = UDim2.fromOffset(pw, ph)
        P.Pill.BackgroundColor3 = Theme.Accent:Lerp(Theme.AccentBright, hv)
        P.Pill.BackgroundTransparency = 1 - e * alpha
        P.Halo.Size = UDim2.fromOffset(pw + 8, ph + 8)
        P.Halo.BackgroundTransparency = 1 - e * (0.1 + 0.14 * hv)
    end
    return P
end

-- keybind display: MouseButton2/3 show as MB2/MB3
local function KeyName(k)
    if not k then
        return "None"
    end
    return (k.Name:gsub("^MouseButton", "MB"))
end

-------------------------------------------------
-- SCROLL: custom scrollbar + direction-aware fade veils
-------------------------------------------------
-- Replaces the native scrollbar with a thin accent thumb that brightens while
-- scrolling and dims again after a moment. Optional veils fade the content out
-- toward the top/bottom edge, shown only when there is still room to scroll.
local function NiceScroll(sf, host, ctx, opts)
    opts = opts or {}
    sf.ScrollBarThickness = 0
    sf.VerticalScrollBarInset = Enum.ScrollBarInset.None

    local GUT_W = 9
    -- high ZIndex so the thumb stays above list rows inside popups too
    local gutter = New("Frame", {
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -2, 0, 2),
        Size = UDim2.new(0, GUT_W, 1, -4), BackgroundTransparency = 1, ZIndex = 305, Parent = host,
    })
    local hit = New("TextButton", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = gutter,
    })
    local thumb = New("Frame", {
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.fromOffset(3, 24),
        BackgroundColor3 = opts.Color or Theme.Accent, BackgroundTransparency = 0.55, BorderSizePixel = 0, ZIndex = 306, Parent = gutter,
    }, { New("UICorner", {CornerRadius = UDim.new(1, 0)}) })

    local topVeil, bottomVeil
    if opts.Veil then
        local vc = opts.VeilColor or Theme.Panel
        local function MakeVeil(transparentTop)
            local v = New("Frame", {
                Size = UDim2.new(1, 0, 0, 18), BackgroundColor3 = vc, BackgroundTransparency = 1,
                BorderSizePixel = 0, ZIndex = 4, Parent = host,
            })
            NoInput(v)
            New("UIGradient", {
                Rotation = 90,
                Transparency = transparentTop
                    and NumberSequence.new({NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0.02)})
                    or NumberSequence.new({NumberSequenceKeypoint.new(0, 0.02), NumberSequenceKeypoint.new(1, 1)}),
                Parent = v,
            })
            return v
        end
        topVeil = MakeVeil(false)
        bottomVeil = MakeVeil(true)
        bottomVeil.AnchorPoint = Vector2.new(0, 1)
        bottomVeil.Position = UDim2.new(0, 0, 1, 0)
    end

    local idleToken = 0
    local function Mark()
        idleToken = idleToken + 1
        thumb.BackgroundTransparency = 0.1
        local my = idleToken
        task.delay(0.9, function()
            if idleToken == my and thumb.Parent then
                Tween(thumb, {BackgroundTransparency = 0.55}, 0.4)
            end
        end)
    end

    local topOn, botOn
    local function Update()
        local canvas = sf.AbsoluteCanvasSize.Y
        local win = sf.AbsoluteWindowSize.Y
        if canvas <= win + 4 then
            gutter.Visible = false
            if topVeil and topOn ~= false then
                topOn = false
                Tween(topVeil, {BackgroundTransparency = 1}, 0.2)
            end
            if bottomVeil and botOn ~= false then
                botOn = false
                Tween(bottomVeil, {BackgroundTransparency = 1}, 0.2)
            end
            return
        end
        gutter.Visible = true
        local th = math.max(26, win * win / canvas)
        local y = math.clamp(sf.CanvasPosition.Y / (canvas - win), 0, 1)
        thumb.Size = UDim2.new(0, 3, 0, th)
        thumb.Position = UDim2.new(1, 0, 0, y * (win - th))
        if topVeil then
            local on = sf.CanvasPosition.Y > 2
            if on ~= topOn then
                topOn = on
                Tween(topVeil, {BackgroundTransparency = on and 0 or 1}, 0.2)
            end
        end
        if bottomVeil then
            local on = sf.CanvasPosition.Y + win < canvas - 2
            if on ~= botOn then
                botOn = on
                Tween(bottomVeil, {BackgroundTransparency = on and 0 or 1}, 0.2)
            end
        end
    end

    -- click the gutter to jump, hold to drag the page
    local drag = false
    hit.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then
            drag = true
            local canvas, win = sf.AbsoluteCanvasSize.Y, sf.AbsoluteWindowSize.Y
            if canvas > win + 4 then
                local rel = math.clamp((i.Position.Y - gutter.AbsolutePosition.Y) / math.max(gutter.AbsoluteSize.Y, 1), 0, 1)
                sf.CanvasPosition = Vector2.new(sf.CanvasPosition.X, rel * (canvas - win))
            end
            Mark()
            Update()
        end
    end)
    local moveConn = UIS.InputChanged:Connect(function(i)
        if drag and i.UserInputType == Enum.UserInputType.MouseMovement then
            local canvas, win = sf.AbsoluteCanvasSize.Y, sf.AbsoluteWindowSize.Y
            if canvas > win + 4 then
                local th = thumb.AbsoluteSize.Y
                sf.CanvasPosition += Vector2.new(0, i.Delta.Y * (canvas - win) / math.max(win - th, 1))
            end
            Mark()
            Update()
        end
    end)
    local endConn = UIS.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then
            drag = false
        end
    end)

    sf:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
        Mark()
        Update()
    end)
    sf:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(Update)
    sf:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(Update)

    -- cleanup: the global conns die with the host frame
    host.Destroying:Connect(function()
        moveConn:Disconnect()
        endConn:Disconnect()
    end)
    task.defer(Update)
end

-------------------------------------------------
-- ICONS (Material PNGs, downloaded once and cached; letter fallback)
-------------------------------------------------
local ICON_DIR = NAME .. "/icons"
local PNG_HEADER = "\137PNG"
local HAS_FS = (isfile and writefile and readfile and getcustomasset and makefolder and isfolder) and true or false

if HAS_FS then
    pcall(function()
        if not isfolder(NAME) then
            makefolder(NAME)
        end
        if not isfolder(ICON_DIR) then
            makefolder(ICON_DIR)
        end
    end)
end

local function IconUrls(cat, name)
    local round = ("%s/%s/materialiconsround/48dp/2x/round_%s_white_48dp.png"):format(cat, name, name)
    local classic = ("%s/drawable-xxxhdpi/ic_%s_white_48dp.png"):format(cat, name)
    return {
        "https://raw.githubusercontent.com/google/material-design-icons/master/png/" .. round,
        "https://raw.githubusercontent.com/google/material-design-icons/3.0.1/" .. classic,
        "https://cdn.jsdelivr.net/gh/google/material-design-icons@3.0.1/" .. classic,
    }
end

local function LoadIcon(img, cat, name, onFail)
    if not HAS_FS then
        if onFail then
            onFail()
        end
        return
    end
    task.spawn(function()
        local path = ICON_DIR .. "/" .. name .. ".png"
        pcall(function()
            if not isfile(path) then
                for _, url in IconUrls(cat, name) do
                    local good, data = pcall(game.HttpGet, game, url)
                    if good and type(data) == "string" and data:sub(1, 4) == PNG_HEADER then
                        writefile(path, data)
                        break
                    end
                end
            end
        end)
        local okFile, exists = pcall(isfile, path)
        if okFile and exists then
            img.Image = getcustomasset(path)
        elseif onFail then
            onFail()
        end
    end)
end

-- brand icons (white marks, tinted with ImageColor3 like the Material icons)
local BRAND_URLS = {
    github = {
        "https://github.githubassets.com/images/modules/logos_page/GitHub-Mark-Light.png",
        "https://github.com/fluidicon.png",
    },
}

local function LoadBrandIcon(img, name, onFail)
    if not HAS_FS then
        if onFail then
            onFail()
        end
        return
    end
    task.spawn(function()
        local path = ICON_DIR .. "/" .. name .. ".png"
        pcall(function()
            if not isfile(path) then
                for _, url in BRAND_URLS[name] or {} do
                    local good, data = pcall(game.HttpGet, game, url)
                    if good and type(data) == "string" and data:sub(1, 4) == PNG_HEADER then
                        writefile(path, data)
                        break
                    end
                end
            end
        end)
        local okFile, exists = pcall(isfile, path)
        if okFile and exists then
            img.Image = getcustomasset(path)
        elseif onFail then
            onFail()
        end
    end)
end

-- Icon with a letter fallback. Returns paint(color), image, letter.
local function MakeIcon(parent, def, size)
    local img = New("ImageLabel", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromOffset(size, size), BackgroundTransparency = 1, Image = "",
        ImageColor3 = Theme.Dim, Parent = parent,
    })
    local letter = New("TextLabel", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1,
        Text = def.Letter or string.sub(def.Name or "?", 1, 1), TextColor3 = Theme.Dim,
        Font = Theme.Font, TextSize = 16, Visible = false, Parent = parent,
    })
    local function Fallback()
        img.Visible = false
        letter.Visible = true
    end
    if def.Icon then
        LoadIcon(img, def.Icon[1], def.Icon[2], Fallback)
    else
        Fallback()
    end
    return function(color, t)
        Tween(img, {ImageColor3 = color}, t or 0.12)
        Tween(letter, {TextColor3 = color}, t or 0.12)
    end, img, letter
end

-------------------------------------------------
-- LIBRARY + NOTIFICATIONS
-------------------------------------------------
local Library: any = {
    Flags = {}, Version = "2.3.0", _hooks = {}, Theme = Theme,
    Settings = {
        MuteNotifications = false, NoCursorGlow = false, PrivateMode = false, NoPopupShadow = false,
        FullPrivacy = false,      -- also hides the display name (on top of Private Mode)
        DragSmooth = 60,          -- 0 = slow glide, 100 = nearly instant dragging
        ElementCards = true,      -- background cards behind naked elements
        LoadingColor = Color3.fromRGB(30, 30, 33), -- first-load gray (editable)
        Theme = "",               -- last applied theme name
    },
}

local SETTINGS_FILE = NAME .. "/settings.json"

-- settings JSON supports Color3 / Font values too
local function EncodeValue(v)
    if typeof(v) == "Color3" then
        return {__c = {v.R, v.G, v.B}}
    end
    if typeof(v) == "EnumItem" then
        return {__e = v.Name}
    end
    return v
end

local function DecodeValue(v)
    if type(v) == "table" and type(v.__c) == "table" then
        return Color3.new(v.__c[1] or 0, v.__c[2] or 0, v.__c[3] or 0)
    end
    if type(v) == "table" and type(v.__e) == "string" then
        local ok, e = pcall(function()
            return Enum.Font[v.__e]
        end)
        if ok then
            return e
        end
    end
    return v
end

pcall(function()
    if HAS_FS and isfile(SETTINGS_FILE) then
        for k, v in HttpService:JSONDecode(readfile(SETTINGS_FILE)) do
            if Library.Settings[k] ~= nil then
                Library.Settings[k] = DecodeValue(v)
            end
        end
    end
end)

function Library:SetSetting(name, value)
    Library.Settings[name] = value
    pcall(function()
        if HAS_FS then
            local out = {}
            for k, v in Library.Settings do
                out[k] = EncodeValue(v)
            end
            writefile(SETTINGS_FILE, HttpService:JSONEncode(out))
        end
    end)
    for _, fn in Library._hooks do
        SafeCall(fn, name, value)
    end
end

-- fn(name, value) runs whenever a setting changes; returns a function that removes the hook
function Library:OnSetting(fn)
    table.insert(Library._hooks, fn)
    return function()
        local i = table.find(Library._hooks, fn)
        if i then
            table.remove(Library._hooks, i)
        end
    end
end

-------------------------------------------------
-- THEME MANAGER (developer-facing)
-- Library:RegisterTheme("Name", {Accent = Color3..., Font = Enum.Font...})
-- Library:ApplyTheme("Name" or table)  - merges over the palette, repaints live, remembers the choice
-- Library:SaveTheme("Name")            - writes the current palette to flashware/themes/<Name>.json
-- Library:GetThemes()                  - {names...} (registered + saved files)
-- Library:GetTheme()                   - copy of the current palette
-- Tweaking flashware.Theme.<Key> directly also works before CreateWindow.
-------------------------------------------------
local THEME_DIR = NAME .. "/themes"
local RegisteredThemes = {}

local function ReadThemeFile(name)
    if not HAS_FS then
        return nil
    end
    local path = THEME_DIR .. "/" .. tostring(name) .. ".json"
    local ok, data = pcall(function()
        if isfile(path) then
            return HttpService:JSONDecode(readfile(path))
        end
        return nil
    end)
    if not ok or type(data) ~= "table" then
        return nil
    end
    local tbl = {}
    for k, v in data do
        tbl[k] = DecodeValue(v)
    end
    return tbl
end

local function MergeTheme(tbl)
    if type(tbl) ~= "table" then
        return false
    end
    for k, v in tbl do
        if Theme[k] ~= nil and (typeof(v) == "Color3" or typeof(v) == "EnumItem" or typeof(v) == "number") then
            Theme[k] = v
        end
    end
    BuildThemeRev()
    RepaintTheme()
    return true
end

function Library:RegisterTheme(name, tbl)
    RegisteredThemes[name] = tbl
end

function Library:ApplyTheme(src)
    local tbl = nil
    local name = nil
    if type(src) == "table" then
        tbl = src
    else
        name = tostring(src)
        tbl = RegisteredThemes[name] or ReadThemeFile(name)
    end
    if not MergeTheme(tbl) then
        return false
    end
    Library:SetSetting("Theme", name or "")
    return true
end

function Library:SaveTheme(name)
    if not HAS_FS then
        return false
    end
    local out = {}
    for k, v in Theme do
        out[k] = EncodeValue(v)
    end
    return pcall(function()
        if not isfolder(THEME_DIR) then
            makefolder(THEME_DIR)
        end
        writefile(THEME_DIR .. "/" .. tostring(name) .. ".json", HttpService:JSONEncode(out))
    end)
end

function Library:GetThemes()
    local names = {}
    for n in RegisteredThemes do
        table.insert(names, n)
    end
    pcall(function()
        if HAS_FS and isfolder(THEME_DIR) then
            for _, f in listfiles(THEME_DIR) do
                local n = tostring(f):match("([^/\\]+)%.json$")
                if n and not table.find(names, n) then
                    table.insert(names, n)
                end
            end
        end
    end)
    table.sort(names)
    return names
end

function Library:GetTheme()
    local copy = {}
    for k, v in Theme do
        copy[k] = v
    end
    return copy
end

-- restore the last applied theme before any UI is built
if Library.Settings.Theme ~= "" then
    pcall(function()
        local tbl = RegisteredThemes[Library.Settings.Theme] or ReadThemeFile(Library.Settings.Theme)
        if tbl then
            MergeTheme(tbl)
        end
    end)
end

local NotifyColors = {
    info = Theme.Accent,
    success = Color3.fromRGB(120, 224, 164),
    warning = Color3.fromRGB(255, 192, 96),
    error = Theme.Danger,
}
OnThemePaint(nil, function()
    NotifyColors.info = Theme.Accent
    NotifyColors.error = Theme.Danger
end)

local notifyGui, notifyHolder
local notifyOrder = 0
local notifyActive = {}
local NOTIFY_W, NOTIFY_OFF, NOTIFY_MAX = 300, 330, 5

local function GetNotifyHolder()
    if notifyGui and notifyGui.Parent then
        return notifyHolder
    end

    local parent = GetGuiParent()
    local old = parent:FindFirstChild(NAME .. "_notify")
    if old then
        old:Destroy()
    end

    notifyGui = NewScreenGui(NAME .. "_notify", 1000000, parent)
    notifyHolder = New("Frame", {
        AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -16, 1, -16),
        Size = UDim2.new(0, NOTIFY_W, 1, -32), BackgroundTransparency = 1, Parent = notifyGui,
    }, {
        New("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder,
            VerticalAlignment = Enum.VerticalAlignment.Bottom,
            Padding = UDim.new(0, 8),
        }),
    })
    return notifyHolder
end

local function DestroyNotify()
    if notifyGui then
        pcall(function()
            notifyGui:Destroy()
        end)
    end
    notifyGui, notifyHolder = nil, nil
    table.clear(notifyActive)
end

-- Library:Notify({Title, Content, Duration = 4, Type = "info" | "success" | "warning" | "error"})
function Library:Notify(cfg)
    if type(cfg) == "string" then
        cfg = {Content = cfg}
    end
    cfg = cfg or {}
    if Library.Settings.MuteNotifications and not cfg.Force then
        return {Dismiss = function() end}
    end

    local holder = GetNotifyHolder()
    local color = NotifyColors[cfg.Type or "info"] or Theme.Accent
    local duration = cfg.Duration or 4
    notifyOrder = notifyOrder + 1

    local wrapper = New("Frame", {
        Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1, LayoutOrder = notifyOrder, Parent = holder,
    })
    local cardStroke = Stroke()
    local card = New("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        Position = UDim2.fromOffset(NOTIFY_OFF, 0),
        BackgroundColor3 = Theme.Window, BorderSizePixel = 0, Parent = wrapper,
    }, { cardStroke })

    -- very thin pink outline inside the card, filled with a soft pink that drains downward
    local inner = New("Frame", {
        Position = UDim2.fromOffset(3, 3), Size = UDim2.new(1, -6, 1, -6),
        BackgroundTransparency = 1, ClipsDescendants = true, ZIndex = 1, Parent = card,
    }, {
        New("UIStroke", {Color = color, Thickness = 1, Transparency = 0.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border}),
    })
    local fill = New("Frame", {
        AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.fromScale(1, 1),
        BackgroundColor3 = color, BackgroundTransparency = 0.91, BorderSizePixel = 0, Parent = inner,
    })

    local body = New("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1, ZIndex = 2, Parent = card,
    }, {
        New("UIListLayout", {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3)}),
        New("UIPadding", {
            PaddingTop = UDim.new(0, 11), PaddingBottom = UDim.new(0, 12),
            PaddingLeft = UDim.new(0, 15), PaddingRight = UDim.new(0, 12),
        }),
    })
    New("TextLabel", {
        Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1, Text = cfg.Title or NAME,
        TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 14, LayoutOrder = 1,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = body,
    })
    if cfg.Content and cfg.Content ~= "" then
        New("TextLabel", {
            Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
            Text = cfg.Content, TextColor3 = Theme.Sub, Font = Theme.Font, TextSize = 12, LayoutOrder = 2,
            TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
            Parent = body,
        })
    end

    local dead = false
    local n: any = {}
    function n:Dismiss()
        if dead then
            return
        end
        dead = true
        local i = table.find(notifyActive, n)
        if i then
            table.remove(notifyActive, i)
        end
        Tween(card, {Position = UDim2.fromOffset(NOTIFY_OFF, 0)}, 0.4, Enum.EasingStyle.Quint, Enum.EasingDirection.In)
        task.delay(0.3, function()
            Tween(wrapper, {Size = UDim2.new(1, 0, 0, 0)}, 0.25, Enum.EasingStyle.Quint)
            task.delay(0.3, function()
                wrapper:Destroy()
            end)
        end)
    end

    card.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then
            n:Dismiss()
        end
    end)
    card.MouseEnter:Connect(function()
        Tween(cardStroke, {Color = color}, 0.15)
    end)
    card.MouseLeave:Connect(function()
        Tween(cardStroke, {Color = Theme.Border}, 0.15)
    end)

    table.insert(notifyActive, n)
    if #notifyActive > NOTIFY_MAX then
        notifyActive[1]:Dismiss()
    end

    task.spawn(function()
        local h = 0
        for _ = 1, 6 do
            task.wait()
            h = card.AbsoluteSize.Y
            if h > 0 then
                break
            end
        end
        if h <= 0 then
            h = 60
        end
        if dead then
            return
        end

        Tween(wrapper, {Size = UDim2.new(1, 0, 0, h)}, 0.3, Enum.EasingStyle.Quint)
        Tween(card, {Position = UDim2.fromOffset(0, 0)}, 0.5, Enum.EasingStyle.Quint)
        Tween(fill, {Size = UDim2.fromScale(1, 0)}, duration, Enum.EasingStyle.Linear) -- drains toward the bottom
        task.delay(duration, function()
            n:Dismiss()
        end)
    end)

    return n
end

-------------------------------------------------
-- COLOR PICKER POPUP
-------------------------------------------------
local function ColorPopup(ctx, anchor, obj)
    ctx.ClosePopup()

    local W, SVH = 184, 110
    local h, s, v = obj.Value:ToHSV()
    local pconns = {}

    local pop = New("Frame", {
        Size = UDim2.fromOffset(W, 8 + SVH + 8 + 12 + 8 + 22 + 8), BackgroundColor3 = Theme.Window,
        BorderSizePixel = 0, ZIndex = 300, Active = true, Parent = ctx.Gui,
    }, { Stroke() })

    local sv = New("Frame", {
        Position = UDim2.fromOffset(8, 8), Size = UDim2.fromOffset(W - 16, SVH),
        BackgroundColor3 = Color3.fromHSV(h, 1, 1), BorderSizePixel = 0, ZIndex = 301, Parent = pop,
    })
    New("Frame", {
        Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 302, Parent = sv,
    }, {
        New("UIGradient", {Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1)})}),
    })
    New("Frame", {
        Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 303, Parent = sv,
    }, {
        New("UIGradient", {Rotation = 90, Transparency = NumberSequence.new({NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0)})}),
    })
    local cursor = New("Frame", {
        Size = UDim2.fromOffset(9, 9), AnchorPoint = Vector2.new(0.5, 0.5), BackgroundTransparency = 1, ZIndex = 305, Parent = sv,
    }, {
        New("UICorner", {CornerRadius = UDim.new(1, 0)}),
        New("UIStroke", {Color = Color3.new(1, 1, 1), Thickness = 1.5}),
    })

    local hue = New("Frame", {
        Position = UDim2.fromOffset(8, 8 + SVH + 8), Size = UDim2.fromOffset(W - 16, 12),
        BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 301, Parent = pop,
    }, {
        New("UIGradient", {
            Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
                ColorSequenceKeypoint.new(1 / 6, Color3.fromRGB(255, 255, 0)),
                ColorSequenceKeypoint.new(2 / 6, Color3.fromRGB(0, 255, 0)),
                ColorSequenceKeypoint.new(3 / 6, Color3.fromRGB(0, 255, 255)),
                ColorSequenceKeypoint.new(4 / 6, Color3.fromRGB(0, 0, 255)),
                ColorSequenceKeypoint.new(5 / 6, Color3.fromRGB(255, 0, 255)),
                ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 0, 0)),
            }),
        }),
    })
    local hueMark = New("Frame", {
        Size = UDim2.fromOffset(3, 16), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5),
        BackgroundColor3 = Color3.new(1, 1, 1), BorderSizePixel = 0, ZIndex = 305, Parent = hue,
    }, { New("UIStroke", {Color = Color3.new(0, 0, 0), Thickness = 1}) })

    local hex = New("TextBox", {
        Position = UDim2.fromOffset(8, 8 + SVH + 8 + 12 + 8), Size = UDim2.fromOffset(W - 16, 22),
        BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, Text = "", ClearTextOnFocus = false,
        TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 13, ZIndex = 301, Parent = pop,
    }, { Stroke() })

    local function Apply(fire)
        local c = Color3.fromHSV(h, s, v)
        obj.Value = c
        sv.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
        cursor.Position = UDim2.fromScale(s, 1 - v)
        hueMark.Position = UDim2.fromScale(h, 0.5)
        hex.Text = "#" .. c:ToHex()
        if obj._paint then
            obj._paint(c)
        end
        if fire and obj.Callback then
            SafeCall(obj.Callback, c)
        end
    end

    local dragMode = nil
    local function FromMouse()
        local m = ctx.Mouse()
        if dragMode == "sv" then
            s = math.clamp((m.X - sv.AbsolutePosition.X) / sv.AbsoluteSize.X, 0, 1)
            v = 1 - math.clamp((m.Y - sv.AbsolutePosition.Y) / sv.AbsoluteSize.Y, 0, 1)
        elseif dragMode == "hue" then
            h = math.clamp((m.X - hue.AbsolutePosition.X) / hue.AbsoluteSize.X, 0, 1)
        end
        if dragMode then
            Apply(true)
        end
    end
    sv.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragMode = "sv"
            FromMouse()
        end
    end)
    hue.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragMode = "hue"
            FromMouse()
        end
    end)
    table.insert(pconns, UIS.InputChanged:Connect(function(i)
        if dragMode and i.UserInputType == Enum.UserInputType.MouseMovement then
            FromMouse()
        end
    end))
    table.insert(pconns, UIS.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragMode = nil
        end
    end))
    hex.FocusLost:Connect(function()
        local ok, c = pcall(Color3.fromHex, hex.Text)
        if ok and c then
            h, s, v = c:ToHSV()
        end
        Apply(true)
    end)

    -- position under the anchor (flip above if it would leave the screen)
    local screen = ctx.Gui.AbsoluteSize
    local ap, as = anchor.AbsolutePosition, anchor.AbsoluteSize
    local x = math.clamp(ap.X + as.X - W, 4, math.max(4, screen.X - W - 4))
    local y = ap.Y + as.Y + 6
    if y + pop.Size.Y.Offset > screen.Y - 4 then
        y = ap.Y - pop.Size.Y.Offset - 6
    end
    ctx.PlaceAbs(pop, Vector2.new(x, math.max(4, y)))

    Apply(false)
    ctx.ShowPopup(pop, anchor, function()
        for _, c in pconns do
            c:Disconnect()
        end
        pop:Destroy()
    end)
end

-------------------------------------------------
-- ELEMENTS (toggle, button, slider, input, keybind, color picker, ...)
-------------------------------------------------

-- background cards behind naked elements (toggle / slider / keybind / color picker rows)
local CardRows = {}

local function RepaintCards()
    local alive = {}
    local off = Library.Settings.ElementCards == false
    for row in CardRows do
        if typeof(row) == "Instance" and row.Parent ~= nil then
            alive[row] = true
            row.BackgroundColor3 = Theme.ElementCard
            row.BackgroundTransparency = off and 1 or (Theme.ElementCardAlpha or 0.55)
        end
    end
    table.clear(CardRows)
    for row in alive do
        table.insert(CardRows, row)
    end
end
OnThemePaint(nil, RepaintCards)
Library:OnSetting(function(name)
    if name == "ElementCards" then
        RepaintCards()
    end
end)

local function AttachElements(target, container, ctx)
    local order = 0
    local function Next()
        order = order + 1
        return order
    end

    -------------------------------------------------
    -- DEPENDENCIES: info.Dependency hides an element until other element(s) are on.
    -- Accepts an element object, a flag/id string, or a mixed list of both.
    -- e.g. local t = section:AddToggle("aim", {...}); section:AddSlider("fov", {Dependency = t, ...})
    -------------------------------------------------
    local byId, pendingDeps = {}, {}

    local function ResolveDep(d)
        if type(d) ~= "string" then
            return d
        end
        return byId[d] or Library.Flags[d]
    end

    local function DepVisible(o)
        if not o then
            return true
        end
        local v = o.Value
        if v == nil and o.Key ~= nil then
            v = true -- keybind objects count as "on" while a key is assigned
        end
        if v == nil and o.CurrentValue ~= nil then
            v = o.CurrentValue
        end
        if type(v) == "table" then
            return next(v) ~= nil
        end
        return v == true
    end

    local function WatchDep(info, setVisible)
        local deps = info.Dependency
        if deps == nil then
            return
        end
        -- a single element object is a table too: detect it by its fields, otherwise
        -- its fields would be iterated as if they were a dependency list
        if type(deps) ~= "table" or deps.SetValue or deps.Value ~= nil or deps.Key ~= nil then
            deps = {deps}
        end
        local function Update()
            local vis = true
            for _, d in deps do
                local o = ResolveDep(d)
                if type(o) ~= "table" then
                    continue -- raw booleans / unknown values: ignore, never crash
                end
                if o and not DepVisible(o) then
                    vis = false
                    break
                end
            end
            setVisible(vis)
        end
        for _, d in deps do
            local o = ResolveDep(d)
            if o then
                o._DepFns = o._DepFns or {}
                table.insert(o._DepFns, Update)
            else
                -- not built yet: attach as soon as an element/flag with that id appears
                pendingDeps[d] = pendingDeps[d] or {}
                table.insert(pendingDeps[d], Update)
            end
        end
        Update()
    end

    local function NotifyDeps(obj)
        if obj._DepFns then
            for _, f in obj._DepFns do
                SafeCall(f)
            end
        end
    end

    local function RegisterId(id, obj)
        if id == nil then
            return obj
        end
        byId[id] = obj
        local pend = pendingDeps[id]
        if pend then
            pendingDeps[id] = nil
            for _, f in pend do
                obj._DepFns = obj._DepFns or {}
                table.insert(obj._DepFns, f)
                SafeCall(f)
            end
        end
        return obj
    end

    -- soft background card for a naked element row (editable: Settings.ElementCards + Theme.ElementCard)
    local function Card(row)
        if Library.Settings.ElementCards ~= false then
            row.BackgroundColor3 = Theme.ElementCard
            row.BackgroundTransparency = Theme.ElementCardAlpha or 0.55
            New("UICorner", {CornerRadius = UDim.new(0, 4), Parent = row})
            table.insert(CardRows, row)
        else
            row.BackgroundTransparency = 1
        end
        return row
    end

    function target:AddSection(text)
        local row = New("Frame", {Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1, LayoutOrder = Next(), Parent = container})
        New("TextLabel", {
            Position = UDim2.fromOffset(0, 1), Size = UDim2.new(1, 0, 0, 14), BackgroundTransparency = 1,
            Text = string.upper(text), TextColor3 = Theme.Accent, Font = Theme.Font, TextSize = 11,
            TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
        })
        New("Frame", {
            Position = UDim2.new(0, 0, 1, -1), Size = UDim2.new(1, 0, 0, 1),
            BackgroundColor3 = Theme.Border, BorderSizePixel = 0, Parent = row,
        })
    end

    function target:AddLabel(text)
        return New("TextLabel", {
            Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
            Text = text, TextColor3 = Theme.Sub, Font = Theme.Font, TextSize = 12, TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
            LayoutOrder = Next(), Parent = container,
        })
    end

    function target:AddToggle(id, info)
        info = info or {}
        local row = Card(New("TextButton", {
            Size = UDim2.new(1, 0, 0, 22), Text = "", AutoButtonColor = false,
            LayoutOrder = Next(), Parent = container,
        }))
        local boxStroke = Stroke()
        local box = New("Frame", {
            Position = UDim2.fromOffset(5, 5), Size = UDim2.fromOffset(12, 12),
            BackgroundColor3 = Theme.Window, BorderSizePixel = 0, Parent = row,
        }, { boxStroke })
        -- fill fades in/out instead of growing from a point
        local fill = New("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(8, 8),
            BackgroundColor3 = Theme.Accent, BackgroundTransparency = 1, BorderSizePixel = 0, Parent = box,
        })
        local label = New("TextLabel", {
            Position = UDim2.fromOffset(25, 0), Size = UDim2.new(1, -30, 1, 0), BackgroundTransparency = 1,
            Text = info.Text or id, TextColor3 = Theme.Dim, Font = Theme.Font, TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = row,
        })
        local obj: any = {Value = false, Callback = info.Callback}
        local hover = false
        local function Paint()
            local on = obj.Value
            Tween(fill, {
                BackgroundTransparency = on and 0.08 or 1,
                Size = on and UDim2.fromOffset(8, 8) or UDim2.fromOffset(4, 4),
            }, 0.16, Enum.EasingStyle.Quint)
            Tween(label, {TextColor3 = (on or hover) and Theme.Text or Theme.Dim}, 0.12)
            Tween(boxStroke, {Color = (on or hover) and Theme.Accent or Theme.Border}, 0.12)
        end
        function obj:SetValue(v, silent)
            v = v and true or false
            local changed = v ~= obj.Value
            obj.Value = v
            Paint()
            NotifyDeps(obj)
            if changed and not silent and obj.Callback then
                SafeCall(obj.Callback, v)
            end
        end
        row.MouseEnter:Connect(function()
            hover = true
            Paint()
        end)
        row.MouseLeave:Connect(function()
            hover = false
            Paint()
        end)
        row.Activated:Connect(function()
            obj:SetValue(not obj.Value)
        end)
        OnThemePaint(row, function()
            fill.BackgroundColor3 = Theme.Accent
            boxStroke.Color = (obj.Value or hover) and Theme.Accent or Theme.Border
            label.TextColor3 = (obj.Value or hover) and Theme.Text or Theme.Dim
        end)
        WatchDep(info, function(v)
            row.Visible = v
        end)
        if info.Default then
            obj:SetValue(true, true)
        end
        return RegisterId(id, obj)
    end

    function target:AddButton(text, callback)
        local stroke = Stroke()
        local btn = New("TextButton", {
            Size = UDim2.new(1, 0, 0, 24), BackgroundColor3 = Theme.Window, BorderSizePixel = 0,
            Text = text, TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 13,
            AutoButtonColor = false, LayoutOrder = Next(), Parent = container,
        }, { stroke })
        btn.MouseEnter:Connect(function()
            Tween(stroke, {Color = Theme.Accent}, 0.12)
            Tween(btn, {BackgroundColor3 = Theme.Panel}, 0.12)
        end)
        btn.MouseLeave:Connect(function()
            Tween(stroke, {Color = Theme.Border}, 0.12)
            Tween(btn, {BackgroundColor3 = Theme.Window}, 0.12)
        end)
        btn.MouseButton1Down:Connect(function()
            Tween(btn, {BackgroundColor3 = Theme.Border}, 0.06)
        end)
        btn.MouseButton1Up:Connect(function()
            Tween(btn, {BackgroundColor3 = Theme.Panel}, 0.12)
        end)
        btn.Activated:Connect(function()
            if callback then
                SafeCall(callback)
            end
        end)
        return btn
    end

    function target:AddSlider(id, info)
        info = info or {}
        local min, max = info.Min or 0, info.Max or 100
        local rounding = info.Rounding or 0
        local step = info.Increment or 10 ^ -rounding
        local row = Card(New("Frame", {Size = UDim2.new(1, 0, 0, 38), LayoutOrder = Next(), Parent = container}))
        New("TextLabel", {
            Position = UDim2.fromOffset(5, 2), Size = UDim2.new(0.65, 0, 0, 14), BackgroundTransparency = 1,
            Text = info.Text or id, TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
        })
        local valueLabel = New("TextLabel", {
            AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -5, 0, 2), Size = UDim2.new(0.35, 0, 0, 14),
            BackgroundTransparency = 1, Text = "", TextColor3 = Theme.Accent, Font = Theme.Font, TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Right, Parent = row,
        })
        -- the track expands a little on hover so the handle is easy to grab
        local trackStroke = Stroke()
        local track = New("Frame", {
            Position = UDim2.fromOffset(5, 24), Size = UDim2.new(1, -10, 0, 8),
            BackgroundColor3 = Theme.Window, BorderSizePixel = 0, Parent = row,
        }, { trackStroke, New("UICorner", {CornerRadius = UDim.new(0, 4)}) })
        -- the fill is one seamless bar: same corner radius as the track, so track + fill
        -- read as a single element that is resized by the value
        local fill = New("Frame", {
            Size = UDim2.fromScale(0, 1), BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, Parent = track,
        }, { New("UICorner", {CornerRadius = UDim.new(0, 4)}) })
        local hit = New("TextButton", {
            Position = UDim2.fromOffset(0, 16), Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1,
            Text = "", AutoButtonColor = false, Parent = row,
        })

        local obj: any = {Value = min, Callback = info.Callback}
        local expanded, dragging, hovering = false, false, false

        local function Paint()
            local frac = (obj.Value - min) / (max - min)
            if dragging then
                -- while dragging: no tween at all, the fill follows the cursor 1:1
                fill.Size = UDim2.fromScale(frac, 1)
            else
                -- fast smooth slide when the value is set programmatically
                Tween(fill, {Size = UDim2.fromScale(frac, 1)}, 0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            end
            Tween(fill, {BackgroundColor3 = (expanded or dragging) and Theme.AccentBright or Theme.Accent}, 0.12)
            Tween(trackStroke, {Color = (expanded or dragging) and Theme.Accent or Theme.Border}, 0.12)
        end

        local function SetExpanded(v)
            if expanded == v then
                return
            end
            expanded = v
            Tween(track, {
                Position = UDim2.fromOffset(5, v and 22 or 24),
                Size = UDim2.new(1, -10, 0, v and 12 or 8),
            }, 0.15, Enum.EasingStyle.Quint)
            Paint()
        end

        -- sliders repaint through this hook: the fill/stroke colors depend on the
        -- hover state, so plain palette binding alone is not enough on theme change
        OnThemePaint(row, function()
            fill.BackgroundColor3 = (expanded or dragging) and Theme.AccentBright or Theme.Accent
            trackStroke.Color = (expanded or dragging) and Theme.Accent or Theme.Border
            track.BackgroundColor3 = Theme.Window
            valueLabel.TextColor3 = Theme.Accent
        end)

        function obj:SetValue(v, silent)
            v = math.clamp(math.floor(v / step + 0.5) * step, min, max)
            local changed = v ~= obj.Value
            obj.Value = v
            valueLabel.Text = string.format("%." .. rounding .. "f", v) .. (info.Suffix or "")
            Paint()
            NotifyDeps(obj)
            if changed and not silent and obj.Callback then
                SafeCall(obj.Callback, v)
            end
        end

        local function FromMouse()
            local rel = (ctx.Mouse().X - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1)
            obj:SetValue(min + (max - min) * math.clamp(rel, 0, 1))
        end
        hit.MouseEnter:Connect(function()
            hovering = true
            SetExpanded(true)
        end)
        hit.MouseLeave:Connect(function()
            hovering = false
            if not dragging then
                SetExpanded(false)
            end
        end)
        hit.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton1 then
                dragging = true
                SetExpanded(true)
                FromMouse()
            end
        end)
        ctx.Bind(UIS.InputChanged, function(i)
            if dragging and i.UserInputType == Enum.UserInputType.MouseMovement then
                FromMouse()
            end
        end)
        ctx.Bind(UIS.InputEnded, function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton1 then
                if dragging then
                    dragging = false
                    Paint()
                end
                -- releasing outside the row (MouseLeave already fired) must still collapse
                if not hovering then
                    SetExpanded(false)
                end
            end
        end)
        WatchDep(info, function(v)
            row.Visible = v
        end)

        obj:SetValue(info.Default or min, true)
        return RegisterId(id, obj)
    end

    function target:AddInput(id, info)
        info = info or {}
        local h = info.Text and 40 or 22
        local row = New("Frame", {Size = UDim2.new(1, 0, 0, h), BackgroundTransparency = 1, LayoutOrder = Next(), Parent = container})
        if info.Text then
            New("TextLabel", {
                Size = UDim2.new(1, 0, 0, 14), BackgroundTransparency = 1, Text = info.Text, TextColor3 = Theme.Text,
                Font = Theme.Font, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
            })
        end
        local stroke = Stroke()
        local box = New("TextBox", {
            Position = UDim2.fromOffset(0, h - 22), Size = UDim2.new(1, 0, 0, 22),
            BackgroundColor3 = Theme.Window, BorderSizePixel = 0, Text = info.Default or "",
            PlaceholderText = info.Placeholder or "", PlaceholderColor3 = Theme.Dim, TextColor3 = Theme.Text,
            Font = Theme.Font, TextSize = 13, ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
        }, { stroke, New("UIPadding", {PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6)}) })

        local obj: any = {Value = box.Text, Callback = info.Callback, Box = box}
        function obj:SetValue(text)
            box.Text = text
            obj.Value = text
            NotifyDeps(obj)
        end
        box:GetPropertyChangedSignal("Text"):Connect(function()
            obj.Value = box.Text
        end)
        box.Focused:Connect(function()
            Tween(stroke, {Color = Theme.Accent}, 0.12)
        end)
        box.FocusLost:Connect(function(enter)
            Tween(stroke, {Color = Theme.Border}, 0.12)
            NotifyDeps(obj)
            if obj.Callback then
                SafeCall(obj.Callback, box.Text)
            end
        end)
        WatchDep(info, function(v)
            row.Visible = v
        end)
        return RegisterId(id, obj)
    end

    function target:AddKeybind(id, info)
        info = info or {}
        local row = Card(New("Frame", {Size = UDim2.new(1, 0, 0, 24), LayoutOrder = Next(), Parent = container}))
        New("TextLabel", {
            Position = UDim2.fromOffset(5, 0), Size = UDim2.new(1, -99, 1, 0), BackgroundTransparency = 1,
            Text = info.Text or id, TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = row,
        })
        local stroke = Stroke()
        local btn = New("TextButton", {
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -4, 0.5, 0), Size = UDim2.fromOffset(88, 20),
            BackgroundColor3 = Theme.Window, BorderSizePixel = 0, Text = "", Font = Theme.Font, TextSize = 12,
            AutoButtonColor = false, Parent = row,
        }, { stroke })

        local kb = ctx.RegisterKeybind({Id = id, Name = info.Text or id, Key = info.Default, Callback = info.Callback})
        local function Render()
            btn.Text = kb.Listening and "..." or KeyName(kb.Key)
            btn.TextColor3 = kb.Listening and Theme.Accent or Theme.Text
            stroke.Color = kb.Listening and Theme.Accent or Theme.Border
            NotifyDeps(kb)
        end
        kb:OnChanged(Render)
        Render()
        btn.Activated:Connect(function()
            ctx.Listen(kb)
        end)
        WatchDep(info, function(v)
            row.Visible = v
        end)
        return RegisterId(id, kb)
    end

    function target:AddColorPicker(id, info)
        info = info or {}
        local row = Card(New("Frame", {Size = UDim2.new(1, 0, 0, 24), LayoutOrder = Next(), Parent = container}))
        New("TextLabel", {
            Position = UDim2.fromOffset(5, 0), Size = UDim2.new(1, -55, 1, 0), BackgroundTransparency = 1,
            Text = info.Text or id, TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = row,
        })
        local stroke = Stroke()
        local swatch = New("TextButton", {
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -4, 0.5, 0), Size = UDim2.fromOffset(40, 16),
            BackgroundColor3 = info.Default or Color3.new(1, 1, 1), BorderSizePixel = 0, Text = "",
            AutoButtonColor = false, Parent = row,
        }, { stroke })

        local obj: any = {Value = info.Default or Color3.new(1, 1, 1), Callback = info.Callback}
        obj._paint = function(c)
            swatch.BackgroundColor3 = c
        end
        function obj:SetValue(c, silent)
            obj.Value = c
            swatch.BackgroundColor3 = c
            NotifyDeps(obj)
            if not silent and obj.Callback then
                SafeCall(obj.Callback, c)
            end
        end
        swatch.MouseEnter:Connect(function()
            Tween(stroke, {Color = Theme.Accent}, 0.12)
        end)
        swatch.MouseLeave:Connect(function()
            Tween(stroke, {Color = Theme.Border}, 0.12)
        end)
        swatch.Activated:Connect(function()
            if ctx.JustClosed(swatch) then
                return
            end
            if ctx.Popup and ctx.Popup.Anchor == swatch then
                ctx.ClosePopup()
            else
                ColorPopup(ctx, swatch, obj)
            end
        end)
        WatchDep(info, function(v)
            row.Visible = v
        end)
        return RegisterId(id, obj)
    end

    function target:AddParagraph(titleText, content)
        local frame = New("Frame", {
            Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
            LayoutOrder = Next(), Parent = container,
        }, { New("UIListLayout", {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2)}) })
        New("TextLabel", {
            Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1, Text = titleText or "", TextColor3 = Theme.Text,
            Font = Theme.Font, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 1, Parent = frame,
        })
        New("TextLabel", {
            Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
            Text = content or "", TextColor3 = Theme.Sub, Font = Theme.Font, TextSize = 12, TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, LayoutOrder = 2, Parent = frame,
        })
        return frame
    end

    function target:AddDivider()
        return New("Frame", {
            Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = Theme.Border, BorderSizePixel = 0,
            LayoutOrder = Next(), Parent = container,
        })
    end

    -- AddDropdown(id, {Text, Values = {...}, Default = value or index, Multi = false, Placeholder, Callback})
    -- single: Value is the picked value | multi: Value is a table {[value] = true}
    function target:AddDropdown(id, info)
        info = info or {}
        local values = info.Values or {}
        local multi = info.Multi == true
        local h = info.Text and 40 or 22
        local row = New("Frame", {Size = UDim2.new(1, 0, 0, h), BackgroundTransparency = 1, LayoutOrder = Next(), Parent = container})
        if info.Text then
            New("TextLabel", {
                Size = UDim2.new(1, 0, 0, 14), BackgroundTransparency = 1, Text = info.Text, TextColor3 = Theme.Text,
                Font = Theme.Font, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
            })
        end

        local stroke = Stroke()
        local box = New("TextButton", {
            Position = UDim2.fromOffset(0, h - 22), Size = UDim2.new(1, 0, 0, 22), BackgroundColor3 = Theme.Window,
            BorderSizePixel = 0, Text = "", AutoButtonColor = false, Parent = row,
        }, { stroke })
        local valueLabel = New("TextLabel", {
            Position = UDim2.fromOffset(6, 0), Size = UDim2.new(1, -28, 1, 0), BackgroundTransparency = 1, Text = "",
            TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd, Parent = box,
        })
        local chev = New("Frame", {
            AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -8, 0.5, 0), Size = UDim2.fromOffset(10, 6),
            BackgroundTransparency = 1, Parent = box,
        })
        New("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.25, 0.5), Size = UDim2.fromOffset(6, 2),
            Rotation = 45, BackgroundColor3 = Theme.Dim, BorderSizePixel = 0, Parent = chev,
        })
        New("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.75, 0.5), Size = UDim2.fromOffset(6, 2),
            Rotation = -45, BackgroundColor3 = Theme.Dim, BorderSizePixel = 0, Parent = chev,
        })

        local obj: any = {Value = multi and {} or nil, Values = values, Callback = info.Callback}
        local isOpen, hover = false, false

        local function Display()
            local has = false
            local text
            if multi then
                local picked = {}
                for _, v in values do
                    if obj.Value[v] then
                        table.insert(picked, tostring(v))
                    end
                end
                has = #picked > 0
                text = has and table.concat(picked, ", ") or (info.Placeholder or "None")
            else
                has = obj.Value ~= nil
                text = has and tostring(obj.Value) or (info.Placeholder or "None")
            end
            valueLabel.Text = text
            valueLabel.TextColor3 = has and Theme.Text or Theme.Dim
        end

        function obj:SetValue(v, silent)
            if multi then
                local set = {}
                if type(v) == "table" then
                    for k, val in v do
                        if type(k) == "number" then
                            set[val] = true
                        elseif val then
                            set[k] = true
                        end
                    end
                end
                obj.Value = set
            else
                obj.Value = v
            end
            Display()
            NotifyDeps(obj)
            if not silent and obj.Callback then
                SafeCall(obj.Callback, obj.Value)
            end
        end

        function obj:SetValues(list)
            values = list
            obj.Values = list
            if multi then
                for k in obj.Value do
                    if not table.find(list, k) then
                        obj.Value[k] = nil
                    end
                end
            elseif obj.Value ~= nil and not table.find(list, obj.Value) then
                obj.Value = nil
            end
            Display()
            if ctx.Popup and ctx.Popup.Anchor == box then
                ctx.ClosePopup()
            end
        end

        local function SetOpen(open)
            isOpen = open
            Tween(chev, {Rotation = open and 180 or 0}, 0.18, Enum.EasingStyle.Quint)
            Tween(stroke, {Color = (open or hover) and Theme.Accent or Theme.Border}, 0.12)
        end

        local function Open()
            ctx.ClosePopup()
            local ROW = 22
            local popH = math.min(#values * ROW + 4, 6 * ROW + 4)
            local pop = New("Frame", {
                Size = UDim2.fromOffset(box.AbsoluteSize.X, popH), BackgroundColor3 = Theme.Window,
                BorderSizePixel = 0, ZIndex = 300, Active = true, Parent = ctx.Gui,
            }, { Stroke() })
            local list = New("ScrollingFrame", {
                Position = UDim2.fromOffset(0, 2), Size = UDim2.new(1, 0, 1, -4), BackgroundTransparency = 1,
                BorderSizePixel = 0, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
                ZIndex = 301, Parent = pop,
            }, { New("UIListLayout", {SortOrder = Enum.SortOrder.LayoutOrder}) })
            NiceScroll(list, pop, ctx)

            local paints = {}
            for i, v in values do
                local opt = New("TextButton", {
                    Size = UDim2.new(1, 0, 0, ROW), BackgroundColor3 = Theme.Accent, BackgroundTransparency = 1,
                    BorderSizePixel = 0, Text = "", AutoButtonColor = false, LayoutOrder = i, ZIndex = 302, Parent = list,
                })
                local mark = New("Frame", {
                    Size = UDim2.new(0, 2, 1, 0), BackgroundColor3 = Theme.Accent, BackgroundTransparency = 1,
                    BorderSizePixel = 0, ZIndex = 303, Parent = opt,
                })
                local txt = New("TextLabel", {
                    Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -16, 1, 0), BackgroundTransparency = 1,
                    Text = tostring(v), TextColor3 = Theme.Dim, Font = Theme.Font, TextSize = 13,
                    TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
                    ZIndex = 303, Parent = opt,
                })
                local optHover = false
                local function Paint()
                    local picked
                    if multi then
                        picked = obj.Value[v] == true
                    else
                        picked = obj.Value == v
                    end
                    Tween(txt, {TextColor3 = picked and Theme.Accent or (optHover and Theme.Text or Theme.Dim)}, 0.1)
                    Tween(mark, {BackgroundTransparency = picked and 0 or 1}, 0.1)
                    Tween(opt, {BackgroundTransparency = picked and 0.9 or (optHover and 0.95 or 1)}, 0.1)
                end
                table.insert(paints, Paint)
                Paint()
                opt.MouseEnter:Connect(function()
                    optHover = true
                    Paint()
                end)
                opt.MouseLeave:Connect(function()
                    optHover = false
                    Paint()
                end)
                opt.Activated:Connect(function()
                    if multi then
                        local set = {}
                        for k, on in obj.Value do
                            set[k] = on
                        end
                        set[v] = not set[v] or nil
                        obj:SetValue(set)
                        for _, p in paints do
                            p()
                        end
                    else
                        obj:SetValue(v)
                        ctx.ClosePopup()
                    end
                end)
            end

            -- under the box (flips above when there is no room)
            local screen = ctx.Gui.AbsoluteSize
            local ap, as = box.AbsolutePosition, box.AbsoluteSize
            local y = ap.Y + as.Y + 2
            if y + popH > screen.Y - 4 then
                y = ap.Y - popH - 2
            end
            ctx.PlaceAbs(pop, Vector2.new(ap.X, y))
            ctx.ShowPopup(pop, box, function()
                pop:Destroy()
                SetOpen(false)
            end)
            SetOpen(true)
        end

        box.MouseEnter:Connect(function()
            hover = true
            Tween(stroke, {Color = Theme.Accent}, 0.12)
        end)
        box.MouseLeave:Connect(function()
            hover = false
            Tween(stroke, {Color = isOpen and Theme.Accent or Theme.Border}, 0.12)
        end)
        box.Activated:Connect(function()
            if ctx.JustClosed(box) then
                return
            end
            if ctx.Popup and ctx.Popup.Anchor == box then
                ctx.ClosePopup()
                return
            end
            if #values > 0 then
                Open()
            end
        end)

        local default = info.Default
        if not multi and type(default) == "number" then
            default = values[default]
        end
        WatchDep(info, function(v)
            row.Visible = v
        end)
        obj:SetValue(default, true)
        return RegisterId(id, obj)
    end

    return target
end

-- Section box: thin outline, title sitting on the border
local function CreateGroupbox(column, titleText, ctx)
    local box = New("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, Parent = column,
    }, { Stroke() })
    local holder = New("Frame", {
        Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1, Parent = box,
    }, {
        New("UIListLayout", {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6)}),
        New("UIPadding", {
            PaddingTop = UDim.new(0, 14), PaddingBottom = UDim.new(0, 10),
            PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8),
        }),
    })
    New("TextLabel", {
        AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 14),
        Position = UDim2.fromOffset(8, -7), BackgroundColor3 = Theme.Panel, BorderSizePixel = 0,
        Text = titleText, TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 14, Parent = box,
    }, { New("UIPadding", {PaddingLeft = UDim.new(0, 3), PaddingRight = UDim.new(0, 3)}) })
    return AttachElements({Container = holder}, holder, ctx)
end

-------------------------------------------------
-- BUILT-IN TOOLS
-------------------------------------------------

-- Players list
local function BuildPlayers(Window, ctx)
    local lp = Players.LocalPlayer

    Window:AddTool({
        Id = "players", Name = "Players", Icon = {"social", "people"}, Letter = "P",
        Size = UDim2.fromOffset(390, 440), NoScroll = true,
        Build = function(tw)
            local body = tw.Body

            local searchStroke = Stroke()
            local search = New("TextBox", {
                Position = UDim2.fromOffset(2, 2), Size = UDim2.new(1, -4, 0, 24), BackgroundColor3 = Theme.Window,
                BorderSizePixel = 0, Text = "", PlaceholderText = "Search players...", PlaceholderColor3 = Theme.Dim,
                TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 13, ClearTextOnFocus = false,
                TextXAlignment = Enum.TextXAlignment.Left, Parent = body,
            }, { searchStroke, New("UIPadding", {PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8)}) })
            search.Focused:Connect(function()
                Tween(searchStroke, {Color = Theme.Accent}, 0.12)
            end)
            search.FocusLost:Connect(function()
                Tween(searchStroke, {Color = Theme.Border}, 0.12)
            end)

            local list = New("ScrollingFrame", {
                Position = UDim2.fromOffset(0, 34), Size = UDim2.new(1, 0, 1, -34), BackgroundTransparency = 1,
                BorderSizePixel = 0, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
                Parent = body,
            }, {
                New("UIListLayout", {SortOrder = Enum.SortOrder.Name, Padding = UDim.new(0, 6)}),
                New("UIPadding", {PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 2)}),
            })
            NiceScroll(list, body, ctx, {Veil = true, VeilColor = Theme.Window})

            local rows = {}
            local function UpdateTitle()
                local n = 0
                for _ in rows do
                    n = n + 1
                end
                tw.SetTitle("Players (" .. n .. ")")
            end

            local function Filter()
                local q = search.Text:lower()
                for _, r in rows do
                    r.Frame.Visible = q == "" or r.Search:find(q, 1, true) ~= nil
                end
            end

            local function Add(plr)
                if rows[plr] then
                    return
                end
                local id = plr.UserId
                local profileUrl = "https://www.roblox.com/users/" .. id .. "/profile"

                local row = New("Frame", {
                    Name = plr.DisplayName:lower() .. id, Size = UDim2.new(1, 0, 0, 72),
                    BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, Parent = list,
                }, { Stroke() })

                local avStroke = Stroke()
                local avatar = New("ImageButton", {
                    Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(52, 52), BackgroundColor3 = Theme.Window,
                    BorderSizePixel = 0, AutoButtonColor = false, Image = "", Parent = row,
                }, { avStroke })
                avatar.MouseEnter:Connect(function()
                    Tween(avStroke, {Color = Theme.Accent}, 0.12)
                end)
                avatar.MouseLeave:Connect(function()
                    Tween(avStroke, {Color = Theme.Border}, 0.12)
                end)
                avatar.Activated:Connect(function()
                    if plr == lp and Library.Settings.PrivateMode then
                        return
                    end
                    local ok = pcall(function()
                        GuiService:InspectPlayerFromUserId(id)
                    end)
                    if not ok then
                        Library:Notify({Title = "Avatar viewer", Content = "Couldn't open the avatar viewer for " .. plr.DisplayName .. ".", Type = "error"})
                    end
                end)

                task.spawn(function()
                    local ok, img = pcall(Players.GetUserThumbnailAsync, Players, id,
                        Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
                    if ok and avatar.Parent then
                        avatar.Image = img
                    end
                end)

                local function Line(y, h, text, color, size)
                    return New("TextLabel", {
                        Position = UDim2.fromOffset(72, y), Size = UDim2.new(1, -112, 0, h), BackgroundTransparency = 1,
                        Text = text, TextColor3 = color, Font = Theme.Font, TextSize = size,
                        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = row,
                    })
                end
                local nameLine = Line(8, 16, plr.DisplayName, Theme.Text, 14)
                local userLine = Line(25, 14, "@" .. plr.Name, Theme.Sub, 12)
                local idLine = Line(39, 14, "ID  " .. id, Theme.Dim, 11)

                local link = New("TextButton", {
                    Position = UDim2.fromOffset(72, 54), Size = UDim2.new(1, -82, 0, 14), BackgroundTransparency = 1,
                    RichText = true, Text = "<u>roblox.com/users/" .. id .. "/profile</u>", TextColor3 = Theme.Accent,
                    Font = Theme.Font, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
                    TextTruncate = Enum.TextTruncate.AtEnd, AutoButtonColor = false, Parent = row,
                })
                link.MouseEnter:Connect(function()
                    Tween(link, {TextColor3 = Theme.AccentBright}, 0.1)
                end)
                link.MouseLeave:Connect(function()
                    Tween(link, {TextColor3 = Theme.Accent}, 0.1)
                end)
                link.Activated:Connect(function()
                    if plr == lp and Library.Settings.PrivateMode then
                        return
                    end
                    if CopyText(profileUrl) then
                        Library:Notify({Title = "Link copied", Content = profileUrl, Duration = 3, Type = "success"})
                    else
                        Library:Notify({Title = "Profile link", Content = profileUrl, Duration = 6})
                    end
                end)

                if plr == lp then
                    New("TextLabel", {
                        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 8), Size = UDim2.fromOffset(30, 14),
                        BackgroundTransparency = 1, Text = "YOU", TextColor3 = Theme.Accent, Font = Theme.Font,
                        TextSize = 11, TextXAlignment = Enum.TextXAlignment.Right, Parent = row,
                    })
                end

                -- Private Mode: template avatar, hidden ID / @username / profile link on
                -- your own row (display name stays unless Full Privacy is on)
                local unhook = nil
                if plr == lp then
                    local sil = MakeSilhouette(avatar)
                    local function ApplyPrivate()
                        local on = Library.Settings.PrivateMode
                        local full = on and Library.Settings.FullPrivacy
                        sil.Visible = on
                        avatar.ImageTransparency = on and 1 or 0
                        nameLine.Text = full and string.rep("*", math.max(#plr.DisplayName, 4)) or plr.DisplayName
                        userLine.Text = on and ("@" .. string.rep("*", math.max(#plr.Name, 4))) or ("@" .. plr.Name)
                        idLine.Text = on and "ID  ********" or ("ID  " .. id)
                        link.Text = on and "profile link hidden" or ("<u>roblox.com/users/" .. id .. "/profile</u>")
                    end
                    unhook = Library:OnSetting(function(name)
                        if name == "PrivateMode" or name == "FullPrivacy" then
                            ApplyPrivate()
                        end
                    end)
                    ApplyPrivate()
                end

                rows[plr] = {Frame = row, Unhook = unhook, Search = (plr.DisplayName .. " " .. plr.Name .. " " .. id):lower()}
                UpdateTitle()
                Filter()
            end

            local function Remove(plr)
                local r = rows[plr]
                if r then
                    if r.Unhook then
                        r.Unhook()
                    end
                    r.Frame:Destroy()
                    rows[plr] = nil
                    UpdateTitle()
                end
            end

            for _, p in Players:GetPlayers() do
                Add(p)
            end
            ctx.Bind(Players.PlayerAdded, Add)
            ctx.Bind(Players.PlayerRemoving, Remove)
            search:GetPropertyChangedSignal("Text"):Connect(Filter)
        end,
    })
end

-- Universal features
local function BuildUniversal(Window, ctx)
    local lp = Players.LocalPlayer

    Window:AddTool({
        Id = "universal", Name = "Universal Features", Icon = {"action", "build"}, Letter = "U",
        Size = UDim2.fromOffset(330, 540),
        Build = function(tw)
            ---------------- lighting ----------------
            local FEATURE_PROPS = {
                fb = {"Brightness", "ClockTime", "GlobalShadows", "OutdoorAmbient", "Ambient"},
                fog = {"FogEnd", "FogStart"},
                col = {"Ambient", "OutdoorAmbient"},
            }
            local active = {fb = false, fog = false, col = false}
            local backup, atmBackup
            local lightColor = Lighting.Ambient

            local function SetFeature(name, on)
                if on then
                    if not backup then
                        backup = {}
                        for _, list in FEATURE_PROPS do
                            for _, p in list do
                                backup[p] = Lighting[p]
                            end
                        end
                        local atm = Lighting:FindFirstChildOfClass("Atmosphere")
                        if atm then
                            atmBackup = {Density = atm.Density, Haze = atm.Haze}
                        end
                    end
                    active[name] = true
                else
                    active[name] = false
                    if backup then
                        for _, p in FEATURE_PROPS[name] do
                            local owned = false
                            for other, list in FEATURE_PROPS do
                                if other ~= name and active[other] and table.find(list, p) then
                                    owned = true
                                end
                            end
                            if not owned then
                                pcall(function()
                                    Lighting[p] = backup[p]
                                end)
                            end
                        end
                        if name == "fog" and atmBackup then
                            local atm = Lighting:FindFirstChildOfClass("Atmosphere")
                            if atm then
                                atm.Density = atmBackup.Density
                                atm.Haze = atmBackup.Haze
                            end
                        end
                        if not (active.fb or active.fog or active.col) then
                            backup, atmBackup = nil, nil
                        end
                    end
                end
            end

            ctx.Bind(RunService.RenderStepped, function()
                if active.fb then
                    Lighting.Brightness = 2
                    Lighting.ClockTime = 14
                    Lighting.GlobalShadows = false
                    Lighting.OutdoorAmbient = Color3.fromRGB(128, 128, 128)
                    Lighting.Ambient = Color3.fromRGB(128, 128, 128)
                end
                if active.col then
                    Lighting.Ambient = lightColor
                    Lighting.OutdoorAmbient = lightColor
                end
                if active.fog then
                    Lighting.FogEnd = 100000
                    Lighting.FogStart = 0
                    local atm = Lighting:FindFirstChildOfClass("Atmosphere")
                    if atm then
                        atm.Density = 0
                        atm.Haze = 0
                    end
                end
            end)

            ---------------- anti afk ----------------
            local afkConn
            local function SetAfk(on)
                if on and not afkConn then
                    afkConn = lp.Idled:Connect(function()
                        pcall(function()
                            local vu = game:GetService("VirtualUser")
                            vu:CaptureController()
                            vu:ClickButton2(Vector2.new())
                        end)
                    end)
                elseif not on and afkConn then
                    afkConn:Disconnect()
                    afkConn = nil
                end
            end

            ---------------- freecam ----------------
            local fc = {On = false, Yaw = 0, Pitch = 0, Pos = Vector3.zero, PrevType = nil}
            local speedSlider
            local ACTION = NAME .. "_freecam"

            local function FreecamStop()
                if not fc.On then
                    return
                end
                fc.On = false
                ctx.FreecamLook = false
                ContextActionService:UnbindAction(ACTION)
                UIS.MouseBehavior = Enum.MouseBehavior.Default
                local cam = workspace.CurrentCamera
                if cam then
                    cam.CameraType = fc.PrevType or Enum.CameraType.Custom
                end
            end

            local function FreecamStart()
                local cam = workspace.CurrentCamera
                if fc.On or not cam then
                    return
                end
                fc.PrevType = cam.CameraType
                fc.Pitch, fc.Yaw = cam.CFrame:ToOrientation()
                fc.Pos = cam.CFrame.Position
                cam.CameraType = Enum.CameraType.Scriptable
                ContextActionService:BindActionAtPriority(ACTION, function()
                    return Enum.ContextActionResult.Sink
                end, false, Enum.ContextActionPriority.High.Value,
                    Enum.KeyCode.W, Enum.KeyCode.A, Enum.KeyCode.S, Enum.KeyCode.D, Enum.KeyCode.Space,
                    Enum.KeyCode.LeftShift, Enum.KeyCode.Q, Enum.KeyCode.E, Enum.KeyCode.LeftControl)
                fc.On = true
            end

            ctx.Bind(RunService.RenderStepped, function(dt)
                if not fc.On then
                    return
                end
                local cam = workspace.CurrentCamera
                if not cam then
                    return
                end

                if UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
                    ctx.FreecamLook = true
                    UIS.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
                    local d = UIS:GetMouseDelta()
                    fc.Yaw = fc.Yaw - d.X * 0.004
                    fc.Pitch = math.clamp(fc.Pitch - d.Y * 0.004, -1.5, 1.5)
                else
                    ctx.FreecamLook = false
                    UIS.MouseBehavior = Enum.MouseBehavior.Default
                end

                local rot = CFrame.fromOrientation(fc.Pitch, fc.Yaw, 0)
                local dir = Vector3.zero
                if not UIS:GetFocusedTextBox() then
                    if UIS:IsKeyDown(Enum.KeyCode.W) then
                        dir += rot.LookVector
                    end
                    if UIS:IsKeyDown(Enum.KeyCode.S) then
                        dir -= rot.LookVector
                    end
                    if UIS:IsKeyDown(Enum.KeyCode.D) then
                        dir += rot.RightVector
                    end
                    if UIS:IsKeyDown(Enum.KeyCode.A) then
                        dir -= rot.RightVector
                    end
                    if UIS:IsKeyDown(Enum.KeyCode.Space) or UIS:IsKeyDown(Enum.KeyCode.E) then
                        dir += Vector3.yAxis
                    end
                    if UIS:IsKeyDown(Enum.KeyCode.LeftControl) or UIS:IsKeyDown(Enum.KeyCode.Q) then
                        dir -= Vector3.yAxis
                    end
                end
                if dir.Magnitude > 0 then
                    dir = dir.Unit
                end
                local speed = (speedSlider and speedSlider.Value or 60) * (UIS:IsKeyDown(Enum.KeyCode.LeftShift) and 3 or 1)
                fc.Pos = fc.Pos + dir * speed * dt
                cam.CFrame = CFrame.new(fc.Pos) * rot
            end)

            ---------------- UI (one outlined section per topic) ----------------
            local lighting = tw:AddGroupbox("Lighting")
            lighting:AddToggle("fog", {Text = "Remove Fog", Callback = function(v)
                SetFeature("fog", v)
            end})
            lighting:AddToggle("fullbright", {Text = "Fullbright", Callback = function(v)
                SetFeature("fb", v)
            end})
            lighting:AddToggle("customlight", {Text = "Custom Lighting Color", Callback = function(v)
                SetFeature("col", v)
            end})
            lighting:AddColorPicker("lightcolor", {Text = "Lighting Color", Default = Lighting.Ambient, Callback = function(c)
                lightColor = c
            end})

            local player = tw:AddGroupbox("Player")
            player:AddToggle("afk", {Text = "Anti AFK", Callback = SetAfk})

            local camera = tw:AddGroupbox("Camera")
            local fcToggle = camera:AddToggle("freecam", {Text = "Freecam", Callback = function(v)
                if v then
                    FreecamStart()
                else
                    FreecamStop()
                end
            end})
            camera:AddKeybind("freecam_key", {Text = "Freecam Keybind", Default = Enum.KeyCode.P, Callback = function()
                fcToggle:SetValue(not fcToggle.Value)
            end})
            speedSlider = camera:AddSlider("freecam_speed", {Text = "Freecam Speed", Min = 10, Max = 300, Default = 60, Suffix = " st/s"})

            local server = tw:AddGroupbox("Server")
            server:AddButton("Copy Job ID", function()
                if CopyText(game.JobId) then
                    Library:Notify({Title = "Job ID copied", Content = game.JobId, Duration = 3, Type = "success"})
                else
                    Library:Notify({Title = "Job ID", Content = game.JobId, Duration = 8})
                end
            end)
            local jobInput = server:AddInput("jobid", {Text = "Join by Job ID", Placeholder = "Paste a Job ID..."})
            server:AddButton("Join Job ID", function()
                local id = string.gsub(jobInput.Value or "", "%s+", "")
                if id == "" then
                    Library:Notify({Title = "Join Job ID", Content = "Paste a Job ID first.", Type = "warning"})
                    return
                end
                Library:Notify({Title = "Joining server", Content = id, Duration = 4})
                TeleportService:TeleportToPlaceInstance(game.PlaceId, id, lp)
            end)
            server:AddButton("Rejoin Current Server", function()
                Library:Notify({Title = "Rejoining", Content = "Teleporting back into this server...", Duration = 4})
                if game.JobId ~= "" then
                    TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, lp)
                else
                    TeleportService:Teleport(game.PlaceId, lp)
                end
            end)

            local menu = tw:AddGroupbox("Menu")
            menu:AddButton("Open Keybind List", function()
                Window:OpenTool("keybinds")
            end)
            menu:AddButton("Calibrate Cursor", function()
                Window:Calibrate()
            end)
            menu:AddButton("Reset Cursor Calibration", function()
                Window:ResetCalibration()
            end)

            ctx.OnDestroy(function()
                FreecamStop()
                SetAfk(false)
                for name in FEATURE_PROPS do
                    SetFeature(name, false)
                end
            end)
        end,
    })
end

-- Keybind list (separate small window)
local function BuildKeybinds(Window, ctx)
    Window:AddTool({
        Id = "keybinds", Name = "Keybind List", Icon = {"hardware", "keyboard"}, Letter = "K",
        Size = UDim2.fromOffset(310, 340),
        Build = function(tw)
            local gb = tw:AddGroupbox("Active Keybinds")
            gb:AddLabel("Click a key to change it. Esc cancels, Backspace clears.")

            local listFrame = New("Frame", {
                Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
                LayoutOrder = 100, Parent = gb.Container,
            }, { New("UIListLayout", {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 5)}) })

            local function Rebuild()
                for _, c in listFrame:GetChildren() do
                    if c:IsA("GuiObject") then
                        c:Destroy()
                    end
                end
                for i, kb in ctx.Keybinds do
                    local row = New("Frame", {
                        Size = UDim2.new(1, 0, 0, 26), BackgroundColor3 = Theme.Window, BorderSizePixel = 0,
                        LayoutOrder = i, Parent = listFrame,
                    }, { Stroke() })
                    New("TextLabel", {
                        Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -108, 1, 0), BackgroundTransparency = 1,
                        Text = kb.Name, TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 13,
                        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = row,
                    })
                    local stroke = Stroke()
                    stroke.Color = kb.Listening and Theme.Accent or Theme.Border
                    local btn = New("TextButton", {
                        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -4, 0.5, 0), Size = UDim2.fromOffset(88, 18),
                        BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, AutoButtonColor = false,
                        Text = kb.Listening and "..." or KeyName(kb.Key),
                        TextColor3 = kb.Listening and Theme.Accent or Theme.Text, Font = Theme.Font, TextSize = 12, Parent = row,
                    }, { stroke })
                    btn.Activated:Connect(function()
                        ctx.Listen(kb)
                    end)
                end
            end

            table.insert(ctx.KbListeners, Rebuild)
            Rebuild()
        end,
    })
end

-- Settings (built into the library)
local function BuildSettings(Window, ctx)
    Window:AddTool({
        Id = "settings", Name = "Settings", Icon = {"action", "settings"}, Letter = "S",
        Size = UDim2.fromOffset(300, 430),
        Build = function(tw)
            local gb = tw:AddGroupbox("General")
            local function Setting(key, text)
                gb:AddToggle("setting_" .. key, {
                    Text = text, Default = Library.Settings[key],
                    Callback = function(v)
                        Library:SetSetting(key, v)
                    end,
                })
            end
            Setting("MuteNotifications", "Mute Notifications")
            Setting("NoCursorGlow", "Disable Cursor Glow")
            Setting("PrivateMode", "Private Mode")
            Setting("FullPrivacy", "Full Privacy (Hide Display Name)")
            Setting("NoPopupShadow", "Disable Pop-Up Shadow")
            Setting("ElementCards", "Element Background Cards")
            gb:AddSlider("setting_dragsmooth", {
                Text = "Drag Smoothness", Min = 0, Max = 100, Default = Library.Settings.DragSmooth, Suffix = "%",
                Callback = function(v)
                    Library:SetSetting("DragSmooth", v)
                end,
            })
            gb:AddColorPicker("setting_loadingcolor", {
                Text = "Loading Color", Default = Library.Settings.LoadingColor,
                Callback = function(c)
                    Library:SetSetting("LoadingColor", c)
                end,
            })
            gb:AddLabel("Drag Smoothness: 0 = slow glide, 100 = almost instant. Loading Color is the gray shown while the UI first expands (applies next launch).")
            gb:AddLabel("Private Mode swaps your avatar for a template and hides your user ID and @username everywhere (your display name stays). Full Privacy also hides your display name.")
        end,
    })
end

-- Free draw + notes
local function BuildDraw(Window, ctx)
    Window:AddTool({
        Id = "draw", Name = "Free Draw", Icon = {"image", "brush"}, Letter = "D",
        Size = UDim2.fromOffset(540, 420), NoScroll = true,
        Build = function(tw)
            local body = tw.Body
            local BOARD_W, AREA_H = 376, 344
            local penColor = Theme.Accent
            local boardColor = Color3.fromRGB(16, 12, 15)

            local modeBtns = {}
            local SetMode
            local function ModeButton(name, x)
                local b = New("TextButton", {
                    Position = UDim2.fromOffset(x, 0), Size = UDim2.fromOffset(70, 22), BackgroundTransparency = 1,
                    Text = name, TextColor3 = Theme.Dim, Font = Theme.Font, TextSize = 13, AutoButtonColor = false, Parent = body,
                })
                local line = New("Frame", {
                    Position = UDim2.new(0, 0, 1, -2), Size = UDim2.new(1, 0, 0, 2),
                    BackgroundColor3 = Theme.Accent, BackgroundTransparency = 1, BorderSizePixel = 0, Parent = b,
                })
                b.Activated:Connect(function()
                    SetMode(name)
                end)
                modeBtns[name] = {Btn = b, Line = line}
            end
            ModeButton("Board", 0)
            ModeButton("Notes", 76)

            local board = New("Frame", {
                Position = UDim2.fromOffset(2, 30), Size = UDim2.fromOffset(BOARD_W - 2, AREA_H - 2),
                BackgroundColor3 = boardColor, BorderSizePixel = 0, ClipsDescendants = true, Parent = body,
            }, { Stroke() })

            local notes = New("TextBox", {
                Position = UDim2.fromOffset(2, 30), Size = UDim2.fromOffset(BOARD_W - 2, AREA_H - 2),
                BackgroundColor3 = Theme.Window, BorderSizePixel = 0, Text = "", ClearTextOnFocus = false,
                MultiLine = true, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Top, TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 14,
                PlaceholderText = "Write your notes here...", PlaceholderColor3 = Theme.Dim, Visible = false, Parent = body,
            }, { Stroke(), New("UIPadding", {
                PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8),
            }) })

            local NOTES_FILE = NAME .. "/notes.txt"
            pcall(function()
                if HAS_FS and isfile(NOTES_FILE) then
                    notes.Text = readfile(NOTES_FILE)
                end
            end)
            notes.FocusLost:Connect(function()
                pcall(function()
                    if HAS_FS then
                        writefile(NOTES_FILE, notes.Text)
                    end
                end)
            end)

            SetMode = function(m)
                board.Visible = m == "Board"
                notes.Visible = m == "Notes"
                for name, b in modeBtns do
                    local on = name == m
                    Tween(b.Btn, {TextColor3 = on and Theme.Text or Theme.Dim}, 0.12)
                    Tween(b.Line, {BackgroundTransparency = on and 0 or 1}, 0.12)
                end
            end
            SetMode("Board")

            -- settings column (uses the normal elements)
            local col = New("Frame", {
                Position = UDim2.fromOffset(BOARD_W + 8, 30), Size = UDim2.new(1, -(BOARD_W + 8), 0, AREA_H),
                BackgroundTransparency = 1, Parent = body,
            }, { New("UIListLayout", {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6)}) })
            local cEls = AttachElements({}, col, ctx)

            local strokes = {}
            local eraser = cEls:AddToggle("eraser", {Text = "Eraser"})
            cEls:AddColorPicker("pen", {Text = "Pen color", Default = penColor, Callback = function(c)
                penColor = c
            end})
            local thick = cEls:AddSlider("thick", {Text = "Thickness", Min = 1, Max = 24, Default = 3, Suffix = "px"})
            cEls:AddColorPicker("bg", {Text = "Board color", Default = boardColor, Callback = function(c)
                boardColor = c
                board.BackgroundColor3 = c
                for _, s in strokes do
                    if s.Eraser then
                        for _, f in s.Container:GetChildren() do
                            if f:IsA("Frame") then
                                f.BackgroundColor3 = c
                            end
                        end
                    end
                end
            end})
            cEls:AddButton("Undo", function()
                local s = table.remove(strokes)
                if s then
                    s.Container:Destroy()
                end
            end)
            cEls:AddButton("Clear Board", function()
                for _, s in strokes do
                    s.Container:Destroy()
                end
                table.clear(strokes)
            end)

            local function Segment(parent, p1, p2, color, size)
                local d = p2 - p1
                local mid = (p1 + p2) / 2
                New("Frame", {
                    AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(mid.X, mid.Y),
                    Size = UDim2.fromOffset(d.Magnitude + size, size), Rotation = math.deg(math.atan2(d.Y, d.X)),
                    BackgroundColor3 = color, BorderSizePixel = 0, Parent = parent,
                }, { New("UICorner", {CornerRadius = UDim.new(1, 0)}) })
            end

            local drawing, last, current = false, nil, nil
            board.InputBegan:Connect(function(i)
                if i.UserInputType == Enum.UserInputType.MouseButton1 then
                    local p = ctx.Mouse() - board.AbsolutePosition
                    local isEraser = eraser.Value
                    local color = isEraser and boardColor or penColor
                    local container = New("Frame", {Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = board})
                    table.insert(strokes, {Container = container, Eraser = isEraser})
                    current = {Container = container, Color = color, Size = thick.Value}
                    drawing, last = true, p
                    Segment(container, p, p, color, current.Size)
                end
            end)
            ctx.Bind(UIS.InputChanged, function(i)
                if drawing and i.UserInputType == Enum.UserInputType.MouseMovement then
                    local p = ctx.Mouse() - board.AbsolutePosition
                    if (p - last).Magnitude >= 2 then
                        Segment(current.Container, last, p, current.Color, current.Size)
                        last = p
                    end
                end
            end)
            ctx.Bind(UIS.InputEnded, function(i)
                if i.UserInputType == Enum.UserInputType.MouseButton1 then
                    drawing = false
                end
            end)
        end,
    })
end

-------------------------------------------------
-- KEY SYSTEM (optional gate shown before the window is built)
-- cfg.KeySystem = {
--     Enabled = true,                 -- false = skip the gate entirely
--     Title = "flashware",                 -- big title (text or image via TitleImage)
--     SubTitle = "access required",   -- small line under the title
--     Note = "Join the Discord...",   -- wrapped paragraph
--     Key = "1234-ABCD",              -- valid key (or Keys = {"a", "b"})
--     CheckKey = function(k) end,     -- optional custom check, return true if valid
--     Link = "https://get-key",       -- "Get Key" button (copies the link)
--     Links = {{Text = "Discord", Url = "https://..."}}, -- extra link buttons
--     SaveKey = true,                 -- show the "Save Key" checkbox (default true)
--     OnVerify = function(key) end,
-- }
-- Blocks CreateWindow until the key is verified; returns nil if closed.
-------------------------------------------------
local KEY_FILE = NAME .. "/key.txt"

local function KeySystemAccepts(ks, k)
    if ks.CheckKey then
        local ok, res = pcall(ks.CheckKey, k)
        return ok and res == true
    end
    if ks.Keys and type(ks.Keys) == "table" then
        return table.find(ks.Keys, k) ~= nil
    end
    return ks.Key ~= nil and k == ks.Key
end

local function RunKeySystem(ks)
    -- a previously saved key skips the gate
    local savedKey
    pcall(function()
        if HAS_FS and isfile(KEY_FILE) then
            savedKey = readfile(KEY_FILE)
        end
    end)
    if savedKey and savedKey ~= "" and KeySystemAccepts(ks, savedKey) then
        return true
    end

    local parent = GetGuiParent()
    local old = parent:FindFirstChild(NAME .. "_key")
    if old then
        old:Destroy()
    end
    local gui = NewScreenGui(NAME .. "_key", 1000002, parent)

    local dim = New("Frame", {
        Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 0.55, BorderSizePixel = 0, Active = true, Parent = gui,
    })

    local W = 400
    local holder = New("CanvasGroup", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(0.5, 0, 0.45, 0),
        Size = UDim2.fromOffset(W, 0), AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundColor3 = Theme.Window, BorderSizePixel = 0, Active = true, Parent = gui,
    }, { Stroke() })
    local kGlow = MakeGlow(holder)
    LayoutGlow(kGlow, 0, W, 240)

    -- state declared first so every closure below sees the real locals
    local checking = false -- stays true only after a successful check
    local saveKeyOn = true
    local basePos = holder.Position

    local pad = New("Frame", {
        Size = UDim2.fromScale(1, 0), AutomaticSize = Enum.AutomaticSize.Y,
        BackgroundTransparency = 1, Parent = holder,
    }, {
        New("UIListLayout", {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8)}),
        New("UIPadding", {
            PaddingTop = UDim.new(0, 16), PaddingBottom = UDim.new(0, 16),
            PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16),
        }),
    })

    -- header: icon + title, draggable
    local header = New("Frame", {
        Size = UDim2.new(1, 0, 0, 26), BackgroundTransparency = 1, LayoutOrder = 1, Parent = pad,
    }, {
        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
            SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8),
        }),
    })
    if ks.TitleImage then
        New("ImageLabel", {
            AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 20), BackgroundTransparency = 1,
            Image = ks.TitleImage, ScaleType = Enum.ScaleType.Fit, LayoutOrder = 1, Parent = header,
        })
    end
    New("TextLabel", {
        AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 22), BackgroundTransparency = 1,
        Text = ks.Title or NAME, TextColor3 = Theme.Text, TextSize = 18,
        FontFace = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.SemiBold),
        TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 2, Parent = header,
    })
    New("Frame", {
        Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = Theme.Border, BorderSizePixel = 0,
        LayoutOrder = 2, Parent = pad,
    })

    if ks.SubTitle and ks.SubTitle ~= "" then
        New("TextLabel", {
            Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1, Text = ks.SubTitle,
            TextColor3 = Theme.Sub, Font = Theme.Font, TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 3, Parent = pad,
        })
    end
    if ks.Note and ks.Note ~= "" then
        New("TextLabel", {
            Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1,
            Text = ks.Note, TextColor3 = Theme.Sub, Font = Theme.Font, TextSize = 12, TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
            LayoutOrder = 4, Parent = pad,
        })
    end

    -- key input
    local inputStroke = Stroke()
    local input = New("TextBox", {
        Size = UDim2.new(1, 0, 0, 30), BackgroundColor3 = Theme.Panel, BorderSizePixel = 0,
        Text = "", PlaceholderText = ks.Placeholder or "Enter your key here...",
        PlaceholderColor3 = Theme.Dim, TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 14,
        ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 5, Parent = pad,
    }, { inputStroke, New("UIPadding", {
        PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10),
    }) })
    input.Focused:Connect(function()
        Tween(inputStroke, {Color = Theme.Accent}, 0.12)
    end)

    -- status line
    local status = New("TextLabel", {
        Size = UDim2.new(1, 0, 0, 14), BackgroundTransparency = 1, Text = "",
        TextColor3 = Theme.Danger, Font = Theme.Font, TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 6, Parent = pad,
    })

    -- buttons: Check Key + Get Key
    local btnRow = New("Frame", {
        Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1, LayoutOrder = 7, Parent = pad,
    }, {
        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal, SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 8),
        }),
    })
    local function FlatButton(text, w, accent, order, cb)
        local st = Stroke()
        local b = New("TextButton", {
            Size = UDim2.fromOffset(w, 30), BackgroundColor3 = accent and Theme.Accent or Theme.Window,
            BorderSizePixel = 0, Text = text, TextColor3 = accent and Theme.Window or Theme.Text,
            Font = Theme.Font, TextSize = 13, AutoButtonColor = false, LayoutOrder = order, Parent = btnRow,
        }, { st })
        b.MouseEnter:Connect(function()
            Tween(b, {BackgroundColor3 = accent and Theme.AccentBright or Theme.Panel}, 0.12)
            Tween(st, {Color = accent and Theme.AccentBright or Theme.Accent}, 0.12)
        end)
        b.MouseLeave:Connect(function()
            Tween(b, {BackgroundColor3 = accent and Theme.Accent or Theme.Window}, 0.12)
            Tween(st, {Color = accent and Theme.Accent or Theme.Border}, 0.12)
        end)
        b.Activated:Connect(cb)
        return b
    end

    local function FadeOut(t)
        Tween(holder, {GroupTransparency = 1}, t or 0.3, Enum.EasingStyle.Quint)
        Tween(dim, {BackgroundTransparency = 1}, t or 0.3, Enum.EasingStyle.Quint)
        task.delay(t or 0.3, function()
            gui:Destroy()
        end)
    end

    local function Finish(ok, key)
        if checking then
            return
        end
        if ok then
            checking = true
            if ks.SaveKey ~= false and saveKeyOn then
                pcall(function()
                    if HAS_FS then
                        writefile(KEY_FILE, key)
                    end
                end)
            end
            SafeCall(ks.OnVerify, key)
            status.Text = "Key accepted."
            status.TextColor3 = Color3.fromRGB(120, 224, 164)
            FadeOut(0.3)
        else
            FadeOut(0.25)
        end
    end

    local function Shake()
        task.spawn(function()
            for i = 1, 4 do
                if not holder.Parent then
                    return
                end
                Tween(holder, {Position = basePos + UDim2.fromOffset(i % 2 == 0 and 9 or -9, 0)}, 0.05)
                task.wait(0.05)
            end
            if holder.Parent then
                Tween(holder, {Position = basePos}, 0.05)
            end
        end)
    end

    local function Attempt()
        local k = input.Text
        if k == "" then
            status.Text = "Enter a key first."
            status.TextColor3 = Theme.Sub
            Shake()
            return
        end
        if KeySystemAccepts(ks, k) then
            Finish(true, k)
        else
            status.Text = "Invalid key."
            status.TextColor3 = Theme.Danger
            Shake()
            Library:Notify({Title = "Key System", Content = "That key is not valid.", Type = "error", Duration = 3})
        end
    end

    input.FocusLost:Connect(function(enter)
        Tween(inputStroke, {Color = Theme.Border}, 0.12)
        if enter then
            Attempt()
        end
    end)

    FlatButton("Check Key", math.floor((W - 44) * 0.55), true, 1, Attempt)
    FlatButton(ks.Link and "Get Key" or "Close", math.ceil((W - 44) * 0.45), false, 2, function()
        if ks.Link then
            if CopyText(ks.Link) then
                Library:Notify({Title = "Link copied", Content = ks.Link, Duration = 3, Type = "success"})
            else
                Library:Notify({Title = "Get a key", Content = ks.Link, Duration = 8})
            end
        end
    end)

    -- extra link buttons
    if type(ks.Links) == "table" then
        for i, l in ks.Links do
            if type(l) == "table" and l.Url then
                local linkBtn = New("TextButton", {
                    AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 16),
                    BackgroundTransparency = 1, RichText = true,
                    Text = "<u>" .. tostring(l.Text or l.Url) .. "</u>",
                    TextColor3 = Theme.Accent, Font = Theme.Font, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Left,
                    LayoutOrder = 8 + i, Parent = pad,
                })
                linkBtn.MouseEnter:Connect(function()
                    Tween(linkBtn, {TextColor3 = Theme.AccentBright}, 0.1)
                end)
                linkBtn.MouseLeave:Connect(function()
                    Tween(linkBtn, {TextColor3 = Theme.Accent}, 0.1)
                end)
                linkBtn.Activated:Connect(function()
                    if CopyText(tostring(l.Url)) then
                        Library:Notify({Title = "Link copied", Content = tostring(l.Url), Duration = 3, Type = "success"})
                    else
                        Library:Notify({Title = tostring(l.Text or "Link"), Content = tostring(l.Url), Duration = 8})
                    end
                end)
            end
        end
    end

    -- save key checkbox
    if ks.SaveKey ~= false then
        local row = New("TextButton", {
            Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1, Text = "",
            AutoButtonColor = false, LayoutOrder = 30, Parent = pad,
        })
        local boxStroke = Stroke()
        local box = New("Frame", {
            AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 2, 0.5, 0), Size = UDim2.fromOffset(12, 12),
            BackgroundColor3 = Theme.Window, BorderSizePixel = 0, Parent = row,
        }, { boxStroke })
        local fill2 = New("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(8, 8),
            BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, Parent = box,
        })
        New("TextLabel", {
            Position = UDim2.fromOffset(22, 0), Size = UDim2.new(1, -22, 1, 0), BackgroundTransparency = 1,
            Text = "Save Key (skip this screen next time)", TextColor3 = Theme.Dim, Font = Theme.Font,
            TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, Parent = row,
        })
        local function PaintBox()
            Tween(fill2, {
                BackgroundTransparency = saveKeyOn and 0.08 or 1,
                Size = saveKeyOn and UDim2.fromOffset(8, 8) or UDim2.fromOffset(4, 4),
            }, 0.16, Enum.EasingStyle.Quint)
        end
        row.Activated:Connect(function()
            saveKeyOn = not saveKeyOn
            PaintBox()
        end)
        PaintBox()
    end

    -- close button (top-right)
    local xBtn = New("TextButton", {
        AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 8), Size = UDim2.fromOffset(22, 22),
        BackgroundTransparency = 1, Text = "X", TextColor3 = Theme.Dim, Font = Theme.Font,
        TextSize = 14, AutoButtonColor = false, Parent = holder,
    })
    xBtn.MouseEnter:Connect(function()
        Tween(xBtn, {TextColor3 = Theme.Danger}, 0.12)
    end)
    xBtn.MouseLeave:Connect(function()
        Tween(xBtn, {TextColor3 = Theme.Dim}, 0.12)
    end)
    xBtn.Activated:Connect(function()
        Finish(false)
    end)

    -- header drag (connections are freed with the gui)
    local kDrag = false
    header.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then
            kDrag = true
        end
    end)
    local kMoveConn = UIS.InputChanged:Connect(function(i)
        if kDrag and i.UserInputType == Enum.UserInputType.MouseMovement then
            holder.Position += UDim2.new(0, i.Delta.X, 0, i.Delta.Y)
        end
    end)
    local kEndConn = UIS.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then
            kDrag = false
        end
    end)
    gui.Destroying:Connect(function()
        kMoveConn:Disconnect()
        kEndConn:Disconnect()
    end)

    -- entry animation: fade in
    holder.GroupTransparency = 1
    Tween(holder, {GroupTransparency = 0}, 0.3, Enum.EasingStyle.Quint)

    -- blocks CreateWindow until verified (checking=true) or closed
    while gui.Parent do
        task.wait()
    end
    return checking
end

-------------------------------------------------
-- WINDOW
-------------------------------------------------
function Library:CreateWindow(cfg)
    cfg = cfg or {}

    -- key system gate: blocks until the key is verified (nil = closed / cancelled)
    if type(cfg.KeySystem) == "table" and cfg.KeySystem.Enabled ~= false then
        if not RunKeySystem(cfg.KeySystem) then
            return nil
        end
    end

    local parent = GetGuiParent()
    for _, n in {"SolsticeBar", "SolsticeWindow", "SolsticeLib", "SolsticeNotify", NAME, NAME .. "_cursor", NAME .. "_notify"} do
        local old = parent:FindFirstChild(n)
        if old then
            old:Destroy()
        end
    end

    -- above the notifications so the cursor is never hidden behind one
    local gui = NewScreenGui(NAME, 1000001, parent)

    local mainSize = cfg.Size or UDim2.fromOffset(760, 480)
    local MAIN_W, H = mainSize.X.Offset, mainSize.Y.Offset
    local OFFSET = TAB_W + GAP
    local DOCK_X = OFFSET + MAIN_W + GAP
    local ROOT_W = DOCK_X + DOCK_W
    local versionText = cfg.Version or "v2.3.0"

    local Window: any = {Gui = gui, Tabs = {}, Tools = {}, ToolById = {}}
    Library.CurrentWindow = Window
    local conns, hooks = {}, {}
    local wipeFiles = false

    -------------------------------------------------
    -- CONTEXT (shared by elements, tool windows, popups, keybinds)
    -------------------------------------------------
    local ctx: any = {Gui = gui, Keybinds = {}, KbListeners = {}, Popup = nil, Z = 20, LastClosed = nil, FreecamLook = false}

    function ctx.Bind(signal, fn)
        local c = signal:Connect(fn)
        table.insert(conns, c)
        return c
    end

    function ctx.OnDestroy(fn)
        table.insert(hooks, fn)
    end

    function ctx.NextZ()
        ctx.Z = ctx.Z + 1
        return ctx.Z
    end

    -- Mouse in the same space as AbsolutePosition. The offset is measured, not assumed:
    -- (a) compare the GUI's real size with the viewport, (b) where a probe at (0,0) reports itself,
    -- (c) an optional manual calibration (Universal Features > Menu) overrides both.
    local probe = New("Frame", {Size = UDim2.fromOffset(1, 1), BackgroundTransparency = 1, Parent = gui})
    NoInput(probe)
    ctx.ManualAdjust = nil
    local CURSOR_FILE = NAME .. "/cursor.json"
    pcall(function()
        if HAS_FS and isfile(CURSOR_FILE) then
            local d = HttpService:JSONDecode(readfile(CURSOR_FILE))
            if type(d) == "table" and tonumber(d.x) and tonumber(d.y) then
                ctx.ManualAdjust = Vector2.new(d.x, d.y)
            end
        end
    end)
    local cachedAdjust = nil
    ctx.Bind(gui:GetPropertyChangedSignal("AbsoluteSize"), function()
        cachedAdjust = nil
    end)
    if workspace.CurrentCamera then
        ctx.Bind(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"), function()
            cachedAdjust = nil
        end)
    end
    local function AutoAdjust()
        if not cachedAdjust then
            local cam = workspace.CurrentCamera
            local vs = cam and cam.ViewportSize or gui.AbsoluteSize
            local gs = gui.AbsoluteSize
            local origin = Vector2.new(math.max(0, vs.X - gs.X), math.max(0, vs.Y - gs.Y))
            cachedAdjust = probe.AbsolutePosition - origin
        end
        return cachedAdjust
    end
    function ctx.Mouse()
        return UIS:GetMouseLocation() + (ctx.ManualAdjust or AutoAdjust())
    end
    -- places a frame (child of the ScreenGui) at a point given in AbsolutePosition space
    function ctx.PlaceAbs(frame, v)
        local p = v - probe.AbsolutePosition
        frame.Position = UDim2.fromOffset(p.X, p.Y)
    end

    -- popups (color picker, dock picker). Clicking the anchor again closes them.
    function ctx.ClosePopup()
        local p = ctx.Popup
        if p then
            ctx.Popup = nil
            ctx.LastClosed = {Anchor = p.Anchor, Time = os.clock()}
            p.Close()
        end
    end

    function ctx.ShowPopup(frame, anchor, closeFn)
        ctx.Popup = {Frame = frame, Anchor = anchor, Close = closeFn}
    end

    function ctx.JustClosed(anchor)
        local l = ctx.LastClosed
        return l ~= nil and l.Anchor == anchor and os.clock() - l.Time < 0.45
    end

    ctx.Bind(UIS.InputBegan, function(i)
        local p = ctx.Popup
        if p and i.UserInputType == Enum.UserInputType.MouseButton1 then
            local m = ctx.Mouse()
            local function Inside(f, pad)
                local ap, as = f.AbsolutePosition, f.AbsoluteSize
                return m.X >= ap.X - pad and m.X <= ap.X + as.X + pad and m.Y >= ap.Y - pad and m.Y <= ap.Y + as.Y + pad
            end
            if not Inside(p.Frame, 0) and not (p.Anchor and Inside(p.Anchor, 6)) then
                ctx.ClosePopup()
            end
        end
    end)

    -- keybind registry (keybind elements + the keybind list)
    local listening = nil
    function ctx.NotifyKb()
        for _, f in ctx.KbListeners do
            SafeCall(f)
        end
    end

    -- keys can be Enum.KeyCode *or* Enum.UserInputType (MouseButton2/3)
    local function ResolveKey(key)
        if type(key) == "string" then
            local ok, k = pcall(function()
                return Enum.KeyCode[key]
            end)
            if ok and k then
                return k
            end
            local ok2, m = pcall(function()
                return Enum.UserInputType[key]
            end)
            return ok2 and m or nil
        end
        return key
    end

    function ctx.RegisterKeybind(info)
        local key = ResolveKey(info.Key)
        local kb: any = {Id = info.Id, Name = info.Name, Key = key, Callback = info.Callback, Listening = false, _l = {}}
        function kb:OnChanged(f)
            table.insert(self._l, f)
        end
        function kb:Refresh()
            for _, f in self._l do
                SafeCall(f)
            end
            ctx.NotifyKb()
        end
        function kb:SetKey(k)
            self.Key = k
            self:Refresh()
        end
        table.insert(ctx.Keybinds, kb)
        ctx.NotifyKb()
        return kb
    end

    function ctx.Listen(kb)
        if listening and listening ~= kb then
            listening.Listening = false
            listening:Refresh()
        end
        listening = kb
        kb.Listening = true
        kb:Refresh()
    end

    ctx.Bind(UIS.InputBegan, function(input, processed)
        if listening then
            local t = input.UserInputType
            if t == Enum.UserInputType.Keyboard then
                local kb = listening
                listening = nil
                kb.Listening = false
                if input.KeyCode == Enum.KeyCode.Escape then
                    kb:Refresh()
                elseif input.KeyCode == Enum.KeyCode.Backspace or input.KeyCode == Enum.KeyCode.Delete then
                    kb:SetKey(nil)
                else
                    kb:SetKey(input.KeyCode)
                end
            elseif t == Enum.UserInputType.MouseButton2 or t == Enum.UserInputType.MouseButton3 then
                local kb = listening
                listening = nil
                kb.Listening = false
                kb:SetKey(t) -- shown as MB2 / MB3
            end
            return
        end
        if processed or UIS:GetFocusedTextBox() then
            return
        end
        if input.UserInputType == Enum.UserInputType.Keyboard then
            for _, kb in ctx.Keybinds do
                if kb.Key and kb.Key == input.KeyCode and kb.Callback then
                    SafeCall(kb.Callback, kb)
                end
            end
        else
            -- mouse-button keybinds (MB2 / MB3)
            for _, kb in ctx.Keybinds do
                if kb.Key and kb.Key == input.UserInputType and kb.Callback then
                    SafeCall(kb.Callback, kb)
                end
            end
        end
    end)

    -------------------------------------------------
    -- ROOT / STAGE / FRAMES
    -------------------------------------------------
    local root = New("Frame", {
        Size = UDim2.fromOffset(ROOT_W, H), AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5), BackgroundTransparency = 1, Visible = false, Parent = gui,
    })
    local stage = New("Frame", {
        Size = UDim2.fromScale(1, 1), AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5), BackgroundTransparency = 1, Parent = root,
    })

    local glow = MakeGlow(stage)
    LayoutGlow(glow, 0, ROOT_W, H)

    local function MakeFrame(x, w, z)
        local holder = New("Frame", {
            Position = UDim2.fromOffset(x, 0), Size = UDim2.fromOffset(w, H),
            BackgroundTransparency = 1, ZIndex = z, Parent = stage,
        })
        local canvas = New("CanvasGroup", {
            Size = UDim2.fromScale(1, 1), BackgroundColor3 = Theme.Window,
            BorderSizePixel = 0, Active = true, Parent = holder,
        })
        local stroke = Stroke()
        New("Frame", {Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 5, Parent = holder}, { stroke })
        return holder, canvas, stroke
    end
    local tabHolder, tabCanvas, tabStroke = MakeFrame(0, TAB_W, 2)
    local dockHolder, dockCanvas, dockStroke = MakeFrame(DOCK_X, DOCK_W, 2)
    local _, mainCanvas, mainStroke = MakeFrame(OFFSET, MAIN_W, 3)

    local tabGrad = ShimmerLine(tabCanvas)
    local dockGrad = ShimmerLine(dockCanvas)
    local mainGrad = ShimmerLine(mainCanvas)

    -- smooth dragging: the window eases toward the cursor
    -- intensity is adjustable (Settings.DragSmooth: 0 = slow glide, 100 = almost instant)
    local function DragRate()
        local s = tonumber(Library.Settings.DragSmooth) or 60
        return 3 + (math.clamp(s, 0, 100) / 100) * 42
    end
    local rootOff, rootGoal = Vector2.zero, Vector2.zero
    local dragging, dragMouse, dragGoal0
    local function MakeDraggable(handle)
        handle.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton1 then
                dragging, dragMouse, dragGoal0 = true, UIS:GetMouseLocation(), rootGoal
            end
        end)
    end
    ctx.Bind(UIS.InputChanged, function(i)
        if dragging and i.UserInputType == Enum.UserInputType.MouseMovement then
            rootGoal = dragGoal0 + (UIS:GetMouseLocation() - dragMouse)
        end
    end)
    ctx.Bind(UIS.InputEnded, function(i)
        if i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
        end
    end)

    -------------------------------------------------
    -- TAB FRAME
    -------------------------------------------------
    MakeDraggable(New("Frame", {Size = UDim2.new(1, 0, 0, 56), BackgroundTransparency = 1, Parent = tabCanvas}))
    New("Frame", {
        Position = UDim2.fromOffset(10, 56), Size = UDim2.new(1, -20, 0, 1),
        BackgroundColor3 = Theme.Border, BorderSizePixel = 0, Parent = tabCanvas,
    })

    local tabList = New("Frame", {
        Position = UDim2.fromOffset(0, 66), Size = UDim2.new(1, 0, 1, -132),
        BackgroundTransparency = 1, Parent = tabCanvas,
    })
    local selector = New("Frame", {
        Size = UDim2.new(1, 0, 0, 30), BackgroundColor3 = Theme.Accent, BackgroundTransparency = 0.88,
        BorderSizePixel = 0, Visible = false, ZIndex = 2, Parent = tabList,
    }, {
        New("Frame", {Size = UDim2.new(0, 2, 1, 0), BackgroundColor3 = Theme.Accent, BorderSizePixel = 0}),
    })

    -- profile card
    local lp = Players.LocalPlayer
    local PROF_H, INFO_H = 46, 100
    local profileCard = New("Frame", {
        AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 10, 1, -10), Size = UDim2.new(1, -20, 0, PROF_H),
        BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, ClipsDescendants = true, Parent = tabCanvas,
    })
    local profileStroke = New("UIStroke", {Color = Theme.Border, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = profileCard})
    local profile = New("TextButton", {
        AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, PROF_H),
        BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = profileCard,
    })
    local avatar = New("ImageLabel", {
        Position = UDim2.fromOffset(8, 8), Size = UDim2.fromOffset(30, 30),
        BackgroundColor3 = Theme.Window, BorderSizePixel = 0, Image = "", Parent = profile,
    }, { Stroke() })
    local nameLabel = New("TextLabel", {
        Position = UDim2.fromOffset(46, 7), Size = UDim2.new(1, -72, 0, 16), BackgroundTransparency = 1,
        Text = lp.DisplayName, TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = profile,
    })
    local idLabel = New("TextLabel", {
        Position = UDim2.fromOffset(46, 24), Size = UDim2.new(1, -72, 0, 14), BackgroundTransparency = 1,
        Text = tostring(lp.UserId), TextColor3 = Theme.Dim, Font = Theme.Font, TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = profile,
    })
    task.spawn(function()
        local ok, img = pcall(Players.GetUserThumbnailAsync, Players, lp.UserId,
            Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
        if ok then
            avatar.Image = img
        end
    end)
    profile.MouseEnter:Connect(function()
        Tween(profileStroke, {Color = Theme.Accent}, 0.15)
    end)
    profile.MouseLeave:Connect(function()
        Tween(profileStroke, {Color = Theme.Border}, 0.15)
    end)
    -- chevron: points up while collapsed, down while expanded
    local chev = New("Frame", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -10, 0.5, 0), Size = UDim2.fromOffset(12, 8),
        BackgroundTransparency = 1, Rotation = 180, Parent = profile,
    })
    New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.25, 0.5), Size = UDim2.fromOffset(8, 2),
        Rotation = 45, BackgroundColor3 = Theme.Dim, BorderSizePixel = 0, Parent = chev,
    })
    New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.75, 0.5), Size = UDim2.fromOffset(8, 2),
        Rotation = -45, BackgroundColor3 = Theme.Dim, BorderSizePixel = 0, Parent = chev,
    })

    -- info area (sits right above the header and is revealed as the card grows)
    local infoVals: any = {}
    local infoArea = New("Frame", {
        AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, -PROF_H), Size = UDim2.new(1, 0, 0, INFO_H),
        BackgroundTransparency = 1, Parent = profileCard,
    })
    New("Frame", {
        AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 8, 1, 0), Size = UDim2.new(1, -16, 0, 1),
        BackgroundColor3 = Theme.Border, BorderSizePixel = 0, Parent = infoArea,
    })
    local function InfoRow(i, key, labelText)
        local y = 8 + (i - 1) * 18
        New("TextLabel", {
            Position = UDim2.fromOffset(10, y), Size = UDim2.fromOffset(56, 16), BackgroundTransparency = 1,
            Text = labelText, TextColor3 = Theme.Dim, Font = Theme.Font, TextSize = 11,
            TextXAlignment = Enum.TextXAlignment.Left, Parent = infoArea,
        })
        infoVals[key] = New("TextLabel", {
            Position = UDim2.fromOffset(66, y), Size = UDim2.new(1, -76, 0, 16), BackgroundTransparency = 1,
            Text = "...", TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd, Parent = infoArea,
        })
    end
    InfoRow(1, "Executor", "Executor")
    InfoRow(2, "FPS", "FPS")
    InfoRow(3, "Ping", "Ping")

    local profOpen = false
    profile.Activated:Connect(function()
        profOpen = not profOpen
    end)

    -- Private Mode: template avatar + hidden ID + hidden @username (display name stays,
    -- unless Full Privacy is on, which masks the display name too)
    local profSil = MakeSilhouette(avatar)
    local function ApplyPrivate()
        local on = Library.Settings.PrivateMode
        local full = on and Library.Settings.FullPrivacy
        profSil.Visible = on
        avatar.ImageTransparency = on and 1 or 0
        idLabel.Text = on and "********" or tostring(lp.UserId)
        nameLabel.Text = full and string.rep("*", math.max(#lp.DisplayName, 4)) or lp.DisplayName
    end
    Library:OnSetting(function(name)
        if name == "PrivateMode" or name == "FullPrivacy" then
            ApplyPrivate()
        end
    end)
    ApplyPrivate()

    Particles(MakeFx(tabCanvas), TAB_W, H, 14)

    -------------------------------------------------
    -- MAIN FRAME
    -------------------------------------------------
    MakeDraggable(New("Frame", {Size = UDim2.new(1, -50, 0, HEADER_H), BackgroundTransparency = 1, Parent = mainCanvas}))

    local buttons = New("Frame", {
        AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -9, 0, 17), Size = UDim2.fromOffset(22, 22),
        BackgroundTransparency = 1, Parent = mainCanvas,
    }, {
        New("UIListLayout", {
            FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right,
            SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4),
        }),
    })

    local function Bar(parentFrame, w, rot)
        return New("Frame", {
            Size = UDim2.fromOffset(w, 2), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
            Rotation = rot or 0, BackgroundColor3 = Theme.Dim, BorderSizePixel = 0, Parent = parentFrame,
        })
    end

    local function WindowButton(parentFrame, order, hoverColor, buildIcon, callback, size)
        size = size or 22
        local b = New("TextButton", {
            Size = UDim2.fromOffset(size, size), BackgroundTransparency = 1, Text = "",
            AutoButtonColor = false, LayoutOrder = order, Parent = parentFrame,
        })
        -- soft glow behind the icon: three stacked circles that fade in on hover
        local glows = {}
        for i = 1, 3 do
            local d = 10 + i * 6
            glows[i] = New("Frame", {
                AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(d, d),
                BackgroundColor3 = hoverColor, BackgroundTransparency = 1, BorderSizePixel = 0, Parent = b,
            }, { New("UICorner", {CornerRadius = UDim.new(1, 0)}) })
        end
        local scale = New("UIScale", {Scale = 1, Parent = b})
        local bars = buildIcon(b)
        local function Paint(on)
            for i, g in glows do
                Tween(g, {BackgroundTransparency = on and (0.78 + i * 0.06) or 1}, 0.18)
            end
            for _, bar in bars do
                Tween(bar, {BackgroundColor3 = on and hoverColor or Theme.Dim}, 0.15)
            end
        end
        b.MouseEnter:Connect(function()
            Paint(true)
        end)
        b.MouseLeave:Connect(function()
            Paint(false)
            Tween(scale, {Scale = 1}, 0.12)
        end)
        b.MouseButton1Down:Connect(function()
            Tween(scale, {Scale = 0.85}, 0.08)
        end)
        b.MouseButton1Up:Connect(function()
            Tween(scale, {Scale = 1}, 0.15, Enum.EasingStyle.Back)
        end)
        b.Activated:Connect(callback)
        return b
    end

    -- Unload: sits in the profile card, asks once to confirm, then fades the whole library out
    local unloadStroke = Stroke()
    local unloadBtn = New("TextButton", {
        Position = UDim2.fromOffset(8, 8 + 3 * 18 + 6), Size = UDim2.new(1, -16, 0, 24),
        BackgroundColor3 = Theme.Window, BorderSizePixel = 0, Text = "Unload", TextColor3 = Theme.Text,
        Font = Theme.Font, TextSize = 12, AutoButtonColor = false, Parent = infoArea,
    }, { unloadStroke })
    local armed, unloadHover = false, false
    local function PaintUnload()
        local on = unloadHover or armed
        Tween(unloadBtn, {
            BackgroundColor3 = on and Color3.fromRGB(46, 22, 28) or Theme.Window,
            TextColor3 = on and Theme.Danger or Theme.Text,
        }, 0.15)
        Tween(unloadStroke, {Color = on and Theme.Danger or Theme.Border}, 0.15)
    end
    unloadBtn.MouseEnter:Connect(function()
        unloadHover = true
        PaintUnload()
    end)
    unloadBtn.MouseLeave:Connect(function()
        unloadHover = false
        PaintUnload()
    end)
    unloadBtn.Activated:Connect(function()
        if not armed then
            armed = true
            unloadBtn.Text = "Confirm?"
            PaintUnload()
            task.delay(2.5, function()
                if armed and unloadBtn.Parent then
                    armed = false
                    unloadBtn.Text = "Unload"
                    PaintUnload()
                end
            end)
        else
            Window:Unload()
        end
    end)

    local panel = New("Frame", {
        Position = UDim2.fromOffset(10, HEADER_H + 2), Size = UDim2.new(1, -20, 1, -(HEADER_H + 12)),
        BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, Parent = mainCanvas,
    }, { Stroke() })

    local mainFx = MakeFx(mainCanvas)
    local spotHolder = New("Frame", {Size = UDim2.fromOffset(0, 0), BackgroundTransparency = 1, Parent = mainFx})
    local spot = {}
    for i = 1, 6 do
        local r = 24 * i
        spot[i] = New("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(r * 2, r * 2),
            BackgroundColor3 = Theme.Accent, BackgroundTransparency = 1, BorderSizePixel = 0, Parent = spotHolder,
        }, { New("UICorner", {CornerRadius = UDim.new(1, 0)}) })
    end
    Particles(mainFx, MAIN_W, H, 56)

    -------------------------------------------------
    -- DOCK (small pillar with pickable tool buttons)
    -------------------------------------------------
    local dockList = New("Frame", {
        Position = UDim2.fromOffset(0, 14), Size = UDim2.new(1, 0, 1, -66), BackgroundTransparency = 1, Parent = dockCanvas,
    }, {
        New("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Center,
            Padding = UDim.new(0, 6),
        }),
    })
    Particles(MakeFx(dockCanvas), DOCK_W, H, 8)

    local tip = New("Frame", {
        AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 24), BackgroundColor3 = Theme.Window,
        BorderSizePixel = 0, Visible = false, ZIndex = 400, Parent = gui,
    }, {
        Stroke(),
        New("UIPadding", {PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9)}),
    })
    local tipLabel = New("TextLabel", {
        AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 24), BackgroundTransparency = 1,
        Text = "", TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 13, ZIndex = 401, Parent = tip,
    })
    NoInput(tip)
    local function ShowTip(text, btn)
        tipLabel.Text = text
        local screen = gui.AbsoluteSize
        local dp = dockHolder.AbsolutePosition
        local y = btn.AbsolutePosition.Y + btn.AbsoluteSize.Y / 2 - 12
        if dp.X + DOCK_W + 150 > screen.X then
            tip.AnchorPoint = Vector2.new(1, 0)
            ctx.PlaceAbs(tip, Vector2.new(dp.X - 10, y))
        else
            tip.AnchorPoint = Vector2.new(0, 0)
            ctx.PlaceAbs(tip, Vector2.new(dp.X + DOCK_W + 10, y))
        end
        tip.Visible = true
    end

    -- remembers which tools you picked
    local DOCK_FILE = NAME .. "/dock.json"
    local savedDock = {}
    pcall(function()
        if HAS_FS and isfile(DOCK_FILE) then
            savedDock = HttpService:JSONDecode(readfile(DOCK_FILE))
        end
    end)
    if type(savedDock) ~= "table" then
        savedDock = {}
    end
    local function SaveDock()
        local data = {}
        for _, tool in Window.Tools do
            data[tool.Id] = tool.Enabled
        end
        pcall(function()
            if HAS_FS then
                writefile(DOCK_FILE, HttpService:JSONEncode(data))
            end
        end)
    end

    -- customize button (tune icon <-> X while the picker is open)
    local custBtn = New("TextButton", {
        AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 1, -46), Size = UDim2.fromOffset(36, 36),
        BackgroundColor3 = Theme.Accent, BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = dockCanvas,
    })
    local custStroke = New("UIStroke", {
        Color = Theme.Border, Thickness = 1, Transparency = 0.2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = custBtn,
    })
    local paintCust, custImg, custLetter = MakeIcon(custBtn, {Name = "Customize", Letter = "+", Icon = {"image", "tune"}}, 20)
    local xA, xB = Bar(custBtn, 16, 0), Bar(custBtn, 16, 0)
    for _, b in {xA, xB} do
        b.BackgroundColor3 = Theme.Accent
        b.BackgroundTransparency = 1
    end
    local custOpen = false
    local function SetCustOpen(open)
        custOpen = open
        Tween(custImg, {ImageTransparency = open and 1 or 0, Rotation = open and 90 or 0}, 0.22, Enum.EasingStyle.Quint)
        Tween(custLetter, {TextTransparency = open and 1 or 0}, 0.22)
        Tween(xA, {Rotation = open and 45 or 0, BackgroundTransparency = open and 0 or 1}, 0.22, Enum.EasingStyle.Quint)
        Tween(xB, {Rotation = open and -45 or 0, BackgroundTransparency = open and 0 or 1}, 0.22, Enum.EasingStyle.Quint)
        Tween(custStroke, {Color = open and Theme.Accent or Theme.Border}, 0.18)
    end
    custBtn.MouseEnter:Connect(function()
        paintCust(Theme.Accent)
        Tween(custStroke, {Color = Theme.Accent}, 0.12)
        ShowTip(custOpen and "Close" or "Pick dock tools", custBtn)
    end)
    custBtn.MouseLeave:Connect(function()
        paintCust(Theme.Dim)
        Tween(custStroke, {Color = custOpen and Theme.Accent or Theme.Border}, 0.12)
        tip.Visible = false
    end)
    custBtn.Activated:Connect(function()
        if ctx.JustClosed(custBtn) then
            return
        end
        if ctx.Popup and ctx.Popup.Anchor == custBtn then
            ctx.ClosePopup()
            return
        end
        ctx.ClosePopup()

        local pop = New("Frame", {
            AnchorPoint = Vector2.new(0, 1), AutomaticSize = Enum.AutomaticSize.Y, Size = UDim2.fromOffset(200, 0),
            BackgroundColor3 = Theme.Window, BorderSizePixel = 0, ZIndex = 300, Active = true, Parent = gui,
        }, {
            Stroke(),
            New("UIListLayout", {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6)}),
            New("UIPadding", {PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10), PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10)}),
        })
        local els = AttachElements({}, pop, ctx)
        els:AddSection("Dock tools")
        for _, tool in Window.Tools do
            if tool.Locked then
                continue -- locked tools are always on, never listed
            end
            els:AddToggle("dock_" .. tool.Id, {
                Text = tool.Name, Default = tool.Enabled,
                Callback = function(v)
                    tool.Enabled = v
                    tool.Button.Visible = v
                    if not v then
                        tool.Win:Close()
                    end
                    SaveDock()
                end,
            })
        end

        local screen = gui.AbsoluteSize
        local dp = dockHolder.AbsolutePosition
        local x = dp.X + DOCK_W + 10
        if x + 200 > screen.X - 4 then
            x = dp.X - 210
        end
        ctx.PlaceAbs(pop, Vector2.new(math.max(4, x), custBtn.AbsolutePosition.Y + custBtn.AbsoluteSize.Y))
        ctx.ShowPopup(pop, custBtn, function()
            pop:Destroy()
            SetCustOpen(false)
        end)
        SetCustOpen(true)
        tip.Visible = false
    end)

-------------------------------------------------
    -- TITLES: the tabs window and the main window each have their own (image or text), plus the version
    -- Config: Title (main), TabsTitle (tabs), TitleImage (main), TabsTitleImage (tabs)
    -------------------------------------------------
    local TITLE_H = cfg.TitleHeight or 22
    local defaultTitle = cfg.Title == nil and cfg.Name == nil
    local mainText = cfg.Title or cfg.Name or NAME
    local tabsText = cfg.TabsTitle or mainText
    local mainImage = cfg.TitleImage or (defaultTitle and ASSETS.Title or nil)
    local tabsImage = cfg.TabsTitleImage or (cfg.TabsTitle == nil and mainImage or nil)

    local function MakeTitle(parentFrame, text, imageId, maxWidth, subText, subCfg)
        local T: any = {Ready = false}
        T.Label = New("TextLabel", {
            Size = UDim2.fromOffset(maxWidth or 220, 20), BackgroundTransparency = 1, Text = text,
            TextColor3 = Color3.new(1, 1, 1), TextSize = 17, TextTransparency = 1,
            FontFace = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.SemiBold),
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = maxWidth and Enum.TextTruncate.AtEnd or Enum.TextTruncate.None,
            ZIndex = 10, Parent = parentFrame,
        })
        NoInput(T.Label)
        T.Grad = New("UIGradient", {
            Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Theme.Text),
                ColorSequenceKeypoint.new(0.4, Theme.Text),
                ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1)),
                ColorSequenceKeypoint.new(0.6, Theme.Text),
                ColorSequenceKeypoint.new(1, Theme.Text),
            }),
            Parent = T.Label,
        })
        OnThemePaint(T.Label, function()
            T.Grad.Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0, Theme.Text),
                ColorSequenceKeypoint.new(0.4, Theme.Text),
                ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1)),
                ColorSequenceKeypoint.new(0.6, Theme.Text),
                ColorSequenceKeypoint.new(1, Theme.Text),
            })
        end)
        T.Image = New("ImageLabel", {
            Size = UDim2.fromOffset(TITLE_H * 3, TITLE_H), BackgroundTransparency = 1, Image = imageId or "",
            ScaleType = Enum.ScaleType.Fit, ImageTransparency = 1, ZIndex = 10, Parent = parentFrame,
        })
        NoInput(T.Image)
        if imageId then
            task.spawn(function()
                for _ = 1, 20 do
                    if PreloadImage(T.Image) then
                        task.wait(0.15)
                        local cs = T.Image.ContentImageSize
                        if cs.X > 0 and cs.Y > 0 then
                            T.Image.Size = UDim2.fromOffset(math.floor(TITLE_H * cs.X / cs.Y + 0.5), TITLE_H)
                        end
                        T.Ready = true
                        return
                    end
                    task.wait(0.5)
                end
            end)
        end
        function T.Width()
            if T.Ready then
                return T.Image.Size.X.Offset
            end
            return T.Label.TextBounds.X
        end
        -- subtitle (e.g. the version): handled by the SAME Place call as the title,
        -- so it always appears exactly when and where the title does.
        -- subCfg: {Fixed = true, X, Y} pins it to a spot; otherwise {X, Y} offsets
        -- from the title position (left-aligned, no centering).
        if subText then
            subCfg = subCfg or {}
            T.Sub = New("TextLabel", {
                AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 12), BackgroundTransparency = 1,
                Text = subText, TextColor3 = Theme.Dim, Font = Theme.Font, TextSize = 12, TextTransparency = 1,
                TextXAlignment = Enum.TextXAlignment.Left, Visible = false, ZIndex = 10, Parent = parentFrame,
            })
            NoInput(T.Sub)
        end

        local lx, ly, la, lr = nil, nil, nil, nil
        function T.Place(x, y, alpha)
            x, y = math.floor(x + 0.5), math.floor(y + 0.5)
            if x == lx and y == ly and alpha == la and T.Ready == lr then
                return
            end
            lx, ly, la, lr = x, y, alpha, T.Ready
            local pos = UDim2.fromOffset(x, y)
            T.Label.Position = pos
            T.Image.Position = pos
            T.Label.Visible = not T.Ready
            T.Label.TextTransparency = 1 - alpha
            T.Image.ImageTransparency = T.Ready and (1 - alpha) or 1
            if T.Sub then
                local shown = alpha > 0.02
                T.Sub.Visible = shown
                if shown then
                    local sx, sy
                    if subCfg.Fixed then
                        sx, sy = subCfg.X, subCfg.Y
                    else
                        sx, sy = x + (subCfg.X or 0), y + (subCfg.Y or 24)
                    end
                    T.Sub.Position = UDim2.fromOffset(math.floor(sx + 0.5), math.floor(sy + 0.5))
                    T.Sub.TextTransparency = 1 - alpha * 0.9
                end
            end
        end
        return T
    end

    local tabsTitle = MakeTitle(tabCanvas, tabsText, tabsImage, TAB_W - 28, versionText, {X = 0, Y = 24}) -- left-aligned under the tabs title
    local mainTitle = MakeTitle(stage, mainText, mainImage, nil, versionText, {Fixed = true, X = OFFSET + 14, Y = 11}) -- left corner of the main window

    local TITLE_HIDDEN_Y, MAIN_CENTER = 6, OFFSET + MAIN_W / 2

    -------------------------------------------------
    -- INFO BAR (executor | fps | ping | region), under the menu
    -------------------------------------------------
    local executorName = "Unknown executor"
    pcall(function()
        local n = identifyexecutor and identifyexecutor() or (getexecutorname and getexecutorname())
        if n then
            executorName = tostring(n)
        end
    end)


    local function GetPing()
        local ok, v = pcall(function()
            return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
        end)
        if ok and type(v) == "number" then
            return v
        end
        local ok2, p = pcall(function()
            return lp:GetNetworkPing() * 2000
        end)
        if ok2 then
            return p
        end
        return nil
    end


    infoVals.Executor.Text = executorName

    -------------------------------------------------
    -- WATERMARK: own title (independent from the window titles), fps / ping,
    -- optional icon or image, draggable, sits in any corner. Fully editable:
    --   local wm = Window:AddWatermark({Title = "my ui", Icon = "rbxassetid://...", Items = {"fps","ping"}, Corner = "TopLeft"})
    --   wm:SetTitle / SetIcon / SetItems / SetVisible / Destroy
    -------------------------------------------------
    function Window:AddWatermark(o)
        o = o or {}
        local wgui = NewScreenGui(NAME .. "_watermark", 999998, parent)
        ctx.OnDestroy(function()
            pcall(function()
                wgui:Destroy()
            end)
        end)

        local corner = o.Corner or "TopLeft"
        local anchor, wpos
        if corner == "TopRight" then
            anchor, wpos = Vector2.new(1, 0), UDim2.new(1, -12, 0, 10)
        elseif corner == "BottomLeft" then
            anchor, wpos = Vector2.new(0, 1), UDim2.new(0, 12, 1, -10)
        elseif corner == "BottomRight" then
            anchor, wpos = Vector2.new(1, 1), UDim2.new(1, -12, 1, -10)
        else
            corner = "TopLeft"
            anchor, wpos = Vector2.new(0, 0), UDim2.new(0, 12, 0, 10)
        end

        local bar = New("Frame", {
            AnchorPoint = anchor, Position = wpos, AutomaticSize = Enum.AutomaticSize.X,
            Size = UDim2.fromOffset(0, 26), BackgroundColor3 = Theme.Window, BorderSizePixel = 0, Parent = wgui,
        }, {
            Stroke(),
            New("UIListLayout", {
                FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center,
                SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 7),
            }),
            New("UIPadding", {PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 10)}),
        })

        -- icon: string = direct image id, {category, name} = Material icon, nil = none
        local iconImg
        if o.Icon then
            iconImg = New("ImageLabel", {
                Size = UDim2.fromOffset(15, 15), BackgroundTransparency = 1, Image = "",
                ImageColor3 = Theme.Accent, LayoutOrder = 1, Parent = bar,
            })
            if type(o.Icon) == "table" then
                if type(o.Icon[2]) == "string" then
                    LoadIcon(iconImg, o.Icon[1], o.Icon[2])
                end
            else
                iconImg.Image = o.Icon
            end
        end

        local title = New("TextLabel", {
            AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 16), BackgroundTransparency = 1,
            Text = o.Title or NAME, TextColor3 = Theme.Text, TextSize = 14,
            FontFace = Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.SemiBold),
            TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd,
            LayoutOrder = 2, Parent = bar,
        })
        -- thin separator between the title and the stats
        New("Frame", {
            Size = UDim2.fromOffset(1, 13), BackgroundColor3 = Theme.Border, BorderSizePixel = 0,
            LayoutOrder = 3, Parent = bar,
        })

        local items = {}
        local function SetItems(list)
            list = list or o.Items or {"fps", "ping"}
            for _, c in items do
                c:Destroy()
            end
            table.clear(items)
            local order = 4
            for _, it in list do
                local key = tostring(it):lower()
                local lbl = New("TextLabel", {
                    AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.fromOffset(0, 16), BackgroundTransparency = 1,
                    Text = key == "fps" and "-- fps" or (key == "ping" and "-- ms" or tostring(it)),
                    TextColor3 = Theme.Sub, Font = Theme.Font, TextSize = 12,
                    TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = order, Parent = bar,
                })
                items[key == "fps" and "fps" or (key == "ping" and "ping" or ("t" .. order))] = lbl
                order = order + 1
            end
        end
        SetItems(o.Items)

        local w: any = {Bar = bar, Gui = wgui}
        function w:SetTitle(t)
            title.Text = tostring(t)
        end
        function w:SetIcon(icon)
            if icon then
                if not iconImg then
                    iconImg = New("ImageLabel", {
                        Size = UDim2.fromOffset(15, 15), BackgroundTransparency = 1, Image = "",
                        ImageColor3 = Theme.Accent, LayoutOrder = 0, Parent = bar,
                    })
                end
                iconImg.Visible = true
                if type(icon) == "table" then
                    LoadIcon(iconImg, icon[1], icon[2])
                else
                    iconImg.Image = icon
                end
            elseif iconImg then
                iconImg.Visible = false
            end
        end
        function w:SetItems(list)
            SetItems(list)
        end
        function w:SetVisible(v)
            wgui.Enabled = v and true or false
        end
        function w:SetCorner(c)
            local map = {
                TopLeft = {Vector2.new(0, 0), UDim2.new(0, 12, 0, 10)},
                TopRight = {Vector2.new(1, 0), UDim2.new(1, -12, 0, 10)},
                BottomLeft = {Vector2.new(0, 1), UDim2.new(0, 12, 1, -10)},
                BottomRight = {Vector2.new(1, 1), UDim2.new(1, -12, 1, -10)},
            }
            local m = map[c]
            if m then
                bar.AnchorPoint = m[1]
                bar.Position = m[2]
            end
        end
        function w:Destroy()
            wgui:Destroy()
        end

        -- dragging: grabbing the bar moves it anywhere on screen (clamped)
        local wDrag = false
        bar.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton1 then
                wDrag = true
            end
        end)
        ctx.Bind(UIS.InputChanged, function(i)
            if wDrag and i.UserInputType == Enum.UserInputType.MouseMovement then
                local scr = wgui.AbsoluteSize
                local bs = bar.AbsoluteSize
                local ap = bar.AbsolutePosition + i.Delta
                bar.AnchorPoint = Vector2.new(0, 0)
                bar.Position = UDim2.fromOffset(
                    math.clamp(ap.X, 4, math.max(4, scr.X - bs.X - 4)),
                    math.clamp(ap.Y, 4, math.max(4, scr.Y - bs.Y - 4))
                )
            end
        end)
        ctx.Bind(UIS.InputEnded, function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton1 then
                wDrag = false
            end
        end)

        -- fps / ping, refreshed twice a second
        local frames, ftime = 0, 0
        ctx.Bind(RunService.RenderStepped, function(dt)
            frames = frames + 1
            ftime = ftime + dt
            if ftime >= 0.5 then
                local fps = frames / ftime
                frames, ftime = 0, 0
                if items.fps then
                    items.fps.Text = math.floor(fps + 0.5) .. " fps"
                end
                if items.ping then
                    local p = GetPing()
                    items.ping.Text = p and (math.floor(p + 0.5) .. " ms") or "--"
                end
            end
        end)

        return w
    end

    -------------------------------------------------
    -- DIM OVERLAY (focus stays on an open tool window)
    -------------------------------------------------
    local dimmer = New("Frame", {
        BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0,
        Visible = false, ZIndex = 11, Parent = stage,
    })
    NoInput(dimmer)

    -------------------------------------------------
    -- PILLS (left = tabs, right = dock)
    -------------------------------------------------
    local tabPill = MakePill(stage, 0)
    local dockPill = MakePill(stage, 1.6)

    -------------------------------------------------
    -- CUSTOM CURSOR + MOUSE CONTROL (works in first-person too)
    -- The cursor lives inside this same ScreenGui and is placed relative to a full-screen layer,
    -- exactly like the spotlight, so it always lands on the real pointer.
    -------------------------------------------------
    local CURSOR_SIZE = cfg.CursorSize or 22
    local HOTSPOT = cfg.CursorHotspot or Vector2.new(0.5, 0.5) -- + crosshair: image center sits on the pointer

    local cursorLayer = New("Frame", {
        Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, ZIndex = 100000, Parent = gui,
    })
    NoInput(cursorLayer)

    local cursorImg = New("ImageLabel", {
        Size = UDim2.fromOffset(CURSOR_SIZE, CURSOR_SIZE), BackgroundTransparency = 1,
        Image = cfg.CursorImage or ASSETS.Cursor, ScaleType = Enum.ScaleType.Fit, Parent = cursorLayer,
    })
    NoInput(cursorImg)

    -- fallback arrow (used until/unless the cursor image loads): gray triangle, thin pink outline
    local CL = 16
    local cursorFallback = New("Frame", {
        Size = UDim2.fromOffset(CL, CL), BackgroundTransparency = 1, ClipsDescendants = true,
        Visible = false, Parent = cursorLayer,
    })
    NoInput(cursorFallback)
    New("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(0, CL),
        Size = UDim2.fromOffset(CL * math.sqrt(2), CL * math.sqrt(2)), Rotation = 45,
        BackgroundColor3 = Color3.fromRGB(176, 166, 172), BorderSizePixel = 0, Parent = cursorFallback,
    }, {
        New("UIStroke", {Color = Theme.Accent, Thickness = 1.6, ApplyStrokeMode = Enum.ApplyStrokeMode.Border}),
    })
    New("Frame", {Size = UDim2.fromOffset(1.6, CL), BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, Parent = cursorFallback})
    New("Frame", {
        Position = UDim2.new(0, 0, 1, -1.6), Size = UDim2.fromOffset(CL, 1.6),
        BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, Parent = cursorFallback,
    })

    local cursorFailed = false
    task.spawn(function()
        for _ = 1, 3 do
            if PreloadImage(cursorImg) then
                return
            end
            task.wait(1)
        end
        cursorFailed = true -- the image never loaded: use the drawn arrow instead
    end)

    -- Modal button: Roblox's own way to free the mouse in first-person
    local modal = New("TextButton", {
        Size = UDim2.fromOffset(0, 0), BackgroundTransparency = 1, Text = "", Modal = false, Parent = gui,
    })

    local menuActive, calibrating = false, false
    local saved: any = nil

    local function RestoreMouse()
        if not saved then
            return
        end
        local s = saved
        saved = nil
        UIS.MouseIconEnabled = s.Icon
        UIS.MouseIcon = s.Image
        UIS.MouseBehavior = s.Behavior
        pcall(function()
            UIS.OverrideMouseIconBehavior = s.Override or Enum.OverrideMouseIconBehavior.None
        end)
    end

    local hasOverride = pcall(function()
        return UIS.OverrideMouseIconBehavior
    end)
    local lastMode = nil
    local MOUSE_STEP = NAME .. "_mouse"
    RunService:BindToRenderStep(MOUSE_STEP, Enum.RenderPriority.Last.Value, function()
        if menuActive then
            if not saved then
                saved = {Icon = UIS.MouseIconEnabled, Image = UIS.MouseIcon, Behavior = UIS.MouseBehavior}
                pcall(function()
                    saved.Override = UIS.OverrideMouseIconBehavior
                end)
            end
            -- hide Roblox's pointer; our own cursor replaces it (applied only when the mode changes, not every frame)
            local mode = calibrating and "real" or "hidden"
            if mode ~= lastMode then
                lastMode = mode
                local showReal = calibrating
                UIS.MouseIconEnabled = showReal
                UIS.MouseIcon = showReal and saved.Image or ASSETS.BlankIcon
                if hasOverride then
                    UIS.OverrideMouseIconBehavior = showReal and Enum.OverrideMouseIconBehavior.ForceShow or Enum.OverrideMouseIconBehavior.ForceHide
                end
            end
            if not ctx.FreecamLook and not UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) and UIS.MouseBehavior ~= Enum.MouseBehavior.Default then
                UIS.MouseBehavior = Enum.MouseBehavior.Default
            end
        else
            lastMode = nil
            if saved then
                RestoreMouse()
            end
        end
    end)
    -- cursor position: bound after everything else, so it uses the freshest mouse position of the frame
    -- (one Position write per frame, nothing else; the image itself is set once)
    local CURSOR_STEP = NAME .. "_cursor"
    local lastCX, lastCY = nil, nil
    RunService:BindToRenderStep(CURSOR_STEP, Enum.RenderPriority.Last.Value + 10, function()
        local on = menuActive and not calibrating
        if cursorLayer.Visible ~= on then
            cursorLayer.Visible = on
        end
        if not on then
            lastCX, lastCY = nil, nil
            return
        end
        local useFallback = cursorFailed
        if cursorImg.Visible == useFallback then
            cursorImg.Visible = not useFallback
        end
        if cursorFallback.Visible ~= useFallback then
            cursorFallback.Visible = useFallback
        end
        if UIS:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
            return -- camera drag: the cursor freezes where it was
        end
        local base = ctx.Mouse() - cursorLayer.AbsolutePosition
        local x = math.floor(base.X - HOTSPOT.X * CURSOR_SIZE + 0.5)
        local y = math.floor(base.Y - HOTSPOT.Y * CURSOR_SIZE + 0.5)
        if x ~= lastCX or y ~= lastCY then
            lastCX, lastCY = x, y
            if useFallback then
                cursorFallback.Position = UDim2.fromOffset(x + HOTSPOT.X * CURSOR_SIZE, y + HOTSPOT.Y * CURSOR_SIZE)
            else
                cursorImg.Position = UDim2.fromOffset(x, y)
            end
        end
    end)
    ctx.OnDestroy(function()
        pcall(function()
            RunService:UnbindFromRenderStep(MOUSE_STEP)
            RunService:UnbindFromRenderStep(CURSOR_STEP)
        end)
        RestoreMouse()
    end)

    -- manual calibration: click three targets with the real cursor
    function Window:Calibrate()
        if calibrating then
            return
        end
        calibrating = true
        local overlay = New("Frame", {
            Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.45,
            BorderSizePixel = 0, Active = true, ZIndex = 90000, Parent = gui,
        })
        local label = New("TextLabel", {
            AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 40), Size = UDim2.fromOffset(500, 20),
            BackgroundTransparency = 1, TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 15, ZIndex = 90001, Parent = overlay,
        })
        local targets = {Vector2.new(0.5, 0.5), Vector2.new(0.22, 0.28), Vector2.new(0.78, 0.74)}
        local ring = New("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(26, 26), BackgroundTransparency = 1,
            ZIndex = 90001, Parent = overlay,
        }, {
            New("UICorner", {CornerRadius = UDim.new(1, 0)}),
            New("UIStroke", {Color = Theme.Accent, Thickness = 2}),
        })
        New("Frame", {
            AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(4, 4),
            BackgroundColor3 = Theme.Accent, BorderSizePixel = 0, ZIndex = 90002, Parent = ring,
        }, { New("UICorner", {CornerRadius = UDim.new(1, 0)}) })

        local idx, sum = 1, Vector2.zero
        local function Show()
            ring.Position = UDim2.fromScale(targets[idx].X, targets[idx].Y)
            label.Text = "Click the center of the target (" .. idx .. "/" .. #targets .. ")  -  Esc to cancel"
        end
        Show()

        local escConn
        local function Finish()
            if escConn then
                escConn:Disconnect()
            end
            overlay:Destroy()
            calibrating = false
        end
        escConn = UIS.InputBegan:Connect(function(i)
            if i.KeyCode == Enum.KeyCode.Escape then
                Finish()
            end
        end)
        overlay.InputBegan:Connect(function(i)
            if i.UserInputType ~= Enum.UserInputType.MouseButton1 then
                return
            end
            local center = ring.AbsolutePosition + ring.AbsoluteSize / 2
            sum = sum + (center - UIS:GetMouseLocation())
            idx = idx + 1
            if idx > #targets then
                ctx.ManualAdjust = sum / #targets
                pcall(function()
                    if HAS_FS then
                        writefile(CURSOR_FILE, HttpService:JSONEncode({x = ctx.ManualAdjust.X, y = ctx.ManualAdjust.Y}))
                    end
                end)
                Finish()
                Library:Notify({
                    Title = "Cursor calibrated",
                    Content = string.format("Offset %.0f, %.0f applied.", ctx.ManualAdjust.X, ctx.ManualAdjust.Y),
                    Type = "success",
                })
            else
                Show()
            end
        end)
    end

    function Window:ResetCalibration()
        ctx.ManualAdjust = nil
        pcall(function()
            if HAS_FS and isfile(CURSOR_FILE) then
                delfile(CURSOR_FILE)
            end
        end)
        Library:Notify({Title = "Cursor calibration", Content = "Back to automatic detection.", Duration = 3})
    end

    -------------------------------------------------
    -- STATE
    -------------------------------------------------
    -- first-load sequence: ONLY the main window appears as a solid gray block,
    -- then the tabs & dock windows expand smoothly (gray too), and once fully
    -- expanded everything settles into the real menu colors.
    -- The gray is editable: cfg.LoadingColor or Library.Settings.LoadingColor.
    local loadColor = cfg.LoadingColor or Library.Settings.LoadingColor or Color3.fromRGB(30, 30, 33)
    local loadActive = true
    local loadT0 = os.clock()

    local shown, closing = true, false
    local tabsTarget, dockTarget = 1, 1
    local introP, tabsP, dockP, dimA = 1, 1, 1, 0
    local spotA, spotPos = 0, Vector2.new(MAIN_W / 2, H / 2)
    local lastGlowKey = nil
    local lastE, lastSpotT = nil, nil
    local profP, lastProfP = 0, nil
    local fpsFrames, fpsTime = 0, 0
    local t0 = os.clock()

    tabPill.Hit.Activated:Connect(function()
        tabsTarget = tabsTarget == 1 and 0 or 1
    end)
    dockPill.Hit.Activated:Connect(function()
        dockTarget = dockTarget == 1 and 0 or 1
    end)

    function Window:SetTabsOpen(open)
        tabsTarget = open and 1 or 0
    end

    function Window:SetDockOpen(open)
        dockTarget = open and 1 or 0
    end

    function Window:Toggle()
        if not closing then
            shown = not shown
        end
    end

    function Window:Notify(c)
        return Library:Notify(c)
    end

    -- Unload: fades out, reverts every change, removes every GUI/connection (and the saved files)
    function Window:Unload(immediate, keepFiles)
        wipeFiles = not keepFiles
        if immediate then
            gui:Destroy()
        else
            for _, n in table.clone(notifyActive) do
                n:Dismiss()
            end
            closing = true
            shown = false
        end
    end

    function Window:Destroy()
        Window:Unload()
    end

    local menuBind = ctx.RegisterKeybind({
        Id = "menu", Name = "Toggle Menu", Key = cfg.ToggleKey or cfg.ToggleUIKeybind or Enum.KeyCode.RightShift,
        Callback = function()
            Window:Toggle()
        end,
    })

    WindowButton(buttons, 1, Theme.Accent, function(b)
        return { Bar(b, 10) }
    end, function()
        Window:Toggle()
        if not shown then
            Library:Notify({
                Title = "Menu hidden",
                Content = "Press " .. (menuBind.Key and menuBind.Key.Name or "your menu key") .. " to open it again.",
                Duration = 3,
            })
        end
    end)

    -------------------------------------------------
    -- TOOL WINDOWS
    -------------------------------------------------
    local toolWindows = {}

    function Window:CreateToolWindow(tcfg)
        tcfg = tcfg or {}
        local size = tcfg.Size or UDim2.fromOffset(300, 360)
        local W2, H2 = size.X.Offset, size.Y.Offset

        local holder = New("Frame", {
            Size = UDim2.fromOffset(W2, H2), BackgroundTransparency = 1, Visible = false,
            Active = true, ZIndex = ctx.NextZ(), Parent = gui,
        })
        -- invisible input sink: nothing behind a tool window can be clicked through it
        New("TextButton", {
            Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "",
            AutoButtonColor = false, ZIndex = 1, Parent = holder,
        })
        local tGlow = MakeGlow(holder)
        LayoutGlow(tGlow, 0, W2, H2)

        local canvas = New("CanvasGroup", {
            Size = UDim2.fromScale(1, 1), BackgroundColor3 = Theme.Window, BorderSizePixel = 0, Active = true, Parent = holder,
        })
        local tStroke = Stroke()
        New("Frame", {Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 5, Parent = holder}, { tStroke })
        local grad = ShimmerLine(canvas)

        local titleLabel = New("TextLabel", {
            Position = UDim2.fromOffset(12, 9), Size = UDim2.new(1, -52, 0, 18), BackgroundTransparency = 1,
            Text = tcfg.Title or "Tool", TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = canvas,
        })
        New("Frame", {
            Position = UDim2.fromOffset(8, 34), Size = UDim2.new(1, -16, 0, 1),
            BackgroundColor3 = Theme.Border, BorderSizePixel = 0, Parent = canvas,
        })

        local tw: any = {
            Holder = holder, Canvas = canvas, TitleLabel = titleLabel, Target = false, P = 0,
            Placed = false, Index = #toolWindows + 1, Pos = Vector2.zero, Goal = Vector2.zero,
        }

        -- drag by the header (eased), click anywhere to bring to front
        local header = New("Frame", {Size = UDim2.new(1, -36, 0, 34), BackgroundTransparency = 1, Parent = canvas})
        local tDrag, tMouse, tGoal0
        header.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton1 then
                tDrag, tMouse, tGoal0 = true, UIS:GetMouseLocation(), tw.Goal
            end
        end)
        ctx.Bind(UIS.InputChanged, function(i)
            if tDrag and i.UserInputType == Enum.UserInputType.MouseMovement then
                tw.Goal = tGoal0 + (UIS:GetMouseLocation() - tMouse)
            end
        end)
        ctx.Bind(UIS.InputEnded, function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton1 then
                tDrag = false
            end
        end)
        canvas.InputBegan:Connect(function(i)
            if i.UserInputType == Enum.UserInputType.MouseButton1 then
                holder.ZIndex = ctx.NextZ()
            end
        end)

        local closeHolder = New("Frame", {
            AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 5), Size = UDim2.fromOffset(24, 24),
            BackgroundTransparency = 1, Parent = canvas,
        })
        WindowButton(closeHolder, 1, Theme.Danger, function(b)
            return { Bar(b, 12, 45), Bar(b, 12, -45) }
        end, function()
            tw:Close()
        end, 24)

        tw.Body = New("Frame", {
            Position = UDim2.fromOffset(8, 42), Size = UDim2.new(1, -16, 1, -50), BackgroundTransparency = 1, Parent = canvas,
        })
        if not tcfg.NoScroll then
            tw.Scroll = New("ScrollingFrame", {
                Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0,
                CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
                Parent = tw.Body,
            }, {
                New("UIListLayout", {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 16)}),
                -- the 2px side padding keeps the outlines of boxes and checkboxes from being clipped
                New("UIPadding", {
                    PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 8),
                    PaddingTop = UDim.new(0, 12), PaddingBottom = UDim.new(0, 8),
                }),
            })
            NiceScroll(tw.Scroll, tw.Body, ctx, {Veil = true, VeilColor = Theme.Window})
            AttachElements(tw, tw.Scroll, ctx)
            function tw:AddGroupbox(titleText)
                return CreateGroupbox(tw.Scroll, titleText, ctx)
            end
        end

        function tw.SetTitle(text)
            titleLabel.Text = text
        end

        local function Place()
            if tw.Placed then
                return
            end
            tw.Placed = true
            local rp, rs = root.AbsolutePosition, root.AbsoluteSize
            local screen = gui.AbsoluteSize
            local x = rp.X + rs.X + 14
            if x + W2 > screen.X - 8 then
                x = rp.X - W2 - 14
            end
            if x < 8 then
                x = (screen.X - W2) / 2 + tw.Index * 24
            end
            x = math.clamp(x, 8, math.max(8, screen.X - W2 - 8))
            local y = math.clamp(rp.Y + (tw.Index - 1) * 22, 8, math.max(8, screen.Y - H2 - 8))
            local pos = Vector2.new(x, y) - probe.AbsolutePosition
            tw.Pos, tw.Goal = pos, pos
            holder.Position = UDim2.fromOffset(pos.X, pos.Y)
        end

        local function Fire()
            if tw.OnToggle then
                SafeCall(tw.OnToggle, tw.Target)
            end
        end

        function tw:Open()
            if tw.Target then
                holder.ZIndex = ctx.NextZ()
                return
            end
            for _, other in toolWindows do
                if other ~= tw then
                    other:Close()
                end
            end
            Place()
            holder.ZIndex = ctx.NextZ()
            tw.Target = true
            Fire()
        end

        function tw:Close()
            if not tw.Target then
                return
            end
            tw.Target = false
            ctx.ClosePopup()
            Fire()
        end

        function tw:Toggle()
            if tw.Target then
                tw:Close()
            else
                tw:Open()
            end
        end

        -- fade open / close (smooth in, quick out)
        function tw.Step(dt, e, t)
            local goal = tw.Target and 1 or 0
            tw.P = tw.P + (goal - tw.P) * (1 - math.exp(-dt * (tw.Target and 16 or 26)))
            if math.abs(goal - tw.P) < 0.002 then
                tw.P = goal
            end
            local k = tw.P * e
            holder.Visible = k > 0.003
            if holder.Visible then
                local screen = gui.AbsoluteSize
                tw.Goal = Vector2.new(
                    math.clamp(tw.Goal.X, 8, math.max(8, screen.X - W2 - 8)),
                    math.clamp(tw.Goal.Y, 8, math.max(8, screen.Y - H2 - 8))
                )
                tw.Pos = tw.Pos:Lerp(tw.Goal, 1 - math.exp(-dt * DragRate()))
                holder.Position = UDim2.fromOffset(tw.Pos.X, tw.Pos.Y)
                if k ~= tw.LastK then
                    tw.LastK = k
                    canvas.GroupTransparency = 1 - k
                    tStroke.Transparency = 1 - k
                    -- small rise instead of a UIScale zoom (zoom makes text look like it "grows")
                    canvas.Position = UDim2.fromOffset(0, (1 - k) * 10)
                    SetGlow(tGlow, k)
                end
                grad.Offset = Vector2.new((t * 0.55 % 3) - 1.5, 0)
            end
        end

        table.insert(toolWindows, tw)
        return tw
    end

    -------------------------------------------------
    -- TOOLS (dock buttons)
    -------------------------------------------------
    function Window:AddTool(def)
        local tw = def.Window or Window:CreateToolWindow({
            Title = def.Title or def.Name, Size = def.Size, NoScroll = def.NoScroll,
        })
        if def.Build then
            SafeCall(def.Build, tw)
        end

        -- Locked tools sit pinned at the top of the dock, cannot be hidden or removed
        -- (used by the built-in Links tool). They are excluded from the dock picker
        -- and ignore the saved dock layout.
        local tool: any = {Id = def.Id, Name = def.Name, Win = tw, Locked = def.Locked == true}
        tool.Enabled = tool.Locked and true or (savedDock[def.Id] ~= false)
        table.insert(Window.Tools, tool)
        Window.ToolById[def.Id] = tool

        local stroke = New("UIStroke", {
            Color = Theme.Accent, Thickness = 1, Transparency = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
        })
        local b = New("TextButton", {
            Size = UDim2.fromOffset(36, 36), BackgroundColor3 = Theme.Accent, BackgroundTransparency = 1,
            Text = "", AutoButtonColor = false,
            LayoutOrder = tool.Locked and 0 or #Window.Tools, Visible = tool.Enabled, Parent = dockList,
        }, { stroke })
        local mark = New("Frame", {
            Position = UDim2.new(1, -3, 0, 8), Size = UDim2.new(0, 2, 1, -16),
            BackgroundColor3 = Theme.Accent, BackgroundTransparency = 1, BorderSizePixel = 0, Parent = b,
        })
        local paintIcon = MakeIcon(b, def, 20)
        tool.Button = b

        local hover = false
        local function Paint()
            local on = tw.Target
            paintIcon(on and Theme.Accent or (hover and Theme.Text or Theme.Dim))
            Tween(mark, {BackgroundTransparency = on and 0 or 1}, 0.12)
            Tween(b, {BackgroundTransparency = (on or hover) and 0.9 or 1}, 0.12)
            Tween(stroke, {Transparency = hover and 0.5 or 1}, 0.12)
        end
        b.MouseEnter:Connect(function()
            hover = true
            Paint()
            ShowTip(tool.Name, b)
        end)
        b.MouseLeave:Connect(function()
            hover = false
            Paint()
            tip.Visible = false
        end)
        b.Activated:Connect(function()
            tw:Toggle()
        end)
        tw.OnToggle = Paint

        return tool
    end

    function Window:OpenTool(id)
        local tool = Window.ToolById[id]
        if tool then
            tool.Win:Open()
        end
    end

    -------------------------------------------------
    -- LINKS TOOL (locked advertisement, pinned at the top of the dock)
    -- Always contains the flashware GitHub link; developers add their own via
    -- cfg.Links = {{Text = "Discord", Url = "...", Icon = "github" | {"cat","name"} | "rbxassetid://..."}}.
    -- Clicking a link copies its URL to the clipboard. Cannot be hidden or removed.
    -------------------------------------------------
    local linkDefs = {{Text = "Discord", Url = "https://discord.gg/KdYUNwMnfT", Icon = "github"}}
    if type(cfg.Links) == "table" then
        for _, l in cfg.Links do
            if type(l) == "table" and l.Url then
                table.insert(linkDefs, {Text = tostring(l.Text or l.Url), Url = tostring(l.Url), Icon = l.Icon})
            end
        end
    end

    Window:AddTool({
        Id = "links",
        Name = "Links",
        Letter = "L",
        Icon = {"content", "link"},
        Size = UDim2.fromOffset(260, 74 + #linkDefs * 32),
        NoScroll = true,
        Locked = true,
        Build = function(tw)
            tw:SetTitle("Links")
            New("TextLabel", {
                Position = UDim2.fromOffset(2, 0), Size = UDim2.new(1, -4, 0, 14), BackgroundTransparency = 1,
                Text = "Click a link to copy its URL", TextColor3 = Theme.Dim, Font = Theme.Font, TextSize = 11,
                TextXAlignment = Enum.TextXAlignment.Left, Parent = tw.Body,
            })
            local y = 20
            for _, link in linkDefs do
                local rowStroke = Stroke()
                local row = New("TextButton", {
                    Position = UDim2.fromOffset(0, y), Size = UDim2.new(1, 0, 0, 28), BackgroundColor3 = Theme.Window,
                    BorderSizePixel = 0, Text = "", AutoButtonColor = false, Parent = tw.Body,
                }, { rowStroke })
                -- every icon is white-on-transparent and tinted with ImageColor3,
                -- so it follows the theme (and hover) like all other icons
                local icon = New("ImageLabel", {
                    Position = UDim2.fromOffset(8, 5), Size = UDim2.fromOffset(18, 18), BackgroundTransparency = 1,
                    Image = "", ImageColor3 = Theme.Sub, Parent = row,
                })
                local letter = New("TextLabel", {
                    Position = UDim2.fromOffset(8, 5), Size = UDim2.fromOffset(18, 18), BackgroundTransparency = 1,
                    Text = string.sub(link.Text, 1, 1), TextColor3 = Theme.Sub, Font = Theme.Font, TextSize = 13,
                    Visible = false, Parent = row,
                })
                if link.Icon == "github" then
                    LoadBrandIcon(icon, "github", function()
                        letter.Visible = true
                    end)
                elseif type(link.Icon) == "table" then
                    LoadIcon(icon, link.Icon[1], link.Icon[2], function()
                        letter.Visible = true
                    end)
                elseif type(link.Icon) == "string" then
                    icon.Image = link.Icon
                else
                    LoadIcon(icon, "content", "link", function()
                        letter.Visible = true
                    end)
                end
                New("TextLabel", {
                    Position = UDim2.fromOffset(34, 0), Size = UDim2.new(1, -42, 1, 0), BackgroundTransparency = 1,
                    Text = link.Text, TextColor3 = Theme.Text, Font = Theme.Font, TextSize = 13,
                    TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Parent = row,
                })
                row.MouseEnter:Connect(function()
                    Tween(row, {BackgroundColor3 = Theme.Panel}, 0.12)
                    Tween(rowStroke, {Color = Theme.Accent}, 0.12)
                    Tween(icon, {ImageColor3 = Theme.Accent}, 0.12)
                    Tween(letter, {TextColor3 = Theme.Accent}, 0.12)
                end)
                row.MouseLeave:Connect(function()
                    Tween(row, {BackgroundColor3 = Theme.Window}, 0.12)
                    Tween(rowStroke, {Color = Theme.Border}, 0.12)
                    Tween(icon, {ImageColor3 = Theme.Sub}, 0.12)
                    Tween(letter, {TextColor3 = Theme.Sub}, 0.12)
                end)
                row.Activated:Connect(function()
                    if CopyText(link.Url) then
                        Library:Notify({Title = "Link copied", Content = link.Url, Duration = 3, Type = "success"})
                    else
                        Library:Notify({Title = link.Text, Content = link.Url, Duration = 8})
                    end
                end)
                y = y + 32
            end
            -- resting row colors depend on hover state, so repaint them on theme change
            OnThemePaint(tw.Body, function()
                for _, r in tw.Body:GetChildren() do
                    if r:IsA("TextButton") then
                        r.BackgroundColor3 = Theme.Window
                    end
                end
            end)
        end,
    })

    if cfg.BuiltinTools ~= false then
        BuildPlayers(Window, ctx)
        BuildUniversal(Window, ctx)
        BuildKeybinds(Window, ctx)
        BuildDraw(Window, ctx)
    end
    BuildSettings(Window, ctx)

    -------------------------------------------------
    -- ANIMATION LOOP
    -------------------------------------------------
    ctx.Bind(RunService.RenderStepped, function(rawDt)
        local dt = math.min(rawDt, 0.1)
        local t = os.clock() - t0

        -- fast intro / outro (~0.3s in, ~0.18s out)
        introP = introP + math.clamp((shown and 1 or 0) - introP, -dt / (closing and 0.5 or 0.18), dt / 0.3)
        if closing and introP <= 0 then
            gui:Destroy()
            return
        end
        local e = 1 - (1 - introP) ^ 3
        menuActive = introP > 0.001
        root.Visible = menuActive
        modal.Modal = menuActive and not calibrating

        -- a dropdown / color picker never outlives the window it belongs to (hidden, collapsed or closed)
        local openPop = ctx.Popup
        if openPop and openPop.Anchor then
            local o = openPop.Anchor
            local hidden = e < 0.5
            while o and o ~= gui and not hidden do
                if o:IsA("GuiObject") and not o.Visible then
                    hidden = true
                end
                o = o.Parent
            end
            if hidden then
                ctx.ClosePopup()
            end
        end

        -- smoothed collapse of the tab frame (left) and the dock (right)
        local k = 1 - math.exp(-dt * 11)
        tabsP = tabsP + (tabsTarget - tabsP) * k
        if math.abs(tabsTarget - tabsP) < 0.001 then
            tabsP = tabsTarget
        end
        dockP = dockP + (dockTarget - dockP) * k
        if math.abs(dockTarget - dockP) < 0.001 then
            dockP = dockTarget
        end
        -- first-load override: main window first, then tabs & dock expand smoothly
        if loadActive then
            if not shown then
                loadActive = false -- hidden mid-load: fall back to the normal outro
            else
                local lt = os.clock() - loadT0
                local function Smooth(x)
                    x = math.clamp(x, 0, 1)
                    return x * x * (3 - 2 * x)
                end
                tabsP = Smooth((lt - 0.3) / 0.55)
                dockP = Smooth((lt - 0.45) / 0.55)
                if lt >= 1.35 then
                    loadActive = false
                end
            end
        end
        local p, dp = tabsP, dockP
        local a = p * p * (3 - 2 * p)
        local da = dp * dp * (3 - 2 * dp)

        -- expandable profile card (grows upward, Unload button stays right above it)
        local profGoal = profOpen and 1 or 0
        profP = profP + (profGoal - profP) * k
        if math.abs(profGoal - profP) < 0.001 then
            profP = profGoal
        end
        if profP ~= lastProfP then
            lastProfP = profP
            local ph = PROF_H + INFO_H * profP
            profileCard.Size = UDim2.new(1, -20, 0, ph)
            chev.Rotation = 180 * (1 - profP)
        end

        -- eased window dragging, kept on screen (the goal is clamped, so the window eases to a stop at the edge)
        local screen = gui.AbsoluteSize
        local visL = (1 - p) * OFFSET
        local visR = Lerp(OFFSET + MAIN_W, ROOT_W, dp)
        local minX = 8 - screen.X / 2 + ROOT_W / 2 - visL
        local maxX = screen.X / 2 - 8 + ROOT_W / 2 - visR
        local minY = 8 - screen.Y / 2 + H / 2
        local maxY = screen.Y / 2 - 30 - H / 2 -- extra room at the bottom for the info bar
        if minX > maxX then
            minX, maxX = (minX + maxX) / 2, (minX + maxX) / 2
        end
        if minY > maxY then
            minY, maxY = (minY + maxY) / 2, (minY + maxY) / 2
        end
        rootGoal = Vector2.new(math.clamp(rootGoal.X, minX, maxX), math.clamp(rootGoal.Y, minY, maxY))
        rootOff = rootOff:Lerp(rootGoal, 1 - math.exp(-dt * DragRate()))
        root.Position = UDim2.new(0.5, rootOff.X, 0.5, rootOff.Y)

        if e ~= lastE then
            lastE = e
            -- slide + fade only: a UIScale zoom makes every text visibly "grow" into place
            stage.Position = UDim2.new(0.5, 0, 0.5, (1 - e) * 12)
            SetGlow(glow, e)
        end

        tabHolder.Position = UDim2.fromOffset((1 - p) * OFFSET, 0)
        tabHolder.Visible = p > 0.004
        tabCanvas.GroupTransparency = 1 - e * a
        tabStroke.Transparency = 1 - e * a

        dockHolder.Position = UDim2.fromOffset(DOCK_X - (1 - dp) * (DOCK_W + GAP), 0)
        dockHolder.Visible = dp > 0.004
        dockCanvas.GroupTransparency = 1 - e * da
        dockStroke.Transparency = 1 - e * da
        if dp < 0.6 then
            tip.Visible = false
        end

        mainCanvas.GroupTransparency = 1 - e
        mainStroke.Transparency = 1 - e

        -- first-load: solid gray panels that settle into the real menu colors at the end
        if loadActive then
            local lt = os.clock() - loadT0
            local cc = loadColor:Lerp(Theme.Window, math.clamp((lt - 1.0) / 0.35, 0, 1))
            mainCanvas.BackgroundColor3 = cc
            tabCanvas.BackgroundColor3 = cc
            dockCanvas.BackgroundColor3 = cc
            mainCanvas.GroupTransparency = 1 - math.clamp(lt / 0.22, 0, 1)
            mainStroke.Transparency = mainCanvas.GroupTransparency
        end

        -- static glow hugging the outer edges of whatever is visible
        local left = (1 - p) * OFFSET
        local right = Lerp(OFFSET + MAIN_W, ROOT_W, dp)
        local glowKey = p * 1000 + dp
        if glowKey ~= lastGlowKey then
            lastGlowKey = glowKey
            LayoutGlow(glow, left, right - left, H)
        end

        -- shadow over the menu while a tool window is open
        local anyOpen = false
        for _, tw in toolWindows do
            if tw.Target then
                anyOpen = true
                break
            end
        end
        if Library.Settings.NoPopupShadow then
            anyOpen = false
        end
        dimA = dimA + ((anyOpen and 1 or 0) - dimA) * (1 - math.exp(-dt * 14))
        dimmer.Visible = dimA > 0.003 and e > 0.003
        if dimmer.Visible then
            dimmer.Position = UDim2.fromOffset(left, 0)
            dimmer.Size = UDim2.fromOffset(right - left, H)
            dimmer.BackgroundTransparency = 1 - 0.4 * dimA * e
        end

-- tabs title (with its subtitle) lives inside the tabs window; the main title (with its
-- own subtitle) fades in when the tabs collapse — subtitle rides the title's Place call
        tabsTitle.Place(14, 8, 1)
        mainTitle.Place(MAIN_CENTER - mainTitle.Width() / 2, Lerp(TITLE_HIDDEN_Y, TITLE_HIDDEN_Y + 4, a), e * (1 - a))

        -- profile info (fps / ping / region), refreshed twice a second while the card is open
        fpsFrames = fpsFrames + 1
        fpsTime = fpsTime + rawDt
        if fpsTime >= 0.5 then
            local fps = fpsFrames / fpsTime
            fpsFrames, fpsTime = 0, 0
            if profOpen then
                local ping = GetPing()
                infoVals.FPS.Text = tostring(math.floor(fps + 0.5))
                infoVals.Ping.Text = ping and (math.floor(ping + 0.5) .. " ms") or "--"
            end
        end

        -- collapse lines
        tabPill.Update(dt, Lerp(OFFSET - 10, -10, p), H / 2, e, t)
        dockPill.Update(dt, Lerp(OFFSET + MAIN_W + 10, DOCK_X + DOCK_W + 10, dp), H / 2, e, t)

        -- sweeping light on the accent lines and the title
        tabGrad.Offset = Vector2.new(((t * 0.55 + 1.1) % 3) - 1.5, 0)
        dockGrad.Offset = Vector2.new(((t * 0.55 + 2.2) % 3) - 1.5, 0)
        mainGrad.Offset = Vector2.new((t * 0.55 % 3) - 1.5, 0)
        tabsTitle.Grad.Offset = Vector2.new((t * 0.45 % 3) - 1.5, 0)
        mainTitle.Grad.Offset = Vector2.new((t * 0.45 % 3) - 1.5, 0)

        -- cursor spotlight on the main frame + the custom cursor itself
        local mouse = ctx.Mouse()
        local rel = mouse - mainCanvas.AbsolutePosition
        local size = mainCanvas.AbsoluteSize
        local inside = rel.X >= 0 and rel.Y >= 0 and rel.X <= size.X and rel.Y <= size.Y
        local glowOn = inside and not Library.Settings.NoCursorGlow
        spotA = spotA + ((glowOn and 1 or 0) - spotA) * (1 - math.exp(-dt * 6))
        spotPos = spotPos:Lerp(rel, 1 - math.exp(-dt * 14))
        spotHolder.Position = UDim2.fromOffset(spotPos.X, spotPos.Y)
        local spotT = 1 - 0.017 * spotA * e
        if spotT ~= lastSpotT then
            lastSpotT = spotT
            for _, c in spot do
                c.BackgroundTransparency = spotT
            end
        end


        for _, tw in toolWindows do
            tw.Step(dt, e, t)
        end
    end)

    gui.Destroying:Connect(function()
        ctx.ClosePopup()
        for _, f in hooks do
            pcall(f)
        end
        for _, c in conns do
            pcall(function()
                c:Disconnect()
            end)
        end
        DestroyNotify()
        if wipeFiles then
            pcall(function()
                if delfolder and isfolder and isfolder(NAME) then
                    delfolder(NAME)
                end
            end)
        end
        table.clear(Library.Flags)
        table.clear(Library._hooks)
        if Library.CurrentWindow == Window then
            Library.CurrentWindow = nil
        end
        if ENV.flashware_unload == Window._reload then
            ENV.flashware_unload = nil
        end
    end)

    Window._reload = function()
        Window:Unload(true, true)
    end
    ENV.flashware_unload = Window._reload

    -------------------------------------------------
    -- TABS
    -------------------------------------------------
    -------------------------------------------------
    -- CONFIGURATION (every element created with a Flag is saved and restored)
    -------------------------------------------------
    local CFG_ROOT = NAME .. "_configs"
    local loadingConfig, saveQueued = false, false

    local function CfgPath()
        local s = cfg.ConfigurationSaving
        local folder = (s and s.FolderName) or CFG_ROOT
        local file = ((s and s.FileName) or "config") .. ".json"
        return folder, folder .. "/" .. file
    end

    local function Encode(v)
        if typeof(v) == "Color3" then
            return {__t = "Color3", r = v.R, g = v.G, b = v.B}
        end
        return v
    end

    local function Decode(v)
        if type(v) == "table" and v.__t == "Color3" then
            return Color3.new(v.r, v.g, v.b)
        end
        return v
    end

    function Window:SaveConfiguration()
        if not HAS_FS then
            return false
        end
        local data = {}
        for flag, obj in Library.Flags do
            data[flag] = Encode(obj.CurrentValue)
        end
        local folder, path = CfgPath()
        return pcall(function()
            if not isfolder(folder) then
                makefolder(folder)
            end
            writefile(path, HttpService:JSONEncode(data))
        end)
    end

    function Window:LoadConfiguration()
        if not HAS_FS then
            return false
        end
        local _, path = CfgPath()
        local ok, data = pcall(function()
            if isfile(path) then
                return HttpService:JSONDecode(readfile(path))
            end
            return nil
        end)
        if not ok or type(data) ~= "table" then
            return false
        end
        loadingConfig = true
        for flag, v in data do
            local obj = Library.Flags[flag]
            if obj then
                SafeCall(function()
                    obj:Set(Decode(v))
                end)
            end
        end
        loadingConfig = false
        return true
    end

    -- called by every flagged element when its value changes (saves 0.6s after the last change)
    function Window._Changed()
        local s = cfg.ConfigurationSaving
        if loadingConfig or saveQueued or not (s and s.Enabled) then
            return
        end
        saveQueued = true
        task.delay(0.6, function()
            saveQueued = false
            Window:SaveConfiguration()
        end)
    end

    local active

    local function Select(tab)
        if active == tab then
            return
        end
        local prev = active
        active = tab

        for _, tb in Window.Tabs do
            local on = tb == tab
            Tween(tb.Label, {
                TextColor3 = on and Theme.Accent or Theme.Dim,
                Position = UDim2.fromOffset(on and 18 or 16, 0),
            }, 0.2)
        end

        local y = (tab.Index - 1) * 32
        if prev then
            Tween(selector, {Position = UDim2.fromOffset(0, y)}, 0.35, Enum.EasingStyle.Quint)
        else
            selector.Position = UDim2.fromOffset(0, y)
            selector.Visible = true
        end

        if prev then
            local old = prev.Page
            Tween(old, {GroupTransparency = 1}, 0.12)
            task.delay(0.13, function()
                if active ~= prev then
                    old.Visible = false
                end
            end)
        end
        local pg = tab.Page
        pg.Visible = true
        if prev then
            pg.GroupTransparency = 1
            pg.Position = UDim2.fromOffset(0, 10)
            Tween(pg, {GroupTransparency = 0, Position = UDim2.fromOffset(0, 0)}, 0.35, Enum.EasingStyle.Quint)
        else
            pg.GroupTransparency = 0
        end
    end

    tabCanvas.InputChanged:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.MouseWheel and active then
            local nextTab = Window.Tabs[active.Index - (i.Position.Z > 0 and 1 or -1)]
            if nextTab then
                Select(nextTab)
            end
        end
    end)

    function Window:AddTab(name)
        local index = #Window.Tabs + 1

        local btn = New("TextButton", {
            Size = UDim2.new(1, 0, 0, 30), Position = UDim2.fromOffset(0, (index - 1) * 32),
            BackgroundTransparency = 1, Text = "", AutoButtonColor = false, ZIndex = 3, Parent = tabList,
        })
        local label = New("TextLabel", {
            Position = UDim2.fromOffset(16, 0), Size = UDim2.new(1, -16, 1, 0),
            BackgroundTransparency = 1, Text = name, TextColor3 = Theme.Dim,
            Font = Theme.Font, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 3, Parent = btn,
        })

        local page = New("CanvasGroup", {
            Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = panel,
        })

        local function Column(x)
            local wrap = New("Frame", {
                Position = UDim2.new(x, x == 0 and 10 or 5, 0, 0), Size = UDim2.new(0.5, -15, 1, 0),
                BackgroundTransparency = 1, Parent = page,
            })
            local sf = New("ScrollingFrame", {
                Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0,
                CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
                Parent = wrap,
            }, {
                New("UIListLayout", {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 14)}),
                -- 2px side padding so the outline of every section box is fully visible
                New("UIPadding", {
                    PaddingTop = UDim.new(0, 12), PaddingBottom = UDim.new(0, 8),
                    PaddingLeft = UDim.new(0, 2), PaddingRight = UDim.new(0, 2),
                }),
            })
            -- custom scrollbar + fade veils that only show when there is room to scroll
            NiceScroll(sf, wrap, ctx, {Veil = true})
            return sf
        end
        local left, right = Column(0), Column(0.5)

        local Tab: any = {Page = page, Label = label, Index = index}
        function Tab:AddLeftGroupbox(titleText)
            return CreateGroupbox(left, titleText, ctx)
        end
        function Tab:AddRightGroupbox(titleText)
            return CreateGroupbox(right, titleText, ctx)
        end

        -------------------------------------------------
        -- Wrapper API: each section is an outlined box (columns alternate),
        -- elements go into the latest section. Elements with a Flag are saved in configs.
        -------------------------------------------------
        local currentSection, nextRight = nil, false
        local function NewSection(titleText)
            local g
            if nextRight then
                g = Tab:AddRightGroupbox(titleText)
            else
                g = Tab:AddLeftGroupbox(titleText)
            end
            nextRight = not nextRight
            currentSection = g
            return g
        end
        local function Cur()
            return currentSection or NewSection("General")
        end

        -- gives a wrapped element .CurrentValue, :Set() and an entry in Library.Flags
        local function Track(flag, obj, current)
            obj.CurrentValue = current
            if not obj.Set then
                function obj:Set(v)
                    obj:SetValue(v)
                end
            end
            if flag then
                obj.Flag = flag
                Library.Flags[flag] = obj
            end
            return obj
        end

        function Tab:CreateSection(titleText)
            return NewSection(titleText or "Section")
        end

        function Tab:CreateDivider()
            return Cur():AddDivider()
        end

        function Tab:CreateLabel(text)
            local lbl = Cur():AddLabel(text)
            return {
                Label = lbl,
                Set = function(_, t)
                    lbl.Text = t
                end,
            }
        end

        function Tab:CreateParagraph(o)
            return Cur():AddParagraph(o.Title, o.Content)
        end

        function Tab:CreateButton(o)
            return Cur():AddButton(o.Name, o.Callback)
        end

        function Tab:CreateToggle(o)
            local obj
            obj = Cur():AddToggle(o.Flag or o.Name, {
                Text = o.Name, Default = o.CurrentValue, Dependency = o.Dependency,
                Callback = function(v)
                    obj.CurrentValue = v
                    if o.Callback then
                        SafeCall(o.Callback, v)
                    end
                    Window._Changed()
                end,
            })
            return Track(o.Flag, obj, obj.Value)
        end

        function Tab:CreateSlider(o)
            local inc = o.Increment or 1
            local rounding = 0
            if inc < 1 then
                rounding = math.max(0, math.ceil(-math.log10(inc) - 1e-9))
            end
            local obj
            obj = Cur():AddSlider(o.Flag or o.Name, {
                Text = o.Name, Min = o.Range[1], Max = o.Range[2], Default = o.CurrentValue, Dependency = o.Dependency,
                Increment = inc, Rounding = rounding, Suffix = o.Suffix and (" " .. o.Suffix) or nil,
                Callback = function(v)
                    obj.CurrentValue = v
                    if o.Callback then
                        SafeCall(o.Callback, v)
                    end
                    Window._Changed()
                end,
            })
            return Track(o.Flag, obj, obj.Value)
        end

        -- CurrentOption / callback value are always lists
        function Tab:CreateDropdown(o)
            local multi = o.MultipleOptions == true
            local function ToList(v)
                local list = {}
                if multi then
                    for _, opt in o.Options do
                        if v[opt] then
                            table.insert(list, opt)
                        end
                    end
                elseif v ~= nil then
                    list = {v}
                end
                return list
            end
            local default = o.CurrentOption
            if type(default) == "table" and not multi then
                default = default[1]
            end
            local obj
            obj = Cur():AddDropdown(o.Flag or o.Name, {
                Text = o.Name, Values = o.Options, Multi = multi, Default = default, Dependency = o.Dependency,
                Callback = function(v)
                    local list = ToList(v)
                    obj.CurrentOption = list
                    obj.CurrentValue = list
                    if o.Callback then
                        SafeCall(o.Callback, list)
                    end
                    Window._Changed()
                end,
            })
            function obj:Set(v)
                if multi then
                    obj:SetValue(type(v) == "table" and v or {v})
                else
                    obj:SetValue(type(v) == "table" and v[1] or v)
                end
            end
            local list = ToList(obj.Value)
            obj.CurrentOption = list
            return Track(o.Flag, obj, list)
        end

        function Tab:CreateInput(o)
            local obj
            obj = Cur():AddInput(o.Flag or o.Name, {
                Text = o.Name, Placeholder = o.PlaceholderText, Default = o.CurrentValue, Dependency = o.Dependency,
                Callback = function(text)
                    obj.CurrentValue = text
                    if o.Callback then
                        SafeCall(o.Callback, text)
                    end
                    if o.RemoveTextAfterFocusLost then
                        obj:SetValue("")
                    end
                    Window._Changed()
                end,
            })
            function obj:Set(text)
                obj:SetValue(text)
                obj.CurrentValue = text
                if o.Callback then
                    SafeCall(o.Callback, text)
                end
            end
            return Track(o.Flag, obj, obj.Value)
        end

        -- Callback runs when the key is pressed; HoldToInteract is not supported
        function Tab:CreateKeybind(o)
            local kb
            kb = Cur():AddKeybind(o.Flag or o.Name, {
                Text = o.Name, Default = o.CurrentKeybind, Dependency = o.Dependency,
                Callback = function()
                    if o.Callback then
                        SafeCall(o.Callback, kb.Key and kb.Key.Name)
                    end
                end,
            })
            kb:OnChanged(function()
                kb.CurrentValue = kb.Key and kb.Key.Name
                Window._Changed()
            end)
            function kb:Set(name)
                kb:SetKey(ResolveKey(name))
            end
            return Track(o.Flag, kb, kb.Key and kb.Key.Name)
        end

        function Tab:CreateColorPicker(o)
            local obj
            obj = Cur():AddColorPicker(o.Flag or o.Name, {
                Text = o.Name, Default = o.Color, Dependency = o.Dependency,
                Callback = function(c)
                    obj.CurrentValue = c
                    if o.Callback then
                        SafeCall(o.Callback, c)
                    end
                    Window._Changed()
                end,
            })
            return Track(o.Flag, obj, obj.Value)
        end

        btn.MouseEnter:Connect(function()
            if active ~= Tab then
                Tween(label, {TextColor3 = Theme.Text, Position = UDim2.fromOffset(19, 0)}, 0.15)
            end
        end)
        btn.MouseLeave:Connect(function()
            if active ~= Tab then
                Tween(label, {TextColor3 = Theme.Dim, Position = UDim2.fromOffset(16, 0)}, 0.15)
            end
        end)
        btn.Activated:Connect(function()
            Select(Tab)
        end)

        table.insert(Window.Tabs, Tab)
        if #Window.Tabs == 1 then
            Select(Tab)
        end
        return Tab
    end

    function Window:CreateTab(name)
        return Window:AddTab(name)
    end

    -------------------------------------------------
    -- FLASHWARE HUD WIDGETS (on-screen overlays, separate ScreenGui so they
    -- are never clipped by the window). Added for the Flashware script.
    -------------------------------------------------
    local hudGui = nil
    local function HUD()
        if hudGui and hudGui.Parent then
            return hudGui
        end
        hudGui = NewScreenGui(NAME .. "_hud", 999997, parent)
        ctx.OnDestroy(function()
            pcall(function()
                hudGui:Destroy()
            end)
        end)
        return hudGui
    end

    -- Window:CreateHotkeys({{name = "Fly", key = "F"}, ...}) - bottom-left keybind legend
    function Window:CreateHotkeys(list)
        local g = HUD()
        local box = New("Frame", {
            AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 14, 1, -14),
            Size = UDim2.new(0, 170, 0, 0), AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, Parent = g,
        }, {
            New("UICorner", {CornerRadius = UDim.new(0, 9)}),
            Stroke(),
            New("UIPadding", {
                PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 10),
                PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12),
            }),
            New("UIListLayout", {SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6)}),
        })
        New("TextLabel", {
            BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 14), LayoutOrder = 0, Parent = box,
            Font = Theme.Font, TextSize = 11, TextColor3 = Theme.Sub,
            TextXAlignment = Enum.TextXAlignment.Left, Text = "HOTKEYS",
        })
        for i, hk in ipairs(list or {}) do
            local r = New("Frame", {BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16), LayoutOrder = i, Parent = box})
            New("TextLabel", {
                BackgroundTransparency = 1, Size = UDim2.new(1, -56, 1, 0), Parent = r,
                Font = Theme.Font, TextSize = 12, TextColor3 = Theme.Text,
                TextXAlignment = Enum.TextXAlignment.Left, Text = tostring(hk.name),
            })
            New("TextLabel", {
                AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0),
                Size = UDim2.new(0, 54, 0, 15), BackgroundColor3 = Theme.ElementCard, Parent = r,
                Font = Theme.Font, TextSize = 11, TextColor3 = Theme.Accent, Text = tostring(hk.key),
            }, {New("UICorner", {CornerRadius = UDim.new(0, 4)})})
        end
        return {_box = box}
    end

    -- Window:CreateStats({{name = "Speed", value = "0"}, ...}) :Set(name, value) - top-center chip bar
    function Window:CreateStats(list)
        local g = HUD()
        local bar = New("Frame", {
            AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 14),
            Size = UDim2.new(0, 0, 0, 34), AutomaticSize = Enum.AutomaticSize.X,
            BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, Parent = g,
        }, {
            New("UICorner", {CornerRadius = UDim.new(0, 9)}),
            Stroke(),
            New("UIPadding", {PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12)}),
            New("UIListLayout", {
                FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6),
                VerticalAlignment = Enum.VerticalAlignment.Center,
            }),
        })
        local map = {}
        local total = #list
        for i, st in ipairs(list or {}) do
            local chip = New("Frame", {
                BackgroundTransparency = 1, Size = UDim2.new(0, 0, 1, 0),
                AutomaticSize = Enum.AutomaticSize.X, LayoutOrder = i * 2, Parent = bar,
            }, {
                New("UIListLayout", {
                    FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 5),
                    VerticalAlignment = Enum.VerticalAlignment.Center,
                }),
            })
            New("TextLabel", {
                BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0),
                LayoutOrder = 1, Parent = chip, Font = Theme.Font, TextSize = 12, TextColor3 = Theme.Dim,
                Text = tostring(st.name) .. ":",
            })
            local v = New("TextLabel", {
                BackgroundTransparency = 1, AutomaticSize = Enum.AutomaticSize.X, Size = UDim2.new(0, 0, 1, 0),
                LayoutOrder = 2, Parent = chip, Font = Theme.Font, TextSize = 12, TextColor3 = Theme.Text,
                Text = tostring(st.value),
            })
            map[st.name] = v
            if i < total then
                New("Frame", {
                    Size = UDim2.new(0, 1, 0, 16), BackgroundColor3 = Theme.Border, BorderSizePixel = 0,
                    LayoutOrder = i * 2 + 1, Parent = bar,
                })
            end
        end
        local obj = {}
        function obj:Set(name, value)
            if map[name] then
                map[name].Text = tostring(value)
            end
        end
        return obj
    end

    -- Window:CreateVelocityGraph() :Set(speed) - bottom-right rolling bar graph
    function Window:CreateVelocityGraph()
        local g = HUD()
        local box = New("Frame", {
            AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -14, 1, -14),
            Size = UDim2.fromOffset(176, 76), BackgroundColor3 = Theme.Panel, BorderSizePixel = 0, Parent = g,
        }, {
            New("UICorner", {CornerRadius = UDim.new(0, 9)}),
            Stroke(),
            New("UIPadding", {
                PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8),
                PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10),
            }),
        })
        New("TextLabel", {
            BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 12), Parent = box,
            Font = Theme.Font, TextSize = 11, TextColor3 = Theme.Sub,
            TextXAlignment = Enum.TextXAlignment.Left, Text = "VELOCITY",
        })
        local plot = New("Frame", {
            BackgroundTransparency = 1, Position = UDim2.new(0, 0, 0, 16), Size = UDim2.new(1, 0, 1, -16),
            ClipsDescendants = true, Parent = box,
        }, {
            New("UIListLayout", {
                FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 1),
                VerticalAlignment = Enum.VerticalAlignment.Bottom,
            }),
        })
        local N = 32
        local bars, vals = {}, {}
        for i = 1, N do
            vals[i] = 0
            local b = New("Frame", {
                Size = UDim2.new(1 / N, -1, 0, 1), BackgroundColor3 = Theme.Accent, BorderSizePixel = 0,
                LayoutOrder = i, Parent = plot,
            }, {New("UICorner", {CornerRadius = UDim.new(0, 1)})})
            bars[i] = b
        end
        local maxV = 1
        local obj = {}
        function obj:Set(speed)
            speed = tonumber(speed) or 0
            table.remove(vals, 1)
            vals[N] = speed
            maxV = math.max(maxV * 0.98, 1)
            for i = 1, N do
                if vals[i] > maxV then
                    maxV = vals[i]
                end
            end
            for i = 1, N do
                local a = math.clamp(vals[i] / maxV, 0, 1)
                bars[i].Size = UDim2.new(1 / N, -1, a, 0)
            end
        end
        return obj
    end

    return Window
end

-------------------------------------------------
-- PUBLIC API
-------------------------------------------------
function Library:LoadConfiguration()
    local w = Library.CurrentWindow
    if w then
        return w:LoadConfiguration()
    end
    return false
end

function Library:Destroy()
    local w = Library.CurrentWindow
    if w then
        w:Unload(true, true)
    end
end

return Library
