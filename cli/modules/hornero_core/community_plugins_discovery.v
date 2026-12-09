module hornero_core

import crypto.sha256
import encoding.base64
import os
import x.json2

// plugin_fail is a failed lifecycle result with a stable machine code in
// data.error (docs/PLUGIN_LIFECYCLE_JSON.md). Control Center maps the
// code to guidance; the message stays the human explanation. Codes are
// part of the JSON contract: rename one only with a deprecation.
fn plugin_fail(command string, code string, message string) CommandResult {
	return CommandResult{
		command: command
		ok:      false
		message: message
		data:    {
			'error': code
		}
	}
}

fn community_plugin_json_string(value string) string {
	return json2.encode(value, escape_unicode: true)
}

struct BundledCatalogInfo {
	root               string
	catalog_path       string
	raw                string
	revision           string
	entries_list       []PluginCatalogEntry
	entries            map[string]PluginCatalogEntry
	signature_present  bool
	signature_verified bool
	signature_error    string
}

struct SystemBundledPlugin {
	id             string
	name           string
	version        string
	path           string
	root           string
	source         string
	revision       string
	payload_sha256 string
	catalog_sha256 string
	trust          string
	provenance     string
	signer         string
	capabilities   json2.Any
}

fn community_plugin_minisign_line2(raw string) string {
	lines := raw.split_into_lines()
	if lines.len >= 2 {
		return lines[1].trim_space()
	}
	if lines.len == 1 {
		return lines[0].trim_space()
	}
	return ''
}

fn verify_bundled_catalog_signature(catalog_path string, raw string) (bool, bool, string) {
	sig_path := '${catalog_path}.minisig'
	pubkey_path := plugins_catalog_pubkey_path()
	if os.is_link(sig_path) || community_plugin_symlink_component(sig_path).len > 0 {
		return true, false, 'bundled catalog signature path contains a symbolic link'
	}
	if os.is_link(pubkey_path) || community_plugin_symlink_component(pubkey_path).len > 0 {
		return true, false, 'catalog public key path contains a symbolic link'
	}
	has_sig := os.is_file(sig_path)
	has_pub := os.is_file(pubkey_path)
	if !has_sig {
		if has_pub {
			return false, false, 'bundled catalog.json.minisig is missing while trusted public key exists'
		}
		return false, false, ''
	}
	if !has_pub {
		return true, false, 'trusted catalog public key missing at ${pubkey_path}'
	}
	if os.file_size(sig_path) > 4096 || os.file_size(pubkey_path) > 4096 {
		return true, false, 'bundled signature or public key exceeds maximum size'
	}
	minisign := find_on_path('minisign')
	if minisign.len > 0 {
		rep := run_exec(ExecSpec{
			prog:        minisign
			args:        ['-V', '-m', catalog_path, '-x', sig_path, '-p', pubkey_path]
			timeout_sec: 15
		})
		if rep.ok {
			return true, true, ''
		}
		return true, false, 'bundled catalog.json signature verification failed: ${rep.output}'
	}
	pub_raw := os.read_file(pubkey_path) or {
		return true, false, 'cannot read catalog public key: ${err.msg()}'
	}
	sig_raw := os.read_file(sig_path) or {
		return true, false, 'cannot read bundled catalog signature: ${err.msg()}'
	}
	pub_b64 := community_plugin_minisign_line2(pub_raw)
	sig_b64 := community_plugin_minisign_line2(sig_raw)
	sig_decoded := base64.decode(sig_b64)
	if sig_decoded.len >= 2 && sig_decoded[0] == `E` && sig_decoded[1] == `D` {
		return true, false, 'minisign binary is required to verify prehashed (ED) catalog signatures; install minisign'
	}
	if minisign_verify(pub_b64, sig_b64, raw.bytes()) {
		return true, true, ''
	}
	return true, false, 'bundled catalog.json signature verification failed'
}

fn load_bundled_catalog_at(dir string) ?BundledCatalogInfo {
	if os.is_link(dir) || community_plugin_symlink_component(dir).len > 0 || !os.is_dir(dir) {
		return none
	}
	catalog_path := os.join_path(dir, 'catalog.json')
	if os.is_link(catalog_path) || !os.is_file(catalog_path) {
		return none
	}
	if os.file_size(catalog_path) > u64(plugin_bundled_catalog_max_bytes) {
		return BundledCatalogInfo{
			root:            dir
			catalog_path:    catalog_path
			signature_error: 'bundled catalog.json exceeds size limit'
		}
	}
	raw := os.read_file(catalog_path) or {
		return BundledCatalogInfo{
			root:            dir
			catalog_path:    catalog_path
			signature_error: 'cannot read bundled catalog.json: ${err.msg()}'
		}
	}
	sig_present, sig_verified, sig_err := verify_bundled_catalog_signature(catalog_path,
		raw)
	entries_list := plugin_catalog_entries(raw)
	mut by_id := map[string]PluginCatalogEntry{}
	mut rev := ''
	for entry in entries_list {
		if entry.id.len > 0 {
			by_id[entry.id] = entry
		}
		if rev.len == 0 && entry.generated_from.len > 0 {
			rev = entry.generated_from
		}
	}
	if rev.len == 0 {
		rev = 'bundled'
	}
	return BundledCatalogInfo{
		root:               dir
		catalog_path:       catalog_path
		raw:                raw
		revision:           rev
		entries_list:       entries_list
		entries:            by_id
		signature_present:  sig_present
		signature_verified: sig_verified
		signature_error:    sig_err
	}
}

fn find_bundled_catalog() ?BundledCatalogInfo {
	for dir in system_plugins_dirs() {
		if info := load_bundled_catalog_at(dir) {
			return info
		}
	}
	return none
}

fn discover_system_plugins() map[string]SystemBundledPlugin {
	mut out := map[string]SystemBundledPlugin{}
	for dir in system_plugins_dirs() {
		if os.is_link(dir) || community_plugin_symlink_component(dir).len > 0 || !os.is_dir(dir) {
			continue
		}
		store_dir := os.join_path(dir, 'store')
		if os.is_link(store_dir) || !os.is_dir(store_dir) {
			continue
		}
		bundled := load_bundled_catalog_at(dir) or { BundledCatalogInfo{} }
		has_catalog := bundled.catalog_path.len > 0
		names := os.ls(store_dir) or { continue }
		for id in names.sorted() {
			if id in out || !community_plugin_valid_id(id) {
				continue
			}
			payload := os.join_path(store_dir, id)
			if os.is_link(payload) || !os.is_dir(payload)
				|| community_plugin_find_symlink(payload).len > 0 {
				continue
			}
			manifest := community_plugin_manifest(payload) or { continue }
			name := community_plugin_string(manifest['name'] or { json2.Any('') }) or { id }
			version := community_plugin_string(manifest['version'] or { json2.Any('') }) or {
				'0.0.0'
			}
			digest := plugin_payload_sha256(payload, manifest)
			mut caps := if 'capabilities' in manifest
				&& manifest['capabilities'] is map[string]json2.Any {
				manifest['capabilities']
			} else {
				json2.Any(map[string]json2.Any{})
			}
			mut trust := 'unverified'
			mut provenance := 'local'
			mut signer := ''
			mut catalog_sha := ''
			mut rev := digest
			if has_catalog {
				if bundled.signature_error.len > 0 {
					trust = 'unverified'
					provenance = 'unverified'
				} else if id in bundled.entries {
					cat := bundled.entries[id]
					catalog_sha = cat.sha256
					if bundled.revision.len > 0 {
						rev = bundled.revision
					}
					if cat.capabilities is map[string]json2.Any {
						caps = cat.capabilities
					}
					if cat.sha256.len > 0 && digest == cat.sha256 {
						if bundled.signature_verified {
							trust = 'official'
							provenance = 'bundled-official'
							signer = 'HorneroOS/plugins (official catalogue)'
						} else {
							trust = 'unverified'
							provenance = 'bundled-unsigned'
							signer = ''
						}
					} else {
						trust = 'modified'
						provenance = if bundled.signature_verified {
							'bundled-official'
						} else {
							'bundled-unsigned'
						}
					}
				}
			}
			out[id] = SystemBundledPlugin{
				id:             id
				name:           name
				version:        version
				path:           payload
				root:           dir
				source:         '${plugin_system_source_prefix}hornero-plugins'
				revision:       rev
				payload_sha256: digest
				catalog_sha256: catalog_sha
				trust:          trust
				provenance:     provenance
				signer:         signer
				capabilities:   caps
			}
		}
	}
	return out
}

fn community_plugin_load_receipts(receipts_dir string) map[string]CommunityPluginReceipt {
	mut out := map[string]CommunityPluginReceipt{}
	if !os.is_dir(receipts_dir) || os.is_link(receipts_dir) {
		return out
	}
	files := os.ls(receipts_dir) or { return out }
	for file in files.sorted() {
		if !file.ends_with('.json') {
			continue
		}
		path := os.join_path(receipts_dir, file)
		if os.is_link(path) {
			continue
		}
		raw := os.read_file(path) or { continue }
		record := json2.decode[CommunityPluginReceipt](raw) or { continue }
		if !community_plugin_receipt_valid(record, record.id) || file != '${record.id}.json' {
			continue
		}
		out[record.id] = record
	}
	return out
}

fn community_plugin_local_catalog_entries() map[string]PluginCatalogEntry {
	mut entries := map[string]PluginCatalogEntry{}
	if bundled := find_bundled_catalog() {
		if bundled.signature_error.len == 0 && bundled.signature_verified {
			for id, entry in bundled.entries {
				entries[id] = entry
			}
		}
	}
	cache_catalog := os.join_path(resolve_paths().cache_dir, 'hornero', 'plugins', 'catalog.json')
	if !os.is_link(cache_catalog) && community_plugin_symlink_component(cache_catalog).len == 0
		&& os.is_file(cache_catalog)
		&& os.file_size(cache_catalog) <= u64(plugin_bundled_catalog_max_bytes) {
		raw := os.read_file(cache_catalog) or { '' }
		for entry in plugin_catalog_entries(raw) {
			if entry.id.len > 0 {
				entries[entry.id] = entry
			}
		}
	}
	url_override := os.getenv('HORNERO_PLUGINS_CATALOG_URL')
	if url_override.len > 0 && os.is_dir(url_override) && !os.is_link(url_override) {
		cat_path := os.join_path(url_override, 'catalog.json')
		if !os.is_link(cat_path) && os.is_file(cat_path)
			&& os.file_size(cat_path) <= u64(plugin_bundled_catalog_max_bytes) {
			raw := os.read_file(cat_path) or { '' }
			for entry in plugin_catalog_entries(raw) {
				if entry.id.len > 0 {
					entries[entry.id] = entry
				}
			}
		}
	}
	return entries
}

fn community_plugin_list_entries() []CommunityPluginListEntry {
	root, receipts_dir := community_plugin_roots()
	receipts := community_plugin_load_receipts(receipts_dir)
	sys_plugins := discover_system_plugins()
	catalog_entries := community_plugin_local_catalog_entries()
	mut all_ids := []string{}
	for id, _ in receipts {
		all_ids << id
	}
	for id, _ in sys_plugins {
		if id !in all_ids {
			all_ids << id
		}
	}
	all_ids.sort()
	mut list_entries := []CommunityPluginListEntry{}
	for id in all_ids {
		has_receipt := id in receipts
		has_sys := id in sys_plugins
		user_payload := os.join_path(root, id)
		has_user_payload := os.is_dir(user_payload) && !os.is_link(user_payload)
		if has_receipt {
			record := receipts[id]
			scope := if has_user_payload {
				'user'
			} else if has_sys && community_plugin_effective_scope(record) == 'system' {
				'system'
			} else if has_sys && !os.exists(user_payload) {
				'system'
			} else {
				community_plugin_effective_scope(record)
			}
			decision := community_plugin_effective_decision(record)
			if scope == 'system' && has_sys {
				sys := sys_plugins[id]
				mut trust := sys.trust
				mut signer := sys.signer
				if trust != 'official' && record.trusted_hash.len > 0
					&& sys.payload_sha256 == record.trusted_hash {
					trust = 'trusted'
					signer = 'you (local trust record)'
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
				enabled := decision == 'enabled' && authorized && !reauth_required
				mut update_available := false
				if decision != 'removed' && id in catalog_entries {
					cat := catalog_entries[id]
					update_available = cat.version != sys.version
						|| (cat.sha256.len > 0 && sys.payload_sha256 != cat.sha256)
				}
				list_entries << CommunityPluginListEntry{
					id:                    id
					name:                  sys.name
					version:               sys.version
					installed:             true
					enabled:               enabled
					trust:                 trust
					source:                if record.source.len > 0 {
						record.source
					} else {
						sys.source
					}
					revision:              sys.revision
					catalog_sha256:        sys.catalog_sha256
					capabilities:          sys.capabilities
					capabilities_verified: trust == 'official'
					rollback_available:    false
					signer:                signer
					scope:                 'system'
					path:                  sys.path
					provenance:            sys.provenance
					authorized:            authorized
					user_decision:         decision
					update_available:      update_available
					reauth_required:       reauth_required
				}
				continue
			}
			// User-scoped plugin entry (with v1 backward compatibility).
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
			provenance := if record.source == plugin_catalog_source {
				'catalog-official'
			} else if trust == 'signed' {
				'signed'
			} else {
				'local'
			}
			auth_sha := community_plugin_effective_authorized_sha256(record)
			cur_sha := if has_user_payload {
				community_plugin_payload_hash(user_payload)
			} else {
				''
			}
			authorized := has_user_payload && record.enabled && decision == 'enabled'
				&& !reauth_required && trust in ['official', 'trusted', 'signed']
				&& auth_sha.len > 0 && (auth_sha == cur_sha || trust == 'official')
			mut update_available := false
			if has_user_payload && decision != 'removed' && record.source == plugin_catalog_source
				&& id in catalog_entries {
				cat := catalog_entries[id]
				update_available = cat.version != record.version
					|| (cat.sha256.len > 0 && record.catalog_sha256 != cat.sha256)
			}
			list_entries << CommunityPluginListEntry{
				id:                    record.id
				name:                  record.name
				version:               record.version
				installed:             has_user_payload
				enabled:               record.enabled && decision == 'enabled' && authorized
					&& !reauth_required
				trust:                 trust
				source:                record.source
				revision:              record.revision
				catalog_sha256:        record.catalog_sha256
				capabilities:          caps
				capabilities_verified: record.source == plugin_catalog_source
					&& record.catalog_capabilities is map[string]json2.Any
					&& record.catalog_sha256.len > 0
					&& cur_sha == record.catalog_sha256
				rollback_available:    community_plugin_rollback_available(record, record.id,
					user_payload)
				signer:                community_plugin_signer(record, user_payload)
				scope:                 'user'
				path:                  user_payload
				provenance:            provenance
				authorized:            authorized
				user_decision:         decision
				update_available:      update_available
				reauth_required:       reauth_required
			}
			continue
		}
		if has_sys {
			sys := sys_plugins[id]
			mut update_available := false
			if id in catalog_entries {
				cat := catalog_entries[id]
				update_available = cat.version != sys.version
					|| (cat.sha256.len > 0 && sys.payload_sha256 != cat.sha256)
			}
			list_entries << CommunityPluginListEntry{
				id:                    sys.id
				name:                  sys.name
				version:               sys.version
				installed:             true
				enabled:               false
				trust:                 sys.trust
				source:                sys.source
				revision:              sys.revision
				catalog_sha256:        sys.catalog_sha256
				capabilities:          sys.capabilities
				capabilities_verified: sys.trust == 'official'
				rollback_available:    false
				signer:                sys.signer
				scope:                 'system'
				path:                  sys.path
				provenance:            sys.provenance
				authorized:            false
				user_decision:         'unset'
				update_available:      update_available
				reauth_required:       false
			}
		}
	}
	return list_entries
}
