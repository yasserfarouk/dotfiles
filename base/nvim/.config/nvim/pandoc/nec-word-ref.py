#!/usr/bin/env python3
"""Make a pandoc --reference-doc from the newest NEC Word template.

    nec-word-ref.py OUT.docx [--plain] [--template PATH.dotx]

Uses ~/templates/NEC/<newest year>/English/Segoe_A4.dotx unless --template is
given. The .dotx is turned into a .docx (only the main content type differs)
and its body is emptied, keeping the styles, fonts, theme and the last
section's page setup with its header/footer (NEC logo, "NEC Group Internal Use
Only", page number). --plain also drops every header and footer.
Used by <leader>mn / <leader>mN in nvim (lua/plugins/markdown.lua).
"""

import re
import subprocess
import sys
import zipfile
from pathlib import Path


def pandoc_styles() -> str:
    """styles.xml of pandoc's own reference.docx (BodyText, Compact, Table …)."""
    import io

    data = subprocess.run(
        ["pandoc", "--print-default-data-file", "reference.docx"], capture_output=True, check=True
    ).stdout
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        return z.read("word/styles.xml").decode()


def add_missing_styles(styles: str) -> str:
    """Append the pandoc styles the NEC template does not define (by name)."""
    have = {n.lower() for n in re.findall(r'<w:name w:val="([^"]+)"', styles)}
    have_ids = set(re.findall(r'w:styleId="([^"]+)"', styles))
    extra = []
    for st in re.findall(r"<w:style\b.*?</w:style>", pandoc_styles(), flags=re.S):
        name = re.search(r'<w:name w:val="([^"]+)"', st)
        sid = re.search(r'w:styleId="([^"]+)"', st)
        if name and sid and name.group(1).lower() not in have and sid.group(1) not in have_ids:
            extra.append(st)
    return styles.replace("</w:styles>", "".join(extra) + "</w:styles>")


def effective_refs(doc: str) -> list[str]:
    """Header/footer references in force in the last section: Word carries a
    section's references over to the following sections unless they set their own."""
    refs: dict[tuple[str, str], str] = {}
    for sect in re.findall(r"<w:sectPr\b.*?</w:sectPr>", doc, flags=re.S):
        for ref in re.findall(r"<w:(?:header|footer)Reference\b[^>]*/>", sect):
            kind = "header" if "headerReference" in ref else "footer"
            typ = re.search(r'w:type="(\w+)"', ref)
            refs[(kind, typ.group(1) if typ else "default")] = ref
    # only the default (odd/all pages) ones: no cover-page or even-page variants
    return [r for (k, t), r in sorted(refs.items()) if t == "default"]


def theme_fonts(theme: str) -> dict[str, str]:
    """major/minor latin and Japanese typefaces of the Word theme."""
    fonts = {}
    for kind in ("major", "minor"):
        block = re.search(rf"<a:{kind}Font>(.*?)</a:{kind}Font>", theme, flags=re.S)
        if not block:
            continue
        latin = re.search(r'<a:latin typeface="([^"]*)"', block.group(1))
        jpan = re.search(r'<a:font script="Jpan" typeface="([^"]*)"', block.group(1))
        ea = re.search(r'<a:ea typeface="([^"]*)"', block.group(1))
        fonts[kind + "Latin"] = latin.group(1) if latin else ""
        fonts[kind + "EA"] = (jpan and jpan.group(1)) or (ea and ea.group(1)) or ""
    return fonts


def explicit_fonts(xml: str, fonts: dict[str, str]) -> str:
    """Replace theme font references (w:asciiTheme="minorHAnsi" …) by the
    typefaces themselves: LibreOffice does not always resolve theme fonts and
    falls back to a serif; Word renders both forms the same."""

    def repl(m: re.Match) -> str:
        attr, kind, script = m.group(1), m.group(2), m.group(3)
        face = fonts.get(kind + ("EA" if script == "EastAsia" else "Latin"), "")
        if not face:
            return m.group(0)
        return f'w:{attr}="{face}"'

    xml = re.sub(r'w:(ascii|hAnsi|eastAsia)Theme="(major|minor)(HAnsi|EastAsia|Ascii)"', repl, xml)
    return re.sub(r'\s*w:cstheme="[^"]*"', "", xml)


def newest_template() -> Path:
    root = Path.home() / "templates" / "NEC"
    found = sorted(root.glob("[0-9][0-9][0-9][0-9]/English/Segoe_A4.dotx"))
    if not found:
        sys.exit(f"nec-word-ref: no {root}/<year>/English/Segoe_A4.dotx")
    return found[-1]


def main() -> None:
    args = sys.argv[1:]
    plain = "--plain" in args
    template = None
    if "--template" in args:
        i = args.index("--template")
        template = Path(args[i + 1])
        del args[i : i + 2]
    args = [a for a in args if a != "--plain"]
    if len(args) != 1:
        sys.exit(__doc__)
    out = Path(args[0])
    template = template or newest_template()

    with zipfile.ZipFile(template) as zin:
        items = {n: zin.read(n) for n in zin.namelist()}

    ct = items["[Content_Types].xml"].decode()
    ct = ct.replace(
        "application/vnd.openxmlformats-officedocument.wordprocessingml.template.main+xml",
        "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml",
    )
    items["[Content_Types].xml"] = ct.encode()

    doc = items["word/document.xml"].decode()
    # keep only the final section properties (page size, margins, header/footer)
    sect = re.findall(r"<w:sectPr\b.*?</w:sectPr>", doc, flags=re.S)[-1]
    sect = re.sub(r"<w:titlePg\s*/>", "", sect)  # no special first page
    sect = re.sub(r"<w:(header|footer)Reference\b[^>]*/>", "", sect)
    if not plain:
        sect = re.sub(r"(<w:sectPr\b[^>]*>)", lambda m: m.group(1) + "".join(effective_refs(doc)), sect, count=1)
    doc = re.sub(r"<w:body>.*</w:body>", "<w:body><w:p/>" + sect.replace("\\", "\\\\") + "</w:body>", doc, flags=re.S)
    items["word/document.xml"] = doc.encode()
    items["word/styles.xml"] = add_missing_styles(items["word/styles.xml"].decode()).encode()
    # Word refreshes fields (the table of contents) when the file is opened
    settings = items["word/settings.xml"].decode()
    if "w:updateFields" not in settings:
        settings = re.sub(r"(<w:settings\b[^>]*>)", r'\1<w:updateFields w:val="true"/>', settings, count=1)
        items["word/settings.xml"] = settings.encode()
    fonts = theme_fonts(items["word/theme/theme1.xml"].decode())
    for name in list(items):
        if re.match(r"word/(styles|header\d*|footer\d*|numbering)\.xml$", name):
            items[name] = explicit_fonts(items[name].decode(), fonts).encode()

    out.parent.mkdir(parents=True, exist_ok=True)
    tmp = out.with_suffix(".tmp")
    with zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zout:
        for name, data in items.items():
            zout.writestr(name, data)
    tmp.replace(out)
    print(out)


if __name__ == "__main__":
    main()
