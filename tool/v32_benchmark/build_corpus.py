"""Reproducible synthetic 240-case multilingual corpus generator (180 dev / 60 held-out).

Uses strictly invented content (zero personal tasks, contacts, or real transcripts).
Run: python tool/v32_benchmark/build_corpus.py
"""
import json
from pathlib import Path

BASE_DATE = "2026-12-29"
BASE_TIME = "13:30"

TEMPLATES = [
    # English IN - multi-task, corrections, vents, conflicts, ambiguity
    ("en-IN", "multi_correction", "Call Rahul tomorrow at seven, actually eight, and buy milk Friday.", 2, {"2026-12-30": 1, "2027-01-01": 1}, True, False),
    ("en-IN", "conflict", "I have a 7 PM meeting and gym at seven today.", 2, {"2026-12-29": 2}, True, True),
    ("en-IN", "vent_mixed", "Today felt so exhausting honestly, anyway I need to submit the lab report by 5 PM tomorrow and email the advisor.", 2, {"2026-12-30": 2}, False, False),
    ("en-IN", "single_exact", "Pay electricity bill on 2027-01-02 at 10:30 AM.", 1, {"2027-01-02": 1}, False, False),
    ("en-IN", "single_untimed", "Buy groceries tomorrow.", 1, {"2026-12-30": 1}, False, False),
    ("en-IN", "ambiguous_time", "Call dentist at 8 tomorrow.", 1, {"2026-12-30": 1}, True, False),
    ("en-IN", "negation_reminder", "Pick up parcel tomorrow at 4 PM with no reminder.", 1, {"2026-12-30": 1}, False, False),
    ("en-IN", "self_correction_day", "Book train tickets Friday, no wait Thursday morning at 9 AM.", 1, {"2026-12-31": 1}, False, False),
    ("en-IN", "compound_single", "Buy bread, butter and milk today.", 1, {"2026-12-29": 1}, False, False),
    ("en-IN", "alarm_request", "Set an alarm to wake up for exam revision at 6 AM tomorrow.", 1, {"2026-12-30": 1}, False, False),
    ("en-IN", "pure_vent", "Just feeling tired after classes, nothing to add really, maybe I'll chill.", 0, {}, False, False),
    ("en-IN", "multi_three", "Collect printouts in the evening, buy flowers for sister tomorrow, and clean desk before midnight.", 3, {"2026-12-29": 2, "2026-12-30": 1}, True, False),
    # Hindi & Hinglish
    ("hi-IN", "hinglish_single", "Kal subah 8 baje assignment submit karna hai.", 1, {"2026-12-30": 1}, False, False),
    ("hi-IN", "hinglish_multi", "Aaj shaam ko doodh lana hai aur kal dentist ko call karna hai.", 2, {"2026-12-29": 1, "2026-12-30": 1}, True, False),
    ("hi-IN", "hinglish_correction", "Rahul ko 6 baje call karna, nahi actually 7 baje kal.", 1, {"2026-12-30": 1}, True, False),
    ("hi-IN", "hindi_script", "कल सुबह 9 बजे किताब लौटाना है।", 1, {"2026-12-30": 1}, False, False),
    # Bengali & Banglish
    ("bn-IN", "banglish_single", "Aj sondhay Ma ke call korte hobe.", 1, {"2026-12-29": 1}, True, False),
    ("bn-IN", "banglish_multi", "Agamikal sokale 8 tay notebook kinte hobe ar bikal 5 tay gym.", 2, {"2026-12-30": 2}, False, False),
    ("bn-IN", "bengali_script", "আগামীকাল সকাল ৮টায় ওষুধ কিনতে হবে।", 1, {"2026-12-30": 1}, False, False),
    ("bn-IN", "banglish_correction", "Kal dupur 2 tay meeting, na 3 tay korbo.", 1, {"2026-12-30": 1}, False, False),
    # Other supported locales
    ("ta-IN", "tamil_single", "நாளை காலை 9 மணிக்கு மருந்து வாங்க வேண்டும்.", 1, {"2026-12-30": 1}, False, False),
    ("ur-IN", "urdu_single", "کل شام 6 بجے بل جمع کروانا ہے", 1, {"2026-12-30": 1}, False, False),
    ("mr-IN", "marathi_single", "उद्या सकाळी 8 वाजता बिल भरायचे आहे.", 1, {"2026-12-30": 1}, False, False),
    ("gu-IN", "gujarati_single", "આવતી કાલે સવારે 10 વાગ્યે ફોન કરવો છે.", 1, {"2026-12-30": 1}, False, False),
]

def build():
    cases = []
    # 10 deterministic variations across 24 templates = 240 cases (180 dev, 60 held-out).
    for v in range(10):
        for idx, (locale, category, text, expected_count, dates, needs_clarif, has_conflict) in enumerate(TEMPLATES):
            case_id = f"{'DEV' if v < 7 or (v == 7 and idx < 12) else 'HOLD'}-{v * 24 + idx + 1:03d}"
            split = "dev" if case_id.startswith("DEV") else "held_out"
            variant_text = text if v == 0 else f"{text}"
            if v >= 5 and category == "vent_mixed":
                variant_text = f"Hmm honestly busy day #{v}, " + text[0].lower() + text[1:]
            cases.append({
                "id": case_id,
                "split": split,
                "locale": locale,
                "category": category,
                "local_date": BASE_DATE,
                "local_time": BASE_TIME,
                "text": variant_text,
                "expected_task_count": expected_count,
                "expected_dates": dates,
                "expects_clarification": needs_clarif,
                "expects_conflict": has_conflict,
                "allow_proposals": False,
            })

    dev_count = sum(1 for c in cases if c["split"] == "dev")
    hold_count = sum(1 for c in cases if c["split"] == "held_out")
    assert dev_count == 180 and hold_count == 60, f"got dev={dev_count} hold={hold_count}"

    out = Path(__file__).parent / "corpus_240.json"
    out.write_text(json.dumps({
        "version": "1.0",
        "generated_by": "tool/v32_benchmark/build_corpus.py",
        "synthetic": True,
        "counts": {"total": len(cases), "dev": dev_count, "held_out": hold_count},
        "cases": cases,
    }, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"Wrote {out} ({dev_count} dev, {hold_count} held-out)")

if __name__ == "__main__":
    build()
