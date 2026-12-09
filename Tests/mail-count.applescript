on run arguments
    set counter to load script (POSIX file (item 1 of arguments))
    set identifiers to {}
    repeat with n from 1 to 66
        set end of identifiers to "message-" & n
    end repeat
    repeat with n from 1 to 10
        set end of identifiers to "message-" & n
    end repeat
    if (count identifiers) is not 76 then error "Invalid regression fixture"
    if counter's countUniqueMessages(identifiers) is not 66 then error "Duplicate inbox copies must count once"
    if counter's countUniqueMessages({}) is not 0 then error "Empty inbox must count zero"
    if counter's countUniqueMessages({"one"}) is not 1 then error "Single message must count once"
    if counter's countUniqueMessages({"one", "one", missing value, ""}) is not 3 then error "Missing identifiers must count individually"
    if counter's countUniqueMessages({"Case", "case"}) is not 2 then error "Distinct identifiers must remain distinct"
    return "Passed Apple Mail counting regression: 76 records -> 66 messages, plus empty, single, missing, and case-sensitive identifiers."
end run
