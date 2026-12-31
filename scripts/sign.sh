#!/bin/bash
# Keep the app's designated requirement stable when its executable changes.
set -euo pipefail
app=${1:?Expected a path to Neat Snips.app}
identity=${SIGN_IDENTITY:-}

if [[ -z "$identity" ]]; then
    candidates=$(security find-identity -v -p codesigning | awk '
        /"Apple Development: / && !/CSSMERR/ {print $2}')
    if [[ ! "$candidates" =~ ^[0-9A-Fa-f]{40}$ ]]; then
        echo "Select a signing identity with SIGN_IDENTITY (see security find-identity -v -p codesigning)." >&2
        echo "For a disposable test build only, explicitly set SIGN_IDENTITY=-." >&2
        exit 1
    fi
    identity="$candidates"
fi
if [[ "$identity" == "-" ]]; then
    echo "Warning: ad hoc signing ties screen recording consent to this exact build." >&2
fi
timestamp=--timestamp=none
if [[ "${DISTRIBUTION_BUILD:-0}" == 1 ]]; then
    timestamp=--timestamp
fi
codesign --force --options runtime "$timestamp" --sign "$identity" "$app"
codesign --verify --strict --all-architectures --verbose=2 "$app"
if [[ "$identity" != "-" ]]; then
    requirement=$(codesign -d -r- "$app" 2>&1 | sed -n 's/^designated => //p')
    if [[ -z "$requirement" || "$requirement" == *cdhash* ]]; then
        echo "The app lacks a stable designated requirement. Check SIGN_IDENTITY." >&2
        exit 1
    fi
fi
