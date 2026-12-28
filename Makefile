# Lounge Shell — developer commands. Run `make help`.
.RECIPEPREFIX = >
.DEFAULT_GOAL := help
.PHONY: help setup build-qs sync watch logs restart system session shot tour smoke test \
        stop-app keys ssh local local-headless check lint unit test-local test-ui clean

S := deploy/scripts
LOCAL_ENV := LOUNGE_DEV=1 \
	PATH="$(CURDIR)/deploy/pi/bin:$$PATH" \
	LOUNGE_SETTINGS="$(CURDIR)/.local/settings.json" \
	LOUNGE_RUNTIME_DIR="$(CURDIR)/.local/run" \
	LOUNGE_LOG="$(CURDIR)/.local/app.log"

help: ## List commands
> @awk 'BEGIN {FS = ":.*## "} /^[a-z-]+:.*## / {printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

# --- Raspberry Pi (over SSH, needs deploy/pi.env) ----------------------------
setup: ## One-time Pi setup: packages, system files, autologin, labwc on tty1
> @$(S)/setup.sh

build-qs: ## Build and install Quickshell (QS_REF) on the Pi
> @$(S)/build-qs.sh

sync: ## Sync shell/ to the Pi once
> @$(S)/sync.sh

watch: ## Sync shell/ to the Pi on every change (hot reload)
> @$(S)/watch.sh

logs: ## Follow the launcher log on the Pi
> @$(S)/remote.sh logs

restart: ## Restart lounge.service on the Pi
> @$(S)/remote.sh restart

system: ## Deploy labwc config, service and helper scripts to the Pi
> @$(S)/system.sh

session: ## Restart the labwc session on the Pi (re-runs autostart)
> @$(S)/remote.sh session

shot: ## Screenshot of the Pi screen to shot-<time>.png
> @$(S)/remote.sh shot

tour: ## Screenshot tour on the Pi (T=files) to .local/shots/pi/<T>-<time>/report.png
> @$(S)/tour.sh "$(T)"

smoke: ## Health check of the Pi
> @$(S)/smoke.sh

test: ## Single-instance lock test over IPC on the Pi
> @$(S)/test.sh

stop-app: ## Close the running app (Home, then Close on the menu)
> @$(S)/remote.sh stop-app

keys: ## Show key codes from the remote (libinput) on the Pi
> @$(S)/remote.sh keys

ssh: ## Interactive shell on the Pi
> @$(S)/remote.sh ssh

# --- Local (dev laptop, no Pi needed) ------------------------------------------
.local:
> @mkdir -p .local/run .local/shots

local: .local ## Run the launcher locally in a window (dev mode, fake apps)
> $(LOCAL_ENV) quickshell -p shell

local-headless: .local ## Run the launcher locally without a display (offscreen)
> $(LOCAL_ENV) QT_QPA_PLATFORM=offscreen quickshell -p shell

lint: ## Static checks: bash -n, shellcheck (if installed), qmllint
> @tests/lint.sh

unit: ## Unit tests of the helper scripts
> @tests/unit-bin.sh

test-local: .local ## IPC lock test against a headless local instance
> @tests/run-headless.sh tests/ipc-lock.sh

test-ui: .local ## UI navigation test against a headless local instance
> @tests/run-headless.sh tests/ui-local.sh

check: lint unit test-local test-ui ## All local tests

clean: ## Remove local state and screenshots
> rm -rf .local shot-*.png
