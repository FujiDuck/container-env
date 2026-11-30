# docker-enviroment

一个基于 Ubuntu 24.04 的 Docker 开发环境。多个项目可共享镜像 `container-enviroment:1.0`，每个项目使用一个独立命名的容器。镜像包含 Git、Python、Node.js、C/C++ 构建工具、Yazi、OpenCode 和 Codex CLI。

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

首次使用时，选择 `2. Create a container`，输入项目容器名（例如 `my-project`），再设置并确认密码。脚本会在镜像不存在时自动构建，已存在时直接复用。新容器统一使用 `dev` 登录；设置完成后，按提示再次输入刚设置的密码即可进入。可以在容器内的 `~/code` 目录工作。

容器名至少两个字符，以字母或数字开头，其余字符可以是字母、数字、`.`、`_` 或 `-`。同名容器即使已经停止，也不能重复创建。

## 菜单说明

| 编号 | 选项 | 行为 |
| --- | --- | --- |
| `1` | Enter a container | 选择容器并输入密码登录。容器已停止时会自动启动。 |
| `2` | Create a container | 按项目名创建容器，设置 `dev` 用户密码并进入。 |
| `3` | Delete a container | 选择容器，输入完整容器名确认删除。仍在运行的容器会被停止并删除。 |
| `4` | Rebuild image | 重新构建 `container-enviroment:1.0`。如果列出了旧容器，需要再次确认；只有构建成功后才会删除这些容器。首次没有镜像时，请使用选项 `2`。 |
| `5` | Quit | 退出脚本，不执行 Docker 操作。 |

在容器内输入 `exit` 可退出。由本次脚本启动的容器会停止但保留；进入前就已运行的容器不会被自动停止。脚本一次处理一个菜单操作，下次操作时重新运行即可。

> **数据提醒：** `~/code` 默认没有挂载到宿主机。停止容器不会丢失文件，但删除容器（包括重建镜像时确认删除的旧容器）会丢失只存放在该容器内的数据。删除或重建前请先备份重要文件。
