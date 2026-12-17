-- ═══════════════════════════════════════════
--  Prism · Rob Rush — Player ESP v5
--  v5 : ne touche plus jamais à l'instance d'une autre place (crash après téléport).
--  Rendu 100% GUI Roblox (Frames/TextLabels dans un ScreenGui) :
--  aucune dépendance à la Drawing API de l'exécuteur → pas de crash natif.
--  Config live via getgenv().PrismESPConfig (le panneau du hub écrit dedans).
-- ═══════════════════════════════════════════

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace        = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
local genv = (getgenv and getgenv()) or _G
local ESP_VERSION = 5
local SESSION_ID = tostring(game.PlaceId) .. ":" .. tostring(game.JobId)

-- ═══════════════ CONFIG ═══════════════
local DEFAULTS = {
    enabled      = true,
    toggleKey    = "RightControl",
    boxType      = "full",     -- "full" | "corner" | "off"
    boxFill      = false,
    boxFillAlpha = 0.75,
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
genv.PrismESPConfig = genv.PrismESPConfig or {}
local CFG = genv.PrismESPConfig
for k, v in pairs(DEFAULTS) do
    if CFG[k] == nil then CFG[k] = v end
end

local function c3(t) return Color3.fromRGB(t[1], t[2], t[3]) end
local function rainbowColor() return Color3.fromHSV((os.clock() * 0.2) % 1, 0.8, 1) end

-- ═══════════════ SCREENGUI DE RENDU ═══════════════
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
-- Instances < v5 (sans `session`) : leur GUI présente dans le DataModel ACTUEL
-- prouve qu'elles viennent de cette session (recherche sûre, objets courants).
local function guiExistsHere(name)
    for _, p in ipairs(guiParents()) do
        local found = false
        pcall(function() found = p:FindFirstChild(name) ~= nil end)
        if found then return true end
    end
    return false
end

-- ═══════════════ ARRÊT DE L'ANCIENNE INSTANCE ═══════════════
if genv.__PrismESP then
    local old = genv.__PrismESP
    genv.__PrismESP = nil
    local sameSession = (old.session == SESSION_ID)
        or (old.session == nil and guiExistsHere("PrismESP"))
    if sameSession then
        -- Les versions < 4 utilisaient Drawing : softStop coupe seulement leurs connexions
        if old.version == ESP_VERSION then pcall(old.destroy) else pcall(old.softStop) end
    else
        print("[Prism:ESP] instance d'une autre place ignorée (pas de nettoyage)")
    end
end

for _, p in ipairs(guiParents()) do
    pcall(function()
        local old = p:FindFirstChild("PrismESP")
        if old then old:Destroy() end
    end)
end

local espGui = Instance.new("ScreenGui")
espGui.Name = "PrismESP"
espGui.ResetOnSpawn = false
espGui.IgnoreGuiInset = true -- aligne l'origine GUI sur celle de WorldToViewportPoint
espGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
espGui.DisplayOrder = 2147483000 -- sous le hub, au-dessus du jeu
do
    local placed = false
    for _, p in ipairs(guiParents()) do
        if not placed then
            placed = pcall(function() espGui.Parent = p end) and espGui.Parent ~= nil
        end
    end
end

-- ═══════════════ PRIMITIVES GUI ═══════════════
local function newFrame(parent)
    local f = Instance.new("Frame")
    f.BorderSizePixel = 0
    f.BackgroundTransparency = 1
    f.Visible = false
    f.Parent = parent
    return f
end

-- Ligne = Frame tourné entre deux points
local function newLine(parent, thickness)
    local f = newFrame(parent)
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.BackgroundTransparency = 0
    f:SetAttribute("th", thickness or 1)
    return f
end
local function setLine(f, a, b, color)
    local d = b - a
    f.Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2)
    f.Size = UDim2.fromOffset(d.Magnitude, f:GetAttribute("th") or 1)
    f.Rotation = math.deg(math.atan2(d.Y, d.X))
    f.BackgroundColor3 = color
    f.Visible = true
end

-- Rectangle creux (contour via UIStroke)
local function newOutlineBox(parent, thickness, color, transp)
    local f = newFrame(parent)
    local s = Instance.new("UIStroke")
    s.Thickness = thickness
    s.Color = color
    s.Transparency = transp or 0
    s.LineJoinMode = Enum.LineJoinMode.Miter
    s.Parent = f
    return f, s
end

local function newText(parent, anchorY)
    local t = Instance.new("TextLabel")
    t.BackgroundTransparency = 1
    t.AnchorPoint = Vector2.new(0.5, anchorY)
    t.Size = UDim2.fromOffset(200, 16)
    t.Font = Enum.Font.GothamBold
    t.TextStrokeTransparency = 0.35
    t.TextStrokeColor3 = Color3.new(0, 0, 0)
    t.Visible = false
    t.Parent = parent
    return t
end

-- ═══════════════ SQUELETTE ═══════════════
local BONES_R15 = {
    {"Head","UpperTorso"}, {"UpperTorso","LowerTorso"},
    {"UpperTorso","LeftUpperArm"}, {"LeftUpperArm","LeftLowerArm"}, {"LeftLowerArm","LeftHand"},
    {"UpperTorso","RightUpperArm"}, {"RightUpperArm","RightLowerArm"}, {"RightLowerArm","RightHand"},
    {"LowerTorso","LeftUpperLeg"}, {"LeftUpperLeg","LeftLowerLeg"}, {"LeftLowerLeg","LeftFoot"},
    {"LowerTorso","RightUpperLeg"}, {"RightUpperLeg","RightLowerLeg"}, {"RightLowerLeg","RightFoot"},
}
local BONES_R6 = {
    {"Head","Torso"}, {"Torso","Left Arm"}, {"Torso","Right Arm"},
    {"Torso","Left Leg"}, {"Torso","Right Leg"},
}

-- ═══════════════ OBJET ESP PAR JOUEUR ═══════════════
-- Tout est rangé dans un "holder" : le détruire supprime tout d'un coup.
local function makeEspObject(plr)
    local holder = Instance.new("Folder")
    holder.Name = plr.Name
    holder.Parent = espGui

    local o = { holder = holder }
    o.boxOutline = newOutlineBox(holder, 3, Color3.new(0, 0, 0), 0.35)
    o.box, o.boxStroke = newOutlineBox(holder, 1, Color3.new(1, 1, 1), 0)
    o.name  = newText(holder, 1)
    o.dist  = newText(holder, 0)
    o.hpBg  = newFrame(holder)
    o.hpBg.BackgroundColor3 = Color3.new(0, 0, 0)
    o.hpFill = newFrame(holder)
    o.tracer = newLine(holder, 1)
    return o
end

-- Éléments créés à la demande (seulement si la feature est activée)
local function ensureCorners(o)
    if not o.corners then
        o.corners = {}
        for i = 1, 8 do o.corners[i] = newLine(o.holder, 2) end
    end
    return o.corners
end
local function ensureSkeleton(o)
    if not o.skeleton then
        o.skeleton = {}
        for i = 1, #BONES_R15 do o.skeleton[i] = newLine(o.holder, 1) end
    end
    return o.skeleton
end
local function ensureHead(o)
    if not o.head then
        local f, s = newOutlineBox(o.holder, 1.5, Color3.new(1, 1, 1), 0)
        f.AnchorPoint = Vector2.new(0.5, 0.5)
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(1, 0)
        c.Parent = f
        o.head, o.headStroke = f, s
    end
    return o.head
end

local function hideAll(o)
    for _, ch in ipairs(o.holder:GetChildren()) do
        if ch:IsA("GuiObject") then ch.Visible = false end
    end
end

-- ═══════════════ ÉTAT ═══════════════
local espObjects = {}
local connections = {}

local function addPlayer(plr)
    if plr == LocalPlayer or espObjects[plr] then return end
    espObjects[plr] = makeEspObject(plr)
end
local function removePlayer(plr)
    local o = espObjects[plr]
    if o then
        espObjects[plr] = nil
        pcall(function() o.holder:Destroy() end)
    end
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
    if CFG.tracerOrigin == "center" then
        return Vector2.new(viewport.X / 2, viewport.Y / 2)
    elseif CFG.tracerOrigin == "mouse" then
        return UserInputService:GetMouseLocation()
    end
    return Vector2.new(viewport.X / 2, viewport.Y)
end

local function finite(n) return n == n and n > -1e5 and n < 1e5 end

local function drawCorners(o, x, y, w, h, col)
    local c = ensureCorners(o)
    local len = math.min(w, h) * 0.28
    local pts = {
        {x,     y,      1,  1},
        {x + w, y,     -1,  1},
        {x,     y + h,  1, -1},
        {x + w, y + h, -1, -1},
    }
    local i = 1
    for _, p in ipairs(pts) do
        local px, py, sx, sy = p[1], p[2], p[3], p[4]
        setLine(c[i],     Vector2.new(px, py), Vector2.new(px + sx * len, py), col)
        setLine(c[i + 1], Vector2.new(px, py), Vector2.new(px, py + sy * len), col)
        i = i + 2
    end
end

local function drawSkeleton(o, char, cam, col)
    local lines = ensureSkeleton(o)
    local bones = char:FindFirstChild("UpperTorso") and BONES_R15 or BONES_R6
    local idx = 1
    for _, bone in ipairs(bones) do
        local p1 = char:FindFirstChild(bone[1])
        local p2 = char:FindFirstChild(bone[2])
        if p1 and p2 and p1:IsA("BasePart") and p2:IsA("BasePart") then
            local a = cam:WorldToViewportPoint(p1.Position)
            local b = cam:WorldToViewportPoint(p2.Position)
            if a.Z > 0 and b.Z > 0 then
                setLine(lines[idx], Vector2.new(a.X, a.Y), Vector2.new(b.X, b.Y), col)
                idx = idx + 1
            end
        end
    end
    for i = idx, #lines do lines[i].Visible = false end
end

-- ═══════════════ RENDU ═══════════════
local function renderPlayer(plr, o, cam, viewport, localTeam, localRoot)
    local char, root, hum = getCharacter(plr)
    if not char then hideAll(o); return end
    if CFG.teamCheck and localTeam and plr.Team == localTeam then hideAll(o); return end

    local rootPos, onScreen = cam:WorldToViewportPoint(root.Position)
    local dist = localRoot and (root.Position - localRoot.Position).Magnitude
                 or (cam.CFrame.Position - root.Position).Magnitude
    if not onScreen or rootPos.Z <= 0 or (CFG.maxDistance > 0 and dist > CFG.maxDistance) then
        hideAll(o); return
    end

    local top = cam:WorldToViewportPoint(root.Position + Vector3.new(0, 3, 0))
    local bot = cam:WorldToViewportPoint(root.Position - Vector3.new(0, 3, 0))
    local h = math.abs(top.Y - bot.Y)
    local w = h * 0.55
    local x = rootPos.X - w / 2
    local y = top.Y
    if not (finite(x) and finite(y) and finite(h)) or h < 1 then hideAll(o); return end

    local isTeam = localTeam ~= nil and plr.Team == localTeam
    local col = CFG.rainbow and rainbowColor() or c3(isTeam and CFG.colTeam or CFG.colEnemy)

    -- BOX
    local boxPos, boxSize = UDim2.fromOffset(x, y), UDim2.fromOffset(w, h)
    if CFG.boxType == "full" then
        o.boxOutline.Position, o.boxOutline.Size, o.boxOutline.Visible = boxPos, boxSize, true
        o.box.Position, o.box.Size, o.box.Visible = boxPos, boxSize, true
        o.boxStroke.Color = col
        if CFG.boxFill then
            o.box.BackgroundColor3 = col
            o.box.BackgroundTransparency = CFG.boxFillAlpha
        else
            o.box.BackgroundTransparency = 1
        end
    else
        o.boxOutline.Visible = false
        o.box.Visible = false
    end
    if CFG.boxType == "corner" then
        drawCorners(o, x, y, w, h, col)
    elseif o.corners then
        for _, l in ipairs(o.corners) do l.Visible = false end
    end

    -- TÊTE
    if CFG.headCircle then
        local head = char:FindFirstChild("Head")
        local hc = ensureHead(o)
        if head then
            local hp = cam:WorldToViewportPoint(head.Position)
            local r = math.max(4, w * 0.22)
            if hp.Z > 0 then
                hc.Position = UDim2.fromOffset(hp.X, hp.Y)
                hc.Size = UDim2.fromOffset(r * 2, r * 2)
                o.headStroke.Color = CFG.rainbow and col or c3(CFG.colHead)
                hc.Visible = true
            else
                hc.Visible = false
            end
        else
            hc.Visible = false
        end
    elseif o.head then
        o.head.Visible = false
    end

    -- SQUELETTE
    if CFG.skeleton then
        drawSkeleton(o, char, cam, CFG.rainbow and col or c3(CFG.colSkeleton))
    elseif o.skeleton then
        for _, l in ipairs(o.skeleton) do l.Visible = false end
    end

    -- NOM
    if CFG.name then
        o.name.Text = (plr.DisplayName ~= "" and plr.DisplayName) or plr.Name
        o.name.TextSize = CFG.textSize
        o.name.TextColor3 = c3(CFG.colName)
        o.name.Position = UDim2.fromOffset(rootPos.X, y - 3)
        o.name.Visible = true
    else
        o.name.Visible = false
    end

    -- DISTANCE
    if CFG.distance then
        o.dist.Text = string.format("%dm", math.floor(dist))
        o.dist.TextSize = math.max(10, CFG.textSize - 1)
        o.dist.TextColor3 = c3(CFG.colDistance)
        o.dist.Position = UDim2.fromOffset(rootPos.X, y + h + 3)
        o.dist.Visible = true
    else
        o.dist.Visible = false
    end

    -- BARRE DE VIE
    if CFG.healthBar then
        local ratio = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
        local fillH = math.max(1, h * ratio)
        o.hpBg.Position = UDim2.fromOffset(x - 6, y - 1)
        o.hpBg.Size = UDim2.fromOffset(3, h + 2)
        o.hpBg.BackgroundTransparency = 0.3
        o.hpBg.Visible = true
        o.hpFill.Position = UDim2.fromOffset(x - 5, y + (h - fillH))
        o.hpFill.Size = UDim2.fromOffset(1, fillH)
        o.hpFill.BackgroundColor3 = c3(CFG.healthLow):Lerp(c3(CFG.healthHigh), ratio)
        o.hpFill.BackgroundTransparency = 0
        o.hpFill.Visible = true
    else
        o.hpBg.Visible = false
        o.hpFill.Visible = false
    end

    -- TRACER
    if CFG.tracer then
        setLine(o.tracer, tracerFrom(viewport), Vector2.new(rootPos.X, y + h),
                CFG.rainbow and col or c3(CFG.colTracer))
    else
        o.tracer.Visible = false
    end
end

local function onRender()
    if not CFG.enabled then
        espGui.Enabled = false
        return
    end
    espGui.Enabled = true

    local cam = Workspace.CurrentCamera
    if not cam then return end
    local viewport = cam.ViewportSize
    local localTeam = LocalPlayer.Team
    local _, localRoot = getCharacter(LocalPlayer)

    for plr, o in pairs(espObjects) do
        if plr.Parent ~= Players then
            -- Joueur parti : on détruit tout de suite (pas de fantôme)
            removePlayer(plr)
        else
            local ok, err = pcall(renderPlayer, plr, o, cam, viewport, localTeam, localRoot)
            if not ok then
                hideAll(o)
                warn("[Prism:ESP] rendu " .. plr.Name .. " : " .. tostring(err))
            end
        end
    end
end

-- ═══════════════ CONNEXIONS ═══════════════
for _, plr in ipairs(Players:GetPlayers()) do addPlayer(plr) end
connections[#connections + 1] = Players.PlayerAdded:Connect(addPlayer)
connections[#connections + 1] = Players.PlayerRemoving:Connect(removePlayer)
connections[#connections + 1] = RunService.RenderStepped:Connect(onRender)
connections[#connections + 1] = UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    local ok, key = pcall(function() return Enum.KeyCode[CFG.toggleKey] end)
    if ok and input.KeyCode == key then
        CFG.enabled = not CFG.enabled
    end
end)

-- ═══════════════ CONTRÔLEUR ═══════════════
-- Destroy() sur des Instances Roblox est toujours sûr (pas de double-free possible).
local function destroy()
    CFG.enabled = false
    for _, c in ipairs(connections) do pcall(function() c:Disconnect() end) end
    connections = {}
    espObjects = {}
    pcall(function() espGui:Destroy() end)
end

genv.__PrismESP = {
    version  = ESP_VERSION,
    session  = SESSION_ID,
    config   = CFG,
    toggle   = function() CFG.enabled = not CFG.enabled end,
    set      = function(k, v) CFG[k] = v end,
    destroy  = destroy,
    softStop = destroy,
}
_G.PrismESP = genv.__PrismESP

print("[Prism:ESP] v" .. ESP_VERSION .. " (rendu GUI) chargé — " .. #Players:GetPlayers() .. " joueurs · toggle " .. tostring(CFG.toggleKey))
