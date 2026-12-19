# hyprpm bu dosyayı Hyprland'in kendi başlıklarıyla çalıştırır (PKG_CONFIG_PATH hyprpm'in
# başlık köküne yönelir); elle derlemede kurulu Hyprland başlıkları kullanılır.
ifeq ($(CXX),g++)
    EXTRA_FLAGS = --no-gnu-unique
else
    EXTRA_FLAGS =
endif

CXXFLAGS ?= -O2
CXXFLAGS += -shared -fPIC -std=c++2b -Wall -Wno-c++11-narrowing
INCLUDES = `pkg-config --cflags pixman-1 libdrm hyprland libinput libudev wayland-server xkbcommon lua xcb`
LIBS = `pkg-config --libs xcb`

SRC = main.cpp susleme_ic.cpp
TARGET = masaustu.so

all: $(TARGET)

$(TARGET): $(SRC) kucultme.hpp masaustu-yerlesim.hpp susleme.hpp
	$(CXX) $(CXXFLAGS) $(LDFLAGS) $(EXTRA_FLAGS) $(INCLUDES) $(SRC) $(LIBS) -o $@

clean:
	rm -f ./$(TARGET)

.PHONY: all clean
