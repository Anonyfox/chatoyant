import assert from "node:assert/strict";
import { test } from "node:test";
import { Chat, XAI, getContextWindow, getPricing, modelLifecycle } from "chatoyant";

test("first-party lifecycle entries preserve historical model lookups", () => {
  const model = "grok-build-0.1";
  assert.deepEqual(modelLifecycle(model), {
    status: "retired", deprecatedOn: undefined, retiresOn: "2026-11-19",
    replacement: undefined, note: undefined,
  });
  assert.ok(getPricing(model));
  assert.ok(getContextWindow(model));
  for (const id of ["grok-imagine-image-quality", "grok-imagine-image-pro"]) {
    assert.deepEqual(modelLifecycle(id), {
      status: "retired", deprecatedOn: undefined, retiresOn: "2026-11-02",
      replacement: "grok-imagine-image-2.0",
      note: "xAI serves it as grok-imagine-image-2.0 at low quality.",
    });
    assert.ok(getPricing(id));
  }
  for (const id of ["claude-opus-4-5", "claude-opus-4-5-20251101"]) {
    assert.deepEqual(modelLifecycle(id), {
      status: "deprecated", deprecatedOn: "2026-11-23", retiresOn: "2027-01-22",
      replacement: "claude-opus-5-5", note: undefined,
    });
  }
  for (const id of ["claude-sonnet-4-5", "claude-sonnet-4-5-20250929"]) {
    assert.deepEqual(modelLifecycle(id), {
      status: "retired", deprecatedOn: "2026-09-30", retiresOn: "2026-11-30",
      replacement: "claude-sonnet-5-5", note: undefined,
    });
  }
  for (const id of ["o1", "o1-2024-12-17"]) {
    assert.deepEqual(modelLifecycle(id), {
      status: "retired", deprecatedOn: "2026-04-22", retiresOn: "2026-10-23",
      replacement: "gpt-5.6-sol", note: undefined,
    });
  }
  for (const [snapshot, base] of [
    ["gpt-realtime-2025-08-28", "gpt-realtime"],
    ["gpt-image-2-2026-04-21", "gpt-image-2"],
    ["gpt-5-2025-08-07", "gpt-5"], ["gpt-5-mini-2025-08-07", "gpt-5-mini"],
    ["o3-pro-2025-06-10", "o3-pro"], ["gpt-4.1-2025-04-14", "gpt-4.1"],
    ["gpt-5.4-nano-2026-03-17", "gpt-5.4-nano"], ["o4-mini-2025-04-16", "o4-mini"],
  ]) {
    assert.ok(modelLifecycle(snapshot), snapshot);
    assert.deepEqual(modelLifecycle(snapshot), modelLifecycle(base));
  }
  assert.deepEqual(modelLifecycle("gpt-4o-mini-transcribe-2025-03-20"), {
    status: "deprecated", deprecatedOn: "2026-07-20", retiresOn: "2027-01-20",
    replacement: "gpt-4o-mini-transcribe-2025-12-15", note: undefined,
  });
  assert.equal(modelLifecycle("gpt-6.2-sol-2026-11-01"), undefined);
  assert.deepEqual(modelLifecycle("gpt-5.1"), {
    status: "deprecated", deprecatedOn: "2026-10-01", retiresOn: "2027-04-01",
    replacement: "gpt-6.2-sol", note: undefined,
  });
  assert.equal(modelLifecycle("claude-opus-5-5"), undefined);
  assert.equal(modelLifecycle("claude-opus-4-50"), undefined);
  assert.equal(modelLifecycle("GROK-3").status, "retired");
  assert.equal(modelLifecycle("grok-3").retiresOn, undefined);
});

test("OpenAI audio, realtime, image and transcription deprecations", () => {
  for (const [ids, deprecatedOn, retiresOn, replacement] of [
    [["tts-1", "tts-1-hd"], "2026-10-01", "2027-01-06", "gpt-realtime-2.1-mini"],
    [["gpt-realtime", "gpt-4o-realtime"], "2026-07-20", "2027-01-20", "gpt-realtime-2.1"],
    [["gpt-realtime-mini", "gpt-4o-mini-realtime"], "2026-07-20", "2027-01-20", "gpt-realtime-2.1-mini"],
    [["gpt-audio", "gpt-4o-audio", "gpt-audio-mini", "gpt-4o-mini-audio"], "2026-07-20", "2027-01-20", "gpt-audio-1.5"],
    [["gpt-image-2"], "2026-11-10", "2027-02-10", "gpt-image-2.6-sunburst"],
    [["whisper-1", "gpt-4o-transcribe-diarize"], "2026-08-26", "2027-02-26", "gpt-live-transcribe"],
    [["gpt-realtime-2"], "2026-12-01", "2027-06-01", "gpt-realtime-2.1"],
    [["gpt-live-1"], "2026-12-01", "2027-06-01", "gpt-live-1.1"],
  ]) {
    for (const id of ids) {
      assert.deepEqual(modelLifecycle(id), {
        status: "deprecated", deprecatedOn, retiresOn, replacement, note: undefined,
      }, id);
    }
  }
  for (const id of ["gpt-realtime-2.1", "gpt-realtime-2.1-mini", "gpt-audio-1.5", "gpt-image-2.6-sunburst", "gpt-live-1.1"]) {
    assert.equal(modelLifecycle(id), undefined, id);
  }
});

test("requests preserve model ids and warn once even if the logger throws", async (t) => {
  const model = "grok-build-0.1";
  const warn = t.mock.method(console, "warn", () => { throw new Error("logger failed"); });
  const fetch = t.mock.method(globalThis, "fetch", async (_url, init) => {
    assert.equal(JSON.parse(init.body).model, model);
    return Response.json({ choices: [{ message: { role: "assistant", content: "ok" } }] });
  });
  const result = await new Chat({ model }).user("hello").generate({ apiKey: "test" });
  assert.equal(result, "ok");
  await XAI.request("/chat/completions", { apiKey: "test", json: { model } });
  assert.equal(fetch.mock.callCount(), 2);
  assert.equal(warn.mock.callCount(), 1);
  assert.match(warn.mock.calls[0].arguments[0], /grok-build-0\.1.*2026-11-19/);
});

test("the environment can silence lifecycle warnings", async (t) => {
  const previous = process.env.CHATOYANT_SILENCE_MODEL_WARNINGS;
  process.env.CHATOYANT_SILENCE_MODEL_WARNINGS = "1";
  t.after(() => {
    if (previous === undefined) delete process.env.CHATOYANT_SILENCE_MODEL_WARNINGS;
    else process.env.CHATOYANT_SILENCE_MODEL_WARNINGS = previous;
  });
  const warn = t.mock.method(console, "warn", () => {});
  t.mock.method(globalThis, "fetch", async () => Response.json({}));
  await XAI.request("/chat/completions", { apiKey: "test", json: { model: "grok-3" } });
  assert.equal(warn.mock.callCount(), 0);
});

test("Muse Spark Contributor retirements preserve historical prices", () => {
  for (const replacement of ["muse-spark-1.3", "muse-spark-1.2"]) {
    const id = `${replacement}-contributor`;
    assert.deepEqual(modelLifecycle(id), {
      status: "retired", deprecatedOn: undefined, retiresOn: "2026-12-16",
      replacement, note: undefined,
    });
    assert.deepEqual(getPricing(id), { input: 0.1, output: 0.2, cached: 0.002 });
    assert.equal(getContextWindow(id), 1048576);
    assert.equal(modelLifecycle(replacement), undefined);
  }
});

test("dated API shutdowns include older models and snapshot exceptions", () => {
  for (const [ids, deprecatedOn, retiresOn, replacement] of [
    // OpenAI past deprecations and Anthropic deprecation history, 2026-12-16.
    [[
      "gpt-5", "gpt-5-2025-08-07", "gpt-5-pro", "gpt-5-pro-2025-10-06", "o3", "o3-2025-04-16",
      "o3-pro", "o3-pro-2025-06-10",
    ], "2026-06-11", "2026-12-11", "gpt-6.2-sol"],
    [["gpt-5-mini", "gpt-5-mini-2025-08-07"], "2026-06-11", "2026-12-11", "gpt-6.1-terra"],
    [["gpt-5-nano", "gpt-5-nano-2025-08-07"], "2026-06-11", "2026-12-11", "gpt-6-luna"],
    [[
      "gpt-image-1.5", "gpt-image-1.5-2025-12-16", "chatgpt-image-latest",
    ], "2026-06-02", "2026-12-01", "gpt-image-2.6-sunburst"],
    [["gpt-3.5-turbo-completions", "ft-o4-mini-2025-04-16"], "2026-04-22", "2026-10-23", "gpt-5.6-terra"],
    [[
      "gpt-4-0613-completions", "gpt-4-completions", "gpt-4-1106-preview",
      "gpt-4-turbo-completions",
    ], "2026-04-22", "2026-10-23", "gpt-5.6-sol"],
    [["gpt-5.4-cyber"], "2026-09-11", "2026-10-01", undefined],
    [[
      "gpt-3.5-turbo-instruct", "babbage-002", "davinci-002", "gpt-3.5-turbo-1106",
    ], "2025-09-26", "2026-09-28", "gpt-5.6-terra"],
    [[
      "sora-2", "sora-2-pro", "sora-2-2025-10-06", "sora-2-2025-12-08", "sora-2-pro-2025-10-06",
    ], "2026-03-24", "2026-09-24", undefined],
    [["gpt-5.2-chat-latest", "gpt-5.3-chat-latest"], "2026-05-08", "2026-08-10", "gpt-5.6-sol"],
    [[
      "computer-use-preview-2025-03-11", "computer-use-preview",
      "gpt-4o-mini-search-preview-2025-03-11", "gpt-4o-search-preview-2025-03-11",
    ], "2026-04-22", "2026-07-23", "gpt-5.6-terra"],
    [["gpt-5-chat-latest", "gpt-5.1-chat-latest"], "2026-04-22", "2026-07-23", "gpt-5.6-sol"],
    [["gpt-audio-mini-2025-10-06"], "2026-04-22", "2026-07-23", "gpt-audio-1.5"],
    [["gpt-realtime-mini-2025-10-06"], "2026-04-22", "2026-07-23", "gpt-realtime-2.1-mini"],
    [["dall-e-2", "dall-e-3"], "2025-11-14", "2026-05-12", undefined],
    [[
      "gpt-4o-realtime-preview", "gpt-4o-realtime-preview-2025-06-03",
      "gpt-4o-realtime-preview-2024-12-17",
    ], "2025-09-15", "2026-05-07", "gpt-realtime-1.5"],
    [["gpt-4o-mini-realtime-preview"], "2025-09-15", "2026-05-07", "gpt-realtime-mini"],
    [["gpt-4o-audio-preview"], "2025-09-15", "2026-05-07", "gpt-audio-1.5"],
    [["gpt-4o-mini-audio-preview"], "2025-09-15", "2026-05-07", "gpt-audio-mini"],
    [["gpt-4-0314", "gpt-4-0125-preview", "gpt-4-turbo-preview-completions"], "2025-09-26", "2026-03-26", "gpt-5"],
    [["codex-mini-latest"], "2025-11-17", "2026-02-12", "gpt-5-codex-mini"],
    [[
      "text-moderation-007", "text-moderation-stable", "text-moderation-latest",
    ], "2025-04-28", "2025-10-27", "omni-moderation"],
    [["gpt-4o-realtime-preview-2024-10-01"], "2025-06-10", "2025-10-10", "gpt-realtime-1.5"],
    [["gpt-4o-audio-preview-2024-10-01"], "2025-06-10", "2025-10-10", "gpt-audio-1.5"],
    [["gpt-4.5-preview"], "2025-04-14", "2025-07-14", "gpt-4.1"],
    [["gpt-4-32k-0613"], "2024-06-06", "2025-06-06", "gpt-4o"],
    [["gpt-4-32k-0314"], "2023-06-13", "2025-06-06", "gpt-4o"],
    [["gpt-4-vision-preview", "gpt-4-1106-vision-preview"], "2024-06-06", "2024-12-06", "gpt-4o"],
    [["gpt-3.5-turbo-0613", "gpt-3.5-turbo-16k-0613"], "2023-11-06", "2024-09-13", "gpt-3.5-turbo"],
    [["gpt-3.5-turbo-0301"], "2023-06-13", "2024-09-13", "gpt-3.5-turbo"],
    [[
      "text-ada-001", "text-babbage-001", "text-curie-001", "text-davinci-001", "text-davinci-002",
      "text-davinci-003", "code-davinci-002",
    ], "2023-07-06", "2024-01-04", "gpt-3.5-turbo-instruct"],
    [["ada", "babbage"], "2023-07-06", "2024-01-04", "babbage-002"],
    [["curie", "davinci"], "2023-07-06", "2024-01-04", "davinci-002"],
    [["text-davinci-edit-001", "code-davinci-edit-001"], "2023-07-06", "2024-01-04", "gpt-4o"],
    [[
      "text-similarity-ada-001", "text-search-ada-doc-001", "text-search-ada-query-001",
      "code-search-ada-code-001", "code-search-ada-text-001", "text-similarity-babbage-001",
      "text-search-babbage-doc-001", "text-search-babbage-query-001",
      "code-search-babbage-code-001", "code-search-babbage-text-001", "text-similarity-curie-001",
      "text-search-curie-doc-001", "text-search-curie-query-001", "text-similarity-davinci-001",
      "text-search-davinci-doc-001", "text-search-davinci-query-001",
    ], "2023-07-06", "2024-01-04", "text-embedding-3-small"],
    [["code-davinci-001", "code-cushman-002", "code-cushman-001"], "2023-03-20", "2023-03-23", "gpt-4o"],
    [["claude-sonnet-4-20250514"], "2026-04-14", "2026-06-15", "claude-sonnet-5-5"],
    [["claude-opus-4-20250514"], "2026-04-14", "2026-06-15", "claude-opus-4-8"],
    [["claude-3-haiku-20240307"], "2026-02-19", "2026-04-20", "claude-haiku-4-5-20251001"],
    [["claude-3-5-haiku-20241022"], "2025-12-19", "2026-02-19", "claude-haiku-4-5-20251001"],
    [["claude-3-7-sonnet-20250219"], "2025-10-28", "2026-02-19", "claude-sonnet-5-5"],
    [["claude-3-5-sonnet-20240620", "claude-3-5-sonnet-20241022"], "2025-08-13", "2025-10-28", "claude-sonnet-5-5"],
    [["claude-3-opus-20240229"], "2025-06-30", "2026-01-05", "claude-opus-4-8"],
    [["claude-2.0", "claude-2.1"], "2025-01-21", "2025-07-21", "claude-opus-4-8"],
    [["claude-3-sonnet-20240229"], "2025-01-21", "2025-07-21", "claude-sonnet-5-5"],
    [[
      "claude-1.0", "claude-1.1", "claude-1.2", "claude-1.3", "claude-instant-1.0",
      "claude-instant-1.1", "claude-instant-1.2",
    ], "2024-09-04", "2024-11-06", "claude-haiku-4-5-20251001"],
  ]) {
    for (const id of ids) {
      assert.deepEqual(modelLifecycle(id), {
        status: "retired", deprecatedOn, retiresOn, replacement, note: undefined,
      }, id);
    }
  }
  for (const id of ["gpt-6-astra", "gpt-6.1-sol", "gpt-6.2-astra", "gpt-6.3-astra"]) {
    assert.equal(modelLifecycle(id), undefined, id);
  }
});
