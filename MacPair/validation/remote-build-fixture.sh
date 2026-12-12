#!/bin/bash
set -eu
cd "$(dirname "$0")"
printf 'print("MacPair real remote build OK")\n' > main.swift
/usr/bin/xcrun swiftc main.swift -o hello
./hello
