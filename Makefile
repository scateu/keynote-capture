BUILD_DIR ?= .build
APP := $(BUILD_DIR)/Keynote Capture.app
SOURCES := $(wildcard Sources/*.swift)
CORE := Sources/CapturedText.swift Sources/Clipboard.swift Sources/HotKey.swift Sources/Keynote.swift Sources/QuickNoteDestination.swift Sources/QuickNoteJob.swift Sources/SlideLayout.swift Sources/TextSlideTemplate.swift
ARCH ?= $(shell uname -m)
MACOS_MIN ?= 13.0
SDK := $(shell xcrun --sdk macosx --show-sdk-path)
SWIFT_FLAGS = -sdk "$(SDK)" -target $(ARCH)-apple-macosx$(MACOS_MIN) -module-cache-path "$(BUILD_DIR)/ModuleCache"
SIGN_IDENTITY ?= -
VERSION := $(shell plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
RELEASE_DIR := $(BUILD_DIR)/release
VOLUME_DIR := $(RELEASE_DIR)/volume
UNIVERSAL_APP := $(VOLUME_DIR)/Keynote Capture.app
DMG_NAME := Keynote-Capture-$(VERSION)-universal.dmg

.PHONY: all run dmg demo test test-keynote clean

all: $(BUILD_DIR)/app.stamp

$(BUILD_DIR)/app.stamp: $(SOURCES) Resources/Capture.applescript Resources/Info.plist Resources/Automation.entitlements Makefile
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp Resources/Info.plist "$(APP)/Contents/Info.plist"
	osacompile -o "$(APP)/Contents/Resources/Capture.scpt" Resources/Capture.applescript
	xcrun swiftc $(SWIFT_FLAGS) -O $(SOURCES) -o "$(APP)/Contents/MacOS/Keynote Capture"
	codesign --force --sign "$(SIGN_IDENTITY)" --entitlements Resources/Automation.entitlements "$(APP)"
	touch $@

run: all
	open "$(APP)"

demo:
	mkdir -p "$(BUILD_DIR)"
	xcrun swift -module-cache-path "$(BUILD_DIR)/ModuleCache" scripts/render-demo.swift docs/assets/keynote-capture-demo.gif

dmg:
	$(MAKE) BUILD_DIR="$(RELEASE_DIR)/arm64" ARCH=arm64 SIGN_IDENTITY=- all
	$(MAKE) BUILD_DIR="$(RELEASE_DIR)/x86_64" ARCH=x86_64 SIGN_IDENTITY=- all
	mkdir -p "$(VOLUME_DIR)"
	ditto "$(RELEASE_DIR)/arm64/Keynote Capture.app" "$(UNIVERSAL_APP)"
	xcrun lipo -create "$(RELEASE_DIR)/arm64/Keynote Capture.app/Contents/MacOS/Keynote Capture" "$(RELEASE_DIR)/x86_64/Keynote Capture.app/Contents/MacOS/Keynote Capture" -output "$(UNIVERSAL_APP)/Contents/MacOS/Keynote Capture"
	xcrun lipo "$(UNIVERSAL_APP)/Contents/MacOS/Keynote Capture" -verify_arch arm64
	xcrun lipo "$(UNIVERSAL_APP)/Contents/MacOS/Keynote Capture" -verify_arch x86_64
	codesign --force --sign "$(SIGN_IDENTITY)" --entitlements Resources/Automation.entitlements "$(UNIVERSAL_APP)"
	codesign --verify --strict --all-architectures "$(UNIVERSAL_APP)"
	ln -sfn /Applications "$(VOLUME_DIR)/Applications"
	hdiutil create -ov -format UDZO -fs HFS+ -volname "Keynote Capture" -srcfolder "$(VOLUME_DIR)" "$(RELEASE_DIR)/$(DMG_NAME)"
	hdiutil verify "$(RELEASE_DIR)/$(DMG_NAME)"
	cd "$(RELEASE_DIR)" && shasum -a 256 "$(DMG_NAME)" > "$(DMG_NAME).sha256"

$(BUILD_DIR)/CaptureTests: $(CORE) Tests/CaptureTests.swift Makefile
	mkdir -p "$(BUILD_DIR)"
	xcrun swiftc $(SWIFT_FLAGS) $(CORE) Tests/CaptureTests.swift -o $@

test: $(BUILD_DIR)/CaptureTests all
	"$(BUILD_DIR)/CaptureTests" "$(APP)/Contents/Resources/Capture.scpt"
	codesign --verify --strict "$(APP)"

$(BUILD_DIR)/KeynoteFixture.scpt: Tests/KeynoteFixture.applescript
	mkdir -p "$(BUILD_DIR)"
	osacompile -o $@ $<

KEYNOTE_ID ?= com.apple.Keynote
test-keynote: test $(BUILD_DIR)/KeynoteFixture.scpt
	"$(BUILD_DIR)/CaptureTests" "$(APP)/Contents/Resources/Capture.scpt" "$(BUILD_DIR)/KeynoteFixture.scpt" "$(KEYNOTE_ID)"

clean:
	rm -rf "$(BUILD_DIR)"
