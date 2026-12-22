-- Used only by the opt-in integration test. Never modify or close an existing deck.
on createfixture(targetID)
    tell application id targetID
        set newDeck to make new document
        return {id of newDeck, count «class KnSd» of newDeck, count «class KnMs» of newDeck}
    end tell
end createfixture

on verifyfixture(targetID, fixtureID, initialCount, initialLayoutCount, expectedIdea, expectedTimestamp, expectedWebText)
    tell application id targetID
        set testDeck to document id fixtureID
        if (count «class KnSd» of testDeck) is not initialCount + 4 then return "Unexpected slide count"
        if (count «class KnMs» of testDeck) is not initialLayoutCount then return "Capture changed the presentation’s layouts"
        set textSlide to «class KnSd» (initialCount + 1) of testDeck
        set notesSlide to «class KnSd» (initialCount + 2) of testDeck
        set imageSlide to «class KnSd» (initialCount + 3) of testDeck
        set webSlide to «class KnSd» (initialCount + 4) of testDeck
        repeat with capturedSlide in {textSlide, notesSlide, imageSlide, webSlide}
            set layoutItem to «class smas» of capturedSlide
            if («class Ktsh» of layoutItem is true) or («class Kbsh» of layoutItem is true) or ((count «class fmti» of layoutItem) is not 0) then return "The capture does not use a blank layout: " & (name of layoutItem)
            if («class Ktsh» of capturedSlide is true) or («class Kbsh» of capturedSlide is true) then return "The capture displays a slide placeholder"
        end repeat
        if (count «class fmti» of textSlide) is not 1 then return "The untimestamped slide contains an extra object"
        set textBox to first «class fmti» of textSlide
        if («class pDTx» of textBox as text) is not expectedIdea then return "The text slide does not contain the captured text"
        if (font of «class pDTx» of textBox) does not start with "Menlo" then return "Plain text was not set in Menlo"
        set webBox to first «class fmti» of webSlide
        if («class pDTx» of webBox as text) is not expectedWebText then return "Simplified web text not found"
        if (font of «class pDTx» of webBox) does not start with "Helvetica" then return "Simplified web text did not retain its font"
        if («class ksnt» of notesSlide as text) does not contain "Final sentinel." then return "Missing presenter notes"
        if (count «class imag» of imageSlide) is not 1 then return "Missing image"
        set fittedImage to first «class imag» of imageSlide
        set w to «class sitw» of fittedImage
        set h to «class sith» of fittedImage
        set {x, y} to «class sipo» of fittedImage
        if w > h / 2 + 1 or w < h / 2 - 1 then return "Unexpected image dimensions: " & w & "x" & h
        if x < 1 or y < 1 or x + w ≥ «class sitw» of testDeck or y + h ≥ «class sith» of testDeck then return "Image extends past the slide margins"
        set {deckWidth, deckHeight} to {«class sitw» of testDeck, «class sith» of testDeck}
        set notesStampY to my timestamptop(targetID, notesSlide, expectedTimestamp, deckWidth, deckHeight)
        if notesStampY is 0 then return "Text capture has no timestamp in the bottom-right corner"
        set imageStampY to my timestamptop(targetID, imageSlide, expectedTimestamp, deckWidth, deckHeight)
        if imageStampY is 0 then return "Image capture has no timestamp in the bottom-right corner"
        if y + h > imageStampY then return "The image overlaps the timestamp"
        return "verified"
    end tell
end verifyfixture

on exportfixture(targetID, fixtureID, outputPath)
    set outputFile to POSIX file outputPath
    tell application id targetID
        «event Knstexpo» (document id fixtureID) given «class kfil»:outputFile, «class exft»:«constant KnefKppt»
    end tell
end exportfixture

on timestamptop(targetID, capturedSlide, stampText, deckWidth, deckHeight)
    tell application id targetID
        repeat with box in every «class shtx» of capturedSlide
            if («class pDTx» of box as text) is stampText then
                set {x, y} to «class sipo» of box
                set rightInset to deckWidth - x - («class sitw» of box)
                set bottomInset to deckHeight - y - («class sith» of box)
                if x > deckWidth / 2 and y > deckHeight / 2 and rightInset > 0 and bottomInset > 0 and rightInset < deckWidth / 12 and bottomInset < deckHeight / 12 then return y
            end if
        end repeat
    end tell
    return 0
end timestamptop

on discardfixture(targetID, fixtureID)
    tell application id targetID to close document id fixtureID saving no
end discardfixture
