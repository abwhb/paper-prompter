SWIFTC = xcrun swiftc
TARGET = $(shell uname -m)-apple-macosx14.0
FLAGS = -target $(TARGET) -swift-version 5
APP = build/Paper Prompter.app
SOURCES = $(wildcard Sources/*.swift)
CORE = $(filter-out Sources/main.swift,$(SOURCES))

.PHONY: all run test
all: build/Paper\ Prompter.app/Contents/_CodeSignature/CodeResources

build/.work:
	mkdir -p build/.work

build/.work/PaperPrompter: $(SOURCES) Makefile | build/.work
	$(SWIFTC) $(FLAGS) -Osize -whole-module-optimization $(SOURCES) -o $@

build/Paper\ Prompter.app/Contents/_CodeSignature/CodeResources: build/.work/PaperPrompter Resources/Info.plist Resources/PaperPrompter.icns Tools/package.sh
	sh Tools/package.sh "$(APP)"

run: all
	open "$(APP)"

build/.work/Tests: $(CORE) $(wildcard Tests/*.swift) Makefile | build/.work
	$(SWIFTC) $(FLAGS) $(CORE) $(wildcard Tests/*.swift) -o $@

test: all build/.work/Tests
	build/.work/Tests

.PHONY: release
release: all
	sh Tools/release.sh

.PHONY: install
install: all
	sh Tools/install.sh

.PHONY: test-phone
test-phone: build/.work/PhonePeer
	sh Tools/test-phone.sh

build/.work/PhonePeer: $(CORE) Tests/Interop/main.swift | build/.work
	$(SWIFTC) $(FLAGS) $(CORE) Tests/Interop/main.swift -o $@
