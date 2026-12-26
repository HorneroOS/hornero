module hornero_core

import os
import time
import x.json2

// Universal 5-domain HorneroOS Workspace Profiles & Snapshots (`horneroctl profile`).
//
// Captures, diffs, applies, reverts, launches companion apps for, and
// exports/imports composable workspace profiles spanning 5 domains:
// experience, audio, power, extensions, apps.

pub const profile_api_version = 'hornero.os/v1'
pub const profile_kind = 'WorkspaceProfile'
pub const profile_bundle_kind = 'WorkspaceProfileBundle'

pub const profile_all_domains = ['experience', 'audio', 'power', 'extensions', 'apps']

const profile_reserved_ids = ['baseline', 'previous']

const profile_blocked_daemons = [
	'pipewire',
	'pipewire-pulse',
	'wireplumber',
	'systemd',
	'quickshell',
	'qs',
	'bash',
	'sh',
	'zsh',
	'fish',
	'dbus-daemon',
	'dbus-broker',
	'hyprland',
	'niri',
	'xwayland',
]

pub struct ProfileStreamRoute {
pub:
	app  string
	sink string
}

pub struct ProfileExperience {
pub mut:
	mode          string
	theme         string
	layout_preset string
}

pub struct ProfileAudio {
pub mut:
	studio_audio_mode   string
	clock_rate          string
	clock_quantum       string
	clock_min_quantum   string
	clock_max_quantum   string
	default_sink        string
	default_sink_desc   string
	default_source      string
	default_source_desc string
	pipewire_dropins    []string
	jack_dropins        []string
	links               []string
	stream_routes       []ProfileStreamRoute
	qpwgraph_patchbay   string
}

pub struct ProfilePower {
pub mut:
	profile        string
	idle_inhibitor bool
}

pub struct ProfileExtensions {
pub mut:
	enabled []string
}

pub struct ProfileApp {
pub:
	id            string
	name          string
	exec          []string
	process_match string
	category      string
}

pub struct WorkspaceProfile {
pub mut:
	api_version string = profile_api_version
	kind        string = profile_kind
	id          string
	name        string
	description string
	hostname    string
	created_at  string
	updated_at  string
	domains     []string
	experience  ProfileExperience
	audio       ProfileAudio
	power       ProfilePower
	extensions  ProfileExtensions
	apps        []ProfileApp
}

pub struct WorkspaceProfileBundle {
pub:
	api_version           string = profile_api_version
	kind                  string = profile_bundle_kind
	portable              bool
	profile               WorkspaceProfile
	pipewire_dropin_files map[string]string
	jack_dropin_files     map[string]string
}

pub struct ProfileAppLive {
pub:
	id        string
	name      string
	exec      []string
	category  string
	installed bool
	running   bool
}

pub struct ProfileSummaryItem {
pub:
	id               string
	name             string
	description      string
	created_at       string
	updated_at       string
	is_baseline      bool
	is_active        bool
	domains          []string
	apps_count       int
	apps_running     int
	apps_missing     int
	hardware_status  string
	hardware_missing []string
}

pub struct ProfileShowDetail {
pub:
	api_version      string
	kind             string
	id               string
	name             string
	description      string
	hostname         string
	created_at       string
	updated_at       string
	is_baseline      bool
	is_active        bool
	domains          []string
	experience       ProfileExperience
	audio            ProfileAudio
	power            ProfilePower
	extensions       ProfileExtensions
	apps             []ProfileApp
	apps_live        []ProfileAppLive
	hardware_status  string
	hardware_missing []string
}

pub struct ProfileDiffEntry {
pub:
	domain  string
	field   string
	current string
	target  string
}

pub struct ProfileMissingAppItem {
pub:
	id        string
	name      string
	exec      []string
	category  string
	installed bool
}

pub struct ProfileCaptureOptions {
pub:
	id          string
	name        string
	description string
	domains     []string
	apps        []string
	no_apps     bool
	activate    bool
	dry_run     bool
	yes         bool
}

pub struct ProfileApplyOptions {
pub:
	id                  string
	domains             []string
	no_restart_pipewire bool
	launch_apps         bool
	dry_run             bool
	yes                 bool
}

pub struct ProfileRevertOptions {
pub:
	to                  string = 'previous'
	no_restart_pipewire bool
	dry_run             bool
	yes                 bool
}

struct CompanionCatalogEntry {
	id            string
	name          string
	exec          []string
	process_match string
	aliases       []string
	category      string
}

fn companion_app_catalog() []CompanionCatalogEntry {
	return [
		CompanionCatalogEntry{
			id:            'reaper'
			name:          'REAPER'
			exec:          ['reaper']
			process_match: 'reaper'
			aliases:       ['reaper']
			category:      'audio'
		},
		CompanionCatalogEntry{
			id:            'qpwgraph'
			name:          'qpwgraph'
			exec:          ['qpwgraph']
			process_match: 'qpwgraph'
			aliases:       ['qpwgraph']
			category:      'audio'
		},
		CompanionCatalogEntry{
			id:            'discord'
			name:          'Discord'
			exec:          ['discord']
			process_match: 'discord'
			aliases:       ['discord', 'discordcanary', 'discordptb']
			category:      'comms'
		},
		CompanionCatalogEntry{
			id:            'obs'
			name:          'OBS Studio'
			exec:          ['obs']
			process_match: 'obs'
			aliases:       ['obs', 'obs-studio']
			category:      'studio'
		},
		CompanionCatalogEntry{
			id:            'zen-browser'
			name:          'Zen Browser'
			exec:          ['zen-browser']
			process_match: 'zen'
			aliases:       ['zen', 'zen-browser', 'zen-bin']
			category:      'browser'
		},
		CompanionCatalogEntry{
			id:            'firefox'
			name:          'Firefox'
			exec:          ['firefox']
			process_match: 'firefox'
			aliases:       ['firefox', 'firefox-bin']
			category:      'browser'
		},
		CompanionCatalogEntry{
			id:            'chromium'
			name:          'Chromium'
			exec:          ['chromium']
			process_match: 'chromium'
			aliases:       ['chromium', 'chromium-bin']
			category:      'browser'
		},
		CompanionCatalogEntry{
			id:            'ardour'
			name:          'Ardour'
			exec:          ['ardour8']
			process_match: 'ardour'
			aliases:       ['ardour', 'ardour8', 'ardour7']
			category:      'audio'
		},
		CompanionCatalogEntry{
			id:            'carla'
			name:          'Carla'
			exec:          ['carla']
			process_match: 'carla'
			aliases:       ['carla']
			category:      'audio'
		},
		CompanionCatalogEntry{
			id:            'guitarix'
			name:          'Guitarix'
			exec:          ['guitarix']
			process_match: 'guitarix'
			aliases:       ['guitarix']
			category:      'audio'
		},
		CompanionCatalogEntry{
			id:            'blender'
			name:          'Blender'
			exec:          ['blender']
			process_match: 'blender'
			aliases:       ['blender']
			category:      'creative'
		},
		CompanionCatalogEntry{
			id:            'krita'
			name:          'Krita'
			exec:          ['krita']
			process_match: 'krita'
			aliases:       ['krita']
			category:      'creative'
		},
		CompanionCatalogEntry{
			id:            'kdenlive'
			name:          'Kdenlive'
			exec:          ['kdenlive']
			process_match: 'kdenlive'
			aliases:       ['kdenlive']
			category:      'video'
		},
		CompanionCatalogEntry{
			id:            'gimp'
			name:          'GIMP'
			exec:          ['gimp']
			process_match: 'gimp'
			aliases:       ['gimp']
			category:      'creative'
		},
		CompanionCatalogEntry{
			id:            'inkscape'
			name:          'Inkscape'
			exec:          ['inkscape']
			process_match: 'inkscape'
			aliases:       ['inkscape']
			category:      'creative'
		},
		CompanionCatalogEntry{
			id:            'godot'
			name:          'Godot'
			exec:          ['godot']
			process_match: 'godot'
			aliases:       ['godot', 'godot4']
			category:      'dev'
		},
		CompanionCatalogEntry{
			id:            'audacity'
			name:          'Audacity'
			exec:          ['audacity']
			process_match: 'audacity'
			aliases:       ['audacity']
			category:      'audio'
		},
		CompanionCatalogEntry{
			id:            'pavucontrol'
			name:          'PulseAudio Volume Control'
			exec:          ['pavucontrol']
			process_match: 'pavucontrol'
			aliases:       ['pavucontrol']
			category:      'audio'
		},
		CompanionCatalogEntry{
			id:            'helvum'
			name:          'Helvum'
			exec:          ['helvum']
			process_match: 'helvum'
			aliases:       ['helvum']
			category:      'audio'
		},
		CompanionCatalogEntry{
			id:            'witty'
			name:          'Witty'
			exec:          ['witty']
			process_match: 'witty'
			aliases:       ['witty', 'com.witty_terminal.witty']
			category:      'dev'
		},
		CompanionCatalogEntry{
			id:            'kitty'
			name:          'Kitty'
			exec:          ['kitty']
			process_match: 'kitty'
			aliases:       ['kitty']
			category:      'dev'
		},
		CompanionCatalogEntry{
			id:            'alacritty'
			name:          'Alacritty'
			exec:          ['alacritty']
			process_match: 'alacritty'
			aliases:       ['alacritty']
			category:      'dev'
		},
		CompanionCatalogEntry{
			id:            'ghostty'
			name:          'Ghostty'
			exec:          ['ghostty']
			process_match: 'ghostty'
			aliases:       ['ghostty', 'com.mitchellh.ghostty']
			category:      'dev'
		},
	]
}

pub fn resolve_profiles_dir() string {
	env := os.getenv('HORNERO_PROFILES_DIR')
	if env.len > 0 {
		return env
	}
	return os.join_path(resolve_paths().config_dir, 'hornero', 'profiles')
}

pub fn resolve_profiles_state_dir() string {
	env := os.getenv('HORNERO_PROFILES_STATE_DIR')
	if env.len > 0 {
		return env
	}
	return os.join_path(resolve_paths().state_dir, 'hornero', 'profiles')
}

pub fn resolve_systemd_run_bin() string {
	return leaf_bin('HORNERO_SYSTEMD_RUN_BIN', 'systemd-run')
}

fn profile_active_file() string {
	return os.join_path(resolve_profiles_state_dir(), 'active.txt')
}

fn profile_baseline_dir() string {
	return os.join_path(resolve_profiles_state_dir(), 'baseline')
}

fn profile_previous_dir() string {
	return os.join_path(resolve_profiles_state_dir(), 'previous')
}

fn profile_managed_dropins_receipt() string {
	return os.join_path(resolve_profiles_state_dir(), 'applied-dropins.json')
}

// valid_profile_id validates lowercase [a-z0-9][a-z0-9_-]*, max 64 chars, no path escapes.
pub fn valid_profile_id(id string) bool {
	if id.len == 0 || id.len > 64 || id.contains('/') || id.contains('..') || id.contains('\x00') {
		return false
	}
	first := id[0]
	if !((first >= `a` && first <= `z`) || (first >= `0` && first <= `9`)) {
		return false
	}
	for c in id.bytes() {
		if !((c >= `a` && c <= `z`) || (c >= `0` && c <= `9`) || c == `_` || c == `-`) {
			return false
		}
	}
	return true
}

pub fn normalize_profile_domains(raw []string) ![]string {
	if raw.len == 0 {
		return profile_all_domains.clone()
	}
	mut out := []string{}
	for item in raw {
		for part in item.split(',') {
			d := part.trim_space()
			if d.len == 0 {
				continue
			}
			if d !in profile_all_domains {
				return error('unknown domain "${d}" (expected: ${profile_all_domains.join(', ')})')
			}
			if d !in out {
				out << d
			}
		}
	}
	if out.len == 0 {
		return profile_all_domains.clone()
	}
	return out
}

fn profile_iso_now() string {
	return time.utc().custom_format('YYYY-MM-DDTHH:mm:ss') + 'Z'
}

fn read_active_profile_id() string {
	raw := os.read_file(profile_active_file()) or { return '' }
	return raw.trim_space()
}

fn write_active_profile_id(id string) ! {
	write_file_atomic(profile_active_file(), id + '\n')!
}

fn resolve_profile_dir_for_id(id string) string {
	if id == 'baseline' {
		return profile_baseline_dir()
	}
	if id == 'previous' {
		return profile_previous_dir()
	}
	return os.join_path(resolve_profiles_dir(), id)
}

fn read_profile_from_dir(dir string) !WorkspaceProfile {
	path := os.join_path(dir, 'profile.json')
	if !os.is_file(path) {
		return error('profile not found at ${path}')
	}
	raw := os.read_file(path) or { return error('cannot read ${path}: ${err.msg()}') }
	p := json2.decode[WorkspaceProfile](raw) or {
		return error('invalid profile JSON at ${path}: ${err.msg()}')
	}
	if p.id.len == 0 {
		return error('profile at ${path} is missing id')
	}
	return p
}

fn profile_running_proc_names() []string {
	mut lines := []string{}
	if env := os.getenv_opt('HORNERO_PROFILE_RUNNING_PROCS') {
		for part in env.replace(',', '\n').split_into_lines() {
			t := part.trim_space()
			if t.len > 0 {
				lines << t
			}
		}
	} else {
		lines = collect_proc_cmdlines()
	}
	mut names := []string{}
	for c in lines {
		base := c.split(' ').first().all_after_last('/').trim_space().to_lower()
		if base.len > 0 && base !in names {
			names << base
		}
	}
	return names
}

fn proc_matches_entry(proc_names []string, entry CompanionCatalogEntry) bool {
	for p in proc_names {
		if p == entry.process_match || p in entry.aliases || p == entry.id {
			return true
		}
	}
	return false
}

fn proc_matches_app(proc_names []string, app ProfileApp) bool {
	pm := app.process_match.to_lower()
	id_l := app.id.to_lower()
	exec0 := if app.exec.len > 0 { app.exec[0].all_after_last('/').to_lower() } else { '' }
	for cat in companion_app_catalog() {
		if cat.id == app.id {
			return proc_matches_entry(proc_names, cat)
		}
	}
	for p in proc_names {
		if (pm.len > 0 && p == pm) || (id_l.len > 0 && p == id_l)
			|| (exec0.len > 0 && p == exec0) {
			return true
		}
	}
	return false
}

fn app_exec_installed(app ProfileApp) (bool, []string) {
	if app.exec.len > 0 && find_on_path(app.exec[0]).len > 0 {
		return true, app.exec
	}
	for cat in companion_app_catalog() {
		if cat.id == app.id {
			for alias in cat.aliases {
				if find_on_path(alias).len > 0 {
					return true, [alias]
				}
			}
		}
	}
	return false, app.exec
}

fn is_blocked_daemon(name string) bool {
	base := name.trim_space().all_after_last('/').to_lower()
	return base in profile_blocked_daemons
}

fn sanitize_custom_app_id(raw string) string {
	base := raw.trim_space().all_after_last('/').to_lower()
	mut out := []u8{}
	for c in base.bytes() {
		if (c >= `a` && c <= `z`) || (c >= `0` && c <= `9`) || c == `-` || c == `_` {
			out << c
		} else {
			out << `-`
		}
	}
	res := out.bytestr().trim('-')
	if res.len > 64 {
		return res[..64]
	}
	return res
}

fn resolve_profile_app_spec(spec string) !ProfileApp {
	t := spec.trim_space()
	if t.len == 0 {
		return error('empty --app value')
	}
	if is_blocked_daemon(t) {
		return error('refusing to capture system daemon "${t}" as a companion app')
	}
	tl := t.to_lower()
	for cat in companion_app_catalog() {
		if tl == cat.id || tl == cat.process_match || tl in cat.aliases {
			_, exec_cmd := app_exec_installed(ProfileApp{
				id:   cat.id
				exec: cat.exec
			})
			return ProfileApp{
				id:            cat.id
				name:          cat.name
				exec:          exec_cmd
				process_match: cat.process_match
				category:      cat.category
			}
		}
	}
	id := sanitize_custom_app_id(t)
	if id.len == 0 {
		return error('invalid --app value "${t}"')
	}
	return ProfileApp{
		id:            id
		name:          t
		exec:          [t]
		process_match: t.all_after_last('/').to_lower()
		category:      'custom'
	}
}
