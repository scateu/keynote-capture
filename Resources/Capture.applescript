-- Dynamic bundle ID supports both Keynote editions. Raw four-character terms are
-- from Keynote.sdef, so compiling the helper does not require Keynote installed.
-- sitw/sith = width/height; KnSd/KnMs = slide/slide layout; smas = base layout;
-- Ktsh/Kbsh = title/body showing; fmti = iWork item; shtx = text item; pDTx = object text;
-- sipo = position; ptsz = font size; ksnt = presenter notes; KSdN = slide number.

on probe()
    return "ready"
end probe

on deckinfo(targetID)
    with timeout of 15 seconds
        tell application id targetID
            if not (exists front document) then return {}
            tell front document to return {its id, its name, its «class sitw», its «class sith»}
        end tell
    end timeout
end deckinfo

on appendcapture(targetID, deckID, captureKind, payload, fullNotes, leftEdge, topEdge, itemWidth, itemHeight, pointSize, fontName, timestampSpec)
    if captureKind = "image" then set imageSource to (POSIX file payload) as alias
    set freshSlide to missing value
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
                set freshSlide to make new «class KnSd» at end of «class KnSd» of targetDeck with properties {«class smas»:blankLayout}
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
                    set textBox to my maketextbox(targetID, freshSlide, payload, itemWidth, pointSize, fontName)
                    set «class sipo» of textBox to {leftEdge, topEdge}
                    if fullNotes is not "" then
                        set captureStep to "Set presenter notes"
                        set «class ksnt» of freshSlide to fullNotes
                    end if
                end if
                if timestampSpec is not {} then
                    set captureStep to "Insert timestamp"
                    set {stampText, stampWidth, stampSize, marginRight, marginBottom} to timestampSpec
                    set stampBox to my maketextbox(targetID, freshSlide, stampText, stampWidth, stampSize, fontName)
                    set stampX to («class sitw» of targetDeck) - («class sitw» of stampBox) - marginRight
                    set stampY to («class sith» of targetDeck) - («class sith» of stampBox) - marginBottom
                    set «class sipo» of stampBox to {stampX, stampY}
                end if
                return «class KSdN» of freshSlide
            on error messageText number errorCode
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
        set «class pDTx» of textBox to boxText
        set «class sitw» of textBox to boxWidth
        set font of «class pDTx» of textBox to fontName
        set «class ptsz» of «class pDTx» of textBox to boxSize
        return textBox
    end tell
end maketextbox
