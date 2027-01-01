import { callCloudflareStructured } from "./cloudflare.ts";
import { callGroqStructured } from "./groq.ts";
import { type AiAction, AssistantReplySchema } from "./contracts.ts";
import { buildProviderMessages } from "./providers.ts";

const task = { ref: "t1", title: "Pack telescope" };
const draft = { draft_id: "d1", title: task.title, date_expression: "tomorrow", time: "16:00" };
const change = { task_ref: "t1", change: { action: "complete" } };
const input = {
  localDate: "2026-12-29",
  localTime: "12:00",
  timeZone: "Asia/Kolkata",
  outputLanguage: "English",
  spokenLocale: "en-IN",
  planning: false,
};

function check(ok: unknown, message: string): asserts ok {
  if (!ok) throw new Error(message);
}

// Feed the same synthetic provider response through both real parsers without any network.
async function review(
  userText: string,
  response: Record<string, unknown>,
  intent: AiAction = "extract",
  tasks: typeof task[] = [],
) {
  const prompt = { ...input, userText, intent, tasks, allowProposals: tasks.length > 0 };
  const content = JSON.stringify({ message: "Draft ready.", ...response });
  const send: typeof fetch = () =>
    Promise.resolve(Response.json({ choices: [{ message: { content } }] }));
  const primary = await callGroqStructured(prompt, "fixture", send);
  const secondary = await callCloudflareStructured(prompt, "fixture", "fixture", send);
  check(JSON.stringify(primary.reply) === JSON.stringify(secondary.reply), "provider mismatch");
  return AssistantReplySchema.parse(primary.reply);
}

Deno.test("the provider can distinguish an edit from creating a new task", () => {
  const prompt = { ...input, userText: "Move it", allowProposals: true, intent: "edit" as const };
  const system = buildProviderMessages(prompt)[0].content;
  check(
    system !== buildProviderMessages({ ...prompt, intent: "assistant" })[0].content,
    "edit mode was dropped",
  );
  check(system.includes("proposals"), "edit mode must explain how to propose a change");
});

Deno.test("inquiries never turn into drafts or substitute edits on either provider", async () => {
  for (
    const text of [
      "Summarise today",
      "Don't change anything, just show me my schedule",
      "I want you to delete Pack telescope",
      "দুধ কেনার কাজটি মুছে দাও।",
      "میرا کام حذف کر دو",
      "What do I have scheduled?",
    ]
  ) {
    const result = await review(
      text,
      { message: "I have saved it", tasks: [draft], proposals: [change] },
      "assistant",
      [task],
    );
    check(result.tasks.length + result.proposals.length === 0, "inappropriate change");
    check(!result.message.includes("saved it"), "premature success");
  }
  const summary = await review("Summarise today", { tasks: [draft] }, "summary");
  check(summary.tasks.length === 0 && summary.proposals.length === 0, "summary created a task");
});

Deno.test("provider references and premature Bengali success stay out of review", async () => {
  const result = await review("নতুন কাজ", { message: "দুটি নতুন কাজ তৈরি করা হলো।", tasks: [draft] });
  check(result.tasks.length === 1 && !result.message.includes("তৈরি করা হলো"), "premature success");
  const info = await review(
    "Show my tasks",
    { message: "Pack telescope (t1) at 12:30" },
    "summary",
    [task],
  );
  check(info.message === "Pack telescope at 12:30", "internal reference exposed");
});

Deno.test("an ambiguous bare hour needs AM and PM choices before saving", async () => {
  for (const [hour, am, pm] of [["7", "07:00", "19:00"], ["12", "00:00", "12:00"]]) {
    const result = await review("Call the shop tomorrow at " + hour + ".", {
      message: "I picked " + am,
      tasks: [{
        ...draft,
        title: "Call the shop",
        time: am,
        clarifications: [
          {
            field: "reminder_type",
            input_type: "single_choice",
            question: "Notify?",
            options: ["alarm", "none"],
          },
        ],
      }],
    });
    const card = result.tasks[0];
    check(card.time === null && !result.message.includes(am), "guessed hour");
    check(
      card.clarifications.find((c) => c.field === "time")?.options.join() === [am, pm].join(),
      "options",
    );
    check(card.clarifications.some((c) => c.field === "reminder_type"), "lost reminder question");
  }
});

Deno.test("explicit day parts, corrections, and multiple tasks keep their times", async () => {
  for (
    const phrase of [
      "at 4 PM",
      "at 16:00",
      "tomorrow afternoon at 4",
      "at 3, actually 4 PM",
    ]
  ) {
    const result = await review("Call the shop " + phrase, { tasks: [draft] });
    check(result.tasks[0].time === draft.time, "overrode explicit time");
  }
  const early = await review("Call the shop at 04:00", { tasks: [{ ...draft, time: "04:00" }] });
  check(early.tasks[0].time === "04:00", "overrode 24-hour time");
  const two = await review("Read at 4 and call at 7.", {
    tasks: [draft, { ...draft, draft_id: "d2", time: "19:00" }],
  });
  check(two.tasks[0].time === "16:00" && two.tasks[1].time === "19:00", "mixed unrelated drafts");
});

Deno.test("a missing day and uncertain hour require two distinct answers, within the schema", async () => {
  const result = await review("I am supposed to call at 7.", {
    tasks: [{ draft_id: "d", title: "Call" }],
  });
  const fields = result.tasks[0].clarifications.map((c) => c.field).sort();
  check(fields.join() === "date,time", "missing question or duplicate");
  const blocked = await review("Call at 7.", {
    tasks: [{
      ...draft,
      clarifications: ["date", "reminder_type", "title", "task_ref"].map(
        (field) => ({ field, question: "Which?", input_type: "text" }),
      ),
    }],
  });
  check(!blocked.tasks.length && !blocked.proposals.length, "question limit exceeded");
});

Deno.test("a forward-looking Hinglish morning alarm keeps both day and alarm in review", async () => {
  for (
    const fields of [{ date_expression: null, reminder_type: "alarm" }, {
      date_expression: "tomorrow",
      reminder_type: null,
    }, { date_expression: "kal", reminder_type: "notification" }]
  ) {
    const result = await review(
      "Kal subah 9 baje library ki books return karna hai, alarm laga dena.",
      {
        tasks: [{ ...draft, ...fields, time: "09:00" }],
      },
    );
    const card = result.tasks[0];
    check(card.date_expression === "tomorrow" && card.reminder_type === "alarm", "alarm details");
    check(card.time === "09:00" && card.clarifications.length === 0, "conflicting questions");
  }
});

Deno.test("negated or hypothetical alarms never trigger an alarm repair", async () => {
  for (
    const phrase of [
      "alarm mat laga dena",
      "alarm nahi lagana",
      "alarm laga dena?",
      "alarm laga tha",
    ]
  ) {
    const result = await review("Kal subah 9 baje library, " + phrase, {
      tasks: [{ ...draft, time: "09:00" }],
    });
    check(!result.tasks[0].reminder_type, "invented alarm");
  }
});

Deno.test("a single exact move can only reschedule the original, never create a copy", async () => {
  for (const intent of ["edit", "assistant"] as const) {
    const result = await review(
      "Move Pack telescope to tomorrow at 4 PM.",
      { tasks: [draft] },
      intent,
      [task],
    );
    check(result.tasks.length === 0 && result.proposals.length === 1, "duplicate draft");
    const p = result.proposals[0];
    check(
      p.task_ref === "t1" && p.change.action === "reschedule" && p.change.time === "16:00" &&
        p.change.date_expression === "tomorrow",
      "incorrect move",
    );
  }
});

Deno.test("an uncertain edit asks instead of inserting or guessing a target", async () => {
  for (const targets of [[], [task, { ...task, ref: "t2" }], [{ ...task, title: "Other" }]]) {
    const result = await review(
      "Move Pack telescope to tomorrow at 4 PM.",
      { tasks: [draft] },
      "edit",
      targets,
    );
    check(
      !result.tasks.length && !result.proposals.length && result.message !== "Draft ready.",
      "unsafe edit",
    );
  }
  const vague = await review("Change my plans", { tasks: [draft] }, "edit", [task]);
  check(!vague.tasks.length && !vague.proposals.length, "edit created a copy");
  const missing = await review(
    "Move Pack telescope to today at 4 PM.",
    { tasks: [draft] },
    "assistant",
  );
  check(!missing.tasks.length && !missing.proposals.length, "no context must not produce a copy");
  const ambiguous = await review(
    "Move Pack telescope to tomorrow at 4.",
    {
      proposals: [{ task_ref: "t1", change: { action: "reschedule", time: "04:00" } }],
    },
    "assistant",
    [task],
  );
  check(!ambiguous.proposals.length && ambiguous.message.includes("AM or PM"), "uncertain move");
});

Deno.test("a request to delete must never produce a substitute change or claim success", async () => {
  for (
    const text of [
      "Delete Pack telescope from my list.",
      "Please delete the task Pack telescope",
      "Can you remove Pack telescope?",
      "Please delete it.",
    ]
  ) {
    const result = await review(
      text,
      { message: "I have deleted it.", proposals: [change] },
      "assistant",
      [task],
    );
    check(
      !result.tasks.length && !result.proposals.length && !result.message.includes("deleted it"),
      "unsafe substitute",
    );
  }
  const reminder = await review(
    "Remove the reminder for Pack telescope.",
    {
      proposals: [{ task_ref: "t1", change: { action: "clear_reminder" } }],
    },
    "assistant",
    [task],
  );
  check(reminder.proposals[0]?.change.action === "clear_reminder", "blocked a reminder edit");
  const file = await review("Remind me to delete old files tomorrow.", { tasks: [draft] });
  check(file.tasks.length === 1, "blocked a valid new task");
});

Deno.test("shift from/to commands reschedule and bare 'today at 8' avoids past AM", async () => {
  const choco = { ref: "t1", title: "Buy chocolate", due_date: "2026-12-29", due_time: "22:00" };
  const moved = await review(
    "shift Buy chocolate task from 10pm to today at 11pm",
    {
      message: "Draft ready.",
      tasks: [{ ...draft, title: "Buy chocolate", date_expression: "today", time: "23:00" }],
    },
    "assistant",
    [choco],
  );
  check(
    moved.proposals.length === 1 &&
      moved.proposals[0].task_ref === "t1" &&
      moved.proposals[0].change.action === "reschedule" &&
      moved.proposals[0].change.time === "23:00" &&
      moved.tasks.length === 0,
    "shift command should propose reschedule instead of new draft",
  );

  // At 12:00 localTime, "today at 8" must resolve directly to 20:00 (not past 08:00).
  const todayEight = await review("I need to buy flowers today at 8", {
    message: "Draft ready.",
    tasks: [{ ...draft, title: "Buy flowers", date_expression: "today", time: "08:00" }],
  });
  check(
    todayEight.tasks.length === 1 &&
      todayEight.tasks[0].date_expression === "today" &&
      todayEight.tasks[0].time === "20:00",
    "today at 8 after 8 AM should pick upcoming 20:00",
  );
});
