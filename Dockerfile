# FROM：以 Ubuntu 24.04 作为基础镜像。
FROM ubuntu:24.04

# ENV：设置构建和容器运行时都可用的环境变量。
# npm 用 npmmirror，pip 用清华镜像。
ENV NPM_CONFIG_REGISTRY=https://registry.npmmirror.com
ENV PIP_INDEX_URL=https://pypi.tuna.tsinghua.edu.cn/simple
# 把 Node.js 的命令目录加入 PATH，方便直接运行 node、npm 和两个 CLI。
ENV PATH=/usr/local/node/bin:$PATH

# RUN：切换 Ubuntu APT 源，并单独安装下载 Yazi 密钥所需的 curl。
# 保留仓库路径和 Ubuntu 版本，APT 仍会验证仓库签名。
RUN set -eu; \
    sed -i -E 's#https?://(archive|security|ports)\.ubuntu\.com/#http://mirrors.ustc.edu.cn/#g' \
        /etc/apt/sources.list.d/ubuntu.sources; \
    apt-get update; \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        ca-certificates \
        curl; \
    sed -i 's#http://mirrors.ustc.edu.cn/#https://mirrors.ustc.edu.cn/#g' \
        /etc/apt/sources.list.d/ubuntu.sources; \
    rm -rf /var/lib/apt/lists/*

# RUN：下载并配置 Yazi 官方 APT 软件源。
RUN set -eu; \
    curl --fail --silent --show-error --location \
        https://yazi-rs.github.io/builds/yazi-keyring.gpg \
        --output /usr/share/keyrings/yazi-keyring.gpg; \
    printf '%s\n' \
        'deb [signed-by=/usr/share/keyrings/yazi-keyring.gpg] https://yazi-rs.github.io/builds/ stable main' \
        > /etc/apt/sources.list.d/yazi.list

# RUN：安装其余开发工具和 Yazi。
RUN set -eu; \
    apt-get update; \
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
        bash-completion \
        bubblewrap \
        build-essential \
        cmake \
        file \
        gdb \
        git \
        htop \
        jq \
        libatomic1 \
        ninja-build \
        openssh-client \
        pkg-config \
        python3 \
        python3-pip \
        python3-venv \
        ripgrep \
        sudo \
        tree \
        unzip \
        vim \
        wget \
        yazi \
        zip \
        xz-utils; \
    rm -rf /var/lib/apt/lists/*

# RUN：从 Node.js 官方发布索引选择最新 LTS 版本并安装。
RUN set -eu; \
    arch="$(dpkg --print-architecture)"; \
    case "$arch" in \
        amd64) node_arch=x64 ;; \
        arm64) node_arch=arm64 ;; \
        *) echo "Unsupported architecture: $arch" >&2; exit 1 ;; \
    esac; \
    node_version="$(curl --fail --silent --show-error --location https://nodejs.org/dist/index.json | jq -r '[.[] | select(.lts != false) | .version][0] | ltrimstr("v")')"; \
    node_archive="node-v${node_version}-linux-${node_arch}.tar.xz"; \
    node_url="https://nodejs.org/dist/v${node_version}/${node_archive}"; \
    curl --fail --silent --show-error --location "$node_url" --output "/tmp/${node_archive}"; \
    mkdir -p /usr/local/node; \
    tar -xJf "/tmp/${node_archive}" --strip-components=1 -C /usr/local/node; \
    rm "/tmp/${node_archive}"

# RUN：通过 npm 安装开发 CLI，然后清理 npm 缓存。
RUN set -eu; \
    npm install --global --no-fund --no-audit \
        @opencode/cli@latest \
        @openai/codex@latest \
        @colbymchenry/codegraph@1.6.7 \
        @upstash/context7-mcp@4.9.2; \
    npm cache clean --force

# RUN：登录 Shell 重新设置 PATH 后，恢复 Node.js 和全局 npm 命令的路径。
RUN printf '%s\n' \
        'case ":$PATH:" in' \
        '    *:/usr/local/node/bin:*) ;;' \
        '    *) export PATH="/usr/local/node/bin:$PATH" ;;' \
        'esac' > /etc/profile.d/node-path.sh

# RUN：在系统骨架目录中写入 Bash/Yazi 配置。
RUN set -eu; \
    mkdir -p /etc/skel/.config/yazi; \
    printf '%s\n' \
        '# yazi' \
        'function y() {' \
        '    local tmp="$(mktemp -t "yazi-cwd.XXXXXX")" cwd' \
        '    command yazi "$@" --cwd-file="$tmp"' \
        '    IFS= read -r -d "" cwd < "$tmp"' \
        '    [ -n "$cwd" ] && [ "$cwd" != "$PWD" ] && builtin cd -- "$cwd"' \
        '    rm -f -- "$tmp"' \
        '}' \
        'function yazi() { y "$@"; }' \
        '# yazi end' >> /etc/skel/.bashrc; \
    printf '%s\n' '[mgr]' 'ratio = [1, 3, 0]' > /etc/skel/.config/yazi/yazi.toml

# 默认以 root 启动，普通用户由 start 脚本在容器运行后创建。
WORKDIR /root
CMD ["bash"]
