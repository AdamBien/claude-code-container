# claude-code-container
 Run Claude Code in an isolated container on macOS using Apple's [container](https://github.com/apple/container) CLI. Ships Amazon Corretto 25 and Maven for Java development,   keeps OAuth and Bedrock tokens in the macOS Keychain, and persists Claude state in `~/.c3` on the host. Run it with Anthropic or Amazon  Bedrock.

# Anthropic Setup

Start the Apple container system services:

```
container system start
```

Create the host directory that persists Claude state across container runs. It is a bind mount rather than a named volume, so several containers can share it at the same time:

```
mkdir -p ~/.c3
```

Build the container image and tag it as `claude-code-container`:

```
container build -t claude-code-container
```

Generate a long-lived Claude Code OAuth token for your Anthropic account:

```
claude setup-token
```

Store the generated token in the macOS Keychain under the service name `claude-code-oauth` (you'll be prompted to paste it):

```
security add-generic-password -a "$USER" -s claude-code-oauth -w
```

# Amazon Bedrock Setup

The `bc3` script runs Claude Code against Anthropic models hosted on [Amazon Bedrock](https://docs.aws.amazon.com/bedrock/latest/userguide/what-is-bedrock.html) instead of the Anthropic API. It uses its own state directory, `~/.bc3`, so Bedrock and Anthropic sessions do not share history or settings. Create the directory once:

```
mkdir -p ~/.bc3
```

Enable access to the Claude models in the Bedrock console for the region set in `bc3` (`eu-central-1`). Model access is granted per model and region, and the model ID in `bc3` (`eu.anthropic.claude-opus-5-5`) only resolves where it is enabled.

Create a Bedrock API key (bearer token) for that account by following the [Bedrock API keys guide](https://docs.aws.amazon.com/bedrock/latest/userguide/api-keys.html). Store it in the macOS Keychain under the service name `aws-bearer-token-bedrock` (you'll be prompted to paste it):

```
security add-generic-password -a "$USER" -s aws-bearer-token-bedrock -w
```

For how Claude Code is configured against Bedrock, including environment variables, model selection, and IAM permissions, see the [Claude Code on Amazon Bedrock documentation](https://docs.claude.com/en/docs/claude-code/amazon-bedrock).

# Running

Put the `c3` script on your `PATH` with a symlink from inside this repository. A symlink keeps the command in sync when the script changes after a `git pull`:

```
ln -s "$PWD/c3" /usr/local/bin/c3
```

Use `sudo` if `/usr/local/bin` is not writable, or pick another directory on your `PATH` such as `~/bin`.

Then start Claude Code in the container from any project directory. The current directory is mounted at the same path, Claude state comes from `~/.c3`, and `~/.claude/skills` is mounted read-only:

```
c3
```

Arguments are passed through to `claude`. The script reads the OAuth token from the Keychain and exits if the lookup fails. It requires `~/.c3` and `~/.claude/skills` to exist on the host.

For Bedrock, link the `bc3` script the same way and run it. It works like `c3`, but reads the bearer token from the `aws-bearer-token-bedrock` Keychain item and keeps state in `~/.bc3`:

```
ln -s "$PWD/bc3" /usr/local/bin/bc3
bc3
```

# Additional Directories

Set `C3_DIR` to mount additional host directories read-only, and `C3_DIR_RW` to mount them read-write. Both take one directory or a colon-separated list, like `PATH`. Each directory is mounted at the same path as on the host, so Claude can address it with the path you use outside the container, and it is passed to `claude` with `--add-dir`, so it becomes an additional working directory. Relative paths are resolved to absolute ones:

```
C3_DIR=~/work/shared c3
C3_DIR=~/work/docs:~/work/reference C3_DIR_RW=~/work/other-project c3
```

Claude runs with `--dangerously-skip-permissions`, so it can change or delete anything in a `C3_DIR_RW` directory without asking. Prefer `C3_DIR` unless Claude has to write. List a directory in only one of the two variables. The directories must exist on the host, and their paths cannot contain a colon.

When both variables are unset or empty, no additional directory is mounted. Prefix the variables per invocation as shown above rather than exporting them, so they do not linger in the shell. If they were exported, `unset C3_DIR C3_DIR_RW` removes the mounts again. Only `c3` honors these variables, `bc3` does not.

# Agent-to-Agent Folder

Set `C3_A2A` to mount a host directory that several instances use to exchange files, such as briefs, findings, or handoff notes. It is mounted read-write at the same path as on the host and passed to `claude` with `--add-dir`. Both `c3` and `bc3` honor the variable, so Anthropic and Bedrock sessions can share one folder even though their state directories differ. The directory must exist on the host:

```
mkdir -p ~/.c3-a2a
C3_A2A=~/.c3-a2a c3
```

When `C3_A2A` is unset or empty, nothing is mounted. In `c3` it can be set together with `C3_DIR` and `C3_DIR_RW`.

The folder is only a transport. An instance reads it when asked to, or on a `/loop`, and is not notified about new files. Describe the convention the instances should follow, such as one file per message and the naming scheme, in `~/.c3/CLAUDE.md` or in a skill. Every instance started with the variable can write to the folder, and the other instances may act on what they find there.

# Parallel Instances

Run `c3` in several terminals to start multiple instances. All of them share the state in `~/.c3`, so history, memory, and settings are common. Two instances in the same directory edit the same working tree, so give each one its own checkout with `git worktree`:

```
git worktree add ../myproject-feature -b feature
cd ../myproject-feature && c3
```

Each container reserves 8 CPUs and 32 GB of memory. Lower the `-c` and `-m` values in `c3` if the runtime refuses to start additional instances.

# Alternative: Named Volume

Instead of the host directory, Claude state can live in a named volume managed by `container`. A volume is a disk image attached to the container's VM, so the state is not visible on the host filesystem. The trade-off is that a volume can be attached to only one container at a time. A second instance fails with `The storage device attachment is invalid`, so this approach does not support parallel instances.

Create the volume:

```
container volume create claude-code-container-state
```

Then replace the state mount in `c3`:

```
-v claude-code-container-state:/root/.claude \
```

To move existing volume state into the host directory, copy it once and remove the volume:

```
container run --rm -v claude-code-container-state:/src -v "$HOME/.c3:/dst" \
  claude-code-container cp -a /src/. /dst/
container volume delete claude-code-container-state
```

# Updating Claude Code

Claude Code is installed into the image at build time and the autoupdater is disabled. A plain `container build` reuses the cached install layer, because nothing in that step changes between builds. The Dockerfile declares two build arguments to control this. `CLAUDE_CACHEBUST` has no effect on the image, but a new value invalidates the install layer and everything after it, so passing a timestamp forces a fresh install while keeping the cached Corretto and Maven layer:

```
container build --build-arg CLAUDE_CACHEBUST=$(date +%s) -t claude-code-container
```

`CLAUDE_VERSION` selects the release and defaults to `latest`, the newest published build. It also accepts `stable`, a release that has been out for a while without known regressions, or an exact version. Pinning a version produces reproducible images, and changing it also invalidates the cache without the timestamp:

```
container build --build-arg CLAUDE_VERSION=2.1.332 -t claude-code-container
```

Inside a running container, `claude update` installs the current release for that container only. The change is lost when the container exits.
