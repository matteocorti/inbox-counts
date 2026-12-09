use framework "Foundation"
use scripting additions

on run
    try
        with timeout of 20 seconds
            tell application "/System/Applications/Mail.app"
                -- Fetch identifiers in one Apple event; never retrieve message bodies.
                set messageIDs to message id of (messages of inbox whose deleted status is false)
            end tell
            return my countUniqueMessages(messageIDs)
        end timeout
    on error number errorNumber
        return "error:" & errorNumber
    end try
end run

on countUniqueMessages(messageIDs)
    set uniqueIDs to current application's NSMutableSet's |set|()
    set unidentifiedCount to 0
    repeat with currentID in messageIDs
        set identifier to contents of currentID
        if identifier is missing value or identifier is "" then
            -- Do not merge unrelated messages which lack a Message-ID header.
            set unidentifiedCount to unidentifiedCount + 1
        else
            uniqueIDs's addObject:(identifier as text)
        end if
    end repeat
    return (uniqueIDs's |count|() as integer) + unidentifiedCount
end countUniqueMessages
