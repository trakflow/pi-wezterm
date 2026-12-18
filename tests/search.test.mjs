import test from "node:test";
import assert from "node:assert/strict";
import { registerSearch } from "../guest/search.js";

function fixture(first, failures = [], enabled = ["radius", "brave"]) {
  const calls = [], usage = [], choices = [];
  let tool;
  registerSearch({ registerTool(t) { tool = t; }, appendUsage(u) { usage.push(u); } }, () => enabled);
  const ctx = {
    modelRegistry: {
      findOfType(...args) { assert.deepEqual(args, ["classifier", "radius", "jev"]); return {}; },
      classify(_, request) {
        choices.push(request.state);
        return { stopReason: "stop", answers: { search: { type: "choice", choice: first } }, usage: { input: 1 } };
      },
    },
    async executeTool(name, args) {
      calls.push([name, args]);
      const error = failures.shift();
      if (error instanceof Error) throw error;
      return { isError: !!error, result: { content: [{ type: "text", text: error || "result: HTTP 429 reference" }] } };
    },
  };
  return { calls, choices, usage, tool, ctx, run: (provider, signal) => tool.execute("test", { query: "public query", provider }, signal, null, ctx) };
}

test("a temporary Jev proxy failure retries the decision and sends only one search", async () => {
  const f = fixture("brave");
  const classify = f.ctx.modelRegistry.classify;
  let attempts = 0;
  f.ctx.modelRegistry.classify = (model, request, options) => {
    assert.equal(options.maxRetries, 0);
    assert.equal(f.calls.length, 0);
    if (++attempts === 1) {
      options.onResponse({ status: 502 });
      return { stopReason: "error", errorMessage: "gateway failed" };
    }
    return classify(model, request);
  };
  const { details } = await f.run();
  assert.equal(attempts, 2);
  assert.equal(details.provider, "brave");
  assert.equal(details.fallback, false);
  assert.deepEqual(f.calls.map(([name]) => name), ["mcp__brave__brave_web_search"]);
});

test("callable MCP tools restrict the configured search providers", async () => {
  const f=fixture("radius");
  f.tool.prepareLoadout({callable:[{name:"mcp__brave__brave_web_search"}]});
  assert.equal((await f.run()).details.provider,"brave");
  await assert.rejects(f.run("radius"),/not configured/);
  assert.equal(f.choices.length,0);
});
test("thrown quota errors cool down one provider and explicit pins still work", async () => {
  const f=fixture("radius",[Object.assign(Error("too many requests"),{status:429})]);
  assert.equal((await f.run()).details.fallback,true);
  assert.equal((await f.run()).details.provider,"brave");
  assert.equal(f.choices.length,1);
  assert.equal((await f.run("radius")).details.provider,"radius");
});

for (const first of ["brave", "radius"]) {
  const second = first === "brave" ? "radius" : "brave";
  test(first + ": a 403 neither falls back nor cools down the next automatic search", async () => {
    for (const denial of ["HTTP 403 quota exceeded", Error("HTTP 403 rate limit")]) {
      const f = fixture(first, [denial]);
      await assert.rejects(f.run(), /search failed/);
      assert.deepEqual(f.calls.map(([name]) => name.split("__")[1]), [first]);
      const { details } = await f.run();
      assert.deepEqual(details, { selected: first, provider: first, route: "Jev", fallback: false });
      assert.deepEqual(f.calls.map(([name]) => name.split("__")[1]), [first, first]);
      assert.equal(f.choices.length, 2);
    }
  });
  test(first + ": one Jev decision, one MCP call on success", async () => {
    const f = fixture(first);
    const { details } = await f.run();
    assert.equal(details.provider, first);
    assert.deepEqual(f.choices, [{ query: "public query" }]);
    assert.equal(f.usage.length, 1);
    assert.equal(f.calls.length, 1);
    assert.deepEqual(f.calls[0][1], first === "brave" ? { query: "public query", count: 5 } : { body: { query: "public query" } });
  });
  for (const failure of ["HTTP 429", "QUOTA_LIMITED", "CREDIT_EXHAUSTED", "USAGE_LIMIT_EXCEEDED", "insufficient credits", "HTTP 402"]) {
    test(first + " falls back once on " + failure, async () => {
      const f = fixture(first, [failure]);
      const { details } = await f.run();
      assert.deepEqual(details, { selected: first, provider: second, route: "Jev", fallback: true });
      assert.deepEqual(f.calls.map(c => c[0].split("__")[1]), [first, second]);
    });
  }
  test(first + ": pinned searches stay pinned", async () => {
    const f = fixture(second, ["HTTP 402"]);
    await assert.rejects(f.run(first), /credit/);
    assert.equal(f.choices.length, 0);
    assert.equal(f.calls.length, 1);
    assert.ok(f.calls[0][0].includes("__" + first + "__"));
  });
  test(first + ": single service skips routing", async () => {
    const f = fixture(second, [], [first]);
    assert.equal((await f.run()).details.provider, first);
    assert.equal(f.choices.length, 0);
    await assert.rejects(f.run(second), /not configured/);
  });
}
test("no double spend on unknown errors, redirects or policy failures", async () => {
  for (const error of ["HTTP 403 blocked quota exceeded", "unauthorized", "timeout", "HTTP 500"]) {
    const f = fixture("brave", [error]);
    await assert.rejects(f.run(), /failed/);
    assert.equal(f.calls.length, 1);
  }
  const f = fixture("brave", ["429", "HTTP 402"]);
  await assert.rejects(f.run(), /brave hit a search limit. radius search hit/);
  assert.equal(f.calls.length, 2);
});
test("invalid choice and cancellation make no requests", async () => {
  const f = fixture("invalid");
  await assert.rejects(f.run(), /no valid/);
  await assert.rejects(f.run("auto", AbortSignal.abort()), /abort/i);
  assert.equal(f.calls.length, 0);
});
