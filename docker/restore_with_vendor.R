#!/usr/bin/env Rscript
# -----------------------------------------------------------------------------
# restore_with_vendor.R —— 把 restore 拆成两段，绕开 renv 对 GitHub 的联网解析。
#
# 为什么要拆：renv::restore 遇到 Source == "GitHub" 的条目会去 api.github.com
# 解析 commit / 校验 tarball，在受限网络下会长时间挂住（本机实测 5 分钟无进展）。
# 改成：
#   1) 复制一份 lock，**去掉** 9 个 GitHub 包 → renv 只从 CRAN/Bioc 还原；
#   2) 对 9 个本地 tarball 直接 install.packages(repos = NULL, type = "source")。
#
# 版本控制没有放松：tarball 由 scripts/vendor_github.sh 按 manifest/github_pins.csv
# 里的 commit 下载并校验过（sha256 或 DESCRIPTION 版本）。装完还会回读实际版本，
# 与 lock 里的 Version 逐一对账，不一致就报错中止。
#
# 用法（Dockerfile 内调用）：
#   Rscript restore_with_vendor.R <lockfile> <vendor_dir> <library>
# -----------------------------------------------------------------------------
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 3) {
  stop("usage: Rscript restore_with_vendor.R <renv.lock> <vendor_dir> <library>")
}
lockfile <- args[[1]]
vendor   <- args[[2]]
library  <- args[[3]]

if (!file.exists(lockfile)) stop("lockfile not found: ", lockfile)
if (!dir.exists(vendor))   stop("vendor dir not found: ", vendor)
if (!requireNamespace("renv", quietly = TRUE)) stop("renv is required")

lk <- renv::lockfile_read(lockfile)
is_gh <- vapply(lk$Packages, function(x) identical(x$Source, "GitHub"), logical(1))
gh_pkgs <- lk$Packages[is_gh]

cat(sprintf("lock: %d packages (%d GitHub, %d from CRAN/Bioc)\n",
            length(lk$Packages), length(gh_pkgs), length(lk$Packages) - length(gh_pkgs)))

# ---- 1) 去掉 GitHub 包后的临时 lock ----------------------------------------
if (length(gh_pkgs)) {
  lk2 <- lk
  lk2$Packages <- lk2$Packages[!is_gh]
  # 把指向被移除包的 Requirements 过滤掉，避免 renv 报"依赖缺失"
  for (nm in names(lk2$Packages)) {
    req <- lk2$Packages[[nm]]$Requirements
    if (!is.null(req)) {
      keep <- setdiff(req, names(gh_pkgs))
      lk2$Packages[[nm]]$Requirements <- if (length(keep)) keep else NULL
    }
  }
  tmplock <- file.path(tempdir(), "renv.lock.nogh")
  renv::lockfile_write(lk2, tmplock)
  cat("restoring", length(lk2$Packages), "packages from CRAN/Bioconductor...\n")
  renv::restore(project  = dirname(lockfile),
                lockfile = tmplock,
                library  = library,
                prompt   = FALSE,
                clean    = FALSE)
} else {
  cat("no GitHub packages in lock; plain restore\n")
  renv::restore(project = dirname(lockfile), lockfile = lockfile,
                library = library, prompt = FALSE, clean = FALSE)
}

# ---- 2) 本地 tarball 装 GitHub 包 ------------------------------------------
if (length(gh_pkgs)) {
  tb <- list.files(vendor, pattern = "\\.tar\\.gz$", full.names = TRUE)
  cat(sprintf("installing %d GitHub packages from %s\n", length(gh_pkgs), vendor))
  for (p in names(gh_pkgs)) {
    rec <- gh_pkgs[[p]]
    sha8 <- substr(rec$RemoteSha %||% "", 1, 8)
    hit <- tb[startsWith(basename(tb), paste0(p, "_")) & grepl(sha8, basename(tb), fixed = TRUE)]
    if (!length(hit)) hit <- tb[startsWith(basename(tb), paste0(p, "_"))]
    if (length(hit) != 1) stop("tarball for ", p, " not found in ", vendor)
    cat(sprintf("  - %-9s %s\n", p, basename(hit)))
    utils::install.packages(hit, repos = NULL, type = "source",
                            lib = library, INSTALL_opts = "--no-multiarch")
    # install.packages 失败只发 warning，这里立刻确认，避免拖到最后才发现
    if (!p %in% rownames(utils::installed.packages(lib.loc = library))) {
      stop("failed to install ", p, " from ", basename(hit),
           "\n（若报 'incomplete block on file'，说明 tarball 被截断：",
           "用 gzip -t 检查，并重新执行 scripts/vendor_github.sh）")
    }
  }
}

# ---- 3) 对账：装完的版本必须与 lock 一致 -----------------------------------
# 注意：MASS / Matrix / mgcv / nlme 等 recommended 包装在 R 自带库
# （.Library，如 /usr/local/lib/R/library），不在 site-library，必须一起查，
# 否则会把"装好了但在另一个库"误判成 NOT INSTALLED。
cat("verifying installed versions against the lock...\n")
libs <- unique(c(library, .Library, .Library.site, .libPaths()))
libs <- libs[dir.exists(libs)]
ip <- utils::installed.packages(lib.loc = libs)
bad <- character(0)
for (nm in names(lk$Packages)) {
  want <- lk$Packages[[nm]]$Version
  if (is.null(want)) next
  got <- if (nm %in% rownames(ip)) as.character(ip[nm, "Version"]) else NA_character_
  if (is.na(got)) {
    bad <- c(bad, sprintf("%s: NOT INSTALLED (want %s)", nm, want))
  } else if (!identical(got, want)) {
    bad <- c(bad, sprintf("%s: %s != %s", nm, got, want))
  }
}
if (length(bad)) {
  cat("MISMATCHES:\n"); cat(paste0("  ", bad, collapse = "\n"), "\n")
  stop(length(bad), " package(s) do not match the lock")
}
cat(sprintf("OK: all %d packages match the lock\n", length(lk$Packages)))
