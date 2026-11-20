## ============================================================================
## WuKong shared LLM layer for analysis modules (v1.5.1)
##
## Provides a common cloud + local backend for every *_LLM analysis module:
##   - unified backend selector (DeepSeek / Kimi / OpenAI / local Ollama)
##   - cloud calls through httr2 (no dependency on a running Ollama for cloud)
##   - temperature fixed at 0
##   - result collection (table + figure at the same time)
##   - one-click export bundle (HTML report + CSV + PDF + R script, zipped)
##
## Sourced by each module's app.R. No package exports are required.
## ============================================================================

`%||%` <- function(x, y) {
  if (is.null(x) || length(x) == 0) return(y)
  if (length(x) == 1 && is.na(x)) return(y)
  x
}

## ---------------------------------------------------------------------------
## Model registry (kept in sync with the main WuKong app)
## ---------------------------------------------------------------------------

wk_model_registry <- data.frame(
  provider = c("deepseek", "deepseek", "kimi", "openai", "ollama", "ollama"),
  provider_label = c(
    "DeepSeek API", "DeepSeek API",
    "Kimi / Moonshot API",
    "OpenAI / ChatGPT API",
    "Local Ollama", "Local Ollama"
  ),
  model = c(
    "deepseek-v4-flash", "deepseek-v4-pro",
    "kimi-k3",
    "gpt-5.6-luna",
    "qwen3.8:27b", "gemma3:27b"
  ),
  label = c(
    "DeepSeek V4 Flash", "DeepSeek V4 Pro",
    "Kimi K3",
    "GPT-5.6 Luna",
    "Qwen 3.8 27B", "Gemma 3 27B"
  ),
  max_context = c(1000000, 1000000, 1000000, 1000000, 256000, 128000),
  default_num_predict = c(128000, 128000, 128000, 128000, 64000, 64000),
  stringsAsFactors = FALSE
)

wk_provider_models <- function(provider) {
  wk_model_registry[wk_model_registry$provider == provider, , drop = FALSE]
}

wk_model_info <- function(provider, model) {
  df <- wk_model_registry[
    wk_model_registry$provider == provider & wk_model_registry$model == model, ,
    drop = FALSE
  ]
  if (nrow(df) == 0) {
    df <- data.frame(
      provider = provider,
      provider_label = provider,
      model = model,
      label = model,
      max_context = 128000,
      default_num_predict = 8192,
      stringsAsFactors = FALSE
    )
  }
  df[1, , drop = FALSE]
}

## Every module opens on this local model unless the user picks another one.
wk_default_ollama_model <- function() "qwen3.8:27b"

wk_ollama_choices <- function() {
  detected <- tryCatch(
    {
      x <- ollamar::list_models()
      if (is.data.frame(x) && ncol(x) >= 1) as.character(x[[1]]) else character(0)
    },
    error = function(e) character(0)
  )
  ## Registry first so that the first entry -- and therefore the default
  ## selection -- is always qwen3.8:27b, no matter what happens to be
  ## installed locally.
  unique(c(wk_default_ollama_model(), wk_provider_models("ollama")$model, detected))
}

## ---------------------------------------------------------------------------
## Backend UI (same structure as the Conversation module)
## ---------------------------------------------------------------------------

wk_llm_backend_ui <- function() {
  tagList(
    radioButtons(
      "wkmod_llm_backend",
      label = NULL,
      choices = c(
        "DeepSeek API" = "deepseek",
        "Kimi / Moonshot API" = "kimi",
        "OpenAI / ChatGPT API" = "openai",
        "Local Ollama" = "ollama"
      ),
      selected = "deepseek",
      inline = TRUE
    ),

    conditionalPanel(
      condition = "input.wkmod_llm_backend == 'deepseek'",
      passwordInput(
        "wkmod_deepseek_api_key", "DeepSeek API Key:",
        value = Sys.getenv("DEEPSEEK_API_KEY"), width = "100%"
      ),
      selectInput(
        "wkmod_deepseek_model", "DeepSeek Model:",
        choices = setNames(wk_provider_models("deepseek")$model,
                           wk_provider_models("deepseek")$label),
        selected = "deepseek-v4-flash", width = "100%"
      )
    ),

    conditionalPanel(
      condition = "input.wkmod_llm_backend == 'kimi'",
      passwordInput(
        "wkmod_kimi_api_key", "Moonshot / Kimi API Key:",
        value = Sys.getenv("MOONSHOT_API_KEY"), width = "100%"
      ),
      selectInput(
        "wkmod_kimi_model", "Kimi Model:",
        choices = setNames(wk_provider_models("kimi")$model,
                           wk_provider_models("kimi")$label),
        selected = "kimi-k3", width = "100%"
      )
    ),

    conditionalPanel(
      condition = "input.wkmod_llm_backend == 'openai'",
      passwordInput(
        "wkmod_openai_api_key", "OpenAI API Key:",
        value = Sys.getenv("OPENAI_API_KEY"), width = "100%"
      ),
      selectInput(
        "wkmod_openai_model", "OpenAI / ChatGPT Model:",
        choices = setNames(wk_provider_models("openai")$model,
                           wk_provider_models("openai")$label),
        selected = "gpt-5.6-luna", width = "100%"
      )
    ),

    conditionalPanel(
      condition = "input.wkmod_llm_backend == 'ollama'",
      radioButtons(
        "wkmod_ollama_model_mode", "Ollama Model Source:",
        choices = c("Use registered/local model" = "registered",
                    "Use custom model name" = "custom"),
        selected = "registered", inline = TRUE
      ),
      conditionalPanel(
        condition = "input.wkmod_llm_backend == 'ollama' && input.wkmod_ollama_model_mode == 'registered'",
        selectInput(
          "llmmodel", "Registered / Local Ollama Model:",
          choices = wk_ollama_choices(),
          selected = wk_default_ollama_model(), width = "100%"
        )
      ),
      conditionalPanel(
        condition = "input.wkmod_llm_backend == 'ollama' && input.wkmod_ollama_model_mode == 'custom'",
        textInput(
          "wkmod_ollama_custom_model", "Custom Ollama Model Name:",
          value = "", placeholder = "Example: qwen3.8:27b, gemma3:27b", width = "100%"
        ),
        helpText("The model name must already exist in your local Ollama service (see: ollama list).")
      )
    )
  )
}

## ---------------------------------------------------------------------------
## Backend resolution and calls
## ---------------------------------------------------------------------------

wk_backend <- function(input) {
  input$wkmod_llm_backend %||% "deepseek"
}

wk_selected_model <- function(input) {
  backend <- wk_backend(input)
  if (identical(backend, "ollama")) {
    mode <- input$wkmod_ollama_model_mode %||% "registered"
    if (identical(mode, "custom")) {
      m <- trimws(input$wkmod_ollama_custom_model %||% "")
      if (!nzchar(m)) stop("Please provide a custom Ollama model name.")
      return(m)
    }
    return(input$llmmodel %||% wk_provider_models("ollama")$model[1])
  }
  if (identical(backend, "deepseek")) return(input$wkmod_deepseek_model %||% "deepseek-v4-flash")
  if (identical(backend, "kimi")) return(input$wkmod_kimi_model %||% "kimi-k3")
  input$wkmod_openai_model %||% "gpt-5.6-luna"
}

wk_backend_label <- function(backend) {
  switch(
    backend,
    deepseek = "DeepSeek API",
    kimi = "Kimi / Moonshot API",
    openai = "OpenAI / ChatGPT API",
    ollama = "Local Ollama",
    backend
  )
}

wk_api_key <- function(input, backend) {
  switch(
    backend,
    deepseek = input$wkmod_deepseek_api_key %||% Sys.getenv("DEEPSEEK_API_KEY"),
    kimi = input$wkmod_kimi_api_key %||% Sys.getenv("MOONSHOT_API_KEY"),
    openai = input$wkmod_openai_api_key %||% Sys.getenv("OPENAI_API_KEY"),
    ""
  )
}

wk_system_prompt <- function() {
  paste(
    "You are the R analysis assistant embedded in a WuKong proteomics analysis module.",
    "Each user message contains a request, followed by the reference implementation of the module.",
    "Treat that reference as the API contract: keep the function names, object names, argument names and defaults it relies on, so that your code runs unchanged inside this module.",
    "Follow its computational logic where it already covers the request, but do not transcribe it: adapt, extend, reorder or simplify it when the request asks for something the reference does not do, and add the steps it is missing.",
    "Return exactly one fenced code block, opened with ```r and closed with ```, and no prose outside it.",
    "Short # comments inside the code are welcome when a modelling or parameter choice is not obvious.",
    "If the request asks for both a table and a figure, end the code block with a single expression:",
    "list(table = <data.frame>, plot = <ggplot>).",
    "Never invent data or numerical results that you did not obtain from executed code.",
    sep = "\n"
  )
}

## Header placed in front of the module's reference implementation.
## The same string is used to strip the reference again for display and export,
## so keep the two in sync (they both read this function).
wk_reference_header <- function() {
  paste0(
    "\n\nReference implementation of this module. ",
    "Keep its function names, object names and arguments so the code runs here, ",
    "but adapt it to my request instead of copying it line by line. ",
    "Values in the reference that are specific to the example data ",
    "(gene or protein identifiers, thresholds, file names) are placeholders: ",
    "replace them with values taken from my data or my request, ",
    "and do not reuse them unless I ask for them.\n"
  )
}

wk_empty_reply_error <- function(model) {
  sprintf(paste0("The model (%s) returned an empty answer. ",
                 "This usually means the reply was consumed by the reasoning/thinking channel, ",
                 "or the output limit was reached before any answer was written. ",
                 "Please retry, raise the output limit, or switch to another model."),
          model)
}

wk_call_llm <- function(input, messages, temperature = 0.1, num_predict = 2048,
                        add_system = TRUE, timeout = 900, think = FALSE) {
  backend <- wk_backend(input)
  model <- wk_selected_model(input)
  msgs <- if (isTRUE(add_system)) {
    c(list(list(role = "system", content = wk_system_prompt())), messages)
  } else {
    messages
  }

  if (identical(backend, "ollama")) {
    ## `think = FALSE` keeps hybrid reasoning models (e.g. Qwen3) from spending
    ## the whole output budget on the thinking channel: with thinking enabled
    ## they can finish with done_reason = "stop" and an empty `content`.
    ## Ollama ignores the flag for models that do not support thinking.
    ask_ollama <- function(use_think) {
      body <- list(
        model = model,
        messages = msgs,
        stream = FALSE,
        think = use_think,
        options = list(temperature = temperature, num_predict = num_predict)
      )
      wk_http_json("http://localhost:11434/api/chat", "", body, timeout = timeout)
    }

    obj <- ask_ollama(think)
    txt <- obj$message$content %||% ""
    if (!nzchar(trimws(txt)) && isTRUE(think)) {
      obj <- ask_ollama(FALSE)
      txt <- obj$message$content %||% ""
    }
    if (!nzchar(trimws(txt))) stop(wk_empty_reply_error(model), call. = FALSE)
    return(txt)
  }

  key <- wk_api_key(input, backend)
  if (is.null(key) || !nzchar(trimws(key))) {
    stop(sprintf("%s key is empty. Please fill in the API key or set the corresponding environment variable.",
                 wk_backend_label(backend)))
  }

  url <- switch(
    backend,
    deepseek = "https://api.deepseek.com/chat/completions",
    kimi = "https://api.moonshot.cn/v1/chat/completions",
    openai = "https://api.openai.com/v1/chat/completions"
  )

  ask_cloud <- function(max_tokens) {
    body <- list(
      model = model,
      messages = msgs,
      stream = FALSE,
      temperature = temperature,
      max_tokens = max_tokens
    )
    wk_http_json(url, key, body, timeout = timeout)
  }

  ## V4-class cloud models spend part of the output budget on their reasoning
  ## channel: with a small cap the reply is cut off in the middle of the code
  ## block and the module then finds no complete ```r block. Keep a sane floor.
  ask_tokens <- max(num_predict, 16384)
  obj <- ask_cloud(ask_tokens)
  txt <- obj$choices[[1]]$message$content %||% ""
  if (!nzchar(trimws(txt))) {
    ## Give the model more room before giving up.
    obj <- ask_cloud(max(ask_tokens * 2, 4096))
    txt <- obj$choices[[1]]$message$content %||% ""
  }
  if (!nzchar(trimws(txt))) stop(wk_empty_reply_error(model), call. = FALSE)
  txt
}

wk_http_json <- function(url, api_key, body, timeout = 900) {
  req <- httr2::request(url)
  req <- httr2::req_body_json(req, body, auto_unbox = TRUE)
  req <- httr2::req_timeout(req, timeout)
  if (nzchar(api_key)) {
    req <- httr2::req_headers(
      req,
      Authorization = paste("Bearer", api_key),
      `Content-Type` = "application/json"
    )
  }
  resp <- tryCatch(
    httr2::req_perform(req),
    error = function(e) stop(paste0("Request failed: ", conditionMessage(e)), call. = FALSE)
  )
  httr2::resp_body_json(resp, simplifyVector = FALSE)
}

wk_test_connection <- function(input) {
  backend <- wk_backend(input)
  model <- tryCatch(wk_selected_model(input), error = function(e) "")
  t0 <- Sys.time()

  res <- tryCatch({
    txt <- wk_call_llm(
      input,
      messages = list(list(role = "user", content = "Reply only with: WuKong AI connection OK.")),
      temperature = 0.1,
      num_predict = 64
    )
    list(ok = TRUE, message = trimws(txt))
  }, error = function(e) {
    list(ok = FALSE, message = conditionMessage(e))
  })

  res$backend <- backend
  res$backend_label <- wk_backend_label(backend)
  res$model <- model
  res$max_context <- tryCatch(
    wk_model_info(backend, model)$max_context,
    error = function(e) NA_integer_
  )
  res$elapsed <- round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 2)
  res
}

wk_show_test_modal <- function(test_res) {
  ok <- isTRUE(test_res$ok)
  showModal(
    modalDialog(
      title = if (ok) {
        div(style = "color:#1F4E5F;font-weight:700;", icon("circle-check"),
            " AI Model Connection Successful")
      } else {
        div(style = "color:#B55245;font-weight:700;", icon("triangle-exclamation"),
            " AI Model Connection Failed")
      },
      div(
        style = "font-size:15px;line-height:1.8;",
        tags$p(tags$b("Backend: "), test_res$backend_label %||% test_res$backend),
        tags$p(tags$b("Model: "), test_res$model),
        tags$p(tags$b("Default max context: "), paste0(test_res$max_context, " tokens")),
        tags$p(tags$b("Elapsed time: "), paste0(test_res$elapsed, " seconds")),
        tags$p(tags$b(if (ok) "Model response:" else "Error message:")),
        tags$pre(
          style = if (ok) {
            "background:#F7F5F0;border:1px solid #D8D2C4;border-radius:8px;padding:12px;color:#1F2937;white-space:pre-wrap;"
          } else {
            "background:#FFF1F0;border:1px solid #F2B8B5;border-radius:8px;padding:12px;color:#8A1F11;white-space:pre-wrap;"
          },
          test_res$message
        ),
        if (!ok) tags$p(
          style = "color:#6B7280;",
          "Please check API key, model name, network access, request quota, or local Ollama service status."
        )
      ),
      easyClose = TRUE,
      footer = modalButton("Close")
    )
  )
}

## Free GPU memory held by an Ollama model (no-op for cloud backends).
wk_unload_ollama <- function(model) {
  if (is.null(model) || !nzchar(model)) return(invisible(FALSE))
  ok <- tryCatch({
    httr2::request("http://localhost:11434/api/generate") |>
      httr2::req_body_json(list(model = model, keep_alive = 0), auto_unbox = TRUE) |>
      httr2::req_timeout(10) |>
      httr2::req_perform()
    TRUE
  }, error = function(e) FALSE)
  invisible(ok)
}

wk_llm_settings <- function(input) {
  backend <- wk_backend(input)
  list(
    backend = wk_backend_label(backend),
    model = wk_selected_model(input),
    temperature = 0.1
  )
}

## ---------------------------------------------------------------------------
## Generated-code evaluation: collect a table and a figure at the same time
## ---------------------------------------------------------------------------

wk_eval_code_impl <- function(code) {
  code <- paste(code, collapse = "\n")
  out <- list(table = NULL, plot = NULL, tables = list(), plots = list(),
              value = NULL, message = NULL, code = code)

  if (is.null(code) || !nzchar(trimws(code))) {
    out$message <- "No R code block was found in the model response."
    return(out)
  }

  env <- new.env(parent = globalenv())
  res <- tryCatch({
    exprs <- parse(text = code)
    val <- NULL
    for (i in seq_along(exprs)) {
      val <- eval(exprs[[i]], envir = env)
    }
    list(ok = TRUE, value = val)
  }, error = function(e) list(ok = FALSE, value = NULL, msg = conditionMessage(e)))

  if (!isTRUE(res$ok)) {
    out$message <- paste0("Error in generated code: ", res$msg)
    return(out)
  }

  val <- res$value
  out$value <- val

  pick_plot <- function(x) {
    inherits(x, "ggplot") || inherits(x, "pheatmap") ||
      inherits(x, "recordedplot") || inherits(x, "grob") ||
      inherits(x, "ggmatrix") || inherits(x, "gtable") ||
      inherits(x, "trellis") || inherits(x, "patchwork") ||
      inherits(x, "gglist") || inherits(x, "Heatmap") ||
      inherits(x, "HeatmapList") || inherits(x, "ggarrange")
  }
  pick_table <- function(x) (is.data.frame(x) || is.matrix(x)) && length(dim(x)) == 2

  plots <- list()
  tables <- list()
  add <- function(x, nm = "") {
    if (is.null(x)) return(invisible(NULL))
    if (pick_plot(x)) {
      plots[[length(plots) + 1L]] <<- x
      names(plots)[length(plots)] <<- nm
    } else if (pick_table(x)) {
      tables[[length(tables) + 1L]] <<- x
      names(tables)[length(tables)] <<- nm
    }
    invisible(NULL)
  }

  ## Everything the model chose to return, in the model's own order. A named list
  ## such as list(scores = df, loadings = df, p = ggplot) gives all three results.
  if (pick_plot(val) || pick_table(val)) {
    add(val, "")
  } else if (is.list(val)) {
    nm <- names(val)
    for (i in seq_along(val)) {
      add(val[[i]], if (!is.null(nm) && length(nm) >= i) nm[i] else "")
    }
  }

  ## Conservative fallback: nothing was returned, so look at the evaluation
  ## environment (one figure, one table) instead of listing every object.
  if (!length(plots) && !length(tables)) {
    plot_obj <- NULL
    table_obj <- NULL
    for (nm in rev(ls(env))) {
      x <- tryCatch(get(nm, envir = env), error = function(e) NULL)
      if (is.null(x)) next
      if (is.null(plot_obj) && pick_plot(x)) plot_obj <- x
      if (is.null(table_obj) && pick_table(x) && nrow(as.data.frame(x)) > 0) table_obj <- x
      if (!is.null(plot_obj) && !is.null(table_obj)) break
    }
    if (!is.null(plot_obj)) add(plot_obj)
    if (!is.null(table_obj)) add(table_obj)
  }

  out$plots <- plots
  out$tables <- tables
  out$plot <- if (length(plots)) plots[[1]] else NULL
  out$table <- if (length(tables)) tables[[1]] else NULL

  if (!length(plots) && !length(tables) && !is.null(val) && is.atomic(val)) {
    out$message <- paste(utils::capture.output(print(val)), collapse = "\n")
  }
  out
}

## ---------------------------------------------------------------------------
## Accessors: a module may hold several figures and several tables.
## ---------------------------------------------------------------------------

wk_result_plots <- function(state) {
  if (!is.null(state$plots)) return(state$plots)
  if (!is.null(state$plot)) return(list(state$plot))
  list()
}

wk_result_tables <- function(state) {
  if (!is.null(state$tables)) return(state$tables)
  if (!is.null(state$table)) return(list(state$table))
  list()
}

## How many result slots each module registers for rendering.
wk_max_results <- function() 6L

## Class-based figure label, falling back to the generated code.
wk_plot_kind <- function(x, code = NULL) {
  if (inherits(x, "ggmatrix")) return("scatterplot matrix (pairs plot)")
  if (inherits(x, "gglist")) return("multi-panel figure")
  if (inherits(x, "Heatmap") || inherits(x, "HeatmapList")) return("heatmap")
  if (inherits(x, "ggarrange")) return("multi-panel figure")
  if (inherits(x, "pheatmap")) return("heatmap")
  if (inherits(x, "trellis")) return("lattice plot")
  if (inherits(x, "patchwork")) return("multi-panel figure")
  if (inherits(x, "gtable")) return("figure")
  wk_chart_type(code)
}

wk_ordinal <- function(i) {
  words <- c("first", "second", "third", "fourth", "fifth", "sixth")
  if (i >= 1 && i <= length(words)) words[i] else paste0(i, "th")
}

## ---------------------------------------------------------------------------
## One-sentence captions for the results in Step 6
##   Written by the selected LLM from the actual result; never a copy of the
##   user's prompt, and specific enough to name the analysis that produced it.
## ---------------------------------------------------------------------------

## Short analysis name of each module (from its page title), used to make the
## captions specific, e.g. "one-way ANOVA test" for DEPanova.
wk_module_analysis <- c(
  AnalyzeWebPage = "web page content analysis",
  BarPointplot = "bar and point plot",
  Barplot = "barplot generation",
  BoxPointplot = "box and point plot",
  CV = "coefficient of variation (CV)",
  Celltype = "cell type annotation",
  ClusterCorNetwork = "correlation network clustering",
  ConsensusClustering = "consensus clustering",
  ContourPlot = "contour plot",
  CorPlot = "correlation plot",
  CorrelationNetwork = "correlation network plot",
  CrossErrorbarplot = "cross error bar plot",
  DEPanova = "one-way ANOVA test",
  DEPlimma = "limma differential abundance analysis",
  DEPsamr = "significance analysis of microarrays (SAM)",
  DEPttest = "Student's t-test",
  DEPwilcox = "Wilcoxon rank sum and signed rank tests",
  DNB = "dynamical network biomarkers (DNB)",
  Dendrogram = "dendrogram",
  DivergingBarplot = "diverging barplot",
  ExploreGO = "gene function exploration",
  FactorAnalysis = "factor analysis",
  FunnelPlot = "funnel plot",
  GOenrich = "GO enrichment analysis",
  GRA = "grey relational analysis",
  HCA = "hierarchical clustering analysis",
  Heatscatter = "colored scatterplot",
  HistogramDensity = "histogram and density plot",
  KEGGenrich = "KEGG enrichment analysis",
  Kmeans = "k-means clustering",
  LackofFit = "lack of fit f-test",
  LinearRegression = "linear regression",
  LogisticRegression = "logistic regression",
  LollipopChart = "lollipop chart",
  MarginalPlot = "marginal histogram/boxplot",
  Mfuzz = "Mfuzz soft clustering",
  MissingValue = "missing value imputation",
  NDM = "network degree matrix (NDM)",
  NightingalePlot = "nightingale rose plot",
  Norm = "normalization",
  OPLSDA = "OPLS-DA",
  PCA = "principal component analysis (PCA)",
  PCoA = "pCoA",
  PLSDA = "PLS-DA",
  PairPointPlot = "pair point line plot",
  PiePlot = "pie plot",
  PowerAnalysis = "power analysis",
  RCS = "restricted cubic spline (RCS) analysis",
  RDA = "redundancy analysis",
  ROCplot = "ROC plot",
  RRHO = "rank rank hypergeometric overlap (RRHO) analysis",
  RadarChart = "radarchart",
  RainCloud = "rain cloud plot",
  RankPointPlot = "rank point plot",
  RidgePlot = "ridge plot",
  SIMCA = "soft independent modelling by class analogy (SIMCA)",
  SankeyPlot = "sankey chart",
  ScatterEllipsePlot = "scatter plot with confidence ellipses",
  SurvivalPlot = "Kaplan-Meier survival analysis",
  TableMerge = "",
  TernaryPlot = "ternary plot",
  TumorPurity = "tumor purity estimation",
  UpsetPlot = "upset plot",
  Venn = "venn plot",
  Violinplot = "violin plot",
  Volcano = "volcano plot",
  WordCloud = "word cloud plot",
  ggseqlogo = "protein/DNA sequence logo plot",
  ggtreeDendrogram = "ggtree dendrogram",
  gseaGO = "gene set enrichment analysis of gene ontology",
  gseaKEGG = "gene set enrichment analysis of KEGG",
  timecourse = "time course data analysis",
  tsne = "t-SNE",
  umap = "UMAP"
)

## Infer the chart type from the generated code (specific patterns first).
wk_chart_type <- function(code) {
  c <- tolower(code %||% "")
  if (!nzchar(c)) return("figure")
  if (grepl("geom_text_wordcloud|ggwordcloud", c)) return("word cloud")
  if (grepl("ggseqlogo|geom_logo", c)) return("sequence logo")
  if (grepl("geom_halfeye|geom_half_violin|stat_halfeye", c)) return("rain cloud plot")
  if (grepl("pheatmap|geom_tile|geom_raster|heatmap\\.2|heatmap\\(", c)) return("heatmap")
  if (grepl("geom_bar|geom_col", c) && grepl("geom_point", c)) return("bar and point plot")
  if (grepl("geom_boxplot", c) && grepl("geom_point", c)) return("box and point plot")
  if (grepl("geom_errorbar|geom_errorbarh", c)) return("error-bar plot")
  if (grepl("geom_violin", c)) return("violin plot")
  if (grepl("geom_boxplot", c)) return("box plot")
  if (grepl("geom_density", c)) return("density plot")
  if (grepl("geom_histogram", c)) return("histogram")
  if (grepl("geom_bar|geom_col", c)) return("bar chart")
  if (grepl("geom_line|geom_path", c)) return("line chart")
  if (grepl("geom_point", c)) return("scatter plot")
  if (grepl("venn|upset", c)) return("set diagram")
  if (grepl("sankey", c)) return("Sankey diagram")
  if (grepl("ggtern|ternary", c)) return("ternary plot")
  if (grepl("funnel", c)) return("funnel plot")
  if (grepl("ggradar|radar", c)) return("radar chart")
  "figure"
}

wk_compact <- function(x, max_chars = 300) {
  x <- gsub("\\s+", " ", as.character(x %||% ""))
  x <- trimws(x)
  if (nchar(x) > max_chars) x <- paste0(substr(x, 1, max_chars), "\u2026")
  x
}

wk_module_name <- function(module_label) {
  trimws(sub("\\s*module$", "", module_label %||% ""))
}

wk_analysis_name <- function(module_label) {
  mod <- wk_module_name(module_label)
  if (!nzchar(mod)) return("")
  lbl <- wk_module_analysis[[mod]]
  if (is.null(lbl) || is.na(lbl)) "" else lbl
}

## "the one-way ANOVA test in the DEPanova module" / "the CV module"
wk_describe_source <- function(module_label) {
  mod <- wk_module_name(module_label)
  if (!nzchar(mod)) return("this module")
  lbl <- wk_analysis_name(module_label)

  plot_like <- grepl("(plot|chart|diagram|scatterplot)$", lbl, ignore.case = TRUE)
  method_like <- grepl(
    paste0("(test|tests|analysis|regression|clustering|imputation|normalization|",
           "enrichment|correlation|annotation|merging|power|spline|ordination|",
           "redundancy|overlap|estimation|modelling|modeling|assessment|",
           "prediction|exploration|variation)"),
    lbl, ignore.case = TRUE
  )

  if (!nzchar(lbl) || plot_like || !method_like) {
    sprintf("the %s module", mod)
  } else if (grepl(tolower(mod), tolower(lbl), fixed = TRUE)) {
    sprintf("the %s", lbl)
  } else {
    sprintf("the %s in the %s module", lbl, mod)
  }
}

## Facts about the result that the caption may refer to.
wk_caption_facts <- function(state, module_label = NULL) {
  facts <- character(0)
  lbl <- wk_analysis_name(module_label)
  if (nzchar(lbl)) facts <- c(facts, paste0("Analysis: ", lbl))

  ps <- wk_result_plots(state)
  ts <- wk_result_tables(state)

  if (length(ps)) {
    kinds <- vapply(ps, function(p) wk_plot_kind(p, state$code), character(1))
    nms <- names(ps) %||% rep("", length(ps))
    facts <- c(facts, ifelse(
      nzchar(nms),
      sprintf("Figure %d [object: %s]: %s", seq_along(ps), nms, kinds),
      sprintf("Figure %d: %s", seq_along(ps), kinds)
    ))
  }
  if (length(ts)) {
    desc <- vapply(ts, function(t) {
      df <- as.data.frame(t)
      cols <- paste(utils::head(colnames(df), 10), collapse = ", ")
      sprintf("%d rows, %d columns; column names: %s",
              nrow(df), ncol(df), if (nzchar(cols)) cols else "(none)")
    }, character(1))
    nms <- names(ts) %||% rep("", length(ts))
    facts <- c(facts, ifelse(
      nzchar(nms),
      sprintf("Table %d [object: %s]: %s", seq_along(ts), nms, desc),
      sprintf("Table %d: %s", seq_along(ts), desc)
    ))
  }
  paste(facts, collapse = "\n")
}

wk_caption_system <- function() {
  paste(
    "You write the one-sentence captions that appear above results in a proteomics report.",
    "Rules:",
    "1. Exactly one sentence per result, 12 to 30 words.",
    "2. Begin with 'Below is' or 'Below are'.",
    "3. Name the analysis or statistical test that produced the result (for example 'one-way ANOVA test', 'limma differential abundance analysis', 'k-means clustering').",
    "4. Then say what this particular result shows: the measured quantity, the grouping or comparison, and the statistic or value displayed.",
    "5. Some results are listed together with the name of the R object they came from, for example [object: EFAresult.scores] or [object: EFAresult.loadings]. That name says what the result is; describe the result that matches its own name and never swap the descriptions of two results.",
    "6. Never copy or quote the user's instruction, and never mention 'your request'.",
    "7. Plain English, no markdown, no quotation marks, no semicolons.",
    "8. Output one line per listed result, beginning with 'FIGURE <n>:' or 'TABLE <n>:' using the numbers given in the facts, and nothing else.",
    sep = "\n"
  )
}

wk_word_count <- function(x) {
  y <- trimws(as.character(x %||% ""))
  if (!nzchar(y)) return(0L)
  length(unlist(regmatches(y, gregexpr("[A-Za-z0-9][A-Za-z0-9'-]*", y))))
}

## Pull one caption out of the model reply; NULL when it is unusable.
wk_parse_caption <- function(txt, tag) {
  lines <- strsplit(as.character(txt %||% ""), "\n", fixed = TRUE)[[1]]
  pat <- paste0("^\\s*", tag, "\\s*:\\s*(.+)$")
  hit <- grep(pat, lines, ignore.case = TRUE, value = TRUE)
  if (!length(hit)) return(NULL)

  cap <- sub(pat, "\\1", hit[1], ignore.case = TRUE)
  cap <- gsub("[*_`]", "", cap)
  cap <- gsub("[\"\u201c\u201d]", "", cap)
  cap <- gsub("\\s+", " ", cap)
  cap <- trimws(cap)

  if (!grepl("^Below (is|are)\\b", cap, ignore.case = TRUE)) return(NULL)
  if (grepl("\\.\\s+[A-Z]", cap)) return(NULL)          # more than one sentence
  if (!grepl("[.!?]$", cap)) cap <- paste0(cap, ".")
  words <- wk_word_count(cap)
  if (words < 11 || words > 45) return(NULL)            # too terse or too long
  cap
}

## TRUE when the caption reuses a run of words from the user's prompt.
wk_caption_overlaps_prompt <- function(caption, prompt, window = 6) {
  tokens <- function(x) {
    y <- tolower(as.character(x %||% ""))
    unlist(regmatches(y, gregexpr("[a-z0-9]+", y)))
  }
  a <- tokens(caption)
  b <- tokens(prompt)
  if (length(a) < window || length(b) < window) return(FALSE)
  grams <- function(v) vapply(
    seq_len(length(v) - window + 1),
    function(i) paste(v[i:(i + window - 1)], collapse = " "),
    character(1)
  )
  any(grams(b) %in% grams(a))
}

## Deterministic, grammatical fallback that still names the analysis.
wk_fallback_captions <- function(state, module_label = NULL) {
  src <- wk_describe_source(module_label)
  ps <- wk_result_plots(state)
  ts <- wk_result_tables(state)
  nP <- length(ps)

  plot_caps <- character(0)
  if (nP == 1) {
    plot_caps <- sprintf("1. Below is the %s produced by %s.",
                         wk_plot_kind(ps[[1]], state$code), src)
  } else if (nP > 1) {
    kinds <- vapply(ps, function(p) wk_plot_kind(p, state$code), character(1))
    plot_caps <- c(
      sprintf("1. Below is the %s produced by %s.", kinds[1], src),
      sprintf("%d. Below is the %s %s produced by %s.",
              seq_len(nP)[-1], wk_ordinal(seq_len(nP)[-1]), kinds[-1], src)
    )
  }

  table_caps <- character(0)
  if (length(ts)) {
    idx <- nP + seq_along(ts)
    table_caps <- if (length(ts) == 1) {
      sprintf("%d. Below is the result table produced by %s.", idx[1], src)
    } else {
      c(sprintf("%d. Below is the first result table produced by %s.", idx[1], src),
        sprintf("%d. Below is the %s result table produced by %s.",
                idx[-1], wk_ordinal(seq_along(ts)[-1]), src))
    }
  }

  list(plots = plot_caps, tables = table_caps,
       plot = if (length(plot_caps)) plot_caps[1] else NULL,
       table = if (length(table_caps)) table_caps[1] else NULL)
}

## Tokens of an object name such as "EFAresult.loadings" -> c("efaresult", "loadings").
wk_name_tokens <- function(nm) {
  if (is.null(nm) || is.na(nm) || !nzchar(nm)) return(character(0))
  toks <- unique(unlist(regmatches(tolower(nm), gregexpr("[a-z]{4,}", tolower(nm)))))
  setdiff(toks, c("result", "results", "data", "table", "plot", "figure",
                  "output", "object", "matrix", "frame"))
}

## TRUE when a caption talks about a sibling result instead of its own object.
## Catches the "scores table described as the loadings table" failure directly.
wk_caption_wrong_subject <- function(caption, name, sibling_names = character(0)) {
  own <- wk_name_tokens(name)
  if (!length(own)) return(FALSE)
  sib <- unique(unlist(lapply(sibling_names, wk_name_tokens)))
  distinctive <- setdiff(own, sib)
  if (!length(distinctive)) return(FALSE)

  cap <- tolower(caption)
  stem <- function(t) substr(t, 1, 5)
  if (any(vapply(distinctive, function(t) grepl(stem(t), cap, fixed = TRUE), logical(1)))) {
    return(FALSE)
  }
  others <- unique(unlist(lapply(sibling_names, function(x) setdiff(wk_name_tokens(x), own))))
  if (!length(others)) return(FALSE)
  any(vapply(others, function(t) grepl(stem(t), cap, fixed = TRUE), logical(1)))
}

## Ask the selected LLM for one caption per result; fall back per item.
wk_make_captions <- function(state, prompt = NULL, input = NULL, module_label = NULL) {
  fb <- wk_fallback_captions(state, module_label)
  ps <- wk_result_plots(state)
  ts <- wk_result_tables(state)
  nP <- length(ps)
  nT <- length(ts)
  if ((nP + nT) == 0 || is.null(input)) return(fb)

  reply <- tryCatch({
    ask <- paste0(
      "Module: ", module_label %||% "WuKong analysis module", "\n",
      "User instruction (context only; do not quote it): ", wk_compact(prompt, 300), "\n",
      "Result facts:\n", wk_caption_facts(state, module_label), "\n\n",
      "Write:\n",
      paste0(vapply(seq_len(nP), function(i) sprintf("FIGURE %d: Below is ...\n", i),
                    character(1)), collapse = ""),
      paste0(vapply(seq_len(nT), function(j) sprintf("TABLE %d: Below is ...\n", j),
                    character(1)), collapse = "")
    )
    wk_call_llm(
      input,
      messages = list(
        list(role = "system", content = wk_caption_system()),
        list(role = "user", content = ask)
      ),
      temperature = 0.1,
      num_predict = 200 + 80 * (nP + nT),
      add_system = FALSE,
      timeout = 60
    )
  }, error = function(e) NULL)

  if (is.null(reply) || !nzchar(reply)) return(fb)
  out <- fb

  pnames <- names(ps) %||% rep("", nP)
  tnames <- names(ts) %||% rep("", nT)

  for (i in seq_len(nP)) {
    cap <- wk_parse_caption(reply, sprintf("FIGURE %d", i))
    if (!is.null(cap) && !wk_caption_overlaps_prompt(cap, prompt) &&
        !wk_caption_wrong_subject(cap, pnames[i], pnames[-i])) {
      out$plots[i] <- paste0(i, ". ", cap)
    }
  }
  for (j in seq_len(nT)) {
    cap <- wk_parse_caption(reply, sprintf("TABLE %d", j))
    if (!is.null(cap) && !wk_caption_overlaps_prompt(cap, prompt) &&
        !wk_caption_wrong_subject(cap, tnames[j], tnames[-j])) {
      out$tables[j] <- paste0(nP + j, ". ", cap)
    }
  }
  out$plot <- if (length(out$plots)) out$plots[1] else NULL
  out$table <- if (length(out$tables)) out$tables[1] else NULL
  out
}

## Caption block shown above result `i` of `kind` ("plots" or "tables").
wk_caption_ui <- function(state, kind = c("plots", "tables"), i = 1L) {
  kind <- match.arg(kind)
  caps <- state$captions[[kind]]
  if (is.null(caps) || length(caps) < i) return(NULL)
  txt <- caps[[i]]
  if (is.null(txt) || is.na(txt) || !nzchar(txt)) return(NULL)
  shiny::div(style = "font-weight:600; color:#18566A; margin:12px 0 4px 0;", txt)
}

wk_eval_code <- function(code, prompt = NULL, input = NULL, module_label = NULL) {
  out <- wk_eval_code_impl(code)
  out$captions <- wk_make_captions(out, prompt, input, module_label)
  out
}

## ---------------------------------------------------------------------------
## Reporting helpers
## ---------------------------------------------------------------------------

wk_html_escape <- function(x) {
  x <- as.character(x)
  x <- gsub("&", "&amp;", x, fixed = TRUE)
  x <- gsub("<", "&lt;", x, fixed = TRUE)
  x <- gsub(">", "&gt;", x, fixed = TRUE)
  x <- gsub('"', "&quot;", x, fixed = TRUE)
  x
}

wk_strip_reference <- function(txt) {
  txt <- as.character(txt %||% "")
  header <- sub("^\\s*", "", wk_reference_header())
  out <- sub(paste0("(?s)\\s*", gsub("([][{}()+*^$|\\\\?.])", "\\\\\\1", header), ".*$"),
             "", txt, perl = TRUE)
  ## Legacy wordings, kept so that old conversations and old reports still strip.
  out <- sub("(?s)\\s*Please\\s+(just copy|give me all R codes).*$", "", out, perl = TRUE)
  out
}

wk_collect_params <- function(input) {
  nm <- names(input)
  if (is.null(nm)) return(list())
  drop <- grepl(
    paste0(
      "(api_key|_key$|apikey|user_input|^send$|^example|test_ai|llmmodel|",
      "backend|_model$|_model_mode|^file[0-9]*$|datapath|loaddatatype|",
      "resultsout|heightx2|widthx2|ollama)"
    ),
    nm, ignore.case = TRUE
  ) | grepl("^(mcsbtn|btn|action|start|clear|download)", nm, ignore.case = TRUE)

  keep <- nm[!drop]
  out <- list()
  for (k in keep) {
    v <- tryCatch(shiny::isolate(input[[k]]), error = function(e) NULL)
    if (is.null(v) || is.function(v) || is.data.frame(v)) next
    if (length(v) == 0 || length(v) > 6) next
    out[[k]] <- paste(as.character(v), collapse = ", ")
  }
  out
}

wk_data_label <- function(input) {
  for (id in c("file1", "file2", "file3")) {
    f <- input[[id]]
    if (!is.null(f) && is.data.frame(f) && nrow(f) > 0 && "name" %in% names(f)) {
      return(paste(as.character(f$name), collapse = ", "))
    }
  }
  "Example data (bundled with the module)"
}

wk_kv_table_html <- function(x) {
  if (!length(x)) return("<p class='muted'>No values recorded.</p>")
  rows <- paste0(
    "<tr><th>", wk_html_escape(names(x)), "</th><td>", wk_html_escape(unlist(x)), "</td></tr>",
    collapse = "\n"
  )
  paste0("<table class='kv'>", rows, "</table>")
}

wk_chat_html <- function(chat) {
  if (!length(chat)) return("<p class='muted'>No conversation recorded.</p>")
  blocks <- vapply(chat, function(m) {
    role <- m$role %||% "user"
    txt <- m$content %||% ""
    if (identical(role, "user")) txt <- wk_strip_reference(txt)
    paste0(
      "<div class='msg ",
      if (identical(role, "user")) "user" else "assistant",
      "'><div class='role'>",
      if (identical(role, "user")) "User" else "Assistant",
      "</div><div class='body'>",
      gsub("\n", "<br>", wk_html_escape(txt), fixed = TRUE),
      "</div></div>"
    )
  }, character(1))
  paste(blocks, collapse = "\n")
}

wk_report_html <- function(state, params, llm, chat, data_label, start_time,
                           module_label = "WuKong analysis module") {
  tabs <- wk_result_tables(state)
  plots <- wk_result_plots(state)
  nT <- length(tabs)
  nP <- length(plots)

  result_rows <- paste0(
    if (nP) paste0(vapply(seq_len(nP), function(i) {
      sprintf("<tr><th>Figure %d</th><td>%s</td></tr>", i,
              wk_html_escape(if (i == 1) "figure_result.pdf" else sprintf("figure_result_%d.pdf", i)))
    }, character(1)), collapse = "") else "<tr><th>Figure result</th><td>none</td></tr>",
    if (nT) paste0(vapply(seq_len(nT), function(i) {
      sprintf("<tr><th>Table %d</th><td>%s (%s)</td></tr>", i,
              wk_html_escape(if (i == 1) "table_result.csv" else sprintf("table_result_%d.csv", i)),
              wk_html_escape(paste(dim(as.data.frame(tabs[[i]])), collapse = " x ")))
    }, character(1)), collapse = "") else "<tr><th>Table result</th><td>none</td></tr>",
    if (length(state$captions$plots)) paste0(vapply(seq_along(state$captions$plots), function(i)
      sprintf("<tr><th>Figure %d caption</th><td>%s</td></tr>", i,
              wk_html_escape(state$captions$plots[i])), character(1)), collapse = ""),
    if (length(state$captions$tables)) paste0(vapply(seq_along(state$captions$tables), function(i)
      sprintf("<tr><th>Table %d caption</th><td>%s</td></tr>", i,
              wk_html_escape(state$captions$tables[i])), character(1)), collapse = "")
  )

  paste0(
    "<!DOCTYPE html><html><head><meta charset='utf-8'>",
    "<title>WuKong LLM analysis report</title>",
    "<style>",
    "body{font-family:-apple-system,Segoe UI,Arial,sans-serif;margin:32px;color:#243b43;background:#f7fbfc;}",
    "h1{color:#18566A;border-bottom:3px solid #18566A;padding-bottom:8px;font-size:22px;}",
    "h2{color:#18566A;font-size:16px;margin-top:26px;}",
    ".card{background:#fff;border:1px solid #d8e6ec;border-radius:8px;padding:16px;margin-bottom:16px;}",
    "table.kv{border-collapse:collapse;width:100%;font-size:13px;}",
    "table.kv th{text-align:left;width:38%;background:#E1EFF7;border:1px solid #d8e6ec;padding:6px 8px;}",
    "table.kv td{border:1px solid #d8e6ec;padding:6px 8px;}",
    ".msg{border-radius:6px;padding:8px 10px;margin-bottom:8px;font-size:13px;}",
    ".msg.user{background:#E1EFF7;} .msg.assistant{background:#EAEAEA;}",
    ".role{font-weight:bold;color:#18566A;margin-bottom:4px;}",
    ".muted{color:#7b8f97;font-size:13px;}",
    "pre{background:#f2f7f9;border:1px solid #d8e6ec;border-radius:6px;padding:10px;white-space:pre-wrap;word-break:break-word;font-size:12px;}",
    "</style></head><body>",
    "<h1>WuKong LLM-Assisted Analysis Report</h1>",
    "<div class='card'><table class='kv'>",
    "<tr><th>Module</th><td>", wk_html_escape(module_label), "</td></tr>",
    "<tr><th>Uploaded data</th><td>", wk_html_escape(data_label), "</td></tr>",
    "<tr><th>Analysis started at</th><td>", wk_html_escape(start_time), "</td></tr>",
    "<tr><th>Report generated at</th><td>", wk_html_escape(format(Sys.time(), "%Y-%m-%d %H:%M:%S")), "</td></tr>",
    result_rows,
    "</table></div>",
    "<h2>1. Analysis parameters (Step 3. Adjust Parameters)</h2>",
    "<div class='card'>", wk_kv_table_html(params), "</div>",
    "<h2>2. LLM backend settings</h2>",
    "<div class='card'>", wk_kv_table_html(llm), "</div>",
    "<h2>3. Conversation</h2>",
    "<div class='card'>", wk_chat_html(chat), "</div>",
    "<h2>4. Generated R code</h2>",
    "<div class='card'><pre>", wk_html_escape(state$code %||% ""), "</pre></div>",
    if (!is.null(state$message) && nzchar(state$message))
      paste0("<h2>5. Execution message</h2><div class='card'><pre>",
             wk_html_escape(state$message), "</pre></div>") else "",
    "</body></html>"
  )
}

wk_export_bundle <- function(file, state, params, llm, chat, data_label, start_time,
                             module_label = "WuKong analysis module",
                             fig_width = 8, fig_height = 6) {
  td <- tempfile("wk_llm_bundle_")
  dir.create(td, recursive = TRUE, showWarnings = FALSE)
  on.exit(unlink(td, recursive = TRUE, force = TRUE), add = TRUE)

  files <- character(0)

  tabs <- wk_result_tables(state)
  for (i in seq_along(tabs)) {
    f <- file.path(td, if (i == 1) "table_result.csv" else sprintf("table_result_%d.csv", i))
    utils::write.csv(as.data.frame(tabs[[i]]), f, row.names = TRUE, fileEncoding = "UTF-8")
    files <- c(files, f)
  }

  plots <- wk_result_plots(state)
  for (i in seq_along(plots)) {
    f <- file.path(td, if (i == 1) "figure_result.pdf" else sprintf("figure_result_%d.pdf", i))
    ok <- tryCatch({
      grDevices::pdf(f, width = fig_width, height = fig_height)
      print(plots[[i]])
      grDevices::dev.off()
      TRUE
    }, error = function(e) {
      try(grDevices::dev.off(), silent = TRUE)
      FALSE
    })
    if (ok && file.exists(f)) files <- c(files, f)
  }

  if (!is.null(state$code) && nzchar(state$code)) {
    f <- file.path(td, "generated_R_code.R")
    writeLines(state$code, f, useBytes = TRUE)
    files <- c(files, f)
  }

  f <- file.path(td, "report.html")
  writeLines(
    wk_report_html(state, params, llm, chat, data_label, start_time, module_label),
    f, useBytes = TRUE
  )
  files <- c(files, f)

  if (!length(files)) {
    stop("No results are available to export yet.")
  }

  wk_zip(file, files, td)
  invisible(file)
}

wk_zip <- function(zipfile, files, root) {
  if (!grepl("^([A-Za-z]:)?[/\\\\]", zipfile)) {
    zipfile <- file.path(getwd(), zipfile)
  }
  zipfile <- normalizePath(zipfile, winslash = "/", mustWork = FALSE)
  if (requireNamespace("zip", quietly = TRUE)) {
    zip::zipr(zipfile = zipfile, files = basename(files), root = root)
    return(invisible(zipfile))
  }
  old <- setwd(root)
  on.exit(setwd(old), add = TRUE)
  utils::zip(zipfile = zipfile, files = basename(files), flags = "-r9X")
  invisible(zipfile)
}
