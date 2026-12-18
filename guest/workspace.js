// Only the parent publishes pane status. Workers use the parent's session number.
import { execFileSync } from "node:child_process";
import { openSync, readSync, closeSync, lstatSync, constants } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath } from "node:url";

const helper = fileURLToPath(new URL("./worktrees.py", import.meta.url));
const coordinator = fileURLToPath(new URL("./coordination.py", import.meta.url));
const options = { encoding: "utf8", timeout: 5000, stdio: ["ignore", "pipe", "pipe"] };
const readers = ["read", "find", "grep", "ls", "piw_diff"];

export function workspaceLabel(mode, folder) {
  let branch;
  try {
    branch = execFileSync("git", ["-C", folder, "branch", "--show-current"], options).trim();
    if (!branch) branch = execFileSync("git", ["-C", folder, "rev-parse", "--short", "HEAD"], options).trim();
  } catch { branch = ""; }
  const tag = mode === "review" ? "REVIEW" : mode === "task" ? "TASK" : "";
  return [tag, branch.replace(/[^A-Za-z0-9._/-]/g, "_").slice(0, 96)].filter(Boolean).join(" ") || "SHARED";
}

function result(text) {
  return { content: [{ type: "text", text }], details: {} };
}

function untrackedPreview(path) {
  let fd;
  try {
    if (!lstatSync(path).isFile()) return "[link or non-regular file skipped]";
    fd = openSync(path, constants.O_RDONLY | (constants.O_NOFOLLOW || 0));
    const buf = Buffer.alloc(8193);
    const length = readSync(fd, buf);
    const sample = buf.subarray(0, Math.min(length, 8192));
    if (sample.includes(0)) return "[binary file skipped]";
    return sample.toString("utf8") + (length > 8192 ? "\n[file truncated]" : "");
  } catch { return "[file unavailable]"; }
  finally { if (fd !== undefined) closeSync(fd); }
}

export function reviewChanges(cwd, base) {
  if (base !== undefined && (typeof base !== "string" || !/^[0-9a-f]{7,64}$/i.test(base))) {
    throw Error("Use a local base commit ID of 7 to 64 hex digits.");
  }
  const git = (...args) => {
    try {
      return execFileSync("git", ["-c", "core.fsmonitor=false", "--no-optional-locks", "-C", cwd, ...args],
        { ...options, maxBuffer: 256 * 1024,
          env: { ...process.env, GIT_NO_LAZY_FETCH: "1", GIT_TERMINAL_PROMPT: "0" } });
    } catch (e) {
      if (e.code === "ENOBUFS") return e.stdout + "\n[truncated]";
      throw e;
    }
  };
  let root;
  try { root = git("rev-parse", "--show-toplevel").replace(/\r?\n$/, ""); }
  catch { return "No Git checkout available. Use the inspection tools to read files directly."; }
  cwd = root;
  let text = git("status", "--short", "--branch", "--untracked-files=all");
  const diff = (...args) => git("diff", "--no-ext-diff", "--no-textconv", ...args, "--");
  let head;
  try { head = git("rev-parse", "--verify", "--quiet", "HEAD").trim(); } catch (e) { if (e.status !== 1) throw e; }
  if (head) text += "HEAD " + head + "\n";
  if (base !== undefined) {
    let commit;
    try {
      // Disambiguate object IDs directly. Even a hexadecimal branch name must
      // never shadow a short commit ID or be treated as an option or path.
      const ids = git("rev-parse", "--disambiguate=" + base.toLowerCase()).trim().split("\n");
      if (ids.length !== 1 || !/^(?:[a-f0-9]{40}|[a-f0-9]{64})$/.test(ids[0])) throw Error();
      // rev-parse of an annotated release tag returns the tag object itself.
      // Peel only the validated object ID and require a commit at the end.
      commit = git("rev-parse", "--verify", ids[0] + "^{commit}").trim();
    } catch { throw Error("Unknown, ambiguous or non-commit base. Supply an unambiguous local commit ID."); }
    text += "\nComparing " + commit + " with the current working tree (including local edits)\n" + diff(commit);
  } else {
    text += head ? diff("HEAD") : "\nStaged before the first commit\n" + diff("--cached") + "\nUnstaged\n" + diff();
  }
  const paths = git("ls-files", "--others", "--exclude-standard", "-z").split("\0");
  paths.pop(); // Ignore an incomplete last path if Git exceeded the buffer.
  for (const path of paths) {
    if (text.length >= 32000) return text.slice(0, 32000) + "\n[truncated]";
    text += "\nUntracked " + JSON.stringify(path) + "\n" + untrackedPreview(resolve(root, path)) + "\n";
  }
  return text.length > 32000 ? text.slice(0, 32000) + "\n[truncated]" : text;
}

export function registerReviewDiff(pi) {
  pi.registerTool({
    name: "piw_diff", label: "Review changes",
    description: "Show Git status, HEAD, tracked changes and bounded previews of new text files. Set base to a local commit ID to include committed changes since that commit. Defaults to pending edits, including before the first commit.",
    parameters: { type: "object", properties: {
      base: { type: "string", pattern: "^[0-9a-fA-F]{7,64}$", description: "Unique local commit or annotated tag hash, full or abbreviated." },
    }, additionalProperties: false },
    async execute(_id, { base }, _signal, _update, ctx) {
      return result(reviewChanges(ctx.cwd, base));
    },
  });
}

export function registerWorkspace(pi, emit, env = process.env) {
  const number = env.PIW_SESSION;
  if (!/^[1-9][0-9]{0,7}$/.test(number || "")) return;
  const mode = env.PIW_WORK_MODE;
  const review = mode === "review";
  const managed = !review && env.PIW_HISTORY_DIR && env.PIW_RUN_ID;
  function recovery(action = "list", id) {
    if (!["list", "resolve"].includes(action)) throw Error("Invalid recovery action");
    const args = ["-B", coordinator, "recovery", action];
    if (action === "resolve") {
      if (!/^(?:worker|integration)-[a-f0-9]{16}$/.test(id || "")) throw Error("An exact recovery ID is required");
      args.push(id);
    }
    try {
      return JSON.parse(execFileSync("python3", args, { ...options, env }).trim());
    } catch (e) {
      throw Error(e.stderr?.trim() || "Check session history before repeating work.");
    }
  }
  function reminder() {
    if (!managed) return "";
    try {
      const { claims, unfinished } = recovery();
      if (!claims.length && !unfinished.length) return "";
      return "Pi " + number + " has " + claims.length + " saved claim" + (claims.length === 1 ? "" : "s") +
        " and " + unfinished.length + " unfinished operation" + (unfinished.length === 1 ? "" : "s") +
        ". Check piw_recovery and verify progress before repeating work.";
    } catch { return "Recovery history unavailable. Check claims, workers and Git before repeating work."; }
  }
  const update = (_event, ctx) => {
    if (emit) emit("PIW_BRANCH", workspaceLabel(mode, ctx.cwd));
  };
  pi.on("session_start", (event, ctx) => {
    update(event, ctx);
    if (review) pi.setActiveTools(readers);
    const notice = reminder();
    if (notice && ctx.hasUI) ctx.ui.notify(notice, "warning");
    if (ctx.hasUI && mode === "shared" && number !== "1") {
      ctx.ui.notify("Shared folder · no Git checkout found. New edits here are visible to other sessions.", "warning");
    }
    if (ctx.hasUI && (review || mode === "task")) {
      ctx.ui.notify(review ? "Shared review · inspection tools only" :
        "Task checkout · starts from a commit, excluding the original folder’s uncommitted edits.", "info");
    }
  });
  pi.on("agent_end", update);
  pi.on("before_agent_start", (event, ctx) => {
    const label = workspaceLabel(mode, ctx.cwd);
    if (emit) emit("PIW_BRANCH", label);
    const guidance = review ?
      "Inspect the shared checkout only. Use piw_diff to see changes. Pass base for a review since a specific commit. Report findings with paths and lines. No writes, delegation or shell commands." :
      "Work only in your assigned checkout. Inspect git status. A TASK starts at the source commit, excluding uncommitted edits. In a SHARED folder coordinate overlapping edits with other writers. " +
      "As coordinating writer, test, commit, push and merge completed task work without waiting for approval, following the user's scope, repository workflow and required checks. Do not force-push, switch another session's branch or discard unrelated work. " +
      "Before starting a tracked ticket, editing a shared spec or assigning an ADR number, use piw_claim to claim its stable ID. " +
      "Use ticket:42, spec:refunds or adr:17. If owned by another Pi, stop and coordinate. Keep claims across turns and release after integration or handoff. " +
      "Pass these assignments to Tintin workers. A worktree shares ports, databases and credentials. Check other writers before touching shared resources.";
    const integration = managed ? " Use piw_integrate in the repository for the final target check, merge, tests and push. " + reminder() : "";
    return { systemPrompt: event.systemPrompt + "\nPi " + number + " · " + label + ". " + guidance + integration };
  });

  if (review) {
    pi.on("tool_call", event => {
      if (!readers.includes(event.toolName)) return { block: true, reason: "Shared Pi review permits inspection only." };
    });
    registerReviewDiff(pi);
    return;
  }
  if (managed) {
    pi.registerTool({
      name: "piw_recovery", label: "Inspect interrupted work",
      description: "List this session's claims and unfinished integrations or workers. Resolve an exact ID only after verifying the outcome. Claims are independent.",
      parameters: {
        type: "object", additionalProperties: false, required: ["action"],
        properties: { action: { type: "string", enum: ["list", "resolve"] }, id: { type: "string" } },
      },
      async execute(_id, { action, id }) { return result(JSON.stringify(recovery(action, id))); },
    });
    pi.registerTool({
      name: "piw_integrate", label: "Integrate under the repository lock",
      description: "Run one foreground Bash sequence in a Git checkout under the common repository lock. Recheck the target, integrate, test and publish in order. Stop on failure. Retry only after verifying the current state.",
      parameters: {
        type: "object", additionalProperties: false, required: ["command"],
        properties: { command: { type: "string", minLength: 1 }, directory: { type: "string" } },
      },
      async execute(_id, { command, directory }, signal, _update, ctx) {
        const res = await pi.exec("python3", ["-B", coordinator, "integrate", command],
          { cwd: resolve(ctx.cwd, directory || "."), signal, timeout: 600000 });
        const output = [res.stdout, res.stderr].filter(Boolean).join("\n").slice(-32000);
        if (res.killed || signal?.aborted) throw Error("Integration interrupted. Inspect piw_recovery.\n" + output);
        if (res.code !== 0) throw Error("Integration failed (exit " + res.code + ").\n" + output);
        return result(output || "Integration finished.");
      },
    });
  }
  pi.registerTool({
    name: "piw_claim", label: "Coordinate Pi tasks",
    description: "List, claim or release a sandbox-wide ticket, spec or ADR. Claims survive restarts. Example keys: ticket:42, spec:refunds, adr:17.",
    parameters: {
      type: "object", additionalProperties: false, required: ["action"],
      properties: {
        action: { type: "string", enum: ["list", "claim", "release"] },
        key: { type: "string", maxLength: 128 },
      },
    },
    async execute(_id, {action, key = ""}) {
      if (!["list", "claim", "release"].includes(action)) throw Error("Unknown claim action");
      try {
        return result(execFileSync("python3", [helper, action, number, key], options).trim());
      } catch (e) {
        throw Error(e.stderr?.trim() || "Cannot check ownership. Stop before editing this record.");
      }
    },
  });
}
