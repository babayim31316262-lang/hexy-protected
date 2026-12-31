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
		miscTab = "Diğer",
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
		miscTab = "Other",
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

-- // Fling Değişkenleri
local flingLoopActive = false
local flingToken = 0
local flingButtonRef = nil
local flingStrokeRef = nil

-- // Oyuncu takip sistemi
local followTarget = nil
local followDistance = 2.5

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
local antiFlingEnabled = savedToggleStates.AntiFling == true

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

local function restoreHumanoidMovement(hum)
	if not hum or hum.Health <= 0 then return end
	hum.PlatformStand = false
	hum.Sit = false
	hum.AutoRotate = true
	hum.WalkSpeed = 16
	if hum.UseJumpPower then
		hum.JumpPower = 50
	else
		hum.JumpHeight = 7.2
	end
	pcall(function()
		hum:SetStateEnabled(Enum.HumanoidStateType.Running, true)
		hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
		hum:SetStateEnabled(Enum.HumanoidStateType.GettingUp, true)
		hum:SetStateEnabled(Enum.HumanoidStateType.Freefall, true)
		local state = hum:GetState()
		if state == Enum.HumanoidStateType.PlatformStanding
			or state == Enum.HumanoidStateType.Physics
			or state == Enum.HumanoidStateType.Ragdoll
			or state == Enum.HumanoidStateType.FallingDown then
			hum:ChangeState(Enum.HumanoidStateType.GettingUp)
		else
			hum:ChangeState(Enum.HumanoidStateType.Running)
		end
	end)
end

local originalCollision = {}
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

local undergroundConnection
undergroundConnection = RunService.Heartbeat:Connect(function()
	if getgenv()[sessionKey] ~= mySession then
		undergroundConnection:Disconnect()
		return
	end
	if flingLoopActive then followTarget = nil; return end
	local char = LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if followTarget then
		if followTarget.Parent ~= Players or not followTarget.Character or not followTarget.Character:FindFirstChild("HumanoidRootPart") then
			followTarget = nil
		elseif autoFarmEnabled or farming or resetting then
			followTarget = nil
		else
			local targetRoot = followTarget.Character:FindFirstChild("HumanoidRootPart")
			if hrp and hum and hum.Health > 0 and targetRoot then
				hrp.Anchored = false
				hum.PlatformStand = false
				hum.Sit = false
				hum.AutoRotate = true
				hum.WalkSpeed = 16
				hum.JumpPower = 50
				restoreCharacterCollisions()
				-- Roblox karakterinin arkasında, aynı yöne bakacak şekilde yakın takip.
				hrp.CFrame = targetRoot.CFrame * CFrame.new(0, 0, followDistance)
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.AssemblyAngularVelocity = Vector3.zero
			end
			return
		end
	end
	-- AutoFarm kapaliyken farming/resetting bayraklari takili kalsa bile
	-- karakterin hareketini geri yukle ve yer alti sabitlemesine girme.
	if not autoFarmEnabled then
		-- AutoFarm kapaliyken her Heartbeat'te hizi sifirlamak yurume/ziplama
		-- girdisini oldurur. Yalnizca takili Anchor/collision durumunu temizle.
		if hrp and hrp.Anchored then
			hrp.Anchored = false
		end
		if next(originalCollision) ~= nil then
			restoreCharacterCollisions()
		end
		return
	end
	if farming or resetting then
		if hrp then hrp.Anchored = false end
		if char then disableCharacterCollisions(char) end
		return
	end

	if not char or not hrp or not hum or hum.Health <= 0 then return end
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
	if not hit then return end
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
	restoreHumanoidMovement(getHumanoid())
end

local function prepareFarmCharacter()
	local hum = getHumanoid()
	if not hum then return end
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
		-- Keep self-protection active even while the Fling control is running.
		if not antiFlingEnabled then return end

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

local function stopAutoAntiFling()
	if antiFlingConnection then
		antiFlingConnection:Disconnect()
		antiFlingConnection = nil
	end
end

if antiFlingEnabled then startAutoAntiFling() end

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

task.delay(INTRO_TIME, function()
	MainFrame.Visible = true
	TweenService:Create(MainFrame, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.new(0, 660, 0, 374)
	}):Play()
end)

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
    isVisible = false
    MainFrame.Visible = false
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
local function createTabBtn(name, text, yPos)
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
	btn.Name = name .. "Tab"
	Instance.new("UICorner", btn).CornerRadius = UDim.new(0, 8)
	return btn
end

local MainTabBtn = createTabBtn("Farm", L("mainTab"), 10)
local MiscTabBtn = createTabBtn("Misc", L("miscTab"), 52)
local PlayersTabBtn = createTabBtn("Players", currentLang == "TR" and "Oyuncular" or "Players", 94)
local AnimationsTabBtn = createTabBtn("Animations", currentLang == "TR" and "Animasyonlar" or "Animations", 136)
local FlingTabBtn = createTabBtn("Fling", "Fling", 178)

tabButtons = {MainTabBtn, MiscTabBtn, PlayersTabBtn, AnimationsTabBtn, FlingTabBtn}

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

local FlingContent = Instance.new("ScrollingFrame", ContentFrame)
FlingContent.Name = "FlingContent"
FlingContent.Size = UDim2.new(1, -10, 1, -5)
FlingContent.Position = UDim2.new(0, 5, 0, 5)
FlingContent.BackgroundTransparency = 1
FlingContent.BorderSizePixel = 0
FlingContent.ScrollBarThickness = 3
FlingContent.CanvasSize = UDim2.new(0, 0, 0, 900)
FlingContent.Visible = false

local contentsList = {MainContent, MiscContent, PlayersContent, AnimationsContent, FlingContent}
for _, scroll in ipairs(contentsList) do
	local list = Instance.new("UIListLayout", scroll)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 8)
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	
	list:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
		scroll.CanvasSize = UDim2.new(0, 0, 0, list.AbsoluteContentSize.Y + 10)
	end)
end

local function switchTab(tabName)
	local contents = {Farm = MainContent, Misc = MiscContent, Players = PlayersContent, Animations = AnimationsContent, Fling = FlingContent}
	for _, btn in ipairs(tabButtons) do
		if btn.Name == tabName .. "Tab" then
			btn.BackgroundColor3 = Color3.fromRGB(120, 12, 70)
			btn.TextColor3 = Color3.fromRGB(255, 255, 255)
		else
			btn.BackgroundColor3 = theme.bgLighter
			btn.TextColor3 = theme.textDim
		end
	end
	for name, frame in pairs(contents) do
		frame.Visible = (name == tabName)
	end
end

MainTabBtn.MouseButton1Click:Connect(function() switchTab("Farm") end)
MiscTabBtn.MouseButton1Click:Connect(function() switchTab("Misc") end)
PlayersTabBtn.MouseButton1Click:Connect(function() switchTab("Players") end)
AnimationsTabBtn.MouseButton1Click:Connect(function() switchTab("Animations") end)
FlingTabBtn.MouseButton1Click:Connect(function() switchTab("Fling") end)

local PlayersHeader = Instance.new("TextLabel", PlayersContent)
PlayersHeader.Name = "PlayersHeader"
PlayersHeader.Size = UDim2.new(1, -8, 0, 28)
PlayersHeader.BackgroundTransparency = 1
PlayersHeader.Text = currentLang == "TR" and "SUNUCUDAKİ OYUNCULAR" or "PLAYERS IN SERVER"
PlayersHeader.TextColor3 = theme.accent
PlayersHeader.TextSize = 13
PlayersHeader.Font = Enum.Font.GothamBold
PlayersHeader.TextXAlignment = Enum.TextXAlignment.Left

local PlayersCount = Instance.new("TextLabel", PlayersContent)
PlayersCount.Name = "PlayersCount"
PlayersCount.Size = UDim2.new(1, -8, 0, 20)
PlayersCount.BackgroundTransparency = 1
PlayersCount.Text = "0/" .. tostring(Players.MaxPlayers)
PlayersCount.TextColor3 = theme.textDim
PlayersCount.TextSize = 11
PlayersCount.Font = Enum.Font.Gotham
PlayersCount.TextXAlignment = Enum.TextXAlignment.Left

local playerRows = {}

local selectedPlayers = {}
local selectedLookup = {}
local selectedSummary = Instance.new("TextLabel", PlayersContent)
selectedSummary.Name = "SelectedPlayersSummary"
selectedSummary.Size = UDim2.new(1, -8, 0, 34)
selectedSummary.BackgroundTransparency = 1
selectedSummary.Text = currentLang == "TR" and "Seçilen: 0/4" or "Selected: 0/4"
selectedSummary.TextColor3 = theme.textDim
selectedSummary.TextSize = 11
selectedSummary.Font = Enum.Font.Gotham
selectedSummary.TextXAlignment = Enum.TextXAlignment.Left
selectedSummary.LayoutOrder = 1

local function updateSelectedSummary()
    local names = {}
    for i, player in ipairs(selectedPlayers) do
        if player and player.Parent == Players then
            table.insert(names, tostring(i) .. ". " .. player.Name)
        end
    end
    local prefix = currentLang == "TR" and "Seçilen: " or "Selected: "
    selectedSummary.Text = prefix .. tostring(#selectedPlayers) .. "/4" .. (#names > 0 and "  |  " .. table.concat(names, ", ") or "")
end

local followStatus = Instance.new("TextLabel", PlayersContent)
followStatus.Name = "FollowStatus"
followStatus.Size = UDim2.new(1, -8, 0, 20)
followStatus.BackgroundTransparency = 1
followStatus.Text = currentLang == "TR" and "Takip: Kapalı" or "Follow: Off"
followStatus.TextColor3 = theme.textDim
followStatus.TextSize = 11
followStatus.Font = Enum.Font.Gotham
followStatus.TextXAlignment = Enum.TextXAlignment.Left
followStatus.LayoutOrder = 2

local followButton = Instance.new("TextButton", PlayersContent)
followButton.Name = "FollowSelectedPlayer"
followButton.Size = UDim2.new(1, -8, 0, 32)
followButton.BackgroundColor3 = theme.accent
followButton.BorderSizePixel = 0
followButton.Text = currentLang == "TR" and "SEÇİLEN OYUNCUYU TAKİP ET" or "FOLLOW SELECTED PLAYER"
followButton.TextColor3 = Color3.new(1, 1, 1)
followButton.TextSize = 11
followButton.Font = Enum.Font.GothamBold
followButton.LayoutOrder = 3
Instance.new("UICorner", followButton).CornerRadius = UDim.new(0, 7)

local stopFollowButton = Instance.new("TextButton", PlayersContent)
stopFollowButton.Name = "StopPlayerFollow"
stopFollowButton.Size = UDim2.new(1, -8, 0, 30)
stopFollowButton.BackgroundColor3 = theme.bgLighter
stopFollowButton.BorderSizePixel = 0
stopFollowButton.Text = currentLang == "TR" and "TAKİBİ DURDUR" or "STOP FOLLOWING"
stopFollowButton.TextColor3 = theme.text
stopFollowButton.TextSize = 10
stopFollowButton.Font = Enum.Font.GothamBold
stopFollowButton.LayoutOrder = 4
Instance.new("UICorner", stopFollowButton).CornerRadius = UDim.new(0, 7)

followButton.MouseButton1Click:Connect(function()
    if autoFarmEnabled or farming or resetting or flingLoopActive then
        followStatus.Text = currentLang == "TR" and "Önce Farm/Fling'i durdur" or "Stop Farm/Fling first"
        return
    end
    local chosen = selectedPlayers[1]
    if not chosen or chosen.Parent ~= Players then
        followStatus.Text = currentLang == "TR" and "Önce oyuncu seç" or "Select a player first"
        return
    end
    if chosen == LocalPlayer then
        followStatus.Text = currentLang == "TR" and "Kendini takip edemezsin" or "You cannot follow yourself"
        return
    end
    followTarget = chosen
    followStatus.Text = (currentLang == "TR" and "Takip ediliyor: " or "Following: ") .. chosen.Name
end)

stopFollowButton.MouseButton1Click:Connect(function()
    followTarget = nil
    followStatus.Text = currentLang == "TR" and "Takip: Kapalı" or "Follow: Off"
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    restoreHumanoidMovement(humanoid)
end)

local function setPlayerSelected(player, shouldSelect, button)
    if shouldSelect and not selectedLookup[player] then
        if #selectedPlayers >= 4 then
            if button then
                button.Text = "MAX"
                task.delay(0.8, function()
                    if button and button.Parent and not selectedLookup[player] then
                        button.Text = currentLang == "TR" and "SEÇ" or "ADD"
                    end
                end)
            end
            return
        end
        table.insert(selectedPlayers, player)
        selectedLookup[player] = true
    elseif not shouldSelect and selectedLookup[player] then
        selectedLookup[player] = nil
        for i, selected in ipairs(selectedPlayers) do
            if selected == player then table.remove(selectedPlayers, i) break end
        end
        if followTarget == player then
            followTarget = nil
            if followStatus and followStatus.Parent then
                followStatus.Text = currentLang == "TR" and "Takip: Kapalı" or "Follow: Off"
            end
        end
    end
    if button and button.Parent then
        button.Text = selectedLookup[player] and (currentLang == "TR" and "SEÇİLDİ" or "ADDED") or (currentLang == "TR" and "SEÇ" or "ADD")
        button.BackgroundColor3 = selectedLookup[player] and theme.accent or theme.bg
    end
    updateSelectedSummary()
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
    if selectedLookup[player] then setPlayerSelected(player, false, nil) end
	local row = playerRows[player]
	if row then
		if row.connections then
			for _, connection in ipairs(row.connections) do pcall(function() connection:Disconnect() end) end
		end
		if row.frame then row.frame:Destroy() end
		playerRows[player] = nil
	end
end

local function addPlayerRow(player)
	if playerRows[player] then return end
	local frame = Instance.new("Frame", PlayersContent)
	frame.Name = "Player_" .. tostring(player.UserId)
	frame.Size = UDim2.new(1, -8, 0, 58)
	frame.BackgroundColor3 = theme.bgLighter
	frame.BackgroundTransparency = 0.08
	frame.BorderSizePixel = 0
	frame.LayoutOrder = player.UserId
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
    selectButton.Size = UDim2.new(0, 56, 0, 25)
    selectButton.Position = UDim2.new(1, -64, 0.5, -12)
    selectButton.BackgroundColor3 = theme.bg
    selectButton.BorderSizePixel = 0
    selectButton.Text = currentLang == "TR" and "SEÇ" or "ADD"
    selectButton.TextColor3 = theme.text
    selectButton.TextSize = 9
    selectButton.Font = Enum.Font.GothamBold
    selectButton.AutoButtonColor = true
    Instance.new("UICorner", selectButton).CornerRadius = UDim.new(0, 6)
    selectButton.MouseButton1Click:Connect(function()
        setPlayerSelected(player, not selectedLookup[player], selectButton)
    end)

	local entry = {frame = frame, role = roleLabel, selectButton = selectButton, connections = {}}
	playerRows[player] = entry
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
    if selectedLookup[player] then
        selectButton.Text = currentLang == "TR" and "SEÇİLDİ" or "ADDED"
        selectButton.BackgroundColor3 = theme.accent
    end
	refreshRole()
end

-- ============================================================
-- LEGACY FLING CLEANUP HOOKS
-- ============================================================

local function updateFlingButtonVisual() end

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

-- Old sequential Touch Fling target loop removed.

-- Legacy Touch Fling button removed; the replacement lives in the Fling tab.

local function refreshPlayersList()
	local current = Players:GetPlayers()
	PlayersCount.Text = tostring(#current) .. "/" .. tostring(Players.MaxPlayers)
	for _, player in ipairs(current) do addPlayerRow(player) end
	for player in pairs(playerRows) do
		if player.Parent ~= Players then removePlayerRow(player) end
	end
end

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
    for player, entry in pairs(playerRows) do
        if entry.selectButton and entry.selectButton.Parent then
            entry.selectButton.BackgroundColor3 = selectedLookup[player] and theme.accent or theme.bg
            entry.selectButton.TextColor3 = theme.text
        end
    end
	updateFlingButtonVisual()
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
		if flingLoopActive then stopSequentialFling() end
		if not roundActive or not start_position then
			farming = false
			saveSettings()
			return
		end
		farming = roundActive and not isDead and not bag_full
		if farming then prepareFarmCharacter() end
	else
		farming = false
		if activeFarmTween then
			pcall(function() activeFarmTween:Cancel() end)
			activeFarmTween = nil
		end
		local char = LocalPlayer.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")

		if root then
			root.Anchored = false
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			-- Farm sirasinda yer altina inildiyse, kaydedilen round baslangicina don.
			if roundActive and start_position then
				root.CFrame = start_position
			end
		end

		restoreCharacterCollisions()
		restoreHumanoidMovement(hum)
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

-- ============================================================
-- DİĞER SAYFA ELEMANLARI
-- ============================================================
createToggle(MiscContent, "AutoSave", L("autoSave"), function(state)
	autoSaveEnabled = state
	savedToggleStates.AutoSave = state
	saveSettings(true)
end)

createToggle(MiscContent, "AntiFling", currentLang == "TR" and "Anti-Fling | Kendini Savurulmadan Koru" or "Anti-Fling | Protect Yourself", function(state)
	antiFlingEnabled = state
	if state then
		startAutoAntiFling()
	else
		stopAutoAntiFling()
	end
	saveSettings()
end)

local AntiFlingInfo = Instance.new("TextLabel", MiscContent)
AntiFlingInfo.Size = UDim2.new(1, -12, 0, 34)
AntiFlingInfo.BackgroundTransparency = 1
AntiFlingInfo.Font = Enum.Font.Gotham
AntiFlingInfo.TextSize = 10
AntiFlingInfo.TextWrapped = true
AntiFlingInfo.TextXAlignment = Enum.TextXAlignment.Left
AntiFlingInfo.TextYAlignment = Enum.TextYAlignment.Center
AntiFlingInfo.TextColor3 = theme.textDim
AntiFlingInfo.Text = currentLang == "TR" and "Aşırı hız ve dönme algılandığında kendi karakterinin fiziksel savrulmasını azaltır. Fling sırasında da açık kalır." or "Reduces extreme velocity and spin on your own character. Remains active while the Fling control is running."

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
-- TROLL ANİMASYONLARI
-- Yalnızca isim filtresine uyan animasyon paketleri yüklenir.
-- Farm / Fling akışına müdahale etmemek için bu sistem ayrı tutulur.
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
	if autoFarmEnabled or farming or resetting or flingLoopActive then return end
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
	if autoFarmEnabled or farming or resetting or flingLoopActive then
		AnimationsStatus.Text = currentLang == "TR"
			and "Önce AutoFarm ve Fling'i kapat."
			or "Turn off AutoFarm and Fling first."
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

-- Farm, Fling veya respawn başladığında animasyon paketini geri al.
task.spawn(function()
	while ScreenGui.Parent do
		if activeTrollAnimationName and (autoFarmEnabled or farming or resetting or flingLoopActive) then
			restoreTrollAnimationSet()
			AnimationsStatus.Text = currentLang == "TR"
				and "Farm/Fling için animasyon geri alındı."
				or "Animation pack restored for Farm/Fling."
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
		if autoFarmEnabled and not flingLoopActive then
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
			if flingLoopActive then stopSequentialFling() end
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
			if autoFarmEnabled and not flingLoopActive then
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
			if flingLoopActive then stopSequentialFling() end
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
	if getgenv()[sessionKey] ~= mySession or not hrp or not hrp.Parent or bag_full or not roundActive or not start_position or flingLoopActive then return false end
	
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
		if getgenv()[sessionKey] ~= mySession or not autoFarmEnabled or not farming or not roundActive or not hrp or not hrp.Parent or bag_full or flingLoopActive then
			tween:Cancel()
			if activeFarmTween == tween then activeFarmTween = nil end
			return false
		end
		hrp.AssemblyLinearVelocity = Vector3.zero
		hrp.AssemblyAngularVelocity = Vector3.zero
		task.wait()
	end
	if activeFarmTween == tween then activeFarmTween = nil end
	return autoFarmEnabled and farming
end

-- ============================================================
-- FARM DÖNGÜSÜ
-- ============================================================
task.spawn(function()
	while true do
		task.wait(0.03)
		if getgenv()[sessionKey] ~= mySession then break end
		if autoFarmEnabled and farming and not flingLoopActive and not bag_full and not isDead and roundActive and start_position then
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

isVisible = false
MainFrame.Visible = false

task.delay(INTRO_TIME, function()
    if ToggleGui.Parent then
        isVisible = true
        MainFrame.Visible = true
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
    isVisible = not isVisible
    MainFrame.Visible = isVisible
end

ToggleButton.Activated:Connect(toggleMenu)

-- ============================================================
-- REPLACEMENT FLING MODULE (integrated into HEXY / Fling tab)
-- ============================================================
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TextChatService = game:GetService("TextChatService")
local Lighting = game:GetService("Lighting")
local SoundService = game:GetService("SoundService")

local localPlayer = Players.LocalPlayer
local generalChannel = TextChatService:WaitForChild("TextChannels"):WaitForChild("RBXGeneral")

-- ==========================================
-- GLOBAL STATE
-- ==========================================
local scriptActive = true
local isFlinging = false
local isResetting = false

-- Fling Mode & Registered Vehicle Seat State
local flingMode = "Part Fling" -- New default: Part, Spin, Rock Smash, Sand Coffin, Infinite Fling
local registeredSeat = nil
local registeredCarRoot = nil
local awaitingSeatPick = false

-- Universal Attraction Slider (Controls pull/hold strength across modes; independent of Orbit Speed & Rock Spin)
local attraction = 28.0

-- Rock Smash Settings (Sliders)
local rockSize = 7.0
local rockSpin = 0.0 -- 0 = stationary rock once formed; > 0 = spins rock formation

-- Rock Smash Runtime State
local rockSmashActive = false
local rockSmashThrown = false
local rockSmashImploding = false
local rockSmashImplodeStart = 0
local rockSmashGatherElapsed = 0
local rockSmashTargetPos = nil
local rockSmashRoots = {}
local rockSmashSpinAngle = 0
local rockSmashConn = nil
local rockSmashClickConn = nil
local savedRightArmJoint = nil
local savedRightArmC0 = nil
local armThrowAnimUntil = 0

-- Infinite Fling Settings & Runtime State
local INFINITE_FLING_SOUND_ID = "rbxassetid://139276942590722"
local infiniteFlingMaxRadius = 60.0
local infiniteFlingActive = false
local infiniteFlingStartClock = 0
local infiniteFlingFormStartClock = 0
local infiniteFlingVoidLineSent = false
local infiniteFlingCenter = Vector3.zero
local infiniteFlingDomePart = nil
local infiniteFlingParts = {}
local infiniteFlingConn = nil

-- Universal Owned Part Teleporter Index
local ownedPartCycleIndex = 0

-- Sand Coffin Runtime State
local sandCoffinActive = false
local sandCoffinTargetPlayer = nil
local sandCoffinRoots = {}
local sandCoffinSpinAngle = 0
local sandCoffinConn = nil

-- Orbit, Sphere & Follow Mouse State
local orbitEnabled = false
local followType = "Orbit" -- "Orbit", "Follow Mouse", or "Sphere"
local sphereMeAnimation = false
local orbitSpeed = 3.5 -- Only controls angular orbit/shell movement (0 = no orbit rotation)
local orbitRadius = 16
local orbitTargetMode = "Me"
local blackHoleModel = nil
local blackHolePos = Vector3.new(0, 20, 0)
local blackHoleCC = nil
local activeFollowingRoots = {}

-- Noclip & Sphere Ascension Animation State
local orbitNoclipConn
local originalOrbitCollisions = {}
local savedTPoseJoints = {}
local sphereAnimElapsed = 0
local sphereAnimStartY = nil

-- Active Connections
local chatConn
local activeFollowConn
local activeNoclipConn
local activeBav
local orbitConn
local seatPickClickConn
local seatPickTouchConn
local screenGui

-- Shared UI Sync Hooks
local uiSyncCallbacks = {
	setStatus = nil,
	updateOrbitToggle = nil,
	updateDropdownLabel = nil,
	updateFollowTypeLabel = nil,
	updateSeatButtonText = nil,
	refreshSphereAnimVisibility = nil,
	updateInfiniteFlingPartCount = nil,
}

-- ==========================================
-- COMMAND REGISTRY
-- ==========================================
local CommandList = {
	{ cmd = "!fling <plr>", desc = "Flings target using Spin, Part Fling, or Sand Coffin." },
	{ cmd = "!reset", desc = "Refreshes your character in place." },
	{ cmd = "!orbit <bool|plr|mouse|sphere>", desc = "Toggles orbit. 'true' spawns Black Hole; 'mouse' tracks cursor; 'sphere' makes hollow sphere." },
	{ cmd = "!followmouse [bool]", desc = "Switches parts to Follow Mouse mode so they go straight to your cursor." },
	{ cmd = "!stoporbit", desc = "Cancels all orbiting/following, restores collisions/pose, and removes Black Hole." },
}

-- ==========================================
-- UTILITIES
-- ==========================================
local function escapeRichText(str)
	return str:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")
end

local function systemMsg(text)
	if generalChannel then
		generalChannel:DisplaySystemMessage(text)
	end
end

local function sendPlayerChatLine(text)
	local sent = false
	if generalChannel and generalChannel.SendAsync then
		pcall(function()
			generalChannel:SendAsync(text)
			sent = true
		end)
	end
	if not sent then
		systemMsg(localPlayer.DisplayName .. ": " .. text)
	end
end

local function pushStatus(msg, color, callback)
	if callback then
		callback(msg, color)
	end
	if uiSyncCallbacks.setStatus then
		uiSyncCallbacks.setStatus(msg, color)
	end
end

local function clampDelta(dt)
	return math.clamp(dt, 1 / 240, 1 / 30)
end

local function getAttractionGain(multiplier)
	local mult = multiplier or 1.0
	return math.max(0.5, attraction * mult)
end

local function getGravityCounterFactor()
	return math.clamp(attraction / 14, 0.05, 3.5)
end

local function applyAttractionVelocity(asmRoot, desiredPos, safeDt, angVel, gainMult)
	local delta = desiredPos - asmRoot.Position
	local gain = getAttractionGain(gainMult)
	local gravFactor = getGravityCounterFactor()
	local gravityComp = Vector3.new(0, workspace.Gravity * safeDt * gravFactor, 0)

	local minPull = math.min(delta.Magnitude, 0.35) * (gain * 0.85)
	local pullVel = (delta.Magnitude > 0.001) and (delta.Unit * math.max(delta.Magnitude * gain, minPull)) or Vector3.zero

	asmRoot.AssemblyLinearVelocity = pullVel + gravityComp
	asmRoot.AssemblyAngularVelocity = angVel or Vector3.zero
end

local function zeroAssemblyVelocities(rootPart)
	if not rootPart then return end
	local assemblyRoot = rootPart.AssemblyRootPart or rootPart
	for _, part in ipairs(assemblyRoot:GetConnectedParts(true)) do
		if part:IsA("BasePart") then
			part.AssemblyLinearVelocity = Vector3.zero
			part.AssemblyAngularVelocity = Vector3.zero
		end
	end
end

local function setAssemblyAnchored(rootPart, anchored)
	if not rootPart then return end
	local assemblyRoot = rootPart.AssemblyRootPart or rootPart
	for _, part in ipairs(assemblyRoot:GetConnectedParts(true)) do
		if part:IsA("BasePart") then
			part.Anchored = anchored
		end
	end
end

local function zeroCharacterVelocities(char)
	if not char then return end
	for _, part in ipairs(char:GetDescendants()) do
		if part:IsA("BasePart") then
			part.AssemblyLinearVelocity = Vector3.zero
			part.AssemblyAngularVelocity = Vector3.zero
		end
	end
end

local function findPlayer(partialName)
	if not partialName or partialName == "" then return nil end
	partialName = partialName:lower()

	for _, plr in ipairs(Players:GetPlayers()) do
		if plr ~= localPlayer then
			local uName = plr.Name:lower()
			local dName = plr.DisplayName:lower()
			if uName:sub(1, #partialName) == partialName or dName:sub(1, #partialName) == partialName then
				return plr
			end
		end
	end
	return nil
end

local function isLocalNetworkOwnedAssembly(asmRoot)
	if not asmRoot or not asmRoot:IsA("BasePart") or not asmRoot.Parent then
		return false
	end
	if asmRoot.Anchored or asmRoot:IsGrounded() then
		return false
	end
	return asmRoot.ReceiveAge == 0
end

local function isValidWorldPart(part)
	if not part:IsA("BasePart") or part.Anchored then
		return false
	end
	if blackHoleModel and part:IsDescendantOf(blackHoleModel) then
		return false
	end
	if infiniteFlingDomePart and part == infiniteFlingDomePart then
		return false
	end
	local model = part:FindFirstAncestorOfClass("Model")
	if model and Players:GetPlayerFromCharacter(model) then
		return false
	end
	return true
end

local function collectServerReplicatedUnanchoredRoots(originPos, maxDist, extraExclude)
	local roots = {}
	local seen = {}
	local maxDistSq = maxDist * maxDist

	for _, obj in ipairs(workspace:GetDescendants()) do
		if isValidWorldPart(obj) then
			local excluded = false
			if extraExclude then
				for _, ex in ipairs(extraExclude) do
					if ex and (obj == ex or obj:IsDescendantOf(ex)) then
						excluded = true
						break
					end
				end
			end
			if not excluded then
				local asmRoot = obj.AssemblyRootPart or obj
				if not seen[asmRoot] and isLocalNetworkOwnedAssembly(asmRoot) then
					local diff = asmRoot.Position - originPos
					if diff:Dot(diff) <= maxDistSq then
						seen[asmRoot] = true
						table.insert(roots, asmRoot)
					end
				end
			end
		end
	end
	return roots
end

local function getMouseWorldPoint(maxDistance, extraExcludeList)
	maxDistance = maxDistance or 220
	local cam = workspace.CurrentCamera
	if not cam then return nil end

	local mousePos = UserInputService:GetMouseLocation()
	local ray = cam:ViewportPointToRay(mousePos.X, mousePos.Y)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local excludeList = {}
	if localPlayer.Character then
		table.insert(excludeList, localPlayer.Character)
	end
	if blackHoleModel then
		table.insert(excludeList, blackHoleModel)
	end
	if infiniteFlingDomePart then
		table.insert(excludeList, infiniteFlingDomePart)
	end
	if extraExcludeList then
		for _, item in ipairs(extraExcludeList) do
			if item and item.Parent then
				table.insert(excludeList, item)
			end
		end
	end
	params.FilterDescendantsInstances = excludeList

	local result = workspace:Raycast(ray.Origin, ray.Direction * maxDistance, params)
	if result then
		return result.Position
	end

	return ray.Origin + ray.Direction * math.min(maxDistance, 85)
end

local function getHollowSpherePoint(index, totalCount, radius, spinAngle)
	if totalCount <= 1 then
		return Vector3.new(0, radius, 0)
	end

	local idx = index - 0.5
	local phi = math.acos(math.clamp(1 - (2 * idx / totalCount), -1, 1))
	local goldenAngle = math.pi * (3 - math.sqrt(5))
	local theta = goldenAngle * index + spinAngle

	local sinPhi = math.sin(phi)
	local x = math.cos(theta) * sinPhi * radius
	local y = math.cos(phi) * radius
	local z = math.sin(theta) * sinPhi * radius

	return Vector3.new(x, y, z)
end

-- ==========================================
-- UNIVERSAL TELEPORT TO OWNED PART
-- ==========================================
local function teleportToNextOwnedPart()
	local myChar = localPlayer.Character
	local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
	if not myRoot then
		pushStatus("Character missing.", Color3.fromRGB(240, 100, 100))
		return
	end

	local ownedRoots = collectServerReplicatedUnanchoredRoots(myRoot.Position, 5000)
	if #ownedRoots == 0 then
		pushStatus("No owned unanchored parts found!", Color3.fromRGB(240, 100, 100))
		return
	end

	ownedPartCycleIndex = (ownedPartCycleIndex % #ownedRoots) + 1
	local targetPart = ownedRoots[ownedPartCycleIndex]

	zeroCharacterVelocities(myChar)
	local standOffset = Vector3.new(0, (targetPart.Size.Y * 0.5) + 3.5, 0)
	myRoot.CFrame = CFrame.new(targetPart.Position + standOffset)
	zeroCharacterVelocities(myChar)

	pushStatus(
		string.format("TP Owned Part %d/%d (%s)", ownedPartCycleIndex, #ownedRoots, targetPart.Name),
		Color3.fromRGB(115, 225, 255)
	)
end

-- ==========================================
-- RIGHT ARM POSE (ROCK SMASH)
-- ==========================================
local function findRightArmJoint(char)
	if not char then return nil end
	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") and (desc.Name == "Right Shoulder" or desc.Name == "RightShoulder") then
			return desc
		end
	end
	return nil
end

local function setRightArmPointingUp(char, up)
	local joint = findRightArmJoint(char)
	if not joint then return end

	if not savedRightArmJoint then
		savedRightArmJoint = joint
		savedRightArmC0 = joint.C0
	end

	if up then
		joint.C0 = CFrame.new(savedRightArmC0.Position) * CFrame.Angles(0, 0, math.rad(175))
	else
		joint.C0 = CFrame.new(savedRightArmC0.Position) * CFrame.Angles(math.rad(-75), 0, math.rad(15))
	end
end

local function restoreRightArmJoint()
	if savedRightArmJoint and savedRightArmJoint.Parent and savedRightArmC0 then
		savedRightArmJoint.C0 = savedRightArmC0
	end
	savedRightArmJoint = nil
	savedRightArmC0 = nil
end

-- ==========================================
-- ROCK SMASH, SAND COFFIN & INFINITE FLING CLEANUP
-- ==========================================
local function stopRockSmash(silentStatus)
	rockSmashActive = false
	rockSmashThrown = false
	rockSmashImploding = false
	rockSmashImplodeStart = 0
	rockSmashGatherElapsed = 0
	rockSmashTargetPos = nil
	table.clear(rockSmashRoots)

	if rockSmashConn then
		rockSmashConn:Disconnect()
		rockSmashConn = nil
	end
	if rockSmashClickConn then
		rockSmashClickConn:Disconnect()
		rockSmashClickConn = nil
	end

	restoreRightArmJoint()
	if not silentStatus then
		pushStatus("Rock Smash cleared.", Color3.fromRGB(190, 190, 205))
	end
end

local function stopSandCoffin(silentStatus)
	sandCoffinActive = false
	sandCoffinTargetPlayer = nil
	table.clear(sandCoffinRoots)

	if sandCoffinConn then
		sandCoffinConn:Disconnect()
		sandCoffinConn = nil
	end

	if not silentStatus then
		pushStatus("Sand Coffin ended.", Color3.fromRGB(190, 190, 205))
	end
end

local function destroyInfiniteFlingDome()
	if infiniteFlingDomePart and infiniteFlingDomePart.Parent then
		infiniteFlingDomePart:Destroy()
	end
	infiniteFlingDomePart = nil
end

local function stopInfiniteFling(silentStatus)
	infiniteFlingActive = false
	infiniteFlingVoidLineSent = false
	table.clear(infiniteFlingParts)

	if infiniteFlingConn then
		infiniteFlingConn:Disconnect()
		infiniteFlingConn = nil
	end

	destroyInfiniteFlingDome()

	if uiSyncCallbacks.updateInfiniteFlingPartCount then
		uiSyncCallbacks.updateInfiniteFlingPartCount(0)
	end

	if not silentStatus then
		pushStatus("Infinite Fling ended.", Color3.fromRGB(190, 190, 205))
	end
end

-- ==========================================
-- INFINITE FLING ENGINE (DOME ONLY -> FREEZE ON BUILD -> FLING PLAYERS INSIDE)
-- ==========================================
local function spawnInfiniteFlingDome(centerPos)
	destroyInfiniteFlingDome()

	local dome = Instance.new("Part")
	dome.Name = "InfiniteFlingDome"
	dome.Shape = Enum.PartType.Ball
	dome.Size = Vector3.new(2, 2, 2)
	dome.Position = centerPos
	dome.Anchored = true
	dome.CanCollide = false
	dome.CanQuery = false
	dome.Material = Enum.Material.ForceField
	dome.Color = Color3.fromRGB(155, 85, 255)
	dome.Transparency = 0.55
	dome.Parent = workspace

	infiniteFlingDomePart = dome
end

local function playInfiniteFlingSound(id)
	pcall(function()
		local sfx = Instance.new("Sound")
		sfx.SoundId = id
		sfx.Volume = 2
		sfx.Parent = SoundService
		sfx:Play()
		sfx.Ended:Once(function()
			sfx:Destroy()
		end)
	end)
end

local function startInfiniteFling(statusCallback)
	if not scriptActive then return end

	stopRockSmash(true)
	stopSandCoffin(true)
	stopInfiniteFling(true)

	local myChar = localPlayer.Character
	local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
	if not myRoot then
		pushStatus("Character missing.", Color3.fromRGB(240, 100, 100), statusCallback)
		return
	end

	infiniteFlingActive = true
	infiniteFlingStartClock = os.clock()
	infiniteFlingFormStartClock = infiniteFlingStartClock + 1.0 -- Starts forming dome 1s after sound
	infiniteFlingVoidLineSent = false
	infiniteFlingCenter = myRoot.Position

	-- Immediately say "Domain Expansion" and play sound
	sendPlayerChatLine("Domain Expansion")
	playInfiniteFlingSound(INFINITE_FLING_SOUND_ID)

	-- Collect all reachable locally owned unanchored parts for a bigger dome build
	infiniteFlingParts = collectServerReplicatedUnanchoredRoots(infiniteFlingCenter, 1200)
	spawnInfiniteFlingDome(infiniteFlingCenter)

	if uiSyncCallbacks.updateInfiniteFlingPartCount then
		uiSyncCallbacks.updateInfiniteFlingPartCount(#infiniteFlingParts)
	end

	pushStatus("Sound played! Dome forms in 1s...", Color3.fromRGB(185, 125, 255), statusCallback)

	local buildDuration = 0.75
	local lastScan = os.clock()
	local frozenAnnounced = false

	infiniteFlingConn = RunService.Heartbeat:Connect(function(dt)
		if not scriptActive or not infiniteFlingActive then return end
		local safeDt = clampDelta(dt)
		local now = os.clock()

		-- 2 seconds after activation, say "Infinite Void"
		if not infiniteFlingVoidLineSent and (now - infiniteFlingStartClock) >= 2.0 then
			infiniteFlingVoidLineSent = true
			sendPlayerChatLine("Infinite Void")
		end

		local currChar = localPlayer.Character
		local currRoot = currChar and currChar:FindFirstChild("HumanoidRootPart")
		if currRoot then
			infiniteFlingCenter = currRoot.Position
		end

		if now - lastScan >= 1.2 then
			infiniteFlingParts = collectServerReplicatedUnanchoredRoots(infiniteFlingCenter, 1200)
			if uiSyncCallbacks.updateInfiniteFlingPartCount then
				uiSyncCallbacks.updateInfiniteFlingPartCount(#infiniteFlingParts)
			end
			lastScan = now
		end

		local domeStarted = (now >= infiniteFlingFormStartClock)
		local rawBuildAlpha = domeStarted and ((now - infiniteFlingFormStartClock) / buildDuration) or 0
		local formAlpha = math.clamp(rawBuildAlpha, 0, 1)
		local domeConstructed = domeStarted and (rawBuildAlpha >= 1.0)
		local currentRadius = math.max(2, infiniteFlingMaxRadius * formAlpha)

		if infiniteFlingDomePart and infiniteFlingDomePart.Parent then
			infiniteFlingDomePart.Position = infiniteFlingCenter
			local diam = domeStarted and (currentRadius * 2) or 2
			infiniteFlingDomePart.Size = Vector3.new(diam, diam, diam)
		end

		if domeConstructed and not frozenAnnounced then
			frozenAnnounced = true
			pushStatus("Domain built! Parts frozen -> FLINGING!", Color3.fromRGB(255, 95, 95))
		end

		-- Collect players inside the dome except localPlayer
		local playersInside = {}
		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= localPlayer and plr.Character then
				local tRoot = plr.Character:FindFirstChild("HumanoidRootPart")
				if tRoot and (tRoot.Position - infiniteFlingCenter).Magnitude <= currentRadius then
					table.insert(playersInside, tRoot)
				end
			end
		end

		local count = #infiniteFlingParts
		if count == 0 then return end

		if not domeStarted then
			-- 1-second sound windup before dome starts forming
			return
		end

		if not domeConstructed then
			-- Assemble parts into the dome shell
			for i, asmRoot in ipairs(infiniteFlingParts) do
				if isLocalNetworkOwnedAssembly(asmRoot) then
					local shellOffset = getHollowSpherePoint(i, count, currentRadius, 0)
					applyAttractionVelocity(asmRoot, infiniteFlingCenter + shellOffset, safeDt, Vector3.zero, 1.8)
				end
			end
		else
			-- Dome is fully constructed: freeze parts on the shell, and fling players inside
			if #playersInside > 0 then
				for i, asmRoot in ipairs(infiniteFlingParts) do
					if isLocalNetworkOwnedAssembly(asmRoot) then
						local targetRoot = playersInside[((i - 1) % #playersInside) + 1]
						local toTarget = targetRoot.Position - asmRoot.Position
						local dir = toTarget.Magnitude > 0.01 and toTarget.Unit or Vector3.new(0, 1, 0)
						local speed = math.max(toTarget.Magnitude * 45, 2200)
						local gravFactor = getGravityCounterFactor()
						asmRoot.AssemblyLinearVelocity = (dir * speed) + Vector3.new(0, workspace.Gravity * safeDt * gravFactor, 0)
						asmRoot.AssemblyAngularVelocity = Vector3.new(250, 450, 250)
					end
				end
			else
				for i, asmRoot in ipairs(infiniteFlingParts) do
					if isLocalNetworkOwnedAssembly(asmRoot) then
						local shellOffset = getHollowSpherePoint(i, count, infiniteFlingMaxRadius, 0)
						local desiredPos = infiniteFlingCenter + shellOffset
						local delta = desiredPos - asmRoot.Position
						if delta.Magnitude > 0.35 then
							asmRoot.AssemblyLinearVelocity = delta * 24
							asmRoot.AssemblyAngularVelocity = Vector3.zero
						else
							asmRoot.CFrame = CFrame.new(desiredPos)
							asmRoot.AssemblyLinearVelocity = Vector3.zero
							asmRoot.AssemblyAngularVelocity = Vector3.zero
						end
					end
				end
			end
		end
	end)
end

-- ==========================================
-- ROCK SMASH ENGINE (MAGNETO SPIRAL CREATION -> HOLD ROCK -> THROW -> IMPLODE)
-- ==========================================
local function startRockSmash(statusCallback)
	if not scriptActive then return end

	stopSandCoffin(true)
	stopInfiniteFling(true)
	stopRockSmash(true)

	local myChar = localPlayer.Character
	local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
	if not myRoot then
		pushStatus("Character missing.", Color3.fromRGB(240, 100, 100), statusCallback)
		return
	end

	rockSmashRoots = collectServerReplicatedUnanchoredRoots(myRoot.Position, 350)
	if #rockSmashRoots == 0 then
		pushStatus("No server-owned unanchored parts nearby!", Color3.fromRGB(240, 100, 100), statusCallback)
		return
	end

	rockSmashActive = true
	rockSmashThrown = false
	rockSmashImploding = false
	rockSmashImplodeStart = 0
	rockSmashGatherElapsed = 0
	rockSmashTargetPos = nil
	rockSmashSpinAngle = 0
	armThrowAnimUntil = 0

	setRightArmPointingUp(myChar, true)
	pushStatus("Spiraling parts into rock formation...", Color3.fromRGB(255, 195, 90), statusCallback)

	rockSmashClickConn = UserInputService.InputBegan:Connect(function(input, gp)
		if gp or not scriptActive or not rockSmashActive or rockSmashThrown or rockSmashImploding then return end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			local hitPos = getMouseWorldPoint(1000, rockSmashRoots)
			if hitPos then
				rockSmashThrown = true
				rockSmashTargetPos = hitPos
				armThrowAnimUntil = tick() + 0.65
				setRightArmPointingUp(localPlayer.Character, false)
				pushStatus("Launching rock at uncapped speed!", Color3.fromRGB(255, 120, 80))
			end
		end
	end)

	local lastRescan = os.clock()
	local rockFormedAnnounced = false
	local spiralDuration = 1.0

	rockSmashConn = RunService.Heartbeat:Connect(function(dt)
		if not scriptActive or not rockSmashActive then return end
		local safeDt = clampDelta(dt)

		local char = localPlayer.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		if not root then return end

		local now = os.clock()
		if now - lastRescan >= 1.5 and not rockSmashThrown and not rockSmashImploding then
			rockSmashRoots = collectServerReplicatedUnanchoredRoots(root.Position, 350)
			lastRescan = now
		end

		if rockSmashThrown and tick() > armThrowAnimUntil then
			restoreRightArmJoint()
		elseif not rockSmashThrown and not rockSmashImploding then
			setRightArmPointingUp(char, true)
		end

		if rockSpin > 0 then
			rockSmashSpinAngle += rockSpin * safeDt
		end

		local count = #rockSmashRoots
		if count == 0 then return end

		local hoverCenter = root.Position + Vector3.new(0, 20, 0)

		if not rockSmashThrown and not rockSmashImploding then
			rockSmashGatherElapsed += safeDt
			local spiralAlpha = math.clamp(rockSmashGatherElapsed / spiralDuration, 0, 1)

			if spiralAlpha >= 1 and not rockFormedAnnounced then
				rockFormedAnnounced = true
				pushStatus("Rock formed! Held by Attraction. Click to throw.", Color3.fromRGB(255, 195, 90))
			end

			for i, asmRoot in ipairs(rockSmashRoots) do
				if isLocalNetworkOwnedAssembly(asmRoot) then
					local rockSlotOffset = getHollowSpherePoint(i, count, rockSize, rockSmashSpinAngle) * 0.65

					if spiralAlpha < 1 then
						local inv = 1 - spiralAlpha
						local vortexAngle = (inv * math.pi * 5) + (i * 0.9) + rockSmashSpinAngle
						local vortexRadius = math.max(rockSize * 0.65, (rockSize * 2.8) * inv + (rockSize * 0.65 * spiralAlpha))
						local vortexY = (inv * -14) + rockSlotOffset.Y

						local spiralOffset = Vector3.new(
							math.cos(vortexAngle) * vortexRadius,
							vortexY,
							math.sin(vortexAngle) * vortexRadius
						)
						applyAttractionVelocity(asmRoot, hoverCenter + spiralOffset, safeDt, Vector3.new(0, 18 * inv, 0), 1.35)
					else
						local ang = (rockSpin > 0) and Vector3.new(0, rockSpin * 2, 0) or Vector3.zero
						applyAttractionVelocity(asmRoot, hoverCenter + rockSlotOffset, safeDt, ang, 1.25)
					end
				end
			end

		elseif rockSmashThrown and not rockSmashImploding then
			local allArrived = true

			for i, asmRoot in ipairs(rockSmashRoots) do
				if isLocalNetworkOwnedAssembly(asmRoot) then
					local shellOffset = getHollowSpherePoint(i, count, rockSize, rockSmashSpinAngle) * 0.65
					local desiredPos = rockSmashTargetPos + shellOffset
					local delta = desiredPos - asmRoot.Position
					local dist = delta.Magnitude

					if dist > 4.5 then
						allArrived = false
						local dir = delta.Unit
						local uncappedSpeed = (dist * 32) + 800
						local gravFactor = getGravityCounterFactor()
						asmRoot.AssemblyLinearVelocity = (dir * uncappedSpeed) + Vector3.new(0, workspace.Gravity * safeDt * gravFactor, 0)
						asmRoot.AssemblyAngularVelocity = Vector3.new(50, 110, 50)
					end
				end
			end

			if allArrived then
				rockSmashImploding = true
				rockSmashImplodeStart = now
				pushStatus("Rock arrived — IMPLODING to fling!", Color3.fromRGB(255, 80, 80))
			end

		elseif rockSmashImploding then
			local implodeDuration = 0.45
			local implodeElapsed = now - rockSmashImplodeStart
			local implodeAlpha = math.clamp(implodeElapsed / implodeDuration, 0, 1)
			local currentRadius = math.max(0.15, (rockSize * 0.65) * (1 - implodeAlpha))
			local spinPhase = implodeElapsed * 75

			for i, asmRoot in ipairs(rockSmashRoots) do
				if isLocalNetworkOwnedAssembly(asmRoot) then
					local shellOffset = getHollowSpherePoint(i, count, currentRadius, spinPhase)
					local desiredPos = rockSmashTargetPos + shellOffset
					applyAttractionVelocity(asmRoot, desiredPos, safeDt, Vector3.new(140, 240, 140), 4.5)
				end
			end

			if implodeElapsed >= implodeDuration then
				for _, asmRoot in ipairs(rockSmashRoots) do
					if isLocalNetworkOwnedAssembly(asmRoot) then
						zeroAssemblyVelocities(asmRoot)
					end
				end
				rockSmashActive = false
				rockSmashImploding = false
				if rockSmashClickConn then
					rockSmashClickConn:Disconnect()
					rockSmashClickConn = nil
				end
				restoreRightArmJoint()
				pushStatus("Rock imploded & finished!", Color3.fromRGB(100, 230, 130))
			end
		end
	end)
end

-- ==========================================
-- SAND COFFIN ENGINE (USES UNIVERSAL ATTRACTION)
-- ==========================================
local function startSandCoffin(targetPlayer, statusCallback)
	if not scriptActive then return end

	if not targetPlayer or not targetPlayer.Character or not targetPlayer.Character:FindFirstChild("HumanoidRootPart") then
		pushStatus("Target player or character missing.", Color3.fromRGB(240, 100, 100), statusCallback)
		return
	end

	stopRockSmash(true)
	stopInfiniteFling(true)
	stopSandCoffin(true)

	local myChar = localPlayer.Character
	local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
	local refPos = myRoot and myRoot.Position or targetPlayer.Character.HumanoidRootPart.Position

	sandCoffinRoots = collectServerReplicatedUnanchoredRoots(refPos, 400)
	if #sandCoffinRoots == 0 then
		pushStatus("No server-owned unanchored parts nearby!", Color3.fromRGB(240, 100, 100), statusCallback)
		return
	end

	sandCoffinActive = true
	sandCoffinTargetPlayer = targetPlayer
	sandCoffinSpinAngle = 0

	local wrapDuration = 1.1
	local riseDuration = 3.5
	local holdDuration = 2.0
	local implodeDuration = 1.0
	local riseHeight = 24

	local elapsed = 0
	local basePos = targetPlayer.Character.HumanoidRootPart.Position
	local lastScan = os.clock()
	local lastPhaseAnnounced = ""

	pushStatus("Sand Coffin: Wrapping " .. targetPlayer.DisplayName .. "...", Color3.fromRGB(235, 195, 110), statusCallback)
	systemMsg("[SandCoffin] Wrapping " .. targetPlayer.DisplayName .. " (@" .. targetPlayer.Name .. ")...")

	sandCoffinConn = RunService.Heartbeat:Connect(function(dt)
		if not scriptActive or not sandCoffinActive then return end
		local safeDt = clampDelta(dt)

		local tChar = sandCoffinTargetPlayer and sandCoffinTargetPlayer.Character
		local tRoot = tChar and tChar:FindFirstChild("HumanoidRootPart")
		if not tRoot then
			stopSandCoffin(false)
			return
		end

		elapsed += safeDt

		local now = os.clock()
		if now - lastScan >= 1.5 and elapsed < (wrapDuration + riseDuration + holdDuration) then
			local rPos = (localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")) and localPlayer.Character.HumanoidRootPart.Position or tRoot.Position
			sandCoffinRoots = collectServerReplicatedUnanchoredRoots(rPos, 400)
			lastScan = now
		end

		local count = #sandCoffinRoots
		if count == 0 then return end

		local totalBeforeImplode = wrapDuration + riseDuration + holdDuration
		local totalEnd = totalBeforeImplode + implodeDuration

		if elapsed >= totalEnd then
			for _, asmRoot in ipairs(sandCoffinRoots) do
				if isLocalNetworkOwnedAssembly(asmRoot) then
					asmRoot.AssemblyAngularVelocity = Vector3.zero
				end
			end
			stopSandCoffin(true)
			pushStatus("Sand Coffin imploded on " .. targetPlayer.DisplayName .. "!", Color3.fromRGB(100, 230, 130))
			return
		end

		local coffinCenter
		local shellRadius
		local gainMult
		local spinSpeed
		local partSpin

		if elapsed < wrapDuration then
			if lastPhaseAnnounced ~= "wrap" then
				lastPhaseAnnounced = "wrap"
				pushStatus("Sand Coffin: Locking target...", Color3.fromRGB(235, 195, 110))
			end
			basePos = tRoot.Position
			coffinCenter = basePos
			shellRadius = 2.4
			gainMult = 1.6
			spinSpeed = 1.5
			partSpin = Vector3.new(2, 4, 2)

		elseif elapsed < (wrapDuration + riseDuration) then
			if lastPhaseAnnounced ~= "rise" then
				lastPhaseAnnounced = "rise"
				pushStatus("Sand Coffin: Rising...", Color3.fromRGB(245, 180, 80))
			end
			local riseAlpha = math.clamp((elapsed - wrapDuration) / riseDuration, 0, 1)
			coffinCenter = Vector3.new(basePos.X, basePos.Y + (riseHeight * riseAlpha), basePos.Z)
			shellRadius = 2.4
			gainMult = 1.7
			spinSpeed = 2.5
			partSpin = Vector3.new(3, 6, 3)

		elseif elapsed < totalBeforeImplode then
			if lastPhaseAnnounced ~= "hold" then
				lastPhaseAnnounced = "hold"
				pushStatus("Sand Coffin: Holding at peak (2s)...", Color3.fromRGB(255, 145, 70))
			end
			coffinCenter = Vector3.new(basePos.X, basePos.Y + riseHeight, basePos.Z)
			shellRadius = 2.4
			gainMult = 1.8
			spinSpeed = 4.0
			partSpin = Vector3.new(4, 8, 4)

		else
			if lastPhaseAnnounced ~= "implode" then
				lastPhaseAnnounced = "implode"
				pushStatus("Sand Coffin: IMPLODING!", Color3.fromRGB(255, 75, 75))
			end
			local implodeAlpha = math.clamp((elapsed - totalBeforeImplode) / implodeDuration, 0, 1)
			coffinCenter = tRoot.Position
			shellRadius = math.max(0.15, 2.4 * (1 - implodeAlpha))
			gainMult = 4.2
			spinSpeed = 65
			partSpin = Vector3.new(120, 220, 120)
		end

		sandCoffinSpinAngle += spinSpeed * safeDt

		for i, asmRoot in ipairs(sandCoffinRoots) do
			if isLocalNetworkOwnedAssembly(asmRoot) then
				local shellOffset = getHollowSpherePoint(i, count, shellRadius, sandCoffinSpinAngle)
				if elapsed < totalBeforeImplode then
					shellOffset = Vector3.new(shellOffset.X * 0.85, shellOffset.Y * 1.45, shellOffset.Z * 0.85)
				end
				applyAttractionVelocity(asmRoot, coffinCenter + shellOffset, safeDt, partSpin, gainMult)
			end
		end
	end)
end

-- ==========================================
-- NOCLIP & T-POSE HELPERS
-- ==========================================
local function enableOrbitNoclip()
	if orbitNoclipConn then
		orbitNoclipConn:Disconnect()
		orbitNoclipConn = nil
	end

	table.clear(originalOrbitCollisions)
	local char = localPlayer.Character
	if char then
		for _, part in ipairs(char:GetDescendants()) do
			if part:IsA("BasePart") then
				originalOrbitCollisions[part] = part.CanCollide
				part.CanCollide = false
			end
		end
	end

	orbitNoclipConn = RunService.Stepped:Connect(function()
		if not scriptActive or not orbitEnabled then return end
		local currChar = localPlayer.Character
		if not currChar then return end
		for _, part in ipairs(currChar:GetDescendants()) do
			if part:IsA("BasePart") then
				if originalOrbitCollisions[part] == nil then
					originalOrbitCollisions[part] = part.CanCollide
				end
				part.CanCollide = false
			end
		end
	end)
end

local function disableOrbitNoclip()
	if orbitNoclipConn then
		orbitNoclipConn:Disconnect()
		orbitNoclipConn = nil
	end

	for part, canCollide in pairs(originalOrbitCollisions) do
		if part and part.Parent then
			part.CanCollide = canCollide
		end
	end
	table.clear(originalOrbitCollisions)
end

local function applyTPose(char)
	if not char then return end
	local hum = char:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.PlatformStand = true
	end

	local tPoseAngles = {
		LeftShoulder = CFrame.Angles(0, 0, math.rad(90)),
		RightShoulder = CFrame.Angles(0, 0, math.rad(-90)),
		["Left Shoulder"] = CFrame.Angles(0, 0, math.rad(90)),
		["Right Shoulder"] = CFrame.Angles(0, 0, math.rad(-90)),
		LeftHip = CFrame.Angles(0, 0, math.rad(12)),
		RightHip = CFrame.Angles(0, 0, math.rad(-12)),
		["Left Hip"] = CFrame.Angles(0, 0, math.rad(12)),
		["Right Hip"] = CFrame.Angles(0, 0, math.rad(-12)),
	}

	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("Motor6D") and tPoseAngles[desc.Name] then
			if not savedTPoseJoints[desc] then
				savedTPoseJoints[desc] = desc.C0
			end
			local basePos = desc.C0.Position
			desc.C0 = CFrame.new(basePos) * tPoseAngles[desc.Name]
		end
	end
end

local function restoreTPose(char)
	for joint, origC0 in pairs(savedTPoseJoints) do
		if joint and joint.Parent then
			joint.C0 = origC0
		end
	end
	table.clear(savedTPoseJoints)

	if char then
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum and not isFlinging then
			hum.PlatformStand = false
			hum:ChangeState(Enum.HumanoidStateType.Running)
		end
	end
end

-- ==========================================
-- VEHICLE SEAT REGISTRATION
-- ==========================================
local function isSeatInstance(inst)
	return inst and (inst:IsA("Seat") or inst:IsA("VehicleSeat"))
end

local function findSeatInAncestry(startInst)
	local curr = startInst
	while curr and curr ~= workspace do
		if isSeatInstance(curr) then
			return curr
		end
		if curr:IsA("Model") then
			for _, desc in ipairs(curr:GetDescendants()) do
				if isSeatInstance(desc) then
					return desc
				end
			end
		end
		curr = curr.Parent
	end
	return nil
end

local function clearSeatPickListeners()
	awaitingSeatPick = false
	if seatPickClickConn then seatPickClickConn:Disconnect() seatPickClickConn = nil end
	if seatPickTouchConn then seatPickTouchConn:Disconnect() seatPickTouchConn = nil end
end

local function registerSeat(seat)
	if not isSeatInstance(seat) then return false end

	local carRoot = seat.AssemblyRootPart or seat
	if carRoot.Anchored then
		for _, p in ipairs(seat:GetConnectedParts(true)) do
			if not p.Anchored then
				carRoot = p.AssemblyRootPart or p
				break
			end
		end
	end

	registeredSeat = seat
	registeredCarRoot = carRoot
	clearSeatPickListeners()

	if uiSyncCallbacks.updateSeatButtonText then
		uiSyncCallbacks.updateSeatButtonText("Seat: " .. seat.Name .. " (Registered)")
	end

	local msg = "Registered seat: " .. seat.Name
	pushStatus(msg, Color3.fromRGB(100, 230, 130))
	systemMsg("[VehicleFling] " .. msg)
	return true
end

local function beginSeatRegistration()
	clearSeatPickListeners()

	local hum = localPlayer.Character and localPlayer.Character:FindFirstChildOfClass("Humanoid")
	if hum and hum.SeatPart and isSeatInstance(hum.SeatPart) then
		registerSeat(hum.SeatPart)
		return
	end

	local root = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
	local closestSeat = nil
	local closestDist = 25

	if root then
		for _, obj in ipairs(workspace:GetDescendants()) do
			if isSeatInstance(obj) then
				local d = (obj.Position - root.Position).Magnitude
				if d <= closestDist then
					closestDist = d
					closestSeat = obj
				end
			end
		end
	end

	if closestSeat then
		registerSeat(closestSeat)
		return
	end

	awaitingSeatPick = true
	if uiSyncCallbacks.updateSeatButtonText then
		uiSyncCallbacks.updateSeatButtonText("Click / Touch a Seat...")
	end
	pushStatus("Click or touch a vehicle seat to register.", Color3.fromRGB(255, 200, 80))

	seatPickClickConn = UserInputService.InputBegan:Connect(function(input, gp)
		if gp or not awaitingSeatPick then return end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			local hitPos = getMouseWorldPoint(250)
			if hitPos then
				local cam = workspace.CurrentCamera
				local mousePos = UserInputService:GetMouseLocation()
				if cam then
					local ray = cam:ViewportPointToRay(mousePos.X, mousePos.Y)
					local params = RaycastParams.new()
					params.FilterType = Enum.RaycastFilterType.Exclude
					if localPlayer.Character then
						params.FilterDescendantsInstances = { localPlayer.Character }
					end
					local result = workspace:Raycast(ray.Origin, ray.Direction * 250, params)
					if result and result.Instance then
						local found = findSeatInAncestry(result.Instance)
						if found then
							registerSeat(found)
						end
					end
				end
			end
		end
	end)

	if root then
		seatPickTouchConn = root.Touched:Connect(function(hit)
			if not awaitingSeatPick then return end
			local found = findSeatInAncestry(hit)
			if found then
				registerSeat(found)
			end
		end)
	end
end

-- ==========================================
-- BLACK HOLE VISUALS & CAMERA EFFECTS (Client)
-- ==========================================
local function destroyBlackHole()
	if blackHoleModel and blackHoleModel.Parent then
		blackHoleModel:Destroy()
	end
	blackHoleModel = nil

	if blackHoleCC and blackHoleCC.Parent then
		blackHoleCC:Destroy()
	end
	blackHoleCC = nil

	local cam = workspace.CurrentCamera
	if cam then
		cam.FieldOfView = 70
	end
end

local function spawnBlackHole(position)
	destroyBlackHole()
	blackHolePos = position

	local model = Instance.new("Model")
	model.Name = "ClientBlackHole"

	local core = Instance.new("Part")
	core.Name = "Core"
	core.Shape = Enum.PartType.Ball
	core.Size = Vector3.new(9, 9, 9)
	core.Position = position
	core.Anchored = true
	core.CanCollide = false
	core.CanQuery = false
	core.Material = Enum.Material.Neon
	core.Color = Color3.fromRGB(0, 0, 0)
	core.Parent = model

	local disk = Instance.new("Part")
	disk.Name = "AccretionDisk"
	disk.Shape = Enum.PartType.Cylinder
	disk.Size = Vector3.new(0.35, 24, 24)
	disk.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(78))
	disk.Anchored = true
	disk.CanCollide = false
	disk.CanQuery = false
	disk.Material = Enum.Material.Neon
	disk.Color = Color3.fromRGB(255, 115, 25)
	disk.Transparency = 0.25
	disk.Parent = model

	local halo = Instance.new("Part")
	halo.Name = "Halo"
	halo.Shape = Enum.PartType.Ball
	halo.Size = Vector3.new(11.5, 11.5, 11.5)
	halo.Position = position
	halo.Anchored = true
	halo.CanCollide = false
	halo.CanQuery = false
	halo.Material = Enum.Material.ForceField
	halo.Color = Color3.fromRGB(160, 70, 255)
	halo.Transparency = 0.4
	halo.Parent = model

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 120, 40)
	light.Brightness = 3
	light.Range = 45
	light.Parent = core

	local particles = Instance.new("ParticleEmitter")
	particles.Texture = "rbxassetid://243098098"
	particles.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 150, 50)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(180, 60, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(10, 10, 15))
	})
	particles.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.5),
		NumberSequenceKeypoint.new(1, 0)
	})
	particles.Transparency = NumberSequence.new(0.2, 1)
	particles.Lifetime = NumberRange.new(0.8, 1.4)
	particles.Rate = 85
	particles.Speed = NumberRange.new(8, 16)
	particles.SpreadAngle = Vector2.new(360, 360)
	particles.Drag = 3
	particles.Parent = core

	model.Parent = workspace
	blackHoleModel = model

	local cc = Instance.new("ColorCorrectionEffect")
	cc.Name = "BlackHoleCC"
	cc.TintColor = Color3.fromRGB(245, 230, 255)
	cc.Contrast = 0.12
	cc.Saturation = 0.15
	cc.Parent = Lighting
	blackHoleCC = cc
end

-- ==========================================
-- SPHERE & ORBIT & FOLLOW MOUSE ENGINE
-- ==========================================
local function getOrbitCenter(excludeFollowingParts)
	if followType == "Follow Mouse" then
		return getMouseWorldPoint(220, excludeFollowingParts)
	end

	if orbitTargetMode == "Black Hole" then
		if not blackHoleModel or not blackHoleModel.Parent then
			local root = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
			local spawnPos = root and (root.Position + root.CFrame.LookVector * 25 + Vector3.new(0, 6, 0)) or Vector3.new(0, 20, 0)
			spawnBlackHole(spawnPos)
		end
		return blackHolePos
	elseif typeof(orbitTargetMode) == "Instance" and orbitTargetMode:IsA("Player") then
		local tRoot = orbitTargetMode.Character and orbitTargetMode.Character:FindFirstChild("HumanoidRootPart")
		if tRoot then
			return tRoot.Position
		end
	end

	local myRoot = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
	return myRoot and myRoot.Position or nil
end

local function resetSphereAnimationState()
	sphereAnimElapsed = 0
	sphereAnimStartY = nil
	restoreTPose(localPlayer.Character)
end

local function setFollowType(newType, silentStatus)
	if newType == "Follow Mouse" then
		followType = "Follow Mouse"
	elseif newType == "Sphere" then
		followType = "Sphere"
	else
		followType = "Orbit"
	end

	if followType == "Follow Mouse" then
		destroyBlackHole()
	end

	resetSphereAnimationState()

	if uiSyncCallbacks.updateFollowTypeLabel then
		uiSyncCallbacks.updateFollowTypeLabel(followType)
	end
	if uiSyncCallbacks.refreshSphereAnimVisibility then
		uiSyncCallbacks.refreshSphereAnimVisibility()
	end
	if not silentStatus then
		pushStatus("Follow Type: " .. followType, Color3.fromRGB(165, 115, 255))
	end
end

local function setOrbitState(enabled, silentStatus)
	orbitEnabled = enabled

	if uiSyncCallbacks.updateOrbitToggle then
		uiSyncCallbacks.updateOrbitToggle(orbitEnabled)
	end

	if not orbitEnabled then
		table.clear(activeFollowingRoots)
		if orbitConn then
			orbitConn:Disconnect()
			orbitConn = nil
		end
		disableOrbitNoclip()
		resetSphereAnimationState()
		destroyBlackHole()
		if not silentStatus then
			pushStatus("Orbit/Follow stopped.", Color3.fromRGB(190, 190, 205))
		end
		return
	end

	enableOrbitNoclip()
	resetSphereAnimationState()

	if followType ~= "Follow Mouse" and orbitTargetMode == "Black Hole" and (not blackHoleModel or not blackHoleModel.Parent) then
		local root = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
		local spawnPos = root and (root.Position + root.CFrame.LookVector * 25 + Vector3.new(0, 6, 0)) or Vector3.new(0, 20, 0)
		spawnBlackHole(spawnPos)
	end

	if not silentStatus then
		if followType == "Follow Mouse" then
			pushStatus("Following Mouse (Attraction + Noclip ON)", Color3.fromRGB(120, 220, 255))
		elseif followType == "Sphere" then
			pushStatus("Hollow Sphere active (Attraction + Noclip ON)", Color3.fromRGB(140, 235, 180))
		else
			local targetName = (typeof(orbitTargetMode) == "Instance" and orbitTargetMode:IsA("Player")) and orbitTargetMode.DisplayName or tostring(orbitTargetMode)
			pushStatus("Orbiting " .. targetName .. " (Attraction + Noclip ON)", Color3.fromRGB(165, 115, 255))
		end
	end

	local trackedRoots = {}
	local angleOffset = 0
	local sphereSpinAngle = 0

	local function scanWorkspaceAssemblies()
		local myRoot = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
		local originRef = myRoot and myRoot.Position or getOrbitCenter(nil)
		if not originRef then return end

		trackedRoots = collectServerReplicatedUnanchoredRoots(originRef, 280)
		activeFollowingRoots = trackedRoots
	end

	scanWorkspaceAssemblies()
	local lastScan = os.clock()

	if orbitConn then orbitConn:Disconnect() end
	orbitConn = RunService.Heartbeat:Connect(function(dt)
		if not scriptActive or not orbitEnabled then return end
		local safeDt = clampDelta(dt)

		local isAnimatedSphereMe = (followType == "Sphere" and orbitTargetMode == "Me" and sphereMeAnimation)
		local myChar = localPlayer.Character
		local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")

		if isAnimatedSphereMe and myChar and myRoot then
			if sphereAnimStartY == nil then
				sphereAnimStartY = myRoot.Position.Y
			end
			sphereAnimElapsed += safeDt
			applyTPose(myChar)

			local riseHeight = math.clamp(sphereAnimElapsed * 4.5, 0, 35)
			local desiredY = sphereAnimStartY + riseHeight
			myRoot.AssemblyLinearVelocity = Vector3.new(0, (desiredY - myRoot.Position.Y) * 10, 0)
			myRoot.AssemblyAngularVelocity = Vector3.zero
		else
			if next(savedTPoseJoints) ~= nil then
				restoreTPose(myChar)
			end
			sphereAnimElapsed = 0
			sphereAnimStartY = nil
		end

		local followingFilter = (followType == "Follow Mouse") and trackedRoots or nil
		local center = getOrbitCenter(followingFilter)
		if not center then return end

		if followType ~= "Follow Mouse" and orbitTargetMode == "Black Hole" and blackHoleModel and blackHoleModel.Parent then
			local disk = blackHoleModel:FindFirstChild("AccretionDisk")
			if disk then
				disk.CFrame = disk.CFrame * CFrame.Angles(safeDt * 4, 0, 0)
			end

			local cam = workspace.CurrentCamera
			if cam and myRoot then
				local dist = (myRoot.Position - blackHolePos).Magnitude
				if dist < 65 then
					local intensity = (1 - (dist / 65))
					cam.FieldOfView = 70 + (intensity * 14)
					local shake = Vector3.new(
						(math.random() - 0.5) * 0.25 * intensity,
						(math.random() - 0.5) * 0.25 * intensity,
						(math.random() - 0.5) * 0.25 * intensity
					)
					cam.CFrame = cam.CFrame * CFrame.new(shake)
				else
					cam.FieldOfView = 70
				end
			end
		else
			local cam = workspace.CurrentCamera
			if cam and cam.FieldOfView ~= 70 then
				cam.FieldOfView = 70
			end
		end

		local now = os.clock()
		if now - lastScan >= 1.5 then
			scanWorkspaceAssemblies()
			lastScan = now
		end

		local count = #trackedRoots
		if count == 0 then return end

		if isAnimatedSphereMe then
			local spinRate = (orbitSpeed > 0) and (orbitSpeed * (1 + (sphereAnimElapsed ^ 1.6) * 0.6)) or 0
			sphereSpinAngle += spinRate * safeDt

			for i, asmRoot in ipairs(trackedRoots) do
				if isLocalNetworkOwnedAssembly(asmRoot) then
					local shellOffset = getHollowSpherePoint(i, count, orbitRadius, sphereSpinAngle)
					local ang = (spinRate > 0) and Vector3.new(0, spinRate * 2, 0) or Vector3.zero
					applyAttractionVelocity(asmRoot, center + shellOffset, safeDt, ang, 1.0)
				end
			end
			return
		end

		if orbitSpeed > 0 then
			angleOffset += orbitSpeed * safeDt
		end

		for i, asmRoot in ipairs(trackedRoots) do
			if isLocalNetworkOwnedAssembly(asmRoot) then
				if followType == "Follow Mouse" then
					applyAttractionVelocity(asmRoot, center, safeDt, Vector3.zero, 1.0)
				elseif followType == "Sphere" then
					local shellOffset = getHollowSpherePoint(i, count, orbitRadius, angleOffset)
					local ang = (orbitSpeed > 0) and Vector3.new(2, orbitSpeed * 2, 2) or Vector3.zero
					applyAttractionVelocity(asmRoot, center + shellOffset, safeDt, ang, 1.0)
				else
					local theta = angleOffset + ((i / count) * math.pi * 2)
					local verticalWave = (orbitSpeed > 0) and (math.sin(theta * 2 + i) * (orbitRadius * 0.12)) or 0
					local targetPos = center + Vector3.new(
						math.cos(theta) * orbitRadius,
						verticalWave,
						math.sin(theta) * orbitRadius
					)
					local ang = (orbitSpeed > 0) and Vector3.new(3, orbitSpeed * 2, 3) or Vector3.zero
					applyAttractionVelocity(asmRoot, targetPos, safeDt, ang, 1.0)
				end
			end
		end
	end)
end

local function stopAllOrbit()
	orbitTargetMode = "Me"
	if uiSyncCallbacks.updateDropdownLabel then
		uiSyncCallbacks.updateDropdownLabel("Target: Me")
	end
	if uiSyncCallbacks.refreshSphereAnimVisibility then
		uiSyncCallbacks.refreshSphereAnimVisibility()
	end
	setOrbitState(false, true)
	pushStatus("All orbiting/following stopped (!stoporbit)", Color3.fromRGB(255, 160, 90))
	systemMsg("[Orbit] All orbiting/following stopped and Black Hole removed.")
end

-- ==========================================
-- FLING ENGINES
-- ==========================================
local function stopFlingPhysics()
	if activeFollowConn then
		activeFollowConn:Disconnect()
		activeFollowConn = nil
	end
	if activeNoclipConn then
		activeNoclipConn:Disconnect()
		activeNoclipConn = nil
	end
	if activeBav and activeBav.Parent then
		activeBav:Destroy()
		activeBav = nil
	end
	stopRockSmash(true)
	stopSandCoffin(true)
	stopInfiniteFling(true)
end

local function spinFlingTarget(targetPlayer, statusCallback)
	if not scriptActive then return end

	if isFlinging or isResetting then
		pushStatus("Busy right now!", Color3.fromRGB(255, 200, 80), statusCallback)
		return
	end

	local myChar = localPlayer.Character
	local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
	local myHum = myChar and myChar:FindFirstChildOfClass("Humanoid")

	local targetChar = targetPlayer.Character
	local targetRoot = targetChar and targetChar:FindFirstChild("HumanoidRootPart")

	if not (myRoot and myHum and targetRoot) then
		pushStatus("Character missing.", Color3.fromRGB(240, 100, 100), statusCallback)
		systemMsg("[Fling] Target or your character is missing.")
		return
	end

	isFlinging = true
	pushStatus("Spin-flinging " .. targetPlayer.DisplayName .. "...", Color3.fromRGB(255, 200, 80), statusCallback)
	systemMsg("[Fling] Spinning into " .. targetPlayer.DisplayName .. " (@" .. targetPlayer.Name .. ")...")

	local originalCFrame = myRoot.CFrame
	local originalCollisions = {}
	for _, part in ipairs(myChar:GetDescendants()) do
		if part:IsA("BasePart") then
			originalCollisions[part] = part.CanCollide
		end
	end

	myHum.PlatformStand = true

	activeBav = Instance.new("BodyAngularVelocity")
	activeBav.Name = "FlingSpin"
	activeBav.AngularVelocity = Vector3.new(0, 99999, 0)
	activeBav.MaxTorque = Vector3.new(0, math.huge, 0)
	activeBav.P = math.huge
	activeBav.Parent = myRoot

	activeNoclipConn = RunService.Stepped:Connect(function()
		if myChar then
			for _, part in ipairs(myChar:GetDescendants()) do
				if part:IsA("BasePart") then
					part.CanCollide = false
				end
			end
		end
	end)

	local duration = 1.15
	local startTime = tick()
	local finishing = false

	activeFollowConn = RunService.Heartbeat:Connect(function()
		if finishing then return end

		if not scriptActive or tick() - startTime >= duration or not targetRoot or not targetRoot.Parent then
			finishing = true
			stopFlingPhysics()

			task.spawn(function()
				if myRoot and myRoot.Parent and myChar and myChar.Parent then
					myRoot.Anchored = true
					for _ = 1, 5 do
						zeroCharacterVelocities(myChar)
						myRoot.CFrame = originalCFrame
						RunService.Stepped:Wait()
					end
					myRoot.CFrame = originalCFrame
					zeroCharacterVelocities(myChar)
					myRoot.Anchored = false
				end

				for part, canCollide in pairs(originalCollisions) do
					if part and part.Parent then
						part.CanCollide = canCollide
					end
				end

				if myHum and myHum.Parent then
					myHum.PlatformStand = false
					myHum:ChangeState(Enum.HumanoidStateType.Running)
				end

				isFlinging = false
				if scriptActive and not isResetting then
					pushStatus("Flung " .. targetPlayer.DisplayName .. "!", Color3.fromRGB(100, 230, 130), statusCallback)
				end
			end)
			return
		end

		local offset = Vector3.new(math.random(-15, 15) / 10, 0, math.random(-15, 15) / 10)
		myRoot.CFrame = CFrame.new(targetRoot.Position + offset)
		myRoot.AssemblyLinearVelocity = Vector3.zero
	end)
end

local function vehicleFlingTarget(targetPlayer, statusCallback)
	if not scriptActive then return end

	if isFlinging or isResetting then
		pushStatus("Busy right now!", Color3.fromRGB(255, 200, 80), statusCallback)
		return
	end

	if not registeredSeat or not registeredSeat.Parent or not isSeatInstance(registeredSeat) then
		pushStatus("Register a seat first!", Color3.fromRGB(240, 100, 100), statusCallback)
		systemMsg("[VehicleFling] No registered seat found. Click 'Register Seat' first.")
		return
	end

	local myChar = localPlayer.Character
	local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
	local myHum = myChar and myChar:FindFirstChildOfClass("Humanoid")

	local targetChar = targetPlayer.Character
	local targetRoot = targetChar and targetChar:FindFirstChild("HumanoidRootPart")

	if not (myRoot and myHum and targetRoot) then
		pushStatus("Character missing.", Color3.fromRGB(240, 100, 100), statusCallback)
		return
	end

	local carRoot = registeredCarRoot
	if not carRoot or not carRoot.Parent then
		carRoot = registeredSeat.AssemblyRootPart or registeredSeat
		registeredCarRoot = carRoot
	end

	isFlinging = true
	local returnCFrame = myRoot.CFrame
	local carOriginCFrame = carRoot.CFrame
	local originalCollisions = {}
	for _, part in ipairs(myChar:GetDescendants()) do
		if part:IsA("BasePart") then
			originalCollisions[part] = part.CanCollide
		end
	end

	pushStatus("Vehicle-flinging " .. targetPlayer.DisplayName .. "...", Color3.fromRGB(255, 175, 70), statusCallback)
	systemMsg("[VehicleFling] Boarding seat and spinning vehicle into " .. targetPlayer.DisplayName .. "...")

	myRoot.CFrame = registeredSeat.CFrame * CFrame.new(0, 1.5, 0)
	RunService.Heartbeat:Wait()
	registeredSeat:Sit(myHum)
	RunService.Heartbeat:Wait()

	activeBav = Instance.new("BodyAngularVelocity")
	activeBav.Name = "VehicleFlingSpin"
	activeBav.AngularVelocity = Vector3.new(0, 99999, 0)
	activeBav.MaxTorque = Vector3.new(0, math.huge, 0)
	activeBav.P = math.huge
	activeBav.Parent = carRoot

	activeNoclipConn = RunService.Stepped:Connect(function()
		if myChar then
			for _, part in ipairs(myChar:GetDescendants()) do
				if part:IsA("BasePart") then
					part.CanCollide = false
				end
			end
		end
	end)

	local duration = 2.6
	local startTime = tick()
	local finishing = false

	activeFollowConn = RunService.Heartbeat:Connect(function()
		if finishing then return end

		if not scriptActive or tick() - startTime >= duration or not targetRoot or not targetRoot.Parent then
			finishing = true
			stopFlingPhysics()

			task.spawn(function()
				if carRoot and carRoot.Parent then
					setAssemblyAnchored(carRoot, true)
					for _ = 1, 4 do
						zeroAssemblyVelocities(carRoot)
						carRoot.CFrame = carOriginCFrame
						RunService.Stepped:Wait()
					end
					carRoot.CFrame = carOriginCFrame
					zeroAssemblyVelocities(carRoot)
					setAssemblyAnchored(carRoot, false)
					zeroAssemblyVelocities(carRoot)
				end

				if myChar and myChar.Parent then
					zeroCharacterVelocities(myChar)
				end

				if myHum and myHum.Parent then
					myHum.Sit = false
					myHum.Jump = true
					myHum:ChangeState(Enum.HumanoidStateType.Jumping)
				end
				RunService.Heartbeat:Wait()
				RunService.Heartbeat:Wait()

				if myChar and myChar.Parent then
					zeroCharacterVelocities(myChar)
				end

				if myRoot and myRoot.Parent and myChar and myChar.Parent then
					myRoot.Anchored = true
					for _ = 1, 5 do
						zeroCharacterVelocities(myChar)
						myRoot.CFrame = returnCFrame
						RunService.Stepped:Wait()
					end
					myRoot.CFrame = returnCFrame
					zeroCharacterVelocities(myChar)
					myRoot.Anchored = false
				end

				for part, canCollide in pairs(originalCollisions) do
					if part and part.Parent then
						part.CanCollide = canCollide
					end
				end

				if myHum and myHum.Parent then
					myHum.PlatformStand = false
					myHum:ChangeState(Enum.HumanoidStateType.Running)
				end

				isFlinging = false
				if scriptActive and not isResetting then
					pushStatus("Vehicle-flung " .. targetPlayer.DisplayName .. "!", Color3.fromRGB(100, 230, 130), statusCallback)
				end
			end)
			return
		end

		if carRoot and carRoot.Parent then
			local offset = Vector3.new(math.random(-12, 12) / 10, 0, math.random(-12, 12) / 10)
			carRoot.CFrame = CFrame.new(targetRoot.Position + offset) * CFrame.Angles(0, tick() * 45, 0)
			carRoot.AssemblyLinearVelocity = Vector3.zero
		end
	end)
end

local function partFlingTarget(targetPlayer, statusCallback)
	if not scriptActive then return end

	if isFlinging or isResetting then
		pushStatus("Busy right now!", Color3.fromRGB(255, 200, 80), statusCallback)
		return
	end

	local myChar = localPlayer.Character
	local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
	local targetChar = targetPlayer.Character
	local targetRoot = targetChar and targetChar:FindFirstChild("HumanoidRootPart")

	if not (myRoot and targetRoot) then
		pushStatus("Character missing.", Color3.fromRGB(240, 100, 100), statusCallback)
		return
	end

	local flingRoots = collectServerReplicatedUnanchoredRoots(myRoot.Position, 300)
	if #flingRoots == 0 then
		flingRoots = collectServerReplicatedUnanchoredRoots(targetRoot.Position, 300)
	end

	if #flingRoots == 0 then
		pushStatus("No server-owned unanchored parts nearby!", Color3.fromRGB(240, 100, 100), statusCallback)
		systemMsg("[PartFling] No client-owned unanchored parts found to replicate.")
		return
	end

	isFlinging = true
	pushStatus("Throwing " .. tostring(#flingRoots) .. " replicated part(s) at " .. targetPlayer.DisplayName .. "...", Color3.fromRGB(120, 220, 255), statusCallback)
	systemMsg("[PartFling] Throwing server-replicated unanchored parts at " .. targetPlayer.DisplayName .. " (@" .. targetPlayer.Name .. ")...")

	local duration = 1.6
	local startTime = tick()

	activeFollowConn = RunService.Heartbeat:Connect(function(dt)
		if not scriptActive or tick() - startTime >= duration or not targetRoot or not targetRoot.Parent then
			if activeFollowConn then
				activeFollowConn:Disconnect()
				activeFollowConn = nil
			end
			isFlinging = false
			if scriptActive and not isResetting then
				pushStatus("Part-flung " .. targetPlayer.DisplayName .. "!", Color3.fromRGB(100, 230, 130), statusCallback)
			end
			return
		end

		local safeDt = clampDelta(dt)
		local aimPoint = targetRoot.Position + (targetRoot.AssemblyLinearVelocity * 0.12)
		for i, asmRoot in ipairs(flingRoots) do
			if isLocalNetworkOwnedAssembly(asmRoot) then
				local spread = Vector3.new(
					math.sin(tick() * 18 + i) * 2.5,
					math.cos(tick() * 14 + i) * 1.5,
					math.cos(tick() * 18 + i) * 2.5
				)
				local toTarget = (aimPoint + spread) - asmRoot.Position
				local dir = toTarget.Magnitude > 0.01 and toTarget.Unit or Vector3.zero
				local throwSpeed = math.clamp(toTarget.Magnitude * 9 + 140, 140, 320)

				asmRoot.AssemblyLinearVelocity = (dir * throwSpeed) + Vector3.new(0, workspace.Gravity * safeDt * 2.5, 0)
				asmRoot.AssemblyAngularVelocity = Vector3.new(25, 45, 25)
			end
		end
	end)
end

local function executeFlingByMode(targetPlayer, statusCallback)
	if flingMode == "Part Fling" then
		partFlingTarget(targetPlayer, statusCallback)
	elseif flingMode == "Sand Coffin" then
		startSandCoffin(targetPlayer, statusCallback)
	else
		spinFlingTarget(targetPlayer, statusCallback)
	end
end

-- ==========================================
-- RESET / REFRESH ENGINE
-- ==========================================
local function refreshCharacter(statusCallback)
	if not scriptActive then return end
	if isResetting then return end

	local char = localPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")

	if not (char and root and hum) then
		pushStatus("Character missing.", Color3.fromRGB(240, 100, 100), statusCallback)
		return
	end

	isResetting = true
	stopFlingPhysics()
	resetSphereAnimationState()
	isFlinging = false

	local savedCFrame = root.CFrame
	local cam = workspace.CurrentCamera
	local savedCamCFrame = cam and cam.CFrame

	pushStatus("Refreshing character...", Color3.fromRGB(100, 180, 255), statusCallback)
	systemMsg("[Refresh] Resetting character in place...")

	local charConn
	charConn = localPlayer.CharacterAdded:Connect(function(newChar)
		charConn:Disconnect()
		local newRoot = newChar:WaitForChild("HumanoidRootPart", 5)
		if newRoot then
			RunService.Heartbeat:Wait()
			newRoot.CFrame = savedCFrame
			if cam and savedCamCFrame then
				cam.CFrame = savedCamCFrame
			end
		end
		if orbitEnabled then
			enableOrbitNoclip()
		end
		isResetting = false
		if scriptActive then
			pushStatus("Character refreshed!", Color3.fromRGB(100, 230, 130), statusCallback)
		end
	end)

	hum.Health = 0
end

-- ==========================================
-- SHUTDOWN LOGIC (X Button)
-- ==========================================
local function shutdownScript()
	if not scriptActive then return end
	scriptActive = false

	clearSeatPickListeners()
	if chatConn then chatConn:Disconnect() chatConn = nil end
	stopFlingPhysics()
	setOrbitState(false, true)
	destroyBlackHole()
	destroyInfiniteFlingDome()

	local myChar = localPlayer.Character
	local myRoot = myChar and myChar:FindFirstChild("HumanoidRootPart")
	local myHum = myChar and myChar:FindFirstChildOfClass("Humanoid")
	if myRoot then myRoot.Anchored = false end
	if registeredCarRoot then setAssemblyAnchored(registeredCarRoot, false) end
	zeroCharacterVelocities(myChar)
	if myHum then myHum.PlatformStand = false end

	if FlingContent then FlingContent:ClearAllChildren(); FlingContent.CanvasSize = UDim2.new(0, 0, 0, 0) end
	if screenGui then screenGui = nil end

	systemMsg("[System] Closed UI and stopped listening for commands.")
end

-- ==========================================
-- CHAT COMMAND HANDLER
-- ==========================================
chatConn = generalChannel.MessageReceived:Connect(function(textChatMessage)
	if not scriptActive then return end

	local source = textChatMessage.TextSource
	if not source or source.UserId ~= localPlayer.UserId then return end

	local text = textChatMessage.Text
	local args = string.split(text, " ")
	local cmd = args[1]:lower()

	if cmd == "!fling" then
		local targetQuery = args[2]
		if not targetQuery then
			pushStatus("Usage: !fling <player>", Color3.fromRGB(240, 100, 100))
			systemMsg("[Fling] Usage: !fling <player>")
			return
		end
		local target = findPlayer(targetQuery)
		if target then
			pushStatus("Cmd !fling (" .. flingMode .. ") -> " .. target.DisplayName, Color3.fromRGB(255, 200, 80))
			executeFlingByMode(target)
		else
			pushStatus("Player '" .. targetQuery .. "' not found.", Color3.fromRGB(240, 100, 100))
			systemMsg("[Fling] Player '" .. targetQuery .. "' not found.")
		end

	elseif cmd == "!reset" then
		pushStatus("Cmd !reset triggered", Color3.fromRGB(100, 180, 255))
		refreshCharacter()

	elseif cmd == "!stoporbit" then
		stopAllOrbit()
		stopRockSmash(true)
		stopSandCoffin(true)
		stopInfiniteFling(true)

	elseif cmd == "!followmouse" then
		local arg = args[2] and args[2]:lower()
		if arg == "false" or arg == "off" or arg == "0" then
			setFollowType("Orbit", true)
			setOrbitState(false, true)
			pushStatus("Cmd !followmouse false -> OFF", Color3.fromRGB(190, 190, 205))
			systemMsg("[FollowMouse] Disabled.")
		else
			setFollowType("Follow Mouse", true)
			setOrbitState(true, true)
			pushStatus("Cmd !followmouse -> ON", Color3.fromRGB(120, 220, 255))
			systemMsg("[FollowMouse] Parts now go straight to your mouse cursor.")
		end

	elseif cmd == "!orbit" then
		local arg = args[2] and args[2]:lower()
		if not arg then
			local nextState = not orbitEnabled
			setOrbitState(nextState, true)
			local stateText = nextState and "ON" or "OFF"
			pushStatus("Cmd !orbit -> " .. stateText, Color3.fromRGB(165, 115, 255))
			systemMsg("[Orbit] Toggled " .. stateText)
			return
		end

		if arg == "mouse" or arg == "cursor" then
			setFollowType("Follow Mouse", true)
			setOrbitState(true, true)
			pushStatus("Cmd !orbit mouse -> Go To Cursor", Color3.fromRGB(120, 220, 255))
			systemMsg("[Orbit] Parts now go straight to your mouse cursor.")

		elseif arg == "sphere" then
			setFollowType("Sphere", true)
			setOrbitState(true, true)
			pushStatus("Cmd !orbit sphere -> Hollow Sphere", Color3.fromRGB(140, 235, 180))
			systemMsg("[Orbit] Hollow sphere mode active.")

		elseif arg == "true" or arg == "on" or arg == "1" then
			setFollowType("Orbit", true)
			orbitTargetMode = "Black Hole"
			local root = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
			local spawnPos = root and (root.Position + root.CFrame.LookVector * 25 + Vector3.new(0, 6, 0)) or Vector3.new(0, 20, 0)
			spawnBlackHole(spawnPos)
			if uiSyncCallbacks.updateDropdownLabel then
				uiSyncCallbacks.updateDropdownLabel("Target: Black Hole")
			end
			if uiSyncCallbacks.refreshSphereAnimVisibility then
				uiSyncCallbacks.refreshSphereAnimVisibility()
			end
			setOrbitState(true, true)
			pushStatus("Cmd !orbit true -> Black Hole", Color3.fromRGB(255, 170, 80))
			systemMsg("[Orbit] Black Hole spawned in front of you!")

		elseif arg == "false" or arg == "off" or arg == "0" then
			setOrbitState(false, true)
			pushStatus("Cmd !orbit false -> OFF", Color3.fromRGB(190, 190, 205))
			systemMsg("[Orbit] Disabled.")

		else
			local target = findPlayer(arg)
			if target then
				if followType == "Follow Mouse" then
					setFollowType("Orbit", true)
				end
				destroyBlackHole()
				orbitTargetMode = target
				if uiSyncCallbacks.updateDropdownLabel then
					uiSyncCallbacks.updateDropdownLabel("Target: " .. target.DisplayName)
				end
				if uiSyncCallbacks.refreshSphereAnimVisibility then
					uiSyncCallbacks.refreshSphereAnimVisibility()
				end
				setOrbitState(true, true)
				pushStatus("Cmd !orbit -> " .. target.DisplayName, Color3.fromRGB(165, 115, 255))
				systemMsg("[Orbit] Now targeting " .. target.DisplayName .. " (@" .. target.Name .. ").")
			else
				pushStatus("Usage: !orbit <true/false/mouse/sphere/player>", Color3.fromRGB(240, 100, 100))
				systemMsg("[Orbit] Usage: !orbit <true/false/mouse/sphere/player>")
			end
		end
	end
end)

-- ==========================================
-- REUSABLE SLIDER HELPER
-- ==========================================
local function createSliderWithInput(parent, labelText, yPos, minVal, maxVal, defaultVal, onChanged)
	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(0.58, 0, 0, 18)
	lbl.Position = UDim2.new(0, 10, 0, yPos)
	lbl.BackgroundTransparency = 1
	lbl.Text = labelText
	lbl.TextColor3 = Color3.fromRGB(210, 210, 220)
	lbl.Font = Enum.Font.GothamSemibold
	lbl.TextSize = 11
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.ZIndex = 3
	lbl.Parent = parent

	local valBox = Instance.new("TextBox")
	valBox.Size = UDim2.new(0, 52, 0, 20)
	valBox.Position = UDim2.new(1, -62, 0, yPos - 1)
	valBox.BackgroundColor3 = Color3.fromRGB(40, 40, 48)
	valBox.Text = tostring(defaultVal)
	valBox.TextColor3 = Color3.fromRGB(255, 255, 255)
	valBox.Font = Enum.Font.GothamBold
	valBox.TextSize = 11
	valBox.ClearTextOnFocus = false
	valBox.ZIndex = 3
	valBox.Parent = parent

	local vbCorner = Instance.new("UICorner")
	vbCorner.CornerRadius = UDim.new(0, 4)
	vbCorner.Parent = valBox

	local track = Instance.new("Frame")
	track.Size = UDim2.new(1, -20, 0, 7)
	track.Position = UDim2.new(0, 10, 0, yPos + 23)
	track.BackgroundColor3 = Color3.fromRGB(45, 45, 55)
	track.BorderSizePixel = 0
	track.ZIndex = 3
	track.Parent = parent

	local trCorner = Instance.new("UICorner")
	trCorner.CornerRadius = UDim.new(1, 0)
	trCorner.Parent = track

	local fill = Instance.new("Frame")
	fill.Size = UDim2.new(math.clamp((defaultVal - minVal) / (maxVal - minVal), 0, 1), 0, 1, 0)
	fill.BackgroundColor3 = Color3.fromRGB(150, 85, 245)
	fill.BorderSizePixel = 0
	fill.ZIndex = 3
	fill.Parent = track

	local flCorner = Instance.new("UICorner")
	flCorner.CornerRadius = UDim.new(1, 0)
	flCorner.Parent = fill

	local knob = Instance.new("TextButton")
	knob.Size = UDim2.new(0, 14, 0, 14)
	knob.AnchorPoint = Vector2.new(0.5, 0.5)
	knob.Position = UDim2.new(math.clamp((defaultVal - minVal) / (maxVal - minVal), 0, 1), 0, 0.5, 0)
	knob.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	knob.Text = ""
	knob.ZIndex = 4
	knob.Parent = track

	local knCorner = Instance.new("UICorner")
	knCorner.CornerRadius = UDim.new(1, 0)
	knCorner.Parent = knob

	local dragging = false

	local function setValue(num, updateText)
		num = math.clamp(num, minVal, maxVal)
		num = math.floor(num * 10 + 0.5) / 10
		local pct = (num - minVal) / (maxVal - minVal)
		fill.Size = UDim2.new(pct, 0, 1, 0)
		knob.Position = UDim2.new(pct, 0, 0.5, 0)
		if updateText then
			valBox.Text = tostring(num)
		end
		onChanged(num)
	end

	local function updateFromMouse(inputPos)
		local relX = math.clamp((inputPos.X - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
		local newVal = minVal + (relX * (maxVal - minVal))
		setValue(newVal, true)
	end

	knob.MouseButton1Down:Connect(function() dragging = true end)
	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = true
			updateFromMouse(input.Position)
		end
	end)

	UserInputService.InputChanged:Connect(function(input)
		if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
			updateFromMouse(input.Position)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = false
		end
	end)

	valBox.FocusLost:Connect(function()
		local parsed = tonumber(valBox.Text)
		if parsed then
			setValue(parsed, true)
		else
			valBox.Text = tostring(defaultVal)
		end
	end)
end

-- ==========================================
-- GUI CREATION
-- ==========================================
pcall(function()
	screenGui = FlingContent -- reuse the existing HEXY tab; no second ScreenGui

	local container = Instance.new("Frame")
	container.Name = "MainContainer"
	container.Size = UDim2.new(0, 285, 0, 850)
	container.Position = UDim2.new(0, 0, 0, 0)
	container.BackgroundTransparency = 1
	container.Active = true
	container.Draggable = true
	container.Parent = FlingContent

	local showUiBtn = Instance.new("TextButton")
	showUiBtn.Name = "ShowUiButton"
	showUiBtn.Size = UDim2.new(0, 90, 0, 30)
	showUiBtn.Position = UDim2.new(0.5, -45, 0, 14)
	showUiBtn.BackgroundColor3 = Color3.fromRGB(32, 32, 40)
	showUiBtn.Text = "Show UI"
	showUiBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	showUiBtn.Font = Enum.Font.GothamBold
	showUiBtn.TextSize = 13
	showUiBtn.Visible = false
	showUiBtn.Parent = FlingContent

	local showCorner = Instance.new("UICorner")
	showCorner.CornerRadius = UDim.new(0, 6)
	showCorner.Parent = showUiBtn

	showUiBtn.MouseButton1Click:Connect(function()
		container.Visible = true
		showUiBtn.Visible = false
		pushStatus("UI shown.", Color3.fromRGB(180, 180, 195))
	end)

	-- ==========================================
	-- LEFT PANEL: FLINGER
	-- ==========================================
	local flingFrame = Instance.new("Frame")
	flingFrame.Name = "SpinFlingerPanel"
	flingFrame.Size = UDim2.new(0, 265, 0, 232)
	flingFrame.Position = UDim2.new(0, 0, 0, 0)
	flingFrame.BackgroundColor3 = Color3.fromRGB(28, 28, 34)
	flingFrame.BorderSizePixel = 0
	flingFrame.Parent = container

	local fCorner = Instance.new("UICorner")
	fCorner.CornerRadius = UDim.new(0, 8)
	fCorner.Parent = flingFrame

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Size = UDim2.new(1, -115, 0, 30)
	titleLabel.Position = UDim2.new(0, 10, 0, 5)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Text = "Flinger"
	titleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	titleLabel.Font = Enum.Font.GothamBold
	titleLabel.TextSize = 15
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.Parent = flingFrame

	local hideBtn = Instance.new("TextButton")
	hideBtn.Size = UDim2.new(0, 44, 0, 24)
	hideBtn.Position = UDim2.new(1, -110, 0, 8)
	hideBtn.BackgroundColor3 = Color3.fromRGB(55, 58, 72)
	hideBtn.Text = "Hide"
	hideBtn.TextColor3 = Color3.fromRGB(235, 235, 245)
	hideBtn.Font = Enum.Font.GothamBold
	hideBtn.TextSize = 11
	hideBtn.Parent = flingFrame

	local hideCorner = Instance.new("UICorner")
	hideCorner.CornerRadius = UDim.new(0, 5)
	hideCorner.Parent = hideBtn

	hideBtn.MouseButton1Click:Connect(function()
		container.Visible = false
		showUiBtn.Visible = true
	end)

	local cmdsToggleBtn = Instance.new("TextButton")
	cmdsToggleBtn.Size = UDim2.new(0, 52, 0, 24)
	cmdsToggleBtn.Position = UDim2.new(1, -60, 0, 8)
	cmdsToggleBtn.BackgroundColor3 = Color3.fromRGB(50, 52, 64)
	cmdsToggleBtn.Text = "Cmds"
	cmdsToggleBtn.TextColor3 = Color3.fromRGB(220, 220, 230)
	cmdsToggleBtn.Font = Enum.Font.GothamBold
	cmdsToggleBtn.TextSize = 12
	cmdsToggleBtn.Parent = flingFrame

	local toggleCorner = Instance.new("UICorner")
	toggleCorner.CornerRadius = UDim.new(0, 5)
	toggleCorner.Parent = cmdsToggleBtn

	local cmdsPanel = Instance.new("Frame")
	cmdsPanel.Name = "CmdsPanel"
	cmdsPanel.Size = UDim2.new(0, 265, 0, 160)
	cmdsPanel.Position = UDim2.new(0, 0, 0, 242)
	cmdsPanel.BackgroundColor3 = Color3.fromRGB(24, 24, 30)
	cmdsPanel.BorderSizePixel = 0
	cmdsPanel.Visible = false
	cmdsPanel.Parent = container

	local panelCorner = Instance.new("UICorner")
	panelCorner.CornerRadius = UDim.new(0, 8)
	panelCorner.Parent = cmdsPanel

	local panelTitle = Instance.new("TextLabel")
	panelTitle.Size = UDim2.new(1, -16, 0, 24)
	panelTitle.Position = UDim2.new(0, 8, 0, 4)
	panelTitle.BackgroundTransparency = 1
	panelTitle.Text = "Command List"
	panelTitle.TextColor3 = Color3.fromRGB(255, 255, 255)
	panelTitle.Font = Enum.Font.GothamBold
	panelTitle.TextSize = 13
	panelTitle.TextXAlignment = Enum.TextXAlignment.Left
	panelTitle.Parent = cmdsPanel

	local cmdsScroll = Instance.new("ScrollingFrame")
	cmdsScroll.Size = UDim2.new(1, -16, 1, -32)
	cmdsScroll.Position = UDim2.new(0, 8, 0, 28)
	cmdsScroll.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
	cmdsScroll.BorderSizePixel = 0
	cmdsScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	cmdsScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	cmdsScroll.ScrollBarThickness = 4
	cmdsScroll.Parent = cmdsPanel

	local scrollCorner = Instance.new("UICorner")
	scrollCorner.CornerRadius = UDim.new(0, 6)
	scrollCorner.Parent = cmdsScroll

	local listLayout = Instance.new("UIListLayout")
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 6)
	listLayout.Parent = cmdsScroll

	local listPadding = Instance.new("UIPadding")
	listPadding.PaddingTop = UDim.new(0, 6)
	listPadding.PaddingLeft = UDim.new(0, 6)
	listPadding.PaddingRight = UDim.new(0, 6)
	listPadding.Parent = cmdsScroll

	for _, item in ipairs(CommandList) do
		local entryFrame = Instance.new("Frame")
		entryFrame.Size = UDim2.new(1, 0, 0, 0)
		entryFrame.AutomaticSize = Enum.AutomaticSize.Y
		entryFrame.BackgroundColor3 = Color3.fromRGB(32, 32, 40)
		entryFrame.BorderSizePixel = 0
		entryFrame.Parent = cmdsScroll

		local entryCorner = Instance.new("UICorner")
		entryCorner.CornerRadius = UDim.new(0, 4)
		entryCorner.Parent = entryFrame

		local entryPad = Instance.new("UIPadding")
		entryPad.PaddingTop = UDim.new(0, 4)
		entryPad.PaddingBottom = UDim.new(0, 4)
		entryPad.PaddingLeft = UDim.new(0, 6)
		entryPad.PaddingRight = UDim.new(0, 6)
		entryPad.Parent = entryFrame

		local entryText = Instance.new("TextLabel")
		entryText.Size = UDim2.new(1, 0, 0, 0)
		entryText.AutomaticSize = Enum.AutomaticSize.Y
		entryText.BackgroundTransparency = 1
		entryText.RichText = true
		entryText.Text = string.format(
			"<b><font color='#FF6B6B'>%s</font></b>\n<font color='#CCCCCC'>%s</font>",
			escapeRichText(item.cmd),
			escapeRichText(item.desc)
		)
		entryText.Font = Enum.Font.Gotham
		entryText.TextSize = 11
		entryText.TextWrapped = true
		entryText.TextXAlignment = Enum.TextXAlignment.Left
		entryText.Parent = entryFrame
	end

	cmdsToggleBtn.MouseButton1Click:Connect(function()
		cmdsPanel.Visible = not cmdsPanel.Visible
		cmdsToggleBtn.BackgroundColor3 = cmdsPanel.Visible and Color3.fromRGB(220, 65, 65) or Color3.fromRGB(50, 52, 64)
	end)

	local flingTypeBtn = Instance.new("TextButton")
	flingTypeBtn.Size = UDim2.new(1, -20, 0, 28)
	flingTypeBtn.Position = UDim2.new(0, 10, 0, 38)
	flingTypeBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 48)
	flingTypeBtn.Text = "Fling Type: Part Fling  ▼"
	flingTypeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	flingTypeBtn.Font = Enum.Font.GothamSemibold
	flingTypeBtn.TextSize = 12
	flingTypeBtn.ZIndex = 6
	flingTypeBtn.Parent = flingFrame

	local ftCorner = Instance.new("UICorner")
	ftCorner.CornerRadius = UDim.new(0, 6)
	ftCorner.Parent = flingTypeBtn

	local registerSeatBtn = Instance.new("TextButton")
	registerSeatBtn.Size = UDim2.new(1, -20, 0, 28)
	registerSeatBtn.Position = UDim2.new(0, 10, 0, 72)
	registerSeatBtn.BackgroundColor3 = Color3.fromRGB(225, 135, 45)
	registerSeatBtn.Text = registeredSeat and ("Seat: " .. registeredSeat.Name .. " (Registered)") or "Register Seat"
	registerSeatBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	registerSeatBtn.Font = Enum.Font.GothamBold
	registerSeatBtn.TextSize = 12
	registerSeatBtn.Visible = false
	registerSeatBtn.ZIndex = 3
	registerSeatBtn.Parent = flingFrame

	local rsCorner = Instance.new("UICorner")
	rsCorner.CornerRadius = UDim.new(0, 6)
	rsCorner.Parent = registerSeatBtn

	uiSyncCallbacks.updateSeatButtonText = function(txt)
		registerSeatBtn.Text = txt
	end

	registerSeatBtn.MouseButton1Click:Connect(beginSeatRegistration)

	-- Rock Smash Controls
	local rockSmashSection = Instance.new("Frame")
	rockSmashSection.Size = UDim2.new(1, -20, 0, 128)
	rockSmashSection.Position = UDim2.new(0, 10, 0, 72)
	rockSmashSection.BackgroundColor3 = Color3.fromRGB(34, 34, 42)
	rockSmashSection.BorderSizePixel = 0
	rockSmashSection.Visible = false
	rockSmashSection.ZIndex = 3
	rockSmashSection.Parent = flingFrame

	local rssCorner = Instance.new("UICorner")
	rssCorner.CornerRadius = UDim.new(0, 6)
	rssCorner.Parent = rockSmashSection

	createSliderWithInput(rockSmashSection, "Rock Size", 6, 2, 35, rockSize, function(val)
		rockSize = val
	end)

	createSliderWithInput(rockSmashSection, "Rock Spin (0 = None)", 46, 0, 25, rockSpin, function(val)
		rockSpin = val
	end)

	local summonRockBtn = Instance.new("TextButton")
	summonRockBtn.Size = UDim2.new(0.62, -10, 0, 26)
	summonRockBtn.Position = UDim2.new(0, 8, 0, 94)
	summonRockBtn.BackgroundColor3 = Color3.fromRGB(225, 125, 55)
	summonRockBtn.Text = "Summon Rock"
	summonRockBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	summonRockBtn.Font = Enum.Font.GothamBold
	summonRockBtn.TextSize = 11
	summonRockBtn.ZIndex = 4
	summonRockBtn.Parent = rockSmashSection

	local srbCorner = Instance.new("UICorner")
	srbCorner.CornerRadius = UDim.new(0, 5)
	srbCorner.Parent = summonRockBtn

	local clearRockBtn = Instance.new("TextButton")
	clearRockBtn.Size = UDim2.new(0.38, -10, 0, 26)
	clearRockBtn.Position = UDim2.new(0.62, 2, 0, 94)
	clearRockBtn.BackgroundColor3 = Color3.fromRGB(165, 55, 55)
	clearRockBtn.Text = "Stop"
	clearRockBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	clearRockBtn.Font = Enum.Font.GothamBold
	clearRockBtn.TextSize = 11
	clearRockBtn.ZIndex = 4
	clearRockBtn.Parent = rockSmashSection

	local crbCorner = Instance.new("UICorner")
	crbCorner.CornerRadius = UDim.new(0, 5)
	crbCorner.Parent = clearRockBtn

	-- Infinite Fling Controls (Part Count + Cast/Stop)
	local infiniteFlingSection = Instance.new("Frame")
	infiniteFlingSection.Size = UDim2.new(1, -20, 0, 86)
	infiniteFlingSection.Position = UDim2.new(0, 10, 0, 72)
	infiniteFlingSection.BackgroundColor3 = Color3.fromRGB(34, 34, 42)
	infiniteFlingSection.BorderSizePixel = 0
	infiniteFlingSection.Visible = false
	infiniteFlingSection.ZIndex = 3
	infiniteFlingSection.Parent = flingFrame

	local ifsCorner = Instance.new("UICorner")
	ifsCorner.CornerRadius = UDim.new(0, 6)
	ifsCorner.Parent = infiniteFlingSection

	local infiniteFlingPartCountLabel = Instance.new("TextLabel")
	infiniteFlingPartCountLabel.Size = UDim2.new(1, -16, 0, 22)
	infiniteFlingPartCountLabel.Position = UDim2.new(0, 8, 0, 8)
	infiniteFlingPartCountLabel.BackgroundTransparency = 1
	infiniteFlingPartCountLabel.Text = "Dome Parts: 0"
	infiniteFlingPartCountLabel.TextColor3 = Color3.fromRGB(190, 135, 255)
	infiniteFlingPartCountLabel.Font = Enum.Font.GothamBold
	infiniteFlingPartCountLabel.TextSize = 12
	infiniteFlingPartCountLabel.TextXAlignment = Enum.TextXAlignment.Left
	infiniteFlingPartCountLabel.ZIndex = 4
	infiniteFlingPartCountLabel.Parent = infiniteFlingSection

	uiSyncCallbacks.updateInfiniteFlingPartCount = function(partCount)
		if infiniteFlingPartCountLabel and infiniteFlingPartCountLabel.Parent then
			infiniteFlingPartCountLabel.Text = string.format("Dome Parts: %d", partCount or 0)
		end
	end

	local castInfiniteFlingBtn = Instance.new("TextButton")
	castInfiniteFlingBtn.Size = UDim2.new(0.62, -10, 0, 28)
	castInfiniteFlingBtn.Position = UDim2.new(0, 8, 0, 44)
	castInfiniteFlingBtn.BackgroundColor3 = Color3.fromRGB(145, 70, 235)
	castInfiniteFlingBtn.Text = "Infinite Fling"
	castInfiniteFlingBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	castInfiniteFlingBtn.Font = Enum.Font.GothamBold
	castInfiniteFlingBtn.TextSize = 11
	castInfiniteFlingBtn.ZIndex = 4
	castInfiniteFlingBtn.Parent = infiniteFlingSection

	local cfbCorner = Instance.new("UICorner")
	cfbCorner.CornerRadius = UDim.new(0, 5)
	cfbCorner.Parent = castInfiniteFlingBtn

	local stopInfiniteFlingBtn = Instance.new("TextButton")
	stopInfiniteFlingBtn.Size = UDim2.new(0.38, -10, 0, 28)
	stopInfiniteFlingBtn.Position = UDim2.new(0.62, 2, 0, 44)
	stopInfiniteFlingBtn.BackgroundColor3 = Color3.fromRGB(165, 55, 55)
	stopInfiniteFlingBtn.Text = "Stop"
	stopInfiniteFlingBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	stopInfiniteFlingBtn.Font = Enum.Font.GothamBold
	stopInfiniteFlingBtn.TextSize = 11
	stopInfiniteFlingBtn.ZIndex = 4
	stopInfiniteFlingBtn.Parent = infiniteFlingSection

	local sfbCorner = Instance.new("UICorner")
	sfbCorner.CornerRadius = UDim.new(0, 5)
	sfbCorner.Parent = stopInfiniteFlingBtn

	castInfiniteFlingBtn.MouseButton1Click:Connect(function()
		startInfiniteFling(uiSyncCallbacks.setStatus)
	end)

	stopInfiniteFlingBtn.MouseButton1Click:Connect(function()
		stopInfiniteFling(false)
	end)

	local nameBox = Instance.new("TextBox")
	nameBox.Size = UDim2.new(1, -20, 0, 32)
	nameBox.Position = UDim2.new(0, 10, 0, 74)
	nameBox.BackgroundColor3 = Color3.fromRGB(40, 40, 48)
	nameBox.PlaceholderText = "Enter username or display name..."
	nameBox.PlaceholderColor3 = Color3.fromRGB(150, 150, 160)
	nameBox.Text = ""
	nameBox.TextColor3 = Color3.fromRGB(255, 255, 255)
	nameBox.Font = Enum.Font.Gotham
	nameBox.TextSize = 13
	nameBox.ClearTextOnFocus = false
	nameBox.ZIndex = 2
	nameBox.Parent = flingFrame

	local boxCorner = Instance.new("UICorner")
	boxCorner.CornerRadius = UDim.new(0, 6)
	boxCorner.Parent = nameBox

	local flingBtn = Instance.new("TextButton")
	flingBtn.Size = UDim2.new(0.62, -13, 0, 32)
	flingBtn.Position = UDim2.new(0, 10, 0, 114)
	flingBtn.BackgroundColor3 = Color3.fromRGB(220, 65, 65)
	flingBtn.Text = "Fling"
	flingBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	flingBtn.Font = Enum.Font.GothamBold
	flingBtn.TextSize = 13
	flingBtn.ZIndex = 2
	flingBtn.Parent = flingFrame

	local btnCorner = Instance.new("UICorner")
	btnCorner.CornerRadius = UDim.new(0, 6)
	btnCorner.Parent = flingBtn

	local resetBtn = Instance.new("TextButton")
	resetBtn.Size = UDim2.new(0.38, -13, 0, 32)
	resetBtn.Position = UDim2.new(0.62, 3, 0, 114)
	resetBtn.BackgroundColor3 = Color3.fromRGB(60, 130, 215)
	resetBtn.Text = "Reset"
	resetBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	resetBtn.Font = Enum.Font.GothamBold
	resetBtn.TextSize = 13
	resetBtn.ZIndex = 2
	resetBtn.Parent = flingFrame

	local resetCorner = Instance.new("UICorner")
	resetCorner.CornerRadius = UDim.new(0, 6)
	resetCorner.Parent = resetBtn

	local statusLabel = Instance.new("TextLabel")
	statusLabel.Size = UDim2.new(1, -20, 0, 24)
	statusLabel.Position = UDim2.new(0, 10, 0, 154)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Text = "Ready."
	statusLabel.TextColor3 = Color3.fromRGB(180, 180, 190)
	statusLabel.Font = Enum.Font.Gotham
	statusLabel.TextSize = 12
	statusLabel.TextTruncate = Enum.TextTruncate.AtEnd
	statusLabel.ZIndex = 2
	statusLabel.Parent = flingFrame

	local flingTypeMenu = Instance.new("Frame")
	flingTypeMenu.Size = UDim2.new(1, -20, 0, 168)
	flingTypeMenu.Position = UDim2.new(0, 10, 0, 68)
	flingTypeMenu.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
	flingTypeMenu.BorderSizePixel = 0
	flingTypeMenu.Visible = false
	flingTypeMenu.ZIndex = 12
	flingTypeMenu.Parent = flingFrame

	local ftmCorner = Instance.new("UICorner")
	ftmCorner.CornerRadius = UDim.new(0, 6)
	ftmCorner.Parent = flingTypeMenu

	local function applyFlingModeLayout(mode)
		flingMode = mode
		flingTypeBtn.Text = "Fling Type: " .. mode .. "  ▼"

		local isVeh = false
		local isRock = (mode == "Rock Smash")
		local isCoffin = (mode == "Sand Coffin")
		local isInfFling = (mode == "Infinite Fling")

		registerSeatBtn.Visible = isVeh
		rockSmashSection.Visible = isRock
		infiniteFlingSection.Visible = isInfFling

		if not isVeh then
			clearSeatPickListeners()
		end
		if not isRock then
			stopRockSmash(true)
		end
		if not isCoffin then
			stopSandCoffin(true)
		end
		if not isInfFling then
			stopInfiniteFling(true)
		end

		flingBtn.Text = isCoffin and "Sand Coffin" or "Fling"

		if isInfFling then
			nameBox.Visible = false
			flingBtn.Visible = false
			resetBtn.Visible = false
			flingFrame.Size = UDim2.new(0, 265, 0, 196)
			cmdsPanel.Position = UDim2.new(0, 0, 0, 204)
			statusLabel.Position = UDim2.new(0, 10, 0, 164)
		elseif isRock then
			nameBox.Visible = false
			flingBtn.Visible = false
			resetBtn.Visible = false
			flingFrame.Size = UDim2.new(0, 265, 0, 236)
			cmdsPanel.Position = UDim2.new(0, 0, 0, 244)
			statusLabel.Position = UDim2.new(0, 10, 0, 206)
		elseif isVeh then
			nameBox.Visible = true
			flingBtn.Visible = true
			resetBtn.Visible = true
			flingFrame.Size = UDim2.new(0, 265, 0, 264)
			cmdsPanel.Position = UDim2.new(0, 0, 0, 272)
			nameBox.Position = UDim2.new(0, 10, 0, 108)
			flingBtn.Position = UDim2.new(0, 10, 0, 148)
			resetBtn.Position = UDim2.new(0.62, 3, 0, 148)
			statusLabel.Position = UDim2.new(0, 10, 0, 188)
		else
			nameBox.Visible = true
			flingBtn.Visible = true
			resetBtn.Visible = true
			flingFrame.Size = UDim2.new(0, 265, 0, 232)
			cmdsPanel.Position = UDim2.new(0, 0, 0, 240)
			nameBox.Position = UDim2.new(0, 10, 0, 74)
			flingBtn.Position = UDim2.new(0, 10, 0, 114)
			resetBtn.Position = UDim2.new(0.62, 3, 0, 114)
			statusLabel.Position = UDim2.new(0, 10, 0, 154)
		end
	end

	local modeOptions = {
		{ text = "  Spin Fling", mode = "Spin Fling", color = Color3.fromRGB(240, 240, 245), bold = false, status = "Fling Type set to Spin Fling." },
		{ text = "  Part Fling (Throw Unanchored)", mode = "Part Fling", color = Color3.fromRGB(120, 220, 255), bold = true, status = "Fling Type set to Part Fling." },
		{ text = "  Rock Smash (Spiral + Throw + Implode)", mode = "Rock Smash", color = Color3.fromRGB(255, 145, 75), bold = true, status = "Fling Type set to Rock Smash." },
		{ text = "  Sand Coffin (Wrap, Rise & Implode)", mode = "Sand Coffin", color = Color3.fromRGB(235, 195, 110), bold = true, status = "Fling Type set to Sand Coffin." },
		{ text = "  Infinite Fling (Dome + Freeze + Fling)", mode = "Infinite Fling", color = Color3.fromRGB(185, 135, 255), bold = true, status = "Fling Type set to Infinite Fling." },
	}

	for idx, opt in ipairs(modeOptions) do
		local optBtn = Instance.new("TextButton")
		optBtn.Size = UDim2.new(1, 0, 0, 28)
		optBtn.Position = UDim2.new(0, 0, 0, (idx - 1) * 28)
		optBtn.BackgroundColor3 = Color3.fromRGB(32, 32, 40)
		optBtn.BorderSizePixel = 0
		optBtn.Text = opt.text
		optBtn.TextColor3 = opt.color
		optBtn.Font = opt.bold and Enum.Font.GothamBold or Enum.Font.Gotham
		optBtn.TextSize = 12
		optBtn.TextXAlignment = Enum.TextXAlignment.Left
		optBtn.ZIndex = 13
		optBtn.Parent = flingTypeMenu

		optBtn.MouseButton1Click:Connect(function()
			flingTypeMenu.Visible = false
			applyFlingModeLayout(opt.mode)
			pushStatus(opt.status, opt.color)
		end)
	end

	flingTypeBtn.MouseButton1Click:Connect(function()
		flingTypeMenu.Visible = not flingTypeMenu.Visible
	end)

	uiSyncCallbacks.setStatus = function(msg, color)
		if statusLabel and statusLabel.Parent then
			statusLabel.Text = msg
			if color then statusLabel.TextColor3 = color end
		end
	end

	summonRockBtn.MouseButton1Click:Connect(function()
		startRockSmash(uiSyncCallbacks.setStatus)
	end)

	clearRockBtn.MouseButton1Click:Connect(function()
		stopRockSmash(false)
	end)

	local function onUiFlingTrigger()
		local target = findPlayer(nameBox.Text)
		if target then
			executeFlingByMode(target, uiSyncCallbacks.setStatus)
		else
			uiSyncCallbacks.setStatus("Player not found.", Color3.fromRGB(240, 100, 100))
		end
	end

	flingBtn.MouseButton1Click:Connect(onUiFlingTrigger)
	resetBtn.MouseButton1Click:Connect(function() refreshCharacter(uiSyncCallbacks.setStatus) end)
	nameBox.FocusLost:Connect(function(enterPressed) if enterPressed then onUiFlingTrigger() end end)

	-- ==========================================
	-- RIGHT PANEL: PART ORBITER, UNIVERSAL ATTRACTION & TP OWNED PART
	-- ==========================================
	local orbitFrame = Instance.new("Frame")
	orbitFrame.Name = "PartOrbiterPanel"
	orbitFrame.Size = UDim2.new(0, 265, 0, 408)
	orbitFrame.Position = UDim2.new(0, 0, 0, 280)
	orbitFrame.BackgroundColor3 = Color3.fromRGB(28, 28, 34)
	orbitFrame.BorderSizePixel = 0
	orbitFrame.Parent = container

	local oCorner = Instance.new("UICorner")
	oCorner.CornerRadius = UDim.new(0, 8)
	oCorner.Parent = orbitFrame

	local orbitTitle = Instance.new("TextLabel")
	orbitTitle.Size = UDim2.new(1, -45, 0, 30)
	orbitTitle.Position = UDim2.new(0, 10, 0, 5)
	orbitTitle.BackgroundTransparency = 1
	orbitTitle.Text = "Part Orbiter"
	orbitTitle.TextColor3 = Color3.fromRGB(255, 255, 255)
	orbitTitle.Font = Enum.Font.GothamBold
	orbitTitle.TextSize = 15
	orbitTitle.TextXAlignment = Enum.TextXAlignment.Left
	orbitTitle.Parent = orbitFrame

	local closeBtn = Instance.new("TextButton")
	closeBtn.Size = UDim2.new(0, 24, 0, 24)
	closeBtn.Position = UDim2.new(1, -32, 0, 8)
	closeBtn.BackgroundColor3 = Color3.fromRGB(190, 55, 55)
	closeBtn.Text = "X"
	closeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	closeBtn.Font = Enum.Font.GothamBold
	closeBtn.TextSize = 12
	closeBtn.Parent = orbitFrame

	local closeCorner = Instance.new("UICorner")
	closeCorner.CornerRadius = UDim.new(0, 5)
	closeCorner.Parent = closeBtn
	closeBtn.MouseButton1Click:Connect(shutdownScript)

	-- Universal Attraction Slider (Works across all modes; independent of Orbit Speed)
	createSliderWithInput(orbitFrame, "Attraction (Pull / Hold)", 38, 1, 80, attraction, function(val)
		attraction = val
	end)

	-- Orbit Speed Slider (Only controls angular orbit/shell movement speed)
	createSliderWithInput(orbitFrame, "Orbit Speed (0 = None)", 82, 0, 25, orbitSpeed, function(val)
		orbitSpeed = val
	end)

	createSliderWithInput(orbitFrame, "Orbit Width (Radius)", 126, 4, 100, orbitRadius, function(val)
		orbitRadius = val
	end)

	local followTypeBtn = Instance.new("TextButton")
	followTypeBtn.Size = UDim2.new(1, -20, 0, 28)
	followTypeBtn.Position = UDim2.new(0, 10, 0, 170)
	followTypeBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 48)
	followTypeBtn.Text = "Follow Type: Orbit  ▼"
	followTypeBtn.TextColor3 = Color3.fromRGB(140, 215, 255)
	followTypeBtn.Font = Enum.Font.GothamBold
	followTypeBtn.TextSize = 12
	followTypeBtn.ZIndex = 6
	followTypeBtn.Parent = orbitFrame

	local ftyCorner = Instance.new("UICorner")
	ftyCorner.CornerRadius = UDim.new(0, 6)
	ftyCorner.Parent = followTypeBtn

	uiSyncCallbacks.updateFollowTypeLabel = function(modeStr)
		followTypeBtn.Text = "Follow Type: " .. modeStr .. "  ▼"
	end

	local followTypeMenu = Instance.new("Frame")
	followTypeMenu.Size = UDim2.new(1, -20, 0, 84)
	followTypeMenu.Position = UDim2.new(0, 10, 0, 200)
	followTypeMenu.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
	followTypeMenu.BorderSizePixel = 0
	followTypeMenu.Visible = false
	followTypeMenu.ZIndex = 14
	followTypeMenu.Parent = orbitFrame

	local ftymCorner = Instance.new("UICorner")
	ftymCorner.CornerRadius = UDim.new(0, 6)
	ftymCorner.Parent = followTypeMenu

	local orbitTypeOpt = Instance.new("TextButton")
	orbitTypeOpt.Size = UDim2.new(1, 0, 0, 28)
	orbitTypeOpt.Position = UDim2.new(0, 0, 0, 0)
	orbitTypeOpt.BackgroundColor3 = Color3.fromRGB(32, 32, 40)
	orbitTypeOpt.BorderSizePixel = 0
	orbitTypeOpt.Text = "  Orbit (Circle Around Target)"
	orbitTypeOpt.TextColor3 = Color3.fromRGB(240, 240, 245)
	orbitTypeOpt.Font = Enum.Font.Gotham
	orbitTypeOpt.TextSize = 12
	orbitTypeOpt.TextXAlignment = Enum.TextXAlignment.Left
	orbitTypeOpt.ZIndex = 15
	orbitTypeOpt.Parent = followTypeMenu

	local mouseTypeOpt = Instance.new("TextButton")
	mouseTypeOpt.Size = UDim2.new(1, 0, 0, 28)
	mouseTypeOpt.Position = UDim2.new(0, 0, 0, 28)
	mouseTypeOpt.BackgroundColor3 = Color3.fromRGB(32, 32, 40)
	mouseTypeOpt.BorderSizePixel = 0
	mouseTypeOpt.Text = "  Follow Mouse (Go To Cursor)"
	mouseTypeOpt.TextColor3 = Color3.fromRGB(120, 220, 255)
	mouseTypeOpt.Font = Enum.Font.GothamBold
	mouseTypeOpt.TextSize = 12
	mouseTypeOpt.TextXAlignment = Enum.TextXAlignment.Left
	mouseTypeOpt.ZIndex = 15
	mouseTypeOpt.Parent = followTypeMenu

	local sphereTypeOpt = Instance.new("TextButton")
	sphereTypeOpt.Size = UDim2.new(1, 0, 0, 28)
	sphereTypeOpt.Position = UDim2.new(0, 0, 0, 56)
	sphereTypeOpt.BackgroundColor3 = Color3.fromRGB(32, 32, 40)
	sphereTypeOpt.BorderSizePixel = 0
	sphereTypeOpt.Text = "  Sphere (Hollow Shell)"
	sphereTypeOpt.TextColor3 = Color3.fromRGB(140, 235, 180)
	sphereTypeOpt.Font = Enum.Font.GothamBold
	sphereTypeOpt.TextSize = 12
	sphereTypeOpt.TextXAlignment = Enum.TextXAlignment.Left
	sphereTypeOpt.ZIndex = 15
	sphereTypeOpt.Parent = followTypeMenu

	followTypeBtn.MouseButton1Click:Connect(function()
		followTypeMenu.Visible = not followTypeMenu.Visible
	end)

	orbitTypeOpt.MouseButton1Click:Connect(function()
		followTypeMenu.Visible = false
		setFollowType("Orbit", false)
		if orbitEnabled then
			setOrbitState(true, false)
		end
	end)

	mouseTypeOpt.MouseButton1Click:Connect(function()
		followTypeMenu.Visible = false
		setFollowType("Follow Mouse", false)
		if orbitEnabled then
			setOrbitState(true, false)
		end
	end)

	sphereTypeOpt.MouseButton1Click:Connect(function()
		followTypeMenu.Visible = false
		setFollowType("Sphere", false)
		if orbitEnabled then
			setOrbitState(true, false)
		end
	end)

	local dropdownBtn = Instance.new("TextButton")
	dropdownBtn.Size = UDim2.new(1, -20, 0, 28)
	dropdownBtn.Position = UDim2.new(0, 10, 0, 204)
	dropdownBtn.BackgroundColor3 = Color3.fromRGB(40, 40, 48)
	dropdownBtn.Text = "Target: Me  ▼"
	dropdownBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	dropdownBtn.Font = Enum.Font.GothamSemibold
	dropdownBtn.TextSize = 12
	dropdownBtn.ZIndex = 5
	dropdownBtn.Parent = orbitFrame

	local ddCorner = Instance.new("UICorner")
	ddCorner.CornerRadius = UDim.new(0, 6)
	ddCorner.Parent = dropdownBtn

	uiSyncCallbacks.updateDropdownLabel = function(txt)
		dropdownBtn.Text = txt .. "  ▼"
	end

	local sphereAnimRow = Instance.new("Frame")
	sphereAnimRow.Size = UDim2.new(1, -20, 0, 26)
	sphereAnimRow.Position = UDim2.new(0, 10, 0, 238)
	sphereAnimRow.BackgroundColor3 = Color3.fromRGB(36, 36, 45)
	sphereAnimRow.BorderSizePixel = 0
	sphereAnimRow.Visible = false
	sphereAnimRow.ZIndex = 3
	sphereAnimRow.Parent = orbitFrame

	local saCorner = Instance.new("UICorner")
	saCorner.CornerRadius = UDim.new(0, 6)
	saCorner.Parent = sphereAnimRow

	local sphereAnimCheckBtn = Instance.new("TextButton")
	sphereAnimCheckBtn.Size = UDim2.new(0, 20, 0, 20)
	sphereAnimCheckBtn.Position = UDim2.new(0, 6, 0.5, -10)
	sphereAnimCheckBtn.BackgroundColor3 = Color3.fromRGB(55, 55, 68)
	sphereAnimCheckBtn.Text = ""
	sphereAnimCheckBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	sphereAnimCheckBtn.Font = Enum.Font.GothamBold
	sphereAnimCheckBtn.TextSize = 13
	sphereAnimCheckBtn.ZIndex = 4
	sphereAnimCheckBtn.Parent = sphereAnimRow

	local sacCorner = Instance.new("UICorner")
	sacCorner.CornerRadius = UDim.new(0, 4)
	sacCorner.Parent = sphereAnimCheckBtn

	local sphereAnimLabel = Instance.new("TextLabel")
	sphereAnimLabel.Size = UDim2.new(1, -34, 1, 0)
	sphereAnimLabel.Position = UDim2.new(0, 32, 0, 0)
	sphereAnimLabel.BackgroundTransparency = 1
	sphereAnimLabel.Text = "Animation (Rise + T-Pose + Ramp Spin)"
	sphereAnimLabel.TextColor3 = Color3.fromRGB(220, 235, 230)
	sphereAnimLabel.Font = Enum.Font.GothamSemibold
	sphereAnimLabel.TextSize = 11
	sphereAnimLabel.TextXAlignment = Enum.TextXAlignment.Left
	sphereAnimLabel.ZIndex = 4
	sphereAnimLabel.Parent = sphereAnimRow

	local orbitToggleBtn = Instance.new("TextButton")
	orbitToggleBtn.Size = UDim2.new(0.62, -13, 0, 32)
	orbitToggleBtn.Position = UDim2.new(0, 10, 0, 242)
	orbitToggleBtn.BackgroundColor3 = Color3.fromRGB(130, 70, 220)
	orbitToggleBtn.Text = "Active: OFF"
	orbitToggleBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	orbitToggleBtn.Font = Enum.Font.GothamBold
	orbitToggleBtn.TextSize = 13
	orbitToggleBtn.ZIndex = 2
	orbitToggleBtn.Parent = orbitFrame

	local otCorner = Instance.new("UICorner")
	otCorner.CornerRadius = UDim.new(0, 6)
	otCorner.Parent = orbitToggleBtn

	local stopOrbitBtn = Instance.new("TextButton")
	stopOrbitBtn.Size = UDim2.new(0.38, -13, 0, 32)
	stopOrbitBtn.Position = UDim2.new(0.62, 3, 0, 242)
	stopOrbitBtn.BackgroundColor3 = Color3.fromRGB(185, 65, 65)
	stopOrbitBtn.Text = "Stop Orbit"
	stopOrbitBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	stopOrbitBtn.Font = Enum.Font.GothamBold
	stopOrbitBtn.TextSize = 12
	stopOrbitBtn.ZIndex = 2
	stopOrbitBtn.Parent = orbitFrame

	local soCorner = Instance.new("UICorner")
	soCorner.CornerRadius = UDim.new(0, 6)
	soCorner.Parent = stopOrbitBtn

	local spawnBhBtn = Instance.new("TextButton")
	spawnBhBtn.Size = UDim2.new(1, -20, 0, 32)
	spawnBhBtn.Position = UDim2.new(0, 10, 0, 280)
	spawnBhBtn.BackgroundColor3 = Color3.fromRGB(45, 45, 56)
	spawnBhBtn.Text = "Spawn Black Hole In Front"
	spawnBhBtn.TextColor3 = Color3.fromRGB(255, 170, 80)
	spawnBhBtn.Font = Enum.Font.GothamBold
	spawnBhBtn.TextSize = 12
	spawnBhBtn.ZIndex = 2
	spawnBhBtn.Parent = orbitFrame

	local sbhCorner = Instance.new("UICorner")
	sbhCorner.CornerRadius = UDim.new(0, 6)
	sbhCorner.Parent = spawnBhBtn

	-- Universal Teleport to Owned Part Button
	local tpOwnedBtn = Instance.new("TextButton")
	tpOwnedBtn.Size = UDim2.new(1, -20, 0, 32)
	tpOwnedBtn.Position = UDim2.new(0, 10, 0, 318)
	tpOwnedBtn.BackgroundColor3 = Color3.fromRGB(42, 72, 92)
	tpOwnedBtn.Text = "TP to Owned Part (Cycle)"
	tpOwnedBtn.TextColor3 = Color3.fromRGB(135, 230, 255)
	tpOwnedBtn.Font = Enum.Font.GothamBold
	tpOwnedBtn.TextSize = 12
	tpOwnedBtn.ZIndex = 2
	tpOwnedBtn.Parent = orbitFrame

	local tpCorner = Instance.new("UICorner")
	tpCorner.CornerRadius = UDim.new(0, 6)
	tpCorner.Parent = tpOwnedBtn

	tpOwnedBtn.MouseButton1Click:Connect(teleportToNextOwnedPart)

	local function refreshSphereAnimVisibility()
		local showAnim = (followType == "Sphere" and orbitTargetMode == "Me")
		sphereAnimRow.Visible = showAnim
		if not showAnim then
			sphereMeAnimation = false
			sphereAnimCheckBtn.Text = ""
			sphereAnimCheckBtn.BackgroundColor3 = Color3.fromRGB(55, 55, 68)
			resetSphereAnimationState()
		end

		if showAnim then
			orbitToggleBtn.Position = UDim2.new(0, 10, 0, 272)
			stopOrbitBtn.Position = UDim2.new(0.62, 3, 0, 272)
			spawnBhBtn.Position = UDim2.new(0, 10, 0, 310)
			tpOwnedBtn.Position = UDim2.new(0, 10, 0, 348)
		else
			orbitToggleBtn.Position = UDim2.new(0, 10, 0, 242)
			stopOrbitBtn.Position = UDim2.new(0.62, 3, 0, 242)
			spawnBhBtn.Position = UDim2.new(0, 10, 0, 280)
			tpOwnedBtn.Position = UDim2.new(0, 10, 0, 318)
		end
	end

	uiSyncCallbacks.refreshSphereAnimVisibility = refreshSphereAnimVisibility

	sphereAnimCheckBtn.MouseButton1Click:Connect(function()
		sphereMeAnimation = not sphereMeAnimation
		sphereAnimCheckBtn.Text = sphereMeAnimation and "✓" or ""
		sphereAnimCheckBtn.BackgroundColor3 = sphereMeAnimation and Color3.fromRGB(65, 195, 115) or Color3.fromRGB(55, 55, 68)
		resetSphereAnimationState()
		pushStatus("Sphere Me Animation: " .. (sphereMeAnimation and "ON" or "OFF"), Color3.fromRGB(140, 235, 180))
	end)

	local dropdownList = Instance.new("ScrollingFrame")
	dropdownList.Size = UDim2.new(1, -20, 0, 105)
	dropdownList.Position = UDim2.new(0, 10, 0, 234)
	dropdownList.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
	dropdownList.BorderSizePixel = 0
	dropdownList.Visible = false
	dropdownList.ZIndex = 10
	dropdownList.CanvasSize = UDim2.new(0, 0, 0, 0)
	dropdownList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	dropdownList.ScrollBarThickness = 4
	dropdownList.Parent = orbitFrame

	local ddlCorner = Instance.new("UICorner")
	ddlCorner.CornerRadius = UDim.new(0, 6)
	ddlCorner.Parent = dropdownList

	local ddlLayout = Instance.new("UIListLayout")
	ddlLayout.SortOrder = Enum.SortOrder.LayoutOrder
	ddlLayout.Parent = dropdownList

	local function rebuildDropdownOptions()
		for _, child in ipairs(dropdownList:GetChildren()) do
			if child:IsA("TextButton") then child:Destroy() end
		end

		local options = {
			{ label = "Me", value = "Me" },
			{ label = "Black Hole (In Front)", value = "Black Hole" },
		}

		for _, plr in ipairs(Players:GetPlayers()) do
			if plr ~= localPlayer then
				table.insert(options, { label = plr.DisplayName .. " (@" .. plr.Name .. ")", value = plr })
			end
		end

		for _, opt in ipairs(options) do
			local optBtn = Instance.new("TextButton")
			optBtn.Size = UDim2.new(1, 0, 0, 26)
			optBtn.BackgroundColor3 = Color3.fromRGB(32, 32, 40)
			optBtn.BorderSizePixel = 0
			optBtn.Text = "  " .. opt.label
			optBtn.TextColor3 = Color3.fromRGB(230, 230, 240)
			optBtn.Font = Enum.Font.Gotham
			optBtn.TextSize = 12
			optBtn.TextXAlignment = Enum.TextXAlignment.Left
			optBtn.ZIndex = 11
			optBtn.Parent = dropdownList

			optBtn.MouseButton1Click:Connect(function()
				orbitTargetMode = opt.value
				dropdownList.Visible = false
				if followType == "Follow Mouse" then
					setFollowType("Orbit", true)
				else
					resetSphereAnimationState()
				end

				if opt.value == "Black Hole" then
					dropdownBtn.Text = "Target: Black Hole  ▼"
					if orbitEnabled then
						local root = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
						local spawnPos = root and (root.Position + root.CFrame.LookVector * 25 + Vector3.new(0, 6, 0)) or Vector3.new(0, 20, 0)
						spawnBlackHole(spawnPos)
					end
				elseif opt.value == "Me" then
					dropdownBtn.Text = "Target: Me  ▼"
					destroyBlackHole()
				else
					dropdownBtn.Text = "Target: " .. opt.value.DisplayName .. "  ▼"
					destroyBlackHole()
				end

				refreshSphereAnimVisibility()
			end)
		end
	end

	dropdownBtn.MouseButton1Click:Connect(function()
		if not dropdownList.Visible then
			rebuildDropdownOptions()
		end
		dropdownList.Visible = not dropdownList.Visible
	end)

	uiSyncCallbacks.updateOrbitToggle = function(isOn)
		orbitToggleBtn.Text = isOn and "Active: ON" or "Active: OFF"
		orbitToggleBtn.BackgroundColor3 = isOn and Color3.fromRGB(65, 195, 115) or Color3.fromRGB(130, 70, 220)
	end

	orbitToggleBtn.MouseButton1Click:Connect(function()
		setOrbitState(not orbitEnabled)
	end)

	stopOrbitBtn.MouseButton1Click:Connect(function()
		stopAllOrbit()
	end)

	spawnBhBtn.MouseButton1Click:Connect(function()
		if followType == "Follow Mouse" then
			setFollowType("Orbit", true)
		else
			resetSphereAnimationState()
		end
		orbitTargetMode = "Black Hole"
		dropdownBtn.Text = "Target: Black Hole  ▼"
		refreshSphereAnimVisibility()
		local root = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
		local spawnPos = root and (root.Position + root.CFrame.LookVector * 25 + Vector3.new(0, 6, 0)) or Vector3.new(0, 20, 0)
		spawnBlackHole(spawnPos)
		if not orbitEnabled then
			setOrbitState(true, true)
		end
		uiSyncCallbacks.setStatus("Black Hole spawned & active! (Noclip ON)", Color3.fromRGB(255, 170, 80))
	end)
end)
