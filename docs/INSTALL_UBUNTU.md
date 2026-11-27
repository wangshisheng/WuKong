# 在 Ubuntu 上使用 WuKong

> 适用于 Ubuntu 20.04 / 22.04 / 24.04（也适用于 Debian 12、以及 WSL2 里的 Ubuntu）。
> 方式一（Docker）全程约 20–40 分钟；方式二（原生 R + renv）同样可行，且比 Windows 顺畅。

---

## 方式一：Docker（推荐）

### 1. 装 Docker Engine 和 compose 插件

```bash
# 官方一键脚本（最简单，适合个人机器）
curl -fsSL https://get.docker.com | sudo sh

# 把当前用户加进 docker 组，之后不用每次 sudo
sudo usermod -aG docker $USER
newgrp docker          # 让当前终端立即生效（或注销重登）

# 验证
docker version
docker compose version
```

如果 `curl get.docker.com` 不通（国内常见），用 apt 装发行版自带的：

```bash
sudo apt update
sudo apt install -y docker.io docker-compose-v2
sudo usermod -aG docker $USER && newgrp docker
```

> `docker compose`（空格，v2 插件）和 `docker-compose`（横线，旧的 Python 版）不是同一个东西。
> 本仓库的 compose 文件用的是 v2 语法，需要 `docker compose`。若只有 `docker-compose`，
> 装 `docker-compose-v2` 包，或把命令里的空格换成横线试试（不保证兼容）。

### 2. 拉代码

```bash
cd ~
git clone https://github.com/wangshisheng/WuKong.git
cd WuKong
```

没有 git 就先 `sudo apt install -y git`。

### 3. 构建并启动

```bash
docker compose up -d --build
```

首次 15–30 分钟（编译 400+ 个 R 包）。看进度：

```bash
docker compose logs -f
```

出现 `Listening on http://0.0.0.0:3838` 即可。`Ctrl+C` 只退出日志，不影响容器。

**国内网络**：先建 `.env`：

```bash
cat > .env <<'EOF'
BASE_IMAGE=docker.1ms.run/rocker/r-ver
APT_MIRROR=mirrors.tuna.tsinghua.edu.cn
CRAN_MIRROR=https://mirrors.tuna.tsinghua.edu.cn/CRAN
EOF
docker compose up -d --build
```

这三个参数只改"从哪下载"，`renv.lock` 里的版本号和 9 个 GitHub commit 一个都不动。
构建结束时会逐包核对版本，对不上会直接失败——所以换源不影响可复现性。

### 4. 打开界面

| 地址 | 是什么 |
|---|---|
| <http://localhost:3838> | 主界面 |
| <http://localhost:3839> | 模块启动器（74 个模块） |

如果这台机器是远程服务器（没有图形界面），在你自己的电脑上做 SSH 端口转发：

```bash
# 在你自己的电脑上执行
ssh -N -L 3838:localhost:3838 -L 3839:localhost:3839 -L 3870-3879:localhost:3870-3879 用户名@服务器IP
```

然后本地浏览器开 `http://localhost:3838`。
（`-L 3870-3879:...` 这段别漏，否则模块打不开。）

### 5. 接本地 Ollama（可选）

```bash
# 宿主机装 Ollama
curl -fsSL https://ollama.com/install.sh | sh

# 关键：让 Ollama 监听 0.0.0.0，否则容器里的 host.docker.internal 连不上
sudo systemctl edit ollama
# 在编辑器里加：
#   [Service]
#   Environment="OLLAMA_HOST=0.0.0.0:11434"
sudo systemctl daemon-reload && sudo systemctl restart ollama

# 拉一个模型
ollama pull qwen3:8b

# 验证
curl http://localhost:11434/api/tags
```

compose 里已配好 `OLLAMA_HOST=http://host.docker.internal:11434` 和 `extra_hosts`，不用再改。

### 6. 日常命令

```bash
docker compose stop      # 暂停
docker compose start     # 再启动
docker compose down      # 停止并删除容器
docker compose logs -f   # 日志
```

---

## Ubuntu 上常见的 4 个坑

### 坑 1：`permission denied while trying to connect to the Docker daemon`

没加进 docker 组。执行 `sudo usermod -aG docker $USER` 然后**注销重登**（`newgrp docker` 只对当前终端有效）。

### 坑 2：`port is already allocated`

本机已经有服务占 3838。查：

```bash
sudo ss -tlnp | grep -E ':(3838|3839|387[0-9])'
```

改端口就编辑 `docker-compose.yml` 的 `ports:` 段，左边改成 18080 之类。

### 坑 3：构建时某包编译失败，报找不到头文件

说明构建机缺系统库。本镜像的 Dockerfile 已经装了这些：

```
libcurl4-openssl-dev libssl-dev libxml2-dev libsqlite3-dev
libpng-dev libjpeg-dev libtiff5-dev libwebp-dev
libfontconfig1-dev libfreetype6-dev libharfbuzz-dev libfribidi-dev
libnlopt-dev zlib1g-dev libpoppler-cpp-dev tcl-dev tk-dev
```

若是你自己改 Dockerfile 后新加包失败，多半就是缺对应的 `-dev` 包。
Ubuntu 24.04 里 `libtiff5-dev` 已改名 `libtiff-dev`（前者是过渡包，仍可用）。

### 坑 4：内存不足，构建被 OOM 杀掉

`dmesg | tail` 能看到 `Out of memory: Killed process ... cc1`。
加 swap 或限制并行度：在 `.env` 里加

```
R_NCPUS=4
```

（需要 Dockerfile 支持，当前版本用 `detectCores()`；简单办法是给机器加内存/swap。）

---

## 方式二：原生 R + renv

Ubuntu 上这条路比 Windows 顺，因为 CRAN 的 Linux 包是源码，只要系统库齐就能编。

### 1. 装 R 4.5.2

```bash
# 官方 CRAN 源（Ubuntu 22.04/24.04）
sudo apt install -y --no-install-recommends software-properties-common dirmngr
wget -qO- https://cloud.r-project.org/bin/linux/ubuntu/marutter_pubkey.asc \
  | sudo tee -a /etc/apt/trusted.gpg.d/cran_ubuntu_key.asc
sudo add-apt-repository "deb https://cloud.r-project.org/bin/linux/ubuntu $(lsb_release -cs)-cran40/"
sudo apt update
sudo apt install -y r-base-core=4.5.2-1.2404.0   # 版本号可按 apt-cache policy r-base-core 查
```

或者用 Posit 的预编译包（更快，推荐）：

```bash
# Ubuntu 22.04 (jammy) / 24.04 (noble)
wget https://cdn.posit.co/r/ubuntu-2404/pkgs/r-4.5.2_1_amd64.deb
sudo apt install -y ./r-4.5.2_1_amd64.deb
```

验证：`R --version` 应显示 4.5.2。

### 2. 装系统库（不装这些，后面必然失败）

```bash
sudo apt update && sudo apt install -y \
  build-essential gfortran make pkg-config \
  libcurl4-openssl-dev libssl-dev libxml2-dev libsqlite3-dev \
  libpng-dev libjpeg-dev libtiff5-dev libwebp-dev \
  libfontconfig1-dev libfreetype6-dev libharfbuzz-dev libfribidi-dev \
  libnlopt-dev zlib1g-dev libpoppler-cpp-dev tcl-dev tk-dev \
  pandoc git
```

其中两个最容易漏：

- `libpoppler-cpp-dev` → 缺了 `pdftools` 报 `Configuration failed to find 'poppler-cpp'`
- `tcl-dev tk-dev` → 缺了 `widgetTools` 报 `tcltk.so: unable to load shared object`
  （`tcltk` 是 R 的 base 包，很容易误以为"R 自带就有"，实际要系统库）

### 3. 还原依赖并安装

```bash
cd ~/WuKong

Rscript -e 'install.packages("renv", repos="https://cloud.r-project.org")'
Rscript -e 'renv::restore(lockfile="renv.lock", prompt=FALSE)'
R CMD INSTALL .
```

`renv::restore()` 会装 438 个包，Linux 上全源码编译，8 核约 40–60 分钟。
中途失败可以直接重跑，会跳过已完成的。

**国内加速**：在 R 里先设镜像，再 restore：

```r
options(repos = c(CRAN = "https://mirrors.tuna.tsinghua.edu.cn/CRAN"))
# Bioconductor 建议保持官方（国内镜像的 packages/3.21 路径经常 404）
renv::restore(lockfile = "renv.lock", prompt = FALSE)
```

### 4. 验证并启动

```bash
Rscript docker/verify_renv_lock.R renv.lock     # 期望 RESULT: PASS（438/438）
Rscript -e 'WuKong::WuKong_app()'
```

原生方式下你在 RStudio 里，**模块的 "Run module" 按钮是正常的**（它依赖 RStudio），
不需要用启动器。

---

## 两种方式怎么选

| | Docker | 原生 R + renv |
|---|---|---|
| 首次耗时 | 15–30 分钟 | 40–60 分钟 |
| 依赖隔离 | 完全隔离，不污染系统 | 装进你的 R 库 |
| 能改代码 | 要重建镜像（改完 `docker compose up -d --build`） | 直接改，`R CMD INSTALL .` |
| 多用户/服务器部署 | 天然合适 | 要自己配 Shiny Server |
| 推荐人群 | 绝大多数用户 | 开发者、要接自己 R 环境的人 |
