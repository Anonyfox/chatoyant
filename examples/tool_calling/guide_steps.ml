module%tool Fahrenheit = struct
  type request = { celsius : float }
  type answer = { fahrenheit : float }

  (** Convert a temperature in degrees Celsius to degrees Fahrenheit. *)
  let run : request -> (answer, string) result =
   fun { celsius } ->
    if celsius < -273.15 then Error "Temperature is below absolute zero"
    else Ok { fahrenheit = (celsius *. 1.8) +. 32. }
end

let convert env =
  let chat = Chatoyant.openai ~model:"gpt-6-luna" env in
  let open Chatoyant.Chat in
  match
    chat |> add_tool Fahrenheit.tool
    |> user "Use the fahrenheit tool to convert 20 degrees Celsius."
    |> generate
  with
  | Ok answer -> print_endline answer
  | Error error -> prerr_endline (Chatoyant.Error.provider error)
