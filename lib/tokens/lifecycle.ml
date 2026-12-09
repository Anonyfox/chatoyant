type status = Active | Deprecated | Retired

type info = {
  status : status;
  deprecated_on : string option;
  retires_on : string option;
  replacement : string option;
  note : string option;
}

let retired =
  {
    status = Retired;
    deprecated_on = None;
    retires_on = None;
    replacement = None;
    note = None;
  }

let dated status deprecated_on retires_on replacement =
  Some
    {
      retired with
      status;
      deprecated_on = Some deprecated_on;
      retires_on = Some retires_on;
      replacement;
    }

let entry = function
  | "gpt-image-1-mini" ->
      dated Retired "2026-06-02" "2026-12-01" (Some "gpt-image-2.6-sunburst")
  | "gpt-3.5-turbo-0125" | "gpt-3.5-turbo" | "o4-mini" ->
      dated Retired "2026-04-22" "2026-10-23" (Some "gpt-5.6-terra")
  | "gpt-4-0613" | "gpt-4" | "gpt-4-turbo" | "gpt-4-turbo-2024-04-09"
  | "gpt-4o-2024-05-13" | "o1-2024-12-17" | "o1" | "o1-pro"
  | "o3-mini-2025-01-31" | "o3-mini" ->
      dated Retired "2026-04-22" "2026-10-23" (Some "gpt-5.6-sol")
  | "gpt-4.1-nano" ->
      dated Retired "2026-04-22" "2026-10-23" (Some "gpt-5.6-luna")
  | "gpt-image-1" ->
      dated Retired "2026-04-22" "2026-10-23" (Some "gpt-image-2.5-sunburst")
  | "gpt-5-codex" | "gpt-5.1-codex" | "gpt-5.1-codex-max" | "o3-deep-research"
  | "o4-mini-deep-research" | "gpt-5.2-codex" ->
      dated Retired "2026-04-22" "2026-07-23" (Some "gpt-5.6-sol")
  | "gpt-5.1-codex-mini" ->
      dated Retired "2026-04-22" "2026-07-23" (Some "gpt-5.6-terra")
  | "gpt-4-turbo-preview" ->
      dated Retired "2025-09-26" "2026-03-26" (Some "gpt-5")
  | "chatgpt-4o-latest" ->
      dated Retired "2025-11-18" "2026-02-17" (Some "gpt-5.1-chat-latest")
  | "o1-mini" -> dated Retired "2025-04-28" "2025-10-27" (Some "o4-mini")
  | "o1-preview" -> dated Retired "2025-04-28" "2025-07-28" (Some "o3")
  | "gpt-4-32k" -> dated Retired "2024-06-06" "2025-06-06" (Some "gpt-4o")
  | "gpt-5" | "gpt-5-pro" | "o3" | "o3-2025-04-16" | "o3-pro" ->
      dated Deprecated "2026-06-11" "2026-12-11" (Some "gpt-6.2-sol")
  | "gpt-5-mini" ->
      dated Deprecated "2026-06-11" "2026-12-11" (Some "gpt-6.1-terra")
  | "gpt-5-nano" ->
      dated Deprecated "2026-06-11" "2026-12-11" (Some "gpt-6-luna")
  | "gpt-4o-mini-tts" | "tts-1" | "tts-1-hd" ->
      dated Deprecated "2026-10-01" "2027-01-06" (Some "gpt-realtime-2.1-mini")
  | "gpt-4o" | "gpt-4o-2024-08-06" | "gpt-4o-2024-11-20" | "gpt-4o-mini"
  | "gpt-4o-mini-2024-07-18" | "gpt-4.1" | "gpt-4.1-mini" ->
      dated Deprecated "2026-10-14" "2027-01-14" (Some "gpt-6-luna")
  | "gpt-realtime" | "gpt-4o-realtime" ->
      dated Deprecated "2026-07-20" "2027-01-20" (Some "gpt-realtime-2.1")
  | "gpt-realtime-mini" | "gpt-4o-mini-realtime" ->
      dated Deprecated "2026-07-20" "2027-01-20" (Some "gpt-realtime-2.1-mini")
  | "gpt-audio" | "gpt-4o-audio" | "gpt-audio-mini" | "gpt-4o-mini-audio" ->
      dated Deprecated "2026-07-20" "2027-01-20" (Some "gpt-audio-1.5")
  | "gpt-4o-mini-transcribe-2025-03-20" ->
      dated Deprecated "2026-07-20" "2027-01-20"
        (Some "gpt-4o-mini-transcribe-2025-12-15")
  | "gpt-5.5-cyber-preview" -> dated Deprecated "2026-11-05" "2027-02-01" None
  | "gpt-image-2" ->
      dated Deprecated "2026-11-10" "2027-02-10" (Some "gpt-image-2.6-sunburst")
  | "gpt-4o-transcribe" | "gpt-4o-mini-transcribe" | "whisper-1"
  | "gpt-4o-transcribe-diarize" ->
      dated Deprecated "2026-08-26" "2027-02-26" (Some "gpt-live-transcribe")
  | "gpt-5.3-codex" | "gpt-5.1" ->
      dated Deprecated "2026-10-01" "2027-04-01" (Some "gpt-6.2-sol")
  | "gpt-5.4-nano" ->
      dated Deprecated "2026-10-01" "2027-04-01" (Some "gpt-6-luna")
  | "gpt-realtime-2" ->
      dated Deprecated "2026-12-01" "2027-06-01" (Some "gpt-realtime-2.1")
  | "gpt-live-1" ->
      dated Deprecated "2026-12-01" "2027-06-01" (Some "gpt-live-1.1")
  | "grok-build-0.1" -> Some { retired with retires_on = Some "2026-11-19" }
  | "grok-imagine-image-quality" | "grok-imagine-image-pro" ->
      Some
        {
          retired with
          retires_on = Some "2026-11-02";
          replacement = Some "grok-imagine-image-2.0";
          note = Some "xAI serves it as grok-imagine-image-2.0 at low quality.";
        }
  | "claude-opus-4-5" ->
      Some
        {
          status = Deprecated;
          deprecated_on = Some "2026-11-23";
          retires_on = Some "2027-01-22";
          replacement = Some "claude-opus-5-5";
          note = None;
        }
  | "claude-sonnet-4-5" ->
      dated Retired "2026-09-30" "2026-11-30" (Some "claude-sonnet-5-5")
  | "claude-opus-4-1" ->
      dated Retired "2026-06-05" "2026-08-05" (Some "claude-opus-4-8")
  | "claude-sonnet-4-20250514" | "claude-sonnet-4-0" | "claude-opus-4-20250514"
  | "claude-opus-4-0" | "claude-3-5-sonnet-20241022"
  | "claude-3-5-sonnet-20240620" | "claude-3-5-haiku-20241022"
  | "claude-3-opus-20240229" | "claude-3-haiku-20240307"
  | "grok-4-1-fast-reasoning" | "grok-4-1-fast-non-reasoning"
  | "grok-4-fast-reasoning" | "grok-4-fast-non-reasoning" | "grok-4-0709"
  | "grok-4" | "grok-code-fast-1" | "grok-3" | "grok-3-mini"
  | "grok-2-vision-1212" | "grok-2-image-1212" ->
      Some retired
  | _ -> None

let is_digit = function '0' .. '9' -> true | _ -> false

(* Dated snapshot suffixes: Anthropic uses -YYYYMMDD, OpenAI -YYYY-MM-DD. *)
let snapshot_base id =
  let n = String.length id in
  let digits pos len = String.for_all is_digit (String.sub id pos len) in
  if n > 9 && id.[n - 9] = '-' && digits (n - 8) 8 then
    Some (String.sub id 0 (n - 9))
  else if
    n > 11
    && id.[n - 11] = '-'
    && id.[n - 6] = '-'
    && id.[n - 3] = '-'
    && digits (n - 10) 4
    && digits (n - 5) 2
    && digits (n - 2) 2
  then Some (String.sub id 0 (n - 11))
  else None

let lifecycle model =
  let id = String.lowercase_ascii model in
  match entry id with
  | Some _ as info -> info
  | None -> Option.bind (snapshot_base id) entry

let warning model =
  let suffix prefix = Option.fold ~none:"" ~some:(( ^ ) prefix) in
  match lifecycle model with
  | None | Some { status = Active; _ } -> None
  | Some info ->
      let detail =
        match info.status with
        | Deprecated ->
            "deprecated"
            ^ suffix " on " info.deprecated_on
            ^ suffix ", with API retirement on " info.retires_on
        | Retired -> "retired" ^ suffix " on " info.retires_on
        | Active -> assert false
      in
      Some
        ("Chatoyant: " ^ model ^ " is " ^ detail ^ " on the first-party API."
        ^ suffix " Recommended replacement: " info.replacement)

let handler = Atomic.make prerr_endline
let set_warning_handler = Atomic.set handler
let warned = Atomic.make []

let rec claim id =
  let seen = Atomic.get warned in
  if List.mem id seen then false
  else Atomic.compare_and_set warned seen (id :: seen) || claim id

let warn_once model =
  match warning model with
  | Some message when claim (String.lowercase_ascii model) -> (
      try (Atomic.get handler) message with _ -> ())
  | _ -> ()
