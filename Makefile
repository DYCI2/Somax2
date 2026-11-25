# HOW TO BUILD (macOS, Apple Silicon). See BUILDING.md for details and first-time setup.
#
# First, install uv if needed:
#     command -v uv || brew install uv
#
# Then either A) build and sign locally:
#     make build-venv
#     make pyinstaller
#     make notarize
#     make max-package
#
# or B) build with the GitHub action "Build somax_server", download the app to dist/ (see BUILDING.md) and then:
#     make codesignature
#     make notarize
#     make max-package

PY_LIB_PATH = python/somax
MAX_LIB_PATH = max/somax

# The macOS build uses a uv-managed python, which targets macOS 11.0 regardless of # the macOS version it's built on. 
# 12.3 is the lowest possible target: scipy's arm64 wheels are tagged as 12.0, but their binaries require 12.3.
PYTHON_VERSION = 3.12
MACOS_DEPLOYMENT_TARGET = 12.3
UV_PLATFORM = aarch64-apple-darwin
BUILD_VENV = .venv-build
PYINSTALLER_REQUIREMENTS_IN = $(PY_LIB_PATH)/requirements-pyinstaller.in
PYINSTALLER_REQUIREMENTS = $(PY_LIB_PATH)/requirements-pyinstaller.txt

PYINSTALLER_PATH = $(BUILD_VENV)/bin/pyinstaller
PYINSTALLER_TARGET = $(PY_LIB_PATH)/somax_server.py
PYINSTALLER_TARGET_NAME = somax_server
SERVER_APP = dist/$(PYINSTALLER_TARGET_NAME).app

CODESIGN_IDENTITY = Developer ID Application: INST RECHER COORD ACOUST MUSICALE
ENTITLEMENTS = codesign/somax.entitlements
# Pass `CODESIGN_FLAGS=` for ad-hoc signing
CODESIGN_FLAGS = --codesign-identity="$(CODESIGN_IDENTITY)" \
	--osx-entitlements-file="$(ENTITLEMENTS)"

VERSION = $$(python3 $(CURDIR)/python/somax/somax/utils/get_version.py)

MAX_BUILD_PARENT_FOLDER = build/somax
MAX_DIR = Somax-$(VERSION)
MAX_BUILD_PATH = $(MAX_BUILD_PARENT_FOLDER)/$(MAX_DIR)
DMG_NAME = $(MAX_DIR)-macos-arm64
DMG_PATH = dist/$(DMG_NAME).dmg
APP_PATH = dist/$(DMG_NAME).app

WIN_PKG_ZIP = $(MAX_DIR)-win64.zip



build-venv:
	@echo "\033[1m####### Creating build environment (python $(PYTHON_VERSION), macOS $(MACOS_DEPLOYMENT_TARGET)+) ########\033[0m"
	uv venv --clear --managed-python --python $(PYTHON_VERSION) $(BUILD_VENV)
	MACOSX_DEPLOYMENT_TARGET=$(MACOS_DEPLOYMENT_TARGET) VIRTUAL_ENV=$(BUILD_VENV) uv pip sync \
		--python-platform $(UV_PLATFORM) \
		--only-binary :all: \
		$(PYINSTALLER_REQUIREMENTS)

# Only needed when updating dependencies: re-resolves $(PYINSTALLER_REQUIREMENTS) from requirements.txt
lock-requirements:
	MACOSX_DEPLOYMENT_TARGET=$(MACOS_DEPLOYMENT_TARGET) uv pip compile \
		--python-version $(PYTHON_VERSION) \
		--python-platform $(UV_PLATFORM) \
		--only-binary :all: \
		--no-header \
		--no-annotate \
		$(PYINSTALLER_REQUIREMENTS_IN) \
		-o $(PYINSTALLER_REQUIREMENTS)

pyinstaller:
	@echo "\033[1m####### Building server binary with pyinstaller ########\033[0m"
	$(PYINSTALLER_PATH) $(PYINSTALLER_TARGET) \
		--clean \
		--noconfirm \
		--onedir \
		--noconsole \
		--target-arch arm64 \
		--name $(PYINSTALLER_TARGET_NAME) \
		--exclude-module matplotlib \
		--exclude-module PyQt5 \
		--hidden-import="sklearn.utils._weight_vector" \
		--hidden-import="sklearn.neighbors._quad_tree" \
		--hidden-import="sklearn.utils._typedefs" \
		--hidden-import="sklearn.neighbors._ball_tree" \
		--hidden-import="sklearn.neighbors._partition_nodes" \
		--add-data="$(PY_LIB_PATH)/somax/classification/tables:somax/classification/tables" \
		--add-data="$(PY_LIB_PATH)/somax/log:somax/log" \
		--hidden-import="cmath" \
		--collect-data="librosa" \
		$(CODESIGN_FLAGS)

# Only needed for an app built by the GitHub action, as `make pyinstaller` already signs the app.
# Signs the same way as pyinstaller: all nested binaries first, then the app itself, which alone gets the entitlements.
# (Not using `codesign --deep` for this, as it doesn't find all binaries and gives all of them the same options)
codesignature:
	@echo "\033[1m####### Codesigning $(SERVER_APP) ########\033[0m"
	@test -d "$(SERVER_APP)" || { echo "$(SERVER_APP) not found, see BUILDING.md for how to download it"; exit 1; }
	@find "$(SERVER_APP)" -type f ! -path "$(SERVER_APP)/Contents/MacOS/$(PYINSTALLER_TARGET_NAME)" | while IFS= read -r f; do \
		if file -b "$$f" | grep -q "Mach-O"; then \
			codesign --force --timestamp --options runtime --sign "$(CODESIGN_IDENTITY)" "$$f" || exit 1; \
		fi; \
	done
	codesign --force --timestamp --options runtime --sign "$(CODESIGN_IDENTITY)" \
		--entitlements "$(ENTITLEMENTS)" "$(SERVER_APP)"
	codesign --verify --deep --strict "$(SERVER_APP)"

notarize:
	hdiutil create "$(DMG_PATH)" -fs HFS+ -srcfolder dist/somax_server.app -ov
	xcrun notarytool submit "$(DMG_PATH)" --keychain-profile "repmus" --wait
	xcrun stapler staple dist/somax_server.app

max-package: clean max-package-common
	@echo "\033[1mMAKE SURE THAT THE EXTERNAL HAS BEEN SIGNED AND NOTARIZED BEFORE CALLING THIS COMMAND!\nORDER SHOULD BE:\n    make build-venv + make pyinstaller (or download from GitHub + make codesignature)\n    make notarize \n    make max-package\nSEE BUILDING.md\033[0m"
	cp -a "dist/$(PYINSTALLER_TARGET_NAME).app" "$(MAX_BUILD_PATH)/misc/"
	create-dmg \
		--volname "$(DMG_NAME)" \
		--window-pos 200 120 \
		--window-size 800 400 \
		--icon-size 100 \
		--icon "$(MAX_DIR)" 200 190 \
		--background "media/dmg_installer_background.png" \
		"$(DMG_PATH)" \
		"$(MAX_BUILD_PARENT_FOLDER)"

pyinstaller-win:
	@echo "####### Building Windows server binary with pyinstaller. THIS SHOULD BE RUN ON WINDOWS ########"
	python3 -m PyInstaller $(PYINSTALLER_TARGET) \
    --clean \
    --noconfirm \
    --name $(PYINSTALLER_TARGET_NAME) \
    --exclude-module matplotlib \
    --exclude-module PyQt5 \
    --add-data="$(PY_LIB_PATH)/somax/classification/tables:somax/classification/tables" \
    --add-data="$(PY_LIB_PATH)/somax/log:somax/log" 

max-package-win: clean max-package-common
	@echo "\033[1m####### Building Windows Max package. THIS SHOULD BE RUN ON MACOS (and don't forget to change somax.interpreter loadmess) ########\033[0m"
	cp -a "dist/$(PYINSTALLER_TARGET_NAME)/somax_server.exe" "$(MAX_BUILD_PATH)/misc/"
	cp -a "dist/$(PYINSTALLER_TARGET_NAME)/_internal" "$(MAX_BUILD_PATH)/misc/"
	cd "$(MAX_BUILD_PARENT_FOLDER)" && zip -r "$(WIN_PKG_ZIP)" "$(MAX_DIR)"
	mv "$(MAX_BUILD_PARENT_FOLDER)/$(WIN_PKG_ZIP)" dist/


max-package-common:
	mkdir -p "$(MAX_BUILD_PARENT_FOLDER)"
	cp -r "$(MAX_LIB_PATH)" "$(MAX_BUILD_PATH)"
	# clean up local items
	rm -rf "$(MAX_BUILD_PATH)"/state/*
	cp "$(MAX_LIB_PATH)"/state/FactorySettings.json "$(MAX_BUILD_PATH)"/state
	rm -rf "$(MAX_BUILD_PATH)"/corpus/_*
	rm -rf "$(MAX_BUILD_PATH)"/corpus/*.json
	rm -rf "$(MAX_BUILD_PATH)/misc/launch_local"
	# copy relevant resources
	cp LICENSE README.md "Somax2 User's Guide.pdf" "$(MAX_BUILD_PATH)"
	cp -r templates "$(MAX_BUILD_PATH)"
	cp "$(MAX_BUILD_PATH)"/extras/somax2.overview.maxpat "$(MAX_BUILD_PATH)"/somax2.overview.maxpat

clean:
	rm -rf build
	rm -rf "$(PYINSTALLER_TARGET_NAME)".spec
	rm -rf "dist/rw.$(DMG_NAME).dmg"
	rm -rf "$(DMG_PATH)"
	rm -rf "dist/$(WIN_PKG_ZIP)"
	@echo "\033[1mNOTE: This command does not remove the dist/ folder to avoid accidental removal of the codesigned external.\nTo perform a full clean, run make clean-all\033[0m"


clean-all: clean
	rm -rf dist
	rm -rf $(BUILD_VENV)
