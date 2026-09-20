# Glyph Overflow — macOS screensaver and ambient display
#
# A fork of the faithful Matrix digital rain port, with features of its own.
#
#   make            build the .saver bundle (arm64, this Mac)
#   make install    build, install to ~/Library/Screen Savers, reload
#   make preview    build + run the standalone preview app (fast iteration)
#   make clean      delete build output
#
#   make release              both bundles, zipped, arm64
#   make release-universal    the same for Apple Silicon and Intel together
#
# No Xcode project needed — this drives swiftc and the Metal compiler directly.

NAME      := GlyphOverflow
# The user-facing name has a space; make would split that into two targets, so
# the build path stays space-free and the pretty name is applied on the way out.
# Same approach as APPNAME below.
SAVERNAME := Glyph Overflow
# The oldest macOS this is allowed to claim.
#
# 14.0 was inherited from the start of the port and never examined. The
# compiler is the one that actually knows: typechecking every source file at
# descending targets, the first thing to break is GlyphSetWindow's open panel
# at 10.15 — `allowedContentTypes` and `UTType.image` are macOS 11. Everything
# else in here is older than that, so 11.0 is the floor the code really has.
#
# This is a claim, not a measurement. Nothing below the machine it is built on
# has ever been run; see the note in README.md, which says so plainly rather
# than implying a test that never happened.
DEPLOY    := 11.0
BUILD     := build
BUNDLE    := $(BUILD)/$(NAME).saver
INSTALLDIR := $(HOME)/Library/Screen Savers

# The version, and the one file that makes it visible to make.
#
# A version number is not a file, so `make` cannot see it change: bump this,
# run `make release`, and any bundle whose *sources* are untouched is packaged
# again with the number it was stamped with last time. That shipped once — a
# 0.58.0 archive with a 0.57.0 app inside it — because the app happened to be
# built already and the saver did not. The stamp's name carries the version,
# so a bump means a file that does not exist yet, which rebuilds both bundles.
VERSION := 1.0.0
VERSION_STAMP := $(BUILD)/.version-$(VERSION)

SWIFT_SRC  := $(shell find Sources -name '*.swift')
METAL_SRC  := $(wildcard Shaders/*.metal)
AIR        := $(patsubst Shaders/%.metal,$(BUILD)/air/%.air,$(METAL_SRC))

# Which architectures the bundles are built for.
#
# Day to day this is an arm64 project: `make`, `make install`, `make preview`
# and every test build one slice, because that is the Mac they run on, and
# building two of everything for a machine that can only use one is a minute
# of waiting for nothing. A download someone else opens is a different matter
# — an Intel Mac should get something that runs — so `make release-universal`
# sets this to both and the slices are joined with lipo.
#
# swiftc emits one architecture at a time, hence the loop in each recipe. The
# metallib is not in it: Metal ships AIR rather than machine code, so one
# build of the shaders serves both. Signing happens after the join, because a
# signature covers the binary it was made for — sign first and lipo hands you
# an unsigned fat file.
ARCHS ?= arm64

FRAMEWORKS := -framework ScreenSaver -framework AppKit -framework Metal -framework QuartzCore
SWIFTFLAGS := -swift-version 5 -module-name $(NAME) -O $(FRAMEWORKS)

.PHONY: all install preview preview-capture settings fullscreen app run-app release release-universal test test-config test-settings test-atlas test-glyphs test-gridtext test-render test-install clean uninstall blue-noise saver-thumbnail app-icon

all: $(BUNDLE)

# ---- shaders -----------------------------------------------------------
# Compiled ahead of time, so shader mistakes are caught by `make`
# with real error messages instead of failing silently at runtime.

$(BUILD)/air/%.air: Shaders/%.metal
	@mkdir -p $(BUILD)/air
# metal3.0 would need macOS 13 to load, which would put the floor above what
# the Swift code needs. The shader uses nothing newer than 2.3 — it compiles
# clean there — so the standard follows DEPLOY down rather than holding it up.
	xcrun -sdk macosx metal -O -std=macos-metal2.3 -c $< -o $@

$(BUILD)/default.metallib: $(AIR)
	@mkdir -p $(BUILD)
	xcrun -sdk macosx metallib $(AIR) -o $@

$(VERSION_STAMP):
	@mkdir -p $(BUILD)
	@rm -f $(BUILD)/.version-*
	@touch $@

# The version lives in VERSION above and nowhere else. Both Info.plists ship
# 0.0.0 as an obvious placeholder and are stamped on the way into the bundle:
# they used to carry a literal 0.10.0, which is what the Screen Saver list and
# the Finder went on showing however far the project moved. Stamped before
# codesign, because the signature covers the plist.
STAMP = /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $(VERSION)" \
                                -c "Set :CFBundleVersion $(VERSION)"

# ---- screensaver bundle ------------------------------------------------

$(BUNDLE): $(SWIFT_SRC) Resources/Info.plist $(BUILD)/default.metallib $(VERSION_STAMP)
	@mkdir -p $(BUNDLE)/Contents/MacOS $(BUNDLE)/Contents/Resources
	@rm -rf $(BUILD)/slices/saver
	@for arch in $(ARCHS); do \
		mkdir -p $(BUILD)/slices/saver/$$arch; \
		echo "  compiling $$arch"; \
		swiftc $(SWIFTFLAGS) -emit-library -Xlinker -bundle \
			-target $$arch-apple-macos$(DEPLOY) $(SWIFT_SRC) \
			-o $(BUILD)/slices/saver/$$arch/$(NAME) || exit 1; \
	done
	@lipo -create $(foreach a,$(ARCHS),$(BUILD)/slices/saver/$(a)/$(NAME)) \
		-output $(BUNDLE)/Contents/MacOS/$(NAME)
	cp Resources/Info.plist $(BUNDLE)/Contents/Info.plist
	$(STAMP) $(BUNDLE)/Contents/Info.plist
	cp $(BUILD)/default.metallib $(BUNDLE)/Contents/Resources/
	rm -rf $(BUNDLE)/Contents/Resources/fonts $(BUNDLE)/Contents/Resources/textures
	cp -R Resources/fonts Resources/textures $(BUNDLE)/Contents/Resources/
	@# MIT asks that the notice travel with the software, not merely with the
	@# download — so it goes inside the bundle. Copy the .saver out of the zip
	@# and hand it to someone and the licence is still in it. Before codesign,
	@# because the signature covers Resources.
	cp LICENSE $(BUNDLE)/Contents/Resources/
	@# The tile System Settings shows in its screen-saver list. Apple's own
	@# Random.saver carries exactly these two files at exactly these sizes and
	@# declares nothing in its Info.plist, so this is the whole convention —
	@# CFBundleIconFile does nothing for a .saver, which was tried first.
	cp Resources/thumbnail.png Resources/thumbnail@2x.png $(BUNDLE)/Contents/Resources/
	codesign --force --sign - $(BUNDLE)
	@echo "built $(BUNDLE)"

install: $(BUNDLE)
	@mkdir -p "$(INSTALLDIR)"
	rm -rf "$(INSTALLDIR)/$(SAVERNAME).saver" "$(INSTALLDIR)/$(NAME).saver"
	cp -R $(BUNDLE) "$(INSTALLDIR)/$(SAVERNAME).saver"
	@killall legacyScreenSaver 2>/dev/null || true
	@killall ScreenSaverEngine 2>/dev/null || true
	@echo "installed to $(INSTALLDIR)/$(SAVERNAME).saver"
	@echo "open System Settings > Screen Saver and pick \"$(SAVERNAME)\""

# ---- preview harness ---------------------------------------------------
# Runs the exact same view in a normal window. The screensaver sandbox is
# awkward to debug in (no stdout, buggy preview on Tahoe), so day-to-day
# work happens here and we only install to verify.

$(BUILD)/preview: $(SWIFT_SRC) Preview/main.swift $(BUILD)/default.metallib
	@mkdir -p $(BUILD)
	swiftc $(SWIFTFLAGS) -target arm64-apple-macos$(DEPLOY) \
		$(SWIFT_SRC) Preview/main.swift -o $@

preview: $(BUILD)/preview
	GLYPH_METALLIB="$(PWD)/$(BUILD)/default.metallib" GLYPH_RESOURCES="$(PWD)/Resources" $(BUILD)/preview

# Headless single-frame capture. Deterministic (TIME is passed to the shader
# rather than read from the clock), so frames can be diffed between runs and
# compared against the web original.
#   make preview-capture OUT=/tmp/frame.png TIME=2.0 SIZE=1280x800
OUT  ?= $(BUILD)/frame.png
TIME ?= 2.0
SIZE ?= 1280x800

preview-capture: $(BUILD)/preview
	GLYPH_METALLIB="$(PWD)/$(BUILD)/default.metallib" GLYPH_RESOURCES="$(PWD)/Resources" \
		$(BUILD)/preview --capture "$(OUT)" --time $(TIME) --size $(SIZE)

uninstall:
	rm -rf "$(INSTALLDIR)/$(SAVERNAME).saver" "$(INSTALLDIR)/$(NAME).saver"
	@killall legacyScreenSaver 2>/dev/null || true

clean:
	rm -rf $(BUILD)

# ---- tests -------------------------------------------------------------
# Parity check: runs Rezmason's original config.js in JavaScriptCore and
# diffs it against our Swift port across a spread of parameter sets.

CONFIG_SRC := $(shell find Sources/Config -name '*.swift')

$(BUILD)/test-config: $(CONFIG_SRC) Tests/ConfigParity/main.swift
	@mkdir -p $(BUILD)
	swiftc -swift-version 5 -O -framework JavaScriptCore \
		-target arm64-apple-macos$(DEPLOY) \
		$(CONFIG_SRC) Tests/ConfigParity/main.swift -o $@

# The clock's own alphabet, cut out of the matrix code's. Not part of a normal
# build — the atlas is committed — but kept so the derivation is reproducible
# rather than a mystery PNG.
clock-glyphs:
	@mkdir -p $(BUILD)
	swiftc -swift-version 5 -O -framework AppKit \
		-target arm64-apple-macos$(DEPLOY) \
		Tools/ClockGlyphs/main.swift -o $(BUILD)/clock-glyphs
	@$(BUILD)/clock-glyphs Resources/fonts/matrixcode_msdf.png Resources/fonts
	@rm -f Resources/fonts/clockcode-preview.png Resources/fonts/clock-colon-msdf.png
	@echo "wrote Resources/fonts/clockcode_msdf.png"

# The app's icon, cut from a frame of the rain and given Apple's shape.
#
# The source frame is committed beside the icns so the icon can be remade
# rather than only replaced — same reason the clock's alphabet keeps its
# derivation. IconMaker draws the squircle (a superellipse, not a rounded
# rectangle, which is the difference between sitting right in the Dock and
# not), the cast shadow, the lit top edge and the specular off the corner.
app-icon:
	@mkdir -p $(BUILD)
	swiftc -swift-version 5 -O -framework AppKit \
		-target arm64-apple-macos$(DEPLOY) \
		Tools/IconMaker/main.swift -o $(BUILD)/iconmaker
	@rm -rf $(BUILD)/AppIcon.iconset
	@$(BUILD)/iconmaker --iconset Resources/app/AppIcon-source.jpg $(BUILD)/AppIcon.iconset
	@iconutil -c icns $(BUILD)/AppIcon.iconset -o Resources/app/AppIcon.icns
	@echo "wrote Resources/app/AppIcon.icns"

# The screen-saver list's thumbnail, cut from a frame of the rain itself.
# Committed like the clock's alphabet and the blue noise, and regenerated the
# same way: 90x58 and 180x116, the sizes Apple's own savers ship.
#
# The frame is the intro sweep a few seconds in — a handful of columns falling
# into black, which is what still reads as rain at ninety pixels wide. A full
# screen of glyphs at that size is a green smudge.
saver-thumbnail: $(BUILD)/preview
	@GLYPH_METALLIB="$(PWD)/$(BUILD)/default.metallib" GLYPH_RESOURCES="$(PWD)/Resources" \
	 GLYPH_SETTINGS_STORE="$(PWD)/$(BUILD)/thumbnail-store.plist" \
	 GLYPH_CONFIG="version=classic&skipIntro=false&numColumns=22&fallSpeed=0.3&bloomStrength=1.25&crt=true&crtStrength=1&crtCurvature=0.10&crtBezel=1&crtScanlineStrength=0.45&crtMask=dot&crtMaskPitch=4&crtVignette=0.5" \
		$(BUILD)/preview --capture $(BUILD)/thumbnail-source.png --time 4.0 --size 1440x928
	@sips -z 58 90 $(BUILD)/thumbnail-source.png --out Resources/thumbnail.png >/dev/null
	@sips -z 116 180 $(BUILD)/thumbnail-source.png --out Resources/thumbnail@2x.png >/dev/null
	@echo "wrote Resources/thumbnail.png and thumbnail@2x.png"

# The tile the static is made of. Committed like the clock's alphabet, and for
# the same reason: it is derived, not drawn, and the derivation should be here.
blue-noise:
	@mkdir -p $(BUILD)
	swiftc -swift-version 5 -O \
		-target arm64-apple-macos$(DEPLOY) \
		Tools/BlueNoise/main.swift -o $(BUILD)/blue-noise
	@$(BUILD)/blue-noise Resources/textures/bluenoise64.png

test-config: $(BUILD)/test-config
	@$(BUILD)/test-config

test: test-config test-settings test-atlas test-glyphs test-gridtext test-render

# Glyph sets generated from an installed font. Checks the distance fields
# against CoreText's own rasterisation of the same outlines, supersampled, so
# ground truth comes from the system rather than from the code under test.
GLYPHSET_SRC := $(shell find Sources/GlyphSet -name '*.swift')

# Config and Settings come along because a generated glyph set describes itself
# with a FontDefinition and caches beside the settings file.
$(BUILD)/test-glyphs: $(GLYPHSET_SRC) $(CONFIG_SRC) Sources/Settings.swift \
                      Tests/GlyphSet/main.swift
	@mkdir -p $(BUILD)
	swiftc -swift-version 5 -O -framework AppKit \
		-target arm64-apple-macos$(DEPLOY) \
		$(GLYPHSET_SRC) $(CONFIG_SRC) Sources/Settings.swift \
		Tests/GlyphSet/main.swift -o $@

test-glyphs: $(BUILD)/test-glyphs
	@GLYPH_ATLAS_OUT="$(PWD)/$(BUILD)/sample-atlas.png" \
	 GLYPH_SETTINGS_STORE="$(PWD)/$(BUILD)/test-glyphs-store.plist" $(BUILD)/test-glyphs

# Words and a clock written into the rain's grid. The clock is driven from a
# fixed date rather than the system's, so what it says can be checked.
GRIDTEXT_SRC := $(shell find Sources/GridText -name '*.swift')

$(BUILD)/test-gridtext: $(GRIDTEXT_SRC) $(GLYPHSET_SRC) $(CONFIG_SRC) Sources/Settings.swift \
                        Tests/GridText/main.swift
	@mkdir -p $(BUILD)
	swiftc -swift-version 5 -O -framework AppKit \
		-target arm64-apple-macos$(DEPLOY) \
		$(GRIDTEXT_SRC) $(GLYPHSET_SRC) $(CONFIG_SRC) Sources/Settings.swift \
		Tests/GridText/main.swift -o $@

test-gridtext: $(BUILD)/test-gridtext
	@GLYPH_SETTINGS_STORE="$(PWD)/$(BUILD)/test-gridtext-store.plist" \
		GLYPH_RESOURCES="$(PWD)/Resources" $(BUILD)/test-gridtext

# Settings panel: driven through NSControl target/action, the same path a real
# click takes. Rendering the panel to an image does not work headlessly, so
# these check behaviour and layout geometry instead.

PANEL_SRC := $(shell find Sources -name '*.swift')

$(BUILD)/test-settings: $(PANEL_SRC) Tests/SettingsPanel/main.swift $(BUILD)/default.metallib
	@mkdir -p $(BUILD)
	swiftc -swift-version 5 -O $(FRAMEWORKS) \
		-target arm64-apple-macos$(DEPLOY) \
		$(PANEL_SRC) Tests/SettingsPanel/main.swift -o $@

# The resource paths matter here: the panel embeds a live preview, so without
# them the preview fails to load its atlas and the test would pass while the
# most visible part of the panel was broken.
# GLYPH_SETTINGS_STORE is essential, not tidiness: these tests write settings
# and clear them at teardown, so without it a test run wipes the real saved
# configuration. It did once.
test-settings: $(BUILD)/test-settings
	@rm -f $(BUILD)/test-settings-store.plist
	@GLYPH_METALLIB="$(PWD)/$(BUILD)/default.metallib" GLYPH_RESOURCES="$(PWD)/Resources" \
	 GLYPH_SETTINGS_STORE="$(PWD)/$(BUILD)/test-settings-store.plist" \
		$(BUILD)/test-settings

settings: $(BUILD)/preview
	GLYPH_METALLIB="$(PWD)/$(BUILD)/default.metallib" GLYPH_RESOURCES="$(PWD)/Resources" \
		$(BUILD)/preview --settings

# Run the effect full screen at the current settings — for checking a config
# at real size, or just using it as an ambient display. Any key or click exits.
#   make fullscreen            the screen under the pointer
#   make fullscreen ALL=1      every display
ALL ?=
fullscreen: $(BUILD)/preview
	GLYPH_METALLIB="$(PWD)/$(BUILD)/default.metallib" GLYPH_RESOURCES="$(PWD)/Resources" \
		$(BUILD)/preview --fullscreen $(if $(ALL),--all-screens,)

# Install check: loads the bundle from ~/Library/Screen Savers the way macOS
# does. Separate from the other tests, which all run against source — a bundle
# can build cleanly and still fail to load if the plist and binary disagree
# about the principal class.
$(BUILD)/test-install: Tests/InstallCheck/main.swift
	@mkdir -p $(BUILD)
	swiftc -swift-version 5 -O -framework AppKit -framework ScreenSaver \
		-target arm64-apple-macos$(DEPLOY) \
		Tests/InstallCheck/main.swift -o $@

test-install: $(BUILD)/test-install
	@GLYPH_SETTINGS_STORE="$(PWD)/$(BUILD)/test-install-store.plist" $(BUILD)/test-install

# Atlas audit: re-derives each font's blank cells from the artwork and checks
# them against Fonts.blankGlyphIndices, which the renderer uses to skip them.
$(BUILD)/test-atlas: $(CONFIG_SRC) Tests/AtlasAudit/main.swift
	@mkdir -p $(BUILD)
	swiftc -swift-version 5 -O -framework AppKit \
		-target arm64-apple-macos$(DEPLOY) \
		$(CONFIG_SRC) Tests/AtlasAudit/main.swift -o $@

test-atlas: $(BUILD)/test-atlas
	@GLYPH_RESOURCES="$(PWD)/Resources" $(BUILD)/test-atlas

# ---- standalone app ----------------------------------------------------
# Same renderer, same settings, different container.
#
# Built for whatever ARCHS says, which is arm64 unless a release asks for both.
# This comment once claimed the app was universal when nothing here built it
# that way; a comment describing a build nobody performs was read back as fact
# more than once, so: `lipo -archs` on the binary is the answer, not this line.

# The user-facing name has spaces; make cannot have spaces in a target, or it
# splits them into three targets and builds everything three times. So the
# build path is space-free and the pretty name is applied when packaging.
APPNAME := Glyph Overflow
APP     := $(BUILD)/GlyphOverflow.app
APPEXEC := GlyphOverflow

$(APP): $(SWIFT_SRC) App/main.swift Resources/app/Info.plist $(BUILD)/default.metallib \
       $(VERSION_STAMP)
	@rm -rf "$(APP)"
	@mkdir -p "$(APP)/Contents/MacOS" "$(APP)/Contents/Resources"
	@rm -rf $(BUILD)/slices/app
	@for arch in $(ARCHS); do \
		mkdir -p $(BUILD)/slices/app/$$arch; \
		echo "  compiling $$arch"; \
		swiftc $(SWIFTFLAGS) -target $$arch-apple-macos$(DEPLOY) \
			$(SWIFT_SRC) App/main.swift \
			-o $(BUILD)/slices/app/$$arch/$(APPEXEC) || exit 1; \
	done
	@lipo -create $(foreach a,$(ARCHS),$(BUILD)/slices/app/$(a)/$(APPEXEC)) \
		-output "$(APP)/Contents/MacOS/$(APPEXEC)"
	cp Resources/app/Info.plist "$(APP)/Contents/Info.plist"
	$(STAMP) "$(APP)/Contents/Info.plist"
	cp Resources/app/AppIcon.icns "$(APP)/Contents/Resources/"
	cp $(BUILD)/default.metallib "$(APP)/Contents/Resources/"
	cp -R Resources/fonts Resources/textures "$(APP)/Contents/Resources/"
	cp LICENSE "$(APP)/Contents/Resources/"
	codesign --force --sign - "$(APP)"
	@echo "built $(APP)"

app: $(APP)

run-app: $(APP)
	open "$(APP)"

# ---- release -----------------------------------------------------------
# Both bundles plus install notes, zipped for handing to someone.

# Named so two archives can sit side by side on a download page and say which
# is which. `make release` leaves it empty — that one is the arm64 build this
# Mac makes anyway.
RELEASE_SUFFIX :=
RELEASE := $(BUILD)/GlyphOverflow-$(VERSION)$(RELEASE_SUFFIX)

# Never cleaned. Every release build is copied here so previous versions stay
# available to compare against or fall back to.
ARCHIVE := releases

# Both architectures, for handing to strangers. Rebuilt from scratch rather
# than added to: make has no way of knowing that the bundle on disk was built
# for one architecture and is now being asked for two — the sources have not
# changed, so it would call it up to date and package an arm64-only build
# under a name promising otherwise.
release-universal:
	@rm -rf $(BUNDLE) "$(APP)"
	@$(MAKE) ARCHS="arm64 x86_64" RELEASE_SUFFIX=-universal release
	@rm -rf $(BUNDLE) "$(APP)"
	@echo ""
	@echo "note: build/ now holds no bundles — the next plain make builds arm64 again"

release: $(BUNDLE) $(APP)
	@rm -rf "$(RELEASE)" "$(RELEASE).zip"
	@mkdir -p "$(RELEASE)"
	cp -R $(BUNDLE) "$(RELEASE)/$(SAVERNAME).saver"
	cp -R "$(APP)" "$(RELEASE)/$(APPNAME).app"
	cp INSTALL.md LICENSE "$(RELEASE)/"
	@# Belt and braces: the stamp above should make this impossible, and an
	@# archive whose two halves disagree about what they are is worth failing
	@# the build over rather than discovering after it is handed to someone.
	@saver=$$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" \
		"$(RELEASE)/$(SAVERNAME).saver/Contents/Info.plist"); \
	 app=$$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" \
		"$(RELEASE)/$(APPNAME).app/Contents/Info.plist"); \
	 if [ "$$saver" != "$(VERSION)" ] || [ "$$app" != "$(VERSION)" ]; then \
		echo "version mismatch: saver $$saver, app $$app, expected $(VERSION)"; \
		exit 1; \
	 fi
	@# ditto preserves the bundles' signatures and resource forks; plain zip does not.
	ditto -c -k --sequesterRsrc --keepParent "$(RELEASE)" "$(RELEASE).zip"
	@# Keep every build. `make clean` wipes build/, so archived copies live
	@# outside it — old versions stay around to go back to and compare against.
	@mkdir -p $(ARCHIVE)
	@cp "$(RELEASE).zip" "$(ARCHIVE)/"
	@rm -rf "$(ARCHIVE)/$(NAME)-$(VERSION).app" 2>/dev/null || true
	@cp -R "$(APP)" "$(ARCHIVE)/$(APPNAME) $(VERSION).app"
	@echo ""
	@echo "release ready:"
	@echo "  $(RELEASE).zip"
	@du -h "$(RELEASE).zip" | cut -f1 | sed 's/^/  size: /'
	@echo "  archived to $(ARCHIVE)/"
	@echo ""
	@echo "kept builds:"
	@ls -1 $(ARCHIVE)/*.zip 2>/dev/null | sed 's|^|  |'

# Render smoke test: draws every version and several awkward configurations
# offscreen and checks the pixels are plausible — not all black, not blown out.
$(BUILD)/test-render: $(SWIFT_SRC) Tests/RenderSmoke/main.swift $(BUILD)/default.metallib
	@mkdir -p $(BUILD)
	swiftc $(SWIFTFLAGS) -target arm64-apple-macos$(DEPLOY) \
		$(SWIFT_SRC) Tests/RenderSmoke/main.swift -o $@

# GLYPH_SETTINGS_STORE again: generated glyph atlases are cached beside the
# settings file, and a test run has no business writing into the real one.
test-render: $(BUILD)/test-render
	@GLYPH_METALLIB="$(PWD)/$(BUILD)/default.metallib" GLYPH_RESOURCES="$(PWD)/Resources" \
	 GLYPH_SETTINGS_STORE="$(PWD)/$(BUILD)/test-render-store.plist" \
		$(BUILD)/test-render
