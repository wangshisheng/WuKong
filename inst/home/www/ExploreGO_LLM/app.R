# Load required libraries
library(shiny)
library(shinydashboard)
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
# Define UI
ui <- dashboardPage(
  skin = "blue",
  dashboardHeader(
    title = "Exploring gene/protein functions based on GO database with the assistance of LLMs",
    titleWidth = 860
  ),
  dashboardSidebar(
    width = 300,
    useShinyjs(),
    sidebarMenu(
      radioButtons(
        "loaddatatype", "1. Upload Data:",
        choices = list("1.1. Paste gene/protein names/UniProt IDs" = 1, "1.2. Example gene/protein names/UniProt IDs" = 2),
        selected = 1
      ),
      conditionalPanel(
        condition = "input.loaddatatype==1",
        textAreaInput("IDzhantie", h5("Pasted gene/protein names/UniProt IDs:"), value = "", height = "250px")
      ),
      conditionalPanel(
        condition = "input.loaddatatype==2",
        textAreaInput("examIDzhantie", h5("Pasted gene/protein names/UniProt IDs:"), value = "TP53\nCTNNB1\nBCL6", height = "250px")
      )
      # Removed Prompt example link and <br>s from sidebar
    )
  ),
  dashboardBody(
    tags$head(
      tags$link(rel="stylesheet", type="text/css", href="busystyle.css"),
      tags$link(rel="stylesheet", type="text/css", href="mainstyle.css"),
      tags$script(type="text/javascript", src = "busy.js"),
      tags$style(HTML("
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
        .chat-container {
          border: 1px solid #ddd;
          border-radius: 5px;
          padding: 15px;
          background-color: #f9f9f9;
          max-height: 60vh;
          height:60vh;
          overflow-y: auto;
          margin-bottom: 20px;
        }
        .user, .assistant {
          margin-bottom: 15px;
        }
        .user {
      text-align: right;
    }
    .assistant {
      text-align: left;
    }
        .user .message {
          background-color: #e0f7fa;
        }
        .assistant .message {
          background-color: #f1f8e9;
        }
        .message {
          max-width: 100%;
          padding: 10px;
          border-radius: 10px;
          font-size: 16px;
          line-height: 1.5;
        }
        .input-container {
          position: relative;
          width: 100%;
          background-color: #f9f9f9;
          border-top: 1px solid #ddd;
          padding: 10px 0;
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
        .prompt-send-row {
          display: flex;
          justify-content: flex-end;
          align-items: center;
          gap: 10px;
          margin-top: 10px;
        }
        .prompt-link {
          font-size: 15px;
          color: #007bff;
          cursor: pointer;
          text-decoration: none;
        }
      "))
    ),
    conditionalPanel(
      condition = "$('html').hasClass('shiny-busy')",
      tags$div(h2(strong("Thinking......")), img(src="rmd_loader.gif"), id="loadmessage")
    ),
    fluidRow(
      box(
        width = 12,
        title = "2. Conversation",
        status = "primary",
        solidHeader = TRUE,
        div(class = "chat-container", htmlOutput("chat_output"))
      )
    ),
    fluidRow(
      column(
        12,
        box(
          width = 12,
          title = "3. Interaction",
          status = "primary",
          solidHeader = TRUE,
          div(class = "input-container",
              textAreaInput("user_input", NULL, value = "", width = "100%", height = "120px", placeholder = "Type your message here..."),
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
    ),
    tags$script(HTML("
      $(document).on('shiny:connected', function() {
        $('#example_link').on('click', function(e) {
          e.preventDefault();
          Shiny.setInputValue('example_clicked', true, {priority: 'event'});
        });
      });
    "))
  )
)


# Define server logic
server <- function(input, output, session) {
  options(shiny.maxRequestSize=100*1024^2)
  chat_history <- reactiveVal(list())
  typetimes<-1

  webpageout<-reactive({
    if(input$loaddatatype==1){
      url <- input$IDzhantie
    }else{
      url <- input$examIDzhantie
    }
    urlx<<-url
    zhantieidstr<-strsplit(url,"\n")[[1]]
    zhantieidstr<-zhantieidstr[zhantieidstr!=""]
    zhantieidstr
  })

  observeEvent(input$example_clicked, {
    updateTextInput(session, "user_input", value = "Summarise the functions of every gene in the list and tell me what I could do next. Refer to inner codes.")
  })

  observeEvent(input$send, {
    if(typetimes==1){
      load(file = "GOTERMdf.rdata")
      load(file = "UNIPROTids1_9606.rdata")
      zhantieidstrx<<-toupper(webpageout())
      if(length(zhantieidstrx)>0){
        zhantieidstrx1<-unique(UNIPROTidsdf1[UNIPROTidsdf1$UNIPROT%in%zhantieidstrx,c(1,2)])
        colnames(zhantieidstrx1)[2]<-"Names"
        zhantieidstrx2<-unique(UNIPROTidsdf1[UNIPROTidsdf1$SYMBOL%in%zhantieidstrx,c(1,3)])
        colnames(zhantieidstrx2)[2]<-"Names"
        zhantieidstrx3<-rbind(zhantieidstrx1,zhantieidstrx2)
        zhantieidstrx4<-base::merge(zhantieidstrx3,GOTERMdf,by.x="GOALL",by.y="GOID",sort=F)
        zhantieidstrx5<-apply(zhantieidstrx4,1,function(x){paste0(paste0(x,collapse = "\t"),"\n")})
        zhantieidstrx6<-paste0(zhantieidstrx5,collapse = "")
        firstsentence<-"Please learn from below contents:"
        user_messagefirst<-paste0(firstsentence,"\n",zhantieidstrx6)
        chat_history(c(chat_history(), list(list(role = "user", content = user_messagefirst))))
        messagesxx1 <<- chat_history()
        inputxx<<-input
        response_messagefirst <- tryCatch(
          wk_call_llm(input = input, messages = messagesxx1, temperature = 0.1,
                       num_predict = 4096, add_system = FALSE),
          error = function(e) paste0("LLM call failed: ", conditionMessage(e))
        )
        chat_history(c(chat_history(), list(list(role = "assistant", content = response_messagefirst))))
        user_message<<-paste0(input$user_input,"\n\n",paste0(zhantieidstrx,collapse = "\n"))
      }else{
        user_message<-input$user_input
      }
      typetimes<<-typetimes+1
    }else{
      user_message<-input$user_input
    }
    chat_history(c(chat_history(), list(list(role = "user", content = user_message))))
    messagesx <<- chat_history()
    response_message <- tryCatch(
      wk_call_llm(input = input, messages = messagesx, temperature = 0.1,
                     num_predict = 8048, add_system = FALSE),
      error = function(e) paste0("LLM call failed: ", conditionMessage(e))
    )
    chat_history(c(chat_history(), list(list(role = "assistant", content = response_message))))
    convert_to_html <- function(text){
      markdownToHTML(text = text, fragment.only = TRUE)
    }
    if(length(zhantieidstrx)>0){
      messagesx1 <- chat_history()[-c(1,2)]
    }else{
      messagesx1 <- chat_history()
    }
    messagesx1x<<-messagesx1
    new_chat <- lapply(messagesx1,function(x){
      if (x$role == "user"){
        paste0(
          '<div class="user"><div class="message"><strong>User:</strong> ',
          convert_to_html(x$content),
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

}

# Run the application
shinyApp(ui = ui, server = server)
