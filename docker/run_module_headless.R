#!/usr/bin/env Rscript
## ============================================================================
## run_module_headless.R —— 在没有 RStudio 的环境里单独跑某个模块
##
## 背景：WuKong 主界面用 rstudioapi::jobRunScript() 启动模块（每个模块是一个
##       独立的 Shiny 应用：inst/home/www/<Module>_LLM）。容器里没有 RStudio，
##       所以"Run module"按钮不会弹窗。这个脚本就是那条路径的等价替代。
##
## 用法：
##   Rscript scripts/run_module_headless.R                 # 列出全部模块
##   Rscript scripts/run_module_headless.R Norm_LLM        # 默认 0.0.0.0:3838
##   Rscript scripts/run_module_headless.R Volcano_LLM 3839
##
## 容器内示例：
##   docker run --rm -p 3839:3839 wukong:1.5.1 \
##     Rscript /opt/wukong/docker/run_module_headless.R Volcano_LLM 3839
## ============================================================================

suppressPackageStartupMessages(library(WuKong))

home <- system.file("home", package = "WuKong")
www  <- file.path(home, "www")
mods <- sort(list.dirs(www, recursive = FALSE, full.names = FALSE))
mods <- mods[grepl("_LLM$", mods)]

args <- commandArgs(trailingOnly = TRUE)
if (!length(args)) {
  cat("可用模块（", length(mods), " 个）:\n", sep = "")
  cat(paste0("  ", mods, collapse = "\n"), "\n")
  cat("\n用法: Rscript scripts/run_module_headless.R <Module_LLM> [port]\n")
  quit(status = 0)
}

mod  <- args[1]
port <- if (length(args) >= 2) as.integer(args[2]) else 3838L

if (!mod %in% mods) {
  stop("未知模块: ", mod, "\n可用: ", paste(head(mods, 10), collapse = ", "), " ...")
}

message("启动模块 ", mod, " -> http://0.0.0.0:", port)
shiny::runApp(file.path(www, mod), host = "0.0.0.0", port = port, launch.browser = FALSE)
