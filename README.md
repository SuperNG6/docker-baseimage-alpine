# Alpine 基础镜像

`main` 用同一个 Dockerfile 和同一版本的官方 Alpine 构建两套镜像。默认使用 s6-overlay v2（2.2.0.3），通过 `-s6v3` 标签选择 s6-overlay v3。两套镜像均提供 `abc` 用户、`PUID`、`PGID`、`UMASK`、`with-contenv` 和 `FILE__` 密钥初始化。

## 选择镜像

Docker Hub 的 `superng6/alpine` 与 GHCR 的 `ghcr.io/superng6/alpine` 使用相同的标签规则。以 Alpine 3.25.1 为例：

| s6-overlay | 跟随最新版 | 跟随次版本 | 指定 Alpine 补丁版本 | Docker Mods |
| --- | --- | --- | --- | --- |
| v2 | `latest` | `3.25` | `3.25.1` | 支持 |
| v3 | `latest-s6v3` | `3.25-s6v3` | `3.25.1-s6v3` | 不支持 |

两套镜像均面向 `linux/amd64`、`linux/arm64`、`linux/arm/v7`、`linux/386` 和 `linux/ppc64le`。

```bash
docker pull superng6/alpine:latest
docker pull ghcr.io/superng6/alpine:latest-s6v3
docker run --rm superng6/alpine:latest cat /etc/alpine-release
docker run --rm superng6/alpine:latest-s6v3 cat /etc/alpine-release
```

下游 Dockerfile 可以继续使用 `FROM superng6/alpine:latest`，也可以改用 `FROM superng6/alpine:latest-s6v3`。要固定镜像内容，请使用 digest。即使 Alpine 补丁版本不变，s6-overlay 更新或手动重建也会更新对应标签。

## 本地构建

```bash
for variant in s6v2 s6v3; do
  docker build --build-arg VERSION="$(cat version.txt)" \
    --build-arg S6_VERSION="$variant" -t "local/alpine:$variant" .
done
bash .github/scripts/test-base-contract.sh local/alpine:s6v3
bash .github/scripts/test-version-check.sh
```

省略 `S6_VERSION` 时选择 `s6v2`。可通过 `--build-arg S6_OVERLAY_VERSION=3.2.3.2` 指定 v3 版本。共用文件位于 `root/common/`，变体文件分别位于 `root/s6v2/` 和 `root/s6v3/`。

## 自动发布

[发布工作流](.github/workflows/publish-s6v3.yml) 每天 10:30 UTC 从 `main` 运行。每月 1 日即使版本未变也会强制重建两套镜像，所有构建都会重新拉取基础镜像并禁用构建缓存。手动运行默认也只检查更新，勾选 `force` 可在版本不变时重建并发布两套镜像。

1. 从官方 Alpine 稳定标签、`version.txt` 和两仓四个 latest 镜像中选择最高的 Alpine 完整版本。v3 还会比较上游稳定版和两仓已安装的 s6-overlay v3 版本。
2. 任一镜像缺失或落后时，两套镜像使用同一提交、同一 Alpine 版本构建。先按 digest 上传，再试运行两个 amd64 候选镜像。v3 还须通过基础镜像契约与 docker-aria2 下游启动测试。
3. 两份清单均通过架构检查后，分别更新两仓标签，并同步 Dockerfile 默认版本、`version.txt` 和更新记录。

## 从 s6-overlay v2 迁移

为了让 v2 风格的下游镜像直接换 base 即可运行，v3 镜像做了以下兼容处理。`S6_STAGE2_HOOK` 可供下游自定义。兼容服务按 s6-rc 的依赖顺序启动。

- `/etc/cont-init.d`、`/etc/cont-finish.d` 下的脚本以及 `/etc/services.d` 下的 `run`/`finish` 即使是 `0644` 也会在启动时补上可执行权限。
- 保留 v2 的服务路径：`/var/run/s6/services/<服务名>` 指向 v3 的 `/run/service/<服务名>`，`s6-svc -r /var/run/s6/services/<服务名>` 这类命令继续可用。
- s6 工具除了位于 `/command` 和 `/usr/bin`，也链接到 `/bin`，`#!/bin/execlineb`、`/bin/s6-svc` 这类 v2 绝对路径继续可用。
- `FILE__NAME` 保留密钥文本的末尾换行，与 v2 一致。密码需要去掉末尾换行时，可以使用 `printf %s` 生成文件。
- 默认 `CMD` 通过上游 `with-contenv` 获取容器环境变量。服务通过命令名或 `/usr/bin/with-contenv` 启动时会应用 `UMASK`。
- `S6_CMD_WAIT_FOR_SERVICES_MAXTIME=0`：初始化脚本没有超时限制，与 v2 行为一致。

仍然存在的差异（完整的边界与已评估结论见 [docs/PRD.md](docs/PRD.md)）：

- 启动日志更精简（`S6_VERBOSITY=1`），不再逐个打印 `[cont-init.d] xx: executing...`；排查问题时可用 `-e S6_VERBOSITY=2` 打开。
- `/etc/fix-attrs.d` 在 s6-overlay v3 中已被弃用，且上游脚本在递归处理包含多个条目的目录时会失败，请改在 `cont-init.d` 脚本中使用 `chown`/`chmod`。
- `s6-svstat` 的文本输出多了 `pgid`（`up (pid N pgid N) ...`），解析该文本的脚本需要放宽匹配。
- `s6-svscanctl -t /var/run/s6/services` 不再可用，需要在容器内停止容器时请使用 `/run/s6/basedir/bin/halt`。

## 更新记录

<!-- releases -->

### 2026-12-21 更新
Alpine v3.25.1

### 2026-12-07 更新
Alpine v3.25.0

### 2026-11-21 更新
Alpine v3.24.4

### 2026-06-16 更新
Alpine v3.24.1

### 2026-06-10 更新
Alpine v3.24.0

### 2026-04-16 更新
Alpine v3.23.4

### 2026-01-28 更新
Alpine v3.23.3

### 2025-12-18 更新
Alpine v3.23.2

### 2025-12-04 更新
Alpine v3.23.0

### 2025-08-18 更新
Alpine v3.22.1

### 2025-05-01 更新
Alpine v3.22.0

### 2025-04-01 更新
Alpine v3.21.0

### 2024-10-01 更新
Alpine v3.20.0

### 2024-04-01 更新
Alpine v3.19.0

### 2023-10-01 更新
Alpine v3.18.0

历史记录汇总了合并前两个分支的更新，不代表每个旧版本都提供两套标签。
