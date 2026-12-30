-- Oyuncu verisi: DataStore + oturum kilidi. Anahtar "User_<UserId>" (RTBF uyumlu).
-- Kilit: başka bir sunucu son 10 dk içinde yazdıysa bekle; o sunucunun eski kopyası yenisini ezemez.
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")

local Data = {}

local LOCK_SECONDS = 600
local okStore, store = pcall(function()
	return DataStoreService:GetDataStore("DerinMaden_v1")
end)
if not okStore then
	warn("[Data] DataStore açılamadı:", store)
	store = nil
end

local function keyFor(player: Player): string
	return "User_" .. player.UserId
end

-- Döner: (true, data|nil)  veya (false, hata). data nil = yeni oyuncu.
function Data.load(player: Player): (boolean, any)
	if not store then
		return false, "DataStore yok"
	end
	local jobId = game.JobId
	local lastErr = nil
	for attempt = 1, 6 do
		local lockedByOther = false
		local loaded = nil
		local ok, err = pcall(function()
			store:UpdateAsync(keyFor(player), function(old)
				lockedByOther = false
				if type(old) == "table" and type(old.lock) == "table"
					and old.lock.job ~= jobId and type(old.lock.t) == "number"
					and os.time() - old.lock.t < LOCK_SECONDS and attempt < 6 then
					lockedByOther = true
					return nil -- yazma iptal; diğer sunucunun kaydetmesini bekle
				end
				local data = if type(old) == "table" then old else nil
				local stored = data or {}
				stored.lock = { job = jobId, t = os.time() }
				loaded = data
				return stored, { player.UserId }
			end)
		end)
		if ok and not lockedByOther then
			if loaded then
				loaded.lock = nil
			end
			return true, loaded
		end
		lastErr = if ok then "başka sunucuda kilitli" else err
		if not player.Parent then
			return false, "oyuncu ayrıldı"
		end
		task.wait(if ok then 6 else 2 ^ attempt)
	end
	return false, lastErr
end

-- data: düz tablo (kopyası saklanır). release=true kilidi bırakır (çıkışta).
function Data.save(player: Player, data: { [string]: any }, release: boolean): boolean
	if not store then
		return false
	end
	local jobId = game.JobId
	local userId = player.UserId
	local payload = table.clone(data)
	payload.lock = if release then nil else { job = jobId, t = os.time() }
	for attempt = 1, 3 do
		local stolen = false
		local ok, err = pcall(function()
			store:UpdateAsync("User_" .. userId, function(old)
				stolen = false
				if type(old) == "table" and type(old.lock) == "table" and old.lock.job ~= jobId then
					stolen = true -- başka sunucu sahiplendi: eski veriyle ezme
					return nil
				end
				return payload, { userId }
			end)
		end)
		if ok then
			if stolen then
				warn("[Data] Kayıt atlandı, kilit başka sunucuda:", userId)
				return false
			end
			return true
		end
		warn("[Data] Kayıt hatası", userId, err)
		if attempt < 3 then
			task.wait(attempt * 2)
		end
	end
	return false
end

-- Küresel liderlik: Roblox oyuncu listesindeki Global/Arkadaşlar sekmesi bu mağazayı okur
-- (Creator Hub'da "EnZenginler" kaydedilip Active leaderboard açılmalı).
local okBoard, board = pcall(function()
	return DataStoreService:GetOrderedDataStore("EnZenginler")
end)
function Data.saveScore(player: Player, earned: number)
	if not okBoard then return end
	local value = math.floor(math.clamp(earned, 0, 2 ^ 53))
	pcall(function()
		board:SetAsync(tostring(player.UserId), value)
	end)
end

Data.isStudio = RunService:IsStudio()
Data.available = store ~= nil

return Data
