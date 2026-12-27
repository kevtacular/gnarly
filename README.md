# GNARLY - A Gnarlier Alias

Gnarly lets you define commands for a project in a `.gnarly.yml` file, and run
them by typing their names anywhere in that project.

## Requirements

### A shell: zsh, or bash 4 or later

On macOS, use zsh. It's the default shell there, and it needs no changes.

The bash that macOS comes with is version 3.2. It has no hook for commands that
are not found, so there you can't run a gnarly command by typing just its name,
only with [`gnarly run <command>`](#running-a-command-by-name). To use bash on
macOS, install a newer one with `brew install bash`, set your terminal to start
it, and make sure that your `.bash_profile` loads `.bashrc`, which is where the
installer adds gnarly.

In zsh, gnarly runs your commands in bash, so that a shared `.gnarly.yml` file
does the same thing for everyone. Any bash from version 3.2 will do for that,
including the one that macOS comes with.

### yq

`yq` must be on the `$PATH` before you install gnarly. Two different tools have
that name, and gnarly works with either:

| Tool                                                | Usually installed with                                   |
| --------------------------------------------------- | -------------------------------------------------------- |
| [mikefarah/yq](https://github.com/mikefarah/yq)     | `brew install yq`, `snap install yq` or a GitHub release |
| [kislyuk/yq](https://github.com/kislyuk/yq)         | `apt install yq` (Ubuntu, Debian) or `pip install yq`    |

For mikefarah/yq, use version 4.16 or later. The kislyuk one also needs
[jq](https://jqlang.org), which `apt` installs with it.

### Platforms

- **Tested on every change:** recent versions of Ubuntu and macOS, each with
  bash 5, zsh and both `yq` tools. On macOS, bash 5 comes from Homebrew. The
  bash 3.2 that macOS comes with is tested too, for what works with it.
- **Expected to work:** Ubuntu on WSL2, other Linux systems, and bash 4. The
  automatic tests don't cover these.
- **Not supported:** Windows without WSL, such as PowerShell or Git Bash.

## Installation

Once you have what's listed under [Requirements](#requirements), use the
`install.sh` script to install gnarly.

```bash
curl -sSL https://raw.githubusercontent.com/kevtacular/gnarly/master/scripts/install.sh | bash
```

This will install `gnarly` to `~/.gnarly` and add a few lines to your `.bashrc` or `.zshrc` (or both, if you have both) to source the script. Open a new terminal session for the changes to take effect.

Run the same command again to update to the latest release.

## Overview

Gnarly is similar to the aliases commonly used in shells such as bash, but the
alias definitions are stored in YAML files.

Gnarly works by defining a shell _hook_ that gets called whenever a command is
not found. For example, if you try to execute this command in your shell,
the shell will not likely find a matching executable:

```bash
$ gecho
command not found: gecho
```

With gnarly, we can define this command in a `.gnarly.yml` file like so:

```yaml
commands:
  gecho: echo "gecko"
```

Now, when the shell can't find a `gecho` executable, it calls the gnarly
hook (a function named `command_not_found_handle()` in bash and
`command_not_found_handler()` in zsh), which finds this command
in the `.gnarly.yml` file and executes the corresponding command. The first
time, you need to [allow the file](#allowing-a-config-file):

```bash
$ gnarly allow
Allowed /home/ada/myproj/.gnarly.yml
$ gecho
gecko
```

In this case, the gnarly alias didn't save much typing at the command line, but
it is possible to alias more complex bash scripts as well:

```yaml
commands:
  gecho: echo "gecko"
  sysinfo:
    script: |
      echo "=== System Information ==="
      uname -a
      echo -e "\n=== CPU Info ==="
      lscpu | grep -E "^(Model name|Architecture|CPU\(s\))"
      echo -e "\n=== Memory Info ==="
      free -h
      echo -e "\n=== Disk Usage ==="
      df -h
      echo -e "\n=== Distribution Info ==="
      cat /etc/os-release | grep -E "^(NAME|VERSION)="
```

Now the named script 'sysinfo' can be executed with a simple command:

```bash
$ sysinfo
=== System Information ===
Linux VENGEANCE 5.15.167.4-microsoft-standard-WSL2 #1 SMP Tue Nov 5 00:21:55 UTC 2024 x86_64 x86_64 x86_64 GNU/Linux

=== CPU Info ===
Architecture:                         x86_64
CPU(s):                               32
Model name:                           Intel(R) Core(TM) i9-14900KF

[... Etc. ...]
```

## Arguments

A command can name its arguments. Each one is required, and the script reads it
as a variable:

```yaml
commands:
  greet:
    args:
      - G_NAME
    script: |
      echo "Hello, $G_NAME!"
```

```bash
$ greet "Ada Lovelace"
Hello, Ada Lovelace!
```

Every command can also use `$1`, `$2` and `"$@"`, as in a function:

```yaml
commands:
  gst: git status "$@"
```

## Allowing a Config File

gnarly runs commands from a `.gnarly.yml` file only after you allow that file.
Otherwise, a repository that you clone could run its own code when you mistype
a command.

```bash
$ greet Ada
[ERROR] 'greet' was not run, because you haven't allowed /home/ada/myproj/.gnarly.yml
[ERROR] Read that file first. If you trust it, run: gnarly allow /home/ada/myproj/.gnarly.yml
$ gnarly allow /home/ada/myproj/.gnarly.yml
Allowed /home/ada/myproj/.gnarly.yml
$ greet Ada
Hello, Ada!
```

- You need to allow each file once, and again whenever it changes, whether you
  edited it or pulled a new version. gnarly then shows a `diff` command that
  lists the changes.
- `gnarly allow` without a file name allows the nearest file.
- When several files apply, as described in
  [Config File Search Path](#config-file-search-path), each needs its own
  approval. A command runs if the file that defines it is allowed.
- If a nearer file overrides a command and isn't allowed, gnarly says so. It
  doesn't run the version from a file further up instead.
- A file that `gnarly init` made is allowed until you change it.
- `gnarly deny` takes the approval back. It takes a file name too.
- `gnarly`, `gnarly --verbose` and `gnarly show` work without it, because they
  only read the file.
- In a CI job, run `bash ~/.gnarly/gnarly.sh allow` first.

This covers the `.gnarly.yml` file only. If a command starts another script in
the project, gnarly doesn't notice when that script changes.

gnarly keeps a copy of each allowed file in `~/.local/share/gnarly`, or in
`$XDG_DATA_HOME/gnarly` if that is set.

## Listing Commands

`gnarly` lists the names of the commands you can use in the current directory.
`gnarly --verbose` also shows what each one does: the `description` of a script
if it has one, or the first line of a simple command.

```yaml
commands:
  gst: git status "$@"
  deploy:
    description: Build the site and upload it to staging
    script: |
      ./build.sh
      ./upload.sh staging
```

```bash
$ gnarly --verbose
deploy: Build the site and upload it to staging
gst: git status "$@"
```

If commands come from more than one file, `gnarly --verbose` lists them under the
path of each file, nearest first. Overridden commands are left out.

## Running a Command by Name

`gnarly run <command> [arguments]` runs a command without waiting for the shell
to not find it. Use it when the name alone doesn't work:

- For a command with the same name as a program, such as `gnarly run test`.
- In a shell without the hook, such as the bash 3.2 that macOS comes with.
- In a script or a CI job, where `gnarly.sh` hasn't been sourced. It can be run
  directly there: `bash ~/.gnarly/gnarly.sh run deploy`. Config files are found
  only under `GNARLY_PATH`, which is your home directory unless you set it.

## What Commands Can and Can't Do

- Commands are bash scripts, in zsh too. They see the variables that you
  `export`, but in zsh not your shell functions, aliases or other variables.
- Commands run in a subshell, so `cd`, `export` and similar commands have no
  effect on the shell that you type in.
- gnarly runs only when the shell finds no alias, function, builtin or program
  with that name. A command named `test` needs `gnarly run test`.
- A command can call other gnarly commands, but not itself. If it calls its own
  name, it gets the command that it overrides, if there is one.
- Names that gnarly doesn't know go to the command-not-found handler that your
  shell had before `gnarly.sh` was sourced, such as the one on Ubuntu that
  suggests packages.

## Config File Search Path

As described in the Overview, the commands executable by `gnarly` are defined in
`.gnarly.yml` files.

`gnarly` uses the `.gnarly.yml` file in the current working directory and those in
all of its parent directories, as far up as `GNARLY_PATH` allows. It looks for a
command in the nearest file first, and then in each file further up. If no file
has the command, the result is the usual "command not found" message.

For example, say you have these two files:

```yaml
# /home/ada/.gnarly.yml
commands:
  gst: git status "$@"
  test: echo "This project has no tests"
```

```yaml
# /home/ada/myproj/.gnarly.yml
commands:
  test: ./run-tests.sh "$@"
  deploy: ./deploy.sh staging
```

Anywhere in `/home/ada/myproj`, such as in `/home/ada/myproj/src/app/profile`, you
can use `gst`, `deploy` and the project's own `gnarly run test`. In your other
directories, `gst` still works, `deploy` doesn't exist, and `gnarly run test` uses
the one in your home directory.

This way, you can keep personal commands in your home directory, and tailor
others to a project, where they're active only in that directory and its
subdirectories. Contrast this with bash aliases, which apply regardless of which
directory you are in. A project's file can be checked into version control and
shared with other team members as well.

A few details:

- A command runs in the directory that you're in, not in the one that has its
  file. Scripts can use `$GNARLY_CFG_DIR` for the latter.
- A command can extend the one that it overrides, by calling its own name. In the
  project above, `gst: git fetch && gst "$@"` would run the `gst` from your home
  directory after the fetch.
- If a nearer file can't be read, gnarly stops there, because that file may
  override the command.

## Initialize a Directory for Use With Gnarly

To initialize the current working directory with a `.gnarly.yml` file,
issue the following command:

```bash
$ gnarly init
Creating .gnarly.yml
```

This will create the `.gnarly.yml` file that is initialized with a single
`gecho` command that you can use to quickly test (and then replace with your
own commands).

The created `.gnarly.yml` file includes a helpful comment at the top that shows
the supported command definition formats.

## Environment Variables

### Overridable Settings

These environment variables are given default values by `gnarly.sh`, but can
be overridden from outside of `gnarly.sh` if desired.

| Name                 | Description                                                                                   | Default Value |
| -------------------- | --------------------------------------------------------------------------------------------- | ------------- |
| `GNARLY_DEBUG`       | Enables gnarly debug logging (`0` = off; any other value = on)                                | `0`           |
| `GNARLY_FILENAME`    | Name of the gnarly config file                                                                | `.gnarly.yml` |
| `GNARLY_PATH`        | A colon (:) separated list of allowed gnarly config file search paths                         | `$HOME`       |

Each `GNARLY_PATH` entry allows that directory and everything under it.

### Fixed Settings

These environment variables are set at the time `gnarly.sh` is sourced. Their values are determined automatically and
are not designed to be overridden outside of `gnarly.sh`.

Note that the `$GNARLY_HOME` variable must point to the location of the sourced `gnarly.sh` file. It is therefore
determined at the time of sourcing and is not intended to be specified outside of `gnarly.sh`. In this respect, it
is unlike other `*_HOME` environment variables with which you may be familiar.

| Name                 | Description                                                                                   | Value                                          |
| -------------------- | --------------------------------------------------------------------------------------------- | ---------------------------------------------- |
| `GNARLY_HOME`        | Full path to the gnarly installation directory; determined at the time `gnarly.sh` is sourced | `$(dirname "$(realpath "${BASH_SOURCE[0]}")")` |

### Dynamic Settings

These environment variables are set when gnarly runs a command. They can be useful to
reference within command definitions inside of a `.gnarly.yml` file.

| Name                 | Description                                                                                 |
| -------------------- | ------------------------------------------------------------------------------------------- |
| `GNARLY_CFG_DIR`     | Full path to the directory that holds the config file that defines the running command      |
| `GNARLY_CFG_FILE`    | Full path to the config file that defines the running command                               |

## Uninstalling

1. Remove the block that starts with `Gnarly configuration` from your `.bashrc`,
   your `.zshrc`, or both.
2. Remove the program, and its copies of the files that you allowed. If you set
   `XDG_DATA_HOME`, the copies are in `$XDG_DATA_HOME/gnarly` instead.

   ```bash
   rm -rf ~/.gnarly ~/.local/share/gnarly
   ```

3. Open a new terminal session.

This leaves the `.gnarly.yml` files in your projects alone.

## Running the tests

The tests use [shunit2](https://github.com/kward/shunit2). Install it with your package manager
(`apt install shunit2` or `brew install shunit2`), or unpack a copy into the `test` directory:

```bash
curl -fsSL https://github.com/kward/shunit2/archive/refs/tags/v2.1.8.tar.gz | tar xz -C test
```

Then run all of the test suites. They need bash 4 or later, so on macOS, run
`brew install bash` first:

```bash
test/run_tests.sh
```

The same tests run on Ubuntu and macOS for every pull request, as described under
[Platforms](#platforms).
