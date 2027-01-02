"""Tests for the Hornero OS composition (manifests, profiles, releases)."""
from __future__ import annotations

import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent


def _load_module(name, script):
    import importlib.util

    spec = importlib.util.spec_from_file_location(name, ROOT / "scripts" / script)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


_checker = _load_module("check_manifests", "check-manifests.py")
check_manifest_doc = _checker.check_manifest_doc
check_profile_doc = _checker.check_profile_doc
check_release_doc = _checker.check_release_doc
check_tree = _checker.check_tree
candidate_manifest_name = _checker.candidate_manifest_name

_pins = _load_module("check_pins", "check-pins.py")
read_candidate_name = _pins.read_candidate_name
manifest_pin_entries = _pins.manifest_pin_entries
validate_historical_manifests = _pins.validate_historical_manifests
candidate_is_published = _pins.candidate_is_published
compare_pins = _pins.compare_pins

# Preview 0 composition, frozen at tag v0.1.0-draft. These MUST match the
# tag forever: manifests/v0.1.0-draft.yaml is an immutable historical
# record, never a live pin surface.
SHELL_SHA = "b0a864cd57cfea01d7314c1de9823b873fb9269a"
CONFIG_SHA = "c4ac00326cd5476c5efc05c11a403d1d6353a7d6"

# Release-candidate composition (Development Preview 19).
CANDIDATE_SHELL_SHA = "843aee9440ceea57f24da5121473e13fe78ce61a"
CANDIDATE_CONFIG_SHA = "76a552f7ec56f00ed52e122150f27639a3a8d70a"


def read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def test_checker_green_on_repo_tree():
    assert check_tree(ROOT) == []


def test_checker_script_exits_zero():
    proc = subprocess.run(
        [sys.executable, "scripts/check-manifests.py"],
        cwd=ROOT,
        capture_output=True,
        text=True,
    )
    assert proc.returncode == 0, proc.stdout + proc.stderr
    assert "CHECK-PASS" in proc.stdout


def test_first_manifest_pins_shell_and_config():
    import yaml

    doc = yaml.safe_load(read_text(ROOT / "manifests" / "v0.1.0-draft.yaml"))
    assert doc["components"]["shell"]["sha"] == SHELL_SHA
    assert doc["components"]["config"]["sha"] == CONFIG_SHA
    assert doc["components"]["shell"]["status"] == "pinned"
    assert doc["components"]["config"]["status"] == "pinned"
    assert doc["components"]["installer"]["status"] == "future"
    assert doc["components"]["iso"]["status"] == "future"
    assert "sha" not in doc["components"]["installer"]
    assert "sha" not in doc["components"]["iso"]


def test_no_submodules():
    assert not (ROOT / ".gitmodules").exists()


def test_bad_sha_is_rejected():
    import copy

    import yaml

    doc = yaml.safe_load(read_text(ROOT / "manifests" / "v0.1.0-draft.yaml"))
    bad = copy.deepcopy(doc)
    bad["components"]["shell"]["sha"] = "not-a-sha"
    assert check_manifest_doc(bad, "test") != []


def test_future_slot_must_not_carry_sha():
    import copy

    import yaml

    doc = yaml.safe_load(read_text(ROOT / "manifests" / "v0.1.0-draft.yaml"))
    bad = copy.deepcopy(doc)
    bad["components"]["installer"]["sha"] = "0" * 40
    bad["components"]["installer"]["ref"] = "main"
    assert check_manifest_doc(bad, "test") != []


def test_profile_cannot_ship_future_slot():
    import yaml

    manifest = yaml.safe_load(read_text(ROOT / "manifests" / "v0.1.0-draft.yaml"))
    profile = {
        "apiVersion": "hornero.os/v1",
        "kind": "EditionProfile",
        "name": "bad",
        "manifest": manifest["name"],
        "target": "vm",
        "components": [{"name": "installer"}],
    }
    assert check_profile_doc(profile, "test", {manifest["name"]: manifest}) != []


def test_release_must_reference_known_manifest():
    release = {
        "apiVersion": "hornero.os/v1",
        "kind": "Release",
        "name": "v9",
        "version": "9.0.0",
        "status": "draft",
        "manifest": "does-not-exist",
        "profiles": [],
    }
    assert check_release_doc(release, "test", {}, {}) != []


def test_release_name_version_and_manifest_must_agree():
    # Regression: v0.2.0-preview4 once pointed at the Preview 3 composition.
    manifests = {"hornero-0.2.0-preview3": {}, "hornero-0.2.0-preview4": {}}
    base = {
        "apiVersion": "hornero.os/v1",
        "kind": "Release",
        "status": "pre-release",
        "profiles": [],
    }
    good = base | {
        "name": "v0.2.0-preview4",
        "version": "0.2.0-preview4",
        "manifest": "hornero-0.2.0-preview4",
        "tag": "v0.2.0-preview4",
    }
    assert check_release_doc(good, "test", manifests, {}) == []
    copied = good | {"version": "0.2.0-preview3", "manifest": "hornero-0.2.0-preview3"}
    errors = check_release_doc(copied, "test", manifests, {})
    assert any("does not match version" in e for e in errors)
    wrong_tag = good | {"tag": "v0.2.0-preview3"}
    assert any("tag" in e for e in check_release_doc(wrong_tag, "test", manifests, {}))


def test_all_three_editions_cover_pinned_components():
    import yaml

    manifest = yaml.safe_load(read_text(ROOT / "manifests" / "v0.1.0-draft.yaml"))
    pinned = {
        name
        for name, comp in manifest["components"].items()
        if comp["status"] in ("pinned", "local")
    }
    assert pinned == {"shell", "config", "horneroctl"}
    for edition in ("base", "desktop", "developer"):
        profile = yaml.safe_load(read_text(ROOT / "profiles" / f"{edition}.yaml"))
        assert {c["name"] for c in profile["components"]} == pinned


def test_candidate_pointer_is_explicit_and_deterministic():
    import yaml

    filename = read_candidate_name(ROOT)
    assert filename == "v0.3.0.yaml"
    doc = yaml.safe_load(read_text(ROOT / "manifests" / filename))
    assert candidate_manifest_name(ROOT) == doc["name"] == "hornero-0.3.0"


def test_published_candidate_is_treated_as_immutable_history():
    assert candidate_is_published(ROOT, "v0.2.0-preview14.yaml")


def test_candidate_manifest_pins_release_candidate():
    import yaml

    doc = yaml.safe_load(read_text(ROOT / "manifests" / "v0.2.0-preview19.yaml"))
    assert doc["components"]["shell"]["sha"] == CANDIDATE_SHELL_SHA
    assert doc["components"]["config"]["sha"] == CANDIDATE_CONFIG_SHA
    assert doc["components"]["shell"]["status"] == "pinned"
    assert doc["components"]["config"]["status"] == "pinned"


def test_profiles_track_candidate_manifest():
    import yaml

    candidate = "hornero-0.3.0"
    assert candidate_manifest_name(ROOT) == candidate
    for edition in ("base", "desktop", "developer"):
        profile = yaml.safe_load(read_text(ROOT / "profiles" / f"{edition}.yaml"))
        assert profile["manifest"] == candidate


def test_historical_manifest_is_exempt_from_freshness():
    # Preview 0 pins are stale by design (b0a864c/c4ac003 predate current
    # mains). The freshness gate must NOT select them: only the candidate
    # manifest yields pin entries, and the structural check passes.
    assert validate_historical_manifests(ROOT, "v0.2.0-preview22.yaml") == []
    entries = manifest_pin_entries(ROOT / "manifests" / "v0.2.0-preview14.yaml")
    assert {name for _, name, _, _, _ in entries} == {"shell", "config"}
    stale = manifest_pin_entries(ROOT / "manifests" / "v0.1.0-draft.yaml")
    assert stale, "historical manifest must still parse its pins"
    # ... but comparing historical pins against live mains WOULD fail,
    # proving the exemption lives in manifest selection, not comparison.
    live = {
        ("https://github.com/HorneroOS/shell", "main"): CANDIDATE_SHELL_SHA,
        ("https://github.com/HorneroOS/config", "main"): CANDIDATE_CONFIG_SHA,
    }
    assert compare_pins(stale, live) != []
    assert compare_pins(entries, live) != []


def test_historical_release_survives_moved_profiles():
    import yaml

    release = yaml.safe_load(read_text(ROOT / "releases" / "v0.1.0-draft.yaml"))
    profiles = {
        edition: yaml.safe_load(read_text(ROOT / "profiles" / f"{edition}.yaml"))
        for edition in ("base", "desktop", "developer")
    }
    manifests = {"hornero-0.1.0-draft": None}
    # Strict mode flags the moved profiles (they track the candidate)...
    assert (
        check_release_doc(release, "test", manifests, profiles, True) != []
    )
    # ...while the historical path keeps existence validation only.
    assert (
        check_release_doc(release, "test", manifests, profiles, False) == []
    )


def test_unknown_profile_still_rejected_for_historical_release():
    release = {
        "apiVersion": "hornero.os/v1",
        "kind": "Release",
        "name": "v0",
        "version": "0.1.0-draft",
        "status": "pre-release",
        "manifest": "hornero-0.1.0-draft",
        "profiles": ["does-not-exist"],
    }
    assert (
        check_release_doc(release, "test", {"hornero-0.1.0-draft": None}, {}, False)
        != []
    )


def _ledger_rows():
    lines = read_text(ROOT / "releases" / "LEDGER.md").splitlines()
    rows = [ln for ln in lines if ln.startswith("| v")]
    parsed = []
    for ln in rows:
        cells = [c.strip().strip("`") for c in ln.strip().strip("|").split("|")]
        assert len(cells) == 7, f"ledger row must have 7 cells: {ln}"
        parsed.append(dict(zip(
            ("version", "date", "codename", "manifest", "shell", "config", "checklist"),
            cells,
        )))
    return parsed


def test_ledger_covers_every_release():
    import yaml

    rows = {r["version"]: r for r in _ledger_rows()}
    for path in sorted((ROOT / "releases").glob("v*.yaml")):
        doc = yaml.safe_load(read_text(path))
        version = doc["tag"] if str(doc.get("tag", "")).startswith("v") else doc["name"]
        assert version in rows, f"{path.name}: no LEDGER.md row for {version}"
        row = rows[version]
        assert row["manifest"] == f"manifests/{version}.yaml", path.name
        assert row["checklist"] == f"releases/{version}-checklist.md", path.name
        assert (ROOT / row["checklist"]).exists(), f"{path.name}: checklist missing"
        manifest = yaml.safe_load(read_text(ROOT / row["manifest"]))
        for comp in ("shell", "config"):
            sha = manifest["components"][comp].get("sha", "")
            assert sha.startswith(row[comp]), (
                f"{path.name}: ledger {comp} {row[comp]} != manifest {sha[:7]}"
            )


if __name__ == "__main__":
    raise SystemExit(pytest.main([__file__, "-q"]))


def test_studio_profile_records_composition_without_duplicating_packages():
    import yaml

    profile = yaml.safe_load(read_text(ROOT / "profiles" / "studio.yaml"))
    assert profile["kind"] == "EditionProfile"
    assert profile["extends"] == "desktop"
    assert profile["manifest"] == candidate_manifest_name(ROOT)
    assert profile["target"] == "hardware"
    assert {c["name"] for c in profile["components"]} == {"shell", "config", "horneroctl"}
    # Release profiles record pinned components only: no package composition.
    text = read_text(ROOT / "profiles" / "studio.yaml")
    for package in ("ardour", "obs-studio", "pipewire", "blender"):
        assert package not in text
    catalogue = yaml.safe_load(read_text(ROOT / "editions" / "catalogue.yaml"))
    assert catalogue["editions"]["studio"]["maturity"] == "supported"


def test_headless_server_and_agents_profiles_are_planned_and_gui_free():
    import yaml

    server = yaml.safe_load(read_text(ROOT / "profiles" / "server.yaml"))
    agents = yaml.safe_load(read_text(ROOT / "profiles" / "agents.yaml"))
    for doc, name in ((server, "server"), (agents, "agents")):
        assert doc["kind"] == "EditionProfile"
        assert doc["name"] == name
        assert doc["manifest"] == candidate_manifest_name(ROOT)
        assert doc["maturity"] == "planned"
        assert doc["headless"] is True
        assert doc["target"] == "vm"
        names = {c["name"] for c in doc["components"]}
        assert names == {"horneroctl"}
        assert "shell" not in names and "config" not in names
    assert agents["extends"] == "server"


def test_v030_release_records_published_signed_iso_and_qcow2():
    import yaml

    release = yaml.safe_load(read_text(ROOT / "releases" / "v0.3.0.yaml"))
    assert release["published"] is True
    assert release["artifacts"]["iso"]["filename"] == "horneroos-0.3.0-x86_64.iso"
    assert release["artifacts"]["iso"]["bytes"] == 3234332672
    assert (
        release["artifacts"]["iso"]["sha256"]
        == "e080dfbd00b864cfda385cf476e7f58eb3c2aa569e8feff1b39642f30f2c7960"
    )
    assert (
        release["artifacts"]["qcow2"]["filename"]
        == "horneroos-0.3.0-desktop-qemu-x86_64.qcow2.zst"
    )
    assert release["artifacts"]["qcow2"]["bytes"] == 1960576614
    assert (
        release["artifacts"]["qcow2"]["sha256"]
        == "4d4341d0a187dd69888bb175f7ef9ff2874f925cd191ee70c1307975b0d553fe"
    )
    assert "v0.2.0" not in release["summary"]
    manifest = yaml.safe_load(read_text(ROOT / "manifests" / "v0.3.0.yaml"))
    assert "horneroos-0.3.0-x86_64.iso" in manifest["components"]["iso"]["notes"]
    assert "horneroos-0.3.0-desktop-qemu-x86_64.qcow2.zst" in manifest["components"]["iso"]["notes"]
