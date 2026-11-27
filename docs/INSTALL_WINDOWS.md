# 在 Windows 上使用 WuKong

> 目标：不装 R、不装 RStudio、不编译任何包，**只用 Docker** 把 WuKong 跑起来。
> 全程约 20–40 分钟（其中大部分是等镜像构建）。
>
> 如果你只是想**用** WuKong 做分析，走"方式一"就够了。
> "方式二"（原生 R + renv）是给需要改代码或在 RStudio 里调试的人准备的，Windows 上坑明显更多。

---

## 方式一：Docker（推荐）

### 0. 先确认你的 Windows 够不够

| 要求 | 怎么查 | 说明 |
|---|---|---|
| Windows 10 64 位 21H2+ 或 Windows 11 | `winver` | 家庭版也可以 |
| 开了虚拟化 | 任务管理器 → 性能 → CPU → "虚拟化：已启用" | 没开要进 BIOS 打开 VT-x / AMD-V |
| 磁盘剩 ≥ 15 GB | 资源管理器 | 镜像 3.4 GB + 构建中间层 |
| 内存 ≥ 8 GB | 任务管理器 | 16 GB 更稳 |

### 1. 装 Docker Desktop

1. 下载：<https://www.docker.com/products/docker-desktop/>（选 Windows 版）
2. 双击安装，**勾选 "Use WSL 2 instead of Hyper-V"**（默认就是勾上的，别取消）
3. 装完重启电脑
4. 打开 Docker Desktop，等左下角鲸鱼图标变绿、显示 "Engine running"

验证（打开 **PowerShell**，不是 CMD）：

```powershell
docker version
docker compose version
```

两条都要有输出。若 `docker` 报"不是内部或外部命令"，说明 Docker Desktop 没启动或没加进 PATH，重开一个 PowerShell 窗口再试。

> 第一次启动会提示装 WSL2 内核更新，按提示点链接装完再重启。这一步不做，后面全都不通。

### 2. 装 Git，把仓库拉下来

1. 下载 Git for Windows：<https://git-scm.com/download/win>
2. 安装时一路默认即可（**"Checkout as-is, commit as-is"** 那个选项保持默认也行，
   仓库里的 `.gitattributes` 已经强制了换行符，不会把 Linux 脚本改坏）

```powershell
cd $HOME
git clone https://github.com/wangshisheng/WuKong.git
cd WuKong
```

### 3. 构建并启动（一条命令）

```powershell
docker compose up -d --build
```

**第一次会跑 15–30 分钟**，因为要编译 400 多个 R 包。这期间没有任何进度条是正常的，
用这个命令看进度：

```powershell
docker compose logs -f
```

看到类似 `WuKong 1.5.1` 和 `Listening on http://0.0.0.0:3838` 就说明好了。按 `Ctrl+C` 退出日志（容器不会停）。

**国内网络（拉不到 Docker Hub / CRAN）**：先在同目录建一个 `.env` 文件（用记事本，文件名就叫 `.env`，
注意前面有个点），写三行：

```
BASE_IMAGE=docker.1ms.run/rocker/r-ver
APT_MIRROR=mirrors.tuna.tsinghua.edu.cn
CRAN_MIRROR=https://mirrors.tuna.tsinghua.edu.cn/CRAN
```

然后重新执行 `docker compose up -d --build`。

### 4. 打开界面

浏览器访问：

| 地址 | 是什么 |
|---|---|
| <http://localhost:3838> | **主界面**：上传数据 → 手动分析 → LLM 辅助 |
| <http://localhost:3839> | **模块启动器**：74 个模块在这里点开 |

先试 3839，随便点一个模块（比如 `Volcano`），等 10–30 秒，页面会嵌在下方。

### 5. 接本地大模型（可选）

如果你装了 [Ollama](https://ollama.com/download)（Windows 版），在 PowerShell 里先确认它在跑：

```powershell
ollama list
curl http://localhost:11434/api/tags
```

容器已经通过 `host.docker.internal` 连宿主机的 Ollama，compose 里配好了，
不需要额外设置。在模块里选 **Local Ollama**，下拉框会列出你 pull 过的模型。

没装 Ollama 也不影响：可以选云端 API（DeepSeek / OpenAI），在网页里填 key 即可。

### 6. 日常使用

```powershell
docker compose stop      # 暂停（数据还在）
docker compose start     # 再启动
docker compose down      # 停止并删除容器（镜像还在，下次 up 很快）
docker compose logs -f   # 看日志
```

---

## Windows 上最容易踩的 5 个坑

### 坑 1：`docker compose up` 报 `port is already allocated`

端口被别的程序占了，或者被 Windows 的 "Hyper-V 保留端口" 占了（后者很阴，netstat 看不出来）。

**改端口**：在 `.env` 里加

```
WK_PORT_MAIN=18080
WK_PORT_LAUNCHER=18081
```

但注意 compose 里的端口映射写死成 `3838:3838`，改端口要直接改 compose 那几行：

```yaml
    ports:
      - "18080:3838"
      - "18081:3839"
      - "3870-3879:3870-3879"
```

然后 `docker compose up -d`，浏览器改成 `http://localhost:18080`。

### 坑 2：启动器里点了模块，下面是空白

`3870-3879` 这一段端口没映射。检查：

```powershell
docker compose ps
```

PORTS 列里要有 `3870-3879->3870-3879`。没有就说明 compose 文件被改坏了。

### 坑 3：执行脚本报 `$'\r': command not found`

这是**换行符**问题（Windows 的 CRLF 进了 Linux 容器）。
仓库里的 `.gitattributes` 已经处理了，但如果你的仓库是**很久以前** clone 的，或者手动拷过文件，
就会中招。补救：

```powershell
git rm --cached -r .
git reset --hard
```

还不行就在 Dockerfile 里已经有一层兜底（`sed -i 's/\r$//'`），确认你用的是仓库最新版的 Dockerfile。

### 坑 4：构建到一半失败，报某个包 `had non-zero exit status`

9 成是**内存不够**。WSL2 默认最多用宿主机一半内存，跑 400 个包并行编译可能被 OOM 杀掉。

在 `C:\Users\<你的用户名>\.wslconfig` 里写：

```ini
[wsl2]
memory=12GB
processors=8
swap=4GB
```

然后 PowerShell 里 `wsl --shutdown`，重开 Docker Desktop，重新 `docker compose up -d --build`。

### 坑 5：`docker compose` 说找不到命令

老版本 Docker 只有 `docker-compose`（带横线）。装新版 Docker Desktop 就自带 `docker compose`（空格）。
实在要用老的，把命令里的空格换成横线即可，其余一样。

---

## 方式二：原生 R + renv（不推荐，除非要改代码）

Windows 上这条路**必须先装 Rtools45**，否则 400 多个包要编译时全部失败。

### 1. 装 R 4.5.2

<https://cran.r-project.org/bin/windows/base/old/4.5.2/> → 下载 `R-4.5.2-win.exe`，默认安装。

### 2. 装 Rtools45

<https://cran.r-project.org/bin/windows/Rtools/rtools45/rtools.html> → `rtools45-x86_64.exe`

安装时**务必勾选 "Add rtools to system PATH"**（默认不勾！不勾就白装）。

装完**重开 PowerShell**，验证：

```powershell
R --version
gcc --version
```

两条都要有版本号。

### 3. 装 RStudio（可选但推荐）

<https://posit.co/download/rstudio-desktop/>

### 4. 还原依赖

在 RStudio 的 Console 里（或 PowerShell 里 `R` 进入交互）：

```r
setwd("C:/Users/你的用户名/WuKong")   # 换成你 clone 的路径，注意用正斜杠

install.packages("renv")

# 438 个包，Windows 上大部分有二进制、少数要编译，约 40–90 分钟
renv::restore(lockfile = "renv.lock", prompt = FALSE)

# 装 WuKong 本体
install.packages(".", repos = NULL, type = "source")

# 启动
WuKong::WuKong_app()
```

**中途报错怎么办**：`renv::restore()` 中断后可以直接再跑一次，它会跳过已装好的。
若某个包反复失败，记下包名，单独装它看详细错误：

```r
install.packages("<包名>", type = "source")
```

### 5. 验证装对了

```powershell
Rscript docker/verify_renv_lock.R renv.lock
```

输出 `RESULT: PASS` 才算 438 个包版本全对。

> Windows 上这条命令对 Python/路径敏感，若报错可改用 R 里执行：
> `source("docker/verify_renv_lock.R")` 相关函数，或直接看 `installed.packages()` 里关键包版本。

---

## 两种方式怎么选

| | Docker | 原生 R + renv |
|---|---|---|
| 需要装 R / Rtools | 不用 | 要，且版本必须对上 |
| 首次耗时 | 15–30 分钟（构建） | 40–90 分钟（编译） |
| 失败风险 | 低（环境已锁在镜像里） | 中（Rtools / 编译报错） |
| 能改代码吗 | 能，但要重建镜像 | 能，直接改 |
| 磁盘占用 | ~10 GB | ~3 GB |

**结论**：只想用 WuKong → Docker；要开发/调试 → 原生 R。
