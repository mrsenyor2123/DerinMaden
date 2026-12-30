-- Sesler (Audio API). Tüm ses varlıkları Roblox lisanslı kütüphanesinden (APM Music / Pro Sound Effects).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local player = Players.LocalPlayer
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local IDS = {
	hit = 9118608146, -- Rock Hits Rock On Rock 8
	break_ = 9118588165, -- Rock Drop On Concrete Breaks 10
	sell = 9045475047, -- Mixing It Up (sting)
	buy = 9039636239, -- Can You Feel the Love? (sting a)
	rebirth = 9039636406, -- Can You Feel the Love? (sting b)
	music = 1839128813, -- Sunny Journey
}

local output = Instance.new("AudioDeviceOutput")
output.Parent = SoundService

local function makePlayer(id: number, volume: number, looping: boolean?): AudioPlayer
	local ap = Instance.new("AudioPlayer")
	ap.Asset = "rbxassetid://" .. id
	ap.Volume = volume
	ap.Looping = looping == true
	local wire = Instance.new("Wire")
	wire.SourceInstance = ap
	wire.TargetInstance = output
	wire.Parent = ap
	ap.Parent = SoundService
	return ap
end

-- Aynı anda birden çok vuruş duyulabilsin diye küçük havuzlar
local function pool(id: number, volume: number, size: number)
	local list = {}
	for i = 1, size do
		list[i] = makePlayer(id, volume)
	end
	local nextIndex = 1
	return function(vol: number?, speed: number?)
		local ap = list[nextIndex]
		nextIndex = nextIndex % size + 1
		ap.Volume = vol or volume
		ap.PlaybackSpeed = speed or 1
		ap.TimePosition = 0
		ap:Play()
	end
end

local playHit = pool(IDS.hit, 0.35, 4)
local playBreak = pool(IDS.break_, 0.45, 4)
local playSell = pool(IDS.sell, 0.6, 1)
local playBuy = pool(IDS.buy, 0.55, 2)
local playRebirth = pool(IDS.rebirth, 0.7, 1)

local music = makePlayer(IDS.music, 0.18, true)
music:Play()

local function distanceFactor(pos: Vector3): number
	local cam = workspace.CurrentCamera
	if not cam then return 0 end
	local d = (cam.CFrame.Position - pos).Magnitude
	return math.clamp(1 - d / 70, 0, 1)
end

-- Vuruş: blok canı azaldığında (attribute sunucudan çoğalır)
local function watchBlock(block: Instance)
	if not block:IsA("BasePart") then return end
	block:GetAttributeChangedSignal("HP"):Connect(function()
		local f = distanceFactor(block.Position)
		if f > 0 then
			playHit(0.35 * f, 0.9 + math.random() * 0.25)
		end
	end)
end
task.spawn(function()
	local blocks = workspace:WaitForChild("Mine"):WaitForChild("Blocks")
	for _, b in blocks:GetChildren() do watchBlock(b) end
	blocks.ChildAdded:Connect(watchBlock)
end)

-- Kırılma
Remotes:WaitForChild("Effect").OnClientEvent:Connect(function(pos: Vector3, _color: Color3, oreId: string)
	local f = distanceFactor(pos)
	if f <= 0 then return end
	local ore = Config.ores[oreId]
	playBreak(0.45 * f, if ore and ore.glow then 1.25 else 1)
end)

-- Satış / rebirth bildirimleri
Remotes:WaitForChild("Notify").OnClientEvent:Connect(function(text: string, kind: string)
	if kind ~= "good" then return end
	if text:find("^Rebirth") then
		playRebirth()
	elseif text:find("^Satıldı") or text:find("^Otomatik") then
		playSell()
	end
end)

-- Satın alma: kazma/çanta/yükseltme değişince
for _, attr in { "Pickaxe", "Backpack", "LvlDrill", "LvlSellBonus" } do
	local last = player:GetAttribute(attr)
	player:GetAttributeChangedSignal(attr):Connect(function()
		local v = player:GetAttribute(attr)
		if last ~= nil and v ~= last and (type(v) ~= "number" or v > (last :: number)) then
			playBuy()
		end
		last = v
	end)
end

-- Madende müzik kısılır, mağara sessizliği ve vuruşlar öne çıkar
task.spawn(function()
	while true do
		task.wait(0.5)
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		local target = 0.18
		if hrp and hrp.Position.Y < Config.MINE_TOP_Y - 10 then
			target = 0.07
		end
		music.Volume += (target - music.Volume) * 0.3
	end
end)
