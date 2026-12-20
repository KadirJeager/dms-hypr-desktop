#include <algorithm>
#include <cstdint>
#include <cstdlib>
#include <functional>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>

#include <wayland-server.h>
#include <xcb/xcb.h>

#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/debug/log/Logger.hpp>
#include <hyprland/src/desktop/state/WindowState.hpp>
#include <hyprland/src/desktop/view/WLSurface.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/protocols/WaylandProtocol.hpp>
#include <hyprland/src/protocols/XDGShell.hpp>
#include <cinttypes>
#include <hyprutils/os/FileDescriptor.hpp>
#include <xcb/composite.h>
#include <xcb/res.h>
#include <xcb/xcb_errors.h>
#include <xcb/xfixes.h>
#include <hyprland/src/xwayland/Dnd.hpp>
#include <hyprland/src/xwayland/Server.hpp>
#include <hyprland/src/xwayland/XDataSource.hpp>
#include <hyprland/src/xwayland/XSurface.hpp>

#include "susleme.hpp"

// Yalnız Hyprland'in iç süsleme tablolarına, XWM bağlantısına ve sarmalanan özgün geri çağrılara erişim için.
// Tüm standart ve temel Hyprland başlıkları yukarıda normal olarak dahil edilmiştir.
#define private public
#include <hyprland/protocols/xdg-decoration-unstable-v1.hpp>
#include <hyprland/protocols/kde-server-decoration.hpp>
#include <hyprland/src/protocols/XDGDecoration.hpp>
#include <hyprland/src/protocols/ServerDecorationKDE.hpp>
#include <hyprland/src/xwayland/XWM.hpp>
#include <hyprland/src/xwayland/XWayland.hpp>
#undef private

namespace {
    constexpr uint32_t MWM_HINTS_DECORATIONS = 1u << 1;
    constexpr uint32_t MWM_DECOR_ALL         = 1u << 0;
    constexpr uint32_t MWM_DECOR_TITLE       = 1u << 3;

    constexpr uint32_t NET_WM_MOVERESIZE_SIZE_TOPLEFT     = 0;
    constexpr uint32_t NET_WM_MOVERESIZE_SIZE_TOP         = 1;
    constexpr uint32_t NET_WM_MOVERESIZE_SIZE_TOPRIGHT    = 2;
    constexpr uint32_t NET_WM_MOVERESIZE_SIZE_RIGHT       = 3;
    constexpr uint32_t NET_WM_MOVERESIZE_SIZE_BOTTOMRIGHT = 4;
    constexpr uint32_t NET_WM_MOVERESIZE_SIZE_BOTTOM      = 5;
    constexpr uint32_t NET_WM_MOVERESIZE_SIZE_BOTTOMLEFT  = 6;
    constexpr uint32_t NET_WM_MOVERESIZE_SIZE_LEFT        = 7;
    constexpr uint32_t NET_WM_MOVERESIZE_MOVE             = 8;
    constexpr uint32_t NET_WM_MOVERESIZE_CANCEL           = 11;

    using FXdgGetDeco       = void (*)(CXDGDecorationProtocol*, CZxdgDecorationManagerV1*, uint32_t, wl_resource*);
    using FKdeCreateDeco    = void (*)(CServerDecorationKDEProtocol*, COrgKdeKwinServerDecorationManager*, uint32_t, wl_resource*);
    using FXwmReadProp      = void (*)(CXWM*, SP<CXWaylandSurface>, uint32_t, xcb_get_property_reply_t*);
    using FXwmClientMessage = void (*)(CXWM*, xcb_client_message_event_t*);

    struct SEskiXdgGeriCagri {
        std::function<void(CZxdgToplevelDecorationV1*, zxdgToplevelDecorationV1Mode)> setMode;
        std::function<void(CZxdgToplevelDecorationV1*)>                               unsetMode;
    };

    struct SEskiKdeGeriCagri {
        std::function<void(COrgKdeKwinServerDecoration*, uint32_t)> requestMode;
    };

    HANDLE                                      g_handle = nullptr;
    bool                                        g_etkin  = false;
    std::function<void(const PHLWINDOW&, bool)> g_bildirim;
    std::vector<CFunctionHook*>                 g_kancalar;

    CFunctionHook* g_hkXdgGetDeco       = nullptr;
    CFunctionHook* g_hkKdeCreateDeco    = nullptr;
    CFunctionHook* g_hkXwmReadProp      = nullptr;
    CFunctionHook* g_hkXwmClientMessage = nullptr;

    std::unordered_map<CXDGDecoration*, SEskiXdgGeriCagri>       g_eskiXdg;
    std::unordered_map<CServerDecorationKDE*, SEskiKdeGeriCagri> g_eskiKde;

    PHLWINDOW xdgPenceresiBul(wl_resource* toplevelRes) {
        if (!toplevelRes)
            return nullptr;
        const auto TL = CXDGToplevelResource::fromResource(toplevelRes);
        if (!TL)
            return nullptr;
        if (const auto W = TL->m_window.lock())
            return W;
        const auto SURF = TL->m_owner.lock() ? TL->m_owner.lock()->m_surface.lock() : nullptr;
        if (!SURF)
            return nullptr;
        for (const auto& w : Desktop::windowState()->windows()) {
            if (w && w->wlSurface() && w->wlSurface()->resource() == SURF)
                return w;
        }
        return nullptr;
    }

    PHLWINDOW yuzeyPenceresiBul(const SP<CWLSurfaceResource>& surf) {
        if (!surf)
            return nullptr;
        for (const auto& w : Desktop::windowState()->windows()) {
            if (w && w->wlSurface() && w->wlSurface()->resource() == surf)
                return w;
        }
        return nullptr;
    }

    PHLWINDOW x11PenceresiBul(uint32_t xid) {
        if (!xid)
            return nullptr;
        for (const auto& w : Desktop::windowState()->windows()) {
            if (w && w->backend().isX11() && sc<uint32_t>(w->backend().clientID().id) == xid)
                return w;
        }
        return nullptr;
    }

    void xdgBildirimPlanla(wl_resource* toplevelRes) {
        if (!g_etkin || !toplevelRes)
            return;
        g_pEventLoopManager->doLater([toplevelRes] {
            if (!g_etkin || !PROTO::xdgDecoration || !PROTO::xdgDecoration->m_decorations.contains(toplevelRes))
                return;
            const auto W = xdgPenceresiBul(toplevelRes);
            if (W && g_bildirim)
                g_bildirim(W, Susleme::durum(W).istemciSuslu);
        });
    }

    void kdeBildirimPlanla(const WP<CWLSurfaceResource>& weakSurf) {
        if (!g_etkin)
            return;
        g_pEventLoopManager->doLater([weakSurf] {
            if (!g_etkin)
                return;
            const auto SURF = weakSurf.lock();
            if (!SURF)
                return;
            const auto W = yuzeyPenceresiBul(SURF);
            if (W && g_bildirim)
                g_bildirim(W, Susleme::durum(W).istemciSuslu);
        });
    }

    void x11BildirimPlanla(uint32_t xid) {
        if (!g_etkin || !xid)
            return;
        g_pEventLoopManager->doLater([xid] {
            if (!g_etkin)
                return;
            const auto W = x11PenceresiBul(xid);
            if (W && g_bildirim)
                g_bildirim(W, Susleme::durum(W).istemciSuslu);
        });
    }

    bool x11MotifBasliksizMi(const PHLWINDOW& w) {
        if (!g_pXWayland || !g_pXWayland->m_wm)
            return false;
        auto* const CONN = g_pXWayland->m_wm->getConnection();
        const auto  XID  = sc<xcb_window_t>(w->backend().clientID().id);
        const auto  ATOM = HYPRATOMS.contains("_MOTIF_WM_HINTS") ? HYPRATOMS["_MOTIF_WM_HINTS"] : 0;
        if (!CONN || !XID || !ATOM)
            return false;

        const auto COOKIE = xcb_get_property(CONN, 0, XID, ATOM, XCB_ATOM_ANY, 0, 5);
        auto*      reply  = xcb_get_property_reply(CONN, COOKIE, nullptr);
        if (!reply)
            return false;

        bool basliksiz = false;
        if (xcb_get_property_value_length(reply) >= sc<int>(3 * sizeof(uint32_t))) {
            const auto* hints       = rc<const uint32_t*>(xcb_get_property_value(reply));
            const auto  flags       = hints[0];
            const auto  decorations = hints[2];
            if ((flags & MWM_HINTS_DECORATIONS) && !(decorations & (MWM_DECOR_ALL | MWM_DECOR_TITLE)))
                basliksiz = true;
        }
        std::free(reply);
        return basliksiz;
    }

    CFunctionHook* kancaKur(HANDLE handle, const std::string& ad, const std::string& tamAltDize, void* hedef) {
        const auto ADAYLAR = HyprlandAPI::findFunctionsByName(handle, ad);
        for (const auto& m : ADAYLAR) {
            if (!m.demangled.contains(tamAltDize) || !m.address)
                continue;
            auto* hk = HyprlandAPI::createFunctionHook(handle, m.address, hedef);
            if (!hk) {
                LOG(Log::WARN, "[masaustu] kanca oluşturulamadı: {}", m.demangled);
                continue;
            }
            if (!hk->hook()) {
                LOG(Log::WARN, "[masaustu] kanca takılamadı: {}", m.demangled);
                HyprlandAPI::removeFunctionHook(handle, hk);
                return nullptr;
            }
            g_kancalar.push_back(hk);
            LOG(Log::DEBUG, "[masaustu] kanca aktif: {}", m.demangled);
            return hk;
        }
        LOG(Log::WARN, "[masaustu] sembol bulunamadı: {} ({})", ad, tamAltDize);
        return nullptr;
    }

    // GCC 0.57 derlemesinde xdgModeOnRequestCSD ve kdeModeOnRequestCSD fonksiyonlarını yapıcı
    // içine satır içi (inline) gömdüğü için doğrudan yapıcıları kancalayıp kaynak geri çağrılarını
    // sarıyoruz; cikis() içinde özgün Hyprland std::function nesneleri geri yüklenir.
    void xdgKaynaginiSar(CXDGDecoration* self) {
        if (!self || !self->m_resource || g_eskiXdg.contains(self))
            return;

        SEskiXdgGeriCagri eski;
        eski.setMode   = self->m_resource->requests.setMode;
        eski.unsetMode = self->m_resource->requests.unsetMode;
        g_eskiXdg.emplace(self, std::move(eski));

        auto* tlRes = self->toplevelResource();
        self->m_resource->setSetMode([self, tlRes](CZxdgToplevelDecorationV1*, zxdgToplevelDecorationV1Mode mode) {
            if (!g_etkin || !PROTO::xdgDecoration || !PROTO::xdgDecoration->m_decorations.contains(tlRes))
                return;
            self->mostRecentlyRequested = mode;
            const auto SENT             = (mode == ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE) ? ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE : ZXDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE;
            if (self->mostRecentlySent != SENT) {
                self->m_resource->sendConfigure(SENT);
                self->mostRecentlySent = SENT;
            }
            xdgBildirimPlanla(tlRes);
        });

        self->m_resource->setUnsetMode([self, tlRes](CZxdgToplevelDecorationV1*) {
            if (!g_etkin || !PROTO::xdgDecoration || !PROTO::xdgDecoration->m_decorations.contains(tlRes))
                return;
            self->mostRecentlyRequested = 0;
            constexpr auto SENT         = ZXDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE;
            if (self->mostRecentlySent != SENT) {
                self->m_resource->sendConfigure(SENT);
                self->mostRecentlySent = SENT;
            }
            xdgBildirimPlanla(tlRes);
        });
    }

    void kdeKaynaginiSar(CServerDecorationKDE* self) {
        if (!self || !self->m_resource || g_eskiKde.contains(self))
            return;

        SEskiKdeGeriCagri eski;
        eski.requestMode = self->m_resource->requests.requestMode;
        g_eskiKde.emplace(self, std::move(eski));

        const WP<CWLSurfaceResource> WEAK_SURF = self->m_surf;
        self->m_resource->setRequestMode([self, WEAK_SURF](COrgKdeKwinServerDecoration*, uint32_t mode) {
            if (!g_etkin || !PROTO::serverDecorationKDE)
                return;
            const bool CANLI = std::ranges::any_of(PROTO::serverDecorationKDE->m_decos, [self](const auto& d) { return d.get() == self; });
            if (!CANLI)
                return;
            self->m_mostRecentlyRequested = mode;
            const uint32_t SENT           = (mode == ORG_KDE_KWIN_SERVER_DECORATION_MODE_CLIENT || mode == ORG_KDE_KWIN_SERVER_DECORATION_MODE_NONE) ?
                mode :
                sc<uint32_t>(ORG_KDE_KWIN_SERVER_DECORATION_MODE_SERVER);
            if (self->m_mostRecentlySent != SENT) {
                self->m_resource->sendMode(SENT);
                self->m_mostRecentlySent = SENT;
            }
            kdeBildirimPlanla(WEAK_SURF);
        });
    }

    void hkXdgGetDeco(CXDGDecorationProtocol* self, CZxdgDecorationManagerV1* mgr, uint32_t id, wl_resource* toplevel) {
        rc<FXdgGetDeco>(g_hkXdgGetDeco->m_original)(self, mgr, id, toplevel);
        if (!g_etkin || !self || !toplevel)
            return;
        if (auto it = self->m_decorations.find(toplevel); it != self->m_decorations.end() && it->second) {
            g_eskiXdg.erase(it->second.get()); // Bellek adresi yeniden kullanımına karşı
            xdgKaynaginiSar(it->second.get());
        }
    }

    void hkKdeCreateDeco(CServerDecorationKDEProtocol* self, COrgKdeKwinServerDecorationManager* mgr, uint32_t id, wl_resource* surf) {
        const size_t ONCEKI = self ? self->m_decos.size() : 0;
        rc<FKdeCreateDeco>(g_hkKdeCreateDeco->m_original)(self, mgr, id, surf);
        if (!g_etkin || !self || self->m_decos.size() <= ONCEKI)
            return;
        if (auto* deco = self->m_decos.back().get()) {
            g_eskiKde.erase(deco); // Bellek adresi yeniden kullanımına karşı
            kdeKaynaginiSar(deco);
        }
    }

    void hkXwmReadProp(CXWM* self, SP<CXWaylandSurface> xsurf, uint32_t atom, xcb_get_property_reply_t* reply) {
        const uint32_t XID = xsurf ? xsurf->m_xID : 0;
        // GCC LTO derlemesinde CXWM::readWindowData, readProp çağrısı boyunca geçici SP kontrol
        // bloğunu önbelleğe alıp dönüşte koşulsuz azaltır; xsurf taşınırsa (std::move) çift
        // azaltma ile CXWaylandSurface döngü ortasında yok edilir ve Hyprland çöker.
        rc<FXwmReadProp>(g_hkXwmReadProp->m_original)(self, xsurf, atom, reply);
        if (g_etkin && XID && HYPRATOMS.contains("_MOTIF_WM_HINTS") && atom == HYPRATOMS["_MOTIF_WM_HINTS"])
            x11BildirimPlanla(XID);
    }

    void hkXwmClientMessage(CXWM* self, xcb_client_message_event_t* e) {
        if (g_etkin && e && e->format == 32 && HYPRATOMS.contains("_NET_WM_MOVERESIZE") && e->type == HYPRATOMS["_NET_WM_MOVERESIZE"]) {
            if (const auto W = x11PenceresiBul(e->window); W && W->mapped()) {
                const uint32_t YON = e->data.data32[2];
                if (YON == NET_WM_MOVERESIZE_CANCEL) {
                    if (g_layoutManager && g_layoutManager->dragController()->target() &&
                        g_layoutManager->dragController()->target()->window() == W)
                        g_layoutManager->endDragTarget();
                    return;
                }
                if (!g_pInputManager || !g_pInputManager->hasHeldButtons())
                    return;
                if (YON == NET_WM_MOVERESIZE_MOVE) {
                    W->backend().m_events.moveRequest.emit();
                    return;
                }
                using enum Desktop::View::eBackendResizeEdge;
                std::optional<Desktop::View::eBackendResizeEdge> kenar;
                switch (YON) {
                    case NET_WM_MOVERESIZE_SIZE_TOPLEFT: kenar = BACKEND_RESIZE_EDGE_TOP_LEFT; break;
                    case NET_WM_MOVERESIZE_SIZE_TOP: kenar = BACKEND_RESIZE_EDGE_TOP; break;
                    case NET_WM_MOVERESIZE_SIZE_TOPRIGHT: kenar = BACKEND_RESIZE_EDGE_TOP_RIGHT; break;
                    case NET_WM_MOVERESIZE_SIZE_RIGHT: kenar = BACKEND_RESIZE_EDGE_RIGHT; break;
                    case NET_WM_MOVERESIZE_SIZE_BOTTOMRIGHT: kenar = BACKEND_RESIZE_EDGE_BOTTOM_RIGHT; break;
                    case NET_WM_MOVERESIZE_SIZE_BOTTOM: kenar = BACKEND_RESIZE_EDGE_BOTTOM; break;
                    case NET_WM_MOVERESIZE_SIZE_BOTTOMLEFT: kenar = BACKEND_RESIZE_EDGE_BOTTOM_LEFT; break;
                    case NET_WM_MOVERESIZE_SIZE_LEFT: kenar = BACKEND_RESIZE_EDGE_LEFT; break;
                    default: break;
                }
                if (kenar) {
                    W->backend().m_events.resizeRequest.emit(*kenar);
                    return;
                }
            }
        }
        rc<FXwmClientMessage>(g_hkXwmClientMessage->m_original)(self, e);
    }
}

namespace Susleme {
    SDurum durum(const PHLWINDOW& w) {
        if (!w)
            return {false, "yok"};

        if (w->backend().isX11()) {
            if (w->backend().traits().suggestsNoBorder)
                return {true, "x11:suggestsNoBorder"};
            if (x11MotifBasliksizMi(w))
                return {true, "x11:motif-no-title"};
            return {false, "x11:ssd"};
        }

        const auto SURF = w->wlSurface() ? w->wlSurface()->resource() : nullptr;

        if (PROTO::xdgDecoration) {
            for (const auto& [res, deco] : PROTO::xdgDecoration->m_decorations) {
                if (!deco)
                    continue;
                const auto TL = CXDGToplevelResource::fromResource(res);
                if (!TL)
                    continue;
                const bool ESLESTI = TL->m_window.lock() == w || (SURF && TL->m_owner.lock() && TL->m_owner.lock()->m_surface.lock() == SURF);
                if (!ESLESTI)
                    continue;
                if (deco->mostRecentlyRequested == ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE || deco->mostRecentlySent == ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE)
                    return {true, "xdg:csd"};
                return {false, "xdg:ssd"};
            }
        }

        if (PROTO::serverDecorationKDE && SURF) {
            for (const auto& d : PROTO::serverDecorationKDE->m_decos) {
                if (!d || d->m_surf != SURF)
                    continue;
                if (d->m_mostRecentlyRequested == ORG_KDE_KWIN_SERVER_DECORATION_MODE_CLIENT ||
                    d->m_mostRecentlyRequested == ORG_KDE_KWIN_SERVER_DECORATION_MODE_NONE ||
                    d->m_mostRecentlySent == ORG_KDE_KWIN_SERVER_DECORATION_MODE_CLIENT)
                    return {true, "kde:csd"};
                return {false, "kde:ssd"};
            }
        }

        return {true, "wayland:no-deco-proto"};
    }

    void baslat(HANDLE handle, std::function<void(const PHLWINDOW&, bool)> bildirim) {
        g_handle   = handle;
        g_bildirim = std::move(bildirim);
        g_etkin    = true;

        g_hkXdgGetDeco    = kancaKur(handle, "onGetDecoration", "CXDGDecorationProtocol::onGetDecoration(", rc<void*>(hkXdgGetDeco));
        g_hkKdeCreateDeco = kancaKur(handle, "createDecoration", "CServerDecorationKDEProtocol::createDecoration(", rc<void*>(hkKdeCreateDeco));
        g_hkXwmReadProp      = kancaKur(handle, "readProp", "CXWM::readProp(", rc<void*>(hkXwmReadProp));
        g_hkXwmClientMessage = kancaKur(handle, "handleClientMessage", "CXWM::handleClientMessage(", rc<void*>(hkXwmClientMessage));

        // Eklenti yüklendiğinde halihazırda açık pencereleri de sar, CSD isteyenleri onayla ve bildir.
        if (PROTO::xdgDecoration) {
            for (const auto& [res, deco] : PROTO::xdgDecoration->m_decorations) {
                if (!deco)
                    continue;
                if (g_hkXdgGetDeco)
                    xdgKaynaginiSar(deco.get());
                if (deco->mostRecentlyRequested == ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE &&
                    deco->mostRecentlySent != ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE && deco->m_resource) {
                    deco->m_resource->sendConfigure(ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE);
                    deco->mostRecentlySent = ZXDG_TOPLEVEL_DECORATION_V1_MODE_CLIENT_SIDE;
                }
                xdgBildirimPlanla(res);
            }
        }
        if (PROTO::serverDecorationKDE) {
            for (const auto& d : PROTO::serverDecorationKDE->m_decos) {
                if (!d)
                    continue;
                if (g_hkKdeCreateDeco)
                    kdeKaynaginiSar(d.get());
                if ((d->m_mostRecentlyRequested == ORG_KDE_KWIN_SERVER_DECORATION_MODE_CLIENT ||
                     d->m_mostRecentlyRequested == ORG_KDE_KWIN_SERVER_DECORATION_MODE_NONE) &&
                    d->m_mostRecentlySent != d->m_mostRecentlyRequested && d->m_resource) {
                    d->m_resource->sendMode(d->m_mostRecentlyRequested);
                    d->m_mostRecentlySent = d->m_mostRecentlyRequested;
                }
                if (d->m_surf)
                    kdeBildirimPlanla(d->m_surf);
            }
        }
    }

    void cikis() {
        g_etkin = false;

        // Sarılan kaynak geri çağrılarını özgün Hyprland işlevlerine geri ver.
        if (PROTO::xdgDecoration) {
            for (const auto& [res, deco] : PROTO::xdgDecoration->m_decorations) {
                if (!deco || !deco->m_resource)
                    continue;
                auto it = g_eskiXdg.find(deco.get());
                if (it != g_eskiXdg.end()) {
                    deco->m_resource->requests.setMode   = std::move(it->second.setMode);
                    deco->m_resource->requests.unsetMode = std::move(it->second.unsetMode);
                }
            }
        }
        g_eskiXdg.clear();

        if (PROTO::serverDecorationKDE) {
            for (const auto& d : PROTO::serverDecorationKDE->m_decos) {
                if (!d || !d->m_resource)
                    continue;
                auto it = g_eskiKde.find(d.get());
                if (it != g_eskiKde.end())
                    d->m_resource->requests.requestMode = std::move(it->second.requestMode);
            }
        }
        g_eskiKde.clear();

        for (auto* hk : g_kancalar)
            HyprlandAPI::removeFunctionHook(g_handle, hk);
        g_kancalar.clear();

        g_hkXdgGetDeco    = nullptr;
        g_hkKdeCreateDeco = nullptr;
        g_hkXwmReadProp      = nullptr;
        g_hkXwmClientMessage = nullptr;
        g_bildirim      = nullptr;
        g_handle        = nullptr;
    }
}
