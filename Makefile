.PHONY: all test engine ios android previews clean

all: engine ios android

test:
	odin test engine

engine:
	./scripts/build_engine.sh

ios: engine
	./scripts/build_ios.sh

android:
	./scripts/build_android.sh

previews: engine
	odin run scripts/render_android_preview.odin -file -collection:pk=$(CURDIR) -o:speed
	@for f in build/preview_android_*.ppm; do sips -s format png "$$f" --out "$${f%.ppm}.png" >/dev/null && rm -f "$$f"; done
	swiftc -O -parse-as-library \
		-import-objc-header ios/Poketop-Bridging-Header.h \
		-I engine/include \
		$$(ls ios/Sources/*.swift | grep -v PoketopApp.swift) \
		scripts/render_swiftui_preview.swift \
		build/engine/macos/libpoketop_core.a \
		-framework AppKit -framework SwiftUI -framework AVFoundation -framework AudioToolbox -framework UniformTypeIdentifiers \
		-o build/render_swiftui_preview
	./build/render_swiftui_preview

install-android: android
	adb install -r build/poketop-android-debug.apk

clean:
	rm -rf build ios/Poketop.xcodeproj
