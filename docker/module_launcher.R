#!/usr/bin/env Rscript
## ============================================================================
## module_launcher.R —— 容器里的"模块启动器"
##
## 为什么需要它：
##   WuKong 主界面用 rstudioapi::jobRunScript() 启动模块——每个模块是一个独立
##   Shiny 应用（inst/home/www/<Module>_LLM）。这条路径依赖 RStudio，容器里没有，
##   所以原版的 "Run module" 按钮不会弹窗，用户只能开主界面、用不了具体模块。
##
##   这个启动器把那条路径换成容器里可行的等价物：
##     页面列出 72 个模块 → 点击 → callr 后台起一个 R 进程监听 3870-3879
##     → 用 iframe 把模块页面嵌进来。对用户来说就是"点一下就进模块"。
##
## 用法：
##   Rscript module_launcher.R [port]      # 默认 0.0.0.0:3839
##
## 端口约定（compose 里已按此映射）：
##   3838  主界面
##   3839  本启动器
##   3870-3879  模块实例（最多同时 10 个）
## ============================================================================

suppressPackageStartupMessages({
  library(shiny)
  library(WuKong)
})

args <- commandArgs(trailingOnly = TRUE)
PORT <- if (length(args) >= 1) as.integer(args[[1]]) else 3839L

HOME <- system.file("home", package = "WuKong")
WWW  <- file.path(HOME, "www")

mods <- sort(list.dirs(WWW, recursive = FALSE, full.names = FALSE))
mods <- mods[grepl("_LLM$", mods)]

PORT_BASE <- 3870L
PORT_MAX  <- 3879L

## 模块名 → 中文用途（有则显示，没有就留空）
describe <- function(m) {
  key <- sub("_LLM$", "", m)
  map <- c(
    MissingValue = "缺失值填充", Norm = "归一化", CV = "变异系数", TableMerge = "表格合并",
    DEPlimma = "差异分析 (limma)", DEPttest = "差异分析 (t 检验)", DEPwilcox = "差异分析 (Wilcoxon)",
    DEPanova = "差异分析 (ANOVA)", DEPsamr = "差异分析 (SAM)", Volcano = "火山图",
    PCA = "主成分分析", PLSDA = "PLS-DA", OPLSDA = "OPLS-DA", HCA = "层次聚类",
    Kmeans = "K-means 聚类", Mfuzz = "模糊 c 均值", DNB = "动态网络标志物",
    KEGGenrich = "KEGG 富集", GOenrich = "GO 富集", gseaKEGG = "GSEA (KEGG)",
    gseaGO = "GSEA (GO)", ExploreGO = "GO 注释查询", GRA = "灰色关联分析",
    RCS = "限制立方样条", RRHO = "RRHO 一致性分析", Venn = "韦恩图",
    PiePlot = "饼图", RadarChart = "雷达图", BoxPointplot = "箱线图",
    BarPointplot = "条形图", ClusterCorNetwork = "聚类相关网络",
    FactorAnalysis = "因子分析", PowerAnalysis = "效能分析", SIMCA = "SIMCA",
    TumorPurity = "肿瘤纯度", timecourse = "时间序列"
  )
  if (key %in% names(map)) map[[key]] else ""
}

ui <- fluidPage(
  tags$head(tags$style(HTML("
    body { font-family: -apple-system, 'Segoe UI', 'Microsoft YaHei', sans-serif; }
    .mod-grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(230px, 1fr)); gap: 10px; }
    .mod-card { border: 1px solid #d8dee4; border-radius: 8px; padding: 10px 12px; background: #fff; }
    .mod-card:hover { border-color: #2c7fb8; box-shadow: 0 2px 6px rgba(44,127,184,.15); }
    .mod-name { font-weight: 600; font-size: 13px; color: #1f2933; }
    .mod-desc { font-size: 11px; color: #6b7785; margin: 2px 0 8px; min-height: 15px; }
    .mod-card button { font-size: 12px; padding: 3px 10px; }
    .running { color: #1a7f37; font-size: 11px; margin-left: 6px; }
    #frameWrap { margin-top: 16px; border-top: 1px solid #e1e4e8; padding-top: 12px; }
    iframe { width: 100%; height: 78vh; border: 1px solid #d8dee4; border-radius: 6px; background: #fff; }
    .hint { background: #f6f8fa; border-left: 3px solid #2c7fb8; padding: 10px 14px; margin-bottom: 16px;
            font-size: 13px; color: #24292f; border-radius: 4px; }
  ")),
  # 容器里的 iframe 初始 src 用 127.0.0.1，对浏览器无效；
  # 这段 JS 把它换成"当前页面的 hostname + 模块端口"，宿主/局域网访问都能通。
  tags$script(HTML("
    Shiny.addCustomMessageHandler('fixFrameHost', function(msg) {
      var f = document.getElementById('modFrame');
      if (f) f.src = window.location.protocol + '//' + window.location.hostname + ':' + msg.port + '/';
    });
  "))),
  titlePanel("WuKong 模块启动器"),
  div(class = "hint",
      HTML(paste0(
        "共 <b>", length(mods), "</b> 个分析模块。点击「打开」即在后台启动该模块，",
        "页面会在下方嵌入显示（首次启动约 10–30 秒）。<br>",
        "主界面在另一个端口（默认 <code>3838</code>）；" ,
        "本页只是" ,"开窗器" ,"，不改变任何分析逻辑。"
      ))),
  uiOutput("grid"),
  div(id = "frameWrap",
      uiOutput("frameTitle"),
      uiOutput("frame"))
)

server <- function(input, output, session) {
  ## 已启动的模块：name -> list(port, proc)
  running <- reactiveValues(map = list())

  free_port <- function() {
    used <- vapply(running$map, function(x) x$port, integer(1))
    cand <- setdiff(PORT_BASE:PORT_MAX, used)
    if (!length(cand)) return(NA_integer_)
    cand[[1]]
  }

  launch <- function(m) {
    if (!is.null(running$map[[m]]) && running$map[[m]]$proc$is_alive()) {
      return(running$map[[m]]$port)
    }
    p <- free_port()
    if (is.na(p)) {
      showNotification("端口已用满（最多同时 10 个模块）。请先在下方关闭一个。",
                       type = "error", duration = 6)
      return(NA_integer_)
    }
    ## 后台起模块；supervise=TRUE 让子进程随启动器一起结束
    proc <- callr::r_bg(
      function(dir, port) {
        shiny::runApp(dir, host = "0.0.0.0", port = port, launch.browser = FALSE)
      },
      args = list(dir = file.path(WWW, m), port = p),
      supervise = TRUE,
      stdout = "|", stderr = "|"
    )
    running$map[[m]] <- list(port = p, proc = proc)
    ## 等端口起来（最多 40 秒），避免 iframe 打开空白
    for (i in seq_len(80)) {
      if (!proc$is_alive()) break
      ok <- tryCatch({
        con <- url(sprintf("http://127.0.0.1:%d/", p), open = "rb")
        close(con)
        TRUE
      }, error = function(e) FALSE)
      if (isTRUE(ok)) break
      Sys.sleep(0.5)
    }
    p
  }

  output$grid <- renderUI({
    cards <- lapply(mods, function(m) {
      r <- running$map[[m]]
      is_up <- !is.null(r) && r$proc$is_alive()
      div(class = "mod-card",
          div(class = "mod-name", sub("_LLM$", "", m),
              if (is_up) span(class = "running", sprintf("● :%d", r$port))),
          div(class = "mod-desc", describe(m)),
          actionButton(paste0("go_", m), "打开", class = "btn-primary btn-sm"),
          if (is_up) actionButton(paste0("stop_", m), "关闭", class = "btn-default btn-sm")
      )
    })
    div(class = "mod-grid", cards)
  })

  ## 为每个模块注册点击事件
  lapply(mods, function(m) {
    observeEvent(input[[paste0("go_", m)]], {
      p <- launch(m)
      if (is.na(p)) return()
      ## 用浏览器侧的主机名拼地址：这样从宿主机/局域网访问都能正确指向映射端口
      output$frameTitle <- renderUI({
        h4(sprintf("%s（端口 %d）", sub("_LLM$", "", m), p))
      })
      output$frame <- renderUI({
        ## src 由前端 JS 补齐 hostname
        tags$iframe(id = "modFrame", src = sprintf("http://127.0.0.1:%d/", p))
      })
      session$sendCustomMessage("fixFrameHost", list(port = p))
    }, ignoreInit = TRUE)

    observeEvent(input[[paste0("stop_", m)]], {
      r <- running$map[[m]]
      if (!is.null(r) && r$proc$is_alive()) r$proc$kill()
      running$map[[m]] <- NULL
    }, ignoreInit = TRUE)
  })

  observeEvent(input$closeFrame, {
    output$frame <- renderUI(NULL)
    output$frameTitle <- renderUI(NULL)
  })
}

message(sprintf("WuKong module launcher -> http://0.0.0.0:%d  (%d modules)", PORT, length(mods)))
shiny::runApp(shinyApp(ui, server), host = "0.0.0.0", port = PORT, launch.browser = FALSE)
