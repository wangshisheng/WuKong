# 构建镜像：参数说明与排错

> 这份文档给**维护者**（你）和想自己构建的高级用户看。
> 普通用户看 `INSTALL_UBUNTU.md` / `INSTALL_WINDOWS.md` 就够了。

---

## 一、一条命令

```bash
# 官方源（能直连 Docker Hub / CRAN / Bioconductor）
docker build -t wukong:1.5.1 .

# 国内网络（只换下载地址，不改任何版本号）
docker build \
  --build-arg BASE_IMAGE=docker.1ms.run/rocker/r-ver \
  --build-arg APT_MIRROR=mirrors.tuna.tsinghua.edu.cn \
  --build-arg CRAN_MIRROR=https://mirrors.tuna.tsinghua.edu.cn/CRAN \
  -t wukong:1.5.1 .
```

用 compose 则把这三个变量写进 `.env`（compose 会自动读）。

---

## 二、四个 build-arg

| 参数 | 默认 | 作用 | 什么时候要改 |
|---|---|---|---|
| `BASE_IMAGE` | `rocker/r-ver` | 基础镜像仓库 | 拉不到 Docker Hub 时改成镜像站前缀 |
| `R_VERSION` | `4.5.2` | R 版本，也是基础镜像 tag | 一般不动。**改它会导致 renv.lock 版本不匹配** |
| `APT_MIRROR` | 空 | 替换 apt 源域名 | 国内改成 `mirrors.tuna.tsinghua.edu.cn` |
| `CRAN_MIRROR` | 空 | 替换 CRAN 下载地址 | 国内改成清华/阿里镜像 |
| `BIOC_MIRROR` | 空 | 替换 Bioconductor 根地址 | **一般留空**，见下 |
| `VENDOR_GITHUB` | `1` | 9 个 GitHub 包用本地 tarball 装 | 设 `0` 则改由 renv 从 github.com 拉（很慢） |

关于 `BIOC_MIRROR`：实测清华/阿里/南大的 `bioconductor/packages/3.21/...` 路径目前均 404，
而 `bioconductor.org` 直连约 1.6 s 可用，所以**默认不换**。若你那边确实需要，再显式传：

```bash
--build-arg BIOC_MIRROR=https://mirrors.tuna.tsinghua.edu.cn/bioconductor
```

脚本会按 `packages/<版本>/{bioc,data/annotation,data/experiment}` 自动拼子路径。

---

## 三、耗时构成（128 核实测）

| 阶段 | 时间 | 说明 |
|---|---|---|
| 拉基础镜像 | 1–2 min | 947 MB，走 `docker.1ms.run` |
| apt 装系统库 | ~100 s | 清华 ubuntu 源 |
| 装 renv | ~20 s | 单包 |
| 下载 CRAN/Bioc 源码 | ~10 min | 约 1 GB，最大瓶颈 |
| 编译 418 个包 | ~12 min | `Ncpus = detectCores()` |
| 安装 WuKong 包 | ~2 s | 纯 R 代码 |
| 自检 | ~8 s | 438 包版本对账 |
| **合计** | **~23 min** | 8 核笔记本约 1.5–3 h |

第二次构建（只改 `R/`、`inst/`）：**1–3 分钟**，因为依赖层命中缓存。
改了 `docker/` 里的脚本：依赖层失效，回到 12 分钟（见第五节第 7 条）。

---

## 四、构建成功后怎么验

```bash
# 1) 启动
docker run -d --name wk -p 3838:3838 -p 3839:3839 -p 3870-3879:3870-3879 wukong:1.5.1

# 2) 两个入口都要 200
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:3838/
curl -s -o /dev/null -w "%{http_code}\n" http://localhost:3839/

# 3) 容器内版本对账（438/438 才算对）
docker exec wk Rscript /opt/wukong/docker/verify_renv_lock.R /opt/wukong/renv.lock
# 期望：RESULT: PASS

# 4) 容器健康状态
docker ps --filter name=wk --format '{{.Status}}'
# 期望：Up ... (healthy)
```

---

## 五、踩过的 7 个坑（按出现顺序）

### 1. `# syntax=docker/dockerfile:1` 导致构建直接失败

报 `failed to resolve source metadata for docker.io/docker/dockerfile:1`。
这行会去 docker.io 拉 BuildKit frontend 镜像，网络不通就卡在第一步。
**已从 Dockerfile 移除**——本项目用到的 `--mount=type=cache` 是内置特性，不需要它。

### 2. `rocker/r-ver` 是 Ubuntu，不是 Debian

镜像里 apt 源是 `archive.ubuntu.com`，只替换 `deb.debian.org` 不起作用。
Dockerfile 里的 sed 同时覆盖了 `archive/security/ports.ubuntu.com`。

### 3. 缺 `libpoppler-cpp-dev` → `pdftools` 编不过

```
Configuration failed to find 'poppler-cpp' system library
```

`tidyllm` 依赖 `pdftools`，`pdftools` 要 poppler。

### 4. 缺 `tcl-dev tk-dev` → `widgetTools` 加载失败

```
tcltk.so: unable to load shared object
```

`tcltk` 是 R 的 **base 包**，极易误判成"R 自带就有"。它编进 R 了，但运行时要系统的
libtcl/libtk。装不上就导致 `widgetTools → tkWidgets → Mfuzz` 连锁失败。

### 5. GitHub 的 codeload 只有 10–90 KB/s

9 个包合计约 11 MB，直连要十分钟以上，且会**卡在最后几个**（日志几个月不动）。
更坑的是 `ceLLama` 仓库里塞了 `2 × 79.6 MB` 的 `README_cache/*.rdb`（159 MB，与包功能无关）。

解决：
- `vendor/` 预置 9 个 tarball（按 commit 下载并校验）
- `restore_with_vendor.R` 把还原拆成两段：renv 只装 CRAN/Bioc，9 个包用
  `install.packages(repos=NULL)` 直接装
- ceLLama 用 `R CMD build` 只打包安装所需文件（DESCRIPTION/R/man，4 KB），
  commit 与版本 0.1.0 不变

### 6. sha256 校验通过 ≠ 文件完整（最阴的一个）

ceLLama 最初的 tarball 是**下载中断的残包**（8 220 705 B，`gzip: unexpected end of file`），
而 `manifest` 里记的 sha256 正是这个残包的哈希——因为当时就是拿这个文件算的。

> **教训**：sha256 只能证明"字节没变"，不能证明"文件完整"。
> 记录哈希之前，先确认文件能正常解压。

现在 `vendor_github.sh` 里的 `verify_tarball()` 会先跑 `gzip -t`，
不完整直接删掉重下；`restore_with_vendor.R` 装完立即确认包已在库里，失败就带提示中止。

### 7. `COPY docker/` 放在依赖层之前 → 改脚本会触发全量重装（**已优化**）

最初 Dockerfile 的顺序是 `COPY docker/` → `restore` → `COPY .`，
结果改一个 `module_launcher.R` 就让 418 个包的层缓存失效，白等 12 分钟。

现在拆成两层：

```dockerfile
COPY docker/apply_mirror.R docker/restore_with_vendor.R /opt/wukong/docker/   # restore 前
...
COPY docker/ /opt/wukong/docker/     # restore 之后（含 entrypoint、启动器）
COPY . /opt/wukong/WuKong/
RUN R CMD INSTALL ...
```

效果：改 `entrypoint.sh`、`module_launcher.R`、`run_module_headless.R` 只重跑最后两层，**实测约 4 秒**。
改 `apply_mirror.R` / `restore_with_vendor.R` 仍会触发重装（这两个决定依赖怎么装，合理）。

---

## 六、`.dockerignore` 的一个陷阱

```
*.tar.gz
!vendor/**
```

`!vendor/**` **必须**放在 `*.tar.gz` 之后。否则 `vendor/` 里 9 个 tarball 会被整体排除，
`COPY vendor/` 得到一个空目录，构建时报 `vendor tarball missing for: ceLLama, ...`。

---

## 七、离线分发

不想让别人构建，就把镜像打包：

```bash
docker save wukong:1.5.1 | pigz -6 -p $(nproc) > wukong_1.5.1.tar.gz
sha256sum wukong_1.5.1.tar.gz > wukong_1.5.1.tar.gz.sha256
```

3.4 GB 镜像压缩后约 1.5 GB。对方：

```bash
sha256sum -c wukong_1.5.1.tar.gz.sha256
docker load -i wukong_1.5.1.tar.gz
```

这条路对方**完全不需要网络**，是发给国内合作者最稳的方式。
