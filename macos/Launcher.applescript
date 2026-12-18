on launchProject(thePath)
    set launchPath to (POSIX path of (path to home folder)) & ".config/moon-desk/bin/moon"
    do shell script (quoted form of launchPath & " " & quoted form of thePath)
end launchProject

on run
    try
        set targetDir to choose folder with prompt "Open a project in Moon Desk" with invisibles
        my launchProject(POSIX path of targetDir)
    on error number -128
        return
    end try
end run

on open theItems
    if (count of theItems) > 0 then my launchProject(POSIX path of item 1 of theItems)
end open
