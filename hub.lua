-- Mon Hub de Scripts
-- Interface + systeme d'execution (Xeno, Solara, etc.)

local Players = game:GetService("Players")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- Couleurs du hub
local COLORS = {
    bg = Color3.fromRGB(18, 18, 22),
    card = Color3.fromRGB(26, 26, 32),
    accent = Color3.fromRGB(124, 92, 255),
    text = Color3.fromRGB(240, 240, 245),
    dim = Color3.fromRGB(140, 140, 155),
}

-- ============================================
-- LISTE DE TES SCRIPTS (a remplir plus tard)
-- ============================================
local SCRIPTS = {
    -- {name = "Auto Farm", url = "https://.../autofarm.lua"},
    -- {name = "ESP", url = "https://.../esp.lua"},
}

-- ============================================
-- GUI
-- ============================================
-- On nettoie les anciennes instances (PlayerGui + CoreGui)
local pg = playerGui:FindFirstChild("MonHub")
if pg then pg:Destroy() end
local cg = game:GetService("CoreGui"):FindFirstChild("MonHub")
if cg then cg:Destroy() end

local gui = Instance.new("ScreenGui")
gui.Name = "MonHub"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

-- On l'attache aux DEUX endroits : PlayerGui (executeurs) + CoreGui (roblox classic)
local ok = pcall(function() gui.Parent = playerGui end)
if not ok or not gui.Parent then
    gui.Parent = game:GetService("CoreGui")
end

-- Fond (drag pour mobile)
local drag = Instance.new("Frame")
drag.Size = UDim2.new(0, 520, 0, 360)
drag.Position = UDim2.new(0.5, -260, 0.5, -180)
drag.Active = true
drag.Draggable = true
drag.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 12)
corner.Parent = drag

local stroke = Instance.new("UIStroke")
stroke.Color = COLORS.accent
stroke.Transparency = 0.6
stroke.Thickness = 1
stroke.Parent = drag

-- Barre du haut
local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 44)
topBar.BackgroundColor3 = COLORS.card
topBar.Parent = drag

local title = Instance.new("TextLabel")
title.BackgroundTransparency = 1
title.Position = UDim2.new(0, 16, 0, 0)
title.Size = UDim2.new(1, -120, 1, 0)
title.Text = "Mon Hub"
title.TextColor3 = COLORS.text
title.Font = Enum.Font.GothamBold
title.TextSize = 18
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = topBar

-- Bouton fermer
local closeBtn = Instance.new("TextButton")
closeBtn.AnchorPoint = Vector2.new(1, 0.5)
closeBtn.Position = UDim2.new(1, -14, 0.5, 0)
closeBtn.Size = UDim2.new(0, 30, 0, 30)
closeBtn.BackgroundColor3 = COLORS.card
closeBtn.Text = "X"
closeBtn.TextColor3 = COLORS.dim
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 16
closeBtn.Parent = topBar

local closeCorner = Instance.new("UICorner")
closeCorner.CornerRadius = UDim.new(0, 8)
closeCorner.Parent = closeBtn

-- Zone de contenu (liste des scripts)
local content = Instance.new("ScrollingFrame")
content.Position = UDim2.new(0, 10, 0, 54)
content.Size = UDim2.new(1, -20, 1, -64)
content.BackgroundColor3 = COLORS.bg
content.BorderSizePixel = 0
content.ScrollBarThickness = 4
content.Parent = drag

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 8)
layout.Parent = content

local padding = Instance.new("UIPadding")
padding.PaddingTop = UDim.new(0, 6)
padding.Parent = content

-- Bouton pour rouvrir (si ferme)
local reopen = Instance.new("TextButton")
reopen.Position = UDim2.new(0, 10, 0, 10)
reopen.Size = UDim2.new(0, 40, 0, 40)
reopen.BackgroundColor3 = COLORS.accent
reopen.Text = "HUB"
reopen.TextColor3 = COLORS.text
reopen.Font = Enum.Font.GothamBold
reopen.TextSize = 12
reopen.Visible = false
reopen.Parent = gui

local reopenCorner = Instance.new("UICorner")
reopenCorner.CornerRadius = UDim.new(0, 10)
reopenCorner.Parent = reopen

closeBtn.MouseButton1Click:Connect(function()
    drag.Visible = false
    reopen.Visible = true
end)

reopen.MouseButton1Click:Connect(function()
    drag.Visible = true
    reopen.Visible = false
end)

-- ============================================
-- FONCTION : creer un bouton de script dans la liste
-- ============================================
local function addScript(name, url)
    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(1, -6, 0, 42)
    btn.BackgroundColor3 = COLORS.card
    btn.Text = ""
    btn.AutoButtonColor = false
    btn.Parent = content

    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, 8)
    c.Parent = btn

    local label = Instance.new("TextLabel")
    label.BackgroundTransparency = 1
    label.Position = UDim2.new(0, 14, 0, 0)
    label.Size = UDim2.new(1, -90, 1, 0)
    label.Text = name
    label.TextColor3 = COLORS.text
    label.Font = Enum.Font.Gotham
    label.TextSize = 15
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.Parent = btn

    local runBtn = Instance.new("TextButton")
    runBtn.AnchorPoint = Vector2.new(1, 0.5)
    runBtn.Position = UDim2.new(1, -8, 0.5, 0)
    runBtn.Size = UDim2.new(0, 70, 0, 30)
    runBtn.BackgroundColor3 = COLORS.accent
    runBtn.Text = "Executer"
    runBtn.TextColor3 = COLORS.text
    runBtn.Font = Enum.Font.GothamBold
    runBtn.TextSize = 13
    runBtn.Parent = btn

    local rc = Instance.new("UICorner")
    rc.CornerRadius = UDim.new(0, 8)
    rc.Parent = runBtn

    runBtn.MouseButton1Click:Connect(function()
        task.spawn(function()
            local src = game:HttpGet(url)
            loadstring(src)()
        end)
    end)

    layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        content.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + 12)
    end)
end

-- Ajoute les scripts de la liste
for i, script in ipairs(SCRIPTS) do
    addScript(script.name, script.url)
end

-- Message si la liste est vide
if #SCRIPTS == 0 then
    local empty = Instance.new("TextLabel")
    empty.Size = UDim2.new(1, -6, 0, 40)
    empty.BackgroundTransparency = 1
    empty.Text = "Aucun script - ajoute-en dans la liste SCRIPTS"
    empty.TextColor3 = COLORS.dim
    empty.Font = Enum.Font.Gotham
    empty.TextSize = 14
    empty.Parent = content
end

print("[MonHub] Charge avec succes !")
