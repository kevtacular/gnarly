#!/bin/bash

# Runs every test suite (test_*.sh) in this directory.
# Exits with a non-zero status if any suite fails.

cd "$(dirname "${BASH_SOURCE[0]}")" || exit 1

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
