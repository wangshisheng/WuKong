library(shiny)
library(httr)
library(ollamar)
library(markdown)
library(ggplot2)
library(shinyjs)
library(shinyBS)
library(shinyWidgets)
library(DT)
library(openxlsx)
## ---- WuKong shared LLM layer (cloud + local), v1.5.1 ----
list_modelsx <- list(tryCatch(ollamar::list_models()[[1]],
                              error = function(e) c("qwen3.8:27b", "gemma3:27b")))
local({
  ## Working-copy paths come first: when WuKong is also installed as a package,
  ## system.file() would otherwise shadow these files with an older copy.
  cand <- c(
    file.path("..", "_shared", "wk_llm_cloud.R"),
    file.path("..", "..", "home", "www", "_shared", "wk_llm_cloud.R"),
    file.path("..", "..", "inst", "home", "www", "_shared", "wk_llm_cloud.R"),
    system.file("home/www/_shared/wk_llm_cloud.R", package = "WuKong")
  )
  cand <- cand[nzchar(cand) & file.exists(cand)]
  if (!length(cand)) stop("Cannot locate wk_llm_cloud.R (WuKong shared LLM layer).")
  sys.source(cand[1], envir = globalenv())
})
# Define UI
ui <- fluidPage(
  shinyjs::useShinyjs(),
  titlePanel("Two tables merging with the assistance of LLMs"),
  tagList(
    tags$head(
      tags$link(rel="stylesheet", type="text/css",href="busystyle.css"),
      tags$link(rel="stylesheet", type="text/css", href="mainstyle.css"),
      tags$script(type="text/javascript", src = "busy.js"),
      tags$style(type="text/css", "
                           #loadmessage {
                     position: fixed;
                     top: 0px;
                     left: 0px;
                     width: 100%;
                     height:100%;
                     padding: 250px 0px 5px 0px;
                     text-align: center;
                     font-weight: bold;
                     font-size: 100px;
                     color: #000000;
                     background-color: #D6D9E4;
                     opacity:0.6;
                     z-index: 105;
                     }
                     "),
      tags$script('
                            var dimension = [0, 0];
                    $(document).on("shiny:connected", function(e) {
                    dimension[0] = window.innerWidth;
                    dimension[1] = window.innerHeight;
                    Shiny.onInputChange("dimension", dimension);
                    });
                    $(window).resize(function(e) {
                    dimension[0] = window.innerWidth;
                    dimension[1] = window.innerHeight;
                    Shiny.onInputChange("dimension", dimension);
                    });
                    '),
      tags$style(type="text/css", "
                   #tooltip {
			position: absolute;
			border: 1px solid #333;
			background: #fff;
			padding: 1px;
			color: #333;
      display: block;
      width:300px;
      z-index:5;
		}
                   "),#F5F5DC
      tags$style(type="text/css", "
                   #tooltip2 {
			position: absolute;
			border: 1px solid #333;
			background: #fff;
			padding: 1px;
			color: #333;
      display: block;
      width:300px;
      z-index:5;
		}
                   "),
      tags$style(type="text/css", "
                   #tooltip3 {
			position: absolute;
			border: 1px solid #333;
			background: #fff;
			padding: 1px;
			color: #333;
      display: block;
      width:300px;
      z-index:5;
		}
                   "),
      tags$style(type="text/css", "
                   #tooltip4 {
			position: absolute;
			border: 1px solid #333;
			background: #fff;
			padding: 1px;
			color: #333;
      display: block;
      width:300px;
      z-index:5;
		}
                   "),
      tags$style(type="text/css", "
                   #tooltip5 {
			position: absolute;
			border: 1px solid #333;
			background: #fff;
			padding: 1px;
			color: #333;
      display: block;
      width:300px;
      z-index:5;
		}
                   "),
      tags$style(type="text/css", "
                   #tooltip6 {
			position: absolute;
			border: 1px solid #333;
			background: #fff;
			padding: 1px;
			color: #333;
      display: block;
      width:300px;
      z-index:5;
		}
                   ")
    )
  ),
  conditionalPanel(condition="$('html').hasClass('shiny-busy')",
                   tags$div(h2(strong("Thinking......")),img(src="rmd_loader.gif"),id="loadmessage")),
  fluidRow(
    column(2,
           h4("1. Upload expression data:"),
           radioButtons(
             "loaddatatype",
             label = NULL,
             choices = list("I. Upload" = 1,"II. Load example data"=2),
             selected = 1,
             inline = TRUE
           ),
           tags$hr(style="border-color: grey80;"),
           conditionalPanel(
             condition = "input.loaddatatype==1",
             fileInput('file1', h5('1.1. Import table 1：'),accept=c('.csv','.txt')),
             #checkboxInput('header', 'First row as column names ?', TRUE),
             #checkboxInput('firstcol', 'First column as row names ?', TRUE),
             tags$hr(style="border-color: grey80;"),
             fileInput('file2', h5('1.2. Import table 2：'),accept=c('.csv','.txt'))#,
             #h4("2. Samples information:"),
             #textInput("grnums",h5("2.1. Group and replicate number:"),value = ""),
             #bsTooltip("grnums",'Type in the group number and replicate number here. Please note, the group number and replicate number are linked with ";", and the replicate number of each group is linked with "-". For example, if you have two groups, each group has three replicates, then you should type in "2;3-3" here. Similarly, if you have 3 groups with 5 replicates in every groups, you should type in "3;5-5-5".',
             #          placement = "right",options = list(container = "body")),
             #textInput("grnames",h5("2.2. Group names:"),value = ""),
             #bsTooltip("grnames",'Type in the group names of your samples. Please note, the group names are linked with ";". For example, there are two groups, you can type in "Control;Experiment".',
             #          placement = "right",options = list(container = "body"))
           ),
           conditionalPanel(
             condition = "input.loaddatatype==2",
             downloadButton("loaddatadownload1","Download example table 1",style="color: #fff; background-color: #6495ED; border-color: #6495ED"),
             tags$hr(style="border-color: grey80;"),
             downloadButton("loaddatadownload2","Download example table 2",style="color: #fff; background-color: #6495ED; border-color: #6495ED")#,
             #h4("2. Samples information:"),
             #textInput("examgrnums",h5("2.1. Group and replicate number:"),value = "2;4-4"),
             #textInput("examgrnames",h5("2.2. Group names:"),value = "A;B")
           ),
           tags$hr(style="border-color: grey80;"),
           actionButton("mcsbtn_datainputview1","Review table 1",icon("file-alt"),
                        style="color: black; background-color: #E6E6FA; border-color: #E6E6FA"),
           tags$hr(style="border-color: grey80;"),
           actionButton("mcsbtn_datainputview2","Review table 2",icon("file-alt"),
                        style="color: black; background-color: #E6E6FA; border-color: #E6E6FA"),
           tags$hr(style="border-color: grey80;"),
    ),
    column(5,
           div(
             class = "chat-container",
             h4("2. Conversation:"),
             htmlOutput("chat_output")
           )
    ),
    column(5,
           div(
             class = "result-container",
             h4("3. Results:"),
             #h5("4.1. Default plot:"),
             #downloadButton("mergedefaultplotdl","Download"),
             #div(style = "overflow-x: auto;", plotOutput("mergeplot")),
             h5("3.2. Adjusted results by LLMs:"),
             fluidRow(
               column(4, downloadButton("wkmod_download_all", "Download all results")),
               column(4, div(style = "display: flex; align-items: center; gap: 6px;",
                             span(h5("Height:")), numericInput("heightx2", NULL, 700))),
               column(4, div(style = "display: flex; align-items: center; gap: 6px;",
                             span(h5("Width:")), numericInput("widthx2", NULL, 700)))
             ),
             div(style = "overflow-x: auto; overflow-y: auto;", uiOutput("code_output")),
             div(style = "margin-top: 6px;", uiOutput("wkmod_plot_ui")),
             div(style = "margin-top: 6px;", uiOutput("wkmod_table_ui"))
           )
    )
  ),
  div(
    class = "input-container",
    div(style = "position: relative; width: 100%;",
        textAreaInput("user_input", NULL, value = "", width = "100%", height = "100px",
                      placeholder = "Type your message here...")
    )
  ),
  div(
    style = "display: flex; align-items: flex-start; gap: 12px; margin-top: 8px;",
    div(
      style = "flex: 1 1 auto; min-width: 0;",
      tags$label("LLM Backend Settings:",
                 style = "display: block; margin: 0 0 4px 0; padding: 0; font-weight: bold; color: #1F4E5F;"),
      wk_llm_backend_ui()
    ),
    div(
      style = "flex: 0 0 178px; display: flex; flex-direction: column; gap: 8px; margin: 0; padding: 0;",
      actionButton("send", "Send",
                   style = "width: 100%; margin: 0; color: #FFFFFF; background-color: #18566A; border-color: #18566A; font-weight: bold;"),
      actionButton("example_link", "Prompt example",
                   style = "width: 100%; margin: 0; color: #333333; background-color: #EAEAEA; border-color: #CCCCCC;"),
      actionButton("wkmod_test_ai_connection", "Test AI Connection",
                   style = "width: 100%; margin: 0; color: #14505F; background-color: #E1EFF7; border-color: #B7D8E6;")
    )
  ),
  tags$head(tags$style(HTML("
    body {
      font-family: Arial, sans-serif;
      margin: 0;
      padding: 0;
      box-sizing: border-box;
    }
    .chat-container {
      border: 1px solid #ddd;
      border-radius: 5px;
      padding: 15px;
      background-color: #f9f9f9;
      max-height: calc(100vh - 250px);
      overflow-y: auto;
      margin-bottom: 20px;
    }
    .result-container {
      border: 1px solid #ddd;
      border-radius: 5px;
      padding: 15px;
      background-color: #fff;
      max-height: calc(100vh - 250px);
      overflow-y: auto;
      margin-bottom: 20px;
    }
    .user, .assistant {
      margin-bottom: 15px;
    }
    .user {
      text-align: left;
    }
    .assistant {
      text-align: left;
    }
    .message {
      max-width: 70%;
      padding: 10px;
      border-radius: 10px;
      font-size: 16px;
      line-height: 1.5;
    }
    .user .message {
      background-color: #e0f7fa;
      margin-left: auto;
    }
    .assistant .message {
      background-color: #f1f8e9;
    }
    .input-container {
      position: relative;
      width: 100%;
      background-color: #f9f9f9;
      border: 1px solid #dfe6e9;
      border-radius: 8px;
      padding: 15px;
      margin-bottom: 20px;
      box-shadow: 0 2px 4px rgba(0, 0, 0, 0.08);
    }
    .btn-primary, .btn-danger {
      margin-left: -10px;
      margin-right: 35px;
      margin-bottom: 30px;
    }
    .btn-primary {
      background-color: #007bff;
      color: white;
      border: none;
      padding: 10px 20px;
      border-radius: 5px;
    }
    .btn-primary:hover {
      background-color: #0056b3;
    }
    .btn-danger {
      background-color: #dc3545;
      color: white;
      border: none;
      padding: 10px 20px;
      border-radius: 5px;
    }
    .btn-danger:hover {
      background-color: #c82333;
    }
  "))),
  tags$script(HTML("
    $(document).on('shiny:connected', function() {
      $('#example_link').on('click', function(e) {
        e.preventDefault();
        Shiny.setInputValue('example_clicked', true, {priority: 'event'});
      });
    });
  "))
)

# Define server logic
server <- function(input, output, session) {
  options(shiny.maxRequestSize=100*1024^2)
  usertimenum<-as.numeric(Sys.time())
  examplepeakdatas1<-reactive({
    library(writexl)
    dataread<-read.csv("Exampledata1.csv",stringsAsFactors = F,check.names = F,row.names = 1)
    dataread<-dataread[1:200,]
    dataread
  })
  output$loaddatadownload1<-downloadHandler(
    filename = function(){paste("Example_ExpressionData1_",usertimenum,".csv",sep="")},
    content = function(file){
      write.csv(examplepeakdatas1(),file,row.names = T)
    }
  )
  examplepeakdatas2<-reactive({
    library(writexl)
    dataread<-read.csv("Exampledata1.csv",stringsAsFactors = F,check.names = F,row.names = 1)
    dataread<-dataread[c(50:150,208:230),]
    dataread
  })
  output$loaddatadownload2<-downloadHandler(
    filename = function(){paste("Example_ExpressionData2_",usertimenum,".csv",sep="")},
    content = function(file){
      write.csv(examplepeakdatas2(),file,row.names = T)
    }
  )
  peaksdataout1<-reactive({
    files1 <- input$file1
    if (is.null(files1)){
      dataread<-data.frame(Description="No data. Please upload the expression data, or load the example data to check first.")
    }else{
      #if(sum(input$firstcol)==1){
      rownametf<-1
      #}else{
      #  rownametf<-NULL
      #}
      if(length(grep("\\.csv$",files1$datapath))>0){
        sepchar<-","
      }else{
        sepchar<-"\t"
      }
      dataread<-read.csv(files1$datapath,header=T,check.names = F,sep=sepchar,
                         row.names = rownametf,stringsAsFactors = F)
    }
    dataread
  })
  peaksdataout2<-reactive({
    files2 <- input$file2
    if (is.null(files2)){
      dataread<-data.frame(Description="No data. Please upload the expression data, or load the example data to check first.")
    }else{
      #if(sum(input$firstcol)==1){
      rownametf<-1
      #}else{
      #  rownametf<-NULL
      #}
      if(length(grep("\\.csv$",files2$datapath))>0){
        sepchar<-","
      }else{
        sepchar<-"\t"
      }
      dataread<-read.csv(files2$datapath,header=T,check.names = F,sep=sepchar,
                         row.names = rownametf,stringsAsFactors = F)
    }
    dataread
  })
  
  observeEvent(input$mcsbtn_datainputview1,{
    showModal(modalDialog(
      title = "Uploaded table 1",
      output$peaksdata<-renderDataTable({
        if(input$loaddatatype==1){
          peaksdatax1<<-peaksdataout1()
          datatable(peaksdatax1, options = list(pageLength = 10,scrollX = TRUE))
        }else{
          datatable(examplepeakdatas1(), options = list(pageLength = 10,scrollX = TRUE))
        }
      }),
      size ="l",
      easyClose = TRUE,
      footer = modalButton("Cancel")
    ))
  })
  observeEvent(input$mcsbtn_datainputview2, {
    showModal(modalDialog(
      title = "Uploaded table 2",
      output$peaksdata<-renderDataTable({
        if(input$loaddatatype==1){
          peaksdatax2<<-peaksdataout2()
          datatable(peaksdatax2, options = list(pageLength = 10,scrollX = TRUE))
        }else{
          datatable(examplepeakdatas2(), options = list(pageLength = 10,scrollX = TRUE))
        }
      }),
      size ="l",
      easyClose = TRUE,
      footer = modalButton("Cancel")
    ))
  })
  ######
  mergeplotdataout1<-reactive({
    if(input$loaddatatype==1){
      peaksdatax<-peaksdataout1()
    }else{
      peaksdatax<-examplepeakdatas1()
    }
    peaksdatax
  })
  mergeplotdataout2<-reactive({
    if(input$loaddatatype==1){
      peaksdatax<-peaksdataout2()
    }else{
      peaksdatax<-examplepeakdatas2()
    }
    peaksdatax
  })
  ######
  chat_history <- reactiveVal(list())
  code_result <- reactiveVal(NULL)
  wk_state <- reactiveVal(list())
  typetimes<-1
  
  observeEvent(input$example_clicked, {
    updateTextInput(session, "user_input", value = "Merge the two uploaded tables by the shared ID column with an inner join, and report the row counts before and after merging. Refer to inner codes.")
  })
  
  observeEvent(input$send, {
    mergedata1<<-mergeplotdataout1()
    mergedata2<<-mergeplotdataout2()
    user_inputx<<-input$user_input
    user_inputx1<-grep("Refer to inner codes(\\.)?|=>",user_inputx,ignore.case = T)
    #req(input$user_input)
    if(length(user_inputx1)>0){
      typetext1<-'
        mergedata1$ID<-rownames(mergedata1)
        mergedata2$ID<-rownames(mergedata2)
        mergedata<-base::merge(mergedata1,mergedata2,by.x = "ID", by.y = "ID", all = FALSE, 
                               all.x = FALSE, all.y = FALSE,sort=F)
        mergedata
      '
      user_message <- paste0(input$user_input, wk_reference_header(), typetext1)
    }else{
      user_message <- input$user_input
    }
    #user_message <- input$user_input
    typetimes<<-typetimes+1
    chat_history(c(chat_history(), list(list(role = "user", content = user_message))))
    messagesx <<- chat_history()
    llmmodelx <<- wk_selected_model(input)
    response_message <- tryCatch(
      wk_call_llm(input = input, messages = messagesx, temperature = 0.1, num_predict = 8048),
      error = function(e) paste0("LLM call failed: ", conditionMessage(e))
    )
    chat_history(c(chat_history(), list(list(role = "assistant", content = response_message))))
    # Convert Markdown to HTML
    convert_to_html <- function(text){
      markdownToHTML(text = text, fragment.only = TRUE)
    }
    messagesx1 <<- chat_history()
    new_chat <- lapply(chat_history(),function(x){
      if (x$role == "user"){
        paste0(
          '<div class="user"><div class="message"><strong>User:</strong> ', 
          convert_to_html(wk_strip_reference(x$content)), 
          '</div></div>'
        )
      }else{
        paste0('<div class="assistant"><div class="message"><strong>Assistant:</strong> ', convert_to_html(x$content), '</div></div>')
      }
    })
    
    updateTextInput(session, "user_input", value = "")
    output$chat_output <- renderUI({
      HTML(paste(new_chat, collapse = "\n"))
    })
    # Check for R code and execute
    mergedata1<<-mergeplotdataout1()
    mergedata2<<-mergeplotdataout2()
    response_messagex <<- response_message
    if (grepl("```R|```r", response_messagex) | grepl("```", response_messagex)) {
      #r_code <- sub(".*```R|.*\n\n```", "", response_messagex[length(response_messagex)])
      #r_code <- sub("```\n\n.*|```.*", "", r_code)
      matches1 <- regexpr("```(R|r)(.*?)```", response_messagex)
      extracted <- regmatches(response_messagex, matches1)
      r_code <- gsub("```","",gsub("^```(R|r)", "", extracted))
      r_code <- trimws(r_code)
      wk_eval <- wk_eval_code(r_code, input$user_input, input, "TableMerge module")
      code_result(wk_eval$value)
      wk_state(wk_eval)
    } else {
      code_result(NULL)
      wk_state(list(message = if (grepl("^LLM call failed", response_message)) response_message else "No R code block was found in the model response."))
    }
  })
    observeEvent(input$wkmod_test_ai_connection, {
      showModal(
        modalDialog(
          title = div(
            style = "color:#1F4E5F;font-weight:700;",
            icon("spinner"),
            " Testing AI Connection..."
          ),
          div(
            style = "font-size:15px;line-height:1.8;",
            tags$p("WuKong is testing the selected AI backend and model with its default maximum context setting.")
          ),
          footer = NULL,
          easyClose = FALSE
        )
      )
      res <- wk_test_connection(input)
      removeModal()
      wk_show_test_modal(res)
    })

    ## Free GPU memory when the user switches to another local model.
    wk_prev_llm <- reactiveVal(NULL)
    observeEvent(
      list(input$wkmod_llm_backend, input$llmmodel,
           input$wkmod_ollama_model_mode, input$wkmod_ollama_custom_model),
      {
        cur_backend <- wk_backend(input)
        cur_model <- tryCatch(wk_selected_model(input), error = function(e) NULL)
        prev <- wk_prev_llm()
        if (!is.null(prev) && identical(prev$backend, "ollama") &&
            !identical(prev$model, cur_model)) {
          wk_unload_ollama(prev$model)
        }
        wk_prev_llm(list(backend = cur_backend, model = cur_model))
      }
    )

    output$code_output <- renderUI({
      st <- wk_state()
      if (is.null(st$message) || !nzchar(st$message)) return(NULL)
      HTML(paste0("<pre style='white-space:pre-wrap; word-break:break-word; margin:0;'>",
                  wk_html_escape(st$message), "</pre>"))
    })

    ## Step 6 can hold several figures and several tables: the model may return
    ## a named list such as list(plot = , scores = , loadings = ).
    output$wkmod_plot_ui <- renderUI({
      st <- wk_state()
      plots <- wk_result_plots(st)
      if (!length(plots)) return(NULL)
      hh <- suppressWarnings(as.numeric(input$heightx2))
      if (is.na(hh) || hh < 150) hh <- 700
      tagList(lapply(seq_along(plots), function(i) {
        tagList(
          wk_caption_ui(st, "plots", i),
          plotOutput(paste0("wkmod_plot_", i), width = "100%", height = paste0(hh, "px"))
        )
      }))
    })

    local({
      for (i in seq_len(wk_max_results())) {
        local({
          ii <- i
          output[[paste0("wkmod_plot_", ii)]] <- renderPlot({
            plots <- wk_result_plots(wk_state())
            if (length(plots) >= ii) print(plots[[ii]])
          })
        })
      }
    })

    output$wkmod_table_ui <- renderUI({
      st <- wk_state()
      tabs <- wk_result_tables(st)
      if (!length(tabs)) return(NULL)
      tagList(lapply(seq_along(tabs), function(i) {
        tagList(
          wk_caption_ui(st, "tables", i),
          dataTableOutput(paste0("wkmod_table_", i))
        )
      }))
    })

    local({
      for (i in seq_len(wk_max_results())) {
        local({
          ii <- i
          output[[paste0("wkmod_table_", ii)]] <- renderDataTable({
            tabs <- wk_result_tables(wk_state())
            if (length(tabs) >= ii) {
              datatable(as.data.frame(tabs[[ii]]), options = list(pageLength = 10, scrollX = TRUE))
            }
          })
        })
      }
    })

    output$wkmod_download_all <- downloadHandler(
      filename = function() {
        paste0("WuKong_LLM_results_", format(Sys.time(), "%Y%m%d_%H%M%S"), ".zip")
      },
      content = function(file) {
        ww <- suppressWarnings(as.numeric(input$widthx2))
        hh <- suppressWarnings(as.numeric(input$heightx2))
        if (is.na(ww) || ww < 150) ww <- 768
        if (is.na(hh) || hh < 150) hh <- 576
        wk_export_bundle(
          file = file,
          state = wk_state(),
          params = wk_collect_params(input),
          llm = wk_llm_settings(input),
          chat = isolate(chat_history()),
          data_label = wk_data_label(input),
          start_time = format(as.POSIXct(usertimenum, origin = "1970-01-01"), "%Y-%m-%d %H:%M:%S"),
          module_label = "TableMerge module",
          fig_width = ww / 96,
          fig_height = hh / 96
        )
      }
    )
  
  observeEvent(input$clear, {
    chat_history(list())
    code_result(NULL)
    output$chat_output <- renderUI({
      HTML("")
    })
    output$code_output <- renderUI({
      HTML("")
    })
  })
}

# Run the application 
shinyApp(ui = ui, server = server)
