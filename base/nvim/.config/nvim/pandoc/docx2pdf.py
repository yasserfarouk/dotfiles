#!/usr/bin/env python3
"""Convert a .docx to PDF with LibreOffice, updating the table of contents first.

    docx2pdf.py IN.docx [OUT.pdf]

`soffice --convert-to pdf` leaves pandoc's table of contents empty (a field
Word fills when the file is opened). So a small Python macro is installed in a
private LibreOffice profile (~/.cache/nvim/docx2pdf-profile, so an open
LibreOffice window is not disturbed) and soffice runs it headless: load the
document hidden, update every index, export to PDF. The macro runs inside
soffice's own Python (LibreOffice's bundled python binary may not be runnable
on its own on macOS); the paths travel in environment variables.
Used by <leader>mn / <leader>mN in nvim (lua/plugins/markdown.lua).
"""

import os
import shutil
import subprocess
import sys
from pathlib import Path

MACRO = """
import os
import uno
from com.sun.star.beans import PropertyValue


def _prop(name, value):
    p = PropertyValue()
    p.Name, p.Value = name, value
    return p


def convert(*args):
    desktop = XSCRIPTCONTEXT.getDesktop()
    src, dst = os.environ["DOCX2PDF_IN"], os.environ["DOCX2PDF_OUT"]
    try:
        doc = desktop.loadComponentFromURL(uno.systemPathToFileUrl(src), "_blank", 0, (_prop("Hidden", True),))
        try:
            indexes = doc.getDocumentIndexes()
            for _ in range(2):  # the second pass sees the TOC's own pages
                for i in range(indexes.getCount()):
                    indexes.getByIndex(i).update()
                doc.refresh()
            doc.storeToURL(uno.systemPathToFileUrl(dst), (_prop("FilterName", "writer_pdf_Export"),))
        finally:
            doc.close(True)
    finally:
        desktop.terminate()
"""


def soffice_bin() -> str:
    for cand in ("soffice", "libreoffice"):
        found = shutil.which(cand)
        if found:
            return found
    mac = "/Applications/LibreOffice.app/Contents/MacOS/soffice"
    if os.path.exists(mac):
        return mac
    sys.exit("docx2pdf: LibreOffice (soffice) not found")


FONT_DIRS = [
    # fonts installed into LibreOffice's own default profile (Tools ▸ Options
    # or by dropping them there), e.g. Segoe UI / Yu Gothic for NEC documents
    Path.home() / "Library/Application Support/LibreOffice/4/user/fonts",
    Path.home() / ".config/libreoffice/4/user/fonts",
    # the user's fonts: LibreOffice on macOS does not always see these
    Path.home() / "Library/Fonts",
]
FONT_EXT = {".ttf", ".otf", ".ttc", ".otc"}


def link_fonts(profile: Path) -> None:
    """Give the private profile the fonts of the default one (and ~/Library/Fonts)."""
    dest = profile / "user" / "fonts"
    dest.mkdir(parents=True, exist_ok=True)
    for d in FONT_DIRS:
        if not d.is_dir():
            continue
        for f in d.iterdir():
            target = dest / f.name
            if f.suffix.lower() in FONT_EXT and not target.exists() and not target.is_symlink():
                target.symlink_to(f)


def main() -> None:
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    src = Path(sys.argv[1]).resolve()
    dst = Path(sys.argv[2]).resolve() if len(sys.argv) == 3 else src.with_suffix(".pdf")
    if not src.is_file():
        sys.exit(f"docx2pdf: no such file: {src}")

    profile = Path.home() / ".cache" / "nvim" / "docx2pdf-profile"
    scripts = profile / "user" / "Scripts" / "python"
    scripts.mkdir(parents=True, exist_ok=True)
    macro = scripts / "nvim_docx2pdf.py"
    if not macro.exists() or macro.read_text() != MACRO:
        macro.write_text(MACRO)
    link_fonts(profile)

    if dst.exists():
        dst.unlink()
    env = dict(os.environ, DOCX2PDF_IN=str(src), DOCX2PDF_OUT=str(dst))
    res = subprocess.run(
        [
            soffice_bin(),
            "--headless", "--invisible", "--nologo", "--norestore", "--nodefault",
            f"-env:UserInstallation={profile.as_uri()}",
            "vnd.sun.star.script:nvim_docx2pdf.py$convert?language=Python&location=user",
        ],
        env=env,
        capture_output=True,
        text=True,
        timeout=600,
    )
    if not dst.exists():
        sys.exit(f"docx2pdf: no PDF made (soffice exit {res.returncode})\n{res.stdout}{res.stderr}")
    print(dst)


if __name__ == "__main__":
    main()
