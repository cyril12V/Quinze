#!/usr/bin/env python3
"""Cartes du widget Nofri : vérifie tools/nofri/cartes.txt et écrit Nofri/Sources/Shared/FlashDeck.swift.

Le fichier Swift est compilé dans l'app et dans le widget (dossier Nofri/Sources/Shared), sans ressource à copier.
python3 tools/nofri/build_cards.py [--stats]
"""
import hashlib
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "tools/nofri/cartes.txt"
OUT = ROOT / "Nofri/Sources/Shared/FlashDeck.swift"
MAX_QUESTION = 120
MAX_ANSWER = 165


def swift(text: str) -> str:
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main() -> None:
    categories: list[str] = []
    cards: list[dict] = []
    errors: list[str] = []
    for number, raw in enumerate(SRC.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("//"):
            continue
        where = f"cartes.txt:{number}"
        tag, text = line[:1], line[1:].strip()
        if tag == "#":
            categories.append(text)
        elif tag == "?":
            if not categories:
                errors.append(f"{where} : carte avant toute catégorie")
                continue
            cards.append({"category": len(categories) - 1, "question": text, "answer": "", "more": "", "line": where})
        elif tag in "=+":
            if not cards:
                errors.append(f"{where} : réponse sans question")
                continue
            key = "answer" if tag == "=" else "more"
            if cards[-1][key]:
                errors.append(f"{where} : deux lignes « {tag} » pour la même carte")
            cards[-1][key] = text
        else:
            errors.append(f"{where} : ligne inconnue « {line[:30]} »")

    seen: dict[str, str] = {}
    for card in cards:
        where = card["line"]
        if not card["answer"]:
            errors.append(f"{where} : pas de réponse")
        if len(card["question"]) > MAX_QUESTION:
            errors.append(f"{where} : question trop longue ({len(card['question'])} > {MAX_QUESTION})")
        if len(card["answer"]) > MAX_ANSWER:
            errors.append(f"{where} : réponse trop longue pour le widget ({len(card['answer'])} > {MAX_ANSWER})")
        card["id"] = hashlib.sha1(card["question"].encode("utf-8")).hexdigest()[:10]
        if card["id"] in seen:
            errors.append(f"{where} : même question que {seen[card['id']]}")
        seen[card["id"]] = where

    if errors:
        print(f"{len(errors)} problème(s) :")
        for e in errors:
            print("  -", e)
        sys.exit(1)

    lines = [
        "// Généré par tools/nofri/build_cards.py à partir de tools/nofri/cartes.txt : ne pas modifier à la main.",
        "",
        "enum FlashDeck {",
        "    static let categories: [String] = [",
        *[f"        {swift(c)}," for c in categories],
        "    ]",
        "",
        "    static let cards: [FlashCard] = [",
    ]
    for card in cards:
        more = swift(card["more"]) if card["more"] else "nil"
        lines.append(f"        FlashCard(id: {swift(card['id'])}, category: {card['category']},")
        lines.append(f"                  question: {swift(card['question'])},")
        lines.append(f"                  answer: {swift(card['answer'])},")
        lines.append(f"                  more: {more}),")
    lines += ["    ]", "}", ""]
    OUT.write_text("\n".join(lines), encoding="utf-8")
    if "--stats" in sys.argv:
        for i, name in enumerate(categories):
            print(f"  {name} : {sum(1 for c in cards if c['category'] == i)} cartes")
    print(f"OK → {OUT.relative_to(ROOT)} : {len(cards)} cartes, {len(categories)} catégories")


if __name__ == "__main__":
    main()
