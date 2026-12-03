module hornero_core

import os

// Privileged package backend: system upgrade plus dependency check and
// install, ported from `horneroctl package upgrade` (31 lines) and
// `horneroctl package deps` (222 lines).
//
// - `upgrade` runs the full system upgrade through polkit
//   (`pkexec pacman -Syu`). Interactive system upgrades may use AUR helpers
//   (yay/trizen/...) with a `sudo pacman -Syyuu` fallback; here pacman
//   is pinned and polkit is required: without pkexec the command fails
//   with guidance instead of falling back to sudo.
// - `deps` checks the common CLI/shell requirements and one selected
//   compositor runtime (plus dev/media/AI groups with --optional) using PATH
//   and package-owned service executable checks.
//   (no execution, CI-hermetic), and installs the missing ones via
//   `pkexec pacman -S --needed` (repo packages) plus `paru -S --needed`
//   (AUR-only packages, user-level through the selected AUR helper).
//   chezmoi installs from the repos from declared repositories.
//
// Mutations need --yes; --dry-run only previews.

// resolve_pkexec_bin locates pkexec (polkit privilege). Override with
// HORNERO_PKEXEC_BIN.
pub fn resolve_pkexec_bin() string {
	env := os.getenv('HORNERO_PKEXEC_BIN')
	if env.len > 0 {
		return env
	}
	return find_on_path('pkexec')
}

// resolve_pacman_bin locates pacman. Override with HORNERO_PACMAN_BIN.
pub fn resolve_pacman_bin() string {
	env := os.getenv('HORNERO_PACMAN_BIN')
	if env.len > 0 {
		return env
	}
	return find_on_path('pacman')
}

// resolve_paru_bin locates the AUR helper (unified with resolve_aur_helper_bin:
// HORNERO_PARU_BIN -> HORNERO_AUR_HELPER_BIN -> yay -> paru).
pub fn resolve_paru_bin() string {
	env := os.getenv('HORNERO_PARU_BIN')
	if env.len > 0 {
		return env
	}
	return resolve_aur_helper_bin()
}

fn pkexec_or_fail(leaf string, dry_run bool) !string {
	bin := resolve_pkexec_bin()
	if bin.len == 0 {
		if dry_run {
			return 'pkexec'
		}
		return error('pkexec not found: system upgrades need polkit. Install polkit, then retry.\nExample: horneroctl package ${leaf} --dry-run')
	}
	return bin
}

fn pacman_or_fail(leaf string, dry_run bool) !string {
	bin := resolve_pacman_bin()
	if bin.len == 0 {
		if dry_run {
			return 'pacman'
		}
		return error('pacman not found. This command requires an Arch-based system.\nExample: horneroctl package ${leaf} --dry-run')
	}
	return bin
}

pub struct PackageUpgradeOptions {
pub:
	dry_run bool
	yes     bool
}

// PkexecContext captures whether privilege elevation via pkexec can prompt
// interactively (controlling TTY or desktop Polkit agent) or is already root.
pub struct PkexecContext {
pub:
	is_root         bool
	has_tty         bool
	has_display     bool
	pkexec_override bool
}

// probe_pkexec_context inspects the current process elevation environment.
// HORNERO_FORCE_NO_TTY=1 forces non-TTY detection for deterministic tests.
pub fn probe_pkexec_context() PkexecContext {
	force_no_tty := os.getenv('HORNERO_FORCE_NO_TTY') == '1'
	return PkexecContext{
		is_root:         os.geteuid() == 0
		has_tty:         !force_no_tty && os.is_atty(0) > 0
		has_display:     os.getenv('DISPLAY').len > 0 || os.getenv('WAYLAND_DISPLAY').len > 0
		pkexec_override: os.getenv('HORNERO_PKEXEC_BIN').len > 0
	}
}

// pkexec_elevation_blocker_result returns a structured failure when non-root
// pkexec elevation is attempted without a TTY or Polkit desktop session.
pub fn pkexec_elevation_blocker_result(ctx PkexecContext, cmd string, example_cmd string) ?CommandResult {
	if ctx.is_root || ctx.pkexec_override || ctx.has_tty || ctx.has_display {
		return none
	}
	reason := 'non-interactive session without a controlling TTY or Polkit desktop session (DISPLAY/WAYLAND_DISPLAY unset)'
	sudo_hint := 'sudo ${example_cmd}'
	hint := 'Run with `${sudo_hint}` or inside an interactive desktop session with a Polkit authentication agent.'
	msg := 'cannot elevate privileges via pkexec: ${reason}.\nHint: ${hint}'
	return fail_result_data(cmd, msg, {
		'error_code':       'elevation.no_tty_or_polkit'
		'elevation_method': 'pkexec'
		'reason':           reason
		'sudo_hint':        sudo_hint
		'hint':             hint
	})
}

// is_pkexec_elevation_failure detects pkexec authentication/TTY failures
// (e.g. exit 127 with "/dev/tty: No such device or address" or missing Polkit agent).
pub fn is_pkexec_elevation_failure(exit_code int, output string) bool {
	if output.contains('/dev/tty: No such device or address')
		|| output.contains('No authentication agent')
		|| output.contains('No session for cookie')
		|| output.contains('Error executing command as another user: Not authorized') {
		return true
	}
	if exit_code == 127 && (output.contains('/dev/tty')
		|| output.contains('polkit')
		|| output.contains('pkexec')
		|| output.contains('Authorization')
		|| output.contains('Not authorized')
		|| output.trim_space().len == 0) {
		return true
	}
	return false
}

// pkexec_failure_result maps a pkexec TTY/Polkit failure report into a
// structured CommandResult recommending `sudo horneroctl ...` or a desktop session.
pub fn pkexec_failure_result(cmd string, example_cmd string, rep ExecReport) ?CommandResult {
	if rep.ok || !is_pkexec_elevation_failure(rep.exit_code, rep.output) {
		return none
	}
	reason := if rep.output.len > 0 {
		'pkexec failed (exit ${rep.exit_code}): ${rep.output}'
	} else {
		'pkexec failed (exit ${rep.exit_code}) without a controlling TTY or Polkit agent'
	}
	sudo_hint := 'sudo ${example_cmd}'
	hint := 'Run with `${sudo_hint}` or inside an interactive desktop session with a Polkit authentication agent.'
	msg := 'cannot elevate privileges via pkexec: ${reason}.\nHint: ${hint}'
	return fail_result_data(cmd, msg, {
		'error_code':       'elevation.no_tty_or_polkit'
		'elevation_method': 'pkexec'
		'exit_code':        rep.exit_code.str()
		'reason':           reason
		'sudo_hint':        sudo_hint
		'hint':             hint
	})
}

fn resolve_pkexec_for_exec(cmd string, leaf string, example_cmd string, dry_run bool) (string, ?CommandResult) {
	if !dry_run && os.geteuid() == 0 && os.getenv('HORNERO_PKEXEC_BIN').len == 0 {
		return '', none
	}
	pkexec := pkexec_or_fail(leaf, dry_run) or {
		return '', fail_result(cmd, err.msg())
	}
	if !dry_run {
		if blocked := pkexec_elevation_blocker_result(probe_pkexec_context(), cmd, example_cmd) {
			return '', blocked
		}
	}
	return pkexec, none
}

fn build_privileged_exec(pkexec string, prog string, args []string) (string, []string) {
	if pkexec.len == 0 {
		return prog, args
	}
	mut wrapped := [prog]
	wrapped << args
	return pkexec, wrapped
}

// package_upgrade_report implements `package upgrade` (privileged):
// the full system upgrade via polkit. Mutating: needs --yes;
// --dry-run only previews.
pub fn package_upgrade_report(opts PackageUpgradeOptions) CommandResult {
	if !opts.yes && !opts.dry_run {
		return fail_result('package upgrade', 'refusing to upgrade the system without --yes (preview with --dry-run).\nExample: horneroctl package upgrade --dry-run')
	}
	pkexec, elev_err := resolve_pkexec_for_exec('package upgrade', 'upgrade', 'horneroctl package upgrade --yes',
		opts.dry_run)
	if err_res := elev_err {
		return err_res
	}
	pacman := pacman_or_fail('upgrade', opts.dry_run) or {
		return fail_result('package upgrade', err.msg())
	}
	if !opts.dry_run {
		blocker := upgrade_preflight_blocker()
		if blocker.len > 0 {
			return fail_result('package upgrade', 'preflight refused: ${blocker}')
		}
	}
	exec_prog, exec_args := build_privileged_exec(pkexec, pacman, ['-Syu'])
	rep := run_exec(ExecSpec{
		prog:    exec_prog
		args:    exec_args
		dry_run: opts.dry_run
	})
	if opts.dry_run {
		warnings := upgrade_preflight_warnings()
		warning_line := if warnings.len > 0 { '\nWarnings: ${warnings.join('; ')}' } else { '' }
		return ok_result('package upgrade', 'would run: ${rep.command_line}\nPrivilege: polkit (pkexec). AUR-helper flows (yay -Syu) stay manual.${warning_line}',
			{
				'command_line': rep.command_line
				'dry_run':      'true'
			})
	}
	record_update_history('upgrade', rep.ok, rep.command_line)
	if rep.ok {
		needs_reboot, reboot_reason := reboot_required()
		mut data := {
			'command_line': rep.command_line
		}
		mut message := rep.output
		if needs_reboot {
			data['reboot_required'] = 'true'
			data['reboot_reason'] = reboot_reason
			message = '${message}\nReboot required: ${reboot_reason}'
		}
		return ok_result('package upgrade', message, data)
	}
	if elev_fail := pkexec_failure_result('package upgrade', 'horneroctl package upgrade --yes', rep) {
		return elev_fail
	}
	return fail_result('package upgrade', 'backend failed (exit ${rep.exit_code}):\n${rep.output}')
}

// package_repair_report implements `package repair` (privileged):
// coherent full-upgrade repair (`pacman -Syu` + `mkinitcpio -P` + bootloader
// sync when applicable). Never performs partial upgrades.
pub fn package_repair_report(opts PackageUpgradeOptions) CommandResult {
	cmd := 'package repair'
	if !opts.yes && !opts.dry_run {
		return fail_result(cmd, 'refusing to run coherent system repair without --yes (preview with --dry-run).\nExample: horneroctl package repair --dry-run')
	}
	pkexec, elev_err := resolve_pkexec_for_exec(cmd, 'repair', 'horneroctl package repair --yes',
		opts.dry_run)
	if err_res := elev_err {
		return err_res
	}
	pacman := pacman_or_fail('repair', opts.dry_run) or { return fail_result(cmd, err.msg()) }
	boot_dir := os.getenv_opt('HORNERO_BOOT_DIR') or { '/boot' }
	bootloader := detect_bootloader_kind(boot_dir)
	mk_prog := resolve_mkinitcpio_bin()
	mk_bin := if mk_prog.len > 0 { mk_prog } else { 'mkinitcpio' }
	pac_prog, pac_args := build_privileged_exec(pkexec, pacman, ['-Syu'])
	mk_exec, mk_args := build_privileged_exec(pkexec, mk_bin, ['-P'])
	mut planned := [
		command_line(pac_prog, pac_args),
		command_line(mk_exec, mk_args),
	]
	mut gb_bin := 'grub-mkconfig'
	mut g_prog := ''
	mut g_args := []string{}
	if bootloader == 'grub' {
		gb := resolve_grub_mkconfig_bin()
		if gb.len > 0 {
			gb_bin = gb
		}
		g_prog, g_args = build_privileged_exec(pkexec, gb_bin, ['-o', '${boot_dir}/grub/grub.cfg'])
		planned << command_line(g_prog, g_args)
	}
	if opts.dry_run {
		return ok_result(cmd, 'Dry run coherent repair (full sync, never partial upgrade):\n  - ${planned.join('\n  - ')}',
			{
				'dry_run':       'true'
				'bootloader':    bootloader
				'command_line':  planned.join(' && ')
				'rollback_mode': recovery_rollback_mode(recovery_probe())
			})
	}
	if mk_prog.len == 0 {
		return fail_result(cmd, 'mkinitcpio not found on PATH; cannot complete initramfs repair')
	}
	if bootloader == 'grub' && resolve_grub_mkconfig_bin().len == 0 {
		return fail_result(cmd, 'grub-mkconfig not found on PATH; cannot regenerate GRUB configuration')
	}
	blocker := upgrade_preflight_blocker()
	if blocker.len > 0 {
		return fail_result(cmd, 'preflight refused: ${blocker}')
	}
	rep := run_exec(ExecSpec{
		prog: pac_prog
		args: pac_args
	})
	record_update_history('repair', rep.ok, rep.command_line)
	if !rep.ok {
		if elev_fail := pkexec_failure_result(cmd, 'horneroctl package repair --yes', rep) {
			return elev_fail
		}
		return fail_result(cmd, 'repair pacman -Syu failed (exit ${rep.exit_code}):\n${rep.output}')
	}
	mk_rep := run_exec(ExecSpec{
		prog: mk_exec
		args: mk_args
	})
	if !mk_rep.ok {
		if elev_fail := pkexec_failure_result(cmd, 'horneroctl package repair --yes', mk_rep) {
			return elev_fail
		}
		return fail_result(cmd, 'repair mkinitcpio -P failed (exit ${mk_rep.exit_code}):\n${mk_rep.output}')
	}
	if bootloader == 'grub' {
		g_rep := run_exec(ExecSpec{
			prog: g_prog
			args: g_args
		})
		if !g_rep.ok {
			if elev_fail := pkexec_failure_result(cmd, 'horneroctl package repair --yes',
				g_rep)
			{
				return elev_fail
			}
			return fail_result(cmd, 'repair grub-mkconfig failed (exit ${g_rep.exit_code}):\n${g_rep.output}')
		}
	}
	return ok_result(cmd, 'Coherent full-upgrade sync, mkinitcpio -P, and bootloader repair completed.\n${rep.output}',
		{
			'command_line':  planned.join(' && ')
			'bootloader':    bootloader
			'rollback_mode': recovery_rollback_mode(recovery_probe())
		})
}

// DepEntry is one pinned dependency: the command to probe plus the
// package that provides it (repo `pkg`, or AUR-only `aur`).
struct DepEntry {
	check string
	pkg   string
	aur   string
	group string
}

fn package_dep_table_for_compositor(optional bool, compositor string) []DepEntry {
	mut deps := [
		DepEntry{'git', 'git', '', 'core'},
		DepEntry{'curl', 'curl', '', 'core'},
		DepEntry{'wget', 'wget', '', 'core'},
		DepEntry{'chezmoi', 'chezmoi', '', 'core'},
		DepEntry{'zsh', 'zsh', '', 'core'},
		DepEntry{'quickshell', 'quickshell', '', 'wayland'},
		DepEntry{'cliphist', 'cliphist', '', 'wayland'},
		DepEntry{'xdg-desktop-portal', 'xdg-desktop-portal', '', 'wayland'},
	]
	if compositor == 'niri' {
		deps << [
			DepEntry{'niri', 'niri', '', 'wayland'},
			DepEntry{'xwayland-satellite', 'xwayland-satellite', '', 'wayland'},
			DepEntry{'xdg-desktop-portal-gnome', 'xdg-desktop-portal-gnome', '', 'wayland'},
			DepEntry{'xdg-desktop-portal-gtk', 'xdg-desktop-portal-gtk', '', 'wayland'},
		]
	} else {
		deps << [
			DepEntry{'hyprland', 'hyprland', '', 'wayland'},
			DepEntry{'hyprlock', 'hyprlock', '', 'wayland'},
			DepEntry{'hypridle', 'hypridle', '', 'wayland'},
			DepEntry{'xdg-desktop-portal-hyprland', 'xdg-desktop-portal-hyprland', '', 'wayland'},
		]
	}
	if optional {
		deps << [
			DepEntry{'kitty', 'kitty', '', 'dev'},
			DepEntry{'nvim', 'neovim', '', 'dev'},
			DepEntry{'tmux', 'tmux', '', 'dev'},
			DepEntry{'yazi', 'yazi', '', 'dev'},
			DepEntry{'btop', 'btop', '', 'dev'},
			DepEntry{'fastfetch', 'fastfetch', '', 'dev'},
			DepEntry{'pipewire', 'pipewire', '', 'media'},
			DepEntry{'spotify', '', 'spotify', 'media'},
			DepEntry{'mpv', 'mpv', '', 'media'},
			DepEntry{'cava', 'cava', '', 'media'},
			DepEntry{'code', '', 'visual-studio-code-bin', 'ai'},
			DepEntry{'cursor', '', 'cursor-bin', 'ai'},
			DepEntry{'claude', '', 'claude-code-stable', 'ai'},
			DepEntry{'opencode', 'opencode', '', 'ai'},
			DepEntry{'ollama', 'ollama', '', 'ai'},
			DepEntry{'pi', '', 'pi-coding-agent', 'ai'},
			DepEntry{'llmfit', '', 'llmfit-bin', 'ai'},
		]
		// Optional AI tools may require nodejs/npm.
		deps << [DepEntry{'node', 'nodejs', '', 'ai'}, DepEntry{'npm', 'npm', '', 'ai'}]
	}
	return deps
}

// missing_deps returns the table entries whose command is not on PATH.
fn missing_deps(optional bool, compositor string) []DepEntry {
	mut missing := []DepEntry{}
	for d in package_dep_table_for_compositor(optional, compositor) {
		if !package_dep_available(d) {
			missing << d
		}
	}
	return missing
}

fn package_dep_available(dep DepEntry) bool {
	if find_on_path(dep.check).len > 0 {
		return true
	}
	// Portal backends are service executables under /usr/lib on Arch, not
	// commands on PATH. Check the package-owned binary path for those entries.
	root := os.getenv_opt('HORNERO_DEPENDENCY_ROOT') or { '/usr' }
	return os.is_file(os.join_path(root, 'lib', dep.check))
}

pub struct PackageDepsOptions {
pub:
	optional   bool
	install    bool
	dry_run    bool
	yes        bool
	compositor string
}

fn resolve_package_deps_compositor(requested string) string {
	if requested in ['hyprland', 'niri'] {
		return requested
	}
	profile := system_profile_result()
	configured := profile.data['compositor']
	if configured in ['hyprland', 'niri'] {
		return configured
	}
	active := active_compositor()
	if active in ['hyprland', 'niri'] {
		return active
	}
	// Preserve the established default for unprofiled Arch installations.
	return 'hyprland'
}

// package_deps_check_report implements `package deps` (read-only):
// missing common and selected-compositor executables (plus optional groups
// with --optional), via PATH and service executable checks. It never fails: an empty
// missing set is success.
pub fn package_deps_check_report(opts PackageDepsOptions) CommandResult {
	compositor := resolve_package_deps_compositor(opts.compositor)
	missing := missing_deps(opts.optional, compositor)
	if missing.len == 0 {
		return ok_result('package deps', 'All core dependencies are satisfied for ${compositor}!', {
			'missing':    ''
			'count':      '0'
			'compositor': compositor
		})
	}
	mut lines := []string{}
	mut names := []string{}
	for d in missing {
		lines << '${d.check} (${d.group}, missing)'
		names << d.check
	}
	lines << 'Compositor: ${compositor}'
	lines << '${missing.len} missing dependencies (install with: horneroctl package deps --compositor ${compositor} --install --yes)'
	return ok_result('package deps', lines.join('\n'), {
		'missing':    names.join(',')
		'count':      missing.len.str()
		'compositor': compositor
	})
}

// package_deps_install_report implements `package deps --install`:
// install the missing dependencies via pacman (repo) and paru (AUR).
// Mutating: needs --yes; --dry-run only previews.
pub fn package_deps_install_report(opts PackageDepsOptions) CommandResult {
	if !opts.yes && !opts.dry_run {
		return fail_result('package deps', 'refusing to install dependencies without --yes (preview with --dry-run).\nExample: horneroctl package deps --install --dry-run')
	}
	compositor := resolve_package_deps_compositor(opts.compositor)
	missing := missing_deps(opts.optional, compositor)
	if missing.len == 0 {
		return ok_result('package deps', 'All core dependencies are satisfied for ${compositor}!', {
			'missing':    ''
			'count':      '0'
			'compositor': compositor
		})
	}
	mut repo := []string{}
	mut aur := []string{}
	for d in missing {
		if d.aur.len > 0 {
			if d.aur !in aur {
				aur << d.aur
			}
		} else if d.pkg !in repo {
			repo << d.pkg
		}
	}
	example_cmd := 'horneroctl package deps --compositor ${compositor} --install --yes'
	pkexec, elev_err := resolve_pkexec_for_exec('package deps', 'deps', example_cmd, opts.dry_run)
	if err_res := elev_err {
		return err_res
	}
	pacman := pacman_or_fail('deps', opts.dry_run) or {
		return fail_result('package deps', err.msg())
	}
	mut steps := [][]string{}
	if repo.len > 0 {
		mut pac_args := ['-S', '--needed']
		pac_args << repo
		exec_prog, exec_args := build_privileged_exec(pkexec, pacman, pac_args)
		mut step := [exec_prog]
		step << exec_args
		steps << step
	}
	mut aur_manual := ''
	if aur.len > 0 {
		helper := resolve_paru_bin()
		helper_name := if helper.len > 0 { helper } else { 'yay' }
		mut aur_args := ['-S', '--needed']
		aur_args << aur
		aur_manual = command_line(helper_name, aur_args)
	}
	mut previews := []string{}
	for s in steps {
		previews << command_line(s[0], s[1..])
	}
	if opts.dry_run {
		mut lines := ['would install ${missing.len} missing dependencies:']
		for p in previews {
			lines << 'would run: ${p}'
		}
		if aur_manual.len > 0 {
			lines << 'AUR packages stay manual: ${aur_manual}'
		}
		mut data := {
			'command_line': previews.join('; ')
			'missing':      missing.map(it.check).join(',')
			'dry_run':      'true'
			'compositor':   compositor
		}
		if aur_manual.len > 0 {
			data['aur_manual_command'] = aur_manual
		}
		return ok_result('package deps', lines.join('\n'), data)
	}
	for s in steps {
		rep := run_exec(ExecSpec{
			prog: s[0]
			args: s[1..]
		})
		if !rep.ok {
			if elev_fail := pkexec_failure_result('package deps', example_cmd, rep) {
				return elev_fail
			}
			return fail_result('package deps', 'backend failed (exit ${rep.exit_code}):\n${rep.output}')
		}
	}
	mut msg := 'installed ${repo.len} repository dependencies'
	if aur_manual.len > 0 {
		msg += '; AUR packages stay manual: ${aur_manual}'
	}
	mut data := {
		'command_line': previews.join('; ')
		'missing':      missing.map(it.check).join(',')
		'compositor':   compositor
	}
	if aur_manual.len > 0 {
		data['aur_manual_command'] = aur_manual
	}
	return ok_result('package deps', msg, data)
}
