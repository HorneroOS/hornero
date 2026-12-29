module hornero_cli

import hornero_core

pub const devbox_verbs = ['doctor', 'list', 'status', 'create', 'enter', 'remove']

pub struct DevboxCmdOptions {
pub:
	verb          string
	name          string
	image         string
	workspace     string
	init_packages []string
	extra_mounts  []string
	privileged    bool
	dry_run       bool
	yes           bool
}

fn devbox_flag_val(args []string, i int, flag string, example string) !(string, int) {
	a := args[i]
	if a.contains('=') {
		v := a.all_after('=')
		if v == '' {
			return error('${flag} needs a value.\nExample: ${example}')
		}
		return v, i + 1
	}
	if i + 1 >= args.len {
		return error('${flag} needs a value.\nExample: ${example}')
	}
	return args[i + 1], i + 2
}

fn devbox_flag_name(a string) string {
	return if a.contains('=') { a.all_before('=') } else { a }
}

// parse_devbox_cmd parses arguments for `horneroctl devbox <subcommand>`.
pub fn parse_devbox_cmd(args []string) !DevboxCmdOptions {
	if args.len == 0 {
		return error('missing devbox subcommand (${devbox_verbs.join(', ')}).\nExample: horneroctl devbox doctor --json')
	}
	verb := args[0]
	if verb !in devbox_verbs {
		return error('unknown devbox subcommand: ${verb} (expected: ${devbox_verbs.join(', ')}).\nExample: horneroctl devbox list --json')
	}

	mut name := ''
	mut image := ''
	mut workspace := ''
	mut init_packages := []string{}
	mut extra_mounts := []string{}
	mut privileged := false
	mut dry_run := false
	mut yes := false

	mut i := 1
	for i < args.len {
		a := args[i]
		flag := devbox_flag_name(a)
		if verb in ['doctor', 'list'] {
			if a.starts_with('-') {
				return error('unknown flag for devbox ${verb}: ${a}.\nExample: horneroctl devbox ${verb} --json')
			}
			return error('unexpected argument for devbox ${verb}: ${a}.\nExample: horneroctl devbox ${verb} --json')
		}
		if verb == 'status' {
			if a.starts_with('-') {
				return error('unknown flag for devbox status: ${a}.\nExample: horneroctl devbox status mybox --json')
			}
			if name == '' {
				name = a
				i++
				continue
			}
			return error('unexpected argument for devbox status: ${a}.\nExample: horneroctl devbox status mybox --json')
		}
		if verb == 'enter' {
			match flag {
				'--dry-run' {
					dry_run = true
					i++
				}
				else {
					if a.starts_with('-') {
						return error('unknown flag for devbox enter: ${a}.\nExample: horneroctl devbox enter mybox --dry-run')
					}
					if name == '' {
						name = a
						i++
						continue
					}
					return error('unexpected argument for devbox enter: ${a}.\nExample: horneroctl devbox enter mybox --dry-run')
				}
			}
			continue
		}
		if verb == 'remove' {
			match flag {
				'--dry-run' {
					dry_run = true
					i++
				}
				'--yes' {
					yes = true
					i++
				}
				else {
					if a.starts_with('-') {
						return error('unknown flag for devbox remove: ${a}.\nExample: horneroctl devbox remove mybox --dry-run')
					}
					if name == '' {
						name = a
						i++
						continue
					}
					return error('unexpected argument for devbox remove: ${a}.\nExample: horneroctl devbox remove mybox --dry-run')
				}
			}
			continue
		}
		// verb == 'create'
		match flag {
			'--dry-run' {
				dry_run = true
				i++
			}
			'--yes' {
				yes = true
				i++
			}
			'--privileged' {
				privileged = true
				i++
			}
			'--image' {
				v, next := devbox_flag_val(args, i, '--image', 'horneroctl devbox create mybox --image archlinux:latest --dry-run')!
				image = v
				i = next
			}
			'--workspace' {
				v, next := devbox_flag_val(args, i, '--workspace', 'horneroctl devbox create mybox --image archlinux:latest --workspace . --dry-run')!
				workspace = v
				i = next
			}
			'--init-packages' {
				v, next := devbox_flag_val(args, i, '--init-packages', 'horneroctl devbox create mybox --image archlinux:latest --init-packages git,neovim --dry-run')!
				pkgs := hornero_core.parse_devbox_init_packages_csv(v) or {
					return error('${err.msg()}\nExample: horneroctl devbox create mybox --image archlinux:latest --init-packages git,neovim --dry-run')
				}
				init_packages << pkgs
				i = next
			}
			'-v', '--volume', '--mount' {
				v, next := devbox_flag_val(args, i, flag, 'horneroctl devbox create mybox --image archlinux:latest --workspace . --dry-run')!
				extra_mounts << v
				i = next
			}
			else {
				if a.starts_with('-') {
					return error('unknown flag for devbox create: ${a}.\nExample: horneroctl devbox create mybox --image archlinux:latest --dry-run')
				}
				if name == '' {
					name = a
					i++
					continue
				}
				return error('unexpected argument for devbox create: ${a}.\nExample: horneroctl devbox create mybox --image archlinux:latest --dry-run')
			}
		}
	}

	if verb in ['status', 'enter', 'remove', 'create'] && name == '' {
		return error('missing devbox name.\nExample: horneroctl devbox ${verb} mybox')
	}
	if verb == 'create' && image == '' {
		return error('--image is required for devbox create.\nExample: horneroctl devbox create ${name} --image archlinux:latest --dry-run')
	}

	return DevboxCmdOptions{
		verb:          verb
		name:          name
		image:         image
		workspace:     workspace
		init_packages: init_packages
		extra_mounts:  extra_mounts
		privileged:    privileged
		dry_run:       dry_run
		yes:           yes
	}
}

fn run_devbox(args []string, mode hornero_core.RenderMode) int {
	opts := parse_devbox_cmd(args) or {
		return render_error(hornero_core.err_usage('devbox.usage', err.msg()), mode)
	}
	return match opts.verb {
		'doctor' {
			render(hornero_core.devbox_doctor_result(), mode)
		}
		'list' {
			render(hornero_core.devbox_list_result(), mode)
		}
		'status' {
			render(hornero_core.devbox_status_result(opts.name), mode)
		}
		'create' {
			render(hornero_core.devbox_create_result(hornero_core.DevboxCreateOptions{
				name:          opts.name
				image:         opts.image
				workspace:     opts.workspace
				init_packages: opts.init_packages
				extra_mounts:  opts.extra_mounts
				privileged:    opts.privileged
				dry_run:       opts.dry_run
				yes:           opts.yes
			}), mode)
		}
		'enter' {
			render(hornero_core.devbox_enter_result(opts.name, opts.dry_run), mode)
		}
		'remove' {
			render(hornero_core.devbox_remove_result(opts.name, opts.dry_run, opts.yes),
				mode)
		}
		else {
			render_error(hornero_core.err_usage('devbox.usage',
				'unknown devbox subcommand.\nExample: horneroctl devbox doctor --json'),
				mode)
		}
	}
}

fn devbox_command_help(name string) ?string {
	match name {
		'devbox' {
			return 'Usage: horneroctl devbox <doctor|list|status|create|enter|remove> [options]

Declarative, rootless Podman developer environments labeled with
${hornero_core.devbox_label}. Read-only inspection commands (doctor, list,
status) emit the standard --json envelope and never mutate state.
Mutating commands (create, remove) default to dry-run proposals unless
--yes is explicitly passed; --privileged and host Docker socket mounts
(docker.sock) are strictly forbidden.

Security boundary: devbox runs containers in a rootless Podman user
namespace (not VM-level isolation), separate from `agent run --sandbox`
(Bubblewrap host-filesystem cage). See docs/devbox.md.

  doctor              Verify rootless podman, subuid/subgid, distrobox, and no docker.sock passthrough
  list                List Hornero-managed devboxes (${hornero_core.devbox_label})
  status <name>       Inspect state, mounts, and exported host shims for one devbox
  create <name>       Preview or create a rootless devbox (--image, --workspace, --init-packages, --dry-run|--yes)
  enter <name>        Preview argv (--dry-run) or attach interactively to a Hornero devbox
  remove <name>       Preview or remove a Hornero-labeled devbox (refuses unlabeled containers)

Examples:
  horneroctl devbox doctor --json
  horneroctl devbox list --json
  horneroctl devbox status mybox --json
  horneroctl devbox create mybox --image archlinux:latest --workspace . --init-packages git,neovim --dry-run
  horneroctl devbox create mybox --image archlinux:latest --workspace . --yes
  horneroctl devbox enter mybox --dry-run
  horneroctl devbox remove mybox --yes
'
		}
		'devbox doctor' {
			return 'Usage: horneroctl devbox doctor [--json|--quiet]

Read-only checks: rootless podman availability, /etc/subuid and
/etc/subgid mappings for the current user, optional distrobox binary
presence, and absence of host Docker socket passthrough.

Examples:
  horneroctl devbox doctor
  horneroctl devbox doctor --json
'
		}
		'devbox list' {
			return 'Usage: horneroctl devbox list [--json|--quiet]

Read-only: list Hornero-managed rootless devboxes (filtered by label
${hornero_core.devbox_label}) with name, image, status, and workspace path.

Examples:
  horneroctl devbox list
  horneroctl devbox list --json
'
		}
		'devbox status' {
			return 'Usage: horneroctl devbox status <name> [--json|--quiet]

Read-only: inspect a Hornero-managed devbox via podman inspect and
report its state, image, mounts, and exported host shims under
~/.local/bin or container metadata. Refuses unlabeled containers.

Examples:
  horneroctl devbox status mybox
  horneroctl devbox status mybox --json
'
		}
		'devbox create' {
			return 'Usage: horneroctl devbox create <name> --image <ref> [--workspace <dir>] [--init-packages <list>] [--dry-run|--yes] [--json]

Declaratively preview (default / --dry-run) or create (--yes) a rootless
Podman devbox labeled ${hornero_core.devbox_label} with workspace volume mount
and optional init-packages command. Rejects invalid names, control chars,
--privileged, and host Docker socket mounts.

Examples:
  horneroctl devbox create mybox --image archlinux:latest --workspace .
  horneroctl devbox create mybox --image archlinux:latest --workspace . --init-packages git,neovim --dry-run
  horneroctl devbox create mybox --image archlinux:latest --workspace . --yes
'
		}
		'devbox enter' {
			return 'Usage: horneroctl devbox enter <name> [--dry-run] [--json]

Print the exact podman exec argv under --dry-run, or attach
interactively to a running Hornero-labeled devbox.

Examples:
  horneroctl devbox enter mybox --dry-run
  horneroctl devbox enter mybox
'
		}
		'devbox remove' {
			return 'Usage: horneroctl devbox remove <name> [--dry-run|--yes] [--json]

Preview (default / --dry-run) or remove (--yes) a Hornero-managed devbox.
Verifies label ${hornero_core.devbox_label} via podman inspect before removing and
refuses to delete unlabeled containers.

Examples:
  horneroctl devbox remove mybox
  horneroctl devbox remove mybox --dry-run
  horneroctl devbox remove mybox --yes
'
		}
		else {
			return none
		}
	}
}
