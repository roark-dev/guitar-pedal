# BTPedal app — developer entry points. Run from app/ on the Mac.
#
#   make test            unit tests (SwiftPM; no Xcode project needed)
#   make xcode           generate BTPedal.xcodeproj with XcodeGen and open it
#   make sync-protocol   copy the official protocol files into the package resources
#   make icon            regenerate the app icon from tools/make_icon.py (needs Pillow)
#   make check           everything that runs without Xcode (Python mirror + lint + test)
#   make clean           remove build products and the generated project

PACKAGE      := PedalCore
APP_DIR      := PedalApp
PROTOCOL_DIR := ../protocol
PYTHON       := python3 -I

.PHONY: help test test-verbose xcode generate sync-protocol icon check lint refcodec clean

help:
	@sed -n '2,10p' $(MAKEFILE_LIST)

## Tests (this is what the coordinator / CI runs)
test:
	swift test --package-path $(PACKAGE)

test-verbose:
	swift test --package-path $(PACKAGE) -v

## Xcode project (generated, not committed)
generate:
	@command -v xcodegen >/dev/null 2>&1 || { echo "xcodegen not found: brew install xcodegen"; exit 1; }
	cd $(APP_DIR) && xcodegen generate

xcode: generate
	open $(APP_DIR)/BTPedal.xcodeproj

## Keep the package's copies of the contract files identical to protocol/
sync-protocol:
	cp $(PROTOCOL_DIR)/primitives.json $(PACKAGE)/Sources/$(PACKAGE)/Resources/primitives.json
	cp $(PROTOCOL_DIR)/vectors.json    $(PACKAGE)/Tests/$(PACKAGE)Tests/Resources/vectors.json
	cp $(PROTOCOL_DIR)/examples/wobbleverb.json $(PACKAGE)/Tests/$(PACKAGE)Tests/Resources/wobbleverb.json
	@echo "synced; run 'make test' (VectorTests compares the built-in catalogue with primitives.json)"

## Icon (original artwork generated from tools/icon.svg geometry)
icon:
	$(PYTHON) tools/make_icon.py $(APP_DIR)/Resources

## Checks that do not need Xcode
refcodec:
	$(PYTHON) tools/refcodec.py --check $(PROTOCOL_DIR)
	$(PYTHON) tools/refcodec.py --selftest $(PROTOCOL_DIR)

lint:
	$(PYTHON) tools/swiftlint_lite.py $(PACKAGE) $(APP_DIR)

check: refcodec lint test

clean:
	rm -rf $(PACKAGE)/.build $(APP_DIR)/BTPedal.xcodeproj $(APP_DIR)/iOS/Info.plist $(APP_DIR)/macOS/Info.plist $(APP_DIR)/macOS/BTPedal.entitlements
