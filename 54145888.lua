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
    Team        = true,    -- 显示其他玩家队伍
    TeamFilters = {        -- 分类队伍过滤：true=显示，false=隐藏
        Fire = true,
        Doctor = true,
        Police = true,
        Civilian = true,
        Wanted = true,
        Other = true,
    },
    CustomTeamFilters = {}, -- 自定义队伍过滤：按 Team.Name 精确匹配，true=显示，false=隐藏
    Health      = true,    -- 血条
    Distance    = true,    -- 距离
    Tracer      = false,   -- 屏幕底部到目标的射线
    Skeleton    = false,   -- 骨骼
    TeamCheck   = false,   -- 默认显示所有玩家；需要时可在界面开启队友过滤
    VisCheck    = false,   -- 可见性射线（穿墙变色，开销大）
    MaxDistance = 1500,    -- 最大距离（studs）
    FPS         = 30,      -- 刷新率，手机建议 20~30
    Invasion    = true,    -- 强盗功能开关
}

--========================= 强盗功能回调 =========================
-- 保留原功能逻辑，设置界面统一并入 ESP 面板。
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
        team = makeText(11),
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
    o.team.set("", 0, 0, C_WHITE, false)
    o.hpBg.set(0, 0, 0, 0, C_WHITE, false)
    o.hp.set(0, 0, 0, 0, C_WHITE, false)
    o.dist.set("", 0, 0, C_WHITE, false)
    o.ray.set(0, 0, 0, 0, C_WHITE, false)
    for i = 1, #o.bone do o.bone[i].set(0, 0, 0, 0, C_WHITE, false) end
end

local function dropObj(o)
    o.box.remove(); o.boxo.remove(); o.name.remove(); o.team.remove()
    o.hpBg.remove(); o.hp.remove(); o.dist.remove(); o.ray.remove()
    for i = 1, #o.bone do o.bone[i].remove() end
end

--============================ 工具函数 ============================
-- 队伍名称归类：支持常见中文名称及英文 Team.Name。
local TEAM_CATEGORIES = {
    { key = "Wanted", label = "通缉", color = Color3.fromRGB(255, 75, 75), keywords = {"通缉", "wanted", "fugitive", "criminal", "suspect", "逃犯", "罪犯"} },
    { key = "Fire", label = "消防", color = Color3.fromRGB(255, 145, 55), keywords = {"消防", "fire", "firefighter", "fire department"} },
    { key = "Doctor", label = "医生", color = Color3.fromRGB(75, 190, 255), keywords = {"医生", "医疗", "医护", "急救", "doctor", "medic", "medical", "ems", "emt", "paramedic", "ambulance", "hospital"} },
    { key = "Police", label = "警察", color = Color3.fromRGB(90, 145, 255), keywords = {"警察", "警员", "警局", "警", "police", "sheriff", "swat", "cop", "law enforcement"} },
    { key = "Civilian", label = "平民", color = Color3.fromRGB(110, 220, 145), keywords = {"平民", "市民", "民众", "civilian", "citizen"} },
}

local function normalizeTeamName(name)
    return string.lower((tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")))
end

local function getPlayerTeamInfo(plr)
    local rawName = "无队伍"
    local originalColor = C_WHITE
    if plr.Team then
        rawName = tostring(plr.Team.Name)
        pcall(function() originalColor = plr.Team.TeamColor.Color end)
    elseif not plr.Neutral then
        rawName = tostring(plr.TeamColor.Name)
        originalColor = plr.TeamColor.Color
    end

    local normalized = normalizeTeamName(rawName)
    for _, category in ipairs(TEAM_CATEGORIES) do
        for _, keyword in ipairs(category.keywords) do
            if string.find(normalized, normalizeTeamName(keyword), 1, true) then
                return rawName, category.label, category.key, category.color
            end
        end
    end
    return rawName, rawName, "Other", originalColor
end

local function passesTeamFilter(rawTeamName, categoryKey)
    if CFG.TeamFilters[categoryKey] == false then
        return false
    end
    local customValue = CFG.CustomTeamFilters[normalizeTeamName(rawTeamName)]
    if customValue == false then
        return false
    end
    return true
end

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

        local rawTeamName, displayTeamName, teamCategoryKey, teamDisplayColor = getPlayerTeamInfo(plr)
        local skip = (plr == LP)
            or (CFG.TeamCheck and myTeam ~= nil and plr.Team == myTeam)
            or (not passesTeamFilter(rawTeamName, teamCategoryKey))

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

                -- 队伍：分类显示消防、医生、警察、平民、通缉；其他队伍显示原名。
                -- 队伍标签放在原有名字绘制位置上方，避免与名字重叠。
                o.team.set("队伍: " .. tostring(displayTeamName), cx, by - 35, teamDisplayColor, CFG.Team)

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

    local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(360, 720)
    local panelW = math.max(310, math.min(420, viewport.X - 20))
    local panelH = 374
    local cardW = math.floor((panelW - 24) / 2)

    -- 悬浮球
    local btn = Instance.new("TextButton")
    btn.Name = "MainOrb"
    btn.Size = UDim2.fromOffset(54, 54)
    btn.Position = UDim2.new(0, 10, 0.35, 0)
    btn.BackgroundColor3 = Color3.fromRGB(20, 22, 26)
    btn.BackgroundTransparency = 0.08
    btn.Text = "E"
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 19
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
    us.Transparency = 0.2
    us.Parent = btn

    -- 总面板
    local panel = Instance.new("Frame")
    panel.Name = "Dashboard"
    panel.Size = UDim2.fromOffset(panelW, panelH)
    panel.AnchorPoint = Vector2.new(0.5, 0.5)
    panel.Position = UDim2.new(0.5, 0, 0.5, 0)
    panel.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
    panel.BackgroundTransparency = 0.035
    panel.BorderSizePixel = 0
    panel.Visible = false
    panel.Parent = gui
    local pc = Instance.new("UICorner")
    pc.CornerRadius = UDim.new(0, 11)
    pc.Parent = panel
    local ps = Instance.new("UIStroke")
    ps.Color = Color3.fromRGB(60, 65, 78)
    ps.Thickness = 1
    ps.Parent = panel

    local heading = Instance.new("TextLabel")
    heading.Size = UDim2.new(1, -20, 0, 30)
    heading.Position = UDim2.fromOffset(10, 3)
    heading.BackgroundTransparency = 1
    heading.Text = "ROBLOX 控制面板"
    heading.Font = Enum.Font.GothamBold
    heading.TextSize = 14
    heading.TextColor3 = Color3.fromRGB(220, 225, 235)
    heading.TextXAlignment = Enum.TextXAlignment.Left
    heading.Parent = panel

    local closeButton = Instance.new("TextButton")
    closeButton.Size = UDim2.fromOffset(25, 24)
    closeButton.Position = UDim2.new(1, -31, 0, 5)
    closeButton.BackgroundColor3 = Color3.fromRGB(48, 52, 62)
    closeButton.BorderSizePixel = 0
    closeButton.Text = "×"
    closeButton.Font = Enum.Font.GothamBold
    closeButton.TextSize = 17
    closeButton.TextColor3 = C_WHITE
    closeButton.Parent = panel
    local closeCorner = Instance.new("UICorner")
    closeCorner.CornerRadius = UDim.new(0, 6)
    closeCorner.Parent = closeButton
    keepConnection(closeButton.MouseButton1Click:Connect(function() panel.Visible = false end))

    local function makeCard(name, titleText, x, y, h)
        local card = Instance.new("Frame")
        card.Name = name
        card.Position = UDim2.fromOffset(x, y)
        card.Size = UDim2.fromOffset(cardW, h)
        card.BackgroundColor3 = Color3.fromRGB(23, 26, 33)
        card.BackgroundTransparency = 0.02
        card.BorderSizePixel = 0
        card.Parent = panel
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 8)
        corner.Parent = card
        local stroke = Instance.new("UIStroke")
        stroke.Color = Color3.fromRGB(53, 59, 71)
        stroke.Thickness = 1
        stroke.Parent = card

        local title = Instance.new("TextLabel")
        title.Position = UDim2.fromOffset(8, 3)
        title.Size = UDim2.new(1, -16, 0, 23)
        title.BackgroundTransparency = 1
        title.Text = titleText
        title.Font = Enum.Font.GothamBold
        title.TextSize = 12
        title.TextColor3 = C_VIS
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.Parent = card
        return card
    end

    -- 左上：主页信息（用户名、当前游戏/服务器名称、延迟）
    local homeCard = makeCard("HomeCard", "主页", 8, 40, 145)

    local function infoRow(parentFrame, caption, initialValue, y)
        local cap = Instance.new("TextLabel")
        cap.Position = UDim2.fromOffset(8, y)
        cap.Size = UDim2.new(1, -16, 0, 12)
        cap.BackgroundTransparency = 1
        cap.Text = caption
        cap.Font = Enum.Font.Gotham
        cap.TextSize = 9
        cap.TextColor3 = Color3.fromRGB(145, 155, 170)
        cap.TextXAlignment = Enum.TextXAlignment.Left
        cap.Parent = parentFrame

        local value = Instance.new("TextLabel")
        value.Position = UDim2.fromOffset(8, y + 12)
        value.Size = UDim2.new(1, -16, 0, 17)
        value.BackgroundTransparency = 1
        value.Text = tostring(initialValue)
        value.Font = Enum.Font.GothamMedium
        value.TextSize = 11
        value.TextColor3 = C_WHITE
        value.TextXAlignment = Enum.TextXAlignment.Left
        value.TextTruncate = Enum.TextTruncate.AtEnd
        value.Parent = parentFrame
        return value
    end

    local usernameValue = infoRow(homeCard, "ROBLOX 用户名", LP.Name, 29)
    local serverValue = infoRow(homeCard, "服务器名字", "获取中…", 65)
    local pingValue = infoRow(homeCard, "服务器延迟", "检测中…", 101)

    -- 获取当前体验名称；PlaceId 对应当前加入的 Roblox 体验。
    task.spawn(function()
        local ok, info = pcall(function()
            return game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId)
        end)
        if serverValue and serverValue.Parent then
            if ok and info and info.Name then
                serverValue.Text = tostring(info.Name)
            else
                serverValue.Text = "PlaceId " .. tostring(game.PlaceId)
            end
        end
    end)

    local function readPing()
        local ok, raw = pcall(function()
            local stats = game:GetService("Stats")
            local network = stats:FindFirstChild("Network")
            local serverStats = network and network:FindFirstChild("ServerStatsItem")
            local item = serverStats and (serverStats:FindFirstChild("Data Ping") or serverStats:FindFirstChild("Ping"))
            if not item then return nil end
            local value = item:GetValueString()
            return value or tostring(item:GetValue())
        end)
        if not ok or not raw then return "暂不可用", Color3.fromRGB(220, 185, 110) end
        local n = tonumber(tostring(raw):match("([%d%.]+)"))
        if not n then return tostring(raw), Color3.fromRGB(220, 220, 225) end
        local quality = n <= 80 and "流畅" or (n <= 150 and "良好" or (n <= 250 and "一般" or "较高"))
        local color = n <= 80 and C_VIS or (n <= 150 and Color3.fromRGB(170, 220, 120) or (n <= 250 and Color3.fromRGB(235, 190, 90) or Color3.fromRGB(255, 110, 110)))
        return string.format("%.0f ms · %s", n, quality), color
    end

    -- 右上：ESP 功能横向网格，可调整按钮顺序。
    local espCard = makeCard("ESPCard", "E  ·  透视功能", 16 + cardW, 40, 145)
    for _, child in ipairs(espCard:GetChildren()) do
        if child:IsA("TextLabel") then
            child.Size = UDim2.new(1, -78, 0, 23)
        end
    end
    local sortButton = Instance.new("TextButton")
    sortButton.Size = UDim2.fromOffset(58, 20)
    sortButton.Position = UDim2.new(1, -66, 0, 4)
    sortButton.BackgroundColor3 = Color3.fromRGB(45, 51, 62)
    sortButton.BorderSizePixel = 0
    sortButton.Text = "调整排序"
    sortButton.Font = Enum.Font.GothamMedium
    sortButton.TextSize = 9
    sortButton.TextColor3 = C_WHITE
    sortButton.Parent = espCard
    local sortCorner = Instance.new("UICorner")
    sortCorner.CornerRadius = UDim.new(0, 5)
    sortCorner.Parent = sortButton

    local list = Instance.new("ScrollingFrame")
    list.Name = "FeatureGrid"
    list.Position = UDim2.fromOffset(7, 29)
    list.Size = UDim2.new(1, -14, 1, -36)
    list.BackgroundTransparency = 1
    list.BorderSizePixel = 0
    list.ScrollBarThickness = 2
    list.CanvasSize = UDim2.fromOffset(0, 0)
    list.AutomaticCanvasSize = Enum.AutomaticSize.Y
    list.Parent = espCard

    local tileWidth = math.floor((cardW - 30) / 2)
    local grid = Instance.new("UIGridLayout")
    grid.CellSize = UDim2.fromOffset(tileWidth, 27)
    grid.CellPadding = UDim2.fromOffset(5, 4)
    grid.SortOrder = Enum.SortOrder.LayoutOrder
    grid.Parent = list

    local items = {
        {"Enabled", "E 透视", "toggle"},
        {"Box", "方框", "toggle"},
        {"Name", "名字", "toggle"},
        {"Team", "队伍", "toggle"},
        {"TeamFilter", "队伍筛选", "filter"},
        {"Health", "血条", "toggle"},
        {"Distance", "距离", "toggle"},
        {"Tracer", "射线", "toggle"},
        {"Skeleton", "骨骼", "toggle"},
        {"TeamCheck", "队友过滤", "toggle"},
        {"VisCheck", "可见检测", "toggle"},
        {"MaxDistance", "距离上限", "distance"},
    }

    local COLOR_ON = Color3.fromRGB(0, 105, 70)
    local COLOR_OFF = Color3.fromRGB(42, 45, 54)
    local reorderMode = false
    local distanceSteps = {500, 1000, 1500, 2500, 5000}
    local distanceIndex = 3
    local refreshItems
    local teamFilterModal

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
            tile.Size = UDim2.fromOffset(tileWidth, 27)
            tile.BackgroundTransparency = 1
            tile.LayoutOrder = index
            tile.Parent = list

            local toggle = Instance.new("TextButton")
            toggle.Size = UDim2.new(1, reorderMode and -22 or 0, 1, 0)
            toggle.BackgroundColor3 = COLOR_OFF
            toggle.BorderSizePixel = 0
            toggle.Font = Enum.Font.GothamMedium
            toggle.TextSize = 9
            toggle.TextColor3 = C_WHITE
            toggle.TextTruncate = Enum.TextTruncate.AtEnd
            toggle.AutoButtonColor = false
            toggle.Parent = tile
            local tc = Instance.new("UICorner")
            tc.CornerRadius = UDim.new(0, 5)
            tc.Parent = toggle

            local function refreshTile()
                local enabled
                if kind == "toggle" then
                    enabled = CFG[key]
                    toggle.Text = label .. (enabled and " ✓" or " ×")
                    toggle.BackgroundColor3 = enabled and COLOR_ON or COLOR_OFF
                elseif kind == "distance" then
                    toggle.Text = label .. " " .. tostring(CFG.MaxDistance)
                    toggle.BackgroundColor3 = Color3.fromRGB(48, 58, 72)
                else
                    toggle.Text = label .. " ⚙"
                    toggle.BackgroundColor3 = Color3.fromRGB(48, 58, 72)
                end
            end

            keepConnection(toggle.MouseButton1Click:Connect(function()
                if kind == "toggle" then
                    CFG[key] = not CFG[key]
                elseif kind == "distance" then
                    distanceIndex = distanceIndex % #distanceSteps + 1
                    CFG.MaxDistance = distanceSteps[distanceIndex]
                elseif kind == "filter" then
                    if teamFilterModal then teamFilterModal.Visible = true end
                    return
                end
                refreshTile()
                updateOrb()
            end))
            refreshTile()

            if reorderMode then
                local up = Instance.new("TextButton")
                up.Size = UDim2.fromOffset(10, 12)
                up.Position = UDim2.new(1, -21, 0, 0)
                up.BackgroundColor3 = Color3.fromRGB(55, 62, 74)
                up.BorderSizePixel = 0
                up.Text = "‹"
                up.Font = Enum.Font.GothamBold
                up.TextSize = 10
                up.TextColor3 = C_WHITE
                up.Parent = tile
                local upCorner = Instance.new("UICorner")
                upCorner.CornerRadius = UDim.new(0, 3)
                upCorner.Parent = up
                keepConnection(up.MouseButton1Click:Connect(function() moveItem(index, -1) end))

                local down = Instance.new("TextButton")
                down.Size = UDim2.fromOffset(10, 12)
                down.Position = UDim2.new(1, -10, 0, 0)
                down.BackgroundColor3 = Color3.fromRGB(55, 62, 74)
                down.BorderSizePixel = 0
                down.Text = "›"
                down.Font = Enum.Font.GothamBold
                down.TextSize = 10
                down.TextColor3 = C_WHITE
                down.Parent = tile
                local downCorner = Instance.new("UICorner")
                downCorner.CornerRadius = UDim.new(0, 3)
                downCorner.Parent = down
                keepConnection(down.MouseButton1Click:Connect(function() moveItem(index, 1) end))
            end
        end
    end

    -- 队伍筛选窗口：分类开关 + 自定义 Team.Name 精确过滤。
    do
        local modalW = math.min(panelW - 24, 350)
        teamFilterModal = Instance.new("Frame")
        teamFilterModal.Name = "TeamFilterModal"
        teamFilterModal.AnchorPoint = Vector2.new(0.5, 0.5)
        teamFilterModal.Position = UDim2.new(0.5, 0, 0.5, 0)
        teamFilterModal.Size = UDim2.fromOffset(modalW, 300)
        teamFilterModal.BackgroundColor3 = Color3.fromRGB(19, 22, 29)
        teamFilterModal.BorderSizePixel = 0
        teamFilterModal.Visible = false
        teamFilterModal.ZIndex = 50
        teamFilterModal.Parent = panel
        local modalCorner = Instance.new("UICorner")
        modalCorner.CornerRadius = UDim.new(0, 9)
        modalCorner.Parent = teamFilterModal
        local modalStroke = Instance.new("UIStroke")
        modalStroke.Color = Color3.fromRGB(0, 190, 125)
        modalStroke.Thickness = 1
        modalStroke.Parent = teamFilterModal

        local modalTitle = Instance.new("TextLabel")
        modalTitle.Position = UDim2.fromOffset(9, 5)
        modalTitle.Size = UDim2.new(1, -48, 0, 24)
        modalTitle.BackgroundTransparency = 1
        modalTitle.Text = "队伍显示筛选"
        modalTitle.Font = Enum.Font.GothamBold
        modalTitle.TextSize = 12
        modalTitle.TextColor3 = C_VIS
        modalTitle.TextXAlignment = Enum.TextXAlignment.Left
        modalTitle.ZIndex = 51
        modalTitle.Parent = teamFilterModal

        local modalClose = Instance.new("TextButton")
        modalClose.Position = UDim2.new(1, -31, 0, 5)
        modalClose.Size = UDim2.fromOffset(23, 22)
        modalClose.BackgroundColor3 = COLOR_OFF
        modalClose.BorderSizePixel = 0
        modalClose.Text = "×"
        modalClose.Font = Enum.Font.GothamBold
        modalClose.TextSize = 15
        modalClose.TextColor3 = C_WHITE
        modalClose.ZIndex = 51
        modalClose.Parent = teamFilterModal
        local modalCloseCorner = Instance.new("UICorner")
        modalCloseCorner.CornerRadius = UDim.new(0, 5)
        modalCloseCorner.Parent = modalClose
        keepConnection(modalClose.MouseButton1Click:Connect(function()
            teamFilterModal.Visible = false
        end))

        local categoryButtons = {}
        local categoryLabels = {
            {"Fire", "消防"}, {"Doctor", "医生"},
            {"Police", "警察"}, {"Civilian", "平民"},
            {"Wanted", "通缉"}, {"Other", "其他队伍"},
        }
        local catGap = 5
        local catW = math.floor((modalW - 25) / 2)
        local function refreshCategoryButtons()
            for _, entry in ipairs(categoryButtons) do
                local visible = CFG.TeamFilters[entry.key] ~= false
                entry.button.Text = entry.label .. (visible and "：显示" or "：过滤")
                entry.button.BackgroundColor3 = visible and COLOR_ON or COLOR_OFF
            end
        end
        for i, entry in ipairs(categoryLabels) do
            local col = (i - 1) % 2
            local line = math.floor((i - 1) / 2)
            local categoryButton = Instance.new("TextButton")
            categoryButton.Position = UDim2.fromOffset(8 + col * (catW + catGap), 34 + line * 27)
            categoryButton.Size = UDim2.fromOffset(catW, 23)
            categoryButton.BackgroundColor3 = COLOR_ON
            categoryButton.BorderSizePixel = 0
            categoryButton.Font = Enum.Font.GothamMedium
            categoryButton.TextSize = 10
            categoryButton.TextColor3 = C_WHITE
            categoryButton.ZIndex = 51
            categoryButton.Parent = teamFilterModal
            local catCorner = Instance.new("UICorner")
            catCorner.CornerRadius = UDim.new(0, 5)
            catCorner.Parent = categoryButton
            categoryButtons[#categoryButtons + 1] = {key = entry[1], label = entry[2], button = categoryButton}
            keepConnection(categoryButton.MouseButton1Click:Connect(function()
                CFG.TeamFilters[entry[1]] = CFG.TeamFilters[entry[1]] == false
                refreshCategoryButtons()
            end))
        end
        refreshCategoryButtons()

        local customCaption = Instance.new("TextLabel")
        customCaption.Position = UDim2.fromOffset(9, 119)
        customCaption.Size = UDim2.new(1, -18, 0, 16)
        customCaption.BackgroundTransparency = 1
        customCaption.Text = "自定义队伍（按 Team.Name 精确匹配）"
        customCaption.Font = Enum.Font.Gotham
        customCaption.TextSize = 9
        customCaption.TextColor3 = Color3.fromRGB(190, 198, 210)
        customCaption.TextXAlignment = Enum.TextXAlignment.Left
        customCaption.ZIndex = 51
        customCaption.Parent = teamFilterModal

        local customInput = Instance.new("TextBox")
        customInput.Position = UDim2.fromOffset(8, 138)
        customInput.Size = UDim2.new(1, -120, 0, 25)
        customInput.BackgroundColor3 = Color3.fromRGB(39, 45, 56)
        customInput.BorderSizePixel = 0
        customInput.ClearTextOnFocus = false
        customInput.PlaceholderText = "输入游戏中的队伍原名"
        customInput.Text = ""
        customInput.Font = Enum.Font.Gotham
        customInput.TextSize = 9
        customInput.TextColor3 = C_WHITE
        customInput.PlaceholderColor3 = Color3.fromRGB(135, 145, 160)
        customInput.ZIndex = 51
        customInput.Parent = teamFilterModal
        local customInputCorner = Instance.new("UICorner")
        customInputCorner.CornerRadius = UDim.new(0, 5)
        customInputCorner.Parent = customInput

        local addCustomButton = Instance.new("TextButton")
        addCustomButton.Position = UDim2.new(1, -107, 0, 138)
        addCustomButton.Size = UDim2.fromOffset(48, 25)
        addCustomButton.BackgroundColor3 = Color3.fromRGB(0, 135, 95)
        addCustomButton.BorderSizePixel = 0
        addCustomButton.Text = "添加"
        addCustomButton.Font = Enum.Font.GothamBold
        addCustomButton.TextSize = 9
        addCustomButton.TextColor3 = C_WHITE
        addCustomButton.ZIndex = 51
        addCustomButton.Parent = teamFilterModal
        local addCorner = Instance.new("UICorner")
        addCorner.CornerRadius = UDim.new(0, 5)
        addCorner.Parent = addCustomButton

        local scanButton = Instance.new("TextButton")
        scanButton.Position = UDim2.new(1, -54, 0, 138)
        scanButton.Size = UDim2.fromOffset(46, 25)
        scanButton.BackgroundColor3 = Color3.fromRGB(48, 58, 72)
        scanButton.BorderSizePixel = 0
        scanButton.Text = "扫描"
        scanButton.Font = Enum.Font.GothamBold
        scanButton.TextSize = 9
        scanButton.TextColor3 = C_WHITE
        scanButton.ZIndex = 51
        scanButton.Parent = teamFilterModal
        local scanCorner = Instance.new("UICorner")
        scanCorner.CornerRadius = UDim.new(0, 5)
        scanCorner.Parent = scanButton

        local customList = Instance.new("ScrollingFrame")
        customList.Position = UDim2.fromOffset(8, 169)
        customList.Size = UDim2.new(1, -16, 0, 119)
        customList.BackgroundColor3 = Color3.fromRGB(27, 31, 39)
        customList.BackgroundTransparency = 0.1
        customList.BorderSizePixel = 0
        customList.ScrollBarThickness = 2
        customList.CanvasSize = UDim2.fromOffset(0, 0)
        customList.AutomaticCanvasSize = Enum.AutomaticSize.Y
        customList.ZIndex = 51
        customList.Parent = teamFilterModal
        local customListCorner = Instance.new("UICorner")
        customListCorner.CornerRadius = UDim.new(0, 5)
        customListCorner.Parent = customList
        local customLayout = Instance.new("UIListLayout")
        customLayout.Padding = UDim.new(0, 3)
        customLayout.SortOrder = Enum.SortOrder.LayoutOrder
        customLayout.Parent = customList

        local customConnections = {}
        local function clearCustomConnections()
            for _, connection in ipairs(customConnections) do
                pcall(function() connection:Disconnect() end)
            end
            table.clear(customConnections)
        end
        local function customConnect(signal, callback)
            local connection = signal:Connect(callback)
            customConnections[#customConnections + 1] = connection
            return connection
        end
        local function refreshCustomList()
            clearCustomConnections()
            for _, child in ipairs(customList:GetChildren()) do
                if child ~= customLayout then child:Destroy() end
            end
            local names = {}
            for normalized, originalName in pairs(CFG.CustomTeamNames or {}) do
                names[#names + 1] = {key = normalized, name = originalName}
            end
            table.sort(names, function(a, b) return string.lower(a.name) < string.lower(b.name) end)
            for index, info in ipairs(names) do
                local row = Instance.new("Frame")
                row.Size = UDim2.new(1, -6, 0, 23)
                row.BackgroundTransparency = 1
                row.LayoutOrder = index
                row.ZIndex = 52
                row.Parent = customList

                local shown = CFG.CustomTeamFilters[info.key] ~= false
                local teamToggle = Instance.new("TextButton")
                teamToggle.Position = UDim2.fromOffset(2, 0)
                teamToggle.Size = UDim2.new(1, -30, 1, 0)
                teamToggle.BackgroundColor3 = shown and COLOR_ON or COLOR_OFF
                teamToggle.BorderSizePixel = 0
                teamToggle.Text = info.name .. (shown and "  · 显示" or "  · 过滤")
                teamToggle.Font = Enum.Font.GothamMedium
                teamToggle.TextSize = 9
                teamToggle.TextColor3 = C_WHITE
                teamToggle.TextTruncate = Enum.TextTruncate.AtEnd
                teamToggle.ZIndex = 53
                teamToggle.Parent = row
                local toggleCorner = Instance.new("UICorner")
                toggleCorner.CornerRadius = UDim.new(0, 4)
                toggleCorner.Parent = teamToggle
                customConnect(teamToggle.MouseButton1Click, function()
                    CFG.CustomTeamFilters[info.key] = CFG.CustomTeamFilters[info.key] == false
                    refreshCustomList()
                end)

                local remove = Instance.new("TextButton")
                remove.Position = UDim2.new(1, -25, 0, 0)
                remove.Size = UDim2.fromOffset(23, 23)
                remove.BackgroundColor3 = Color3.fromRGB(100, 45, 50)
                remove.BorderSizePixel = 0
                remove.Text = "×"
                remove.Font = Enum.Font.GothamBold
                remove.TextSize = 13
                remove.TextColor3 = C_WHITE
                remove.ZIndex = 53
                remove.Parent = row
                local removeCorner = Instance.new("UICorner")
                removeCorner.CornerRadius = UDim.new(0, 4)
                removeCorner.Parent = remove
                customConnect(remove.MouseButton1Click, function()
                    CFG.CustomTeamFilters[info.key] = nil
                    CFG.CustomTeamNames[info.key] = nil
                    refreshCustomList()
                end)
            end
        end
        CFG.CustomTeamNames = CFG.CustomTeamNames or {}

        local function addCustomTeam(name)
            local trimmed = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
            local normalized = normalizeTeamName(trimmed)
            if normalized == "" then return false end
            CFG.CustomTeamNames[normalized] = trimmed
            if CFG.CustomTeamFilters[normalized] == nil then
                CFG.CustomTeamFilters[normalized] = true
            end
            return true
        end

        keepConnection(addCustomButton.MouseButton1Click:Connect(function()
            if addCustomTeam(customInput.Text) then
                customInput.Text = ""
                refreshCustomList()
            end
        end))
        keepConnection(customInput.FocusLost:Connect(function(enterPressed)
            if enterPressed and addCustomTeam(customInput.Text) then
                customInput.Text = ""
                refreshCustomList()
            end
        end))
        keepConnection(scanButton.MouseButton1Click:Connect(function()
            for _, target in ipairs(Players:GetPlayers()) do
                local rawName = getPlayerTeamInfo(target)
                if rawName ~= "无队伍" then addCustomTeam(rawName) end
            end
            refreshCustomList()
        end))
        refreshCustomList()
    end

    keepConnection(sortButton.MouseButton1Click:Connect(function()
        reorderMode = not reorderMode
        sortButton.Text = reorderMode and "完成排序" or "调整排序"
        refreshItems()
    end))
    refreshItems()

    -- 左下：强盗功能（原入侵功能）
    local robberCard = makeCard("RobberCard", "强盗功能", 8, 193, 171)
    local buttonGap = 6
    local halfButton = math.floor((cardW - 22) / 2)

    local switchButton = Instance.new("TextButton")
    switchButton.Position = UDim2.fromOffset(8, 29)
    switchButton.Size = UDim2.fromOffset(halfButton, 25)
    switchButton.BackgroundColor3 = ATM.Enabled and COLOR_ON or COLOR_OFF
    switchButton.BorderSizePixel = 0
    switchButton.Font = Enum.Font.GothamMedium
    switchButton.TextSize = 10
    switchButton.TextColor3 = C_WHITE
    switchButton.Parent = robberCard
    local swCorner = Instance.new("UICorner")
    swCorner.CornerRadius = UDim.new(0, 5)
    swCorner.Parent = switchButton

    local settingsButton = Instance.new("TextButton")
    settingsButton.Position = UDim2.fromOffset(8 + halfButton + buttonGap, 29)
    settingsButton.Size = UDim2.fromOffset(halfButton, 25)
    settingsButton.BackgroundColor3 = Color3.fromRGB(48, 58, 72)
    settingsButton.BorderSizePixel = 0
    settingsButton.Text = "强盗设置"
    settingsButton.Font = Enum.Font.GothamMedium
    settingsButton.TextSize = 10
    settingsButton.TextColor3 = C_WHITE
    settingsButton.Parent = robberCard
    local setCorner = Instance.new("UICorner")
    setCorner.CornerRadius = UDim.new(0, 5)
    setCorner.Parent = settingsButton

    local settingsBody = Instance.new("Frame")
    settingsBody.Position = UDim2.fromOffset(7, 61)
    settingsBody.Size = UDim2.new(1, -14, 0, 91)
    settingsBody.BackgroundColor3 = Color3.fromRGB(29, 33, 41)
    settingsBody.BackgroundTransparency = 0.12
    settingsBody.BorderSizePixel = 0
    settingsBody.Parent = robberCard
    local bodyCorner = Instance.new("UICorner")
    bodyCorner.CornerRadius = UDim.new(0, 5)
    bodyCorner.Parent = settingsBody

    local delayLabel = Instance.new("TextLabel")
    delayLabel.Position = UDim2.fromOffset(7, 5)
    delayLabel.Size = UDim2.new(1, -14, 0, 17)
    delayLabel.BackgroundTransparency = 1
    delayLabel.Text = "功能：触发延迟（秒）"
    delayLabel.Font = Enum.Font.Gotham
    delayLabel.TextSize = 10
    delayLabel.TextColor3 = Color3.fromRGB(210, 215, 225)
    delayLabel.TextXAlignment = Enum.TextXAlignment.Left
    delayLabel.Parent = settingsBody

    local delayInput = Instance.new("TextBox")
    delayInput.Name = "RobberDelay"
    delayInput.Position = UDim2.fromOffset(7, 27)
    delayInput.Size = UDim2.new(0.48, -8, 0, 28)
    delayInput.BackgroundColor3 = Color3.fromRGB(39, 45, 56)
    delayInput.BorderSizePixel = 0
    delayInput.ClearTextOnFocus = false
    delayInput.Font = Enum.Font.Gotham
    delayInput.PlaceholderText = "秒数"
    delayInput.Text = tostring(ATM.Delay)
    delayInput.TextColor3 = C_WHITE
    delayInput.TextSize = 11
    delayInput.Parent = settingsBody
    local inputCorner = Instance.new("UICorner")
    inputCorner.CornerRadius = UDim.new(0, 5)
    inputCorner.Parent = delayInput

    local applyButton = Instance.new("TextButton")
    applyButton.Position = UDim2.new(0.52, 0, 0, 27)
    applyButton.Size = UDim2.new(0.48, -7, 0, 28)
    applyButton.BackgroundColor3 = Color3.fromRGB(0, 145, 95)
    applyButton.BorderSizePixel = 0
    applyButton.Text = "应用延迟"
    applyButton.Font = Enum.Font.GothamBold
    applyButton.TextSize = 10
    applyButton.TextColor3 = C_WHITE
    applyButton.Parent = settingsBody
    local applyCorner = Instance.new("UICorner")
    applyCorner.CornerRadius = UDim.new(0, 5)
    applyCorner.Parent = applyButton

    local robberStatus = Instance.new("TextLabel")
    robberStatus.Name = "RobberStatus"
    robberStatus.Position = UDim2.fromOffset(7, 60)
    robberStatus.Size = UDim2.new(1, -14, 0, 25)
    robberStatus.BackgroundTransparency = 1
    robberStatus.Font = Enum.Font.Gotham
    robberStatus.TextSize = 9
    robberStatus.TextColor3 = ATM.Hooked and Color3.fromRGB(165, 220, 195) or Color3.fromRGB(255, 170, 120)
    robberStatus.TextXAlignment = Enum.TextXAlignment.Left
    robberStatus.TextWrapped = true
    robberStatus.Text = "状态：" .. ATM.Status
    robberStatus.Parent = settingsBody

    local function refreshRobberSwitch()
        switchButton.Text = ATM.Enabled and "开关：开启" or "开关：关闭"
        switchButton.BackgroundColor3 = ATM.Enabled and COLOR_ON or COLOR_OFF
    end
    refreshRobberSwitch()

    keepConnection(switchButton.MouseButton1Click:Connect(function()
        ATM.Enabled = not ATM.Enabled
        CFG.Invasion = ATM.Enabled
        if ATM.Enabled and not ATM.Hooked then installATMHook() end
        refreshRobberSwitch()
        robberStatus.Text = "状态：" .. ATM.Status
    end))

    keepConnection(settingsButton.MouseButton1Click:Connect(function()
        settingsBody.Visible = not settingsBody.Visible
    end))

    keepConnection(applyButton.MouseButton1Click:Connect(function()
        local value = tonumber(delayInput.Text)
        if not value or value < 0 or value > 60 then
            robberStatus.Text = "请输入 0 到 60 之间的数字"
            robberStatus.TextColor3 = Color3.fromRGB(255, 130, 130)
            return
        end
        ATM.Delay = value
        robberStatus.Text = string.format("已应用延迟：%.2f 秒", ATM.Delay)
        robberStatus.TextColor3 = Color3.fromRGB(165, 220, 195)
    end))

    -- 右下：退出入口与版本信息
    local aboutCard = makeCard("AboutCard", "脚本管理", 16 + cardW, 193, 171)
    local exitButton = Instance.new("TextButton")
    exitButton.Position = UDim2.fromOffset(8, 34)
    exitButton.Size = UDim2.new(1, -16, 0, 36)
    exitButton.BackgroundColor3 = Color3.fromRGB(105, 43, 48)
    exitButton.BorderSizePixel = 0
    exitButton.Text = "点击退出脚本"
    exitButton.Font = Enum.Font.GothamBold
    exitButton.TextSize = 11
    exitButton.TextColor3 = C_WHITE
    exitButton.Parent = aboutCard
    local exitCorner = Instance.new("UICorner")
    exitCorner.CornerRadius = UDim.new(0, 6)
    exitCorner.Parent = exitButton

    local upLabel = Instance.new("TextLabel")
    upLabel.Position = UDim2.fromOffset(9, 82)
    upLabel.Size = UDim2.new(1, -18, 0, 25)
    upLabel.BackgroundTransparency = 1
    upLabel.Text = "UP: 2078258146"
    upLabel.Font = Enum.Font.GothamMedium
    upLabel.TextSize = 11
    upLabel.TextColor3 = Color3.fromRGB(215, 220, 230)
    upLabel.TextXAlignment = Enum.TextXAlignment.Left
    upLabel.Parent = aboutCard

    local uiLabel = Instance.new("TextLabel")
    uiLabel.Position = UDim2.fromOffset(9, 111)
    uiLabel.Size = UDim2.new(1, -18, 0, 25)
    uiLabel.BackgroundTransparency = 1
    uiLabel.Text = "UI: GPT-6"
    uiLabel.Font = Enum.Font.GothamMedium
    uiLabel.TextSize = 11
    uiLabel.TextColor3 = C_VIS
    uiLabel.TextXAlignment = Enum.TextXAlignment.Left
    uiLabel.Parent = aboutCard

    keepConnection(exitButton.MouseButton1Click:Connect(function()
        local unloadFn = getgenv and getgenv().ESP_Unload
        if type(unloadFn) == "function" then
            pcall(unloadFn)
        else
            pcall(function() gui:Destroy() end)
        end
    end))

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

    -- 首页延迟状态刷新
    task.spawn(function()
        while gui.Parent do
            local display, color = readPing()
            if pingValue and pingValue.Parent then
                pingValue.Text = display
                pingValue.TextColor3 = color
            end
            task.wait(120)
        end
    end)

    -- 单 GUI 加载提示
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
        if toast and toast.Parent then toast:Destroy() end
    end)

    UI.gui = gui
    UI.btn = btn
    UI.panel = panel
    UI.status = robberStatus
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

print("[ESP + 强盗功能] 加载完成 | Drawing: " .. tostring(HAS_DRAWING)
    .. " | 悬浮球点一下开面板 | 强盗功能: " .. tostring(ATM.Status)
    .. " | 卸载: getgenv().ESP_Unload()")
