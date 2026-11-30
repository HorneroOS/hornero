#!/usr/bin/env python3
"""Validate HorneroOS extension composition policy (editions/extensions-composition.yaml).

Usage:
    python3 scripts/check-extensions-composition.py [--root DIR] [--composition FILE] [--schema FILE] [--catalog FILE]

Exit 0 when every check passes, 1 otherwise.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import re
import sys
from pathlib import Path

try:
    import yaml
except ImportError:  # pragma: no cover
    sys.exit("ERROR: PyYAML is required (pip install pyyaml)")

try:
    import jsonschema

    HAVE_JSONSCHEMA = True
except ImportError:
    HAVE_JSONSCHEMA = False

API_VERSION = "hornero.os/v1"
KIND = "ExtensionComposition"
SCHEMA_VERSION = 1
LIFECYCLE_STATES = [
    "available_in_catalogue",
    "bundled_with_media",
    "installed_on_system",
    "discovered_by_session",
    "trusted_authorized",
    "enabled",
    "visible",
    "running",
]
REQUIRED_POLICIES = (
    "recommended-first-flight",
    "contextual-hardware",
    "contextual-mode",
    "on-demand",
    "opt-in",
    "discoverable-only",
)
REQUIRED_PROFILES = (
    "base-graphical",
    "developer",
    "studio",
    "gaming",
    "optional",
    "headless",
)
REQUIRED_EDITIONS = ("desktop", "studio", "gaming", "server", "agents")
PLUGIN_ID_RE = re.compile(r"^[a-z0-9][a-z0-9-]{0,47}$")
PKG_NAME_RE = re.compile(r"^hornero-plugins-[a-z0-9-]+$")
FORBIDDEN_HEADLESS_MARKERS = (
    "hornero-plugins-",
    "quickshell",
    "hornero-shell",
)


def load_yaml(path: Path):
    with path.open(encoding="utf-8") as fh:
        return yaml.safe_load(fh)


def _profile_inherited_entries(
    profiles: dict, profile_name: str, seen: set[str] | None = None
) -> set[str]:
    visited = set() if seen is None else set(seen)
    if profile_name in visited or profile_name not in profiles:
        return set()
    visited.add(profile_name)
    profile = profiles[profile_name]
    if not isinstance(profile, dict):
        return set()
    ids: set[str] = set()
    for entry in profile.get("entries") or []:
        if isinstance(entry, dict) and isinstance(entry.get("id"), str):
            ids.add(entry["id"])
    for parent in profile.get("inherits") or []:
        if isinstance(parent, str):
            ids |= _profile_inherited_entries(profiles, parent, visited)
    return ids


def check_composition_doc(
    doc: object,
    schema: dict | None = None,
    catalog_doc: object | None = None,
    catalogue_yaml_path: Path | None = None,
) -> list[str]:
    errors: list[str] = []
    if schema is not None and HAVE_JSONSCHEMA:
        try:
            jsonschema.validate(doc, schema)
        except jsonschema.ValidationError as exc:
            errors.append(f"schema violation: {exc.message}")

    if not isinstance(doc, dict):
        return errors + ["composition document must be a mapping"]

    if doc.get("apiVersion") != API_VERSION:
        errors.append(f"apiVersion must be '{API_VERSION}'")
    if doc.get("kind") != KIND:
        errors.append(f"kind must be '{KIND}'")
    if doc.get("schemaVersion") != SCHEMA_VERSION:
        errors.append(f"schemaVersion must be {SCHEMA_VERSION}")

    if doc.get("lifecycleStates") != LIFECYCLE_STATES:
        errors.append("lifecycleStates must list the 8 canonical lifecycle states in order")

    policies = doc.get("activationPolicies")
    if not isinstance(policies, dict):
        errors.append("activationPolicies must be a mapping")
        policies = {}
    for policy_name in REQUIRED_POLICIES:
        if policy_name not in policies:
            errors.append(f"missing required activationPolicy '{policy_name}'")
    for policy_name, policy in policies.items():
        if not isinstance(policy, dict):
            errors.append(f"activationPolicy '{policy_name}' must be a mapping")
            continue
        if policy.get("defaultEnabled") is not False:
            errors.append(f"activationPolicy '{policy_name}' must enforce defaultEnabled: false")
        if policy.get("requiresExplicitConsent") is not True:
            errors.append(
                f"activationPolicy '{policy_name}' must enforce requiresExplicitConsent: true"
            )
        if not isinstance(policy.get("description"), str) or not policy["description"].strip():
            errors.append(f"activationPolicy '{policy_name}' must have a non-empty description")

    profiles = doc.get("profiles")
    if not isinstance(profiles, dict):
        errors.append("profiles must be a mapping")
        profiles = {}
    for profile_name in REQUIRED_PROFILES:
        if profile_name not in profiles:
            errors.append(f"missing required profile '{profile_name}'")

    assigned_ids: dict[str, str] = {}
    for profile_name, profile in profiles.items():
        if not isinstance(profile, dict):
            errors.append(f"profile '{profile_name}' must be a mapping")
            continue
        pkg = profile.get("packageName")
        if pkg is not None and (not isinstance(pkg, str) or not PKG_NAME_RE.match(pkg)):
            errors.append(f"profile '{profile_name}' has invalid packageName '{pkg}'")
        graphical = profile.get("graphical")
        if not isinstance(graphical, bool):
            errors.append(f"profile '{profile_name}' graphical must be a boolean")
        if profile_name == "headless":
            if graphical is not False:
                errors.append("profile 'headless' must set graphical: false")
            if pkg is not None:
                errors.append("profile 'headless' must set packageName: null")
            if profile.get("entries"):
                errors.append("profile 'headless' must have zero entries")
            if profile.get("highlights"):
                errors.append("profile 'headless' must have zero highlights")

        inherits = profile.get("inherits", [])
        if not isinstance(inherits, list):
            errors.append(f"profile '{profile_name}' inherits must be a list")
        else:
            for parent in inherits:
                if parent not in profiles:
                    errors.append(f"profile '{profile_name}' inherits unknown profile '{parent}'")
            # Cycle detection
            stack = list(inherits)
            visited: set[str] = set()
            while stack:
                cur = stack.pop()
                if cur == profile_name:
                    errors.append(f"profile '{profile_name}' has a cyclic inherits chain")
                    break
                if cur in visited or cur not in profiles:
                    continue
                visited.add(cur)
                parent_doc = profiles[cur]
                if isinstance(parent_doc, dict):
                    stack.extend(
                        p for p in (parent_doc.get("inherits") or []) if isinstance(p, str)
                    )

        entries = profile.get("entries", [])
        if not isinstance(entries, list):
            errors.append(f"profile '{profile_name}' entries must be a list")
            continue
        for entry in entries:
            if not isinstance(entry, dict):
                errors.append(f"profile '{profile_name}' entry must be a mapping")
                continue
            pid = entry.get("id", "")
            if not isinstance(pid, str) or not PLUGIN_ID_RE.match(pid):
                errors.append(f"profile '{profile_name}' has invalid plugin id '{pid}'")
                continue
            if pid in assigned_ids:
                errors.append(
                    f"duplicate plugin id '{pid}' in profiles '{assigned_ids[pid]}' and '{profile_name}'"
                )
            else:
                assigned_ids[pid] = profile_name
            policy = entry.get("activationPolicy")
            if policy not in policies:
                errors.append(
                    f"plugin '{pid}' in '{profile_name}' references unknown activationPolicy '{policy}'"
                )
            if graphical is False:
                errors.append(f"non-graphical profile '{profile_name}' must not contain '{pid}'")

    for profile_name, profile in profiles.items():
        if not isinstance(profile, dict):
            continue
        highlights = profile.get("highlights") or []
        if not isinstance(highlights, list):
            errors.append(f"profile '{profile_name}' highlights must be a list")
            continue
        visible_ids = _profile_inherited_entries(profiles, profile_name)
        for hid in highlights:
            if hid not in visible_ids:
                errors.append(
                    f"profile '{profile_name}' highlight '{hid}' is not defined in '{profile_name}' or its inherited profiles"
                )

    editions = doc.get("editions")
    if not isinstance(editions, dict):
        errors.append("editions must be a mapping")
        editions = {}
    for edition_name in REQUIRED_EDITIONS:
        if edition_name not in editions:
            errors.append(f"missing required edition '{edition_name}'")

    for edition_name, ed in editions.items():
        if not isinstance(ed, dict):
            errors.append(f"edition '{edition_name}' must be a mapping")
            continue
        ed_graphical = ed.get("graphical")
        base_profile = ed.get("baseProfile")
        edition_profiles = ed.get("editionProfiles", [])
        optional_caps = ed.get("optionalCapabilities", [])
        if ed_graphical is False:
            if base_profile is not None:
                errors.append(f"headless edition '{edition_name}' must have baseProfile: null")
            if edition_profiles:
                errors.append(
                    f"headless edition '{edition_name}' must have empty editionProfiles"
                )
            if optional_caps:
                errors.append(
                    f"headless edition '{edition_name}' must have empty optionalCapabilities"
                )
        elif ed_graphical is True:
            if not isinstance(base_profile, str) or base_profile not in profiles:
                errors.append(
                    f"graphical edition '{edition_name}' has unknown baseProfile '{base_profile}'"
                )
            else:
                bp = profiles[base_profile]
                if not isinstance(bp, dict) or bp.get("graphical") is not True:
                    errors.append(
                        f"graphical edition '{edition_name}' baseProfile '{base_profile}' must be graphical"
                    )
                elif edition_name not in (bp.get("compatibleEditions") or []):
                    errors.append(
                        f"baseProfile '{base_profile}' does not declare compatibleEditions for '{edition_name}'"
                    )
            for pgroup in list(edition_profiles or []) + list(optional_caps or []):
                if pgroup not in profiles:
                    errors.append(
                        f"edition '{edition_name}' references unknown profile '{pgroup}'"
                    )
                    continue
                pdoc = profiles[pgroup]
                if not isinstance(pdoc, dict) or pdoc.get("graphical") is not True:
                    errors.append(
                        f"graphical edition '{edition_name}' profile '{pgroup}' must be graphical"
                    )
                elif edition_name not in (pdoc.get("compatibleEditions") or []):
                    errors.append(
                        f"profile '{pgroup}' does not declare compatibleEditions for '{edition_name}'"
                    )

    if catalog_doc is not None:
        if not isinstance(catalog_doc, dict) or not isinstance(catalog_doc.get("plugins"), list):
            errors.append("catalog.json must be an object with a 'plugins' array")
        else:
            catalog_ids: set[str] = set()
            for item in catalog_doc["plugins"]:
                if isinstance(item, dict) and isinstance(item.get("id"), str):
                    catalog_ids.add(item["id"])
            unknown_ids = sorted(set(assigned_ids) - catalog_ids)
            orphan_ids = sorted(catalog_ids - set(assigned_ids))
            if unknown_ids:
                errors.append(
                    f"composition references plugin IDs absent from catalog.json: {', '.join(unknown_ids)}"
                )
            if orphan_ids:
                errors.append(
                    f"catalog.json contains unassigned plugin IDs missing from composition: {', '.join(orphan_ids)}"
                )

    if catalogue_yaml_path is not None and catalogue_yaml_path.is_file():
        resolver_path = catalogue_yaml_path.parent.parent / "scripts" / "resolve-edition.py"
        if resolver_path.is_file():
            spec = importlib.util.spec_from_file_location("resolve_edition_check", resolver_path)
            if spec and spec.loader:
                resolver = importlib.util.module_from_spec(spec)
                spec.loader.exec_module(resolver)
                ed_cat = resolver.load_catalogue(catalogue_yaml_path)
                for headless_name in ("server", "agents"):
                    resolved = resolver.resolve_edition(ed_cat, headless_name)
                    for pkg in list(resolved.get("packages") or []) + list(
                        resolved.get("optionalPackages") or []
                    ):
                        if any(
                            pkg == marker or pkg.startswith(marker)
                            for marker in FORBIDDEN_HEADLESS_MARKERS
                        ):
                            errors.append(
                                f"headless edition '{headless_name}' package closure leaks GUI/extension package '{pkg}'"
                            )

    return errors


def check_tree(
    root: Path,
    composition_path: Path | None = None,
    schema_path: Path | None = None,
    catalog_path: Path | None = None,
) -> list[str]:
    comp_file = composition_path or (root / "editions" / "extensions-composition.yaml")
    sch_file = schema_path or (root / "editions" / "extensions-composition.schema.json")
    try:
        schema = json.loads(sch_file.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        return [f"{sch_file}: unreadable JSON schema ({exc})"]
    try:
        doc = load_yaml(comp_file)
    except (OSError, yaml.YAMLError) as exc:
        return [f"{comp_file}: unreadable YAML ({exc})"]

    catalog_doc = None
    if catalog_path is not None:
        try:
            catalog_doc = json.loads(catalog_path.read_text(encoding="utf-8"))
        except (OSError, ValueError) as exc:
            return [f"{catalog_path}: unreadable catalog JSON ({exc})"]

    catalogue_yaml = root / "editions" / "catalogue.yaml"
    return check_composition_doc(
        doc,
        schema=schema,
        catalog_doc=catalog_doc,
        catalogue_yaml_path=catalogue_yaml if catalogue_yaml.is_file() else None,
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Validate HorneroOS extension composition policy."
    )
    parser.add_argument("--root", default=None, help="Repository root")
    parser.add_argument("--composition", default=None, help="Path to extensions-composition.yaml")
    parser.add_argument("--schema", default=None, help="Path to extensions-composition.schema.json")
    parser.add_argument("--catalog", default=None, help="Optional path to HorneroOS/plugins catalog.json")
    args = parser.parse_args(argv)

    root = Path(args.root) if args.root else Path(__file__).resolve().parent.parent
    errors = check_tree(
        root,
        composition_path=Path(args.composition) if args.composition else None,
        schema_path=Path(args.schema) if args.schema else None,
        catalog_path=Path(args.catalog) if args.catalog else None,
    )
    backend = "jsonschema" if HAVE_JSONSCHEMA else "built-in"
    if errors:
        for err in errors:
            print(f"CHECK-FAIL: {err}")
        print(f"check-extensions-composition: {len(errors)} failure(s) [schema backend: {backend}]")
        return 1
    print(f"CHECK-PASS: extension composition policy is valid [schema backend: {backend}]")
    return 0


if __name__ == "__main__":
    sys.exit(main())
