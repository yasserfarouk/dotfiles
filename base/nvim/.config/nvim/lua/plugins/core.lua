return {
	-- Syntax highlighting and code understanding using tree-sitter
	-- NOTE: Updated for Neovim 0.12 compatibility (new nvim-treesitter main branch)
	{
		"nvim-treesitter/nvim-treesitter",
		branch = "main", -- Required for Neovim 0.12+
		event = { "BufReadPost", "BufNewFile" },
		build = ":TSUpdate",
		config = function()
			-- Setup nvim-treesitter to register commands
			require("nvim-treesitter").setup()

			-- Parsers to ensure are installed
			local ensure_installed = {
				"cpp", "python", "lua", "java", "javascript", "php", "latex",
				"typescript", "html", "css", "json", "yaml", "toml", "bash",
				"markdown", "markdown_inline", "vim", "vimdoc", "query", "xml",
				"rust", "rst",
			}

			-- Install missing parsers using the new API
			local to_install = {}
			for _, parser in ipairs(ensure_installed) do
				if not pcall(vim.treesitter.language.inspect, parser) then
					table.insert(to_install, parser)
				end
			end
			if #to_install > 0 then
				vim.cmd("TSInstall " .. table.concat(to_install, " "))
			end

			-- Enable treesitter highlighting and indentation via FileType autocmd
			vim.api.nvim_create_autocmd("FileType", {
				callback = function()
					-- Enable treesitter highlighting (disable regex syntax)
					pcall(vim.treesitter.start)
					-- Enable treesitter-based indentation (except for some filetypes)
					local disabled_indent = { python = true, html = true, javascript = true }
					if not disabled_indent[vim.bo.filetype] then
						vim.bo.indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
					end
				end,
			})
		end,
	},
	-- Fast and easy commenting with gcc, gc motions
	{
		"terrortylor/nvim-comment",
		keys = {
			{ "gcc", mode = "n", desc = "Comment toggle current line" },
			{ "gc", mode = { "n", "o" }, desc = "Comment toggle linewise" },
			{ "gc", mode = "x", desc = "Comment toggle linewise (visual)" },
			{ "gbc", mode = "n", desc = "Comment toggle current block" },
			{ "gb", mode = { "n", "o" }, desc = "Comment toggle blockwise" },
			{ "gb", mode = "x", desc = "Comment toggle blockwise (visual)" },
		},
		config = function()
			require("nvim_comment").setup()
		end,
	},
	-- Text objects for indentation levels (vii, vai, etc.)
	{ "michaeljsmith/vim-indent-object", event = "BufReadPost" },
	-- Advanced text objects using treesitter (functions, classes, etc.)
	-- NOTE: Updated for Neovim 0.12 compatibility (new main branch)
	{
		"nvim-treesitter/nvim-treesitter-textobjects",
		branch = "main", -- Required for Neovim 0.12+
		event = "BufReadPost",
		dependencies = "nvim-treesitter/nvim-treesitter",
		config = function()
			-- Textobjects keymaps - these work with the new treesitter API
			local ts_repeat_move = require("nvim-treesitter-textobjects.repeatable_move")

			-- Selection keymaps
			vim.keymap.set({ "x", "o" }, "af", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@function.outer", "textobjects")
			end, { desc = "Select outer function" })
			vim.keymap.set({ "x", "o" }, "if", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@function.inner", "textobjects")
			end, { desc = "Select inner function" })
			vim.keymap.set({ "x", "o" }, "am", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@function.outer", "textobjects")
			end, { desc = "Select outer method" })
			vim.keymap.set({ "x", "o" }, "im", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@function.inner", "textobjects")
			end, { desc = "Select inner method" })
			vim.keymap.set({ "x", "o" }, "aC", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@class.outer", "textobjects")
			end, { desc = "Select outer class" })
			vim.keymap.set({ "x", "o" }, "iC", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@class.inner", "textobjects")
			end, { desc = "Select inner class" })
			vim.keymap.set({ "x", "o" }, "ab", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@block.outer", "textobjects")
			end, { desc = "Select outer block" })
			vim.keymap.set({ "x", "o" }, "ib", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@block.inner", "textobjects")
			end, { desc = "Select inner block" })
			vim.keymap.set({ "x", "o" }, "aa", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@parameter.outer", "textobjects")
			end, { desc = "Select outer parameter" })
			vim.keymap.set({ "x", "o" }, "ia", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@parameter.inner", "textobjects")
			end, { desc = "Select inner parameter" })
			vim.keymap.set({ "x", "o" }, "ac", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@conditional.outer", "textobjects")
			end, { desc = "Select outer conditional" })
			vim.keymap.set({ "x", "o" }, "ic", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@conditional.inner", "textobjects")
			end, { desc = "Select inner conditional" })
			vim.keymap.set({ "x", "o" }, "al", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@loop.outer", "textobjects")
			end, { desc = "Select outer loop" })
			vim.keymap.set({ "x", "o" }, "il", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@loop.inner", "textobjects")
			end, { desc = "Select inner loop" })
			vim.keymap.set({ "x", "o" }, "a/", function()
				require("nvim-treesitter-textobjects.select").select_textobject("@comment.outer", "textobjects")
			end, { desc = "Select comment" })

			-- Move keymaps
			vim.keymap.set({ "n", "x", "o" }, "]m", function()
				require("nvim-treesitter-textobjects.move").goto_next_start("@function.outer", "textobjects")
			end, { desc = "Next function start" })
			vim.keymap.set({ "n", "x", "o" }, "]M", function()
				require("nvim-treesitter-textobjects.move").goto_next_end("@function.outer", "textobjects")
			end, { desc = "Next function end" })
			vim.keymap.set({ "n", "x", "o" }, "]]", function()
				require("nvim-treesitter-textobjects.move").goto_next_start("@class.outer", "textobjects")
			end, { desc = "Next class start" })
			vim.keymap.set({ "n", "x", "o" }, "][", function()
				require("nvim-treesitter-textobjects.move").goto_next_end("@class.outer", "textobjects")
			end, { desc = "Next class end" })
			vim.keymap.set({ "n", "x", "o" }, "[m", function()
				require("nvim-treesitter-textobjects.move").goto_previous_start("@function.outer", "textobjects")
			end, { desc = "Previous function start" })
			vim.keymap.set({ "n", "x", "o" }, "[M", function()
				require("nvim-treesitter-textobjects.move").goto_previous_end("@function.outer", "textobjects")
			end, { desc = "Previous function end" })
			vim.keymap.set({ "n", "x", "o" }, "[[", function()
				require("nvim-treesitter-textobjects.move").goto_previous_start("@class.outer", "textobjects")
			end, { desc = "Previous class start" })
			vim.keymap.set({ "n", "x", "o" }, "[]", function()
				require("nvim-treesitter-textobjects.move").goto_previous_end("@class.outer", "textobjects")
			end, { desc = "Previous class end" })

			-- Swap keymaps
			vim.keymap.set("n", "g>", function()
				require("nvim-treesitter-textobjects.swap").swap_next("@parameter.inner")
			end, { desc = "Swap next parameter" })
			vim.keymap.set("n", "g<", function()
				require("nvim-treesitter-textobjects.swap").swap_previous("@parameter.inner")
			end, { desc = "Swap previous parameter" })

			-- Make moves repeatable with ; and ,
			-- NOTE: intentionally not mapping ; and , here — ; is already
			-- globally mapped to : (command mode) in keymaps.lua and must
			-- not be overridden.
		end,
	},
	-- Automatically close HTML/JSX tags
	{
		"windwp/nvim-ts-autotag",
		ft = { "html", "xml", "javascript", "typescript", "javascriptreact", "typescriptreact", "svelte", "vue" },
	},
	-- Context-aware commenting for embedded languages
	{ "JoosepAlviste/nvim-ts-context-commentstring", event = "BufReadPost" },
	-- Sticky context showing current function/class/if at top of buffer
	{
		"nvim-treesitter/nvim-treesitter-context",
		event = "BufReadPost",
		config = function()
			require("treesitter-context").setup({
				enable = false, -- Disabled by default, toggle with keymap
				max_lines = 5, -- Max number of context lines
				min_window_height = 20, -- Only show if window is tall enough
				multiline_threshold = 1, -- Max lines for a single context node
				trim_scope = "outer", -- Which scope to trim if max_lines exceeded
				mode = "cursor", -- Show context based on cursor position
			})
		end,
		keys = {
			{
				"<leader>cx",
				function()
					require("treesitter-context").toggle()
				end,
				desc = "Toggle code context",
			},
			{
				"gC",
				function()
					require("treesitter-context").go_to_context(vim.v.count1)
				end,
				desc = "Jump to context",
			},
		},
	},

	-- Visual undo history tree browser
	{
		"mbbill/undotree",
		cmd = "UndotreeToggle",
		keys = {
			{ "<leader>u", "<cmd>UndotreeToggle<cr>", desc = "undo tree" },
		},
	},
	-- Paste images: p / P (normal) and <C-v> (insert) with an image on the clipboard (image data
	-- and no text, or an image file copied in Finder) save it to .images/ beside the file and
	-- insert a link in the file type's own syntax (markdown/rst/html/asciidoc/org/typst link,
	-- LaTeX figure); other file types get just the path. Settings (name asked or automatic
	-- YYYYMMDD-HHMMSS[-original], never with spaces; copied files into .images/, linked where they
	-- are, or everything into ~/.nvim-images/; copy or symlink): <leader>I menu / :ImagePaste
	-- (lua/yasser/image_paste.lua).
	-- Also <leader>P and drag-and-drop.
	{
		"HakonHarnes/img-clip.nvim",
		event = "VeryLazy",
		opts = {
			default = {
				dir_path = ".images",
				relative_to_current_file = true,
				relative_template_path = true,
				-- <leader>P / drag-and-drop: our own (sanitized) name question, cancel = automatic
				file_name = function()
					local ip = require("yasser.image_paste")
					return ip.choose_name() or ip.auto_name()
				end,
				prompt_for_file_name = false,
				copy_images = true,
				drag_and_drop = {
					enabled = true,
					insert_mode = true,
				},
			},
			filetypes = {
				-- the plugin's tex default writes the path relative to cwd
				tex = { relative_template_path = true },
				plaintex = { relative_template_path = true },
			},
		},
		config = function(_, opts)
			require("img-clip").setup(opts)
			local ip = require("yasser.image_paste")

			-- what an image put would paste here, or nil (→ the normal put)
			local function image_here()
				if not vim.v.register:match('^["+*]$') or not vim.bo.modifiable or vim.bo.buftype ~= "" then
					return nil
				end
				return ip.detect()
			end
			local function put(key)
				return function()
					local what = image_here()
					if not what then return key end
					vim.schedule(function() ip.paste_into_file(what, key ~= "P") end)
					return "<Ignore>"
				end
			end
			vim.keymap.set("n", "p", put("p"), { expr = true, desc = "Put (image → .images/ + link)" })
			vim.keymap.set("n", "P", put("P"), { expr = true, desc = "Put above (image → .images/ + link)" })
			-- insert mode: <C-v> (kitty's ⌘V sends nothing for an image-only clipboard);
			-- without an image it is the usual literal-character insert
			vim.keymap.set("i", "<C-v>", put("<C-v>"), { expr = true, desc = "Paste image (→ .images/ + link) / literal" })
			vim.keymap.set("n", "<leader>I", ip.menu, { desc = "Image paste settings" })
		end,
		keys = {
			{ "<leader>P", "<cmd>PasteImage<cr>", desc = "Paste image from clipboard" },
		},
	},
}
