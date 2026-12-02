BUILD_DIR ?= .build
APP := $(BUILD_DIR)/NetPref.app
INSTALL_DIR ?= $(HOME)/Applications
SPARKLE := $(BUILD_DIR)/artifacts/sparkle/Sparkle
ARCH_FLAGS ?=

ICON := $(BUILD_DIR)/NetPref.icns

.PHONY: app install test check archive publish
app: $(ICON)
	xcrun swift build --scratch-path "$(BUILD_DIR)" $(ARCH_FLAGS) -c release
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Library/LaunchDaemons" "$(APP)/Contents/Frameworks" "$(APP)/Contents/Resources"
	cp "$(ICON)" "$(APP)/Contents/Resources/NetPref.icns"
	cp Packaging/Info.plist "$(APP)/Contents/Info.plist"
	cp "$$(xcrun swift build --scratch-path "$(BUILD_DIR)" $(ARCH_FLAGS) -c release --show-bin-path)/NetPref" "$(APP)/Contents/MacOS/NetPref"
	cp "$$(xcrun swift build --scratch-path "$(BUILD_DIR)" $(ARCH_FLAGS) -c release --show-bin-path)/NetPrefSwitchHelper" "$(APP)/Contents/MacOS/NetPrefSwitchHelper"
	cp Packaging/org.netpref.NetPref.SwitchHelper.plist "$(APP)/Contents/Library/LaunchDaemons/"
	codesign --force --sign - --identifier org.netpref.NetPref.SwitchHelper "$(APP)/Contents/MacOS/NetPrefSwitchHelper"
	ditto "$(SPARKLE)/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$(APP)/Contents/Frameworks/Sparkle.framework"
	cp "$(SPARKLE)/LICENSE" "$(APP)/Contents/Resources/Sparkle-LICENSE"
	codesign --force --sign - "$(APP)"
	codesign --verify --deep --strict "$(APP)"

$(ICON): Packaging/Icon.swift Sources/NetPref/Mark.swift
	mkdir -p "$(BUILD_DIR)"
	xcrun swiftc $^ -o "$(BUILD_DIR)/make-netpref-icon"
	"$(BUILD_DIR)/make-netpref-icon" "$(BUILD_DIR)/NetPref.iconset"
	iconutil -c icns -o "$@" "$(BUILD_DIR)/NetPref.iconset"

install: app
	mkdir -p "$(INSTALL_DIR)"
	ditto "$(APP)" "$(INSTALL_DIR)/NetPref.app"

test:
	xcrun swift test --scratch-path "$(BUILD_DIR)"

check: app
	"$(APP)/Contents/MacOS/NetPref" --check

archive: ARCH_FLAGS = --arch arm64 --arch x86_64
archive: app
	lipo -archs "$(APP)/Contents/MacOS/NetPref" | tr ' ' '\n' | grep -qx arm64
	lipo -archs "$(APP)/Contents/MacOS/NetPref" | tr ' ' '\n' | grep -qx x86_64
	@if nm -u "$(APP)/Contents/MacOS/NetPref" "$(APP)/Contents/MacOS/NetPrefSwitchHelper" | grep -E '_(AuthorizationCreate|SCPreferencesCreateWithAuthorization)$$'; then echo "Unexpected interactive authorization API"; exit 1; fi
	ditto -c -k --keepParent "$(APP)" "$(BUILD_DIR)/NetPref-ci.zip"

publish:
	python3 scripts/publish.py --build-dir "$(BUILD_DIR)"
