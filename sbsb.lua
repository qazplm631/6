--[[============================================================
  Roblox 透视 / 手铐 / 强盗 综合版
  适配：Delta / Arceus X / Fluxus / Hydrogen / Cryptic / Ronix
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
    Invasion    = true,    -- 强盗功能开关
}

--========================= 自动手铐 配置 =========================
local State = { autoCuff = false }
local PoliceConfig = { range = 200, delay = 0.5, combatCheck = false, teleport = false }

local function GetCharacter(player)
    player = player or LP
    local character = player.Character
    if not character then return end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
        or character:FindFirstChild("Torso")
        or character:FindFirstChild("UpperTorso")
    if not humanoid or not root then return end
    return character, humanoid, root
end

local function IsAlive(player)
    local _, humanoid = GetCharacter(player)
    return humanoid ~= nil and humanoid.Health > 0
end

local function inCombat(player, enabled)
    if not enabled then return true end
    return player:GetAttribute("CombatMode") == true
        or player:GetAttribute("Pursuit") == true
end

local autoCuffThread
local function startAutoCuff()
    if autoCuffThread then return end
    autoCuffThread = task.spawn(function()
        while State.autoCuff do
            local _, _, myRoot = GetCharacter(LP)
            local RemoteFolder = game:GetService("ReplicatedStorage"):FindFirstChild("Remote")
            local PlayerFunc = RemoteFolder and RemoteFolder:FindFirstChild("PlayerFunc")
            
            if myRoot and PlayerFunc then
                for _, player in ipairs(Players:GetPlayers()) do
                    if player ~= LP and IsAlive(player) and inCombat(player, PoliceConfig.combatCheck) then
                        local _, _, root = GetCharacter(player)
                        if root and (root.Position - myRoot.Position).Magnitude <= PoliceConfig.range then
                            pcall(function()
                                PlayerFunc:InvokeServer("handcuff", player, false)
                            end)
                        end
                    end
                end

                if PoliceConfig.teleport then
                    local nearest, nearestDist
                    for _, player in ipairs(Players:GetPlayers()) do
                        if player ~= LP and player.Team and player.Team.Name == "Civilian" and (player:GetAttribute("WantedLevel") or 0) > 0 then
                            local _, _, root = GetCharacter(player)
                            if root then
                                local d = (root.Position - myRoot.Position).Magnitude
                                if d <= PoliceConfig.range and (not nearestDist or d < nearestDist) then
                                    nearest, nearestDist = player, d
                                end
                            end
                        end
                    end
                    if nearest then
                        local _, _, targetRoot = GetCharacter(nearest)
                        if targetRoot then
                            myRoot.CFrame = CFrame.new(targetRoot.Position - targetRoot.CFrame.LookVector * 3)
                        end
                    end
                end
            end
            task.wait(PoliceConfig.delay)
        end
        autoCuffThread = nil
    end)
end

--========================= 强盗功能回调 =========================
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

local Canvas = nil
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

local function makeText(size)
    if HAS_DRAWING then
        local t = Drawing.new("Text")
        t.Size = size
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
        boxo = makeRect(false, 3),
        box  = makeRect(false, 1),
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

        local skip = (plr == LP) or (CFG.TeamCheck and myTeam ~= nil and plr.Team == myTeam)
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

                o.boxo.set(bx, by, w, h, C_OUTLINE, CFG.Box)
                o.box.set(bx, by, w, h, color, CFG.Box)
                o.name.set(plr.Name, cx, by - 16, C_WHITE, CFG.Name)

                local ratio = clamp01(hum.Health / math.max(hum.MaxHealth, 1))
                local barW = 2
                local barX = bx - barW - 2
                o.hpBg.set(barX, by, barW, h, C_OUTLINE, CFG.Health, 0.35)
                o.hp.set(barX, by + h * (1 - ratio), barW, h * ratio, hpColor(ratio), CFG.Health, 0.15)

                o.dist.set(string.format("%d m", math.floor(dist)), cx, by + h + 2, color, CFG.Distance)
                o.ray.set(vpCenter.X, vpCenter.Y, cx, by + h, color, CFG.Tracer)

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
    -- 面板高度加长，以容纳下方的“自动手铐”模块
    local panelH = 494 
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

    -- 左上：主页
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

    -- 右上：透视功能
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
                else
                    toggle.Text = label .. " " .. tostring(CFG.MaxDistance)
                    toggle.BackgroundColor3 = Color3.fromRGB(48, 58, 72)
                end
            end

            keepConnection(toggle.MouseButton1Click:Connect(function()
                if kind == "toggle" then
                    CFG[key] = not CFG[key]
                elseif kind == "distance" then
                    distanceIndex = distanceIndex % #distanceSteps + 1
                    CFG.MaxDistance = distanceSteps[distanceIndex]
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

    keepConnection(sortButton.MouseButton1Click:Connect(function()
        reorderMode = not reorderMode
        sortButton.Text = reorderMode and "完成排序" or "调整排序"
        refreshItems()
    end))
    refreshItems()

    -- 左下：强盗功能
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

    -- 右下：脚本管理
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

    -- ==========================================
    -- 底部：自动手铐功能模块
    -- ==========================================
    local cuffCard = Instance.new("Frame")
    cuffCard.Name = "CuffCard"
    cuffCard.Position = UDim2.fromOffset(8, 372)
    cuffCard.Size = UDim2.fromOffset(panelW - 16, 114)
    cuffCard.BackgroundColor3 = Color3.fromRGB(23, 26, 33)
    cuffCard.BackgroundTransparency = 0.02
    cuffCard.BorderSizePixel = 0
    cuffCard.Parent = panel
    
    local ccCorner = Instance.new("UICorner")
    ccCorner.CornerRadius = UDim.new(0, 8)
    ccCorner.Parent = cuffCard
    local ccStroke = Instance.new("UIStroke")
    ccStroke.Color = Color3.fromRGB(53, 59, 71)
    ccStroke.Thickness = 1
    ccStroke.Parent = cuffCard

    local cuffTitle = Instance.new("TextLabel")
    cuffTitle.Position = UDim2.fromOffset(8, 3)
    cuffTitle.Size = UDim2.new(1, -16, 0, 23)
    cuffTitle.BackgroundTransparency = 1
    cuffTitle.Text = "自动手铐功能"
    cuffTitle.Font = Enum.Font.GothamBold
    cuffTitle.TextSize = 12
    cuffTitle.TextColor3 = C_VIS
    cuffTitle.TextXAlignment = Enum.TextXAlignment.Left
    cuffTitle.Parent = cuffCard

    local fullW = panelW - 16
    local btnW = math.floor((fullW - 16 - 16) / 3)
    
    local function makeCuffButton(text, x, onClick)
        local b = Instance.new("TextButton")
        b.Position = UDim2.fromOffset(x, 30)
        b.Size = UDim2.fromOffset(btnW, 28)
        b.BackgroundColor3 = Color3.fromRGB(42, 45, 54)
        b.BorderSizePixel = 0
        b.Font = Enum.Font.GothamMedium
        b.TextSize = 10
        b.TextColor3 = C_WHITE
        b.Text = text
        b.AutoButtonColor = false
        b.Parent = cuffCard
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, 5)
        c.Parent = b
        keepConnection(b.MouseButton1Click:Connect(onClick))
        return b
    end

    local cuffBtn = makeCuffButton("自动铐: 关", 8, function()
        State.autoCuff = not State.autoCuff
        cuffBtn.Text = State.autoCuff and "自动铐: 开" or "自动铐: 关"
        cuffBtn.BackgroundColor3 = State.autoCuff and Color3.fromRGB(0, 105, 70) or Color3.fromRGB(42, 45, 54)
        if State.autoCuff then startAutoCuff() end
    end)

    local combatBtn = makeCuffButton("战斗检测: 关", 8 + btnW + 8, function()
        PoliceConfig.combatCheck = not PoliceConfig.combatCheck
        combatBtn.Text = PoliceConfig.combatCheck and "战斗检测: 开" or "战斗检测: 关"
        combatBtn.BackgroundColor3 = PoliceConfig.combatCheck and Color3.fromRGB(0, 105, 70) or Color3.fromRGB(42, 45, 54)
    end)

    local teleportBtn = makeCuffButton("自动传送: 关", 8 + (btnW + 8) * 2, function()
        PoliceConfig.teleport = not PoliceConfig.teleport
        teleportBtn.Text = PoliceConfig.teleport and "自动传送: 开" or "自动传送: 关"
        teleportBtn.BackgroundColor3 = PoliceConfig.teleport and Color3.fromRGB(0, 105, 70) or Color3.fromRGB(42, 45, 54)
    end)

    local inputW = math.floor((fullW - 16 - 8) / 2)
    
    local rangeBox = Instance.new("TextBox")
    rangeBox.Position = UDim2.fromOffset(8, 66)
    rangeBox.Size = UDim2.fromOffset(inputW, 28)
    rangeBox.BackgroundColor3 = Color3.fromRGB(39, 45, 56)
    rangeBox.BorderSizePixel = 0
    rangeBox.ClearTextOnFocus = false
    rangeBox.Font = Enum.Font.Gotham
    rangeBox.PlaceholderText = "范围 (默认 200)"
    rangeBox.Text = tostring(PoliceConfig.range)
    rangeBox.TextColor3 = C_WHITE
    rangeBox.TextSize = 11
    rangeBox.Parent = cuffCard
    local rCorner = Instance.new("UICorner")
    rCorner.CornerRadius = UDim.new(0, 5)
    rCorner.Parent = rangeBox
    
    keepConnection(rangeBox.FocusLost:Connect(function()
        if not rangeBox or not rangeBox.Parent then return end
        local n = tonumber(rangeBox.Text)
        if n and n > 0 then
            PoliceConfig.range = n
        else
            rangeBox.Text = tostring(PoliceConfig.range)
        end
    end))

    local delayBox = Instance.new("TextBox")
    delayBox.Position = UDim2.fromOffset(8 + inputW + 8, 66)
    delayBox.Size = UDim2.fromOffset(inputW, 28)
    delayBox.BackgroundColor3 = Color3.fromRGB(39, 45, 56)
    delayBox.BorderSizePixel = 0
    delayBox.ClearTextOnFocus = false
    delayBox.Font = Enum.Font.Gotham
    delayBox.PlaceholderText = "间隔秒 (默认 0.5)"
    delayBox.Text = tostring(PoliceConfig.delay)
    delayBox.TextColor3 = C_WHITE
    delayBox.TextSize = 11
    delayBox.Parent = cuffCard
    local dCorner = Instance.new("UICorner")
    dCorner.CornerRadius = UDim.new(0, 5)
    dCorner.Parent = delayBox
    
    keepConnection(delayBox.FocusLost:Connect(function()
        if not delayBox or not delayBox.Parent then return end
        local n = tonumber(delayBox.Text)
        if n and n > 0 then
            PoliceConfig.delay = n
        else
            delayBox.Text = tostring(PoliceConfig.delay)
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
    State.autoCuff = false -- 停止手铐线程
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

print("[综合功能] 加载完成 | Drawing: " .. tostring(HAS_DRAWING)
    .. " | 悬浮球点一下开面板 | 强盗功能: " .. tostring(ATM.Status)
    .. " | 卸载: getgenv().ESP_Unload()")