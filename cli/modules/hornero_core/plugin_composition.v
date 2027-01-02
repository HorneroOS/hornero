module hornero_core

import os
import x.json2

pub const valid_composition_editions = ['desktop', 'studio', 'gaming', 'server', 'agents']

struct CompositionPolicyRule {
pub mut:
	default_enabled           bool = true
	requires_explicit_consent bool
	prompt_surface            string
	description               string
}

struct CompositionPluginItem {
pub mut:
	id                 string
	activation_policy  string
	hardware_predicate string
	mode_affinity      []string
	welcome_bundle     string
	notes              string
}

struct CompositionProfile {
pub mut:
	id                      string
	title                   string
	package_name            string
	compatible_editions     []string
	graphical               bool
	preinstalled_by_default bool
	inherits                []string
	highlights              []string
	entries                 []CompositionPluginItem
}

struct CompositionEditionRule {
pub mut:
	id                     string
	graphical              bool
	base_profile           string
	edition_profiles       []string
	optional_capabilities  []string
	forbidden_capabilities []string
}

struct ExtensionCompositionDoc {
pub mut:
	api_version         string
	kind                string
	schema_version      int
	activation_policies map[string]CompositionPolicyRule
	profiles            map[string]CompositionProfile
	editions            map[string]CompositionEditionRule
}

fn composition_unquote(raw string) string {
	s := raw.trim_space()
	if s.len >= 2 && ((s.starts_with('"') && s.ends_with('"'))
		|| (s.starts_with("'") && s.ends_with("'"))) {
		return s[1..s.len - 1]
	}
	return s
}

fn composition_strip_comment(line string) string {
	mut in_single := false
	mut in_double := false
	for i, b in line.bytes() {
		if b == `'` && !in_double {
			in_single = !in_single
		} else if b == `"` && !in_single {
			in_double = !in_double
		} else if b == `#` && !in_single && !in_double {
			return line[..i]
		}
	}
	return line
}

fn composition_inline_list(raw string) []string {
	trimmed := raw.trim_space()
	if !trimmed.starts_with('[') || !trimmed.ends_with(']') {
		return []
	}
	inner := trimmed[1..trimmed.len - 1].trim_space()
	if inner.len == 0 {
		return []
	}
	mut out := []string{}
	for part in inner.split(',') {
		v := composition_unquote(part)
		if v.len > 0 {
			out << v
		}
	}
	return out
}

fn composition_split_kv(line string) (string, string, bool) {
	idx := line.index(':') or { return '', '', false }
	key := line[..idx].trim_space()
	val := line[idx + 1..].trim_space()
	return key, val, true
}

fn parse_extension_composition_json(raw string) !ExtensionCompositionDoc {
	decoded := json2.decode[json2.Any](raw) or {
		return error('invalid composition JSON: ${err.msg()}')
	}
	if decoded !is map[string]json2.Any {
		return error('composition JSON must be an object')
	}
	root := decoded.as_map()
	mut doc := ExtensionCompositionDoc{
		api_version:    community_plugin_string(root['apiVersion'] or { json2.Any('') }) or { '' }
		kind:           community_plugin_string(root['kind'] or { json2.Any('') }) or { '' }
		schema_version: if 'schemaVersion' in root { root['schemaVersion'].int() } else { 0 }
	}
	if 'activationPolicies' in root && root['activationPolicies'] is map[string]json2.Any {
		for k, v in root['activationPolicies'].as_map() {
			if v !is map[string]json2.Any {
				continue
			}
			m := v.as_map()
			doc.activation_policies[k] = CompositionPolicyRule{
				default_enabled:           if 'defaultEnabled' in m && m['defaultEnabled'] is bool {
					m['defaultEnabled'] as bool
				} else {
					true
				}
				requires_explicit_consent: if 'requiresExplicitConsent' in m
					&& m['requiresExplicitConsent'] is bool {
					m['requiresExplicitConsent'] as bool
				} else {
					false
				}
				prompt_surface:            community_plugin_string(m['promptSurface'] or {
					json2.Any('')
				}) or { '' }
				description:               community_plugin_string(m['description'] or {
					json2.Any('')
				}) or { '' }
			}
		}
	}
	if 'profiles' in root && root['profiles'] is map[string]json2.Any {
		for k, v in root['profiles'].as_map() {
			if v !is map[string]json2.Any {
				continue
			}
			m := v.as_map()
			mut entries := []CompositionPluginItem{}
			if 'entries' in m && m['entries'] is []json2.Any {
				for item in m['entries'].as_array() {
					if item !is map[string]json2.Any {
						continue
					}
					em := item.as_map()
					entries << CompositionPluginItem{
						id:                 community_plugin_string(em['id'] or { json2.Any('') }) or {
							''
						}
						activation_policy:  community_plugin_string(em['activationPolicy'] or {
							json2.Any('')
						}) or { '' }
						hardware_predicate: community_plugin_string(em['hardwarePredicate'] or {
							json2.Any('')
						}) or { '' }
						mode_affinity:      composition_json_string_array(em['modeAffinity'] or {
							json2.Any([]json2.Any{})
						})
						welcome_bundle:     community_plugin_string(em['welcomeBundle'] or {
							json2.Any('')
						}) or { '' }
						notes:              community_plugin_string(em['notes'] or {
							json2.Any('')
						}) or { '' }
					}
				}
			}
			doc.profiles[k] = CompositionProfile{
				id:                      k
				title:                   community_plugin_string(m['title'] or { json2.Any('') }) or {
					''
				}
				package_name:            community_plugin_string(m['packageName'] or {
					json2.Any('')
				}) or { '' }
				compatible_editions:     composition_json_string_array(m['compatibleEditions'] or {
					json2.Any([]json2.Any{})
				})
				graphical:               if 'graphical' in m && m['graphical'] is bool {
					m['graphical'] as bool
				} else {
					false
				}
				preinstalled_by_default: if 'preinstalledByDefault' in m
					&& m['preinstalledByDefault'] is bool {
					m['preinstalledByDefault'] as bool
				} else {
					false
				}
				inherits:                composition_json_string_array(m['inherits'] or {
					json2.Any([]json2.Any{})
				})
				highlights:              composition_json_string_array(m['highlights'] or {
					json2.Any([]json2.Any{})
				})
				entries:                 entries
			}
		}
	}
	if 'editions' in root && root['editions'] is map[string]json2.Any {
		for k, v in root['editions'].as_map() {
			if v !is map[string]json2.Any {
				continue
			}
			m := v.as_map()
			doc.editions[k] = CompositionEditionRule{
				id:                     k
				graphical:              if 'graphical' in m && m['graphical'] is bool {
					m['graphical'] as bool
				} else {
					false
				}
				base_profile:           community_plugin_string(m['baseProfile'] or {
					json2.Any('')
				}) or { '' }
				edition_profiles:       composition_json_string_array(m['editionProfiles'] or {
					json2.Any([]json2.Any{})
				})
				optional_capabilities:  composition_json_string_array(m['optionalCapabilities'] or {
					json2.Any([]json2.Any{})
				})
				forbidden_capabilities: composition_json_string_array(m['forbiddenCapabilities'] or {
					json2.Any([]json2.Any{})
				})
			}
		}
	}
	return doc
}

fn composition_json_string_array(val json2.Any) []string {
	if val !is []json2.Any {
		return []
	}
	mut out := []string{}
	for item in val.as_array() {
		if item is string {
			out << item.str()
		}
	}
	return out
}

fn flush_composition_entry(mut doc ExtensionCompositionDoc, prof string, in_entry bool, entry CompositionPluginItem) (bool, CompositionPluginItem) {
	if in_entry && prof.len > 0 && prof in doc.profiles && entry.id.len > 0 {
		mut p := doc.profiles[prof]
		p.entries << entry
		doc.profiles[prof] = p
	}
	return false, CompositionPluginItem{}
}

fn parse_extension_composition_yaml(raw string) !ExtensionCompositionDoc {
	mut doc := ExtensionCompositionDoc{}
	mut section := ''
	mut current_policy := ''
	mut current_profile := ''
	mut current_edition := ''
	mut list_field := ''
	mut in_entry := false
	mut entry := CompositionPluginItem{}

	for raw_line in raw.split_into_lines() {
		cleaned := composition_strip_comment(raw_line)
		trimmed := cleaned.trim_space()
		if trimmed.len == 0 {
			continue
		}
		indent := cleaned.len - cleaned.trim_left(' ').len
		if indent == 0 {
			in_entry, entry = flush_composition_entry(mut doc, current_profile, in_entry,
				entry)
			current_policy = ''
			current_profile = ''
			current_edition = ''
			list_field = ''
			k, v, ok := composition_split_kv(trimmed)
			if !ok {
				continue
			}
			section = k
			match k {
				'apiVersion' { doc.api_version = composition_unquote(v) }
				'kind' { doc.kind = composition_unquote(v) }
				'schemaVersion' { doc.schema_version = v.int() }
				else {}
			}
			continue
		}
		if section == 'activationPolicies' {
			if indent == 2 {
				k, _, ok := composition_split_kv(trimmed)
				if ok {
					current_policy = k
					doc.activation_policies[k] = CompositionPolicyRule{}
				}
			} else if indent >= 4 && current_policy.len > 0 {
				k, v, ok := composition_split_kv(trimmed)
				if !ok {
					continue
				}
				mut rule := doc.activation_policies[current_policy]
				match k {
					'defaultEnabled' { rule.default_enabled = v == 'true' }
					'requiresExplicitConsent' { rule.requires_explicit_consent = v == 'true' }
					'promptSurface' { rule.prompt_surface = composition_unquote(v) }
					'description' { rule.description = composition_unquote(v) }
					else {}
				}
				doc.activation_policies[current_policy] = rule
			}
			continue
		}
		if section == 'profiles' {
			if indent == 2 {
				in_entry, entry = flush_composition_entry(mut doc, current_profile, in_entry,
					entry)
				list_field = ''
				k, _, ok := composition_split_kv(trimmed)
				if ok {
					current_profile = k
					doc.profiles[k] = CompositionProfile{
						id: k
					}
				}
				continue
			}
			if current_profile.len == 0 {
				continue
			}
			mut prof := doc.profiles[current_profile]
			if indent == 4 {
				in_entry, entry = flush_composition_entry(mut doc, current_profile, in_entry,
					entry)
				list_field = ''
				k, v, ok := composition_split_kv(trimmed)
				if !ok {
					continue
				}
				match k {
					'title' {
						prof.title = composition_unquote(v)
					}
					'packageName' {
						u := composition_unquote(v)
						prof.package_name = if u == 'null' { '' } else { u }
					}
					'compatibleEditions' {
						if v.starts_with('[') {
							prof.compatible_editions = composition_inline_list(v)
						} else if v.len == 0 {
							list_field = 'compatibleEditions'
						}
					}
					'graphical' {
						prof.graphical = v == 'true'
					}
					'preinstalledByDefault' {
						prof.preinstalled_by_default = v == 'true'
					}
					'inherits' {
						if v.starts_with('[') {
							prof.inherits = composition_inline_list(v)
						} else if v.len == 0 {
							list_field = 'inherits'
						}
					}
					'highlights' {
						if v.starts_with('[') {
							prof.highlights = composition_inline_list(v)
						} else if v.len == 0 {
							list_field = 'highlights'
						}
					}
					'entries' {
						list_field = 'entries'
					}
					else {}
				}
				doc.profiles[current_profile] = prof
				continue
			}
			if indent >= 6 {
				if list_field == 'entries' {
					if trimmed.starts_with('- ') {
						in_entry, entry = flush_composition_entry(mut doc, current_profile,
							in_entry, entry)
						in_entry = true
						after := trimmed[2..].trim_space()
						k, v, ok := composition_split_kv(after)
						if ok && k == 'id' {
							entry.id = composition_unquote(v)
						}
					} else if in_entry {
						k, v, ok := composition_split_kv(trimmed)
						if ok {
							match k {
								'id' { entry.id = composition_unquote(v) }
								'activationPolicy' {
									entry.activation_policy = composition_unquote(v)
								}
								'hardwarePredicate' {
									entry.hardware_predicate = composition_unquote(v)
								}
								'modeAffinity' { entry.mode_affinity = composition_inline_list(v) }
								'welcomeBundle' { entry.welcome_bundle = composition_unquote(v) }
								'notes' { entry.notes = composition_unquote(v) }
								else {}
							}
						}
					}
				} else if trimmed.starts_with('- ') {
					item := composition_unquote(trimmed[2..])
					match list_field {
						'compatibleEditions' { prof.compatible_editions << item }
						'inherits' { prof.inherits << item }
						'highlights' { prof.highlights << item }
						else {}
					}
					doc.profiles[current_profile] = prof
				}
			}
			continue
		}
		if section == 'editions' {
			if indent == 2 {
				list_field = ''
				k, _, ok := composition_split_kv(trimmed)
				if ok {
					current_edition = k
					doc.editions[k] = CompositionEditionRule{
						id: k
					}
				}
				continue
			}
			if current_edition.len == 0 {
				continue
			}
			mut ed := doc.editions[current_edition]
			if indent == 4 {
				list_field = ''
				k, v, ok := composition_split_kv(trimmed)
				if !ok {
					continue
				}
				match k {
					'graphical' {
						ed.graphical = v == 'true'
					}
					'baseProfile' {
						u := composition_unquote(v)
						ed.base_profile = if u == 'null' { '' } else { u }
					}
					'editionProfiles' {
						if v.starts_with('[') {
							ed.edition_profiles = composition_inline_list(v)
						} else if v.len == 0 {
							list_field = 'editionProfiles'
						}
					}
					'optionalCapabilities' {
						if v.starts_with('[') {
							ed.optional_capabilities = composition_inline_list(v)
						} else if v.len == 0 {
							list_field = 'optionalCapabilities'
						}
					}
					'forbiddenCapabilities' {
						if v.starts_with('[') {
							ed.forbidden_capabilities = composition_inline_list(v)
						} else if v.len == 0 {
							list_field = 'forbiddenCapabilities'
						}
					}
					else {}
				}
				doc.editions[current_edition] = ed
			} else if indent >= 6 && trimmed.starts_with('- ') {
				item := composition_unquote(trimmed[2..])
				match list_field {
					'editionProfiles' { ed.edition_profiles << item }
					'optionalCapabilities' { ed.optional_capabilities << item }
					'forbiddenCapabilities' { ed.forbidden_capabilities << item }
					else {}
				}
				doc.editions[current_edition] = ed
			}
		}
	}
	in_entry, entry = flush_composition_entry(mut doc, current_profile, in_entry, entry)
	return doc
}

fn load_extension_composition() !(ExtensionCompositionDoc, string) {
	mut candidates := system_plugins_composition_paths()
	if os.getenv('HORNERO_PLUGINS_COMPOSITION_FILE').len == 0 {
		local_yaml := os.join_path('editions', 'extensions-composition.yaml')
		if local_yaml !in candidates {
			candidates << local_yaml
		}
	}
	mut chosen := ''
	for cand in candidates {
		if os.is_link(cand) || community_plugin_symlink_component(cand).len > 0 {
			continue
		}
		if os.is_file(cand) {
			chosen = cand
			break
		}
	}
	if chosen.len == 0 {
		return error('no extension composition manifest found; expected /usr/share/hornero/plugins/composition.v1.json or editions/extensions-composition.yaml')
	}
	raw := os.read_file(chosen) or {
		return error('cannot read extension composition manifest ${chosen}: ${err.msg()}')
	}
	doc := if raw.trim_space().starts_with('{') {
		parse_extension_composition_json(raw)!
	} else {
		parse_extension_composition_yaml(raw)!
	}
	if doc.api_version != 'hornero.os/v1' || doc.kind != 'ExtensionComposition'
		|| doc.schema_version != 1 {
		return error('extension composition manifest ${chosen} has unsupported apiVersion/kind/schemaVersion')
	}
	for pname, rule in doc.activation_policies {
		if rule.default_enabled || !rule.requires_explicit_consent {
			return error('extension composition policy ${pname} violates explicit-consent invariant')
		}
	}
	return doc, chosen
}

fn detect_installed_edition_for_composition() (string, string) {
	path := system_profile_file()
	if os.is_file(path) && !os.is_link(path) {
		raw := os.read_file(path) or { '' }
		decoded := json2.decode[json2.Any](raw) or { json2.Any('') }
		if decoded is map[string]json2.Any {
			root := decoded.as_map()
			if 'edition' in root && root['edition'] is map[string]json2.Any {
				ed := system_profile_string(root['edition'].as_map(), 'edition')
				if ed in valid_composition_editions {
					return ed, 'system-profile'
				}
			}
		}
	}
	return 'desktop', 'default'
}

// is_headless_edition reports whether an edition id is headless (no GUI shell).
pub fn is_headless_edition(edition string) bool {
	return edition in ['server', 'agents']
}

// community_plugin_check_edition_policy rejects GUI plugin install/enable on
// headless editions (server/agents) per editions/extensions-composition.yaml
// forbiddenCapabilities.
fn community_plugin_check_edition_policy(cmd string, plugin_ref string) ?CommandResult {
	edition, source := detect_installed_edition_for_composition()
	if source != 'system-profile' {
		return none
	}
	mut is_headless := is_headless_edition(edition)
	mut forbidden := []string{}
	if doc, _ := load_extension_composition() {
		if ed := doc.editions[edition] {
			is_headless = !ed.graphical
			forbidden = ed.forbidden_capabilities.clone()
		}
	}
	if !is_headless {
		return none
	}
	if forbidden.len == 0 {
		forbidden = ['base-graphical', 'quickshell', 'hornero-shell']
	}
	target := if plugin_ref.len > 0 { ' "${plugin_ref}"' } else { '' }
	return plugin_fail(cmd, 'headless-edition-forbidden', 'refusing to ${cmd} GUI plugin${target} on headless edition "${edition}": graphical shell extensions are disallowed by forbiddenCapabilities (${forbidden.join(', ')})')
}

pub fn community_plugin_composition_report(edition_override string) CommandResult {
	mut edition := edition_override.trim_space()
	mut edition_source := 'flag'
	if edition.len > 0 {
		if edition !in valid_composition_editions {
			return plugin_fail('plugin composition', 'invalid-edition', 'unknown edition: ${edition}. Valid editions: ${valid_composition_editions.join(', ')}')
		}
	} else {
		edition, edition_source = detect_installed_edition_for_composition()
	}
	doc, source_path := load_extension_composition() or {
		return plugin_fail('plugin composition', 'composition-unavailable', err.msg())
	}
	ed := doc.editions[edition] or {
		return plugin_fail('plugin composition', 'composition-invalid', 'edition ${edition} is missing from composition manifest')
	}
	discovered := community_plugin_list_entries()
	mut by_id := map[string]CommunityPluginListEntry{}
	for item in discovered {
		by_id[item.id] = item
	}

	mut profile_names := []string{}
	mut optional_map := map[string]bool{}
	if ed.graphical {
		if ed.base_profile.len > 0 {
			profile_names << ed.base_profile
		}
		for p in ed.edition_profiles {
			if p !in profile_names {
				profile_names << p
			}
		}
		for p in ed.optional_capabilities {
			if p !in profile_names {
				profile_names << p
			}
			optional_map[p] = true
		}
	}

	mut profile_rows := []json2.Any{}
	mut plugin_rows := []json2.Any{}
	mut summary_lines := []string{}
	for pname in profile_names {
		prof := doc.profiles[pname] or { continue }
		is_opt := optional_map[pname]
		mut highlight_json := []json2.Any{}
		for h in prof.highlights {
			highlight_json << json2.Any(h)
		}
		profile_rows << json2.Any({
			'id':                      json2.Any(prof.id)
			'title':                   json2.Any(prof.title)
			'package_name':            json2.Any(prof.package_name)
			'graphical':               json2.Any(prof.graphical)
			'preinstalled_by_default': json2.Any(prof.preinstalled_by_default)
			'optional_capability':     json2.Any(is_opt)
			'highlights':              json2.Any(highlight_json)
			'entry_count':             json2.Any(prof.entries.len)
		})
		summary_lines << '  ${prof.id} (${prof.entries.len} plugin(s)${if is_opt {
			', optional'
		} else {
			''
		}})'
		for item in prof.entries {
			mut affinities := []json2.Any{}
			for m in item.mode_affinity {
				affinities << json2.Any(m)
			}
			has_live := item.id in by_id
			live := by_id[item.id]
			plugin_rows << json2.Any({
				'id':                  json2.Any(item.id)
				'profile':             json2.Any(prof.id)
				'optional_capability': json2.Any(is_opt)
				'activation_policy':   json2.Any(item.activation_policy)
				'hardware_predicate':  json2.Any(item.hardware_predicate)
				'mode_affinity':       json2.Any(affinities)
				'welcome_bundle':      json2.Any(item.welcome_bundle)
				'installed':           json2.Any(if has_live { live.installed } else { false })
				'enabled':             json2.Any(if has_live { live.enabled } else { false })
				'authorized':          json2.Any(if has_live { live.authorized } else { false })
				'user_decision':       json2.Any(if has_live { live.user_decision } else { 'unset' })
				'scope':               json2.Any(if has_live { live.scope } else { '' })
				'path':                json2.Any(if has_live { live.path } else { '' })
				'provenance':          json2.Any(if has_live { live.provenance } else { '' })
				'reauth_required':     json2.Any(if has_live { live.reauth_required } else { false })
			})
		}
	}

	mut ed_profiles_json := []json2.Any{}
	for p in ed.edition_profiles {
		ed_profiles_json << json2.Any(p)
	}
	mut opt_caps_json := []json2.Any{}
	for p in ed.optional_capabilities {
		opt_caps_json << json2.Any(p)
	}
	msg := if ed.graphical {
		'Extension composition for edition ${edition} (${edition_source}): ${plugin_rows.len} plugin(s) across ${profile_rows.len} profile(s):\n${summary_lines.join('\n')}'
	} else {
		'Extension composition for headless edition ${edition} (${edition_source}): 0 GUI extensions'
	}
	return ok_result('plugin composition', msg, {
		'edition':               edition
		'edition_source':        edition_source
		'graphical':             ed.graphical.str()
		'base_profile':          ed.base_profile
		'edition_profiles':      json2.encode(ed_profiles_json, escape_unicode: true)
		'optional_capabilities': json2.encode(opt_caps_json, escape_unicode: true)
		'profiles':              json2.encode(profile_rows, escape_unicode: true)
		'plugins':               json2.encode(plugin_rows, escape_unicode: true)
		'source':                source_path
	})
}
