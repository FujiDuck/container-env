# 基础镜像
FROM ubuntu:26.04

# 全局构建和运行环境
# pip 安装使用清华镜像。
ENV PIP_INDEX_URL=https://pypi.tuna.tsinghua.edu.cn/simple
ENV TZ=Asia/Shanghai
# 将 Node.js 及其全局 npm 命令加入 PATH。
ENV PATH=/usr/local/node/bin:$PATH

# Ubuntu APT 源初始化
# 先临时使用 HTTP 镜像安装证书和 curl，再切换回 HTTPS。
# 仓库路径和 Ubuntu 版本保持不变，APT 仍会验证仓库签名。
RUN set -eu; \
    sed -i -E 's#https?://(archive|security|ports)\.ubuntu\.com/#http://mirrors.ustc.edu.cn/#g' \
        /etc/apt/sources.list.d/ubuntu.sources; \
    apt-get update; \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates curl; \
    sed -i 's#http://mirrors.ustc.edu.cn/#https://mirrors.ustc.edu.cn/#g' \
        /etc/apt/sources.list.d/ubuntu.sources; \
    rm -rf /var/lib/apt/lists/*

# Yazi APT 软件源
# 这一层只添加 Yazi 的签名密钥和软件源，不安装软件包。
RUN set -eu; \
    curl --fail --silent --show-error --location https://yazi-rs.github.io/builds/yazi-keyring.gpg \
        --output /usr/share/keyrings/yazi-keyring.gpg; \
    printf '%s\n' \
        'deb [signed-by=/usr/share/keyrings/yazi-keyring.gpg] https://yazi-rs.github.io/builds/ stable main' \
        > /etc/apt/sources.list.d/yazi.list

# 系统开发工具、图形桌面和运行库
RUN set -eu; \
    apt-get update; \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        bash-completion bubblewrap \
        build-essential cmake ninja-build pkg-config \
        gdb git openssh-client ripgrep \
        python3 python3-dev python3-pip python3-setuptools python3-venv python3-wheel \
        dbus-x11 libdbus-1-3 libegl1 libfontconfig1 libatomic1 \
        libxcb-cursor0 libxcb-icccm4 libxcb-keysyms1 libxcb-shape0 libxkbcommon-x11-0 \
        fonts-noto-cjk \
        tigervnc-standalone-server tigervnc-tools xfce4 xfce4-terminal ghostty \
        xubuntu-community-wallpapers xubuntu-wallpapers \
        yazi \
        file htop jq sudo tree tzdata unzip vim wget zip xz-utils; \
    rm -rf /var/lib/apt/lists/*

# Node.js LTS
# 从 Node.js 官方发布索引选择最新 LTS 版本，并按 CPU 架构安装。
RUN set -eu; \
    arch="$(dpkg --print-architecture)"; \
    case "$arch" in \
        amd64) node_arch=x64 ;; \
        arm64) node_arch=arm64 ;; \
        *) echo "Unsupported architecture: $arch" >&2; exit 1 ;; \
    esac; \
    node_version="$(curl --fail --silent --show-error --location https://nodejs.org/dist/index.json | \
        jq -r '[.[] | select(.lts != false) | .version][0] | ltrimstr("v")')"; \
    node_archive="node-v${node_version}-linux-${node_arch}.tar.xz"; \
    node_url="https://nodejs.org/dist/v${node_version}/${node_archive}"; \
    curl --fail --silent --show-error --location "$node_url" --output "/tmp/${node_archive}"; \
    mkdir -p /usr/local/node; \
    tar -xJf "/tmp/${node_archive}" --strip-components=1 -C /usr/local/node; \
    rm "/tmp/${node_archive}"

# Node.js 全局工具
# 使用 npm 国内镜像安装开发工具和 Agent CLI，然后清理缓存。
RUN set -eu; \
    npm config set registry https://registry.npmmirror.com --location=global; \
    chmod 644 "$(npm config get globalconfig)"; \
    npm install --global --no-fund --no-audit --allow-scripts=@opencode/cli \
        @opencode/cli@latest @openai/codex@latest @colbymchenry/codegraph@1.6.7 @upstash/context7-mcp@4.9.2; \
    npm cache clean --force

# 登录 Shell 的 Node.js PATH
RUN printf '%s\n' \
        'case ":$PATH:" in' '    *:/usr/local/node/bin:*) ;;' \
        '    *) export PATH="/usr/local/node/bin:$PATH" ;;' \
        'esac' > /etc/profile.d/node-path.sh

# root 的 Shell、Yazi 和图形环境默认配置
# .llmoxy.env 由 manager.py 在创建容器时生成，这里只在存在时加载。
RUN set -eu; \
    install -d -m 700 /root/.config/tigervnc /root/.config/yazi; \
    printf '%s\n' \
        '# yazi' 'function y() {' \
        '    local tmp="$(mktemp -t "yazi-cwd.XXXXXX")" cwd' \
        '    command yazi "$@" --cwd-file="$tmp"' \
        '    IFS= read -r -d "" cwd < "$tmp"' \
        '    [ -n "$cwd" ] && [ "$cwd" != "$PWD" ] && builtin cd -- "$cwd"' \
        '    rm -f -- "$tmp"' '}' 'function yazi() { y "$@"; }' \
        '# yazi end' >> /root/.bashrc; \
    printf '%s\n' '[mgr]' 'ratio = [1, 3, 0]' > /root/.config/yazi/yazi.toml; \
    printf '\n%s\n' 'export DISPLAY=:1' \
        'if [ -r "$HOME/.llmoxy.env" ]; then . "$HOME/.llmoxy.env"; fi' >> /root/.bashrc

# Agent 配置模板
COPY agent_config/codex/config.toml /usr/local/share/agent-config/codex/config.toml
COPY agent_config/opencode/opencode.json /usr/local/share/agent-config/opencode/opencode.json

# 容器默认运行配置
# 容器以 root 运行，并预先创建项目目录。
RUN install -d /root/code

USER root
WORKDIR /root
CMD ["bash"]
