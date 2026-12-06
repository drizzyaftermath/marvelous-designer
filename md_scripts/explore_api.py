# List every function in MD's Python API modules. Useful after an MD update,
# or to find a function to do something the MCP tools don't cover yet.
# To see a function's arguments, call it with no args: the TypeError lists them.
import importlib

MODULES = ["import_api", "export_api", "fabric_api", "pattern_api", "utility_api"]
SEARCH = ""  # e.g. "render" or "avatar" to filter names

result = {}
for name in MODULES:
    try:
        mod = importlib.import_module(name)
    except ImportError as e:
        result[name] = f"not available: {e}"
        continue
    fns = sorted(n for n in dir(mod) if not n.startswith("_"))
    if SEARCH:
        fns = [n for n in fns if SEARCH.lower() in n.lower()]
    result[name] = fns
