#!/usr/bin/env Rscript
# -----------------------------------------------------------------------------
# 把 renv.lock 里的下载源换成指定镜像站（只改 URL，不改任何版本号）。
#
# 用法（在容器构建期由 Dockerfile 调用，也可以在本地手动跑）：
#   Rscript apply_mirror.R renv.lock \
#       --cran=https://mirrors.tuna.tsinghua.edu.cn/CRAN \
#       --bioc=https://mirrors.tuna.tsinghua.edu.cn/bioconductor
#
# 为什么可以这样做：renv 按 Repositories 里的 **Name**（CRAN / BioCsoft /
# BioCann / BioCexp / BioCsoft-annotation）匹配来源，URL 只是下载地址。
# 换 URL 后 renv 仍会按 lock 里的 Version 校验实际下载到的包版本，
# 版本对不上会报错而不是静默放过，所以可复现性不受影响。
#
# 注意：本脚本只应作用于构建期的临时副本；仓库里的 renv.lock 保持官方 URL，
# 这样别人拿到的锁文件是中性、可移植的。
# -----------------------------------------------------------------------------

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a

args <- commandArgs(trailingOnly = TRUE)
if (!length(args)) {
  stop("usage: Rscript apply_mirror.R <renv.lock> [--cran=URL] [--bioc=URL]")
}

lockfile <- args[[1]]
if (!file.exists(lockfile)) stop("lockfile not found: ", lockfile)

getopt <- function(name) {
  hit <- grep(paste0("^--", name, "="), args, value = TRUE)
  if (!length(hit)) return(NULL)
  sub(paste0("^--", name, "="), "", hit[[1]])
}

cran <- getopt("cran")
bioc <- getopt("bioc")
if (is.null(cran) && is.null(bioc)) {
  cat("no --cran/--bioc given, nothing to do\n")
  quit(status = 0)
}

# 必须用 renv::lockfile_read / lockfile_write：
# jsonlite 往返会把长度为 1 的 Requirements 数组压成标量字符串，破坏 lock 结构
# （这个坑在本仓库生成 lock 时已经踩过一次）。
if (!requireNamespace("renv", quietly = TRUE)) {
  stop("renv is required (it is installed in the image before restore)")
}

lk <- renv::lockfile_read(lockfile)

# renv::lockfile_read 会把 Repositories 从 [{Name,URL}, ...] 规范化为
# **命名向量** list(CRAN = "...", BioCsoft = "...")，所以这里按名字改。
rewrite <- function(repos, match_names, url) {
  url <- sub("/+$", "", url)
  nms <- names(repos)
  if (is.null(nms)) {
    # 兜底：未规范化时仍是 list of list
    for (i in seq_along(repos)) {
      if (identical(repos[[i]]$Name, match_names[[1]]) || repos[[i]]$Name %in% match_names) {
        old <- repos[[i]]$URL
        repos[[i]]$URL <- url
        cat(sprintf("  %-9s %s -> %s\n", repos[[i]]$Name,
                    if (is.null(old)) "(none)" else old, url))
      }
    }
    return(repos)
  }
  for (nm in intersect(nms, match_names)) {
    cat(sprintf("  %-9s %s -> %s\n", nm, repos[[nm]], url))
    repos[[nm]] <- url
  }
  repos
}

cat("rewriting download sources in", lockfile, "\n")

if (!is.null(cran)) {
  lk$R$Repositories <- rewrite(lk$R$Repositories, "CRAN", cran)
  # renv 在部分版本里还会读 R$BioC 之外的单列字段，这里不动
}

if (!is.null(bioc)) {
  # --bioc 给的是镜像站上 Bioconductor 的**根**地址，比如
  #   https://mirrors.tuna.tsinghua.edu.cn/bioconductor
  # 各子源要按 renv 的命名拼回子路径，不能全部指向根。
  root <- sub("/+$", "", bioc)
  ver  <- lk$Bioconductor$Version %||% "3.21"
  sub_path <- c(
    BioCsoft = sprintf("packages/%s/bioc", ver),
    BioCann  = sprintf("packages/%s/data/annotation", ver),
    BioCexp  = sprintf("packages/%s/data/experiment", ver)
  )
  nms <- names(lk$R$Repositories)
  for (nm in intersect(nms, names(sub_path))) {
    url <- paste0(root, "/", sub_path[[nm]])
    cat(sprintf("  %-9s %s -> %s\n", nm, lk$R$Repositories[[nm]], url))
    lk$R$Repositories[[nm]] <- url
  }
  # 只声明了命名但不在上面的（如 BioCsoft-annotation）统一回落到 bioc 路径
  rest <- setdiff(intersect(nms, c("BioCsoft-annotation", "BioCann-annotation",
                                   "BioCexp-annotation")), names(sub_path))
  for (nm in rest) {
    url <- paste0(root, "/", sub_path[["BioCsoft"]])
    cat(sprintf("  %-9s %s -> %s\n", nm, lk$R$Repositories[[nm]], url))
    lk$R$Repositories[[nm]] <- url
  }
  if (!is.null(lk$Bioconductor)) lk$Bioconductor$URL <- root
}

renv::lockfile_write(lk, lockfile)
cat("done:", lockfile, "\n")
