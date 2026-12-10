UNAME := $(shell uname -s)
APP := build/Teext.app

ifeq ($(UNAME),Darwin)

all: $(APP)

$(APP): macos/main.m macos/Info.plist
	mkdir -p $(APP)/Contents/MacOS
	clang -Os -fobjc-arc -Wall -mmacosx-version-min=11.0 -arch arm64 -arch x86_64 \
		-framework Cocoa macos/main.m -o $(APP)/Contents/MacOS/teext
	strip $(APP)/Contents/MacOS/teext
	cp macos/Info.plist $(APP)/Contents/Info.plist
	codesign --force --sign - $(APP)
	touch $(APP)

install: $(APP)
	rm -rf /Applications/Teext.app
	cp -R $(APP) /Applications/

else

PREFIX ?= $(HOME)/.local

all: build/teext

build/teext: linux/main.c
	mkdir -p build
	$(CC) -O2 -s -Wall -Wno-unused-parameter $$(pkg-config --cflags gtk+-3.0) $< -o $@ $$(pkg-config --libs gtk+-3.0)

install: build/teext
	install -Dm755 build/teext $(DESTDIR)$(PREFIX)/bin/teext
	install -Dm644 linux/teext.desktop $(DESTDIR)$(PREFIX)/share/applications/teext.desktop

endif

clean:
	rm -rf build

.PHONY: all install clean
