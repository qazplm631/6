--[[============================================================
  MMHub 综合面板 (Wanted前缀 & 1500m远距离版)
  功能：透视/逃犯/尸体、隐身、无限体力、自动手铐、光环、无限子弹、防摔、防娃娃、捡钱、滑动快速射击
============================================================]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")
local ContextActionService = game:GetService("ContextActionService")
local LocalPlayer = Players.LocalPlayer

if not LocalPlayer then
    Players:GetPropertyChangedSignal("LocalPlayer"):Wait()
    LocalPlayer = Players.LocalPlayer
end

if getgenv and getgenv().MMHub_Unload then 
    pcall(getgenv().MMHub_Unload) 
end

local RemoteFolder = ReplicatedStorage:WaitForChild("Remote", 30)
local PlayerEvent = RemoteFolder and RemoteFolder:FindFirstChild("PlayerEvent", 30)
local PlayerFunc = RemoteFolder and RemoteFolder:FindFirstChild("PlayerFunc", 30)

local CharacterModule, CoreModule, InventoryModule
pcall(function()
    local framework = LocalPlayer:WaitForChild("PlayerScripts", 15):WaitForChild("Framework", 15)
    CharacterModule = require(framework:WaitForChild("Character", 15))
    CoreModule = require(framework:WaitForChild("Core", 15))
    local inv = framework.Character:FindFirstChild("Inventory")
    if inv then 
        InventoryModule = require(inv) 
    end
end)

local State = {
    noRagdoll = false, 
    noFallDamage = false, 
    autoMoney = false, 
    rapidFire = false,
    autoCuff = false, 
    auraEnabled = false, 
    infiniteAmmo = false, 
    stamina = false,
    ghost = false, 
    Invasion = true
}
local RapidFireConfig = { rpm = 1500 }

local Connections = {}
local function keepConnection(c) 
    if c then 
        table.insert(Connections, c) 
    end 
    return c 
end

local function GetCharacter(player)
    player = player or LocalPlayer
    local character = player.Character
    if not character then return end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart") or character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso")
    if not humanoid or not root then return end
    return character, humanoid, root
end

-- 只要模型还在就返回根部件（尸体/倒地也算），专门给自动手铐用
local function GetTargetRoot(player)
    if not player then return nil end
    local character = player.Character
    if character then
        local root = character:FindFirstChild("HumanoidRootPart") or character:FindFirstChild("Torso") or character:FindFirstChild("UpperTorso")
        if root then return root end
    end
    -- 尸体模型被移出 Character 时，按玩家名去 Characters 容器里找
    local chars = workspace:FindFirstChild("Characters")
    local body = chars and chars:FindFirstChild(player.Name)
    if body and body:IsA("Model") then
        return body:FindFirstChild("HumanoidRootPart") or body:FindFirstChild("Torso") or body:FindFirstChild("UpperTorso")
    end
    return nil
end

-- 存活判定：排除尸体、倒地、死亡状态，以及刚重生的目标
local DEATH_ATTRS = {"Dead", "IsDead", "Downed", "Knocked", "Unconscious"}
local spawnGuard = {}
local SPAWN_GUARD = 1.5

local function trackSpawn(player, initial)
    if not player then return end
    -- 脚本刚加载时不为现有玩家加保护期，避免开局 1.5 秒铐不了活人
    if not initial then spawnGuard[player] = os.clock() end
    local function hookHumanoid(char)
        if not char then return end
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum then
            keepConnection(hum.Died:Connect(function()
                spawnGuard[player] = os.clock()
            end))
        end
    end
    keepConnection(player.CharacterAdded:Connect(function(char)
        spawnGuard[player] = os.clock()
        task.delay(0.2, function() pcall(hookHumanoid, char) end)
    end))
    hookHumanoid(player.Character)
end

for _, plr in ipairs(Players:GetPlayers()) do
    pcall(trackSpawn, plr, true)
end
keepConnection(Players.PlayerAdded:Connect(function(plr) pcall(trackSpawn, plr, false) end))
keepConnection(Players.PlayerRemoving:Connect(function(plr) spawnGuard[plr] = nil end))

local function IsAlive(player)
    if not player then return false end
    local guard = spawnGuard[player]
    if guard and (os.clock() - guard) < SPAWN_GUARD then return false end

    local character, humanoid, root = GetCharacter(player)
    if not character or not humanoid or not root then return false end
    if humanoid.Health <= 0 then return false end

    local okState, state = pcall(function() return humanoid:GetState() end)
    if okState and state == Enum.HumanoidStateType.Dead then return false end

    for _, attr in ipairs(DEATH_ATTRS) do
        if player:GetAttribute(attr) == true or character:GetAttribute(attr) == true then
            return false
        end
    end
    return true
end

local function inCombat(player, enabled)
    if not enabled then return true end
    return player:GetAttribute("CombatMode") == true or player:GetAttribute("Pursuit") == true
end

local function targetAllowed(player, onlyPolice, onlyCivilian)
    if not player or player == LocalPlayer then return false end
    if onlyPolice then return player.Team and player.Team.Name == "Police" end
    if onlyCivilian then return player.Team and player.Team.Name == "Civilian" end
    return true
end

local function resolveGuiParent()
    local parent
    pcall(function() if type(gethui) == "function" then parent = gethui() end end)
    if parent then return parent end
    pcall(function() parent = game:FindService("CoreGui") end)
    if parent then return parent end
    return LocalPlayer:WaitForChild("PlayerGui")
end

local ghostRenderConn
local function setGhostVisuals(character, enabled)
    if not character then return end
    pcall(function()
        character:SetAttribute("Invisible", enabled or nil)
        for _, obj in ipairs(character:GetDescendants()) do
            if obj:IsA("BasePart") and obj.Name ~= "HumanoidRootPart" then
                obj.LocalTransparencyModifier = enabled and 0.55 or 0
                obj.Material = enabled and Enum.Material.ForceField or Enum.Material.SmoothPlastic
            elseif obj:IsA("Decal") and obj.Name == "face" then
                obj.Transparency = enabled and 0.55 or 0
            end
        end
    end)
end

local function setGhostMode(enabled)
    State.ghost = enabled
    local character = LocalPlayer.Character
    if not character then return end
    if enabled then
        pcall(function()
            local stuff = ReplicatedStorage:FindFirstChild("Stuff")
            local locations = stuff and stuff:FindFirstChild("Locations")
            local target = locations and locations:GetChildren()[1] or nil
            if PlayerFunc then PlayerFunc:InvokeServer("hideCharacterLocation", target) end
        end)
        pcall(function()
            if InventoryModule and InventoryModule.canEquipSlot then InventoryModule.canEquipSlot(true) end
            if CharacterModule and CharacterModule.lockHumanoidState then CharacterModule.lockHumanoidState("ghostMode", nil) end
            GuiService.TouchControlsEnabled = true
            ContextActionService:UnbindAction("LoadingGuiNoResetOnDeath")
            ContextActionService:UnbindAction("DisableCameraMovementNoResetOnDeath")
        end)
        setGhostVisuals(character, true)
        if ghostRenderConn then ghostRenderConn:Disconnect() end
        ghostRenderConn = RunService.RenderStepped:Connect(function()
            if State.ghost and LocalPlayer.Character then 
                setGhostVisuals(LocalPlayer.Character, true) 
            end
        end)
    else
        if ghostRenderConn then 
            ghostRenderConn:Disconnect() 
            ghostRenderConn = nil 
        end
        pcall(function() if PlayerFunc then PlayerFunc:InvokeServer("hideCharacterLocation", false) end end)
        setGhostVisuals(character, false)
    end
end

local CFG = { 
    Enabled = true, Box = true, Name = true, Health = true, Distance = true, Tracer = false, 
    Skeleton = false, TeamCheck = true, VisCheck = false, ShowFugitive = true, 
    MaxDistance = 1500, -- 默认绘制距离提升到 1500
    FPS = 20 
}
local ATM = { Enabled = State.Invasion, Delay = 0.5, Original = nil, Hooked = false, Status = "未初始化" }

local function installATMHook()
    if ATM.Hooked then return true end
    if not hookfunction or not getcallbackvalue then 
        ATM.Status = "缺少 hook 函数" 
        return false 
    end
    local remote = PlayerFunc
    if not remote then 
        ATM.Status = "未找到 PlayerFunc" 
        return false 
    end
    local ok, callback = pcall(getcallbackvalue, remote, "OnClientInvoke")
    if not ok or type(callback) ~= "function" then 
        ATM.Status = "获取回调失败" 
        return false 
    end
    local okHook, original = pcall(function()
        return hookfunction(callback, function(name, ...)
            if ATM.Enabled and name == "hackingMinigame" then
                if ATM.Delay > 0 then task.wait(ATM.Delay) end
                return true
            end
            return ATM.Original(name, ...)
        end)
    end)
    if not okHook then 
        ATM.Status = "Hook 失败" 
        return false 
    end
    ATM.Original, ATM.Hooked, ATM.Status = original, true, "已就绪"
    return true
end
installATMHook()

local HAS_DRAWING = false
pcall(function() 
    local s = Drawing.new("Square")
    s:Remove()
    HAS_DRAWING = true 
end)

local Canvas = nil
if not HAS_DRAWING then
    local sg = Instance.new("ScreenGui")
    sg.Name, sg.ResetOnSpawn, sg.IgnoreGuiInset, sg.DisplayOrder = "ESP_Canvas", false, true, 999998
    sg.Parent = resolveGuiParent()
    Canvas = sg
end

local C_WHITE, C_VIS, C_HID = Color3.fromRGB(255,255,255), Color3.fromRGB(0, 255, 140), Color3.fromRGB(255, 60, 60)
local C_FUGITIVE = Color3.fromRGB(255, 0, 0)
local C_DEAD = Color3.fromRGB(150, 150, 150)

local function makeRect(filled, thickness)
    if HAS_DRAWING then
        local d = Drawing.new("Square")
        d.Thickness, d.Filled, d.Transparency, d.Visible = thickness or 1, filled, 1, false
        return { 
            set = function(x,y,w,h,c,v,t) 
                d.Position, d.Size, d.Color, d.Transparency, d.Visible = Vector2.new(x,y), Vector2.new(w,h), c, t or 1, v 
            end, 
            remove = function() pcall(function() d:Remove() end) end 
        }
    end
    local f = Instance.new("Frame")
    f.BorderSizePixel, f.BackgroundColor3, f.BackgroundTransparency, f.Visible = 0, C_WHITE, filled and 0.6 or 1, false
    local stroke = nil
    if not filled then 
        stroke = Instance.new("UIStroke", f)
        stroke.Thickness, stroke.Color = thickness or 1, C_WHITE 
    end
    f.Parent = Canvas
    return { 
        set = function(x,y,w,h,c,v,t) 
            f.Position, f.Size = UDim2.fromOffset(math.floor(x),math.floor(y)), UDim2.fromOffset(math.max(0,math.floor(w)),math.max(0,math.floor(h)))
            if filled then f.BackgroundColor3, f.BackgroundTransparency = c, t or 0.6 
            else stroke.Color = c end
            f.Visible = v 
        end, 
        remove = function() f:Destroy() end 
    }
end

local function makeText(size)
    if HAS_DRAWING then
        local t = Drawing.new("Text")
        t.Size, t.Visible = size, false
        pcall(function() t.Center, t.Outline = true, true end)
        return { 
            set = function(txt,x,y,c,v) 
                t.Text, t.Position, t.Color, t.Visible = txt, Vector2.new(x,y), c, v 
            end, 
            remove = function() pcall(function() t:Remove() end) end 
        }
    end
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency, l.Font, l.TextSize, l.TextColor3, l.TextStrokeTransparency, l.AnchorPoint = 1, Enum.Font.GothamBold, size, C_WHITE, 0, Vector2.new(0.5,0)
    l.Size, l.TextXAlignment, l.Visible = UDim2.fromOffset(220, size+6), Enum.TextXAlignment.Center, false
    l.Parent = Canvas
    return { 
        set = function(txt,x,y,c,v) 
            l.Text, l.Position, l.TextColor3, l.Visible = txt, UDim2.fromOffset(math.floor(x),math.floor(y)), c, v 
        end, 
        remove = function() l:Destroy() end 
    }
end

local function makeLine(thickness)
    if HAS_DRAWING then
        local d = Drawing.new("Line")
        d.Thickness, d.Transparency, d.Visible = thickness or 1, 0.85, false
        return { 
            set = function(x1,y1,x2,y2,c,v) 
                d.From, d.To, d.Color, d.Visible = Vector2.new(x1,y1), Vector2.new(x2,y2), c, v 
            end, 
            remove = function() pcall(function() d:Remove() end) end 
        }
    end
    local f = Instance.new("Frame")
    f.BorderSizePixel, f.BackgroundColor3, f.Visible = 0, C_WHITE, false
    f.Parent = Canvas
    return { 
        set = function(x1,y1,x2,y2,c,v) 
            local dx,dy = x2-x1, y2-y1
            f.AnchorPoint, f.Position = Vector2.new(0,0.5), UDim2.fromOffset(math.floor(x1),math.floor(y1))
            f.Size, f.Rotation = UDim2.fromOffset(math.floor(math.sqrt(dx*dx+dy*dy)), thickness or 1), math.deg(math.atan2(dy,dx))
            f.BackgroundColor3, f.Visible = c, v 
        end, 
        remove = function() f:Destroy() end 
    }
end

local OBJ, lastTime = {}, 0
local BONES_R15 = { {"Head","UpperTorso"},{"UpperTorso","LowerTorso"},{"UpperTorso","LeftUpperArm"},{"LeftUpperArm","LeftLowerArm"},{"LeftLowerArm","LeftHand"},{"UpperTorso","RightUpperArm"},{"RightUpperArm","RightLowerArm"},{"RightLowerArm","RightHand"},{"LowerTorso","LeftUpperLeg"},{"LeftUpperLeg","LeftLowerLeg"},{"LeftLowerLeg","LeftFoot"},{"LowerTorso","RightUpperLeg"},{"RightUpperLeg","RightLowerLeg"},{"RightLowerLeg","RightFoot"} }
local BONES_R6 = { {"Head","Torso"},{"Torso","Left Arm"},{"Torso","Right Arm"},{"Torso","Left Leg"},{"Torso","Right Leg"} }

local function newObj()
    local o = { 
        boxo = makeRect(false,3), 
        box = makeRect(false,1), 
        name = makeText(13), 
        hpBg = makeRect(true,1), 
        hp = makeRect(true,1), 
        dist = makeText(12), 
        ray = makeLine(1), 
        bone = {} 
    }
    for i=1,20 do 
        o.bone[i] = makeLine(1) 
    end
    return o
end

local function hideObj(o)
    o.box.set(0,0,0,0,C_WHITE,false)
    o.boxo.set(0,0,0,0,C_WHITE,false)
    o.name.set("",0,0,C_WHITE,false)
    o.hpBg.set(0,0,0,0,C_WHITE,false)
    o.hp.set(0,0,0,0,C_WHITE,false)
    o.dist.set("",0,0,C_WHITE,false)
    o.ray.set(0,0,0,0,C_WHITE,false)
    for i=1,#o.bone do 
        o.bone[i].set(0,0,0,0,C_WHITE,false) 
    end
end

local function dropObj(o)
    o.box.remove()
    o.boxo.remove()
    o.name.remove()
    o.hpBg.remove()
    o.hp.remove()
    o.dist.remove()
    o.ray.remove()
    for i=1,#o.bone do 
        o.bone[i].remove() 
    end
end

-- 玩家离开时，立刻强制销毁他遗留的残影
keepConnection(Players.PlayerRemoving:Connect(function(plr)
    local o = OBJ[plr]
    if o then
        pcall(hideObj, o)
        pcall(dropObj, o)
        OBJ[plr] = nil
    end
end))

local function hpColor(r) 
    return r>0.6 and Color3.fromRGB(0,255,120) or (r>0.3 and Color3.fromRGB(255,200,0) or Color3.fromRGB(255,60,60)) 
end

local function clamp01(x) 
    return x<0 and 0 or (x>1 and 1 or x) 
end

local RAY_PARAMS = RaycastParams.new()
pcall(function() RAY_PARAMS.FilterType = Enum.RaycastFilterType.Exclude end)
pcall(function() RAY_PARAMS.FilterType = Enum.RaycastFilterType.Blacklist end)

local function isVisible(cam, char, pos)
    local list = { cam }
    if LocalPlayer.Character then table.insert(list, LocalPlayer.Character) end
    RAY_PARAMS.FilterDescendantsInstances = list
    local ok, hit = pcall(function() return workspace:Raycast(cam.CFrame.Position, pos - cam.CFrame.Position, RAY_PARAMS) end)
    return not ok or not hit or hit.Instance:IsDescendantOf(char)
end

-- 渲染主循环
local renderConnection = RunService.RenderStepped:Connect(function()
    local t = os.clock()
    if t - lastTime < 1/math.max(CFG.FPS,5) then return end
    lastTime = t
    
    pcall(function()
        local cam = workspace.CurrentCamera
        if not cam then return end
        local vpCenter = Vector2.new(cam.ViewportSize.X * 0.5, cam.ViewportSize.Y)
        local myTeam = LocalPlayer.Team
        
        -- 获取当前服务器所有玩家，用于双重校验清理
        local currentPlayers = {}
        for _, p in ipairs(Players:GetPlayers()) do
            currentPlayers[p] = true
        end
        
        -- 二次防残留：如果发现OBJ里有个玩家已经不在服务器了，直接销毁
        for p, o in pairs(OBJ) do
            if not currentPlayers[p] then
                pcall(hideObj, o)
                pcall(dropObj, o)
                OBJ[p] = nil
            end
        end

        for _, plr in ipairs(Players:GetPlayers()) do
            local o = OBJ[plr] or newObj()
            OBJ[plr] = o
            
            local isFugitive = false
            if plr.Team and plr.Team.Name == "Civilian" then
                local combat = plr:GetAttribute("CombatMode")
                local pursuit = plr:GetAttribute("Pursuit")
                local wanted = tonumber(plr:GetAttribute("WantedLevel")) or 0
                if combat == true or pursuit == true or wanted > 0 then
                    isFugitive = true
                end
            end
            
            local skipTeam = (CFG.TeamCheck and myTeam and plr.Team == myTeam)
            if CFG.ShowFugitive and isFugitive then
                skipTeam = false 
            end
            
            local skip = (plr == LocalPlayer) or skipTeam
            local char = plr.Character
            local hum = char and char:FindFirstChildOfClass("Humanoid")
            local hrp = char and (char:FindFirstChild("HumanoidRootPart") or char:FindFirstChild("Torso") or char:FindFirstChild("UpperTorso"))
            
            if not CFG.Enabled or skip or not char or not hrp then 
                hideObj(o) 
            else
                local head = char:FindFirstChild("Head")
                local sp1, on1 = cam:WorldToViewportPoint((head and head.Position or hrp.Position) + Vector3.new(0,0.7,0))
                local sp2, on2 = cam:WorldToViewportPoint(hrp.Position - Vector3.new(0,3,0))
                local dist = (hrp.Position - cam.CFrame.Position).Magnitude
                
                if (not (on1 or on2)) or sp1.Z <= 0 or sp2.Z <= 0 or dist > CFG.MaxDistance then 
                    hideObj(o) 
                else
                    local h = math.abs(sp2.Y - sp1.Y)
                    -- 放宽高度限制到 2 像素，确保 1500 米外的极小目标不被误删
                    if h < 2 then
                        hideObj(o)
                    else
                        local w, bx, by, cx = h*0.55, sp1.X - h*0.55*0.5, sp1.Y, sp1.X
                        local drawColor = C_VIS
                        local drawName = plr.Name
                        
                        if hum and hum.Health <= 0 then
                            drawColor = C_DEAD
                        elseif CFG.ShowFugitive and isFugitive then 
                            drawName = "[Wanted] " .. plr.Name
                            drawColor = C_FUGITIVE 
                        end
                        
                        if CFG.VisCheck and not isVisible(cam, char, hrp.Position) then 
                            drawColor = C_HID 
                        end

                        o.boxo.set(bx,by,w,h,Color3.new(0,0,0),CFG.Box)
                        o.box.set(bx,by,w,h,drawColor,CFG.Box)
                        o.name.set(drawName,cx,by-18,drawColor,CFG.Name)
                        
                        if hum then
                            local ratio = clamp01(hum.Health / math.max(hum.MaxHealth, 1))
                            o.hpBg.set(bx-4,by,2,h,Color3.new(0,0,0),CFG.Health,0.35)
                            o.hp.set(bx-4,by+h*(1-ratio),2,h*ratio,hpColor(ratio),CFG.Health,0.15)
                        else
                            o.hpBg.set(0,0,0,0,C_WHITE,false)
                            o.hp.set(0,0,0,0,C_WHITE,false)
                        end
                        
                        o.dist.set(string.format("%dm", math.floor(dist)),cx,by+h+4,drawColor,CFG.Distance)
                        o.ray.set(vpCenter.X,vpCenter.Y,cx,by+h,drawColor,CFG.Tracer)
                        
                        local idx = 0
                        if CFG.Skeleton and hum and hum.Health > 0 then
                            for _, pair in ipairs(char:FindFirstChild("UpperTorso") and BONES_R15 or BONES_R6) do
                                idx = idx + 1
                                local a, b, ln = char:FindFirstChild(pair[1]), char:FindFirstChild(pair[2]), o.bone[idx]
                                if a and b and ln then
                                    local pa, oa = cam:WorldToViewportPoint(a.Position)
                                    local pb, ob = cam:WorldToViewportPoint(b.Position)
                                    if oa and ob and pa.Z>0 and pb.Z>0 then 
                                        ln.set(pa.X,pa.Y,pb.X,pb.Y,drawColor,true) 
                                    else 
                                        ln.set(0,0,0,0,drawColor,false) 
                                    end
                                elseif ln then 
                                    ln.set(0,0,0,0,drawColor,false) 
                                end
                            end
                        end
                        for i=idx+1, #o.bone do 
                            o.bone[i].set(0,0,0,0,drawColor,false) 
                        end
                    end
                end
            end
        end
    end)
end)

-- 战斗逻辑
local PoliceConfig = { range = 200, delay = 0.5, combatCheck = false, teleport = false }
local autoCuffThread
local function startAutoCuff()
    if autoCuffThread then return end
    autoCuffThread = task.spawn(function()
        while State.autoCuff do
            local _, _, myRoot = GetCharacter(LocalPlayer)
            if myRoot and PlayerFunc then
                for _, player in ipairs(Players:GetPlayers()) do
                    -- 故意不判断存活：尸体、倒地、正在死亡动画里的目标同样要能铐
                    if player ~= LocalPlayer and inCombat(player, PoliceConfig.combatCheck) then
                        local root = GetTargetRoot(player)
                        if root and (root.Position - myRoot.Position).Magnitude <= PoliceConfig.range then
                            pcall(function() PlayerFunc:InvokeServer("handcuff", player, false) end)
                        end
                    end
                end
                if PoliceConfig.teleport then
                    local nearest, nearestDist
                    for _, player in ipairs(Players:GetPlayers()) do
                        if player ~= LocalPlayer and player.Team and player.Team.Name == "Civilian" and (player:GetAttribute("WantedLevel") or 0) > 0 then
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

local CombatConfig = { auraRange = 50, auraDamage = 5, auraInterval = 0.05, auraOnlyPolice = false, auraOnlyCivilian = false, auraCombatCheck = false }

local lastAmmoTime, lastRapidTime, lastStaminaTime, lastAuraTime = 0, 0, 0, 0
local mainLoopConnection = RunService.Heartbeat:Connect(function()
    local now = tick()
    
    if State.stamina and CoreModule and now - lastStaminaTime > 0.2 then
        pcall(function() CoreModule.stamina = 100 end)
        lastStaminaTime = now
    end
    
    if State.infiniteAmmo and now - lastAmmoTime > 0.2 then
        local characters = workspace:FindFirstChild("Characters")
        local charFolder = characters and characters:FindFirstChild(LocalPlayer.Name)
        if charFolder then
            for _, gun in ipairs(charFolder:GetChildren()) do
                local config = gun:FindFirstChild("Config")
                if config then
                    local ammo, total = config:FindFirstChild("Ammo"), config:FindFirstChild("TotalAmmo")
                    if ammo then pcall(function() ammo.Value = math.huge end) end
                    if total then pcall(function() total.Value = math.huge end) end
                end
            end
        end
        lastAmmoTime = now
    end
    
    if State.rapidFire and now - lastRapidTime > 0.5 then
        if getgc then
            local targetRPM = tonumber(RapidFireConfig.rpm) or 1500
            for _, tbl in pairs(getgc(true)) do
                if type(tbl) == "table" then
                    if rawget(tbl, "SHOOT_MODE") ~= nil then pcall(function() rawset(tbl, "SHOOT_MODE", 2) end) end
                    if rawget(tbl, "RPM") ~= nil then pcall(function() rawset(tbl, "RPM", targetRPM) end) end
                end
            end
        end
        lastRapidTime = now
    end
    
    if State.auraEnabled and PlayerEvent and now - lastAuraTime > CombatConfig.auraInterval then
        local _, _, myRoot = GetCharacter(LocalPlayer)
        if myRoot then
            local nearest, nearestDist
            for _, player in ipairs(Players:GetPlayers()) do
                if targetAllowed(player, CombatConfig.auraOnlyPolice, CombatConfig.auraOnlyCivilian) and IsAlive(player) and inCombat(player, CombatConfig.auraCombatCheck) then
                    local _, _, root = GetCharacter(player)
                    if root then
                        local dist = (root.Position - myRoot.Position).Magnitude
                        if dist <= CombatConfig.auraRange and (not nearestDist or dist < nearestDist) then 
                            nearestDist, nearest = dist, player 
                        end
                    end
                end
            end
            if nearest then
                local _, _, root = GetCharacter(nearest)
                local myPos = myRoot.Position
                pcall(function()
                    PlayerEvent:FireServer("damage", { bodyParts = {{"Head", 1}}, shotCode = {myPos, (root.Position - myPos).Unit}, pos = root.Position, target = nearest, damageFactor = CombatConfig.auraDamage, bulletProofTool = false })
                end)
            end
        end
        lastAuraTime = now
    end
end)

-- 防摔防娃娃
local originalRagdollActivate, originalRagdollActivateServer
pcall(function()
    local Ragdoll = require(ReplicatedStorage.Modules.Ragdoll)
    originalRagdollActivate = Ragdoll.activate
    originalRagdollActivateServer = Ragdoll.activateServer
    Ragdoll.activate = function(character, enable, duration, ...)
        if State.noRagdoll and enable then return end
        return originalRagdollActivate(character, enable, duration, ...)
    end
    if originalRagdollActivateServer then
        Ragdoll.activateServer = function(character, enable, duration, ...)
            if State.noRagdoll and enable then return end
            return originalRagdollActivateServer(character, enable, duration, ...)
        end
    end
end)

local oldDamageNamecall
pcall(function()
    local mt = getrawmetatable(game)
    if mt and setreadonly then
        oldDamageNamecall = mt.__namecall
        setreadonly(mt, false)
        mt.__namecall = newcclosure(function(self, ...)
            local args = {...}
            local method = getnamecallmethod()
            if State.noFallDamage and method == "FireServer" and tostring(self) == "PlayerEvent" and args[1] == "takeDamage" then 
                return nil 
            end
            return oldDamageNamecall(self, ...)
        end)
        setreadonly(mt, true)
    end
end)

-- 自动捡钱
local function getPromptPosition(prompt)
    if not prompt or not prompt.Parent then return end
    local parent = prompt.Parent
    if parent:IsA("BasePart") then return parent.Position end
    if parent:IsA("Attachment") then return parent.WorldPosition end
    if parent:IsA("Model") then
        local part = parent.PrimaryPart or parent:FindFirstChildWhichIsA("BasePart")
        if part then return part.Position end
    end
end

local function firePrompt(prompt)
    if not prompt then return end
    pcall(function()
        if fireproximityprompt then 
            fireproximityprompt(prompt, 0) 
        else
            prompt.HoldDuration = 0
            prompt:InputHoldBegin()
            task.wait(0.1)
            prompt:InputHoldEnd()
        end
    end)
end

local function teleportTo(pos)
    local character, _, root = GetCharacter(LocalPlayer)
    if not character or not root or not pos then return end
    local cf = CFrame.new(pos + Vector3.new(0, 3, 0))
    character:PivotTo(cf)
    pcall(function()
        if PlayerEvent then
            local id = ((character:GetAttribute("CharPivotToId") or 0) + 1) % 100
            character:SetAttribute("CharPivotToId", id)
            PlayerEvent:FireServer("charPivotTo", cf, character, id)
        end
    end)
end

local autoMoneyThread = task.spawn(function()
    while true do
        if State.autoMoney then
            local _, _, root = GetCharacter(LocalPlayer)
            if root then
                local bestPrompt, bestDist
                for _, obj in ipairs(workspace:GetDescendants()) do
                    if obj:IsA("ProximityPrompt") and (obj.Name == "CashDrop" or obj.Name == "GetItem") then
                        local pos = getPromptPosition(obj)
                        if pos then
                            local dist = (root.Position - pos).Magnitude
                            if not bestDist or dist < bestDist then 
                                bestDist, bestPrompt = dist, obj 
                            end
                        end
                    end
                end
                if bestPrompt and bestDist and bestDist < 60 then
                    if bestDist > 8 then 
                        teleportTo(getPromptPosition(bestPrompt))
                        task.wait(0.3) 
                    end
                    firePrompt(bestPrompt)
                end
            end
        end
        task.wait(0.5)
    end
end)

--==============================================================
-- 多配置存档系统
-- 文件直接写在执行器工作目录：MMHub_CFG_<配置名>.json
-- 支持多个配置：保存 / 覆盖 / 列表 / 加载 / 删除
--==============================================================
local HttpSvc = game:GetService("HttpService")
local CFG_PREFIX = "MMHub_CFG_"
local CFG_EXT = ".json"

local CFG_TABLES = {
    CFG = CFG,
    ATM = ATM,
    State = State,
    RapidFire = RapidFireConfig,
    Police = PoliceConfig,
    Combat = CombatConfig
}

local CFG_FIELDS = {
    CFG = {"Enabled", "Box", "Name", "Health", "Distance", "Tracer", "Skeleton", "TeamCheck", "VisCheck", "ShowFugitive", "MaxDistance", "FPS"},
    ATM = {"Enabled", "Delay"},
    State = {"noRagdoll", "noFallDamage", "autoMoney", "rapidFire", "autoCuff", "auraEnabled", "infiniteAmmo", "stamina", "ghost", "Invasion"},
    RapidFire = {"rpm"},
    Police = {"range", "delay", "combatCheck", "teleport"},
    Combat = {"auraRange", "auraDamage", "auraInterval", "auraOnlyPolice", "auraOnlyCivilian", "auraCombatCheck"}
}

local function sanitizeName(name)
    local s = tostring(name or "")
    s = s:gsub("[\\/:*?\"<>|%c]", ""):gsub("%s+", " ")
    s = s:gsub("^%s+", ""):gsub("%s+$", "")
    if #s > 32 then s = s:sub(1, 32) end
    return s
end

local function cfgPath(name)
    return CFG_PREFIX .. name .. CFG_EXT
end

-- 收集当前所有面板配置
local function collectConfig(profileName)
    local data = { version = 1, profile = profileName, savedAt = os.time() }
    for section, fields in pairs(CFG_FIELDS) do
        local src = CFG_TABLES[section]
        local dst = {}
        if src then
            for _, key in ipairs(fields) do
                local v = src[key]
                local tv = type(v)
                if tv == "boolean" or tv == "number" or tv == "string" then
                    dst[key] = v
                end
            end
        end
        data[section] = dst
    end
    return data
end

-- 把读到的配置写回各个表（带类型校验）
local function applyConfig(data)
    local changed = 0
    local ghostBefore = State.ghost and true or false
    for section, fields in pairs(CFG_FIELDS) do
        local src = data[section]
        local dst = CFG_TABLES[section]
        if type(src) == "table" and dst then
            for _, key in ipairs(fields) do
                local v = src[key]
                local cur = dst[key]
                local ct = type(cur)
                if ct == "number" then
                    local n = tonumber(v)
                    if n then dst[key] = n; changed = changed + 1 end
                elseif ct == "boolean" then
                    if type(v) == "boolean" then dst[key] = v; changed = changed + 1 end
                elseif ct == "string" then
                    if v ~= nil then dst[key] = tostring(v); changed = changed + 1 end
                end
            end
        end
    end

    -- 「强盗」开关在两张表里是镜像关系
    local invasion
    if type(data.State) == "table" and type(data.State.Invasion) == "boolean" then
        invasion = data.State.Invasion
    elseif type(data.ATM) == "table" and type(data.ATM.Enabled) == "boolean" then
        invasion = data.ATM.Enabled
    end
    if invasion ~= nil then
        State.Invasion = invasion
        ATM.Enabled = invasion
    end

    -- 加载后补上状态类功能的副作用（只在状态真的变化时才执行，避免多余请求）
    local ghostNow = State.ghost and true or false
    if ghostNow ~= ghostBefore then
        pcall(function() setGhostMode(ghostNow) end)
    end
    if State.autoCuff then pcall(startAutoCuff) end
    return changed
end

local ConfigStore = {}

ConfigStore.available = (type(writefile) == "function") and (type(readfile) == "function")

function ConfigStore.path(name)
    return cfgPath(name)
end

function ConfigStore.clean(name)
    return sanitizeName(name)
end

function ConfigStore.list()
    local out = {}
    if type(listfiles) ~= "function" then return out end
    local ok, files = pcall(listfiles)
    if not ok or type(files) ~= "table" then
        ok, files = pcall(listfiles, "")
    end
    if not ok or type(files) ~= "table" then return out end

    local extEsc = CFG_EXT:gsub("(%p)", "%%%1")
    local pattern = "^" .. CFG_PREFIX .. "(.*)" .. extEsc .. "$"
    local seen = {}
    for _, entry in ipairs(files) do
        local raw = tostring(entry)
        local s = raw:gsub("\\", "/")
        local base = s:match("([^/]+)$") or s
        local name = base:match(pattern)
        if name and name ~= "" and not seen[name] then
            seen[name] = true
            table.insert(out, { name = name, path = raw })
        end
    end
    table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
    return out
end

function ConfigStore.save(name)
    if type(writefile) ~= "function" then return false, "当前执行器不支持 writefile" end
    local clean = sanitizeName(name)
    if clean == "" then return false, "请先输入配置名" end

    local okEnc, json = pcall(function() return HttpSvc:JSONEncode(collectConfig(clean)) end)
    if not okEnc or type(json) ~= "string" then return false, "配置编码失败" end

    local okWrite, err = pcall(writefile, cfgPath(clean), json)
    if not okWrite then return false, "写入失败: " .. tostring(err) end
    return true, clean
end

function ConfigStore.load(name, path)
    if type(readfile) ~= "function" then return false, "当前执行器不支持 readfile" end
    local tried, content
    if path and path ~= "" then
        local ok, c = pcall(readfile, path)
        if ok and type(c) == "string" then content = c end
    end
    if not content then
        local ok, c = pcall(readfile, cfgPath(name))
        if ok and type(c) == "string" then content = c end
    end
    if not content or content == "" then return false, "读取失败，文件可能已删除" end

    local okDec, data = pcall(function() return HttpSvc:JSONDecode(content) end)
    if not okDec or type(data) ~= "table" then return false, "配置内容不是有效 JSON" end

    local changed = applyConfig(data)
    return true, string.format("已加载 %s（%d 项）", name, changed)
end

function ConfigStore.delete(path, name)
    local target = path
    if (not target) or target == "" then target = cfgPath(name or "") end
    if type(delfile) ~= "function" then return false, "当前执行器不支持 delfile" end
    local ok, err = pcall(delfile, target)
    if not ok then return false, "删除失败: " .. tostring(err) end
    return true
end

local function mountUI()
--==============================================================
-- UI 构建 · MMHub 2.0 现代面板
-- 深色卡片 / 侧栏导航 / 自绘开关 / 动效 / 通知
--==============================================================
local TweenService = game:GetService("TweenService")

local guiParent = resolveGuiParent()
local oldGui = guiParent:FindFirstChild("MMHub_Main_UI")
if oldGui then oldGui:Destroy() end

local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn, gui.IgnoreGuiInset, gui.DisplayOrder = "MMHub_Main_UI", false, true, 999999
-- 关键：Sibling 模式下子元素永远绘制在父元素之上，避免卡片背景盖住文字
pcall(function() gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling end)
gui.Parent = guiParent

local Theme = {
    bg = Color3.fromRGB(14, 16, 21),
    surface = Color3.fromRGB(21, 24, 31),
    surface2 = Color3.fromRGB(31, 35, 45),
    surface3 = Color3.fromRGB(41, 46, 58),
    stroke = Color3.fromRGB(46, 51, 64),
    text = Color3.fromRGB(237, 241, 247),
    sub = Color3.fromRGB(132, 141, 159),
    accent = Color3.fromRGB(74, 222, 128),
    accent2 = Color3.fromRGB(45, 212, 191),
    danger = Color3.fromRGB(248, 90, 98),
    warn = Color3.fromRGB(250, 190, 88)
}

local function corner(obj, r)
    local c = Instance.new("UICorner", obj)
    c.CornerRadius = UDim.new(0, r)
    return c
end

local function stroke(obj, color, thickness, transparency)
    local s = Instance.new("UIStroke", obj)
    s.Color, s.Thickness, s.Transparency = color, thickness or 1, transparency or 0
    pcall(function() s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border end)
    return s
end

local function grad(obj, c1, c2, rot)
    local g = Instance.new("UIGradient", obj)
    g.Color = ColorSequence.new(c1, c2)
    g.Rotation = rot or 0
    return g
end

local function viewportSize()
    local ok, w, h = pcall(function()
        local size = workspace.CurrentCamera.ViewportSize
        return size.X, size.Y
    end)
    if ok and type(w) == "number" and type(h) == "number" then return w, h end
    return 900, 520
end

local VW, VH = viewportSize()
local PANEL_W = math.clamp(math.floor(VW - 56), 288, 392)
local PANEL_H = math.clamp(math.floor(VH - 64), 300, 470)
local SIDEBAR_W, HEADER_H, FOOTER_H = 82, 52, 26
local CONTENT_H = PANEL_H - HEADER_H - FOOTER_H

--==============================================================
-- 悬浮球
--==============================================================
local orb = Instance.new("TextButton", gui)
orb.Name = "MMHub_Orb"
orb.Size, orb.Position = UDim2.fromOffset(46, 46), UDim2.new(0, 14, 0.5, -23)
orb.BackgroundColor3, orb.BackgroundTransparency = Theme.surface, 0
orb.Text, orb.Font, orb.TextSize, orb.TextColor3 = "M", Enum.Font.GothamBlack, 17, Theme.text
orb.BorderSizePixel, orb.AutoButtonColor = 0, false
orb.ZIndex = 5
corner(orb, 23)
local orbStroke = stroke(orb, Theme.accent, 1.6, 0.15)
local orbInner = Instance.new("Frame", orb)
orbInner.Size, orbInner.Position, orbInner.BackgroundTransparency, orbInner.BorderSizePixel = UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), 1, 0
orbInner.ZIndex = 4
corner(orbInner, 23)
stroke(orbInner, Theme.accent2, 1, 0.82)

task.spawn(function()
    local t = 0
    while gui and gui.Parent and orbStroke and orbStroke.Parent do
        t = t + 0.07
        orbStroke.Transparency = 0.22 + 0.38 * (0.5 + 0.5 * math.sin(t))
        task.wait(0.07)
    end
end)

--==============================================================
-- 主面板
--==============================================================
local panel = Instance.new("Frame", gui)
panel.Name = "MMHub_Panel"
panel.Size, panel.AnchorPoint, panel.Position = UDim2.fromOffset(PANEL_W, PANEL_H), Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
panel.BackgroundColor3, panel.BackgroundTransparency, panel.Visible = Theme.bg, 0, false
panel.BorderSizePixel, panel.ClipsDescendants = 0, true
panel.ZIndex = 10
corner(panel, 14)
local panelStroke = stroke(panel, Theme.stroke, 1, 0.1)

local header = Instance.new("Frame", panel)
header.Size, header.Position, header.BackgroundTransparency, header.BorderSizePixel = UDim2.new(1, 0, 0, HEADER_H), UDim2.fromOffset(0, 0), 1, 0
header.ZIndex = 11

local logo = Instance.new("Frame", header)
logo.Size, logo.Position, logo.BackgroundColor3, logo.BorderSizePixel = UDim2.fromOffset(26, 26), UDim2.fromOffset(14, 13), Theme.accent, 0
logo.ZIndex = 11
corner(logo, 8)
grad(logo, Theme.accent, Theme.accent2, 35)
local logoText = Instance.new("TextLabel", logo)
logoText.Size, logoText.BackgroundTransparency = UDim2.fromScale(1, 1), 1
logoText.Text, logoText.Font, logoText.TextSize, logoText.TextColor3 = "M", Enum.Font.GothamBlack, 14, Color3.fromRGB(10, 24, 16)
logoText.ZIndex = 12

local title = Instance.new("TextLabel", header)
title.Size, title.Position, title.BackgroundTransparency = UDim2.new(1, -110, 0, 16), UDim2.fromOffset(48, 10), 1
title.Text, title.Font, title.TextSize, title.TextColor3, title.TextXAlignment = "MM HUB", Enum.Font.GothamBold, 14, Theme.text, Enum.TextXAlignment.Left
title.ZIndex = 11

local subtitle = Instance.new("TextLabel", header)
subtitle.Size, subtitle.Position, subtitle.BackgroundTransparency = UDim2.new(1, -110, 0, 12), UDim2.fromOffset(48, 27), 1
subtitle.Text, subtitle.Font, subtitle.TextSize, subtitle.TextColor3, subtitle.TextXAlignment = "COMPREHENSIVE PANEL · v2.0", Enum.Font.Gotham, 8, Theme.sub, Enum.TextXAlignment.Left
subtitle.ZIndex = 11

local closeBtn = Instance.new("TextButton", header)
closeBtn.Size, closeBtn.Position, closeBtn.BackgroundColor3, closeBtn.Text = UDim2.fromOffset(24, 24), UDim2.new(1, -38, 0, 14), Theme.surface2, "×"
closeBtn.BorderSizePixel, closeBtn.Font, closeBtn.TextSize, closeBtn.TextColor3, closeBtn.AutoButtonColor = 0, Enum.Font.GothamBold, 15, Theme.sub, false
closeBtn.ZIndex = 11
corner(closeBtn, 7)

local headerLine = Instance.new("Frame", panel)
headerLine.Size, headerLine.Position, headerLine.BackgroundColor3, headerLine.BackgroundTransparency, headerLine.BorderSizePixel = UDim2.new(1, -28, 0, 1), UDim2.fromOffset(14, HEADER_H), Theme.stroke, 0.25, 0
headerLine.ZIndex = 11

local content = Instance.new("Frame", panel)
content.Size, content.Position, content.BackgroundTransparency, content.BorderSizePixel = UDim2.new(1, -SIDEBAR_W, 1, -HEADER_H - FOOTER_H), UDim2.fromOffset(SIDEBAR_W, HEADER_H), 1, 0
content.ZIndex = 11

local sidebar = Instance.new("Frame", panel)
sidebar.Size, sidebar.Position, sidebar.BackgroundTransparency, sidebar.BorderSizePixel = UDim2.new(0, SIDEBAR_W, 1, -HEADER_H - FOOTER_H), UDim2.fromOffset(0, HEADER_H), 1, 0
sidebar.ZIndex = 11

local sideLine = Instance.new("Frame", sidebar)
sideLine.Size, sideLine.Position, sideLine.BackgroundColor3, sideLine.BackgroundTransparency, sideLine.BorderSizePixel = UDim2.new(0, 1, 1, -24), UDim2.new(1, -1, 0, 12), Theme.stroke, 0.55, 0
sideLine.ZIndex = 11

local footer = Instance.new("Frame", panel)
footer.Size, footer.Position, footer.BackgroundTransparency, footer.BorderSizePixel = UDim2.new(1, 0, 0, FOOTER_H), UDim2.new(0, 0, 1, -FOOTER_H), 1, 0
footer.ZIndex = 11

local footerLine = Instance.new("Frame", footer)
footerLine.Size, footerLine.Position, footerLine.BackgroundColor3, footerLine.BackgroundTransparency, footerLine.BorderSizePixel = UDim2.new(1, -28, 0, 1), UDim2.fromOffset(14, 0), Theme.stroke, 0.25, 0
footerLine.ZIndex = 11

local footerDot = Instance.new("Frame", footer)
footerDot.Size, footerDot.Position, footerDot.BackgroundColor3, footerDot.BorderSizePixel = UDim2.fromOffset(5, 5), UDim2.fromOffset(14, 11), Theme.accent, 0
footerDot.ZIndex = 11
corner(footerDot, 3)

local footerText = Instance.new("TextLabel", footer)
footerText.Size, footerText.Position, footerText.BackgroundTransparency = UDim2.fromOffset(120, 12), UDim2.fromOffset(24, 7), 1
footerText.Text, footerText.Font, footerText.TextSize, footerText.TextColor3, footerText.TextXAlignment = "SIGNAL OK", Enum.Font.GothamMedium, 8, Theme.sub, Enum.TextXAlignment.Left
footerText.ZIndex = 11

local footerRight = Instance.new("TextLabel", footer)
footerRight.Size, footerRight.Position, footerRight.BackgroundTransparency = UDim2.new(1, -150, 0, 12), UDim2.new(0, 140, 0, 7), 1
footerRight.Text, footerRight.Font, footerRight.TextSize, footerRight.TextColor3, footerRight.TextXAlignment = "MMHUB CORE", Enum.Font.GothamMedium, 8, Theme.sub, Enum.TextXAlignment.Right
footerRight.ZIndex = 11

--==============================================================
-- 导航
--==============================================================
local pages, navItems = {}, {}

local function makePage(i)
    local pg = Instance.new("ScrollingFrame", content)
    pg.Name = "Page" .. i
    pg.Size, pg.Position, pg.BackgroundTransparency, pg.BorderSizePixel = UDim2.fromScale(1, 1), UDim2.fromOffset(0, 0), 1, 0
    pg.ScrollBarThickness, pg.CanvasSize, pg.Visible = 2, UDim2.new(0, 0, 0, 0), (i == 1)
    pg.ScrollBarImageColor3, pg.ScrollBarImageTransparency = Theme.accent, 0.35
    pg.ZIndex = 11
    pcall(function() pg.AutomaticCanvasSize = Enum.AutomaticSize.Y end)
    local pad = Instance.new("UIPadding", pg)
    pad.PaddingTop, pad.PaddingBottom, pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 10), UDim.new(0, 10), UDim.new(0, 10), UDim.new(0, 10)
    local lay = Instance.new("UIListLayout", pg)
    lay.Padding, lay.SortOrder = UDim.new(0, 10), Enum.SortOrder.LayoutOrder
    pages[i] = pg
    return pg
end

local function showPage(index)
    for i, pg in ipairs(pages) do pg.Visible = (i == index) end
    for i, item in ipairs(navItems) do
        local on = (i == index)
        item.btn.BackgroundTransparency = on and 0 or 1
        item.bar.Visible = on
        item.code.TextColor3 = on and Theme.accent or Theme.sub
        item.name.TextColor3 = on and Theme.text or Theme.sub
    end
end

local navDefs = { {"ESP", "透视"}, {"CMB", "战斗"}, {"SYS", "功能"}, {"CFG", "配置"} }
for i, def in ipairs(navDefs) do
    local b = Instance.new("TextButton", sidebar)
    b.Name = "Nav" .. i
    b.Size, b.Position = UDim2.fromOffset(SIDEBAR_W - 16, 44), UDim2.fromOffset(8, 8 + (i - 1) * 48)
    b.BackgroundColor3, b.BackgroundTransparency, b.BorderSizePixel, b.AutoButtonColor = Theme.surface, 1, 0, false
    b.Text, b.ZIndex = "", 11
    corner(b, 8)

    local bar = Instance.new("Frame", b)
    bar.Size, bar.Position, bar.BackgroundColor3, bar.BorderSizePixel = UDim2.fromOffset(3, 18), UDim2.new(0, 0, 0.5, 0), Theme.accent, 0
    bar.Visible, bar.ZIndex = (i == 1), 12
    corner(bar, 2)

    local code = Instance.new("TextLabel", b)
    code.Size, code.Position, code.BackgroundTransparency = UDim2.new(1, -14, 0, 10), UDim2.fromOffset(12, 8), 1
    code.Text, code.Font, code.TextSize, code.TextColor3, code.TextXAlignment = def[1], Enum.Font.GothamMedium, 8, (i == 1) and Theme.accent or Theme.sub, Enum.TextXAlignment.Left
    code.ZIndex = 12

    local name = Instance.new("TextLabel", b)
    name.Size, name.Position, name.BackgroundTransparency = UDim2.new(1, -14, 0, 15), UDim2.fromOffset(12, 20), 1
    name.Text, name.Font, name.TextSize, name.TextColor3, name.TextXAlignment = def[2], Enum.Font.GothamBold, 11, (i == 1) and Theme.text or Theme.sub, Enum.TextXAlignment.Left
    name.ZIndex = 12

    keepConnection(b.MouseButton1Click:Connect(function() showPage(i) end))
    navItems[i] = { btn = b, bar = bar, code = code, name = name }
    makePage(i)
end
showPage(1)

--==============================================================
-- 通用组件
--==============================================================
local UI_SYNC = {}
local function registerSync(fn) table.insert(UI_SYNC, fn) end
local function syncAll()
    for _, fn in ipairs(UI_SYNC) do pcall(fn) end
end

local function makeCard(page, code, name)
    local card = Instance.new("Frame", page)
    card.Size, card.BackgroundColor3, card.BackgroundTransparency, card.BorderSizePixel = UDim2.new(1, 0, 0, 0), Theme.surface, 0.15, 0
    card.AutomaticSize = Enum.AutomaticSize.Y
    card.ZIndex = 12
    corner(card, 10)
    stroke(card, Theme.stroke, 1, 0.45)

    local pad = Instance.new("UIPadding", card)
    pad.PaddingTop, pad.PaddingBottom, pad.PaddingLeft, pad.PaddingRight = UDim.new(0, 10), UDim.new(0, 10), UDim.new(0, 12), UDim.new(0, 12)
    local lay = Instance.new("UIListLayout", card)
    lay.Padding, lay.SortOrder = UDim.new(0, 2), Enum.SortOrder.LayoutOrder

    local head = Instance.new("Frame", card)
    head.Size, head.BackgroundTransparency, head.BorderSizePixel = UDim2.new(1, 0, 0, 22), 1, 0
    head.ZIndex = 13
    local c = Instance.new("TextLabel", head)
    c.Size, c.Position, c.BackgroundTransparency = UDim2.new(1, 0, 0, 10), UDim2.fromOffset(0, 0), 1
    c.Text, c.Font, c.TextSize, c.TextColor3, c.TextXAlignment = code, Enum.Font.GothamMedium, 8, Theme.accent, Enum.TextXAlignment.Left
    c.ZIndex = 14

    local n = Instance.new("TextLabel", head)
    n.Size, n.Position, n.BackgroundTransparency = UDim2.new(1, 0, 0, 12), UDim2.fromOffset(0, 10), 1
    n.Text, n.Font, n.TextSize, n.TextColor3, n.TextXAlignment = name, Enum.Font.GothamBold, 10, Theme.sub, Enum.TextXAlignment.Left
    n.ZIndex = 14
    return card
end

local function row(parent, height)
    local r = Instance.new("Frame", parent)
    r.Size, r.BackgroundTransparency, r.BorderSizePixel = UDim2.new(1, 0, 0, height), 1, 0
    r.ZIndex = 13
    return r
end

local function labelAt(parent, text, y, height, size, color, widthPad)
    local l = Instance.new("TextLabel", parent)
    l.Size, l.Position, l.BackgroundTransparency = UDim2.new(1, -(widthPad or 52), 0, height), UDim2.fromOffset(0, y), 1
    l.Text, l.Font, l.TextSize, l.TextColor3, l.TextXAlignment = text, Enum.Font.GothamMedium, size or 11, color or Theme.text, Enum.TextXAlignment.Left
    l.TextTruncate, l.ZIndex = Enum.TextTruncate.AtEnd, 14
    return l
end

--==============================================================
-- 开关 / 输入框 / 滑块 / 按钮
--==============================================================
local showConfirm  -- 前向声明，实际实现见「危险功能二次确认弹窗」

local function addSwitch(parent, label, sub, tbl, key, onChange, dangerText)
    local r = row(parent, sub and 46 or 40)
    labelAt(r, label, sub and 6 or 12, 16, 11, Theme.text, 52)
    if sub then labelAt(r, sub, 24, 12, 9, Theme.sub, 52) end

    local hit = Instance.new("TextButton", r)
    hit.Name = "SW_" .. tostring(key)
    hit.Size, hit.BackgroundTransparency, hit.BorderSizePixel, hit.Text, hit.AutoButtonColor = UDim2.fromScale(1, 1), 1, 0, "", false
    hit.ZIndex = 14

    local track = Instance.new("Frame", hit)
    track.Name = "Track_" .. tostring(key)
    track.Size, track.Position, track.AnchorPoint, track.BackgroundColor3, track.BorderSizePixel = UDim2.fromOffset(38, 20), UDim2.new(1, -2, 0.5, 0), Vector2.new(1, 0.5), Theme.surface2, 0
    track.ZIndex = 15
    corner(track, 10)

    local knob = Instance.new("Frame", track)
    knob.Name = "Knob_" .. tostring(key)
    knob.Size, knob.Position, knob.BackgroundColor3, knob.BorderSizePixel = UDim2.fromOffset(16, 16), UDim2.fromOffset(2, 2), Theme.text, 0
    knob.ZIndex = 16
    corner(knob, 8)

    local function paint(animate)
        local on = tbl[key] and true or false
        local goalPos = on and UDim2.fromOffset(20, 2) or UDim2.fromOffset(2, 2)
        local goalColor = on and Theme.accent or Theme.surface2
        if animate then
            TweenService:Create(knob, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = goalPos }):Play()
            TweenService:Create(track, TweenInfo.new(0.15), { BackgroundColor3 = goalColor }):Play()
        else
            knob.Position, track.BackgroundColor3 = goalPos, goalColor
        end
    end
    paint(false)

    keepConnection(hit.MouseButton1Click:Connect(function()
        if not hit or not hit.Parent then return end
        local target = not (tbl[key] and true or false)
        local function commit()
            tbl[key] = target
            paint(true)
            if onChange then pcall(onChange, target) end
        end
        if dangerText and target then
            showConfirm(dangerText, commit)
        else
            commit()
        end
    end))
    registerSync(function() paint(false) end)
    return r
end

local function addInput(parent, label, placeholder, tbl, key, onChange)
    local r = row(parent, 44)
    labelAt(r, label, 14, 16, 11, Theme.text, 108)

    local box = Instance.new("TextBox", r)
    box.Name = "IN_" .. tostring(key)
    box.Size, box.Position, box.AnchorPoint = UDim2.fromOffset(96, 28), UDim2.new(1, 0, 0.5, 0), Vector2.new(1, 0.5)
    box.BackgroundColor3, box.BorderSizePixel = Theme.surface2, 0
    box.Text, box.TextSize, box.TextColor3, box.Font = tostring(tbl[key]), 11, Theme.text, Enum.Font.Gotham
    box.PlaceholderText, box.PlaceholderColor3, box.TextXAlignment = placeholder or "", Theme.sub, Enum.TextXAlignment.Center
    box.ClearTextOnFocus, box.ZIndex = false, 14
    corner(box, 6)
    local bs = stroke(box, Theme.stroke, 1, 0.35)

    keepConnection(box.Focused:Connect(function()
        bs.Color, bs.Transparency = Theme.accent, 0
    end))
    keepConnection(box.FocusLost:Connect(function()
        bs.Color, bs.Transparency = Theme.stroke, 0.35
        local n = tonumber(box.Text)
        if n and n > 0 then
            tbl[key] = n
            if onChange then pcall(onChange, n) end
        else
            box.Text = tostring(tbl[key])
        end
    end))
    registerSync(function()
        if box and box.Parent and not box:IsFocused() then
            box.Text = tostring(tbl[key])
        end
    end)
    return r
end

local function addSlider(parent, label, min, max, tbl, key, onChange)
    local r = row(parent, 54)
    labelAt(r, label, 2, 14, 10, Theme.text, 60)

    local valueLbl = Instance.new("TextLabel", r)
    valueLbl.Name = "VAL_" .. tostring(key)
    valueLbl.Size, valueLbl.Position, valueLbl.BackgroundTransparency = UDim2.fromOffset(60, 14), UDim2.new(1, -60, 0, 2), 1
    valueLbl.Text, valueLbl.Font, valueLbl.TextSize, valueLbl.TextColor3, valueLbl.TextXAlignment = tostring(tbl[key]), Enum.Font.GothamBold, 10, Theme.accent, Enum.TextXAlignment.Right
    valueLbl.ZIndex = 14

    local track = Instance.new("Frame", r)
    track.Name = "SL_" .. tostring(key)
    track.Size, track.BackgroundColor3, track.BorderSizePixel = UDim2.new(1, 0, 0, 4), Theme.surface2, 0
    track.Position, track.ZIndex = UDim2.fromOffset(0, 30), 15
    corner(track, 2)

    local fill = Instance.new("Frame", track)
    fill.Size, fill.BackgroundColor3, fill.BorderSizePixel = UDim2.new(0, 0, 1, 0), Theme.accent, 0
    fill.ZIndex = 16
    corner(fill, 2)
    grad(fill, Theme.accent, Theme.accent2, 0)

    local knob = Instance.new("Frame", track)
    knob.Size, knob.BackgroundColor3, knob.BorderSizePixel, knob.AnchorPoint = UDim2.fromOffset(10, 10), Theme.text, 0, Vector2.new(0.5, 0.5)
    knob.Position, knob.ZIndex = UDim2.new(0, 0, 0.5, 0), 17
    corner(knob, 5)

    local function paint(val, notify)
        local v = math.clamp(tonumber(val) or min, min, max)
        local ratio = math.clamp((v - min) / math.max(max - min, 1), 0, 1)
        knob.Position = UDim2.new(ratio, 0, 0.5, 0)
        fill.Size = UDim2.new(ratio, 0, 1, 0)
        valueLbl.Text = tostring(math.floor(v))
        if notify then
            tbl[key] = v
            if onChange then pcall(onChange, v) end
        end
    end
    paint(tbl[key], false)
    registerSync(function() paint(tbl[key], false) end)

    local dragging = false
    local function fromInput(input)
        if not track or not track.Parent then return end
        local relX = input.Position.X - track.AbsolutePosition.X
        local ratio = math.clamp(relX / math.max(track.AbsoluteSize.X, 1), 0, 1)
        paint(math.floor(min + (max - min) * ratio), true)
    end

    keepConnection(track.InputBegan:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            fromInput(i)
        end
    end))
    keepConnection(UIS.InputChanged:Connect(function(i)
        if dragging and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then
            fromInput(i)
        end
    end))
    keepConnection(UIS.InputEnded:Connect(function(i)
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = false
        end
    end))
    return r
end

local function addButton(parent, name, text, color, onPressed)
    local b = Instance.new("TextButton", parent)
    b.Name = name
    b.Size, b.BackgroundColor3, b.BackgroundTransparency, b.Text = UDim2.new(1, 0, 0, 34), color, 0.05, text
    b.BorderSizePixel, b.Font, b.TextSize, b.TextColor3, b.AutoButtonColor = 0, Enum.Font.GothamBold, 11, Theme.text, false
    b.ZIndex = 14
    corner(b, 8)
    stroke(b, color, 1, 0.55)
    keepConnection(b.MouseButton1Click:Connect(onPressed))
    return b
end

local function addDivider(parent)
    local d = Instance.new("Frame", parent)
    d.Size, d.BackgroundColor3, d.BackgroundTransparency, d.BorderSizePixel = UDim2.new(1, 0, 0, 1), Theme.stroke, 0.55, 0
    d.ZIndex = 13
    return d
end

--==============================================================
-- 危险功能二次确认弹窗
--==============================================================
local DANGER_TEXT = "此功能为危险功能，使用后被挂DC后果自负"
local confirmCallback = nil

local confirmLayer = Instance.new("Frame", gui)
confirmLayer.Name, confirmLayer.Size = "MMHub_Confirm", UDim2.fromScale(1, 1)
confirmLayer.BackgroundColor3, confirmLayer.BackgroundTransparency = Color3.new(0, 0, 0), 0.5
confirmLayer.BorderSizePixel, confirmLayer.Visible, confirmLayer.ZIndex = 0, false, 60

local confirmBlocker = Instance.new("TextButton", confirmLayer)
confirmBlocker.Size, confirmBlocker.BackgroundTransparency, confirmBlocker.Text = UDim2.fromScale(1, 1), 1, ""
confirmBlocker.AutoButtonColor, confirmBlocker.ZIndex = false, 60

local confirmBox = Instance.new("Frame", confirmLayer)
confirmBox.Size, confirmBox.AnchorPoint, confirmBox.Position = UDim2.fromOffset(280, 168), Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
confirmBox.BackgroundColor3, confirmBox.BorderSizePixel, confirmBox.ZIndex = Theme.surface, 0, 61
corner(confirmBox, 12)
stroke(confirmBox, Theme.danger, 1.5, 0.05)

local confirmIcon = Instance.new("Frame", confirmBox)
confirmIcon.Size, confirmIcon.Position, confirmIcon.BackgroundColor3, confirmIcon.BorderSizePixel = UDim2.fromOffset(26, 26), UDim2.fromOffset(14, 14), Theme.danger, 0
confirmIcon.ZIndex = 62
corner(confirmIcon, 8)
local confirmIconText = Instance.new("TextLabel", confirmIcon)
confirmIconText.Size, confirmIconText.BackgroundTransparency = UDim2.fromScale(1, 1), 1
confirmIconText.Text, confirmIconText.Font, confirmIconText.TextSize, confirmIconText.TextColor3 = "!", Enum.Font.GothamBlack, 14, Color3.fromRGB(30, 10, 12)
confirmIconText.ZIndex = 63

local confirmTitle = Instance.new("TextLabel", confirmBox)
confirmTitle.Size, confirmTitle.Position, confirmTitle.BackgroundTransparency = UDim2.new(1, -60, 0, 16), UDim2.fromOffset(48, 15), 1
confirmTitle.Text, confirmTitle.Font, confirmTitle.TextSize, confirmTitle.TextColor3, confirmTitle.TextXAlignment = "危险功能确认", Enum.Font.GothamBold, 12, Theme.danger, Enum.TextXAlignment.Left
confirmTitle.ZIndex = 62

local confirmSub = Instance.new("TextLabel", confirmBox)
confirmSub.Size, confirmSub.Position, confirmSub.BackgroundTransparency = UDim2.new(1, -60, 0, 12), UDim2.fromOffset(48, 31), 1
confirmSub.Text, confirmSub.Font, confirmSub.TextSize, confirmSub.TextColor3, confirmSub.TextXAlignment = "DANGER · READ BEFORE USE", Enum.Font.GothamMedium, 7, Theme.sub, Enum.TextXAlignment.Left
confirmSub.ZIndex = 62

local confirmText = Instance.new("TextLabel", confirmBox)
confirmText.Size, confirmText.Position, confirmText.BackgroundTransparency = UDim2.new(1, -28, 0, 52), UDim2.fromOffset(14, 50), 1
confirmText.Text, confirmText.Font, confirmText.TextSize, confirmText.TextColor3 = DANGER_TEXT, Enum.Font.Gotham, 11, Theme.text
confirmText.TextXAlignment, confirmText.TextYAlignment, confirmText.TextWrapped = Enum.TextXAlignment.Left, Enum.TextYAlignment.Top, true
confirmText.ZIndex = 62

local confirmCancel = Instance.new("TextButton", confirmBox)
confirmCancel.Name = "ConfirmCancel"
confirmCancel.Size, confirmCancel.Position, confirmCancel.BackgroundColor3, confirmCancel.Text = UDim2.fromOffset(120, 32), UDim2.fromOffset(14, 122), Theme.surface2, "取消"
confirmCancel.BorderSizePixel, confirmCancel.Font, confirmCancel.TextSize, confirmCancel.TextColor3, confirmCancel.AutoButtonColor = 0, Enum.Font.GothamBold, 11, Theme.sub, false
confirmCancel.ZIndex = 62
corner(confirmCancel, 7)

local confirmOk = Instance.new("TextButton", confirmBox)
confirmOk.Name = "ConfirmOk"
confirmOk.Size, confirmOk.Position, confirmOk.BackgroundColor3, confirmOk.Text = UDim2.fromOffset(120, 32), UDim2.fromOffset(146, 122), Theme.danger, "确认"
confirmOk.BorderSizePixel, confirmOk.Font, confirmOk.TextSize, confirmOk.TextColor3, confirmOk.AutoButtonColor = 0, Enum.Font.GothamBold, 11, Color3.fromRGB(30, 10, 12), false
confirmOk.ZIndex = 62
corner(confirmOk, 7)

local function closeConfirm()
    confirmLayer.Visible = false
    confirmCallback = nil
end

showConfirm = function(message, onConfirm)
    confirmText.Text = message or DANGER_TEXT
    confirmCallback = onConfirm
    confirmLayer.Visible = true
    confirmBox.Size = UDim2.fromOffset(264, 158)
    TweenService:Create(confirmBox, TweenInfo.new(0.16, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(280, 168) }):Play()
end

keepConnection(confirmCancel.MouseButton1Click:Connect(closeConfirm))
keepConnection(confirmOk.MouseButton1Click:Connect(function()
    local cb = confirmCallback
    closeConfirm()
    if cb then pcall(cb) end
end))

--==============================================================
-- 通知
--==============================================================
local toastHolder = Instance.new("Frame", gui)
toastHolder.Size, toastHolder.AnchorPoint, toastHolder.Position = UDim2.fromOffset(220, 0), Vector2.new(1, 0), UDim2.new(1, -14, 0, 14)
toastHolder.BackgroundTransparency = 1
toastHolder.ZIndex = 90
local toastLayout = Instance.new("UIListLayout", toastHolder)
toastLayout.Padding, toastLayout.SortOrder = UDim.new(0, 6), Enum.SortOrder.LayoutOrder
toastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right

local function toast(msg, color)
    local t = Instance.new("Frame", toastHolder)
    t.Size, t.BackgroundColor3, t.BackgroundTransparency, t.BorderSizePixel = UDim2.new(1, 0, 0, 32), Theme.surface, 1, 0
    t.ZIndex = 90
    corner(t, 8)
    stroke(t, color or Theme.accent, 1, 0.25)
    local dot = Instance.new("Frame", t)
    dot.Size, dot.Position, dot.BackgroundColor3, dot.BorderSizePixel = UDim2.fromOffset(5, 5), UDim2.fromOffset(10, 13), color or Theme.accent, 0
    dot.ZIndex = 91
    corner(dot, 3)
    local lbl = Instance.new("TextLabel", t)
    lbl.Size, lbl.Position, lbl.BackgroundTransparency = UDim2.new(1, -30, 0, 14), UDim2.fromOffset(22, 9), 1
    lbl.Text, lbl.Font, lbl.TextSize, lbl.TextColor3, lbl.TextXAlignment = msg, Enum.Font.GothamMedium, 10, Theme.text, Enum.TextXAlignment.Left
    lbl.TextTruncate, lbl.ZIndex = Enum.TextTruncate.AtEnd, 91
    TweenService:Create(t, TweenInfo.new(0.2), { BackgroundTransparency = 0.05 }):Play()
    task.delay(2.4, function()
        pcall(function()
            TweenService:Create(t, TweenInfo.new(0.25), { BackgroundTransparency = 1 }):Play()
            task.wait(0.26)
            t:Destroy()
        end)
    end)
end

--==============================================================
-- 页签 1：透视
--==============================================================
local pg1 = pages[1]

local c1 = makeCard(pg1, "VISUALS", "视觉总控")
addSwitch(c1, "透视", "开启玩家方框绘制", CFG, "Enabled")
addSwitch(c1, "逃犯标记", "高亮通缉/战斗中的平民", CFG, "ShowFugitive")
addInput(c1, "绘制距离", "米", CFG, "MaxDistance")

local c2 = makeCard(pg1, "ELEMENTS", "显示元素")
local items = { {"Box", "方框"}, {"Name", "名字"}, {"Health", "血条"}, {"Distance", "距离"}, {"Tracer", "射线"}, {"Skeleton", "骨骼"}, {"TeamCheck", "队友过滤"}, {"VisCheck", "可见检测"} }
for _, item in ipairs(items) do
    addSwitch(c2, item[2], nil, CFG, item[1])
end

local c3 = makeCard(pg1, "ROBBERY", "强盗")
addSwitch(c3, "自动黑客", "跳过小游戏（延时生效）", ATM, "Enabled", function(v) State.Invasion = v end)
addInput(c3, "黑客延迟", "秒", ATM, "Delay")

--==============================================================
-- 页签 2：战斗
--==============================================================
local pg2 = pages[2]

local c4 = makeCard(pg2, "AURA", "杀戮光环")
addSwitch(c4, "杀戮光环", "范围内自动锁定并造成伤害", State, "auraEnabled", nil, DANGER_TEXT)
addSwitch(c4, "仅警察", "只对警察生效", CombatConfig, "auraOnlyPolice", function(v) if v then CombatConfig.auraOnlyCivilian = false; syncAll() end end)
addSwitch(c4, "仅平民", "只对平民生效", CombatConfig, "auraOnlyCivilian", function(v) if v then CombatConfig.auraOnlyPolice = false; syncAll() end end)
addSwitch(c4, "战斗检测", "只打正在战斗/逃跑的目标", CombatConfig, "auraCombatCheck")
addInput(c4, "光环范围", "米", CombatConfig, "auraRange")
addInput(c4, "单次伤害", "数值", CombatConfig, "auraDamage")

local c5 = makeCard(pg2, "CUFF", "自动手铐与传送")
addSwitch(c5, "自动手铐", "自动铐住范围内的通缉目标", State, "autoCuff", function(v) if v then startAutoCuff() end end, DANGER_TEXT)
addSwitch(c5, "全图传送", "自动传送到最近的目标身边", PoliceConfig, "teleport", nil, DANGER_TEXT)
addSwitch(c5, "战斗检测", "只处理正在战斗/逃跑的目标", PoliceConfig, "combatCheck")
addInput(c5, "手铐范围", "米", PoliceConfig, "range")
addInput(c5, "扫描间隔", "秒", PoliceConfig, "delay")

local c6 = makeCard(pg2, "WEAPON", "武器")
addSwitch(c6, "快速射击", "改写武器射击模式", State, "rapidFire")
addSlider(c6, "射速 RPM", 100, 5000, RapidFireConfig, "rpm")

--==============================================================
-- 页签 3：功能
--==============================================================
local pg3 = pages[3]

local c7 = makeCard(pg3, "BASIC", "基础功能")
addSwitch(c7, "无限子弹", "弹匣与备弹拉满", State, "infiniteAmmo")
addSwitch(c7, "隐身", "隐藏角色位置与模型", State, "ghost", function(v) setGhostMode(v) end)
addSwitch(c7, "无限体力", "体力锁定 100", State, "stamina")

local c8 = makeCard(pg3, "SURVIVAL", "生存与捡取")
addSwitch(c8, "防布娃娃", "禁止进入布娃娃状态", State, "noRagdoll")
addSwitch(c8, "防摔伤", "拦截落地伤害事件", State, "noFallDamage")
addSwitch(c8, "自动捡钱", "靠近现金自动拾取", State, "autoMoney")

local c9 = makeCard(pg3, "SESSION", "会话")
addButton(c9, "ExitBtn", "彻底退出并卸载所有脚本", Theme.danger, function()
    if getgenv and getgenv().MMHub_Unload then
        getgenv().MMHub_Unload()
    end
end)

--==============================================================
-- 页签 4：配置存档
--==============================================================
local pg4 = pages[4]

local c10 = makeCard(pg4, "PROFILE", "配置存档 · 可保存多份")
local nameRow = row(c10, 40)
labelAt(nameRow, "配置名", 12, 16, 11, Theme.text, 150)
local nameBox = Instance.new("TextBox", nameRow)
nameBox.Name = "CfgName"
nameBox.Size, nameBox.Position, nameBox.AnchorPoint = UDim2.fromOffset(130, 28), UDim2.new(1, 0, 0.5, 0), Vector2.new(1, 0.5)
nameBox.BackgroundColor3, nameBox.BorderSizePixel = Theme.surface2, 0
nameBox.Text, nameBox.TextSize, nameBox.TextColor3, nameBox.Font = "默认配置", 11, Theme.text, Enum.Font.Gotham
nameBox.PlaceholderText, nameBox.PlaceholderColor3, nameBox.TextXAlignment = "如 打架 / 逃跑", Theme.sub, Enum.TextXAlignment.Center
nameBox.ClearTextOnFocus, nameBox.ZIndex = false, 14
corner(nameBox, 6)
stroke(nameBox, Theme.stroke, 1, 0.35)

local c10status = Instance.new("TextLabel", c10)
c10status.Name = "CfgStatus"
c10status.Size, c10status.Position, c10status.BackgroundTransparency = UDim2.new(1, 0, 0, 24), UDim2.fromOffset(0, 0), 1
c10status.Text, c10status.Font, c10status.TextSize, c10status.TextColor3 = "存档写入执行器目录：" .. CFG_PREFIX .. "名字.json", Enum.Font.Gotham, 9, Theme.sub
c10status.TextXAlignment, c10status.TextYAlignment, c10status.TextWrapped = Enum.TextXAlignment.Left, Enum.TextYAlignment.Top, true
c10status.ZIndex = 14

local cfgBtnRow = row(c10, 36)
local cfgBtnLayout = Instance.new("UIListLayout", cfgBtnRow)
cfgBtnLayout.FillDirection, cfgBtnLayout.Padding, cfgBtnLayout.SortOrder = Enum.FillDirection.Horizontal, UDim.new(0, 6), Enum.SortOrder.LayoutOrder

local function smallBtn(parent, name, text, color)
    local b = Instance.new("TextButton", parent)
    b.Name = name
    b.Size, b.BackgroundColor3, b.BackgroundTransparency, b.Text = UDim2.new(1 / 3, -4, 0, 32), color, 0.05, text
    b.BorderSizePixel, b.Font, b.TextSize, b.TextColor3, b.AutoButtonColor = 0, Enum.Font.GothamBold, 10, Theme.text, false
    b.ZIndex = 14
    corner(b, 7)
    return b
end

local cfgSave = smallBtn(cfgBtnRow, "CfgSave", "保存", Theme.accent)
local cfgLoad = smallBtn(cfgBtnRow, "CfgLoad", "读取", Theme.accent2)
local cfgRefresh = smallBtn(cfgBtnRow, "CfgRefresh", "刷新", Theme.surface2)

local cfgListBody = Instance.new("Frame", c10)
cfgListBody.Size, cfgListBody.BackgroundTransparency, cfgListBody.BorderSizePixel = UDim2.new(1, 0, 0, 0), 1, 0
cfgListBody.AutomaticSize = Enum.AutomaticSize.Y
cfgListBody.ZIndex = 13
local cfgListLayout = Instance.new("UIListLayout", cfgListBody)
cfgListLayout.Padding, cfgListLayout.SortOrder = UDim.new(0, 6), Enum.SortOrder.LayoutOrder

local cfgRows = {}
local function clearConfigRows()
    for _, obj in ipairs(cfgRows) do pcall(function() obj:Destroy() end) end
    cfgRows = {}
end

local function setCfgStatus(text, color)
    c10status.Text = text
    c10status.TextColor3 = color or Theme.sub
end

local function doLoadProfile(name, path)
    local ok, msg = ConfigStore.load(name, path)
    if ok then
        syncAll()
        nameBox.Text = name
        setCfgStatus(msg, Theme.accent)
        toast(msg, Theme.accent)
    else
        setCfgStatus(tostring(msg), Theme.danger)
        toast(tostring(msg), Theme.danger)
    end
end

local function rebuildConfigList()
    clearConfigRows()
    local profiles = ConfigStore.list()
    if #profiles == 0 then
        local empty = Instance.new("TextLabel", cfgListBody)
        empty.Size, empty.BackgroundTransparency, empty.Text = UDim2.new(1, 0, 0, 22), 1, "还没有存档，输入名字后点「保存」"
        empty.Font, empty.TextSize, empty.TextColor3, empty.TextXAlignment = Enum.Font.Gotham, 9, Theme.sub, Enum.TextXAlignment.Left
        empty.ZIndex = 14
        table.insert(cfgRows, empty)
        return
    end
    for i, entry in ipairs(profiles) do
        local line = Instance.new("Frame", cfgListBody)
        line.Name = "CfgRow" .. i
        line.Size, line.BackgroundColor3, line.BackgroundTransparency, line.BorderSizePixel = UDim2.new(1, 0, 0, 34), Theme.surface2, 0.35, 0
        line.ZIndex = 14
        corner(line, 7)

        local lbl = Instance.new("TextLabel", line)
        lbl.Size, lbl.Position, lbl.BackgroundTransparency = UDim2.new(1, -124, 0, 14), UDim2.fromOffset(10, 10), 1
        lbl.Text, lbl.Font, lbl.TextSize, lbl.TextColor3, lbl.TextXAlignment = entry.name, Enum.Font.GothamMedium, 10, Theme.text, Enum.TextXAlignment.Left
        lbl.TextTruncate, lbl.ZIndex = Enum.TextTruncate.AtEnd, 15

        local loadB = Instance.new("TextButton", line)
        loadB.Name = "CfgRowLoad" .. i
        loadB.Size, loadB.Position, loadB.BackgroundColor3, loadB.Text = UDim2.fromOffset(56, 26), UDim2.fromOffset(0, 4), Theme.accent, "加载"
        loadB.Position = UDim2.new(1, -122, 0, 4)
        loadB.BorderSizePixel, loadB.Font, loadB.TextSize, loadB.TextColor3, loadB.AutoButtonColor = 0, Enum.Font.GothamBold, 9, Color3.fromRGB(10, 24, 16), false
        loadB.ZIndex = 15
        corner(loadB, 6)

        local delB = Instance.new("TextButton", line)
        delB.Name = "CfgRowDel" .. i
        delB.Size, delB.Position, delB.BackgroundColor3, delB.Text = UDim2.fromOffset(56, 26), UDim2.new(1, -60, 0, 4), Theme.danger, "删除"
        delB.BorderSizePixel, delB.Font, delB.TextSize, delB.TextColor3, delB.AutoButtonColor = 0, Enum.Font.GothamBold, 9, Color3.fromRGB(30, 10, 12), false
        delB.ZIndex = 15
        corner(delB, 6)

        keepConnection(loadB.MouseButton1Click:Connect(function()
            doLoadProfile(entry.name, entry.path)
        end))
        keepConnection(delB.MouseButton1Click:Connect(function()
            local ok, msg = ConfigStore.delete(entry.path, entry.name)
            if ok then
                setCfgStatus("已删除: " .. entry.name, Theme.warn)
                toast("已删除: " .. entry.name, Theme.warn)
            else
                setCfgStatus(tostring(msg), Theme.danger)
            end
            rebuildConfigList()
        end))

        table.insert(cfgRows, line)
    end
end

keepConnection(cfgSave.MouseButton1Click:Connect(function()
    local ok, msg = ConfigStore.save(nameBox.Text)
    if ok then
        nameBox.Text = msg
        setCfgStatus("已保存: " .. ConfigStore.path(msg), Theme.accent)
        toast("已保存: " .. msg, Theme.accent)
        rebuildConfigList()
    else
        setCfgStatus(tostring(msg), Theme.danger)
        toast(tostring(msg), Theme.danger)
    end
end))

keepConnection(cfgLoad.MouseButton1Click:Connect(function()
    local clean = ConfigStore.clean(nameBox.Text)
    if clean == "" then
        setCfgStatus("请先输入要读取的配置名", Theme.danger)
        return
    end
    doLoadProfile(clean, nil)
end))

keepConnection(cfgRefresh.MouseButton1Click:Connect(function()
    rebuildConfigList()
    setCfgStatus(string.format("共 %d 个存档", #ConfigStore.list()), Theme.accent2)
end))

rebuildConfigList()

local c11 = makeCard(pg4, "NOTES", "说明")
local notes = Instance.new("TextLabel", c11)
notes.Size, notes.BackgroundTransparency = UDim2.new(1, 0, 0, 42), 1
notes.Text = "存档文件保存在执行器的 workspace 目录，换号/重开软件都不会丢。加载存档会同步所有开关、输入框和滑块；危险功能同样会生效，请自行确认。"
notes.Font, notes.TextSize, notes.TextColor3, notes.TextXAlignment, notes.TextYAlignment, notes.TextWrapped = Enum.Font.Gotham, 9, Theme.sub, Enum.TextXAlignment.Left, Enum.TextYAlignment.Top, true
notes.ZIndex = 14

-- 兜底：页面内任何低于卡片层的元素统一抬到 13，避免被卡片背景盖住
for _, page in ipairs(pages) do
    local okDesc, descs = pcall(function() return page:GetDescendants() end)
    if okDesc and type(descs) == "table" then
        for _, d in ipairs(descs) do
            local okIs, isGui = pcall(function() return d:IsA("GuiObject") end)
            if okIs and isGui then
                local z = d.ZIndex
                if type(z) == "number" and z < 13 then d.ZIndex = 13 end
            end
        end
    end
end

--==============================================================
-- 面板开关动效
--==============================================================
local function openPanel()
    if panel.Visible then return end
    panel.Visible = true
    panel.Size = UDim2.fromOffset(math.floor(PANEL_W * 0.94), math.floor(PANEL_H * 0.94))
    TweenService:Create(panel, TweenInfo.new(0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Size = UDim2.fromOffset(PANEL_W, PANEL_H) }):Play()
end

local function closePanel()
    panel.Visible = false
end

local function togglePanel()
    if panel.Visible then closePanel() else openPanel() end
end

keepConnection(closeBtn.MouseButton1Click:Connect(closePanel))


-- 拖动与展开交互
local dragging, dragStart, startPos, moved = false, nil, nil, 0
keepConnection(orb.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
        dragging, moved, dragStart, startPos = true, 0, input.Position, orb.Position
        keepConnection(input.Changed:Connect(function() 
            if input.UserInputState == Enum.UserInputState.End then 
                dragging = false 
            end 
        end))
    end
end))
keepConnection(UIS.InputChanged:Connect(function(input)
    if not dragging or not dragStart then return end
    if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseMovement then
        local delta = input.Position - dragStart
        moved = math.max(moved, math.abs(delta.X) + math.abs(delta.Y))
        orb.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
    end
end))
keepConnection(orb.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
        if moved < 12 then 
            togglePanel() 
        end
        dragging, dragStart = false, nil
    end
end))

-- 卸载逻辑
local function unload()
    for k, _ in pairs(State) do
        if type(State[k]) == "boolean" then 
            State[k] = false 
        end
    end
    ATM.Enabled = false
    
    if ghostRenderConn then pcall(function() ghostRenderConn:Disconnect() end) end
    if renderConnection then pcall(function() renderConnection:Disconnect() end) end
    if mainLoopConnection then pcall(function() mainLoopConnection:Disconnect() end) end
    
    for _, c in ipairs(Connections) do 
        pcall(function() c:Disconnect() end) 
    end
    for plr, o in pairs(OBJ) do 
        pcall(dropObj, o)
        OBJ[plr] = nil 
    end
    if Canvas then pcall(function() Canvas:Destroy() end) end
    if gui then pcall(function() gui:Destroy() end) end
    if getgenv then getgenv().MMHub_Unload = nil end
    print("[MMHub] 已安全卸载。")
end
if getgenv then getgenv().MMHub_Unload = unload end

print("[MMHub] Wanted & 1500m 版本加载完成 | 悬浮球 M 开启面板")
end

mountUI()
