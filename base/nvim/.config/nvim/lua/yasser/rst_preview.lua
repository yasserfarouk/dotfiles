-- lua/yasser/rst_preview.lua
--
-- Live browser preview of an rst file (<leader>mv / <leader>mV, :RstPreviewStop,
-- :RstPreviewLog).
--
-- In a Sphinx project (a conf.py above the file) plain rst2html fails on
-- Sphinx-only markup (mermaid, :ref:, toctree, sphinx-design …), so the page is
-- built by Sphinx itself with the project's own conf.py and extensions:
--   * python: the nearest .venv above conf.py that imports sphinx, else uv's
--     default python with sphinx;
--   * sphinx-autobuild is layered on top for the session with
--     `uv run --no-project --with sphinx-autobuild`, so the project's
--     environment is never modified;
--   * this file only (default): -D include_patterns=<file> -D root_doc=<doc>,
--     a build of about a second; links to other pages are plain text.
--     full = true builds the whole project (slow the first time, incremental
--     after that, since the output folder is kept in nvim's cache);
--   * the page reloads in the browser on every save (autobuild's livereload);
--   * mermaid_d3_zoom is forced off, so the wheel scrolls past diagrams.
-- rst outside a Sphinx project falls back to previm (rst2html).
-- One server per file (and mode); all are stopped when nvim exits.

local M = {}

local servers = {} -- key → { job, url, log, srcdir, docname }
local sphinx_ok = {} -- python → bool

local function notify(msg, level)
	vim.notify("rst preview: " .. msg, level or vim.log.levels.INFO)
end

local function find_conf(dir)
	for _, conf in ipairs(vim.fs.find("conf.py", { upward = true, path = dir, stop = vim.env.HOME, limit = math.huge })) do
		local f = io.open(conf)
		if f then
			local text = f:read("*a")
			f:close()
			if text:match("extensions%s*=") or text:match("html_theme") or text:match("sphinx") then
				return conf
			end
		end
	end
end

local function find_python(dir)
	for _, venv in ipairs(vim.fs.find(".venv", { upward = true, path = dir, type = "directory", limit = math.huge })) do
		local py = venv .. "/bin/python"
		if vim.fn.executable(py) == 1 then
			if sphinx_ok[py] == nil then
				sphinx_ok[py] = vim.system({ py, "-c", "import sphinx" }):wait().code == 0
			end
			if sphinx_ok[py] then
				return py
			end
		end
	end
end

local function show_log(lines, title)
	vim.cmd("botright new")
	local buf = vim.api.nvim_get_current_buf()
	vim.bo[buf].buftype = "nofile"
	vim.bo[buf].bufhidden = "wipe"
	vim.api.nvim_buf_set_name(buf, title .. " [" .. buf .. "]")
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	vim.bo[buf].modifiable = false
	vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = buf })
end

local function page_url(s)
	return s.url .. "/" .. s.docname .. ".html"
end

function M.open(opts)
	opts = opts or {}
	local file = vim.fn.expand("%:p")
	local conf = find_conf(vim.fn.expand("%:p:h"))
	if not conf then
		vim.cmd("PrevimOpen")
		return
	end
	if vim.bo.modified then
		vim.cmd("silent write")
	end
	local srcdir = vim.fs.dirname(conf)
	local rel = file:sub(#srcdir + 2)
	local docname = rel:gsub("%.[^.]+$", "")
	local key = (opts.full and "full:" .. srcdir or file)

	local s = servers[key]
	if s and s.url then
		s.docname = docname
		vim.ui.open(page_url(s))
		return
	elseif s then
		notify("still building " .. docname .. " …")
		return
	end

	if vim.fn.executable("uv") == 0 then
		notify("needs uv (https://docs.astral.sh/uv)", vim.log.levels.ERROR)
		return
	end
	local outdir = vim.fn.stdpath("cache") .. "/rst-preview/" .. vim.fn.sha256(key):sub(1, 16)
	local cmd = { "uv", "run", "--no-project", "--quiet", "--with", "sphinx-autobuild" }
	local py = find_python(srcdir)
	if py then
		vim.list_extend(cmd, { "--python", py })
	else
		vim.list_extend(cmd, { "--with", "sphinx" })
	end
	vim.list_extend(cmd, {
		"python", "-m", "sphinx_autobuild", "--port", "0", "--host", "127.0.0.1",
		srcdir, outdir, "-q",
		-- no wheel-zoom on mermaid diagrams (sphinxcontrib-mermaid's d3 zoom
		-- grabs the scroll wheel), whatever conf.py says
		"-D", "mermaid_d3_zoom=0",
	})
	if not opts.full then
		vim.list_extend(cmd, {
			"-D", "include_patterns=" .. rel,
			"-D", "root_doc=" .. docname,
			"-D", "master_doc=" .. docname,
		})
	end

	s = { log = {}, srcdir = srcdir, docname = docname }
	servers[key] = s
	local function on_output(_, data)
		for _, line in ipairs(data) do
			line = line:gsub("\27%[[%d;]*m", "")
			if line ~= "" then
				table.insert(s.log, line)
				if #s.log > 5000 then
					table.remove(s.log, 1)
				end
				local url = not s.url and line:match("Serving on (http://[%w%.:]+)")
				if url then
					s.url = url
					vim.schedule(function()
						vim.ui.open(page_url(s))
					end)
				end
			end
		end
	end
	s.job = vim.fn.jobstart(cmd, {
		cwd = srcdir,
		env = { PYTHONUNBUFFERED = "1", NO_COLOR = "1" },
		on_stdout = on_output,
		on_stderr = on_output,
		on_exit = function(_, code)
			vim.schedule(function()
				if servers[key] == s then
					servers[key] = nil
				end
				if code ~= 0 and code ~= 143 and code ~= 129 then
					notify("sphinx-autobuild exited (" .. code .. ")", vim.log.levels.ERROR)
					show_log(s.log, "rst-preview log")
				end
			end)
		end,
	})
	if s.job <= 0 then
		servers[key] = nil
		notify("could not start uv", vim.log.levels.ERROR)
		return
	end
	notify((opts.full and "building the whole project (slow the first time) for " or "building ")
		.. docname .. (py and "" or " (no project .venv with sphinx; extensions may be missing)") .. " …")
end

function M.stop()
	for key, s in pairs(servers) do
		pcall(vim.fn.jobstop, s.job)
		servers[key] = nil
	end
end

function M.log()
	local file = vim.fn.expand("%:p")
	for key, s in pairs(servers) do
		if key == file or (key:match("^full:") and file:find(s.srcdir, 1, true) == 1) then
			show_log(s.log, "rst-preview log")
			return
		end
	end
	notify("no preview running for this file", vim.log.levels.WARN)
end

vim.api.nvim_create_user_command("RstPreviewStop", M.stop, { desc = "Stop all rst preview servers" })
vim.api.nvim_create_user_command("RstPreviewLog", M.log, { desc = "Show the Sphinx output of this file's preview" })
vim.api.nvim_create_autocmd("VimLeavePre", {
	group = vim.api.nvim_create_augroup("yasser_rst_preview", { clear = true }),
	callback = M.stop,
})

return M
