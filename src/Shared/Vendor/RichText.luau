--!strict
--[[
	RichText utility for formatting text with Roblox RichText tags w/o losing braincells.
	
	Usage:
		local RichText = require(path.to.RichText)
		
		-- Direct formatting (same as before)
		local formatted = RichText("Hello", { bold = true, color = Color3.new(1, 0, 0) })
		
		-- Using prefabs
		local coinText = RichText("500", RichText.prefabs.coinage)
		
		-- Special compound words
		local logo = RichText.peliCo()
]]

-- =================
-- TYPES
-- =================

export type StrokeTags = {
	color: (Color3 | string)?,
	joins: string?,
	thickness: number?,
	transparency: number?,
}

export type RichTextTags = {
	size: number?,
	font: Enum.Font?,
	bold: true?,
	italic: true?,
	underline: true?,
	strike: true?,
	mark: true?,
	color: Color3?,
	stroke: StrokeTags?,
}

-- =================
-- HELPERS
-- =================

local function colorToRgbString(color: Color3): string
	return string.format("rgb(%d,%d,%d)", 
		math.round(color.R * 255), 
		math.round(color.G * 255), 
		math.round(color.B * 255)
	)
end

local function formatStrokeColor(color: Color3 | string): string
	if typeof(color) == "Color3" then
		return colorToRgbString(color)
	end
	return color
end



-- =================
-- MODULE
-- =================

local RichText = {}

function RichText.new(text: string, tags: RichTextTags?): string
	if not tags then
		return text
	end

	local openTags, closeTags = {}, {}

	if tags.color and typeof(tags.color) == "Color3" then
		table.insert(openTags, string.format('<font color="%s">', colorToRgbString(tags.color)))
		table.insert(closeTags, 1, '</font>')
	end

	if tags.size then
		table.insert(openTags, string.format('<font size="%d">', tags.size))
		table.insert(closeTags, 1, '</font>')
	end

	if tags.font then
		table.insert(openTags, string.format('<font face="%s">', tostring(tags.font)))
		table.insert(closeTags, 1, '</font>')
	end

	if tags.stroke then
		local strokeParts = {}
		if tags.stroke.color then
			table.insert(strokeParts, string.format('color="%s"', formatStrokeColor(tags.stroke.color)))
		end
		if tags.stroke.joins then
			table.insert(strokeParts, string.format('joins="%s"', tags.stroke.joins))
		end
		if tags.stroke.thickness then
			table.insert(strokeParts, string.format('thickness="%d"', tags.stroke.thickness))
		end
		if tags.stroke.transparency then
			table.insert(strokeParts, string.format('transparency="%.1f"', tags.stroke.transparency))
		end
		table.insert(openTags, '<stroke ' .. table.concat(strokeParts, ' ') .. '>')
		table.insert(closeTags, 1, '</stroke>')
	end

	if tags.bold then
		table.insert(openTags, '<b>')
		table.insert(closeTags, 1, '</b>')
	end
	if tags.italic then
		table.insert(openTags, '<i>')
		table.insert(closeTags, 1, '</i>')
	end
	if tags.underline then
		table.insert(openTags, '<u>')
		table.insert(closeTags, 1, '</u>')
	end
	if tags.strike then
		table.insert(openTags, '<s>')
		table.insert(closeTags, 1, '</s>')
	end
	if tags.mark then
		table.insert(openTags, '<mark>')
		table.insert(closeTags, 1, '</mark>')
	end

	return table.concat(openTags) .. text .. table.concat(closeTags)
end

-- =================
-- PREFABS
-- =================

local prefabs: { [string]: RichTextTags } = {
	-- Currency / Services
	coinage = { color = Color3.fromRGB(240, 220, 30), bold = true },
	atm = { color = Color3.fromRGB(255, 180, 181), bold = true },
	moneyOrders = { color = Color3.fromRGB(181, 255, 181), bold = true },
	taxAccounting = { color = Color3.fromRGB(255, 255, 0) },
	bank = { color = Color3.fromRGB(255, 253, 185) },

	-- NPCs / Characters
	henderson = { color = Color3.fromRGB(85, 0, 0) },
	finn = { color = Color3.fromRGB(0, 218, 200) },
	aubrey = { color = Color3.fromRGB(88, 252, 0) },
	wife = { color = Color3.fromRGB(252, 0, 210) },
	carl = { color = Color3.fromRGB(255, 202, 155) },
	goldenMan = { color = Color3.fromRGB(243, 255, 107), bold = true, italic = true },

	-- Locations / Places
	farmstead = { color = Color3.fromRGB(16, 127, 26) },
	ocean = { 
		color = Color3.fromRGB(139, 166, 255),
		stroke = { color = "#1a005d", joins = "miter", thickness = 3, transparency = 0.5 } :: StrokeTags,
	},
	gillAndYounghams = { color = Color3.fromRGB(85, 85, 255) },
	bucks = { color = Color3.fromRGB(170, 85, 0) },
}

RichText.prefabs = prefabs

-- =================
-- COMPOUND WORDS
-- =================

function RichText.peliCo(): string
	return RichText.new("Peli", { color = Color3.fromRGB(218, 255, 213) }) 
		.. RichText.new("Co", { color = Color3.fromRGB(249, 84, 84) })
end

function RichText.peliTastic(): string
	return RichText.new("Peli", { color = Color3.fromRGB(218, 255, 213) }) 
		.. RichText.new("Tastic", { color = Color3.fromRGB(249, 84, 84) })
end

return RichText