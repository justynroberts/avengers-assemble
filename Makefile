# MIT License - Copyright (c) fintonlabs.com
APP      := build/Assemble.app
DEST     := /Applications/Assemble.app
# Sign local builds with the same Developer ID as releases. The Accessibility
# grant is tied to the signature, so a differently signed local build and a
# release would each need their own grant and invalidate each other's. Falls back
# to Apple Development, then ad-hoc (macOS re-asks after every ad-hoc build).
SIGN_ID  ?= $(shell security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/{print $$2; exit}')
SIGN_ID  := $(if $(SIGN_ID),$(SIGN_ID),$(shell security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/{print $$2; exit}'))
SIGN_ID  := $(if $(SIGN_ID),$(SIGN_ID),-)
TIMESTAMP := $(if $(filter -,$(SIGN_ID)),,--timestamp)

.PHONY: help build test app install run release clean

help: ## List targets
	@grep -E '^[a-z]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-8s %s\n", $$1, $$2}'

build: ## Compile (release)
	swift build -c release

test: ## Run layout unit tests
	swift test

app: build ## Assemble build/Assemble.app and sign it
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS
	cp .build/release/Assemble $(APP)/Contents/MacOS/Assemble
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	codesign --force --options runtime $(TIMESTAMP) --sign "$(SIGN_ID)" $(APP)
	@echo "Signed with: $(SIGN_ID)"

install: app ## Copy to /Applications (quits a running copy first)
	-pkill -x Assemble
	rm -rf $(DEST)
	ditto $(APP) $(DEST)

run: install ## Install and launch
	open $(DEST)

release: ## Dry-run a release: make release V=1.0.1 (real one: scripts/release.sh 1.0.1)
	scripts/release.sh $(V) --dry-run

clean: ## Remove build output
	rm -rf .build build dist
