#!/usr/bin/env bash

set -euo pipefail

case "$(uname -s)" in
  Linux*)
    machine=Linux
    ;;
  Darwin*)
    machine=macOS
    ;;
  *)
    echo "Error: Unsupported platform: $(uname -s)"
    exit 1
    ;;
esac

install_wezterm() {
  if ! command -v wezterm &> /dev/null; then
    echo "Installing WezTerm..."
    if [ "${machine}" = "Linux" ]; then
      curl -LO https://github.com/wez/wezterm/releases/download/20240203-110809-5046fc22/WezTerm-20240203-110809-5046fc22-Ubuntu20.04.AppImage
      chmod +x WezTerm-20240203-110809-5046fc22-Ubuntu20.04.AppImage
      if [ ! -d /usr/local/bin ]; then
        sudo mkdir -p /usr/local/bin
      fi
      sudo mv ./WezTerm-20240203-110809-5046fc22-Ubuntu20.04.AppImage /usr/local/bin/wezterm
    elif [ "${machine}" = "macOS" ]; then
      curl -LO https://github.com/wez/wezterm/releases/download/20240203-110809-5046fc22/WezTerm-macos-20240203-110809-5046fc22.zip
      unzip WezTerm-macos-20240203-110809-5046fc22.zip
      cp -r WezTerm-macos-20240203-110809-5046fc22/WezTerm.app /Applications/WezTerm.app
      rm WezTerm-macos-20240203-110809-5046fc22.zip
      rm -r WezTerm-macos-20240203-110809-5046fc22
    fi
    echo "WezTerm installed."
  else
    echo "WezTerm already installed."
  fi
}

install_mise() {
  if [ ! -d ${HOME}/.local/share/mise ]; then
    curl https://mise.run | sh
    eval "$(~/.local/bin/mise activate bash)"
    mise install -y
  fi
}

# mise installs each version in its own directory, so the plugin is a small script that asks mise for the current binary
# (resolved from HOME so that a project's mise.toml does not change it) instead of a symlink.
place_docker_cli_plugin() {
  local name="$1" tool="$2" bin="$3"
  local plugin="${HOME}/.docker/cli-plugins/docker-${name}"
  mkdir -p "$(dirname "${plugin}")"
  # Docker Desktop leaves symlinks into the removed Docker.app; writing through them would fail.
  [[ -L "${plugin}" ]] && rm -f "${plugin}"
  cat > "${plugin}" <<EOF
#!/bin/sh
# Placed by dotfiles scripts/02_install_dev_tools.sh. Runs ${bin} of ${tool} from the global mise.
bin=\$(cd "\${HOME}" && mise which ${bin}) || exit 1
exec "\${bin}" "\$@"
EOF
  chmod +x "${plugin}"
  echo "Placed ${plugin}."
}

install_docker() {
  if [ "${machine}" = "Linux" ]; then
    if ! command -v docker &> /dev/null; then
      echo "Installing docker..."
      curl -fsSL https://get.docker.com -o get-docker.sh
      sudo bash get-docker.sh
      rm get-docker.sh
      sudo groupadd -f docker
      sudo usermod -aG docker $USER
      newgrp docker
      sudo systemctl enable docker.service
      sudo systemctl enable containerd.service
      echo "docker installed."
    fi
    echo "Installing docker compose..."
    DOCKER_CONFIG=${DOCKER_CONFIG:-$HOME/.docker}
    mkdir -p $DOCKER_CONFIG/cli-plugins
    curl -SL https://github.com/docker/compose/releases/download/v2.29.7/docker-compose-linux-$(uname -m) -o $DOCKER_CONFIG/cli-plugins/docker-compose
    chmod +x $DOCKER_CONFIG/cli-plugins/docker-compose
    echo "docker compose installed."
  elif [ "${machine}" = "macOS" ]; then
    # colima, lima, docker-cli, docker-compose and buildx come from the global mise (.config/mise/config.toml).
    place_docker_cli_plugin compose docker-compose docker-compose
    place_docker_cli_plugin buildx aqua:docker/buildx docker-cli-plugin-docker-buildx
  fi
}

install_typos_lsp() {
  if ! command -v typos-lsp &> /dev/null; then
    echo "Installing typos-lsp..."
    mkdir -p ${HOME}/bin
    if [ "${machine}" = "Linux" ]; then
      curl -fsSL https://github.com/tekumara/typos-lsp/releases/download/v0.1.27/typos-lsp-v0.1.27-x86_64-unknown-linux-gnu.tar.gz \
        | tar xz -C ${HOME}/bin
    elif [ "${machine}" = "macOS" ]; then
      curl -fsSL https://github.com/tekumara/typos-lsp/releases/download/v0.1.27/typos-lsp-v0.1.27-aarch64-apple-darwin.tar.gz \
        | tar xz -C ${HOME}/bin
    fi
    echo "typos-lsp installed."
  else
    echo "typos-lsp already installed."
  fi
}

# awscli cannot be installed without Rosetta 2 on macOS with mise
install_awscli() {
  if ! command -v aws &> /dev/null; then
    echo "Installing awscli..."
    if [ "${machine}" = "Linux" ]; then
      curl "https://awscli.amazonaws.com/awscli-exe-linux-$(uname -m).zip" -o "awscliv2.zip"
      unzip -u awscliv2.zip
      rm awscliv2.zip
      sudo ./aws/install
      rm -r ./aws
    elif [ "${machine}" = "macOS" ]; then
      brew install awscli
    fi
    echo "awscli installed."
  else
    echo "awscli already installed."
  fi
}

install_gems() {
  echo "Installing RuboCop and Ruby LSP..."
  gem install rubocop ruby-lsp
  echo "RuboCop and ruby-lsp installed."
}

install_npm_packages() {
  echo "Installing npm packages..."
  aube add -g \
    @fission-ai/openspec \
    @fsouza/prettierd \
    @microsoft/compose-language-service \
    @typespec/compiler \
    @vue/language-server \
    @vue/typescript-plugin \
    dockerfile-language-server-nodejs \
    eslint_d \
    markdown-toc \
    markdownlint-cli2 \
    pm2 \
    postcss \
    sql-language-server \
    stylelint \
    stylelint-config-recommended-scss \
    stylelint-config-standard \
    stylelint-order \
    stylelint-scss \
    typescript \
    typescript-language-server \
    vscode-jsonrpc \
    vscode-langservers-extracted \
    yaml-language-server
  echo "npm packages installed."
}

install_wezterm & pids+=($!)
install_mise & pids+=($!)
install_docker & pids+=($!)
install_typos_lsp & pids+=($!)

rv=0
for pid in "${pids[@]}"; do
  wait "$pid" || rv=1
done
if [ "$rv" -ne 0 ]; then
  echo "Error: Failed to install some dependencies."
  exit "$rv"
fi

eval "$(~/.local/bin/mise activate bash)"
export PATH="$HOME/.local/share/mise/shims:$PATH"
install_awscli & pids+=($!)
install_gems & pids+=($!)
install_npm_packages & pids+=($!)

rv=0
for pid in "${pids[@]}"; do
  wait "$pid" || rv=1
done
if [ "$rv" -ne 0 ]; then
  echo "Error: Failed to install some dependencies."
  exit "$rv"
fi

mkdir -p ${HOME}/Pictures/codesnap
echo "codesnap directory created."

echo "Setup complete."
