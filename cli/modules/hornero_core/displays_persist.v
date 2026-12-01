module hornero_core

import os
import x.json2

// Display inspection, non-destructive compositor drop-in persistence
// (Hyprland Lua, Hyprland Conf, Niri KDL), VRR/HDR capability detection,
// and topology-matched named display profiles (DSP-01).

pub struct DisplayOutputConfig {
pub mut:
	name            string
	description     string
	disabled        bool
	primary         bool
	width           int
	height          int
	refresh         f64
	mode            string
	x               int
	y               int
	scale           f64 = 1.0
	transform       int
	vrr_supported   bool
	vrr             int // 0=off, 1=on, 2=on-demand/fullscreen
	hdr_supported   bool
	hdr             bool
	bitdepth        int = 8
	cm              string
	sdr_brightness  f64 = 1.0
	sdr_saturation  f64 = 1.0
	mirror_of       string
	available_modes []string
	focused         bool
}

pub struct SavedDisplayProfile {
pub mut:
	id           string
	name         string
	compositor   string
	topology_key string
	outputs      []DisplayOutputConfig
	created_at   string
	updated_at   string
}

pub struct DisplayProfilesStore {
pub mut:
	schema_version int = 1
	active_profile string
	profiles       []SavedDisplayProfile
}

pub fn resolve_hypr_monitors_lua_file() string {
	env := os.getenv('HORNERO_HYPR_MONITORS_LUA_FILE')
	if env.len > 0 {
		return env
	}
	return os.join_path(resolve_paths().config_dir, 'hypr', 'hyprland.lua.d', 'monitors-user.lua')
}

pub fn resolve_hypr_monitors_conf_file() string {
	env := os.getenv('HORNERO_HYPR_MONITORS_CONF_FILE')
	if env.len > 0 {
		return env
	}
	return os.join_path(resolve_paths().config_dir, 'hypr', 'hyprland.conf.d', 'monitors-user.conf')
}

pub fn resolve_niri_outputs_kdl_file() string {
	env := os.getenv('HORNERO_NIRI_OUTPUTS_KDL_FILE')
	if env.len > 0 {
		return env
	}
	return os.join_path(resolve_paths().config_dir, 'niri', 'outputs-user.kdl')
}

pub fn resolve_display_profiles_file() string {
	env := os.getenv('HORNERO_DISPLAY_PROFILES_FILE')
	if env.len > 0 {
		return env
	}
	return os.join_path(resolve_paths().state_dir, 'hornero', 'display-profiles.json')
}

pub fn is_valid_display_profile_id(id string) bool {
	if id.len == 0 || id.len > 48 {
		return false
	}
	for b in id.bytes() {
		is_lower := b >= `a` && b <= `z`
		is_digit := b >= `0` && b <= `9`
		if !is_lower && !is_digit && b != `_` && b != `-` {
			return false
		}
	}
	return true
}

pub fn is_valid_display_output_name(name string) bool {
	if name.len == 0 || name.len > 64 {
		return false
	}
	for b in name.bytes() {
		is_alpha := (b >= `a` && b <= `z`) || (b >= `A` && b <= `Z`)
		is_digit := b >= `0` && b <= `9`
		if !is_alpha && !is_digit && b != `-` && b != `_` && b != `.` && b != `:` {
			return false
		}
	}
	return true
}

pub fn displays_config_format(compositor string) string {
	if compositor == 'niri' {
		return 'niri-kdl'
	}
	if hypr_lua_config_enabled() {
		return 'hypr-lua'
	}
	return 'hypr-conf'
}

pub fn displays_dropin_path(format string) string {
	return match format {
		'hypr-lua' { resolve_hypr_monitors_lua_file() }
		'niri-kdl' { resolve_niri_outputs_kdl_file() }
		else { resolve_hypr_monitors_conf_file() }
	}
}

pub fn displays_dropin_included(format string) bool {
	cfg_dir := resolve_paths().config_dir
	match format {
		'hypr-lua' {
			path := os.join_path(cfg_dir, 'hypr', 'hyprland.lua')
			raw := os.read_file(path) or { return false }
			for line in raw.split_into_lines() {
				t := line.trim_space()
				if t.starts_with('--') {
					continue
				}
				if t.contains('monitors-user.lua') || t.contains('hyprland.lua.d') {
					return true
				}
			}
			return false
		}
		'hypr-conf' {
			path := os.join_path(cfg_dir, 'hypr', 'hyprland.conf')
			raw := os.read_file(path) or { return false }
			for line in raw.split_into_lines() {
				t := line.trim_space()
				if t.starts_with('#') {
					continue
				}
				if t.contains('monitors-user.conf') || t.contains('hyprland.conf.d') {
					return true
				}
			}
			return false
		}
		'niri-kdl' {
			path := os.join_path(cfg_dir, 'niri', 'config.kdl')
			raw := os.read_file(path) or { return false }
			for line in raw.split_into_lines() {
				t := line.trim_space()
				if t.starts_with('//') || t.starts_with('/-') {
					continue
				}
				if t.contains('include') && t.contains('outputs-user.kdl') {
					return true
				}
			}
			return false
		}
		else {
			return false
		}
	}
}

pub fn displays_topology_key(outputs []DisplayOutputConfig) string {
	mut names := []string{}
	for o in outputs {
		if o.name.len > 0 && o.name !in names {
			names << o.name
		}
	}
	names.sort()
	return names.join('+')
}

fn niri_transform_str_to_int(s string) int {
	return match s.to_lower() {
		'90' { 1 }
		'180' { 2 }
		'270' { 3 }
		'flipped' { 4 }
		'flipped90', 'flipped-90' { 5 }
		'flipped180', 'flipped-180' { 6 }
		'flipped270', 'flipped-270' { 7 }
		else { 0 }
	}
}

fn niri_transform_int_to_kdl(t int) string {
	return match t {
		1 { '90' }
		2 { '180' }
		3 { '270' }
		4 { 'flipped' }
		5 { 'flipped-90' }
		6 { 'flipped-180' }
		7 { 'flipped-270' }
		else { 'normal' }
	}
}

fn format_display_scale(scale f64) string {
	s := if scale > 0 { scale } else { 1.0 }
	if s == f64(int(s)) {
		return int(s).str()
	}
	return '${s:.2f}'.trim_right('0').trim_right('.')
}

fn format_display_float(v f64) string {
	if v == f64(int(v)) {
		return '${int(v)}.0'
	}
	return '${v:.2f}'.trim_right('0').trim_right('.')
}

fn format_display_mode_string(w int, h int, hz f64) string {
	if w <= 0 || h <= 0 {
		return 'preferred'
	}
	if hz <= 0 {
		return '${w}x${h}'
	}
	return '${w}x${h}@${hz:.3f}'
}

pub fn displays_parse_hypr_monitors_all_json(raw string) ![]DisplayOutputConfig {
	decoded := json2.decode[json2.Any](raw) or {
		return error('failed to parse hyprctl monitors JSON: ${err}')
	}
	if decoded !is []json2.Any {
		return error('hyprctl monitors JSON must be an array')
	}
	arr := decoded.as_array()
	mut out := []DisplayOutputConfig{}
	for item in arr {
		if item !is map[string]json2.Any {
			continue
		}
		m := item.as_map()
		name := json2_str(m, 'name')
		if name.len == 0 {
			continue
		}
		width := int(json2_f64(m, 'width'))
		height := int(json2_f64(m, 'height'))
		refresh := json2_f64(m, 'refreshRate')
		mut scale := json2_f64(m, 'scale')
		if scale <= 0 {
			scale = 1.0
		}
		transform := int(json2_f64(m, 'transform'))
		mut vrr_val := 0
		mut vrr_supported := false
		if vrr_any := m['vrr'] {
			vrr_supported = true
			if vrr_any is bool {
				vrr_val = if vrr_any { 1 } else { 0 }
			} else {
				vrr_val = vrr_any.int()
			}
		}
		cur_fmt := json2_str(m, 'currentFormat')
		cm := json2_str(m, 'colorManagementPreset')
		mut sdr_b := json2_f64(m, 'sdrBrightness')
		if sdr_b <= 0 {
			sdr_b = 1.0
		}
		mut sdr_s := json2_f64(m, 'sdrSaturation')
		if sdr_s <= 0 {
			sdr_s = 1.0
		}
		hdr_supported := 'colorManagementPreset' in m || 'sdrBrightness' in m
			|| cur_fmt.contains('2101010')
		hdr := cm in ['hdr', 'hdredid']
		bitdepth := if cur_fmt.contains('2101010') || hdr { 10 } else { 8 }
		mut mirror := json2_str(m, 'mirrorOf')
		if mirror == 'none' {
			mirror = ''
		}
		mut modes := []string{}
		if modes_any := m['availableModes'] {
			if modes_any is []json2.Any {
				for ma in modes_any {
					if ma is string && ma.len > 0 {
						modes << ma
					}
				}
			}
		}
		out << DisplayOutputConfig{
			name:            name
			description:     json2_str(m, 'description')
			disabled:        json2_bool(m, 'disabled')
			width:           width
			height:          height
			refresh:         refresh
			mode:            format_display_mode_string(width, height, refresh)
			x:               int(json2_f64(m, 'x'))
			y:               int(json2_f64(m, 'y'))
			scale:           scale
			transform:       transform
			vrr_supported:   vrr_supported
			vrr:             vrr_val
			hdr_supported:   hdr_supported
			hdr:             hdr
			bitdepth:        bitdepth
			cm:              cm
			sdr_brightness:  sdr_b
			sdr_saturation:  sdr_s
			mirror_of:       mirror
			available_modes: modes
			focused:         json2_bool(m, 'focused')
		}
	}
	return out
}

pub fn displays_parse_niri_outputs_json(raw string) ![]DisplayOutputConfig {
	decoded := json2.decode[json2.Any](raw) or {
		return error('failed to parse niri outputs JSON: ${err}')
	}
	if decoded !is map[string]json2.Any {
		return error('niri outputs JSON must be an object')
	}
	obj := decoded.as_map()
	mut keys := obj.keys()
	keys.sort()
	mut out := []DisplayOutputConfig{}
	for key in keys {
		val := obj[key] or { continue }
		if val !is map[string]json2.Any {
			continue
		}
		m := val.as_map()
		mut name := json2_str(m, 'name')
		if name.len == 0 {
			name = key
		}
		mut desc := json2_str(m, 'description')
		if desc.len == 0 {
			make := json2_str(m, 'make')
			model := json2_str(m, 'model')
			desc = '${make} ${model}'.trim_space()
		}
		mut avail_modes := []string{}
		mut mode_widths := []int{}
		mut mode_heights := []int{}
		mut mode_hzs := []f64{}
		if modes_any := m['modes'] {
			if modes_any is []json2.Any {
				for ma in modes_any {
					if ma !is map[string]json2.Any {
						continue
					}
					mm := ma.as_map()
					mw := int(json2_f64(mm, 'width'))
					mh := int(json2_f64(mm, 'height'))
					mhz := json2_f64(mm, 'refresh_rate') / 1000.0
					mode_widths << mw
					mode_heights << mh
					mode_hzs << mhz
					avail_modes << format_display_mode_string(mw, mh, mhz)
				}
			}
		}
		mut width := 0
		mut height := 0
		mut refresh := 0.0
		mut disabled := false
		if cm_any := m['current_mode'] {
			if cm_any is json2.Null {
				disabled = true
			} else {
				idx := cm_any.int()
				if idx >= 0 && idx < mode_widths.len {
					width = mode_widths[idx]
					height = mode_heights[idx]
					refresh = mode_hzs[idx]
				}
			}
		} else {
			disabled = true
		}
		mut x := 0
		mut y := 0
		mut scale := 1.0
		mut transform := 0
		if log_any := m['logical'] {
			if log_any is map[string]json2.Any {
				lm := log_any.as_map()
				x = int(json2_f64(lm, 'x'))
				y = int(json2_f64(lm, 'y'))
				if width == 0 {
					width = int(json2_f64(lm, 'width'))
				}
				if height == 0 {
					height = int(json2_f64(lm, 'height'))
				}
				s := json2_f64(lm, 'scale')
				if s > 0 {
					scale = s
				}
				transform = niri_transform_str_to_int(json2_str(lm, 'transform'))
				disabled = false
			}
		}
		vrr_sup := json2_bool(m, 'vrr_supported')
		vrr_en := json2_bool(m, 'vrr_enabled')
		hdr_sup := json2_bool(m, 'hdr_supported')
		hdr_en := json2_bool(m, 'hdr_enabled')
		out << DisplayOutputConfig{
			name:            name
			description:     desc
			disabled:        disabled
			width:           width
			height:          height
			refresh:         refresh
			mode:            format_display_mode_string(width, height, refresh)
			x:               x
			y:               y
			scale:           scale
			transform:       transform
			vrr_supported:   vrr_sup
			vrr:             if vrr_en { 1 } else { 0 }
			hdr_supported:   hdr_sup
			hdr:             hdr_en
			bitdepth:        if hdr_en { 10 } else { 8 }
			available_modes: avail_modes
			focused:         json2_bool(m, 'focused')
		}
	}
	return out
}

pub fn displays_inspect_live() ([]DisplayOutputConfig, string) {
	kind := detect_compositor()
	comp := kind.str()
	match kind {
		.hyprland {
			bin := resolve_hyprctl_bin()
			if bin.len == 0 {
				return []DisplayOutputConfig{}, comp
			}
			rep := run_exec(ExecSpec{
				prog: bin
				args: ['monitors', 'all', '-j']
			})
			if !rep.ok {
				return []DisplayOutputConfig{}, comp
			}
			outs := displays_parse_hypr_monitors_all_json(rep.output) or {
				return []DisplayOutputConfig{}, comp
			}
			return outs, comp
		}
		.niri {
			bin := resolve_niri_bin()
			if bin.len == 0 {
				return []DisplayOutputConfig{}, comp
			}
			rep := run_exec(ExecSpec{
				prog: bin
				args: ['msg', '--json', 'outputs']
			})
			if !rep.ok {
				return []DisplayOutputConfig{}, comp
			}
			outs := displays_parse_niri_outputs_json(rep.output) or {
				return []DisplayOutputConfig{}, comp
			}
			return outs, comp
		}
		.mango, .sway, .scroll, .miracle, .labwc, .unknown {
			return []DisplayOutputConfig{}, comp
		}
	}
}

fn display_output_to_json_any(o DisplayOutputConfig) json2.Any {
	mut m := map[string]json2.Any{}
	m['name'] = json2.Any(o.name)
	m['description'] = json2.Any(o.description)
	m['disabled'] = json2.Any(o.disabled)
	m['primary'] = json2.Any(o.primary)
	m['width'] = json2.Any(o.width)
	m['height'] = json2.Any(o.height)
	m['refresh'] = json2.Any(o.refresh)
	m['mode'] = json2.Any(o.mode)
	m['x'] = json2.Any(o.x)
	m['y'] = json2.Any(o.y)
	m['scale'] = json2.Any(o.scale)
	m['transform'] = json2.Any(o.transform)
	m['vrrSupported'] = json2.Any(o.vrr_supported)
	m['vrr'] = json2.Any(o.vrr)
	m['hdrSupported'] = json2.Any(o.hdr_supported)
	m['hdr'] = json2.Any(o.hdr)
	m['bitdepth'] = json2.Any(o.bitdepth)
	m['cm'] = json2.Any(o.cm)
	m['sdrBrightness'] = json2.Any(o.sdr_brightness)
	m['sdrSaturation'] = json2.Any(o.sdr_saturation)
	m['mirrorOf'] = json2.Any(o.mirror_of)
	mut modes_arr := []json2.Any{}
	for am in o.available_modes {
		modes_arr << json2.Any(am)
	}
	m['availableModes'] = json2.Any(modes_arr)
	m['focused'] = json2.Any(o.focused)
	return json2.Any(m)
}

fn display_outputs_to_json(outputs []DisplayOutputConfig) string {
	mut arr := []json2.Any{}
	for o in outputs {
		arr << display_output_to_json_any(o)
	}
	return json2.encode(arr)
}

fn parse_display_output_map(m map[string]json2.Any) !DisplayOutputConfig {
	name := json2_str(m, 'name')
	if !is_valid_display_output_name(name) {
		return error('invalid output name: "${name}"')
	}
	mut scale := json2_f64(m, 'scale')
	if scale <= 0 {
		scale = 1.0
	}
	mut bd := int(json2_f64(m, 'bitdepth'))
	if bd != 10 {
		bd = 8
	}
	mut sdr_b := json2_f64(m, 'sdrBrightness')
	if sdr_b <= 0 {
		sdr_b = 1.0
	}
	mut sdr_s := json2_f64(m, 'sdrSaturation')
	if sdr_s <= 0 {
		sdr_s = 1.0
	}
	w := int(json2_f64(m, 'width'))
	h := int(json2_f64(m, 'height'))
	hz := json2_f64(m, 'refresh')
	mut mode := json2_str(m, 'mode')
	if mode.len == 0 {
		mode = format_display_mode_string(w, h, hz)
	}
	mut modes := []string{}
	if modes_any := m['availableModes'] {
		if modes_any is []json2.Any {
			for ma in modes_any {
				if ma is string && ma.len > 0 {
					modes << ma
				}
			}
		}
	}
	mut vrr := int(json2_f64(m, 'vrr'))
	if vrr < 0 || vrr > 2 {
		vrr = 0
	}
	return DisplayOutputConfig{
		name:            name
		description:     json2_str(m, 'description')
		disabled:        json2_bool(m, 'disabled')
		primary:         json2_bool(m, 'primary')
		width:           w
		height:          h
		refresh:         hz
		mode:            mode
		x:               int(json2_f64(m, 'x'))
		y:               int(json2_f64(m, 'y'))
		scale:           scale
		transform:       int(json2_f64(m, 'transform')) % 8
		vrr_supported:   json2_bool(m, 'vrrSupported')
		vrr:             vrr
		hdr_supported:   json2_bool(m, 'hdrSupported')
		hdr:             json2_bool(m, 'hdr')
		bitdepth:        bd
		cm:              json2_str(m, 'cm')
		sdr_brightness:  sdr_b
		sdr_saturation:  sdr_s
		mirror_of:       json2_str(m, 'mirrorOf')
		available_modes: modes
		focused:         json2_bool(m, 'focused')
	}
}

pub fn parse_display_outputs_spec_json(raw string) ![]DisplayOutputConfig {
	decoded := json2.decode[json2.Any](raw) or {
		return error('invalid display spec JSON: ${err}')
	}
	mut arr := []json2.Any{}
	if decoded is []json2.Any {
		arr = decoded.clone()
	} else if decoded is map[string]json2.Any {
		if outs := decoded['outputs'] {
			if outs is []json2.Any {
				arr = outs.clone()
			} else {
				return error('spec "outputs" must be a JSON array')
			}
		} else {
			return error('spec JSON object must contain "outputs" array')
		}
	} else {
		return error('display spec JSON must be an array or object with "outputs"')
	}
	mut out := []DisplayOutputConfig{}
	for item in arr {
		if item !is map[string]json2.Any {
			return error('each display spec entry must be a JSON object')
		}
		out << parse_display_output_map(item.as_map())!
	}
	return out
}

fn display_profile_to_json_any(p SavedDisplayProfile) json2.Any {
	mut m := map[string]json2.Any{}
	m['id'] = json2.Any(p.id)
	m['name'] = json2.Any(p.name)
	m['compositor'] = json2.Any(p.compositor)
	m['topologyKey'] = json2.Any(p.topology_key)
	mut outs := []json2.Any{}
	for o in p.outputs {
		outs << display_output_to_json_any(o)
	}
	m['outputs'] = json2.Any(outs)
	m['createdAt'] = json2.Any(p.created_at)
	m['updatedAt'] = json2.Any(p.updated_at)
	return json2.Any(m)
}

fn display_profiles_to_json(profiles []SavedDisplayProfile) string {
	mut arr := []json2.Any{}
	for p in profiles {
		arr << display_profile_to_json_any(p)
	}
	return json2.encode(arr)
}

fn parse_display_profile_map(m map[string]json2.Any) !SavedDisplayProfile {
	id := json2_str(m, 'id')
	if !is_valid_display_profile_id(id) {
		return error('invalid profile id: "${id}"')
	}
	mut outs := []DisplayOutputConfig{}
	if outs_any := m['outputs'] {
		if outs_any is []json2.Any {
			for item in outs_any {
				if item is map[string]json2.Any {
					outs << parse_display_output_map(item.as_map())!
				}
			}
		}
	}
	mut topo := json2_str(m, 'topologyKey')
	if topo.len == 0 {
		topo = displays_topology_key(outs)
	}
	mut label := json2_str(m, 'name')
	if label.len == 0 {
		label = id
	}
	return SavedDisplayProfile{
		id:           id
		name:         label
		compositor:   json2_str(m, 'compositor')
		topology_key: topo
		outputs:      outs
		created_at:   json2_str(m, 'createdAt')
		updated_at:   json2_str(m, 'updatedAt')
	}
}

pub fn read_display_profiles_store() DisplayProfilesStore {
	path := resolve_display_profiles_file()
	if !os.is_file(path) {
		return DisplayProfilesStore{}
	}
	raw := os.read_file(path) or { return DisplayProfilesStore{} }
	if raw.trim_space().len == 0 {
		return DisplayProfilesStore{}
	}
	decoded := json2.decode[json2.Any](raw) or { return DisplayProfilesStore{} }
	if decoded !is map[string]json2.Any {
		return DisplayProfilesStore{}
	}
	m := decoded.as_map()
	mut store := DisplayProfilesStore{
		schema_version: int(json2_f64(m, 'schemaVersion'))
		active_profile: json2_str(m, 'activeProfile')
	}
	if store.schema_version <= 0 {
		store.schema_version = 1
	}
	if profs_any := m['profiles'] {
		if profs_any is []json2.Any {
			for item in profs_any {
				if item is map[string]json2.Any {
					if p := parse_display_profile_map(item.as_map()) {
						store.profiles << p
					}
				}
			}
		}
	}
	return store
}

pub fn write_display_profiles_store(store DisplayProfilesStore) ! {
	mut m := map[string]json2.Any{}
	m['schemaVersion'] = json2.Any(if store.schema_version > 0 { store.schema_version } else { 1 })
	m['activeProfile'] = json2.Any(store.active_profile)
	mut arr := []json2.Any{}
	for p in store.profiles {
		arr << display_profile_to_json_any(p)
	}
	m['profiles'] = json2.Any(arr)
	write_atomic_synced(resolve_display_profiles_file(), json2.encode(m, prettify: true) + '\n')!
}

fn resolve_output_mode_str(o DisplayOutputConfig) string {
	if o.mode.len > 0 {
		return o.mode
	}
	return format_display_mode_string(o.width, o.height, o.refresh)
}

fn render_hypr_lua_monitor_call(o DisplayOutputConfig) string {
	if o.disabled {
		return 'hl.monitor({output=${hypr_lua_string(o.name)}, disabled=true})'
	}
	mode := resolve_output_mode_str(o)
	mut fields := [
		'output=${hypr_lua_string(o.name)}',
		'mode=${hypr_lua_string(mode)}',
		'position="${o.x}x${o.y}"',
		'scale=${format_display_scale(o.scale)}',
	]
	if o.transform > 0 {
		fields << 'transform=${o.transform}'
	}
	if o.vrr > 0 {
		fields << 'vrr=${o.vrr}'
	}
	if o.bitdepth == 10 {
		fields << 'bitdepth=10'
	}
	if o.cm.len > 0 {
		fields << 'cm=${hypr_lua_string(o.cm)}'
	} else if o.hdr {
		fields << 'cm="hdr"'
	}
	if o.hdr || o.cm in ['hdr', 'hdredid'] {
		fields << 'sdrbrightness=${format_display_float(o.sdr_brightness)}'
		fields << 'sdrsaturation=${format_display_float(o.sdr_saturation)}'
	}
	if o.mirror_of.len > 0 {
		fields << 'mirror=${hypr_lua_string(o.mirror_of)}'
	}
	return 'hl.monitor({${fields.join(', ')}})'
}

pub fn render_hypr_monitors_lua(outputs []DisplayOutputConfig) string {
	mut lines := ['-- Managed by horneroctl displays persist. Emptying this file restores factory autodetect.']
	for o in outputs {
		lines << render_hypr_lua_monitor_call(o)
	}
	return lines.join('\n') + '\n'
}

fn render_hypr_conf_monitor_spec(o DisplayOutputConfig) string {
	if o.disabled {
		return '${o.name},disable'
	}
	mode := resolve_output_mode_str(o)
	mut parts := [o.name, mode, '${o.x}x${o.y}', format_display_scale(o.scale)]
	if o.transform > 0 {
		parts << 'transform'
		parts << '${o.transform}'
	}
	if o.vrr > 0 {
		parts << 'vrr'
		parts << '${o.vrr}'
	}
	if o.bitdepth == 10 {
		parts << 'bitdepth'
		parts << '10'
	}
	if o.cm.len > 0 {
		parts << 'cm'
		parts << o.cm
	} else if o.hdr {
		parts << 'cm'
		parts << 'hdr'
	}
	if o.hdr || o.cm in ['hdr', 'hdredid'] {
		parts << 'sdrbrightness'
		parts << format_display_float(o.sdr_brightness)
		parts << 'sdrsaturation'
		parts << format_display_float(o.sdr_saturation)
	}
	if o.mirror_of.len > 0 {
		parts << 'mirror'
		parts << o.mirror_of
	}
	return parts.join(',')
}

pub fn render_hypr_monitors_conf(outputs []DisplayOutputConfig) string {
	mut lines := ['# Managed by horneroctl displays persist.']
	for o in outputs {
		lines << 'monitor = ${render_hypr_conf_monitor_spec(o)}'
	}
	return lines.join('\n') + '\n'
}

pub fn render_niri_outputs_kdl(outputs []DisplayOutputConfig) string {
	mut lines := ['// Managed by horneroctl displays persist. Include via: include "outputs-user.kdl"']
	for o in outputs {
		lines << 'output "${o.name}" {'
		if o.disabled {
			lines << '    off'
			lines << '}'
			continue
		}
		mode := resolve_output_mode_str(o)
		if mode != 'preferred' {
			lines << '    mode "${mode}"'
		}
		lines << '    scale ${format_display_scale(o.scale)}'
		lines << '    transform "${niri_transform_int_to_kdl(o.transform)}"'
		lines << '    position x=${o.x} y=${o.y}'
		if o.vrr == 1 {
			lines << '    variable-refresh-rate'
		} else if o.vrr == 2 {
			lines << '    variable-refresh-rate on-demand=true'
		}
		lines << '}'
	}
	return lines.join('\n') + '\n'
}

fn render_dropin_for_format(format string, outputs []DisplayOutputConfig) string {
	return match format {
		'hypr-lua' { render_hypr_monitors_lua(outputs) }
		'niri-kdl' { render_niri_outputs_kdl(outputs) }
		else { render_hypr_monitors_conf(outputs) }
	}
}

fn find_matched_display_profile(store DisplayProfilesStore, topo string) string {
	if topo.len == 0 {
		return ''
	}
	for p in store.profiles {
		if p.topology_key == topo {
			return p.id
		}
	}
	return ''
}

pub fn displays_status_report() CommandResult {
	outputs, comp := displays_inspect_live()
	format := displays_config_format(comp)
	dropin := displays_dropin_path(format)
	included := displays_dropin_included(format)
	store := read_display_profiles_store()
	topo := displays_topology_key(outputs)
	matched := find_matched_display_profile(store, topo)
	outs_json := display_outputs_to_json(outputs)
	profs_json := display_profiles_to_json(store.profiles)
	mut lines := [
		'compositor: ${comp}',
		'configFormat: ${format}',
		'dropinPath: ${dropin}',
		'dropinIncluded: ${included}',
		'topologyKey: ${if topo.len > 0 { topo } else { 'none' }}',
		'activeProfile: ${if store.active_profile.len > 0 { store.active_profile } else { 'none' }}',
		'matchedProfile: ${if matched.len > 0 { matched } else { 'none' }}',
		'outputs: ${outputs.len}',
		'profiles: ${store.profiles.len}',
	]
	return ok_result('displays status', lines.join('\n'), {
		'compositor':     comp
		'configFormat':   format
		'dropinPath':     dropin
		'dropinIncluded': '${included}'
		'activeProfile':  store.active_profile
		'matchedProfile': matched
		'topologyKey':    topo
		'outputsJson':    outs_json
		'profilesJson':   profs_json
	})
}

pub struct DisplaysPersistOptions {
pub:
	spec_json string
	spec_file string
	dry_run   bool
	yes       bool
}

fn load_displays_spec_or_live(spec_json string, spec_file string) !([]DisplayOutputConfig, string) {
	if spec_json.len > 0 && spec_file.len > 0 {
		return error('pass either --spec-json or --spec-file, not both')
	}
	if spec_json.len > 0 {
		outs := parse_display_outputs_spec_json(spec_json)!
		return outs, detect_compositor().str()
	}
	if spec_file.len > 0 {
		raw := os.read_file(spec_file) or {
			return error('cannot read --spec-file ${spec_file}: ${err.msg()}')
		}
		outs := parse_display_outputs_spec_json(raw)!
		return outs, detect_compositor().str()
	}
	outs, comp := displays_inspect_live()
	return outs, comp
}

pub fn displays_persist_report(opts DisplaysPersistOptions) CommandResult {
	if !opts.yes && !opts.dry_run {
		return fail_result('displays persist', 'refusing to write display config without --yes (preview with --dry-run).\nExample: horneroctl displays persist --dry-run')
	}
	outputs, comp := load_displays_spec_or_live(opts.spec_json, opts.spec_file) or {
		return fail_result('displays persist', err.msg())
	}
	if outputs.len == 0 && !opts.dry_run {
		return fail_result('displays persist', 'no live outputs detected; run inside a Hyprland/Niri session or pass --spec-json / --spec-file.')
	}
	for o in outputs {
		if !is_valid_display_output_name(o.name) {
			return fail_result('displays persist', 'invalid output name: "${o.name}"')
		}
	}
	format := displays_config_format(comp)
	dropin := displays_dropin_path(format)
	included := displays_dropin_included(format)
	rendered := render_dropin_for_format(format, outputs)
	topo := displays_topology_key(outputs)
	if opts.dry_run {
		return ok_result('displays persist', 'would write ${dropin} (${format}, included=${included}):\n${rendered}', {
			'compositor':     comp
			'configFormat':   format
			'dropinPath':     dropin
			'dropinIncluded': '${included}'
			'outputCount':    '${outputs.len}'
			'topologyKey':    topo
			'dry_run':        'true'
		})
	}
	write_atomic_synced(dropin, rendered) or {
		return fail_result('displays persist', 'failed to write ${dropin}: ${err.msg()}')
	}
	mut msg := 'Wrote ${dropin} (${outputs.len} output(s)).'
	if format == 'niri-kdl' && !included {
		msg = 'Wrote outputs-user.kdl; add \'include "outputs-user.kdl"\' to ~/.config/niri/config.kdl so Niri loads it on startup.'
	} else if !included {
		msg += ' Note: main compositor config does not appear to include ${os.file_name(dropin)}.'
	}
	return ok_result('displays persist', msg, {
		'compositor':     comp
		'configFormat':   format
		'dropinPath':     dropin
		'dropinIncluded': '${included}'
		'outputCount':    '${outputs.len}'
		'topologyKey':    topo
	})
}

pub fn displays_profile_list_report() CommandResult {
	outputs, _ := displays_inspect_live()
	store := read_display_profiles_store()
	topo := displays_topology_key(outputs)
	matched := find_matched_display_profile(store, topo)
	profs_json := display_profiles_to_json(store.profiles)
	mut msg := if store.profiles.len == 0 {
		'No saved display profiles.'
	} else {
		mut lines := []string{}
		for p in store.profiles {
			marker := if p.id == store.active_profile { ' [active]' } else { '' }
			lines << '${p.id} (${p.name}) — ${p.topology_key} (${p.outputs.len} outputs)${marker}'
		}
		lines.join('\n')
	}
	return ok_result('displays profile list', msg, {
		'profilesJson':   profs_json
		'activeProfile':  store.active_profile
		'matchedProfile': matched
		'topologyKey':    topo
		'count':          '${store.profiles.len}'
	})
}

pub fn displays_profile_show_report(id string) CommandResult {
	if !is_valid_display_profile_id(id) {
		return fail_result('displays profile show', 'invalid profile id "${id}" (must match [a-z0-9_-]{1,48}).')
	}
	store := read_display_profiles_store()
	for p in store.profiles {
		if p.id == id {
			pjson := json2.encode(display_profile_to_json_any(p))
			return ok_result('displays profile show', '${p.id} (${p.name}): ${p.outputs.len} outputs (${p.topology_key})', {
				'profileId':   p.id
				'topologyKey': p.topology_key
				'profileJson': pjson
			})
		}
	}
	return fail_result('displays profile show', 'display profile "${id}" not found.')
}

pub struct DisplaysProfileSaveOptions {
pub:
	id        string
	name      string
	spec_json string
	spec_file string
	dry_run   bool
	yes       bool
}

pub fn displays_profile_save_report(opts DisplaysProfileSaveOptions) CommandResult {
	if !is_valid_display_profile_id(opts.id) {
		return fail_result('displays profile save', 'invalid profile id "${opts.id}" (must match [a-z0-9_-]{1,48}).')
	}
	if !opts.yes && !opts.dry_run {
		return fail_result('displays profile save', 'refusing to save display profile without --yes (preview with --dry-run).\nExample: horneroctl displays profile save ${opts.id} --dry-run')
	}
	outputs, comp := load_displays_spec_or_live(opts.spec_json, opts.spec_file) or {
		return fail_result('displays profile save', err.msg())
	}
	if outputs.len == 0 && !opts.dry_run {
		return fail_result('displays profile save', 'no live outputs detected; run inside Hyprland/Niri or pass --spec-json / --spec-file.')
	}
	topo := displays_topology_key(outputs)
	now_iso := chromatic_now_iso()
	label := if opts.name.len > 0 { opts.name } else { opts.id }
	mut store := read_display_profiles_store()
	mut existing_created := now_iso
	mut idx := -1
	for i, p in store.profiles {
		if p.id == opts.id {
			idx = i
			if p.created_at.len > 0 {
				existing_created = p.created_at
			}
			break
		}
	}
	prof := SavedDisplayProfile{
		id:           opts.id
		name:         label
		compositor:   comp
		topology_key: topo
		outputs:      outputs
		created_at:   existing_created
		updated_at:   now_iso
	}
	pjson := json2.encode(display_profile_to_json_any(prof))
	if opts.dry_run {
		return ok_result('displays profile save', 'would save display profile "${opts.id}" (${outputs.len} outputs, topology=${topo}) to ${resolve_display_profiles_file()}', {
			'profileId':    opts.id
			'topologyKey':  topo
			'outputCount':  '${outputs.len}'
			'profileJson':  pjson
			'profilesFile': resolve_display_profiles_file()
			'dry_run':      'true'
		})
	}
	if idx >= 0 {
		store.profiles[idx] = prof
	} else {
		store.profiles << prof
	}
	write_display_profiles_store(store) or {
		return fail_result('displays profile save', 'failed to write display profiles: ${err.msg()}')
	}
	return ok_result('displays profile save', 'Saved display profile "${opts.id}" (${outputs.len} outputs).', {
		'profileId':    opts.id
		'topologyKey':  topo
		'outputCount':  '${outputs.len}'
		'profileJson':  pjson
		'profilesFile': resolve_display_profiles_file()
	})
}

pub struct DisplaysProfileApplyOptions {
pub:
	id      string
	persist bool
	dry_run bool
	yes     bool
}

fn build_profile_apply_commands(comp string, outputs []DisplayOutputConfig) []string {
	mut cmds := []string{}
	if comp == 'niri' {
		bin := resolve_niri_bin()
		exe := if bin.len > 0 { bin } else { 'niri' }
		for o in outputs {
			if o.disabled {
				cmds << strict_command_line(exe, ['msg', 'output', o.name, 'off'])
				continue
			}
			cmds << strict_command_line(exe, ['msg', 'output', o.name, 'on'])
			mode := resolve_output_mode_str(o)
			if mode != 'preferred' {
				cmds << strict_command_line(exe, ['msg', 'output', o.name, 'mode', mode])
			}
			cmds << strict_command_line(exe, ['msg', 'output', o.name, 'scale',
				format_display_scale(o.scale)])
			cmds << strict_command_line(exe, ['msg', 'output', o.name, 'transform',
				niri_transform_int_to_kdl(o.transform)])
			cmds << strict_command_line(exe, ['msg', 'output', o.name, 'position', 'set', '${o.x}',
				'${o.y}'])
			if o.vrr == 1 {
				cmds << strict_command_line(exe, ['msg', 'output', o.name, 'vrr', 'on'])
			} else if o.vrr == 2 {
				cmds << strict_command_line(exe, ['msg', 'output', o.name, 'vrr', 'on-demand'])
			} else if o.vrr_supported {
				cmds << strict_command_line(exe, ['msg', 'output', o.name, 'vrr', 'off'])
			}
		}
	} else {
		bin := resolve_hyprctl_bin()
		exe := if bin.len > 0 { bin } else { 'hyprctl' }
		if hypr_lua_config_enabled() {
			for o in outputs {
				cmds << strict_command_line(exe, ['eval', render_hypr_lua_monitor_call(o)])
			}
		} else {
			for o in outputs {
				cmds << strict_command_line(exe, ['keyword', 'monitor',
					render_hypr_conf_monitor_spec(o)])
			}
		}
	}
	xr := backend_or_empty('HORNERO_XRANDR_BIN', 'xrandr')
	for o in outputs {
		if o.primary && !o.disabled && xr.len > 0 {
			cmds << strict_command_line(xr, ['--output', o.name, '--primary'])
			break
		}
	}
	return cmds
}

fn execute_profile_apply_commands(comp string, outputs []DisplayOutputConfig) ! {
	if comp == 'niri' {
		bin := resolve_niri_bin()
		if bin.len == 0 {
			return error('niri not found on PATH (set HORNERO_NIRI_BIN).')
		}
		for o in outputs {
			if o.disabled {
				rep := strict_exec(bin, ['msg', 'output', o.name, 'off'], false)
				if !rep.ok {
					return error('niri output ${o.name} off failed: ${rep.output}')
				}
				continue
			}
			_ = strict_exec(bin, ['msg', 'output', o.name, 'on'], false)
			mode := resolve_output_mode_str(o)
			if mode != 'preferred' {
				rep := strict_exec(bin, ['msg', 'output', o.name, 'mode', mode], false)
				if !rep.ok {
					return error('niri output ${o.name} mode failed: ${rep.output}')
				}
			}
			_ = strict_exec(bin, ['msg', 'output', o.name, 'scale', format_display_scale(o.scale)],
				false)
			_ = strict_exec(bin, ['msg', 'output', o.name, 'transform',
				niri_transform_int_to_kdl(o.transform)], false)
			_ = strict_exec(bin, ['msg', 'output', o.name, 'position', 'set', '${o.x}', '${o.y}'],
				false)
			if o.vrr == 1 {
				_ = strict_exec(bin, ['msg', 'output', o.name, 'vrr', 'on'], false)
			} else if o.vrr == 2 {
				_ = strict_exec(bin, ['msg', 'output', o.name, 'vrr', 'on-demand'], false)
			} else if o.vrr_supported {
				_ = strict_exec(bin, ['msg', 'output', o.name, 'vrr', 'off'], false)
			}
		}
	} else {
		bin := resolve_hyprctl_bin()
		if bin.len == 0 {
			return error('hyprctl not found on PATH (set HORNERO_HYPRCTL_BIN).')
		}
		if hypr_lua_config_enabled() {
			for o in outputs {
				rep := strict_exec(bin, ['eval', render_hypr_lua_monitor_call(o)], false)
				if !rep.ok {
					return error('hyprctl eval failed for ${o.name}: ${rep.output}')
				}
			}
		} else {
			for o in outputs {
				rep := strict_exec(bin, ['keyword', 'monitor', render_hypr_conf_monitor_spec(o)],
					false)
				if !rep.ok {
					return error('hyprctl keyword monitor failed for ${o.name}: ${rep.output}')
				}
			}
		}
	}
	xr := backend_or_empty('HORNERO_XRANDR_BIN', 'xrandr')
	if xr.len > 0 {
		for o in outputs {
			if o.primary && !o.disabled {
				_ = strict_exec(xr, ['--output', o.name, '--primary'], false)
				break
			}
		}
	}
}

pub fn displays_profile_apply_report(opts DisplaysProfileApplyOptions) CommandResult {
	if !is_valid_display_profile_id(opts.id) {
		return fail_result('displays profile apply', 'invalid profile id "${opts.id}" (must match [a-z0-9_-]{1,48}).')
	}
	if !opts.yes && !opts.dry_run {
		return fail_result('displays profile apply', 'refusing to apply display profile without --yes (preview with --dry-run).\nExample: horneroctl displays profile apply ${opts.id} --dry-run')
	}
	mut store := read_display_profiles_store()
	mut found := false
	mut prof := SavedDisplayProfile{}
	for p in store.profiles {
		if p.id == opts.id {
			prof = p
			found = true
			break
		}
	}
	if !found {
		return fail_result('displays profile apply', 'display profile "${opts.id}" not found.')
	}
	detected := detect_compositor().str()
	comp := if detected != 'unknown' {
		detected
	} else if prof.compositor.len > 0 && prof.compositor != 'unknown' {
		prof.compositor
	} else {
		'hyprland'
	}
	format := displays_config_format(comp)
	dropin := displays_dropin_path(format)
	included := displays_dropin_included(format)
	cmds := build_profile_apply_commands(comp, prof.outputs)
	pjson := json2.encode(display_profile_to_json_any(prof))
	if opts.dry_run {
		mut msg := 'would apply display profile "${prof.id}" (${comp}):\n' + cmds.join('\n')
		if opts.persist {
			msg += '\nwould also write ${dropin}'
		}
		return ok_result('displays profile apply', msg, {
			'profileId':      prof.id
			'compositor':     comp
			'activeProfile':  store.active_profile
			'persisted':      '${opts.persist}'
			'dropinPath':     dropin
			'dropinIncluded': '${included}'
			'command_line':   cmds.join('; ')
			'profileJson':    pjson
			'dry_run':        'true'
		})
	}
	execute_profile_apply_commands(comp, prof.outputs) or {
		return fail_result('displays profile apply', err.msg())
	}
	store.active_profile = prof.id
	write_display_profiles_store(store) or {
		return fail_result('displays profile apply', 'profile applied but failed to update activeProfile: ${err.msg()}')
	}
	if opts.persist {
		write_atomic_synced(dropin, render_dropin_for_format(format, prof.outputs)) or {
			return fail_result('displays profile apply', 'profile applied but failed to persist drop-in ${dropin}: ${err.msg()}')
		}
	}
	return ok_result('displays profile apply', 'Applied display profile "${prof.id}" (${comp}).', {
		'profileId':      prof.id
		'compositor':     comp
		'activeProfile':  prof.id
		'persisted':      '${opts.persist}'
		'dropinPath':     dropin
		'dropinIncluded': '${included}'
		'command_line':   cmds.join('; ')
		'profileJson':    pjson
	})
}

pub fn displays_profile_match_report() CommandResult {
	outputs, _ := displays_inspect_live()
	topo := displays_topology_key(outputs)
	store := read_display_profiles_store()
	mut matched := []SavedDisplayProfile{}
	for p in store.profiles {
		if topo.len > 0 && p.topology_key == topo {
			matched << p
		}
	}
	first_id := if matched.len > 0 { matched[0].id } else { '' }
	pjson := display_profiles_to_json(matched)
	msg := if matched.len == 0 {
		'No saved display profile matches topology "${topo}".'
	} else {
		'Matched ${matched.len} display profile(s) for topology "${topo}": ${matched.map(it.id).join(', ')}'
	}
	return ok_result('displays profile match', msg, {
		'topologyKey':    topo
		'matchedProfile': first_id
		'profilesJson':   pjson
		'count':          '${matched.len}'
	})
}

pub struct DisplaysProfileDeleteOptions {
pub:
	id      string
	dry_run bool
	yes     bool
}

pub fn displays_profile_delete_report(opts DisplaysProfileDeleteOptions) CommandResult {
	if !is_valid_display_profile_id(opts.id) {
		return fail_result('displays profile delete', 'invalid profile id "${opts.id}" (must match [a-z0-9_-]{1,48}).')
	}
	if !opts.yes && !opts.dry_run {
		return fail_result('displays profile delete', 'refusing to delete display profile without --yes (preview with --dry-run).\nExample: horneroctl displays profile delete ${opts.id} --dry-run')
	}
	mut store := read_display_profiles_store()
	mut kept := []SavedDisplayProfile{}
	mut found := false
	for p in store.profiles {
		if p.id == opts.id {
			found = true
			continue
		}
		kept << p
	}
	if !found {
		return fail_result('displays profile delete', 'display profile "${opts.id}" not found.')
	}
	if opts.dry_run {
		return ok_result('displays profile delete', 'would delete display profile "${opts.id}" from ${resolve_display_profiles_file()}', {
			'profileId':     opts.id
			'activeProfile': store.active_profile
			'profilesJson':  display_profiles_to_json(kept)
			'dry_run':       'true'
		})
	}
	store.profiles = kept
	if store.active_profile == opts.id {
		store.active_profile = ''
	}
	write_display_profiles_store(store) or {
		return fail_result('displays profile delete', 'failed to write display profiles: ${err.msg()}')
	}
	return ok_result('displays profile delete', 'Deleted display profile "${opts.id}".', {
		'profileId':     opts.id
		'activeProfile': store.active_profile
		'profilesJson':  display_profiles_to_json(store.profiles)
	})
}
