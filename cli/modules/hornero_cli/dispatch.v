module hornero_cli

import hornero_core
import os

// Deferred groups (locked in docs/cli-architecture.md, no verified backend yet,
// so no leaves here): device (monitors/compositor needs a pinned IPC path
// first), system, and setup (installer-owned namespace). The hardware surfaces (brightness, battery, mic, keyboard, network) ship
// under `hardware` instead, delegating to the same backend CLIs.
// Batch 1 ships
// `package check|updates`, `backup list|schedule`, and `config snapshot`;
// batch 2 ships `config default-apps list`, `config materialize`, and
// `config gui`. R1 (lifecycle +
// privileged) adds `shell start|stop|restart|logs`, `package
// upgrade|deps`, `backup create|restore`, `config default-apps set`,
// and `hypr plugins install`. Still deferred: `shell config` (needs a
// pinned merge backend), backup cron
// install (interactive by design), and the horneroctl config default-apps
// gui/info/type modes (interactive).
// Each future leaf needs the same treatment as below: a verified backend,
// core result + dispatch + help with Examples + unit tests, and
// --json/--quiet/--dry-run semantics per cli/AGENTS.md.
const known_commands = ['version', 'doctor', 'compositor', 'shell', 'appearance', 'config', 'package',
	'update', 'backup', 'power', 'lock', 'hypr', 'displays', 'plugin', 'hardware', 'audio', 'completion',
	'welcome', 'mode', 'wallpaper', 'capture', 'apps', 'store', 'system', 'assistant', 'studio',
	'gaming', 'bluetooth', 'recovery', 'kernel', 'repo', 'perf', 'security', 'boot', 'agent', 'github',
	'profile', 'nest', 'playground', 'presenter', 'devbox', 'help']

// dispatch is the testable entry point: it returns the process exit code and
// never calls exit() itself. cmd/agent entry maps the return to exit(code).
pub fn dispatch(args []string) int {
	mut argv := []string{}
	if args.len > 1 {
		argv = args[1..].clone()
	}
	mode, rest := split_globals(argv)
	// --json/--quiet never get Signal styling, not even on help text.
	if mode != .human {
		os.setenv(style_plain_env, '1', true)
	}
	defer {
		os.unsetenv(style_plain_env)
	}
	if rest.len == 0 {
		print_human(root_help())
		return 0
	}
	first := rest[0]
	if first in ['-h', '--help', 'help'] {
		if rest.len >= 2 {
			mut h := if rest.len >= 3 { command_help(rest[1] + ' ' + rest[2]) } else { '' }
			if h.len == 0 {
				h = command_help(rest[1])
			}
			if h.len == 0 {
				if mode != .quiet {
					eprintln_human("Unknown command: ${rest[1]}\nRun 'horneroctl help' for usage.")
				}
				return 1
			}
			print_human(h)
			return 0
		}
		print_human(root_help())
		return 0
	}
	if first in ['-V', '--version', 'version'] {
		extra := rest[1..].filter(it !in ['--json', '--quiet', '-h', '--help'])
		if extra.len > 0 {
			return render_error(hornero_core.err_usage('version.usage', 'unexpected argument: ${extra[0]}.\nExample: horneroctl version'), mode)
		}
		if wants_help(rest) {
			print_human(command_help('version'))
			return 0
		}
		return render(hornero_core.version_result(), mode)
	}
	if first !in known_commands {
		if first.starts_with('-') {
			return render_error(hornero_core.err_usage('flag.unknown', "unknown flag: ${first}.\nRun 'horneroctl --help' for usage."),
				mode)
		}
		if mode == .json {
			return render_error(hornero_core.err_usage('${first}.unknown', "unknown command: ${first}.\nRun 'horneroctl help' for usage."), mode)
		}
		if mode != .quiet {
			eprintln_human("Unknown command: ${first}\nRun 'horneroctl help' for usage.")
		}
		return 2
	}
	if wants_help(rest) {
		// Prefer the nested help (`config snapshot --help` prints the
		// snapshot text the path safety tests inspect); fall back
		// to the group help when no nested text exists, preserving the
		// old output for leaf paths like `power lock --help`.
		if rest.len > 2 {
			nested := command_help(first + ' ' + rest[1])
			if nested.len > 0 {
				print_human(nested)
				return 0
			}
		}
		print_human(command_help(first))
		return 0
	}
	return match first {
		'doctor' {
			run_doctor_cmd(rest[1..], mode)
		}
		'compositor' {
			run_compositor_cmd(rest[1..], mode)
		}
		'shell' {
			run_shell(rest[1..], mode)
		}
		'appearance' {
			run_appearance(rest[1..], mode)
		}
		'config' {
			run_config(rest[1..], mode)
		}
		'package' {
			run_package(rest[1..], mode)
		}
		'update' {
			run_update_cmd(rest[1..], mode)
		}
		'backup' {
			run_backup(rest[1..], mode)
		}
		'power' {
			run_power(rest[1..], mode)
		}
		'lock' {
			run_lock(rest[1..], mode)
		}
		'hypr' {
			run_hypr(rest[1..], mode)
		}
		'displays' {
			run_displays(rest[1..], mode)
		}
		'plugin' {
			run_plugin(rest[1..], mode)
		}
		'hardware' {
			run_hardware(rest[1..], mode)
		}
		'audio' {
			run_audio(rest[1..], mode)
		}
		'bluetooth' {
			run_bluetooth(rest[1..], mode)
		}
		'completion' {
			run_completion(rest[1..], mode)
		}
		'welcome' {
			run_welcome(rest[1..], mode)
		}
		'wallpaper' {
			run_wallpaper(rest[1..], mode)
		}
		'capture' {
			run_capture(rest[1..], mode)
		}
		'apps' {
			run_apps(rest[1..], mode)
		}
		'store' {
			run_store(rest[1..], mode)
		}
		'system' {
			run_system(rest[1..], mode)
		}
		'studio' {
			run_studio(rest[1..], mode)
		}
		'gaming' {
			run_gaming(rest[1..], mode)
		}
		'mode' {
			run_mode(rest[1..], mode)
		}
		'recovery' {
			run_recovery(rest[1..], mode)
		}
		'kernel' {
			run_kernel(rest[1..], mode)
		}
		'repo' {
			run_repo(rest[1..], mode)
		}
		'perf' {
			run_perf(rest[1..], mode)
		}
		'security' {
			run_security(rest[1..], mode)
		}
		'boot' {
			run_boot(rest[1..], mode)
		}
		'assistant' {
			run_assistant(rest[1..], mode)
		}
		'agent' {
			run_agent(rest[1..], mode)
		}
		'github' {
			run_github(rest[1..], mode)
		}
		'profile' {
			run_profile(rest[1..], mode)
		}
		'nest' {
			run_nest(rest[1..], mode)
		}
		'playground' {
			run_playground(rest[1..], mode)
		}
		'presenter' {
			run_presenter(rest[1..], mode)
		}
		'devbox' {
			run_devbox(rest[1..], mode)
		}
		'help' {
			print_human(root_help())
			0
		}
		else {
			render_error(hornero_core.err_user('command.unknown', 'Unknown command: ${first}'),
				mode)
		}
	}
}

fn run_system(args []string, mode hornero_core.RenderMode) int {
	if args.len == 0 || args[0] != 'info' {
		return render_error(hornero_core.err_usage('system.usage', 'expected info.\nExample: horneroctl system info --json'),
			mode)
	}
	if args.len > 1 {
		return render_error(hornero_core.err_usage('system.usage', 'unexpected argument: ${args[1]}.\nExample: horneroctl system info'),
			mode)
	}
	return render(hornero_core.system_profile_result(), mode)
}

fn run_compositor_cmd(args []string, mode hornero_core.RenderMode) int {
	leaf := parse_compositor_cmd(args) or {
		return render_error(hornero_core.err_usage('compositor.usage', err.msg()), mode)
	}
	if leaf == 'rules' {
		opts := parse_compositor_rules_cmd(args[1..]) or {
			return render_error(hornero_core.err_usage('compositor.usage', err.msg()), mode)
		}
		// No explicit --compositor: use detected backend when known.
		mut comp := opts.compositor
		if args.len < 2 || !args.join(' ').contains('--compositor') {
			det := hornero_core.detect_compositor_detailed()
			if det.kind != .unknown {
				comp = det.backend()
			}
		}
		return render(hornero_core.compositor_rules_result(hornero_core.CompositorRulesOptions{
			action:     opts.action
			compositor: comp
			file:       opts.file
			matcher:    opts.matcher
			effect:     opts.effect
			index:      opts.index
			dry_run:    opts.dry_run
			yes:        opts.yes
		}), mode)
	}
	if leaf == 'keybinds' {
		opts := parse_compositor_keybinds_cmd(args[1..]) or {
			return render_error(hornero_core.err_usage('compositor.usage', err.msg()), mode)
		}
		mut comp2 := opts.compositor
		if !args.join(' ').contains('--compositor') {
			det := hornero_core.detect_compositor_detailed()
			if det.kind != .unknown {
				comp2 = det.backend()
			}
		}
		return render(hornero_core.compositor_keybinds_result(hornero_core.CompositorKeybindsOptions{
			action:     opts.action
			compositor: comp2
			file:       opts.file
			combo:      opts.combo
			command:    opts.command
			index:      opts.index
			dry_run:    opts.dry_run
			yes:        opts.yes
		}), mode)
	}
	return render(hornero_core.compositor_detect_result(), mode)
}

fn run_doctor_cmd(args []string, mode hornero_core.RenderMode) int {
	opts := parse_doctor_cmd(args) or {
		return render_error(hornero_core.err_usage('doctor.usage', err.msg()), mode)
	}
	return render(hornero_core.doctor_cmd_result(opts), mode)
}

fn run_update_cmd(args []string, mode hornero_core.RenderMode) int {
	opts := parse_update_cmd(args) or {
		return render_error(hornero_core.err_usage('update.usage', err.msg()), mode)
	}
	return render(hornero_core.update_report(opts), mode)
}

fn run_package(args []string, mode hornero_core.RenderMode) int {
	opts := parse_package_cmd(args) or {
		return render_error(hornero_core.err_usage('package.usage', err.msg()), mode)
	}
	if opts.leaf == 'history' {
		return render(hornero_core.package_history_report(), mode)
	}
	if opts.leaf == 'upgrade' {
		return render(hornero_core.package_upgrade_report(hornero_core.PackageUpgradeOptions{
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.leaf == 'repair' {
		return render(hornero_core.package_repair_report(hornero_core.PackageUpgradeOptions{
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.leaf == 'deps' {
		deps := hornero_core.PackageDepsOptions{
			optional:   opts.optional
			install:    opts.install
			dry_run:    opts.dry_run
			yes:        opts.yes
			compositor: opts.compositor
		}
		if opts.install {
			return render(hornero_core.package_deps_install_report(deps), mode)
		}
		return render(hornero_core.package_deps_check_report(deps), mode)
	}
	check := hornero_core.PackageCheckOptions{
		dry_run: opts.dry_run
	}
	if opts.leaf == 'updates' {
		return render(hornero_core.package_updates_report(check), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.package_status_report(check), mode)
	}
	return render(hornero_core.package_check_report(check), mode)
}

fn run_backup(args []string, mode hornero_core.RenderMode) int {
	opts := parse_backup_cmd(args) or {
		return render_error(hornero_core.err_usage('backup.usage', err.msg()), mode)
	}
	if opts.leaf == 'schedule' {
		return render(hornero_core.backup_schedule_report(), mode)
	}
	if opts.leaf == 'create' {
		return render(hornero_core.backup_create_report(hornero_core.BackupCreateOptions{
			name:    opts.id
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.leaf == 'restore' {
		return render(hornero_core.backup_restore_report(hornero_core.BackupRestoreOptions{
			id:      opts.id
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	return render(hornero_core.backup_list_report(), mode)
}

fn run_power(args []string, mode hornero_core.RenderMode) int {
	opts := parse_power_cmd(args) or {
		return render_error(hornero_core.err_usage('power.usage', err.msg()), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.power_status_report(), mode)
	}
	return render(hornero_core.power_action_report(hornero_core.PowerActionOptions{
		action:  opts.leaf
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_lock(args []string, mode hornero_core.RenderMode) int {
	opts := parse_lock_cmd(args) or {
		return render_error(hornero_core.err_usage('lock.usage', err.msg()), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.lock_status_report(), mode)
	}
	if opts.leaf == 'update' {
		return render(hornero_core.lock_update_report(hornero_core.LockUpdateOptions{
			wallpaper: opts.path
			dim:       opts.dim
			blur:      opts.blur
			pixel:     opts.pixel
			dry_run:   opts.dry_run
			yes:       opts.yes
		}), mode)
	}
	return render(hornero_core.lock_now_report(hornero_core.LockNowOptions{
		dry_run: opts.dry_run
		yes:     opts.yes
		effect:  opts.effect
	}), mode)
}

fn run_completion(args []string, mode hornero_core.RenderMode) int {
	if args.len == 0 {
		return render_error(hornero_core.err_usage('completion.usage', 'missing shell.\nExample: horneroctl completion bash'),
			mode)
	}
	match args[0] {
		'bash' {
			print(bash_completion())
			return 0
		}
		'zsh' {
			print(zsh_completion())
			return 0
		}
		'fish' {
			print(fish_completion())
			return 0
		}
		else {
			return render_error(hornero_core.err_user('completion.unknown', 'unknown shell: ${args[0]} (bash, zsh, fish).\nExample: horneroctl completion bash'),
				mode)
		}
	}
}
