--!strict
--[[
    RichText (Shared)
    =================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/11

    RichText formats part of a string for a Roblox text label, button, or
    text box. Use color() or bold() for a single change, or format() to
    apply several styles to the same text.

    Say we want the price to stand out without coloring the entire sentence:

        const RichText = Devkit.RichText
        const price = RichText.format("500", { color = "#FFBC40", bold = true })
        label.RichText = true
        label.Text = `You need {price} coins.`

    You can nest formatted strings. If a player types "<b>", use escape()
    on their text before formatting it so the tag shows up literally.
]]

type Color = Color3 | string

export type MarkParams = {
	color: Color?,
	transparency: number?,
}

export type StrokeParams = MarkParams & {
	thickness: number?,
	joins: ("round" | "bevel" | "miter")?,
	sizing: ("fixed" | "scaled")?,
}

export type RichTextParams = {
	color: Color?,
	size: number?,
	font: (Enum.Font | string)?,
	family: string?,
	weight: (Enum.FontWeight | number | string)?,
	transparency: number?,
	stroke: (StrokeParams | boolean)?,
	mark: (MarkParams | boolean)?,
	bold: boolean?,
	italic: boolean?,
	underline: boolean?,
	strike: boolean?,
	uppercase: boolean?,
	smallCaps: boolean?,
}

const RichText = { lineBreak = "<br/>" }

const ESCAPES = { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;", ['"'] = "&quot;", ["'"] = "&apos;" }
const ENTITIES: { [string]: string } = {}
for character, entity in ESCAPES do
	ENTITIES[entity] = character
end

const TAGS: { [string]: boolean } = {
	font = true, stroke = true, mark = true, b = true, i = true, u = true, s = true,
	uppercase = true, uc = true, smallcaps = true, sc = true,
}

--[=[
	@private

	colorValue
	==========

	Font, stroke, and mark all accept the same color formats. ToHex()
	leaves off the leading # that the markup needs.
]=]
const function colorValue(color: Color): string
	if typeof(color) == "Color3" then
		return `#{color:ToHex()}`
	end

	const hex = color:match("^#?(%x%x%x%x%x%x)$")
	if hex then
		return `#{hex}`
	end

	const r, g, b = color:match("^rgb%(%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)%s*%)$")
	const red, green, blue = tonumber(r), tonumber(g), tonumber(b)
	assert(red and green and blue and red <= 255 and green <= 255 and blue <= 255,
		"[RichText] Expected a Color3, #RRGGBB, or rgb(r,g,b) with channels from 0 to 255")
	return `rgb({red},{green},{blue})`
end

--[=[
	@private

	paint
	=====

	Keep fractional transparency intact. Rounding 0.25 to one decimal
	place changes how the text, highlight, or outline looks.
]=]
const function paint(params: MarkParams): string
	local attributes = ""
	if params.color then
		attributes = ` color="{colorValue(params.color)}"`
	end
	if params.transparency then
		assert(params.transparency >= 0 and params.transparency <= 1, "[RichText] Transparency must be between 0 and 1")
		attributes ..= ` transparency="{params.transparency}"`
	end
	return attributes
end

--[=[
	escape
	======

	Escape plain text before mixing it with markup. Escaping the whole
	formatted string would also turn your own tags into literal text.
]=]
function RichText.escape(text: string): string
	return (text:gsub("[&<>\"']", ESCAPES))
end

--[=[
	strip
	=====

	Remove Roblox formatting and comments, turn line breaks into newlines,
	and decode escape forms once. Escaped tags stay visible. This returns
	the original letters, even inside uppercase and small caps tags.
]=]
function RichText.strip(text: string): string
	text = text:gsub("<!%-%-.-%-%->", "")
	text = text:gsub("<br%s*/>", "\n")
	text = text:gsub("</?%a+[^<>]*>", function(tag: string)
		const name = tag:match("^</?(%a+)[%s>]")
		return if name and TAGS[name] then "" else tag
	end)
	return (text:gsub("&%a+;", ENTITIES))
end

--[=[
	color
	=====

	Use a Color3, a six-digit hex string with or without #, or an RGB
	string such as `rgb(255,120,0)`. Stroke and mark accept the same colors.
]=]
function RichText.color(text: string, color: Color): string
	return `<font color="{colorValue(color)}">{text}</font>`
end

function RichText.bold(text: string): string
	return `<b>{text}</b>`
end

function RichText.italic(text: string): string
	return `<i>{text}</i>`
end

function RichText.underline(text: string): string
	return `<u>{text}</u>`
end

function RichText.strike(text: string): string
	return `<s>{text}</s>`
end

function RichText.uppercase(text: string): string
	return `<uppercase>{text}</uppercase>`
end

function RichText.smallCaps(text: string): string
	return `<smallcaps>{text}</smallcaps>`
end

--[=[
	comment
	=======

	Insert a hidden note or a cue for Typewriter's onTag callback.
]=]
function RichText.comment(text: string): string
	assert(not text:find("-->", 1, true), "[RichText.comment] A comment cannot contain -->")
	return `<!--{text}-->`
end

--[=[
	mark
	====

	Highlight the background of a word. Omit the second argument to use
	the default highlight.
]=]
function RichText.mark(text: string, params: MarkParams?): string
	const attributes = if params then paint(params) else ""
	return `<mark{attributes}>{text}</mark>`
end

--[=[
	stroke
	======

	Outline the text. Thickness can be fractional. Use `sizing = "scaled"`
	to scale the outline with the text.
]=]
function RichText.stroke(text: string, params: StrokeParams?): string
	if not params then
		return `<stroke>{text}</stroke>`
	end

	local attributes = paint(params)
	if params.thickness then
		assert(params.thickness >= 0, "[RichText.stroke] Thickness cannot be negative")
		attributes ..= ` thickness="{params.thickness}"`
	end
	if params.joins then
		attributes ..= ` joins="{params.joins}"`
	end
	if params.sizing then
		attributes ..= ` sizing="{params.sizing}"`
	end
	return `<stroke{attributes}>{text}</stroke>`
end

--[=[
	format
	======

	Apply several styles to the same string. Use `font` for a face name
	or Enum.Font, or `family` for a font asset URI. Pass true for a default
	stroke or mark, or supply a table to customize it.

	Font attributes share one tag. Text you already formatted stays intact.
]=]
function RichText.format(text: string, params: RichTextParams?): string
	if not params then
		return text
	end

	if params.bold then text = RichText.bold(text) end
	if params.italic then text = RichText.italic(text) end
	if params.underline then text = RichText.underline(text) end
	if params.strike then text = RichText.strike(text) end
	if params.uppercase then text = RichText.uppercase(text) end
	if params.smallCaps then text = RichText.smallCaps(text) end
	if params.mark then
		text = RichText.mark(text, if params.mark == true then nil else params.mark)
	end
	if params.stroke then
		text = RichText.stroke(text, if params.stroke == true then nil else params.stroke)
	end

	local font = paint(params)
	if params.size then
		assert(params.size > 0 and params.size % 1 == 0, "[RichText.format] Size must be a positive integer")
		font ..= ` size="{params.size}"`
	end
	if params.font then
		assert(not params.family, "[RichText.format] Choose either a font face or a family")
		const face = if type(params.font) == "string" then params.font else params.font.Name
		font ..= ` face="{RichText.escape(face)}"`
	elseif params.family then
		font ..= ` family="{RichText.escape(params.family)}"`
	end
	if params.weight then
		const weight = params.weight
		const value = if typeof(weight) == "EnumItem" then weight.Name else tostring(weight)
		const numeric = tonumber(value)
		if numeric then
			assert(numeric >= 100 and numeric <= 900 and numeric % 100 == 0,
				"[RichText.format] Font weight must be a multiple of 100 from 100 to 900")
			font ..= ` weight="{numeric}"`
		else
			font ..= ` weight="{RichText.escape(value)}"`
		end
	end
	return if font == "" then text else `<font{font}>{text}</font>`
end

return RichText
