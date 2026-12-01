PREFIX ?= /usr
DESTDIR ?=
VERSION := 1.0.0
PLUGIN_ID := gabenavarro.taskbar

SHARE_DIR := $(DESTDIR)$(PREFIX)/share/omarchy-taskbar
BIN_DIR := $(DESTDIR)$(PREFIX)/bin

UI_QML := $(wildcard src/ui/*.qml)
BACKEND_QML := $(wildcard src/backends/*.qml)
MODEL_JS := $(wildcard src/models/*.js)
STANDALONE_QML := $(wildcard src/standalone/*.qml)
META_FILES := manifest.json LICENSE README.md

.PHONY: all test test-whitebox test-blackbox validate install install-user-plugin uninstall dist

all: test

test-whitebox:
	node --test tests/whitebox/*.test.mjs

test-blackbox:
	node --test tests/blackbox/*.test.mjs

test: test-whitebox test-blackbox

validate:
	omarchy plugin validate .

install:
	install -d "$(SHARE_DIR)" "$(SHARE_DIR)/scripts" "$(SHARE_DIR)/src/ui" "$(SHARE_DIR)/src/backends" "$(SHARE_DIR)/src/models" "$(SHARE_DIR)/src/standalone" "$(BIN_DIR)"
	for f in $(META_FILES); do \
		install -m 0644 "$$f" "$(SHARE_DIR)/$$f"; \
	done
	for f in $(UI_QML) $(BACKEND_QML) $(MODEL_JS) $(STANDALONE_QML); do \
		install -m 0644 "$$f" "$(SHARE_DIR)/$$f"; \
	done
	install -m 0755 scripts/reorder-workspaces.sh "$(SHARE_DIR)/scripts/reorder-workspaces.sh"
	install -m 0755 bin/omarchy-taskbar "$(BIN_DIR)/omarchy-taskbar"

install-user-plugin:
	./bin/omarchy-taskbar install-plugin

uninstall:
	rm -rf "$(SHARE_DIR)" "$(BIN_DIR)/omarchy-taskbar"

dist:
	git archive --format=tar.gz --prefix=omarchy-taskbar-$(VERSION)/ -o omarchy-taskbar-$(VERSION).tar.gz HEAD
