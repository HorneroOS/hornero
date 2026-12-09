from pathlib import Path

import yaml


ROOT = Path(__file__).resolve().parents[1]


def test_cli_package_sources_include_signed_architecture_assets():
    pkgbuild = (ROOT / "packaging/horneroctl-bin/PKGBUILD").read_text()

    assert '"horneroctl-${pkgver}::' in pkgbuild
    assert '"horneroctl-${pkgver}.asc::' in pkgbuild
    assert "horneroctl-linux-x86_64.asc" in pkgbuild
    assert "horneroctl-linux-arm64.asc" in pkgbuild
    assert "validpgpkeys=(" in pkgbuild
    assert '"${srcdir}/horneroctl-${pkgver}"' in pkgbuild


def test_release_stays_draft_until_signed_assets_verify():
    workflow = yaml.safe_load(
        (ROOT / ".github/workflows/release.yml").read_text(encoding="utf-8")
    )
    jobs = workflow["jobs"]
    release_tag_expression = "${{ needs.create-release.outputs.tag }}"
    for job in jobs.values():
        for step in job.get("steps", []):
            assert release_tag_expression not in step.get("run", "")

    create_release = next(
        step for step in jobs["create-release"]["steps"]
        if step.get("name") == "Create or resume draft release"
    )
    assert "gh release create" in create_release["run"]
    assert "--draft --generate-notes" in create_release["run"]
    assert "Reusing existing draft release" in create_release["run"]
    assert set(jobs["publish-release"]["needs"]) == {"create-release", "build"}
    assert "publish-release" in jobs["aur-publish"]["needs"]

    upload = next(
        step for step in jobs["build"]["steps"] if step.get("name") == "Upload release asset"
    )
    publish = next(
        step
        for step in jobs["publish-release"]["steps"]
        if step.get("name") == "Publish draft after every asset verifies"
    )
    for step in (upload, publish):
        assert step["env"]["RELEASE_TAG"] == release_tag_expression
        assert '"${RELEASE_TAG}"' in step["run"]

    signing = next(
        step for step in jobs["build"]["steps"] if step.get("name") == "Sign release asset"
    )
    assert "HORNERO_RELEASE_GPG_PRIVATE_KEY" in signing["env"]["SIGNING_KEY"]
    assert signing["env"]["RELEASE_TAG"] == release_tag_expression
    assert "refusing an unsigned release" in signing["run"]
    assert "scripts/verify-release.sh" in signing["run"]
    assert '"${RELEASE_TAG}"' in signing["run"]


def test_release_pin_export_uses_runner_yaml_without_installing_a_package():
    workflow = yaml.safe_load(
        (ROOT / ".github/workflows/release.yml").read_text(encoding="utf-8")
    )
    steps = workflow["jobs"]["build"]["steps"]
    export_pins = next(step for step in steps if step.get("name") == "Export composition pins")

    assert "pip install" not in export_pins["run"]
    assert "ruby -ryaml" in export_pins["run"]
    assert "YAML.safe_load_file" in export_pins["run"]
    assert "aliases: false" in export_pins["run"]


FPR = "FCFBEE43925AB5429362278AE59EAB44AA2498DC"


def test_aur_package_ships_pinned_release_key_in_keys_pgp():
    # Regression: fresh AUR installs failed with
    # "gpg: keyserver receive failed: No data" because the only way to
    # obtain the release key was a keyserver lookup. The key must ship
    # next to the PKGBUILD (Arch keys/pgp convention), byte-identical to
    # the canonical committed public key.
    canonical = (ROOT / "packaging/keys/hornero-release.pub.asc").read_bytes()
    shipped = (
        ROOT / "packaging/horneroctl-bin/keys/pgp" / f"{FPR}.asc"
    ).read_bytes()
    assert shipped == canonical
    # AUR snapshot tarballs only include declared local sources, so the
    # key must also be a package source at the package root.
    source_copy = (
        ROOT / "packaging/horneroctl-bin/hornero-release.pub"
    ).read_bytes()
    assert source_copy == canonical
    pkgbuild = (ROOT / "packaging/horneroctl-bin/PKGBUILD").read_text()
    assert "source=('hornero-release.pub')" in pkgbuild


def test_stamp_script_regenerates_keys_pgp_from_committed_key():
    stamp = (ROOT / "scripts/stamp-aur-package.sh").read_text()
    assert "keys/pgp" in stamp
    assert "--export" in stamp


def test_release_workflow_publishes_keys_pgp_assets_to_aur():
    workflow = yaml.safe_load(
        (ROOT / ".github/workflows/release.yml").read_text(encoding="utf-8")
    )
    aur = next(
        step
        for step in workflow["jobs"]["aur-publish"]["steps"]
        if step.get("name") == "Publish AUR package"
    )
    # The publish action copies assets into the AUR repo root, so the
    # keys directory itself (not a keys/pgp/*.asc glob) must be passed
    # to preserve the keys/pgp/ layout.
    assert "packaging/horneroctl-bin/keys\n" in aur["with"]["assets"]
    assert "packaging/horneroctl-bin/hornero-release.pub" in aur["with"]["assets"]


def test_pkgbuild_never_weakens_signature_verification():
    pkgbuild = (ROOT / "packaging/horneroctl-bin/PKGBUILD").read_text()
    assert "skippgpcheck" not in pkgbuild.lower()
    stamp = (ROOT / "scripts/test-aur-gpg.sh").read_text()
    assert "invalid.invalid" in stamp  # unavailable-keyserver case
    assert "tampered" in stamp


def test_plugin_management_tools_are_documented_optional_dependencies():
    pkgbuild = (ROOT / "packaging/horneroctl-bin/PKGBUILD").read_text()

    assert "'git: install community Shell plugin packages from HTTPS repositories'" in pkgbuild
    assert "'hornero-shell: validate community plugin packages with the Shell-owned contract checker'" in pkgbuild


def test_pkgbuild_sets_epoch_and_make_vsh_scopes_horneroctl_tags():
    pkgbuild = (ROOT / "packaging/horneroctl-bin/PKGBUILD").read_text(encoding="utf-8")
    assert "\nepoch=1\n" in pkgbuild

    stamp = (ROOT / "scripts/stamp-aur-package.sh").read_text(encoding="utf-8")
    assert 'replace_assignment("epoch"' not in stamp

    make_vsh = (ROOT / "cli/make.vsh").read_text(encoding="utf-8")
    assert "--match 'horneroctl-v*'" in make_vsh
