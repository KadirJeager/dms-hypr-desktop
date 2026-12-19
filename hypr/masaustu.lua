-- Masaüstü davranışları: Wayfire'da alışılan davranışların Hyprland karşılıkları.
--
-- Kısayolların kendisi DMS'in yönettiği dms/binds-user.lua dosyasındadır ve
-- DMS Ayarları > Kısayollar'dan değiştirilir. Oradaki komutlar buradaki işlevleri
-- `hyprctl eval 'Masaustu.<işlev>(...)'` ile çağırır. Yalnız tek başına Super
-- (bırakınca başlatıcı) klavye olayına bağlı olduğundan burada tanımlıdır.
--
-- Pencere durumu (küçültülmüş, masaüstü için gizlenmiş) pencere etiketlerinde
-- tutulur; yapılandırma yeniden yüklense de kaybolmaz.
--
-- Hyprland'in Lua'ya vermediği girdiler (uygulamanın kendi küçült isteği, pencere sürükleme)
-- hypr-masaustu eklentisinden (hl.plugin.masaustu) gelir: eklenti Masaustu._kucult_istegi,
-- _surukle, _birak ve _surukleme_iptal işlevlerini çağırır. DMS katmanları (sürükleme önizlemesi,
-- Alt+Tab görünümü) eklentinin soket2'ye yazdığı "masaustu…" olaylarını dinler. Eklenti yüklü
-- değilse bu bölümler çağrılmaz, geri kalan her şey çalışır.

local M = {}
Masaustu = M

local ayar = {
	calisma_alani_sayisi = 3, -- Wayfire 3×1 ızgarası
	opaklik_adim = 0.05,
	opaklik_en_az = 0.1, -- Wayfire alpha min_value
	buyutec_adim = 0.25,
	buyutec_en_fazla = 8,
	super_sure_ms = 400, -- Wayfire modifier_binding_timeout
	super_komut = "dms ipc call spotlight toggle",
	denetim_aralik_ms = 50, -- düğme vurgusu ve bağlı boyutlandırma denetimi (20 Hz)
	hizli_aralik_ms = 16, -- yaslanmış pencere boyutlanırken akıcı takip (60 Hz)
	hizli_tik = 60, -- boyutlandırma bittikten sonra hızlı denetimin sürdüğü tik sayısı (≈1 sn)
}

-- Başlık çubuğu: boştayken tema renginde (DMS M3 rolleri) yuvarlak simge düğmeleri. Üzerine
-- gelince düğme 4 px büyür ve trafik ışığı rengini alır, pencerenin bütün kenarlığı da o renge
-- boyanır; basılıyken yuvarlatılmış kareye (8 px köşe) döner. Geçişler Hyprland "border"
-- animasyonunu, yani DMS hareket ayarlarındaki dms_efekt eğrisini kullanır.
local CUBUK = { yukseklik = 30, dugme = 22, kenar_bosluk = 8, dugme_bosluk = 4, yazi_boyu = 11, buyume = 4, basili_kose = 8 }

-- Solda kapat, küçült, büyüt. Simgeler Material Symbols Rounded'dan (Arch:
-- ttf-material-symbols-variable; kod noktaları close, remove, crop_square). Yazı tipi yoksa ya da
-- eklenti eski sürümse yedek Unicode simgesi çizilir; aksi hâlde kod noktası başka yazı tipinin
-- özel kullanım simgesine düşer. Boştaki renk rolleri masaustu-renkler.lua'dadır.
local SIMGE_YAZI_TIPI = "Material Symbols Rounded"
local DUGMELER = {
	{ ad = "kapat", renk = "rgb(ff5f57)", simge_renk = "rgb(4d0000)", simge = utf8.char(0xE5CD), yedek = "✖", eylem = [[hyprctl eval 'hl.dispatch(hl.dsp.window.close({ window = "address:%window%" }))']] },
	{ ad = "kucult", renk = "rgb(febc2e)", simge_renk = "rgb(5a3d00)", simge = utf8.char(0xE15B), yedek = "━", eylem = [[hyprctl eval 'Masaustu.kucult("address:%window%")']] },
	{ ad = "buyut", renk = "rgb(28c840)", simge_renk = "rgb(004d0f)", simge = utf8.char(0xE3C6), yedek = "🗖", eylem = [[hyprctl eval 'Masaustu.buyut("address:%window%")']] },
}

local GIZLI = "special:gizli"
local ETIKET_KUCUK = "kucuk"
local ETIKET_KUCUK_ALAN = "kucuk-alan-"
local ETIKET_MASAUSTU = "masaustu-" -- + çalışma alanı kimliği
local ETIKET_CUBUKSUZ = "cubuksuz"
local ETIKET_OTO_CUBUKSUZ = "oto-cubuksuz"
local ETIKET_CUBUKLU = "cubuklu"
local ETIKET_YASLI = "yasli" -- Super+ok ya da kenara bırakarak yaslanmış (bağlı boyutlandırmaya katılır)

-- İstemci taraflı süsleme (CSD) algılaması masaustu eklentisi tarafından protokol düzeyinde
-- yapılır (xdg-decoration, kde-server-decoration, X11 _MOTIF_WM_HINTS / suggestsNoBorder) ve
-- oto-cubuksuz etiketiyle uygulanır. Bu listeler yalnız istisnai durumlar içindir:
-- CUBUKSUZ_SINIFLAR her zaman çubuksuz, CUBUKLU_SINIFLAR her zaman çubuklu (kaçış kapısı).
local CUBUKSUZ_SINIFLAR = {
	[[^chrome-.+$]], -- Chrome PWA pencereleri (profil custom_chrome_frame ayarından bağımsız)
}
local CUBUKLU_SINIFLAR = {}

-- Olay işleyicileri hiçbir zaman hata fırlatmaz. Hyprland 0.56.2 kapanırken pencereleri yok
-- ederken de olay yayımlar; o anda işleyiciden çıkan hata zaten yok edilmiş bildirim
-- katmanına yazılmaya çalışılır ve Hyprland çöker (çıkışta SIGSEGV, 2026-10-05 doğrulandı).
local function olay(isleyici)
	return function(...)
		local tamam, hata = pcall(isleyici, ...)
		if not tamam then
			print("masaustu: olay işleyicisi hatası: " .. tostring(hata))
		end
	end
end

local function etiketi_var(w, etiket)
	for _, t in ipairs(w.tags or {}) do
		if t == etiket or t == etiket .. "*" then
			return true
		end
	end
	return false
end

local function cubuksuz_mu(w)
	if etiketi_var(w, ETIKET_CUBUKLU) then
		return false
	end
	return etiketi_var(w, ETIKET_CUBUKSUZ) or etiketi_var(w, ETIKET_OTO_CUBUKSUZ)
end

function M._susleme(adres, csd)
	local w = hl.get_window("address:" .. tostring(adres):gsub("^address:", ""))
	if not w then
		return
	end
	local var = etiketi_var(w, ETIKET_OTO_CUBUKSUZ)
	if csd and not var then
		hl.dispatch(hl.dsp.window.tag({ tag = "+" .. ETIKET_OTO_CUBUKSUZ, window = w }))
	elseif not csd and var then
		hl.dispatch(hl.dsp.window.tag({ tag = "-" .. ETIKET_OTO_CUBUKSUZ, window = w }))
	end
end

local function gizli_mi(w)
	return w and w.workspace and w.workspace.name == GIZLI
end

local function bizim_etiketler(w)
	local liste = {}
	for _, t in ipairs(w.tags or {}) do
		if t == ETIKET_KUCUK or t:sub(1, #ETIKET_KUCUK_ALAN) == ETIKET_KUCUK_ALAN or t:sub(1, #ETIKET_MASAUSTU) == ETIKET_MASAUSTU then
			liste[#liste + 1] = t
		end
	end
	return liste
end

-- DMS katmanlarına soket2 üzerinden bildirim (hypr-masaustu eklentisi yüklüyse).
local function bildir(olay, veri)
	if hl.plugin.masaustu ~= nil then
		hl.plugin.masaustu.bildir(olay, veri)
	end
end

local function one_getir(w)
    if hl.plugin.masaustu and hl.plugin.masaustu.one_getir then
        hl.plugin.masaustu.one_getir(w.address)
    else
        hl.dispatch(hl.dsp.window.alter_zorder({ mode = "top", window = w }))
    end
end

local function gizliyi_kapat()
	local ozel = hl.get_active_special_workspace()
	if ozel and ozel.name == GIZLI then
		hl.dispatch(hl.dsp.workspace.toggle_special("gizli"))
	end
end

local function geri_getir(w, alan, hedef)
	local kucuktu = etiketi_var(w, ETIKET_KUCUK)
	for _, t in ipairs(bizim_etiketler(w)) do
		hl.dispatch(hl.dsp.window.tag({ tag = "-" .. t, window = w }))
	end
	hl.dispatch(hl.dsp.window.move({ workspace = alan or hl.get_active_workspace(), follow = false, window = w }))
	if kucuktu and hl.plugin.masaustu and hl.plugin.masaustu.geri_getir then
		hl.plugin.masaustu.geri_getir(w.address, hedef)
	end
	bildir("masaustupenceredurum", w.address)
end

-- All explicit selections restore before focusing, including the shrinking interval.
-- Keep cycle ownership separate: selecting a card ends it, keyboard cycling does not.
local function etkinlestir(w, alan, hedef)
    if not w or not w.mapped then return false end
    if gizli_mi(w) or etiketi_var(w, ETIKET_KUCUK) then
        geri_getir(w, alan or hl.get_active_workspace(), hedef)
        gizliyi_kapat()
    end
    hl.dispatch(hl.dsp.focus({ window = w }))
    one_getir(w)
    return true
end

local function alana_ait(w, alan)
    if not w.mapped or w.hidden or not w.workspace then return false end
    if w.workspace.id == alan or w.pinned then return true end
    return gizli_mi(w) and (etiketi_var(w, ETIKET_KUCUK_ALAN .. alan) or etiketi_var(w, ETIKET_MASAUSTU .. alan))
end

local function gizle(w, etiket)
	if etiket == ETIKET_KUCUK and w.workspace and not w.workspace.special then
		hl.dispatch(hl.dsp.window.tag({ tag = "+" .. ETIKET_KUCUK_ALAN .. w.workspace.id, window = w }))
	end
	hl.dispatch(hl.dsp.window.tag({ tag = "+" .. etiket, window = w }))
	hl.dispatch(hl.dsp.window.move({ workspace = GIZLI, follow = false, window = w }))
	bildir("masaustupenceredurum", w.address)
end

-- Tek başına Super: başka tuş, tekerlek ya da süre aşımı araya girerse iptal.
local super = { iptal = true, zamanlayici = nil }
local SUPER_TUSLARI = { [133] = true, [134] = true } -- XKB: Super_L, Super_R
local ALT_TUSLARI = { [64] = true, [108] = true } -- XKB: Alt_L, Alt_R

local function super_iptal()
	super.iptal = true
end

-- Alt+Tab (Wayfire switcher): Alt basılıyken her Tab son kullanılma sırasında bir sonraki
-- pencereye geçer; Alt bırakılınca seçim kalır. Liste ilk basışta dondurulur, çünkü odak
-- değiştikçe Hyprland'in odak geçmişi de değişir. Alt-harita kullanılmaz: Alt'ın bırakılışı
-- kaçırılırsa bütün kısayollar kilitli kalırdı; burada en kötü durumda liste sıfırlanmaz.
-- Her geçişte DMS'teki Alt+Tab görünümüne liste ve seçili pencere bildirilir
-- ("masaustugecis>>goster,<ekran>,<seçili>,<adres>,…"); Alt bırakılınca "bitir" gider.
local gecis = nil

local function gecisi_bildir()
	local ekran = hl.get_active_monitor()
	bildir("masaustugecis", "goster," .. (ekran and ekran.name or "") .. "," .. gecis.liste[gecis.sira] .. "," .. table.concat(gecis.liste, ","))
end

function M.pencere_gecis(yon)
    local alan = hl.get_active_workspace()
    if not alan then return end
    if gecis and gecis.alan ~= alan.id then gecis = nil end
    if not gecis then
        local pencereler = {}
        for _, w in ipairs(hl.get_windows({ mapped = true })) do
            if alana_ait(w, alan.id) then pencereler[#pencereler + 1] = w end
        end
        if #pencereler == 0 then return end
        table.sort(pencereler, function(a, b)
            return a.focus_history_id < b.focus_history_id
        end)
        local aktif, adresler, sira = hl.get_active_window(), {}, nil
        for i, w in ipairs(pencereler) do
            adresler[i] = w.address
            if aktif and aktif.address == w.address then sira = i end
        end
        -- With no active eligible window, the first press selects the newest.
        gecis = { liste = adresler, sira = sira or (yon > 0 and 0 or 2), alan = alan.id }
    end
    -- Skip closed/moved candidates, preserving the frozen MRU order.
    for _ = 1, #gecis.liste do
        gecis.sira = ((gecis.sira - 1 + yon) % #gecis.liste) + 1
        local w = hl.get_window("address:" .. gecis.liste[gecis.sira])
        if w and alana_ait(w, gecis.alan) and etkinlestir(w, alan) then
            gecisi_bildir()
            return
        end
    end
    gecis = nil
    bildir("masaustugecis", "bitir")
end

--- Genel görünüm için güncel ekran ve çalışma alanı.
function M.genel_gorunum(kapsam)
	if kapsam ~= "alan" and kapsam ~= "tumu" then return end
	local ekran = hl.get_active_monitor()
	local alan = ekran and hl.get_active_workspace(ekran)
	if ekran and alan then
		bildir("masaustugenel", kapsam .. "," .. ekran.name .. "," .. alan.id)
	end
end

--- Alt+Tab görünümünde tıklanan pencereye geçer ve geçişi bitirir.
function M.gecis_sec(adres, hedef)
	local w = hl.get_window("address:" .. adres)
	gecis = nil
	bildir("masaustugecis", "bitir")
	etkinlestir(w, hl.get_active_workspace(), hedef)
end

function M._tus_olayi(kod, _, durum)
	if durum == 0 and ALT_TUSLARI[kod] then
		gecis = nil
		-- Her bırakışta gönderilir: yapılandırma geçiş sürerken yeniden yüklendiyse görünüm yine kapansın.
		bildir("masaustugecis", "bitir")
		return
	end
	if durum ~= 1 then
		return
	end
	if SUPER_TUSLARI[kod] then
		super.iptal = false
		if super.zamanlayici then
			super.zamanlayici:set_enabled(false)
		end
		super.zamanlayici = hl.timer(super_iptal, { timeout = ayar.super_sure_ms, type = "oneshot" })
	else
		super_iptal()
	end
end

function M._super_birakildi()
	local calistir = not super.iptal
	super_iptal()
	if calistir then
		hl.exec_cmd(ayar.super_komut)
	end
end

hl.on("input.keyboard.key", olay(M._tus_olayi))
-- Bağlantı (locked=false) kilit ekranında çalışmaz; karar tuş olayındaki iptal durumuna göre verilir.
hl.bind("SUPER + Super_L", M._super_birakildi, { release = true, description = "Uygulama çekmecesi (Super'e tek basış)" })
hl.bind("SUPER + Super_R", M._super_birakildi, { release = true, description = "Uygulama çekmecesi (Super'e tek basış)" })
hl.bind("ALT + Tab", function()
	M.pencere_gecis(1)
end, { description = "Sonraki pencere (Alt basılıyken)" })
hl.bind("ALT + SHIFT + Tab", function()
	M.pencere_gecis(-1)
end, { description = "Önceki pencere (Alt basılıyken)" })

--- Pencereyi küçültür; dock'tan, Alt+Tab'dan ya da genel görünümden seçilince geri gelir.
function M.kucult(secici, hedef)
	local w = secici and hl.get_window(secici) or hl.get_active_window()
	if not w or not w.workspace or w.workspace.special then
		return
	end
	if etiketi_var(w, ETIKET_KUCUK) then
		return
	end
	hl.dispatch(hl.dsp.window.tag({ tag = "+" .. ETIKET_KUCUK_ALAN .. w.workspace.id, window = w }))
	hl.dispatch(hl.dsp.window.tag({ tag = "+" .. ETIKET_KUCUK, window = w }))
	if hl.plugin.masaustu and hl.plugin.masaustu.kucult and hl.plugin.masaustu.kucult(w.address, hedef) then
		bildir("masaustupenceredurum", w.address)
		return
	end
	gizle(w, ETIKET_KUCUK)
end

-- Yerleşik çizim animasyonu tamamlandığında köprü çağırır.
function M._kucult_bitir(adres)
	local w = hl.get_window("address:" .. adres)
	if w and w.workspace and not w.workspace.special then
		gizle(w, ETIKET_KUCUK)
	end
end

function M._kucult_iptal(adres)
	local w = hl.get_window("address:" .. adres)
	if not w then return end
	for _, t in ipairs(bizim_etiketler(w)) do
		if t == ETIKET_KUCUK or t:sub(1, #ETIKET_KUCUK_ALAN) == ETIKET_KUCUK_ALAN then
			hl.dispatch(hl.dsp.window.tag({ tag = "-" .. t, window = w }))
		end
	end
	bildir("masaustupenceredurum", w.address)
end

-- Masaüstü gösterilmeden önce odaktaki pencere (çalışma alanı kimliği -> adres).
-- Yapılandırma yeniden yüklenirse kaybolur; o durumda en son odaklanan pencere seçilir.
local masaustu_odak = {}

--- Etkin ekranın çalışma alanındaki pencereleri gizler; tekrar çağrılınca geri getirir.
--- Daha önce küçültülmüş pencereler küçük kalır.
function M.masaustu(ekran_adi)
	local ekran = (ekran_adi and ekran_adi ~= "") and hl.get_monitor(ekran_adi) or hl.get_active_monitor()
	local alan = ekran and hl.get_active_workspace(ekran)
	if not alan then
		return
	end
	local etiket = ETIKET_MASAUSTU .. alan.id
	local gizliler = {}
	for _, w in ipairs(hl.get_windows()) do
		if etiketi_var(w, etiket) then
			gizliler[#gizliler + 1] = w
		end
	end
	if #gizliler > 0 then
		-- En son odaklanan en üste gelsin: en eskiden en yeniye geri getir.
		table.sort(gizliler, function(a, b)
			return a.focus_history_id > b.focus_history_id
		end)
		local odak = gizliler[#gizliler]
		for _, w in ipairs(gizliler) do
			geri_getir(w, alan)
			if w.address == masaustu_odak[alan.id] then
				odak = w
			end
		end
		masaustu_odak[alan.id] = nil
		hl.dispatch(hl.dsp.focus({ window = odak }))
		return
	end
	local aktif = hl.get_active_window()
	masaustu_odak[alan.id] = (aktif and aktif.workspace and aktif.workspace.id == alan.id) and aktif.address or nil
	for _, w in ipairs(hl.get_workspace_windows(alan)) do
		if not w.pinned and not etiketi_var(w, ETIKET_KUCUK) then
			gizle(w, etiket)
		end
	end
end

-- Gizli alandaki bir pencere odaklanınca (dock, Alt+Tab, genel görünüm) bulunulan alana döner.
hl.on("window.active", olay(function(w)
	if not gizli_mi(w) then
		return
	end
	geri_getir(w, hl.get_active_workspace())
	gizliyi_kapat()
	hl.dispatch(hl.dsp.focus({ window = w }))
end))

-- Uygulamanın kendi küçült düğmesi (xdg_toplevel.set_minimized, X11 iconic). Hyprland 0.56.2 bu
-- isteği okumaz; hypr-masaustu eklentisi yakalayıp buraya iletir. (Hyprland'in geliştirme
-- dalındaki "window.minimize" olayı yalnız görev çubuklarının isteğini taşır, bunu değil.)
function M._kucult_istegi(adres)
	M.kucult("address:" .. adres)
end

--- Etkin pencerenin büyütülmüş durumunu değiştirir (serbest pencerelerde de çalışır).
function M.buyut(secici)
	local w = secici and hl.get_window(secici) or hl.get_active_window()
	if w then
		hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle", window = w }))
	end
end

-- Serbest pencerenin iç kutusunu (kenarlık ve başlık çubuğu hariç) kurar. hl.dsp.window.resize
-- kutuyu merkezden büyütür; tek sayılı farkta konum yarım piksele düşer ve yuvarlama genişliği
-- 1 px saptırır. Eklenti yüklüyse kutu tek adımda verilir, değilse resize + move yapılır.
local function kutuya_yerlestir(w, x, y, gen, yuk)
	local eklenti = hl.plugin.masaustu
	if eklenti and eklenti.kutuya_yerlestir and eklenti.kutuya_yerlestir(w.address, x, y, gen, yuk) then
		return
	end
	hl.dispatch(hl.dsp.window.resize({ x = gen, y = yuk, window = w }))
	hl.dispatch(hl.dsp.window.move({ x = x, y = y, window = w }))
end

-- Ekranın mantıksal (ölçekli) kutusu.
local function ekran_kutusu(ekran)
	local olcek = ekran.scale or 1
	local gen, yuk = ekran.width / olcek, ekran.height / olcek
	if (ekran.transform or 0) % 2 == 1 then
		gen, yuk = yuk, gen
	end
	return { x = ekran.x, y = ekran.y, w = gen, h = yuk }
end

local function kullanilabilir_alan(ekran)
	local k = ekran_kutusu(ekran)
	local r = type(ekran.reserved) == "table" and ekran.reserved or {}
	local sol, sag, ust, alt = r.left or 0, r.right or 0, r.top or 0, r.bottom or 0
	return { x = k.x + sol, y = k.y + ust, w = k.w - sol - sag, h = k.h - ust - alt }
end

local YASLAMA = {
	sol = { 0, 0, 0.5, 1 },
	sag = { 0.5, 0, 0.5, 1 },
	ust = { 0, 0, 1, 0.5 },
	alt = { 0, 0.5, 1, 0.5 },
	sol_ust = { 0, 0, 0.5, 0.5 },
	sag_ust = { 0.5, 0, 0.5, 0.5 },
	sol_alt = { 0, 0.5, 0.5, 0.5 },
	sag_alt = { 0.5, 0.5, 0.5, 0.5 },
}

-- Hyprland boşluk ayarı (general.gaps_in / gaps_out, DMS yönetir); CSS gibi dört kenar.
local function bosluk(ad)
	local g = hl.get_config("general." .. ad)
	if type(g) == "number" then
		return { ust = g, sag = g, alt = g, sol = g }
	end
	g = type(g) == "table" and g or {}
	return { ust = g.top or 0, sag = g.right or 0, alt = g.bottom or 0, sol = g.left or 0 }
end

-- Yaslama yerinin dış kutusu (kenarlık ve başlık çubuğu dahil), ekranın kullanılabilir alanında.
-- Döşemedeki gibi ekran kenarında gaps_out, komşu yaslama yerine bakan kenarda gaps_in kadar
-- boşluk kalır; iki yaslı pencere arasında böylece iki gaps_in olur.
local function yasla_kutusu(ekran, yer)
	local oran = YASLAMA[yer]
	local alan = kullanilabilir_alan(ekran)
	local dis, ic = bosluk("gaps_out"), bosluk("gaps_in")
	local x0, y0 = alan.x + dis.sol, alan.y + dis.ust
	local gen, yuk = alan.w - dis.sol - dis.sag, alan.h - dis.ust - dis.alt
	-- Kenarlar ayrı yuvarlanır; komşu yerlerin ortak bölme çizgisi aynı noktaya düşer.
	local sol = math.floor(x0 + gen * oran[1] + 0.5) + (oran[1] > 0 and ic.sol or 0)
	local sag = math.floor(x0 + gen * (oran[1] + oran[3]) + 0.5) - (oran[1] + oran[3] < 1 and ic.sag or 0)
	local ust = math.floor(y0 + yuk * oran[2] + 0.5) + (oran[2] > 0 and ic.ust or 0)
	local alt = math.floor(y0 + yuk * (oran[2] + oran[4]) + 0.5) - (oran[2] + oran[4] < 1 and ic.alt or 0)
	return { x = sol, y = ust, w = sag - sol, h = alt - ust }
end

-- Son serbest boyut, yaslama/büyütme dışında değiştirilince güncellenir.
-- Yapılandırma yeniden yüklense de kaybolmasın diye pencere etiketinde tutulur.
local ETIKET_ESKI_BOYUT = "eskiboyut-" -- + <genişlik>x<yükseklik>

local function eski_boyut(w)
	for _, t in ipairs(w.tags or {}) do
		if t:sub(1, #ETIKET_ESKI_BOYUT) == ETIKET_ESKI_BOYUT then
			local gen, yuk = t:sub(#ETIKET_ESKI_BOYUT + 1):match("^(%d+)x(%d+)%*?$")
			if gen then
				return { w = tonumber(gen), h = tonumber(yuk), etiket = (t:gsub("%*$", "")) }
			end
		end
	end
end

local yer_kutusu -- yaslı komşulara göre yaslama kutusu; susleme'den sonra tanımlanır

--- Pencereyi ekranın yarısına ya da çeyreğine yaslar (Wayfire grid). Seçici verilmezse etkin
--- pencere, ekran verilmezse pencerenin ekranı.
function M.yasla(yer, secici, ekran)
	local oran = YASLAMA[yer]
	local w = secici and hl.get_window(secici) or hl.get_active_window()
	if not oran or not w or not w.workspace or w.workspace.special then
		return
	end
	ekran = ekran or w.monitor or hl.get_active_monitor()
	if not ekran then
		return
	end
	if not etiketi_var(w, ETIKET_YASLI) and (w.fullscreen or 0) == 0 and w.floating and type(w.size) == "table" then
		local eski = eski_boyut(w)
		if eski then
			hl.dispatch(hl.dsp.window.tag({ tag = "-" .. eski.etiket, window = w }))
		end
		hl.dispatch(hl.dsp.window.tag({ tag = "+" .. ETIKET_ESKI_BOYUT .. math.floor(w.size.x) .. "x" .. math.floor(w.size.y), window = w }))
	end
	if (w.fullscreen or 0) ~= 0 then
		hl.dispatch(hl.dsp.window.fullscreen_state({ internal = 0, client = 0, window = w }))
	end
	if not w.floating then
		hl.dispatch(hl.dsp.window.float({ action = "set", window = w }))
	end
	-- Boyutlandırmadan önce işaretle: yaslı geometri serbest boyut kaydını ezmesin.
	M._yaslandi(w)
	local k = yer_kutusu(ekran, yer, w)
	local kenar = hl.get_config("general.border_size") or 0
	local ust = kenar
	if hl.plugin.hyprbars ~= nil and not cubuksuz_mu(w) then
		ust = ust + CUBUK.yukseklik
	end
	local ix, iy = k.x + kenar, k.y + ust
	local iw, ih = k.w - 2 * kenar, k.h - ust - kenar
	kutuya_yerlestir(w, ix, iy, iw, ih)
	M._yaslandi(w, { x = ix, y = iy, w = iw, h = ih })
end

-- Bağlı boyutlandırma (Wayfire linked-resize): yaslanmış pencerelerden biri boyutlanınca, eski
-- kenarının üstündeki bölme çizgisi taşınır; o çizgiye kenarı değen ve çizgi boyunca birbirine
-- bağlı bütün yaslanmış pencereler birlikte boyutlanır (yarım ve çeyrek düzenler). Yaslanmamış
-- pencerelere dokunulmaz; yaslanmış pencere elle taşınır ya da döşenirse bağ kopar.
-- Hyprland 0.56.2 Lua'ya boyutlandırma olayı vermediği için geometri ortak zamanlayıcıyla izlenir.
-- sakin_ms: bizim yerleştirdiğimiz (yasla ya da komşu) pencerenin uygulama tarafındaki boyut
-- düzeltmesi kullanıcı boyutlandırması sayılmasın; geri yayılmayı önler.
-- İstemci min/max boyutu kutuyu reddederse Hyprland clampWindowSize ile boyutu kısıp konumu
-- farkın yarısı kadar kaydırır (merkez). Bu kullanıcı boyutlandırması değildir: bölme çizgisine
-- geri oturtulur, bağ koparılmaz.
local BAG = { tolerans = 10, en_az = 120, sakin_ms = 200 } -- tolerans: Wayfire [linked-resize]
local bag = { onceki = {}, ayarlanan = {}, hedef = {}, ms = 0, tutulan = nil }

function M._yaslandi(w, kutu)
	if not etiketi_var(w, ETIKET_YASLI) then
		hl.dispatch(hl.dsp.window.tag({ tag = "+" .. ETIKET_YASLI, window = w }))
	end
	-- Yeni yerleşim bir sonraki denetimde kaydedilir; komşulara yayılmaz.
	bag.onceki[w.address] = nil
	bag.ayarlanan[w.address] = bag.ms + BAG.sakin_ms
	if kutu then
		bag.hedef[w.address] = { x = kutu.x, y = kutu.y, w = kutu.w, h = kutu.h }
	end
end

local function susleme(w)
	local k = hl.get_config("general.border_size") or 0
	local c = (hl.plugin.hyprbars ~= nil and not cubuksuz_mu(w)) and CUBUK.yukseklik or 0
	return k, c
end

-- Windows'taki gibi yaslama yeri, aynı çalışma alanındaki yaslı komşuların bıraktığı alana
-- oturur: komşu genişletildiyse yer daralır, daraltıldıysa yer genişler. Yalnız bölme
-- çizgisine bakan kenarlar değişir (ekran kenarındakiler yerinde kalır); yer, bakan kenarın
-- karşısında ve dik doğrultuda örtüşen en yakın yaslı pencerenin kenarına iki gaps_in
-- boşlukla dayanır. Sığmazsa (BAG.en_az) ya da komşu yoksa ızgaradaki yer kullanılır.
yer_kutusu = function(ekran, yer, w)
	local k = yasla_kutusu(ekran, yer)
	local alan = w and w.workspace and w.workspace.id
	if not alan then
		return k
	end
	local ic = bosluk("gaps_in")
	local kutu = { x1 = k.x, y1 = k.y, x2 = k.x + k.w, y2 = k.y + k.h }
	local izgara = { x1 = kutu.x1, y1 = kutu.y1, x2 = kutu.x2, y2 = kutu.y2 }
	local oran = YASLAMA[yer]
	local bakar = { sag = oran[1] + oran[3] < 1, sol = oran[1] > 0, alt = oran[2] + oran[4] < 1, ust = oran[2] > 0 }
	local komsular = {}
	for _, o in ipairs(hl.get_windows({ mapped = true })) do
		if o.address ~= w.address and o.floating and (o.fullscreen or 0) == 0 and o.workspace and o.workspace.id == alan
			and etiketi_var(o, ETIKET_YASLI) and type(o.at) == "table" and type(o.size) == "table" then
			local kk, c = susleme(o)
			komsular[#komsular + 1] = { x1 = o.at.x - kk, y1 = o.at.y - kk - c, x2 = o.at.x + o.size.x + kk, y2 = o.at.y + o.size.y + kk }
		end
	end
	-- Önce yatay, sonra dikey: çeyrekte dikey komşu, daralmış yatay aralıkta aranır.
	local function kenar(bas, son, p1, p2, ileri, ara)
		local en
		for _, d in ipairs(komsular) do
			local orta = (d[bas] + d[son]) / 2
			if d[p2] > kutu[p1] and d[p1] < kutu[p2] and (ileri and orta > (izgara[bas] + izgara[son]) / 2 or (not ileri and orta < (izgara[bas] + izgara[son]) / 2)) then
				local konum = ileri and d[bas] - ara or d[son] + ara
				en = en and (ileri and math.min(en, konum) or math.max(en, konum)) or konum
			end
		end
		return en
	end
	local yatay = ic.sol + ic.sag
	local dikey = ic.ust + ic.alt
	local sag = bakar.sag and kenar("x1", "x2", "y1", "y2", true, yatay)
	local sol = bakar.sol and kenar("x1", "x2", "y1", "y2", false, yatay)
	kutu.x2, kutu.x1 = sag or kutu.x2, sol or kutu.x1
	local alt = bakar.alt and kenar("y1", "y2", "x1", "x2", true, dikey)
	local ust = bakar.ust and kenar("y1", "y2", "x1", "x2", false, dikey)
	kutu.y2, kutu.y1 = alt or kutu.y2, ust or kutu.y1
	local ekran_alani = kullanilabilir_alan(ekran)
	if kutu.x2 - kutu.x1 < BAG.en_az or kutu.y2 - kutu.y1 < BAG.en_az or kutu.x1 < ekran_alani.x or kutu.y1 < ekran_alani.y
		or kutu.x2 > ekran_alani.x + ekran_alani.w or kutu.y2 > ekran_alani.y + ekran_alani.h then
		return k
	end
	return { x = kutu.x1, y = kutu.y1, w = kutu.x2 - kutu.x1, h = kutu.y2 - kutu.y1 }
end

local function bag_kopar(w)
	hl.dispatch(hl.dsp.window.tag({ tag = "-" .. ETIKET_YASLI, window = w }))
	if w and w.address then
		bag.hedef[w.address] = nil
	end
end

-- Yaslı pencerenin ekran kenarına (gaps_out) dayalı kenarları kilitlidir; döşemedeki gibi yalnız
-- komşuya bakan kenar (bölme çizgisi) boyutlanır. Hyprland boyutlandırmayı başlatınca eklenti
-- tutulan kenarları sorar; köşeden tutulsa da kilitli kenar sürükleme boyunca oynamaz.
-- Bitler Hyprland Layout::eRectCorner: üst 1, alt 2, sol 4, sağ 8.
local KENAR = { ust = 1, alt = 2, sol = 4, sag = 8 }

--- kenar: uygulamanın istediği kenarlar (xdg_toplevel.resize); nil ise Hyprland kenar tutması.
function M._boyut_basladi(adres, x, y, kenar)
	local w = hl.get_window("address:" .. adres)
	local eklenti = hl.plugin.masaustu
	if not w or not w.floating or not etiketi_var(w, ETIKET_YASLI) or (w.fullscreen or 0) ~= 0 or not w.monitor
		or type(w.at) ~= "table" or type(w.size) ~= "table" or not (eklenti and eklenti.boyut_kenari) then
		return
	end
	local k, c = susleme(w)
	local d = { x1 = w.at.x - k, y1 = w.at.y - k - c, x2 = w.at.x + w.size.x + k, y2 = w.at.y + w.size.y + k }
	local alan, dis = kullanilabilir_alan(w.monitor), bosluk("gaps_out")
	local t = BAG.tolerans
	local kilitli = 0
	kilitli = kilitli | (math.abs(d.y1 - (alan.y + dis.ust)) <= t and KENAR.ust or 0)
	kilitli = kilitli | (math.abs(d.y2 - (alan.y + alan.h - dis.alt)) <= t and KENAR.alt or 0)
	kilitli = kilitli | (math.abs(d.x1 - (alan.x + dis.sol)) <= t and KENAR.sol or 0)
	kilitli = kilitli | (math.abs(d.x2 - (alan.x + alan.w - dis.sag)) <= t and KENAR.sag or 0)
	if kilitli == 0 then
		return
	end
	-- Tutulan kenarlar: uygulama bildirdiyse onlar; değilse kenar tutma bandındaki kenarlar, bant
	-- dışından (Super+sağ tık) tutulduysa Hyprland'deki gibi imlecin çeyreğinin köşesi (cornerFromBox).
	local bant = k + (hl.get_config("general.extend_border_grab_area") or 0) + 2
	local tutulan = kenar or 0
	if tutulan == 0 and x >= d.x1 - bant and x <= d.x2 + bant and y >= d.y1 - bant and y <= d.y2 + bant then
		tutulan = tutulan | (math.abs(y - d.y1) <= bant and KENAR.ust or 0) | (math.abs(y - d.y2) <= bant and KENAR.alt or 0)
		tutulan = tutulan | (math.abs(x - d.x1) <= bant and KENAR.sol or 0) | (math.abs(x - d.x2) <= bant and KENAR.sag or 0)
	end
	if tutulan == 0 then
		tutulan = (x < (d.x1 + d.x2) / 2 and KENAR.sol or KENAR.sag) | (y < (d.y1 + d.y2) / 2 and KENAR.ust or KENAR.alt)
	end
	-- Hyprland kenar tutmasında kendi seçtiği köşe bilinmez (kenarın ortasından tutulsa da
	-- imlecin çeyreğindeki köşeyi boyutlayabilir); kilitli kenar varsa hep yeniden başlatılır.
	eklenti.boyut_kenari(adres, tutulan & ~kilitli)
end

local function bolme_toleransi()
	local ic = bosluk("gaps_in")
	return BAG.tolerans + math.max(ic.sol + ic.sag, ic.ust + ic.alt)
end

-- Karşılıklı kenarlar ters yöne, yaklaşık eşit kaydıysa bu Hyprland'in merkezden
-- kısıtlamasıdır (clampWindowSize: konum += (eski_boyut - yeni_boyut) / 2).
local function kenar_kaymasi(o, g)
	return {
		sol = g.x - o.x,
		sag = (g.x + g.w) - (o.x + o.w),
		ust = g.y - o.y,
		alt = (g.y + g.h) - (o.y + o.h),
	}
end

local function ters_esit(a, b)
	return a ~= 0 and b ~= 0 and a * b < 0 and math.abs(a + b) <= 1
end

local function merkezden(o, g)
	if not o or not g then
		return false
	end
	local k = kenar_kaymasi(o, g)
	local yatay = (k.sol == 0 and k.sag == 0) or ters_esit(k.sol, k.sag)
	local dikey = (k.ust == 0 and k.alt == 0) or ters_esit(k.ust, k.alt)
	return yatay and dikey and (ters_esit(k.sol, k.sag) or ters_esit(k.ust, k.alt))
end

local function dis_kutu(kutu, k, c)
	return { x1 = kutu.x - k, y1 = kutu.y - k - c, x2 = kutu.x + kutu.w + k, y2 = kutu.y + kutu.h + k }
end

-- Verilen kenarın karşısında, dik doğrultuda örtüşen bir yaslı komşu var mı (bölme çizgisi).
-- Aynı taraftaki hizalı kenarlar (ör. sol yarı ile sağ alt çeyreğin ekran alt kenarındaki
-- y2 çizgileri) bölme çizgisi değildir.
local function kenar_paylasir(dis, komsular, eksen, uc, tolerans)
	local konum = dis[eksen .. uc]
	local dikey = eksen == "x"
	local bas, son = dikey and dis.y1 or dis.x1, dikey and dis.y2 or dis.x2
	for _, e in ipairs(komsular) do
		local karsi = dikey and (uc == "1" and e.x2 or e.x1) or (uc == "1" and e.y2 or e.y1)
		local p1, p2 = dikey and e.y1 or e.x1, dikey and e.y2 or e.x2
		if math.abs(karsi - konum) <= tolerans and p1 < son and p2 > bas then
			return true
		end
	end
	return false
end

-- Gerçek (kısıtlanmış) boyutu, referans kutunun bölme çizgisinde tutar. Komşu yoksa
-- ekran kenarı olmayan (yarının iç) kenara yaslanır; böylece aradaki boşluk korunur.
local function bolmeye_oturt(w, referans, gercek, komsular)
	local k, c = susleme(w)
	local dis = dis_kutu(referans, k, c)
	local tol = bolme_toleransi()
	local ekran = type(w.monitor) == "table" and w.monitor or hl.get_active_monitor()
	local sinir
	if ekran then
		local alan = kullanilabilir_alan(ekran)
		local gd = bosluk("gaps_out")
		sinir = { x1 = alan.x + gd.sol, y1 = alan.y + gd.ust, x2 = alan.x + alan.w - gd.sag, y2 = alan.y + alan.h - gd.alt }
	end
	local function sinirda(eksen, uc)
		return sinir and math.abs(dis[eksen .. uc] - sinir[eksen .. uc]) <= BAG.tolerans
	end
	local function eksen(bas, boy, yeni, pay_bas, pay_son, sinir_bas, sinir_son)
		if not pay_bas and not pay_son then
			pay_bas = sinir_son and not sinir_bas
			pay_son = sinir_bas and not sinir_son
		end
		-- Yerinden küçük kalan pencere (en büyük boyut) bölme çizgisine yaslanır, boşluk ekran
		-- kenarında kalır. Yerine sığmayan pencere (en küçük boyut) küçülemez: komşu yaslı pencereye
		-- binmemek için ekran kenarındaki ucunda kalır, bölme çizgisini kendi kenarına taşır.
		if yeni > boy then
			pay_bas, pay_son = pay_son, pay_bas
		end
		if pay_son and not pay_bas then
			return bas + boy - yeni
		end
		return bas
	end
	return {
		x = eksen(referans.x, referans.w, gercek.w, kenar_paylasir(dis, komsular, "x", "1", tol), kenar_paylasir(dis, komsular, "x", "2", tol), sinirda("x", "1"), sinirda("x", "2")),
		y = eksen(referans.y, referans.h, gercek.h, kenar_paylasir(dis, komsular, "y", "1", tol), kenar_paylasir(dis, komsular, "y", "2", tol), sinirda("y", "1"), sinirda("y", "2")),
		w = gercek.w,
		h = gercek.h,
	}
end

-- Bırakınca bölme çizgilerini eşitler. Aynı çizgiye bakan kenarlar (iki gaps_in boşlukla karşılıklı
-- ya da birbirine binen) zincirlenip tek konuma oturtulur. Kenarlar biniyorsa bırakılanın karşı tarafı
-- belirler (en küçük boyutu yüzünden geri çekilemeyen pencere oradadır); binmiyorsa bırakılanın kenarı.
-- kutular: adres → { x1, y1, x2, y2 } dış kutu; değişenleri yerinde günceller, değişen adresleri döndürür.
local function cizgileri_esitle(kutular, birakilan)
	local ic = bosluk("gaps_in")
	local tol = bolme_toleransi()
	local degisen = {}
	for _, eksen in ipairs({ { "y1", "y2", "x1", "x2", ic.ust + ic.alt }, { "x1", "x2", "y1", "y2", ic.sol + ic.sag } }) do
		local bas, son, pbas, pson, bosluk_payi = table.unpack(eksen)
		-- Karşılıklı kenar çiftleri: a önde (son kenarı), b arkada (bas kenarı).
		local kok = {}
		local function bul(x)
			while kok[x] and kok[x] ~= x do x = kok[x] end
			return x
		end
		local function birlestir(x, y)
			kok[x], kok[y] = kok[x] or x, kok[y] or y
			local rx, ry = bul(x), bul(y)
			if rx ~= ry then kok[rx] = ry end
		end
		for aa, a in pairs(kutular) do
			for bb, b in pairs(kutular) do
				if aa ~= bb and math.min(a[pson], b[pson]) - math.max(a[pbas], b[pbas]) > tol
					and (b[bas] + b[son]) > (a[bas] + a[son]) and b[bas] - a[son] <= bosluk_payi + tol
					and b[son] - a[son] > BAG.en_az then
					birlestir(aa .. "|son", bb .. "|bas")
				end
			end
		end
		local kumeler = {}
		for anahtar in pairs(kok) do
			local r = bul(anahtar)
			kumeler[r] = kumeler[r] or {}
			table.insert(kumeler[r], anahtar)
		end
		for _, kume in pairs(kumeler) do
			local onler, arkalar, bir_on, bir_arka = {}, {}, false, false
			for _, anahtar in ipairs(kume) do
				local adres, uc = anahtar:match("^(.*)|(%a+)$")
				if uc == "son" then
					onler[#onler + 1] = adres
					bir_on = bir_on or adres == birakilan
				else
					arkalar[#arkalar + 1] = adres
					bir_arka = bir_arka or adres == birakilan
				end
			end
			local on_en, arka_en = -math.huge, math.huge
			for _, adres in ipairs(onler) do on_en = math.max(on_en, kutular[adres][son]) end
			for _, adres in ipairs(arkalar) do arka_en = math.min(arka_en, kutular[adres][bas]) end
			local biniyor = arka_en - on_en < bosluk_payi
			local cizgi
			if bir_arka then
				cizgi = biniyor and on_en or kutular[birakilan][bas] - bosluk_payi
			elseif bir_on then
				cizgi = biniyor and arka_en - bosluk_payi or kutular[birakilan][son]
			else
				cizgi = on_en
			end
			for _, adres in ipairs(onler) do
				if kutular[adres][son] ~= cizgi then kutular[adres][son] = cizgi; degisen[adres] = true end
			end
			for _, adres in ipairs(arkalar) do
				if kutular[adres][bas] ~= cizgi + bosluk_payi then kutular[adres][bas] = cizgi + bosluk_payi; degisen[adres] = true end
			end
		end
	end
	return degisen
end

-- a'nın eski/yeni geometrisine göre bölme çizgilerini taşır; değişen komşuları döndürür.
local function bolme_cizgileri(a, eski, yeni_g, komsular)
	local k, c = susleme(a)
	local o = { x1 = eski.x - k, y1 = eski.y - k - c, x2 = eski.x + eski.w + k, y2 = eski.y + eski.h + k }
	local n = { x1 = yeni_g.x - k, y1 = yeni_g.y - k - c, x2 = yeni_g.x + yeni_g.w + k, y2 = yeni_g.y + yeni_g.h + k }
	-- Yaslı komşular arasında iki gaps_in boşluk vardır; aynı bölme çizgisinde sayılırlar.
	local tolerans = bolme_toleransi()

	-- karsi: çizginin öbür yanındaki pencerenin bu çizgideki ucu (1 baş, 2 son).
	local function cizgi(dikey, eski_konum, yeni_konum, bas, son, karsi)
		if eski_konum == yeni_konum then
			return
		end
		local uyeler, eklendi = {}, true
		while eklendi do
			eklendi = false
			for adres, e in pairs(komsular) do
				if not uyeler[adres] then
					local u1, u2 = dikey and e.x1 or e.y1, dikey and e.x2 or e.y2
					local p1, p2 = dikey and e.y1 or e.x1, dikey and e.y2 or e.x2
					local uc = math.abs(u1 - eski_konum) <= tolerans and 1 or (math.abs(u2 - eski_konum) <= tolerans and 2 or nil)
					if uc and p1 <= son + tolerans and p2 >= bas - tolerans then
						uyeler[adres] = uc
						bas, son = math.min(bas, p1), math.max(son, p2)
						eklendi = true
					end
				end
			end
		end
		-- Çizginin öbür yanında, zincirin boyunca hiç pencere yoksa bu bir bölme çizgisi değildir (ör. yan
		-- yana iki yarının ekran kenarındaki üst/alt kenarları); aynı hizadaki kenarlar birlikte taşınmaz.
		-- Öbür yandaki pencerenin kenarı çizgiye dayalı olmayabilir (tutulan ya da henüz yerleşmemiş).
		local bolme = false
		for _, e in pairs(komsular) do
			local u1, u2 = dikey and e.x1 or e.y1, dikey and e.x2 or e.y2
			local p1, p2 = dikey and e.y1 or e.x1, dikey and e.y2 or e.x2
			local karsida = karsi == 1 and u1 >= eski_konum - tolerans or (karsi == 2 and u2 <= eski_konum + tolerans)
			bolme = bolme or (karsida and p1 < son and p2 > bas)
		end
		if not bolme then
			return
		end
		local kayma = yeni_konum - eski_konum
		for adres, uc in pairs(uyeler) do
			local e = komsular[adres]
			local alan1, alan2 = dikey and "x1" or "y1", dikey and "x2" or "y2"
			if uc == 1 then
				e[alan1] = math.min(e[alan1] + kayma, e[alan2] - BAG.en_az)
			else
				e[alan2] = math.max(e[alan2] + kayma, e[alan1] + BAG.en_az)
			end
			e.degisti = true
		end
	end

	cizgi(true, o.x2, n.x2, o.y1, o.y2, 1)
	cizgi(true, o.x1, n.x1, o.y1, o.y2, 2)
	cizgi(false, o.y2, n.y2, o.x1, o.x2, 1)
	cizgi(false, o.y1, n.y1, o.x1, o.x2, 2)
end

--- Ortak zamanlayıcıdan, son denetimden bu yana geçen sürüyle çağrılır; yaslanmış bir pencere
--- boyutlandıysa true döner.
function M._bagli_boyut(gecen_ms)
	bag.ms = bag.ms + (gecen_ms or 0)
	local pencereler, yeni = {}, {}
	for _, w in ipairs(hl.get_windows({ mapped = true })) do
		if not (hl.plugin.masaustu and hl.plugin.masaustu.kuculuyor and hl.plugin.masaustu.kuculuyor(w.address))
			and etiketi_var(w, ETIKET_YASLI) and type(w.at) == "table" and type(w.size) == "table" and w.workspace then
			pencereler[#pencereler + 1] = w
			yeni[w.address] = { x = w.at.x, y = w.at.y, w = w.size.x, h = w.size.y, fs = w.fullscreen or 0, alan = w.workspace.id, yuzer = w.floating }
		end
	end
	local onceki, boyutlandi = bag.onceki, false
	-- Fareyle boyutlanan pencereyi Hyprland sürer: susturulmaz, komşu diye yerleştirilmez. Bırakılınca
	-- o arada en küçük boyutlu bir komşunun taşıdığı bölme çizgisine hizalanır.
	local eklenti = hl.plugin.masaustu
	local tutulan = eklenti and eklenti.boyutlanan and eklenti.boyutlanan() or nil
	local birakilan = bag.tutulan ~= tutulan and bag.tutulan or nil
	bag.tutulan = tutulan
	local function komsu_listesi(w, g)
		local liste, harita = {}, {}
		for _, b in ipairs(pencereler) do
			local gb = yeni[b.address]
			if b.address ~= w.address and gb and gb.alan == g.alan and gb.fs == 0 and gb.yuzer then
				local k, c = susleme(b)
				local kutu = { pencere = b, k = k, c = c, x1 = gb.x - k, y1 = gb.y - k - c, x2 = gb.x + gb.w + k, y2 = gb.y + gb.h + k }
				harita[b.address] = kutu
				liste[#liste + 1] = kutu
			end
		end
		return liste, harita
	end
	local function paylasiyor(w, g, liste)
		local k, c = susleme(w)
		local dis = dis_kutu(g, k, c)
		local tol = bolme_toleransi()
		return kenar_paylasir(dis, liste, "x", "1", tol) or kenar_paylasir(dis, liste, "x", "2", tol) or kenar_paylasir(dis, liste, "y", "1", tol) or kenar_paylasir(dis, liste, "y", "2", tol)
	end
	-- Taşınan bölme çizgilerindeki komşuları yeni kutularına yerleştirir.
	local function komsulari_yerlestir(komsular, alan)
		for adres, e in pairs(komsular) do
			if e.degisti and adres ~= tutulan then
				local x, y = e.x1 + e.k, e.y1 + e.k + e.c
				local gen, yuk = e.x2 - e.x1 - 2 * e.k, e.y2 - e.y1 - 2 * e.k - e.c
				kutuya_yerlestir(e.pencere, x, y, gen, yuk)
				yeni[adres] = { x = x, y = y, w = gen, h = yuk, fs = 0, alan = alan, yuzer = true, islendi = true }
				bag.hedef[adres] = { x = x, y = y, w = gen, h = yuk }
				bag.ayarlanan[adres] = bag.ms + BAG.sakin_ms
			end
		end
	end
	local function oturt(w, g, referans, liste, harita)
		local pin = bolmeye_oturt(w, referans, g, liste)
		bag.hedef[w.address] = { x = pin.x, y = pin.y, w = pin.w, h = pin.h }
		local degisti = false
		if pin.x ~= g.x or pin.y ~= g.y or pin.w ~= g.w or pin.h ~= g.h then
			kutuya_yerlestir(w, pin.x, pin.y, pin.w, pin.h)
			yeni[w.address] = { x = pin.x, y = pin.y, w = pin.w, h = pin.h, fs = 0, alan = g.alan, yuzer = true, islendi = true }
			bag.ayarlanan[w.address] = bag.ms + BAG.sakin_ms
			degisti = true
		end
		-- Yerine sığmayan pencere bölme çizgisini kendi kenarına taşıdıysa çizgideki komşular da gelir;
		-- çizgi tek kalır, pencereler üst üste binmez.
		if pin.w > referans.w or pin.h > referans.h then
			bolme_cizgileri(w, referans, pin, harita)
			komsulari_yerlestir(harita, g.alan)
			degisti = true
		end
		return degisti
	end
	for _, w in ipairs(pencereler) do
		local g, o = yeni[w.address], onceki[w.address]
		local tutuluyor = w.address == tutulan
		local sakin = not tutuluyor and (bag.ayarlanan[w.address] or 0) >= bag.ms
		local hedef = bag.hedef[w.address]
		if not g.yuzer then
			bag_kopar(w)
			yeni[w.address] = nil
		elseif g.fs == 0 and (not o or o.fs == 0) and (not o or g.alan == o.alan) and not g.islendi then
			local boyut_reddi = hedef and (merkezden(hedef, g) or (sakin and g.x == hedef.x and g.y == hedef.y and (g.w ~= hedef.w or g.h ~= hedef.h)))
			local referans = not tutuluyor and ((boyut_reddi and hedef) or (o and merkezden(o, g) and o)) or nil
			if referans then
				local liste, harita = komsu_listesi(w, g)
				if oturt(w, g, referans, liste, harita) then
					boyutlandi = true
				end
			elseif o and not sakin and (o.w ~= g.w or o.h ~= g.h) then
				local _, komsular = komsu_listesi(w, g)
				bolme_cizgileri(w, o, g, komsular)
				komsulari_yerlestir(komsular, g.alan)
				bag.hedef[w.address] = { x = g.x, y = g.y, w = g.w, h = g.h }
				boyutlandi = true
			elseif o and not sakin and (o.x ~= g.x or o.y ~= g.y) then
				local ayni = true
				local dx, dy, say = g.x - o.x, g.y - o.y, 0
				for _, b in ipairs(pencereler) do
					local gb, ob = yeni[b.address], onceki[b.address]
					if gb and ob and gb.alan == g.alan and gb.yuzer and gb.fs == 0 and ob.fs == 0 then
						if gb.w ~= ob.w or gb.h ~= ob.h or gb.x - ob.x ~= dx or gb.y - ob.y ~= dy then
							ayni = false
							break
						end
						say = say + 1
					end
				end
				if ayni and say > 1 then
					-- Çalışma alanı kayması bütün yaslı pencereleri birlikte taşır; bağ durur.
				else
					local liste = komsu_listesi(w, g)
					local gorunur = w.workspace and hl.get_active_workspace() and w.workspace.id == hl.get_active_workspace().id
					local imlec = gorunur and hl.get_cursor_pos() or nil
					local k, c = susleme(w)
					local tutuyor = imlec and imlec.x >= g.x - k - BAG.tolerans and imlec.x <= g.x + g.w + k + BAG.tolerans and imlec.y >= g.y - k - c - BAG.tolerans and imlec.y <= g.y + g.h + k + BAG.tolerans
					if tutuyor or not paylasiyor(w, g, liste) then
						-- Görünür pencerede imleçle taşıma, ya da bölme çizgisinden kopmuş kayma.
						bag_kopar(w)
						yeni[w.address] = nil
					else
						kutuya_yerlestir(w, o.x, o.y, g.w, g.h)
						yeni[w.address].x, yeni[w.address].y = o.x, o.y
						bag.ayarlanan[w.address] = bag.ms + BAG.sakin_ms
					end
				end
			end
		end
	end
	-- Bırakınca o çalışma alanındaki yaslı pencerelerin bölme çizgileri eşitlenir.
	local bir = birakilan and yeni[birakilan]
	if bir then
		local kutular, susler = {}, {}
		for _, w in ipairs(pencereler) do
			local g = yeni[w.address]
			if g and g.alan == bir.alan and g.yuzer and g.fs == 0 then
				local k, c = susleme(w)
				kutular[w.address] = dis_kutu(g, k, c)
				susler[w.address] = { pencere = w, k = k, c = c }
			end
		end
		for adres in pairs(cizgileri_esitle(kutular, birakilan)) do
			local d, su = kutular[adres], susler[adres]
			local x, y = d.x1 + su.k, d.y1 + su.k + su.c
			local gen, yuk = d.x2 - d.x1 - 2 * su.k, d.y2 - d.y1 - 2 * su.k - su.c
			if gen >= BAG.en_az and yuk >= BAG.en_az then
				kutuya_yerlestir(su.pencere, x, y, gen, yuk)
				yeni[adres] = { x = x, y = y, w = gen, h = yuk, fs = 0, alan = bir.alan, yuzer = true, islendi = true }
				bag.hedef[adres] = { x = x, y = y, w = gen, h = yuk }
				bag.ayarlanan[adres] = bag.ms + BAG.sakin_ms
				boyutlandi = true
			end
		end
	end
	bag.onceki = yeni
	for adres, son in pairs(bag.ayarlanan) do
		if son < bag.ms then
			bag.ayarlanan[adres] = nil
		end
	end
	for adres in pairs(bag.hedef) do
		if not yeni[adres] then
			bag.hedef[adres] = nil
		end
	end
	return boyutlandi
end

-- Sürükleyip kenara bırakınca yaslama (Wayfire move + grid). İmleç ekranın kullanılabilir alanının
-- kenarına "kenar" px yaklaşınca yarıya, köşesinin "kose" px yakınında çeyreğe, üst kenarda büyütmeye
-- önizleme belirir; bırakınca pencere oraya yerleşir. Önizlemeyi DMS çizer
-- ("masaustuonizleme>>goster,<ekran>,<x>,<y>,<gen>,<yük>,<imleç x>,<imleç y>" ya da "gizle").
-- Yaslanmış pencere sürüklenmeye başlayınca yaslanmadan önceki boyutuna döner (Wayfire snap-off);
-- imleç pencerenin aynı oranındaki noktasında kalır.
local SURUKLE = { kenar = 10, kose = 50 } -- Wayfire [move] snap_threshold, quarter_snap_threshold
local surukleme = { adres = nil, yer = nil, ekran = nil }

local function imlecin_ekrani(x, y)
	for _, e in ipairs(hl.get_monitors()) do
		local k = ekran_kutusu(e)
		if x >= k.x and x < k.x + k.w and y >= k.y and y < k.y + k.h then
			return e
		end
	end
end

-- Wayfire grid calc_slot ile aynı karar: köşe bölgesi kenar bölgesinden önce gelir.
local function surukleme_yeri(alan, x, y)
	local K, Q = SURUKLE.kenar, SURUKLE.kose
	local sol, sag = x - alan.x <= K, alan.x + alan.w - x <= K
	local ust, alt = y - alan.y < K, alan.y + alan.h - y < K
	local sol_u, sag_u = x - alan.x <= Q, alan.x + alan.w - x <= Q
	local ust_u, alt_u = y - alan.y < Q, alan.y + alan.h - y < Q
	if (sol and ust_u) or (sol_u and ust) then
		return "sol_ust"
	elseif (sag and ust_u) or (sag_u and ust) then
		return "sag_ust"
	elseif (sag and alt_u) or (sag_u and alt) then
		return "sag_alt"
	elseif (sol and alt_u) or (sol_u and alt) then
		return "sol_alt"
	elseif sag then
		return "sag"
	elseif sol then
		return "sol"
	elseif ust then
		return "buyut"
	elseif alt then
		return "alt"
	end
end

local function onizlemeyi_guncelle(ekran, yer, x, y)
	local ad = ekran and ekran.name or nil
	if yer == surukleme.yer and (not yer or ad == surukleme.ekran) then
		return
	end
	surukleme.yer, surukleme.ekran = yer, ad
	if not yer then
		bildir("masaustuonizleme", "gizle")
		return
	end
	local suruklenen = surukleme.adres and hl.get_window("address:" .. surukleme.adres)
	local k = yer == "buyut" and kullanilabilir_alan(ekran) or yer_kutusu(ekran, yer, suruklenen)
	bildir("masaustuonizleme", string.format("goster,%s,%d,%d,%d,%d,%d,%d", ad, k.x, k.y, k.w, k.h, math.floor(x), math.floor(y)))
end

-- Tutulan nokta pencerede aynı oranda kalır (Wayfire move_drag göreli tutuş); başlık
-- çubuğundan tutulduysa çubuk yüksekliği değişmediği için dikey uzaklık aynen korunur.
local function eski_boyuta_don(w, x, y)
	if not etiketi_var(w, ETIKET_YASLI) then
		return
	end
	local eski = eski_boyut(w)
	bag_kopar(w)
	if not eski or type(w.at) ~= "table" or type(w.size) ~= "table" then
		return
	end
	-- Pencere alanları canlı okunur; boyut değişmeden önceki kutu saklanır.
	local at_x, at_y, gen, yuk = w.at.x, w.at.y, math.max(1, w.size.x), math.max(1, w.size.y)
	local oran_x = math.max(0, math.min(1, (x - at_x) / gen))
	local dy = y - at_y
	local yeni_y = dy <= 0 and at_y or math.floor(y - math.min(1, dy / yuk) * eski.h + 0.5)
	kutuya_yerlestir(w, math.floor(x - oran_x * eski.w + 0.5), yeni_y, eski.w, eski.h)
	-- Hyprland sürüklemeyi başladığı kutuya göre sürdürür; yeni kutudan devam etsin.
	hl.plugin.masaustu.suruklemeyi_tazele()
end

function M._surukle(adres, x, y, ilk)
	local w = hl.get_window("address:" .. adres)
	if not w then
		return
	end
	if ilk then
		surukleme = { adres = adres }
		eski_boyuta_don(w, x, y)
	end
	if not w.floating or not w.workspace or w.workspace.special then
		onizlemeyi_guncelle(nil, nil)
		return
	end
	local ekran = imlecin_ekrani(x, y)
	onizlemeyi_guncelle(ekran, ekran and surukleme_yeri(kullanilabilir_alan(ekran), x, y), x, y)
end

function M._birak(adres, x, y)
	local w = hl.get_window("address:" .. adres)
	local ekran = imlecin_ekrani(x, y)
	local yer = (w and w.floating and ekran) and surukleme_yeri(kullanilabilir_alan(ekran), x, y) or nil
	onizlemeyi_guncelle(nil, nil)
	surukleme = {}
	if not yer then
		return
	end
	if yer == "buyut" then
		hl.dispatch(hl.dsp.window.fullscreen({ mode = "maximized", action = "set", window = w }))
	else
		M.yasla(yer, "address:" .. adres, ekran)
	end
end

function M._surukleme_iptal(adres)
	onizlemeyi_guncelle(nil, nil)
	surukleme = {}
end

--- Pencere menüsünü açar. Başlık çubuğuna sağ tıklanınca imlecin yanında; kaynak "klavye" ise
--- (Alt+F3, kendi başlığını çizen uygulamalar için) adres boş bırakılır, odaktaki pencere için
--- pencerenin sol üst köşesinde ve ilk eylem seçili açılır. Olay verisi adres, ekran, ekrana
--- göre konum x/y, pencerenin alanı, alan sayısı, tam ekran kipi (0 normal, 1 büyük, 2 tam
--- ekran), tüm alanlarda gösterilip gösterilmediği, serbest olup olmadığı (tüm alanlarda
--- gösterme yalnız serbest pencerede çalışır) ve klavyeden açılıp açılmadığıdır.
function M.pencere_menusu(adres, kaynak)
	local klavye = kaynak == "klavye"
	local w
	if adres and adres ~= "" then
		w = hl.get_window("address:" .. tostring(adres):gsub("^address:", ""))
	else
		w = hl.get_active_window()
	end
	if not w or not w.workspace or w.workspace.special then
		return
	end
	local x, y, ekran
	if klavye then
		ekran = w.monitor
		if not ekran or type(w.at) ~= "table" then
			return
		end
		x, y = w.at.x, w.at.y
	else
		local imlec = hl.get_cursor_pos()
		if not imlec then
			return
		end
		ekran = imlecin_ekrani(imlec.x, imlec.y) or w.monitor
		x, y = imlec.x, imlec.y
	end
	if not ekran then
		return
	end
	local k = ekran_kutusu(ekran)
	bildir("masaustumenu", table.concat({
		w.address, ekran.name, math.floor(math.max(0, x - k.x)), math.floor(math.max(0, y - k.y)),
		w.workspace.id, ayar.calisma_alani_sayisi, w.fullscreen or 0, w.pinned and 1 or 0, w.floating and 1 or 0,
		klavye and 1 or 0,
	}, ","))
end

--- Pencere menüsündeki seçimi uygular. deger, alan eylemlerinde hedef alan numarasıdır.
function M.pencere_eylemi(adres, eylem, deger)
	local secici = "address:" .. tostring(adres):gsub("^address:", "")
	local w = hl.get_window(secici)
	if not w then
		return
	end
	if eylem == "alana_tasi" or eylem == "alana_gec" then
		local hedef = math.tointeger(tonumber(deger))
		if not hedef or hedef < 1 or hedef > ayar.calisma_alani_sayisi or (w.workspace and w.workspace.id == hedef) then
			return
		end
		hl.dispatch(hl.dsp.window.move({ workspace = tostring(hedef), follow = eylem == "alana_gec", window = w }))
	elseif eylem == "sabitle" then
		if w.floating then
			hl.dispatch(hl.dsp.window.pin({ action = "toggle", window = w }))
		end
	elseif eylem == "kucult" then
		M.kucult(secici)
	elseif eylem == "buyut" then
		M.buyut(secici)
	elseif eylem == "tam_ekran" then
		hl.dispatch(hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle", window = w }))
	elseif eylem == "kapat" then
		hl.dispatch(hl.dsp.window.close({ window = w }))
	end
end

--- Çalışma alanları arasında Wayfire gibi sarmadan geçer (1..calisma_alani_sayisi).
--- tasima: nil yalnız geçer, "gonder" pencereyi gönderir, "birlikte" pencereyle geçer.
function M.alan(yon, tasima)
	local alan = hl.get_active_workspace()
	if not alan or alan.id < 1 then
		return
	end
	local hedef = math.max(1, math.min(ayar.calisma_alani_sayisi, alan.id + yon))
	if hedef == alan.id then
		return
	end
	if tasima then
		hl.dispatch(hl.dsp.window.move({ workspace = tostring(hedef), follow = tasima == "birlikte" }))
	else
		hl.dispatch(hl.dsp.focus({ workspace = tostring(hedef) }))
	end
end

--- Etkin pencereyi serbest ↔ döşeli arasında değiştirir (Wayfire simple-tile).
function M.doseme()
	local w = hl.get_active_window()
	if w then
		hl.dispatch(hl.dsp.window.float({ action = "toggle", window = w }))
	end
end

-- Pencere başına opaklık; stable_id yeniden kullanılmadığı için kapanan pencereler için temizlik gerekmez.
local opaklik = {}

local function imlecin_altindaki_pencere()
	local imlec = hl.get_cursor_pos()
	if not imlec then
		return hl.get_active_window()
	end
	local secilen
	for _, w in ipairs(hl.get_windows({ mapped = true })) do
		if w.visible and not w.hidden and type(w.at) == "table" and type(w.size) == "table" then
			local x, y = w.at.x, w.at.y
			if imlec.x >= x and imlec.x < x + w.size.x and imlec.y >= y and imlec.y < y + w.size.y then
				if not secilen or w.focus_history_id < secilen.focus_history_id then
					secilen = w
				end
			end
		end
	end
	return secilen
end

--- İmlecin altındaki pencerenin opaklığını değiştirir (Wayfire alpha).
function M.opaklik(degisim)
	super_iptal()
	local w = imlecin_altindaki_pencere()
	if not w then
		return
	end
	local deger = math.max(ayar.opaklik_en_az, math.min(1, (opaklik[w.stable_id] or 1) + degisim))
	deger = math.floor(deger * 100 + 0.5) / 100
	opaklik[w.stable_id] = deger
	hl.dispatch(hl.dsp.window.set_prop({ prop = "opacity", value = string.format("%.2f override", deger), window = w }))
end

--- Ekran büyütecini değiştirir (Wayfire zoom).
function M.buyutec(degisim)
	super_iptal()
	local simdiki = hl.get_config("cursor.zoom_factor") or 1
	local yeni = math.max(1, math.min(ayar.buyutec_en_fazla, simdiki + degisim))
	hl.config({ cursor = { zoom_factor = yeni } })
end

-- Pencereler Wayfire'daki gibi serbest açılır.
hl.window_rule({ name = "masaustu-serbest", match = { class = ".*" }, float = true })

for i, sinif in ipairs(CUBUKSUZ_SINIFLAR) do
	hl.window_rule({ name = "masaustu-cubuksuz-" .. i, match = { class = sinif }, tag = "+" .. ETIKET_CUBUKSUZ })
end

for i, sinif in ipairs(CUBUKLU_SINIFLAR) do
	hl.window_rule({ name = "masaustu-cubuklu-" .. i, match = { class = sinif }, tag = "+" .. ETIKET_CUBUKLU })
end

-- Wayfire'daki 3 çalışma alanı her zaman görünür.
for i = 1, ayar.calisma_alani_sayisi do
	hl.workspace_rule({ workspace = tostring(i), persistent = true })
end

-- Sallayınca büyüyen imleç (Wayfire shake-cursor). hypr-dynamic-cursors eklentisi (hyprpm,
-- VirtCode/hypr-dynamic-cursors) KDE'nin algılamasını kullanır: 1 sn geçmiş, en az 100 px alan.
-- Değerler Wayfire'daki [shake-cursor] ayarlarının karşılığıdır: oran 4, ×3 büyütme, 400 ms bekleme.
-- Büyük imleç ~/.local/share/icons/Bibata-Modern-Classic altındaki hyprcursor temasından gerçek
-- boyutunda yüklenir (hypr-masaustu/imlec-hyprcursor.sh). Kendi imlecini veren uygulamalarda
-- bulanık büyütme yerine temanın net ok imleci gösterilir.
if hl.plugin.dynamic_cursors ~= nil then
	hl.config({
		plugin = {
			dynamic_cursors = {
				enabled = true,
				mode = "none",
				shake = {
					enabled = true,
					threshold = 4.0,
					base = 3.0,
					speed = 0.0,
					limit = 3.0,
					timeout = 400,
					effects = false,
				},
				hyprcursor = {
					enabled = true,
					nearest = 0,
					resolution = -1,
					fallback = "left_ptr",
				},
			},
		},
	})
end

local vurgu_denetimi = nil

-- Başlık çubukları (resmî hyprbars eklentisi, hyprpm ile). Eklenti yüklenince yapılandırma
-- yeniden okunur; yüklenmeden önce bu bölüm atlanır.
if hl.plugin.hyprbars ~= nil then
	local renk = require("masaustu-renkler")
	hl.config({
		plugin = {
			hyprbars = {
				bar_height = CUBUK.yukseklik,
				bar_color = renk.cubuk,
				["col.text"] = renk.yazi,
				bar_text_font = "Noto Sans",
				bar_text_size = CUBUK.yazi_boyu,
				bar_text_weight = "medium",
				bar_text_align = "center",
				bar_buttons_alignment = "left",
				bar_padding = CUBUK.kenar_bosluk,
				bar_button_padding = CUBUK.dugme_bosluk,
				inactive_button_color = renk.dugme_pasif,
				bar_part_of_window = true,
				bar_precedence_over_border = true,
				bar_blur = false,
				icon_on_hover = false,
				on_double_click = [[hyprctl eval 'Masaustu.buyut("address:%window%")']],
			},
		},
	})
	-- Büyüme ve basılı köşe yerel masaustu-cubuk ayarlarıdır (eski derlemede yoktur).
	if hl.get_config("plugin:hyprbars:button_hover_grow") ~= nil then
		hl.config({ plugin = { hyprbars = { button_hover_grow = CUBUK.buyume, button_pressed_radius = CUBUK.basili_kose } } })
	end
	-- Sağ tık menüsü yerel masaustu-cubuk ayarıdır. Eski derleme ya da resmî hyprbars yüklüyken
	-- (ör. hyprpm yeniden derlemesi bitmeden) bilinmeyen anahtar yapılandırma hatası olmasın.
	if hl.get_config("plugin:hyprbars:on_right_click") ~= nil then
		hl.config({ plugin = { hyprbars = { on_right_click = [[hyprctl eval 'Masaustu.pencere_menusu("%window%")']] } } })
	end
	-- İlk eklenen düğme en kenarda durur.
	local yerel_dugme = hl.get_config("plugin:hyprbars:button_hover_grow") ~= nil
	for _, d in ipairs(DUGMELER) do
		local dugme = { bg_color = renk.dugme, fg_color = renk.dugme_simge, size = CUBUK.dugme, icon = d.yedek, action = d.eylem }
		if yerel_dugme then
			dugme.icon, dugme.font, dugme.fallback_icon = d.simge, SIMGE_YAZI_TIPI, d.yedek
			dugme.hover_bg_color, dugme.hover_fg_color = d.renk, d.simge_renk
		end
		hl.plugin.hyprbars.add_button(dugme)
		-- İki renk: etkin ve pasif kenarlık; imleç odakta olmayan pencerenin düğmesindeyken de görünür.
		hl.window_rule({ name = "masaustu-vurgu-" .. d.ad, match = { tag = "vurgu-" .. d.ad }, border_color = d.renk .. " " .. d.renk })
	end

	hl.window_rule({ name = "masaustu-cubuk-pasif", match = { focus = false }, ["hyprbars:title_color"] = renk.pasif_yazi })
	hl.window_rule({ name = "masaustu-cubuksuz-oto", match = { tag = ETIKET_OTO_CUBUKSUZ }, ["hyprbars:no_bar"] = true })
	hl.window_rule({ name = "masaustu-cubuksuz", match = { tag = ETIKET_CUBUKSUZ }, ["hyprbars:no_bar"] = true })
	hl.window_rule({ name = "masaustu-cubuklu", match = { tag = ETIKET_CUBUKLU }, ["hyprbars:no_bar"] = false })

	if hl.plugin.masaustu and hl.plugin.masaustu.istemci_suslu then
		for _, w in ipairs(hl.get_windows({ mapped = true })) do
			M._susleme(w.address, hl.plugin.masaustu.istemci_suslu(w.address))
		end
	end

	-- Düğme vurgusu. Hyprland 0.56.2 Lua'ya imleç hareketi olayı vermez; imleç konumu kısa
	-- aralıkla okunur ve imleç kıpırdamadıysa hiçbir hesap yapılmaz. Vurgu pencere etiketiyle
	-- verilir, böylece imleç ayrılınca kural kalkar ve tema rengi kendiliğinden döner.
	local vurgu = { adres = nil, etiket = nil, x = nil, y = nil }

	local function vurgu_etiketi(w)
		for _, t in ipairs(w.tags or {}) do
			if t:sub(1, 6) == "vurgu-" then
				return t
			end
		end
	end

	-- Yeniden yüklemeden kalmış vurgular temizlenir (Lua durumu yüklemeyle sıfırlanır).
	for _, w in ipairs(hl.get_windows()) do
		local t = vurgu_etiketi(w)
		if t then
			hl.dispatch(hl.dsp.window.tag({ tag = "-" .. t, window = w }))
		end
	end

	local function dugme_altindaki(imlec)
		local secilen, sira
		for _, w in ipairs(hl.get_windows({ mapped = true })) do
			if w.visible and not w.hidden and (w.fullscreen or 0) == 0 and type(w.at) == "table" and type(w.size) == "table" and not cubuksuz_mu(w) then
				local dugme_ust = w.at.y - CUBUK.yukseklik + (CUBUK.yukseklik - CUBUK.dugme) / 2
				if imlec.y >= dugme_ust and imlec.y < dugme_ust + CUBUK.dugme then
					local x = w.at.x + CUBUK.kenar_bosluk
					for i = 1, #DUGMELER do
						if imlec.x >= x and imlec.x < x + CUBUK.dugme + CUBUK.dugme_bosluk then
							if not secilen or w.focus_history_id < secilen.focus_history_id then
								secilen, sira = w, i
							end
							break
						end
						x = x + CUBUK.dugme + CUBUK.dugme_bosluk
					end
				end
			end
		end
		return secilen, sira
	end

	local function vurgu_guncelle()
		local imlec = hl.get_cursor_pos()
		if not imlec or (imlec.x == vurgu.x and imlec.y == vurgu.y) then
			return
		end
		vurgu.x, vurgu.y = imlec.x, imlec.y
		local w, sira = dugme_altindaki(imlec)
		local adres = w and w.address or nil
		local etiket = sira and ("vurgu-" .. DUGMELER[sira].ad) or nil
		if adres == vurgu.adres and etiket == vurgu.etiket then
			return
		end
		if vurgu.adres then
			local eski = hl.get_window("address:" .. vurgu.adres)
			if eski then
				hl.dispatch(hl.dsp.window.tag({ tag = "-" .. vurgu.etiket, window = eski }))
			end
		end
		vurgu.adres, vurgu.etiket = adres, etiket
		if w then
			hl.dispatch(hl.dsp.window.tag({ tag = "+" .. etiket, window = w }))
		end
	end

	vurgu_denetimi = vurgu_guncelle
end

-- Ortak denetim zamanlayıcısı. Hyprland 0.56.2 Lua'ya imleç hareketi ve boyutlandırma olayı
-- vermediği için ikisi de buradan izlenir; her biri ayrı korunur, biri hata verirse diğeri sürer.
local vurgu_adimi = olay(function()
	if vurgu_denetimi then
		vurgu_denetimi()
	end
end)
local denetim = { hizli_kalan = 0, zamanlayici = nil, aralik = ayar.denetim_aralik_ms }
local zamanlayici_kur

local bag_adimi = olay(function()
	if M._bagli_boyut(denetim.aralik) then
		denetim.hizli_kalan = ayar.hizli_tik
		if denetim.aralik ~= ayar.hizli_aralik_ms then
			zamanlayici_kur(ayar.hizli_aralik_ms)
		end
	elseif denetim.hizli_kalan > 0 then
		denetim.hizli_kalan = denetim.hizli_kalan - 1
		if denetim.hizli_kalan == 0 then
			zamanlayici_kur(ayar.denetim_aralik_ms)
		end
	end
end)

-- Çalışan bir zamanlayıcıda set_timeout aralığı değiştirmiyor (0.56.2'de ölçüldü); aralık
-- değişince zamanlayıcı yenisiyle değiştirilir.
zamanlayici_kur = function(aralik)
	if denetim.zamanlayici then
		denetim.zamanlayici:set_enabled(false)
	end
	denetim.aralik = aralik
	denetim.zamanlayici = hl.timer(function()
		vurgu_adimi()
		bag_adimi()
	end, { timeout = aralik, type = "repeat" })
end

-- Zamanlayıcı yalnız Hyprland çalışırken kurulur: 0.56.2'de --verify-config modunda hl.timer
-- olay döngüsü olmadığı için çöküyor. Yeniden yüklemede ekranlar hazırdır; ilk açılışta
-- hyprland.start beklenir.
local function denetimi_baslat()
	if not denetim.zamanlayici then
		zamanlayici_kur(ayar.denetim_aralik_ms)
	end
end
if #hl.get_monitors() > 0 then
	denetimi_baslat()
end
hl.on("hyprland.start", olay(denetimi_baslat))

return M
