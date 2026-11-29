"""Fail if a `decl` shortcode in notes/ names a declaration the docs lack.

Usage: check_decls.py <notes-dir> <doc-dir>

The website's `decl` shortcode links through doc-gen4's `find/` page, which
only reports a missing name to the reader; checking against the index of the
docs being deployed catches typos and renames when they are pushed instead.
"""

import json
import re
import sys
from pathlib import Path

DECL_NAME = re.compile(r"""\{\{-?\s*decl\([^)]*?\bname\s*=\s*["']([^"']+)["']""")


def main(notes_dir: Path, doc_dir: Path) -> int:
    index = doc_dir / "declarations" / "declaration-data.bmp"
    declarations = json.loads(index.read_text())["declarations"]
    missing = [
        f"{page}:{line_number}: {name}"
        for page in sorted(notes_dir.rglob("*.md"))
        for line_number, line in enumerate(page.read_text().splitlines(), start=1)
        for name in DECL_NAME.findall(line)
        if name not in declarations
    ]
    for entry in missing:
        print(f"unknown declaration: {entry}", file=sys.stderr)
    return 1 if missing else 0


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    sys.exit(main(Path(sys.argv[1]), Path(sys.argv[2])))
