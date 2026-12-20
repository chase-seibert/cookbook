.PHONY: all pdf html latex cookbook-outputs docker-build docker-pdf docker-html docker recipe-pdf recipe-md-validate recipe-md-latex recipe-md-html recipe-md-import-sqlite catalog catalog-check label-test recipe-import-test recipe-naming-test paprika-direction-test recipe-elapsed-time-test dinner-date-test thumbnail-queue thumbnail-validate sim-build sim-launch phone-build phone-install phone-launch phone-deploy test

DOCKER_PLATFORM ?= linux/amd64
DOCKER_IMAGE ?= cookbook-latex

all: catalog pdf html
cookbook-outputs: catalog latex html

LATEX_OUTPUT_DIR := build/latex
HTML_OUTPUT := build/html/Cookbook.html

latex:
	python3 scripts/generate_latex.py --output-dir "$(LATEX_OUTPUT_DIR)"

pdf: docker-pdf

html:
	python3 scripts/generate_cookbook_html.py --output "$(HTML_OUTPUT)"

docker-build:
	docker build --platform "$(DOCKER_PLATFORM)" --tag "$(DOCKER_IMAGE)" .

docker-pdf: docker-build
	$(MAKE) latex
	docker run --rm --platform "$(DOCKER_PLATFORM)" --volume "$(PWD):/work" --workdir /work/$(LATEX_OUTPUT_DIR) \
		--user "$(shell id -u):$(shell id -g)" --env HOME=/tmp "$(DOCKER_IMAGE)" \
		latexmk -pdf -interaction=nonstopmode -halt-on-error Cookbook.tex

docker-html: html

docker: docker-pdf html

RECIPE ?=

recipe-pdf:
	@test -n "$(RECIPE)" || { echo "Usage: make recipe-pdf RECIPE=<recipe-id-or-source-slug>" >&2; exit 2; }
	$(MAKE) latex
	python3 scripts/recipe_pdf.py prepare "$(RECIPE)"
	$(MAKE) docker-build
	docker run --rm --platform "$(DOCKER_PLATFORM)" --volume "$(PWD):/work" --workdir /work \
		--user "$(shell id -u):$(shell id -g)" --env HOME=/tmp "$(DOCKER_IMAGE)" \
		latexmk -pdf -interaction=nonstopmode -halt-on-error -outdir=build/recipe-pdf \
		build/recipe-pdf/$(RECIPE)-preview.tex
	python3 scripts/recipe_pdf.py check "$(RECIPE)"

RECIPE_MD ?=
RECIPE_DB ?= build/recipes.sqlite3
MARKDOWN_OUTPUT_DIR := build/markdown-conversion

recipe-md-validate:
	@test -n "$(RECIPE_MD)" || { echo "Usage: make recipe-md-validate RECIPE_MD=recipes/<slug>.md" >&2; exit 2; }
	python3 scripts/validate_recipe_markdown.py "$(RECIPE_MD)"

recipe-md-latex:
	@test -n "$(RECIPE_MD)" || { echo "Usage: make recipe-md-latex RECIPE_MD=recipes/<slug>.md" >&2; exit 2; }
	mkdir -p "$(LATEX_OUTPUT_DIR)/recipes"
	python3 scripts/markdown_recipe_to_latex.py "$(RECIPE_MD)" --output "$(LATEX_OUTPUT_DIR)/recipes/$(notdir $(basename $(RECIPE_MD))).tex"

recipe-md-html:
	@test -n "$(RECIPE_MD)" || { echo "Usage: make recipe-md-html RECIPE_MD=recipes/<slug>.md" >&2; exit 2; }
	mkdir -p "$(MARKDOWN_OUTPUT_DIR)"
	python3 scripts/markdown_recipe_to_html.py "$(RECIPE_MD)" --output "$(MARKDOWN_OUTPUT_DIR)/$(notdir $(basename $(RECIPE_MD))).html"

recipe-md-import-sqlite:
	@test -n "$(RECIPE_MD)" || { echo "Usage: make recipe-md-import-sqlite RECIPE_MD=recipes/<slug>.md [RECIPE_DB=build/recipes.sqlite3]" >&2; exit 2; }
	python3 scripts/import_markdown_recipe_to_sqlite.py "$(RECIPE_MD)" --database "$(RECIPE_DB)"

IOS_PROJECT := ios/Cookbook.xcodeproj
IOS_SCHEME := Cookbook
IOS_APP := Cookbook
IOS_BUNDLE_ID := com.cseibert.Cookbook
IOS_DERIVED_DATA := build/ios
SIM_DEVICE_NAME ?= iPhone 17 Pro
SIM_DESTINATION ?= platform=iOS Simulator,name=$(SIM_DEVICE_NAME)
GENERIC_SIM_DESTINATION := generic/platform=iOS Simulator
DEVICE_ID ?= 00008150-000E41422E40401C
DEVELOPMENT_TEAM ?= 96NAC4VTEN

catalog:
	python3 scripts/generate_mobile_catalog.py

catalog-check:
	python3 scripts/generate_mobile_catalog.py --check

label-test: catalog-check
	@set -eu; binary=$$(mktemp /tmp/cookbook-label-tests.XXXXXX); trap 'rm -f "$$binary"' EXIT; \
	  CLANG_MODULE_CACHE_PATH=/private/tmp/cookbook-label-module-cache swiftc ios/Cookbook/RecipeIngredientTextNormalizer.swift ios/Cookbook/Catalog.swift tests/RecipeLabelTests.swift -o "$$binary"; \
	  "$$binary"

recipe-import-test:
	@set -eu; binary=$$(mktemp /tmp/cookbook-recipe-import-tests.XXXXXX); trap 'rm -f "$$binary"' EXIT; \
	  CLANG_MODULE_CACHE_PATH=/private/tmp/cookbook-recipe-import-module-cache swiftc ios/Cookbook/RecipeIngredientTextNormalizer.swift ios/Cookbook/Catalog.swift tests/RecipeIngredientNormalizerTests.swift -o "$$binary"; \
	  "$$binary"

paprika-direction-test:
	@set -eu; binary=$$(mktemp /tmp/cookbook-paprika-direction-tests.XXXXXX); trap 'rm -f "$$binary"' EXIT; \
	  CLANG_MODULE_CACHE_PATH=/private/tmp/cookbook-paprika-direction-module-cache swiftc ios/Cookbook/PaprikaDirectionParser.swift tests/PaprikaDirectionParserTests.swift -o "$$binary"; \
	  "$$binary"

recipe-naming-test:
	@set -eu; binary=$$(mktemp /tmp/cookbook-recipe-naming-tests.XXXXXX); trap 'rm -f "$$binary"' EXIT; \
	  CLANG_MODULE_CACHE_PATH=/private/tmp/cookbook-recipe-naming-module-cache swiftc ios/Cookbook/RecipeNamingPrompts.swift tests/RecipeNamingPromptTests.swift -o "$$binary"; \
	  "$$binary"

recipe-elapsed-time-test: catalog-check
	@set -eu; binary=$$(mktemp /tmp/cookbook-recipe-elapsed-time-tests.XXXXXX); trap 'rm -f "$$binary"' EXIT; \
	  CLANG_MODULE_CACHE_PATH=/private/tmp/cookbook-recipe-elapsed-time-module-cache swiftc ios/Cookbook/RecipeIngredientTextNormalizer.swift ios/Cookbook/Catalog.swift tests/RecipeElapsedTimeTests.swift -o "$$binary"; \
	  "$$binary"

REMAINING_PERCENT ?=
QUOTA_CHECKED_AT ?=

thumbnail-queue:
	python3 scripts/recipe_thumbnails.py queue $(if $(REMAINING_PERCENT),--remaining-percent $(REMAINING_PERCENT),) $(if $(QUOTA_CHECKED_AT),--quota-checked-at '$(QUOTA_CHECKED_AT)',)

dinner-date-test:
	@set -eu; binary=$$(mktemp /tmp/cookbook-dinner-date-tests.XXXXXX); trap 'rm -f "$$binary"' EXIT; \
	  CLANG_MODULE_CACHE_PATH=/private/tmp/cookbook-dinner-date-module-cache swiftc ios/Cookbook/DinnerDateSelection.swift tests/DinnerDateSelectionTests.swift -o "$$binary"; \
	  "$$binary"

thumbnail-validate:
	python3 scripts/recipe_thumbnails.py validate

sim-build: catalog-check
	xcodebuild -project $(IOS_PROJECT) -scheme $(IOS_SCHEME) -configuration Debug \
	  -destination '$(GENERIC_SIM_DESTINATION)' -derivedDataPath $(IOS_DERIVED_DATA) \
	  CODE_SIGNING_ALLOWED=NO build

sim-launch: sim-build
	@set -eu; \
	UDID=$$(xcrun simctl list devices available | awk -F '[()]' -v name="$(SIM_DEVICE_NAME)" '{ display=$$1; sub(/^[[:space:]]+/, "", display); sub(/[[:space:]]+$$/, "", display); if (display == name && $$0 !~ /unavailable/) { print $$2; exit } }'); \
	if [ -z "$$UDID" ]; then echo "No available simulator named $(SIM_DEVICE_NAME)."; xcrun simctl list devices available; exit 1; fi; \
	xcrun simctl boot "$$UDID" >/dev/null 2>&1 || true; xcrun simctl bootstatus "$$UDID" -b; \
	open -a Simulator --args -CurrentDeviceUDID "$$UDID"; \
	xcrun simctl install "$$UDID" "$(IOS_DERIVED_DATA)/Build/Products/Debug-iphonesimulator/$(IOS_APP).app"; \
	xcrun simctl launch "$$UDID" $(IOS_BUNDLE_ID)

phone-build: catalog-check
	xcodebuild -project $(IOS_PROJECT) -scheme $(IOS_SCHEME) -configuration Debug \
	  -destination 'platform=iOS,id=$(DEVICE_ID)' -derivedDataPath $(IOS_DERIVED_DATA) \
	  CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM=$(DEVELOPMENT_TEAM) \
	  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build

phone-install:
	xcrun devicectl device install app --device $(DEVICE_ID) "$(IOS_DERIVED_DATA)/Build/Products/Debug-iphoneos/$(IOS_APP).app"

phone-launch:
	xcrun devicectl device process launch --device $(DEVICE_ID) --terminate-existing $(IOS_BUNDLE_ID)

phone-deploy: phone-build phone-install phone-launch

test: catalog-check recipe-import-test recipe-naming-test paprika-direction-test label-test
	xcodebuild -project $(IOS_PROJECT) -scheme $(IOS_SCHEME) -configuration Debug \
	  -destination '$(GENERIC_SIM_DESTINATION)' -derivedDataPath $(IOS_DERIVED_DATA) \
	  CODE_SIGNING_ALLOWED=NO test
