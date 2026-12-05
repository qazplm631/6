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

local function IsAlive(player)
    local _, humanoid = GetCharacter(player)
    return humanoid ~= nil and humanoid.Health > 0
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
                    if player ~= LocalPlayer and IsAlive(player) and inCombat(player, PoliceConfig.combatCheck) then
                        local _, _, root = GetCharacter(player)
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

-- UI 构建
local guiParent = resolveGuiParent()
local oldGui = guiParent:FindFirstChild("MMHub_Main_UI")
if oldGui then oldGui:Destroy() end

local gui = Instance.new("ScreenGui")
gui.Name, gui.ResetOnSpawn, gui.IgnoreGuiInset, gui.DisplayOrder = "MMHub_Main_UI", false, true, 999999
gui.Parent = guiParent

local orb = Instance.new("TextButton", gui)
orb.Size, orb.Position = UDim2.fromOffset(46, 46), UDim2.new(0, 10, 0.4, 0)
orb.BackgroundColor3, orb.BackgroundTransparency = Color3.fromRGB(20, 22, 26), 0.08
orb.Text, orb.Font, orb.TextSize, orb.TextColor3 = "M", Enum.Font.GothamBold, 20, C_VIS
orb.BorderSizePixel, orb.AutoButtonColor = 0, false
Instance.new("UICorner", orb).CornerRadius = UDim.new(1, 0)
local orbStroke = Instance.new("UIStroke", orb)
orbStroke.Color, orbStroke.Thickness, orbStroke.Transparency = C_VIS, 1.5, 0.2

local panel = Instance.new("Frame", gui)
panel.Size, panel.AnchorPoint, panel.Position = UDim2.fromOffset(300, 380), Vector2.new(0.5, 0.5), UDim2.new(0.5, 0, 0.5, 0)
panel.BackgroundColor3, panel.BackgroundTransparency, panel.Visible = Color3.fromRGB(16, 17, 21), 0.035, false
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)
local panelStroke = Instance.new("UIStroke", panel)
panelStroke.Color, panelStroke.Thickness = Color3.fromRGB(60, 65, 78), 1

local title = Instance.new("TextLabel", panel)
title.Size, title.Position, title.BackgroundTransparency = UDim2.new(1, -20, 0, 26), UDim2.fromOffset(10, 2), 1
title.Text, title.Font, title.TextSize, title.TextColor3, title.TextXAlignment = "MM 综合面板", Enum.Font.GothamBold, 13, C_WHITE, Enum.TextXAlignment.Left

local closeBtn = Instance.new("TextButton", panel)
closeBtn.Size, closeBtn.Position, closeBtn.BackgroundColor3, closeBtn.Text = UDim2.fromOffset(22, 22), UDim2.new(1, -28, 0, 4), Color3.fromRGB(48, 52, 62), "×"
closeBtn.Font, closeBtn.TextSize, closeBtn.TextColor3, closeBtn.BorderSizePixel = Enum.Font.GothamBold, 15, C_WHITE, 0
Instance.new("UICorner", closeBtn).CornerRadius = UDim.new(0, 5)
keepConnection(closeBtn.MouseButton1Click:Connect(function() panel.Visible = false end))

local tabBar = Instance.new("Frame", panel)
tabBar.Size, tabBar.Position, tabBar.BackgroundTransparency = UDim2.new(1, -20, 0, 28), UDim2.fromOffset(10, 32), 1
local tabLayout = Instance.new("UIListLayout", tabBar)
tabLayout.FillDirection, tabLayout.Padding, tabLayout.SortOrder = Enum.FillDirection.Horizontal, UDim.new(0, 4), Enum.SortOrder.LayoutOrder

local pages, tabBtns = {}, {}
local COLOR_ON, COLOR_OFF = Color3.fromRGB(0, 105, 70), Color3.fromRGB(42, 45, 54)

local function switchTab(index)
    for i, pg in ipairs(pages) do pg.Visible = (i == index) end
    for i, btn in ipairs(tabBtns) do btn.BackgroundColor3 = (i == index) and COLOR_ON or COLOR_OFF end
end

for i, name in ipairs({"透视设置", "战斗设置", "功能设置"}) do
    local b = Instance.new("TextButton", tabBar)
    b.Size, b.BackgroundColor3, b.BorderSizePixel = UDim2.fromOffset(90, 28), (i==1) and COLOR_ON or COLOR_OFF, 0
    b.Text, b.Font, b.TextSize, b.TextColor3, b.AutoButtonColor = name, Enum.Font.GothamMedium, 11, C_WHITE, false
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)
    keepConnection(b.MouseButton1Click:Connect(function() switchTab(i) end))
    tabBtns[i] = b
    
    local pg = Instance.new("Frame", panel)
    pg.Size, pg.Position, pg.BackgroundTransparency = UDim2.new(1, -20, 1, -70), UDim2.fromOffset(10, 66), 1
    pg.Visible = (i == 1)
    pages[i] = pg
end

local function makeToggle(parent, text, x, y, w, init, callback)
    local b = Instance.new("TextButton", parent)
    b.Size, b.Position = UDim2.fromOffset(w, 26), UDim2.fromOffset(x,y)
    b.BackgroundColor3, b.BorderSizePixel, b.Font, b.TextSize, b.TextColor3, b.AutoButtonColor = init and COLOR_ON or COLOR_OFF, 0, Enum.Font.GothamMedium, 11, C_WHITE, false
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)
    local function refresh() 
        if b and b.Parent then 
            b.Text = text .. (init and ": 开" or ": 关") 
        end 
    end
    refresh()
    keepConnection(b.MouseButton1Click:Connect(function()
        if not b or not b.Parent then return end
        init = not init
        refresh()
        b.BackgroundColor3 = init and COLOR_ON or COLOR_OFF
        callback(init)
    end))
    return b
end

local function makeInput(parent, placeholder, x, y, w, value, callback)
    local box = Instance.new("TextBox", parent)
    box.Size, box.Position, box.BackgroundColor3 = UDim2.fromOffset(w,26), UDim2.fromOffset(x,y), Color3.fromRGB(39,45,56)
    box.BorderSizePixel, box.ClearTextOnFocus, box.Font, box.PlaceholderText = 0, false, Enum.Font.Gotham, placeholder
    box.Text, box.TextColor3, box.TextSize = tostring(value), C_WHITE, 11
    Instance.new("UICorner", box).CornerRadius = UDim.new(0,5)
    keepConnection(box.FocusLost:Connect(function() 
        if not box or not box.Parent then return end
        local n = tonumber(box.Text)
        if n and n > 0 then 
            callback(n) 
        else 
            box.Text = tostring(value) 
        end 
    end))
    return box
end

local function makeSlider(parent, text, x, y, w, min, max, value, callback)
    local container = Instance.new("Frame", parent)
    container.Size, container.Position, container.BackgroundTransparency = UDim2.fromOffset(w, 36), UDim2.fromOffset(x, y), 1
    
    local label = Instance.new("TextLabel", container)
    label.Size, label.Position, label.BackgroundTransparency = UDim2.fromOffset(120, 18), UDim2.fromOffset(0, 0), 1
    label.Text, label.Font, label.TextSize, label.TextColor3, label.TextXAlignment = text .. ": " .. value, Enum.Font.GothamMedium, 10, C_WHITE, Enum.TextXAlignment.Left
    
    local track = Instance.new("Frame", container)
    track.Size, track.Position, track.BackgroundColor3, track.BorderSizePixel = UDim2.new(1, -20, 0, 5), UDim2.fromOffset(10, 22), Color3.fromRGB(45, 51, 62), 0
    Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)
    
    local fill = Instance.new("Frame", track)
    fill.Size, fill.BackgroundColor3, fill.BorderSizePixel = UDim2.new((value - min) / (max - min), 0, 1, 0), C_VIS, 0
    Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)
    
    local btn = Instance.new("TextButton", track)
    btn.Size, btn.AnchorPoint, btn.BackgroundColor3, btn.Text, btn.BorderSizePixel, btn.AutoButtonColor = UDim2.fromOffset(14, 14), Vector2.new(0.5, 0.5), C_WHITE, "", 0, false
    btn.Position = UDim2.new((value - min) / (max - min), 0, 0.5, 0)
    Instance.new("UICorner", btn).CornerRadius = UDim.new(1, 0)
    
    local isDragging = false
    local function updateFromInput(input)
        if not container or not container.Parent then return end
        local relX = input.Position.X - track.AbsolutePosition.X
        local ratio = math.clamp(relX / track.AbsoluteSize.X, 0, 1)
        local val = math.floor(min + (max - min) * ratio)
        btn.Position = UDim2.new(ratio, 0, 0.5, 0)
        fill.Size = UDim2.new(ratio, 0, 1, 0)
        label.Text = text .. ": " .. val
        callback(val)
    end

    keepConnection(btn.InputBegan:Connect(function(i) 
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then 
            isDragging = true 
        end 
    end))
    keepConnection(track.InputBegan:Connect(function(i) 
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then 
            isDragging = true
            updateFromInput(i) 
        end 
    end))
    keepConnection(UIS.InputChanged:Connect(function(i) 
        if isDragging and (i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseMovement) then 
            updateFromInput(i) 
        end 
    end))
    keepConnection(UIS.InputEnded:Connect(function(i) 
        if i.UserInputType == Enum.UserInputType.Touch or i.UserInputType == Enum.UserInputType.MouseButton1 then 
            isDragging = false 
        end 
    end))
    return container
end

-- 页签 1：透视设置
local pg1 = pages[1]
makeToggle(pg1, "透视", 0, 0, 90, CFG.Enabled, function(v) CFG.Enabled = v end)
makeToggle(pg1, "逃犯", 94, 0, 90, CFG.ShowFugitive, function(v) CFG.ShowFugitive = v end)
makeToggle(pg1, "强盗", 188, 0, 90, ATM.Enabled, function(v) ATM.Enabled = v; State.Invasion = v end)

-- 增加绘制距离设置输入框
makeInput(pg1, "绘制距离 (默认1500)", 0, 32, 278, CFG.MaxDistance, function(v) CFG.MaxDistance = v end)

local list = Instance.new("ScrollingFrame", pg1)
list.Position, list.Size, list.BackgroundTransparency, list.BorderSizePixel, list.ScrollBarThickness = UDim2.fromOffset(0, 66), UDim2.new(1, 0, 1, -66), 1, 0, 2
local grid = Instance.new("UIGridLayout", list)
grid.CellSize, grid.CellPadding, grid.SortOrder = UDim2.fromOffset(90, 26), UDim2.fromOffset(4, 4), Enum.SortOrder.LayoutOrder

local items = { {"Box","方框"}, {"Name","名字"}, {"Health","血条"}, {"Distance","距离"}, {"Tracer","射线"}, {"Skeleton","骨骼"}, {"TeamCheck","队友过滤"}, {"VisCheck","可见检测"} }
for i, item in ipairs(items) do
    local key, label = item[1], item[2]
    local b = Instance.new("TextButton", list)
    b.LayoutOrder, b.BorderSizePixel, b.Font, b.TextSize, b.TextColor3, b.AutoButtonColor = i, 0, Enum.Font.GothamMedium, 10, C_WHITE, false
    Instance.new("UICorner", b).CornerRadius = UDim.new(0,4)
    local function refresh() 
        if b and b.Parent then 
            b.Text, b.BackgroundColor3 = label .. (CFG[key] and " ✓" or " ×"), CFG[key] and COLOR_ON or COLOR_OFF 
        end 
    end
    keepConnection(b.MouseButton1Click:Connect(function() 
        if b and b.Parent then 
            CFG[key] = not CFG[key]
            refresh() 
        end 
    end))
    refresh()
end

-- 页签 2：战斗设置
local pg2 = pages[2]

local auraLabel = Instance.new("TextLabel", pg2)
auraLabel.Size, auraLabel.Position, auraLabel.BackgroundTransparency = UDim2.new(1,0,0,18), UDim2.fromOffset(0,0), 1
auraLabel.Text, auraLabel.Font, auraLabel.TextSize, auraLabel.TextColor3, auraLabel.TextXAlignment = "【 杀戮光环 】", Enum.Font.GothamBold, 11, Color3.fromRGB(255, 80, 80), Enum.TextXAlignment.Left
makeToggle(pg2, "光环", 0, 20, 90, State.auraEnabled, function(v) State.auraEnabled = v end)
makeToggle(pg2, "警察", 94, 20, 90, CombatConfig.auraOnlyPolice, function(v) CombatConfig.auraOnlyPolice = v; if v then CombatConfig.auraOnlyCivilian = false end end)
makeToggle(pg2, "平民", 188, 20, 90, CombatConfig.auraOnlyCivilian, function(v) CombatConfig.auraOnlyCivilian = v; if v then CombatConfig.auraOnlyPolice = false end end)
makeInput(pg2, "范围", 0, 50, 90, CombatConfig.auraRange, function(v) CombatConfig.auraRange = v end)
makeInput(pg2, "伤害", 94, 50, 90, CombatConfig.auraDamage, function(v) CombatConfig.auraDamage = v end)
makeToggle(pg2, "检测", 188, 50, 90, CombatConfig.auraCombatCheck, function(v) CombatConfig.auraCombatCheck = v end)

local divider = Instance.new("Frame", pg2)
divider.Size, divider.Position, divider.BackgroundColor3, divider.BackgroundTransparency = UDim2.new(1,0,0,1), UDim2.fromOffset(0, 82), Color3.new(1,1,1), 0.8

local cuffLabel = Instance.new("TextLabel", pg2)
cuffLabel.Size, cuffLabel.Position, cuffLabel.BackgroundTransparency = UDim2.new(1,0,0,18), UDim2.fromOffset(0,88), 1
cuffLabel.Text, cuffLabel.Font, cuffLabel.TextSize, cuffLabel.TextColor3, cuffLabel.TextXAlignment = "【 自动手铐 】", Enum.Font.GothamBold, 11, Color3.fromRGB(255, 200, 100), Enum.TextXAlignment.Left
makeToggle(pg2, "手铐", 0, 108, 90, State.autoCuff, function(v) State.autoCuff = v; if v then startAutoCuff() end end)
makeToggle(pg2, "传送", 94, 108, 90, PoliceConfig.teleport, function(v) PoliceConfig.teleport = v end)
makeToggle(pg2, "检测", 188, 108, 90, PoliceConfig.combatCheck, function(v) PoliceConfig.combatCheck = v end)
makeInput(pg2, "范围", 0, 138, 90, PoliceConfig.range, function(v) PoliceConfig.range = v end)
makeInput(pg2, "间隔", 94, 138, 90, PoliceConfig.delay, function(v) PoliceConfig.delay = v end)

local divider2 = Instance.new("Frame", pg2)
divider2.Size, divider2.Position, divider2.BackgroundColor3, divider2.BackgroundTransparency = UDim2.new(1,0,0,1), UDim2.fromOffset(0, 170), Color3.new(1,1,1), 0.8

local rapidLabel = Instance.new("TextLabel", pg2)
rapidLabel.Size, rapidLabel.Position, rapidLabel.BackgroundTransparency = UDim2.new(1,0,0,18), UDim2.fromOffset(0,176), 1
rapidLabel.Text, rapidLabel.Font, rapidLabel.TextSize, rapidLabel.TextColor3, rapidLabel.TextXAlignment = "【 武器设置 】", Enum.Font.GothamBold, 11, Color3.fromRGB(0, 200, 255), Enum.TextXAlignment.Left
makeToggle(pg2, "快速射击", 0, 196, 90, State.rapidFire, function(v) State.rapidFire = v end)
makeSlider(pg2, "射速RPM", 94, 196, 180, 100, 5000, RapidFireConfig.rpm, function(v) RapidFireConfig.rpm = v end)

-- 页签 3：功能设置
local pg3 = pages[3]

local baseLabel = Instance.new("TextLabel", pg3)
baseLabel.Size, baseLabel.Position, baseLabel.BackgroundTransparency = UDim2.new(1,0,0,18), UDim2.fromOffset(0,0), 1
baseLabel.Text, baseLabel.Font, baseLabel.TextSize, baseLabel.TextColor3, baseLabel.TextXAlignment = "【 基础功能 】", Enum.Font.GothamBold, 11, Color3.fromRGB(0, 150, 255), Enum.TextXAlignment.Left
makeToggle(pg3, "无限子弹", 0, 20, 90, State.infiniteAmmo, function(v) State.infiniteAmmo = v end)
makeToggle(pg3, "隐身", 94, 20, 90, State.ghost, function(v) setGhostMode(v) end)
makeToggle(pg3, "无限体力", 188, 20, 90, State.stamina, function(v) State.stamina = v end)

local survivalLabel = Instance.new("TextLabel", pg3)
survivalLabel.Size, survivalLabel.Position, survivalLabel.BackgroundTransparency = UDim2.new(1,0,0,18), UDim2.fromOffset(0,56), 1
survivalLabel.Text, survivalLabel.Font, survivalLabel.TextSize, survivalLabel.TextColor3, survivalLabel.TextXAlignment = "【 生存与捡取 】", Enum.Font.GothamBold, 11, Color3.fromRGB(255, 200, 100), Enum.TextXAlignment.Left
makeToggle(pg3, "防布娃娃", 0, 76, 90, State.noRagdoll, function(v) State.noRagdoll = v end)
makeToggle(pg3, "防摔伤", 94, 76, 90, State.noFallDamage, function(v) State.noFallDamage = v end)
makeToggle(pg3, "自动捡钱", 188, 76, 90, State.autoMoney, function(v) State.autoMoney = v end)

local atmLabel = Instance.new("TextLabel", pg3)
atmLabel.Size, atmLabel.Position, atmLabel.BackgroundTransparency = UDim2.new(1,0,0,18), UDim2.fromOffset(0,112), 1
atmLabel.Text, atmLabel.Font, atmLabel.TextSize, atmLabel.TextColor3, atmLabel.TextXAlignment = "【 强盗设置 】", Enum.Font.GothamBold, 11, Color3.fromRGB(0, 255, 140), Enum.TextXAlignment.Left
makeInput(pg3, "黑客延迟", 0, 132, 100, ATM.Delay, function(v) ATM.Delay = v end)

local exitBtn = Instance.new("TextButton", pg3)
exitBtn.Size, exitBtn.Position, exitBtn.BackgroundColor3, exitBtn.Text = UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, 180), Color3.fromRGB(105, 43, 48), "彻底退出并卸载所有脚本"
exitBtn.BorderSizePixel, exitBtn.Font, exitBtn.TextSize, exitBtn.TextColor3 = 0, Enum.Font.GothamBold, 12, C_WHITE
Instance.new("UICorner", exitBtn).CornerRadius = UDim.new(0, 5)
keepConnection(exitBtn.MouseButton1Click:Connect(function() 
    if getgenv and getgenv().MMHub_Unload then 
        getgenv().MMHub_Unload() 
    end 
end))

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
            panel.Visible = not panel.Visible 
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