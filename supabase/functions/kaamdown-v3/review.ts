import {
  type AssistantReply,
  AssistantReplySchema,
  validateReplyAgainstContext,
} from "./contracts.ts";
import type { ProviderPromptInput } from "./providers.ts";

function answer(message: string): AssistantReply {
  return { message, tasks: [], proposals: [], memory_suggestions: [] };
}

function isTaskDeletion(text: string): boolean {
  if (/^(?:remind me to|add a task to|i need to)\s+(?:delete|remove|erase)\b/i.test(text)) {
    return false;
  }
  if (
    /\b(?:remove|clear|delete|turn off)\s+(?:the |my )?(?:reminder|notification|alarm)\b/i.test(
      text,
    )
  ) return false;
  if (
    /\b(?:clear (?:all|my|completed)|wipe (?:all|my)|delete|erase|remove)\b|हटा दो|हटाओ|मिटा दो|डिलीट|मिटाओ|মুছে|বাদ দাও|ডিলিট|হটাও|நீக்கு|அழி|حذف|مٹا دو|ڈیلیٹ/i
      .test(text)
  ) {
    return true;
  }
  return false;
}

function calendarDay(expression: string | null | undefined, today: string) {
  if (expression === "today") return today;
  if (expression === "tomorrow") {
    const d = new Date(today + "T00:00:00Z");
    if (!Number.isFinite(d.valueOf())) return expression;
    d.setUTCDate(d.getUTCDate() + 1);
    return d.toISOString().slice(0, 10);
  }
  return expression ?? "";
}

function normalizedTitle(title: string) {
  return title.trim().replace(/\s+/g, " ").toLowerCase();
}

// Draft IDs are local handles. Validate all IDs and item limits before collapsing content.
function distinctDrafts(text: string, input: ProviderPromptInput, reply: AssistantReply) {
  if (/\b(?:twice|separate copies|two copies|duplicate|two identical|repeat it)\b/i.test(text)) {
    return;
  }
  const seen = new Set<string>();
  reply.tasks = reply.tasks.filter((t) => {
    const key = JSON.stringify([
      normalizedTitle(t.title),
      t.notes?.trim() ?? "",
      calendarDay(t.date_expression, input.localDate),
      t.time ?? "",
      t.reminder_type ?? "none",
      t.clarifications.map((c) =>
        JSON.stringify([c.field, c.question.trim(), c.input_type, [...c.options].sort()])
      ).sort(),
    ]);
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

// Recover one edit only if both ends of the move can be verified.
function reviewMove(text: string, input: ProviderPromptInput, reply: AssistantReply) {
  const command =
    /^(?:please )?(?:move|shift|reschedule|push|postpone|delay|bump|change) (?!title of |name of |notes? )(?:(?:the|my) )?(.+?)(?: (?:task|reminder|alarm))?(?: from (.+?))? to (.+?)[.!?]*$/i
      .exec(text);
  if (!command) return null;
  const unclear = answer("Which existing task should I move? Check its original date and time.");
  if (!input.allowProposals || reply.proposals.length + reply.tasks.length !== 1) return unclear;
  const parse = (value: string) => {
    const m =
      /^(?:(today|tomorrow|\d{4}-\d{2}-\d{2})(?: |$))?(?:at )?([01]?\d|2[0-3])(?::([0-5]\d))? ?(am|pm)?$/i
        .exec(value);
    if (!m) return null;
    const h = Number(m[2]);
    if (m[4] && (h < 1 || h > 12)) return null;
    const hour = m[4] ? h % 12 + (m[4].toLowerCase() === "pm" ? 12 : 0) : h;
    return {
      day: m[1]?.toLowerCase(),
      time: String(hour).padStart(2, "0") + ":" + (m[3] ?? "00"),
      ambiguous: !m[4] && !m[3] && h > 0 && h <= 12,
    };
  };
  const old = command[2] ? parse(command[2]) : null;
  if (command[2] && (!old || old.ambiguous)) return unclear;
  const targets =
    input.tasks?.filter((t) =>
      !t.done && normalizedTitle(t.title) === normalizedTitle(command[1]) &&
      (!old ||
        (t.due_time === old.time &&
          (!old.day || t.due_date === calendarDay(old.day, input.localDate))))
    ) ?? [];
  if (targets.length !== 1) return unclear;
  const dest = parse(command[3]);
  if (!dest || dest.ambiguous) {
    return answer("Did you mean AM or PM? Please include it in the new time.");
  }
  const day = dest.day ?? targets[0].due_date;
  const iso = calendarDay(day, input.localDate);
  if (!day || iso < input.localDate) {
    return answer("Please choose a future date and time.");
  }
  const result = answer("Review the move to " + day + " at " + dest.time + ".");
  result.proposals.push({
    task_ref: targets[0].ref,
    change: { action: "reschedule", date_expression: day, time: dest.time },
  });
  return result;
}

function parseMinutes(hhmm: string | undefined): number | null {
  if (!hhmm) return null;
  const m = /^(\d{2}):(\d{2})/.exec(hhmm.trim());
  if (!m) return null;
  return Number(m[1]) * 60 + Number(m[2]);
}

function bareHourChoices(
  text: string,
  localTime?: string,
  dateExpression?: string | null,
): string[] | null {
  const match = /\bat (1[0-2]|[1-9])(?: (today|tomorrow))?[.!?]?$/i.exec(text);
  if (
    !match ||
    /\b(morning|afternoon|evening|night|tonight|noon|midnight|subah|shaam|raat)\b|\d\s*[ap]\.?m\b/i
      .test(
        text,
      ) ||
    (text.match(/\bat \d/gi)?.length ?? 0) !== 1
  ) return null;
  const hour = Number(match[1]) % 12;
  const am = String(hour).padStart(2, "0") + ":00";
  const pm = String(hour + 12).padStart(2, "0") + ":00";
  const dayHint = (match[2] ?? dateExpression ?? "").toLowerCase();
  const isToday = dayHint === "today" || /\btoday\b/i.test(text);
  if (isToday) {
    const nowMin = parseMinutes(localTime);
    if (nowMin !== null) {
      const amMin = hour * 60;
      const pmMin = (hour + 12) * 60;
      const future = [
        ...(amMin > nowMin ? [am] : []),
        ...(pmMin > nowMin ? [pm] : []),
      ];
      return future;
    }
  }
  return [am, pm];
}

function reviewSingleDraft(text: string, input: ProviderPromptInput, reply: AssistantReply) {
  const card = reply.tasks[0];
  const negative =
    /\b(?:(?:no|without|skip|don['’]t set|do not set)\s+(?:(?:an?|the|any)\s+)?(?:reminder|alarm|notification)s?|(?:do not|don['’]t)\s+(?:remind|notify)\s+me)\b/i;
  if (negative.test(text)) {
    card.reminder_type = null;
    card.clarifications = card.clarifications.filter((c) => c.field !== "reminder_type");
    text = text.replace(negative, "").replace(/[,.\s]+$/, "");
  }
  const options = bareHourChoices(text, input.localTime, card.date_expression);
  if (options) {
    if (!options.length) {
      return answer("Both times have passed. Which future date and time should I use?");
    }
    if (/\btoday\b/i.test(text)) card.date_expression = "today";
    if (/\btomorrow\b/i.test(text)) card.date_expression = "tomorrow";
    if (options.length === 1 && /\btoday\b/i.test(text)) {
      card.date_expression = "today";
      card.time = options[0];
      card.clarifications = card.clarifications.filter((c) =>
        c.field !== "time" && c.field !== "date"
      );
      reply.message = "Morning time has passed today, so I set the upcoming time for review.";
    } else {
      card.time = null;
      card.clarifications = card.clarifications.filter((c) => c.field !== "time");
      card.clarifications.push({
        field: "time",
        input_type: "single_choice",
        question: "Which time did you mean?",
        options,
      });
      if (!card.date_expression && !card.clarifications.some((c) => c.field === "date")) {
        card.clarifications.push({
          field: "date",
          input_type: "single_choice",
          question: "Which day did you mean?",
          options: ["today", "tomorrow"],
        });
      }
      reply.message = "Please choose a time for this draft.";
    }
  }

  // "Kal" can also mean yesterday. Require a direct future instruction and a matching clock.
  const morning = /^kal subah (0?[1-9]|1[01]) baje\b.+\balarm (?:laga (?:dena|do)|lagana)[.!]?$/i
    .exec(text);
  if (
    morning &&
    !/\b(mat|nahi|nahin|na|no|not|don't|aaj|parso|instead|actually|lekin|agar|if|tha|thi|the)\b/i
      .test(text) &&
    card.time === morning[1].padStart(2, "0") + ":00"
  ) {
    card.date_expression = "tomorrow";
    card.reminder_type = "alarm";
    card.clarifications = card.clarifications.filter((c) =>
      c.field !== "date" && c.field !== "reminder_type"
    );
    reply.message = "Please review the draft and tomorrow morning's alarm.";
  }
  // Never drop a required question to fit the four-question wire limit.
  if (!AssistantReplySchema.safeParse(reply).success) {
    return answer("I need a few more details. Please send the task with a date and time.");
  }
  return reply;
}

// A time correction inherits the date only from the last matching user
// instruction. Assistant prose alone cannot establish a scheduling decision.
function checkSameDayCorrection(text: string, input: ProviderPromptInput, reply: AssistantReply) {
  if (input.intent !== "assistant" || input.outputLanguage !== "English") return;
  const change =
    /^(?:regarding )?([^:]+):\s*(?:actually )?(1[0-2]|[1-9])(?::([0-5]\d))?\s*(am|pm),?\s+same day[.!]?$/i
      .exec(text);
  if (!change) return;
  const title = normalizedTitle(change[1]);
  if (input.tasks?.some((t) => normalizedTitle(t.title) === title)) return;
  const last = input.recentTurns?.filter((t) => t.role === "user").at(-1);
  const source =
    /^(.+?) (today|tomorrow|\d{4}-\d{2}-\d{2}) at (?:1[0-2]|[1-9])(?::[0-5]\d)?\s*(?:am|pm)[.!]?$/i
      .exec(last?.text.trim() ?? "");
  const ask = () => answer("Which task and date should I use for the new time?");
  if (
    !source || normalizedTitle(source[1]) !== title || reply.proposals.length ||
    reply.tasks.length !== 1
  ) return ask();
  const task = reply.tasks[0];
  if (normalizedTitle(task.title) !== title) return ask();
  const day = source[2].toLowerCase();
  const hour = Number(change[2]) % 12 + (change[4].toLowerCase() === "pm" ? 12 : 0);
  const time = String(hour).padStart(2, "0") + ":" + (change[3] ?? "00");
  const date = calendarDay(day, input.localDate);
  if (date < input.localDate || (date === input.localDate && time <= input.localTime)) return ask();
  task.date_expression = day;
  task.time = time;
  task.clarifications = task.clarifications.filter((q) => q.field !== "date" && q.field !== "time");
  reply.message = "Review the updated draft before confirming.";
  return reply;
}

// An explicit alarm suffix sometimes arrives as a separate timed card.
// Fold only the empty instruction that shares the named errand's schedule.
function attachAlarm(text: string, input: ProviderPromptInput, reply: AssistantReply) {
  if (reply.proposals.length || reply.tasks.length > 2 || input.intent === "edit") return;
  const match =
    /^(.+?) tomorrow morning at (0?[1-9]|1[01])(?::([0-5]\d))?(?: am)? and remind me with an alarm[.!]?$/i
      .exec(text);
  if (!match || /\b(?:twice|copies|duplicate|repeat|never|not)\b/i.test(match[1])) return;
  const clock = match[2].padStart(2, "0") + ":" + (match[3] ?? "00");
  const fits = (t: AssistantReply["tasks"][number]) =>
    t.time === clock &&
    calendarDay(t.date_expression, input.localDate) === calendarDay("tomorrow", input.localDate);
  const main = reply.tasks.find((t) =>
    normalizedTitle(t.title) === normalizedTitle(match[1]) && fits(t)
  );
  if (!main) return;
  const extra = reply.tasks.find((t) => t !== main);
  if (
    extra && (!fits(extra) || extra.notes || extra.clarifications.length ||
      extra.reminder_type === "notification" ||
      !/^remind me with an alarm[.!]?$/i.test(extra.title))
  ) return;
  main.reminder_type = "alarm";
  main.clarifications = main.clarifications.filter((q) => q.field !== "reminder_type");
  reply.tasks = [main];
  if (extra) reply.message = "Please review the task and its alarm.";
}

// Anchor simple English schedules to the supplied local day. Match by title
// and clock, since the provider may return independent errands out of order.
function checkExplicitSchedules(text: string, input: ProviderPromptInput, reply: AssistantReply) {
  if (reply.proposals.length || !reply.tasks.length || input.intent === "edit") return;
  const clauses = text.split(/[.;]\s+(?:also\s+)?/i);
  if (clauses.length !== reply.tasks.length) return;
  const weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"];
  const key = (title: string) => normalizedTitle(title).replace(/\b(?:a|an|the|my) /g, "");
  const matches = clauses.map((clause) =>
    /^(.+?) (?:on (sunday|monday|tuesday|wednesday|thursday|friday|saturday)|(today|tomorrow)) at (1[0-2]|[1-9])(?::([0-5]\d))?\s*(am|pm)(?:,? (no reminder))?[.!]?$/i
      .exec(clause)
  );
  for (const m of matches) {
    if (
      !m ||
      /\b(?:instead|actually|except|every|not|remind|alarm|notification|reminder|next|week|month|year)\b/i
        .test(m[1])
    ) continue;
    const hour = Number(m[4]) % 12 + (m[6].toLowerCase() === "pm" ? 12 : 0);
    const time = String(hour).padStart(2, "0") + ":" + (m[5] ?? "00");
    const title = key(m[1]);
    if (!title || matches.filter((x) => x && key(x[1]) === title).length !== 1) continue;
    const cards = reply.tasks.filter((t) => key(t.title) === title && t.time === time);
    if (cards.length !== 1) continue;
    const task = cards[0];
    const date = new Date(input.localDate + "T00:00:00Z");
    if (!Number.isFinite(date.getTime())) continue;
    if (m[3]?.toLowerCase() === "today" && time <= input.localTime) continue;
    if (m[2]) {
      const delta = (weekdays.indexOf(m[2].toLowerCase()) - date.getUTCDay() + 7) % 7;
      if (!delta && time <= input.localTime) continue;
      date.setUTCDate(date.getUTCDate() + delta);
      task.date_expression = date.toISOString().slice(0, 10);
    } else {
      task.date_expression = m[3].toLowerCase();
    }
    task.reminder_type = null;
    task.clarifications = task.clarifications.filter((c) =>
      c.field !== "date" && (!m[7] || c.field !== "reminder_type")
    );
  }
}

// Only reconstruct recognized whole-list requests. A question about one task, a time
// range or a different day must not disclose the rest of the agenda.
function sharedTaskList(text: string, input: ProviderPromptInput): AssistantReply | null {
  const match =
    /^(?:please )?(?:(?:list|show|summari[sz]e) (?:me )?(?:my )?(?:open )?(?:tasks|schedule|agenda)(?: for)?|what(?: is|'s) due) (today|tomorrow)(?: and open)?[.!?]?$/i
      .exec(text);
  const overdue = /^what(?: is|['’]s) overdue[.!?]?$/i.test(text);
  const before = /^which tasks were due before today[.!?]?$/i.test(text);
  const completed = /^which tasks are (?:complete|completed|done)[.!?]?$/i.test(text);
  const pending =
    /^(?:regarding [^:]+:\s*)?leave (?:that one|it) alone[.!]\s*just show the list[.!]?$/i.test(
      text,
    );
  const lookup = /^show me (.+?)(?: please)?[.!?]?$/i.exec(text);
  const exactTitle = lookup && !match ? normalizedTitle(lookup[1]) : null;
  if (!match && !overdue && !before && !completed && !pending && !exactTitle) return null;
  if (!input.tasks?.length) {
    return input.outputLanguage === "English" ? answer("No tasks were shared with Pico.") : null;
  }
  const day = match ? calendarDay(match[1].toLowerCase(), input.localDate) : null;
  const rows = input.tasks.filter((task) => {
    if (exactTitle) return normalizedTitle(task.title) === exactTitle;
    if (completed) return task.done;
    if (pending) return !task.done;
    if (!task.due_date) return false;
    if (before) return task.due_date < input.localDate;
    if (task.done) return false;
    if (overdue) {
      return task.due_date < input.localDate ||
        (task.due_date === input.localDate && !!task.due_time && task.due_time < input.localTime);
    }
    return task.due_date === day;
  }).sort((a, b) =>
    (a.due_date ?? "9999-12-31").localeCompare(b.due_date ?? "9999-12-31") ||
    (a.due_time ?? "24:00").localeCompare(b.due_time ?? "24:00")
  );
  if (!rows.length) {
    if (exactTitle) return null;
    return input.outputLanguage === "English"
      ? answer("No matching tasks in the shared list.")
      : null;
  }

  const lines: string[] = [];
  for (const row of rows) {
    const title = row.title.replace(/\s+/g, " ").trim();
    const schedule = [day ? null : row.due_date, row.due_time].filter(Boolean).join(" ");
    const line = schedule ? schedule + " · " + title : title;
    // Leave space for a visible truncation marker. Never cut a title in half.
    if ([...lines, line].join("\n").length > 1198) {
      lines.push("…");
      break;
    }
    lines.push(line);
  }
  return answer(lines.join("\n"));
}

const titleRules = new Map<string, [RegExp, string]>([
  ["Hindi", [/[अ-हक़-य़]/u, "इस काम का नाम हिंदी में क्या होना चाहिए?"]],
  ["Marathi", [/[अ-हक़-य़]/u, "या कामाचे नाव मराठीत काय असावे?"]],
  ["Telugu", [/[అ-హ]/u, "ఈ పని పేరు తెలుగులో ఏమిటి?"]],
  ["Urdu", [/[ء-غف-يٹپچڈڑژکگںھہیے]/u, "اس کام کا نام اردو میں کیا ہونا چاہیے؟"]],
  ["Tamil", [/[அ-ஹ]/u, "இந்தப் பணியின் பெயர் தமிழில் என்ன?"]],
  ["Bengali", [/[অ-হড়ঢ়য়]/u, "এই কাজের নাম বাংলায় কী হবে?"]],
]);
function checkTitleLanguage(reply: AssistantReply, input: ProviderPromptInput): AssistantReply {
  const rule = titleRules.get(input.outputLanguage);
  if (!rule) return reply;
  const [script, question] = rule;
  const existing = new Set(input.tasks?.map((t) => normalizedTitle(t.title)));
  for (const draft of reply.tasks) {
    // Preserve proper names inside translated titles and titles already supplied
    // by the owner. Script detection cannot verify the quality of a translation.
    if (
      script.test(draft.title) || !/\p{L}/u.test(draft.title) ||
      existing.has(normalizedTitle(draft.title)) ||
      draft.clarifications.some((q) => q.field === "title")
    ) continue;
    // Preserve existing questions and the wire limit even on malformed guesses.
    if (draft.clarifications.length >= 4) {
      return answer(question);
    }
    draft.clarifications.push({
      field: "title",
      input_type: "text",
      options: [],
      question,
    });
  }
  return reply;
}

export function reviewProviderReply(raw: unknown, input: ProviderPromptInput): AssistantReply {
  const refs = new Set((input.tasks ?? []).map((t) => t.ref));
  const reply = validateReplyAgainstContext(raw, refs, input.allowProposals);
  const text = input.userText.trim().replace(/\s+/g, " ");
  const forbidsChanges =
    /\b(?:don['’]t|do not|never)\s+(?:change|edit|move|mark|complete|modify|add|save|create|reschedule|shift|update|reopen|delete)\b/i
      .test(text);
  const deletion = isTaskDeletion(text);
  // A refusal to change a task must not turn into instructions to delete it.
  if (forbidsChanges && (deletion || isTaskDeletion(reply.message))) {
    return answer("Your tasks are unchanged.");
  }
  if (deletion) {
    return answer("To delete a task, open it in Tasks and confirm deletion yourself.");
  }
  const readOnly = forbidsChanges || input.intent === "summary" ||
    /\bleave (?:that one|it|that task) alone\b/i.test(text) ||
    /^(?:what\b|when\b|where\b|which\b|how many\b|am i\b|do i\b|did i\b|have i\b|show\b|list\b|(?:can|could|would) you (?:show|tell|summari[sz]e|list)\b|summari[sz]e\b)|कौन से काम|क्या बाकी|কী কী কাজ|কোন কাজ|کون سے کام|என்ன பணிகள்/i
      .test(text);
  reply.message =
    reply.message.replace(/\s*[\[(]t\d{1,2}[\])]/g, "").replace(/\bt(?:[1-9]|1\d|20)\b/g, "")
      .trim() || "Please review.";
  if (readOnly) {
    const list = sharedTaskList(text, input);
    if (list) return list;
    if (reply.proposals.length || reply.tasks.length) {
      return answer("No changes were made. Please ask again with the task name.");
    }
    return reply;
  }
  if (
    /\b(?:i have|i['’]ve|i just|already|successfully)\s+(?:added|created|saved|completed|moved|deleted|updated)\b|তৈরি করা হলো|তৈরি করেছি|যোগ করা হয়েছে|बना दि|बनाए गए|बनाया गया|जोड़ दि|சேமித்த|உருவாக்கப்பட்ட|محفوظ کر/i
      .test(reply.message)
  ) {
    reply.message = reply.tasks.length || reply.proposals.length
      ? "Review the suggestions before confirming."
      : "No changes were made.";
  }
  // Schedule checks need the number of distinct errands, not provider cards.
  distinctDrafts(text, input, reply);
  attachAlarm(text, input, reply);
  const correction = checkSameDayCorrection(text, input, reply);
  if (correction) return correction;
  checkExplicitSchedules(text, input, reply);
  const move = reviewMove(text, input, reply);
  if (move) return move;
  if (input.intent === "edit" && reply.tasks.length) {
    return answer("Which existing task should I change, and what should I update?");
  }
  const result = reply.tasks.length === 1 && !reply.proposals.length
    ? reviewSingleDraft(text, input, reply)
    : reply;
  if (result.tasks.length || result.proposals.length) {
    const review: Record<string, string> = {
      Hindi: "पुष्टि से पहले सुझाव जाँच लें। अभी कोई बदलाव नहीं हुआ है।",
      Bengali: "নিশ্চিত করার আগে খসড়াগুলি দেখে নিন। এখনও কিছু বদলায়নি।",
      Tamil: "உறுதிப்படுத்தும் முன் பரிந்துரைகளைப் பாருங்கள். இன்னும் மாற்றம் செய்யப்படவில்லை.",
      Urdu: "تصدیق سے پہلے تجاویز دیکھیں۔ ابھی کوئی تبدیلی نہیں ہوئی۔",
      Marathi: "पुष्टी करण्यापूर्वी सूचना तपासा.",
      Telugu: "నిర్ధారించే ముందు సూచనలను తనిఖీ చేయండి.",
    };
    result.message = review[input.outputLanguage] ?? result.message;
    if (result.tasks.length) {
      return checkTitleLanguage(result, input);
    }
  }
  return result;
}
