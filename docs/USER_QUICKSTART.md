# WuKong 使用指南（Docker / renv 两种方式）

> 这份文档是给**想用 WuKong 的人**看的，不是给审稿人的。
> 环境定义、版本锁、构建细节在 `README.md` 和 `manifest/`。

---

## 一、最快的方式：Docker

### 1.1 拿到镜像

三种来源，按你的网络条件选一个：

| 方式 | 适合 | 做法 |
|---|---|---|
| **A. 官方镜像**（推荐） | 能访问 ghcr.io | `docker pull ghcr.io/wangshisheng/wukong:1.5.1` |
| **B. 离线包**（国内推荐） | 连不上 registry | 拿到 `wukong_1.5.1.tar.gz` 后 `docker load -i wukong_1.5.1.tar.gz` |
| **C. 自己构建** | 想审计/改代码 | `git clone` 后在仓库根执行 `docker compose up -d --build`（国内先在 `.env` 里配镜像源，见 `BUILD_IMAGE.md`） |

### 1.2 启动

```bash
docker run -d --name wukong \
  -p 3838:3838 \
  -p 3839:3839 \
  -p 3870-3879:3870-3879 \
  -v "$PWD/wukong-data:/data" \
  --add-host host.docker.internal:host-gateway \
  --restart unless-stopped \
  ghcr.io/wangshisheng/wukong:1.5.1
```

或者用 compose（同目录已带 `docker-compose.yml`）：

```bash
docker compose up -d
```

**三个端口分别是什么**：

| 端口 | 用途 |
|---|---|
| `3838` | 主界面：上传数据 → 手动分析 → LLM 辅助分析 |
| `3839` | **模块启动器**：74 个模块在这里点开 |
| `3870-3879` | 启动器按需拉起的模块实例（最多同时 10 个） |

> `3870-3879` 这一段必须映射，否则在启动器里点开模块后页面是空白。

### 1.3 为什么需要那个"模块启动器"

WuKong 原版是 RStudio 里的包：点 **Run module**，用 `rstudioapi::jobRunScript()` 另起一个
Shiny 进程。容器里没有 RStudio，这个按钮不会响应——不是坏了，是它依赖的机制不在。

启动器把这条路径换成了容器里可行的版本：列出全部 74 个模块，点击即在后台起一个进程
（端口 3870 起），并把模块页面嵌在下面。对使用者来说，就是"点一下进模块"。

打开 <http://localhost:3839>，随便点一个，例如 `Volcano`。

### 1.4 用起来

进任意模块（或主界面）后：

1. **B. Load example data** —— 先加载示例数据，确认环境正常（不用自己准备数据）
2. **II. Manual Analysis → Start** —— 传统手动分析，出图/出表
3. **III. LLM-Assisted Analysis** —— 用自然语言描述你想做什么，让 LLM 生成/改写 R 代码
   - 选 **Local Ollama**（本地模型，数据不出机器）或云端 API
   - 点 **Prompt example** 填入示例提示词，再 **Send**
4. **Download all results** —— 把本次运行的代码、参数、表、图打成一个 zip

> 每次运行都会导出**生成的 R 代码**和**解析后的参数**。复现依据是这些代码，不是界面操作。

---

## 二、接 LLM

### 2.1 本地 Ollama（隐私优先，推荐）

容器要能访问宿主机上的 Ollama：

```bash
# 宿主机先确认 Ollama 在跑
curl http://localhost:11434/api/tags

# 启动容器时加（Linux）
--add-host host.docker.internal:host-gateway -e OLLAMA_HOST=http://host.docker.internal:11434
```

Docker Desktop（Windows/macOS）自带 `host.docker.internal`，不用 `--add-host`。

然后在模块里选 **Local Ollama**，下拉框会列出你本地已 pull 的模型。

代码只在你的机器上流转，**数据不出本机**——这是本地部署最大的意义。

### 2.2 云端 LLM

```bash
docker run ... -e OPENAI_API_KEY=sk-xxx -e DEEPSEEK_API_KEY=sk-xxx ...
```

或写进同目录 `.env`，compose 会自动读取。

**注意**：选云端 LLM 时，你输入的提示词、以及对数据结构的描述会被发到供应商。
如果数据敏感，用本地模型。

---

## 三、数据怎么进出

WuKong 是网页工具，数据通过浏览器上传：

- **进**：在模块里点上传，选本机文件（CSV/Excel）。上传的数据在会话内有效。
- **出**：分析完点 **Download / Save Image / Download all results**，浏览器直接下载到你本机。

容器的 `-v ...:/data` 是给"希望把某个宿主机目录挂进容器"的进阶用法，日常不必挂。

**重要**：容器删了，你在浏览器里没下载的结果就没了。养成"跑完就 Download all results"的习惯。

---

## 四、不用 Docker：原生 R + renv

适合已经有 R 环境、不想装 Docker 的人。

```r
# 1) 装 renv（版本对齐用 1.2.4）
install.packages("renv")

# 2) 进到 WuKong 源码目录（含 DESCRIPTION 与 renv.lock）
setwd("path/to/WuKong")

# 3) 按锁文件还原全部 438 个包
renv::restore(lockfile = "renv.lock", prompt = FALSE)

# 4) 装 WuKong 本体并启动
#    （renv::restore 只装依赖，包本身要另外 install）
install.packages(".", repos = NULL, type = "source")
WuKong::WuKong_app()
```

或者命令行：

```bash
Rscript -e 'renv::restore(lockfile = "renv.lock", prompt = FALSE)'
R CMD INSTALL .
Rscript -e 'WuKong::WuKong_app()'
```

**前置条件**：R 4.5.2（与锁一致），以及几个系统库：

```bash
# Debian/Ubuntu
sudo apt-get install -y libcurl4-openssl-dev libssl-dev libxml2-dev libsqlite3-dev \
  libpng-dev libjpeg-dev libtiff5-dev libwebp-dev \
  libfontconfig1-dev libfreetype6-dev libharfbuzz-dev libfribidi-dev \
  libnlopt-dev zlib1g-dev libpoppler-cpp-dev tcl-dev tk-dev
```

少了 `libpoppler-cpp-dev` 会在 `pdftools` 处失败，少了 `tcl-dev tk-dev` 会在
`widgetTools` 处报 `tcltk.so: unable to load shared object`——这两个是最常见的坑。

**验证装对了没有**：

```bash
Rscript tools/verify_renv_lock.R renv.lock
# RESULT: PASS  ← 438/438 全中
```

原生 R 方式没有"启动器"的问题：你本来就有 RStudio，模块按钮照常工作。

---

## 五、常见问题

**Q：`docker run` 后浏览器打不开 3838？**
先看容器活没活：`docker ps`。若 `Restarting`，`docker logs wukong` 看报错。
最常见是端口被占（换成 `-p 18080:3838`）。

**Q：启动器里点"打开"，下面一直空白？**
十有八九是 `3870-3879` 没映射。检查 `docker ps` 的 PORTS 列有没有这一段。

**Q：模块里选 Local Ollama，下拉框是空的？**
容器没连上宿主机的 Ollama。确认 `OLLAMA_HOST` 和 `--add-host`，再在容器里测：
`docker exec wukong curl -s http://host.docker.internal:11434/api/tags | head -c 200`

**Q：上传的数据重启后不见了？**
上传数据存在会话里，容器重启即失效。需要留存就跑完点 **Download all results**。

**Q：能不能多人同时用？**
可以，同一个容器支持多浏览器会话。但模块实例最多 10 个（3870-3879），
超过会提示端口用满——关掉不用的模块即可。

**Q：Windows 上路径挂载报错？**
用 Docker Desktop 的共享盘，路径写成 `//c/Users/...` 或 `C:\Users\...`（视 shell 而定）。

---

## 六、镜像里到底有什么

| 项目 | 值 |
|---|---|
| 基础镜像 | `rocker/r-ver:4.5.2`（R 4.5.2） |
| R 包 | 438 个，全部按 `renv.lock` 版本还原（386 CRAN / 43 Bioc / 9 GitHub 固定 commit） |
| WuKong | 1.5.1 |
| 体积 | 3.67 GB |
| 自检 | 容器内 `verify_renv_lock.R` → `RESULT: PASS`（438/438） |

镜像里的每个包都对着论文用的那套版本，不是"最新版凑出来的"。
