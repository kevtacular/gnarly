#!/bin/bash

source common.sh

# Run the installer with a home directory of its own, and with a curl that
# serves this working copy instead of the latest release
install_as() {
    mkdir -p bin home
    cat > bin/curl << EOF
#!/bin/bash
for url in "\$@"; do
    case "\$url" in
        */releases) echo '    "tag_name": "v9.9.9",' ;;
        */v9.9.9/*) file=\${url##*/} ;;
        -o) output=next ;;
        *) [ "\$output" = next ] && cp "$TEST_ROOT/../\$file" "\$url" ;;
    esac
done
EOF
    chmod +x bin/curl
    env -u ZDOTDIR HOME="$PWD/home" SHELL="$1" PATH="$PWD/bin:$PATH" bash "$TEST_ROOT/../scripts/install.sh"
}

count_in() {
    grep -cF 'source "$HOME/.gnarly/gnarly.sh"' "$1"
}

test_install_for_bash() {
    result=$(install_as /bin/bash)
    assertContains "$result" "installed successfully"
    assertContains "$result" "gnarly allow"
    assertTrue "[ -f home/.gnarly/gnarly.sh ]"
    assertTrue "[ -f home/.gnarly/VERSION ]"
    assertEquals 1 "$(count_in home/.bashrc)"
    assertFalse "Should not create a .zshrc" "[ -e home/.zshrc ]"
}

test_install_for_zsh() {
    result=$(install_as /bin/zsh)
    assertContains "$result" "source $PWD/home/.zshrc"
    assertEquals 1 "$(count_in home/.zshrc)"
    assertFalse "Should not create a .bashrc" "[ -e home/.bashrc ]"
}

test_install_for_both() {
    mkdir home
    echo "# mine" > home/.bashrc
    echo "# mine" > home/.zshrc
    install_as /bin/zsh > /dev/null
    assertEquals 1 "$(count_in home/.bashrc)"
    assertEquals 1 "$(count_in home/.zshrc)"
    assertEquals "Should keep what was there" "# mine" "$(head -n 1 home/.zshrc)"
}

test_install_twice() {
    install_as /bin/zsh > /dev/null
    install_as /bin/zsh > /dev/null
    assertEquals 1 "$(count_in home/.zshrc)"
}

# Load and run the tests
source "$SHUNIT_HOME/shunit2"
