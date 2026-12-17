import test from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { registerRouter, terminalMark } from "../guest/router.js";
import { classifyJev } from "../guest/radius.js";

const chat = (id, extra) => ({ provider: "radius", id, type: "chat", input: ["text", "image"], ...extra });
const answer = choice => ({ stopReason: "stop", answers: { tier: { type: "choice", choice } }, usage: { input: 1 } });
const original = ["gpt-6-luna", "gpt-6.1-terra", "gpt-6.2-sol"];

function fixture(t, overrides) {
  const dir = mkdtempSync(join(tmpdir(), "piw-test-"));
  const old = process.env.PI_CODING_AGENT_DIR;
  process.env.PI_CODING_AGENT_DIR = dir;
  t.after(() => {
    rmSync(dir, { recursive: true });
    if (old === undefined) delete process.env.PI_CODING_AGENT_DIR;
    else process.env.PI_CODING_AGENT_DIR = old;
  });
  if (overrides) writeFileSync(join(dir, "piw-routes.json"), JSON.stringify(overrides));
  const entries = [], calls = [], usage = [], handlers = {};
  let virtual;
  const labels = [];
  registerRouter({
    registerVirtualModel(model) { virtual = model; },
    appendEntry(customType, data) { entries.push({ type: "custom", customType, data }); },
    on(event, fn) { handlers[event] = fn; },
    appendUsage(record) { usage.push(record); },
  }, (key, value) => labels.push([key, value]));
  assert.equal(virtual.provider + "/" + virtual.id, "jev/auto");
  const available = [...original, ...Object.values(overrides ?? {})].map(id => chat(id));
  const ctx = {
    modelRegistry: {
      findOfType: (type, provider, id) => ({ type, provider, id }),
      refresh: async () => ({ aborted: false, errors: new Map() }),
      getAvailable: () => available,
      classify: async (model, input, opts) => {
        calls.push({ model, input, opts });
        const labels = Object.keys(input.questions.tier.criteria);
        return answer(labels[(calls.length - 1) % labels.length]);
      },
    },
    sessionManager: { getBranch: () => entries },
    hasUI: true,
    ui: { notify() {}, setEditorText(text) { ctx.draft = text; } },
  };
  const run = (reason = "user", messages = [], state) => virtual.route({ reason, messages, state, thinkingLevel: "medium" }, ctx);
  return { ctx, run, calls, handlers, usage, labels, available, route: req => virtual.route(req,ctx) };
}

test("long tool history constrains routing without including the tool output", async t => {
  const { available, calls, route } = fixture(t);
  const sizes = [8192, 64000, 128000];
  available.forEach((m,i) => m.contextWindow=sizes[i]);
  const messages=[{role:"toolResult", content:[{type:"text",text:"PRIVATE".repeat(15000)}]}, {role:"user", content:"continue"}];
  const response = await route({reason:"retry",messages,failed:{model:available[0],message:{errorMessage:"PRIVATE context length exceeded"}}});
  assert.notEqual(response.model.id,available[0].id);
  const info = calls[0].input;
  assert.equal(info.state.failure,"context");
  assert.ok(info.state.estimatedInputTokens >= 30000);
  assert.doesNotMatch(JSON.stringify(info),/PRIVATE/);
  assert.ok(!Object.values(info.questions.tier.criteria).some(v=>v.startsWith(available[0].id)));
  available[1].contextWindow = 8192;
  assert.equal((await route({reason:"user",messages})).model.id,available[2].id);
  assert.equal(calls.length,1);
  available[2].contextWindow = 8192;
  await assert.rejects(route({reason:"user",messages}), /compact/);
});

test("a timeout cools only the failed route, and a new process can skip a stalled model", async t => {
  const {available, calls, route} = fixture(t);
  const old = process.env.PIW_JEV_AVOID_MODEL;
  t.after(() => {
    if (old === undefined) delete process.env.PIW_JEV_AVOID_MODEL;
    else process.env.PIW_JEV_AVOID_MODEL = old;
  });
  process.env.PIW_JEV_AVOID_MODEL = available[1].id;
  await route({reason: "user", messages: []});
  assert.equal(Object.keys(calls[0].input.questions.tier.criteria).length, 2);
  assert.ok(!Object.values(calls[0].input.questions.tier.criteria).some(v => v.startsWith(available[1].id)));
  delete process.env.PIW_JEV_AVOID_MODEL;
  await route({reason: "retry", messages: [], failed: {model: available[0], message: {errorMessage: "Request timed out"}}});
  assert.equal(calls[1].input.state.failure, "unavailable");
  assert.deepEqual(Object.values(calls[1].input.questions.tier.criteria), original.slice(1));
  assert.equal(available.length, 3);
});

test("a 429 temporarily removes only the failed model from Jev choices", async t => {
  const {available, calls, route}=fixture(t);
  const model=available[0];
  await route({reason:"retry",messages:[],failed:{model,message:{errorMessage:"HTTP 429"}}});
  await route({reason:"user",messages:[]});
  assert.equal(calls[0].input.state.failure,"rate-limit");
  for (const call of calls) assert.ok(!Object.values(call.input.questions.tier.criteria).some(v=>v.startsWith(model.id)));
});

test("Jev records the selected chat model and increments each conversation separately", async t => {
  const { run } = fixture(t);
  const a = await run();
  const b = await run("continuation", [], a.state);
  const c = await run();
  for (const [response, sequence] of [[a, 1], [b, 2], [c, 1]]) {
    assert.deepEqual(response.state, { router: "jev", selected: response.model.id, sequence });
  }
});

test("each request reaches Radius Jev and only the chosen Radius chat model is returned", async t => {
  const { run, calls, usage, labels } = fixture(t);
  const reasons = ["user", "continuation", "retry", "direct"];
  const ids = ["gpt-6-luna", "gpt-6.1-terra", "gpt-6.2-sol", "gpt-6-luna"];
  for (const [i, reason] of reasons.entries()) {
    const { model, thinkingLevel } = await run(reason);
    assert.equal(model.provider, "radius");
    assert.equal(model.id, ids[i]);
    assert.deepEqual(labels.slice(-2), [["PIW_MODEL", "routing"], ["PIW_MODEL", "jev:" + model.id]]);
    assert.equal(thinkingLevel, "medium");
    assert.equal(calls[i].input.state.reason, reason);
    assert.deepEqual(calls[i].model, { type: "classifier", provider: "radius", id: "jev" });
    assert.ok(calls[i].opts.signal instanceof AbortSignal);
  }
  assert.equal(usage.length, 4);
});

test("only the latest model choice is shown, including manual switches and failures", async t => {
  const { ctx, handlers, run, labels } = fixture(t, { quick: "vendor/custom:fast" });
  handlers.session_start({ reason: "startup" }, ctx);
  assert.deepEqual(labels[0], ["PIW_MODEL", "auto"]);
  await run("user", [{ role: "user", content: "PRIVATE" }]);
  assert.deepEqual(labels.at(-1), ["PIW_MODEL", "jev:vendor/custom:fast"]);
  const packet = terminalMark(...labels.at(-1));
  assert.equal(packet, "\x1bPtmux;\x1b\x1b]1337;SetUserVar=PIW_MODEL=" +
    Buffer.from("jev:vendor/custom:fast").toString("base64") + "\x07\x1b\\");
  const previous = run("continuation");
  handlers.model_select({ model: { provider: "radius", id: "my/manual" } });
  await previous;
  assert.deepEqual(labels.at(-1), ["PIW_MODEL", "manual:my/manual"]);
  handlers.model_select({ model: { provider: "jev", id: "auto" } });
  assert.deepEqual(labels.at(-1), ["PIW_MODEL", "auto"]);
  ctx.modelRegistry.classify = async () => { throw Error("PRIVATE"); };
  await assert.rejects(run(), e => /Jev decision failed/.test(e.message) && !e.message.includes("PRIVATE"));
  assert.deepEqual(labels.at(-1), ["PIW_MODEL", "failed"]);
  handlers.model_select({ model: { id: "PRIVATE\x1b]7;invalid" } });
  assert.deepEqual(labels.at(-1), ["PIW_MODEL", "unknown"]);
  assert.doesNotMatch(JSON.stringify(labels), /PRIVATE/);
});

test("Jev input is bounded and excludes system, tool and image data", async t => {
  const { run, calls } = fixture(t, { quick: "custom-fast" });
  const route = await run("user", [
    { role: "system", content: "PRIVATE" },
    { role: "user", content: [{ type: "image", data: "PRIVATE" }, { type: "text", text: "x".repeat(20000) }] },
    { role: "toolResult", toolName: "bash", content: "PRIVATE" },
  ]);
  assert.equal(route.model.id, "custom-fast");
  assert.equal(calls[0].input.state.hasImage, true);
  assert.equal(calls[0].input.state.lastTool, "bash");
  assert.ok(calls[0].input.state.prompt.length <= 8000);
  assert.doesNotMatch(JSON.stringify(calls[0].input), /PRIVATE/);
});

test("unavailable Jev, invalid choices and incomplete catalogs fail without silent fallback", async t => {
  const { run, ctx } = fixture(t);
  ctx.modelRegistry.classify = async () => ({ stopReason: "stop", answers: { tier: { type: "choice", choice: "foreign" } } });
  await assert.rejects(run(), /no valid choice/);
  ctx.modelRegistry.getAvailable = () => [];
  await assert.rejects(run(), /at least two/);
  ctx.modelRegistry.findOfType = () => undefined;
  await assert.rejects(run(), /Jev unavailable/);
});

test("Jev survives an eight-second DNS outage with one budget per worker", async () => {
  const run = async id => {
    let elapsed = 0, calls = 0;
    const entries = [], usage = [];
    const pi = { appendEntry: (...args) => entries.push(args), appendUsage: u => usage.push(u) };
    const catalog = { async classify(_, request, opts) {
      calls++;
      assert.equal(opts.maxRetries, 0);
      assert.equal(request.id, id);
      if (elapsed >= 8000) return answer(id);
      if (calls === 1) throw Object.assign(Error("fetch failed"), {cause:{code:"ENOTFOUND"}});
      if (calls === 2) opts.onResponse({status:502});
      return { stopReason: "error", errorMessage: calls === 2 ? "PRIVATE" :
        "502 Bad Gateway: sbx proxy: upstream request to radius.pi.dev failed" };
    } };
    const result = await classifyJev(pi, catalog, {}, {id}, undefined, async delay => { elapsed += delay; });
    assert.equal(result.answers.tier.choice, id);
    assert.ok(elapsed >= 8000 && elapsed <= 18750);
    assert.equal(usage.length, 1);
    assert.equal(entries.length, calls - 1);
    assert.doesNotMatch(JSON.stringify(entries), /PRIVATE|radius\.pi\.dev/);
  };
  await Promise.all(["alpha", "beta", "gamma"].map(run));
});

test("persistent Jev outages stop after five attempts without leaking the response", async () => {
  let calls = 0;
  const catalog = { classify() {
    calls++;
    return {stopReason:"error",errorMessage:"PRIVATE lookup radius.pi.dev: no such host"};
  } };
  await assert.rejects(classifyJev({}, catalog, {}, {}, undefined, async () => {}),
    e => /5 attempts.*DNS/.test(e.message) && !e.message.includes("PRIVATE"));
  assert.equal(calls, 5);
});

test("credentials, billing, rate limits, invalid decisions and cancellation stop promptly", async () => {
  for (const message of ["401","402","403","429","quota exceeded","Invalid API key","invalid choice"]) {
    let calls = 0;
    const catalog = { classify() { calls++; return {stopReason:"error",errorMessage:message}; } };
    await assert.rejects(classifyJev({}, catalog, {}, {}, undefined, async () => assert.fail()), /Jev decision failed/);
    assert.equal(calls, 1);
  }
  const cancel = new AbortController();
  let calls = 0;
  const catalog = { classify() { calls++; throw Error("ECONNRESET"); } };
  const request = classifyJev({}, catalog, {}, {}, cancel.signal);
  setImmediate(() => cancel.abort());
  await assert.rejects(request, {name:"AbortError"});
  await assert.rejects(classifyJev({}, catalog, {}, {}, cancel.signal), {name:"AbortError"});
  assert.equal(calls,1);
});

test("recovering a proxied request routes the original turn once and records only real usage", async t => {
  const {ctx, run, usage, labels} = fixture(t);
  let calls = 0;
  ctx.modelRegistry.classify = async () => ++calls === 1
    ? {stopReason:"error",errorMessage:"502 Bad Gateway: sbx proxy: upstream request to radius.pi.dev failed"}
    : answer("m2");
  const result = await run();
  assert.equal(result.state.sequence, 1);
  assert.equal(result.model.id, original[1]);
  assert.equal(usage.length,1);
  assert.equal(calls,2);
  assert.equal(labels.at(-1)[1],"jev:" + original[1]);
});

test("Jev excludes Flint on text and image requests without changing the Radius catalogue", async t => {
  const { available, run, calls } = fixture(t);
  const flint = chat("recursive/flint");
  available.push(flint, chat("recursive/another-model"));
  await run();
  await run("continuation", [{ role: "user", content: [{ type: "image", data: "example" }] }]);
  for (const call of calls) {
    const choices = Object.values(call.input.questions.tier.criteria);
    assert.equal(choices.length, 4);
    assert.ok(!choices.includes(flint.id));
    assert.ok(choices.includes("recursive/another-model"));
  }
  assert.ok(available.includes(flint));
  assert.notEqual(flint.enabled, false);
});

test("a pinned Flint target cannot re-enable it for Jev, even after a timeout", async t => {
  const { available, route, calls } = fixture(t, { quick: "recursive/flint" });
  await route({ reason: "user", messages: [] });
  assert.deepEqual(Object.keys(calls[0].input.questions.tier.criteria), ["standard", "complex"]);
  const result = await route({ reason: "retry", messages: [],
    failed: { model: available[1], message: { errorMessage: "Request timed out" } } });
  assert.equal(result.model.id, original[2]);
});

test("Jev can choose newly discovered Radius chat models and sees only safe catalog facts", async t => {
  const { ctx, run, available, labels } = fixture(t);
  const extra = chat("vendor/new:fast", {
    cost: { input: 0.15, output: 1.4 }, reasoning: true, contextWindow: 250000, maxTokens: 9000,
    providers: [{ key: "PRIVATE" }], name: "PRIVATE", headers: { sensitive: "PRIVATE" },
  });
  available.push(...Array.from({ length: 40 }, (_, i) => chat("vendor/model-" + i)),
    extra, extra, chat("foreign", { provider: "other" }), chat("off", { enabled: false }),
    chat("image", { type: "image" }), chat("decision", { type: "classifier" }),
    chat("virtual", { api: "pi-virtual" }), chat("blank", { input: [] }), chat("bad\x1b]id"));
  ctx.modelRegistry.classify = async (_, input) => {
    const choices = Object.entries(input.questions.tier.criteria);
    assert.equal(choices.length, 44);
    const [label, details] = choices.find(([, description]) => description.startsWith(extra.id));
    assert.match(details, /price 0.15\/1.4, context 250000, output 9000, reasoning/);
    assert.doesNotMatch(JSON.stringify(input), /PRIVATE|foreign|decision|virtual|blank|image|bad/);
    return answer(label);
  };
  assert.equal((await run()).model, extra);
  assert.deepEqual(labels.at(-1), ["PIW_MODEL", "jev:vendor/new:fast"]);
});

test("text-only models are excluded for images anywhere in the current conversation", async t => {
  const { available, run, calls } = fixture(t);
  available.push(chat("text-only", { input: ["text"] }));
  await run("user", [{ role: "user", content: "hello" }]);
  assert.match(JSON.stringify(calls[0].input), /text-only/);
  for (const role of ["user", "toolResult"]) {
    await run("continuation", [
      { role, content: [{ type: "image", data: "PRIVATE" }] }, { role: "user", content: "next" },
    ]);
    assert.equal(calls.at(-1).input.state.hasImage, true);
    assert.doesNotMatch(JSON.stringify(calls.at(-1).input), /text-only|PRIVATE/);
  }
});

test("a routes file keeps the original restricted choices, including partial overrides", async t => {
  const { run, available, calls } = fixture(t, { quick: "custom" });
  available.push(chat("unexpected"));
  assert.equal((await run()).model.id, "custom");
  const choices = calls[0].input.questions.tier.criteria;
  assert.deepEqual(Object.keys(choices), ["quick", "standard", "complex"]);
  assert.match(choices.standard, /gpt-6.1-terra/);
  assert.doesNotMatch(JSON.stringify(choices), /unexpected|gpt-6-luna/);
});

test("duplicate IDs do not count towards the minimum even in a pinned file", async t => {
  const { run, calls } = fixture(t, { quick: "one", standard: "one", complex: "one" });
  await assert.rejects(run(), /at least two/);
  assert.equal(calls.length, 0);
});

test("long-lived Pi shares one daily Radius refresh and uses additions and removals", async t => {
  const { ctx, run, available, calls } = fixture(t);
  let now = 1000000, refreshes = 0;
  t.mock.method(Date, "now", () => now);
  ctx.modelRegistry.refresh = async opts => {
    assert.deepEqual(opts.providers, ["radius"]);
    assert.ok(opts.force && opts.allowNetwork && opts.signal instanceof AbortSignal);
    if (++refreshes === 2) available.splice(0, 1, chat("new-release"));
    return { aborted: false, errors: new Map() };
  };
  await Promise.all([run(), run()]);
  now += 86400000 - 1;
  await run();
  assert.equal(refreshes, 1);
  assert.match(JSON.stringify(calls.at(-1).input), /gpt-6-luna/);
  now += 1;
  await run();
  assert.equal(refreshes, 2);
  assert.match(JSON.stringify(calls.at(-1).input), /new-release/);
  assert.doesNotMatch(JSON.stringify(calls.at(-1).input), /gpt-6-luna/);
});

test("refresh outages use the Pi snapshot and retry on demand after five minutes", async t => {
  const { ctx, run } = fixture(t);
  let now = 1000000, refreshes = 0;
  t.mock.method(Date, "now", () => now);
  ctx.modelRegistry.refresh = async () => {
    if (++refreshes === 1) throw Error("offline");
    if (refreshes === 2) return { errors: new Map([["radius", Error("offline")]]) };
    return { aborted: false, errors: new Map() };
  };
  await run();
  for (let i = 1; i <= 3; i++) {
    now += 299999;
    await run();
    assert.equal(refreshes, i);
    now++;
    await run();
  }
  assert.equal(refreshes, 3);
});

test("interrupted work offers a recovery draft on startup only, settled work stays idle", t => {
  const { ctx, handlers } = fixture(t);
  handlers.agent_start();
  handlers.session_start({ reason: "reload" }, ctx);
  assert.equal(ctx.draft, undefined);
  handlers.session_start({ reason: "startup" }, ctx);
  assert.match(ctx.draft, /Check for side effects/);
  ctx.draft = undefined;
  handlers.agent_settled();
  handlers.session_start({ reason: "startup" }, ctx);
  assert.equal(ctx.draft, undefined);
});
