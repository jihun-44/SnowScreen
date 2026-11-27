#!/bin/sh
# Without Xcode, incremental builds lose the Swift Testing macro plugin; name it explicitly.
cd "$(dirname "$0")/.." && exec swift test \
  -Xswiftc -plugin-path -Xswiftc "$(xcode-select -p)/usr/lib/swift/host/plugins/testing" "$@"
