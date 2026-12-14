#!/bin/sh
# Launches the installed app on demo data dated from now, for /show-me recordings.
# BB_DEMO seeds an empty store at launch, so reinstall first for a clean seed.
# Other hooks pass through as SIMCTL_CHILD_BB_* (e.g. SIMCTL_CHILD_BB_DOSE_ALERT_SECONDS=60).
set -eu
SIMCTL_CHILD_BB_DEMO=1 exec xcrun simctl launch --terminate-running-process "$UDID" "$BUNDLE_ID"
