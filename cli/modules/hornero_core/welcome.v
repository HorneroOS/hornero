module hornero_core

import os
import time
import x.json2

// Portable Welcome state contract (Hornero-wide, UI-agnostic).
//
// Owner: HorneroOS/hornero. The state file is the single source of truth
// for first-login/onboarding semantics; any future frontend (Quickshell
// today, another session tomorrow) reads and writes this file without
// user data (docs/PATH_CONTRACT.md row 13).
//
// File: `$XDG_STATE_HOME/hornero/welcome/state.json`
// (override with HORNERO_WELCOME_STATE_FILE).
//
// Shape (schemaVersion 2, 100% backwards-compatible with v1 state.json):
//
//	{
//	  "schemaVersion": 2,
//	  "showOnLogin": true,
//	  "firstRunCompleted": false,
//	  "firstRunCompletedAt": "",
//	  "lastSeenReleaseVersion": "",
//	  "contentRevision": "p2",
//	  "lastSeenContentRevision": "",
//	  "lastVisitedScene": "arrival",
//	  "personality": "cozy",
//	  "firstOpenedAt": "",
//	  "lastOpenedAt": ""
//	}
//
// Preview transaction file (single-writer contract):
// `$XDG_STATE_HOME/hornero/welcome-preview-tx.json`
// (override with HORNERO_WELCOME_PREVIEW_TX_FILE).

// welcome_schema_version is the current Welcome state schema version.
pub const welcome_schema_version = 2

// welcome_content_revision identifies the current Welcome content set.
pub const welcome_content_revision = 'p2'

const welcome_valid_scenes = ['arrival', 'personalize', 'workstation', 'companion', 'practice',
	'extensions', 'showcase', 'trust', 'ready']

pub const welcome_preview_tx_schema_version = 1

// WelcomeState is the decoded contract. `source` is provenance metadata
// ('defaults' when no usable file existed, else 'file'); it is never
// persisted.
pub struct WelcomeState {
pub:
	schema_version             int
	show_on_login              bool
	first_run_completed        bool
	first_run_completed_at     string
	last_seen_release_version  string
	content_revision           string
	last_seen_content_revision string
	last_visited_scene         string
	personality                string
	first_opened_at            string
	last_opened_at             string
	source                     string
}

// welcome_defaults is the first-login state: Welcome shows on login.
pub fn welcome_defaults() WelcomeState {
	return WelcomeState{
		schema_version:             welcome_schema_version
		show_on_login:              true
		first_run_completed:        false
		first_run_completed_at:     ''
		last_seen_release_version:  ''
		content_revision:           welcome_content_revision
		last_seen_content_revision: ''
		last_visited_scene:         'arrival'
		personality:                appearance_default_personality
		first_opened_at:            ''
		last_opened_at:             ''
		source:                     'defaults'
	}
}

// resolve_welcome_state_file locates the Welcome state file: explicit
// HORNERO_WELCOME_STATE_FILE override wins, else
// `$XDG_STATE_HOME/hornero/welcome/state.json` (`~/.local/state` default).
pub fn resolve_welcome_state_file() string {
	env := os.getenv('HORNERO_WELCOME_STATE_FILE')
	if env.len > 0 {
		return env
	}
	mut base := os.getenv('XDG_STATE_HOME')
	if base.len == 0 {
		base = os.join_path(os.home_dir(), '.local', 'state')
	}
	return os.join_path(base, 'hornero', 'welcome', 'state.json')
}

// resolve_welcome_preview_tx_file locates `$XDG_STATE_HOME/hornero/welcome-preview-tx.json`
// (override with HORNERO_WELCOME_PREVIEW_TX_FILE).
pub fn resolve_welcome_preview_tx_file() string {
	env := os.getenv('HORNERO_WELCOME_PREVIEW_TX_FILE')
	if env.len > 0 {
		return env
	}
	mut base := os.getenv('XDG_STATE_HOME')
	if base.len == 0 {
		base = os.join_path(os.home_dir(), '.local', 'state')
	}
	return os.join_path(base, 'hornero', 'welcome-preview-tx.json')
}

// welcome_any_number_int coerces a JSON number (i64 on some toolchains,
// f64 on others) to int, or none when it is not an integer value.
fn welcome_any_number_int(v json2.Any) ?int {
	match v {
		i64 {
			return int(v)
		}
		f64 {
			if v == f64(int(v)) {
				return int(v)
			}
			return none
		}
		else {
			return none
		}
	}
}

fn welcome_any_bool(v json2.Any) ?bool {
	match v {
		bool {
			return v
		}
		i64 {
			if v == 0 {
				return false
			}
			if v == 1 {
				return true
			}
			return none
		}
		f64 {
			if v == 0.0 {
				return false
			}
			if v == 1.0 {
				return true
			}
			return none
		}
		else {
			return none
		}
	}
}

fn welcome_any_string(v json2.Any) ?string {
	match v {
		string {
			return v
		}
		else {
			return none
		}
	}
}

fn welcome_opt_string(m map[string]json2.Any, key string, fallback string) string {
	if val := m[key] {
		return welcome_any_string(val) or { fallback }
	}
	return fallback
}

fn welcome_valid_scene(scene string) string {
	s := scene.trim_space().to_lower()
	if s in welcome_valid_scenes {
		return s
	}
	return 'arrival'
}

fn welcome_valid_personality(p string) string {
	s := p.trim_space().to_lower()
	if valid_appearance_personality(s) {
		return s
	}
	return appearance_default_personality
}

// welcome_parse decodes raw state bytes tolerantly: supports both schemaVersion 1
// (migrated cleanly in memory) and schemaVersion 2. Any structural problem (not JSON,
// not an object, unsupported schemaVersion, wrong showOnLogin type) recovers to
// defaults. Unknown extra keys are ignored so future schema additions never break
// this reader.
pub fn welcome_parse(raw string) WelcomeState {
	base := welcome_defaults()
	decoded := json2.decode[map[string]json2.Any](raw) or { return base }
	ver := decoded['schemaVersion'] or { return base }
	ver_int := welcome_any_number_int(ver) or { return base }
	if ver_int == 1 {
		show := decoded['showOnLogin'] or { return base }
		show_on_login := welcome_any_bool(show) or { return base }
		content_revision := welcome_opt_string(decoded, 'contentRevision', 'p1')
		last_seen := welcome_opt_string(decoded, 'lastSeenContentRevision', '')
		first_opened := welcome_opt_string(decoded, 'firstOpenedAt', '')
		last_opened := welcome_opt_string(decoded, 'lastOpenedAt', '')
		already_used := !show_on_login || last_seen.len > 0 || first_opened.len > 0
		return WelcomeState{
			...base
			show_on_login:              show_on_login
			first_run_completed:        already_used
			first_run_completed_at:     if already_used { first_opened } else { '' }
			content_revision:           content_revision
			last_seen_content_revision: last_seen
			first_opened_at:            first_opened
			last_opened_at:             last_opened
			source:                     'file'
		}
	}
	if ver_int != welcome_schema_version {
		return base
	}
	show_on_login := if show := decoded['showOnLogin'] {
		welcome_any_bool(show) or { return base }
	} else {
		true
	}
	first_run_completed := if comp := decoded['firstRunCompleted'] {
		welcome_any_bool(comp) or { !show_on_login }
	} else {
		!show_on_login
	}
	first_run_completed_at := welcome_opt_string(decoded, 'firstRunCompletedAt', '')
	last_seen_release := welcome_opt_string(decoded, 'lastSeenReleaseVersion', '')
	content_revision := welcome_opt_string(decoded, 'contentRevision', welcome_content_revision)
	last_seen := welcome_opt_string(decoded, 'lastSeenContentRevision', '')
	last_scene := welcome_valid_scene(welcome_opt_string(decoded, 'lastVisitedScene',
		'arrival'))
	personality := welcome_valid_personality(welcome_opt_string(decoded, 'personality',
		appearance_default_personality))
	first_opened := welcome_opt_string(decoded, 'firstOpenedAt', '')
	last_opened := welcome_opt_string(decoded, 'lastOpenedAt', '')
	return WelcomeState{
		schema_version:             welcome_schema_version
		show_on_login:              show_on_login
		first_run_completed:        first_run_completed
		first_run_completed_at:     first_run_completed_at
		last_seen_release_version:  last_seen_release
		content_revision:           content_revision
		last_seen_content_revision: last_seen
		last_visited_scene:         last_scene
		personality:                personality
		first_opened_at:            first_opened
		last_opened_at:             last_opened
		source:                     'file'
	}
}

// welcome_read loads the state file, or defaults when it is missing or
// unusable. Reading never writes.
pub fn welcome_read() WelcomeState {
	path := resolve_welcome_state_file()
	raw := os.read_file(path) or { return welcome_defaults() }
	return welcome_parse(raw)
}

fn welcome_json_str(s string) string {
	return json2.encode(s, escape_unicode: true)
}

// welcome_encode renders the canonical v2 file bytes (stable key order).
// `source` is provenance only and is never persisted.
pub fn welcome_encode(st WelcomeState) string {
	ver := if st.schema_version > 0 { st.schema_version } else { welcome_schema_version }
	scene := if st.last_visited_scene.len > 0 {
		welcome_valid_scene(st.last_visited_scene)
	} else {
		'arrival'
	}
	pers := if st.personality.len > 0 {
		welcome_valid_personality(st.personality)
	} else {
		appearance_default_personality
	}
	lines := [
		'{',
		'  "schemaVersion": ${ver},',
		'  "showOnLogin": ${st.show_on_login},',
		'  "firstRunCompleted": ${st.first_run_completed},',
		'  "firstRunCompletedAt": ${welcome_json_str(st.first_run_completed_at)},',
		'  "lastSeenReleaseVersion": ${welcome_json_str(st.last_seen_release_version)},',
		'  "contentRevision": ${welcome_json_str(st.content_revision)},',
		'  "lastSeenContentRevision": ${welcome_json_str(st.last_seen_content_revision)},',
		'  "lastVisitedScene": ${welcome_json_str(scene)},',
		'  "personality": ${welcome_json_str(pers)},',
		'  "firstOpenedAt": ${welcome_json_str(st.first_opened_at)},',
		'  "lastOpenedAt": ${welcome_json_str(st.last_opened_at)}',
		'}',
	]
	return lines.join('\n') + '\n'
}

// welcome_write stores the state atomically (temp file + rename). Parent
// directories are created as needed.
pub fn welcome_write(st WelcomeState) ! {
	path := resolve_welcome_state_file()
	write_file_atomic(path, welcome_encode(st))!
}

fn welcome_data(st WelcomeState) map[string]string {
	return {
		'show_on_login':             '${st.show_on_login}'
		'schema_version':            '${st.schema_version}'
		'first_run_completed':       '${st.first_run_completed}'
		'first_run_completed_at':    st.first_run_completed_at
		'last_seen_release_version': st.last_seen_release_version
		'last_visited_scene':        st.last_visited_scene
		'personality':               st.personality
		'content':                   st.content_revision
		'last_seen':                 if st.last_seen_content_revision.len > 0 {
			st.last_seen_content_revision
		} else {
			'never'
		}
		'state_file':                resolve_welcome_state_file()
		'source':                    st.source
	}
}

// welcome_status_report is `horneroctl welcome status` (read-only).
pub fn welcome_status_report() CommandResult {
	st := welcome_read()
	detail := if st.source == 'file' {
		'from ${resolve_welcome_state_file()}'
	} else {
		'defaults (no state file yet)'
	}
	msg := 'show on login: ${st.show_on_login} (${detail})\nfirst run completed: ${st.first_run_completed} (scene: ${st.last_visited_scene}, personality: ${st.personality})\ncontent: ${st.content_revision} (last seen: ${if st.last_seen_content_revision.len > 0 {
		st.last_seen_content_revision
	} else {
		'never'
	}})'
	return ok_result('welcome status', msg, welcome_data(st))
}

fn welcome_parse_bool_arg(arg string) ?bool {
	match arg.to_lower() {
		'true', '1', 'yes', 'on' {
			return true
		}
		'false', '0', 'no', 'off' {
			return false
		}
		else {
			return none
		}
	}
}

// welcome_parse_cli_bool parses a user-supplied boolean for
// `set-show-on-login` (none on anything else).
pub fn welcome_parse_cli_bool(arg string) ?bool {
	return welcome_parse_bool_arg(arg)
}

pub struct WelcomeSetOptions {
pub:
	value   bool
	dry_run bool
	yes     bool
}

// welcome_set_show_report implements `welcome set-show-on-login`.
// Mutating: needs --yes; --dry-run only previews. Idempotent: setting the
// current value succeeds as a no-op without rewriting the file.
pub fn welcome_set_show_report(opts WelcomeSetOptions) CommandResult {
	name := 'welcome set-show-on-login'
	if !opts.yes && !opts.dry_run {
		return fail_result(name, 'refusing to change without --yes (preview with --dry-run).\nExample: horneroctl welcome set-show-on-login false --dry-run')
	}
	st := welcome_read()
	if st.show_on_login == opts.value {
		mut data := welcome_data(st)
		data['dry_run'] = '${opts.dry_run}'
		data['unchanged'] = 'true'
		return ok_result(name, 'already show_on_login=${opts.value} (no change)', data)
	}
	next := WelcomeState{
		...st
		schema_version: welcome_schema_version
		show_on_login:  opts.value
	}
	if opts.dry_run {
		mut data := welcome_data(next)
		data['dry_run'] = 'true'
		return ok_result(name, 'would write show_on_login=${opts.value} to ${resolve_welcome_state_file()}',
			data)
	}
	welcome_write(next) or {
		return fail_result(name, 'cannot write state: ${err.msg()}.\nExample: HORNERO_WELCOME_STATE_FILE=/tmp/w.json horneroctl welcome set-show-on-login ${opts.value} --yes')
	}
	return ok_result(name, 'show_on_login=${opts.value} (stored in ${resolve_welcome_state_file()})',
		welcome_data(next))
}

pub struct WelcomeSeenOptions {
pub:
	revision string
	dry_run  bool
	yes      bool
}

// welcome_mark_seen_report implements `welcome mark-seen`: records the
// content revision the user has seen plus open timestamps (first wins,
// last always refreshes). Mutating: needs --yes; --dry-run previews.
pub fn welcome_mark_seen_report(opts WelcomeSeenOptions) CommandResult {
	name := 'welcome mark-seen'
	if !opts.yes && !opts.dry_run {
		return fail_result(name, 'refusing to change without --yes (preview with --dry-run).\nExample: horneroctl welcome mark-seen --dry-run')
	}
	rev := if opts.revision.len > 0 { opts.revision } else { welcome_content_revision }
	st := welcome_read()
	now := time.now().format_rfc3339()
	first := if st.first_opened_at.len == 0 { now } else { st.first_opened_at }
	next := WelcomeState{
		...st
		schema_version:             welcome_schema_version
		last_seen_content_revision: rev
		first_opened_at:            first
		last_opened_at:             now
	}
	if opts.dry_run {
		mut data := welcome_data(next)
		data['dry_run'] = 'true'
		return ok_result(name, 'would mark revision ${rev} as seen', data)
	}
	welcome_write(next) or { return fail_result(name, 'cannot write state: ${err.msg()}') }
	return ok_result(name, 'marked revision ${rev} as seen', welcome_data(next))
}

// welcome_reset_report implements `welcome reset`: restores defaults
// (showOnLogin=true) while keeping the file on disk. An explicit reset is
// the only path back to auto-show; content updates never flip the flag.
pub fn welcome_reset_report(dry_run bool, yes bool) CommandResult {
	name := 'welcome reset'
	if !yes && !dry_run {
		return fail_result(name, 'refusing to reset without --yes (preview with --dry-run).\nExample: horneroctl welcome reset --dry-run')
	}
	next := WelcomeState{
		...welcome_defaults()
		source: 'file'
	}
	if dry_run {
		mut data := welcome_data(next)
		data['dry_run'] = 'true'
		return ok_result(name, 'would reset to defaults in ${resolve_welcome_state_file()}',
			data)
	}
	welcome_write(next) or { return fail_result(name, 'cannot write state: ${err.msg()}') }
	return ok_result(name, 'reset to defaults (show on login)', welcome_data(next))
}

pub struct WelcomeOpenOptions {
pub:
	page    string
	dry_run bool
	qs_bin  string
}

// welcome_open_report implements `welcome open [page]`: asks a running
// shell to open Welcome via `qs ipc call welcome open`. The shell side
// owns the window; this is a thin passthrough like `shell ipc`.
// --dry-run previews the planned call without needing qs installed.
pub fn welcome_open_report(opts WelcomeOpenOptions) CommandResult {
	name := 'welcome open'
	if opts.page.len > 0 {
		for c in opts.page {
			if !(c.is_alnum() || c == `-` || c == `_`) {
				return fail_result(name, 'invalid page id: ${opts.page} (use [a-z0-9-_]).\nExample: horneroctl welcome open --dry-run')
			}
		}
	}
	mut bin := if opts.qs_bin.len > 0 { opts.qs_bin } else { resolve_qs_bin() }
	if bin.len == 0 && !opts.dry_run {
		return fail_result(name, 'qs not found on PATH. Set HORNERO_QS_BIN.\nExample: horneroctl welcome open --dry-run')
	}
	bin = if bin.len > 0 { bin } else { 'qs' }
	// The shell IPC entry requires its page argument (quickshell
	// validates arity), so an omitted page is sent as `start` — the
	// same default the shell applies. Without this the launcher
	// (`Exec=horneroctl welcome open`) dies with "Too few arguments".
	page := if opts.page.len > 0 { opts.page } else { 'start' }
	mut args := ['ipc', 'call', 'welcome', 'open']
	args << page
	rep := run_exec(ExecSpec{
		prog:    bin
		args:    args
		dry_run: opts.dry_run
	})
	if opts.dry_run {
		return ok_result(name, 'would run: ${rep.command_line}', {
			'command_line': rep.command_line
			'dry_run':      'true'
		})
	}
	if !rep.ok {
		return fail_result(name, 'shell did not open Welcome: ${rep.output}.\nIs Hornero Shell running with the welcome target?')
	}
	return ok_result(name, 'asked the shell to open Welcome', {
		'command_line': rep.command_line
	})
}

// --- Welcome Preview Transaction (`welcome-preview-tx.json` single-writer) ---

pub struct WelcomePreviewSnapshot {
pub:
	theme_id         string
	theme_mode       string
	wallpaper_path   string
	layout_preset    string
	chromatic_active bool
	personality      string
	experience_mode  string
}

pub struct WelcomePreviewTx {
pub:
	schema_version int = welcome_preview_tx_schema_version
	active         bool
	dirty          bool
	tx_id          string
	started_at     string
	baseline       WelcomePreviewSnapshot
	staged         WelcomePreviewSnapshot
	has_baseline   bool
	source         string
}

// welcome_preview_tx_defaults returns the default inactive preview transaction.
pub fn welcome_preview_tx_defaults() WelcomePreviewTx {
	return WelcomePreviewTx{
		schema_version: welcome_preview_tx_schema_version
		active:         false
		dirty:          false
		source:         'defaults'
	}
}

fn tx_copy_snapshot(m map[string]json2.Any, fallback WelcomePreviewSnapshot) WelcomePreviewSnapshot {
	theme_id := welcome_opt_string(m, 'themeId', fallback.theme_id)
	raw_mode := welcome_opt_string(m, 'themeMode', fallback.theme_mode)
	theme_mode := if raw_mode == 'light' || raw_mode == 'dark' {
		raw_mode
	} else if fallback.theme_mode.len > 0 {
		fallback.theme_mode
	} else {
		'dark'
	}
	wallpaper_path := welcome_opt_string(m, 'wallpaperPath', fallback.wallpaper_path)
	layout_preset := welcome_opt_string(m, 'layoutPreset', fallback.layout_preset)
	chromatic_active := if ch := m['chromaticActive'] {
		welcome_any_bool(ch) or { fallback.chromatic_active }
	} else {
		fallback.chromatic_active
	}
	raw_pers := welcome_opt_string(m, 'personality', fallback.personality)
	personality := if raw_pers.len == 0 || valid_appearance_personality(raw_pers) {
		raw_pers
	} else {
		fallback.personality
	}
	raw_exp := welcome_opt_string(m, 'experienceMode', fallback.experience_mode)
	experience_mode := if raw_exp.len == 0 || valid_experience_mode(raw_exp) {
		raw_exp
	} else {
		fallback.experience_mode
	}
	return WelcomePreviewSnapshot{
		theme_id:         theme_id
		theme_mode:       theme_mode
		wallpaper_path:   wallpaper_path
		layout_preset:    layout_preset
		chromatic_active: chromatic_active
		personality:      personality
		experience_mode:  experience_mode
	}
}

fn tx_is_dirty(b WelcomePreviewSnapshot, s WelcomePreviewSnapshot) bool {
	return b.theme_id != s.theme_id || b.theme_mode != s.theme_mode
		|| b.wallpaper_path != s.wallpaper_path || b.layout_preset != s.layout_preset
		|| b.chromatic_active != s.chromatic_active || b.personality != s.personality
		|| b.experience_mode != s.experience_mode
}

// welcome_preview_tx_parse decodes `$XDG_STATE_HOME/hornero/welcome-preview-tx.json`
// tolerantly, including pre-2.0.0 recovery payloads omitting `personality` or
// `experienceMode`.
pub fn welcome_preview_tx_parse(raw string) WelcomePreviewTx {
	base := welcome_preview_tx_defaults()
	decoded := json2.decode[map[string]json2.Any](raw) or { return base }
	ver_any := decoded['schemaVersion'] or { return base }
	ver := welcome_any_number_int(ver_any) or { return base }
	if ver !in [1, 2] {
		return base
	}
	act_any := decoded['active'] or { return base }
	active := welcome_any_bool(act_any) or { return base }
	if !active {
		return WelcomePreviewTx{
			schema_version: ver
			active:         false
			dirty:          false
			source:         'file'
		}
	}
	b_any := decoded['baseline'] or { return base }
	if b_any !is map[string]json2.Any {
		return base
	}
	b := tx_copy_snapshot(b_any.as_map(), WelcomePreviewSnapshot{
		theme_mode: 'dark'
	})
	s := if s_any := decoded['staged'] {
		if s_any is map[string]json2.Any {
			tx_copy_snapshot(s_any.as_map(), b)
		} else {
			b
		}
	} else {
		b
	}
	dirty_flag := if d_any := decoded['dirty'] {
		welcome_any_bool(d_any) or { false }
	} else {
		false
	}
	return WelcomePreviewTx{
		schema_version: ver
		active:         true
		dirty:          dirty_flag || tx_is_dirty(b, s)
		tx_id:          welcome_opt_string(decoded, 'txId', '')
		started_at:     welcome_opt_string(decoded, 'startedAt', '')
		baseline:       b
		staged:         s
		has_baseline:   true
		source:         'file'
	}
}

fn welcome_preview_tx_parse_strict(raw string) !WelcomePreviewTx {
	decoded := json2.decode[json2.Any](raw) or { return error('invalid preview-tx JSON: ${err.msg()}') }
	if decoded !is map[string]json2.Any {
		return error('preview-tx payload must be a JSON object')
	}
	m := decoded.as_map()
	ver_any := m['schemaVersion'] or { return error('missing required field "schemaVersion"') }
	ver := welcome_any_number_int(ver_any) or { return error('field "schemaVersion" must be an integer') }
	if ver !in [1, 2] {
		return error('unsupported preview-tx schemaVersion ${ver}')
	}
	act_any := m['active'] or { return error('missing required field "active"') }
	active := welcome_any_bool(act_any) or { return error('field "active" must be a boolean') }
	if !active {
		return WelcomePreviewTx{
			schema_version: ver
			active:         false
			source:         'file'
		}
	}
	b_any := m['baseline'] or { return error('active preview-tx requires "baseline" object') }
	if b_any !is map[string]json2.Any {
		return error('field "baseline" must be an object')
	}
	bm := b_any.as_map()
	if p := bm['personality'] {
		ps := welcome_any_string(p) or { return error('baseline.personality must be a string') }
		if ps.len > 0 && !valid_appearance_personality(ps) {
			return error('invalid baseline.personality: ${ps}')
		}
	}
	if e := bm['experienceMode'] {
		es := welcome_any_string(e) or { return error('baseline.experienceMode must be a string') }
		if es.len > 0 && !valid_experience_mode(es) {
			return error('invalid baseline.experienceMode: ${es}')
		}
	}
	if s_any := m['staged'] {
		if s_any !is map[string]json2.Any {
			return error('field "staged" must be an object')
		}
		sm := s_any.as_map()
		if p := sm['personality'] {
			ps := welcome_any_string(p) or { return error('staged.personality must be a string') }
			if ps.len > 0 && !valid_appearance_personality(ps) {
				return error('invalid staged.personality: ${ps}')
			}
		}
		if e := sm['experienceMode'] {
			es := welcome_any_string(e) or { return error('staged.experienceMode must be a string') }
			if es.len > 0 && !valid_experience_mode(es) {
				return error('invalid staged.experienceMode: ${es}')
			}
		}
	}
	return welcome_preview_tx_parse(raw)
}

fn tx_snapshot_json(s WelcomePreviewSnapshot) map[string]json2.Any {
	mut m := {
		'themeId':         json2.Any(s.theme_id)
		'themeMode':       json2.Any(s.theme_mode)
		'wallpaperPath':   json2.Any(s.wallpaper_path)
		'layoutPreset':    json2.Any(s.layout_preset)
		'chromaticActive': json2.Any(s.chromatic_active)
	}
	if s.personality.len > 0 {
		m['personality'] = json2.Any(s.personality)
	}
	if s.experience_mode.len > 0 {
		m['experienceMode'] = json2.Any(s.experience_mode)
	}
	return m
}

// welcome_preview_tx_encode renders welcome-preview-tx.json bytes.
pub fn welcome_preview_tx_encode(tx WelcomePreviewTx) string {
	ver := if tx.schema_version > 0 { tx.schema_version } else { welcome_preview_tx_schema_version }
	if !tx.active || !tx.has_baseline {
		return json2.encode({
			'schemaVersion': json2.Any(ver)
			'active':        json2.Any(false)
		}, prettify: true, escape_unicode: true) + '\n'
	}
	doc := {
		'schemaVersion': json2.Any(ver)
		'active':        json2.Any(true)
		'dirty':         json2.Any(tx.dirty)
		'txId':          json2.Any(tx.tx_id)
		'startedAt':     json2.Any(tx.started_at)
		'baseline':      json2.Any(tx_snapshot_json(tx.baseline))
		'staged':        json2.Any(tx_snapshot_json(tx.staged))
	}
	return json2.encode(doc, prettify: true, escape_unicode: true) + '\n'
}

// welcome_preview_tx_read loads welcome-preview-tx.json or defaults if absent.
pub fn welcome_preview_tx_read() WelcomePreviewTx {
	raw := os.read_file(resolve_welcome_preview_tx_file()) or {
		return welcome_preview_tx_defaults()
	}
	return welcome_preview_tx_parse(raw)
}

// welcome_preview_tx_write atomically persists welcome-preview-tx.json.
pub fn welcome_preview_tx_write(tx WelcomePreviewTx) ! {
	write_file_atomic(resolve_welcome_preview_tx_file(), welcome_preview_tx_encode(tx))!
}

// welcome_preview_tx_needs_recovery reports whether an active tx has a baseline to restore.
pub fn welcome_preview_tx_needs_recovery(tx WelcomePreviewTx) bool {
	if !tx.active || !tx.has_baseline {
		return false
	}
	b := tx.baseline
	return b.theme_id.len > 0 || b.wallpaper_path.len > 0 || b.layout_preset.len > 0
		|| b.personality.len > 0 || b.experience_mode.len > 0
}

fn welcome_preview_tx_data(tx WelcomePreviewTx) map[string]string {
	return {
		'schema_version':       '${tx.schema_version}'
		'active':               '${tx.active}'
		'dirty':                '${tx.dirty}'
		'tx_id':                tx.tx_id
		'started_at':           tx.started_at
		'needs_recovery':       '${welcome_preview_tx_needs_recovery(tx)}'
		'baseline_theme':       tx.baseline.theme_id
		'baseline_mode':        tx.baseline.theme_mode
		'baseline_wallpaper':   tx.baseline.wallpaper_path
		'baseline_layout':      tx.baseline.layout_preset
		'baseline_chromatic':   '${tx.baseline.chromatic_active}'
		'baseline_personality': tx.baseline.personality
		'baseline_experience':  tx.baseline.experience_mode
		'staged_theme':         tx.staged.theme_id
		'staged_mode':          tx.staged.theme_mode
		'staged_wallpaper':     tx.staged.wallpaper_path
		'staged_layout':        tx.staged.layout_preset
		'staged_chromatic':     '${tx.staged.chromatic_active}'
		'staged_personality':   tx.staged.personality
		'staged_experience':    tx.staged.experience_mode
		'tx_file':              resolve_welcome_preview_tx_file()
		'source':               tx.source
	}
}

pub struct WelcomePreviewTxOptions {
pub:
	action          string // status | begin | update | commit | revert | clear | write
	payload         string // write: raw JSON payload
	theme_id        string
	theme_mode      string
	wallpaper_path  string
	layout_preset   string
	chromatic       string // '' | 'true' | 'false'
	personality     string
	experience_mode string
	tx_id           string
	dry_run         bool
	yes             bool
}

fn validate_tx_option_fields(opts WelcomePreviewTxOptions) ! {
	if opts.theme_mode.len > 0 && opts.theme_mode !in ['dark', 'light'] {
		return error('invalid --mode "${opts.theme_mode}" (use dark|light)')
	}
	if opts.chromatic.len > 0 && welcome_parse_bool_arg(opts.chromatic) == none {
		return error('invalid --chromatic "${opts.chromatic}" (use true|false)')
	}
	if opts.personality.len > 0 && !valid_appearance_personality(opts.personality) {
		return error('invalid --personality "${opts.personality}" (use ${appearance_personalities.join('|')})')
	}
	if opts.experience_mode.len > 0 && !valid_experience_mode(opts.experience_mode) {
		return error('invalid --experience "${opts.experience_mode}" (use ${experience_modes.join('|')})')
	}
}

// welcome_preview_tx_report implements `horneroctl welcome preview-tx <...>`.
pub fn welcome_preview_tx_report(opts WelcomePreviewTxOptions) CommandResult {
	name := 'welcome preview-tx ${opts.action}'
	match opts.action {
		'status' {
			tx := welcome_preview_tx_read()
			msg := if tx.active {
				'preview-tx active (id=${tx.tx_id}, dirty=${tx.dirty}, recovery=${welcome_preview_tx_needs_recovery(tx)})'
			} else {
				'preview-tx inactive (${resolve_welcome_preview_tx_file()})'
			}
			return ok_result(name, msg, welcome_preview_tx_data(tx))
		}
		'begin' {
			if !opts.yes && !opts.dry_run {
				return fail_result(name, 'refusing to mutate preview-tx without --yes (preview with --dry-run).\nExample: horneroctl welcome preview-tx begin --dry-run')
			}
			validate_tx_option_fields(opts) or { return fail_result(name, err.msg()) }
			cur := welcome_preview_tx_read()
			mut next := cur
			if !cur.active || !cur.has_baseline {
				sel := resolve_signal_selection()
				theme_id := if opts.theme_id.len > 0 { opts.theme_id } else { sel.id }
				theme_mode := if opts.theme_mode.len > 0 { opts.theme_mode } else { 'dark' }
				wall := if opts.wallpaper_path.len > 0 {
					opts.wallpaper_path
				} else {
					read_wallpaper_pointer()
				}
				layout := if opts.layout_preset.len > 0 {
					opts.layout_preset
				} else {
					p := current_preset_name()
					if p.len > 0 { p } else { preset_default_name }
				}
				chrom := if cb := welcome_parse_bool_arg(opts.chromatic) {
					cb
				} else {
					theme_id == chromatic_theme_id
				}
				pers := if opts.personality.len > 0 {
					opts.personality
				} else {
					resolve_shell_personality().id
				}
				exp := if opts.experience_mode.len > 0 {
					opts.experience_mode
				} else {
					read_nest_experience_mode()
				}
				now := time.utc()
				iso := '${now.year:04}-${now.month:02}-${now.day:02}T${now.hour:02}:${now.minute:02}:${now.second:02}Z'
				tx_id := if opts.tx_id.len > 0 { opts.tx_id } else { 'tx-${now.unix_milli()}' }
				snap := WelcomePreviewSnapshot{
					theme_id:         theme_id
					theme_mode:       theme_mode
					wallpaper_path:   wall
					layout_preset:    layout
					chromatic_active: chrom
					personality:      pers
					experience_mode:  exp
				}
				next = WelcomePreviewTx{
					schema_version: welcome_preview_tx_schema_version
					active:         true
					dirty:          false
					tx_id:          tx_id
					started_at:     iso
					baseline:       snap
					staged:         snap
					has_baseline:   true
					source:         'file'
				}
			}
			if opts.dry_run {
				mut data := welcome_preview_tx_data(next)
				data['dry_run'] = 'true'
				return ok_result(name, 'would begin preview-tx ${next.tx_id} in ${resolve_welcome_preview_tx_file()}',
					data)
			}
			welcome_preview_tx_write(next) or { return fail_result(name, err.msg()) }
			return ok_result(name, 'preview-tx begun (${next.tx_id})', welcome_preview_tx_data(next))
		}
		'update' {
			if !opts.yes && !opts.dry_run {
				return fail_result(name, 'refusing to mutate preview-tx without --yes (preview with --dry-run).\nExample: horneroctl welcome preview-tx update --personality signal --dry-run')
			}
			validate_tx_option_fields(opts) or { return fail_result(name, err.msg()) }
			cur := welcome_preview_tx_read()
			if !cur.active || !cur.has_baseline {
				return fail_result(name, 'no active preview-tx; run `welcome preview-tx begin --yes` first')
			}
			staged := WelcomePreviewSnapshot{
				theme_id:         if opts.theme_id.len > 0 {
					opts.theme_id
				} else {
					cur.staged.theme_id
				}
				theme_mode:       if opts.theme_mode.len > 0 {
					opts.theme_mode
				} else {
					cur.staged.theme_mode
				}
				wallpaper_path:   if opts.wallpaper_path.len > 0 {
					opts.wallpaper_path
				} else {
					cur.staged.wallpaper_path
				}
				layout_preset:    if opts.layout_preset.len > 0 {
					opts.layout_preset
				} else {
					cur.staged.layout_preset
				}
				chromatic_active: if cb := welcome_parse_bool_arg(opts.chromatic) {
					cb
				} else {
					cur.staged.chromatic_active
				}
				personality:      if opts.personality.len > 0 {
					opts.personality
				} else {
					cur.staged.personality
				}
				experience_mode:  if opts.experience_mode.len > 0 {
					opts.experience_mode
				} else {
					cur.staged.experience_mode
				}
			}
			next := WelcomePreviewTx{
				...cur
				dirty:  tx_is_dirty(cur.baseline, staged)
				staged: staged
				source: 'file'
			}
			if opts.dry_run {
				mut data := welcome_preview_tx_data(next)
				data['dry_run'] = 'true'
				return ok_result(name, 'would update preview-tx ${next.tx_id} (dirty=${next.dirty})',
					data)
			}
			welcome_preview_tx_write(next) or { return fail_result(name, err.msg()) }
			return ok_result(name, 'preview-tx updated (${next.tx_id}, dirty=${next.dirty})',
				welcome_preview_tx_data(next))
		}
		'commit', 'revert', 'clear' {
			if !opts.yes && !opts.dry_run {
				return fail_result(name, 'refusing to mutate preview-tx without --yes (preview with --dry-run).\nExample: horneroctl welcome preview-tx ${opts.action} --dry-run')
			}
			cur := welcome_preview_tx_read()
			cleared := WelcomePreviewTx{
				schema_version: welcome_preview_tx_schema_version
				active:         false
				dirty:          false
				source:         'file'
			}
			mut data := welcome_preview_tx_data(cleared)
			if opts.action == 'revert' && cur.has_baseline {
				data['reverted_theme'] = cur.baseline.theme_id
				data['reverted_mode'] = cur.baseline.theme_mode
				data['reverted_wallpaper'] = cur.baseline.wallpaper_path
				data['reverted_layout'] = cur.baseline.layout_preset
				data['reverted_personality'] = cur.baseline.personality
				data['reverted_experience'] = cur.baseline.experience_mode
			}
			if opts.dry_run {
				data['dry_run'] = 'true'
				return ok_result(name, 'would ${opts.action} preview-tx in ${resolve_welcome_preview_tx_file()}',
					data)
			}
			welcome_preview_tx_write(cleared) or { return fail_result(name, err.msg()) }
			return ok_result(name, 'preview-tx ${opts.action} complete', data)
		}
		'write' {
			if !opts.yes && !opts.dry_run {
				return fail_result(name, 'refusing to write preview-tx without --yes (preview with --dry-run).\nExample: horneroctl welcome preview-tx write \'{"schemaVersion":1,"active":false}\' --dry-run')
			}
			tx := welcome_preview_tx_parse_strict(opts.payload) or {
				return fail_result(name, err.msg())
			}
			if opts.dry_run {
				mut data := welcome_preview_tx_data(tx)
				data['dry_run'] = 'true'
				return ok_result(name, 'would write preview-tx (active=${tx.active}) to ${resolve_welcome_preview_tx_file()}',
					data)
			}
			welcome_preview_tx_write(tx) or { return fail_result(name, err.msg()) }
			return ok_result(name, 'wrote preview-tx (active=${tx.active})', welcome_preview_tx_data(tx))
		}
		else {
			return fail_result('welcome preview-tx', 'unknown preview-tx action: ${opts.action}.\nRun: horneroctl welcome preview-tx --help')
		}
	}
}
