import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { Chat, getPricing, getContextWindow, detectProviderByModel, getModelsForProvider, createTool } from "chatoyant";

const presets = {
  openai: ["gpt-6-luna", "gpt-6-luna", "gpt-6.2-sol", "gpt-6.2-astra", "gpt-6.2-astra"],
  anthropic: ["claude-haiku-5-5", "claude-haiku-5-5", "claude-sonnet-5-6", "claude-fable-5-2", "claude-fable-5-2"],
  xai: ["grok-4.20-0309-non-reasoning", "grok-4.20-0309-non-reasoning", "grok-4.3", "grok-4.7", "grok-4.7"],
  meta: Array(5).fill("muse-spark-1.3"),
};

describe("2026-10 model refresh", () => {
  it("resolves all twenty presets", () => {
    for (const [provider, models] of Object.entries(presets)) {
      ["fast", "cheap", "balanced", "best", "reasoning"].forEach((model, i) => {
        assert.equal(new Chat({ provider, model }).model, models[i]);
      });
    }
  });

  it("matches OCaml for 1h cache writes and Grok 4.1 Fast output (2026-10-29 parity fix)", () => {
    assert.deepEqual(getPricing("grok-4-1-fast-reasoning"), { input: 0.2, output: 0.5, cached: 0.05 });
    assert.deepEqual(getPricing("claude-sonnet-4-5"), { input: 3, output: 15, cached: 0.3, cacheWrite5m: 3.75, cacheWrite1h: 6 });
    assert.equal(getPricing("claude-haiku-4-5").cacheWrite1h, 2);
    assert.equal(getPricing("claude-opus-4-8").cacheWrite1h, 10);
    assert.equal(getPricing("claude-fable-5").cacheWrite1h, 20);
    assert.deepEqual(getPricing("claude-mythos-5"), { input: 10, output: 50, cached: 1, cacheWrite5m: 12.5, cacheWrite1h: 20 });
  });

  it("exposes refreshed token, cache, and media prices", () => {
    assert.deepEqual(getPricing("gpt-5.6-sol"), { input: 5, output: 30, cached: 0.5 });
    assert.deepEqual(getPricing("gpt-5.6-terra"), { input: 2, output: 12, cached: 0.2 });
    assert.deepEqual(getPricing("gpt-5.6-luna"), { input: 0.2, output: 1.2, cached: 0.02 });
    assert.deepEqual(getPricing("gpt-6.2-astra"), { input: 8, output: 40, cached: 0.4 });
    assert.deepEqual(getPricing("gpt-6.2-astra-healthcare"), { input: 8, output: 40, cached: 0.4 });
    assert.deepEqual(getPricing("gpt-6.2-sol"), { input: 2, output: 10, cached: 0.1 });
    assert.deepEqual(getPricing("gpt-6.2-sol-healthcare"), { input: 2, output: 10, cached: 0.1 });
    assert.deepEqual(getPricing("gpt-6.2-astra-law"), { input: 8, output: 40, cached: 0.4 });
    assert.deepEqual(getPricing("gpt-6-astra"), { input: 10, output: 50, cached: 1 });
    assert.deepEqual(getPricing("gpt-6-astra-healthcare"), { input: 10, output: 50, cached: 1 });
    assert.deepEqual(getPricing("gpt-6.1-terra"), { input: 1, output: 5, cached: 0.05 });
    assert.deepEqual(getPricing("gpt-6.1-sol"), { input: 2, output: 10, cached: 0.1 });
    assert.deepEqual(getPricing("gpt-6.1-sol-healthcare"), { input: 2, output: 10, cached: 0.1 });
    assert.deepEqual(getPricing("gpt-6-luna"), { input: 0.1, output: 0.5, cached: 0.01 });
    assert.deepEqual(getPricing("claude-sonnet-5"), { input: 2, output: 10, cached: 0.2, cacheWrite5m: 2.5, cacheWrite1h: 4 });
    assert.equal(getPricing("claude-fable-5-1").cached, 0.25);
    assert.deepEqual(getPricing("claude-haiku-5-5"), { input: 0.1, output: 0.5, cached: 0.01, cacheWrite5m: 0.125, cacheWrite1h: 0.2 });
    assert.equal(getPricing("grok-4.5").cached, 0.3);
    assert.deepEqual(getPricing("grok-5-beta"), { input: 1, output: 3, cached: 0.1 });
    assert.equal(getPricing("grok-4.7").output, 6);
    assert.equal(getPricing("muse-wonder-1.0").output, 20);
    assert.equal(getPricing("grok-imagine-video-1.5").perSecond, 0.08);
  });

  it("recognizes new models, contexts, and the precise chat-latest signature", () => {
    for (const [model, provider, context] of [
      ["gpt-6.3-astra-law", "openai", 1050000],
      ["gpt-6.2-cyber", "openai", 1050000],
      ["claude-opus-5-6", "anthropic", 1000000],
      ["claude-sonnet-5-6", "anthropic", 1000000],
      ["gpt-6.2-astra", "openai", 1050000],
      ["gpt-6.2-sol", "openai", 1050000],
      ["gpt-6.2-astra-healthcare", "openai", 1050000],
      ["gpt-6.2-sol-healthcare", "openai", 1050000],
      ["gpt-6-astra-healthcare", "openai", 1050000],
      ["gpt-6.1-sol-healthcare", "openai", 1050000],
      ["gpt-6-astra", "openai", 1050000],
      ["gpt-6.1-terra", "openai", 1050000],
      ["claude-opus-5-5", "anthropic", 1000000],
      ["grok-5-beta", "xai", 576000],
      ["grok-4.7", "xai", 500000],
      ["muse-wonder-1.0", "meta", 1048576],
    ]) {
      assert.equal(getContextWindow(model), context);
      assert.equal(detectProviderByModel(model), provider);
      assert.ok(getModelsForProvider(provider).includes(model));
    }
    assert.equal(detectProviderByModel("chat-latest"), "openai");
    assert.equal(detectProviderByModel("chat"), null);
  });

  it("sends Grok 5 beta reasoning, images, tools, and structured output to xAI", async (t) => {
    const image = "https://example.com/cat.png";
    const schema = { type: "object", properties: { animal: { type: "string" } }, required: ["animal"] };
    const fetch = t.mock.method(globalThis, "fetch", async () =>
      Response.json({ choices: [{ message: { content: '{"animal":"cat"}' }, finish_reason: "stop" }] }));
    for (const reasoning of [undefined, "low", "medium", "high", "max"]) {
      const chat = new Chat({ model: "grok-5-beta", apiKey: "test" }).user("Identify", { images: [image] });
      chat.addTool(createTool({ name: "lookup", description: "Look up data", parameters: {}, execute: async () => "ok" }));
      await chat.generateData(schema, { reasoning });
      const [url, init] = fetch.mock.calls.at(-1).arguments;
      const body = JSON.parse(init.body);
      assert.equal(String(url), "https://api.x.ai/v1/chat/completions");
      assert.equal(body.model, "grok-5-beta");
      assert.equal(body.reasoning_effort, reasoning);
      assert.equal(body.messages[0].content[1].image_url.url, image);
      assert.equal(body.tools[0].function.name, "lookup");
      assert.equal(body.response_format.type, "json_schema");
    }
  });

  it("shapes GPT-6 and Claude 5.5/5.6 requests using mock fetch", async () => {
    const originalFetch = globalThis.fetch;
    const seen = [];
    globalThis.fetch = async (url, init) => {
      const body = JSON.parse(init.body);
      seen.push({ url: String(url), body });
      const response = String(url).endsWith("/responses")
        ? { id: "resp_1", model: body.model, output: [{ type: "message", content: [{ type: "output_text", text: "ok" }] }], usage: {} }
        : String(url).endsWith("/messages")
          ? { id: "msg_1", model: body.model, content: [{ type: "text", text: "ok" }], usage: {} }
          : { model: body.model, choices: [{ message: { content: "ok" }, finish_reason: "stop" }], usage: {} };
      return new Response(JSON.stringify(response), { status: 200, headers: { "content-type": "application/json" } });
    };
    try {
      for (const model of ["gpt-6.3-astra-law", "gpt-6.3-astra", "gpt-6.2-astra", "gpt-6.2-sol", "gpt-6-astra", "gpt-6.1-sol", "gpt-6.1-terra"]) {
        for (const reasoning of [undefined, "off", "minimal", "high"]) {
          const chat = new Chat({ model, apiKey: "test" }).user("hello");
          chat.addTool(createTool({ name: "lookup", description: "Look up data", parameters: {}, execute: async () => "ok" }));
          await chat.generateWithResult({ reasoning });
          const request = seen.at(-1);
          assert.ok(request.url.endsWith("/responses"));
          assert.equal(request.body.tools[0].name, "lookup");
          assert.equal(request.body.reasoning?.effort, reasoning === "high" ? "high" : reasoning === undefined ? undefined : model === "gpt-6.1-terra" && reasoning === "off" ? "none" : "low");
        }
      }
      for (const model of ["gpt-6.2-cyber", "gpt-6-luna", "gpt-6-sol", "gpt-6.1-terra"]) {
        await new Chat({ model, apiKey: "test" }).user("hello").generateWithResult({
          temperature: 0.5, topP: 0.7, frequencyPenalty: 0.2, presencePenalty: 0.2, maxTokens: 123, reasoning: "off",
        });
        const { body } = seen.at(-1);
        assert.equal(body.max_completion_tokens, 123);
        assert.equal(body.max_tokens, undefined);
        for (const key of ["temperature", "top_p", "frequency_penalty", "presence_penalty"]) assert.equal(body[key], undefined);
        assert.equal(body.reasoning_effort, "none");
        await new Chat({ model, apiKey: "test" }).user("hello").generateWithResult({ reasoning: "minimal" });
        assert.equal(seen.at(-1).body.reasoning_effort, "low");
      }
      for (const model of ["claude-sonnet-5-6", "claude-opus-5-6", "claude-sonnet-5-5", "claude-opus-5-5", "claude-haiku-5-5"]) {
        await new Chat({ model, apiKey: "test" }).user("hello").generateWithResult({ reasoning: "off", temperature: 0.5 });
        assert.ok(seen.at(-1).url.endsWith("/messages"));
        assert.equal(seen.at(-1).body.thinking, undefined);
        assert.equal(seen.at(-1).body.temperature, undefined);
      }
      for (const model of ["claude-sonnet-5-6", "claude-opus-5-6"]) {
        const chat = new Chat({ model, apiKey: "test" }).user("hello");
        chat.addTool(createTool({ name: "lookup", description: "Look up data", parameters: {}, execute: async () => "ok" }));
        await chat.generateWithResult({ reasoning: "high" });
        const { url, body } = seen.at(-1);
        assert.ok(url.endsWith("/messages"));
        assert.equal(body.tools[0].name, "lookup");
        assert.equal(body.thinking.type, "adaptive");
        assert.equal(body.output_config.effort, "high");
      }
    } finally {
      globalThis.fetch = originalFetch;
    }
  });
});
