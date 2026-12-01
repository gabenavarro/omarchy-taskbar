PREFIX ?= /usr
DESTDIR ?=
VERSION := 1.0.0
PLUGIN_ID := gabenavarro.taskbar

SHARE_DIR := $(DESTDIR)$(PREFIX)/share/omarchy-taskbar
BIN_DIR := $(DESTDIR)$(PREFIX)/bin

QML_FILES := $(wildcard *.qml)
JS_FILES := $(wildcard *.js)
META_FILES := manifest.json LICENSE README.md

.PHONY: all test validate install install-user-plugin uninstall dist

all: test

test:
	node --test tests/*.test.mjs

validate:
	omarchy plugin validate .

install:
	install -d "$(SHARE_DIR)" "$(SHARE_DIR)/scripts" "$(BIN_DIR)"
	for f in $(QML_FILES) $(JS_FILES) $(META_FILES); do \
		[ -f "$$f" ] && install -m 0644 "$$f" "$(SHARE_DIR)/$$f"; \
	done
	install -m 0755 scripts/reorder-workspaces.sh "$(SHARE_DIR)/scripts/reorder-workspaces.sh"
	install -m 0755 scripts/omarchy-taskbar "$(BIN_DIR)/omarchy-taskbar"

install-user-plugin:
	./scripts/omarchy-taskbar install-plugin

uninstall:
	rm -rf "$(SHARE_DIR)" "$(BIN_DIR)/omarchy-taskbar"

dist:
	git archive --format=tar.gz --prefix=omarchy-taskbar-$(VERSION)/ -o omarchy-taskbar-$(VERSION).tar.gz HEAD
