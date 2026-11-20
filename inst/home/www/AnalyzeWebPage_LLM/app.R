library(shiny)
library(httr)
library(ollamar)
library(markdown)
library(ggplot2)
library(shinyjs)
library(shinyBS)
library(shinyWidgets)
library(DT)
library(rvest)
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
## Fetch the linked page and report a structured outcome, so that an
## unreachable link can be reported to the user instead of being sent to
## the model as if it were page content.
## Returns list(ok = TRUE/FALSE, reason = character, text = character).
wk_fetch_webpage <- function(url) {
  url <- trimws(url %||% "")
  if (!nzchar(url)) {
    return(list(ok = FALSE, reason = "No link was provided.", text = ""))
  }
  if (!grepl("^https?://", url, ignore.case = TRUE)) {
    return(list(ok = FALSE,
                reason = "The link does not look like a web address. It must start with http:// or https://.",
                text = ""))
  }

  response <- tryCatch(GET(url, timeout(30)), error = function(e) e)
  if (inherits(response, "error")) {
    return(list(ok = FALSE,
                reason = paste0("The link could not be reached: ", conditionMessage(response)),
                text = ""))
  }

  code <- status_code(response)
  if (code != 200) {
    return(list(ok = FALSE,
                reason = paste0("The server returned HTTP status ", code, "."),
                text = ""))
  }

  page <- tryCatch(read_html(content(response, "text", encoding = "UTF-8")),
                   error = function(e) e)
  if (inherits(page, "error")) {
    return(list(ok = FALSE,
                reason = paste0("The page was reached but could not be parsed: ",
                                conditionMessage(page)),
                text = ""))
  }

  text_content <- tryCatch(
    page %>% html_elements("p") %>% html_text() %>% paste(collapse = "\n"),
    error = function(e) ""
  )
  text_content <- trimws(text_content)
  if (nchar(text_content) < 20) {
    return(list(ok = FALSE,
                reason = paste0("The page was reached but no readable paragraph text was found. ",
                                "It is probably rendered by JavaScript, or it is behind a login wall."),
                text = ""))
  }

  list(ok = TRUE, reason = "", text = text_content)
}

wk_show_webpage_error <- function(url, reason) {
  showModal(modalDialog(
    title = div(
      style = "color:#B55245;font-weight:700;",
      icon("triangle-exclamation"),
      " Unable to access the link"
    ),
    div(
      style = "font-size:15px;line-height:1.8;",
      tags$p(tags$b("Link: "),
             tags$span(style = "word-break:break-all;",
                       if (nzchar(url)) url else "(empty)")),
      tags$p(tags$b("Reason: "), reason),
      tags$p(
        style = "color:#6B7280;",
        paste("Please check that the link is spelled correctly and opens in a normal browser,",
              "that the page is public rather than behind a login,",
              "and that this computer can reach it. Then click Send again.")
      )
    ),
    easyClose = TRUE,
    footer = modalButton("Close")
  ))
}

# Define UI
ui <- fluidPage(
  style = "min-width:1400px;",
  shinyjs::useShinyjs(),
  # Page title
  titlePanel(div(
    style = "color: #2c3e50; font-weight: bold; text-align: center; margin-bottom: 20px;",
    "Webpage Content Analysis with LLMs"
  ),windowTitle="Webpage Content Analysis"),
  # Custom CSS for refined layout and styling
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
    tags$style(HTML("
      body {
        font-family: 'Segoe UI', Tahoma, Geneva, Verdana, sans-serif;
        background-color: #f7f9fc;
        margin: 0;
        padding: 0;
      }
      .section-container {
        border: 1px solid #dfe6e9;
        border-radius: 8px;
        background-color: #ffffff;
        padding: 20px;
        margin-bottom: 20px;
        box-shadow: 0 2px 4px rgba(0, 0, 0, 0.1);
      }
      .input-container {
      position: relative;
      width: 100%;
      background-color: #f9f9f9;
      border: 1px solid #dfe6e9;
      border-radius: 8px;
      padding: 20px;
      margin-bottom: 20px;
      box-shadow: 0 2px 4px rgba(0, 0, 0, 0.1);
    }
      /* The model dropdown sits near the bottom of the page: always open it
         upwards so that every option stays visible and clickable. */
      .input-container .selectize-dropdown {
        top: auto !important;
        bottom: 100% !important;
        margin: 0 0 4px 0;
      }
      .section-header {
        font-size: 20px;
        font-weight: bold;
        color: #34495e;
        margin-bottom: 15px;
        padding: 10px;
        border-bottom: 2px solid #dfe6e9;
      }
      .btn-primary {
        background-color: #3498db;
        color: white;
        border: none;
        padding: 10px 20px;
        border-radius: 5px;
        cursor: pointer;
        font-size: 16px;
        width: 120px;
      }
      .btn-primary:hover {
        background-color: #2980b9;
      }
      .btn-danger {
        background-color: #e74c3c;
        color: white;
        border: none;
        padding: 10px 20px;
        border-radius: 5px;
        cursor: pointer;
        font-size: 16px;
        width: 120px;
      }
      .btn-danger:hover {
        background-color: #c0392b;
      }
      .form-control {
        width: 100%;
        padding: 10px;
        border: 1px solid #ced4da;
        border-radius: 5px;
        margin-bottom: 15px;
      }
      .chat-container, .result-container {
        max-height: 480px;
        overflow-y: auto;
        padding: 15px;
        border: 1px solid #dfe6e9;
        border-radius: 8px;
        background-color: #f9f9f9;
        margin-bottom: 20px;
      }
      .chat-message {
        margin-bottom: 15px;
      }
      .chat-message.user {
        text-align: left;
      }
      .chat-message.assistant {
        text-align: left;
      }
      .chat-message .message {
        display: inline-block;
        padding: 10px 15px;
        border-radius: 8px;
        font-size: 14px;
        line-height: 1.5;
      }
      .chat-message.user .message {
        background-color: #d1ecf1;
        color: #0c5460;
      }
      .chat-message.assistant .message {
        background-color: #d4edda;
        color: #155724;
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
    "))
  ),
  tags$script(HTML("
    $(document).on('shiny:connected', function() {
      $('#example_link').on('click', function(e) {
        e.preventDefault();
        Shiny.setInputValue('example_clicked', true, {priority: 'event'});
      });
    });
  ")),
  conditionalPanel(condition="$('html').hasClass('shiny-busy')",
                   tags$div(h2(strong("Thinking......")),img(src="rmd_loader.gif"),id="loadmessage")),
  # Layout
  fluidRow(
    column(4,
           div(
             class = "section-container",
             div(class = "section-header", "1. Upload Data"),
             radioButtons(
               "loaddatatype",
               label = NULL,
               choices = list("I. Paste Webpage Link" = 1, "II. Example Webpage Link" = 2),
               selected = 1,
               inline = TRUE
             ),
             conditionalPanel(
               condition = "input.loaddatatype == 1",
               textInput("weblink", "Paste the webpage link here:", value = "", width = "100%")
             ),
             conditionalPanel(
               condition = "input.loaddatatype == 2",
               textInput("examweblink", "Example Webpage Link:", value = "https://www.nautilus.bio/blog/what-is-proteomics/", width = "100%")
             )
           )
    ),
    column(8,
           div(
             class = "section-container",
             div(class = "section-header", "2. Conversation"),
             div(class = "chat-container", htmlOutput("chat_output"))
           )
    )
  ),
  fluidRow(
    column(12,
           div(
             class = "input-container",
             div(class = "section-header", "3. Interaction"),
             textAreaInput("user_input", NULL, value = "", width = "100%", height = "140px",
                           placeholder = "Type your message here..."),
             tags$hr(style = "border-color: grey90; margin-top: 8px; margin-bottom: 8px;"),
             div(
               style = "display: flex; align-items: flex-start; gap: 12px;",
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
             )
           )
    )
  )
)

# Define server logic
server <- function(input, output, session) {
  options(shiny.maxRequestSize=100*1024^2)
  usertimenum<-as.numeric(Sys.time())
  examplepeakdatas<-reactive({
    library(writexl)
    dataread<-read.csv("Exampledata1.csv",stringsAsFactors = F,check.names = F)
    colnames(dataread)<-c("IDs","Counts","P.values")
    dataread
  })
  output$loaddatadownload1<-downloadHandler(
    filename = function(){paste("Example_ExpressionData_",usertimenum,".csv",sep="")},
    content = function(file){
      write.csv(examplepeakdatas(),file,row.names = T)
    }
  )
  peaksdataout<-reactive({
    files1 <- input$file1
    if (is.null(files1)){
      dataread<-data.frame(Description="No data. Please upload the expression data, or load the example data to check first.")
    }else{
      #if(sum(input$firstcol)==1){
      #rownametf<-1
      #}else{
      #  rownametf<-NULL
      #}
      if(length(grep("\\.csv$",files1$datapath))>0){
        sepchar<-","
      }else{
        sepchar<-"\t"
      }
      dataread<-read.csv(files1$datapath,header=T,check.names = F,sep=sepchar,
                         stringsAsFactors = F)#row.names = rownametf,
    }
    dataread
  })

  observeEvent(input$mcsbtn_datainputview, {
    showModal(modalDialog(
      title = "Uploaded data",
      output$peaksdata<-renderDataTable({
        if(input$loaddatatype==1){
          peaksdatax<<-peaksdataout()
          datatable(peaksdatax, options = list(pageLength = 10,scrollX = TRUE))
        }else{
          datatable(examplepeakdatas(), options = list(pageLength = 10,scrollX = TRUE))
        }
      }),
      size ="l",
      easyClose = TRUE,
      footer = modalButton("Cancel")
    ))
  })
  ######
  chat_history <- reactiveVal(list())
  typetimes<-1
  ######
  observeEvent(input$example_clicked, {
    updateTextInput(session, "user_input", value = "Summarise the content of the web page in the link in five bullet points. Refer to inner codes.")
  })

  ## ignoreInit: do not fetch / call the model before the user clicks Send.
  observeEvent(input$send, {
    if (typetimes == 1) {
      url <- if (identical(as.character(input$loaddatatype), "1")) {
        input$weblink
      } else {
        input$examweblink
      }
      url <- trimws(url %||% "")

      fetched <- wk_fetch_webpage(url)
      if (!isTRUE(fetched$ok)) {
        wk_show_webpage_error(url, fetched$reason)
        return()
      }

      user_message <- paste0(
        input$user_input,
        "\n\nWebpage fetched successfully! The extracted contents are shown as below:\n\n",
        fetched$text
      )
      user_message <<- user_message
      typetimes <<- typetimes + 1
    } else {
      user_message <- input$user_input
    }
    #user_message <- input$user_input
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
  }, ignoreInit = TRUE)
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

  observeEvent(input$clear, {
    chat_history(list())
    output$chat_output <- renderUI({
      HTML("")
    })
  })
}

# Run the application
shinyApp(ui = ui, server = server)
