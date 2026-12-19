#pragma once

#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>

#include <functional>
#include <string>

namespace Susleme {
    struct SDurum {
        bool        istemciSuslu = false;
        std::string tani;
    };

    SDurum durum(const PHLWINDOW& w);
    void   baslat(HANDLE handle, std::function<void(const PHLWINDOW&, bool)> bildirim);
    void   cikis();
}
