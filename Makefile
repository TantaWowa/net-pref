BUILD_DIR ?= .build
APP := $(BUILD_DIR)/NetPref.app
INSTALL_DIR ?= $(HOME)/Applications
SPARKLE := $(BUILD_DIR)/artifacts/sparkle/Sparkle
ARCH_FLAGS ?=

.PHONY: app install test check archive publish
app:
	xcrun swift build --scratch-path "$(BUILD_DIR)" $(ARCH_FLAGS) -c release --product NetPref
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Frameworks" "$(APP)/Contents/Resources"
	cp Packaging/Info.plist "$(APP)/Contents/Info.plist"
	cp "$$(xcrun swift build --scratch-path "$(BUILD_DIR)" $(ARCH_FLAGS) -c release --show-bin-path)/NetPref" "$(APP)/Contents/MacOS/NetPref"
	ditto "$(SPARKLE)/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework" "$(APP)/Contents/Frameworks/Sparkle.framework"
	cp "$(SPARKLE)/LICENSE" "$(APP)/Contents/Resources/Sparkle-LICENSE"
	codesign --force --sign - "$(APP)"
	codesign --verify --deep --strict "$(APP)"

install: app
	mkdir -p "$(INSTALL_DIR)"
	ditto "$(APP)" "$(INSTALL_DIR)/NetPref.app"

test:
	xcrun swift test --scratch-path "$(BUILD_DIR)"

check: app
	"$(APP)/Contents/MacOS/NetPref" --check

archive: ARCH_FLAGS = --arch arm64 --arch x86_64
archive: app
	lipo -verify_arch arm64 "$(APP)/Contents/MacOS/NetPref"
	lipo -verify_arch x86_64 "$(APP)/Contents/MacOS/NetPref"
	ditto -c -k --keepParent "$(APP)" "$(BUILD_DIR)/NetPref-ci.zip"

publish:
	python3 scripts/publish.py --build-dir "$(BUILD_DIR)"
