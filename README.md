# inuatsu’s dotfiles

[![Build on Ubuntu x86_64](https://github.com/inuatsu/dotfiles/actions/workflows/ubuntu_x86-64_build.yml/badge.svg)](https://github.com/inuatsu/dotfiles/actions/workflows/ubuntu_x86-64_build.yml)
[![Build on macOS](https://github.com/inuatsu/dotfiles/actions/workflows/macos_arm64_build.yml/badge.svg)](https://github.com/inuatsu/dotfiles/actions/workflows/macos_arm64_build.yml)

Dotfiles for Ubuntu (or Ubuntu-based distros) and macOS

## Installation

Clone this repository and execute install.sh.

```bash
git clone https://github.com/inuatsu/dotfiles.git
cd dotfiles
bash install.sh
```

> [!CAUTION]
>
> Install on your own risk!
> Please review the code and understand what it does before executing install.sh.

### Give it a try on Docker

You can give it a try on Docker container before installation.

```bash
git clone https://github.com/inuatsu/dotfiles.git
cd dotfiles
docker compose run --build --rm test /bin/zsh
```

After zsh is opened on the container,
hit the command below to start installation on the container.

```bash
cd dotfiles
bash install.sh
```

Get a cup of ☕ or 🍵 while waiting for setup completion. It takes about 5 minutes.

After setup finished, execute `zsh -l` and you can try it out.

> [!WARNING]
> On arm64 macOS, it may be necessary to use VM with [lima](https://github.com/lima-vm/lima) to successfully install everything on docker.
> Refer to the following steps to run docker on VM with lima.
>
> 1. Install lima with homebrew.
>
>    ```bash
>    brew install lima
>    ```
>
> 2. Create configuration file of VM.
>
>    ```bash
>    cat << 'EOF' > jammy-amd64.yaml
>    cpus: 4
>    memory: "10GiB"
>    disk: "50GiB"
>
>    arch: "x86_64"
>    images:
>    - location: "https://cloud-images.ubuntu.com/jammy/current/jammy-server-cloudimg-amd64.img"
>      arch: "x86_64"
>    EOF
>    ```
>
> 3. Validate the format of created yaml file.
>
>    ```bash
>    limactl validate jammy-amd64.yaml
>    ```
>
> 4. Start VM (this command takes a few minutes to complete).
>
>    ```bash
>    limactl start --tty=false jammy-amd64.yaml
>    ```
>
> 5. Login to VM.
>
>    ```bash
>    limactl shell jammy-amd64
>    ```
>
> 6. Install docker and docker compose on VM.
>
>    ```bash
>    sudo apt-get update
>    sudo apt-get install ca-certificates curl
>    sudo install -m 0755 -d /etc/apt/keyrings
>    sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
>    sudo chmod a+r /etc/apt/keyrings/docker.asc
>    echo \
>      "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu \
>      $(. /etc/os-release && echo "$VERSION_CODENAME") stable" | \
>      sudo tee /etc/apt/sources.list.d/docker.list > /dev/null
>    sudo apt-get update
>    sudo apt-get install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
>    ```
>
> 7. Clone this repository.
>
>    ```bash
>    git clone https://github.com/inuatsu/dotfiles.git
>    ```
>
> 8. Start docker container.
>
>    ```bash
>    cd dotfiles
>    sudo docker compose run --build --rm test /bin/zsh
>    ```
>
> After finished using the VM, remove it with the following commands.
>
> ```bash
> limactl stop jammy-amd64
> limactl delete jammy-amd64
> ```

### Files rendered from 1Password (macOS)

Files under `templates/` contain [secret references](https://developer.1password.com/docs/cli/secret-reference-syntax/) (`op://...`)
instead of private values, and `scripts/03_render_templates.sh` renders them with `op inject`.
Rendering is skipped when no 1Password account is available (e.g. on CI).

1. In the 1Password app, turn on **Settings > Developer > Integrate with 1Password CLI**.
2. Create the items referenced by the templates (e.g. `op://Employee/aws-sso-config/start_url`).
3. Run `bash scripts/03_render_templates.sh` (also run by `install.sh`). Re-run it after editing a template.

### GitHub authentication with ghtkn (macOS)

`gh` and Git use short-lived GitHub App user access tokens from [ghtkn](https://github.com/suzuki-shunsuke/ghtkn)
instead of tokens stored by `gh` or the keychain.

The agent stays locked, so other processes can't get tokens from it. `ghtkn-op` (`.config/ghtkn-wrapper/ghtkn-op`)
reads the agent passphrase from 1Password with the 1Password SDK, unlocks the agent only while a token is fetched, and
locks it again. The 1Password app asks for Touch ID each time, as it does for aws-sso.

The 1Password app names only the terminal when it asks for Touch ID, so `ghtkn-op` and `gcloud-op` first post a macOS
notification with the operation, the folder, and the calling processes (Notification Center keeps it). A Touch ID prompt
without that notification came from something else. Set Script Editor's notifications to Persistent to keep them on screen.
`.config/aws-sso-wrapper/bin/aws-sso` posts the same notification before running aws-sso, which reads 1Password itself.

- `scripts/04_setup_ghtkn.sh` starts the ghtkn agent at login (launchd), builds `ghtkn-op` into `~/.local/share/ghtkn-op`,
  and makes `.config/ghtkn-wrapper/git-credential.sh` the only Git credential helper for GitHub.
- `.config/ghtkn-wrapper/bin/gh` runs `gh` with a token from `ghtkn-op exec`. It comes first in `PATH` via `.zshrc` and
  mise's `env._.path`. Git asks for a token (`get`) through `ghtkn-op run`.
- Store the agent passphrase in 1Password as `op://Employee/ghtkn agent passphrase/password`. The 1Password account comes
  from `templates/ghtkn/op-account.tpl` (rendered to `~/.config/ghtkn/op-account`), or from `GHTKN_OP_ACCOUNT`.
- In case the agent is left unlocked by hand, it locks itself when the screen is locked or the Mac wakes from sleep
  (`.config/ghtkn-wrapper/lock-when-away.sh`, LaunchAgent `local.ghtkn-lock-when-away`, every 30 seconds).
- When a token expires (8 hours), `gh` and Git say so; run `ghtkn auth` (add the app name for other apps, e.g.
  `ghtkn auth inuatsu-ghtkn`). `.config/ghtkn-wrapper/bin/ghtkn` runs `ghtkn auth` through `ghtkn-op`, so there is
  nothing to unlock by hand. The Git credential helper stops Git from asking for a user name when it has no token.
- mise's GitHub requests (`credential_command`) get no token while the agent is locked and go unauthenticated.

### Google Cloud authentication from 1Password (macOS)

`gcloud` reads user credentials from a 1Password document instead of its credential store (`~/.config/gcloud/credentials.db`).

- `.config/gcloud-wrapper/bin/gcloud` runs `gcloud-op` (`.config/gcloud-wrapper/gcloud-op`, built into
  `~/.local/share/gcloud-op` by `scripts/07_setup_gcloud_op.sh`). It comes first in `PATH` like the `gh` wrapper.
- `gcloud-op` reads the document with the 1Password SDK (the 1Password app asks for Touch ID each time, as for aws-sso),
  writes it to a private temporary directory, passes it to gcloud via `CLOUDSDK_AUTH_CREDENTIAL_FILE_OVERRIDE`, and deletes
  it when gcloud exits, together with `access_tokens.db` (access tokens valid for an hour).
- The wrapper also sets `CLOUDSDK_CORE_DISABLE_FILE_LOGGING=true`: gcloud's debug logs otherwise keep token responses,
  refresh tokens included, under `~/.config/gcloud/logs`.
- The document defaults to `gcloud credentials` in the personal vault, which the SDK calls `Personal` (the CLI calls it
  `Private`; `GCLOUD_OP_ITEM` / `GCLOUD_OP_VAULT` override them).
  The account is the personal account `my.1password.com`, whose UUID the setup script writes to `~/.config/gcloud-op/account`
  (`GCLOUD_OP_ACCOUNT` overrides it with an account name or UUID).
- To create it: `gcloud auth application-default login`, then
  `op document create ~/.config/gcloud/application_default_credentials.json --title "gcloud credentials" --account my.1password.com --vault Private`,
  and delete the JSON file.

### Docker login to Amazon ECR (macOS)

`docker` gets ECR tokens from [amazon-ecr-credential-helper](https://github.com/awslabs/amazon-ecr-credential-helper)
with the AWS credentials of the calling process, instead of tokens stored in the keychain by `docker login`.

- `scripts/05_setup_docker_ecr.sh` sets `credHelpers` to `ecr-login-sso` in `~/.docker/config.json` for one registry per
  AWS account in `aws-sso list`, in the account's default region. It replaces the ECR entries each time, so re-run it
  when accounts are added or removed. Don't `docker login` to ECR: it would store the token in the keychain again.
  It also drops a `credsStore` of `ecr-login`, or one whose helper is gone (Docker Desktop's `desktop`), which would
  make even public pulls fail.
- `ecr-login-sso` is `~/.local/bin/docker-credential-ecr-login-sso`, which the script writes. It hands over to
  `docker-credential-ecr-login` only when `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` and `AWS_SESSION_TOKEN` are all
  set (inside `aws-sso exec`) and fails otherwise, because ecr-login would fall back to the default credential chain and
  silently use a long-lived key in `~/.aws/credentials`.
- The helper sets `AWS_ECR_DISABLE_CACHE=true` itself (also in `.zshrc` and mise's `[env]`), so tokens are not cached
  under `~/.ecr`.
- Run Docker through aws-sso for the registry's account, e.g. `aws-sso exec --profile <profile> -- docker pull <image>`.

### Daily scan for credentials left on this machine (macOS)

[betterleaks](https://github.com/betterleaks/betterleaks) scans the places where tools and shells tend to leave
credentials behind: shell startup files and histories, `~/.viminfo`, `~/.config`, `~/.aws`, `~/.docker`, `~/.local/state`,
Claude Code settings, LaunchAgents and so on. Claude Code transcripts are left out because they are mostly false positives.

- `.config/betterleaks/scan.sh` writes only rule IDs, file locations and a SHA-256 prefix of each value to
  `~/.local/state/betterleaks/last-scan.txt` (never the values) and shows a notification when it finds something. Run it by hand with `mise run secrets:scan`.
- `scripts/06_setup_secret_scan.sh` runs it every day at 12:30 (LaunchAgent `local.betterleaks-scan`, log in
  `~/Library/Logs/betterleaks-scan.log`).
- Known false positives go in `.config/betterleaks/ignore.tsv` as `<rule id><TAB><path regex>[<TAB><sha256 prefix of the value>]`.
  Keep each entry to one rule and one file. The sha256 prefix is the one in `last-scan.txt`; with it, only that value is ignored even if it moves.
  Entries that should not be published go in `~/.local/state/betterleaks/ignore.local.tsv` (same format, not in this repository).

### Daily check for changes to the credential tooling (macOS)

Something running as this user could rewrite the wrappers, `ghtkn-op` or `gcloud-op`, or add a LaunchAgent, and catch
credentials the next time you approve Touch ID. That can't be prevented here, but `.config/tamper-check/check.sh` notices it:

- the dotfiles have no uncommitted changes, and local `main` matches `main` on GitHub
- the links made by `scripts/01_link.sh` still point into the dotfiles
- `ghtkn-op` and `gcloud-op` are byte for byte what their sources build to (built with `-trimpath -buildvcs=false`, which is reproducible)
- LaunchAgents and the dotfiles' Git hooks match the ones last accepted (`~/.local/state/tamper-check/baseline.txt`)

`scripts/06_setup_secret_scan.sh` runs it every day at 12:35 (LaunchAgent `local.tamper-check`, log in
`~/Library/Logs/tamper-check.log`); run it by hand with `mise run tamper:check`. After adding a LaunchAgent yourself,
run `~/.config/tamper-check/check.sh --accept`. Work in progress on dotfiles is reported too, as uncommitted changes.

## Toolboxes

- [starship](https://starship.rs/) : Shell prompt
- [mise](https://mise.jdx.dev/) : Manage languages, language servers and more
- [sheldon](https://sheldon.cli.rs/) : Shell plugin manager
- [NeoVim](https://neovim.io/) : text editor
  - [NvChad](https://nvchad.com/) : Base configuration
  - [lazy.nvim](https://lazy.folke.io/) : Plugin manager
  - [nvim-lspconfig](https://github.com/neovim/nvim-lspconfig) : LSP configuration
  - [conform.nvim](https://github.com/stevearc/conform.nvim) : Formatter configuration
  - [nvim-lint](https://github.com/mfussenegger/nvim-lint) : Linter configuration
  - [fidget.nvim](https://github.com/j-hui/fidget.nvim) : LSP/formatter/linter progress notification
  - [nvim-dbee](https://github.com/kndndrj/nvim-dbee) : Database client
  - [codesnap.nvim](https://github.com/mistricky/codesnap.nvim) : Code snapshot

## Highlights

- In my setup I don't use Mason to install linters, formatters and language servers.
  Most of them are installed by mise or aube.
- When opening Python files, it searches appropriate project root
  and automatically activates the virtual environment of the project using
  [venv-selector.nvim](https://github.com/linux-cultist/venv-selector.nvim/tree/regexp)
  - LSP (pyright) uses the project's virtual environment
    to provide autocompletion and definition lookup
  - Linters (flake8/mypy/ruff) and formatters (black/isort/ruff)
    in the project's virtual environment are used if exists,
    otherwise global ones are used.
    If you don't install linters and formatters globally,
    only the ones installed in the virtual environment is used, that is,
    if you install black/flake8/isort/mypy in the virtual environment,
    only black/flake8/isort/mypy are used,
    and if you install mypy/ruff in the virtual environment,
    only mypy and ruff are used.
    - I customised in such a way,
      because in some project black/flake8/isort/mypy are used as linters/formatters,
      and in another project mypy/ruff are used.
    - Same strategy is applied to JavaScript/TypeScript linters/formatters (biome/eslint/prettier)

## Feedback/Suggestions

Feedback and suggestions are welcome!
Please feel free to open an issue or pull request.

## Preview

<https://github.com/user-attachments/assets/255dc733-f4bb-45bb-a2cd-c9f1ec794d76>

## License

[MIT License](LICENSE)
