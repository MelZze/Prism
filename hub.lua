-- ═══════════════════════════════════════════
--  Mon Hub Voxel - Black Edition
--  Interface + Key System + Onglets par jeu + Recherche
--  (Xeno, Solara, etc.)
-- ═══════════════════════════════════════════

local Players = game:GetService("Players")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local coreGui = game:GetService("CoreGui")
local HttpService = game:GetService("HttpService")
local UserInputService = game:GetService("UserInputService")

-- ═══════════════ CONFIG ═══════════════
local HUB_NAME = "Mon Hub"
local VERSION = "1.0"
local KEY = "MONKEY123" -- la key que les gens doivent taper (a changer)
local DISCORD = "https://discord.gg/tonserveur"

-- ═══════════════ COULEURS (Voxel Black) ═══════════════
local C = {
    bg      = Color3.fromRGB(12, 12, 14),   -- fond principal
    panel   = Color3.fromRGB(20, 20, 24),   -- panneaux
    card    = Color3.fromRGB(26, 26, 32),   -- cartes
    border  = Color3.fromRGB(45, 45, 55),   -- bordures
    accent  = Color3.fromRGB(230, 230, 240),-- blanc cassé (actif)
    text    = Color3.fromRGB(240, 240, 245),
    dim     = Color3.fromRGB(125, 125, 140),
    green   = Color3.fromRGB(80, 200, 120),
}

-- ═══════════════ LISTE DES JEUX + SCRIPTS ═══════════════
local GAMES = {
    {name = "Tous", scripts = {}},
    {name = "Blox Fruits", scripts = {
        {name = "Auto Farm", url = "https://raw.githubusercontent.com/MelZze/Prism/main/scripts/bf_autofarm.lua"},
        {name = "ESP Players", url = "https://raw.githubusercontent.com/MelZze/Prism/main/scripts/bf_esp.lua"},
    }},
    {name = "MM2", scripts = {
        {name = "Auto Win", url = "https://raw.githubusercontent.com/MelZze/Prism/main/scripts/mm2_autowin.lua"},
    }},
}

-- ═══════════════ NETTOYAGE ANCIENNES INSTANCES ═══════════════
local old1 = playerGui:FindFirstChild("MonHub")
if old1 then old1:Destroy() end
local old2 = coreGui:FindFirstChild("MonHub")
if old2 then old2:Destroy() end

-- ═══════════════ GUI PRINCIPALE ═══════════════
local gui = Instance.new("ScreenGui")
gui.Name = "MonHub"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
local ok = pcall(function() gui.Parent = playerGui end)
if not ok or not gui.Parent then
    gui.Parent = coreGui
end

-- Fond + drag
local drag = Instance.new("Frame")
drag.Size = UDim2.new(0, 560, 0, 420)
drag.Position = UDim2.new(0.5, -280, 0.5, -210)
drag.Active = true
drag.Draggable = true
drag.BackgroundColor3 = C.bg
drag.BorderSizePixel = 0
drag.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 6)
corner.Parent = drag

local stroke = Instance.new("UIStroke")
stroke.Color = C.border
stroke.Thickness = 1
stroke.Transparency = 0.3
stroke.Parent = drag

-- ═══════════════ BARRE DU HAUT ═══════════════
local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 48)
topBar.BackgroundColor3 = C.panel
topBar.BorderSizePixel = 0
topBar.Parent = drag

local line = Instance.new("Frame") -- ligne de séparation sous la barre
line.Position = UDim2.new(0, 0, 0, 47)
line.Size = UDim2.new(1, 0, 0, 1)
line.BackgroundColor3 = C.border
line.BorderSizePixel = 0
line.Parent = topBar

-- Logo Voxel (pixel art dessiné en canvas)
local logoCanvas = Instance.new("ImageLabel")
logoCanvas.Size = UDim2.new(0, 28, 0, 28)
logoCanvas.Position = UDim2.new(0, 14, 0.5, -14)
logoCanvas.BackgroundTransparency = 1
logoCanvas.Image = "rbxassetid://0" -- remplacé par le canvas en dessous
logoCanvas.Parent = topBar

-- On dessine le logo pixel art (grille 7x7)
local function drawVoxelLogo()
    local pattern = {
        {0,1,1,1,1,0,0},
        {0,1,2,2,2,1,0},
        {0,1,2,3,2,1,0},
        {0,1,2,2,2,1,0},
        {0,1,1,1,1,0,0},
        {0,0,0,0,0,0,0},
        {0,0,0,0,0,0,0},
    }
    local cell = 4
    for y = 1, 7 do
        for x = 1, 7 do
            local v = pattern[y][x]
            if v > 0 then
                local px = Instance.new("Frame")
                px.Size = UDim2.new(0, cell, 0, cell)
                px.Position = UDim2.new(0, (x-1)*cell, 0, (y-1)*cell)
                px.BackgroundColor3 = C.accent
                px.BorderSizePixel = 0
                if v == 2 then px.BackgroundColor3 = C.dim end
                if v == 3 then px.BackgroundColor3 = C.bg end
                px.Parent = logoCanvas
            end
        end
    end
end
drawVoxelLogo()

-- Titre + version
local titleLbl = Instance.new("TextLabel")
titleLbl.BackgroundTransparency = 1
titleLbl.Position = UDim2.new(0, 52, 0, 6)
titleLbl.Size = UDim2.new(0, 200, 0, 18)
titleLbl.Text = HUB_NAME
titleLbl.TextColor3 = C.text
titleLbl.Font = Enum.Font.GothamBold
titleLbl.TextSize = 17
titleLbl.TextXAlignment = Enum.TextXAlignment.Left
titleLbl.Parent = topBar

local verLbl = Instance.new("TextLabel")
verLbl.BackgroundTransparency = 1
verLbl.Position = UDim2.new(0, 52, 0, 24)
verLbl.Size = UDim2.new(0, 200, 0, 14)
verLbl.Text = "v" .. VERSION .. " - Voxel Black"
verLbl.TextColor3 = C.dim
verLbl.Font = Enum.Font.Gotham
verLbl.TextSize = 12
verLbl.TextXAlignment = Enum.TextXAlignment.Left
verLbl.Parent = topBar

-- Bouton Discord (pixel art)
local discordBtn = Instance.new("TextButton")
discordBtn.AnchorPoint = Vector2.new(1, 0.5)
discordBtn.Position = UDim2.new(1, -52, 0.5, 0)
discordBtn.Size = UDim2.new(0, 34, 0, 34)
discordBtn.BackgroundColor3 = C.card
discordBtn.Text = "DC"
discordBtn.TextColor3 = C.dim
discordBtn.Font = Enum.Font.GothamBold
discordBtn.TextSize = 12
discordBtn.BorderSizePixel = 0
discordBtn.Parent = topBar

local dcCorner = Instance.new("UICorner")
dcCorner.CornerRadius = UDim.new(0, 6)
dcCorner.Parent = discordBtn

-- Bouton fermer (X pixel)
local closeBtn = Instance.new("TextButton")
closeBtn.AnchorPoint = Vector2.new(1, 0.5)
closeBtn.Position = UDim2.new(1, -14, 0.5, 0)
closeBtn.Size = UDim2.new(0, 30, 0, 30)
closeBtn.BackgroundColor3 = C.card
closeBtn.Text = "X"
closeBtn.TextColor3 = C.dim
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 15
closeBtn.BorderSizePixel = 0
closeBtn.Parent = topBar

local closeCorner = Instance.new("UICorner")
closeCorner.CornerRadius = UDim.new(0, 6)
closeCorner.Parent = closeBtn

-- ═══════════════ BARRE DE RECHERCHE ═══════════════
local searchBar = Instance.new("Frame")
searchBar.Position = UDim2.new(0, 10, 0, 58)
searchBar.Size = UDim2.new(1, -20, 0, 34)
searchBar.BackgroundColor3 = C.panel
searchBar.BorderSizePixel = 0
searchBar.Parent = drag

local searchCorner = Instance.new("UICorner")
searchCorner.CornerRadius = UDim.new(0, 6)
searchCorner.Parent = searchBar

local searchStroke = Instance.new("UIStroke")
searchStroke.Color = C.border
searchStroke.Thickness = 1
searchStroke.Transparency = 0.4
searchStroke.Parent = searchBar

local searchIcon = Instance.new("TextLabel")
searchIcon.BackgroundTransparency = 1
searchIcon.Position = UDim2.new(0, 12, 0, 0)
searchIcon.Size = UDim2.new(0, 20, 1, 0)
searchIcon.Text = "?"
searchIcon.TextColor3 = C.dim
searchIcon.Font = Enum.Font.GothamBold
searchIcon.TextSize = 16
searchIcon.Parent = searchBar

local searchBox = Instance.new("TextBox")
searchBox.BackgroundTransparency = 1
searchBox.Position = UDim2.new(0, 36, 0, 0)
searchBox.Size = UDim2.new(1, -48, 1, 0)
searchBox.Text = ""
searchBox.PlaceholderText = "Rechercher un script..."
searchBox.TextColor3 = C.text
searchBox.PlaceholderColor3 = C.dim
searchBox.Font = Enum.Font.Gotham
searchBox.TextSize = 14
searchBox.TextXAlignment = Enum.TextXAlignment.Left
searchBox.Parent = searchBar

-- ═══════════════ ONGLETS PAR JEU ═══════════════
local tabsBar = Instance.new("Frame")
tabsBar.Position = UDim2.new(0, 10, 0, 100)
tabsBar.Size = UDim2.new(1, -20, 0, 34)
tabsBar.BackgroundTransparency = 1
tabsBar.Parent = drag

local tabsLayout = Instance.new("UIListLayout")
tabsLayout.FillDirection = Enum.FillDirection.Horizontal
tabsLayout.SortPadding = UDim.new(0, 6)
tabsLayout.Parent = tabsBar

-- ═══════════════ CONTENU (liste des scripts) ═══════════════
local content = Instance.new("ScrollingFrame")
content.Position = UDim2.new(0, 10, 0, 142)
content.Size = UDim2.new(1, -20, 1, -152)
content.BackgroundTransparency = 1
content.BorderSizePixel = 0
content.ScrollBarThickness = 4
content.CanvasSize = UDim2.new(0, 0, 0, 0)
content.Parent = drag

local contentLayout = Instance.new("UIListLayout")
contentLayout.Padding = UDim.new(0, 8)
contentLayout.Parent = content

-- ═══════════════ BOUTON ROUIVRIR (si fermé) ═══════════════
local reopen = Instance.new("TextButton")
reopen.Position = UDim2.new(0, 10, 0, 10)
reopen.Size = UDim2.new(0, 42, 0, 42)
reopen.BackgroundColor3 = C.card
reopen.Text = "HUB"
reopen.TextColor3 = C.accent
reopen.Font = Enum.Font.GothamBold
reopen.TextSize = 12
reopen.Visible = false
reopen.BorderSizePixel = 0
reopen.Parent = gui

local reopenCorner = Instance.new("UICorner")
reopenCorner.CornerRadius = UDim.new(0, 8)
reopenCorner.Parent = reopen

-- ═══════════════ ÉTAT + LOGIQUE ═══════════════
local currentGame = "Tous"
local searchQuery = ""
local keySaved = false

-- Sauvegarde de la key (si l'executor supporte setsetting)
local function checkKey()
    local ok, saved = pcall(function()
        return game:GetService("RobloxReplicatedStorage"):FindFirstChild("saved_key")
    end)
    -- simple : on garde en mémoire locale pour la session
    if keySaved then return true end
    return false
end

local function saveKey()
    keySaved = true
    pcall(function()
        local rs = game:GetService("RobloxReplicatedStorage")
        local existing = rs:FindFirstChild("saved_key")
        if existing then existing:Destroy() end
        local remote = Instance.new("Folder")
        remote.Name = "saved_key"
        remote.Parent = rs
    end)
end

-- ═══════════════ CRÉER UN CARD DE SCRIPT ═══════════════
local function addScriptCard(name, url)
    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, -6, 0, 52)
    card.BackgroundColor3 = C.card
    card.BorderSizePixel = 0
    card.Parent = content

    local cCorner = Instance.new("UICorner")
    cCorner.CornerRadius = UDim.new(0, 6)
    cCorner.Parent = card

    local cStroke = Instance.new("UIStroke")
    cStroke.Color = C.border
    cStroke.Thickness = 1
    cStroke.Transparency = 0.5
    cStroke.Parent = card

    -- Nom du script
    local nameLbl = Instance.new("TextLabel")
    nameLbl.BackgroundTransparency = 1
    nameLbl.Position = UDim2.new(0, 14, 0, 8)
    nameLbl.Size = UDim2.new(1, -110, 0, 20)
    nameLbl.Text = name
    nameLbl.TextColor3 = C.text
    nameLbl.Font = Enum.Font.GothamBold
    nameLbl.TextSize = 15
    nameLbl.TextXAlignment = Enum.TextXAlignment.Left
    nameLbl.Parent = card

    -- Sous-titre (game)
    local subLbl = Instance.new("TextLabel")
    subLbl.BackgroundTransparency = 1
    subLbl.Position = UDim2.new(0, 14, 0, 30)
    subLbl.Size = UDim2.new(1, -110, 0, 14)
    subLbl.Text = currentGame == "Tous" and "Script" or currentGame
    subLbl.TextColor3 = C.dim
    subLbl.Font = Enum.Font.Gotham
    subLbl.TextSize = 12
    subLbl.TextXAlignment = Enum.TextXAlignment.Left
    subLbl.Parent = card

    -- Bouton Exécuter (vert pixel)
    local runBtn = Instance.new("TextButton")
    runBtn.AnchorPoint = Vector2.new(1, 0.5)
    runBtn.Position = UDim2.new(1, -8, 0.5, 0)
    runBtn.Size = UDim2.new(0, 90, 0, 34)
    runBtn.BackgroundColor3 = C.green
    runBtn.Text = "Exécuter"
    runBtn.TextColor3 = Color3.fromRGB(10, 10, 12)
    runBtn.Font = Enum.Font.GothamBold
    runBtn.TextSize = 13
    runBtn.BorderSizePixel = 0
    runBtn.Parent = card

    local rc = Instance.new("UICorner")
    rc.CornerRadius = UDim.new(0, 6)
    rc.Parent = runBtn

    runBtn.MouseButton1Click:Connect(function()
        runBtn.Text = "Chargement..."
        task.spawn(function()
            local okRun, src = pcall(function() return game:HttpGet(url) end)
            if okRun and src then
                local fn = loadstring(src)
                if fn then fn() end
                runBtn.Text = "Exécuter"
            else
                runBtn.Text = "Erreur"
            end
        end)
    end)
end

-- ═══════════════ RENDRE LA LISTE (onglet + recherche) ═══════════════
local function render()
    -- Vider le contenu
    for _, child in ipairs(content:GetChildren()) do
        if child:IsA("Frame") or child:IsA("TextLabel") then
            child:Destroy()
        end
    end

    local count = 0
    for _, gameData in ipairs(GAMES) do
        -- Filtrer par jeu
        local gamescripts = {}
        if currentGame == "Tous" or gameData.name == currentGame then
            for _, s in ipairs(gameData.scripts) do
                -- Filtrer par recherche
                if searchQuery == "" or string.find(string.lower(s.name), string.lower(searchQuery), 1, true) then
                    table.insert(gamescripts, s)
                end
            end
        end
        for _, s in ipairs(gamescripts) do
            addScriptCard(s.name, s.url)
            count = count + 1
        end
    end

    -- Mise à jour du canvas
    task.defer(function()
        content.CanvasSize = UDim2.new(0, 0, 0, contentLayout.AbsoluteContentSize.Y + 10)
    end)

    if count == 0 then
        local empty = Instance.new("TextLabel")
        empty.Size = UDim2.new(1, -6, 0, 40)
        empty.BackgroundTransparency = 1
        empty.Text = "Aucun script trouvé"
        empty.TextColor3 = C.dim
        empty.Font = Enum.Font.Gotham
        empty.TextSize = 14
        empty.Parent = content
    end
end

-- ═══════════════ CRÉER LES ONGLETS ═══════════════
local function buildTabs()
    for _, gameData in ipairs(GAMES) do
        local tab = Instance.new("TextButton")
        tab.Size = UDim2.new(0, 8 + #gameData.name * 9, 0, 34)
        tab.BackgroundColor3 = C.panel
        tab.Text = gameData.name
        tab.TextColor3 = C.dim
        tab.Font = Enum.Font.GothamBold
        tab.TextSize = 13
        tab.BorderSizePixel = 0
        tab.Parent = tabsBar

        local tCorner = Instance.new("UICorner")
        tCorner.CornerRadius = UDim.new(0, 6)
        tCorner.Parent = tab

        tab.MouseButton1Click:Connect(function()
            currentGame = gameData.name
            -- Reset visuel des tabs
            for _, t in ipairs(tabsBar:GetChildren()) do
                if t:IsA("TextButton") then
                    t.BackgroundColor3 = C.panel
                    t.TextColor3 = C.dim
                end
            end
            tab.BackgroundColor3 = C.accent
            tab.TextColor3 = C.bg
            render()
        end)
    end
end

-- ═══════════════ ÉVÉNEMENTS ═══════════════
searchBox:GetPropertyChangedSignal("Text"):Connect(function()
    searchQuery = searchBox.Text
    render()
end)

closeBtn.MouseButton1Click:Connect(function()
    drag.Visible = false
    reopen.Visible = true
end)

reopen.MouseButton1Click:Connect(function()
    drag.Visible = true
    reopen.Visible = false
end)

discordBtn.MouseButton1Click:Connect(function()
    pcall(function() setclipboard(DISCORD) end)
end)

-- ═══════════════ ÉCRAN DE KEY (premier lancement) ═══════════════
local function showKeyScreen()
    local keyScreen = Instance.new("Frame")
    keyScreen.Size = UDim2.new(1, 0, 1, 0)
    keyScreen.BackgroundColor3 = C.bg
    keyScreen.ZIndex = 10
    keyScreen.Parent = drag

    local kc = Instance.new("UICorner")
    kc.CornerRadius = UDim.new(0, 6)
    kc.Parent = keyScreen

    -- Titre de la key screen
    local keyTitle = Instance.new("TextLabel")
    keyTitle.BackgroundTransparency = 1
    keyTitle.Position = UDim2.new(0, 0, 0.5, -70)
    keyTitle.Size = UDim2.new(1, 0, 0, 30)
    keyTitle.Text = "ENTRER LA KEY"
    keyTitle.TextColor3 = C.text
    keyTitle.Font = Enum.Font.GothamBold
    keyTitle.TextSize = 24
    keyTitle.TextXAlignment = Enum.TextXAlignment.Center
    keyTitle.ZIndex = 11
    keyTitle.Parent = keyScreen

    -- Champ de saisie
    local keyBox = Instance.new("TextBox")
    keyBox.Position = UDim2.new(0.5, -110, 0.5, -10)
    keyBox.Size = UDim2.new(0, 220, 0, 38)
    keyBox.BackgroundColor3 = C.panel
    keyBox.Text = ""
    keyBox.PlaceholderText = "Key..."
    keyBox.TextColor3 = C.text
    keyBox.PlaceholderColor3 = C.dim
    keyBox.Font = Enum.Font.Gotham
    keyBox.TextSize = 14
    keyBox.ZIndex = 11
    keyBox.Parent = keyScreen

    local kbCorner = Instance.new("UICorner")
    kbCorner.CornerRadius = UDim.new(0, 6)
    kbCorner.Parent = keyBox

    -- Bouton valider
    local keyBtn = Instance.new("TextButton")
    keyBtn.Position = UDim2.new(0.5, -110, 0.5, 38)
    keyBtn.Size = UDim2.new(0, 220, 0, 36)
    keyBtn.BackgroundColor3 = C.accent
    keyBtn.Text = "Valider"
    keyBtn.TextColor3 = C.bg
    keyBtn.Font = Enum.Font.GothamBold
    keyBtn.TextSize = 14
    keyBtn.ZIndex = 11
    keyBtn.Parent = keyScreen

    local kbc = Instance.new("UICorner")
    kbc.CornerRadius = UDim.new(0, 6)
    kbc.Parent = keyBtn

    -- Message d'erreur
    local errMsg = Instance.new("TextLabel")
    errMsg.BackgroundTransparency = 1
    errMsg.Position = UDim2.new(0, 0, 0.5, 82)
    errMsg.Size = UDim2.new(1, 0, 0, 20)
    errMsg.Text = ""
    errMsg.TextColor3 = Color3.fromRGB(220, 90, 90)
    errMsg.Font = Enum.Font.Gotham
    errMsg.TextSize = 13
    errMsg.ZIndex = 11
    errMsg.Parent = keyScreen

    keyBtn.MouseButton1Click:Connect(function()
        if keyBox.Text == KEY then
            saveKey()
            keyScreen:Destroy()
        else
            errMsg.Text = "Key incorrecte !"
            task.delay(2, function()
                if errMsg and errMsg.Parent then errMsg.Text = "" end
            end)
        end
    end)
end

-- ═══════════════ INITIALISATION ═══════════════
buildTabs()
render()

-- Premier tab sélectionné
local firstTab = tabsBar:FindFirstChildWhichIsA("TextButton")
if firstTab then
    firstTab.BackgroundColor3 = C.accent
    firstTab.TextColor3 = C.bg
end

-- Afficher la key screen si pas encore validée
if not checkKey() then
    showKeyScreen()
end

print("[MonHub] Charge avec succes ! v" .. VERSION)
