-- Used by blog-post.py when the post title came from the first level-1
-- heading: drop that heading, since the post layout prints the title itself.
local done = false
function Header(h)
	if not done and h.level == 1 then
		done = true
		return {}
	end
end
