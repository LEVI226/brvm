#!/usr/bin/env python3
"""
BRVM full data collector (stdlib only, Python 3.8+).

Récupère :
  - cours du jour des actions (brvm.org)  -> data/quotes_latest.csv
  - secteurs (brvm.org, pages par secteur)  -> colonne 'secteur'
  - indices + activité du marché (brvm.org) -> data/market_latest.json
  - historique OHLCV quotidien de chaque titre + indices (sikafinance)
                                            -> data/history/<TICKER>.csv
  - dividendes (richbourse)                 -> data/dividends.csv
  - Bulletins Officiels de la Cote (PDF)    -> data/boc.csv
  - convocations d'AG (PDF)                 -> data/ag.csv

Usage :  python brvm_collect.py [--since 2015-01-01] [--only SNTS,ORAC] [--workers 6]
Le script est incrémental : un CSV d'historique existant n'est complété
qu'à partir de sa dernière date.
"""
import argparse, csv, datetime as dt, html, json, os, re, sys, time, urllib.request
from concurrent.futures import ThreadPoolExecutor, as_completed

UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) BRVM-personal-collector"
ROOT = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(ROOT, "data")
SECTORS = {194: "Consommation de Base", 195: "Consommation Discrétionnaire",
           196: "Energie", 197: "Industriels", 198: "Services Financiers",
           199: "Services Publics", 200: "Télécommunications"}
COUNTRY = {"C": "ci", "S": "sn", "B": "bj", "F": "bf", "T": "tg", "M": "ml", "N": "ne"}
INDICES = {"BRVMC": "BRVM-C", "BRVM30": "BRVM-30"}


def http(url, data=None, tries=5, timeout=40):
    last = None
    for i in range(tries):
        try:
            req = urllib.request.Request(url, data=data, headers={"User-Agent": UA})
            if data is not None:
                req.add_header("Content-Type", "application/json")
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read().decode("utf-8", "ignore")
        except Exception as e:  # réseau instable -> retry exponentiel
            last = e
            time.sleep(1.5 * (2 ** i))
    raise RuntimeError(f"{url}: {last}")


def txt(s):
    return html.unescape(re.sub(r"<[^>]+>", "", s)).replace("\xa0", " ").strip()


def num(s):
    s = txt(s).replace("FCFA", "").replace("%", "").replace(" ", "").replace(",", ".")
    try:
        return float(s)
    except ValueError:
        return None


def parse_quotes(h):
    i = h.rfind('<table class="table table-hover')
    body = h[i:h.find("</table>", i)]
    out = []
    for row in re.findall(r"<tr>(.*?)</tr>", body, re.S):
        c = re.findall(r"<td[^>]*>(.*?)</td>", row, re.S)
        if len(c) >= 7:
            out.append({"symbole": txt(c[0]), "nom": txt(c[1]), "volume": num(c[2]),
                        "veille": num(c[3]), "ouverture": num(c[4]),
                        "cloture": num(c[5]), "variation_pct": num(c[6])})
    return out


def parse_activity(h):
    i = h.find('class="activity table')
    body = h[i:h.find("</table>", i)]
    res = {}
    for row in re.findall(r"<tr>(.*?)</tr>", body, re.S):
        c = re.findall(r"<td[^>]*>(.*?)</td>", row, re.S)
        if len(c) >= 2:
            res[txt(c[0])] = {"valeur": num(c[1]), "variation_pct": num(c[2]) if len(c) > 2 and txt(c[2]) else None}
    m = re.search(r'class="header-seance">([^<]+)<', h)
    return {"seance": txt(m.group(1)) if m else None, "fermee": "seance-fermee" in h, "activite": res}


def sika_ticker(sym):
    return sym if sym in INDICES else f"{sym}.{COUNTRY.get(sym[-1], 'ci')}"


def sika_chunk(ticker, d0, d1):
    body = json.dumps({"ticker": ticker, "datedeb": d0.isoformat(), "datefin": d1.isoformat(), "xperiod": "0"}).encode()
    j = json.loads(http("https://www.sikafinance.com/api/general/GetHistos", body))
    if not isinstance(j.get("lst"), list):
        return []
    return [{"date": dt.datetime.strptime(x["Date"], "%d/%m/%Y").date().isoformat(), "open": x["Open"],
             "high": x["High"], "low": x["Low"], "close": x["Close"], "volume": x["Volume"]} for x in j["lst"]]


def history(sym, since):
    path = os.path.join(DATA, "history", f"{sym}.csv")
    rows = {}
    if os.path.exists(path):
        with open(path, newline="", encoding="utf-8") as f:
            for r in csv.DictReader(f):
                rows[r["date"]] = r
        if rows:
            since = max(since, dt.date.fromisoformat(max(rows)) - dt.timedelta(days=5))
    end, empty = dt.date.today(), 0
    while end >= since:
        start = max(since, end - dt.timedelta(days=88))
        chunk = sika_chunk(sika_ticker(sym), start, end)
        empty = 0 if chunk else empty + 1
        for r in chunk:
            rows[r["date"]] = r
        if empty >= 6:  # ~18 mois sans données -> début de cotation atteint
            break
        end = start - dt.timedelta(days=1)
    with open(path, "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=["date", "open", "high", "low", "close", "volume"])
        w.writeheader()
        for d in sorted(rows):
            w.writerow({k: rows[d][k] for k in w.fieldnames})
    return sym, len(rows)


def dividends():
    out, seen = [], set()
    first = http("https://www.richbourse.com/common/dividende/index")
    m = re.search(r'name="exercice" value="(\d{4})"', first)
    cur = int(m.group(1)) if m else dt.date.today().year - 1
    for ex in range(cur, 2009, -1):
        try:
            h = first if ex == cur else http(f"https://www.richbourse.com/common/dividende/index?exercice={ex}", tries=2)
        except Exception:
            break
        trs = re.findall(r'<tr data-key="\d+">(.*?)</tr>', h, re.S)
        new = 0
        for tr in trs:
            soc = re.search(r'rb-div-societe"><a[^>]*>(.*?)</a>\s*<span class="rb-div-sym">(.*?)</span>', tr, re.S)
            tds = dict(re.findall(r'data-libelle="([^"]+)">(.*?)</td>', tr, re.S))
            dates = re.findall(r'<time datetime="([\d-]+)"', tr)
            st = re.search(r'rb-div-badge[^"]*"[^>]*>(.*?)<', tr)
            if not soc:
                continue
            rec = {"exercice": ex, "symbole": txt(soc.group(2)), "societe": txt(soc.group(1)),
                   "dividende_net": num(tds.get("Dividende net (FCFA)", "")),
                   "rendement_pct": num(tds.get("Rendement", "")),
                   "detachement": dates[0] if dates else "", "paiement": dates[1] if len(dates) > 1 else "",
                   "statut": txt(st.group(1)) if st else ""}
            key = (rec["symbole"], rec["detachement"], rec["dividende_net"])
            if key not in seen:
                seen.add(key); out.append(rec); new += 1
        if new == 0:
            break
    return out


def pdf_list(url, pattern):
    h = http(url)
    links = sorted(set(re.findall(r'href="(https://www\.brvm\.org/sites/default/files/[^"]+\.pdf)"', h)), reverse=True)
    return [{"url": u, "fichier": u.rsplit("/", 1)[1]} for u in links if re.search(pattern, u)]


def write_csv(name, rows):
    if not rows:
        return
    with open(os.path.join(DATA, name), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader(); w.writerows(rows)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--since", default="2015-01-01")
    ap.add_argument("--only", default="")
    ap.add_argument("--workers", type=int, default=6)
    a = ap.parse_args()
    os.makedirs(os.path.join(DATA, "history"), exist_ok=True)

    print("[1/5] Cours du jour + indices (brvm.org)")
    h = http("https://www.brvm.org/fr/cours-actions/0")
    quotes = parse_quotes(h)
    market = parse_activity(h)
    sector_of = {}
    for sid, sname in SECTORS.items():
        for q in parse_quotes(http(f"https://www.brvm.org/fr/cours-actions/{sid}")):
            sector_of[q["symbole"]] = sname
    for q in quotes:
        q["secteur"] = sector_of.get(q["symbole"], "")
        q["pays"] = COUNTRY.get(q["symbole"][-1], "ci").upper()
    write_csv("quotes_latest.csv", quotes)
    market["collecte"] = dt.datetime.now().isoformat(timespec="seconds")
    json.dump(market, open(os.path.join(DATA, "market_latest.json"), "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print(f"   {len(quotes)} titres, séance: {market['seance']}")

    print("[2/5] Dividendes (richbourse)")
    try:
        div = dividends(); write_csv("dividends.csv", div); print(f"   {len(div)} lignes")
    except Exception as e:
        print("   échec:", e)

    print("[2b] Historique dividendes 4 ans + détachements à venir (sikafinance)")
    try:
        h = http("https://www.sikafinance.com/marches/dividendes")
        t2 = re.search(r'id="tblDiv2">(.*?)</table>', h, re.S)
        years = [int(y) for y in re.findall(r"Div\. (\d{4})", t2.group(1))]
        rows = []
        for tr in re.findall(r"<tr>(.*?)</tr>", t2.group(1), re.S):
            c = re.findall(r"<td[^>]*>(.*?)</td>", tr, re.S)
            m = re.search(r"cotation_([A-Z0-9]+)\.", tr)
            if not m or len(c) < 1 + 2 * len(years):
                continue
            for i, y in enumerate(years):
                rows.append({"symbole": m.group(1), "societe": txt(c[0]), "exercice": y,
                             "dividende": num(c[1 + 2 * i]), "rendement_pct": num(c[2 + 2 * i])})
        write_csv("dividends_history.csv", rows)
        t1 = re.search(r'id="tbdDiv">(.*?)</table>', h, re.S)
        up = []
        for tr in re.findall(r"<tr>(.*?)</tr>", t1.group(1) if t1 else "", re.S):
            c = re.findall(r"<td[^>]*>(.*?)</td>", tr, re.S)
            m = re.search(r"cotation_([A-Z0-9]+)\.", tr)
            if len(c) >= 4:
                up.append({"symbole": m.group(1) if m else "", "societe": txt(c[1]), "detachement": txt(c[0]),
                           "montant": num(c[2]), "rendement_pct": num(c[3])})
        write_csv("dividends_upcoming.csv", up)
        print(f"   {len(rows)} lignes historiques, {len(up)} détachements à venir")
    except Exception as e:
        print("   échec:", e)

    print("[2c] Avis BRVM + annonces émetteurs (brvm.org)")
    news = []
    def brvm_table(url, source):
        out = []
        for tr in re.findall(r'<tr class="(?:odd|even)[^"]*">(.*?)</tr>', http(url), re.S):
            def cell(cls):
                m = re.search(r'<td class="views-field views-field-' + cls + r'[^"]*"[^>]*>(.*?)</td>', tr, re.S)
                return txt(m.group(1)) if m else ""
            d = re.search(r'content="(\d{4}-\d{2}-\d{2})T', tr)
            pdf = re.search(r'href="(https?://[^"]+)"', tr)
            out.append({"date": d.group(1) if d else "", "source": source, "societe": cell("og-group-ref"),
                        "titre": cell("title"), "url": pdf.group(1) if pdf else ""})
        return out
    try:
        for p in range(0, 10):
            news += brvm_table(f"https://www.brvm.org/fr/marche/avis-et-publications/avis?page={p}", "Avis BRVM")
        for t in ["communiques", "convocations-assemblees-generales", "notations-financieres",
                  "changements-de-dirigeants", "franchissements-de-seuil", "projets-de-resolution"]:
            for p in range(0, 5):
                news += brvm_table(f"https://www.brvm.org/fr/emetteurs/type-annonces/{t}?page={p}", t)
        ops = re.compile(r"\bOPV\b|offre publique|introduction|premi[eè]re cotation|souscription|emprunt obligataire|"
                         r"augmentation de capital|appel public|fractionnement|radiation|\bOP[ARE]\b", re.I)
        for n in news:
            n["operation"] = bool(ops.search(n["titre"]))
        news.sort(key=lambda n: n["date"], reverse=True)
        write_csv("annonces.csv", news)
        print(f"   {len(news)} annonces dont {sum(n['operation'] for n in news)} opérations (OPV, cotations, splits…)")
    except Exception as e:
        print("   échec:", e)

    print("[3/5] BOC + AG (brvm.org)")
    try:
        write_csv("boc.csv", pdf_list("https://www.brvm.org/fr/bulletins-officiels-de-la-cote", r"boc_"))
        write_csv("ag.csv", pdf_list("https://www.brvm.org/fr/emetteurs/type-annonces/convocations-assemblees-generales", r"assemblee"))
    except Exception as e:
        print("   échec:", e)

    syms = [q["symbole"] for q in quotes] + list(INDICES)
    if a.only:
        syms = [s.strip().upper() for s in a.only.split(",")]
    print(f"[4/5] Historique quotidien de {len(syms)} séries depuis {a.since} (sikafinance)")
    since = dt.date.fromisoformat(a.since)
    total = 0
    with ThreadPoolExecutor(a.workers) as ex:
        futs = {ex.submit(history, s, since): s for s in syms}
        for f in as_completed(futs):
            try:
                s, n = f.result(); total += n; print(f"   {s:6s} {n:5d} séances")
            except Exception as e:
                print(f"   {futs[f]:6s} ÉCHEC {e}")

    print("[5/5] Bundle JSON")
    bundle = {"market": market, "quotes": quotes,
              "dividends": list(csv.DictReader(open(os.path.join(DATA, "dividends.csv"), encoding="utf-8"))) if os.path.exists(os.path.join(DATA, "dividends.csv")) else []}
    json.dump(bundle, open(os.path.join(DATA, "brvm_bundle.json"), "w", encoding="utf-8"), ensure_ascii=False)
    print(f"Terminé : {total} lignes d'historique dans {DATA}")


if __name__ == "__main__":
    main()
