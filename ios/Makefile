# Daubly build helpers. Needs Xcode 26.2+, XcodeGen (`brew install xcodegen`) and Python 3.
SIM ?= iPhone 17 Pro
DEST = platform=iOS Simulator,name=$(SIM)
RESULTS = build/Screenshots.xcresult

.PHONY: assets generate build test test-core test-ui screenshots checks clean

generate:
	xcodegen generate

build: generate
	xcodebuild build -project Daubly.xcodeproj -scheme Daubly -destination '$(DEST)' -quiet

# Fastest feedback: the conversion engine on the Mac, without a simulator.
test-core:
	swift test --package-path Core

test: generate
	xcodebuild test -project Daubly.xcodeproj -scheme Daubly -destination '$(DEST)' -skip-testing:DaublyUITests

test-ui: generate
	xcodebuild test -project Daubly.xcodeproj -scheme Daubly -destination '$(DEST)' -only-testing:DaublyUITests

# Store pictures: PNG attachments end up in build/screenshots.
screenshots: generate
	rm -rf $(RESULTS) build/screenshots
	xcodebuild test -project Daubly.xcodeproj -scheme Daubly -destination '$(DEST)' \
		-only-testing:DaublyUITests/StoreScreenshotTests -resultBundlePath $(RESULTS)
	xcrun xcresulttool export attachments --path $(RESULTS) --output-path build/screenshots

# The last two need: pip3 install tree_sitter tree_sitter_swift
checks:
	python3 tools/check_strings.py
	python3 tools/check_assets.py
	-python3 tools/check_shadow.py Daubly Core DaublyTests DaublyUITests
	-python3 tools/check_calls.py

# After new files in ../design/assets: catalog, canvases, previews, titles. Needs Pillow, numpy and a C compiler.
assets:
	python3 tools/import_assets.py
	python3 tools/make_pictures.py
	python3 tools/build_strings.py

clean:
	rm -rf build Daubly.xcodeproj Core/.build
