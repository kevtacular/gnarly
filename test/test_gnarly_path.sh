#!/bin/bash

source common.sh

# Helper function to test finding the config file in GNARLY_PATH
_do_path_test() {
    local expect_to_find="$1"
    
    gfile=$PWD/.gnarly.yml
    touch "$gfile"

    mkdir subdir
    pushd subdir > /dev/null || exit 1
    _gnarly_find_cfg_files

    if [ "$expect_to_find" = "yes" ]; then
        assertEquals "Expected GNARLY_CFG_FILE to be found." "$gfile" "$GNARLY_CFG_FILE"
        assertEquals "Expected GNARLY_CFG_DIR to be found." "$(dirname "$gfile")" "$GNARLY_CFG_DIR"
    else
        assertEquals "Expected GNARLY_CFG_FILE to be empty." "$GNARLY_CFG_FILE" ""
        assertEquals "Expected GNARLY_CFG_DIR to be empty." "$GNARLY_CFG_DIR" ""
    fi

    popd > /dev/null || exit 1

    rmdir subdir
}

# Test that we can find the config file in the first path of GNARLY_PATH
test_when_in_first_dir() {
    export GNARLY_PATH="$PWD:/nonexistent/path:/another/nonexistent/path"
    _do_path_test yes
}

# Test that we can find the config file in the middle path of GNARLY_PATH
test_when_in_middle_dir() {
    export GNARLY_PATH="/nonexistent/path:$PWD:/another/nonexistent/path"
    _do_path_test yes
}

# Test that we can find the config file in the second path of GNARLY_PATH
test_when_in_last_dir() {
    export GNARLY_PATH="/nonexistent/path:/another/nonexistent/path:$PWD"
    _do_path_test yes
}

# Test that we do not find the config file if not in a gnarly path
test_not_in_path() {
    export GNARLY_PATH="/nonexistent/path:/another/nonexistent/path"
    _do_path_test no
}


# Test that we do not find the config file if it is in a parent of a directory
# in the GNARLY_PATH
test_in_parent_dir() {
    export GNARLY_PATH="$PWD/subdir"
    _do_path_test no
}

# Test that /path/to/dir does not allow /path/to/dir2
test_similar_dir_name() {
    mkdir allowed allowed2
    export GNARLY_PATH="$PWD/allowed"
    cd allowed2 || exit 1
    _do_path_test no
    cd ../allowed || exit 1
    _do_path_test yes
}

# Test that an empty entry does not allow every directory
test_empty_entry() {
    export GNARLY_PATH="/nonexistent/path:"
    _do_path_test no
}

# Test that ~ and variables are expanded, even in a value that was quoted
# shellcheck disable=SC2034,SC2088
test_unexpanded_values() {
    local MY_DIR=$PWD
    local HOME=$PWD
    local entry
    mkdir projects
    cd projects || exit 1
    for entry in '~' '~/projects' '$HOME' '$HOME/projects' '${MY_DIR}/projects' '$MY_DIR/projects/'; do
        export GNARLY_PATH="$entry"
        _do_path_test yes
    done
}

# Test paths with characters that are special to the shell
test_special_characters() {
    mkdir "Program Files (x86)" 'a$(touch oops)'
    export GNARLY_PATH="$PWD/Program Files (x86):$PWD/a\$(touch oops)"
    cd "Program Files (x86)" || exit 1
    _do_path_test yes
    cd '../a$(touch oops)' || exit 1
    _do_path_test yes
    assertEquals "Should not run commands in GNARLY_PATH" "" "$(find "$TEST_DIR" -name oops)"
}

# Test that a symlink to a directory allows that directory
test_symlink() {
    mkdir real
    ln -s real link
    export GNARLY_PATH="$PWD/link"
    cd real || exit 1
    _do_path_test yes
}

source $SHUNIT_HOME/shunit2
