-- Dynamic bundle ID supports both Keynote editions. Raw four-character terms are
-- from Keynote.sdef, so compiling the helper does not require Keynote installed.
-- sitw/sith = width/height; KnSd/KnMs = slide/slide layout; smas = base layout;
-- Ktsh/Kbsh = title/body showing; fmti = iWork item; shtx = text item; pDTx = object text;
-- sipo = position; ptsz = font size; ksnt = presenter notes; KSdN = slide number.

on probe()
    return "ready"
end probe

on deckinfo(targetID, pinnedID)
    with timeout of 15 seconds
        tell application id targetID
            if pinnedID is "" then
                if not (exists front document) then return {}
                tell front document to return {its id, its name, its «class sitw», its «class sith»}
            end if
            -- Keynote can throw when assigning a non-existent document-by-ID
            -- specifier rather than returning false to a later exists check.
            repeat with targetDeck in documents
                if (id of targetDeck) is pinnedID then
                    tell targetDeck to return {its id, its name, its «class sitw», its «class sith»}
                end if
            end repeat
            return {}
        end tell
    end timeout
end deckinfo

on destinations(targetID)
    with timeout of 3 seconds
        tell application id targetID
            set rows to {}
            repeat with targetDeck in documents
                set deckPath to ""
                try
                    set deckFile to file of targetDeck
                    if deckFile is not missing value then set deckPath to POSIX path of deckFile
                end try
                set end of rows to {id of targetDeck, name of targetDeck, deckPath}
            end repeat
            return rows
        end tell
    end timeout
end destinations

on appendcapture(targetID, deckID, captureKind, payload, leftEdge, topEdge, itemWidth, itemHeight, pointSize, fontName, timestampSpec, formattingSpec)
    if captureKind = "image" then
        set imageSource to (POSIX file payload) as alias
    else
        set {styledPath, preserveStyles, defaultColorRanges} to formattingSpec
        set styledFile to (POSIX file styledPath) as alias
    end if
    set freshSlide to missing value
    set scratchID to missing value
    with timeout of 15 seconds
        tell application id targetID
            set captureStep to "Find presentation"
            try
                set targetDeck to document id deckID
                if not (exists targetDeck) then error "The presentation was closed before the capture finished." number -10001
                set captureStep to "Find slide layout"
                set blankLayout to my emptylayout(targetID, targetDeck)
                if blankLayout is missing value then error "This presentation has no blank slide layout. Add an empty layout in Keynote and try again." number -10002
                set captureStep to "Create slide"
                if captureKind = "image" then
                    set freshSlide to make new «class KnSd» at end of «class KnSd» of targetDeck with properties {«class smas»:blankLayout}
                else
                    set captureStep to "Import the text format"
                    set scratchDeck to open styledFile
                    set importedID to id of scratchDeck
                    if importedID is deckID then error "Keynote did not open a separate document for the text format."
                    set scratchID to importedID
                    set sourceSlide to «class KnSd» 1 of scratchDeck
                    -- Identify the moved slide without replacing its styled text.
                    set transferMarker to "Keynote Capture styled slide " & scratchID
                    set «class ksnt» of sourceSlide to transferMarker
                    set expectedSlideIndex to (count «class KnSd» of targetDeck) + 1
                    set captureStep to "Append the formatted slide"
                    move sourceSlide to after last «class KnSd» of targetDeck
                    set candidateSlide to «class KnSd» expectedSlideIndex of targetDeck
                    if not (exists candidateSlide) then error "Keynote did not append the formatted slide."
                    if («class ksnt» of candidateSlide as text) is not transferMarker then error "Couldn’t confirm the imported slide. Check the end of the presentation before retrying."
                    set freshSlide to candidateSlide
                    set «class ksnt» of freshSlide to ""
                    close document id scratchID saving no
                    set scratchID to missing value
                end if
                set «class smas» of freshSlide to blankLayout
                set «class Ktsh» of freshSlide to false
                set «class Kbsh» of freshSlide to false
                if captureKind = "image" then
                    set captureStep to "Insert image"
                    tell freshSlide to set imageItem to make new «class imag» with properties {file:imageSource}
                    set captureStep to "Size and position image"
                    set «class sitw» of imageItem to itemWidth
                    set «class sith» of imageItem to itemHeight
                    set «class sipo» of imageItem to {leftEdge, topEdge}
                else
                    set captureStep to "Insert text"
                    set textBox to first «class fmti» of freshSlide
                    if preserveStyles then
                        set «class sitw» of textBox to itemWidth
                    else
                        my formattextbox(targetID, textBox, payload, itemWidth, pointSize, fontName)
                    end if
                    considering case, white space, punctuation and hyphens
                        if («class pDTx» of textBox as text) is not payload then error "Keynote did not retain the full captured text."
                    end considering
                    -- Use the destination theme's foreground for uncolored text,
                    -- without overwriting explicitly imported sRGB colors.
                    if not preserveStyles or defaultColorRanges is not {} then
                        tell freshSlide to set colorSample to make new «class shtx»
                        set «class pDTx» of colorSample to "Sample"
                        set themeColor to color of «class pDTx» of colorSample
                        if preserveStyles then
                            repeat with span in defaultColorRanges
                                set {firstCharacter, lastCharacter} to contents of span
                                set color of («class cha » firstCharacter thru lastCharacter of «class pDTx» of textBox) to themeColor
                            end repeat
                        else
                            set color of «class pDTx» of textBox to themeColor
                        end if
                        delete colorSample
                    end if
                    set «class sipo» of textBox to {leftEdge, topEdge}
                end if
                if timestampSpec is not {} then
                    set captureStep to "Insert timestamp"
                    set {stampText, stampWidth, stampSize, marginRight, marginBottom, stampFont} to timestampSpec
                    set stampBox to my maketextbox(targetID, freshSlide, stampText, stampWidth, stampSize, stampFont)
                    set stampX to («class sitw» of targetDeck) - («class sitw» of stampBox) - marginRight
                    set stampY to («class sith» of targetDeck) - («class sith» of stampBox) - marginBottom
                    set «class sipo» of stampBox to {stampX, stampY}
                    if captureKind is not "image" then
                        -- Normal text uses the full content width above the footer. For text
                        -- that still extends into it, keep the bottom-right timestamp in a
                        -- separate column using Keynote's actual text height after import.
                        set stampGap to stampSize div 2
                        if stampGap < 4 then set stampGap to 4
                        set safeWidth to stampX - leftEdge - stampGap
                        if (topEdge + («class sith» of textBox) > stampY - stampGap) and («class sitw» of textBox > safeWidth) and safeWidth > 0 then
                            set «class sitw» of textBox to safeWidth
                        end if
                    end if
                end if
                return «class KSdN» of freshSlide
            on error messageText number errorCode
                if scratchID is not missing value then
                    try
                        close document id scratchID saving no
                    end try
                end if
                if freshSlide is not missing value then
                    try
                        delete freshSlide
                    on error
                        error "A capture slide may remain in Keynote because it could not be removed. " & messageText number errorCode
                    end try
                end if
                error captureStep & ": " & messageText number errorCode
            end try
        end tell
    end timeout
end appendcapture

on emptylayout(targetID, targetDeck)
    tell application id targetID
        -- Layout names are localized and editable. Inspect the layout's contents
        -- instead of assuming "Blank" or settling for a layout with hidden objects.
        set allLayouts to every «class KnMs» of targetDeck
        repeat with layoutIndex from (count allLayouts) to 1 by -1
            set candidateLayout to item layoutIndex of allLayouts
            if («class Ktsh» of candidateLayout is false) and («class Kbsh» of candidateLayout is false) and ((count «class fmti» of candidateLayout) is 0) then return candidateLayout
        end repeat
        return missing value
    end tell
end emptylayout

on maketextbox(targetID, targetSlide, boxText, boxWidth, boxSize, fontName)
    tell application id targetID
        tell targetSlide to set textBox to make new «class shtx»
    end tell
    my formattextbox(targetID, textBox, boxText, boxWidth, boxSize, fontName)
    return textBox
end maketextbox

on formattextbox(targetID, textBox, boxText, boxWidth, boxSize, fontName)
    tell application id targetID
        set «class pDTx» of textBox to boxText
        set «class sitw» of textBox to boxWidth
        set font of «class pDTx» of textBox to fontName
        set «class ptsz» of «class pDTx» of textBox to boxSize
    end tell
end formattextbox
