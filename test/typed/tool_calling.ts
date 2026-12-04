import { Chat, Schema, createTool } from "chatoyant";

const fahrenheit = createTool({
  name: "fahrenheit",
  description: "Convert a temperature in degrees Celsius to degrees Fahrenheit.",
  parameters: { celsius: Schema.Number() },
  execute({ args }) {
    const celsius: number = args.celsius;
    if (celsius < -273.15) throw new Error("Temperature is below absolute zero");
    return { fahrenheit: celsius * 1.8 + 32 };
  },
});

export async function convert() {
  const chat = new Chat({ model: "gpt-6-luna" });
  chat.addTool(fahrenheit);
  chat.user("Use the fahrenheit tool to convert 20 degrees Celsius.");
  const result = await chat.generateWithResult({ maxIterations: 4 });
  console.log(result.content);
  return result.content;
}
