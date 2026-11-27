# =============================================================================
# WuKong 1.5.1 — reproducible runtime image
#
# 这个文件放在**仓库根目录**（与 DESCRIPTION 同级），所以构建上下文就是仓库本身：
#
#   docker build -t wukong:1.5.1 .
#   docker run -d -p 3838:3838 -p 3839:3839 -p 3870-3879:3870-3879 wukong:1.5.1
#
# 中国大陆网络（Docker Hub / CRAN 慢或不通）加三个 build-arg 即可，只换下载地址、
# 不改任何版本号：
#
#   docker build \
#     --build-arg BASE_IMAGE=docker.1ms.run/rocker/r-ver \
#     --build-arg APT_MIRROR=mirrors.tuna.tsinghua.edu.cn \
#     --build-arg CRAN_MIRROR=https://mirrors.tuna.tsinghua.edu.cn/CRAN \
#     -t wukong:1.5.1 .
#
# 依赖由 renv.lock 完全锁定：438 个包（386 CRAN / 43 Bioconductor / 9 GitHub-only）。
# 9 个 GitHub 包的源码已预取在 vendor/（按 commit 固定），构建时不需要访问 github.com。
#
# 注意：基础镜像默认 4.5.2，与生成 renv.lock 的 R 版本一致。
#       论文/回复信里若写 4.5.1，请改成 4.5.2，否则"镜像 = 论文环境"不成立。
# =============================================================================
ARG BASE_IMAGE=rocker/r-ver
ARG R_VERSION=4.5.2
FROM ${BASE_IMAGE}:${R_VERSION}

# FROM 之后 ARG 作用域重置，要重新声明
ARG APT_MIRROR=
ARG CRAN_MIRROR=
ARG BIOC_MIRROR=
ARG VENDOR_GITHUB=1

LABEL org.opencontainers.image.title="WuKong" \
      org.opencontainers.image.version="1.5.1" \
      org.opencontainers.image.description="WuKong: an LLM-enhanced framework for adaptable proteomics analysis" \
      org.opencontainers.image.licenses="MIT" \
      org.opencontainers.image.source="https://github.com/wangshisheng/WuKong"

ENV DEBIAN_FRONTEND=noninteractive \
    TZ=Asia/Shanghai \
    LANG=C.UTF-8 \
    RENV_VERSION=1.2.4 \
    R_REMOTES_NO_ERRORS_FROM_WARNINGS=true

# -----------------------------------------------------------------------------
# 1. 系统依赖
#    这组是照 renv.lock 的 438 个包反推出来的最小集合：
#      curl/ssl/xml2/sqlite、图形与字体（png/jpeg/tiff/webp/fontconfig/freetype/
#      harfbuzz/fribidi）、nloptr、poppler-cpp（pdftools）、tcl/tk（widgetTools）
#    最后两组是实际构建时缺了才发现的，见 docs/BUILD_IMAGE.md。
# -----------------------------------------------------------------------------
RUN if [ -n "$APT_MIRROR" ]; then \
        for f in /etc/apt/sources.list /etc/apt/sources.list.d/*.sources /etc/apt/sources.list.d/*.list; do \
            [ -e "$f" ] || continue; \
            sed -i "s|deb.debian.org|${APT_MIRROR}|g; s|security.debian.org|${APT_MIRROR}|g; \
                    s|archive.ubuntu.com|${APT_MIRROR}|g; s|security.ubuntu.com|${APT_MIRROR}|g; \
                    s|ports.ubuntu.com|${APT_MIRROR}|g" "$f"; \
        done; \
        echo "apt mirror -> $APT_MIRROR"; \
    fi \
 && apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl git pandoc \
        build-essential gfortran make pkg-config \
        libcurl4-openssl-dev libssl-dev libxml2-dev libsqlite3-dev \
        libpng-dev libjpeg-dev libtiff5-dev libwebp-dev \
        libfontconfig1-dev libfreetype6-dev libharfbuzz-dev libfribidi-dev \
        libnlopt-dev zlib1g-dev libpoppler-cpp-dev tcl-dev tk-dev \
    && rm -rf /var/lib/apt/lists/*

# -----------------------------------------------------------------------------
# 2. renv + 依赖还原
# -----------------------------------------------------------------------------
RUN REL="https://cran.r-project.org"; \
    if [ -n "$CRAN_MIRROR" ]; then REL="${CRAN_MIRROR%/}"; fi; \
    R -q -e "install.packages(paste0('$REL', '/src/contrib/Archive/renv/renv_${RENV_VERSION}.tar.gz'), repos = NULL, type = 'source')" \
 && R -q -e "stopifnot(as.character(packageVersion('renv')) == '${RENV_VERSION}')"

WORKDIR /opt/wukong

COPY renv.lock /opt/wukong/renv.lock
# 只先拷还原阶段真正要用的两个脚本。
# 其余 docker/*.R、entrypoint.sh 放到 restore 之后再拷 —— 这样改启动器、改入口脚本
# 不会导致 438 个包的依赖层失效重建（能省 ~12 分钟）。
COPY docker/apply_mirror.R docker/restore_with_vendor.R /opt/wukong/docker/
COPY vendor/ /opt/wukong/vendor/

# 可选：把 lock 里的 CRAN / Bioconductor 下载地址换成镜像站（只改 URL，不改 Version）
RUN if [ -n "$CRAN_MIRROR" ] || [ -n "$BIOC_MIRROR" ]; then \
        Rscript /opt/wukong/docker/apply_mirror.R /opt/wukong/renv.lock \
            ${CRAN_MIRROR:+--cran=$CRAN_MIRROR} \
            ${BIOC_MIRROR:+--bioc=$BIOC_MIRROR}; \
    fi

# 依赖还原。VENDOR_GITHUB=1 时走"分段还原"：renv 只装 CRAN/Bioc，
# 9 个 GitHub 包用本地 tarball 直接装，最后逐包与 lock 对账。
# 这样做是因为 renv 遇到 GitHub 源会先连 api.github.com 解析，受限网络下会长时间挂住。
RUN --mount=type=cache,target=/root/.cache/R/renv,sharing=locked \
    if [ "$VENDOR_GITHUB" = "1" ]; then \
        Rscript /opt/wukong/docker/restore_with_vendor.R \
            /opt/wukong/renv.lock /opt/wukong/vendor /usr/local/lib/R/site-library; \
    else \
        R -s -e "options(Ncpus = max(1L, parallel::detectCores()), renv.consent = TRUE); \
                 renv::restore(project = '/opt/wukong', lockfile = '/opt/wukong/renv.lock', \
                               library = '/usr/local/lib/R/site-library', prompt = FALSE)"; \
    fi

# -----------------------------------------------------------------------------
# 3. 其余脚本 + WuKong 包本体（构建上下文 = 仓库根）
#    这两层很便宜，改代码/改脚本只会重跑它们。
# -----------------------------------------------------------------------------
COPY docker/ /opt/wukong/docker/
COPY . /opt/wukong/WuKong/
RUN R CMD INSTALL --no-multiarch --with-keep.source /opt/wukong/WuKong

# 构建期自检：包能加载、app 目录在、438 个包版本对得上
RUN R -s -e "suppressPackageStartupMessages(library(WuKong)); \
    stopifnot(dir.exists(system.file('home', package = 'WuKong'))); \
    cat('WuKong', as.character(packageVersion('WuKong')), 'installed\n')" \
 && R -s /opt/wukong/docker/verify_renv_lock.R /opt/wukong/renv.lock

# -----------------------------------------------------------------------------
# 4. 运行：一个容器给两样东西
#    3838 主界面 / 3839 模块启动器 / 3870-3879 模块实例
#    原版靠 rstudioapi::jobRunScript() 开模块，容器里没有 RStudio，
#    所以用启动器替代（主界面上的 "Run module" 按钮在容器里仍不会响应）。
# -----------------------------------------------------------------------------
EXPOSE 3838 3839 3870-3879

HEALTHCHECK --interval=30s --timeout=5s --start-period=90s --retries=3 \
    CMD curl -fsS http://127.0.0.1:3838/ >/dev/null || exit 1

ENV SHINY_PORT=3838 \
    WK_PORT_MAIN=3838 \
    WK_PORT_LAUNCHER=3839 \
    OLLAMA_HOST=http://host.docker.internal:11434

# Windows 上 clone 若把换行转成 CRLF，脚本会报 "$'\r': command not found"。
# .gitattributes 已经强制 LF，这里再兜一层，保证任何来源的 clone 都能跑。
RUN sed -i 's/\r$//' /opt/wukong/docker/entrypoint.sh && chmod +x /opt/wukong/docker/entrypoint.sh

CMD ["/opt/wukong/docker/entrypoint.sh"]
