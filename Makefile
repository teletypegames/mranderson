# -----------------------------------------
# Makefile – TIC-80 project builder
# -----------------------------------------

PROJECT = mranderson

ORDER      = $(PROJECT).inc
OUTPUT     = $(PROJECT).lua
OUTPUT_ZIP = $(PROJECT).html.zip
OUTPUT_TIC = $(PROJECT).tic

SRC_DIR    = inc
SRC        = $(shell sed 's|^|$(SRC_DIR)/|' $(ORDER))

ASSETS_LUA = inc/meta/meta.assets.lua

GAME_LANG ?= lua

WEB_DIR    = dist/web

LINT_TMP_LUA  := /tmp/_lint_combined.lua
LINT_TMP_MAP   := /tmp/_lint_map.txt

all: build

build: $(OUTPUT)

$(OUTPUT): $(SRC) $(ORDER)
	@rm -f $(OUTPUT)
	@while read f; do \
		cat "$(SRC_DIR)/$$f" >> $(OUTPUT); \
		echo "" >> $(OUTPUT); \
	done < $(ORDER)

run: build
	tic80 --fs=. $(OUTPUT)

# the lint when luacheck is installed (the CI's tic80 image has none: the
# pipeline's own lint step runs it), else the cartridge build
check: build
	@if command -v luacheck >/dev/null 2>&1; then $(MAKE) lint; else echo "==> luacheck is not installed: lint skipped"; fi

# the HTML export (TIC-80 with its web player) unpacked into dist/web
web: build
	@mkdir -p $(WEB_DIR)
	tic80 --cli --skip --fs=. --cmd="load $(OUTPUT) & export html $(PROJECT)-web.html & exit"
	unzip -o $(PROJECT)-web.html.zip -d $(WEB_DIR)
	rm -f $(PROJECT)-web.html.zip

export: build
	@if [ -z "$(VERSION)" ]; then \
		echo "ERROR: VERSION not set!"; \
		exit 1; \
	fi
	@echo "==> Exporting HTML for version $(VERSION)"
	@tic80 --cli --skip --fs=. \
		--cmd="load $(OUTPUT) & save $(PROJECT)-$(VERSION) & export html $(PROJECT)-$(VERSION).html & exit"
	@echo "==> Creating versioned files"
	@if [ -f "$(PROJECT)-$(VERSION).tic" ]; then \
		cp $(PROJECT)-$(VERSION).tic $(PROJECT).tic; \
	fi
	@if [ -f "$(PROJECT)-$(VERSION).html.zip" ]; then \
		cp $(PROJECT)-$(VERSION).html.zip $(PROJECT).html.zip; \
	fi
	@echo "==> Generated files:"
	@ls -lh $(PROJECT)-$(VERSION).* $(PROJECT).tic $(PROJECT).html.zip 2>/dev/null || true

# -----------------------------------------
# Native binaries — self-contained TIC-80 players with the cart baked in.
# The player templates are downloaded from tic80.com at export time, so
# this target needs network access. All upstream players are x86-64.
# -----------------------------------------

BINARY_SLUGS = win-x64 linux-x64 mac-x64

# $(1) slug, $(2) exported file, $(3) file name inside the package
# (unixos zip őrzi a végrehajtási bitet)
define f_pack_binary
	set -e; \
	PKG_DIR="$(PROJECT)-$(VERSION)-$(1)"; \
	rm -rf "$$PKG_DIR" "$$PKG_DIR.zip"; \
	mkdir -p "$$PKG_DIR"; \
	mv "$(2)" "$$PKG_DIR/$(3)"; \
	chmod +x "$$PKG_DIR/$(3)"; \
	zip -r "$$PKG_DIR.zip" "$$PKG_DIR" >/dev/null; \
	rm -rf "$$PKG_DIR"; \
	echo "==> $$PKG_DIR.zip kesz"
endef

binaries: build
	@if [ -z "$(VERSION)" ]; then \
		echo "ERROR: VERSION not set!"; \
		exit 1; \
	fi
	@echo "==> Exporting native players for version $(VERSION)"
	@tic80 --cli --skip --fs=. \
		--cmd="load $(OUTPUT) & export win $(PROJECT)-win & export linux $(PROJECT)-linux & export mac $(PROJECT)-mac & exit"
	@$(call f_pack_binary,win-x64,$(PROJECT)-win.exe,$(PROJECT).exe)
	@$(call f_pack_binary,linux-x64,$(PROJECT)-linux,$(PROJECT))
	@$(call f_pack_binary,mac-x64,$(PROJECT)-mac,$(PROJECT))

watch:
	make build
	fswatch -o $(SRC_DIR) $(ORDER) assets | while read; do make build; done

import_assets:
	@for t in $(ASSET_TYPES); do \
		for f in $(ASSETS_DIR)/$$t/*.png; do \
			[ -e "$$f" ] || continue; \
			echo "==> Importing $$f as $$t..."; \
			tic80 --cli --skip --fs=. --cmd="import $$t $$f & exit"; \
		done; \
	done

lint:
	@echo "==> Merging..."
	@rm -f $(LINT_TMP_LUA) $(LINT_TMP_MAP)
	@touch $(LINT_TMP_LUA)
	@line=1; \
	while IFS= read -r f || [ -n "$$f" ]; do \
	    f=$$(printf '%s' "$$f" | tr -d '\r'); \
	    [ -z "$$f" ] && continue; \
	    before=$$(wc -l < $(LINT_TMP_LUA)); \
	    cat "$(SRC_DIR)/$$f" >> $(LINT_TMP_LUA); \
	    printf '\n' >> $(LINT_TMP_LUA); \
	    after=$$(wc -l < $(LINT_TMP_LUA)); \
	    linecount=$$((after - before)); \
	    echo "$$line $$linecount $(SRC_DIR)/$$f" >> $(LINT_TMP_MAP); \
	    line=$$((line + linecount)); \
	done < $(ORDER)
	@echo "==> luacheck..."
	@LINT_OUTPUT=$$(luacheck --no-max-line-length $(LINT_TMP_LUA) 2>&1 | awk -v map=$(LINT_TMP_MAP) ' \
	BEGIN { \
	    NR_map = 0; \
	    while ((getline line < map) > 0) { \
	        n = split(line, a, " "); \
	        start[NR_map] = a[1]+0; \
	        count[NR_map] = a[2]+0; \
	        fname[NR_map] = a[3]; \
	        NR_map++; \
	    } \
	} \
	/^[^:]+:[0-9]+:[0-9]+:/ { \
	    colon1 = index($$0, ":"); \
	    rest1  = substr($$0, colon1+1); \
	    colon2 = index(rest1, ":"); \
	    absline = substr(rest1, 1, colon2-1) + 0; \
	    rest2  = substr(rest1, colon2+1); \
	    colon3 = index(rest2, ":"); \
	    col    = substr(rest2, 1, colon3-1); \
	    rest   = substr(rest2, colon3); \
	    found  = 0; \
	    for (i = 0; i < NR_map; i++) { \
	        end_line = start[i] + count[i] -1; \
	        if (absline >= start[i] && absline <= end_line) { \
	            relline = absline - start[i] + 1; \
	            print fname[i] ":" relline ":" col ":" rest; \
	            found = 1; \
	            break; \
	        } \
	    } \
	    if (!found) print $$0; \
	    next; \
	} \
	{ print } \
	'); \
	echo "$$LINT_OUTPUT"; \
	NUM_ISSUES=$$(echo "$$LINT_OUTPUT" | grep -cE "^[^:]+:[0-9]+:[0-9]+:"); \
	if [ "$$NUM_ISSUES" -gt 0 ]; then \
	    echo "Total: $$NUM_ISSUES issue(s) found, commit aborted."; \
	    exit 1; \
	else \
	    echo "Checking /tmp/_lint_combined.lua                  OK"; \
	    echo "Total: 0 warnings / 0 errors in 1 file"; \
	fi
	@rm -f $(LINT_TMP_LUA) $(LINT_TMP_MAP)

export_assets: build
	@echo "==> Exporting TIC-80 asset sections"
	@mkdir -p inc/meta
	@sed -n '/^-- <PALETTE>/,/^-- <\/PALETTE>/p;\
	         /^-- <TILES>/,/^-- <\/TILES>/p;\
	         /^-- <SPRITES>/,/^-- <\/SPRITES>/p;\
	         /^-- <MAP>/,/^-- <\/MAP>/p;\
	         /^-- <SFX>/,/^-- <\/SFX>/p;\
	         /^-- <MUSIC>/,/^-- <\/MUSIC>/p' \
		$(OUTPUT) > $(ASSETS_LUA)

clean:
	@rm -f $(PROJECT)-*.tic $(PROJECT)-*.html.zip $(OUTPUT)
	@rm -f $(PROJECT)-*-win-x64.zip $(PROJECT)-*-linux-x64.zip $(PROJECT)-*-mac-x64.zip
	@rm -f $(PROJECT)-win.exe $(PROJECT)-linux $(PROJECT)-mac
	@rm -rf $(WEB_DIR)
	@echo "==> Cleaned build artifacts"

.PHONY: all build run check lint web export binaries watch import_assets export_assets clean

