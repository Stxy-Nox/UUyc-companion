#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/desktop4k
swiftc Desktop4K/ScreenPolicy.swift tests/desktop4k-main.swift -o .build/desktop4k/test-policy
.build/desktop4k/test-policy
zsh scripts/test-connection.sh
