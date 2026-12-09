export type Language = "en" | "hi";
export type Category = "UNSAFE" | "MEDICAL" | "OTHER";
export type Suggestion = (instruction: string) => Promise<string | undefined>;
