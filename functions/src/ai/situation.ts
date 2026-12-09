import type { Suggestion } from "./aiTypes";

const questions = {
  SAFETY: ["Are you somewhere you can safely stay?", "क्या आप ऐसी जगह हैं जहाँ आप सुरक्षित रह सकते हैं?"],
  ACCESS: ["What landmark or entrance should your responder look for?", "उत्तरदाता आपको ढूँढने के लिए किस प्रवेश द्वार या निशानी को देखें?"],
  NEEDS: ["What do you need your responder to know right now?", "अभी आप उत्तरदाता को क्या बताना चाहते हैं?"],
  MEDICAL: ["Is there any urgent medical information you want to share with your responder?", "क्या आप उत्तरदाता से कोई ज़रूरी चिकित्सीय जानकारी साझा करना चाहते हैं?"],
} as const;

export async function situationQuestion(locale: "en" | "hi", step: number, hasSharedFix: boolean, suggest: Suggestion,
  topic: "MEDICAL" | "ACCESS" | "SAFETY" | "GENERAL" = "GENERAL") {
  const allowed: (keyof typeof questions)[] = step === 0 ? ["SAFETY"] :
    topic === "MEDICAL" ? ["MEDICAL", "NEEDS"] :
    topic === "SAFETY" && step === 1 ? ["SAFETY", "NEEDS"] :
    (hasSharedFix || topic === "ACCESS") && step === 1 ? ["ACCESS", "NEEDS"] : ["NEEDS"];
  const choice = allowed.length === 1 ? undefined :
    await suggest("Choose the next question category for a user who explicitly asks for help composing a responder update. " +
      "A coarse draft topic is " + topic + ". Choose exactly one category: " + allowed.join(" or ") + ".");
  const selected = allowed.find((category) => category === choice) ?? allowed[0];
  return { question: questions[selected][locale === "hi" ? 1 : 0] };
}
