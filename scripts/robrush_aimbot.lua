-- ═══════════════════════════════════════════
--  Prism · Rob Rush — Aimbot v5
--  v5 : ne touche plus jamais à l'instance d'une autre place (crash après téléport).
--  v4 : diagnostic de ciblage (raisons de rejet loggées pendant l'activation).
--  v3 : chargement par étapes (print + courte pause) pour localiser le crash
--  natif dans les logs Roblox, qui s'écrivent en temps réel.
--  v2 : RenderStepped:Connect au lieu de BindToRenderStep (crash natif sur
--  l'exécuteur de kindmops ; l'ESP prouve que RenderStepped y est stable).
--  Visée caméra (pas de mousemoverel) : le rayon du curseur est amené sur la
--  cible en lacet/tangage, donc ça marche curseur libre, shift-lock ou 1re personne.
--  Config live via getgenv().PrismAimConfig (le panneau du hub écrit dedans).
-- ═══════════════════════════════════════════

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace        = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local genv = (getgenv and getgenv()) or _G
local AIM_VERSION = 5
local SESSION_ID = tostring(game.PlaceId) .. ":" .. tostring(game.JobId)

-- Repères de chargement dans un fichier (flush immédiat, contrairement aux logs
-- Roblox qui perdent les dernières lignes lors d'un crash natif).
local DEBUG_FILE = "prism_aim_debug.txt"
local function mark(stage, pause)
    print("[Prism:Aim] étape : " .. stage)
    pcall(function()
        local line = os.date("%H:%M:%S") .. " " .. stage .. "\n"
        if appendfile and isfile and isfile(DEBUG_FILE) then
            appendfile(DEBUG_FILE, line)
        elseif writefile then
            writefile(DEBUG_FILE, line)
        end
    end)
    -- Pause au chargement : la ligne est écrite dans le log avant l'étape suivante
    if pause then task.wait(0.3) end
end
pcall(function() if writefile then writefile(DEBUG_FILE, "") end end)
mark("start v" .. AIM_VERSION, true)

-- ═══════════════ CONFIG ═══════════════
-- Unités : fov = rayon en pixels (viewport) · maxDistance = studs (0 = illimité)
-- smoothing = constante de temps : "off" = instantané, sinon ~63 % de l'écart rattrapé en tau secondes
local DEFAULTS = {
    enabled      = true,            -- armé ; ne vise QUE pendant l'activation
    activation   = "hold",          -- "hold" (maintenir) | "toggle" (basculer)
    aimKey       = "MouseButton2",  -- nom Enum.UserInputType ou Enum.KeyCode
    toggleKey    = "RightAlt",      -- arme/désarme l'aimbot
    targetPart   = "head",          -- "head" | "torso"
    fov          = 120,
    showFov      = true,
    smoothing    = "medium",        -- "off" | "low" | "medium" | "high"
    wallCheck    = true,
    teamCheck    = true,            -- n'a d'effet que si le jeu utilise les Teams Roblox
    sticky       = true,            -- garde la cible tant qu'elle reste valide (FOV x1.5)
    maxDistance  = 1000,
    colFov       = {240, 240, 245},
    colLocked    = {235, 90, 100},
}
local SMOOTH_TAU = { off = 0, low = 0.03, medium = 0.08, high = 0.16 }
local PITCH_LIMIT = math.rad(80) -- même borne que la caméra Roblox par défaut

genv.PrismAimConfig = genv.PrismAimConfig or {}
local CFG = genv.PrismAimConfig
for k, v in pairs(DEFAULTS) do
    if CFG[k] == nil then CFG[k] = v end
end

local function c3(t) return Color3.fromRGB(t[1], t[2], t[3]) end

-- ═══════════════ CERCLE DE FOV ═══════════════
local function guiParents()
    local list = {}
    pcall(function()
        local h = (gethui and gethui()) or (get_hidden_gui and get_hidden_gui())
        if h then list[#list + 1] = h end
    end)
    pcall(function() list[#list + 1] = game:GetService("CoreGui") end)
    list[#list + 1] = LocalPlayer:WaitForChild("PlayerGui")
    return list
end

-- Identité de la session : un téléport (lobby → partie) crée un nouveau DataModel.
-- Certains exécuteurs gardent getgenv() d'une place à l'autre : le contrôleur de
-- l'ancienne place pointe alors vers des objets libérés, et les toucher fait
-- crasher le client. On ne nettoie donc qu'une instance de CETTE session.
local function guiExistsHere(name)
    for _, p in ipairs(guiParents()) do
        local found = false
        pcall(function() found = p:FindFirstChild(name) ~= nil end)
        if found then return true end
    end
    return false
end

-- ═══════════════ ARRÊT DE L'ANCIENNE INSTANCE ═══════════════
if genv.__PrismAim then
    local old = genv.__PrismAim
    genv.__PrismAim = nil
    if old.session == SESSION_ID or (old.session == nil and guiExistsHere("PrismAim")) then
        pcall(old.destroy)
    else
        print("[Prism:Aim] instance d'une autre place ignorée (pas de nettoyage)")
    end
end
mark("old instance stopped", true)

for _, p in ipairs(guiParents()) do
    pcall(function()
        local old = p:FindFirstChild("PrismAim")
        if old then old:Destroy() end
    end)
end

local aimGui = Instance.new("ScreenGui")
aimGui.Name = "PrismAim"
aimGui.ResetOnSpawn = false
aimGui.IgnoreGuiInset = true -- coordonnées = viewport (comme GetMouseLocation)
aimGui.DisplayOrder = 2147483000
do
    local placed = false
    for _, p in ipairs(guiParents()) do
        if not placed then
            placed = pcall(function() aimGui.Parent = p end) and aimGui.Parent ~= nil
        end
    end
end

mark("screengui parented", true)

local fovCircle = Instance.new("Frame")
fovCircle.AnchorPoint = Vector2.new(0.5, 0.5)
fovCircle.BackgroundTransparency = 1
fovCircle.BorderSizePixel = 0
fovCircle.Visible = false
fovCircle.Parent = aimGui
do
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(1, 0)
    c.Parent = fovCircle
end
local fovStroke = Instance.new("UIStroke")
fovStroke.Thickness = 1
fovStroke.Transparency = 0.35
fovStroke.Parent = fovCircle
mark("gui ready", true)

-- ═══════════════ ÉTAT ═══════════════
local connections = {}
local held = false      -- touche maintenue (mode hold)
local toggled = false   -- état du mode toggle
local target = nil      -- Player verrouillé
local lastWarn = 0

local function inputName(input)
    if input.UserInputType == Enum.UserInputType.Keyboard then
        return input.KeyCode.Name
    end
    return input.UserInputType.Name
end

local function isActive()
    if not CFG.enabled then return false end
    if CFG.activation == "toggle" then return toggled end
    return held
end

local function releaseAll()
    held, toggled, target = false, false, nil
end

-- ═══════════════ CIBLAGE ═══════════════
local function aliveCharacter(plr)
    local char = plr.Character
    if not char then return nil end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum or hum.Health <= 0 then return nil end
    return char, hum
end

local function aimPartOf(char)
    if CFG.targetPart == "torso" then
        return char:FindFirstChild("UpperTorso") or char:FindFirstChild("Torso")
            or char:FindFirstChild("HumanoidRootPart")
    end
    return char:FindFirstChild("Head") or char:FindFirstChild("HumanoidRootPart")
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true
mark("raycast params", true)

local function isVisible(cam, part, targetChar)
    local filter = { targetChar, cam }
    if LocalPlayer.Character then filter[#filter + 1] = LocalPlayer.Character end
    rayParams.FilterDescendantsInstances = filter
    local origin = cam.CFrame.Position
    return Workspace:Raycast(origin, part.Position - origin, rayParams) == nil
end

-- Renvoie la partie visée + distance écran au curseur, ou nil + raison du rejet
local function evaluate(plr, cam, mousePos, fovLimit)
    if plr == LocalPlayer or plr.Parent ~= Players then return nil, "self" end
    if CFG.teamCheck and LocalPlayer.Team ~= nil and plr.Team == LocalPlayer.Team then return nil, "team" end
    local char = aliveCharacter(plr)
    if not char then return nil, "dead/no_char" end
    local part = aimPartOf(char)
    if not part or not part:IsA("BasePart") then return nil, "no_part" end

    local camPos = cam.CFrame.Position
    if CFG.maxDistance > 0 and (part.Position - camPos).Magnitude > CFG.maxDistance then return nil, "distance" end

    local sp, onScreen = cam:WorldToViewportPoint(part.Position)
    if not onScreen or sp.Z <= 0 then return nil, "offscreen" end
    local screenDist = (Vector2.new(sp.X, sp.Y) - mousePos).Magnitude
    if screenDist > fovLimit then return nil, "fov" end
    if CFG.wallCheck and not isVisible(cam, part, char) then return nil, "wall" end
    return part, screenDist
end

-- ── Diagnostic : compte les rejets pendant l'activation, résumé toutes les 2 s ──
local diag = { counts = {}, frames = 0, last = 0, bestFov = math.huge }
local function diagReset()
    diag.counts, diag.frames, diag.bestFov = {}, 0, math.huge
end
local function diagFlush(force)
    if diag.frames == 0 then return end
    if not force and os.clock() - diag.last < 2 then return end
    diag.last = os.clock()
    local parts = {}
    for reason, n in pairs(diag.counts) do parts[#parts + 1] = reason .. "=" .. n end
    table.sort(parts)
    print(string.format("[Prism:Aim] diag %d frames sans cible · team locale=%s · joueurs=%d · rejets: %s · plus proche hors FOV=%s px",
        diag.frames, LocalPlayer.Team and LocalPlayer.Team.Name or "aucune", #Players:GetPlayers(),
        #parts > 0 and table.concat(parts, " ") or "aucun",
        diag.bestFov < math.huge and tostring(math.floor(diag.bestFov)) or "-"))
    diagReset()
end

local function pickTarget(cam, mousePos)
    if CFG.sticky and target then
        local part = evaluate(target, cam, mousePos, CFG.fov * 1.5)
        if part then return target, part end
    end
    local best, bestPart, bestDist = nil, nil, math.huge
    local rejects = {}
    for _, plr in ipairs(Players:GetPlayers()) do
        local part, d = evaluate(plr, cam, mousePos, CFG.fov)
        if part and d < bestDist then
            best, bestPart, bestDist = plr, part, d
        elseif not part and d ~= "self" then
            rejects[d] = (rejects[d] or 0) + 1
            if d == "fov" then
                -- distance écran du plus proche rejeté pour FOV (aide à régler le cercle)
                local ch = plr.Character
                local pp = ch and aimPartOf(ch)
                if pp then
                    local sp = cam:WorldToViewportPoint(pp.Position)
                    local sd = (Vector2.new(sp.X, sp.Y) - mousePos).Magnitude
                    if sd < diag.bestFov then diag.bestFov = sd end
                end
            end
        end
    end
    if not best then
        diag.frames = diag.frames + 1
        for r, n in pairs(rejects) do diag.counts[r] = (diag.counts[r] or 0) + n end
    end
    return best, bestPart
end

-- ═══════════════ VISÉE ═══════════════
-- Lacet/tangage d'une direction, convention CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
local function yawPitch(dir)
    local u = dir.Unit
    return math.atan2(-u.X, -u.Z), math.asin(math.clamp(u.Y, -1, 1))
end

local function wrapAngle(a)
    return (a + math.pi) % (2 * math.pi) - math.pi
end

local function aimAt(cam, part, mousePos, dt)
    local camCF = cam.CFrame
    local camPos = camCF.Position
    -- Écart angulaire entre le rayon du curseur et la direction de la cible.
    -- Boucle fermée : recalculé chaque frame, donc l'approximation additive converge.
    local mouseRay = cam:ViewportPointToRay(mousePos.X, mousePos.Y)
    local tYaw, tPitch = yawPitch(part.Position - camPos)
    local mYaw, mPitch = yawPitch(mouseRay.Direction)
    local dYaw, dPitch = wrapAngle(tYaw - mYaw), tPitch - mPitch

    local tau = SMOOTH_TAU[CFG.smoothing] or 0
    local alpha = tau > 0 and (1 - math.exp(-dt / tau)) or 1

    local cYaw, cPitch = yawPitch(camCF.LookVector)
    local newYaw = cYaw + dYaw * alpha
    local newPitch = math.clamp(cPitch + dPitch * alpha, -PITCH_LIMIT, PITCH_LIMIT)
    cam.CFrame = CFrame.new(camPos) * CFrame.Angles(0, newYaw, 0) * CFrame.Angles(newPitch, 0, 0)
end

-- ═══════════════ BOUCLE ═══════════════
local function step(dt)
    local cam = Workspace.CurrentCamera
    local mousePos = UserInputService:GetMouseLocation()

    -- Cercle de FOV
    local showCircle = CFG.enabled and CFG.showFov and cam ~= nil
    fovCircle.Visible = showCircle
    if showCircle then
        fovCircle.Position = UDim2.fromOffset(mousePos.X, mousePos.Y)
        fovCircle.Size = UDim2.fromOffset(CFG.fov * 2, CFG.fov * 2)
        fovStroke.Color = c3((target and isActive()) and CFG.colLocked or CFG.colFov)
    end

    if not cam or not isActive() then
        target = nil
        diagFlush(true)
        return
    end
    if not aliveCharacter(LocalPlayer) then
        target = nil
        diag.counts.local_dead = (diag.counts.local_dead or 0) + 1
        diag.frames = diag.frames + 1
        diagFlush(false)
        return
    end

    local plr, part = pickTarget(cam, mousePos)
    if plr ~= target and plr then
        print("[Prism:Aim] cible : " .. plr.Name .. " (" .. part.Name .. ")")
    end
    target = plr
    if part then aimAt(cam, part, mousePos, dt) end
    diagFlush(false)
end

-- La caméra classique Roblox recalcule sa direction à partir du LookVector courant :
-- la rotation écrite ici est conservée quel que soit l'ordre avec le module caméra.
local firstFrame, firstAim = true, true
connections[#connections + 1] = RunService.RenderStepped:Connect(function(dt)
    if firstFrame then firstFrame = false; mark("first frame") end
    if firstAim and target then firstAim = false; mark("first aim") end
    local ok, err = pcall(step, dt)
    if not ok then
        target = nil
        if os.clock() - lastWarn > 5 then
            lastWarn = os.clock()
            warn("[Prism:Aim] " .. tostring(err))
        end
    end
end)
mark("render loop connected", true)

-- ═══════════════ ENTRÉES ═══════════════
connections[#connections + 1] = UserInputService.InputBegan:Connect(function(input, gp)
    local name = inputName(input)
    if name == CFG.toggleKey and not gp then
        CFG.enabled = not CFG.enabled
        if not CFG.enabled then releaseAll() end
        return
    end
    if name ~= CFG.aimKey then return end
    -- Les touches clavier tapées dans un champ texte ne déclenchent rien
    if gp and input.UserInputType == Enum.UserInputType.Keyboard then return end
    if CFG.activation == "toggle" then
        toggled = not toggled
        if not toggled then target = nil end
    else
        held = true
    end
    print("[Prism:Aim] activation reçue (" .. name .. ", gameProcessed=" .. tostring(gp) .. ", armé=" .. tostring(CFG.enabled) .. ")")
end)

connections[#connections + 1] = UserInputService.InputEnded:Connect(function(input)
    if inputName(input) == CFG.aimKey then
        held = false
        if CFG.activation ~= "toggle" then target = nil end
    end
end)

-- Perte de focus : on relâche tout (InputEnded n'arrive pas toujours)
mark("input connected", true)
connections[#connections + 1] = UserInputService.WindowFocusReleased:Connect(releaseAll)
connections[#connections + 1] = LocalPlayer.CharacterRemoving:Connect(releaseAll)
mark("focus/character connected", true)

-- ═══════════════ CONTRÔLEUR ═══════════════
-- Ne touche pas à CFG.enabled : la config est partagée avec l'instance qui relance le script.
local function destroy()
    releaseAll()
    for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    connections = {}
    pcall(function() aimGui:Destroy() end)
end

genv.__PrismAim = {
    version = AIM_VERSION,
    session = SESSION_ID,
    config  = CFG,
    toggle  = function() CFG.enabled = not CFG.enabled; if not CFG.enabled then releaseAll() end end,
    set     = function(k, v) CFG[k] = v end,
    target  = function() return target end,
    destroy = destroy,
}
_G.PrismAim = genv.__PrismAim

mark("loaded", true)
print(string.format("[Prism:Aim] v%d chargé — %s %s · armer/désarmer %s",
    AIM_VERSION, CFG.activation == "toggle" and "basculer" or "maintenir", CFG.aimKey, CFG.toggleKey))
