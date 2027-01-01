let version = "0.0.0-port"

module Chatoyant_js_base = struct
  module Runtime = Chatoyant_runtime
  module Tokens = Chatoyant_tokens
  module Schema = Chatoyant_schema
  module Provider = Chatoyant_provider
  module Core = Chatoyant_core
end

module Js_fake_provider : Chatoyant_js_base.Provider.Provider.CHAT = struct
  let id = Chatoyant_js_base.Provider.Provider.Openai

  let generate messages _options =
    if messages = [] then
      Error
        (Chatoyant_js_base.Provider.Provider.Runtime_error "missing messages")
    else
      Ok
        {
          Chatoyant_js_base.Provider.Provider.content = "fake js";
          reasoning_content = "";
          usage =
            {
              Chatoyant_js_base.Tokens.Cost.empty_usage with
              input_tokens = 10;
              output_tokens = 5;
              total_tokens = 15;
            };
          usage_source = Chatoyant_js_base.Tokens.Cost.Provider_reported;
          tool_calls = [];
          finish_reason = Some "stop";
          raw = None;
        }
end

module Js_clock = struct
  let value = ref 1_000

  let now_ms () =
    let current = !value in
    value := current + 50;
    current
end

module Js_session =
  Chatoyant_js_base.Core.Session.Make (Js_fake_provider) (Js_clock)

module Js_shortcuts =
  Chatoyant_js_base.Core.Shortcuts.Make (Js_fake_provider) (Js_clock)

type js_value
type js_chat_class
type js_function

let default_timeout = 120_000 [@@mel.as "DEFAULT_TIMEOUT"]
let default_retries = 3 [@@mel.as "DEFAULT_RETRIES"]
let default_tool_timeout = 10_000 [@@mel.as "DEFAULT_TOOL_TIMEOUT"]
let default_max_tool_iterations = 8 [@@mel.as "DEFAULT_MAX_TOOL_ITERATIONS"]
let json_field = Chatoyant_js_base.Runtime.Json.field

let json_string_field name json =
  Option.bind (json_field name json) Chatoyant_js_base.Runtime.Json.as_string

let json_float_field name json =
  Option.bind (json_field name json) Chatoyant_js_base.Runtime.Json.as_float

let json_int_field name json =
  Option.bind (json_field name json) Chatoyant_js_base.Runtime.Json.as_int

let parse_json_or_object text =
  match Chatoyant_js_base.Runtime.Json.parse text with
  | Ok json -> json
  | Error _ -> Chatoyant_js_base.Runtime.Json.Object []

let options_of_json_text text =
  let json = parse_json_or_object text in
  {
    Chatoyant_js_base.Core.Options.default with
    model = json_string_field "model" json;
    temperature = json_float_field "temperature" json;
    max_tokens =
      (match json_int_field "maxTokens" json with
      | Some _ as value -> value
      | None -> json_int_field "max_tokens" json);
    timeout_ms =
      (match json_int_field "timeout" json with
      | Some _ as value -> value
      | None -> json_int_field "timeout_ms" json);
    extra = json_field "extra" json;
  }

let provider_error_to_string = function
  | Chatoyant_js_base.Provider.Provider.Missing_api_key { provider; env_key } ->
      "missing API key for "
      ^ Chatoyant_js_base.Provider.Provider.string_of_id provider
      ^ " (" ^ env_key ^ ")"
  | Http_error { status; body } -> "HTTP " ^ string_of_int status ^ ": " ^ body
  | Decode_error message -> "decode error: " ^ message
  | Unsupported message -> "unsupported: " ^ message
  | Runtime_error message -> message

let json_string value = Chatoyant_js_base.Runtime.Json.String value

let json_object_to_string fields =
  Chatoyant_js_base.Runtime.Json.Object fields
  |> Chatoyant_js_base.Runtime.Json.to_string

let ok_state state =
  json_object_to_string
    [
      ("ok", Chatoyant_js_base.Runtime.Json.Bool true);
      ("state", Chatoyant_js_base.Runtime.Json.to_string state |> json_string);
    ]

let ok_generation state result =
  json_object_to_string
    [
      ("ok", Chatoyant_js_base.Runtime.Json.Bool true);
      ( "state",
        Chatoyant_js_base.Runtime.Json.to_string (Js_session.to_json state)
        |> json_string );
      ("text", json_string result.Chatoyant_js_base.Core.Result.content);
      ("result", Chatoyant_js_base.Core.Result.generation_to_json result);
    ]

let error_response message =
  json_object_to_string
    [
      ("ok", Chatoyant_js_base.Runtime.Json.Bool false);
      ("error", json_string message);
    ]

let json_schema_error_result keyword message =
  Chatoyant_js_base.Runtime.Json.Object
    [
      ("valid", Chatoyant_js_base.Runtime.Json.Bool false);
      ( "errors",
        Chatoyant_js_base.Runtime.Json.Array
          [
            Chatoyant_js_base.Runtime.Json.Object
              [
                ("instancePath", Chatoyant_js_base.Runtime.Json.String "");
                ("schemaPath", Chatoyant_js_base.Runtime.Json.String "");
                ("keyword", Chatoyant_js_base.Runtime.Json.String keyword);
                ("message", Chatoyant_js_base.Runtime.Json.String message);
              ];
          ] );
    ]
  |> Chatoyant_js_base.Runtime.Json.to_string

let json_schema_options_of_text text =
  let json = parse_json_or_object text in
  let resources =
    match json_field "resources" json with
    | Some (Chatoyant_js_base.Runtime.Json.Array resources) ->
        resources
        |> List.filter_map (function
          | Chatoyant_js_base.Runtime.Json.Object fields -> (
              match
                ( Option.bind
                    (List.assoc_opt "uri" fields)
                    Chatoyant_js_base.Runtime.Json.as_string,
                  List.assoc_opt "schema" fields )
              with
              | Some uri, Some schema ->
                  Some
                    Chatoyant_js_base.Schema.Json_schema.Resolver.
                      { uri; schema }
              | _ -> None)
          | _ -> None)
    | _ -> []
  in
  {
    Chatoyant_js_base.Schema.Json_schema.Validator.format_assertion =
      (match json_field "formatAssertion" json with
      | Some (Chatoyant_js_base.Runtime.Json.Bool value) -> value
      | _ -> false);
    resources;
  }

(* The JS bridge retains this closure only while the schema's serialized value
   is unchanged. Options/resources and data are deliberately parsed per call. *)
let json_schema_compile schema_text =
  let parsed = Chatoyant_js_base.Runtime.Json.parse schema_text in
  let compiled =
    Result.map Chatoyant_js_base.Schema.Json_schema.of_json parsed
  in
  fun data_text options_text ->
    match (compiled, Chatoyant_js_base.Runtime.Json.parse data_text) with
    | Error message, _ -> json_schema_error_result "schema" message
    | _, Error message -> json_schema_error_result "data" message
    | Ok (Error error), Ok _ -> json_schema_error_result "schema" error.message
    | Ok (Ok schema), Ok data ->
        let options = json_schema_options_of_text options_text in
        Chatoyant_js_base.Schema.Json_schema.validate ~options schema data
        |> Chatoyant_js_base.Schema.Json_schema.Output.to_json
        |> Chatoyant_js_base.Runtime.Json.to_string

let json_schema_project_openai_strict schema_text =
  match Chatoyant_js_base.Runtime.Json.parse schema_text with
  | Error message -> json_schema_error_result "schema" message
  | Ok json -> (
      match Chatoyant_js_base.Schema.Json_schema.of_json json with
      | Error error -> json_schema_error_result "schema" error.message
      | Ok schema ->
          let projected =
            Chatoyant_js_base.Schema.Json_schema.Project.openai_strict schema
          in
          projected.schema |> Chatoyant_js_base.Schema.Json_schema.to_json
          |> Chatoyant_js_base.Runtime.Json.to_string)

let session_of_state state_json =
  match Chatoyant_js_base.Runtime.Json.parse state_json with
  | Error message -> Error message
  | Ok json -> Js_session.of_json json

let js_chat_create_state config_json =
  let config = parse_json_or_object config_json in
  let model =
    Option.value (json_string_field "model" config) ~default:"gpt-4o"
  in
  Js_session.create ~model ()
  |> Js_session.to_json |> Chatoyant_js_base.Runtime.Json.to_string

let js_chat_model state_json =
  match session_of_state state_json with
  | Error _ -> "gpt-4o"
  | Ok session -> Js_session.model session

let js_chat_set_model state_json model =
  match session_of_state state_json with
  | Error message -> error_response message
  | Ok session ->
      ignore (Js_session.set_model model session);
      ok_state (Js_session.to_json session)

let js_chat_add_message state_json role content =
  match session_of_state state_json with
  | Error message -> error_response message
  | Ok session ->
      let session =
        match role with
        | "system" -> Js_session.system content session
        | "assistant" -> Js_session.assistant content session
        | "user" | _ -> Js_session.user content session
      in
      ok_state (Js_session.to_json session)

let js_chat_clear_messages state_json =
  match session_of_state state_json with
  | Error message -> error_response message
  | Ok session ->
      ignore (Js_session.clear_messages session);
      ok_state (Js_session.to_json session)

let js_chat_messages_json state_json =
  match Chatoyant_js_base.Runtime.Json.parse state_json with
  | Ok json -> (
      match json_field "messages" json with
      | Some messages -> Chatoyant_js_base.Runtime.Json.to_string messages
      | None -> "[]")
  | Error _ -> "[]"

let js_chat_last_result_json state_json =
  match Chatoyant_js_base.Runtime.Json.parse state_json with
  | Ok json -> (
      match json_field "lastResult" json with
      | Some result -> Chatoyant_js_base.Runtime.Json.to_string result
      | None -> "null")
  | Error _ -> "null"

let js_chat_generate state_json options_json =
  match session_of_state state_json with
  | Error message -> error_response message
  | Ok session -> (
      let options = options_of_json_text options_json in
      match Js_session.generate_with_result ~options session with
      | Error error -> error_response (provider_error_to_string error)
      | Ok result -> ok_generation session result)

let js_chat_roundtrip_state state_json =
  match session_of_state state_json with
  | Error message -> error_response message
  | Ok session -> ok_state (Js_session.to_json session)

let bytes_to_base64 : js_function =
  [%mel.raw
    {|
function bytesToBase64(bytes) {
  const view = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes.buffer ?? bytes);
  if (typeof Buffer !== "undefined") return Buffer.from(view).toString("base64");
  let binary = "";
  for (const byte of view) binary += String.fromCharCode(byte);
  return btoa(binary);
}
|}]
[@@mel.as "bytesToBase64"]

(* Provider-neutral attachment: { kind: "image"|"file", url | data+mediaType |
   fileId, filename? }. File ids come from the provider Files APIs and keep
   follow-up turns cheap: history re-sends only the id, never the bytes. *)
let normalize_attachment : js_function =
  [%mel.raw
    {|
function normalizeAttachment(kind, value) {
  if (value == null) throw new TypeError(`Invalid ${kind} attachment: value is required`);
  if (typeof value === "string") {
    if (value.startsWith("data:")) {
      const match = /^data:([^;,]+)?(;base64)?,(.*)$/s.exec(value);
      if (!match || !match[2]) throw new TypeError(`Invalid ${kind} attachment data URI (must be base64)`);
      return { kind, data: match[3], mediaType: match[1] || "application/octet-stream" };
    }
    if (/^https?:\/\//.test(value)) return { kind, url: value };
    return { kind, fileId: value };
  }
  if (typeof value !== "object") throw new TypeError(`Invalid ${kind} attachment: expected string or object`);
  if (value.kind === "image" || value.kind === "file") kind = value.kind;
  const out = { kind };
  if (value.url) out.url = String(value.url);
  else if (value.fileId ?? value.file_id) out.fileId = String(value.fileId ?? value.file_id);
  else if (value.data !== undefined) {
    out.data = typeof value.data === "string" ? value.data : bytesToBase64(value.data);
    out.mediaType = value.mediaType || value.media_type || "application/octet-stream";
  } else {
    throw new TypeError(`Invalid ${kind} attachment: needs url, data, or fileId`);
  }
  const filename = value.filename ?? value.name;
  if (filename) out.filename = String(filename);
  return out;
}
|}]
[@@mel.as "normalizeAttachment"]

let normalize_attachment_list : js_function =
  [%mel.raw
    {|
function normalizeAttachmentList(options = {}) {
  const list = [];
  for (const value of options.attachments || []) {
    list.push(normalizeAttachment(value?.kind === "file" ? "file" : "image", value));
  }
  for (const value of options.images || []) list.push(normalizeAttachment("image", value));
  for (const value of options.files || []) list.push(normalizeAttachment("file", value));
  return list;
}
|}]
[@@mel.as "normalizeAttachmentList"]

let attachment_data_uri : js_function =
  [%mel.raw
    {|
function attachmentDataUri(attachment) {
  return `data:${attachment.mediaType || "application/octet-stream"};base64,${attachment.data}`;
}
|}]
[@@mel.as "attachmentDataUri"]

let message : js_function =
  [%mel.raw
    {|
class Message {
  constructor(role, content, options = {}) {
    if (!["system", "user", "assistant", "tool"].includes(role)) {
      throw new TypeError("Invalid role: must be 'system' | 'user' | 'assistant' | 'tool'");
    }
    if (typeof content !== "string") {
      throw new TypeError("Invalid content: must be a string");
    }
    this.role = role;
    this.content = content;
    this.name = options.name;
    this.toolCallId = options.toolCallId ?? options.tool_call_id;
    this.toolCalls = options.toolCalls ?? options.tool_calls;
    this.metadata = options.metadata;
    if (options.providerReplay !== undefined) this.providerReplay = JSON.parse(JSON.stringify(options.providerReplay));
    const attachments = normalizeAttachmentList(options);
    if (attachments.length) this.attachments = attachments;
  }

  toJSON() {
    const json = { role: this.role, content: this.content };
    if (this.name !== undefined) json.name = this.name;
    if (this.toolCallId !== undefined) json.toolCallId = this.toolCallId;
    if (this.toolCalls !== undefined) json.toolCalls = this.toolCalls;
    if (this.metadata !== undefined) json.metadata = this.metadata;
    if (this.providerReplay !== undefined) json.providerReplay = JSON.parse(JSON.stringify(this.providerReplay));
    if (this.attachments !== undefined) json.attachments = this.attachments;
    return json;
  }

  static fromJSON(json) {
    if (!json || typeof json !== "object") {
      throw new TypeError("Invalid message JSON: must be an object");
    }
    return new Message(json.role, json.content, json);
  }

  static system(content, metadata) { return new Message("system", content, { metadata }); }
  static user(content, metadata) { return new Message("user", content, { metadata }); }
  static assistant(content, metadata) { return new Message("assistant", content, { metadata }); }
  static assistantToolCall(toolCalls, metadata) {
    return new Message("assistant", "", { toolCalls, metadata });
  }
  static tool(content, toolCallId, metadata) {
    return new Message("tool", content, { toolCallId, metadata });
  }

  withContent(content) {
    return new Message(this.role, content, this.toJSON());
  }

  withMetadata(metadata) {
    return new Message(this.role, this.content, {
      ...this.toJSON(),
      metadata: { ...(this.metadata || {}), ...(metadata || {}) },
    });
  }

  isSystem() { return this.role === "system"; }
  isUser() { return this.role === "user"; }
  isAssistant() { return this.role === "assistant"; }
  isTool() { return this.role === "tool"; }
  hasToolCalls() { return Array.isArray(this.toolCalls) && this.toolCalls.length > 0; }
}
|}]
[@@mel.as "Message"]

let schema_error : js_function =
  [%mel.raw
    {|
class SchemaError extends Error {
  constructor(message, details) {
    super(message);
    this.name = "SchemaError";
    this.details = details;
  }
}
|}]
[@@mel.as "SchemaError"]

let json_schema_class : js_function =
  [%mel.raw
    {|
(() => {
// Keep only the latest serialized version per object; WeakMap entries do not
// retain schemas. Serialization detects nested edits, replacements and toJSON.
const jsonSchemaValidators = new WeakMap();
class JsonSchema {
  constructor(schema = true) {
    this.schema = Schema.toJSON(schema);
  }

  static parse(schema) {
    return new JsonSchema(schema);
  }

  static fromJSON(json) {
    return new JsonSchema(json);
  }

  static validate(schema, data, options = {}) {
    const json = Schema.toJSON(schema);
    const text = JSON.stringify(json);
    const cacheable = json !== null && typeof json === "object";
    let cached = cacheable ? jsonSchemaValidators.get(json) : undefined;
    if (!cached || cached.text !== text) {
      cached = { text, validate: json_schema_compile(text) };
      if (cacheable) jsonSchemaValidators.set(json, cached);
    }
    return JSON.parse(cached.validate(JSON.stringify(data), JSON.stringify(options || {})));
  }

  static projectOpenAIStrict(schema) {
    return new JsonSchema(JSON.parse(json_schema_project_openai_strict(JSON.stringify(Schema.toJSON(schema)))));
  }

  validate(data, options = {}) {
    return JsonSchema.validate(this.schema, data, options).valid;
  }

  validateDetailed(data, options = {}) {
    return JsonSchema.validate(this.schema, data, options);
  }

  toJSON() {
    return this.schema;
  }

  stringify() {
    return JSON.stringify(this.schema);
  }
}
return JsonSchema;
})()
|}]
[@@mel.as "JsonSchema"]

let schema_class : js_function =
  [%mel.raw
    {|
class Schema {
  constructor(fields) {
    if (fields && typeof fields === "object") Object.assign(this, fields);
  }

  toJSON() {
    return Schema.toJSON(this);
  }

  getParametersSchema() {
    return this.toJSON();
  }

  stringify() {
    return JSON.stringify(this.toJSON());
  }

  validate(data) {
    return Schema.validate(this, data);
  }

  parse(data) {
    return Schema.parse(this, data);
  }

  static create(schemaLike) {
    if (typeof schemaLike === "function") return new schemaLike();
    if (schemaLike instanceof Schema) return schemaLike;
    return new Schema(schemaLike || {});
  }

  static parse(schemaLike, data, options = {}) {
    const detailed = Schema.validateDetailed(schemaLike, data, options);
    if (!detailed.valid) {
      const first = detailed.errors?.[0];
      throw new SchemaError(first?.message || "JSON value does not match schema", detailed.errors || []);
    }
    if (schemaLike instanceof Schema && data && typeof data === "object" && !Array.isArray(data)) {
      for (const [key, value] of Object.entries(data)) {
        schemaLike[key] = value;
      }
      return schemaLike;
    }
    return data;
  }

  static validate(schemaLike, data, options = {}) {
    return Schema.validateDetailed(schemaLike, data, options).valid;
  }

  static validateDetailed(schemaLike, data, options = {}) {
    return JsonSchema.validate(Schema.toJSON(schemaLike), data, options);
  }

  static stringify(schemaLike) {
    return JSON.stringify(Schema.toJSON(schemaLike));
  }

  static clone(value) {
    return JSON.parse(JSON.stringify(value));
  }

  static toObject(value) {
    if (value instanceof Schema) {
      const out = {};
      for (const [key, field] of Object.entries(value)) {
        if (typeof field !== "function" && !Schema._isField(field)) out[key] = field;
      }
      return out;
    }
    return JSON.parse(JSON.stringify(value));
  }

  static toJSON(schemaLike) {
    if (schemaLike instanceof JsonSchema) return schemaLike.toJSON();
    if (typeof schemaLike === "function") return Schema.toJSON(new schemaLike());
    if (schemaLike instanceof Schema) return Schema._schemaFromInstance(schemaLike);
    if (Schema._isField(schemaLike)) return Schema._fieldSchema(schemaLike);
    if (schemaLike && typeof schemaLike.toJSON === "function") return schemaLike.toJSON();
    if (schemaLike && typeof schemaLike === "object") {
      if (Object.keys(schemaLike).length === 0) return {};
      if (Schema._looksLikeJsonSchema(schemaLike)) return schemaLike;
      return Schema._schemaFromShape(schemaLike);
    }
    if (schemaLike === true || schemaLike === false) return schemaLike;
    return {};
  }

  static _schemaFromInstance(instance) {
    const fields = {};
    for (const [key, value] of Object.entries(instance)) {
      if (!key.startsWith("_") && typeof value !== "function") fields[key] = value;
    }
    return Schema._schemaFromShape(fields);
  }

  static _schemaFromShape(shape) {
    const properties = {};
    const required = [];
    for (const [key, value] of Object.entries(shape || {})) {
      const isField = Schema._isField(value);
      // `optional: true` on a plain shorthand property is chatoyant's marker,
      // not a JSON Schema keyword — it must shape `required`/nullability here
      // and never reach the wire.
      const inlineOptional =
        !isField && Boolean(value) && typeof value === "object" &&
        !Array.isArray(value) && value.optional === true;
      if (inlineOptional) {
        const { optional: _optional, ...rest } = value;
        properties[key] = { anyOf: [Schema.toJSON(rest), { type: "null" }] };
      } else {
        properties[key] = Schema._fieldSchema(value);
      }
      if (!inlineOptional && (!isField || !value.optional)) required.push(key);
    }
    return { type: "object", properties, required, additionalProperties: false };
  }

  static _looksLikeJsonSchema(value) {
    return Boolean(value && typeof value === "object" && (
      "$ref" in value || "$defs" in value || "$schema" in value || "type" in value ||
      "properties" in value || "items" in value || "prefixItems" in value ||
      "anyOf" in value || "oneOf" in value || "allOf" in value || "enum" in value ||
      "const" in value || "not" in value || "if" in value || "then" in value ||
      "else" in value || "required" in value || "additionalProperties" in value ||
      "unevaluatedProperties" in value || "unevaluatedItems" in value ||
      "patternProperties" in value || "propertyNames" in value ||
      "dependentRequired" in value || "dependentSchemas" in value ||
      "contains" in value || "minContains" in value || "maxContains" in value ||
      "minItems" in value || "maxItems" in value || "uniqueItems" in value ||
      "minLength" in value || "maxLength" in value || "pattern" in value ||
      "format" in value || "minimum" in value || "maximum" in value ||
      "exclusiveMinimum" in value || "exclusiveMaximum" in value ||
      "multipleOf" in value || value === true || value === false
    ));
  }

  static _isField(value) {
    return Boolean(value && typeof value === "object" && value.__chatoyantSchemaField === true);
  }

  static _fieldSchema(value) {
    if (Schema._isField(value)) {
      const schema = Schema.clone(value.schema);
      return value.optional ? { anyOf: [schema, { type: "null" }] } : schema;
    }
    return Schema.toJSON(value);
  }

  static _field(schema, options = {}) {
    const out = { ...schema };
    if (options.description !== undefined) out.description = options.description;
    if (options.default !== undefined) out.default = options.default;
    if (options.minLength !== undefined) out.minLength = options.minLength;
    if (options.maxLength !== undefined) out.maxLength = options.maxLength;
    if (options.pattern !== undefined) out.pattern = options.pattern;
    if (options.format !== undefined) out.format = options.format;
    if (options.minimum !== undefined) out.minimum = options.minimum;
    if (options.maximum !== undefined) out.maximum = options.maximum;
    if (options.exclusiveMinimum !== undefined) out.exclusiveMinimum = options.exclusiveMinimum;
    if (options.exclusiveMaximum !== undefined) out.exclusiveMaximum = options.exclusiveMaximum;
    if (options.multipleOf !== undefined) out.multipleOf = options.multipleOf;
    if (options.minItems !== undefined) out.minItems = options.minItems;
    if (options.maxItems !== undefined) out.maxItems = options.maxItems;
    if (options.uniqueItems !== undefined) out.uniqueItems = options.uniqueItems;
    return { __chatoyantSchemaField: true, optional: Boolean(options.optional), schema: out, options };
  }

  static String(options = {}) { return Schema._field({ type: "string" }, options); }
  static Number(options = {}) { return Schema._field({ type: "number" }, options); }
  static Integer(options = {}) { return Schema._field({ type: "integer" }, options); }
  static Boolean(options = {}) { return Schema._field({ type: "boolean" }, options); }
  static Null(options = {}) { return Schema._field({ type: "null" }, options); }
  static Literal(value, options = {}) { return Schema._field({ const: value }, options); }
  static Enum(values, options = {}) { return Schema._field({ enum: Array.from(values || []) }, options); }
  static Array(items, options = {}) {
    return Schema._field({ type: "array", items: Schema._fieldSchema(items) }, options);
  }
  static Object(shape, options = {}) {
    return Schema._field(Schema.toJSON(typeof shape === "function" ? new shape() : shape), options);
  }
}
|}]
[@@mel.as "Schema"]

let tool : js_function =
  [%mel.raw
    {|
class Tool {
  constructor(definition) {
    if (!definition || typeof definition !== "object") {
      throw new TypeError("Tool definition is required");
    }
    if (!definition.name || typeof definition.name !== "string") {
      throw new TypeError("Tool name is required and must be a string");
    }
    if (!definition.description || typeof definition.description !== "string") {
      throw new TypeError("Tool description is required and must be a string");
    }
    if (!definition.parameters) {
      throw new TypeError("Tool parameters schema is required");
    }
    if (typeof definition.execute !== "function") {
      throw new TypeError("Tool execute function is required");
    }
    this.name = definition.name;
    this.description = definition.description;
    this.parameters = definition.parameters;
    this.resultSchema = definition.resultSchema;
    this.timeout = definition.timeout ?? DEFAULT_TOOL_TIMEOUT;
    this._execute = definition.execute;
  }

  getParametersSchema() {
    if (this.parameters !== undefined) return Schema.toJSON(this.parameters);
    if (this.parameters && typeof this.parameters.toJSON === "function") return this.parameters.toJSON();
    if (this.parameters && typeof this.parameters.getParametersSchema === "function") return this.parameters.getParametersSchema();
    if (this.parameters && typeof this.parameters === "object") return this.parameters;
    return { type: "object", additionalProperties: true };
  }

  validateArgs(args) { return JsonSchema.validate(this.getParametersSchema(), args).valid; }
  parseArgs(args) {
    const detailed = JsonSchema.validate(this.getParametersSchema(), args);
    if (!detailed.valid) {
      const first = detailed.errors?.[0];
      throw new TypeError(first?.message || `Invalid arguments for tool ${this.name}`);
    }
    return args;
  }
  validateResult(result) {
    if (!this.resultSchema) return true;
    return JsonSchema.validate(Schema.toJSON(this.resultSchema), result).valid;
  }

  async execute(input) {
    return this._execute(input);
  }

  async executeWithTimeout(input, timeoutOverride) {
    const timeout = timeoutOverride ?? this.timeout;
    let timer;
    try {
      return await Promise.race([
        this._execute(input),
        new Promise((_, reject) => {
          timer = setTimeout(() => reject(new Error(`Tool ${this.name} timed out after ${timeout}ms`)), timeout);
        }),
      ]);
    } finally {
      if (timer) clearTimeout(timer);
    }
  }

  async executeCall(call, ctx, timeoutOverride) {
    try {
      const args = this.parseArgs(call.args);
      const result = await this.executeWithTimeout({ args, ctx }, timeoutOverride);
      if (!this.validateResult(result)) {
        return { id: call.id, result: null, success: false, error: `Invalid result for tool ${this.name}` };
      }
      return { id: call.id, result, success: true };
    } catch (error) {
      return { id: call.id, result: null, success: false, error: error?.message || String(error) };
    }
  }
}
|}]
[@@mel.as "Tool"]

let create_tool : js_function =
  [%mel.raw
    {| function createTool(definition) { return new Tool(definition); } |}]
[@@mel.as "createTool"]

let merge_options : js_function =
  [%mel.raw
    {| function mergeOptions(defaults = {}, overrides = {}) { return { ...(defaults || {}), ...(overrides || {}) }; } |}]
[@@mel.as "mergeOptions"]

let provider_error : js_function =
  [%mel.raw
    {|
class ProviderError extends Error {
  constructor(message, providerId, envKey) {
    super(message);
    this.name = "ProviderError";
    this.providerId = providerId;
    this.envKey = envKey;
  }

  static missingApiKey(providerId) {
    if (providerId === "local") {
      return new ProviderError("Local provider is not active (missing LOCAL_BASE_URL environment variable)", "local", "LOCAL_BASE_URL");
    }
    const meta = PROVIDERS[providerId];
    const envInfo = meta?.envKeyLegacy ? `${meta.envKey} (or legacy ${meta.envKeyLegacy})` : meta?.envKey;
    return new ProviderError(`${meta?.name || providerId} is not active (missing ${envInfo} environment variable)`, providerId, meta?.envKey);
  }

  static unknownProvider(model) {
    const signatures = Object.values(PROVIDERS).flatMap((meta) => meta.signatures).join(", ");
    return new ProviderError(`Could not detect provider for model "${model}". Known signatures: ${signatures}`);
  }

  // Normalized HTTP failure: keeps the legacy message text and adds the
  // status plus the provider error envelope's type/code/param fields.
  static fromHttp(providerId, status, bodyOrJson) {
    let json;
    let text;
    if (typeof bodyOrJson === "string") {
      text = bodyOrJson;
      try { json = JSON.parse(bodyOrJson); } catch (_) { json = undefined; }
    } else {
      json = bodyOrJson;
    }
    const envelope = json?.error && typeof json.error === "object" ? json.error : undefined;
    const message =
      envelope?.message || json?.message || (typeof envelope === "string" ? envelope : undefined) ||
      text || (json !== undefined && json !== null && Object.keys(json).length ? JSON.stringify(json) : `HTTP ${status}`);
    const error = new ProviderError(message, providerId);
    error.status = status;
    if (envelope?.type !== undefined) error.errorType = envelope.type;
    if (envelope?.code !== undefined) error.errorCode = envelope.code;
    if (envelope?.param !== undefined) error.errorParam = envelope.param;
    if (json !== undefined) error.raw = json;
    return error;
  }
}
|}]
[@@mel.as "ProviderError"]

module Lifecycle = Chatoyant_tokens.Lifecycle

let model_lifecycle model =
  Option.map
    (fun (info : Lifecycle.info) ->
      let status =
        match info.status with
        | Active -> "active"
        | Deprecated -> "deprecated"
        | Retired -> "retired"
      in
      [%mel.obj
        {
          status;
          deprecatedOn = info.deprecated_on;
          retiresOn = info.retires_on;
          replacement = info.replacement;
          note = info.note;
        }])
    (Lifecycle.lifecycle model)

let lifecycle_warning_sink : string -> unit =
  [%mel.raw
    {|message => {
      if (globalThis.process?.env?.CHATOYANT_SILENCE_MODEL_WARNINGS !== "1") {
        console.warn(message);
      }
    }|}]

let () = Lifecycle.set_warning_handler lifecycle_warning_sink

let make_model_request_encoder : (string -> unit) -> js_function =
  [%mel.raw
    {|warn => body => {
      const isForm = typeof FormData !== "undefined" && body instanceof FormData;
      const encoded = isForm || typeof body === "string" ? body : JSON.stringify(body);
      try {
        // Inspect ordinary model fields without reading request getters twice.
        let model;
        if (isForm) model = body.get("model");
        else if (typeof body === "string") model = JSON.parse(body)?.model;
        else if (body) {
          const field = Object.getOwnPropertyDescriptor(body, "model");
          if (field) model = "value" in field ? field.value : JSON.parse(encoded)?.model;
        }
        if (typeof model === "string") warn(model);
      } catch (_) {
        // Raw bodies can contain arbitrary text.
      }
      return encoded;
    }|}]

let encode_model_request = make_model_request_encoder Lifecycle.warn_once
[@@mel.as "encode_model_request"]

let compatibility_surface : js_value =
  [%mel.raw
    {|
(() => {
const PROVIDERS = Object.freeze({
  openai: {
    name: "OpenAI",
    signatures: ["gpt", "o1", "o3", "o4", "chatgpt", "chat-latest"],
    envKey: "OPENAI_API_KEY",
    envKeyLegacy: "API_KEY_OPENAI",
    baseUrl: "https://api.openai.com/v1",
  },
  anthropic: {
    name: "Anthropic",
    signatures: ["claude"],
    envKey: "ANTHROPIC_API_KEY",
    envKeyLegacy: "API_KEY_ANTHROPIC",
    baseUrl: "https://api.anthropic.com/v1",
  },
  xai: {
    name: "xAI",
    signatures: ["grok"],
    envKey: "XAI_API_KEY",
    envKeyLegacy: "API_KEY_XAI",
    baseUrl: "https://api.x.ai/v1",
  },
  meta: {
    name: "Meta",
    signatures: ["muse"],
    envKey: "META_API_KEY",
    // Meta's own docs and Muse Code export MODEL_API_KEY.
    envKeyLegacy: "MODEL_API_KEY",
    baseUrl: "https://api.meta.ai/v1",
  },
  local: {
    name: "Local",
    signatures: [],
    envKey: "LOCAL_API_KEY",
    baseUrl: "",
  },
  openrouter: {
    name: "OpenRouter",
    signatures: [],
    envKey: "OPENROUTER_API_KEY",
    envKeyLegacy: "API_KEY_OPENROUTER",
    baseUrl: "https://openrouter.ai/api/v1",
  },
});
const PROVIDER_IDS = Object.freeze(Object.keys(PROVIDERS));

const OPENAI_MODELS = Object.freeze([
  "gpt-6.2-cyber", "gpt-6-cyber",
  "gpt-6.3-astra", "gpt-6.3-astra-healthcare", "gpt-6.3-astra-law",
  "gpt-6.2-astra", "gpt-6.2-sol", "gpt-6.2-astra-law",
  "gpt-6.2-astra-healthcare", "gpt-6.2-sol-healthcare", "gpt-6-astra-healthcare", "gpt-6.1-sol-healthcare",
  "gpt-6-astra", "gpt-6-astra-law", "gpt-6-rosalind", "gpt-6.1-sol", "gpt-6.1-terra", "gpt-6-sol", "gpt-6-luna", "gpt-5.6-cyber", "gpt-5.5-cyber", "gpt-5.5-cyber-preview", "gpt-5.3-codex", "chat-latest", "gpt-5-search-api",
  "gpt-5.6-sol", "gpt-5.6-terra", "gpt-5.6-luna",
  "gpt-5.5", "gpt-5.5-pro",
  "gpt-5.4", "gpt-5.4-mini", "gpt-5.4-nano", "gpt-5.4-pro",
  "gpt-5.2", "gpt-5.2-pro", "gpt-5.2-codex",
  "gpt-5.1", "gpt-5.1-codex", "gpt-5.1-codex-max", "gpt-5.1-codex-mini",
  "gpt-5", "gpt-5-pro", "gpt-5-mini", "gpt-5-nano", "gpt-5-codex",
  "gpt-4.1", "gpt-4.1-mini", "gpt-4.1-nano",
  "gpt-4o", "gpt-4o-mini", "gpt-4o-mini-tts", "gpt-4o-transcribe", "gpt-4o-mini-transcribe",
  "gpt-4-turbo", "gpt-4-turbo-preview", "gpt-4", "gpt-4-32k",
  "gpt-3.5-turbo", "gpt-3.5-turbo-16k",
  "o1", "o1-preview", "o1-mini", "o1-pro",
  "o3", "o3-mini", "o3-pro", "o3-deep-research",
  "o4-mini", "o4-mini-deep-research",
  "gpt-oss-120b", "gpt-oss-20b", "gpt-image-1", "gpt-image-1-mini", "chatgpt-4o-latest",
]);
const ANTHROPIC_MODELS = Object.freeze([
  "claude-fable-5-2", "claude-mythos-5-2", "claude-opus-5-6", "claude-sonnet-5-6",
  "claude-fable-5-1", "claude-mythos-5-1", "claude-opus-5-5", "claude-opus-5", "claude-sonnet-5-5", "claude-haiku-5-5",
  "claude-fable-5", "claude-mythos-5",
  "claude-opus-4-8", "claude-opus-4-7", "claude-sonnet-5",
  "claude-opus-4-6", "claude-sonnet-4-6",
  "claude-opus-4-5-20251101", "claude-opus-4-5",
  "claude-sonnet-4-5-20250929", "claude-sonnet-4-5",
  "claude-haiku-4-5-20251001", "claude-haiku-4-5",
  // retired on the provider's first-party API as of 2026-10; kept so existing ids still resolve
  "claude-opus-4-1-20250805", "claude-opus-4-1",
  "claude-sonnet-4-20250514", "claude-sonnet-4-0",
  "claude-opus-4-20250514", "claude-opus-4-0",
  "claude-3-5-sonnet-20241022", "claude-3-5-sonnet-20240620", "claude-3-5-haiku-20241022",
  "claude-3-opus-20240229", "claude-3-haiku-20240307",
]);
const XAI_MODELS = Object.freeze([
  "grok-5-beta", "grok-4.7", "grok-4.6", "grok-build-0.1", "grok-imagine-image-2.0", "grok-imagine-image-quality", "grok-imagine-video-1.5", "grok-imagine-video-1.5-lite",
  "grok-4.5", "grok-4.3",
  "grok-4.20-0309-reasoning", "grok-4.20-0309-non-reasoning", "grok-4.20-multi-agent-0309",
  // retired on the provider's first-party API as of 2026-10; kept so existing ids still resolve
  "grok-4-1-fast-reasoning", "grok-4-1-fast-non-reasoning",
  "grok-4-fast-reasoning", "grok-4-fast-non-reasoning", "grok-4-0709", "grok-4",
  "grok-3", "grok-3-mini", "grok-2-vision-1212", "grok-2-image-1212",
  "grok-code-fast-1", "grok-imagine-image", "grok-imagine-image-pro", "grok-imagine-video",
]);
const META_MODELS = Object.freeze([
  "muse-spark-1.3", "muse-spark-1.3-contributor", "muse-wonder-1.0", "muse-ember-1.1", "muse-ember-1.0",
  "muse-spark-1.2", "muse-spark-1.1", "muse-spark-1.2-contributor",
  "muse-video-2.0", "muse-realtime-voice-1.0",
]);
const MODELS_BY_PROVIDER = Object.freeze({
  openai: OPENAI_MODELS,
  anthropic: ANTHROPIC_MODELS,
  xai: XAI_MODELS,
  meta: META_MODELS,
  local: Object.freeze([]),
  openrouter: Object.freeze([]),
});

const PRICING = Object.freeze({
  "gpt-6.2-cyber": { input: 40, output: 200, cached: 2 },
  "gpt-6-cyber": { input: 20, output: 100, cached: 2 },
  "claude-fable-5-2": { input: 8, output: 40, cached: 0.2, cacheWrite5m: 10, cacheWrite1h: 16 },
  "claude-mythos-5-2": { input: 8, output: 40, cached: 0.2, cacheWrite5m: 10, cacheWrite1h: 16 },
  "muse-ember-1.1": { input: 0.07, output: 0.35, cached: 0.002 },
  // >200K input (including cached tokens) bills 0.30/1.50/0.012, not modelled.
  "muse-ember-1.0": { input: 0.1, output: 0.5, cached: 0.004 },
  // OpenAI bills >272K input at a higher long-context tier not modelled here.
  "gpt-6.3-astra": { input: 8, output: 40, cached: 0.4 },
  "gpt-6.3-astra-law": { input: 8, output: 40, cached: 0.4 },
  "gpt-6.3-astra-healthcare": { input: 8, output: 40, cached: 0.4 },
  "gpt-6.2-astra": { input: 8, output: 40, cached: 0.4 },
  "gpt-6.2-astra-healthcare": { input: 8, output: 40, cached: 0.4 },
  "gpt-6.2-sol": { input: 2, output: 10, cached: 0.1 },
  "gpt-6.2-sol-healthcare": { input: 2, output: 10, cached: 0.1 },
  "gpt-6.2-astra-law": { input: 8, output: 40, cached: 0.4 },
  "gpt-6-astra": { input: 10, output: 50, cached: 1 },
  "gpt-6-astra-healthcare": { input: 10, output: 50, cached: 1 },
  "gpt-6-astra-law": { input: 10, output: 50, cached: 1 },
  "gpt-6-rosalind": { input: 15, output: 75, cached: 1.5 },
  "gpt-rosalind-research": { input: 5, output: 25, cached: 0.5 },
  "gpt-rosalind-discovery": { input: 5, output: 25, cached: 0.5 },
  "gpt-6.1-terra": { input: 1, output: 5, cached: 0.05 },
  "gpt-6.1-sol": { input: 2, output: 10, cached: 0.1 },
  "gpt-6.1-sol-healthcare": { input: 2, output: 10, cached: 0.1 },
  "gpt-6-sol": { input: 2, output: 10, cached: 0.2 },
  "gpt-6-luna": { input: 0.1, output: 0.5, cached: 0.01 },
  "gpt-5.6-cyber": { input: 12.5, output: 75, cached: 1.25 },
  "gpt-5.5-cyber": { input: 12.5, output: 75, cached: 1.25 },
  "gpt-5.5-cyber-preview": { input: 12.5, output: 75, cached: 1.25 },
  "gpt-5.3-codex": { input: 1.75, output: 14, cached: 0.175 },
  "chat-latest": { input: 5, output: 30, cached: 0.5 },
  "gpt-5-search-api": { input: 1.25, output: 10, cached: 0.125 },
  "claude-fable-5-1": { input: 10, output: 50, cached: 0.25, cacheWrite5m: 12.5, cacheWrite1h: 20 },
  "claude-mythos-5-1": { input: 10, output: 50, cached: 0.25, cacheWrite5m: 12.5, cacheWrite1h: 20 },
  "claude-opus-5-6": { input: 4, output: 20, cached: 0.2, cacheWrite5m: 5, cacheWrite1h: 8 },
  "claude-opus-5-5": { input: 4, output: 20, cached: 0.2, cacheWrite5m: 5, cacheWrite1h: 8 },
  "claude-opus-5": { input: 5, output: 25, cached: 0.5, cacheWrite5m: 6.25, cacheWrite1h: 10 },
  "claude-sonnet-5-6": { input: 2, output: 10, cached: 0.1, cacheWrite5m: 2.5, cacheWrite1h: 4 },
  "claude-sonnet-5-5": { input: 2, output: 10, cached: 0.1, cacheWrite5m: 2.5, cacheWrite1h: 4 },
  // Prompts >100K tokens bill 0.50/2.50/0.05/0.625/1, not modelled.
  "claude-haiku-5-5": { input: 0.1, output: 0.5, cached: 0.01, cacheWrite5m: 0.125, cacheWrite1h: 0.2 },
  "grok-5-beta": { input: 1, output: 3, cached: 0.1 },
  "grok-4.7": { input: 2, output: 6, cached: 0.5 },
  "grok-4.6": { input: 2, output: 6, cached: 0.5 },
  // >=200K prompt tokens bill 2x, not modelled.
  "grok-build-0.1": { input: 1, output: 2, cached: 0.2 },
  "muse-spark-1.3": { input: 1.25, output: 4.25, cached: 0.15 },
  "muse-spark-1.3-contributor": { input: 0.1, output: 0.2, cached: 0.002 },
  "muse-wonder-1.0": { input: 4, output: 20, cached: 0.2 },
  // https://dev.meta.ai/docs/pricing-rate-limits (2026-12-31)
  // Video input and output share a rate. Voice is $0.02 / 60 seconds.
  "muse-video-2.0": { input: 0, output: 0, perSecond: 0.08 },
  "muse-realtime-voice-1.0": { input: 0, output: 0, perSecond: 0.0003333333333333333 },
  "grok-imagine-image-2.0": { input: 0, output: 0, perImage: 0.04 },
  "grok-imagine-image-quality": { input: 0, output: 0, perImage: 0.04 },
  "grok-imagine-video-1.5": { input: 0, output: 0, perSecond: 0.08 },
  "grok-imagine-video-1.5-lite": { input: 0, output: 0, perSecond: 0.02 },
  "gpt-5.6-sol": { input: 5, output: 30, cached: 0.5 },
  "gpt-5.6-terra": { input: 2, output: 12, cached: 0.2 },
  "gpt-5.6-luna": { input: 0.2, output: 1.2, cached: 0.02 },
  "gpt-5.5": { input: 5, output: 30, cached: 0.5 },
  "gpt-5.5-pro": { input: 30, output: 180 },
  "gpt-5.4": { input: 2.5, output: 15, cached: 0.25 },
  "gpt-5.4-mini": { input: 0.75, output: 4.5, cached: 0.075 },
  "gpt-5.4-nano": { input: 0.2, output: 1.25, cached: 0.02 },
  "gpt-5.4-pro": { input: 30, output: 180 },
  "gpt-5.2": { input: 1.75, output: 14, cached: 0.175 },
  "gpt-5.2-pro": { input: 21, output: 168 },
  "gpt-5.2-codex": { input: 1.75, output: 14, cached: 0.175 },
  "gpt-5.1": { input: 1.25, output: 10, cached: 0.125 },
  "gpt-5.1-codex": { input: 1.25, output: 10, cached: 0.125 },
  "gpt-5.1-codex-max": { input: 1.25, output: 10, cached: 0.125 },
  "gpt-5.1-codex-mini": { input: 0.25, output: 2, cached: 0.025 },
  "gpt-5": { input: 1.25, output: 10, cached: 0.125 },
  "gpt-5-pro": { input: 15, output: 120 },
  "gpt-5-mini": { input: 0.25, output: 2, cached: 0.025 },
  "gpt-5-nano": { input: 0.05, output: 0.4, cached: 0.005 },
  "gpt-5-codex": { input: 1.25, output: 10, cached: 0.125 },
  "gpt-5-image": { input: 10, output: 10, cached: 1.25 },
  "gpt-5-image-mini": { input: 2.5, output: 2, cached: 0.25 },
  "gpt-4o": { input: 2.5, output: 10, cached: 1.25 },
  "gpt-4o-2024-11-20": { input: 2.5, output: 10, cached: 1.25 },
  "gpt-4o-2024-08-06": { input: 2.5, output: 10, cached: 1.25 },
  "gpt-4o-2024-05-13": { input: 5, output: 15 },
  "gpt-4o-mini": { input: 0.15, output: 0.6, cached: 0.075 },
  "gpt-4o-mini-2024-07-18": { input: 0.15, output: 0.6, cached: 0.075 },
  "gpt-4.1": { input: 2, output: 8, cached: 0.5 },
  "gpt-4.1-mini": { input: 0.4, output: 1.6, cached: 0.1 },
  "gpt-4.1-nano": { input: 0.1, output: 0.4, cached: 0.025 },
  "gpt-4-turbo": { input: 10, output: 30 },
  "gpt-4-turbo-2024-04-09": { input: 10, output: 30 },
  "gpt-4-turbo-preview": { input: 5, output: 15 },
  "gpt-4": { input: 30, output: 60 },
  "gpt-4-0613": { input: 30, output: 60 },
  "gpt-4-32k": { input: 60, output: 120 },
  "gpt-3.5-turbo": { input: 0.5, output: 1.5 },
  "gpt-3.5-turbo-0125": { input: 0.5, output: 1.5 },
  "gpt-3.5-turbo-16k": { input: 3, output: 4 },
  "o1": { input: 15, output: 60, cached: 7.5 },
  "o1-2024-12-17": { input: 15, output: 60, cached: 7.5 },
  "o1-preview": { input: 15, output: 60 },
  "o1-mini": { input: 3, output: 12 },
  "o1-pro": { input: 150, output: 600 },
  "o3": { input: 2, output: 8, cached: 0.5 },
  "o3-2025-04-16": { input: 2, output: 8, cached: 0.5 },
  "o3-mini": { input: 1.1, output: 4.4, cached: 0.55 },
  "o3-mini-2025-01-31": { input: 1.1, output: 4.4, cached: 0.55 },
  "o3-pro": { input: 20, output: 80 },
  "o3-deep-research": { input: 10, output: 40, cached: 2.5 },
  "o4-mini": { input: 1.1, output: 4.4, cached: 0.275 },
  "o4-mini-deep-research": { input: 2, output: 8 },
  "gpt-oss-120b": { input: 0.039, output: 0.19 },
  "gpt-oss-20b": { input: 0.03, output: 0.14 },
  "text-embedding-3-small": { input: 0.02, output: 0 },
  "text-embedding-3-large": { input: 0.13, output: 0 },
  "text-embedding-ada-002": { input: 0.1, output: 0 },
  "claude-fable-5": { input: 10, output: 50, cached: 1, cacheWrite5m: 12.5, cacheWrite1h: 20 },
  "claude-mythos-5": { input: 10, output: 50, cached: 1, cacheWrite5m: 12.5, cacheWrite1h: 20 },
  "claude-opus-4-8": { input: 5, output: 25, cached: 0.5, cacheWrite5m: 6.25, cacheWrite1h: 10 },
  "claude-opus-4-7": { input: 5, output: 25, cached: 0.5, cacheWrite5m: 6.25, cacheWrite1h: 10 },
  // Standard price, including the former introductory discount.
  "claude-sonnet-5": { input: 2, output: 10, cached: 0.2, cacheWrite5m: 2.5, cacheWrite1h: 4 },
  "claude-opus-4-6": { input: 5, output: 25, cached: 0.5, cacheWrite5m: 6.25, cacheWrite1h: 10 },
  "claude-sonnet-4-6": { input: 3, output: 15, cached: 0.3, cacheWrite5m: 3.75, cacheWrite1h: 6 },
  "claude-opus-4-5-20251101": { input: 5, output: 25, cached: 0.5, cacheWrite5m: 6.25, cacheWrite1h: 10 },
  "claude-opus-4-5": { input: 5, output: 25, cached: 0.5, cacheWrite5m: 6.25, cacheWrite1h: 10 },
  "claude-sonnet-4-5-20250929": { input: 3, output: 15, cached: 0.3, cacheWrite5m: 3.75, cacheWrite1h: 6 },
  "claude-sonnet-4-5": { input: 3, output: 15, cached: 0.3, cacheWrite5m: 3.75, cacheWrite1h: 6 },
  "claude-haiku-4-5-20251001": { input: 1, output: 5, cached: 0.1, cacheWrite5m: 1.25, cacheWrite1h: 2 },
  "claude-haiku-4-5": { input: 1, output: 5, cached: 0.1, cacheWrite5m: 1.25, cacheWrite1h: 2 },
  // retired on the provider's first-party API as of 2026-10; kept so existing ids still resolve
  "claude-opus-4-1-20250805": { input: 15, output: 75, cached: 1.5, cacheWrite5m: 18.75, cacheWrite1h: 30 },
  "claude-opus-4-1": { input: 15, output: 75, cached: 1.5, cacheWrite5m: 18.75, cacheWrite1h: 30 },
  "claude-sonnet-4-20250514": { input: 3, output: 15, cached: 0.3, cacheWrite5m: 3.75, cacheWrite1h: 6 },
  "claude-sonnet-4-0": { input: 3, output: 15, cached: 0.3, cacheWrite5m: 3.75, cacheWrite1h: 6 },
  "claude-opus-4-20250514": { input: 15, output: 75, cached: 1.5, cacheWrite5m: 18.75, cacheWrite1h: 30 },
  "claude-opus-4-0": { input: 15, output: 75, cached: 1.5, cacheWrite5m: 18.75, cacheWrite1h: 30 },
  "claude-3-5-sonnet-20241022": { input: 3, output: 15, cached: 0.3, cacheWrite5m: 3.75, cacheWrite1h: 6 },
  "claude-3-5-sonnet-20240620": { input: 3, output: 15, cached: 0.3, cacheWrite5m: 3.75, cacheWrite1h: 6 },
  "claude-3-5-haiku-20241022": { input: 0.8, output: 4, cached: 0.08, cacheWrite5m: 1, cacheWrite1h: 1.6 },
  "claude-3-opus-20240229": { input: 15, output: 75, cached: 1.5, cacheWrite5m: 18.75, cacheWrite1h: 30 },
  "claude-3-haiku-20240307": { input: 0.25, output: 1.25, cached: 0.03, cacheWrite5m: 0.3, cacheWrite1h: 0.5 },
  "muse-spark-1.2": { input: 1.25, output: 4.25, cached: 0.15 },
  "muse-spark-1.1": { input: 1.25, output: 4.25, cached: 0.15 },
  // Discounted tier that permits Meta to train on request data.
  "muse-spark-1.2-contributor": { input: 0.1, output: 0.2, cached: 0.002 },
  "grok-4.5": { input: 2, output: 6, cached: 0.3 },
  "grok-4.3": { input: 1.25, output: 2.5, cached: 0.2 },
  "grok-4.20-0309-reasoning": { input: 1.25, output: 2.5, cached: 0.2 },
  "grok-4.20-0309-non-reasoning": { input: 1.25, output: 2.5, cached: 0.2 },
  "grok-4.20-multi-agent-0309": { input: 1.25, output: 2.5, cached: 0.2 },
  // retired on the provider's first-party API as of 2026-10; kept so existing ids still resolve
  "grok-4-1-fast-reasoning": { input: 0.2, output: 0.5, cached: 0.05 },
  "grok-4-1-fast-non-reasoning": { input: 0.2, output: 0.5, cached: 0.05 },
  "grok-4-fast-reasoning": { input: 0.2, output: 0.5, cached: 0.05 },
  "grok-4-fast-non-reasoning": { input: 0.2, output: 0.5, cached: 0.05 },
  // retired on the provider's first-party API as of 2026-10; kept so existing ids still resolve
  "grok-4-0709": { input: 3, output: 15, cached: 0.75 },
  "grok-4": { input: 3, output: 15, cached: 0.75 },
  // retired on the provider's first-party API as of 2026-10; kept so existing ids still resolve
  "grok-code-fast-1": { input: 0.2, output: 1.5, cached: 0.02 },
  "grok-3": { input: 3, output: 15, cached: 0.75 },
  "grok-3-mini": { input: 0.3, output: 0.5, cached: 0.07 },
  "grok-2-vision-1212": { input: 2, output: 10 },
  "grok-imagine-image": { input: 0, output: 0, perImage: 0.02 },
  "grok-imagine-image-pro": { input: 0, output: 0, perImage: 0.04 },
  "grok-imagine-video": { input: 0, output: 0, perSecond: 0.05 },
  "grok-embedding-1": { input: 0, output: 0 },
});

const CONTEXT_WINDOWS = Object.freeze({
  // https://developers.openai.com/api/docs/models/gpt-6.2-cyber (2026-12-23)
  "gpt-6.2-cyber": 1050000,
  // https://developers.openai.com/api/docs/models/gpt-6-cyber (2026-11-09)
  "gpt-6-cyber": 1050000,
  "claude-fable-5-2": 1000000,
  "claude-mythos-5-2": 1000000,
  "gpt-6.3-astra": 1050000,
  "gpt-6.3-astra-law": 1050000,
  "gpt-6.3-astra-healthcare": 1050000,
  "gpt-6.2-astra": 1050000,
  "gpt-6.2-astra-healthcare": 1050000,
  "gpt-6.2-sol": 1050000,
  "gpt-6.2-sol-healthcare": 1050000,
  "gpt-6-astra": 1050000,
  "gpt-6-astra-healthcare": 1050000,
  "gpt-6.1-sol": 1050000,
  "gpt-6.1-sol-healthcare": 1050000,
  "gpt-6.1-terra": 1050000,
  "gpt-6-sol": 1050000,
  "gpt-6-luna": 1050000,
  "claude-fable-5-1": 1000000,
  "claude-mythos-5-1": 1000000,
  "claude-opus-5-6": 1000000,
  "claude-opus-5-5": 1000000,
  "claude-opus-5": 1000000,
  "claude-sonnet-5-6": 1000000,
  "claude-sonnet-5-5": 1000000,
  "claude-haiku-5-5": 1000000,
  "muse-spark-1.3": 1048576,
  "muse-spark-1.3-contributor": 1048576,
  "muse-wonder-1.0": 1048576,
  // https://dev.meta.ai/docs/muse-ember (2026-11-09)
  "muse-ember-1.1": 1048576,
  "muse-ember-1.0": 1048576,
  "gpt-5.6-cyber": 400000,
  "gpt-5.3-codex": 400000,
  "chat-latest": 400000,
  "grok-5-beta": 576000,
  "grok-4.7": 500000,
  "grok-4.6": 500000,
  "grok-build-0.1": 256000,
  "gpt-5.6-sol": 1050000,
  "gpt-5.6-terra": 1050000,
  "gpt-5.6-luna": 1050000,
  "gpt-5.5": 1050000,
  "gpt-5.4": 1050000,
  "gpt-5.4-mini": 400000,
  "gpt-5.4-nano": 400000,
  "gpt-5.4-pro": 1050000,
  "gpt-5.2": 400000,
  "gpt-5.2-pro": 400000,
  "gpt-5.2-codex": 400000,
  "gpt-5.1": 400000,
  "gpt-5.1-codex": 400000,
  "gpt-5.1-codex-max": 400000,
  "gpt-5.1-codex-mini": 400000,
  "gpt-5": 400000,
  "gpt-5-pro": 400000,
  "gpt-5-mini": 400000,
  "gpt-5-nano": 400000,
  "gpt-5-codex": 400000,
  "gpt-5-image": 400000,
  "gpt-5-image-mini": 400000,
  "gpt-4o": 128000,
  "gpt-4o-2024-11-20": 128000,
  "gpt-4o-2024-08-06": 128000,
  "gpt-4o-2024-05-13": 128000,
  "gpt-4o-mini": 128000,
  "gpt-4o-mini-2024-07-18": 128000,
  "gpt-4.1": 1047576,
  "gpt-4.1-mini": 1047576,
  "gpt-4.1-nano": 1047576,
  "gpt-4-turbo": 128000,
  "gpt-4-turbo-2024-04-09": 128000,
  "gpt-4-turbo-preview": 128000,
  "gpt-4": 8192,
  "gpt-4-0613": 8192,
  "gpt-4-32k": 32768,
  "gpt-3.5-turbo": 16385,
  "gpt-3.5-turbo-0125": 16385,
  "gpt-3.5-turbo-16k": 16385,
  "o1": 200000,
  "o1-2024-12-17": 200000,
  "o1-preview": 128000,
  "o1-mini": 128000,
  "o1-pro": 200000,
  "o3": 200000,
  "o3-2025-04-16": 200000,
  "o3-mini": 200000,
  "o3-mini-2025-01-31": 200000,
  "o3-pro": 200000,
  "o3-deep-research": 200000,
  "o4-mini": 200000,
  "o4-mini-deep-research": 200000,
  "gpt-oss-120b": 131072,
  "gpt-oss-20b": 131072,
  "claude-fable-5": 1000000,
  "claude-mythos-5": 1000000,
  "claude-opus-4-8": 1000000,
  "claude-opus-4-7": 1000000,
  "claude-sonnet-5": 1000000,
  "claude-opus-4-6": 1000000,
  "claude-sonnet-4-6": 1000000,
  "claude-opus-4-5-20251101": 200000,
  "claude-opus-4-5": 200000,
  "claude-sonnet-4-5-20250929": 200000,
  "claude-sonnet-4-5": 200000,
  "claude-haiku-4-5-20251001": 200000,
  "claude-haiku-4-5": 200000,
  // retired on the provider's first-party API as of 2026-10; kept so existing ids still resolve
  "claude-opus-4-1-20250805": 200000,
  "claude-opus-4-1": 200000,
  "claude-sonnet-4-20250514": 200000,
  "claude-sonnet-4-0": 200000,
  "claude-opus-4-20250514": 200000,
  "claude-opus-4-0": 200000,
  "claude-3-5-sonnet-20241022": 200000,
  "claude-3-5-sonnet-20240620": 200000,
  "claude-3-5-haiku-20241022": 200000,
  "claude-3-opus-20240229": 200000,
  "claude-3-haiku-20240307": 200000,
  "muse-spark-1.2": 1048576,
  "muse-spark-1.1": 1048576,
  "muse-spark-1.2-contributor": 1048576,
  "grok-4.5": 500000,
  "grok-4.3": 1000000,
  "grok-4.20-0309-reasoning": 1000000,
  "grok-4.20-0309-non-reasoning": 1000000,
  "grok-4.20-multi-agent-0309": 1000000,
  // retired on the provider's first-party API as of 2026-10; kept so existing ids still resolve
  "grok-4-1-fast-reasoning": 2000000,
  "grok-4-1-fast-non-reasoning": 2000000,
  "grok-4-fast-reasoning": 2000000,
  "grok-4-fast-non-reasoning": 2000000,
  // retired on the provider's first-party API as of 2026-10; kept so existing ids still resolve
  "grok-4-0709": 256000,
  "grok-4": 256000,
  // retired on the provider's first-party API as of 2026-10; kept so existing ids still resolve
  "grok-code-fast-1": 256000,
  "grok-3": 131072,
  "grok-3-mini": 131072,
  "grok-2-vision-1212": 32768,
});

const TOKEN_RATIOS = Object.freeze({ english: 4, code: 3.5, cjk: 1.5, mixed: 3.8 });

function envValue(name) {
  return globalThis.process?.env?.[name];
}

function resolveEnvValue(providerId) {
  if (providerId === "local") {
    const baseUrl = envValue("LOCAL_BASE_URL");
    return typeof baseUrl === "string" && baseUrl.length > 0 ? baseUrl : undefined;
  }
  const meta = PROVIDERS[providerId];
  const primary = meta && envValue(meta.envKey);
  if (typeof primary === "string" && primary.length > 0) return primary;
  const legacy = meta?.envKeyLegacy && envValue(meta.envKeyLegacy);
  return typeof legacy === "string" && legacy.length > 0 ? legacy : undefined;
}

function isProviderActive(providerId) {
  return resolveEnvValue(providerId) !== undefined;
}

function activeProviders() {
  return PROVIDER_IDS.filter(isProviderActive);
}

function detectProviderByModel(model) {
  const text = String(model || "");
  if (text.includes("/")) return "openrouter";
  const lower = text.toLowerCase();
  for (const id of PROVIDER_IDS) {
    for (const signature of PROVIDERS[id].signatures) {
      if (lower.includes(signature)) return id;
    }
  }
  return null;
}

function assertProviderActive(providerId) {
  if (!isProviderActive(providerId)) throw ProviderError.missingApiKey(providerId);
}

function getApiKey(providerId) {
  if (providerId === "local") {
    assertProviderActive("local");
    return envValue("LOCAL_API_KEY") || "local";
  }
  assertProviderActive(providerId);
  return resolveEnvValue(providerId);
}

function getBaseUrl(providerId) {
  if (providerId === "local") return envValue("LOCAL_BASE_URL") || "";
  return PROVIDERS[providerId]?.baseUrl || "";
}

function resolveProvider(model) {
  const providerId = detectProviderByModel(model);
  if (providerId) {
    assertProviderActive(providerId);
    return providerId;
  }
  if (isProviderActive("local")) return "local";
  throw ProviderError.unknownProvider(String(model || ""));
}

function getModelsForProvider(providerId) {
  return MODELS_BY_PROVIDER[providerId] || [];
}

function getAllKnownModels() {
  return Object.freeze([...OPENAI_MODELS, ...ANTHROPIC_MODELS, ...XAI_MODELS, ...META_MODELS]);
}

function isKnownModel(model) {
  return getAllKnownModels().includes(model);
}

function estimateTokens(text) {
  const value = String(text || "");
  if (!value) return 0;
  const hasCjk = /[\u3400-\u4dbf\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]/.test(value);
  const looksCode = [/[{}[\]();]/, /^\s*(function|const|let|var|class|import|export|def|fn|pub)\s/m, /[=!<>]{2,}/, /\s{2,}[a-zA-Z_]\w*\s*[=(]/].filter((pattern) => pattern.test(value)).length >= 2;
  const ratio = hasCjk ? TOKEN_RATIOS.cjk : looksCode ? TOKEN_RATIOS.code : TOKEN_RATIOS.english;
  return Math.ceil(value.length / ratio);
}

function estimateTokensWithRatio(text, charsPerToken) {
  if (!text || charsPerToken <= 0) return 0;
  return Math.ceil(String(text).length / charsPerToken);
}

function estimateTokensMany(texts) {
  return (texts || []).reduce((sum, text) => sum + estimateTokens(text), 0);
}

function estimatePromptTokens(prompt, response) {
  const input = estimateTokens(prompt);
  const output = response ? estimateTokens(response) : 0;
  return { input, output, total: input + output };
}

function providerForTokenBudget(provider) {
  return provider === "anthropic" || provider === "xai" ? provider : "openai";
}

function getMessageOverhead(provider = "openai") {
  return providerForTokenBudget(provider) === "anthropic"
    ? { perMessage: 3, conversation: 3 }
    : { perMessage: 4, conversation: 3 };
}

function estimateMessageTokens(message, provider = "openai") {
  const overhead = getMessageOverhead(provider).perMessage;
  return overhead + estimateTokens(message?.content || "") + (message?.name ? estimateTokens(message.name) + 1 : 0);
}

function estimateChatTokens(messages, provider = "openai") {
  if (!messages?.length) return 0;
  return getMessageOverhead(provider).conversation + messages.reduce((sum, message) => sum + estimateMessageTokens(message, provider), 0);
}

function estimateSystemPromptTokens(systemPrompt, provider = "openai") {
  return estimateMessageTokens({ role: "system", content: systemPrompt }, provider);
}

function calculateAvailableTokens(params) {
  return Math.max(0, (params.contextWindow || 0) - (params.systemPromptTokens || 0) - (params.reserveForResponse || 0) - (params.historyTokens || 0));
}

function messagesFitBudget(messages, maxTokens, provider = "openai") {
  return estimateChatTokens(messages, provider) <= maxTokens;
}

function getPricing(model) {
  return PRICING[model];
}

function hasPricing(model) {
  return Boolean(getPricing(model));
}

function getCostPerToken(model) {
  const pricing = getPricing(model);
  if (!pricing) return undefined;
  return {
    input: pricing.input / 1000000,
    output: pricing.output / 1000000,
    cached: (pricing.cached || 0) / 1000000,
    cacheWrite: (pricing.cacheWrite5m || 0) / 1000000,
  };
}

function calculateCostCustom(params) {
  const pricing = params.pricing;
  if (params.actualCostUsd && params.actualCostUsd > 0) {
    return { input: 0, output: 0, cached: 0, cacheWrite: 0, actualUsd: params.actualCostUsd, total: params.actualCostUsd };
  }
  const billableInput = Math.max(0, (params.inputTokens || 0) - (params.cachedTokens || 0) - (params.cacheWriteTokens || 0));
  const input = (billableInput / 1000000) * (pricing.input || 0);
  const output = ((params.outputTokens || 0) / 1000000) * (pricing.output || 0);
  const cached = ((params.cachedTokens || 0) / 1000000) * (pricing.cached || 0);
  const cacheWrite = ((params.cacheWriteTokens || 0) / 1000000) * (pricing.cacheWrite5m || pricing.cacheWrite || 0);
  return { input, output, cached, cacheWrite, actualUsd: 0, total: input + output + cached + cacheWrite };
}

function calculateCost(params) {
  const pricing = getPricing(params.model);
  if (!pricing) return { input: 0, output: 0, cached: 0, cacheWrite: 0, actualUsd: params.actualCostUsd || 0, total: params.actualCostUsd || 0 };
  return calculateCostCustom({ ...params, pricing });
}

function estimateCost(params) {
  const inputTokens = params.inputTokens ?? (params.inputText ? estimateTokens(params.inputText) : 0);
  return calculateCost({ model: params.model, inputTokens, outputTokens: params.expectedOutputTokens || 0 });
}

function calculateBatchCost(requests, model) {
  const total = (requests || []).reduce((acc, item) => ({
    inputTokens: acc.inputTokens + (item.inputTokens || 0),
    outputTokens: acc.outputTokens + (item.outputTokens || 0),
    cachedTokens: acc.cachedTokens + (item.cachedTokens || 0),
    cacheWriteTokens: acc.cacheWriteTokens + (item.cacheWriteTokens || 0),
  }), { inputTokens: 0, outputTokens: 0, cachedTokens: 0, cacheWriteTokens: 0 });
  return calculateCost({ model, ...total });
}

function calculateImageCost(params) {
  return (getPricing(params.model)?.perImage || 0) * (params.count || 0);
}

function calculateVideoCost(params) {
  if (params.model === "muse-realtime-voice-1.0") return 0;
  let seconds = params.durationSeconds || 0;
  if (params.model === "muse-video-2.0") seconds += params.inputDurationSeconds || 0;
  return (getPricing(params.model)?.perSecond || 0) * seconds;
}

function calculateRealtimeVoiceCost({ model, sessionSeconds }) {
  if (model !== "muse-realtime-voice-1.0") return 0;
  return getPricing(model).perSecond * sessionSeconds;
}

function getContextWindow(model) {
  return CONTEXT_WINDOWS[model];
}

function hasContextWindow(model) {
  return Object.hasOwn(CONTEXT_WINDOWS, model);
}

function truncateContent(content, maxTokens, ellipsis = "...") {
  const text = String(content || "");
  const tokens = estimateTokens(text);
  if (tokens <= maxTokens) return text;
  const targetChars = Math.max(0, Math.floor(text.length * (maxTokens / tokens)) - ellipsis.length);
  if (targetChars <= 0) return ellipsis;
  const slice = text.slice(0, targetChars);
  const lastSpace = slice.lastIndexOf(" ");
  return (lastSpace > targetChars * 0.8 ? slice.slice(0, lastSpace) : slice).trim() + ellipsis;
}

function splitText(text, options) {
  const maxTokens = options?.maxTokens || 512;
  const overlap = options?.overlap || 0;
  const value = String(text || "");
  if (!value) return [];
  if (estimateTokens(value) <= maxTokens) return [value];
  const words = value.split(/\s+/).filter(Boolean);
  const chunks = [];
  let chunk = "";
  for (const word of words) {
    const next = chunk ? `${chunk} ${word}` : word;
    if (estimateTokens(next) > maxTokens && chunk) {
      chunks.push(chunk);
      chunk = overlap > 0 ? `${truncateContent(chunk, overlap)} ${word}` : word;
    } else {
      chunk = next;
    }
  }
  if (chunk) chunks.push(chunk);
  return chunks;
}

function fitMessages(messages, options) {
  const provider = options?.provider || "openai";
  const budget = Math.max(0, (options?.maxTokens || 0) - (options?.reserveForResponse || 0));
  if (estimateChatTokens(messages || [], provider) <= budget) return messages || [];
  const system = messages?.[0]?.role === "system" ? messages[0] : null;
  const rest = system ? messages.slice(1) : (messages || []);
  const kept = [];
  let used = system ? estimateMessageTokens(system, provider) : 0;
  for (let index = rest.length - 1; index >= 0; index--) {
    const cost = estimateMessageTokens(rest[index], provider);
    if (used + cost > budget) break;
    used += cost;
    kept.unshift(rest[index]);
  }
  return system ? [system, ...kept] : kept;
}

function paginateMessages(messages, tokensPerPage, provider = "openai") {
  const pages = [];
  let current = [];
  for (const message of messages || []) {
    const candidate = [...current, message];
    if (current.length && estimateChatTokens(candidate, provider) > tokensPerPage) {
      pages.push(current);
      current = [message];
    } else {
      current = candidate;
    }
  }
  if (current.length) pages.push(current);
  return pages;
}

function estimateChunkCount(text, options) {
  return splitText(text, options).length;
}

const Tokens = Object.freeze({
  CONTEXT_WINDOWS, PRICING, TOKEN_RATIOS,
  estimateTokens, estimateTokensMany, estimateTokensWithRatio, estimatePromptTokens,
  estimateMessageTokens, estimateChatTokens, estimateSystemPromptTokens,
  getMessageOverhead, calculateAvailableTokens, messagesFitBudget,
  calculateCost, calculateCostCustom, calculateBatchCost, calculateImageCost, calculateVideoCost, calculateRealtimeVoiceCost,
  estimateCost, getCostPerToken, getPricing, hasPricing,
  getContextWindow, hasContextWindow,
  splitText, truncateContent, fitMessages, paginateMessages, estimateChunkCount,
});

function normalizePath(path) {
  const p = String(path || "");
  return p.startsWith("/") ? p : `/${p}`;
}

function providerBaseUrl(provider, options = {}) {
  if (options.baseUrl) return String(options.baseUrl).replace(/\/$/, "");
  if (provider === "local" && options.localBaseUrl) return String(options.localBaseUrl).replace(/\/$/, "");
  const baseUrl = getBaseUrl(provider);
  if (!baseUrl && provider === "local") return "http://localhost:11434/v1";
  return baseUrl.replace(/\/$/, "");
}

function providerApiKey(provider, options = {}) {
  if (options.apiKey) return options.apiKey;
  if (provider === "local") return options.localApiKey || envValue("LOCAL_API_KEY") || "local";
  return resolveEnvValue(provider);
}

function providerHeaders(provider, options = {}) {
  const headers = { ...(options.headers || {}) };
  const apiKey = providerApiKey(provider, options);
  if (provider === "anthropic") {
    headers["x-api-key"] = apiKey;
    headers["anthropic-version"] = options.anthropicVersion || "2023-06-01";
  } else if (apiKey) {
    headers.Authorization = `Bearer ${apiKey}`;
  }
  if (provider === "openrouter") {
    if (options.httpReferer) headers["HTTP-Referer"] = options.httpReferer;
    if (options.title) headers["X-Title"] = options.title;
  }
  return headers;
}

async function providerRequestRaw(provider, path, options = {}) {
  const apiKey = providerApiKey(provider, options);
  if (!apiKey && provider !== "local") throw ProviderError.missingApiKey(provider);
  const url = `${providerBaseUrl(provider, options)}${normalizePath(path)}`;
  const body = options.body ?? options.json;
  const headers = providerHeaders(provider, options);
  const isFormData = typeof FormData !== "undefined" && body instanceof FormData;
  if (body !== undefined && !isFormData && !headers["Content-Type"]) {
    headers["Content-Type"] = "application/json";
  }
  const init = {
    method: options.method || (body === undefined ? "GET" : "POST"),
    headers,
    body: encode_model_request(body),
  };
  const response = await fetch(url, init);
  if (!response.ok) {
    throw ProviderError.fromHttp(provider, response.status, await response.text());
  }
  return response;
}

async function providerRequest(provider, path, options = {}) {
  const response = await providerRequestRaw(provider, path, options);
  const text = await response.text();
  if (!text) return {};
  try { return JSON.parse(text); } catch (_) { return text; }
}

function providerRequestGet(provider, path, options = {}) {
  return providerRequest(provider, path, { ...options, method: "GET" });
}

async function providerListModels(provider, options = {}) {
  const json = await providerRequestGet(provider, "/models", options);
  return json;
}

async function providerListModelIds(provider, options = {}) {
  const json = await providerListModels(provider, options);
  const data = Array.isArray(json?.data) ? json.data : Array.isArray(json?.models) ? json.models : Array.isArray(json) ? json : [];
  const ids = data.map((model) => typeof model === "string" ? model : model.id).filter(Boolean);
  return ids.length ? ids : [...getModelsForProvider(provider)];
}

async function providerGetModel(provider, modelId, options = {}) {
  return providerRequestGet(provider, `/models/${encodeURIComponent(modelId)}`, options);
}

async function providerModelExists(provider, modelId, options = {}) {
  try {
    const ids = await providerListModelIds(provider, options);
    return ids.includes(modelId);
  } catch (_) {
    return getModelsForProvider(provider).includes(modelId);
  }
}

function base64ToBytes(data) {
  if (typeof Buffer !== "undefined") return Buffer.from(data, "base64");
  const binary = atob(data);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

// Accepts a Blob/File or { data (base64 string | bytes), filename, mediaType }.
function fileUploadBlob(file) {
  if (typeof Blob !== "undefined" && file instanceof Blob) {
    return { blob: file, filename: file.name || "file" };
  }
  if (file && typeof file === "object" && file.data !== undefined) {
    const bytes = typeof file.data === "string" ? base64ToBytes(file.data) : file.data;
    const blob = new Blob([bytes], { type: file.mediaType || file.media_type || "application/octet-stream" });
    return { blob, filename: file.filename || file.name || "file" };
  }
  throw new TypeError("uploadFile expects a Blob/File or { data, filename, mediaType }");
}

const ANTHROPIC_FILES_BETA = { "anthropic-beta": "files-api-2025-04-14" };

function providerFilesHeaders(provider, options = {}) {
  return provider === "anthropic" ? { ...ANTHROPIC_FILES_BETA, ...(options.headers || {}) } : options.headers;
}

// Upload once, then reference the returned file id in attachments — follow-up
// turns re-send only the id, never the bytes.
async function providerUploadFile(provider, file, options = {}) {
  const { blob, filename } = fileUploadBlob(file);
  const form = new FormData();
  if (provider !== "anthropic") form.append("purpose", options.purpose || "user_data");
  form.append("file", blob, filename);
  return providerRequest(provider, "/files", {
    ...options,
    method: "POST",
    body: form,
    headers: providerFilesHeaders(provider, options),
  });
}

function providerListFiles(provider, options = {}) {
  return providerRequest(provider, "/files", { ...options, method: "GET", headers: providerFilesHeaders(provider, options) });
}

function providerGetFile(provider, fileId, options = {}) {
  return providerRequest(provider, `/files/${encodeURIComponent(fileId)}`, {
    ...options,
    method: "GET",
    headers: providerFilesHeaders(provider, options),
  });
}

function providerDeleteFile(provider, fileId, options = {}) {
  return providerRequest(provider, `/files/${encodeURIComponent(fileId)}`, {
    ...options,
    method: "DELETE",
    headers: providerFilesHeaders(provider, options),
  });
}

// Typed Responses-API call: messages (with attachments) in, normalized
// result (content, toolCalls, usage, raw) out; failures throw ProviderError.
async function providerCreateResponse(provider, messages, options = {}) {
  const model = options.model || (provider === "meta" ? "muse-spark-1.2" : "gpt-4o");
  const chat = new Chat({ provider, model });
  chat.addMessages((messages || []).map((message) => message instanceof Message ? message : Message.fromJSON(message)));
  if (options.tools) chat.addTools(toolLikeList(options.tools));
  const resolvedModel = chat._resolvedModel({ ...options, model }, provider);
  const apiKey = chat._apiKey(provider, options);
  if (!apiKey) throw ProviderError.missingApiKey(provider);
  const baseUrl = chat._baseUrl(provider, options);
  const reasoningEffort = chat._providerReasoningEffort(provider, options.reasoning, resolvedModel);
  return chat._callOpenAIResponses(chat._messages, options, {
    provider,
    model: resolvedModel,
    apiKey,
    baseUrl,
    reasoningEffort,
  });
}

// Structured output on the Responses API (text.format), schema-validated
// like generateData: a returned object is a validated object.
async function providerResponseStructured(provider, messages, schema, options = {}) {
  const baseSchema = schema?.schema ?? schema;
  const jsonSchema = Schema.toJSON(baseSchema);
  const strict = schema?.strict ?? true;
  const wireSchema = strict ? JsonSchema.projectOpenAIStrict(jsonSchema).schema : jsonSchema;
  const result = await providerCreateResponse(provider, messages, {
    ...options,
    extra: {
      ...(options.extra || {}),
      text: {
        format: { type: "json_schema", name: schema?.name || "response", strict, schema: wireSchema },
      },
    },
  });
  let data;
  try {
    data = JSON.parse(result.content);
  } catch (_) {
    throw new Error(`responseStructured: expected JSON output, got: ${String(result.content).slice(0, 200)}`);
  }
  const detailed = JsonSchema.validate(jsonSchema, data);
  if (!detailed.valid) {
    const first = detailed.errors?.[0];
    throw new Error(`responseStructured: response does not match the schema: ${first?.message || "invalid"}`);
  }
  return data;
}

function openAICompatibleChat(provider, messages, options = {}) {
  return createProviderClient(provider, options).chat(messages, options);
}

async function openAICompatibleChatSimple(provider, messages, options = {}) {
  const result = await openAICompatibleChat(provider, messages, options);
  return result.content;
}

async function openAICompatibleChatStructured(provider, messages, schema, options = {}) {
  // Accept either a bare schema or a { name, schema, strict } wrapper; when
  // strict (the default), the wire schema must be OpenAI-strict-projected in
  // both cases or the API rejects the request.
  const baseSchema = schema?.schema ?? schema;
  const strict = schema?.strict ?? true;
  const result = await openAICompatibleChat(provider, messages, {
    ...options,
    extra: {
      ...(options.extra || {}),
      response_format: {
        type: "json_schema",
        json_schema: {
          name: schema?.name || "response",
          description: schema?.description,
          schema: strict ? JsonSchema.projectOpenAIStrict(baseSchema).schema : baseSchema,
          strict,
        },
      },
    },
  });
  return JSON.parse(result.content || "null");
}

function openAICompatibleStream(provider, messages, options = {}) {
  const chat = createProviderClient(provider, options)._chat(options.model);
  chat.addMessages(messages || []);
  return chat.stream({ ...options, provider });
}

async function openAICompatibleStreamAccumulate(provider, messages, options = {}, onChunk) {
  let content = "";
  for await (const chunk of openAICompatibleStream(provider, messages, options)) {
    content += typeof chunk === "string" ? chunk : chunk?.content || "";
    if (onChunk) onChunk(typeof chunk === "string" ? { content: chunk, chunk } : chunk);
  }
  return content;
}

function streamReadableFromAsyncIterable(iterable) {
  const iterator = iterable[Symbol.asyncIterator]();
  return new ReadableStream({
    async pull(controller) {
      const { value, done } = await iterator.next();
      if (done) controller.close();
      else controller.enqueue(typeof value === "string" ? value : value?.content || "");
    },
    async cancel() {
      await iterator.return?.();
    },
  }, { highWaterMark: 0 });
}

async function providerEmbed(provider, input, options = {}) {
  return providerRequest(provider, "/embeddings", {
    ...options,
    json: { model: options.model || options.defaultEmbeddingModel || "text-embedding-3-small", input },
  });
}

async function providerEmbedOne(provider, input, options = {}) {
  const json = await providerEmbed(provider, input, options);
  return json?.data?.[0]?.embedding || [];
}

async function providerEmbedMany(provider, inputs, options = {}) {
  const json = await providerEmbed(provider, inputs, options);
  return (json?.data || []).map((item) => item.embedding || []);
}

function cosineSimilarity(left, right) {
  let dot = 0, leftNorm = 0, rightNorm = 0;
  for (let index = 0; index < Math.min(left.length, right.length); index++) {
    dot += left[index] * right[index];
    leftNorm += left[index] * left[index];
    rightNorm += right[index] * right[index];
  }
  return leftNorm && rightNorm ? dot / (Math.sqrt(leftNorm) * Math.sqrt(rightNorm)) : 0;
}

function findSimilar(query, corpus, options = {}) {
  const threshold = options.threshold ?? -Infinity;
  const limit = options.limit ?? corpus.length;
  return corpus
    .map((item) => ({ ...item, similarity: cosineSimilarity(query, item.embedding || item.vector || []) }))
    .filter((item) => item.similarity >= threshold)
    .sort((a, b) => b.similarity - a.similarity)
    .slice(0, limit);
}

async function providerGenerateImage(provider, prompt, options = {}) {
  return providerRequest(provider, "/images/generations", {
    ...options,
    json: {
      model: options.model || options.defaultImageModel,
      prompt,
      n: options.n || options.count,
      size: options.size,
      aspect_ratio: options.aspectRatio || options.aspect_ratio,
      resolution: options.resolution,
      response_format: options.responseFormat || options.response_format,
      ...options.requestOptions,
    },
  });
}

async function providerGenerateImageUrl(provider, prompt, options = {}) {
  const json = await providerGenerateImage(provider, prompt, { ...options, response_format: options.response_format || "url" });
  return json?.data?.[0]?.url || "";
}

async function providerGenerateImageBase64(provider, prompt, options = {}) {
  const json = await providerGenerateImage(provider, prompt, { ...options, response_format: options.response_format || "b64_json" });
  return json?.data?.[0]?.b64_json || "";
}

async function providerGenerateImages(provider, prompt, count, options = {}) {
  const json = await providerGenerateImage(provider, prompt, { ...options, n: count });
  return json?.data || [];
}

async function providerStartVideoGeneration(provider, prompt, options = {}) {
  return providerRequest(provider, "/video/generations", {
    ...options,
    json: {
      model: options.model || options.defaultVideoModel || "grok-imagine-video",
      prompt,
      image: options.image,
      image_url: options.imageUrl || options.image_url,
      video: options.video,
      video_url: options.videoUrl || options.video_url,
      duration: options.duration,
      aspect_ratio: options.aspectRatio || options.aspect_ratio,
      resolution: options.resolution,
      ...options.requestOptions,
    },
  });
}

async function providerGetVideoStatus(provider, id, options = {}) {
  return providerRequestGet(provider, `/video/generations/${encodeURIComponent(id)}`, options);
}

function videoRequestId(json) {
  return json?.requestId || json?.request_id || json?.id;
}

function videoIsDone(json) {
  const status = String(json?.status || "").toLowerCase();
  return status === "done" || status === "completed" || status === "succeeded" || Boolean(json?.url || json?.video?.url);
}

function videoIsFailed(json) {
  const status = String(json?.status || "").toLowerCase();
  return status === "failed" || status === "error" || status === "cancelled" || status === "canceled";
}

function videoUrl(json) {
  return json?.url || json?.video?.url || json?.data?.[0]?.url || "";
}

function sleep(ms) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function providerGenerateVideo(provider, prompt, options = {}, pollingOptions = {}) {
  const started = await providerStartVideoGeneration(provider, prompt, options);
  if (videoIsDone(started) || options.poll === false || pollingOptions.poll === false) return started;

  const requestId = videoRequestId(started);
  if (!requestId) return started;

  const maxAttempts = pollingOptions.maxAttempts ?? options.maxAttempts ?? 60;
  const pollIntervalMs = pollingOptions.pollIntervalMs ?? options.pollIntervalMs ?? 2000;
  for (let attempt = 0; attempt < maxAttempts; attempt++) {
    const status = await providerGetVideoStatus(provider, requestId, options);
    if (videoIsDone(status)) return status;
    if (videoIsFailed(status)) {
      throw new ProviderError(status?.error?.message || status?.message || `Video generation failed: ${status.status}`, provider);
    }
    if (attempt + 1 < maxAttempts) await sleep(pollIntervalMs);
  }
  throw new ProviderError(`Video generation timed out after ${maxAttempts} polling attempts`, provider);
}

async function providerGenerateVideoUrl(provider, prompt, options = {}, pollingOptions = {}) {
  const json = await providerGenerateVideo(provider, prompt, options, pollingOptions);
  return videoUrl(json);
}

function makeOpenAIStrict(schema) {
  const result = Array.isArray(schema) ? schema.map(makeOpenAIStrict) : schema && typeof schema === "object" ? { ...schema } : schema;
  if (!result || typeof result !== "object" || Array.isArray(result)) return result;
  if (result.type === "object") {
    result.additionalProperties = false;
    const props = result.properties || {};
    result.properties = Object.fromEntries(Object.entries(props).map(([key, value]) => [key, makeOpenAIStrict(value)]));
    result.required = Object.keys(props);
  }
  if (result.type === "array" && result.items) result.items = makeOpenAIStrict(result.items);
  return result;
}

function needsOpenAIStrictTransform(schema) {
  return Boolean(schema && typeof schema === "object" && schema.type === "object" && schema.additionalProperties !== false);
}

return {
  PROVIDERS, PROVIDER_IDS, OPENAI_MODELS, ANTHROPIC_MODELS, XAI_MODELS, META_MODELS, MODELS_BY_PROVIDER,
  PRICING, CONTEXT_WINDOWS, TOKEN_RATIOS, Tokens,
  isProviderActive, activeProviders, detectProviderByModel, assertProviderActive, getApiKey, getBaseUrl,
  resolveProvider, getModelsForProvider, getAllKnownModels, isKnownModel,
  estimateTokens, estimateTokensWithRatio, estimateTokensMany, estimatePromptTokens,
  estimateMessageTokens, estimateChatTokens, estimateSystemPromptTokens, getMessageOverhead,
  calculateAvailableTokens, messagesFitBudget, getPricing, hasPricing, getCostPerToken,
  calculateCost, calculateCostCustom, estimateCost, calculateBatchCost, calculateImageCost, calculateVideoCost, calculateRealtimeVoiceCost,
  getContextWindow, hasContextWindow, truncateContent, splitText, fitMessages, paginateMessages, estimateChunkCount,
  providerBaseUrl, providerApiKey, providerRequestRaw, providerRequest, providerRequestGet,
  providerListModels, providerListModelIds, providerGetModel, providerModelExists,
  providerUploadFile, providerListFiles, providerGetFile, providerDeleteFile,
  providerCreateResponse, providerResponseStructured,
  openAICompatibleChat, openAICompatibleChatSimple, openAICompatibleChatStructured,
  openAICompatibleStream, openAICompatibleStreamAccumulate, streamReadableFromAsyncIterable,
  providerEmbed, providerEmbedOne, providerEmbedMany, cosineSimilarity, findSimilar,
  providerGenerateImage, providerGenerateImageUrl, providerGenerateImageBase64, providerGenerateImages,
  providerStartVideoGeneration, providerGetVideoStatus, providerGenerateVideo, providerGenerateVideoUrl,
  makeOpenAIStrict, needsOpenAIStrictTransform,
};
})()
|}]
[@@mel.as "compatibility_surface"]

[@@@warning "-32"]

let providers_registry : js_value =
  [%mel.raw {| compatibility_surface.PROVIDERS |}]
[@@mel.as "PROVIDERS"]

let provider_ids_value : js_value =
  [%mel.raw {| compatibility_surface.PROVIDER_IDS |}]
[@@mel.as "PROVIDER_IDS"]

let openai_models_value : js_value =
  [%mel.raw {| compatibility_surface.OPENAI_MODELS |}]
[@@mel.as "OPENAI_MODELS"]

let anthropic_models_value : js_value =
  [%mel.raw {| compatibility_surface.ANTHROPIC_MODELS |}]
[@@mel.as "ANTHROPIC_MODELS"]

let xai_models_value : js_value =
  [%mel.raw {| compatibility_surface.XAI_MODELS |}]
[@@mel.as "XAI_MODELS"]

let meta_models_value : js_value =
  [%mel.raw {| compatibility_surface.META_MODELS |}]
[@@mel.as "META_MODELS"]

let models_by_provider_value : js_value =
  [%mel.raw {| compatibility_surface.MODELS_BY_PROVIDER |}]
[@@mel.as "MODELS_BY_PROVIDER"]

let pricing_value : js_value = [%mel.raw {| compatibility_surface.PRICING |}]
[@@mel.as "PRICING"]

let context_windows_value : js_value =
  [%mel.raw {| compatibility_surface.CONTEXT_WINDOWS |}]
[@@mel.as "CONTEXT_WINDOWS"]

let token_ratios_value : js_value =
  [%mel.raw {| compatibility_surface.TOKEN_RATIOS |}]
[@@mel.as "TOKEN_RATIOS"]

let is_provider_active_fn : js_function =
  [%mel.raw {| compatibility_surface.isProviderActive |}]
[@@mel.as "isProviderActive"]

let active_providers_fn : js_function =
  [%mel.raw {| compatibility_surface.activeProviders |}]
[@@mel.as "activeProviders"]

let detect_provider_by_model_fn : js_function =
  [%mel.raw {| compatibility_surface.detectProviderByModel |}]
[@@mel.as "detectProviderByModel"]

let assert_provider_active_fn : js_function =
  [%mel.raw {| compatibility_surface.assertProviderActive |}]
[@@mel.as "assertProviderActive"]

let get_api_key_fn : js_function =
  [%mel.raw {| compatibility_surface.getApiKey |}]
[@@mel.as "getApiKey"]

let get_base_url_fn : js_function =
  [%mel.raw {| compatibility_surface.getBaseUrl |}]
[@@mel.as "getBaseUrl"]

let resolve_provider_fn : js_function =
  [%mel.raw {| compatibility_surface.resolveProvider |}]
[@@mel.as "resolveProvider"]

let get_models_for_provider_fn : js_function =
  [%mel.raw {| compatibility_surface.getModelsForProvider |}]
[@@mel.as "getModelsForProvider"]

let get_all_known_models_fn : js_function =
  [%mel.raw {| compatibility_surface.getAllKnownModels |}]
[@@mel.as "getAllKnownModels"]

let is_known_model_fn : js_function =
  [%mel.raw {| compatibility_surface.isKnownModel |}]
[@@mel.as "isKnownModel"]

let estimate_tokens_fn : js_function =
  [%mel.raw {| compatibility_surface.estimateTokens |}]
[@@mel.as "estimateTokens"]

let estimate_prompt_tokens_fn : js_function =
  [%mel.raw {| compatibility_surface.estimatePromptTokens |}]
[@@mel.as "estimatePromptTokens"]

let estimate_tokens_many_fn : js_function =
  [%mel.raw {| compatibility_surface.estimateTokensMany |}]
[@@mel.as "estimateTokensMany"]

let estimate_tokens_with_ratio_fn : js_function =
  [%mel.raw {| compatibility_surface.estimateTokensWithRatio |}]
[@@mel.as "estimateTokensWithRatio"]

let estimate_message_tokens_fn : js_function =
  [%mel.raw {| compatibility_surface.estimateMessageTokens |}]
[@@mel.as "estimateMessageTokens"]

let estimate_chat_tokens_fn : js_function =
  [%mel.raw {| compatibility_surface.estimateChatTokens |}]
[@@mel.as "estimateChatTokens"]

let estimate_system_prompt_tokens_fn : js_function =
  [%mel.raw {| compatibility_surface.estimateSystemPromptTokens |}]
[@@mel.as "estimateSystemPromptTokens"]

let get_message_overhead_fn : js_function =
  [%mel.raw {| compatibility_surface.getMessageOverhead |}]
[@@mel.as "getMessageOverhead"]

let calculate_available_tokens_fn : js_function =
  [%mel.raw {| compatibility_surface.calculateAvailableTokens |}]
[@@mel.as "calculateAvailableTokens"]

let messages_fit_budget_fn : js_function =
  [%mel.raw {| compatibility_surface.messagesFitBudget |}]
[@@mel.as "messagesFitBudget"]

let calculate_cost_fn : js_function =
  [%mel.raw {| compatibility_surface.calculateCost |}]
[@@mel.as "calculateCost"]

let calculate_cost_custom_fn : js_function =
  [%mel.raw {| compatibility_surface.calculateCostCustom |}]
[@@mel.as "calculateCostCustom"]

let calculate_batch_cost_fn : js_function =
  [%mel.raw {| compatibility_surface.calculateBatchCost |}]
[@@mel.as "calculateBatchCost"]

let calculate_image_cost_fn : js_function =
  [%mel.raw {| compatibility_surface.calculateImageCost |}]
[@@mel.as "calculateImageCost"]

let calculate_video_cost_fn : js_function =
  [%mel.raw {| compatibility_surface.calculateVideoCost |}]
[@@mel.as "calculateVideoCost"]

let calculate_realtime_voice_cost_fn : js_function =
  [%mel.raw {| compatibility_surface.calculateRealtimeVoiceCost |}]
[@@mel.as "calculateRealtimeVoiceCost"]

let estimate_cost_fn : js_function =
  [%mel.raw {| compatibility_surface.estimateCost |}]
[@@mel.as "estimateCost"]

let get_cost_per_token_fn : js_function =
  [%mel.raw {| compatibility_surface.getCostPerToken |}]
[@@mel.as "getCostPerToken"]

let get_pricing_fn : js_function =
  [%mel.raw {| compatibility_surface.getPricing |}]
[@@mel.as "getPricing"]

let has_pricing_fn : js_function =
  [%mel.raw {| compatibility_surface.hasPricing |}]
[@@mel.as "hasPricing"]

let get_context_window_fn : js_function =
  [%mel.raw {| compatibility_surface.getContextWindow |}]
[@@mel.as "getContextWindow"]

let has_context_window_fn : js_function =
  [%mel.raw {| compatibility_surface.hasContextWindow |}]
[@@mel.as "hasContextWindow"]

let split_text_fn : js_function =
  [%mel.raw {| compatibility_surface.splitText |}]
[@@mel.as "splitText"]

let truncate_content_fn : js_function =
  [%mel.raw {| compatibility_surface.truncateContent |}]
[@@mel.as "truncateContent"]

let fit_messages_fn : js_function =
  [%mel.raw {| compatibility_surface.fitMessages |}]
[@@mel.as "fitMessages"]

let paginate_messages_fn : js_function =
  [%mel.raw {| compatibility_surface.paginateMessages |}]
[@@mel.as "paginateMessages"]

let estimate_chunk_count_fn : js_function =
  [%mel.raw {| compatibility_surface.estimateChunkCount |}]
[@@mel.as "estimateChunkCount"]

let provider_base_url_fn : js_function =
  [%mel.raw {| compatibility_surface.providerBaseUrl |}]
[@@mel.as "providerBaseUrl"]

let provider_api_key_fn : js_function =
  [%mel.raw {| compatibility_surface.providerApiKey |}]
[@@mel.as "providerApiKey"]

let provider_request_raw_fn : js_function =
  [%mel.raw {| compatibility_surface.providerRequestRaw |}]
[@@mel.as "providerRequestRaw"]

let provider_request_fn : js_function =
  [%mel.raw {| compatibility_surface.providerRequest |}]
[@@mel.as "providerRequest"]

let provider_request_get_fn : js_function =
  [%mel.raw {| compatibility_surface.providerRequestGet |}]
[@@mel.as "providerRequestGet"]

let provider_list_models_fn : js_function =
  [%mel.raw {| compatibility_surface.providerListModels |}]
[@@mel.as "providerListModels"]

let provider_upload_file_fn : js_function =
  [%mel.raw {| compatibility_surface.providerUploadFile |}]
[@@mel.as "providerUploadFile"]

let provider_list_files_fn : js_function =
  [%mel.raw {| compatibility_surface.providerListFiles |}]
[@@mel.as "providerListFiles"]

let provider_get_file_fn : js_function =
  [%mel.raw {| compatibility_surface.providerGetFile |}]
[@@mel.as "providerGetFile"]

let provider_delete_file_fn : js_function =
  [%mel.raw {| compatibility_surface.providerDeleteFile |}]
[@@mel.as "providerDeleteFile"]

let provider_create_response_fn : js_function =
  [%mel.raw {| compatibility_surface.providerCreateResponse |}]
[@@mel.as "providerCreateResponse"]

let provider_response_structured_fn : js_function =
  [%mel.raw {| compatibility_surface.providerResponseStructured |}]
[@@mel.as "providerResponseStructured"]

let provider_list_model_ids_fn : js_function =
  [%mel.raw {| compatibility_surface.providerListModelIds |}]
[@@mel.as "providerListModelIds"]

let provider_get_model_fn : js_function =
  [%mel.raw {| compatibility_surface.providerGetModel |}]
[@@mel.as "providerGetModel"]

let provider_model_exists_fn : js_function =
  [%mel.raw {| compatibility_surface.providerModelExists |}]
[@@mel.as "providerModelExists"]

let openai_compatible_chat_fn : js_function =
  [%mel.raw {| compatibility_surface.openAICompatibleChat |}]
[@@mel.as "openAICompatibleChat"]

let openai_compatible_chat_simple_fn : js_function =
  [%mel.raw {| compatibility_surface.openAICompatibleChatSimple |}]
[@@mel.as "openAICompatibleChatSimple"]

let openai_compatible_chat_structured_fn : js_function =
  [%mel.raw {| compatibility_surface.openAICompatibleChatStructured |}]
[@@mel.as "openAICompatibleChatStructured"]

let openai_compatible_stream_fn : js_function =
  [%mel.raw {| compatibility_surface.openAICompatibleStream |}]
[@@mel.as "openAICompatibleStream"]

let openai_compatible_stream_accumulate_fn : js_function =
  [%mel.raw {| compatibility_surface.openAICompatibleStreamAccumulate |}]
[@@mel.as "openAICompatibleStreamAccumulate"]

let stream_readable_from_async_iterable_fn : js_function =
  [%mel.raw {| compatibility_surface.streamReadableFromAsyncIterable |}]
[@@mel.as "streamReadableFromAsyncIterable"]

let provider_embed_fn : js_function =
  [%mel.raw {| compatibility_surface.providerEmbed |}]
[@@mel.as "providerEmbed"]

let provider_embed_one_fn : js_function =
  [%mel.raw {| compatibility_surface.providerEmbedOne |}]
[@@mel.as "providerEmbedOne"]

let provider_embed_many_fn : js_function =
  [%mel.raw {| compatibility_surface.providerEmbedMany |}]
[@@mel.as "providerEmbedMany"]

let cosine_similarity_fn : js_function =
  [%mel.raw {| compatibility_surface.cosineSimilarity |}]
[@@mel.as "cosineSimilarity"]

let find_similar_fn : js_function =
  [%mel.raw {| compatibility_surface.findSimilar |}]
[@@mel.as "findSimilar"]

let provider_generate_image_fn : js_function =
  [%mel.raw {| compatibility_surface.providerGenerateImage |}]
[@@mel.as "providerGenerateImage"]

let provider_generate_image_url_fn : js_function =
  [%mel.raw {| compatibility_surface.providerGenerateImageUrl |}]
[@@mel.as "providerGenerateImageUrl"]

let provider_generate_image_base64_fn : js_function =
  [%mel.raw {| compatibility_surface.providerGenerateImageBase64 |}]
[@@mel.as "providerGenerateImageBase64"]

let provider_generate_images_fn : js_function =
  [%mel.raw {| compatibility_surface.providerGenerateImages |}]
[@@mel.as "providerGenerateImages"]

let provider_start_video_generation_fn : js_function =
  [%mel.raw {| compatibility_surface.providerStartVideoGeneration |}]
[@@mel.as "providerStartVideoGeneration"]

let provider_get_video_status_fn : js_function =
  [%mel.raw {| compatibility_surface.providerGetVideoStatus |}]
[@@mel.as "providerGetVideoStatus"]

let provider_generate_video_fn : js_function =
  [%mel.raw {| compatibility_surface.providerGenerateVideo |}]
[@@mel.as "providerGenerateVideo"]

let provider_generate_video_url_fn : js_function =
  [%mel.raw {| compatibility_surface.providerGenerateVideoUrl |}]
[@@mel.as "providerGenerateVideoUrl"]

let make_openai_strict_fn : js_function =
  [%mel.raw {| compatibility_surface.makeOpenAIStrict |}]
[@@mel.as "makeOpenAIStrict"]

let needs_openai_strict_transform_fn : js_function =
  [%mel.raw {| compatibility_surface.needsOpenAIStrictTransform |}]
[@@mel.as "needsOpenAIStrictTransform"]

[@@@warning "+32"]

let chat : js_chat_class =
  [%mel.raw
    {|
class Chat {
  constructor(config = {}) {
    this._config = config || {};
    this._defaults = this._config.defaults || {};
    this._model = this._resolvePreset(this._config.model || "gpt-4o", this._defaults.provider || this._config.provider);
    this._messages = [];
    this._lastResult = null;
    this._state = js_chat_create_state(JSON.stringify(config || {}));
    this._tools = [];
    this._localBaseUrl = this._config.localBaseUrl || this._defaults.localBaseUrl;
    this._localApiKey = this._config.localApiKey || this._defaults.localApiKey;
    this._localTimeout = this._config.localTimeout || this._defaults.localTimeout;
  }

  static fromJSON(json) {
    const chat = new Chat({ model: json?.model || "gpt-4o", defaults: json?.config?.defaults || json?.config || {} });
    chat._messages = (json?.messages || []).map((message) => Message.fromJSON(message));
    chat._lastResult = json?.lastResult || null;
    chat._syncStateFromMessages();
    return chat;
  }

  get model() {
    return this._model;
  }

  set model(value) {
    this._model = String(value);
    this._syncStateFromMessages();
  }

  get messages() {
    return this._messages.slice();
  }

  get tools() {
    return this._tools.slice();
  }

  get lastResult() {
    return this._lastResult;
  }

  system(content, metadata) {
    this._messages.push(Message.system(String(content ?? ""), metadata));
    this._syncStateFromMessages();
    return this;
  }

  user(content, options) {
    // Second argument stays plain metadata unless it carries the structured
    // keys (attachments/images/files/metadata), matching Message options.
    const structured =
      options && typeof options === "object" &&
      ("attachments" in options || "images" in options || "files" in options || "metadata" in options);
    const messageOptions = structured ? options : { metadata: options };
    this._messages.push(new Message("user", String(content ?? ""), messageOptions));
    this._syncStateFromMessages();
    return this;
  }

  assistant(content, metadata) {
    this._messages.push(Message.assistant(String(content ?? ""), metadata));
    this._syncStateFromMessages();
    return this;
  }

  addMessage(message) {
    this._messages.push(message instanceof Message ? message : Message.fromJSON(message));
    this._syncStateFromMessages();
    return this;
  }

  addMessages(messages) {
    for (const message of messages || []) {
      this.addMessage(message);
    }
    return this;
  }

  clearMessages() {
    this._messages = [];
    this._syncStateFromMessages();
    return this;
  }

  addTool(tool) {
    this._tools.push(tool);
    return this;
  }

  addTools(tools) {
    this._tools.push(...(tools || []));
    return this;
  }

  clearTools() {
    this._tools = [];
    return this;
  }

  async generate(options = {}) {
    const result = await this.generateWithResult(options);
    return result.content;
  }

  async generateWithResult(options = {}) {
    const opts = mergeOptions(this._defaults, options || {});
    if (opts.__chatoyantTestFake || this._config.__chatoyantTestFake) {
      return this._generateFake(opts);
    }

    const start = Date.now();
    const result = await this._generateWithToolLoop(opts);
    result.timing = result.timing || {};
    result.timing.latencyMs = Date.now() - start;
    result.timing.latency_ms = result.timing.latencyMs;
    this._lastResult = result;
    this._messages.push(new Message("assistant", result.content || "", { providerReplay: result.providerReplay }));
    this._syncStateFromMessages();
    return result;
  }

  async *stream(options = {}) {
    if (this._tools.length > 0 || options.__chatoyantTestFake || this._config.__chatoyantTestFake) {
      yield await this.generate(options);
      return;
    }
    let content = "";
    const start = Date.now();
    let providerReplay;
    for await (const chunk of this._streamDirect(options || {}, (replay) => { providerReplay = replay; })) {
      content += chunk;
      yield chunk;
    }
    this._messages.push(new Message("assistant", content, { providerReplay }));
    this._lastResult = {
      content,
      reasoningContent: "",
      usage: this._emptyUsage(),
      timing: { latencyMs: Date.now() - start },
      cost: { estimatedUsd: 0 },
      provider: this._detectProvider(options),
      model: options.model || this._model,
      cached: false,
      iterations: 1,
      toolCalls: [],
    };
    this._syncStateFromMessages();
  }

  async streamAccumulate(options = {}) {
    let content = "";
    for await (const chunk of this.stream(options)) {
      content += chunk;
      if (typeof options.onDelta === "function") {
        options.onDelta(chunk);
      }
    }
    return content;
  }

  // Structured generation. With a schema, the request enforces structured
  // output (OpenAI-strict response_format for OpenAI-compatible providers, a
  // forced tool for Anthropic — the 0.11.x contract), and the parsed object is
  // validated against the schema; non-conforming output throws instead of
  // silently degrading to prose. Without a schema (or in fake mode) the legacy
  // parse-or-passthrough behavior is kept.
  async generateData(schema, options = {}) {
    const opts = mergeOptions(this._defaults, options || {});
    const fake = opts.__chatoyantTestFake || this._config.__chatoyantTestFake;
    if (!schema || fake) {
      const text = await this.generate(options);
      try {
        return JSON.parse(text);
      } catch (_) {
        return text;
      }
    }
    const jsonSchema = Schema.toJSON(schema);
    const provider = this._detectProvider(opts);
    let data;
    if (provider === "anthropic") {
      // Anthropic has no response_format: force a single "response" tool whose
      // input is the schema, single shot (no tool loop — nothing to execute).
      const start = Date.now();
      const result = await this._callProvider(this._messages, {
        ...opts,
        extra: {
          ...(opts.extra || {}),
          tools: [{ name: "response", description: "Return the structured response.", input_schema: jsonSchema }],
          tool_choice: { type: "tool", name: "response" },
        },
      });
      result.timing = result.timing || {};
      result.timing.latencyMs = Date.now() - start;
      result.timing.latency_ms = result.timing.latencyMs;
      const call = (result.toolCalls || [])[0];
      if (!call) throw new Error("generateData: the model returned no structured response");
      data = call.args;
      result.content = JSON.stringify(data);
      result.toolCalls = [];
      this._lastResult = result;
      this._messages.push(Message.assistant(result.content));
      this._syncStateFromMessages();
    } else {
      const projected = JsonSchema.projectOpenAIStrict(jsonSchema).schema;
      const result = await this.generateWithResult({
        ...(options || {}),
        extra: {
          ...((options || {}).extra || {}),
          response_format: {
            type: "json_schema",
            json_schema: { name: "response", strict: true, schema: projected },
          },
        },
      });
      try {
        data = JSON.parse(result.content || "null");
      } catch (_) {
        throw new Error(`generateData: expected JSON output, got: ${String(result.content).slice(0, 120)}`);
      }
    }
    const verdict = JsonSchema.validate(jsonSchema, data);
    if (!verdict.valid) {
      throw new Error(
        `generateData: response does not match the schema: ${JSON.stringify(verdict.errors || []).slice(0, 240)}`,
      );
    }
    return data;
  }

  toJSON() {
    const json = {
      model: this._model,
      messages: this._messages.map((message) => message.toJSON()),
      config: { defaults: this._defaults },
    };
    if (this._lastResult) json.lastResult = this._lastResult;
    return json;
  }

  stringify() {
    return JSON.stringify(this.toJSON());
  }

  clone() {
    return Chat.fromJSON(this.toJSON());
  }

  fork() {
    const json = this.toJSON();
    delete json.lastResult;
    return Chat.fromJSON(json);
  }

  _syncStateFromMessages() {
    let response = JSON.parse(js_chat_set_model(js_chat_create_state(JSON.stringify({ model: this._model })), this._model));
    let state = response.ok ? response.state : js_chat_create_state(JSON.stringify({ model: this._model }));
    const json = JSON.parse(state);
    json.messages = this._messages.map((message) => ({
      ...message.toJSON(),
      tool_call_id: message.toolCallId,
      tool_calls: (message.toolCalls || []).map((call) => ({
        id: call.id, name: call.name,
        arguments_json: typeof call.arguments === "string" ? call.arguments : JSON.stringify(call.args ?? call.arguments ?? {}),
      })),
      provider_replay: message.providerReplay,
    }));
    state = JSON.stringify(json);
    this._state = state;
  }

  _resolvePreset(model, provider = "openai") {
    const presets = {
      openai: { fast: "gpt-6-luna", cheap: "gpt-6-luna", best: "gpt-6.2-astra", balanced: "gpt-6.2-sol", reasoning: "gpt-6.2-astra" },
      anthropic: { fast: "claude-haiku-5-5", cheap: "claude-haiku-5-5", best: "claude-fable-5-2", balanced: "claude-sonnet-5-6", reasoning: "claude-fable-5-2" },
      xai: { fast: "grok-4.20-0309-non-reasoning", cheap: "grok-4.20-0309-non-reasoning", best: "grok-4.7", balanced: "grok-4.3", reasoning: "grok-4.7" },
      // Presets select Muse Spark 1.3; the -contributor variant trains on request
      // data, so presets never select it.
      meta: { fast: "muse-spark-1.3", cheap: "muse-spark-1.3", best: "muse-spark-1.3", balanced: "muse-spark-1.3", reasoning: "muse-spark-1.3" },
    };
    return presets[provider]?.[model] || presets.openai[model] || model;
  }

  _resolvedModel(options = {}, provider = this._detectProvider(options)) {
    return options.model ? this._resolvePreset(options.model, provider) : this._model;
  }

  _temperature(options = {}) {
    if (options.temperature !== undefined) return options.temperature;
    const creativity = options.creativity;
    if (creativity === "precise") return 0;
    if (creativity === "balanced") return 0.7;
    if (creativity === "creative") return 1;
    if (creativity === "wild") return 1.5;
    return undefined;
  }

  _reasoningEffort(value) {
    if (value === undefined || value === null) return undefined;
    if (value === "off") return "none";
    return String(value);
  }

  // Muse Spark always reasons: reasoning_effort "none" is rejected with a
  // 400, so reasoning "off" means omitting the field for Meta.
  _providerReasoningEffort(provider, value, model = "") {
    const effort = this._reasoningEffort(value);
    if (provider === "meta" && effort === "none") return undefined;
    if (provider === "openai" && ((effort === "minimal" && model.startsWith("gpt-6")) || (effort === "none" && (model.startsWith("gpt-6.3-astra") || model.startsWith("gpt-6.2-astra") || model.startsWith("gpt-6.2-sol") || model.startsWith("gpt-6-astra") || model.startsWith("gpt-6.1-sol"))))) return "low";
    return effort;
  }

  // The Meta Model API and modern OpenAI generations take
  // max_completion_tokens; older OpenAI-compatible surfaces keep max_tokens.
  _maxTokensParam(provider, model) {
    if (provider === "meta") return "max_completion_tokens";
    if (provider === "openai") return this._openaiMaxTokensParam(model);
    return "max_tokens";
  }

  // Muse Spark accepts only the "auto" tool_choice; named choices,
  // "required", and "none" are rejected with a 400 — omit them.
  _providerToolChoice(provider, toolChoice) {
    if (toolChoice === undefined || toolChoice === null) return undefined;
    if (provider === "meta" && toolChoice !== "auto") return undefined;
    return toolChoice;
  }

  // Claude Opus 4.7+/5 and Sonnet 5 reject budgets and sampling.
  // Fable/Mythos 5 and Claude 5.5/5.6 also reject disabled thinking.
  _anthropicFamily(model = "") {
    if (model.startsWith("claude-fable-5") || model.startsWith("claude-mythos-5") ||
        model.startsWith("claude-opus-5-6") || model.startsWith("claude-sonnet-5-6") ||
        model.startsWith("claude-opus-5-5") || model.startsWith("claude-sonnet-5-5") || model.startsWith("claude-haiku-5-5")) return "always-on";
    if (model.startsWith("claude-opus-5") || model.startsWith("claude-opus-4-8") || model.startsWith("claude-opus-4-7") || model.startsWith("claude-sonnet-5")) {
      return "adaptive-only";
    }
    if (model.startsWith("claude-opus-4-6") || model.startsWith("claude-sonnet-4-6")) return "adaptive-preferred";
    return "legacy";
  }

  _anthropicAllowsSampling(model) {
    const family = this._anthropicFamily(model);
    return family !== "adaptive-only" && family !== "always-on";
  }

  _anthropicThinking(model, value, options = {}) {
    const family = this._anthropicFamily(model);
    const effort = this._reasoningEffort(value);
    const budget = options.thinkingBudget ?? options.thinking_budget;
    if (family === "legacy") {
      if (!effort || effort === "none") return undefined;
      const defaultBudget = effort === "low" ? 2048 : effort === "medium" ? 8192 : 32768;
      return { type: "enabled", budget_tokens: budget ?? defaultBudget };
    }
    const requested = budget !== undefined || (effort && effort !== "none");
    if (!requested) {
      // Sonnet 5 runs adaptive thinking when the field is omitted; an explicit
      // reasoning "off" keeps the no-thinking behavior. Fable 5 rejects a
      // disabled config, as do the other always-on models.
      if (effort === "none" && family !== "always-on") return { type: "disabled" };
      return undefined;
    }
    const thinking = { type: "adaptive" };
    // The 4.7+ generation defaults thinking text to omitted; opt back into
    // summaries so result.reasoningContent stays populated. The 4.6 models
    // already default to summarized and predate the display field.
    if (family !== "adaptive-preferred") thinking.display = "summarized";
    return thinking;
  }

  _anthropicEffort(model, value) {
    if (this._anthropicFamily(model) === "legacy") return undefined;
    const effort = this._reasoningEffort(value);
    return effort === "low" || effort === "medium" || effort === "high" ? effort : undefined;
  }

  _timeoutFor(provider, options = {}) {
    if (options.timeout !== undefined) return options.timeout;
    if (provider === "local") return options.localTimeout ?? this._localTimeout ?? DEFAULT_TIMEOUT;
    return DEFAULT_TIMEOUT;
  }

  _detectProvider(options = {}) {
    if (options.provider) return options.provider;
    if (this._defaults.provider) return this._defaults.provider;
    const model = options.model || this._model;
    if (options.localBaseUrl || this._localBaseUrl) return "local";
    return detectProviderByModel(model) || (isProviderActive("local") ? "local" : "openai");
  }

  _env(name) {
    return globalThis.process?.env?.[name];
  }

  _apiKey(provider, options = {}) {
    if (options.apiKey) return options.apiKey;
    if (this._config.apiKey) return this._config.apiKey;
    if (provider === "openai") return this._env("OPENAI_API_KEY") || this._env("API_KEY_OPENAI");
    if (provider === "anthropic") return this._env("ANTHROPIC_API_KEY") || this._env("API_KEY_ANTHROPIC");
    if (provider === "xai") return this._env("XAI_API_KEY") || this._env("API_KEY_XAI");
    if (provider === "meta") return this._env("META_API_KEY") || this._env("MODEL_API_KEY");
    if (provider === "openrouter") return this._env("OPENROUTER_API_KEY") || this._env("API_KEY_OPENROUTER");
    if (provider === "local") return options.localApiKey || this._localApiKey || this._env("LOCAL_API_KEY") || "local";
    return undefined;
  }

  _baseUrl(provider, options = {}) {
    if (options.baseUrl) return options.baseUrl.replace(/\/$/, "");
    if (provider === "openai") return "https://api.openai.com/v1";
    if (provider === "anthropic") return "https://api.anthropic.com/v1";
    if (provider === "xai") return "https://api.x.ai/v1";
    if (provider === "meta") return "https://api.meta.ai/v1";
    if (provider === "openrouter") return "https://openrouter.ai/api/v1";
    if (provider === "local") {
      const baseUrl = options.localBaseUrl || this._localBaseUrl || this._env("LOCAL_BASE_URL");
      if (!baseUrl) throw new Error("Missing localBaseUrl or LOCAL_BASE_URL for local provider");
      return baseUrl.replace(/\/$/, "");
    }
    throw new Error(`Unsupported provider: ${provider}`);
  }

  // Chat Completions content parts for one attachment. Images travel as
  // image_url (https or data URI); files as file parts. The chat surface has
  // no image-by-file-id shape — that needs the Responses API.
  _chatAttachmentPart(provider, attachment) {
    if (attachment.kind === "image") {
      if (attachment.fileId) {
        throw new ProviderError(
          "Image attachments by fileId are not supported on chat completions; use a url/data image or the Responses API (createResponse)",
          provider,
        );
      }
      return { type: "image_url", image_url: { url: attachment.url || attachmentDataUri(attachment) } };
    }
    if (provider === "xai") {
      throw new ProviderError("xAI does not support file attachments (images only)", provider);
    }
    if (attachment.fileId) return { type: "file", file: { file_id: attachment.fileId } };
    if (attachment.data !== undefined) {
      const file = { file_data: attachmentDataUri(attachment) };
      if (attachment.filename) file.filename = attachment.filename;
      return { type: "file", file };
    }
    throw new ProviderError(
      "File attachments by URL are not supported on chat completions; upload the file first (uploadFile) or pass base64 data",
      provider,
    );
  }

  _anthropicMediaSource(attachment) {
    if (attachment.url) return { type: "url", url: attachment.url };
    if (attachment.fileId) return { type: "file", file_id: attachment.fileId };
    return {
      type: "base64",
      media_type: attachment.mediaType || "application/octet-stream",
      data: attachment.data,
    };
  }

  _anthropicAttachmentBlocks(attachments) {
    return (attachments || []).map((attachment) =>
      attachment.kind === "image"
        ? { type: "image", source: this._anthropicMediaSource(attachment) }
        : {
            type: "document",
            source: this._anthropicMediaSource(attachment),
            ...(attachment.filename ? { title: attachment.filename } : {}),
          },
    );
  }

  // Anthropic Files-API sources need an opt-in beta header.
  _anthropicBetaHeaders(messages) {
    const usesFileIds = messages.some((m) => (m.attachments || []).some((a) => a.fileId));
    return usesFileIds ? { "anthropic-beta": "files-api-2025-04-14" } : {};
  }

  _wireMessages(provider, messages) {
    if (provider === "anthropic") {
      return messages.filter((m) => m.role !== "system").map((m) => {
        if (m.role === "tool") {
          return {
            role: "user",
            content: [{ type: "tool_result", tool_use_id: m.toolCallId, content: m.content }],
          };
        }
        if (m.role === "assistant" && m.providerReplay?.provider === "anthropic" && Array.isArray(m.providerReplay.content)) {
          return { role: "assistant", content: JSON.parse(JSON.stringify(m.providerReplay.content)) };
        }
        if (m.toolCalls?.length) {
          const content = [];
          if (m.content) content.push({ type: "text", text: m.content });
          for (const call of m.toolCalls) {
            content.push({ type: "tool_use", id: call.id, name: call.name, input: call.args ?? call.arguments ?? {} });
          }
          return { role: "assistant", content };
        }
        if (m.attachments?.length) {
          const content = m.content ? [{ type: "text", text: m.content }] : [];
          return {
            role: m.role === "assistant" ? "assistant" : "user",
            content: content.concat(this._anthropicAttachmentBlocks(m.attachments)),
          };
        }
        return { role: m.role === "assistant" ? "assistant" : "user", content: m.content };
      });
    }
    return messages.map((m) => {
      const out = { role: m.role, content: m.content };
      if (m.attachments?.length) {
        const parts = m.content ? [{ type: "text", text: m.content }] : [];
        out.content = parts.concat(m.attachments.map((a) => this._chatAttachmentPart(provider, a)));
      }
      if (m.name) out.name = m.name;
      if (m.toolCallId) out.tool_call_id = m.toolCallId;
      if (m.toolCalls?.length) {
        out.tool_calls = m.toolCalls.map((call) => ({
          id: call.id,
          type: "function",
          function: { name: call.name, arguments: JSON.stringify(call.args ?? call.arguments ?? {}) },
        }));
      }
      return out;
    });
  }

  _toolDefinitions(provider) {
    if (!this._tools.length) return undefined;
    if (provider === "anthropic") {
      return this._tools.map((tool) => ({
        name: tool.name,
        description: tool.description,
        input_schema: tool.getParametersSchema(),
      }));
    }
    return this._tools.map((tool) => {
      const parameters = tool.getParametersSchema();
      // strict function tools require an OpenAI-strict schema (exhaustive
      // `required`, `additionalProperties: false` at every object level) —
      // project like the native OCaml provider does. If no strict schema can
      // be produced, send the raw schema without strict instead of a request
      // the API will reject.
      let projected;
      try {
        projected = JsonSchema.projectOpenAIStrict(parameters)?.schema;
      } catch (_) {
        projected = undefined;
      }
      const usable = Boolean(projected) && typeof projected === "object" && projected.valid !== false;
      const fn = {
        name: tool.name,
        description: tool.description,
        parameters: usable ? projected : parameters,
      };
      if (usable) fn.strict = true;
      return { type: "function", function: fn };
    });
  }

  // Sends a request and hands the response to `read`. A lost connection, a
  // timeout, or a server that is busy or broken gets up to `retries` more tries.
  async _request(url, init, options, provider, read) {
    const timeoutMs = this._timeoutFor(provider, options);
    const retries = options.retries ?? DEFAULT_RETRIES;
    for (let sent = 1; ; sent++) {
      const controller = typeof AbortController !== "undefined" ? new AbortController() : null;
      const timer = controller && timeoutMs ? setTimeout(() => controller.abort(), timeoutMs) : undefined;
      let response;
      let failure;
      try {
        response = await fetch(url, { ...init, signal: controller?.signal });
        if (response.ok) return await read(response);
        failure = ProviderError.fromHttp(provider, response.status, await response.text());
      } catch (error) {
        failure = error;
      } finally {
        clearTimeout(timer);
      }
      const wait = sent <= retries ? this._waitBeforeRetry(sent, response) : undefined;
      if (wait === undefined) throw failure;
      await new Promise((resolve) => setTimeout(resolve, wait));
    }
  }

  // Milliseconds to wait, or undefined when another try is of no use.
  _waitBeforeRetry(sent, response) {
    const header = (name) => response?.headers?.get?.(name) ?? undefined;
    if (response && !response.ok) {
      const asked = header("x-should-retry");
      const status = response.status;
      const passes = status === 408 || status === 409 || status === 429 || status >= 500;
      if (asked === "false" || (asked !== "true" && !passes)) return undefined;
      const wait = Number.parseFloat(header("retry-after-ms")) || Number.parseFloat(header("retry-after")) * 1000;
      if (wait > 60000) return undefined;
      if (wait >= 0) return wait;
    }
    return Math.min(8000, 500 * 2 ** (sent - 1)) * (1 - 0.25 * Math.random());
  }

  async _fetchJson(url, init, options, provider) {
    return this._request(url, init, options, provider, async (response) => {
      const text = await response.text();
      try { return text ? JSON.parse(text) : {}; } catch (_) { return { raw: text }; }
    });
  }

  async _generateWithToolLoop(options = {}) {
    const maxIterations = options.maxToolIterations ?? options.maxIterations ?? DEFAULT_MAX_TOOL_ITERATIONS;
    let messages = this._messages.slice();
    let finalResult = null;
    let totalUsage = this._emptyUsage();

    for (let iteration = 1; iteration <= maxIterations; iteration++) {
      const result = await this._callProvider(messages, options);
      totalUsage = this._addUsage(totalUsage, result.usage || this._emptyUsage());
      result.usage = totalUsage;
      result.iterations = iteration;
      finalResult = result;

      if (!result.toolCalls?.length) {
        this._messages = messages.slice();
        return result;
      }

      messages = messages.concat([new Message("assistant", result.content || "", { toolCalls: result.toolCalls, providerReplay: result.providerReplay })]);
      for (const call of result.toolCalls) {
        const tool = this._tools.find((candidate) => candidate.name === call.name);
        let toolResult;
        if (!tool) {
          toolResult = { id: call.id, result: null, success: false, error: `Unknown tool: ${call.name}` };
        } else {
          toolResult = await tool.executeCall(
            { id: call.id, name: call.name, args: call.args },
            { model: result.model, provider: result.provider },
            options.toolTimeout,
          );
        }
        messages.push(Message.tool(JSON.stringify(toolResult), call.id, { success: toolResult.success }));
      }
    }

    throw new Error(`tool iteration limit exceeded after ${maxIterations} turns`);
  }

  async _callProvider(messages, options = {}) {
    const provider = this._detectProvider(options);
    if (provider === "anthropic") return this._callAnthropic(messages, options);
    return this._callOpenAICompatible(provider, messages, options);
  }

  async *_streamDirect(options = {}, onReplay) {
    const provider = this._detectProvider(options);
    if (provider === "anthropic") {
      yield* this._streamAnthropic(this._messages, options, onReplay);
    } else {
      yield* this._streamOpenAICompatible(provider, this._messages, options);
    }
  }

  // GPT-6 Sol/Luna and gpt-5.6 models apply a server-side reasoning default that /v1/chat/completions
  // rejects in combination with function tools ("Function tools with
  // reasoning_effort are not supported ... use /v1/responses or set
  // reasoning_effort to 'none'"). Earlier generations accept both.
  _openaiToolsRejectReasoning(model = "") {
    return model.startsWith("gpt-5.6") || model.startsWith("gpt-6-sol") || model.startsWith("gpt-6-luna");
  }

  // The gpt-5.x and o-series generations reject the legacy max_tokens parameter
  // on /v1/chat/completions; older chat models predate max_completion_tokens.
  _openaiMaxTokensParam(model = "") {
    return /^gpt-[56]|^chat-latest|^o\d/.test(model) ? "max_completion_tokens" : "max_tokens";
  }

  // The gpt-5 (5.0), gpt-5.5, gpt-5.6, gpt-6, and o-series generations accept only
  // default sampling: temperature, top_p, frequency_penalty, and
  // presence_penalty are all rejected with a 400 — on /v1/chat/completions
  // and /v1/responses alike. The 5.1–5.4 generations accept them.
  _openaiSamplingLocked(model = "") {
    return (
      /^o\d/.test(model) ||
      /^gpt-5($|-)/.test(model) ||
      model.startsWith("gpt-5.5") ||
      model.startsWith("gpt-5.6") || model.startsWith("gpt-6")
    );
  }

  _responsesInputItems(messages) {
    const items = [];
    for (const m of messages) {
      if (m.role === "tool") {
        items.push({
          type: "function_call_output",
          call_id: m.toolCallId,
          output: typeof m.content === "string" ? m.content : JSON.stringify(m.content),
        });
        continue;
      }
      if (m.role === "assistant" && m.toolCalls?.length) {
        if (m.content) items.push({ role: "assistant", content: m.content });
        for (const call of m.toolCalls) {
          items.push({
            type: "function_call",
            call_id: call.id,
            name: call.name,
            arguments: call.arguments || JSON.stringify(call.args ?? {}),
          });
        }
        continue;
      }
      if (m.attachments?.length) {
        const parts = m.content ? [{ type: "input_text", text: m.content }] : [];
        for (const attachment of m.attachments) {
          if (attachment.kind === "image") {
            parts.push(
              attachment.fileId
                ? { type: "input_image", file_id: attachment.fileId }
                : { type: "input_image", image_url: attachment.url || attachmentDataUri(attachment) },
            );
          } else if (attachment.fileId) {
            parts.push({ type: "input_file", file_id: attachment.fileId });
          } else if (attachment.url) {
            parts.push({ type: "input_file", file_url: attachment.url });
          } else {
            const part = { type: "input_file", file_data: attachmentDataUri(attachment) };
            if (attachment.filename) part.filename = attachment.filename;
            parts.push(part);
          }
        }
        items.push({ role: m.role, content: parts });
        continue;
      }
      items.push({ role: m.role, content: m.content });
    }
    return items;
  }

  // OpenAI-protocol /v1/responses caller, shared by OpenAI (function tools +
  // active reasoning for the gpt-5.6 family run here — the endpoint OpenAI's
  // own error message prescribes) and Meta (whose built-in web_search tool is
  // responses-only). Returns the same normalized result shape as
  // _callOpenAICompatible, so the tool loop can thread turns through it
  // transparently.
  async _callOpenAIResponses(messages, options, { provider = "openai", model, apiKey, baseUrl, reasoningEffort }) {
    const headers = { "Content-Type": "application/json", Authorization: `Bearer ${apiKey}` };
    const body = {
      model,
      input: this._responsesInputItems(messages),
      store: false,
      stream: false,
    };
    if (provider !== "openai" || !this._openaiSamplingLocked(model)) {
      const temperature = this._temperature(options);
      if (temperature !== undefined) body.temperature = temperature;
      const topP = options.topP ?? options.top_p;
      if (topP !== undefined) body.top_p = topP;
    }
    const maxTokens = options.maxTokens ?? options.max_tokens;
    if (maxTokens !== undefined) body.max_output_tokens = maxTokens;
    if (reasoningEffort) body.reasoning = { effort: reasoningEffort };
    const toolChoice = this._providerToolChoice(provider, options.toolChoice);
    if (toolChoice) {
      // /v1/responses uses a flat function reference, unlike chat/completions.
      body.tool_choice = toolChoice?.function?.name
        ? { type: "function", name: toolChoice.function.name }
        : toolChoice;
    }
    const toolDefs = this._toolDefinitions("openai");
    const tools = (toolDefs || []).map((tool) => ({
      type: "function",
      name: tool.function.name,
      description: tool.function.description,
      parameters: tool.function.parameters,
      strict: tool.function.strict,
    }));
    if (provider === "meta" && options.webSearch) tools.push({ type: "web_search" });
    if (tools.length) body.tools = tools;
    if (options.extra && typeof options.extra === "object") {
      const { response_format, ...extra } = options.extra;
      Object.assign(body, extra);
      if (response_format && !Object.prototype.hasOwnProperty.call(extra, "text")) {
        if (response_format.type === "json_schema") {
          const { name, description, schema, strict } = response_format.json_schema;
          const format = { type: "json_schema", name, schema, strict: strict ?? true };
          if (description !== undefined) format.description = description;
          body.text = { format };
        } else if (response_format.type === "json_object" || response_format.type === "text") {
          body.text = { format: { type: response_format.type } };
        }
      }
    }
    const json = await this._fetchJson(`${baseUrl}/responses`, {
      method: "POST",
      headers,
      body: encode_model_request(body),
    }, options, provider);
    const output = json.output || [];
    const parts = output
      .filter((item) => item.type === "message")
      .flatMap((item) => item.content || []);
    const content = parts.filter((c) => c.type === "output_text").map((c) => c.text || "").join("");
    const refusals = parts.filter((c) => c.type === "refusal" && typeof c.refusal === "string");
    const toolCalls = output
      .filter((item) => item.type === "function_call")
      .map((item) => ({
        id: item.call_id || item.id,
        name: item.name || "",
        args: this._parseJson(item.arguments || "{}"),
        arguments: item.arguments || "{}",
      }));
    const responsesUsage = json.usage || {};
    const usage = this._usageFromOpenAI({
      prompt_tokens: responsesUsage.input_tokens,
      completion_tokens: responsesUsage.output_tokens,
      total_tokens: responsesUsage.total_tokens,
      prompt_tokens_details: { cached_tokens: responsesUsage.input_tokens_details?.cached_tokens },
      completion_tokens_details: { reasoning_tokens: responsesUsage.output_tokens_details?.reasoning_tokens },
    }, provider);
    return {
      content,
      ...(refusals.length ? { refusal: refusals.map((c) => c.refusal).join("") } : {}),
      reasoningContent: "",
      usage,
      timing: {},
      cost: { estimatedUsd: 0, actualUsd: usage.costUsd || undefined },
      provider,
      model: json.model || model,
      cached: usage.cachedTokens > 0,
      iterations: 1,
      toolCalls,
      finishReason: toolCalls.length ? "tool_calls" : json.status === "completed" ? "stop" : json.status,
      raw: json,
    };
  }

  async _callOpenAICompatible(provider, messages, options = {}) {
    const model = this._resolvedModel(options, provider);
    const apiKey = this._apiKey(provider, options);
    if (!apiKey && provider !== "local") throw new Error(`Missing API key for ${provider}`);
    const baseUrl = this._baseUrl(provider, options);
    const reasoningEffort = this._providerReasoningEffort(provider, options.reasoning, model);
    const tools = this._toolDefinitions(provider);
    if (
      provider === "openai" &&
      tools?.length &&
      (model.startsWith("gpt-6.3-astra") || model.startsWith("gpt-6.2-astra") || model.startsWith("gpt-6.2-sol") || model.startsWith("gpt-6-astra") || model.startsWith("gpt-6.1-sol") || model.startsWith("gpt-6.1-terra") ||
        (reasoningEffort && reasoningEffort !== "none" && this._openaiToolsRejectReasoning(model)))
    ) {
      return this._callOpenAIResponses(messages, options, { model, apiKey, baseUrl, reasoningEffort });
    }
    if (provider === "meta" && options.webSearch) {
      // Web search is a built-in server-side tool on the Meta Model API,
      // available only on /v1/responses.
      return this._callOpenAIResponses(messages, options, { provider, model, apiKey, baseUrl, reasoningEffort });
    }
    const headers = { "Content-Type": "application/json" };
    if (apiKey) headers.Authorization = `Bearer ${apiKey}`;
    if (provider === "openrouter") {
      if (options.httpReferer) headers["HTTP-Referer"] = options.httpReferer;
      if (options.title) headers["X-Title"] = options.title;
    }
    const allowSampling = provider !== "openai" || !this._openaiSamplingLocked(model);
    const body = {
      model,
      messages: this._wireMessages(provider, messages),
      temperature: allowSampling ? this._temperature(options) : undefined,
      top_p: allowSampling ? options.topP ?? options.top_p : undefined,
      // Muse Spark does not support stop sequences (400) — dropped for meta.
      stop: provider === "meta" ? undefined : options.stop,
      frequency_penalty: allowSampling ? options.frequencyPenalty ?? options.frequency_penalty : undefined,
      presence_penalty: allowSampling ? options.presencePenalty ?? options.presence_penalty : undefined,
      stream: false,
    };
    const maxTokens = options.maxTokens ?? options.max_tokens;
    if (maxTokens !== undefined) {
      body[this._maxTokensParam(provider, model)] = maxTokens;
    }
    if (reasoningEffort) body.reasoning_effort = reasoningEffort;
    if (provider === "openai" && tools?.length && !reasoningEffort && this._openaiToolsRejectReasoning(model)) {
      // Neutralize the server-side reasoning default so function tools keep
      // working out of the box (OpenAI's documented remedy).
      body.reasoning_effort = "none";
    }
    if (provider === "xai" && options.webSearch) {
      body.search_parameters = options.searchParameters || options.search_parameters || {};
    }
    if (tools?.length) body.tools = tools;
    const toolChoice = this._providerToolChoice(provider, options.toolChoice);
    if (toolChoice) body.tool_choice = toolChoice;
    if (options.extra && typeof options.extra === "object") Object.assign(body, options.extra);
    const json = await this._fetchJson(`${baseUrl}/chat/completions`, {
      method: "POST",
      headers,
      body: encode_model_request(body),
    }, options, provider);
    const choice = json.choices?.[0] || {};
    const message = choice.message || {};
    const usage = this._usageFromOpenAI(json.usage || {}, provider);
    const toolCalls = (message.tool_calls || []).map((call) => ({
      id: call.id,
      name: call.function?.name || "",
      args: this._parseJson(call.function?.arguments || "{}"),
      arguments: call.function?.arguments || "{}",
    }));
    return {
      content: message.content || "",
      reasoningContent: message.reasoning_content || "",
      usage,
      timing: {},
      cost: { estimatedUsd: 0, actualUsd: usage.costUsd || undefined },
      provider,
      model: json.model || model,
      cached: usage.cachedTokens > 0,
      iterations: 1,
      toolCalls,
      finishReason: choice.finish_reason,
      raw: json,
    };
  }

  // TODO: Responses streaming is not supported here. Route Astra/6.1 Sol
  // streaming tool calls through Responses once that streaming adapter exists.
  async *_streamOpenAICompatible(provider, messages, options = {}) {
    const model = this._resolvedModel(options, provider);
    const apiKey = this._apiKey(provider, options);
    if (!apiKey && provider !== "local") throw new Error(`Missing API key for ${provider}`);
    const baseUrl = this._baseUrl(provider, options);
    const headers = { "Content-Type": "application/json" };
    if (apiKey) headers.Authorization = `Bearer ${apiKey}`;
    const allowSampling = provider !== "openai" || !this._openaiSamplingLocked(model);
    const body = {
      model,
      messages: this._wireMessages(provider, messages),
      temperature: allowSampling ? this._temperature(options) : undefined,
      top_p: allowSampling ? options.topP ?? options.top_p : undefined,
      // Muse Spark does not support stop sequences (400) — dropped for meta.
      stop: provider === "meta" ? undefined : options.stop,
      frequency_penalty: allowSampling ? options.frequencyPenalty ?? options.frequency_penalty : undefined,
      presence_penalty: allowSampling ? options.presencePenalty ?? options.presence_penalty : undefined,
      stream: true,
    };
    const streamMaxTokens = options.maxTokens ?? options.max_tokens;
    if (streamMaxTokens !== undefined) {
      body[this._maxTokensParam(provider, model)] = streamMaxTokens;
    }
    const reasoningEffort = this._providerReasoningEffort(provider, options.reasoning, model);
    if (reasoningEffort) body.reasoning_effort = reasoningEffort;
    if (provider === "xai" && options.webSearch) {
      body.search_parameters = options.searchParameters || options.search_parameters || {};
    }
    if (options.extra && typeof options.extra === "object") Object.assign(body, options.extra);
    const response = await this._request(`${baseUrl}/chat/completions`, {
      method: "POST",
      headers,
      body: encode_model_request(body),
    }, options, provider, (answer) => answer);
    yield* this._parseSse(response, (json) => {
      const choice = json.choices?.[0];
      return choice?.delta?.content || "";
    });
  }

  async _callAnthropic(messages, options = {}) {
    const model = this._resolvedModel(options, "anthropic");
    const apiKey = this._apiKey("anthropic", options);
    if (!apiKey) throw new Error("Missing API key for anthropic");
    const system = messages.filter((m) => m.role === "system").map((m) => m.content).join("\n\n") || undefined;
    const allowSampling = this._anthropicAllowsSampling(model);
    const body = {
      model,
      messages: this._wireMessages("anthropic", messages),
      max_tokens: options.maxTokens ?? options.max_tokens ?? 4096,
      temperature: allowSampling ? this._temperature(options) : undefined,
      top_p: allowSampling ? options.topP ?? options.top_p : undefined,
      stop_sequences: options.stop,
      system,
    };
    const thinking = this._anthropicThinking(model, options.reasoning, options);
    if (thinking) body.thinking = thinking;
    const effort = this._anthropicEffort(model, options.reasoning);
    if (effort) body.output_config = { effort };
    const tools = this._toolDefinitions("anthropic");
    if (tools?.length) body.tools = tools;
    if (options.extra && typeof options.extra === "object") Object.assign(body, options.extra);
    const json = await this._fetchJson(`${this._baseUrl("anthropic", options)}/messages`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-api-key": apiKey,
        "anthropic-version": options.anthropicVersion || "2023-06-01",
        ...this._anthropicBetaHeaders(messages),
      },
      body: encode_model_request(body),
    }, options, "anthropic");
    const blocks = json.content || [];
    const text = blocks.filter((block) => block.type === "text").map((block) => block.text || "").join("");
    const toolCalls = blocks.filter((block) => block.type === "tool_use").map((block) => ({
      id: block.id,
      name: block.name,
      args: block.input || {},
      arguments: JSON.stringify(block.input || {}),
    }));
    const usage = this._usageFromAnthropic(json.usage || {});
    return {
      content: text,
      reasoningContent: blocks.filter((block) => block.type === "thinking").map((block) => block.thinking || "").join(""),
      usage,
      timing: {},
      cost: { estimatedUsd: 0 },
      provider: "anthropic",
      model: json.model || model,
      cached: usage.cachedTokens > 0,
      iterations: 1,
      toolCalls,
      finishReason: json.stop_reason,
      raw: json,
      ...(blocks.some((block) => block.type === "thinking" || block.type === "redacted_thinking")
        ? { providerReplay: { provider: "anthropic", model: json.model || model, content: JSON.parse(JSON.stringify(blocks)) } }
        : {}),
    };
  }

  async *_streamAnthropic(messages, options = {}, onReplay) {
    const model = this._resolvedModel(options, "anthropic");
    const apiKey = this._apiKey("anthropic", options);
    if (!apiKey) throw new Error("Missing API key for anthropic");
    const system = messages.filter((m) => m.role === "system").map((m) => m.content).join("\n\n") || undefined;
    const allowSampling = this._anthropicAllowsSampling(model);
    const body = {
      model,
      messages: this._wireMessages("anthropic", messages),
      max_tokens: options.maxTokens ?? options.max_tokens ?? 4096,
      temperature: allowSampling ? this._temperature(options) : undefined,
      top_p: allowSampling ? options.topP ?? options.top_p : undefined,
      stop_sequences: options.stop,
      system,
      stream: true,
    };
    const thinking = this._anthropicThinking(model, options.reasoning, options);
    if (thinking) body.thinking = thinking;
    const effort = this._anthropicEffort(model, options.reasoning);
    if (effort) body.output_config = { effort };
    if (options.extra && typeof options.extra === "object") Object.assign(body, options.extra);
    const response = await this._request(`${this._baseUrl("anthropic", options)}/messages`, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "x-api-key": apiKey,
        "anthropic-version": options.anthropicVersion || "2023-06-01",
        ...this._anthropicBetaHeaders(messages),
      },
      body: encode_model_request(body),
    }, options, "anthropic", (answer) => answer);
    const blocks = [];
    const inputFragments = new Map();
    let responseModel = model;
    yield* this._parseSse(response, (json) => {
      if (json.type === "message_start") responseModel = json.message?.model || model;
      if (json.type === "content_block_start") {
        blocks[json.index] = JSON.parse(JSON.stringify(json.content_block));
      }
      if (json.type === "content_block_delta") {
        const block = blocks[json.index];
        const delta = json.delta;
        if (block && delta?.type === "text_delta") block.text = (block.text || "") + (delta.text || "");
        if (block && delta?.type === "thinking_delta") block.thinking = (block.thinking || "") + (delta.thinking || "");
        if (block && delta?.type === "signature_delta") block.signature = (block.signature || "") + (delta.signature || "");
        if (block && delta?.type === "input_json_delta") {
          inputFragments.set(json.index, (inputFragments.get(json.index) || "") + (delta.partial_json || ""));
        }
        if (delta?.type === "text_delta") return delta.text || "";
      }
      return "";
    });
    for (const [index, fragments] of inputFragments) blocks[index].input = JSON.parse(fragments);
    if (onReplay && blocks.some((block) => block.type === "thinking" || block.type === "redacted_thinking")) {
      onReplay({ provider: "anthropic", model: responseModel, content: blocks });
    }
  }

  async *_parseSse(response, selectText) {
    if (!response.body) return;
    const reader = response.body.getReader();
    const decoder = new TextDecoder();
    let buffer = "";
    let finished = false;
    try {
      while (true) {
        const { value, done } = await reader.read();
        if (done) {
          finished = true;
          break;
        }
        buffer += decoder.decode(value, { stream: true });
        let boundary;
        while ((boundary = buffer.indexOf("\n\n")) >= 0) {
          const event = buffer.slice(0, boundary);
          buffer = buffer.slice(boundary + 2);
          for (const line of event.split(/\r?\n/)) {
            if (!line.startsWith("data:")) continue;
            const data = line.slice(5).trim();
            if (!data || data === "[DONE]") continue;
            let text;
            try {
              text = selectText(JSON.parse(data));
            } catch (_) {
              // Ignore malformed provider stream frames instead of killing the iterator.
            }
            if (text) yield text;
          }
        }
      }
    } finally {
      if (!finished) await reader.cancel().catch(() => {});
      reader.releaseLock();
    }
  }

  async _generateFake(options = {}) {
    this._syncStateFromMessages();
    const response = JSON.parse(js_chat_generate(this._state, JSON.stringify(options || {})));
    if (!response.ok) throw new Error(response.error || "generation failed");
    this._state = response.state;
    this._lastResult = this._normalizeResult(response.result);
    this._messages.push(Message.assistant(this._lastResult.content));
    return this._lastResult;
  }

  _normalizeResult(result) {
    const usage = result.usage || {};
    return {
      content: result.content || "",
      reasoningContent: result.reasoning_content || result.reasoningContent || "",
      usage: {
        inputTokens: usage.input_tokens ?? usage.inputTokens ?? 0,
        outputTokens: usage.output_tokens ?? usage.outputTokens ?? 0,
        reasoningTokens: usage.reasoning_tokens ?? usage.reasoningTokens ?? 0,
        cachedTokens: usage.cached_tokens ?? usage.cachedTokens ?? 0,
        cacheWriteTokens: usage.cache_write_tokens ?? usage.cacheWriteTokens ?? 0,
        totalTokens: usage.total_tokens ?? usage.totalTokens ?? 0,
        costUsd: usage.actual_cost_usd ?? usage.costUsd ?? 0,
      },
      timing: {
        latencyMs: result.timing?.latency_ms ?? result.timing?.latencyMs ?? 0,
        timeToFirstTokenMs: result.timing?.time_to_first_token_ms ?? result.timing?.timeToFirstTokenMs,
      },
      cost: {
        estimatedUsd: result.cost?.estimated_usd ?? result.cost?.estimatedUsd ?? 0,
        actualUsd: result.cost?.actual_usd ?? result.cost?.actualUsd,
      },
      provider: result.provider || "openai",
      model: result.model || this._model,
      cached: !!result.cached,
      iterations: result.iterations || 1,
      toolCalls: result.tool_calls || result.toolCalls || [],
      finishReason: result.finish_reason || result.finishReason,
      raw: result.raw,
    };
  }

  _emptyUsage() {
    return { inputTokens: 0, outputTokens: 0, reasoningTokens: 0, cachedTokens: 0, cacheWriteTokens: 0, totalTokens: 0, costUsd: 0 };
  }

  _addUsage(left, right) {
    return {
      inputTokens: (left.inputTokens || 0) + (right.inputTokens || 0),
      outputTokens: (left.outputTokens || 0) + (right.outputTokens || 0),
      reasoningTokens: (left.reasoningTokens || 0) + (right.reasoningTokens || 0),
      cachedTokens: (left.cachedTokens || 0) + (right.cachedTokens || 0),
      cacheWriteTokens: (left.cacheWriteTokens || 0) + (right.cacheWriteTokens || 0),
      totalTokens: (left.totalTokens || 0) + (right.totalTokens || 0),
      costUsd: (left.costUsd || 0) + (right.costUsd || 0),
    };
  }

  _usageFromOpenAI(usage, provider) {
    const promptDetails = usage.prompt_tokens_details || {};
    const completionDetails = usage.completion_tokens_details || {};
    const costUsd =
      provider === "openrouter" && typeof usage.cost === "number"
        ? usage.cost * 0.000001
        : typeof usage.cost_in_usd_ticks === "number"
          ? usage.cost_in_usd_ticks / 10000000000
          : 0;
    return {
      inputTokens: usage.prompt_tokens || 0,
      outputTokens: usage.completion_tokens || 0,
      reasoningTokens: completionDetails.reasoning_tokens || 0,
      cachedTokens: promptDetails.cached_tokens || 0,
      cacheWriteTokens: promptDetails.cache_write_tokens || 0,
      totalTokens: usage.total_tokens || ((usage.prompt_tokens || 0) + (usage.completion_tokens || 0)),
      costUsd,
    };
  }

  _usageFromAnthropic(usage) {
    const input = usage.input_tokens || 0;
    const output = usage.output_tokens || 0;
    return {
      inputTokens: input,
      outputTokens: output,
      reasoningTokens: 0,
      cachedTokens: usage.cache_read_input_tokens || 0,
      cacheWriteTokens: usage.cache_creation_input_tokens || 0,
      totalTokens: input + output,
      costUsd: 0,
    };
  }

  _parseJson(text) {
    try { return JSON.parse(text); } catch (_) { return {}; }
  }
}
|}]
[@@mel.as "Chat"]

let gen_text : js_function =
  [%mel.raw
    {|
async function genText(prompt, options = {}) {
  const chat = new Chat(options || {});
  if (options && options.system) {
    chat.system(options.system);
  }
  chat.user(prompt);
  return chat.generate(options || {});
}
|}]
[@@mel.as "genText"]

let gen_stream : js_function =
  [%mel.raw
    {|
async function* genStream(prompt, options = {}) {
  const chat = new Chat(options || {});
  if (options && options.system) {
    chat.system(options.system);
  }
  chat.user(prompt);
  yield* chat.stream(options || {});
}
|}]
[@@mel.as "genStream"]

let gen_stream_accumulate : js_function =
  [%mel.raw
    {|
async function genStreamAccumulate(prompt, options = {}) {
  const chat = new Chat(options || {});
  if (options && options.system) {
    chat.system(options.system);
  }
  chat.user(prompt);
  return chat.streamAccumulate(options || {});
}
|}]
[@@mel.as "genStreamAccumulate"]

let gen_data : js_function =
  [%mel.raw
    {|
async function genData(prompt, schema, options = {}) {
  const chat = new Chat(options || {});
  if (options && options.system) {
    chat.system(options.system);
  }
  chat.user(prompt);
  return chat.generateData(schema, options || {});
}
|}]
[@@mel.as "genData"]

(* Tools can arrive as Tool instances, executable definitions, or plain
   definitions (optionally in wire format, { type: "function", function }).
   Definition-only tools cannot be executed locally — they still reach the
   wire so the caller can run the returned tool calls. *)
let tool_like_list : js_function =
  [%mel.raw
    {|
function toolLikeList(tools) {
  return (tools || []).map((tool) => {
    if (tool instanceof Tool) return tool;
    if (typeof tool?.execute === "function") return createTool(tool);
    const fn = tool?.function ?? tool ?? {};
    return {
      name: fn.name || tool?.name || "tool",
      description: fn.description ?? tool?.description ?? "",
      getParametersSchema: () =>
        fn.parameters ?? tool?.parameters ?? { type: "object", properties: {}, required: [], additionalProperties: false },
    };
  });
}
|}]
[@@mel.as "toolLikeList"]

let make_provider_client_class : js_function =
  [%mel.raw
    {|
function makeProviderClientClass(provider) {
  return class ProviderClient {
    constructor(config = {}) {
      this.provider = provider;
      this.config = config || {};
    }

    _chat(model) {
      return new Chat({
        ...this.config,
        model: model || this.config.model,
        apiKey: this.config.apiKey,
        baseUrl: this.config.baseUrl,
        defaults: { ...(this.config.defaults || {}), provider },
      });
    }

    getRequestOptions() {
      return {
        ...this.config,
        apiKey: this.config.apiKey || providerApiKey(provider, this.config),
        baseUrl: this.config.baseUrl || providerBaseUrl(provider, this.config),
        timeout: this.config.timeout ?? DEFAULT_TIMEOUT,
      };
    }

    getChatOptions(overrides = {}) {
      const defaults = {
        ...this.getRequestOptions(),
        model: overrides.model || this.config.defaultModel || this.config.model || (
          provider === "anthropic" ? "claude-sonnet-4-6" :
          provider === "xai" ? "grok-4" :
          provider === "meta" ? "muse-spark-1.2" :
          provider === "openrouter" ? "openai/gpt-4o" :
          "gpt-4o"
        ),
      };
      return { ...defaults, ...overrides };
    }

    getEmbeddingOptions(overrides = {}) {
      return {
        ...this.getRequestOptions(),
        model: overrides.model || this.config.defaultEmbeddingModel || "text-embedding-3-small",
        ...overrides,
      };
    }

    getImageOptions(overrides = {}) {
      return {
        ...this.getRequestOptions(),
        model: overrides.model || this.config.defaultImageModel,
        ...overrides,
      };
    }

    getVideoOptions(overrides = {}) {
      return {
        ...this.getRequestOptions(),
        model: overrides.model || this.config.defaultVideoModel || "grok-imagine-video",
        ...overrides,
      };
    }

    // Tools can arrive as Tool instances, executable definitions, or plain
    // definitions (optionally in wire format, { type: "function", function }).
    // Definition-only tools cannot be executed locally — they still need to
    // reach the wire so the caller can run the returned tool calls.
    _toolLikeList(tools) {
      return toolLikeList(tools);
    }

    async chat(messages, options = {}) {
      const chat = this._chat(options.model || this.config.defaultModel);
      chat.addMessages((messages || []).map((message) => message instanceof Message ? message : Message.fromJSON(message)));
      const tools = options.tools || options.requestOptions?.tools;
      if (tools) {
        const list = this._toolLikeList(tools);
        chat.addTools(list);
        if (!list.every((tool) => typeof tool.execute === "function")) {
          // Definition-only tools: single request, the caller owns execution.
          return chat._callProvider(chat._messages, { ...this.getChatOptions(options), provider });
        }
      }
      return chat.generateWithResult({ ...this.getChatOptions(options), provider });
    }

    async chatSimple(messages, options = {}) {
      const result = await this.chat(messages, options);
      return result.content;
    }

    async chatWithTools(messages, tools, options = {}) {
      // Single request that returns tool calls to the caller instead of
      // running the executing tool loop — the 0.11.x contract.
      const chat = this._chat(options.model || this.config.defaultModel);
      chat.addMessages((messages || []).map((message) => message instanceof Message ? message : Message.fromJSON(message)));
      chat.addTools(this._toolLikeList(tools));
      const result = await chat._callProvider(chat._messages, { ...this.getChatOptions(options), provider });
      return result.toolCalls?.length
        ? { type: "tool_calls", toolCalls: result.toolCalls, usage: result.usage }
        : { type: "content", content: result.content, usage: result.usage };
    }

    async chatStructured(messages, schema, options = {}) {
      if (provider === "anthropic") {
        // Anthropic has no response_format — structured output uses a forced
        // tool whose input is the schema (the 0.11.x contract, same as
        // Chat.generateData).
        const name = schema?.name || "response";
        const jsonSchema = Schema.toJSON(schema?.schema ?? schema);
        const chat = this._chat(options.model || this.config.defaultModel);
        chat.addMessages((messages || []).map((message) => message instanceof Message ? message : Message.fromJSON(message)));
        const chatOptions = this.getChatOptions(options);
        const result = await chat._callProvider(chat._messages, {
          ...chatOptions,
          provider,
          extra: {
            ...(chatOptions.extra || {}),
            tools: [{ name, description: "Return the structured response.", input_schema: jsonSchema }],
            tool_choice: { type: "tool", name },
          },
        });
        const call = (result.toolCalls || []).find((candidate) => candidate.name === name) || (result.toolCalls || [])[0];
        if (!call) throw new Error("chatStructured: the model returned no structured response");
        return call.args;
      }
      return openAICompatibleChatStructured(provider, messages, schema, this.getChatOptions(options));
    }

    async chatWithWebSearch(messages, options = {}) {
      // Meta runs web search as a built-in responses-only tool; xAI takes
      // search_parameters on chat/completions.
      if (provider === "meta") return this.chat(messages, { ...options, webSearch: true });
      return this.chat(messages, { ...options, extra: { ...(options.extra || {}), search_parameters: options.searchParameters || options.search_parameters || {} } });
    }

    async message(messages, options = {}) {
      return this.chat(messages, options);
    }

    async messageSimple(messages, options = {}) {
      return this.chatSimple(messages, options);
    }

    async messageWithTools(messages, tools, options = {}) {
      return this.chatWithTools(messages, tools, options);
    }

    async messageStructured(messages, schema, options = {}) {
      return this.chatStructured(messages, schema, options);
    }

    stream(messages, options = {}) {
      return openAICompatibleStream(provider, messages, this.getChatOptions(options));
    }

    streamContent(messages, options = {}) {
      return this.stream(messages, options);
    }

    async streamAccumulate(messages, options = {}, onChunk) {
      return openAICompatibleStreamAccumulate(provider, messages, this.getChatOptions(options), onChunk);
    }

    streamReadable(messages, options = {}) {
      return streamReadableFromAsyncIterable(this.streamContent(messages, options));
    }

    async listModels(options = {}) {
      return providerListModels(provider, { ...this.getRequestOptions(), ...options });
    }

    async listAllModels(options = {}) {
      return this.listModels(options);
    }

    async listModelIds(options = {}) {
      return providerListModelIds(provider, { ...this.getRequestOptions(), ...options });
    }

    async listLanguageModels(options = {}) {
      return this.listModels(options);
    }

    async listImageGenerationModels(options = {}) {
      return this.listModels(options);
    }

    async getModel(modelId, options = {}) {
      return providerGetModel(provider, modelId, { ...this.getRequestOptions(), ...options });
    }

    async getLanguageModel(modelId, options = {}) {
      return this.getModel(modelId, options);
    }

    async getImageGenerationModel(modelId, options = {}) {
      return this.getModel(modelId, options);
    }

    async getLanguageModelList(options = {}) {
      const json = await this.listModels(options);
      return Array.isArray(json?.data) ? json.data : Array.isArray(json?.models) ? json.models : [];
    }

    async getImageGenerationModelList(options = {}) {
      return this.getLanguageModelList(options);
    }

    async modelExists(modelId, options = {}) {
      return providerModelExists(provider, modelId, { ...this.getRequestOptions(), ...options });
    }

    async embed(input, options = {}) {
      return providerEmbed(provider, input, { ...this.getEmbeddingOptions(options), ...options });
    }

    async embedOne(input, options = {}) {
      return providerEmbedOne(provider, input, { ...this.getEmbeddingOptions(options), ...options });
    }

    async embedMany(inputs, options = {}) {
      return providerEmbedMany(provider, inputs, { ...this.getEmbeddingOptions(options), ...options });
    }

    cosineSimilarity(left, right) {
      return cosineSimilarity(left, right);
    }

    findSimilar(query, corpus, options = {}) {
      return findSimilar(query, corpus, options);
    }

    async generateImage(prompt, options = {}) {
      return providerGenerateImage(provider, prompt, { ...this.getImageOptions(options), ...options });
    }

    async generateImageUrl(prompt, options = {}) {
      return providerGenerateImageUrl(provider, prompt, { ...this.getImageOptions(options), ...options });
    }

    async generateImageBase64(prompt, options = {}) {
      return providerGenerateImageBase64(provider, prompt, { ...this.getImageOptions(options), ...options });
    }

    async generateImages(prompt, count, options = {}) {
      return providerGenerateImages(provider, prompt, count, { ...this.getImageOptions(options), ...options });
    }

    async generateImageWithPrompt(prompt, options = {}) {
      return this.generateImage(prompt, options);
    }

    async editImage(image, prompt, options = {}) {
      return providerRequest(provider, "/images/edits", {
        ...this.getImageOptions(options),
        json: {
          image,
          prompt,
          aspect_ratio: options.aspectRatio || options.aspect_ratio,
          resolution: options.resolution,
          ...options.requestOptions,
        },
      });
    }

    async editImageUrl(image, prompt, options = {}) {
      const json = await this.editImage(image, prompt, options);
      return json?.data?.[0]?.url || "";
    }

    async editImageBase64(image, prompt, options = {}) {
      const json = await this.editImage(image, prompt, options);
      return json?.data?.[0]?.b64_json || "";
    }

    async editMultipleImages(images, prompt, options = {}) {
      return this.editImage(images, prompt, options);
    }

    async startVideoGeneration(prompt, options = {}) {
      return providerStartVideoGeneration(provider, prompt, { ...this.getVideoOptions(options), ...options });
    }

    async getVideoStatus(id, options = {}) {
      return providerGetVideoStatus(provider, id, { ...this.getRequestOptions(), ...options });
    }

    async generateVideo(prompt, options = {}, pollingOptions = {}) {
      return providerGenerateVideo(provider, prompt, { ...this.getVideoOptions(options), ...options }, pollingOptions);
    }

    async generateVideoUrl(prompt, options = {}, pollingOptions = {}) {
      return providerGenerateVideoUrl(provider, prompt, { ...this.getVideoOptions(options), ...options }, pollingOptions);
    }

    async generateVideoFromImage(image, prompt, options = {}, pollingOptions = {}) {
      return this.generateVideo(prompt, { ...options, image }, pollingOptions);
    }

    async editVideo(video, prompt, options = {}) {
      return providerRequest(provider, "/video/edits", {
        ...this.getVideoOptions(options),
        json: {
          video,
          prompt,
          duration: options.duration,
          aspect_ratio: options.aspectRatio || options.aspect_ratio,
          resolution: options.resolution,
          ...options.requestOptions,
        },
      });
    }
  };
}
|}]
[@@mel.as "makeProviderClientClass"]

let openai_client : js_function =
  [%mel.raw {| makeProviderClientClass("openai") |}]
[@@mel.as "OpenAIClient"]

let anthropic_client : js_function =
  [%mel.raw {| makeProviderClientClass("anthropic") |}]
[@@mel.as "AnthropicClient"]

let xai_client : js_function = [%mel.raw {| makeProviderClientClass("xai") |}]
[@@mel.as "XAIClient"]

let meta_client : js_function = [%mel.raw {| makeProviderClientClass("meta") |}]
[@@mel.as "MetaClient"]

let local_client : js_function =
  [%mel.raw {| makeProviderClientClass("local") |}]
[@@mel.as "LocalClient"]

let openrouter_client : js_function =
  [%mel.raw {| makeProviderClientClass("openrouter") |}]
[@@mel.as "OpenRouterClient"]

let create_provider_client : js_function =
  [%mel.raw
    {|
function createProviderClient(provider, config = {}) {
  if (provider === "openai") return new OpenAIClient(config);
  if (provider === "anthropic") return new AnthropicClient(config);
  if (provider === "xai") return new XAIClient(config);
  if (provider === "meta") return new MetaClient(config);
  if (provider === "local") return new LocalClient(config);
  if (provider === "openrouter") return new OpenRouterClient(config);
  const Client = makeProviderClientClass(provider);
  return new Client(config);
}
|}]
[@@mel.as "createProviderClient"]

let create_openai_client : js_function =
  [%mel.raw
    {| function createOpenAIClient(config = {}) { return createProviderClient("openai", config); } |}]
[@@mel.as "createOpenAIClient"]

let create_anthropic_client : js_function =
  [%mel.raw
    {| function createAnthropicClient(config = {}) { return createProviderClient("anthropic", config); } |}]
[@@mel.as "createAnthropicClient"]

let create_xai_client : js_function =
  [%mel.raw
    {| function createXAIClient(config = {}) { return createProviderClient("xai", config); } |}]
[@@mel.as "createXAIClient"]

let create_meta_client : js_function =
  [%mel.raw
    {| function createMetaClient(config = {}) { return createProviderClient("meta", config); } |}]
[@@mel.as "createMetaClient"]

let create_local_client : js_function =
  [%mel.raw
    {| function createLocalClient(config = {}) { return createProviderClient("local", config); } |}]
[@@mel.as "createLocalClient"]

let create_openrouter_client : js_function =
  [%mel.raw
    {| function createOpenRouterClient(config = {}) { return createProviderClient("openrouter", config); } |}]
[@@mel.as "createOpenRouterClient"]

let openai_namespace : js_value =
  [%mel.raw
    {|
Object.freeze({
  Client: OpenAIClient,
  create: createOpenAIClient,
  createClient: createOpenAIClient,
  chat: (messages, options = {}) => openAICompatibleChat("openai", messages, options),
  chatSimple: (messages, options = {}) => openAICompatibleChatSimple("openai", messages, options),
  chatStructured: (messages, schema, options = {}) => openAICompatibleChatStructured("openai", messages, schema, options),
  chatWithTools: (messages, tools, options = {}) => createOpenAIClient(options).chatWithTools(messages, tools, options),
  chatStream: (messages, options = {}) => openAICompatibleStream("openai", messages, options),
  chatStreamContent: (messages, options = {}) => openAICompatibleStream("openai", messages, options),
  chatStreamAccumulate: (messages, options = {}, onChunk) => openAICompatibleStreamAccumulate("openai", messages, options, onChunk),
  chatStreamReadable: (messages, options = {}) => streamReadableFromAsyncIterable(openAICompatibleStream("openai", messages, options)),
  streamWithAccumulator: (stream) => stream,
  parseSSEStream: async function* (response, selectText = (json) => json?.choices?.[0]?.delta?.content || "") {
    yield* new Chat({ model: "gpt-4o" })._parseSse(response, selectText);
  },
  createAccumulator: () => ({ content: "", toolCalls: [] }),
  updateAccumulator: (acc, delta) => Object.assign(acc, { content: (acc.content || "") + (delta?.content || ""), last: delta }),
  accumulatorToToolCalls: (acc) => acc.toolCalls || [],
  embed: (input, options = {}) => providerEmbed("openai", input, options),
  embedOne: (input, options = {}) => providerEmbedOne("openai", input, options),
  embedMany: (inputs, options = {}) => providerEmbedMany("openai", inputs, options),
  cosineSimilarity,
  findSimilar,
  generateImage: (prompt, options = {}) => providerGenerateImage("openai", prompt, options),
  generateImageUrl: (prompt, options = {}) => providerGenerateImageUrl("openai", prompt, options),
  generateImageBase64: (prompt, options = {}) => providerGenerateImageBase64("openai", prompt, options),
  generateImages: (prompt, count, options = {}) => providerGenerateImages("openai", prompt, count, options),
  generateImageWithPrompt: (prompt, options = {}) => providerGenerateImage("openai", prompt, options),
  listModels: (options = {}) => providerListModels("openai", options),
  listModelIds: (options = {}) => providerListModelIds("openai", options),
  getModel: (modelId, options = {}) => providerGetModel("openai", modelId, options),
  modelExists: (modelId, options = {}) => providerModelExists("openai", modelId, options),
  requestRaw: (path, options = {}) => providerRequestRaw("openai", path, options),
  request: (path, options = {}) => providerRequest("openai", path, options),
  requestGet: (path, options = {}) => providerRequestGet("openai", path, options),
  createResponse: (messages, options = {}) => providerCreateResponse("openai", messages, options),
  responseStructured: (messages, schema, options = {}) => providerResponseStructured("openai", messages, schema, options),
  uploadFile: (file, options = {}) => providerUploadFile("openai", file, options),
  listFiles: (options = {}) => providerListFiles("openai", options),
  getFile: (fileId, options = {}) => providerGetFile("openai", fileId, options),
  deleteFile: (fileId, options = {}) => providerDeleteFile("openai", fileId, options),
  makeOpenAIStrict,
  needsOpenAIStrictTransform,
  BASE_URL: "https://api.openai.com/v1",
  // Literal on purpose: the module-level DEFAULT_TIMEOUT const is emitted after
  // this block runs, so referencing it here freezes `undefined` into the namespace.
  DEFAULT_TIMEOUT: 120000,
})
|}]
[@@mel.as "OpenAI"]

let anthropic_namespace : js_value =
  [%mel.raw
    {|
Object.freeze({
  Client: AnthropicClient,
  create: createAnthropicClient,
  createClient: createAnthropicClient,
  createMessage: (messages, options = {}) => createAnthropicClient(options).message(messages, options),
  messageSimple: (messages, options = {}) => createAnthropicClient(options).messageSimple(messages, options),
  messageStructured: (messages, schema, options = {}) => createAnthropicClient(options).messageStructured(messages, schema, options),
  messageWithTools: (messages, tools, options = {}) => createAnthropicClient(options).messageWithTools(messages, tools, options),
  messageStream: (messages, options = {}) => openAICompatibleStream("anthropic", messages, options),
  messageStreamContent: (messages, options = {}) => openAICompatibleStream("anthropic", messages, options),
  messageStreamAccumulate: (messages, options = {}, onDelta) => openAICompatibleStreamAccumulate("anthropic", messages, options, onDelta),
  messageStreamReadable: (messages, options = {}) => streamReadableFromAsyncIterable(openAICompatibleStream("anthropic", messages, options)),
  extractText: (response) => Array.isArray(response?.content) ? response.content.filter((block) => block.type === "text").map((block) => block.text || "").join("") : "",
  extractToolUses: (response) => Array.isArray(response?.content) ? response.content.filter((block) => block.type === "tool_use") : [],
  uploadFile: (file, options = {}) => providerUploadFile("anthropic", file, options),
  listFiles: (options = {}) => providerListFiles("anthropic", options),
  getFile: (fileId, options = {}) => providerGetFile("anthropic", fileId, options),
  deleteFile: (fileId, options = {}) => providerDeleteFile("anthropic", fileId, options),
  listModels: (options = {}) => providerListModels("anthropic", options),
  listAllModels: (options = {}) => providerListModels("anthropic", options),
  listModelIds: (options = {}) => providerListModelIds("anthropic", options),
  getModel: (modelId, options = {}) => providerGetModel("anthropic", modelId, options),
  modelExists: (modelId, options = {}) => providerModelExists("anthropic", modelId, options),
  requestRaw: (path, options = {}) => providerRequestRaw("anthropic", path, options),
  request: (path, options = {}) => providerRequest("anthropic", path, options),
  requestGet: (path, options = {}) => providerRequestGet("anthropic", path, options),
  API_VERSION: "2023-06-01",
  BASE_URL: "https://api.anthropic.com/v1",
  // Literal on purpose: the module-level DEFAULT_TIMEOUT const is emitted after
  // this block runs, so referencing it here freezes `undefined` into the namespace.
  DEFAULT_TIMEOUT: 120000,
})
|}]
[@@mel.as "Anthropic"]

let xai_namespace : js_value =
  [%mel.raw
    {|
Object.freeze({
  Client: XAIClient,
  create: createXAIClient,
  createClient: createXAIClient,
  chat: (messages, options = {}) => openAICompatibleChat("xai", messages, options),
  chatSimple: (messages, options = {}) => openAICompatibleChatSimple("xai", messages, options),
  chatStructured: (messages, schema, options = {}) => openAICompatibleChatStructured("xai", messages, schema, options),
  chatWithTools: (messages, tools, options = {}) => createXAIClient(options).chatWithTools(messages, tools, options),
  chatWithWebSearch: (messages, options = {}) => createXAIClient(options).chatWithWebSearch(messages, options),
  chatStream: (messages, options = {}) => openAICompatibleStream("xai", messages, options),
  chatStreamContent: (messages, options = {}) => openAICompatibleStream("xai", messages, options),
  chatStreamAccumulate: (messages, options = {}, onChunk) => openAICompatibleStreamAccumulate("xai", messages, options, onChunk),
  chatStreamReadable: (messages, options = {}) => streamReadableFromAsyncIterable(openAICompatibleStream("xai", messages, options)),
  embed: (input, options = {}) => providerEmbed("xai", input, options),
  embedOne: (input, options = {}) => providerEmbedOne("xai", input, options),
  embedMany: (inputs, options = {}) => providerEmbedMany("xai", inputs, options),
  cosineSimilarity,
  findSimilar,
  generateImage: (prompt, options = {}) => providerGenerateImage("xai", prompt, options),
  generateImageUrl: (prompt, options = {}) => providerGenerateImageUrl("xai", prompt, options),
  generateImageBase64: (prompt, options = {}) => providerGenerateImageBase64("xai", prompt, options),
  generateImageWithPrompt: (prompt, options = {}) => providerGenerateImage("xai", prompt, options),
  generateImages: (prompt, count, options = {}) => providerGenerateImages("xai", prompt, count, options),
  editImage: (image, prompt, options = {}) => createXAIClient(options).editImage(image, prompt, options),
  editImageUrl: (image, prompt, options = {}) => createXAIClient(options).editImageUrl(image, prompt, options),
  editImageBase64: (image, prompt, options = {}) => createXAIClient(options).editImageBase64(image, prompt, options),
  editMultipleImages: (images, prompt, options = {}) => createXAIClient(options).editMultipleImages(images, prompt, options),
  startVideoGeneration: (prompt, options = {}) => providerStartVideoGeneration("xai", prompt, options),
  getVideoStatus: (id, options = {}) => providerGetVideoStatus("xai", id, options),
  generateVideo: (prompt, options = {}, pollingOptions = {}) => providerGenerateVideo("xai", prompt, options, pollingOptions),
  generateVideoUrl: (prompt, options = {}, pollingOptions = {}) => providerGenerateVideoUrl("xai", prompt, options, pollingOptions),
  generateVideoFromImage: (image, prompt, options = {}, pollingOptions = {}) => createXAIClient(options).generateVideoFromImage(image, prompt, options, pollingOptions),
  editVideo: (video, prompt, options = {}) => createXAIClient(options).editVideo(video, prompt, options),
  listModels: (options = {}) => providerListModels("xai", options),
  listModelIds: (options = {}) => providerListModelIds("xai", options),
  listLanguageModels: (options = {}) => providerListModels("xai", options),
  listImageGenerationModels: (options = {}) => providerListModels("xai", options),
  getLanguageModelList: async (options = {}) => {
    const json = await providerListModels("xai", options);
    return Array.isArray(json?.data) ? json.data : Array.isArray(json?.models) ? json.models : [];
  },
  getImageGenerationModelList: async (options = {}) => {
    const json = await providerListModels("xai", options);
    return Array.isArray(json?.data) ? json.data : Array.isArray(json?.models) ? json.models : [];
  },
  getModel: (modelId, options = {}) => providerGetModel("xai", modelId, options),
  getLanguageModel: (modelId, options = {}) => providerGetModel("xai", modelId, options),
  getImageGenerationModel: (modelId, options = {}) => providerGetModel("xai", modelId, options),
  modelExists: (modelId, options = {}) => providerModelExists("xai", modelId, options),
  requestRaw: (path, options = {}) => providerRequestRaw("xai", path, options),
  request: (path, options = {}) => providerRequest("xai", path, options),
  requestGet: (path, options = {}) => providerRequestGet("xai", path, options),
  BASE_URL: "https://api.x.ai/v1",
  // Literal on purpose: the module-level DEFAULT_TIMEOUT const is emitted after
  // this block runs, so referencing it here freezes `undefined` into the namespace.
  DEFAULT_TIMEOUT: 120000,
})
|}]
[@@mel.as "XAI"]

(* The Meta namespace exposes chat operations only. *)
let meta_namespace : js_value =
  [%mel.raw
    {|
Object.freeze({
  Client: MetaClient,
  create: createMetaClient,
  createClient: createMetaClient,
  chat: (messages, options = {}) => openAICompatibleChat("meta", messages, options),
  chatSimple: (messages, options = {}) => openAICompatibleChatSimple("meta", messages, options),
  chatStructured: (messages, schema, options = {}) => openAICompatibleChatStructured("meta", messages, schema, options),
  chatWithTools: (messages, tools, options = {}) => createMetaClient(options).chatWithTools(messages, tools, options),
  chatWithWebSearch: (messages, options = {}) => createMetaClient(options).chatWithWebSearch(messages, options),
  chatStream: (messages, options = {}) => openAICompatibleStream("meta", messages, options),
  chatStreamContent: (messages, options = {}) => openAICompatibleStream("meta", messages, options),
  chatStreamAccumulate: (messages, options = {}, onChunk) => openAICompatibleStreamAccumulate("meta", messages, options, onChunk),
  chatStreamReadable: (messages, options = {}) => streamReadableFromAsyncIterable(openAICompatibleStream("meta", messages, options)),
  listModels: (options = {}) => providerListModels("meta", options),
  listModelIds: (options = {}) => providerListModelIds("meta", options),
  getModel: (modelId, options = {}) => providerGetModel("meta", modelId, options),
  modelExists: (modelId, options = {}) => providerModelExists("meta", modelId, options),
  requestRaw: (path, options = {}) => providerRequestRaw("meta", path, options),
  request: (path, options = {}) => providerRequest("meta", path, options),
  requestGet: (path, options = {}) => providerRequestGet("meta", path, options),
  createResponse: (messages, options = {}) => providerCreateResponse("meta", messages, options),
  responseStructured: (messages, schema, options = {}) => providerResponseStructured("meta", messages, schema, options),
  uploadFile: (file, options = {}) => providerUploadFile("meta", file, options),
  listFiles: (options = {}) => providerListFiles("meta", options),
  getFile: (fileId, options = {}) => providerGetFile("meta", fileId, options),
  deleteFile: (fileId, options = {}) => providerDeleteFile("meta", fileId, options),
  BASE_URL: "https://api.meta.ai/v1",
  // Literal on purpose: the module-level DEFAULT_TIMEOUT const is emitted after
  // this block runs, so referencing it here freezes `undefined` into the namespace.
  DEFAULT_TIMEOUT: 120000,
})
|}]
[@@mel.as "Meta"]

let local_namespace : js_value =
  [%mel.raw
    {| Object.freeze({ Client: LocalClient, create: createLocalClient, createClient: createLocalClient, chat: (messages, options = {}) => openAICompatibleChat("local", messages, options), chatSimple: (messages, options = {}) => openAICompatibleChatSimple("local", messages, options) }) |}]
[@@mel.as "Local"]

let openrouter_namespace : js_value =
  [%mel.raw
    {|
Object.freeze({
  Client: OpenRouterClient,
  create: createOpenRouterClient,
  createClient: createOpenRouterClient,
  chat: (messages, options = {}) => openAICompatibleChat("openrouter", messages, options),
  chatSimple: (messages, options = {}) => openAICompatibleChatSimple("openrouter", messages, options),
  chatStructured: (messages, schema, options = {}) => openAICompatibleChatStructured("openrouter", messages, schema, options),
  chatWithTools: (messages, tools, options = {}) => createOpenRouterClient(options).chatWithTools(messages, tools, options),
  chatStream: (messages, options = {}) => openAICompatibleStream("openrouter", messages, options),
  chatStreamContent: (messages, options = {}) => openAICompatibleStream("openrouter", messages, options),
  chatStreamAccumulate: (messages, options = {}, onChunk) => openAICompatibleStreamAccumulate("openrouter", messages, options, onChunk),
  chatStreamReadable: (messages, options = {}) => streamReadableFromAsyncIterable(openAICompatibleStream("openrouter", messages, options)),
  listModels: (options = {}) => providerListModels("openrouter", options),
  listModelIds: (options = {}) => providerListModelIds("openrouter", options),
  getModel: (modelId, options = {}) => providerGetModel("openrouter", modelId, options),
  modelExists: (modelId, options = {}) => providerModelExists("openrouter", modelId, options),
  requestRaw: (path, options = {}) => providerRequestRaw("openrouter", path, options),
  request: (path, options = {}) => providerRequest("openrouter", path, options),
  requestGet: (path, options = {}) => providerRequestGet("openrouter", path, options),
  OPENROUTER_BASE_URL: "https://openrouter.ai/api/v1",
})
|}]
[@@mel.as "OpenRouter"]

let core_namespace : js_value =
  [%mel.raw {| Object.freeze({ Chat, Message, Tool, createTool }) |}]
[@@mel.as "Core"]

let schemas_namespace : js_value =
  [%mel.raw {| Object.freeze({ Schema, SchemaError, JsonSchema }) |}]
[@@mel.as "Schemas"]

let tokens_namespace : js_value = [%mel.raw {| compatibility_surface.Tokens |}]
[@@mel.as "Tokens"]

let generate_namespace : js_value =
  [%mel.raw
    {|
Object.freeze({
  text: genText,
  data: genData,
  stream: genStream,
  streamAccumulate: genStreamAccumulate,
  genText,
  genData,
  genStream,
  genStreamAccumulate,
})
|}]
[@@mel.as "Generate"]

let shortcuts_namespace : js_value =
  [%mel.raw
    {|
Object.freeze({
  text: genText,
  data: genData,
  stream: genStream,
  streamAccumulate: genStreamAccumulate,
  genText,
  genData,
  genStream,
  genStreamAccumulate,
})
|}]
[@@mel.as "Shortcuts"]

let providers_namespace : js_value =
  [%mel.raw
    {|
Object.freeze({
  OpenAI,
  Anthropic,
  XAI,
  Meta,
  Local,
  OpenRouter,
  OpenAIClient,
  AnthropicClient,
  XAIClient,
  MetaClient,
  LocalClient,
  OpenRouterClient,
  create: createProviderClient,
  createProviderClient,
  createOpenAIClient,
  createAnthropicClient,
  createXAIClient,
  createMetaClient,
  createLocalClient,
  createOpenRouterClient,
  detectProviderByModel,
  isProviderActive,
  activeProviders,
  assertProviderActive,
  getApiKey,
  getBaseUrl,
  resolveProvider,
  getModelsForProvider,
  getAllKnownModels,
  isKnownModel,
  PROVIDERS,
  PROVIDER_IDS,
  OPENAI_MODELS,
  ANTHROPIC_MODELS,
  XAI_MODELS,
  META_MODELS,
  MODELS_BY_PROVIDER,
  ProviderError,
})
|}]
[@@mel.as "Providers"]

let defaults_namespace : js_value =
  [%mel.raw
    {|
Object.freeze({
  timeout: 120000,
  retries: 3,
  toolTimeout: 10000,
  maxToolIterations: 8,
  DEFAULT_TIMEOUT: 120000,
  DEFAULT_RETRIES: 3,
  DEFAULT_TOOL_TIMEOUT: 10000,
  DEFAULT_MAX_TOOL_ITERATIONS: 8,
})
|}]
[@@mel.as "Defaults"]

let chatoyant_namespace : js_value =
  [%mel.raw
    {|
Object.freeze({
  version: "0.0.0-port",
  Core,
  Schemas,
  Tokens,
  Generate,
  Shortcuts,
  Providers,
  Defaults,
  OpenAI,
  Anthropic,
  XAI,
  Local,
  OpenRouter,
  Chat,
  Message,
  Tool,
  createTool,
  mergeOptions,
  Schema,
  SchemaError,
  JsonSchema,
  ProviderError,
  genText,
  genData,
  genStream,
  genStreamAccumulate,
  estimateTokens,
  estimatePromptTokens,
  estimateTokensMany,
  estimateTokensWithRatio,
  estimateMessageTokens,
  estimateChatTokens,
  estimateSystemPromptTokens,
  getMessageOverhead,
  calculateAvailableTokens,
  messagesFitBudget,
  calculateCost,
  calculateCostCustom,
  calculateBatchCost,
  calculateImageCost,
  calculateVideoCost,
  calculateRealtimeVoiceCost,
  estimateCost,
  getCostPerToken,
  getPricing,
  hasPricing,
  getContextWindow,
  hasContextWindow,
  splitText,
  truncateContent,
  fitMessages,
  paginateMessages,
  estimateChunkCount,
  detectProviderByModel,
  isProviderActive,
  activeProviders,
  assertProviderActive,
  getApiKey,
  getBaseUrl,
  resolveProvider,
  getModelsForProvider,
  getAllKnownModels,
  isKnownModel,
  PROVIDERS,
  PROVIDER_IDS,
  OPENAI_MODELS,
  ANTHROPIC_MODELS,
  XAI_MODELS,
  META_MODELS,
  MODELS_BY_PROVIDER,
  CONTEXT_WINDOWS,
  PRICING,
  TOKEN_RATIOS,
  OpenAIClient,
  AnthropicClient,
  XAIClient,
  MetaClient,
  LocalClient,
  OpenRouterClient,
  createProviderClient,
  createOpenAIClient,
  createAnthropicClient,
  createXAIClient,
  createMetaClient,
  createLocalClient,
  createOpenRouterClient,
})
|}]
[@@mel.as "Chatoyant"]

let public_message : js_function = [%mel.raw {| Message |}]
let public_json_schema_class : js_function = [%mel.raw {| JsonSchema |}]
let public_schema_class : js_function = [%mel.raw {| Schema |}]
let public_schema_error : js_function = [%mel.raw {| SchemaError |}]
let public_provider_error : js_function = [%mel.raw {| ProviderError |}]
let public_tool : js_function = [%mel.raw {| Tool |}]
let public_create_tool : js_function = [%mel.raw {| createTool |}]
let public_merge_options : js_function = [%mel.raw {| mergeOptions |}]
let public_chat : js_chat_class = [%mel.raw {| Chat |}]
let public_gen_text : js_function = [%mel.raw {| genText |}]
let public_gen_stream : js_function = [%mel.raw {| genStream |}]

let public_gen_stream_accumulate : js_function =
  [%mel.raw {| genStreamAccumulate |}]

let public_gen_data : js_function = [%mel.raw {| genData |}]
let public_openai_client : js_function = [%mel.raw {| OpenAIClient |}]
let public_anthropic_client : js_function = [%mel.raw {| AnthropicClient |}]
let public_xai_client : js_function = [%mel.raw {| XAIClient |}]
let public_meta_client : js_function = [%mel.raw {| MetaClient |}]
let public_local_client : js_function = [%mel.raw {| LocalClient |}]
let public_openrouter_client : js_function = [%mel.raw {| OpenRouterClient |}]

let public_create_provider_client : js_function =
  [%mel.raw {| createProviderClient |}]

let public_create_openai_client : js_function =
  [%mel.raw {| createOpenAIClient |}]

let public_create_anthropic_client : js_function =
  [%mel.raw {| createAnthropicClient |}]

let public_create_xai_client : js_function = [%mel.raw {| createXAIClient |}]
let public_create_meta_client : js_function = [%mel.raw {| createMetaClient |}]

let public_create_local_client : js_function =
  [%mel.raw {| createLocalClient |}]

let public_create_openrouter_client : js_function =
  [%mel.raw {| createOpenRouterClient |}]

let public_openai_namespace : js_value = [%mel.raw {| OpenAI |}]
let public_anthropic_namespace : js_value = [%mel.raw {| Anthropic |}]
let public_xai_namespace : js_value = [%mel.raw {| XAI |}]
let public_meta_namespace : js_value = [%mel.raw {| Meta |}]
let public_local_namespace : js_value = [%mel.raw {| Local |}]
let public_openrouter_namespace : js_value = [%mel.raw {| OpenRouter |}]
let public_core_namespace : js_value = [%mel.raw {| Core |}]
let public_schemas_namespace : js_value = [%mel.raw {| Schemas |}]
let public_tokens_namespace : js_value = [%mel.raw {| Tokens |}]
let public_generate_namespace : js_value = [%mel.raw {| Generate |}]
let public_shortcuts_namespace : js_value = [%mel.raw {| Shortcuts |}]
let public_providers_namespace : js_value = [%mel.raw {| Providers |}]
let public_defaults_namespace : js_value = [%mel.raw {| Defaults |}]
let public_chatoyant_namespace : js_value = [%mel.raw {| Chatoyant |}]
let public_providers : js_value = [%mel.raw {| PROVIDERS |}]
let public_provider_ids : js_value = [%mel.raw {| PROVIDER_IDS |}]
let public_openai_models : js_value = [%mel.raw {| OPENAI_MODELS |}]
let public_anthropic_models : js_value = [%mel.raw {| ANTHROPIC_MODELS |}]
let public_xai_models : js_value = [%mel.raw {| XAI_MODELS |}]
let public_meta_models : js_value = [%mel.raw {| META_MODELS |}]
let public_models_by_provider : js_value = [%mel.raw {| MODELS_BY_PROVIDER |}]

let public_detect_provider_by_model : js_function =
  [%mel.raw {| detectProviderByModel |}]

let public_is_provider_active : js_function = [%mel.raw {| isProviderActive |}]
let public_active_providers : js_function = [%mel.raw {| activeProviders |}]

let public_assert_provider_active : js_function =
  [%mel.raw {| assertProviderActive |}]

let public_get_api_key : js_function = [%mel.raw {| getApiKey |}]
let public_get_base_url : js_function = [%mel.raw {| getBaseUrl |}]
let public_resolve_provider : js_function = [%mel.raw {| resolveProvider |}]

let public_get_models_for_provider : js_function =
  [%mel.raw {| getModelsForProvider |}]

let public_get_all_known_models : js_function =
  [%mel.raw {| getAllKnownModels |}]

let public_is_known_model : js_function = [%mel.raw {| isKnownModel |}]
let public_context_windows : js_value = [%mel.raw {| CONTEXT_WINDOWS |}]
let public_pricing : js_value = [%mel.raw {| PRICING |}]
let public_token_ratios : js_value = [%mel.raw {| TOKEN_RATIOS |}]
let public_estimate_tokens : js_function = [%mel.raw {| estimateTokens |}]

let public_estimate_prompt_tokens : js_function =
  [%mel.raw {| estimatePromptTokens |}]

let public_estimate_tokens_many : js_function =
  [%mel.raw {| estimateTokensMany |}]

let public_estimate_tokens_with_ratio : js_function =
  [%mel.raw {| estimateTokensWithRatio |}]

let public_estimate_message_tokens : js_function =
  [%mel.raw {| estimateMessageTokens |}]

let public_estimate_chat_tokens : js_function =
  [%mel.raw {| estimateChatTokens |}]

let public_estimate_system_prompt_tokens : js_function =
  [%mel.raw {| estimateSystemPromptTokens |}]

let public_get_message_overhead : js_function =
  [%mel.raw {| getMessageOverhead |}]

let public_calculate_available_tokens : js_function =
  [%mel.raw {| calculateAvailableTokens |}]

let public_messages_fit_budget : js_function =
  [%mel.raw {| messagesFitBudget |}]

let public_calculate_cost : js_function = [%mel.raw {| calculateCost |}]

let public_calculate_cost_custom : js_function =
  [%mel.raw {| calculateCostCustom |}]

let public_calculate_batch_cost : js_function =
  [%mel.raw {| calculateBatchCost |}]

let public_calculate_image_cost : js_function =
  [%mel.raw {| calculateImageCost |}]

let public_calculate_video_cost : js_function =
  [%mel.raw {| calculateVideoCost |}]

let public_calculate_realtime_voice_cost : js_function =
  [%mel.raw {| calculateRealtimeVoiceCost |}]

let public_estimate_cost : js_function = [%mel.raw {| estimateCost |}]
let public_get_cost_per_token : js_function = [%mel.raw {| getCostPerToken |}]
let public_get_pricing : js_function = [%mel.raw {| getPricing |}]
let public_has_pricing : js_function = [%mel.raw {| hasPricing |}]
let public_get_context_window : js_function = [%mel.raw {| getContextWindow |}]
let public_has_context_window : js_function = [%mel.raw {| hasContextWindow |}]
let public_split_text : js_function = [%mel.raw {| splitText |}]
let public_truncate_content : js_function = [%mel.raw {| truncateContent |}]
let public_fit_messages : js_function = [%mel.raw {| fitMessages |}]
let public_paginate_messages : js_function = [%mel.raw {| paginateMessages |}]

let public_estimate_chunk_count : js_function =
  [%mel.raw {| estimateChunkCount |}]

let chat_session_json () =
  let session =
    Js_session.create ~model:"gpt-4o" ()
    |> Js_session.system "You are helpful"
    |> Js_session.user "Hello"
  in
  match Js_session.generate_with_result session with
  | Error _ -> "{}"
  | Ok _ ->
      Js_session.to_json session |> Chatoyant_js_base.Runtime.Json.to_string

let chat_session_roundtrip json_text =
  match Chatoyant_js_base.Runtime.Json.parse json_text with
  | Error message -> "ERROR:" ^ message
  | Ok json -> (
      match Js_session.of_json json with
      | Error message -> "ERROR:" ^ message
      | Ok session ->
          Js_session.to_json session |> Chatoyant_js_base.Runtime.Json.to_string
      )

let chat_shortcut_text prompt =
  match Js_shortcuts.gen_text ~model:"gpt-4o" prompt with
  | Error _ -> "ERROR"
  | Ok text -> text

let chat_stream_accumulate_json () =
  let frame =
    Chatoyant_js_base.Core.Stream.
      {
        content_delta = Some "streamed";
        reasoning_delta = None;
        tool_call_deltas = [];
        usage =
          Some
            {
              Chatoyant_js_base.Tokens.Cost.empty_usage with
              input_tokens = 2;
              output_tokens = 3;
              total_tokens = 5;
            };
        usage_source = Chatoyant_js_base.Tokens.Cost.Provider_reported;
        finish_reason = Some "stop";
        raw = None;
      }
  in
  let session =
    Js_session.create ~model:"gpt-4o" () |> Js_session.user "Hello"
  in
  Js_session.stream_accumulate [ frame ] session
  |> Chatoyant_js_base.Core.Result.generation_to_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let anthropic_request_json () =
  let tool_schema =
    Chatoyant_js_base.Runtime.Json.Object
      [
        ("type", Chatoyant_js_base.Runtime.Json.String "object");
        ("properties", Chatoyant_js_base.Runtime.Json.Object []);
      ]
  in
  Chatoyant_js_base.Provider.Anthropic.
    {
      model = "claude-sonnet-4-6";
      system = Some "You are helpful";
      system_blocks = [];
      messages = [ { message_role = User; message_content = [ Text "Hello" ] } ];
      max_tokens = 4096;
      stream = false;
      temperature = Some 0.2;
      top_p = Some 0.9;
      top_k = Some 50;
      stop_sequences = [ "END" ];
      metadata_user_id = Some "node_user";
      tools =
        [
          {
            tool_name = "lookup";
            tool_description = Some "Lookup data";
            input_schema = tool_schema;
            tool_cache_control = None;
          };
        ];
      tool_choice = Some (Tool "lookup");
      thinking = Some (Enabled { budget_tokens = 2048 });
      cache_control = None;
      extra = [];
    }
  |> Chatoyant_js_base.Provider.Anthropic.request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let anthropic_smoke_request_json prompt =
  Chatoyant_js_base.Provider.Anthropic.
    {
      model = "claude-haiku-4-5-20251001";
      system = None;
      system_blocks = [];
      messages = [ { message_role = User; message_content = [ Text prompt ] } ];
      max_tokens = 32;
      stream = false;
      temperature = Some 0.0;
      top_p = None;
      top_k = None;
      stop_sequences = [];
      metadata_user_id = None;
      tools = [];
      tool_choice = None;
      thinking = None;
      cache_control = None;
      extra = [];
    }
  |> Chatoyant_js_base.Provider.Anthropic.request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let anthropic_decode_text response_json =
  match Chatoyant_js_base.Runtime.Json.parse response_json with
  | Error message -> "ERROR:" ^ message
  | Ok json ->
      json |> Chatoyant_js_base.Provider.Anthropic.response_of_json
      |> Chatoyant_js_base.Provider.Anthropic.text_of_response

let anthropic_stream_text chunks =
  match
    Chatoyant_js_base.Provider.Anthropic.response_of_stream_chunks chunks
  with
  | Error message -> "ERROR:" ^ message
  | Ok response ->
      Chatoyant_js_base.Provider.Anthropic.text_of_response response

let anthropic_stream_text4 a b c d = anthropic_stream_text [ a; b; c; d ]

let anthropic_batch_request_json () =
  let request =
    Chatoyant_js_base.Provider.Anthropic.
      {
        model = "claude-haiku-4-5-20251001";
        system = None;
        system_blocks = [];
        messages =
          [ { message_role = User; message_content = [ Text "Hello" ] } ];
        max_tokens = 32;
        stream = false;
        temperature = Some 0.0;
        top_p = None;
        top_k = None;
        stop_sequences = [];
        metadata_user_id = None;
        tools = [];
        tool_choice = None;
        thinking = None;
        cache_control = None;
        extra = [];
      }
  in
  Chatoyant_js_base.Provider.Anthropic.batch_create_json
    [ { custom_id = "case_1"; params = request } ]
  |> Chatoyant_js_base.Runtime.Json.to_string

let anthropic_model_count models_json =
  match Chatoyant_js_base.Runtime.Json.parse models_json with
  | Error _ -> -1
  | Ok json ->
      List.length
        (Chatoyant_js_base.Provider.Anthropic.model_list_of_json json).models

let anthropic_batch_result_text jsonl =
  match
    Chatoyant_js_base.Provider.Anthropic.batch_result_lines_of_jsonl jsonl
  with
  | Error message -> "ERROR:" ^ message
  | Ok ({ result = Batch_succeeded response; _ } :: _) ->
      Chatoyant_js_base.Provider.Anthropic.text_of_response response
  | Ok _ -> ""

let openai_chat_request_json () =
  let schema =
    Chatoyant_js_base.Runtime.Json.Object
      [
        ("type", Chatoyant_js_base.Runtime.Json.String "object");
        ( "properties",
          Chatoyant_js_base.Runtime.Json.Object
            [
              ( "answer",
                Chatoyant_js_base.Runtime.Json.Object
                  [ ("type", Chatoyant_js_base.Runtime.Json.String "string") ]
              );
            ] );
        ( "required",
          Chatoyant_js_base.Runtime.Json.Array
            [ Chatoyant_js_base.Runtime.Json.String "answer" ] );
        ("additionalProperties", Chatoyant_js_base.Runtime.Json.Bool false);
      ]
  in
  Chatoyant_js_base.Provider.Openai.
    {
      chat_model = "gpt-4o-mini";
      chat_messages =
        [
          {
            message_role = Developer;
            message_content = Some "Return compact JSON.";
            message_name = None;
            message_tool_call_id = None;
            message_tool_calls = [];
            message_attachments = [];
          };
          {
            message_role = User;
            message_content = Some "Say hello.";
            message_name = None;
            message_tool_call_id = None;
            message_tool_calls = [];
            message_attachments = [];
          };
        ];
      chat_stream = false;
      chat_temperature = Some 0.0;
      chat_max_tokens = Some 64;
      chat_top_p = None;
      chat_stop = [];
      chat_user = None;
      chat_seed = None;
      chat_logprobs = None;
      chat_top_logprobs = None;
      chat_n = None;
      chat_tools = [];
      chat_tool_choice = None;
      chat_parallel_tool_calls = None;
      chat_response_format =
        Some
          (Json_schema
             {
               schema_name = "answer";
               schema_description = None;
               schema_value = schema;
               schema_strict = true;
             });
      chat_extra = [];
    }
  |> Chatoyant_js_base.Provider.Openai.chat_request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let openai_responses_request_json () =
  let schema =
    Chatoyant_js_base.Runtime.Json.Object
      [
        ("type", Chatoyant_js_base.Runtime.Json.String "object");
        ( "properties",
          Chatoyant_js_base.Runtime.Json.Object
            [
              ( "answer",
                Chatoyant_js_base.Runtime.Json.Object
                  [ ("type", Chatoyant_js_base.Runtime.Json.String "string") ]
              );
            ] );
        ( "required",
          Chatoyant_js_base.Runtime.Json.Array
            [ Chatoyant_js_base.Runtime.Json.String "answer" ] );
        ("additionalProperties", Chatoyant_js_base.Runtime.Json.Bool false);
      ]
  in
  Chatoyant_js_base.Provider.Openai.
    {
      responses_model = "gpt-4o-mini";
      responses_input = Input_text "Say hello.";
      responses_instructions = Some "Return compact JSON.";
      responses_previous_response_id = None;
      responses_store = Some false;
      responses_stream = false;
      responses_temperature = Some 0.0;
      responses_top_p = None;
      responses_max_output_tokens = Some 64;
      responses_reasoning = None;
      responses_tools = [];
      responses_tool_choice = None;
      responses_text_format =
        Some
          (Responses_json_schema
             {
               response_schema_name = "answer";
               response_schema_description = None;
               response_schema_value = schema;
               response_schema_strict = true;
             });
      responses_parallel_tool_calls = None;
      responses_truncation = None;
      responses_metadata = [];
      responses_extra = [];
    }
  |> Chatoyant_js_base.Provider.Openai.responses_request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let openai_smoke_chat_request_json prompt =
  Chatoyant_js_base.Provider.Openai.
    {
      chat_model = "gpt-4o-mini";
      chat_messages =
        [
          {
            message_role = User;
            message_content = Some prompt;
            message_name = None;
            message_tool_call_id = None;
            message_tool_calls = [];
            message_attachments = [];
          };
        ];
      chat_stream = false;
      chat_temperature = Some 0.0;
      chat_max_tokens = Some 32;
      chat_top_p = None;
      chat_stop = [];
      chat_user = None;
      chat_seed = None;
      chat_logprobs = None;
      chat_top_logprobs = None;
      chat_n = None;
      chat_tools = [];
      chat_tool_choice = None;
      chat_parallel_tool_calls = None;
      chat_response_format = None;
      chat_extra = [];
    }
  |> Chatoyant_js_base.Provider.Openai.chat_request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let openai_smoke_responses_request_json prompt =
  Chatoyant_js_base.Provider.Openai.
    {
      responses_model = "gpt-4o-mini";
      responses_input = Input_text prompt;
      responses_instructions = None;
      responses_previous_response_id = None;
      responses_store = Some false;
      responses_stream = false;
      responses_temperature = Some 0.0;
      responses_top_p = None;
      responses_max_output_tokens = Some 32;
      responses_reasoning = None;
      responses_tools = [];
      responses_tool_choice = None;
      responses_text_format = None;
      responses_parallel_tool_calls = None;
      responses_truncation = None;
      responses_metadata = [];
      responses_extra = [];
    }
  |> Chatoyant_js_base.Provider.Openai.responses_request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let openai_decode_text response_json =
  match Chatoyant_js_base.Runtime.Json.parse response_json with
  | Error message -> "ERROR:" ^ message
  | Ok json ->
      (Chatoyant_js_base.Provider.Openai.chat_response_of_json json)
        .chat_response_content

let openai_responses_decode_text response_json =
  match Chatoyant_js_base.Runtime.Json.parse response_json with
  | Error message -> "ERROR:" ^ message
  | Ok json ->
      (Chatoyant_js_base.Provider.Openai.responses_response_of_json json)
        .responses_output_text

let openai_stream_text chunks =
  match
    Chatoyant_js_base.Provider.Openai.chat_response_of_stream_chunks chunks
  with
  | Error message -> "ERROR:" ^ message
  | Ok response -> response.chat_response_content

let openai_stream_text4 a b c d = openai_stream_text [ a; b; c; d ]

let compatible_request_fixture model =
  let schema =
    Chatoyant_js_base.Runtime.Json.Object
      [
        ("type", Chatoyant_js_base.Runtime.Json.String "object");
        ("properties", Chatoyant_js_base.Runtime.Json.Object []);
      ]
  in
  Chatoyant_js_base.Provider.Openai.
    {
      chat_model = model;
      chat_messages =
        [
          {
            message_role = User;
            message_content = Some "Hello";
            message_name = None;
            message_tool_call_id = None;
            message_tool_calls = [];
            message_attachments = [];
          };
        ];
      chat_stream = true;
      chat_temperature = Some 0.2;
      chat_max_tokens = Some 64;
      chat_top_p = Some 0.9;
      chat_stop = [ "END" ];
      chat_user = Some "strip_for_local";
      chat_seed = Some 7;
      chat_logprobs = Some true;
      chat_top_logprobs = Some 2;
      chat_n = Some 1;
      chat_tools =
        [
          {
            tool_name = "lookup";
            tool_description = Some "Lookup data";
            tool_parameters = schema;
            tool_strict = Some true;
          };
        ];
      chat_tool_choice = Some Auto;
      chat_parallel_tool_calls = Some false;
      chat_response_format =
        Some
          (Json_schema
             {
               schema_name = "answer";
               schema_description = None;
               schema_value = schema;
               schema_strict = true;
             });
      chat_extra = [];
    }

let local_request_json () =
  compatible_request_fixture "Qwen3-4B-MLX"
  |> Chatoyant_js_base.Provider.Local.chat_request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let openrouter_request_json () =
  compatible_request_fixture "anthropic/claude-sonnet-4.5"
  |> Chatoyant_js_base.Provider.Openrouter.chat_request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let openrouter_smoke_request_json prompt =
  Chatoyant_js_base.Provider.Openai.
    {
      chat_model = "openai/gpt-4o-mini";
      chat_messages =
        [
          {
            message_role = User;
            message_content = Some prompt;
            message_name = None;
            message_tool_call_id = None;
            message_tool_calls = [];
            message_attachments = [];
          };
        ];
      chat_stream = false;
      chat_temperature = Some 0.0;
      chat_max_tokens = Some 32;
      chat_top_p = None;
      chat_stop = [];
      chat_user = None;
      chat_seed = None;
      chat_logprobs = None;
      chat_top_logprobs = None;
      chat_n = None;
      chat_tools = [];
      chat_tool_choice = None;
      chat_parallel_tool_calls = None;
      chat_response_format = None;
      chat_extra = [];
    }
  |> Chatoyant_js_base.Provider.Openrouter.chat_request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let local_stream chunks =
  match
    Chatoyant_js_base.Provider.Local.chat_response_of_stream_chunks chunks
  with
  | Error message -> ("ERROR:" ^ message, "")
  | Ok response ->
      (response.chat_response_content, response.chat_response_reasoning_content)

let local_stream_text4 a b c d =
  let text, _ = local_stream [ a; b; c; d ] in
  text

let local_stream_reasoning4 a b c d =
  let _, reasoning = local_stream [ a; b; c; d ] in
  reasoning

let xai_request_json () =
  let schema =
    Chatoyant_js_base.Runtime.Json.Object
      [
        ("type", Chatoyant_js_base.Runtime.Json.String "object");
        ( "properties",
          Chatoyant_js_base.Runtime.Json.Object
            [
              ( "answer",
                Chatoyant_js_base.Runtime.Json.Object
                  [ ("type", Chatoyant_js_base.Runtime.Json.String "string") ]
              );
            ] );
        ( "required",
          Chatoyant_js_base.Runtime.Json.Array
            [ Chatoyant_js_base.Runtime.Json.String "answer" ] );
        ("additionalProperties", Chatoyant_js_base.Runtime.Json.Bool false);
      ]
  in
  Chatoyant_js_base.Provider.Xai.
    {
      chat_model = "grok-4-1-fast-non-reasoning";
      chat_messages =
        [
          {
            message_role = User;
            message_content = Some "Return a JSON greeting.";
            message_name = None;
            message_tool_call_id = None;
            message_tool_calls = [];
            message_attachments = [];
          };
        ];
      chat_stream = false;
      chat_temperature = Some 0.0;
      chat_max_tokens = Some 64;
      chat_top_p = None;
      chat_stop = [];
      chat_user = None;
      chat_seed = None;
      chat_logprobs = None;
      chat_top_logprobs = None;
      chat_n = None;
      chat_response_format =
        Some
          (Json_schema
             {
               schema_name = "answer";
               schema_description = None;
               schema_value = schema;
               schema_strict = true;
             });
      chat_tools = [ Web_search ];
      chat_tool_choice = Some Auto;
      chat_parallel_tool_calls = None;
      chat_extra = [];
    }
  |> Chatoyant_js_base.Provider.Xai.chat_request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let xai_smoke_request_json prompt =
  Chatoyant_js_base.Provider.Xai.
    {
      chat_model = "grok-4.20-0309-non-reasoning";
      chat_messages =
        [
          {
            message_role = User;
            message_content = Some prompt;
            message_name = None;
            message_tool_call_id = None;
            message_tool_calls = [];
            message_attachments = [];
          };
        ];
      chat_stream = false;
      chat_temperature = Some 0.0;
      chat_max_tokens = Some 32;
      chat_top_p = None;
      chat_stop = [];
      chat_user = None;
      chat_seed = None;
      chat_logprobs = None;
      chat_top_logprobs = None;
      chat_n = None;
      chat_response_format = None;
      chat_tools = [];
      chat_tool_choice = None;
      chat_parallel_tool_calls = None;
      chat_extra = [];
    }
  |> Chatoyant_js_base.Provider.Xai.chat_request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let xai_responses_request_json () =
  let schema =
    Chatoyant_js_base.Runtime.Json.Object
      [
        ("type", Chatoyant_js_base.Runtime.Json.String "object");
        ( "properties",
          Chatoyant_js_base.Runtime.Json.Object
            [
              ( "answer",
                Chatoyant_js_base.Runtime.Json.Object
                  [ ("type", Chatoyant_js_base.Runtime.Json.String "string") ]
              );
            ] );
        ( "required",
          Chatoyant_js_base.Runtime.Json.Array
            [ Chatoyant_js_base.Runtime.Json.String "answer" ] );
        ("additionalProperties", Chatoyant_js_base.Runtime.Json.Bool false);
      ]
  in
  Chatoyant_js_base.Provider.Xai.
    {
      responses_model = "grok-4.20-0309-non-reasoning";
      responses_input = Responses_text "Return a JSON greeting.";
      responses_instructions = Some "Be concise.";
      responses_previous_response_id = None;
      responses_store = Some false;
      responses_stream = false;
      responses_temperature = Some 0.0;
      responses_top_p = None;
      responses_max_output_tokens = Some 64;
      responses_tools = [ Web_search ];
      responses_tool_choice = Some Auto;
      responses_text_format =
        Some
          (Json_schema
             {
               schema_name = "answer";
               schema_description = None;
               schema_value = schema;
               schema_strict = true;
             });
      responses_parallel_tool_calls = None;
      responses_top_logprobs = None;
      responses_truncation = Some "disabled";
      responses_extra = [];
    }
  |> Chatoyant_js_base.Provider.Xai.responses_request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let xai_responses_smoke_request_json prompt =
  Chatoyant_js_base.Provider.Xai.
    {
      responses_model = "grok-4.20-0309-non-reasoning";
      responses_input = Responses_text prompt;
      responses_instructions = None;
      responses_previous_response_id = None;
      responses_store = Some false;
      responses_stream = false;
      responses_temperature = Some 0.0;
      responses_top_p = None;
      responses_max_output_tokens = Some 32;
      responses_tools = [];
      responses_tool_choice = None;
      responses_text_format = None;
      responses_parallel_tool_calls = None;
      responses_top_logprobs = None;
      responses_truncation = None;
      responses_extra = [];
    }
  |> Chatoyant_js_base.Provider.Xai.responses_request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let xai_decode_text response_json =
  match Chatoyant_js_base.Runtime.Json.parse response_json with
  | Error message -> "ERROR:" ^ message
  | Ok json ->
      (Chatoyant_js_base.Provider.Xai.chat_response_of_json json)
        .response_content

let xai_responses_decode_text response_json =
  match Chatoyant_js_base.Runtime.Json.parse response_json with
  | Error message -> "ERROR:" ^ message
  | Ok json ->
      (Chatoyant_js_base.Provider.Xai.responses_response_of_json json)
        .responses_output_text

let xai_stream_text chunks =
  match Chatoyant_js_base.Provider.Xai.stream_response_of_chunks chunks with
  | Error message -> "ERROR:" ^ message
  | Ok response -> response.response_content

let xai_stream_text4 a b c d = xai_stream_text [ a; b; c; d ]

let xai_image_request_json prompt =
  Chatoyant_js_base.Provider.Xai.
    {
      image_model = Some "grok-imagine-image-quality";
      image_prompt = prompt;
      image_n = Some 1;
      image_response_format = Some Base64_json;
      image_aspect_ratio = Some "1:1";
      image_resolution = Some "1024x1024";
      image_user = None;
      image_extra = [];
    }
  |> Chatoyant_js_base.Provider.Xai.image_request_json
  |> Chatoyant_js_base.Runtime.Json.to_string

let xai_video_request_json prompt =
  Chatoyant_js_base.Provider.Xai.
    {
      video_model = Some "grok-imagine-video-1.5";
      video_prompt = prompt;
      video_duration = Some 6;
      video_aspect_ratio = Some "16:9";
      video_resolution = Some "1280x720";
      video_image_url = None;
      video_url = None;
      video_extra = [];
    }
  |> Chatoyant_js_base.Provider.Xai.video_request_json
  |> Chatoyant_js_base.Runtime.Json.to_string
