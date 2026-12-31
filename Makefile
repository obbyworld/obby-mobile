FLUTTER ?= flutter
DART ?= dart
COVERAGE_MIN := 80
PART := 0
PARTS := 1

.DEFAULT_GOAL := help
.PHONY: help install fix precommit check check-code check-format check-analyze check-unused check-deps \
	check-duplication check-security check-l10n test check-coverage test-android goldens update-goldens l10n apk ipa server server-down clean

help: ## list the targets
	@grep -E '^[a-z0-9-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  %-18s %s\n", $$1, $$2}'

install: ## get the dependencies and turn on the git hooks
	$(FLUTTER) pub get
	git config core.hooksPath .githooks

fix: ## format and apply the analyzer's fixes
	$(DART) fix --apply
	$(DART) format .

precommit: check-format check-analyze check-l10n ## the checks that run on every commit

check: check-code test check-coverage ## every check CI runs

check-code: precommit check-unused check-deps check-duplication check-security ## the checks that run no test

check-format:
	$(DART) format --output=none --set-exit-if-changed .

check-analyze:
	$(FLUTTER) analyze --no-pub

check-unused: ## find files, code and strings nothing uses
	$(DART) run dart_code_linter:metrics check-unused-files --fatal-unused lib
	$(DART) run dart_code_linter:metrics check-unused-code --fatal-unused lib
	$(DART) run dart_code_linter:metrics check-unused-l10n --fatal-unused lib

check-deps: ## find unused and undeclared dependencies
	$(DART) run dependency_validator

check-duplication: ## find copied code
	npx --yes jscpd@4.0.5 lib

check-security: ## look up known vulnerabilities in the lockfile
	osv-scanner scan source --lockfile pubspec.lock

check-l10n: l10n ## fail when a language misses a string
	@test "$$(tr -d '[:space:]' < build/untranslated.json)" = "{}" || { cat build/untranslated.json; exit 1; }

l10n:
	@mkdir -p build
	$(FLUTTER) gen-l10n

test: ## run the unit and widget tests, or one part of their files with PART=0 PARTS=3
	$(FLUTTER) test --coverage --exclude-tags=golden \
		$$(find test -name '*_test.dart' | sort | awk 'NR % $(PARTS) == $(PART)')

check-coverage: ## fail when the last run of the tests covers too little
	@$(DART) run tool/coverage.dart $(COVERAGE_MIN)

test-android: ## check that the Android plugin for calls still has what we need of it, after `make apk`
	cd android && ./gradlew :app:testReleaseUnitTest

goldens: ## compare the screenshots
	$(FLUTTER) test --tags=golden

update-goldens:
	$(FLUTTER) test --tags=golden --update-goldens

apk: ## build the release APK
	$(FLUTTER) build apk --release

ipa: ## build an unsigned IPA for sideloading
	$(FLUTTER) build ios --release --no-codesign
	rm -rf build/ipa && mkdir -p build/ipa/Payload
	cp -R build/ios/iphoneos/Runner.app build/ipa/Payload/
	cd build/ipa && zip -qry obby-unsigned.ipa Payload

server: ## start the test server
	docker compose -f tool/testserver/compose.yaml up -d --wait

server-down: ## remove the test server and its data
	docker compose -f tool/testserver/compose.yaml down -v

clean:
	$(FLUTTER) clean
