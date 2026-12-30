-- Derin Maden: kazma kullanımı, blok vurgusu, vuruş animasyonu ve kırılma efektleri.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local player = Players.LocalPlayer
local mouse = player:GetMouse()
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared:WaitForChild("Config"))
local EconomyMath = require(Shared:WaitForChild("EconomyMath"))
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local MineRemote = Remotes:WaitForChild("Mine")
local EffectRemote = Remotes:WaitForChild("Effect")

-- HUD ile ortak yerel bildirim kanalı: kim önce çalışırsa oluşturur.
local localNotify = ReplicatedStorage:FindFirstChild("LocalNotify")
if not localNotify then
	localNotify = Instance.new("BindableEvent")
	localNotify.Name = "LocalNotify"
	localNotify.Parent = ReplicatedStorage
end

local FONT = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.Heavy)

--------------------------------------------------------------------------------
-- Yardımcılar
--------------------------------------------------------------------------------
local function getBlocks(): Instance?
	local mine = workspace:FindFirstChild("Mine")
	return mine and mine:FindFirstChild("Blocks")
end

-- Fare altındaki parça geçerli, erişilebilir bir maden bloğuysa döndürür.
local function validBlock(part: Instance?): BasePart?
	if not part or not part:IsA("BasePart") then
		return nil
	end
	local blocks = getBlocks()
	if not blocks or part.Parent ~= blocks then
		return nil
	end
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	if (root.Position - part.Position).Magnitude > Config.MINE_REACH then
		return nil
	end
	return part
end

--------------------------------------------------------------------------------
-- Vurgu kutusu + maden adı / can çubuğu
--------------------------------------------------------------------------------
local selection = Instance.new("SelectionBox")
selection.Name = "BlokVurgu"
selection.Color3 = Color3.fromRGB(255, 255, 255)
selection.LineThickness = 0.04
selection.SurfaceColor3 = Color3.fromRGB(255, 255, 255)
selection.SurfaceTransparency = 0.88
selection.Transparency = 0.15
selection.Parent = workspace.CurrentCamera

local info = Instance.new("BillboardGui")
info.Name = "BlokBilgi"
info.Size = UDim2.fromScale(5, 1.5)
info.StudsOffset = Vector3.new(0, 4.4, 0)
info.AlwaysOnTop = true
info.MaxDistance = 70
info.ResetOnSpawn = false
info.Enabled = false
info.Parent = player:WaitForChild("PlayerGui")

local nameLabel = Instance.new("TextLabel")
nameLabel.BackgroundTransparency = 1
nameLabel.Size = UDim2.fromScale(1, 0.55)
nameLabel.FontFace = FONT
nameLabel.TextScaled = true
nameLabel.TextColor3 = Color3.new(1, 1, 1)
nameLabel.TextStrokeTransparency = 0.3
nameLabel.TextStrokeColor3 = Color3.fromRGB(20, 20, 40)
nameLabel.Parent = info

local barBack = Instance.new("Frame")
barBack.AnchorPoint = Vector2.new(0.5, 0)
barBack.Position = UDim2.fromScale(0.5, 0.62)
barBack.Size = UDim2.fromScale(0.8, 0.28)
barBack.BackgroundColor3 = Color3.fromRGB(30, 32, 56)
barBack.BorderSizePixel = 0
barBack.Parent = info
Instance.new("UICorner", barBack).CornerRadius = UDim.new(0.5, 0)
local barStroke = Instance.new("UIStroke")
barStroke.Color = Color3.fromRGB(15, 16, 32)
barStroke.Thickness = 2
barStroke.Parent = barBack

local barFill = Instance.new("Frame")
barFill.Size = UDim2.fromScale(1, 1)
barFill.BackgroundColor3 = Color3.fromRGB(74, 222, 128)
barFill.BorderSizePixel = 0
barFill.Parent = barBack
Instance.new("UICorner", barFill).CornerRadius = UDim.new(0.5, 0)

local currentBlock: BasePart? = nil
local hpConns: { RBXScriptConnection } = {}

local function updateBar()
	local block = currentBlock
	if not block then
		return
	end
	local hp = block:GetAttribute("HP") or 0
	local maxHp = math.max(block:GetAttribute("MaxHP") or 1, 1)
	local ratio = math.clamp(hp / maxHp, 0, 1)
	TweenService:Create(barFill, TweenInfo.new(0.1), { Size = UDim2.fromScale(ratio, 1) }):Play()
	barFill.BackgroundColor3 = Color3.fromRGB(255, 90, 90):Lerp(Color3.fromRGB(74, 222, 128), ratio)
end

local function setBlock(block: BasePart?)
	if block == currentBlock then
		return
	end
	for _, c in hpConns do
		c:Disconnect()
	end
	table.clear(hpConns)
	currentBlock = block
	selection.Adornee = block
	info.Adornee = block
	info.Enabled = block ~= nil
	if block then
		local ore = Config.ores[block:GetAttribute("Ore")]
		nameLabel.Text = if ore then ore.name else "Blok"
		barFill.Size = UDim2.fromScale(1, 1)
		updateBar()
		table.insert(hpConns, block:GetAttributeChangedSignal("HP"):Connect(updateBar))
		table.insert(hpConns, block:GetAttributeChangedSignal("MaxHP"):Connect(updateBar))
	end
end

--------------------------------------------------------------------------------
-- Kazma: kuşanma, basılı tutma döngüsü, sallanma
--------------------------------------------------------------------------------
local hooked: { [Instance]: boolean } = {}
local equippedTool: Tool? = nil
local loopId = 0
local gripBase: { [Tool]: CFrame } = {}
local swingTween: Tween? = nil

local function swing(tool: Tool)
	local base = gripBase[tool]
	if not base or not tool:FindFirstChild("Handle") then
		return
	end
	if swingTween then
		swingTween:Cancel()
	end
	tool.Grip = base
	local down = TweenService:Create(tool, TweenInfo.new(0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Grip = base * CFrame.Angles(math.rad(-55), 0, 0),
	})
	local up = TweenService:Create(tool, TweenInfo.new(0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Grip = base })
	swingTween = down
	down.Completed:Once(function()
		if tool.Parent then
			swingTween = up
			up:Play()
		end
	end)
	down:Play()
end

local function mineLoop(tool: Tool)
	loopId += 1
	local myId = loopId
	while loopId == myId and tool.Parent == player.Character do
		local block = validBlock(mouse.Target)
		if block then
			-- çanta dolu olsa da kazar; sunucu cevheri yere düşürür ve uyarır (oyuncu çukurda mahsur kalmasın)
			MineRemote:FireServer(block)
			swing(tool)
		end
		task.wait(tool:GetAttribute("Cooldown") or 0.4)
	end
end

local function hook(tool: Instance)
	if not tool:IsA("Tool") or tool.Name ~= "Kazma" or hooked[tool] then
		return
	end
	hooked[tool] = true
	tool.Equipped:Connect(function()
		equippedTool = tool
		gripBase[tool] = gripBase[tool] or tool.Grip
	end)
	tool.Unequipped:Connect(function()
		if equippedTool == tool then
			equippedTool = nil
		end
		loopId += 1
		if swingTween then
			swingTween:Cancel()
		end
		if gripBase[tool] then
			tool.Grip = gripBase[tool]
		end
	end)
	tool.Activated:Connect(function()
		task.spawn(mineLoop, tool)
	end)
	tool.Deactivated:Connect(function()
		loopId += 1
	end)
end

local function watch(container: Instance)
	container.ChildAdded:Connect(hook)
	for _, child in container:GetChildren() do
		hook(child)
	end
end

local function watchBackpack()
	local bp = player:FindFirstChildOfClass("Backpack")
	if bp then
		watch(bp)
	end
end

watchBackpack()
player.ChildAdded:Connect(function(child)
	if child:IsA("Backpack") then
		watch(child)
	end
end)
if player.Character then
	watch(player.Character)
end
player.CharacterAdded:Connect(watch)

--------------------------------------------------------------------------------
-- Oto-Kazma: AutoMineOn + kazma elde + fare geçerli bir bloğu hedeflemiyorsa
--------------------------------------------------------------------------------
local autoBlock: BasePart? = nil
local autoParams = OverlapParams.new()
autoParams.FilterType = Enum.RaycastFilterType.Include
autoParams.MaxParts = 300

-- Önce ayağın altı, sonra önü, yoksa en yakın blok.
local function pickAutoBlock(): BasePart?
	local blocks = getBlocks()
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not blocks or not root or not root:IsA("BasePart") then
		return nil
	end
	autoParams.FilterDescendantsInstances = { blocks }
	local rp = root.Position
	local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	look = if look.Magnitude > 0.01 then look.Unit else Vector3.zero
	local below, front, nearest
	local bd, fd, nd = math.huge, math.huge, math.huge
	for _, part in workspace:GetPartBoundsInRadius(rp, Config.MINE_REACH, autoParams) do
		if validBlock(part) then
			local off = part.Position - rp
			local flat = Vector3.new(off.X, 0, off.Z)
			local dist = off.Magnitude
			if off.Y < -2 and flat.Magnitude < Config.BLOCK * 0.75 and dist < bd then
				below, bd = part, dist
			end
			if flat.Magnitude > 0.1 and flat.Unit:Dot(look) > 0.6 and math.abs(off.Y) < Config.BLOCK * 1.2 and dist < fd then
				front, fd = part, dist
			end
			if dist < nd then
				nearest, nd = part, dist
			end
		end
	end
	return (below or front or nearest) :: BasePart?
end

task.spawn(function()
	while true do
		local tool = equippedTool
		local active = tool ~= nil and tool.Parent == player.Character and player:GetAttribute("AutoMineOn") == true
		if active and tool then
			-- İmleç menzildeki bir bloktaysa onu kaz (oyuncunun seçimi), değilse kendisi seçsin
			autoBlock = validBlock(mouse.Target) or pickAutoBlock()
			if autoBlock then
				MineRemote:FireServer(autoBlock)
				swing(tool)
			end
		else
			autoBlock = nil
			-- Oto-Kazma açık ama kazma elde değil: kazmayı kendisi ele alsın (yoksa düğme bozuk sanılır)
			if player:GetAttribute("AutoMineOn") == true and tool == nil then
				local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				local bp = player:FindFirstChildOfClass("Backpack")
				local pick = bp and bp:FindFirstChild("Kazma")
				if hum and pick and pick:IsA("Tool") then
					hum:EquipTool(pick)
				end
			end
		end
		task.wait(if active and tool then (tool:GetAttribute("Cooldown") or 0.4) else 0.15)
	end
end)

-- Kuşanılıyken fare altındaki (yoksa oto-kazma) bloğu vurgula.
RunService.RenderStepped:Connect(function()
	if equippedTool and equippedTool.Parent == player.Character then
		local manual = validBlock(mouse.Target)
		local auto = autoBlock
		setBlock(manual or (if auto and auto.Parent then validBlock(auto) else nil))
	else
		setBlock(nil)
	end
end)

--------------------------------------------------------------------------------
-- Kırılma efektleri (kamera titremesi yok)
--------------------------------------------------------------------------------
-- Kendi kırdığın blokta yükselip sönen "+X"
local function floatText(position: Vector3, color: Color3, oreId: string, value: number)
	local ore = Config.ores[oreId]
	local rare = ore ~= nil and (ore.glow == true or ore.rarity == "Nadir" or ore.rarity == "Çok Nadir" or ore.rarity == "Efsanevi")
	local tag = Instance.new("Part")
	tag.Anchored = true
	tag.CanCollide = false
	tag.CanQuery = false
	tag.CanTouch = false
	tag.Transparency = 1
	tag.Size = Vector3.one
	tag.Position = position
	local gui = Instance.new("BillboardGui")
	gui.Size = if rare then UDim2.fromScale(10, 3) else UDim2.fromScale(6, 1.8)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 2, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 150
	gui.Parent = tag
	local txt = Instance.new("TextLabel")
	txt.BackgroundTransparency = 1
	txt.Size = UDim2.fromScale(1, 1)
	txt.FontFace = FONT
	txt.TextScaled = true
	txt.Text = "+" .. EconomyMath.formatNumber(value)
	txt.TextColor3 = if rare then color:Lerp(Color3.new(1, 1, 1), 0.25) else Color3.fromRGB(255, 236, 160)
	txt.TextStrokeTransparency = 0.2
	txt.TextStrokeColor3 = Color3.fromRGB(20, 20, 40)
	txt.Parent = gui
	local scale = Instance.new("UIScale")
	scale.Scale = 0.4
	scale.Parent = txt
	tag.Parent = workspace
	TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = if rare then 1.15 else 0.9 }):Play()
	TweenService:Create(gui, TweenInfo.new(1.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		StudsOffsetWorldSpace = Vector3.new(0, if rare then 6.5 else 5, 0),
	}):Play()
	task.delay(0.8, function()
		TweenService:Create(txt, TweenInfo.new(0.5), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	end)
	if rare then
		local sparks = Instance.new("ParticleEmitter")
		sparks.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		sparks.Color = ColorSequence.new(color:Lerp(Color3.new(1, 1, 1), 0.4))
		sparks.Size = NumberSequence.new(1.2, 0)
		sparks.Lifetime = NumberRange.new(0.5, 0.9)
		sparks.Speed = NumberRange.new(4, 10)
		sparks.SpreadAngle = Vector2.new(180, 180)
		sparks.LightEmission = 1
		sparks.Rate = 0
		sparks.Parent = tag
		sparks:Emit(14)
	end
	Debris:AddItem(tag, 1.5)
end

EffectRemote.OnClientEvent:Connect(function(position: Vector3, color: Color3, oreId: string, userId: number?, value: number?)
	if userId == player.UserId and type(value) == "number" then
		floatText(position, color, oreId, value)
	end
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one
	anchor.Position = position
	anchor.Parent = workspace

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(color)
	emitter.Size = NumberSequence.new(0.7, 0)
	emitter.Transparency = NumberSequence.new(0, 1)
	emitter.Lifetime = NumberRange.new(0.4, 0.8)
	emitter.Speed = NumberRange.new(10, 22)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Drag = 3
	emitter.Acceleration = Vector3.new(0, -24, 0)
	emitter.LightEmission = 0.25
	emitter.Rate = 0
	emitter.Parent = anchor
	emitter:Emit(18)

	local ore = Config.ores[oreId]
	if ore and ore.glow then
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 18
		light.Brightness = 0
		light.Parent = anchor
		local rise = TweenService:Create(light, TweenInfo.new(0.1), { Brightness = 5 })
		rise.Completed:Once(function()
			TweenService:Create(light, TweenInfo.new(0.55, Enum.EasingStyle.Quad), { Brightness = 0 }):Play()
		end)
		rise:Play()
	end
	Debris:AddItem(anchor, 1)

	for _ = 1, math.random(4, 6) do
		local s = 0.4 + math.random() * 0.4
		local chunk = Instance.new("Part")
		chunk.Size = Vector3.new(s, s, s)
		chunk.Color = color
		chunk.Material = Enum.Material.Slate
		chunk.CanCollide = false
		chunk.CanQuery = false
		chunk.CanTouch = false
		chunk.Massless = true
		chunk.Position = position + Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 3
		chunk.Parent = workspace
		chunk.AssemblyLinearVelocity = Vector3.new(math.random(-18, 18), math.random(14, 28), math.random(-18, 18))
		chunk.AssemblyAngularVelocity = Vector3.new(math.random(-12, 12), math.random(-12, 12), math.random(-12, 12))
		TweenService:Create(chunk, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Size = Vector3.new(0.05, 0.05, 0.05),
			Transparency = 1,
		}):Play()
		Debris:AddItem(chunk, 0.9)
	end
end)
