module hornero_core

import os
import x.json2

// Hardware-aware Performance Profiles & `sched-ext` / SCX orchestrator (`horneroctl perf`).
//
// 7 Canonical profiles:
//   balanced | performance | development | studio | gaming | competitive-gaming | battery
//
// Invariants:
// - Runtime changes (SCX scheduler, powerprofilesctl, slice weights, GameMode IPC)
//   are explicitly separated from reboot-required changes (missing sched_ext kernel
//   support or switching to linux-cachyos-eac).
// - Single-scheduler exclusivity: refuses conflicting active daemons
//   (auto-cpufreq, tuned, ananicy-cpp, or concurrent scx + scx_loader).
// - 1-command reversible fallback to native Linux EEVDF (`perf scheduler disable`).

pub const perf_profile_ids = [
	'balanced',
	'performance',
	'development',
	'studio',
	'gaming',
	'competitive-gaming',
	'battery',
]

pub const scx_scheduler_ids = [
	'scx_bpfland',
	'scx_lavd',
	'scx_rusty',
	'scx_flash',
	'scx_cosmos',
]

pub const conflicting_scheduler_units = [
	'auto-cpufreq.service',
	'tuned.service',
	'ananicy-cpp.service',
]

pub struct PerfProfileSpec {
pub:
	id                      string
	title                   string
	scx_scheduler           string // '' = native EEVDF
	power_profile           string // balanced | performance | power-saver
	systemd_slice           string
	experience_mode         string
	requires_eac_kernel     bool
	description             string
	disable_restore_command string
}

pub fn perf_profile_catalog() []PerfProfileSpec {
	return [
		PerfProfileSpec{
			id:                      'balanced'
			title:                   'Balanced'
			scx_scheduler:           ''
			power_profile:           'balanced'
			systemd_slice:           'user.slice'
			experience_mode:         'everyday'
			requires_eac_kernel:     false
			description:             'Default native Linux EEVDF scheduler with balanced power profile.'
			disable_restore_command: 'horneroctl perf set balanced --yes'
		},
		PerfProfileSpec{
			id:                      'performance'
			title:                   'Performance'
			scx_scheduler:           'scx_bpfland'
			power_profile:           'performance'
			systemd_slice:           'user.slice'
			experience_mode:         'signal'
			requires_eac_kernel:     false
			description:             'Interactive desktop responsiveness with scx_bpfland and performance power profile.'
			disable_restore_command: 'horneroctl perf scheduler disable --yes && horneroctl perf set balanced --yes'
		},
		PerfProfileSpec{
			id:                      'development'
			title:                   'Development'
			scx_scheduler:           'scx_rusty'
			power_profile:           'balanced'
			systemd_slice:           'app-agents.slice'
			experience_mode:         'focus'
			requires_eac_kernel:     false
			description:             'Multi-CCX/throughput isolation for concurrent coding agents, builds, and containers.'
			disable_restore_command: 'horneroctl perf scheduler disable --yes && horneroctl perf set balanced --yes'
		},
		PerfProfileSpec{
			id:                      'studio'
			title:                   'Studio'
			scx_scheduler:           'scx_lavd'
			power_profile:           'performance'
			systemd_slice:           'app-studio.slice'
			experience_mode:         'studio'
			requires_eac_kernel:     false
			description:             'Latency-aware virtual deadline scheduling (scx_lavd) for DAWs and media pipelines.'
			disable_restore_command: 'horneroctl perf scheduler disable --yes && horneroctl perf set balanced --yes'
		},
		PerfProfileSpec{
			id:                      'gaming'
			title:                   'Gaming'
			scx_scheduler:           'scx_lavd'
			power_profile:           'performance'
			systemd_slice:           'app-games.slice'
			experience_mode:         'gaming'
			requires_eac_kernel:     false
			description:             'Frametime-oriented scx_lavd scheduling with app-games.slice prioritization.'
			disable_restore_command: 'horneroctl perf scheduler disable --yes && horneroctl perf set balanced --yes'
		},
		PerfProfileSpec{
			id:                      'competitive-gaming'
			title:                   'Competitive Gaming (EAC)'
			scx_scheduler:           'scx_flash'
			power_profile:           'performance'
			systemd_slice:           'app-games.slice'
			experience_mode:         'gaming'
			requires_eac_kernel:     true
			description:             'Ultra-low tail-latency scx_flash scheduling paired with signed EAC Linux v2 boot readiness.'
			disable_restore_command: 'horneroctl perf scheduler disable --yes && horneroctl perf set balanced --yes'
		},
		PerfProfileSpec{
			id:                      'battery'
			title:                   'Battery'
			scx_scheduler:           'scx_cosmos'
			power_profile:           'power-saver'
			systemd_slice:           'user.slice'
			experience_mode:         'everyday'
			requires_eac_kernel:     false
			description:             'Power-aware scx_cosmos scheduling with power-saver profile.'
			disable_restore_command: 'horneroctl perf scheduler disable --yes && horneroctl perf set balanced --yes'
		},
	]
}

pub fn find_perf_profile(id string) ?PerfProfileSpec {
	for p in perf_profile_catalog() {
		if p.id == id {
			return p
		}
	}
	return none
}

pub fn resolve_perf_state_file() string {
	env := os.getenv('HORNERO_PERF_STATE_FILE')
	if env.len > 0 {
		return env
	}
	return os.join_path(resolve_paths().state_dir, 'hornero', 'perf-profile')
}

pub fn resolve_default_perf_profile_file() string {
	env := os.getenv('HORNERO_DEFAULT_PERF_PROFILE_FILE')
	if env.len > 0 {
		return env
	}
	return '/etc/hornero/default-perf-profile'
}

pub fn resolve_scxctl_bin() string {
	env := os.getenv('HORNERO_SCXCTL_BIN')
	if env.len > 0 {
		return env
	}
	return find_on_path('scxctl')
}

pub struct PerfProbe {
pub:
	active_profile       string
	sched_ext_supported  bool
	sched_ext_state      string // enabled | disabled | unsupported
	active_scx_scheduler string
	power_profile        string
	scxctl_bin           string
	powerprofilesctl_bin string
	running_kernel       string
	running_pkgbase      string
	active_conflicts     []string
	active_scx_units     []string
	installed_edition    string
	reboot_required      bool
	reboot_reason        string
}

pub struct PerfOptions {
pub:
	action    string // status | list | set | scheduler
	profile   string // for `perf set`
	sched_op  string // list | status | set | disable
	scheduler string // for `perf scheduler set`
	dry_run   bool
	yes       bool
}

fn systemd_unit_is_active(systemctl_bin string, unit string) bool {
	if systemctl_bin.len == 0 {
		return false
	}
	rep := run_exec(ExecSpec{
		prog:        systemctl_bin
		args:        ['is-active', '--quiet', unit]
		timeout_sec: 2
	})
	return rep.ok
}

pub fn probe_perf_state() PerfProbe {
	sys_prof := system_profile_result()
	installed_edition := sys_prof.data['edition']
	state_path := resolve_perf_state_file()
	mut active_prof := 'balanced'
	mut found_profile := false
	if os.is_file(state_path) {
		raw := (os.read_file(state_path) or { '' }).trim_space()
		if raw in perf_profile_ids {
			active_prof = raw
			found_profile = true
		}
	}
	if !found_profile {
		default_path := resolve_default_perf_profile_file()
		if os.is_file(default_path) {
			raw := (os.read_file(default_path) or { '' }).trim_space()
			if raw in perf_profile_ids {
				active_prof = raw
				found_profile = true
			}
		}
	}
	if !found_profile && installed_edition == 'gaming' {
		active_prof = 'gaming'
	}
	sched_ext_dir := os.getenv_opt('HORNERO_SCHED_EXT_DIR') or { '/sys/kernel/sched_ext' }
	scx_supported := os.is_dir(sched_ext_dir)
	mut scx_state := if scx_supported { 'disabled' } else { 'unsupported' }
	mut active_scx := ''
	if scx_supported {
		st := (os.read_file(os.join_path(sched_ext_dir, 'state')) or { '' }).trim_space()
		if st.len > 0 {
			scx_state = st
		}
		ops := (os.read_file(os.join_path(sched_ext_dir, 'root', 'ops')) or { '' }).trim_space()
		if ops.len > 0 {
			active_scx = ops
		}
	}

	pp_bin := resolve_powerprofilesctl_bin()
	mut power_prof := 'unknown'
	if pp_bin.len > 0 {
		rep := run_exec(ExecSpec{
			prog:        pp_bin
			args:        ['get']
			timeout_sec: 2
		})
		if rep.ok && rep.output.len > 0 {
			power_prof = rep.output.trim_space()
		}
	}

	sys_bin := resolve_systemctl_bin()
	mut conflicts := []string{}
	for u in conflicting_scheduler_units {
		if systemd_unit_is_active(sys_bin, u) {
			conflicts << u
		}
	}
	mut scx_units := []string{}
	for u in ['scx.service', 'scx_loader.service'] {
		if systemd_unit_is_active(sys_bin, u) {
			scx_units << u
		}
	}

	rel := (os.read_file(resolve_kernel_release_file()) or { '' }).trim_space()
	mut pkgbase := ''
	if rel.len > 0 {
		pb := os.join_path(resolve_modules_root(), rel, 'pkgbase')
		if os.is_file(pb) {
			pkgbase = (os.read_file(pb) or { '' }).trim_space()
		}
	}
	needs_reboot, reboot_why := reboot_required()

	return PerfProbe{
		active_profile:       active_prof
		sched_ext_supported:  scx_supported
		sched_ext_state:      scx_state
		active_scx_scheduler: active_scx
		power_profile:        power_prof
		scxctl_bin:           resolve_scxctl_bin()
		powerprofilesctl_bin: pp_bin
		running_kernel:       rel
		running_pkgbase:      pkgbase
		active_conflicts:     conflicts
		active_scx_units:     scx_units
		installed_edition:    installed_edition
		reboot_required:      needs_reboot
		reboot_reason:        reboot_why
	}
}

pub fn perf_list_report_from(p PerfProbe) CommandResult {
	cat := perf_profile_catalog()
	mut lines := []string{}
	for item in cat {
		mark := if item.id == p.active_profile { '*' } else { ' ' }
		sched := if item.scx_scheduler.len > 0 { item.scx_scheduler } else { 'eevdf (native)' }
		lines << '${mark} ${item.id:-20s} scx=${sched:-14s} power=${item.power_profile:-12s} slice=${item.systemd_slice}'
	}
	return ok_result('perf list', lines.join('\n'), {
		'active_profile': p.active_profile
		'profiles':       json2.encode(cat, escape_unicode: true)
	})
}

pub fn perf_list_report() CommandResult {
	return perf_list_report_from(probe_perf_state())
}

pub fn perf_status_report_from(p PerfProbe) CommandResult {
	mut conflict_issues := p.active_conflicts.clone()
	if 'scx.service' in p.active_scx_units && 'scx_loader.service' in p.active_scx_units {
		conflict_issues << 'scx.service + scx_loader.service both active'
	}
	spec := find_perf_profile(p.active_profile) or { perf_profile_catalog()[0] }
	mut reasons := []string{}
	if p.reboot_required && p.reboot_reason.len > 0 {
		reasons << p.reboot_reason
	}
	if spec.scx_scheduler.len > 0 && !p.sched_ext_supported {
		reasons << 'running kernel lacks /sys/kernel/sched_ext; boot a sched_ext-capable kernel to activate ${spec.scx_scheduler}'
	}
	if spec.requires_eac_kernel && p.running_pkgbase != 'linux-cachyos-eac' {
		reasons << 'competitive-gaming EAC readiness requires booting linux-cachyos-eac'
	}
	needs_reboot := p.reboot_required || reasons.len > 0
	reboot_reason := reasons.join('; ')
	sched_label := if p.active_scx_scheduler.len > 0 {
		p.active_scx_scheduler
	} else {
		'eevdf (native)'
	}
	mut lines := [
		'profile: ${p.active_profile}',
		'scheduler: ${sched_label} (sched_ext=${p.sched_ext_state})',
		'power_profile: ${p.power_profile}',
		'systemd_slice: ${spec.systemd_slice}',
		'running_kernel: ${if p.running_kernel.len > 0 { p.running_kernel } else { 'unknown' }}',
		'reboot_required: ${needs_reboot}',
		'conflicts: ${if conflict_issues.len > 0 { conflict_issues.join(', ') } else { 'none' }}',
		'fallback: horneroctl perf scheduler disable --yes (restores native EEVDF)',
	]
	if reboot_reason.len > 0 {
		lines << 'reboot_reason: ${reboot_reason}'
	}
	return ok_result('perf status', lines.join('\n'), {
		'active_profile':       p.active_profile
		'sched_ext_supported':  p.sched_ext_supported.str()
		'sched_ext_state':      p.sched_ext_state
		'active_scx_scheduler': p.active_scx_scheduler
		'effective_scheduler':  sched_label
		'power_profile':        p.power_profile
		'systemd_slice':        spec.systemd_slice
		'running_kernel':       p.running_kernel
		'running_pkgbase':      p.running_pkgbase
		'reboot_required':      needs_reboot.str()
		'reboot_reason':        reboot_reason
		'conflicts':            conflict_issues.join(',')
		'scx_units':            p.active_scx_units.join(',')
		'exclusivity_ok':       (conflict_issues.len == 0).str()
		'installed_edition':    p.installed_edition
	})
}

pub fn perf_status_report() CommandResult {
	return perf_status_report_from(probe_perf_state())
}

pub fn perf_set_report_from(p PerfProbe, opts PerfOptions) CommandResult {
	cmd := 'perf set'
	spec := find_perf_profile(opts.profile) or {
		return fail_result(cmd, 'unknown performance profile: ${opts.profile} (use ${perf_profile_ids.join('|')}).\nExample: horneroctl perf set gaming --dry-run')
	}
	if !opts.yes && !opts.dry_run {
		return fail_result_data(cmd, 'refusing to apply performance profile without --yes (preview with --dry-run).\nExample: horneroctl perf set ${spec.id} --dry-run',
			{
				'requires_yes': 'true'
			})
	}
	mut conflicts := p.active_conflicts.clone()
	if 'scx.service' in p.active_scx_units && 'scx_loader.service' in p.active_scx_units {
		conflicts << 'scx.service+scx_loader.service'
	}
	if conflicts.len > 0 && spec.scx_scheduler.len > 0 {
		return fail_result_data(cmd, 'single-scheduler exclusivity violated: conflicting scheduler service(s) active: ${conflicts.join(', ')}. Disable them before enabling ${spec.scx_scheduler}.',
			{
				'error_code': 'perf.scheduler_conflict'
				'conflicts':  conflicts.join(',')
			})
	}

	mut runtime_actions := []string{}
	mut reboot_actions := []string{}
	pp_prog := if p.powerprofilesctl_bin.len > 0 {
		p.powerprofilesctl_bin
	} else {
		'powerprofilesctl'
	}
	runtime_actions << command_line(pp_prog, ['set', spec.power_profile])

	scx_prog := if p.scxctl_bin.len > 0 { p.scxctl_bin } else { 'scxctl' }
	if spec.scx_scheduler.len == 0 {
		runtime_actions << command_line(scx_prog, ['stop']) + ' (fallback to native EEVDF)'
	} else if !p.sched_ext_supported {
		reboot_actions << 'running kernel lacks /sys/kernel/sched_ext; install & boot a sched-ext kernel (`horneroctl kernel install linux-cachyos --yes`) to activate ${spec.scx_scheduler}'
	} else {
		runtime_actions << command_line(scx_prog, ['switch', '--sched', spec.scx_scheduler])
	}
	if spec.requires_eac_kernel && p.running_pkgbase != 'linux-cachyos-eac' {
		reboot_actions << 'competitive-gaming EAC readiness requires booting linux-cachyos-eac with intact upstream signatures & Secure Boot'
	}
	runtime_actions << 'record active profile=${spec.id} (slice=${spec.systemd_slice}, mode=${spec.experience_mode})'

	reboot_needed := reboot_actions.len > 0
	if opts.dry_run {
		mut lines := [
			'Dry run perf set ${spec.id} (${spec.title}):',
			'  runtime_changes:',
		]
		for a in runtime_actions {
			lines << '    - ${a}'
		}
		if reboot_needed {
			lines << '  reboot_required_changes:'
			for r in reboot_actions {
				lines << '    - ${r}'
			}
		} else {
			lines << '  reboot_required: false'
		}
		lines << '  restore_command: ${spec.disable_restore_command}'
		return ok_result(cmd, lines.join('\n'), {
			'profile':         spec.id
			'scx_scheduler':   spec.scx_scheduler
			'power_profile':   spec.power_profile
			'systemd_slice':   spec.systemd_slice
			'experience_mode': spec.experience_mode
			'runtime_actions': runtime_actions.join('; ')
			'reboot_required': reboot_needed.str()
			'reboot_actions':  reboot_actions.join('; ')
			'restore_command': spec.disable_restore_command
			'dry_run':         'true'
		})
	}

	// Execute runtime power profile switch if powerprofilesctl is available.
	if p.powerprofilesctl_bin.len > 0 {
		rep := run_exec(ExecSpec{
			prog:        p.powerprofilesctl_bin
			args:        ['set', spec.power_profile]
			timeout_sec: 5
		})
		if !rep.ok {
			return fail_result(cmd, 'powerprofilesctl set ${spec.power_profile} failed: ${rep.output}')
		}
	}
	// Execute runtime SCX switch/stop if scxctl is available and kernel supports sched_ext.
	if p.scxctl_bin.len > 0 {
		if spec.scx_scheduler.len == 0 {
			_ = run_exec(ExecSpec{
				prog:        p.scxctl_bin
				args:        ['stop']
				timeout_sec: 5
			})
		} else if p.sched_ext_supported {
			srep := run_exec(ExecSpec{
				prog:        p.scxctl_bin
				args:        ['switch', '--sched', spec.scx_scheduler]
				timeout_sec: 5
			})
			if !srep.ok {
				return fail_result(cmd, 'scxctl switch --sched ${spec.scx_scheduler} failed: ${srep.output}')
			}
		}
	}
	write_file_atomic(resolve_perf_state_file(), spec.id + '\n') or {
		return fail_result(cmd, 'cannot persist performance profile: ${err.msg()}')
	}
	mut msg := 'Applied runtime performance profile ${spec.id} (power=${spec.power_profile}, slice=${spec.systemd_slice}).'
	if reboot_needed {
		msg += '\nReboot-required follow-ups: ${reboot_actions.join('; ')}'
	}
	return ok_result(cmd, msg, {
		'profile':         spec.id
		'scx_scheduler':   spec.scx_scheduler
		'power_profile':   spec.power_profile
		'systemd_slice':   spec.systemd_slice
		'experience_mode': spec.experience_mode
		'reboot_required': reboot_needed.str()
		'reboot_actions':  reboot_actions.join('; ')
		'restore_command': spec.disable_restore_command
	})
}

pub fn perf_set_report(opts PerfOptions) CommandResult {
	return perf_set_report_from(probe_perf_state(), opts)
}

pub fn perf_scheduler_report_from(p PerfProbe, opts PerfOptions) CommandResult {
	cmd := 'perf scheduler ${opts.sched_op}'
	match opts.sched_op {
		'list' {
			mut lines := ['Available sched-ext (SCX) schedulers (fallback: native Linux EEVDF):']
			for s in scx_scheduler_ids {
				mark := if s == p.active_scx_scheduler { '*' } else { ' ' }
				lines << '${mark} ${s}'
			}
			return ok_result(cmd, lines.join('\n'), {
				'schedulers':           scx_scheduler_ids.join(',')
				'active_scx_scheduler': p.active_scx_scheduler
				'fallback':             'eevdf'
			})
		}
		'status' {
			eff := if p.active_scx_scheduler.len > 0 { p.active_scx_scheduler } else { 'eevdf' }
			return ok_result(cmd, 'sched_ext=${p.sched_ext_state}, active=${eff}, scxctl=${if p.scxctl_bin.len > 0 {
				p.scxctl_bin
			} else {
				'missing'
			}}',
				{
					'sched_ext_supported':  p.sched_ext_supported.str()
					'sched_ext_state':      p.sched_ext_state
					'active_scx_scheduler': p.active_scx_scheduler
					'effective_scheduler':  eff
					'conflicts':            p.active_conflicts.join(',')
				})
		}
		'disable' {
			if !opts.yes && !opts.dry_run {
				return fail_result_data(cmd, 'refusing to disable SCX scheduler without --yes (preview with --dry-run).\nExample: horneroctl perf scheduler disable --dry-run',
					{
						'requires_yes': 'true'
					})
			}
			scx_prog := if p.scxctl_bin.len > 0 { p.scxctl_bin } else { 'scxctl' }
			cmd_line := command_line(scx_prog, ['stop'])
			if opts.dry_run {
				return ok_result(cmd, 'Dry run: would run `${cmd_line}` and restore native Linux EEVDF scheduler',
					{
						'command_line': cmd_line
						'fallback':     'eevdf'
						'dry_run':      'true'
					})
			}
			if p.scxctl_bin.len > 0 {
				rep := run_exec(ExecSpec{
					prog:        p.scxctl_bin
					args:        ['stop']
					timeout_sec: 5
				})
				if !rep.ok {
					return fail_result(cmd, 'scxctl stop failed: ${rep.output}')
				}
			}
			return ok_result(cmd, 'Disabled SCX scheduler; native Linux EEVDF scheduler active.',
				{
					'fallback':     'eevdf'
					'command_line': cmd_line
				})
		}
		'set' {
			if opts.scheduler !in scx_scheduler_ids {
				return fail_result(cmd, 'unknown SCX scheduler: ${opts.scheduler} (use ${scx_scheduler_ids.join('|')}).\nExample: horneroctl perf scheduler set scx_lavd --dry-run')
			}
			if !opts.yes && !opts.dry_run {
				return fail_result_data(cmd, 'refusing to switch SCX scheduler without --yes (preview with --dry-run).\nExample: horneroctl perf scheduler set ${opts.scheduler} --dry-run',
					{
						'requires_yes': 'true'
					})
			}
			if p.active_conflicts.len > 0 {
				return fail_result_data(cmd, 'single-scheduler exclusivity violated: ${p.active_conflicts.join(', ')} active',
					{
						'error_code': 'perf.scheduler_conflict'
						'conflicts':  p.active_conflicts.join(',')
					})
			}
			if !p.sched_ext_supported {
				return fail_result_data(cmd, 'running kernel does not expose /sys/kernel/sched_ext; boot a sched_ext-capable kernel first',
					{
						'error_code': 'perf.sched_ext_unsupported'
					})
			}
			scx_prog := if p.scxctl_bin.len > 0 { p.scxctl_bin } else { 'scxctl' }
			cmd_line := command_line(scx_prog, ['switch', '--sched', opts.scheduler])
			if opts.dry_run {
				return ok_result(cmd, 'Dry run: would run `${cmd_line}`', {
					'scheduler':    opts.scheduler
					'command_line': cmd_line
					'dry_run':      'true'
				})
			}
			if p.scxctl_bin.len == 0 {
				return fail_result(cmd, 'scxctl not found on PATH; install scx-tools / scx-scheds')
			}
			rep := run_exec(ExecSpec{
				prog:        p.scxctl_bin
				args:        ['switch', '--sched', opts.scheduler]
				timeout_sec: 5
			})
			if !rep.ok {
				return fail_result(cmd, 'scxctl switch failed: ${rep.output}')
			}
			return ok_result(cmd, 'Switched SCX scheduler to ${opts.scheduler}.', {
				'scheduler':    opts.scheduler
				'command_line': cmd_line
			})
		}
		else {
			return fail_result(cmd, 'unknown scheduler operation: ${opts.sched_op}')
		}
	}
}

pub fn perf_scheduler_report(opts PerfOptions) CommandResult {
	return perf_scheduler_report_from(probe_perf_state(), opts)
}
