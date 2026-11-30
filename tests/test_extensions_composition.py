"""Tests for the canonical extension composition policy and validator."""
from __future__ import annotations

import copy
import importlib.util
import json
import subprocess
import sys
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent


def _load_checker():
    spec = importlib.util.spec_from_file_location(
        "check_extensions_composition", ROOT / "scripts" / "check-extensions-composition.py"
    )
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


checker = _load_checker()


def _load_doc_and_schema():
    doc = yaml.safe_load(
        (ROOT / "editions" / "extensions-composition.yaml").read_text(encoding="utf-8")
    )
    schema = json.loads(
        (ROOT / "editions" / "extensions-composition.schema.json").read_text(encoding="utf-8")
    )
    return doc, schema


def test_extensions_composition_passes_repo_tree():
    assert checker.check_tree(ROOT) == []


def test_extensions_composition_cli_script_exits_zero():
    proc = subprocess.run(
        [sys.executable, "scripts/check-extensions-composition.py"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    assert proc.returncode == 0, proc.stdout + proc.stderr
    assert "CHECK-PASS" in proc.stdout


def test_all_37_official_plugins_accounted_for_without_duplicates():
    doc, _ = _load_doc_and_schema()
    profiles = doc["profiles"]
    counts = {name: len(p["entries"]) for name, p in profiles.items()}
    assert counts == {
        "base-graphical": 25,
        "developer": 5,
        "studio": 3,
        "gaming": 2,
        "optional": 2,
        "headless": 0,
    }
    assert sum(counts.values()) == 37
    all_ids = [e["id"] for p in profiles.values() for e in p["entries"]]
    assert len(all_ids) == len(set(all_ids)) == 37
    assert {"hornero-game-library", "hornero-gaming-hud"} <= {
        e["id"] for e in profiles["gaming"]["entries"]
    }
    assert {"hornero-moon-phase", "hornero-tailscale"} == {
        e["id"] for e in profiles["optional"]["entries"]
    }
    assert profiles["optional"]["preinstalledByDefault"] is False


def test_no_silent_pre_enablement_allowed_in_policies():
    doc, schema = _load_doc_and_schema()
    for name, policy in doc["activationPolicies"].items():
        assert policy["defaultEnabled"] is False, name
        assert policy["requiresExplicitConsent"] is True, name

    bad = copy.deepcopy(doc)
    bad["activationPolicies"]["recommended-first-flight"]["defaultEnabled"] = True
    assert checker.check_composition_doc(bad, schema=schema) != []

    bad_consent = copy.deepcopy(doc)
    bad_consent["activationPolicies"]["opt-in"]["requiresExplicitConsent"] = False
    assert checker.check_composition_doc(bad_consent, schema=schema) != []


def test_duplicate_or_orphan_or_headless_gui_rejected():
    doc, schema = _load_doc_and_schema()

    dup = copy.deepcopy(doc)
    dup["profiles"]["developer"]["entries"].append(
        {"id": "hornero-clipboard", "activationPolicy": "opt-in"}
    )
    assert any("duplicate plugin id" in e for e in checker.check_composition_doc(dup, schema=schema))

    headless_gui = copy.deepcopy(doc)
    headless_gui["editions"]["server"]["baseProfile"] = "base-graphical"
    assert checker.check_composition_doc(headless_gui, schema=schema) != []

    bad_highlight = copy.deepcopy(doc)
    bad_highlight["profiles"]["gaming"]["highlights"].append("hornero-nonexistent")
    assert any("highlight" in e for e in checker.check_composition_doc(bad_highlight, schema=schema))


def test_catalog_cross_check_detects_unknown_and_orphan_ids(tmp_path):
    doc, schema = _load_doc_and_schema()
    all_ids = [e["id"] for p in doc["profiles"].values() for e in p["entries"]]

    matching_catalog = {"plugins": [{"id": pid} for pid in all_ids]}
    assert checker.check_composition_doc(doc, schema=schema, catalog_doc=matching_catalog) == []

    orphan_catalog = {"plugins": [{"id": pid} for pid in all_ids] + [{"id": "hornero-orphan"}]}
    errors = checker.check_composition_doc(doc, schema=schema, catalog_doc=orphan_catalog)
    assert any("unassigned plugin IDs" in e and "hornero-orphan" in e for e in errors)

    missing_catalog = {"plugins": [{"id": pid} for pid in all_ids if pid != "hornero-gaming-hud"]}
    errors = checker.check_composition_doc(doc, schema=schema, catalog_doc=missing_catalog)
    assert any("absent from catalog.json" in e and "hornero-gaming-hud" in e for e in errors)

    cat_path = tmp_path / "catalog.json"
    cat_path.write_text(json.dumps(matching_catalog), encoding="utf-8")
    proc = subprocess.run(
        [sys.executable, "scripts/check-extensions-composition.py", "--catalog", str(cat_path)],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    assert proc.returncode == 0, proc.stdout + proc.stderr


def test_manifests_schema_accepts_optional_plugins_pin():
    import jsonschema

    schema = json.loads((ROOT / "manifests" / "schema.json").read_text(encoding="utf-8"))
    manifest = yaml.safe_load((ROOT / "manifests" / "v0.2.0.yaml").read_text(encoding="utf-8"))
    jsonschema.validate(manifest, schema)

    with_plugins = copy.deepcopy(manifest)
    with_plugins["components"]["plugins"] = {
        "repo": "https://github.com/HorneroOS/plugins",
        "ref": "main",
        "sha": "a" * 40,
        "status": "pinned",
    }
    jsonschema.validate(with_plugins, schema)
