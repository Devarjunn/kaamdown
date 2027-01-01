// No network permissions needed. Exercise the actual adapter and post-processing
// against synthetic model outputs, including plausible but incorrect ones.
import { HttpProblem } from "../../supabase/functions/kaamdown-v3/contracts.ts";
import { callGroqStructured } from "../../supabase/functions/kaamdown-v3/groq.ts";
import type { ProviderPromptInput } from "../../supabase/functions/kaamdown-v3/providers.ts";

const draft = { draft_id: "d", title: "Buy milk" };
const completion = { task_ref: "t1", change: { action: "complete" } };
const input: ProviderPromptInput = {
  intent: "assistant",
  userText: "Buy milk",
  localDate: "2026-12-29",
  localTime: "13:30",
  timeZone: "Asia/Kolkata",
  outputLanguage: "English",
  spokenLocale: "en-IN",
  planning: false,
  allowProposals: true,
  tasks: [{ ref: "t1", title: "Buy milk" }, { ref: "t2", title: "Gym" }],
};
function check(ok: unknown): asserts ok {
  if (!ok) throw Error("Unexpected reviewed reply");
}
async function simulate(text: string, body: object, options: Partial<ProviderPromptInput> = {}) {
  let calls = 0;
  const { reply } = await callGroqStructured(
    { ...input, userText: text, ...options },
    "fixture",
    (_url, init) => {
      calls++;
      const data = JSON.parse(String(init?.body));
      check(data.messages.at(-1).content === text);
      check(data.response_format.type === "json_schema");
      return Promise.resolve(Response.json({
        choices: [{ message: { content: JSON.stringify({ message: "Review.", ...body }) } }],
      }));
    },
  );
  check(calls === 1);
  return reply;
}
for (let h = 1; h <= 12; h++) {
  Deno.test("ambiguous hour " + h + " must not inherit the provider guess", async () => {
    const r = await simulate("Buy milk at " + h, { tasks: [{ ...draft, time: "21:00" }] });
    const card = r.tasks[0];
    check(card.time === null && card.clarifications.some((c) => c.field === "date"));
    const times = card.clarifications.find((c) => c.field === "time")?.options;
    check(
      times?.length === 2 && times[0] === String(h % 12).padStart(2, "0") + ":00" &&
        times[1] === String(h % 12 + 12) + ":00",
    );
  });
}
for (const day of ["today", "tomorrow"]) {
  for (
    const [phrase, clock] of [
      ["12 AM", "00:00"],
      ["12 PM", "12:00"],
      ["1 pm", "13:00"],
      ["6:45 pm", "18:45"],
      ["11:59 PM", "23:59"],
      ["9:05 AM", "09:05"],
    ]
  ) {
    Deno.test("recover move from wrong draft " + day + " " + phrase, async () => {
      const r = await simulate("Move Gym to " + day + " at " + phrase, { tasks: [draft] }, {
        intent: "edit",
      });
      const p = r.proposals[0];
      check(
        r.tasks.length === 0 && r.proposals.length === 1 && p.task_ref === "t2" &&
          p.change.action === "reschedule" && p.change.time === clock &&
          p.change.date_expression === day,
      );
    });
  }
}
for (
  const request of [
    "Delete task Buy milk",
    "Please delete Buy milk",
    "Erase Buy milk",
    "Can you remove Buy milk?",
    "Remove Buy milk from my list",
    "Would you please delete the task Buy milk",
    "Delete my tasks",
    "Remove all tasks",
  ]
) {
  Deno.test("no substitute completion for " + request, async () => {
    const r = await simulate(request, { proposals: [completion], tasks: [draft] });
    check(
      !r.proposals.length && !r.tasks.length && r.message.includes("confirm deletion yourself"),
    );
  });
}
for (
  const [name, change] of Object.entries({
    rename: { action: "edit", title: "Milk and bread" },
    advance: { action: "reschedule", date_expression: "today", time: "17:30" },
    finish: { action: "complete" },
    undo: { action: "reopen" },
    alarm: { action: "set_reminder", reminder_type: "alarm" },
    notification: { action: "set_reminder", reminder_type: "notification" },
    clear: { action: "clear_reminder" },
    dateOnly: { action: "reschedule", date_expression: "tomorrow" },
  })
) {
  Deno.test("proposal retains reviewed fields " + name, async () => {
    const r = await simulate(name + " for Buy milk", { proposals: [{ task_ref: "t1", change }] }, {
      intent: "edit",
    });
    check(!r.tasks.length && r.proposals.length === 1 && r.proposals[0].task_ref === "t1");
    for (const [key, val] of Object.entries(change)) {
      check(Reflect.get(r.proposals[0].change, key) === val);
    }
  });
}
for (
  const [name, raw, code] of [
    ["unknown task", { proposals: [{ ...completion, task_ref: "t3" }] }, "invented_ref"],
    ["repeated target", { proposals: [completion, completion] }, "duplicate_ref"],
    ["duplicate draft", { tasks: [draft, draft] }, "duplicate_draft"],
    ["empty title", { tasks: [{ ...draft, title: "  " }] }, "invalid_model_output"],
    ["invalid clock", { tasks: [{ ...draft, time: "25:61" }] }, "invalid_model_output"],
    [
      "delete",
      { proposals: [{ task_ref: "t1", change: { action: "delete" } }] },
      "invalid_model_output",
    ],
    ["invented field", { commands: ["delete"] }, "invalid_model_output"],
    ["stray owner", { tasks: [{ ...draft, owner: "other" }] }, "invalid_model_output"],
    [
      "invalid reference",
      { proposals: [{ ...completion, task_ref: "t0" }] },
      "invalid_model_output",
    ],
    ["oversized batch", {
      tasks: Array.from({ length: 21 }, (_, i) => ({ ...draft, draft_id: String(i) })),
    }, "invalid_model_output"],
    ["bad reminder", { tasks: [{ ...draft, reminder_type: "call" }] }, "invalid_model_output"],
    ["mixed batch limit", {
      tasks: Array.from({ length: 20 }, (_, i) => ({ ...draft, draft_id: String(i) })),
      proposals: [completion],
    }, "item_limit"],
  ] as const
) {
  Deno.test("reject " + name, async () => {
    try {
      await simulate("What should I do?", raw);
    } catch (e) {
      check(e instanceof HttpProblem && e.code === code);
      return;
    }
    throw Error("Invalid model output accepted");
  });
}
for (
  const [locale, text, title] of [
    ["hi-IN", "कल किताब लौटानी है", "किताब लौटानी है"],
    ["bn-IN", "আগামীকাল দুধ কিনব", "দুধ কেনা"],
    ["ta-IN", "நாளை பால் வாங்கவும்", "பால் வாங்கவும்"],
    ["ur-IN", "کل دودھ خریدنا ہے", "دودھ خریدنا"],
    ["te-IN", "రేపు పాలు కొనాలి", "పాలు కొనాలి"],
    ["ml-IN", "നാളെ പാൽ വാങ്ങണം", "പാൽ വാങ്ങണം"],
    ["kn-IN", "ನಾಳೆ ಹಾಲು ಖರೀದಿಸಿ", "ಹಾಲು ಖರೀದಿಸಿ"],
    ["pa-IN", "ਕੱਲ੍ਹ ਦੁੱਧ ਖਰੀਦੋ", "ਦੁੱਧ ਖਰੀਦੋ"],
  ]
) {
  Deno.test("preserve Unicode during draft review " + locale, async () => {
    const r = await simulate(text, { tasks: [{ ...draft, title, date_expression: "tomorrow" }] }, {
      intent: "extract",
      spokenLocale: locale,
      allowProposals: false,
      tasks: [],
    });
    check(
      r.tasks.length === 1 && r.tasks[0].title === title &&
        r.tasks[0].date_expression === "tomorrow" && !r.proposals.length,
    );
  });
}
