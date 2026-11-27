#!/usr/bin/env Rscript
# -----------------------------------------------------------------------------
# vendor_github.R —— 把 lock 里 9 个 GitHub-only 包改成从本地 tarball 安装。
#
# 为什么需要：GitHub 的 codeload 在这些网络下可能只有 10–20 KB/s，
# 8 MB 的 ceLLama 要十几分钟甚至超时，构建会卡在最后几个包上。
#
# 做法：把 lock 中 Source == "GitHub" 的条目改成
#   Source = "URL", URL = "file:///opt/wukong/vendor/<pkg>_<sha8>.tar.gz"
# 版本号、RemoteSha 都不变（保留在条目里作为溯源信息），
# 只是"从哪儿拿到这个 commit 的源码"换了地方。
#
# 前提：vendor/ 里的每个 tarball 必须正好是 github_pins.csv 里那个 commit，
# 用 scripts/vendor_github.sh 生成（它会按 sha 从 codeload 下载并校验）。
# -----------------------------------------------------------------------------
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 2) {
  stop("usage: Rscript vendor_github.R <renv.lock> <vendor_dir> [dest_dir_in_image]")
}
lockfile <- args[[1]]
vendor   <- args[[2]]
dest     <- if (length(args) >= 3) args[[3]] else "/opt/wukong/vendor"

if (!file.exists(lockfile)) stop("lockfile not found: ", lockfile)
if (!dir.exists(vendor)) stop("vendor dir not found: ", vendor)
if (!requireNamespace("renv", quietly = TRUE)) stop("renv is required")

lk <- renv::lockfile_read(lockfile)

gh <- names(Filter(function(x) identical(x$Source, "GitHub"), lk$Packages))
if (!length(gh)) {
  cat("no GitHub packages in lock, nothing to do\n")
  quit(status = 0)
}

tarballs <- list.files(vendor, pattern = "\\.tar\\.gz$", full.names = FALSE)
missing <- character(0)
for (p in gh) {
  rec <- lk$Packages[[p]]
  sha8 <- substr(rec$RemoteSha %||% "", 1, 8)
  cand <- tarballs[startsWith(tarballs, paste0(p, "_")) & grepl(sha8, tarballs, fixed = TRUE)]
  if (length(cand) != 1) {
    # 退一步：只要包名能对上就用（单一版本目录时）
    cand <- tarballs[startsWith(tarballs, paste0(p, "_"))]
  }
  if (length(cand) != 1) {
    missing <- c(missing, p)
    next
  }
  rec$Source <- "URL"
  rec$URL    <- file.path(paste0("file://", dest), cand)
  # 保留 RemoteType/RemoteHost/RemoteSha 作为溯源信息；renv 不会因它们去联网
  lk$Packages[[p]] <- rec
  cat(sprintf("  %-9s -> %s\n", p, rec$URL))
}

if (length(missing)) {
  stop("vendor tarball missing for: ", paste(missing, collapse = ", "),
       "\nrun scripts/vendor_github.sh first")
}

renv::lockfile_write(lk, lockfile)
cat("vendored", length(gh), "GitHub packages\n")
