#!/bin/bash

source common.sh

# Run the release script in a repository of its own, which pushes to another
# local one. Its test/run_tests.sh is a stand-in that exits with $1.
create_repository() {
    # Leave out the user's own git settings, such as signing
    export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
    export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.com
    export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.com

    git init -q --bare remote.git
    git init -q work
    cd work || exit 1
    mkdir scripts test
    cp "$TEST_ROOT/../scripts/release.sh" scripts
    printf '#!/bin/bash\necho "ran the tests"\nexit %s\n' "$1" > test/run_tests.sh
    chmod +x test/run_tests.sh
    echo "0.0.1" > VERSION
    git add .
    git commit -q -m "First commit"
    git remote add origin ../remote.git
    git push -q -u origin HEAD
}

release() {
    echo "$1" | bash scripts/release.sh 2>&1
}

assert_nothing_released() {
    assertEquals "0.0.1" "$(cat VERSION)"
    assertEquals "" "$(git tag)"
    assertEquals 1 "$(git rev-list --count HEAD)"
}

test_release() {
    create_repository 0
    result=$(release 0.1.0)
    assertEquals "$result" 0 $?
    assertContains "$result" "ran the tests"
    assertEquals "0.1.0" "$(git --git-dir=../remote.git show v0.1.0:VERSION)"
    assertEquals "Should push the commit too" "$(git rev-parse HEAD)" "$(git --git-dir=../remote.git rev-parse HEAD)"
}

test_release_stops_when_tests_fail() {
    create_repository 1
    result=$(release 0.1.0)
    assertNotEquals 0 $?
    assertContains "$result" "The tests failed"
    assert_nothing_released
}

test_release_stops_at_uncommitted_changes() {
    create_repository 0
    echo "# changed" >> scripts/release.sh
    touch new-file
    result=$(release 0.1.0)
    assertNotEquals 0 $?
    assertContains "$result" "uncommitted changes"
    assertContains "$result" "scripts/release.sh"
    assertContains "$result" "new-file"
    assertNotContains "$result" "ran the tests"
    assert_nothing_released
}

test_release_stops_without_a_version() {
    create_repository 0
    release "" > /dev/null
    assertNotEquals 0 $?
    assert_nothing_released
}

# Load and run the tests
source "$SHUNIT_HOME/shunit2"
