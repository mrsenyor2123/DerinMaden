-- Maden: tembel üretim. Sadece açığa çıkan bloklar Part olarak var (Iris Xe / mobil için parça sayısı düşük).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Config = require(ReplicatedStorage.Shared.Config)
local EconomyMath = require(ReplicatedStorage.Shared.EconomyMath)

local Mine = {}

local B = Config.BLOCK
local W = Config.MINE_W
local D = Config.MINE_DEPTH
local TOP = Config.MINE_TOP_Y
local TOTAL = W * W * D

local rng = Random.new()
local root: Folder
local blocksFolder: Folder
local parts: { [number]: BasePart } = {} -- anahtar -> blok
local mined: { [number]: boolean } = {}
local veins: { [number]: string } = {}
local minedCount = 0
local generation = 0

local function key(x: number, z: number, d: number): number
	return x + (z - 1) * W + (d - 1) * W * W
end

local function worldPos(x: number, z: number, d: number): Vector3
	return Vector3.new((x - (W + 1) / 2) * B, TOP - (d - 0.5) * B, (z - (W + 1) / 2) * B)
end

local function rollOre(d: number): string
	return EconomyMath.pickWeighted(Config.layerForDepth(d).outcomes, rng:NextNumber())
end

local function makeBlock(x: number, z: number, d: number)
	local k = key(x, z, d)
	local oreId = veins[k] or rollOre(d)
	local ore = Config.ores[oreId]
	local p = Instance.new("Part")
	p.Name = oreId
	p.Size = Vector3.new(B, B, B)
	p.Anchored = true
	p.CastShadow = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material[ore.material]
	-- hafif renk farkı: aynı madenler bile doğal görünsün
	local h, s, v = ore.color:ToHSV()
	p.Color = Color3.fromHSV(h, s, math.clamp(v + rng:NextNumber(-0.06, 0.06), 0, 1))
	if ore.material == "Glass" then
		p.Transparency = 0.15
		p.Reflectance = 0.1
	end
	p.Position = worldPos(x, z, d)
	p:SetAttribute("Ore", oreId)
	p:SetAttribute("HP", ore.hp)
	p:SetAttribute("MaxHP", ore.hp)
	p:SetAttribute("Key", k)
	if ore.glow then
		local light = Instance.new("PointLight")
		light.Color = ore.color
		light.Brightness = 1.2
		light.Range = 9
		light.Shadows = false
		light.Parent = p
	end
	parts[k] = p
	p.Parent = blocksFolder
end

local function reveal(x: number, z: number, d: number)
	if x < 1 or x > W or z < 1 or z > W or d < 1 or d > D then
		return
	end
	local k = key(x, z, d)
	if mined[k] or parts[k] then
		return
	end
	makeBlock(x, z, d)
end

local function buildShell()
	-- Duvarlar ve taban: bir kez kurulur, yenilemede değişmez.
	local shell = Instance.new("Folder")
	shell.Name = "Shell"
	local span = W * B
	local depth = D * B
	local function slab(name: string, size: Vector3, pos: Vector3, color: Color3, material: Enum.Material)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Size = size
		p.Position = pos
		p.Color = color
		p.Material = material
		p.TopSurface = Enum.SurfaceType.Smooth
		p.Parent = shell
	end
	-- Duvar üstü çim zeminle aynı yükseklikte olunca iki yüzey titreşiyordu (z-fighting); duvarı biraz alçalt.
	local midY = TOP - depth / 2 - 0.1
	local wallColor = Color3.fromRGB(70, 60, 58)
	slab("WallN", Vector3.new(span + 2 * B, depth, B), Vector3.new(0, midY, -(span + B) / 2), wallColor, Enum.Material.Slate)
	slab("WallS", Vector3.new(span + 2 * B, depth, B), Vector3.new(0, midY, (span + B) / 2), wallColor, Enum.Material.Slate)
	slab("WallW", Vector3.new(B, depth, span), Vector3.new(-(span + B) / 2, midY, 0), wallColor, Enum.Material.Slate)
	slab("WallE", Vector3.new(B, depth, span), Vector3.new((span + B) / 2, midY, 0), wallColor, Enum.Material.Slate)
	slab("Bedrock", Vector3.new(span + 2 * B, B, span + 2 * B), Vector3.new(0, TOP - depth - B / 2, 0), Color3.fromRGB(35, 30, 34), Enum.Material.Basalt)
	-- derinlik işaret ışıkları: katman geçişlerinde duvarlarda sıcak fenerler
	for _, layer in Config.layers do
		local y = TOP - (layer.from - 1) * B - 2
		for _, side in { Vector3.new(1, 0, 0), Vector3.new(-1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(0, 0, -1) } do
			local lamp = Instance.new("Part")
			lamp.Name = "Lantern"
			lamp.Anchored = true
			lamp.CanCollide = false
			lamp.Shape = Enum.PartType.Ball
			lamp.Size = Vector3.new(1.4, 1.4, 1.4)
			lamp.Material = Enum.Material.Neon
			lamp.Color = Color3.fromRGB(255, 190, 110)
			lamp.Position = Vector3.new(0, y, 0) + side * (span / 2 - 0.6)
			local light = Instance.new("PointLight")
			light.Color = lamp.Color
			light.Range = 22
			light.Brightness = 1.5
			light.Parent = lamp
			lamp.Parent = shell
		end
	end
	shell.Parent = root
end

local function pickVeins()
	table.clear(veins)
	for _ = 1, Config.CRYSTAL_VEIN_COUNT do
		local x, z = rng:NextInteger(1, W), rng:NextInteger(1, W)
		local d = rng:NextInteger(18, D)
		local ores = Config.CRYSTAL_VEIN_ORES
		local oreId = ores[rng:NextInteger(1, #ores)]
		-- küçük bir damar: merkez + yanındakiler
		veins[key(x, z, d)] = oreId
		if x < W then veins[key(x + 1, z, d)] = oreId end
		if d < D then veins[key(x, z, d + 1)] = oreId end
	end
end

function Mine.reset()
	generation += 1
	-- madendeki oyuncuları yüzeye çıkar
	local spawn = workspace:FindFirstChild("SpawnLocation")
	for _, player in Players:GetPlayers() do
		local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if hrp and hrp.Position.Y < TOP - 2 then
			local target = if spawn then (spawn :: BasePart).Position + Vector3.new(0, 4, 0) else Vector3.new(0, TOP + 8, W * B)
			player.Character:PivotTo(CFrame.new(target))
		end
	end
	blocksFolder:ClearAllChildren()
	table.clear(parts)
	table.clear(mined)
	minedCount = 0
	pickVeins()
	for x = 1, W do
		for z = 1, W do
			makeBlock(x, z, 1)
		end
		task.wait() -- her sütun grubunda nefes al
	end
	Mine.onReset()
end

-- Main bunu değiştirir (duyuru için)
function Mine.onReset() end

-- Vuruş. Döner: kırıldıysa (oreId, position, color, derinlik), yoksa nil.
function Mine.hit(block: BasePart, power: number): (string?, Vector3?, Color3?, number?)
	local k = block:GetAttribute("Key")
	if type(k) ~= "number" or parts[k] ~= block then
		return nil
	end
	local hp = (block:GetAttribute("HP") :: number) - power
	if hp > 0 then
		block:SetAttribute("HP", hp)
		return nil
	end
	local oreId = block:GetAttribute("Ore") :: string
	local pos, color = block.Position, block.Color
	parts[k] = nil
	mined[k] = true
	minedCount += 1
	block:Destroy()
	local d = (k - 1) // (W * W) + 1
	local rem = (k - 1) % (W * W)
	local z = rem // W + 1
	local x = rem % W + 1
	reveal(x + 1, z, d); reveal(x - 1, z, d)
	reveal(x, z + 1, d); reveal(x, z - 1, d)
	reveal(x, z, d + 1); reveal(x, z, d - 1)
	return oreId, pos, color, d
end

function Mine.isBlock(inst: Instance): boolean
	return inst:IsA("BasePart") and inst.Parent == blocksFolder
end

function Mine.init()
	root = Instance.new("Folder")
	root.Name = "Mine"
	blocksFolder = Instance.new("Folder")
	blocksFolder.Name = "Blocks"
	blocksFolder.Parent = root
	root.Parent = workspace
	buildShell()
	Mine.reset()
	task.spawn(function()
		local startedAt = os.clock()
		local myGen = generation
		while true do
			task.wait(5)
			if myGen ~= generation then
				startedAt, myGen = os.clock(), generation
			end
			local elapsed = os.clock() - startedAt
			local left = Config.MINE_RESET_SECONDS - elapsed
			root:SetAttribute("ResetIn", math.max(0, math.floor(left)))
			if left <= 0 or minedCount >= TOTAL * Config.MINE_RESET_FRACTION then
				Mine.reset()
			end
		end
	end)
end

return Mine
