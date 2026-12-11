"""Builds app/data/cofid_generic_foods.csv from the CoFID spreadsheet.

CoFID (McCance and Widdowson's Composition of Foods Integrated Dataset) is the
UK's reference list of generic foods, published on gov.uk:
https://www.gov.uk/government/publications/composition-of-foods-integrated-dataset-cofid

Usage (needs openpyxl, which the API itself doesn't):

    pip install openpyxl
    python scripts/import_cofid.py path/to/McCance_Widdowsons_CoFID_2021.xlsx

Only the "Proximates" sheet is read: energy, protein, fat, carbohydrate,
sugars and fibre per 100 g of edible portion.
"""

import csv
import re
import sys
from pathlib import Path

OUTPUT = Path(__file__).resolve().parents[1] / "app" / "data" / "cofid_generic_foods.csv"

# Output column -> patterns that match the CoFID header, tried in order.
COLUMNS = {
    "food_code": [r"^food code$"],
    "name": [r"^food name$"],
    "group": [r"^group$"],
    "calories": [r"^energy \(kcal\)", r"^energy.*kcal"],
    "protein": [r"^protein"],
    "fat": [r"^fat"],
    "carbs": [r"^carbohydrate"],
    "sugar": [r"^total sugars"],
    "fibre": [r"^aoac fibre", r"^nsp", r"fibre"],
}

def _clean(value):
    if value is None:
        return ""
    return " ".join(str(value).split())


def _number(value):
    text = _clean(value)
    if not text or text.upper() == "N":
        return ""
    if text.lower() in {"tr", "trace"}:
        return "0"
    text = text.replace(",", "")
    try:
        number = float(text)
    except ValueError:
        return ""
    return f"{number:g}"


def _find_sheet(workbook):
    for name in workbook.sheetnames:
        if "proximate" in name.lower():
            return workbook[name]
    raise SystemExit(f"No Proximates sheet in {workbook.sheetnames}")


def _header_map(rows):
    for index, row in enumerate(rows):
        headers = [_clean(cell).lower() for cell in row]
        if "food code" not in headers or "food name" not in headers:
            continue
        mapping = {}
        for key, patterns in COLUMNS.items():
            for pattern in patterns:
                match = next(
                    (i for i, header in enumerate(headers) if re.search(pattern, header)),
                    None,
                )
                if match is not None:
                    mapping[key] = match
                    break
        missing = [key for key in ("food_code", "name", "calories") if key not in mapping]
        if missing:
            raise SystemExit(f"Couldn't find columns {missing} in the header row.")
        return index, mapping
    raise SystemExit("Couldn't find the header row (looked for 'Food Code' and 'Food Name').")


def main(path: str) -> None:
    from openpyxl import load_workbook

    workbook = load_workbook(path, read_only=True, data_only=True)
    rows = list(_find_sheet(workbook).iter_rows(values_only=True))
    header_index, mapping = _header_map(rows)

    foods = []
    for row in rows[header_index + 1 :]:
        record = {
            key: (_clean(row[i]) if key in {"food_code", "name", "group"} else _number(row[i]))
            for key, i in mapping.items()
            if i < len(row)
        }
        code, name = record.get("food_code", ""), record.get("name", "")
        # Unit and short-name rows under the header have no food code shape.
        if not re.match(r"^\d{2}-\d{3}$", code) or not name or not record.get("calories"):
            continue
        foods.append(record)

    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    fields = ["food_code", "name", "group", "calories", "protein", "carbs", "fat", "fibre", "sugar"]
    with OUTPUT.open("w", newline="", encoding="utf-8") as handle:
        writer = csv.DictWriter(handle, fieldnames=fields, extrasaction="ignore")
        writer.writeheader()
        for record in sorted(foods, key=lambda r: r["food_code"]):
            writer.writerow({field: record.get(field, "") for field in fields})

    print(f"Wrote {len(foods)} foods to {OUTPUT}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    main(sys.argv[1])
