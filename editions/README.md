# HorneroOS edition catalogue

`catalogue.yaml` is the single product source for edition package layers,
compositor choices, and maturity. Resolve an edition without installing it:

```sh
python3 scripts/resolve-edition.py desktop --json
python3 scripts/resolve-edition.py desktop --compositor niri --json
python3 scripts/resolve-edition.py server --json
```

The resolver produces a deterministic Arch package list. **Desktop**, **Studio**,
and **Gaming** are **supported** editions, daily-driven across physical
workstations and validated on UEFI and BIOS KVM; they install from the signed
ISO, preinstalled QCOW2 VM image, and Arch/AUR paths. Both **Hyprland**
(default) and **Niri** are **supported** compositors; `labwc` remains planned.
**Server** and **Agents** remain planned until their install, runtime,
security, and acceptance work is complete.

Agents inherit Server and use a rootless Podman/systemd direction (`podman` and
`crun` in the core package set). The catalogue explicitly forbids the host
Docker socket and secrets in images. Hermes is the first workload target, not
the host architecture. Veasel (`veasel-code-bin` / `veasel-desktop-bin`, plus
`veasel-self-hosted` / `veasel node run` alongside rootless `podman`/`crun`) is
documented as the featured local-first V-native AI coding and agent runtime;
its official upstream AUR packages live in `veasel-labs/aur-package` and stay
outside the core Pacman package set (manual/opt-in install). Studio inherits
Desktop and records REAPER/yabridge as optional user-licensed integrations;
those packages and proprietary plugins are excluded from the core package set.

Every Studio package and optional integration carries `studioProvenance`
metadata: Arch source and package link, license identifiers and class,
install method, optional/opt-in state, and support maturity. The resolver
validates that metadata and exposes it as `packageProvenance` /
`optionalIntegrations` in its JSON output, so installer, CLI, and Shell
consumers never duplicate a package list. Provenance is auditable metadata,
not a support claim and never a software license grant. REAPER stays
proprietary and opt-in; yabridge is only a Wine compatibility layer for
Windows plugins the user obtained legally. AUR entries, if ever added, must
stay optional with manual install: no consumer executes AUR build recipes.

Studio workloads are composable. `studioApplications` maps stable
application IDs to packages, `studioSpecializations` defines the ten
user-facing specializations (Audio & Music Production through Custom
Selection), and `studioPlatformPackages` is the shared pro-audio platform
every selection builds on. Resolve a selection plan without installing
anything:

```sh
python3 scripts/resolve-edition.py studio \
  --specialization audio-music-production --application reaper
```

The plan is deterministic and versioned (`schemaVersion`): selected IDs,
the deduplicated package closure, and provenance for every package.
Proprietary applications in a specialization are reported under
`proprietaryOptInRequired` and only enter the package list when selected
explicitly by application ID. Experimental applications are flagged, and
reference-only entries (for example Penpot, which has no Arch package) fail
with an actionable error instead of falling back to a full workstation.
Manual-install applications (for example the experimental ArtCraft
Launcher) are reported under `manualOptInRequired` with their full
`manualProvenance`; they never enter the package list, not even when
selected explicitly, because no HorneroOS consumer installs them.
See `docs/studio-artcraft.md` for that entry's lifecycle.

Gaming extends Desktop and is a **supported** edition: it installs from the
signed ISO and Arch/AUR paths and is validated across physical workstations as
well as UEFI and BIOS KVM.
Its package layer carries the cross-vendor Mesa/Vulkan baseline, 32-bit
compat, GameMode and MangoHud; compositor choice and graphics experience
match Desktop. Steam is not in the gaming package set: it only enters
when explicitly selected by application ID (see below).
`gamingApplications` and `gamingSpecializations` mirror Studio's
composable model with six profiles: Desktop Gaming (the only default),
Handheld, Streaming, Multi-Launcher, VR (experimental), and Advanced
Compatibility. Steam is proprietary and opt-in: only an explicit
`--application steam` selects it. AUR entries stay manual and optional,
reference-only entries (Heroic, SteamVR) fail actionably, and every package
carries `gamingProvenance`. Resolve a plan without installing anything:

```sh
python3 scripts/resolve-edition.py gaming --specialization desktop-gaming
python3 scripts/resolve-edition.py gaming --application steam
```

Gaming plans record hardware intent only. No consumer derives a GPU vendor
driver from a PCI ID, and provenance is never a hardware-compatibility or
performance claim.

Post-install, `horneroctl gaming selection show|set` records the same
selection intent in `~/.config/hornero/gaming-selection.json` (validating
IDs fail-closed; recording installs nothing), and
`horneroctl gaming doctor [--json]` reports capability and readiness
only. The Control Center Gaming pane and the QA gaming gate consume
that single state source.

The shared base carries the filesystem, encryption, and GRUB tools needed by
the Calamares installation path across editions. Desktop also owns SDDM and the
Hornero greeter packages so the selected desktop composition can boot to its
configured login screen.

The desktop package set includes the providers used by its factory defaults:
Exo's `exo-open` launcher, Papirus icons, Qt6ct, and the Caskaydia Cove Nerd
and IBM Plex font families.

Niri exposes real event-driven compositor state and uses its native screencast
path through the GNOME portal backend, with GTK providing the fallback and file
chooser portal, over PipeWire. Labwc remains planned and is not offered as an
install choice. Package and feature maturity must stay tied to the integration
evidence, not just the presence of a package name.

The Calamares image builder generates a small `hornero-profile-*` package for
each installable composition. Its `/usr/lib/hornero/system-profile.json` file
records the resolved profile and catalogue revision for post-install
introspection; it does not define or duplicate package composition.

## Kernels, bootloaders, and capabilities

`kernels`, `bootloaders`, and `capabilities` are sibling catalogue maps and
the only source for installation choices; no installer or CLI duplicates
their package lists. Official Arch kernels are `linux` (the only default),
`linux-lts`, `linux-zen`, and `linux-hardened`; opt-in upstream CachyOS
kernels (Level 1 repository integration) are `linux-cachyos`,
`linux-cachyos-lts`, `linux-cachyos-bore`, `linux-cachyos-hardened`, and
`linux-cachyos-eac` (upstream-signed EAC Linux v2). Each kernel auto-adds
exactly its matching `-headers` package, and a second installed kernel can be
named fallback. Bootloaders are `grub` (UEFI and legacy BIOS) and
`systemd-boot` (UEFI only — never offered on BIOS, since it cannot boot
there). The resolver computes `espRecommendedMiB` as the bootloader base plus
a per-kernel allowance per additional kernel. Capabilities are composable
optional entries (packages plus systemd services): `bluetooth` (BlueZ stack
and `bluetooth.service`, on by default for desktop-derived editions, reusing
the `horneroctl hardware bluetooth doctor` contract), `printing`
(CUPS/SANE), `openssh` (on by default for Server/Agents), `snapshots` (Btrfs
snapshots via `snapper`, `snap-pac`, `grub-btrfs`, and `inotify-tools`, opt-in
for desktop-derived editions), and `developer`.

Resolve a full installation plan (`schemaVersion: 2`) without installing:

```sh
python3 scripts/resolve-edition.py desktop --installation \
  --kernel linux --kernel linux-lts --primary-kernel linux \
  --fallback-kernel linux-lts --bootloader systemd-boot \
  --capability printing --capability developer
```

Incompatibilities fail before any package list is produced: an empty or
duplicated kernel set, a primary/fallback kernel outside the installed
set, systemd-boot on BIOS, a capability on an edition it does not apply
to, and unknown kernel/bootloader/capability IDs. Proprietary NVIDIA on
`linux-hardened` (or with multiple kernels) resolves to the DKMS module
rule and emits a `planWarnings` entry instead of failing. LUKS
(`--encryption luks`) stays orthogonal to bootloader choice. The legacy
`resolve_edition()` presets (Desktop/Studio/Gaming) are unchanged;
`resolve_installation()` layers these choices on top of them.

## Studio audio and performance modes

`studioAudioModes` defines Balanced (the only default), Low Latency, and
Advanced modes. Low Latency and Advanced require explicit opt-in, may be
calibrated per interface in Advanced, and always restore the exact previous
rate/quantum/device state on disable, error, logout, or reboot. Quantum is a
scheduling period, never physical round-trip latency, and no consumer may
present it as such. `studioPerformanceMode` is a temporary, opt-in mode that
reuses power-profiles-daemon and restores the previous power profile on
timeout, cancellation, error, or reboot. Neither contract ever forces an RT
kernel, IRQ tuning, CPU governor, GPU tuning, I/O scheduler, or
privilege-policy change.
