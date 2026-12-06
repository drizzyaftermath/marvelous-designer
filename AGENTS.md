# Working with Marvelous Designer from this repo (notes for Codex; same as CLAUDE.md)

You can control Marvelous Designer (MD) through the `marvelous-designer` MCP tools.
That is either the original server or the extended one in `server/`. Everything runs on the user's Windows PC.

## Before doing anything

- Call `ping` first. If it fails, ask the user to click **Plugins ▸ Plug-in ▸ md_start_listener** in MD.
  MD's window freezes while the listener runs. Tell the user that this is expected.
- When the user is finished, call `shutdown_listener` so they get MD's window back.

## Writing code for `execute_python`

- Import the API modules you use: `import_api`, `export_api`, `fabric_api`, `pattern_api`, `utility_api`.
  They are not globals. There are no separate avatar, render or animation modules. Those functions live inside the five above.
- Put the value you want back in a variable named `result`.
- To find a function, use `md_api(module, contains="...")` or run `md_scripts/explore_api.py`.
  To learn its arguments, call it with no arguments. The TypeError lists the accepted signatures.
- Use absolute Windows paths for files.

## Avoid hanging MD

- Never call anything that can open a dialog, such as a file picker, an "unsaved changes?" prompt or an error popup.
  The listener gets stuck and the user has to close MD. Prefer the `...W` / no-dialog variants, as the built-in tools do.
- Before opening another project, save the current one with `export_project` if it has changes.
- Long exports and simulations can take minutes. Tell the user before you start one.

## Repo conventions

- Reusable MD code goes in `md_scripts/<name>.py`: a first-line `#` comment describing it, UPPER_CASE settings
  at the top, and output in `result`. The extended server's `run_md_script` can override those settings.
- New MCP tools go at the bottom of `server/src/md_studio/server.py`, using `@mcp.tool()`.
- Don't edit the original server's clone in `%USERPROFILE%\marvelous-designer-mcp`. Override or add things in `server/` instead.
