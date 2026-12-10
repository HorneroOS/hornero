module hornero_core

import os
import x.json2

// Visual Personalities (SPEC R1.1): orthogonal, non-destructive presentation
// layer stored in `shell.json` (`appearance.personality`) and propagated
// full-stack across Shell atmosphere, Hyprland, GTK3/GTK4, Hyprlock, Kitty,
// and optional Wayland compositors.
pub const appearance_personalities = ['cozy', 'signal', 'kawaii', 'quiet', 'neo', 'arcade']
pub const appearance_default_personality = 'cozy'

pub fn valid_appearance_personality(id string) bool {
	return id in appearance_personalities
}

pub struct PersonalityBlur {
pub:
	enabled  bool
	size     int
	passes   int
	vibrancy f64
}

pub struct PersonalityShadow {
pub:
	enabled      bool
	range        int
	render_power int
	offset       string
}

pub struct PersonalityHyprland {
pub:
	rounding          int
	rounding_power    f64
	border_size       int
	gaps_in           int
	gaps_out          int
	blur              PersonalityBlur
	shadow            PersonalityShadow
	active_opacity    f64
	inactive_opacity  f64
	dim_inactive      bool
	dim_strength      f64
	animation_profile string
}

pub struct PersonalityGtk {
pub:
	window_radius     int
	card_radius       int
	control_radius    int
	button_radius     int
	border_width      int
	accent_border_mix int
}

pub struct PersonalityHyprlock {
pub:
	rounding    int
	border_size int
}

pub struct PersonalityKitty {
pub:
	window_padding_width int
}

pub struct PersonalityAtmosphere {
pub:
	tone        string
	lamp        f64
	warmth      f64
	inner_light f64
	vignette    f64
	grain       f64
	scanlines   f64
	mascot      bool
}

pub struct PersonalityShell {
pub:
	atmosphere     PersonalityAtmosphere
	curve_style    string
	cozy_chips     bool
	workspace_face string
}

pub struct PersonalityProfile {
pub:
	id       string
	hyprland PersonalityHyprland
	gtk      PersonalityGtk
	hyprlock PersonalityHyprlock
	kitty    PersonalityKitty
	shell    PersonalityShell
}

// builtin_personality_profile returns the compiled-in canonical full-stack
// spec for one visual personality (falls back to 'cozy' for unknown ids).
pub fn builtin_personality_profile(id string) PersonalityProfile {
	match id.trim_space().to_lower() {
		'kawaii' {
			return PersonalityProfile{
				id:       'kawaii'
				hyprland: PersonalityHyprland{
					rounding:          18
					rounding_power:    2.4
					border_size:       2
					gaps_in:           10
					gaps_out:          22
					blur:              PersonalityBlur{
						enabled:  true
						size:     8
						passes:   3
						vibrancy: 0.28
					}
					shadow:            PersonalityShadow{
						enabled:      true
						range:        18
						render_power: 3
						offset:       '0 6'
					}
					active_opacity:    0.97
					inactive_opacity:  0.92
					dim_inactive:      false
					dim_strength:      0.04
					animation_profile: 'kawaii'
				}
				gtk:      PersonalityGtk{
					window_radius:     18
					card_radius:       16
					control_radius:    12
					button_radius:     999
					border_width:      1
					accent_border_mix: 28
				}
				hyprlock: PersonalityHyprlock{
					rounding:    16
					border_size: 2
				}
				kitty:    PersonalityKitty{
					window_padding_width: 18
				}
				shell:    PersonalityShell{
					atmosphere:     PersonalityAtmosphere{
						tone:        'cozy'
						lamp:        0.9
						warmth:      0.35
						inner_light: 0.85
						vignette:    0.3
						grain:       0.2
						scanlines:   0.0
						mascot:      true
					}
					curve_style:    'lively'
					cozy_chips:     true
					workspace_face: 'morph'
				}
			}
		}
		'signal' {
			return PersonalityProfile{
				id:       'signal'
				hyprland: PersonalityHyprland{
					rounding:          5
					rounding_power:    2.0
					border_size:       1
					gaps_in:           6
					gaps_out:          18
					blur:              PersonalityBlur{
						enabled:  false
						size:     8
						passes:   3
						vibrancy: 0.2
					}
					shadow:            PersonalityShadow{
						enabled:      true
						range:        12
						render_power: 3
						offset:       '0 4'
					}
					active_opacity:    1.0
					inactive_opacity:  1.0
					dim_inactive:      true
					dim_strength:      0.08
					animation_profile: 'default'
				}
				gtk:      PersonalityGtk{
					window_radius:     5
					card_radius:       5
					control_radius:    3
					button_radius:     3
					border_width:      1
					accent_border_mix: 0
				}
				hyprlock: PersonalityHyprlock{
					rounding:    3
					border_size: 1
				}
				kitty:    PersonalityKitty{
					window_padding_width: 15
				}
				shell:    PersonalityShell{
					atmosphere:     PersonalityAtmosphere{
						tone:        'plain'
						lamp:        0.55
						warmth:      0.0
						inner_light: 0.5
						vignette:    0.35
						grain:       0.18
						scanlines:   0.03
						mascot:      true
					}
					curve_style:    'smooth'
					cozy_chips:     false
					workspace_face: 'plate'
				}
			}
		}
		'quiet' {
			return PersonalityProfile{
				id:       'quiet'
				hyprland: PersonalityHyprland{
					rounding:          10
					rounding_power:    2.0
					border_size:       1
					gaps_in:           8
					gaps_out:          16
					blur:              PersonalityBlur{
						enabled:  false
						size:     6
						passes:   2
						vibrancy: 0.15
					}
					shadow:            PersonalityShadow{
						enabled:      true
						range:        10
						render_power: 3
						offset:       '0 3'
					}
					active_opacity:    1.0
					inactive_opacity:  0.97
					dim_inactive:      true
					dim_strength:      0.06
					animation_profile: 'minimal'
				}
				gtk:      PersonalityGtk{
					window_radius:     10
					card_radius:       8
					control_radius:    8
					button_radius:     8
					border_width:      1
					accent_border_mix: 0
				}
				hyprlock: PersonalityHyprlock{
					rounding:    8
					border_size: 1
				}
				kitty:    PersonalityKitty{
					window_padding_width: 16
				}
				shell:    PersonalityShell{
					atmosphere:     PersonalityAtmosphere{
						tone:        'plain'
						lamp:        0.35
						warmth:      0.05
						inner_light: 0.35
						vignette:    0.2
						grain:       0.0
						scanlines:   0.0
						mascot:      false
					}
					curve_style:    'snappy'
					cozy_chips:     false
					workspace_face: 'minimal'
				}
			}
		}
		'neo' {
			return PersonalityProfile{
				id:       'neo'
				hyprland: PersonalityHyprland{
					rounding:          2
					rounding_power:    2.0
					border_size:       2
					gaps_in:           5
					gaps_out:          14
					blur:              PersonalityBlur{
						enabled:  true
						size:     5
						passes:   2
						vibrancy: 0.25
					}
					shadow:            PersonalityShadow{
						enabled:      true
						range:        16
						render_power: 2
						offset:       '0 2'
					}
					active_opacity:    0.97
					inactive_opacity:  0.92
					dim_inactive:      true
					dim_strength:      0.10
					animation_profile: 'cyberpunk'
				}
				gtk:      PersonalityGtk{
					window_radius:     2
					card_radius:       2
					control_radius:    2
					button_radius:     2
					border_width:      1
					accent_border_mix: 22
				}
				hyprlock: PersonalityHyprlock{
					rounding:    2
					border_size: 2
				}
				kitty:    PersonalityKitty{
					window_padding_width: 12
				}
				shell:    PersonalityShell{
					atmosphere:     PersonalityAtmosphere{
						tone:        'plain'
						lamp:        0.7
						warmth:      0.0
						inner_light: 0.65
						vignette:    0.45
						grain:       0.12
						scanlines:   0.045
						mascot:      false
					}
					curve_style:    'snappy'
					cozy_chips:     false
					workspace_face: 'trace'
				}
			}
		}
		'arcade' {
			return PersonalityProfile{
				id:       'arcade'
				hyprland: PersonalityHyprland{
					rounding:          0
					rounding_power:    2.0
					border_size:       2
					gaps_in:           4
					gaps_out:          12
					blur:              PersonalityBlur{
						enabled:  false
						size:     4
						passes:   1
						vibrancy: 0.1
					}
					shadow:            PersonalityShadow{
						enabled:      false
						range:        0
						render_power: 1
						offset:       '0 0'
					}
					active_opacity:    1.0
					inactive_opacity:  1.0
					dim_inactive:      false
					dim_strength:      0.0
					animation_profile: 'cyberpunk'
				}
				gtk:      PersonalityGtk{
					window_radius:     0
					card_radius:       0
					control_radius:    0
					button_radius:     0
					border_width:      2
					accent_border_mix: 35
				}
				hyprlock: PersonalityHyprlock{
					rounding:    0
					border_size: 2
				}
				kitty:    PersonalityKitty{
					window_padding_width: 10
				}
				shell:    PersonalityShell{
					atmosphere:     PersonalityAtmosphere{
						tone:        'plain'
						lamp:        0.85
						warmth:      0.0
						inner_light: 0.75
						vignette:    0.5
						grain:       0.25
						scanlines:   0.06
						mascot:      true
					}
					curve_style:    'snappy'
					cozy_chips:     false
					workspace_face: 'pixel'
				}
			}
		}
		else {
			return PersonalityProfile{
				id:       'cozy'
				hyprland: PersonalityHyprland{
					rounding:          14
					rounding_power:    2.2
					border_size:       2
					gaps_in:           8
					gaps_out:          20
					blur:              PersonalityBlur{
						enabled:  true
						size:     6
						passes:   2
						vibrancy: 0.22
					}
					shadow:            PersonalityShadow{
						enabled:      true
						range:        14
						render_power: 3
						offset:       '0 4'
					}
					active_opacity:    0.98
					inactive_opacity:  0.94
					dim_inactive:      true
					dim_strength:      0.06
					animation_profile: 'cozy'
				}
				gtk:      PersonalityGtk{
					window_radius:     14
					card_radius:       12
					control_radius:    10
					button_radius:     10
					border_width:      1
					accent_border_mix: 12
				}
				hyprlock: PersonalityHyprlock{
					rounding:    12
					border_size: 2
				}
				kitty:    PersonalityKitty{
					window_padding_width: 16
				}
				shell:    PersonalityShell{
					atmosphere:     PersonalityAtmosphere{
						tone:        'cozy'
						lamp:        0.8
						warmth:      0.25
						inner_light: 0.8
						vignette:    0.4
						grain:       0.3
						scanlines:   0.0
						mascot:      true
					}
					curve_style:    'smooth'
					cozy_chips:     true
					workspace_face: 'cozy'
				}
			}
		}
	}
}

fn personality_registry_candidates() []string {
	override := os.getenv('HORNERO_PERSONALITIES_FILE')
	if override.len > 0 {
		return [override]
	}
	mut cands := []string{}
	data_home := xdg_or_home('XDG_DATA_HOME', '.local/share')
	cands << os.join_path(data_home, 'hornero', 'personalities', 'personalities.json')
	for base in system_data_dirs() {
		p := os.join_path(base, 'hornero', 'personalities', 'personalities.json')
		if p !in cands {
			cands << p
		}
	}
	sys_default := '/usr/share/hornero/personalities/personalities.json'
	if sys_default !in cands {
		cands << sys_default
	}
	return cands
}

fn pjson_int(m map[string]json2.Any, keys []string, fallback int) int {
	for k in keys {
		if v := m[k] {
			match v {
				int { return v }
				i64 { return int(v) }
				f64 { return int(v) }
				else {}
			}
		}
	}
	return fallback
}

fn pjson_f64(m map[string]json2.Any, keys []string, fallback f64) f64 {
	for k in keys {
		if v := m[k] {
			match v {
				f64 { return v }
				int { return f64(v) }
				i64 { return f64(v) }
				else {}
			}
		}
	}
	return fallback
}

fn pjson_bool(m map[string]json2.Any, keys []string, fallback bool) bool {
	for k in keys {
		if v := m[k] {
			if v is bool {
				return v
			}
		}
	}
	return fallback
}

fn pjson_str(m map[string]json2.Any, keys []string, fallback string) string {
	for k in keys {
		if v := m[k] {
			if v is string {
				s := v.str().trim_space()
				if s.len > 0 {
					return s
				}
			}
		}
	}
	return fallback
}

fn merge_personality_profile_from_map(base PersonalityProfile, m map[string]json2.Any) PersonalityProfile {
	h_map := jmap(m, 'hyprland')
	blur_map := jmap(h_map, 'blur')
	shadow_map := jmap(h_map, 'shadow')
	g_map := jmap(m, 'gtk')
	hl_map := jmap(m, 'hyprlock')
	k_map := jmap(m, 'kitty')
	s_map := jmap(m, 'shell')
	a_map := jmap(s_map, 'atmosphere')
	return PersonalityProfile{
		id:       base.id
		hyprland: PersonalityHyprland{
			rounding:          pjson_int(h_map, ['rounding'], base.hyprland.rounding)
			rounding_power:    pjson_f64(h_map, ['rounding_power', 'roundingPower'],
				base.hyprland.rounding_power)
			border_size:       pjson_int(h_map, ['border_size', 'borderSize'], base.hyprland.border_size)
			gaps_in:           pjson_int(h_map, ['gaps_in', 'gapsIn'], base.hyprland.gaps_in)
			gaps_out:          pjson_int(h_map, ['gaps_out', 'gapsOut'], base.hyprland.gaps_out)
			blur:              PersonalityBlur{
				enabled:  pjson_bool(blur_map, ['enabled'], base.hyprland.blur.enabled)
				size:     pjson_int(blur_map, ['size'], base.hyprland.blur.size)
				passes:   pjson_int(blur_map, ['passes'], base.hyprland.blur.passes)
				vibrancy: pjson_f64(blur_map, ['vibrancy'], base.hyprland.blur.vibrancy)
			}
			shadow:            PersonalityShadow{
				enabled:      pjson_bool(shadow_map, ['enabled'], base.hyprland.shadow.enabled)
				range:        pjson_int(shadow_map, ['range'], base.hyprland.shadow.range)
				render_power: pjson_int(shadow_map, ['render_power', 'renderPower'],
					base.hyprland.shadow.render_power)
				offset:       pjson_str(shadow_map, ['offset'], base.hyprland.shadow.offset)
			}
			active_opacity:    pjson_f64(h_map, ['active_opacity', 'activeOpacity'],
				base.hyprland.active_opacity)
			inactive_opacity:  pjson_f64(h_map, ['inactive_opacity', 'inactiveOpacity'],
				base.hyprland.inactive_opacity)
			dim_inactive:      pjson_bool(h_map, ['dim_inactive', 'dimInactive'],
				base.hyprland.dim_inactive)
			dim_strength:      pjson_f64(h_map, ['dim_strength', 'dimStrength'],
				base.hyprland.dim_strength)
			animation_profile: pjson_str(h_map, ['animation_profile', 'animationProfile'],
				base.hyprland.animation_profile)
		}
		gtk:      PersonalityGtk{
			window_radius:     pjson_int(g_map, ['window_radius', 'windowRadius'],
				base.gtk.window_radius)
			card_radius:       pjson_int(g_map, ['card_radius', 'cardRadius'], base.gtk.card_radius)
			control_radius:    pjson_int(g_map, ['control_radius', 'controlRadius'],
				base.gtk.control_radius)
			button_radius:     pjson_int(g_map, ['button_radius', 'buttonRadius'],
				base.gtk.button_radius)
			border_width:      pjson_int(g_map, ['border_width', 'borderWidth'], base.gtk.border_width)
			accent_border_mix: pjson_int(g_map, ['accent_border_mix', 'accentBorderMix'],
				base.gtk.accent_border_mix)
		}
		hyprlock: PersonalityHyprlock{
			rounding:    pjson_int(hl_map, ['rounding'], base.hyprlock.rounding)
			border_size: pjson_int(hl_map, ['border_size', 'borderSize'], base.hyprlock.border_size)
		}
		kitty:    PersonalityKitty{
			window_padding_width: pjson_int(k_map, ['window_padding_width', 'windowPaddingWidth'],
				base.kitty.window_padding_width)
		}
		shell:    PersonalityShell{
			atmosphere:     PersonalityAtmosphere{
				tone:        pjson_str(a_map, ['tone'], base.shell.atmosphere.tone)
				lamp:        pjson_f64(a_map, ['lamp'], base.shell.atmosphere.lamp)
				warmth:      pjson_f64(a_map, ['warmth'], base.shell.atmosphere.warmth)
				inner_light: pjson_f64(a_map, ['innerLight', 'inner_light'],
					base.shell.atmosphere.inner_light)
				vignette:    pjson_f64(a_map, ['vignette'], base.shell.atmosphere.vignette)
				grain:       pjson_f64(a_map, ['grain'], base.shell.atmosphere.grain)
				scanlines:   pjson_f64(a_map, ['scanlines'], base.shell.atmosphere.scanlines)
				mascot:      pjson_bool(a_map, ['mascot'], base.shell.atmosphere.mascot)
			}
			curve_style:    pjson_str(s_map, ['curveStyle', 'curve_style'], base.shell.curve_style)
			cozy_chips:     pjson_bool(s_map, ['cozyChips', 'cozy_chips'], base.shell.cozy_chips)
			workspace_face: pjson_str(s_map, ['workspaceFace', 'workspace_face'],
				base.shell.workspace_face)
		}
	}
}

// personality_profile loads the full-stack spec for `id`, checking user/system
// personalities.json first and merging onto the compiled-in canonical defaults.
pub fn personality_profile(id string) PersonalityProfile {
	norm := id.trim_space().to_lower()
	base := builtin_personality_profile(norm)
	for path in personality_registry_candidates() {
		raw := os.read_file(path) or { continue }
		doc := parse_json_object(raw) or { continue }
		root := if 'personalities' in doc && jmap(doc, 'personalities').len > 0 {
			jmap(doc, 'personalities')
		} else {
			doc
		}
		entry := jmap(root, base.id)
		if entry.len > 0 {
			return merge_personality_profile_from_map(base, entry)
		}
	}
	return base
}

// resolve_active_personality_profile resolves the active personality id and
// returns its full-stack PersonalityProfile.
pub fn resolve_active_personality_profile() PersonalityProfile {
	return personality_profile(resolve_shell_personality().id)
}

pub struct PersonalitySelection {
pub:
	id     string
	source string // shell | system | default
	path   string
}

fn read_personality_from_file(path string) ?string {
	raw := os.read_file(path) or { return none }
	parsed := json2.decode[json2.Any](raw) or { return none }
	if parsed !is map[string]json2.Any {
		return none
	}
	doc := parsed.as_map()
	app := doc['appearance'] or { return none }
	if app !is map[string]json2.Any {
		return none
	}
	val := app.as_map()['personality'] or { return none }
	if val !is string {
		return none
	}
	s := val.str().trim_space().to_lower()
	if valid_appearance_personality(s) {
		return s
	}
	return none
}

// resolve_shell_personality reads `appearance.personality` without mutating:
// user shell.json -> system shell.json -> default ('cozy').
pub fn resolve_shell_personality() PersonalitySelection {
	paths := resolve_paths()
	user_path := shell_config_file(paths)
	if id := read_personality_from_file(user_path) {
		return PersonalitySelection{
			id:     id
			source: 'shell'
			path:   user_path
		}
	}
	sys_path := system_shell_config_file(paths)
	if id := read_personality_from_file(sys_path) {
		return PersonalitySelection{
			id:     id
			source: 'system'
			path:   sys_path
		}
	}
	return PersonalitySelection{
		id:     appearance_default_personality
		source: 'default'
		path:   user_path
	}
}

// apply_personality_shell_appearance mutates an `appearance` JSON map in place
// with the personality's atmosphere, animation curveStyle, and cozyChips.
fn apply_personality_shell_appearance(mut appearance map[string]json2.Any, p PersonalityProfile) {
	appearance['personality'] = json2.Any(p.id)
	atm := p.shell.atmosphere
	appearance['atmosphere'] = json2.Any({
		'tone':       json2.Any(atm.tone)
		'lamp':       json2.Any(atm.lamp)
		'warmth':     json2.Any(atm.warmth)
		'innerLight': json2.Any(atm.inner_light)
		'vignette':   json2.Any(atm.vignette)
		'grain':      json2.Any(atm.grain)
		'scanlines':  json2.Any(atm.scanlines)
		'mascot':     json2.Any(atm.mascot)
	})
	mut anim := jmap(appearance, 'anim').clone()
	anim['curveStyle'] = json2.Any(p.shell.curve_style)
	appearance['anim'] = json2.Any(anim)
	appearance['cozyChips'] = json2.Any(p.shell.cozy_chips)
}

// persist_shell_personality atomically sets `appearance.personality` in user
// shell.json, preserving every other key. Refuses to overwrite invalid JSON.
pub fn persist_shell_personality(id string) !string {
	return persist_shell_personality_mode(id, true)
}

// persist_shell_personality_mode writes `appearance.personality` (and, when
// !shell_only, `appearance.atmosphere.*`, `appearance.anim.curveStyle`, and
// `appearance.cozyChips`) atomically into user shell.json.
pub fn persist_shell_personality_mode(id string, shell_only bool) !string {
	norm := id.trim_space().to_lower()
	if !valid_appearance_personality(norm) {
		return error('unknown personality: ${id} (use ${appearance_personalities.join('|')})')
	}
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
	mut appearance := map[string]json2.Any{}
	if existing := doc['appearance'] {
		if existing is map[string]json2.Any {
			appearance = existing.as_map()
		}
	}
	if shell_only {
		if current := appearance['personality'] {
			if current is string && current.str() == norm {
				return path
			}
		}
		appearance['personality'] = json2.Any(norm)
	} else {
		apply_personality_shell_appearance(mut appearance, personality_profile(norm))
	}
	doc['appearance'] = json2.Any(appearance)
	write_file_atomic(path, json2.encode(doc, escape_unicode: true) + '\n')!
	return path
}

pub struct AppearancePersonalityOptions {
pub:
	action     string // get | set
	id         string
	shell_only bool
	dry_run    bool
	yes        bool
}

// appearance_personality_report implements `horneroctl appearance personality get|set`.
pub fn appearance_personality_report(opts AppearancePersonalityOptions) CommandResult {
	match opts.action {
		'get' {
			sel := resolve_shell_personality()
			if opts.dry_run {
				return ok_result('appearance personality get', 'would read appearance.personality from ${sel.path}',
					{
						'dry_run':     'true'
						'id':          sel.id
						'personality': sel.id
						'source':      sel.source
						'config':      sel.path
					})
			}
			return ok_result('appearance personality get', 'personality: ${sel.id} (${sel.source})',
				{
					'id':          sel.id
					'personality': sel.id
					'source':      sel.source
					'config':      sel.path
					'valid_ids':   appearance_personalities.join(',')
				})
		}
		'set' {
			norm := opts.id.trim_space().to_lower()
			if !valid_appearance_personality(norm) {
				return fail_result('appearance personality set', 'unknown personality: ${opts.id} (use ${appearance_personalities.join('|')}).\nExample: horneroctl appearance personality set cozy --dry-run')
			}
			if !opts.yes && !opts.dry_run {
				return fail_result('appearance personality set', 'refusing to change personality without --yes (preview with --dry-run).\nExample: horneroctl appearance personality set ${norm} --dry-run')
			}
			conf := shell_config_file(resolve_paths())
			profile := personality_profile(norm)
			if opts.dry_run {
				mut msg := 'would set appearance.personality=${norm} in ${conf}'
				if !opts.shell_only {
					msg += '\nwould propagate full-stack: atmosphere(${profile.shell.atmosphere.tone}), Hyprland(rounding=${profile.hyprland.rounding}, gaps=${profile.hyprland.gaps_in}/${profile.hyprland.gaps_out}, anim=${profile.hyprland.animation_profile}), GTK3/4 CSS, Hyprlock, Kitty(padding=${profile.kitty.window_padding_width})'
				}
				return ok_result('appearance personality set', msg, {
					'id':          norm
					'personality': norm
					'config':      conf
					'shell_only':  opts.shell_only.str()
					'dry_run':     'true'
				})
			}
			cur := resolve_shell_personality()
			path := persist_shell_personality_mode(norm, opts.shell_only) or {
				return fail_result('appearance personality set', err.msg())
			}
			mut propagated := []string{}
			if !opts.shell_only {
				rep := propagate_personality_full_stack(profile)
				propagated = rep.targets.clone()
			}
			unchanged := opts.shell_only && cur.source == 'shell' && cur.id == norm
			msg := if unchanged {
				'personality already ${norm} (no change)'
			} else if opts.shell_only {
				'personality set to ${norm} (${path}, shell-only)'
			} else {
				'personality set to ${norm} (${path}); propagated: ${propagated.join(', ')}'
			}
			mut data := {
				'id':          norm
				'personality': norm
				'config':      path
				'shell_only':  opts.shell_only.str()
			}
			if propagated.len > 0 {
				data['propagated'] = propagated.join(',')
			}
			if unchanged {
				data['unchanged'] = 'true'
			}
			return ok_result('appearance personality set', msg, data)
		}
		else {
			return fail_result('appearance personality', 'unknown action: ${opts.action}.\nRun: horneroctl appearance personality --help')
		}
	}
}
