#!/usr/bin/env python3
"""Turn a markdown or rst file into a post of the Jekyll site's blog.

    blog-post.py FILE [--site DIR]

Writes SITE/_posts/YYYY-MM-DD-<slug>.md (layout: post, title, date, author)
from FILE with pandoc (GitHub markdown, which the site's kramdown reads):
  * title: the document's title (YAML `title:`, or rst's lone top heading),
    else its first level-1 heading (taken out of the body), else the file name;
  * local images and mermaid diagrams (rendered to PNG by mermaid.lua) are
    copied to SITE/assets/blog/<slug>/ and linked as /assets/blog/<slug>/…;
  * admonitions / GitHub alerts / Sphinx roles go through doc-filter.lua;
  * publishing the same title again rewrites the same post (date kept);
  * optional front matter in FILE: `categories:`, `tags:`, `date:`, `author:`.
SITE defaults to ~/code/sites/yasser (BLOG_SITE overrides). Prints
"<post path>\\t<url path>\\t<title>" on success. Does not build or push:
that is the site's ./deploy.sh + git push (nvim asks, <leader>mP).
"""

import datetime as dt
import json
import os
import re
import shutil
import subprocess
import sys
import unicodedata
from pathlib import Path

HERE = Path(__file__).resolve().parent
MERMAID_DIRECTIVE = re.compile(r"^([ \t]*)\.\. mermaid::[ \t]*$", re.M)


def slugify(text: str) -> str:
    text = unicodedata.normalize("NFKD", text).encode("ascii", "ignore").decode()
    text = re.sub(r"[^A-Za-z0-9]+", "-", text).strip("-").lower()
    return text[:80].strip("-") or "post"


def stringify(node) -> str:
    """Plain text of pandoc JSON metadata / inlines."""
    if isinstance(node, list):
        return "".join(stringify(n) for n in node)
    if isinstance(node, dict):
        t, c = node.get("t"), node.get("c", "")
        if t == "Str":
            return c
        if t in ("Space", "SoftBreak", "LineBreak"):
            return " "
        if t in ("Code", "Math"):
            return c[-1]
        if t == "MetaString":
            return c
        return stringify(c)
    return ""


def meta_list(node) -> list[str]:
    if not node:
        return []
    if node.get("t") == "MetaList":
        return [stringify(x) for x in node["c"]]
    return stringify(node).split()


def main() -> None:
    args = sys.argv[1:]
    site = Path(os.environ.get("BLOG_SITE", Path.home() / "code/sites/yasser"))
    if "--site" in args:
        i = args.index("--site")
        site = Path(args[i + 1]).expanduser()
        del args[i : i + 2]
    if len(args) != 1:
        sys.exit(__doc__)
    src = Path(args[0]).resolve()
    if not (site / "_posts").is_dir():
        sys.exit(f"blog-post: no _posts/ in {site}")

    fmt = "rst" if src.suffix.lower() in (".rst", ".rest") else "markdown"
    text = src.read_text()
    if fmt == "rst":
        text = MERMAID_DIRECTIVE.sub(r"\1.. code-block:: mermaid", text)

    def pandoc(*extra: str) -> str:
        return subprocess.run(
            ["pandoc", "-f", fmt, f"--resource-path={src.parent}", *extra],
            input=text, capture_output=True, text=True, check=True, cwd=site,
        ).stdout

    ast = json.loads(pandoc("-t", "json"))
    meta = ast["meta"]
    title = stringify(meta.get("title", {})).strip()
    drop_h1 = False
    if not title:
        for block in ast["blocks"]:
            if block["t"] == "Header" and block["c"][0] == 1:
                title, drop_h1 = stringify(block["c"][2]).strip(), True
                break
    title = title or src.stem.replace("_", " ").replace("-", " ")
    slug = slugify(title)

    existing = sorted(site.glob(f"_posts/????-??-??-{slug}.md")) + sorted(
        site.glob(f"_posts/????-??-??-{slug}.markdown")
    )
    if existing:
        post = existing[-1]
        date = post.name[:10]
    else:
        date = stringify(meta.get("date", {}))[:10]
        if not re.match(r"\d{4}-\d{2}-\d{2}$", date):
            date = dt.date.today().isoformat()
        post = site / "_posts" / f"{date}-{slug}.md"

    media = Path("assets") / "blog" / slug
    if (site / media).exists():
        shutil.rmtree(site / media)  # a re-publish replaces the old pictures
    filters = ["--lua-filter", str(HERE / "doc-filter.lua"), "--lua-filter", str(HERE / "mermaid.lua")]
    if drop_h1:
        filters += ["--lua-filter", str(HERE / "blog-drop-h1.lua")]
    body = pandoc("-t", "gfm", "--wrap=none", f"--extract-media={media}", *filters)
    # site-absolute links to the copied media
    body = re.sub(r'(\]\(|src=")(assets/blog/)', r"\1/\2", body)

    author = stringify(meta.get("author", {})).strip() or "Yasser Mohammad"
    front = ["---", "layout: post", f"title: {json.dumps(title, ensure_ascii=False)}", f"date: {date}"]
    front.append(f"author: {json.dumps(author, ensure_ascii=False)}")
    cats = meta_list(meta.get("categories"))
    if cats:
        front.append("categories: " + " ".join(cats))
    tags = meta_list(meta.get("tags"))
    if tags:
        front.append("tags: [" + ", ".join(json.dumps(t, ensure_ascii=False) for t in tags) + "]")
    front.append("---")
    post.write_text("\n".join(front) + "\n\n" + body)

    y, m, d = date.split("-")
    url = "/" + "/".join([*cats, y, m, d, slug]) + ".html"
    print(f"{post}\t{url}\t{title}")


if __name__ == "__main__":
    main()
