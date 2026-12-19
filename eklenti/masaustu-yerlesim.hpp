#pragma once

#include <cerrno>
#include <chrono>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <unistd.h>
#include <unordered_map>

#include <hyprland/src/animation/WorkspaceAnimationController.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/layout/target/WindowTarget.hpp>
#include <hyprland/src/layout/algorithm/floating/default/DefaultFloatingAlgorithm.hpp>
#include <hyprland/src/layout/space/Space.hpp>
#include <hyprland/src/layout/supplementary/DragController.hpp>
#include <hyprland/src/managers/eventLoop/EventLoopManager.hpp>
#include <hyprland/src/managers/fullscreen/handler/FullscreenHandler.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/state/WorkspaceState.hpp>

// A desktop maximized float occupies the work area, but is not a covering
// fullscreen target. Hyprland's built-in float handler conflates these
// concepts. Keep native mode/client protocol/restore geometry, with ordinary
// stacking.
namespace MasaustuYerlesim {
using namespace Fullscreen;
// Lua snap-off and the fullscreen handler share one window-owned size. It
// survives reload/handoff; neither snap dividers nor fullscreen updates own it.
constexpr std::string_view SERBEST_BOYUT = "eskiboyut-";
static bool yasli(const PHLWINDOW &w) {
  return w && w->m_ruleApplicator->m_tagKeeper.isTagged("yasli");
}
static std::optional<Vector2D> serbestBoyut(const PHLWINDOW &w) {
  if (!w)
    return std::nullopt;
  for (const auto &tag : w->m_ruleApplicator->m_tagKeeper.getTags()) {
    if (!tag.starts_with(SERBEST_BOYUT))
      continue;
    std::istringstream input(tag.substr(SERBEST_BOYUT.size()));
    double gen = 0, yuk = 0;
    char separator = 0;
    if ((input >> gen >> separator >> yuk) && separator == 'x' &&
        input.peek() == std::char_traits<char>::eof() && gen > 0 && yuk > 0)
      return Vector2D{gen, yuk};
  }
  return std::nullopt;
}
// Free floating geometry: not snapped, maximized/fullscreen or minimized.
static bool serbest(const PHLWINDOW &w) {
  return w && w->mapped() && w->isFloating() && !yasli(w) &&
         !(w->m_workspace && w->m_workspace->type() == Workspace::eWorkspaceType::SPECIAL) &&
         controller()->getFullscreenModes(w).internal == FSMODE_NONE;
}
static void serbestBoyutuKaydet(SP<Layout::ITarget> t) {
  const auto w = t ? t->window() : nullptr;
  if (!serbest(w))
    return;
  const auto size = w->size(Desktop::View::IGeometric::GEOMETRIC_GOAL).round();
  if (size.x <= 0 || size.y <= 0 || serbestBoyut(w) == size)
    return;
  auto &tags = w->m_ruleApplicator->m_tagKeeper;
  const auto previous = tags.getTags();
  for (const auto &tag : previous)
    if (tag.starts_with(SERBEST_BOYUT))
      tags.applyTag("-" + tag);
  tags.applyTag(std::format("+{}{:.0f}x{:.0f}", SERBEST_BOYUT, size.x, size.y));
}

// Per-application free size across sessions (Windows-like). A user resize of
// an application's main window is stored by its class in
// $XDG_STATE_HOME/hypr-masaustu/serbest-boyutlar; the application's next
// window opens at that size, fitted to the work area. Hyprland's own
// persistent_size keeps class+title in memory only and is lost on restart.
// Dialogs, splash/utility and fixed-size windows (Hyprland's requestsFloat),
// size rules and app-initiated resizes neither store nor receive a size.
namespace BoyutHafizasi {
constexpr std::string_view BASLIK = "# hypr-masaustu serbest boyutlar 1";
constexpr size_t EN_FAZLA = 512; // least recently resized classes are dropped
constexpr auto YAZMA_GECIKMESI = std::chrono::seconds(1);
struct Kayit {
  Vector2D boyut;
  int64_t zaman = 0;
};
static std::unordered_map<std::string, Kayit> kayitlar;
static bool kirli = false;
static SP<CEventLoopTimer> zamanlayici;

static std::filesystem::path dosya() {
  if (const char *state = std::getenv("XDG_STATE_HOME"); state && state[0] == '/')
    return std::filesystem::path(state) / "hypr-masaustu" / "serbest-boyutlar";
  if (const char *home = std::getenv("HOME"); home && home[0] == '/')
    return std::filesystem::path(home) / ".local/state/hypr-masaustu/serbest-boyutlar";
  return {};
}
static bool gecerli(const Vector2D &boyut) {
  return boyut.x > 5 && boyut.y > 5 && boyut.x < 100000 && boyut.y < 100000;
}
static std::string anahtar(const PHLWINDOW &w) {
  if (!w || w->suggestsFloat() || w->backend().parent() || w->backend().traits().modal ||
      w->backend().traits().overrideRedirect || w->m_ruleApplicator->static_.size)
    return {};
  const auto &sinif = w->metadata().initialAppID().empty() ? w->metadata().appID() : w->metadata().initialAppID();
  if (sinif.find_first_of("\t\r\n") != std::string::npos)
    return {};
  // The shell is one class for every toplevel it maps. A shared remembered
  // size is applied on open and the window slides to the new center.
  if (sinif == "dev.duxlabs.shell" || sinif == "com.danklinux.dms")
    return {};
  return sinif;
}

static void yukle() {
  kayitlar.clear();
  kirli = false;
  const auto yol = dosya();
  std::ifstream girdi(yol);
  std::string satir;
  while (std::getline(girdi, satir)) {
    if (satir.empty() || satir.starts_with('#'))
      continue;
    // <class>\t<width>\t<height>\t<unix seconds>; malformed lines are skipped.
    const auto a = satir.find('\t');
    if (a == 0 || a == std::string::npos)
      continue;
    std::istringstream alanlar(satir.substr(a + 1));
    Kayit k;
    if ((alanlar >> k.boyut.x >> k.boyut.y >> k.zaman) && gecerli(k.boyut))
      kayitlar[satir.substr(0, a)] = k;
  }
}

static void yaz() {
  if (!kirli)
    return;
  const auto yol = dosya();
  if (yol.empty())
    return;
  std::vector<std::pair<std::string, Kayit>> sirali(kayitlar.begin(), kayitlar.end());
  std::ranges::sort(sirali, [](const auto &a, const auto &b) {
    return a.second.zaman != b.second.zaman ? a.second.zaman > b.second.zaman : a.first < b.first;
  });
  if (sirali.size() > EN_FAZLA) {
    for (auto it = sirali.begin() + EN_FAZLA; it != sirali.end(); ++it)
      kayitlar.erase(it->first);
    sirali.resize(EN_FAZLA);
  }
  std::string metin = std::string{BASLIK} + "\n";
  for (const auto &[sinif, k] : sirali)
    metin += std::format("{}\t{:.0f}\t{:.0f}\t{}\n", sinif, k.boyut.x, k.boyut.y, k.zaman);

  // Replace atomically and durably: a crash or power loss keeps the old file.
  std::error_code hata;
  std::filesystem::create_directories(yol.parent_path(), hata);
  const auto gecici = yol.string() + ".yeni";
  const int fd = ::open(gecici.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
  bool tamam = fd >= 0;
  for (size_t yazilan = 0; tamam && yazilan < metin.size();) {
    const auto n = ::write(fd, metin.data() + yazilan, metin.size() - yazilan);
    if (n < 0 && errno == EINTR)
      continue;
    tamam = n > 0;
    yazilan += tamam ? n : 0;
  }
  tamam = tamam && ::fsync(fd) == 0;
  if (fd >= 0)
    tamam = ::close(fd) == 0 && tamam;
  tamam = tamam && ::rename(gecici.c_str(), yol.c_str()) == 0;
  if (!tamam) {
    LOG(Log::WARN, "[masaustu] serbest boyutlar yazılamadı: {}: {}", yol.string(), std::strerror(errno));
    ::unlink(gecici.c_str());
    return;
  }
  kirli = false;
}

// Called for user resizes only (pointer drag end, resize dispatchers), never
// for layout updates, snapping or the application's own size changes.
static void kaydet(const PHLWINDOW &w) {
  const auto sinif = anahtar(w);
  if (sinif.empty() || !serbest(w))
    return;
  const auto boyut = w->size(Desktop::View::IGeometric::GEOMETRIC_GOAL).round();
  if (!gecerli(boyut))
    return;
  auto &k = kayitlar[sinif];
  k.zaman = std::chrono::duration_cast<std::chrono::seconds>(
                std::chrono::system_clock::now().time_since_epoch()).count();
  if (k.boyut == boyut && !kirli)
    return;
  k.boyut = boyut;
  kirli = true;
  if (zamanlayici)
    zamanlayici->updateTimeout(YAZMA_GECIKMESI);
}

// Windows that received a stored size; their decorations (border, title bar)
// are attached only after layout placement, so they are fitted again then.
static std::vector<PHLWINDOWREF> sigdirilacaklar;

// A box of the given size around the given center, inside the work area
// together with the window's current decorations.
static std::optional<CBox> sigdir(const PHLWINDOW &w, Vector2D merkez, Vector2D boyut, const CBox &alan) {
  const auto ek = w->getWindowExtentsUnified(Desktop::View::RESERVED_EXTENTS | Desktop::View::INPUT_EXTENTS);
  if (const auto en_az = w->minSize())
    boyut = Vector2D{std::max(boyut.x, en_az->x), std::max(boyut.y, en_az->y)};
  if (const auto en_cok = w->maxSize())
    boyut = Vector2D{std::min(boyut.x, en_cok->x), std::min(boyut.y, en_cok->y)};
  boyut.x = std::min(boyut.x, alan.w - ek.topLeft.x - ek.bottomRight.x);
  boyut.y = std::min(boyut.y, alan.h - ek.topLeft.y - ek.bottomRight.y);
  if (!gecerli(boyut))
    return std::nullopt;
  CBox kutu{merkez - boyut / 2.F, boyut};
  kutu.x = std::clamp(kutu.x, alan.x + ek.topLeft.x, alan.x + alan.w - ek.bottomRight.x - kutu.w);
  kutu.y = std::clamp(kutu.y, alan.y + ek.topLeft.y, alan.y + alan.h - ek.bottomRight.y - kutu.h);
  return kutu.round();
}

// The stored box for a newly mapped window, centered where Hyprland placed it.
static std::optional<CBox> acilisKutusu(const PHLWINDOW &w, const CBox &yerlesim, const CBox &alan) {
  const auto sinif = anahtar(w);
  const auto it = sinif.empty() ? kayitlar.end() : kayitlar.find(sinif);
  if (it == kayitlar.end())
    return std::nullopt;
  const auto kutu = sigdir(w, yerlesim.middle(), it->second.boyut, alan);
  if (kutu)
    sigdirilacaklar.emplace_back(w);
  return kutu;
}

// window.openLate: decorations exist now; keep the opened box fully visible.
static void acildi(const PHLWINDOW &w) {
  const auto it = std::ranges::find(sigdirilacaklar, w, [](const auto &r) { return r.lock(); });
  if (it == sigdirilacaklar.end())
    return;
  sigdirilacaklar.erase(it);
  std::erase_if(sigdirilacaklar, [](const auto &r) { return r.expired(); });
  if (!serbest(w) || !w->m_workspace || !w->m_workspace->space())
    return;
  const CBox simdi{w->position(Desktop::View::IGeometric::GEOMETRIC_GOAL), w->size(Desktop::View::IGeometric::GEOMETRIC_GOAL)};
  const auto kutu = sigdir(w, simdi.middle(), simdi.size(), w->m_workspace->space()->workArea(true));
  if (kutu && *kutu != simdi)
    g_layoutManager->setTargetGeom(*kutu, w->layoutTarget());
}

static void baslat() {
  yukle();
  zamanlayici = makeShared<CEventLoopTimer>(std::nullopt, [](SP<CEventLoopTimer>, void *) { yaz(); }, nullptr);
  g_pEventLoopManager->addTimer(zamanlayici);
}
static void cikis() {
  sigdirilacaklar.clear();
  yaz();
  if (zamanlayici) {
    zamanlayici->cancel();
    g_pEventLoopManager->removeTimer(zamanlayici);
    zamanlayici.reset();
  }
}
} // namespace BoyutHafizasi
static SP<Layout::ITarget> pencereHedefi(const PHLWINDOW &w) {
  return w ? dynamicPointerCast<Layout::ITarget>(w->windowTarget()) : nullptr;
}
// 0.57 leaves X11 pos unset when the client geometry is the origin and the
// position is not authoritative (override-redirect). Those windows belong in
// the center of their transient parent, otherwise the work area.
static void x11KonumsuzOrtala(SP<Layout::ITarget> t, const CBox &alan) {
  const auto w = t ? t->window() : nullptr;
  if (!w || !w->backend().isX11() || w->backend().traits().overrideRedirect)
    return;
  if (w->backend().geometry().box.pos() != Vector2D{})
    return;
  CBox kutu{w->position(Desktop::View::IGeometric::GEOMETRIC_GOAL), w->size(Desktop::View::IGeometric::GEOMETRIC_GOAL)};
  CBox hedef = alan;
  if (const auto ust = w->backend().parent(); ust && ust->mapped() && ust->m_workspace == w->m_workspace)
    hedef = CBox{ust->position(Desktop::View::IGeometric::GEOMETRIC_GOAL), ust->size(Desktop::View::IGeometric::GEOMETRIC_GOAL)};
  kutu.x = std::clamp(hedef.middle().x - kutu.w / 2, alan.x, std::max(alan.x, alan.x + alan.w - kutu.w));
  kutu.y = std::clamp(hedef.middle().y - kutu.h / 2, alan.y, std::max(alan.y, alan.y + alan.h - kutu.h));
  g_layoutManager->setTargetGeom(kutu.round(), t);
}

class Isleyici : public IFullscreenHandler {
  std::unordered_map<WP<Layout::ITarget>, SFullscreenMode> m_durumlar;
  std::unordered_map<WP<Layout::ITarget>, CBox> m_normalKutular;
  static SP<Layout::ITarget> asil(SP<Layout::ITarget> t) {
    return t && t->window() ? pencereHedefi(t->window()) : t;
  }

public:
  explicit Isleyici(Layout::IModeAlgorithm *algo) : IFullscreenHandler(algo) {}
  bool isFullscreen(SP<Layout::ITarget> t,
                    std::optional<eFullscreenMode> mode = std::nullopt,
                    std::optional<bool> covering = true) override {
    const auto state = getFullscreenModes(t).internal;
    return state != FSMODE_NONE && (!mode || state == *mode) &&
           (!covering.value_or(false) || state == FSMODE_FULLSCREEN);
  }
  SP<Layout::ITarget>
  getFullscreen(std::optional<bool> covering = true) override {
    // Native window state owns z-order. Query the highest eligible target.
    const auto &windows = Desktop::windowState()->windows();
    for (auto it = windows.rbegin(); it != windows.rend(); ++it)
      if ((*it)->mapped() && getSpace() &&
          (*it)->m_workspace == getSpace()->workspace() &&
          isFullscreen(pencereHedefi(*it), std::nullopt, covering))
        return pencereHedefi(*it);
    return nullptr;
  }
  bool hasFullscreen(std::optional<bool> covering = true) override {
    return !!getFullscreen(covering);
  }
  eFullscreenHandler getFullscreenHandlerName() const override {
    return FULLSCREEN_HANDLER_DEFAULT;
  }
  eFullscreenRequestResult
  requestFullscreen(const SFullscreenRequest &request) override {
    if (!request.target || !request.target->window())
      return FULLSCREEN_REQUEST_FAILED;
    if (request.mode != FSMODE_NONE) {
      if (auto old = getFullscreen(true); old && old != request.target)
        controller()->setFullscreenMode(old->window(), FSMODE_NONE,
                                        FSMODE_NONE);
    }
    if (request.mode == FSMODE_FULLSCREEN ||
        request.currentMode == FSMODE_FULLSCREEN) {
      const auto result = IFullscreenHandler::requestFullscreen(request);
      if (result != FULLSCREEN_REQUEST_FAILED &&
          request.mode == FSMODE_MAXIMIZED) {
        const auto workspace = request.target->workspace();
        // The base handler treats any nonzero mode as a covering transition.
        // A maximized float must reveal the panels if nothing covers the area.
        if (!controller()->hasFullscreen(workspace, true))
          Animation::Workspace::setFullscreenFadeAnimation(
              workspace, Animation::Workspace::ANIMATION_TYPE_OUT);
      }
      return result;
    }
    setTargetFullscreenModeInternal(request.target, request.mode);
    updateTargetRulesAndDecos(request.target);
    setTargetSizeAndPosition(request.target);
    // Maximization neither hides sibling windows nor changes their mode.
    return FULLSCREEN_REQUEST_DEFAULT_HANDLED;
  }
  SFullscreenMode getFullscreenModes(SP<Layout::ITarget> t) override {
    const auto it = m_durumlar.find(asil(t));
    return it == m_durumlar.end() ? SFullscreenMode{} : it->second;
  }
  void setTargetFullscreenModeInternal(SP<Layout::ITarget> t,
                                       eFullscreenMode mode) override {
    t = asil(t);
    if (!t)
      return;
    if (getFullscreenModes(t).internal == FSMODE_NONE && mode != FSMODE_NONE) {
      serbestBoyutuKaydet(t);
      auto normal = t->window()->layoutTarget()->position();
      if (yasli(t->window())) {
        if (auto size = serbestBoyut(t->window())) {
          normal.w = size->x;
          normal.h = size->y;
          const auto area = getSpace()->workArea(true);
          const auto extents = t->window()->getWindowExtentsUnified(
              Desktop::View::RESERVED_EXTENTS);
          normal.x = std::clamp(
              normal.x, area.x + extents.topLeft.x,
              std::max(area.x + extents.topLeft.x,
                       area.x + area.w - normal.w - extents.bottomRight.x));
          normal.y = std::clamp(
              normal.y, area.y + extents.topLeft.y,
              std::max(area.y + extents.topLeft.y,
                       area.y + area.h - normal.h - extents.bottomRight.y));
        }
      }
      m_normalKutular[t] = normal;
      t->rememberFloatingSize(normal.size());
    }
    m_durumlar[t].internal = mode;
  }
  std::optional<CBox> geriDonusKutusu(SP<Layout::ITarget> t) {
    const auto it = m_normalKutular.find(asil(t));
    if (it == m_normalKutular.end())
      return std::nullopt;
    const auto box = it->second;
    m_normalKutular.erase(it);
    return box;
  }
  void setTargetFullscreenModeClient(SP<Layout::ITarget> t,
                                     eFullscreenMode mode) override {
    t = asil(t);
    if (t)
      m_durumlar[t].client = mode;
  }
  void syncFullscreenTargets() override {
    std::erase_if(m_normalKutular, [](const auto &entry) {
      return entry.first.expired() || !entry.first.valid();
    });
    std::erase_if(m_durumlar, [](const auto &entry) {
      return entry.first.expired() || !entry.first.valid() || !entry.first ||
             (entry.second.internal == FSMODE_NONE &&
              entry.second.client == FSMODE_NONE);
    });
  }
  void removeFsTarget(SP<Layout::ITarget> t,
                      bool recursionGuard = false) override {
    m_durumlar.erase(asil(t));
    m_normalKutular.erase(asil(t));
    if (!recursionGuard)
      syncFullscreenTargets();
  }
  void syncTargetSizeAndPosition() override {
    IFullscreenHandler::syncTargetSizeAndPosition();
    for (const auto &w : Desktop::windowState()->windows()) {
      if (!w->mapped() ||
          getFullscreenModes(pencereHedefi(w)).internal != FSMODE_MAXIMIZED ||
          !w->m_workspace || !w->m_workspace->m_monitor)
        continue;
      const auto area = w->m_workspace->space()->workArea(true);
      const auto reserved = w->getFullWindowReservedArea();
      auto rounded = area;
      rounded.round();
      if (w->position(Desktop::View::IGeometric::GEOMETRIC_GOAL) !=
              rounded.pos() + reserved.topLeft ||
          w->size(Desktop::View::IGeometric::GEOMETRIC_GOAL) !=
              rounded.size() - reserved.topLeft - reserved.bottomRight)
        setTargetSizeAndPosition(pencereHedefi(w));
    }
  }
};
class Algoritma : public Layout::Floating::CDefaultFloatingAlgorithm {
  UP<Isleyici> m_isleyici = makeUnique<Isleyici>(this);

public:
  WP<IFullscreenHandler> getFSHandler() override { return m_isleyici; }
  void newTarget(SP<Layout::ITarget> t) override {
    Layout::Floating::CDefaultFloatingAlgorithm::newTarget(t);
    // Only the first map: workspace moves, minimize and plugin handoff re-add
    // existing windows, which keep their own geometry.
    if (const auto w = t->window(); w && (w->m_state & Desktop::View::WINDOW_STATE_FIRST_MAP) && m_parent && m_parent->space())
      x11KonumsuzOrtala(t, m_parent->space()->workArea(true));
    if (const auto w = t->window(); w && (w->m_state & Desktop::View::WINDOW_STATE_FIRST_MAP) && m_parent && m_parent->space())
      if (const auto kutu = BoyutHafizasi::acilisKutusu(w, t->position(), m_parent->space()->workArea(true)))
        Layout::Floating::CDefaultFloatingAlgorithm::setTargetGeom(*kutu, t);
    if (!serbestBoyut(t->window()))
      serbestBoyutuKaydet(t);
  }
  void movedTarget(SP<Layout::ITarget> t,
                   std::optional<Vector2D> focalPoint = std::nullopt) override {
    if (t->wasTiling())
      if (auto size = serbestBoyut(t->window()))
        t->rememberFloatingSize(*size);
    Layout::Floating::CDefaultFloatingAlgorithm::movedTarget(t, focalPoint);
    serbestBoyutuKaydet(t);
  }
  void setTargetGeom(const CBox &box, SP<Layout::ITarget> t) override {
    Layout::Floating::CDefaultFloatingAlgorithm::setTargetGeom(box, t);
    serbestBoyutuKaydet(t);
    // A pointer resize of a float moves the box directly and commits it here
    // from dragEnd, while the controller still reports the finished resize.
    const auto &drag = g_layoutManager->dragController();
    if (drag && drag->wasDraggingWindow() && drag->mode() != MBIND_MOVE && drag->mode() != MBIND_INVALID)
      BoyutHafizasi::kaydet(t->window());
  }
  void resizeTarget(const Vector2D &delta, SP<Layout::ITarget> t,
                    Layout::eRectCorner corner = Layout::CORNER_NONE) override {
    Layout::Floating::CDefaultFloatingAlgorithm::resizeTarget(delta, t, corner);
    serbestBoyutuKaydet(t);
    BoyutHafizasi::kaydet(t->window());
  }
  void recenter(SP<Layout::ITarget> t) override {
    // Base lastBox can be updated while maximized (e.g. dragEnd). Keep the
    // normal box at the mode transition, independently of layout updates.
    if (m_isleyici->getFullscreenModes(t).internal == FSMODE_NONE) {
      if (auto box = m_isleyici->geriDonusKutusu(t)) {
        Layout::Floating::CDefaultFloatingAlgorithm::setTargetGeom(*box, t);
        t->window()->m_ruleApplicator->m_tagKeeper.applyTag("-yasli");
        serbestBoyutuKaydet(t);
        return;
      }
    }
    Layout::Floating::CDefaultFloatingAlgorithm::recenter(t);
  }
  void recalculate(Layout::eRecalculateReason reason =
                       Layout::RECALCULATE_REASON_UNKNOWN) override {
    // The base implementation uses its private default handler directly.
    // Refresh every independent max when monitor work areas/panels change.
    m_isleyici->syncFullscreenTargets();
    m_isleyici->syncTargetSizeAndPosition();
  }
  void removeTarget(SP<Layout::ITarget> t) override {
    // Preserve the pre-maximize size when a minimized window changes space.
    const auto size = t->lastFloatingSize();
    const auto mode = m_isleyici->getFullscreenModes(t).internal;
    Layout::Floating::CDefaultFloatingAlgorithm::removeTarget(t);
    if (mode != FSMODE_NONE)
      t->rememberFloatingSize(size);
  }
};

// Workspace algorithms are owned by Hyprland. Replace through its public layout
// interface, never patch a handler/vtable or the compositor's source files.
static void degistir(const PHLWORKSPACE &ws, bool etkin) {
  if (!ws || !ws->space() || !ws->space()->algorithm())
    return;
  const auto algo = ws->space()->algorithm();
  const bool bizim = !!dynamic_cast<Algoritma *>(algo->floatingAlgo().get());
  if (bizim == etkin)
    return;
  if (etkin && typeid(*algo->floatingAlgo()) !=
                   typeid(Layout::Floating::CDefaultFloatingAlgorithm)) {
    LOG(Log::WARN, "[masaustu] başka eklentinin serbest yerleşimine dokunulmadı: {}", ws->displayName());
    return;
  }
  struct Kayit {
    PHLWINDOW w;
    SFullscreenMode mode;
    CBox normal;
  };
  constexpr std::string_view HANDOFF = "masaustu-yerlesim-";
  std::vector<Kayit> kayitlar;
  for (const auto &w : Desktop::windowState()->windows()) {
    if (!w->mapped() || !w->isFloating() || w->m_workspace != ws)
      continue;
    auto mode = controller()->getFullscreenModes(w);
    const auto savedSize = w->layoutTarget()->lastFloatingSize();
    if (mode.internal != FSMODE_NONE)
      controller()->setFullscreenMode(w, FSMODE_NONE, FSMODE_NONE);
    auto normal = CBox{w->position(Desktop::View::IGeometric::GEOMETRIC_GOAL),
                       w->size(Desktop::View::IGeometric::GEOMETRIC_GOAL)};
    // Repair handoff from older native handlers whose lastBox was replaced by
    // a below-threshold dragEnd. lastFloatingSize still owns the pre-max size.
    if (!bizim && mode.internal != FSMODE_NONE && savedSize.x > 5 && savedSize.y > 5 &&
        normal.size() != savedSize) {
      normal.w = savedSize.x;
      normal.h = savedSize.y;
    }
    if (etkin) {
      const auto tags = w->m_ruleApplicator->m_tagKeeper.getTags();
      for (const auto &tag : tags) {
        if (!tag.starts_with(HANDOFF))
          continue;
        auto value = tag.substr(HANDOFF.size());
        std::ranges::replace(value, '_', ' ');
        std::istringstream input(value);
        int internal, client;
        CBox saved;
        if (input >> internal >> client >> saved.x >> saved.y >> saved.w >>
                saved.h;
            input && internal >= 0 && internal <= 2 && client >= 0 &&
            client <= 2 && saved.w > 0 && saved.h > 0) {
          mode = {sc<eFullscreenMode>(internal), sc<eFullscreenMode>(client)};
          normal = saved;
        }
        w->m_ruleApplicator->m_tagKeeper.applyTag("-" + tag);
      }
    } else if (mode.internal != FSMODE_NONE || mode.client != FSMODE_NONE) {
      // Tags belong to mapped windows, not Lua/plugin memory. The next
      // instance consumes them; neither pointers nor unloaded vtables escape.
      w->m_ruleApplicator->m_tagKeeper.applyTag(
          std::format("+{}{}_{}_{:.0f}_{:.0f}_{:.0f}_{:.0f}", HANDOFF,
                      sc<int>(mode.internal), sc<int>(mode.client), normal.x,
                      normal.y, normal.w, normal.h));
    }
    kayitlar.push_back({w, mode, normal});
  }
  if (etkin)
    algo->updateFloatingAlgo(makeUnique<Algoritma>());
  else
    algo->updateFloatingAlgo(
        makeUnique<Layout::Floating::CDefaultFloatingAlgorithm>());
  for (const auto &record : kayitlar) {
    algo->setTargetGeom(record.normal, record.w->layoutTarget());
    if (record.mode.internal != FSMODE_NONE ||
        record.mode.client != FSMODE_NONE)
      controller()->setFullscreenMode(record.w, record.mode.internal,
                                      record.mode.client);
  }
}
static void baslat() {
  BoyutHafizasi::baslat();
  for (const auto &ws : State::workspaceState()->workspacesCopy())
    degistir(ws, true);
}
static void cikis() {
  for (const auto &ws : State::workspaceState()->workspacesCopy())
    degistir(ws, false);
  BoyutHafizasi::cikis();
}
} // namespace MasaustuYerlesim
