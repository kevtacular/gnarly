#!/bin/bash
# shellcheck disable=SC2034  # variables here are used by the test files and by gnarly.sh
#
# Shared by all tests. Source this first, define test_* functions, then finish
# the file with:  source "$SHUNIT_HOME/shunit2"

TEST_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)

# Find shunit2: $SHUNIT_HOME, a copy unpacked in this directory, or a system package
if [ -z "$SHUNIT_HOME" ]; then
    for candidate in "$TEST_ROOT"/shunit2* /usr/share/shunit2 "$(dirname "$(command -v shunit2 || echo /nonexistent/shunit2)")"; do
        if [ -f "$candidate/shunit2" ]; then
            SHUNIT_HOME=$candidate
            break
        fi
    done
fi
if [ ! -f "$SHUNIT_HOME/shunit2" ]; then
    echo "Error: shunit2 was not found. See 'Running the tests' in README.md." >&2
    exit 1
fi

if ! command -v yq >/dev/null 2>&1; then
    echo "Error: yq is required but not found in PATH" >&2
    exit 1
fi

# Every test runs in a fresh, empty directory outside the repository, so that
# a failing test can never leave files behind in it
TEST_DIR=$(cd "$(mktemp -d)" && pwd -P)
GNARLY_PATH=$TEST_DIR

# Keep what the tests allow out of the user's own home directory
export XDG_DATA_HOME=$TEST_DIR/.data

# Source the gnarly script
source "$TEST_ROOT/../gnarly.sh"

setUp() {
    mkdir -p "$TEST_DIR"
    cd "$TEST_DIR" || exit 1
}

tearDown() {
    cd "$TEST_ROOT" || exit 1
    rm -rf "${TEST_DIR:?}"
}
