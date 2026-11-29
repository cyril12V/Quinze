"""Vérifie les symboles Yahoo du plan d'épargne (1 an, quotidien) et la recherche de symboles."""
import json, urllib.request, urllib.parse, datetime
UA = {"User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 Clair/1.0"}
def get(url):
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=20) as r:
        return json.loads(r.read())
for s in ["AAPL", "DLR", "MSFT", "BTC-EUR", "SOL-EUR", "SXR8.DE", "CSPX.L", "ETH-EUR", "V", "PPFB.DE", "IGLN.L", "SGLN.L", "4GLD.DE"]:
    try:
        r = get("https://query1.finance.yahoo.com/v8/finance/chart/" + urllib.parse.quote(s) + "?range=1y&interval=1d")["chart"]["result"][0]
        m = r["meta"]; closes = [c for c in r["indicators"]["quote"][0]["close"] if c]
        print("OK", s, m.get("longName") or m.get("shortName"), m.get("currency"), m.get("regularMarketPrice"),
              "prev", m.get("chartPreviousClose"), "points", len(closes), "first", closes[0] if closes else None,
              datetime.datetime.utcfromtimestamp(m.get("regularMarketTime", 0)))
    except Exception as e:
        print("BAD", s, e)
for q in ["digital realty", "ishares physical gold", "core s&p 500", "solana"]:
    try:
        res = get("https://query1.finance.yahoo.com/v1/finance/search?" + urllib.parse.urlencode({"q": q, "quotesCount": 6, "newsCount": 0, "lang": "fr-FR"}))
        print("SEARCH", q, [(x.get("symbol"), x.get("shortname"), x.get("quoteType"), x.get("exchange")) for x in res.get("quotes", [])])
    except Exception as e:
        print("BAD search", q, e)
