#!/usr/bin/env Rscript
## ============================================================================
## verify_renv_lock.R —— 把当前 R 库和 renv.lock 逐包对比
##
## 用法：
##   Rscript docker/verify_renv_lock.R [renv.lock 路径]
##
## 退出码：0 全部一致（GitHub 包版本差异只告警）；1 有缺失或 Repository/Bioc 版本不符
##
## 说明：
##   - 这是"环境指纹"的校验器，不是修复器；它不做任何安装动作。
##   - 在 Docker 构建阶段会被调用一次，用来证明镜像确实与 lock 一致。
## ============================================================================

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a

args <- commandArgs(trailingOnly = TRUE)
lock_path <- if (length(args)) args[1] else "renv.lock"
if (!file.exists(lock_path)) stop("lockfile not found: ", lock_path)

read_lock <- function(path) {
  if (requireNamespace("renv", quietly = TRUE)) {
    return(renv::lockfile_read(path))
  }
  if (requireNamespace("jsonlite", quietly = TRUE)) {
    lk <- jsonlite::read_json(path, simplifyVector = FALSE)
    lk$Packages <- lapply(lk$Packages, function(x) x)
    return(lk)
  }
  stop("need either 'renv' or 'jsonlite' to read the lockfile")
}

lk <- read_lock(lock_path)
pkgs <- lk$Packages
ip <- installed.packages()

cat(sprintf("lockfile : %s\n", normalizePath(lock_path)))
cat(sprintf("R version: lock %s | this session %s\n",
            lk$R$Version %||% "?", paste(R.version$major, R.version$minor, sep = ".")))

missing <- character(0); mismatch <- character(0); gh_diff <- character(0)
for (nm in names(pkgs)) {
  want <- pkgs[[nm]]$Version
  src  <- pkgs[[nm]]$Source %||% "Repository"
  if (!nm %in% rownames(ip)) { missing <- c(missing, nm); next }
  have <- as.character(ip[nm, "Version"])
  if (!identical(have, want)) {
    if (identical(src, "GitHub")) gh_diff <- c(gh_diff, sprintf("%s %s->%s", nm, want, have))
    else mismatch <- c(mismatch, sprintf("%s %s->%s", nm, want, have))
  }
}

cat(sprintf("packages in lock: %d | installed: %d\n", length(pkgs), nrow(ip)))
if (length(gh_diff))  cat("GitHub 包版本不同（告警）: ", paste(gh_diff, collapse = ", "), "\n", sep = "")
if (length(mismatch)) cat("CRAN/Bioc 版本不符: ", paste(head(mismatch, 20), collapse = ", "),
                          if (length(mismatch) > 20) sprintf(" ... (+%d)", length(mismatch) - 20) else "", "\n", sep = "")
if (length(missing))  cat("缺失: ", paste(head(missing, 20), collapse = ", "), "\n", sep = "")

if (length(missing) || length(mismatch)) {
  cat("RESULT: FAIL\n")
  quit(status = 1)
}
cat("RESULT: PASS\n")
