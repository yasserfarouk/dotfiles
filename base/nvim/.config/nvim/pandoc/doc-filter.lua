-- Pandoc Lua filter shared by the markdown and rst pipelines in nvim
-- (lua/plugins/markdown.lua), run before mermaid.lua:
--   * admonitions — rst `.. note::` etc., markdown `::: note` fenced divs and
--     GitHub alerts (`> [!NOTE]`) — become NEC-coloured boxes (`necadmon`,
--     defined in nec.tex) in LaTeX, and a bold title line elsewhere;
--     skipped when the document configures pandoc-latex-admonition itself
--   * Sphinx-only rst that pandoc does not know: `:ref:`/`:doc:`/`:term:`
--     roles become their text, other roles inline code, `toctree` is dropped
--   * code blocks without a language get the same box as highlighted code

local is_latex = FORMAT:match("latex") ~= nil or FORMAT:match("beamer") ~= nil
local use_admonitions = true

-- kind → { colour (nec.tex), default title }
local KINDS = {
	note = { "NECBrightBlue", "Note" },
	info = { "NECBrightBlue", "Info" },
	tip = { "NECTealDark", "Tip" },
	hint = { "NECTealDark", "Hint" },
	important = { "NECBlue", "Important" },
	warning = { "NECOrange", "Warning" },
	caution = { "NECOrange", "Caution" },
	attention = { "NECOrange", "Attention" },
	todo = { "NECOrange", "To do" },
	danger = { "NECMagenta", "Danger" },
	error = { "NECMagenta", "Error" },
	seealso = { "NECGrayText", "See also" },
	admonition = { "NECBlue", "" },
}

local function latex(inlines)
	return pandoc.write(pandoc.Pandoc({ pandoc.Plain(inlines) }), "latex")
end

local function admonition(div, kind)
	local spec = KINDS[kind]
	local content = div.content
	local title
	-- rst: the first child is Div.title holding the title
	local first = content[1]
	if first and first.t == "Div" and first.classes:includes("title") then
		title = pandoc.utils.blocks_to_inlines(first.content)
		content = pandoc.List({ table.unpack(content, 2) })
	elseif div.attributes.title then
		title = pandoc.Inlines(div.attributes.title)
	else
		title = pandoc.Inlines(spec[2])
	end
	if is_latex then
		local out = pandoc.List({
			pandoc.RawBlock("latex", "\\begin{necadmon}{" .. spec[1] .. "}{" .. latex(title) .. "}"),
		})
		out:extend(content)
		out:insert(pandoc.RawBlock("latex", "\\end{necadmon}"))
		return out
	end
	local out = pandoc.List({ pandoc.Para({ pandoc.Strong(title) }) })
	out:extend(content)
	div.content = out
	return div
end

local function Div(div)
	if div.classes:includes("toctree") then
		return {}
	end
	if not use_admonitions then
		return nil
	end
	for _, c in ipairs(div.classes) do
		if KINDS[c] then
			return admonition(div, c)
		end
	end
end

-- GitHub alerts: > [!NOTE] … → a note Div
local function BlockQuote(bq)
	local first = bq.content[1]
	if not (first and first.t == "Para" and first.content[1] and first.content[1].t == "Str") then
		return nil
	end
	local kind = first.content[1].text:match("^%[!(%a+)%]$")
	if not kind or not KINDS[kind:lower()] then
		return nil
	end
	local inl = first.content:clone()
	inl:remove(1)
	while inl[1] and (inl[1].t == "SoftBreak" or inl[1].t == "Space" or inl[1].t == "LineBreak") do
		inl:remove(1)
	end
	local blocks = pandoc.List({})
	if #inl > 0 then
		blocks:insert(pandoc.Para(inl))
	end
	blocks:extend({ table.unpack(bq.content, 2) })
	-- the Div pass that follows turns it into a box
	return pandoc.Div(blocks, pandoc.Attr("", { kind:lower() }))
end

-- Sphinx roles (pandoc reads them as Code with class interpreted-text)
local TEXT_ROLES = { ref = true, doc = true, term = true, numref = true, any = true, download = true, abbr = true }

local function Code(code)
	if not code.classes:includes("interpreted-text") then
		return nil
	end
	local role = (code.attributes.role or ""):gsub("^.*:", "")
	local text = code.text
	local shown = text:match("^(.-)%s*<.->$") -- "Text <target>"
	if shown and shown ~= "" then
		text = shown
	end
	if role == "abbr" then
		text = text:gsub("%s*%b()$", "")
	end
	if TEXT_ROLES[role] then
		return pandoc.Str(text)
	end
	text = text:gsub("^[~!]", "")
	if code.text:match("^~") then
		text = text:match("([^%.]+)$") or text
	end
	return pandoc.Code(text)
end

local function CodeBlock(cb)
	if is_latex and #cb.classes == 0 then
		return {
			pandoc.RawBlock("latex", "\\begin{Shaded}"),
			cb,
			pandoc.RawBlock("latex", "\\end{Shaded}"),
		}
	end
end

-- Tables without column widths (pipe / simple tables) are laid out by LaTeX
-- at their natural width and run off the page when cells are long: give
-- such tables widths proportional to their longest cell so the text wraps.
local LINE_CHARS = 90

local function Table(tbl)
	local n = #tbl.colspecs
	for _, cs in ipairs(tbl.colspecs) do
		if cs[2] ~= pandoc.ColWidthDefault and cs[2] ~= nil and cs[2] ~= 0 then
			return nil
		end
	end
	local longest = {}
	for i = 1, n do
		longest[i] = 3
	end
	local function scan(rows)
		for _, row in ipairs(rows) do
			for i, cell in ipairs(row.cells) do
				if i <= n then
					longest[i] = math.max(longest[i], #pandoc.utils.stringify(cell.contents))
				end
			end
		end
	end
	scan(tbl.head.rows)
	for _, body in ipairs(tbl.bodies) do
		scan(body.body)
	end
	local total = 0
	for i = 1, n do
		longest[i] = math.min(longest[i], 60)
		total = total + longest[i]
	end
	if total + 3 * n <= LINE_CHARS then
		return nil
	end
	for i = 1, n do
		tbl.colspecs[i] = { tbl.colspecs[i][1], longest[i] / total }
	end
	return tbl
end

return {
	{
		Meta = function(meta)
			if meta["pandoc-latex-admonition"] then
				use_admonitions = false
			end
		end,
	},
	{ BlockQuote = BlockQuote },
	{ Div = Div, Code = Code, CodeBlock = CodeBlock, Table = Table },
}
