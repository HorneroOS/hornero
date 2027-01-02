"""Product-level edition package composition tests."""
from __future__ import annotations

import copy
import importlib.util
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SPEC = importlib.util.spec_from_file_location(
    "resolve_edition", ROOT / "scripts" / "resolve-edition.py"
)
assert SPEC and SPEC.loader
resolver = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(resolver)


def test_catalogue_has_the_five_user_facing_editions():
    catalogue = resolver.load_catalogue()
    assert set(catalogue["editions"]) == {"desktop", "server", "agents", "studio", "gaming"}
    assert catalogue["editions"]["desktop"]["maturity"] == "supported"
    assert catalogue["editions"]["server"]["maturity"] == "planned"
    assert catalogue["editions"]["agents"]["maturity"] == "planned"
    assert catalogue["editions"]["studio"]["maturity"] == "supported"
    assert catalogue["editions"]["gaming"]["maturity"] == "supported"


def test_desktop_uses_one_selected_compositor_backend():
    catalogue = resolver.load_catalogue()
    default = resolver.resolve_edition(catalogue, "desktop")
    niri = resolver.resolve_edition(catalogue, "desktop", "niri")
    assert default["compositor"] == "hyprland"
    assert "hyprland" in default["packages"]
    assert "niri" not in default["packages"]
    assert "xdg-desktop-portal-gtk" in default["packages"]
    assert "xdg-desktop-portal-gnome" not in default["packages"]
    assert niri["compositor"] == "niri"
    assert niri["compositorMaturity"] == "supported"
    assert "niri" in niri["packages"]
    assert "hyprland" not in niri["packages"]
    assert {"xdg-desktop-portal-gtk", "xdg-desktop-portal-gnome"} <= set(niri["packages"])


def test_shared_base_contains_filesystems_encryption_and_bootloaders():
    packages = set(resolver.load_catalogue()["base"]["packages"])
    required = {"btrfs-progs", "cryptsetup", "dosfstools", "efibootmgr", "e2fsprogs", "grub", "lvm2"}
    assert required <= packages


def test_desktop_composition_supports_horneroctl_package_status():
    # hornero#178 VM finding: package check/updates/status shell out to
    # checkupdates (pacman-contrib), which needs fakeroot as a regular user.
    packages = set(resolver.resolve_edition(resolver.load_catalogue(), "desktop")["packages"])
    required = {"horneroctl-bin", "pacman-contrib", "fakeroot"}
    assert required <= packages


def test_desktop_composition_installs_a_polkit_authentication_agent():
    # hornero#366 VM finding: hornero-config autostarts
    # /usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1, but the
    # package was never in the catalogue, so fresh installs ran with no
    # registered polkit agent and every pkexec flow (package upgrade,
    # bluetooth restart) failed with "No session for cookie".
    packages = set(resolver.resolve_edition(resolver.load_catalogue(), "desktop")["packages"])
    assert "polkit-gnome" in packages


def test_desktop_composition_contains_a_login_manager_and_hornero_greeter():
    packages = set(resolver.resolve_edition(resolver.load_catalogue(), "desktop")["packages"])
    required = {"sddm", "hornero-greeter", "hornero-greeter-media-base"}
    assert required <= packages


def test_desktop_composition_installs_factory_default_providers():
    packages = set(resolver.resolve_edition(resolver.load_catalogue(), "desktop")["packages"])
    required = {
        "exo",
        "papirus-icon-theme",
        "qt6ct",
        "ttf-cascadia-code-nerd",
        "ttf-ibm-plex",
    }
    assert required <= packages


def test_desktop_composition_drops_material_identity_packages():
    catalogue = resolver.load_catalogue()
    retired = {"ttf-material-symbols-variable", "ttf-rubik-vf", "python-materialyoucolor"}
    for edition in ("desktop", "studio", "gaming"):
        packages = set(resolver.resolve_edition(catalogue, edition)["packages"])
        assert not retired & packages, edition


def test_desktop_family_defaults_to_cockpit_and_signal_night():
    catalogue = resolver.load_catalogue()
    for edition in ("desktop", "studio", "gaming"):
        appearance = resolver.resolve_edition(catalogue, edition)["appearance"]
        assert appearance == {"shellPreset": "cockpit", "theme": "hornero-signal-night"}, edition
    for edition in ("server", "agents"):
        assert resolver.resolve_edition(catalogue, edition)["appearance"] is None


def test_appearance_validation_rejects_retired_themes_and_headless_defaults():
    catalogue = resolver.load_catalogue()
    broken = copy.deepcopy(catalogue)
    broken["editions"]["desktop"]["appearance"]["theme"] = "hornero-dark"
    assert any("retired theme" in error for error in resolver.validate_catalogue(broken))
    headless = copy.deepcopy(catalogue)
    headless["editions"]["server"]["appearance"] = {"shellPreset": "cockpit", "theme": "hornero-signal-night"}
    assert any("headless edition 'server'" in error for error in resolver.validate_catalogue(headless))
    partial = copy.deepcopy(catalogue)
    partial["editions"]["desktop"]["appearance"] = {"theme": "hornero-signal-night"}
    assert any("exactly shellPreset and theme" in error for error in resolver.validate_catalogue(partial))


def test_server_is_headless_and_remote_admin_focused():
    result = resolver.resolve_edition(resolver.load_catalogue(), "server")
    assert result["compositor"] is None
    assert {"openssh", "nftables", "tmux", "smartmontools"} <= set(result["packages"])
    assert not {"quickshell", "hornero-shell", "hyprland", "niri", "gtk3"} & set(result["packages"])


def test_agents_extend_server_without_host_docker_or_desktop_stack():
    catalogue = resolver.load_catalogue()
    result = resolver.resolve_edition(catalogue, "agents")
    assert {"openssh", "nftables", "podman", "crun"} <= set(result["packages"])
    assert not {"docker", "docker-compose", "quickshell", "hyprland", "niri"} & set(result["packages"])
    assert not {"fuse-overlayfs", "slirp4netns"} & set(result["packages"])
    assert {"fuse-overlayfs", "slirp4netns"} == set(catalogue["packageSets"]["agents"]["optionalPackages"])
    assert set(result["optionalPackages"]) == {"fuse-overlayfs", "slirp4netns"}
    model = catalogue["editions"]["agents"]["workloadModel"]
    assert model["hostDockerSocket"] == "forbidden"
    assert model["secretsInImage"] == "forbidden"
    featured_rt = model["featuredAgentRuntime"]
    assert featured_rt["id"] == "veasel"
    assert featured_rt["cliPackage"] == "veasel-code-bin"
    assert featured_rt["desktopPackage"] == "veasel-desktop-bin"
    assert featured_rt["selfHostedMode"] == "veasel-self-hosted"
    assert featured_rt["nodeCommand"] == "veasel node run"
    assert featured_rt["installMethod"] == "aur-manual"


def test_studio_inherits_desktop_and_selected_compositor():
    result = resolver.resolve_edition(resolver.load_catalogue(), "studio", "niri")
    assert result["compositor"] == "niri"
    assert {"hornero-shell", "pipewire-jack", "ardour", "obs-studio", "kdenlive"} <= set(result["packages"])
    assert "reaper" not in result["packages"]


def test_headless_edition_rejects_a_compositor():
    import pytest

    with pytest.raises(ValueError, match="headless"):
        resolver.resolve_edition(resolver.load_catalogue(), "server", "niri")


def test_planned_compositor_cannot_be_offered_as_installable():
    import copy

    catalogue = resolver.load_catalogue()
    changed = copy.deepcopy(catalogue)
    changed["editions"]["desktop"]["compositor"]["supported"].append("labwc")
    assert any("planned compositor 'labwc'" in error for error in resolver.validate_catalogue(changed))


def test_optional_package_entries_are_validated_and_resolved():
    import copy

    catalogue = resolver.load_catalogue()
    changed = copy.deepcopy(catalogue)
    changed["packageSets"]["agents"]["optionalPackages"] = ["podman"]
    assert any("both required and optional" in error for error in resolver.validate_catalogue(changed))


def test_malformed_editions_return_validation_errors_instead_of_raising():
    import copy

    catalogue = resolver.load_catalogue()
    changed = copy.deepcopy(catalogue)
    changed["editions"]["agents"] = "invalid"
    changed["editions"]["studio"]["role"] = ""
    changed["packageSets"]["server"] = []
    errors = resolver.validate_catalogue(changed)
    assert any("edition 'agents' must be a mapping" in error for error in errors)
    assert any("edition 'studio' needs a non-empty role" in error for error in errors)
    assert any("package set 'server'" in error for error in errors)


def test_inheritance_cycle_with_non_mapping_entry_does_not_raise():
    import copy

    catalogue = resolver.load_catalogue()
    changed = copy.deepcopy(catalogue)
    changed["editions"]["agents"] = []
    errors = resolver.validate_catalogue(changed)
    assert any("edition 'agents' must be a mapping" in error for error in errors)


def test_studio_provenance_covers_every_studio_package_and_integration():
    catalogue = resolver.load_catalogue()
    provenance = catalogue["studioProvenance"]
    studio_packages = set(catalogue["packageSets"]["studio"]["packages"])
    assert studio_packages <= set(provenance)
    assert {"reaper", "yabridge", "yabridgectl"} <= set(provenance)
    for name, entry in provenance.items():
        if name == "ai.storyteller.artcraft-launcher":
            # Single vendor exception: manual, experimental, opt-in only.
            assert entry["source"] == "vendor"
            assert entry["installMethod"] == "manual"
            assert entry["optional"] is True
            assert entry["support"] == "experimental"
            continue
        assert entry["source"] == "arch-extra"
        assert entry["sourceUrl"].startswith("https://archlinux.org/packages/extra/x86_64/")
        assert entry["licenses"]
        assert entry["support"] == "supported"


def test_studio_optional_integrations_use_arch_extra_not_aur():
    catalogue = resolver.load_catalogue()
    integrations = {item["id"]: item for item in catalogue["editions"]["studio"]["optionalIntegrations"]}
    assert integrations["reaper"]["source"] == "arch-extra"
    assert integrations["yabridge"]["source"] == "arch-extra"
    reaper = catalogue["studioProvenance"]["reaper"]
    assert reaper["licenseClass"] == "proprietary"
    assert reaper["optional"] is True
    assert "reaper" not in resolver.resolve_edition(catalogue, "studio")["packages"]
    yabridge = catalogue["studioProvenance"]["yabridge"]
    assert yabridge["optional"] is True
    assert "Wine" in yabridge["notes"]


def test_studio_resolution_exposes_provenance_without_changing_packages():
    catalogue = resolver.load_catalogue()
    result = resolver.resolve_edition(catalogue, "studio", "niri")
    assert set(result["packageProvenance"]) == set(catalogue["packageSets"]["studio"]["packages"])
    assert result["packageProvenance"]["ardour"]["licenses"]
    assert {item["id"] for item in result["optionalIntegrations"]} == {"reaper", "yabridge"}
    desktop = resolver.resolve_edition(catalogue, "desktop")
    # Desktop resolves provenance from desktopProvenance (PipeWire audio
    # stack + default-on Bluetooth), never from studioProvenance.
    assert set(desktop["packageProvenance"]) == {
        "bluez",
        "bluez-utils",
        "pipewire",
        "pipewire-audio",
        "pipewire-alsa",
        "pipewire-pulse",
        "wireplumber",
    }
    for pkg, entry in desktop["packageProvenance"].items():
        assert entry["support"] == "supported", pkg
    assert desktop["optionalIntegrations"] == []
    # Headless editions never inherit studioProvenance or desktopProvenance.
    assert resolver.resolve_edition(catalogue, "server")["packageProvenance"] == {}
    assert resolver.resolve_edition(catalogue, "agents")["packageProvenance"] == {}


def test_studio_provenance_rejects_missing_and_invalid_metadata():
    import copy

    catalogue = resolver.load_catalogue()
    missing = copy.deepcopy(catalogue)
    del missing["studioProvenance"]["ardour"]
    assert any("missing provenance" in error for error in resolver.validate_catalogue(missing))

    invalid = copy.deepcopy(catalogue)
    invalid["studioProvenance"]["ardour"]["source"] = "somewhere"
    invalid["studioProvenance"]["ardour"]["licenses"] = []
    errors = resolver.validate_catalogue(invalid)
    assert any("invalid source" in error for error in errors)
    assert any("licenses" in error for error in errors)


def test_studio_provenance_rejects_proprietary_defaults_and_aur_execution():
    import copy

    catalogue = resolver.load_catalogue()
    proprietary = copy.deepcopy(catalogue)
    proprietary["studioProvenance"]["reaper"]["optional"] = False
    assert any("proprietary" in error for error in resolver.validate_catalogue(proprietary))

    aur = copy.deepcopy(catalogue)
    aur["studioProvenance"]["ardour"]["source"] = "aur"
    aur["studioProvenance"]["ardour"]["installMethod"] = "pacman-repository"
    assert any("AUR" in error for error in resolver.validate_catalogue(aur))


def test_studio_composition_excludes_legacy_pipewire_media_session():
    import copy

    catalogue = resolver.load_catalogue()
    assert "pipewire-media-session" not in catalogue["packageSets"]["studio"]["packages"]
    assert catalogue["studioProvenance"]["wireplumber"]["source"] == "arch-extra"
    changed = copy.deepcopy(catalogue)
    changed["packageSets"]["studio"]["packages"].append("pipewire-media-session")
    changed["studioProvenance"]["pipewire-media-session"] = copy.deepcopy(
        changed["studioProvenance"]["wireplumber"]
    )
    assert any("legacy package 'pipewire-media-session'" in error for error in resolver.validate_catalogue(changed))


def test_gaming_inherits_desktop_and_selected_compositor():
    catalogue = resolver.load_catalogue()
    desktop = resolver.resolve_edition(catalogue, "desktop")
    gaming = resolver.resolve_edition(catalogue, "gaming")
    gaming_niri = resolver.resolve_edition(catalogue, "gaming", "niri")
    assert gaming["extends"] if "extends" in gaming else True
    assert set(desktop["packages"]) <= set(gaming["packages"])
    assert "gamescope" in gaming["packages"]
    assert "steam" not in gaming["packages"]
    assert gaming_niri["compositor"] == "niri"
    assert "gamescope" in gaming_niri["packages"]


def test_gaming_provenance_rejects_proprietary_defaults_and_aur_execution():
    import copy

    catalogue = resolver.load_catalogue()

    broken = copy.deepcopy(catalogue)
    broken["gamingProvenance"]["steam"]["optional"] = False
    assert any("must be optional" in e for e in resolver._validate_gaming_provenance(broken, broken["packageSets"]))

    broken = copy.deepcopy(catalogue)
    broken["gamingProvenance"]["bottles"]["installMethod"] = "pacman-repository"
    assert any("AUR" in e for e in resolver._validate_gaming_provenance(broken, broken["packageSets"]))

    broken = copy.deepcopy(catalogue)
    del broken["gamingProvenance"]["gamescope"]
    errors = resolver._validate_gaming_provenance(broken, broken["packageSets"])
    assert any("gamescope" in e for e in errors)


def test_desktop_composition_contains_bluetooth_stack():
    packages = set(resolver.resolve_edition(resolver.load_catalogue(), "desktop")["packages"])
    assert {"bluez", "bluez-utils"} <= packages
    # Studio/Gaming inherit Desktop, so they inherit Bluetooth too.
    for edition in ("studio", "gaming"):
        inherited = set(resolver.resolve_edition(resolver.load_catalogue(), edition)["packages"])
        assert {"bluez", "bluez-utils"} <= inherited
    assert not {"bluez", "bluez-utils"} & set(
        resolver.resolve_edition(resolver.load_catalogue(), "server")["packages"]
    )
    catalogue = resolver.load_catalogue()
    for pkg in ("bluez", "bluez-utils"):
        entry = catalogue["desktopProvenance"][pkg]
        assert entry["licenses"] == ["GPL-2.0-or-later"]
        assert entry["sourceUrl"].startswith("https://archlinux.org/packages/")


def test_desktop_composition_contains_app_store_runtimes():
    packages = set(resolver.resolve_edition(resolver.load_catalogue(), "desktop")["packages"])
    required = {"flatpak", "appstream", "fuse2", "xdg-desktop-portal", "xdg-desktop-portal-gtk"}
    assert required <= packages


def test_studio_composition_includes_rtkit_and_gaming_includes_proton_essentials():
    catalogue = resolver.load_catalogue()
    studio = resolver.resolve_edition(catalogue, "studio")
    assert "rtkit" in studio["packages"]
    assert studio["packageProvenance"]["rtkit"]["source"] == "arch-extra"

    gaming = resolver.resolve_edition(catalogue, "gaming")
    assert "protontricks" in gaming["packages"]
    assert "lib32-gst-plugins-base" not in gaming["packages"]
    assert "lib32-gst-plugins-base" in gaming["optionalPackages"]
    assert gaming["packageProvenance"]["protontricks"]["source"] == "arch-extra"
    assert gaming["packageProvenance"]["protontricks"]["support"] == "supported"
    gst_prov = catalogue["gamingProvenance"]["lib32-gst-plugins-base"]
    assert gst_prov["source"] == "aur"
    assert gst_prov["installMethod"] == "manual"
    assert gst_prov["optional"] is True
    assert gst_prov["support"] == "planned"
    # Arch/multilib Gaming provenance entries are supported; AUR/manual remain planned.
    for pkg, entry in catalogue["gamingProvenance"].items():
        if entry["source"] == "aur" or entry["installMethod"] == "manual":
            assert entry["support"] == "planned", pkg
        else:
            assert entry["support"] == "supported", pkg
    # Required gaming package sets must never list an AUR/manual package.
    bad_gaming = copy.deepcopy(catalogue)
    bad_gaming["packageSets"]["gaming"]["packages"].append("lib32-gst-plugins-base")
    bad_gaming["packageSets"]["gaming"]["optionalPackages"] = []
    assert any("must not be AUR or manual-install" in e for e in resolver.validate_catalogue(bad_gaming))


def test_gaming_edition_exposes_performance_profiles_without_new_editions():
    catalogue = resolver.load_catalogue()
    gaming = catalogue["editions"]["gaming"]
    assert gaming["defaultPerformanceProfile"] == "gaming"
    assert gaming["recommendedPerformanceProfiles"] == ["gaming", "competitive-gaming"]
    assert "epic-games-launcher" in catalogue["gamingApplications"]
    assert "fortnite" in catalogue["gamingApplications"]
    resolved_gaming = resolver.resolve_edition(catalogue, "gaming")
    assert resolved_gaming["defaultPerformanceProfile"] == "gaming"
    assert "workloadModel" not in resolved_gaming
    resolved_agents = resolver.resolve_edition(catalogue, "agents")
    assert resolved_agents["workloadModel"] == catalogue["editions"]["agents"]["workloadModel"]
    assert "defaultPerformanceProfile" not in resolved_agents
    resolved_desktop = resolver.resolve_edition(catalogue, "desktop")
    assert "defaultPerformanceProfile" not in resolved_desktop
    assert "workloadModel" not in resolved_desktop


def test_desktop_and_hyprland_own_runtime_deps_without_auto_cpufreq():
    catalogue = resolver.load_catalogue()
    desktop_pkgs = set(resolver.resolve_edition(catalogue, "desktop")["packages"])
    expected = {
        "hyprlock",
        "hypridle",
        "xdg-desktop-portal-hyprland",
        "grim",
        "slurp",
        "wl-clipboard",
        "cliphist",
        "brightnessctl",
        "pamixer",
        "playerctl",
        "fastfetch",
        "btop",
        "cava",
        "qt6ct",
    }
    assert expected <= desktop_pkgs
    for edition in catalogue["editions"]:
        pkgs = set(resolver.resolve_edition(catalogue, edition)["packages"])
        assert "auto-cpufreq" not in pkgs, edition
