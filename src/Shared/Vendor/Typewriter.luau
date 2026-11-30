--[[
    Typewriter (Shared)
    ===================
    Author: Clueless_Dev (1761758398)
    Updated: 29/05/26

    Reveals text one visible character at a time, with optional punctuation
    pauses and light rich-text/comment-token support.
]]

export type TypewriterParams = {
    baseDelay: number?,
    delayedTokens: { [string]: number }?,
    delayLastToken: boolean?,
    onKeyStroke: ((token: string, visibleText: string, isDelayedToken: boolean) -> ())?,
    onTag: ((tagInner: string) -> ())?,
}

const DEFAULT_BASE_DELAY = 0.02
const MAX_TAG_LOOKAHEAD = 128
const TWO_DOTS_TOKEN = `..`
const THREE_DOTS_TOKEN = `...`
const DOT_QUESTION_TOKEN = `..?`
const DOT_EXCLAMATION_TOKEN = `..!`

const function noop() end

const function trim(s: string): string
    return (s:match("^%s*(.-)%s*$") or s)
end

const function buildTokenMap(tokens: { [string]: number }?): ({ [string]: number }, number)
    const lowercaseMap: { [string]: number } = {}
    local maxLength: number = 0

    if tokens then
        for token, value in tokens do
            const lower = string.lower(token)
            lowercaseMap[lower] = value
            maxLength = math.max(maxLength, #lower)
        end
    end

    return lowercaseMap, maxLength
end

const function isCommentOpenerAt(s: string, i: number): boolean
    return i + 3 <= #s and s:sub(i, i + 3) == "<!--"
end

const function tryConsumeComment(s: string, i: number): (number?, string?)
    const closeStart = string.find(s, "-->", i + 4, true)
    if not closeStart then
        return nil, nil
    end

    const inner = s:sub(i + 4, closeStart - 1)
    return closeStart + 3, inner
end

const function tryConsumeRichTextTag(s: string, i: number): number?
    const maxJ = math.min(#s, i + MAX_TAG_LOOKAHEAD)

    for j = i + 1, maxJ do
        if s:sub(j, j) == ">" then
            return j + 1
        end
    end

    return nil
end

const function matchTokenAt(
    textLower: string,
    i: number,
    tokenMap: { [string]: number },
    maxLen: number
): (number?, number?)
    if maxLen == 0 then
        return nil, nil
    end

    const remaining = #textLower - i + 1
    const look = math.min(remaining, maxLen)

    for length = look, 1, -1 do
        const slice = textLower:sub(i, i + length - 1)
        const value = tokenMap[slice]
        if value ~= nil then
            return length, value
        end
    end

    return nil, nil
end

const delayedTokens = {
    [THREE_DOTS_TOKEN] = 1.2,
    [TWO_DOTS_TOKEN] = 1.2,
    ["!!"] = 0.65,
    ["!!!"] = 1.2,
    ["."] = 0.65,
    [","] = 0.25,
    ["?"] = 0.65,
    ["?!"] = 0.65,
    ["!"] = 0.65,
    [":"] = 0.65,
    [";"] = 0.65,
    [DOT_QUESTION_TOKEN] = 1.2,
    [DOT_EXCLAMATION_TOKEN] = 1.2,
    ["Mr."] = 0,
    ["Ms."] = 0,
    ["Mrs."] = 0,
    ["Mx."] = 0,
    ["Dr."] = 0,
    ["Sr."] = 0,
    ["Jr."] = 0,
} :: { [string]: number }

const Typewriter = {
    prefabs = {
        delayedTokens = delayedTokens,
    },
}

--[[
    Typewriter.play
    ===============

    Synchronously typewrites `rawText`, yielding between characters.

    Rich text tags:
    - Any `<...>` is skipped (not added to visible text).

    Comment tags:
    - Any `<!-- ... -->` is not shown, and `onTag(trim(inner))` is called.

    Delayed tokens:
    - If `delayedTokens` contains a string match at the cursor (case-insensitive),
      the token is typed normally, then an additional delay is applied.
    - `delayLastToken` controls whether a delayed token at the end of the string
      still waits after it has visually appeared. Defaults to false so dialogue
      can enter its next state as soon as the final punctuation appears.

    @param rawText : string            -- text to reveal.
    @param params  : TypewriterParams? -- optional timing and callback knobs.
]]
function Typewriter.play(rawText: string, params: TypewriterParams?)
    const resolvedParams = (params or {}) :: TypewriterParams

    const baseDelay = resolvedParams.baseDelay or DEFAULT_BASE_DELAY
    const onKeyStroke = resolvedParams.onKeyStroke or noop
    const onTag = resolvedParams.onTag or noop
    const delayLastToken = resolvedParams.delayLastToken == true
    const delayMapLower, maxDelayLen = buildTokenMap(resolvedParams.delayedTokens)

    const rawLower = string.lower(rawText)
    local visible: string = ""
    local cursor: number = 1

    const function stepChar(char: string, isDelayedToken: boolean)
        visible = `{visible}{char}`
        onKeyStroke(char, visible, isDelayedToken)
    end

    while cursor <= #rawText do
        const char = rawText:sub(cursor, cursor)

        if char == "<" and isCommentOpenerAt(rawText, cursor) then
            const afterIdx, inner = tryConsumeComment(rawText, cursor)
            if afterIdx then
                onTag(trim(inner :: string))
                cursor = afterIdx :: number
                continue
            end
        end

        if char == "<" then
            const nextIdx = tryConsumeRichTextTag(rawText, cursor)
            if nextIdx then
                cursor = nextIdx
                continue
            end
        end

        const delayLen, extraDelay = matchTokenAt(rawLower, cursor, delayMapLower, maxDelayLen)
        if delayLen and delayLen > 0 then
            for offset = 0, delayLen - 1 do
                const tokenCharacter = rawText:sub(cursor + offset, cursor + offset)
                stepChar(tokenCharacter, true)

                if offset < delayLen - 1 and baseDelay > 0 then
                    task.wait(baseDelay)
                end
            end

            cursor += delayLen
            const isLastToken = cursor > #rawText

            if extraDelay and extraDelay > 0 and (delayLastToken or not isLastToken) then
                task.wait(extraDelay)
            end

            continue
        end

        stepChar(char, false)
        cursor += 1

        if baseDelay > 0 then
            task.wait(baseDelay)
        end
    end
end

return Typewriter
