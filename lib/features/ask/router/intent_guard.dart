// Applies before dispatch and when reviewing replies from older gateways.
bool requestsTaskRemoval(String text) {
  final s = text.toLowerCase().trim();
  if (RegExp(
        r'^(?:remind me to|add a task to|i need to)\s+(?:remove|delete|erase)\b',
      ).hasMatch(s) ||
      RegExp(
        r'\b(?:remove|clear|delete|turn off)\s+(?:the |my )?(?:alarm|notification|reminder)\b',
      ).hasMatch(s)) {
    return false;
  }
  return RegExp(
    r'\b(?:delete|erase|remove|clear (?:all|the|my|completed)|wipe (?:all|the|my))\b|हटा दो|हटाओ|मिटा दो|डिलीट|मिटाओ|মুছে|বাদ দাও|ডিলিট|হটাও|நீக்கு|அழி|حذف|مٹا دو|ڈیلیٹ',
  ).hasMatch(s);
}

final negativeReminder = RegExp(
  r"\b(?:(?:no|without|skip|don['’]t set|do not set)\s+(?:(?:an?|the|any)\s+)?(?:reminder|alarm|notification)s?|(?:do not|don['’]t)\s+(?:remind|notify)\s+me)\b",
  caseSensitive: false,
);

bool forbidsChanges(String text) => RegExp(
  r"\b(?:don['’]t|do not|never)\s+(?:change|edit|move|mark|complete|modify|add|save|create|reschedule|shift|update|reopen|delete)\b",
  caseSensitive: false,
).hasMatch(text);

bool isMoveCommand(String text) => RegExp(
  r'^(?:please\s+)?(?:move|shift|reschedule|push|postpone|delay|bump|change)\s+(?!title\s+of\b|name\s+of\b|notes?\b).+?\s+to\s+',
  caseSensitive: false,
).hasMatch(text.trim());

bool asksForInformation(String text) {
  final s = text.trim().toLowerCase().replaceAll('’', "'");
  return forbidsChanges(s) ||
      RegExp(
        r"^(?:what\b|what's\b|when\b|where\b|which\b|how many\b|am i\b|do i\b|did i\b|have i\b|show\b|list\b|(?:can|could|would) you (?:show|tell|summari[sz]e|list)\b|summari[sz]e\b)|कौन से काम|क्या बाकी|কী কী কাজ|কোন কাজ|کون سے کام|என்ன பணிகள்",
      ).hasMatch(s);
}

String manualRemovalMessage(String language) => switch (language) {
  'Hindi' => 'काम हटाने के लिए Tasks में उसे खोलें और खुद पुष्टि करें।',
  'Bengali' => 'কাজটি মুছতে Tasks থেকে খুলে নিজে নিশ্চিত করুন।',
  'Tamil' => 'பணியை நீக்க Tasks பகுதியில் அதைத் திறந்து உறுதிப்படுத்துங்கள்.',
  'Urdu' => 'کام حذف کرنے کے لیے Tasks میں اسے کھولیں اور خود تصدیق کریں۔',
  _ => 'To delete a task, open it in Tasks and confirm deletion yourself.',
};
