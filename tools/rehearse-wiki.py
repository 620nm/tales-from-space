#!/usr/bin/env python3
"""Build real, disposable guide variants without changing the pack's sources."""

import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

PACK = Path(__file__).resolve().parents[1]
WATER = "content/lib/matter/water_energy.luau"
WATER_DEFINITION = "content/substances/water.luau"
BURNS = "content/lib/fuel_burns.luau"
WELDER = "content/items/tools/welder.luau"
CANARY = "canary_721"


def check(ok, message):
    if not ok:
        raise RuntimeError(message)


def edit(path, before, after):
    source = path.read_text()
    check(source.count(before) == 1, f"Expected one match in {path.name}")
    path.write_text(source.replace(before, after))


def load(path):
    return json.loads(path.read_bytes())


def save(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def language(release):
    return next(row for row in release["documents"]["locales"] if row["locale"] == "en")


def page(release, name):
    return next(row for row in language(release)["pages"] if row["id"] == name)


def item(release, name):
    return next(row for row in language(release)["entries"] if row["page"] == name)


def substance_ids(disclosure):
    return {row["id"] for row in disclosure["entries"] if row["kind"] == "substance"}


def links(release, name, kind):
    return next(block["pages"] for block in page(release, name)["blocks"] if block["type"] == kind)


def water(release, boiling):
    facts = item(release, "water")["facts"]
    expected = [
        ("molar_mass", 18.015, "g/mol", None),
        ("melting_point", 273.15, "K", 101325),
        ("boiling_point", boiling, "K", 101325),
    ]
    actual = [(f["key"], f["value"], f["unit"], f.get("pressure_pa")) for f in facts]
    check(actual[:3] == expected, "Wrong mass, temperature or pressure in the pilot")
    check(("gas_heat_capacity", 26.9, "J/(mol·K)", None) in actual, "Missing gas heat capacity")
    check(("heat_of_vaporization", 40660, "J/mol", None) in actual, "Missing latent heat")
    check(not any(f["key"] == "autoignition_temperature" for f in facts), "Invented ignition")


def ignition(release):
    return {entry["id"]: fact["value"] for entry in language(release)["entries"]
            for fact in entry["facts"] if fact["key"] == "autoignition_temperature"}


class Export:
    def __init__(self, args):
        self.engine = args.engine.resolve(strict=True)
        self.web = args.web.resolve(strict=True)
        self.out = args.out.resolve()
        self.out.mkdir(mode=0o700, parents=True)
        self.binaries = self.engine / "target/debug"
        self.receipts = {}

    def run(self, source, name, *, error=None):
        path = self.out / f"{name}.json"
        command = [
            self.binaries / "xtask", "build-wiki", "--pack", source,
            "--web", self.web, "--server", self.binaries / "lunatic-server", "--out", path,
        ]
        started = time.monotonic()
        result = subprocess.run(command, cwd=self.engine, capture_output=True, text=True, timeout=120)
        seconds = round(time.monotonic() - started, 3)
        if error:
            check(result.returncode and error in result.stderr and not path.exists(),
                  f"Missing expected diagnostic for {name}")
            return
        if result.returncode:
            raise RuntimeError(f"{name} failed\n{result.stderr[-1600:]}")
        raw = path.read_bytes()
        check(CANARY.encode() not in raw, "Private output")
        doc = json.loads(raw)
        receipt = dict(doc["release"], docs_digest=doc["docs_digest"],
                       sha256=hashlib.sha256(raw).hexdigest(), seconds=seconds)
        self.receipts[name] = receipt
        print(f"{name} {receipt['sha256']} {seconds}s", flush=True)
        return doc

    def copy(self, root):
        # A nested tree inherits the checkout revision without a new Git worktree.
        # The two independent digests identify its controlled, uncommitted differences.
        for folder in ("assets", "content", "locale", "server_locale", "maps", "reference", "ui", "wiki"):
            shutil.copytree(PACK / folder, root / folder, ignore=shutil.ignore_patterns("node_modules"))
        for filename in (".luaurc", "mod.toml", "modlist.toml"):
            shutil.copyfile(PACK / filename, root / filename)

    def first_pair(self, root):
        disclosure = load(root / "wiki/public.json")
        disclosure["entries"] = [row for row in disclosure["entries"] if row["page"] == "water"]
        save(root / "wiki/public.json", disclosure)
        for article in (root / "wiki/en").glob("*.md"):
            if article.stem != "water":
                article.unlink()
        a = self.run(root, "water-a")
        edit(root / WATER, "boil = 373.15", "boil = 374.15")
        b = self.run(root, "water-b")
        water(a, 373.15)
        water(b, 374.15)
        check(a["schema"] == 3 and b["schema"] == 3, "Selected swatches must use schema 3")
        check(page(a, "water") == page(b, "water"), "Water prose changed")
        check(item(a, "water")["swatch"] == item(b, "water")["swatch"],
              "A phase change changed the swatch")
        check(len(language(a)["pages"]) == len(language(b)["pages"]) == 1, "Unexpected pilot pages")
        edit(root / WATER_DEFINITION, 'color = "#AAAAAA"', 'color = "#A9A9A9"')
        color = self.run(root, "water-color")
        check(item(a, "water")["swatch"] == {"source": "substance", "hex": "#AAAAAA"},
              "Water did not publish its loaded fill color")
        check(item(color, "water")["swatch"] == {"source": "substance", "hex": "#A9A9A9"},
              "A loaded color edit did not reach the swatch")
        check(page(a, "water") == page(color, "water"), "A swatch edit changed Water prose")
        water(color, 374.15)
        check(item(b, "water")["facts"] == item(color, "water")["facts"],
              "A swatch edit changed Water's physical facts")
        check(b["release"]["content_digest"] != color["release"]["content_digest"],
              "A swatch edit did not change the game identity")
        shutil.copyfile(PACK / WATER, root / WATER)
        shutil.copyfile(PACK / WATER_DEFINITION, root / WATER_DEFINITION)
        shutil.copytree(PACK / "wiki", root / "wiki", dirs_exist_ok=True)

    def legacy_schema(self, root):
        disclosure = load(root / "wiki/public.json")
        expected_substances = substance_ids(disclosure)
        expected_entries = {(row["kind"], row["id"]) for row in disclosure["entries"]}
        expected_pages = {row["page"] for row in disclosure["entries"]}
        check(len(expected_substances) == 65, "The roster must keep all 65 substances")
        field_set = next(row for row in disclosure["field_sets"] if row["id"] == "substance-physics")
        field_set["fields"].remove("swatch")
        save(root / "wiki/public.json", disclosure)
        legacy = self.run(root, "legacy-schema")
        check(legacy["schema"] == 2, "A roster without swatches must use schema 2")
        for locale in legacy["documents"]["locales"]:
            actual_entries = {(row["kind"], row["id"]) for row in locale["entries"]}
            check(actual_entries == expected_entries, f"Legacy schema lost entry IDs in {locale['locale']}")
            actual_pages = {row["id"] for row in locale["pages"]}
            check(expected_pages <= actual_pages, f"Legacy schema lost pages in {locale['locale']}")
            actual_substances = {row["id"] for row in locale["entries"] if row["kind"] == "substance"}
            check(actual_substances == expected_substances,
                  f"Legacy schema lost substance IDs in {locale['locale']}")
            check(not any("swatch" in row for row in locale["entries"]),
                  f"Legacy schema emitted unselected swatches in {locale['locale']}")
        shutil.copyfile(PACK / "wiki/public.json", root / "wiki/public.json")

    def publication_pair(self, root):
        a = self.run(PACK, "a")
        self.run(root, "repeat")
        check(self.receipts["a"]["sha256"] == self.receipts["repeat"]["sha256"],
              "Identical builds must have identical bytes")
        water(a, 373.15)
        check(links(a, "naphtha", "used_by") == ["welder"], "Unexpected fuel links")
        check(item(a, "welder")["fuel"] == "naphtha", "Missing forward link")
        check("wirecutters" in links(a, "tools", "index"), "Engineering control is absent")

        prose = root / "wiki/en/crowbar.md"
        with prose.open("a") as file:
            file.write("\nPut the tile back when you finish the repair.\n")
        docs = self.run(root, "docs")
        check(a["release"] == docs["release"] and a["docs_digest"] != docs["docs_digest"],
              "A guide-only revision must keep the game identity and change the docs digest")
        disclosure = load(root / "wiki/public.json")
        cuts = next(row for row in disclosure["entries"] if row["id"] == "wirecutters")
        cuts["groups"].remove("engineering")
        save(root / "wiki/public.json", disclosure)
        edit(root / WATER, "boil = 373.15", "boil = 374.15")
        edit(root / BURNS, "autoignition_k = 638.15", "autoignition_k = 639.15")
        b = self.run(root, "b")
        temperatures = dict(hydrogen=847, methane=813.15, ethane=777.59, hcn=813.15, ethanol=638.15)
        check(ignition(a) == temperatures, "Unexpected self-lit thresholds in A")
        check(ignition(b) == temperatures | {"ethanol": 639.15}, "Ignition edit did not reach B")
        check(page(a, "ethanol") == page(b, "ethanol"), "An ignition edit changed the page")
        water(b, 374.15)
        check(page(a, "water") == page(b, "water"), "A phase change must need no prose edit")
        check(page(a, "crowbar") != page(b, "crowbar"), "Prose edit did not reach B")
        expected = [p for p in links(a, "tools", "index") if p != "wirecutters"]
        check(links(b, "tools", "index") == expected, "Unexpected engineering index in B")
        check(a["release"]["version"] == b["release"]["version"] and
              a["release"]["content_digest"] != b["release"]["content_digest"], "Wrong game identity")
        for file in (WATER, BURNS, "wiki/public.json", "wiki/en/crowbar.md"):
            shutil.copyfile(PACK / file, root / file)
        return a

    def privacy(self, root, original):
        # Without an entry, even a declared consumer cannot contribute a backlink.
        consumer = root / f"content/items/tools/{CANARY}.luau"
        source = (root / "content/items/tools/screwdriver.luau").read_text()
        source = source.replace('id = "screwdriver"', f'id = "{CANARY}"')
        source = source.replace('name = "screwdriver"', f'name = "{CANARY}"')
        source = source.replace('    name_label = "lunatic/tfs:entity.screwdriver.name",\n', "")
        source = source.replace('    tool = "screwdriver",', '''    tool = "screwdriver",
    fuel = { substance = "naphtha", capacity = 3.0 },
    volume_ml = 550,''')
        consumer.write_text(source)
        hidden = root / f"wiki/en/{CANARY}.md"
        hidden.write_text(f"---\nid: {CANARY}\ntitle: {CANARY}\nsummary: {CANARY}\n"
                          f"reveal: restricted\n---\n\n{CANARY}\n")
        cutters = root / "content/items/tools/wirecutters.luau"
        edit(cutters, '    tool = "cutters",', '    tool = "cutters",\n'
             f'    hint_tags = {{ "{CANARY}" }},')
        candidate = self.run(root, "hidden")
        check(candidate["documents"] == original["documents"], "A private record affected the public wiki")
        check(candidate["release"]["content_digest"] != original["release"]["content_digest"],
              "The private consumer was missing from the pack")
        disclosure = load(root / "wiki/public.json")
        disclosure["entries"].append(dict(kind="item", id=CANARY, page=CANARY, fields=["label", "fuel"],
                                           tags=[], groups=[]))
        save(root / "wiki/public.json", disclosure)
        restricted = self.run(root, "restricted")
        check(restricted == candidate, "Restricted records changed the public projection")
        consumer.unlink()
        hidden.unlink()
        shutil.copyfile(PACK / cutters.relative_to(root), cutters)
        shutil.copyfile(PACK / "wiki/public.json", root / "wiki/public.json")

    def fuel(self, root):
        # Swap the fuels of two consumers. Identical article sources should now
        # give the reverse pair of links in both directions.
        disclosure = load(root / "wiki/public.json")
        ethanol = next(e for e in disclosure["entries"] if e["page"] == "ethanol")
        check(ethanol.pop("generate") == "always", "Expected a generated substance page")
        driver = next(e for e in disclosure["entries"] if e["page"] == "screwdriver")
        driver["fields"].append("fuel")
        save(root / "wiki/public.json", disclosure)
        (root / "wiki/en/ethanol.md").write_text(
            '---\nid: ethanol\ntitle: Ethanol\nsummary: Fuel fixture.\nreveal: always\n---\n\n'
            '{{infobox kind="substance" id="ethanol"}}\n\n'
            '{{value kind="substance" id="water" field="boiling_point"}}\n\n'
            '{{measure value="0.00075" unit="s" precision="2"}}\n\n'
            '{{used_by kind="substance" id="ethanol" relation="fuel"}}\n')
        second = root / "content/items/tools/screwdriver.luau"
        edit(second, '    tool = "screwdriver",', '''    tool = "screwdriver",
    fuel = { substance = "ethanol", capacity = 3.0 },
    volume_ml = 550,''')
        first = self.run(root, "fuel-a")
        edit(root / WELDER, 'substance = "naphtha"', 'substance = "ethanol"')
        edit(second, 'substance = "ethanol"', 'substance = "naphtha"')
        swapped = self.run(root, "fuel-b")
        for release, fuels in ((first, ("naphtha", "ethanol")), (swapped, ("ethanol", "naphtha"))):
            for tool, target in zip(("welder", "screwdriver"), fuels, strict=True):
                check(item(release, tool)["fuel"] == target, f"Wrong {tool} fuel")
                check(links(release, target, "used_by") == [tool], f"Wrong {target} users")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", type=Path, required=True)
    parser.add_argument("--web", type=Path, default=PACK / "target/web")
    parser.add_argument("--out", type=Path, required=True, help="New private directory for the release files")
    parser.add_argument("--water-only", action="store_true")
    export = Export(args := parser.parse_args())
    target = PACK / "target"
    target.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="wiki-check-", dir=target) as scratch:
        root = Path(scratch)
        export.copy(root)
        export.first_pair(root)
        if not args.water_only:
            export.legacy_schema(root)
            original = export.publication_pair(root)
            export.privacy(root, original)
            export.fuel(root)
    save(export.out / "receipts.json", export.receipts)


if __name__ == "__main__":
    main()
