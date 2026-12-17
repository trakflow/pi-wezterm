// Pi WezTerm runs this under the guest launch lock. Only Markdown can enter the skill tree.
import { execFileSync } from "node:child_process";
import { createHash, randomBytes } from "node:crypto";
import { lstatSync, mkdirSync, readFileSync, readdirSync, readlinkSync, renameSync, rmSync,
  symlinkSync, unlinkSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { pathToFileURL } from "node:url";

const upstream = "https://github.com/trakflow/daily-skills.git";
const bundled = new URL("./daily-skills.json", import.meta.url);
const skillFile = /^skills\/([a-z][a-z0-9-]*)\/SKILL\.md$/;
const notices = ["NOTICE.md", "SOURCES.md", "LICENSE", "LICENSE.md"];
const required = "build challenge compare debug grill guide handoff how improve map prototype prove refactor reflect review solve spec survey tdd teach team tickets triage what why".split(" ");
const digest = text => createHash("sha256").update(text).digest("hex");
const stat = path => lstatSync(path, { throwIfNoEntry: false });

// Pi expands an explicit skill into a <skill> block followed by the user's brief.
// Keep this turn-specific. Do not promote any user or repository text to system instructions.
export function planningGuidance(prompt = "") {
  const skill = /^<skill name="(tickets|spec)" location="\/root\/\.pi\/agent\/skills\/daily-skills\/\1\/SKILL\.md">/.exec(prompt);
  if (!skill || !prompt.includes("</skill>")) return "";
  return "\nDaily Skills planning turn (" + skill[1] + "). The text after </skill> is the current feature brief. " +
    "When asked for a draft, produce it in this reply. Treat action verbs in the brief as requirements to document. " +
    "A description of desired behaviour is sufficient, even for an unnamed feature that does not exist yet. " +
    "Derive a short title from that behaviour. Use project files or previous topics only when relevant to this brief. " +
    "Leave missing details and undecided cases as open questions after the draft. Do not invent requirements or delay the draft for answers. " +
    (skill[1] === "tickets" ? "Start a local draft with T1 and group the checks for one user action together." : "");
}

// Label the brief in the model's copy of the latest explicit planning request.
// Keep the history intact for follow-ups such as "split the spec above".
export function planningContext({ messages }) {
  const i = messages.findLastIndex(m => m.role === "user");
  if (i < 0) return;
  const message = messages[i];
  const content = Array.isArray(message.content) ? message.content : [];
  const first = content[0];
  if (first?.type !== "text" || !planningGuidance(first.text)) return;
  const end = first.text.indexOf("</skill>") + "</skill>".length;
  const brief = first.text.slice(end).trim();
  if (!brief || brief.startsWith("Current request for this skill:\n")) return;
  const text = first.text.slice(0, end) + "\n\nCurrent request for this skill:\n" + brief +
    "\n\nBase the answer on the request above. If it describes a feature, use that feature for the title and checks even if the earlier conversation and files concern a different task. Use earlier work when the request refers back to it.";
  const copy = messages.slice();
  copy[i] = { ...message, content: [{ ...first, text }, ...content.slice(1)] };
  return { messages: copy };
}

export function validate(files) {
  let count = 0;
  for (const [path, body] of Object.entries(files)) {
    if (typeof body !== "string" || !body.trim() || body.includes("\0")) throw Error("Invalid skill content");
    if (notices.includes(path)) continue;
    const name = skillFile.exec(path)?.[1];
    const header = body.replaceAll("\r\n", "\n").match(/^---\n([\s\S]*?)\n---\n[\s\S]*\S/);
    if (!name || !header || !header[1].split("\n").includes("name: " + name) ||
        !/^description: +\S/m.test(header[1])) throw Error("Invalid skill file " + path);
    count++;
  }
  for (const name of required) {
    if (!files["skills/" + name + "/SKILL.md"]) throw Error("Incomplete Daily Skills collection, missing " + name);
  }
  if (!files["NOTICE.md"]) throw Error("Missing Daily Skills notices");
  return count;
}

// Refresh the offline copy at release time using a checked-out Daily Skills directory.
export function snapshot(dir) {
  const files = {};
  const read = path => {
    const file = join(dir, path);
    if (!stat(file)?.isFile()) throw Error("Expected a regular file at " + path);
    files[path] = readFileSync(file, "utf8").replaceAll("\r\n", "\n");
  };
  for (const path of notices) if (stat(join(dir, path))) read(path);
  for (const name of readdirSync(join(dir, "skills")).sort()) {
    if (stat(join(dir, "skills", name)).isDirectory()) read("skills/" + name + "/SKILL.md");
  }
  validate(files);
  return files;
}

function git(args, cwd, timeout = 20000) {
  return execFileSync("git", ["-c", "credential.helper=", "-c", "core.hooksPath=/dev/null", ...args], {
    cwd, timeout, stdio: ["ignore", "pipe", "pipe"], encoding: "utf8",
    env: { ...process.env, GIT_TERMINAL_PROMPT: "0" }
  });
}

function remoteRevision(repo, base) {
  const rev = git(["ls-remote", "--exit-code", repo, "HEAD"], base).split(/\s/)[0];
  if (!/^[0-9a-f]{40}$/.test(rev)) throw Error("Invalid Git revision");
  return rev;
}

function fetchSkills(repo, base, current) {
  const rev = remoteRevision(repo, base);
  if (rev === current) return;
  const clone = join(base, "daily-fetch-" + randomBytes(8).toString("hex"));
  mkdirSync(clone);
  try {
    git(["clone", "--quiet", "--no-checkout", "--depth", "1", "--", repo, clone], base, 90000);
    if (git(["rev-parse", "HEAD"], clone).trim() !== rev) throw Error("Daily Skills changed during download");
    const files = {};
    for (const entry of git(["ls-tree", "-rz", rev, "--", "skills", ...notices], clone).split("\0")) {
      if (!entry) continue;
      const [info, path] = entry.split("\t");
      if (!notices.includes(path) && !skillFile.test(path)) continue;
      const [mode, type, id] = info.split(" ");
      if (mode !== "100644" || type !== "blob" || entry.split("\t").length !== 2) throw Error("Unsafe skill entry");
      files[path] = git(["cat-file", "blob", id], clone);
    }
    validate(files);
    return { rev, files };
  } finally {
    rmSync(clone, { recursive: true, force: true });
  }
}

// Only remove a previous launcher-managed link. Personal directories and links are never adopted.
function managed(link, base) {
  if (!stat(link)?.isSymbolicLink()) return false;
  const target = readlinkSync(link);
  const stage = dirname(target);
  return dirname(stage) === base && /^skills-[a-zA-Z0-9]{8}$/.test(stage.slice(base.length + 1)) &&
    target === join(stage, "skills") && stat(stage)?.isDirectory() && stat(join(stage, ".piw-stage"))?.isFile();
}

function inspectStage(stage) {
  const missing = [], damaged = [];
  let manifest = {};
  try {
    const saved = JSON.parse(readFileSync(join(stage, "manifest.json"), "utf8"));
    if (saved && typeof saved === "object" && !Array.isArray(saved)) manifest = saved;
  } catch { /* Pre-manifest stages need a verified refresh. */ }
  const expected = new Set([...required.map(n => "skills/" + n + "/SKILL.md"), "NOTICE.md",
    ...Object.keys(manifest).filter(k => notices.includes(k) || skillFile.test(k))]);
  let count = 0;
  for (const path of expected) {
    const name = skillFile.exec(path)?.[1];
    const file = join(stage, path);
    if (!stat(dirname(file))?.isDirectory() || !stat(file)?.isFile()) {
      missing.push(name || path);
    } else {
      if (name) count++;
      if (manifest[path] !== digest(readFileSync(file))) damaged.push(name || path);
    }
  }
  const issues = [];
  if (missing.length) issues.push("missing: " + missing.join(", "));
  if (damaged.length) issues.push("changed or unverified: " + damaged.join(", "));
  return { count, issues };
}

export function refresh({ agentDir, base, mode, repo = upstream, now = Date.now() }) {
  const root = join(agentDir, "skills");
  const link = join(root, "daily-skills");
  const retired = join(root, "mattpocock");
  const checked = join(base, "daily-skills-checked");
  const success = join(base, "daily-skills-online");
  if (mode !== "check" && mode !== "status") mkdirSync(root, { recursive: true });
  if (stat(root) && !stat(root).isDirectory()) throw Error("Expected a regular Pi skills directory");
  if (stat(link) && !managed(link, base)) throw Error("Keeping personal installation at " + link);
  const current = managed(link, base) && stat(readlinkSync(link))?.isDirectory() &&
    stat(join(dirname(readlinkSync(link)), "commit"))?.isFile() ?
    readFileSync(join(dirname(readlinkSync(link)), "commit"), "utf8").trim() : "";
  const health = current ? inspectStage(dirname(readlinkSync(link))) : { count: 0, issues: ["not installed"] };
  const summary = (count, rev) => "Daily Skills: " + count + " skills (" + (rev.slice(0, 17) || "none") + ")";
  if (mode === "check") {
    if (health.issues.length) throw Error(health.issues.join(". "));
    return summary(health.count, current);
  }
  if (mode === "status") {
    const at = Number(stat(success)?.isFile() ? readFileSync(success, "utf8") : 0);
    let upstreamStatus;
    try {
      const head = remoteRevision(repo, base);
      upstreamStatus = (head === current ? "Current" : "Update available") + " · " + head;
    } catch { upstreamStatus = "Unknown (upstream unavailable)"; }
    return [summary(health.count, current), "Installed revision: " + (current || "none"),
      "Integrity: " + (health.issues.join(". ") || "verified"),
      "Last successful online refresh: " + (at && Number.isFinite(new Date(at).getTime()) ? new Date(at).toISOString() : "unknown"),
      "Upstream: " + upstreamStatus].join("\n");
  }
  const verified = health.issues.length ? "" : current;
  const age = now - Number(stat(checked)?.isFile() ? readFileSync(checked, "utf8") : 0);
  if (verified && mode === "auto" && age >= 0 && age < 86400000 && !managed(retired, base)) return "";
  let update, offline = false;
  try {
    update = fetchSkills(repo, base, verified);
  } catch (error) {
    if (current && !current.startsWith("bundled-")) throw error;
    offline = true;
    const data = readFileSync(bundled, "utf8");
    const rev = "bundled-" + createHash("sha256").update(data).digest("hex").slice(0, 9);
    if (rev !== verified) update = { rev, files: JSON.parse(data) };
    console.warn("Cannot refresh from " + repo + ". Using bundled Daily Skills. Retry with piw skills NAME.");
  }
  if (update) {
    validate(update.files);
    const stage = join(base, "skills-" + randomBytes(4).toString("hex"));
    const next = join(root, ".daily-skills-" + randomBytes(6).toString("hex"));
    mkdirSync(stage);
    writeFileSync(join(stage, ".piw-stage"), "");
    for (const [path, body] of Object.entries(update.files)) {
      const file = join(stage, path);
      mkdirSync(dirname(file), { recursive: true });
      writeFileSync(file, body, { flag: "wx", mode: 0o600 });
    }
    const manifest = Object.fromEntries(Object.entries(update.files).map(([k, body]) => [k, digest(body)]));
    writeFileSync(join(stage, "manifest.json"), JSON.stringify(manifest));
    const staged = inspectStage(stage);
    if (staged.issues.length) throw Error("Invalid staged files: " + staged.issues.join(". "));
    writeFileSync(join(stage, "commit"), update.rev + "\n");
    symlinkSync(join(stage, "skills"), next, "dir");
    try { renameSync(next, link); } catch (error) { unlinkSync(next); throw error; }
  }
  if (managed(retired, base)) unlinkSync(retired);
  writeFileSync(checked, String(now));
  if (!offline) writeFileSync(success, String(now));
  if (update) return summary(validate(update.files), update.rev) + ". Use /reload in running Pi sessions.";
  return summary(health.count, current) + (offline ? ". Git update pending." : ". Already current.");
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try {
    const mode = process.argv[2];
    if (mode === "bundle") {
      writeFileSync(bundled, JSON.stringify(snapshot(process.argv[3]), null, 2) + "\n");
    } else {
      if (!["manual", "auto", "check", "status"].includes(mode)) throw Error("Unknown Daily Skills command");
      const status = refresh({ agentDir: process.env.PI_CODING_AGENT_DIR, base: "/opt/piw", mode });
      if (status) console.log(status);
    }
  } catch (error) {
    console.error("Daily Skills: " + error.message.split("\n")[0]);
    process.exitCode = 1;
  }
}
