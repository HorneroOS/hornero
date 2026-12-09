module hornero_core

import os
import x.json2

fn read_live_experience() ProfileExperience {
	paths := resolve_paths()
	mut mode := ''
	exp_file := os.join_path(paths.state_dir, 'hornero', 'experience.json')
	if raw := os.read_file(exp_file) {
		if decoded := json2.decode[map[string]json2.Any](raw) {
			if 'mode' in decoded && decoded['mode'] is string {
				mode = decoded['mode'].str().trim_space()
			}
		}
	}
	if mode.len == 0 && !shell_ipc_bypassed() {
		qs := resolve_qs_bin()
		if qs.len > 0 {
			rep := run_exec(ExecSpec{
				prog:        qs
				args:        ['-c', 'hornero', 'ipc', 'call', 'experience', 'get']
				timeout_sec: 4
			})
			if rep.ok && valid_experience_mode(rep.output.trim_space()) {
				mode = rep.output.trim_space()
			}
		}
	}
	mut theme := ''
	scheme_path := signal_scheme_file()
	if os.is_file(scheme_path) {
		if s := read_signal_scheme() {
			theme = s.id
		} else {
			theme = scheme_json_field(scheme_path, 'id')
		}
	} else if os.is_file(scheme_state_file()) {
		theme = resolve_signal_selection().id
	}
	mut layout_preset := ''
	sc := shell_config_file(paths)
	if raw := os.read_file(sc) {
		if decoded := json2.decode[map[string]json2.Any](raw) {
			for k in ['layoutPreset', 'layout_preset', 'preset'] {
				if k in decoded && decoded[k] is string && decoded[k].str().trim_space().len > 0 {
					layout_preset = decoded[k].str().trim_space()
					break
				}
			}
		}
	}
	if layout_preset.len == 0 {
		layout_preset = current_preset_name()
	}
	return ProfileExperience{
		mode:          mode
		theme:         theme
		layout_preset: layout_preset
	}
}

fn list_conf_files(dir string) []string {
	if !os.is_dir(dir) {
		return []
	}
	entries := os.ls(dir) or { return [] }
	mut out := []string{}
	for e in entries {
		if !e.ends_with('.conf') {
			continue
		}
		p := os.join_path(dir, e)
		if os.is_file(p) && !os.is_link(p) {
			out << e
		}
	}
	out.sort()
	return out
}

fn find_qpwgraph_patchbay() string {
	dir := os.join_path(resolve_paths().config_dir, 'qpwgraph')
	if !os.is_dir(dir) {
		return ''
	}
	mut entries := os.ls(dir) or { return '' }
	entries.sort()
	for e in entries {
		if e.ends_with('.qpwgraph') {
			p := os.join_path(dir, e)
			if os.is_file(p) {
				return p
			}
		}
	}
	return ''
}

fn read_live_pw_links() []string {
	bin := resolve_pw_link_bin()
	if bin.len == 0 {
		return []
	}
	rep := run_exec(ExecSpec{
		prog:        bin
		args:        ['-l']
		timeout_sec: 5
	})
	if !rep.ok {
		return []
	}
	return parse_pw_links(rep.output)
}

fn read_live_power() ProfilePower {
	mut prof := ''
	pp := resolve_powerprofilesctl_bin()
	if pp.len > 0 {
		rep := run_exec(ExecSpec{
			prog:        pp
			args:        ['get']
			timeout_sec: 4
		})
		if rep.ok {
			prof = rep.output.trim_space()
		}
	}
	mut idle := false
	if !shell_ipc_bypassed() {
		qs := resolve_qs_bin()
		if qs.len > 0 {
			rep := run_exec(ExecSpec{
				prog:        qs
				args:        ['-c', 'hornero', 'ipc', 'call', 'idleInhibitor', 'isEnabled']
				timeout_sec: 4
			})
			if rep.ok {
				v := rep.output.trim_space().to_lower()
				idle = v in ['true', '1', 'enabled', 'yes']
			}
		}
	}
	return ProfilePower{
		profile:        prof
		idle_inhibitor: idle
	}
}

fn read_live_extensions() ProfileExtensions {
	_, receipts := community_plugin_roots()
	if !os.is_dir(receipts) {
		return ProfileExtensions{}
	}
	entries := os.ls(receipts) or { return ProfileExtensions{} }
	mut enabled := []string{}
	for e in entries {
		if !e.ends_with('.json') {
			continue
		}
		p := os.join_path(receipts, e)
		if !os.is_file(p) || os.is_link(p) {
			continue
		}
		raw := os.read_file(p) or { continue }
		rec := json2.decode[CommunityPluginReceipt](raw) or { continue }
		if rec.enabled && rec.id.len > 0 && rec.id !in enabled {
			enabled << rec.id
		}
	}
	enabled.sort()
	return ProfileExtensions{
		enabled: enabled
	}
}

fn read_live_apps(proc_names []string, extra_apps []string, no_apps bool) ![]ProfileApp {
	mut apps := []ProfileApp{}
	mut seen := map[string]bool{}
	if !no_apps {
		for cat in companion_app_catalog() {
			if proc_matches_entry(proc_names, cat) {
				_, exec_cmd := app_exec_installed(ProfileApp{
					id:   cat.id
					exec: cat.exec
				})
				apps << ProfileApp{
					id:            cat.id
					name:          cat.name
					exec:          exec_cmd
					process_match: cat.process_match
					category:      cat.category
				}
				seen[cat.id] = true
			}
		}
	}
	for raw in extra_apps {
		app := resolve_profile_app_spec(raw)!
		if app.id !in seen {
			apps << app
			seen[app.id] = true
		}
	}
	apps.sort(a.id < b.id)
	return apps
}

struct LiveSystemState {
	experience        ProfileExperience
	audio             ProfileAudio
	audio_snapshot    LiveAudioSnapshot
	pw_dropin_files   map[string]string
	jack_dropin_files map[string]string
	power             ProfilePower
	extensions        ProfileExtensions
	proc_names        []string
}

fn read_dropin_file_map(dir string, names []string) map[string]string {
	mut out := map[string]string{}
	for n in names {
		p := os.join_path(dir, n)
		if body := os.read_file(p) {
			out[n] = body
		}
	}
	return out
}

fn capture_live_system_state() LiveSystemState {
	exp := read_live_experience()
	st_mode, _ := load_studio_mode() or { StudioModeState{}, false }
	pw_rt := read_pw_runtime()
	audio_snap := read_live_audio_snapshot()
	mut sink_desc := ''
	for s in audio_snap.sinks {
		if s.name == audio_snap.default_sink {
			sink_desc = s.description
			break
		}
	}
	mut source_desc := ''
	for s in audio_snap.sources {
		if s.name == audio_snap.default_source {
			source_desc = s.description
			break
		}
	}
	pw_dir := studio_pipewire_dropin_dir()
	jack_dir := studio_jack_dropin_dir()
	pw_names := list_conf_files(pw_dir)
	jack_names := list_conf_files(jack_dir)
	mut routes := []ProfileStreamRoute{}
	mut route_seen := map[string]bool{}
	for st in audio_snap.streams {
		key := '${st.app}=>${st.sink}'
		if st.app.len > 0 && st.sink.len > 0 && key !in route_seen {
			route_seen[key] = true
			routes << ProfileStreamRoute{
				app:  st.app
				sink: st.sink
			}
		}
	}
	audio := ProfileAudio{
		studio_audio_mode:   st_mode.audio_mode
		clock_rate:          pw_rt.settings['clock.rate'] or { '' }
		clock_quantum:       pw_rt.settings['clock.quantum'] or { '' }
		clock_min_quantum:   pw_rt.settings['clock.min-quantum'] or { '' }
		clock_max_quantum:   pw_rt.settings['clock.max-quantum'] or { '' }
		default_sink:        audio_snap.default_sink
		default_sink_desc:   sink_desc
		default_source:      audio_snap.default_source
		default_source_desc: source_desc
		pipewire_dropins:    pw_names
		jack_dropins:        jack_names
		links:               read_live_pw_links()
		stream_routes:       routes
		qpwgraph_patchbay:   find_qpwgraph_patchbay()
	}
	return LiveSystemState{
		experience:        exp
		audio:             audio
		audio_snapshot:    audio_snap
		pw_dropin_files:   read_dropin_file_map(pw_dir, pw_names)
		jack_dropin_files: read_dropin_file_map(jack_dir, jack_names)
		power:             read_live_power()
		extensions:        read_live_extensions()
		proc_names:        profile_running_proc_names()
	}
}

fn build_profile_from_live(id string, name string, desc string, domains []string, live LiveSystemState, apps []ProfileApp, existing_created string) WorkspaceProfile {
	now := profile_iso_now()
	created := if existing_created.len > 0 { existing_created } else { now }
	host := os.hostname() or { '' }
	mut p := WorkspaceProfile{
		api_version: profile_api_version
		kind:        profile_kind
		id:          id
		name:        if name.len > 0 { name } else { id }
		description: desc
		hostname:    host
		created_at:  created
		updated_at:  now
		domains:     domains
	}
	if 'experience' in domains {
		p.experience = live.experience
	}
	if 'audio' in domains {
		p.audio = live.audio
	}
	if 'power' in domains {
		p.power = live.power
	}
	if 'extensions' in domains {
		p.extensions = live.extensions
	}
	if 'apps' in domains {
		p.apps = apps
	}
	return p
}

fn write_profile_dir(dir string, p WorkspaceProfile, pw_files map[string]string, jack_files map[string]string) ! {
	os.mkdir_all(dir) or { return error('cannot create ${dir}: ${err.msg()}') }
	pw_sub := os.join_path(dir, 'pipewire', 'pipewire.conf.d')
	jack_sub := os.join_path(dir, 'pipewire', 'jack.conf.d')
	if os.is_dir(pw_sub) {
		os.rmdir_all(pw_sub) or {}
	}
	if os.is_dir(jack_sub) {
		os.rmdir_all(jack_sub) or {}
	}
	os.mkdir_all(pw_sub) or { return error('cannot create ${pw_sub}: ${err.msg()}') }
	os.mkdir_all(jack_sub) or { return error('cannot create ${jack_sub}: ${err.msg()}') }
	if 'audio' in p.domains {
		for fname in p.audio.pipewire_dropins {
			if body := pw_files[fname] {
				write_file_atomic(os.join_path(pw_sub, fname), body)!
			}
		}
		for fname in p.audio.jack_dropins {
			if body := jack_files[fname] {
				write_file_atomic(os.join_path(jack_sub, fname), body)!
			}
		}
	}
	write_file_atomic(os.join_path(dir, 'profile.json'), json2.encode(p, escape_unicode: true) + '\n')!
}

fn check_profile_hardware(p WorkspaceProfile, snap LiveAudioSnapshot) (string, []string) {
	if 'audio' !in p.domains || (p.audio.default_sink.len == 0 && p.audio.default_source.len == 0) {
		return 'ok', []string{}
	}
	if !snap.pactl_available {
		return 'unknown', []string{}
	}
	mut missing := []string{}
	if p.audio.default_sink.len > 0 {
		mut found := false
		for s in snap.sinks {
			if s.name == p.audio.default_sink {
				found = true
				break
			}
		}
		if !found {
			missing << p.audio.default_sink
		}
	}
	if p.audio.default_source.len > 0 {
		mut found := false
		for s in snap.sources {
			if s.name == p.audio.default_source {
				found = true
				break
			}
		}
		if !found {
			missing << p.audio.default_source
		}
	}
	if missing.len > 0 {
		return 'degraded', missing
	}
	return 'ok', []string{}
}

fn evaluate_profile_apps(apps []ProfileApp, proc_names []string) ([]ProfileAppLive, int, int) {
	mut live_apps := []ProfileAppLive{}
	mut running_count := 0
	mut missing_count := 0
	for app in apps {
		installed, exec_cmd := app_exec_installed(app)
		running := proc_matches_app(proc_names, app)
		if running {
			running_count++
		} else {
			missing_count++
		}
		live_apps << ProfileAppLive{
			id:        app.id
			name:      app.name
			exec:      exec_cmd
			category:  app.category
			installed: installed
			running:   running
		}
	}
	return live_apps, running_count, missing_count
}

pub fn profile_list_result() CommandResult {
	profiles_dir := resolve_profiles_dir()
	base_dir := profile_baseline_dir()
	prev_dir := profile_previous_dir()
	has_baseline := os.is_file(os.join_path(base_dir, 'profile.json'))
	has_previous := os.is_file(os.join_path(prev_dir, 'profile.json'))
	active_id := read_active_profile_id()
	audio_snap := read_live_audio_snapshot()
	proc_names := profile_running_proc_names()
	mut items := []ProfileSummaryItem{}
	if has_baseline {
		if p := read_profile_from_dir(base_dir) {
			hw_status, hw_missing := check_profile_hardware(p, audio_snap)
			_, running_cnt, missing_cnt := evaluate_profile_apps(p.apps, proc_names)
			items << ProfileSummaryItem{
				id:               'baseline'
				name:             p.name
				description:      p.description
				created_at:       p.created_at
				updated_at:       p.updated_at
				is_baseline:      true
				is_active:        active_id == 'baseline'
				domains:          p.domains
				apps_count:       p.apps.len
				apps_running:     running_cnt
				apps_missing:     missing_cnt
				hardware_status:  hw_status
				hardware_missing: hw_missing
			}
		}
	}
	if os.is_dir(profiles_dir) {
		mut entries := os.ls(profiles_dir) or { []string{} }
		entries.sort()
		for e in entries {
			if !valid_profile_id(e) || e in profile_reserved_ids {
				continue
			}
			dir := os.join_path(profiles_dir, e)
			if !os.is_dir(dir) {
				continue
			}
			if p := read_profile_from_dir(dir) {
				hw_status, hw_missing := check_profile_hardware(p, audio_snap)
				_, running_cnt, missing_cnt := evaluate_profile_apps(p.apps, proc_names)
				items << ProfileSummaryItem{
					id:               p.id
					name:             p.name
					description:      p.description
					created_at:       p.created_at
					updated_at:       p.updated_at
					is_baseline:      false
					is_active:        active_id == p.id
					domains:          p.domains
					apps_count:       p.apps.len
					apps_running:     running_cnt
					apps_missing:     missing_cnt
					hardware_status:  hw_status
					hardware_missing: hw_missing
				}
			}
		}
	}
	mut lines := []string{}
	if items.len == 0 {
		lines << 'No profiles captured yet.'
	} else {
		for item in items {
			mark := if item.is_active { '*' } else { ' ' }
			tag := if item.is_baseline { ' [baseline]' } else { '' }
			lines << '${mark} ${item.id}${tag}: ${item.name} (domains: ${item.domains.join(',')}, apps: ${item.apps_running}/${item.apps_count} running, hw: ${item.hardware_status})'
		}
	}
	lines << '${items.len} profile(s), active: ${if active_id.len > 0 { active_id } else { 'none' }}'
	return ok_result('profile list', lines.join('\n'), {
		'active':       active_id
		'has_baseline': has_baseline.str()
		'has_previous': has_previous.str()
		'count':        '${items.len}'
		'profiles':     json2.encode(items, escape_unicode: true)
	})
}

pub fn profile_show_result(id string) CommandResult {
	cmd := 'profile show'
	if !valid_profile_id(id) {
		return fail_result(cmd, 'invalid profile id: ${id}.\nExample: horneroctl profile show music-prod')
	}
	dir := resolve_profile_dir_for_id(id)
	p := read_profile_from_dir(dir) or {
		return fail_result(cmd, 'profile not found: ${id}.\nRun: horneroctl profile list')
	}
	audio_snap := read_live_audio_snapshot()
	hw_status, hw_missing := check_profile_hardware(p, audio_snap)
	live_apps, _, _ := evaluate_profile_apps(p.apps, profile_running_proc_names())
	active_id := read_active_profile_id()
	detail := ProfileShowDetail{
		api_version:      p.api_version
		kind:             p.kind
		id:               p.id
		name:             p.name
		description:      p.description
		hostname:         p.hostname
		created_at:       p.created_at
		updated_at:       p.updated_at
		is_baseline:      id == 'baseline'
		is_active:        active_id == id
		domains:          p.domains
		experience:       p.experience
		audio:            p.audio
		power:            p.power
		extensions:       p.extensions
		apps:             p.apps
		apps_live:        live_apps
		hardware_status:  hw_status
		hardware_missing: hw_missing
	}
	mut lines := [
		'Profile: ${p.id} (${p.name})',
		'Domains: ${p.domains.join(', ')}',
		'Hardware: ${hw_status}${if hw_missing.len > 0 {
			' (missing: ' + hw_missing.join(', ') + ')'
		} else {
			''
		}}',
		'Experience: mode=${p.experience.mode}, theme=${p.experience.theme}, layout=${p.experience.layout_preset}',
		'Audio: mode=${p.audio.studio_audio_mode}, rate=${p.audio.clock_rate}, quantum=${p.audio.clock_quantum}, sink=${p.audio.default_sink}, dropins=${p.audio.pipewire_dropins.len + p.audio.jack_dropins.len}, links=${p.audio.links.len}',
		'Power: profile=${p.power.profile}, idle_inhibitor=${p.power.idle_inhibitor}',
		'Extensions (${p.extensions.enabled.len}): ${p.extensions.enabled.join(', ')}',
		'Apps (${live_apps.len}):',
	]
	for a in live_apps {
		lines << '  ${a.id} (${a.name}) [installed=${a.installed}, running=${a.running}]'
	}
	return ok_result(cmd, lines.join('\n'), {
		'id':               p.id
		'hardware_status':  hw_status
		'hardware_missing': json2.encode(hw_missing, escape_unicode: true)
		'profile':          json2.encode(detail, escape_unicode: true)
	})
}

pub fn profile_capture_result(opts ProfileCaptureOptions) CommandResult {
	cmd := 'profile capture'
	if !valid_profile_id(opts.id) {
		return fail_result(cmd, 'invalid profile id: ${opts.id} (lowercase [a-z0-9][a-z0-9_-]*, max 64 chars).\nExample: horneroctl profile capture music-prod --yes')
	}
	if opts.id in profile_reserved_ids {
		return fail_result(cmd, '"${opts.id}" is a reserved snapshot name managed automatically by horneroctl.\nExample: horneroctl profile capture music-prod --yes')
	}
	domains := normalize_profile_domains(opts.domains) or {
		return fail_result(cmd, err.msg())
	}
	if !opts.yes && !opts.dry_run {
		return fail_result(cmd, 'capturing profile "${opts.id}" requires --yes (preview with --dry-run).\nExample: horneroctl profile capture ${opts.id} --dry-run')
	}
	for raw in opts.apps {
		resolve_profile_app_spec(raw) or { return fail_result(cmd, err.msg()) }
	}
	base_dir := profile_baseline_dir()
	will_create_baseline := !os.is_file(os.join_path(base_dir, 'profile.json'))
	target_dir := resolve_profile_dir_for_id(opts.id)
	if opts.dry_run {
		return ok_result(cmd, 'Dry run: would capture profile "${opts.id}" at ${target_dir} (domains: ${domains.join(', ')})${if will_create_baseline {
			' after creating initial baseline snapshot'
		} else {
			''
		}}. Nothing was written.',
			{
				'dry_run':              'true'
				'id':                   opts.id
				'path':                 target_dir
				'domains':              domains.join(',')
				'will_create_baseline': will_create_baseline.str()
			})
	}
	live := capture_live_system_state()
	if will_create_baseline {
		base_apps := read_live_apps(live.proc_names, []string{}, false) or { []ProfileApp{} }
		base_prof := build_profile_from_live('baseline', 'Baseline', 'Automatic initial baseline snapshot',
			profile_all_domains.clone(), live, base_apps, '')
		write_profile_dir(base_dir, base_prof, live.pw_dropin_files, live.jack_dropin_files) or {
			return fail_result(cmd, 'cannot write baseline snapshot: ${err.msg()}')
		}
	}
	apps := if 'apps' in domains {
		read_live_apps(live.proc_names, opts.apps, opts.no_apps) or {
			return fail_result(cmd, err.msg())
		}
	} else {
		[]ProfileApp{}
	}
	mut existing_created := ''
	if prev := read_profile_from_dir(target_dir) {
		existing_created = prev.created_at
	}
	prof := build_profile_from_live(opts.id, opts.name, opts.description, domains, live,
		apps, existing_created)
	write_profile_dir(target_dir, prof, live.pw_dropin_files, live.jack_dropin_files) or {
		return fail_result(cmd, 'cannot write profile ${opts.id}: ${err.msg()}')
	}
	if opts.activate {
		write_active_profile_id(opts.id) or {
			return fail_result(cmd, 'profile saved, but failed to mark active: ${err.msg()}')
		}
	}
	return ok_result(cmd, 'Captured profile "${opts.id}" at ${target_dir} (domains: ${domains.join(', ')}, apps: ${apps.len})${if will_create_baseline {
		' (initial baseline snapshot created)'
	} else {
		''
	}}.', {
		'id':               opts.id
		'path':             target_dir
		'baseline_created': will_create_baseline.str()
		'active':           if opts.activate { opts.id } else { read_active_profile_id() }
		'profile':          json2.encode(prof, escape_unicode: true)
	})
}
