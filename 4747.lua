--[[============================================================
  Roblox 透视 / ESP —— 手机执行器版
  适配：Delta / Arceus X / Fluxus / Hydrogen / Cryptic / Ronix
        (Android、iOS 越狱；PC 端 Krnl / Fluxus 同样可用)
  渲染：优先 Drawing API（不创建任何 Instance，最难被扫到）
        无 Drawing 时自动降级 ScreenGui + Frame
  UI  ：左下悬浮球，可拖动；轻点展开设置面板
  纯客户端渲染，不写角色、不发远程，服务端无法从状态上分辨
============================================================]]--

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UIS              = game:GetService("UserInputService")
local LP               = Players.LocalPlayer

-- 重复执行先卸载旧实例
if getgenv and getgenv().ESP_Unload then pcall(getgenv().ESP_Unload) end

--============================== 配置 ==============================
local CFG = {
    Enabled     = true,    -- 总开关
    Box         = true,    -- 方框
    Name        = true,    -- 名字
    Health      = true,    -- 血条
    Distance    = true,    -- 距离
    Tracer      = false,   -- 屏幕底部到目标的射线
    Skeleton    = false,   -- 骨骼
    TeamCheck   = true,    -- 过滤队友
    VisCheck    = false,   -- 可见性射线（穿墙变色，开销大）
    MaxDistance = 1500,    -- 最大距离（studs）
    FPS         = 30,      -- 刷新率，手机建议 20~30
    Invasion    = true,    -- 入侵小游戏功能开关
}

--========================= 入侵功能回调 =========================
-- 将原入侵.lua 的独立设置界面并入 ESP 面板；只保留一个 ScreenGui。
local ATM = {
    Enabled = CFG.Invasion,
    Delay = 0.5,
    Original = nil,
    Hooked = false,
    Status = "未初始化",
}

local function installATMHook()
    if ATM.Hooked then return true end
    if not hookfunction or not getcallbackvalue then
        ATM.Status = "执行器缺少 hookfunction / getcallbackvalue"
        return false
    end

    local remote
    local okRemote = pcall(function()
        remote = game:GetService("ReplicatedStorage").Remote.PlayerFunc
    end)
    if not okRemote or not remote then
        ATM.Status = "未找到 PlayerFunc"
        return false
    end

    local okCallback, callback = pcall(getcallbackvalue, remote, "OnClientInvoke")
    if not okCallback or type(callback) ~= "function" then
        ATM.Status = "未取得 OnClientInvoke 回调"
        return false
    end

    local okHook, original = pcall(function()
        return hookfunction(callback, function(name, ...)
            if ATM.Enabled and name == "hackingMinigame" then
                local delayValue = math.clamp(tonumber(ATM.Delay) or 0, 0, 60)
                if delayValue > 0 then task.wait(delayValue) end
                return true
            end
            return ATM.Original(name, ...)
        end)
    end)
    if not okHook or type(original) ~= "function" then
        ATM.Status = "回调 Hook 失败"
        return false
    end

    ATM.Original = original
    ATM.Hooked = true
    ATM.Status = "已就绪"
    return true
end

installATMHook()

local C_VIS      = Color3.fromRGB(0, 255, 140)    -- 可见 / 默认
local C_HID      = Color3.fromRGB(255, 60, 60)    -- 不可见
local C_OUTLINE  = Color3.fromRGB(0, 0, 0)
local C_WHITE    = Color3.fromRGB(255, 255, 255)

local BONES_R15 = {
    {"Head","UpperTorso"},{"UpperTorso","LowerTorso"},
    {"UpperTorso","LeftUpperArm"},{"LeftUpperArm","LeftLowerArm"},{"LeftLowerArm","LeftHand"},
    {"UpperTorso","RightUpperArm"},{"RightUpperArm","RightLowerArm"},{"RightLowerArm","RightHand"},
    {"LowerTorso","LeftUpperLeg"},{"LeftUpperLeg","LeftLowerLeg"},{"LeftLowerLeg","LeftFoot"},
    {"LowerTorso","RightUpperLeg"},{"RightUpperLeg","RightLowerLeg"},{"RightLowerLeg","RightFoot"},
}
local BONES_R6 = {
    {"Head","Torso"},{"Torso","Left Arm"},{"Torso","Right Arm"},
    {"Torso","Left Leg"},{"Torso","Right Leg"},
}

--========================== 渲染适配层 ============================
local HAS_DRAWING = false
pcall(function()
    local s = Drawing.new("Square")
    s:Remove()
    HAS_DRAWING = true
end)

local Canvas = nil   -- 无 Drawing 时的父容器
if not HAS_DRAWING then
    local parent = nil
    pcall(function() parent = gethui() end)
    if not parent then
        local ok, cg = pcall(function() return game:GetService("CoreGui") end)
        parent = (ok and cg) or LP:WaitForChild("PlayerGui")
    end
    local sg = Instance.new("ScreenGui")
    sg.Name = "c_" .. tostring(math.random(100000, 999999))
    sg.ResetOnSpawn = false
    sg.IgnoreGuiInset = true
    sg.DisplayOrder = 999998
    pcall(function()
        if syn and syn.protect_gui then syn.protect_gui(sg) end
        if protectgui then protectgui(sg) end
    end)
    sg.Parent = parent
    Canvas = sg
end

-- 矩形：filled=false 为空心框
local function makeRect(filled, thickness)
    if HAS_DRAWING then
        local d = Drawing.new("Square")
        d.Thickness = thickness or 1
        d.Filled = filled
        d.Transparency = 1
        d.Visible = false
        return {
            set = function(x, y, w, h, color, vis, trans)
                d.Position = Vector2.new(x, y)
                d.Size = Vector2.new(w, h)
                d.Color = color
                d.Transparency = trans or 1
                d.Visible = vis
            end,
            remove = function() pcall(function() d:Remove() end) end,
        }
    end
    local f = Instance.new("Frame")
    f.BorderSizePixel = 0
    f.BackgroundColor3 = C_WHITE
    f.BackgroundTransparency = filled and 0.6 or 1
    f.Visible = false
    local stroke = nil
    if not filled then
        stroke = Instance.new("UIStroke")
        stroke.Thickness = thickness or 1
        stroke.Color = C_WHITE
        stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
        stroke.Parent = f
    end
    f.Parent = Canvas
    return {
        set = function(x, y, w, h, color, vis, trans)
            f.Position = UDim2.fromOffset(math.floor(x), math.floor(y))
            f.Size = UDim2.fromOffset(math.max(0, math.floor(w)), math.max(0, math.floor(h)))
            if filled then
                f.BackgroundColor3 = color
                f.BackgroundTransparency = trans or 0.6
            else
                stroke.Color = color
            end
            f.Visible = vis
        end,
        remove = function() f:Destroy() end,
    }
end

-- 文字：x 传入的是水平中心
local function makeText(size)
    if HAS_DRAWING then
        local t = Drawing.new("Text")
        t.Size = size
        -- 不同执行器的 Text 属性支持有差异，逐个 pcall 赋值
        pcall(function() t.Center = true end)
        pcall(function() t.Outline = true end)
        pcall(function() t.OutlineColor = C_OUTLINE end)
        t.Visible = false
        return {
            set = function(text, x, y, color, vis)
                t.Text = text
                t.Position = Vector2.new(x, y)
                t.Color = color
                t.Visible = vis
            end,
            remove = function() pcall(function() t:Remove() end) end,
        }
    end
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency = 1
    l.Font = Enum.Font.GothamBold
    l.TextSize = size
    l.TextColor3 = C_WHITE
    l.TextStrokeTransparency = 0
    l.TextStrokeColor3 = C_OUTLINE
    l.AnchorPoint = Vector2.new(0.5, 0)
    l.Size = UDim2.fromOffset(220, size + 6)
    l.TextXAlignment = Enum.TextXAlignment.Center
    l.Visible = false
    l.Parent = Canvas
    return {
        set = function(text, x, y, color, vis)
            l.Text = text
            l.Position = UDim2.fromOffset(math.floor(x), math.floor(y))
            l.TextColor3 = color
            l.Visible = vis
        end,
        remove = function() l:Destroy() end,
    }
end

local function makeLine(thickness)
    if HAS_DRAWING then
        local d = Drawing.new("Line")
        d.Thickness = thickness or 1
        d.Transparency = 0.85
        d.Visible = false
        return {
            set = function(x1, y1, x2, y2, color, vis)
                d.From = Vector2.new(x1, y1)
                d.To = Vector2.new(x2, y2)
                d.Color = color
                d.Visible = vis
            end,
            remove = function() pcall(function() d:Remove() end) end,
        }
    end
    local f = Instance.new("Frame")
    f.BorderSizePixel = 0
    f.BackgroundColor3 = C_WHITE
    f.Visible = false
    f.Parent = Canvas
    return {
        set = function(x1, y1, x2, y2, color, vis)
            local dx, dy = x2 - x1, y2 - y1
            local len = math.sqrt(dx * dx + dy * dy)
            f.AnchorPoint = Vector2.new(0, 0.5)
            f.Position = UDim2.fromOffset(math.floor(x1), math.floor(y1))
            f.Size = UDim2.fromOffset(math.floor(len), thickness or 1)
            f.Rotation = math.deg(math.atan2(dy, dx))
            f.BackgroundColor3 = color
            f.Visible = vis
        end,
        remove = function() f:Destroy() end,
    }
end

--============================ 对象池 =============================
local OBJ = {}

local function newObj()
    local o = {
        boxo = makeRect(false, 3),   -- 黑色描边：必须先创建，才排在彩色框下层
        box  = makeRect(false, 1),   -- 彩色细框
        name = makeText(13),
        hpBg = makeRect(true, 1),
        hp   = makeRect(true, 1),
        dist = makeText(12),
        ray  = makeLine(1),
        bone = {},
    }
    for i = 1, 20 do o.bone[i] = makeLine(1) end
    return o
end

local function hideObj(o)
    o.box.set(0, 0, 0, 0, C_WHITE, false)
    o.boxo.set(0, 0, 0, 0, C_WHITE, false)
    o.name.set("", 0, 0, C_WHITE, false)
    o.hpBg.set(0, 0, 0, 0, C_WHITE, false)
    o.hp.set(0, 0, 0, 0, C_WHITE, false)
    o.dist.set("", 0, 0, C_WHITE, false)
    o.ray.set(0, 0, 0, 0, C_WHITE, false)
    for i = 1, #o.bone do o.bone[i].set(0, 0, 0, 0, C_WHITE, false) end
end

local function dropObj(o)
    o.box.remove(); o.boxo.remove(); o.name.remove()
    o.hpBg.remove(); o.hp.remove(); o.dist.remove(); o.ray.remove()
    for i = 1, #o.bone do o.bone[i].remove() end
end

--============================ 工具函数 ============================
local function hpColor(r)
    if r > 0.6 then return Color3.fromRGB(0, 255, 120) end
    if r > 0.3 then return Color3.fromRGB(255, 200, 0) end
    return Color3.fromRGB(255, 60, 60)
end

local function clamp01(x)
    if x < 0 then return 0 end
    if x > 1 then return 1 end
    return x
end

local RAY_PARAMS = RaycastParams.new()
pcall(function() RAY_PARAMS.FilterType = Enum.RaycastFilterType.Exclude end)
pcall(function() RAY_PARAMS.FilterType = Enum.RaycastFilterType.Blacklist end)
local RAY_IGNORE = {}

local function isVisible(cam, char, pos)
    local list = {}
    if LP.Character then list[#list + 1] = LP.Character end
    list[#list + 1] = cam
    RAY_PARAMS.FilterDescendantsInstances = list
    local dir = pos - cam.CFrame.Position
    local ok, hit = pcall(function()
        return workspace:Raycast(cam.CFrame.Position, dir, RAY_PARAMS)
    end)
    if not ok or not hit then return true end
    return hit.Instance:IsDescendantOf(char)
end

--============================ 渲染主循环 ==========================
local lastTime = 0
local vpCenter = Vector2.new(0, 0)

local function render()
    local cam = workspace.CurrentCamera
    if not cam then return end
    local vp = cam.ViewportSize
    vpCenter = Vector2.new(vp.X * 0.5, vp.Y)

    local myChar = LP.Character
    local myTeam = LP.Team

    for _, plr in ipairs(Players:GetPlayers()) do
        local o = OBJ[plr]
        if not o then
            o = newObj()
            OBJ[plr] = o
        end

        local skip = (plr == LP)
            or (CFG.TeamCheck and myTeam ~= nil and plr.Team == myTeam)

        local char = plr.Character
        local hum  = char and char:FindFirstChildOfClass("Humanoid")
        local hrp  = char and char:FindFirstChild("HumanoidRootPart")

        if (not CFG.Enabled) or skip or (not hum) or (not hrp) or hum.Health <= 0 then
            hideObj(o)
        else
            local head = char:FindFirstChild("Head")
            local topPos = (head and head.Position or hrp.Position) + Vector3.new(0, 0.7, 0)
            local botPos = hrp.Position - Vector3.new(0, 3, 0)
            local sp1, on1 = cam:WorldToViewportPoint(topPos)
            local sp2, on2 = cam:WorldToViewportPoint(botPos)
            local dist = (hrp.Position - cam.CFrame.Position).Magnitude

            if (not (on1 or on2)) or sp1.Z <= 0 or sp2.Z <= 0 or dist > CFG.MaxDistance then
                hideObj(o)
            else
                local h = math.abs(sp2.Y - sp1.Y)
                if h < 6 then h = 6 end
                local w = h * 0.55
                local bx = sp1.X - w * 0.5
                local by = sp1.Y
                local cx = sp1.X

                local color = C_VIS
                if CFG.VisCheck then
                    color = isVisible(cam, char, hrp.Position) and C_VIS or C_HID
                end

                -- 方框
                o.boxo.set(bx, by, w, h, C_OUTLINE, CFG.Box)
                o.box.set(bx, by, w, h, color, CFG.Box)

                -- 名字
                o.name.set(plr.Name, cx, by - 16, C_WHITE, CFG.Name)

                -- 血条
                local ratio = clamp01(hum.Health / math.max(hum.MaxHealth, 1))
                local barW = 2
                local barX = bx - barW - 2
                o.hpBg.set(barX, by, barW, h, C_OUTLINE, CFG.Health, 0.35)
                o.hp.set(barX, by + h * (1 - ratio), barW, h * ratio, hpColor(ratio), CFG.Health, 0.15)

                -- 距离
                o.dist.set(string.format("%d m", math.floor(dist)), cx, by + h + 2, color, CFG.Distance)

                -- 射线
                o.ray.set(vpCenter.X, vpCenter.Y, cx, by + h, color, CFG.Tracer)

                -- 骨骼
                local idx = 0
                if CFG.Skeleton then
                    local list = char:FindFirstChild("UpperTorso") and BONES_R15 or BONES_R6
                    for _, pair in ipairs(list) do
                        idx = idx + 1
                        local a = char:FindFirstChild(pair[1])
                        local b = char:FindFirstChild(pair[2])
                        local ln = o.bone[idx]
                        if a and b and ln then
                            local pa, oa = cam:WorldToViewportPoint(a.Position)
                            local pb, ob = cam:WorldToViewportPoint(b.Position)
                            if oa and ob and pa.Z > 0 and pb.Z > 0 then
                                ln.set(pa.X, pa.Y, pb.X, pb.Y, color, true)
                            else
                                ln.set(0, 0, 0, 0, color, false)
                            end
                        elseif ln then
                            ln.set(0, 0, 0, 0, color, false)
                        end
                    end
                end
                for i = idx + 1, #o.bone do o.bone[i].set(0, 0, 0, 0, color, false) end
            end
        end
    end
end

local renderWarned = false
local conn = RunService.RenderStepped:Connect(function()
    local t = os.clock()
    local interval = 1 / math.max(CFG.FPS, 5)
    if t - lastTime < interval then return end
    lastTime = t
    local ok, err = pcall(render)
    if not ok and not renderWarned then
        renderWarned = true
        warn("[ESP] render error: " .. tostring(err))
    end
end)

Players.PlayerRemoving:Connect(function(plr)
    local o = OBJ[plr]
    if o then
        dropObj(o)
        OBJ[plr] = nil
    end
end)

--============================== UI ================================
local UI = {}
local UIConnections = {}

local function keepConnection(connection)
    if connection then UIConnections[#UIConnections + 1] = connection end
    return connection
end

local function buildUI()
    local parent = nil
    pcall(function() parent = gethui() end)
    if not parent then
        local ok, cg = pcall(function() return game:GetService("CoreGui") end)
        parent = (ok and cg) or LP:WaitForChild("PlayerGui")
    end

    local gui = Instance.new("ScreenGui")
    gui.Name = "ESP_Invasion_UI_" .. tostring(math.random(100000, 999999))
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 999999
    pcall(function()
        if syn and syn.protect_gui then syn.protect_gui(gui) end
        if protectgui then protectgui(gui) end
    end)
    gui.Parent = parent

    -- 悬浮球
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.fromOffset(54, 54)
    btn.Position = UDim2.new(0, 10, 0.35, 0)
    btn.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
    btn.BackgroundTransparency = 0.1
    btn.Text = "ESP"
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 15
    btn.TextColor3 = C_VIS
    btn.AutoButtonColor = false
    btn.BorderSizePixel = 0
    btn.Parent = gui
    local uc = Instance.new("UICorner")
    uc.CornerRadius = UDim.new(1, 0)
    uc.Parent = btn
    local us = Instance.new("UIStroke")
    us.Color = C_VIS
    us.Thickness = 1.5
    us.Transparency = 0.25
    us.Parent = btn

    -- 统一面板
    local panel = Instance.new("Frame")
    panel.Size = UDim2.fromOffset(286, 390)
    panel.Position = UDim2.new(0, 74, 0.16, 0)
    panel.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
    panel.BackgroundTransparency = 0.04
    panel.BorderSizePixel = 0
    panel.Visible = false
    panel.Parent = gui
    local pc = Instance.new("UICorner")
    pc.CornerRadius = UDim.new(0, 10)
    pc.Parent = panel
    local ps = Instance.new("UIStroke")
    ps.Color = Color3.fromRGB(60, 65, 78)
    ps.Thickness = 1
    ps.Parent = panel

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -94, 0, 30)
    title.Position = UDim2.fromOffset(10, 3)
    title.BackgroundTransparency = 1
    title.Text = "功能设置"
    title.Font = Enum.Font.GothamBold
    title.TextSize = 14
    title.TextColor3 = Color3.fromRGB(200, 205, 215)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = panel

    local sortButton = Instance.new("TextButton")
    sortButton.Size = UDim2.fromOffset(72, 25)
    sortButton.Position = UDim2.new(1, -82, 0, 5)
    sortButton.BackgroundColor3 = Color3.fromRGB(42, 48, 58)
    sortButton.BorderSizePixel = 0
    sortButton.Text = "调整排序"
    sortButton.Font = Enum.Font.GothamMedium
    sortButton.TextSize = 11
    sortButton.TextColor3 = C_WHITE
    sortButton.Parent = panel
    local sortCorner = Instance.new("UICorner")
    sortCorner.CornerRadius = UDim.new(0, 6)
    sortCorner.Parent = sortButton

    local list = Instance.new("ScrollingFrame")
    list.Name = "FeatureGrid"
    list.Size = UDim2.new(1, -12, 0, 236)
    list.Position = UDim2.fromOffset(6, 36)
    list.BackgroundTransparency = 1
    list.BorderSizePixel = 0
    list.ScrollBarThickness = 3
    list.CanvasSize = UDim2.fromOffset(0, 0)
    list.AutomaticCanvasSize = Enum.AutomaticSize.Y
    list.Parent = panel

    local grid = Instance.new("UIGridLayout")
    grid.CellSize = UDim2.fromOffset(130, 36)
    grid.CellPadding = UDim2.fromOffset(6, 6)
    grid.SortOrder = Enum.SortOrder.LayoutOrder
    grid.Parent = list

    local items = {
        {"Enabled", "ESP总开关", "toggle"},
        {"Box", "人物方框", "toggle"},
        {"Name", "玩家名称", "toggle"},
        {"Health", "生命值", "toggle"},
        {"Distance", "距离显示", "toggle"},
        {"Tracer", "目标射线", "toggle"},
        {"Skeleton", "人物骨骼", "toggle"},
        {"TeamCheck", "队友过滤", "toggle"},
        {"VisCheck", "可见性检测", "toggle"},
        {"Invasion", "入侵功能", "invasion"},
        {"MaxDistance", "距离上限", "distance"},
    }

    local COLOR_ON = Color3.fromRGB(0, 105, 70)
    local COLOR_OFF = Color3.fromRGB(42, 44, 52)
    local reorderMode = false
    local distanceSteps = {500, 1000, 1500, 2500, 5000}
    local distanceIndex = 3
    local refreshItems

    local function updateOrb()
        btn.TextColor3 = CFG.Enabled and C_VIS or Color3.fromRGB(130, 130, 140)
        us.Color = btn.TextColor3
    end

    local function moveItem(index, direction)
        local target = index + direction
        if target < 1 or target > #items then return end
        items[index], items[target] = items[target], items[index]
        refreshItems()
    end

    refreshItems = function()
        for _, child in ipairs(list:GetChildren()) do
            if child ~= grid then child:Destroy() end
        end

        for index, item in ipairs(items) do
            local key, label, kind = item[1], item[2], item[3]
            local tile = Instance.new("Frame")
            tile.Name = "Feature_" .. key
            tile.Size = UDim2.fromOffset(130, 36)
            tile.BackgroundTransparency = 1
            tile.LayoutOrder = index
            tile.Parent = list

            local toggle = Instance.new("TextButton")
            toggle.Size = UDim2.new(1, -(reorderMode and 42 or 0), 1, 0)
            toggle.Position = UDim2.fromOffset(0, 0)
            toggle.BackgroundColor3 = COLOR_OFF
            toggle.BorderSizePixel = 0
            toggle.Font = Enum.Font.GothamMedium
            toggle.TextSize = 11
            toggle.TextColor3 = C_WHITE
            toggle.AutoButtonColor = false
            toggle.Parent = tile
            local tc = Instance.new("UICorner")
            tc.CornerRadius = UDim.new(0, 6)
            tc.Parent = toggle

            local function refreshTile()
                local enabled
                if kind == "toggle" then
                    enabled = CFG[key]
                elseif kind == "invasion" then
                    enabled = ATM.Enabled
                else
                    enabled = true
                end
                if kind == "distance" then
                    toggle.Text = label .. " " .. tostring(CFG.MaxDistance)
                    toggle.BackgroundColor3 = Color3.fromRGB(48, 58, 72)
                else
                    toggle.Text = label .. (enabled and "  ✓" or "  ×")
                    toggle.BackgroundColor3 = enabled and COLOR_ON or COLOR_OFF
                end
            end

            keepConnection(toggle.MouseButton1Click:Connect(function()
                if kind == "toggle" then
                    CFG[key] = not CFG[key]
                elseif kind == "invasion" then
                    ATM.Enabled = not ATM.Enabled
                    CFG.Invasion = ATM.Enabled
                    if ATM.Enabled and not ATM.Hooked then installATMHook() end
                elseif kind == "distance" then
                    distanceIndex = distanceIndex % #distanceSteps + 1
                    CFG.MaxDistance = distanceSteps[distanceIndex]
                end
                refreshTile()
                updateOrb()
            end))
            refreshTile()

            if reorderMode then
                local left = Instance.new("TextButton")
                left.Size = UDim2.fromOffset(19, 16)
                left.Position = UDim2.new(1, -40, 0, 0)
                left.BackgroundColor3 = Color3.fromRGB(55, 62, 74)
                left.BorderSizePixel = 0
                left.Text = "‹"
                left.Font = Enum.Font.GothamBold
                left.TextSize = 14
                left.TextColor3 = C_WHITE
                left.Parent = tile
                local lc = Instance.new("UICorner")
                lc.CornerRadius = UDim.new(0, 4)
                lc.Parent = left
                keepConnection(left.MouseButton1Click:Connect(function() moveItem(index, -1) end))

                local right = Instance.new("TextButton")
                right.Size = UDim2.fromOffset(19, 16)
                right.Position = UDim2.new(1, -19, 0, 0)
                right.BackgroundColor3 = Color3.fromRGB(55, 62, 74)
                right.BorderSizePixel = 0
                right.Text = "›"
                right.Font = Enum.Font.GothamBold
                right.TextSize = 14
                right.TextColor3 = C_WHITE
                right.Parent = tile
                local rc = Instance.new("UICorner")
                rc.CornerRadius = UDim.new(0, 4)
                rc.Parent = right
                keepConnection(right.MouseButton1Click:Connect(function() moveItem(index, 1) end))
            end
        end
    end

    keepConnection(sortButton.MouseButton1Click:Connect(function()
        reorderMode = not reorderMode
        sortButton.Text = reorderMode and "完成排序" or "调整排序"
        refreshItems()
    end))
    refreshItems()

    -- 入侵触发延迟：直接放在同一面板，不再创建第二套设置 GUI。
    local delayTitle = Instance.new("TextLabel")
    delayTitle.Position = UDim2.fromOffset(10, 282)
    delayTitle.Size = UDim2.new(1, -20, 0, 20)
    delayTitle.BackgroundTransparency = 1
    delayTitle.Text = "入侵触发延迟（秒，0–60）"
    delayTitle.Font = Enum.Font.Gotham
    delayTitle.TextSize = 12
    delayTitle.TextColor3 = Color3.fromRGB(210, 215, 225)
    delayTitle.TextXAlignment = Enum.TextXAlignment.Left
    delayTitle.Parent = panel

    local delayInput = Instance.new("TextBox")
    delayInput.Name = "InvasionDelay"
    delayInput.Position = UDim2.fromOffset(10, 306)
    delayInput.Size = UDim2.fromOffset(156, 30)
    delayInput.BackgroundColor3 = Color3.fromRGB(39, 45, 56)
    delayInput.BorderSizePixel = 0
    delayInput.ClearTextOnFocus = false
    delayInput.Font = Enum.Font.Gotham
    delayInput.PlaceholderText = "例如 0.5"
    delayInput.Text = tostring(ATM.Delay)
    delayInput.TextColor3 = C_WHITE
    delayInput.TextSize = 12
    delayInput.Parent = panel
    local dc = Instance.new("UICorner")
    dc.CornerRadius = UDim.new(0, 6)
    dc.Parent = delayInput

    local applyButton = Instance.new("TextButton")
    applyButton.Position = UDim2.fromOffset(174, 306)
    applyButton.Size = UDim2.fromOffset(102, 30)
    applyButton.BackgroundColor3 = Color3.fromRGB(0, 145, 95)
    applyButton.BorderSizePixel = 0
    applyButton.Text = "应用延迟"
    applyButton.Font = Enum.Font.GothamBold
    applyButton.TextSize = 12
    applyButton.TextColor3 = C_WHITE
    applyButton.Parent = panel
    local ac = Instance.new("UICorner")
    ac.CornerRadius = UDim.new(0, 6)
    ac.Parent = applyButton

    local status = Instance.new("TextLabel")
    status.Name = "InvasionStatus"
    status.Position = UDim2.fromOffset(10, 343)
    status.Size = UDim2.new(1, -20, 0, 34)
    status.BackgroundTransparency = 1
    status.Font = Enum.Font.Gotham
    status.TextSize = 11
    status.TextColor3 = Color3.fromRGB(165, 220, 195)
    status.TextXAlignment = Enum.TextXAlignment.Left
    status.TextWrapped = true
    status.Text = "入侵状态：" .. ATM.Status .. " | 当前延迟：0.50 秒"
    status.Parent = panel

    keepConnection(applyButton.MouseButton1Click:Connect(function()
        local value = tonumber(delayInput.Text)
        if not value or value < 0 or value > 60 then
            status.Text = "入侵状态：请输入 0 到 60 之间的数字"
            status.TextColor3 = Color3.fromRGB(255, 130, 130)
            return
        end
        ATM.Delay = value
        status.Text = string.format("入侵状态：%s | 当前延迟：%.2f 秒", ATM.Status, ATM.Delay)
        status.TextColor3 = Color3.fromRGB(165, 220, 195)
    end))

    -- 若 Hook 初始化失败，界面明确显示原因。
    if not ATM.Hooked then
        status.Text = "入侵状态：" .. ATM.Status
        status.TextColor3 = Color3.fromRGB(255, 170, 120)
    end

    -- 悬浮球拖动 / 点击
    local dragging, dragStart, startPos, moved = false, nil, nil, 0
    keepConnection(btn.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch
            or input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            moved = 0
            dragStart = input.Position
            startPos = btn.Position
            keepConnection(input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then dragging = false end
            end))
        end
    end))

    keepConnection(UIS.InputChanged:Connect(function(input)
        if not dragging or not dragStart then return end
        if input.UserInputType == Enum.UserInputType.Touch
            or input.UserInputType == Enum.UserInputType.MouseMovement then
            local delta = input.Position - dragStart
            moved = math.max(moved, math.abs(delta.X) + math.abs(delta.Y))
            btn.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end))

    keepConnection(btn.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch
            or input.UserInputType == Enum.UserInputType.MouseButton1 then
            if moved < 12 then panel.Visible = not panel.Visible end
            dragging = false
            dragStart = nil
        end
    end))
    keepConnection(UIS.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.Touch
            or input.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
            dragStart = nil
        end
    end))

    -- 单 GUI 内的加载提示，3 秒后自动收起。
    local toast = Instance.new("TextLabel")
    toast.Name = "LoadToast"
    toast.AnchorPoint = Vector2.new(0.5, 0)
    toast.Position = UDim2.new(0.5, 0, 0, 18)
    toast.Size = UDim2.fromOffset(230, 38)
    toast.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
    toast.BackgroundTransparency = 0.08
    toast.BorderSizePixel = 0
    toast.Text = "✓ 功能已开启"
    toast.Font = Enum.Font.GothamBold
    toast.TextSize = 15
    toast.TextColor3 = C_VIS
    toast.Parent = gui
    local toastCorner = Instance.new("UICorner")
    toastCorner.CornerRadius = UDim.new(0, 8)
    toastCorner.Parent = toast
    task.delay(3, function()
        if toast and toast.Parent then
            toast:Destroy()
        end
    end)

    UI.gui = gui
    UI.btn = btn
    UI.panel = panel
    UI.status = status
    UI.connections = UIConnections
    updateOrb()
end

pcall(buildUI)

--============================ 卸载 ================================
local function unload()
    ATM.Enabled = false
    CFG.Invasion = false
    if conn then pcall(function() conn:Disconnect() end) end
    for _, connection in ipairs(UIConnections) do
        pcall(function() connection:Disconnect() end)
    end
    for plr, o in pairs(OBJ) do
        pcall(dropObj, o)
        OBJ[plr] = nil
    end
    if Canvas then pcall(function() Canvas:Destroy() end) end
    if UI.gui then pcall(function() UI.gui:Destroy() end) end
    if getgenv then getgenv().ESP_Unload = nil end
end

if getgenv then getgenv().ESP_Unload = unload end

print("[ESP + 入侵] 加载完成 | Drawing: " .. tostring(HAS_DRAWING)
    .. " | 悬浮球点一下开面板 | 入侵: " .. tostring(ATM.Status)
    .. " | 卸载: getgenv().ESP_Unload()")
