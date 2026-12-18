--[[ ============================================================
   Wanted 版本中转
   WANTED 开场动画（与主脚本一致）→ 动画结束弹出选择框
   选择后执行对应 loadstring
   ============================================================ ]]

local G = _G
if typeof(getgenv) == "function" then
  local ok, v = pcall(getgenv)
  if ok and type(v) == "table" then G = v end
end
if G.WantedLoader and G.WantedLoader.Destroy then
  pcall(G.WantedLoader.Destroy)
end

local Players = game:GetService("Players")
local LP = Players.LocalPlayer

local VERSIONS = {
  {
    name = "V1.2 版本",
    url = "https://raw.githubusercontent.com/qazplm631/6/main/szWanted.lua",
  },
  {
    name = "V1.3 版本",
    url = "https://raw.githubusercontent.com/qazplm631/6/main/Wanted.lua",
  },
}

local guis = {}

local function getHost()
  local host
  if typeof(gethui) == "function" then
    local ok, h = pcall(gethui)
    if ok and h then host = h end
  end
  if not host then
    local ok, h = pcall(function() return LP.PlayerGui end)
    if ok then host = h end
  end
  return host
end

local function newGui(name, order)
  local g = Instance.new("ScreenGui")
  g.Name = name
  g.ResetOnSpawn = false
  g.IgnoreGuiInset = true
  g.DisplayOrder = order
  local host = getHost()
  pcall(function() g.Parent = host end)
  table.insert(guis, g)
  return g
end

local function destroyAll()
  for _, g in ipairs(guis) do pcall(function() g:Destroy() end) end
  guis = {}
end

local function makeButton(parent, text, color)
  local b = Instance.new("TextButton")
  b.BackgroundColor3 = color or Color3.fromRGB(26, 29, 38)
  b.BorderSizePixel = 0
  b.AutoButtonColor = false
  b.Font = Enum.Font.GothamBold
  b.TextSize = 12
  b.TextColor3 = Color3.fromRGB(235, 240, 250)
  b.Text = text
  b.Parent = parent
  local c = Instance.new("UICorner")
  c.CornerRadius = UDim.new(0, 9)
  c.Parent = b
  return b
end

--==============================================================
-- 开场动画（与主脚本相同）
--==============================================================
local function playIntro(onDone)
  local aGui
  local okAll = pcall(function()
    aGui = newGui("Wanted_Intro", 1200)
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
      for i, g in ipairs(guis) do
        if g == aGui then table.remove(guis, i) break end
      end
      if onDone then onDone() end
    end)
  end)
  if not okAll then
    if onDone then onDone() end
  end
end

--==============================================================
-- 版本选择
--==============================================================
local function runVersion(v)
  destroyAll()
  pcall(function()
    local src = game:HttpGet(v.url)
    local fn = loadstring(src)
    if fn then fn() end
  end)
end

local function showChooser()
  local gui = newGui("Wanted_Chooser", 1201)

  local dim = Instance.new("Frame")
  dim.Size = UDim2.new(1, 0, 1, 0)
  dim.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
  dim.BackgroundTransparency = 0.45
  dim.BorderSizePixel = 0
  dim.Active = true
  dim.Parent = gui

  local card = Instance.new("Frame")
  card.Size = UDim2.fromOffset(292, 210)
  card.Position = UDim2.new(0.5, -146, 0.42, -105)
  card.BackgroundColor3 = Color3.fromRGB(13, 15, 21)
  card.BackgroundTransparency = 0.03
  card.BorderSizePixel = 0
  card.Parent = gui
  local cc = Instance.new("UICorner")
  cc.CornerRadius = UDim.new(0, 14)
  cc.Parent = card
  local cs = Instance.new("UIStroke")
  cs.Color = Color3.fromRGB(80, 110, 170)
  cs.Thickness = 1
  cs.Transparency = 0.5
  cs.Parent = card

  local accent = Instance.new("Frame")
  accent.Size = UDim2.new(1, 0, 0, 2)
  accent.BackgroundColor3 = Color3.fromRGB(90, 140, 255)
  accent.BorderSizePixel = 0
  accent.Parent = card
  local ag = Instance.new("UIGradient")
  ag.Color = ColorSequence.new(Color3.fromRGB(80, 130, 255),
    Color3.fromRGB(170, 110, 255))
  ag.Parent = accent

  local title = Instance.new("TextLabel")
  title.Size = UDim2.new(1, -24, 0, 26)
  title.Position = UDim2.fromOffset(12, 14)
  title.BackgroundTransparency = 1
  title.Font = Enum.Font.GothamBold
  title.TextSize = 15
  title.TextColor3 = Color3.fromRGB(225, 235, 255)
  title.TextXAlignment = Enum.TextXAlignment.Left
  title.Text = "选择Wanted脚本版本"
  title.Parent = card

  local hint = Instance.new("TextLabel")
  hint.Size = UDim2.new(1, -24, 0, 14)
  hint.Position = UDim2.fromOffset(12, 40)
  hint.BackgroundTransparency = 1
  hint.Font = Enum.Font.Gotham
  hint.TextSize = 10
  hint.TextColor3 = Color3.fromRGB(130, 142, 165)
  hint.TextXAlignment = Enum.TextXAlignment.Left
  hint.Text = "点击版本后通过 loadstring 加载对应脚本"
  hint.Parent = card

  local function versionRow(i, y)
    local v = VERSIONS[i]
    local holder = Instance.new("Frame")
    holder.Size = UDim2.new(1, -24, 0, 58)
    holder.Position = UDim2.fromOffset(12, y)
    holder.BackgroundColor3 = Color3.fromRGB(20, 23, 32)
    holder.BorderSizePixel = 0
    holder.Parent = card
    local hc = Instance.new("UICorner")
    hc.CornerRadius = UDim.new(0, 10)
    hc.Parent = holder

    local btn = makeButton(holder, v.name, Color3.fromRGB(36, 78, 180))
    btn.Size = UDim2.new(1, -12, 0, 26)
    btn.Position = UDim2.fromOffset(6, 5)
    btn.TextSize = 13

    local code = Instance.new("TextLabel")
    code.Size = UDim2.new(1, -12, 0, 18)
    code.Position = UDim2.fromOffset(6, 35)
    code.BackgroundTransparency = 1
    code.Font = Enum.Font.Code
    code.TextSize = 8
    code.TextColor3 = Color3.fromRGB(125, 138, 160)
    code.TextXAlignment = Enum.TextXAlignment.Left
    code.TextTruncate = Enum.TextTruncate.AtEnd
    code.Text = string.format('loadstring(game:HttpGet("%s"))()', v.url)
    code.Parent = holder

    btn.MouseButton1Click:Connect(function()
      runVersion(v)
    end)
  end

  versionRow(1, 64)
  versionRow(2, 130)
end

playIntro(function()
  showChooser()
end)

G.WantedLoader = {
  Destroy = function()
    destroyAll()
    G.WantedLoader = nil
  end,
}
