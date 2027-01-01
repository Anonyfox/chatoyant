# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## 0.20.2 — 2027-01-01
### Added

- Add xAI grok-5-beta: 576,000-token context; beta promotional pricing per million tokens input $1.00, cached input $0.10, output $3.00 (list $2.00 / $0.20 / $6.00); prompts >= 256k are billed at the long-context tier, not modelled here.

## 0.20.1 — 2026-12-31
### Added

- [Muse Video 2](https://dev.meta.ai/docs/muse-video) costs $0.08 per generated second and $0.08 per input second for edits and continuations. Audio and reference images are included. Calculate it with `calculateVideoCost` (`inputDurationSeconds`) in JavaScript or `Chatoyant.Tokens.Pricing.calculate_video` (`input_duration_seconds`) in OCaml.
- [Muse Realtime Voice](https://dev.meta.ai/docs/muse-realtime-voice) costs $0.02 per connected minute, metered by the second including silence. Delegated tokens and web searches are billed separately. Calculate it with `calculateRealtimeVoiceCost` in JavaScript or `Chatoyant.Tokens.Pricing.calculate_realtime_voice` in OCaml.

Both SDKs use Meta’s [model IDs](https://dev.meta.ai/docs/models) and [published rates](https://dev.meta.ai/docs/pricing-rate-limits).

## 0.20.0 — 2026-12-29
### Added

- JavaScript generation options now include `retries`.
- `Session.Make_with_limits` and `Generator.Make_with_limits` take a runtime that can wait. `Make` still works with any clock, without retries and tool timeouts.

### Changed

- Requests of a chat are now sent again after a lost connection, a timeout, or HTTP 408, 409, 429, or 5xx, in OCaml and in JavaScript. `retries` was documented with a default of 3 but had no effect. `Retry-After` and `x-should-retry` are honored. Set `retries` to 0 for a single try.
- OCaml chats now use the documented timeouts of 120 seconds per request (60 for local providers) and 10 seconds per tool. They waited without limit before. `Some 0` still waits without limit.
- A custom OCaml `CHAT` provider now receives `timeout_ms = None` when nobody set a timeout.

### Fixed

- OCaml chats now apply `Options.timeout_ms`, `local_timeout_ms`, `tool_timeout_ms`, and the `timeout_ms` argument of `ask` and `generate`. A timeout set for the call wins over the one of the client.
- JavaScript streams now apply `timeout` until the answer begins.

## 0.19.8 — 2026-12-29
### Fixed

- OCaml tool loops now use `Options.max_tool_iterations`. They always stopped after 8 rounds before; the documented default of 50 now applies.
- Defaults set on an OCaml chat for `max_tool_iterations`, `retries`, `timeout_ms`, `local_timeout_ms`, and `tool_timeout_ms` are no longer replaced by the built-in values when a call does not set them.

## 0.19.7 — 2026-12-23

### Added

- Added pricing, cache rates, and 1,000,000-token windows for `claude-opus-5-6` and `claude-sonnet-5-6`. Both use always-on adaptive thinking.
- Added Standard short-context pricing and 1,050,000-token windows for `gpt-6.3-astra-law` and `gpt-6.2-cyber`.

### Changed

- Anthropic’s `balanced` preset now selects `claude-sonnet-5-6`. Opus and Sonnet pricing fallbacks now use 5.6 rates.

## 0.19.6 — 2026-12-22

### Added

- Added Standard short-context pricing for `gpt-6.3-astra` and `gpt-6.3-astra-healthcare` ($8 input, $40 output, and $0.40 cached input per million tokens).
- Added 1,050,000-token context windows for `gpt-6.3-astra` and `gpt-6.3-astra-healthcare`.

### Fixed

- Marked GPT-5, GPT-5 mini, GPT-5 nano, GPT-5 pro, o3, and o3-pro as retired on December 11, 2026. Added missing OpenAI and Anthropic retirement dates and replacements.
- `gpt-6.3-astra` now maps reasoning `off` to `low` effort and sends tool calls through the Responses API, like GPT-6.2 Astra.
- Recorded the December 16, 2026 retirement of Muse Spark 1.3 and 1.2 Contributor on Model API. Historical prices remain available.

## 0.19.5 — 2026-12-15

### Added

- Added standard pricing for Meta `muse-ember-1.1` ($0.07 input, $0.35 output, and $0.002 cached input per million tokens) and its 1,048,576-token context window.

### Fixed

- Lifecycle metadata and one-time deprecation warnings now cover these OpenAI models, grouped by shutdown date.
  - 2027-01-06 — `tts-1`, `tts-1-hd`.
  - 2027-01-20 — `gpt-realtime`, `gpt-4o-realtime`, `gpt-realtime-mini`, `gpt-4o-mini-realtime`, `gpt-audio`, `gpt-4o-audio`, `gpt-audio-mini`, `gpt-4o-mini-audio`.
  - 2027-02-10 — `gpt-image-2`.
  - 2027-02-26 — `whisper-1`, `gpt-4o-transcribe-diarize`.
  - 2027-06-01 — `gpt-realtime-2`, `gpt-live-1`.

## 0.19.4 — 2026-12-04

### Fixed

- Lifecycle lookups and deprecation warnings now recognise OpenAI dated snapshot ids such as `gpt-5-2025-08-07` (`-YYYY-MM-DD` suffix), so snapshots retiring on 2026-12-11 warn like their base model. `gpt-4o-mini-transcribe-2025-03-20` keeps its own dates (retires 2027-01-20).

## 0.19.3 — 2026-12-03

### Fixed

- JavaScript streaming calls now cancel the response body when you stop reading early.
- Anthropic streaming results now preserve the full JSON input for server tools such as web search.

### Added

- JavaScript Responses API results expose optional refusal text in `result.refusal`.

## 0.19.2 — 2026-12-02

### Fixed

- Correct `gpt-5.6-sol` Standard short-context pricing after the promotion ended on 2026-11-30. Per million tokens, input costs $5.00, output $30.00, and cached input $0.50.
- Warn for retired OpenAI models, including legacy GPT, o-series, Codex, deep research, and GPT Image models. Historical pricing and context lookups remain available.
- Report the 2026-11-30 Claude Sonnet 4.5 retirement and its replacement, `claude-sonnet-5-5`. Include the retirement dates and replacement for Claude Opus 4.1.
- Include OpenAI notice and shutdown dates in deprecation warnings. Affected GPT-5 and o3 models retire on 2026-12-11, followed by GPT-4o mini TTS on 2027-01-06, GPT-4o and GPT-4.1 models on 2027-01-14, `gpt-5.5-cyber-preview` on 2027-02-01, GPT-4o transcription models on 2027-02-26, and `gpt-5.1`, `gpt-5.3-codex`, and `gpt-5.4-nano` on 2027-04-01.

## 0.19.1 — 2026-11-27

### Fixed

- Mark xAI `grok-imagine-image-quality` and `grok-imagine-image-pro` as retired on 2026-11-02 with replacement `grok-imagine-image-2.0`; xAI now serves both as `grok-imagine-image-2.0` at low quality, at the same $0.04 per 1K image.

## 0.19.0 — 2026-11-26

### Added

- Expose first-party model lifecycle dates and recommended replacements in OCaml and JavaScript. Requests warn once per deprecated or retired model id.

## 0.18.1 — 2026-11-25

### Added

- Add Standard pricing and 1,050,000-token context windows for OpenAI `gpt-6.2-astra-healthcare`, `gpt-6.2-sol-healthcare`, `gpt-6-astra-healthcare`, and `gpt-6.1-sol-healthcare`. Promotional rates apply at least through December 31, 2026.

## 0.18.0 — 2026-11-18

### Added

- OpenAI `gpt-6.2-astra` and `gpt-6.2-sol` pricing ($8/$40/$0.40 and $2/$10/$0.10 per million tokens, Standard tier) and 1,050,000-token context windows, plus pricing for `gpt-6.2-astra-law`.

### Changed

- Presets follow the providers' current recommendations: OpenAI `best` and `reasoning` now resolve to `gpt-6.2-astra` (was `gpt-6-astra`), `balanced` to `gpt-6.2-sol` (was `gpt-6.1-sol`); Anthropic `best` and `reasoning` to `claude-fable-5-2` (was `claude-fable-5-1`). Each new target is cheaper per token than the model it replaces. Pass the old model id explicitly to keep the previous behaviour.

## 0.17.4 — 2026-11-12

### Fixed

- Preserve OCaml Anthropic signed thinking and redacted blocks in tool continuations, saved sessions, model changes, and streaming replay without changing existing public record or variant types.

- Add the official Anthropic model id `claude-mythos-5` at $10 input / $50 output / $1 cache hits / $12.50 5m and $20 1h cache writes per 1M tokens, with its 1M context window, in OCaml and JavaScript. Cost estimates previously fell back to Claude Fable 5.1 and undercounted cache hits at $0.25.

## 0.17.3 — 2026-11-11

### Added

- Add the official OpenAI model id `gpt-5.5-cyber-preview` at $12.50 input / $75 output / $1.25 cached per 1M tokens, matching the published Daybreak short-context price so cost estimates no longer fall back to GPT-5.4.

### Fixed

- Keep the JavaScript result and `toJSON()` message shape unchanged for Anthropic responses without thinking blocks; `providerReplay` is now only attached when a response contains `thinking` or `redacted_thinking` blocks.

### Changed

- Cache the parsed JSON Schema per schema object in JavaScript `validate`, so repeated validation against the same schema skips re-parsing.

## 0.17.2 — 2026-11-10

### Added

- Add matching OCaml and JavaScript prices for GPT-6 Cyber, Claude Fable/Mythos 5.2, and Muse Ember 1.0 (up to 200K input tokens), plus the confirmed 1M context windows for Fable/Mythos 5.2. Existing presets remain unchanged.
- Add context windows for GPT-6 Cyber and Muse Ember.

### Fixed

- Preserve Anthropic thinking blocks, including signatures, when JavaScript chat sessions replay tool calls; OCaml provider types carry signed thinking blocks too.

## 0.17.1 — 2026-11-05

### Fixed

- Translate JavaScript chat structured output formats when requests route to the Responses API.

- Update xAI Imagine quality/pro estimates to $0.04 per image after their November 2 redirect to Imagine 2.0 low billing.

## 0.17.0 — 2026-11-04

### Added

- Export `ChatJSON` for serialized conversation state and use it as the return type of `Chat.toJSON()`.

### Fixed

- Pricing for OpenAI's GPT-6 Rosalind (`gpt-6-rosalind`, $15 / $75 / $1.50 cached per 1M tokens, released 2026-10-30), `gpt-rosalind-research` and `gpt-rosalind-discovery` ($5 / $25 / $0.50), and the `gpt-6-astra-law` configuration ($10 / $50 / $1). They used to fall back to the `gpt-6.1-sol` or `gpt-5.4` family price, which undercounted Rosalind cost by 7.5x. OCaml and JS tables match.

## 0.16.1 — 2026-10-29

### Fixed

- JS `getPricing`: `grok-4-1-fast-reasoning` output is $0.50 per 1M tokens (was $1.50), and seven older Claude models (Fable 5, Opus 4.6 to 4.8, Sonnet 4.5/4.6, Haiku 4.5) now carry their 1-hour cache-write price, matching the OCaml tables.

### Tests

- `npm run test:models` (`scripts/check-model-parity.mjs`) compares every OCaml and JS pricing row, context window and preset and fails CI on any drift. `--json` prints the merged table.

### Docs

- Add a measured JavaScript LLM SDK size guide with a typechecked example, a JSON snapshot and `scripts/measure-sdk-size.mjs` for reruns.
- Docs site: bar charts under the intro of the SDK size page (from `doc/data`) and the OCaml guide (per-request cost from `lib/tokens/pricing.ml`); tables and long inline code no longer widen phone layouts, and the footer stays at the bottom on narrow screens.

## 0.16.0 — 2026-10-27

### Added

- OpenAI `gpt-6.1-terra`: pricing, context window, detection and request shaping in OCaml and JavaScript; presets are unchanged.
- Optional OCaml `?anthropic_version` on the native Anthropic constructors, plus `Anthropic.Http_with_version` for functor users. The default remains `2023-06-01`.
- Sitemap URLs include source-specific git modification dates; documentation CI fetches full history.

### Changed

- CI tests Node 22 and 24 and removes the deprecated setup-ocaml `dune-cache` input.

### Docs

- New guide: [Call GPT-6, Claude 5.5 and Grok 4.7 from OCaml with Eio](https://anonyfox.github.io/chatoyant/chatoyant/ocaml_llm_guide.html). Its code blocks are compiled from `examples/ocaml_llm_guide`.
- Docs site: every page now has `lang`, a canonical URL, a description and
  Open Graph tags; the build also writes `robots.txt`, `sitemap.xml` and
  `llms.txt`. Logo served as a 7.5 KB WebP instead of the 565 KB PNG, solid
  title colours instead of the animated gradient, reduced-motion support,
  `font-display: swap`, unique ids and labelled permalinks on API pages.

## 0.15.0 — 2026-10-24

Model data checked against the OpenAI, Anthropic, xAI and Meta pricing and
model pages on 2026-10-24.

### Changed

- Presets now point at each provider's current models. If you use
  `fast`, `cheap`, `balanced`, `best` or `reasoning`, your requests will go to
  a different model after upgrading:
  - OpenAI: `fast` gpt-5.6-luna -> gpt-6-luna, `cheap` gpt-5.4-mini ->
    gpt-6-luna, `balanced` gpt-5.6-terra -> gpt-6.1-sol, `best` gpt-5.6-sol ->
    gpt-6-astra, `reasoning` gpt-5.5-pro -> gpt-6-astra.
  - Anthropic: `fast` and `cheap` claude-haiku-4-5 -> claude-haiku-5-5,
    `balanced` claude-sonnet-5 -> claude-sonnet-5-5, `best` and `reasoning`
    claude-fable-5 -> claude-fable-5-1.
  - xAI: `fast` and `cheap` grok-4-1-fast-non-reasoning ->
    grok-4.20-0309-non-reasoning (xAI no longer lists the 4.1 Fast models),
    `best` and `reasoning` grok-4.5 -> grok-4.7. `balanced` stays on grok-4.3.
  - Meta: all presets muse-spark-1.2 -> muse-spark-1.3.
- Price updates (input / output / cached input, USD per 1M tokens):
  - gpt-5.6-sol 5 / 30 / 0.50 -> 4 / 20 / 0.40. This is OpenAI's promotional
    price, which runs until at least 2026-11-21.
  - gpt-5.6-terra 2.50 / 15 / 0.25 -> 2 / 12 / 0.20
  - gpt-5.6-luna 1 / 6 / 0.10 -> 0.20 / 1.20 / 0.02
  - gpt-4-turbo and gpt-4-turbo-2024-04-09 5 / 15 -> 10 / 30
  - claude-sonnet-5 3 / 15 / 0.30 -> 2 / 10 / 0.20, cache writes
    3.75 / 6 -> 2.50 / 4. The old introductory price is now the regular one.
  - grok-4.5 cached input 0.50 -> 0.30
- Unknown model ids are priced like the current model of their family:
  Claude Opus/Sonnet/Haiku/Fable fall back to the 5.5 and 5.1 models, `gpt-6*`
  to gpt-6.1-sol, other `grok-*` ids to grok-4.7, `muse-*` to muse-spark-1.3
  or muse-wonder-1.0. Before, any `gpt-*` id with an "o" in it was priced as
  gpt-4o; now only `gpt-4o*` ids are.
- GPT-6 requests no longer send temperature or top_p. GPT-6 Astra and
  GPT-6.1 Sol don't accept reasoning `none`, so `off` and `minimal` are sent as
  `low` for those two. In the JavaScript package, tool calls to Astra and
  6.1 Sol use the Responses API, which those models require for tools.
- Claude Opus/Sonnet/Haiku 5.5 and Fable/Mythos 5.1 never get a
  `thinking: disabled` config, since they always think. Claude Opus 5 is
  handled like Opus 4.7/4.8.
- The OCaml OpenAI provider also drops frequency and presence penalties for
  models that don't accept sampling parameters.
- The JavaScript price and context-window tables now include every model the
  OCaml tables have.

### Added

- Pricing, context windows and provider detection for gpt-6-astra,
  gpt-6.1-sol, gpt-6-sol, gpt-6-luna, gpt-5.6-cyber, gpt-5.5-cyber,
  gpt-5.3-codex, chat-latest, gpt-5-search-api, claude-fable-5-1,
  claude-mythos-5-1, claude-opus-5-5, claude-opus-5, claude-sonnet-5-5,
  claude-haiku-5-5, grok-4.7, grok-4.6, grok-build-0.1,
  grok-imagine-image-2.0, grok-imagine-image-quality, grok-imagine-video-1.5,
  grok-imagine-video-1.5-lite, muse-spark-1.3, muse-spark-1.3-contributor
  and muse-wonder-1.0.

### Notes

- Cost estimates use the standard price. The higher long-context rates
  (OpenAI above 272K input tokens, xAI at 200K+ prompt tokens, Claude
  Haiku 5.5 above 100K) are not applied.
- These ids are retired on the providers' own APIs but still resolve for
  pricing and detection: claude-opus-4-1, claude-opus-4, claude-sonnet-4,
  claude-3-5-haiku and the other claude-3 models; grok-4-1-fast-*,
  grok-code-fast-1, grok-3* and grok-4-0709.

## 0.14.0 — 2026-08-15
### Added

- **Image and file attachments on messages, across providers and both
  languages.** Messages carry provider-neutral attachments (`kind:
  "image" | "file"`, sourced from a URL, base64 data + media type, or a
  provider file id), and each adapter renders them into its native wire
  blocks: OpenAI/Meta Chat Completions content parts and Responses input
  items, Anthropic image/document blocks (typed `Image`/`Document`
  content-block variants in the OCaml client), and xAI image parts. In
  JavaScript, `chat.user(text, { images, files, attachments, metadata })`
  attaches media (a plain second argument keeps its legacy metadata
  meaning); in OCaml, `Message.user ~attachments` / `Chat.user
  ~attachments`. Attachments round-trip through session serialization.
  Combinations a wire cannot express fail with descriptive typed errors
  instead of provider 400s (image-by-file-id and file-by-URL on chat
  completions point at the Responses API; xAI is images-only).
- **Files APIs: upload once, reference forever.** `uploadFile`,
  `listFiles`, `getFile`, and `deleteFile` on the `OpenAI`, `Meta`, and
  `Anthropic` namespaces (multipart uploads from a Blob/File or `{ data,
  filename, mediaType }`; OpenAI/Meta default to the `user_data` purpose).
  Anthropic's `files-api-2025-04-14` beta header is applied automatically —
  on file operations and whenever a message references a file id. File-id
  attachments keep multi-turn conversations cheap: history re-sends only
  the id, never the bytes.
- **Typed Responses API surface.** `OpenAI.createResponse` and
  `Meta.createResponse` accept messages (attachments included) and return
  the normalized generation result with usage detail (cached and reasoning
  tokens); `responseStructured` does structured output through the
  Responses `text.format` with OpenAI-strict projection and schema
  validation — a returned object is a validated object. Replaces
  hand-rolled `request("/responses", ...)` calls.

### Fixed

- **Provider HTTP failures throw `ProviderError` everywhere.** Chat,
  streaming, and raw-request paths previously threw plain `Error`s despite
  the documented `ProviderError` contract. Failures now carry `status` and
  the provider envelope's `errorType`/`errorCode`/`errorParam` plus the
  parsed body in `raw`, with the message text unchanged, so existing
  `catch` logic keeps working. `ProviderError.unknownProvider` lists the
  current model signatures (including `muse`) instead of a stale
  hardcoded set.

## 0.13.0 — 2026-08-11
### Added

- **Meta Model API (Muse Spark) as a first-class provider.** Provider id
  `meta` with model detection for `muse-*`, served at
  `https://api.meta.ai/v1` (`META_API_KEY`, with Meta's own `MODEL_API_KEY`
  honored as a fallback). The native OCaml adapter
  (`Chatoyant_provider.Meta`, plus `Chatoyant.meta` / `Chat.meta` /
  `Provider.meta` in the Eio runtime) rides the OpenAI-compatible
  `/v1/responses` protocol and reuses the OpenAI serializers; the JavaScript
  package integrates through the shared OpenAI-compatible machinery,
  namespace (`Meta`, `MetaClient`, `createMetaClient`, `META_MODELS`),
  presets, pricing, and context windows included. Muse Spark's wire rules are
  applied automatically in both worlds: reasoning cannot be disabled
  (`reasoning: "off"` omits the field; `minimal`–`xhigh` pass through),
  `stop` sequences and non-`"auto"` tool choices are dropped instead of
  failing the request with the API's 400, `maxTokens` maps to
  `max_completion_tokens` on chat completions, sampling parameters pass
  through, structured output uses the strict schema paths, and
  `webSearch: true` runs the built-in `web_search` tool on `/v1/responses`.
  All three hosted models are priced ($1.25/$4.25 per MTok, cached $0.15;
  1,048,576-token context): `muse-spark-1.2`, `muse-spark-1.1`, and
  `muse-spark-1.2-contributor` — the discounted contributor tier permits
  Meta to train on request data, so presets always resolve to the standard
  `muse-spark-1.2` and never select it.

## 0.12.5 — 2026-07-10
### Fixed

- **Function tools no longer 400 under strict mode.** The JS package sent
  every tool with `strict: true` but left the parameters schema unprojected —
  any tool with an optional parameter (or a nested object) violated OpenAI's
  strict-schema rules (exhaustive `required`, `additionalProperties: false`
  at every level) and the request failed on every model. Tool parameter
  schemas are now OpenAI-strict-projected like the native OCaml provider has
  always done, on both `/v1/chat/completions` and `/v1/responses`; if a
  schema cannot be projected it is sent without `strict` instead of as a
  request the API rejects. Optional parameters declared via field descriptors
  (`Schema.String({ optional: true })`) or the plain shorthand
  (`{ type: "string", optional: true }`) reach the wire as nullable and stay
  legal for local argument validation — the executor sees the parameter as
  `null` or absent, as before. The shorthand's `optional` marker no longer
  leaks into wire schemas (it is not a JSON Schema keyword), and Anthropic
  tool schemas keep their partial `required` untouched.
- **Provider-client tool and structured surfaces restored to the 0.11.x
  contracts.** `chatWithTools`/`messageWithTools` accept plain tool
  definitions again (with or without `execute`, including wire-format
  `{ type: "function", function }`), send them projected, and return the
  model's tool calls to the caller from a single request instead of throwing
  (`Tool execute function is required`) or running the executing tool loop.
  `chat({ tools })` with definition-only tools makes a single request and
  returns the calls instead of throwing. `chatStructured` projects `{ name,
  schema }` wrappers before sending them strict (previously the wrapper's
  schema went raw with `strict: true` — the same rejection class as the tool
  bug). `Anthropic.messageStructured`/`chatStructured` use a forced tool
  again instead of sending an OpenAI `response_format` payload the Anthropic
  API rejects. `tool_choice` now also carries over (in flat form) when tool
  requests route through `/v1/responses`.

## 0.12.4 — 2026-07-10
### Fixed

- **`generateData`/`genData` enforce structured output again.** The JS
  compatibility path ignored the schema entirely — it sent a plain text
  request and silently returned prose when `JSON.parse` failed. With a schema
  it now requests strict structured output (OpenAI-strict-projected
  `response_format` for OpenAI-compatible providers, a forced tool for
  Anthropic — the 0.11.x contract), validates the parsed object against the
  schema, and throws on non-conforming output instead of degrading to text.
  Without a schema the legacy parse-or-passthrough behavior is unchanged.
- **Sampling parameters no longer 400 on locked OpenAI generations.** The
  gpt-5 (5.0), gpt-5.5, gpt-5.6, and o-series models reject `temperature`,
  `top_p`, `frequency_penalty`, and `presence_penalty` (only defaults are
  supported) on both `/v1/chat/completions` and `/v1/responses`; the 5.1–5.4
  generations accept them. Both the JS package and the native OCaml provider
  now omit these parameters for locked models, so `creativity` presets and
  streaming defaults work across the whole model range.

## 0.12.3 — 2026-07-10
### Fixed

- **gpt-5.6 function tools no longer 400.** OpenAI applies a server-side
  reasoning default to the gpt-5.6 family that `/v1/chat/completions` rejects
  in combination with function tools. The JS package now sends an explicit
  `reasoning_effort: "none"` on tool requests when no reasoning is asked for
  (OpenAI's documented remedy), and routes tool requests with active
  reasoning (`reasoning: "low" | "medium" | "high"`) through `/v1/responses`,
  which supports the combination — matching the native OCaml provider, which
  already lived on that endpoint. Verified live against the API.
- **`maxTokens` works on gpt-5.x / o-series chat requests.** These models
  reject the legacy `max_tokens` parameter; the JS package now sends
  `max_completion_tokens` for them (older models keep `max_tokens`).

## 0.12.2 — 2026-07-09
### Added

- **New models (July 2026 launches):** OpenAI GPT-5.6 family (`gpt-5.6-sol`,
  `gpt-5.6-terra`, `gpt-5.6-luna`) plus `gpt-5.5`/`gpt-5.5-pro`; Anthropic
  `claude-fable-5`, `claude-opus-4-8`, `claude-opus-4-7`, and `claude-sonnet-5`;
  xAI `grok-4.5` and `grok-4.3` — with pricing, context windows, and model
  registry entries.
- **Anthropic request shaping per model generation.** Claude 4.7+/Sonnet 5
  requests use adaptive thinking (`{type: "adaptive", display: "summarized"}`)
  with `output_config.effort`, and drop `temperature`/`top_p` (rejected with a
  400 upstream); Fable 5 never sends a disabled thinking config. Older models
  keep the legacy `budget_tokens` surface unchanged.

### Changed

- **Presets track the current generation:** `best`/`balanced`/`reasoning` now
  resolve to `gpt-5.6-sol`/`gpt-5.6-terra`/`gpt-5.5-pro` (OpenAI),
  `claude-fable-5`/`claude-sonnet-5`/`claude-fable-5` (Anthropic), and
  `grok-4.5`/`grok-4.3`/`grok-4.5` (xAI); OpenAI `fast` is `gpt-5.6-luna`.
- **Pricing corrections:** grok-4.20 dropped to $1.25/$2.50 per MTok
  (cached $0.20) and its context window is 1M, matching xAI's current sheet.

## 0.12.1 — 2026-07-03
### Fixed

- **opam lower-bounds:** constrain the TLS/crypto/HTTP stack (`tls`, `tls-eio`,
  `x509`, `ca-certs`, `mirage-crypto-rng` to `>= 1.0.0`; `cohttp-eio` and `http`
  to `>= 6.0.0`). The native runtime uses the result-returning `Tls.Config.client`
  introduced in tls 1.0, so pre-1.0 versions no longer resolve.
- **opam sandbox:** the Eio HTTP transport test (`test_eio`) moves from `@runtest`
  to a dedicated `@integration` alias. It binds a local socket, which the
  network-less opam sandbox rejects (`bind: EPERM`); CI and `make test` still run
  it via `dune build @integration`.

## 0.12.0 — 2026-07-02
### Changed

- **Rewrote Chatoyant as an OCaml-first SDK.** The library now exposes a native
  Eio API with result-returning calls and `.mli` contracts. The npm package is
  generated from the OCaml implementation with Melange and bundled with esbuild,
  and has no runtime npm dependencies.
- **JavaScript imports move to the package root.** The former subpath entry
  points (`chatoyant/core`, `chatoyant/schema`, `chatoyant/tokens`,
  `chatoyant/providers/*`) are collapsed into root exports and namespace
  objects. This is a breaking change for JavaScript consumers.
- **Provider errors are consolidated into `ProviderError`.** The per-provider
  error classes and guards (`OpenAIError`/`isOpenAIError`, `AnthropicError`,
  `XAIError`, `LocalError`, ...) are gone; catch `ProviderError` and branch on
  its `provider` field instead.
- **Low-level helper exports are removed.** The preset lookup tables and
  helpers (`MODEL_PRESETS`, `CREATIVITY_PRESETS`, `REASONING_PRESETS` and
  friends) are no longer exported — the `model: "fast"`, `creativity`, and
  `reasoning` options still resolve exactly as before. The per-provider
  SSE/accumulator toolkit (`parseSSEStream`, `createAccumulator`, ...),
  `chatStreamToWritable`/`messageStreamToWritable`, and
  `buildHeaders`/`buildUrl` are internal now; use the `chatStream*` /
  `messageStream*` namespace methods.
- **The TypeScript type vocabulary is rebuilt.** Provider wire types and
  per-call option interfaces from the old package are replaced by a smaller
  set of provider-neutral types (`GenerationOptions`, `GenerationResult`,
  `Usage`, `ProviderId`, schema/JSON Schema types). Model name unions widen to
  `string`. Some names change: `MessageRole` → `Role`,
  `GenerateOptions` → `GenerationOptions`, `SchemaConstructor` → `SchemaClass`,
  `InferSchema` → `InferSchemaInstance`/`InferSchemaInput`.

### Added

- Native OCaml provider clients for OpenAI, Anthropic, xAI, OpenRouter, and
  local OpenAI-compatible servers.
- A standalone Draft 2020-12 JSON Schema parser and validator with OpenAI strict
  projection and typed OCaml codec generation.
- A `chatoyant.ppx` providing the `module%tool` syntax and
  `[@@deriving chatoyant]` codecs.

## 0.11.1 — 2026-04-15

- Final release of the TypeScript implementation. Earlier changelog history is
  available in the Git log prior to the OCaml port.
