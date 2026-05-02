--!strict

export type TypewriterParams = {
	baseDelay: number?,
	delayedTokens: { [string]: number }?,
	onKeyStroke: ((token: string, visibleText: string, isDelayedToken: boolean) -> ())?,
	onTag: ((tagInner: string) -> ())?,
}

local DEFAULT_BASE_DELAY = 0.025
local MAX_TAG_LOOKAHEAD = 128

local function noop() end

local function trim(s: string): string
	return (s:match("^%s*(.-)%s*$") or s)
end

local function buildTokenMap(tokens: { [string]: number }?): ({ [string]: number }, number)
	local lowercaseMap: { [string]: number } = {}
	local maxLength = 0
	if tokens then
		for token, value in tokens do
			local lower = string.lower(token)
			lowercaseMap[lower] = value
			maxLength = math.max(maxLength, #lower)
		end
	end
	return lowercaseMap, maxLength
end

local function isCommentOpenerAt(s: string, i: number): boolean
	return i + 3 <= #s and s:sub(i, i + 3) == "<!--"
end

local function tryConsumeComment(s: string, i: number): (number?, string?)
	local closeStart = string.find(s, "-->", i + 4, true)
	if not closeStart then
		return nil, nil
	end
	local inner = s:sub(i + 4, closeStart - 1)
	return closeStart + 3, inner
end

local function tryConsumeRichTextTag(s: string, i: number): number?
	local maxJ = math.min(#s, i + MAX_TAG_LOOKAHEAD)
	for j = i + 1, maxJ do
		if s:sub(j, j) == ">" then
			return j + 1
		end
	end
	return nil
end

local function matchTokenAt(
	textLower: string,
	i: number,
	tokenMap: { [string]: number },
	maxLen: number
): (number?, number?)
	if maxLen == 0 then
		return nil, nil
	end

	local remaining = #textLower - i + 1
	local look = math.min(remaining, maxLen)

	for L = look, 1, -1 do
		local slice = textLower:sub(i, i + L - 1)
		local value = tokenMap[slice]
		if value ~= nil then
			return L, value
		end
	end

	return nil, nil
end

local Typewriter = {
	prefabs = {
		delayedTokens = {
			["..."] = 1.2, [".."] = 1.2, ["!!"] = 0.65, ["!!!"] = 1.2,
			["."] = 0.65, [","] = 0.25, ["?"] = 0.65, ["?!"] = 0.65, ["!"] = 0.65,
			[":"] = 0.65, [";"] = 0.65, ["..?"] = 1.2, ["..!"] = 1.2,
			["Mr."] = 0, ["Ms."] = 0, ["Mrs."] = 0, ["Mx."] = 0,
			["Dr."] = 0, ["Sr."] = 0, ["Jr."] = 0,	
		} :: { [string]: number },
	}
}

--[[
	Typewriter.play
	==============

	Synchronously typewrites `rawText`, yielding between characters.

	Rich text tags:
	- Any `<...>` is skipped (not added to visible text).

	Comment tags:
	- Any `<!-- ... -->` is not shown, and `onTag(trim(inner))` is called.

	Delayed tokens:
	- If `delayedTokens` contains a string match at the cursor (case-insensitive),
	  the token is typed normally, then an additional delay is applied.

	Params:
	- rawText         `string`
	- params          `TypewriterParams?`

	Returns:
	- nil
]]
function Typewriter.play(rawText: string, params: TypewriterParams?)
	local p = (params or {}) :: TypewriterParams

	local baseDelay = p.baseDelay or DEFAULT_BASE_DELAY
	local onKeyStroke = p.onKeyStroke or noop
	local onTag = p.onTag or noop
	local delayMapLower, maxDelayLen = buildTokenMap(p.delayedTokens)

	local rawLower = string.lower(rawText)
	local visible = ""
	local cursor = 1

	local function stepChar(char: string, isDelayedToken: boolean)
		visible ..= char
		onKeyStroke(char, visible, isDelayedToken)
	end

	while cursor <= #rawText do
		local char = rawText:sub(cursor, cursor)

		-- Comment tag <!-- ... -->
		if char == "<" and isCommentOpenerAt(rawText, cursor) then
			local afterIdx, inner = tryConsumeComment(rawText, cursor)
			if afterIdx then
				onTag(trim(inner :: string))
				cursor = afterIdx :: number
				continue
			end
		end

		-- Rich-text tag <...> (skip from visible)
		if char == "<" then
			local nextIdx = tryConsumeRichTextTag(rawText, cursor)
			if nextIdx then
				cursor = nextIdx
				continue
			end
		end

		-- Delayed token handling
		local delayLen, extraDelay = matchTokenAt(rawLower, cursor, delayMapLower, maxDelayLen)
		if delayLen and delayLen > 0 then
			for k = 0, delayLen - 1 do
				local c = rawText:sub(cursor + k, cursor + k)
				stepChar(c, true)

				if k < delayLen - 1 and baseDelay > 0 then
					task.wait(baseDelay)
				end
			end

			cursor += delayLen

			if extraDelay and extraDelay > 0 then
				task.wait(extraDelay)
			end

			continue
		end

		-- Normal character
		stepChar(char, false)
		cursor += 1

		if baseDelay > 0 then
			task.wait(baseDelay)
		end
	end
end

return Typewriter
