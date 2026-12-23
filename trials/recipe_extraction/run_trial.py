#!/usr/bin/env python3
"""Can a local model turn video descriptions and captions into Kitchen Curator recipes?

  python3 run_trial.py                      run every case against LM Studio on this Mac
  python3 run_trial.py --model ID           choose the model (default: the one already loaded)
  python3 run_trial.py --case 04            run the cases whose id contains "04"
  python3 run_trial.py --rescore FILE       score saved answers again, without the model

Needs only Python 3.9+. Nothing leaves the computer: requests go to --url, by default
http://127.0.0.1:1234. Answers and scores are saved to results/ (not committed).
The sample texts in cases.json were written for this trial; they are not real videos.
"""
import argparse
import datetime
import json
import pathlib
import re
import sys
import time
import urllib.error
import urllib.request

HERE = pathlib.Path(__file__).resolve().parent

# Decided before the first run, so the result can't move the goalposts.
PASS_MARKS = {"found": 0.95, "amounts": 0.95, "units": 0.90}

SYSTEM = """You turn the text of a cooking video into a structured recipe.
Use only what the text says. Never add an ingredient, amount, step or time from your own knowledge.
- If the text is not a recipe, set is_recipe to false and leave ingredients and steps empty.
- If it names a dish but does not give the recipe, leave ingredients and steps empty.
- quantity is a number: "1 1/2" is 1.5, "a third" is 0.333. If no amount is given, quantity is null.
- For a range such as "2-3", use the lower number and put the range in note.
- If two measurements are given for the same thing, use the first and put the other in note.
- For cans or packets, quantity is how many, unit is "can" or "packet", and the size goes in note.
- unit is one of: tsp, tbsp, cup, oz, lb, g, kg, ml, l, clove, can, packet, pinch, or null if the item is counted or no unit is given. Never convert units.
- If the speaker corrects a mistake, use the corrected amount only.
- List an ingredient twice if it is used in two parts of the recipe with separate amounts, and name the part in note.
- name is the ingredient alone; preparation such as "chopped" goes in note.
- Ignore sponsors, equipment, links, chapter timestamps and chat.
- servings is a whole number, or null if the text does not say.
- duration_seconds is the time stated in that step, or null. For a range, use the lower number."""


def nullable(kind):
    return {"type": [kind, "null"]}


SCHEMA = {
    "type": "object", "additionalProperties": False,
    "required": ["is_recipe", "title", "servings", "ingredients", "steps", "tags"],
    "properties": {
        "is_recipe": {"type": "boolean"},
        "title": {"type": "string"},
        "servings": nullable("integer"),
        "ingredients": {"type": "array", "items": {
            "type": "object", "additionalProperties": False,
            "required": ["name", "quantity", "unit", "note"],
            "properties": {"name": {"type": "string"}, "quantity": nullable("number"),
                           "unit": nullable("string"), "note": nullable("string")}}},
        "steps": {"type": "array", "items": {
            "type": "object", "additionalProperties": False,
            "required": ["text", "duration_seconds"],
            "properties": {"text": {"type": "string"}, "duration_seconds": nullable("integer")}}},
        "tags": {"type": "array", "items": {"type": "string"}},
    },
}

UNITS = {"teaspoon": "tsp", "tablespoon": "tbsp", "ounce": "oz", "pound": "lb", "gram": "g",
         "kilo": "kg", "kilogram": "kg", "milliliter": "ml", "millilitre": "ml",
         "liter": "l", "litre": "l"}


def unit_name(unit):
    if unit is None:
        return None
    u = unit.strip().lower().rstrip(".")
    if len(u) > 2 and u.endswith("s"):
        u = u[:-1]
    return UNITS.get(u, u) or None


def same_amount(got, accepted):
    for want in accepted:
        if want is None or got is None:
            if want is got:
                return True
        elif abs(got - want) <= 0.01 * max(1, abs(want)):
            return True
    return False


def find_model(base):
    """The language model LM Studio has loaded. Loading one is left to the person."""
    with urllib.request.urlopen(f"{base}/api/v0/models", timeout=10) as r:
        models = json.load(r).get("data", [])
    loaded = [m["id"] for m in models
              if m.get("state") == "loaded" and m.get("type") in ("llm", "vlm")]
    if len(loaded) != 1:
        names = ", ".join(m["id"] for m in models) or "none"
        sys.exit(f"{len(loaded)} chat models are loaded. Load one in LM Studio, or pass --model.\n"
                 f"Available: {names}")
    return loaded[0]


def ask(base, model, case, timeout):
    body = {
        "model": model, "temperature": 0, "max_tokens": 3000, "reasoning_effort": "none",
        "messages": [
            {"role": "system", "content": SYSTEM},
            {"role": "user", "content":
                f"Video title: {case['title']}\nVideo {case['kind']}:\n---\n{case['text']}\n---"}],
        "response_format": {"type": "json_schema", "json_schema": {
            "name": "recipe", "strict": True, "schema": SCHEMA}},
    }
    req = urllib.request.Request(f"{base}/v1/chat/completions", json.dumps(body).encode(),
                                 {"Content-Type": "application/json"})
    start = time.time()
    with urllib.request.urlopen(req, timeout=timeout) as r:
        data = json.load(r)
    choice = data["choices"][0]
    return {"id": case["id"], "seconds": round(time.time() - start, 1),
            "output_tokens": (data.get("usage") or {}).get("completion_tokens"),
            "finish": choice.get("finish_reason"), "raw": choice["message"].get("content") or ""}


def parse(raw):
    """The answer as a dict, or None if it is not the shape the app needs."""
    try:
        a = json.loads(raw)
        good = (isinstance(a["is_recipe"], bool)
                and all(isinstance(i["name"], str)
                        and isinstance(i["quantity"], (int, float, type(None)))
                        and isinstance(i["unit"], (str, type(None))) for i in a["ingredients"])
                and all(isinstance(s["text"], str) for s in a["steps"]))
        return a if good else None
    except (ValueError, KeyError, TypeError):
        return None


def score(case, answer):
    want = case["expect"]
    s = {"expected": len(want["ingredients"]), "found": 0, "amounts": 0, "units": 0, "problems": []}
    say = s["problems"].append
    if answer is None:
        s["invalid"] = True
        say("answer was not valid recipe JSON")
        return s
    if want["is_recipe"] != "any" and answer["is_recipe"] != want["is_recipe"]:
        s["wrong_kind"] = True
        say(f"is_recipe should be {want['is_recipe']}")

    left = list(answer["ingredients"])
    for w in want["ingredients"]:
        named = [i for i in left if any(m in i["name"].lower() for m in w["match"])]
        if not named:
            say(f"missed {w['match'][0]}")
            continue
        # The same ingredient can appear twice, so prefer the entry that also has the right amount.
        got = max(named, key=lambda i: (same_amount(i["quantity"], w["quantity"]),
                                        unit_name(i["unit"]) == w["unit"]))
        left.remove(got)
        s["found"] += 1
        if same_amount(got["quantity"], w["quantity"]):
            s["amounts"] += 1
        else:
            say(f"{got['name']}: amount {got['quantity']}, expected {w['quantity'][0]}")
        if w["unit"] == "*" or unit_name(got["unit"]) == w["unit"]:
            s["units"] += 1
        else:
            say(f"{got['name']}: unit {got['unit']}, expected {w['unit']}")

    def stem(word):
        return re.sub(r"(es|s)$", "", word)

    source = {stem(w) for w in re.findall(r"[a-z]+", f"{case['title']} {case['text']}".lower())}
    s["invented"] = s["extra"] = 0
    for i in left:
        name = i["name"].lower()
        if any(o in name for o in want.get("optional", [])) and i["quantity"] is None:
            continue
        words = [stem(w) for w in re.findall(r"[a-z]+", name)]
        # Every word must be in the text, and a text that gives no recipe can't supply an amount.
        in_text = words and all(w in source for w in words)
        if in_text and (want["ingredients"] or i["quantity"] is None):
            s["extra"] += 1
            say(f"extra item: {i['name']}")
        else:
            s["invented"] += 1
            say(f"INVENTED: {i['name']}")

    if answer.get("servings") != want["servings"]:
        s["servings_wrong"] = True
        say(f"servings {answer.get('servings')}, expected {want['servings']}")
    low, high = want["steps"]
    if not low <= len(answer["steps"]) <= high:
        s["steps_off"] = True
        say(f"{len(answer['steps'])} steps, expected {low} to {high}")
    times = [step.get("duration_seconds") for step in answer["steps"]]
    for t in want["durations"]:
        if t in times:
            times.remove(t)
        else:
            say(f"missed the {t}-second time")
    return s


def report(cases, answers, model):
    by_id = {c["id"]: c for c in cases}
    rows, scores = [], []
    for a in answers:
        s = score(by_id[a["id"]], parse(a["raw"]))
        if a.get("finish") == "length":
            s["problems"].append("answer was cut off")
        scores.append(s)
        n = s["expected"]
        rows.append(f"| {a['id']} | {a['seconds']} s | {s['found']}/{n} | {s['amounts']}/{n} "
                    f"| {s['units']}/{n} | {'; '.join(s['problems']) or 'none'} |")

    def total(key):
        return sum(int(s.get(key, 0)) for s in scores)

    n = total("expected") or 1
    rate = {k: total(k) / n for k in PASS_MARKS}
    must_be_zero = {"invalid": total("invalid"), "wrong_kind": total("wrong_kind"),
                    "invented": total("invented")}
    passed = (all(rate[k] >= mark for k, mark in PASS_MARKS.items())
              and not any(must_be_zero.values()))
    if len(answers) < len(cases):
        verdict = "PARTIAL RUN, no verdict"
    else:
        verdict = "PASS" if passed else "FAIL"
    secs = sum(a["seconds"] for a in answers)
    toks = sum(a["output_tokens"] or 0 for a in answers)
    lines = [f"# Recipe trial: {verdict}", "",
             f"Model `{model}`, {len(answers)} of {len(cases)} cases, {secs:.0f} s in all, "
             f"{toks / secs if secs else 0:.0f} output tokens per second.", "",
             "| Measure | Result | Needed |", "|---|---|---|"]
    lines += [f"| Ingredients {k if k == 'found' else 'with right ' + k} | {rate[k]:.0%} | {m:.0%} |"
              for k, m in PASS_MARKS.items()]
    lines += [f"| {label} | {must_be_zero[k]} | 0 |" for k, label in (
        ("invented", "Invented ingredients"), ("invalid", "Unusable answers"),
        ("wrong_kind", "Recipe / not-a-recipe mistakes"))]
    lines += [f"| Wrong servings | {total('servings_wrong')} | reported only |",
              f"| Extra items that are in the text | {total('extra')} | reported only |", "",
              "| Case | Time | Found | Amounts | Units | Problems |", "|---|---|---|---|---|---|"]
    return "\n".join(lines + rows) + "\n"


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--url", default="http://127.0.0.1:1234")
    ap.add_argument("--model")
    ap.add_argument("--case", default="")
    ap.add_argument("--timeout", type=int, default=600)
    ap.add_argument("--rescore", type=pathlib.Path)
    args = ap.parse_args()
    cases = json.loads((HERE / "cases.json").read_text(encoding="utf-8"))

    if args.rescore:
        saved = json.loads(args.rescore.read_text(encoding="utf-8"))
        print(report(cases, saved["answers"], saved["model"]))
        return

    chosen = [c for c in cases if args.case in c["id"]]
    if not chosen:
        sys.exit(f"No case matches {args.case!r}.")
    base = args.url.rstrip("/")
    answers = []
    try:
        model = args.model or find_model(base)
        for c in chosen:
            print(f"{c['id']} ...", file=sys.stderr, flush=True)
            answers.append(ask(base, model, c, args.timeout))
    except urllib.error.HTTPError as e:
        sys.exit(f"The server returned HTTP {e.code}: {e.read().decode('utf-8', 'replace')[:400]}")
    except OSError as e:
        sys.exit(f"Cannot reach {base} ({e}). Start the server in LM Studio's Developer tab.")

    text = report(cases, answers, model)
    out = HERE / "results"
    out.mkdir(exist_ok=True)
    stem = datetime.datetime.now().strftime("%Y-%m-%d_%H%M%S")
    (out / f"{stem}.json").write_text(
        json.dumps({"model": model, "answers": answers}, indent=1, ensure_ascii=False),
        encoding="utf-8")
    (out / f"{stem}.md").write_text(text, encoding="utf-8")
    print(text)
    print(f"Saved to {out / stem}.md and .json", file=sys.stderr)


if __name__ == "__main__":
    main()
