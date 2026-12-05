#!/usr/bin/env python3
"""Graphi : vérifie le contenu (tools/graphi/content/*.txt) et écrit Graphi/Resources/bible.json.

Format (une info par ligne, lignes vides et // ignorées) :

  eras.txt
    # id-epoque
    title: Les juges
    dates: vers 1200 – 1050 av. J.-C.
    summary: …
    > id-lecon                     (une leçon, dans l'ordre)
    @ date | texte                 (un repère sur la frise)

  lecons-*.txt
    ## id-lecon
    title: Samson
    ref: Juges 13–16
    date: vers 1100 av. J.-C.
    books: jg                      (ids des livres, séparés par des espaces)
    kind: livres                   (facultatif : leçon qui présente des livres)
    card: Titre | texte
    retenir: …
    detail: paragraphe             (autant de lignes que de paragraphes)
    q: Question ? = bonne | fausse | fausse | fausse
    vf: Affirmation. = vrai        (ou faux)
    ordre: A > B > C > D           (l'ordre juste)

  livres.txt
    ## id
    name: Genèse
    group: Loi
    chapters: 50
    era: origines
    grec: oui                      (facultatif : livre de la Bible grecque)
    phrase: … / resume: … / quand: … / auteur: …
    histoires: a ; b ; c
    verset: texte | référence
    eglise: …                      (facultatif)

  python3 tools/graphi/build.py          vérifie et écrit le JSON
  python3 tools/graphi/build.py --stats  en plus, compte ce qu'il y a
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "tools/graphi/content"
OUT = ROOT / "Graphi/Resources/bible.json"

GROUPS = [
    ("Loi", "AT", "La Loi (les cinq livres de Moïse)"),
    ("Histoire", "AT", "Les livres d'histoire"),
    ("Sagesse", "AT", "Les livres de poésie et de sagesse"),
    ("Grands prophètes", "AT", "Les grands prophètes"),
    ("Petits prophètes", "AT", "Les douze petits prophètes"),
    ("Évangiles", "NT", "Les Évangiles"),
    ("Actes", "NT", "Les Actes des apôtres"),
    ("Paul", "NT", "Les lettres de saint Paul"),
    ("Lettres", "NT", "Les autres lettres (catholiques)"),
    ("Apocalypse", "NT", "L'Apocalypse"),
]

errors: list[str] = []


def err(where: str, message: str) -> None:
    errors.append(f"{where} : {message}")


def lines(path: pathlib.Path):
    for number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("//"):
            continue
        yield number, line


def split_key(line: str):
    m = re.match(r"^([a-zé]+):\s*(.*)$", line)
    return (m.group(1), m.group(2).strip()) if m else (None, None)


def parse_eras(path):
    eras, current = [], None
    for n, line in lines(path):
        where = f"{path.name}:{n}"
        if line.startswith("# "):
            current = {"id": line[2:].strip(), "items": []}
            eras.append(current)
            continue
        if current is None:
            err(where, "ligne hors d'une époque")
            continue
        if line.startswith("> "):
            current["items"].append({"lesson": line[2:].strip()})
        elif line.startswith("@ "):
            parts = [p.strip() for p in line[2:].split("|")]
            if len(parts) != 2 or not parts[1]:
                err(where, "repère : « @ date | texte »")
                continue
            current["items"].append({"date": parts[0], "text": parts[1]})
        else:
            key, value = split_key(line)
            if key in ("title", "dates", "summary", "short"):
                current[key] = value
            else:
                err(where, f"clé inconnue : {line[:40]}")
    for i, era in enumerate(eras, 1):
        era["number"] = i
        for key in ("title", "dates", "summary"):
            if not era.get(key):
                err(f"époque {era['id']}", f"il manque « {key} »")
    return eras


def parse_question(kind, value, where, lesson_id, index):
    qid = f"{lesson_id}.{index}"
    if kind == "q":
        if "=" not in value:
            err(where, "question : « texte = bonne | fausse | … »")
            return None
        prompt, rest = value.split("=", 1)
        answers = [a.strip() for a in rest.split("|")]
        if len(answers) < 3 or any(not a for a in answers):
            err(where, "il faut une bonne réponse et au moins deux fausses")
        if len(set(a.lower() for a in answers)) != len(answers):
            err(where, "deux réponses identiques")
        return {"id": qid, "kind": "choice", "prompt": prompt.strip(), "answers": answers}
    if kind == "vf":
        if "=" not in value:
            err(where, "vrai/faux : « affirmation = vrai »")
            return None
        prompt, truth = value.rsplit("=", 1)
        truth = truth.strip().lower()
        if truth not in ("vrai", "faux"):
            err(where, "vrai/faux : la réponse doit être vrai ou faux")
        return {"id": qid, "kind": "truefalse", "prompt": prompt.strip(), "truth": truth == "vrai"}
    if kind == "ordre":
        items = [a.strip() for a in value.split(">")]
        if len(items) < 3 or len(items) > 6 or any(not a for a in items):
            err(where, "ordre : entre 3 et 6 éléments")
        if len(set(items)) != len(items):
            err(where, "ordre : deux éléments identiques")
        return {"id": qid, "kind": "order", "prompt": "Remets dans l'ordre", "items": items}
    return None


def parse_lessons(path):
    lessons, current = [], None
    for n, line in lines(path):
        where = f"{path.name}:{n}"
        if line.startswith("## "):
            current = {"id": line[3:].strip(), "cards": [], "detail": [], "questions": [], "books": [], "kind": "histoire", "file": path.name}
            lessons.append(current)
            continue
        if current is None:
            err(where, "ligne hors d'une leçon")
            continue
        key, value = split_key(line)
        if key in ("title", "ref", "date", "retenir"):
            current[key] = value
        elif key == "kind":
            current["kind"] = value
        elif key == "books":
            current["books"] = value.split()
        elif key == "card":
            parts = [p.strip() for p in value.split("|", 1)]
            if len(parts) != 2 or not parts[0] or not parts[1]:
                err(where, "carte : « titre | texte »")
                continue
            current["cards"].append({"title": parts[0], "text": parts[1]})
        elif key == "detail":
            current["detail"].append(value)
        elif key in ("q", "vf", "ordre"):
            q = parse_question(key, value, where, current["id"], len(current["questions"]) + 1)
            if q:
                current["questions"].append(q)
        else:
            err(where, f"clé inconnue : {line[:40]}")
    return lessons


def parse_books(path):
    books, current = [], None
    for n, line in lines(path):
        where = f"{path.name}:{n}"
        if line.startswith("## "):
            current = {"id": line[3:].strip(), "greek": False, "stories": []}
            books.append(current)
            continue
        if current is None:
            err(where, "ligne hors d'un livre")
            continue
        key, value = split_key(line)
        mapping = {"name": "name", "group": "group", "chapters": "chapters", "era": "era", "phrase": "phrase",
                   "resume": "summary", "quand": "when", "auteur": "author", "eglise": "church"}
        if key in mapping:
            current[mapping[key]] = value
        elif key == "grec":
            current["greek"] = value == "oui"
        elif key == "histoires":
            current["stories"] = [s.strip() for s in value.split(";") if s.strip()]
        elif key == "verset":
            parts = [p.strip() for p in value.split("|")]
            if len(parts) != 2:
                err(where, "verset : « texte | référence »")
                continue
            current["verse"] = {"text": parts[0], "ref": parts[1]}
        else:
            err(where, f"clé inconnue : {line[:40]}")
    return books


def main():
    eras = parse_eras(SRC / "eras.txt")
    lessons = []
    for path in sorted(SRC.glob("lecons-*.txt")):
        lessons += parse_lessons(path)
    books = parse_books(SRC / "livres.txt")

    era_ids = {e["id"] for e in eras}
    book_ids = [b["id"] for b in books]
    group_names = {g[0] for g in GROUPS}
    if len(set(book_ids)) != len(book_ids):
        err("livres", "id en double")
    for b in books:
        for key in ("name", "group", "chapters", "era", "phrase", "summary", "when", "author", "verse"):
            if not b.get(key):
                err(f"livre {b['id']}", f"il manque « {key} »")
        if b.get("group") not in group_names:
            err(f"livre {b['id']}", f"groupe inconnu « {b.get('group')} »")
        if b.get("era") not in era_ids:
            err(f"livre {b['id']}", f"époque inconnue « {b.get('era')} »")

    lesson_ids = [l["id"] for l in lessons]
    if len(set(lesson_ids)) != len(lesson_ids):
        err("leçons", "id en double : " + ", ".join(sorted({i for i in lesson_ids if lesson_ids.count(i) > 1})))
    used = [item["lesson"] for e in eras for item in e["items"] if "lesson" in item]
    for lid in lesson_ids:
        if used.count(lid) != 1:
            err(f"leçon {lid}", f"placée {used.count(lid)} fois dans eras.txt (il faut 1)")
    for lid in used:
        if lid not in lesson_ids:
            err("eras.txt", f"leçon inconnue « {lid} »")

    era_of = {item["lesson"]: e["id"] for e in eras for item in e["items"] if "lesson" in item}
    for l in lessons:
        where = f"{l['file']} {l['id']}"
        for key in ("title", "ref", "date", "retenir"):
            if not l.get(key):
                err(where, f"il manque « {key} »")
        if not 3 <= len(l["cards"]) <= 7:
            err(where, f"{len(l['cards'])} cartes (il en faut 3 à 7)")
        if len(l["questions"]) < 6:
            err(where, f"{len(l['questions'])} questions (il en faut au moins 6)")
        if not l["detail"]:
            err(where, "pas de texte détaillé")
        for b in l["books"]:
            if b not in book_ids:
                err(where, f"livre inconnu « {b} »")
        for c in l["cards"]:
            if len(c["text"]) > 420:
                err(where, f"carte « {c['title']} » trop longue ({len(c['text'])} caractères)")
        l["era"] = era_of.get(l["id"], "")
        del l["file"]

    if errors:
        print(f"{len(errors)} problème(s) :")
        for e in errors:
            print("  -", e)
        sys.exit(1)

    order = {lid: i for i, lid in enumerate(used)}
    lessons.sort(key=lambda l: order[l["id"]])
    data = {
        "eras": eras,
        "lessons": lessons,
        "books": books,
        "groups": [{"id": g[0], "testament": g[1], "title": g[2]} for g in GROUPS],
    }
    OUT.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    if "--stats" in sys.argv:
        q = sum(len(l["questions"]) for l in lessons)
        words = sum(len(" ".join([c["text"] for c in l["cards"]] + l["detail"]).split()) for l in lessons)
        print(f"{len(eras)} époques, {len(lessons)} leçons, {q} questions, {len(books)} livres, ~{words} mots de leçons")
        for e in eras:
            n = sum(1 for i in e["items"] if "lesson" in i)
            print(f"  {e['number']:2}. {e['title']} : {n} leçon(s), {len(e['items']) - n} repère(s)")
    print(f"OK → {OUT.relative_to(ROOT)} ({OUT.stat().st_size // 1024} Ko)")


if __name__ == "__main__":
    main()
