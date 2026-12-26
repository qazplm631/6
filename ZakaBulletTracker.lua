--[[ ============================================================
   EH Bullet Track Merged + ESP5 · Emergency Hamburg（忍者注入器）
   ------------------------------------------------------------
   枪械：V1 逻辑（弹速预判，无 RTT）。面板中隐藏且固定：
         打击部位 = 身（UpperTorso），预判 = 开，起点 = 头部。
         电击枪：最新版，支持 Vector3/数字两种远程参数和 DeployPoint。
   ESP：玩家ESP 绘制非队友，队伍ESP 绘制同队，通缉ESP 绘制通缉玩家（优先，
        橙色 + "通缉" 标记）。每个框带名字、队伍、距离和血条。
   已知队伍：Player.Team.Name；Team 为空按 Citizen。通缉判定：HumanoidRootPart
   的 "IsWanted" 属性为 true（与公开 EH 脚本一致）。
   电击枪默认只锁通缉玩家，面板「电击枪: 仅通缉/全部」可切换。
   破胎器：并入原先独立的重定向功能，面板只保留「破胎器: 开/关」一个开关。
        必须在游戏里手动投掷 Stop Stick；钩子只把游戏发出的 Stop Stick 远程
        落点改成通缉玩家车辆前方。不会自动装备、不会自动投掷。
   瞄准方式：新增「敌人准心」模式：无视 FOV 圈，在屏幕内所有非队友中选
        离准心最近的一个；穿墙过滤、射程、电击枪仅通缉限制仍然生效。
        默认「圈内」模式保持原来的 FOV+准心最近逻辑。
   无限体力：并入主脚本，只保留「无限体力: 开/关」一个开关；模块、
        类、状态表都在后台静默探测，不显示探测面板。
   无后坐力：并入主脚本，只保留「无后坐力: 开/关」一个开关；后台把
        Tool 的 Recoil 属性锁定为 0，属性变化会自动压回，不显示探测面板。
   ============================================================ ]]

local VERSION = "merged+esp5"
local rawprint = print
local print = function(...) end

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local RS = game:GetService("ReplicatedStorage")
local WS = workspace
local LP = Players.LocalPlayer

local G = _G
if type(getgenv) == "function" then
  local ok, v = pcall(getgenv)
  if ok and type(v) == "table" then G = v end
end
local function stopPrevious(fn)
  if type(fn) ~= "function" then return end
  local saved = {}
  local function mute(env)
    if type(env) ~= "table" then return end
    local ok, p = pcall(function() return env.print end)
    if not ok or type(p) ~= "function" then return end
    pcall(function() env.print = function(...) end end)
    saved[#saved + 1] = { env = env, p = p }
  end
  pcall(function() mute(getfenv(fn)) end)
  pcall(function() mute(G) end)
  pcall(fn)
  for _, item in ipairs(saved) do
    pcall(function() item.env.print = item.p end)
  end
end

stopPrevious(G.EH_TRACK_STOP)
stopPrevious(G.EH_STOPSTICK_REDIRECT_STOP)
stopPrevious(G.EH_AUTOSTICK_STOP)
stopPrevious(G.EH_STAMINA_STOP)
stopPrevious(G.EH_NORECOIL_STOP)

local unpackFn = nil
if type(unpack) == "function" then
  unpackFn = unpack
elseif type(table) == "table" and type(table.unpack) == "function" then
  unpackFn = table.unpack
end

--==============================================================
-- 找到当前版本的开火远程；找不到时用 1Xo 目录里的远程做特征匹配
--==============================================================
local KNOWN_SHOOT = nil
local TASER_REMOTE = nil
local STICK_REMOTE = nil
local ZONE = {}
do
  local folder = nil
  pcall(function() folder = RS:FindFirstChild("1Xo") end)
  if folder then
    pcall(function()
      KNOWN_SHOOT = folder:FindFirstChild("b6bee67a-c3fd-4732-a770-d2ebc18ef45a")
    end)
    pcall(function()
      TASER_REMOTE = folder:FindFirstChild("db4ea46a-0125-4cc7-b1c9-fbf85793afe7")
    end)
    pcall(function()
      STICK_REMOTE = folder:FindFirstChild("e3f449e5-b567-4993-bab0-dda5e219f6b3")
    end)
    local desc = {}
    pcall(function() desc = folder:GetDescendants() end)
    for _, d in ipairs(desc) do
      local ok, cls = pcall(function() return d.ClassName end)
      if ok and (cls == "RemoteEvent" or cls == "RemoteFunction" or cls == "UnreliableRemoteEvent") then
        ZONE[d] = true
      end
    end
  end
end

--==============================================================
-- 配置
--==============================================================
local FOV_PRESETS = { 80, 120, 160, 200, 240, 280, 320, 400, 500, 650, 800 }
local FOV_INDEX = 7

local CFG = {
  active = false,
  fov = FOV_PRESETS[FOV_INDEX],
  part = "body",      -- 固定身，面板隐藏
  predict = true,     -- 固定开，面板隐藏
  team = true,
  wall = true,
  origin = "head",    -- 固定头部，面板隐藏
  espPlayers = false, -- 玩家ESP：非队友
  espTeam = false,    -- 队伍ESP：同队
  espWanted = false,  -- 通缉ESP：IsWanted == true（优先画，橙色）
  taserWantedOnly = true, -- 电击枪只瞄准通缉玩家
  stick = false,      -- 破胎器手动投掷落点重定向
  aimMode = "fov",    -- fov: 原FOV逻辑；enemy: 屏幕内非队友里离准心最近
  stamina = false,    -- 无限体力：只保留一个开关，探测在后台静默进行
  noRecoil = false,   -- 无后坐力：只保留一个开关，Tool.Recoil 后台锁定为 0
}

-- 钩子只读这些数，不碰 Instance
local AIM = {
  valid = false,
  dir = Vector3.new(0, 0, -1),
  x = 0, y = 0, z = -1,
  tx = 0, ty = 0, tz = 0,
  targetName = "",
  note = "",
  distance = 0,
  originLabel = "",
  partLabel = "",
}
local DBG = { gun = 0, taser = 0, stick = 0, unknown = 0 }
-- 给 namecall 钩子读取的破胎器落点（纯数字，不碰 Instance）
local STICK = { valid = false, x = 0, y = 0, z = 0, name = "" }

--==============================================================
-- UI / 循环状态
--==============================================================
local gui, panel, circleGui, circle, miniBtn, espGui
local toggleBtn, fovBtn, teamBtn, wallBtn, espPlayersBtn, espTeamBtn, espWantedBtn, taserWantedBtn, stickBtn, aimModeBtn, staminaBtn, noRecoilBtn, statusLabel
local introGui = nil
local introToken = 0
local staminaKick = false
local espCache = {}
local teamCache = {}
local hookInstalled = false
local oldNamecall = nil
local renderConn = nil
local staminaCharConn = nil
local lastAimTime = 0
local lastStatusTime = 0
local lastErrorPrint = 0
local lastEspTime = 0
local lastStickTime = 0
local errText = ""
local errUntil = 0
local taserStackDone = false

local function shortStr(s, n)
  s = tostring(s)
  s = s:gsub("[\r\n\t]", " ")
  if #s > n then s = s:sub(1, n - 1) .. "…" end
  return s
end

local function setError(s)
  errText = tostring(s)
  errUntil = os.clock() + 4
end

--==============================================================
-- 参数识别
--   pattern 1: (number, Vector3方向, bool, number)
--   pattern 2: (number, number, number, number, bool, number)
--==============================================================
local function vecMagnitude(v)
  local x, y, z = v.X, v.Y, v.Z
  return math.sqrt(x * x + y * y + z * z)
end

local function vecXYZ(v)
  return v.X, v.Y, v.Z
end

local function argTypeList(n, ...)
  local parts = {}
  for i = 1, n do
    local v = select(i, ...)
    local t = type(v)
    if t == "userdata" then
      local ok, ty = pcall(typeof, v)
      if ok and type(ty) == "string" then t = ty end
    end
    parts[i] = t
  end
  return table.concat(parts, ",")
end

local function classifyShot(n, ...)
  local a1, a2, a3, a4, a5, a6 = ...
  if n == 4 then
    if type(a1) == "number" and type(a3) == "boolean" and type(a4) == "number" then
      local ok, m = pcall(vecMagnitude, a2)
      if ok and type(m) == "number" and m > 0.9 and m < 1.1 then
        return 1, a1, a2, a3, a4, a5, a6
      end
    end
  elseif n == 6 then
    if type(a1) == "number" and type(a2) == "number" and type(a3) == "number"
      and type(a4) == "number" and type(a5) == "boolean" and type(a6) == "number" then
      local m = math.sqrt(a2 * a2 + a3 * a3 + a4 * a4)
      if m > 0.9 and m < 1.1 then
        return 2, a1, a2, a3, a4, a5, a6
      end
    end
  end
  return 0
end

--==============================================================
-- 钩子
--==============================================================
local function installHook()
  if hookInstalled then return true end
  if type(hookmetamethod) ~= "function" then
    return false, "缺少 hookmetamethod"
  end
  if type(getnamecallmethod) ~= "function" then
    return false, "缺少 getnamecallmethod"
  end

  local ok, err = pcall(function()
    local old
    old = hookmetamethod(game, "__namecall", function(self, ...)
      if self == KNOWN_SHOOT then
        local okm, method = pcall(getnamecallmethod)
        if okm and method == "FireServer" then
          local n = select("#", ...)
          local pat, a1, a2, a3, a4, a5, a6 = classifyShot(n, ...)
          if AIM.valid then
            if pat == 1 then
              DBG.gun = DBG.gun + 1
              return old(self, a1, AIM.dir, a3, a4)
            elseif pat == 2 then
              DBG.gun = DBG.gun + 1
              return old(self, a1, AIM.x, AIM.y, AIM.z, a5, a6)
            else
              DBG.unknown = DBG.unknown + 1
            end
          end
        end
      elseif self == TASER_REMOTE then
        local okm, method = pcall(getnamecallmethod)
        if okm and method == "FireServer" then
          local n = select("#", ...)
          local a1, a2, a3, a4, a5, a6, a7 = ...
          if not taserStackDone then
            taserStackDone = true
            local okT, tr = pcall(function() return debug.traceback("", 2) end)
            if okT and type(tr) == "string" then
              print("[EH] Taser call stack:\n" .. tr)
            end
          end
          if AIM.valid then
            local nx, ny, nz = nil, nil, nil
            local targs = nil

            -- 布局 A: (工具, 原点 Vector3, 方向 Vector3, ...)
            local okO, ox, oy, oz = pcall(vecXYZ, a2)
            local okD, dm = pcall(vecMagnitude, a3)
            if okO and okD and dm > 0.9 and dm < 1.1 then
              local dx = AIM.tx - ox
              local dy = AIM.ty - oy
              local dz = AIM.tz - oz
              local m = math.sqrt(dx * dx + dy * dy + dz * dz)
              if m > 0.001 then
                nx, ny, nz = dx / m, dy / m, dz / m
                local okN, made = pcall(Vector3.new, nx, ny, nz)
                targs = { ... }
                if okN and made then
                  targs[3] = made
                else
                  targs[3] = AIM.dir
                end
              end
            end

            -- 布局 B: (工具, 原点xyz, 方向xyz)
            if not nx and n == 7 and type(a2) == "number" and type(a3) == "number"
              and type(a4) == "number" and type(a5) == "number"
              and type(a6) == "number" and type(a7) == "number" then
              local dx = AIM.tx - a2
              local dy = AIM.ty - a3
              local dz = AIM.tz - a4
              local m = math.sqrt(dx * dx + dy * dy + dz * dz)
              if m > 0.001 then
                nx, ny, nz = dx / m, dy / m, dz / m
              end
            end

            if nx and ny and nz then
              DBG.taser = DBG.taser + 1
              print(string.format("[EH] Taser -> target=%s dist=%.1f new=(%.3f,%.3f,%.3f)",
                tostring(AIM.targetName), tonumber(AIM.distance) or 0, nx, ny, nz))
              if targs then
                if unpackFn then
                  return old(self, unpackFn(targs, 1, n))
                end
                return old(self, a1, a2, targs[3], a4, a5, a6, a7)
              end
              return old(self, a1, a2, a3, a4, nx, ny, nz)
            end

            DBG.unknown = DBG.unknown + 1
            print("[EH] Taser unknown n=" .. n .. " types=" .. argTypeList(n, ...))
          else
            print("[EH] Taser fired without aim target")
          end
        end
      elseif self == STICK_REMOTE then
        local okm, method = pcall(getnamecallmethod)
        if okm and method == "FireServer" and CFG.stick and STICK.valid then
          local args = { ... }
          local written = false
          if type(args[2]) == "number" and type(args[3]) == "number"
            and type(args[4]) == "number" then
            args[2], args[3], args[4] = STICK.x, STICK.y, STICK.z
            written = true
          elseif type(typeof) == "function" then
            local okT, tv = pcall(typeof, args[2])
            if okT and tv == "Vector3" then
              local okN, made = pcall(Vector3.new, STICK.x, STICK.y, STICK.z)
              if okN and made then
                args[2] = made
                written = true
              end
            end
          end
          if written and unpackFn then
            DBG.stick = DBG.stick + 1
            return old(self, unpackFn(args))
          end
        end
      elseif KNOWN_SHOOT == nil and ZONE[self] and AIM.valid then
        local okm, method = pcall(getnamecallmethod)
        if okm and method == "FireServer" then
          local n = select("#", ...)
          local pat, a1, a2, a3, a4, a5, a6 = classifyShot(n, ...)
          if pat == 1 then
            DBG.gun = DBG.gun + 1
            return old(self, a1, AIM.dir, a3, a4)
          elseif pat == 2 then
            DBG.gun = DBG.gun + 1
            return old(self, a1, AIM.x, AIM.y, AIM.z, a5, a6)
          end
        end
      end
      return old(self, ...)
    end)
    oldNamecall = old
  end)

  if ok then
    hookInstalled = true
    return true
  end
  return false, tostring(err)
end

local function removeHook()
  if hookInstalled and oldNamecall then
    pcall(function() hookmetamethod(game, "__namecall", oldNamecall) end)
  end
  hookInstalled = false
  oldNamecall = nil
end

--==============================================================
-- 枪口 / 起点 / 目标点
--==============================================================
local toolCache = {
  tool = nil,
  speed = 1339,
  maxDist = 800,
  muzzle = nil,
  muzzleName = "",
  lastSearch = -1,
  isTaser = false,
}

local function findMuzzle(tool)
  local desc = {}
  pcall(function() desc = tool:GetDescendants() end)
  local best = nil
  for _, d in ipairs(desc) do
    local okA, isAtt = pcall(function() return d:IsA("Attachment") end)
    if okA and isAtt then
      local nm = string.lower(tostring(d.Name))
      if nm == "muzzlepoint" then
        return d, tostring(d.Name)
      end
      if not best and (string.find(nm, "muzzle", 1, true)
        or string.find(nm, "barrel", 1, true)
        or string.find(nm, "shootpoint", 1, true)
        or string.find(nm, "deploypoint", 1, true)) then
        best = d
      end
    end
  end
  if best then return best, tostring(best.Name) end
  return nil, ""
end

local function refreshToolCache(tool)
  if tool ~= toolCache.tool then
    toolCache.tool = tool
    toolCache.muzzle = nil
    toolCache.muzzleName = ""
    toolCache.lastSearch = -1
    toolCache.isTaser = false
    if tool then
      local attrs = {}
      pcall(function() attrs = tool:GetAttributes() end)
      local sp = tonumber(attrs.BulletVelocity)
      local dd = tonumber(attrs.DeployDistance)
      if sp and sp > 0 then
        toolCache.speed = sp
        local md = tonumber(attrs.MaxDistance)
        toolCache.maxDist = (md and md > 0) and md or 800
      elseif dd and dd > 0 then
        -- 电击枪：DeployDistance 射程，速度按瞬时处理
        toolCache.speed = 1000000000
        toolCache.maxDist = dd
        toolCache.isTaser = true
      else
        toolCache.speed = 1339
        toolCache.maxDist = 800
      end
    else
      toolCache.speed = 1339
      toolCache.maxDist = 800
    end
  end
  if tool and not toolCache.muzzle then
    local now = os.clock()
    if now - toolCache.lastSearch > 0.25 then
      toolCache.lastSearch = now
      local m, nm = findMuzzle(tool)
      toolCache.muzzle = m
      toolCache.muzzleName = nm or ""
    end
  end
end

local function getOrigin(character, tool)
  if toolCache.isTaser and toolCache.muzzle then
    local ok, pos = pcall(function() return toolCache.muzzle.WorldPosition end)
    if ok and pos then return pos, "电击点" end
  end
  local mode = CFG.origin
  if mode == "muzzle" then
    if toolCache.muzzle then
      local ok, pos = pcall(function() return toolCache.muzzle.WorldPosition end)
      if ok and pos then return pos, "枪口" end
    end
  elseif mode == "camera" then
    local cam = WS.CurrentCamera
    if cam then
      local ok, pos = pcall(function() return cam.CFrame.Position end)
      if ok and pos then return pos, "相机" end
    end
  end
  local head = character and character:FindFirstChild("Head")
  if head then
    local ok, pos = pcall(function() return head.Position end)
    if ok and pos then
      return pos, (mode == "muzzle" and "枪口缺失→头" or "头部")
    end
  end
  if tool then
    local handle = tool:FindFirstChild("Handle")
    if handle then
      local ok, isPart = pcall(function() return handle:IsA("BasePart") end)
      if ok and isPart then
        local ok2, pos = pcall(function() return handle.Position end)
        if ok2 and pos then return pos, "Handle" end
      end
    end
  end
  local cam = WS.CurrentCamera
  if cam then
    local ok, pos = pcall(function() return cam.CFrame.Position end)
    if ok and pos then return pos, "相机" end
  end
  return nil, "?"
end

local function getTargetPart(character, mode)
  if mode == "head" then
    local p = character:FindFirstChild("Head")
    if p then return p end
    p = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
    if p then return p end
  else
    local p = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
    if p then return p end
  end
  return character:FindFirstChild("HumanoidRootPart")
end

local function hasWanted(hrp)
  if not hrp then return false end
  local ok, val = pcall(function() return hrp:GetAttribute("IsWanted") end)
  return ok and val == true
end

local function getLeadPoint(origin, basePos, velocity, speed)
  if not CFG.predict or not speed or speed <= 0 then return basePos end
  local lead = basePos
  for _ = 1, 3 do
    local dist = (lead - origin).Magnitude
    local t = dist / speed
    lead = basePos + velocity * t
  end
  return lead
end

--==============================================================
-- 每帧选目标 + 算提前量
--==============================================================
local rayParams = RaycastParams.new()
do
  local ok = pcall(function() rayParams.FilterType = Enum.RaycastFilterType.Exclude end)
  if not ok then
    pcall(function() rayParams.FilterType = Enum.RaycastFilterType.Blacklist end)
  end
  pcall(function() rayParams.RespectCanCollide = true end)
end

local function updateAim()
  AIM.valid = false
  AIM.note = ""
  local character = LP.Character
  if not character then AIM.note = "角色未加载"; return end
  local myHum = character:FindFirstChildOfClass("Humanoid")
  if not myHum or myHum.Health <= 0 then AIM.note = "角色已死亡"; return end
  local cam = WS.CurrentCamera
  if not cam then AIM.note = "无相机"; return end
  local tool = character:FindFirstChildOfClass("Tool")
  if not tool then AIM.note = "未装备工具"; return end

  refreshToolCache(tool)
  local origin, originLabel = getOrigin(character, tool)
  if not origin then AIM.note = "起点缺失"; return end

  local vp = cam.ViewportSize
  local center = Vector2.new(vp.X / 2, vp.Y / 2)
  local speed = toolCache.speed or 1339
  local maxDist = toolCache.maxDist or 800
  local requireTaserWanted = toolCache.isTaser and CFG.taserWantedOnly
  local enemyMode = (CFG.aimMode == "enemy")
  local areaLabel = enemyMode and "屏幕内" or "圈内"

  local cands = {}
  local inFov = 0
  local skippedTeam = 0
  local skippedWanted = 0
  local outOfRange = nil
  local players = Players:GetPlayers()
  local myTeamName = nil
  if CFG.team or enemyMode then
    myTeamName = (LP.Team and LP.Team.Name) or "Citizen"
  end

  for _, plr in ipairs(players) do
    if plr ~= LP then
      local pchar = plr.Character
      if pchar then
        local hum = pchar:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health > 0 then
          local part = getTargetPart(pchar, CFG.part)
          if part then
            local basePos = part.Position
            local dist0 = (basePos - origin).Magnitude
            local sp = cam:WorldToViewportPoint(basePos)
            if sp.Z > 0 then
              local px = Vector2.new(sp.X, sp.Y)
              local d = (px - center).Magnitude
              local inArea = true
              if enemyMode then
                if sp.X < 0 or sp.X > vp.X or sp.Y < 0 or sp.Y > vp.Y then
                  inArea = false
                end
              elseif d > CFG.fov then
                inArea = false
              end
              if inArea then
                inFov = inFov + 1
                local allowed = true
                if requireTaserWanted
                  and not hasWanted(pchar:FindFirstChild("HumanoidRootPart")) then
                  skippedWanted = skippedWanted + 1
                  allowed = false
                end
                if allowed then
                  local sameTeam = false
                  if myTeamName ~= nil then
                    local theirTeamName = (plr.Team and plr.Team.Name) or "Citizen"
                    if myTeamName == theirTeamName then
                      sameTeam = true
                    end
                  end
                  if sameTeam then
                    skippedTeam = skippedTeam + 1
                  elseif dist0 > maxDist then
                    if (not outOfRange) or dist0 < outOfRange then
                      outOfRange = dist0
                    end
                  elseif dist0 > 0.1 then
                    cands[#cands + 1] = {
                      plr = plr, char = pchar, part = part,
                      pos = basePos, fovd = d, dist = dist0,
                    }
                  end
                end
              end
            end
          end
        end
      end
    end
  end

  table.sort(cands, function(a, b)
    if a.fovd ~= b.fovd then return a.fovd < b.fovd end
    return a.dist < b.dist
  end)

  local blockedCount = 0
  local limit = math.min(#cands, 12)
  for i = 1, limit do
    local c = cands[i]
    local okV, vel = pcall(function() return c.part.AssemblyLinearVelocity end)
    if not okV or type(vel) ~= "Vector3" then
      vel = Vector3.new(0, 0, 0)
    end
    local lead = getLeadPoint(origin, c.pos, vel, speed)
    local dvec = lead - origin
    local dist = dvec.Magnitude
    if dist > 0.01 and dist <= maxDist then
      local blocked = false
      if CFG.wall then
        rayParams.FilterDescendantsInstances = { character, c.char }
        local okR, hit = pcall(function() return WS:Raycast(origin, dvec, rayParams) end)
        if okR and hit then blocked = true end
      end
      if blocked then
        blockedCount = blockedCount + 1
      else
        local dir = dvec.Unit
        AIM.dir = dir
        AIM.x = dir.X
        AIM.y = dir.Y
        AIM.z = dir.Z
        AIM.valid = true
        AIM.targetName = tostring(c.plr.Name)
        AIM.tx = lead.X
        AIM.ty = lead.Y
        AIM.tz = lead.Z
        AIM.distance = dist
        AIM.originLabel = originLabel
        AIM.partLabel = (CFG.part == "head") and "头" or "身"
        AIM.note = ""
        return
      end
    end
  end

  if blockedCount > 0 then
    AIM.note = "被遮挡(可关穿墙过滤)"
  elseif outOfRange then
    if toolCache.isTaser then
      AIM.note = string.format("电击枪射程%.0f，目标%.0f", maxDist, outOfRange)
    else
      AIM.note = string.format("超出射程%.0f", outOfRange)
    end
  elseif skippedTeam > 0 then
    AIM.note = enemyMode and "屏幕内无敌人" or "FOV内只有队友"
  elseif skippedWanted > 0 then
    AIM.note = enemyMode and "电击:屏幕内无通缉目标" or "电击:圈内无通缉目标"
  elseif inFov == 0 then
    AIM.note = areaLabel .. "无目标"
  else
    AIM.note = "无可用目标"
  end
end

--==============================================================
-- ESP：玩家 / 队伍
--==============================================================
local function getTeamInfo(plr)
  local now = os.clock()
  local cached = teamCache[plr]
  if cached and now - cached.t < 1 then return cached end
  local teamName = "Citizen"
  local okT, team = pcall(function() return plr.Team end)
  if okT and team then
    local okN, nm = pcall(function() return team.Name end)
    if okN and type(nm) == "string" and nm ~= "" then
      teamName = nm
    end
  end
  local info = { t = now, key = teamName, name = teamName }
  teamCache[plr] = info
  return info
end

local function hideESPFor(plr)
  local e = espCache[plr]
  if e and e.holder then e.holder.Visible = false end
end

local function ensureESPEntry(plr)
  local e = espCache[plr]
  if e then return e end
  e = {}
  local holder = Instance.new("Frame")
  holder.Parent = espGui
  holder.BackgroundTransparency = 1
  holder.BorderSizePixel = 0
  holder.Visible = false
  e.holder = holder
  pcall(function()
    local st = Instance.new("UIStroke")
    st.Thickness = 1.5
    st.Color = Color3.fromRGB(255, 80, 80)
    st.Parent = holder
    e.stroke = st
  end)

  local nameTag = Instance.new("TextLabel")
  nameTag.Parent = holder
  nameTag.BackgroundTransparency = 1
  nameTag.AnchorPoint = Vector2.new(0.5, 1)
  nameTag.Position = UDim2.new(0.5, 0, 0, -2)
  nameTag.Size = UDim2.new(0, 220, 0, 16)
  nameTag.Font = Enum.Font.GothamBold
  nameTag.TextSize = 12
  nameTag.TextColor3 = Color3.fromRGB(255, 255, 255)
  nameTag.TextStrokeTransparency = 0.4
  nameTag.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
  nameTag.Text = ""
  e.nameTag = nameTag

  local infoTag = Instance.new("TextLabel")
  infoTag.Parent = holder
  infoTag.BackgroundTransparency = 1
  infoTag.AnchorPoint = Vector2.new(0.5, 0)
  infoTag.Position = UDim2.new(0.5, 0, 1, 2)
  infoTag.Size = UDim2.new(0, 220, 0, 14)
  infoTag.Font = Enum.Font.Gotham
  infoTag.TextSize = 11
  infoTag.TextColor3 = Color3.fromRGB(235, 235, 235)
  infoTag.TextStrokeTransparency = 0.4
  infoTag.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
  infoTag.Text = ""
  e.infoTag = infoTag

  local hpBg = Instance.new("Frame")
  hpBg.Parent = holder
  hpBg.Position = UDim2.new(0, -6, 0, 0)
  hpBg.Size = UDim2.new(0, 4, 1, 0)
  hpBg.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
  hpBg.BackgroundTransparency = 0.25
  hpBg.BorderSizePixel = 0
  e.hpBg = hpBg

  local hpFill = Instance.new("Frame")
  hpFill.Parent = hpBg
  hpFill.AnchorPoint = Vector2.new(0, 1)
  hpFill.Position = UDim2.new(0, 0, 1, 0)
  hpFill.Size = UDim2.new(1, 0, 1, 0)
  hpFill.BackgroundColor3 = Color3.fromRGB(70, 220, 110)
  hpFill.BorderSizePixel = 0
  e.hpFill = hpFill

  espCache[plr] = e
  return e
end

local function drawESPPlayer(plr, cam, vp, myTeamKey)
  local e = espCache[plr]
  local char = plr.Character
  if not char then
    if e then e.holder.Visible = false end
    return
  end
  local hum = char:FindFirstChildOfClass("Humanoid")
  if not hum or hum.Health <= 0 then
    if e then e.holder.Visible = false end
    return
  end

  local info = getTeamInfo(plr)
  local sameTeam = (myTeamKey ~= nil and info.key == myTeamKey)

  local head = char:FindFirstChild("Head")
  local root = char:FindFirstChild("HumanoidRootPart")
  if not head or not root then
    if e then e.holder.Visible = false end
    return
  end

  local isWanted = hasWanted(root)

  local drawWanted = isWanted and CFG.espWanted
  local drawTeam = sameTeam and CFG.espTeam
  local drawPlayer = (not sameTeam) and CFG.espPlayers
  if not (drawWanted or drawTeam or drawPlayer) then
    if e then e.holder.Visible = false end
    return
  end

  local rootPos = root.Position
  local camPos = cam.CFrame.Position
  local dist = (rootPos - camPos).Magnitude
  local headSize = 1
  pcall(function() headSize = head.Size.Y end)
  local topPos = head.Position + Vector3.new(0, headSize * 0.5 + 0.2, 0)
  local bottomPos = rootPos - Vector3.new(0, 2.8, 0)
  local foot = char:FindFirstChild("LeftFoot") or char:FindFirstChild("RightFoot")
    or char:FindFirstChild("Foot") or char:FindFirstChild("Left Leg")
    or char:FindFirstChild("Right Leg")
  if foot then
    local okF, fy, fsy = pcall(function() return foot.Position.Y, foot.Size.Y end)
    if okF and fy and fsy then
      bottomPos = Vector3.new(rootPos.X, fy - fsy * 0.5, rootPos.Z)
    end
  end

  local top = cam:WorldToViewportPoint(topPos)
  local bottom = cam:WorldToViewportPoint(bottomPos)
  local mid = cam:WorldToViewportPoint(rootPos)
  if top.Z <= 0 or bottom.Z <= 0 or mid.Z <= 0 then
    if e then e.holder.Visible = false end
    return
  end

  -- 原逻辑：屏幕像素高度 < 6 就直接隐藏，远距离大约 300m 时会触发。
  -- 现在不再按像素高度隐藏：小于阈值时钳制到最小框，仍继续绘制。
  local rawH = math.abs(bottom.Y - top.Y)
  local h = math.max(4, rawH)
  local w = math.max(3, h * 0.52)
  local x = mid.X - w * 0.5
  local y
  if rawH < 4 then
    y = mid.Y - h * 0.5
  else
    y = math.min(top.Y, bottom.Y)
  end
  if x + w < 0 or x > vp.X or y + h < 0 or y > vp.Y then
    if e then e.holder.Visible = false end
    return
  end

  if not e then e = ensureESPEntry(plr) end
  e.holder.Position = UDim2.new(0, x, 0, y)
  e.holder.Size = UDim2.new(0, w, 0, h)
  e.holder.Visible = true

  local color, infoColor, tagPrefix
  if drawWanted then
    color = Color3.fromRGB(255, 190, 40)
    infoColor = Color3.fromRGB(255, 225, 130)
    tagPrefix = "通缉 | "
  elseif sameTeam then
    color = Color3.fromRGB(70, 220, 120)
    infoColor = Color3.fromRGB(150, 255, 180)
    tagPrefix = ""
  else
    color = Color3.fromRGB(255, 80, 80)
    infoColor = Color3.fromRGB(255, 210, 210)
    tagPrefix = ""
  end
  if e.stroke then e.stroke.Color = color end
  e.nameTag.TextColor3 = color
  local disp = plr.DisplayName
  if type(disp) ~= "string" or disp == "" then disp = plr.Name end
  e.nameTag.Text = disp
  e.infoTag.Text = string.format("%s%s | %dm", tagPrefix, tostring(info.name or "Citizen"), math.floor(dist))
  e.infoTag.TextColor3 = infoColor

  local ratio = 1
  local maxHealth = tonumber(hum.MaxHealth)
  if maxHealth and maxHealth > 0 then ratio = hum.Health / maxHealth end
  if ratio < 0 then ratio = 0 elseif ratio > 1 then ratio = 1 end
  e.hpFill.Size = UDim2.new(1, 0, ratio, 0)
  if ratio > 0.5 then
    e.hpFill.BackgroundColor3 = Color3.fromRGB(70, 220, 110)
  elseif ratio > 0.25 then
    e.hpFill.BackgroundColor3 = Color3.fromRGB(240, 200, 60)
  else
    e.hpFill.BackgroundColor3 = Color3.fromRGB(240, 70, 70)
  end
end

local function updateESP()
  if not espGui then return end
  local cam = WS.CurrentCamera
  if not cam then return end
  local vp = cam.ViewportSize
  local players = Players:GetPlayers()
  local current = {}
  for _, plr in ipairs(players) do current[plr] = true end
  local myTeamKey = getTeamInfo(LP).key
  for _, plr in ipairs(players) do
    if plr ~= LP then
      local ok = pcall(drawESPPlayer, plr, cam, vp, myTeamKey)
      if not ok then hideESPFor(plr) end
    end
  end
  for plr, e in pairs(espCache) do
    if not current[plr] then
      if e.holder then pcall(function() e.holder:Destroy() end) end
      espCache[plr] = nil
    end
  end
  for plr in pairs(teamCache) do
    if not current[plr] then teamCache[plr] = nil end
  end
end

--==============================================================
-- 破胎器：手动投掷时的落点
--==============================================================
local function updateStick()
  if not CFG.stick then
    STICK.valid = false
    STICK.name = ""
    return
  end

  local myChar = LP.Character
  local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
  local myPos = myRoot and myRoot.Position
  if not myPos then
    local cam = WS.CurrentCamera
    if cam then myPos = cam.CFrame.Position end
  end
  if not myPos then
    STICK.valid = false
    STICK.name = ""
    return
  end

  local leadTime = 0.35
  local maxDrop = 30
  local best, bestScore = nil, nil
  local players = Players:GetPlayers()

  for _, plr in ipairs(players) do
    if plr ~= LP then
      local char = plr.Character
      local hum = char and char:FindFirstChildOfClass("Humanoid")
      local hrp = char and char:FindFirstChild("HumanoidRootPart")
      if char and hum and hrp and hum.Health > 0 and hasWanted(hrp) then
        local seat = hum.SeatPart
        if seat and seat:IsA("BasePart") then
          local model = nil
          pcall(function() model = seat:FindFirstAncestorOfClass("Model") end)
          local driver = false
          if seat:IsA("VehicleSeat") then
            driver = true
          else
            local sname = string.lower(tostring(seat.Name))
            driver = string.find(sname, "drive", 1, true) ~= nil
              or string.find(sname, "driver", 1, true) ~= nil
              or string.find(sname, "fahrer", 1, true) ~= nil
          end
          local vel = Vector3.new(0, 0, 0)
          local okV, v = pcall(function() return seat.AssemblyLinearVelocity end)
          if okV and type(typeof) == "function" and typeof(v) == "Vector3" then
            vel = v
          end
          local flat = Vector3.new(vel.X, 0, vel.Z)
          local speed = flat.Magnitude
          local leadPos = seat.Position
          if speed > 2 then
            leadPos = seat.Position + flat * leadTime
          end
          local filters = { char, seat }
          if myChar then filters[#filters + 1] = myChar end
          if model then filters[#filters + 1] = model end
          local params = RaycastParams.new()
          params.FilterType = Enum.RaycastFilterType.Exclude
          params.FilterDescendantsInstances = filters
          local origin = Vector3.new(leadPos.X, seat.Position.Y + 6, leadPos.Z)
          local down = Vector3.new(0, -(maxDrop + 6), 0)
          local okR, hit = pcall(function() return WS:Raycast(origin, down, params) end)
          if okR and hit then
            local drop = origin.Y - hit.Position.Y
            if drop <= maxDrop then
              local score = (seat.Position - myPos).Magnitude
                + (driver and 0 or 100000)
              if not bestScore or score < bestScore then
                bestScore = score
                best = {
                  x = hit.Position.X, y = hit.Position.Y, z = hit.Position.Z,
                  name = tostring(plr.Name),
                }
              end
            end
          end
        end
      end
    end
  end

  if best then
    STICK.valid = true
    STICK.x, STICK.y, STICK.z = best.x, best.y, best.z
    STICK.name = best.name
  else
    STICK.valid = false
    STICK.x, STICK.y, STICK.z = 0, 0, 0
    STICK.name = ""
  end
end

--==============================================================
-- UI 文本
--==============================================================
local function refreshButtonLabels()
  if toggleBtn then
    toggleBtn.Text = CFG.active and "追踪: 开" or "追踪: 关"
    toggleBtn.BackgroundColor3 = CFG.active and Color3.fromRGB(34, 132, 78)
      or Color3.fromRGB(112, 48, 48)
  end
  if fovBtn then fovBtn.Text = "FOV: " .. tostring(CFG.fov) end
  if teamBtn then teamBtn.Text = "队友: " .. (CFG.team and "过滤" or "不过滤") end
  if wallBtn then wallBtn.Text = "穿墙: " .. (CFG.wall and "过滤" or "不过滤") end
  if espPlayersBtn then espPlayersBtn.Text = "玩家ESP: " .. (CFG.espPlayers and "开" or "关") end
  if espTeamBtn then espTeamBtn.Text = "队伍ESP: " .. (CFG.espTeam and "开" or "关") end
  if espWantedBtn then espWantedBtn.Text = "通缉ESP: " .. (CFG.espWanted and "开" or "关") end
  if taserWantedBtn then
    taserWantedBtn.Text = "电击枪: " .. (CFG.taserWantedOnly and "仅通缉" or "全部")
  end
  if stickBtn then
    stickBtn.Text = "破胎器: " .. (CFG.stick and "开" or "关")
  end
  if aimModeBtn then
    aimModeBtn.Text = "瞄准: " .. (CFG.aimMode == "enemy" and "敌人准心" or "圈内")
  end
  if staminaBtn then
    staminaBtn.Text = "无限体力: " .. (CFG.stamina and "开" or "关")
  end
  if noRecoilBtn then
    noRecoilBtn.Text = "无后坐力: " .. (CFG.noRecoil and "开" or "关")
  end
end

local function updateStatus()
  if not statusLabel then return end
  local now = os.clock()
  if now < errUntil then
    statusLabel.Text = shortStr(errText, 120)
    return
  end
  local counters = "枪改" .. DBG.gun .. " 电改" .. DBG.taser
    .. (DBG.unknown > 0 and (" 未识" .. DBG.unknown) or "")
  if not KNOWN_SHOOT then counters = counters .. " 枪远程无" end
  if not TASER_REMOTE then counters = counters .. " 电远程无" end
  if CFG.active then
    if AIM.valid then
      statusLabel.Text = string.format("目标: %s  %dm\n%s",
        AIM.targetName, math.floor(AIM.distance), counters)
    else
      local note = AIM.note ~= "" and AIM.note or "搜索中"
      statusLabel.Text = "无目标: " .. note .. "\n" .. counters
    end
  else
    statusLabel.Text = "追踪已关闭\n" .. counters
  end
end

local function setStick(on)
  if on then
    if not STICK_REMOTE then
      setError("破胎器远程未找到")
      updateStatus()
      return
    end
    if not hookInstalled then
      local ok, err = installHook()
      if not ok then
        setError("钩子安装失败: " .. tostring(err))
        updateStatus()
        return
      end
    end
    CFG.stick = true
    pcall(updateStick)
  else
    CFG.stick = false
    STICK.valid = false
    STICK.name = ""
    if not CFG.active then removeHook() end
  end
  refreshButtonLabels()
  updateStatus()
end

local function setActive(on)
  if on then
    if not hookInstalled then
      local ok, err = installHook()
      if not ok then
        setError("钩子安装失败: " .. tostring(err))
        updateStatus()
        return
      end
    end
    CFG.active = true
    AIM.valid = false
    pcall(updateAim)
    if circle then circle.Visible = CFG.aimMode ~= "enemy" end
    refreshButtonLabels()
    updateStatus()
  else
    CFG.active = false
    AIM.valid = false
    if not CFG.stick then removeHook() end
    if circle then circle.Visible = false end
    refreshButtonLabels()
    updateStatus()
  end
end

--==============================================================
-- 无限体力（只在面板保留一个开关；模块探测/状态扫描全部静默）
--==============================================================
local STAM = {
  stopped = false,
  token = 0,
  scanning = false,
  lastScan = 0,
  module = nil,
  mod = nil,
  class = nil,
  state = {},
  patches = {},
  patchActive = false,
  patchTryAt = 0,
}

local function staminaValidState(t)
  if type(t) ~= "table" then return false end
  local stamina = rawget(t, "stamina")
  local boost = rawget(t, "hasStaminaBoost")
  if type(stamina) ~= "number" or stamina < 0 or stamina > 1.0001 then return false end
  if boost == nil then return false end
  local count = 0
  for _ in pairs(t) do
    count = count + 1
    if count > 8 then return false end
  end
  return true
end

local function findStaminaModule()
  local ps = LP:FindFirstChild("PlayerScripts")
  if ps then
    local node = ps
    for _, name in ipairs({ "Code", "controllers", "character" }) do
      if not node then break end
      node = node:FindFirstChild(name)
    end
    if node then
      local m = node:FindFirstChild("characterStaminaController")
      if m and m:IsA("ModuleScript") then return m end
    end
    for _, d in ipairs(ps:GetDescendants()) do
      if d:IsA("ModuleScript") and string.lower(d.Name) == "characterstaminacontroller" then
        return d
      end
    end
  end
  for _, d in ipairs(LP:GetDescendants()) do
    if d:IsA("ModuleScript") and string.lower(d.Name) == "characterstaminacontroller" then
      return d
    end
  end
  return nil
end

local function staminaIsClass(t)
  return type(t) == "table" and type(rawget(t, "useStamina")) == "function"
end

local function staminaClassFromModule(mod)
  if type(mod) ~= "table" then return nil end
  local direct = rawget(mod, "CharacterStaminaController")
  if staminaIsClass(direct) then return direct end
  if staminaIsClass(mod) then return mod end
  for _, v in pairs(mod) do
    if staminaIsClass(v) then return v end
  end
  return nil
end

local function staminaTryRequire(inst)
  if type(require) ~= "function" then return nil end
  local done, ok, mod = false, false, nil
  if type(task) == "table" and type(task.spawn) == "function" then
    pcall(function()
      task.spawn(function()
        ok, mod = pcall(require, inst)
        done = true
      end)
    end)
    local t0 = os.clock()
    while not done and os.clock() - t0 < 5 do
      task.wait(0.05)
    end
    if not done then return nil end
  else
    ok, mod = pcall(require, inst)
    done = true
  end
  if ok then return mod end
  return nil
end

local function restoreStaminaPatches()
  for i = #STAM.patches, 1, -1 do
    local p = STAM.patches[i]
    if p.kind == "rawset" then
      pcall(rawset, p.class, p.name, p.old)
    elseif type(restorefunction) == "function" then
      pcall(restorefunction, p.old)
    end
  end
  STAM.patches = {}
  STAM.patchActive = false
  STAM.patchTryAt = 0
end

local function ensureStaminaPatch()
  if not CFG.stamina or STAM.patchActive or not STAM.class then return end
  local now = os.clock()
  if STAM.patchTryAt and now - STAM.patchTryAt < 2 then return end
  STAM.patchTryAt = now
  STAM.patchActive = true
  STAM.patches = {}

  local function install(name, replacement)
    local cls = STAM.class
    local orig = rawget(cls, name)
    if type(orig) ~= "function" then return end
    local ok = pcall(rawset, cls, name, replacement)
    if ok then
      STAM.patches[#STAM.patches + 1] = {
        kind = "rawset", class = cls, name = name, old = orig,
      }
      return
    end
    if type(hookfunction) == "function" then
      local okH, oldFn = pcall(hookfunction, orig, replacement)
      if okH and type(oldFn) == "function" then
        STAM.patches[#STAM.patches + 1] = {
          kind = "hook", old = oldFn, name = name,
        }
      end
    end
  end

  install("useStamina", function(self, ...) return true end)
  install("getStamina", function(self, ...) return 1 end)
  if #STAM.patches == 0 then
    STAM.patchActive = false
  end
end

local function scanStamina()
  if STAM.stopped or STAM.scanning then return end
  STAM.scanning = true
  STAM.token = STAM.token + 1
  local token = STAM.token

  local function worker()
    local inst = findStaminaModule()
    STAM.module = inst
    local states, classCand, classScore = {}, nil, -1

    if type(getgc) == "function" then
      local okGc, heap = pcall(getgc, true)
      if okGc and type(heap) == "table" then
        local seen = {}
        for i, obj in ipairs(heap) do
          if STAM.token ~= token then return end
          if i % 2500 == 0 then pcall(task.wait) end
          if type(obj) == "table" and not seen[obj] then
            seen[obj] = true
            if staminaValidState(obj) and #states < 32 then
              states[#states + 1] = obj
            end
            if staminaIsClass(obj) then
              local score = 0
              if type(rawget(obj, "getStamina")) == "function" then score = score + 1 end
              if type(rawget(obj, "giveStamina")) == "function" then score = score + 1 end
              if score > classScore then
                classCand = obj
                classScore = score
              end
            end
          end
        end
      end
    end

    if STAM.token ~= token then return end
    STAM.state = states
    if not STAM.class and classCand then
      STAM.class = classCand
    end

    if not STAM.class and inst then
      local mod = STAM.mod
      if mod == nil then
        mod = staminaTryRequire(inst)
        STAM.mod = mod
      end
      if type(mod) == "table" then
        local cls = staminaClassFromModule(mod)
        if cls then STAM.class = cls end
      end
    end

    if STAM.token ~= token then return end
    STAM.scanning = false
    STAM.lastScan = os.clock()
    if CFG.stamina then ensureStaminaPatch() end
  end

  if type(task) == "table" and type(task.spawn) == "function" then
    task.spawn(function()
      local ok, err
      if type(xpcall) == "function" and type(debug) == "table" and type(debug.traceback) == "function" then
        ok, err = xpcall(worker, debug.traceback)
      else
        ok, err = pcall(worker)
      end
      if not ok then
        STAM.scanning = false
        STAM.lastScan = os.clock()
      end
    end)
  else
    local ok = pcall(worker)
    if not ok then
      STAM.scanning = false
      STAM.lastScan = os.clock()
    end
  end
end

local function onStaminaTick()
  if not CFG.stamina then return end

  for i = 1, #STAM.state do
    local t = STAM.state[i]
    if staminaValidState(t) then
      local v = rawget(t, "stamina")
      if type(v) == "number" and v < 1 then
        pcall(rawset, t, "stamina", 1)
      end
    end
  end

  if not STAM.class and not STAM.scanning
    and (STAM.lastScan == 0 or os.clock() - STAM.lastScan > 5) then
    scanStamina()
  end
  if STAM.class then
    ensureStaminaPatch()
  end
end

local function onStaminaCharacterAdded()
  if STAM.stopped then return end
  STAM.state = {}
  if type(task) == "table" and type(task.delay) == "function" then
    task.delay(1.5, function()
      if not STAM.stopped then scanStamina() end
    end)
  else
    scanStamina()
  end
end

local function setStamina(on)
  CFG.stamina = on
  if on then
    ensureStaminaPatch()
    if not STAM.class then scanStamina() end
  else
    restoreStaminaPatches()
  end
  refreshButtonLabels()
end

--==============================================================
-- 无后坐力（只在面板保留一个开关；所有探测/属性监听都在后台）
--==============================================================
local NR = { tracked = {}, lastScan = 0 }

local function isRecoilAttrName(name)
  return type(name) == "string"
    and string.find(string.lower(name), "recoil", 1, true) ~= nil
end

local function collectNoRecoilTools()
  local list, seen = {}, {}
  local char = LP.Character
  local function add(tool)
    if tool and tool:IsA("Tool") and not seen[tool] then
      seen[tool] = true
      list[#list + 1] = tool
    end
  end
  if char then
    for _, c in ipairs(char:GetChildren()) do add(c) end
  end
  local bp = LP:FindFirstChild("Backpack")
  if bp then
    for _, c in ipairs(bp:GetChildren()) do add(c) end
  end
  return list
end

local function hookNoRecoilTool(tool)
  if not CFG.noRecoil or not tool or not tool:IsA("Tool") then return end
  local okA, attrs = pcall(function() return tool:GetAttributes() end)
  if not okA or type(attrs) ~= "table" then return end

  local rec = NR.tracked[tool]
  if not rec then
    rec = {}
    NR.tracked[tool] = rec
  end

  for name, value in pairs(attrs) do
    if isRecoilAttrName(name) and type(value) == "number" then
      local entry = rec[name]
      if not entry then
        entry = { orig = value, conn = nil }
        rec[name] = entry
        local okS, sig = pcall(function() return tool:GetAttributeChangedSignal(name) end)
        if okS and sig then
          local okC, conn = pcall(function()
            return sig:Connect(function()
              if not CFG.noRecoil then return end
              local v = tool:GetAttribute(name)
              if type(v) == "number" and v ~= 0 then
                entry.orig = v
                pcall(function() tool:SetAttribute(name, 0) end)
              end
            end)
          end)
          if okC then entry.conn = conn end
        end
      elseif value ~= 0 then
        entry.orig = value
      end
      if value ~= 0 then
        pcall(function() tool:SetAttribute(name, 0) end)
      end
    end
  end
end

local function restoreNoRecoil()
  for tool, rec in pairs(NR.tracked) do
    for name, entry in pairs(rec) do
      if entry.conn then
        pcall(function() entry.conn:Disconnect() end)
        entry.conn = nil
      end
      if tool.Parent ~= nil then
        local ok, current = pcall(function() return tool:GetAttribute(name) end)
        if ok and current ~= nil then
          pcall(function() tool:SetAttribute(name, entry.orig) end)
        end
      end
    end
  end
  NR.tracked = {}
end

local function scanNoRecoil()
  if not CFG.noRecoil then return end
  for _, tool in ipairs(collectNoRecoilTools()) do
    hookNoRecoilTool(tool)
  end
  NR.lastScan = os.clock()
end

local function onNoRecoilTick()
  if not CFG.noRecoil then return end
  local now = os.clock()
  if now - (NR.lastScan or 0) >= 0.1 then
    scanNoRecoil()
  end
end

local function setNoRecoil(on)
  CFG.noRecoil = on
  if on then
    scanNoRecoil()
  else
    restoreNoRecoil()
  end
  refreshButtonLabels()
end

local function stop()
  introToken = introToken + 1
  if introGui then
    pcall(function() introGui:Destroy() end)
    introGui = nil
  end
  CFG.active = false
  CFG.stick = false
  CFG.stamina = false
  CFG.noRecoil = false
  AIM.valid = false
  STICK.valid = false
  STICK.name = ""
  if renderConn then
    pcall(function() renderConn:Disconnect() end)
    renderConn = nil
  end
  STAM.stopped = true
  STAM.token = STAM.token + 1
  STAM.scanning = false
  if staminaCharConn then
    pcall(function() staminaCharConn:Disconnect() end)
    staminaCharConn = nil
  end
  restoreStaminaPatches()
  restoreNoRecoil()
  removeHook()
  if gui then pcall(function() gui:Destroy() end) end
  if circleGui then pcall(function() circleGui:Destroy() end) end
  if espGui then pcall(function() espGui:Destroy() end) end
  gui = nil
  circleGui = nil
  espGui = nil
  espCache = {}
  teamCache = {}
  if G.EH_TRACK_STOP == stop then G.EH_TRACK_STOP = nil end
  print("[EH Track] 已关闭")
end

--==============================================================
-- 界面
--==============================================================
local function buildUI()
  local hosts = {}
  local okH, h = pcall(gethui)
  if okH and h then hosts[#hosts + 1] = h end
  local okP, pg = pcall(function() return LP:FindFirstChild("PlayerGui") end)
  if okP and pg then hosts[#hosts + 1] = pg end
  local okC, cg = pcall(function() return game:GetService("CoreGui") end)
  if okC and cg then hosts[#hosts + 1] = cg end

  gui = Instance.new("ScreenGui")
  gui.Name = "EH_BulletTrack"
  gui.ResetOnSpawn = false
  gui.DisplayOrder = 999
  gui.Enabled = false
  local guiParented = false
  for _, host in ipairs(hosts) do
    if pcall(function() gui.Parent = host end) then
      guiParented = true
      break
    end
  end
  if not guiParented then print("[EH Track] UI 挂载失败") end

  circleGui = Instance.new("ScreenGui")
  circleGui.Name = "EH_FovRing"
  circleGui.ResetOnSpawn = false
  circleGui.IgnoreGuiInset = true
  circleGui.DisplayOrder = 998
  circleGui.Enabled = false
  local circleParented = false
  for _, host in ipairs(hosts) do
    if pcall(function() circleGui.Parent = host end) then
      circleParented = true
      break
    end
  end
  if not circleParented then print("[EH Track] FOV 圈挂载失败") end

  espGui = Instance.new("ScreenGui")
  espGui.Name = "EH_ESP"
  espGui.ResetOnSpawn = false
  espGui.IgnoreGuiInset = true
  espGui.DisplayOrder = 997
  espGui.Enabled = false
  local espParented = false
  for _, host in ipairs(hosts) do
    if pcall(function() espGui.Parent = host end) then
      espParented = true
      break
    end
  end
  if not espParented then print("[EH Track] ESP 挂载失败") end

  panel = Instance.new("Frame")
  panel.Name = "Panel"
  panel.Parent = gui
  panel.Size = UDim2.new(0, 214, 0, 274)
  panel.Position = UDim2.new(0, 12, 0, 80)
  panel.BackgroundColor3 = Color3.fromRGB(18, 22, 30)
  panel.BackgroundTransparency = 0.1
  panel.BorderSizePixel = 0
  pcall(function()
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 8)
    c.Parent = panel
  end)
  pcall(function()
    local s = Instance.new("UIStroke")
    s.Color = Color3.fromRGB(90, 120, 160)
    s.Transparency = 0.5
    s.Thickness = 1
    s.Parent = panel
  end)

  local title = Instance.new("TextLabel")
  title.Parent = panel
  title.BackgroundTransparency = 1
  title.Position = UDim2.new(0, 10, 0, 6)
  title.Size = UDim2.new(1, -86, 0, 18)
  title.Font = Enum.Font.GothamBold
  title.TextSize = 12
  title.TextColor3 = Color3.fromRGB(235, 240, 250)
  title.TextXAlignment = Enum.TextXAlignment.Left
  title.Text = "EH 功能"

  local function makeButton(x, y, w, h, text, textSize)
    local b = Instance.new("TextButton")
    b.Parent = panel
    b.Position = UDim2.new(0, x, 0, y)
    b.Size = UDim2.new(0, w, 0, h)
    b.BackgroundColor3 = Color3.fromRGB(40, 66, 98)
    b.BorderSizePixel = 0
    b.TextColor3 = Color3.fromRGB(255, 255, 255)
    b.Font = Enum.Font.GothamBold
    b.TextSize = textSize or 11
    b.Text = text
    b.TextWrapped = true
    pcall(function()
      local c = Instance.new("UICorner")
      c.CornerRadius = UDim.new(0, 6)
      c.Parent = b
    end)
    return b
  end

  toggleBtn = makeButton(10, 28, 194, 32, "追踪: 关", 14)
  toggleBtn.MouseButton1Click:Connect(function()
    local ok, err = pcall(function() setActive(not CFG.active) end)
    if not ok then setError(tostring(err)); updateStatus() end
  end)

  fovBtn = makeButton(10, 64, 94, 26, "FOV: 320")
  teamBtn = makeButton(110, 64, 94, 26, "队友: 过滤")
  wallBtn = makeButton(10, 92, 94, 26, "穿墙: 过滤")
  espPlayersBtn = makeButton(110, 92, 94, 26, "玩家ESP: 关")
  espTeamBtn = makeButton(10, 120, 94, 26, "队伍ESP: 关")
  espWantedBtn = makeButton(110, 120, 94, 26, "通缉ESP: 关")
  taserWantedBtn = makeButton(10, 148, 94, 26, "电击枪: 仅通缉", 11)
  stickBtn = makeButton(110, 148, 94, 26, "破胎器: 关", 11)
  aimModeBtn = makeButton(10, 176, 94, 26, "瞄准: 圈内", 10)
  staminaBtn = makeButton(110, 176, 94, 26, "无限体力: 关", 10)
  noRecoilBtn = makeButton(10, 204, 194, 26, "无后坐力: 关", 11)

  local function afterChange()
    pcall(refreshButtonLabels)
    if CFG.active then pcall(updateAim) end
    updateStatus()
  end

  fovBtn.MouseButton1Click:Connect(function()
    FOV_INDEX = FOV_INDEX % #FOV_PRESETS + 1
    CFG.fov = FOV_PRESETS[FOV_INDEX]
    afterChange()
  end)
  teamBtn.MouseButton1Click:Connect(function()
    CFG.team = not CFG.team
    afterChange()
  end)
  wallBtn.MouseButton1Click:Connect(function()
    CFG.wall = not CFG.wall
    afterChange()
  end)
  espPlayersBtn.MouseButton1Click:Connect(function()
    CFG.espPlayers = not CFG.espPlayers
    afterChange()
  end)
  espTeamBtn.MouseButton1Click:Connect(function()
    CFG.espTeam = not CFG.espTeam
    afterChange()
  end)
  espWantedBtn.MouseButton1Click:Connect(function()
    CFG.espWanted = not CFG.espWanted
    afterChange()
  end)
  taserWantedBtn.MouseButton1Click:Connect(function()
    CFG.taserWantedOnly = not CFG.taserWantedOnly
    afterChange()
  end)
  stickBtn.MouseButton1Click:Connect(function()
    local ok, err = pcall(function() setStick(not CFG.stick) end)
    if not ok then setError(tostring(err)); updateStatus() end
  end)
  aimModeBtn.MouseButton1Click:Connect(function()
    CFG.aimMode = (CFG.aimMode == "enemy") and "fov" or "enemy"
    afterChange()
  end)
  staminaBtn.MouseButton1Click:Connect(function()
    local ok, err = pcall(function() setStamina(not CFG.stamina) end)
    if not ok then setError(tostring(err)); updateStatus() end
  end)
  noRecoilBtn.MouseButton1Click:Connect(function()
    local ok, err = pcall(function() setNoRecoil(not CFG.noRecoil) end)
    if not ok then setError(tostring(err)); updateStatus() end
  end)

  statusLabel = Instance.new("TextLabel")
  statusLabel.Parent = panel
  statusLabel.BackgroundTransparency = 1
  statusLabel.Position = UDim2.new(0, 10, 0, 234)
  statusLabel.Size = UDim2.new(1, -20, 0, 36)
  statusLabel.Font = Enum.Font.Code
  statusLabel.TextSize = 11
  statusLabel.TextColor3 = Color3.fromRGB(170, 220, 190)
  statusLabel.TextXAlignment = Enum.TextXAlignment.Left
  statusLabel.TextYAlignment = Enum.TextYAlignment.Top
  statusLabel.TextWrapped = true
  statusLabel.Text = ""

  local hideBtn = makeButton(148, 4, 28, 22, "收起", 10)
  local closeBtn = makeButton(180, 4, 28, 22, "关闭", 10)
  hideBtn.MouseButton1Click:Connect(function()
    panel.Visible = false
    miniBtn.Visible = true
    miniBtn.Position = UDim2.new(0, 12, 0, 80)
  end)
  closeBtn.MouseButton1Click:Connect(function()
    pcall(stop)
  end)

  miniBtn = Instance.new("TextButton")
  miniBtn.Parent = gui
  miniBtn.Size = UDim2.new(0, 46, 0, 30)
  miniBtn.Position = UDim2.new(0, 12, 0, 80)
  miniBtn.BackgroundColor3 = Color3.fromRGB(40, 66, 98)
  miniBtn.BorderSizePixel = 0
  miniBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
  miniBtn.Font = Enum.Font.GothamBold
  miniBtn.TextSize = 12
  miniBtn.Text = "EH"
  miniBtn.Visible = false
  miniBtn.MouseButton1Click:Connect(function()
    panel.Visible = true
    miniBtn.Visible = false
  end)

  circle = Instance.new("Frame")
  circle.Parent = circleGui
  circle.AnchorPoint = Vector2.new(0.5, 0.5)
  circle.Position = UDim2.new(0.5, 0, 0.5, 0)
  circle.Size = UDim2.new(0, CFG.fov * 2, 0, CFG.fov * 2)
  circle.BackgroundTransparency = 1
  circle.BorderSizePixel = 0
  circle.Visible = false
  pcall(function() circle.Active = false end)
  pcall(function()
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(1, 0)
    c.Parent = circle
  end)
  pcall(function()
    local s = Instance.new("UIStroke")
    s.Color = Color3.fromRGB(255, 255, 255)
    s.Transparency = 0.55
    s.Thickness = 1.5
    s.Parent = circle
  end)
end

--==============================================================
-- 开场动画：E 从左侧、H 从右侧滑入，在中心组成 EH，动画结束才显示 UI
--==============================================================
local function showMainUI()
  if gui then pcall(function() gui.Enabled = true end) end
  if circleGui then pcall(function() circleGui.Enabled = true end) end
  if not staminaKick then
    staminaKick = true
    scanStamina()
  end
end

local function playIntro()
  introToken = introToken + 1
  local myToken = introToken
  local okS, TweenService = pcall(function() return game:GetService("TweenService") end)
  if not okS or not TweenService then showMainUI(); return end
  if type(task) ~= "table" or type(task.delay) ~= "function" then showMainUI(); return end

  local cam = WS.CurrentCamera
  local vp = cam and cam.ViewportSize
  local sw = (vp and vp.X) or 1280
  local sh = (vp and vp.Y) or 720
  if sw < 100 or sh < 100 then sw, sh = 1280, 720 end
  local cx, cy = sw / 2, sh / 2
  local fontSize = math.max(110, math.min(220, math.floor(sh * 0.32)))
  local spacing = fontSize * 0.66
  local slideDur = 2.65
  local holdDur = 0.35
  local fadeDur = 0.25
  local startXE = -fontSize * 1.5
  local startXH = sw + fontSize * 1.5
  local finalXE = cx - spacing / 2
  local finalXH = cx + spacing / 2

  local hosts = {}
  local okH, h = pcall(gethui)
  if okH and h then hosts[#hosts + 1] = h end
  local okP, pg = pcall(function() return LP:FindFirstChild("PlayerGui") end)
  if okP and pg then hosts[#hosts + 1] = pg end
  local okC, cg = pcall(function() return game:GetService("CoreGui") end)
  if okC and cg then hosts[#hosts + 1] = cg end

  local intro = Instance.new("ScreenGui")
  intro.Name = "EH_Intro"
  intro.ResetOnSpawn = false
  intro.IgnoreGuiInset = true
  intro.DisplayOrder = 1001
  local parented = false
  for _, host in ipairs(hosts) do
    if pcall(function() intro.Parent = host end) then parented = true; break end
  end
  if not parented then
    pcall(function() intro:Destroy() end)
    showMainUI()
    return
  end
  introGui = intro

  -- 全屏半透明黑色背景
  local bg = Instance.new("Frame")
  bg.Parent = intro
  bg.Position = UDim2.new(0, 0, 0, 0)
  bg.Size = UDim2.new(1, 0, 1, 0)
  bg.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
  bg.BackgroundTransparency = 0.4
  bg.BorderSizePixel = 0
  bg.ZIndex = 1

  local function makeLetter(letter, startX)
    local lbl = Instance.new("TextLabel")
    lbl.Parent = intro
    lbl.BackgroundTransparency = 1
    lbl.BorderSizePixel = 0
    lbl.Size = UDim2.new(0, fontSize * 1.1, 0, fontSize * 1.2)
    lbl.AnchorPoint = Vector2.new(0.5, 0.5)
    lbl.Position = UDim2.new(0, startX, 0, cy)
    lbl.ZIndex = 2
    lbl.Text = letter
    lbl.Font = Enum.Font.GothamBlack
    lbl.TextSize = fontSize
    lbl.TextColor3 = Color3.fromRGB(255, 255, 255)
    lbl.TextStrokeTransparency = 0
    lbl.TextStrokeColor3 = Color3.fromRGB(0, 0, 0)
    lbl.TextXAlignment = Enum.TextXAlignment.Center
    lbl.TextYAlignment = Enum.TextYAlignment.Center
    return lbl
  end

  local letterE = makeLetter("E", startXE)
  local letterH = makeLetter("H", startXH)

  local okTweens = pcall(function()
    local infoE = TweenInfo.new(slideDur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    local infoH = TweenInfo.new(slideDur, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    TweenService:Create(letterE, infoE, { Position = UDim2.new(0, finalXE, 0, cy) }):Play()
    TweenService:Create(letterH, infoH, { Position = UDim2.new(0, finalXH, 0, cy) }):Play()
  end)
  if not okTweens then
    pcall(function() intro:Destroy() end)
    introGui = nil
    showMainUI()
    return
  end

  local fadeAt = slideDur + holdDur
  local okDelay = pcall(function()
    task.delay(fadeAt, function()
      if introToken ~= myToken or not introGui then return end
      pcall(function()
        local info = TweenInfo.new(fadeDur, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
        TweenService:Create(letterE, info, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
        TweenService:Create(letterH, info, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
        TweenService:Create(bg, info, { BackgroundTransparency = 1 }):Play()
      end)
    end)
    task.delay(fadeAt + fadeDur, function()
      if introToken ~= myToken then return end
      if introGui then
        pcall(function() introGui:Destroy() end)
        introGui = nil
      end
      showMainUI()
    end)
  end)
  if not okDelay then
    pcall(function() intro:Destroy() end)
    introGui = nil
    showMainUI()
  end
end

--==============================================================
-- 每帧循环
--==============================================================
local function onRender()
  pcall(onStaminaTick)
  pcall(onNoRecoilTick)
  local cam = WS.CurrentCamera
  if cam and circle then
    local vp = cam.ViewportSize
    circle.Position = UDim2.new(0, vp.X / 2, 0, vp.Y / 2)
    local d = CFG.fov * 2
    circle.Size = UDim2.new(0, d, 0, d)
    circle.Visible = CFG.active and CFG.aimMode ~= "enemy"
  end

  if CFG.active then
    local now = os.clock()
    if now - lastAimTime >= 0.016 then
      lastAimTime = now
      updateAim()
    end
  else
    AIM.valid = false
  end

  if CFG.stick then
    local nowS = os.clock()
    if nowS - lastStickTime >= 0.1 then
      lastStickTime = nowS
      local okS = pcall(updateStick)
      if not okS then STICK.valid = false end
    end
  elseif STICK.valid then
    STICK.valid = false
    STICK.name = ""
  end

  local now2 = os.clock()
  if now2 - lastStatusTime >= 0.1 then
    lastStatusTime = now2
    updateStatus()
  end

  if espGui then
    local wantESP = CFG.espPlayers or CFG.espTeam or CFG.espWanted
    espGui.Enabled = wantESP
    if wantESP then
      local now3 = os.clock()
      if now3 - lastEspTime >= 0.03 then
        lastEspTime = now3
        local okE = pcall(updateESP)
        if not okE then end
      end
    end
  end
end

--==============================================================
-- 启动
--==============================================================
buildUI()
refreshButtonLabels()
updateStatus()

renderConn = RunService.RenderStepped:Connect(function()
  local ok, err = pcall(onRender)
  if not ok then
    local now = os.clock()
    if now - lastErrorPrint > 2 then
      lastErrorPrint = now
      print("[EH Track] 循环报错: " .. tostring(err))
    end
  end
end)

G.EH_TRACK_STOP = stop

pcall(function()
  staminaCharConn = LP.CharacterAdded:Connect(onStaminaCharacterAdded)
end)

local okPlay = pcall(playIntro)
if not okPlay then showMainUI() end
rawprint("EH加载完成")
