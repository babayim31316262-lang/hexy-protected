if not game:IsLoaded() then
	game.Loaded:Wait()
end

-- // Servisler
local CoreGui = game:GetService("CoreGui")
local Players = game:GetService("Players")
local LocalPlayer = Players.LocalPlayer
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local LocalizationService = game:GetService("LocalizationService")
local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")

-- Stop legacy HEXY versions that used the old global session token.
pcall(function() getgenv().MM2FarmSession = HttpService:GenerateGUID(false) end)

-- Remove the old third-party Anti-AFK overlay when present.
local function removeOldAntiAfkOverlay(root)
	pcall(function()
		for _, obj in ipairs(root:GetDescendants()) do
			if obj:IsA("TextLabel") or obj:IsA("TextButton") then
				local label = string.lower(obj.Text or "")
				if label:find("anti%-afk") and label:find(string.char(118, 111, 105, 100), 1, true) then
					local gui = obj:FindFirstAncestorOfClass("ScreenGui")
					if gui then gui:Destroy() end
					break
				end
			end
		end
	end)
end
removeOldAntiAfkOverlay(CoreGui)
pcall(function() removeOldAntiAfkOverlay(LocalPlayer:WaitForChild("PlayerGui", 5)) end)

-- // Çoklu Roblox pencereleri için oturum izolasyonu
-- Her oyuncu + oyun sunucusu kendi oturum anahtarını kullanır.
local sessionServerId = (game.JobId ~= "" and game.JobId) or "local"
local sessionKey = "HEXY_MM2FarmSession_" .. tostring(LocalPlayer.UserId) .. "_" .. tostring(game.PlaceId) .. "_" .. tostring(sessionServerId)
local mySession = HttpService:GenerateGUID(false)
getgenv()[sessionKey] = mySession

-- // Eski GUI Temizliği
for _, name in ipairs({"MM2FarmUI", "HexyMM2_UI", "HexyIntroGui", "HexyToggleGui"}) do
	local old = CoreGui:FindFirstChild(name)
	if old then old:Destroy() end
end

if LocalPlayer:FindFirstChild("PlayerGui") then
	local old = LocalPlayer.PlayerGui:FindFirstChild("CustomUI")
	if old then old:Destroy() end
end

-- // Dil Algılama
local currentLang = "EN"
pcall(function()
	local loc = LocalPlayer.LocaleId or LocalizationService:GetAbridgedRobloxLocale()
	if loc and loc:sub(1, 2):upper() == "TR" then currentLang = "TR" end
end)

local translations = {
	TR = {
		title = "HEXY | MM2 Farm",
		mainTab = "Farm",
		miscTab = "Ayarlar",
		themeTab = "Tema",
		autoFarm = "Oto Coin Farm",
		speed = "Farm Hızı",
		warning = "Hız 20 üstü olursa sizi oyundan atabilir",
		autoReset = "Oto Reset (Çanta Dolunca)",
		autoSave = "AutoSave - Ayarları Otomatik Kaydet",
		antiAfk = "Anti-AFK",
		webhookPlaceholder = "Discord Webhook URL",
		webhookTimer = "Webhook: ",
		coin = "Coin: ",
		time = "Süre: ",
		langStatus = "Dil: Türkçe",
		themeTitle = "Tema Ayarları",
		bgColor = "Arka Plan Rengi",
		borderColor = "Kenarlık Rengi",
		accentColor = "Vurgu Rengi",
		transparency = "Şeffaflık",
		presets = "Hazır Temalar",
		presetDark = "Koyu",
		presetPurple = "Mor",
		presetRed = "Kırmızı",
		presetBlue = "Mavi",
		presetGreen = "Yeşil",
		presetPink = "Pembe"
	},
	EN = {
		title = "HEXY | MM2 Farm",
		mainTab = "Farm",
		miscTab = "Settings",
		themeTab = "Theme",
		autoFarm = "Auto Coin Farm",
		speed = "Farm Speed",
		warning = "Speed above 20 may get you kicked",
		autoReset = "Auto Reset (Bag Full)",
		autoSave = "AutoSave - Save Settings Automatically",
		antiAfk = "Anti-AFK",
		webhookPlaceholder = "Discord Webhook URL",
		webhookTimer = "Webhook: ",
		coin = "Coins: ",
		time = "Time: ",
		langStatus = "Lang: English",
		themeTitle = "Theme Settings",
		bgColor = "Background Color",
		borderColor = "Border Color",
		accentColor = "Accent Color",
		transparency = "Transparency",
		presets = "Presets",
		presetDark = "Dark",
		presetPurple = "Purple",
		presetRed = "Red",
		presetBlue = "Blue",
		presetGreen = "Green",
		presetPink = "Pink"
	}
}

local function L(key)
	return translations[currentLang][key] or key
end

-- // İstatistik & Webhook
local totalCoins = 0
local startTime = os.time()
local webhookURL = ""
local lastWebhook = os.time()
local webhookCooldown = 150
local targetUserId = LocalPlayer.UserId
local targetUserName = LocalPlayer.Name

-- // Farm Değişkenleri
local autoFarmEnabled = false
local farming = false
local bag_full = false
local isDead = false
local roundActive = false
local safeMoveToken = 0
local lastLobbyPosition = nil
local autoSaveEnabled = true
local savedToggleStates = {}
local start_position
local activeFarmTween = nil

-- Remember the lobby position, but ignore large teleports so that the map spawn
-- cannot accidentally be mistaken for the lobby (or vice versa).
task.spawn(function()
    while task.wait(0.1) do
        if getgenv()[sessionKey] ~= mySession then break end
        if not roundActive then
            local char = LocalPlayer.Character
            local root = char and char:FindFirstChild("HumanoidRootPart")
            if root then
                local pos = root.Position
                if not lastLobbyPosition or (pos - lastLobbyPosition).Magnitude < 20 then
                    lastLobbyPosition = pos
                end
            end
        end
    end
end)
local farmSpeed = 20
local autoResetEnabled = false
local resetting = false
local antiAfkConnection = nil
local antiFlingConnection = nil
local antiFlingEnabled = true
local autoPositionRecoveryEnabled = false
local autoPositionRecoveryConnection = nil
local autoPositionRecoveryCFrame = nil

-- // Tema Değişkenleri
-- // Görseller: PNG'leri Roblox'a yükleyip ID'leri buraya yaz. Boş kalırsa yazı gösterilir.
local BANNER_ID = "rbxassetid://76396890463650" -- HEXY başlık
local LOGO_ID = "rbxassetid://71738305884367"   -- ana görsel (sağ panel)
local TOGGLE_ID = "rbxassetid://71738305884367" -- açma/kapama düğmesi
local BACKGROUND_ID = LOGO_ID -- menü arka planı; farklı görsel için ID bağlantısını değiştir

local SPLASH_ID = BANNER_ID                      -- açılış ekranı görseli (HEXY resmi)
local INTRO_SIZE = 1                             -- yükleme ekranı boyutu (1.2 = daha büyük, 0.8 = daha küçük)
local MENU_SIZE = 1.0                            -- menü boyutu (1 = büyük, 0.7 = küçük)
local INTRO_TIME = 3                             -- açılış ekranı süresi (saniye)

local theme = {
	bg = Color3.fromRGB(14, 4, 10),
	bgLight = Color3.fromRGB(28, 6, 18),
	bgLighter = Color3.fromRGB(36, 10, 24),
	border = Color3.fromRGB(150, 25, 90),
	accent = Color3.fromRGB(255, 30, 140),
	text = Color3.fromRGB(245, 230, 238),
	textDim = Color3.fromRGB(190, 150, 170),
	transparency = 0.05
}

local themeElements = {}

-- // AutoSave: bütün Roblox hesaplarında aynı ayar dosyası kullanılır.
local CONFIG_FILE = "HEXY_MM2_Farm_Settings.json"
local SETTINGS_CACHE_KEY = "HEXYMM2FarmSettings_Shared"

local function colorToArray(color)
	return {
		math.floor(color.R * 255 + 0.5),
		math.floor(color.G * 255 + 0.5),
		math.floor(color.B * 255 + 0.5)
	}
end

local function loadSettings()
savedToggleStates.AntiFling = savedToggleStates.AntiFling ~= false
antiFlingEnabled = savedToggleStates.AntiFling
	local data = nil
	if type(readfile) == "function" then
		local ok, raw = pcall(function()
			return readfile(CONFIG_FILE)
		end)
		if ok and type(raw) == "string" and raw ~= "" then
			local decoded, parsed = pcall(function()
				return HttpService:JSONDecode(raw)
			end)
			if decoded and type(parsed) == "table" then data = parsed end
		end
	end
	if not data then
		pcall(function()
			local cached = getgenv()[SETTINGS_CACHE_KEY]
			if type(cached) == "table" then data = cached end
		end)
	end
	if not data then
		savedToggleStates.AutoSave = autoSaveEnabled
		return
	end

	if type(data.toggles) == "table" then
		for name, state in pairs(data.toggles) do
			if type(name) == "string" and type(state) == "boolean" then
				savedToggleStates[name] = state
			end
		end
	end
	autoSaveEnabled = data.autoSaveEnabled ~= false
	MENU_SIZE = math.clamp(tonumber(data.menuScale) or MENU_SIZE, 0.6, 1.5)
	savedToggleStates.AutoSave = autoSaveEnabled
	farmSpeed = (tonumber(data.farmSpeed) or farmSpeed) >= 21 and 21 or 20
	autoFarmEnabled = savedToggleStates.AutoFarm == true
	autoResetEnabled = savedToggleStates.AutoReset == true
end

local function saveSettings(force)
	if not force and not autoSaveEnabled then return false end
	local data = {
		version = 2,
		autoSaveEnabled = autoSaveEnabled,
		toggles = savedToggleStates,
		farmSpeed = farmSpeed,
		menuScale = MENU_SIZE,
		theme = {
			bg = colorToArray(theme.bg),
			bgLight = colorToArray(theme.bgLight),
			bgLighter = colorToArray(theme.bgLighter),
			border = colorToArray(theme.border),
			accent = colorToArray(theme.accent),
			transparency = theme.transparency
		}
	}
	pcall(function() getgenv()[SETTINGS_CACHE_KEY] = data end)
	if type(writefile) ~= "function" then return false end
	local ok = pcall(function()
		writefile(CONFIG_FILE, HttpService:JSONEncode(data))
	end)
	return ok
end
loadSettings()

task.spawn(function()
	while task.wait(4) do
		if getgenv()[sessionKey] ~= mySession then break end
		if autoSaveEnabled then saveSettings(false) end
	end
end)

-- ============================================================
-- KARAKTER STABİLİZASYON SİSTEMİ
-- ============================================================
local function getHRP()
	local char = LocalPlayer.Character
	return char and char:FindFirstChild("HumanoidRootPart")
end

local function getHumanoid()
	local char = LocalPlayer.Character
	return char and char:FindFirstChildOfClass("Humanoid")
end

local originalCollision = {}
local originalHumanoidMovement = setmetatable({}, {__mode = "k"})

local function rememberHumanoidMovement(hum)
    if not hum or originalHumanoidMovement[hum] then return end
    originalHumanoidMovement[hum] = {
        WalkSpeed = hum.WalkSpeed,
        JumpPower = hum.JumpPower,
        JumpHeight = hum.JumpHeight,
        AutoRotate = hum.AutoRotate,
        UseJumpPower = hum.UseJumpPower
    }
end

local function restoreHumanoidMovement(hum)
    if not hum then return end
    local saved = originalHumanoidMovement[hum]
    hum.PlatformStand = false
    hum.Sit = false
    if saved then
        hum.WalkSpeed = saved.WalkSpeed
        hum.UseJumpPower = saved.UseJumpPower
        hum.JumpPower = saved.JumpPower
        hum.JumpHeight = saved.JumpHeight
        hum.AutoRotate = saved.AutoRotate
        originalHumanoidMovement[hum] = nil
    else
        if hum.WalkSpeed == 0 then hum.WalkSpeed = 16 end
        if hum.JumpPower == 0 then hum.JumpPower = 50 end
        hum.AutoRotate = true
    end
end

local function disableCharacterCollisions(char)
	if not char then return end
	for _, part in ipairs(char:GetDescendants()) do
		if part:IsA("BasePart") then
			if originalCollision[part] == nil then
				originalCollision[part] = part.CanCollide
			end
			part.CanCollide = false
		end
	end
end

local function restoreCharacterCollisions()
	for part, oldValue in pairs(originalCollision) do
		if part and part.Parent then
			pcall(function() part.CanCollide = oldValue end)
		end
		originalCollision[part] = nil
	end
end

-- Farm kapatıldığında karakteri haritanın yüzeyine geri çıkar.
local function restoreFarmCharacterPosition()
    if activeFarmTween then
        pcall(function() activeFarmTween:Cancel() end)
        activeFarmTween = nil
    end

    local char = LocalPlayer.Character
    local root = char and char:FindFirstChild("HumanoidRootPart")
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not root then
        restoreCharacterCollisions()
        if hum then restoreHumanoidMovement(hum) end
        return
    end

    root.Anchored = false
    restoreCharacterCollisions()
    if hum then restoreHumanoidMovement(hum) end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    local excluded = {}
    for _, player in ipairs(Players:GetPlayers()) do
        if player.Character then table.insert(excluded, player.Character) end
    end
    params.FilterDescendantsInstances = excluded
    params.IgnoreWater = true

    local origin = root.Position + Vector3.new(0, 120, 0)
    local hit = Workspace:Raycast(origin, Vector3.new(0, -400, 0), params)
    if hit then
        local target = Vector3.new(root.Position.X, hit.Position.Y + 3, root.Position.Z)
        local look = root.CFrame.LookVector
        local flatLook = Vector3.new(look.X, 0, look.Z)
        if flatLook.Magnitude < 0.01 then flatLook = Vector3.new(0, 0, -1) end
        root.CFrame = CFrame.lookAt(target, target + flatLook.Unit)
    elseif start_position then
        root.CFrame = start_position
    end

    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    root.Anchored = false
end

local undergroundConnection
undergroundConnection = RunService.Heartbeat:Connect(function()
	if getgenv()[sessionKey] ~= mySession then
		undergroundConnection:Disconnect()
		return
	end
	local char = LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not char or not hrp or not hum or hum.Health <= 0 then return end

	-- Auto Farm kapalıyken veya round sırasında farm aktif değilken karakteri serbest bırak.
	-- Coin toplama sırasında (farming=true) mevcut çarpışma/tween davranışı korunur.
	if farming or resetting then
		if hrp then hrp.Anchored = false end
		disableCharacterCollisions(char)
		return
	end
	if not autoFarmEnabled or roundActive then
		if hrp then hrp.Anchored = false end
		restoreCharacterCollisions()
		restoreHumanoidMovement(hum)
		return
	end

	rememberHumanoidMovement(hum)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignoredCharacters = {char}
	for _, player in ipairs(Players:GetPlayers()) do
		if player ~= LocalPlayer and player.Character then
			table.insert(ignoredCharacters, player.Character)
		end
	end
	params.FilterDescendantsInstances = ignoredCharacters
	params.IgnoreWater = true
	local hit = Workspace:Raycast(hrp.Position + Vector3.new(0, 5, 0), Vector3.new(0, -80, 0), params)
	if not hit then
		restoreCharacterCollisions()
		restoreHumanoidMovement(hum)
		hrp.Anchored = false
		return
	end
	rememberHumanoidMovement(hum)
	disableCharacterCollisions(char)
	hum.AutoRotate = false
	hum.WalkSpeed = 0
	hum.JumpPower = 0
	hum.PlatformStand = true
	hum.Sit = false
	local target = Vector3.new(hrp.Position.X, hit.Position.Y - 3.5, hrp.Position.Z)
	local flatCFrame = CFrame.new(target) * CFrame.Angles(math.rad(90), 0, 0)
	hrp.CFrame = flatCFrame
	hrp.Anchored = true
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero
end)

local function unStabilizeCharacter()
	local hum = getHumanoid()
	if not hum then return end
	restoreHumanoidMovement(hum)
end

local function prepareFarmCharacter()
	local hum = getHumanoid()
	if not hum then return end
	rememberHumanoidMovement(hum)
	hum.AutoRotate = false
	hum.WalkSpeed = 0
	hum.JumpPower = 0
	hum.PlatformStand = true
	hum.Sit = false
	local root = getHRP()
	if root then
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end
end

-- ============================================================
-- AUTO ANTI-FLING
-- ============================================================
local ANTI_FLING_LINEAR_LIMIT = 100
local ANTI_FLING_ANGULAR_LIMIT = 125

local function startAutoAntiFling()
	if antiFlingConnection then return end
	local lastCheck = 0

	antiFlingConnection = RunService.Heartbeat:Connect(function()
		if getgenv()[sessionKey] ~= mySession then
			if antiFlingConnection then
				antiFlingConnection:Disconnect()
				antiFlingConnection = nil
			end
			return
		end

		local now = os.clock()
		if now - lastCheck < 0.08 then return end
		lastCheck = now

		local char = LocalPlayer.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not root or not hum or hum.Health <= 0 or root.Anchored then return end

		local linear = root.AssemblyLinearVelocity
		local angular = root.AssemblyAngularVelocity
		if linear.Magnitude > ANTI_FLING_LINEAR_LIMIT or angular.Magnitude > ANTI_FLING_ANGULAR_LIMIT then
			pcall(function()
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
				root.Velocity = Vector3.zero
				root.RotVelocity = Vector3.zero
			end)
			for _, part in ipairs(char:GetDescendants()) do
				if part:IsA("BasePart") and not part.Anchored then
					pcall(function()
						if part.AssemblyLinearVelocity.Magnitude > ANTI_FLING_LINEAR_LIMIT then
							part.AssemblyLinearVelocity = Vector3.zero
						end
						if part.AssemblyAngularVelocity.Magnitude > ANTI_FLING_ANGULAR_LIMIT then
							part.AssemblyAngularVelocity = Vector3.zero
						end
					end)
				end
			end
		end
	end)
end

if antiFlingEnabled then startAutoAntiFling() end

local function stopAutoAntiFling()
    if antiFlingConnection then
        antiFlingConnection:Disconnect()
        antiFlingConnection = nil
    end
end

-- ============================================================
-- INDEPENDENT LOCAL CHARACTER POSITION RECOVERY
-- Saves the player's own position when enabled and restores it
-- after a sudden, high-speed displacement has settled.
-- This does not read or modify the player-targeting Fling loop.
-- ============================================================
local function stopAutoPositionRecovery()
    if autoPositionRecoveryConnection then
        autoPositionRecoveryConnection:Disconnect()
        autoPositionRecoveryConnection = nil
    end
    autoPositionRecoveryCFrame = nil
end

local function startAutoPositionRecovery()
    stopAutoPositionRecovery()
    local character = LocalPlayer.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not root then return end

    autoPositionRecoveryCFrame = root.CFrame
    local recovering = false
    local lastCheck = 0

    autoPositionRecoveryConnection = RunService.Heartbeat:Connect(function()
        if getgenv()[sessionKey] ~= mySession or not autoPositionRecoveryEnabled then
            stopAutoPositionRecovery()
            return
        end
        if recovering then return end

        local now = os.clock()
        if now - lastCheck < 0.1 then return end
        lastCheck = now

        local currentCharacter = LocalPlayer.Character
        local currentRoot = currentCharacter and currentCharacter:FindFirstChild("HumanoidRootPart")
        local humanoid = currentCharacter and currentCharacter:FindFirstChildOfClass("Humanoid")
        if not currentRoot or not humanoid or humanoid.Health <= 0 then return end

        -- Re-capture after a normal respawn rather than returning to an old life.
        if currentCharacter ~= character then
            character = currentCharacter
            autoPositionRecoveryCFrame = currentRoot.CFrame
            return
        end

        local saved = autoPositionRecoveryCFrame
        if not saved then
            autoPositionRecoveryCFrame = currentRoot.CFrame
            return
        end

        local displaced = (currentRoot.Position - saved.Position).Magnitude > 45
        local launched = currentRoot.AssemblyLinearVelocity.Magnitude > 120
        if displaced and launched then
            recovering = true
            task.spawn(function()
                local settledSince = nil
                local startedAt = os.clock()
                while autoPositionRecoveryEnabled and os.clock() - startedAt < 3 do
                    local liveCharacter = LocalPlayer.Character
                    local liveRoot = liveCharacter and liveCharacter:FindFirstChild("HumanoidRootPart")
                    if not liveRoot then break end
                    if liveRoot.AssemblyLinearVelocity.Magnitude < 35 then
                        settledSince = settledSince or os.clock()
                        if os.clock() - settledSince >= 0.45 then break end
                    else
                        settledSince = nil
                    end
                    RunService.Heartbeat:Wait()
                end

                if autoPositionRecoveryEnabled then
                    local liveCharacter = LocalPlayer.Character
                    local liveRoot = liveCharacter and liveCharacter:FindFirstChild("HumanoidRootPart")
                    local liveHumanoid = liveCharacter and liveCharacter:FindFirstChildOfClass("Humanoid")
                    if liveRoot and liveHumanoid and liveHumanoid.Health > 0 and autoPositionRecoveryCFrame then
                        pcall(function()
                            liveRoot.AssemblyLinearVelocity = Vector3.zero
                            liveRoot.AssemblyAngularVelocity = Vector3.zero
                            liveRoot.CFrame = autoPositionRecoveryCFrame
                        end)
                    end
                end
                recovering = false
            end)
        end
    end)
end

-- ============================================================
-- YÜKLEME EKRANI
-- ============================================================
do
	local PINK = Color3.fromRGB(255, 30, 140)
	local DARK = Color3.fromRGB(16, 3, 11)

	local IntroGui = Instance.new("ScreenGui")
	IntroGui.Name = "HexyIntroGui"
	IntroGui.ResetOnSpawn = false
	IntroGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	IntroGui.DisplayOrder = 999999
	IntroGui.IgnoreGuiInset = true
	IntroGui.Parent = CoreGui

	local dim = Instance.new("Frame", IntroGui)
	dim.Size = UDim2.new(1, 0, 1, 0)
	dim.BackgroundColor3 = Color3.fromRGB(8, 0, 5)
	dim.BackgroundTransparency = 1
	dim.BorderSizePixel = 0

	local function corner(obj, radius)
		Instance.new("UICorner", obj).CornerRadius = radius or UDim.new(0, 14)
	end

	local glow = Instance.new("Frame", dim)
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.new(0.5, 0, 0.5, 0)
	glow.Size = UDim2.new(0, 340, 0, 249)
	glow.BackgroundTransparency = 1
	corner(glow)
	local glowStroke = Instance.new("UIStroke", glow)
	glowStroke.Color = PINK
	glowStroke.Thickness = 7
	glowStroke.Transparency = 1

	local card = Instance.new("CanvasGroup", dim)
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.new(0.5, 0, 0.5, 0)
	card.Size = UDim2.new(0, 340, 0, 249)
	card.BackgroundColor3 = DARK
	card.BorderSizePixel = 0
	card.GroupTransparency = 1
	corner(card)
	local stroke = Instance.new("UIStroke", card)
	stroke.Color = PINK
	stroke.Thickness = 2
	stroke.Transparency = 1

	local image = Instance.new("ImageLabel", card)
	image.BackgroundTransparency = 1
	image.Size = UDim2.new(1, 0, 0, 191)
	image.ScaleType = Enum.ScaleType.Crop
	image.Image = SPLASH_ID

	local fade = Instance.new("Frame", card)
	fade.Position = UDim2.new(0, 0, 0, 161)
	fade.Size = UDim2.new(1, 0, 0, 30)
	fade.BackgroundColor3 = DARK
	fade.BorderSizePixel = 0
	local gradient = Instance.new("UIGradient", fade)
	gradient.Rotation = 90
	gradient.Transparency = NumberSequence.new(1, 0)

	local function text(value, x, y, w, size, color, font, align)
		local t = Instance.new("TextLabel", card)
		t.BackgroundTransparency = 1
		t.Position = UDim2.new(0, x, 0, y)
		t.Size = UDim2.new(0, w, 0, 16)
		t.Font = font
		t.Text = value
		t.TextSize = size
		t.TextColor3 = color
		t.TextXAlignment = align
		return t
	end

	text(currentLang == "TR" and "Yükleniyor..." or "Loading...", 18, 196, 200, 13, Color3.fromRGB(245, 230, 238), Enum.Font.GothamBold, Enum.TextXAlignment.Left)
	local percent = text("%0", 242, 196, 80, 13, PINK, Enum.Font.GothamBold, Enum.TextXAlignment.Right)
	text("HEXY Script | MM2", 0, 229, 340, 10, Color3.fromRGB(190, 150, 170), Enum.Font.Gotham, Enum.TextXAlignment.Center)

	local track = Instance.new("Frame", card)
	track.Position = UDim2.new(0, 18, 0, 219)
	track.Size = UDim2.new(1, -36, 0, 7)
	track.BackgroundColor3 = Color3.fromRGB(60, 14, 38)
	track.BorderSizePixel = 0
	corner(track, UDim.new(1, 0))

	local fill = Instance.new("Frame", track)
	fill.Size = UDim2.new(0, 0, 1, 0)
	fill.BackgroundColor3 = PINK
	fill.BorderSizePixel = 0
	corner(fill, UDim.new(1, 0))

	local knob = Instance.new("Frame", track)
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Position = UDim2.new(0, 0, 0.5, 0)
	knob.Size = UDim2.new(0, 11, 0, 11)
	knob.BackgroundColor3 = Color3.fromRGB(255, 215, 235)
	knob.BorderSizePixel = 0
	corner(knob, UDim.new(1, 0))

	local camera = Workspace.CurrentCamera
	if camera then
		local vp = camera.ViewportSize
		local scale = math.min(1.5, vp.X * 0.6 / 340, vp.Y * 0.8 / 249) * INTRO_SIZE
		Instance.new("UIScale", card).Scale = scale
		Instance.new("UIScale", glow).Scale = scale
	end

	pcall(function()
		game:GetService("ContentProvider"):PreloadAsync({image})
	end)

	task.spawn(function()
		local info = TweenInfo.new(0.4)
		TweenService:Create(dim, info, {BackgroundTransparency = 0.4}):Play()
		TweenService:Create(card, info, {GroupTransparency = 0}):Play()
		TweenService:Create(stroke, info, {Transparency = 0}):Play()
		TweenService:Create(glowStroke, info, {Transparency = 0.75}):Play()

		local started = os.clock()
		local progress = 0
		while progress < 1 do
			progress = math.min((os.clock() - started) / INTRO_TIME, 1)
			fill.Size = UDim2.new(progress, 0, 1, 0)
			knob.Position = UDim2.new(progress, 0, 0.5, 0)
			percent.Text = "%" .. math.floor(progress * 100)
			task.wait()
		end

		TweenService:Create(dim, info, {BackgroundTransparency = 1}):Play()
		TweenService:Create(card, info, {GroupTransparency = 1}):Play()
		TweenService:Create(stroke, info, {Transparency = 1}):Play()
		TweenService:Create(glowStroke, info, {Transparency = 1}):Play()
		task.wait(0.5)
		IntroGui:Destroy()
	end)
end

-- ============================================================
-- ANA ARAYÜZ
-- ============================================================
local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "MM2FarmUI"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = CoreGui

local isVisible = false
local setMenuVisible
local menuAnimationsEnabled = true

local MainFrame = Instance.new("Frame")
MainFrame.Name = "MainFrame"
MainFrame.Parent = ScreenGui
MainFrame.BackgroundColor3 = theme.bg
MainFrame.BackgroundTransparency = theme.transparency
MainFrame.BorderSizePixel = 0
MainFrame.Size = UDim2.new(0, 660, 0, 374)
MainFrame.AnchorPoint = Vector2.new(0.5, 0.5)
MainFrame.Position = UDim2.new(0.5, 0, 0.5, 0)
MainFrame.ClipsDescendants = true
MainFrame.Visible = false

Instance.new("UICorner", MainFrame).CornerRadius = UDim.new(0, 12)

local MainStroke = Instance.new("UIStroke", MainFrame)
MainStroke.Color = theme.border
MainStroke.Thickness = 1.2
MainStroke.Transparency = 0.3
table.insert(themeElements, {obj = MainStroke, prop = "Color", key = "border"})

local TopBar = Instance.new("Frame", MainFrame)
TopBar.Name = "TopBar"
TopBar.Size = UDim2.new(1, 0, 0, 80)
TopBar.BackgroundColor3 = theme.bgLight
TopBar.BackgroundTransparency = 0.15
TopBar.BorderSizePixel = 0
table.insert(themeElements, {obj = TopBar, prop = "BackgroundColor3", key = "bgLight"})

Instance.new("UICorner", TopBar).CornerRadius = UDim.new(0, 12)
local TopBarFix = Instance.new("Frame", TopBar)
TopBarFix.Size = UDim2.new(1, 0, 0, 12)
TopBarFix.Position = UDim2.new(0, 0, 1, -12)
TopBarFix.BackgroundColor3 = theme.bgLight
TopBarFix.BackgroundTransparency = 0.15
TopBarFix.BorderSizePixel = 0
table.insert(themeElements, {obj = TopBarFix, prop = "BackgroundColor3", key = "bgLight"})

local Title = Instance.new("TextLabel", TopBar)
Title.BackgroundTransparency = 1
Title.Position = UDim2.new(0, 15, 0, 0)
Title.Size = UDim2.new(0, 300, 1, 0)
Title.Font = Enum.Font.GothamBold
Title.Text = L("title")
Title.TextColor3 = theme.text
Title.TextSize = 14
Title.TextXAlignment = Enum.TextXAlignment.Left
table.insert(themeElements, {obj = Title, prop = "TextColor3", key = "text"})

local LangLabel = Instance.new("TextLabel", TopBar)
LangLabel.BackgroundTransparency = 1
LangLabel.Position = UDim2.new(1, -150, 0, 0)
LangLabel.Size = UDim2.new(0, 110, 1, 0)
LangLabel.Font = Enum.Font.Gotham
LangLabel.Text = L("langStatus")
LangLabel.TextColor3 = theme.textDim
LangLabel.TextSize = 10
LangLabel.TextXAlignment = Enum.TextXAlignment.Right
table.insert(themeElements, {obj = LangLabel, prop = "TextColor3", key = "textDim"})

local CloseButton = Instance.new("TextButton")
CloseButton.Name = "CloseButton"
CloseButton.Parent = TopBar
CloseButton.Size = UDim2.new(0, 28, 0, 28)
CloseButton.Position = UDim2.new(1, -36, 0, 8)
CloseButton.BackgroundColor3 = Color3.fromRGB(215, 20, 120)
CloseButton.BackgroundTransparency = 0.1
CloseButton.BorderSizePixel = 0
CloseButton.Text = "×"
CloseButton.TextColor3 = Color3.fromRGB(255, 225, 225)
CloseButton.TextSize = 22
CloseButton.Font = Enum.Font.GothamBold
CloseButton.AutoButtonColor = true
CloseButton.Active = true
CloseButton.Selectable = true
CloseButton.ZIndex = 20
Instance.new("UICorner", CloseButton).CornerRadius = UDim.new(0, 7)
CloseButton.Activated:Connect(function()
    if menuAnimationsEnabled then
        TweenService:Create(CloseButton, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
            Rotation = 90
        }):Play()
        task.delay(0.2, function()
            if CloseButton.Parent then CloseButton.Rotation = 0 end
        end)
    end
    if setMenuVisible then
        setMenuVisible(false)
    else
        isVisible = false
        MainFrame.Visible = false
    end
end)

local Sidebar = Instance.new("Frame", MainFrame)
Sidebar.Name = "Sidebar"
Sidebar.Size = UDim2.new(0, 130, 1, -130)
Sidebar.Position = UDim2.new(0, 0, 0, 80)
Sidebar.BackgroundColor3 = theme.bgLight
Sidebar.BackgroundTransparency = 0.2
Sidebar.BorderSizePixel = 0
table.insert(themeElements, {obj = Sidebar, prop = "BackgroundColor3", key = "bgLight"})

local SidebarStroke = Instance.new("UIStroke", Sidebar)
SidebarStroke.Color = theme.border
SidebarStroke.Thickness = 1
SidebarStroke.Transparency = 0.5
table.insert(themeElements, {obj = SidebarStroke, prop = "Color", key = "border"})

local tabButtons = {}
local function createTabBtn(name, text, yPos, iconText)
	local btn = Instance.new("TextButton", Sidebar)
	btn.Size = UDim2.new(1, -8, 0, 36)
	btn.Position = UDim2.new(0, 4, 0, yPos)
	btn.BackgroundColor3 = (name == "Farm") and Color3.fromRGB(120, 12, 70) or theme.bgLighter
	btn.BackgroundTransparency = 0.1
	btn.BorderSizePixel = 0
	btn.Text = text
	btn.TextColor3 = (name == "Farm") and Color3.fromRGB(255, 255, 255) or theme.textDim
	btn.TextSize = 13
	btn.Font = Enum.Font.GothamBold
	btn.TextXAlignment = Enum.TextXAlignment.Left
	btn.Text = "      " .. text
	btn.Name = name .. "Tab"
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)

	local icon = Instance.new("TextLabel")
	icon.Name = "TabIcon"
	icon.BackgroundTransparency = 1
	icon.Size = UDim2.new(0, 22, 1, 0)
	icon.Position = UDim2.new(0, 8, 0, 0)
	icon.Font = Enum.Font.GothamBold
	icon.Text = iconText or "•"
	icon.TextSize = 16
	icon.TextColor3 = (name == "Farm") and Color3.fromRGB(255, 90, 175) or Color3.fromRGB(225, 75, 155)
	icon.TextXAlignment = Enum.TextXAlignment.Center
	icon.Parent = btn
	return btn
end

local MainTabBtn = createTabBtn("Farm", L("mainTab"), 10, "◉")
local MiscTabBtn = createTabBtn("Misc", L("miscTab"), 52, "⚙")
local PlayersTabBtn = createTabBtn("Players", currentLang == "TR" and "Oyuncular" or "Players", 94, "♙")
local AnimationsTabBtn = createTabBtn("Animations", currentLang == "TR" and "Animasyonlar" or "Animations", 136, "✦")

tabButtons = {MainTabBtn, MiscTabBtn, PlayersTabBtn, AnimationsTabBtn}

do
	if BACKGROUND_ID ~= "" then
		local bg = Instance.new("ImageLabel", MainFrame)
		bg.BackgroundTransparency = 1
		bg.Size = UDim2.new(1, 0, 1, 0)
		bg.Image = BACKGROUND_ID
		bg.ScaleType = Enum.ScaleType.Crop
		bg.ImageTransparency = 0.5
		bg.ZIndex = 0
		Instance.new("UICorner", bg).CornerRadius = UDim.new(0, 12)
	end
	Title.Position = UDim2.new(0, 0, 0, 0)
	Title.Size = UDim2.new(1, 0, 1, 0)
	Title.Text = "HEXY"
	Title.Font = Enum.Font.Antique
	Title.TextSize = 54
	Title.TextXAlignment = Enum.TextXAlignment.Center
	Title.ZIndex = 3
	LangLabel.Visible = false
	if BANNER_ID ~= "" then
		local banner = Instance.new("ImageLabel", TopBar)
		banner.Size = UDim2.new(1, 0, 1, 0)
		banner.BackgroundTransparency = 1
		banner.Image = BANNER_ID
		banner.ScaleType = Enum.ScaleType.Crop
		banner.ZIndex = 2
		Instance.new("UICorner", banner).CornerRadius = UDim.new(0, 12)
		Title.Visible = false
	end

	local function box(parent, size, position)
		local f = Instance.new("Frame", parent)
		f.Size = size
		f.Position = position
		f.BackgroundColor3 = theme.bgLighter
		f.BorderSizePixel = 0
		Instance.new("UICorner", f).CornerRadius = UDim.new(0, 8)
		local st = Instance.new("UIStroke", f)
		st.Color = theme.border
		table.insert(themeElements, {obj = f, prop = "BackgroundColor3", key = "bgLighter"})
		table.insert(themeElements, {obj = st, prop = "Color", key = "border"})
		return f
	end

	local function label(parent, text, size, position, textSize, font)
		local t = Instance.new("TextLabel", parent)
		t.BackgroundTransparency = 1
		t.Size = size
		t.Position = position
		t.Text = text
		t.TextSize = textSize
		t.Font = font
		t.TextColor3 = theme.accent
		table.insert(themeElements, {obj = t, prop = "TextColor3", key = "accent"})
		return t
	end

	local panel = box(MainFrame, UDim2.new(0, 162, 1, -138), UDim2.new(1, -166, 0, 84))
	panel.Name = "LogoPanel"
	if LOGO_ID ~= "" then
		local logo = Instance.new("ImageLabel", panel)
		logo.BackgroundTransparency = 1
		logo.Size = UDim2.new(0, 150, 0, 150)
		logo.Position = UDim2.new(0.5, -75, 0.5, -85)
		logo.Image = LOGO_ID
		Instance.new("UICorner", logo).CornerRadius = UDim.new(1, 0)
	else
		label(panel, "H", UDim2.new(1, 0, 1, -30), UDim2.new(0, 0, 0, 0), 110, Enum.Font.Antique)
	end
	label(panel, "HEXY Script | MM2", UDim2.new(1, 0, 0, 20), UDim2.new(0, 0, 1, -26), 11, Enum.Font.GothamBold)

	local status = box(Sidebar, UDim2.new(1, 0, 0, 45), UDim2.new(0, 0, 1, -45))
	status.Name = "StatusBox"
	label(status, currentLang == "TR" and "Durum: Hazır!" or "Status: Ready!", UDim2.new(1, 0, 1, 0), UDim2.new(0, 0, 0, 0), 12, Enum.Font.GothamBold)

	local camera = Workspace.CurrentCamera
	if camera then
		local scale = Instance.new("UIScale", MainFrame)
		scale.Name = "MenuScale"
		local vp = camera.ViewportSize
		scale.Scale = math.min(MENU_SIZE, (vp.X - 20) / 660, (vp.Y - 20) / 374)
	end
end

local ContentFrame = Instance.new("Frame", MainFrame)
ContentFrame.Size = UDim2.new(1, -300, 1, -130)
ContentFrame.Position = UDim2.new(0, 130, 0, 80)
ContentFrame.BackgroundTransparency = 1

local MainContent = Instance.new("ScrollingFrame", ContentFrame)
MainContent.Name = "MainContent"
MainContent.Size = UDim2.new(1, -10, 1, -5)
MainContent.Position = UDim2.new(0, 5, 0, 5)
MainContent.BackgroundTransparency = 1
MainContent.BorderSizePixel = 0
MainContent.ScrollBarThickness = 3
MainContent.ScrollBarImageColor3 = Color3.fromRGB(60, 60, 75)
MainContent.CanvasSize = UDim2.new(0, 0, 0, 0)

local MiscContent = Instance.new("ScrollingFrame", ContentFrame)
MiscContent.Name = "MiscContent"
MiscContent.Size = UDim2.new(1, -10, 1, -5)
MiscContent.Position = UDim2.new(0, 5, 0, 5)
MiscContent.BackgroundTransparency = 1
MiscContent.BorderSizePixel = 0
MiscContent.ScrollBarThickness = 3
MiscContent.ScrollBarImageColor3 = Color3.fromRGB(60, 60, 75)
MiscContent.CanvasSize = UDim2.new(0, 0, 0, 0)
MiscContent.Visible = false

local PlayersContent = Instance.new("ScrollingFrame", ContentFrame)
PlayersContent.Name = "PlayersContent"
PlayersContent.Size = UDim2.new(1, -10, 1, -5)
PlayersContent.Position = UDim2.new(0, 5, 0, 5)
PlayersContent.BackgroundTransparency = 1
PlayersContent.BorderSizePixel = 0
PlayersContent.ScrollBarThickness = 3
PlayersContent.CanvasSize = UDim2.new(0, 0, 0, 0)
PlayersContent.Visible = false

local AnimationsContent = Instance.new("ScrollingFrame", ContentFrame)
AnimationsContent.Name = "AnimationsContent"
AnimationsContent.Size = UDim2.new(1, -10, 1, -5)
AnimationsContent.Position = UDim2.new(0, 5, 0, 5)
AnimationsContent.BackgroundTransparency = 1
AnimationsContent.BorderSizePixel = 0
AnimationsContent.ScrollBarThickness = 3
AnimationsContent.CanvasSize = UDim2.new(0, 0, 0, 0)
AnimationsContent.Visible = false

local contentsList = {MainContent, MiscContent, PlayersContent, AnimationsContent}
for _, scroll in ipairs(contentsList) do
	local list = Instance.new("UIListLayout", scroll)
	list.SortOrder = Enum.SortOrder.LayoutOrder
    list.FillDirection = Enum.FillDirection.Vertical
    list.VerticalAlignment = Enum.VerticalAlignment.Top
	list.Padding = UDim.new(0, 8)
	list.HorizontalAlignment = Enum.HorizontalAlignment.Left
	
	list:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
		scroll.CanvasSize = UDim2.new(0, 0, 0, list.AbsoluteContentSize.Y + 10)
	end)
end

local currentTab = "Farm"
local tabAnimationsEnabled = true
local hoverAnimationsEnabled = true

local function switchTab(tabName)
	local contents = {Farm = MainContent, Misc = MiscContent, Players = PlayersContent, Animations = AnimationsContent}
	for _, btn in ipairs(tabButtons) do
		local active = btn.Name == tabName .. "Tab"
		local targetColor = active and Color3.fromRGB(120, 12, 70) or theme.bgLighter
		local targetText = active and Color3.fromRGB(255, 255, 255) or theme.textDim
		TweenService:Create(btn, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			BackgroundColor3 = targetColor, TextColor3 = targetText
		}):Play()
	end
	for name, frame in pairs(contents) do
		local shouldShow = name == tabName
		if shouldShow then
			frame.Visible = true
			if tabAnimationsEnabled then
				frame.Position = UDim2.new(0, 15, 0, 5)
				TweenService:Create(frame, TweenInfo.new(0.22, Enum.EasingStyle.Quart, Enum.EasingDirection.Out), {
					Position = UDim2.new(0, 5, 0, 5)
				}):Play()
			else
				frame.Position = UDim2.new(0, 5, 0, 5)
			end
		else
			frame.Visible = false
			frame.Position = UDim2.new(0, 5, 0, 5)
		end
	end
	currentTab = tabName
end

MainTabBtn.MouseButton1Click:Connect(function() switchTab("Farm") end)
MiscTabBtn.MouseButton1Click:Connect(function() switchTab("Misc") end)
PlayersTabBtn.MouseButton1Click:Connect(function() switchTab("Players") end)
AnimationsTabBtn.MouseButton1Click:Connect(function() switchTab("Animations") end)

local function bindHoverTween(button, normalColor, hoverColor)
	if not button or not button:IsA("GuiButton") then return end
	button.MouseEnter:Connect(function()
		if hoverAnimationsEnabled then
			TweenService:Create(button, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				BackgroundColor3 = hoverColor
			}):Play()
		end
	end)
	button.MouseLeave:Connect(function()
		if hoverAnimationsEnabled then
			local active = button.Name == currentTab .. "Tab"
			TweenService:Create(button, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				BackgroundColor3 = active and Color3.fromRGB(120, 12, 70) or normalColor
			}):Play()
		end
	end)
end

for _, tabButton in ipairs(tabButtons) do
	bindHoverTween(tabButton, theme.bgLighter, Color3.fromRGB(90, 18, 58))
end

local PlayersHeader = Instance.new("TextLabel", PlayersContent)
PlayersHeader.Name = "PlayersHeader"
PlayersHeader.LayoutOrder = 0
PlayersHeader.Size = UDim2.new(1, -8, 0, 28)
PlayersHeader.BackgroundTransparency = 1
PlayersHeader.Text = currentLang == "TR" and "SUNUCUDAKİ OYUNCULAR" or "PLAYERS IN SERVER"
PlayersHeader.TextColor3 = theme.accent
PlayersHeader.TextSize = 13
PlayersHeader.Font = Enum.Font.GothamBold
PlayersHeader.TextXAlignment = Enum.TextXAlignment.Left

local PlayersCount = Instance.new("TextLabel", PlayersContent)
PlayersCount.Name = "PlayersCount"
PlayersCount.LayoutOrder = 1
PlayersCount.Size = UDim2.new(1, -8, 0, 20)
PlayersCount.BackgroundTransparency = 1
PlayersCount.Text = "0/" .. tostring(Players.MaxPlayers)
PlayersCount.TextColor3 = theme.textDim
PlayersCount.TextSize = 11
PlayersCount.Font = Enum.Font.Gotham
PlayersCount.TextXAlignment = Enum.TextXAlignment.Left

-- Oyuncu seçimi: sıralama korunur, en fazla dört hedef seçilebilir.
local selectedPlayers = {}
local selectedLookup = {}
local playerRows = {}
local selectedSummary = Instance.new("TextLabel", PlayersContent)
selectedSummary.Name = "SelectedPlayersSummary"
selectedSummary.LayoutOrder = 2
selectedSummary.Size = UDim2.new(1, -8, 0, 32)
selectedSummary.BackgroundTransparency = 1
selectedSummary.Text = currentLang == "TR" and "Seçilen: 0/4" or "Selected: 0/4"
selectedSummary.TextColor3 = theme.textDim
selectedSummary.TextSize = 10
selectedSummary.Font = Enum.Font.Gotham
selectedSummary.TextXAlignment = Enum.TextXAlignment.Left
selectedSummary.TextWrapped = true

local flingLoopActive = false
local flingToken = 0
local flingButtonRef = nil
local flingStrokeRef = nil

local function updateSelectedSummary()
    local names = {}
    for i, player in ipairs(selectedPlayers) do
        if player and player.Parent == Players then
            table.insert(names, tostring(i) .. ". " .. player.Name)
        end
    end
    selectedSummary.Text = (currentLang == "TR" and "Seçilen: " or "Selected: ") .. tostring(#selectedPlayers) .. "/4" .. (#names > 0 and "  |  " .. table.concat(names, ", ") or "")
end

local function updatePlayerSelectVisual(player)
    local entry = playerRows and playerRows[player]
    if not entry or not entry.selectButton then return end
    local selected = selectedLookup[player] == true
    entry.selectButton.Text = selected and (currentLang == "TR" and "SEÇİLDİ" or "ADDED") or (currentLang == "TR" and "SEÇ" or "ADD")
    entry.selectButton.BackgroundColor3 = selected and theme.accent or theme.bg
end

local function setPlayerSelected(player, shouldSelect)
    if shouldSelect and not selectedLookup[player] then
        if #selectedPlayers >= 4 then
            selectedSummary.Text = currentLang == "TR" and "En fazla 4 oyuncu seçebilirsin." or "You can select up to 4 players."
            task.delay(1.5, updateSelectedSummary)
            return
        end
        table.insert(selectedPlayers, player)
        selectedLookup[player] = true
    elseif not shouldSelect and selectedLookup[player] then
        selectedLookup[player] = nil
        for i, chosen in ipairs(selectedPlayers) do
            if chosen == player then table.remove(selectedPlayers, i) break end
        end
    end
    updatePlayerSelectVisual(player)
    updateSelectedSummary()
end


local function updatePlayerOrder()
	local ordered = {}
	for player in pairs(playerRows) do table.insert(ordered, player) end
	table.sort(ordered, function(a, b) return a.UserId < b.UserId end)
	for index, player in ipairs(ordered) do
		local entry = playerRows[player]
		if entry.frame.Parent then entry.frame.LayoutOrder = 10 + index end
	end
end

local function getMM2Role(player)
	local character = player.Character
	local backpack = player:FindFirstChildOfClass("Backpack")
	local hasKnife, hasGun = false, false
	local function inspect(container)
		if not container then return end
		for _, item in ipairs(container:GetChildren()) do
			if item:IsA("Tool") then
				local n = string.lower(item.Name)
				if n:find("knife", 1, true) then hasKnife = true end
				if n == "gun" or n:find("revolver", 1, true) then hasGun = true end
			end
		end
	end
	inspect(character)
	inspect(backpack)
	if hasKnife then return currentLang == "TR" and "KATİL" or "MURDERER", Color3.fromRGB(235, 75, 90) end
	if hasGun then return currentLang == "TR" and "ŞERİF" or "SHERIFF", Color3.fromRGB(80, 160, 255) end
	return currentLang == "TR" and "MASUM" or "INNOCENT", Color3.fromRGB(100, 205, 135)
end

local function removePlayerRow(player)
	local row = playerRows[player]
	if row then
		if row.connections then
			for _, connection in ipairs(row.connections) do pcall(function() connection:Disconnect() end) end
		end
		if row.frame then row.frame:Destroy() end
		playerRows[player] = nil
        if selectedLookup[player] then
            selectedLookup[player] = nil
            for i, chosen in ipairs(selectedPlayers) do
                if chosen == player then table.remove(selectedPlayers, i) break end
            end
            updateSelectedSummary()
        end
		updatePlayerOrder()
	end
end

local function addPlayerRow(player)
	if playerRows[player] then return end
	local frame = Instance.new("Frame", PlayersContent)
	frame.Name = "Player_" .. tostring(player.UserId)
	frame.Size = UDim2.new(1, -8, 0, 58)
    frame.AnchorPoint = Vector2.new(0, 0)
	frame.BackgroundColor3 = theme.bgLighter
	frame.BackgroundTransparency = 0.08
	frame.BorderSizePixel = 0
	frame.LayoutOrder = 10 + #Players:GetPlayers()
    frame.Position = UDim2.new(0, 0, 0, 0)
	Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)
	local stroke = Instance.new("UIStroke", frame)
	stroke.Color = theme.border
	stroke.Transparency = 0.35

	local avatar = Instance.new("ImageLabel", frame)
	avatar.Name = "Avatar"
	avatar.Size = UDim2.new(0, 44, 0, 44)
	avatar.Position = UDim2.new(0, 7, 0, 7)
	avatar.BackgroundColor3 = theme.bg
	avatar.BorderSizePixel = 0
	avatar.Image = ""
	Instance.new("UICorner", avatar).CornerRadius = UDim.new(1, 0)

	local username = Instance.new("TextLabel", frame)
	username.Name = "Username"
	username.BackgroundTransparency = 1
	username.Position = UDim2.new(0, 60, 0, 8)
	username.Size = UDim2.new(1, -126, 0, 20)
	username.Text = "@" .. player.Name
	username.TextColor3 = theme.text
	username.TextSize = 12
	username.Font = Enum.Font.GothamBold
	username.TextXAlignment = Enum.TextXAlignment.Left
	username.TextTruncate = Enum.TextTruncate.AtEnd

	local roleLabel = Instance.new("TextLabel", frame)
	roleLabel.Name = "Role"
	roleLabel.BackgroundTransparency = 1
	roleLabel.Position = UDim2.new(0, 60, 0, 30)
	roleLabel.Size = UDim2.new(1, -126, 0, 17)
	roleLabel.Text = currentLang == "TR" and "Rol kontrol ediliyor..." or "Checking role..."
	roleLabel.TextColor3 = theme.textDim
	roleLabel.TextSize = 10
	roleLabel.Font = Enum.Font.Gotham
	roleLabel.TextXAlignment = Enum.TextXAlignment.Left

    local selectButton = Instance.new("TextButton", frame)
    selectButton.Name = "SelectPlayer"
    selectButton.AnchorPoint = Vector2.new(1, 0.5)
    selectButton.Position = UDim2.new(1, -7, 0.5, 0)
    selectButton.Size = UDim2.new(0, 58, 0, 27)
    selectButton.BackgroundColor3 = theme.bg
    selectButton.BorderSizePixel = 0
    selectButton.Text = currentLang == "TR" and "SEÇ" or "ADD"
    selectButton.TextColor3 = theme.text
    selectButton.TextSize = 9
    selectButton.Font = Enum.Font.GothamBold
    selectButton.AutoButtonColor = true
    Instance.new("UICorner", selectButton).CornerRadius = UDim.new(0, 6)
    local selectStroke = Instance.new("UIStroke", selectButton)
    selectStroke.Color = theme.border
    selectStroke.Transparency = 0.35

	local entry = {frame = frame, role = roleLabel, selectButton = selectButton, connections = {}}
	playerRows[player] = entry
	updatePlayerOrder()
    selectButton.Activated:Connect(function()
        if player ~= LocalPlayer then setPlayerSelected(player, not selectedLookup[player]) end
    end)
    updatePlayerSelectVisual(player)
	local function refreshRole()
		if not frame.Parent then return end
		local role, color = getMM2Role(player)
		roleLabel.Text = role
		roleLabel.TextColor3 = color
	end
	if player.CharacterAdded then
		table.insert(entry.connections, player.CharacterAdded:Connect(function()
			task.delay(0.5, refreshRole)
		end))
	end
	if player.Character then
		table.insert(entry.connections, player.Character.ChildAdded:Connect(refreshRole))
		table.insert(entry.connections, player.Character.ChildRemoved:Connect(refreshRole))
	end
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		table.insert(entry.connections, backpack.ChildAdded:Connect(refreshRole))
		table.insert(entry.connections, backpack.ChildRemoved:Connect(refreshRole))
	end
	task.spawn(function()
		local ok, image = pcall(function()
			return Players:GetUserThumbnailAsync(player.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
		end)
		if ok and avatar.Parent and playerRows[player] == entry then avatar.Image = image end
	end)
	refreshRole()
end

local function refreshPlayersList()
	local current = Players:GetPlayers()
	PlayersCount.Text = tostring(#current) .. "/" .. tostring(Players.MaxPlayers)
	for _, player in ipairs(current) do addPlayerRow(player) end
	for player in pairs(playerRows) do
		if player.Parent ~= Players then removePlayerRow(player) end
	end
    updateSelectedSummary()
end

local playerActionsHeader = Instance.new("TextLabel", PlayersContent)
playerActionsHeader.Name = "PlayerActionsHeader"
playerActionsHeader.LayoutOrder = 3
playerActionsHeader.Size = UDim2.new(1, -8, 0, 22)
playerActionsHeader.BackgroundTransparency = 1
playerActionsHeader.Text = currentLang == "TR" and "OYUNCU İŞLEMLERİ" or "PLAYER ACTIONS"
playerActionsHeader.TextColor3 = theme.accent
playerActionsHeader.TextSize = 12
playerActionsHeader.Font = Enum.Font.GothamBold
playerActionsHeader.TextXAlignment = Enum.TextXAlignment.Left

if not ReplicatedStorage:FindFirstChild("juisdfj0i32i0eidsuf0iok") then
    local flingMarker = Instance.new("Decal")
    flingMarker.Name = "juisdfj0i32i0eidsuf0iok"
    flingMarker.Parent = ReplicatedStorage
end

local flingButton = Instance.new("TextButton", PlayersContent)
flingButton.Name = "FlingToggle"
flingButton.LayoutOrder = 4
flingButton.Size = UDim2.new(1, -8, 0, 34)
flingButton.BackgroundColor3 = theme.bgLighter
flingButton.BackgroundTransparency = 0.12
flingButton.BorderSizePixel = 0
flingButton.Text = currentLang == "TR" and "FLING  •  KAPALI" or "FLING  •  OFF"
flingButton.TextColor3 = theme.text
flingButton.TextSize = 11
flingButton.Font = Enum.Font.GothamBold
flingButton.AutoButtonColor = true
Instance.new("UICorner", flingButton).CornerRadius = UDim.new(0, 8)
local flingStroke = Instance.new("UIStroke", flingButton)
flingStroke.Color = theme.border
flingStroke.Transparency = 0.35
flingButtonRef, flingStrokeRef = flingButton, flingStroke

table.insert(themeElements, {obj = flingButton, prop = "BackgroundColor3", key = "bgLighter"})
table.insert(themeElements, {obj = flingStroke, prop = "Color", key = "border"})

local function updateFlingButtonVisual()
    if not flingButtonRef then return end
    if flingLoopActive then
        flingButtonRef.Text = currentLang == "TR" and "FLING  •  AÇIK (DURDUR)" or "FLING  •  ON (STOP)"
        flingButtonRef.BackgroundColor3 = theme.accent
        flingButtonRef.TextColor3 = Color3.fromRGB(255, 255, 255)
        if flingStrokeRef then flingStrokeRef.Transparency = 0.1 end
    else
        flingButtonRef.Text = currentLang == "TR" and "FLING  •  KAPALI" or "FLING  •  OFF"
        flingButtonRef.BackgroundColor3 = theme.bgLighter
        flingButtonRef.TextColor3 = theme.text
        if flingStrokeRef then flingStrokeRef.Transparency = 0.35 end
    end
end

local function getValidSelectedTargets()
    local valid = {}
    for i = 1, math.min(#selectedPlayers, 4) do
        local player = selectedPlayers[i]
        if player and player ~= LocalPlayer and player.Parent == Players then
            local character = player.Character
            local root = character and character:FindFirstChild("HumanoidRootPart")
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            if root and humanoid and humanoid.Health > 0 then table.insert(valid, player) end
        end
    end
    return valid
end

local function stopSequentialFling()
    flingLoopActive = false
    flingToken += 1
    local root = getHRP()
    if root then
        pcall(function()
            root.AssemblyLinearVelocity = Vector3.zero
            root.AssemblyAngularVelocity = Vector3.zero
            root.Velocity = Vector3.zero
            root.RotVelocity = Vector3.zero
            root.Anchored = false
        end)
    end
    restoreCharacterCollisions()
    unStabilizeCharacter()
    updateFlingButtonVisual()
end

local function startSequentialFling()
    if flingLoopActive then return end
    if #getValidSelectedTargets() == 0 then
        local previous = flingButton.Text
        flingButton.Text = currentLang == "TR" and "ÖNCE OYUNCU SEÇ (MAX 4)" or "SELECT PLAYERS FIRST (MAX 4)"
        task.delay(1.2, function()
            if not flingLoopActive and flingButton.Parent then updateFlingButtonVisual() end
        end)
        return
    end
    if autoFarmEnabled then
        autoFarmEnabled = false
        farming = false
        safeMoveToken += 1
        if activeFarmTween then pcall(function() activeFarmTween:Cancel() end); activeFarmTween = nil end
        restoreFarmCharacterPosition()
    end
    farming = false
    flingLoopActive = true
    flingToken += 1
    local myToken = flingToken
    updateFlingButtonVisual()

    task.spawn(function()
        local pulse = 0.1
        local index = 1
        while flingLoopActive and myToken == flingToken and getgenv()[sessionKey] == mySession do
            local queue = getValidSelectedTargets()
            if #queue == 0 then task.wait(0.25); continue end
            if index > #queue then index = 1 end
            local targetPlayer = queue[index]
            index += 1
            local deadline = os.clock() + 1.35
            while flingLoopActive and myToken == flingToken and os.clock() < deadline do
                if not targetPlayer or targetPlayer.Parent ~= Players then break end
                local targetCharacter = targetPlayer.Character
                local targetRoot = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart")
                local targetHumanoid = targetCharacter and targetCharacter:FindFirstChildOfClass("Humanoid")
                if not targetRoot or not targetHumanoid or targetHumanoid.Health <= 0 then break end
                local character = LocalPlayer.Character
                local root = character and character:FindFirstChild("HumanoidRootPart")
                local humanoid = character and character:FindFirstChildOfClass("Humanoid")
                if not root or not humanoid or humanoid.Health <= 0 then RunService.Heartbeat:Wait(); continue end
                disableCharacterCollisions(character)
                root.Anchored = false
                local predicted = targetRoot.Position + targetRoot.AssemblyLinearVelocity * 0.08
                pcall(function() root.CFrame = CFrame.new(predicted) end)
                RunService.Heartbeat:Wait()
                if not flingLoopActive or myToken ~= flingToken then break end
                local velocity = root.AssemblyLinearVelocity
                pcall(function() root.Velocity = velocity * 10000 + Vector3.new(0, 10000, 0) end)
                RunService.RenderStepped:Wait()
                if not flingLoopActive or myToken ~= flingToken then break end
                pcall(function() root.Velocity = velocity end)
                RunService.Stepped:Wait()
                if not flingLoopActive or myToken ~= flingToken then break end
                pcall(function() root.Velocity = velocity + Vector3.new(0, pulse, 0) end)
                pulse = -pulse
            end
        end
        if myToken == flingToken then stopSequentialFling() end
    end)
end

flingButton.Activated:Connect(function()
    if flingLoopActive then stopSequentialFling() else startSequentialFling() end
end)

Players.PlayerAdded:Connect(function(player)
	addPlayerRow(player)
	refreshPlayersList()
end)
Players.PlayerRemoving:Connect(function(player)
	removePlayerRow(player)
	refreshPlayersList()
end)
for _, player in ipairs(Players:GetPlayers()) do addPlayerRow(player) end
refreshPlayersList()
task.spawn(function()
	while ScreenGui.Parent do
		for player, entry in pairs(playerRows) do
			if player.Parent == Players then
				local role, color = getMM2Role(player)
				if entry.role and entry.role.Parent then
					entry.role.Text = role
					entry.role.TextColor3 = color
				end
			end
		end
		task.wait(1)
	end
end)

-- ============================================================
-- TEMA UYGULAMA
-- ============================================================
local function applyTheme()
	for _, item in ipairs(themeElements) do
		if item.obj and item.obj.Parent then
			item.obj[item.prop] = theme[item.key]
		end
	end
	MainFrame.BackgroundColor3 = theme.bg
	MainFrame.BackgroundTransparency = theme.transparency
	TopBar.BackgroundColor3 = theme.bgLight
	TopBarFix.BackgroundColor3 = theme.bgLight
	Sidebar.BackgroundColor3 = theme.bgLight
	SidebarStroke.Color = theme.border
	MainStroke.Color = theme.border
	Title.TextColor3 = theme.text
	LangLabel.TextColor3 = theme.textDim
end

-- ============================================================
-- MODERN TOGGLE
-- ============================================================
local toggles = {}

local function createToggle(parent, name, text, callback)
	local TFrame = Instance.new("Frame")
	TFrame.Parent = parent
	TFrame.Size = UDim2.new(1, -10, 0, 36)
	TFrame.BackgroundColor3 = theme.bgLighter
	TFrame.BackgroundTransparency = 0.15
	TFrame.BorderSizePixel = 0
	Instance.new("UICorner", TFrame).CornerRadius = UDim.new(0, 8)
	table.insert(themeElements, {obj = TFrame, prop = "BackgroundColor3", key = "bgLighter"})
	
	local TStroke = Instance.new("UIStroke", TFrame)
	TStroke.Color = theme.border
	TStroke.Thickness = 1
	TStroke.Transparency = 0.4
	table.insert(themeElements, {obj = TStroke, prop = "Color", key = "border"})
	
	local TText = Instance.new("TextLabel", TFrame)
	TText.Size = UDim2.new(1, -70, 1, 0)
	TText.Position = UDim2.new(0, 12, 0, 0)
	TText.BackgroundTransparency = 1
	TText.Font = Enum.Font.GothamMedium
	TText.Text = text
	TText.TextColor3 = Color3.fromRGB(200, 200, 200)
	TText.TextSize = 12
	TText.TextXAlignment = Enum.TextXAlignment.Left
	
	local SwitchBg = Instance.new("Frame", TFrame)
	SwitchBg.Size = UDim2.new(0, 38, 0, 20)
	SwitchBg.Position = UDim2.new(1, -48, 0.5, -10)
	SwitchBg.BackgroundColor3 = Color3.fromRGB(55, 55, 65)
	SwitchBg.BorderSizePixel = 0
	Instance.new("UICorner", SwitchBg).CornerRadius = UDim.new(1, 0)
	
	local SwitchCircle = Instance.new("Frame", SwitchBg)
	SwitchCircle.Size = UDim2.new(0, 16, 0, 16)
	SwitchCircle.Position = UDim2.new(0, 2, 0, 2)
	SwitchCircle.BackgroundColor3 = Color3.fromRGB(220, 220, 220)
	SwitchCircle.BorderSizePixel = 0
	Instance.new("UICorner", SwitchCircle).CornerRadius = UDim.new(1, 0)
	
	local Btn = Instance.new("TextButton", TFrame)
	Btn.Size = UDim2.new(1, 0, 1, 0)
	Btn.BackgroundTransparency = 1
	Btn.Text = ""
	
	local state = savedToggleStates[name] == true
	toggles[name] = state
	SwitchBg.BackgroundColor3 = state and theme.accent or Color3.fromRGB(55, 55, 65)
	SwitchCircle.Position = state and UDim2.new(0, 20, 0, 2) or UDim2.new(0, 2, 0, 2)
	TText.TextColor3 = state and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(180, 180, 180)

	Btn.MouseButton1Click:Connect(function()
		state = not state
		toggles[name] = state
		savedToggleStates[name] = state
		
		local goalBg = state and theme.accent or Color3.fromRGB(55, 55, 65)
		local goalPos = state and UDim2.new(0, 20, 0, 2) or UDim2.new(0, 2, 0, 2)
		
		TweenService:Create(SwitchBg, TweenInfo.new(0.2), {BackgroundColor3 = goalBg}):Play()
		TweenService:Create(SwitchCircle, TweenInfo.new(0.2), {Position = goalPos}):Play()
		TText.TextColor3 = state and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(180, 180, 180)
		
		if callback then callback(state) end
		saveSettings(name == "AutoSave")
	end)

	if state and callback then
		task.defer(function()
			if getgenv()[sessionKey] == mySession and TFrame.Parent then
				pcall(callback, state)
			end
		end)
	end
	return TFrame
end

-- ============================================================
-- INPUT OLUŞTURUCU
-- ============================================================
local function createInput(parent, text, defaultText, callback)
	local IFrame = Instance.new("Frame")
	IFrame.Parent = parent
	IFrame.Size = UDim2.new(1, -10, 0, 52)
	IFrame.BackgroundColor3 = theme.bgLighter
	IFrame.BackgroundTransparency = 0.15
	IFrame.BorderSizePixel = 0
	Instance.new("UICorner", IFrame).CornerRadius = UDim.new(0, 8)
	table.insert(themeElements, {obj = IFrame, prop = "BackgroundColor3", key = "bgLighter"})
	
	local IStroke = Instance.new("UIStroke", IFrame)
	IStroke.Color = theme.border
	IStroke.Thickness = 1
	IStroke.Transparency = 0.4
	table.insert(themeElements, {obj = IStroke, prop = "Color", key = "border"})
	
	local IText = Instance.new("TextLabel", IFrame)
	IText.Size = UDim2.new(1, -16, 0, 16)
	IText.Position = UDim2.new(0, 10, 0, 6)
	IText.BackgroundTransparency = 1
	IText.Font = Enum.Font.GothamMedium
	IText.Text = text
	IText.TextColor3 = Color3.fromRGB(160, 160, 170)
	IText.TextSize = 11
	IText.TextXAlignment = Enum.TextXAlignment.Left
	
	local TextBox = Instance.new("TextBox", IFrame)
	TextBox.Size = UDim2.new(1, -20, 0, 22)
	TextBox.Position = UDim2.new(0, 10, 0, 24)
	TextBox.BackgroundColor3 = Color3.fromRGB(14, 14, 18)
	TextBox.BackgroundTransparency = 0.2
	TextBox.TextColor3 = Color3.fromRGB(255, 255, 255)
	TextBox.Font = Enum.Font.Gotham
	TextBox.TextSize = 11
	TextBox.Text = defaultText
	TextBox.ClearTextOnFocus = false
	TextBox.BorderSizePixel = 0
	Instance.new("UICorner", TextBox).CornerRadius = UDim.new(0, 6)
	
	TextBox.FocusLost:Connect(function()
		if callback then callback(TextBox.Text) end
	end)
	
	return IFrame, TextBox
end

-- ============================================================
-- ANA SAYFA ELEMANLARI
-- ============================================================
createToggle(MainContent, "AutoFarm", L("autoFarm"), function(state)
	autoFarmEnabled = state
	if state then
		if not roundActive or not start_position then
			farming = false
			saveSettings()
			return
		end
		farming = roundActive and not isDead and not bag_full
		if farming then prepareFarmCharacter() end
	else
		farming = false
        if not resetting then restoreFarmCharacterPosition() end
	end
end)

createToggle(MainContent, "AutoReset", L("autoReset"), function(state)
	autoResetEnabled = state
end)

createToggle(MainContent, "AntiAFK", L("antiAfk"), function(state)
	if antiAfkConnection then
		antiAfkConnection:Disconnect()
		antiAfkConnection = nil
	end
	if state then
		antiAfkConnection = LocalPlayer.Idled:Connect(function()
			pcall(function()
				local VirtualUser = game:GetService("VirtualUser")
				VirtualUser:CaptureController()
				VirtualUser:ClickButton2(Vector2.new(0, 0))
			end)
		end)
	end
	saveSettings()
end)

local speedInputFrame, speedBox = createInput(MainContent, L("speed"), tostring(farmSpeed), function(val)
	local num = tonumber(val)
	if num then
		farmSpeed = num >= 21 and 21 or 20
		saveSettings()
	end
	speedBox.Text = tostring(farmSpeed)
end)

local WarningLabel = Instance.new("TextLabel", MainContent)
WarningLabel.Size = UDim2.new(1, -10, 0, 16)
WarningLabel.BackgroundTransparency = 1
WarningLabel.Font = Enum.Font.Gotham
WarningLabel.Text = "⚠️ " .. L("warning")
WarningLabel.TextColor3 = Color3.fromRGB(255, 180, 50)
WarningLabel.TextSize = 10
WarningLabel.TextXAlignment = Enum.TextXAlignment.Center

local OtherHeader = Instance.new("TextLabel", MainContent)
OtherHeader.Name = "FarmOtherHeader"
OtherHeader.Size = UDim2.new(1, -10, 0, 24)
OtherHeader.BackgroundTransparency = 1
OtherHeader.Font = Enum.Font.GothamBold
OtherHeader.Text = currentLang == "TR" and "OTHER" or "OTHER"
OtherHeader.TextColor3 = theme.accent
OtherHeader.TextSize = 12
OtherHeader.TextXAlignment = Enum.TextXAlignment.Left

createToggle(MainContent, "AntiFling", "Anti fling", function(state)
    antiFlingEnabled = state
    if state then
        startAutoAntiFling()
    else
        stopAutoAntiFling()
    end
end)

createToggle(MainContent, "AutoPositionRecovery", currentLang == "TR" and "Otomatik konumuma dön" or "Auto return to saved position", function(state)
    autoPositionRecoveryEnabled = state
    if state then
        startAutoPositionRecovery()
    else
        stopAutoPositionRecovery()
    end
end)

-- Menü, sekme ve hover animasyonları varsayılan olarak açık kalır.
-- Kullanıcı arayüzündeki üç eski aç/kapat anahtarı kaldırıldı.

-- ============================================================
-- TROLL ANİMASYONLARI
-- Yalnızca isim filtresine uyan animasyon paketleri yüklenir.
-- Farm akışına müdahale etmemek için bu sistem ayrı tutulur.
-- ============================================================
local trollAnimationCatalog = {}
local trollAnimationRows = {}
local activeTrollAnimationName = nil
local originalAnimateIds = {}
local trollAnimationBusy = false

local TROLL_ANIMATION_URLS = {
	"https://raw.githubusercontent.com/7yd7/sniper-Emote/refs/heads/test/AnimationSniper.json",
	"https://raw.githubusercontent.com/7yd7/sniper-Emote/refs/heads/test/AnimationSniperoffsale.json"
}

local TROLL_ANIMATION_KEYWORDS = {
	"troll", "goofy", "zombie", "oldschool", "old school", "levitation",
	"silly", "flop", "ragdoll", "laugh", "monster", "ghost", "alien",
	"skeleton", "creepy", "horror", "weird", "funny", "clown", "meme",
	"dizzy", "crazy", "bizarre"
}

local AnimationsHeader = Instance.new("TextLabel", AnimationsContent)
AnimationsHeader.Name = "AnimationsHeader"
AnimationsHeader.Size = UDim2.new(1, -8, 0, 25)
AnimationsHeader.BackgroundTransparency = 1
AnimationsHeader.Text = currentLang == "TR" and "FULL TROLL ANİMASYONLARI" or "FULL TROLL ANIMATIONS"
AnimationsHeader.TextColor3 = theme.accent
AnimationsHeader.TextSize = 13
AnimationsHeader.Font = Enum.Font.GothamBold
AnimationsHeader.TextXAlignment = Enum.TextXAlignment.Left

local AnimationsInfo = Instance.new("TextLabel", AnimationsContent)
AnimationsInfo.Name = "AnimationsInfo"
AnimationsInfo.Size = UDim2.new(1, -8, 0, 34)
AnimationsInfo.BackgroundTransparency = 1
AnimationsInfo.Text = currentLang == "TR"
	and "Liste GitHub animasyon kataloğundan taranır. Normal danslar filtre dışında bırakılır."
	or "Scans the GitHub animation catalog. Regular dances are filtered out."
AnimationsInfo.TextColor3 = theme.textDim
AnimationsInfo.TextSize = 10
AnimationsInfo.TextWrapped = true
AnimationsInfo.Font = Enum.Font.Gotham
AnimationsInfo.TextXAlignment = Enum.TextXAlignment.Left

local AnimationsStatus = Instance.new("TextLabel", AnimationsContent)
AnimationsStatus.Name = "AnimationsStatus"
AnimationsStatus.Size = UDim2.new(1, -8, 0, 20)
AnimationsStatus.BackgroundTransparency = 1
AnimationsStatus.Text = currentLang == "TR" and "Henüz yüklenmedi." or "Not loaded yet."
AnimationsStatus.TextColor3 = theme.textDim
AnimationsStatus.TextSize = 10
AnimationsStatus.Font = Enum.Font.Gotham
AnimationsStatus.TextXAlignment = Enum.TextXAlignment.Left

local function makeAnimationActionButton(parent, buttonText, callback, order)
	local button = Instance.new("TextButton", parent)
	button.Size = UDim2.new(1, -8, 0, 32)
	button.BackgroundColor3 = theme.bgLighter
	button.BackgroundTransparency = 0.1
	button.BorderSizePixel = 0
	button.Text = buttonText
	button.TextColor3 = theme.text
	button.TextSize = 11
	button.Font = Enum.Font.GothamBold
	button.LayoutOrder = order or 0
	button.AutoButtonColor = true
	Instance.new("UICorner", button).CornerRadius = UDim.new(0, 7)
	local stroke = Instance.new("UIStroke", button)
	stroke.Color = theme.border
	stroke.Transparency = 0.35
	table.insert(themeElements, {obj = button, prop = "BackgroundColor3", key = "bgLighter"})
	table.insert(themeElements, {obj = stroke, prop = "Color", key = "border"})
	button.Activated:Connect(callback)
	return button
end

local function clearTrollAnimationRows()
	for _, row in ipairs(trollAnimationRows) do
		if row and row.Parent then row:Destroy() end
	end
	table.clear(trollAnimationRows)
end

local function isTrollAnimationName(name)
	local lowerName = string.lower(tostring(name or ""))
	for _, keyword in ipairs(TROLL_ANIMATION_KEYWORDS) do
		if lowerName:find(keyword, 1, true) then
			return true
		end
	end
	return false
end

local function refreshCharacterAnimationController()
	if autoFarmEnabled or farming or resetting then return end
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		pcall(function()
			for _, track in ipairs(hum:GetPlayingAnimationTracks()) do
				track:Stop(0.12)
			end
			hum:ChangeState(Enum.HumanoidStateType.Running)
		end)
	end
end

local function restoreTrollAnimationSet()
	local char = LocalPlayer.Character
	local animate = char and char:FindFirstChild("Animate")
	if animate then
		for animationObject, originalId in pairs(originalAnimateIds) do
			if animationObject and animationObject.Parent then
				pcall(function() animationObject.AnimationId = originalId end)
			end
		end
	end
	table.clear(originalAnimateIds)
	activeTrollAnimationName = nil
	refreshCharacterAnimationController()
end

local function collectBundleAnimations(bundleItems)
	local mappings = {}
	if type(bundleItems) ~= "table" then return mappings end

	for _, assetIds in pairs(bundleItems) do
		if type(assetIds) == "table" then
			for _, assetId in pairs(assetIds) do
				local ok, objects = pcall(function()
					return game:GetObjects("rbxassetid://" .. tostring(assetId))
				end)
				if ok and type(objects) == "table" then
					local function scan(node, path)
						for _, child in ipairs(node:GetChildren()) do
							if child:IsA("Animation") then
								local parts = string.split(path .. "." .. child.Name, ".")
								if #parts >= 2 then
									table.insert(mappings, {
										category = parts[#parts - 1],
										name = parts[#parts],
										animationId = child.AnimationId
									})
								end
							elseif #child:GetChildren() > 0 then
								scan(child, path .. "." .. child.Name)
							end
						end
					end
					for _, object in ipairs(objects) do
						scan(object, object.Name)
						task.delay(0.1, function()
							if object and object.Parent then pcall(function() object:Destroy() end) end
						end)
					end
				end
			end
		end
	end
	return mappings
end

local function applyTrollAnimationPack(item)
	if trollAnimationBusy then return end
	if autoFarmEnabled or farming or resetting then
		AnimationsStatus.Text = currentLang == "TR"
			and "Önce AutoFarm'ı kapat."
			or "Turn off AutoFarm first."
		return
	end
	if not item or type(item.bundledItems) ~= "table" then
		AnimationsStatus.Text = currentLang == "TR" and "Bu pakette animasyon verisi yok." or "This pack has no animation data."
		return
	end

	if activeTrollAnimationName then
		restoreTrollAnimationSet()
	end
	trollAnimationBusy = true
	AnimationsStatus.Text = (currentLang == "TR" and "Uygulanıyor: " or "Applying: ") .. tostring(item.name)
	local char = LocalPlayer.Character or LocalPlayer.CharacterAdded:Wait()
	local animate = char:WaitForChild("Animate", 5)
	if not animate then
		AnimationsStatus.Text = currentLang == "TR" and "Animate klasörü bulunamadı." or "Animate folder not found."
		trollAnimationBusy = false
		return
	end

	local mappings = collectBundleAnimations(item.bundledItems)
	if #mappings == 0 then
		AnimationsStatus.Text = currentLang == "TR" and "Paket animasyonları okunamadı." or "Could not read this pack's animations."
		trollAnimationBusy = false
		return
	end

	if next(originalAnimateIds) == nil then
		for _, descendant in ipairs(animate:GetDescendants()) do
			if descendant:IsA("Animation") then
				originalAnimateIds[descendant] = descendant.AnimationId
			end
		end
	end

	local mappingByCategory = {}
	for _, mapping in ipairs(mappings) do
		local category = string.lower(mapping.category)
		mappingByCategory[category] = mappingByCategory[category] or {}
		mappingByCategory[category][string.lower(mapping.name)] = mapping.animationId
	end

	local changed = 0
	for category, byName in pairs(mappingByCategory) do
		local categoryFolder = animate:FindFirstChild(category)
		if not categoryFolder then
			for _, child in ipairs(animate:GetChildren()) do
				if string.lower(child.Name) == category then
					categoryFolder = child
					break
				end
			end
		end
		if categoryFolder then
			for _, animationObject in ipairs(categoryFolder:GetChildren()) do
				if animationObject:IsA("Animation") then
					local replacement = byName[string.lower(animationObject.Name)]
					if replacement then
						animationObject.AnimationId = replacement
						changed += 1
					end
				end
			end
		end
	end

	if changed > 0 then
		activeTrollAnimationName = item.name
		refreshCharacterAnimationController()
		AnimationsStatus.Text = (currentLang == "TR" and "Aktif: " or "Active: ") .. item.name .. " (" .. changed .. ")"
	else
		AnimationsStatus.Text = currentLang == "TR"
			and "Bu paket karakter animasyonlarıyla eşleşmedi."
			or "This pack did not match the character animation rig."
	end
	trollAnimationBusy = false
end

local function renderTrollAnimationList()
	clearTrollAnimationRows()
	table.sort(trollAnimationCatalog, function(a, b)
		return string.lower(a.name) < string.lower(b.name)
	end)
	for index, item in ipairs(trollAnimationCatalog) do
		local row = makeAnimationActionButton(
			AnimationsContent,
			"▶  " .. tostring(item.name),
			function() applyTrollAnimationPack(item) end,
			100 + index
		)
		table.insert(trollAnimationRows, row)
	end
end

local function loadTrollAnimationCatalog()
	if AnimationsStatus:GetAttribute("Loading") then return end
	AnimationsStatus:SetAttribute("Loading", true)
	AnimationsStatus.Text = currentLang == "TR" and "Katalog indiriliyor..." or "Downloading catalog..."
	task.spawn(function()
		local found = {}
		local seen = {}
		local loadedSources = 0
		for _, url in ipairs(TROLL_ANIMATION_URLS) do
			local ok, decoded = pcall(function()
				local raw = game:HttpGet(url)
				local data = HttpService:JSONDecode(raw)
				return data and data.data or {}
			end)
			if ok and type(decoded) == "table" then
				loadedSources += 1
				for _, item in pairs(decoded) do
					local id = tonumber(item.id)
					local name = tostring(item.name or "")
					if id and id > 0 and not seen[id] and isTrollAnimationName(name) and type(item.bundledItems) == "table" then
						seen[id] = true
						table.insert(found, {
							id = id,
							name = name,
							bundledItems = item.bundledItems
						})
					end
				end
			end
			task.wait(0.1)
		end
		trollAnimationCatalog = found
		renderTrollAnimationList()
		AnimationsStatus:SetAttribute("Loading", false)
		if loadedSources == 0 then
			AnimationsStatus.Text = currentLang == "TR"
				and "Katalog indirilemedi. Executor HTTP desteğini kontrol et."
				or "Could not download catalog. Check executor HTTP support."
		elseif #found == 0 then
			AnimationsStatus.Text = currentLang == "TR"
				and "Filtreye uyan troll paketi bulunamadı."
				or "No troll packs matched the filter."
		else
			AnimationsStatus.Text = (currentLang == "TR" and "Bulunan troll paketi: " or "Troll packs found: ") .. #found
		end
	end)
end

makeAnimationActionButton(
	AnimationsContent,
	currentLang == "TR" and "TROLL ANİMASYONLARINI YÜKLE" or "LOAD TROLL ANIMATIONS",
	loadTrollAnimationCatalog,
	1
)
makeAnimationActionButton(
	AnimationsContent,
	currentLang == "TR" and "ANİMASYONU DURDUR / ESKİ HALİNE DÖN" or "STOP / RESTORE DEFAULT ANIMATIONS",
	function()
		restoreTrollAnimationSet()
		AnimationsStatus.Text = currentLang == "TR" and "Varsayılan animasyonlara dönüldü." or "Default animations restored."
	end,
	2
)

-- Farm veya respawn başladığında animasyon paketini geri al.
task.spawn(function()
	while ScreenGui.Parent do
		if activeTrollAnimationName and (autoFarmEnabled or farming or resetting) then
			restoreTrollAnimationSet()
			AnimationsStatus.Text = currentLang == "TR"
				and "Farm için animasyon geri alındı."
				or "Animation pack restored for Farm."
		end
		task.wait(0.25)
	end
end)

LocalPlayer.CharacterAdded:Connect(function()
	if activeTrollAnimationName then
		restoreTrollAnimationSet()
	end
end)

-- ============================================================

-- ============================================================
-- DİĞER SAYFA ELEMANLARI
-- ============================================================
createToggle(MiscContent, "AutoSave", L("autoSave"), function(state)
	autoSaveEnabled = state
	savedToggleStates.AutoSave = state
	saveSettings(true)
end)

local AutoSaveInfo = Instance.new("TextLabel", MiscContent)
AutoSaveInfo.Size = UDim2.new(1, -12, 0, 30)
AutoSaveInfo.BackgroundTransparency = 1
AutoSaveInfo.Font = Enum.Font.Gotham
AutoSaveInfo.TextSize = 10
AutoSaveInfo.TextWrapped = true
AutoSaveInfo.TextXAlignment = Enum.TextXAlignment.Left
AutoSaveInfo.TextYAlignment = Enum.TextYAlignment.Center
AutoSaveInfo.TextColor3 = theme.textDim
if type(readfile) == "function" and type(writefile) == "function" then
	AutoSaveInfo.Text = "Kalıcı AutoSave hazır: HEXY_MM2_Farm_Settings.json"
else
	AutoSaveInfo.Text = "Kalıcı kayıt için executor readfile/writefile desteği gerekir."
end

createInput(MiscContent, L("webhookPlaceholder"), webhookURL, function(val)
	webhookURL = val
	saveSettings()
end)

local WebhookTimerLabel = Instance.new("TextLabel", MiscContent)
WebhookTimerLabel.Size = UDim2.new(1, -10, 0, 20)
WebhookTimerLabel.BackgroundTransparency = 1
WebhookTimerLabel.Font = Enum.Font.GothamBold
WebhookTimerLabel.Text = L("webhookTimer") .. "00:00"
WebhookTimerLabel.TextColor3 = Color3.fromRGB(255, 200, 100)
WebhookTimerLabel.TextSize = 11
WebhookTimerLabel.TextXAlignment = Enum.TextXAlignment.Center

-- ============================================================
-- ALT PROFİL ÇUBUĞU
-- ============================================================
local BottomBar = Instance.new("Frame", MainFrame)
BottomBar.Size = UDim2.new(1, 0, 0, 50)
BottomBar.Position = UDim2.new(0, 0, 1, -50)
BottomBar.BackgroundColor3 = theme.bgLight
BottomBar.BackgroundTransparency = 0.15
BottomBar.BorderSizePixel = 0
table.insert(themeElements, {obj = BottomBar, prop = "BackgroundColor3", key = "bgLight"})

Instance.new("UICorner", BottomBar).CornerRadius = UDim.new(0, 12)
local BottomFix = Instance.new("Frame", BottomBar)
BottomFix.Size = UDim2.new(1, 0, 0, 12)
BottomFix.Position = UDim2.new(0, 0, 0, 0)
BottomFix.BackgroundColor3 = theme.bgLight
BottomFix.BackgroundTransparency = 0.15
BottomFix.BorderSizePixel = 0
table.insert(themeElements, {obj = BottomFix, prop = "BackgroundColor3", key = "bgLight"})

local BottomStroke = Instance.new("UIStroke", BottomBar)
BottomStroke.Color = theme.border
BottomStroke.Thickness = 1
BottomStroke.Transparency = 0.4
table.insert(themeElements, {obj = BottomStroke, prop = "Color", key = "border"})

local ProfileIcon = Instance.new("ImageLabel", BottomBar)
ProfileIcon.BackgroundTransparency = 1
ProfileIcon.Size = UDim2.new(0, 36, 0, 36)
ProfileIcon.Position = UDim2.new(0, 10, 0.5, -18)
ProfileIcon.Image = "https://www.roblox.com/headshot-thumbnail/image?userId="..targetUserId.."&width=420&height=420&format=png"
Instance.new("UICorner", ProfileIcon).CornerRadius = UDim.new(1, 0)

local NameLabel = Instance.new("TextLabel", BottomBar)
NameLabel.BackgroundTransparency = 1
NameLabel.Position = UDim2.new(0, 54, 0, 6)
NameLabel.Size = UDim2.new(0, 150, 0, 18)
NameLabel.Font = Enum.Font.GothamBold
NameLabel.Text = targetUserName
NameLabel.TextColor3 = Color3.fromRGB(220, 200, 255)
NameLabel.TextSize = 12
NameLabel.TextXAlignment = Enum.TextXAlignment.Left

local CoinLabel = Instance.new("TextLabel", BottomBar)
CoinLabel.BackgroundTransparency = 1
CoinLabel.Position = UDim2.new(0, 54, 0, 24)
CoinLabel.Size = UDim2.new(0, 120, 0, 16)
CoinLabel.Font = Enum.Font.GothamBold
CoinLabel.Text = L("coin") .. "0"
CoinLabel.TextColor3 = Color3.fromRGB(255, 215, 0)
CoinLabel.TextSize = 11
CoinLabel.TextXAlignment = Enum.TextXAlignment.Left

local TimeLabel = Instance.new("TextLabel", BottomBar)
TimeLabel.BackgroundTransparency = 1
TimeLabel.Position = UDim2.new(1, -130, 0, 6)
TimeLabel.Size = UDim2.new(0, 120, 0, 18)
TimeLabel.Font = Enum.Font.GothamBold
TimeLabel.Text = "00:00:00"
TimeLabel.TextColor3 = Color3.fromRGB(200, 200, 210)
TimeLabel.TextSize = 12
TimeLabel.TextXAlignment = Enum.TextXAlignment.Right

local LangStatus = Instance.new("TextLabel", BottomBar)
LangStatus.BackgroundTransparency = 1
LangStatus.Position = UDim2.new(1, -130, 0, 24)
LangStatus.Size = UDim2.new(0, 120, 0, 16)
LangStatus.Font = Enum.Font.Gotham
LangStatus.Text = L("langStatus")
LangStatus.TextColor3 = Color3.fromRGB(150, 150, 160)
LangStatus.TextSize = 10
LangStatus.TextXAlignment = Enum.TextXAlignment.Right

-- ============================================================
-- YENİ GÖRÜNÜM
-- ============================================================
do
	local PINK = Color3.fromRGB(255, 30, 140)
	local WHITE = Color3.fromRGB(255, 255, 255)

	local function place(obj, x, y, w, h)
		obj.Position = UDim2.new(0, x, 0, y)
		obj.Size = UDim2.new(0, w, 0, h)
	end

	local function outline(obj, transparency)
		local st = obj:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke", obj)
		st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		st.Color = PINK
		st.Thickness = 1
		st.Transparency = transparency or 0.35
		if not obj:FindFirstChildOfClass("UICorner") then
			Instance.new("UICorner", obj).CornerRadius = UDim.new(0, 8)
		end
	end

	TopBar.Size = UDim2.new(1, 0, 0, 94)
	TopBar.ClipsDescendants = true
	local banner = TopBar:FindFirstChildOfClass("ImageLabel")
	if banner then
		banner.AnchorPoint = Vector2.new(0.5, 0.5)
		banner.Position = UDim2.new(0.5, 0, 0.5, 0)
		banner.Size = UDim2.new(0, 480, 0, 270)
		banner.ScaleType = Enum.ScaleType.Fit
		local fade = Instance.new("UIGradient", banner)
		fade.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.15, 0),
			NumberSequenceKeypoint.new(0.85, 0),
			NumberSequenceKeypoint.new(1, 1)
		})
	end
	if LOGO_ID ~= "" then
		local mini = Instance.new("ImageLabel", TopBar)
		mini.BackgroundTransparency = 1
		mini.Image = LOGO_ID
		mini.ZIndex = 4
		place(mini, 10, 20, 50, 50)
		Instance.new("UICorner", mini).CornerRadius = UDim.new(1, 0)
	end

	place(Sidebar, 9, 100, 130, 266)
	Sidebar.BackgroundTransparency = 1
	SidebarStroke.Enabled = false
	for i, btn in ipairs(tabButtons) do
		place(btn, 0, (i - 1) * 38, 130, 34)
		btn.Text = "             " .. btn.Text
		btn.TextXAlignment = Enum.TextXAlignment.Left
		outline(btn, 0.3)
	end

	local status = Sidebar:FindFirstChild("StatusBox")
	if status then
		outline(status, 0.3)
		local t = status:FindFirstChildOfClass("TextLabel")
		if t then
			t.Text = currentLang == "TR" and "✅  Durum:\nHazır!" or "✅  Status:\nReady!"
		end
	end

	place(ContentFrame, 147, 100, 292, 232)
	ContentFrame.BackgroundColor3 = theme.bg
	ContentFrame.BackgroundTransparency = 0.25
	outline(ContentFrame)

	local function section(text, order)
		local t = Instance.new("TextLabel", MainContent)
		t.BackgroundTransparency = 1
		t.Size = UDim2.new(1, -10, 0, 22)
		t.Font = Enum.Font.GothamBold
		t.Text = "◆  " .. text
		t.TextColor3 = WHITE
		t.TextSize = 15
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.LayoutOrder = order
	end
	MainContent:FindFirstChildOfClass("UIListLayout").Padding = UDim.new(0, 5)
	MainContent.ScrollBarImageColor3 = PINK
	section("Farm", 1)
	section(currentLang == "TR" and "Diğer" or "Other", 6)

	local rows = {}
	for _, child in ipairs(MainContent:GetChildren()) do
		if child:IsA("Frame") then table.insert(rows, child) end
	end
	local order = {2, 3, 7, 8, 4}
	for i, row in ipairs(rows) do
		row.LayoutOrder = order[i] or 9
		row.BackgroundColor3 = theme.bg
		outline(row, 0.7)
	end
	WarningLabel.LayoutOrder = 5

	speedInputFrame.Size = UDim2.new(1, -10, 0, 36)
	local speedTitle = speedInputFrame:FindFirstChildOfClass("TextLabel")
	place(speedTitle, 12, 0, 100, 36)
	speedTitle.TextColor3 = WHITE
	speedTitle.TextSize = 12
	speedBox.Position = UDim2.new(1, -58, 0.5, -12)
	speedBox.Size = UDim2.new(0, 48, 0, 24)
	outline(speedBox, 0.3)
	speedBox.TextEditable = false
	speedBox.Active = false
	speedBox.Selectable = false

	local hit = Instance.new("TextButton", speedInputFrame)
	hit.BackgroundTransparency = 1
	hit.Text = ""
	hit.Position = UDim2.new(1, -156, 0, 0)
	hit.Size = UDim2.new(0, 86, 1, 0)

	local track = Instance.new("Frame", hit)
	track.BorderSizePixel = 0
	track.BackgroundColor3 = Color3.fromRGB(70, 20, 45)
	track.Position = UDim2.new(0, 8, 0.5, -3)
	track.Size = UDim2.new(1, -16, 0, 6)
	Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)

	local fill = Instance.new("Frame", track)
	fill.BorderSizePixel = 0
	fill.BackgroundColor3 = PINK
	Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)

	local knob = Instance.new("Frame", track)
	knob.BorderSizePixel = 0
	knob.BackgroundColor3 = WHITE
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Size = UDim2.new(0, 14, 0, 14)
	Instance.new("UICorner", knob).CornerRadius = UDim.new(1, 0)

	local function showSpeed()
		local alpha = farmSpeed - 20
		fill.Size = UDim2.new(alpha, 0, 1, 0)
		knob.Position = UDim2.new(alpha, 0, 0.5, 0)
		speedBox.Text = tostring(farmSpeed)
	end
	showSpeed()

	local sliding = false
	local function setFromX(x)
		local alpha = (x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1)
		farmSpeed = alpha >= 0.5 and 21 or 20
		showSpeed()
	end

	local function isPress(input)
		return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
	end

	hit.InputBegan:Connect(function(input)
		if isPress(input) then
			sliding = true
			MainContent.ScrollingEnabled = false
			setFromX(input.Position.X)
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if sliding and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			setFromX(input.Position.X)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if sliding and isPress(input) then
			sliding = false
			MainContent.ScrollingEnabled = true
			saveSettings()
		end
	end)

	local panel = MainFrame:FindFirstChild("LogoPanel")
	if panel then
		place(panel, 447, 100, 204, 232)
		panel.BackgroundTransparency = 0.35
		outline(panel)
		local logo = panel:FindFirstChildOfClass("ImageLabel")
		if logo then
			place(logo, 6, 20, 192, 192)
			logo.ScaleType = Enum.ScaleType.Fit
		end
		local credit = panel:FindFirstChildOfClass("TextLabel")
		if credit and logo then
			credit.Parent = MainFrame
			place(credit, 447, 338, 204, 30)
			credit.Text = "HEXY Script | MM2"
			credit.TextColor3 = WHITE
		end
	end

	place(BottomBar, 147, 337, 292, 32)
	BottomFix.Visible = false
	outline(BottomBar, 0.6)
	place(ProfileIcon, 4, 3, 26, 26)
	place(NameLabel, 36, 2, 160, 14)
	place(CoinLabel, 36, 16, 160, 14)
	place(TimeLabel, 202, 9, 82, 14)
	LangStatus.Visible = false
end

-- ============================================================
-- MENÜ AÇMA/KAPAMA ANİMASYONLARI
-- ============================================================
local menuAnimationToken = 0
local menuScale = MainFrame:FindFirstChild("MenuScale")
local finalTopBarPosition = TopBar.Position
local finalSidebarPosition = Sidebar.Position
local finalContentPosition = ContentFrame.Position
local finalBottomPosition = BottomBar.Position

setMenuVisible = function(visible)
	if visible == isVisible and ((visible and MainFrame.Visible) or not visible) then return end
	menuAnimationToken += 1
	local token = menuAnimationToken
	isVisible = visible
	local targetScale = MENU_SIZE
	local camera = Workspace.CurrentCamera
	if camera then
		local viewport = camera.ViewportSize
		targetScale = math.min(targetScale, (viewport.X - 20) / 660, (viewport.Y - 20) / 374)
	end
	targetScale = math.max(0.4, targetScale)

	if not menuScale then
		menuScale = MainFrame:FindFirstChild("MenuScale") or Instance.new("UIScale", MainFrame)
		menuScale.Name = "MenuScale"
	end

	if not menuAnimationsEnabled then
		MainFrame.Visible = visible
		menuScale.Scale = targetScale
		MainFrame.BackgroundTransparency = theme.transparency
		MainStroke.Transparency = 0.3
		TopBar.Position = finalTopBarPosition
		Sidebar.Position = finalSidebarPosition
		ContentFrame.Position = finalContentPosition
		BottomBar.Position = finalBottomPosition
		return
	end

	local info = TweenInfo.new(0.24, Enum.EasingStyle.Quart, visible and Enum.EasingDirection.Out or Enum.EasingDirection.In)
	if visible then
		MainFrame.Visible = true
		menuScale.Scale = targetScale * 0.88
		MainFrame.BackgroundTransparency = math.min(1, theme.transparency + 0.35)
		MainStroke.Transparency = 0.85
		TopBar.Position = finalTopBarPosition + UDim2.new(0, 0, 0, -8)
		Sidebar.Position = finalSidebarPosition + UDim2.new(0, -8, 0, 0)
		ContentFrame.Position = finalContentPosition + UDim2.new(0, 8, 0, 0)
		BottomBar.Position = finalBottomPosition + UDim2.new(0, 0, 0, 8)

		TweenService:Create(menuScale, info, {Scale = targetScale}):Play()
		TweenService:Create(MainFrame, info, {BackgroundTransparency = theme.transparency}):Play()
		TweenService:Create(MainStroke, info, {Transparency = 0.3}):Play()
		TweenService:Create(TopBar, info, {Position = finalTopBarPosition}):Play()
		task.delay(0.045, function()
			if token ~= menuAnimationToken then return end
			TweenService:Create(Sidebar, info, {Position = finalSidebarPosition}):Play()
		end)
		task.delay(0.085, function()
			if token ~= menuAnimationToken then return end
			TweenService:Create(ContentFrame, info, {Position = finalContentPosition}):Play()
			TweenService:Create(BottomBar, info, {Position = finalBottomPosition}):Play()
		end)
	else
		local closeInfo = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		TweenService:Create(menuScale, closeInfo, {Scale = targetScale * 0.9}):Play()
		TweenService:Create(MainFrame, closeInfo, {BackgroundTransparency = math.min(1, theme.transparency + 0.35)}):Play()
		TweenService:Create(MainStroke, closeInfo, {Transparency = 0.9}):Play()
		task.delay(0.19, function()
			if token ~= menuAnimationToken then return end
			MainFrame.Visible = false
			menuScale.Scale = targetScale
			MainFrame.BackgroundTransparency = theme.transparency
			MainStroke.Transparency = 0.3
			TopBar.Position = finalTopBarPosition
			Sidebar.Position = finalSidebarPosition
			ContentFrame.Position = finalContentPosition
			BottomBar.Position = finalBottomPosition
		end)
	end
end

-- ============================================================
-- İSİM SANSÜRLEME
-- ============================================================
do
	NameLabel.Size = UDim2.new(0, 112, 0, 14)
	NameLabel.TextTruncate = Enum.TextTruncate.AtEnd

	local check = Instance.new("TextButton", BottomBar)
	check.Position = UDim2.new(0, 154, 0, 1)
	check.Size = UDim2.new(0, 16, 0, 16)
	check.BorderSizePixel = 0
	check.Font = Enum.Font.GothamBold
	check.TextSize = 13
	check.TextColor3 = Color3.fromRGB(255, 255, 255)
	Instance.new("UICorner", check).CornerRadius = UDim.new(0, 4)
	local st = Instance.new("UIStroke", check)
	st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	st.Color = Color3.fromRGB(255, 30, 140)

	local hidden = savedToggleStates.HideName == true
	local function show()
		NameLabel.Text = hidden and "********" or targetUserName
		check.Text = hidden and "✓" or ""
		check.BackgroundColor3 = hidden and theme.accent or theme.bg
	end
	show()

	check.Activated:Connect(function()
		hidden = not hidden
		savedToggleStates.HideName = hidden
		show()
		saveSettings()
	end)
end

-- ============================================================
-- BOYUTLANDIRMA
-- ============================================================
do
	local scale = MainFrame:FindFirstChild("MenuScale") or Instance.new("UIScale", MainFrame)

	local grip = Instance.new("TextButton", MainFrame)
	grip.Name = "ResizeGrip"
	grip.AnchorPoint = Vector2.new(1, 1)
	grip.Position = UDim2.new(1, -2, 1, -2)
	grip.Size = UDim2.new(0, 22, 0, 22)
	grip.BackgroundTransparency = 1
	grip.Text = "◢"
	grip.TextColor3 = Color3.fromRGB(255, 30, 140)
	grip.TextSize = 16
	grip.Font = Enum.Font.GothamBold
	grip.ZIndex = 30

	local resizing = false
	local startPoint, startScale

	grip.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			resizing = true
			startPoint = input.Position
			startScale = scale.Scale
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if not resizing then return end
		if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
		local delta = input.Position - startPoint
		local maxSize = 1.6
		local camera = Workspace.CurrentCamera
		if camera then
			local vp = camera.ViewportSize
			maxSize = math.min(maxSize, (vp.X - 20) / 660, (vp.Y - 20) / 374)
		end
		local wanted = startScale + delta.X / 660 + delta.Y / 374
		MENU_SIZE = math.min(math.max(wanted, 0.6), maxSize)
		scale.Scale = MENU_SIZE
	end)

	UserInputService.InputEnded:Connect(function(input)
		if resizing and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			resizing = false
			saveSettings()
		end
	end)
end

-- ============================================================
-- SÜRE & WEBHOOK SAYAÇ DÖNGÜLERİ
-- ============================================================
task.spawn(function()
	while task.wait(1) do
		if getgenv()[sessionKey] ~= mySession then break end
		local diff = os.difftime(os.time(), startTime)
		local h = math.floor(diff / 3600)
		local m = math.floor((diff % 3600) / 60)
		local s = diff % 60
		TimeLabel.Text = string.format("%02d:%02d:%02d", h, m, s)
		CoinLabel.Text = L("coin") .. tostring(totalCoins)
		
		local elapsed = os.time() - lastWebhook
		local remaining = math.max(0, webhookCooldown - elapsed)
		local mins = math.floor(remaining / 60)
		local secs = remaining % 60
		WebhookTimerLabel.Text = L("webhookTimer") .. string.format("%02d:%02d", mins, secs)
	end
end)

-- ============================================================
-- SÜRÜKLEME
-- ============================================================
local dragging = false
local dragStart, startPos

TopBar.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragStart = input.Position
		startPos = MainFrame.Position
	end
end)

UserInputService.InputChanged:Connect(function(input)
	if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
		local delta = input.Position - dragStart
		MainFrame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end)

-- ============================================================
-- OYUN MEKANİKLERİ & FARM MANTIĞI
-- ============================================================
local collectedCoins = {}
local COIN_COOLDOWN = 0.8

local function isCoinValid(coin)
	if getgenv()[sessionKey] ~= mySession then return false end
	if not coin or not coin.Parent then return false end
	if not coin:FindFirstChild("TouchInterest") then return false end
	if collectedCoins[coin] then
		if tick() - collectedCoins[coin] < COIN_COOLDOWN then
			return false
		else
			collectedCoins[coin] = nil
		end
	end
	return true
end

local function get_nearest_coin()
	local hrp = getHRP()
	if not hrp then return nil, math.huge end
	local closest, dist = nil, math.huge
	for _, m in pairs(workspace:GetChildren()) do
		if getgenv()[sessionKey] ~= mySession then return nil, math.huge end
		if m:FindFirstChild("CoinContainer") then
			for _, coin in pairs(m.CoinContainer:GetChildren()) do
				if coin:IsA("BasePart") and isCoinValid(coin) then
					local d = (hrp.Position - coin.Position).Magnitude
					if d < dist then
						closest, dist = coin, d
					end
				end
			end
		end
	end
	return closest, dist
end

local logoUrlCache = nil
local function getLogoUrl()
	if logoUrlCache then return logoUrlCache end
	pcall(function()
		local assetId = LOGO_ID:match("%d+")
		local raw = game:HttpGet("https://thumbnails.roblox.com/v1/assets?assetIds=" .. assetId .. "&size=420x420&format=Png")
		logoUrlCache = HttpService:JSONDecode(raw).data[1].imageUrl
	end)
	return logoUrlCache
end

local function sendEnhancedWebhook()
	if webhookURL == "" or not webhookURL:find("discord") then return end
	local diff = os.difftime(os.time(), startTime)
	local h = math.floor(diff / 3600)
	local m = math.floor((diff % 3600) / 60)
	local s = diff % 60
	local perHour = (diff > 0) and math.floor((totalCoins / (diff / 3600))) or 0
	local logoUrl = getLogoUrl()
	local tr = currentLang == "TR"
	local shownName = savedToggleStates.HideName and "********" or targetUserName

	local embed = {
		["title"] = "HEXY  •  MM2",
		["description"] = tr and "> Çanta doldu, farm devam ediyor." or "> Bag full, still farming.",
		["color"] = 16719500,
		["fields"] = {
			{["name"] = tr and "👤 Oyuncu" or "👤 Player", ["value"] = "`" .. shownName .. "`", ["inline"] = true},
			{["name"] = "🪙 Coin", ["value"] = "`" .. totalCoins .. "`", ["inline"] = true},
			{["name"] = "\u{200B}", ["value"] = "\u{200B}", ["inline"] = true},
			{["name"] = tr and "⏳ Süre" or "⏳ Time", ["value"] = "`" .. string.format("%02d:%02d:%02d", h, m, s) .. "`", ["inline"] = true},
			{["name"] = tr and "📈 Saatlik" or "📈 Per Hour", ["value"] = "`" .. perHour .. "`", ["inline"] = true},
			{["name"] = "\u{200B}", ["value"] = "\u{200B}", ["inline"] = true}
		},
		["footer"] = {["text"] = "HEXY Script | MM2", ["icon_url"] = logoUrl},
		["timestamp"] = os.date("!%Y-%m-%dT%H:%M:%SZ")
	}
	if logoUrl then embed["thumbnail"] = {["url"] = logoUrl} end

	local data = {
		["username"] = "HEXY",
		["avatar_url"] = logoUrl,
		["embeds"] = {embed}
	}
	
	local request = (syn and syn.request) or (http and http.request) or http_request or request
	pcall(function()
		if request then
			request({
				Url = webhookURL,
				Method = "POST",
				Headers = {["Content-Type"] = "application/json"},
				Body = HttpService:JSONEncode(data)
			})
		end
	end)
	lastWebhook = os.time()
end

local RoundStart = ReplicatedStorage.Remotes.Gameplay.RoundStart
local RoundEnd = ReplicatedStorage.Remotes.Gameplay.RoundEndFade
local CoinCollected = ReplicatedStorage.Remotes.Gameplay.CoinCollected

local function beginRound()
	if getgenv()[sessionKey] ~= mySession or roundActive then return end
	local baseline = lastLobbyPosition
	local rootNow = getHRP()
	if not baseline and rootNow then baseline = rootNow.Position end

	safeMoveToken += 1
	local thisRoundToken = safeMoveToken
	roundActive = true
	isDead = false
	bag_full = false
	farming = false
	collectedCoins = {}

	task.spawn(function()
		local deadline = os.clock() + 12
		local spawnCFrame = nil
		while os.clock() < deadline do
			if getgenv()[sessionKey] ~= mySession or thisRoundToken ~= safeMoveToken or not roundActive or isDead then return end
			local root = getHRP()
			if root and root.Parent and baseline and (root.Position - baseline).Magnitude >= 12 then
				task.wait(0.25)
				root = getHRP()
				if root and root.Parent and (root.Position - baseline).Magnitude >= 12 then
					spawnCFrame = root.CFrame
					break
				end
			end
			task.wait(0.1)
		end

		if getgenv()[sessionKey] ~= mySession or thisRoundToken ~= safeMoveToken or not roundActive or isDead then return end
		if not spawnCFrame then
			warn("HEXY: Round spawn was not verified; skipped round setup.")
			farming = false
			return
		end

		start_position = spawnCFrame
		local root = getHRP()
		restoreCharacterCollisions()
		if root then
			root.Anchored = false
			root.CFrame = spawnCFrame
		end
		if autoFarmEnabled then
			farming = true
			prepareFarmCharacter()
		else
			farming = false
		end
	end)
end

RoundStart.OnClientEvent:Connect(beginRound)

RoundEnd.OnClientEvent:Connect(function()
	if getgenv()[sessionKey] ~= mySession then return end
	safeMoveToken += 1
	roundActive = false
	farming = false
    if activeFarmTween then pcall(function() activeFarmTween:Cancel() end) activeFarmTween = nil end
	local hrp = getHRP()
	if hrp then hrp.Anchored = false end
	start_position = nil
	restoreCharacterCollisions()
end)

LocalPlayer.CharacterAdded:Connect(function(newChar)
	if getgenv()[sessionKey] ~= mySession then return end
	isDead = false
	farming = false
	bag_full = false
	local hum = newChar:WaitForChild("Humanoid", 5)
	if hum then
		hum.Died:Connect(function()
			safeMoveToken += 1
			isDead = true
			farming = false
			bag_full = false
			local deadHRP = getHRP()
			if deadHRP then deadHRP.Anchored = false end
			restoreCharacterCollisions()
		end)
	end
	if roundActive and start_position then
		task.delay(0.4, function()
			if getgenv()[sessionKey] ~= mySession or not roundActive or isDead then return end
			local root = getHRP()
			if not root then return end
			start_position = root.CFrame
			if autoFarmEnabled then
				root.Anchored = false
				restoreCharacterCollisions()
				farming = true
				prepareFarmCharacter()
			else
				farming = false
				root.Anchored = false
				restoreCharacterCollisions()
			end
		end)
	end
end)

local function hookCurrentCharacterDeath()
	local char = LocalPlayer.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.Died:Connect(function()
			safeMoveToken += 1
			isDead = true
			farming = false
			bag_full = false
			local deadHRP = getHRP()
			if deadHRP then deadHRP.Anchored = false end
			restoreCharacterCollisions()
		end)
	end
end
hookCurrentCharacterDeath()

CoinCollected.OnClientEvent:Connect(function(_, current, max)
	if getgenv()[sessionKey] ~= mySession then return end
	totalCoins = totalCoins + 1
	
	if current >= max then
		bag_full = true
		farming = false
		sendEnhancedWebhook()
	end

	if current == max and not resetting and autoResetEnabled then
		resetting = true
		bag_full = true
		farming = false
		local hrp = getHRP()
		if start_position and hrp then
			local tween = TweenService:Create(hrp, TweenInfo.new(1.5, Enum.EasingStyle.Linear), {CFrame = start_position})
			tween:Play()
			tween.Completed:Wait()
		end
		task.wait(0.2)
		if LocalPlayer.Character and LocalPlayer.Character:FindFirstChildOfClass("Humanoid") then
			LocalPlayer.Character.Humanoid.Health = 0
		end
		task.wait(1)
		resetting = false
		bag_full = false
	end
end)

local function tweenTo(hrp, targetPos)
	if getgenv()[sessionKey] ~= mySession or not autoFarmEnabled or not farming or not hrp or not hrp.Parent or bag_full or not roundActive or not start_position then return false end
	
	hrp.AssemblyLinearVelocity = Vector3.zero
	hrp.AssemblyAngularVelocity = Vector3.zero
	hrp.Velocity = Vector3.zero
	hrp.RotVelocity = Vector3.zero
	
	local distance = (hrp.Position - targetPos).Magnitude
	local duration = distance / farmSpeed
	if duration < 0.03 then duration = 0.03 end
	
	local tween = TweenService:Create(hrp, TweenInfo.new(duration, Enum.EasingStyle.Linear), {CFrame = CFrame.new(targetPos) * CFrame.Angles(math.rad(90), 0, 0)})
    activeFarmTween = tween
	tween:Play()
	
	while tween.PlaybackState == Enum.PlaybackState.Playing do
		if getgenv()[sessionKey] ~= mySession or not autoFarmEnabled or not farming or not roundActive or not hrp or not hrp.Parent or bag_full then
			tween:Cancel()
            if activeFarmTween == tween then activeFarmTween = nil end
			return false
		end
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		task.wait()
	end
    if activeFarmTween == tween then activeFarmTween = nil end
	return true
end

-- ============================================================
-- FARM DÖNGÜSÜ
-- ============================================================
task.spawn(function()
	while true do
		task.wait(0.03)
		if getgenv()[sessionKey] ~= mySession then break end
		if autoFarmEnabled and farming and not bag_full and not isDead and roundActive and start_position then
			local hrp = getHRP()
			if hrp and hrp.Parent then
				local coin, dist = get_nearest_coin()
				if coin then
					local coinTarget = coin.Position - Vector3.new(0, 3.0, 0)
					if tweenTo(hrp, coinTarget) then
						if firetouchinterest then
							pcall(function() firetouchinterest(hrp, coin, 0) end)
							task.wait(0.05)
							pcall(function() firetouchinterest(hrp, coin, 1) end)
						end
						if coin.Parent and roundActive then
							collectedCoins[coin] = tick()
						end
					end
				else
					task.wait(0.2)
				end
			end
		end
	end
end)

-- ============================================================
-- DELTA SIMGESININ ALTINDA MENU AC/KAPA BUTONU
-- ============================================================
local ToggleGui = Instance.new("ScreenGui")
ToggleGui.Name = "HexyToggleGui"
ToggleGui.ResetOnSpawn = false
ToggleGui.IgnoreGuiInset = true
ToggleGui.ZIndexBehavior = Enum.ZIndexBehavior.Global
ToggleGui.DisplayOrder = 10000
ToggleGui.Parent = CoreGui

local buttonSize = 50
local ToggleButton = Instance.new("TextButton")
ToggleButton.Name = "MenuToggleButton"
ToggleButton.Parent = ToggleGui
ToggleButton.Size = UDim2.new(0, buttonSize, 0, buttonSize)
ToggleButton.Position = UDim2.new(0, 12, 0, 76)
ToggleButton.BackgroundColor3 = Color3.fromRGB(36, 10, 24)
ToggleButton.BackgroundTransparency = 0.12
ToggleButton.Text = ""
ToggleButton.AutoButtonColor = false
ToggleButton.Active = true
ToggleButton.Selectable = true
ToggleButton.ZIndex = 100

Instance.new("UICorner", ToggleButton).CornerRadius = UDim.new(1, 0)

local BtnStroke = Instance.new("UIStroke", ToggleButton)
BtnStroke.Color = Color3.fromRGB(150, 25, 90)
BtnStroke.Thickness = 1.5
BtnStroke.Transparency = 0.4

local ToggleIcon = Instance.new("ImageLabel", ToggleButton)
ToggleIcon.BackgroundTransparency = 1
ToggleIcon.Size = UDim2.new(0, buttonSize - 12, 0, buttonSize - 12)
ToggleIcon.Position = UDim2.new(0.5, -(buttonSize - 12)/2, 0.5, -(buttonSize - 12)/2)
ToggleIcon.Image = TOGGLE_ID
Instance.new("UICorner", ToggleIcon).CornerRadius = UDim.new(1, 0)
if TOGGLE_ID == "" then
	ToggleButton.Text = "H"
	ToggleButton.Font = Enum.Font.Antique
	ToggleButton.TextSize = 34
	ToggleButton.TextColor3 = Color3.fromRGB(255, 90, 180)
end
ToggleIcon.Active = false
ToggleIcon.ZIndex = ToggleButton.ZIndex + 1
ToggleButton.MouseEnter:Connect(function()
    if hoverAnimationsEnabled then
        TweenService:Create(ToggleButton, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
            BackgroundColor3 = Color3.fromRGB(70, 12, 45)
        }):Play()
    end
end)
ToggleButton.MouseLeave:Connect(function()
    if hoverAnimationsEnabled then
        TweenService:Create(ToggleButton, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
            BackgroundColor3 = Color3.fromRGB(36, 10, 24)
        }):Play()
    end
end)

isVisible = false
MainFrame.Visible = false

task.delay(INTRO_TIME, function()
    if ToggleGui.Parent then
        setMenuVisible(true)
    end
end)

task.spawn(function()
    while ToggleGui.Parent do
        task.wait(0.1)
        if getgenv()[sessionKey] ~= mySession then break end
        if isVisible then
            local t1 = TweenService:Create(BtnStroke, TweenInfo.new(0.4), {
                Color = Color3.fromRGB(255, 90, 180), Transparency = 0
            })
            t1:Play()
            t1.Completed:Wait()
            if getgenv()[sessionKey] ~= mySession or not isVisible then break end
            local t2 = TweenService:Create(BtnStroke, TweenInfo.new(0.4), {
                Color = Color3.fromRGB(150, 25, 90), Transparency = 0.4
            })
            t2:Play()
            t2.Completed:Wait()
        else
            task.wait(0.2)
        end
    end
end)

local function toggleMenu()
    setMenuVisible(not isVisible)
    if menuAnimationsEnabled then
        local pulse = TweenService:Create(ToggleButton, TweenInfo.new(0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
            Size = UDim2.new(0, buttonSize + 5, 0, buttonSize + 5)
        })
        pulse:Play()
        pulse.Completed:Connect(function()
            if ToggleButton.Parent then
                TweenService:Create(ToggleButton, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                    Size = UDim2.new(0, buttonSize, 0, buttonSize)
                }):Play()
            end
        end)
    end
end

ToggleButton.Activated:Connect(toggleMenu)
