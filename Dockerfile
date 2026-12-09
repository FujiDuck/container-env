# FROM：以 Ubuntu 26.04 LTS 作为基础镜像。
FROM ubuntu:26.04

# ENV：设置构建和容器运行时都可用的环境变量。
# pip 用清华镜像。
ENV PIP_INDEX_URL=https://pypi.tuna.tsinghua.edu.cn/simple
ENV TZ=Asia/Shanghai
# 把 Node.js 的命令目录加入 PATH，方便直接运行 node、npm 和两个 CLI。
ENV PATH=/usr/local/node/bin:$PATH

# RUN：切换 Ubuntu APT 源，并单独安装下载 Yazi 密钥所需的 curl。
# 保留仓库路径和 Ubuntu 版本，APT 仍会验证仓库签名。
RUN set -eu; \
    sed -i -E 's#https?://(archive|security|ports)\.ubuntu\.com/#http://mirrors.ustc.edu.cn/#g' \
        /etc/apt/sources.list.d/ubuntu.sources; \
    apt-get update; \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates curl; \
    sed -i 's#http://mirrors.ustc.edu.cn/#https://mirrors.ustc.edu.cn/#g' \
        /etc/apt/sources.list.d/ubuntu.sources; \
    rm -rf /var/lib/apt/lists/*

# RUN：下载并配置 Yazi 官方 APT 软件源。
RUN set -eu; \
    curl --fail --silent --show-error --location https://yazi-rs.github.io/builds/yazi-keyring.gpg \
        --output /usr/share/keyrings/yazi-keyring.gpg; \
    printf '%s\n' \
        'deb [signed-by=/usr/share/keyrings/yazi-keyring.gpg] https://yazi-rs.github.io/builds/ stable main' \
        > /etc/apt/sources.list.d/yazi.list

# RUN：安装开发工具、Yazi、TigerVNC 和 XFCE。
RUN set -eu; \
    apt-get update; \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        bash-completion bubblewrap build-essential cmake dbus-x11 file fonts-noto-cjk gdb git htop jq \
        libdbus-1-3 libegl1 libfontconfig1 libatomic1 libxcb-cursor0 libxcb-icccm4 libxcb-keysyms1 libxcb-shape0 \
        libxkbcommon-x11-0 ninja-build openssh-client pkg-config python3-dev python3 python3-pip python3-venv \
        python3-setuptools python3-wheel ripgrep sudo tigervnc-standalone-server tigervnc-tools \
        tree tzdata unzip vim wget xfce4 xfce4-terminal xubuntu-community-wallpapers \
        xubuntu-wallpapers yazi zip xz-utils; \
    rm -rf /var/lib/apt/lists/*

# RUN：从 Node.js 官方发布索引选择最新 LTS 版本并安装。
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

# RUN：配置 npm 全局镜像源，安装开发 CLI 并清理缓存。
RUN set -eu; \
    npm config set registry https://registry.npmmirror.com --location=global; \
    chmod 644 "$(npm config get globalconfig)"; \
    npm install --global --no-fund --no-audit --allow-scripts=@opencode/cli \
        @opencode/cli@latest @openai/codex@latest @colbymchenry/codegraph@1.6.7 @upstash/context7-mcp@4.9.2; \
    npm cache clean --force

# RUN：登录 Shell 重新设置 PATH 后，恢复 Node.js 和全局 npm 命令的路径。
RUN printf '%s\n' \
        'case ":$PATH:" in' '    *:/usr/local/node/bin:*) ;;' \
        '    *) export PATH="/usr/local/node/bin:$PATH" ;;' \
        'esac' > /etc/profile.d/node-path.sh

# RUN：为 root 配置 Bash、Yazi 和 VNC。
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

COPY agent_config/codex/config.toml /usr/local/share/agent-config/codex/config.toml
COPY agent_config/opencode/opencode.json /usr/local/share/agent-config/opencode/opencode.json

# 容器以 root 运行，预建项目目录。
RUN install -d /root/code

USER root
WORKDIR /root
CMD ["bash"]
