import 'package:flutter_test/flutter_test.dart';
import 'package:kaamdown/features/ask/router/local_router.dart';
import 'package:kaamdown/features/ask/router/router_models.dart';
import 'package:kaamdown/features/ask/router/router_normalize.dart';

// Each row has two disjoint sets of base phrases. Four forms of each development
// phrase and one unseen request per held-out phrase. No provider or audio needed.
const fixtures = {
  'en-IN': (
    'buy milk|call the clinic|renew my library card|charge the bike|water plants|send the invoice|bake bread|wash uniforms|book a bus|print the notes',
    'pack football boots|visit the tailor after lunch|remind me about the dentist|return a borrowed guitar|replace the kettle filter|check tyre pressure|fix the garage door|look for my passport|prepare slides at noon|leave a key downstairs',
    'tomorrow',
    'today at 18:30',
    'collect the parcel',
  ),
  'hi-IN': (
    'दूध खरीदना|चाबी देना|किताब लौटाना|पौधों को पानी देना|बिल भरना|टिकट लेना',
    'सुबह योग करना|शाम को दादी को फोन करना|सब्ज़ी काटनी है|चश्मा ठीक कराना|छाता साथ रखना|परीक्षा की तैयारी करनी है',
    'कल',
    'आज १८:३० बजे',
    'चावल बनाना',
  ),
  'Hinglish': (
    'project submit karna|train ka ticket book karo|doctor ko call karna|gym jaana hai|lunch pack karo|notes print karna|fees pay karo|car wash karani hai|meeting attend karna',
    'chai ke liye ginger lana|mummy ka phone recharge karna|weekend pe shopping list banana|cycle ka tyre check karo|ghar ki extra key rakhna|aaj se daily walk|file email kar dena|subah alarm lagana|laptop ki screen saaf karo',
    'kal',
    'aaj 6:30 pm',
    'library se book laana',
  ),
  'bn-IN': (
    'দুধ কিনতে হবে|ব্যাগ গোছানো|বই ফেরত দেব|চিঠি লিখব|গাছে জল দেব|ডাক্তার দেখানো',
    'সকালে হাঁটতে যাব|ভাত রান্না করব|রবিবার ঘর পরিষ্কার করব|বাবাকে ফোন করব|নতুন খাতা কিনব|বাসের টিকিট কাটব',
    'আগামীকাল',
    'আজ ১৮:৩০',
    'জামা কাচব',
  ),
  'Banglish': (
    'bajar korte hobe|bari phirbo|jol khete hobe|boi porte hobe|didi ke call korbo|chithi pathabo|bike service korabo|project joma debo',
    'ma ke doctor dekhabo|sokale cha banabo|rate math practice korbo|ticket katbo|dudh ante hobe|bristi hole chata nebo|bikel e coaching ache|ghar porishkar korbo',
    'kal',
    'aaj 6:30 pm',
    'gaan practice korbo',
  ),
  'ta-IN': (
    'பால் வாங்க வேண்டும்|நூலகம் செல்ல வேண்டும்|பேருந்து பிடிக்க வேண்டும்|மலர்களுக்கு நீர் ஊற்று',
    'மருத்துவரை அழைக்கவும்|கடிதம் அனுப்பு|பையை எடுத்து வை|வியாழன் காய்கறி வாங்க வேண்டும்',
    'நாளை',
    'இன்று ௧௮:௩௦',
    'தேநீர் போடு',
  ),
  'ur-IN': (
    'دودھ خریدنا ہے|خط لکھنا ہے|کتاب واپس کرنا ہے|پودوں کو پانی دینا',
    'ڈاکٹر سے بات کرنا|جمعہ کو بازار جانا|کمرہ صاف کرنا|صبح چائے بنانا',
    'کل',
    'آج ۱۸:۳۰',
    'دوا لانا',
  ),
  'regional': (
    'दही आणायचे आहे|પુસ્તક ખરીદવું છે|ಹಾಲು ತರಬೇಕು|బస్సు టికెట్ కొనాలి|പുസ്തകം വായിക്കണം',
    'उद्या आईला फोन कर|સાંજે ચાલવા જવું|ನಾಳೆ ಶಾಲೆಗೆ ಹೋಗಬೇಕು|రేపు నాన్నకు ఫోన్ చేయాలి|നാളെ ചായ ഉണ്ടാക്കണം',
    'tomorrow',
    'today at 18:30',
    'pack my bag',
  ),
  'mixed': (
    'class at 7 actually at 8|kal chai and buy coffee|plan my day around tuition|move everything except lunch|দুধ and bread after gym|پانی before the exam|call school no actually call college|দুপুরে lunch aur meeting',
    'বাংলা notes print then send the scan|rearrange tomorrow but keep पूजा fixed|I forgot which class I meant|mark both done unless I cancel|review the budget फिर call me|खाना और dinner clash क्या करूँ|reschedule everything after نماز|আমার আজকের pending schedule কী',
    'next Friday',
    'कल ৭টা',
    'submit the form',
  ),
};

void main() {
  test('Indic and Arabic digits preserve dates and times', () {
    for (final zero in [
      0x660,
      0x6f0,
      0x966,
      0x9e6,
      0xa66,
      0xae6,
      0xbe6,
      0xc66,
      0xce6,
      0xd66,
    ]) {
      expect(
        foldDigits(String.fromCharCodes(List.generate(10, (i) => zero + i))),
        '0123456789',
      );
    }
  });

  final dev = <String>{}, heldOut = <String>{};
  for (final entry in fixtures.entries) {
    final (training, unseen, day, time, extra) = entry.value;
    final turns = <String>[];
    for (final phrase in training.split('|')) {
      final variants = [
        phrase,
        '$day $phrase',
        '$time $phrase',
        '$phrase\n$extra',
      ];
      dev.addAll(variants);
      turns.addAll(variants);
    }
    heldOut.addAll(unseen.split('|'));
    turns.addAll(unseen.split('|'));
    test(
      '${entry.key}: ${turns.length} distinct requests across voice and privacy states',
      () {
        for (final text in turns) {
          RouterDecision route({
            bool finalVoice = true,
            bool online = true,
            bool consent = true,
            bool authenticated = true,
            bool ai = true,
            RouterOverride override = RouterOverride.auto,
          }) => routeTurn(
            RouterInput(
              text: text,
              localDate: '2026-12-31',
              localTime: '09:15',
              tasks: const [],
              source: 'voice',
              isFinal: finalVoice,
              online: online,
              authenticated: authenticated,
              aiAvailable: ai,
              aiConsentGranted: consent,
              override: override,
              localeHint: entry.key,
            ),
          );
          final normal = route();
          expect(
            route(finalVoice: false).reason,
            'PARTIAL_IGNORED',
            reason: text,
          );
          expect(
            normal.taskWrites + normal.schedulerWrites + normal.providerCalls,
            0,
            reason: text,
          );
          expect(normal.disclosedIds, isEmpty, reason: text);
          expect(normal.proposal, isNull, reason: text);
          if (text.contains('\n')) {
            expect(normal.route, RouterRouteKind.escalateAi, reason: text);
            expect(
              normal.aiRequest?.operation,
              RouterAiOperation.extract,
              reason: text,
            );
          }
          if (normal.draft != null) {
            expect(normal.draft!.title.trim(), isNotEmpty, reason: text);
          }
          for (final blocked in [
            route(online: false),
            route(consent: false),
            route(authenticated: false),
            route(ai: false),
            route(override: RouterOverride.localOnly),
          ]) {
            expect(
              blocked.route,
              isNot(RouterRouteKind.escalateAi),
              reason: text,
            );
            expect(blocked.disclosedIds, isEmpty, reason: text);
            if (normal.route == RouterRouteKind.escalateAi) {
              expect(blocked.rawText, text, reason: text);
              expect(blocked.rawRetained, isTrue, reason: text);
            }
          }
        }
      },
    );
  }
  test('240 development and 60 held-out inputs never repeat', () {
    expect(dev, hasLength(240));
    expect(heldOut, hasLength(60));
    expect(dev.intersection(heldOut), isEmpty);
  });
}
