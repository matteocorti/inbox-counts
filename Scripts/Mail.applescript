try
    with timeout of 20 seconds
        tell application "/System/Applications/Mail.app"
            -- IMAP records marked deleted can remain in the scripting collection.
            return count (messages of inbox whose deleted status is false)
        end tell
    end timeout
on error number errorNumber
    return "error:" & errorNumber
end try
