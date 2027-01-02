module hornero_core

import crypto.ed25519
import crypto.sha256
import encoding.base64
import os
import time
import x.json2

pub fn community_plugin_list_report() CommandResult {
	_, receipts := community_plugin_roots()
	if os.is_link(receipts) {
		return fail_result('plugin list', 'cannot read plugin receipts: symlinked receipts directory')
	}
	list_entries := community_plugin_list_entries()
	data := json2.encode(list_entries, escape_unicode: true)
	return ok_result('plugin list', if list_entries.len > 0 {
		'${list_entries.len} community plugin receipt(s)'
	} else {
		'no community plugins installed'
	}, {
		'plugins': data
	})
}

pub fn community_plugin_remove_report(opts CommunityPluginOptions) CommandResult {
	id := opts.value
	if !community_plugin_valid_id(id) {
		return plugin_fail('plugin remove', 'invalid-id', 'invalid plugin id.\nExample: horneroctl plugin remove example-clock --dry-run')
	}
	if !opts.dry_run && !opts.yes {
		return plugin_fail('plugin remove', 'confirmation-required', 'refusing to remove a plugin without --yes (preview with --dry-run).\nExample: horneroctl plugin remove example-clock --dry-run')
	}
	root, receipts := community_plugin_roots()
	payload := os.join_path(root, id)
	receipt := os.join_path(receipts, '${id}.json')
	if os.is_link(payload) || os.is_link(receipt) {
		return plugin_fail('plugin remove', 'unsafe-path', 'refusing to follow a symbolic link in the owned plugin paths')
	}
	sys_plugins := discover_system_plugins()
	has_sys := id in sys_plugins
	has_receipt := os.is_file(receipt)
	if !has_receipt && !has_sys {
		return plugin_fail('plugin remove', 'not-installed', 'no Hornero receipt owns plugin ${id}')
	}
	has_user_payload := os.is_dir(payload)
	if has_user_payload && !has_receipt {
		return plugin_fail('plugin remove', 'not-installed', 'no Hornero receipt owns user plugin directory ${payload}; refusing to remove unowned files')
	}
	mut record := CommunityPluginReceipt{}
	if has_receipt {
		record = json2.decode[CommunityPluginReceipt](os.read_file(receipt) or { '' }) or {
			return plugin_fail('plugin remove', 'receipt-invalid', 'plugin receipt is malformed; refusing to remove unverified data')
		}
		if !community_plugin_receipt_valid(record, id) {
			return plugin_fail('plugin remove', 'receipt-invalid', 'plugin receipt does not own the requested plugin id')
		}
	}
	if !has_user_payload && has_sys {
		sys := sys_plugins[id]
		was_enabled := has_receipt && record.enabled
		if opts.dry_run {
			return ok_result('plugin remove', 'would mark system-bundled plugin ${id} as removed in user state (${receipt}) without touching read-only system files at ${sys.path}.', {
				'dry_run':       'true'
				'id':            id
				'version':       sys.version
				'was_enabled':   was_enabled.str()
				'rollback_copy': 'false'
				'scope':         'system'
				'user_decision': 'removed'
			})
		}
		now_ms := time.now().unix_milli().str()
		next_record := CommunityPluginReceipt{
			schema_version:          plugin_receipt_schema_version
			id:                      id
			name:                    sys.name
			version:                 sys.version
			source:                  sys.source
			revision:                sys.revision
			installed_at:            if has_receipt && record.installed_at.len > 0 {
				record.installed_at
			} else {
				now_ms
			}
			enabled:                 false
			user_decision:           'removed'
			authorized_sha256:       ''
			install_scope:           'system'
			authorized_capabilities: json2.Any(map[string]json2.Any{})
			catalog_sha256:          sys.catalog_sha256
			catalog_capabilities:    sys.capabilities
			decision_source:         'cli'
			decision_at:             now_ms
		}
		community_plugin_write_receipt(receipt, next_record) or {
			return plugin_fail('plugin remove', 'io-failed', 'cannot save plugin receipt: ${err.msg()}')
		}
		return ok_result('plugin remove', 'marked system-bundled plugin ${id} as removed in user state. System files at ${sys.path} remain read-only; upgrades preserve this decision.', {
			'id':            id
			'version':       sys.version
			'was_enabled':   was_enabled.str()
			'rollback_copy': 'false'
			'scope':         'system'
			'user_decision': 'removed'
		})
	}
	// The rollback copy kept by `plugin catalog update` and a staged
	// rollback leftover are receipt-owned too: removing the plugin must
	// not strand them (a later install would otherwise inherit a stale
	// rollback target).
	mut siblings := []string{}
	for suffix in ['.previous', '.rollback-current'] {
		sibling := '${payload}${suffix}'
		if os.is_link(sibling) {
			return plugin_fail('plugin remove', 'unsafe-path', 'refusing to follow a symbolic link in the owned plugin paths')
		}
		if os.exists(sibling) {
			siblings << sibling
		}
	}
	was_enabled := record.enabled
	if opts.dry_run {
		return ok_result('plugin remove', 'would remove only the receipt-owned payload ${payload}${if siblings.len > 0 {
			', its kept rollback copy'
		} else {
			''
		}} and its receipt. Its settings in the shell configuration are kept.', {
			'dry_run':       'true'
			'id':            id
			'version':       record.version
			'was_enabled':   was_enabled.str()
			'rollback_copy': (siblings.len > 0).str()
		})
	}
	if has_sys {
		mut staged_paths := map[string]string{}
		stamp := '${os.getpid()}-${time.now().unix_milli()}'
		if os.exists(payload) {
			staged := '${payload}.removing-${stamp}'
			os.rename(payload, staged) or {
				return plugin_fail('plugin remove', 'io-failed', 'cannot remove owned plugin payload: ${err.msg()}')
			}
			staged_paths[payload] = staged
		}
		for idx, sibling in siblings {
			staged := '${sibling}.removing-${stamp}-${idx}'
			os.rename(sibling, staged) or {
				for orig, tmp_dir in staged_paths {
					os.rename(tmp_dir, orig) or {}
				}
				return plugin_fail('plugin remove', 'io-failed', 'cannot remove the kept rollback copy: ${err.msg()}')
			}
			staged_paths[sibling] = staged
		}
		sys := sys_plugins[id]
		now_ms := time.now().unix_milli().str()
		record.schema_version = plugin_receipt_schema_version
		record.install_scope = 'system'
		record.enabled = false
		record.user_decision = 'removed'
		record.authorized_sha256 = ''
		record.authorized_capabilities = json2.Any(map[string]json2.Any{})
		record.decision_source = 'cli'
		record.decision_at = now_ms
		record.source = sys.source
		record.version = sys.version
		record.catalog_sha256 = sys.catalog_sha256
		record.catalog_capabilities = sys.capabilities
		community_plugin_write_receipt(receipt, record) or {
			for orig, tmp_dir in staged_paths {
				os.rename(tmp_dir, orig) or {}
			}
			return plugin_fail('plugin remove', 'io-failed', 'cannot save plugin receipt: ${err.msg()}')
		}
		for _, tmp_dir in staged_paths {
			os.rmdir_all(tmp_dir) or {}
		}
	} else {
		if os.exists(payload) {
			os.rmdir_all(payload) or {
				return plugin_fail('plugin remove', 'io-failed', 'cannot remove owned plugin payload: ${err.msg()}')
			}
		}
		for sibling in siblings {
			os.rmdir_all(sibling) or {
				return plugin_fail('plugin remove', 'io-failed', 'cannot remove the kept rollback copy: ${err.msg()}')
			}
		}
		os.rm(receipt) or {
			return plugin_fail('plugin remove', 'io-failed', 'cannot remove plugin receipt: ${err.msg()}')
		}
	}
	return ok_result('plugin remove', 'removed Hornero-owned data for ${id}. A running shell drops it after `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list). Its settings in the shell configuration are kept, so a reinstall picks them up.', {
		'id':            id
		'version':       record.version
		'was_enabled':   was_enabled.str()
		'rollback_copy': (siblings.len > 0).str()
	})
}

fn community_plugin_set_enabled_report(opts CommunityPluginOptions, enable bool) CommandResult {
	verb := if enable { 'enable' } else { 'disable' }
	id := opts.value
	if enable {
		if blocked := community_plugin_check_edition_policy('plugin enable', id) {
			return blocked
		}
	}
	if !community_plugin_valid_id(id) {
		return plugin_fail('plugin ${verb}', 'invalid-id', 'invalid plugin id.\nExample: horneroctl plugin ${verb} example-clock --dry-run')
	}
	if !opts.dry_run && !opts.yes {
		return plugin_fail('plugin ${verb}', 'confirmation-required', 'refusing to ${verb} a plugin without --yes (preview with --dry-run).\nExample: horneroctl plugin ${verb} ${id} --dry-run')
	}
	root, receipts := community_plugin_roots()
	payload := os.join_path(root, id)
	receipt_path := os.join_path(receipts, '${id}.json')
	if os.is_link(payload) || os.is_link(receipt_path) {
		return plugin_fail('plugin ${verb}', 'unsafe-path', 'refusing to follow a symbolic link in the owned plugin paths')
	}
	sys_plugins := discover_system_plugins()
	has_sys := id in sys_plugins
	has_user_payload := os.is_dir(payload)
	has_receipt := os.is_file(receipt_path)

	if !has_user_payload && has_sys {
		sys := sys_plugins[id]
		mut record := CommunityPluginReceipt{}
		if has_receipt {
			record = json2.decode[CommunityPluginReceipt](os.read_file(receipt_path) or { '' }) or {
				return plugin_fail('plugin ${verb}', 'receipt-invalid', 'plugin receipt is malformed; refusing to change lifecycle state')
			}
			if !community_plugin_receipt_valid(record, id) {
				return plugin_fail('plugin ${verb}', 'receipt-invalid', 'plugin receipt does not own the requested plugin id')
			}
		}
		if enable {
			community_plugin_run_validator(sys.path) or {
				return plugin_fail('plugin enable', 'validation-failed', 'system payload no longer validates, so it stays disabled: ${err.msg()}')
			}
			mut trust := sys.trust
			if trust != 'official' && has_receipt && record.trusted_hash.len > 0
				&& sys.payload_sha256 == record.trusted_hash {
				trust = 'trusted'
			}
			if !opts.dry_run && trust !in ['official', 'trusted', 'signed'] {
				return plugin_fail('plugin enable', 'trust-required', 'system-bundled plugin ${id} is ${trust}; cannot verify official provenance. Check /etc/hornero/plugins-catalog.pub and catalog.json.minisig, or trust explicitly.')
			}
		}
		current_decision := if has_receipt {
			community_plugin_effective_decision(record)
		} else {
			'unset'
		}
		target_decision := if enable { 'enabled' } else { 'disabled' }
		mut baseline_caps := record.catalog_capabilities
		if record.authorized_capabilities is map[string]json2.Any {
			baseline_caps = record.authorized_capabilities
		}
		escalated := community_plugin_capabilities_escalated(baseline_caps, sys.capabilities)
		auth_sha := community_plugin_effective_authorized_sha256(record)
		if enable && record.enabled && current_decision == 'enabled' && !escalated
			&& record.authorized_capabilities is map[string]json2.Any && auth_sha.len > 0
			&& auth_sha == sys.payload_sha256 {
			return ok_result('plugin enable', 'plugin ${id} is already enabled; nothing changed', {
				'id':            id
				'enabled':       'true'
				'scope':         'system'
				'user_decision': 'enabled'
			})
		}
		if !enable && current_decision == 'disabled' && !record.enabled {
			return ok_result('plugin disable', 'plugin ${id} is already disabled; nothing changed', {
				'id':            id
				'enabled':       'false'
				'scope':         'system'
				'user_decision': 'disabled'
			})
		}
		if opts.dry_run {
			return ok_result('plugin ${verb}', 'would mark system-bundled plugin ${id} as ${verb}d in user receipt ${receipt_path}. Running QML has full user privileges and is not sandboxed.', {
				'dry_run':       'true'
				'id':            id
				'scope':         'system'
				'user_decision': target_decision
			})
		}
		now_ms := time.now().unix_milli().str()
		sys_caps := community_plugin_normalize_caps(sys.capabilities)
		next_record := CommunityPluginReceipt{
			schema_version:          plugin_receipt_schema_version
			id:                      id
			name:                    sys.name
			version:                 sys.version
			source:                  sys.source
			revision:                sys.revision
			installed_at:            if has_receipt && record.installed_at.len > 0 {
				record.installed_at
			} else {
				now_ms
			}
			enabled:                 enable
			trusted_hash:            record.trusted_hash
			catalog_sha256:          sys.catalog_sha256
			catalog_capabilities:    sys_caps
			user_decision:           target_decision
			authorized_sha256:       if enable { sys.payload_sha256 } else { '' }
			install_scope:           'system'
			authorized_capabilities: if enable {
				sys_caps
			} else {
				json2.Any(map[string]json2.Any{})
			}
			decision_source:         'cli'
			decision_at:             now_ms
		}
		community_plugin_write_receipt(receipt_path, next_record) or {
			return plugin_fail('plugin ${verb}', 'io-failed', 'cannot save plugin receipt: ${err.msg()}')
		}
		state := if enable { 'enabled' } else { 'disabled' }
		return ok_result('plugin ${verb}', 'plugin ${id} ${state}. ${if enable {
			'A running shell picks it up with `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list), otherwise at next start. Reminder: plugin QML runs with your user privileges; it is not sandboxed.'
		} else {
			'A running shell stops hosting it after `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list); it is not loaded at next start.'
		}}', {
			'id':            id
			'enabled':       enable.str()
			'scope':         'system'
			'user_decision': target_decision
		})
	}

	if !has_receipt {
		return plugin_fail('plugin ${verb}', 'not-installed', 'no Hornero receipt owns plugin ${id}. Install it first: horneroctl plugin install <https-url> --yes')
	}
	mut record := json2.decode[CommunityPluginReceipt](os.read_file(receipt_path) or { '' }) or {
		return plugin_fail('plugin ${verb}', 'receipt-invalid', 'plugin receipt is malformed; refusing to change lifecycle state')
	}
	if !community_plugin_receipt_valid(record, id) {
		return plugin_fail('plugin ${verb}', 'receipt-invalid', 'plugin receipt does not own the requested plugin id')
	}
	if !has_user_payload {
		return plugin_fail('plugin ${verb}', 'payload-missing', 'plugin payload is missing at ${payload}; reinstall the package before changing its state')
	}
	if enable {
		// Fail closed: an installed payload must still pass the static
		// contract before it may be marked runnable.
		community_plugin_run_validator(payload) or {
			return plugin_fail('plugin enable', 'validation-failed', 'installed payload no longer validates, so it stays disabled: ${err.msg()}')
		}
		// Local trust model (shell#251): non-official plugins need an
		// explicit, hash-pinned trust step before they may run.
		// Official-catalogue installs carry reviewed provenance.
		trust := community_plugin_trust_state(record, payload)
		if !opts.dry_run && trust != 'official' && trust != 'trusted' && trust != 'signed' {
			return plugin_fail('plugin enable', 'trust-required', 'plugin ${id} is ${trust}: it did not come from the official catalogue, and no trust is recorded for the current payload. Review the code, then run: horneroctl plugin trust ${id} --yes')
		}
	}
	target_decision := if enable { 'enabled' } else { 'disabled' }
	current_decision := community_plugin_effective_decision(record)
	cur_hash := community_plugin_payload_hash(payload)
	caps := community_plugin_declared_capabilities(record, payload)
	mut baseline_caps := record.catalog_capabilities
	if record.authorized_capabilities is map[string]json2.Any {
		baseline_caps = record.authorized_capabilities
	}
	has_user_baseline := record.schema_version >= 2 || baseline_caps is map[string]json2.Any
	escalated := has_user_baseline && community_plugin_capabilities_escalated(baseline_caps, caps)
	auth_sha := community_plugin_effective_authorized_sha256(record)
	if enable && record.enabled && current_decision == 'enabled' && !escalated
		&& record.authorized_capabilities is map[string]json2.Any && auth_sha.len > 0
		&& (auth_sha == cur_hash || community_plugin_trust_state(record, payload) == 'official') {
		return ok_result('plugin enable', 'plugin ${id} is already enabled; nothing changed', {
			'id':            id
			'enabled':       'true'
			'scope':         'user'
			'user_decision': 'enabled'
		})
	}
	if !enable && current_decision == 'disabled' && !record.enabled {
		return ok_result('plugin disable', 'plugin ${id} is already disabled; nothing changed', {
			'id':            id
			'enabled':       'false'
			'scope':         'user'
			'user_decision': 'disabled'
		})
	}
	if opts.dry_run {
		return ok_result('plugin ${verb}', 'would mark plugin ${id} as ${verb}d in its receipt. The Shell loads enabled plugins at next start; running QML has full user privileges and is not sandboxed.', {
			'dry_run': 'true'
			'id':      id
		})
	}
	now_ms := time.now().unix_milli().str()
	record.schema_version = plugin_receipt_schema_version
	record.install_scope = 'user'
	record.enabled = enable
	record.user_decision = target_decision
	record.decision_source = 'cli'
	record.decision_at = now_ms
	if enable {
		record.authorized_sha256 = cur_hash
		record.authorized_capabilities = caps
	}
	community_plugin_write_receipt(receipt_path, record) or {
		return plugin_fail('plugin ${verb}', 'io-failed', 'cannot save plugin receipt: ${err.msg()}')
	}
	state := if enable { 'enabled' } else { 'disabled' }
	return ok_result('plugin ${verb}', 'plugin ${id} ${state}. ${if enable {
		'A running shell picks it up with `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list), otherwise at next start. Reminder: plugin QML runs with your user privileges; it is not sandboxed.'
	} else {
		'A running shell stops hosting it after `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list); it is not loaded at next start.'
	}}', {
		'id':            id
		'enabled':       enable.str()
		'scope':         'user'
		'user_decision': target_decision
	})
}

// Payload hash of an installed plugin directory ('' when unreadable).
fn community_plugin_payload_hash(payload string) string {
	raw := os.read_file(os.join_path(payload, 'manifest.json')) or { return '' }
	manifest := json2.decode[map[string]json2.Any](raw) or { return '' }
	return plugin_payload_sha256(payload, manifest)
}

fn community_plugin_rollback_available(record CommunityPluginReceipt, id string, payload string) bool {
	previous := '${payload}.previous'
	if !community_plugin_receipt_valid(record, id) || record.source != plugin_catalog_source
		|| record.previous_payload_sha256.len == 0 || os.is_link(payload) || os.is_link(previous)
		|| !os.is_dir(previous) {
		return false
	}
	return community_plugin_payload_hash(previous) == record.previous_payload_sha256
}

// Hash of the plugin's listed files only (manifest.json excluded).
// This is what an author signature signs: the manifest carries the
// signature, so the manifest itself cannot be inside the signed hash.
fn plugin_files_sha256(plugin_dir string, manifest map[string]json2.Any) string {
	mut names := []string{}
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

// Verify a minisign legacy Ed25519 signature. Minisign public-key files
// store base64("Ed" + 8-byte key id + 32-byte key); the signature line
// stores base64("Ed" + the same key id + 64-byte signature). Authors
// sign the fixed-length files-hash text with `minisign -Sl`; default
// prehashed signatures use the incompatible `ED` BLAKE2b format.
fn minisign_verify(public_key_b64 string, signature string, message []u8) bool {
	pub_raw := base64.decode(public_key_b64)
	if pub_raw.len != 42 || pub_raw[0] != `E` || pub_raw[1] != `d` {
		return false
	}
	sig_raw := base64.decode(signature)
	if sig_raw.len != 74 || sig_raw[0] != `E` || sig_raw[1] != `d` {
		return false
	}
	for i in 2 .. 10 {
		if pub_raw[i] != sig_raw[i] {
			return false
		}
	}
	verify_key := ed25519.PublicKey(pub_raw[10..].clone())
	return ed25519.verify(verify_key, message, sig_raw[10..]) or { false }
}

// Author-signature state of an installed payload:
// none | signed | bad-signature. A present-but-invalid signature is
// always reported, never silently ignored.
fn community_plugin_signature_state(payload string) string {
	raw := os.read_file(os.join_path(payload, 'manifest.json')) or { return 'none' }
	manifest := json2.decode[map[string]json2.Any](raw) or { return 'none' }
	if 'signing' !in manifest {
		return 'none'
	}
	signing := manifest['signing']
	if signing !is map[string]json2.Any {
		return 'bad-signature'
	}
	signing_map := signing as map[string]json2.Any
	public_key := if 'publicKey' in signing_map { signing_map['publicKey'].str() } else { '' }
	signature := if 'signature' in signing_map { signing_map['signature'].str() } else { '' }
	if public_key.len == 0 || signature.len == 0 {
		return 'bad-signature'
	}
	message := plugin_files_sha256(payload, manifest)
	if minisign_verify(public_key, signature, message.bytes()) {
		return 'signed'
	}
	return 'bad-signature'
}

// Trust state of a receipt relative to the current payload on disk.
// Precedence: official provenance, then a broken signature (fail
// closed), then a verified author signature, then the local
// hash-pinned trust recorded via `plugin trust`.
fn community_plugin_trust_state(record CommunityPluginReceipt, payload string) string {
	if record.source == plugin_catalog_source {
		current := community_plugin_payload_hash(payload)
		if record.catalog_sha256.len > 0 && current == record.catalog_sha256 {
			return 'official'
		}
		if record.trusted_hash.len > 0 && current.len > 0 && current == record.trusted_hash {
			return 'trusted'
		}
		return if record.catalog_sha256.len == 0 { 'unverified' } else { 'modified' }
	}
	signature := community_plugin_signature_state(payload)
	if signature == 'bad-signature' {
		return 'bad-signature'
	}
	if signature == 'signed' {
		return 'signed'
	}
	if record.trusted_hash.len == 0 {
		return 'untrusted'
	}
	current := community_plugin_payload_hash(payload)
	if current.len > 0 && current == record.trusted_hash {
		return 'trusted'
	}
	return 'stale-trust'
}

// community_plugin_signer names who vouches for the current payload, for
// display next to the trust state: the reviewed official catalogue, a
// verified author key (minisign key id, as `minisign -V` prints it), or
// a local trust record. Empty when nobody vouches for it.
fn community_plugin_signer(record CommunityPluginReceipt, payload string) string {
	trust := community_plugin_trust_state(record, payload)
	match trust {
		'official' {
			return 'HorneroOS/plugins (official catalogue)'
		}
		'signed' {
			key_id := community_plugin_signing_key_id(payload)
			return if key_id.len > 0 { 'author key ${key_id}' } else { 'author key' }
		}
		'trusted' {
			return 'you (local trust record)'
		}
		else {
			return ''
		}
	}
}

// Minisign key id of the payload's signing key: the 8 id bytes after
// the "Ed" prefix, printed as minisign does (little-endian, upper hex).
fn community_plugin_signing_key_id(payload string) string {
	manifest := community_plugin_manifest(payload) or { return '' }
	signing := manifest['signing'] or { return '' }
	if signing !is map[string]json2.Any {
		return ''
	}
	signing_map := signing as map[string]json2.Any
	public_key := (signing_map['publicKey'] or { json2.Any('') }).str()
	raw := base64.decode(public_key)
	if raw.len != 42 {
		return ''
	}
	mut out := ''
	for i := 9; i >= 2; i-- {
		out += '${raw[i]:02X}'
	}
	return out
}

// `plugin trust <id>`: the explicit "I trust this code" step
// (shell#251). Records the current payload hash in the receipt;
// never enables. Any later payload change invalidates the trust.
pub fn community_plugin_trust_report(opts CommunityPluginOptions) CommandResult {
	id := opts.value
	if !community_plugin_valid_id(id) {
		return plugin_fail('plugin trust', 'invalid-id', 'invalid plugin id.\nExample: horneroctl plugin trust example-clock --dry-run')
	}
	root, receipts := community_plugin_roots()
	user_payload := os.join_path(root, id)
	receipt_path := os.join_path(receipts, '${id}.json')
	if os.is_link(user_payload) || os.is_link(receipt_path) {
		return plugin_fail('plugin trust', 'unsafe-path', 'refusing to follow a symbolic link in the owned plugin paths')
	}
	sys_plugins := discover_system_plugins()
	has_sys := id in sys_plugins
	has_user := os.is_dir(user_payload)
	has_receipt := os.is_file(receipt_path)
	if !has_user && !has_sys {
		if !has_receipt {
			return plugin_fail('plugin trust', 'not-installed', 'no Hornero receipt owns plugin ${id}. Install it first: horneroctl plugin install <https-url> --yes')
		}
		return plugin_fail('plugin trust', 'payload-missing', 'plugin payload is missing at ${user_payload}; reinstall before trusting it')
	}
	payload := if has_user { user_payload } else { sys_plugins[id].path }
	mut record := CommunityPluginReceipt{}
	if has_receipt {
		record = json2.decode[CommunityPluginReceipt](os.read_file(receipt_path) or { '' }) or {
			return plugin_fail('plugin trust', 'receipt-invalid', 'plugin receipt is malformed; refusing to record trust')
		}
		if !community_plugin_receipt_valid(record, id) {
			return plugin_fail('plugin trust', 'receipt-invalid', 'plugin receipt does not own the requested plugin id')
		}
	} else if !has_user && has_sys {
		sys := sys_plugins[id]
		record = CommunityPluginReceipt{
			schema_version:       plugin_receipt_schema_version
			id:                   id
			name:                 sys.name
			version:              sys.version
			source:               sys.source
			revision:             sys.revision
			installed_at:         time.now().unix_milli().str()
			install_scope:        'system'
			user_decision:        'unset'
			catalog_sha256:       sys.catalog_sha256
			catalog_capabilities: sys.capabilities
		}
	}
	community_plugin_run_validator(payload) or {
		return plugin_fail('plugin trust', 'validation-failed', 'payload does not validate, so it cannot be trusted: ${err.msg()}')
	}
	hash := community_plugin_payload_hash(payload)
	if hash.len == 0 {
		return plugin_fail('plugin trust', 'io-failed', 'cannot compute the payload hash for ${id}; refusing to record trust')
	}
	if opts.dry_run {
		return ok_result('plugin trust', 'would record trust for plugin ${id} from ${record.source} (revision ${record.revision}) at payload hash ${hash}. Trusting is not enabling: this code would still need `plugin enable`. Plugin QML runs with your user privileges and is not sandboxed.', {
			'dry_run': 'true'
			'id':      id
			'hash':    hash
			'source':  record.source
		})
	}
	if !opts.yes {
		return plugin_fail('plugin trust', 'confirmation-required', 'refusing to record trust without --yes (preview with --dry-run).\nExample: horneroctl plugin trust ${id} --dry-run')
	}
	was_trusted := community_plugin_trust_state(record, payload) in ['official', 'trusted', 'signed']
	caps := if has_user {
		community_plugin_declared_capabilities(record, payload)
	} else {
		sys_plugins[id].capabilities
	}
	normalized_caps := community_plugin_normalize_caps(caps)
	now_ms := time.now().unix_milli().str()
	record.schema_version = plugin_receipt_schema_version
	record.install_scope = if has_user { 'user' } else { 'system' }
	record.trusted_hash = hash
	record.authorized_sha256 = hash
	record.authorized_capabilities = normalized_caps
	if !has_user && has_sys {
		sys := sys_plugins[id]
		record.catalog_sha256 = sys.catalog_sha256
		record.catalog_capabilities = normalized_caps
	}
	record.decision_source = 'cli'
	record.decision_at = now_ms
	// Trust records review of a specific payload; it is never an implicit
	// enable. If a previously enabled payload lost integrity, keep it disabled
	// after trust so the user must explicitly enable it again.
	if !was_trusted {
		record.enabled = false
		if record.user_decision == '' || record.user_decision == 'enabled' {
			record.user_decision = 'disabled'
		}
	}
	community_plugin_write_receipt(receipt_path, record) or {
		return plugin_fail('plugin trust', 'io-failed', 'cannot save plugin receipt: ${err.msg()}')
	}
	enabled_text := if record.enabled {
		'It remains enabled.'
	} else {
		'It remains disabled; enable it explicitly.'
	}
	return ok_result('plugin trust', 'trust recorded for plugin ${id} at payload hash ${hash}. ${enabled_text} If the payload changes, trust must be recorded again.', {
		'id':    id
		'hash':  hash
		'trust': 'trusted'
	})
}

pub fn community_plugin_enable_report(opts CommunityPluginOptions) CommandResult {
	return community_plugin_set_enabled_report(opts, true)
}

pub fn community_plugin_disable_report(opts CommunityPluginOptions) CommandResult {
	return community_plugin_set_enabled_report(opts, false)
}
