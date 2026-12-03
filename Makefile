PREFIX ?= $(HOME)/.local
BIN := displayctl

.PHONY: build install uninstall clean

build: $(BIN)

$(BIN): displayctl.swift
	swiftc -O displayctl.swift -o $(BIN)

install: $(BIN)
	mkdir -p $(PREFIX)/bin
	cp $(BIN) $(PREFIX)/bin/$(BIN)

uninstall:
	rm -f $(PREFIX)/bin/$(BIN)

clean:
	rm -f $(BIN)
