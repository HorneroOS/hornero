# Declarative Rootless Devbox Environments (`horneroctl devbox`)

`horneroctl devbox` manages reproducible, rootless per-project container
environments backed by rootless Podman (with optional `distrobox` detection).
Every Hornero-managed devbox carries the `io.hornero.devbox=true` label so
inspection, attach, and removal stay strictly scoped to Hornero devboxes and
never touch unrelated user containers.

## Commands

### Read-only inspection

All read-only subcommands emit the standard `horneroctl` `--json` envelope and
never mutate containers or host files:

```sh
horneroctl devbox doctor --json
horneroctl devbox list --json
horneroctl devbox status mybox --json
```

- `devbox doctor`: verifies rootless `podman` availability (`podman info`),
  `/etc/subuid` and `/etc/subgid` subordinate ID mappings for the current user,
  optional `distrobox` presence, and absence of host Docker socket passthrough.
- `devbox list`: lists `io.hornero.devbox=true` containers with name, image,
  status, and bound workspace path.
- `devbox status <name>`: validates `<name>`, inspects the container via
  `podman inspect` (refusing unlabeled containers), and reports state, image,
  mounts, and exported host shims in `~/.local/bin` or container metadata.

### Declarative mutations

`create` and `remove` default to dry-run proposal mode unless `--yes` is
explicitly passed. Subprocess invocations pass literal argv arrays through
`execx` with no shell interpolation.

```sh
horneroctl devbox create mybox --image archlinux:latest --workspace . --init-packages git,neovim
horneroctl devbox create mybox --image archlinux:latest --workspace . --init-packages git,neovim --yes
horneroctl devbox enter mybox --dry-run
horneroctl devbox enter mybox
horneroctl devbox remove mybox --yes
```

- `devbox create`: validates the container name (`[a-zA-Z0-9][a-zA-Z0-9_.-]*`),
  image reference, workspace path, and `--init-packages` list; rejects
  `--privileged` and any host Docker socket (`docker.sock`) mount attempt;
  builds rootless `podman run` (`--userns=keep-id`,
  `--security-opt no-new-privileges:true`, `--label io.hornero.devbox=true`,
  workspace bind mount) and an optional shell-free `podman exec` package
  install step.
- `devbox enter`: prints the exact `podman exec -it` argv under `--dry-run`, or
  verifies `io.hornero.devbox=true` and attaches interactively.
- `devbox remove`: verifies `io.hornero.devbox=true` via `podman inspect` before
  removing and refuses to delete unlabeled containers.

## Security Boundary

- **Rootless Podman vs. Bubblewrap (`agent run --sandbox`)**:
  - `horneroctl devbox` isolates project toolchains and dependencies inside a
    rootless Podman user namespace (`--userns=keep-id`) with
    `no-new-privileges` and an explicit workspace bind mount. It is intended for
    reproducible developer environments rather than adversarial confinement.
  - `horneroctl agent run --sandbox` confines external coding agents on the
    host inside a Bubblewrap (`bwrap`) filesystem/IPC/PID/UTS cage with an
    ephemeral `$HOME` tmpfs that masks `~/.ssh`, `~/.gnupg`, `~/.aws`,
    `~/.config/gh`, and browser profiles (and optionally `--unshare-net`).
- **Not VM-level isolation**:
  - Rootless Podman containers share the host Linux kernel and syscall surface.
    Do not treat a rootless devbox as a VM-level security boundary or a
    hardened sandbox for untrusted binaries; use KVM/QEMU (`horneroctl
    playground`) when hardware-virtualized kernel isolation is required.
- **Forbidden escalations**:
  - `--privileged` and host Docker socket mounts (`/var/run/docker.sock` /
    `docker.sock`, `hostDockerSocket: forbidden` in `editions/catalogue.yaml`)
    are rejected in both CLI parsing and core domain validation.
