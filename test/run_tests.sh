#!/bin/bash

# Runs every test suite (test_*.sh) in this directory.
# Exits with a non-zero status if any suite fails.

cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1

# macOS comes with bash 3.2, where typing the name of a gnarly command can't work
# shellcheck disable=SC2016
if [ "$(bash -c 'echo "${BASH_VERSINFO[0]}"')" -lt 4 ]; then
    echo "Error: The tests need bash 4 or later. On macOS, run: brew install bash" >&2
    exit 1
fi

failed=()
for test in test_*.sh; do
    echo "Running test suite: $test"
    echo "------------------------"
    bash "$test" || failed+=("$test")
    echo
done

if [ "${#failed[@]}" -gt 0 ]; then
    echo "FAILED: ${failed[*]}"
    exit 1
fi
echo "All test suites passed."
