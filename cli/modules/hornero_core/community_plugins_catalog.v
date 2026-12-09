module hornero_core

import crypto.sha256
import os
import time
import x.json2

// --- Official catalogue (HorneroOS/plugins marketplace) ---------------
// The catalogue repo carries one directory per official plugin plus a
// generated catalog.json (payload SHA-256 + pinned revision). Catalog
// installs verify the hash before the shell validator runs, then
// publish through the same receipt path as direct installs.

pub const plugin_catalog_source = 'https://github.com/HorneroOS/plugins.git'

pub struct PluginCatalogEntry {
pub:
	id             string
	name           string
	version        string
	description    string
	author         string
	license        string
	placement      string
	category       string
	trust          string
	path           string
	sha256         string
	homepage       string
	generated_from string
	capabilities   json2.Any
	// Store fields (HorneroOS/plugins gen_catalog.py): marketplace
	// metadata, catalogue screenshots with SHA-256, and bilingual
	// permission lines. Passed through as data; never executed.
	marketplace json2.Any
	screenshots json2.Any
	permissions json2.Any
	plugin_kit  int
}

pub fn plugin_catalog_entries(catalog_json string) []PluginCatalogEntry {
	decoded := json2.decode[json2.Any](catalog_json) or { return [] }
	if decoded !is map[string]json2.Any {
		return []
	}
	root := decoded.as_map()
	generated_from := if 'generatedFrom' in root && root['generatedFrom'] is string {
		root['generatedFrom'].str()
	} else {
		''
	}
	if !('plugins' in root) || root['plugins'] !is []json2.Any {
		return []
	}
	mut entries := []PluginCatalogEntry{}
	for item in root['plugins'].as_array() {
		if item !is map[string]json2.Any {
			continue
		}
		m := item as map[string]json2.Any
		get := fn [m] (k string) string {
			if k in m && m[k] is string {
				return m[k].str()
			}
			return ''
		}
		entries << PluginCatalogEntry{
			id:             get('id')
			name:           get('name')
			version:        get('version')
			description:    get('description')
			author:         get('author')
			license:        get('license')
			placement:      get('placement')
			category:       get('category')
			trust:          get('trust')
			path:           get('path')
			sha256:         get('sha256')
			homepage:       get('homepage')
			generated_from: generated_from
			capabilities:   if 'capabilities' in m && m['capabilities'] is map[string]json2.Any {
				m['capabilities']
			} else {
				json2.Any(map[string]json2.Any{})
			}
			marketplace:    if 'marketplace' in m && m['marketplace'] is map[string]json2.Any {
				m['marketplace']
			} else {
				json2.Any(map[string]json2.Any{})
			}
			screenshots:    plugin_catalog_array_field(m, 'screenshots')
			permissions:    plugin_catalog_array_field(m, 'permissions')
			plugin_kit:     if 'pluginKit' in m { m['pluginKit'].int() } else { 3 }
		}
	}
	return entries
}

// PluginCatalogInstallState is what the catalogue row needs to know
// about a local install of the same id.
struct PluginCatalogInstallState {
	installed_version string
	enabled           bool
	update_available  bool
	source            string
	user_decision     string
	scope             string
	reauth_required   bool
}

fn plugin_catalog_entry_json(entry PluginCatalogEntry, state string, rollback_available bool) json2.Any {
	return plugin_catalog_row_json(entry, state, rollback_available, PluginCatalogInstallState{},
		[]json2.Any{})
}

fn plugin_catalog_row_json(entry PluginCatalogEntry, state string, rollback_available bool, local PluginCatalogInstallState, screenshot_files []json2.Any) json2.Any {
	return json2.Any({
		'id':                 json2.Any(entry.id)
		'name':               json2.Any(entry.name)
		'version':            json2.Any(entry.version)
		'description':        json2.Any(entry.description)
		'author':             json2.Any(entry.author)
		'license':            json2.Any(entry.license)
		'homepage':           json2.Any(entry.homepage)
		'placement':          json2.Any(entry.placement)
		'category':           json2.Any(entry.category)
		'trust':              json2.Any(entry.trust)
		'sha256':             json2.Any(entry.sha256)
		'generatedFrom':      json2.Any(entry.generated_from)
		'capabilities':       entry.capabilities
		'state':              json2.Any(state)
		'rollback_available': json2.Any(rollback_available)
		'marketplace':        entry.marketplace
		'screenshots':        entry.screenshots
		'screenshot_files':   json2.Any(screenshot_files)
		'permissions':        entry.permissions
		'pluginKit':          json2.Any(entry.plugin_kit)
		'signer':             json2.Any('HorneroOS/plugins (official catalogue)')
		'installed_version':  json2.Any(local.installed_version)
		'enabled':            json2.Any(local.enabled)
		'update_available':   json2.Any(local.update_available)
		'installed_source':   json2.Any(local.source)
		'local':              json2.Any({
			'installed_version': json2.Any(local.installed_version)
			'enabled':           json2.Any(local.enabled)
			'update_available':  json2.Any(local.update_available)
			'source':            json2.Any(local.source)
			'user_decision':     json2.Any(local.user_decision)
			'scope':             json2.Any(local.scope)
			'reauth_required':   json2.Any(local.reauth_required)
		})
	})
}

// plugin_catalog_array_field returns m[key] when it is a JSON array and
// an empty array otherwise (no smart cast: the array sum-type variant
// trips the C backend when cast inside an if-expression).
fn plugin_catalog_array_field(m map[string]json2.Any, key string) json2.Any {
	value := m[key] or { return json2.Any([]json2.Any{}) }
	listed := value is []json2.Any
	if !listed {
		return json2.Any([]json2.Any{})
	}
	return json2.Any(value.as_array())
}

const plugin_screenshot_max_bytes = 4 * 1024 * 1024

fn plugin_screenshot_path_safe(path string) bool {
	if !path.starts_with('docs/screenshots/') || path.contains('..') || path.contains('//')
		|| path.contains('\\') {
		return false
	}
	lower := path.to_lower()
	if !(lower.ends_with('.png') || lower.ends_with('.jpg') || lower.ends_with('.jpeg')
		|| lower.ends_with('.webp')) {
		return false
	}
	for c in path.bytes() {
		if !(c.is_alnum() || c in [`/`, `.`, `-`, `_`]) {
			return false
		}
	}
	return true
}

// plugin_catalog_cache_screenshots copies the catalogue screenshots of
// one entry out of the staged catalogue into the user cache, keyed by
// content hash, after checking path, size and SHA-256. The pane shows
// these local files; it never fetches images itself. Anything that
// fails a check is skipped, never cached.
fn plugin_catalog_cache_screenshots(stage string, entry PluginCatalogEntry) []json2.Any {
	mut out := []json2.Any{}
	shots := entry.screenshots
	listed := shots is []json2.Any
	if !listed {
		return out
	}
	cache := os.join_path(resolve_paths().cache_dir, 'hornero', 'plugins', 'catalog-screenshots')
	for item in shots.as_array() {
		if item !is map[string]json2.Any {
			continue
		}
		shot := item.as_map()
		path := (shot['path'] or { json2.Any('') }).str()
		want := (shot['sha256'] or { json2.Any('') }).str()
		alt := (shot['alt'] or { json2.Any('') }).str()
		if !plugin_screenshot_path_safe(path) || want.len != 64 || !community_plugin_lower_hex(want) {
			continue
		}
		ext := os.file_ext(path).to_lower()
		mut source := os.join_path(stage, path)
		if !os.is_file(source) {
			bundled_shot := os.join_path(stage, 'screenshots', '${want}${ext}')
			if os.is_file(bundled_shot) {
				source = bundled_shot
			}
		}
		if os.is_link(source) || !os.is_file(source) || os.file_size(source) > plugin_screenshot_max_bytes {
			continue
		}
		bytes := os.read_bytes(source) or { continue }
		if sha256.sum(bytes).hex() != want {
			continue
		}
		target := os.join_path(cache, '${want}${ext}')
		if !os.is_file(target) || os.is_link(target) {
			os.mkdir_all(cache) or { continue }
			tmp := '${target}.tmp-${os.getpid()}'
			os.write_file_array(tmp, bytes) or { continue }
			os.rename(tmp, target) or {
				os.rm(tmp) or {}
				continue
			}
		}
		out << json2.Any({
			'file':   json2.Any(target)
			'alt':    json2.Any(alt)
			'sha256': json2.Any(want)
		})
	}
	return out
}

fn community_plugin_lower_hex(value string) bool {
	for c in value.bytes() {
		if !((c >= `0` && c <= `9`) || (c >= `a` && c <= `f`)) {
			return false
		}
	}
	return true
}

// Same framing as HorneroOS/plugins scripts/gen_catalog.py:
// for each name in sorted(manifest.json + files): name NUL bytes NUL.
pub fn plugin_payload_sha256(plugin_dir string, manifest map[string]json2.Any) string {
	mut names := ['manifest.json']
	if 'files' in manifest && manifest['files'] is []json2.Any {
		for f in manifest['files'].as_array() {
			if f is string && f.str() !in names {
				names << f.str()
			}
		}
	}
	names.sort()
	mut acc := ''
	for name in names {
		acc += name + '\0' + (os.read_file(os.join_path(plugin_dir, name)) or { '' }) + '\0'
	}
	return sha256.hexhash(acc)
}

fn community_plugin_clone_catalog(expected_revision string) !(string, string) {
	if expected_revision.len > 0 && !community_plugin_valid_revision(expected_revision) {
		return error('catalogue revision must be a full Git commit hash')
	}
	expected := expected_revision.to_lower()
	git := if os.getenv('HORNERO_GIT_BIN').len > 0 {
		os.getenv('HORNERO_GIT_BIN')
	} else {
		find_on_path('git')
	}
	env := find_on_path('env')
	if git.len == 0 || env.len == 0 {
		return error('git and env are required to read the plugin catalogue')
	}
	source := os.getenv('HORNERO_PLUGINS_CATALOG_URL')
	stage := os.join_path(os.temp_dir(), 'hornero-catalog-${os.getpid()}-${time.now().unix_milli()}')
	if source.len > 0 && os.is_dir(source) {
		copy_dir(source, stage)!
		return stage, 'local'
	}
	url := if source.len > 0 { source } else { plugin_catalog_source }
	if !community_plugin_safe_source(url) {
		return error('catalogue source must be an HTTPS Git URL')
	}
	clone := community_plugin_run_catalog_git(git, env, [
		'-c',
		'core.hooksPath=/dev/null',
		'-c',
		'credential.helper=',
		'-c',
		'protocol.allow=never',
		'-c',
		'protocol.https.allow=always',
		'clone',
		'--depth',
		'1',
		'--no-tags',
		'--',
		url,
		stage,
	], 120)
	if !clone.ok {
		os.rmdir_all(stage) or {}
		return error('git clone of the catalogue failed: ${clone.output}')
	}
	if expected_revision.len > 0 {
		fetch := community_plugin_run_catalog_git(git, env, [
			'-C',
			stage,
			'-c',
			'core.hooksPath=/dev/null',
			'-c',
			'credential.helper=',
			'-c',
			'protocol.allow=never',
			'-c',
			'protocol.https.allow=always',
			'fetch',
			'--depth=1',
			'--no-tags',
			'--no-recurse-submodules',
			'origin',
			expected,
		], 120)
		if !fetch.ok {
			os.rmdir_all(stage) or {}
			return error('cannot fetch the requested catalogue revision ${expected_revision}: ${fetch.output}; refusing to install different catalogue content')
		}
		checkout := community_plugin_run_catalog_git(git, env, [
			'-C',
			stage,
			'-c',
			'core.hooksPath=/dev/null',
			'checkout',
			'--detach',
			expected,
		], 30)
		if !checkout.ok {
			os.rmdir_all(stage) or {}
			return error('cannot check out the requested catalogue revision ${expected_revision}: ${checkout.output}; refusing to install different catalogue content')
		}
	}
	rev := community_plugin_run_catalog_git(git, env, [
		'-C',
		stage,
		'rev-parse',
		'--verify',
		'HEAD^{commit}',
	], 10)
	revision := rev.output.trim_space()
	if !rev.ok || !community_plugin_valid_revision(revision) {
		os.rmdir_all(stage) or {}
		return error('cannot pin a catalogue revision; refusing unpinned data')
	}
	if expected.len > 0 && revision.to_lower() != expected {
		os.rmdir_all(stage) or {}
		return error('checked out catalogue revision ${revision}, expected ${expected_revision}; refusing to use different catalogue content')
	}
	return stage, revision
}

fn community_plugin_run_catalog_git(git string, env string, args []string, timeout int) ExecReport {
	mut command_args := []string{}
	for name in ['GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'GIT_OBJECT_DIRECTORY',
		'GIT_ALTERNATE_OBJECT_DIRECTORIES', 'GIT_COMMON_DIR', 'GIT_NAMESPACE', 'GIT_SHALLOW_FILE',
		'GIT_QUARANTINE_PATH', 'GIT_CONFIG', 'GIT_CONFIG_COUNT', 'GIT_CONFIG_PARAMETERS',
		'GIT_CONFIG_SYSTEM', 'GIT_CONFIG_KEY_0', 'GIT_CONFIG_VALUE_0', 'GIT_EXEC_PATH',
		'GIT_TEMPLATE_DIR', 'GIT_CEILING_DIRECTORIES', 'GIT_DISCOVERY_ACROSS_FILESYSTEM'] {
		command_args << '-u'
		command_args << name
	}
	command_args << [
		'GIT_TERMINAL_PROMPT=0',
		'GIT_CONFIG_NOSYSTEM=1',
		'GIT_CONFIG_GLOBAL=/dev/null',
	]
	command_args << git
	command_args << args
	return run_exec(ExecSpec{
		prog:        env
		args:        command_args
		timeout_sec: timeout
	})
}

fn copy_dir(src string, dst string) ! {
	os.mkdir_all(dst)!
	for entry in os.ls(src)! {
		if entry == '.git' {
			continue
		}
		s := os.join_path(src, entry)
		d := os.join_path(dst, entry)
		if os.is_dir(s) {
			copy_dir(s, d)!
		} else if os.is_file(s) {
			os.cp(s, d)!
		}
	}
}

pub fn community_plugin_catalog_report() CommandResult {
	return community_plugin_catalog_report_with_options(CommunityPluginOptions{})
}

pub fn community_plugin_catalog_report_with_options(opts CommunityPluginOptions) CommandResult {
	url_override := os.getenv('HORNERO_PLUGINS_CATALOG_URL')
	force_offline := opts.offline || os.getenv('HORNERO_PLUGINS_OFFLINE') == '1'
	mut stage := ''
	mut revision := ''
	mut catalog_source := plugin_catalog_source
	mut offline_bundled := false
	mut cleanup_stage := false
	if url_override.len == 0 {
		if bundled := find_bundled_catalog() {
			if bundled.signature_error.len > 0 {
				return plugin_fail('plugin catalog', 'catalogue-invalid', bundled.signature_error)
			}
			if bundled.signature_verified {
				stage = bundled.root
				revision = bundled.revision
				catalog_source = 'bundled://${bundled.catalog_path}'
				offline_bundled = true
			} else if force_offline {
				return plugin_fail('plugin catalog', 'catalogue-invalid', 'bundled catalog.json is unsigned (missing catalog.json.minisig and trusted catalog public key)')
			}
		} else if force_offline {
			return plugin_fail('plugin catalog', 'catalogue-unavailable', 'no local bundled plugin catalog found under system plugin directories')
		}
	}
	if stage.len == 0 {
		if force_offline && (url_override.len == 0 || !os.is_dir(url_override)) {
			return plugin_fail('plugin catalog', 'catalogue-unavailable', 'offline mode requested and no local bundled or directory catalog exists')
		}
		cloned_stage, cloned_rev := community_plugin_clone_catalog('') or {
			return plugin_fail('plugin catalog', 'catalogue-unavailable', err.msg())
		}
		stage = cloned_stage
		revision = cloned_rev
		cleanup_stage = true
	}
	defer {
		if cleanup_stage && stage.len > 0 {
			os.rmdir_all(stage) or {}
		}
	}
	raw := os.read_file(os.join_path(stage, 'catalog.json')) or {
		return plugin_fail('plugin catalog', 'catalogue-invalid', 'catalogue has no catalog.json')
	}
	entries := plugin_catalog_entries(raw)
	root, receipts := community_plugin_roots()
	sys_plugins := discover_system_plugins()
	mut lines := []string{}
	mut rows := []json2.Any{}
	for e in entries {
		receipt := os.join_path(receipts, '${e.id}.json')
		has_receipt := os.is_file(receipt) && !os.is_link(receipt)
		has_sys := e.id in sys_plugins
		user_payload := os.join_path(root, e.id)
		has_user_payload := os.is_dir(user_payload) && !os.is_link(user_payload)
		mut state := if has_receipt || has_sys { 'installed' } else { 'available' }
		mut rollback_available := false
		mut local := PluginCatalogInstallState{}
		if has_receipt {
			raw_receipt := os.read_file(receipt) or { '' }
			record := json2.decode[CommunityPluginReceipt](raw_receipt) or {
				CommunityPluginReceipt{}
			}
			decision := community_plugin_effective_decision(record)
			if has_user_payload || !has_sys {
				eff_scope := if has_user_payload {
					'user'
				} else {
					community_plugin_effective_scope(record)
				}
				if decision == 'removed' || (!has_user_payload && eff_scope == 'system') {
					state = 'available'
					local = PluginCatalogInstallState{
						installed_version: ''
						enabled:           false
						update_available:  false
						source:            record.source
						user_decision:     decision
						scope:             eff_scope
						reauth_required:   false
					}
				} else if has_user_payload {
					rollback_available = community_plugin_rollback_available(record, e.id,
						user_payload)
					trust := community_plugin_trust_state(record, user_payload)
					caps := community_plugin_declared_capabilities(record, user_payload)
					mut baseline_caps := record.catalog_capabilities
					if record.authorized_capabilities is map[string]json2.Any {
						baseline_caps = record.authorized_capabilities
					}
					has_user_baseline := record.schema_version >= 2
						|| baseline_caps is map[string]json2.Any
					reauth_required := decision == 'enabled' && has_user_baseline
						&& community_plugin_capabilities_escalated(baseline_caps, caps)
					auth_sha := community_plugin_effective_authorized_sha256(record)
					cur_sha := community_plugin_payload_hash(user_payload)
					authorized := record.enabled && decision == 'enabled' && !reauth_required
						&& trust in ['official', 'trusted', 'signed'] && auth_sha.len > 0
						&& (auth_sha == cur_sha || trust == 'official')
					local = PluginCatalogInstallState{
						installed_version: record.version
						enabled:           record.enabled && decision == 'enabled' && authorized
							&& !reauth_required
						update_available:  record.source == plugin_catalog_source
							&& (record.version != e.version
								|| (e.sha256.len > 0 && record.catalog_sha256 != e.sha256))
						source:            record.source
						user_decision:     decision
						scope:             'user'
						reauth_required:   reauth_required
					}
				} else {
					local = PluginCatalogInstallState{
						installed_version: record.version
						enabled:           false
						update_available:  record.source == plugin_catalog_source
							&& (record.version != e.version
								|| (e.sha256.len > 0 && record.catalog_sha256 != e.sha256))
						source:            record.source
						user_decision:     decision
						scope:             eff_scope
						reauth_required:   false
					}
				}
			} else if has_sys {
				sys := sys_plugins[e.id]
				if decision == 'removed' {
					state = 'available'
					local = PluginCatalogInstallState{
						installed_version: ''
						enabled:           false
						update_available:  false
						source:            sys.source
						user_decision:     'removed'
						scope:             'system'
						reauth_required:   false
					}
				} else {
					mut trust := sys.trust
					if trust != 'official' && record.trusted_hash.len > 0
						&& sys.payload_sha256 == record.trusted_hash {
						trust = 'trusted'
					}
					mut baseline_caps := record.catalog_capabilities
					if record.authorized_capabilities is map[string]json2.Any {
						baseline_caps = record.authorized_capabilities
					}
					reauth_required := decision == 'enabled'
						&& community_plugin_capabilities_escalated(baseline_caps, sys.capabilities)
					auth_sha := community_plugin_effective_authorized_sha256(record)
					authorized := decision == 'enabled' && !reauth_required
						&& trust in ['official', 'trusted', 'signed']
						&& (auth_sha == sys.payload_sha256
							|| (trust == 'official' && auth_sha.len > 0))
					local = PluginCatalogInstallState{
						installed_version: sys.version
						enabled:           decision == 'enabled' && authorized && !reauth_required
						update_available:  sys.version != e.version
							|| (e.sha256.len > 0 && sys.payload_sha256 != e.sha256)
						source:            sys.source
						user_decision:     decision
						scope:             'system'
						reauth_required:   reauth_required
					}
				}
			}
		} else if has_sys {
			sys := sys_plugins[e.id]
			local = PluginCatalogInstallState{
				installed_version: sys.version
				enabled:           false
				update_available:  sys.version != e.version
					|| (e.sha256.len > 0 && sys.payload_sha256 != e.sha256)
				source:            sys.source
				user_decision:     'unset'
				scope:             'system'
				reauth_required:   false
			}
		}
		update_note := if local.update_available {
			' (update: ${local.installed_version} -> ${e.version})'
		} else {
			''
		}
		lines << '${e.id} ${e.version} [${e.trust}/${e.placement}] ${e.name} — ${state}${update_note}'
		rows << plugin_catalog_row_json(e, state, rollback_available, local, plugin_catalog_cache_screenshots(stage,
			e))
	}
	return ok_result('plugin catalog', 'Official HorneroOS catalogue (${entries.len} plugins):\n${lines.join('\n')}', {
		'plugins':  json2.encode(rows, escape_unicode: true)
		'source':   catalog_source
		'revision': revision
		'offline':  offline_bundled.str()
	})
}
