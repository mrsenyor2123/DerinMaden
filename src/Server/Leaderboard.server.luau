-- Yüzeydeki "En Zenginler" panosu: küresel ilk 10 (toplam kazanılan para). Dakikada bir yenilenir.
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local EconomyMath = require(ReplicatedStorage.Shared.EconomyMath)

local board = workspace:WaitForChild("Surface"):WaitForChild("Leaderboard")
local rows = board:WaitForChild("Screen"):WaitForChild("Gui"):WaitForChild("Rows")
local okStore, store = pcall(DataStoreService.GetOrderedDataStore, DataStoreService, "EnZenginler")

local names: { [number]: string } = {}
local function nameOf(userId: number): string
	if names[userId] then return names[userId] end
	local ok, n = pcall(Players.GetNameFromUserIdAsync, Players, userId)
	names[userId] = if ok then n else "Madenci"
	return names[userId]
end

local function refresh()
	if not okStore then return end
	local ok, pages = pcall(store.GetSortedAsync, store, false, 10)
	if not ok then
		warn("[Liderlik] okunamadı:", pages)
		return
	end
	local entries = pages:GetCurrentPage()
	for i = 1, 10 do
		local row = rows:FindFirstChild("Row" .. i)
		if row then
			local e = entries[i]
			local userId = e and tonumber(e.key)
			row.Name_.Text = if userId then nameOf(userId) else "—"
			row.Score.Text = if e then EconomyMath.formatNumber(e.value) else ""
		end
	end
end

while true do
	refresh()
	task.wait(60)
end
