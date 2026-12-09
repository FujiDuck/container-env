# docker-enviroment

一个基于 Ubuntu 26.04 LTS 的 Docker 开发环境。多个项目可共享镜像 `container-environment:1.2`，每个项目使用一个独立命名的容器。镜像包含 Git、Python、Node.js、C/C++ 构建工具、中文字体、PySide6/X11 运行库、Yazi、OpenCode 和 Codex CLI。

## 运行条件

- 宿主机已安装 Python 3.7 或更高版本，无需额外安装 Python 包。
- 已安装并启动 Docker Desktop 或 Docker Engine，当前用户能够执行 `docker info`。Windows 上请使用 Linux 容器模式。
- 首次构建需要联网，镜像支持 `amd64` 和 `arm64`。

## 快速开始

在包含 `Dockerfile` 和 `manager.py` 的项目根目录运行：

```bash
python3 manager.py
```

Windows 可在 PowerShell 中运行 `py manager.py`。

首次使用时，选择 `2. Create a container`，输入项目容器名（例如 `my-project`），按提示填写或跳过宿主机项目目录，再设置并确认 root 密码。该密码同时用于 VNC 连接。接下来可以输入 LLMOXY API Key，也可以直接回车跳过。创建时输入的密码和 Key 都会显示星号。脚本会在镜像不存在时自动构建，已存在时直接复用。容器以 root 运行，创建后直接进入。

容器名至少两个字符，以字母或数字开头，其余字符可以是字母、数字、`.`、`_` 或 `-`。同名容器即使已经停止，也不能重复创建。

镜像和管理脚本创建的容器均以 `root` 运行。在 VS Code 的命令面板选择 **Dev Containers: Attach to Running Container...**，选中项目容器并打开 `/root/code/<项目目录名>`。

## 挂载项目目录

看到 `Mount host project directory [Enter to skip]:` 时，输入宿主机上的项目目录，例如 `~/project/my-project`、`../my-project` 或 `C:\Users\你的用户名\projects\my-project`。相对路径以运行脚本时的工作目录为准。路径有空格时直接输入，无需加引号。

- 目录不存在时，脚本会显示完整路径。输入 `y` 可创建目录及缺失的父目录，直接回车可返回重新输入。
- 在目录提示处直接回车可跳过挂载，此时 `~/code` 存放在容器内。
- 项目目录会挂载到 `~/code` 下的同名子目录。例如，宿主机目录 `~/project/JdBuyer` 挂载后可在容器内通过 `cd ~/code/JdBuyer` 访问。挂载可读写，容器里的修改和删除会同步反映到宿主机。重新进入容器时会沿用创建时的挂载。
- 在原生 Linux 上，容器内 root 对宿主机目录的访问仍受 Docker 和宿主机权限配置影响；脚本不会更改宿主机文件所有权。
- 已有容器如需添加挂载，请先复制原有的项目文件，再创建新容器并选择宿主机目录。

## 使用 LLMOXY 网关

创建容器时输入的 Key 会以明文保存在容器内的 `/root/.llmoxy.env`，文件权限为 `600`。交互式 Bash 会自动加载 `API_KEY`。停止并重新进入同一个容器后仍然有效；删除容器后，新建时需要重新输入。

输入 Key 时，脚本会把镜像内的配置模板安装到 root 的家目录：

- `agent_config/codex/config.toml` → `/root/.codex/config.toml`
- `agent_config/opencode/opencode.json` → `/root/.config/opencode/opencode.json`

两个配置文件都只引用 `API_KEY`，不保存密钥本身。直接回车跳过 Key 时，模板留在镜像的模板目录。仓库中的模板修改后，需重建镜像才能用于新容器。

## 通过 VNC 使用 XFCE 桌面

管理脚本默认在创建容器时启动 TigerVNC 和 XFCE，重新进入时会启动或复用桌面会话，并打印 `vnc://127.0.0.1:<端口>`。端口由 Docker 分配，仅绑定宿主机回环地址。用 Mac 的「屏幕共享」连接时，输入创建容器时设置的 root 密码，即可看到 XFCE 桌面。VNC 认证只使用密码的前 8 个字节。

可以从 XFCE 桌面打开终端并启动 PySide6 程序，也可以在管理脚本打开的终端中启动。镜像的 `~/.bashrc` 会设置 `export DISPLAY=:1`，程序窗口会显示在同一个 XFCE 桌面上。

## 菜单说明

| 编号 | 选项 | 行为 |
| --- | --- | --- |
| `1` | Enter a container | 选择容器并以 root 进入。容器已停止时会自动启动。 |
| `2` | Create a container | 按项目名创建容器，设置 root/VNC 共用密码并以 root 进入。 |
| `3` | Delete a container | 选择容器，输入完整容器名确认删除。仍在运行的容器会被停止并删除。 |
| `4` | Rebuild image | 构建 `container-environment:1.2`。镜像不存在时，确认后直接构建。如果列出了旧容器，需要再次确认，构建成功后才会删除这些容器。 |
| `5` | Quit | 退出脚本，不执行 Docker 操作。 |

在容器内输入 `exit` 可退出。由本次脚本启动的容器会停止但保留；进入前就已运行的容器不会被自动停止。脚本一次处理一个菜单操作，下次操作时重新运行即可。

> **数据提醒：** 停止容器会保留文件。删除容器（包括重建镜像时确认删除的旧容器）会丢失只存放在该容器内的数据。挂载到 `~/code` 的文件保留在宿主机目录中。
