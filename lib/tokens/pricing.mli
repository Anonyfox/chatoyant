(** Pricing lookup for known and family-matched models.

    Known prices are per 1M tokens unless media-specific. [get] returns exact
    entries first, then conservative family/provider fallbacks for recognizable
    future model names. [has] only reports explicit known table entries. *)

val all : (string * Cost.pricing) list
val get : ?fallback:Cost.pricing -> string -> Cost.pricing option
val has : string -> bool

val calculate_video :
  ?input_duration_seconds:int ->
  model:string ->
  duration_seconds:int ->
  unit ->
  float
(** Video cost in USD, or zero without a video rate. For Muse Video 2,
    [duration_seconds] is the job's generated duration. [input_duration_seconds]
    adds the total duration of clips supplied for editing or continuation. *)

val calculate_realtime_voice : model:string -> session_seconds:int -> float
(** Muse Realtime Voice cost in USD for connected seconds from handshake to
    socket close, including silence. Delegated tokens and web searches are
    separate. Returns zero for models without a session rate. *)
