local platform = require("yasser.utils.platform")
local job = require("yasser.utils.job")

-- Cross-platform open command for viewing generated files
local function get_open_cmd()
	if platform.is_mac then
		return "open"
	elseif platform.is_windows then
		return "start"
	else
		return "xdg-open"
	end
end

local PANDOC_DIR = "$HOME/.config/nvim/pandoc"
local sq = vim.fn.shellescape

-- The pandoc command for the current markdown or rst file, run in its folder
-- (so images and references.bib resolve). o.to = "pdf" | "docx" | "html";
-- o.toc, o.bib, o.landscape for pdf/docx. PDFs get the NEC look (pandoc/nec.tex);
-- Word files use the NEC Word template (pandoc/nec-word-ref.py: newest
-- ~/templates/NEC/<year>/English/Segoe_A4.dotx; o.plain drops its header/footer);
-- o.to = "necpdf" makes that Word file and turns it into a PDF with LibreOffice
-- (pandoc/docx2pdf.py, which also fills in the table of contents).
-- admonitions, GitHub alerts and Sphinx roles go through pandoc/doc-filter.lua,
-- mermaid diagrams through pandoc/mermaid.lua. rst `.. mermaid::` directives
-- (sphinxcontrib-mermaid) are rewritten to `.. code-block:: mermaid` on the way in.
local function pandoc_cmd(o)
	local name = vim.fn.expand("%:t")
	local out = vim.fn.expand("%:t:r") .. "." .. (o.to == "necpdf" and "pdf" or o.to)
	local args = {}
	local prefix, suffix = "", ""
	if o.to == "docx" or o.to == "necpdf" then
		-- (re)made every time: fast, and follows a newer template
		local ref = vim.fn.stdpath("cache") .. "/nec-word/" .. (o.plain and "ref-plain.docx" or "ref.docx")
		prefix = string.format(
			"python3 %s/nec-word-ref.py %s%s >/dev/null && ",
			PANDOC_DIR, sq(ref), o.plain and " --plain" or ""
		)
		table.insert(args, "--reference-doc=" .. sq(ref))
	end
	if o.to == "necpdf" then
		local tmp = vim.fn.stdpath("cache") .. "/nec-word/" .. vim.fn.expand("%:t:r") .. ".docx"
		suffix = string.format(" && python3 %s/docx2pdf.py %s %s >/dev/null", PANDOC_DIR, sq(tmp), sq(out))
		out, o = tmp, vim.tbl_extend("force", o, { to = "docx" })
	end
	local input
	if vim.bo.filetype == "rst" then
		input = string.format(
			[=[sed -E 's/^([[:space:]]*)\.\. mermaid::[[:space:]]*$/\1.. code-block:: mermaid/' %s | ]=],
			sq(name)
		)
		vim.list_extend(args, { "-f rst" })
	else
		input = ""
		table.insert(args, sq(name))
	end
	vim.list_extend(args, {
		"-s",
		"--resource-path=.",
		"--lua-filter=" .. PANDOC_DIR .. "/doc-filter.lua",
		"--lua-filter=" .. PANDOC_DIR .. "/mermaid.lua",
	})
	-- documents that configure pandoc-latex-admonition themselves keep it
	if vim.fn.search("pandoc-latex-admonition", "nw") > 0 then
		table.insert(args, "--filter pandoc-latex-admonition")
	end
	if o.bib then
		vim.list_extend(args, { "--citeproc", "--bibliography=references.bib" })
	end
	if o.toc then
		vim.list_extend(args, { "--toc", "--toc-depth=2" })
	end
	if o.to == "pdf" then
		vim.list_extend(args, {
			"--pdf-engine=xelatex",
			"--include-in-header=" .. PANDOC_DIR .. "/unicode-fallback.tex",
			"--include-in-header=" .. PANDOC_DIR .. "/nec.tex",
			"-V mainfont=Palatino",
			"-V sansfont='Helvetica Neue'",
			"-V monofont=Menlo",
			"-V monofontoptions=Scale=0.9",
			"-V papersize=a4",
			"-V colorlinks=true",
			"-V linkcolor=NECBlue",
			"-V urlcolor=NECLink",
			"-V citecolor=NECTealDark",
			"-V toccolor=NECNavy",
		})
		if o.landscape then
			vim.list_extend(args, { "-V fontsize=10pt", "-V geometry:margin=1.5cm", "-V geometry:landscape" })
		else
			vim.list_extend(args, { "-V fontsize=11pt", "-V geometry:margin=2.2cm" })
		end
	elseif o.to == "html" then
		table.insert(args, "--metadata pagetitle=" .. sq(vim.fn.expand("%:t:r")))
	end
	local final = suffix ~= "" and vim.fn.expand("%:t:r") .. ".pdf" or out
	return string.format(
		"cd %s && %s%spandoc %s -o %s%s",
		sq(vim.fn.expand("%:p:h")),
		prefix,
		input,
		table.concat(args, " "),
		sq(out),
		suffix
	), final
end

-- Run in the background with statusline feedback; open the result, or show
-- pandoc's output if it fails
local function pandoc_run(o)
	return function()
		local cmd, out = pandoc_cmd(o)
		if o.after then
			cmd = cmd .. " && " .. o.after(sq(out))
		else
			cmd = cmd .. " && " .. get_open_cmd() .. " " .. sq(out)
		end
		job.run(cmd, { show_output = "on_failure" })
	end
end

-- Medium is no longer used; kept for recovery (was <leader>mP):
-- local function publish_medium()
-- 	if platform.is_windows then
-- 		vim.notify("PublishMedium is not supported on Windows", vim.log.levels.WARN)
-- 		return
-- 	end
-- 	pandoc_run({
-- 		to = "html",
-- 		after = function(out)
-- 			return "~/go/bin/md-publisher publish --medium-token `cat $HOME/bin/.medium_token` " .. out
-- 		end,
-- 	})()
-- end

-- Publish to the blog of the personal site (Jekyll, ~/code/sites/yasser or
-- $BLOG_SITE): pandoc/blog-post.py writes _posts/YYYY-MM-DD-<slug>.md (same
-- title again → same post, date kept) and copies images / rendered mermaid
-- diagrams to assets/blog/<slug>/; the post opens in a tab, then a choice:
-- publish (the site's ./deploy.sh, git add -A, commit, push → live in a
-- minute or two), preview locally (./serve.sh, jekyll on :4000), or later.
local BLOG_SITE = vim.env.BLOG_SITE or (vim.env.HOME .. "/code/sites/yasser")
local BLOG_URL = "https://yasserfarouk.github.io"
local blog_server -- { job, url, pending }

local function blog_preview(urlpath)
	if blog_server and blog_server.url then
		vim.ui.open(blog_server.url .. urlpath)
		return
	elseif blog_server then
		blog_server.pending = urlpath
		return
	end
	local s = { pending = urlpath, log = {} }
	blog_server = s
	local function on_output(_, data)
		for _, line in ipairs(data) do
			table.insert(s.log, line)
			local url = not s.url and line:match("Server address: (http://[%w%.:]+)")
			if url then
				s.url = url
				vim.schedule(function()
					vim.ui.open(s.url .. s.pending)
				end)
			end
		end
	end
	s.job = vim.fn.jobstart({ BLOG_SITE .. "/serve.sh" }, {
		cwd = BLOG_SITE,
		on_stdout = on_output,
		on_stderr = on_output,
		on_exit = function(_, code)
			vim.schedule(function()
				if blog_server == s then
					blog_server = nil
				end
				if not s.url then
					vim.notify("blog: jekyll serve exited (" .. code .. ")\n" .. table.concat(s.log, "\n"), vim.log.levels.ERROR)
				end
			end)
		end,
	})
	vim.api.nvim_create_autocmd("VimLeavePre", {
		once = true,
		callback = function()
			pcall(vim.fn.jobstop, s.job)
		end,
	})
	vim.notify("blog: starting jekyll serve …")
end

local function blog_deploy(title, urlpath)
	local cmd = string.format(
		"cd %s && ./deploy.sh && git add -A && git commit -m %s && git push",
		sq(BLOG_SITE),
		sq("blog: " .. title)
	)
	job.run(cmd, {
		show_output = "on_failure",
		on_success = function()
			vim.notify("blog: pushed; live in a minute or two at " .. BLOG_URL .. urlpath)
		end,
	})
	vim.notify("blog: deploying (CV, bibliography, site build, push) …")
end

local function publish_blog()
	if vim.bo.modified then
		vim.cmd("silent write")
	end
	local script = vim.fn.stdpath("config") .. "/pandoc/blog-post.py"
	vim.notify("blog: converting …")
	vim.system({ "python3", script, vim.fn.expand("%:p"), "--site", BLOG_SITE }, { text = true }, function(r)
		vim.schedule(function()
			if r.code ~= 0 then
				vim.notify("blog: conversion failed\n" .. (r.stderr or ""), vim.log.levels.ERROR)
				return
			end
			local post, urlpath, title = r.stdout:match("([^\t]+)\t([^\t]+)\t([^\n]+)")
			vim.cmd("tabedit " .. vim.fn.fnameescape(post))
			local rel = post:sub(#BLOG_SITE + 2)
			local slug = urlpath:match("([^/]+)%.html$")
			local others = 0
			local status = vim.fn.systemlist({ "git", "-C", BLOG_SITE, "status", "--porcelain" })
			for _, line in ipairs(vim.v.shell_error == 0 and status or {}) do
				local path = line:sub(4)
				if path ~= rel and not path:find("assets/blog/" .. slug, 1, true) and not path:find("^assets/blog/?$") then
					others = others + 1
				end
			end
			local msg = "Post written: " .. rel .. "\n\nPublish now? (deploy.sh rebuilds the site, then commit + push)"
			if others > 0 then
				msg = msg .. "\nThe commit will also include " .. others .. " other changed file(s) of the site."
			end
			local choice = vim.fn.confirm(msg, "&Publish (deploy + push)\n&Preview locally\n&Later", 3)
			if choice == 1 then
				blog_deploy(title, urlpath)
			elseif choice == 2 then
				blog_preview(urlpath)
			end
		end)
	end)
end

-- Preview: markdown-preview.nvim for markdown; rst in a Sphinx project
-- (conf.py above it) → live sphinx-autobuild of just this file, other rst → previm
local function preview()
	if vim.bo.filetype == "rst" then
		require("yasser.rst_preview").open({ full = false })
	else
		vim.cmd("MarkdownPreview")
	end
end

local function preview_full()
	if vim.bo.filetype == "rst" then
		require("yasser.rst_preview").open({ full = true })
	else
		vim.cmd("MarkdownPreview")
	end
end

local doc_keys = {
	{ "<leader>mb", pandoc_run({ to = "pdf", toc = true, bib = true }), "compile (references TOC)" },
	{ "<leader>mB", pandoc_run({ to = "pdf", bib = true }), "compile (references no-ToC)" },
	{ "<leader>ml", pandoc_run({ to = "pdf", toc = true, landscape = true }), "compile (landscape)" },
	{ "<leader>mc", pandoc_run({ to = "pdf", toc = true }), "compile (no references TOC)" },
	{ "<leader>mw", pandoc_run({ to = "docx", toc = true }), "word (NEC template)" },
	{ "<leader>mW", pandoc_run({ to = "docx", toc = true, bib = true }), "word (NEC template, references)" },
	{ "<leader>mo", pandoc_run({ to = "docx", toc = true, plain = true }), "word (NEC, no header/footer)" },
	{ "<leader>mn", pandoc_run({ to = "necpdf", toc = true }), "pdf via NEC Word template" },
	{ "<leader>mN", pandoc_run({ to = "necpdf", toc = true, plain = true }), "pdf via NEC Word (no header/footer)" },
	{ "<leader>mh", pandoc_run({ to = "html" }), "compile (html)" },
	{ "<leader>mC", pandoc_run({ to = "pdf" }), "compile (portrait - no contents)" },
	{ "<leader>mL", pandoc_run({ to = "pdf", landscape = true }), "compile (landscape - no contents)" },
	{ "<leader>mP", publish_blog, "publish to the blog (yasserfarouk.github.io)" },
	-- { "<leader>mP", publish_medium, "publish (medium)" },
	{ "<leader>mv", preview, "preview (rst: this file)" },
	{ "<leader>mV", preview_full, "preview (rst: whole Sphinx project)" },
}

local function set_doc_keys(buf)
	for _, k in ipairs(doc_keys) do
		vim.keymap.set("n", k[1], k[2], { buffer = buf, desc = k[3] })
	end
end

return {
	-- Markdown
	"tpope/vim-markdown",
	{
		"tadmccorkle/markdown.nvim",
		ft = "markdown", -- or 'event = "VeryLazy"'
		opts = {
			-- configuration here or empty for defaults
		},
		init = function()
			vim.api.nvim_create_autocmd("FileType", {
				group = vim.api.nvim_create_augroup("yasser_doc_keys", { clear = true }),
				pattern = { "markdown", "rst" },
				callback = function(ev)
					set_doc_keys(ev.buf)
				end,
			})
		end,
	},
	{
		"iamcco/markdown-preview.nvim",
		ft = "markdown",
		build = "cd app & yarn install",
	},
	-- rst live preview in the browser (rst2html from docutils, refreshed on save)
	{
		"previm/previm",
		ft = "rst",
		cmd = { "PrevimOpen", "PrevimRefresh" },
		init = function()
			vim.g.previm_open_cmd = get_open_cmd()
			vim.g.previm_enable_realtime = 0
		end,
	},
	config = function()
		-- Source markdown.vim using cross-platform path
		vim.cmd.source(platform.join(platform.config_dir(), "vimscript", "markdown.vim"))
	end,
}
