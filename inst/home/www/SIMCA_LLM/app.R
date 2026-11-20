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
library(esquisse)
library(ggsci)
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
###########
######ui.R
###########
ui <- dashboardPage(
  title = "Soft independent modelling by class analogy (SIMCA) with LLM Assistance",
  dashboardHeader(title = "Soft independent modelling by class analogy (SIMCA) with LLM Assistance", titleWidth = 760),
  dashboardSidebar(
    sidebarMenu(
      menuItem("I. Data Input", tabName = "uploaddata", icon = icon("file")),
      menuItem("II. Manual Analysis", tabName = "adjustparams", icon = icon("dashboard")),
      menuItem("III. LLM-Assisted Analysis", tabName = "references", icon = icon("info-circle"))
    )
  ),
  dashboardBody(
    tagList(
      tags$head(
        tags$link(rel="stylesheet", type="text/css", href="busystyle.css"),
        tags$link(rel="stylesheet", type="text/css", href="mainstyle.css"),
        tags$script(type="text/javascript", src = "busy.js")
      ),
      tags$head(tags$style(HTML("
      body {
            min-width: 1400px;
            overflow-x: auto;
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
    .user .message {
      background-color: #e0f7fa;
      margin-left: auto;
    }
    .assistant .message {
      background-color: #f1f8e9;
    }
    .input-container {
          display: flex;
          align-items: center;
          justify-content: space-between;
          margin-top: 10px;
    }
        .chat-box {
    max-height: 440px;
    height:440px;
    overflow-y: auto;
    border: 1px solid #ccc;
    padding: 0px;
    margin-bottom: 0px;
        }
#user_input {
            border-color: #6495ED; /* Change this to your desired border color */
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
    ),
    div(class = "busy",
        h2(strong("WuKong is calculating, please wait...")),
        img(src="rmd_loader.gif")
    ),
    tabItems(
      tabItem(
        tabName = "uploaddata",
        fluidRow(
          column(
            4,
            box(
              title = "Step 1. Upload Data/Example Data",
              status = "primary",
              width =  12,
              solidHeader = TRUE,
              collapsible = FALSE,
              radioButtons(
                "loaddatatype",
                label = NULL,
                choices = list("A. Upload" = 1,"B. Load example data"=2),
                selected = 1,
                inline = TRUE
              ),
              tags$hr(style="border-color: grey80;"),
              conditionalPanel(
                condition = "input.loaddatatype==1",
                radioButtons(
                  "fileType_Input",
                  label = h5("Select File Format:"),
                  choices = list(".xlsx" = 1,".xls"=2, ".csv/txt" = 3),
                  selected = 1,
                  inline = TRUE
                ),
                fileInput('file1', h5('Please import your data file:'),
                          accept=c('text/csv','text/plain','.xlsx','.xls')),
                checkboxInput('header', 'Is the first row names?', TRUE),
                checkboxInput('firstcol', 'Is the first column names?', TRUE),
                conditionalPanel(condition = "input.fileType_Input==1",
                                 numericInput("xlsxindex",h5("Which Sheet to read?"),value = 1)),
                conditionalPanel(condition = "input.fileType_Input==2",
                                 numericInput("xlsxindex",h5("Which Sheet to read?"),value = 1)),
                conditionalPanel(condition = "input.fileType_Input==3",
                                 radioButtons('sep', 'Data Separator (Comma/Semicolon/Tab/Space):',
                                              c(Comma=',',
                                                Semicolon=';',
                                                Tab='\t',
                                                BlankSpace=' '),
                                              ','))
              ),
              conditionalPanel(
                condition = "input.loaddatatype==2",
                downloadButton("loaddatadownload1","Download example expression data",
                               style="color: #fff; background-color: #6495ED; border-color: #6495ED")
              )
            )
          ),
          column(
            8,
            box(
              title = "Step 2. Display Uploaded Data/Example Data",
              status = "primary",
              width =  12,
              solidHeader = TRUE,
              collapsible = FALSE,
              div(style = "overflow-x: auto;overflow-y: auto;",dataTableOutput("rawdata"))
            )
          )
        )
      ),
      tabItem(
        tabName = "adjustparams",
        fluidRow(
          column(
            4,
            box(
              title = "Step 3. Adjust Parameters",
              status = "primary",
              width =  12,
              solidHeader = TRUE,
              collapsible = FALSE,
              conditionalPanel(
                condition = "input.loaddatatype==1",
                textInput("grnums",h5("3.1. Group and replicate number:"),value = ""),
                bsTooltip("grnums",'Type in the group number and replicate number here. Please note, the group number and replicate number are linked with ";", and the replicate number of each group is linked with "-". For example, if you have two groups, each group has three replicates, then you should type in "2;3-3" here. Similarly, if you have 3 groups with 5 replicates in every groups, you should type in "3;5-5-5".',
                          placement = "right",options = list(container = "body")),
                textInput("grnames",h5("3.2. Group names:"),value = ""),
                bsTooltip("grnames",'Type in the group names of your samples. Please note, the group names are linked with ";". For example, there are two groups, you can type in "Control;Experiment".',
                          placement = "right",options = list(container = "body")),
                colorPicker(
                  inputId = "pointcolx1",
                  label = h5("3.3. Select colors for each group:"),
                  choices = list(
                    "npg"=pal_npg("nrc")(10),
                    "white"="white",
                    "grey"="grey",
                    "aaas"=pal_aaas("default")(10),
                    "nejm"=pal_nejm("default")(8),
                    "pal"=scales::brewer_pal(palette = "Paired")(8)
                  ),
                  selected=NULL,
                  plainColor = T,
                  multiple = TRUE
                ),
                #colorPicker(
                #  inputId = "colorx1",
                #  label = h5("3.3. Select two colors (low and high) for edges:"),
                #  choices = list(
                #    "npg"=pal_npg("nrc")(10),
                #    "white"="white",
                #    "aaas"=pal_aaas("default")(10),
                #    "nejm"=pal_nejm("default")(8),
                #    "pal"=scales::brewer_pal(palette = "Paired")(8)
                #  ),
                #  selected=NULL,
                #  plainColor = T,
                #  multiple = TRUE
                #),
                #bsTooltip("colorx1", "Please select two colors, one for low values and the other one for high values!","right",options = list(container = "body")),
                #selectInput("cormethodx1",h5("3.4. Correlation method:"),choices = c("pearson","spearman","kendall"))
              ),
              conditionalPanel(
                condition = "input.loaddatatype==2",
                textInput("examgrnums",h5("3.1. Group and replicate number:"),value = "2;4-4"),
                textInput("examgrnames",h5("3.2. Group names:"),value = "A;B"),
                colorPicker(
                  inputId = "pointcolx2",
                  label = h5("3.3. Select colors for each group:"),
                  choices = list(
                    "npg"=pal_npg("nrc")(10),
                    "white"="white",
                    "grey"="grey",
                    "aaas"=pal_aaas("default")(10),
                    "nejm"=pal_nejm("default")(8),
                    "pal"=scales::brewer_pal(palette = "Paired")(8)
                  ),
                  selected=c("#3C5488FF","#DC0000FF"),
                  plainColor = T,
                  multiple = TRUE
                ),
                #colorPicker(
                #  inputId = "colorx2",
                #  label = h5("3.4. Select two colors (low and high) for edges:"),
                #  choices = list(
                #    "npg"=pal_npg("nrc")(10),
                #    "white"="white",
                #    "aaas"=pal_aaas("default")(10),
                #    "nejm"=pal_nejm("default")(8),
                #    "pal"=scales::brewer_pal(palette = "Paired")(8)
                #  ),
                #  selected=c("#3C5488FF","#DC0000FF"),
                #  plainColor = T,
                #  multiple = TRUE
                #),
                #bsTooltip("colorx2", "Please select two colors, one for low values and the other one for high values!","right",options = list(container = "body")),
                #selectInput("cormethodx2",h5("3.5. Correlation method:"),choices = c("pearson","spearman","kendall"))
              ),
              #numericInput("labelsizex",h5("3.4. Point size:"),5),
              numericInput("heightx",h5("3.4. Figure Height:"),550),
              numericInput("widthx",h5("3.5. Figure Width:"),600),
              hr(),
              actionButton("mcsbtn_Barplot","Start",icon("paper-plane"),
                           style="color: #fff; background-color: #337ab7; border-color: #2e6da4")
            )
          ),
          column(
            8,
            box(
              title = "Step 4. Display and Download Results",
              status = "primary",
              width =  12,
              solidHeader = TRUE,
              collapsible = FALSE,
              radioButtons(
                "resultsout",
                label = NULL,
                choices = list("4.1. Visualization" = 1,"4.2. Tables"=2),
                selected = 1,
                inline = TRUE
              ),
              tags$hr(style="border-color: grey90;"),
              conditionalPanel(
                condition = "input.resultsout==1",
                downloadButton("DivergingBardefaultplotdl","Save Image"),
                div(style = "overflow-x: auto;overflow-y: auto;", plotOutput("ClusterCorNetplot",height = "550px"))#
              ),
              conditionalPanel(
                condition = "input.resultsout==2",
                downloadButton("CVtableoutdl","Download"),
                div(style = "overflow-x: auto;overflow-y: auto;", dataTableOutput("CVtableout"))#
              )
            )
          )
        )
      ),
      tabItem(
        tabName = "references",
        column(
          7,
          style = "padding-right: 0px; padding-left: 0px;",
          box(
            title = "Step 5. LLMs Chat",
            status = "primary",
            width =  12,
            solidHeader = TRUE,
            collapsible = FALSE,
            div(class = "chat-box",htmlOutput("chat_output")),
            div(
              class = "input-container",
              div(style = "position: relative; width: 100%;",
                  textAreaInput("user_input", NULL, value = "", width = "100%", height = "100px",
                                placeholder = "Enter your message here...")
              )
            ),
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
        ),
        column(
          5,
          style = "padding-left: 0px; padding-right: 0px;",
          box(
            title = "Step 6. Adjusted results by LLMs",
            status = "primary",
            width =  12,
            solidHeader = TRUE,
            collapsible = FALSE,
            fluidRow(
              column(4, downloadButton("wkmod_download_all", "Download all results")),
              column(
                4,
                div(style = "display: flex; align-items: center; gap: 6px;",
                    span(h5("Height:")), numericInput("heightx2", NULL, 700))
              ),
              column(
                4,
                div(style = "display: flex; align-items: center; gap: 6px;",
                    span(h5("Width:")), numericInput("widthx2", NULL, 700))
              )
            ),
            div(style = "overflow-x: auto; overflow-y: auto;", uiOutput("code_output")),
            div(style = "margin-top: 6px;", uiOutput("wkmod_plot_ui")),
            div(style = "margin-top: 6px;", uiOutput("wkmod_table_ui"))
          )
        )
      )
    )
  )
)

###########
######server.R
###########
server <- function(input, output, session) {
  options(shiny.maxRequestSize=100*1024^2)
  usertimenum<-as.numeric(Sys.time())
  ##########################################
  examplepeakdatas<-reactive({
    library(writexl)
    dataread<-read.csv("Exampledata1.csv",stringsAsFactors = F,check.names = F,row.names = 1)
    #dataread<-log2(dataread[1:5,])
    dataread
  })
  output$loaddatadownload1<-downloadHandler(
    filename = function(){paste("Example_ExpressionData_",usertimenum,".csv",sep="")},
    content = function(file){
      write.csv(examplepeakdatas(),file,row.names = T)
    }
  )
  peaksdataout<-reactive({
    if(input$loaddatatype==1){
      files <- input$file1
      if (is.null(files)){
        dataread<-data.frame(Description="No data loaded. Please upload your dataset or use the example data.")
      }else{
        if (input$fileType_Input == "1"){
          dataread<-read.xlsx(files$datapath,rowNames=input$firstcol,
                              colNames = input$header,sheet = input$xlsxindex)
        }
        else if(input$fileType_Input == "2"){
          if(sum(input$firstcol)==1){
            rownametf<-1
          }else{
            rownametf<-NULL
          }
          dataread<-read.xls(files$datapath,sheet = input$xlsxindex,header=input$header,
                             row.names = rownametf, sep=input$sep,stringsAsFactors = F)
        }
        else{
          if(sum(input$firstcol)==1){
            rownametf<-1
          }else{
            rownametf<-NULL
          }
          dataread<-read.csv(files$datapath,header=input$header,
                             row.names = rownametf, sep=input$sep,stringsAsFactors = F)
        }
        #colnames(dataread)<-c("IDs","Counts","P.values")
      }
    }else{
      dataread<-examplepeakdatas()
    }
    dataread
  })
  output$rawdata<-renderDataTable({
    datatable(peaksdataout(), options = list(pageLength = 10))
  })
  ##
  observeEvent(
    input$mcsbtn_Barplot,{
      heightx<-reactive({
        isolate(input$heightx)
      })
      widthx<-reactive({
        isolate(input$widthx)
      })
      CVtableoutx<-reactive({
        if(input$loaddatatype==1){
          grnames1<-strsplit(input$grnames,";")[[1]]
          grnum1<-as.numeric(strsplit(input$grnums,";")[[1]][1])
          grnum2<-as.numeric(strsplit(strsplit(input$grnums,";")[[1]][2],"-")[[1]])
          grnames<-rep(grnames1,times=grnum2)
        }else{
          grnames1<-strsplit(input$examgrnames,";")[[1]]
          grnum1<-as.numeric(strsplit(input$examgrnums,";")[[1]][1])
          grnum2<-as.numeric(strsplit(strsplit(input$examgrnums,";")[[1]][2],"-")[[1]])
          grnames<-rep(grnames1,times=grnum2)
        }
        SIMCAtextvalue1<<-grnames1
        SIMCAclassname<<-grnames
        SIMCA_leibie_num<<-grnum1
        SIMCA_fenzu_num<<-grnum2
        SIMCA_fenzu_numcum<<-c(0,cumsum(SIMCA_fenzu_num))
        SIMCAdata<<-peaksdataout()
        if(ncol(SIMCAdata)==1){
          datareadx<-data.frame(Description="No Results here. Please upload your dataset or use the example data.")
        }else{
          library(mdatools)
          datareadt<-as.data.frame(t(SIMCAdata))
          simcalist<-list()
          for(i in 1:SIMCA_leibie_num){
            simcadatax<-datareadt[(SIMCA_fenzu_numcum[i]+1):SIMCA_fenzu_numcum[i+1],]
            simcamodelx<-simca(simcadatax,classname = SIMCAtextvalue1[i],center = T,scale = T)
            simcalist[[i]]<-selectCompNum(simcamodelx, 2)
          }
          simcamodellist <- simcam(simcalist)
          simcamodellist1<-mdatools:::plotCooman.simcamres(simcamodellist$res$cal)
          datareadx<-data.frame("Distance to first class"=simcamodellist1$x_values,
                                 "Distance to second class"=simcamodellist1$y_values[,1])
        }
        datareadx
      })
      output$CVtableout<-renderDataTable({
        datatable(CVtableoutx(), options = list(pageLength = 10))
      })
      output$CVtableoutdl<-downloadHandler(
        filename = function(){paste("Default_SIMCA.table",usertimenum,".csv",sep="")},
        content = function(file){
          write.csv(CVtableoutx(),file,row.names = T)
        }
      )
      output$ClusterCorNetplot<-renderPlot({
        if(input$loaddatatype==1){
          grnames1<-strsplit(input$grnames,";")[[1]]
          grnum1<-as.numeric(strsplit(input$grnums,";")[[1]][1])
          grnum2<-as.numeric(strsplit(strsplit(input$grnums,";")[[1]][2],"-")[[1]])
          grnames<-rep(grnames1,times=grnum2)
        }else{
          grnames1<-strsplit(input$examgrnames,";")[[1]]
          grnum1<-as.numeric(strsplit(input$examgrnums,";")[[1]][1])
          grnum2<-as.numeric(strsplit(strsplit(input$examgrnums,";")[[1]][2],"-")[[1]])
          grnames<-rep(grnames1,times=grnum2)
        }
        SIMCAtextvalue1<<-grnames1
        SIMCAclassname<<-grnames
        SIMCA_leibie_num<<-grnum1
        SIMCA_fenzu_num<<-grnum2
        SIMCA_fenzu_numcum<<-c(0,cumsum(SIMCA_fenzu_num))
        SIMCAdata<<-peaksdataout()
        if(ncol(SIMCAdata)==1){
          ggplot() +
            annotate("text", x = 4, y = 25, size=6,col="red", label = 'No uploaded data and No plot here.\n Please upload data or click the example data.') +
            theme_void()
        }else{
          if(input$loaddatatype==1){
            #colorx<<-isolate(input$colorx1)
            pointcolx<<-isolate(input$pointcolx1)
            #cormethodx<<-isolate(input$cormethodx1)
          }else{
            #colorx<<-isolate(input$colorx2)
            pointcolx<<-isolate(input$pointcolx2)
            #cormethodx<<-isolate(input$cormethodx2)
          }
          library(mdatools)
          library(ggpubr)
          library(ellipse)
          datareadt<-as.data.frame(t(SIMCAdata))
          simcalist<-list()
          for(i in 1:SIMCA_leibie_num){
            simcadatax<-datareadt[(SIMCA_fenzu_numcum[i]+1):SIMCA_fenzu_numcum[i+1],]
            simcamodelx<-simca(simcadatax,classname = SIMCAtextvalue1[i],center = T,scale = T)
            simcalist[[i]]<-selectCompNum(simcamodelx, 2)
          }
          simcamodellist <- simcam(simcalist)
          simcamodellist1<-mdatools:::plotCooman.simcamres(simcamodellist$res$cal)
          SIMCAdata1<-data.frame(p1=simcamodellist1$x_values,
                                 p2=simcamodellist1$y_values[,1],
                                 Groups=SIMCAclassname)
          centroids <- aggregate(cbind(p1,p2)~Groups,SIMCAdata1,mean)
          conf.rgn  <- do.call(rbind,lapply(unique(SIMCAdata1$Groups),function(t)
            data.frame(Groups=as.character(t),ellipse::ellipse(cov(SIMCAdata1[SIMCAdata1$Groups==t,1:2]),
                                                      centre=as.matrix(centroids[centroids$Groups==t,2:3]),
                                                      level=0.95),stringsAsFactors=FALSE)))
          SIMCAdata1$labelnames<-rownames(SIMCAdata1)
          ggplot(data=SIMCAdata1,(aes(x=p1,y=p2,colour = Groups)))+
            geom_vline(xintercept = 0,col="grey",lty=2,lwd=0.5)+
            geom_hline(yintercept = 0,col="grey",lty=2,lwd=0.5)+
            geom_point(size=2)+
            geom_path(data=conf.rgn,size=1)+
            scale_color_manual(values=pointcolx)+
            geom_text(aes(label=labelnames),size=5,hjust=0,vjust=0)+
            labs(x="Distance to first class",y="Distance to second class")+
            theme_bw()+
            theme(panel.grid.minor = element_blank() ,panel.grid.major = element_blank())
        }
      },height=heightx,width = widthx)
      ClusterCorNetplotout<-reactive({
        if(input$loaddatatype==1){
          grnames1<-strsplit(input$grnames,";")[[1]]
          grnum1<-as.numeric(strsplit(input$grnums,";")[[1]][1])
          grnum2<-as.numeric(strsplit(strsplit(input$grnums,";")[[1]][2],"-")[[1]])
          grnames<-rep(grnames1,times=grnum2)
        }else{
          grnames1<-strsplit(input$examgrnames,";")[[1]]
          grnum1<-as.numeric(strsplit(input$examgrnums,";")[[1]][1])
          grnum2<-as.numeric(strsplit(strsplit(input$examgrnums,";")[[1]][2],"-")[[1]])
          grnames<-rep(grnames1,times=grnum2)
        }
        SIMCAtextvalue1<<-grnames1
        SIMCAclassname<<-grnames
        SIMCA_leibie_num<<-grnum1
        SIMCA_fenzu_num<<-grnum2
        SIMCA_fenzu_numcum<<-c(0,cumsum(SIMCA_fenzu_num))
        SIMCAdata<<-peaksdataout()
        if(ncol(SIMCAdata)==1){
          ggplot() +
            annotate("text", x = 4, y = 25, size=6,col="red", label = 'No uploaded data and No plot here.\n Please upload data or click the example data.') +
            theme_void()
        }else{
          if(input$loaddatatype==1){
            #colorx<<-isolate(input$colorx1)
            pointcolx<<-isolate(input$pointcolx1)
            #cormethodx<<-isolate(input$cormethodx1)
          }else{
            #colorx<<-isolate(input$colorx2)
            pointcolx<<-isolate(input$pointcolx2)
            #cormethodx<<-isolate(input$cormethodx2)
          }
          library(mdatools)
          library(ggpubr)
          library(ellipse)
          datareadt<-as.data.frame(t(SIMCAdata))
          simcalist<-list()
          for(i in 1:SIMCA_leibie_num){
            simcadatax<-datareadt[(SIMCA_fenzu_numcum[i]+1):SIMCA_fenzu_numcum[i+1],]
            simcamodelx<-simca(simcadatax,classname = SIMCAtextvalue1[i],center = T,scale = T)
            simcalist[[i]]<-selectCompNum(simcamodelx, 2)
          }
          simcamodellist <- simcam(simcalist)
          simcamodellist1<-mdatools:::plotCooman.simcamres(simcamodellist$res$cal)
          SIMCAdata1<-data.frame(p1=simcamodellist1$x_values,
                                 p2=simcamodellist1$y_values[,1],
                                 Groups=SIMCAclassname)
          centroids <- aggregate(cbind(p1,p2)~Groups,SIMCAdata1,mean)
          conf.rgn  <- do.call(rbind,lapply(unique(SIMCAdata1$Groups),function(t)
            data.frame(Groups=as.character(t),ellipse::ellipse(cov(SIMCAdata1[SIMCAdata1$Groups==t,1:2]),
                                                               centre=as.matrix(centroids[centroids$Groups==t,2:3]),
                                                               level=0.95),stringsAsFactors=FALSE)))
          SIMCAdata1$labelnames<-rownames(SIMCAdata1)
          ggplot(data=SIMCAdata1,(aes(x=p1,y=p2,colour = Groups)))+
            geom_vline(xintercept = 0,col="grey",lty=2,lwd=0.5)+
            geom_hline(yintercept = 0,col="grey",lty=2,lwd=0.5)+
            geom_point(size=2)+
            geom_path(data=conf.rgn,size=1)+
            scale_color_manual(values=pointcolx)+
            geom_text(aes(label=labelnames),size=5,hjust=0,vjust=0)+
            labs(x="Distance to first class",y="Distance to second class")+
            theme_bw()+
            theme(panel.grid.minor = element_blank() ,panel.grid.major = element_blank())
        }
      })
      output$DivergingBardefaultplotdl<-downloadHandler(
        filename = function(){paste("Default_SIMCA.plot",usertimenum,".pdf",sep="")},
        content = function(file){
          pdf(file, width = widthx()/96,height = heightx()/96)
          print(ClusterCorNetplotout())
          dev.off()
        }
      )
    }
  )
  ##
  chat_history <- reactiveVal(list())
  code_result <- reactiveVal(NULL)
  wk_state <- reactiveVal(list())
  typetimes<-1
  observeEvent(input$example_clicked, {
    updateTextInput(session, "user_input", value = "Build a SIMCA class model separating the two groups, report the sample-to-class distances, and draw the class-distance plot with per-group convex hulls. Refer to inner codes.")
  })
  heightx2<-reactive({
    input$heightx2
  })
  widthx2<-reactive({
    input$widthx2
  })
  observeEvent(input$send, {
    if(input$loaddatatype==1){
      grnames1<-strsplit(input$grnames,";")[[1]]
      grnum1<-as.numeric(strsplit(input$grnums,";")[[1]][1])
      grnum2<-as.numeric(strsplit(strsplit(input$grnums,";")[[1]][2],"-")[[1]])
      grnames<-rep(grnames1,times=grnum2)
    }else{
      grnames1<-strsplit(input$examgrnames,";")[[1]]
      grnum1<-as.numeric(strsplit(input$examgrnums,";")[[1]][1])
      grnum2<-as.numeric(strsplit(strsplit(input$examgrnums,";")[[1]][2],"-")[[1]])
      grnames<-rep(grnames1,times=grnum2)
    }
    SIMCAtextvalue1<<-grnames1
    SIMCAclassname<<-grnames
    SIMCA_leibie_num<<-grnum1
    SIMCA_fenzu_num<<-grnum2
    SIMCA_fenzu_numcum<<-c(0,cumsum(SIMCA_fenzu_num))
    SIMCAdata<<-peaksdataout()
    user_inputx<<-input$user_input
    user_inputx1<-grep("Refer to inner codes(\\.)?|=>",user_inputx,ignore.case = T)
    #req(input$user_input)
    if(length(user_inputx1)>0){
      typetext1<-'
library(mdatools)
library(ggpubr)
library(ellipse)
datareadt<-as.data.frame(t(SIMCAdata))
simcalist<-list()
for(i in 1:SIMCA_leibie_num){
    simcadatax<-datareadt[(SIMCA_fenzu_numcum[i]+1):SIMCA_fenzu_numcum[i+1],]
    simcamodelx<-simca(simcadatax,classname = SIMCAtextvalue1[i],center = T,scale = T)
    simcalist[[i]]<-selectCompNum(simcamodelx, 2)
}
simcamodellist <- simcam(simcalist)
simcamodellist1<-mdatools:::plotCooman.simcamres(simcamodellist$res$cal)
SIMCAdata1<-data.frame(p1=simcamodellist1$x_values,
                       p2=simcamodellist1$y_values[,1],
                       Groups=SIMCAclassname)
centroids <- aggregate(cbind(p1,p2)~Groups,SIMCAdata1,mean)
conf.rgn  <- do.call(rbind,lapply(unique(SIMCAdata1$Groups),function(t)
      data.frame(Groups=as.character(t),ellipse::ellipse(cov(SIMCAdata1[SIMCAdata1$Groups==t,1:2]),
      centre=as.matrix(centroids[centroids$Groups==t,2:3]),
      level=0.95),stringsAsFactors=FALSE)))
SIMCAdata1$labelnames<-rownames(SIMCAdata1)
ggplot(data=SIMCAdata1,(aes(x=p1,y=p2,colour = Groups)))+
  geom_vline(xintercept = 0,col="grey",lty=2,lwd=0.5)+
  geom_hline(yintercept = 0,col="grey",lty=2,lwd=0.5)+
  geom_point(size=4)+
  geom_path(data=conf.rgn,size=1)+
  scale_color_manual(values=c("blue","red"))+
  #geom_text(aes(label=labelnames),size=5,hjust=0,vjust=0)+
  labs(x="Distance to first class",y="Distance to second class")+
  theme_bw()+
  theme(panel.grid.minor = element_blank() ,panel.grid.major = element_blank())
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
    Bardata<<-peaksdataout()
    response_messagex <<- response_message
    if (grepl("```R|```r", response_messagex) | grepl("```", response_messagex)) {
      #r_code <- sub(".*```R|.*\n\n```", "", response_messagex[length(response_messagex)])
      #r_code <- sub("```\n\n.*|```.*", "", r_code)
      matches1 <- regexpr("```(R|r)(.*?)```", response_messagex)
      extracted <- regmatches(response_messagex, matches1)
      r_code <- gsub("```","",gsub("^```(R|r)", "", extracted))
      r_code <- trimws(r_code)
      wk_eval <- wk_eval_code(r_code, input$user_input, input, "SIMCA module")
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
          module_label = "SIMCA module",
          fig_width = ww / 96,
          fig_height = hh / 96
        )
      }
    )
}
shinyApp(ui = ui, server = server)
