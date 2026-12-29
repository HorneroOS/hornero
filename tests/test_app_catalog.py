"""Tests for the Canonical Verified Application Catalog and validator."""
from __future__ import annotations

import copy
import importlib.util
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location(
    "validate_app_catalog", ROOT / "scripts" / "validate-app-catalog.py"
)
assert SPEC and SPEC.loader
validator = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(validator)


def test_canonical_catalog_passes_validation():
    errors = validator.validate_catalog()
    assert errors == [], errors


def test_canonical_catalog_invariants():
    doc = json.loads((ROOT / "catalog" / "apps.v1.json").read_text(encoding="utf-8"))
    assert doc["apiVersion"] == "hornero.os/v1"
    assert doc["kind"] == "ApplicationCatalog"
    assert doc["schemaVersion"] == 1
    assert len(doc["apps"]) >= 200
    assert len(doc["categories"]) == 12
    assert len(doc["collections"]) == 10
    assert len(doc["profiles"]) == 9

    apps = {a["id"]: a for a in doc["apps"]}
    claude = apps["claude-desktop"]
    assert claude["recommended_source"] == "webapp"
    aur_sources = [s for s in claude["sources"] if s["backend"] == "aur"]
    assert aur_sources and aur_sources[0]["provenance"] == "community_package"

    chatgpt = apps["chatgpt-desktop"]
    assert chatgpt["recommended_source"] == "vendor_repo"
    assert chatgpt["sources"][0]["provenance"] == "vendor_official"

    witty = apps["witty"]
    assert witty["status"] == "installable_with_limitations"
    assert witty["featured"] is True
    assert witty.get("featured_badge")
    assert witty["priority"] == 95
    assert witty["recommended_source"] == "aur"
    assert witty["homepage"] == "https://witty-terminal.github.io/"
    assert witty["repository"].startswith("https://")
    assert witty["last_verified"] == "2026-12-29"
    assert "pending" not in witty["known_limitations"].lower()
    witty_aur = [s for s in witty["sources"] if s["backend"] == "aur"]
    assert witty_aur and witty_aur[0]["provenance"] == "community_package"
    assert witty_aur[0]["package_id"] == "witty-bin"
    assert witty_aur[0]["verified"] is True
    assert "witty-terminal/aur-package" in witty_aur[0]["recommended_reason"]
    assert "witty-terminal/aur-package" in witty_aur[0]["recommended_reason_es"]
    assert "pending" not in witty_aur[0]["recommended_reason"].lower()

    epic = apps["epic-games-launcher"]
    assert epic["is_open_source"] is False
    assert epic["requires_account"] is True
    assert epic["proprietary_consent"]["required"] is True
    assert epic["recommended_source"] == "guided"
    assert epic["featured"] is False

    fortnite = apps["fortnite"]
    assert fortnite["is_open_source"] is False
    assert fortnite["requires_account"] is True
    assert fortnite["launcher_managed"] is True
    assert fortnite["requires_launcher"] == "epic-games-launcher"
    assert fortnite["anti_cheat"]["provider"] == "Easy Anti-Cheat"
    assert fortnite["anti_cheat"]["linux_support"] == "proton-eac-v2"
    assert fortnite["anti_cheat"]["requires_secure_boot"] is True
    assert fortnite["anti_cheat"]["requires_signed_kernel"] is True
    assert fortnite["proprietary_consent"]["required"] is True

    profiles = {p["id"]: p for p in doc["profiles"]}
    assert "epic-games-launcher" in profiles["gaming"]["proprietaryOptIn"]
    assert "fortnite" in profiles["gaming"]["proprietaryOptIn"]
    assert "epic-games-launcher" not in profiles["gaming"]["apps"]
    assert "fortnite" not in profiles["gaming"]["apps"]

    collections = {c["id"]: c for c in doc["collections"]}
    for aid, pkg in (("veasel-code", "veasel-code-bin"), ("veasel-desktop", "veasel-desktop-bin")):
        veasel = apps[aid]
        assert veasel["featured"] is True
        assert veasel.get("featured_badge")
        assert aid in collections["start-coding"]["apps"]
        assert aid in collections["ai-workstation"]["apps"]
        assert aid in profiles["software-development"]["apps"]
        assert aid in profiles["ai-native-workstation"]["apps"]
        veasel_aur = [s for s in veasel["sources"] if s["backend"] == "aur"]
        assert veasel_aur and veasel_aur[0]["package_id"] == pkg
        assert "veasel-labs/aur-package" in veasel_aur[0]["recommended_reason"]
        assert "veasel-labs/aur-package" in veasel_aur[0]["recommended_reason_es"]
        assert "Community-maintained" not in veasel_aur[0]["recommended_reason"]

    for cid in ("everyday-essentials", "start-coding", "editors-picks"):
        assert "witty" in collections[cid]["apps"]
        assert cid in witty["collections"]
    for pid in ("everyday-desktop", "software-development"):
        assert "witty" in profiles[pid]["apps"]
        assert pid in witty["profiles"]


def test_validator_rejects_broken_launcher_managed_and_consent(tmp_path):
    doc = json.loads((ROOT / "catalog" / "apps.v1.json").read_text(encoding="utf-8"))
    bad = copy.deepcopy(doc)
    for a in bad["apps"]:
        if a["id"] == "fortnite":
            a["requires_launcher"] = "nonexistent-launcher"
            a["proprietary_consent"]["terms_url"] = "https://example.com"
        if a["id"] == "firefox":
            a["launcher_managed"] = True
    p = tmp_path / "bad-launcher.json"
    p.write_text(json.dumps(bad), encoding="utf-8")
    errors = validator.validate_catalog(catalog_path=p)
    assert any("requires_launcher references unknown app id" in e for e in errors)
    assert any("firefox: launcher_managed=true requires requires_launcher" in e for e in errors)


def test_validator_rejects_bad_claude_or_http_or_shell_meta(tmp_path):
    doc = json.loads((ROOT / "catalog" / "apps.v1.json").read_text(encoding="utf-8"))
    bad = copy.deepcopy(doc)
    for a in bad["apps"]:
        if a["id"] == "claude-desktop":
            a["recommended_source"] = "aur"
        if a["id"] == "firefox":
            a["homepage"] = "http://firefox.com"
            a["sources"][0]["package_id"] = "firefox;rm -rf /"
    p = tmp_path / "bad.json"
    p.write_text(json.dumps(bad), encoding="utf-8")
    errors = validator.validate_catalog(catalog_path=p)
    assert any("claude-desktop" in e for e in errors)
    assert any("http://" in e for e in errors)
    assert any("shell metacharacter" in e for e in errors)


def test_validator_rejects_contradictory_deprecated_and_empty_icon(tmp_path):
    doc = json.loads((ROOT / "catalog" / "apps.v1.json").read_text(encoding="utf-8"))
    bad = copy.deepcopy(doc)
    for a in bad["apps"]:
        if a["id"] == "thunderbird":
            a["deprecated"] = True
        if a["id"] == "firefox":
            a["icon"] = ""
    p = tmp_path / "bad-flags.json"
    p.write_text(json.dumps(bad), encoding="utf-8")
    errors = validator.validate_catalog(catalog_path=p)
    assert any("thunderbird: deprecated=true" in e for e in errors)
    assert any("firefox: icon must not be empty" in e for e in errors)
