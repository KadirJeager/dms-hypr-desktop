# Kaynak ve bakım

Hyprbars, resmî [hyprland-plugins](https://github.com/hyprwm/hyprland-plugins/tree/d2427d4d15b36df40468f5a58bbd67cdba19835d/hyprbars)
d2427d4d15b36df40468f5a58bbd67cdba19835d sürümünden alınmıştır (v0.57 etiketi bu commit'tedir; "hyprbars: add set_title"); BSD-3-Clause lisansı LICENSE dosyasındadır.
Hyprland 0.57.0 (0aa6745) ile aynı kaynak/ABI kullanılır. Derlenmiş sistem dosyaları düzenlenmez;
bu kaynak hyprpm tarafından masaustu-cubuk adıyla derlenir. Lua API/config ad alanı hyprbars kalır; yüklenen eklenti adı masaustu-cubuk olur.

Yerel fark: barDeco.cpp / barDeco.hpp fare basışının düğmesini takip eder; eşleşen
bırakma olayı konum/odak kontrolünden önce tüketilir. Böylece panel/dock üzerinde veya
odak başka pencereye geçtikten sonra bırakılan sürükleme kapanır. Başka bir işlem
sürüklemeyi daha önce bitirdiyse yalnız bize ait etkin hedef kapatılır; boş hedefe
ikinci kez dragEnd çağrılmaz. Güncellemede bu davranış ve testler/surukleme.py korunur.

İlk basışın zamanı çubuk oluşturulurken başlatılmaz; ilk tıklama çift tıklama değildir.
Gerçek sürükleme başlayınca çift tıklama kaydı sıfırlanır. `testler/buyuk_surukleme.py`
normal/yaslanmış büyütülmüş pencerede bu yolu gerçek fare girdisiyle doğrular.

Başlık düğmesi komutundaki `%window%`, düğmeye basıldığı anda çubuğun kendi pencere
adresine çevrilir. Asenkron exec sırasında odak başka pencereye geçse de küçült/büyüt/kapat hedefi
korunur. Aynı yer tutucusu başlığa çift tıklama komutunda da kullanılır. Doğrulama: `testler/kucultme.py`.

`on_right_click` yerel bir ayardır: sağ düğme (BTN_RIGHT) çubukta, düğmelerin üzeri dahil,
sürükleme başlatmaz; komut `%window%` yer tutucusuyla çalışır ve eşleşen bırakma yine
tüketilir. Boş bırakılırsa resmî davranış (sağ düğmeyle de taşıma) sürer. masaustu.lua bunu
`Masaustu.pencere_menusu` ile DMS pencere menüsüne bağlar. Doğrulama: `testler/pencere_menusu.py`.

Kaldırma (sürüm 1.1): 0.56'da eşlenmemiş ya da gizli pencerede (tepsiye kapanan Steam/Telegram)
süs silme ertelenir, çubuk dlclose'dan sonra yaşar ve fare dinleyicisi yüklenmemiş koda atlar
(2026-10-26 canlı oturum çöktü). 0.57 `CWindowPresentation::updateDecorations` bekleyen süsü
eşlenmemiş/gizli pencerede de hemen listeden çıkarır. Yükleme sırası yine PLUGIN_EXIT, sonra
Hyprland'in kendi süs temizliği, sonra dlclose olduğu için PLUGIN_EXIT çubukları `.so` hâlâ
eşlenmişken `presentation().removeDecoration` ile siler.
Doğrulama: `testler/cubuk_kaldirma.py` (eski sürümle düşer: `HYPRBARS_TEST_PLUGIN=<eski .so>`).

M3 düğmeleri (yerel): `add_button` isteğe bağlı `hover_bg_color`, `hover_fg_color` ve `font`
alır; `plugin:hyprbars:button_hover_grow` (px, varsayılan 0) üzerine gelince düğmeyi büyütür,
`plugin:hyprbars:button_pressed_radius` (px, varsayılan -1 = kapalı) basılıyken daireyi yuvarlak
köşeli kareye çevirir. Üzerinde/basılı durumları düğme başına Hyprland animasyon değişkenleridir
("border" animasyon ayarı; masaustu-hareket.lua'da DMS eğrisi). Simge en büyük boyutta bir kez
rasterleştirilir, iki renk dokusu arasında geçiş yapılır. Yeni alanlar verilmezse resmî görünüm
sürer. masaustu.lua bunları yalnız ayar varsa kullanır (eski .so ile de yüklenir). Doğrulama:
`testler/kucultme.py` (düğme konumları CUBUK ölçülerinden okunur).

`font` verilen düğmede yazı tipi Pango'da yoksa add_button fontconfig'i yeniden okur
(`FcInitReinitialize` + `pango_fc_font_map_config_changed`): oturum açıkken kurulan yazı tipi
yapılandırma yeniden yüklenince bulunur. Yine yoksa `fallback_icon` çizilir; verilmemişse
yapılandırma hatası verilir. Aksi hâlde simge kod noktası başka yazı tipinin (Nerd Font) özel
kullanım simgesine düşüyordu. Doğrulama: `testler/cubuk_yazi_tipi.py` (1.2 ile düşer).
