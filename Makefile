# Run `make` to see what you can do.
PYTHON ?= python3
HOST ?= 0.0.0.0
PORT ?= 8000

.DEFAULT_GOAL := help
.PHONY: help run web serve android mac all clean

help: ## Show this list
	@grep -hE '^[a-z]+:.*## ' $(MAKEFILE_LIST) | awk -F ':.*## ' '{ printf "  make %-9s %s\n", $$1, $$2 }'

run: ## Play on this computer
	love .

web: ## Build the web version (build/web and build/TinyCrawl-web.zip)
	$(PYTHON) tools/build_web.py

serve: web ## Build the web version and serve it to your network (PORT=8000). Ctrl+C stops it
	@echo "this computer:  http://localhost:$(PORT)"
	@for ip in $$(hostname -I 2>/dev/null); do case $$ip in *:*) ;; *) echo "your network:   http://$$ip:$(PORT)" ;; esac; done
	$(PYTHON) -m http.server $(PORT) --bind $(HOST) --directory build/web

android: ## Build for Android phones (build/TinyCrawl-android.apk)
	$(PYTHON) tools/build_android.py

mac: ## Build for macOS (build/TinyCrawl-macOS.zip)
	$(PYTHON) tools/build_mac.py

all: web android mac ## Build everything

clean: ## Delete builds (keeps downloaded tools in build/cache)
	find build -mindepth 1 -maxdepth 1 ! -name cache -exec rm -rf {} +
