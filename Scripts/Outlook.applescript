try
    with timeout of 20 seconds
        tell application "/Applications/Microsoft Outlook.app"
            set inboxFolder to get inbox
            if inboxFolder is missing value then return "no-inbox"
            return count messages of inboxFolder
        end tell
    end timeout
on error number errorNumber
    return "error:" & errorNumber
end try
