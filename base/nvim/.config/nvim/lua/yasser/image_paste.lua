-- Image paste for p / P / insert <C-v> (lua/plugins/core.lua → img-clip.nvim) and the tmux prompt
-- popup (lua/yasser/prompt_popup.lua). Two clipboard sources:
--   * image data with no text (screenshot, browser "Copy Image") → saved as PNG
--   * an image file copied in Finder (the clipboard text is its name, the file URL its path) →
--     the file is copied, keeping its extension
-- File names never get spaces or other characters LaTeX dislikes (they become "-"); an
-- original path that has some is put into .images/ instead of linked.
-- Settings (kept in stdpath("state")/image-paste.json; <leader>I menu or :ImagePaste NAME):
--   name   ask (empty answer = the automatic name) | auto: YYYYMMDD-HHMMSS[-original] unasked
--   where  images: a copied file goes into .images/ beside the file | original: link to the file
--          where it is (relative path if under the file's folder or cwd, else absolute); image
--          data then goes to .images/ | central: everything goes into ~/.nvim-images/ (absolute
--          links)
--   method copy | symlink (absolute target) when a copied file goes into .images/ or ~/.nvim-images/
-- The prompt popup uses the same settings but never asks: ~/.cache/prompt-images/ (central:
-- ~/.nvim-images/) or the original absolute path.
local M = {}

M.formats = { "png", "jpg", "jpeg", "gif", "webp", "svg", "tiff", "tif", "bmp", "heic" }
M.central = vim.fn.expand("~/.nvim-images")
local is_format = {}
for _, f in ipairs(M.formats) do is_format[f] = true end

local state_file = vim.fn.stdpath("state") .. "/image-paste.json"
local defaults = { name = "ask", where = "images", method = "copy" }
M.choices = { name = { "ask", "auto" }, where = { "images", "original", "central" }, method = { "copy", "symlink" } }
local labels = {
	name = { ask = "ask for a name", auto = "automatic name (timestamp[-original])" },
	where = {
		images = "copied files go into .images/",
		original = "link copied files where they are",
		central = "everything goes into ~/.nvim-images/",
	},
	method = { copy = "copied files are copied", symlink = "copied files are symlinked" },
}

function M.settings()
	if not M._s then
		M._s = vim.deepcopy(defaults)
		local f = io.open(state_file, "r")
		if f then
			local ok, t = pcall(vim.json.decode, f:read("*a"))
			f:close()
			if ok and type(t) == "table" then
				for k, v in pairs(t) do
					if M.choices[k] and vim.tbl_contains(M.choices[k], v) then M._s[k] = v end
				end
			end
		end
	end
	return M._s
end

function M.ask() return M.settings().name == "ask" end

function M.set(key, value)
	local s = M.settings()
	local c = M.choices[key]
	if value == nil and #c > 2 then -- pick
		return vim.ui.select(c, {
			prompt = "Image paste " .. key,
			format_item = function(v) return (v == s[key] and "● " or "  ") .. v .. ": " .. labels[key][v] end,
		}, function(v)
			if v then M.set(key, v) end
		end)
	elseif value == nil then -- toggle
		value = c[1] == s[key] and c[2] or c[1]
	end
	s[key] = value
	vim.fn.mkdir(vim.fn.fnamemodify(state_file, ":h"), "p")
	local f = io.open(state_file, "w")
	if f then
		f:write(vim.json.encode(s) .. "\n")
		f:close()
	end
	vim.notify("Image paste: " .. labels[key][value])
end

function M.menu()
	local s = M.settings()
	local keys = { "name", "where", "method" }
	vim.ui.select(keys, {
		prompt = "Image paste: switch",
		format_item = function(k)
			local c = M.choices[k]
			local other = #c > 2 and "choose" or c[1] == s[k] and c[2] or c[1]
			return ("%-6s  %s   (→ %s)"):format(k, labels[k][s[k]], other)
		end,
	}, function(k)
		if k then M.set(k) end
	end)
end

local function has_image_ext(name)
	local ext = name:match("%.([%w]+)$")
	return ext and is_format[ext:lower()] or false
end

-- Path of an image file copied in Finder, or nil. Only asks macOS (osascript) when the clipboard
-- text is empty or looks like the copied file's name, so ordinary text puts stay instant.
function M.clipboard_file()
	if vim.fn.has("mac") == 0 then return nil end
	local text = vim.fn.getreg("+")
	local first = text:match("^[^\n]+")
	if text ~= "" and (not first or first:find("/") or #first > 255 or not has_image_ext(first)) then return nil end
	local out = vim.fn.system({ "osascript", "-e", "POSIX path of (the clipboard as «class furl»)" })
	if vim.v.shell_error ~= 0 then return nil end
	local path = vim.trim(out)
	if first and vim.fn.fnamemodify(path, ":t") ~= first then return nil end
	if not has_image_ext(path) or vim.fn.filereadable(path) == 0 then return nil end
	return path
end

-- Image data (not a file) on the clipboard and no text?
function M.clipboard_image()
	if vim.fn.getreg("+") ~= "" then return false end
	if vim.fn.has("mac") == 1 then
		if vim.fn.executable("pngpaste") == 0 then return false end
		vim.fn.system({ "pngpaste", "-" })
		return vim.v.shell_error == 0
	end
	local ok, clip = pcall(require, "img-clip.clipboard")
	return ok and clip.get_clip_cmd() ~= nil and clip.content_is_image()
end

-- "YYYYMMDD-HHMMSS[-original]" (no extension); the original name reduced to safe characters.
-- File names never contain spaces or characters LaTeX (\includegraphics) or URLs choke on:
-- anything but letters, digits, . _ - (and / for a typed subfolder) becomes "-".
function M.sanitize(name, keep_slash)
	local bad = keep_slash and "[^%w._/-]+" or "[^%w._-]+"
	return (name:gsub(bad, "-"):gsub("%-%-+", "-"):gsub("^%-", ""):gsub("%-$", ""))
end

function M.auto_name(src)
	local name = os.date("%Y%m%d-%H%M%S")
	if src then
		local orig = M.sanitize(vim.fn.fnamemodify(src, ":t:r"))
		if orig ~= "" then name = name .. "-" .. orig end
	end
	return name
end

-- The name for a new image file (no extension needed): asked when name=ask (empty = automatic),
-- sanitized; nil when the question was cancelled (Esc).
function M.choose_name(src)
	local auto = M.auto_name(src)
	if not M.ask() then return auto end
	local cancel = "\1cancel"
	local ok, input = pcall(vim.fn.input, {
		prompt = "Image name (empty: " .. auto .. "): ",
		completion = "file",
		cancelreturn = cancel,
	})
	if not ok or input == cancel then return nil end
	input = M.sanitize(vim.trim(input), true)
	return input ~= "" and input or auto
end

-- A path safe to write in a LaTeX/markdown link as it is?
local function safe_path(path) return not path:find("[^%w._/~-]") end

-- What a put would paste: { file = path } for a copied image file, { image = true } for image
-- data, nil for anything else.
function M.detect()
	local file = M.clipboard_file()
	if file then return { file = file } end
	if M.clipboard_image() then return { image = true } end
	return nil
end

local function under(path, dir)
	dir = vim.fn.fnamemodify(dir, ":p"):gsub("/$", "") .. "/"
	return path:sub(1, #dir) == dir
end

-- Put SRC (an existing file) at DEST as a copy or an absolute symlink; never overwrites.
local function place(src, dest, method)
	if vim.uv.fs_lstat(dest) then
		vim.notify("Image paste: " .. dest .. " exists", vim.log.levels.ERROR)
		return false
	end
	vim.fn.mkdir(vim.fn.fnamemodify(dest, ":h"), "p")
	local ok = method == "symlink" and vim.uv.fs_symlink(vim.fn.fnamemodify(src, ":p"), dest)
		or method ~= "symlink" and vim.uv.fs_copyfile(src, dest)
	if not ok then vim.notify("Image paste: could not " .. method .. " to " .. dest, vim.log.levels.ERROR) end
	return ok
end

-- Paste into the current file (after: below the line, else above) and insert the link.
function M.paste_into_file(what, after)
	local s = M.settings()
	local api = { prompt_for_file_name = false, insert_template_after_cursor = after }
	if s.where == "central" then
		api.dir_path = M.central
		api.relative_to_current_file = false
		api.use_absolute_path = true
	end
	local markup = require("img-clip.markup")
	if what.file and s.where == "original" then
		if safe_path(what.file) then
			require("img-clip.config").api_opts = api
			api.use_absolute_path = not (under(what.file, vim.fn.expand("%:p:h")) or under(what.file, vim.fn.getcwd()))
			return markup.insert_markup(what.file, true)
		end
		vim.notify(("Image paste: %q has spaces or special characters, %s into .images/ instead"):format(
			what.file, s.method == "symlink" and "symlinked" or "copied"))
	end
	local name = M.choose_name(what.file)
	if not name then return end
	api.file_name = name -- (sanitized: no % for img-clip's os.date)
	if not what.file then return require("img-clip").paste_image(api) end
	require("img-clip.config").api_opts = api
	local dest = require("img-clip.fs").get_file_path(vim.fn.fnamemodify(what.file, ":e"):lower())
	if dest and place(what.file, dest, s.method) then markup.insert_markup(dest, true) end
end

-- For the prompt popup: the absolute path to insert (the original file with where=original, else
-- saved/linked into DIR under the automatic name, never overwriting), or nil.
function M.save_to(what, dir)
	local s = M.settings()
	if what.file and s.where == "original" then return vim.fn.fnamemodify(what.file, ":p") end
	if s.where == "central" then dir = M.central end
	vim.fn.mkdir(dir, "p")
	local ext = what.file and vim.fn.fnamemodify(what.file, ":e"):lower() or "png"
	local base = dir .. "/" .. M.auto_name(what.file)
	local path, n = base .. "." .. ext, 1
	while vim.uv.fs_lstat(path) do
		n = n + 1
		path = ("%s-%d.%s"):format(base, n, ext)
	end
	if what.file then return place(what.file, path, s.method) and path or nil end
	vim.fn.system({ "pngpaste", path })
	if vim.v.shell_error ~= 0 then
		os.remove(path)
		return nil
	end
	return path
end

vim.api.nvim_create_user_command("ImagePaste", function(o)
	if o.args == "" then return M.menu() end
	for k, c in pairs(M.choices) do
		if vim.tbl_contains(c, o.args) then return M.set(k, o.args) end
	end
	vim.notify("ImagePaste: ask|auto|images|original|central|copy|symlink", vim.log.levels.ERROR)
end, {
	nargs = "?",
	complete = function() return { "ask", "auto", "images", "original", "central", "copy", "symlink" } end,
	desc = "Image paste settings (no argument: menu)",
})

return M
