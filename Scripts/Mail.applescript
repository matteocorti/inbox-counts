try
    with timeout of 20 seconds
        tell application "/System/Applications/Mail.app" to return count messages of inbox
    end timeout
on error number errorNumber
    return "error:" & errorNumber
end try
