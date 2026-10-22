#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
test_dir=$(mktemp -d "${TMPDIR:-/tmp}/force-rest-tests.XXXXXX")
trap 'rm -rf "$test_dir"' EXIT HUP INT TERM
xcrun swiftc -swift-version 6 -strict-concurrency=complete \
    -module-cache-path "$test_dir/ModuleCache" \
    ForceRest/RestSchedule.swift ForceRest/DisplayCapture.swift Tests/main.swift \
    -o "$test_dir/ForceRestTests"
"$test_dir/ForceRestTests"
