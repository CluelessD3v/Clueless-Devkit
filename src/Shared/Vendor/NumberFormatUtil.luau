--[=[
	NumberFormatUtil
	===============
	Provides utility functions for transforming raw numeric data into human-readable strings.
]=]

local NumberFormatUtil = {}

export type ClockFormat = "HH:MM:SS" | "MM:SS" | "M:SS" | "verbose" | "digital" | "dhms" | "words"


--[=[
	Formats a number or numeric string with comma separators for the integer part.
	Non-numeric input is returned as-is.
	@param value number | string -- The value to format.
	@return string -- The formatted string with commas, or the original if non-numeric.

	Examples:
	- 1000000   -> "1,000,000"
	- -9999.95  -> "-9,999.95"
	- "1234"    -> "1,234"
	- "abc"     -> "abc"
]=]

function NumberFormatUtil.addCommas(value: number | string): string
	local str = tostring(value)
	local prefix, numericPart, decimalPart = str:match("^(%-?)(%d+)(%.?%d*)$")

	if not numericPart then 
		return str
	end

	local formattedInteger = numericPart:reverse():gsub("(%d%d%d)", "%1,"):gsub(",$", ""):reverse()
	return prefix .. formattedInteger .. decimalPart
end

--[=[
	Transforms a number (seconds) into a clock-formatted string.
	@param seconds number -- The total seconds to format.
	@param format ClockFormat? -- The specific format style to use.
	@return string -- The formatted clock string.
	
	Format Examples (given 3661 seconds):
	- "HH:MM:SS" -> "01:01:01"
	- "MM:SS"    -> "61:01"
	- "M:SS"     -> "61:01"
	- "dhms"     -> "00:01:01:01" (or "1d 00:01:01" if > 24h)
	- "words"    -> "1 hours, 1 minutes, 1 seconds"
	- "verbose"  -> "1h 1m 1s"
	- "digital"  -> "1:01:01" (default)
	
]=]
function NumberFormatUtil.toClock(seconds: number, format: ClockFormat?): string
	local d = math.floor(seconds / 86400)
	local h = math.floor((seconds % 86400) / 3600)
	local m = math.floor((seconds % 3600) / 60)
	local s = math.floor(seconds % 60)

	if format == "HH:MM:SS" then
		return string.format("%02d:%02d:%02d", h + (d * 24), m, s)

	elseif format == "MM:SS" then
		local totalMins = math.floor(seconds / 60)
		return string.format("%02d:%02d", totalMins, s)

	elseif format == "M:SS" then
		local totalMins = math.floor(seconds / 60)
		return string.format("%d:%02d", totalMins, s)

	elseif format == "dhms" then
		if d > 0 then
			return string.format("%dd %02d:%02d:%02d", d, h, m, s)
		end
		return string.format("%02d:%02d:%02d", h, m, s)

	elseif format == "words" then
		local parts = {}
		if d > 0 then table.insert(parts, d .. " days") end
		if h > 0 then table.insert(parts, h .. " hours") end
		if m > 0 then table.insert(parts, m .. " minutes") end
		if s > 0 or #parts == 0 then table.insert(parts, s .. " seconds") end
		return table.concat(parts, ", ")

	elseif format == "verbose" then
		if d > 0 then return string.format("%dd %dh %dm", d, h, m) end
		if h > 0 then return string.format("%dh %dm %ds", h, m, s) end
		if m > 0 then return string.format("%dm %ds", m, s) end
		return string.format("%ds", s)

	else -- 'digital' or default
		if h > 0 or d > 0 then
			return string.format("%d:%02d:%02d", h + (d * 24), m, s)
		end
		return string.format("%d:%02d", m, s)
	end
end

return NumberFormatUtil