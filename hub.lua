-- ═══════════════════════════════════════════
--  Prism - Voxel Black v3
--  UI fluide : ressorts, voiles de fondu, indicateur glissant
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
local VERSION   = "3.2"
local DISCORD   = "https://discord.gg/tonserveur"

-- ═══════════════ ICÔNES (Roblox asset IDs) ═══════════════
-- Pour utiliser tes propres icônes :
--   1. Va sur create.roblox.com → Development Items → Decals → upload chaque image
--   2. Une fois approuvée, clique dessus, prends l'ID dans l'URL (/catalog/<ID>/...)
--   3. Mets rbxassetid://<ID> ici
-- Les IDs ci-dessous sont des placeholders publics qui marchent, remplace-les par les tiens.
-- NOTE : un asset fraîchement uploadé reste en modération ("Pending") quelques
-- heures — il ne chargera pas tant qu'il n'est pas approuvé. Tant que c'est le cas,
-- le hub bascule automatiquement sur l'icône dessinée équivalente.
local ICONS = {
    discord = "rbxassetid://129766892092914",
    key     = "rbxassetid://139361393292944",
    lock    = "rbxassetid://110211505121111",
    gear    = nil, -- upload une roue dentée et mets son rbxassetid:// ici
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
    bg       = Color3.fromRGB(11, 11, 14),
    bg2      = Color3.fromRGB(15, 15, 19),
    panel    = Color3.fromRGB(20, 20, 25),
    panel2   = Color3.fromRGB(27, 27, 34),
    card     = Color3.fromRGB(21, 21, 27),
    cardHov  = Color3.fromRGB(29, 29, 37),
    border   = Color3.fromRGB(42, 42, 54),
    borderLt = Color3.fromRGB(66, 66, 84),
    accent   = Color3.fromRGB(236, 236, 246),
    accent2  = Color3.fromRGB(170, 170, 188),
    text     = Color3.fromRGB(242, 242, 248),
    dim      = Color3.fromRGB(122, 122, 140),
    dim2     = Color3.fromRGB(78, 78, 96),
    green    = Color3.fromRGB(92, 214, 140),
    red      = Color3.fromRGB(232, 92, 108),
    orange   = Color3.fromRGB(236, 170, 92),
    brand1   = Color3.fromRGB(160, 86, 255),  -- violet
    brand2   = Color3.fromRGB(255, 104, 200), -- rose
}

-- ═══════════════ MOTION ═══════════════
-- FAST : survols · MED : transitions · SLOW : apparitions
-- SPRING : rebond léger (Back) pour les pops · SOFT : boucles douces
local TI_FAST   = TweenInfo.new(0.16, Enum.EasingStyle.Quad,  Enum.EasingDirection.Out)
local TI_MED    = TweenInfo.new(0.28, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local TI_SLOW   = TweenInfo.new(0.45, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local TI_SPRING = TweenInfo.new(0.42, Enum.EasingStyle.Back,  Enum.EasingDirection.Out)
local TI_SOFT   = TweenInfo.new(0.35, Enum.EasingStyle.Sine,  Enum.EasingDirection.InOut)

local WIN_W, WIN_H = 700, 470

-- ═══════════════ GAMES + SCRIPTS ═══════════════
-- Le catalogue est servi par le backend (GET /catalog, éditable dans /admin).
-- EMBEDDED_GAMES ne sert que si le backend ET le cache local sont indisponibles.
-- `pattern`  : motif 2x2 pour l'icône de l'onglet (0/1 par cellule)
-- `placeIds` : liste des PlaceId Roblox du jeu (pour auto-selection au lancement)
local EMBEDDED_GAMES = {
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

-- ═══════════════ CATALOGUE DYNAMIQUE ═══════════════
-- Ordre : backend → dernier catalogue valide en cache (writefile) → EMBEDDED_GAMES.
-- Seules les URLs sous SCRIPT_URL_PREFIXES sont acceptées : un token admin volé
-- ne permet pas de faire exécuter du code hébergé ailleurs.
local GAMES, CATALOG_VERSION, CATALOG_SOURCE, refreshCatalogScripts
do -- helpers du catalogue (portée locale : la limite de 200 locals du chunk est proche)
    local CATALOG_API         = "https://prism-keys.voksy-social-cloud.workers.dev/catalog"
    local CATALOG_FILE        = "prism_catalog.json"
    local CATALOG_TIMEOUT     = 5 -- secondes
    local SCRIPT_URL_PREFIXES = { "https://raw.githubusercontent.com/MelZze/Prism/" }
    local SETTINGS_TYPES      = { esp = true, aim = true }

    -- GET avec délai max (la requête tourne dans un thread séparé)
    local function httpGetBody(url, timeout)
        local done, body, err = false, nil, nil
        task.spawn(function()
            local fn, fnName = getHttpFunction()
            if fn then
                local ok, resp = pcall(fn, { Url = url, Method = "GET" })
                if not ok then
                    err = "http_exception (" .. fnName .. "): " .. tostring(resp)
                elseif not resp then
                    err = "no_response (" .. fnName .. ")"
                else
                    local status = resp.StatusCode or resp.status_code or resp.Status or 0
                    local rbody  = resp.Body or resp.body or ""
                    if status >= 200 and status < 300 then
                        body = rbody
                    else
                        err = "http_" .. tostring(status) .. ": " .. tostring(rbody):sub(1, 150)
                    end
                end
            else
                local ok, res = pcall(function() return game:HttpGet(url) end)
                if ok then body = res else err = "HttpGet: " .. tostring(res) end
            end
            done = true
        end)
        local waited = 0
        while not done and waited < timeout do
            waited = waited + task.wait(0.05)
        end
        if not done then return nil, "timeout (" .. timeout .. "s)" end
        return body, err
    end

    local function isAllowedScriptUrl(u)
        if type(u) ~= "string" or u:find("%s") then return false end
        for _, p in ipairs(SCRIPT_URL_PREFIXES) do
            if #u > #p and u:sub(1, #p) == p then return true end
        end
        return false
    end

    local function sanitizePattern(p)
        local default = {{1,1},{1,1}}
        if type(p) ~= "table" then return default end
        local out = {}
        for r = 1, 2 do
            local row = p[r]
            if type(row) ~= "table" then return default end
            out[r] = {}
            for c = 1, 2 do
                if row[c] ~= 0 and row[c] ~= 1 then return default end
                out[r][c] = row[c]
            end
        end
        return out
    end

    -- Valide un catalogue décodé ; renvoie la liste de jeux ou nil + raison
    local function sanitizeCatalog(data)
        if type(data) ~= "table" or type(data.games) ~= "table" then
            return nil, "format invalide (games manquant)"
        end
        local games, seen = {}, {}
        for _, g in ipairs(data.games) do
            local ok = type(g) == "table" and g.enabled ~= false
                and type(g.name) == "string" and g.name ~= "" and #g.name <= 40
                and string.lower(g.name) ~= "global" and not seen[g.name]
            if ok then
                seen[g.name] = true
                local placeIds = {}
                if type(g.placeIds) == "table" then
                    for _, id in ipairs(g.placeIds) do
                        if type(id) == "number" and id > 0 and id % 1 == 0 then table.insert(placeIds, id) end
                    end
                end
                local scripts = {}
                if type(g.scripts) == "table" then
                    for _, s in ipairs(g.scripts) do
                        if type(s) == "table" and s.enabled ~= false and type(s.name) == "string" and s.name ~= "" then
                            if isAllowedScriptUrl(s.url) then
                                table.insert(scripts, {
                                    name     = s.name,
                                    desc     = type(s.desc) == "string" and s.desc or "",
                                    url      = s.url,
                                    settings = (type(s.settings) == "string" and SETTINGS_TYPES[s.settings]) and s.settings or nil,
                                })
                            else
                                warn("[Prism:Catalog] URL refusée (" .. g.name .. " / " .. s.name .. ") : " .. tostring(s.url))
                            end
                        end
                    end
                end
                table.insert(games, { name = g.name, pattern = sanitizePattern(g.pattern), placeIds = placeIds, scripts = scripts })
            end
        end
        if #games == 0 then return nil, "aucun jeu valide" end
        return games
    end

    local function decodeJson(raw)
        local ok, data = pcall(function() return HttpService:JSONDecode(raw) end)
        if ok then return data end
        return nil
    end

    -- Backend uniquement ; met le cache à jour si le catalogue est valide
    local function fetchRemoteCatalog()
        local body, err = httpGetBody(CATALOG_API, CATALOG_TIMEOUT)
        if not body then return nil, err end
        local data = decodeJson(body)
        if not data then return nil, "bad_json: " .. tostring(body):sub(1, 100) end
        local games, why = sanitizeCatalog(data)
        if not games then return nil, "catalogue rejeté : " .. why end
        if writefile then pcall(writefile, CATALOG_FILE, body) end
        return games, data.version
    end

    local function readCachedCatalog()
        if not (readfile and isfile) then return nil end
        local ok, raw = pcall(function() return isfile(CATALOG_FILE) and readfile(CATALOG_FILE) or nil end)
        if not ok or not raw then return nil end
        local data = decodeJson(raw)
        if not data then return nil end
        local games = sanitizeCatalog(data)
        if games then return games, data.version end
        return nil
    end

    do
        local games, versionOrErr = fetchRemoteCatalog()
        if games then
            GAMES, CATALOG_VERSION, CATALOG_SOURCE = games, versionOrErr, "backend"
        else
            warn("[Prism:Catalog] backend indisponible : " .. tostring(versionOrErr))
            local cached, cachedVersion = readCachedCatalog()
            if cached then
                GAMES, CATALOG_VERSION, CATALOG_SOURCE = cached, cachedVersion, "cache local"
            else
                GAMES, CATALOG_VERSION, CATALOG_SOURCE = EMBEDDED_GAMES, nil, "embarqué"
            end
        end
        print("[Prism:Catalog]", #GAMES, "jeux · source :", CATALOG_SOURCE, "· v" .. tostring(CATALOG_VERSION or "-"))
    end

    -- Rafraîchit les scripts des jeux déjà affichés (les onglets restent ceux du lancement).
    -- Renvoie true si une nouvelle version a été appliquée.
    function refreshCatalogScripts()
        local games, version = fetchRemoteCatalog()
        if not games or version == nil or version == CATALOG_VERSION then return false end
        local byName = {}
        for _, g in ipairs(games) do byName[g.name] = g end
        local shown = {}
        for _, g in ipairs(GAMES) do
            shown[g.name] = true
            local fresh = byName[g.name]
            if fresh then
                g.scripts, g.pattern, g.placeIds = fresh.scripts, fresh.pattern, fresh.placeIds
            else
                g.scripts = {}
            end
        end
        for name in pairs(byName) do
            if not shown[name] then
                print("[Prism:Catalog] nouveau jeu « " .. name .. " » : visible au prochain lancement")
            end
        end
        CATALOG_VERSION, CATALOG_SOURCE = version, "backend"
        print("[Prism:Catalog] catalogue v" .. tostring(version) .. " appliqué")
        return true
    end
end -- helpers du catalogue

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
local showKeyDialog, showKeyScreen, refreshAllLocks, render, showMyKeysDialog, showScriptSettings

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

local function getScale(obj)
    local s = obj:FindFirstChild("MotionScale")
    if not s then
        s = Instance.new("UIScale")
        s.Name = "MotionScale"
        s.Parent = obj
    end
    return s
end

-- Retour tactile : le bouton s'enfonce au clic et rebondit au relâchement
local function pressable(btn)
    local sc = getScale(btn)
    btn.MouseButton1Down:Connect(function() tween(sc, TI_FAST, { Scale = 0.94 }) end)
    btn.MouseButton1Up:Connect(function() tween(sc, TI_SPRING, { Scale = 1 }) end)
    btn.MouseLeave:Connect(function() tween(sc, TI_MED, { Scale = 1 }) end)
end

-- Dégradé de marque violet → rose
local function brandGradient(parent, rot)
    local g = Instance.new("UIGradient")
    g.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0.0, C.brand1),
        ColorSequenceKeypoint.new(0.5, C.brand2),
        ColorSequenceKeypoint.new(1.0, C.brand1),
    })
    g.Rotation = rot or 0
    g.Parent = parent
    return g
end

-- Fait tourner un dégradé en boucle (s'arrête quand l'objet disparaît)
local function spinGradient(g, period)
    task.spawn(function()
        while g.Parent do
            g.Rotation = 0
            local t = TweenService:Create(g, TweenInfo.new(period or 3, Enum.EasingStyle.Linear), { Rotation = 360 })
            t:Play()
            t.Completed:Wait()
        end
    end)
end

-- Voile opaque posé AU-DESSUS du contenu d'un cadre : permet de faire apparaître /
-- disparaître tout un panneau (enfants compris) sans CanvasGroup.
local function makeVeil(frame, startTransparency)
    local v = Instance.new("Frame")
    v.Name = "Veil"
    v.Size = UDim2.fromScale(1, 1)
    v.BackgroundColor3 = frame.BackgroundColor3
    v.BackgroundTransparency = startTransparency or 0
    v.BorderSizePixel = 0
    v.ZIndex = 500
    v.Active = false
    v.Parent = frame
    local fc = frame:FindFirstChildOfClass("UICorner")
    if fc then corner(v, fc.CornerRadius.Offset) end
    return v
end

-- Apparition : léger zoom avec rebond + fondu du contenu
local function popIn(frame)
    local sc = getScale(frame)
    sc.Scale = 0.9
    local veil = makeVeil(frame, 0)
    tween(sc, TI_SPRING, { Scale = 1 })
    tween(veil, TI_MED, { BackgroundTransparency = 1 })
    task.delay(0.35, function() if veil.Parent then veil:Destroy() end end)
end

-- Disparition : le contenu se fond, puis le cadre rétrécit et s'efface (~0.25 s)
local function popOut(frame)
    local sc = getScale(frame)
    local veil = makeVeil(frame, 1)
    tween(veil, TweenInfo.new(0.1, Enum.EasingStyle.Quad), { BackgroundTransparency = 0 })
    task.delay(0.1, function()
        if not frame.Parent then return end
        for _, ch in ipairs(frame:GetChildren()) do
            if ch:IsA("GuiObject") and ch ~= veil then ch.Visible = false end
        end
        local st = frame:FindFirstChildOfClass("UIStroke")
        if st then tween(st, TI_FAST, { Transparency = 1 }) end
        tween(veil, TI_FAST, { BackgroundTransparency = 1 })
        tween(frame, TI_FAST, { BackgroundTransparency = 1 })
        tween(sc, TI_FAST, { Scale = 0.92 })
    end)
end

-- Ombre douce : anneaux superposés de plus en plus larges et transparents
local function softShadow(frame, radius)
    for i, cfg in ipairs({ {4, 0.82}, {10, 0.9}, {18, 0.95} }) do
        local s = Instance.new("Frame")
        s.Name = "Shadow" .. i
        s.AnchorPoint = Vector2.new(0.5, 0.5)
        s.Position = UDim2.new(0.5, 0, 0.5, 3)
        s.Size = UDim2.new(1, cfg[1], 1, cfg[1])
        s.BackgroundTransparency = 1
        s.ZIndex = 0
        s.Parent = frame
        corner(s, (radius or 12) + cfg[1] / 2)
        local st = Instance.new("UIStroke")
        st.Color = Color3.new(0, 0, 0)
        st.Thickness = cfg[1] / 2
        st.Transparency = cfg[2]
        st.Parent = s
    end
end

-- Label rapide
local function label(parent, text, size, color, font, xAlign)
    local l = Instance.new("TextLabel")
    l.BackgroundTransparency = 1
    l.Text = text or ""
    l.TextSize = size or 12
    l.TextColor3 = color or C.text
    l.Font = font or Enum.Font.Gotham
    l.TextXAlignment = xAlign or Enum.TextXAlignment.Left
    l.Parent = parent
    return l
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

-- iconKey / iconLock / iconDiscord / iconGear fallbacks sont définis plus bas
local iconKey_img, iconLock_img, iconDiscord_img, iconGear_img

-- ═══════════════ ICÔNES DESSINÉES (fallback propre, sans asset) ═══════════════
-- Techniques : UICorner(1,0) = cercle · UIStroke sur fond transparent = anneau
--              Frame.Rotation = dents de l'engrenage orientées autour du centre.

-- Petit helper : conteneur centré
local function iconBox(parent, w, h)
    local c = Instance.new("Frame")
    c.AnchorPoint = Vector2.new(0.5, 0.5)
    c.Position = UDim2.fromScale(0.5, 0.5)
    c.Size = UDim2.fromOffset(w, h)
    c.BackgroundTransparency = 1
    c.Parent = parent
    return c
end
-- Petit helper : rectangle plein
local function bar(parent, x, y, w, h, color, radius, rot)
    local f = Instance.new("Frame")
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Position = UDim2.new(0, x, 0, y)
    f.Size = UDim2.fromOffset(w, h)
    f.BackgroundColor3 = color
    f.BorderSizePixel = 0
    f.Rotation = rot or 0
    f.Parent = parent
    if radius then
        local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, radius); c.Parent = f
    end
    return f
end
-- Petit helper : anneau (cercle creux)
local function ring(parent, cx, cy, size, color, thickness)
    local f = Instance.new("Frame")
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Position = UDim2.new(0, cx, 0, cy)
    f.Size = UDim2.fromOffset(size, size)
    f.BackgroundTransparency = 1
    f.Parent = parent
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(1, 0); c.Parent = f
    local s = Instance.new("UIStroke")
    s.Color = color; s.Thickness = thickness; s.Parent = f
    return f
end

-- ── CLÉ : anneau + tige + 2 dents ──
local function iconKey(parent, color)
    color = color or Color3.fromRGB(235, 235, 245)
    local c = iconBox(parent, 20, 20)
    ring(c, 5, 10, 9, color, 2)          -- tête
    bar(c, 12, 10, 10, 2, color)          -- tige
    bar(c, 14, 12.5, 2, 5, color)         -- dent 1
    bar(c, 17, 12, 2, 4, color)           -- dent 2
    return c
end

-- ── CADENAS : anse (anneau masqué en bas) + corps + trou de serrure ──
local function iconLock(parent, color)
    color = color or Color3.fromRGB(235, 235, 245)
    local c = iconBox(parent, 18, 18)
    -- Anse : anneau dont la moitié basse est recouverte par le corps
    ring(c, 9, 6.5, 10, color, 2)
    -- Corps plein
    local body = bar(c, 9, 12, 14, 10, color, 3)
    -- Trou de serrure (petit cercle + fente) en "creux" : couleur du parent
    local holeCol = parent.BackgroundColor3 or Color3.fromRGB(20, 20, 26)
    local hole = Instance.new("Frame")
    hole.AnchorPoint = Vector2.new(0.5, 0.5)
    hole.Position = UDim2.new(0, 9, 0, 11)
    hole.Size = UDim2.fromOffset(3, 3)
    hole.BackgroundColor3 = holeCol
    hole.BorderSizePixel = 0
    hole.ZIndex = (body.ZIndex or 1) + 1
    hole.Parent = c
    local hc = Instance.new("UICorner"); hc.CornerRadius = UDim.new(1, 0); hc.Parent = hole
    local slot = bar(c, 9, 13.5, 2, 3, holeCol)
    slot.ZIndex = (body.ZIndex or 1) + 1
    return c
end

-- ── DISCORD : corps arrondi + 2 yeux + 2 pointes basses ──
local function iconDiscord(parent, color)
    color = color or Color3.fromRGB(135, 145, 240)
    local c = iconBox(parent, 22, 18)
    -- Pointes basses (avant le corps pour passer dessous)
    bar(c, 4.5, 14, 5, 5, color, 1, -28)
    bar(c, 17.5, 14, 5, 5, color, 1, 28)
    -- Corps
    local body = bar(c, 11, 9, 20, 14, color, 7)
    -- Yeux (couleur du fond parent pour l'effet "creux")
    local eyeCol = parent.BackgroundColor3 or Color3.fromRGB(18, 18, 22)
    local eyeZ = (body.ZIndex or 1) + 1
    local eL = bar(c, 7.5, 9, 4, 5, eyeCol)
    eL.ZIndex = eyeZ
    local ecL = Instance.new("UICorner"); ecL.CornerRadius = UDim.new(1, 0); ecL.Parent = eL
    local eR = bar(c, 14.5, 9, 4, 5, eyeCol)
    eR.ZIndex = eyeZ
    local ecR = Instance.new("UICorner"); ecR.CornerRadius = UDim.new(1, 0); ecR.Parent = eR
    return c
end

-- ── ENGRENAGE : anneau + 8 dents réparties autour ──
local function iconGear(parent, color)
    color = color or Color3.fromRGB(235, 235, 245)
    local c = iconBox(parent, 20, 20)
    -- 8 dents autour du centre
    for i = 0, 7 do
        local a = math.rad(i * 45)
        bar(c, 10 + math.cos(a) * 7.5, 10 + math.sin(a) * 7.5, 5, 4, color, 1, i * 45)
    end
    -- Corps : anneau épais (le centre creux fait le trou de l'engrenage)
    ring(c, 10, 10, 11, color, 3)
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
-- Si l'asset n'est pas renseigné OU pas encore approuvé, on dessine l'icône.
local function iconOrDraw(parent, assetId, color, sizePx, drawFn)
    if not assetId then return drawFn(parent, color) end
    return iconImageWithFallback(parent, assetId, color, sizePx, drawFn)
end

iconKey_img     = function(parent, color) return iconOrDraw(parent, ICONS.key,     color, 18, iconKey) end
iconLock_img    = function(parent, color) return iconOrDraw(parent, ICONS.lock,    color, 14, iconLock) end
iconDiscord_img = function(parent, color) return iconOrDraw(parent, ICONS.discord, color, 20, iconDiscord) end
iconGear_img    = function(parent, color) return iconOrDraw(parent, ICONS.gear,    color, 18, iconGear) end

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
gui.DisplayOrder = 2147483647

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
main.Position = UDim2.fromScale(0.5, 0.5)
main.Size = UDim2.fromOffset(WIN_W, WIN_H)
main.BackgroundColor3 = C.bg
main.BorderSizePixel = 0
main.Parent = gui
corner(main, 14)
stroke(main, C.border, 1, 0.15)
softShadow(main, 14)
local mainScale = getScale(main)

-- ═══════════════ DRAG (lissé) ═══════════════
local dragging, dragStart, startPos
local dragZone = Instance.new("Frame")
dragZone.Name = "DragZone"
dragZone.Size = UDim2.new(1, 0, 0, 70)
dragZone.BackgroundTransparency = 1
dragZone.Parent = main

dragZone.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
    or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPos = main.Position
    end
end)
UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1
    or input.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end)
UserInputService.InputChanged:Connect(function(input)
    if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
    or input.UserInputType == Enum.UserInputType.Touch) then
        local d = input.Position - dragStart
        tween(main, TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
            Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X,
                                 startPos.Y.Scale, startPos.Y.Offset + d.Y),
        })
    end
end)

-- ═══════════════ SIDEBAR ═══════════════
local SIDEBAR_W = 196
local sidebar = Instance.new("Frame")
sidebar.Name = "Sidebar"
sidebar.Size = UDim2.new(0, SIDEBAR_W, 1, 0)
sidebar.BackgroundColor3 = C.bg2
sidebar.BorderSizePixel = 0
sidebar.Parent = main
corner(sidebar, 14)

local sbMask = Instance.new("Frame") -- masque l'arrondi côté droit
sbMask.Size = UDim2.new(0, 16, 1, 0)
sbMask.Position = UDim2.new(1, -16, 0, 0)
sbMask.BackgroundColor3 = C.bg2
sbMask.BorderSizePixel = 0
sbMask.Parent = sidebar

local sbDivider = Instance.new("Frame")
sbDivider.Size = UDim2.new(0, 1, 1, 0)
sbDivider.Position = UDim2.new(1, 0, 0, 0)
sbDivider.BackgroundColor3 = C.border
sbDivider.BackgroundTransparency = 0.3
sbDivider.BorderSizePixel = 0
sbDivider.Parent = sidebar

-- Logo : cube au dégradé tournant
local logo = Instance.new("Frame")
logo.Position = UDim2.fromOffset(18, 19)
logo.Size = UDim2.fromOffset(36, 36)
logo.BackgroundColor3 = Color3.new(1, 1, 1)
logo.BorderSizePixel = 0
logo.Parent = sidebar
corner(logo, 10)
spinGradient(brandGradient(logo, 45), 4)

local logoIn = Instance.new("Frame")
logoIn.AnchorPoint = Vector2.new(0.5, 0.5)
logoIn.Position = UDim2.fromScale(0.5, 0.5)
logoIn.Size = UDim2.fromOffset(14, 14)
logoIn.BackgroundColor3 = C.bg2
logoIn.BorderSizePixel = 0
logoIn.Parent = logo
corner(logoIn, 4)

local sbTitle = label(sidebar, HUB_NAME, 18, Color3.new(1, 1, 1), Enum.Font.GothamBold)
sbTitle.Position = UDim2.fromOffset(64, 17)
sbTitle.Size = UDim2.new(1, -74, 0, 20)
spinGradient(brandGradient(sbTitle, 0), 3)

local verPill = Instance.new("TextLabel")
verPill.Position = UDim2.fromOffset(64, 40)
verPill.Size = UDim2.fromOffset(50, 16)
verPill.BackgroundColor3 = C.panel2
verPill.BorderSizePixel = 0
verPill.Text = "v" .. VERSION
verPill.TextColor3 = C.dim
verPill.Font = Enum.Font.GothamBold
verPill.TextSize = 10
verPill.Parent = sidebar
corner(verPill, 5)

local sbSep = Instance.new("Frame")
sbSep.Position = UDim2.fromOffset(16, 74)
sbSep.Size = UDim2.new(1, -32, 0, 1)
sbSep.BackgroundColor3 = C.border
sbSep.BackgroundTransparency = 0.4
sbSep.BorderSizePixel = 0
sbSep.Parent = sidebar

local gamesLbl = label(sidebar, "JEUX", 10, C.dim2, Enum.Font.GothamBold)
gamesLbl.Position = UDim2.fromOffset(20, 84)
gamesLbl.Size = UDim2.new(1, -40, 0, 14)

-- Liste d'onglets : un holder avec layout + un indicateur qui glisse dessous
local TAB_H, TAB_GAP = 38, 4
local tabScroll = Instance.new("ScrollingFrame")
tabScroll.Position = UDim2.fromOffset(10, 104)
tabScroll.Size = UDim2.new(1, -20, 1, -(104 + 184))
tabScroll.BackgroundTransparency = 1
tabScroll.BorderSizePixel = 0
tabScroll.ScrollBarThickness = 2
tabScroll.ScrollBarImageColor3 = C.border
tabScroll.CanvasSize = UDim2.new()
tabScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
tabScroll.Parent = sidebar

local tabIndicator = Instance.new("Frame")
tabIndicator.Name = "Indicator"
tabIndicator.Size = UDim2.new(1, 0, 0, TAB_H)
tabIndicator.BackgroundColor3 = C.panel2
tabIndicator.BorderSizePixel = 0
tabIndicator.ZIndex = 1
tabIndicator.Visible = false
tabIndicator.Parent = tabScroll
corner(tabIndicator, 9)

local indBar = Instance.new("Frame")
indBar.AnchorPoint = Vector2.new(0, 0.5)
indBar.Position = UDim2.new(0, 0, 0.5, 0)
indBar.Size = UDim2.fromOffset(3, 18)
indBar.BackgroundColor3 = Color3.new(1, 1, 1)
indBar.BorderSizePixel = 0
indBar.ZIndex = 1
indBar.Parent = tabIndicator
corner(indBar, 2)
spinGradient(brandGradient(indBar, 90), 3)

local tabHolder = Instance.new("Frame")
tabHolder.Size = UDim2.new(1, 0, 0, 0)
tabHolder.AutomaticSize = Enum.AutomaticSize.Y
tabHolder.BackgroundTransparency = 1
tabHolder.ZIndex = 2
tabHolder.Parent = tabScroll

local tabLayout = Instance.new("UIListLayout")
tabLayout.Padding = UDim.new(0, TAB_GAP)
tabLayout.SortOrder = Enum.SortOrder.LayoutOrder
tabLayout.Parent = tabHolder

local function moveIndicator(index, instant)
    if not index then tabIndicator.Visible = false; return end
    local pos = UDim2.new(0, 0, 0, (index - 1) * (TAB_H + TAB_GAP))
    if instant or not tabIndicator.Visible then
        tabIndicator.Position = pos
        tabIndicator.Visible = true
        local s = getScale(tabIndicator)
        s.Scale = 0.92
        tween(s, TI_SPRING, { Scale = 1 })
    else
        tween(tabIndicator, TI_SPRING, { Position = pos })
    end
end

-- ═══════════════ BAS DE SIDEBAR : profil + actions ═══════════════
local profile = Instance.new("Frame")
profile.AnchorPoint = Vector2.new(0, 1)
profile.Position = UDim2.new(0, 10, 1, -128)
profile.Size = UDim2.new(1, -20, 0, 48)
profile.BackgroundColor3 = C.panel
profile.BorderSizePixel = 0
profile.Parent = sidebar
corner(profile, 10)
stroke(profile, C.border, 1, 0.5)

local avatar = Instance.new("ImageLabel")
avatar.Position = UDim2.fromOffset(8, 8)
avatar.Size = UDim2.fromOffset(32, 32)
avatar.BackgroundColor3 = C.panel2
avatar.BorderSizePixel = 0
avatar.Parent = profile
corner(avatar, 16)
task.spawn(function()
    local ok, img = pcall(function()
        return Players:GetUserThumbnailAsync(player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
    end)
    if ok and img then avatar.Image = img end
end)

local profName = label(profile, player.DisplayName, 12, C.text, Enum.Font.GothamBold)
profName.Position = UDim2.fromOffset(48, 8)
profName.Size = UDim2.new(1, -56, 0, 16)
profName.TextTruncate = Enum.TextTruncate.AtEnd

local profileStatus = label(profile, "Aucun accès", 10, C.dim, Enum.Font.Gotham)
profileStatus.Position = UDim2.fromOffset(48, 25)
profileStatus.Size = UDim2.new(1, -56, 0, 14)
profileStatus.TextTruncate = Enum.TextTruncate.AtEnd

local function updateProfileStatus()
    if hasGlobal() then
        profileStatus.Text = "Global · " .. formatExpiry(access.global)
        profileStatus.TextColor3 = (expiryLevel(access.global) == "warn") and C.orange or C.green
    else
        local n = 0
        for _, e in pairs(access.games) do if stillValid(e) then n = n + 1 end end
        if n > 0 then
            profileStatus.Text = n .. " jeu" .. (n > 1 and "x" or "") .. " débloqué" .. (n > 1 and "s" or "")
            profileStatus.TextColor3 = C.green
        else
            profileStatus.Text = "Aucun accès"
            profileStatus.TextColor3 = C.dim
        end
    end
end

-- Bouton d'action de la sidebar (icône + texte, survol + press)
local function sideButton(text, posY, drawIcon, iconColor)
    local b = Instance.new("TextButton")
    b.AnchorPoint = Vector2.new(0, 1)
    b.Position = UDim2.new(0, 10, 1, posY)
    b.Size = UDim2.new(1, -20, 0, 34)
    b.BackgroundColor3 = C.panel
    b.BackgroundTransparency = 1
    b.Text = ""
    b.AutoButtonColor = false
    b.BorderSizePixel = 0
    b.Parent = sidebar
    corner(b, 9)

    local ib = Instance.new("Frame")
    ib.BackgroundTransparency = 1
    ib.Position = UDim2.fromOffset(6, 0)
    ib.Size = UDim2.new(0, 28, 1, 0)
    ib.Parent = b
    drawIcon(ib, iconColor or C.dim)

    local l = label(b, text, 12, C.dim, Enum.Font.GothamSemibold)
    l.Position = UDim2.fromOffset(38, 0)
    l.Size = UDim2.new(1, -44, 1, 0)

    b.MouseEnter:Connect(function()
        tween(b, TI_FAST, { BackgroundTransparency = 0 })
        tween(l, TI_FAST, { TextColor3 = C.text })
    end)
    b.MouseLeave:Connect(function()
        tween(b, TI_FAST, { BackgroundTransparency = 1 })
        tween(l, TI_FAST, { TextColor3 = C.dim })
    end)
    pressable(b)
    return b, l
end

local myKeysBtn            = sideButton("Mes clés",        -86, iconKey_img,     C.accent)
local addKeyBtn            = sideButton("Ajouter une clé", -48, iconPlus,        C.accent)
local discordBtn, dcLbl    = sideButton("Discord",         -10, iconDiscord_img, Color3.fromRGB(135, 145, 240))

myKeysBtn.MouseButton1Click:Connect(function() showMyKeysDialog() end)
addKeyBtn.MouseButton1Click:Connect(function()
    showKeyDialog({
        title = "Ajouter une clé",
        sub   = "Clé globale ou clé d'un jeu spécifique",
    }, function()
        refreshAllLocks()
        render()
    end)
end)
discordBtn.MouseButton1Click:Connect(function()
    pcall(function() setclipboard(DISCORD) end)
    dcLbl.Text = "Lien copié !"
    task.delay(1.5, function() if dcLbl.Parent then dcLbl.Text = "Discord" end end)
end)

-- ═══════════════ ZONE DROITE ═══════════════
local right = Instance.new("Frame")
right.Name = "Right"
right.Position = UDim2.new(0, SIDEBAR_W, 0, 0)
right.Size = UDim2.new(1, -SIDEBAR_W, 1, 0)
right.BackgroundTransparency = 1
right.Parent = main

local pageTitle = label(right, DEFAULT_GAME, 21, C.text, Enum.Font.GothamBold)
pageTitle.Position = UDim2.fromOffset(24, 16)
pageTitle.Size = UDim2.new(1, -130, 0, 26)

local pageSub = label(right, "", 11, C.dim, Enum.Font.Gotham)
pageSub.Position = UDim2.fromOffset(24, 43)
pageSub.Size = UDim2.new(1, -130, 0, 14)

-- Boutons fenêtre (icônes dessinées)
local function winButton(posX, drawFn, hoverCol)
    local b = Instance.new("TextButton")
    b.AnchorPoint = Vector2.new(1, 0)
    b.Position = UDim2.new(1, posX, 0, 18)
    b.Size = UDim2.fromOffset(30, 30)
    b.BackgroundColor3 = C.panel
    b.Text = ""
    b.AutoButtonColor = false
    b.BorderSizePixel = 0
    b.ZIndex = 3
    b.Parent = right
    corner(b, 8)
    local parts = drawFn(b)
    local function tint(col) for _, p in ipairs(parts) do tween(p, TI_FAST, { BackgroundColor3 = col }) end end
    b.MouseEnter:Connect(function() tween(b, TI_FAST, { BackgroundColor3 = hoverCol }); tint(C.text) end)
    b.MouseLeave:Connect(function() tween(b, TI_FAST, { BackgroundColor3 = C.panel }); tint(C.dim) end)
    pressable(b)
    return b
end
local function lineBar(parent, w, h, rot)
    local f = Instance.new("Frame")
    f.AnchorPoint = Vector2.new(0.5, 0.5)
    f.Position = UDim2.fromScale(0.5, 0.5)
    f.Size = UDim2.fromOffset(w, h)
    f.Rotation = rot or 0
    f.BackgroundColor3 = C.dim
    f.BorderSizePixel = 0
    f.ZIndex = 4
    f.Parent = parent
    corner(f, 1)
    return f
end
local closeBtn = winButton(-20, function(b) return { lineBar(b, 12, 2, 45), lineBar(b, 12, 2, -45) } end, C.red)
local minBtn   = winButton(-56, function(b) return { lineBar(b, 12, 2, 0) } end, C.cardHov)

-- ═══════════════ RECHERCHE ═══════════════
local searchBar = Instance.new("Frame")
searchBar.Position = UDim2.fromOffset(20, 76)
searchBar.Size = UDim2.new(1, -40, 0, 38)
searchBar.BackgroundColor3 = C.panel
searchBar.BorderSizePixel = 0
searchBar.Parent = right
corner(searchBar, 10)
local searchStroke = stroke(searchBar, C.border, 1, 0.4)

-- Loupe dessinée : anneau + manche
local mag = Instance.new("Frame")
mag.Position = UDim2.fromOffset(12, 11)
mag.Size = UDim2.fromOffset(16, 16)
mag.BackgroundTransparency = 1
mag.Parent = searchBar
local magRing = Instance.new("Frame")
magRing.Position = UDim2.fromOffset(0, 0)
magRing.Size = UDim2.fromOffset(11, 11)
magRing.BackgroundTransparency = 1
magRing.Parent = mag
corner(magRing, 6)
local magStroke = stroke(magRing, C.dim, 2, 0)
local magHandle = Instance.new("Frame")
magHandle.AnchorPoint = Vector2.new(0.5, 0.5)
magHandle.Position = UDim2.fromOffset(12.5, 12.5)
magHandle.Size = UDim2.fromOffset(6, 2)
magHandle.Rotation = 45
magHandle.BackgroundColor3 = C.dim
magHandle.BorderSizePixel = 0
magHandle.Parent = mag

local searchBox = Instance.new("TextBox")
searchBox.BackgroundTransparency = 1
searchBox.Position = UDim2.fromOffset(38, 0)
searchBox.Size = UDim2.new(1, -50, 1, 0)
searchBox.Text = ""
searchBox.PlaceholderText = "Rechercher un script..."
searchBox.TextColor3 = C.text
searchBox.PlaceholderColor3 = C.dim2
searchBox.Font = Enum.Font.Gotham
searchBox.TextSize = 13
searchBox.TextXAlignment = Enum.TextXAlignment.Left
searchBox.ClearTextOnFocus = false
searchBox.Parent = searchBar

searchBox.Focused:Connect(function()
    tween(searchStroke, TI_FAST, { Color = C.brand1, Transparency = 0.2 })
    tween(searchBar, TI_FAST, { BackgroundColor3 = C.panel2 })
    tween(magStroke, TI_FAST, { Color = C.text })
    tween(magHandle, TI_FAST, { BackgroundColor3 = C.text })
end)
searchBox.FocusLost:Connect(function()
    tween(searchStroke, TI_FAST, { Color = C.border, Transparency = 0.4 })
    tween(searchBar, TI_FAST, { BackgroundColor3 = C.panel })
    tween(magStroke, TI_FAST, { Color = C.dim })
    tween(magHandle, TI_FAST, { BackgroundColor3 = C.dim })
end)

-- ═══════════════ CONTENU ═══════════════
local content = Instance.new("ScrollingFrame")
content.Position = UDim2.fromOffset(20, 126)
content.Size = UDim2.new(1, -40, 1, -140)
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
contentPad.PaddingTop = UDim.new(0, 2)
contentPad.PaddingBottom = UDim.new(0, 10)
contentPad.PaddingLeft = UDim.new(0, 2)
contentPad.PaddingRight = UDim.new(0, 6)
contentPad.Parent = content

-- ═══════════════ BOUTON ROUVRIR (flottant, draggable, halo pulsé) ═══════════════
local reopen = Instance.new("TextButton")
reopen.Position = UDim2.fromOffset(20, 20)
reopen.Size = UDim2.fromOffset(50, 50)
reopen.BackgroundColor3 = C.bg
reopen.Text = ""
reopen.Visible = false
reopen.BorderSizePixel = 0
reopen.AutoButtonColor = false
reopen.Active = true
reopen.Parent = gui
corner(reopen, 14)
local reStroke = stroke(reopen, C.border, 1, 0.2)

local reIcon = Instance.new("Frame")
reIcon.AnchorPoint = Vector2.new(0.5, 0.5)
reIcon.Position = UDim2.fromScale(0.5, 0.5)
reIcon.Size = UDim2.fromOffset(24, 24)
reIcon.BackgroundColor3 = Color3.new(1, 1, 1)
reIcon.BorderSizePixel = 0
reIcon.Parent = reopen
corner(reIcon, 7)
spinGradient(brandGradient(reIcon, 45), 3)

local reIconIn = Instance.new("Frame")
reIconIn.AnchorPoint = Vector2.new(0.5, 0.5)
reIconIn.Position = UDim2.fromScale(0.5, 0.5)
reIconIn.Size = UDim2.fromOffset(9, 9)
reIconIn.BackgroundColor3 = C.bg
reIconIn.BorderSizePixel = 0
reIconIn.Parent = reIcon
corner(reIconIn, 3)

-- Halo : un anneau qui s'élargit et s'efface en boucle tant que le bouton est visible
local halo = Instance.new("Frame")
halo.AnchorPoint = Vector2.new(0.5, 0.5)
halo.Position = UDim2.fromScale(0.5, 0.5)
halo.Size = UDim2.fromScale(1, 1)
halo.BackgroundTransparency = 1
halo.ZIndex = 0
halo.Parent = reopen
corner(halo, 16)
local haloStroke = stroke(halo, C.brand1, 2, 1)
task.spawn(function()
    while reopen.Parent do
        if reopen.Visible then
            halo.Size = UDim2.fromScale(1, 1)
            haloStroke.Transparency = 0.2
            tween(halo, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Size = UDim2.new(1, 22, 1, 22) })
            tween(haloStroke, TweenInfo.new(1.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Transparency = 1 })
            task.wait(1.8)
        else
            task.wait(0.5)
        end
    end
end)

local reScale = getScale(reopen)
reopen.MouseEnter:Connect(function()
    tween(reScale, TI_SPRING, { Scale = 1.08 })
    tween(reStroke, TI_FAST, { Color = C.brand1, Transparency = 0 })
end)
reopen.MouseLeave:Connect(function()
    tween(reScale, TI_MED, { Scale = 1 })
    tween(reStroke, TI_FAST, { Color = C.border, Transparency = 0.2 })
end)

do -- drag du bouton rouvrir (un drag ne déclenche pas l'ouverture)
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
    UserInputService.InputEnded:Connect(function(input)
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
            reopen.Position = UDim2.new(startPos2.X.Scale, startPos2.X.Offset + d.X,
                                        startPos2.Y.Scale, startPos2.Y.Offset + d.Y)
        end
    end)
end

-- ═══════════════ TOASTS ═══════════════
local toastHolder = Instance.new("Frame")
toastHolder.Name = "Toasts"
toastHolder.AnchorPoint = Vector2.new(1, 1)
toastHolder.Position = UDim2.new(1, -18, 1, -18)
toastHolder.Size = UDim2.new(0, 300, 1, -36)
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

    -- Le slot suit le layout ; la carte intérieure glisse librement dedans
    local slot = Instance.new("Frame")
    slot.Size = UDim2.new(1, 0, 0, 62)
    slot.BackgroundTransparency = 1
    slot.LayoutOrder = toastOrder
    slot.ClipsDescendants = false
    slot.Parent = toastHolder

    local toast = Instance.new("Frame")
    toast.Size = UDim2.fromScale(1, 1)
    toast.Position = UDim2.new(1, 40, 0, 0)
    toast.BackgroundColor3 = C.panel
    toast.BorderSizePixel = 0
    toast.Parent = slot
    corner(toast, 12)
    stroke(toast, C.border, 1, 0.3)

    local dot = Instance.new("Frame")
    dot.Position = UDim2.fromOffset(14, 16)
    dot.Size = UDim2.fromOffset(8, 8)
    dot.BackgroundColor3 = accentColor
    dot.BorderSizePixel = 0
    dot.Parent = toast
    corner(dot, 4)

    local t = label(toast, title, 13, C.text, Enum.Font.GothamBold)
    t.Position = UDim2.fromOffset(30, 10)
    t.Size = UDim2.new(1, -40, 0, 18)
    local b = label(toast, body or "", 11, C.dim, Enum.Font.Gotham)
    b.Position = UDim2.fromOffset(30, 29)
    b.Size = UDim2.new(1, -40, 0, 16)
    b.TextTruncate = Enum.TextTruncate.AtEnd

    -- Barre de progression qui se vide pendant la durée d'affichage
    local prog = Instance.new("Frame")
    prog.AnchorPoint = Vector2.new(0, 1)
    prog.Position = UDim2.new(0, 12, 1, -6)
    prog.Size = UDim2.new(1, -24, 0, 2)
    prog.BackgroundColor3 = accentColor
    prog.BackgroundTransparency = 0.3
    prog.BorderSizePixel = 0
    prog.Parent = toast
    corner(prog, 1)

    tween(toast, TI_SPRING, { Position = UDim2.new(0, 0, 0, 0) })
    tween(prog, TweenInfo.new(duration, Enum.EasingStyle.Linear), { Size = UDim2.new(0, 0, 0, 2) })

    task.delay(duration, function()
        if not slot.Parent then return end
        tween(toast, TI_MED, { Position = UDim2.new(1, 40, 0, 0) })
        task.wait(0.25)
        tween(slot, TI_MED, { Size = UDim2.new(1, 0, 0, 0) })
        task.wait(0.3)
        slot:Destroy()
    end)
end

-- ═══════════════ ÉTAT ═══════════════
local currentGame = DEFAULT_GAME
local searchQuery = ""
local keySaved    = false
local tabButtons  = {}

-- ═══════════════ CARD SCRIPT ═══════════════
-- Apparition décalée : chaque card arrive un peu après la précédente
local function staggerIn(frame, index)
    local sc = getScale(frame)
    sc.Scale = 0.96
    local veil = makeVeil(frame, 0)
    veil.BackgroundColor3 = C.bg
    task.delay((index or 0) * 0.045, function()
        if not frame.Parent then return end
        tween(sc, TI_SPRING, { Scale = 1 })
        tween(veil, TI_MED, { BackgroundTransparency = 1 })
        task.delay(0.35, function() if veil.Parent then veil:Destroy() end end)
    end)
end

local function primaryButton(parent, text, w, h)
    local b = Instance.new("TextButton")
    b.Size = UDim2.fromOffset(w, h)
    b.BackgroundColor3 = C.accent
    b.Text = text
    b.TextColor3 = C.bg
    b.Font = Enum.Font.GothamBold
    b.TextSize = 12
    b.AutoButtonColor = false
    b.BorderSizePixel = 0
    b.ZIndex = 3
    b.Parent = parent
    corner(b, 9)
    b.MouseEnter:Connect(function() tween(b, TI_FAST, { BackgroundColor3 = Color3.new(1, 1, 1) }) end)
    b.MouseLeave:Connect(function() tween(b, TI_FAST, { BackgroundColor3 = C.accent }) end)
    pressable(b)
    return b
end

local function addScriptCard(s, gameData, index)
    local name, desc, gameName, url, settingsType = s.name, s.desc, gameData.name, s.url, s.settings

    local card = Instance.new("Frame")
    card.Size = UDim2.new(1, 0, 0, 66)
    card.BackgroundColor3 = C.card
    card.BorderSizePixel = 0
    card.LayoutOrder = index
    card.Parent = content
    corner(card, 12)
    local cStroke = stroke(card, C.border, 1, 0.45)

    -- Survol (détecteur transparent sous les boutons)
    local hover = Instance.new("TextButton")
    hover.Size = UDim2.fromScale(1, 1)
    hover.BackgroundTransparency = 1
    hover.Text = ""
    hover.AutoButtonColor = false
    hover.ZIndex = 1
    hover.Parent = card

    -- Tuile icône du jeu
    local tile = Instance.new("Frame")
    tile.Position = UDim2.fromOffset(13, 13)
    tile.Size = UDim2.fromOffset(40, 40)
    tile.BackgroundColor3 = C.panel2
    tile.BorderSizePixel = 0
    tile.ZIndex = 2
    tile.Parent = card
    corner(tile, 10)
    local tileIcon = iconGame(tile, C.dim, gameData.pattern)
    local tileScale = getScale(tile)

    local nameLbl = label(card, name, 14, C.text, Enum.Font.GothamBold)
    nameLbl.Position = UDim2.fromOffset(66, 14)
    nameLbl.Size = UDim2.new(1, -200, 0, 18)
    nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
    nameLbl.ZIndex = 2

    local subLbl = label(card, desc or "Script", 11, C.dim, Enum.Font.Gotham)
    subLbl.Position = UDim2.fromOffset(66, 34)
    subLbl.Size = UDim2.new(1, -200, 0, 16)
    subLbl.TextTruncate = Enum.TextTruncate.AtEnd
    subLbl.ZIndex = 2

    local runBtn = primaryButton(card, "Exécuter", 92, 34)
    runBtn.AnchorPoint = Vector2.new(1, 0.5)
    runBtn.Position = UDim2.new(1, -14, 0.5, 0)

    -- Engrenage de réglages si le script en a
    if settingsType then
        runBtn.Position = UDim2.new(1, -56, 0.5, 0)
        local gear = Instance.new("TextButton")
        gear.AnchorPoint = Vector2.new(1, 0.5)
        gear.Position = UDim2.new(1, -14, 0.5, 0)
        gear.Size = UDim2.fromOffset(34, 34)
        gear.BackgroundColor3 = C.panel2
        gear.Text = ""
        gear.AutoButtonColor = false
        gear.BorderSizePixel = 0
        gear.ZIndex = 3
        gear.Parent = card
        corner(gear, 9)
        local gIcon = iconGear_img(gear, C.dim)
        local gScale = getScale(gear)
        local function tintGear(col)
            if not gIcon then return end
            if gIcon:IsA("ImageLabel") then
                tween(gIcon, TI_FAST, { ImageColor3 = col })
            else
                for _, part in ipairs(gIcon:GetDescendants()) do
                    if part:IsA("Frame") and part.BackgroundTransparency < 1 then
                        tween(part, TI_FAST, { BackgroundColor3 = col })
                    elseif part:IsA("UIStroke") then
                        tween(part, TI_FAST, { Color = col })
                    end
                end
            end
        end
        gear.MouseEnter:Connect(function()
            tween(gear, TI_FAST, { BackgroundColor3 = C.cardHov })
            tween(gIcon, TI_SPRING, { Rotation = 60 })
            tintGear(C.text)
        end)
        gear.MouseLeave:Connect(function()
            tween(gear, TI_FAST, { BackgroundColor3 = C.panel2 })
            tween(gIcon, TI_MED, { Rotation = 0 })
            tintGear(C.dim)
        end)
        gear.MouseButton1Down:Connect(function() tween(gScale, TI_FAST, { Scale = 0.92 }) end)
        gear.MouseButton1Up:Connect(function() tween(gScale, TI_SPRING, { Scale = 1 }) end)
        gear.MouseButton1Click:Connect(function()
            showScriptSettings(settingsType)
        end)
    end

    local function setTileColor(col)
        for _, p in ipairs(tileIcon:GetChildren()) do
            if p:IsA("Frame") then tween(p, TI_FAST, { BackgroundColor3 = col }) end
        end
    end
    hover.MouseEnter:Connect(function()
        tween(card, TI_FAST, { BackgroundColor3 = C.cardHov })
        tween(cStroke, TI_FAST, { Color = C.borderLt, Transparency = 0.2 })
        tween(tileScale, TI_SPRING, { Scale = 1.06 })
        setTileColor(C.text)
    end)
    hover.MouseLeave:Connect(function()
        tween(card, TI_FAST, { BackgroundColor3 = C.card })
        tween(cStroke, TI_FAST, { Color = C.border, Transparency = 0.45 })
        tween(tileScale, TI_MED, { Scale = 1 })
        setTileColor(C.dim)
    end)

    -- États du bouton
    local busy = false
    local function setRun(text, bg, fg)
        runBtn.Text = text
        tween(runBtn, TI_FAST, { BackgroundColor3 = bg, TextColor3 = fg or C.bg })
    end
    local function resetRun(delay)
        task.delay(delay, function()
            if runBtn.Parent then setRun("Exécuter", C.accent); busy = false end
        end)
    end

    runBtn.MouseButton1Click:Connect(function()
        if busy then return end
        busy = true
        -- Revalidation express contre le backend (clé révoquée ?)
        local entry = access.global or access.games[gameName]
        if entry and not checkEntryStillValid(entry) then
            if access.global == entry then access.global = nil end
            if access.games[gameName] == entry then access.games[gameName] = nil end
            saveAccess()
            refreshAllLocks()
            render()
        end
        if not hasGame(gameName) then
            setRun("Verrouillé", C.red, C.text)
            resetRun(1)
            showKeyDialog({
                title = "Accès requis",
                sub   = "Entre une clé pour " .. gameName .. " ou une clé globale",
            }, function()
                refreshAllLocks()
                render()
            end)
            return
        end

        -- Chargement : points animés
        setRun("•", C.panel2, C.text)
        local loading = true
        task.spawn(function()
            local frames = { "•", "• •", "• • •" }
            local i = 1
            while loading and runBtn.Parent do
                runBtn.Text = frames[i]
                i = i % #frames + 1
                task.wait(0.22)
            end
        end)

        task.spawn(function()
            local okRun, src = pcall(function() return game:HttpGet(url) end)
            local success = false
            if okRun and src then
                local fn = loadstring(src)
                if fn then success = pcall(fn) end
            end
            loading = false
            if success then
                setRun("Lancé", C.green)
                logStat(gameName, name)
            else
                setRun("Erreur", C.red, C.text)
            end
            resetRun(1.6)
        end)
    end)

    staggerIn(card, index)
end

-- ═══════════════ RENDU DE LA LISTE ═══════════════
function render()
    for _, child in ipairs(content:GetChildren()) do
        if child:IsA("Frame") or (child:IsA("TextLabel") and child.Name == "Empty") then
            child:Destroy()
        end
    end

    local count = 0
    local q = string.lower(searchQuery)
    for _, gameData in ipairs(GAMES) do
        if gameData.name == currentGame then
            for _, s in ipairs(gameData.scripts) do
                if q == "" or string.find(string.lower(s.name), q, 1, true)
                or (s.desc and string.find(string.lower(s.desc), q, 1, true)) then
                    addScriptCard(s, gameData, count)
                    count = count + 1
                end
            end
        end
    end

    -- Sous-titre : nombre + statut d'accès
    local base = count == 1 and "1 script" or (count .. " scripts")
    if hasGlobal() then
        base = base .. "  ·  Accès global"
    elseif hasGame(currentGame) then
        base = base .. "  ·  " .. formatExpiry(access.games[currentGame])
    else
        base = base .. "  ·  Verrouillé"
    end
    pageSub.Text = base

    if count == 0 then
        if not hasGame(currentGame) then
            -- Carte d'invitation pour un jeu verrouillé
            local lockCard = Instance.new("Frame")
            lockCard.Name = "LockCard"
            lockCard.Size = UDim2.new(1, 0, 0, 190)
            lockCard.BackgroundColor3 = C.card
            lockCard.BorderSizePixel = 0
            lockCard.Parent = content
            corner(lockCard, 14)
            stroke(lockCard, C.border, 1, 0.4)

            local lockTile = Instance.new("Frame")
            lockTile.AnchorPoint = Vector2.new(0.5, 0)
            lockTile.Position = UDim2.new(0.5, 0, 0, 22)
            lockTile.Size = UDim2.fromOffset(48, 48)
            lockTile.BackgroundColor3 = C.panel2
            lockTile.BorderSizePixel = 0
            lockTile.Parent = lockCard
            corner(lockTile, 14)
            iconLock_img(lockTile, C.text)

            local lt = label(lockCard, currentGame .. " est verrouillé", 15, C.text, Enum.Font.GothamBold, Enum.TextXAlignment.Center)
            lt.Position = UDim2.fromOffset(0, 82)
            lt.Size = UDim2.new(1, 0, 0, 20)
            local ls = label(lockCard, "Ajoute une clé pour ce jeu ou une clé globale.", 11, C.dim, Enum.Font.Gotham, Enum.TextXAlignment.Center)
            ls.Position = UDim2.fromOffset(0, 104)
            ls.Size = UDim2.new(1, 0, 0, 16)

            local unlockBtn = primaryButton(lockCard, "Débloquer", 160, 36)
            unlockBtn.AnchorPoint = Vector2.new(0.5, 0)
            unlockBtn.Position = UDim2.new(0.5, 0, 0, 134)
            unlockBtn.MouseButton1Click:Connect(function()
                showKeyDialog({
                    title = "Débloquer " .. currentGame,
                    sub   = "Entre une clé pour ce jeu ou une clé globale",
                }, function()
                    refreshAllLocks()
                    render()
                end)
            end)
            staggerIn(lockCard, 0)
        else
            local empty = label(content, "Aucun script trouvé", 13, C.dim, Enum.Font.Gotham, Enum.TextXAlignment.Center)
            empty.Name = "Empty"
            empty.Size = UDim2.new(1, 0, 0, 60)
        end
    end
end

-- ═══════════════ ONGLETS ═══════════════
local tabRefs = {} -- [nom] = { btn, index, setState }

local function animateTitle(text)
    if pageTitle.Text == text then return end
    tween(pageTitle, TweenInfo.new(0.1, Enum.EasingStyle.Quad), { TextTransparency = 1 })
    task.delay(0.1, function()
        pageTitle.Text = text
        pageTitle.Position = UDim2.fromOffset(24, 22)
        tween(pageTitle, TI_MED, { TextTransparency = 0, Position = UDim2.fromOffset(24, 16) })
    end)
end

local function selectTab(gameName, instant)
    if not tabRefs[gameName] then return end
    currentGame = gameName
    for n, ref in pairs(tabRefs) do ref.setState() end
    moveIndicator(tabRefs[gameName].index, instant)
    if instant then pageTitle.Text = gameName else animateTitle(gameName) end
    render()
end

local function makeTab(gameData, index)
    local tab = Instance.new("TextButton")
    tab.Size = UDim2.new(1, 0, 0, TAB_H)
    tab.BackgroundColor3 = C.panel
    tab.BackgroundTransparency = 1
    tab.Text = ""
    tab.AutoButtonColor = false
    tab.BorderSizePixel = 0
    tab.LayoutOrder = index
    tab.ZIndex = 2
    tab.Parent = tabHolder
    corner(tab, 9)

    local icBox = Instance.new("Frame")
    icBox.BackgroundTransparency = 1
    icBox.Position = UDim2.fromOffset(8, 0)
    icBox.Size = UDim2.new(0, 24, 1, 0)
    icBox.ZIndex = 3
    icBox.Parent = tab
    local icInner = iconGame(icBox, C.dim, gameData.pattern or {{1,1},{1,1}})

    local lbl = label(tab, gameData.name, 12, C.dim, Enum.Font.GothamSemibold)
    lbl.Position = UDim2.fromOffset(38, 0)
    lbl.Size = UDim2.new(1, -66, 1, 0)
    lbl.TextTruncate = Enum.TextTruncate.AtEnd
    lbl.ZIndex = 3

    local lock = Instance.new("Frame")
    lock.AnchorPoint = Vector2.new(1, 0.5)
    lock.Position = UDim2.new(1, -10, 0.5, 0)
    lock.Size = UDim2.fromOffset(16, 16)
    lock.BackgroundTransparency = 1
    lock.Visible = false
    lock.ZIndex = 3
    lock.Parent = tab
    iconLock_img(lock, C.dim2)

    local function setIcon(col, transp)
        for _, p in ipairs(icInner:GetChildren()) do
            if p:IsA("Frame") then
                tween(p, TI_FAST, { BackgroundColor3 = col, BackgroundTransparency = transp or 0 })
            end
        end
    end

    -- Couleurs selon l'état : actif / débloqué / verrouillé
    local function setState()
        local active = (currentGame == gameData.name)
        local locked = not hasGame(gameData.name)
        lock.Visible = locked
        if active then
            tween(lbl, TI_FAST, { TextColor3 = C.text })
            setIcon(C.text, 0)
        elseif locked then
            tween(lbl, TI_FAST, { TextColor3 = C.dim2 })
            setIcon(C.dim2, 0.4)
        else
            tween(lbl, TI_FAST, { TextColor3 = C.dim })
            setIcon(C.dim, 0)
        end
        tween(tab, TI_FAST, { BackgroundTransparency = 1 })
    end
    setState()

    tabRefs[gameData.name] = { btn = tab, index = index, setState = setState }
    tabButtons[gameData.name] = function(on) if on then selectTab(gameData.name, true) end end

    tab.MouseEnter:Connect(function()
        if currentGame ~= gameData.name and hasGame(gameData.name) then
            tween(tab, TI_FAST, { BackgroundTransparency = 0.5 })
            tween(lbl, TI_FAST, { TextColor3 = C.text })
        end
    end)
    tab.MouseLeave:Connect(function()
        if currentGame ~= gameData.name then setState() end
    end)
    pressable(tab)

    tab.MouseButton1Click:Connect(function()
        if not hasGame(gameData.name) then
            showKeyDialog({
                title = "Débloquer " .. gameData.name,
                sub   = "Entre une clé pour ce jeu ou une clé globale",
            }, function()
                refreshAllLocks()
                render()
            end)
            return
        end
        if currentGame ~= gameData.name then selectTab(gameData.name) end
    end)
end

function refreshAllLocks()
    for _, ref in pairs(tabRefs) do ref.setState() end
    updateProfileStatus()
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
local animating = false

local function showReopen()
    reScale.Scale = 0
    reopen.Visible = true
    tween(reScale, TI_SPRING, { Scale = 1 })
end
local function hideReopen()
    tween(reScale, TI_FAST, { Scale = 0 })
    task.delay(0.16, function() if not isOpen then return end reopen.Visible = false end)
end

local function closeHub()
    if animating or not isOpen then return end
    animating = true
    isOpen = false
    local veil = makeVeil(main, 1)
    tween(veil, TweenInfo.new(0.14, Enum.EasingStyle.Quad), { BackgroundTransparency = 0 })
    tween(mainScale, TI_MED, { Scale = 0.94 })
    tween(blur, TI_MED, { Size = 0 })
    task.wait(0.14)
    tween(main, TI_FAST, { BackgroundTransparency = 1 })
    tween(veil, TI_FAST, { BackgroundTransparency = 1 })
    task.wait(0.16)
    main.Visible = false
    main.BackgroundTransparency = 0
    veil:Destroy()
    showReopen()
    animating = false
end

local function openHub()
    if animating or isOpen then return end
    animating = true
    isOpen = true
    hideReopen()
    local veil = makeVeil(main, 0)
    mainScale.Scale = 0.92
    main.Visible = true
    tween(mainScale, TI_SPRING, { Scale = 1 })
    tween(veil, TI_MED, { BackgroundTransparency = 1 })
    tween(blur, TI_MED, { Size = 10 })
    task.wait(0.3)
    veil:Destroy()
    animating = false
end

closeBtn.MouseButton1Click:Connect(function() task.spawn(closeHub) end)
minBtn.MouseButton1Click:Connect(function() task.spawn(closeHub) end)
reopen.MouseButton1Click:Connect(function()
    if reopen:GetAttribute("_didDrag") then
        reopen:SetAttribute("_didDrag", false)
        return
    end
    task.spawn(openHub)
end)

-- Raccourci clavier
UserInputService.InputBegan:Connect(function(input, gp)
    if gp then return end
    if input.KeyCode == Enum.KeyCode.RightShift then
        if isOpen then task.spawn(closeHub) else task.spawn(openHub) end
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
    popIn(box)

    local function closeDialog()
        popOut(box)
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
        popOut(box)
        tween(overlay, TI_MED, { BackgroundTransparency = 1 })
        task.wait(0.25)
        overlay:Destroy()
    end

    xBtn.MouseButton1Click:Connect(function() task.spawn(closeDlg) end)
    overlay.MouseButton1Click:Connect(function() task.spawn(closeDlg) end)

    -- Intro
    popIn(box)
end

-- ═══════════════ RÉGLAGES DES SCRIPTS (ESP, aimbot) ═══════════════
-- Chaque type de réglages = une table getgenv() partagée avec le script lancé.
-- Les défauts doivent rester identiques à ceux du script correspondant.
local SETTINGS_DEFS = {
    esp = { title = "Réglages ESP", genvKey = "PrismESPConfig", defaults = {
    enabled = true, boxType = "full", boxFill = false, skeleton = false, headCircle = false,
    name = true, distance = true, healthBar = true, tracer = false, tracerOrigin = "bottom",
    teamCheck = false, maxDistance = 1000, rainbow = false, textSize = 13,
    colEnemy = {235,90,100}, colTeam = {90,200,130}, colName = {240,240,245},
    colDistance = {170,170,185}, colSkeleton = {235,235,245}, colTracer = {235,90,100},
    colHead = {235,235,245}, healthHigh = {90,210,130}, healthLow = {220,90,100},
    }},
    aim = { title = "Réglages Aimbot", genvKey = "PrismAimConfig", defaults = {
        enabled = true, activation = "hold", aimKey = "MouseButton2", toggleKey = "RightAlt",
        targetPart = "head", fov = 120, showFov = true, smoothing = "medium",
        wallCheck = true, teamCheck = true, sticky = true, maxDistance = 1000,
        colFov = {240,240,245}, colLocked = {235,90,100},
    }},
}

local SWATCHES = {
    {235,90,100}, {235,150,90}, {235,215,90}, {120,220,120}, {90,200,180},
    {90,160,235}, {150,120,235}, {220,110,210}, {240,240,245}, {120,120,135},
}

local function getSettingsCfg(def)
    local g = (getgenv and getgenv()) or _G
    g[def.genvKey] = g[def.genvKey] or {}
    local cfg = g[def.genvKey]
    for k, v in pairs(def.defaults) do
        if cfg[k] == nil then cfg[k] = v end
    end
    return cfg
end

function showScriptSettings(kind)
    local def = SETTINGS_DEFS[kind]
    if not def then return end
    local CFG = getSettingsCfg(def)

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
    title.Text = def.title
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
    if kind == "aim" then
    sectionHeader("GÉNÉRAL")
    toggleRow("Armé (" .. tostring(CFG.toggleKey) .. ")", "enabled")
    segmentRow("Activation", "activation", {
        {label="Maintenir", value="hold"}, {label="Basculer", value="toggle"},
    })
    segmentRow("Touche", "aimKey", {
        {label="Clic D", value="MouseButton2"}, {label="Clic G", value="MouseButton1"},
        {label="E", value="E"}, {label="Q", value="Q"},
    })

    sectionHeader("CIBLE")
    segmentRow("Partie visée", "targetPart", {
        {label="Tête", value="head"}, {label="Torse", value="torso"},
    })
    segmentRow("FOV (px)", "fov", {
        {label="60", value=60}, {label="120", value=120}, {label="200", value=200}, {label="300", value=300},
    })
    segmentRow("Lissage", "smoothing", {
        {label="Off", value="off"}, {label="Faible", value="low"}, {label="Moyen", value="medium"}, {label="Fort", value="high"},
    })
    segmentRow("Distance max", "maxDistance", {
        {label="250", value=250}, {label="500", value=500}, {label="1000", value=1000}, {label="Infini", value=0},
    })
    toggleRow("Vérifier les murs", "wallCheck")
    toggleRow("Ignorer ma team", "teamCheck")
    toggleRow("Garder la cible", "sticky")

    sectionHeader("AFFICHAGE")
    toggleRow("Cercle de FOV", "showFov")
    colorRow("Cercle", "colFov")
    colorRow("Cercle (cible verrouillée)", "colLocked")
    else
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
    end

    local function closeDlg()
        popOut(box)
        tween(overlay, TI_MED, { BackgroundTransparency = 1 })
        task.wait(0.25)
        overlay:Destroy()
    end
    xBtn.MouseButton1Click:Connect(function() task.spawn(closeDlg) end)
    overlay.MouseButton1Click:Connect(function() task.spawn(closeDlg) end)

    popIn(box)
end


-- ═══════════════ SPLASH / CHARGEMENT ═══════════════
local function showSplash(onDone)
    local splash = Instance.new("Frame")
    splash.Name = "Splash"
    splash.AnchorPoint = Vector2.new(0.5, 0.5)
    splash.Position = UDim2.fromScale(0.5, 0.5)
    splash.Size = UDim2.fromOffset(300, 196)
    splash.BackgroundColor3 = C.bg
    splash.BorderSizePixel = 0
    splash.Parent = gui
    corner(splash, 16)
    stroke(splash, C.border, 1, 0.15)
    softShadow(splash, 16)

    local logoS = Instance.new("Frame")
    logoS.AnchorPoint = Vector2.new(0.5, 0)
    logoS.Position = UDim2.new(0.5, 0, 0, 30)
    logoS.Size = UDim2.fromOffset(50, 50)
    logoS.BackgroundColor3 = Color3.new(1, 1, 1)
    logoS.BorderSizePixel = 0
    logoS.Parent = splash
    corner(logoS, 14)
    spinGradient(brandGradient(logoS, 45), 2)
    local logoSIn = Instance.new("Frame")
    logoSIn.AnchorPoint = Vector2.new(0.5, 0.5)
    logoSIn.Position = UDim2.fromScale(0.5, 0.5)
    logoSIn.Size = UDim2.fromOffset(18, 18)
    logoSIn.BackgroundColor3 = C.bg
    logoSIn.BorderSizePixel = 0
    logoSIn.Parent = logoS
    corner(logoSIn, 5)

    -- Respiration du logo
    local logoScale = getScale(logoS)
    task.spawn(function()
        while splash.Parent do
            tween(logoScale, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Scale = 1.08 })
            task.wait(0.8)
            if not splash.Parent then break end
            tween(logoScale, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Scale = 1 })
            task.wait(0.8)
        end
    end)

    local nameS = label(splash, HUB_NAME, 20, Color3.new(1, 1, 1), Enum.Font.GothamBold, Enum.TextXAlignment.Center)
    nameS.Position = UDim2.fromOffset(0, 92)
    nameS.Size = UDim2.new(1, 0, 0, 24)
    spinGradient(brandGradient(nameS, 0), 2.5)

    local barBg = Instance.new("Frame")
    barBg.AnchorPoint = Vector2.new(0.5, 0)
    barBg.Position = UDim2.new(0.5, 0, 0, 132)
    barBg.Size = UDim2.fromOffset(220, 4)
    barBg.BackgroundColor3 = C.panel2
    barBg.BorderSizePixel = 0
    barBg.Parent = splash
    corner(barBg, 2)

    local barFill = Instance.new("Frame")
    barFill.Size = UDim2.new(0, 0, 1, 0)
    barFill.BackgroundColor3 = Color3.new(1, 1, 1)
    barFill.BorderSizePixel = 0
    barFill.Parent = barBg
    corner(barFill, 2)
    brandGradient(barFill, 0)

    local statusLbl = label(splash, "Initialisation...", 11, C.dim, Enum.Font.Gotham, Enum.TextXAlignment.Center)
    statusLbl.Position = UDim2.fromOffset(0, 146)
    statusLbl.Size = UDim2.new(1, 0, 0, 16)

    popIn(splash)
    tween(blur, TI_SLOW, { Size = 10 })

    local steps = {
        { "Initialisation...",      0.2 },
        { "Vérification des accès...", 0.5 },
        { "Préparation de l'interface...", 0.8 },
        { "Prêt",                    1.0 },
    }
    task.wait(0.45)
    for _, step in ipairs(steps) do
        statusLbl.Text = step[1]
        tween(barFill, TweenInfo.new(0.4, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
            { Size = UDim2.new(step[2], 0, 1, 0) })
        task.wait(0.42)
    end
    task.wait(0.15)

    popOut(splash)
    task.wait(0.28)
    splash:Destroy()
    if onDone then onDone() end
end

-- ═══════════════ APPARITION DU HUB ═══════════════
local function revealHub()
    -- Jeu sélectionné : auto-détecté si PlaceId match + accès, sinon le 1er onglet
    local autoGame = detectCurrentGame()
    local target = DEFAULT_GAME
    if autoGame ~= DEFAULT_GAME and (hasGlobal() or hasGame(autoGame)) then
        target = autoGame
        print("[Prism:Auto] Jeu détecté :", autoGame, "(PlaceId", game.PlaceId .. ")")
    end

    refreshAllLocks()
    local veil = makeVeil(main, 0)
    mainScale.Scale = 0.9
    main.Visible = true
    tween(mainScale, TI_SPRING, { Scale = 1 })
    tween(veil, TI_SLOW, { BackgroundTransparency = 1 })
    tween(blur, TI_SLOW, { Size = 10 })
    selectTab(target, true)
    task.delay(0.5, function() if veil.Parent then veil:Destroy() end end)

    -- Toasts de bienvenue + avertissement d'expiration
    task.spawn(function()
        task.wait(0.7)
        showToast("Bienvenue, " .. player.DisplayName, "Accès chargé — bon jeu !", C.green, 4)
        task.wait(0.4)
        local function checkWarn(entry, lbl)
            if entry and expiryLevel(entry) == "warn" then
                showToast("Clé bientôt expirée", lbl .. " : " .. formatExpiry(entry), C.orange, 6)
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
        if hasAny() then revalidateAllAccess() end
        if not hasAny() then
            showKeyScreen(function() revealHub() end)
        else
            revealHub()
        end
    end)
end)

-- Revalidation périodique toutes les 5 min
task.spawn(function()
    while true do
        task.wait(300)
        local changed = false
        if hasAny() and revalidateAllAccess() then
            refreshAllLocks()
            changed = true
        end
        local okCat, catChanged = pcall(refreshCatalogScripts)
        if okCat and catChanged then changed = true end
        if changed then render() end
    end
end)

print("[" .. HUB_NAME .. "] v" .. VERSION .. " chargé — RightShift pour toggle")
