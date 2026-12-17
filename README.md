# Pi WezTerm for Windows

**One [WezTerm](https://wezterm.org/) window for [Pi](https://pi.dev/), PowerShell and Bash. A local Linux sandbox for each project.**

[**Download for Windows**](https://github.com/trakflow/pi-wezterm/releases/latest/download/Pi-WezTerm-Windows.zip) · [Quick start](#quick-start) · [Keyboard shortcuts](#keyboard-shortcuts) · [Daily Skills](#daily-skills) · [Field guide](docs/guide.md) · [Release notes](CHANGELOG.md)

## The mission

Keep your development work in reach, even when you switch projects, close the terminal or restart Windows.

Ask Pi to fix a refund calculation. Open the file it mentions in your Windows editor, run the tests in Bash, then switch to another project while Pi finishes. Come back to the same checkout and conversation.

One window can hold all of this at once.

| Tab | Where it runs | What you can do there |
| --- | --- | --- |
| **PowerShell** | Windows | Manage projects with `piw` and use your local tools |
| **Billing · Pi 1** | Billing sandbox | Work in the main checkout under `/work` |
| **Billing · Pi 2** | Billing sandbox | Build a second feature on its own Git branch and worktree |
| **Billing · Bash** | Billing sandbox | Run the project’s tests beside Pi |
| **Store · Pi 1** | Store sandbox | Switch to another codebase with its own filesystem and access settings |

## Quick start

You’ll need **Windows 11 x64**, hardware virtualization, Windows Hypervisor Platform, WinGet, a Docker account with access to local [Docker Sandboxes](https://docs.docker.com/ai/sandboxes/install/) and a [Radius inference key](https://radius.earendil.com/o/-/api-keys).

1. [Download the release ZIP](https://github.com/trakflow/pi-wezterm/releases/latest/download/Pi-WezTerm-Windows.zip), extract the entire folder and run **Install.cmd**. The installer checks WezTerm, Docker Sandboxes, PowerShell 7, Git and the shell tools. It leaves your personal WezTerm and PowerShell profiles alone.
2. Open a **new** Windows terminal. Run `piw login` if you need to sign in to Docker, then run `piw doctor` to check the host.
3. Run `piw`, select **Create project** and choose a name. Enter your Radius key at the hidden prompt. The first setup downloads Pi and its tools inside the sandbox.

For example, if you name the project `billing`, these commands work from a Windows tab.

```powershell
piw open billing
piw sessions billing
piw activity billing
```

**Ctrl+Alt+T** opens the picker when the terminal is closed and toggles the window once it’s running. [Installation details and hypervisor setup](docs/guide.md#install)

> [!IMPORTANT]
> Pi runs as **root inside the local sandbox**. Each project starts with a private Linux filesystem and no Windows workspace mount. Model requests still go to Radius and can incur charges. Windows protects the shared key for your user account. New projects reuse it unless you choose a [separate key](docs/guide.md#one-key-for-jev-and-chat).

## Why this setup is bespoke

### Windows on one side, the checkout on the other

The launcher keeps track of the project, session and working directory behind each pane. **Ctrl+Alt+E** opens that directory in VS Code over Remote SSH and reuses a connected project window. **Ctrl+click** on `src/invoices.ts:42:7` opens line 42, column 7. The same gesture on a web address opens your browser.

Select text in Pi to copy it to the Windows clipboard. Right-click to paste. To give Pi a screenshot, copy it in Windows and press **Ctrl+Alt+V** in the sandbox tab. The launcher copies the image into `/root/piw-inbox` and pastes its guest path. This also works with regular files copied in Explorer.

The [terminal configuration](app/appearance.lua) pairs Nightfox with 19 pt JetBrains Mono, a steady bar cursor and 6 px of padding. PowerShell and Bash get Starship prompts, zoxide for jumping between folders and fzf for fuzzy searches. The tab bar shows which side you’re on, the active project and Pi’s selected model.

### A second writer or a second pair of eyes

Suppose Pi is changing invoice totals and you want to work on CSV exports. From the first tab, press **Ctrl+Alt+N**. In a Git checkout with a commit, the second writer starts from the current commit in a separate worktree. Its changes stay out of the first writer’s files.

Want feedback on edits you haven’t committed? Press **Ctrl+Alt+P** and choose **Review current files**. The reviewer sees the pending edits and gets inspection tools. Outside Git, writers share the folder. Worktrees inside one sandbox also share ports, services and credentials. [How sessions and worktrees fit together](docs/guide.md#two-writers-or-a-shared-review)

### A model for each request

[Radius](https://radius.earendil.com/) gives Pi access to models through one account. The [router](guest/router.js) checks image support and available context before asking **Jev** to choose an eligible model. Look for **Jev → model name** in the status bar. Jev excludes `recursive/flint` because it repeatedly timed out in live tests. When Pi reports a timeout, Jev avoids the stalled model for a minute in that session. Use `/model` in Pi to make a manual choice.

**Code Mode** lets Pi combine tool calls in JavaScript. For example, Pi can read a large test report and return just the failures to the conversation. **mise** gives each checkout its project runtimes and lets workers test with the same pinned versions. [Model routing](docs/guide.md#routing-and-code-mode) · [Project tools](docs/guide.md#project-tools-with-mise)

## Daily Skills

Every Pi session has [Trakflow Daily Skills](https://github.com/trakflow/daily-skills). Describe the outcome and let Pi choose a skill, or ask for one by name.

```text
/skill:debug Find out why a retried refund appears twice on the statement.
/skill:tdd Prove that replaying the same refund changes the balance only once.
/skill:review Check the pending changes against the refund rules.
```

The release bundles 25 skills. The launcher checks for upstream changes daily. Run `piw skills billing` to refresh them immediately, then `/reload` in open Pi tabs.

| When you want to… | Skills |
| --- | --- |
| Understand a system or learn a concept | `what` · `why` · `how` · `teach` · `guide` |
| Work out what to build | `grill` · `survey` · `map` · `compare` · `challenge` |
| Turn decisions into a plan | `solve` · `prototype` · `spec` · `tickets` · `triage` |
| Change the code | `build` · `tdd` · `debug` · `refactor` · `improve` |
| Check results and coordinate work | `prove` · `review` · `team` · `handoff` · `reflect` |

**Tintin** lets Pi delegate independent pieces of a larger job. An implementer gets a fresh context, a worktree and its own Jev routing. The coordinating Pi checks the returned commits, integrates them and tests the result. A small fix can stay in one session. Use `piw activity billing` to see which skills Pi opened and which workers it called. [Delegation and review](docs/guide.md#tintin-subagents)

## Keyboard shortcuts

| Shortcut | Action |
| --- | --- |
| **Ctrl+Alt+T** | Show or hide the managed window |
| **Ctrl+Shift+O** | Find, open or create a project |
| **Ctrl+Alt+H** / **Ctrl+Shift+S** | Open PowerShell 7 on Windows / Bash in the current sandbox |
| **Ctrl+Shift+T** or **+** | Open another tab of the same kind. In Pi, start a new writer |
| **Ctrl+Alt+N** / **Ctrl+Alt+P** | Start a writer / pick a session or review current files |
| **Ctrl+Tab** / **Ctrl+Shift+Tab** | Go to the next / previous tab |
| **Ctrl+Shift+1** … **9** | Jump to a numbered tab |
| **Ctrl+Alt+R** / **Ctrl+Shift+W** | Rename / close the active tab |
| **Ctrl+Alt+→** / **Ctrl+Alt+↓** | Split the pane with a shell to the right / below |
| **Ctrl+Shift+Arrow** | Move between panes |
| **Ctrl+Alt+E** / **Ctrl+click** | Open the current guest directory in VS Code / follow a file or URL |
| **Ctrl+V** or **right-click** | Paste text |
| **Ctrl+Alt+V** | Transfer files or a screenshot into the sandbox |
| **Ctrl+Alt+C** | Copy the last marked shell command’s output |
| **Ctrl+Alt+Space** / **F11** | Open the command palette / toggle full screen |

[Full keymap and mouse behaviour](docs/guide.md#shortcuts) · [Reading the tab bar](docs/guide.md#reading-the-tab-bar) · [VS Code setup](docs/guide.md#open-the-project-in-vs-code-on-windows)

## Pick up where you left off

**Closing a Pi tab** detaches it. The conversation keeps running in tmux inside the sandbox. Use **Ctrl+Alt+P** to reconnect. To stop Pi, type `/quit` in that session.

**Closing the whole window** preserves its layout. Run `piw` and choose **Restore last tabs** to bring back the projects, folders, splits and focused pane.

**After a restart**, the sign-in shortcut reopens eligible projects. Pi loads the last saved conversation if the old process is gone. Work pauses while the PC is off. Unsaved drafts and running commands can be lost. [Recovery and backups](docs/guide.md#back-up-and-restore-a-project)

## Connect your tools

| Integration | How to use it |
| --- | --- |
| Microsoft Learn MCP | Ask Pi to look up a Microsoft API or find a code example. Available by default |
| Radius and Brave Search | Enable Radius search for your organisation. Use `piw brave` to save a Brave key and `piw mcp billing -Brave` to link an existing project. Jev can choose between configured providers |
| Read-only GitHub MCP | Run `piw mcp billing -GitHub` to provide a scoped read token |
| Git and GitHub CLI | Run `piw github login` once on Windows and `piw github connect billing` for each sandbox that needs the account |

> [!NOTE]
> Every process in a connected sandbox can use the permissions you grant. The [writer instructions](guest/pi-instructions.md) allow Pi to commit, merge and push requested changes. Say **“keep this local”** when you want the work to stay in the sandbox.

[Search, quotas and fallback](docs/guide.md#how-pi-searches) · [GitHub access](docs/guide.md#use-github-from-pi)

## Keep it current

Run `piw version` to identify your launcher release and `piw doctor billing` to check a project. Pi and its packages check for updates on an idle launch after 24 hours. Active sessions stay running.

| What to update | Windows command or action |
| --- | --- |
| Pi, extensions, model catalogue and guest tools | `piw update billing` after quitting the project’s Pi sessions |
| WezTerm, Docker Sandboxes and shell tools | `piw upgrade` |
| The Pi WezTerm launcher itself | Extract the [latest release](https://github.com/trakflow/pi-wezterm/releases/latest) and run **Install.cmd** again |

Run `piw help` for all commands. The [field guide](docs/guide.md) covers setup, credentials, recovery and maintenance. For development, see the [test commands](docs/guide.md#updates-and-checks) and [worktree design](docs/pi-session-worktrees.md).
