########################################################################################
# Utility functions for managing kiosk configuration 
########################################################################################

########################################################################################
# linesToList(lines)
# Helper function, takes the output of readlines() from a .cfg file of key=value pairs.
# (which is character vector where each one line of the file).
# Returns a "named list" of key/values 
# Called by getStartConfig() and getKioskConfig()
########################################################################################
linesToList <- function(lines){
  # Remove comment lines and trim whitespace
  lines <- trimws(lines[!grepl("^#", lines)])
  
  result <- list() # startwith an empty list
  for (line in lines) {
    # Match key = value (allow optional spaces around '=')
    if (grepl("=", line)) {
      parts <- strsplit(line, "=", fixed = TRUE)[[1]]
      key <- trimws(parts[1])
      value <- paste(parts[-1], collapse = "=")  # Handle = in value
      value <- trimws(value)
      
      # Detect and parse value type
      if (grepl("^\".*\"$", value)) {
        # Single quoted string
        result[[key]] <- gsub("^\"|\"$", "", value)
      } else if (grepl("^\".*\",", value)) {
        # Comma-separated quoted strings
        result[[key]] <- gsub("\"", "", trimws(strsplit(value, ",")[[1]]))
      } else if (grepl("^[0-9., ]+$", value)) {
        # Numeric vector
        result[[key]] <- as.numeric(trimws(strsplit(value, ",")[[1]]))
      } else {
        # Fallback to raw value
        result[[key]] <- value
      }
    }
  } #end for
  return(result)
}

########################################################################################
# Read the startup.cfg to get the name of the target kiosk etc
# sets GLOBAL config parameters
# return FALSE if made it all the way thru or TRUE if there were serious issues.
#
########################################################################################
getStartConfig <- function() {
  
  # attempt to open and read the startup.cfg file which should reside in the
  # top level project directory.  Results are held in variable configtbl
  # for processing into global config variables
  
  tryCatch( 
    {  
      # note projectdir is a global set in global.R
      thefile<-paste0(projectdir,"/","startup.cfg") 
      message(paste0("testing for startup.cfg file:",thefile))
      if (!file.exists(thefile)) {
        FatalPrint(paste0("ERROR: getStartConfig(): startup.cfg file not found at:", thefile))
        message(paste0("FATAL ERROR: getStartConfig(): startup.cfg file not found at:", thefile))
        stop("There is a FATAL error reading your startup cfg file")
      } #else file exists
      #attempt to read file from current directory
      lines <- readLines(thefile, warn = FALSE) 
      #print(lines)
      configtbl <-linesToList(lines)
      #print(configtbl)
      WarningPrint("Loaded start configuration data from local file startup.cfg")
    },
    
    warning = function( w )
    {
      print() # dummy warning function to suppress the output of warnings
    },
    
    error = function( err ) 
    {
      FatalPrint("Could not read startup.cfg data from current working directory")
      FatalPrint("Config file read error: Could not load start configuration data. Exiting Program")
      FatalPrint("here is the err returned by the read:")
      FatalPrint(err)
      FatalPrint("Please check the location of your startup.cfg file.")
      stop("There is an error reading your startup.cfg file.  Stopping")
    }
  ) #end try-catch
  
  badCfg<-FALSE  #initial this flag and assume a good config
  
  #print("------------ StartKiosk ----------------")
  # fetch the name of the kiosk we are to start
  # and assign to config.StartKiosk  (e.g. AHNC )
  list1 <- keyValueToList(configtbl,'StartKiosk')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE
    config.StartKiosk<<-NULL
  } else {
    #I ultimately want a string
    config.StartKiosk<<- toString(list1[1])  
  }
  
  if( is.null(config.StartKiosk) ) {
    ErrorPrint(paste0("config.StartKiosk is NULL.  Set badCfg = TRUE"))
  } else {
    WarningPrint(paste0("Set global variable config.StartKiosk to:",config.StartKiosk))
  } 
  
  
  #print("------------ KiosksPath ----------------")
  # fetch the file path to the kiosk we are to start
  # and assign to config.KioskPath.
  # Note for locally hosted kiosks, the kiosk content
  # is NOT in a subfolder of the R project but is typically
  # in the MOTUS_USERS Documents folder to keep seperate from
  # the code to simplify maintainin the project in Git and for
  # making code updates.
  # Also if the KiosksPath is given a relative path using ~
  # it needs to be expanded to the users actual
  # home directory
  list1 <- keyValueToList(configtbl,'KiosksPath')
  
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE
    config.KiosksPath<<-NULL
  } else {
    #I ultimately want a string
    xxx <- toString(list1[1]) 
    WarningPrint(paste0("path given:", xxx))
    # if path begins '~/' replace the ~ with users home directory
    if( grepl('^~/', xxx)){
      WarningPrint(paste0("modifying config directory"))
      home<-path_home()  #in library fs
      WarningPrint(paste0("Home is:",home))
      xxx=str_replace(xxx,"~",home)
      WarningPrint(paste0("config path with tilde expanded:", xxx))
    }
    config.KiosksPath<<-xxx
  }
  
  if( is.null(config.KiosksPath) ) {
    ErrorPrint(paste0("config.KiosksPath is NULL.  Set badCfg = TRUE"))
  } else {
    WarningPrint(paste0("Set global variable config.KiosksPath to:", config.KiosksPath))
  } 
  
  # print("------------ KioskCfgFile ----------------")
  # fetch the actual name of the kiosk configuration file for
  # the named kiosk and assign to config,KioskCfgFile.
  list1 <- keyValueToList(configtbl,'KioskCfgFile')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE
    config.KioskCfgFile<<-NULL
  } else {
    #I ultimately want a string
    config.KioskCfgFile<<- toString(list1[1])  
  }

  if( is.null(config.KioskCfgFile) ) {
    ErrorPrint(paste0("config.KioskCfgFile is NULL.  Set badCfg = TRUE"))
  } else {
    WarningPrint(paste0("Set global variable config.KioskCfgFile to:", config.KioskCfgFile))
  } 
  
  return(badCfg)
  
} #end getStartConfig()

########################################################################################
# getKioskConfig sets GLOBAL config parameters
# return TRUE if made it all the way thru or FALSE if there were issues.
# WARNING:  You must call getStartConfig() before calling getKioskCfg()
########################################################################################
getKioskConfig <- function() {
  
  InfoPrint(paste0("using global KiosksPath:", config.KiosksPath))
  InfoPrint(paste0("using global StartKiosk:", config.StartKiosk))
  print("1")
  #first test that the directory path exists
  thedirectory<-paste0(config.KiosksPath,"/",config.StartKiosk)
  
  InfoPrint(paste0("testing for the named kiosk's directory:",thedirectory))
  if (!file.exists(thedirectory)) {
    FatalPrint(paste0("ERROR: getKioskConfig: no kiosk directory found at: ",thedirectory))
    FatalPrint("Please check the name of your StartKiosk in the startup.cfg file.")
    FatalPrint("and also check that a matching kiosk exists at that location.")
    stop("There is an error reading your startup.cfg file")
    } 
  
  # here if the file paths exist, now check for the actual named config file
  thefile<-paste0(config.KiosksPath,"/",config.StartKiosk,"/",config.KioskCfgFile)
  if (!file.exists(thefile)) {
    FatalPrint(paste0("ERROR: getKioskConfig: kiosk configuration file not found in kiosk's directory at:",thefile))
    FatalPrint("Please check that the name of your KioskCfgFile in the startup.cfg file matches the config file in your kiosk's folder.")
    stop("There is an error reading your kiosk's configuration file.")
  } else {
    InfoPrint(paste0("Found the kiosk configuration file:", thefile))
  }

  tryCatch( 
    {
      #attempt to read file from current directory
      InfoPrint(paste0("Loading kiosk configuration data from ", thefile))
      lines <- readLines(thefile, warn = FALSE)
      configtbl <-linesToList(lines)
    },
    warning = function( w )
    {
      print() # dummy warning function to suppress the output of warnings
    },
    error = function( err ) 
    {
      FatalPrint("Could not read your kiosk's configuration data from the specified directory")
      FatalPrint("Config file read error: Could not load kiosk configuration data. Exiting Program")
      FatalPrint("Here is the err returned by the read:")
      FatalPrint(err)
      FatalPrint("Check location and contents of the kiosk configuration file named in startup.cfg.")
      stop("There is an error reading your kiosk's configuration file")
    }
  )

  # now process the the configuration data from the configtbl list
  
  badCfg<-FALSE  #assume good config, flag will be set TRUE if any parsing fails

  #config.SiteSpecificContent<<-paste0(projectdir,"/",config.KiosksPath,"/",config.StartKiosk)
  config.SiteSpecificContent<<-paste0(config.KiosksPath,"/",config.StartKiosk)
  #message(paste0("in configUtils, config.siteSpecificContent is:", config.SiteSpecificContent))
  InfoPrint(paste0("Site specific root directory is:", config.SiteSpecificContent))
  
  config.SiteSpecificContentWWW<<-paste0(config.SiteSpecificContent,"/www")
  #message(paste0("in configUtils, config.siteSpecificContentWWW is:", config.SiteSpecificContentWWW))
  InfoPrint(paste0("Site specific web content is:", config.SiteSpecificContentWWW))
  
  #message(paste0("in configUtils, config.siteSpecificContentWWW is:", config.SiteSpecificContentWWW))
  InfoPrint(paste0("Site specific web content is:", config.SiteSpecificContentWWW))
  
  #print("------------ MainLogoFile ----------------")
  list1 <- keyValueToList(configtbl,'MainLogoFile')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE
    config.MainLogoFile<<-NULL
  } else {
    #I ultimately want a string
    config.MainLogoFile<<- toString(list1[1])  
  }
  
  #print("------------ AdminContact ----------------")
  list1 <- keyValueToList(configtbl,'AdminContact')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE
    config.AdminContact<<-NULL
  } else {
    #I ultimately want a string
    config.AdminContact<<- toString(list1[1])  
  }
  
  #print("------------ MainTitleFrench ----------------")
  list1 <- keyValueToList(configtbl,'MainTitleFrench')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE 
    config.MainTitleFrench<<-NULL
  } else {
    #I ultimately want a string
    config.MainTitleFrench<<- toString(list1[1])  
  }
  
  #print("------------ MainTitleEnglish ----------------")
  list1 <- keyValueToList(configtbl,'MainTitleEnglish')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE 
    config.MainTitleEnglish<<-NULL
  } else {
    #I ultimately want a string
    config.MainTitleEnglish<<- toString(list1[1])  
  }
  
  #print("------------ MainTitleSpanish ----------------")
  list1 <- keyValueToList(configtbl,'MainTitleSpanish')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE 
    config.MainTitleSpanish<<-NULL
  } else {
    #I ultimately want a string
    config.MainTitleSpanish<<- toString(list1[1])  
  }
  
  #print("------------ MainLogoHeight --------------")
  list1 <- keyValueToList(configtbl,'MainLogoHeight')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE 
    config.MainLogoHeight <<- NULL
  } else {
    config.MainLogoHeight <<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ FrameHeight --------------")
  # New starting V6.2.9. adjustment for non-content elements
  # of window to keep content from overflowing window at bottom
  # Tune by trial-and-error, 300px seems to work well on a 1080P
  # monitor (1920x1080 px)
  list1 <- keyValueToList(configtbl,'FrameHeight')
  if( (is.null(list1) || length(list1) == 0) ){
    config.FrameHeight <<- 300
  } else {
    config.FrameHeight <<- as.numeric(list1[1]) #assume length=1
  }
  
  
  #print("------------ CssFile (new in vsn 6.2.3) ----------------")
  list1 <- keyValueToList(configtbl,'CssFile')
  if( (is.null(list1) || length(list1) == 0) ){
    #badCfg<-TRUE
    WarningPrint("CSS file not specified, using default.")
    config.CssFile<<-paste0("css/motus_kiosk_default.css")
  } else {
    #I ultimately want a string
    tmpstr<<- toString(list1[1])  
    config.CssFile<<-tmpstr
  }
  
  #print("------------ Homepage----------------")
  #must be the _en.html page....
  #HomepageEnglish="homepages/ankeny_homepage_en.html"
  list1 <- keyValueToList(configtbl,'HomepageEnglish')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE
    WarningPrint("Config file is missing entry for HomepageEnglish.")
  } else {
    #I ultimately want a string
    tmpstr<<- toString(list1[1])  
    config.HomepageEnglish<<-paste0(config.SiteSpecificContentWWW,"/",tmpstr)
  }
  
  #print("------------ Species----------------")
  #must be the _en.html page....
  list1 <- keyValueToList(configtbl,'SpeciesPageEnglish')
  if( (is.null(list1) || length(list1) == 0) ){
    ## this parameter is optional and ignored starting
    ## with version 6.2.7, so if it is missing dont set the error flag.
    ## badCfg<-TRUE.
    WarningPrint("Config file is missing entry for SpeciesPageEnglish")
  } else {
    #I ultimately want a string
    tmpstr<<- toString(list1[1])
    #config.SpeciesPageEnglish<<-paste0(config.SiteSpecificContentWWW,"/",tmpstr)
    config.SpeciesPageEnglish<<-tmpstr
  }
  
  #print("------------ Motus News----------------")
  #must be the _en.html page....
  list1 <- keyValueToList(configtbl,'NewsPageEnglish')
  if( (is.null(list1) || length(list1) == 0) ){
    #badCfg<-TRUE
    config.NewsPageEnglish<<- NULL
    WarningPrint("Config file is missing entry for legacy item NewsPageEnglish")
    #config.NewsPageEnglish <<-paste0("kiosks/DEFAULT/www/newpages/news_unknown_en.html")
  } else {
    #I ultimately want a string
    tmpstr<<- toString(list1[1])  
    config.NewsPageEnglish<<-tmpstr
    #config.NewsPageEnglish<<-paste0(config.SiteSpecificContentWWW,"/",tmpstr)
  }
  
  #print("------------ Motus News Story Catalog----------------")
  list1 <- keyValueToList(configtbl,'MotusNewsStoryCatalog')
  if( (is.null(list1) || length(list1) == 0) ){
    #badCfg<-TRUE
    config.MotusNewsStoryCatalog<<- NULL
    WarningPrint("Config file is missing entry for MotusNewsStoryCatalog")
  } else {
    #I ultimately want a string
    tmpstr<<- toString(list1[1])  
    config.MotusNewsStoryCatalog<<-tmpstr
  }
  

  if( !is.null(config.MotusNewsStoryCatalog)) {
    gblDoVersion3News<<-TRUE
    gblDoVersion2News<<-FALSE
    InfoPrint("Using kiosk Version 3 MotusNews")
  } else if ( !is.null(config.NewsPageEnglish)) {
    gblDoVersion3News<<-FALSE
    gblDoVersion2News<<-TRUE
    WarningPrint("Will use kiosk Version 2 (Legacy) MotusNews")
  } else {
    badCfg<-TRUE
    ErrorPrint("Config file is missing entries for either MotusNewsStoryCatalog or legacy item NewsPageEnglish")
  }
  
  
  #print("------------ About Motus ----------------")
  #must be the _en.html page....
  list1 <- keyValueToList(configtbl,'AboutMotusPageEnglish')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE
    WarningPrint("Config file is missing entry for AboutMotusPageEnglish")
    #config.AboutMotusPageEnglish <<-"kiosks/DEFAULT/www/aboutmotuspages/MOTUS_infographic_final_en.png"
  } else {
    #I ultimately want a string
    tmpstr<<- toString(list1[1]) 
    config.AboutMotusPageEnglish<<-tmpstr
    #config.AboutMotusPageEnglish<<-paste0("www/",config.SiteSpecificContent,"/",tmpstr)
  }
  
  #print("------------ NavbarTextColor ----------------")
  # new for version 6.x 
  list1 <- keyValueToList(configtbl,'NavbarTextColor')
  if( (is.null(list1) || length(list1) == 0) ){
    config.NavbarTextColor<<-"darkslategray"
  } else {
    config.NavbarTextColor<<- toString(list1[1]) 
  }
  
  #print("------------ NavbarBackgroundColor ----------------")
  # version 6.x name changed from NavbarColor to NavbarBackgroundColor
  list1 <- keyValueToList(configtbl,'NavbarBackgroundColor')
  if( (is.null(list1) || length(list1) == 0) ){
    list1 <- keyValueToList(configtbl,'NavbarColor')
    if( (is.null(list1) || length(list1) == 0) ){
      message("configutils set navbarbackgroundcolor to ankeny green")
      config.NavbarBackgroundColor<<-"#8FBC8F"  #ankeny green
    } else {
      config.NavbarBackgroundColor<<- toString(list1[1]) 
    }
  } else {
    #I ultimately want a string
    config.NavbarBackgroundColor<<- toString(list1[1]) 
  }
  
  
  # In version 6.x TitlebarColor has been replaced by TitlebarTextColor
  #print("------------ TitlebarTextColor ----------------")
  list1 <- keyValueToList(configtbl,'TitlebarTextColor')
  if( (is.null(list1) || length(list1) == 0) ){
    config.TitlebarTextColor<<-"#8FBC8F"  #ankeny green
  } else {
    config.TitlebarTextColor<<- toString(list1[1]) 
  }
  
  # In version 6.x or later
  #print("------------ TitlebarBackgroundColor ----------------")
  list1 <- keyValueToList(configtbl,'TitlebarBackgroundColor')
  if( (is.null(list1) || length(list1) == 0) ){
    config.TitlebarBackgroundColor<<-"#8FBC8F"  #ankeny green
  } else {
    #I ultimately want a string
    config.TitlebarBackgroundColor<<- toString(list1[1]) 
  }
  
  # In version 6.3.10 or later
  #print("------------ DefaultLanguage ----------------")
  # Default to English
  # In version 6.3.10 or later
  #print("------------ DefaultLanguage ----------------")
  config.DefaultLanguage <<- "en" #set default if key is not found
  
  list1 <- keyValueToList(configtbl, 'DefaultLanguage')
  if (!is.null(list1) && length(list1) > 0) {
    lang <- tolower(trimws(toString(list1[1])))
    if (lang %in% c("en", "fr", "es")) {
      config.DefaultLanguage <<- lang
    } else {
      WarningPrint(paste0(
        "Invalid DefaultLanguage: '", lang,
        "'. Defaulting to 'en'."
      ))
    }
  }
  
  InfoPrint(paste0(
    "DefaultLanguage set to: ",
    switch(config.DefaultLanguage,
           "en" = "en (English)",
           "fr" = "fr (French)",
           "es" = "es (Spanish)")
  ))

  

  
  # In version 6.2.3 or later
  #print("------------ TitlebarBackgroundGradientColor ----------------")
  list1 <- keyValueToList(configtbl,'TitlebarBackgroundGradientColor')
  if( (is.null(list1) || length(list1) == 0) ){
    config.TitlebarBackgroundGradientColor<<-config.TitlebarBackgroundColor
  } else {
    #I ultimately want a string
    config.TitlebarBackgroundGradientColor<<- toString(list1[1]) 
  }
  
  
  # In version 6.x or later
  #print("------------ BodyPageTextColor ----------------")
  list1 <- keyValueToList(configtbl,'BodyPageTextColor')
  if( (is.null(list1) || length(list1) == 0) ){
    config.BodyPageTextColor<<-"darkslategray"
  } else {
    #I ultimately want a string
    config.BodyPageTextColor<<- toString(list1[1])  
  }
  
  # In version 6.x or later
  #print("------------ BodyPageBackgroundColor ----------------")
  list1 <- keyValueToList(configtbl,'BodyPageBackgroundColor')
  if( (is.null(list1) || length(list1) == 0) ){
    config.BodyPageBackgroundColor<<-"white"
  } else {
    #I ultimately want a string
    config.BodyPageBackgroundColor<<- toString(list1[1])  
  }
  
  # In version 6.x or later
  #print("------------ SelectedTabTextColor ----------------")
  list1 <- keyValueToList(configtbl,'SelectedTabTextColor')
  if( (is.null(list1) || length(list1) == 0) ){
    config.SelectedTabTextColor<<-"darkslategray"
  } else {
    #I ultimately want a string
    config.SelectedTabTextColor<<- toString(list1[1])  
  }
  
  # In version 6.x or later
  #print("------------ SelectedTabBackgroundColor ----------------")
  list1 <- keyValueToList(configtbl,'SelectedTabBackgroundColor')
  if( (is.null(list1) || length(list1) == 0) ){
    config.SelectedTabBackgroundColor<<-"white"
  } else {
    #I ultimately want a string
    config.SelectedTabBackgroundColor<<- toString(list1[1])  
  }
  
  # In version 6.x or later
  #print("------------ JumpToButtonColor ----------------")
  list1 <- keyValueToList(configtbl,'JumpToButtonColor')
  if( (is.null(list1) || length(list1) == 0) ){
    config.JumpToButtonColor<<-"#FAFA33" # not quite full-on yellow
  } else {
    #I ultimately want a string
    config.JumpToButtonColor<<- toString(list1[1])  
  }
  
  #print("------------ AppOpensToMap --------------")
  list1 <- keyValueToList(configtbl,'AppOpensToMap')
  if( (is.null(list1) || length(list1) == 0) ){
    config.AppOpensToMap<<- 0
  } else {
    config.AppOpensToMap<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ ReceiverDeploymentID --------------")
  # set global parms of both the list and the first item on the list
  #the default target receiver is the first list item (set in global.R after processing config)
  #note this is actually an atomic vector of type character.
  # like: chr [1:13] "9195" "11454" "10758" "8691" "7474" "10626" "9526" "10611" "7948" "10716" "11046" "10780" "10633"
  config.ReceiverDeployments <<- str_squish(keyValueToList(configtbl,'ReceiverDeploymentID'))
  
  if( is.null(config.ReceiverDeployments)  ){
    message("Config is missing list of Receiver Deployment IDs")
    badCfg<-TRUE 
  }
  
  #print("------------ ReceiverShortName ----------------")
  # set global parms of both the list and the first item on the list
  
  #note this is actually a list of type character.
  #  $ : chr "Ankeny Hill OR"
  #  $ : chr "Hoodsport"
  #  $ : chr " Newport OR (HMSC)"
  #  $ : chr ".......
  #config.ReceiverShortNames<<-keyValueToList(configtbl,'ReceiverShortName')

  my_list<-keyValueToList(configtbl,'ReceiverShortName')
  config.ReceiverShortNames<<-lapply(my_list, trimws) #trim any leading/trailing whitespace
  if( is.null(config.ReceiverShortNames) ){
    badCfg<-TRUE
    message("Config is missing list of ReceiverShortNames")
  }
  
  # Since these two lists support the receiver Picklist they must be same length
  if( length(config.ReceiverShortNames) != length(config.ReceiverDeployments) ){
    message("There is a problem with your kiosk.cfg file. THe ReceiverShortName list must be same length as ReceiverIDs list")
    badCfg<-TRUE
  }
  
  #print("------------ MovingMarkerIcon ----------------")
  list1 <- keyValueToList(configtbl,'MovingMarkerIcon')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE 
    config.MovingMarkerIcon<<-NULL
  } else {
    #I ultimately want a string
    config.MovingMarkerIcon<<- toString(list1[1])  
    ###config.MovingMarkerIcon <<-paste0( config.SiteSpecificContentWWW,"/",config.MovingMarkerIcon)
  }
  
  #print("------------ MovingMarkerIconWidth --------------")
  list1 <- keyValueToList(configtbl,'MovingMarkerIconWidth')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE 
    config.MovingMarkerIconWidth<<-NULL
  } else {
    config.MovingMarkerIconWidth<<- as.numeric(list1[1]) #assume length=1
  }
  
  list1 <- keyValueToList(configtbl,'MovingMarkerIconHeight')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE 
    config.MovingMarkerIconHeight<<-NULL
  } else {
    config.MovingMarkerIconHeight<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ InactivityTimeoutSeconds --------------")
  list1 <- keyValueToList(configtbl,'InactivityTimeoutSeconds')
  if( (is.null(list1) || length(list1) == 0) ){
    config.InactivityTimeoutSeconds<<-1800 #30 minutes
  } else {
    config.InactivityTimeoutSeconds<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ CheckMotusIntervalMinutes --------------")
  list1 <- keyValueToList(configtbl,'CheckMotusIntervalMinutes')
  if( (is.null(list1) || length(list1) == 0) ){
    config.CheckMotusIntervalMinutes<<-10 
  } else {
    config.CheckMotusIntervalMinutes<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ EnableReadCache --------------")
  list1 <- keyValueToList(configtbl,'EnableReadCache')
  if( (is.null(list1) || length(list1) == 0) ){
    config.EnableReadCache<<-1 #1=True, 0=False
  } else {
    config.EnableReadCache<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ EnableWriteCache --------------")
  list1 <- keyValueToList(configtbl,'EnableWriteCache')
  if( (is.null(list1) || length(list1) == 0) ){
    config.EnableWriteCache<<-1 #1=True, 0=False
  } else {
    config.EnableWriteCache<<- as.numeric(list1[1]) #assume length=1
  }
  
  
  #print("------------ ActiveCacheAgeLimitMinutes --------------")
  list1 <- keyValueToList(configtbl,'ActiveCacheAgeLimitMinutes')
  if( (is.null(list1) || length(list1) == 0) ){
    config.ActiveCacheAgeLimitMinutes<<-300 #5 minutes
  } else {
    config.ActiveCacheAgeLimitMinutes<<- as.numeric(list1[1]) #assume length=1
  }
  
  
  #print("------------ InactiveCacheAgeLimitMinutes --------------")
  list1 <- keyValueToList(configtbl,'InactiveCacheAgeLimitMinutes')
  if( (is.null(list1) || length(list1) == 0) ){
    config.InactiveCacheAgeLimitMinutes<<-20160
  } else {
    config.InactiveCacheAgeLimitMinutes<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ HttpGetTimeoutSeconds --------------")
  list1 <- keyValueToList(configtbl,'HttpGetTimeoutSeconds')
  if( (is.null(list1) || length(list1) == 0) ){
    config.HttpGetTimeoutSeconds<<-10 
  } else {
    config.HttpGetTimeoutSeconds<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ CachePath ----------------")
  list1 <- keyValueToList(configtbl,'CachePath')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE 
    config.CachePath<<-NULL
  } else {
    #I ultimately want a string
    config.CachePath<<- toString(list1[1])  
    config.CachePath<<-paste0(config.SiteSpecificContent,"/",config.CachePath)
  }
  
  
  #print("------------ EnableSpeciesInfoTab --------------")
  list1 <- keyValueToList(configtbl,'EnableSpeciesInfoTab')
  if( (is.null(list1) || length(list1) == 0) ){
    config.EnableSpeciesInfoTab<<-1 #1=True, 0=False
  } else {
    config.EnableSpeciesInfoTab<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ EnableMotusNewsTab --------------")
  list1 <- keyValueToList(configtbl,'EnableMotusNewsTab')
  if( (is.null(list1) || length(list1) == 0) ){
    config.EnableMotusNewsTab<<-1 #1=True, 0=False
  } else {
    config.EnableMotusNewsTab<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ EnableLearnAboutMotusTab --------------")
  list1 <- keyValueToList(configtbl,'EnableLearnAboutMotusTab')
  if( (is.null(list1) || length(list1) == 0) ){
    config.EnableLearnAboutMotusTab<<-1 #1=True, 0=False
  } else {
    config.EnableLearnAboutMotusTab<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ EnableSuspectDetectionFilter  --------------")
  list1 <- keyValueToList(configtbl,'EnableSuspectDetectionFilter')
  if( (is.null(list1) || length(list1) == 0) ){
    config.EnableSuspectDetectionFilter<<-0  # 0=FALSE or 1=TRUE
  } else {
    config.EnableSuspectDetectionFilter<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ VelocitySuspectMetersPerSecond  --------------")
  list1 <- keyValueToList(configtbl,'VelocitySuspectMetersPerSecond')
  if( (is.null(list1) || length(list1) == 0) ){
    config.VelocitySuspectMetersPerSecond<<-20 
  } else {
    config.VelocitySuspectMetersPerSecond<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ MapIconFlightDurationSeconds  --------------")
  list1 <- keyValueToList(configtbl,'MapIconFlightDurationSeconds')
  if( (is.null(list1) || length(list1) == 0) ){
    config.MapIconFlightDurationSeconds<<-7 
  } else {
    config.MapIconFlightDurationSeconds<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ LogLevel ----------------")
  list1 <- keyValueToList(configtbl,'LogLevel')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE 
    config.LogLevel<<-LOG_LEVEL_WARNING
  } else {
    #I ultimately want a string
    config.LogLevel<<- toString(list1[1])  
  }
  
  #print("------------ ApiKey_1----------------")
  list1 <- keyValueToList(configtbl,'ApiKey_1')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE 
    config.ApiKey_1<<-NULL
  } else {
    #I ultimately want a string
    config.ApiKey_1<<- toString(list1[1])  
  }
  
  #print("------------ ApiKey_2----------------")
  list1 <- keyValueToList(configtbl,'ApiKey_2')
  if( (is.null(list1) || length(list1) == 0) ){
    badCfg<-TRUE 
    config.ApiKey_2<<-NULL
  } else {
    #I ultimately want a string
    config.ApiKey_2<<- toString(list1[1])  
  }
  
  #print("------------ ButtonStyleReceiverSelectors----------------")
  list1 <- keyValueToList(configtbl,'ButtonStyleReceiverSelectors')
  # if missing key default to False
  if( (is.null(list1) || length(list1) == 0) ){
    config.ButtonStyleReceiverSelectors<<-0 #1=True, 0=False
  } else {
    config.ButtonStyleReceiverSelectors<<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ RebuildCacheDelaySeconds  --------------")
  list1 <- keyValueToList(configtbl,'RebuildCacheDelaySeconds')
  if( (is.null(list1) || length(list1) == 0) ){
    config.RebuildCacheDelaySeconds <<- 10
  } else {
    config.RebuildCacheDelaySeconds <<- as.numeric(list1[1]) #assume length=1
  }
  
  #print("------------ RebuildCacheDepth  --------------")
  list1 <- keyValueToList(configtbl,'RebuildCacheDepth')
  if( (is.null(list1) || length(list1) == 0) ){
    config.RebuildCacheDepth <<- 5 
  } else {
    config.RebuildCacheDepth <<- as.numeric(list1[1]) #assume length=1
  }
  
  result=switch(
    config.LogLevel,
    "LOG_LEVEL_DEBUG"=TRUE,
    "LOG_LEVEL_INFO"=TRUE,
    "LOG_LEVEL_WARNING"=TRUE,
    "LOG_LEVEL_ERROR"=TRUE,
    "LOG_LEVEL_FATAL"=TRUE,
    "LOG_LEVEL_NONE"=TRUE,
    FALSE
  )
  if(!result){
    message(paste0("Unrecognized log level in config file:", config.LogLevel))
    badCfg=TRUE
  }
  
  #print("------------ path to translations ----------------")
  config.TranslationsPath<<-paste0( config.SiteSpecificContent,"/data/translations")
  
  # Note this flag started out FALSE, if anything above failed
  # then it would have been set TRUE.
  return(badCfg) 
  
} #end getConfig()


##############################################################################################
#             print global config parameters
###############################################################################################
printConfig <- function() {
  
  TSprint(paste0("SiteSpecificContent:", config.SiteSpecificContent))
  TSprint(paste0("MainLogoFile:", config.MainLogoFile))
  TSprint(paste0("AdminContact",config.AdminContact))
  TSprint(paste0("MainTitleEnglish:",config.MainTitleEnglish))
  TSprint(paste0("MainTitleSpanish:",config.MainTitleSpanish))
  TSprint(paste0("MainTitleFrench:",config.MainTitleFrench))
  
  TSprint(paste0("DefaultLanguage:",config.DefaultLanguage))
  TSprint(paste0("MainLogoHeight:",config.MainLogoHeight))
  #TSprint(paste0("MainLogoTopOffsetPixels:",config.MainLogoTopOffsetPixels))
  
  TSprint(paste0("HomepageEnglish:",config.HomepageEnglish))
  TSprint(paste0("SpeciesPageEnglish:",config.SpeciesPageEnglish))
  TSprint(paste0("NewsPageEnglish:",config.NewsPageEnglish))
  TSprint(paste0("AboutMotusPageEnglish:",config.AboutMotusPageEnglish))
  
  TSprint(paste0("TitlebarTextColor:",config.TitlebarTextColor))
  TSprint(paste0("TitlebarBackgroundColor:",config.TitlebarBackgroundColor))
  TSprint(paste0("TitlebarBackgroundGradientColor:",config.TitlebarBackgroundGradientColor))
  
  TSprint(paste0("NavbarTextColor:",config.NavbarTextColor))
  TSprint(paste0("NavbarBackgroundColor:",config.NavbarBackgroundColor))
  TSprint(paste0("SelectedTabBackgroundColor:",config.SelectedTabBackgroundColor))
  TSprint(paste0("SelectedTabTextColor:",config.SelectedTabTextColor))
  
  TSprint(paste0("BodyPageBackgroundColor:",config.BodyPageBackgroundColor))
  TSprint(paste0("BodyPageTextColor:",config.BodyPageTextColor))
  TSprint(paste0("JumpToButtonColor:",config.JumpToButtonColor))
  TSprint(paste0("AppOpensToMap:",config.AppOpensToMap))
  
  for (i in seq_along(config.ReceiverDeployments)) {
    TSprint( paste0( "ReceiverDeployment ID [",i,"]:",config.ReceiverDeployments[i] ))
    #cat(i, ": ", x[i], "\n")
  }
  
  if ( is.list( config.ReceiverShortNames)) {
    for (i in 1:length(config.ReceiverShortNames)) {
      TSprint( paste0( "ReceiverShortName[",i,"]:",config.ReceiverShortNames[[i]] ))
    }
  }
  
  TSprint(paste0("MovingMarkerIcon:",config.MovingMarkerIcon))
  
  TSprint(paste0("MovingMarkerIconWidth:",config.MovingMarkerIconWidth))
  
  TSprint(paste0("MovingMarkerIconHeight:",config.MovingMarkerIconHeight))
  
  TSprint(paste0("InactivityTimeoutSeconds:",config.InactivityTimeoutSeconds))
  
  TSprint(paste0("CheckMotusIntervalMinutes:",config.CheckMotusIntervalMinutes))
  
  TSprint(paste0("EnableReadCache:",config.EnableReadCache))
  
  TSprint(paste0("EnableWriteCache:",config.EnableWriteCache))
  
  TSprint(paste0("ActiveCacheAgeLimitMinutes:",config.ActiveCacheAgeLimitMinutes))
  
  TSprint(paste0("InactiveCacheAgeLimitMinutes:",config.InactiveCacheAgeLimitMinutes))
  
  TSprint(paste0("RebuildCacheDelaySeconds:",config.RebuildCacheDelaySeconds))
  TSprint(paste0("RebuildCacheDepth:",config.RebuildCacheDepth))
  
  TSprint(paste0("CachePath:", config.CachePath))
  
  TSprint(paste0("LogLevel:", config.LogLevel))
  
  TSprint(paste0("HttpGetTimeoutSeconds:", config.HttpGetTimeoutSeconds))
  
  TSprint(paste0("EnableSpeciesInfoTab:", config.EnableSpeciesInfoTab))
  
  TSprint(paste0("EnableMotusNewsTab:", config.EnableMotusNewsTab))
  TSprint(paste0("MotusNewsStoryCatalog:", config.MotusNewsStoryCatalog))
  
  TSprint(paste0("EnableLearnAboutMotusTab:", config.EnableLearnAboutMotusTab))
  
  TSprint(paste0("EnableSuspectDetectionFilter:",config.EnableSuspectDetectionFilter))
  TSprint(paste0("VelocitySuspectMetersPerSecond:",config.VelocitySuspectMetersPerSecond))
  
  TSprint(paste0("MapIconFlightDurationSeconds:",config.MapIconFlightDurationSeconds))
  
  TSprint(paste0("ApiKey_1:", config.ApiKey_1))
  TSprint(paste0("ApiKey_2:", config.ApiKey_2))
  
  TSprint(paste0("ButtonStyleReceiverSelectors:", config.ButtonStyleReceiverSelectors))
  
  TSprint(paste0("FrameHeight:", config.FrameHeight))
  
  return()
  
} #end printConfig()
