# Release notes

## v0.1.0 — 2026-12-17

First public Windows release of Pi WezTerm. [Download the installer ZIP](https://github.com/trakflow/pi-wezterm/releases/download/v0.1.0/Pi-WezTerm-Windows.zip) and extract it before running **Install.cmd**.

### The workspace

- Mix Windows PowerShell, sandbox Bash and Pi tabs in one WezTerm window. The project picker creates a local Docker Sandbox for each project.
- Start another writer in a separate Git worktree or open a review session on pending edits. Reconnect to running Pi sessions and restore saved conversations after a restart.
- Open a guest folder or file at a specific line in VS Code over Remote SSH. Copy Windows files and screenshots into the guest from the clipboard.

### Pi inside the sandbox

- Route requests through Radius and Jev. The status bar reports the selected model, and Code Mode can filter tool results before they enter the conversation.
- Use 25 Trakflow Daily Skills, Tintin implementers and reviewers, and project runtimes managed by mise.
- Query Microsoft Learn and Radius through MCP. Brave Search, read-only GitHub MCP and authenticated GitHub CLI access are optional.

### Installation and upgrades

- Windows PowerShell 5.1 now waits for shell tools to finish reporting their versions, preventing intermittent installation failures.
- Run `piw version` for the launcher release and `piw doctor` for the host checks. The launcher, WezTerm and Pi have independent versions.
- Existing users can run the new installer over their current setup. Keep [backups](docs/guide.md#back-up-and-restore-a-project) of important projects.

The local sandbox stops when Windows powers off. Recovery uses saved files and history. Unsent text and unfinished operations can be lost.
