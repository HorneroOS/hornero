module hornero_core

import os
import x.json2

fn read_profile_dropin_files(profile_dir string, is_jack bool, names []string) map[string]string {
	sub := if is_jack {
		os.join_path(profile_dir, 'pipewire', 'jack.conf.d')
	} else {
		os.join_path(profile_dir, 'pipewire', 'pipewire.conf.d')
	}
	return read_dropin_file_map(sub, names)
}

fn is_hornero_managed_dropin(path string) bool {
	body := os.read_file(path) or { return false }
	return body.contains(studio_routing_marker) || body.contains('# HorneroOS Studio')
}

fn load_applied_dropins_receipt() []string {
	raw := os.read_file(profile_managed_dropins_receipt()) or { return [] }
	decoded := json2.decode[[]string](raw) or { return [] }
	return decoded
}

fn save_applied_dropins_receipt(paths []string) {
	mut sorted := paths.clone()
	sorted.sort()
	write_file_atomic(profile_managed_dropins_receipt(), json2.encode(sorted, escape_unicode: true) +
		'\n') or {}
}

fn dropin_sync_needed(live_dir string, live_files map[string]string, target_names []string, target_files map[string]string, tracked_paths []string) bool {
	for fname in target_names {
		target_body := target_files[fname] or { continue }
		live_body := live_files[fname] or { return true }
		if live_body != target_body {
			return true
		}
	}
	for fname, _ in live_files {
		if fname !in target_names {
			full := os.join_path(live_dir, fname)
			if is_hornero_managed_dropin(full) || full in tracked_paths {
				return true
			}
		}
	}
	return false
}

fn compute_profile_diff(p WorkspaceProfile, profile_dir string, live LiveSystemState, domains []string) ([]ProfileDiffEntry, bool, []string, []ProfileMissingAppItem) {
	mut changes := []ProfileDiffEntry{}
	mut will_restart_pw := false
	tracked := load_applied_dropins_receipt()
	if 'experience' in domains && 'experience' in p.domains {
		if p.experience.mode.len > 0 && p.experience.mode != live.experience.mode {
			changes << ProfileDiffEntry{
				domain:  'experience'
				field:   'mode'
				current: live.experience.mode
				target:  p.experience.mode
			}
		}
		if p.experience.theme.len > 0 && p.experience.theme != live.experience.theme {
			changes << ProfileDiffEntry{
				domain:  'experience'
				field:   'theme'
				current: live.experience.theme
				target:  p.experience.theme
			}
		}
		if p.experience.layout_preset.len > 0
			&& p.experience.layout_preset != live.experience.layout_preset {
			changes << ProfileDiffEntry{
				domain:  'experience'
				field:   'layout_preset'
				current: live.experience.layout_preset
				target:  p.experience.layout_preset
			}
		}
	}
	if 'audio' in domains && 'audio' in p.domains {
		if p.audio.studio_audio_mode.len > 0
			&& p.audio.studio_audio_mode != live.audio.studio_audio_mode {
			changes << ProfileDiffEntry{
				domain:  'audio'
				field:   'studio_audio_mode'
				current: live.audio.studio_audio_mode
				target:  p.audio.studio_audio_mode
			}
		}
		if p.audio.clock_rate.len > 0 && p.audio.clock_rate != live.audio.clock_rate {
			changes << ProfileDiffEntry{
				domain:  'audio'
				field:   'clock_rate'
				current: live.audio.clock_rate
				target:  p.audio.clock_rate
			}
		}
		if p.audio.clock_quantum.len > 0 && p.audio.clock_quantum != live.audio.clock_quantum {
			changes << ProfileDiffEntry{
				domain:  'audio'
				field:   'clock_quantum'
				current: live.audio.clock_quantum
				target:  p.audio.clock_quantum
			}
		}
		if p.audio.clock_min_quantum.len > 0
			&& p.audio.clock_min_quantum != live.audio.clock_min_quantum {
			changes << ProfileDiffEntry{
				domain:  'audio'
				field:   'clock_min_quantum'
				current: live.audio.clock_min_quantum
				target:  p.audio.clock_min_quantum
			}
		}
		if p.audio.clock_max_quantum.len > 0
			&& p.audio.clock_max_quantum != live.audio.clock_max_quantum {
			changes << ProfileDiffEntry{
				domain:  'audio'
				field:   'clock_max_quantum'
				current: live.audio.clock_max_quantum
				target:  p.audio.clock_max_quantum
			}
		}
		if p.audio.default_sink.len > 0 && p.audio.default_sink != live.audio.default_sink {
			changes << ProfileDiffEntry{
				domain:  'audio'
				field:   'default_sink'
				current: live.audio.default_sink
				target:  p.audio.default_sink
			}
		}
		if p.audio.default_source.len > 0 && p.audio.default_source != live.audio.default_source {
			changes << ProfileDiffEntry{
				domain:  'audio'
				field:   'default_source'
				current: live.audio.default_source
				target:  p.audio.default_source
			}
		}
		pw_target := read_profile_dropin_files(profile_dir, false, p.audio.pipewire_dropins)
		jack_target := read_profile_dropin_files(profile_dir, true, p.audio.jack_dropins)
		pw_changed := dropin_sync_needed(studio_pipewire_dropin_dir(), live.pw_dropin_files,
			p.audio.pipewire_dropins, pw_target, tracked)
		jack_changed := dropin_sync_needed(studio_jack_dropin_dir(), live.jack_dropin_files,
			p.audio.jack_dropins, jack_target, tracked)
		if pw_changed {
			changes << ProfileDiffEntry{
				domain:  'audio'
				field:   'pipewire_dropins'
				current: live.audio.pipewire_dropins.join(',')
				target:  p.audio.pipewire_dropins.join(',')
			}
		}
		if jack_changed {
			changes << ProfileDiffEntry{
				domain:  'audio'
				field:   'jack_dropins'
				current: live.audio.jack_dropins.join(',')
				target:  p.audio.jack_dropins.join(',')
			}
		}
		will_restart_pw = pw_changed || jack_changed
		mut missing_links := []string{}
		for l in p.audio.links {
			if l !in live.audio.links {
				missing_links << l
			}
		}
		if missing_links.len > 0 {
			changes << ProfileDiffEntry{
				domain:  'audio'
				field:   'links'
				current: '${live.audio.links.len} link(s)'
				target:  '${missing_links.len} link(s) to connect'
			}
		}
	}
	if 'power' in domains && 'power' in p.domains {
		if p.power.profile.len > 0 && p.power.profile != live.power.profile {
			changes << ProfileDiffEntry{
				domain:  'power'
				field:   'profile'
				current: live.power.profile
				target:  p.power.profile
			}
		}
		if p.power.idle_inhibitor != live.power.idle_inhibitor {
			changes << ProfileDiffEntry{
				domain:  'power'
				field:   'idle_inhibitor'
				current: live.power.idle_inhibitor.str()
				target:  p.power.idle_inhibitor.str()
			}
		}
	}
	if 'extensions' in domains && 'extensions' in p.domains {
		mut cur_ext := live.extensions.enabled.clone()
		cur_ext.sort()
		mut tgt_ext := p.extensions.enabled.clone()
		tgt_ext.sort()
		if cur_ext != tgt_ext {
			changes << ProfileDiffEntry{
				domain:  'extensions'
				field:   'enabled'
				current: cur_ext.join(',')
				target:  tgt_ext.join(',')
			}
		}
	}
	mut missing_apps := []ProfileMissingAppItem{}
	if 'apps' in domains && 'apps' in p.domains {
		live_apps, _, _ := evaluate_profile_apps(p.apps, live.proc_names)
		for a in live_apps {
			if !a.running {
				missing_apps << ProfileMissingAppItem{
					id:        a.id
					name:      a.name
					exec:      a.exec
					category:  a.category
					installed: a.installed
				}
			}
		}
		if missing_apps.len > 0 {
			mut names := []string{}
			for m in missing_apps {
				names << m.id
			}
			changes << ProfileDiffEntry{
				domain:  'apps'
				field:   'missing_apps'
				current: 'not running'
				target:  names.join(',')
			}
		}
	}
	_, hw_missing := check_profile_hardware(p, live.audio_snapshot)
	return changes, will_restart_pw, hw_missing, missing_apps
}

pub fn profile_diff_result(id string) CommandResult {
	cmd := 'profile diff'
	if !valid_profile_id(id) {
		return fail_result(cmd, 'invalid profile id: ${id}.\nExample: horneroctl profile diff music-prod')
	}
	dir := resolve_profile_dir_for_id(id)
	p := read_profile_from_dir(dir) or {
		return fail_result(cmd, 'profile not found: ${id}.\nRun: horneroctl profile list')
	}
	live := capture_live_system_state()
	changes, will_restart_pw, hw_missing, missing_apps := compute_profile_diff(p, dir,
		live, p.domains)
	mut lines := ['Diff for profile "${id}" (${changes.len} change(s), will_restart_pipewire=${will_restart_pw}):']
	for c in changes {
		lines << '  [${c.domain}] ${c.field}: "${c.current}" -> "${c.target}"'
	}
	if hw_missing.len > 0 {
		lines << 'Missing hardware: ${hw_missing.join(', ')}'
	}
	return ok_result(cmd, lines.join('\n'), {
		'id':                    id
		'changes_count':         '${changes.len}'
		'changes':               json2.encode(changes, escape_unicode: true)
		'will_restart_pipewire': will_restart_pw.str()
		'hardware_missing':      json2.encode(hw_missing, escape_unicode: true)
		'missing_apps':          json2.encode(missing_apps, escape_unicode: true)
	})
}

fn sync_dropin_dir(live_dir string, target_names []string, target_files map[string]string, tracked_in []string) !(bool, []string, []string) {
	mut changed := false
	mut new_tracked := []string{}
	mut warnings := []string{}
	os.mkdir_all(live_dir) or { return error('cannot create ${live_dir}: ${err.msg()}') }
	for fname in target_names {
		body := target_files[fname] or { continue }
		dest := os.join_path(live_dir, fname)
		existing := os.read_file(dest) or { '' }
		if !os.is_file(dest) || existing != body {
			write_file_atomic(dest, body)!
			changed = true
		}
		if !is_hornero_managed_dropin(dest) && dest !in new_tracked {
			new_tracked << dest
		}
	}
	if entries := os.ls(live_dir) {
		for e in entries {
			if !e.ends_with('.conf') || e in target_names {
				continue
			}
			full := os.join_path(live_dir, e)
			if !os.is_file(full) || os.is_link(full) {
				continue
			}
			if is_hornero_managed_dropin(full) || full in tracked_in {
				os.rm(full) or {
					warnings << 'could not remove ${full}: ${err.msg()}'
					continue
				}
				changed = true
			} else {
				warnings << 'preserved unmanaged drop-in: ${full}'
			}
		}
	}
	return changed, new_tracked, warnings
}

fn build_detached_launch_cmd(exec_cmd []string) (string, []string) {
	sr := resolve_systemd_run_bin()
	if sr.len > 0 {
		mut args := ['--user', '--scope', '--no-block']
		args << exec_cmd
		return sr, args
	}
	setsid := find_on_path('setsid')
	if setsid.len > 0 {
		mut args := ['-f']
		args << exec_cmd
		return setsid, args
	}
	mut fallback_args := ['--user', '--scope', '--no-block']
	fallback_args << exec_cmd
	return 'systemd-run', fallback_args
}

fn launch_app_detached(app ProfileAppLive) (bool, string, string) {
	if !app.installed || app.exec.len == 0 {
		return false, '', 'application "${app.id}" is not installed'
	}
	prog, args := build_detached_launch_cmd(app.exec)
	if find_on_path(prog).len > 0 {
		rep := run_exec(ExecSpec{
			prog:        prog
			args:        args
			timeout_sec: 5
		})
		if !rep.ok {
			return false, rep.command_line, 'failed to launch ${app.id}: ${rep.output}'
		}
		return true, rep.command_line, ''
	}
	// Fallback: spawn detached child process directly when neither systemd-run nor setsid exists.
	bin := find_on_path(app.exec[0])
	if bin.len == 0 {
		return false, command_line(app.exec[0], app.exec[1..]), 'executable not found: ${app.exec[0]}'
	}
	mut proc := os.new_process(bin)
	proc.set_args(app.exec[1..])
	proc.run()
	return true, command_line(bin, app.exec[1..]), ''
}

fn apply_loaded_profile(p WorkspaceProfile, profile_dir string, domains []string, no_restart_pw bool, launch_apps bool, target_label string) CommandResult {
	cmd := if target_label == 'revert' { 'profile revert' } else { 'profile apply' }
	live := capture_live_system_state()
	// Auto-create baseline if missing, and auto-save current live state to `previous` before mutating.
	base_dir := profile_baseline_dir()
	if !os.is_file(os.join_path(base_dir, 'profile.json')) {
		base_apps := read_live_apps(live.proc_names, []string{}, false) or { []ProfileApp{} }
		base_prof := build_profile_from_live('baseline', 'Baseline', 'Automatic initial baseline snapshot',
			profile_all_domains.clone(), live, base_apps, '')
		write_profile_dir(base_dir, base_prof, live.pw_dropin_files, live.jack_dropin_files) or {
			return fail_result(cmd, 'cannot create baseline snapshot: ${err.msg()}')
		}
	}
	prev_apps := read_live_apps(live.proc_names, []string{}, false) or { []ProfileApp{} }
	prev_prof := build_profile_from_live('previous', 'Previous', 'Automatic pre-apply snapshot',
		profile_all_domains.clone(), live, prev_apps, '')
	write_profile_dir(profile_previous_dir(), prev_prof, live.pw_dropin_files, live.jack_dropin_files) or {
		return fail_result(cmd, 'cannot save previous state snapshot: ${err.msg()}')
	}

	mut warnings := []string{}
	mut pw_restarted := false

	// 1. Experience domain
	if 'experience' in domains && 'experience' in p.domains {
		if p.experience.mode.len > 0 && p.experience.mode != live.experience.mode {
			if shell_ipc_bypassed() {
				warnings << 'shell IPC bypassed; experience mode "${p.experience.mode}" not applied'
			} else {
				qs := resolve_qs_bin()
				if qs.len == 0 {
					warnings << 'qs not found; experience mode "${p.experience.mode}" not applied'
				} else {
					rep := run_exec(ExecSpec{
						prog:        qs
						args:        ['-c', 'hornero', 'ipc', 'call', 'experience', 'set',
							p.experience.mode]
						timeout_sec: 8
					})
					if !rep.ok {
						warnings << 'experience mode set failed: ${rep.output}'
					}
				}
			}
		}
		if p.experience.theme.len > 0 && p.experience.theme != live.experience.theme {
			t_res := theme_apply_native(p.experience.theme, '', false)
			if !t_res.ok {
				warnings << 'theme "${p.experience.theme}" not applied: ${t_res.message}'
			}
		}
		if p.experience.layout_preset.len > 0
			&& p.experience.layout_preset != live.experience.layout_preset {
			pr_res := preset_apply_report(PresetApplyOptions{
				name: p.experience.layout_preset
				yes:  true
			})
			if !pr_res.ok {
				warnings << 'layout preset "${p.experience.layout_preset}" not applied: ${pr_res.message}'
			}
		}
	}

	// 2. Audio domain
	if 'audio' in domains && 'audio' in p.domains {
		if p.audio.studio_audio_mode.len > 0
			&& p.audio.studio_audio_mode != live.audio.studio_audio_mode {
			m_res := studio_audio_mode_set_result(p.audio.studio_audio_mode, true)
			if !m_res.ok {
				warnings << 'studio audio mode "${p.audio.studio_audio_mode}" not updated: ${m_res.message}'
			}
		}
		pw_target := read_profile_dropin_files(profile_dir, false, p.audio.pipewire_dropins)
		jack_target := read_profile_dropin_files(profile_dir, true, p.audio.jack_dropins)
		tracked := load_applied_dropins_receipt()
		pw_changed, pw_tracked, pw_warns := sync_dropin_dir(studio_pipewire_dropin_dir(),
			p.audio.pipewire_dropins, pw_target, tracked) or {
			return fail_result(cmd, 'failed syncing PipeWire drop-ins: ${err.msg()}')
		}
		jack_changed, jack_tracked, jack_warns := sync_dropin_dir(studio_jack_dropin_dir(),
			p.audio.jack_dropins, jack_target, tracked) or {
			return fail_result(cmd, 'failed syncing JACK drop-ins: ${err.msg()}')
		}
		warnings << pw_warns
		warnings << jack_warns
		mut combined_tracked := pw_tracked.clone()
		combined_tracked << jack_tracked
		save_applied_dropins_receipt(combined_tracked)

		if (pw_changed || jack_changed) && !no_restart_pw {
			restarted, r_warn := restart_user_pipewire()
			pw_restarted = restarted
			if r_warn.len > 0 {
				warnings << r_warn
			}
		}
		// Apply PipeWire clock runtime settings (min/max before quantum).
		clock_pairs := [
			['clock.min-quantum', p.audio.clock_min_quantum, live.audio.clock_min_quantum],
			['clock.max-quantum', p.audio.clock_max_quantum, live.audio.clock_max_quantum],
			['clock.quantum', p.audio.clock_quantum, live.audio.clock_quantum],
			['clock.rate', p.audio.clock_rate, live.audio.clock_rate],
		]
		mut need_clock := false
		for pair in clock_pairs {
			if pair[1].len > 0 && pair[1] != pair[2] {
				need_clock = true
				break
			}
		}
		if need_clock {
			if resolve_pw_metadata_bin().len == 0 {
				warnings << 'pw-metadata not found; PipeWire runtime clock values not updated'
			} else {
				for pair in clock_pairs {
					if pair[1].len > 0 && pair[1] != pair[2] {
						if !set_pw_setting(pair[0], pair[1]) {
							warnings << 'could not set PipeWire runtime ${pair[0]}=${pair[1]}'
						}
					}
				}
			}
		}
		// Re-read audio snapshot if PipeWire restarted; otherwise reuse.
		post_audio := if pw_restarted { read_live_audio_snapshot() } else { live.audio_snapshot }
		pactl := resolve_pactl_bin()
		if p.audio.default_sink.len > 0 && p.audio.default_sink != post_audio.default_sink {
			mut sink_present := false
			for s in post_audio.sinks {
				if s.name == p.audio.default_sink {
					sink_present = true
					break
				}
			}
			if !post_audio.pactl_available {
				warnings << 'pactl unavailable; default sink "${p.audio.default_sink}" not set'
			} else if !sink_present {
				warnings << 'hardware sink missing: ${p.audio.default_sink}'
			} else if pactl.len > 0 {
				rep := run_exec(ExecSpec{
					prog:        pactl
					args:        ['set-default-sink', p.audio.default_sink]
					timeout_sec: 5
				})
				if !rep.ok {
					warnings << 'could not set default sink ${p.audio.default_sink}: ${rep.output}'
				}
			}
		}
		if p.audio.default_source.len > 0 && p.audio.default_source != post_audio.default_source {
			mut source_present := false
			for s in post_audio.sources {
				if s.name == p.audio.default_source {
					source_present = true
					break
				}
			}
			if !post_audio.pactl_available {
				warnings << 'pactl unavailable; default source "${p.audio.default_source}" not set'
			} else if !source_present {
				warnings << 'hardware source missing: ${p.audio.default_source}'
			} else if pactl.len > 0 {
				rep := run_exec(ExecSpec{
					prog:        pactl
					args:        ['set-default-source', p.audio.default_source]
					timeout_sec: 5
				})
				if !rep.ok {
					warnings << 'could not set default source ${p.audio.default_source}: ${rep.output}'
				}
			}
		}
		// Restore PipeWire links best-effort.
		if p.audio.links.len > 0 {
			pw_link := resolve_pw_link_bin()
			if pw_link.len == 0 {
				warnings << 'pw-link not found; audio graph links not restored'
			} else {
				cur_links := if pw_restarted { read_live_pw_links() } else { live.audio.links }
				for link in p.audio.links {
					if link in cur_links {
						continue
					}
					parts := link.split(' -> ')
					if parts.len != 2 {
						continue
					}
					rep := run_exec(ExecSpec{
						prog:        pw_link
						args:        [parts[0].trim_space(), parts[1].trim_space()]
						timeout_sec: 4
					})
					if !rep.ok {
						warnings << 'pw-link failed for "${link}": ${rep.output}'
					}
				}
			}
		}
		// Move active matching streams best-effort.
		if p.audio.stream_routes.len > 0 && post_audio.pactl_available && pactl.len > 0 {
			for st in post_audio.streams {
				for route in p.audio.stream_routes {
					if st.app == route.app && st.sink != route.sink {
						rep := run_exec(ExecSpec{
							prog:        pactl
							args:        ['move-sink-input', st.id, route.sink]
							timeout_sec: 4
						})
						if !rep.ok {
							warnings << 'could not move stream #${st.id} (${st.app}) to ${route.sink}: ${rep.output}'
						}
						break
					}
				}
			}
		}
	}

	// 3. Power domain
	if 'power' in domains && 'power' in p.domains {
		if p.power.profile.len > 0 && p.power.profile != live.power.profile {
			pp := resolve_powerprofilesctl_bin()
			if pp.len == 0 {
				warnings << 'powerprofilesctl not found; power profile "${p.power.profile}" not set'
			} else {
				rep := run_exec(ExecSpec{
					prog:        pp
					args:        ['set', p.power.profile]
					timeout_sec: 5
				})
				if !rep.ok {
					warnings << 'powerprofilesctl set ${p.power.profile} failed: ${rep.output}'
				}
			}
		}
		if p.power.idle_inhibitor != live.power.idle_inhibitor {
			if shell_ipc_bypassed() {
				warnings << 'shell IPC bypassed; idle inhibitor state not changed'
			} else {
				qs := resolve_qs_bin()
				if qs.len == 0 {
					warnings << 'qs not found; idle inhibitor state not changed'
				} else {
					action := if p.power.idle_inhibitor { 'enable' } else { 'disable' }
					rep := run_exec(ExecSpec{
						prog:        qs
						args:        ['-c', 'hornero', 'ipc', 'call', 'idleInhibitor', action]
						timeout_sec: 4
					})
					if !rep.ok {
						warnings << 'idleInhibitor ${action} failed: ${rep.output}'
					}
				}
			}
		}
	}

	// 4. Extensions domain (never removes payloads)
	if 'extensions' in domains && 'extensions' in p.domains {
		_, receipts := community_plugin_roots()
		mut installed_ids := []string{}
		if os.is_dir(receipts) {
			mut files := os.ls(receipts) or { []string{} }
			files.sort()
			for f in files {
				if !f.ends_with('.json') {
					continue
				}
				raw := os.read_file(os.join_path(receipts, f)) or { continue }
				rec := json2.decode[CommunityPluginReceipt](raw) or { continue }
				installed_ids << rec.id
				should_enable := rec.id in p.extensions.enabled
				if should_enable && !rec.enabled {
					r := community_plugin_enable_report(CommunityPluginOptions{
						value: rec.id
						yes:   true
					})
					if !r.ok {
						warnings << 'could not enable extension ${rec.id}: ${r.message}'
					}
				} else if !should_enable && rec.enabled {
					r := community_plugin_disable_report(CommunityPluginOptions{
						value: rec.id
						yes:   true
					})
					if !r.ok {
						warnings << 'could not disable extension ${rec.id}: ${r.message}'
					}
				}
			}
		}
		for want_id in p.extensions.enabled {
			if want_id !in installed_ids {
				warnings << 'extension not installed: ${want_id}'
			}
		}
	}

	// 5. Apps domain
	mut missing_apps := []ProfileMissingAppItem{}
	mut launched_apps := []string{}
	if 'apps' in domains && 'apps' in p.domains {
		live_apps, _, _ := evaluate_profile_apps(p.apps, live.proc_names)
		for a in live_apps {
			if !a.running {
				if launch_apps && a.installed {
					ok, _, l_warn := launch_app_detached(a)
					if ok {
						launched_apps << a.id
					} else {
						if l_warn.len > 0 {
							warnings << l_warn
						}
						missing_apps << ProfileMissingAppItem{
							id:        a.id
							name:      a.name
							exec:      a.exec
							category:  a.category
							installed: a.installed
						}
					}
				} else {
					missing_apps << ProfileMissingAppItem{
						id:        a.id
						name:      a.name
						exec:      a.exec
						category:  a.category
						installed: a.installed
					}
				}
			}
		}
	}

	write_active_profile_id(p.id) or {
		warnings << 'failed to update active.txt: ${err.msg()}'
	}

	mut msg := 'Applied profile "${p.id}" (previous state saved).'
	if pw_restarted {
		msg += ' PipeWire restarted.'
	}
	if launched_apps.len > 0 {
		msg += ' Launched: ${launched_apps.join(', ')}.'
	}
	if missing_apps.len > 0 {
		mut m_ids := []string{}
		for m in missing_apps {
			m_ids << m.id
		}
		msg += ' Not running: ${m_ids.join(', ')}.'
	}
	if warnings.len > 0 {
		msg += ' Warnings (${warnings.len}): ${warnings.join('; ')}'
	}
	return ok_result(cmd, msg, {
		'id':                 p.id
		'previous_saved':     'true'
		'pipewire_restarted': pw_restarted.str()
		'missing_apps':       json2.encode(missing_apps, escape_unicode: true)
		'launched_apps':      json2.encode(launched_apps, escape_unicode: true)
		'warnings':           json2.encode(warnings, escape_unicode: true)
	})
}

pub fn profile_apply_result(opts ProfileApplyOptions) CommandResult {
	cmd := 'profile apply'
	if !valid_profile_id(opts.id) {
		return fail_result(cmd, 'invalid profile id: ${opts.id}.\nExample: horneroctl profile apply music-prod --dry-run')
	}
	if !opts.yes && !opts.dry_run {
		return fail_result(cmd, 'applying profile "${opts.id}" requires --yes (preview with --dry-run).\nExample: horneroctl profile apply ${opts.id} --dry-run')
	}
	dir := resolve_profile_dir_for_id(opts.id)
	p := read_profile_from_dir(dir) or {
		return fail_result(cmd, 'profile not found: ${opts.id}.\nRun: horneroctl profile list')
	}
	domains := if opts.domains.len > 0 {
		normalize_profile_domains(opts.domains) or { return fail_result(cmd, err.msg()) }
	} else {
		p.domains.clone()
	}
	if opts.dry_run {
		live := capture_live_system_state()
		changes, will_restart_pw, hw_missing, missing_apps := compute_profile_diff(p,
			dir, live, domains)
		return ok_result(cmd, 'Dry run: would save previous state and apply "${opts.id}" (${changes.len} change(s), restart_pipewire=${will_restart_pw && !opts.no_restart_pipewire}). Nothing was changed.',
			{
				'dry_run':               'true'
				'id':                    opts.id
				'changes_count':         '${changes.len}'
				'changes':               json2.encode(changes, escape_unicode: true)
				'will_restart_pipewire': (will_restart_pw && !opts.no_restart_pipewire).str()
				'hardware_missing':      json2.encode(hw_missing, escape_unicode: true)
				'missing_apps':          json2.encode(missing_apps, escape_unicode: true)
			})
	}
	return apply_loaded_profile(p, dir, domains, opts.no_restart_pipewire, opts.launch_apps,
		'apply')
}
