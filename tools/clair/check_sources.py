"""Vérifie depuis un serveur GitHub que chaque source de Clair répond, et montre ses 2 premiers titres.
Usage : python3 tools/clair/check_sources.py"""
import json, re, sys, urllib.request, urllib.parse, datetime
UA = {"User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Clair/1.0"}
def get(url):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=20) as r:
        return r.status, r.read()
src = json.load(open("Clair/Resources/sources.json"))
bad = 0
def show(label, url):
    global bad
    try:
        status, body = get(url)
        text = body.decode("utf-8", "replace")
        titles = re.findall(r"<item>.*?<title>(?:<!\[CDATA\[)?(.*?)(?:\]\]>)?</title>.*?<pubDate>(.*?)</pubDate>", text, re.S)[:2]
        print(f"OK  {status} {label}: {len(re.findall('<item>', text))} items", [t[0][:70] + ' | ' + t[1] for t in titles])
    except Exception as e:
        bad += 1
        print(f"BAD {label}: {e}")
for rubric in src["rubrics"]:
    for f in rubric["feeds"]:
        show(rubric["id"] + " / " + f["name"], f["url"])
for c in src["companies"][:4] + src["companies"][9:11]:
    url = "https://news.google.com/rss/search?" + urllib.parse.urlencode({"q": c["query"] + " when:3d", "hl": "fr", "gl": "FR", "ceid": "FR:fr"})
    show("company / " + c["name"], url)
for m in src["markets"] + [{"symbol": "AAPL"}, {"symbol": "MC.PA"}]:
    url = "https://query1.finance.yahoo.com/v8/finance/chart/" + urllib.parse.quote(m["symbol"]) + "?range=5d&interval=1d"
    try:
        status, body = get(url)
        meta = json.loads(body)["chart"]["result"][0]["meta"]
        print("OK  yahoo", m["symbol"], meta.get("regularMarketPrice"), meta.get("chartPreviousClose"), meta.get("currency"),
              datetime.datetime.utcfromtimestamp(meta.get("regularMarketTime", 0)))
    except Exception as e:
        bad += 1
        print("BAD yahoo", m["symbol"], e)
    try:
        s = m["symbol"].lower().replace("^fchi", "^cac").replace("^gspc", "^spx")
        status, body = get("https://stooq.com/q/l/?s=" + urllib.parse.quote(s) + "&f=sd2t2ohlcv&h&e=csv")
        print("    stooq", s, body.decode()[:120].replace("\n", " / "))
    except Exception as e:
        print("    stooq", m["symbol"], e)
d = datetime.date.today()
for url in [f"https://api.wikimedia.org/feed/v1/wikipedia/fr/onthisday/selected/{d.month:02d}/{d.day:02d}",
            f"https://fr.wikipedia.org/api/rest_v1/feed/onthisday/selected/{d.month:02d}/{d.day:02d}"]:
    try:
        status, body = get(url)
        sel = json.loads(body).get("selected", [])
        print("OK  wikipedia", status, len(sel), [(x["year"], x["text"][:60]) for x in sel[:2]])
    except Exception as e:
        print("BAD wikipedia", url, e)
print("sources en échec :", bad)
