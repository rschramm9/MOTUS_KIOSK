###############################################################################
# Copyright 2022 Richard Schramm
# 
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# **************************************************************************************
# ****  IN ADDITION - BY DOWNLOADING AND USING THIS SOFTWARE YOU ARE AGREEING TO: ******
# 1) Properly maintain citation and credit for the use of Motus data access tools courtesy
# of Bird Studies Canada. 2015. Motus Wildlife Tracking System. Port Rowan, Ontario.
# Available: http://www.motus-wts.org. 
# Citation: Birds Canada (2022). motus: Fetch and use data from the Motus Wildlife Tracking
# System. https://motusWTS.github.io/motus. 
# 
# 2) Any use or publication of the data presented through this application or its functions
# must conform to the terms of the Motus Collaboration Policy at https://motus.org/policy/
# and ensure proper recognition of Motus, Birds Canada, Motus researchers and projects.
# ***************************************************************************************
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
# 
# You should have received a copy of the GNU General Public License
# along with this program.  If not, see <http://www.gnu.org/licenses/>.
###############################################################################

# This app's structure utilizes techniques for creating a multilanguage
# modularized app as described by Eduard Parsadanyan in his article at: 
# https://www.linkedin.com/pulse/multilanguage-shiny-app-advanced-cases-eduard-parsadanyan/
# and was learned via exploring his ClinRTools modularized demo found at:
# https://bitbucket.org/statsconsult/clinrtoolsdemo/src/master/


#####################
#      UI PART      #
#####################
library(DT)

library(anytime)

UI_ReceiverDetections <- function(id, i18n) {
  
  ns <- NS(id)
  
  #fluidPage(

    # Receiver Detections Tab
    tabPanel(
    
      useShinyjs(),
      
      
    tags$head(
      tags$style(HTML("hr {border-top: 1px solid #000000;}"))
    ),
    
    # this is the header above detected tag list 
    # it has to be styled here locally not in the .css theme 
    div(
      i18n$t("ui_RCVR_detections_list_title"),
      style = paste0(
        "display:inline-block;",
        "vertical-align:top;",
        "text-align:right;",
        "color:", config.NavbarTextColor, ";",
        "font-style:italic;",
        "font-size:18px;",
        "padding:2px 0 2px 6px;",
        "margin:0;",
        "line-height:1.2;",
        "background-color:white;"
      ) #end paste
    ),  #end div
    
    div(
      shinyjs::hidden(checkboxInput(ns("enablefilter"), label=i18n$t("ui_filter_velocity_checkbox_label"), value = FALSE, width = NULL)),
      style=paste0( "display:inline-block;
           position:absolute;
           right:2em;
           vertical-align:top;
           text-align:right!important;
           color:", config.NavbarTextColor, ";
           font-style: italic;
           font-size: 18px;"
      ), #end paste0
    ), #end div

 
 
div(
  class = "rcvr-detections-layout",
  
  
    sidebarLayout(
      sidebarPanel(width = 4,
      DT::dataTableOutput( ns('mytable') )
      ),
      mainPanel(width = 8,
                
                tabsetPanel(type = "tabs",
                            id = "detectedtaginfotabset",  # Add an ID for the sub-tabsetPanel
                           tabPanel(title=i18n$t("ui_RCVR_detections_details_tab_label"), 
                                     value="tagdetailstab",
                                     helpText(i18n$t("ui_RCVR_detections_details_tab_helptext")),
                                     DT::dataTableOutput( ns('tagdetail') )
                            ),
                            tabPanel(title=i18n$t("ui_RCVR_detections_flightpath_tab_label"), 
                                     value="flighthistorytab",
                                     helpText(i18n$t("ui_RCVR_detections_flightpath_tab_helptext")),
                                     DT::dataTableOutput( ns('flightpath') )
                                     
                            ),
                            
                            # Implement a map using leaflet
                           
                            # In v4.x, we needed both this tag style and the leafletOutput as shown rurther below.
                            # but this tag$style line causes the warning:
                            #  Warning: Navigation containers expect a collection of `bslib::nav_panel()`/`shiny::tabPanel()`s and/or `bslib::nav_menu()`/`shiny::navbarMenu()`s.
                            #  Consider using `header` or `footer` if you wish to place content above (or below) every panel's contents.
                            # tags$style(type = "text/css", paste0("#",ns('leaflet_map')), "{height: calc(100vh - 425px) !important;}"),
                            
                            #NOTE: vh = viewport height
                            
                            #tabPanel(i18n$t("ui_RCVR_detections_leaflet_tab_label"), 
                                tabPanel(title=i18n$t("ui_RCVR_detections_leaflet_tab_label"),  
                                    value="tagflightmaptab",
                                     helpText(i18n$t("ui_RCVR_detections_leaflet_tab_helptext")),
                                     actionButton( ns("fly"),    label = i18n$t("ui_RCVR_fly_button_caption")),
                                     actionButton( ns("stop"),   label = i18n$t("ui_RCVR_stop_button_caption")),
                                     actionButton( ns("pause"),  label = i18n$t("ui_RCVR_pause_button_caption")),
                                     actionButton( ns("resume"), label = i18n$t("ui_RCVR_resume_button_caption")),
                                     
                                     #vsn4.x #leafletOutput(ns("leaflet_map"), width = "100%", height="100%")
                                     # Height as percentage does not work, because the dashboardBody
                                     # has undefined height. But relative to the whole document is okay. 
                                     #leafletOutput(ns('leaflet_map'), width = "100%", height="65vh")
                                    leafletOutput(ns('leaflet_map'), width = "100%", height="675px")
                                     
                            ),
                            
                            # enable this for the species tab
                            if(config.EnableSpeciesInfoTab) {
                              tabPanel( i18n$t("ui_RCVR_detections_species_tab_label"), 
                                        htmlOutput(ns("species"))
                              ) } #end tabPanel species
                            
                ) #end tabsetPanel            
      ) #end mainPanel
    ) # end sidebarLayout
) # end div
  ) #end tabPanel  
}  # end function def for UI_ReceiverDetections

#####################
#    SERVER PART    #
#####################

SERVER_ReceiverDetections <- function(id, i18n_r, lang, rcvr) {
  
  moduleServer(id, function(input, output, session) {
    
    
    # !!! session$ns is needed to properly address reactive UI elements from the Server function
    ns <- session$ns
    

  
  #  message("********* were are calling it...***********")
  #  output$detected_tag_list_label <- renderText({
  #    "Warning: The Motus.org"
  #  })
    
    #show or hide the enablefilter checkbox on the UI
    if(config.EnableSuspectDetectionFilter==0){
      shinyjs::hide("enablefilter")
    } else {
      shinyjs::show("enablefilter")
    }
    
    #print("-----Initial selected species - module global scope -------------------")
    selected_species <- "unknown"
    species_key <- "unknown"
    
    # moved resourcepath for images/icons to global 
    
    birdIcon <- makeIcon(
      iconUrl = paste0(config.MovingMarkerIcon),
      iconWidth = config.MovingMarkerIconWidth, iconHeight = config.MovingMarkerIconHeight,
      iconAnchorX = 0, iconAnchorY = 0,
      shadowUrl = config.MovingMarkerIcon,
      shadowWidth = config.MovingMarkerIconWidth, shadowHeight = config.MovingMarkerIconHeight,
      shadowAnchorX = 0, shadowAnchorY = 0
    )
    
    # observer of the enablefilter control (checkbox)
    observeEvent(input$enablefilter, {
      updateDetectionsUI()
    })
    
    ################### methods to control MovingMarkers (bird in flight)
    observeEvent(input$fly, {
      proxy <- leafletProxy("leaflet_map")
      leaflet::invokeMethod(proxy,NULL,"startMoving","movingmarker")
    })
    
    observeEvent(input$pause, {
      proxy <- leafletProxy("leaflet_map")
      leaflet::invokeMethod(proxy,NULL,"pauseMoving","movingmarker")
    })
    
    observeEvent(input$resume, {
      proxy <- leafletProxy("leaflet_map")
      leaflet::invokeMethod(proxy,NULL,"resumeMoving","movingmarker")
    })
    
    observeEvent(input$stop, {
      proxy <- leafletProxy("leaflet_map")
      leaflet::invokeMethod(proxy,NULL,"stopMoving","movingmarker")
    })
    
    #####################################################################
    
    # Some code for UI observers, 

    #-------------------------------------------------------------------------------------------------------------
    #   
    #------------------------------------------------------------------------------------------------------------- 
    # function to take the global species key and the current language setting and try
    # to load a species info html file containing a photo and some interesting facts
    # about the currently selected bird 
    
    updateSpeciesInfo <- function() {    
      
      DebugPrint("Entered updateSpeciesInfo")
      #file like "/Users/rich/Projects/MOTUS_KIOSK/www/speciespages/species_unknown_en.html") 
      #message("in updateSpeciesInfo get language for species as x")  
      
      DebugPrint(paste0("updatespecies the species key is:", species_key))
      
      mylang = lang()
      DebugPrint(paste0("updatespecies lang is:", mylang))
      
      #tmp_filename = config.SpeciesPageEnglish
      # ignore any config.SpeciesPageEnglish as of v6.2.7

      # start with the v6.2.7 form of the unknown species page
      # and test if it exists, if not assume the old pre v6.2.7 form
      template = "speciespages/unknown/species_unknown_en.html"
      filetotest<<-paste0(config.SiteSpecificContentWWW,"/", template)
      if (!file.exists(filetotest)) {
        #message("Substitute pre-v6.2.7 species file template")
        DebugPrint("Substitute pre-v6.2.7 species file template")
        template = "speciespages/species_unknown_en.html"
      }
      
      DebugPrint(paste0("updatespecies template is now set to:", template))
      
      
      # substitute the correct language pnemonic if needed
      if(mylang=='en'){
        theunknownfile <- template
      } else if (mylang=='es'){ 
        theunknownfile <-str_replace(template,"_en.html","_es.html")
      } else if (mylang=='fr'){ 
        theunknownfile <-str_replace(template,"_en.html","_fr.html")
      } 
      DebugPrint(paste0("updatespecies the unknownfile is: ", theunknownfile))
      
      # substitute the word 'unknown' in the filename with the species key
      # thespeciesfile <- str_replace(theunknownfile,"unknown",species_key)
     
      thespeciesfile <- gsub("unknown", species_key, theunknownfile)
      DebugPrint(paste0("updatespecies the speciesfile is set: ", thespeciesfile))
      
      DebugPrint(paste0("updatespecies testing for the thespeciesfile"))
      
      # 'speciesfile' path is determined by addResourcePath defined in global.R
      # but we need to test for the existence of the actual file using 'project relative'
      # path 
      filetotest<<-paste0(config.SiteSpecificContentWWW,"/", thespeciesfile)
      DebugPrint(paste0("updatespecies the filetotest is: ", filetotest))
      
      # if the species specific file is missing, use the unknown file
      if (!file.exists(filetotest)) {
        message("species page is missing, substitute the default unknown file")
        thefile<-theunknownfile
      }  else {
        thefile<- thespeciesfile
      }
      
      DebugPrint(paste0("updatespecies the thefile to render is: ", thefile))
      DebugPrint(paste0("updatespecies rendering the file"))
 
      # its a www relative path set in addResourcePath of global.R
      output$species <- renderUI({
        tags$iframe(seamless="seamless", src=thefile, style='width:100%;height:100vh;')
      })
      
      DebugPrint(paste0("exiting updateSpecies"))
    } #end updateSpeciesInfo()
    #-------------------------------------------------------------------------------------------------------------
    #   
    #-------------------------------------------------------------------------------------------------------------  
    # A non-reactive function that will be available to each user session
    # populate global detections_df and detections_subset_df as needed and render to sidebar table
    myTagsToTable <- function(x) {
    
      selectedreceiver <- filter(gblReceivers_df, shortName == gbl_ReceiverShortName)      
      gblReceiverDeploymentID <<- selectedreceiver["receiverDeploymentID"]
      ####print(gblReceiverDeploymentID)
      # a dataframe of length 1, convert to a vector...
      
      ###print(class(gblReceiverDeploymentID))
      ###print(length(gblReceiverDeploymentID))
      
      z <- selectedreceiver$receiverDeploymentID
      
      # clear global dataframe before loop
      ####TODO######detections_df <<- data.frame()
      detections_df <<- empty_receiverDeploymentDetection_df()
      
      for (id in z) {
        #print(paste0("mytagstotable() --for id in z--"))
        #print(paste0("id:",id))
        InfoPrint(paste0("calling receiverDeploymentDetections with id: ", id))
        tmp_df <<- receiverDeploymentDetections(id, config.EnableReadCache, config.ActiveCacheAgeLimitMinutes, withSpinner=FALSE,spinnerText=usespinnertext)
        if(nrow(tmp_df)<=0) {  # failed to get results... try the inactive cache
          message("receiverDeploymentDetections request failed - try Inactive cache")
                DebugPrint("receiverDeploymentDetections request failed - try Inactive cache")
              #####TODO####  df <<- receiverDeploymentDetections(id, config.EnableReadCache, config.InactiveCacheAgeLimitMinutes, withSpinner=FALSE,spinnerText=usespinnertext)
              tmp_df <<- receiverDeploymentDetections(id, config.EnableReadCache, config.InactiveCacheAgeLimitMinutes, withSpinner=FALSE,spinnerText=usespinnertext)
        }
        
        # only append if rows exist
        if (nrow(tmp_df) > 0) {
          detections_df <<- rbind( detections_df, tmp_df )
        }
      }  #end for id in z
      
      remove_modal_spinner() #shown by receiverDeploymentDetections
      
      DebugPrint("back from receiverDeploymentDetection.. results follow ")
      
      # for the currently selected receiver, left panel tags detected at this receiver
      # apply any detection data exclusions from .csv file read by global.R
      # this is the tag at at specific Date and ReceiverID exclusion 
      # for the left panel.  Nore the exclusion list is used again further down to
      # exclude for detections in the flightpath for other receivers
      
      #####if( length(gblIgnoreByTagReceiverDate_df > 0 )){
        if (nrow(gblIgnoreByTagReceiverDate_df) > 0 &&
            nrow(detections_df) > 0) {
          
  
        for(i in 1:nrow(gblIgnoreByTagReceiverDate_df)) {
          row <- gblIgnoreByTagReceiverDate_df[i,]
          theDate=row[["date"]]
          theTagID=row[["tagDeploymentID"]]
          theRcvrID=row[["receiverDeploymentID"]]
          theNote=row[["briefNote"]]
          
          # print(paste0("exclude"," class(date):", class(theDate),
          #             " date:", theDate, "  tagDeploymentID:", theTagID,"  receiverDeploymentID:", theRcvrID,"  Note:", theNote))
          
          z <- selectedreceiver$receiverDeploymentID  #can be multiple
            for (id in z) {
               if (theRcvrID == id){ 
                detections_df <- filter(detections_df, !(tagDetectionDate == theDate & tagDeploymentID == theTagID))
                } #end if
            } #end for id in z
        } #end for i in 1:nrow
      } #end if length > 0

      if( !is.data.frame(detections_df)){
        WarningPrint("receiverDeploymentDetections failed to return a dataframe... create an empty dataframe and continue")
        detections_df <- data.frame( matrix( ncol = 8, nrow = 1 ) )
        colnames(detections_df) <- c('tagDetectionDate','tagID','tagDeploymentID','tagDeploymentName','species','tagDeploymentDate','lat','lon')
        return()
      }
      
      if (nrow(detections_df) < 1) {
        WarningPrint("receiverDeploymentDetections return a dataframe with no rows... create an empty dataframe and continue")
        detections_df <- data.frame( matrix( ncol = 8, nrow = 1 ) )
        colnames(detections_df) <- c('tagDetectionDate','tagID','tagDeploymentID','tagDeploymentName','species','tagDeploymentDate','lat','lon')
      }
      
      DebugPrint("sort the detections")
      #sort detections so most recent appears at top of list notice we are working with a global variable ( <<- )
      detections_df <<- detections_df[ order(detections_df$tagDetectionDate,decreasing = TRUE), ]
      DebugPrint("back sort.. results follow ")
      #str(detections_df)
      
      #subset the data frame to form a frame with only the columns we want to show
      # note also it's a global assignment 
      detections_subset_df<<-detections_df[c("tagDetectionDate", "tagDeploymentID","species" )]

      # sort this df also just to be certain
      detections_subset_df <<- detections_subset_df[ order(detections_subset_df$tagDetectionDate,decreasing = TRUE), ]
      
      DebugPrint("back from subset.. results follow ")
      #str(detections_subset_df)
      
      output$mytable <- DT::renderDataTable(detections_subset_df,
                                            selection = list(mode = 'single',
                                                             selected = c(1) ),
                                            extensions = c('ColReorder', 'FixedHeader', 'Scroller'),
                                            colnames = c("Date", "TagDepId", "Species") ,
                                            rownames=FALSE,
                                            options=list(dom = 'Bfrtip',
                                                         searching = F,
                                                         pageLength = 25,
                                                         searchHighlight = TRUE,
                                                         colReorder = TRUE,
                                                         fixedHeader = TRUE,
                                                         filter = 'bottom',
                                                         #buttons = c('copy', 'csv','excel', 'print'),
                                                         paging    = TRUE,
                                                         deferRender = TRUE,
                                                         scroller = TRUE,
                                                         scrollX = TRUE,
                                                         scrollY = 700
                                            ))
      
      DebugPrint("back from output table ")
    } # end function myTagsToTable
    
    #-------------------------------------------------------------------------------------------------------------
    #   
    #-------------------------------------------------------------------------------------------------------------  
    
    observeEvent( session$clientData, {
      #  message("**session started ***")
      DebugPrint("enter session started observerEvent")
      myTagsToTable()
      DebugPrint("session started observerEvent back from tags to table,,, exiting event")
    }) #end observeEvent for session start
    
    #-------------------------------------------------------------------------------------------------------------
    #   
    #-------------------------------------------------------------------------------------------------------------    
    ## requery motus button has been commented out as it was only for testing
    #  observeEvent(input$btnQuery, {
    #   message("**query button pressed ***")
    #   myTagsToTable()
    #  }) #end observeEvent for for requery button
    
    
    #-------------------------------------------------------------------------------------------------------------
    #   
    #------------------------------------------------------------------------------------------------------------- 
    # Some UI elements should be updated on the Server side:
    # Update text values when language is changed
    #note lang() is handle to the language input picklist passed in from server.R
    observeEvent(lang(), {
      i18n_r()$set_translation_language(lang())
      #message("-----observeevent(lang()------")
      #print(lang())
      #message("----------")
 
      
      # this is a hack, we want the spinner in tagDeploymnmentDetections.R to be mulitlingual
      # but the translator item is not passed in to that function...so we pass in this text
      x=lang()
      if(x=='en'){
        usespinnertext<<-"Requesting data."
        motusofflinetext<<-"No records to display - Motus.org possibly offline."
      } else if (x=='es'){ 
        usespinnertext<<-"Solicitando datos."
        motusofflinetext<<-"No hay registros para mostrar: Motus.org posiblemente esté fuera de línea."
      } else if (x=='fr'){ 
        usespinnertext<<-"Demander des données."
        motusofflinetext<<-"Aucun enregistrement à afficher - Motus.org éventuellement hors ligne."
      } 

      updateSpeciesInfo()
    }) #end observeEvent(lang()
    
    #-------------------------------------------------------------------------------------------------------------
    #   
    #------------------------------------------------------------------------------------------------------------- 
    updateDetectionsUI <- function() {  
      
      #see:https://stackoverflow.com/questions/55799093/select-and-display-the-value-of-a-row-in-shiny-datatable   
      selectedrowindex <- input$mytable_rows_selected
      selectedrowindex <- as.numeric(selectedrowindex)
      selectedrow <- paste(detections_subset_df[selectedrowindex,],collapse = ", ")
      
      #this could return NA id the subset is empty... we will have to trap
      #those below by testing this value
      DebugPrint("entered updateDetectionsUI")
      tagDepID <- detections_subset_df[selectedrowindex,2]
      
      DebugPrint("updateDetectionsUI test tagDepID")
      DebugPrint(paste0( "class:", class(tagDepID)))
      DebugPrint(paste0( "value:", tagDepID))
      DebugPrint(paste0( "is_empty:", is_empty(tagDepID)   ))
      if(is_empty(tagDepID)){ #just return, nothing to do.. happens on startup
        DebugPrint("updateDetectionsUI just return()")
        return()
      }
      
      #updating the species information tab.
      #when a new row is selected in the tag deployments table
      #extract the selected species name and see if we can build a species name 'key'
      #that updateSpeciesInfo() can substitute into the default 'species_unknown_xx,html'
      #filename to pull in a new html file documenting the the species.
      # NOTE: global assignment operator as species_key is needed outside of this
      # functions scope 
      
      
      #get the selected species and strip unwanted chars and then lowercase() it
      #e.g."Swainson's Thrush" becomes key = "swainsonsthrush"#
      selected_species <- detections_subset_df[selectedrowindex,3]
      
      
#      #no special chars
#      species_key <<- gsub('[^[:alnum:] ]','',selected_species)
#      #no tabs or newline
#      species_key <<- gsub('[\t\n]','',species_key)
#      #no spaces
#      species_key <<- gsub(' ','', species_key)
#      #lowercase
#      species_key <<- tolower(species_key)
    #New 16Oct2026
    #  DebugPrint(paste0("calling get_species_key using:", selected_species))
    #  species_key <<- get_species_key(selected_species, species_lookup)
     
      #New 09Dec2026 
      if (is_empty(selected_species) || is.na(selected_species)) {
        DebugPrint("No species name available - using unknown")
        species_key <<- "unknown"
      } else {
        DebugPrint(paste0("calling get_species_key using:", selected_species))
        species_key <<- get_species_key(selected_species, species_lookup)
      }
      
      DebugPrint("calling updateSpeciesInfo")
      updateSpeciesInfo()
      DebugPrint("back from updateSpeciesInfo")
  
      DebugPrint("try to get tagDeploymentDetails")
      if (is.na(tagDepID )) {
        DebugPrint("tagDepID is.na - setting tagdetails_df to empty_tagDeploymentDetails_df ")
        ####mydf <- data.frame( matrix( ncol = 9, nrow = 1) )
        ###colnames(mydf) <- c('tagid', 'project', 'contact', 'started','species','lat','lon','ndays', 'nreceivers')
        ###tagdetails_df <- mydf
        tagdetails_df <- empty_tagDeploymentDetails_df()
      } else {
        DebugPrint(paste0("input$mytable_rows_selected observeEvent() - else calling tagDeploymentDetails w/tagDepID=",tagDepID))
        #next get and render the tagDeploymentDetails (who tagged, where, when etc)
        tagdetails_df <- tagDeploymentDetails(tagDepID, config.EnableReadCache, config.ActiveCacheAgeLimitMinutes)
        DebugPrint("back from tagDeploymentDetails")
        
        if(nrow(tagdetails_df)<=0) {  # failed to get results from active cache so try the inactive cache
          DebugPrint("tagDeploymentDetails request failed - try Inactive cache")
          tagdetails_df <- tagDeploymentDetails(tagDepID, config.EnableReadCache, config.InactiveCacheAgeLimitMinutes)
        }
        
        if(nrow(tagdetails_df)<=0) {  # still failed to get results from via the inactive cache
          DebugPrint("tagDeploymentDetails request from Inactive cache failed, set to empty df")
          tagdetails_df <- empty_tagDeploymentDetails_df()
        }
      }
      
      #print("*********************tagdetails_df*************************")
      #print (tagdetails_df)
      #print("*********************tagdetails_df*************************")
      DebugPrint("try to get tagInfo_df")
      if (is.na(tagDepID )) {
        DebugPrint("tagDepID is.na - setting tagInfo_df to empty_tagInfo_df ")
        ###colnames(mydf) <- c('project','contact','manufacturer','manufacturerid','type','model','frequency','burstinterval')
        tagInfo_df <- empty_tagInfo_df()
      } else {
        s <- str_extract_all(tagdetails_df[1,1],"\\(?[0-9,.-]+\\)?")
        tagID <- s
        DebugPrint(paste0("calling tagInfo w/tagID=",tagID))
        #next get and render the tagDeploymentDetails (who tagged, where, when etc)
        tagInfo_df <- tagInfo(tagID, config.EnableReadCache, config.ActiveCacheAgeLimitMinutes)
        DebugPrint("back from tagDeploymentInfo")
        
        if(nrow(tagInfo_df)<=0) {  # failed to get results from active cache so try the inactive cache
          DebugPrint("tagDeploymentDetails request failed - try Inactive cache")
          tagInfo_df <- tagInfo(tagID, config.EnableReadCache, config.InactiveCacheAgeLimitMinutes)
        }
        
        if(nrow(tagInfo_df)<=0) {  # still failed to get results from via the inactive cache
          DebugPrint("tagInfo request from Inactive cache failed, set to empty df")
          tagInfo_df <- empty_tagInfo_df()
        }
      }
      #print("**********************************************")
      #print(tagInfo_df)
      #print("**********************************************")     
      
      # append tagInfo to tagDetails
      if( (nrow(tagdetails_df)>=1) & (nrow(tagInfo_df)>=1) ) {
        DebugPrint("appending tagInfo to tagdetails")
        tagdetails_df$mfg <- tagInfo_df[1,3]
        tagdetails_df$tagsn <- tagInfo_df[1,4]
        tagdetails_df$freq <- tagInfo_df[1,7]
        tagdetails_df$interval <- tagInfo_df[1,8]
      }
      
      
      DebugPrint("input$mytable_rows_selected observeEvent() - renderTable")
      output$tagdetail <- DT::renderDataTable(tagdetails_df,
                                              selection = "single", 
                                              options=list(dom = 'Bfrtip',
                                                           searching = F,
                                                           language = list(zeroRecords = "")
                                              ) #end options
      ) #end renderDataTable()
      
      # trap for rare edge case for when motus.org is offline and the InactiveCache returns nothing 
      if(nrow(tagdetails_df)<=0){
        tagflight_df <- empty_tagDeploymentDetection_df()
        output$flightpath <- DT::renderDataTable(tagflight_df,
                                                 selection = "single", 
                                                 options=list(dom = 'Bfrtip',
                                                              searching = F,
                                                              "pageLength" = 18,
                                                              language = list(zeroRecords = motusofflinetext)
                                                 ) #end options
        ) #end renderDataTable()
        
        myLeafletMap = leaflet() %>% addTiles() #render the empty map
        output$leaflet_map = renderLeaflet(myLeafletMap) 
        DebugPrint("tagdetails_df nrows 0, just return after rendering empty map")
        return()
      }  
      
      DebugPrint("input$mytable_rows_selected observeEvent() - start on flight data")
      
      #if the tag deployment id is null there wont be any flight data, so just make an empty one
      if (is.na(tagDepID )) {
        DebugPrint("input$mytable_rows_selected observeEvent() - tagDepID is null so make dummy mydf")
        tagflight_df <- empty_tagDeploymentDetection_df()
      } else {

      
        #next get all of the detections associated with this tag deployment
        # note this is a local variable assignment
        DebugPrint(paste0("input$mytable_rows_selected observeEvent() - tagDepID NOT NA so call tagDeploymentDetections with tagDepID:",tagDepID))
 
        tagflight_df <- tagDeploymentDetections(tagDepID, config.EnableReadCache, config.ActiveCacheAgeLimitMinutes, withSpinner=TRUE, spinnerText=usespinnertext) 
        if(nrow(tagflight_df)<=0) {  # failed to get results... try the inactive cache
          DebugPrint("tagDeploymentDetections request failed - try Inactive cache")
          tagflight_df <- tagDeploymentDetections(tagDepID, config.EnableReadCache, config.InactiveCacheAgeLimitMinutes)
        }
        
        # 17-Feb-2025 - add the tagDepID to all all rows so we can use it to filter ignored detections.
        tagflight_df$tagDeploymentID <- tagDepID
        
        # Now have records like:
        # date                         site     lat       lon receiverDeploymentID seq  use      usecs     doy   runstart     runend runcount     tagDeploymentID
        # 2023-07-29                  tagging site 48.0634 -108.8518                    0   1 TRUE 1690656180 2023210 1690656180 1690656480        2 43628
        # 2023-07-29                Lake Seventeen 48.0891 -108.8834                 8878   2 TRUE 1690670158 2023210 1690670158 1690671222        4  43628
        # 2023-07-30                Lake Seventeen 48.0891 -108.8834                 8878   3 TRUE 1690745422 2023211 1690745422 1690754474        4  43628
        # NOTE: one record per day
        
        # apply any flight data exclusions from .csv file read by global.R
        # this is the tag at at specific Date and ReceiverID exclusion
        if( length(gblIgnoreByTagReceiverDate_df > 0 )){
           for(i in 1:nrow(gblIgnoreByTagReceiverDate_df)) {
             row <- gblIgnoreByTagReceiverDate_df[i,]
             theDate=row[["date"]]
             theTagID=row[["tagDeploymentID"]]
             theRcvrID=row[["receiverDeploymentID"]]
             theNote=row[["briefNote"]]
            
            #print(paste0("exclude"," class(date):", class(theDate),
            #              " date:", theDate, "  tagDeploymentID:", theTagID,"  receiverDeploymentID:", theRcvrID,"  Note:", theNote))
             tagflight_df <- filter(tagflight_df,
                             !( receiverDeploymentID == theRcvrID &
                              date == theDate &
                              tagDeploymentID == theTagID))
            }
        }

        if( length(gblIgnoreByTagReceiver_df > 0 )){
          for(i in 1:nrow(gblIgnoreByTagReceiver_df)) {
            row <- gblIgnoreByTagReceiver_df[i,]
            theTagID=row[["tagDeploymentID"]]
            theRcvrID=row[["receiverDeploymentID"]]
            theNote=row[["briefNote"]]
 
            tagflight_df <- filter(tagflight_df,
                                   !( receiverDeploymentID == theRcvrID & tagDeploymentID == theTagID))
            }
        }
        
        # apply any flight data exclusions from .csv file read by global.R
        # this is all tags at ReceiverID on all dates exclusion
        if( length(gblIgnoreByReceiver_df > 0 )){
          for(i in 1:nrow(gblIgnoreByReceiver_df)) {
            row <- gblIgnoreByReceiver_df[i,]
            theLocalID=row[["localReceiverDeploymentID"]]
            theRemoteID=row[["remoteReceiverDeploymentID"]]
            theNote=row[["briefNote"]]
           
            #note this is the currently selected receivers stored in a global variable
            z <- selectedreceiver$receiverDeploymentID
            for (id in z) {
            
            if(theLocalID == id){ 
                # the localId matches the currently selected receiver so do it
                tagflight_df <- tagflight_df[ !(tagflight_df$receiverDeploymentID == theRemoteID),] 
            }
              
            } #end inner for
                
          } #end outer for
        }   #endif

        if(config.EnableSuspectDetectionFilter==1){
           # Get ready to compute velocities and filter
           # add three columns to the dataframe
           tagflight_df$distance <- 0
           tagflight_df$duration <- 0
           tagflight_df$velocity <- 0

           # as we want to compute distance and velocity across rows, we need an extra row at both ends
           # of the dataframe (to prevent array bounds errors)
           # so here I duplicate the first row and last row of dataframe
           # these will be removed after the filtering

           a_df <- tagflight_df[1,]  #the first row
           tagflight_df <- insertRow(tagflight_df, a_df, 1)
           idx <- nrow(tagflight_df)
           a_df <- tagflight_df[idx,] #the last row
           tagflight_df <- insertRow(tagflight_df, a_df, idx)
  
           if(input$enablefilter){ # if the enable filter checkbox is checked
              # walk tagflight_df and compute velocity of adjacent detections
              DONE<-FALSE
              idx <- 2 #always start on row 2
              while(!DONE){
                 if(idx > nrow(tagflight_df)){
                     DONE <- TRUE
                 } else {
                     takeoff<-tagflight_df[idx-1,]
                     landing<-row<-tagflight_df[idx,]
             
                     site_takeoff <- takeoff[["site"]]
                     lat_takeoff <- takeoff[["lat"]]
                     lon_takeoff <- takeoff[["lon"]]
                     usecs_takeoff <- takeoff[["runend"]]
                     site_landing <- landing[["site"]]
                     lat_landing <- landing[["lat"]]
                     lon_landing <- landing[["lon"]]
                     usecs_landing <- landing[["runstart"]]
                     deltat <- usecs_landing - usecs_takeoff #seconds
   
                     # st_distance wants a dataframe with a geometric structure
                     df <- data.frame(lon = c(lon_takeoff, lon_landing), lat = c(lat_takeoff, lat_landing))
                     mysf <- st_as_sf(df, coords = c("lon", "lat"), crs = "WGS84") %>% st_distance()
                     distance = mysf[1,2]  #meters
                     distance  <- drop_units(distance) #is a structure, want a numeric...
             
                     if(deltat<=0){ deltat <- 1 } #dont divide by zero
             
                     velocity<-(distance)/(deltat) #m/s
                     #print(paste0( "velocity(m/s): ", velocity,"  distance(km): ", distance/1000, " hours: ", deltat/3600)) 
                     tagflight_df[idx,]["distance"]<-distance/1000 #km
                     tagflight_df[idx,]["duration"]<-deltat/3600 #hours
                     tagflight_df[idx,]["velocity"]<-velocity
             
                     # an animal can be detected simultaneously by passing between two sites ~50km apart.
                     # if( (velocity >= config.VelocitySuspectMetersPerSecond) & (distance/1000 > 50) ) {
                     if( velocity >= config.VelocitySuspectMetersPerSecond  ) {
                        tagflight_df[idx,]["use"]<-FALSE   # mark row as suspect
                     }
                     idx <- idx +1
                  } #end else
              } #end while(!DONE)
           
           } #end  if(input$enablefilter) - we have computed distance, velocity etc.
  
           #and drop the extra first and last rows we added above...
           tagflight_df <- tagflight_df[-1,, drop=F] #the first row
           tagflight_df <- tagflight_df[-nrow(tagflight_df),]  #the last row
       
           # filter the data. This only works for first row....
           # TODO: If we remove a line we should recompute distance and velocity
           # across the new adjacent rows
           if(input$enablefilter){
             # filter by keeping all rows with use=TRUE
             tagflight_df <- tagflight_df[(tagflight_df$use==TRUE),] 
           } 
        } #endif config.EnableSuspectDetectionFilter==1       
        
        #print("---  The final filtered summary flight df  line 622--------")
        #print(tagflight_df)
    
      } #end if else tagDepID is not na
      
      DebugPrint(paste0("input$mytable_rows_selected observeEvent() - render tagflight_df as table"))

      #table only shows a subset of columns only show velocity/distance/duratio if both are true 
      if(config.EnableSuspectDetectionFilter==1 &&  input$enablefilter ) {
         df<-tagflight_df[c("seq","date", "site","lat" ,"lon","receiverDeploymentID","duration","distance","velocity","use")]
         #our convention in tagflight_df is "use" true but for display we want to call the column "suspect"
         #so here we convert true to false and false to true to make suspect rows appear = TRUE
         df["use"]  = !df["use"]
         output$flightpath <- DT::renderDataTable({
           datatable( df,
                      selection = "single", 
                      rownames = FALSE,
                      colnames = c("seq","date", "site","lat" ,"lon","receiverDeploymentID","duration(hrs)","distance(km)","velocity(m/s)","suspect"),
                      options=list(dom = 'Bfrtip',
                                   searching = F,
                                   "pageLength" = 18,
                                   language = list(zeroRecords = motusofflinetext)
                      ) )  %>%  formatRound(columns=c("lat","lon"),digits=4)  %>%  formatRound(columns=c("distance","duration","velocity"),digits=1)  
           
         } ) #end renderDataTable
         
      } else {
         df<-tagflight_df[c("seq","date", "site","lat" ,"lon","receiverDeploymentID")]
         output$flightpath <- DT::renderDataTable({
           datatable( df,
                      selection = "single", 
                      rownames = FALSE,
                      colnames = c("seq","date", "site","lat" ,"lon","receiverDeploymentID"),
                      options=list(dom = 'Bfrtip',
                                   searching = F,
                                   "pageLength" = 18,
                                   language = list(zeroRecords = motusofflinetext)
                      ) )  %>%  formatRound(columns=c("lat","lon"),digits=4) 
           
         } ) #end renderDataTable
      } #end else
      
      
      remove_modal_spinner() # shown by tagDeploymentDetections
      
      if (is.na(tagDepID )) {   
        myLeafletMap = leaflet() %>% addTiles() #render the empty map
      } else {  #render the real map
        # next make the moving markers for the flightpath and then later assemble with the leaflet map
        
        # make a geometry dataframe for the moving marker
        # this will be our 'coordinate reference system'
        
        # this call generated sf layer warnings... below is a 
        #projcrs <- "+proj=longlat +datum=WGS84 +no_defs +ellps=WGS84 +towgs84=0,0,0"  
        #Warning: sf layer has inconsistent datum (+proj=longlat +ellps=WGS84 +towgs84=0,0,0,0,0,0,0
        # +no_defs). Need '+proj=longlat +datum=WGS84'
        
        #the method below keeps up with"recent (and ongoing) changes in several
        #important geospatial libraries"
        #see https://inbo.github.io/tutorials/tutorials/spatial_crs_coding/
        projcrs <- st_crs(4326) # WGS 84 has EPSG code 4326
        
        # convert travel_df to a 'simple features dataframe' using the coordinate reference system
        # with columns: time,geometry
        # we will add the markers in constructing the leaflet map
        flight_sf <<- st_as_sf(x = tagflight_df,                         
                               coords = c("lon", "lat"),
                               crs = projcrs)
        
        # labels for leaflet map popups
        label_text <- glue(
          "<b>Name: </b> {tagflight_df$site}<br/>",
          "<b>Date: </b> {tagflight_df$date}<br/>",
          "<b>Latitude: </b> {tagflight_df$lat}<br/>",
          "<b>Longitude: </b> {tagflight_df$lon}<br/>") %>%
          lapply(htmltools::HTML)
        
        myLeafletMap = leaflet(data=tagflight_df) %>%
          addTiles() %>%
          
          addPolylines(lat= ~lat, lng = ~lon) %>%
          ### enable next line if we want site labels to appear as each new map is rendered
          ### addPopups(lat= ~lat, lng = ~lon, popup = ~site) %>%    
          
          addCircleMarkers(
            lng=~lon,
            lat=~lat,
            radius=5,
            stroke=FALSE,
            fillOpacity=0.5,
            #color=~color??, # color circle 
            popup=label_text,
            label=tagflight_df$site
          ) %>%
          
          # OPTIONAL: for touchscreens: we add a 2nd set of markers that have bigger radius and 
          # are completely transparent to implement a larger touchable target.
          addCircleMarkers(
            lng=~lon,
            lat=~lat,
            
            radius=15,
            stroke=FALSE,
            fillOpacity=0.0,
            popup=label_text,label=tagflight_df$site
          ) %>%
          
          #now add the MovingMarker layer
          addMovingMarker(data = flight_sf,
                          movingOptions = movingMarkerOptions(autostart = TRUE, loop = FALSE),
                          layerId="movingmarker",
                          duration=config.MapIconFlightDurationSeconds*1000,  #milliseconds
                          icon = birdIcon,
                          label=selected_species,
                          popup="")
        
      } # end else tagDepID is not null
      
      
      # render the output object named leaflet_map
      output$leaflet_map = renderLeaflet(myLeafletMap) 

    }
    
    #-------------------------------------------------------------------------------------------------------------
    #   
    #------------------------------------------------------------------------------------------------------------- 
    observeEvent(input$mytable_rows_selected,{
      updateDetectionsUI()
    })  # end observeEvent for mytable_rows_selected
    
    #-------------------------------------------------------------------------------------------------------------
    #   
    #-------------------------------------------------------------------------------------------------------------    
    # receivers picker input reactive observer
    # note the main page server.R also has an event observer for this input
    # note rcvr() is handle to the receivers input picklist passed in from server.R
    observeEvent(rcvr(), {
      DebugPrint("recvr picker observerEvent")
      # NOTE the use of global assignments
      gbl_ReceiverShortName <<- rcvr()  #global assignment, used by tags to table function
      #tmpstr <- rcvr()  #global assignment
      #.  eg. Malheur Headquarters
      DebugPrint(paste0("recvr picker observerEvent strReceiverShortName:", gbl_ReceiverShortName))
      
      # on new receiver selection via the picker
      # update the global string gbl_ReceiverShortName
      # and use it to filter the global dataframe of shortnames and ID's to update
      # the global variable receiverDeploymentID. 
      # Then call myTagsToTable(). to populate the sidebar with a new list of detections
      
      selectedreceiver <- filter(gblReceivers_df, shortName == gbl_ReceiverShortName)      
      gblReceiverDeploymentID <<- selectedreceiver["receiverDeploymentID"]
   
      
      DebugPrint(paste0("ReceiverDetections.R recvr picker observerEvent receiverDeploymentID", gblReceiverDeploymentID))
      #InfoPrint(paste0("recvr picker observerEvent receiverDeploymentID:", gblReceiverDeploymentID))
      # prints like:  receiverDeploymentID:c("12845", "8316") 
      
      myTagsToTable()
      DebugPrint("recvr picker observerEvent back from tags to table")
      
      
      #### OBSOLETE. InfoPrint(paste("set rcvr title to:",tmpstr," receiverDeploymentID is now:",gblReceiverDeploymentID ))
      #output$table_title<-renderText({strReceiverShortName})
      
     ##### OBSOLETE tmp <- paste0("Tags detected at ", tmpstr)
      
      # Dynamic tag detections label
      #output$detected_tag_list_label <- renderUI({
      #  tagList(
      #    tags$div(class = "detected_tag_list_label", "Tags detected:")
      # )
      #  
      #})
      #output$detected_tag_list_label <- renderText({
     #   "Warning: The Motus.org"
     # })
      
      
    })  #end observeEvent input$receiver_pick
    
    
  }) #end moduleServer
  
}  # end SERVER_ReceiverDetections()




