require("folder-rules"):setup()

local home = os.getenv("HOME")
-- yamb bookmarks come from the folder shortcuts list (~/.config/shortcuts/dirs, managed by ~/bin/shortcut)
local shortcuts = {}
local f = io.open(home .. "/.config/shortcuts/dirs", "r")
if f then
	for line in f:lines() do
		local name, key, path = line:match("^%s*([^#%s]%S*)%s+(%S+)%s+(.-)%s*$")
		if name then
			path = path:gsub("^~", home):gsub("/$", "") .. "/"
			table.insert(shortcuts, { tag = name, path = path, key = key ~= "-" and key or "" })
		end
	end
	f:close()
end
require("yamb"):setup({
	bookmarks = shortcuts,
	jump_notify = false,
	cli = "fzf",
	path = home .. "/.config/yazi/bookmark",
})

-- Linemode "size_mtime" (set in yazi.toml): size and modification date on every row, whatever the sort order.
-- Folder sizes show once yazi has computed them (e.g. after sorting by size), else "-".
function Linemode:size_mtime()
	local t = math.floor(self._file.cha.mtime or 0)
	if t == 0 then
		t = ""
	elseif os.date("%Y", t) == os.date("%Y") then
		t = os.date("%b %d %H:%M", t)
	else
		t = os.date("%b %d  %Y", t)
	end
	local size = self._file:size()
	return string.format("%7s  %s", size and ya.readable_size(size) or "-", t)
end
