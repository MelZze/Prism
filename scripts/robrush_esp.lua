-- ═══════════════════════════════════════════
--  Prism · Rob Rush — Player ESP (full custom)
--  Box (full/corner) · skeleton · head · tracer · healthbar · rainbow
--  Config live via getgenv().PrismESPConfig (le hub écrit dedans)
-- ═══════════════════════════════════════════

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace        = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local Camera      = Workspace.CurrentCamera

if not Drawing or not Drawing.new then
    warn("[Prism:ESP] Ton exécuteur ne supporte pas la Drawing API — ESP indisponible.")
    return
end

local genv = (getgenv and getgenv()) or _G
local SESSION = tostring(game.JobId)

-- ═══════════════ CONFIG (défauts, fusionnés avec getgenv) ═══════════════
local DEFAULTS = {
    enabled      = true,
    toggleKey    = "RightControl",

    boxType      = "full",     -- "full" | "corner" | "off"
    boxFill      = false,
    boxFillAlpha = 0.75,       -- transparence du remplissage (1 = invisible)

    skeleton     = false,
    headCircle   = false,

    name         = true,
    distance     = true,
    healthBar    = true,
    tracer       = false,
    tracerOrigin = "bottom",   -- "bottom" | "center" | "mouse"

    teamCheck    = false,
    maxDistance  = 1000,
    rainbow      = false,
    textSize     = 13,

    -- Couleurs {R,G,B}
    colEnemy     = {235, 90, 100},
    colTeam      = {90, 200, 130},
    colName      = {240, 240, 245},
    colDistance  = {170, 170, 185},
    colSkeleton  = {235, 235, 245},
    colTracer    = {235, 90, 100},
    colHead      = {235, 235, 245},
    healthHigh   = {90, 210, 130},
    healthLow    = {220, 90, 100},
}

-- Fusion : getgenv().PrismESPConfig prioritaire (persiste entre runs + le hub le modifie)
genv.PrismESPConfig = genv.PrismESPConfig or {}
local CFG = genv.PrismESPConfig
for k, v in pairs(DEFAULTS) do
    if CFG[k] == nil then CFG[k] = v end
end

-- ═══════════════ HELPERS COULEUR ═══════════════
local function c3(t) return Color3.fromRGB(t[1], t[2], t[3]) end
local function rainbowColor()
    return Color3.fromHSV((os.clock() * 0.2) % 1, 0.8, 1)
end
-- couleur d'un joueur (rainbow override, sinon team/enemy)
local function playerColor(isTeam)
    if CFG.rainbow then return rainbowColor() end
    return c3(isTeam and CFG.colTeam or CFG.colEnemy)
end

-- ═══════════════ NETTOYAGE ANCIENNE INSTANCE ═══════════════
-- Version du contrôleur : on n'appelle destroy() (qui supprime les Drawing) que
-- sur une instance de la MÊME version. Une version antérieure peut contenir le
-- bug de double-remove → on se rabat sur softStop (ne touche pas aux Drawing).
local ESP_VERSION = 3

if genv.__PrismESP then
    local old = genv.__PrismESP
    if old.session == SESSION and old.version == ESP_VERSION then
        pcall(old.destroy)
    else
        pcall(old.softStop)
    end
    genv.__PrismESP = nil
end

-- ═══════════════ FABRIQUE DE DRAWINGS ═══════════════
-- Registre de TOUT ce qui est créé dans cette session : filet de dernier recours
-- pour purger les orphelins qu'un suivi par joueur aurait ratés.
local registry = {}
local function track(d) registry[#registry+1] = d; return d end

local function newLine(th)
    local l = Drawing.new("Line"); l.Visible = false; l.Thickness = th or 1; l.Transparency = 1; return track(l)
end
local function newSquare(th)
    local s = Drawing.new("Square"); s.Visible = false; s.Thickness = th or 1; s.Filled = false; s.Transparency = 1; return track(s)
end
local function newText()
    local t = Drawing.new("Text"); t.Visible = false; t.Center = true; t.Outline = true; t.Size = CFG.textSize; t.Transparency = 1; return track(t)
end
local function newCircle(th)
    local c = Drawing.new("Circle"); c.Visible = false; c.Thickness = th or 1; c.Filled = false; c.Transparency = 1; return track(c)
end

-- Squelette : paires d'os (noms de parts). Détecté R6/R15 au rendu.
local BONES_R15 = {
    {"Head","UpperTorso"}, {"UpperTorso","LowerTorso"},
    {"UpperTorso","LeftUpperArm"}, {"LeftUpperArm","LeftLowerArm"}, {"LeftLowerArm","LeftHand"},
    {"UpperTorso","RightUpperArm"}, {"RightUpperArm","RightLowerArm"}, {"RightLowerArm","RightHand"},
    {"LowerTorso","LeftUpperLeg"}, {"LeftUpperLeg","LeftLowerLeg"}, {"LeftLowerLeg","LeftFoot"},
    {"LowerTorso","RightUpperLeg"}, {"RightUpperLeg","RightLowerLeg"}, {"RightLowerLeg","RightFoot"},
}
local BONES_R6 = {
    {"Head","Torso"},
    {"Torso","Left Arm"}, {"Torso","Right Arm"},
    {"Torso","Left Leg"}, {"Torso","Right Leg"},
}
local MAX_BONES = #BONES_R15

-- Création LAZY : on ne crée que l'essentiel au départ (8 objets/joueur).
-- Les corners (8) et le skeleton (14) ne sont créés QUE si la feature est activée,
-- sinon on sature la Drawing API sur un serveur plein → crash.
local function makeEspObject()
    return {
        boxFull   = newSquare(1),
        boxOutline= newSquare(3),
        name      = newText(),
        dist      = newText(),
        tracer    = newLine(1),
        hpBg      = newSquare(1),
        hpFill    = newSquare(1),
        head      = nil,         -- créé à la demande
        corners   = nil,         -- créés à la demande
        skeleton  = nil,         -- créés à la demande
    }
end

local function ensureHead(o)
    if not o.head then
        local ok, circle = pcall(newCircle, 1)
        if ok and circle then
            o.head = circle
        else
            CFG.headCircle = false -- exécuteur ne gère pas Circle : on désactive proprement
            return nil
        end
    end
    return o.head
end
local function ensureCorners(o)
    if not o.corners then
        o.corners = {}
        for i = 1, 8 do o.corners[i] = newLine(1) end
    end
    return o.corners
end
local function ensureSkeleton(o)
    if not o.skeleton then
        o.skeleton = {}
        for i = 1, MAX_BONES do o.skeleton[i] = newLine(1) end
    end
    return o.skeleton
end

local function hideAll(o)
    o.boxFull.Visible = false
    o.boxOutline.Visible = false
    o.name.Visible = false
    o.dist.Visible = false
    o.tracer.Visible = false
    o.hpBg.Visible = false
    o.hpFill.Visible = false
    if o.head then o.head.Visible = false end
    if o.corners then for _, l in ipairs(o.corners) do l.Visible = false end end
    if o.skeleton then for _, l in ipairs(o.skeleton) do l.Visible = false end end
end

-- Suppression par CLÉ explicite : ne pas se fier à type(d), car certains
-- exécuteurs implémentent les objets Drawing comme des tables (et non userdata),
-- ce qui faisait rater le :Remove() → objets fantômes figés à l'écran.
local LIST_KEYS = { corners = true, skeleton = true }

-- IDEMPOTENT : un objet Drawing ne doit JAMAIS être :Remove() deux fois.
-- Un double remove = use-after-free côté exécuteur → crash natif que pcall
-- ne peut pas rattraper. On mémorise donc ce qui a déjà été supprimé.
local removedSet = {}
local function removeDrawing(d)
    if not d or removedSet[d] then return end
    removedSet[d] = true
    pcall(function() d:Remove() end)
end

local function destroyEspObject(o)
    for key, d in pairs(o) do
        if LIST_KEYS[key] then
            if type(d) == "table" then
                for _, dd in ipairs(d) do removeDrawing(dd) end
            end
        else
            removeDrawing(d)
        end
    end
end

-- ═══════════════ ÉTAT ═══════════════
local espObjects = {}
local connections = {}

local function addPlayer(plr)
    if plr == LocalPlayer then return end
    if espObjects[plr] then return end
    espObjects[plr] = makeEspObject()
end
local function removePlayer(plr)
    local o = espObjects[plr]
    if o then destroyEspObject(o); espObjects[plr] = nil end
end

local function getCharacter(plr)
    local char = plr.Character
    if not char then return nil end
    local root = char:FindFirstChild("HumanoidRootPart")
    local hum  = char:FindFirstChildOfClass("Humanoid")
    if not root or not hum or hum.Health <= 0 then return nil end
    return char, root, hum
end

local function tracerFrom(viewport)
    if CFG.tracerOrigin == "center" then return Vector2.new(viewport.X / 2, viewport.Y / 2)
    elseif CFG.tracerOrigin == "mouse" then local m = UserInputService:GetMouseLocation(); return Vector2.new(m.X, m.Y)
    else return Vector2.new(viewport.X / 2, viewport.Y) end
end

-- Dessine le corner-box dans les 8 lignes (créées à la demande)
local function drawCorners(obj, x, y, w, h, col)
    ensureCorners(obj)
    local len = math.min(w, h) * 0.28
    local pts = {
        {x,     y,      1,0,  0,1},   -- haut-gauche
        {x+w,   y,     -1,0,  0,1},   -- haut-droit
        {x,     y+h,    1,0,  0,-1},  -- bas-gauche
        {x+w,   y+h,   -1,0,  0,-1},  -- bas-droit
    }
    local i = 1
    for _, p in ipairs(pts) do
        local cx, cy, hdx, hdy, vdx, vdy = p[1],p[2],p[3],p[4],p[5],p[6]
        local lh = obj.corners[i];   i = i + 1
        local lv = obj.corners[i];   i = i + 1
        lh.From = Vector2.new(cx, cy); lh.To = Vector2.new(cx + hdx*len, cy + hdy*len)
        lh.Color = col; lh.Visible = true
        lv.From = Vector2.new(cx, cy); lv.To = Vector2.new(cx + vdx*len, cy + vdy*len)
        lv.Color = col; lv.Visible = true
    end
end

-- Dessine le squelette (lignes créées à la demande)
local function drawSkeleton(obj, char, col)
    ensureSkeleton(obj)
    local isR15 = char:FindFirstChild("UpperTorso") ~= nil
    local bones = isR15 and BONES_R15 or BONES_R6
    local idx = 1
    for _, bone in ipairs(bones) do
        local p1 = char:FindFirstChild(bone[1])
        local p2 = char:FindFirstChild(bone[2])
        local line = obj.skeleton[idx]
        if p1 and p2 and line then
            local a, aOn = Camera:WorldToViewportPoint(p1.Position)
            local b, bOn = Camera:WorldToViewportPoint(p2.Position)
            if a.Z > 0 and b.Z > 0 then
                line.From = Vector2.new(a.X, a.Y)
                line.To   = Vector2.new(b.X, b.Y)
                line.Color = col
                line.Visible = true
            else
                line.Visible = false
            end
            idx = idx + 1
        end
    end
    for i = idx, MAX_BONES do obj.skeleton[i].Visible = false end
end

-- ═══════════════ BOUCLE DE RENDU ═══════════════
local function onRender()
    if not CFG.enabled then
        for _, o in pairs(espObjects) do hideAll(o) end
        return
    end
    Camera = Workspace.CurrentCamera
    local viewport = Camera.ViewportSize
    local localTeam = LocalPlayer.Team
    local _, localRoot = getCharacter(LocalPlayer)

    for plr, o in pairs(espObjects) do
        -- Filet de sécurité : si le joueur a quitté le serveur, on purge tout de
        -- suite (PlayerRemoving peut être raté ; sinon ses drawings restent figés).
        if plr.Parent ~= Players then
            destroyEspObject(o)
            espObjects[plr] = nil
            continue
        end

        local char, root, hum = getCharacter(plr)
        if not char then
            hideAll(o)
        elseif CFG.teamCheck and localTeam and plr.Team == localTeam then
            hideAll(o)
        else
            local rootPos, onScreen = Camera:WorldToViewportPoint(root.Position)
            local dist = localRoot and (root.Position - localRoot.Position).Magnitude
                         or (Camera.CFrame.Position - root.Position).Magnitude
            local tooFar = CFG.maxDistance > 0 and dist > CFG.maxDistance

            if not onScreen or rootPos.Z <= 0 or tooFar then
                hideAll(o)
            else
                local top = Camera:WorldToViewportPoint(root.Position + Vector3.new(0, 3, 0))
                local bot = Camera:WorldToViewportPoint(root.Position - Vector3.new(0, 3, 0))
                local h = math.abs(top.Y - bot.Y)
                local w = h * 0.55
                local x = rootPos.X - w / 2
                local y = top.Y
                local isTeam = localTeam and plr.Team == localTeam
                local col = playerColor(isTeam)

                hideAll(o)

                -- BOX
                if CFG.boxType == "full" then
                    o.boxOutline.Position = Vector2.new(x, y); o.boxOutline.Size = Vector2.new(w, h)
                    o.boxOutline.Color = Color3.new(0,0,0); o.boxOutline.Visible = true
                    o.boxFull.Position = Vector2.new(x, y); o.boxFull.Size = Vector2.new(w, h)
                    o.boxFull.Color = col; o.boxFull.Filled = false; o.boxFull.Visible = true
                    if CFG.boxFill then
                        -- Remplissage via le même square en Filled (2e passe impossible, on réutilise boxOutline)
                        o.boxOutline.Filled = true
                        o.boxOutline.Color = col
                        o.boxOutline.Transparency = CFG.boxFillAlpha
                        o.boxOutline.Thickness = 1
                    else
                        o.boxOutline.Filled = false
                        o.boxOutline.Transparency = 1
                        o.boxOutline.Color = Color3.new(0,0,0)
                        o.boxOutline.Thickness = 3
                    end
                elseif CFG.boxType == "corner" then
                    drawCorners(o, x, y, w, h, col)
                end

                -- HEAD CIRCLE
                if CFG.headCircle then
                    local headPart = char:FindFirstChild("Head")
                    if headPart then
                        local hp, hOn = Camera:WorldToViewportPoint(headPart.Position)
                        if hOn and hp.Z > 0 then
                            local hc = ensureHead(o)
                            if hc then
                                hc.Position = Vector2.new(hp.X, hp.Y)
                                hc.Radius = math.max(3, w * 0.22)
                                hc.Color = CFG.rainbow and col or c3(CFG.colHead)
                                hc.Visible = true
                            end
                        end
                    end
                end

                -- SKELETON
                if CFG.skeleton then
                    drawSkeleton(o, char, CFG.rainbow and col or c3(CFG.colSkeleton))
                end

                -- NAME
                if CFG.name then
                    o.name.Text = plr.DisplayName ~= "" and plr.DisplayName or plr.Name
                    o.name.Position = Vector2.new(rootPos.X, y - 16)
                    o.name.Color = c3(CFG.colName)
                    o.name.Size = CFG.textSize
                    o.name.Visible = true
                end

                -- DISTANCE
                if CFG.distance then
                    o.dist.Text = string.format("%dm", math.floor(dist))
                    o.dist.Position = Vector2.new(rootPos.X, y + h + 2)
                    o.dist.Color = c3(CFG.colDistance)
                    o.dist.Size = CFG.textSize
                    o.dist.Visible = true
                end

                -- HEALTHBAR
                if CFG.healthBar then
                    local ratio = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
                    local barX = x - 6
                    o.hpBg.Position = Vector2.new(barX - 1, y); o.hpBg.Size = Vector2.new(3, h)
                    o.hpBg.Color = Color3.new(0,0,0); o.hpBg.Filled = true; o.hpBg.Visible = true
                    local fillH = h * ratio
                    o.hpFill.Position = Vector2.new(barX, y + (h - fillH)); o.hpFill.Size = Vector2.new(1, fillH)
                    o.hpFill.Color = c3(CFG.healthLow):Lerp(c3(CFG.healthHigh), ratio)
                    o.hpFill.Filled = true; o.hpFill.Visible = true
                end

                -- TRACER
                if CFG.tracer then
                    o.tracer.From = tracerFrom(viewport)
                    o.tracer.To = Vector2.new(rootPos.X, y + h)
                    o.tracer.Color = CFG.rainbow and col or c3(CFG.colTracer)
                    o.tracer.Visible = true
                end
            end
        end
    end
end

-- ═══════════════ CONNEXIONS (pcall de sécurité) ═══════════════
local errCount = 0
local function safeRender()
    local ok, err = pcall(onRender)
    if not ok then
        errCount = errCount + 1
        if errCount <= 3 then warn("[Prism:ESP] erreur rendu:", err)
        elseif errCount == 4 then
            warn("[Prism:ESP] trop d'erreurs, ESP désactivé par sécurité")
            CFG.enabled = false
            for _, o in pairs(espObjects) do hideAll(o) end
        end
    end
end

for _, plr in ipairs(Players:GetPlayers()) do addPlayer(plr) end
connections[#connections+1] = Players.PlayerAdded:Connect(addPlayer)
connections[#connections+1] = Players.PlayerRemoving:Connect(removePlayer)
connections[#connections+1] = RunService.RenderStepped:Connect(safeRender)

connections[#connections+1] = UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode[CFG.toggleKey] then
        CFG.enabled = not CFG.enabled
    end
end)

-- ═══════════════ CONTRÔLEUR GLOBAL ═══════════════
local function softStop()
    CFG.enabled = false
    for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    connections = {}
    espObjects = {}
end
local function destroy()
    CFG.enabled = false
    for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    connections = {}
    espObjects = {}
    -- Le registre contient TOUS les Drawing de la session (y compris ceux des
    -- joueurs), donc une seule passe suffit. removeDrawing est idempotent.
    for _, d in ipairs(registry) do removeDrawing(d) end
    registry = {}
    removedSet = {} -- évite que le set grossisse indéfiniment
end

genv.__PrismESP = {
    session = SESSION,
    version = ESP_VERSION,
    config  = CFG,
    toggle  = function() CFG.enabled = not CFG.enabled end,
    set     = function(k, v) CFG[k] = v end,
    destroy = destroy,
    softStop= softStop,
}
_G.PrismESP = genv.__PrismESP

print("[Prism:ESP] Player ESP full-custom chargé — " .. #Players:GetPlayers() .. " joueurs")
