PLUGIN_NAME := book-imagine.koplugin
PLUGIN_DIR  := plugin/$(PLUGIN_NAME)
PLUGIN_SRC  := $(wildcard $(PLUGIN_DIR)/*.lua)
KO_PLUGINS  := $(CURDIR)/koreader/plugins
SERVER      ?= http://127.0.0.1:11234
MOCK_PORT   ?= 11299
DIST        := dist

# kodev needs bash >= 4 and GNU tools ahead of the BSD ones (koreader doc/Building.md §macOS)
BREW        := $(shell brew --prefix 2>/dev/null)
KO_PATH     := $(BREW)/bin:$(BREW)/opt/findutils/libexec/gnubin:$(BREW)/opt/gnu-getopt/bin:$(BREW)/opt/make/libexec/gnubin:$(BREW)/opt/util-linux/bin:$(PATH)
KO_DEPS     := autoconf automake bash binutils cmake coreutils findutils gettext gnu-getopt \
               libtool make meson nasm ninja pkgconf sdl3 util-linux

.DEFAULT_GOAL := help
.PHONY: help build test spec lint selftest dev link unlink mock health package clean ko-deps ko-build

help: ## Show this help
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z_-]+:.*## / {printf "  \033[36m%-10s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

test: ## Run all checks (same as scripts/test.sh)
	bash scripts/test.sh

spec: ## Run the Lua unit specs only
	lua test/run.lua

lint: ## Syntax-check every plugin file with luac -p
	@for f in $(PLUGIN_SRC); do luac -p "$$f" || exit 1; done
	@echo "luac: $(words $(PLUGIN_SRC)) files OK"

selftest: ## Exercise the mock mlx-serve server
	python3 scripts/mock_server.py --selftest

build: ko-build link ## Build the emulator and link the plugin into it

dev: ## Link the plugin and start the KOReader emulator
	PATH="$(KO_PATH)" BOOK_IMAGINE_SERVER=$(SERVER) bash scripts/dev.sh

ko-deps: ## Install KOReader build deps with Homebrew (once)
	brew install $(KO_DEPS)

ko-build: ## Build the KOReader SDL emulator in ./koreader (once)
	git -C koreader submodule update --init --recursive
	cd koreader && PATH="$(KO_PATH)" ./kodev build

link: ## Symlink the plugin into koreader/plugins (where the emulator looks)
	mkdir -p "$(KO_PLUGINS)"
	ln -sfn "$(CURDIR)/$(PLUGIN_DIR)" "$(KO_PLUGINS)/$(PLUGIN_NAME)"

unlink: ## Remove the plugin symlink from koreader/plugins
	@if [ -L "$(KO_PLUGINS)/$(PLUGIN_NAME)" ]; then rm "$(KO_PLUGINS)/$(PLUGIN_NAME)"; fi

mock: ## Run the mock mlx-serve server (MOCK_PORT=11299)
	python3 scripts/mock_server.py --port $(MOCK_PORT)

health: ## Check that mlx-serve is reachable (SERVER=...)
	curl -fsS -m 3 "$(SERVER)/health" && echo

package: lint ## Zip the plugin into dist/ for copying to a device
	mkdir -p $(DIST)
	rm -f $(DIST)/$(PLUGIN_NAME).zip
	cd plugin && zip -qr ../$(DIST)/$(PLUGIN_NAME).zip $(PLUGIN_NAME) -x '*.DS_Store'
	@echo "$(DIST)/$(PLUGIN_NAME).zip"

clean: ## Remove build output
	rm -rf $(DIST)
