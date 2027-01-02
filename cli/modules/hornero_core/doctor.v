module hornero_core

import os
import x.json2

// terminal_doctor_checks keeps terminal health deterministic and separately
// reports whether a supported choice exists and whether the Shell default can
// actually be launched.
fn terminal_doctor_checks(installed []string, selected string) []DoctorCheck {
	available := installed.filter(it in supported_terminal_defaults)
	mut checks := []DoctorCheck{}
	checks << DoctorCheck{
		name:   'terminal-options'
		ok:     available.len > 0
		detail: if available.len > 0 {
			'available: ${available.join(', ')}'
		} else {
			'none of the supported terminals are installed (witty, kitty, alacritty, ghostty)'
		}
	}
	choice := if selected.len == 0 { 'witty' } else { selected }
	if choice == 'Invalid shell.json' {
		checks << DoctorCheck{
			name:   'shell-terminal'
			ok:     false
			detail: 'Hornero Shell configuration is invalid: shell.json could not be parsed; repair the file before selecting a terminal'
		}
		return checks
	}
	available_label := if available.len > 0 { available.join(', ') } else { 'none installed' }
	checks << DoctorCheck{
		name:   'shell-terminal'
		ok:     choice in available
		detail: if choice in available {
			'${choice} is installed and selected'
		} else if choice !in supported_terminal_defaults {
			'${choice} is selected but unsupported; installed supported choices: ${available_label}'
		} else {
			'${choice} is selected but not installed; available: ${available_label}'
		}
	}
	return checks
}

// resolve_witty_bin locates the Witty terminal binary: HORNERO_WITTY_BIN
// (explicit override), else PATH lookup.
pub fn resolve_witty_bin() string {
	env := os.getenv('HORNERO_WITTY_BIN')
	if env.len > 0 {
		return if os.is_executable(env) { env } else { '' }
	}
	return find_on_path('witty')
}

// witty_theme_matches_scheme verifies that a rendered Witty "Hornero Dynamic"
// theme file matches the active Signal scheme's base background and ink
// foreground colors (case-insensitive hex).
pub fn witty_theme_matches_scheme(content string, theme SignalTheme) bool {
	want_bg := theme.role('base').to_lower()
	want_fg := theme.role('ink').to_lower()
	if want_bg.len == 0 || want_fg.len == 0 {
		return true
	}
	mut got_bg := ''
	mut got_fg := ''
	for line in content.split_into_lines() {
		trimmed := line.trim_space()
		if trimmed.len == 0 || trimmed.starts_with('#') || !trimmed.contains('=') {
			continue
		}
		key := trimmed.all_before('=').trim_space().to_lower()
		val := trimmed.all_after('=').trim_space().to_lower()
		if key == 'background' {
			got_bg = val
		} else if key == 'foreground' {
			got_fg = val
		}
	}
	return got_bg == want_bg && got_fg == want_fg
}

fn validate_witty_config_file(witty_bin string, config_home string, cfg_path string) (bool, string) {
	mut env := os.environ()
	env['XDG_CONFIG_HOME'] = config_home
	mut proc := os.new_process(witty_bin)
	proc.set_args(['+validate-config', '--config-file=${cfg_path}'])
	proc.set_environment(env)
	proc.set_redirect_stdio()
	proc.run()
	out := proc.stdout_slurp()
	err_out := proc.stderr_slurp()
	proc.wait()
	code := proc.code
	proc.close()
	if code == 0 {
		return true, ''
	}
	combined := (out + '\n' + err_out).trim_space()
	mut details := []string{}
	for line in combined.split_into_lines() {
		trimmed := line.trim_space()
		if trimmed.len == 0 || trimmed.contains('[INFO ]') {
			continue
		}
		details << trimmed
	}
	if details.len > 0 {
		return false, details.join('; ')
	}
	return false, 'witty +validate-config exited ${code}'
}

// witty_doctor_checks runs read-only diagnostics for Witty when installed:
// config syntax via `witty +validate-config`, desktop entry availability
// (`com.witty_terminal.witty.desktop`), and `Hornero Dynamic` theme
// existence/freshness against the live Signal scheme.
pub fn witty_doctor_checks(witty_bin string, config_home string, app_dirs []string, live ?SignalTheme) []DoctorCheck {
	if witty_bin.len == 0 {
		return []DoctorCheck{}
	}
	mut checks := []DoctorCheck{}
	cfg_path := os.join_path(config_home, 'witty', 'config.witty')
	if !os.is_file(cfg_path) {
		checks << DoctorCheck{
			name:   'witty-config'
			ok:     true
			warn:   true
			detail: '${cfg_path} not found; run: horneroctl config materialize --dest ${os.home_dir()} --yes'
		}
	} else {
		valid, msg := validate_witty_config_file(witty_bin, config_home, cfg_path)
		checks << DoctorCheck{
			name:   'witty-config'
			ok:     valid
			detail: if valid {
				'${cfg_path} passed witty +validate-config'
			} else {
				'${cfg_path} failed validation: ${msg}'
			}
		}
	}

	mut desktop_path := ''
	for dir in app_dirs {
		cand := os.join_path(dir, 'com.witty_terminal.witty.desktop')
		if os.is_file(cand) {
			desktop_path = cand
			break
		}
	}
	checks << DoctorCheck{
		name:   'witty-desktop-entry'
		ok:     true
		warn:   desktop_path.len == 0
		detail: if desktop_path.len > 0 {
			desktop_path
		} else {
			'com.witty_terminal.witty.desktop not found in XDG application directories'
		}
	}

	theme_path := os.join_path(config_home, 'witty', 'themes', 'Hornero Dynamic')
	if !os.is_file(theme_path) || os.file_size(theme_path) == 0 {
		checks << DoctorCheck{
			name:   'witty-theme'
			ok:     true
			warn:   true
			detail: '${theme_path} missing or empty; run: horneroctl appearance sync --yes'
		}
	} else if t := live {
		raw := os.read_file(theme_path) or { '' }
		fresh := witty_theme_matches_scheme(raw, t)
		checks << DoctorCheck{
			name:   'witty-theme'
			ok:     true
			warn:   !fresh
			detail: if fresh {
				'${theme_path} matches live scheme ${t.id}'
			} else {
				'${theme_path} is stale relative to live scheme ${t.id}; run: horneroctl appearance sync --yes'
			}
		}
	} else {
		checks << DoctorCheck{
			name:   'witty-theme'
			ok:     true
			detail: '${theme_path} present'
		}
	}
	return checks
}

// DoctorCheck is one read-only health probe. doctor never changes anything.
pub struct DoctorCheck {
pub:
	name   string
	ok     bool
	detail string
	// warn marks a check that passes but needs the person's attention or
	// reports an optional capability that is absent. It never counts as a
	// failure and is reported as "warn" so UIs do not draw it as a pass.
	warn bool
}

fn bin_check(name string, prog string) DoctorCheck {
	found := find_on_path(prog)
	if found.len > 0 {
		return DoctorCheck{
			name:   name
			ok:     true
			detail: found
		}
	}
	return DoctorCheck{
		name:   name
		ok:     false
		detail: '${prog} not found on PATH'
	}
}

fn env_check(name string, key string) DoctorCheck {
	v := os.getenv(key)
	if v.len > 0 {
		return DoctorCheck{
			name:   name
			ok:     true
			detail: '${key} is set'
		}
	}
	return DoctorCheck{
		name:   name
		ok:     false
		detail: '${key} is not set'
	}
}

// run_doctor executes all probes. Missing pieces are reported, not fatal to
// the tool itself: doctor always succeeds as a command; per-check ok flags
// carry the verdict (exit code follows the worst check).
pub fn run_doctor() []DoctorCheck {
	p := resolve_paths()
	mut checks := []DoctorCheck{}
	sys_prof := system_profile_result()
	installed_edition := sys_prof.data['edition']
	if is_headless_edition(installed_edition) {
		checks << DoctorCheck{
			name:   'desktop'
			ok:     true
			detail: 'skipped (headless edition: ${installed_edition})'
		}
	} else {
		checks << env_check('wayland-session', 'WAYLAND_DISPLAY')
		comp_kind := active_compositor_backend().kind()
		if comp_kind == .niri {
			checks << DoctorCheck{
				name:   'niri-session'
				ok:     true
				detail: 'Niri compositor session is active'
			}
			checks << bin_check('niri-ipc', compositor_ipc_binary(.niri))
		} else if comp_kind == .hyprland {
			checks << DoctorCheck{
				name:   'hyprland-session'
				ok:     true
				detail: 'HYPRLAND_INSTANCE_SIGNATURE is set'
			}
			checks << bin_check('hyprland-ctl', compositor_ipc_binary(.hyprland))
		} else if comp_kind != .unknown {
			checks << DoctorCheck{
				name:   '${comp_kind}-session'
				ok:     true
				detail: '${comp_kind} compositor session is active'
			}
			ipc_bin := compositor_ipc_binary(comp_kind)
			if ipc_bin.len > 0 {
				checks << bin_check('${comp_kind}-ipc', ipc_bin)
			}
		} else {
			checks << DoctorCheck{
				name:   'compositor-session'
				ok:     false
				detail: 'No recognized Hornero compositor session is active'
			}
		}
		mut installed_terminals := []string{}
		for terminal in supported_terminal_defaults {
			if find_on_path(terminal).len > 0 {
				installed_terminals << terminal
			}
		}
		checks << terminal_doctor_checks(installed_terminals, shell_terminal_id())
		mut witty_app_dirs := [
			os.join_path(xdg_or_home('XDG_DATA_HOME', '.local/share'), 'applications'),
		]
		for d in system_data_dirs() {
			witty_app_dirs << os.join_path(d, 'applications')
		}
		witty_live := read_signal_scheme() or { SignalTheme{} }
		witty_scheme_opt := if witty_live.id.len > 0 { ?SignalTheme(witty_live) } else { none }
		checks << witty_doctor_checks(resolve_witty_bin(), gtk_config_home(), witty_app_dirs,
			witty_scheme_opt)
		checks << bin_check('quickshell-cli', 'qs')
		cfg := shell_config_file(p)
		if os.is_file(cfg) {
			checks << DoctorCheck{
				name:   'shell-config'
				ok:     true
				detail: cfg
			}
		} else {
			// No user shell.json is a supported state, not a failure: the shell
			// runs on its built-in defaults until the user changes a setting.
			checks << DoctorCheck{
				name:   'shell-config'
				ok:     true
				detail: '${cfg} not found; shell will use built-in defaults'
			}
		}
		checks << appearance_doctor_checks()
	}
	checks << grub_boot_menu_doctor_checks('/usr/lib/modules', '/boot', '/boot/grub/grub.cfg')
	checks << wifi_powersave_live_checks()
	// Performance scheduler exclusivity & kernel reboot readiness checks (read-only).
	perf_p := probe_perf_state()
	checks << DoctorCheck{
		name:   'perf-scheduler-exclusivity'
		ok:     perf_p.active_conflicts.len == 0
		detail: if perf_p.active_conflicts.len == 0 {
			'no conflicting scheduler services active (profile=${perf_p.active_profile})'
		} else {
			'conflicting scheduler service(s) active: ${perf_p.active_conflicts.join(', ')} — disable conflicting daemons for SCX exclusivity'
		}
	}
	needs_reboot, reboot_msg := reboot_required()
	checks << DoctorCheck{
		name:   'kernel-modules-coherence'
		ok:     true
		warn:   needs_reboot
		detail: if needs_reboot {
			reboot_msg
		} else {
			'running kernel modules present on disk'
		}
	}
	return checks
}

// WifiConnectionPowersave is one active Wi-Fi connection and its raw
// 802-11-wireless.powersave value as reported by NetworkManager
// ('default', 'ignore', 'enable', 'disable' or '-1'..'2').
pub struct WifiConnectionPowersave {
pub:
	name      string
	powersave string
}

fn wifi_powersave_is_disabled(value string) bool {
	v := value.trim_space().to_lower()
	return v == '2' || v == 'disable' || v == 'disabled'
}

// wifi_powersave_doctor_checks warns when an rtw89 adapter relies on
// Wi-Fi power save. The rtw89_8852ce firmware is known to spam
// 'firmware failed to ack for leaving ps mode' / SER errors and drop
// the link when power save is left at the default; doctor only
// recommends the exact per-connection fix, it never changes it.
// Returns no checks without an rtw89 adapter or active Wi-Fi.
pub fn wifi_powersave_doctor_checks(has_rtw89 bool, connections []WifiConnectionPowersave) []DoctorCheck {
	if !has_rtw89 || connections.len == 0 {
		return []DoctorCheck{}
	}
	mut checks := []DoctorCheck{}
	for conn in connections {
		if wifi_powersave_is_disabled(conn.powersave) {
			checks << DoctorCheck{
				name:   'wifi-powersave'
				ok:     true
				detail: 'rtw89 Wi-Fi power save disabled on connection "${conn.name}"'
			}
		} else {
			shown := conn.powersave.trim_space()
			label := if shown.len == 0 { 'unset' } else { shown }
			safe_name := conn.name.replace('"', '\\"')
			checks << DoctorCheck{
				name:   'wifi-powersave'
				ok:     true
				warn:   true
				detail: 'rtw89 Wi-Fi power save is "${label}" on connection "${conn.name}" (rtw89 power-save firmware instability) — run: nmcli connection modify "${safe_name}" 802-11-wireless.powersave 2'
			}
		}
	}
	return checks
}

fn has_rtw89_adapter() bool {
	if os.is_dir('/sys/module/rtw89_8852ce') || os.is_dir('/sys/module/rtw89_core') {
		return true
	}
	modules := os.read_file('/proc/modules') or { return false }
	for line in modules.split_into_lines() {
		if line.starts_with('rtw89') {
			return true
		}
	}
	return false
}

fn wifi_powersave_live_checks() []DoctorCheck {
	if !has_rtw89_adapter() {
		return []DoctorCheck{}
	}
	nmcli := find_on_path('nmcli')
	if nmcli.len == 0 {
		return []DoctorCheck{}
	}
	list := run_exec(ExecSpec{
		prog:        nmcli
		args:        ['-t', '-f', 'NAME,TYPE', 'connection', 'show', '--active']
		timeout_sec: 5
	})
	if !list.ok {
		return []DoctorCheck{}
	}
	mut connections := []WifiConnectionPowersave{}
	for raw_line in list.output.split_into_lines() {
		line := raw_line.trim_space()
		if line.len == 0 {
			continue
		}
		idx := line.last_index(':') or { continue }
		if line[idx + 1..] != '802-11-wireless' {
			continue
		}
		name := line[..idx].replace('\\:', ':')
		ps := run_exec(ExecSpec{
			prog:        nmcli
			args:        ['-g', '802-11-wireless.powersave', 'connection', 'show', name]
			timeout_sec: 5
		})
		if !ps.ok {
			continue
		}
		connections << WifiConnectionPowersave{
			name:      name
			powersave: ps.output.trim_space()
		}
	}
	return wifi_powersave_doctor_checks(true, connections)
}

// grub_boot_menu_doctor_checks detects a stale GRUB menu where an installed
// Arch kernel package (/usr/lib/modules/<ver>/pkgbase with a matching
// /boot/vmlinuz-<pkgbase>) is absent from grub.cfg (hornero#465).
// Returns no checks on systems without GRUB (e.g., systemd-boot, Limine, containers).
pub fn grub_boot_menu_doctor_checks(modules_dir string, boot_dir string, grub_cfg string) []DoctorCheck {
	if !os.is_file(grub_cfg) {
		return []DoctorCheck{}
	}
	cfg_content := os.read_file(grub_cfg) or {
		return [
			DoctorCheck{
				name:   'grub-boot-menu'
				ok:     true
				warn:   true
				detail: '${grub_cfg} exists but is not readable (${err.msg()}); verify installed kernels are listed in the GRUB menu'
			},
		]
	}
	if !os.is_dir(modules_dir) {
		return []DoctorCheck{}
	}
	entries := os.ls(modules_dir) or { return []DoctorCheck{} }
	mut installed := []string{}
	for entry in entries {
		pkgbase_path := os.join_path(modules_dir, entry, 'pkgbase')
		if !os.is_file(pkgbase_path) {
			continue
		}
		pkgbase := (os.read_file(pkgbase_path) or { continue }).trim_space()
		if pkgbase.len == 0 {
			continue
		}
		img := 'vmlinuz-${pkgbase}'
		if os.is_file(os.join_path(boot_dir, img)) && img !in installed {
			installed << img
		}
	}
	installed.sort()
	if installed.len == 0 {
		return []DoctorCheck{}
	}
	mut listed := map[string]bool{}
	for raw_line in cfg_content.split_into_lines() {
		line := raw_line.trim_space()
		if line.starts_with('#') {
			continue
		}
		if !line.starts_with('linux ') && !line.starts_with('linux\t')
			&& !line.starts_with('linuxefi ') && !line.starts_with('linuxefi\t') {
			continue
		}
		fields := line.fields()
		if fields.len < 2 {
			continue
		}
		kernel_path := fields[1]
		base := os.base(kernel_path)
		if base.starts_with('vmlinuz-') {
			listed[base] = true
		}
	}
	mut missing := []string{}
	for img in installed {
		if img !in listed {
			missing << img
		}
	}
	if missing.len > 0 {
		return [
			DoctorCheck{
				name:   'grub-boot-menu'
				ok:     true
				warn:   true
				detail: 'installed kernel(s) missing from ${grub_cfg}: ${missing.join(', ')} — run: sudo grub-mkconfig -o ${grub_cfg}'
			},
		]
	}
	return [
		DoctorCheck{
			name:   'grub-boot-menu'
			ok:     true
			detail: 'all ${installed.len} installed kernel(s) present in ${grub_cfg} (${installed.join(', ')})'
		},
	]
}

// doctor_result renders checks for display. Every detail passes through
// redact_secrets first, so credential-like KEY=VALUE text (tokens, keys,
// passwords) never reaches human or --json output verbatim.
pub fn doctor_result(checks []DoctorCheck) CommandResult {
	mut lines := []string{}
	mut failed := 0
	mut data := map[string]string{}
	for c in checks {
		mark := if !c.ok {
			'FAIL'
		} else if c.warn {
			'warn'
		} else {
			'ok'
		}
		if !c.ok {
			failed++
		}
		lines << '${mark}  ${c.name}: ${redact_secrets(c.detail)}'
		data[c.name] = if !c.ok {
			'fail'
		} else if c.warn {
			'warn'
		} else {
			'ok'
		}
	}
	if failed == 0 {
		lines << 'doctor: all ${checks.len} checks passed'
	} else {
		lines << 'doctor: ${failed}/${checks.len} checks failed'
	}
	return CommandResult{
		command: 'doctor'
		ok:      failed == 0
		message: lines.join('\n')
		data:    data
	}
}

pub struct DoctorOptions {
pub:
	all         bool
	fix         bool
	dry_run     bool
	yes         bool
	compositors bool
}

// compositor_doctor_checks reports honest per-compositor readiness.
// wlr-* protocol clients are not implemented: reported as warn, never ok.
pub fn compositor_doctor_checks(d CompositorDetection) []DoctorCheck {
	mut checks := []DoctorCheck{}
	if d.kind == .unknown {
		checks << DoctorCheck{
			name:   'compositor-detected'
			ok:     false
			detail: 'no live compositor socket owner or verified env fallback found'
		}
	} else {
		checks << DoctorCheck{
			name:   'compositor-detected'
			ok:     true
			detail: 'backend=${d.backend()} source=${d.source}'
		}
	}
	if d.kind != .unknown && !d.env_fallback {
		checks << DoctorCheck{
			name:   'compositor-socket-owner'
			ok:     true
			detail: 'socket=${d.socket} pid=${d.pid} comm=${d.comm}'
		}
	} else if d.kind != .unknown {
		checks << DoctorCheck{
			name:   'compositor-socket-owner'
			ok:     true
			warn:   true
			detail: 'socket-owner probe missed; verified env fallback used (${d.source})'
		}
	} else {
		checks << DoctorCheck{
			name:   'compositor-socket-owner'
			ok:     false
			detail: 'no Wayland socket owner resolved from /proc/net/unix'
		}
	}
	bin := compositor_ipc_binary(d.kind)
	if bin.len > 0 && find_on_path(bin).len > 0 {
		checks << DoctorCheck{
			name:   'compositor-ipc-binary'
			ok:     true
			detail: '${bin} found on PATH'
		}
	} else if bin.len > 0 {
		checks << DoctorCheck{
			name:   'compositor-ipc-binary'
			ok:     true
			warn:   true
			detail: '${bin} not found on PATH; detection-only for ${d.backend()}'
		}
	} else {
		checks << DoctorCheck{
			name:   'compositor-ipc-binary'
			ok:     true
			warn:   true
			detail: 'no compositor detected; IPC binary check skipped'
		}
	}
	checks << DoctorCheck{
		name:   'wlr-protocols'
		ok:     true
		warn:   true
		detail: 'wlr-output-management, wlr-output-power, wlr-gamma-control and wlr-screencopy are not-implemented in horneroctl yet'
	}
	return checks
}

pub fn doctor_compositors_result() CommandResult {
	det := detect_compositor_detailed()
	res := doctor_result(compositor_doctor_checks(det))
	mut data := res.data.clone()
	data['backend'] = det.backend()
	data['source'] = det.source
	data['env_fallback'] = det.env_fallback.str()
	data['wlr_output_management'] = 'not-implemented'
	data['wlr_output_power'] = 'not-implemented'
	data['wlr_gamma_control'] = 'not-implemented'
	data['wlr_screencopy'] = 'not-implemented'
	return CommandResult{
		command: res.command
		ok:      res.ok
		message: res.message
		data:    data
	}
}

struct DoctorDomainSummary {
	domain  string
	command string
	ok      bool
	skipped bool
	message string
}

fn doctor_domain_applicable() (bool, bool) {
	prof := system_profile_result()
	edition := prof.data['edition']
	_, gaming_present, gaming_err := gaming_selection_state()
	include_gaming := edition == 'gaming' || gaming_present || gaming_err.len > 0
		|| os.is_file(gaming_selection_file())
	mut studio_present := false
	if _, sp := load_studio_selection() {
		studio_present = sp
	}
	include_studio := edition == 'studio' || studio_present || os.is_file(studio_selection_file())
	return include_gaming, include_studio
}

// doctor_all_result aggregates the core desktop doctor with domain doctors
// (recovery, store, bluetooth, and gaming/studio when applicable).
pub fn doctor_all_result() CommandResult {
	include_gaming, include_studio := doctor_domain_applicable()
	return doctor_all_result_for(include_gaming, include_studio)
}

pub fn doctor_all_result_for(include_gaming bool, include_studio bool) CommandResult {
	mut entries := []DoctorDomainSummary{}
	prof := system_profile_result()
	installed_edition := prof.data['edition']
	headless := is_headless_edition(installed_edition)
	if headless {
		entries << DoctorDomainSummary{
			domain:  'desktop'
			command: 'doctor'
			ok:      true
			skipped: true
			message: 'skipped (headless edition: ${installed_edition})'
		}
	} else {
		core_res := doctor_result(run_doctor())
		entries << DoctorDomainSummary{
			domain:  'desktop'
			command: core_res.command
			ok:      core_res.ok
			message: core_res.message
		}
	}
	for item in [
		['recovery', 'recovery doctor'],
		['store', 'store doctor'],
		['bluetooth', 'bluetooth doctor'],
	] {
		domain := item[0]
		if headless && domain in ['store', 'bluetooth'] {
			entries << DoctorDomainSummary{
				domain:  domain
				command: item[1]
				ok:      true
				skipped: true
				message: 'skipped (headless edition: ${installed_edition})'
			}
			continue
		}
		res := match domain {
			'recovery' { recovery_doctor_result() }
			'store' { store_doctor_result() }
			else { bluetooth_doctor_result() }
		}
		entries << DoctorDomainSummary{
			domain:  domain
			command: res.command
			ok:      res.ok
			message: res.message
		}
	}
	if include_gaming {
		res := gaming_doctor_result()
		entries << DoctorDomainSummary{
			domain:  'gaming'
			command: res.command
			ok:      res.ok
			message: res.message
		}
	}
	if include_studio {
		res := studio_doctor_result()
		entries << DoctorDomainSummary{
			domain:  'studio'
			command: res.command
			ok:      res.ok
			message: res.message
		}
	}

	mut lines := []string{}
	mut failed_domains := []string{}
	mut domains := []string{}
	mut data := {
		'mode':            'all'
		'gaming_included': include_gaming.str()
		'studio_included': include_studio.str()
	}
	for e in entries {
		domains << e.domain
		if !e.ok {
			failed_domains << e.domain
		}
		status_label := if !e.ok {
			'fail'
		} else if e.skipped {
			'skipped'
		} else {
			'ok'
		}
		header_label := if !e.ok {
			'FAIL'
		} else if e.skipped {
			'skipped'
		} else {
			'ok'
		}
		data['domain.${e.domain}'] = status_label
		lines << '== ${e.domain} (${header_label}) =='
		lines << redact_secrets(e.message)
	}
	passed := entries.len - failed_domains.len
	lines << 'doctor --all: ${passed}/${entries.len} domains passed (${domains.join(', ')})'
	data['domains'] = domains.join(',')
	data['domain_count'] = entries.len.str()
	data['passed_domains'] = passed.str()
	data['failed_domains'] = failed_domains.join(',')
	data['reports'] = json2.encode(entries, escape_unicode: true)
	return CommandResult{
		command: 'doctor'
		ok:      failed_domains.len == 0
		message: lines.join('\n')
		data:    data
	}
}

struct PlannedFix {
	id           string
	reason       string
	prog         string
	args         []string
	command_line string
}

fn resolve_seed_user_bin() string {
	env := os.getenv('HORNERO_SEED_USER_BIN')
	if env.len > 0 {
		return env
	}
	pack_env := os.getenv('HORNERO_PACKAGED_SEED_BIN')
	if pack_env.len > 0 {
		return pack_env
	}
	return '/usr/share/hornero/seed-user.sh'
}

fn resolve_packaged_bin(env_key string, bin_name string, packaged_path string) string {
	env := os.getenv(env_key)
	if env.len > 0 {
		return env
	}
	on_path := find_on_path(bin_name)
	if on_path.len > 0 {
		return on_path
	}
	return packaged_path
}

fn resolve_hornero_appearance_bin() string {
	return resolve_packaged_bin('HORNERO_APPEARANCE_BIN', 'hornero-appearance', '/usr/share/hornero/bin/hornero-appearance')
}

fn resolve_flathub_ensure_bin() string {
	return resolve_packaged_bin('HORNERO_FLATHUB_ENSURE_BIN', 'hornero-flathub-ensure', '/usr/share/hornero/bin/hornero-flathub-ensure')
}

fn flatpak_has_flathub_remote(fp string) bool {
	if fp.len == 0 {
		return false
	}
	rem := run_exec(ExecSpec{
		prog:        fp
		args:        ['remotes', '--columns=name']
		timeout_sec: 5
	})
	if !rem.ok {
		return false
	}
	for line in rem.output.split_into_lines() {
		fields := line.fields()
		if fields.len > 0 && fields[0] == 'flathub' {
			return true
		}
	}
	return false
}

fn plan_doctor_fixes() []PlannedFix {
	mut fixes := []PlannedFix{}
	p := resolve_paths()
	cfg := shell_config_file(p)
	wp_ptr := resolve_wallpaper_pointer_file()
	if !os.is_file(cfg) || !os.is_file(wp_ptr) || read_wallpaper_pointer().len == 0 {
		mut reasons := []string{}
		if !os.is_file(cfg) {
			reasons << 'Hornero user config missing (${cfg})'
		}
		if !os.is_file(wp_ptr) || read_wallpaper_pointer().len == 0 {
			reasons << 'wallpaper pointer missing (${wp_ptr})'
		}
		seed_bin := resolve_seed_user_bin()
		seed_args := ['--dest', os.home_dir()]
		fixes << PlannedFix{
			id:           'seed-user'
			reason:       reasons.join('; ')
			prog:         seed_bin
			args:         seed_args
			command_line: command_line(seed_bin, seed_args)
		}
	}

	scheme_path := signal_scheme_file()
	if _ := read_signal_scheme() {
	} else {
		app_bin := resolve_hornero_appearance_bin()
		app_prog := if app_bin.len > 0 { app_bin } else { 'hornero-appearance' }
		app_args := ['theme', 'apply', signal_default_theme_id]
		fixes << PlannedFix{
			id:           'signal-scheme'
			reason:       'signal/scheme.json missing or invalid (${scheme_path})'
			prog:         app_bin
			args:         app_args
			command_line: command_line(app_prog, app_args)
		}
	}

	fp := resolve_flatpak_bin()
	if fp.len > 0 && !flatpak_has_flathub_remote(fp) {
		fh_bin := resolve_flathub_ensure_bin()
		fh_prog := if fh_bin.len > 0 { fh_bin } else { 'hornero-flathub-ensure' }
		fixes << PlannedFix{
			id:           'flathub-remote'
			reason:       'flatpak is installed but flathub remote is missing'
			prog:         fh_bin
			args:         []string{}
			command_line: command_line(fh_prog, []string{})
		}
	}
	return fixes
}

// doctor_fix_result plans or applies deterministic, idempotent user-space fixes.
// Without --yes (or with --dry-run), it reports planned remediations without mutating.
pub fn doctor_fix_result(opts DoctorOptions) CommandResult {
	cmd := 'doctor'
	fixes := plan_doctor_fixes()
	mut planned_cmds := []string{}
	mut planned_ids := []string{}
	for f in fixes {
		planned_cmds << f.command_line
		planned_ids << f.id
	}

	if opts.dry_run {
		mut lines := []string{}
		if fixes.len == 0 {
			lines << 'Dry run: no fixes needed; user-space state is healthy.'
		} else {
			lines << 'Dry run: ${fixes.len} planned remediation(s) (no changes made):'
			for f in fixes {
				lines << '  [${f.id}] ${f.reason} -> would run: ${f.command_line}'
			}
		}
		return ok_result(cmd, lines.join('\n'), {
			'mode':          'fix'
			'dry_run':       'true'
			'planned_count': fixes.len.str()
			'planned_ids':   planned_ids.join(',')
			'planned_fixes': planned_cmds.join('; ')
		})
	}

	if !opts.yes {
		mut lines := [
			'refusing to apply doctor fixes without --yes (preview with --dry-run).',
		]
		if fixes.len == 0 {
			lines << 'No fixes currently needed.'
		} else {
			lines << 'Planned remediation(s) (${fixes.len}):'
			for f in fixes {
				lines << '  [${f.id}] ${f.reason} -> ${f.command_line}'
			}
		}
		lines << 'Example: horneroctl doctor --fix --yes'
		return fail_result_data(cmd, lines.join('\n'), {
			'mode':          'fix'
			'requires_yes':  'true'
			'planned_count': fixes.len.str()
			'planned_ids':   planned_ids.join(',')
			'planned_fixes': planned_cmds.join('; ')
		})
	}

	if fixes.len == 0 {
		return ok_result(cmd, 'doctor --fix: nothing to repair; user-space state is already healthy.', {
			'mode':          'fix'
			'applied_count': '0'
			'failed_count':  '0'
			'planned_count': '0'
		})
	}

	mut applied := []string{}
	mut failed := []string{}
	mut lines := []string{}
	for f in fixes {
		if f.prog.len == 0 || !os.exists(f.prog) {
			failed << f.id
			lines << 'FAIL  [${f.id}] executable not found for: ${f.command_line}'
			continue
		}
		rep := run_exec(ExecSpec{
			prog:        f.prog
			args:        f.args
			timeout_sec: 60
		})
		if rep.ok {
			applied << f.id
			lines << 'ok    [${f.id}] ${rep.command_line}'
		} else {
			failed << f.id
			lines << 'FAIL  [${f.id}] ${rep.command_line} (exit ${rep.exit_code}): ${redact_secrets(rep.output)}'
		}
	}
	lines << 'doctor --fix: ${applied.len} applied, ${failed.len} failed'
	data := {
		'mode':          'fix'
		'planned_count': fixes.len.str()
		'applied_count': applied.len.str()
		'applied_ids':   applied.join(',')
		'failed_count':  failed.len.str()
		'failed_ids':    failed.join(',')
		'planned_fixes': planned_cmds.join('; ')
	}
	if failed.len > 0 {
		return fail_result_data(cmd, lines.join('\n'), data)
	}
	return ok_result(cmd, lines.join('\n'), data)
}

// doctor_cmd_result dispatches `horneroctl doctor` options.
pub fn doctor_cmd_result(opts DoctorOptions) CommandResult {
	if opts.fix {
		return doctor_fix_result(opts)
	}
	if opts.compositors {
		return doctor_compositors_result()
	}
	if opts.all {
		return doctor_all_result()
	}
	return doctor_result(run_doctor())
}
