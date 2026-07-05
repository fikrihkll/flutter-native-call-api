# Makefile — dev helpers for the voip_call app.
#
# The most useful target is `make call`, which fires a simulated incoming call
# to the device by sending an FCM data message via fcm-backend/send_fcm.py.

PYTHON      ?= python3
FCM_DIR     := fcm-backend

# Overridable on the command line, e.g.
#   make call TOKEN=xxxx CALLER_NAME="Alice" CALLER_NUMBER="+628123"
TOKEN       ?=
CALL_ID     ?= call-$(shell date +%s)
CALLER_NAME ?= Alice
CALLER_NUMBER ?= +6281234567890

.PHONY: help call

help:
	@echo "Targets:"
	@echo "  make call TOKEN=<fcm-token> [CALLER_NAME=..] [CALLER_NUMBER=..] [CALL_ID=..]"
	@echo "        Send a simulated incoming call to the device via FCM."
	@echo ""
	@echo "  Get the FCM token from the app log line 'FCM token: <token>'"
	@echo "  printed on launch (visible in \`flutter run\`)."

# Fire a simulated incoming call. TOKEN is required.
call:
	@if [ -z "$(TOKEN)" ]; then \
		echo "ERROR: TOKEN is required. Usage: make call TOKEN=<fcm-token>"; \
		echo "Find it in the app log: 'FCM token: <token>' (printed on launch)."; \
		exit 1; \
	fi
	cd $(FCM_DIR) && $(PYTHON) send_fcm.py \
		--token "$(TOKEN)" \
		--call-id "$(CALL_ID)" \
		--caller-name "$(CALLER_NAME)" \
		--caller-number "$(CALLER_NUMBER)"
