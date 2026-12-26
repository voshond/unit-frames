import argparse
import csv
import gzip
import hashlib
import io
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from collections import defaultdict


ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / "data/forever-spells"
CACHE = ROOT / "examples/forever-spells"
OUTPUT = ROOT / "UnitFrames/Tracking/DotCatalog.lua"
BUFF_OUTPUT = ROOT / "UnitFrames/Tracking/BuffCatalog.lua"
HOT_OUTPUT = ROOT / "UnitFrames/Tracking/HotCatalog.lua"
AURA_OUTPUT = ROOT / "UnitFrames/Tracking/AuraCatalog.lua"
FIXTURE = ROOT / "tests/fixtures/dot_source.json"
CLASS_MASKS = {1: "WARRIOR", 2: "PALADIN", 4: "HUNTER", 8: "ROGUE", 16: "PRIEST", 64: "SHAMAN", 128: "MAGE", 256: "WARLOCK", 1024: "DRUID"}
CLASS_SETS = {3: "MAGE", 4: "WARRIOR", 5: "WARLOCK", 6: "PRIEST", 7: "DRUID", 8: "ROGUE", 9: "HUNTER", 10: "PALADIN", 11: "SHAMAN"}
BUFF_AURAS = {8: "hot", 69: "absorb"}
SELF_TARGETS = {1, 5, 27}
BUFF_EXTRAS = {
    "hot": ((408120,), (400735,), (401417,)),
    "proc": ((408514,), (401859, 401877), (412019, 412018)),
    "external": ((1022,), (6940,), (1044,), (10060,), (29166,), (6346,), (402004,)),
    "defensive": ((642,), (498,), (871,), (22812,), (5277,), (11958,), (22842,), (19263,), (425294,)),
    "raid": ((1243,), (21562,), (1459,), (23028,), (1126,), (21849,), (14752,), (27681,), (976,), (27683,),
        (19740,), (19742,), (20217,), (25782,), (25894,), (25898,), (467,), (6673,), (19506,)),
}
# DoTs no cast of the player announces (DoesItDie's procs and poisons): (cast, aura) pairs per rank, lowest
# first. The cast (or coating) picks the rank; the aura's one periodic damage effect gives its size. Flamestrike's
# burn is left out: on Forever it is an area trigger's direct hits, with no aura on the enemy.
PROC_SPELLS = {
    "deadlyPoison": {"class": "ROGUE", "stacks": 5,
        "ranks": ((2823, 2818), (2824, 2819), (11355, 11353), (11356, 11354), (25351, 25349))},
    "explosiveTrap": {"class": "HUNTER", "ranks": ((13813, 1334727), (14316, 1334724), (14317, 1334709))},
    "devouringPlague": {"class": "PRIEST",
        "ranks": ((2944, 2944), (19276, 19276), (19277, 19277), (19278, 19278), (19279, 19279), (19280, 19280))},
}
# Execute abilities by family root (Execute, Hammer of Wrath, Shadow Word: Death, Shadowburn, Ferocious Bite,
# Eviscerate); their ranks and helper damage spells come from the class-mask family.
EXECUTE_ROOTS = {"WARRIOR": 5308, "PALADIN": 24239, "PRIEST": 401955, "WARLOCK": 17877, "DRUID": 22568, "ROGUE": 2098}
# Heals over time one cast puts on one named member (BuffCatalog families): Renew, Rejuvenation, Regrowth, Riptide.
HOT_ROOTS = (139, 774, 8936, 408521)
TABLES = {
    "SpellEffect": {"ID", "SpellID", "DifficultyID", "Effect", "EffectAura", "EffectAuraPeriod", "EffectBasePointsF", "EffectTriggerSpell", "ImplicitTarget_0", "ImplicitTarget_1", "EffectPointsPerResource", "EffectBonusCoefficient", "BonusCoefficientFromAP", "EffectRealPointsPerLevel", "EffectMiscValue_0"},
    "SpellMisc": {"ID", "SpellID", "DifficultyID", "Attributes_0", "Attributes_1", "DurationIndex", "SchoolMask", "Speed", "LaunchDelay"},
    "SpellDuration": {"ID", "Duration", "MaxDuration", "DurationPerResource"},
    "SpellInterrupts": {"ID", "SpellID", "DifficultyID", "ChannelInterruptFlags_0", "ChannelInterruptFlags_1"},
    "SkillLineAbility": {"ID", "Spell", "ClassMask", "SupercedesSpell"},
    "SpellName": {"ID", "Name_lang"},
    "SpellClassOptions": {"ID", "SpellID", "SpellClassSet", "SpellClassMask_0", "SpellClassMask_1", "SpellClassMask_2", "SpellClassMask_3"},
    "SpellPower": {"ID", "SpellID", "PowerType", "ManaCost", "OptionalCost"},
    "SpellAuraVisibility": {"ID", "SpellID", "Type", "Flags"},
}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def canonical(value):
    return json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True) + "\n"


def library_dir(root=ROOT):
    override = os.environ.get("WUT_DIR")
    return Path(override).resolve() if override else root / ".wut"


def pinned_source(root=ROOT, library=None):
    pin_file = (library or library_dir(root)) / "clientdata/forever.json"
    if not pin_file.exists():
        raise ValueError(f"missing {pin_file}: run bash scripts/fetch-wut.sh")
    pin = json.loads(pin_file.read_text())
    commit, build = pin["wowUiSource"]["commit"], pin["build"]
    if not re.fullmatch(r"[0-9a-f]{40}", commit) or not re.fullmatch(r"1\.60\.\d+\.\d+", build):
        raise ValueError("missing exact Forever source pin in the library's clientdata/forever.json")
    interface = re.search(r"^## Interface: (\d+)$", (root / "UnitFrames/UnitFrames.toc").read_text(), re.M)
    major, minor, patch, _ = map(int, build.split("."))
    expected = major * 10000 + minor * 100 + patch
    if not interface or int(interface[1]) != expected or pin.get("interface") != expected:
        raise ValueError("TOC interface does not match the pinned Forever build")
    return {"uiCommit": commit, "build": build, "interface": expected}


def parse_table(name, raw):
    reader = csv.DictReader(io.StringIO(raw.decode("utf-8-sig")))
    missing = TABLES[name] - set(reader.fieldnames or [])
    if missing:
        raise ValueError(f"{name}: missing columns {sorted(missing)}")
    rows = list(reader)
    ids = [int(row["ID"]) for row in rows]
    if not rows or len(ids) != len(set(ids)):
        raise ValueError(f"{name}: empty table or duplicate IDs")
    return rows


def download(pin, source=None):
    if source is not None:
        version = (source / "version.txt").read_text().strip()
        commit = subprocess.check_output(["git", "-C", str(source), "rev-parse", "HEAD"], text=True).strip()
        if version != pin["build"] or commit != pin["uiCommit"]:
            raise ValueError("local Forever UI checkout does not match the library pin")
    tables, records, compressed = {}, {}, {}
    for name in TABLES:
        url = f"https://wago.tools/db2/{name}/csv?build={pin['build']}&locale=enUS"
        with tempfile.TemporaryDirectory() as directory:
            headers = Path(directory) / "headers"
            raw = subprocess.check_output(["curl", "--fail", "--silent", "--show-error", "--location", "--max-time", "90", "--dump-header", str(headers), url])
            validate_download(name, pin["build"], headers.read_text())
        rows = parse_table(name, raw)
        tables[name] = rows
        compressed[name] = gzip.compress(raw, mtime=0)
        records[name] = {"url": url, "filename": f"{name}.{pin['build']}.csv", "sha256": digest(raw), "rows": len(rows)}
        print(f"Fetched {name}: {len(rows)} records", file=sys.stderr)
    return tables, {**pin, "format": 1, "tables": records}, compressed


def validate_download(name, build, headers):
    responses = re.split(r"(?=HTTP/\S+ \d{3})", headers)
    final = responses[-1]
    expected = f"{name}.{build}.csv"
    filename = re.search(r"""^content-disposition:.*?\bfilename=["']?([^"';\s]+)""", final, re.I | re.M)
    if not filename or filename[1] != expected:
        raise ValueError(f"{name}: server did not confirm the requested build {build}")


def read_manifest(pin):
    manifest = json.loads((DATA / "manifest.json").read_text())
    if manifest.get("format") != 1 or any(manifest.get(key) != value for key, value in pin.items()):
        raise ValueError("spell snapshot does not match the pinned Forever source; run --update")
    if set(manifest["tables"]) != set(TABLES):
        raise ValueError("spell snapshot table set changed; run --update")
    for name in TABLES:
        record = manifest["tables"][name]
        expected_url = f"https://wago.tools/db2/{name}/csv?build={pin['build']}&locale=enUS"
        if record["url"] != expected_url:
            raise ValueError(f"{name}: source URL does not match the pinned build")
        if record.get("filename") != f"{name}.{pin['build']}.csv":
            raise ValueError(f"{name}: download build provenance is missing")
        if not re.fullmatch(r"[0-9a-f]{64}", record["sha256"]) or record["rows"] <= 0:
            raise ValueError(f"{name}: invalid checksum or row count")
    return manifest


def read_snapshot(pin):
    manifest = read_manifest(pin)
    tables = {}
    for name in TABLES:
        record = manifest["tables"][name]
        raw = gzip.decompress((CACHE / pin["build"] / f"{name}.csv.gz").read_bytes())
        if digest(raw) != record["sha256"]:
            raise ValueError(f"{name}: checksum mismatch")
        tables[name] = parse_table(name, raw)
        if len(tables[name]) != record["rows"]:
            raise ValueError(f"{name}: row count mismatch")
    return tables, manifest


def write_cache(pin, compressed):
    directory = CACHE / pin["build"]
    directory.mkdir(parents=True, exist_ok=True)
    for name, content in compressed.items():
        (directory / f"{name}.csv.gz").write_bytes(content)


def fixture_data(tables, pin):
    spells = {589, 2944, 14914, 15407, 755, 10, 172, 6222, 980, 1014, 1082, 2098, 1079, 1943, 1978, 139,
        774, 1058, 25299, 417057, 417068, 27813, 425268, 17, 10901, 8936, 436937, 408120, 408124, 408521,
        408514, 974, 401859, 401877, 543, 7812, 10060, 14752, 2120, 5308, 20647, 20662, 22568, 1328618, 401955, 1309636}
    spells |= {spell_id for proc in PROC_SPELLS.values() for rank in proc["ranks"] for spell_id in rank}
    selected = {}
    for name, rows in tables.items():
        if name == "SpellDuration":
            continue
        key = "Spell" if name == "SkillLineAbility" else "ID" if name == "SpellName" else "SpellID"
        selected[name] = sorted([{field: row[field] for field in TABLES[name]} for row in rows if int(row[key]) in spells], key=lambda row: int(row["ID"]))
    durations = {int(row["DurationIndex"]) for row in selected["SpellMisc"]}
    selected["SpellDuration"] = sorted([{field: row[field] for field in TABLES["SpellDuration"]} for row in tables["SpellDuration"] if int(row["ID"]) in durations], key=lambda row: int(row["ID"]))
    return {**pin, "tables": selected}


def default_rows(rows, key):
    result = {}
    for row in rows:
        if int(row.get("DifficultyID", 0)) != 0:
            continue
        value = int(row[key])
        if value in result:
            raise ValueError(f"duplicate default record for {key}={value}")
        result[value] = row
    return result


def validate_evidence(tables):
    effects = defaultdict(list)
    for row in tables["SpellEffect"]:
        if int(row["DifficultyID"]) == 0:
            effects[int(row["SpellID"])].append(row)
    for spell_id, aura, period in ((589, 3, 3000), (2944, 53, 3000), (14914, 3, 2000)):
        matches = [row for row in effects[spell_id] if int(row["EffectAura"]) == aura]
        if len(matches) != 1 or any(int(matches[0][field]) != expected for field, expected in
                (("Effect", 6), ("EffectAuraPeriod", period), ("ImplicitTarget_0", 6), ("ImplicitTarget_1", 0))):
            raise ValueError(f"Forever periodic-effect evidence changed for spell {spell_id}; review classification rules")
    misc = default_rows(tables["SpellMisc"], "SpellID")
    interrupts = default_rows(tables["SpellInterrupts"], "SpellID")
    for spell_id in (15407, 755, 10):
        if not int(misc[spell_id]["Attributes_1"]) & 0x44 or not any(int(interrupts[spell_id][key]) for key in
                ("ChannelInterruptFlags_0", "ChannelInterruptFlags_1")):
            raise ValueError(f"Forever channel evidence changed for spell {spell_id}; review classification rules")


def compile_catalog(tables, pin):
    misc = default_rows(tables["SpellMisc"], "SpellID")
    durations = default_rows(tables["SpellDuration"], "ID")
    interrupts = default_rows(tables["SpellInterrupts"], "SpellID")
    names = {int(row["ID"]): row["Name_lang"] for row in tables["SpellName"]}
    classes = default_rows(tables["SpellClassOptions"], "SpellID")
    abilities = defaultdict(list)
    for row in tables["SkillLineAbility"]:
        abilities[int(row["Spell"])].append(row)
    effects = defaultdict(list)
    for row in tables["SpellEffect"]:
        if int(row["DifficultyID"]) == 0:
            effects[int(row["SpellID"])].append(row)
    included, excluded, builders = [], [], {}
    for spell_id, rows in sorted(effects.items()):
        awarded = sum(float(row["EffectBasePointsF"]) for row in rows if int(row["Effect"]) == 30 and int(row["EffectMiscValue_0"]) == 4)
        if awarded > 0 and spell_id in abilities:
            builders[spell_id] = awarded
        periodic = [row for row in rows if int(row["EffectAura"]) in (3, 53, 89, 23, 227)]
        if not periodic:
            continue
        info = misc.get(spell_id)
        channel = interrupts.get(spell_id, {})
        duration = durations.get(int(info["DurationIndex"]), {}) if info else {}
        record = {"id": spell_id, "name": names.get(spell_id, ""), "effects": [int(row["ID"]) for row in sorted(periodic, key=lambda row: int(row["ID"]))]}
        reason = None
        channelled = bool(info) and (int(info["Attributes_1"]) & 0x44 != 0 or any(int(channel.get(key, 0)) for key in ("ChannelInterruptFlags_0", "ChannelInterruptFlags_1")))
        if not info:
            reason = "missing-spell-metadata"
        elif int(info["Attributes_0"]) & 0x40:
            reason = "passive"
        elif spell_id not in abilities:
            reason = "not-a-skill-line-ability"
        elif len(periodic) != 1:
            reason = "multiple-periodic-effects"
        elif int(periodic[0]["EffectAura"]) not in (3, 53):
            reason = "triggered-or-percent-periodic-effect"
        elif int(periodic[0]["Effect"]) != 6 or int(periodic[0]["ImplicitTarget_0"]) != 6 or int(periodic[0]["ImplicitTarget_1"]) != 0:
            reason = "not-a-direct-enemy-debuff"
        elif int(duration.get("Duration", 0)) <= 0 or int(periodic[0]["EffectAuraPeriod"]) <= 0:
            reason = "missing-finite-duration-or-period"
        if reason and channelled:
            reason = "channel-" + reason
        if reason:
            excluded.append({**record, "reason": reason})
            continue
        effect = periodic[0]
        direct = sum(float(row["EffectBasePointsF"]) for row in rows if int(row["Effect"]) == 2 and int(row["ImplicitTarget_0"]) == 6)
        class_mask = 0
        for ability in abilities[spell_id]:
            class_mask |= int(ability["ClassMask"])
        included.append({**record, "school": int(info["SchoolMask"]), "classMask": class_mask,
            "durationMs": int(duration["Duration"]), "maxDurationMs": int(duration["MaxDuration"]),
            "durationPerResourceMs": int(duration["DurationPerResource"]),
            "periodMs": int(effect["EffectAuraPeriod"]), "aura": int(effect["EffectAura"]),
            "basePoints": float(effect["EffectBasePointsF"]),
            "pointsPerResource": float(effect["EffectPointsPerResource"]),
            "spellPowerCoefficient": float(effect["EffectBonusCoefficient"]),
            "attackPowerCoefficient": float(effect["BonusCoefficientFromAP"]),
            "pointsPerLevel": float(effect["EffectRealPointsPerLevel"]),
            "directPoints": direct,
            "projectile": float(info["Speed"]) > 0 or float(info["LaunchDelay"]) > 0,
            "channel": channelled,
            "supercedes": sorted({int(row["SupercedesSpell"]) for row in abilities[spell_id]} - {0})})
    if not included:
        raise ValueError("no supported DoTs found")
    families = defaultdict(list)
    for spell in included:
        row = classes.get(spell["id"], {})
        masks = tuple(int(row.get(f"SpellClassMask_{index}", 0)) for index in range(4))
        key = (int(row.get("SpellClassSet", 0)), *masks, spell["school"], spell["aura"]) if any(masks) else (spell["id"],)
        families[key].append(spell)
    for family in families.values():
        family_id = min(spell["id"] for spell in family)
        for spell in family:
            spell["family"] = family_id
    finishers = sorted({int(row["SpellID"]) for row in tables["SpellPower"]
        if int(row["PowerType"]) == 4 and int(row["ManaCost"]) > 0 and int(row["SpellID"]) in abilities})
    return {**pin, "included": included, "excluded": excluded, "builders": builders, "finishers": finishers,
        "procs": compile_procs(tables)}


def compile_procs(tables, procs=PROC_SPELLS):
    misc = default_rows(tables["SpellMisc"], "SpellID")
    durations = default_rows(tables["SpellDuration"], "ID")
    effects = defaultdict(list)
    for row in tables["SpellEffect"]:
        if int(row["DifficultyID"]) == 0:
            effects[int(row["SpellID"])].append(row)
    result = {}
    for key, proc in procs.items():
        ranks, schools = [], set()
        for cast, aura in proc["ranks"]:
            periodic = [row for row in effects[aura] if int(row["EffectAura"]) in (3, 53)]
            info = misc.get(aura)
            duration = int(durations.get(int(info["DurationIndex"]), {}).get("Duration", 0)) if info else 0
            if len(periodic) != 1 or int(periodic[0]["EffectAuraPeriod"]) <= 0 or duration <= 0:
                raise ValueError(f"proc {key}: aura {aura} has no single periodic damage effect with a finite duration")
            ticks = round(duration / int(periodic[0]["EffectAuraPeriod"]))
            ranks.append({"cast": cast, "aura": aura, "damage": float(periodic[0]["EffectBasePointsF"]) * ticks})
            schools.add(int(info["SchoolMask"]))
        if len(schools) != 1:
            raise ValueError(f"proc {key}: ranks disagree on the school")
        result[key] = {"class": proc["class"], "school": schools.pop(), "stacks": proc.get("stacks", 1), "ranks": ranks}
    return result


def compile_buffs(tables, pin, extras=BUFF_EXTRAS):
    misc = default_rows(tables["SpellMisc"], "SpellID")
    names = {int(row["ID"]): row["Name_lang"] for row in tables["SpellName"]}
    classes = default_rows(tables["SpellClassOptions"], "SpellID")
    abilities = defaultdict(list)
    for row in tables["SkillLineAbility"]:
        abilities[int(row["Spell"])].append(row)
    effects = defaultdict(list)
    for row in tables["SpellEffect"]:
        if int(row["DifficultyID"]) == 0:
            effects[int(row["SpellID"])].append(row)
    groups, keys, kinds = defaultdict(list), {}, {}
    for spell_id, rows in sorted(effects.items()):
        info = misc.get(spell_id)
        if not info or int(info["Attributes_0"]) & 0x40:
            continue
        auras = [row for row in sorted(rows, key=lambda row: int(row["ID"])) if int(row["Effect"]) == 6]
        healing = [row for row in auras if int(row["EffectAura"]) in BUFF_AURAS and int(row["ImplicitTarget_0"]) not in SELF_TARGETS]
        primary = healing or auras
        aura = int(primary[0]["EffectAura"]) if primary else 0
        row = classes.get(spell_id, {})
        masks = tuple(int(row.get(f"SpellClassMask_{index}", 0)) for index in range(4))
        key = (int(row.get("SpellClassSet", 0)), *masks, int(info["SchoolMask"]), aura) if any(masks) else (spell_id,)
        keys[spell_id] = key
        groups[key].append(spell_id)
        if healing and spell_id in abilities:
            kinds[key] = BUFF_AURAS[aura]

    def owner(members):
        mask = 0
        for spell_id in members:
            for ability in abilities[spell_id]:
                mask |= int(ability["ClassMask"])
        found = {token for bit, token in CLASS_MASKS.items() if mask & bit}
        if not found:
            found = {CLASS_SETS[int(classes[spell_id]["SpellClassSet"])] for spell_id in members
                if spell_id in classes and int(classes[spell_id]["SpellClassSet"]) in CLASS_SETS}
        return found.pop() if len(found) == 1 else None

    chosen = {(key,): kind for key, kind in kinds.items() if owner(groups[key])}
    for kind, entries in extras.items():
        for roots in entries:
            missing = [root for root in roots if root not in keys]
            if missing:
                raise ValueError(f"curated buff roots {missing} are missing from the client data; review BUFF_EXTRAS")
            family = tuple(dict.fromkeys(keys[root] for root in roots))
            for key in family:
                for existing in [existing for existing in chosen if key in existing]:
                    del chosen[existing]
            chosen[family] = kind
    families, by_id = {}, {}
    for family, kind in chosen.items():
        members = sorted({spell_id for key in family for spell_id in groups[key]})
        skill = [spell_id for spell_id in members if spell_id in abilities]
        root = min(skill or members)
        cls = owner(members)
        if not cls:
            raise ValueError(f"buff family {root} has no single owning class; review BUFF_EXTRAS")
        families[root] = {"name": names.get(root, ""), "class": cls, "kind": kind, "ids": members}
        for spell_id in members:
            if spell_id in by_id:
                raise ValueError(f"spell {spell_id} belongs to buff families {by_id[spell_id]} and {root}")
            by_id[spell_id] = root
    flagged = {int(row["SpellID"]) for row in tables["SpellAuraVisibility"] if int(row["Type"]) == 0}
    return {**pin, "families": dict(sorted(families.items())), "raidInCombat": sorted(flagged & set(by_id))}


def compile_hots(tables, buffs, roots=HOT_ROOTS):
    misc = default_rows(tables["SpellMisc"], "SpellID")
    durations = default_rows(tables["SpellDuration"], "ID")
    effects = defaultdict(list)
    for row in tables["SpellEffect"]:
        if int(row["DifficultyID"]) == 0 and int(row["Effect"]) == 6 and int(row["EffectAura"]) == 8:
            effects[int(row["SpellID"])].append(row)
    result = {}
    for root in roots:
        family = buffs["families"].get(root)
        if not family or family["kind"] != "hot":
            raise ValueError(f"heal over time {root} is not a buff family; review HOT_ROOTS")
        for spell_id in family["ids"]:
            duration = int(durations.get(int(misc[spell_id]["DurationIndex"]), {}).get("Duration", 0))
            periodic = effects[spell_id]
            if len(periodic) != 1 or int(periodic[0]["EffectAuraPeriod"]) <= 0 or duration <= 0:
                raise ValueError(f"heal over time {spell_id} has no single periodic heal with a finite duration")
            result[spell_id] = {"family": root, "durationMs": duration, "periodMs": int(periodic[0]["EffectAuraPeriod"]),
                "basePoints": float(periodic[0]["EffectBasePointsF"]),
                "healingPowerCoefficient": float(periodic[0]["EffectBonusCoefficient"])}
    return dict(sorted(result.items()))


def compile_executes(tables, roots=EXECUTE_ROOTS):
    misc = default_rows(tables["SpellMisc"], "SpellID")
    classes = default_rows(tables["SpellClassOptions"], "SpellID")
    abilities = {int(row["Spell"]) for row in tables["SkillLineAbility"]}

    def family(spell_id):
        row = classes.get(spell_id, {})
        masks = tuple(int(row.get(f"SpellClassMask_{index}", 0)) for index in range(4))
        if not any(masks):
            return (spell_id,)
        return (int(row["SpellClassSet"]), *masks, int(misc[spell_id]["SchoolMask"]))

    families = defaultdict(list)
    for spell_id in sorted(abilities & set(misc)):
        families[family(spell_id)].append(spell_id)
    executes = {}
    for cls, root in sorted(roots.items()):
        if root not in abilities or root not in misc:
            raise ValueError(f"execute root {root} is missing from the client data; review EXECUTE_ROOTS")
        if CLASS_SETS.get(int(classes.get(root, {}).get("SpellClassSet", 0))) != cls:
            raise ValueError(f"execute root {root} does not belong to {cls}; review EXECUTE_ROOTS")
        members = families[family(root)]
        for spell_id in members:
            executes[spell_id] = {"class": cls, "family": min(members), "school": int(misc[spell_id]["SchoolMask"])}
    return dict(sorted(executes.items()))


def compile_aura_names(tables):
    """Every spell that applies an aura, grouped by spell name: the ranks and variants a player sees as one spell."""
    names = {int(row["ID"]): row["Name_lang"] for row in tables["SpellName"]}
    groups = defaultdict(set)
    for row in tables["SpellEffect"]:
        spell_id = int(row["SpellID"])
        if int(row["EffectAura"]) and names.get(spell_id):
            groups[names[spell_id]].add(spell_id)
    return sorted(sorted(ids) for ids in groups.values())


def lua_aura_names(groups, pin):
    # One string: Lua reads a line of it only when a spell list has entries.
    lines = ["local _, ns = ...", "", "-- One line of spell IDs per spell name, lowest ID first.", "ns.AuraCatalog = {",
        f'\tbuild = "{pin["build"]}",', f'\tinterface = {pin["interface"]},', f'\tuiCommit = "{pin["uiCommit"]}",', "\tnames = [["]
    lines.extend(" ".join(map(str, ids)) for ids in groups)
    return "\n".join(lines + ["]],", "}", ""])


def lua_buffs(report):
    lines = ["local _, ns = ...", "", "ns.BuffCatalog = {", f'\tbuild = "{report["build"]}",',
        f'\tinterface = {report["interface"]},', f'\tuiCommit = "{report["uiCommit"]}",', "\tfamilies = {"]
    for root, family in report["families"].items():
        lines.append(f'\t\t[{root}] = {{ name = {json.dumps(family["name"], ensure_ascii=False)}, class = "{family["class"]}", '
            f'kind = "{family["kind"]}", ids = {{ ' + ", ".join(map(str, family["ids"])) + " } },")
    lines.extend(["\t},", "\tbyId = {"])
    for root, family in report["families"].items():
        lines.extend(f"\t\t[{spell_id}] = {root}," for spell_id in family["ids"])
    lines.extend(["\t},", "\traidInCombat = {"])
    lines.extend(f"\t\t[{spell_id}] = true," for spell_id in report["raidInCombat"])
    return "\n".join(lines + ["\t},", "}", ""])


def lua_hots(pin, hots):
    lines = ["local _, ns = ...", "", "ns.HotCatalog = {", f'\tbuild = "{pin["build"]}",',
        f'\tinterface = {pin["interface"]},', f'\tuiCommit = "{pin["uiCommit"]}",', "\tspells = {"]
    for spell_id, spell in hots.items():
        fields = ", ".join(f"{key} = {value:.12g}" for key, value in spell.items())
        lines.append(f"\t\t[{spell_id}] = {{ {fields} }},")
    return "\n".join(lines + ["\t},", "}", ""])


def lua_catalog(report, executes=None):
    lines = ["local _, ns = ...", "", "ns.DotCatalog = {", f'\tbuild = "{report["build"]}",',
        f'\tinterface = {report["interface"]},', f'\tuiCommit = "{report["uiCommit"]}",', "\tspells = {"]
    for spell in report["included"]:
        fields = []
        for key in ("family", "school", "classMask", "durationMs", "maxDurationMs", "durationPerResourceMs", "periodMs", "aura", "basePoints", "pointsPerResource", "spellPowerCoefficient", "attackPowerCoefficient", "pointsPerLevel", "directPoints"):
            fields.append(f"{key} = {spell[key]:.12g}")
        fields.append("projectile = " + ("true" if spell["projectile"] else "false"))
        if spell["channel"]:
            fields.append("channel = true")
        fields.append("supercedes = { " + ", ".join(map(str, spell["supercedes"])) + " }")
        lines.append(f'\t\t[{spell["id"]}] = {{ ' + ", ".join(fields) + " },")
    lines.extend(["\t},", "\tbuilders = {"])
    for spell_id, points in sorted(report["builders"].items()):
        lines.append(f"\t\t[{spell_id}] = {points:.12g},")
    lines.extend(["\t},", "\tfinishers = {"])
    for spell_id in report["finishers"]:
        lines.append(f"\t\t[{spell_id}] = true,")
    lines.extend(["\t},", "\tprocs = {"])
    for key, proc in report["procs"].items():
        lines.append(f'\t\t{key} = {{ class = "{proc["class"]}", school = {proc["school"]}, stacks = {proc["stacks"]}, ranks = {{')
        lines.extend(f'\t\t\t{{ cast = {rank["cast"]}, aura = {rank["aura"]}, damage = {rank["damage"]:.12g} }},' for rank in proc["ranks"])
        lines.append("\t\t} },")
    lines.extend(["\t},", "\texecutes = {"])
    for spell_id, spell in (executes or {}).items():
        lines.append(f'\t\t[{spell_id}] = {{ class = "{spell["class"]}", family = {spell["family"]}, school = {spell["school"]} }},')
    return "\n".join(lines + ["\t},", "}", ""])


def main():
    global CACHE
    parser = argparse.ArgumentParser()
    parser.add_argument("--update", action="store_true")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--fetch", action="store_true")
    parser.add_argument("--check-pin", action="store_true")
    parser.add_argument("--source", type=Path, default=library_dir() / ".client-source/forever")
    parser.add_argument("--cache", type=Path, default=CACHE)
    args = parser.parse_args()
    CACHE = args.cache.resolve()
    if args.update and (args.check or args.fetch or args.check_pin):
        parser.error("--update cannot be combined with validation or --fetch")
    if args.check_pin and (args.check or args.fetch):
        parser.error("--check-pin cannot be combined with --check or --fetch")
    pin = pinned_source()
    if args.source.exists():
        version = (args.source / "version.txt").read_text().strip()
        commit = subprocess.check_output(["git", "-C", str(args.source), "rev-parse", "HEAD"], text=True).strip()
        if version != pin["build"] or commit != pin["uiCommit"]:
            raise ValueError("local Forever UI checkout does not match the library pin")
    if args.update:
        tables, manifest, compressed = download(pin, args.source)
    else:
        manifest = read_manifest(pin)
        if args.check_pin:
            for path in (OUTPUT, BUFF_OUTPUT, HOT_OUTPUT, AURA_OUTPUT):
                output = path.read_text()
                for key, value in pin.items():
                    expected = f'{key} = "{value}"' if isinstance(value, str) else f"{key} = {value}"
                    if expected not in output:
                        raise ValueError(f"generated {path.name} {key} does not match the source pin")
            fixture = json.loads(FIXTURE.read_text())
            if any(fixture[key] != value for key, value in pin.items()):
                raise ValueError("spell fixtures do not match the source pin")
            print(f'Forever {pin["build"]}: catalogue and fixture pins verified')
            return
        if args.fetch:
            tables, fetched, compressed = download(pin)
            if fetched != manifest:
                raise ValueError("downloaded tables do not match the committed checksums; review with --update")
            write_cache(pin, compressed)
        else:
            tables, manifest = read_snapshot(pin)
    validate_evidence(tables)
    report = compile_catalog(tables, pin)
    buffs = compile_buffs(tables, pin)
    aura_names = compile_aura_names(tables)
    audit = CACHE / pin["build"] / "catalog.json"
    executes = compile_executes(tables)
    hots = compile_hots(tables, buffs)
    artifacts = {OUTPUT: lua_catalog(report, executes), BUFF_OUTPUT: lua_buffs(buffs), HOT_OUTPUT: lua_hots(pin, hots),
        AURA_OUTPUT: lua_aura_names(aura_names, pin), FIXTURE: canonical(fixture_data(tables, pin))}
    if args.check:
        for path, expected in artifacts.items():
            if not path.exists() or path.read_text() != expected:
                raise ValueError(f"stale generated artifact: {path.relative_to(ROOT)}")
    else:
        if args.update:
            DATA.mkdir(parents=True, exist_ok=True)
            write_cache(pin, compressed)
            (DATA / "manifest.json").write_text(canonical(manifest))
        for path, content in artifacts.items():
            path.write_text(content)
    audit.write_text(canonical({**report, "buffs": buffs["families"]}))
    print(f'Forever {pin["build"]}: {len(report["included"])} DoT ranks, {len(report["excluded"])} exclusions, {len(buffs["families"])} buff families, {len(executes)} execute ranks, {len(hots)} heal over time ranks, {len(aura_names)} aura names')


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
