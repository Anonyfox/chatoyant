import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { test } from "node:test";
import vm from "node:vm";
import { main } from "../../scripts/check-model-parity.mjs";

test("Muse Ember 1.1 has standard pricing and context in both catalogs", async () => {
  let result;
  assert.equal(await main(["--json"], undefined, {
    log: (json) => { result = JSON.parse(json); },
    error: (error) => assert.fail(error),
  }), 0);
  assert.deepEqual(result.models["muse-ember-1.1"], {
    price: { input: 0.07, output: 0.35, cached: 0.002 },
    contextWindow: 1048576,
  });
  const source = await readFile(new URL("../../js/chatoyant_internal.ml", import.meta.url), "utf8");
  const declaration = source.match(/const META_MODELS = Object.freeze\(\[[\s\S]*?\]\);/)?.[0];
  assert.ok(declaration);
  assert.ok(vm.runInNewContext(`${declaration} META_MODELS.includes("muse-ember-1.1")`));
});

test("December OpenAI models have matching catalog entries", async () => {
  let result;
  assert.equal(await main(["--json"], undefined, {
    log: (json) => { result = JSON.parse(json); },
    error: (error) => assert.fail(error),
  }), 0);
  const source = await readFile(new URL("../../js/chatoyant_internal.ml", import.meta.url), "utf8");
  const declaration = source.match(/const OPENAI_MODELS = Object.freeze\(\[[\s\S]*?\]\);/)?.[0];
  assert.ok(declaration);
  const models = vm.runInNewContext(`${declaration} OPENAI_MODELS`);
  for (const id of ["gpt-6.3-astra", "gpt-6.3-astra-healthcare"]) {
    assert.ok(models.includes(id), id);
    assert.equal(result.models[id].contextWindow, 1050000, id);
  }
  for (const id of ["gpt-6.3-astra", "gpt-6.3-astra-healthcare"]) {
    assert.deepEqual(result.models[id].price, { input: 8, output: 40, cached: 0.4 }, id);
  }
});
