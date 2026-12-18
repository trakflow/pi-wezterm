// Per-sandbox Pi resources. Keep local edits and unrelated user settings intact.
import { existsSync, lstatSync, mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { createHash, randomBytes } from "node:crypto";
import { execFileSync } from "node:child_process";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { publish } from "./router.js";
import { registerSearch } from "./search.js";
import { registerReviewDiff } from "./workspace.js";
import { skillContext, planningGuidance } from "./skills.mjs";

const pkg = "@tintinweb/pi-subagents";
const managed = "<!-- Managed by Pi WezTerm -->";
const defaults = {
  maxConcurrent: 3, maxConcurrentForeground: 2, rememberAgents: true,
  sessionLayout: "per-parent", worktreeIsolation: true, widgetMode: "all",
  reportUsage: true, showModel: true, showCost: true,
};

// Custom roles start with their own prompt. Keep these checks in both role files.
const outputChecks = "Check each final output independently, including how groups combine. Choose inputs where the fallback favours the opposite outcome. Trace boundary values through calculations and output formatting. " +
  "Make group order disagree with overall order when both matter. Compute both outcomes before proposing a test. Discard examples where both rules give the same answer. For growing totals, trace individually valid inputs whose result crosses a formatting limit. ";
const roles = {
  "piw-reviewer": {
    previousHashes: [
      "5deb5bcce1cd75ce94522ef3fac6ac6b3f66e00484430d8f78f8639d8eaea2d9",
      "6b96cbf32e3591401e765de3437f6913d4e973d0c8d17a4e1843e4aabf500a80",
      "4a4fb7bb76c919310a4d93e820b2a74f44d57e3d3c93c17373e8c187ff0e11c4",
      "164843ed33e752f896c958c3b57120580bd9df1821f9589b5dffa37143d6a098",
      "f9fa45f2ab94a7d7cec0d150e05cc5e98352a2e350e54caa004d77507a99d494",
      "b84bbd5f443dbbd5e22caf5c5cfd12bfd37ec254779207039845d79e0b885ed3",
      "e3425de36b1de86501ccb2a13d7dea4cbae8a058da34a211f6bfc2d8962c3b96",
    ],
    description: "Review one axis of a diff, such as standards or specification. Return findings without editing files.",
    // The MCP extension can reactivate Code Mode after Tintin narrows the tool set.
    // Skip its startup in reviewers only. Keep Pi WezTerm loaded for Jev and piw_diff.
    // Tintin gives the role file priority over the Agent call. Let the caller choose
    // whether to wait for a result or continue while the reviewer runs.
    options: "isolation: off\nexclude_extensions: builtin:mcp\ntools: read, grep, find, ls, ext:piw-tintin/piw_diff",
    body: "Review only the requested axis. Use piw_diff with the supplied base commit ID to inspect changes and verify HEAD. Omit base for pending edits only. Do not run project code, tests, probes, setup or installs. Compare the writer's test command, revision and result with the diff and tests. Report what that evidence covers and flag missing or stale results. " +
      "For requirements review, flag missing acceptance rules instead of inferring them from the implementation. " + outputChecks +
      "Where rules compete, trace the tests with their priority reversed. Report which assertion distinguishes the outcomes or, if no assertion would fail, give the writer a distinguishing input and the expected result from the specification. " +
      "Verify each path:line against numbered grep results in the reviewed checkout. Cite the exact assertion and check which earlier assertions would still pass. Label predicted failures as predictions. " +
      "Give the writer any checks to run. Cite files and lines. Do not make changes.",
  },
  "piw-implementer": {
    previousHashes: [
      "7df81a8e83fa64f47688c7eea7868fce276dc7a96645fb8dac3bfbb903f851ab",
      "ce7b57c50ea2646a95a54928e62b515fcf5d8345b3ca7bcd0513f5467637e2f6",
      "a9c6555bef54d202e8c322e3618a5721c4f49c83d0e543b5f9ea88b64c1e0594",
      "02f9897b1929b49b9cb712d626efafe759a5b283dad199a69a859369a10786b3",
    ],
    description: "Implement an independent feature or ticket, including tests and documentation, in a separate Git worktree.",
    options: "isolation: worktree\ndisallowed_tools: Agent, SubagentWorkflow, piw_claim, piw_integrate",
    body: "Work only in your assigned Git worktree. Follow the requirements and repository conventions. Do not delegate, merge, push or publish. Leave shared records and overlapping files to the coordinator. " +
      outputChecks + "Where rules compete, hold higher-priority conditions equal and choose inputs where reversing the next two priorities changes the result. Assert the exact result from the requirements. Check which assertion would fail under the alternative. " +
      "Test and commit only your scoped changes. Return the branch, full commit ID, changed files, test results and any unfinished work to the coordinating session, which handles merging and pushing.",
  },
};

function readJson(path) {
  if (!existsSync(path)) return {};
  const data = JSON.parse(readFileSync(path, "utf8"));
  if (!data || typeof data !== "object" || Array.isArray(data)) throw Error("Expected a JSON object at " + path);
  return data;
}

function save(path, text, marker) {
  if (existsSync(path)) {
    const old = readFileSync(path, "utf8");
    if (old === text) return;
    if (marker && !old.includes(marker)) throw Error("Existing user file preserved: " + path);
  }
  const tmp = path + "." + randomBytes(8).toString("hex") + ".tmp";
  writeFileSync(tmp, text, { flag: "wx", mode: 0o600 });
  renameSync(tmp, path);
}

export function installed(dir) {
  const packages = readJson(join(dir, "settings.json")).packages ?? [];
  const sources = packages.map(p => typeof p === "string" ? p : p.source);
  const spec = "npm:" + pkg;
  const linked = sources.some(s => s === spec || s?.startsWith(spec + "@"));
  if (!linked && sources.some(s => /(?:^npm:|\/)pi-subagents(?:@|$)/.test(s))) {
    throw Error("Another subagent extension is installed. Resolve the conflict before installing Tintin.");
  }
  const entry = readJson(join(dir, "npm/node_modules", pkg, "package.json"));
  if (linked && entry.name === pkg && existsSync(join(dir, "npm/node_modules", pkg, "src/index.ts"))) return entry.version;
  return false;
}

export function configure(dir) {
  const settings = join(dir, "subagents.json");
  const previous = readJson(settings);
  const merged = { ...defaults, ...previous };
  if (Object.keys(defaults).some(k => !Object.hasOwn(previous, k))) {
    save(settings, JSON.stringify(merged, null, 2) + "\n");
  }
  for (const folder of ["agents", "extensions"]) mkdirSync(join(dir, folder), { recursive: true });
  for (const [name, role] of Object.entries(roles)) {
    const file = join(dir, "agents", name + ".md");
    // Upgrade only an exact copy of a previously shipped role. Preserve /agents edits.
    const old = lstatSync(file, { throwIfNoEntry: false });
    if (old && (!old.isFile() || old.nlink !== 1 ||
      !role.previousHashes.includes(createHash("sha256").update(readFileSync(file)).digest("hex")))) continue;
    save(file, ["---", "name: " + name, "description: " + JSON.stringify(role.description),
      "model: jev/auto", "inherit_context: false", "skills: true", "extensions: true",
      role.options, "---", "", role.body, ""].join("\n"));
  }
  const target = join(dirname(fileURLToPath(import.meta.url)), "tintin.mjs");
  save(join(dir, "extensions/piw-tintin.js"), "// " + managed + "\nexport { default } from " +
    JSON.stringify(target) + ";\n", "// " + managed);
  return merged;
}

export function trackWorkers(pi, emit, env = process.env) {
  const running = new Map();
  const dir = env.PIW_HISTORY_DIR && env.PIW_RUN_ID && join(env.PIW_HISTORY_DIR, ".piw-recovery");
  const update = () => emit("PIW_AGENTS", String(running.size));
  function record(id, state) {
    if (!dir) return;
    const { path, data } = running.get(id);
    try {
      if (state === "completed") rmSync(path, { force: true });
      else {
        mkdirSync(dir, { recursive: true, mode: 0o700 });
        save(path, JSON.stringify({ ...data, state }));
      }
    } catch { console.warn("Cannot update Pi worker recovery history. Check worker results manually."); }
  }
  const clear = () => {
    for (const id of running.keys()) record(id, "interrupted");
    running.clear();
    update();
  };
  pi.events.on("subagents:ready", clear);
  pi.events.on("subagents:disposed", clear);
  pi.events.on("subagents:started", event => {
    if (!event?.id || running.has(event.id)) return;
    running.set(event.id, dir && {
      path: join(dir, "worker-" + randomBytes(8).toString("hex") + ".json"),
      data: { kind: "worker", run: env.PIW_RUN_ID, workerId: event.id, role: event.type,
        started: Math.floor(Date.now() / 1000) },
    });
    record(event.id, "running");
    update();
  });
  for (const key of ["completed", "failed"]) {
    pi.events.on("subagents:" + key, event => {
      if (!running.has(event?.id)) return;
      record(event.id, key);
      running.delete(event.id);
      update();
    });
  }
}

// A parent's editable Python install can shadow a worker when the interpreter
// starts in tests/ or scripts/. Resolve each session separately. Tintin shares
// one Node process, so changing process.env or process.cwd would race siblings.
function linkedCheckout(cwd) {
  if (!cwd) return;
  let root = cwd;
  while (root !== dirname(root)) {
    const dot = lstatSync(join(root, ".git"), { throwIfNoEntry: false });
    if (dot) {
      if (!dot.isFile() || root.includes(":") || /[\r\n]/.test(root)) return;
      try {
        const [dir, common] = execFileSync("git", ["-C", root, "rev-parse", "--path-format=absolute",
          "--git-dir", "--git-common-dir"], { encoding: "utf8", timeout: 3000, stdio: ["ignore", "pipe", "ignore"] })
          .trimEnd().split(/\r?\n/);
        if (common && dir !== common) return root;
      } catch { /* A stale gitfile is not a usable worktree. */ }
      return;
    }
    root = dirname(root);
  }
}

function scopeWorkerShell(pi) {
  const bin = join(dirname(fileURLToPath(import.meta.url)), "commands", "worker");
  let lastCwd, root;
  pi.on("tool_call", (event, ctx) => {
    if (event.toolName !== "bash" || typeof event.input?.command !== "string") return;
    if (lastCwd !== ctx.cwd) {
      root = linkedCheckout(ctx.cwd);
      lastCwd = ctx.cwd;
    }
    if (!root) return;
    const src = join(root, "src");
    const paths = lstatSync(src, { throwIfNoEntry: false })?.isDirectory() ? [src, root] : [root];
    const quoted = "'" + paths.join(":").replaceAll("'", "'\\''") + "'";
    const prefix = "export PIW_PYTHON_ROOTS=" + quoted + "\n" +
      'export PYTHONPATH="$PIW_PYTHON_ROOTS${PYTHONPATH:+:$PYTHONPATH}"\n' +
      "export PATH='" + bin.replaceAll("'", "'\\''") + "':\"$PATH\"\n";
    if (!event.input.command.startsWith(prefix)) event.input.command = prefix + event.input.command;
  });
}

// Tintin gives each child a fresh system prompt. Detect its own checkout,
// including sessions launched in subfolders. Never execute config on discovery.
export function projectTools(cwd) {
  for (let dir = cwd; dir && dir !== dirname(dir); dir = dirname(dir)) {
    const config = ["mise.toml", ".mise.toml"].find(name => existsSync(join(dir, name)));
    if (config) return "This checkout uses " + config + ". Follow the mise guidance in your own checkout. " +
      "Inspect the config and lock as text. Writers then read the output of mise trust --show. Reviewers must not install or trust anything. " +
      "Reviewers inspect the writer's test evidence and leave execution to the writer. Never substitute a system runtime for a project pin. " +
      "If untrusted, writers and implementers may trust only the inspected file with mise trust ./" + config + " after checking its sources and hooks. " +
      "Writers and implementers use " + (existsSync(join(dir, "mise.lock")) ? "mise lock --check, mise install --locked and MISE_LOCKED=1 " : "") +
      "mise exec -- <command> for project checks. Verify mise current and your test import paths.";
    if (existsSync(join(dir, ".git"))) break;
  }
  return "";
}

export default function tintin(pi) {
  trackWorkers(pi, publish);
  scopeWorkerShell(pi);
  pi.on("tool_result", event => {
    if (event.isError || event.content?.length !== 1) return;
    const [part] = event.content;
    if (part?.type !== "text" || typeof part.text !== "string") return;
    // Both queued and immediately started workers use status "background".
    // Confirm the acknowledgement and ID before adding the reminder.
    if (event.toolName === "Agent") {
      const id = event.details?.agentId;
      const note = "Tintin accepted this job. Check its ID with get_subagent_result. Do not duplicate it while queued or running.";
      if (event.details?.status === "background" && typeof id === "string" && id &&
          part.text.startsWith("Agent queued in background.\nAgent ID: " + id + "\n") && !part.text.endsWith(note)) {
        return { content: [{ ...part, text: part.text + "\n" + note }] };
      }
      return;
    }
    // Tintin 0.27 reports a refused steer as ordinary text. An accepted
    // message waiting for session initialization has a different response.
    if (event.toolName !== "steer_subagent") return;
    const id = event.input?.agent_id;
    if (typeof id !== "string") return;
    const refused = 'Agent "' + id + '" is not running (status: queued). Cannot steer a non-running agent.';
    if (part.text === refused) return { isError: true };
  });
  pi.on("context", skillContext);
  pi.on("session_start", () => {
    // Tintin builds its own loader. Parent CLI --extension arguments do not
    // populate a child's tool list. The parent already has the search tool.
    const tools = pi.getAllTools();
    if (!tools.some(t => t.name === "web_search")) {
      registerSearch(pi);
      if (!tools.some(t => t.name === "piw_diff")) registerReviewDiff(pi);
    }
  });
  pi.on("before_agent_start", (event, ctx) => {
    const planning = planningGuidance(event.prompt);
    if (planning) return { systemPrompt: event.systemPrompt + planning };
    const project = projectTools(ctx?.cwd);
    const prompt = event.systemPrompt + (project ? "\n" + project : "");
    if (!pi.getActiveTools().includes("Agent")) return project ? { systemPrompt: prompt } : undefined;
    return { systemPrompt: prompt + "\n" + [
      "Daily Skills and Tintin are available without a special request.",
      "When combining reviews, verify each path:line against numbered source in the current checkout (nl -ba or grep -n). Match the cited operation, correct inaccurate references and flag unresolved locations. Separate predicted failures from executed checks. Only report a check as run when you have its command and result.",
      "When building a new project, the coordinator prepares shared setup first. If allowed, initialise local Git where needed. Inspect mise trust --show, review and trust only the new config, run mise lock to create the lock, inspect it, then run mise lock --check and mise install --locked. Include mise.toml and mise.lock in the initial commit before dispatch. Worker worktrees inherit only committed files.",
      "For new Python projects configure an ignored, checkout-relative .venv in mise.toml before locking.",
      "After the first commit, reassess delegation before writing feature tests. Assign independent modules and their tests to separate owners even when they share an entry point. Keep shared files and integration with the coordinator.",
      "Coordinating writers only: for two or more substantial, independently testable changes with distinct file ownership, default to dispatching Agent with subagent_type piw-implementer in background worktrees before you start coding.",
      "Keep small fixes and tightly coupled work local. Respect explicit instructions, available capacity, isolation constraints and coordination cost.",
      "Before sending parallel Agent calls, check the requested worker count and map each assignment to one owner. Send one call per assignment. Keep all checks for that owner together. Check for duplicates in the same batch and among queued or running workers.",
      "For parallel reviews, set run_in_background: true on each piw-reviewer call and send them in the same batch before waiting for results. Reviewers have no shell. Ask them to compare the piw_diff HEAD with the supplied commit ID and find line numbers independently.",
      "Respect turn budgets. Unless a task or budget requires a cap, omit max_turns for implementers so they can inspect, test, commit and report. If interrupted, check Tintin's saved branch and test evidence before reassigning work.",
      "Queued workers start from HEAD when a slot opens. Keep HEAD at the promised base until their worktrees exist, or dispatch in batches with verified bases.",
      "Use steer_subagent only once a worker is running. A refusal while queued means nothing was delivered. Recheck the worker and send any still-needed instruction once it starts. Never repeat an accepted message pending session initialization.",
      "Keep working on unassigned files. Exploration and read-only piw-reviewer checks do not implement features.",
      "Tell early reviewers which components are still in other worktrees. Review the combined behaviour after integration.",
      "Use fresh contexts and omit model overrides for Jev. Pass relevant requirements, repository instructions, skill paths, owned files and acceptance checks. Include the comparison base for review.",
      "A piw-reviewer cannot see the original request or earlier tests. For requirements review include the relevant acceptance rules in full or cite their source in the checkout. A feature list loses the details. In every review assignment copy the actual base and tested commit IDs from Git, describe pending edits and supply the exact locked check command and result (counts or failures), or say what was not run. Omit secrets. Assign reviewers read-only source and Git inspection only. The writer runs any new checks, including tests and mutations in temporary copies.",
      "The coordinator owns claims, checks returned commits, integrates sequentially with piw_integrate, verifies the combined result and handles any authorised publication. Workers do not delegate further.",
      "Even when working alone, check competing rules before finishing. Recalculate a reviewer's examples and compare both outcomes. Test the integrated public interface. Check the scope of grouped results by making group order disagree with overall order. Combine valid inputs so the result crosses an output representation limit. Verify the exact value and type after parsing the response.",
    ].join(" ") };
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const dir = process.env.PI_CODING_AGENT_DIR;
  const version = installed(dir);
  if (process.argv[2] === "check") {
    if (!version) process.exitCode = 3;
  } else if (process.argv[2] === "configure" && version) {
    const cfg = configure(dir);
    console.log("Tintin " + version + " ready (" + cfg.maxConcurrent + " background, " +
      cfg.maxConcurrentForeground + " foreground, " + cfg.sessionLayout + " history).");
  } else throw Error("Tintin package not found in the guest Pi installation.");
}
