# marvelous-designer

My workspace for driving **Marvelous Designer** with Claude.

It does two things:

1. **Uses the original server as-is.** [ysk424/marvelous-designer-mcp](https://github.com/ysk424/marvelous-designer-mcp)
   is cloned next to this repo and connected to Claude Desktop, unmodified.
2. **Holds my own extended server** in [`server/`](server/). It includes every
   tool from the original, plus my own. When it's ready, one command switches
   Claude Desktop over to it, and another switches back.

## How it works

```
Claude Desktop ──▶ MCP server ──TCP 127.0.0.1:7421──▶ listener inside Marvelous Designer ──▶ MD Python API
                  (original, or
                   server/ here)
```

Everything runs on this Windows PC. The responsive listener keeps the Marvelous
Designer window usable between MCP requests. The original listener freezes the
window until you call `shutdown_listener`.

## Setup (once)

You need [git](https://git-scm.com/download/win), [uv](https://docs.astral.sh/uv/)
and Marvelous Designer 2026 (launched at least once). Then, in PowerShell from this repo:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1
```

This clones the original server to `%USERPROFILE%\marvelous-designer-mcp`,
or updates it if it's already there. It also registers the MD plug-in and adds
Marvelous Designer to Claude Desktop's config. Your old config is backed up first.
Fully quit and reopen Claude Desktop afterwards.

To use **my extended server** instead of the original:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Extended
```

Run it without `-Extended` to switch back.

To **also connect OpenAI Codex**, add `-Codex`. It works with or without `-Extended`:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Codex
powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Extended -Codex
```

This adds a `[mcp_servers.marvelous-designer]` entry to `%USERPROFILE%\.codex\config.toml` (or `$env:CODEX_HOME`)
after backing the file up. The Codex CLI, IDE extension and app all read that file. Running it again replaces the
entry instead of adding a duplicate. Start a new Codex session afterwards, and check with `codex mcp list`.
Only one app can talk to Marvelous Designer at a time, so don't send it commands from Claude and Codex at once. If you'd rather edit the config by hand,
see [`config/claude_desktop_config.example.json`](config/claude_desktop_config.example.json).

## Every session

On Windows, you can register the responsive listener from this checkout:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\register-responsive-listener.ps1
```

Refresh the plug-in list in Marvelous Designer's Plug-in Manager and choose
**Plugins ▸ Plug-in ▸ md_start_responsive_listener**. It works with either MCP
server. The listener checks for requests through the Windows UI message loop,
so waiting for requests leaves the interface available. Individual commands
such as long simulations still run on the UI thread.

For the original listener:

1. Open Marvelous Designer and click **Plugins ▸ Plug-in ▸ md_start_listener**. MD freezes, which means it's ready.
2. In Claude Desktop, say *"ping Marvelous Designer"* to check the connection.
3. Ask for what you want: *"open C:\…\shirt.zprj and list the patterns"*, *"put fabric 1 on all the sleeves"*, *"simulate and save a copy"*.
4. When you're done, say *"shut down the listener"*.

## If it doesn't work

- **The tools don't show up in Claude Desktop.** Quit Claude Desktop fully (system tray icon > Quit), run `setup.ps1` again, then reopen it.
  Claude Desktop can overwrite its config file while it's open, which undoes the setup.
  If they still don't show up, run this and share the output:
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\scripts\doctor.ps1
  ```
  It changes nothing. It checks the config files, whether the server starts, whether MD's listener is on, and the Codex entry.
- **Claude can't reach MD.** Make sure the listener is running in MD, and look at `%USERPROFILE%\md_mcp_listener.log`.

## What's in here

| Path | What it is |
|---|---|
| `scripts/setup.ps1` | One-shot Windows setup and switching between the two servers |
| `scripts/doctor.ps1` | Read-only checks for when the tools don't show up |
| `server/` | My extended MCP server (`md_studio`). It adds `list_md_scripts` and `run_md_script` on top of the 11 original tools. New tools go at the bottom of `server/src/md_studio/server.py`. |
| `md_scripts/` | Reusable Python scripts that run inside MD. The extended server can run them by name. With the original server, paste them into `execute_python`. |
| `config/` | Example Claude Desktop config |
| `CLAUDE.md` | Notes for Claude on how to drive MD safely |
| `AGENTS.md` | The same notes, for Codex |

### Tools

The original server provides `ping`, `execute_python`, `shutdown_listener`, `scene_info`, `list_patterns`,
`list_fabrics`, `assign_fabric`, `import_project`, `export_project`, `simulate` and `md_api`.

The extended server adds:

- `list_md_scripts` shows the scripts in `md_scripts/` and their settings.
- `run_md_script(name, settings)` runs one in MD, with optional settings. For example, `run_md_script("assign_fabric_to_all", {"FABRIC_INDEX": 1, "NAME_FILTER": "Sleeve"})`.

## Things to know

- **Pop-up dialogs hang it.** If an MD action opens a dialog (for example "save changes?"), the listener gets stuck. Close MD to recover.
- **Big files are slow.** Exports and simulations of large projects can take a while. To give them longer, set the `MD_MCP_TIMEOUT` environment variable in seconds (the default is 120).
- **The connection only works on this PC.** The listener only accepts connections from this computer.
- **Listener compatibility.** Both MCP servers work with either listener. The responsive plug-in uses the request handlers from the original clone in `%USERPROFILE%\marvelous-designer-mcp`.
- **Python 3.13 is used.** Setup tells uv to use Python 3.13, because `pywin32` (needed on Windows) has no build for 3.15 yet. uv downloads 3.13 automatically if it isn't installed. Use `-PythonVersion 3.14` to change it.
- **mcp 2.x breaks it.** The original server only asks for `mcp>=1.0`, and mcp 2.x breaks it. `server/` pins `mcp<2`. The original repo's own `uv.lock` already pins 1.x, so `uv sync` there is fine.

## Credit

The MD listener and the base tools come from [ysk424/marvelous-designer-mcp](https://github.com/ysk424/marvelous-designer-mcp) (MIT).
