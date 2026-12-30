--!strict
-- Derin Maden: tüm oyun sayıları burada. Sunucu ve istemci aynı tabloyu okur.
-- Sunucu istemciden asla fiyat/miktar almaz; sadece id alır.

local Config = {}

Config.BLOCK = 4 -- stud
Config.MINE_W = 24 -- sütun (x ve z); 24 * 4 = 96 stud, yüzey modeli buna göre kurulu
Config.MINE_DEPTH = 60 -- blok
Config.MINE_TOP_Y = 0 -- maden ağzının yüksekliği
Config.MINE_RESET_SECONDS = 12 * 60
Config.MINE_RESET_FRACTION = 0.6 -- bu oranda kazılınca erken yenile
Config.MINE_REACH = 20 -- stud; oyuncu-blok azami mesafe
Config.AUTO_MINE_UNLOCK = 250 -- toplam kırılan blok; oto-kazma butonu açılır
Config.INDEX_BONUS_PER_ORE = 2 -- keşfedilen her cevher için satışa +%

-- Madenler. value = satış fiyatı, hp = kaç vuruş gücü
Config.ores = {
	Dirt = { name = "Toprak", value = 1, hp = 1, color = Color3.fromRGB(150, 108, 74), material = "Ground", rarity = "Sıradan" },
	Stone = { name = "Taş", value = 2, hp = 2, color = Color3.fromRGB(148, 148, 156), material = "Slate", rarity = "Sıradan" },
	Coal = { name = "Kömür", value = 5, hp = 3, color = Color3.fromRGB(52, 50, 56), material = "Basalt", rarity = "Sıradan" },
	Copper = { name = "Bakır", value = 12, hp = 4, color = Color3.fromRGB(222, 128, 74), material = "CorrodedMetal", rarity = "Orta" },
	Granite = { name = "Granit", value = 6, hp = 5, color = Color3.fromRGB(168, 120, 120), material = "Granite", rarity = "Sıradan" },
	Iron = { name = "Demir", value = 30, hp = 7, color = Color3.fromRGB(196, 186, 176), material = "DiamondPlate", rarity = "Orta" },
	Gold = { name = "Altın", value = 80, hp = 10, color = Color3.fromRGB(255, 204, 64), material = "Foil", rarity = "Nadir", glow = true },
	Emerald = { name = "Zümrüt", value = 250, hp = 16, color = Color3.fromRGB(64, 230, 140), material = "Glass", rarity = "Nadir", glow = true },
	Amethyst = { name = "Ametist", value = 600, hp = 24, color = Color3.fromRGB(176, 110, 255), material = "Glass", rarity = "Çok Nadir", glow = true },
	LavaCrystal = { name = "Lav Kristali", value = 2000, hp = 40, color = Color3.fromRGB(255, 96, 40), material = "Neon", rarity = "Efsanevi", glow = true },
}

-- Katmanlar: derinlik aralığı (1 = en üst) ve ağırlıklar (toplam 100)
-- Derine indikçe değer artar: her ~10 blokta yeni bir katman, en pahalı madenler en dipte.
-- Yüzey kısa tutuldu ki oyuncu ilk dakikalarda "aşağısı daha değerli" hissini yaşasın.
Config.layers = {
	{
		name = "Yüzey Kayası", from = 1, to = 6,
		ambient = Color3.fromRGB(150, 140, 125),
		outcomes = { { id = "Dirt", weight = 55 }, { id = "Stone", weight = 30 }, { id = "Coal", weight = 13 }, { id = "Copper", weight = 2 } },
	},
	{
		name = "Bakır Damarı", from = 7, to = 16,
		ambient = Color3.fromRGB(130, 110, 90),
		outcomes = { { id = "Stone", weight = 35 }, { id = "Coal", weight = 30 }, { id = "Copper", weight = 28 }, { id = "Iron", weight = 7 } },
	},
	{
		name = "Demir Ocağı", from = 17, to = 28,
		ambient = Color3.fromRGB(115, 100, 95),
		outcomes = { { id = "Granite", weight = 35 }, { id = "Copper", weight = 20 }, { id = "Iron", weight = 33 }, { id = "Gold", weight = 11 }, { id = "Emerald", weight = 1 } },
	},
	{
		name = "Kristal Mağarası", from = 29, to = 44,
		ambient = Color3.fromRGB(95, 80, 120),
		outcomes = {
			{ id = "Granite", weight = 30 }, { id = "Iron", weight = 25 }, { id = "Gold", weight = 25 },
			{ id = "Emerald", weight = 14 }, { id = "Amethyst", weight = 5 }, { id = "LavaCrystal", weight = 1 },
		},
	},
	{
		name = "Lav Çekirdeği", from = 45, to = 60,
		ambient = Color3.fromRGB(130, 70, 50),
		outcomes = {
			{ id = "Granite", weight = 25 }, { id = "Gold", weight = 28 }, { id = "Emerald", weight = 24 },
			{ id = "Amethyst", weight = 16 }, { id = "LavaCrystal", weight = 7 },
		},
	},
}

-- Kristal Damarı olayı: her yenilemede bu kadar nadir blok garanti
Config.CRYSTAL_VEIN_COUNT = 6
Config.CRYSTAL_VEIN_ORES = { "Gold", "Emerald", "Amethyst" }

-- Kazmalar: power = vuruş gücü, cooldown = vuruşlar arası saniye
Config.pickaxeOrder = { "Rusty", "Iron", "Steel", "Golden", "Diamond", "Crystal", "Lava" }
Config.pickaxes = {
	Rusty = { name = "Paslı Kazma", power = 1, cooldown = 0.38, price = 0, color = Color3.fromRGB(140, 90, 60) },
	Iron = { name = "Demir Kazma", power = 2, cooldown = 0.34, price = 150, color = Color3.fromRGB(200, 200, 205) },
	Steel = { name = "Çelik Kazma", power = 4, cooldown = 0.30, price = 900, color = Color3.fromRGB(120, 150, 180) },
	Golden = { name = "Altın Kazma", power = 7, cooldown = 0.26, price = 5000, color = Color3.fromRGB(255, 205, 70) },
	Diamond = { name = "Elmas Kazma", power = 12, cooldown = 0.21, price = 30000, color = Color3.fromRGB(110, 230, 255) },
	Crystal = { name = "Kristal Kazma", power = 20, cooldown = 0.17, price = 150000, color = Color3.fromRGB(190, 120, 255) },
	Lava = { name = "Lav Kazma", power = 35, cooldown = 0.12, price = 800000, color = Color3.fromRGB(255, 100, 40) },
}

-- Çantalar
Config.backpackOrder = { "Sack", "Leather", "Canvas", "Miner", "Reinforced", "Cart" }
Config.backpacks = {
	Sack = { name = "Bez Torba", capacity = 20, price = 0 },
	Leather = { name = "Deri Çanta", capacity = 50, price = 100 },
	Canvas = { name = "Kanvas Çanta", capacity = 120, price = 700 },
	Miner = { name = "Madenci Çantası", capacity = 300, price = 4000 },
	Reinforced = { name = "Takviyeli Çanta", capacity = 800, price = 25000 },
	Cart = { name = "Maden Vagonu", capacity = 2500, price = 150000 },
}

-- Görevler (sıralı). kind: mine|sell|depth|ore|pickaxe|backpack|earn|drill. Ödül para; rebirth ile (1+rebirths) çarpılır.
-- rel = ilerleme görev başındaki taban değerden sayılır (sonsuz döngü görevleri).
export type Quest = {
	kind: string, target: number, reward: number, text: string,
	ore: string?, pickaxe: string?, backpack: string?, rel: boolean?,
}
Config.quests = {
	{ kind = "mine", target = 10, reward = 20, text = "10 blok kaz" },
	{ kind = "sell", target = 1, reward = 30, text = "Yüzeydeki satış alanına basıp çantanı sat" },
	{ kind = "backpack", target = 1, reward = 50, backpack = "Leather", text = "Deri Çanta satın al" },
	{ kind = "pickaxe", target = 1, reward = 90, pickaxe = "Iron", text = "Demir Kazma satın al" },
	{ kind = "depth", target = 7, reward = 120, text = "7. derinliğe in (Bakır Damarı)" },
	{ kind = "ore", target = 1, reward = 150, ore = "Copper", text = "Bir Bakır bul" },
	{ kind = "drill", target = 1, reward = 200, text = "1 Matkap satın al" },
	{ kind = "mine", target = 100, reward = 250, text = "Toplam 100 blok kaz" },
	{ kind = "ore", target = 1, reward = 350, ore = "Iron", text = "Bir Demir bul" },
	{ kind = "pickaxe", target = 1, reward = 700, pickaxe = "Steel", text = "Çelik Kazma satın al" },
	{ kind = "earn", target = 3000, reward = 800, text = "3.000 paraya ulaş" },
	{ kind = "depth", target = 17, reward = 1000, text = "17. derinliğe in (Demir Ocağı)" },
	{ kind = "ore", target = 1, reward = 1500, ore = "Gold", text = "Bir Altın bul" },
	{ kind = "depth", target = 29, reward = 3000, text = "29. derinliğe in (Kristal Mağarası)" },
	{ kind = "ore", target = 1, reward = 5000, ore = "Emerald", text = "Bir Zümrüt bul" },
} :: { Quest }

-- Liste bitince sonsuz tekrar: k. görev = 300*k blok kaz
function Config.questAt(i: number): Quest
	local q = Config.quests[i]
	if q then return q end
	local k = i - #Config.quests
	return { kind = "mine", target = 300 * k, reward = 2000 * k, text = (300 * k) .. " blok kaz", rel = true }
end

-- Seviyeli yükseltmeler (EconomyMath.levelCost)
Config.upgrades = {
	Drill = { name = "Matkap", desc = "Tesisine matkap ekler: saniyede +2 para", currency = "Coins", baseCost = 60, costGrowth = 1.15, incomePerLevel = 2, maxLevel = 50 },
	SellBonus = { name = "Satış Ustalığı", desc = "Satış fiyatı +%5", currency = "Coins", baseCost = 250, costGrowth = 1.3, percentPerLevel = 5, maxLevel = 20 },
}

Config.rebirth = { baseRequirement = 25000, requirementGrowth = 1.8, multiplierPerRebirth = 0.5 }
Config.offline = { maxHours = 8, efficiency = 0.5 }
Config.daily = { baseCoins = 100, maxStreak = 7, cooldownHours = 20, resetHours = 48 }

-- Robux ürünleri. id = 0 ise henüz oluşturulmadı: buton "Yakında" gösterir.
Config.passes = {
	Double = { id = 2116844206, name = "2x Para", desc = "Tüm satış ve matkap gelirin iki katı", attr = "PassDouble" },
	VIP = { id = 2116970128, name = "VIP", desc = "x1.25 gelir ve altın VIP etiketi", attr = "PassVIP" },
	AutoSell = { id = 2117528180, name = "Otomatik Satış", desc = "Çanta dolunca her yerde otomatik satar", attr = "PassAutoSell" },
	MegaBag = { id = 2116916186, name = "Mega Çanta", desc = "Çanta kapasiten 3 katı", attr = "PassMegaBag" },
}
Config.products = {
	-- coins, rebirth başına çarpılır (geç oyunda da değerli kalsın)
	{ key = "CoinsS", id = 3743098851, name = "Kese Para", coins = 2500 },
	{ key = "CoinsM", id = 3743098863, name = "Sandık Para", coins = 15000 },
	{ key = "CoinsL", id = 3743098879, name = "Hazine Para", coins = 100000 },
}

function Config.layerForDepth(d: number)
	for _, layer in Config.layers do
		if d >= layer.from and d <= layer.to then
			return layer
		end
	end
	return Config.layers[#Config.layers]
end

return Config
