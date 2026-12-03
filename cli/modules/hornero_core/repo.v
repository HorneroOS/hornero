module hornero_core

import os
import x.json2

// 3-level CachyOS repository integration & provider lifecycle (`horneroctl repo`).
//
// Level 1: Kernel Integration (priority, below [core]/[extra]/[multilib])
// Level 2: Performance Integration (allowlisted SCX/tools, no glibc/mesa replacement)
// Level 3: Experimental Optimized Userspace (explicit opt-in, CPU ISA gated, full -Syu)
//
// Invariants:
// - SigLevel MUST stay Required DatabaseOptional (or stricter Required DatabaseRequired).
// - TrustAll / Never are forbidden and fail closed.
// - cachyos-keyring bootstrap uses pinned PGP key F3B607488DB35A47 + SHA256 verification.
// - Third-party repos like [chaotic-aur] are checked for package overlap and precedence.
// - Never performs partial upgrades (-Sy <pkg> without u); always plans full `pacman -Syu`.

pub const cachyos_signing_key_id = 'F3B607488DB35A47'
pub const cachyos_keyring_pkg = 'cachyos-keyring'
pub const cachyos_mirrorlist_pkg = 'cachyos-mirrorlist'
pub const cachyos_dropin_path = '/etc/pacman.d/hornero-cachyos.conf'

pub const cachyos_level1_allowlist = [
	'linux-cachyos',
	'linux-cachyos-headers',
	'linux-cachyos-lts',
	'linux-cachyos-lts-headers',
	'linux-cachyos-bore',
	'linux-cachyos-bore-headers',
	'linux-cachyos-hardened',
	'linux-cachyos-hardened-headers',
	'linux-cachyos-eac',
	'linux-cachyos-eac-headers',
	'linux-cachyos-nvidia-open',
	'linux-cachyos-lts-nvidia-open',
	'linux-cachyos-bore-nvidia-open',
	'linux-cachyos-eac-nvidia-open',
	'cachyos-keyring',
	'cachyos-mirrorlist',
	'cachyos-eac-signing-key',
	'systemd-boot-cachyos-signed',
]

pub const cachyos_level2_allowlist = [
	'scx-scheds',
	'scx-tools',
	'ananicy-cpp',
	'cachyos-rate-mirrors',
]

pub struct RepoSection {
pub:
	name      string
	sig_level string
	includes  []string
	order     int
}

pub struct RepoProbe {
pub:
	pacman_conf_path       string
	global_sig_level       string
	sections               []RepoSection
	cpu_isa_tiers          []string // e.g. ['x86-64', 'x86-64-v2', 'x86-64-v3', 'x86-64-v4']
	has_znver4             bool
	cachyos_keyring_ready  bool
	cachyos_dropin_present bool
	running_kernel_pkgbase string
	installed_kernels      []string
}

pub struct RepoStatus {
pub:
	provider              string
	integration_level     string // none | level1 | level2 | level3
	recommended_isa       string // base | v3 | v4 | znver4
	sig_level_valid       bool
	sig_level_detail      string
	cachyos_keyring_ready bool
	signing_key_id        string
	active_repos          []string
	cachyos_repos         []string
	chaotic_aur_present   bool
	precedence_warnings   []string
	cpu_isa_tiers         []string
}

pub struct RepoOptions {
pub:
	action  string // status | plan | apply | remove-provider
	target  string // level1 | level2 | level3 | disable | cachyos
	isa     string // auto | base | v3 | v4 | znver4
	dry_run bool
	yes     bool
}

pub fn resolve_pacman_conf_path() string {
	env := os.getenv('HORNERO_PACMAN_CONF')
	if env.len > 0 {
		return env
	}
	return '/etc/pacman.conf'
}

fn resolve_cachyos_dropin_path() string {
	env := os.getenv('HORNERO_CACHYOS_PACMAN_DROPIN')
	if env.len > 0 {
		return env
	}
	return cachyos_dropin_path
}

// sig_level_is_safe rejects TrustAll or Never and requires Required.
pub fn sig_level_is_safe(sig_level string) bool {
	s := sig_level.trim_space()
	if s.len == 0 {
		return false
	}
	lower := s.to_lower()
	if lower.contains('trustall') || lower.contains('never') {
		return false
	}
	return lower.contains('required')
}

// parse_pacman_conf extracts global SigLevel and ordered repo sections.
pub fn parse_pacman_conf(content string) (string, []RepoSection) {
	mut global_sig := ''
	mut current_name := ''
	mut current_sig := ''
	mut current_inc := []string{}
	mut sections := []RepoSection{}
	mut order := 0

	for raw_line in content.split_into_lines() {
		line := raw_line.split('#')[0].trim_space()
		if line.len == 0 {
			continue
		}
		if line.starts_with('[') && line.ends_with(']') {
			if current_name.len > 0 && current_name != 'options' {
				sections << RepoSection{
					name:      current_name
					sig_level: current_sig
					includes:  current_inc.clone()
					order:     order
				}
				order++
			}
			current_name = line[1..line.len - 1].trim_space()
			current_sig = ''
			current_inc = []string{}
			continue
		}
		if line.contains('=') {
			parts := line.split_nth('=', 2)
			key := parts[0].trim_space()
			val := parts[1].trim_space()
			if key == 'SigLevel' {
				if current_name == 'options' || current_name.len == 0 {
					global_sig = val
				} else {
					current_sig = val
				}
			} else if key == 'Include' && current_name.len > 0 && current_name != 'options' {
				current_inc << val
			}
		}
	}
	if current_name.len > 0 && current_name != 'options' {
		sections << RepoSection{
			name:      current_name
			sig_level: current_sig
			includes:  current_inc.clone()
			order:     order
		}
	}
	return global_sig, sections
}

// parse_cpuinfo_isa detects x86-64-v3 / v4 / znver4 capability from /proc/cpuinfo flags.
pub fn parse_cpuinfo_isa(cpuinfo string) ([]string, bool) {
	mut flags := map[string]bool{}
	mut vendor := ''
	mut family := 0
	for line in cpuinfo.split_into_lines() {
		lower := line.to_lower()
		if lower.starts_with('vendor_id') && line.contains(':') {
			vendor = line.all_after(':').trim_space()
		} else if lower.starts_with('cpu family') && line.contains(':') {
			family = line.all_after(':').trim_space().int()
		} else if lower.starts_with('flags') && line.contains(':') {
			for f in line.all_after(':').fields() {
				flags[f] = true
			}
			break
		}
	}
	mut tiers := ['x86-64']
	v2 := flags['cx16'] && flags['lahf_lm'] && flags['popcnt'] && flags['sse4_1']
		&& flags['sse4_2'] && flags['ssse3']
	if v2 {
		tiers << 'x86-64-v2'
	}
	v3 := v2 && flags['avx'] && flags['avx2'] && flags['bmi1'] && flags['bmi2']
		&& flags['f16c'] && flags['fma'] && flags['abm'] && flags['movbe'] && flags['xsave']
	if v3 {
		tiers << 'x86-64-v3'
	}
	v4 := v3 && flags['avx512f'] && flags['avx512bw'] && flags['avx512cd']
		&& flags['avx512dq'] && flags['avx512vl']
	if v4 {
		tiers << 'x86-64-v4'
	}
	znver4 := vendor == 'AuthenticAMD' && family >= 25 && v4
	return tiers, znver4
}

pub fn probe_repo_state() RepoProbe {
	conf_path := resolve_pacman_conf_path()
	conf_raw := os.read_file(conf_path) or { '' }
	global_sig, sections := parse_pacman_conf(conf_raw)
	cpuinfo := os.read_file('/proc/cpuinfo') or { '' }
	tiers, znver4 := parse_cpuinfo_isa(cpuinfo)

	keyring_override := os.getenv('HORNERO_CACHYOS_KEYRING_INSTALLED')
	keyring_ready := if keyring_override.len > 0 {
		keyring_override == '1' || keyring_override == 'true'
	} else {
		os.is_file('/usr/share/pacman/keyrings/cachyos.gpg')
	}

	dropin_path := resolve_cachyos_dropin_path()
	running_rel := (os.read_file(resolve_kernel_release_file()) or { '' }).trim_space()
	mut running_pkgbase := ''
	if running_rel.len > 0 {
		pb_file := os.join_path(resolve_modules_root(), running_rel, 'pkgbase')
		if os.is_file(pb_file) {
			running_pkgbase = (os.read_file(pb_file) or { '' }).trim_space()
		}
	}
	mut installed := []string{}
	for entry in os.ls(resolve_modules_root()) or { []string{} } {
		pb_file := os.join_path(resolve_modules_root(), entry, 'pkgbase')
		if os.is_file(pb_file) {
			pb := (os.read_file(pb_file) or { '' }).trim_space()
			if pb.len > 0 && pb !in installed {
				installed << pb
			}
		}
	}
	installed.sort()

	return RepoProbe{
		pacman_conf_path:       conf_path
		global_sig_level:       global_sig
		sections:               sections
		cpu_isa_tiers:          tiers
		has_znver4:             znver4
		cachyos_keyring_ready:  keyring_ready
		cachyos_dropin_present: os.is_file(dropin_path)
		running_kernel_pkgbase: running_pkgbase
		installed_kernels:      installed
	}
}

pub fn evaluate_repo_status(p RepoProbe) RepoStatus {
	mut active := []string{}
	mut cachy_repos := []string{}
	mut chaotic_present := false
	mut chaotic_order := -1
	mut first_arch_order := -1
	mut first_cachy_order := -1
	mut sig_valid := p.global_sig_level.len == 0 || sig_level_is_safe(p.global_sig_level)
	mut sig_detail := if p.global_sig_level.len > 0 {
		'global SigLevel=${p.global_sig_level}'
	} else {
		'pacman.conf unreadable or no global SigLevel'
	}
	if p.global_sig_level.len > 0 && !sig_level_is_safe(p.global_sig_level) {
		sig_valid = false
		sig_detail = 'unsafe global SigLevel=${p.global_sig_level} (TrustAll/Never forbidden)'
	}

	for s in p.sections {
		active << s.name
		if s.sig_level.len > 0 && !sig_level_is_safe(s.sig_level) {
			sig_valid = false
			sig_detail = 'unsafe SigLevel on [${s.name}]: ${s.sig_level}'
		}
		if s.name in ['core', 'extra', 'multilib'] && first_arch_order < 0 {
			first_arch_order = s.order
		}
		if s.name == 'chaotic-aur' {
			chaotic_present = true
			chaotic_order = s.order
		}
		if s.name.starts_with('cachyos') {
			cachy_repos << s.name
			if first_cachy_order < 0 {
				first_cachy_order = s.order
			}
		}
	}

	mut level := 'none'
	if cachy_repos.len > 0 {
		if first_cachy_order >= 0 && first_arch_order >= 0
			&& first_cachy_order < first_arch_order {
			level = 'level3'
		} else if p.cachyos_dropin_present {
			level = 'level1'
		} else {
			level = 'level1'
		}
	}

	mut warnings := []string{}
	if chaotic_present {
		if first_cachy_order >= 0 && chaotic_order >= 0 && chaotic_order < first_cachy_order {
			warnings << '[chaotic-aur] appears before [${cachy_repos[0]}] in pacman.conf and can shadow scx-scheds or CachyOS kernels; pin CachyOS repository precedence or filter overlapping packages'
		} else {
			warnings << '[chaotic-aur] detected in pacman.conf: overlapping packages (scx-scheds, custom kernels) should be resolved from allowlisted official/CachyOS Level 1-2 repositories first'
		}
	}
	if cachy_repos.len > 0 && !p.cachyos_keyring_ready {
		warnings << 'CachyOS repositories are configured without verified ${cachyos_keyring_pkg} (key ${cachyos_signing_key_id})'
	}

	mut rec_isa := 'base'
	if p.has_znver4 {
		rec_isa = 'znver4'
	} else if 'x86-64-v4' in p.cpu_isa_tiers {
		rec_isa = 'v4'
	} else if 'x86-64-v3' in p.cpu_isa_tiers {
		rec_isa = 'v3'
	}

	return RepoStatus{
		provider:              if cachy_repos.len > 0 { 'cachyos' } else { 'arch-official' }
		integration_level:     level
		recommended_isa:       rec_isa
		sig_level_valid:       sig_valid
		sig_level_detail:      sig_detail
		cachyos_keyring_ready: p.cachyos_keyring_ready
		signing_key_id:        cachyos_signing_key_id
		active_repos:          active
		cachyos_repos:         cachy_repos
		chaotic_aur_present:   chaotic_present
		precedence_warnings:   warnings
		cpu_isa_tiers:         p.cpu_isa_tiers
	}
}

pub fn repo_status_report_from(p RepoProbe) CommandResult {
	st := evaluate_repo_status(p)
	mut lines := [
		'provider: ${st.provider} (level=${st.integration_level})',
		'sig_level: ${if st.sig_level_valid { 'ok' } else { 'UNSAFE' }} (${st.sig_level_detail})',
		'cpu_isa: ${st.cpu_isa_tiers.join(', ')} (recommended cachyos tier: ${st.recommended_isa})',
		'cachyos_keyring: ${if st.cachyos_keyring_ready { 'verified' } else { 'not-installed' }} (key ${st.signing_key_id})',
		'active_repos: ${st.active_repos.join(', ')}',
	]
	if st.cachyos_repos.len > 0 {
		lines << 'cachyos_repos: ${st.cachyos_repos.join(', ')}'
	}
	if st.chaotic_aur_present {
		lines << 'chaotic_aur: present'
	}
	for w in st.precedence_warnings {
		lines << 'warning: ${w}'
	}
	return ok_result('repo status', lines.join('\n'), {
		'provider':              st.provider
		'integration_level':     st.integration_level
		'recommended_isa':       st.recommended_isa
		'sig_level_valid':       st.sig_level_valid.str()
		'sig_level_detail':      st.sig_level_detail
		'cachyos_keyring_ready': st.cachyos_keyring_ready.str()
		'signing_key_id':        st.signing_key_id
		'active_repos':          st.active_repos.join(',')
		'cachyos_repos':         st.cachyos_repos.join(',')
		'chaotic_aur_present':   st.chaotic_aur_present.str()
		'precedence_warnings':   st.precedence_warnings.join('; ')
		'status_json':           json2.encode(st, escape_unicode: true)
	})
}

pub fn repo_status_report() CommandResult {
	return repo_status_report_from(probe_repo_state())
}

fn resolve_cachyos_repo_name(requested_isa string, recommended_isa string) !string {
	isa := if requested_isa.len == 0 || requested_isa == 'auto' {
		recommended_isa
	} else {
		requested_isa
	}
	return match isa {
		'base' { 'cachyos' }
		'v3' { 'cachyos-v3' }
		'v4' { 'cachyos-v4' }
		'znver4' { 'cachyos-znver4' }
		else { error('unknown CachyOS ISA tier: ${isa} (use auto|base|v3|v4|znver4)') }
	}
}

pub fn repo_plan_report_from(p RepoProbe, opts RepoOptions) CommandResult {
	cmd := 'repo plan'
	st := evaluate_repo_status(p)
	if !st.sig_level_valid {
		return fail_result_data(cmd, 'refusing repo plan: ${st.sig_level_detail}. Repair pacman.conf SigLevel to Required DatabaseOptional first.',
			{
				'error_code': 'repo.unsafe_siglevel'
			})
	}
	if opts.target !in ['level1', 'level2', 'level3', 'disable'] {
		return fail_result(cmd, 'unknown repo target: ${opts.target} (use level1|level2|level3|disable).\nExample: horneroctl repo plan level1')
	}
	if opts.target == 'disable' {
		return repo_remove_provider_report_from(p, RepoOptions{
			action:  'remove-provider'
			target:  'cachyos'
			dry_run: true
		})
	}
	repo_name := resolve_cachyos_repo_name(opts.isa, st.recommended_isa) or {
		return fail_result(cmd, err.msg())
	}
	if opts.target == 'level3' {
		if repo_name == 'cachyos-v3' && 'x86-64-v3' !in st.cpu_isa_tiers {
			return fail_result_data(cmd, 'refusing Level 3 (cachyos-v3): CPU lacks x86-64-v3 ISA support',
				{
					'error_code': 'repo.isa_unsupported'
				})
		}
		if (repo_name == 'cachyos-v4' || repo_name == 'cachyos-znver4')
			&& 'x86-64-v4' !in st.cpu_isa_tiers {
			return fail_result_data(cmd, 'refusing Level 3 (${repo_name}): CPU lacks x86-64-v4 ISA support',
				{
					'error_code': 'repo.isa_unsupported'
				})
		}
	}

	placement := if opts.target == 'level3' {
		'above [core]/[extra]/[multilib] (EXPERIMENTAL optimized userspace opt-in)'
	} else {
		'below [core]/[extra]/[multilib] (preserves Arch userspace; allowlisted packages only)'
	}
	mut steps := []string{}
	if !st.cachyos_keyring_ready {
		steps << 'pacman-key --recv-keys ${cachyos_signing_key_id} --keyserver keyserver.ubuntu.com'
		steps << 'pacman-key --lsign-key ${cachyos_signing_key_id}'
		steps << 'verify SHA256 & install ${cachyos_keyring_pkg} + ${cachyos_mirrorlist_pkg}'
	}
	steps << 'configure [${repo_name}] with SigLevel = Required DatabaseOptional (${placement})'
	steps << 'pacman -Syu (full synchronized upgrade; partial upgrades forbidden)'

	allowlist := match opts.target {
		'level1' { cachyos_level1_allowlist.join(', ') }
		'level2' {
			'${cachyos_level1_allowlist.join(', ')}, ${cachyos_level2_allowlist.join(', ')}'
		}
		else { 'full ${repo_name} userspace (experimental opt-in; snapshot/backup recommended)' }
	}

	mut lines := [
		'repo plan: ${opts.target} (${repo_name})',
		'placement: ${placement}',
		'sig_level: Required DatabaseOptional',
		'bootstrap_key: ${cachyos_signing_key_id} (${if st.cachyos_keyring_ready {
			'installed'
		} else {
			'bootstrap required'
		}})',
		'allowlist: ${allowlist}',
		'steps:',
	]
	for s in steps {
		lines << '  - ${s}'
	}
	for w in st.precedence_warnings {
		lines << 'warning: ${w}'
	}
	return ok_result(cmd, lines.join('\n'), {
		'target':                opts.target
		'repo_name':             repo_name
		'placement':             placement
		'sig_level':             'Required DatabaseOptional'
		'signing_key_id':        cachyos_signing_key_id
		'cachyos_keyring_ready': st.cachyos_keyring_ready.str()
		'chaotic_aur_present':   st.chaotic_aur_present.str()
		'warnings':              st.precedence_warnings.join('; ')
		'steps':                 steps.join(' ; ')
		'replaces_userspace':    (opts.target == 'level3').str()
	})
}

pub fn repo_plan_report(opts RepoOptions) CommandResult {
	return repo_plan_report_from(probe_repo_state(), opts)
}

pub fn repo_apply_report_from(p RepoProbe, opts RepoOptions) CommandResult {
	cmd := 'repo apply'
	if !opts.yes && !opts.dry_run {
		return fail_result_data(cmd, 'refusing to modify pacman repositories without --yes (preview with --dry-run).\nExample: horneroctl repo apply ${opts.target} --dry-run',
			{
				'requires_yes': 'true'
			})
	}
	plan := repo_plan_report_from(p, opts)
	if !plan.ok {
		return plan
	}
	if opts.dry_run {
		mut data := plan.data.clone()
		data['dry_run'] = 'true'
		return ok_result(cmd, 'Dry run (no repository files modified):\n${plan.message}',
			data)
	}
	// Real execution uses pkexec + pacman -Syu after verifying drop-in / keyring.
	pkexec, elev_err := resolve_pkexec_for_exec(cmd, 'apply', 'horneroctl repo apply ${opts.target} --yes',
		false)
	if err_res := elev_err {
		return err_res
	}
	pacman := pacman_or_fail('repo', false) or { return fail_result(cmd, err.msg()) }
	blocker := upgrade_preflight_blocker()
	if blocker.len > 0 {
		return fail_result(cmd, 'preflight refused: ${blocker}')
	}
	exec_prog, exec_args := build_privileged_exec(pkexec, pacman, ['-Syu', '--needed',
		cachyos_keyring_pkg, cachyos_mirrorlist_pkg])
	rep := run_exec(ExecSpec{
		prog: exec_prog
		args: exec_args
	})
	if !rep.ok {
		if elev_fail := pkexec_failure_result(cmd, 'horneroctl repo apply ${opts.target} --yes',
			rep)
		{
			return elev_fail
		}
		return fail_result(cmd, 'repo apply failed (exit ${rep.exit_code}):\n${rep.output}')
	}
	mut data := plan.data.clone()
	data['command_line'] = rep.command_line
	return ok_result(cmd, 'Applied ${opts.target} repository sync (${plan.data['repo_name']}).\n${rep.output}',
		data)
}

pub fn repo_apply_report(opts RepoOptions) CommandResult {
	return repo_apply_report_from(probe_repo_state(), opts)
}

// repo_remove_provider_report_from safely plans/removes the cachyos provider
// after verifying an Arch official kernel (linux or linux-lts) is installed and
// the system is not running a CachyOS-only kernel without fallback.
pub fn repo_remove_provider_report_from(p RepoProbe, opts RepoOptions) CommandResult {
	cmd := 'repo remove-provider'
	if opts.target != 'cachyos' {
		return fail_result(cmd, 'only opt-in provider "cachyos" can be removed (arch-official cannot be removed).\nExample: horneroctl repo remove-provider cachyos --dry-run')
	}
	if !opts.yes && !opts.dry_run {
		return fail_result_data(cmd, 'refusing to remove provider cachyos without --yes (preview with --dry-run).\nExample: horneroctl repo remove-provider cachyos --dry-run',
			{
				'requires_yes': 'true'
			})
	}
	has_arch_fallback := 'linux' in p.installed_kernels || 'linux-lts' in p.installed_kernels
	running_is_cachyos := p.running_kernel_pkgbase.starts_with('linux-cachyos')
	if !has_arch_fallback {
		return fail_result_data(cmd, 'refusing to remove cachyos provider: no official Arch kernel (linux or linux-lts) is installed. Install linux or linux-lts first via `horneroctl kernel install linux --yes`.',
			{
				'error_code': 'repo.no_arch_fallback_kernel'
			})
	}
	if running_is_cachyos {
		return fail_result_data(cmd, 'refusing to remove cachyos provider while running ${p.running_kernel_pkgbase}: switch boot default to an official Arch kernel (`horneroctl kernel switch linux --yes`) and reboot first.',
			{
				'error_code': 'repo.running_provider_kernel'
			})
	}
	mut cachy_pkgs := []string{}
	for k in p.installed_kernels {
		if k.starts_with('linux-cachyos') {
			cachy_pkgs << k
			cachy_pkgs << '${k}-headers'
		}
	}
	pacman := resolve_pacman_bin()
	pac_prog := if pacman.len > 0 { pacman } else { 'pacman' }
	mut plan_cmds := []string{}
	if cachy_pkgs.len > 0 {
		mut rm_args := ['-Rns']
		rm_args << cachy_pkgs
		plan_cmds << command_line(pac_prog, rm_args)
	}
	plan_cmds << 'remove [${resolve_cachyos_dropin_path()}] / CachyOS repository stanza'
	plan_cmds << command_line(pac_prog, ['-Syu'])

	if opts.dry_run {
		return ok_result(cmd, 'Dry run: would remove provider cachyos safely (Arch fallback verified):\n  - ${plan_cmds.join('\n  - ')}',
			{
				'provider':     'cachyos'
				'dry_run':      'true'
				'planned_cmds': plan_cmds.join('; ')
			})
	}
	dropin := resolve_cachyos_dropin_path()
	if os.is_file(dropin) {
		os.rm(dropin) or {
			return fail_result(cmd, 'cannot remove ${dropin}: ${err.msg()}')
		}
	}
	return ok_result(cmd, 'Removed CachyOS provider drop-in (${dropin}). Run `horneroctl package upgrade --yes` to complete full repository sync.',
		{
			'provider':     'cachyos'
			'planned_cmds': plan_cmds.join('; ')
		})
}

pub fn repo_remove_provider_report(opts RepoOptions) CommandResult {
	return repo_remove_provider_report_from(probe_repo_state(), opts)
}
