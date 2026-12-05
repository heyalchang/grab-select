SHELL := /bin/bash
# Target: Apple's /usr/bin/make (GNU Make 3.81). Recipes are line-per-shell.
.DEFAULT_GOAL := release

SWIFT_BUILD_FLAGS ?= --disable-sandbox
PREFIX ?= $(HOME)/.local
BINDIR ?= $(PREFIX)/bin
DEST := $(BINDIR)/grab-select

# Optional code-signing identity (e.g. "Apple Development: ..." or "Developer ID Application: ...").
# Defaults to ad-hoc signing ("-") for local source builds.
SIGN_IDENTITY ?= -

.PHONY: all build release test install clean dist

all: release
build: release

release:
	swift build -c release $(SWIFT_BUILD_FLAGS)

test:
	swift test $(SWIFT_BUILD_FLAGS)

install: release
	mkdir -p "$(BINDIR)"
	BIN_DIR=`swift build -c release $(SWIFT_BUILD_FLAGS) --show-bin-path` && cp "$$BIN_DIR/grab-select" "$(DEST)"
	@if [ "$(SIGN_IDENTITY)" = "-" ]; then \
		codesign --force --sign - "$(DEST)" || { rm -f "$(DEST)"; exit 1; }; \
		echo "grab-select: installed to $(DEST) (ad-hoc signed; grant Accessibility again after rebuilds)" >&2; \
	else \
		codesign --force --options runtime --timestamp --sign "$(SIGN_IDENTITY)" "$(DEST)" || { rm -f "$(DEST)"; exit 1; }; \
		codesign --verify --strict --verbose=2 "$(DEST)" || { rm -f "$(DEST)"; exit 1; }; \
		echo "grab-select: installed to $(DEST) (signed with $(SIGN_IDENTITY))" >&2; \
	fi

# Build, Developer ID sign, notarize, and package a universal macOS release tarball in dist/.
# Requires SIGN_IDENTITY and NOTARY_PROFILE in the environment.
dist:
	./scripts/release.sh

clean:
	swift package clean
	rm -rf dist
