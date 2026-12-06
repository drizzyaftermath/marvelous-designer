"""Extended Marvelous Designer MCP server.

Starts from the original server (ysk424/marvelous-designer-mcp) with all of
its tools, then adds our own on top. Add new tools at the bottom of this file
with the @mcp.tool() decorator.
"""
from __future__ import annotations

import re
from pathlib import Path

from marvelous_designer_mcp import bridge
from marvelous_designer_mcp.server import mcp  # original tools come along with this

# md_scripts/ lives at the repo root, two levels above server/src/md_studio.
SCRIPTS_DIR = Path(__file__).resolve().parents[3] / "md_scripts"


def _run_in_md(code: str) -> dict:
    try:
        return bridge.call("execute_python", {"code": code})
    except bridge.BridgeError as e:
        return {"ok": False, "error": f"bridge: {e}"}


def _script_path(name: str) -> Path:
    path = (SCRIPTS_DIR / (name if name.endswith(".py") else name + ".py")).resolve()
    if path.parent != SCRIPTS_DIR.resolve() or not path.is_file():
        raise FileNotFoundError(f"no script named {name!r} in {SCRIPTS_DIR}")
    return path


def _first_comment_line(text: str) -> str:
    for line in text.splitlines():
        if line.startswith("#"):
            return line.lstrip("# ").strip()
    return ""


@mcp.tool()
def list_md_scripts() -> dict:
    """List the reusable scripts in this repo's md_scripts/ folder, with a one-line description
    and the editable settings (UPPER_CASE names at the top of each script)."""
    scripts = []
    for p in sorted(SCRIPTS_DIR.glob("*.py")):
        text = p.read_text(encoding="utf-8")
        settings = re.findall(r"^([A-Z][A-Z0-9_]*)\s*=", text, flags=re.M)
        scripts.append({"name": p.stem, "description": _first_comment_line(text), "settings": settings})
    return {"ok": True, "folder": str(SCRIPTS_DIR), "scripts": scripts}


@mcp.tool()
def run_md_script(name: str, settings: dict | None = None) -> dict:
    """Run a script from md_scripts/ inside Marvelous Designer.

    `settings` overrides the script's UPPER_CASE settings, e.g.
    run_md_script("assign_fabric_to_all", {"FABRIC_INDEX": 1, "NAME_FILTER": "Sleeve"}).
    Values must be plain Python literals (numbers, strings, lists, True/False/None).
    """
    try:
        code = _script_path(name).read_text(encoding="utf-8")
    except FileNotFoundError as e:
        return {"ok": False, "error": str(e)}
    for key, value in (settings or {}).items():
        if not re.fullmatch(r"[A-Z][A-Z0-9_]*", key):
            return {"ok": False, "error": f"invalid setting name {key!r}"}
        pattern = rf"^{key}\s*=.*$"
        if not re.search(pattern, code, flags=re.M):
            return {"ok": False, "error": f"script {name!r} has no setting {key!r}"}
        code = re.sub(pattern, lambda _m: f"{key} = {value!r}", code, count=1, flags=re.M)
    return _run_in_md(code)


# --- Add your own tools below ------------------------------------------------
# Ideas the original server lists as not built yet: renders/turntables,
# avatar import, colorways, techpack export. Use md_scripts/explore_api.py
# (or the md_api tool) to find the MD functions, then wrap them here.
