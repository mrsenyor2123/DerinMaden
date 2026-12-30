-- Derin Maden: tüm arayüz koddan kurulur. Değerler oyuncu attribute'larından okunur.
-- Sunucuya sadece id gönderilir; fiyat/miktar asla gönderilmez.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")

local player = Players.LocalPlayer
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local EconomyMath = require(Shared:WaitForChild("EconomyMath"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local BuyRemote = Remotes:WaitForChild("Buy")
local RebirthRemote = Remotes:WaitForChild("Rebirth")
local ClaimRemote = Remotes:WaitForChild("ClaimDaily")
local NotifyRemote = Remotes:WaitForChild("Notify")
local ToSurfaceRemote = Remotes:WaitForChild("ToSurface")

local localNotify = ReplicatedStorage:FindFirstChild("LocalNotify")
if not localNotify then
	localNotify = Instance.new("BindableEvent")
	localNotify.Name = "LocalNotify"
	localNotify.Parent = ReplicatedStorage
end

local fmt = EconomyMath.formatNumber

--------------------------------------------------------------------------------
-- Stil
--------------------------------------------------------------------------------
-- Gotham Heavy: Türkçe harflerin hepsini (ğ ş İ ı) aynı yazı tipinde çizer; FredokaOne çizmiyor.
local FONT = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Heavy)
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)
local GOLD = Color3.fromRGB(255, 212, 71)
local GREEN = Color3.fromRGB(74, 222, 128)
local BLUE = Color3.fromRGB(90, 184, 255)
local PURPLE = Color3.fromRGB(180, 124, 255)
local RED = Color3.fromRGB(255, 107, 107)
local ORANGE = Color3.fromRGB(255, 159, 67)
local TEAL = Color3.fromRGB(45, 212, 191)
local GRAY = Color3.fromRGB(140, 146, 170)
local DARKGREEN = Color3.fromRGB(70, 140, 100)
local PANEL = Color3.fromRGB(44, 48, 84)
local CARD = Color3.fromRGB(62, 67, 112)
local SOFT = Color3.fromRGB(200, 206, 235)
local GRADIENT = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(205, 205, 218))

local function make(class: string, props: { [string]: any }, parent: Instance?): any
	local inst: any = Instance.new(class)
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function tw(inst: Instance, time: number, props: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?): Tween
	local t = TweenService:Create(inst, TweenInfo.new(time, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

-- Yumuşak, degradeli, kalın çerçeveli kutu.
local function box(parent: Instance, color: Color3, pos: UDim2?, size: UDim2?, radius: any?, thick: number?, class: string?): any
	local props: { [string]: any } = {
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Position = pos or UDim2.new(),
		Size = size or UDim2.fromScale(1, 1),
	}
	if class == "TextButton" then
		props.Text = ""
		props.AutoButtonColor = false
	end
	local f = make(class or "Frame", props, parent)
	local r = if typeof(radius) == "UDim" then radius else UDim.new(0, radius or 12)
	make("UICorner", { CornerRadius = r }, f)
	make("UIStroke", { Color = color:Lerp(BLACK, 0.55), Thickness = thick or 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, f)
	make("UIGradient", { Color = GRADIENT, Rotation = 90 }, f)
	return f
end

local function setColor(inst: any, color: Color3)
	inst.BackgroundColor3 = color
	local s = inst:FindFirstChildOfClass("UIStroke")
	if s then
		s.Color = color:Lerp(BLACK, 0.55)
	end
end

local function label(parent: Instance, text: string, color: Color3?, pos: UDim2?, size: UDim2?, maxSize: number?, align: Enum.TextXAlignment?): any
	local l = make("TextLabel", {
		BackgroundTransparency = 1,
		Text = text,
		TextColor3 = color or WHITE,
		FontFace = FONT,
		TextScaled = true,
		TextStrokeTransparency = 0.35,
		TextStrokeColor3 = Color3.fromRGB(20, 20, 40),
		Position = pos or UDim2.new(),
		Size = size or UDim2.fromScale(1, 1),
		TextXAlignment = align or Enum.TextXAlignment.Center,
	}, parent)
	make("UITextSizeConstraint", { MaxTextSize = maxSize or 28, MinTextSize = 6 }, l)
	return l
end

-- Basınca 0.92 -> 1 (Back), üstüne gelince hafif büyüme.
local function juice(btn: GuiButton)
	local sc = make("UIScale", {}, btn)
	btn.MouseEnter:Connect(function()
		tw(sc, 0.15, { Scale = 1.06 })
	end)
	btn.MouseLeave:Connect(function()
		tw(sc, 0.15, { Scale = 1 })
	end)
	btn.MouseButton1Down:Connect(function()
		sc.Scale = 0.92
	end)
	btn.MouseButton1Up:Connect(function()
		tw(sc, 0.22, { Scale = 1.06 }, Enum.EasingStyle.Back)
	end)
end

local function A(name: string, default: any): any
	local v = player:GetAttribute(name)
	if v == nil then
		return default
	end
	return v
end

local function multText(m: number): string
	return string.format("x%g", math.floor(m * 100 + 0.5) / 100)
end

local function ownedSet(attr: string): { [string]: boolean }
	local set = {}
	local ok, list = pcall(HttpService.JSONDecode, HttpService, A(attr, "[]"))
	if ok and type(list) == "table" then
		for _, id in list do
			set[tostring(id)] = true
		end
	end
	return set
end

--------------------------------------------------------------------------------
-- Ekran
--------------------------------------------------------------------------------
local gui = make("ScreenGui", {
	Name = "HUD",
	ResetOnSpawn = false,
	IgnoreGuiInset = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, player:WaitForChild("PlayerGui"))

-- Sol orta dikey sütun -------------------------------------------------------
local stats = make("Frame", {
	BackgroundTransparency = 1,
	Position = UDim2.fromScale(0.01, 0.1),
	Size = UDim2.fromScale(0.2, 0.42),
}, gui)
make("UIListLayout", { Padding = UDim.new(0.03, 0), SortOrder = Enum.SortOrder.LayoutOrder }, stats)

local coinRow = box(stats, GOLD, nil, UDim2.fromScale(1, 0.22))
coinRow.LayoutOrder = 1
label(coinRow, "💰", WHITE, UDim2.fromScale(0.03, 0.08), UDim2.fromScale(0.2, 0.84), 40)
local coinLabel = label(coinRow, "0", WHITE, UDim2.fromScale(0.25, 0.08), UDim2.fromScale(0.7, 0.84), 34)

local bagRow = box(stats, BLUE, nil, UDim2.fromScale(1, 0.3))
bagRow.LayoutOrder = 2
local bagTop = label(bagRow, "🎒 Çanta", WHITE, UDim2.fromScale(0.05, 0.05), UDim2.fromScale(0.9, 0.42), 26)
local bagBack = box(bagRow, Color3.fromRGB(30, 32, 56), UDim2.fromScale(0.05, 0.54), UDim2.fromScale(0.9, 0.36), UDim.new(0.5, 0), 2)
local bagFill = make("Frame", { BackgroundColor3 = GREEN, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1) }, bagBack)
make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, bagFill)
local bagCount = label(bagBack, "0/0", WHITE, nil, nil, 22)
bagCount.ZIndex = 3

local incomeRow = box(stats, TEAL, nil, UDim2.fromScale(1, 0.18))
incomeRow.LayoutOrder = 3
local incomeLabel = label(incomeRow, "📈 0/sn", WHITE, UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.8), 26)

local rebirthRow = box(stats, PURPLE, nil, UDim2.fromScale(1, 0.18))
rebirthRow.LayoutOrder = 4
local rebirthLabel = label(rebirthRow, "🔄 Rebirth 0 · x1", WHITE, UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.8), 26)

-- Sol sütunun hemen altında tek sıra 4 yuvarlak buton ------------------------
-- Tek sıra: telefonda sol alttaki yürüme çubuğunun (thumbstick) alanına inmesin.
local grid = make("Frame", {
	BackgroundTransparency = 1,
	Position = UDim2.fromScale(0.01, 0.53),
	Size = UDim2.fromScale(1, 0.12),
}, gui)
make("UIAspectRatioConstraint", { AspectRatio = 5.26, DominantAxis = Enum.DominantAxis.Height }, grid)
make("UISizeConstraint", { MinSize = Vector2.new(236, 44), MaxSize = Vector2.new(497, 94) }, grid)
make("UIGridLayout", {
	CellSize = UDim2.fromScale(0.19, 1),
	CellPadding = UDim2.fromScale(0.0125, 0),
	SortOrder = Enum.SortOrder.LayoutOrder,
}, grid)

local function circleButton(order: number, icon: string, text: string, color: Color3): any
	local b = box(grid, color, nil, nil, UDim.new(0.5, 0), 3, "TextButton")
	b.LayoutOrder = order
	label(b, icon, WHITE, UDim2.fromScale(0.15, 0.08), UDim2.fromScale(0.7, 0.52), 40)
	label(b, text, WHITE, UDim2.fromScale(0.08, 0.62), UDim2.fromScale(0.84, 0.28), 18)
	juice(b)
	return b
end

local shopBtn = circleButton(1, "🛒", "Mağaza", BLUE)
local rebirthBtn = circleButton(2, "🔄", "Rebirth", PURPLE)
local dailyBtn = circleButton(3, "🎁", "Günlük", GOLD)
local robuxBtn = circleButton(4, "💎", "Robux", TEAL)
local collBtn = circleButton(5, "📖", "Koleksiyon", ORANGE)

local dot = box(dailyBtn, RED, UDim2.fromScale(0.85, 0.15), UDim2.fromScale(0.3, 0.3), UDim.new(0.5, 0), 2)
dot.AnchorPoint = Vector2.new(0.5, 0.5)
dot.ZIndex = 5
dot.Visible = false
label(dot, "!", WHITE, nil, nil, 20).ZIndex = 6
TweenService:Create(dot, TweenInfo.new(0.35, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
	Position = UDim2.fromScale(0.85, 0.02),
}):Play()

-- Sağ sütun: derinlik, sayaç, Son Maden, Oto-Kazma, Yüzeye Çık alt alta dizilir.
-- Tek liste düzeni: her ekran oranında üst üste binmez; görünmeyen öğe yer kaplamaz.
local rightStack = make("Frame", {
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromScale(0.99, 0.26),
	Size = UDim2.fromScale(0.17, 0.66),
}, gui)
-- Basık/geniş ekranda sütun daralır, böylece alttaki düğmeler ekrandan taşmaz
make("UIAspectRatioConstraint", { AspectRatio = 0.5 }, rightStack)
make("UIListLayout", {
	Padding = UDim.new(0, 6),
	SortOrder = Enum.SortOrder.LayoutOrder,
	HorizontalAlignment = Enum.HorizontalAlignment.Right,
}, rightStack)
local function stackButton(order: number, color: Color3): any
	local b = box(rightStack, color, nil, UDim2.fromScale(0.8, 1), 14, 3, "TextButton")
	b.LayoutOrder = order
	make("UIAspectRatioConstraint", { AspectRatio = 2.6 }, b)
	return b
end

-- "Yüzeye Çık" (sadece madenin içindeyken görünür)
local surfaceBtn = stackButton(5, ORANGE)
label(surfaceBtn, "⬆ Yüzeye Çık", WHITE, UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.8), 24)
surfaceBtn.Visible = false
juice(surfaceBtn)
surfaceBtn.Activated:Connect(function()
	ToSurfaceRemote:FireServer()
end)
-- Çanta dolunca dikkat çeken nabız + ipucu (aşağıdaki yanıp sönme döngüsü kullanır)
local surfPulse = make("UIScale", {}, surfaceBtn)
local surfHint = label(surfaceBtn, "Çanta dolu!\nSatmak için yüzeye dön", GOLD, UDim2.fromScale(-1.35, 0), UDim2.fromScale(1.3, 1), 22, Enum.TextXAlignment.Right)
surfHint.Visible = false

-- Oto-Kazma butonu (sağ kenar, Yüzeye Çık'ın hemen üstü)
local AUTO_UNLOCK: number = (Config :: any).AUTO_MINE_UNLOCK or 250
local autoBtn = stackButton(4, GRAY)
local autoTop = label(autoBtn, "Oto-Kazma", SOFT, UDim2.fromScale(0.05, 0.04), UDim2.fromScale(0.9, 0.36), 16)
local autoState = label(autoBtn, "🔒 " .. AUTO_UNLOCK .. " blok", WHITE, UDim2.fromScale(0.05, 0.4), UDim2.fromScale(0.9, 0.42), 24)
local autoBarBack = make("Frame", { BackgroundColor3 = Color3.fromRGB(30, 32, 56), BorderSizePixel = 0, Position = UDim2.fromScale(0.08, 0.84), Size = UDim2.fromScale(0.84, 0.1) }, autoBtn)
make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, autoBarBack)
local autoFill = make("Frame", { BackgroundColor3 = GOLD, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1) }, autoBarBack)
make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, autoFill)
juice(autoBtn)

-- Sağ üst: derinlik + maden yenileme sayacı ---------------------------------
local depthBox = box(rightStack, Color3.fromRGB(86, 96, 150), nil, UDim2.fromScale(1, 1), 12, 2.5)
depthBox.LayoutOrder = 1
make("UIAspectRatioConstraint", { AspectRatio = 3.6 }, depthBox)
local depthLabel = label(depthBox, "Yüzey", WHITE, UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.8), 24)

local resetLabel = label(rightStack, "⏳ Yenileme: 00:00", SOFT, nil, UDim2.new(1, 0, 0, 18), 16, Enum.TextXAlignment.Right)
resetLabel.LayoutOrder = 2
resetLabel.Visible = false

-- Sol alt: görev takipçisi + Son Maden kartı (etkileşimsiz; yürüme çubuğunu engellemez) --
local leftCol = make("Frame", {
	BackgroundTransparency = 1,
	Position = UDim2.fromScale(0.01, 0.665),
	Size = UDim2.fromScale(0.2, 0.3),
}, gui)
make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, leftCol)

local function leftCard(order: number, color: Color3): any
	local c = box(leftCol, color, nil, UDim2.fromScale(1, 1), 12, 2)
	c.LayoutOrder = order
	make("UIAspectRatioConstraint", { AspectRatio = 3.1 }, c)
	make("UISizeConstraint", { MinSize = Vector2.new(165, 0) }, c)
	return c
end

-- Görev kartı
local questCard = leftCard(1, CARD)
local questScale = make("UIScale", {}, questCard)
local questText = label(questCard, "", WHITE, UDim2.fromScale(0.04, 0.06), UDim2.fromScale(0.92, 0.3), 20, Enum.TextXAlignment.Left)
local questBack = box(questCard, Color3.fromRGB(30, 32, 56), UDim2.fromScale(0.04, 0.42), UDim2.fromScale(0.92, 0.28), UDim.new(0.5, 0), 2)
local questFill = make("Frame", { BackgroundColor3 = ORANGE, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1) }, questBack)
make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, questFill)
local questBarText = label(questBack, "", WHITE, nil, nil, 18)
questBarText.ZIndex = 3
local questReward = label(questCard, "", GOLD, UDim2.fromScale(0.04, 0.74), UDim2.fromScale(0.92, 0.2), 16, Enum.TextXAlignment.Left)
questCard.Visible = false

-- Son Maden kartı
local RARITY_COLOR: { [string]: Color3 } = {
	["Sıradan"] = GRAY, ["Orta"] = GREEN, ["Nadir"] = BLUE, ["Çok Nadir"] = PURPLE, ["Efsanevi"] = ORANGE,
}
local RARITY_RANK: { [string]: number } = { ["Sıradan"] = 1, ["Orta"] = 2, ["Nadir"] = 3, ["Çok Nadir"] = 4, ["Efsanevi"] = 5 }

-- Son Maden kartı sağ sütunda, derinlik kutusunun altında: sol taraf küçük ekranda taşmasın
local oreCard = box(rightStack, CARD, nil, UDim2.fromScale(1, 1), 12, 2)
oreCard.LayoutOrder = 3
make("UIAspectRatioConstraint", { AspectRatio = 3.1 }, oreCard)
make("UISizeConstraint", { MinSize = Vector2.new(150, 0) }, oreCard)
local oreScale = make("UIScale", {}, oreCard)
local oreSw = box(oreCard, GRAY, UDim2.fromScale(0.04, 0.14), UDim2.fromScale(1, 0.72), 10, 2)
make("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Height }, oreSw)
local oreGem = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.42, 0.42),
	Rotation = 45, BackgroundColor3 = WHITE, BackgroundTransparency = 0.55, BorderSizePixel = 0,
}, oreSw)
make("UICorner", { CornerRadius = UDim.new(0, 4) }, oreGem)
local oreName = label(oreCard, "Son Maden", WHITE, UDim2.fromScale(0.31, 0.06), UDim2.fromScale(0.66, 0.32), 24, Enum.TextXAlignment.Left)
local oreRarity = label(oreCard, "Henüz maden yok", GRAY, UDim2.fromScale(0.31, 0.4), UDim2.fromScale(0.36, 0.22), 16, Enum.TextXAlignment.Left)
local oreValue = label(oreCard, "", GREEN, UDim2.fromScale(0.6, 0.38), UDim2.fromScale(0.37, 0.26), 20, Enum.TextXAlignment.Right)
local oreBag = label(oreCard, "Çanta değeri: 0", SOFT, UDim2.fromScale(0.31, 0.68), UDim2.fromScale(0.66, 0.24), 16, Enum.TextXAlignment.Left)

-- Ekran kenarı parıltısı (nadir cevher kırınca)
local edge = make("CanvasGroup", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 60, GroupTransparency = 1 }, gui)
local edgeParts: { any } = {}
for _, d in {
	{ UDim2.fromScale(0, 0), UDim2.fromScale(1, 0.14), 90 },
	{ UDim2.fromScale(0, 0.86), UDim2.fromScale(1, 0.14), -90 },
	{ UDim2.fromScale(0, 0), UDim2.fromScale(0.08, 1), 0 },
	{ UDim2.fromScale(0.92, 0), UDim2.fromScale(0.08, 1), 180 },
} do
	local f = make("Frame", { BackgroundColor3 = WHITE, BorderSizePixel = 0, Position = d[1], Size = d[2] }, edge)
	make("UIGradient", {
		Rotation = d[3],
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) }),
	}, f)
	table.insert(edgeParts, f)
end
local function edgeFlash(color: Color3)
	for _, f in edgeParts do
		f.BackgroundColor3 = color
	end
	edge.GroupTransparency = 0.1
	tw(edge, 0.8, { GroupTransparency = 1 })
end

-- Katman geçiş afişi (üst orta)
local banner = make("CanvasGroup", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.fromScale(0.5, -0.3),
	Size = UDim2.fromScale(0.44, 1),
	BackgroundColor3 = PANEL,
	BorderSizePixel = 0,
	ZIndex = 80,
	Visible = false,
}, gui)
make("UIAspectRatioConstraint", { AspectRatio = 5.2 }, banner)
make("UISizeConstraint", { MinSize = Vector2.new(300, 0) }, banner)
make("UICorner", { CornerRadius = UDim.new(0, 16) }, banner)
make("UIStroke", { Color = GOLD, Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, banner)
make("UIGradient", { Color = GRADIENT, Rotation = 90 }, banner)
local bannerTitle = label(banner, "", GOLD, UDim2.fromScale(0.04, 0.06), UDim2.fromScale(0.92, 0.54), 56)
local bannerSub = label(banner, "", WHITE, UDim2.fromScale(0.04, 0.62), UDim2.fromScale(0.92, 0.28), 26)

local TR_UP: { [string]: string } = { ["ç"] = "Ç", ["ğ"] = "Ğ", ["ı"] = "I", ["i"] = "İ", ["ö"] = "Ö", ["ş"] = "Ş", ["ü"] = "Ü" }
local function trUpper(s: string): string
	return (string.gsub(s, utf8.charpattern, function(c)
		return TR_UP[c] or string.upper(c)
	end))
end

local bannerSeq = 0
local function showBanner(idx: number)
	local layer = Config.layers[idx]
	if not layer then
		return
	end
	local ids: { string } = {}
	for _, o in layer.outcomes do
		if Config.ores[o.id] then
			table.insert(ids, o.id)
		end
	end
	table.sort(ids, function(a, b)
		return Config.ores[a].value > Config.ores[b].value
	end)
	bannerSeq += 1
	local mySeq = bannerSeq
	bannerTitle.Text = trUpper(layer.name)
	if #ids >= 2 then
		bannerSub.Text = Config.ores[ids[1]].name .. " ve " .. Config.ores[ids[2]].name .. " burada!"
	elseif #ids == 1 then
		bannerSub.Text = Config.ores[ids[1]].name .. " burada!"
	else
		bannerSub.Text = ""
	end
	banner.BackgroundColor3 = layer.ambient:Lerp(BLACK, 0.4)
	banner.Position = UDim2.fromScale(0.5, -0.3)
	banner.Visible = true
	tw(banner, 0.45, { Position = UDim2.fromScale(0.5, 0.11) }, Enum.EasingStyle.Back)
	task.delay(2.5, function()
		if mySeq ~= bannerSeq then
			return
		end
		tw(banner, 0.35, { Position = UDim2.fromScale(0.5, -0.3) }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
		task.delay(0.4, function()
			if mySeq == bannerSeq then
				banner.Visible = false
			end
		end)
	end)
end

--------------------------------------------------------------------------------
-- Paneller (aynı anda tek panel)
--------------------------------------------------------------------------------
local current: any = nil

local function setOpen(p: any, on: boolean)
	if on then
		if current and current ~= p then
			local old = current
			current = nil
			old.open = false
			tw(old.scale, 0.15, { Scale = 0.9 })
			tw(old.group, 0.15, { GroupTransparency = 1 })
			task.delay(0.16, function()
				if not old.open then
					old.group.Visible = false
				end
			end)
		end
		current = p
		p.open = true
		p.group.Visible = true
		p.scale.Scale = 0.8
		p.group.GroupTransparency = 1
		p.update()
		tw(p.scale, 0.28, { Scale = 1 }, Enum.EasingStyle.Back)
		tw(p.group, 0.2, { GroupTransparency = 0 })
	else
		if current == p then
			current = nil
		end
		p.open = false
		tw(p.scale, 0.15, { Scale = 0.9 })
		tw(p.group, 0.15, { GroupTransparency = 1 })
		task.delay(0.16, function()
			if not p.open then
				p.group.Visible = false
			end
		end)
	end
end

local function newPanel(title: string, accent: Color3, w: number, h: number): any
	local g = make("CanvasGroup", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(w, h),
		BackgroundColor3 = PANEL,
		BorderSizePixel = 0,
		Visible = false,
		GroupTransparency = 1,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(0, 16) }, g)
	make("UIStroke", { Color = Color3.fromRGB(20, 22, 44), Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, g)
	local sc = make("UIScale", {}, g)

	local header = make("Frame", { BackgroundColor3 = accent, BorderSizePixel = 0, Size = UDim2.fromScale(1, 0.13) }, g)
	make("UIGradient", { Color = GRADIENT, Rotation = 90 }, header)
	label(header, title, WHITE, UDim2.fromScale(0.03, 0.1), UDim2.fromScale(0.75, 0.8), 34, Enum.TextXAlignment.Left)

	local close = box(header, RED, UDim2.fromScale(0.985, 0.5), UDim2.fromScale(1, 0.8), 10, 2.5, "TextButton")
	close.AnchorPoint = Vector2.new(1, 0.5)
	make("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Height }, close)
	make("UISizeConstraint", { MinSize = Vector2.new(40, 40) }, close)
	label(close, "X", WHITE, UDim2.fromScale(0.15, 0.1), UDim2.fromScale(0.7, 0.8), 28)
	juice(close)

	local body = make("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.fromScale(0.02, 0.15),
		Size = UDim2.fromScale(0.96, 0.83),
	}, g)

	local p = { group = g, scale = sc, body = body, open = false, update = function() end }
	close.Activated:Connect(function()
		setOpen(p, false)
	end)
	return p
end

local function toggle(p: any)
	setOpen(p, not p.open)
end

local function makeList(parent: Instance, pos: UDim2, size: UDim2): any
	local s = make("ScrollingFrame", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Position = pos,
		Size = size,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}, parent)
	make("UIListLayout", {
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
	}, s)
	return s
end

-- Kart: sol ikon, başlık + alt metin, sağda durum butonu.
local function makeCard(parent: Instance, order: number, icon: string, iconColor: Color3, onClick: () -> ()): any
	local c: any = { locked = false }
	c.frame = box(parent, CARD, nil, UDim2.fromScale(0.97, 1), 12, 2)
	c.frame.LayoutOrder = order
	make("UIAspectRatioConstraint", { AspectRatio = 6 }, c.frame)

	local sw = box(c.frame, iconColor, UDim2.fromScale(0.02, 0.1), UDim2.fromScale(1, 0.8), 10, 2)
	make("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Height }, sw)
	label(sw, icon, WHITE, UDim2.fromScale(0.1, 0.1), UDim2.fromScale(0.8, 0.8), 36)

	c.title = label(c.frame, "", WHITE, UDim2.fromScale(0.17, 0.06), UDim2.fromScale(0.46, 0.46), 26, Enum.TextXAlignment.Left)
	c.sub = label(c.frame, "", SOFT, UDim2.fromScale(0.17, 0.54), UDim2.fromScale(0.46, 0.38), 18, Enum.TextXAlignment.Left)
	c.btn = box(c.frame, GREEN, UDim2.fromScale(0.65, 0.12), UDim2.fromScale(0.33, 0.76), 12, 2.5, "TextButton")
	c.btnLabel = label(c.btn, "", WHITE, UDim2.fromScale(0.05, 0.06), UDim2.fromScale(0.9, 0.88), 22)
	juice(c.btn)
	c.btn.Activated:Connect(function()
		if not c.locked then
			onClick()
		end
	end)
	function c.setBtn(text: string, color: Color3, locked: boolean?)
		c.btnLabel.Text = text
		setColor(c.btn, color)
		c.locked = locked == true
	end
	return c
end

--------------------------------------------------------------------------------
-- Mağaza paneli
--------------------------------------------------------------------------------
local shop = newPanel("🛒 Mağaza", BLUE, 0.64, 0.8)
local shopCards: { any } = {}
local tabNames = { "Kazmalar", "Çantalar", "Yükseltmeler" }
local tabButtons: { any } = {}
local tabLists: { any } = {}

local function switchTab(i: number)
	for idx, b in tabButtons do
		setColor(b, if idx == i then BLUE else GRAY)
		tabLists[idx].Visible = idx == i
	end
end

for i, name in tabNames do
	local b = box(shop.body, GRAY, UDim2.fromScale((i - 1) * 0.335, 0), UDim2.fromScale(0.32, 0.1), 10, 2.5, "TextButton")
	label(b, name, WHITE, UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.8), 24)
	juice(b)
	b.Activated:Connect(function()
		switchTab(i)
	end)
	tabButtons[i] = b
	tabLists[i] = makeList(shop.body, UDim2.fromScale(0, 0.12), UDim2.fromScale(1, 0.88))
end

for i, id in Config.pickaxeOrder do
	local cfg = Config.pickaxes[id]
	local card
	card = makeCard(tabLists[1], i, "⛏", cfg.color, function()
		BuyRemote:FireServer("Pickaxe", id) -- sunucu sahipse kuşandırır
	end)
	card.title.Text = cfg.name
	card.sub.Text = string.format("Güç %d · Hız %.1f vuruş/sn", cfg.power, 1 / cfg.cooldown)
	function card.update(ctx: any)
		if ctx.pick == id then
			card.setBtn("Kuşanıldı", DARKGREEN, true)
		elseif ctx.ownedP[id] then
			card.setBtn("Sahipsin — Kuşan", BLUE)
		elseif ctx.coins >= cfg.price then
			card.setBtn("Satın Al\n💰 " .. fmt(cfg.price), GREEN)
		else
			card.setBtn("Satın Al\n💰 " .. fmt(cfg.price), GRAY)
		end
	end
	table.insert(shopCards, card)
end

for i, id in Config.backpackOrder do
	local cfg = Config.backpacks[id]
	local card = makeCard(tabLists[2], i, "🎒", Color3.fromRGB(190, 130, 80), function()
		BuyRemote:FireServer("Backpack", id)
	end)
	card.title.Text = cfg.name
	function card.update(ctx: any)
		if ctx.mega then
			card.sub.Text = "Kapasite: " .. fmt(cfg.capacity * 3) .. " (x3)"
		else
			card.sub.Text = "Kapasite: " .. fmt(cfg.capacity)
		end
		if ctx.bag == id then
			card.setBtn("Kuşanıldı", DARKGREEN, true)
		elseif ctx.ownedB[id] then
			card.setBtn("Sahipsin — Kuşan", BLUE)
		elseif ctx.coins >= cfg.price then
			card.setBtn("Satın Al\n💰 " .. fmt(cfg.price), GREEN)
		else
			card.setBtn("Satın Al\n💰 " .. fmt(cfg.price), GRAY)
		end
	end
	table.insert(shopCards, card)
end

local upgradeOrder = { "Drill", "SellBonus" }
local upgradeIcons = { Drill = "⚙", SellBonus = "📈" }
for i, id in upgradeOrder do
	local cfg = Config.upgrades[id]
	local card = makeCard(tabLists[3], i, upgradeIcons[id], ORANGE, function()
		BuyRemote:FireServer("Upgrade", id)
	end)
	card.sub.Text = cfg.desc
	function card.update(ctx: any)
		local lvl = A("Lvl" .. id, 0)
		card.title.Text = string.format("%s  Sv. %d/%d", cfg.name, lvl, cfg.maxLevel)
		if lvl >= cfg.maxLevel then
			card.setBtn("MAKS", DARKGREEN, true)
		else
			local price = EconomyMath.levelCost(cfg.baseCost, cfg.costGrowth, lvl)
			card.setBtn("Yükselt\n💰 " .. fmt(price), if ctx.coins >= price then GREEN else GRAY)
		end
	end
	table.insert(shopCards, card)
end

shop.update = function()
	local ctx = {
		coins = A("Coins", 0),
		pick = A("Pickaxe", ""),
		bag = A("Backpack", ""),
		ownedP = ownedSet("OwnedPickaxes"),
		ownedB = ownedSet("OwnedBackpacks"),
		mega = A("PassMegaBag", false) == true,
	}
	for _, c in shopCards do
		c.update(ctx)
	end
end
switchTab(1)

--------------------------------------------------------------------------------
-- Rebirth paneli
--------------------------------------------------------------------------------
local rebirth = newPanel("🔄 Rebirth", PURPLE, 0.56, 0.74)
local rbReq = label(rebirth.body, "", GOLD, UDim2.fromScale(0.03, 0.02), UDim2.fromScale(0.94, 0.13), 30)
local rbMult = label(rebirth.body, "", WHITE, UDim2.fromScale(0.03, 0.17), UDim2.fromScale(0.94, 0.13), 30)
local rbBarBack = box(rebirth.body, Color3.fromRGB(30, 32, 56), UDim2.fromScale(0.05, 0.33), UDim2.fromScale(0.9, 0.12), UDim.new(0.5, 0), 2.5)
local rbFill = make("Frame", { BackgroundColor3 = PURPLE, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1) }, rbBarBack)
make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, rbFill)
local rbBarText = label(rbBarBack, "", WHITE, nil, nil, 22)
rbBarText.ZIndex = 3
label(
	rebirth.body,
	"Sıfırlanır: para, kazma, çanta, yükseltmeler\nKalıcı: çarpan",
	SOFT,
	UDim2.fromScale(0.03, 0.49),
	UDim2.fromScale(0.94, 0.22),
	22
)
local rbBtn = box(rebirth.body, GRAY, UDim2.fromScale(0.25, 0.75), UDim2.fromScale(0.5, 0.2), 14, 3, "TextButton")
local rbBtnLabel = label(rbBtn, "Rebirth Yap", WHITE, UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.8), 30)
juice(rbBtn)
local rbCan = false
rbBtn.Activated:Connect(function()
	if rbCan then
		RebirthRemote:FireServer()
	end
end)
rebirth.update = function()
	local n = A("Rebirths", 0)
	local coins = A("Coins", 0)
	local r = Config.rebirth
	local req = EconomyMath.rebirthRequirement(r.baseRequirement, r.requirementGrowth, n)
	local cur = EconomyMath.rebirthMultiplier(r.multiplierPerRebirth, n)
	local nxt = EconomyMath.rebirthMultiplier(r.multiplierPerRebirth, n + 1)
	rbReq.Text = "Gereken: 💰 " .. fmt(req)
	rbMult.Text = multText(cur) .. "  →  " .. multText(nxt)
	local ratio = math.clamp(coins / req, 0, 1)
	tw(rbFill, 0.2, { Size = UDim2.fromScale(ratio, 1) })
	rbBarText.Text = fmt(coins) .. " / " .. fmt(req)
	rbCan = coins >= req
	setColor(rbBtn, if rbCan then PURPLE else GRAY)
end

--------------------------------------------------------------------------------
-- Günlük ödül paneli
--------------------------------------------------------------------------------
local daily = newPanel("🎁 Günlük Ödül", GOLD, 0.66, 0.62)
local dayTiles: { any } = {}
for d = 1, Config.daily.maxStreak do
	local t = box(daily.body, CARD, UDim2.fromScale(0.004 + (d - 1) * 0.1425, 0.03), UDim2.fromScale(0.135, 0.42), 10, 2.5)
	label(t, "Gün " .. d, WHITE, UDim2.fromScale(0.05, 0.05), UDim2.fromScale(0.9, 0.25), 20)
	local rw = label(t, "", GOLD, UDim2.fromScale(0.05, 0.34), UDim2.fromScale(0.9, 0.3), 20)
	local ck = label(t, "✓", WHITE, UDim2.fromScale(0.05, 0.68), UDim2.fromScale(0.9, 0.28), 24)
	ck.Visible = false
	dayTiles[d] = { frame = t, reward = rw, check = ck }
end
local dailyInfo = label(daily.body, "", WHITE, UDim2.fromScale(0.05, 0.52), UDim2.fromScale(0.9, 0.16), 26)
local dailyBtn2 = box(daily.body, GRAY, UDim2.fromScale(0.3, 0.72), UDim2.fromScale(0.4, 0.22), 14, 3, "TextButton")
local dailyBtnLabel = label(dailyBtn2, "Al", WHITE, UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.8), 30)
juice(dailyBtn2)
local dailyCan = false
dailyBtn2.Activated:Connect(function()
	if dailyCan then
		ClaimRemote:FireServer()
	end
end)
daily.update = function()
	local streak = A("DailyStreak", 0)
	local ready = A("DailyReady", false) == true
	local maxS = Config.daily.maxStreak
	local mult = 1 + A("Rebirths", 0)
	local done = streak % maxS
	if streak > 0 and done == 0 then
		done = maxS -- seri tamamlandı; sıradaki ödül yeniden 1. gün
	end
	local nextDay = streak % maxS + 1
	for d, t in dayTiles do
		t.reward.Text = "💰" .. fmt(Config.daily.baseCoins * d * mult)
		t.check.Visible = d <= done
		setColor(t.frame, if d <= done then DARKGREEN elseif ready and d == nextDay then ORANGE else CARD)
	end
	local reward = Config.daily.baseCoins * nextDay * mult
	if ready then
		dailyInfo.Text = "Bugünkü ödül: 💰 " .. fmt(reward)
		dailyBtnLabel.Text = "Al"
	else
		dailyInfo.Text = "Seri: " .. streak .. " gün"
		dailyBtnLabel.Text = "Sonra gel"
	end
	dailyCan = ready
	setColor(dailyBtn2, if ready then GREEN else GRAY)
end

--------------------------------------------------------------------------------
-- Robux mağazası paneli
--------------------------------------------------------------------------------
local robux = newPanel("💎 Robux Mağazası", TEAL, 0.64, 0.8)
local robuxList = makeList(robux.body, UDim2.new(), UDim2.fromScale(1, 1))
local robuxCards: { any } = {}

local function header(text: string, order: number)
	local h = label(robuxList, text, GOLD, nil, UDim2.fromScale(0.97, 1), 22, Enum.TextXAlignment.Left)
	h.LayoutOrder = order
	make("UIAspectRatioConstraint", { AspectRatio = 14 }, h)
end

header("Game Pass'ler", 0)
local passOrder = { "Double", "VIP", "AutoSell", "MegaBag" }
for i, key in passOrder do
	local cfg = Config.passes[key]
	local card = makeCard(robuxList, i, "⭐", GOLD, function()
		if A(cfg.attr, false) ~= true and cfg.id ~= 0 then
			pcall(MarketplaceService.PromptGamePassPurchase, MarketplaceService, player, cfg.id)
		end
	end)
	card.title.Text = cfg.name
	card.sub.Text = cfg.desc
	function card.update()
		if A(cfg.attr, false) == true then
			card.setBtn("Sahipsin ✓", DARKGREEN, true)
		elseif cfg.id == 0 then
			card.setBtn("Yakında", GRAY, true)
		else
			card.setBtn("Satın Al", ORANGE)
		end
	end
	table.insert(robuxCards, card)
end

header("Para Paketleri", 10)
for i, cfg in Config.products do
	local card = makeCard(robuxList, 10 + i, "💰", GREEN, function()
		if cfg.id ~= 0 then
			pcall(MarketplaceService.PromptProductPurchase, MarketplaceService, player, cfg.id)
		end
	end)
	card.title.Text = cfg.name
	function card.update()
		card.sub.Text = "💰 " .. fmt(cfg.coins * (1 + A("Rebirths", 0)))
		if cfg.id == 0 then
			card.setBtn("Yakında", GRAY, true)
		else
			card.setBtn("Satın Al", ORANGE)
		end
	end
	table.insert(robuxCards, card)
end
robux.update = function()
	for _, c in robuxCards do
		c.update()
	end
end

--------------------------------------------------------------------------------
-- Koleksiyon paneli
--------------------------------------------------------------------------------
local collection = newPanel("📖 Koleksiyon", ORANGE, 0.64, 0.8)
local collHead = label(collection.body, "", GOLD, UDim2.fromScale(0.02, 0.005), UDim2.fromScale(0.96, 0.095), 28)
local collList = makeList(collection.body, UDim2.fromScale(0, 0.12), UDim2.fromScale(1, 0.88))

-- Her cevher hangi katmanlarda çıkıyor (Config.layers outcomes'tan)
local oreLayers: { [string]: { string } } = {}
for _, l in Config.layers do
	for _, o in l.outcomes do
		oreLayers[o.id] = oreLayers[o.id] or {}
		table.insert(oreLayers[o.id], l.name)
	end
end
local function layerText(id: string): string
	local l = oreLayers[id]
	if not l or #l == 0 then
		return "?"
	end
	return if #l > 1 then l[1] .. " +" .. (#l - 1) else l[1]
end

local collIds: { string } = {}
for id in Config.ores do
	table.insert(collIds, id)
end
table.sort(collIds, function(a, b)
	local va, vb = Config.ores[a].value, Config.ores[b].value
	if va ~= vb then
		return va < vb
	end
	return a < b
end)

local collRows: { any } = {}
local UNKNOWN = Color3.fromRGB(30, 32, 56)
for i, id in collIds do
	local ore = Config.ores[id]
	local f = box(collList, CARD, nil, UDim2.fromScale(0.97, 1), 12, 2)
	f.LayoutOrder = i
	make("UIAspectRatioConstraint", { AspectRatio = 6.2 }, f)
	local sw = box(f, ore.color, UDim2.fromScale(0.02, 0.1), UDim2.fromScale(1, 0.8), 10, 2)
	make("UIAspectRatioConstraint", { AspectRatio = 1, DominantAxis = Enum.DominantAxis.Height }, sw)
	local q = label(sw, "?", SOFT, UDim2.fromScale(0.1, 0.1), UDim2.fromScale(0.8, 0.8), 40)
	local nm = label(f, "", WHITE, UDim2.fromScale(0.17, 0.05), UDim2.fromScale(0.52, 0.45), 26, Enum.TextXAlignment.Left)
	local sub = label(f, "", SOFT, UDim2.fromScale(0.17, 0.52), UDim2.fromScale(0.52, 0.38), 18, Enum.TextXAlignment.Left)
	local pill = box(f, GRAY, UDim2.fromScale(0.72, 0.2), UDim2.fromScale(0.26, 0.6), 12, 2)
	local pillText = label(pill, "", WHITE, UDim2.fromScale(0.05, 0.1), UDim2.fromScale(0.9, 0.8), 20)
	collRows[i] = { id = id, ore = ore, frame = f, sw = sw, q = q, nm = nm, sub = sub, pill = pill, pillText = pillText }
end

collection.update = function()
	local found = ownedSet("Discovered")
	local n = 0
	for _, r in collRows do
		local ok = found[r.id] == true
		if ok then
			n += 1
		end
		setColor(r.sw, if ok then r.ore.color else UNKNOWN)
		r.q.Visible = not ok
		r.nm.Text = if ok then r.ore.name else "???"
		if ok then
			r.sub.Text = "💰 " .. fmt(r.ore.value) .. " · " .. layerText(r.id)
			r.pillText.Text = r.ore.rarity
			setColor(r.pill, RARITY_COLOR[r.ore.rarity] or GRAY)
		else
			r.sub.Text = "Katman: " .. layerText(r.id)
			r.pillText.Text = "???"
			setColor(r.pill, UNKNOWN)
		end
		setColor(r.frame, if ok then CARD else Color3.fromRGB(46, 50, 88))
	end
	local per: number = (Config :: any).INDEX_BONUS_PER_ORE or 2
	collHead.Text = string.format("Keşif: %d/%d — Satış bonusu +%%%d", n, #collRows, n * per)
end

shopBtn.Activated:Connect(function()
	toggle(shop)
end)
collBtn.Activated:Connect(function()
	toggle(collection)
end)
rebirthBtn.Activated:Connect(function()
	toggle(rebirth)
end)
dailyBtn.Activated:Connect(function()
	toggle(daily)
end)
robuxBtn.Activated:Connect(function()
	toggle(robux)
end)

--------------------------------------------------------------------------------
-- Bildirimler (en fazla 3)
--------------------------------------------------------------------------------
local toastHolder = make("Frame", {
	BackgroundTransparency = 1,
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.fromScale(0.5, 0.02),
	Size = UDim2.fromScale(0.36, 0.3),
	ZIndex = 90,
}, gui)
make("UIListLayout", {
	Padding = UDim.new(0, 6),
	SortOrder = Enum.SortOrder.LayoutOrder,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
}, toastHolder)

local toasts: { Instance } = {}
local toastSeq = 0

local function toast(text: string, kind: string?)
	while #toasts >= 3 do
		local old = table.remove(toasts, 1)
		if old then
			old:Destroy()
		end
	end
	local color = if kind == "good" then GREEN elseif kind == "bad" then RED else BLUE
	toastSeq += 1
	local cell = make("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), LayoutOrder = toastSeq }, toastHolder)
	make("UIAspectRatioConstraint", { AspectRatio = 7 }, cell)
	local inner = make("CanvasGroup", {
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromScale(0, -1.6),
	}, cell)
	make("UICorner", { CornerRadius = UDim.new(0, 12) }, inner)
	make("UIStroke", { Color = color:Lerp(BLACK, 0.55), Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, inner)
	make("UIGradient", { Color = GRADIENT, Rotation = 90 }, inner)
	label(inner, text, WHITE, UDim2.fromScale(0.04, 0.12), UDim2.fromScale(0.92, 0.76), 24)
	tw(inner, 0.3, { Position = UDim2.new() }, Enum.EasingStyle.Back)
	table.insert(toasts, cell)
	task.delay(2.5, function()
		if not cell.Parent then
			return
		end
		tw(inner, 0.25, { GroupTransparency = 1, Position = UDim2.fromScale(0, -0.6) })
		task.wait(0.27)
		local idx = table.find(toasts, cell)
		if idx then
			table.remove(toasts, idx)
		end
		cell:Destroy()
	end)
end

NotifyRemote.OnClientEvent:Connect(toast)
localNotify.Event:Connect(toast)

--------------------------------------------------------------------------------
-- Güncelleme
--------------------------------------------------------------------------------
local coinValue = make("NumberValue", {}, nil)
coinValue.Changed:Connect(function(v: number)
	coinLabel.Text = fmt(math.floor(v + 0.5))
end)
local lastCoins: number? = nil
local wasLoaded = false
local coinTween: Tween? = nil

local function popup(delta: number)
	local p = label(coinRow, "+" .. fmt(delta), GREEN, UDim2.fromScale(0.5, 0), UDim2.fromScale(0.7, 0.8), 28)
	p.AnchorPoint = Vector2.new(0.5, 1)
	p.ZIndex = 10
	tw(p, 0.9, { Position = UDim2.fromScale(0.5, -0.9), TextTransparency = 1, TextStrokeTransparency = 1 })
	task.delay(1, function()
		p:Destroy()
	end)
end

local bagFull = false

local function updateStats()
	local coins = A("Coins", 0)
	local loaded = A("DataLoaded", false) == true
	if lastCoins == nil or not wasLoaded or not loaded then
		coinValue.Value = coins
	elseif coins ~= lastCoins then
		if coinTween then
			coinTween:Cancel()
		end
		coinTween = tw(coinValue, 0.4, { Value = coins })
		if coins > lastCoins then
			popup(coins - lastCoins)
		end
	end
	lastCoins = coins
	wasLoaded = loaded

	local count = A("BagCount", 0)
	local cap = math.max(A("Capacity", 0), 0)
	bagCount.Text = fmt(count) .. "/" .. fmt(cap)
	tw(bagFill, 0.15, { Size = UDim2.fromScale(if cap > 0 then math.clamp(count / cap, 0, 1) else 0, 1) })
	bagFull = cap > 0 and count >= cap
	bagFill.BackgroundColor3 = if bagFull then RED else GREEN
	bagTop.Text = if bagFull then "DOLU! Satış alanına git" else "🎒 Çanta"

	incomeLabel.Text = "📈 " .. fmt(A("IncomePerSec", 0)) .. "/sn"
	rebirthLabel.Text = "🔄 Rebirth " .. A("Rebirths", 0) .. " · " .. multText(A("Multiplier", 1))
end

-- Çanta dolunca kırmızı yanıp sönme
task.spawn(function()
	local on = false
	local wasFull = false
	while true do
		task.wait(0.4)
		if bagFull then
			wasFull = true
			on = not on
			setColor(bagRow, if on then RED else BLUE)
			setColor(surfaceBtn, if on then GOLD else ORANGE)
			tw(surfPulse, 0.2, { Scale = if on then 1.1 else 1 })
			surfHint.Visible = true
		elseif wasFull then
			wasFull = false
			on = false
			setColor(bagRow, BLUE)
			setColor(surfaceBtn, ORANGE)
			tw(surfPulse, 0.2, { Scale = 1 })
			surfHint.Visible = false
		end
	end
end)

local loading = make("Frame", {
	BackgroundColor3 = Color3.fromRGB(20, 22, 44),
	BackgroundTransparency = 0.3,
	BorderSizePixel = 0,
	Size = UDim2.fromScale(1, 1),
	ZIndex = 100,
	Active = true,
}, gui)
local loadingText = label(loading, "Verilerin yükleniyor...", WHITE, UDim2.fromScale(0.3, 0.45), UDim2.fromScale(0.4, 0.1), 36)
loadingText.ZIndex = 101

-- Son Maden kartı -----------------------------------------------------------
local lastMined: number? = nil
local lastOreKey = ""
local oreLoadedPrev = false

local function updateOreCard()
	local id = A("LastOre", "")
	local ore = Config.ores[id]
	local mined = A("MinedTotal", 0)
	local val = A("LastOreValue", 0)
	local loaded = A("DataLoaded", false) == true
	if ore then
		local rc = RARITY_COLOR[ore.rarity] or GRAY
		oreName.Text = ore.name
		oreRarity.Text = ore.rarity
		oreRarity.TextColor3 = rc
		oreValue.Text = "+" .. fmt(val) .. " 💰"
		setColor(oreSw, ore.color)
		oreGem.BackgroundTransparency = if ore.glow then 0.35 else 0.6
	else
		oreName.Text = "Son Maden"
		oreRarity.Text = "Henüz maden yok"
		oreRarity.TextColor3 = GRAY
		oreValue.Text = ""
		setColor(oreSw, GRAY)
	end
	oreBag.Text = "Çanta değeri: " .. fmt(A("BagValue", 0))

	local key = id .. ":" .. val
	if loaded and oreLoadedPrev and lastMined ~= nil and (mined ~= lastMined or key ~= lastOreKey) and ore then
		oreScale.Scale = 1.12
		tw(oreScale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
		if (RARITY_RANK[ore.rarity] or 1) >= 3 then
			edgeFlash(ore.color)
		end
	end
	lastMined = mined
	lastOreKey = key
	oreLoadedPrev = loaded
end

-- Görev takipçisi -----------------------------------------------------------
local lastQuestIdx: number? = nil
local lastQuestText = ""
local lastQuestReward = 0
local questLoadedPrev = false

local function celebrateQuest(reward: number)
	questScale.Scale = 1.15
	tw(questScale, 0.4, { Scale = 1 }, Enum.EasingStyle.Back)
	local ov = box(questCard, GREEN, UDim2.new(), UDim2.fromScale(1, 1), 12, 2)
	ov.ZIndex = 20
	local ovl = label(ov, "✓ GÖREV TAMAM!" .. (if reward > 0 then "  +" .. fmt(reward) .. " 💰" else ""), WHITE, UDim2.fromScale(0.05, 0.15), UDim2.fromScale(0.9, 0.7), 24)
	ovl.ZIndex = 21
	for i = 1, 10 do
		local c = make("Frame", {
			BackgroundColor3 = ({ GOLD, GREEN, BLUE, PURPLE, ORANGE })[i % 5 + 1],
			BorderSizePixel = 0,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(8, 8),
			Rotation = math.random(0, 90),
			ZIndex = 22,
		}, questCard)
		tw(c, 0.8, {
			Position = UDim2.fromScale(0.5 + (math.random() - 0.5) * 1.2, 0.5 - math.random() * 0.9),
			BackgroundTransparency = 1,
			Rotation = math.random(-200, 200),
		})
		task.delay(0.85, function()
			c:Destroy()
		end)
	end
	task.delay(1.4, function()
		tw(ov, 0.25, { BackgroundTransparency = 1 })
		tw(ovl, 0.25, { TextTransparency = 1, TextStrokeTransparency = 1 })
		task.delay(0.3, function()
			ov:Destroy()
		end)
	end)
end

local function updateQuest()
	local text = A("QuestText", "")
	local idx = A("QuestIndex", 0)
	local loaded = A("DataLoaded", false) == true
	questCard.Visible = text ~= ""
	if text ~= "" then
		local prog = A("QuestProgress", 0)
		local target = math.max(A("QuestTarget", 1), 1)
		local reward = A("QuestReward", 0)
		questText.Text = "🎯 " .. text
		questReward.Text = "Ödül: 💰 " .. fmt(reward)
		questBarText.Text = fmt(math.min(prog, target)) .. "/" .. fmt(target)
		tw(questFill, 0.25, { Size = UDim2.fromScale(math.clamp(prog / target, 0, 1), 1) })
		if loaded and questLoadedPrev and lastQuestIdx ~= nil and idx > lastQuestIdx and lastQuestText ~= "" then
			celebrateQuest(lastQuestReward)
		end
		lastQuestReward = reward
	end
	lastQuestIdx = idx
	lastQuestText = text
	questLoadedPrev = loaded
end

-- Oto-Kazma butonu ----------------------------------------------------------
local autoLocked = true
local function updateAuto()
	local unlocked = A("AutoMineUnlocked", false) == true
	local mined = A("MinedTotal", 0)
	autoLocked = not unlocked
	if unlocked then
		local on = A("AutoMineOn", false) == true
		autoTop.Text = "Oto-Kazma"
		autoState.Text = if on then "AÇIK" else "KAPALI"
		autoBarBack.Visible = false
		setColor(autoBtn, if on then GREEN else BLUE)
	else
		autoTop.Text = fmt(math.min(mined, AUTO_UNLOCK)) .. "/" .. fmt(AUTO_UNLOCK)
		autoState.Text = "🔒 " .. AUTO_UNLOCK .. " blok"
		autoBarBack.Visible = true
		tw(autoFill, 0.2, { Size = UDim2.fromScale(math.clamp(mined / AUTO_UNLOCK, 0, 1), 1) })
		setColor(autoBtn, GRAY)
	end
end
autoBtn.Activated:Connect(function()
	if autoLocked then
		toast("Oto-Kazma için " .. AUTO_UNLOCK .. " blok kazmalısın", "bad")
	else
		player:SetAttribute("AutoMineOn", A("AutoMineOn", false) ~= true)
	end
end)

local function updateAll()
	updateStats()
	updateOreCard()
	updateQuest()
	updateAuto()
	loading.Visible = A("DataLoaded", false) ~= true
	dot.Visible = A("DailyReady", false) == true
	if current then
		current.update()
	end
end

local ATTRS = {
	"Coins", "Rebirths", "Pickaxe", "Backpack", "Capacity", "BagCount", "LvlDrill", "LvlSellBonus",
	"IncomePerSec", "Multiplier", "DailyReady", "DailyStreak", "OwnedPickaxes", "OwnedBackpacks",
	"PassDouble", "PassVIP", "PassAutoSell", "PassMegaBag", "DataLoaded",
	"MinedTotal", "LastOre", "LastOreValue", "BagValue", "MaxDepth", "Discovered", "AutoMineUnlocked", "AutoMineOn",
	"QuestIndex", "QuestText", "QuestProgress", "QuestTarget", "QuestReward",
}
local dirty = true
for _, name in ATTRS do
	player:GetAttributeChangedSignal(name):Connect(function()
		dirty = true
	end)
end

-- Derinlik ve "Yüzeye Çık" görünürlüğü
local prevLayerIdx = 0
local shownLayers: { [number]: boolean } = {}
local function layerIndex(d: number): number
	for i, l in Config.layers do
		if d >= l.from and d <= l.to then
			return i
		end
	end
	return #Config.layers
end

local function updateDepth()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local y = root.Position.Y
	if y < Config.MINE_TOP_Y then
		local d = math.floor((Config.MINE_TOP_Y - y) / Config.BLOCK) + 1
		depthLabel.Text = string.format("Derinlik %d · %s", d, Config.layerForDepth(d).name)
		local idx = layerIndex(d)
		if idx > prevLayerIdx and not shownLayers[idx] and A("DataLoaded", false) == true then
			shownLayers[idx] = true
			showBanner(idx)
		end
		prevLayerIdx = idx
	else
		depthLabel.Text = "Yüzey"
		prevLayerIdx = 0
	end
	surfaceBtn.Visible = y < Config.MINE_TOP_Y - 2
end

-- Maden yenileme sayacı: sunucu değeri + yerel saniye azaltma
local resetIn: number? = nil
local function updateReset()
	if resetIn == nil then
		resetLabel.Visible = false
		return
	end
	local s = math.max(math.floor(resetIn), 0)
	resetLabel.Text = string.format("⏳ Yenileme: %02d:%02d", s // 60, s % 60)
	resetLabel.Visible = true
end

task.spawn(function()
	local mine = workspace:WaitForChild("Mine")
	local function read()
		local v = mine:GetAttribute("ResetIn")
		resetIn = if type(v) == "number" then v else nil
		updateReset()
	end
	mine:GetAttributeChangedSignal("ResetIn"):Connect(read)
	read()
	while true do
		task.wait(1)
		if resetIn then
			resetIn = math.max(resetIn - 1, 0)
			updateReset()
		end
	end
end)

local depthAcc = 0
RunService.Heartbeat:Connect(function(dt)
	if dirty then
		dirty = false
		updateAll()
	end
	depthAcc += dt
	if depthAcc >= 0.2 then
		depthAcc = 0
		updateDepth()
	end
end)
