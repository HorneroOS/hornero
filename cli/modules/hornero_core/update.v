module hornero_core

import os

// Unified `horneroctl update` orchestrator.
// Reuses package_safety.v preflight checks, classify_update_lanes(),
// recovery_probe() Btrfs/Snapper readiness, and non-TTY pkexec guards.

pub struct UpdateOptions {
pub:
	check       bool
	dry_run     bool
	yes         bool
	no_aur      bool
	no_flatpak  bool
	no_snapshot bool
}

pub struct UpdateSnapshotPlan {
pub:
	eligible       bool
	would_snapshot bool
	snapper_bin    string
	reason         string
}

// update_snapshot_plan decides whether a pre/post Snapper checkpoint is taken.
// Only enabled when recovery_probe() confirms Btrfs root + /.snapshots mount +
// /etc/snapper/configs/root + snapper binary, and --no-snapshot is not set.
pub fn update_snapshot_plan(probe RecoveryProbe, no_snapshot bool) UpdateSnapshotPlan {
	eligible := probe.root_fstype == 'btrfs' && probe.snapshots_mounted && probe.snapper_config
		&& probe.snapper_bin.len > 0
	if no_snapshot {
		return UpdateSnapshotPlan{
			eligible:       eligible
			would_snapshot: false
			snapper_bin:    probe.snapper_bin
			reason:         'disabled by --no-snapshot'
		}
	}
	if eligible {
		return UpdateSnapshotPlan{
			eligible:       true
			would_snapshot: true
			snapper_bin:    probe.snapper_bin
			reason:         'Btrfs root, /.snapshots mount, /etc/snapper/configs/root, and snapper present'
		}
	}
	mut missing := []string{}
	if probe.root_fstype != 'btrfs' {
		fs := if probe.root_fstype.len > 0 { probe.root_fstype } else { 'unknown' }
		missing << 'root_fstype=${fs} (requires btrfs)'
	}
	if !probe.snapshots_mounted {
		missing << '/.snapshots not mounted'
	}
	if !probe.snapper_config {
		missing << '/etc/snapper/configs/root missing'
	}
	if probe.snapper_bin.len == 0 {
		missing << 'snapper not on PATH'
	}
	return UpdateSnapshotPlan{
		eligible:       false
		would_snapshot: false
		snapper_bin:    probe.snapper_bin
		reason:         'unavailable (${missing.join(', ')})'
	}
}

fn parse_flatpak_pending_apps(output string) []string {
	mut apps := []string{}
	for line in output.split_into_lines() {
		trimmed := line.trim_space()
		if trimmed.len == 0 {
			continue
		}
		app_id := trimmed.split_any(' \t')[0]
		if app_id.len > 0 && app_id !in apps {
			apps << app_id
		}
	}
	return apps
}

fn probe_flatpak_updates(no_flatpak bool, dry_run bool) ([]string, string, string) {
	if no_flatpak {
		return []string{}, 'skipped', ''
	}
	fp := resolve_flatpak_bin()
	if fp.len == 0 {
		return []string{}, 'unavailable', ''
	}
	if dry_run {
		return []string{}, 'planned', command_line(fp, ['update', '-y'])
	}
	rep := run_exec(ExecSpec{
		prog:        fp
		args:        ['remote-ls', '--updates', '--columns=application']
		timeout_sec: 30
	})
	if !rep.ok {
		return []string{}, 'error', rep.output
	}
	return parse_flatpak_pending_apps(rep.output), 'checked', rep.command_line
}

fn update_check_or_dry_run_result(opts UpdateOptions, probe RecoveryProbe) CommandResult {
	cmd := 'update'
	snap_plan := update_snapshot_plan(probe, opts.no_snapshot)
	blocker := upgrade_preflight_blocker()
	warnings := upgrade_preflight_warnings()
	needs_reboot, reboot_reason := reboot_required()

	if opts.dry_run {
		mut planned := []string{}
		pacman := resolve_pacman_bin()
		pacman_prog := if pacman.len > 0 { pacman } else { 'pacman' }
		pkexec := resolve_pkexec_bin()
		pkexec_prog := if pkexec.len > 0 { pkexec } else { 'pkexec' }
		priv_pkexec := if os.geteuid() == 0 && os.getenv('HORNERO_PKEXEC_BIN').len == 0 {
			''
		} else {
			pkexec_prog
		}
		if snap_plan.would_snapshot {
			pre_prog, pre_args := build_privileged_exec(priv_pkexec, snap_plan.snapper_bin, [
				'create',
				'--type',
				'pre',
				'--cleanup-algorithm',
				'number',
				'--print-number',
				'--description',
				'horneroctl update',
			])
			planned << command_line(pre_prog, pre_args)
		}
		pac_prog, pac_args := build_privileged_exec(priv_pkexec, pacman_prog, ['-Syu', '--noconfirm'])
		planned << command_line(pac_prog, pac_args)
		aur_helper := if opts.no_aur { '' } else { resolve_aur_helper_bin() }
		aur_status := if opts.no_aur {
			'skipped'
		} else if aur_helper.len > 0 {
			planned << command_line(aur_helper, ['-Sua', '--noconfirm'])
			'planned'
		} else {
			'unavailable'
		}
		fp := if opts.no_flatpak { '' } else { resolve_flatpak_bin() }
		fp_status := if opts.no_flatpak {
			'skipped'
		} else if fp.len > 0 {
			planned << command_line(fp, ['update', '-y'])
			'planned'
		} else {
			'unavailable'
		}
		if snap_plan.would_snapshot {
			post_prog, post_args := build_privileged_exec(priv_pkexec, snap_plan.snapper_bin, [
				'create',
				'--type',
				'post',
				'--cleanup-algorithm',
				'number',
				'--description',
				'horneroctl update (post)',
			])
			planned << command_line(post_prog, post_args)
		}

		mut lines := ['Dry run: horneroctl update plan (no changes made)']
		lines << '  Snapshot checkpoint: ${if snap_plan.would_snapshot { 'yes' } else { 'no' }} (${snap_plan.reason})'
		lines << '  Preflight: ${if blocker.len > 0 { 'BLOCKED: ' + blocker } else { 'ok' }}'
		for w in warnings {
			lines << '  Warning: ${w}'
		}
		for p in planned {
			lines << '  would run: ${p}'
		}
		return ok_result(cmd, lines.join('\n'), {
			'mode':               'dry-run'
			'dry_run':            'true'
			'snapshot_planned':   snap_plan.would_snapshot.str()
			'snapshot_reason':    snap_plan.reason
			'aur_enabled':        (!opts.no_aur).str()
			'aur_helper':         aur_helper
			'aur_status':         aur_status
			'flatpak_enabled':    (!opts.no_flatpak).str()
			'flatpak_status':     fp_status
			'preflight_ok':       (blocker.len == 0).str()
			'preflight_blocker':  blocker
			'preflight_warnings': warnings.join('; ')
			'reboot_required':    needs_reboot.str()
			'reboot_reason':      reboot_reason
			'planned_commands':   planned.join('; ')
		})
	}

	// --check: read-only live probe across repository, AUR, and Flatpak lanes.
	repo_bin := checkupdates_or_fail('', false) or { return fail_result(cmd, err.msg()) }
	mut repo_rep := run_exec(ExecSpec{
		prog: repo_bin
		args: []string{}
	})
	if !repo_rep.ok {
		if repo_rep.exit_code == 2 && repo_rep.output.trim_space().len == 0 {
			repo_rep = ExecReport{
				...repo_rep
				ok: true
			}
		} else {
			return fail_result(cmd, 'repository update check failed (exit ${repo_rep.exit_code}):\n${repo_rep.output}')
		}
	}

	aur_helper := if opts.no_aur { '' } else { resolve_aur_helper_bin() }
	mut aur_output := ''
	mut aur_status := if opts.no_aur { 'skipped' } else { 'unavailable' }
	if !opts.no_aur && aur_helper.len > 0 {
		aur_rep := run_exec(ExecSpec{
			prog:        aur_helper
			args:        ['-Qua']
			timeout_sec: 30
		})
		if aur_rep.ok {
			aur_output = aur_rep.output
			aur_status = 'checked'
		} else if aur_rep.exit_code == 1 && aur_rep.output.trim_space().len == 0 {
			aur_status = 'checked'
		} else {
			return fail_result(cmd, 'AUR update check failed via ${aur_helper} (exit ${aur_rep.exit_code}):\n${aur_rep.output}')
		}
	}

	hornero_pending, system_pending := classify_update_lanes(repo_rep.output, aur_output)
	repo_names := parse_pending_update_names(repo_rep.output)
	aur_names := parse_pending_update_names(aur_output)
	fp_apps, fp_status, fp_detail := probe_flatpak_updates(opts.no_flatpak, false)

	mut lines := []string{}
	lines << if hornero_pending.len > 0 {
		'Hornero packages (${hornero_pending.len}): ${hornero_pending.join(', ')}'
	} else {
		'Hornero packages: up to date'
	}
	lines << 'Arch/system packages pending (${system_pending.len}): ${if system_pending.len > 0 {
		system_pending.join(', ')
	} else {
		'none'
	}}'
	lines << match aur_status {
		'skipped' { 'AUR packages: skipped (--no-aur)' }
		'unavailable' { 'AUR packages: not checked (no yay/paru found)' }
		else { 'AUR packages (${aur_helper}): ${aur_names.len} pending' }
	}
	fp_suffix := if fp_apps.len > 0 { ': ' + fp_apps.join(', ') } else { '' }
	lines << match fp_status {
		'skipped' { 'Flatpak apps: skipped (--no-flatpak)' }
		'unavailable' { 'Flatpak apps: not installed' }
		'error' { 'Flatpak apps: check failed (${fp_detail})' }
		else { 'Flatpak apps: ${fp_apps.len} pending${fp_suffix}' }
	}
	snap_desc := if snap_plan.would_snapshot {
		'would create pre/post Btrfs snapper checkpoint'
	} else {
		'not planned (${snap_plan.reason})'
	}
	lines << 'Snapshot checkpoint: ${snap_desc}'
	if blocker.len > 0 {
		lines << 'Preflight: BLOCKED (${blocker})'
	} else {
		lines << 'Preflight: ok'
	}
	for w in warnings {
		lines << 'Warning: ${w}'
	}
	lines << if needs_reboot {
		'Reboot required: ${reboot_reason}'
	} else {
		'Reboot: not required for the running kernel'
	}

	total_pending := repo_names.len + aur_names.len + fp_apps.len
	return ok_result(cmd, lines.join('\n'), {
		'mode':                  'check'
		'count':                 total_pending.str()
		'hornero_pending':       hornero_pending.join(', ')
		'hornero_pending_count': hornero_pending.len.str()
		'system_pending':        system_pending.join(', ')
		'system_pending_count':  system_pending.len.str()
		'repository_count':      repo_names.len.str()
		'aur_pending':           aur_names.join(', ')
		'aur_count':             aur_names.len.str()
		'aur_enabled':           (!opts.no_aur).str()
		'aur_helper':            aur_helper
		'aur_status':            aur_status
		'flatpak_pending':       fp_apps.join(', ')
		'flatpak_count':         fp_apps.len.str()
		'flatpak_enabled':       (!opts.no_flatpak).str()
		'flatpak_status':        fp_status
		'snapshot_planned':      snap_plan.would_snapshot.str()
		'snapshot_reason':       snap_plan.reason
		'preflight_ok':          (blocker.len == 0).str()
		'preflight_blocker':     blocker
		'preflight_warnings':    warnings.join('; ')
		'reboot_required':       needs_reboot.str()
		'reboot_reason':         reboot_reason
	})
}

fn build_update_example_cmd(opts UpdateOptions) string {
	mut parts := ['horneroctl update']
	if opts.no_aur {
		parts << '--no-aur'
	}
	if opts.no_flatpak {
		parts << '--no-flatpak'
	}
	if opts.no_snapshot {
		parts << '--no-snapshot'
	}
	parts << '--yes'
	return parts.join(' ')
}

fn create_post_snapshot_best_effort(pkexec string, snapper_bin string, pre_id string) string {
	mut args := ['create', '--type', 'post', '--cleanup-algorithm', 'number', '--description',
		'horneroctl update (post)']
	if pre_id.len > 0 && pre_id.int() > 0 {
		args = ['create', '--type', 'post', '--pre-number', pre_id, '--cleanup-algorithm', 'number',
			'--description', 'horneroctl update (post)']
	}
	prog, exec_args := build_privileged_exec(pkexec, snapper_bin, args)
	rep := run_exec(ExecSpec{
		prog:        prog
		args:        exec_args
		timeout_sec: 60
	})
	if rep.ok {
		return rep.output.trim_space()
	}
	return ''
}

// update_report implements `horneroctl update`.
pub fn update_report(opts UpdateOptions) CommandResult {
	return update_report_with(opts, recovery_probe())
}

// update_report_with is the testable core accepting a RecoveryProbe.
pub fn update_report_with(opts UpdateOptions, probe RecoveryProbe) CommandResult {
	cmd := 'update'
	if !opts.yes && !opts.dry_run && !opts.check {
		return fail_result(cmd, 'refusing to update the system without --yes (preview with --check or --dry-run).\nExample: horneroctl update --check')
	}
	if opts.check || opts.dry_run {
		return update_check_or_dry_run_result(opts, probe)
	}

	// Execution path (--yes)
	blocker := upgrade_preflight_blocker()
	if blocker.len > 0 {
		return fail_result(cmd, 'preflight refused: ${blocker}')
	}

	example_cmd := build_update_example_cmd(opts)
	pkexec, elev_err := resolve_pkexec_for_exec(cmd, 'update', example_cmd, false)
	if err_res := elev_err {
		return err_res
	}
	pacman := pacman_or_fail('update', false) or { return fail_result(cmd, err.msg()) }

	snap_plan := update_snapshot_plan(probe, opts.no_snapshot)
	mut pre_id := ''
	mut pre_taken := false
	if snap_plan.would_snapshot {
		snap_prog, snap_args := build_privileged_exec(pkexec, snap_plan.snapper_bin, [
			'create',
			'--type',
			'pre',
			'--cleanup-algorithm',
			'number',
			'--print-number',
			'--description',
			'horneroctl update',
		])
		pre_rep := run_exec(ExecSpec{
			prog:        snap_prog
			args:        snap_args
			timeout_sec: 60
		})
		if !pre_rep.ok {
			if elev_fail := pkexec_failure_result(cmd, example_cmd, pre_rep) {
				return elev_fail
			}
			return fail_result(cmd, 'pre-update snapper checkpoint failed (exit ${pre_rep.exit_code}): ${pre_rep.output}\nHint: rerun with --no-snapshot to skip snapshot creation.')
		}
		pre_taken = true
		pre_id = pre_rep.output.trim_space()
	}

	pac_prog, pac_args := build_privileged_exec(pkexec, pacman, ['-Syu', '--noconfirm'])
	pac_rep := run_exec(ExecSpec{
		prog:        pac_prog
		args:        pac_args
		timeout_sec: 600
	})
	record_update_history('update', pac_rep.ok, pac_rep.command_line)
	if !pac_rep.ok {
		if pre_taken {
			create_post_snapshot_best_effort(pkexec, snap_plan.snapper_bin, pre_id)
		}
		if elev_fail := pkexec_failure_result(cmd, example_cmd, pac_rep) {
			return elev_fail
		}
		return fail_result(cmd, 'pacman system update failed (exit ${pac_rep.exit_code}):\n${pac_rep.output}')
	}

	mut aur_cmd := ''
	mut aur_status := if opts.no_aur { 'skipped' } else { 'unavailable' }
	if !opts.no_aur {
		if os.geteuid() == 0 {
			aur_status = 'skipped_root'
		} else {
			helper := resolve_aur_helper_bin()
			if helper.len > 0 {
				aur_rep := run_exec(ExecSpec{
					prog:        helper
					args:        ['-Sua', '--noconfirm']
					timeout_sec: 600
				})
				aur_cmd = aur_rep.command_line
				if !aur_rep.ok {
					if pre_taken {
						create_post_snapshot_best_effort(pkexec, snap_plan.snapper_bin, pre_id)
					}
					return fail_result(cmd, 'AUR update failed via ${helper} (exit ${aur_rep.exit_code}):\n${aur_rep.output}')
				}
				aur_status = 'updated'
			}
		}
	}

	mut fp_cmd := ''
	mut fp_status := if opts.no_flatpak { 'skipped' } else { 'unavailable' }
	if !opts.no_flatpak {
		fp := resolve_flatpak_bin()
		if fp.len > 0 {
			fp_rep := run_exec(ExecSpec{
				prog:        fp
				args:        ['update', '-y']
				timeout_sec: 300
			})
			fp_cmd = fp_rep.command_line
			if !fp_rep.ok {
				if pre_taken {
					create_post_snapshot_best_effort(pkexec, snap_plan.snapper_bin, pre_id)
				}
				return fail_result(cmd, 'flatpak update failed (exit ${fp_rep.exit_code}):\n${fp_rep.output}')
			}
			fp_status = 'updated'
		}
	}

	mut post_id := ''
	if pre_taken {
		post_id = create_post_snapshot_best_effort(pkexec, snap_plan.snapper_bin, pre_id)
	}

	needs_reboot, reboot_reason := reboot_required()
	mut summary := ['Update complete:']
	if pre_taken {
		summary << '  Snapshot checkpoint: created pre=${pre_id} post=${post_id}'
	} else {
		summary << '  Snapshot checkpoint: skipped (${snap_plan.reason})'
	}
	summary << '  Pacman: updated (${pac_rep.command_line})'
	summary << match aur_status {
		'updated' { '  AUR: updated (${aur_cmd})' }
		'skipped' { '  AUR: skipped (--no-aur)' }
		'skipped_root' { '  AUR: skipped (running as root; run AUR updates as your normal user)' }
		else { '  AUR: skipped (no yay/paru installed)' }
	}
	summary << match fp_status {
		'updated' { '  Flatpak: updated (${fp_cmd})' }
		'skipped' { '  Flatpak: skipped (--no-flatpak)' }
		else { '  Flatpak: skipped (flatpak not installed)' }
	}
	summary << if needs_reboot {
		'  Reboot required: ${reboot_reason}'
	} else {
		'  Reboot: not required for the running kernel'
	}

	return ok_result(cmd, summary.join('\n'), {
		'mode':             'apply'
		'snapshot_taken':   pre_taken.str()
		'snapshot_pre_id':  pre_id
		'snapshot_post_id': post_id
		'snapshot_reason':  snap_plan.reason
		'pacman_command':   pac_rep.command_line
		'aur_command':      aur_cmd
		'aur_status':       aur_status
		'flatpak_command':  fp_cmd
		'flatpak_status':   fp_status
		'reboot_required':  needs_reboot.str()
		'reboot_reason':    reboot_reason
	})
}
