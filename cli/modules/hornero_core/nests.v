module hornero_core

import os
import time
import x.json2

// Hornero Nests (SPEC R3.4): portable, strictly data-only desktop composition
// presets (`schemaVersion: 1`, JSON). Zero arbitrary code execution: every
// top-level key, nested key, and value is validated against strict allowlists
// before preview or mutation, and `apply` creates an atomic snapshot backup
// before updating theme, layout preset, personality, workspace face, and
// experience mode.

pub const nest_schema_version = 1

pub const nest_workspace_faces = ['plate', 'morph', 'trace', 'cockpit', 'minimal', 'cozy', 'pixel']

const nest_allowed_keys = [
	'\$schema',
	'schemaVersion',
	'id',
	'name',
	'author',
	'license',
	'description',
	'personality',
	'theme',
	'chromatic',
	'layoutPreset',
	'experienceMode',
	'workspaceFace',
	'wallpaper',
	'recommendedExtensions',
]

const nest_chromatic_allowed_keys = ['enabled', 'variant']

pub struct NestChromatic {
pub:
	enabled bool
	variant string = 'balanced'
}

pub struct NestSpec {
pub:
	schema_version         int
	id                     string
	name                   string
	author                 string
	license                string
	description            string
	personality            string
	theme                  string
	chromatic              NestChromatic
	has_chromatic          bool
	layout_preset          string
	experience_mode        string
	workspace_face         string
	wallpaper              string
	recommended_extensions []string
	source_path            string
}

// valid_nest_workspace_face reports whether face is a supported workspace face.
pub fn valid_nest_workspace_face(face string) bool {
	return face in nest_workspace_faces
}

fn is_valid_nest_slug(s string) bool {
	if s.len == 0 || s.len > 64 {
		return false
	}
	for i, c in s {
		if i == 0 && !(c.is_digit() || (c >= `a` && c <= `z`)) {
			return false
		}
		if !(c.is_digit() || (c >= `a` && c <= `z`) || c == `-`) {
			return false
		}
	}
	return true
}

fn is_valid_nest_theme_id(s string) bool {
	if s.len == 0 || s.len > 80 || s == '.' || s == '..' || s.contains('/') || s.contains('\\')
		|| s.contains('\x00') {
		return false
	}
	for i, c in s {
		if i == 0 && !(c.is_alnum()) {
			return false
		}
		if !(c.is_alnum() || c == `-` || c == `_` || c == `.`) {
			return false
		}
	}
	return true
}

fn has_control_chars(s string, allow_newline bool) bool {
	for b in s.bytes() {
		if b == 0 || b == `\r` {
			return true
		}
		if !allow_newline && b == `\n` {
			return true
		}
		if b < 0x20 && b != `\n` && b != `\t` {
			return true
		}
	}
	return false
}

fn is_safe_nest_wallpaper(w string) bool {
	if w.len == 0 {
		return true
	}
	if w.len > 256 || w.starts_with('/') || w.starts_with('\\') || w.contains('://')
		|| w.contains('..') || w.contains('\\') || has_control_chars(w, false) {
		return false
	}
	for ch in ['$', '`', ';', '&', '|', '<', '>'] {
		if w.contains(ch) {
			return false
		}
	}
	ext := os.file_ext(w).to_lower().trim_left('.')
	return ext in theme_image_exts
}

// resolve_nests_dirs_for_read returns Nest lookup directories in precedence order:
// HORNERO_NESTS_DIR (override) -> $XDG_CONFIG_HOME/hornero/nests ->
// $XDG_DATA_HOME/hornero/nests -> $XDG_DATA_DIRS/hornero/nests (/usr/share/hornero/nests) ->
// repo-relative ../config/profiles/nests (and ../../config/profiles/nests).
pub fn resolve_nests_dirs_for_read() []string {
	env := os.getenv('HORNERO_NESTS_DIR')
	if env.len > 0 {
		return env.split(':').filter(it.len > 0)
	}
	paths := resolve_paths()
	mut dirs := []string{}
	cfg_nests := os.join_path(paths.config_dir, 'hornero', 'nests')
	if os.is_dir(cfg_nests) {
		dirs << cfg_nests
	}
	data_nests := os.join_path(paths.data_dir, 'hornero', 'nests')
	if os.is_dir(data_nests) && data_nests !in dirs {
		dirs << data_nests
	}
	append_system_catalogues(mut dirs, os.join_path('hornero', 'nests'))
	for rel in [os.join_path('..', 'config', 'profiles', 'nests'),
		os.join_path('..', '..', 'config', 'profiles', 'nests')] {
		if os.is_dir(rel) {
			real := os.real_path(rel)
			if real !in dirs {
				dirs << real
			}
		}
	}
	return dirs
}

fn nest_any_int(v json2.Any) ?int {
	return match v {
		i64 {
			int(v)
		}
		int {
			v
		}
		f64 {
			if v == f64(int(v)) {
				return int(v)
			}
			none
		}
		else {
			none
		}
	}
}

fn nest_require_string(m map[string]json2.Any, key string, max_len int, allow_nl bool) !string {
	val := m[key] or { return error('missing required field "${key}"') }
	if val !is string {
		return error('field "${key}" must be a string')
	}
	s := val.str().trim_space()
	if s.len == 0 {
		return error('field "${key}" must not be empty')
	}
	if s.len > max_len || has_control_chars(s, allow_nl) {
		return error('field "${key}" is invalid or exceeds ${max_len} bytes')
	}
	return s
}

fn nest_optional_string(m map[string]json2.Any, key string, max_len int, allow_nl bool) !string {
	if key !in m {
		return ''
	}
	val := m[key] or { return '' }
	if val is json2.Null {
		return ''
	}
	if val !is string {
		return error('field "${key}" must be a string')
	}
	s := val.str().trim_space()
	if s.len > max_len || has_control_chars(s, allow_nl) {
		return error('field "${key}" is invalid or exceeds ${max_len} bytes')
	}
	return s
}

// parse_nest_json parses and strictly validates a Nest JSON document against
// allowlisted keys and values (zero code execution).
pub fn parse_nest_json(raw string, source_path string) !NestSpec {
	parsed := json2.decode[json2.Any](raw) or {
		return error('invalid Nest JSON: ${err.msg()}')
	}
	if parsed !is map[string]json2.Any {
		return error('Nest must be a JSON object')
	}
	m := parsed.as_map()
	for k, _ in m {
		if k !in nest_allowed_keys {
			return error('disallowed field "${k}" in Nest (allowlisted fields only)')
		}
	}
	_ = nest_optional_string(m, '\$schema', 256, false)!
	ver_any := m['schemaVersion'] or { return error('missing required field "schemaVersion"') }
	ver := nest_any_int(ver_any) or { return error('field "schemaVersion" must be an integer') }
	if ver != nest_schema_version {
		return error('unsupported Nest schemaVersion ${ver} (expected ${nest_schema_version})')
	}
	id := nest_require_string(m, 'id', 64, false)!
	if !is_valid_nest_slug(id) {
		return error('invalid Nest id "${id}" (use lowercase [a-z0-9-])')
	}
	name := nest_require_string(m, 'name', 120, false)!
	author := nest_optional_string(m, 'author', 120, false)!
	license := nest_optional_string(m, 'license', 64, false)!
	description := nest_optional_string(m, 'description', 500, true)!
	personality := nest_require_string(m, 'personality', 32, false)!
	if !valid_appearance_personality(personality) {
		return error('invalid personality "${personality}" (use ${appearance_personalities.join('|')})')
	}
	theme := nest_require_string(m, 'theme', 80, false)!
	if !is_valid_nest_theme_id(theme) {
		return error('invalid theme id "${theme}"')
	}
	mut chrom := NestChromatic{}
	mut has_chrom := false
	if 'chromatic' in m {
		c_val := m['chromatic'] or { json2.Any(json2.Null{}) }
		if c_val !is map[string]json2.Any {
			return error('field "chromatic" must be an object')
		}
		has_chrom = true
		cm := c_val.as_map()
		for ck, _ in cm {
			if ck !in nest_chromatic_allowed_keys {
				return error('disallowed field "chromatic.${ck}" in Nest')
			}
		}
		mut enabled := false
		if 'enabled' in cm {
			en := cm['enabled'] or { json2.Any(false) }
			if en !is bool {
				return error('field "chromatic.enabled" must be a boolean')
			}
			enabled = en as bool
		}
		mut variant := 'balanced'
		if 'variant' in cm {
			v_any := cm['variant'] or { json2.Any('balanced') }
			if v_any !is string {
				return error('field "chromatic.variant" must be a string')
			}
			variant = v_any.str().trim_space()
			if variant !in request_variants {
				return error('invalid chromatic.variant "${variant}" (use ${request_variants.join('|')})')
			}
		}
		chrom = NestChromatic{
			enabled: enabled
			variant: variant
		}
	}
	layout_preset := nest_require_string(m, 'layoutPreset', 64, false)!
	if !is_valid_nest_slug(layout_preset) {
		return error('invalid layoutPreset "${layout_preset}"')
	}
	experience_mode := nest_require_string(m, 'experienceMode', 32, false)!
	if !valid_experience_mode(experience_mode) {
		return error('invalid experienceMode "${experience_mode}" (use ${experience_modes.join('|')})')
	}
	workspace_face := nest_optional_string(m, 'workspaceFace', 32, false)!
	if workspace_face.len > 0 && !valid_nest_workspace_face(workspace_face) {
		return error('invalid workspaceFace "${workspace_face}" (use ${nest_workspace_faces.join('|')})')
	}
	wallpaper := nest_optional_string(m, 'wallpaper', 256, false)!
	if !is_safe_nest_wallpaper(wallpaper) {
		return error('unsafe or invalid wallpaper path "${wallpaper}"')
	}
	mut exts := []string{}
	if 'recommendedExtensions' in m {
		ext_any := m['recommendedExtensions'] or { json2.Any([]json2.Any{}) }
		if ext_any !is []json2.Any {
			return error('field "recommendedExtensions" must be an array of plugin ids')
		}
		for item in ext_any.as_array() {
			if item !is string {
				return error('recommendedExtensions entries must be strings')
			}
			eid := item.str().trim_space()
			if !is_valid_nest_slug(eid) {
				return error('invalid extension id "${eid}" in recommendedExtensions')
			}
			if eid !in exts {
				exts << eid
			}
		}
	}
	return NestSpec{
		schema_version:         ver
		id:                     id
		name:                   name
		author:                 author
		license:                license
		description:            description
		personality:            personality
		theme:                  theme
		chromatic:              chrom
		has_chromatic:          has_chrom
		layout_preset:          layout_preset
		experience_mode:        experience_mode
		workspace_face:         workspace_face
		wallpaper:              wallpaper
		recommended_extensions: exts
		source_path:            source_path
	}
}

// nest_to_json_map converts a NestSpec into a canonical JSON map.
pub fn nest_to_json_map(n NestSpec) map[string]json2.Any {
	mut doc := map[string]json2.Any{}
	doc['schemaVersion'] = json2.Any(n.schema_version)
	doc['id'] = json2.Any(n.id)
	doc['name'] = json2.Any(n.name)
	if n.author.len > 0 {
		doc['author'] = json2.Any(n.author)
	}
	if n.license.len > 0 {
		doc['license'] = json2.Any(n.license)
	}
	if n.description.len > 0 {
		doc['description'] = json2.Any(n.description)
	}
	doc['personality'] = json2.Any(n.personality)
	doc['theme'] = json2.Any(n.theme)
	if n.has_chromatic || n.chromatic.enabled || n.chromatic.variant.len > 0 {
		variant := if n.chromatic.variant.len > 0 { n.chromatic.variant } else { 'balanced' }
		doc['chromatic'] = json2.Any({
			'enabled': json2.Any(n.chromatic.enabled)
			'variant': json2.Any(variant)
		})
	}
	doc['layoutPreset'] = json2.Any(n.layout_preset)
	doc['experienceMode'] = json2.Any(n.experience_mode)
	if n.workspace_face.len > 0 {
		doc['workspaceFace'] = json2.Any(n.workspace_face)
	}
	if n.wallpaper.len > 0 {
		doc['wallpaper'] = json2.Any(n.wallpaper)
	}
	mut ext_arr := []json2.Any{}
	for e in n.recommended_extensions {
		ext_arr << json2.Any(e)
	}
	doc['recommendedExtensions'] = json2.Any(ext_arr)
	return doc
}

// encode_nest_json renders pretty canonical Nest JSON.
pub fn encode_nest_json(n NestSpec) string {
	return json2.encode(nest_to_json_map(n), prettify: true, escape_unicode: true) + '\n'
}

// list_nests returns valid Nests across lookup directories sorted by id.
// User directories override system/starter directories on duplicate ids.
pub fn list_nests() []NestSpec {
	mut seen := map[string]bool{}
	mut out := []NestSpec{}
	for dir in resolve_nests_dirs_for_read() {
		if !os.is_dir(dir) {
			continue
		}
		mut entries := os.ls(dir) or { continue }
		entries.sort()
		for fname in entries {
			if !fname.ends_with('.json') || fname == 'nest.schema.json' {
				continue
			}
			full := os.join_path(dir, fname)
			if !os.is_file(full) {
				continue
			}
			raw := os.read_file(full) or { continue }
			nest := parse_nest_json(raw, full) or { continue }
			if nest.id in seen {
				continue
			}
			seen[nest.id] = true
			out << nest
		}
	}
	out.sort(a.id < b.id)
	return out
}

// resolve_nest_target resolves either a file path (`<file>`) or a Nest id (`<id>`).
fn resolve_nest_target(target string) !NestSpec {
	clean := target.trim_space()
	if clean.len == 0 {
		return error('missing nest id or file.\nExample: horneroctl nest show cozy-desktop')
	}
	if clean.contains('\x00') || has_control_chars(clean, false) {
		return error('invalid nest target: ${clean}')
	}
	if os.is_file(clean) {
		raw := os.read_file(clean) or { return error('cannot read ${clean}: ${err.msg()}') }
		return parse_nest_json(raw, os.real_path(clean))
	}
	if clean.contains('/') || clean.contains('\\') || clean.ends_with('.json') {
		return error('nest file not found: ${clean}')
	}
	if !is_valid_nest_slug(clean) {
		return error('invalid nest id: ${clean} (use lowercase [a-z0-9-])')
	}
	for dir in resolve_nests_dirs_for_read() {
		cand := os.join_path(dir, '${clean}.json')
		if os.is_file(cand) {
			raw := os.read_file(cand) or { return error('cannot read ${cand}: ${err.msg()}') }
			return parse_nest_json(raw, cand)
		}
	}
	for n in list_nests() {
		if n.id == clean {
			return n
		}
	}
	return error('nest not found: ${clean}.\nRun: horneroctl nest list')
}

fn nest_data_map(n NestSpec) map[string]string {
	return {
		'id':                     n.id
		'name':                   n.name
		'author':                 n.author
		'license':                n.license
		'description':            n.description
		'personality':            n.personality
		'theme':                  n.theme
		'chromatic_enabled':      '${n.chromatic.enabled}'
		'chromatic_variant':      n.chromatic.variant
		'layout_preset':          n.layout_preset
		'experience_mode':        n.experience_mode
		'workspace_face':         n.workspace_face
		'wallpaper':              n.wallpaper
		'recommended_extensions': n.recommended_extensions.join(',')
		'source':                 n.source_path
	}
}

// nest_list_report implements `horneroctl nest list [--json]`.
pub fn nest_list_report() CommandResult {
	nests := list_nests()
	mut lines := []string{}
	mut ids := []string{}
	mut json_rows := []json2.Any{}
	for n in nests {
		ids << n.id
		face := if n.workspace_face.len > 0 { ', face:${n.workspace_face}' } else { '' }
		lines << '${n.id}  ${n.name} (${n.personality}, ${n.theme}, ${n.layout_preset}, ${n.experience_mode}${face})'
		json_rows << json2.Any(nest_to_json_map(n))
	}
	if nests.len == 0 {
		lines << 'no nests found'
	} else {
		lines << '${nests.len} nest(s)'
	}
	return ok_result('nest list', lines.join('\n'), {
		'count': nests.len.str()
		'ids':   ids.join(',')
		'dirs':  resolve_nests_dirs_for_read().join(':')
		'nests': json2.encode(json_rows, escape_unicode: true)
	})
}

// nest_show_report implements `horneroctl nest show <id> [--json]`.
pub fn nest_show_report(id string) CommandResult {
	nest := resolve_nest_target(id) or { return fail_result('nest show', err.msg()) }
	mut lines := [
		'id             : ${nest.id}',
		'name           : ${nest.name}',
		'personality    : ${nest.personality}',
		'theme          : ${nest.theme}',
		'chromatic      : enabled=${nest.chromatic.enabled}, variant=${nest.chromatic.variant}',
		'layoutPreset   : ${nest.layout_preset}',
		'experienceMode : ${nest.experience_mode}',
	]
	if nest.workspace_face.len > 0 {
		lines << 'workspaceFace  : ${nest.workspace_face}'
	}
	if nest.wallpaper.len > 0 {
		lines << 'wallpaper      : ${nest.wallpaper}'
	}
	if nest.recommended_extensions.len > 0 {
		lines << 'extensions     : ${nest.recommended_extensions.join(', ')}'
	}
	if nest.author.len > 0 {
		lines << 'author         : ${nest.author}'
	}
	if nest.license.len > 0 {
		lines << 'license        : ${nest.license}'
	}
	if nest.description.len > 0 {
		lines << 'description    : ${nest.description}'
	}
	if nest.source_path.len > 0 {
		lines << 'source         : ${nest.source_path}'
	}
	mut data := nest_data_map(nest)
	data['json'] = json2.encode(nest_to_json_map(nest), escape_unicode: true)
	return ok_result('nest show', lines.join('\n'), data)
}

pub struct NestExportOptions {
pub:
	file        string
	id          string
	name        string
	author      string
	description string
	dry_run     bool
	yes         bool
}

fn sanitize_nest_slug_from_file(file string) string {
	base := os.file_name(file).all_before_last('.json').to_lower()
	mut out := []u8{}
	for b in base.bytes() {
		if (b >= `a` && b <= `z`) || (b >= `0` && b <= `9`) {
			out << b
		} else if (b == `-` || b == `_` || b == ` `) && out.len > 0 && out[out.len - 1] != `-` {
			out << `-`
		}
	}
	mut s := out.bytestr().trim_right('-')
	if s.len == 0 {
		s = 'custom-nest'
	}
	if s.len > 64 {
		s = s[..64].trim_right('-')
	}
	return s
}

fn read_shell_workspace_face() string {
	paths := resolve_paths()
	for cand in [shell_config_file(paths), system_shell_config_file(paths)] {
		raw := os.read_file(cand) or { continue }
		doc := parse_json_object(raw) or { continue }
		bar := jmap(doc, 'bar')
		ws := jmap(bar, 'workspaces')
		face := jget(ws, 'face')
		if valid_nest_workspace_face(face) {
			return face
		}
	}
	return 'plate'
}

fn read_nest_experience_mode() string {
	paths := resolve_paths()
	exp_file := os.join_path(paths.state_dir, 'hornero', 'experience.json')
	if raw := os.read_file(exp_file) {
		if doc := parse_json_object(raw) {
			m := jget(doc, 'mode')
			if valid_experience_mode(m) {
				return m
			}
		}
	}
	return 'everyday'
}

fn portable_nest_wallpaper() string {
	cur := read_wallpaper_pointer()
	if cur.len == 0 {
		return ''
	}
	real := if os.exists(cur) { os.real_path(cur) } else { cur }
	mut roots := resolve_wallpapers_dirs_for_read()
	pics := resolve_pictures_wallpapers_dir()
	if pics.len > 0 {
		roots << pics
	}
	for r in roots {
		base := (if os.exists(r) { os.real_path(r) } else { r }).trim_right('/')
		if base.len > 0 && real.starts_with(base + '/') {
			rel := real[base.len + 1..]
			if is_safe_nest_wallpaper(rel) {
				return rel
			}
		}
	}
	if is_safe_nest_wallpaper(cur) {
		return cur
	}
	return ''
}

fn current_live_nest(opts NestExportOptions) !NestSpec {
	id := if opts.id.len > 0 {
		opts.id.trim_space().to_lower()
	} else {
		sanitize_nest_slug_from_file(opts.file)
	}
	if !is_valid_nest_slug(id) {
		return error('invalid nest id "${id}" (use lowercase [a-z0-9-])')
	}
	name := if opts.name.len > 0 { opts.name.trim_space() } else { id }
	if has_control_chars(name, false) {
		return error('invalid nest name')
	}
	author := if opts.author.len > 0 {
		opts.author.trim_space()
	} else {
		u := os.getenv('USER')
		if u.len > 0 { u } else { 'Hornero User' }
	}
	desc := if opts.description.len > 0 {
		opts.description.trim_space()
	} else {
		'Exported Hornero Nest composition.'
	}
	pers := resolve_shell_personality().id
	sel := resolve_signal_selection()
	theme_id := if sel.id.len > 0 && is_valid_nest_theme_id(sel.id) {
		sel.id
	} else {
		signal_default_theme_id
	}
	app := read_shell_appearance()
	chrom_cfg := jmap(app, 'chromatic')
	mut chrom_variant := jget(chrom_cfg, 'variant')
	if chrom_variant !in request_variants {
		chrom_variant = 'balanced'
	}
	chrom_enabled := theme_id == chromatic_theme_id || is_chromatic_active()
	mut layout := current_preset_name()
	if layout.len == 0 || !is_valid_nest_slug(layout) {
		layout = preset_default_name
	}
	exp := read_nest_experience_mode()
	face := read_shell_workspace_face()
	wall := portable_nest_wallpaper()
	return NestSpec{
		schema_version:         nest_schema_version
		id:                     id
		name:                   name
		author:                 author
		license:                'MIT'
		description:            desc
		personality:            pers
		theme:                  theme_id
		chromatic:              NestChromatic{
			enabled: chrom_enabled
			variant: chrom_variant
		}
		has_chromatic:          true
		layout_preset:          layout
		experience_mode:        exp
		workspace_face:         face
		wallpaper:              wall
		recommended_extensions: []string{}
		source_path:            opts.file
	}
}

// nest_export_report implements `horneroctl nest export <file> --yes [--dry-run]`.
pub fn nest_export_report(opts NestExportOptions) CommandResult {
	name := 'nest export'
	if opts.file.len == 0 || opts.file.ends_with('/') || os.is_dir(opts.file) {
		return fail_result(name, 'invalid output file path: ${opts.file}.\nExample: horneroctl nest export my-nest.json --dry-run')
	}
	if !opts.yes && !opts.dry_run {
		return fail_result(name, 'refusing to export without --yes (preview with --dry-run).\nExample: horneroctl nest export ${opts.file} --dry-run')
	}
	spec := current_live_nest(opts) or { return fail_result(name, err.msg()) }
	if opts.dry_run {
		mut data := nest_data_map(spec)
		data['file'] = opts.file
		data['dry_run'] = 'true'
		return ok_result(name, 'would export nest "${spec.id}" to ${opts.file}', data)
	}
	write_file_atomic(opts.file, encode_nest_json(spec)) or {
		return fail_result(name, 'cannot write ${opts.file}: ${err.msg()}')
	}
	mut data := nest_data_map(spec)
	data['file'] = opts.file
	return ok_result(name, 'exported nest "${spec.id}" to ${opts.file}', data)
}

pub struct NestApplyOptions {
pub:
	target  string // id or file path
	dry_run bool
	yes     bool
}

fn resolve_nest_wallpaper_file(rel string) string {
	if rel.len == 0 || !is_safe_nest_wallpaper(rel) {
		return ''
	}
	mut roots := resolve_wallpapers_dirs_for_read()
	pics := resolve_pictures_wallpapers_dir()
	if pics.len > 0 {
		roots << pics
	}
	for r in roots {
		cand := os.join_path(r, rel)
		if os.is_file(cand) {
			return os.real_path(cand)
		}
	}
	return ''
}

fn apply_nest_shell_fields(nest NestSpec) !string {
	path := shell_config_file(resolve_paths())
	mut doc := map[string]json2.Any{}
	if os.is_file(path) {
		raw := os.read_file(path) or { return error('cannot read ${path}: ${err.msg()}') }
		parsed := json2.decode[json2.Any](raw) or {
			return error('${path} is not valid JSON; not touching it')
		}
		if parsed !is map[string]json2.Any {
			return error('${path} is not a JSON object; not touching it')
		}
		doc = parsed.as_map()
	}
	mut appearance := jmap(doc, 'appearance')
	apply_personality_shell_appearance(mut appearance, personality_profile(nest.personality))
	if nest.has_chromatic || nest.chromatic.variant.len > 0 {
		mut chrom := jmap(appearance, 'chromatic')
		if nest.chromatic.variant.len > 0 {
			chrom['variant'] = json2.Any(nest.chromatic.variant)
		}
		appearance['chromatic'] = json2.Any(chrom)
	}
	doc['appearance'] = json2.Any(appearance)
	if nest.workspace_face.len > 0 {
		mut bar := jmap(doc, 'bar')
		mut ws := jmap(bar, 'workspaces')
		ws['face'] = json2.Any(nest.workspace_face)
		bar['workspaces'] = json2.Any(ws)
		doc['bar'] = json2.Any(bar)
	}
	write_file_atomic(path, json2.encode(doc, escape_unicode: true) + '\n')!
	return path
}

fn apply_nest_experience_mode(target_mode string) (bool, string) {
	paths := resolve_paths()
	exp_file := os.join_path(paths.state_dir, 'hornero', 'experience.json')
	mut prev := 'everyday'
	if raw := os.read_file(exp_file) {
		if doc := parse_json_object(raw) {
			cur := jget(doc, 'mode')
			if valid_experience_mode(cur) {
				prev = cur
			}
		}
	}
	now := time.utc()
	iso := '${now.year:04}-${now.month:02}-${now.day:02}T${now.hour:02}:${now.minute:02}:${now.second:02}Z'
	state_doc := {
		'schemaVersion':      json2.Any(1)
		'mode':               json2.Any(target_mode)
		'previous':           json2.Any(prev)
		'source':             json2.Any('cli')
		'auto':               json2.Any(false)
		'changedAt':          json2.Any(iso)
		'studioAudioRestore': json2.Any('')
	}
	write_file_atomic(exp_file, json2.encode(state_doc, escape_unicode: true) + '\n') or {
		return false, 'cannot write ${exp_file}: ${err.msg()}'
	}
	if !shell_ipc_bypassed() && shell_running() {
		bin := resolve_qs_bin()
		if bin.len > 0 {
			_ = run_exec(ExecSpec{
				prog:        bin
				args:        ['ipc', 'call', 'experience', 'set', target_mode]
				timeout_sec: experience_ipc_timeout_sec
			})
		}
	}
	return true, ''
}

// nest_apply_report implements `horneroctl nest apply <id|file> [--dry-run] [--yes]`.
pub fn nest_apply_report(opts NestApplyOptions) CommandResult {
	return nest_apply_report_with(opts, default_appearance_backends())
}

// nest_apply_report_with is the injectable worker for `nest apply`.
pub fn nest_apply_report_with(opts NestApplyOptions, deps AppearanceBackends) CommandResult {
	name := 'nest apply'
	nest := resolve_nest_target(opts.target) or { return fail_result(name, err.msg()) }
	// Pre-validate referenced theme and layout preset before creating any snapshot
	// or mutating user state.
	if nest.theme != chromatic_theme_id {
		pack := read_pack_map(nest.theme) or {
			return fail_result(name, 'nest "${nest.id}" references missing theme "${nest.theme}": ${err.msg()}')
		}
		_ = parse_signal_theme(nest.theme, pack) or {
			return fail_result(name, 'nest "${nest.id}" references invalid Signal theme "${nest.theme}": ${err.msg()}')
		}
	}
	preset_file := preset_find_file(nest.layout_preset)
	if preset_file.len == 0 {
		return fail_result(name, 'nest "${nest.id}" references missing layoutPreset "${nest.layout_preset}"')
	}
	load_err := preset_load_error(preset_file)
	if load_err.len > 0 {
		return fail_result(name, 'nest "${nest.id}" references invalid layoutPreset "${nest.layout_preset}": ${load_err}')
	}
	resolved_wall := resolve_nest_wallpaper_file(nest.wallpaper)
	if opts.dry_run {
		mut lines := [
			'would create snapshot backup before applying nest "${nest.id}"',
			'would apply theme ${nest.theme} (chromatic=${nest.chromatic.enabled}, variant=${nest.chromatic.variant})',
			'would apply layoutPreset ${nest.layout_preset}',
			'would set appearance.personality=${nest.personality}',
		]
		if nest.workspace_face.len > 0 {
			lines << 'would set bar.workspaces.face=${nest.workspace_face}'
		}
		lines << 'would set experienceMode=${nest.experience_mode}'
		if resolved_wall.len > 0 {
			lines << 'would set wallpaper=${resolved_wall}'
		} else if nest.wallpaper.len > 0 {
			lines << 'note: optional wallpaper "${nest.wallpaper}" not installed locally; keeping current wallpaper'
		}
		mut data := nest_data_map(nest)
		data['dry_run'] = 'true'
		data['resolved_wallpaper'] = resolved_wall
		return ok_result(name, lines.join('\n'), data)
	}
	if !opts.yes {
		return fail_result(name, 'refusing to apply nest "${nest.id}" without --yes (preview with --dry-run).\nExample: horneroctl nest apply ${opts.target} --dry-run')
	}
	snap := snapshot_create_native(false)
	if !snap.ok {
		return fail_result(name, 'snapshot backup failed before applying nest "${nest.id}": ${snap.message}')
	}
	snap_id := snap.data['id'] or { '' }
	mut warnings := []string{}
	if nest.theme != chromatic_theme_id {
		t_res := theme_apply_native_with(nest.theme, resolved_wall, false, deps)
		if !t_res.ok {
			return fail_result(name, 'theme apply failed for nest "${nest.id}" (snapshot ${snap_id} preserved): ${t_res.message}')
		}
	} else if resolved_wall.len > 0 {
		w_res := set_wallpaper_only(name, resolved_wall, false)
		if !w_res.ok {
			warnings << w_res.message
		}
	}
	if nest.wallpaper.len > 0 && resolved_wall.len == 0 {
		warnings << 'optional wallpaper "${nest.wallpaper}" not found locally; kept existing wallpaper'
	}
	p_res := preset_apply_report(PresetApplyOptions{
		name:    nest.layout_preset
		dry_run: false
		yes:     true
	})
	if !p_res.ok {
		return fail_result(name, 'layoutPreset apply failed for nest "${nest.id}" (snapshot ${snap_id} preserved): ${p_res.message}')
	}
	shell_path := apply_nest_shell_fields(nest) or {
		return fail_result(name, 'cannot persist shell settings for nest "${nest.id}" (snapshot ${snap_id} preserved): ${err.msg()}')
	}
	prop := propagate_personality_full_stack(personality_profile(nest.personality))
	for w in prop.warnings {
		warnings << w
	}
	exp_ok, exp_err := apply_nest_experience_mode(nest.experience_mode)
	if !exp_ok {
		return fail_result(name, 'cannot persist experience mode for nest "${nest.id}" (snapshot ${snap_id} preserved): ${exp_err}')
	}
	if nest.chromatic.enabled && chromatic_helper_path().len > 0 {
		c_res := chromatic_apply(ChromaticOptions{
			verb:    'apply'
			variant: nest.chromatic.variant
			yes:     true
		}, ChromaticBackends{
			reload:     default_chromatic_reload
			appearance: deps
		})
		if !c_res.ok {
			warnings << 'chromatic apply note: ${c_res.message}'
		}
	}
	mut msg := 'applied nest "${nest.name}" (${nest.id}); snapshot backup: ${snap_id}'
	if warnings.len > 0 {
		msg += '\nwarnings: ' + warnings.join('; ')
	}
	mut data := nest_data_map(nest)
	data['snapshot'] = snap_id
	data['shell_config'] = shell_path
	data['resolved_wallpaper'] = resolved_wall
	if warnings.len > 0 {
		data['warnings'] = warnings.join('; ')
	}
	return ok_result(name, msg, data)
}
