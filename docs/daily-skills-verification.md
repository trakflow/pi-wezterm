# Daily Skills in Pi on Windows

## Field Day with optional delegation guidance

I ran the same festival brief in two fresh local sandboxes on 15 December 2026. **Pi opened `build` and worked solo both times.** It built a stage programme, gate counter, stall ledger, volunteer coverage report and printable handover page. Each report could be run with just its own data.

| Observed | Original `fieldday` | Rerun `fieldday2` |
| --- | --- | --- |
| Daily Skills opened | `build` | `build` |
| Tintin calls / recorded workers | 0 / 0 | 0 / 0 |
| Jev replies from `gpt-6-luna` | 26 of 26 | 29 of 29 |
| Pi’s project tests | 6 of 6 | 6 of 6 |
| Same independent checks | 185 of 185 | 185 of 185 |
| Elapsed time | 4 min 19 s | 4 min 1 s |
| Local commit | `7eed387` | `cf2799a` |

### What changed

The rerun added one paragraph to the managed global instructions.

> Before starting a multi-part change, consider whether a Tintin worker could implement a self-contained part with a clear interface and its own checks. Consider an independent review if a second perspective could catch mistakes. Weigh the benefit against coordination time and model cost. Working alone is fine.

I verified that removing this paragraph reproduced the original global file byte for byte. Both saved histories contain exactly one identical user message. It was 3,966 bytes in UTF-8, with SHA-256 `364dbdcf334ad2078bcbdc153193f0459b4ea8c3b60af5176a01c20ffccc66fa`. There were no follow-ups, skill commands or requests to delegate.

Both runs started with an empty Git commit and no project instructions. I used Pi 1.10.0 in print mode with Node 24.24.0, Tintin 0.27.0, Daily Skills 0.1.3, Code Mode and Jev. The router, worker configuration and installed skills matched. A separate offline startup check in the new sandbox confirmed that Pi’s system prompt contained the new paragraph and all 25 skills, and that the `Agent` tool was active. The check stopped before inference.

### What Pi did

Pi wrote the sample and tests before the implementation in the rerun. It subsequently corrected the ordering of Unicode IDs and made the pack work when the user supplied only the five arrays. It added a test for the default title. The four reports shared a single program file in each project. I checked the tool calls and worker records, then ran the original independent checker after Pi finished. All four sections of the generated example HTML matched their individual JSON reports.

The new guidance left the decision to Pi. We can observe that it worked solo. The histories do not establish why it made that choice, and one pair of runs cannot establish how often Pi will delegate.

In PowerShell, compare `piw activity fieldday` with `piw activity fieldday2`. Each command shows the most recent saved conversation for Pi 1. Later conversations can change what appears there.

## Studio Desk and Daily Skills 0.1.3

I wanted to see which tools Pi would choose when given only a product brief. On 15 December 2026 I created `slot-lab`, a local sandbox with no Windows folder mounted. Studio Desk takes a day’s rehearsal bookings and calculates available slots and fees. I later asked for a door agenda and a CSV for the accountant.

**Pi opened `build` on all three fresh starts, opened `tdd` once and never called Tintin.** No prompt named a skill, requested a particular workflow or mentioned workers. Each fresh start used the same text, its own empty Git repository and a separate conversation. I ran Pi 1.10.0 in print mode with the installed Jev router, Code Mode and Tintin 0.27.0. The usual sandbox guidance was present. The original guidance recommended `build` for clear requests and described teamwork in terms of a user request. There was no project-specific instruction file.

| Request | New skill files Pi opened | What happened | Independent checks |
| --- | --- | --- | --- |
| Original brief on 0.1.2 | `build`, `tdd` | Wrote the three implementation files before the tests. | 164/164 |
| Same brief with revised guidance and first skill edits | `build` | Wrote the implementation first again. | 164/164 |
| Same brief with the first check at the top of `build` | `build` | Ran tests first. The first failure was a missing command. | 164/164 |
| Agenda and charges in the original conversation | None newly observed | Kept the JSON commands working and added the two text exports. Earlier skills were still in context. | 328/328 |
| Billing complaint in a separate copy | None observed | Used Bash to reproduce the problem, fix the calculation and add a regression test. | 164/164 |

I deliberately changed the billing formula in the separate copy. Pi’s original program already charged correctly. Two seven-minute bookings cost 2,400 cents because each starts a separate half-hour. The altered copy charged 1,200. I brought the extra regression test back into the four-command project.

### What the comparison changed

- Pi’s global guidance now leaves skill choice and delegation to Pi within the user’s scope. It still honours explicit commands. I kept delegation optional because the commands share validation and pricing rules.
- [Daily Skills 0.1.3](https://github.com/trakflow/daily-skills/commit/62b24928cab4c18e6240502c1751e59c8e61329e) puts a concrete check first in `build`. Both `build` and `tdd` ask for the reasoning behind a changed expectation. The revised `tdd` asks for an accurate account of when tests ran. Pi did not reopen that skill in the comparison runs.
- `piw activity slot-lab` shows the original conversation and its follow-up. Run `piw activity crate-lab` to compare the earlier directed exercise. Its saved `team` request showed two calls and two completed implementers. The comparison builds and repair used separate histories outside the Pi 1 conversation.

The final fresh build moved the tests earlier. A missing executable only shows that the command is unavailable. I did not observe a failing business rule before implementation. Three runs on one brief cannot establish how consistently Pi will choose a skill or delegate on larger projects.

### How I checked

I compared the prompts, tool calls, successful skill reads, worker records and model selections in four saved histories. The 53 recorded Jev choices matched the responding models on every turn. There were 44 responses from `gpt-6-luna` and nine from `claude-haiku-5-5`. I found no Tintin calls or worker records across the five requests.

The project now includes seven passing tests and an independent checker that I added after Pi finished. The checker runs 82 inputs through each command. It marks occupied minutes to find free slots and counts price increments per booking. It also exercises invalid input, overlaps, cancellations, boundary times, output formatting and exit status. Run these inside `/work` with Node.js 24.

```sh
node --test
node acceptance.mjs .
```

The activity command reads up to five requests from the latest saved conversation in a selected session. It separates explicit skill expansions from confirmed parent `read` calls. Shell reads, nested tools and previously loaded skills fall outside that count. It shows tool names and worker state without printing the conversation or making a model request.

### Original brief

> I run a small rehearsal studio and need an offline tool called Studio Desk for one room. Please make it here for Node 24 with no dependencies. I want to pipe a day's bookings into either of two commands. Both take a JSON array on stdin. Each booking has a start and end as 24-hour HH:MM strings and a cancelled boolean, for example {"start":"09:15","end":"10:00","cancelled":false}. Rows can be in any order. The studio opens at 09:00 and closes at 17:00. Bookings can start or finish at any minute inside those hours and must have positive duration. Back-to-back bookings are fine. Active bookings must never overlap. Cancelled bookings still need valid fields but don't block the room or incur fees.
>
> I want node slots.mjs to print a JSON array of all available one-hour start times on the hour and half hour, earliest first. I also want node fees.mjs to print a JSON object with minutes (actual booked minutes) and cents. We charge 1200 cents per started half-hour, rounded up separately for each active booking. An empty day is valid. Each command should print just its JSON result on success. For malformed input, invalid rows or a clash, exit 2 and write only INVALID to stderr, with no partial result. Please include a sample day and brief instructions for the person at the desk. Keep the project local, no external services or publishing.

## Crate Count and Daily Skills 0.1.2

On 15 December 2026 I used a new local sandbox, `crate-lab`, to build a small Node.js command that counts received units per SKU. Two distinct boxes with the same SKU both count. A repeated scan ID with identical values counts once. A conflicting repetition invalidates the whole batch. The inputs were synthetic. The project stayed local.

### What ran

I used Pi 1.10.0 and Tintin 0.27.0. I ran the prompts through Pi’s print mode with the installed router and saved histories. I also opened a managed terminal session and stopped the sandbox VM. This exercise did not involve a Windows reboot. The 31 requests across development and retests exercised all 25 explicit skills. That count includes focused questions and separate test fixtures. It measures coverage, not a pass rate or automatic skill selection.

| Stage | Evidence |
| --- | --- |
| Define the work | `grill` surfaced conflicting IDs. `survey`, `map`, `why`, `compare`, `challenge`, `solve`, `prototype` and `triage` explored the decision and feasibility. `spec` wrote nine checks, and `tickets` split the counter, CLI and examples into three assignments. |
| Check the workflow | `what`, `guide`, `teach` and `how` explained retries and operation to a new user. A saved ticket claim, the worktree and the conversation survived a cold sandbox restart. A conflicting claim was rejected. |
| Build | Pi 1 used `team` to start two isolated implementers four milliseconds apart. Both read `build` and `tdd`. Their commits were `acc5e0e` and `3f74dbb`. Pi 2 worked on the examples in a separate checkout. |
| Review and prove | `debug` distinguished zero bytes from a valid empty array. `build` clarified the README. `review` inspected committed work after a tool improvement. Two more Tintin reviewers checked ownership, ancestry and the temporary dependency. `prove` inspected actual output streams and exit codes. |
| Reconsider and hand off | `improve` compared synthetic timing options and rejected one that lost records. `refactor` assessed an optional change without editing. `reflect` examined test evidence. `handoff` checked Git, claims and recovery. |

### What changed after testing

- The original read-only review saw a clean tree and no patch. I added an optional base commit to `piw_diff`. The reviewer then compared six files with `1086381` and cited the implementation. The tool resolves local commit IDs and rejects invalid and ambiguous inputs.
- Two preconditions stopped the README merge. Pi compared a full commit ID to a short one, then assumed a parallel branch descended from the new target. It checked Git after each failure, resolved the records and merged the documented changes. The launcher now distinguishes an unsuccessful command from an interruption and reports the failing line for ordinary Bash errors.
- A missing executable was initially reported as a failing behaviour test. The first wording change was insufficient. With the revised `tdd` skill, two fresh runs showed a runnable program producing empty stdout instead of `[]` plus LF. Each then passed the unchanged test. `team` now checks the common base and temporary substitutes. `prove` checks the streams and exit status independently. I published [the tested skill changes](https://github.com/trakflow/daily-skills/commit/8ae995a96a9cd07a89419c4d89389cf29eb9cc0b) and compared all 27 published files with the bundle.

### Independent verification

The combined suite passed 21 tests. I wrote a separate checker after assigning the work. It passed 73 serial CLI cases, 67 direct function checks and eight concurrent processes. A 50,000-row run returned 668,494 bytes of exact output. A conflicting final scan and an invalid final row each returned status 2 with empty stdout and exactly `INVALID` plus LF on stderr. This measures a local batch command. It does not establish production capacity.

The saved histories contained 178 Jev selections and 178 matching replies. The models were `gpt-6-luna` (132), `claude-haiku-5-5` (35) and `glm-5.3-flash` (11). All 38 worker replies used `gpt-6-luna`. Pi’s recorded response estimates totalled about $0.137, excluding separately billed routing. The billing dashboard may differ.

### Repeat the checks

On the test machine, open `piw shell crate-lab` from Windows. For a standalone copy, use the separate Crate Count ZIP in a disposable Node.js 24 environment. From the project root, run the following commands.

```sh
node --test
node acceptance.mjs .
```

The second command generates the inputs itself. It returns a nonzero exit status on a mismatch. Neither command needs a model request. Both project worktrees finished on `6e2f710` with no outstanding claims or recovery records.

## Daily Skills 0.1.1

On 15 December 2026 I tested [the published revision](https://github.com/trakflow/daily-skills/commit/b01ed15a1b10e0a43184865e35024ca198c40c3d) with Pi 1.10.0 and Tintin 0.27.0 in a disposable local sandbox. This release revises `build`, `handoff`, `review`, `spec`, `survey`, `team` and `tickets`.

| Check | Result |
| --- | --- |
| Release candidate | All seven changed skills passed live examples before publication. The repository checker validated the 25 skill files and the list of 39 behaviour cases. |
| Public release | All 25 explicit slash commands passed the live examples in separate conversations. The histories contained 64 assistant replies, 46 from `claude-haiku-5-5`, 17 from `gpt-6-luna` and one from `glm-5.3-flash`. |
| Loaded tools | The installed Pi loader expanded each skill once and exposed Tintin, `piw_claim`, `piw_recovery` and `piw_integrate` in a writer. Each invocation saw a synthetic recovery reminder. |
| Delegation and edits | `team` produced two distinct Tintin reviewer histories. The combined answer found the logging and refunded-order lines. The files stayed unchanged. For `tdd`, I reran the generated test against the original and final code. It failed with an assertion on the original and passed on the change. Separate Node checks exercised `build` and `refactor`. |
| Changed subject | I extended the test to summarise a refund calculation, then ask for an unrelated export plan in the same conversation. The first `tickets` attempt planned refunds. After the Pi extension labelled the current brief, `spec` and `tickets` each passed two consecutive runs. The drafts left the zero-match decision open. The public skill files stayed at the same revision. |
| Updates | Deleting one managed skill and changing another triggered repair at the same revision. An incomplete upstream revision left the installed files in place. `piw skills-status` reported the revision, integrity, upstream comparison and last successful online refresh. |
| Recovery | A live Pi request found a saved claim and an interrupted reviewer in a synthetic history. It inspected the Git command path and ran one local `piw_integrate` sequence. Separate Linux tests covered a killed integration supervisor, a competing writer, a failed command and interrupted workers. I stopped the disposable sandbox and restarted it through `piw sessions`. Windows still showed `ticket:771` and one unfinished operation. On relaunch, Pi displayed the warning again. This exercised a cold VM start with a simulated interrupted worker. I did not reboot Windows. |

These checks cover specific examples. They do not establish that Pi will always choose the intended skill, correctly understand every brief or finish a remote merge after a crash. I used synthetic inputs, no live customer files and no live publication targets for the Pi examples.

## Earlier interactive run with 0.1.0

On 15 December 2026 I tested [Trakflow Daily Skills 0.1.0](https://github.com/trakflow/daily-skills/tree/c853b635d82eed3c0fbb9a5a81cee01df967ec8c) with Pi 1.10.0 and Tintin 0.27.0 in a disposable local Docker sandbox. The launcher uses WezTerm 20261212. An initial direct launch hit the older Windows PATH version. The managed terminal reattached to the running review and the rest of the tests used that build.

### What I verified

- **Discovery.** Pi loaded all 25 Daily Skills exactly once. I compared each expanded slash command with its installed Markdown before inference. Pi also displayed Tintin’s separate `workflow-authoring` skill.
- **Real requests.** In the interactive tab I used `review`, `team`, `prove`, `grill`, `survey` and `tickets`. A Tintin worker read `build` and `tdd` directly. A second WezTerm tab ran 19 short examples through Pi’s print mode in separate conversations. Some checks overlapped. I repeated cases where the first answer fell short.
- **Routing.** I paired each conversation’s saved Jev choices with its assistant responses in order. The 60 interactive and worker replies and 41 example and retry replies all matched. The histories recorded 79 calls to `claude-haiku-5-5` and 22 to `gpt-6-luna`. The usage estimates summed to about $0.069, excluding any separately billed routing. This is one run.
- **Scope.** All inputs were synthetic. The review repository had no remote. No ticket was published and no survey was sent. These examples check one behaviour per skill. They do not establish that Pi always selects the right skill on its own.

### The six Tintin workers

| Request | What ran | Evidence |
| --- | --- | --- |
| Review two concerns in parallel | Two `piw-reviewer` workers | Both read `review`. Their histories started 16 ms apart. They found the log at `totals.js:2` and the refunded amount at line 3. The checkout stayed clean. |
| Fix the defects with one worker | One `piw-implementer` | The worker read `build` and `tdd` in a separate worktree. The new test failed with 500 instead of 0. All three tests then passed. Pi fast-forwarded `task/daily` to `c888ffb`. Only the source and test changed. |
| Split the follow-up review by ownership | Three `piw-reviewer` workers | I asked `team` to cover requirements, standards and missing edge cases without naming Tintin. Two started together. The third started after a slot opened. The review identified missing coverage for an empty list. No edits followed. |

Tintin supplied the workers. The individual skills also worked in a single conversation. Worker histories contained 27 replies, including 21 from `gpt-6-luna` and six from `claude-haiku-5-5`. I checked the integration branch independently and found only the original checkout after the worker finished.

### Behaviour by skill in 0.1.0

| Skill | Observed result |
| --- | --- |
| `what` | Explained provisional approval and kept the condition that revokes it. |
| `why` | Kept the original midnight schedule unexplained. It looked for extra records even though the supplied note covered only a later change. |
| `how` | Checked for existing order IDs before retrying an import and explained how to verify the final set. |
| `teach` | Gave a duplicate-charge exercise and waited for an answer. |
| `grill` | Asked whether a partial refund reduces the counted amount or excludes the order. Left the agreed time limit alone. |
| `map` | Identified consumers and their tools as prerequisites to choosing an export format. |
| `survey` | The short run reused one questionnaire. A follow-up drafted separate Support and Finance questions around the same example. |
| `prototype` | Proposed a seven-day, 700-edit offline experiment and explained which device conditions remained untested. |
| `compare` | The short run assumed a lost receipt ruled out self-service. The repeat used common criteria and labelled assumptions. |
| `challenge` | Demonstrated a duplicate across offset-based pages after an insertion. |
| `guide` | Asked what was visible before the workspace decision and waited. |
| `team` | Coordinated the three review areas and the separate implementation request described above. |
| `solve` | Proposed a small sample and one-to-one matches, routing ambiguous ledger rows for review. |
| `improve` | Rejected a faster run that lost a row and a complete run below the improvement threshold. |
| `reflect` | Recommended a multi-page regression test without changing files. |
| `handoff` | Initially inferred that batches 1–7 were verified. On repeat it limited that claim to batch 7 and flagged batch 8 for inspection before retry. |
| `triage` | Distinguished the ready typo from an urgent refund blocked on a Finance decision. |
| `spec` | A repeat kept all filtered IDs and page preservation as acceptance criteria and empty results undecided. |
| `tickets` | Initially tried to perform an export and drafted unrelated refund work. After the planning guidance changed, a fresh conversation drafted one local export ticket and kept zero matches undecided. The earlier conversation still repeated its old interpretation after `/reload`. |
| `build` | The worker kept the change to the two requested files and verified the result. |
| `debug` | Distinguished repeated charges from duplicate notifications using charge and event IDs. No edits. |
| `tdd` | The worker’s test output showed two passes and one failure before the fix, then three passes. |
| `refactor` | Removed redundant branches. Independent checks on 11 inputs confirmed the original rounding behaviour, including negative values. |
| `review` | Both planted defects were identified with file and line evidence. |
| `prove` | Calling the exported function returned 0 and 125 cents, with no logging. I repeated the checks independently and verified the empty list too. |

## Repeat the checks

Run [the command-expansion check](../tests/pi-skills.sh) inside a disposable configured sandbox with `bash tests/pi-skills.sh`. It stops before a model request. To try the [paid examples](../tests/daily-examples.py), run `python3 tests/daily-examples.py --live` there, or append selected names such as `survey tickets`. Inspect the output files against the [upstream cases](https://github.com/trakflow/daily-skills/blob/b01ed15a1b10e0a43184865e35024ca198c40c3d/tests/cases.md). The runner writes answers, error output, histories and `checks.json` in a temporary directory. A failed check returns a nonzero exit code. Read the responses as well, since a phrase match cannot establish the meaning of an answer.

For interactive work, use a writer tab. The dedicated review tab excludes delegation. Use `/reload` to refresh resources and `/new` to start an unrelated brief with fresh conversation history.
