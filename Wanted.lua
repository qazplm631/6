--[[ ============================================================
   Bullet Track V1.2 · 弹道改写（模式 3）+ 绘制（风格可调）+ 双瞄准开关
   ------------------------------------------------------------
   已经确认的事实（来自 Delta/Roblox 控制台）：
     · hookfunction 能用，钩住的是
       ReplicatedStorage.Client.Wanted.Modules.ClientTools.ToolModules.ClientGuns
       里的 MakeGunProjectiles（第 30 行）
     · 但包装体是在"游戏脚本线程"里执行的，该线程没有 Plugin capability，
       任何 Instance 访问（label.Text、part.Position…）都会抛
       "The current thread cannot access 'Instance'"
   ------------------------------------------------------------
   所以本版规则：
     hook 内：只允许纯 Lua —— 计数、浅拷贝参数、Vector3 数学
     hook 外：选目标、算提前量、刷新界面，全部在我们自己的线程
   ============================================================ ]]

local BT_VERSION = "V1.2"

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local WS = workspace
local LP = Players.LocalPlayer

local G = _G
if typeof(getgenv) == "function" then
  local ok, v = pcall(getgenv)
  if ok and type(v) == "table" then G = v end
end
if G.BT_STOP then pcall(G.BT_STOP) end

-- 清掉旧版本可能残留的界面（之前几版卸载时没销毁圆圈）
do
  local hosts = {}
  if typeof(gethui) == "function" then
    local ok, h = pcall(gethui)
    if ok and h then table.insert(hosts, h) end
  end
  local okp, pg = pcall(function() return LP.PlayerGui end)
  if okp and pg then table.insert(hosts, pg) end
  local names = {
    ["BT"] = true, ["BT_Fov"] = true, ["BT_Hot"] = true,
    ["NBT_Gui"] = true, ["GunProbe"] = true, ["HOOKCHECK"] = true,
    ["T6"] = true, ["T7"] = true, ["NBT_DIAG"] = true,
    ["NBT_BISECT"] = true, ["BT_Notice"] = true, ["BT_Intro"] = true, ["BT_Esp"] = true,
  }
  for _, h in ipairs(hosts) do
    pcall(function()
      for _, ch in ipairs(h:GetChildren()) do
        if names[ch.Name] then pcall(function() ch:Destroy() end) end
      end
    end)
  end
end

--==============================================================
-- 1. 配置
--==============================================================
local S = {
  aim = false,      -- 方向改写总开关
  predict = true,   -- 弹速预判
  team = true,      -- 过滤队友
  part = "Head",
  fov = 320,
  bspeed = 900,
  range = 900,
  mode = 3,   -- 1 只转方向 / 2 挪到目标点 / 3 连原点一起转
  esp = false,    -- 绘制开关
  espDist = 300,  -- 绘制最大距离
  espCover = true, -- 掩体后是否染成红色
  fovAim = false,  -- 圆圈瞄准：只锁圈内的人（默认关）
  crossAim = true, -- 准星瞄准：选离准星最近的人（默认开）
  aimCover = false,-- 子弹追踪掩体判断：只锁视线不被挡的人
  espStyle = 1,    -- 绘制风格 1=iOS 2=经典 3=霓虹
  espRadius = 8,   -- 圆角
  espStroke = 1.2, -- 描边粗细
  espText = 12,    -- 名字字号
  cuff = false,    -- 自动铐（距离固定 18）
}
local LAST_TARGET = nil
local noticeGui = nil
local visCheck   -- 前向声明，定义在绘制模块里


-- 主线程缓存的瞄准数据（hook 只读这些数，不碰 Instance）
local AIM = { valid = false, point = Vector3.new(0, 0, 0), cam = Vector3.new(0, 0, 0) }

--==============================================================
-- 2. 选目标（只在我们自己的线程跑）
--==============================================================
local function leadPos(part)
  if not S.predict or S.bspeed <= 0 then return part.Position end
  local cam = WS.CurrentCamera
  if not cam then return part.Position end
  local d = (part.Position - cam.CFrame.Position).Magnitude
  local v = part.AssemblyLinearVelocity or Vector3.new(0, 0, 0)
  return part.Position + v * (d / S.bspeed)
end

local STAT = { seen = 0, near = 0, fov = 0 }

local function pickTarget()
  local cam = WS.CurrentCamera
  if not cam then return nil end
  local vp = cam.ViewportSize
  local center = Vector2.new(vp.X / 2, vp.Y / 2)
  local best, bestScore = nil, nil
  local bestD = S.fov
  STAT.seen, STAT.near, STAT.fov = 0, 0, 0
  for _, plr in ipairs(Players:GetPlayers()) do
    if plr ~= LP then
      local char = plr.Character
      local hum = char and char:FindFirstChildOfClass("Humanoid")
      local part = char and (char:FindFirstChild(S.part)
        or char:FindFirstChild("HumanoidRootPart"))
      if hum and part and hum.Health > 0 then
        STAT.seen = STAT.seen + 1
        local dist = (part.Position - cam.CFrame.Position).Magnitude
        if dist <= S.range then
          STAT.near = STAT.near + 1
          local sp, onScreen = cam:WorldToViewportPoint(part.Position)
          if onScreen and sp.Z > 0 then
            local d = (Vector2.new(sp.X, sp.Y) - center).Magnitude
            local okFov = (not S.fovAim) or (d <= bestD)
            local okCover = (not S.aimCover)
              or (visCheck ~= nil and visCheck(cam.CFrame.Position, part, plr))
            if okFov and okCover then
              STAT.fov = STAT.fov + 1
              local score = S.crossAim and d or dist
              if (not bestScore) or score < bestScore then
                best = { part = part, plr = plr, dist = dist }
                bestScore = score
              end
            end
          end
        end
      end
    end
  end
  return best
end

--==============================================================
-- 3. 找并 hook ClientGuns.MakeGunProjectiles
--==============================================================
local UF = table.unpack or unpack
local hookedPath, calls = nil, 0
local snapshots = {}          -- hook 线程只写，主线程读
local applied = 0

local function nameHit(n)
  local s = string.lower(n)
  if s == "clientguns" then return true end
  if s:find("clientgun", 1, true) then return true end
  if s:find("projectile", 1, true) then return true end
  if s:find("weapon", 1, true) then return true end
  return false
end

local function fullName(o)
  local ok, v = pcall(function() return o:GetFullName() end)
  if ok and type(v) == "string" then return v end
  local ok2, n = pcall(function() return o.Name end)
  if ok2 and type(n) == "string" then return n end
  return "?"
end

-- hook 内使用的纯 Lua 预处理（禁止任何 Instance 访问）
local DIR_PAT = { "direction", "dir", "velocity", "lookvector", "aimdir",
  "shotdir" }
local function isDirKey(k)
  local s = string.lower(tostring(k))
  for i = 1, #DIR_PAT do
    if s:find(DIR_PAT[i], 1, true) then return true end
  end
  return false
end

local function prep(args, n)
  -- 1) 记录一份快照（浅拷贝，纯 Lua）
  if #snapshots < 3 then
    local snap = {}
    for i = 1, n do snap[i] = args[i] end
    snapshots[#snapshots + 1] = snap
  end
  -- 2) 改写方向（只用主线程缓存的 AIM）
  if not S.aim or not AIM.valid then return end
  for i = 1, n do
    local tb = args[i]
    if type(tb) == "table" then
      local origin = AIM.cam
      local o = rawget(tb, "Origin") or rawget(tb, "Position")
      if typeof(o) == "Vector3" then origin = o end
      for k, v in pairs(tb) do
        if typeof(v) == "Vector3" and isDirKey(k) and v.Magnitude > 0.01 then
          local d = AIM.point - origin
          if d.Magnitude > 0.01 then
            tb[k] = d.Unit * v.Magnitude
            applied = applied + 1
          end
        end
      end
    end
  end

  -- 3) CFrame 参数（这游戏就是走这条）
  local firstCF = nil
  for i = 1, n do
    if typeof(args[i]) == "CFrame" then
      firstCF = i
      break
    end
  end
  if not firstCF then return end
  local originPos = args[firstCF].Position
  local d = AIM.point - originPos
  if d.Magnitude < 0.01 then return end
  for i = firstCF, n do
    local v = args[i]
    if typeof(v) == "CFrame" then
      if i == firstCF then
        if S.mode == 3 then
          args[i] = CFrame.lookAt(v.Position, v.Position + d.Unit)
          applied = applied + 1
        end
      elseif S.mode == 2 then
        args[i] = CFrame.lookAt(AIM.point, AIM.point + d.Unit)
        applied = applied + 1
      else
        args[i] = CFrame.lookAt(v.Position, v.Position + d.Unit)
        applied = applied + 1
      end
    end
  end
end

local function hookTable(tbl, key, path)
  if hookedPath then return true end
  if typeof(hookfunction) ~= "function" then return false end
  local fn = tbl[key]
  if type(fn) ~= "function" then return false end
  local orig
  local ok = pcall(function()
    orig = hookfunction(fn, function(...)
      calls = calls + 1
      local n = select("#", ...)
      local args = { ... }
      pcall(prep, args, n)
      return orig(UF(args, 1, n))
    end)
  end)
  if ok and type(orig) == "function" then
    hookedPath = path
    return true
  end
  return false
end

-- 3.1 先用栈里给出的确切路径
do
  local ok, mod = pcall(function()
    local rs = game:GetService("ReplicatedStorage")
    local node = rs
    for _, seg in ipairs({ "Client", "Wanted", "Modules", "ClientTools",
      "ToolModules", "ClientGuns" }) do
      node = node and node:FindFirstChild(seg)
    end
    return node
  end)
  if ok and mod then
    local okReq, tbl = pcall(require, mod)
    if okReq and type(tbl) == "table" then
      hookTable(tbl, "MakeGunProjectiles", fullName(mod) .. ".MakeGunProjectiles")
    end
  end
end

-- 3.2 退路：getgc 扫表
if not hookedPath and typeof(getgc) == "function" then
  pcall(function()
    for _, obj in ipairs(getgc(true)) do
      if type(obj) == "table" then
        local f = rawget(obj, "MakeGunProjectiles")
        if type(f) == "function" then
          if hookTable(obj, "MakeGunProjectiles",
            "getgc:MakeGunProjectiles") then break end
        end
      end
    end
  end)
end

--==============================================================
-- 3.5 自动铐：Network.FireServer("arrest", UserId)，距离固定 18
--==============================================================
local CUFF_DIST = 18
local CUFF_INTERVAL = 0.5
local cuffNet, cuffLast, cuffTries = nil, 0, 0

do
  local ok = pcall(function()
    local rs = game:GetService("ReplicatedStorage")
    local node = rs
    for _, seg in ipairs({ "Shared", "Core", "Network" }) do
      node = node and node:FindFirstChild(seg)
    end
    if not node then error("no Network") end
    cuffNet = require(node)
  end)
  if not ok or type(cuffNet) ~= "table"
    or type(cuffNet.FireServer) ~= "function" then
    cuffNet = nil
  end
end

local function cuffSameTeam(plr)
  local a, b = plr:GetAttribute("currentTeam"), LP:GetAttribute("currentTeam")
  if a ~= nil and b ~= nil then return tostring(a) == tostring(b) end
  if LP.Team and plr.Team == LP.Team then return true end
  return false
end

local function cuffIsCuffed(plr)
  local ok, attrs = pcall(function() return plr:GetAttributes() end)
  if not ok then return false end
  for k, v in pairs(attrs) do
    local kl = string.lower(k)
    if (kl:find("cuff") or kl:find("restrain") or kl:find("hands"))
      and v == true then return true end
  end
  return false
end

local function cuffPick()
  local char = LP.Character
  local root = char and char:FindFirstChild("HumanoidRootPart")
  if not root then return nil end
  local best, bestD = nil, CUFF_DIST
  for _, plr in ipairs(Players:GetPlayers()) do
    if plr ~= LP then
      local c = plr.Character
      local hum = c and c:FindFirstChildOfClass("Humanoid")
      local r = c and c:FindFirstChild("HumanoidRootPart")
      if hum and hum.Health > 0 and r and not cuffIsCuffed(plr)
        and not cuffSameTeam(plr) then
        local d = (r.Position - root.Position).Magnitude
        if d <= bestD then best, bestD = plr, d end
      end
    end
  end
  return best, bestD
end

--==============================================================
-- 4. 界面（全部在我们自己的线程刷新）
--==============================================================
local gui = Instance.new("ScreenGui")
gui.Enabled = false
gui.Name = "BT"
gui.ResetOnSpawn = false
gui.DisplayOrder = 900
do
  local host
  if typeof(gethui) == "function" then
    local ok, h = pcall(gethui)
    if ok then host = h end
  end
  if not host then
    local ok, h = pcall(function() return LP.PlayerGui end)
    if ok then host = h end
  end
  pcall(function() gui.Parent = host end)
end

-- 屏幕中心视场圈
local ringGui = Instance.new("ScreenGui")
ringGui.Enabled = false
ringGui.Name = "BT_Fov"
ringGui.ResetOnSpawn = false
ringGui.IgnoreGuiInset = true
ringGui.DisplayOrder = 4
do
  local host
  if typeof(gethui) == "function" then
    local ok, h = pcall(gethui)
    if ok then host = h end
  end
  if not host then
    local ok, h = pcall(function() return LP.PlayerGui end)
    if ok then host = h end
  end
  pcall(function() ringGui.Parent = host end)
end

local ring = Instance.new("Frame")
ring.AnchorPoint = Vector2.new(0.5, 0.5)
ring.Position = UDim2.fromScale(0.5, 0.5)
ring.BackgroundTransparency = 1
ring.BorderSizePixel = 0
ring.Size = UDim2.fromOffset(S.fov * 2, S.fov * 2)
ring.Parent = ringGui
local ringCorner = Instance.new("UICorner")
ringCorner.CornerRadius = UDim.new(1, 0)
ringCorner.Parent = ring
local ringStroke = Instance.new("UIStroke")
ringStroke.Color = Color3.fromRGB(120, 200, 255)
ringStroke.Thickness = 1.5
ringStroke.Transparency = 0.35
ringStroke.Parent = ring

--==============================================================
-- 绘制（ESP）：用 ScreenGui 元素，和圆圈同一套屏幕坐标
--   （Drawing 库在手机上有 DPI 偏移，所以不用它）
--==============================================================
local espGui = Instance.new("ScreenGui")
espGui.Name = "BT_Esp"
espGui.ResetOnSpawn = false
espGui.IgnoreGuiInset = true
espGui.DisplayOrder = 3
do
  local host
  if typeof(gethui) == "function" then
    local ok, h = pcall(gethui)
    if ok then host = h end
  end
  if not host then
    local ok, h = pcall(function() return LP.PlayerGui end)
    if ok then host = h end
  end
  pcall(function() espGui.Parent = host end)
end

-- 三种风格：可见/遮挡颜色、底色、圆角/描边/字号默认值
local ESP_STYLES = {
  { name = "iOS", radius = 8, stroke = 1.2, text = 12,
    visA = Color3.fromRGB(255, 255, 255),
    hidA = Color3.fromRGB(255, 95, 95),
    visB = Color3.fromRGB(255, 255, 255),
    hidB = Color3.fromRGB(255, 165, 165),
    fill = Color3.fromRGB(20, 20, 24), fillTr = 0.72 },
  { name = "经典", radius = 0, stroke = 1.5, text = 13,
    visA = Color3.fromRGB(90, 255, 130),
    hidA = Color3.fromRGB(255, 55, 55),
    visB = Color3.fromRGB(225, 255, 235),
    hidB = Color3.fromRGB(255, 140, 140),
    fill = Color3.fromRGB(0, 0, 0), fillTr = 1 },
  { name = "霓虹", radius = 4, stroke = 2.0, text = 12,
    visA = Color3.fromRGB(0, 255, 220),
    hidA = Color3.fromRGB(255, 60, 200),
    visB = Color3.fromRGB(160, 255, 245),
    hidB = Color3.fromRGB(255, 150, 230),
    fill = Color3.fromRGB(10, 20, 30), fillTr = 0.85 },
}

local espItems = {}
local espVis, espHid = 0, 0

-- 每个玩家的绘制元素：
--   full  = 经典/霓虹 的整框
--   corners(8) = iOS 的四角（横竖各四段）
--   circle = 头顶圆环，name = 圈上名字，dist = 脚下距离，hp = 右侧血量
--   barBg/bar = 左侧竖直血条
local function newEspItem()
  local e = {}
  local f = Instance.new("Frame")
  f.BackgroundTransparency = 1
  f.BorderSizePixel = 0
  f.Visible = false
  f.Parent = espGui
  e.frame = f

  local full = Instance.new("Frame")
  full.Size = UDim2.fromScale(1, 1)
  full.BackgroundColor3 = Color3.fromRGB(20, 20, 24)
  full.BackgroundTransparency = 0.72
  full.BorderSizePixel = 0
  full.Parent = f
  local co = Instance.new("UICorner")
  co.CornerRadius = UDim.new(0, 8)
  co.Parent = full
  local st = Instance.new("UIStroke")
  st.Thickness = 1.2
  st.Transparency = 0.15
  st.Parent = full
  e.full, e.corner, e.stroke = full, co, st

  local corners = {}
  for i = 1, 8 do
    local c = Instance.new("Frame")
    c.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
    c.BorderSizePixel = 0
    c.Size = UDim2.fromOffset(10, 1.5)
    c.Visible = false
    c.Parent = f
    corners[i] = c
  end
  e.corners = corners

  local circle = Instance.new("Frame")
  circle.Size = UDim2.fromOffset(10, 10)
  circle.AnchorPoint = Vector2.new(0.5, 1)
  circle.Position = UDim2.new(0.5, 0, 0, -2)
  circle.BackgroundTransparency = 1
  circle.BorderSizePixel = 0
  circle.Visible = false
  circle.Parent = f
  local cc = Instance.new("UICorner")
  cc.CornerRadius = UDim.new(1, 0)
  cc.Parent = circle
  local cst = Instance.new("UIStroke")
  cst.Thickness = 1.2
  cst.Parent = circle
  e.circle, e.circleStroke = circle, cst

  local name = Instance.new("TextLabel")
  name.BackgroundTransparency = 1
  name.Font = Enum.Font.GothamBold
  name.TextSize = 12
  name.TextStrokeTransparency = 0.4
  name.AnchorPoint = Vector2.new(0.5, 1)
  name.Position = UDim2.new(0.5, 0, 0, -14)
  name.Size = UDim2.new(0, 200, 0, 16)
  name.Text = ""
  name.Visible = false
  name.Parent = f
  e.name = name

  local distL = Instance.new("TextLabel")
  distL.BackgroundTransparency = 1
  distL.Font = Enum.Font.Gotham
  distL.TextSize = 11
  distL.TextStrokeTransparency = 0.4
  distL.AnchorPoint = Vector2.new(0.5, 0)
  distL.Position = UDim2.new(0.5, 0, 1, 2)
  distL.Size = UDim2.new(0, 100, 0, 14)
  distL.Text = ""
  distL.Visible = false
  distL.Parent = f
  e.dist = distL

  local hp = Instance.new("TextLabel")
  hp.BackgroundTransparency = 1
  hp.Font = Enum.Font.GothamBold
  hp.TextSize = 11
  hp.TextStrokeTransparency = 0.35
  hp.AnchorPoint = Vector2.new(0, 0.5)
  hp.Position = UDim2.new(1, 6, 0.5, 0)
  hp.Size = UDim2.new(0, 70, 0, 14)
  hp.TextXAlignment = Enum.TextXAlignment.Left
  hp.Text = ""
  hp.Visible = false
  hp.Parent = f
  e.hp = hp

  local barBg = Instance.new("Frame")
  barBg.AnchorPoint = Vector2.new(1, 0)
  barBg.Position = UDim2.new(0, -4, 0, 0)
  barBg.Size = UDim2.new(0, 2, 1, 0)
  barBg.BackgroundColor3 = Color3.fromRGB(30, 30, 34)
  barBg.BackgroundTransparency = 0.35
  barBg.BorderSizePixel = 0
  barBg.Visible = false
  barBg.Parent = f
  local bar = Instance.new("Frame")
  bar.AnchorPoint = Vector2.new(0, 1)
  bar.Position = UDim2.new(0, 0, 1, 0)
  bar.Size = UDim2.new(1, 0, 1, 0)
  bar.BorderSizePixel = 0
  bar.Parent = barBg
  e.barBg, e.bar = barBg, bar

  return e
end

local function hideEsp()
  for _, e in ipairs(espItems) do
    pcall(function() e.frame.Visible = false end)
  end
end

local espParams = RaycastParams.new()
pcall(function()
  espParams.IgnoreWater = true
  local ok, v = pcall(function() return Enum.RaycastFilterType.Exclude end)
  if ok and v then
    espParams.FilterType = v
  else
    local ok2, v2 = pcall(function()
      return Enum.RaycastFilterType.Blacklist
    end)
    if ok2 and v2 then espParams.FilterType = v2 end
  end
end)

-- 掩体判断：相机到目标之间有没有墙（同一玩家同一部位 0.2 秒判一次）
local coverCache = {}
visCheck = function(camPos, part, plr)
  local now = os.clock()
  local c = coverCache[plr]
  if c and c.part == part and (now - c.t) < 0.2 then return c.vis end
  local filt = {}
  if part.Parent then table.insert(filt, part.Parent) end
  if LP.Character then table.insert(filt, LP.Character) end
  pcall(function() espParams.FilterDescendantsInstances = filt end)
  local ok, res = pcall(WS.Raycast, WS, camPos,
    part.Position - camPos, espParams)
  local vis = (not ok) or (res == nil)
  coverCache[plr] = { t = now, vis = vis, part = part }
  return vis
end

local function hpColor(ratio)
  if ratio > 0.6 then return Color3.fromRGB(120, 240, 150) end
  if ratio > 0.3 then return Color3.fromRGB(255, 215, 90) end
  return Color3.fromRGB(255, 95, 95)
end

local function updateEsp()
  if not S.esp then
    if #espItems > 0 then hideEsp() end
    return
  end
  local cam = WS.CurrentCamera
  if not cam then return end
  local camPos = cam.CFrame.Position
  local idx = 0
  espVis, espHid = 0, 0
  local style = ESP_STYLES[S.espStyle] or ESP_STYLES[1]
  local isIOS = (S.espStyle == 1)
  local thick = math.max(1, S.espStroke)
  for _, plr in ipairs(Players:GetPlayers()) do
    if plr ~= LP then
      local char = plr.Character
      local hum = char and char:FindFirstChildOfClass("Humanoid")
      local head = char and char:FindFirstChild("Head")
      local root = char and char:FindFirstChild("HumanoidRootPart")
      if hum and hum.Health > 0 and head and root then
        local dist = (root.Position - camPos).Magnitude
        local seen = (not S.espCover) or visCheck(camPos, head, plr)
        if dist <= S.espDist then
          idx = idx + 1
          local e = espItems[idx]
          if not e then
            e = newEspItem()
            espItems[idx] = e
          end
          local hp, hOn = cam:WorldToViewportPoint(head.Position)
          local rp, rOn = cam:WorldToViewportPoint(root.Position)
          if hOn and rOn and hp.Z > 0 then
            local h = math.abs(rp.Y - hp.Y) * 2.1
            if h < 14 then h = 14 end
            local w = h * 0.55
            e.frame.Size = UDim2.fromOffset(w, h)
            e.frame.Position = UDim2.fromOffset(hp.X - w / 2, hp.Y - h * 0.15)
            local colA = seen and style.visA or style.hidA
            local colB = seen and style.visB or style.hidB
            e.frame.Visible = true
            e.name.TextSize = S.espText
            e.name.TextColor3 = colB
            e.dist.TextColor3 = colB
            e.dist.Font = Enum.Font.Gotham
            e.dist.TextSize = math.max(9, S.espText - 1)
            if isIOS then
              -- iOS：四角框 + 头顶圆环 + 圈上名字 + 脚下距离 + 右侧血量
              e.full.Visible = false
              local L = math.clamp(math.floor(math.min(w, h) * 0.16), 4, 9)
              for i = 1, 8 do
                local c = e.corners[i]
                c.Visible = true
                c.BackgroundColor3 = colA
                if i == 1 or i == 5 then
                  c.AnchorPoint = Vector2.new(0, 0)
                  c.Position = UDim2.new(0, 0, 0, 0)
                  c.Size = UDim2.fromOffset(L, thick)
                elseif i == 2 or i == 6 then
                  c.AnchorPoint = Vector2.new(0, 0)
                  c.Position = UDim2.new(0, 0, 0, 0)
                  c.Size = UDim2.fromOffset(thick, L)
                elseif i == 3 or i == 7 then
                  c.AnchorPoint = Vector2.new(1, 0)
                  c.Position = UDim2.new(1, 0, 0, 0)
                  c.Size = UDim2.fromOffset(L, thick)
                else
                  c.AnchorPoint = Vector2.new(1, 0)
                  c.Position = UDim2.new(1, 0, 0, 0)
                  c.Size = UDim2.fromOffset(thick, L)
                end
              end
              -- 下面四个角（i=5..8）锚点改到底部
              e.corners[5].Position = UDim2.new(0, 0, 1, 0)
              e.corners[6].Position = UDim2.new(0, 0, 1, 0)
              e.corners[7].Position = UDim2.new(1, 0, 1, 0)
              e.corners[8].Position = UDim2.new(1, 0, 1, 0)
              e.corners[5].Size = UDim2.fromOffset(L, thick)
              e.corners[6].Size = UDim2.fromOffset(thick, L)
              e.corners[7].Size = UDim2.fromOffset(L, thick)
              e.corners[8].Size = UDim2.fromOffset(thick, L)
              e.corners[5].AnchorPoint = Vector2.new(0, 1)
              e.corners[6].AnchorPoint = Vector2.new(0, 1)
              e.corners[7].AnchorPoint = Vector2.new(1, 1)
              e.corners[8].AnchorPoint = Vector2.new(1, 1)

              e.circle.Visible = true
              e.circleStroke.Color = colA
              e.circleStroke.Thickness = thick
              e.name.Visible = true
              e.name.Text = plr.Name
              e.name.AnchorPoint = Vector2.new(0.5, 1)
              e.name.Position = UDim2.new(0.5, 0, 0, -14)
              e.dist.Visible = true
              e.dist.Text = tostring(math.floor(dist + 0.5))
              e.hp.Visible = true
              local maxH = math.max(hum.MaxHealth, 1)
              local ratio = hum.Health / maxH
              e.hp.Text = string.format("%d/%d", math.ceil(hum.Health),
                math.ceil(maxH))
              e.hp.TextColor3 = hpColor(ratio)
              e.barBg.Visible = true
              e.bar.Size = UDim2.new(1, 0, ratio, 0)
              e.bar.BackgroundColor3 = hpColor(ratio)
              e.bar.BackgroundTransparency = 0.05
            else
              e.full.Visible = true
              e.full.BackgroundColor3 = style.fill
              e.full.BackgroundTransparency = style.fillTr
              e.corner.CornerRadius = UDim.new(0, S.espRadius)
              e.stroke.Thickness = S.espStroke
              e.stroke.Color = colA
              for i = 1, 8 do e.corners[i].Visible = false end
              e.circle.Visible = false
              e.dist.Visible = false
              e.hp.Visible = false
              e.barBg.Visible = false
              e.name.Visible = true
              e.name.AnchorPoint = Vector2.new(0.5, 1)
              e.name.Position = UDim2.new(0.5, 0, 0, -4)
              e.name.Text = string.format("%s  %dm", plr.Name,
                math.floor(dist + 0.5))
              e.dist.Visible = false
            end
            if seen then espVis = espVis + 1 else espHid = espHid + 1 end
          else
            e.frame.Visible = false
          end
        end
      end
    end
  end
  for i = idx + 1, #espItems do
    local e = espItems[i]
    if e then
      pcall(function() e.frame.Visible = false end)
    end
  end
end

local vp = Vector2.new(800, 360)
do
  local cam = WS.CurrentCamera
  local ok, v = pcall(function() return cam and cam.ViewportSize end)
  if ok and typeof(v) == "Vector2" then vp = v end
end

-- 默认视场圈半径按屏幕高度算，避免默认值把整屏都圈进去
do
  local want = math.floor(vp.Y * 0.30)
  S.fov = math.clamp(want, 70, 260)
  ring.Size = UDim2.fromOffset(S.fov * 2, S.fov * 2)
end

local W = math.clamp(vp.X * 0.36, 220, 280)
local H = math.clamp(vp.Y - 120, 150, 320)

local root = Instance.new("Frame")
root.Size = UDim2.fromOffset(W, H)
root.Position = UDim2.fromOffset(8, 54)
root.BackgroundColor3 = Color3.fromRGB(10, 11, 14)
root.BackgroundTransparency = 0.1
root.BorderSizePixel = 0
root.ClipsDescendants = true
root.Active = true
root.Parent = gui
local rk = Instance.new("UICorner")
rk.CornerRadius = UDim.new(0, 8)
rk.Parent = root
local rs = Instance.new("UIStroke")
rs.Color = Color3.fromRGB(70, 120, 200)
rs.Thickness = 1
rs.Transparency = 0.45
rs.Parent = root

local header = Instance.new("TextButton")
header.Size = UDim2.new(1, 0, 0, 26)
header.BackgroundColor3 = Color3.fromRGB(22, 24, 30)
header.BorderSizePixel = 0
header.AutoButtonColor = false
header.Font = Enum.Font.GothamBold
header.TextSize = 12
header.TextColor3 = Color3.fromRGB(130, 196, 255)
header.TextXAlignment = Enum.TextXAlignment.Left
header.Text = "  子弹追踪 V1.2  [拖动]"
header.Parent = root

local collapseBtn = Instance.new("TextButton")
collapseBtn.Size = UDim2.fromOffset(26, 26)
collapseBtn.Position = UDim2.new(1, -26, 0, 0)
collapseBtn.BackgroundTransparency = 1
collapseBtn.Font = Enum.Font.GothamBold
collapseBtn.TextSize = 16
collapseBtn.TextColor3 = Color3.fromRGB(200, 210, 225)
collapseBtn.Text = "—"
collapseBtn.Parent = root

local scroll = Instance.new("ScrollingFrame")
scroll.Size = UDim2.new(1, 0, 1, -26)
scroll.Position = UDim2.fromOffset(0, 26)
scroll.BackgroundTransparency = 1
scroll.BorderSizePixel = 0
scroll.ScrollBarThickness = 4
scroll.ScrollBarImageColor3 = Color3.fromRGB(80, 120, 190)
scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroll.ScrollingDirection = Enum.ScrollingDirection.Y
scroll.Parent = root
local spad = Instance.new("UIPadding")
spad.PaddingTop = UDim.new(0, 6)
spad.PaddingBottom = UDim.new(0, 6)
spad.PaddingLeft = UDim.new(0, 6)
spad.PaddingRight = UDim.new(0, 6)
spad.Parent = scroll
local slist = Instance.new("UIListLayout")
slist.FillDirection = Enum.FillDirection.Vertical
slist.Padding = UDim.new(0, 4)
slist.SortOrder = Enum.SortOrder.LayoutOrder
slist.Parent = scroll





local function mkBtn(parent, text, x, w)
  local b = Instance.new("TextButton")
  b.Size = UDim2.new(w, -3, 1, 0)
  b.Position = UDim2.new(x, 3, 0, 0)
  b.BackgroundColor3 = Color3.fromRGB(34, 36, 44)
  b.BorderSizePixel = 0
  b.Font = Enum.Font.GothamBold
  b.TextSize = 11
  b.TextColor3 = Color3.fromRGB(220, 226, 235)
  b.Text = text
  b.Parent = parent
  return b
end

local rowF = Instance.new("Frame")
rowF.Size = UDim2.new(1, 0, 0, 26)
rowF.BackgroundTransparency = 1
rowF.Parent = scroll

local fovMinus = mkBtn(rowF, "FOV −20", 0, 0.34)
local fovShow = mkBtn(rowF, "300 px", 0.34, 0.33)
fovShow.AutoButtonColor = false
local fovPlus = mkBtn(rowF, "FOV +20", 0.67, 0.33)

local function drawFov()
  fovShow.Text = tostring(S.fov) .. " px"
end
fovMinus.MouseButton1Click:Connect(function()
  S.fov = math.clamp(S.fov - 20, 60, 900)
  drawFov()
end)
fovPlus.MouseButton1Click:Connect(function()
  S.fov = math.clamp(S.fov + 20, 60, 900)
  drawFov()
end)
drawFov()


local rowE = Instance.new("Frame")
rowE.Size = UDim2.new(1, 0, 0, 26)
rowE.BackgroundTransparency = 1
rowE.Parent = scroll

local espBtn = mkBtn(rowE, "绘制 关", 0, 0.55)
local coverBtn = mkBtn(rowE, "掩体红色", 0.55, 0.45)

local function drawEsp()
  espBtn.Text = "绘制 " .. (S.esp and "开" or "关")
  espBtn.BackgroundColor3 = S.esp and Color3.fromRGB(40, 98, 180)
    or Color3.fromRGB(34, 36, 44)
end
espBtn.MouseButton1Click:Connect(function()
  S.esp = not S.esp
  if not S.esp then hideEsp() end
  drawEsp()
end)
drawEsp()

local function drawCover()
  coverBtn.Text = S.espCover and "掩体红色 开" or "掩体红色 关"
  coverBtn.BackgroundColor3 = S.espCover and Color3.fromRGB(40, 98, 180)
    or Color3.fromRGB(34, 36, 44)
end
coverBtn.MouseButton1Click:Connect(function()
  S.espCover = not S.espCover
  drawCover()
end)
drawCover()

local painters = {}
local function refreshAll()
  for _, f in ipairs(painters) do pcall(f) end
end

local rowS = Instance.new("Frame")
rowS.Size = UDim2.new(1, 0, 0, 26)
rowS.BackgroundTransparency = 1
rowS.Parent = scroll

local styleBtn = mkBtn(rowS, "风格 iOS", 0, 0.5)
local aimCoverBtn = mkBtn(rowS, "子弹掩体 关", 0.5, 0.5)

local function drawStyle()
  local st = ESP_STYLES[S.espStyle] or ESP_STYLES[1]
  styleBtn.Text = "风格 " .. st.name
  aimCoverBtn.Text = "子弹掩体 " .. (S.aimCover and "开" or "关")
  aimCoverBtn.BackgroundColor3 = S.aimCover and Color3.fromRGB(40, 98, 180)
    or Color3.fromRGB(34, 36, 44)
end
styleBtn.MouseButton1Click:Connect(function()
  S.espStyle = S.espStyle % #ESP_STYLES + 1
  local st = ESP_STYLES[S.espStyle]
  S.espRadius, S.espStroke, S.espText = st.radius, st.stroke, st.text
  refreshAll()
  drawStyle()
end)
aimCoverBtn.MouseButton1Click:Connect(function()
  S.aimCover = not S.aimCover
  drawStyle()
end)
drawStyle()


local rowA = Instance.new("Frame")
rowA.Size = UDim2.new(1, 0, 0, 26)
rowA.BackgroundTransparency = 1
rowA.Parent = scroll

local fovAimBtn = mkBtn(rowA, "圆圈瞄准 开", 0, 0.5)
local crossAimBtn = mkBtn(rowA, "准星瞄准 开", 0.5, 0.5)

local function drawAimMode()
  fovAimBtn.Text = "圆圈瞄准 " .. (S.fovAim and "开" or "关")
  fovAimBtn.BackgroundColor3 = S.fovAim and Color3.fromRGB(40, 98, 180)
    or Color3.fromRGB(34, 36, 44)
  crossAimBtn.Text = "准星瞄准 " .. (S.crossAim and "开" or "关")
  crossAimBtn.BackgroundColor3 = S.crossAim and Color3.fromRGB(40, 98, 180)
    or Color3.fromRGB(34, 36, 44)
end
fovAimBtn.MouseButton1Click:Connect(function()
  S.fovAim = not S.fovAim
  drawAimMode()
end)
crossAimBtn.MouseButton1Click:Connect(function()
  S.crossAim = not S.crossAim
  drawAimMode()
end)
drawAimMode()

local rowD = Instance.new("Frame")
rowD.Size = UDim2.new(1, 0, 0, 26)
rowD.BackgroundTransparency = 1
rowD.Parent = scroll

local distMinus = mkBtn(rowD, "距离 −100", 0, 0.34)
local distShow = mkBtn(rowD, "300 m", 0.34, 0.33)
distShow.AutoButtonColor = false
local distPlus = mkBtn(rowD, "距离 +100", 0.67, 0.33)

local function drawDist()
  distShow.Text = tostring(S.espDist) .. " m"
end
distMinus.MouseButton1Click:Connect(function()
  S.espDist = math.clamp(S.espDist - 100, 100, 3000)
  drawDist()
end)
distPlus.MouseButton1Click:Connect(function()
  S.espDist = math.clamp(S.espDist + 100, 100, 3000)
  drawDist()
end)
drawDist()

local rowCuff = Instance.new("Frame")
rowCuff.Size = UDim2.new(1, 0, 0, 26)
rowCuff.BackgroundTransparency = 1
rowCuff.Parent = scroll

local cuffBtn = mkBtn(rowCuff, "自动铐 关", 0, 1)
local function drawCuff()
  cuffBtn.Text = "自动铐 " .. (S.cuff and "开" or "关")
  if S.cuff then
    cuffBtn.BackgroundColor3 = Color3.fromRGB(190, 70, 70)
    cuffBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
  else
    cuffBtn.BackgroundColor3 = Color3.fromRGB(34, 36, 44)
    cuffBtn.TextColor3 = Color3.fromRGB(220, 226, 235)
  end
end
cuffBtn.MouseButton1Click:Connect(function()
  S.cuff = not S.cuff
  drawCuff()
end)
drawCuff()

local rowB2 = Instance.new("Frame")
rowB2.Size = UDim2.new(1, 0, 0, 26)
rowB2.BackgroundTransparency = 1
rowB2.Parent = scroll

local aimBtn = mkBtn(rowB2, "瞄准改写 关", 0, 0.34)
local stopBtn = mkBtn(rowB2, "卸载", 0.5, 0.5)

-- 拖动 + 收起
do
  local dragging, startPos, dragStart = false, nil, nil
  local function isPress(i)
    if i.UserInputType == Enum.UserInputType.Touch then return true end
    if i.UserInputType == Enum.UserInputType.MouseButton1 then return true end
    return false
  end
  header.InputBegan:Connect(function(i)
    if isPress(i) then
      dragging = true
      dragStart = i.Position
      startPos = root.Position
    end
  end)
  UIS.InputChanged:Connect(function(i)
    if not dragging then return end
    local t = i.UserInputType
    if t == Enum.UserInputType.MouseMovement
      or t == Enum.UserInputType.Touch then
      local d = i.Position - dragStart
      local nx = startPos.X.Offset + d.X
      local ny = startPos.Y.Offset + d.Y
      local abs = root.AbsoluteSize
      nx = math.clamp(nx, 0, math.max(0, vp.X - abs.X))
      ny = math.clamp(ny, 0, math.max(0, vp.Y - math.min(abs.Y, vp.Y)))
      root.Position = UDim2.fromOffset(nx, ny)
    end
  end)
  UIS.InputEnded:Connect(function(i)
    if isPress(i) then dragging = false end
  end)

  collapseBtn.MouseButton1Click:Connect(function()
    local collapsed = scroll.Visible
    scroll.Visible = not collapsed
    root.Size = collapsed and UDim2.fromOffset(W, 26) or UDim2.fromOffset(W, H)
    collapseBtn.Text = collapsed and "+" or "—"
  end)
end

local function drawAim()
  aimBtn.Text = "子追 " .. (S.aim and "开" or "关")
  aimBtn.BackgroundColor3 = S.aim and Color3.fromRGB(40, 98, 180)
    or Color3.fromRGB(34, 36, 44)
end
aimBtn.MouseButton1Click:Connect(function()
  S.aim = not S.aim
  drawAim()
end)
drawAim()


--==============================================================
-- 5. 主线程循环：选目标 + 格式化快照（唯一能碰 Instance 的地方）
--==============================================================
local function brief(v)
  local t = typeof(v)
  if t == "Vector3" then
    return ("V3(%.1f,%.1f,%.1f)"):format(v.X, v.Y, v.Z)
  elseif t == "CFrame" then
    local p = v.Position
    return ("CF(%.1f,%.1f,%.1f)"):format(p.X, p.Y, p.Z)
  elseif t == "Instance" then
    return "Inst:" .. v.ClassName
  end
  return tostring(v)
end

local function describe(snap)
  local out = {}
  local n = #snap
  table.insert(out, "开枪参数 " .. n .. " 个")
  for i = 1, math.min(n, 7) do
    local v = snap[i]
    table.insert(out, (" %d %s = %s"):format(i, typeof(v), brief(v)))
    if type(v) == "table" then
      local c = 0
      for k, sub in pairs(v) do
        c = c + 1
        if c <= 8 then
          table.insert(out, ("   .%s(%s)=%s"):format(tostring(k),
            typeof(sub), brief(sub)))
        end
      end
      if c > 8 then table.insert(out, ("   … %d 字段"):format(c)) end
    end
  end
  return table.concat(out, "\n")
end

local conn
local autoDone = false
local t0 = os.clock()
conn = RunService.RenderStepped:Connect(function(dt)
  pcall(function()
    local t = pickTarget()
    LAST_TARGET = t and t.plr.Name or nil
    local cam = WS.CurrentCamera
    AIM.valid = false
    if t and cam then
      AIM.point = leadPos(t.part)
      AIM.cam = cam.CFrame.Position
      AIM.valid = true
    end

    updateEsp()

    -- 自动铐：距离固定 18，每 0.5 秒发一次 arrest
    if S.cuff and cuffNet then
      local now = os.clock()
      if now - cuffLast >= CUFF_INTERVAL then
        local who = cuffPick()
        if who then
          cuffLast = now
          cuffTries = cuffTries + 1
          pcall(function()
            cuffNet.FireServer("arrest", who.UserId)
          end)
        end
      end
    end

    -- 视场圈每帧跟随：半径 = FOV，圈内有目标就变绿
    ring.Visible = S.fovAim
    ring.Size = UDim2.fromOffset(S.fov * 2, S.fov * 2)
    if t then
      ringStroke.Color = Color3.fromRGB(90, 255, 130)
      ringStroke.Transparency = 0.15
    else
      ringStroke.Color = Color3.fromRGB(120, 200, 255)
      ringStroke.Transparency = 0.4
    end

  end)
end)

local function stop()
  if conn then conn:Disconnect() end
  pcall(hideEsp)
  pcall(function() espGui:Destroy() end)
  pcall(function() ringGui:Destroy() end)
  pcall(function()
    if noticeGui then noticeGui:Destroy() end
  end)
  pcall(function() gui:Destroy() end)
  G.BT_STOP = nil
  G.BT_DEBUG = nil
end
G.BT_STOP = stop
stopBtn.MouseButton1Click:Connect(stop)
G.BT = S
G.BT_CUFF = { pick = cuffPick, net = cuffNet }
G.BT_DEBUG = function()
  return {
    target = LAST_TARGET,
    calls = calls,
    applied = applied,
    valid = AIM.valid,
    path = hookedPath,
    stat = STAT,
    espVis = espVis,
    espHid = espHid,
    cuffNet = cuffNet ~= nil,
    cuffTries = cuffTries,
  }
end

--==============================================================
-- 首次运行公告（勾选「不再提醒」后写文件记住）
--==============================================================
local NOTICE_FILE = "BT_no_notice_" .. BT_VERSION .. ".txt"

local function noticeSeen()
  if G.BT_NO_NOTICE then return true end
  if (typeof(isfile) == "function") and (typeof(readfile) == "function") then
    local ok, v = pcall(function()
      if isfile(NOTICE_FILE) then return readfile(NOTICE_FILE) end
      return nil
    end)
    if ok and v == "1" then return true end
  end
  return false
end

local function rememberNoNotice()
  G.BT_NO_NOTICE = true
  if typeof(writefile) == "function" then
    pcall(writefile, NOTICE_FILE, "1")
  end
end

local function showNotice()
  local nGui = Instance.new("ScreenGui")
  nGui.Name = "BT_Notice"
  noticeGui = nGui
  nGui.ResetOnSpawn = false
  nGui.DisplayOrder = 950
  do
    local host
    if typeof(gethui) == "function" then
      local ok, h = pcall(gethui)
      if ok then host = h end
    end
    if not host then
      local ok, h = pcall(function() return LP.PlayerGui end)
      if ok then host = h end
    end
    pcall(function() nGui.Parent = host end)
  end

  local card = Instance.new("Frame")
  card.Size = UDim2.fromOffset(270, 190)
  card.Position = UDim2.new(0.5, -135, 0.35, -95)
  card.BackgroundColor3 = Color3.fromRGB(16, 17, 21)
  card.BackgroundTransparency = 0.05
  card.BorderSizePixel = 0
  card.Parent = nGui
  local cc = Instance.new("UICorner")
  cc.CornerRadius = UDim.new(0, 10)
  cc.Parent = card
  local cs = Instance.new("UIStroke")
  cs.Color = Color3.fromRGB(90, 150, 235)
  cs.Thickness = 1
  cs.Transparency = 0.35
  cs.Parent = card

  local title = Instance.new("TextLabel")
  title.Size = UDim2.new(1, -20, 0, 26)
  title.Position = UDim2.fromOffset(10, 10)
  title.BackgroundTransparency = 1
  title.Font = Enum.Font.GothamBold
  title.TextSize = 13
  title.TextColor3 = Color3.fromRGB(140, 200, 255)
  title.TextXAlignment = Enum.TextXAlignment.Left
  title.Text = "公告"
  title.Parent = card

  local body = Instance.new("TextLabel")
  body.Size = UDim2.new(1, -20, 0, 110)
  body.Position = UDim2.fromOffset(10, 40)
  body.BackgroundTransparency = 1
  body.Font = Enum.Font.Gotham
  body.TextSize = 12
  body.TextColor3 = Color3.fromRGB(222, 228, 238)
  body.TextWrapped = true
  body.TextXAlignment = Enum.TextXAlignment.Left
  body.TextYAlignment = Enum.TextYAlignment.Top
  body.Text = "V1.2 更新\n· iOS 风格：四角框 + 头顶圆环 + 血量\n· 三种绘制风格：iOS / 经典 / 霓虹\n· 圆圈瞄准默认关，准星瞄准默认开\n· 新增「子弹掩体」开关：只锁无遮挡目标\n· 绘制改用 UI 坐标，修复偏移\n· 新增自动铐（距离固定 18）"
  body.Parent = card

  local remember = false
  local checkBtn = Instance.new("TextButton")
  checkBtn.Size = UDim2.new(0.55, -12, 0, 24)
  checkBtn.Position = UDim2.new(0, 10, 1, -38)
  checkBtn.BackgroundTransparency = 1
  checkBtn.Font = Enum.Font.Gotham
  checkBtn.TextSize = 11
  checkBtn.TextColor3 = Color3.fromRGB(190, 200, 215)
  checkBtn.TextXAlignment = Enum.TextXAlignment.Left
  checkBtn.Text = "☐ 不再提醒"
  checkBtn.Parent = card
  checkBtn.MouseButton1Click:Connect(function()
    remember = not remember
    checkBtn.Text = (remember and "☑ " or "☐ ") .. "不再提醒"
  end)

  local okBtn = Instance.new("TextButton")
  okBtn.Size = UDim2.new(0.4, -10, 0, 24)
  okBtn.Position = UDim2.new(0.6, 0, 1, -38)
  okBtn.BackgroundColor3 = Color3.fromRGB(40, 98, 180)
  okBtn.BorderSizePixel = 0
  okBtn.Font = Enum.Font.GothamBold
  okBtn.TextSize = 12
  okBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
  okBtn.Text = "知道了"
  okBtn.Parent = card
  local oc = Instance.new("UICorner")
  oc.CornerRadius = UDim.new(0, 6)
  oc.Parent = okBtn
  okBtn.MouseButton1Click:Connect(function()
    if remember then rememberNoNotice() end
    pcall(function() nGui:Destroy() end)
  end)
end

-- 开场动画结束后再显示面板与公告
local introDone = false
local function finishIntro()
  if introDone then return end
  introDone = true
  pcall(function() gui.Enabled = true end)
  pcall(function() ringGui.Enabled = true end)
  if not noticeSeen() then showNotice() end
end


--==============================================================
-- 开场动画：WANTED 逐字母出现，结束后留半透明黑色底，再淡出
--==============================================================
do
  local okAll = pcall(function()
    local aGui = Instance.new("ScreenGui")
    aGui.Name = "BT_Intro"
    aGui.ResetOnSpawn = false
    aGui.IgnoreGuiInset = true
    aGui.DisplayOrder = 1100
    local host
    if typeof(gethui) == "function" then
      local ok, h = pcall(gethui)
      if ok then host = h end
    end
    if not host then
      local ok, h = pcall(function() return LP.PlayerGui end)
      if ok then host = h end
    end
    pcall(function() aGui.Parent = host end)

    local bg = Instance.new("Frame")
    bg.Size = UDim2.new(1, 0, 1, 0)
    bg.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
    bg.BackgroundTransparency = 1
    bg.BorderSizePixel = 0
    bg.Parent = aGui

    local word = Instance.new("TextLabel")
    word.Size = UDim2.new(1, 0, 0, 96)
    word.Position = UDim2.new(0, 0, 0.5, -48)
    word.BackgroundTransparency = 1
    word.Font = Enum.Font.GothamBlack
    word.TextSize = 66
    word.TextColor3 = Color3.fromRGB(245, 245, 245)
    word.Text = ""
    word.Parent = aGui

    task.spawn(function()
      task.wait(0.15)
      bg.BackgroundTransparency = 0.45
      local s = "WANTED"
      for i = 1, #s do
        word.Text = string.sub(s, 1, i)
        task.wait(0.16)
      end
      task.wait(0.9)
      local faded = false
      pcall(function()
        local ts = game:GetService("TweenService")
        local tw1 = ts:Create(bg, TweenInfo.new(0.5),
          { BackgroundTransparency = 1 })
        local tw2 = ts:Create(word, TweenInfo.new(0.5),
          { TextTransparency = 1 })
        tw1:Play()
        tw2:Play()
        faded = true
      end)
      task.wait(faded and 0.65 or 0.05)
      pcall(function() aGui:Destroy() end)
      finishIntro()
    end)
  end)
  if not okAll then
    finishIntro()
  end
end

-- 兜底：动画线程万一没跑完，4 秒后强制显示面板
task.spawn(function()
  task.wait(4)
  finishIntro()
end)


