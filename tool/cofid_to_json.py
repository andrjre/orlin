# Converts CoFID 2021 (gov.uk, Open Government Licence v3.0) to assets/foods_uk.json:
# [name, kcal, protein, carbs, fat, group] per 100 g.
# Usage: python3 -I tool/cofid_to_json.py CoFID.xlsx assets/foods_uk.json

import sys, json, openpyxl
wb = openpyxl.load_workbook(sys.argv[1], read_only=True)
ws = wb['1.3 Proximates']
rows = list(ws.iter_rows(values_only=True))
head = rows[0]
ix = {h: i for i, h in enumerate(head) if h}
def num(v):
    if v is None: return None
    s = str(v).strip()
    if s in ('Tr', 'tr'): return 0.0
    try: return round(float(s), 1)
    except ValueError: return None
out = []
for r in rows[3:]:
    name = r[ix['Food Name']]
    if not name: continue
    kcal = num(r[ix['Energy (kcal) (kcal)']])
    if kcal is None: continue
    p, f, c = num(r[ix['Protein (g)']]), num(r[ix['Fat (g)']]), num(r[ix['Carbohydrate (g)']])
    out.append([str(name).strip(), kcal, p or 0, c or 0, f or 0, str(r[ix['Group']] or '')])
json.dump(out, open(sys.argv[2], 'w'), ensure_ascii=False, separators=(',', ':'))
print(len(out), 'foods')
for x in out[:3] + [o for o in out if o[0].lower().startswith('potatoes, old, boiled')][:2]: print(x)
