APP := .build/Keynote Capture.app
SOURCES := $(wildcard Sources/*.swift)
CORE := Sources/Clipboard.swift Sources/Keynote.swift Sources/SlideLayout.swift
ARCH ?= $(shell uname -m)
MACOS_MIN ?= 13.0
SDK := $(shell xcrun --sdk macosx --show-sdk-path)
SWIFT_FLAGS = -sdk "$(SDK)" -target $(ARCH)-apple-macosx$(MACOS_MIN) -module-cache-path .build/ModuleCache
SIGN_IDENTITY ?= -

.PHONY: all run test test-keynote clean

all: .build/app.stamp

.build/app.stamp: $(SOURCES) Resources/Capture.applescript Resources/Info.plist Resources/Automation.entitlements Makefile
	mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	cp Resources/Info.plist "$(APP)/Contents/Info.plist"
	osacompile -o "$(APP)/Contents/Resources/Capture.scpt" Resources/Capture.applescript
	xcrun swiftc $(SWIFT_FLAGS) -O $(SOURCES) -o "$(APP)/Contents/MacOS/Keynote Capture"
	codesign --force --sign "$(SIGN_IDENTITY)" --entitlements Resources/Automation.entitlements "$(APP)"
	touch $@

run: all
	open "$(APP)"

.build/CaptureTests: $(CORE) Tests/CaptureTests.swift Makefile
	mkdir -p .build
	xcrun swiftc $(SWIFT_FLAGS) $(CORE) Tests/CaptureTests.swift -o $@

test: .build/CaptureTests all
	.build/CaptureTests "$(APP)/Contents/Resources/Capture.scpt"
	codesign --verify --strict "$(APP)"

.build/KeynoteFixture.scpt: Tests/KeynoteFixture.applescript
	mkdir -p .build
	osacompile -o $@ $<

KEYNOTE_ID ?= com.apple.Keynote
test-keynote: test .build/KeynoteFixture.scpt
	.build/CaptureTests "$(APP)/Contents/Resources/Capture.scpt" .build/KeynoteFixture.scpt "$(KEYNOTE_ID)"

clean:
	rm -rf .build
