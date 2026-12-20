// hypr-masaustu: masaustu.lua için ince köprü eklentisi (Hyprland 0.57).
//
// Hyprland'in Lua yapılandırmasına vermediği girdileri masaustu.lua'ya iletir:
//  1. Uygulamanın kendi küçült isteği: xdg_toplevel.set_minimized, X11'de _NET_WM_STATE_HIDDEN ve
//     WM_CHANGE_STATE iconic. 0.57 bunu SBackendStateRequest.minimized olarak yayar;
//     CWindow::onUpdateState yalnız tam ekran ve büyütmeyi okur.
//  2. Pencere sürükleme: sürükleme eşiği aşılınca, imleç her kıpırdadığında ve bırakılınca.
//     Kenara bırakınca yaslama ve yaslanmış pencereyi çekince eski boyuna dönme Lua'dadır.
//  3. Boyutlandırma başlangıcı: Hyprland kenar tutması ya da uygulamanın xdg_toplevel.resize
//     isteği. Yaslı pencerede ekran kenarının kilidi Lua'dadır (Masaustu._boyut_basladi).
//
// Lua'ya olayla değil eval ile ulaşılır. 0.57'de eklenti olaylarının hl.on dinleyicileri
// yapılandırma yeniden yüklenince bağlanmıyor (CLuaEventHandler yalnız sonradan eklenen eklenti
// olaylarını bağlar); eval her zaman o anki Masaustu tablosunu çağırır.
//
// Lua'ya verdiği başlıca işlevler:
//  hl.plugin.masaustu.bildir(olay, veri)      soket2'ye "masaustu" önekli olay yazar (DMS katmanları)
//  hl.plugin.masaustu.suruklemeyi_tazele()    süren sürüklemenin çıkış noktasını pencerenin
//                                             güncel kutusuna taşır (sürükleme sırasında boyut
//                                             değişince pencere imleçten kopmasın diye)
//  hl.plugin.masaustu.kutuya_yerlestir(adres, x, y, gen, yük)
//                                             serbest pencerenin kutusunu tek adımda kurar;
//                                             hl.dsp.window.resize kutuyu merkezden büyüttüğü
//                                             için tek sayılı farkta yarım piksel kayıyordu
//  hl.plugin.masaustu.boyutlanan()            fareyle boyutlandırılan pencerenin adresi ya da nil
//  hl.plugin.masaustu.boyut_kenari(adres, m)  süren boyutlandırmayı yalnız m kenarlarıyla sürdürür
//                                             (0: bırakır); boyutlandırma başlayınca Lua'ya
//                                             Masaustu._boyut_basladi(adres, x, y) ile sorulur

#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/desktop/view/WLSurface.hpp>
#include <hyprland/src/desktop/view/LayerSurface.hpp>
#include <hyprland/protocols/wlr-layer-shell-unstable-v1.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/state/ViewHitTester.hpp>
#include <hyprland/src/desktop/state/ViewState.hpp>
#include <hyprland/src/managers/SeatManager.hpp>
#include <hyprland/src/debug/log/Logger.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/layout/target/Target.hpp>
#include <hyprland/src/ipc/s2/S2.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstring>
#include <format>
#include <string>
#include <vector>

extern "C" {
#include <lua.h>
#include <lauxlib.h>
}

static HANDLE PHANDLE = nullptr;

// Do NOT change this function.
APICALL EXPORT std::string PLUGIN_API_VERSION() {
    return HYPRLAND_API_VERSION;
}

static std::string adresi(const PHLWINDOW& w) {
    return std::format("0x{:x}", reinterpret_cast<uintptr_t>(w.get()));
}

static void luaCagir(const std::string& kod) {
    const auto SONUC = HyprlandAPI::invokeHyprctlCommand("eval", kod);
    if (SONUC != "ok")
        LOG(Log::ERR, "[masaustu] {} -> {}", kod, SONUC);
}

static bool boyutlandiriliyor(eMouseBindMode kip) {
    return kip == MBIND_RESIZE || kip == MBIND_RESIZE_FORCE_RATIO || kip == MBIND_RESIZE_BLOCK_RATIO;
}

// Boyutlandırma başlayınca, ilk kıpırtıdan önce masaustu.lua'ya hangi kenarların boyutlanacağı
// sorulur (yaslı pencerede ekran kenarı kilitli; Masaustu._boyut_basladi → boyut_kenari).
// Hyprland kenar tutmasında düğme olayından hemen sonra, tutulan kenar bilinmeden; uygulama
// kendi kenarından başlatınca (xdg_toplevel.resize, ör. Electron) istediği kenarlarla sorulur.
static void boyutKenariniSor(const PHLWINDOW& w, std::optional<uint8_t> kenar) {
    const auto& DENETCI = g_layoutManager->dragController();
    const auto  HEDEF   = DENETCI->target();
    if (!w || !HEDEF || HEDEF->window() != w || !boyutlandiriliyor(DENETCI->mode()))
        return;
    const auto IMLEC = g_pInputManager->getMouseCoordsInternal();
    luaCagir(std::format("Masaustu._boyut_basladi(\"{}\", {}, {}, {})", adresi(w), IMLEC.x, IMLEC.y, kenar ? std::to_string(*kenar) : "nil"));
}

// Desktop::View::eBackendResizeEdge → Layout::eRectCorner bitleri.
static uint8_t kenarBitleri(Desktop::View::eBackendResizeEdge kenar) {
    using enum Desktop::View::eBackendResizeEdge;
    switch (kenar) {
        case BACKEND_RESIZE_EDGE_TOP: return Layout::CORNER_TOP;
        case BACKEND_RESIZE_EDGE_BOTTOM: return Layout::CORNER_BOTTOM;
        case BACKEND_RESIZE_EDGE_LEFT: return Layout::CORNER_LEFT;
        case BACKEND_RESIZE_EDGE_RIGHT: return Layout::CORNER_RIGHT;
        case BACKEND_RESIZE_EDGE_TOP_LEFT: return Layout::CORNER_TOPLEFT;
        case BACKEND_RESIZE_EDGE_TOP_RIGHT: return Layout::CORNER_TOPRIGHT;
        case BACKEND_RESIZE_EDGE_BOTTOM_LEFT: return Layout::CORNER_BOTTOMLEFT;
        case BACKEND_RESIZE_EDGE_BOTTOM_RIGHT: return Layout::CORNER_BOTTOMRIGHT;
        default: return 0;
    }
}

static void x11Kucult(const PHLWINDOW& w) {
    if (!w || !w->backend().isX11())
        return;
    w->backend().setMinimized(true);
    // Same-size configure is the ICCCM notify that carries the hidden state.
    w->backend().configure({w->position(Desktop::View::IGeometric::GEOMETRIC_GOAL), w->size(Desktop::View::IGeometric::GEOMETRIC_GOAL)}, w->m_monitor.lock(), true);
}

#include "kucultme.hpp"

#include "masaustu-yerlesim.hpp"
#include "susleme.hpp"

static bool ozelAlan(const PHLWORKSPACE& ws) {
    return ws && ws->type() == Workspace::eWorkspaceType::SPECIAL;
}

static void oneGetir(const PHLWINDOW &w) {
    if (w && w->mapped() && w->m_workspace && w->m_workspace->visible() && w->isFloating())
        Desktop::windowState()->raise(w);
}
static SP<CEventLoopTimer> g_oneGetirZamanlayici;
static SP<CEventLoopTimer> g_olayAdimZamanlayici;
static SP<CEventLoopTimer> g_yerlesimZamanlayici;
static bool                g_adimPlanli        = false;
static bool                g_sonBoyutlaniyordu = false;
static int                 g_planliGecikmeMs   = 0;
static std::chrono::steady_clock::time_point g_sonAdimZamani = {};

static void luaOlayAdimiCalistir() {
    const auto SIMDI = std::chrono::steady_clock::now();
    int        gecen = 50;
    if (g_sonAdimZamani.time_since_epoch().count() != 0) {
        gecen = static_cast<int>(std::clamp<long long>(
            std::chrono::duration_cast<std::chrono::milliseconds>(SIMDI - g_sonAdimZamani).count(), 0, 5000));
    }
    g_sonAdimZamani = SIMDI;
    luaCagir(std::format("Masaustu._olay_adimi({})", gecen));
}

static void luaOlayAdimiPlanla(int gecikmeMs) {
    if (!g_olayAdimZamanlayici)
        return;
    if (g_adimPlanli && gecikmeMs >= g_planliGecikmeMs)
        return;
    g_adimPlanli      = true;
    g_planliGecikmeMs = gecikmeMs;
    g_olayAdimZamanlayici->updateTimeout(std::chrono::milliseconds(gecikmeMs));
}

static int luaOneGetir(lua_State *L) {
    oneGetir(Kucultme::bul(luaL_checkstring(L, 1)));
    return 0;
}

// ---------------------------------------------------------------------------------------------
// Uygulamanın kendi küçült isteği

struct SIstekIzleyici {
    PHLWINDOWREF        pencere;
    CHyprSignalListener dinleyici;
    CHyprSignalListener boyutDinleyici;
};

static std::vector<SIstekIzleyici> g_istekIzleyicileri;

// İstek istemcinin durum sinyalinde alınır. Animasyon açıksa Kucultme tamamlandığında
// gizler ve X11 durumunu yollar. Kapalıysa aşağıdaki eşzamanlı yol XWM olay turunda
// kalır; turun sonundaki xcb_flush HIDDEN değişikliğini gönderir.
static void kucultIstegi(const PHLWINDOW& w) {
    if (!w->mapped())
        return;

    luaCagir(std::format("Masaustu._kucult_istegi(\"{}\")", adresi(w)));

    // X11 istemcisi küçültüldüğünü öğrensin; geri gelince Hyprland pencereyi etkinleştirirken
    // bu durumu kendisi kaldırır (XWaylandManager::activateSurface).
    if (ozelAlan(w->m_workspace))
        x11Kucult(w);
}

static void izleyicileriTemizle() {
    std::erase_if(g_istekIzleyicileri, [](const auto& i) { return i.pencere.expired(); });
}

static void istekleriIzle(const PHLWINDOW& w) {
    izleyicileriTemizle();
    if (!w || std::ranges::any_of(g_istekIzleyicileri, [&w](const auto& i) { return i.pencere.lock() == w; }))
        return;

    // Wayland sıfırlamadan önce, X11 kopyalayıp sıfırladıktan sonra aynı isteği yayınlar.
    // Alan kopyadır; yüzeydeki isteği burada tekrar tüketmek gerekmez.
    auto dinleyici = w->backend().m_events.stateRequest.listen([ref = PHLWINDOWREF{w}](const Desktop::View::SBackendStateRequest& istek) {
        if (!istek.minimized.value_or(false))
            return;
        if (const auto W = ref.lock())
            kucultIstegi(W);
    });

    // Pencere isteği kendi dinleyicisinde boyutlandırmayı başlatır; hangisinin önce çağrılacağına
    // bağlı kalmamak için başlamadıysa olay döngüsünün sonraki turunda sorulur.
    auto boyutDinleyici = w->backend().m_events.resizeRequest.listen([ref = PHLWINDOWREF{w}](Desktop::View::eBackendResizeEdge kenar) {
        const auto W     = ref.lock();
        const auto BITLER = kenarBitleri(kenar);
        if (!W || !BITLER)
            return;
        const auto HEDEF = g_layoutManager->dragController()->target();
        if (HEDEF && HEDEF->window() == W)
            boyutKenariniSor(W, BITLER);
        else
            g_pEventLoopManager->doLater([ref, BITLER] { boyutKenariniSor(ref.lock(), BITLER); });
    });

    g_istekIzleyicileri.emplace_back(SIstekIzleyici{.pencere = w, .dinleyici = std::move(dinleyici), .boyutDinleyici = std::move(boyutDinleyici)});
}

static void istekleriBirak(const PHLWINDOW& w) {
    std::erase_if(g_istekIzleyicileri, [&w](const auto& i) { return i.pencere.expired() || i.pencere.lock() == w; });
}

// ---------------------------------------------------------------------------------------------
// Pencere sürükleme

static struct {
    PHLWINDOWREF pencere;
    std::string  adres; // pencere kapanmış olsa da Lua'ya iptal bildirilebilsin
    bool         bildirimBekliyor = false;
} g_surukleme;

// Record before core/hyprbars can unmaximize and center the target. Matching
// the window prevents a press on another surface from restoring this one.
static struct {
    PHLWINDOWREF pencere;
    CBox kutu;
    Vector2D imlec;
} g_buyukTutus;
static UP<SEventLoopDoLaterLock> g_buyukTutusIslemi;

static void buyukTutusuKaydet(const IPointer::SButtonEvent& olay) {
    if (olay.state != WL_POINTER_BUTTON_STATE_PRESSED)
        return;
    g_buyukTutus = {};
    const auto imlec = g_pInputManager->getMouseCoordsInternal();
    Desktop::CViewHitTester hitTester{*Desktop::viewState()};
    const auto w = hitTester.windowAt(imlec, Desktop::View::RESERVED_EXTENTS |
        Desktop::View::INPUT_EXTENTS | Desktop::View::ALLOW_FLOATING);
    if (w && w->isFloating() && Fullscreen::controller()->getFullscreenModes(w).internal != Fullscreen::FSMODE_NONE)
        g_buyukTutus = {w, w->geometricBox(Desktop::View::IGeometric::GEOMETRIC_GOAL), imlec};
}

static void buyukTutusuGeriVer(const PHLWINDOW& w, const Vector2D& imlec) {
    if (g_buyukTutus.pencere.lock() != w)
        return;
    const auto eski = g_buyukTutus.kutu;
    const auto tutus = g_buyukTutus.imlec;
    g_buyukTutus = {};
    const auto modes = Fullscreen::controller()->getFullscreenModes(w);
    if (modes.internal != Fullscreen::FSMODE_NONE || modes.client != Fullscreen::FSMODE_NONE)
        Fullscreen::controller()->setFullscreenMode(w, Fullscreen::FSMODE_NONE, Fullscreen::FSMODE_NONE);
    const auto target = w->layoutTarget();
    const auto size = target->position().size();
    const auto oran = std::clamp((tutus.x - eski.x) / std::max(1.0, eski.w), 0.0, 1.0);
    const auto dy = tutus.y - eski.y;
    // Server title bars retain their height; content grabs retain their ratio.
    const auto y = imlec.y - (dy <= 0 ? dy : std::clamp(dy / std::max(1.0, eski.h), 0.0, 1.0) * size.y);
    g_layoutManager->setTargetGeom(CBox{{std::round(imlec.x - oran * size.x), std::round(y)}, size}, target);
    target->warpPositionSize();
    g_layoutManager->dragController()->updateDragWindow();
}

static PHLWINDOW surukleneniBul() {
    if (!g_layoutManager)
        return nullptr;
    const auto& DENETCI = g_layoutManager->dragController();
    if (!DENETCI || DENETCI->mode() != MBIND_MOVE)
        return nullptr;
    const auto HEDEF = DENETCI->target();
    return HEDEF ? HEDEF->window() : nullptr;
}

static void suruklemeyiBitir(bool birakildi) {
    const auto W     = g_surukleme.pencere.lock();
    const auto ADRES = g_surukleme.adres;
    g_surukleme      = {};
    if (ADRES.empty())
        return;

    if (birakildi && W && W->mapped()) {
        const auto IMLEC = g_pInputManager->getMouseCoordsInternal();
        luaCagir(std::format("Masaustu._birak(\"{}\", {}, {})", ADRES, IMLEC.x, IMLEC.y));
    } else
        luaCagir(std::format("Masaustu._surukleme_iptal(\"{}\")", ADRES));
}

static void imlecKipirdadi(const Vector2D& imlec) {
    if (g_layoutManager) {
        const auto& DENETCI = g_layoutManager->dragController();
        const bool  BOYUT   = DENETCI && DENETCI->target() && boyutlandiriliyor(DENETCI->mode());
        if (BOYUT)
            g_sonBoyutlaniyordu = true;
        luaOlayAdimiPlanla(BOYUT ? 16 : 33);
    }

    const auto W      = surukleneniBul();
    const auto ONCEKI = g_surukleme.pencere.lock();

    if (!g_surukleme.adres.empty() && (!ONCEKI || ONCEKI != W))
        suruklemeyiBitir(false);

    if (!W)
        return;

    // Eşik aşılmadan önceki kıpırtılar tıklama sayılır (ör. başlık çubuğuna tıklamak). Eşik 0 iken
    // Hyprland pencereyi ilk kıpırtıda taşır; o durumda "eşik aşıldı" bayrağı hiç kalkmaz
    // (KeybindManager sürüklemeyi başlattıktan sonra bayrağı sıfırlar), bu yüzden bakılmaz.
    static auto PESIK = CConfigValue<Config::INTEGER>("binds:drag_threshold");
    if (*PESIK > 0 && !g_layoutManager->dragController()->dragThresholdReached())
        return;

    const bool ILK = g_surukleme.adres.empty();
    if (ILK) {
        g_surukleme.pencere = W;
        g_surukleme.adres   = adresi(W);
        buyukTutusuGeriVer(W, imlec);
    }

    luaCagir(std::format("Masaustu._surukle(\"{}\", {}, {}, {})", g_surukleme.adres, imlec.x, imlec.y, ILK ? "true" : "false"));
}

// Bir katman odağı alınca 0.57 releaseAllMouseButtons() ile basılı düğmeleri
// temizler, ancak DragController'ı kapatmaz. Fiziksel bırakılış InputManager'da
// "basılı değildi" diye atlanır. Bırakma sınırında aynı işlemi bitir: boyutlandırma
// imleci, xdg resizing durumu ve son geometri Hyprland'in kendi kapanışından geçer.
// Zaman aşımı/polling yok; sonraki bir basışın başlattığı işleme dokunulmaz.
static uint64_t g_dugmeSirasi = 0;


static void eksikBirakmayiTamamla(const IPointer::SButtonEvent& olay) {
    const auto SIRA = ++g_dugmeSirasi;
    if (olay.state != WL_POINTER_BUTTON_STATE_RELEASED || g_pInputManager->hasHeldButtons())
        return;
    const auto& DENETCI = g_layoutManager->dragController();
    const auto HEDEF = DENETCI->target();
    const auto KIP = DENETCI->mode();
    if (!HEDEF || !boyutlandiriliyor(KIP))
        return;
    g_pEventLoopManager->doLater([SIRA, HEDEF, KIP] {
        const auto& denetci = g_layoutManager->dragController();
        if (SIRA != g_dugmeSirasi || denetci->target() != HEDEF || denetci->mode() != KIP || g_pInputManager->hasHeldButtons())
            return;
        g_layoutManager->endDragTarget();
    });
}

// Hyprland'de katman (bar, popout, masaüstü widget'ı, bildirim) klavyeyi OnDemand ile aldığında,
// klavye orada kalırken odaktaki pencereye tıklamak klavyeyi o pencereye geri vermiyor:
// processMouseDownNormal yalnız odaktaki *pencere* değiştiyse refocus ediyor, katman odağı
// m_focusWindow'u değiştirmediği için aynı pencereye tıklama erken dönüyor. Belirti: pencere
// etkin görünür ama tuşlar gitmez; Alt+Tab (gerçek odak değişimi) düzeltir. Tıklamanın anlamı
// "klavyeyi tıklanan yere ver" olduğu için, katman odağı sahiplenmiyorsa (Exclusive değilse ve
// sürüp giden bir compositor grab'i yoksa) klavye imlecin altındaki pencereye bırakılır.
static void tiklamadaKlavyeyiPencereyeVer() {
    if (g_pSeatManager->m_seatGrab)
        return;

    const auto P = g_pSeatManager->m_state.pointerFocus.lock();
    const auto K = g_pSeatManager->m_state.keyboardFocus.lock();
    if (!P || !K || P == K)
        return;

    const auto PSURF = Desktop::View::CWLSurface::fromResource(P);
    const auto PV    = PSURF ? PSURF->view() : nullptr;
    const auto PW    = PV ? Desktop::View::CWindow::fromView(PV) : nullptr;
    if (!PW)
        return;

    const auto KSURF = Desktop::View::CWLSurface::fromResource(K);
    const auto KV    = KSURF ? KSURF->view() : nullptr;
    const auto KLS   = KV ? Desktop::View::CLayerSurface::fromView(KV) : nullptr;
    if (!KLS || KLS->m_keyboardInteractivity == ZWLR_LAYER_SURFACE_V1_KEYBOARD_INTERACTIVITY_EXCLUSIVE)
        return;

    Desktop::focusState()->fullWindowFocus(PW, Desktop::FOCUS_REASON_CLICK);
}

static void dugmeDegisti(const IPointer::SButtonEvent& olay) {
    eksikBirakmayiTamamla(olay);
    if (olay.state == WL_POINTER_BUTTON_STATE_RELEASED && g_sonBoyutlaniyordu) {
        g_sonBoyutlaniyordu = false;
        luaOlayAdimiPlanla(16);
        if (g_yerlesimZamanlayici)
            g_yerlesimZamanlayici->updateTimeout(std::chrono::milliseconds(150));
    }
    if (olay.state == WL_POINTER_BUTTON_STATE_PRESSED) {
        g_pEventLoopManager->doLater([] {
            const auto HEDEF = g_layoutManager->dragController()->target();
            boyutKenariniSor(HEDEF ? HEDEF->window() : nullptr, std::nullopt);
        });
        // Core'un odak işini aynı olayda bitir; kararı sonraki turda ver.
        g_pEventLoopManager->doLater([] { tiklamadaKlavyeyiPencereyeVer(); });
    }
    if (olay.state != WL_POINTER_BUTTON_STATE_RELEASED || g_surukleme.adres.empty() || g_surukleme.bildirimBekliyor)
        return;

    // Hyprland sürüklemeyi bu düğme olayını işlerken bitirir; sonuç olay döngüsünün bir sonraki
    // turunda okunur. Başka bir düğme bırakıldıysa sürükleme sürüyordur.
    g_surukleme.bildirimBekliyor = true;
    g_pEventLoopManager->doLater([] {
        g_surukleme.bildirimBekliyor = false;
        if (g_surukleme.adres.empty())
            return;
        const auto W = g_surukleme.pencere.lock();
        if (W && surukleneniBul() == W)
            return;
        suruklemeyiBitir(true);
    });
}

// ---------------------------------------------------------------------------------------------
// Lua işlevleri

static int luaBildir(lua_State* L) {
    const char* OLAY = luaL_checkstring(L, 1);
    const char* VERI = luaL_optstring(L, 2, "");

    if (std::strncmp(OLAY, "masaustu", 8) != 0)
        return luaL_error(L, "hl.plugin.masaustu.bildir: olay adı \"masaustu\" ile başlamalı");
    if (std::strpbrk(OLAY, ">\n") || std::strchr(VERI, '\n'))
        return luaL_error(L, "hl.plugin.masaustu.bildir: olay adı '>' ya da satır sonu, veri satır sonu içeremez");

    IPC::Socket2::sock()->postEvent({.event = OLAY, .data = VERI});
    return 0;
}

static int luaSuruklemeyiTazele(lua_State* L) {
    const auto& DENETCI = g_layoutManager->dragController();
    bool        tazelendi = false;
    if (DENETCI && DENETCI->mode() == MBIND_MOVE && DENETCI->target())
        tazelendi = !DENETCI->updateDragWindow();
    lua_pushboolean(L, tazelendi);
    return 1;
}

// Fareyle boyutlandırılan pencerenin adresi; yoksa nil. Bağlı boyutlandırma o pencereyi
// kullanıcının sürdüğü kutuya bırakır, bırakılınca bölme çizgisine hizalar.
static int luaBoyutlanan(lua_State* L) {
    const auto& DENETCI = g_layoutManager->dragController();
    const auto  HEDEF   = DENETCI && boyutlandiriliyor(DENETCI->mode()) ? DENETCI->target() : nullptr;
    const auto  W       = HEDEF ? HEDEF->window() : nullptr;
    if (W)
        lua_pushstring(L, adresi(W).c_str());
    else
        lua_pushnil(L);
    return 1;
}

// Süren boyutlandırmayı yalnız verilen kenarlarla (Layout::eRectCorner bitleri) yeniden başlatır;
// 0 boyutlandırmayı bırakır. Pencere başka bir işlemdeyse dokunulmaz.
static int luaBoyutKenari(lua_State* L) {
    const auto  W       = Kucultme::bul(luaL_checkstring(L, 1));
    const auto  MASKE   = luaL_checkinteger(L, 2);
    const auto& DENETCI = g_layoutManager->dragController();
    const auto  HEDEF   = DENETCI->target();
    const auto  KIP     = DENETCI->mode();
    if (!W || !HEDEF || HEDEF->window() != W || !boyutlandiriliyor(KIP) || MASKE < 0 || MASKE > (Layout::CORNER_TOPLEFT | Layout::CORNER_BOTTOMRIGHT)) {
        lua_pushboolean(L, false);
        return 1;
    }
    g_layoutManager->endDragTarget();
    if (MASKE != 0)
        g_layoutManager->beginDragTarget(HEDEF, KIP, sc<Layout::eRectCorner>(MASKE));
    lua_pushboolean(L, true);
    return 1;
}

static int luaKutuyaYerlestir(lua_State* L) {
    const auto W    = Kucultme::bul(luaL_checkstring(L, 1));
    const auto KUTU = CBox{luaL_checknumber(L, 2), luaL_checknumber(L, 3), luaL_checknumber(L, 4), luaL_checknumber(L, 5)};
    const auto HEDEF = W && W->mapped() && W->isFloating() ? W->layoutTarget() : nullptr;
    if (!HEDEF || KUTU.w < 1 || KUTU.h < 1 || Fullscreen::controller()->isFullscreen(W)) {
        lua_pushboolean(L, false);
        return 1;
    }
    g_layoutManager->setTargetGeom(KUTU, HEDEF);
    // Hyprland'in kendi resize/move yolu gibi: sürüklenen pencere kutusuyla anında eşitlenir.
    if (g_layoutManager->dragController()->target() == HEDEF)
        HEDEF->warpPositionSize();
    lua_pushboolean(L, true);
    return 1;
}

// ---------------------------------------------------------------------------------------------

static void suslemeyiBildir(const PHLWINDOW& w, bool csd) {
    if (!w || !w->mapped())
        return;
    luaCagir(std::format("Masaustu._susleme(\"{}\", {})", adresi(w), csd ? "true" : "false"));
}

static int luaIstemciSuslu(lua_State* L) {
    const auto W = Kucultme::bul(luaL_checkstring(L, 1));
    if (!W) {
        lua_pushnil(L);
        return 1;
    }
    lua_pushboolean(L, Susleme::durum(W).istemciSuslu);
    return 1;
}

static int luaSuslemeTani(lua_State* L) {
    const auto W = Kucultme::bul(luaL_checkstring(L, 1));
    if (!W) {
        lua_pushnil(L);
        return 1;
    }
    const auto TANI = Susleme::durum(W).tani;
    lua_pushlstring(L, TANI.c_str(), TANI.size());
    return 1;
}

static std::vector<CHyprSignalListener> g_dinleyiciler;

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE handle) {
    PHANDLE = handle;

    const std::string HASH        = __hyprland_api_get_hash();
    const std::string CLIENT_HASH = __hyprland_api_get_client_hash();
    if (HASH != CLIENT_HASH) {
        HyprlandAPI::addNotification(PHANDLE, "[masaustu] Hyprland sürümü eklentinin derlendiği sürümle aynı değil; hyprpm update çalıştırın.", CHyprColor{1.0, 0.2, 0.2, 1.0},
                                     8000);
        throw std::runtime_error("[masaustu] sürüm uyuşmazlığı");
    }

    MasaustuYerlesim::baslat();
    Susleme::baslat(PHANDLE, suslemeyiBildir);
    auto& olaylar = Event::bus()->m_events;
    g_dinleyiciler.push_back(olaylar.workspace.createdEarly.listen([](PHLWORKSPACEREF ws) {
        MasaustuYerlesim::degistir(ws.lock(), true);
    }));
    g_dinleyiciler.push_back(olaylar.config.preReload.listen([] { Kucultme::temizle(true); }));
    g_dinleyiciler.push_back(olaylar.window.active.listen([](PHLWINDOW w, Desktop::eFocusReason sebep) {
        if (sebep != Desktop::FOCUS_REASON_FFM) oneGetir(w);
    }));
    g_oneGetirZamanlayici = makeShared<CEventLoopTimer>(std::nullopt, [](SP<CEventLoopTimer>, void *) {
        const auto surf = Desktop::View::CWLSurface::fromResource(g_pSeatManager->m_state.pointerFocus.lock());
        const auto w = surf ? Desktop::View::CWindow::fromView(surf->view()) : nullptr;
        if (w && w == Desktop::focusState()->window()) oneGetir(w);
    }, nullptr);
    g_pEventLoopManager->addTimer(g_oneGetirZamanlayici);
    g_olayAdimZamanlayici = makeShared<CEventLoopTimer>(std::nullopt, [](SP<CEventLoopTimer>, void*) {
        g_adimPlanli = false;
        luaOlayAdimiCalistir();
    }, nullptr);
    g_pEventLoopManager->addTimer(g_olayAdimZamanlayici);
    g_yerlesimZamanlayici = makeShared<CEventLoopTimer>(std::nullopt, [](SP<CEventLoopTimer>, void*) {
        luaOlayAdimiCalistir();
    }, nullptr);
    g_pEventLoopManager->addTimer(g_yerlesimZamanlayici);
    g_dinleyiciler.push_back(olaylar.input.mouse.button.listen([](IPointer::SButtonEvent e, Event::SCallbackInfo&) {
        buyukTutusuKaydet(e);
        if (e.state != WL_POINTER_BUTTON_STATE_PRESSED || e.button != 272) return;
        // Core focus/decorations finish first. Layer surfaces/popups do not raise
        // a window beneath them; an already focused max can still be raised.
        g_oneGetirZamanlayici->updateTimeout(std::chrono::milliseconds(0));
    }));
    g_dinleyiciler.push_back(olaylar.window.open.listen([](PHLWINDOW w) {
        istekleriIzle(w);
        suslemeyiBildir(w, Susleme::durum(w).istemciSuslu);
        luaOlayAdimiPlanla(30);
    }));
    g_dinleyiciler.push_back(olaylar.window.openLate.listen([](PHLWINDOW w) {
        MasaustuYerlesim::BoyutHafizasi::acildi(w);
        suslemeyiBildir(w, Susleme::durum(w).istemciSuslu);
    }));
    g_dinleyiciler.push_back(olaylar.window.fullscreen.listen([](PHLWINDOW w) {
        luaOlayAdimiPlanla(30);
        if (g_buyukTutus.pencere.lock() != w || surukleneniBul() != w ||
            Fullscreen::controller()->getFullscreenModes(w).internal != Fullscreen::FSMODE_NONE)
            return;
        // Core finishes centering/reinitializing its drag in this event. Restore
        // the grip at the end of the event, before waiting for another motion.
        g_buyukTutusIslemi = g_pEventLoopManager->doLaterLock([weak = PHLWINDOWREF{w}] {
            const auto target = weak.lock();
            if (target && target->mapped() && surukleneniBul() == target)
                imlecKipirdadi(g_pInputManager->getMouseCoordsInternal());
        });
    }));
    g_dinleyiciler.push_back(olaylar.window.close.listen([](PHLWINDOW w) {
        if (g_surukleme.pencere.lock() == w)
            suruklemeyiBitir(false);
        if (g_buyukTutus.pencere.lock() == w)
            g_buyukTutus = {};
        Kucultme::kapandi(w);
        istekleriBirak(w);
        // A resize just before closing (and maybe logging out) is not left to the timer.
        MasaustuYerlesim::BoyutHafizasi::yaz();
        luaOlayAdimiPlanla(30);
    }));
    g_dinleyiciler.push_back(olaylar.window.destroy.listen([](PHLWINDOWREF) { izleyicileriTemizle(); }));
    g_dinleyiciler.push_back(olaylar.input.mouse.move.listen([](Vector2D imlec, Event::SCallbackInfo&) { imlecKipirdadi(imlec); }));
    g_dinleyiciler.push_back(olaylar.input.mouse.button.listen([](IPointer::SButtonEvent olay, Event::SCallbackInfo&) { dugmeDegisti(olay); }));

    for (const auto& w : Desktop::windowState()->windows()) {
        if (w->mapped())
            istekleriIzle(w);
    }

    bool tamam = HyprlandAPI::addLuaFunction(PHANDLE, "masaustu", "bildir", luaBildir);
    tamam      = HyprlandAPI::addLuaFunction(PHANDLE, "masaustu", "suruklemeyi_tazele", luaSuruklemeyiTazele) && tamam;
    tamam = HyprlandAPI::addLuaFunction(PHANDLE, "masaustu", "kutuya_yerlestir", luaKutuyaYerlestir) && tamam;
    tamam = HyprlandAPI::addLuaFunction(PHANDLE, "masaustu", "boyutlanan", luaBoyutlanan) && tamam;
    tamam = HyprlandAPI::addLuaFunction(PHANDLE, "masaustu", "boyut_kenari", luaBoyutKenari) && tamam;
    tamam = HyprlandAPI::addLuaFunction(PHANDLE, "masaustu", "goruntu_kutusu", Kucultme::goruntuKutusu) && tamam;
    tamam = HyprlandAPI::addLuaFunction(PHANDLE, "masaustu", "one_getir", luaOneGetir) && tamam;
    tamam = HyprlandAPI::addLuaFunction(PHANDLE, "masaustu", "kuculuyor", Kucultme::suruyor) && tamam;
    tamam = HyprlandAPI::addLuaFunction(PHANDLE, "masaustu", "kucult", Kucultme::baslat) && tamam;
    tamam = HyprlandAPI::addLuaFunction(PHANDLE, "masaustu", "geri_getir", Kucultme::geriGetir) && tamam;
    tamam = HyprlandAPI::addLuaFunction(PHANDLE, "masaustu", "istemci_suslu", luaIstemciSuslu) && tamam;
    tamam = HyprlandAPI::addLuaFunction(PHANDLE, "masaustu", "susleme_tani", luaSuslemeTani) && tamam;
    if (!tamam)
        HyprlandAPI::addNotification(PHANDLE, "[masaustu] Lua işlevleri kaydedilemedi; yapılandırma Lua değil mi?", CHyprColor{1.0, 0.2, 0.2, 1.0}, 8000);

    // Lua tarafı eklentinin varlığını hl.plugin.masaustu ile anlar; Hyprland eklenti yüklendikten
    // sonra yapılandırmayı kendisi yeniden okur (PluginSystem).

    return {"masaustu", "masaustu.lua için küçült isteği ve pencere sürükleme köprüsü", "Kadir Avcı", "1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() {
    g_buyukTutusIslemi.reset();
    g_buyukTutus = {};
    if (g_oneGetirZamanlayici) {
        g_oneGetirZamanlayici->cancel();
        g_pEventLoopManager->removeTimer(g_oneGetirZamanlayici);
        g_oneGetirZamanlayici.reset();
    }
    if (g_olayAdimZamanlayici) {
        g_olayAdimZamanlayici->cancel();
        g_pEventLoopManager->removeTimer(g_olayAdimZamanlayici);
        g_olayAdimZamanlayici.reset();
    }
    if (g_yerlesimZamanlayici) {
        g_yerlesimZamanlayici->cancel();
        g_pEventLoopManager->removeTimer(g_yerlesimZamanlayici);
        g_yerlesimZamanlayici.reset();
    }
    g_adimPlanli        = false;
    g_sonBoyutlaniyordu = false;
    Kucultme::cikis();
    Susleme::cikis();
    MasaustuYerlesim::cikis();
    if (!g_surukleme.adres.empty())
        suruklemeyiBitir(false);
    g_dinleyiciler.clear();
    g_istekIzleyicileri.clear();
}
