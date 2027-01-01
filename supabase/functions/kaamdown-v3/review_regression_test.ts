import { reviewProviderReply } from "./review.ts";
import { buildProviderMessages, type ProviderPromptInput } from "./providers.ts";

const input: ProviderPromptInput = {
  userText: "Buy flowers today at 8",
  intent: "extract",
  allowProposals: false,
  outputLanguage: "English",
  spokenLocale: "en-IN",
  localDate: "2026-12-31",
  localTime: "00:20",
  timeZone: "Asia/Kolkata",
  planning: false,
};
const card = { draft_id: "d1", title: "Buy flowers", date_expression: "today", time: "08:00" };
const copy = {
  ...card,
  draft_id: "d2",
  title: " buy   FLOWERS ",
  date_expression: input.localDate,
};
function check(value: unknown, reason: string) {
  if (!value) throw new Error(reason);
}

Deno.test("Duplicate content cannot bypass clock clarification or restore expired times", () => {
  const raw = { message: "Draft ready", tasks: [card, copy] };
  const early = reviewProviderReply(raw, input);
  check(early.tasks.length === 1 && early.tasks[0].draft_id === "d1", "expected one card");
  check(
    early.tasks[0].time === null &&
      early.tasks[0].clarifications[0].options.join() === "08:00,20:00",
    "guessed hour",
  );
  const afternoon = reviewProviderReply(raw, { ...input, localTime: "08:00" });
  check(afternoon.tasks.length === 1 && afternoon.tasks[0].time === "20:00", "expired AM");
  const late = reviewProviderReply(raw, { ...input, localTime: "23:59" });
  check(
    !late.tasks.length && !late.proposals.length && late.message.includes("future"),
    "expired PM",
  );
});

Deno.test("Keep intentional repeats, distinct details and strict draft ID validation", () => {
  for (
    const different of [{ notes: "Blue" }, { date_expression: "tomorrow" }, { time: "09:00" }, {
      reminder_type: "alarm",
    }, { clarifications: [{ field: "time", question: "When?", input_type: "text" }] }]
  ) {
    const result = reviewProviderReply({
      message: "Review",
      tasks: [card, { ...copy, ...different }],
    }, input);
    check(result.tasks.length === 2, "discarded different content");
  }
  const explicit = reviewProviderReply({ message: "Review", tasks: [card, copy] }, {
    ...input,
    userText: "Add this twice",
  });
  check(explicit.tasks.length === 2, "lost explicit copies");
  let rejected = false;
  try {
    reviewProviderReply({ message: "Review", tasks: [card, card] }, input);
  } catch {
    rejected = true;
  }
  check(rejected, "duplicate ID bypassed validation");
});

Deno.test("A contradictory or missing source cannot become a copy or an edit", () => {
  for (
    const verb of ["move", "shift", "change", "push", "bump", "delay", "postpone", "reschedule"]
  ) {
    const context = {
      ...input,
      intent: "assistant" as const,
      allowProposals: true,
      userText: verb + " Buy flowers from 7pm to today at 11pm",
    };
    for (const due_time of [null, "22:00"]) {
      const tasks = [{ ref: "t1", title: card.title, due_date: input.localDate, due_time }];
      for (
        const response of [{ tasks: [card] }, {
          proposals: [{ task_ref: "t1", change: { action: "reschedule", time: "23:00" } }],
        }]
      ) {
        const r = reviewProviderReply({ message: "Review", ...response }, { ...context, tasks });
        check(!r.tasks.length && !r.proposals.length, "moved mismatched source");
      }
    }
  }
});

Deno.test("Negative instructions, alert details and review language survive provider mistakes", () => {
  const raw = { message: "दो कार्य बनाए गए हैं।", tasks: [{ ...card, reminder_type: "alarm" }] };
  const negative = reviewProviderReply(raw, {
    ...input,
    userText: "Buy flowers today at 8am. No alarm.",
    outputLanguage: "Hindi",
  });
  check(negative.tasks.length === 1 && !negative.tasks[0].reminder_type, "unwanted alarm");
  check(negative.message.includes("पुष्टि") && !negative.message.includes("बनाए गए"), "false claim");
  const bengali = reviewProviderReply(raw, { ...input, outputLanguage: "Bengali" });
  check(bengali.message.includes("নিশ্চিত"), "wrong language");
  const blocked = reviewProviderReply(raw, { ...input, userText: "Do not modify Buy flowers." });
  check(!blocked.tasks.length && !blocked.proposals.length, "negated edit");
});

Deno.test("PICO-106 never suggests deletion when the user forbids a change", () => {
  const context = { ...input, intent: "assistant" as const };
  for (
    const [userText, message] of [
      ["Never complete Pay bill please.", "You can delete it manually in the Tasks app."],
      ["Don't modify the booking.", "You can remove it from Tasks."],
      ["Do not delete the booking.", "Understood."],
    ]
  ) {
    const reply = reviewProviderReply({ message }, { ...context, userText });
    check(reply.message === "Your tasks are unchanged.", "unexpected deletion advice");
    check(!reply.tasks.length && !reply.proposals.length, "unexpected change");
  }
  const guidance = reviewProviderReply({ message: "Done" }, {
    ...context,
    userText: "Delete Dentist please.",
  });
  check(guidance.message.includes("confirm deletion yourself"), "lost deletion guidance");
});

const hindi = {
  ...input,
  userText: "Kal subah 9 baje post office jaana hai. Aaj shaam 6 baje plants ko paani dena hai",
  outputLanguage: "Hindi",
  spokenLocale: "hi-IN",
};
const errands = [
  { draft_id: "d1", title: "Post office visit", date_expression: "tomorrow", time: "09:00" },
  { draft_id: "d2", title: "Water the plants", date_expression: "today", time: "18:00" },
];

Deno.test("PICO-022 Hindi review cannot silently approve English-only action titles", () => {
  const r = reviewProviderReply({ message: "Review", tasks: errands }, hindi);
  check(
    r.tasks.length === 2 &&
      r.tasks.every((d, i) =>
        d.time === errands[i].time && d.date_expression === errands[i].date_expression
      ),
    "changed schedule",
  );
  check(
    r.tasks.every((d) =>
      d.clarifications.some((c) => c.field === "title" && /[अ-ह]/.test(c.question))
    ),
    "missed wrong-language title",
  );
  check(
    buildProviderMessages(hindi)[0].content.includes("Devanagari"),
    "no instruction for Roman Hindi",
  );
});

Deno.test("Keep names in mixed Hindi titles and question only the mismatched draft", () => {
  const tasks = [{ ...errands[0], title: "Ali को फ़ोन करना" }, errands[1]];
  const r = reviewProviderReply({ message: "Review", tasks }, hindi);
  check(r.tasks[0].title === tasks[0].title && !r.tasks[0].clarifications.length, "lost name");
  check(r.tasks[1].clarifications[0]?.field === "title", "missing question");
  const english = reviewProviderReply({ message: "Review", tasks: errands }, {
    ...hindi,
    outputLanguage: "English",
  });
  check(
    english.tasks.every((t) => !t.clarifications.length),
    "used speech locale as output preference",
  );
});

const agenda: ProviderPromptInput = {
  ...input,
  intent: "summary",
  userText: "List my tasks for tomorrow.",
  tasks: [
    { ref: "t1", title: "Buy chocolate", due_date: input.localDate, due_time: "22:00" },
    { ref: "t2", title: "Gym", due_date: "2027-01-01", due_time: "19:00" },
    { ref: "t3", title: "Dentist", due_date: "2027-01-01", due_time: "18:00" },
    { ref: "t4", title: "Pay bill", due_date: "2026-12-30", due_time: "12:00" },
    { ref: "t5", title: "Buy milk", due_date: "2027-01-01", due_time: "08:00", done: true },
  ],
};
Deno.test("PICO-090 tomorrow lists derive their times and membership from shared context", () => {
  const r = reviewProviderReply({ message: "Gym\nDentist" }, agenda);
  check(r.message === "18:00 · Dentist\n19:00 · Gym", "missing or wrong scheduled times");
  check(
    !r.tasks.length && !r.proposals.length && !r.memory_suggestions.length,
    "not a read-only result",
  );
});
Deno.test("Day summaries preserve untimed and repeated titles and exclude unrelated tasks", () => {
  const tasks = [...agenda.tasks!, {
    ref: "t6",
    title: "Gym",
    due_date: "2027-01-01",
    due_time: "07:30",
  }, { ref: "t7", title: "Pack", due_date: "2027-01-01" }];
  const r = reviewProviderReply({ message: "Gym at 8 and buy milk" }, { ...agenda, tasks });
  check(r.message === "07:30 · Gym\n18:00 · Dentist\n19:00 · Gym\nPack", "incorrect list");
  const today = reviewProviderReply({ message: "Buy chocolate" }, {
    ...agenda,
    userText: "What is due today and open?",
  });
  check(today.message === "22:00 · Buy chocolate", "lost today's time");
  const targeted = reviewProviderReply({ message: "Gym at 19:00" }, {
    ...agenda,
    userText: "What time is Gym tomorrow?",
  });
  check(targeted.message === "Gym at 19:00", "expanded targeted question");
});

Deno.test("Empty and long shared lists never invent tasks or cut a title in half", () => {
  const message = "Gym at 11";
  const empty = reviewProviderReply({ message }, { ...agenda, tasks: [] });
  check(empty.message === "No tasks were shared with Pico.", "invented a task");
  const tasks = Array.from({ length: 20 }, (_, i) => ({
    ref: "t" + (i + 1),
    due_date: "2027-01-01",
    title: "Errand " + i + "x".repeat(88),
  }));
  const r = reviewProviderReply({ message }, { ...agenda, tasks });
  const lines = r.message.split("\n");
  check(r.message.length <= 1200 && lines.pop() === "…", "missing limit or marker");
  check(lines.length > 0 && lines.every((l, i) => l === tasks[i].title), "partial title");
});

Deno.test("Hindi review preserves an existing title question and owner-supplied titles", () => {
  const q = { field: "title", input_type: "text", question: "कौन सा काम?", options: [] };
  const tasks = [{ ...errands[0], clarifications: [q] }, errands[1]];
  const r = reviewProviderReply({ message: "Review", tasks }, {
    ...hindi,
    tasks: [{ ref: "t1", title: errands[1].title }],
  });
  check(
    r.tasks[0].clarifications.length === 1 && r.tasks[0].clarifications[0].question === q.question,
    "overwrote question",
  );
  check(!r.tasks[1].clarifications.length, "changed an existing title");
});

const ticket = {
  ...card,
  title: "Book train ticket",
  date_expression: "2027-01-06",
  time: "15:00",
  reminder_type: "notification",
};
const bill = { ...card, draft_id: "d2", title: "File the bill", time: "18:00" };
const friday = {
  ...input,
  userText: "Book a train ticket on Friday at 3pm. Also file the bill today at 6pm, no reminder.",
};
Deno.test("PICO-006 resolves Friday across New Year regardless of draft order", () => {
  for (const tasks of [[ticket, bill], [bill, ticket]]) {
    const out = reviewProviderReply({ message: "Review", tasks }, friday);
    const t = out.tasks.find((d) => d.draft_id === "d1")!;
    const b = out.tasks.find((d) => d.draft_id === "d2")!;
    check(
      t.date_expression === "2027-01-01" && t.time === "15:00" && !t.reminder_type,
      "wrong Friday or invented reminder",
    );
    check(b.date_expression === "today" && b.time === "18:00" && !b.reminder_type, "changed bill");
  }
});
Deno.test("Explicit weekday follows local calendar across leap day and preserves other alerts", () => {
  const out = reviewProviderReply({
    message: "Review",
    tasks: [ticket, { ...bill, reminder_type: "alarm" }],
  }, {
    ...input,
    localDate: "2024-02-27",
    userText:
      "Book train ticket on Thursday at 3pm. Also file the bill today at 6pm with an alarm.",
  });
  check(
    out.tasks[0].date_expression === "2024-02-29" && out.tasks[1].reminder_type === "alarm",
    "wrong day or lost other alarm",
  );
});
Deno.test("Do not reinterpret ambiguous weekdays, corrections or unrelated drafts", () => {
  for (
    const userText of [
      "Book train ticket next Friday at 3pm",
      "Book train ticket on Friday at 3pm, actually Saturday",
      "Buy milk on Friday at 3pm",
    ]
  ) {
    const out = reviewProviderReply({ message: "Review", tasks: [ticket] }, { ...input, userText });
    check(out.tasks[0].date_expression === ticket.date_expression, "guessed weekday");
  }
});

Deno.test("All seven weekdays use the upcoming local date and preserve minutes", () => {
  const names = ["Thursday", "Friday", "Saturday", "Sunday", "Monday", "Tuesday", "Wednesday"];
  const dates = [
    "2026-12-31",
    "2027-01-01",
    "2027-01-02",
    "2027-01-03",
    "2027-01-04",
    "2027-01-05",
    "2027-01-06",
  ];
  for (const [i, name] of names.entries()) {
    const out = reviewProviderReply({ message: "Review", tasks: [{ ...ticket, time: "12:15" }] }, {
      ...input,
      userText: "Book train ticket on " + name + " at 12:15 pm",
    });
    check(out.tasks[0].date_expression === dates[i] && out.tasks[0].time === "12:15", name);
  }
});

const follow: ProviderPromptInput = {
  ...input,
  intent: "assistant",
  allowProposals: true,
  userText: "Regarding Clean the desk: Actually 4 PM, same day.",
  recentTurns: [{ role: "user", text: "Clean the desk tomorrow at 3pm." }, {
    role: "assistant",
    text: "Please review Clean the desk for tomorrow at 3pm.",
  }],
};
const wrongDay = {
  message: "Cleaning the desk today",
  tasks: [{ ...card, title: "Clean the desk", time: "16:00" }],
};
Deno.test("PICO-079 time-only correction retains the user's day in card and message", () => {
  const r = reviewProviderReply(wrongDay, follow);
  check(
    r.tasks.length === 1 && r.tasks[0].date_expression === "tomorrow" &&
      r.tasks[0].time === "16:00" && !r.message.includes("today"),
    "shifted day",
  );
});
Deno.test("Same-day corrections cannot borrow another task's date or infer from assistant text alone", () => {
  for (
    const recentTurns of [[], follow.recentTurns!.slice(1), [{
      role: "user" as const,
      text: "Water plants tomorrow at 3pm.",
    }]]
  ) {
    const r = reviewProviderReply(wrongDay, { ...follow, recentTurns });
    check(!r.tasks.length && !r.proposals.length, "guessed date");
  }
});

Deno.test("PICO-040 Telugu requires each new title in the selected language", () => {
  const telugu = {
    ...hindi,
    outputLanguage: "Telugu",
    spokenLocale: "te-IN",
    userText: "రేపు ఉదయం 9 గంటలకు పోస్టాఫీసుకు వెళ్లాలి. ఈ రోజు సాయంత్రం 6 గంటలకు మొక్కలకు నీరు పోయాలి",
  };
  const wrong = reviewProviderReply({ message: "Review", tasks: errands }, telugu);
  check(
    wrong.tasks.length === 2 &&
      wrong.tasks.every((t, i) =>
        t.time === errands[i].time &&
        t.clarifications.some((q) => q.field === "title" && /[అ-హ]/.test(q.question))
      ),
    "missed Telugu title",
  );
  const correct = reviewProviderReply({
    message: "Review",
    tasks: [{ ...errands[0], title: "పోస్టాఫీసుకు వెళ్లాలి" }, { ...errands[1], title: "మొక్కలకు నీరు పోయాలి" }],
  }, telugu);
  check(correct.tasks.every((t) => !t.clarifications.length), "rejected Telugu");
  check(buildProviderMessages(telugu)[0].content.includes("Telugu script"), "missing instruction");
});

Deno.test("PICO-089 overdue includes dates and times and matches local clock boundaries", () => {
  const tasks = [
    ...agenda.tasks!,
    { ref: "t6", title: "Early", due_date: input.localDate, due_time: "00:19" },
    { ref: "t7", title: "Now", due_date: input.localDate, due_time: "00:20" },
    { ref: "t8", title: "Anytime", due_date: input.localDate },
    { ref: "t9", title: "Done", due_date: "2026-12-28", done: true },
  ];
  const r = reviewProviderReply({ message: "Pay bill" }, {
    ...agenda,
    tasks,
    userText: "What is overdue?",
  });
  check(
    r.message === "2026-12-30 12:00 · Pay bill\n2026-12-31 00:19 · Early" && !r.tasks.length &&
      !r.proposals.length,
    "overdue dates or times",
  );
  const earlier = reviewProviderReply({ message: "Early" }, {
    ...agenda,
    tasks,
    userText: "Which tasks were due before today?",
  });
  check(earlier.message === "2026-12-28 · Done\n2026-12-30 12:00 · Pay bill", "before today");
  const done = reviewProviderReply({ message: "Buy milk" }, {
    ...agenda,
    userText: "Which tasks are complete?",
  });
  check(done.message === "2027-01-01 08:00 · Buy milk", "completed time");
});

Deno.test("A leave-alone follow-up permits a list but never a draft or pending change", () => {
  const list = {
    ...follow,
    userText: "Regarding Clean the desk: Leave that one alone. Just show the list.",
    tasks: agenda.tasks,
  };
  const draft = reviewProviderReply(wrongDay, list);
  check(!draft.tasks.length, "unexpected draft");
  const edit = reviewProviderReply({
    message: "Done",
    proposals: [{ task_ref: "t1", change: { action: "complete" } }],
  }, list);
  check(!edit.proposals.length, "unexpected edit");
  const good = reviewProviderReply({ message: "Dentist at 18:00" }, list);
  check(
    good.message.includes("Dentist") && good.message.includes("Pay bill") &&
      !good.message.includes("Buy milk"),
    "lost open tasks",
  );
});

Deno.test("PICO-034 and other localized reviews require native action text while preserving names", () => {
  for (
    const [outputLanguage, title] of [["Urdu", "Ali کو فون کرنا"], ["Bengali", "Ali কে ফোন করা"], [
      "Marathi",
      "Ali ला फोन करणे",
    ], ["Tamil", "Ali ஐ அழைக்கவும்"]]
  ) {
    const ctx = { ...hindi, outputLanguage };
    const r = reviewProviderReply({
      message: "Review",
      tasks: [{ ...errands[0], title }, errands[1]],
    }, ctx);
    check(
      r.tasks.length === 2 && !r.tasks[0].clarifications.length &&
        r.tasks[1].clarifications[0]?.field === "title",
      outputLanguage,
    );
    check(
      buildProviderMessages(ctx)[0].content.includes(outputLanguage + " script"),
      "missing language hint",
    );
  }
});

Deno.test("PICO-100 exact show-me lookup includes clocks without unrelated tasks", () => {
  const ctx = {
    ...agenda,
    intent: "assistant" as const,
    userText: "Show me Buy chocolate please.",
  };
  const r = reviewProviderReply({ message: "Buy chocolate" }, ctx);
  check(
    r.message === "2026-12-31 22:00 · Buy chocolate" && !r.tasks.length && !r.proposals.length,
    "missing clock",
  );
  const repeated = reviewProviderReply({ message: "Gym" }, {
    ...ctx,
    userText: "Show me Gym.",
    tasks: [...agenda.tasks!, {
      ref: "t6",
      title: "Gym",
      due_date: input.localDate,
      due_time: "16:00",
    }],
  });
  check(repeated.message === "2026-12-31 16:00 · Gym\n2027-01-01 19:00 · Gym", "repeated titles");
  const partial = reviewProviderReply({ message: "Which task?" }, {
    ...ctx,
    userText: "Show me Buy.",
  });
  check(partial.message === "Which task?", "partial match exposed unrelated task");
});

Deno.test("Equivalent cards cannot block weekday or same-day schedule checks", () => {
  const duplicate = { ...ticket, draft_id: "extra", title: "  BOOK   TRAIN ticket " };
  const r = reviewProviderReply({ message: "Review", tasks: [ticket, bill, duplicate] }, friday);
  check(
    r.tasks.length === 2 && r.tasks[0].date_expression === "2027-01-01" &&
      !r.tasks[0].reminder_type,
    "duplicate blocked Friday correction",
  );
  const f = reviewProviderReply({
    message: "Review",
    tasks: [wrongDay.tasks[0], { ...wrongDay.tasks[0], draft_id: "copy" }],
  }, follow);
  check(
    f.tasks.length === 1 && f.tasks[0].date_expression === "tomorrow" &&
      f.tasks[0].time === "16:00",
    "duplicate blocked time correction",
  );
});

Deno.test("PICO-016 match a dropped possessive only for an unambiguous schedule", () => {
  const request = {
    ...friday,
    userText:
      "Renew my library card on Friday at 3pm. Also file the bill today at 6pm, no reminder.",
  };
  const library = { ...ticket, title: "Renew library card", date_expression: "Friday" };
  const r = reviewProviderReply({ message: "Review", tasks: [library, bill] }, request);
  check(
    r.tasks[0].date_expression === "2027-01-01" && !r.tasks[0].reminder_type,
    "missed shortened title",
  );
  const other = {
    ...library,
    draft_id: "d3",
    title: "Renew my library card",
    date_expression: "2027-01-02",
  };
  const ambiguous = reviewProviderReply({ message: "Review", tasks: [library, other] }, {
    ...request,
    userText: "Renew my library card on Friday at 3pm. Also renew library card on Saturday at 3pm.",
  });
  check(
    ambiguous.tasks.length === 2 && ambiguous.tasks[1].date_expression === "2027-01-02",
    "merged distinct cards",
  );
});

Deno.test("PICO-011 an alarm instruction belongs to the errand in either card order", () => {
  const request = {
    ...input,
    userText: "Call the optician tomorrow morning at 9 and remind me with an alarm.",
  };
  const real = { ...card, title: "Call the optician", date_expression: "tomorrow", time: "09:00" };
  const extra = {
    ...real,
    draft_id: "d2",
    title: "Remind me with an alarm",
    reminder_type: "alarm",
  };
  for (const tasks of [[real, extra], [extra, real], [real]]) {
    const r = reviewProviderReply({ message: "Review", tasks }, request);
    check(
      r.tasks.length === 1 && r.tasks[0].title === real.title &&
        r.tasks[0].reminder_type === "alarm" && r.tasks[0].time === "09:00",
      "alarm became an errand",
    );
  }
  for (
    const other of [{ ...extra, title: "Check alarm" }, { ...extra, time: "10:00" }, {
      ...extra,
      notes: "Different details",
    }]
  ) {
    const r = reviewProviderReply({ message: "Review", tasks: [real, other] }, request);
    check(r.tasks.length === 2, "lost distinct card");
  }
});
