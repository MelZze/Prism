-- ═══════════════════════════════════════════
--  Mon Hub - Voxel Black (Voksy style)
--  Refonte fluide : sidebar, animations, blur
-- ═══════════════════════════════════════════

local Players            = game:GetService("Players")
local UserInputService   = game:GetService("UserInputService")
local TweenService       = game:GetService("TweenService")
local RunService         = game:GetService("RunService")
local HttpService        = game:GetService("HttpService")
local Lighting           = game:GetService("Lighting")

local player             = Players.LocalPlayer
local playerGui          = player:WaitForChild("PlayerGui")
local coreGui            = game:GetService("CoreGui")

-- ═══════════════ CONFIG ═══════════════
local HUB_NAME  = "Prism"
local VERSION   = "2.0"
local DISCORD   = "https://discord.gg/tonserveur"

-- ═══════════════ ICÔNES (Roblox asset IDs) ═══════════════
-- Pour utiliser tes propres icônes :
--   1. Va sur create.roblox.com → Development Items → Decals → upload chaque image
--   2. Une fois approuvée, clique dessus, prends l'ID dans l'URL (/catalog/<ID>/...)
--   3. Mets rbxassetid://<ID> ici
-- Les IDs ci-dessous sont des placeholders publics qui marchent, remplace-les par les tiens.
local ICONS = {
    discord = "rbxassetid://129766892092914",
    key     = "rbxassetid://139361393292944",
    lock    = "rbxassetid://110211505121111",
}

-- ═══════════════ KEY SYSTEM ═══════════════
-- API : POST { key, userId } → { valid=true, scope="global"|<jeu>, duration="1d|1w|1m|6m|1y|alltime", expires_at }
local KEY_API  = "https://prism-keys.voksy-social-cloud.workers.dev/validate"
local STAT_API = "https://prism-keys.voksy-social-cloud.workers.dev/stat"

-- Table locale : utilisée si KEY_API est nil ou en fallback.
-- `user` = UserId Roblox autorisé (nil = n'importe qui peut utiliser la clé une fois).
-- `scope` = "global" (tout le hub) ou nom exact d'un jeu.
-- `duration` = "1d" | "1w" | "1m" | "6m" | "1y" | "alltime".
local LOCAL_KEYS = {
    ["GLOBAL-DAY-DEMO"]   = { user = nil, scope = "global",      duration = "1d" },
    ["GLOBAL-WEEK-DEMO"]  = { user = nil, scope = "global",      duration = "1w" },
    ["GLOBAL-VIP"]        = { user = nil, scope = "global",      duration = "alltime" },
    ["BF-DAY-DEMO"]       = { user = nil, scope = "Blox Fruits", duration = "1d" },
    ["BF-MONTH-DEMO"]     = { user = nil, scope = "Blox Fruits", duration = "1m" },
    ["MM2-WEEK-DEMO"]     = { user = nil, scope = "MM2",         duration = "1w" },
}

local DURATIONS = {
    ["1d"]      = { label = "1 jour",    seconds = 86400 },
    ["1w"]      = { label = "1 semaine", seconds = 604800 },
    ["1m"]      = { label = "1 mois",    seconds = 2592000 },
    ["6m"]      = { label = "6 mois",    seconds = 15552000 },
    ["1y"]      = { label = "1 an",      seconds = 31536000 },
    ["alltime"] = { label = "Lifetime",  seconds = math.huge },
}

local USER_ID       = tostring(player.UserId)
local STORAGE_FILE  = "prism_access_" .. USER_ID .. ".json"

-- HWID : anti-partage de compte
-- Essaie plusieurs APIs d'exécuteur, fallback sur ClientId Roblox (unique par install)
local function getHWID()
    local env = (getgenv and getgenv()) or _G
    local candidates = {
        function() return env.gethwid and env.gethwid() end,
        function() return gethwid and gethwid() end,
        function() return syn and syn.get_hwid and syn.get_hwid() end,
        function() return syn and syn.crypt and syn.crypt.hwid and syn.crypt.hwid() end,
        function() return fluxus and fluxus.gethwid and fluxus.gethwid() end,
        function() return identifyexecutor and game:GetService("RbxAnalyticsService"):GetClientId() end,
        function() return game:GetService("RbxAnalyticsService"):GetClientId() end,
    }
    for _, fn in ipairs(candidates) do
        local ok, val = pcall(fn)
        if ok and type(val) == "string" and val ~= "" then return val end
    end
    return "unknown"
end

local USER_HWID = getHWID()

-- État des accès de l'utilisateur
-- global : { key, expires, duration }
-- games  : { [nomJeu] = { key, expires, duration } }
local access = { global = nil, games = {} }

-- ═══════════════ PERSISTANCE (si executor supporte) ═══════════════
local function saveAccess()
    if not writefile then return end
    pcall(function()
        local data = { global = access.global, games = access.games }
        -- math.huge n'est pas JSON-serialisable
        local function sanitize(t)
            if not t then return nil end
            local c = {}
            for k, v in pairs(t) do c[k] = v end
            if c.expires == math.huge then c.expires = -1 end
            return c
        end
        data.global = sanitize(data.global)
        local sg = {}
        for k, v in pairs(data.games) do sg[k] = sanitize(v) end
        data.games = sg
        writefile(STORAGE_FILE, HttpService:JSONEncode(data))
    end)
end

local function loadAccess()
    if not (readfile and isfile) then return end
    pcall(function()
        if not isfile(STORAGE_FILE) then return end
        local raw = readfile(STORAGE_FILE)
        local data = HttpService:JSONDecode(raw)
        local function restore(t)
            if not t then return nil end
            if t.expires == -1 then t.expires = math.huge end
            return t
        end
        access.global = restore(data.global)
        access.games = {}
        for k, v in pairs(data.games or {}) do access.games[k] = restore(v) end
    end)
end

-- ═══════════════ VÉRIFS ACCÈS ═══════════════
local function stillValid(entry)
    if not entry then return false end
    if entry.expires == math.huge then return true end
    return entry.expires > os.time()
end

local function hasGlobal() return stillValid(access.global) end
local function hasGame(name)
    return hasGlobal() or stillValid(access.games[name])
end
local function hasAny()
    if hasGlobal() then return true end
    for _, e in pairs(access.games) do if stillValid(e) then return true end end
    return false
end

-- ═══════════════ HTTP HELPER (couvre tous les exécuteurs) ═══════════════
local function getHttpFunction()
    local env = (getgenv and getgenv()) or _G
    local candidates = {
        { "syn.request",       syn and syn.request },
        { "http.request",      http and http.request },
        { "fluxus.request",    fluxus and fluxus.request },
        { "getgenv.request",   env.request },
        { "getgenv.http_request", env.http_request },
        { "_G.request",        rawget(_G, "request") },
        { "_G.http_request",   rawget(_G, "http_request") },
    }
    for _, c in ipairs(candidates) do
        if type(c[2]) == "function" then return c[2], c[1] end
    end
    return nil, nil
end

local function httpPostJson(url, bodyTable)
    local body = HttpService:JSONEncode(bodyTable)
    local fn, fnName = getHttpFunction()
    if not fn then
        return nil, "no_http_function (ton exécuteur n'expose pas request)"
    end

    local ok, resp = pcall(fn, {
        Url     = url,
        Method  = "POST",
        Headers = { ["Content-Type"] = "application/json" },
        Body    = body,
    })
    if not ok then return nil, "http_exception (" .. fnName .. "): " .. tostring(resp) end
    if not resp then return nil, "no_response (" .. fnName .. ")" end

    local status = resp.StatusCode or resp.status_code or resp.Status or 0
    local rbody  = resp.Body or resp.body or ""
    if status < 200 or status >= 300 then
        return nil, "http_" .. tostring(status) .. ": " .. tostring(rbody):sub(1, 150)
    end

    local okJson, decoded = pcall(function() return HttpService:JSONDecode(rbody) end)
    if not okJson then return nil, "bad_json: " .. tostring(rbody):sub(1, 100) end
    return decoded
end

-- ═══════════════ SELF-TEST au démarrage (visible dans F9) ═══════════════
do
    local fn, fnName = getHttpFunction()
    if fn then
        print("[Prism:HTTP] fonction trouvée :", fnName)
    else
        warn("[Prism:HTTP] AUCUNE fonction HTTP trouvée. Ton exécuteur ne supporte pas request().")
    end
    print("[Prism:HTTP] UserId =", USER_ID, "· KEY_API =", KEY_API)
    print("[Prism:HWID] HWID =", USER_HWID:sub(1, 16) .. (USER_HWID:len() > 16 and "..." or ""))
end

-- ═══════════════ REVALIDATION BACKEND ═══════════════
-- Si le backend répond explicitement avec un de ces errors, on retire l'accès local.
-- Sinon (erreur réseau, timeout, etc.) on garde l'accès local (optimiste).
local HARD_INVALID = {
    revoked        = true,
    expired        = true,
    bound_to_other = true,
    invalid_key    = true,
    wrong_user     = true,
    wrong_hwid     = true,
}

local function checkEntryStillValid(entry)
    if not entry or not entry.key or not KEY_API then return true end
    local res, _ = httpPostJson(KEY_API, { key = entry.key, userId = USER_ID, hwid = USER_HWID })
    if res then
        if res.valid then return true end
        if HARD_INVALID[res.error] then return false end
    end
    return true
end

local function revalidateAllAccess()
    if not KEY_API then return false end
    local changed = false
    if access.global and not checkEntryStillValid(access.global) then
        warn("[Prism] Accès global révoqué/expiré côté serveur")
        access.global = nil
        changed = true
    end
    for name, entry in pairs(access.games) do
        if not checkEntryStillValid(entry) then
            warn("[Prism] Accès pour " .. name .. " révoqué/expiré côté serveur")
            access.games[name] = nil
            changed = true
        end
    end
    if changed then saveAccess() end
    return changed
end

-- ═══════════════ LOG D'EXÉCUTION (stats) ═══════════════
local function logStat(gameName, scriptName)
    if not STAT_API then return end
    local entry = access.global or access.games[gameName]
    if not entry or not entry.key then return end
    task.spawn(function()
        pcall(function()
            httpPostJson(STAT_API, {
                key    = entry.key,
                userId = USER_ID,
                script = (gameName or "?") .. " / " .. (scriptName or "?"),
            })
        end)
    end)
end

-- ═══════════════ VALIDATION D'UNE KEY ═══════════════
local function validateKey(key)
    key = (key or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if key == "" then return nil, "Clé vide" end

    -- API en ligne
    if KEY_API then
        local res, httpErr = httpPostJson(KEY_API, { key = key, userId = USER_ID, hwid = USER_HWID })
        if res then
            if res.valid then
                return {
                    scope      = res.scope,
                    duration   = res.duration,
                    expires_at = res.expires_at,
                }
            else
                return nil, "Backend: " .. tostring(res.error or "unknown")
            end
        else
            -- HTTP a échoué : on tente le fallback local mais on note l'erreur
            print("[Prism] HTTP erreur :", httpErr)
        end
    end

    -- Fallback local
    local entry = LOCAL_KEYS[key]
    if entry then
        if entry.user and tostring(entry.user) ~= USER_ID then
            return nil, "Clé liée à un autre utilisateur"
        end
        return { scope = entry.scope, duration = entry.duration }
    end

    return nil, "Clé invalide"
end

-- ═══════════════ ACCORDER L'ACCÈS ═══════════════
local function grantAccess(key, scope, duration, serverExpires)
    local expires
    if serverExpires ~= nil then
        -- Backend : utilise l'expiration qu'il a calculée (lifetime = -1 → math.huge)
        expires = (serverExpires == -1) and math.huge or serverExpires
    else
        local d = DURATIONS[duration] or DURATIONS["1d"]
        expires = d.seconds == math.huge and math.huge or (os.time() + d.seconds)
    end
    local entry = { key = key, expires = expires, duration = duration }
    if scope == "global" then
        access.global = entry
    else
        access.games[scope] = entry
    end
    saveAccess()
end

local function formatExpiry(entry)
    if not entry then return "—" end
    if entry.expires == math.huge then return "Lifetime" end
    local remaining = entry.expires - os.time()
    if remaining <= 0 then return "Expiré" end
    if remaining >= 86400 then return math.floor(remaining / 86400) .. "j restants"
    elseif remaining >= 3600 then return math.floor(remaining / 3600) .. "h restantes"
    else return math.floor(remaining / 60) .. "min restantes" end
end

-- Niveau d'expiration : "lifetime" | "ok" | "warn" (<24h) | "expired"
local WARN_THRESHOLD = 86400 -- 24h
local function expiryLevel(entry)
    if not entry then return "expired" end
    if entry.expires == math.huge then return "lifetime" end
    local remaining = entry.expires - os.time()
    if remaining <= 0 then return "expired" end
    if remaining <= WARN_THRESHOLD then return "warn" end
    return "ok"
end

loadAccess()

-- ═══════════════ REVALIDATION AUPRÈS DU BACKEND ═══════════════
-- La fonction revalidateAllAccess est définie plus bas (après httpPostJson)
-- et appelée au démarrage + toutes les 5 min dans la section INIT.

-- ═══════════════ PALETTE ═══════════════
local C = {
    bg       = Color3.fromRGB(10, 10, 12),
    bg2      = Color3.fromRGB(14, 14, 18),
    panel    = Color3.fromRGB(18, 18, 22),
    panel2   = Color3.fromRGB(22, 22, 28),
    card     = Color3.fromRGB(26, 26, 32),
    cardHov  = Color3.fromRGB(34, 34, 42),
    border   = Color3.fromRGB(40, 40, 50),
    borderLt = Color3.fromRGB(55, 55, 68),
    accent   = Color3.fromRGB(235, 235, 245),
    accent2  = Color3.fromRGB(170, 170, 185),
    text     = Color3.fromRGB(240, 240, 245),
    dim      = Color3.fromRGB(120, 120, 135),
    dim2     = Color3.fromRGB(80, 80, 95),
    green    = Color3.fromRGB(90, 210, 130),
    red      = Color3.fromRGB(220, 90, 100),
    orange   = Color3.fromRGB(230, 168, 90),
}

local TI_FAST = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local TI_MED  = TweenInfo.new(0.25, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local TI_SLOW = TweenInfo.new(0.45, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)

-- ═══════════════ GAMES + SCRIPTS ═══════════════
-- `pattern`  : motif 2x2 pour l'icône de l'onglet (0/1 par cellule)
-- `placeIds` : liste des PlaceId Roblox du jeu (pour auto-selection au lancement)
local GAMES = {
    { name = "Blox Fruits", pattern = {{1,0},{1,1}}, placeIds = { 2753915549, 4442272183, 7449423635 }, scripts = {
        { name = "Auto Farm",   desc = "Farm auto de mobs",    url = "https://raw.githubusercontent.com/MelZze/Prism/main/scripts/bf_autofarm.lua" },
        { name = "ESP Players", desc = "Voir les joueurs",     url = "https://raw.githubusercontent.com/MelZze/Prism/main/scripts/bf_esp.lua" },
    }},
    { name = "MM2",         pattern = {{1,1},{0,1}}, placeIds = { 142823291 }, scripts = {
        { name = "Auto Win",    desc = "Gagner automatiquement", url = "https://raw.githubusercontent.com/MelZze/Prism/main/scripts/mm2_autowin.lua" },
    }},
    { name = "Rob Rush",    pattern = {{0,1},{1,1}}, placeIds = { --[[ mets le PlaceId de Rob Rush ici ]] }, scripts = {
        { name = "Player ESP", desc = "Voir les joueurs à travers les murs", url = "https://raw.githubusercontent.com/MelZze/Prism/main/scripts/robrush_esp.lua", settings = "esp" },
    }},
}

-- Jeu par défaut (premier onglet) depuis qu'il n'y a plus de catégorie "Tous"
local DEFAULT_GAME = GAMES[1].name

-- Détection auto du jeu courant via game.PlaceId
local function detectCurrentGame()
    local pid = game.PlaceId
    for _, g in ipairs(GAMES) do
        if g.placeIds then
            for _, id in ipairs(g.placeIds) do
                if id == pid then return g.name end
            end
        end
    end
    return DEFAULT_GAME
end

-- ═══════════════ NETTOYAGE ═══════════════
for _, parent in ipairs({ playerGui, coreGui }) do
    for _, n in ipairs({ "MonHub", "Prism", "PrismHub" }) do
        local old = parent:FindFirstChild(n)
        if old then old:Destroy() end
    end
end

-- ═══════════════ FORWARD DECLARATIONS ═══════════════
-- Déclarées ici pour être accessibles dans tous les handlers plus bas
-- (sidebar, cards, dialogs). Les vraies définitions sont dans la 2e moitié du fichier.
local showKeyDialog, showKeyScreen, refreshAllLocks, render, showMyKeysDialog, showEspSettings

-- ═══════════════ HELPERS ═══════════════
local function tween(obj, info, props)
    local t = TweenService:Create(obj, info, props)
    t:Play()
    return t
end

local function corner(parent, r)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, r or 8)
    c.Parent = parent
    return c
end

local function stroke(parent, color, thick, trans)
    local s = Instance.new("UIStroke")
    s.Color = color or C.border
    s.Thickness = thick or 1
    s.Transparency = trans or 0
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = parent
    return s
end

local function padding(parent, px)
    local p = Instance.new("UIPadding")
    p.PaddingTop    = UDim.new(0, px)
    p.PaddingBottom = UDim.new(0, px)
    p.PaddingLeft   = UDim.new(0, px)
    p.PaddingRight  = UDim.new(0, px)
    p.Parent = parent
    return p
end

-- ═══════════════ ICÔNES (ImageLabel + fallback dessiné) ═══════════════
local ContentProvider = game:GetService("ContentProvider")

local function iconImageWithFallback(parent, assetId, color, sizePx, drawFallback)
    sizePx = sizePx or 18
    local img = Instance.new("ImageLabel")
    img.AnchorPoint = Vector2.new(0.5, 0.5)
    img.Position = UDim2.fromScale(0.5, 0.5)
    img.Size = UDim2.fromOffset(sizePx, sizePx)
    img.BackgroundTransparency = 1
    img.Image = assetId
    img.ImageColor3 = color or Color3.fromRGB(235, 235, 245)
    img.ScaleType = Enum.ScaleType.Fit
    img.Parent = parent

    task.spawn(function()
        local okPreload = pcall(function() ContentProvider:PreloadAsync({img}) end)
        task.wait(0.1)
        -- Si l'image a échoué à charger → fallback dessin
        if not img.IsLoaded then
            warn("[Prism:Icons] Asset ne charge pas:", assetId, "→ fallback dessin")
            img:Destroy()
            if drawFallback then drawFallback(parent, color) end
        end
    end)
    return img
end

-- iconKey / iconLock / iconDiscord fallbacks sont définis plus bas
local iconKey_img, iconLock_img, iconDiscord_img

-- ═══════════════ ICÔNES DESSINÉES (fallback, si tu préfères sans asset) ═══════════════
local function iconKey(parent, color)
    color = color or Color3.fromRGB(235, 235, 245)
    local c = Instance.new("Frame")
    c.AnchorPoint = Vector2.new(0.5, 0.5)
    c.Position = UDim2.fromScale(0.5, 0.5)
    c.Size = UDim2.fromOffset(18, 18)
    c.BackgroundTransparency = 1
    c.Parent = parent

    -- Anneau (tête de clé)
    local ring = Instance.new("Frame")
    ring.Position = UDim2.new(0, 0, 0.5, -4)
    ring.Size = UDim2.fromOffset(8, 8)
    ring.BackgroundColor3 = color
    ring.BorderSizePixel = 0
    ring.Parent = c
    local rc = Instance.new("UICorner"); rc.CornerRadius = UDim.new(1, 0); rc.Parent = ring
    local hole = Instance.new("Frame")
    hole.AnchorPoint = Vector2.new(0.5, 0.5)
    hole.Position = UDim2.fromScale(0.5, 0.5)
    hole.Size = UDim2.fromOffset(3, 3)
    hole.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
    hole.BackgroundTransparency = 1  -- montre le fond du parent
    hole.BorderSizePixel = 0
    hole.Parent = ring
    local hc = Instance.new("UICorner"); hc.CornerRadius = UDim.new(1, 0); hc.Parent = hole
    -- Masque le centre en superposant un cercle couleur parent
    local mask = Instance.new("Frame")
    mask.AnchorPoint = Vector2.new(0.5, 0.5)
    mask.Position = UDim2.fromScale(0.5, 0.5)
    mask.Size = UDim2.fromOffset(3, 3)
    mask.BackgroundColor3 = parent.BackgroundColor3 or Color3.fromRGB(18,18,22)
    mask.BorderSizePixel = 0
    mask.Parent = ring
    local mc = Instance.new("UICorner"); mc.CornerRadius = UDim.new(1, 0); mc.Parent = mask

    -- Tige
    local shaft = Instance.new("Frame")
    shaft.Position = UDim2.new(0, 8, 0.5, -2)
    shaft.Size = UDim2.fromOffset(10, 2)
    shaft.BackgroundColor3 = color
    shaft.BorderSizePixel = 0
    shaft.Parent = c
    -- Encoche
    local tooth = Instance.new("Frame")
    tooth.Position = UDim2.new(0, 14, 0.5, 0)
    tooth.Size = UDim2.fromOffset(2, 4)
    tooth.BackgroundColor3 = color
    tooth.BorderSizePixel = 0
    tooth.Parent = c
    return c
end

local function iconLock(parent, color)
    color = color or Color3.fromRGB(120, 120, 135)
    local c = Instance.new("Frame")
    c.AnchorPoint = Vector2.new(0.5, 0.5)
    c.Position = UDim2.fromScale(0.5, 0.5)
    c.Size = UDim2.fromOffset(14, 14)
    c.BackgroundTransparency = 1
    c.Parent = parent

    -- Corps (rectangle bas)
    local body = Instance.new("Frame")
    body.Position = UDim2.new(0, 0, 0, 6)
    body.Size = UDim2.fromOffset(14, 8)
    body.BackgroundColor3 = color
    body.BorderSizePixel = 0
    body.Parent = c
    local bc = Instance.new("UICorner"); bc.CornerRadius = UDim.new(0, 2); bc.Parent = body

    -- Arc (anse)
    local arcL = Instance.new("Frame")
    arcL.Position = UDim2.new(0, 2, 0, 0)
    arcL.Size = UDim2.fromOffset(2, 6)
    arcL.BackgroundColor3 = color
    arcL.BorderSizePixel = 0
    arcL.Parent = c
    local arcR = Instance.new("Frame")
    arcR.Position = UDim2.new(0, 10, 0, 0)
    arcR.Size = UDim2.fromOffset(2, 6)
    arcR.BackgroundColor3 = color
    arcR.BorderSizePixel = 0
    arcR.Parent = c
    local arcT = Instance.new("Frame")
    arcT.Position = UDim2.new(0, 2, 0, 0)
    arcT.Size = UDim2.fromOffset(10, 2)
    arcT.BackgroundColor3 = color
    arcT.BorderSizePixel = 0
    arcT.Parent = c
    return c
end

local function iconDiscord(parent, color)
    color = color or Color3.fromRGB(235, 235, 245)
    local c = Instance.new("Frame")
    c.AnchorPoint = Vector2.new(0.5, 0.5)
    c.Position = UDim2.fromScale(0.5, 0.5)
    c.Size = UDim2.fromOffset(20, 16)
    c.BackgroundTransparency = 1
    c.Parent = parent

    -- Corps du logo (forme bombée simplifiée)
    local body = Instance.new("Frame")
    body.AnchorPoint = Vector2.new(0.5, 0.5)
    body.Position = UDim2.fromScale(0.5, 0.5)
    body.Size = UDim2.fromOffset(18, 13)
    body.BackgroundColor3 = color
    body.BorderSizePixel = 0
    body.Parent = c
    local bc = Instance.new("UICorner"); bc.CornerRadius = UDim.new(0, 4); bc.Parent = body

    -- 2 yeux (noirs/fond)
    local eyeColor = Color3.fromRGB(14, 14, 18)
    local eyeL = Instance.new("Frame")
    eyeL.Position = UDim2.new(0.5, -5, 0.5, -1)
    eyeL.AnchorPoint = Vector2.new(0.5, 0.5)
    eyeL.Size = UDim2.fromOffset(3, 4)
    eyeL.BackgroundColor3 = eyeColor
    eyeL.BorderSizePixel = 0
    eyeL.Parent = c
    local ecL = Instance.new("UICorner"); ecL.CornerRadius = UDim.new(1, 0); ecL.Parent = eyeL

    local eyeR = Instance.new("Frame")
    eyeR.Position = UDim2.new(0.5, 3, 0.5, -1)
    eyeR.AnchorPoint = Vector2.new(0.5, 0.5)
    eyeR.Size = UDim2.fromOffset(3, 4)
    eyeR.BackgroundColor3 = eyeColor
    eyeR.BorderSizePixel = 0
    eyeR.Parent = c
    local ecR = Instance.new("UICorner"); ecR.CornerRadius = UDim.new(1, 0); ecR.Parent = eyeR

    -- Petites "cornes" bas (tentacules du logo)
    local hornL = Instance.new("Frame")
    hornL.Position = UDim2.new(0, 2, 1, -3)
    hornL.Size = UDim2.fromOffset(3, 3)
    hornL.BackgroundColor3 = color
    hornL.BorderSizePixel = 0
    hornL.Parent = c
    local hornR = Instance.new("Frame")
    hornR.Position = UDim2.new(1, -5, 1, -3)
    hornR.Size = UDim2.fromOffset(3, 3)
    hornR.BackgroundColor3 = color
    hornR.BorderSizePixel = 0
    hornR.Parent = c
    return c
end

local function iconPlus(parent, color)
    color = color or Color3.fromRGB(235, 235, 245)
    local c = Instance.new("Frame")
    c.AnchorPoint = Vector2.new(0.5, 0.5)
    c.Position = UDim2.fromScale(0.5, 0.5)
    c.Size = UDim2.fromOffset(14, 14)
    c.BackgroundTransparency = 1
    c.Parent = parent
    local h = Instance.new("Frame")
    h.AnchorPoint = Vector2.new(0.5, 0.5)
    h.Position = UDim2.fromScale(0.5, 0.5)
    h.Size = UDim2.fromOffset(14, 2)
    h.BackgroundColor3 = color
    h.BorderSizePixel = 0
    h.Parent = c
    local v = Instance.new("Frame")
    v.AnchorPoint = Vector2.new(0.5, 0.5)
    v.Position = UDim2.fromScale(0.5, 0.5)
    v.Size = UDim2.fromOffset(2, 14)
    v.BackgroundColor3 = color
    v.BorderSizePixel = 0
    v.Parent = c
    return c
end

-- Bindings des helpers image + fallback vers le dessin
iconKey_img     = function(parent, color) return iconImageWithFallback(parent, ICONS.key,     color, 18, iconKey) end
iconLock_img    = function(parent, color) return iconImageWithFallback(parent, ICONS.lock,    color, 14, iconLock) end
iconDiscord_img = function(parent, color) return iconImageWithFallback(parent, ICONS.discord, color, 20, iconDiscord) end

local function iconGame(parent, color, pattern)
    -- Petit 2x2 cube (indifférencié par défaut) ou motif pattern (2x2 bool)
    color = color or Color3.fromRGB(235, 235, 245)
    local c = Instance.new("Frame")
    c.AnchorPoint = Vector2.new(0.5, 0.5)
    c.Position = UDim2.fromScale(0.5, 0.5)
    c.Size = UDim2.fromOffset(12, 12)
    c.BackgroundTransparency = 1
    c.Parent = parent
    pattern = pattern or { {1,1}, {1,1} }
    for y = 1, 2 do
        for x = 1, 2 do
            if pattern[y][x] == 1 then
                local p = Instance.new("Frame")
                p.Position = UDim2.new(0, (x-1)*6, 0, (y-1)*6)
                p.Size = UDim2.fromOffset(5, 5)
                p.BackgroundColor3 = color
                p.BorderSizePixel = 0
                p.Parent = c
                local pc = Instance.new("UICorner"); pc.CornerRadius = UDim.new(0, 1); pc.Parent = p
            end
        end
    end
    return c
end

-- ═══════════════ GUI ROOT ═══════════════
local gui = Instance.new("ScreenGui")
gui.Name = "Prism"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.DisplayOrder = 2147483647 -- au-dessus de tout

-- Parent : prioriser gethui() (executor hidden UI), puis CoreGui, puis PlayerGui
local parented = false
pcall(function()
    local hui = (gethui and gethui()) or (get_hidden_gui and get_hidden_gui())
    if hui then gui.Parent = hui; parented = true end
end)
if not parented then
    local ok = pcall(function() gui.Parent = coreGui end)
    if not ok or not gui.Parent then gui.Parent = playerGui end
end
pcall(function() if syn and syn.protect_gui then syn.protect_gui(gui) end end)

-- ═══════════════ BLUR FOND ═══════════════
local blur = Instance.new("BlurEffect")
blur.Size = 0
blur.Parent = Lighting

-- ═══════════════ FENÊTRE PRINCIPALE ═══════════════
local main = Instance.new("Frame")
main.Name = "Main"
main.AnchorPoint = Vector2.new(0.5, 0.5)
main.Position = UDim2.new(0.5, 0, 0.5, 0)
main.Size = UDim2.fromOffset(640, 440)
main.BackgroundColor3 = C.bg
main.BorderSizePixel = 0
main.Parent = gui
corner(main, 12)
stroke(main, C.border, 1, 0.2)

-- Shadow : double stroke externe pour un halo discret sans asset
local shadowOuter = Instance.new("Frame")
shadowOuter.Name = "ShadowOuter"
shadowOuter.AnchorPoint = Vector2.new(0.5, 0.5)
shadowOuter.Position = UDim2.fromScale(0.5, 0.5)
shadowOuter.Size = UDim2.new(1, 6, 1, 6)
shadowOuter.BackgroundTransparency = 1
shadowOuter.ZIndex = 0
shadowOuter.Parent = main
corner(shadowOuter, 14)
local shStroke = Instance.new("UIStroke")
shStroke.Color = Color3.new(0, 0, 0)
shStroke.Thickness = 3
shStroke.Transparency = 0.75
shStroke.Parent = shadowOuter

-- ═══════════════ DRAG CUSTOM ═══════════════
local dragging, dragStart, startPos
local dragZone = Instance.new("Frame")
dragZone.Name = "DragZone"
dragZone.Size = UDim2.new(1, 0, 0, 52)
dragZone.BackgroundTransparency = 1
dragZone.ZIndex = 5
dragZone.Parent = main

dragZone.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
    or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPos = main.Position
    end
end)
dragZone.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
    or input.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end)
UserInputService.InputChanged:Connect(function(input)
    if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
    or input.UserInputType == Enum.UserInputType.Touch) then
        local d = input.Position - dragStart
        main.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + d.X,
            startPos.Y.Scale, startPos.Y.Offset + d.Y
        )
    end
end)

-- ═══════════════ SIDEBAR (gauche) ═══════════════
local sidebar = Instance.new("Frame")
sidebar.Name = "Sidebar"
sidebar.Position = UDim2.new(0, 0, 0, 0)
sidebar.Size = UDim2.new(0, 170, 1, 0)
sidebar.BackgroundColor3 = C.bg2
sidebar.BorderSizePixel = 0
sidebar.Parent = main
corner(sidebar, 12)

local sbMask = Instance.new("Frame")
sbMask.Size = UDim2.new(0, 14, 1, 0)
sbMask.Position = UDim2.new(1, -14, 0, 0)
sbMask.BackgroundColor3 = C.bg2
sbMask.BorderSizePixel = 0
sbMask.Parent = sidebar

local sbBorder = Instance.new("Frame")
sbBorder.Size = UDim2.new(0, 1, 1, -24)
sbBorder.Position = UDim2.new(1, 0, 0, 12)
sbBorder.BackgroundColor3 = C.border
sbBorder.BorderSizePixel = 0
sbBorder.BackgroundTransparency = 0.5
sbBorder.Parent = sidebar

-- Header sidebar (logo + nom)
local sbHeader = Instance.new("Frame")
sbHeader.Position = UDim2.new(0, 0, 0, 0)
sbHeader.Size = UDim2.new(1, 0, 0, 72)
sbHeader.BackgroundTransparency = 1
sbHeader.Parent = sidebar

local logo = Instance.new("Frame")
logo.Position = UDim2.new(0, 18, 0.5, -16)
logo.Size = UDim2.fromOffset(32, 32)
logo.BackgroundColor3 = C.accent
logo.BorderSizePixel = 0
logo.Parent = sbHeader
corner(logo, 8)

local logoInner = Instance.new("Frame")
logoInner.AnchorPoint = Vector2.new(0.5, 0.5)
logoInner.Position = UDim2.fromScale(0.5, 0.5)
logoInner.Size = UDim2.fromOffset(12, 12)
logoInner.BackgroundColor3 = C.bg
logoInner.BorderSizePixel = 0
logoInner.Parent = logo
corner(logoInner, 3)

local sbTitle = Instance.new("TextLabel")
sbTitle.BackgroundTransparency = 1
sbTitle.Position = UDim2.new(0, 60, 0, 16)
sbTitle.Size = UDim2.new(1, -70, 0, 18)
sbTitle.Text = HUB_NAME
sbTitle.TextColor3 = Color3.fromRGB(255, 255, 255)
sbTitle.Font = Enum.Font.GothamBold
sbTitle.TextSize = 15
sbTitle.TextXAlignment = Enum.TextXAlignment.Left
sbTitle.Parent = sbHeader

-- Dégradé violet → rose animé sur le nom Prism
local titleGradient = Instance.new("UIGradient")
titleGradient.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0.00, Color3.fromRGB(160,  80, 255)), -- violet
    ColorSequenceKeypoint.new(0.50, Color3.fromRGB(255, 100, 200)), -- rose
    ColorSequenceKeypoint.new(1.00, Color3.fromRGB(160,  80, 255)), -- violet
})
titleGradient.Rotation = 0
titleGradient.Parent = sbTitle

-- Animation : rotation continue du gradient
task.spawn(function()
    while sbTitle.Parent do
        local t = TweenService:Create(
            titleGradient,
            TweenInfo.new(3, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut),
            { Rotation = 360 }
        )
        titleGradient.Rotation = 0
        t:Play()
        t.Completed:Wait()
    end
end)

local sbVer = Instance.new("TextLabel")
sbVer.BackgroundTransparency = 1
sbVer.Position = UDim2.new(0, 60, 0, 36)
sbVer.Size = UDim2.new(1, -70, 0, 14)
sbVer.Text = "v" .. VERSION .. " · Voxel"
sbVer.TextColor3 = C.dim
sbVer.Font = Enum.Font.Gotham
sbVer.TextSize = 11
sbVer.TextXAlignment = Enum.TextXAlignment.Left
sbVer.Parent = sbHeader

local sbSep = Instance.new("Frame")
sbSep.Position = UDim2.new(0, 14, 0, 72)
sbSep.Size = UDim2.new(1, -28, 0, 1)
sbSep.BackgroundColor3 = C.border
sbSep.BorderSizePixel = 0
sbSep.BackgroundTransparency = 0.4
sbSep.Parent = sidebar

-- Liste onglets
local sbList = Instance.new("ScrollingFrame")
sbList.Position = UDim2.new(0, 10, 0, 86)
sbList.Size = UDim2.new(1, -20, 1, -210)
sbList.BackgroundTransparency = 1
sbList.BorderSizePixel = 0
sbList.ScrollBarThickness = 2
sbList.ScrollBarImageColor3 = C.border
sbList.CanvasSize = UDim2.new()
sbList.AutomaticCanvasSize = Enum.AutomaticSize.Y
sbList.Parent = sidebar

local sbLayout = Instance.new("UIListLayout")
sbLayout.Padding = UDim.new(0, 4)
sbLayout.SortOrder = Enum.SortOrder.LayoutOrder
sbLayout.Parent = sbList

-- Bouton "Mes clés" (au-dessus de Ajouter une clé)
local myKeysBtn = Instance.new("TextButton")
myKeysBtn.AnchorPoint = Vector2.new(0, 1)
myKeysBtn.Position = UDim2.new(0, 10, 1, -104)
myKeysBtn.Size = UDim2.new(1, -20, 0, 36)
myKeysBtn.BackgroundColor3 = C.panel
myKeysBtn.Text = ""
myKeysBtn.AutoButtonColor = false
myKeysBtn.BorderSizePixel = 0
myKeysBtn.Parent = sidebar
corner(myKeysBtn, 8)
local myKeysStroke = stroke(myKeysBtn, C.border, 1, 0.4)

local myKeysIcBox = Instance.new("Frame")
myKeysIcBox.BackgroundColor3 = myKeysBtn.BackgroundColor3
myKeysIcBox.BackgroundTransparency = 1
myKeysIcBox.Position = UDim2.new(0, 8, 0, 0)
myKeysIcBox.Size = UDim2.new(0, 28, 1, 0)
myKeysIcBox.Parent = myKeysBtn
iconKey_img(myKeysIcBox, C.accent)

local myKeysLbl = Instance.new("TextLabel")
myKeysLbl.BackgroundTransparency = 1
myKeysLbl.Position = UDim2.new(0, 36, 0, 0)
myKeysLbl.Size = UDim2.new(1, -46, 1, 0)
myKeysLbl.Text = "Mes clés"
myKeysLbl.TextColor3 = C.text
myKeysLbl.Font = Enum.Font.GothamSemibold
myKeysLbl.TextSize = 12
myKeysLbl.TextXAlignment = Enum.TextXAlignment.Left
myKeysLbl.Parent = myKeysBtn

myKeysBtn.MouseEnter:Connect(function()
    tween(myKeysBtn, TI_FAST, { BackgroundColor3 = C.cardHov })
    tween(myKeysStroke, TI_FAST, { Transparency = 0.1 })
end)
myKeysBtn.MouseLeave:Connect(function()
    tween(myKeysBtn, TI_FAST, { BackgroundColor3 = C.panel })
    tween(myKeysStroke, TI_FAST, { Transparency = 0.4 })
end)
myKeysBtn.MouseButton1Click:Connect(function() showMyKeysDialog() end)

-- Bouton "+ Ajouter une clé" (au-dessus du Discord)
local addKeyBtn = Instance.new("TextButton")
addKeyBtn.AnchorPoint = Vector2.new(0, 1)
addKeyBtn.Position = UDim2.new(0, 10, 1, -62)
addKeyBtn.Size = UDim2.new(1, -20, 0, 36)
addKeyBtn.BackgroundColor3 = C.panel
addKeyBtn.Text = ""
addKeyBtn.AutoButtonColor = false
addKeyBtn.BorderSizePixel = 0
addKeyBtn.Parent = sidebar
corner(addKeyBtn, 8)
local addKeyStroke = stroke(addKeyBtn, C.border, 1, 0.4)

local addPlusBox = Instance.new("Frame")
addPlusBox.BackgroundTransparency = 1
addPlusBox.Position = UDim2.new(0, 8, 0, 0)
addPlusBox.Size = UDim2.new(0, 28, 1, 0)
addPlusBox.Parent = addKeyBtn
iconPlus(addPlusBox, C.accent)

local addLbl = Instance.new("TextLabel")
addLbl.BackgroundTransparency = 1
addLbl.Position = UDim2.new(0, 36, 0, 0)
addLbl.Size = UDim2.new(1, -46, 1, 0)
addLbl.Text = "Ajouter une clé"
addLbl.TextColor3 = C.text
addLbl.Font = Enum.Font.GothamSemibold
addLbl.TextSize = 12
addLbl.TextXAlignment = Enum.TextXAlignment.Left
addLbl.Parent = addKeyBtn

addKeyBtn.MouseEnter:Connect(function()
    tween(addKeyBtn, TI_FAST, { BackgroundColor3 = C.cardHov })
    tween(addKeyStroke, TI_FAST, { Transparency = 0.1 })
end)
addKeyBtn.MouseLeave:Connect(function()
    tween(addKeyBtn, TI_FAST, { BackgroundColor3 = C.panel })
    tween(addKeyStroke, TI_FAST, { Transparency = 0.4 })
end)

-- Footer sidebar (Discord)
local sbFooter = Instance.new("Frame")
sbFooter.AnchorPoint = Vector2.new(0, 1)
sbFooter.Position = UDim2.new(0, 10, 1, -10)
sbFooter.Size = UDim2.new(1, -20, 0, 44)
sbFooter.BackgroundColor3 = C.panel
sbFooter.BorderSizePixel = 0
sbFooter.Parent = sidebar
corner(sbFooter, 8)
stroke(sbFooter, C.border, 1, 0.4)

local discordBtn = Instance.new("TextButton")
discordBtn.BackgroundTransparency = 1
discordBtn.Size = UDim2.new(1, 0, 1, 0)
discordBtn.Text = ""
discordBtn.Parent = sbFooter

local dcIconBox = Instance.new("Frame")
dcIconBox.BackgroundTransparency = 1
dcIconBox.Position = UDim2.new(0, 8, 0, 0)
dcIconBox.Size = UDim2.new(0, 28, 1, 0)
dcIconBox.Parent = discordBtn
iconDiscord_img(dcIconBox, Color3.fromRGB(135, 145, 240))  -- violet Discord

local dcLbl = Instance.new("TextLabel")
dcLbl.BackgroundTransparency = 1
dcLbl.Position = UDim2.new(0, 40, 0, 4)
dcLbl.Size = UDim2.new(1, -50, 0, 16)
dcLbl.Text = "Discord"
dcLbl.TextColor3 = C.text
dcLbl.Font = Enum.Font.GothamBold
dcLbl.TextSize = 12
dcLbl.TextXAlignment = Enum.TextXAlignment.Left
dcLbl.Parent = discordBtn

local dcSub = Instance.new("TextLabel")
dcSub.BackgroundTransparency = 1
dcSub.Position = UDim2.new(0, 40, 0, 22)
dcSub.Size = UDim2.new(1, -50, 0, 14)
dcSub.Text = "Copier le lien"
dcSub.TextColor3 = C.dim
dcSub.Font = Enum.Font.Gotham
dcSub.TextSize = 10
dcSub.TextXAlignment = Enum.TextXAlignment.Left
dcSub.Parent = discordBtn

discordBtn.MouseEnter:Connect(function()
    tween(sbFooter, TI_FAST, { BackgroundColor3 = C.cardHov })
end)
discordBtn.MouseLeave:Connect(function()
    tween(sbFooter, TI_FAST, { BackgroundColor3 = C.panel })
end)
discordBtn.MouseButton1Click:Connect(function()
    pcall(function() setclipboard(DISCORD) end)
    dcSub.Text = "Copié !"
    task.delay(1.5, function()
        if dcSub and dcSub.Parent then dcSub.Text = "Copier le lien" end
    end)
end)

-- ═══════════════ ZONE DROITE (content) ═══════════════
local right = Instance.new("Frame")
right.Name = "Right"
right.Position = UDim2.new(0, 170, 0, 0)
right.Size = UDim2.new(1, -170, 1, 0)
right.BackgroundTransparency = 1
right.Parent = main

-- Top bar (titre page + fermer)
local topBar = Instance.new("Frame")
topBar.Position = UDim2.new(0, 0, 0, 0)
topBar.Size = UDim2.new(1, 0, 0, 56)
topBar.BackgroundTransparency = 1
topBar.Parent = right

local pageTitle = Instance.new("TextLabel")
pageTitle.BackgroundTransparency = 1
pageTitle.Position = UDim2.new(0, 20, 0, 14)
pageTitle.Size = UDim2.new(1, -120, 0, 20)
pageTitle.Text = DEFAULT_GAME
pageTitle.TextColor3 = C.text
pageTitle.Font = Enum.Font.GothamBold
pageTitle.TextSize = 18
pageTitle.TextXAlignment = Enum.TextXAlignment.Left
pageTitle.Parent = topBar

local pageSub = Instance.new("TextLabel")
pageSub.BackgroundTransparency = 1
pageSub.Position = UDim2.new(0, 20, 0, 34)
pageSub.Size = UDim2.new(1, -120, 0, 14)
pageSub.Text = "0 scripts"
pageSub.TextColor3 = C.dim
pageSub.Font = Enum.Font.Gotham
pageSub.TextSize = 11
pageSub.TextXAlignment = Enum.TextXAlignment.Left
pageSub.Parent = topBar

-- Bouton minimiser
local minBtn = Instance.new("TextButton")
minBtn.AnchorPoint = Vector2.new(1, 0.5)
minBtn.Position = UDim2.new(1, -54, 0.5, 0)
minBtn.Size = UDim2.fromOffset(28, 28)
minBtn.BackgroundColor3 = C.panel
minBtn.Text = "–"
minBtn.TextColor3 = C.dim
minBtn.Font = Enum.Font.GothamBold
minBtn.TextSize = 16
minBtn.BorderSizePixel = 0
minBtn.AutoButtonColor = false
minBtn.Parent = topBar
corner(minBtn, 6)

-- Bouton fermer
local closeBtn = Instance.new("TextButton")
closeBtn.AnchorPoint = Vector2.new(1, 0.5)
closeBtn.Position = UDim2.new(1, -20, 0.5, 0)
closeBtn.Size = UDim2.fromOffset(28, 28)
closeBtn.BackgroundColor3 = C.panel
closeBtn.Text = "X"
closeBtn.TextColor3 = C.dim
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 12
closeBtn.BorderSizePixel = 0
closeBtn.AutoButtonColor = false
closeBtn.Parent = topBar
corner(closeBtn, 6)

for _, btn in ipairs({ minBtn, closeBtn }) do
    local hoverCol = btn == closeBtn and C.red or C.cardHov
    btn.MouseEnter:Connect(function()
        tween(btn, TI_FAST, { BackgroundColor3 = hoverCol })
        tween(btn, TI_FAST, { TextColor3 = C.text })
    end)
    btn.MouseLeave:Connect(function()
        tween(btn, TI_FAST, { BackgroundColor3 = C.panel })
        tween(btn, TI_FAST, { TextColor3 = C.dim })
    end)
end

-- ═══════════════ BARRE DE RECHERCHE ═══════════════
local searchBar = Instance.new("Frame")
searchBar.Position = UDim2.new(0, 20, 0, 60)
searchBar.Size = UDim2.new(1, -40, 0, 38)
searchBar.BackgroundColor3 = C.panel
searchBar.BorderSizePixel = 0
searchBar.Parent = right
corner(searchBar, 8)
local searchStroke = stroke(searchBar, C.border, 1, 0.4)

local searchIcon = Instance.new("TextLabel")
searchIcon.BackgroundTransparency = 1
searchIcon.Position = UDim2.new(0, 14, 0, 0)
searchIcon.Size = UDim2.new(0, 20, 1, 0)
searchIcon.Text = "Q"
searchIcon.TextColor3 = C.dim
searchIcon.Font = Enum.Font.GothamBold
searchIcon.TextSize = 13
searchIcon.Parent = searchBar

local searchBox = Instance.new("TextBox")
searchBox.BackgroundTransparency = 1
searchBox.Position = UDim2.new(0, 40, 0, 0)
searchBox.Size = UDim2.new(1, -52, 1, 0)
searchBox.Text = ""
searchBox.PlaceholderText = "Rechercher un script..."
searchBox.TextColor3 = C.text
searchBox.PlaceholderColor3 = C.dim
searchBox.Font = Enum.Font.Gotham
searchBox.TextSize = 13
searchBox.TextXAlignment = Enum.TextXAlignment.Left
searchBox.ClearTextOnFocus = false
searchBox.Parent = searchBar

searchBox.Focused:Connect(function()
    tween(searchStroke, TI_FAST, { Color = C.borderLt, Transparency = 0 })
end)
searchBox.FocusLost:Connect(function()
    tween(searchStroke, TI_FAST, { Color = C.border, Transparency = 0.4 })
end)

-- ═══════════════ CONTENU (cards) ═══════════════
local content = Instance.new("ScrollingFrame")
content.Position = UDim2.new(0, 20, 0, 110)
content.Size = UDim2.new(1, -40, 1, -125)
content.BackgroundTransparency = 1
content.BorderSizePixel = 0
content.ScrollBarThickness = 3
content.ScrollBarImageColor3 = C.border
content.CanvasSize = UDim2.new()
content.AutomaticCanvasSize = Enum.AutomaticSize.Y
content.ScrollingDirection = Enum.ScrollingDirection.Y
content.Parent = right

local contentLayout = Instance.new("UIListLayout")
contentLayout.Padding = UDim.new(0, 8)
contentLayout.SortOrder = Enum.SortOrder.LayoutOrder
contentLayout.Parent = content

local contentPad = Instance.new("UIPadding")
contentPad.PaddingBottom = UDim.new(0, 10)
contentPad.PaddingRight = UDim.new(0, 4)
contentPad.Parent = content

-- ═══════════════ BOUTON ROUVRIR (flottant + draggable) ═══════════════
local reopen = Instance.new("TextButton")
reopen.AnchorPoint = Vector2.new(0, 0)
reopen.Position = UDim2.new(0, 20, 0, 20)
reopen.Size = UDim2.fromOffset(48, 48)
reopen.BackgroundColor3 = C.bg
reopen.Text = ""
reopen.Visible = false
reopen.BorderSizePixel = 0
reopen.AutoButtonColor = false
reopen.Active = true
reopen.Parent = gui
corner(reopen, 12)
local reStroke = stroke(reopen, C.border, 1, 0.2)

local reIcon = Instance.new("Frame")
reIcon.AnchorPoint = Vector2.new(0.5, 0.5)
reIcon.Position = UDim2.fromScale(0.5, 0.5)
reIcon.Size = UDim2.fromOffset(22, 22)
reIcon.BackgroundColor3 = C.accent
reIcon.BorderSizePixel = 0
reIcon.Parent = reopen
corner(reIcon, 6)

local reIconIn = Instance.new("Frame")
reIconIn.AnchorPoint = Vector2.new(0.5, 0.5)
reIconIn.Position = UDim2.fromScale(0.5, 0.5)
reIconIn.Size = UDim2.fromOffset(9, 9)
reIconIn.BackgroundColor3 = C.bg
reIconIn.BorderSizePixel = 0
reIconIn.Parent = reIcon
corner(reIconIn, 2)

-- Dégradé violet → rose animé sur le cube du bouton rouvrir
local reGradient = Instance.new("UIGradient")
reGradient.Color = ColorSequence.new({
    ColorSequenceKeypoint.new(0.00, Color3.fromRGB(160,  80, 255)),
    ColorSequenceKeypoint.new(0.50, Color3.fromRGB(255, 100, 200)),
    ColorSequenceKeypoint.new(1.00, Color3.fromRGB(160,  80, 255)),
})
reGradient.Rotation = 0
reGradient.Parent = reIcon
task.spawn(function()
    while reIcon.Parent do
        local t = TweenService:Create(reGradient,
            TweenInfo.new(3, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut),
            { Rotation = 360 })
        reGradient.Rotation = 0
        t:Play()
        t.Completed:Wait()
    end
end)

reopen.MouseEnter:Connect(function()
    tween(reopen, TI_FAST, { BackgroundColor3 = C.cardHov, Size = UDim2.fromOffset(52, 52) })
    tween(reStroke, TI_FAST, { Transparency = 0 })
end)
reopen.MouseLeave:Connect(function()
    tween(reopen, TI_FAST, { BackgroundColor3 = C.bg, Size = UDim2.fromOffset(48, 48) })
    tween(reStroke, TI_FAST, { Transparency = 0.2 })
end)

-- Drag du bouton rouvrir
do
    local dragging2, dragStart2, startPos2 = false, nil, nil
    reopen:SetAttribute("_didDrag", false)

    reopen.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
            dragging2 = true
            dragStart2 = input.Position
            startPos2 = reopen.Position
            reopen:SetAttribute("_didDrag", false)
        end
    end)
    reopen.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
        or input.UserInputType == Enum.UserInputType.Touch then
            dragging2 = false
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging2 and (input.UserInputType == Enum.UserInputType.MouseMovement
        or input.UserInputType == Enum.UserInputType.Touch) then
            local d = input.Position - dragStart2
            if d.Magnitude > 4 then reopen:SetAttribute("_didDrag", true) end
            reopen.Position = UDim2.new(
                startPos2.X.Scale, startPos2.X.Offset + d.X,
                startPos2.Y.Scale, startPos2.Y.Offset + d.Y
            )
        end
    end)
end

-- ═══════════════ TOASTS (notifications bas-droite) ═══════════════
local toastHolder = Instance.new("Frame")
toastHolder.Name = "Toasts"
toastHolder.AnchorPoint = Vector2.new(1, 1)
toastHolder.Position = UDim2.new(1, -16, 1, -16)
toastHolder.Size = UDim2.new(0, 300, 1, -32)
toastHolder.BackgroundTransparency = 1
toastHolder.Parent = gui

local toastLayout = Instance.new("UIListLayout")
toastLayout.VerticalAlignment = Enum.VerticalAlignment.Bottom
toastLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
toastLayout.Padding = UDim.new(0, 8)
toastLayout.SortOrder = Enum.SortOrder.LayoutOrder
toastLayout.Parent = toastHolder

local toastOrder = 0
local function showToast(title, body, accentColor, duration)
    accentColor = accentColor or C.accent
    duration = duration or 4
    toastOrder = toastOrder + 1

    local toast = Instance.new("Frame")
    toast.Size = UDim2.new(1, 0, 0, 56)
    toast.BackgroundColor3 = C.panel
    toast.BorderSizePixel = 0
    toast.LayoutOrder = toastOrder
    toast.BackgroundTransparency = 1
    toast.Parent = toastHolder
    corner(toast, 8)
    local ts = stroke(toast, C.border, 1, 0.3)

    -- Barre accent à gauche
    local bar = Instance.new("Frame")
    bar.Position = UDim2.new(0, 0, 0, 8)
    bar.Size = UDim2.fromOffset(3, 40)
    bar.BackgroundColor3 = accentColor
    bar.BorderSizePixel = 0
    bar.BackgroundTransparency = 1
    bar.Parent = toast
    corner(bar, 2)

    local titleLbl = Instance.new("TextLabel")
    titleLbl.BackgroundTransparency = 1
    titleLbl.Position = UDim2.new(0, 14, 0, 10)
    titleLbl.Size = UDim2.new(1, -24, 0, 16)
    titleLbl.Text = title
    titleLbl.TextColor3 = C.text
    titleLbl.TextTransparency = 1
    titleLbl.Font = Enum.Font.GothamBold
    titleLbl.TextSize = 13
    titleLbl.TextXAlignment = Enum.TextXAlignment.Left
    titleLbl.Parent = toast

    local bodyLbl = Instance.new("TextLabel")
    bodyLbl.BackgroundTransparency = 1
    bodyLbl.Position = UDim2.new(0, 14, 0, 28)
    bodyLbl.Size = UDim2.new(1, -24, 0, 18)
    bodyLbl.Text = body or ""
    bodyLbl.TextColor3 = C.dim
    bodyLbl.TextTransparency = 1
    bodyLbl.Font = Enum.Font.Gotham
    bodyLbl.TextSize = 11
    bodyLbl.TextXAlignment = Enum.TextXAlignment.Left
    bodyLbl.TextWrapped = true
    bodyLbl.Parent = toast

    -- Entrée (slide + fade)
    toast.Position = UDim2.new(1, 0, 0, 0)
    tween(toast, TI_MED, { BackgroundTransparency = 0 })
    tween(ts, TI_MED, { Transparency = 0.3 })
    tween(bar, TI_MED, { BackgroundTransparency = 0 })
    tween(titleLbl, TI_MED, { TextTransparency = 0 })
    tween(bodyLbl, TI_MED, { TextTransparency = 0 })

    task.delay(duration, function()
        if not toast.Parent then return end
        tween(toast, TI_MED, { BackgroundTransparency = 1 })
        tween(ts, TI_MED, { Transparency = 1 })
        tween(bar, TI_MED, { BackgroundTransparency = 1 })
        tween(titleLbl, TI_MED, { TextTransparency = 1 })
        tween(bodyLbl, TI_MED, { TextTransparency = 1 })
        task.wait(0.3)
        toast:Destroy()
    end)
end

-- ═══════════════ ÉTAT ═══════════════
local currentGame = DEFAULT_GAME
local searchQuery = ""
local keySaved    = false
local tabButtons  = {}


-- ═══════════════ CARD SCRIPT ═══════════════
local function addScriptCard(name, desc, gameName, url, index, settingsType)
    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, -4, 0, 62)
    card.BackgroundColor3 = C.card
    card.BackgroundTransparency = 1
    card.BorderSizePixel = 0
    card.ClipsDescendants = true
    card.Parent = content
    corner(card, 8)
    local cStroke = stroke(card, C.border, 1, 1)

    -- Entrée staggered (fade + slide)
    local origPos = card.Position
    card.Position = origPos + UDim2.fromOffset(20, 0)
    task.delay((index or 0) * 0.04, function()
        tween(card, TI_MED, { BackgroundTransparency = 0, Position = origPos })
        tween(cStroke, TI_MED, { Transparency = 0.5 })
    end)

    -- Icone à gauche
    local iconBox = Instance.new("Frame")
    iconBox.Position = UDim2.new(0, 12, 0.5, -18)
    iconBox.Size = UDim2.fromOffset(36, 36)
    iconBox.BackgroundColor3 = C.panel2
    iconBox.BorderSizePixel = 0
    iconBox.Parent = card
    corner(iconBox, 6)

    local iconDot = Instance.new("Frame")
    iconDot.AnchorPoint = Vector2.new(0.5, 0.5)
    iconDot.Position = UDim2.fromScale(0.5, 0.5)
    iconDot.Size = UDim2.fromOffset(10, 10)
    iconDot.BackgroundColor3 = C.accent
    iconDot.BorderSizePixel = 0
    iconDot.Parent = iconBox
    corner(iconDot, 2)

    -- Nom
    local nameLbl = Instance.new("TextLabel")
    nameLbl.BackgroundTransparency = 1
    nameLbl.Position = UDim2.new(0, 60, 0, 10)
    nameLbl.Size = UDim2.new(1, -170, 0, 18)
    nameLbl.Text = name
    nameLbl.TextColor3 = C.text
    nameLbl.Font = Enum.Font.GothamBold
    nameLbl.TextSize = 14
    nameLbl.TextXAlignment = Enum.TextXAlignment.Left
    nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
    nameLbl.Parent = card

    -- Sous-titre
    local subLbl = Instance.new("TextLabel")
    subLbl.BackgroundTransparency = 1
    subLbl.Position = UDim2.new(0, 60, 0, 30)
    subLbl.Size = UDim2.new(1, -170, 0, 16)
    subLbl.Text = (desc or "Script") .. "  ·  " .. gameName
    subLbl.TextColor3 = C.dim
    subLbl.Font = Enum.Font.Gotham
    subLbl.TextSize = 11
    subLbl.TextXAlignment = Enum.TextXAlignment.Left
    subLbl.TextTruncate = Enum.TextTruncate.AtEnd
    subLbl.Parent = card

    -- Bouton exécuter
    local runBtn = Instance.new("TextButton")
    runBtn.AnchorPoint = Vector2.new(1, 0.5)
    runBtn.Position = UDim2.new(1, -12, 0.5, 0)
    runBtn.Size = UDim2.fromOffset(92, 34)
    runBtn.BackgroundColor3 = C.accent
    runBtn.Text = "Exécuter"
    runBtn.TextColor3 = C.bg
    runBtn.Font = Enum.Font.GothamBold
    runBtn.TextSize = 12
    runBtn.BorderSizePixel = 0
    runBtn.AutoButtonColor = false
    runBtn.Parent = card
    corner(runBtn, 6)

    runBtn.MouseEnter:Connect(function()
        tween(runBtn, TI_FAST, { BackgroundColor3 = C.text })
    end)
    runBtn.MouseLeave:Connect(function()
        tween(runBtn, TI_FAST, { BackgroundColor3 = C.accent })
    end)

    -- Bouton réglages (engrenage) si le script en a
    if settingsType then
        runBtn.Position = UDim2.new(1, -52, 0.5, 0)
        runBtn.Size = UDim2.fromOffset(84, 34)
        nameLbl.Size = UDim2.new(1, -200, 0, 18)
        subLbl.Size  = UDim2.new(1, -200, 0, 16)

        local gear = Instance.new("TextButton")
        gear.AnchorPoint = Vector2.new(1, 0.5)
        gear.Position = UDim2.new(1, -12, 0.5, 0)
        gear.Size = UDim2.fromOffset(34, 34)
        gear.BackgroundColor3 = C.panel2
        gear.Text = ""
        gear.AutoButtonColor = false
        gear.BorderSizePixel = 0
        gear.ZIndex = 2
        gear.Parent = card
        corner(gear, 6)

        -- icône engrenage dessinée (anneau + dents + centre)
        local gRing = Instance.new("Frame")
        gRing.AnchorPoint = Vector2.new(0.5, 0.5)
        gRing.Position = UDim2.fromScale(0.5, 0.5)
        gRing.Size = UDim2.fromOffset(16, 16)
        gRing.BackgroundColor3 = C.dim
        gRing.BorderSizePixel = 0
        gRing.ZIndex = 2
        gRing.Parent = gear
        local grc = Instance.new("UICorner"); grc.CornerRadius = UDim.new(1, 0); grc.Parent = gRing
        local gHole = Instance.new("Frame")
        gHole.AnchorPoint = Vector2.new(0.5, 0.5)
        gHole.Position = UDim2.fromScale(0.5, 0.5)
        gHole.Size = UDim2.fromOffset(6, 6)
        gHole.BackgroundColor3 = C.panel2
        gHole.BorderSizePixel = 0
        gHole.ZIndex = 2
        gHole.Parent = gRing
        local ghc = Instance.new("UICorner"); ghc.CornerRadius = UDim.new(1, 0); ghc.Parent = gHole

        gear.MouseEnter:Connect(function()
            tween(gear, TI_FAST, { BackgroundColor3 = C.cardHov })
            tween(gRing, TI_FAST, { BackgroundColor3 = C.accent })
        end)
        gear.MouseLeave:Connect(function()
            tween(gear, TI_FAST, { BackgroundColor3 = C.panel2 })
            tween(gRing, TI_FAST, { BackgroundColor3 = C.dim })
        end)
        gear.MouseButton1Click:Connect(function()
            if settingsType == "esp" then showEspSettings() end
        end)
    end

    -- Hover sur card (via un TextButton transparent qui capte MouseEnter/Leave)
    local hoverDetector = Instance.new("TextButton")
    hoverDetector.BackgroundTransparency = 1
    hoverDetector.Text = ""
    hoverDetector.Size = UDim2.new(1, 0, 1, 0)
    hoverDetector.ZIndex = 0
    hoverDetector.Parent = card
    hoverDetector.MouseEnter:Connect(function()
        tween(card, TI_FAST, { BackgroundColor3 = C.cardHov })
        tween(cStroke, TI_FAST, { Transparency = 0.2 })
    end)
    hoverDetector.MouseLeave:Connect(function()
        tween(card, TI_FAST, { BackgroundColor3 = C.card })
        tween(cStroke, TI_FAST, { Transparency = 0.5 })
    end)

    runBtn.MouseButton1Click:Connect(function()
        -- Revalidation express contre le backend (clé révoquée ?)
        local entry = access.global or access.games[gameName]
        if entry and not checkEntryStillValid(entry) then
            if access.global == entry then access.global = nil end
            if access.games[gameName] == entry then access.games[gameName] = nil end
            saveAccess()
            refreshAllLocks()
            render()
        end
        -- Vérif accès (après revalidation)
        if not hasGame(gameName) then
            runBtn.Text = "Verrouillé"
            runBtn.BackgroundColor3 = C.red
            task.wait(1)
            runBtn.Text = "Exécuter"
            tween(runBtn, TI_FAST, { BackgroundColor3 = C.accent })
            showKeyDialog({
                title = "Accès requis",
                sub   = "Entre une clé pour " .. gameName .. " ou une clé globale",
            }, function()
                refreshAllLocks()
                render()
            end)
            return
        end
        runBtn.Text = "..."
        runBtn.BackgroundColor3 = C.dim
        task.spawn(function()
            local okRun, src = pcall(function() return game:HttpGet(url) end)
            local success = false
            if okRun and src then
                local fn, err = loadstring(src)
                if fn then
                    local okExec = pcall(fn)
                    success = okExec
                end
            end
            if success then
                runBtn.Text = "OK"
                runBtn.BackgroundColor3 = C.green
                logStat(gameName, name) -- log l'exécution côté backend
            else
                runBtn.Text = "Erreur"
                runBtn.BackgroundColor3 = C.red
            end
            task.wait(1.5)
            runBtn.Text = "Exécuter"
            tween(runBtn, TI_FAST, { BackgroundColor3 = C.accent })
        end)
    end)
end

-- ═══════════════ RENDER LIST ═══════════════
function render()
    for _, child in ipairs(content:GetChildren()) do
        if child:IsA("Frame") or (child:IsA("TextLabel") and child.Name == "Empty") then
            child:Destroy()
        end
    end

    local count = 0
    local q = string.lower(searchQuery)

    local onTous = (currentGame == "Tous")
    for _, gameData in ipairs(GAMES) do
        if gameData.name ~= "Tous" and (onTous or gameData.name == currentGame) then
            -- En mode "Tous" : masque les scripts dont le jeu est verrouillé
            local showThisGame = onTous and hasGame(gameData.name) or (not onTous)
            if showThisGame then
                for _, s in ipairs(gameData.scripts) do
                    if q == "" or string.find(string.lower(s.name), q, 1, true)
                    or (s.desc and string.find(string.lower(s.desc), q, 1, true)) then
                        addScriptCard(s.name, s.desc, gameData.name, s.url, count, s.settings)
                        count = count + 1
                    end
                end
            end
        end
    end

    -- Sous-titre : nombre + statut d'accès pour le jeu courant
    local base = count == 1 and "1 script" or (count .. " scripts")
    if currentGame == "Tous" then
        if hasGlobal() then
            base = base .. "  ·  Accès global (" .. formatExpiry(access.global) .. ")"
        end
    else
        if hasGlobal() then
            base = base .. "  ·  Via accès global"
        elseif hasGame(currentGame) then
            base = base .. "  ·  " .. formatExpiry(access.games[currentGame])
        else
            base = base .. "  ·  Verrouillé"
        end
    end
    pageSub.Text = base

    if count == 0 then
        -- Jeu verrouillé : affiche une card d'invitation
        if currentGame ~= "Tous" and not hasGame(currentGame) then
            local lockCard = Instance.new("Frame")
            lockCard.Name = "LockCard"
            lockCard.Size = UDim2.new(1, -4, 0, 140)
            lockCard.BackgroundColor3 = C.card
            lockCard.BorderSizePixel = 0
            lockCard.Parent = content
            corner(lockCard, 10)
            stroke(lockCard, C.border, 1, 0.4)

            local lockTitle = Instance.new("TextLabel")
            lockTitle.BackgroundTransparency = 1
            lockTitle.Position = UDim2.new(0, 0, 0, 24)
            lockTitle.Size = UDim2.new(1, 0, 0, 20)
            lockTitle.Text = currentGame .. " est verrouillé"
            lockTitle.TextColor3 = C.text
            lockTitle.Font = Enum.Font.GothamBold
            lockTitle.TextSize = 14
            lockTitle.Parent = lockCard

            local lockSub = Instance.new("TextLabel")
            lockSub.BackgroundTransparency = 1
            lockSub.Position = UDim2.new(0, 20, 0, 46)
            lockSub.Size = UDim2.new(1, -40, 0, 14)
            lockSub.Text = "Ajoute une clé pour ce jeu ou une clé globale."
            lockSub.TextColor3 = C.dim
            lockSub.Font = Enum.Font.Gotham
            lockSub.TextSize = 11
            lockSub.Parent = lockCard

            local unlockBtn = Instance.new("TextButton")
            unlockBtn.AnchorPoint = Vector2.new(0.5, 0)
            unlockBtn.Position = UDim2.new(0.5, 0, 0, 78)
            unlockBtn.Size = UDim2.fromOffset(180, 36)
            unlockBtn.BackgroundColor3 = C.accent
            unlockBtn.Text = "Ajouter une clé"
            unlockBtn.TextColor3 = C.bg
            unlockBtn.Font = Enum.Font.GothamBold
            unlockBtn.TextSize = 12
            unlockBtn.BorderSizePixel = 0
            unlockBtn.AutoButtonColor = false
            unlockBtn.Parent = lockCard
            corner(unlockBtn, 8)

            unlockBtn.MouseEnter:Connect(function() tween(unlockBtn, TI_FAST, { BackgroundColor3 = C.text }) end)
            unlockBtn.MouseLeave:Connect(function() tween(unlockBtn, TI_FAST, { BackgroundColor3 = C.accent }) end)
            unlockBtn.MouseButton1Click:Connect(function()
                showKeyDialog({
                    title = "Débloquer " .. currentGame,
                    sub   = "Entre une clé pour ce jeu ou une clé globale",
                }, function()
                    refreshAllLocks()
                    render()
                end)
            end)
        else
            local empty = Instance.new("TextLabel")
            empty.Name = "Empty"
            empty.Size = UDim2.new(1, -4, 0, 60)
            empty.BackgroundTransparency = 1
            empty.Text = "Aucun script trouvé"
            empty.TextColor3 = C.dim
            empty.Font = Enum.Font.Gotham
            empty.TextSize = 13
            empty.Parent = content
        end
    end
end

-- ═══════════════ TAB BUTTON (sidebar) ═══════════════
local tabRefs = {} -- name -> { tab, lock, lbl, ic, indicator, setActive, refreshLock }

local function makeTab(gameData, index)
    local tab = Instance.new("TextButton")
    tab.Size = UDim2.new(1, 0, 0, 36)
    tab.BackgroundColor3 = C.bg2
    tab.BackgroundTransparency = 1
    tab.Text = ""
    tab.AutoButtonColor = false
    tab.BorderSizePixel = 0
    tab.LayoutOrder = index
    tab.Parent = sbList
    corner(tab, 6)

    local indicator = Instance.new("Frame")
    indicator.Position = UDim2.new(0, 0, 0.5, -8)
    indicator.Size = UDim2.fromOffset(2, 16)
    indicator.BackgroundColor3 = C.accent
    indicator.BackgroundTransparency = 1
    indicator.BorderSizePixel = 0
    indicator.Parent = tab
    corner(indicator, 1)

    local ic = Instance.new("Frame")
    ic.BackgroundTransparency = 1
    ic.Position = UDim2.new(0, 10, 0, 0)
    ic.Size = UDim2.new(0, 22, 1, 0)
    ic.Parent = tab
    local icInner = iconGame(ic, C.dim, gameData.pattern or {{1,1},{1,1}})

    local lbl = Instance.new("TextLabel")
    lbl.BackgroundTransparency = 1
    lbl.Position = UDim2.new(0, 36, 0, 0)
    lbl.Size = UDim2.new(1, -62, 1, 0)
    lbl.Text = gameData.name
    lbl.TextColor3 = C.dim
    lbl.Font = Enum.Font.GothamSemibold
    lbl.TextSize = 12
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.Parent = tab

    -- Lock icon à droite (visible si pas d'accès au jeu)
    local lock = Instance.new("Frame")
    lock.AnchorPoint = Vector2.new(1, 0.5)
    lock.Position = UDim2.new(1, -10, 0.5, 0)
    lock.Size = UDim2.fromOffset(16, 16)
    lock.BackgroundTransparency = 1
    lock.Visible = false
    lock.Parent = tab
    iconLock_img(lock, C.dim2)

    local function setIconColor(col)
        for _, child in ipairs(icInner:GetChildren()) do
            if child:IsA("Frame") then
                tween(child, TI_FAST, { BackgroundColor3 = col })
            end
        end
    end
    local function setActive(active)
        if active then
            tween(tab, TI_FAST, { BackgroundTransparency = 0, BackgroundColor3 = C.panel })
            tween(indicator, TI_FAST, { BackgroundTransparency = 0 })
            setIconColor(C.accent)
            tween(lbl, TI_FAST, { TextColor3 = C.text })
        else
            tween(tab, TI_FAST, { BackgroundTransparency = 1 })
            tween(indicator, TI_FAST, { BackgroundTransparency = 1 })
            setIconColor(C.dim)
            tween(lbl, TI_FAST, { TextColor3 = C.dim })
        end
    end

    tabButtons[gameData.name] = setActive

    local function refreshLock()
        -- Pas de lock sur "Tous" (affiche uniquement ce à quoi l'user a accès via render)
        if gameData.name == "Tous" then
            lock.Visible = false
            tween(lbl, TI_FAST, { TextColor3 = (currentGame == gameData.name) and C.text or C.dim })
            for _, child in ipairs(icInner:GetChildren()) do
                if child:IsA("Frame") then
                    tween(child, TI_FAST, { BackgroundTransparency = 0 })
                end
            end
            return
        end
        local locked = not hasGame(gameData.name)
        lock.Visible = locked
        -- Grise le label et l'icône si verrouillé
        if locked then
            tween(lbl, TI_FAST, { TextColor3 = C.dim2 })
            for _, child in ipairs(icInner:GetChildren()) do
                if child:IsA("Frame") then
                    tween(child, TI_FAST, { BackgroundTransparency = 0.5 })
                end
            end
        else
            for _, child in ipairs(icInner:GetChildren()) do
                if child:IsA("Frame") then
                    tween(child, TI_FAST, { BackgroundTransparency = 0 })
                end
            end
        end
    end
    refreshLock()
    tabRefs[gameData.name] = { tab = tab, lock = lock, refreshLock = refreshLock }

    tab.MouseEnter:Connect(function()
        if currentGame ~= gameData.name and (gameData.name == "Tous" or hasGame(gameData.name)) then
            tween(tab, TI_FAST, { BackgroundTransparency = 0.5, BackgroundColor3 = C.panel })
            tween(lbl, TI_FAST, { TextColor3 = C.text })
        end
    end)
    tab.MouseLeave:Connect(function()
        if currentGame ~= gameData.name then
            tween(tab, TI_FAST, { BackgroundTransparency = 1 })
            if gameData.name ~= "Tous" and not hasGame(gameData.name) then
                tween(lbl, TI_FAST, { TextColor3 = C.dim2 })
            else
                tween(lbl, TI_FAST, { TextColor3 = C.dim })
            end
        end
    end)

    tab.MouseButton1Click:Connect(function()
        -- Si verrouillé : on ne change pas d'onglet, on ouvre le dialog clé
        if gameData.name ~= "Tous" and not hasGame(gameData.name) then
            showKeyDialog({
                title = "Débloquer " .. gameData.name,
                sub   = "Entre une clé pour ce jeu ou une clé globale",
            }, function()
                refreshAllLocks()
                render()
            end)
            return
        end
        if currentGame == gameData.name then return end
        for n, fn in pairs(tabButtons) do fn(n == gameData.name) end
        currentGame = gameData.name
        pageTitle.Text = gameData.name
        render()
    end)
end

function refreshAllLocks()
    for _, ref in pairs(tabRefs) do
        if ref.refreshLock then ref.refreshLock() end
    end
end

for i, gameData in ipairs(GAMES) do
    makeTab(gameData, i)
end

-- ═══════════════ ÉVÉNEMENTS ═══════════════
searchBox:GetPropertyChangedSignal("Text"):Connect(function()
    searchQuery = searchBox.Text
    render()
end)

local isOpen = true
local function closeHub()
    isOpen = false
    tween(blur, TI_MED, { Size = 0 })
    tween(main, TI_MED, { Size = UDim2.fromOffset(0, 0), BackgroundTransparency = 1 })
    task.wait(0.22)
    main.Visible = false
    main.Size = UDim2.fromOffset(640, 440)
    main.BackgroundTransparency = 0
    -- Affiche le bouton rouvrir en pleine taille, puis anime son apparition
    reopen.Size = UDim2.fromOffset(48, 48)
    reopen.BackgroundTransparency = 1
    reIcon.BackgroundTransparency = 1
    if reIconIn then reIconIn.BackgroundTransparency = 1 end
    reopen.Visible = true
    tween(reopen, TI_MED, { BackgroundTransparency = 0 })
    tween(reIcon, TI_MED, { BackgroundTransparency = 0 })
    if reIconIn then tween(reIconIn, TI_MED, { BackgroundTransparency = 0 }) end
end

local function openHub()
    isOpen = true
    reopen.Visible = false
    main.Visible = true
    main.Size = UDim2.fromOffset(0, 0)
    main.BackgroundTransparency = 1
    tween(blur, TI_MED, { Size = 8 })
    tween(main, TI_MED, { Size = UDim2.fromOffset(640, 440), BackgroundTransparency = 0 })
end

closeBtn.MouseButton1Click:Connect(closeHub)
minBtn.MouseButton1Click:Connect(closeHub)
reopen.MouseButton1Click:Connect(function()
    if reopen:GetAttribute("_didDrag") then
        reopen:SetAttribute("_didDrag", false)
        return
    end
    openHub()
end)

-- Toggle raccourci (RightShift)
UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.RightShift then
        if isOpen then closeHub() else openHub() end
    end
end)

-- ═══════════════ KEY DIALOG (réutilisable : page d'entrée + ajout clé) ═══════════════
function showKeyDialog(opts, onSuccess)
    opts = opts or {}
    local standalone = opts.standalone  -- true = avant le hub ; false = dialog modal interne
    local titleText  = opts.title or (HUB_NAME .. " · Authentification")
    local subText    = opts.sub or "Entre ta clé pour continuer"
    local overlay
    if not standalone then
        overlay = Instance.new("TextButton")
        overlay.Name = "DialogOverlay"
        overlay.Size = UDim2.fromScale(1, 1)
        overlay.BackgroundColor3 = Color3.new(0, 0, 0)
        overlay.BackgroundTransparency = 1
        overlay.AutoButtonColor = false
        overlay.Text = ""
        overlay.ZIndex = 50
        overlay.Parent = gui
        tween(overlay, TI_MED, { BackgroundTransparency = 0.5 })
    end

    local box = Instance.new("Frame")
    box.Name = "KeyWindow"
    box.AnchorPoint = Vector2.new(0.5, 0.5)
    box.Position = UDim2.fromScale(0.5, 0.5)
    box.Size = UDim2.fromOffset(380, 260)
    box.BackgroundColor3 = C.bg
    box.BorderSizePixel = 0
    box.ZIndex = 51
    box.Parent = overlay or gui
    corner(box, 12)
    stroke(box, C.border, 1, 0.2)

    local logo2 = Instance.new("Frame")
    logo2.AnchorPoint = Vector2.new(0.5, 0)
    logo2.Position = UDim2.new(0.5, 0, 0, 28)
    logo2.Size = UDim2.fromOffset(44, 44)
    logo2.BackgroundColor3 = C.accent
    logo2.BorderSizePixel = 0
    logo2.Parent = box
    corner(logo2, 10)

    local logo2In = Instance.new("Frame")
    logo2In.AnchorPoint = Vector2.new(0.5, 0.5)
    logo2In.Position = UDim2.fromScale(0.5, 0.5)
    logo2In.Size = UDim2.fromOffset(18, 18)
    logo2In.BackgroundColor3 = C.bg
    logo2In.BorderSizePixel = 0
    logo2In.Parent = logo2
    corner(logo2In, 4)

    local title = Instance.new("TextLabel")
    title.BackgroundTransparency = 1
    title.Position = UDim2.new(0, 0, 0, 82)
    title.Size = UDim2.new(1, 0, 0, 22)
    title.Text = titleText
    title.TextColor3 = C.text
    title.Font = Enum.Font.GothamBold
    title.TextSize = 15
    title.ZIndex = 52
    title.Parent = box

    local subTitle = Instance.new("TextLabel")
    subTitle.BackgroundTransparency = 1
    subTitle.Position = UDim2.new(0, 0, 0, 104)
    subTitle.Size = UDim2.new(1, 0, 0, 14)
    subTitle.Text = subText
    subTitle.TextColor3 = C.dim
    subTitle.Font = Enum.Font.Gotham
    subTitle.TextSize = 11
    subTitle.ZIndex = 52
    subTitle.Parent = box

    local keyIn = Instance.new("Frame")
    keyIn.AnchorPoint = Vector2.new(0.5, 0)
    keyIn.Position = UDim2.new(0.5, 0, 0, 136)
    keyIn.Size = UDim2.fromOffset(310, 38)
    keyIn.BackgroundColor3 = C.panel
    keyIn.BorderSizePixel = 0
    keyIn.ZIndex = 52
    keyIn.Parent = box
    corner(keyIn, 8)
    local kiStroke = stroke(keyIn, C.border, 1, 0.4)

    local keyBox = Instance.new("TextBox")
    keyBox.BackgroundTransparency = 1
    keyBox.Position = UDim2.new(0, 14, 0, 0)
    keyBox.Size = UDim2.new(1, -28, 1, 0)
    keyBox.Text = ""
    keyBox.PlaceholderText = "Entre ta clé ici..."
    keyBox.TextColor3 = C.text
    keyBox.PlaceholderColor3 = C.dim
    keyBox.Font = Enum.Font.Gotham
    keyBox.TextSize = 13
    keyBox.TextXAlignment = Enum.TextXAlignment.Left
    keyBox.ClearTextOnFocus = false
    keyBox.ZIndex = 53
    keyBox.Parent = keyIn

    keyBox.Focused:Connect(function()
        tween(kiStroke, TI_FAST, { Color = C.borderLt, Transparency = 0 })
    end)
    keyBox.FocusLost:Connect(function()
        tween(kiStroke, TI_FAST, { Color = C.border, Transparency = 0.4 })
    end)

    -- Message de résultat (sous le champ)
    local resultLbl = Instance.new("TextLabel")
    resultLbl.BackgroundTransparency = 1
    resultLbl.Position = UDim2.new(0, 15, 0, 178)
    resultLbl.Size = UDim2.new(1, -30, 0, 32)
    resultLbl.Text = ""
    resultLbl.TextColor3 = C.dim
    resultLbl.Font = Enum.Font.GothamSemibold
    resultLbl.TextSize = 11
    resultLbl.TextWrapped = true
    resultLbl.TextYAlignment = Enum.TextYAlignment.Top
    resultLbl.ZIndex = 52
    resultLbl.Parent = box

    local btn = Instance.new("TextButton")
    btn.AnchorPoint = Vector2.new(0.5, 0)
    btn.Position = UDim2.new(0.5, 0, 0, 202)
    btn.Size = UDim2.fromOffset(310, 36)
    btn.BackgroundColor3 = C.accent
    btn.Text = "Valider"
    btn.TextColor3 = C.bg
    btn.Font = Enum.Font.GothamBold
    btn.TextSize = 13
    btn.BorderSizePixel = 0
    btn.AutoButtonColor = false
    btn.ZIndex = 52
    btn.Parent = box
    corner(btn, 8)

    -- Bouton Discord (petit, sous le valider pour obtenir une clé)
    local getKey = Instance.new("TextButton")
    getKey.BackgroundTransparency = 1
    getKey.AnchorPoint = Vector2.new(0.5, 0)
    getKey.Position = UDim2.new(0.5, 0, 0, 244)
    getKey.Size = UDim2.fromOffset(310, 14)
    getKey.Text = "Obtenir une clé sur Discord"
    getKey.TextColor3 = C.dim
    getKey.Font = Enum.Font.Gotham
    getKey.TextSize = 10
    getKey.AutoButtonColor = false
    getKey.ZIndex = 52
    getKey.Parent = box

    getKey.MouseEnter:Connect(function() tween(getKey, TI_FAST, { TextColor3 = C.text }) end)
    getKey.MouseLeave:Connect(function() tween(getKey, TI_FAST, { TextColor3 = C.dim }) end)
    getKey.MouseButton1Click:Connect(function()
        pcall(function() setclipboard(DISCORD) end)
        getKey.Text = "Lien copié !"
        task.delay(1.5, function() if getKey and getKey.Parent then getKey.Text = "Obtenir une clé sur Discord" end end)
    end)

    btn.MouseEnter:Connect(function() tween(btn, TI_FAST, { BackgroundColor3 = C.text }) end)
    btn.MouseLeave:Connect(function() tween(btn, TI_FAST, { BackgroundColor3 = C.accent }) end)

    -- Intro de la fenêtre
    box.Size = UDim2.fromOffset(0, 0)
    box.BackgroundTransparency = 1
    tween(box, TI_SLOW, { Size = UDim2.fromOffset(380, 280), BackgroundTransparency = 0 })

    local function closeDialog()
        tween(box, TI_MED, { Size = UDim2.fromOffset(380, 0), BackgroundTransparency = 1 })
        if overlay then tween(overlay, TI_MED, { BackgroundTransparency = 1 }) end
        task.wait(0.25)
        if overlay then overlay:Destroy() else box:Destroy() end
    end

    -- Bouton X (fermer, uniquement en modal)
    if not standalone then
        local xBtn = Instance.new("TextButton")
        xBtn.Position = UDim2.new(1, -34, 0, 10)
        xBtn.Size = UDim2.fromOffset(24, 24)
        xBtn.BackgroundTransparency = 1
        xBtn.Text = "X"
        xBtn.TextColor3 = C.dim
        xBtn.Font = Enum.Font.GothamBold
        xBtn.TextSize = 12
        xBtn.AutoButtonColor = false
        xBtn.ZIndex = 53
        xBtn.Parent = box
        xBtn.MouseEnter:Connect(function() tween(xBtn, TI_FAST, { TextColor3 = C.red }) end)
        xBtn.MouseLeave:Connect(function() tween(xBtn, TI_FAST, { TextColor3 = C.dim }) end)
        xBtn.MouseButton1Click:Connect(function()
            task.spawn(closeDialog)
            if onSuccess then onSuccess(nil) end
        end)
    end

    local validating = false
    local function validate()
        if validating then return end
        validating = true
        local result, err = validateKey(keyBox.Text)
        if result then
            grantAccess(keyBox.Text, result.scope, result.duration, result.expires_at)
            local dLabel = (DURATIONS[result.duration] or {}).label or result.duration
            local scopeLabel = result.scope == "global" and "Hub complet" or result.scope
            resultLbl.Text = scopeLabel .. "  ·  " .. dLabel
            resultLbl.TextColor3 = C.green
            btn.Text = "Accès accordé"
            tween(btn, TI_FAST, { BackgroundColor3 = C.green })
            task.wait(0.9)
            task.spawn(closeDialog)
            if onSuccess then onSuccess(result) end
        else
            local orig = keyIn.Position
            for i = 1, 4 do
                keyIn.Position = orig + UDim2.fromOffset((i % 2 == 0) and -8 or 8, 0)
                task.wait(0.04)
            end
            keyIn.Position = orig
            tween(kiStroke, TI_FAST, { Color = C.red, Transparency = 0 })
            resultLbl.Text = err or "Clé invalide"
            resultLbl.TextColor3 = C.red
            btn.Text = "Clé incorrecte"
            tween(btn, TI_FAST, { BackgroundColor3 = C.red, TextColor3 = C.text })
            task.wait(4)
            btn.Text = "Valider"
            tween(btn, TI_FAST, { BackgroundColor3 = C.accent, TextColor3 = C.bg })
            tween(kiStroke, TI_FAST, { Color = C.border, Transparency = 0.4 })
            validating = false
        end
    end

    btn.MouseButton1Click:Connect(validate)
    keyBox.FocusLost:Connect(function(enter) if enter then validate() end end)
end

-- Compat ancien nom
function showKeyScreen(onSuccess)
    showKeyDialog({ standalone = true }, onSuccess)
end

-- ═══════════════ DIALOG "MES CLÉS" ═══════════════
local function maskKey(k)
    if not k or #k < 8 then return k or "—" end
    return k:sub(1, 4) .. string.rep("•", math.max(4, #k - 8)) .. k:sub(-4)
end

function showMyKeysDialog()
    local overlay = Instance.new("TextButton")
    overlay.Size = UDim2.fromScale(1, 1)
    overlay.BackgroundColor3 = Color3.new(0, 0, 0)
    overlay.BackgroundTransparency = 1
    overlay.AutoButtonColor = false
    overlay.Text = ""
    overlay.ZIndex = 50
    overlay.Parent = gui
    tween(overlay, TI_MED, { BackgroundTransparency = 0.5 })

    local box = Instance.new("Frame")
    box.AnchorPoint = Vector2.new(0.5, 0.5)
    box.Position = UDim2.fromScale(0.5, 0.5)
    box.Size = UDim2.fromOffset(440, 380)
    box.BackgroundColor3 = C.bg
    box.BorderSizePixel = 0
    box.ZIndex = 51
    box.Parent = overlay
    corner(box, 12)
    stroke(box, C.border, 1, 0.2)

    local title = Instance.new("TextLabel")
    title.BackgroundTransparency = 1
    title.Position = UDim2.new(0, 20, 0, 16)
    title.Size = UDim2.new(1, -80, 0, 22)
    title.Text = "Mes clés"
    title.TextColor3 = C.text
    title.Font = Enum.Font.GothamBold
    title.TextSize = 16
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.ZIndex = 52
    title.Parent = box

    local sub = Instance.new("TextLabel")
    sub.BackgroundTransparency = 1
    sub.Position = UDim2.new(0, 20, 0, 36)
    sub.Size = UDim2.new(1, -40, 0, 14)
    sub.Text = "UserId : " .. USER_ID
    sub.TextColor3 = C.dim
    sub.Font = Enum.Font.Gotham
    sub.TextSize = 11
    sub.TextXAlignment = Enum.TextXAlignment.Left
    sub.ZIndex = 52
    sub.Parent = box

    local xBtn = Instance.new("TextButton")
    xBtn.AnchorPoint = Vector2.new(1, 0)
    xBtn.Position = UDim2.new(1, -12, 0, 12)
    xBtn.Size = UDim2.fromOffset(28, 28)
    xBtn.BackgroundColor3 = C.panel
    xBtn.Text = "X"
    xBtn.TextColor3 = C.dim
    xBtn.Font = Enum.Font.GothamBold
    xBtn.TextSize = 12
    xBtn.BorderSizePixel = 0
    xBtn.AutoButtonColor = false
    xBtn.ZIndex = 53
    xBtn.Parent = box
    corner(xBtn, 6)

    local list = Instance.new("ScrollingFrame")
    list.Position = UDim2.new(0, 20, 0, 66)
    list.Size = UDim2.new(1, -40, 1, -86)
    list.BackgroundTransparency = 1
    list.BorderSizePixel = 0
    list.ScrollBarThickness = 3
    list.ScrollBarImageColor3 = C.border
    list.CanvasSize = UDim2.new()
    list.AutomaticCanvasSize = Enum.AutomaticSize.Y
    list.ZIndex = 52
    list.Parent = box

    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 8)
    layout.Parent = list

    local function addKeyCard(entry, scopeLabel)
        local card = Instance.new("Frame")
        card.Size = UDim2.new(1, -4, 0, 76)
        card.BackgroundColor3 = C.card
        card.BorderSizePixel = 0
        card.ZIndex = 52
        card.Parent = list
        corner(card, 8)
        stroke(card, C.border, 1, 0.5)

        -- Scope label (haut)
        local scopeLbl = Instance.new("TextLabel")
        scopeLbl.BackgroundTransparency = 1
        scopeLbl.Position = UDim2.new(0, 14, 0, 10)
        scopeLbl.Size = UDim2.new(1, -28, 0, 16)
        scopeLbl.Text = scopeLabel
        scopeLbl.TextColor3 = C.text
        scopeLbl.Font = Enum.Font.GothamBold
        scopeLbl.TextSize = 13
        scopeLbl.TextXAlignment = Enum.TextXAlignment.Left
        scopeLbl.ZIndex = 53
        scopeLbl.Parent = card

        -- Pill de durée en haut à droite
        local dLabel = (DURATIONS[entry.duration] or {}).label or entry.duration or "?"
        local durPill = Instance.new("TextLabel")
        durPill.AnchorPoint = Vector2.new(1, 0)
        durPill.Position = UDim2.new(1, -12, 0, 10)
        durPill.Size = UDim2.fromOffset(80, 18)
        durPill.BackgroundColor3 = C.panel
        durPill.BorderSizePixel = 0
        durPill.Text = dLabel
        durPill.TextColor3 = C.dim
        durPill.Font = Enum.Font.GothamSemibold
        durPill.TextSize = 10
        durPill.ZIndex = 53
        durPill.Parent = card
        corner(durPill, 4)

        -- Clé masquée
        local keyLbl = Instance.new("TextLabel")
        keyLbl.BackgroundTransparency = 1
        keyLbl.Position = UDim2.new(0, 14, 0, 32)
        keyLbl.Size = UDim2.new(1, -28, 0, 16)
        keyLbl.Text = maskKey(entry.key)
        keyLbl.TextColor3 = C.dim
        keyLbl.Font = Enum.Font.Code
        keyLbl.TextSize = 12
        keyLbl.TextXAlignment = Enum.TextXAlignment.Left
        keyLbl.ZIndex = 53
        keyLbl.Parent = card

        -- Expiration (couleur selon le niveau)
        local level = expiryLevel(entry)
        local expColor = C.green
        if level == "warn" then expColor = C.orange
        elseif level == "expired" then expColor = C.red
        elseif level == "lifetime" then expColor = C.green end

        local expLbl = Instance.new("TextLabel")
        expLbl.BackgroundTransparency = 1
        expLbl.Position = UDim2.new(0, 14, 0, 52)
        expLbl.Size = UDim2.new(1, -140, 0, 16)
        expLbl.Text = (level == "warn" and "⚠ " or "") .. formatExpiry(entry)
        expLbl.TextColor3 = expColor
        expLbl.Font = Enum.Font.GothamSemibold
        expLbl.TextSize = 11
        expLbl.TextXAlignment = Enum.TextXAlignment.Left
        expLbl.ZIndex = 53
        expLbl.Parent = card

        -- Bouton copier
        local copyBtn = Instance.new("TextButton")
        copyBtn.AnchorPoint = Vector2.new(1, 0.5)
        copyBtn.Position = UDim2.new(1, -12, 0, 58)
        copyBtn.Size = UDim2.fromOffset(100, 24)
        copyBtn.BackgroundColor3 = C.panel
        copyBtn.Text = "Copier la clé"
        copyBtn.TextColor3 = C.text
        copyBtn.Font = Enum.Font.GothamSemibold
        copyBtn.TextSize = 10
        copyBtn.BorderSizePixel = 0
        copyBtn.AutoButtonColor = false
        copyBtn.ZIndex = 53
        copyBtn.Parent = card
        corner(copyBtn, 4)
        copyBtn.MouseEnter:Connect(function() tween(copyBtn, TI_FAST, { BackgroundColor3 = C.cardHov }) end)
        copyBtn.MouseLeave:Connect(function() tween(copyBtn, TI_FAST, { BackgroundColor3 = C.panel }) end)
        copyBtn.MouseButton1Click:Connect(function()
            pcall(function() setclipboard(entry.key) end)
            copyBtn.Text = "Copié !"
            task.delay(1.2, function() if copyBtn and copyBtn.Parent then copyBtn.Text = "Copier la clé" end end)
        end)
    end

    local any = false
    if access.global then
        addKeyCard(access.global, "Accès global · Hub complet")
        any = true
    end
    for name, entry in pairs(access.games) do
        addKeyCard(entry, name)
        any = true
    end

    if not any then
        local empty = Instance.new("TextLabel")
        empty.Size = UDim2.new(1, -4, 0, 60)
        empty.BackgroundTransparency = 1
        empty.Text = "Aucune clé enregistrée."
        empty.TextColor3 = C.dim
        empty.Font = Enum.Font.Gotham
        empty.TextSize = 12
        empty.ZIndex = 52
        empty.Parent = list
    end

    local function closeDlg()
        tween(box, TI_MED, { Size = UDim2.fromOffset(440, 0), BackgroundTransparency = 1 })
        tween(overlay, TI_MED, { BackgroundTransparency = 1 })
        task.wait(0.25)
        overlay:Destroy()
    end

    xBtn.MouseButton1Click:Connect(function() task.spawn(closeDlg) end)
    overlay.MouseButton1Click:Connect(function() task.spawn(closeDlg) end)

    -- Intro
    box.Size = UDim2.fromOffset(0, 0)
    box.BackgroundTransparency = 1
    tween(box, TI_SLOW, { Size = UDim2.fromOffset(440, 380), BackgroundTransparency = 0 })
end

-- ═══════════════ RÉGLAGES ESP ═══════════════
local ESP_DEFAULTS = {
    enabled = true, boxType = "full", boxFill = false, skeleton = false, headCircle = false,
    name = true, distance = true, healthBar = true, tracer = false, tracerOrigin = "bottom",
    teamCheck = false, maxDistance = 1000, rainbow = false, textSize = 13,
    colEnemy = {235,90,100}, colTeam = {90,200,130}, colName = {240,240,245},
    colDistance = {170,170,185}, colSkeleton = {235,235,245}, colTracer = {235,90,100},
    colHead = {235,235,245}, healthHigh = {90,210,130}, healthLow = {220,90,100},
}

local SWATCHES = {
    {235,90,100}, {235,150,90}, {235,215,90}, {120,220,120}, {90,200,180},
    {90,160,235}, {150,120,235}, {220,110,210}, {240,240,245}, {120,120,135},
}

local function getEspCfg()
    local g = (getgenv and getgenv()) or _G
    g.PrismESPConfig = g.PrismESPConfig or {}
    for k, v in pairs(ESP_DEFAULTS) do
        if g.PrismESPConfig[k] == nil then g.PrismESPConfig[k] = v end
    end
    return g.PrismESPConfig
end

function showEspSettings()
    local CFG = getEspCfg()

    local overlay = Instance.new("TextButton")
    overlay.Size = UDim2.fromScale(1, 1)
    overlay.BackgroundColor3 = Color3.new(0,0,0)
    overlay.BackgroundTransparency = 1
    overlay.AutoButtonColor = false
    overlay.Text = ""
    overlay.ZIndex = 60
    overlay.Parent = gui
    tween(overlay, TI_MED, { BackgroundTransparency = 0.5 })

    local box = Instance.new("Frame")
    box.AnchorPoint = Vector2.new(0.5, 0.5)
    box.Position = UDim2.fromScale(0.5, 0.5)
    box.Size = UDim2.fromOffset(450, 500)
    box.BackgroundColor3 = C.bg
    box.BorderSizePixel = 0
    box.ZIndex = 61
    box.Parent = overlay
    corner(box, 12)
    stroke(box, C.border, 1, 0.2)

    local title = Instance.new("TextLabel")
    title.BackgroundTransparency = 1
    title.Position = UDim2.new(0, 20, 0, 16)
    title.Size = UDim2.new(1, -60, 0, 22)
    title.Text = "Réglages ESP"
    title.TextColor3 = C.text
    title.Font = Enum.Font.GothamBold
    title.TextSize = 16
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.ZIndex = 62
    title.Parent = box

    local xBtn = Instance.new("TextButton")
    xBtn.AnchorPoint = Vector2.new(1, 0)
    xBtn.Position = UDim2.new(1, -14, 0, 14)
    xBtn.Size = UDim2.fromOffset(26, 26)
    xBtn.BackgroundColor3 = C.panel
    xBtn.Text = "X"
    xBtn.TextColor3 = C.dim
    xBtn.Font = Enum.Font.GothamBold
    xBtn.TextSize = 11
    xBtn.BorderSizePixel = 0
    xBtn.AutoButtonColor = false
    xBtn.ZIndex = 63
    xBtn.Parent = box
    corner(xBtn, 6)

    local scroll = Instance.new("ScrollingFrame")
    scroll.Position = UDim2.new(0, 16, 0, 54)
    scroll.Size = UDim2.new(1, -32, 1, -70)
    scroll.BackgroundTransparency = 1
    scroll.BorderSizePixel = 0
    scroll.ScrollBarThickness = 3
    scroll.ScrollBarImageColor3 = C.border
    scroll.CanvasSize = UDim2.new()
    scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    scroll.ZIndex = 62
    scroll.Parent = box
    local layout = Instance.new("UIListLayout")
    layout.Padding = UDim.new(0, 6)
    layout.Parent = scroll

    local order = 0
    local function rowFrame(hgt)
        order = order + 1
        local f = Instance.new("Frame")
        f.Size = UDim2.new(1, -4, 0, hgt or 34)
        f.BackgroundColor3 = C.card
        f.BorderSizePixel = 0
        f.LayoutOrder = order
        f.ZIndex = 62
        f.Parent = scroll
        corner(f, 6)
        return f
    end
    local function rowLabel(parent, text)
        local l = Instance.new("TextLabel")
        l.BackgroundTransparency = 1
        l.Position = UDim2.new(0, 12, 0, 0)
        l.Size = UDim2.new(0.5, -12, 1, 0)
        l.Text = text
        l.TextColor3 = C.text
        l.Font = Enum.Font.GothamSemibold
        l.TextSize = 12
        l.TextXAlignment = Enum.TextXAlignment.Left
        l.ZIndex = 63
        l.Parent = parent
        return l
    end

    -- ── Section header ──
    local function sectionHeader(text)
        local f = rowFrame(22)
        f.BackgroundTransparency = 1
        local l = Instance.new("TextLabel")
        l.BackgroundTransparency = 1
        l.Position = UDim2.new(0, 4, 0, 0)
        l.Size = UDim2.new(1, -8, 1, 0)
        l.Text = text
        l.TextColor3 = C.dim
        l.Font = Enum.Font.GothamBold
        l.TextSize = 10
        l.TextXAlignment = Enum.TextXAlignment.Left
        l.ZIndex = 63
        l.Parent = f
    end

    -- ── Toggle (switch) ──
    local function toggleRow(label, key)
        local f = rowFrame(34)
        rowLabel(f, label)
        local sw = Instance.new("TextButton")
        sw.AnchorPoint = Vector2.new(1, 0.5)
        sw.Position = UDim2.new(1, -12, 0.5, 0)
        sw.Size = UDim2.fromOffset(40, 22)
        sw.Text = ""
        sw.AutoButtonColor = false
        sw.BorderSizePixel = 0
        sw.ZIndex = 63
        sw.Parent = f
        corner(sw, 11)
        local knob = Instance.new("Frame")
        knob.AnchorPoint = Vector2.new(0, 0.5)
        knob.Size = UDim2.fromOffset(16, 16)
        knob.BorderSizePixel = 0
        knob.ZIndex = 64
        knob.Parent = sw
        corner(knob, 8)
        local function refresh()
            local on = CFG[key] and true or false
            tween(sw, TI_FAST, { BackgroundColor3 = on and C.accent or C.panel2 })
            tween(knob, TI_FAST, {
                Position = on and UDim2.new(1, -19, 0.5, 0) or UDim2.new(0, 3, 0.5, 0),
                BackgroundColor3 = on and C.bg or C.dim,
            })
        end
        refresh()
        sw.MouseButton1Click:Connect(function() CFG[key] = not CFG[key]; refresh() end)
    end

    -- ── Segmented (choix exclusif) ──
    local function segmentRow(label, key, options)
        local f = rowFrame(34)
        rowLabel(f, label)
        local btnW = 56
        local total = #options * (btnW + 4)
        local buttons = {}
        for i, opt in ipairs(options) do
            local b = Instance.new("TextButton")
            b.AnchorPoint = Vector2.new(1, 0.5)
            b.Position = UDim2.new(1, -12 - (#options - i) * (btnW + 4), 0.5, 0)
            b.Size = UDim2.fromOffset(btnW, 24)
            b.Text = opt.label
            b.Font = Enum.Font.GothamSemibold
            b.TextSize = 10
            b.AutoButtonColor = false
            b.BorderSizePixel = 0
            b.ZIndex = 63
            b.Parent = f
            corner(b, 5)
            buttons[opt.value] = b
        end
        local function refresh()
            for val, b in pairs(buttons) do
                local on = CFG[key] == val
                tween(b, TI_FAST, { BackgroundColor3 = on and C.accent or C.panel2, TextColor3 = on and C.bg or C.dim })
            end
        end
        refresh()
        for i, opt in ipairs(options) do
            buttons[opt.value].MouseButton1Click:Connect(function() CFG[key] = opt.value; refresh() end)
        end
    end

    -- ── Couleur (swatches) ──
    -- Label en HAUT de la row (pas centré) sinon il passe derrière les pastilles.
    local function colorRow(label, key)
        local f = rowFrame(66)

        local l = Instance.new("TextLabel")
        l.BackgroundTransparency = 1
        l.Position = UDim2.new(0, 12, 0, 8)
        l.Size = UDim2.new(1, -24, 0, 16)
        l.Text = label
        l.TextColor3 = C.text
        l.Font = Enum.Font.GothamSemibold
        l.TextSize = 12
        l.TextXAlignment = Enum.TextXAlignment.Left
        l.ZIndex = 63
        l.Parent = f

        -- Aperçu de la couleur courante, à droite du label
        local preview = Instance.new("Frame")
        preview.AnchorPoint = Vector2.new(1, 0)
        preview.Position = UDim2.new(1, -12, 0, 8)
        preview.Size = UDim2.fromOffset(28, 16)
        preview.BorderSizePixel = 0
        preview.ZIndex = 63
        preview.Parent = f
        corner(preview, 4)
        stroke(preview, C.border, 1, 0.3)
        local cur0 = CFG[key] or {255,255,255}
        preview.BackgroundColor3 = Color3.fromRGB(cur0[1], cur0[2], cur0[3])

        local holder = Instance.new("Frame")
        holder.Position = UDim2.new(0, 12, 0, 32)
        holder.Size = UDim2.new(1, -24, 0, 26)
        holder.BackgroundTransparency = 1
        holder.ZIndex = 63
        holder.Parent = f
        local lay = Instance.new("UIListLayout")
        lay.FillDirection = Enum.FillDirection.Horizontal
        lay.VerticalAlignment = Enum.VerticalAlignment.Center
        lay.Padding = UDim.new(0, 7)
        lay.Parent = holder

        local strokes = {}
        local function selectSwatch(rgb, st)
            CFG[key] = { rgb[1], rgb[2], rgb[3] }
            preview.BackgroundColor3 = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
            for _, s in ipairs(strokes) do
                s.Color = C.border; s.Transparency = 0.4; s.Thickness = 1
            end
            st.Color = C.accent; st.Transparency = 0; st.Thickness = 2
        end

        for _, rgb in ipairs(SWATCHES) do
            local sw = Instance.new("TextButton")
            sw.Size = UDim2.fromOffset(24, 24)
            sw.BackgroundColor3 = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
            sw.Text = ""
            sw.AutoButtonColor = false
            sw.BorderSizePixel = 0
            sw.ZIndex = 63
            sw.Parent = holder
            corner(sw, 5)
            local st = stroke(sw, C.border, 1, 0.4)
            strokes[#strokes+1] = st

            local cur = CFG[key]
            if cur and cur[1] == rgb[1] and cur[2] == rgb[2] and cur[3] == rgb[3] then
                st.Color = C.accent; st.Transparency = 0; st.Thickness = 2
            end
            sw.MouseButton1Click:Connect(function() selectSwatch(rgb, st) end)
        end
    end

    -- ═══ CONTENU ═══
    sectionHeader("AFFICHAGE")
    segmentRow("Type de box", "boxType", {
        {label="Full", value="full"}, {label="Corner", value="corner"}, {label="Off", value="off"},
    })
    toggleRow("Remplir la box", "boxFill")
    toggleRow("Skeleton", "skeleton")
    toggleRow("Cercle tête", "headCircle")
    toggleRow("Nom", "name")
    toggleRow("Distance", "distance")
    toggleRow("Barre de vie", "healthBar")
    toggleRow("Tracer", "tracer")
    segmentRow("Origine tracer", "tracerOrigin", {
        {label="Bas", value="bottom"}, {label="Centre", value="center"}, {label="Souris", value="mouse"},
    })

    sectionHeader("FILTRES")
    toggleRow("Ignorer ma team", "teamCheck")
    toggleRow("Rainbow (prioritaire)", "rainbow")

    sectionHeader("COULEURS")
    colorRow("Ennemi", "colEnemy")
    colorRow("Team", "colTeam")
    colorRow("Nom", "colName")
    colorRow("Skeleton", "colSkeleton")
    colorRow("Tracer", "colTracer")

    local function closeDlg()
        tween(box, TI_MED, { Size = UDim2.fromOffset(450, 0), BackgroundTransparency = 1 })
        tween(overlay, TI_MED, { BackgroundTransparency = 1 })
        task.wait(0.25)
        overlay:Destroy()
    end
    xBtn.MouseButton1Click:Connect(function() task.spawn(closeDlg) end)
    overlay.MouseButton1Click:Connect(function() task.spawn(closeDlg) end)

    box.Size = UDim2.fromOffset(0, 0)
    box.BackgroundTransparency = 1
    tween(box, TI_SLOW, { Size = UDim2.fromOffset(450, 500), BackgroundTransparency = 0 })
end

-- ═══════════════ SPLASH / LOADING ═══════════════
local function showSplash(onDone)
    local splash = Instance.new("Frame")
    splash.Name = "Splash"
    splash.AnchorPoint = Vector2.new(0.5, 0.5)
    splash.Position = UDim2.fromScale(0.5, 0.5)
    splash.Size = UDim2.fromOffset(280, 160)
    splash.BackgroundColor3 = C.bg
    splash.BorderSizePixel = 0
    splash.Parent = gui
    corner(splash, 12)
    stroke(splash, C.border, 1, 0.2)

    -- Logo animé (cube qui pulse)
    local logoBox = Instance.new("Frame")
    logoBox.AnchorPoint = Vector2.new(0.5, 0)
    logoBox.Position = UDim2.new(0.5, 0, 0, 28)
    logoBox.Size = UDim2.fromOffset(44, 44)
    logoBox.BackgroundColor3 = C.accent
    logoBox.BorderSizePixel = 0
    logoBox.Parent = splash
    corner(logoBox, 10)

    local logoIn = Instance.new("Frame")
    logoIn.AnchorPoint = Vector2.new(0.5, 0.5)
    logoIn.Position = UDim2.fromScale(0.5, 0.5)
    logoIn.Size = UDim2.fromOffset(18, 18)
    logoIn.BackgroundColor3 = C.bg
    logoIn.BorderSizePixel = 0
    logoIn.Parent = logoBox
    corner(logoIn, 4)

    -- Nom
    local nameLbl = Instance.new("TextLabel")
    nameLbl.BackgroundTransparency = 1
    nameLbl.Position = UDim2.new(0, 0, 0, 82)
    nameLbl.Size = UDim2.new(1, 0, 0, 20)
    nameLbl.Text = HUB_NAME
    nameLbl.TextColor3 = C.text
    nameLbl.Font = Enum.Font.GothamBold
    nameLbl.TextSize = 16
    nameLbl.Parent = splash

    -- Barre de progression
    local barBg = Instance.new("Frame")
    barBg.AnchorPoint = Vector2.new(0.5, 0)
    barBg.Position = UDim2.new(0.5, 0, 0, 114)
    barBg.Size = UDim2.fromOffset(200, 4)
    barBg.BackgroundColor3 = C.panel
    barBg.BorderSizePixel = 0
    barBg.Parent = splash
    corner(barBg, 2)

    local barFill = Instance.new("Frame")
    barFill.Position = UDim2.new(0, 0, 0, 0)
    barFill.Size = UDim2.new(0, 0, 1, 0)
    barFill.BackgroundColor3 = C.accent
    barFill.BorderSizePixel = 0
    barFill.Parent = barBg
    corner(barFill, 2)

    local statusLbl = Instance.new("TextLabel")
    statusLbl.BackgroundTransparency = 1
    statusLbl.Position = UDim2.new(0, 0, 0, 128)
    statusLbl.Size = UDim2.new(1, 0, 0, 14)
    statusLbl.Text = "Chargement..."
    statusLbl.TextColor3 = C.dim
    statusLbl.Font = Enum.Font.Gotham
    statusLbl.TextSize = 10
    statusLbl.Parent = splash

    -- Intro
    splash.Size = UDim2.fromOffset(0, 0)
    splash.BackgroundTransparency = 1
    tween(blur, TI_MED, { Size = 10 })
    tween(splash, TI_SLOW, { Size = UDim2.fromOffset(280, 160), BackgroundTransparency = 0 })

    -- Pulse du logo en boucle
    task.spawn(function()
        while splash.Parent do
            tween(logoBox, TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
                { Size = UDim2.fromOffset(50, 50), Position = UDim2.new(0.5, 0, 0, 25) }):Play()
            task.wait(0.7)
            if not splash.Parent then break end
            tween(logoBox, TweenInfo.new(0.7, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
                { Size = UDim2.fromOffset(44, 44), Position = UDim2.new(0.5, 0, 0, 28) }):Play()
            task.wait(0.7)
        end
    end)

    -- Progression
    local steps = {
        { "Initialisation...",  0.15 },
        { "Chargement des assets...", 0.45 },
        { "Préparation UI...",   0.75 },
        { "Prêt",                1.00 },
    }
    task.wait(0.5)
    for _, step in ipairs(steps) do
        statusLbl.Text = step[1]
        tween(barFill, TweenInfo.new(0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
            { Size = UDim2.new(step[2], 0, 1, 0) })
        task.wait(0.38)
    end
    task.wait(0.2)

    -- Fade out
    tween(splash, TI_MED, { Size = UDim2.fromOffset(280, 0), BackgroundTransparency = 1 })
    task.wait(0.25)
    splash:Destroy()
    if onDone then onDone() end
end

-- Clic sur "+" ouvre le dialog d'ajout de clé
addKeyBtn.MouseButton1Click:Connect(function()
    showKeyDialog({
        title = "Ajouter une clé",
        sub   = "Clé globale ou clé d'un jeu spécifique",
    }, function()
        refreshAllLocks()
        render()
    end)
end)

-- ═══════════════ APPARITION DU HUB ═══════════════
local function revealHub()
    -- Jeu sélectionné : auto-détecté si PlaceId match + accès, sinon le 1er onglet
    local autoGame = detectCurrentGame()
    local target = DEFAULT_GAME
    if autoGame ~= DEFAULT_GAME and (hasGlobal() or hasGame(autoGame)) then
        target = autoGame
        print("[Prism:Auto] Jeu détecté :", autoGame, "(PlaceId", game.PlaceId .. ")")
    end
    currentGame = target
    pageTitle.Text = target
    for n, fn in pairs(tabButtons) do fn(n == target) end
    refreshAllLocks()
    main.Visible = true
    main.Size = UDim2.fromOffset(0, 0)
    main.BackgroundTransparency = 1
    tween(main, TI_SLOW, { Size = UDim2.fromOffset(640, 440), BackgroundTransparency = 0 })
    task.wait(0.15)
    render()

    -- Toasts de bienvenue + avertissement d'expiration
    task.spawn(function()
        task.wait(0.6)
        showToast("Bienvenue sur " .. HUB_NAME, "Accès chargé — bon jeu !", C.green, 4)
        task.wait(0.4)
        -- Cherche l'accès le plus proche de l'expiration en zone warn
        local function checkWarn(entry, label)
            if entry and expiryLevel(entry) == "warn" then
                showToast("Clé bientôt expirée", label .. " : " .. formatExpiry(entry), C.orange, 6)
            end
        end
        checkWarn(access.global, "Accès global")
        for n, e in pairs(access.games) do checkWarn(e, n) end
    end)
end

-- ═══════════════ INIT ═══════════════
main.Visible = false

task.spawn(function()
    showSplash(function()
        -- Revalidation SYNCHRONE au démarrage : nettoie les accès révoqués/expirés
        -- avant de décider si on montre la key screen ou le hub
        if hasAny() then revalidateAllAccess() end

        if not hasAny() then
            showKeyScreen(function(res)
                if res then revealHub() else revealHub() end
            end)
        else
            revealHub()
        end
    end)
end)

-- Revalidation périodique toutes les 5 min
task.spawn(function()
    while true do
        task.wait(300)
        if hasAny() then
            local changed = revalidateAllAccess()
            if changed then
                if refreshAllLocks then refreshAllLocks() end
                if render then render() end
            end
        end
    end
end)

print("[" .. HUB_NAME .. "] v" .. VERSION .. " chargé — RightShift pour toggle")
