(** Unified generation options. *)

type reasoning = Off | Low | Medium | High
type creativity = Precise | Balanced | Creative | Wild
type model_preset = Fast | Cheap | Best | Balanced_model | Reasoning

type t = {
  provider : Chatoyant_provider.Provider.id option;
  model : string option;
  timeout_ms : int option;
      (** How long one request may take. It wins over the timeout the client was
          made with; [Some 0] waits for as long as it takes. *)
  retries : int;
      (** How often a request is sent again after a lost connection, a timeout,
          or a server that is busy or broken (408, 409, 429, 5xx). *)
  local_base_url : string option;
  local_api_key : string option;
  local_timeout_ms : int option;
      (** [timeout_ms] for a local provider, when that is not set. *)
  temperature : float option;
  creativity : creativity option;
  max_tokens : int option;
  top_p : float option;
  stop : string list;
  frequency_penalty : float option;
  presence_penalty : float option;
  reasoning : reasoning option;
  web_search : bool option;
  thinking_budget : int option;
  max_tool_iterations : int;
  tool_timeout_ms : int option;
      (** How long one tool may run. A tool that takes longer is cancelled where
          it waits, and the model is told. *)
  extra : Chatoyant_runtime.Json.t option;
}

val default_timeout_ms : int
val default_retries : int
val default_max_tool_iterations : int
val default_tool_timeout_ms : int
val default : t

val merge : t -> t -> t
(** [merge defaults overrides] prefers what [overrides] sets. A field of
    [overrides] that is [None], or that still has its value from {!default},
    counts as not set and leaves the value of [defaults]. *)

val temperature_of_creativity : creativity -> float
val reasoning_effort : reasoning -> string
val anthropic_thinking_budget : reasoning -> int option
