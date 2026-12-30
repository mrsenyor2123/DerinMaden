-- Derin Maden ana sunucu: oturumlar, ekonomi, kazma, satış, mağaza, rebirth, günlük ödül, arsalar, Robux.
-- Kural: istemci sadece id gönderir; fiyat/miktar daima sunucuda hesaplanır.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local MarketplaceService = game:GetService("MarketplaceService")
local HttpService = game:GetService("HttpService")

local Config = require(ReplicatedStorage.Shared.Config)
local EconomyMath = require(ReplicatedStorage.Shared.EconomyMath)
local Data = require(ServerScriptService.Server.Data)
local Mine = require(ServerScriptService.Server.Mine)

-- Remotes
local Remotes = ReplicatedStorage:FindFirstChild("Remotes") or Instance.new("Folder")
Remotes.Name = "Remotes"
Remotes.Parent = ReplicatedStorage
local function remote(name: string): RemoteEvent
	local r = Remotes:FindFirstChild(name) :: RemoteEvent?
	if not r then
		r = Instance.new("RemoteEvent")
		r.Name = name
		r.Parent = Remotes
	end
	return r :: RemoteEvent
end
local RMine, RBuy, RRebirth, RDaily = remote("Mine"), remote("Buy"), remote("Rebirth"), remote("ClaimDaily")
local REffect, RNotify, RSurface = remote("Effect"), remote("Notify"), remote("ToSurface")

type Session = {
	coins: number,
	earned: number,
	carry: number,
	rebirths: number,
	levels: { [string]: number },
	pickaxe: string,
	backpack: string,
	ownedPickaxes: { string },
	ownedBackpacks: { string },
	bag: { [string]: number },
	bagCount: number,
	daily: { last: number, streak: number },
	receipts: { string },
	passes: { [string]: boolean },
	canSave: boolean,
	lastHit: number,
	lastDropNotice: number,
	lastBuy: number,
	plot: Model?,
	mined: number,
	sold: number,
	maxDepth: number,
	discovered: { string },
	lastOre: string,
	quest: number,
	questBase: number,
}
local sessions: { [Player]: Session } = {}

local function notify(player: Player, text: string, kind: string)
	RNotify:FireClient(player, text, kind)
end

local function multiplier(s: Session): number
	local m = EconomyMath.rebirthMultiplier(Config.rebirth.multiplierPerRebirth, s.rebirths)
	if s.passes.Double then m *= 2 end
	if s.passes.VIP then m *= 1.25 end
	return m
end

local function incomePerSecond(s: Session): number
	return (s.levels.Drill or 0) * Config.upgrades.Drill.incomePerLevel * multiplier(s)
end

local function capacity(s: Session): number
	local c = Config.backpacks[s.backpack].capacity
	if s.passes.MegaBag then c *= 3 end
	return c
end

local function contains(list: { string }, v: string): boolean
	return table.find(list, v) ~= nil
end

-- satış çarpanı: Satış Ustalığı + koleksiyon (keşfedilen her cevher) toplanarak
local function sellBonus(s: Session): number
	return 1 + (s.levels.SellBonus or 0) * Config.upgrades.SellBonus.percentPerLevel / 100
		+ #s.discovered * Config.INDEX_BONUS_PER_ORE / 100
end

local function oreValue(s: Session, oreId: string): number
	return math.max(1, math.floor(Config.ores[oreId].value * sellBonus(s) * multiplier(s)))
end

local function bagValue(s: Session): number
	local total = 0
	for oreId, n in s.bag do
		total += Config.ores[oreId].value * n
	end
	return math.floor(total * sellBonus(s) * multiplier(s))
end

local function pushBag(player: Player, s: Session)
	player:SetAttribute("BagCount", s.bagCount)
	player:SetAttribute("BagJson", HttpService:JSONEncode(s.bag))
	player:SetAttribute("BagValue", bagValue(s))
end

local function pushStats(player: Player, s: Session)
	player:SetAttribute("MinedTotal", s.mined)
	player:SetAttribute("MaxDepth", s.maxDepth)
	player:SetAttribute("Discovered", HttpService:JSONEncode(s.discovered))
	player:SetAttribute("LastOre", s.lastOre)
	player:SetAttribute("LastOreValue", if s.lastOre ~= "" then oreValue(s, s.lastOre) else 0)
	player:SetAttribute("AutoMineUnlocked", s.mined >= Config.AUTO_MINE_UNLOCK)
	pushBag(player, s)
end

local function questProgress(s: Session, q: any): number
	local k = q.kind
	if k == "mine" then return s.mined - (if q.rel then s.questBase else 0)
	elseif k == "sell" then return s.sold
	elseif k == "depth" then return s.maxDepth
	elseif k == "ore" then return if contains(s.discovered, q.ore) then 1 else 0
	elseif k == "pickaxe" then return if contains(s.ownedPickaxes, q.pickaxe) then 1 else 0
	elseif k == "backpack" then return if contains(s.ownedBackpacks, q.backpack) then 1 else 0
	elseif k == "earn" then return s.coins
	elseif k == "drill" then return s.levels.Drill or 0
	end
	return 0
end

local function pushQuest(player: Player, s: Session)
	local q = Config.questAt(s.quest)
	player:SetAttribute("QuestIndex", s.quest)
	player:SetAttribute("QuestText", q.text)
	player:SetAttribute("QuestProgress", math.min(questProgress(s, q), q.target))
	player:SetAttribute("QuestTarget", q.target)
	player:SetAttribute("QuestReward", q.reward * (1 + s.rebirths))
end

------------------------------------------------------------------ durum yayını
local function pushState(player: Player)
	local s = sessions[player]
	if not s then return end
	player:SetAttribute("Coins", s.coins)
	player:SetAttribute("Rebirths", s.rebirths)
	player:SetAttribute("Pickaxe", s.pickaxe)
	player:SetAttribute("Backpack", s.backpack)
	player:SetAttribute("Capacity", capacity(s))
	player:SetAttribute("LvlDrill", s.levels.Drill or 0)
	player:SetAttribute("LvlSellBonus", s.levels.SellBonus or 0)
	player:SetAttribute("IncomePerSec", incomePerSecond(s))
	player:SetAttribute("Multiplier", multiplier(s))
	player:SetAttribute("OwnedPickaxes", HttpService:JSONEncode(s.ownedPickaxes))
	player:SetAttribute("OwnedBackpacks", HttpService:JSONEncode(s.ownedBackpacks))
	local since = os.time() - s.daily.last
	player:SetAttribute("DailyReady", since >= Config.daily.cooldownHours * 3600)
	player:SetAttribute("DailyStreak", s.daily.streak)
	for id, pass in Config.passes do
		player:SetAttribute(pass.attr, s.passes[id] == true)
	end
	pushStats(player, s)
	pushQuest(player, s)
	local ls = player:FindFirstChild("leaderstats")
	if ls then
		(ls:FindFirstChild("Para") :: NumberValue).Value = s.coins;
		(ls:FindFirstChild("Rebirth") :: IntValue).Value = s.rebirths
	end
end

------------------------------------------------------------------ görevler
-- Ölçüt sağlandıysa ödülü verir ve sıradakine geçer (birden fazla görev aynı anda bitebilir).
local function updateQuests(player: Player, s: Session)
	local rewarded = false
	for _ = 1, 30 do
		local q = Config.questAt(s.quest)
		if questProgress(s, q) < q.target then break end
		local reward = q.reward * (1 + s.rebirths)
		s.coins += reward
		s.earned += reward
		-- döngü görevi: fazlalık bir sonrakine devreder; liste bitince taban = o ana kadarki toplam
		if q.rel then s.questBase += q.target elseif s.quest == #Config.quests then s.questBase = s.mined end
		s.quest += 1
		rewarded = true
		notify(player, "Görev tamam! +" .. EconomyMath.formatNumber(reward) .. " para", "good")
	end
	if rewarded then pushState(player) else pushQuest(player, s) end
end

------------------------------------------------------------------ kazma aracı
local function giveTool(player: Player)
	local s = sessions[player]
	if not s then return end
	local pick = Config.pickaxes[s.pickaxe]
	for _, container in { player:FindFirstChild("Backpack"), player.Character, player:FindFirstChild("StarterGear") } do
		if container then
			local old = container:FindFirstChild("Kazma")
			if old then old:Destroy() end
		end
	end
	local tool = Instance.new("Tool")
	tool.Name = "Kazma"
	tool.ToolTip = pick.name
	tool.CanBeDropped = false
	tool:SetAttribute("Power", pick.power)
	tool:SetAttribute("Cooldown", pick.cooldown)
	tool.Grip = CFrame.new(0, -1.1, 0)
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.35, 3.4, 0.35)
	handle.Material = Enum.Material.Wood
	handle.Color = Color3.fromRGB(120, 82, 52)
	handle.CanCollide = false
	handle.Massless = true
	handle.Parent = tool
	local head = Instance.new("Part")
	head.Name = "Head"
	head.Size = Vector3.new(0.45, 0.5, 2.8)
	head.Material = if s.pickaxe == "Lava" or s.pickaxe == "Crystal" then Enum.Material.Neon else Enum.Material.Metal
	head.Color = pick.color
	head.CanCollide = false
	head.Massless = true
	head.CFrame = handle.CFrame * CFrame.new(0, 1.5, 0)
	local weld = Instance.new("WeldConstraint")
	weld.Part0, weld.Part1 = handle, head
	weld.Parent = head
	head.Parent = tool
	-- fener: derin katmanlarda oyuncunun etrafını aydınlatır (bizim imza mekaniğimiz)
	local lamp = Instance.new("PointLight")
	lamp.Color = Color3.fromRGB(255, 214, 160)
	lamp.Range = 16 + pick.power * 0.4
	lamp.Brightness = 1.3
	-- gölge kapalı: sallanan kazmadaki ışığın gölgesi yürürken bloklarda titreme yapıyordu
	lamp.Shadows = false
	lamp.Parent = head
	tool.Parent = player:FindFirstChild("Backpack")
	local gear = player:FindFirstChild("StarterGear")
	if gear then tool:Clone().Parent = gear end
end

------------------------------------------------------------------ arsalar (tesis)
local plotsFolder = workspace:FindFirstChild("Plots")

local function buildDrill(index: number): Model
	local m = Instance.new("Model")
	m.Name = "Drill" .. index
	local function part(name: string, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material, shape: Enum.PartType?)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Material = mat
		if shape then p.Shape = shape end
		p.TopSurface = Enum.SurfaceType.Smooth
		p.Parent = m
		return p
	end
	local base = part("Base", Vector3.new(4, 1, 4), CFrame.new(0, 0.5, 0), Color3.fromRGB(255, 196, 64), Enum.Material.SmoothPlastic)
	part("Tower", Vector3.new(1.4, 6, 1.4), CFrame.new(0, 4, 0), Color3.fromRGB(90, 96, 110), Enum.Material.DiamondPlate)
	part("Motor", Vector3.new(2.6, 2, 2.6), CFrame.new(0, 7.6, 0), Color3.fromRGB(240, 90, 70), Enum.Material.SmoothPlastic)
	part("Bit", Vector3.new(3, 1.2, 1.2), CFrame.new(0, 0.9, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(200, 205, 215), Enum.Material.Metal, Enum.PartType.Cylinder)
	local lamp = part("Lamp", Vector3.new(0.8, 0.8, 0.8), CFrame.new(0, 8.9, 0), Color3.fromRGB(120, 255, 160), Enum.Material.Neon, Enum.PartType.Ball)
	local light = Instance.new("PointLight")
	light.Color = lamp.Color
	light.Range = 8
	light.Brightness = 1
	light.Parent = lamp
	local dust = Instance.new("ParticleEmitter")
	dust.Color = ColorSequence.new(Color3.fromRGB(200, 180, 150))
	dust.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1.6) })
	dust.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
	dust.Rate = 4
	dust.Lifetime = NumberRange.new(1, 1.6)
	dust.Speed = NumberRange.new(1, 2.5)
	dust.SpreadAngle = Vector2.new(60, 60)
	dust.Parent = base
	m.PrimaryPart = base
	return m
end

local function refreshPlot(player: Player)
	local s = sessions[player]
	if not s or not s.plot then return end
	local plot = s.plot :: Model
	local base = plot:FindFirstChild("Base") :: BasePart
	local drills = plot:FindFirstChild("Drills") or Instance.new("Folder")
	drills.Name = "Drills"
	drills.Parent = plot
	local want = math.min(s.levels.Drill or 0, 10)
	for i = #drills:GetChildren() + 1, want do
		local d = buildDrill(i)
		local col, row = (i - 1) % 5, (i - 1) // 5
		local offset = Vector3.new((col - 2) * 7, base.Size.Y / 2 + 0.5, (row - 0.5) * 9)
		d:PivotTo(base.CFrame * CFrame.new(offset))
		d.Parent = drills
	end
	for _, d in drills:GetChildren() do
		if tonumber(d.Name:sub(6)) and tonumber(d.Name:sub(6)) :: number > want then d:Destroy() end
	end
	local sign = plot:FindFirstChild("Sign")
	local label = sign and sign:FindFirstChildWhichIsA("SurfaceGui") and sign:FindFirstChildWhichIsA("SurfaceGui"):FindFirstChildWhichIsA("TextLabel")
	if label then
		label.Text = player.DisplayName .. "'in Tesisi\n" .. EconomyMath.formatNumber(incomePerSecond(s)) .. " / sn"
	end
end

local function claimPlot(player: Player)
	if not plotsFolder then return end
	for _, plot in plotsFolder:GetChildren() do
		if plot:IsA("Model") and plot:GetAttribute("Owner") == nil then
			plot:SetAttribute("Owner", player.UserId)
			sessions[player].plot = plot
			refreshPlot(player)
			return
		end
	end
end

local function releasePlot(player: Player, s: Session)
	local plot = s.plot
	if not plot then return end
	plot:SetAttribute("Owner", nil)
	local drills = plot:FindFirstChild("Drills")
	if drills then drills:ClearAllChildren() end
	local sign = plot:FindFirstChild("Sign")
	local label = sign and sign:FindFirstChildWhichIsA("SurfaceGui") and sign:FindFirstChildWhichIsA("SurfaceGui"):FindFirstChildWhichIsA("TextLabel")
	if label then label.Text = "Boş Tesis" end
end

------------------------------------------------------------------ yükleme / kaydetme
local function serialize(s: Session)
	return {
		v = 2,
		coins = s.coins,
		earned = s.earned,
		rebirths = s.rebirths,
		levels = s.levels,
		pickaxe = s.pickaxe,
		backpack = s.backpack,
		ownedPickaxes = s.ownedPickaxes,
		ownedBackpacks = s.ownedBackpacks,
		bag = s.bag,
		daily = s.daily,
		receipts = s.receipts,
		stats = { mined = s.mined, sold = s.sold, maxDepth = s.maxDepth, questBase = s.questBase },
		quest = s.quest,
		discovered = s.discovered,
		lastSeen = os.time(),
	}
end

-- Yüklenen veriyi onar: bozuk/eski/tahrif edilmiş değerler hata vermeden düzelir.
local function repair(saved: any): Session
	local data = if type(saved) == "table" then saved else {}
	local s: Session = {
		coins = EconomyMath.sanitizeAmount(data.coins),
		earned = EconomyMath.sanitizeAmount(data.earned),
		carry = 0,
		rebirths = EconomyMath.sanitizeAmount(data.rebirths),
		levels = {},
		pickaxe = "Rusty",
		backpack = "Sack",
		ownedPickaxes = { "Rusty" },
		ownedBackpacks = { "Sack" },
		bag = {},
		bagCount = 0,
		daily = { last = 0, streak = 0 },
		receipts = {},
		passes = {},
		canSave = false,
		lastHit = 0,
		lastDropNotice = 0,
		lastBuy = 0,
		plot = nil,
		mined = 0,
		sold = 0,
		maxDepth = 0,
		discovered = {},
		lastOre = "",
		quest = math.max(1, EconomyMath.sanitizeAmount(data.quest)),
		questBase = 0,
	}
	-- v1 kayıtlarında stats/quest/discovered yok: varsayılanlarla devam eder
	if type(data.stats) == "table" then
		s.mined = EconomyMath.sanitizeAmount(data.stats.mined)
		s.sold = EconomyMath.sanitizeAmount(data.stats.sold)
		s.maxDepth = math.min(EconomyMath.sanitizeAmount(data.stats.maxDepth), Config.MINE_DEPTH)
		s.questBase = math.min(EconomyMath.sanitizeAmount(data.stats.questBase), s.mined)
	end
	if type(data.discovered) == "table" then
		for _, id in data.discovered do
			if type(id) == "string" and Config.ores[id] and not contains(s.discovered, id) then table.insert(s.discovered, id) end
		end
	end
	if type(data.levels) == "table" then
		for id, up in Config.upgrades do
			s.levels[id] = EconomyMath.sanitizeLevel(data.levels[id], up.maxLevel)
		end
	end
	if type(data.ownedPickaxes) == "table" then
		for _, id in data.ownedPickaxes do
			if Config.pickaxes[id] and not contains(s.ownedPickaxes, id) then table.insert(s.ownedPickaxes, id) end
		end
	end
	if type(data.ownedBackpacks) == "table" then
		for _, id in data.ownedBackpacks do
			if Config.backpacks[id] and not contains(s.ownedBackpacks, id) then table.insert(s.ownedBackpacks, id) end
		end
	end
	if contains(s.ownedPickaxes, data.pickaxe) then s.pickaxe = data.pickaxe end
	if contains(s.ownedBackpacks, data.backpack) then s.backpack = data.backpack end
	if type(data.bag) == "table" then
		for oreId, n in data.bag do
			if Config.ores[oreId] then
				local c = EconomyMath.sanitizeAmount(n)
				if c > 0 then
					s.bag[oreId] = c
					s.bagCount += c
				end
			end
		end
	end
	if type(data.daily) == "table" then
		local last = EconomyMath.sanitizeAmount(data.daily.last)
		s.daily.last = if last <= os.time() then last else os.time()
		s.daily.streak = math.min(EconomyMath.sanitizeAmount(data.daily.streak), Config.daily.maxStreak)
	end
	if type(data.receipts) == "table" then
		for _, r in data.receipts do
			if type(r) == "string" then table.insert(s.receipts, r) end
		end
	end
	-- çevrimdışı gelir: sadece sunucu saati
	local now = os.time()
	local lastSeen = data.lastSeen
	if type(lastSeen) ~= "number" or not (lastSeen <= now) then lastSeen = now end
	s.carry = 0
	local offlineRate = (s.levels.Drill or 0) * Config.upgrades.Drill.incomePerLevel
		* EconomyMath.rebirthMultiplier(Config.rebirth.multiplierPerRebirth, s.rebirths)
	local paid = EconomyMath.offlineIncome(now - lastSeen, offlineRate, Config.offline.maxHours, Config.offline.efficiency)
	s.coins += paid
	s.earned += paid
	if paid > 0 then
		s.carry = -paid -- işaret: girişte bildir (aşağıda sıfırlanır)
	end
	return s
end

local function saveNow(player: Player, release: boolean): boolean
	local s = sessions[player]
	if not s or not s.canSave then return false end
	local ok = Data.save(player, serialize(s), release)
	if ok then Data.saveScore(player, s.earned) end
	return ok
end

------------------------------------------------------------------ Robux ürünleri
local function refreshPasses(player: Player)
	local s = sessions[player]
	if not s then return end
	for id, pass in Config.passes do
		if pass.id ~= 0 then
			local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, pass.id)
			if ok and owns then s.passes[id] = true end
		end
	end
end

MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
	local s = sessions[player]
	if not s or not purchased then return end
	for id, pass in Config.passes do
		if pass.id == passId then
			s.passes[id] = true
			notify(player, pass.name .. " aktif! Teşekkürler!", "good")
		end
	end
	pushState(player)
	refreshPlot(player)
end)

-- Satın alma, kalıcı olarak kaydedilmeden "verildi" sayılmaz (para kaybı / çift verme önlemi).
MarketplaceService.ProcessReceipt = function(info)
	local player = Players:GetPlayerByUserId(info.PlayerId)
	local s = player and sessions[player]
	if not player or not s or not s.canSave then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local receiptId = tostring(info.PurchaseId)
	if contains(s.receipts, receiptId) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	local product = nil
	for _, p in Config.products do
		if p.id == info.ProductId then product = p end
	end
	if not product then
		warn("[Robux] Bilinmeyen ürün", info.ProductId)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local amount = product.coins * (1 + s.rebirths)
	s.coins += amount
	s.earned += amount
	table.insert(s.receipts, receiptId)
	while #s.receipts > 50 do table.remove(s.receipts, 1) end
	if not saveNow(player, false) then
		-- geri al; Roblox daha sonra tekrar dener
		s.coins -= amount
		s.earned -= amount
		table.remove(s.receipts, table.find(s.receipts, receiptId))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	notify(player, "+" .. EconomyMath.formatNumber(amount) .. " para! Teşekkürler!", "good")
	pushState(player)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

------------------------------------------------------------------ satış
local function sell(player: Player, auto: boolean)
	local s = sessions[player]
	if not s or s.bagCount <= 0 then return end
	local earned = bagValue(s)
	s.sold += 1
	s.coins += earned
	s.earned += earned
	table.clear(s.bag)
	s.bagCount = 0
	notify(player, (if auto then "Otomatik satış: +" else "Satıldı: +") .. EconomyMath.formatNumber(earned) .. " para", "good")
	pushState(player)
	updateQuests(player, s)
end

------------------------------------------------------------------ oyuncu giriş/çıkış
local function onPlayerAdded(player: Player)
	local ls = Instance.new("Folder")
	ls.Name = "leaderstats"
	local para = Instance.new("NumberValue")
	para.Name = "Para"
	para.Parent = ls
	local rb = Instance.new("IntValue")
	rb.Name = "Rebirth"
	rb.Parent = ls
	ls.Parent = player

	local ok, saved = Data.load(player)
	if not player.Parent then return end
	local canSave = ok
	if not ok then
		if Data.isStudio then
			warn("[Data] Studio: kayıt kapalı, varsayılan veriyle oynanıyor:", saved)
			saved = nil
		else
			player:Kick("Verilerin yüklenemedi, lütfen tekrar gir. (İlerlemen güvende)")
			return
		end
	end
	local s = repair(saved)
	s.canSave = canSave
	local offlinePaid = if s.carry < 0 then -s.carry else 0
	s.carry = 0
	sessions[player] = s
	refreshPasses(player)
	claimPlot(player)
	pushState(player)
	player:SetAttribute("DataLoaded", true)
	giveTool(player)
	updateQuests(player, s)
	if offlinePaid > 0 then
		notify(player, "Matkapların sen yokken " .. EconomyMath.formatNumber(offlinePaid) .. " para kazandı!", "good")
	end
	if not canSave then
		notify(player, "Studio testi: ilerleme kaydedilmiyor", "info")
	end
end

local function attachVipTag(player: Player, character: Model)
	local s = sessions[player]
	if not s or not s.passes.VIP then return end
	local head = character:WaitForChild("Head", 5)
	if not head then return end
	local gui = Instance.new("BillboardGui")
	gui.Name = "VipTag"
	gui.Size = UDim2.fromOffset(80, 26)
	gui.StudsOffset = Vector3.new(0, 2.6, 0)
	gui.AlwaysOnTop = false
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Heavy)
	label.Text = "★ VIP"
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 212, 71)
	label.TextStrokeTransparency = 0.2
	label.Parent = gui
	gui.Parent = head
end

Players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function(character)
		task.defer(giveTool, player)
		attachVipTag(player, character)
	end)
	onPlayerAdded(player)
end)
for _, p in Players:GetPlayers() do
	task.spawn(onPlayerAdded, p)
end

game:BindToClose(function()
	local pending = 0
	for player, s in sessions do
		if s.canSave then
			pending += 1
			task.spawn(function()
				Data.save(player, serialize(s), true)
				pending -= 1
			end)
		end
	end
	local t = os.clock()
	while pending > 0 and os.clock() - t < 25 do task.wait() end
end)

-- periyodik kayıt (her 90 sn) ve pasif gelir
task.spawn(function()
	local sinceSave = 0
	while true do
		local elapsed = task.wait(1)
		for player, s in sessions do
			local rate = incomePerSecond(s)
			if rate > 0 then
				s.carry += rate * elapsed
				local whole = math.floor(s.carry)
				s.carry -= whole
				s.coins += whole
				s.earned += whole
				player:SetAttribute("Coins", s.coins)
				local ls = player:FindFirstChild("leaderstats")
				if ls then (ls:FindFirstChild("Para") :: NumberValue).Value = s.coins end
			end
			if Config.questAt(s.quest).kind == "earn" then updateQuests(player, s) end
			if not player:GetAttribute("DailyReady") and os.time() - s.daily.last >= Config.daily.cooldownHours * 3600 then
				player:SetAttribute("DailyReady", true)
			end
		end
		sinceSave += elapsed
		if sinceSave >= 90 then
			sinceSave = 0
			for player in sessions do
				task.spawn(saveNow, player, false)
			end
		end
	end
end)

------------------------------------------------------------------ yere düşen cevherler
-- Çanta doluyken kazmak serbest: cevher yere düşer, sahibi çantasında yer açınca yanına gelip toplar.
-- Böylece derinde çanta dolan oyuncu kendini kazarak çıkarabilir, hiçbir şey kaybolmaz.
local DROP_LIMIT = 80 -- oyuncu başına; fazlası en eskisinden silinir (sunucu yükü)
local PICKUP_RANGE = 7
local dropsFolder = Instance.new("Folder")
dropsFolder.Name = "Drops"
dropsFolder.Parent = workspace
local dropsOf: { [Player]: { BasePart } } = {}

local function spawnDrop(player: Player, oreId: string, pos: Vector3)
	local ore = Config.ores[oreId]
	local p = Instance.new("Part")
	p.Name = oreId
	p.Size = Vector3.new(1.2, 1.2, 1.2)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.Material = Enum.Material[ore.material]
	p.Color = ore.color
	if ore.material == "Glass" then p.Transparency = 0.15 end
	-- blok merkezinin biraz altına, zemine yakın dursun
	p.CFrame = CFrame.new(pos - Vector3.new(0, Config.BLOCK / 2 - 0.6, 0)) * CFrame.Angles(math.rad(20), math.rad(math.random(0, 359)), math.rad(15))
	p:SetAttribute("Owner", player.UserId)
	p:SetAttribute("Ore", oreId)
	local glow = Instance.new("PointLight")
	glow.Color = ore.color
	glow.Range = 5
	glow.Brightness = 0.8
	glow.Parent = p
	p.Parent = dropsFolder
	local list = dropsOf[player] or {}
	dropsOf[player] = list
	table.insert(list, p)
	if #list > DROP_LIMIT then
		table.remove(list, 1):Destroy()
	end
end

local function clearDrops(player: Player)
	for _, d in dropsOf[player] or {} do d:Destroy() end
	dropsOf[player] = nil
end

task.spawn(function()
	while true do
		task.wait(0.25)
		for player, list in dropsOf do
			local s = sessions[player]
			local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if not s or not hrp or #list == 0 then continue end
			local picked = 0
			for i = #list, 1, -1 do
				if s.bagCount >= capacity(s) then break end
				local d = list[i]
				if (d.Position - hrp.Position).Magnitude <= PICKUP_RANGE then
					local oreId = d:GetAttribute("Ore")
					s.bag[oreId] = (s.bag[oreId] or 0) + 1
					s.bagCount += 1
					picked += 1
					table.remove(list, i)
					d:Destroy()
				end
			end
			if picked > 0 then
				pushBag(player, s)
				notify(player, "Yerdeki " .. picked .. " cevheri topladın", "good")
			end
		end
	end
end)

-- clearDrops yukarıda tanımlı olmalı (ileri referans nil olurdu), o yüzden bu blok drops bölümünden sonra
Players.PlayerRemoving:Connect(function(player)
	local s = sessions[player]
	if not s then return end
	-- değerleri ilk yield'den önce oku (Player 5 sn sonra yok edilir)
	local snapshot = serialize(s)
	local canSave = s.canSave
	sessions[player] = nil
	clearDrops(player)
	releasePlot(player, s)
	if canSave and Data.save(player, snapshot, true) then
		Data.saveScore(player, snapshot.earned)
	end
end)

------------------------------------------------------------------ remote işleyiciler
RMine.OnServerEvent:Connect(function(player: Player, block: unknown)
	local s = sessions[player]
	if not s or typeof(block) ~= "Instance" or not Mine.isBlock(block :: Instance) then return end
	local part = block :: BasePart
	local pick = Config.pickaxes[s.pickaxe]
	local now = os.clock()
	if now - s.lastHit < pick.cooldown * 0.8 then return end -- ağ titremesine küçük tolerans
	local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp or (hrp.Position - part.Position).Magnitude > Config.MINE_REACH + 4 then return end
	s.lastHit = now
	if s.bagCount >= capacity(s) and s.passes.AutoSell then
		sell(player, true)
	end
	local oreId, pos, color, depth = Mine.hit(part, pick.power)
	if oreId then
		local wasAuto = s.mined >= Config.AUTO_MINE_UNLOCK
		s.mined += 1
		if depth and depth > s.maxDepth then s.maxDepth = depth end
		local ore = Config.ores[oreId]
		if not contains(s.discovered, oreId) then
			table.insert(s.discovered, oreId)
			notify(player, "Yeni keşif: " .. ore.name .. "! Koleksiyon +%" .. Config.INDEX_BONUS_PER_ORE .. " satış", "good")
		end
		s.lastOre = oreId
		local value = oreValue(s, oreId)
		REffect:FireAllClients(pos, color, oreId, player.UserId, value)
		if s.bagCount >= capacity(s) then
			-- çanta dolu: cevher kaybolmaz, yere düşer
			spawnDrop(player, oreId, pos)
			local now2 = os.clock()
			if now2 - s.lastDropNotice > 4 then
				s.lastDropNotice = now2
				notify(player, "Çanta dolu! Kazdıkların yere düşüyor, satıp geri gelince toplarsın", "bad")
			end
		else
			s.bag[oreId] = (s.bag[oreId] or 0) + 1
			s.bagCount += 1
			if ore.rarity == "Çok Nadir" or ore.rarity == "Efsanevi" then
				for _, other in Players:GetPlayers() do
					notify(other, player.DisplayName .. " bir " .. ore.name .. " buldu!", "info")
				end
			end
		end
		pushStats(player, s)
		if not wasAuto and s.mined >= Config.AUTO_MINE_UNLOCK then
			notify(player, "Oto-Kazma açıldı! Sağdaki butondan aç/kapat", "good")
		end
		if s.bagCount >= capacity(s) and s.passes.AutoSell then
			sell(player, true)
		end
		updateQuests(player, s)
	end
end)

RBuy.OnServerEvent:Connect(function(player: Player, kind: unknown, id: unknown)
	local s = sessions[player]
	if not s or type(kind) ~= "string" or type(id) ~= "string" then return end
	local now = os.clock()
	if now - s.lastBuy < 0.15 then return end
	s.lastBuy = now
	if kind == "Pickaxe" or kind == "Backpack" then
		local catalog = if kind == "Pickaxe" then Config.pickaxes else Config.backpacks
		local owned = if kind == "Pickaxe" then s.ownedPickaxes else s.ownedBackpacks
		local item = catalog[id]
		if not item then return end
		if not contains(owned, id) then
			if not EconomyMath.trySpend(s :: any, { coins = item.price }) then
				notify(player, "Yeterli paran yok", "bad")
				return
			end
			table.insert(owned, id)
			notify(player, item.name .. " satın alındı!", "good")
		end
		if kind == "Pickaxe" then
			s.pickaxe = id
			giveTool(player)
		else
			s.backpack = id
		end
	elseif kind == "Upgrade" then
		local up = Config.upgrades[id]
		if not up then return end
		local lvl = s.levels[id] or 0
		if lvl >= up.maxLevel then return end
		local price = EconomyMath.levelCost(up.baseCost, up.costGrowth, lvl)
		if not EconomyMath.trySpend(s :: any, { coins = price }) then
			notify(player, "Yeterli paran yok", "bad")
			return
		end
		s.levels[id] = lvl + 1
		refreshPlot(player)
	else
		return
	end
	pushState(player)
	updateQuests(player, s)
end)

RRebirth.OnServerEvent:Connect(function(player: Player)
	local s = sessions[player]
	if not s then return end
	local rb = Config.rebirth
	local need = EconomyMath.rebirthRequirement(rb.baseRequirement, rb.requirementGrowth, s.rebirths)
	if s.coins < need then
		notify(player, "Rebirth için " .. EconomyMath.formatNumber(need) .. " para gerekli", "bad")
		return
	end
	s.coins = 0
	s.carry = 0
	table.clear(s.levels)
	s.pickaxe, s.backpack = "Rusty", "Sack"
	s.ownedPickaxes, s.ownedBackpacks = { "Rusty" }, { "Sack" }
	table.clear(s.bag)
	s.bagCount = 0
	s.rebirths += 1
	giveTool(player)
	refreshPlot(player)
	pushState(player)
	notify(player, "Rebirth! Kalıcı çarpanın artık x" .. tostring(multiplier(s)), "good")
	updateQuests(player, s)
	task.spawn(saveNow, player, false)
end)

RDaily.OnServerEvent:Connect(function(player: Player)
	local s = sessions[player]
	if not s then return end
	local now = os.time()
	local since = now - s.daily.last
	if since < Config.daily.cooldownHours * 3600 then return end
	local streak = if since > Config.daily.resetHours * 3600 or s.daily.streak >= Config.daily.maxStreak then 1 else s.daily.streak + 1
	local reward = Config.daily.baseCoins * streak * (1 + s.rebirths)
	s.daily = { last = now, streak = streak }
	s.coins += reward
	s.earned += reward
	pushState(player)
	notify(player, "Günlük ödül (" .. streak .. ". gün): +" .. EconomyMath.formatNumber(reward) .. " para", "good")
	task.spawn(saveNow, player, false)
end)

RSurface.OnServerEvent:Connect(function(player: Player)
	local char = player.Character
	local spawn = workspace:FindFirstChild("SpawnLocation") :: BasePart?
	if char and spawn then
		char:PivotTo(CFrame.new(spawn.Position + Vector3.new(0, 4, 0)))
	end
end)

------------------------------------------------------------------ satış alanı
local surface = workspace:FindFirstChild("Surface")
local sellPad = surface and surface:FindFirstChild("SellPad", true) :: BasePart?
if sellPad then
	local debounce: { [Player]: number } = {}
	sellPad.Touched:Connect(function(hit)
		local player = Players:GetPlayerFromCharacter(hit.Parent)
		if not player then return end
		if debounce[player] and os.clock() - debounce[player] < 1 then return end
		debounce[player] = os.clock()
		sell(player, false)
	end)
else
	warn("[Main] Surface.SellPad bulunamadı")
end

------------------------------------------------------------------ yalnızca Studio test kancası
if Data.isStudio then
	local dbg = Instance.new("BindableFunction")
	dbg.Name = "DebugGive"
	dbg.OnInvoke = function(player: Player, coins: number)
		local s = sessions[player]
		if not s then return false end
		s.coins += coins
		pushState(player)
		return s.coins
	end
	dbg.Parent = game:GetService("ServerStorage")
end

------------------------------------------------------------------ maden
Mine.onReset = function()
	-- yeni bloklar eski düşen cevherlerin içine doğmasın
	for p in dropsOf do clearDrops(p) end
	for _, p in Players:GetPlayers() do
		notify(p, "Maden yenilendi! Derinlerde parlayan bir Kristal Damarı var...", "info")
	end
end
Mine.init()
