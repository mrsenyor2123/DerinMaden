# Derin Maden — Tasarım (v1)

Tarih: 2026-12-10. Roblox simülatör/tycoon. Hedef: Robux ile satış (Game Pass + Developer Product).

## Neden / hedef
Oyuncu madene iner, blok kırar, madeni çantasına doldurur, yüzeyde satar, parayla daha iyi kazma/çanta
ve kendi tesisindeki matkapları alır. Matkaplar oyuncu yokken de kazandırır. Rebirth ile kalıcı çarpan.
Başarı: oyuncu ilk 10 dakikada 3+ yükseltme alır, ertesi gün çevrimdışı kazanç + günlük ödül için döner.

## Kendi tarzımız
- **Fener mekaniği:** Derinleştikçe mağara kararır; kazmalar ve kristaller ışık verir. Derin katmanlar
  sıcak/turuncu kristal ışığıyla "rahatlatıcı mağara" havası.
- **Kristal Damarı olayı:** Her maden yenilemesinde birkaç nadir kristal bloğu parlayarak çıkar ve
  sunucuya duyurulur (ortak heyecan, oyuncuyu oyunda tutar).
- Görsel stil: Roblox'ta en çok tutulan **yumuşak, parlak, stilize** görünüm (SmoothPlastic, pastel
  yüzey, yumuşak gölge, hafif bloom) + mağarada ayrıntılı kaya/kristal malzemeleri.

## Bilinçli kararlar (oyuncu verisine dayalı genel eğilim)
- Kazma/çanta **kırılmaz/aşınmaz**: popüler simülatörlerde dayanıklılık yok; oyuncular aşınmayı ceza
  olarak görür. Sınır, çanta kapasitesi ve blok sertliği ile sağlanır.
- Karakter: oyuncunun **kendi Roblox avatarı** (en çok tercih edilen; zorla kostüm giydirilmez).
- Kaynak sıklığı: sıradan %50-60, orta %20-30, nadir %3-12, çok nadir %1-2 (katmana göre).
- Robux ile rastgele kutu YOK (ülke kuralları). Takas ve PvP yok.

## Sistemler (v1)
1. Maden: 24x24 sütun, 60 blok derinlik, 4 stud blok (genişlik yine 96 stud). Tembel üretim: sadece açığa çıkan bloklar var.
   5 katman. 12 dakikada bir (veya %60 kazılınca) yenilenir; oyuncular yüzeye ışınlanır.
2. Kazma: Tool. Tıkla/basılı tut. Sunucu doğrular: mesafe ≤ 20, bekleme süresi, sertlik.
3. Çanta: kapasite; doluyken kazmaya devam edilir ama cevher yere düşer (oyuncu başına en çok 80, maden yenilenince silinir). Sahibi çantada yer açıp 7 stud yakınına gelince otomatik toplar. Satış: yüzeydeki satış alanına basınca.
   Katmanlar (blok derinliği): Yüzey 1-6, Bakır 7-16, Demir Ocağı 17-28, Kristal Mağarası 29-44, Lav Çekirdeği 45-60.
4. Mağaza: kazmalar, çantalar, yükseltmeler (Matkap = pasif gelir, Satış Bonusu = satış %).
5. Tesis: 6 arsa. Oyuncunun Matkap seviyesi kadar matkap arsada görünür (en çok 10 model).
6. Rebirth: para, kazma, çanta, yükseltmeler sıfırlanır; +%50 kalıcı çarpan.
7. Günlük ödül (7 günlük seri), çevrimdışı gelir (8 saat, %50).
8. Kayıt: DataStore, anahtar "User_<UserId>", oturum kilidi, UpdateAsync, BindToClose.
9. Game Pass: 2x Para, VIP (x1.25 + isim etiketi), Otomatik Satış, Mega Çanta (x3 kapasite).
   Developer Product: 3 para paketi. ID'ler Config'de, 0 = henüz yok (buton "Yakında").

## Ortak sözleşme (sunucu ↔ istemci)
ReplicatedStorage.Shared: EconomyMath, Config.
ReplicatedStorage.Remotes:
- `Mine` (C→S, block: BasePart)
- `Buy` (C→S, kind: "Pickaxe"|"Backpack"|"Upgrade", id: string)
- `Rebirth` (C→S), `ClaimDaily` (C→S)
- `Effect` (S→tümü, position: Vector3, color: Color3, oreId: string, userId: number, value: number) — userId kazan oyuncu, value o cevherin güncel satış değeri
- `Notify` (S→C, text: string, kind: "info"|"good"|"bad")
Oyuncu attribute'ları (sunucu yazar, istemci okur): Coins, Rebirths, Pickaxe (id), Backpack (id),
Capacity, BagCount, BagJson (ore→adet JSON), LvlDrill, LvlSellBonus, IncomePerSec, Multiplier,
DailyReady (bool), DailyStreak, OwnedPickaxes (JSON liste), OwnedBackpacks (JSON liste),
PassDouble, PassVIP, PassAutoSell, PassMegaBag (bool), DataLoaded (bool).
İstatistik: MinedTotal, MaxDepth (derinlik = blok seviyesi), LastOre (id), LastOreValue, BagValue (çanta şimdi satılsa),
Discovered (JSON ore id listesi), AutoMineUnlocked (bool, MinedTotal >= 250).
Görev: QuestIndex, QuestText, QuestProgress, QuestTarget, QuestReward.
Workspace.Mine.Blocks içindeki bloklar: attribute Ore, HP, MaxHP.

## Koleksiyon, görevler, oto-kazma (v2 kayıt)
- Koleksiyon: ilk bulunan her cevher +%2 satış (Satış Ustalığı ile toplanır); rebirth'te sıfırlanmaz.
- Görevler (Config.quests, sıralı, ödül para x(1+rebirth)): kazma/satış/çanta/derinlik/cevher bul/matkap/para biriktir.
  15 adım sonra sonsuz "300*k blok kaz". Sunucu her olayda (kırma, satış, satın alma, rebirth, giriş) ilerletir.
- Kayıt v=2: stats {mined, sold, maxDepth, questBase}, quest, discovered. v1 kayıtlar varsayılanla yüklenir.
  Rebirth görev/istatistik/koleksiyonu sıfırlamaz.
- Oto-Kazma 250 blok kırınca açılır (istemci butonu AutoMineUnlocked'a bakar).
- Tempo: Paslı kazma 0.38 sn ... Lav 0.12 sn; ilk yükseltme ~1 dk, Demir Kazma ~2-3 dk hedefi.

## v2 ekleri (2026-12-11)
- Küresel liderlik tablosu: Server/Leaderboard.server.luau, OrderedDataStore "EnZenginler" ilk 10, 60 sn'de bir; yüzeyde workspace.Surface.Leaderboard.
- Oto-Kazma: imleç menzildeki bloktaysa onu, yoksa alt/ön/en yakın bloğu kazar; kazma elde değilse kendisi kuşanır.
- HUD sağ sütunu tek UIListLayout (rightStack, en-boy 0.5 sınırı): derinlik, yenileme, Son Maden, Oto-Kazma, Yüzeye Çık.
- Görseller: gorseller/ (kapak 1920x1080, simge 512, pass/ürün simgeleri). Kapak sahnesi ServerStorage.CoverScene'de saklı.

## Yapılmayanlar (sonraya)
Ses (güvenilir ses ID'leri seçilmeli), evcil hayvan, takas, çoklu dil.
