-- ═══════════════════════════════════════════
--  Prism · Rob Rush — Player ESP
--  Drawing API · box + nom + distance + barre de vie + tracer
--  API Roblox standard uniquement (aucun remote du jeu requis)
-- ═══════════════════════════════════════════

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace        = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local Camera      = Workspace.CurrentCamera

-- ═══════════════ VÉRIF DRAWING API ═══════════════
if not Drawing or not Drawing.new then
    warn("[Prism:ESP] Ton exécuteur ne supporte pas la Drawing API — ESP indisponible.")
    return
end

-- ═══════════════ CONFIG ═══════════════
local CONFIG = {
    enabled        = true,
    toggleKey      = Enum.KeyCode.RightControl, -- touche on/off

    box            = true,
    name           = true,
    distance       = true,
    healthBar      = true,
    tracer         = true,
    teamCheck      = false,   -- true = ignore les joueurs de ta team
    maxDistance    = 1000,    -- studs ; 0 = illimité

    tracerOrigin   = "bottom", -- "bottom" | "center" | "mouse"

    colorEnemy     = Color3.fromRGB(235, 90, 100),
    colorTeam      = Color3.fromRGB(90, 200, 130),
    colorName      = Color3.fromRGB(240, 240, 245),
    colorDistance  = Color3.fromRGB(170, 170, 185),
    healthHigh     = Color3.fromRGB(90, 210, 130),
    healthLow      = Color3.fromRGB(220, 90, 100),
    textSize       = 13,
}

-- ═══════════════ NETTOYAGE ANCIENNE INSTANCE ═══════════════
-- getgenv() persiste entre les ré-exécutions (contrairement à _G par script).
-- Session = JobId du serveur : si elle a changé (téléport/nouveau monde), les anciens
-- objets Drawing sont déjà détruits avec le renderer → NE PAS les toucher (crash natif).
local genv = (getgenv and getgenv()) or _G
local SESSION = tostring(game.JobId)

if genv.__PrismESP then
    local old = genv.__PrismESP
    if old.session == SESSION then
        pcall(old.destroy)   -- même serveur : nettoyage complet (drawings valides)
    else
        pcall(old.softStop)  -- nouveau serveur : coupe juste les connexions mortes
    end
    genv.__PrismESP = nil
end

-- ═══════════════ HELPERS ═══════════════
local function newLine(thickness)
    local l = Drawing.new("Line")
    l.Visible = false
    l.Thickness = thickness or 1
    l.Transparency = 1
    return l
end
local function newSquare(thickness)
    local s = Drawing.new("Square")
    s.Visible = false
    s.Thickness = thickness or 1
    s.Filled = false
    s.Transparency = 1
    return s
end
local function newText()
    local t = Drawing.new("Text")
    t.Visible = false
    t.Center = true
    t.Outline = true
    t.Size = CONFIG.textSize
    t.Transparency = 1
    return t
end

-- Un ensemble de drawings par joueur
local function makeEspObject()
    return {
        box       = newSquare(1),
        boxOutline= newSquare(3), -- contour noir derrière pour contraste
        name      = newText(),
        dist      = newText(),
        tracer    = newLine(1),
        hpBg      = newSquare(1),
        hpFill    = newSquare(1),
        hpBgOutline = newLine(3),
    }
end

local function setVisible(obj, v)
    obj.box.Visible        = v and CONFIG.box
    obj.boxOutline.Visible = v and CONFIG.box
    obj.name.Visible       = v and CONFIG.name
    obj.dist.Visible       = v and CONFIG.distance
    obj.tracer.Visible     = v and CONFIG.tracer
    obj.hpBg.Visible       = v and CONFIG.healthBar
    obj.hpFill.Visible     = v and CONFIG.healthBar
    obj.hpBgOutline.Visible= v and CONFIG.healthBar
end

local function destroyEspObject(obj)
    for _, d in pairs(obj) do pcall(function() d:Remove() end) end
end

-- ═══════════════ ÉTAT ═══════════════
local espObjects = {}   -- [player] = espObject
local connections = {}

local function addPlayer(plr)
    if plr == LocalPlayer then return end
    if espObjects[plr] then return end
    espObjects[plr] = makeEspObject()
end

local function removePlayer(plr)
    local obj = espObjects[plr]
    if obj then
        destroyEspObject(obj)
        espObjects[plr] = nil
    end
end

-- ═══════════════ CALCULS ═══════════════
local function getCharacter(plr)
    local char = plr.Character
    if not char then return nil end
    local root = char:FindFirstChild("HumanoidRootPart")
    local hum  = char:FindFirstChildOfClass("Humanoid")
    if not root or not hum or hum.Health <= 0 then return nil end
    return char, root, hum
end

local function healthColor(ratio)
    return CONFIG.healthLow:Lerp(CONFIG.healthHigh, math.clamp(ratio, 0, 1))
end

local function tracerFrom(viewport)
    if CONFIG.tracerOrigin == "center" then
        return Vector2.new(viewport.X / 2, viewport.Y / 2)
    elseif CONFIG.tracerOrigin == "mouse" then
        local m = UserInputService:GetMouseLocation()
        return Vector2.new(m.X, m.Y)
    else -- bottom
        return Vector2.new(viewport.X / 2, viewport.Y)
    end
end

-- ═══════════════ BOUCLE DE RENDU ═══════════════
local function onRender()
    if not CONFIG.enabled then
        for _, obj in pairs(espObjects) do setVisible(obj, false) end
        return
    end

    Camera = Workspace.CurrentCamera
    local viewport = Camera.ViewportSize
    local localTeam = LocalPlayer.Team
    local localChar, localRoot = getCharacter(LocalPlayer)

    for plr, obj in pairs(espObjects) do
        local char, root, hum = getCharacter(plr)
        if not char then
            setVisible(obj, false)
        else
            -- Filtre team
            if CONFIG.teamCheck and localTeam and plr.Team == localTeam then
                setVisible(obj, false)
            else
                -- Projection écran
                local rootPos2D, onScreen = Camera:WorldToViewportPoint(root.Position)
                -- Filtre distance
                local dist = localRoot and (root.Position - localRoot.Position).Magnitude
                             or (Camera.CFrame.Position - root.Position).Magnitude
                local tooFar = CONFIG.maxDistance > 0 and dist > CONFIG.maxDistance

                if not onScreen or rootPos2D.Z <= 0 or tooFar then
                    setVisible(obj, false)
                else
                    -- Box : haut (head + offset) → bas (feet - offset)
                    local top2D = Camera:WorldToViewportPoint(root.Position + Vector3.new(0, 3, 0))
                    local bot2D = Camera:WorldToViewportPoint(root.Position - Vector3.new(0, 3, 0))
                    local height = math.abs(top2D.Y - bot2D.Y)
                    local width  = height * 0.55
                    local boxX = rootPos2D.X - width / 2
                    local boxY = top2D.Y
                    local boxPos  = Vector2.new(boxX, boxY)
                    local boxSize = Vector2.new(width, height)

                    local col = CONFIG.colorEnemy
                    if localTeam and plr.Team == localTeam then col = CONFIG.colorTeam end

                    setVisible(obj, true)

                    -- Box + contour
                    if CONFIG.box then
                        obj.boxOutline.Position = boxPos
                        obj.boxOutline.Size     = boxSize
                        obj.boxOutline.Color    = Color3.new(0, 0, 0)
                        obj.box.Position = boxPos
                        obj.box.Size     = boxSize
                        obj.box.Color    = col
                    end

                    -- Nom (au-dessus)
                    if CONFIG.name then
                        obj.name.Text     = plr.DisplayName ~= "" and plr.DisplayName or plr.Name
                        obj.name.Position = Vector2.new(rootPos2D.X, boxY - 16)
                        obj.name.Color    = CONFIG.colorName
                    end

                    -- Distance (sous la box)
                    if CONFIG.distance then
                        obj.dist.Text     = string.format("%dm", math.floor(dist))
                        obj.dist.Position = Vector2.new(rootPos2D.X, boxY + height + 2)
                        obj.dist.Color    = CONFIG.colorDistance
                    end

                    -- Barre de vie (à gauche de la box)
                    if CONFIG.healthBar then
                        local ratio = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
                        local barX = boxX - 6
                        local barH = height
                        local barY = boxY
                        -- fond
                        obj.hpBgOutline.From = Vector2.new(barX, barY - 1)
                        obj.hpBgOutline.To   = Vector2.new(barX, barY + barH + 1)
                        obj.hpBgOutline.Color = Color3.new(0, 0, 0)
                        obj.hpBg.Position = Vector2.new(barX - 1, barY)
                        obj.hpBg.Size     = Vector2.new(2, barH)
                        obj.hpBg.Color    = Color3.new(0, 0, 0)
                        -- remplissage (du bas vers le haut)
                        local fillH = barH * ratio
                        obj.hpFill.Position = Vector2.new(barX - 1, barY + (barH - fillH))
                        obj.hpFill.Size     = Vector2.new(2, fillH)
                        obj.hpFill.Color    = healthColor(ratio)
                        obj.hpFill.Filled   = true
                        obj.hpBg.Filled     = true
                    end

                    -- Tracer
                    if CONFIG.tracer then
                        obj.tracer.From  = tracerFrom(viewport)
                        obj.tracer.To    = Vector2.new(rootPos2D.X, boxY + height)
                        obj.tracer.Color = col
                    end
                end
            end
        end
    end
end

-- ═══════════════ CONNEXIONS ═══════════════
-- onRender enveloppé dans pcall : une erreur par frame ne peut jamais crasher le jeu
local errCount = 0
local function safeRender()
    local ok, err = pcall(onRender)
    if not ok then
        errCount = errCount + 1
        if errCount <= 3 then
            warn("[Prism:ESP] erreur rendu:", err)
        elseif errCount == 4 then
            warn("[Prism:ESP] trop d'erreurs, ESP désactivé par sécurité")
            CONFIG.enabled = false
            for _, obj in pairs(espObjects) do setVisible(obj, false) end
        end
    end
end

for _, plr in ipairs(Players:GetPlayers()) do addPlayer(plr) end
connections[#connections+1] = Players.PlayerAdded:Connect(addPlayer)
connections[#connections+1] = Players.PlayerRemoving:Connect(removePlayer)
connections[#connections+1] = RunService.RenderStepped:Connect(safeRender)

-- Toggle
connections[#connections+1] = UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == CONFIG.toggleKey then
        CONFIG.enabled = not CONFIG.enabled
    end
end)

-- ═══════════════ CONTRÔLEUR GLOBAL ═══════════════
-- softStop : coupe les connexions SANS toucher aux Drawing (utilisé après téléport,
-- quand les objets sont déjà morts et qu'un :Remove() crasherait).
local function softStop()
    CONFIG.enabled = false
    for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    connections = {}
    espObjects = {}
end

-- destroy : nettoyage complet (connexions + Drawing), pour un re-run sur le MÊME serveur.
local function destroy()
    CONFIG.enabled = false
    for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    connections = {}
    for plr, obj in pairs(espObjects) do destroyEspObject(obj) end
    espObjects = {}
end

genv.__PrismESP = {
    session = SESSION,
    config  = CONFIG,
    toggle  = function() CONFIG.enabled = not CONFIG.enabled end,
    set     = function(k, v) CONFIG[k] = v end,
    destroy = destroy,
    softStop= softStop,
}
_G.PrismESP = genv.__PrismESP -- alias pratique

print("[Prism:ESP] Player ESP chargé — " .. #Players:GetPlayers() .. " joueurs · toggle = RightCtrl")
