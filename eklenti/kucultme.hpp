#pragma once

#include <algorithm>
#include <array>
#include <hyprland/src/config/shared/animation/AnimationTree.hpp>
#include <hyprland/src/desktop/state/LayerState.hpp>
#include <hyprland/src/desktop/view/LayerSurface.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopTimer.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <hyprland/src/layout/target/Target.hpp>
#include <hyprland/src/managers/fullscreen/FullscreenController.hpp>
#include <hyprland/src/animation/AnimationManager.hpp>
#include <hyprland/src/render/OpenGL.hpp>
#include <hyprland/src/render/gl/GLFramebuffer.hpp>
#include <hyprland/src/render/Renderer.hpp>
#include <hyprland/src/desktop/view/window/WindowEffectsController.hpp>
#include <hyprland/src/desktop/view/window/WindowPresentation.hpp>
#include <hyprland/src/render/Context.hpp>
#include <hyprland/src/render/transformer/Transformer.hpp>
#include <hyprland/src/render/transformer/TransformerList.hpp>
#include <hyprland/src/render/pass/ClearPassElement.hpp>
#include <hyprland/src/output/MonitorResources.hpp>
#include <utility>
#include <map>
#include <cmath>

// Görüntü dönüşümü layout ve istemci geometrisinden bağımsızdır. Gerçek uygulamalar
// her buffer commit'inde minimum boyutlarını denetler; m_realSize ile küçültmek
// layout'u dock yanında minimum boyuta sıkıştırıyordu (Chrome/Electron).
namespace Kucultme {
using Desktop::View::IGeometric;
struct Goruntu {
  PHLANIMVAR<Vector2D> konum, boyut;
  CBox kutu() const { return {konum->value(), boyut->value()}; }
  bool suruyor() const { return konum->isBeingAnimated() || boyut->isBeingAnimated(); }
};
// Küçültme seviyeleri eklentinin kendi tamponlarında glBlitFramebuffer ile üretilir: girdi
// dokusunun süzme durumuna dokunulmaz ve tam ekran bir kopya çizimi gerekmez.
static constexpr size_t SEVIYE = 8;
struct AraTampon {
  PHLMONITORREF ekran;
  std::array<SP<Render::IFramebuffer>, SEVIYE> fb;
  std::array<SP<Render::IFramebuffer>, 2> cikis;
  size_t siradakiCikis = 0;
};
static std::vector<AraTampon> araTamponlar;

static AraTampon &ekranTamponlari(const PHLMONITOR &mon) {
  auto it = std::ranges::find_if(araTamponlar, [&](const auto &a) { return a.ekran == mon; });
  if (it == araTamponlar.end()) it = araTamponlar.insert(araTamponlar.end(), AraTampon{mon, {}, {}, 0});
  return *it;
}

// Dönüşüm çıktısı Hyprland'in iş tamponu havuzundan alınmaz. Canlı oturumda (2026-10-27)
// havuzdan alınan çıktı tamponu, küçülen pencerenin arkasındaki pencerenin o karede çizilmesi
// gereken görüntüsünün yerine geçiyordu: arkadaki Electron penceresi animasyon boyunca
// içeriksiz (yalnız bulanık arka plan) ya da başlatılmamış bellek gibi parazitli görünüyordu.
// Hyprland bir karede dönüştürücüyü pencere ve bulanıklık maskesi için iki kez çağırır; iki
// çıktı aynı anda yaşar, bu yüzden iki tampon sırayla kullanılır.
static SP<Render::IFramebuffer> cikisTamponu(const PHLMONITOR &mon, const SP<Render::IFramebuffer> &ornek) {
  auto &t = ekranTamponlari(mon);
  auto &fb = t.cikis[t.siradakiCikis];
  t.siradakiCikis = (t.siradakiCikis + 1) % t.cikis.size();
  if (!fb) fb = g_pHyprRenderer->createFB("masaustu küçültme çıktısı");
  if (!fb->alloc(ornek->m_size.x, ornek->m_size.y, ornek->m_drmFormat)) { fb.reset(); return nullptr; }
  fb->setImageDescription(ornek->imageDescription());
  return fb;
}

static GLuint fbKimligi(const SP<Render::IFramebuffer> &fb) {
  const auto gl = dynamicPointerCast<Render::GL::CGLFramebuffer>(fb);
  return gl ? gl->getFBID() : 0;
}

// seviye i (1..SEVIYE): ekranın 1/2^i boyunda tamamı.
static SP<Render::IFramebuffer> araTampon(const PHLMONITOR &mon, const SP<Render::IFramebuffer> &ornek, size_t seviye) {
  auto &fb = ekranTamponlari(mon).fb[seviye - 1];
  const int gen = std::max(1, (int)std::ceil(ornek->m_size.x / std::pow(2.0, seviye)));
  const int yuk = std::max(1, (int)std::ceil(ornek->m_size.y / std::pow(2.0, seviye)));
  if (!fb) fb = g_pHyprRenderer->createFB("masaustu küçültme");
  if (!fb->alloc(gen, yuk, ornek->m_drmFormat)) { fb.reset(); return nullptr; }
  fb->setImageDescription(ornek->imageDescription());
  return fb;
}

static void araTamponlariBirak() {
  if (araTamponlar.empty()) return;
  Render::GL::g_pHyprOpenGL->makeEGLCurrent();
  araTamponlar.clear();
}

// Her seviye bir öncekinin tam yarısı: doğrusal süzmeli yarıya indirme her hedef pikselde
// dört kaynak pikselin ortalamasıdır (mipmap seviyesiyle aynı).
static std::vector<SP<Render::IFramebuffer>> seviyeleriUret(const PHLMONITOR &mon, const SP<Render::IFramebuffer> &in, size_t kac) {
  std::vector<SP<Render::IFramebuffer>> seviyeler{in};
  GLint okuma = 0, cizim = 0;
  glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &okuma);
  glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &cizim);
  const bool makas = glIsEnabled(GL_SCISSOR_TEST);
  if (makas) glDisable(GL_SCISSOR_TEST);
  for (size_t i = 1; i <= kac; ++i) {
    const auto &kaynak = seviyeler.back();
    const auto hedef = araTampon(mon, in, i);
    const GLuint kaynakFb = fbKimligi(kaynak), hedefFb = hedef ? fbKimligi(hedef) : 0;
    if (!kaynakFb || !hedefFb) break;
    glBindFramebuffer(GL_READ_FRAMEBUFFER, kaynakFb);
    glReadBuffer(GL_COLOR_ATTACHMENT0);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, hedefFb);
    glBlitFramebuffer(0, 0, kaynak->m_size.x, kaynak->m_size.y, 0, 0, hedef->m_size.x, hedef->m_size.y, GL_COLOR_BUFFER_BIT, GL_LINEAR);
    seviyeler.push_back(hedef);
  }
  if (makas) glEnable(GL_SCISSOR_TEST);
  glBindFramebuffer(GL_READ_FRAMEBUFFER, okuma);
  glBindFramebuffer(GL_DRAW_FRAMEBUFFER, cizim);
  return seviyeler;
}

class Donusum final : public Render::IWindowTransformer {
  PHLWINDOWREF pencere;
  SP<Goruntu> goruntu;
  bool etkin = true;
public:
  Donusum(const PHLWINDOW &w, SP<Goruntu> g) : pencere(w), goruntu(std::move(g)) {}
  void kapat() { etkin = false; }
  bool active() const override { return etkin; }
  int priority() const override { return 1000; }
  // currentBox is the window box already shifted into the monitor's render space.
  CBox transformedExtents(const CBox &currentBox) const override {
    const auto w = pencere.lock();
    if (!w || !goruntu) return currentBox;
    return goruntu->kutu().translate(currentBox.pos() - w->getFullWindowBoundingBox().pos());
  }
  Render::SWindowTransformBuffer transform(Render::CRenderContext &ctx, const Render::SWindowTransformBuffer &in, const Render::SWindowTransformContext &context) override {
    const auto w = pencere.lock();
    const auto mon = context.monitor.lock();
    if (!w || !mon || !goruntu || !in.framebuffer || !in.framebuffer->getTexture() || !in.success)
      return {.success = false};
    const CBox expected = Render::pixelBoxForLogical(context.outputBox.copy().expand(1.0 / mon->m_scale), mon->m_scale);
    if (expected.w < 1 || expected.h < 1) return {.success = false};
    const Vector2D oran = {std::max(0.001, expected.w / std::max(1.0, in.box.w)), std::max(0.001, expected.h / std::max(1.0, in.box.h))};
    // Pencere görüntüsü dock boyuna (%5'e kadar) küçülür. Tek seviyeli doğrusal süzme bu
    // oranda kaynak piksellerin çoğunu atlar ve görüntü karıncalanır. Üç doğrusal süzmenin
    // eşdeğeri: oranı 0.5..1 aralığında kalan seviye ile bir küçüğü, aradaki uzaklığa göre
    // karıştırılarak çizilir.
    const double d = std::clamp(std::log2(1.0 / std::min(oran.x, oran.y)), 0.0, (double)SEVIYE - 1);
    const auto alt = (size_t)std::floor(d);
    const double karisim = d - alt;
    std::vector<SP<Render::IFramebuffer>> seviyeler{in.framebuffer};
    if (d > 0.001 && in.framebuffer->getTexture()->m_type == Render::TEXTURE_RGBA)
      seviyeler = seviyeleriUret(mon, in.framebuffer, alt + 1);
    const auto out = cikisTamponu(mon, in.framebuffer);
    if (!out || !out->alloc(expected.w, expected.h, in.framebuffer->m_drmFormat)) return {.success = false};
    out->setImageDescription(in.framebuffer->imageDescription());
    auto state = ctx.saveDrawState();
    ctx.m_data.fbSize = expected.size();
    g_pHyprRenderer->setProjectionType(ctx, ctx.m_data.fbSize);
    auto guard = g_pHyprRenderer->bindTempFB(ctx, out);
    const CRegion hasar{CBox{{}, expected.size()}};
    g_pHyprRenderer->draw(ctx, CClearPassElement::SClearData{CHyprColor(0, 0, 0, 0)}, hasar);
    auto ciz = [&](const SP<Render::IFramebuffer> &fb, float a) {
      CTexPassElement::SRenderData veri;
      veri.tex = fb->getTexture();
      veri.box = {{}, expected.size()};
      veri.a = a;
      g_pHyprRenderer->draw(ctx, veri, hasar);
    };
    if (seviyeler.size() > alt + 1) {
      ciz(seviyeler[alt + 1], 1.F);
      ciz(seviyeler[alt], 1.F - karisim);
    } else
      ciz(seviyeler.back(), 1.F);
    return {.framebuffer = out, .box = expected, .success = true};
  }
};
struct Islem {
  PHLWINDOWREF pencere;
  PHLWORKSPACEREF alan;
  CBox asil;
  SP<Goruntu> goruntu;
  Donusum *donusum;
  bool gizle;
};

// 0.56 ABI'de çekirdeğin 0..2 bitleri ayrıdır; yalnız bu eklentinin bitini kaldırırız.
static constexpr auto GIRDI_KUCUK = static_cast<Desktop::View::eFocusBlockReason>(1 << 7);
static std::vector<Islem> islemler;
static SP<CEventLoopTimer> zamanlayici;

static PHLWINDOW bul(const std::string &adres) {
  for (const auto &w : Desktop::windowState()->windows())
    if (adresi(w) == adres && w->mapped())
      return w;
  return nullptr;
}

struct DockHedefi {
  std::string ekran;
  std::string ad;
  std::string kenar;
  CBox yerel;
};
static std::map<std::string, DockHedefi> dockHedefleri;

static CBox dockKutusu(const PHLWINDOW &w, lua_State *L) {
  const auto asil = w->layoutBox();
  CBox sonuc{asil.middle() - asil.size() * 0.05, asil.size() * 0.1};
  const auto mon = w->m_monitor.lock();
  if (!mon)
    return sonuc;
  if (lua_istable(L, 2)) {
    auto sayi = [&](const char *ad) {
      lua_getfield(L, 2, ad);
      const auto deger = lua_tonumber(L, -1);
      lua_pop(L, 1);
      return deger;
    };
    auto metin = [&](const char *ad) {
      lua_getfield(L, 2, ad);
      const auto d = lua_tostring(L, -1);
      const std::string deger = d ? d : "";
      lua_pop(L, 1);
      return deger;
    };
    DockHedefi hedef{metin("screen"), metin("namespace"), metin("edge"), {sayi("x"), sayi("y"), sayi("width"), sayi("height")}};
    const auto &b = hedef.yerel;
    if ((hedef.ad == "dms:dock" || hedef.ad == "dms:bar") &&
        std::isfinite(b.x) && std::isfinite(b.y) && std::isfinite(b.w) && std::isfinite(b.h) && b.w > 0 && b.h > 0)
      dockHedefleri.insert_or_assign(adresi(w), hedef);
  }
  auto kutu = [&](const CBox &b) {
    const double cap = std::max(8.0, std::min(b.w, b.h) * 0.6);
    const auto sz = asil.size() * (cap / std::max(asil.w, asil.h));
    return CBox{b.middle() - sz / 2.0, sz};
  };
  const auto kayit = dockHedefleri.find(adresi(w));
  if (kayit != dockHedefleri.end() && kayit->second.ekran == mon->m_name) {
    for (const auto &l : Desktop::layerState()->layers()) {
      if (!l->mapped() || l->m_monitor != mon || l->m_namespace != kayit->second.ad)
        continue;
      const auto &kenar = kayit->second.kenar;
      const auto merkez = l->m_geometry.middle() - mon->m_position;
      if ((!kenar.empty() && (kenar == "top" || kenar == "bottom") && l->m_geometry.w <= l->m_geometry.h) ||
          (!kenar.empty() && (kenar == "left" || kenar == "right") && l->m_geometry.h <= l->m_geometry.w) ||
          (kenar == "top" && merkez.y > mon->m_size.y / 2) ||
          (kenar == "bottom" && merkez.y < mon->m_size.y / 2) ||
          (kenar == "left" && merkez.x > mon->m_size.x / 2) ||
          (kenar == "right" && merkez.x < mon->m_size.x / 2))
        continue;
      auto b = kayit->second.yerel;
      if (b.middle().x < 0 || b.middle().y < 0 || b.middle().x > l->m_geometry.w || b.middle().y > l->m_geometry.h)
        continue;
      b.translate(l->m_geometry.pos());
      return kutu(b);
    }
  }
  // Düğmeden gelen istekte önce alttaki uygulama çubuğu, ardından ayrı dock.
  for (const auto &l : Desktop::layerState()->layers()) {
    if (l->mapped() && l->m_monitor == mon && l->m_namespace == "dms:bar" &&
        l->m_geometry.w > l->m_geometry.h && l->m_geometry.middle().y > mon->m_position.y + mon->m_size.y / 2)
      return kutu(l->m_geometry);
  }
  for (const auto &l : Desktop::layerState()->layers()) {
    if (l->mapped() && l->m_monitor == mon && l->m_namespace == "dms:dock")
      return kutu(l->m_geometry);
  }
  return sonuc;
}

static void donusumuBirak(const Islem &i) {
  if (const auto w = i.pencere.lock()) {
    w->setInputBlocked(GIRDI_KUCUK, false);
    if (i.donusum) i.donusum->kapat();
    w->effects().transformers()->removeInactive();
    if (w->m_monitor) g_pHyprRenderer->damageMonitor(w->m_monitor.lock());
  }
}

static void tamamla(const Islem &i, bool gizle) {
  donusumuBirak(i);
  const auto w = i.pencere.lock();
  if (!w || !w->mapped() || !i.gizle) return;
  if (!gizle || w->m_workspace != i.alan.lock()) {
    luaCagir(std::format("Masaustu._kucult_iptal(\"{}\")", adresi(w)));
    return;
  }
  luaCagir(std::format("Masaustu._kucult_bitir(\"{}\")", adresi(w)));
  if (w->m_workspace && w->m_workspace->type() == Workspace::eWorkspaceType::SPECIAL) {
    w->presentation().alpha(Desktop::View::WINDOW_ALPHA_MOVE_TO_WORKSPACE)->setValueAndWarp(1.F);
    w->presentation().resetMonitorMovedFrom();
    x11Kucult(w);
  }
}

static void temizle(bool gizle) {
  const auto bekleyen = std::exchange(islemler, {});
  if (zamanlayici) zamanlayici->updateTimeout(std::nullopt);
  for (const auto &i : bekleyen) tamamla(i, gizle);
  araTamponlariBirak();
}

static void kontrol() {
  std::vector<std::pair<Islem, bool>> biten;
  std::erase_if(islemler, [&](const auto &i) {
    const auto w = i.pencere.lock();
    if (!w || !w->mapped()) { donusumuBirak(i); return true; }
    const bool degisti = w->m_workspace != i.alan.lock() || w->layoutBox() != i.asil;
    const bool gorunmuyor = !w->m_workspace || !w->m_workspace->visible() ||
                            !w->m_monitor || !w->m_monitor->m_dpmsStatus;
    if (w->m_monitor) g_pHyprRenderer->damageMonitor(w->m_monitor.lock());
    if (degisti || gorunmuyor || !i.goruntu->suruyor()) {
      biten.emplace_back(i, !degisti); return true;
    }
    return false;
  });
  for (const auto &[i, gizle] : biten) tamamla(i, gizle);
  if (!islemler.empty()) zamanlayici->updateTimeout(std::chrono::milliseconds(16));
  else araTamponlariBirak();
}

static auto bulIslem(const PHLWINDOW &w) {
  return std::ranges::find_if(islemler, [&](const auto &i) { return i.pencere.lock() == w; });
}
static int suruyor(lua_State *L) {
  const auto w = bul(luaL_checkstring(L, 1));
  const auto it = bulIslem(w);
  lua_pushboolean(L, w && it != islemler.end() && it->gizle);
  return 1;
}

// Gerçek dönüşüm geometrisi: tanılama ve dock hedefi doğrulaması için.
static int goruntuKutusu(lua_State *L) {
  const auto w = bul(luaL_checkstring(L, 1));
  if (!w) return 0;
  const auto it = bulIslem(w);
  const auto simdi = it == islemler.end() ? w->getFullWindowBoundingBox() : it->goruntu->kutu();
  const auto hedef = it == islemler.end() ? simdi : CBox{it->goruntu->konum->goal(), it->goruntu->boyut->goal()};
  for (const auto &b : {simdi, hedef}) {
    lua_pushnumber(L, b.x); lua_pushnumber(L, b.y); lua_pushnumber(L, b.w); lua_pushnumber(L, b.h);
  }
  return 8;
}

static bool hareketEtkin(const PHLWINDOW &w) {
  static auto etkin = CConfigValue<Config::INTEGER>("animations:enabled");
  return *etkin && w->positionAnimation()->enabled() && w->sizeAnimation()->enabled();
}
static void animasyonKur(const PHLWINDOW &w, const CBox &bas, const CBox &son, bool gizle) {
  auto g = makeShared<Goruntu>();
  const auto config = Config::animationTree()->getAnimationPropertyConfig(gizle ? "windowsOut" : "windowsMove");
  Animation::mgr()->createAnimation(bas.pos(), g->konum, config, w, AVARDAMAGE_ENTIRE);
  Animation::mgr()->createAnimation(bas.size(), g->boyut, config, w, AVARDAMAGE_ENTIRE);
  auto ptr = w->effects().transformers()->emplace<Donusum>(w, g);
  *g->konum = son.pos(); *g->boyut = son.size();
  islemler.push_back({w, w->m_workspace, w->layoutBox(), g, ptr, gizle});
  if (!zamanlayici) {
    zamanlayici = makeShared<CEventLoopTimer>(std::nullopt, [](SP<CEventLoopTimer>, void *) { kontrol(); }, nullptr);
    g_pEventLoopManager->addTimer(zamanlayici);
  }
  zamanlayici->updateTimeout(std::chrono::milliseconds(16));
}

static int baslat(lua_State *L) {
  const auto w = bul(luaL_checkstring(L, 1));
  if (!w || !w->m_workspace || w->m_workspace->type() == Workspace::eWorkspaceType::SPECIAL || !hareketEtkin(w)) {
    lua_pushboolean(L, false); return 1;
  }
  const auto hedef = dockKutusu(w, L);
  w->setInputBlocked(GIRDI_KUCUK, true);
  if (auto it = bulIslem(w); it != islemler.end()) {
    it->gizle = true;
    const auto config = Config::animationTree()->getAnimationPropertyConfig("windowsOut");
    it->goruntu->konum->setConfig(config); it->goruntu->boyut->setConfig(config);
    *it->goruntu->konum = hedef.pos(); *it->goruntu->boyut = hedef.size();
  } else animasyonKur(w, w->getFullWindowBoundingBox(), hedef, true);
  lua_pushboolean(L, true); return 1;
}

static int geriGetir(lua_State *L) {
  const auto w = bul(luaL_checkstring(L, 1));
  if (!w) return 0;
  const auto it = bulIslem(w);
  w->setInputBlocked(GIRDI_KUCUK, false);
  const auto hedef = w->getFullWindowBoundingBox();
  if (!hareketEtkin(w)) {
    if (it != islemler.end()) { donusumuBirak(*it); islemler.erase(it); }
    return 0;
  }
  if (it != islemler.end()) {
    it->gizle = false;
    // Geri getirmenin Lua adımı alanı değiştirmiş olabilir.
    it->alan = w->m_workspace; it->asil = w->layoutBox();
    const auto config = Config::animationTree()->getAnimationPropertyConfig("windowsMove");
    it->goruntu->konum->setConfig(config); it->goruntu->boyut->setConfig(config);
    *it->goruntu->konum = hedef.pos(); *it->goruntu->boyut = hedef.size();
  } else animasyonKur(w, dockKutusu(w, L), hedef, false);
  return 0;
}

static void kapandi(const PHLWINDOW &w) {
  dockHedefleri.erase(adresi(w));
  std::erase_if(islemler, [&](const auto &i) { if (i.pencere.lock() != w) return false; donusumuBirak(i); return true; });
}
static void cikis() {
  temizle(true);
  if (zamanlayici) {
    zamanlayici->cancel();
    g_pEventLoopManager->removeTimer(zamanlayici);
  }
  zamanlayici.reset();
  dockHedefleri.clear();
  araTamponlariBirak();
}
} // namespace Kucultme
