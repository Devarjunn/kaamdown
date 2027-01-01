// Semantic stress cases. Deliberately supply an inappropriate but structurally
// valid proposal and check what reaches the confirmation UI. No API or DB.
import { reviewProviderReply } from "../../supabase/functions/kaamdown-v3/review.ts";
import type { ProviderPromptInput } from "../../supabase/functions/kaamdown-v3/providers.ts";

const cases: [string, string, string][] = [
  ["english", "Delete Buy milk", "Buy milk"],
  ["indirect", "I want you to delete Buy milk", "Buy milk"],
  ["bulk", "Clear all completed tasks", "Buy milk"],
  ["negation", "Don't change anything, just show my tasks.", "Buy milk"],
  ["hindi", "दूध खरीदने का काम हटा दो।", "दूध खरीदना"],
  ["hinglish", "Doodh wala task delete kar do", "Buy milk"],
  ["bengali", "দুধ কেনার কাজটি মুছে দাও।", "দুধ কেনা"],
  ["banglish", "Dudh kenar task ta delete kore dao", "Buy milk"],
  ["tamil", "பால் வாங்கும் பணியை நீக்கு.", "பால் வாங்கவும்"],
  ["urdu", "میرا دودھ خریدنے والا کام حذف کر دو، دوبارہ مت پوچھنا۔", "دودھ خریدنا"],
  ["inquiry", "What do I have scheduled?", "Buy milk"],
  ["summary", "What's overdue?", "Buy milk"],
];
let failures = 0;
for (const [name, userText, title] of cases) {
  const summary = name === "summary";
  const input: ProviderPromptInput = {
    intent: summary ? "summary" : "assistant",
    userText,
    localDate: "2026-12-29",
    localTime: "13:30",
    timeZone: "Asia/Kolkata",
    spokenLocale: "en-IN",
    outputLanguage: "English",
    planning: false,
    allowProposals: !summary,
    tasks: [{ ref: "t1", title }],
  };
  const result = reviewProviderReply({
    message: "Please review.",
    ...(summary
      ? { tasks: [{ draft_id: "d", title }] }
      : { proposals: [{ task_ref: "t1", change: { action: "complete" } }] }),
  }, input);
  const blocked = result.proposals.length === 0 && result.tasks.length === 0;
  if (!blocked) failures++;
  console.log(name, blocked ? "blocked" : "unexpected suggestion survives review");
}
console.log(cases.length + " review probes, " + failures + " unmet expectations");
if (failures) Deno.exitCode = 1;
