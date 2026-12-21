.PHONY: help pub-get analyze test test-file test-verbose build appimage appimage-only clean

help:
	@echo "Smart Git Client — Build Targets"
	@echo "  make pub-get       Resolve Flutter/Dart packages"
	@echo "  make analyze       Run dart analyze lib test"
	@echo "  make test          Run all tests (parallel, failures-only output)"
	@echo "  make test-file     Run one test path: make test-file F=test/foo_test.dart"
	@echo "  make test-verbose  Run all tests with expanded output"
	@echo "  make build         Build Linux release bundle"
	@echo "  make appimage      Build Flutter Linux release + AppImage in dist/"
	@echo "  make appimage-only Repackage existing release bundle into AppImage"
	@echo "  make clean         Clean Flutter build, AppDir, and dist/"

pub-get:
	flutter pub get

analyze:
	dart analyze lib test

test:
	flutter test --no-pub -r failures-only -j $$(nproc 2>/dev/null || echo 4)

test-file:
	@test -n "$(F)" || { echo "Usage: make test-file F=test/<file>_test.dart" >&2; exit 1; }
	flutter test --no-pub -r failures-only "$(F)"

test-verbose:
	flutter test --no-pub -r expanded -j $$(nproc 2>/dev/null || echo 4)

build:
	flutter build linux --release

appimage:
	./scripts/build_appimage.sh

appimage-only:
	./scripts/build_appimage.sh --skip-flutter-build

clean:
	flutter clean
	rm -rf build/appimage dist
