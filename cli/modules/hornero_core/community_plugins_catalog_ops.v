module hornero_core

import crypto.sha256
import os
import time
import x.json2

pub fn community_plugin_catalog_install_report(id string, opts CommunityPluginOptions) CommandResult {
	if blocked := community_plugin_check_edition_policy('plugin catalog install', id) {
		return blocked
	}
	if !community_plugin_valid_id(id) {
		return plugin_fail('plugin catalog install', 'invalid-id', 'invalid plugin id.\nExample: horneroctl plugin catalog install hornero-pomodoro --dry-run')
	}
	if !opts.dry_run && !opts.yes {
		return plugin_fail('plugin catalog install', 'confirmation-required', 'refusing to install without --yes (preview with --dry-run)')
	}
	stage, revision := community_plugin_clone_catalog(opts.expected_revision) or {
		return plugin_fail('plugin catalog install', 'catalogue-unavailable', err.msg())
	}
	defer {
		os.rmdir_all(stage) or {}
	}
	if opts.expected_revision.len > 0 && opts.expected_revision.to_lower() != revision.to_lower() {
		return plugin_fail('plugin catalog install', 'catalogue-changed', 'catalogue changed since it was displayed; refresh the catalogue and review the new version before installing')
	}
	raw := os.read_file(os.join_path(stage, 'catalog.json')) or {
		return plugin_fail('plugin catalog install', 'catalogue-invalid', 'catalogue has no catalog.json')
	}
	mut found := PluginCatalogEntry{}
	for e in plugin_catalog_entries(raw) {
		if e.id == id {
			found = e
		}
	}
	if found.id.len == 0 {
		return plugin_fail('plugin catalog install', 'not-in-catalogue', 'plugin ${id} is not in the official catalogue')
	}
	pkg := os.join_path(stage, found.path)
	if !os.is_dir(pkg) {
		return plugin_fail('plugin catalog install', 'catalogue-invalid', 'catalogue entry path missing: ${found.path}')
	}
	manifest := community_plugin_manifest(pkg) or {
		return plugin_fail('plugin catalog install', 'manifest-invalid', err.msg())
	}
	digest := plugin_payload_sha256(pkg, manifest)
	if found.sha256.len == 0 || digest != found.sha256 {
		return plugin_fail('plugin catalog install', 'hash-mismatch', 'payload hash mismatch for ${id} (catalog ${found.sha256}, computed ${digest}); refusing to install')
	}
	if opts.dry_run {
		return ok_result('plugin catalog install', 'would install ${found.name} ${found.version} [${found.trust}] from the official catalogue at ${revision}; hash verified. This copies inert data only — enabling is a separate consent step.', {
			'dry_run':  'true'
			'id':       id
			'sha256':   digest
			'revision': revision
		})
	}
	community_plugin_run_validator(pkg) or {
		return plugin_fail('plugin catalog install', 'validation-failed', err.msg())
	}
	root, receipts := community_plugin_roots()
	destination := os.join_path(root, id)
	if os.exists(destination) || os.is_link(destination) {
		return plugin_fail('plugin catalog install', 'already-installed', 'plugin ${id} is already installed; remove it explicitly before reinstalling')
	}
	os.mkdir_all(root) or { return plugin_fail('plugin catalog install', 'io-failed', 'cannot create plugin data directory') }
	copy_dir(pkg, destination) or {
		return plugin_fail('plugin catalog install', 'io-failed', 'cannot copy validated package: ${err.msg()}')
	}
	receipt := CommunityPluginReceipt{
		schema_version:       plugin_receipt_schema_version
		id:                   found.id
		name:                 found.name
		version:              found.version
		source:               plugin_catalog_source
		revision:             revision
		installed_at:         time.now().unix_milli().str()
		install_scope:        'user'
		user_decision:        'unset'
		catalog_sha256:       digest
		catalog_capabilities: found.capabilities
	}
	os.mkdir_all(receipts) or {
		os.rmdir_all(destination) or {}
		return plugin_fail('plugin catalog install', 'io-failed', 'cannot create plugin receipt directory')
	}
	receipt_path := os.join_path(receipts, '${id}.json')
	tmp := '${receipt_path}.tmp-${time.now().unix_milli()}'
	os.write_file(tmp, json2.encode(receipt, escape_unicode: true) + '\n') or {
		os.rmdir_all(destination) or {}
		return plugin_fail('plugin catalog install', 'io-failed', 'cannot write plugin receipt')
	}
	os.chmod(tmp, 0o600) or {}
	os.rename(tmp, receipt_path) or {
		os.rmdir_all(destination) or {}
		return plugin_fail('plugin catalog install', 'io-failed', 'cannot save plugin receipt')
	}
	return ok_result('plugin catalog install', 'installed ${found.name} ${found.version} [${found.trust}] as inert package data. QML is not loaded or sandboxed; enable explicitly when you have reviewed it.', {
		'id':       id
		'path':     destination
		'revision': revision
		'sha256':   digest
	})
}

// community_plugin_catalog_update_report implements
// `plugin catalog update <id>`: replace a catalogue-installed
// payload with the current catalogue revision. Safety rules:
// the new payload is hash-verified and validated BEFORE the old
// one is touched; the previous payload is kept under
// `<id>.previous` so `plugin catalog rollback <id>` can restore it;
// the enabled flag is preserved (updating never enables, and an
// enabled plugin stays enabled only across a validated payload —
// enable itself re-validates anyway). Receipt must name the
// official catalogue as its source: URL-installed plugins are not
// silently re-sourced.
pub fn community_plugin_catalog_update_report(id string, opts CommunityPluginOptions) CommandResult {
	if !community_plugin_valid_id(id) {
		return plugin_fail('plugin catalog update', 'invalid-id', 'invalid plugin id.\nExample: horneroctl plugin catalog update hornero-pomodoro --dry-run')
	}
	if !opts.dry_run && !opts.yes {
		return plugin_fail('plugin catalog update', 'confirmation-required', 'refusing to update without --yes (preview with --dry-run)')
	}
	root, receipts := community_plugin_roots()
	receipt_path := os.join_path(receipts, '${id}.json')
	destination := os.join_path(root, id)
	if os.is_link(receipt_path) || os.is_link(destination) {
		return plugin_fail('plugin catalog update', 'unsafe-path', 'refusing to follow a symbolic link in the owned plugin paths')
	}
	if !os.is_file(receipt_path) {
		return plugin_fail('plugin catalog update', 'not-installed', 'plugin ${id} is not installed; install it first')
	}
	mut record := json2.decode[CommunityPluginReceipt](os.read_file(receipt_path) or { '' }) or {
		return plugin_fail('plugin catalog update', 'receipt-invalid', 'plugin receipt is malformed; refusing to update unverified data')
	}
	if !community_plugin_receipt_valid(record, id) {
		return plugin_fail('plugin catalog update', 'receipt-invalid', 'plugin receipt does not own the requested plugin id')
	}
	if record.source != plugin_catalog_source {
		return plugin_fail('plugin catalog update', 'not-catalogue-source', 'plugin ${id} was not installed from the official catalogue (source: ${record.source}); refusing to re-source it')
	}
	stage, revision := community_plugin_clone_catalog(opts.expected_revision) or {
		return plugin_fail('plugin catalog update', 'catalogue-unavailable', err.msg())
	}
	defer {
		os.rmdir_all(stage) or {}
	}
	if opts.expected_revision.len > 0 && opts.expected_revision.to_lower() != revision.to_lower() {
		return plugin_fail('plugin catalog update', 'catalogue-changed', 'catalogue changed since it was displayed; refresh the catalogue and review the new version before updating')
	}
	raw := os.read_file(os.join_path(stage, 'catalog.json')) or {
		return plugin_fail('plugin catalog update', 'catalogue-invalid', 'catalogue has no catalog.json')
	}
	mut found := PluginCatalogEntry{}
	for e in plugin_catalog_entries(raw) {
		if e.id == id {
			found = e
		}
	}
	if found.id.len == 0 {
		return plugin_fail('plugin catalog update', 'not-in-catalogue', 'plugin ${id} is no longer in the official catalogue; refusing to guess')
	}
	pkg := os.join_path(stage, found.path)
	if !os.is_dir(pkg) {
		return plugin_fail('plugin catalog update', 'catalogue-invalid', 'catalogue entry path missing: ${found.path}')
	}
	manifest := community_plugin_manifest(pkg) or {
		return plugin_fail('plugin catalog update', 'manifest-invalid', err.msg())
	}
	digest := plugin_payload_sha256(pkg, manifest)
	if found.sha256.len == 0 || digest != found.sha256 {
		return plugin_fail('plugin catalog update', 'hash-mismatch', 'payload hash mismatch for ${id} (catalog ${found.sha256}, computed ${digest}); refusing to update')
	}
	installed_payload_hash := community_plugin_payload_hash(destination)
	if found.version == record.version && record.catalog_sha256 == digest && record.revision == revision && installed_payload_hash == digest {
		return ok_result('plugin catalog update', 'plugin ${id} is already current at catalogue version ${found.version}; nothing to do', {
			'id':       id
			'version':  found.version
			'revision': revision
		})
	}
	if found.version == record.version && installed_payload_hash != digest && record.trusted_hash != installed_payload_hash {
		return plugin_fail('plugin catalog update', 'locally-modified', 'installed payload for ${id} differs from the official catalogue. Trust the current payload explicitly or reinstall the official package before updating')
	}
	if opts.dry_run {
		return ok_result('plugin catalog update', 'would update ${found.name} ${record.version} -> ${found.version} from the official catalogue at ${revision}; hash verified. The current payload is kept for rollback.', {
			'dry_run': 'true'
			'id':      id
			'from':    record.version
			'to':      found.version
			'sha256':  digest
		})
	}
	community_plugin_run_validator(pkg) or {
		return plugin_fail('plugin catalog update', 'validation-failed', err.msg())
	}
	previous := '${destination}.previous'
	old_payload_digest := community_plugin_payload_hash(destination)
	old_trusted_hash := record.trusted_hash
	was_integrity_trusted := community_plugin_trust_state(record, destination) in [
		'official',
		'trusted',
		'signed',
	]
	if os.exists(previous) || os.is_link(previous) {
		os.rmdir_all(previous) or {
			return plugin_fail('plugin catalog update', 'io-failed', 'cannot clear the previous rollback copy')
		}
	}
	if os.is_dir(destination) {
		os.rename(destination, previous) or {
			return plugin_fail('plugin catalog update', 'io-failed', 'cannot preserve the current payload for rollback')
		}
	}
	copy_dir(pkg, destination) or {
		os.rmdir_all(destination) or {}
		if os.is_dir(previous) {
			os.rename(previous, destination) or {}
		}
		return plugin_fail('plugin catalog update', 'io-failed', 'cannot copy validated package: ${err.msg()}')
	}
	old_version := record.version
	enabled_before := record.enabled
	prev_decision := community_plugin_effective_decision(record)
	mut baseline_caps := record.catalog_capabilities
	if record.authorized_capabilities is map[string]json2.Any {
		baseline_caps = record.authorized_capabilities
	}
	escalated := enabled_before && was_integrity_trusted
		&& community_plugin_capabilities_escalated(baseline_caps, found.capabilities)
	record.previous_catalog_sha256 = record.catalog_sha256
	record.previous_catalog_capabilities = record.catalog_capabilities
	record.previous_revision = record.revision
	record.previous_version = record.version
	record.previous_payload_sha256 = old_payload_digest
	record.previous_trusted_hash = old_trusted_hash
	record.schema_version = plugin_receipt_schema_version
	record.install_scope = 'user'
	record.id = found.id
	record.name = found.name
	record.version = found.version
	record.source = plugin_catalog_source
	record.revision = revision
	record.installed_at = time.now().unix_milli().str()
	record.enabled = enabled_before && was_integrity_trusted && !escalated
	record.catalog_sha256 = digest
	record.catalog_capabilities = found.capabilities
	if record.enabled {
		record.user_decision = 'enabled'
		record.authorized_sha256 = digest
		record.authorized_capabilities = found.capabilities
	} else if escalated {
		record.user_decision = 'enabled'
		record.authorized_capabilities = community_plugin_normalize_caps(baseline_caps)
	} else {
		record.user_decision = if prev_decision in ['disabled', 'removed'] {
			prev_decision
		} else {
			'unset'
		}
	}
	tmp := '${receipt_path}.tmp-${time.now().unix_milli()}'
	os.write_file(tmp, json2.encode(record, escape_unicode: true) + '\n') or {
		os.rmdir_all(destination) or {}
		if os.is_dir(previous) { os.rename(previous, destination) or {} }
		return plugin_fail('plugin catalog update', 'io-failed', 'cannot write plugin receipt')
	}
	os.chmod(tmp, 0o600) or {}
	os.rename(tmp, receipt_path) or {
		os.rm(tmp) or {}
		os.rmdir_all(destination) or {}
		if os.is_dir(previous) { os.rename(previous, destination) or {} }
		return plugin_fail('plugin catalog update', 'io-failed', 'cannot save plugin receipt')
	}
	reauth_note := if escalated {
		' New capabilities require explicit re-authorization (`horneroctl plugin enable ${id} --yes`), so the plugin was disabled.'
	} else {
		''
	}
	return ok_result('plugin catalog update', 'updated ${found.name} from ${old_version} to ${found.version} [${found.trust}] from the official catalogue. Previous payload kept for `plugin catalog rollback ${id}`. A running shell applies this without a restart: run `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list). Enabled state is ${if record.enabled {
		'enabled'
	} else {
		'disabled'
	}} (was ${if enabled_before { 'enabled' } else { 'disabled' }}).${reauth_note}', {
		'id':              id
		'from':            old_version
		'version':         found.version
		'revision':        revision
		'sha256':          digest
		'reauth_required': escalated.str()
	})
}

// community_plugin_catalog_rollback_report implements
// `plugin catalog rollback <id>`: restore the payload kept by the
// last update. The kept payload is validated before anything moves;
// rollback consumes the kept copy (a second rollback has nothing to
// restore and says so). Receipt version follows the restored
// manifest; enabled state is preserved.
pub fn community_plugin_catalog_rollback_report(id string, opts CommunityPluginOptions) CommandResult {
	if !community_plugin_valid_id(id) {
		return plugin_fail('plugin catalog rollback', 'invalid-id', 'invalid plugin id.\nExample: horneroctl plugin catalog rollback hornero-pomodoro --dry-run')
	}
	if !opts.dry_run && !opts.yes {
		return plugin_fail('plugin catalog rollback', 'confirmation-required', 'refusing to roll back without --yes (preview with --dry-run)')
	}
	root, receipts := community_plugin_roots()
	receipt_path := os.join_path(receipts, '${id}.json')
	destination := os.join_path(root, id)
	previous := '${destination}.previous'
	if os.is_link(receipt_path) || os.is_link(destination) || os.is_link(previous) {
		return plugin_fail('plugin catalog rollback', 'unsafe-path', 'refusing to follow a symbolic link in the owned plugin paths')
	}
	if !os.is_dir(previous) {
		return plugin_fail('plugin catalog rollback', 'nothing-to-roll-back', 'no previous payload is kept for ${id}; nothing to roll back to')
	}
	if !os.is_file(receipt_path) {
		return plugin_fail('plugin catalog rollback', 'not-installed', 'plugin ${id} has a kept payload but no receipt; refusing to guess ownership')
	}
	mut record := json2.decode[CommunityPluginReceipt](os.read_file(receipt_path) or { '' }) or {
		return plugin_fail('plugin catalog rollback', 'receipt-invalid', 'plugin receipt is malformed; refusing to roll back unverified data')
	}
	if !community_plugin_receipt_valid(record, id) {
		return plugin_fail('plugin catalog rollback', 'receipt-invalid', 'plugin receipt does not own the requested plugin id')
	}
	prev_manifest := community_plugin_manifest(previous) or {
		return plugin_fail('plugin catalog rollback', 'payload-missing', 'kept payload is unreadable: ${err.msg()}')
	}
	prev_version := (prev_manifest['version'] or { json2.Any('') }).str()
	prev_digest := community_plugin_payload_hash(previous)
	if record.source == plugin_catalog_source && (record.previous_payload_sha256.len == 0 || prev_digest != record.previous_payload_sha256) {
		return plugin_fail('plugin catalog rollback', 'hash-mismatch', 'kept payload does not match the previous catalogue hash; refusing to restore unverified data')
	}
	if opts.dry_run {
		return ok_result('plugin catalog rollback', 'would restore ${id} from the kept previous payload (version ${prev_version}); the current payload is discarded', {
			'dry_run': 'true'
			'id':      id
			'to':      prev_version
		})
	}
	community_plugin_run_validator(previous) or {
		return plugin_fail('plugin catalog rollback', 'validation-failed', err.msg())
	}
	staged_current := '${destination}.rollback-current'
	if os.exists(staged_current) || os.is_link(staged_current) {
		return plugin_fail('plugin catalog rollback', 'io-failed', 'cannot safely stage the current payload for rollback')
	}
	if os.is_dir(destination) {
		os.rename(destination, staged_current) or {
			return plugin_fail('plugin catalog rollback', 'io-failed', 'cannot preserve the current payload before rollback')
		}
	}
	os.rename(previous, destination) or {
		if os.is_dir(staged_current) { os.rename(staged_current, destination) or {} }
		return plugin_fail('plugin catalog rollback', 'io-failed', 'cannot restore the kept payload')
	}
	enabled_before := record.enabled
	prev_decision := community_plugin_effective_decision(record)
	record.schema_version = plugin_receipt_schema_version
	record.install_scope = 'user'
	record.version = if record.previous_version.len > 0 {
		record.previous_version
	} else {
		prev_version
	}
	record.revision = record.previous_revision
	record.installed_at = time.now().unix_milli().str()
	record.enabled = enabled_before
	record.user_decision = if enabled_before {
		'enabled'
	} else if prev_decision == 'removed' {
		'removed'
	} else if prev_decision in ['disabled', 'enabled'] {
		'disabled'
	} else {
		'unset'
	}
	record.catalog_sha256 = record.previous_catalog_sha256
	record.catalog_capabilities = record.previous_catalog_capabilities
	record.trusted_hash = record.previous_trusted_hash
	if enabled_before {
		record.authorized_sha256 = prev_digest
		if record.previous_catalog_capabilities is map[string]json2.Any {
			record.authorized_capabilities = record.previous_catalog_capabilities
		} else if 'capabilities' in prev_manifest
			&& prev_manifest['capabilities'] is map[string]json2.Any {
			record.authorized_capabilities = prev_manifest['capabilities']
		} else {
			record.authorized_capabilities = json2.Any(map[string]json2.Any{})
		}
	} else {
		record.authorized_sha256 = ''
		record.authorized_capabilities = json2.Any(map[string]json2.Any{})
	}
	record.previous_catalog_sha256 = ''
	record.previous_catalog_capabilities = json2.Any(map[string]json2.Any{})
	record.previous_revision = ''
	record.previous_version = ''
	record.previous_payload_sha256 = ''
	record.previous_trusted_hash = ''
	tmp := '${receipt_path}.tmp-${time.now().unix_milli()}'
	os.write_file(tmp, json2.encode(record, escape_unicode: true) + '\n') or {
		os.rename(destination, previous) or {}
		if os.is_dir(staged_current) { os.rename(staged_current, destination) or {} }
		return plugin_fail('plugin catalog rollback', 'io-failed', 'cannot write plugin receipt')
	}
	os.chmod(tmp, 0o600) or {}
	os.rename(tmp, receipt_path) or {
		os.rm(tmp) or {}
		os.rename(destination, previous) or {}
		if os.is_dir(staged_current) { os.rename(staged_current, destination) or {} }
		return plugin_fail('plugin catalog rollback', 'io-failed', 'cannot save plugin receipt')
	}
	os.rmdir_all(staged_current) or {}
	return ok_result('plugin catalog rollback', 'rolled back ${id} to the kept previous payload (version ${prev_version}). A running shell applies this without a restart: run `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list). Enabled state unchanged (${if enabled_before {
		'enabled'
	} else {
		'disabled'
	}}).', {
		'id':      id
		'version': prev_version
	})
}
