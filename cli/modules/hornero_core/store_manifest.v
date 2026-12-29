module hornero_core

import os
import x.json2

pub fn store_manifest_export_result(file string, dry_run bool, yes bool) CommandResult {
	cmd := 'store manifest export'
	if file.trim_space().len == 0 {
		return fail_result(cmd, 'missing output manifest file path')
	}
	if !yes && !dry_run {
		return fail_result(cmd, 'refusing to write manifest without --yes (preview with --dry-run).\nExample: horneroctl store manifest export ./apps.json --dry-run')
	}
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	snap := detect_installed_snapshot()
	pol := load_store_policy()
	mut installed_ids := []string{}
	for a in cat.apps {
		inst, _ := app_install_status(a, snap)
		if inst {
			installed_ids << a.id
		}
	}
	doc := StoreManifestDoc{
		api_version: 'hornero.os/v1'
		kind:        'ApplicationManifest'
		schema:      1
		policy:      StorePolicyDisk{
			allowed_sources:    pol.allowed_sources
			verified_only:      pol.verified_only
			open_source_only:   pol.open_source_only
			aur_policy:         pol.aur_policy
			proprietary_policy: pol.proprietary_policy
		}
		apps:        installed_ids
	}
	encoded := json2.encode(doc, escape_unicode: true) + '\n'
	if dry_run {
		return ok_result(cmd, 'Dry run: would export ${installed_ids.len} app(s) to ${file}.', {
			'dry_run': 'true'
			'file':    file
			'count':   installed_ids.len.str()
		})
	}
	write_file_atomic(file, encoded) or { return fail_result(cmd, err.msg()) }
	return ok_result(cmd, 'Exported ${installed_ids.len} app(s) to ${file}.', {
		'file':  file
		'count': installed_ids.len.str()
	})
}

fn load_and_validate_manifest(file string, cat AppCatalog) !([]string, []string) {
	raw := os.read_file(file) or { return error('cannot read manifest ${file}: ${err.msg()}') }
	decoded := json2.decode[json2.Any](raw) or {
		return error('invalid manifest JSON: ${err.msg()}')
	}
	m := decoded.as_map()
	if j_str(m, 'apiVersion') != 'hornero.os/v1' || j_str(m, 'kind') != 'ApplicationManifest' {
		return error('manifest must have apiVersion=hornero.os/v1 and kind=ApplicationManifest')
	}
	ids := j_str_list(m, 'apps')
	mut valid := []string{}
	mut unknown := []string{}
	for id in ids {
		if _ := find_catalog_app(cat, id) {
			valid << id
		} else {
			unknown << id
		}
	}
	return valid, unknown
}

pub fn store_manifest_import_result(file string) CommandResult {
	cmd := 'store manifest import'
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	valid, unknown := load_and_validate_manifest(file, cat) or {
		return fail_result(cmd, err.msg())
	}
	if unknown.len > 0 {
		return fail_result(cmd, 'manifest contains unknown catalog ids: ${unknown.join(', ')}')
	}
	return ok_result(cmd, 'Validated manifest ${file}: ${valid.len} catalog app(s).', {
		'file':  file
		'count': valid.len.str()
		'apps':  json2.encode(valid, escape_unicode: true)
	})
}

pub fn store_manifest_apply_result(file string, accept_proprietary bool, allow_aur bool, dry_run bool, yes bool) CommandResult {
	cmd := 'store manifest apply'
	if !yes && !dry_run {
		return fail_result(cmd, 'refusing to apply manifest without --yes (preview with --dry-run).\nExample: horneroctl store manifest apply ./apps.json --dry-run')
	}
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	valid, unknown := load_and_validate_manifest(file, cat) or {
		return fail_result(cmd, err.msg())
	}
	if unknown.len > 0 {
		return fail_result(cmd, 'manifest contains unknown catalog ids: ${unknown.join(', ')}')
	}
	snap := detect_installed_snapshot()
	mut already := []string{}
	mut planned := []string{}
	mut installed := []string{}
	mut blocked := []string{}
	for id in valid {
		app := find_catalog_app(cat, id) or { continue }
		is_inst, _ := app_install_status(app, snap)
		if is_inst {
			already << id
			continue
		}
		if dry_run {
			res := store_install_result(StoreInstallOptions{
				id:                 id
				accept_proprietary: accept_proprietary
				allow_aur:          allow_aur
				dry_run:            true
			})
			if res.ok {
				planned << id
			} else {
				blocked << '${id}: ${res.message}'
			}
		} else {
			res := store_install_result(StoreInstallOptions{
				id:                 id
				accept_proprietary: accept_proprietary
				allow_aur:          allow_aur
				yes:                true
			})
			if res.ok {
				installed << id
			} else {
				blocked << '${id}: ${res.message}'
			}
		}
	}
	data := {
		'file':      file
		'dry_run':   dry_run.str()
		'already':   json2.encode(already, escape_unicode: true)
		'planned':   json2.encode(planned, escape_unicode: true)
		'installed': json2.encode(installed, escape_unicode: true)
		'blocked':   json2.encode(blocked, escape_unicode: true)
	}
	if blocked.len > 0 {
		return fail_result_data(cmd, 'manifest apply had blocked/failed items: ${blocked.join('; ')}', data)
	}
	msg := if dry_run {
		'Dry run: ${already.len} already installed, ${planned.len} planned to install.'
	} else {
		'Applied manifest: ${already.len} already installed, ${installed.len} installed.'
	}
	return ok_result(cmd, msg, data)
}

fn load_store_queue() StoreQueueDoc {
	path := resolve_store_queue_file()
	if !os.is_file(path) {
		return StoreQueueDoc{}
	}
	raw := os.read_file(path) or { return StoreQueueDoc{} }
	return json2.decode[StoreQueueDoc](raw) or { StoreQueueDoc{} }
}

fn save_store_queue(q StoreQueueDoc) !string {
	path := resolve_store_queue_file()
	write_file_atomic(path, json2.encode(q, escape_unicode: true) + '\n')!
	return path
}

pub fn store_queue_list_result() CommandResult {
	q := load_store_queue()
	mut lines := []string{}
	for item in q.items {
		lines << '${item.id}\t(${if item.backend.len > 0 { item.backend } else { 'recommended' }})'
	}
	if q.items.len == 0 {
		lines << 'Onboarding queue is empty.'
	}
	return ok_result('store queue list', lines.join('\n'), {
		'path':  resolve_store_queue_file()
		'count': q.items.len.str()
		'items': json2.encode(q.items, escape_unicode: true)
	})
}

pub fn store_queue_add_result(id string, backend string, dry_run bool, yes bool) CommandResult {
	cmd := 'store queue add'
	if !yes && !dry_run {
		return fail_result(cmd, 'refusing to modify queue without --yes (preview with --dry-run)')
	}
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	app := find_catalog_app(cat, id) or {
		return fail_result(cmd, 'application not found in catalog: ${id}')
	}
	if backend.len > 0 {
		_ = select_source(app, backend) or { return fail_result(cmd, err.msg()) }
	}
	mut q := load_store_queue()
	if !q.items.any(it.id == app.id) {
		q.items << StoreQueueItem{
			id:      app.id
			backend: backend
		}
	}
	if dry_run {
		return ok_result(cmd, 'Dry run: would queue "${app.id}" (${q.items.len} item(s) total).', {
			'dry_run': 'true'
			'id':      app.id
			'count':   q.items.len.str()
		})
	}
	path := save_store_queue(q) or { return fail_result(cmd, err.msg()) }
	return ok_result(cmd, 'Queued "${app.id}" in ${path}.', {
		'id':    app.id
		'path':  path
		'count': q.items.len.str()
	})
}

pub fn store_queue_remove_result(id string, dry_run bool, yes bool) CommandResult {
	cmd := 'store queue remove'
	if !yes && !dry_run {
		return fail_result(cmd, 'refusing to modify queue without --yes (preview with --dry-run)')
	}
	mut q := load_store_queue()
	before := q.items.len
	q.items = q.items.filter(it.id != id)
	if q.items.len == before {
		return fail_result(cmd, '"${id}" is not in the store queue')
	}
	if dry_run {
		return ok_result(cmd, 'Dry run: would remove "${id}" from queue.', {
			'dry_run': 'true'
			'id':      id
			'count':   q.items.len.str()
		})
	}
	path := save_store_queue(q) or { return fail_result(cmd, err.msg()) }
	return ok_result(cmd, 'Removed "${id}" from ${path}.', {
		'id':    id
		'path':  path
		'count': q.items.len.str()
	})
}

pub fn store_queue_clear_result(dry_run bool, yes bool) CommandResult {
	cmd := 'store queue clear'
	if !yes && !dry_run {
		return fail_result(cmd, 'refusing to clear queue without --yes (preview with --dry-run)')
	}
	if dry_run {
		return ok_result(cmd, 'Dry run: would clear store queue.', {
			'dry_run': 'true'
			'count':   '0'
		})
	}
	path := save_store_queue(StoreQueueDoc{}) or { return fail_result(cmd, err.msg()) }
	return ok_result(cmd, 'Cleared store queue at ${path}.', {
		'path':  path
		'count': '0'
	})
}

pub fn store_queue_run_result(accept_proprietary bool, allow_aur bool, dry_run bool, yes bool) CommandResult {
	cmd := 'store queue run'
	if !yes && !dry_run {
		return fail_result(cmd, 'refusing to run queue without --yes (preview with --dry-run)')
	}
	q := load_store_queue()
	mut succeeded := []string{}
	mut failed := []string{}
	mut remaining := []StoreQueueItem{}
	for item in q.items {
		res := store_install_result(StoreInstallOptions{
			id:                 item.id
			source:             item.backend
			accept_proprietary: accept_proprietary
			allow_aur:          allow_aur
			dry_run:            dry_run
			yes:                yes
		})
		if res.ok {
			succeeded << item.id
		} else {
			failed << '${item.id}: ${res.message}'
			remaining << item
		}
	}
	if !dry_run {
		save_store_queue(StoreQueueDoc{
			items: remaining
		}) or {}
	}
	data := {
		'dry_run':   dry_run.str()
		'succeeded': json2.encode(succeeded, escape_unicode: true)
		'failed':    json2.encode(failed, escape_unicode: true)
		'remaining': remaining.len.str()
	}
	if failed.len > 0 {
		return fail_result_data(cmd, 'queue run failed for: ${failed.join('; ')}', data)
	}
	return ok_result(cmd, '${if dry_run { 'Dry run: would process' } else { 'Processed' }} ${succeeded.len} queued app(s).',
		data)
}

pub fn store_gui_result(app_id string, dry_run bool) CommandResult {
	cmd := 'store gui'
	// The shell IPC entry requires its target argument (quickshell
	// validates arity), so an omitted app_id is sent as `discover` —
	// the default Hornero Apps view. Without this the desktop launcher
	// (`Exec=horneroctl store gui`) dies with "Too few arguments".
	target := if app_id.trim_space().len > 0 { app_id.trim_space() } else { 'discover' }
	args := ['ipc', 'call', 'apps', 'open', target]
	qs := resolve_store_qs_bin()
	if os.getenv('HORNERO_BYPASS_QUICKSHELL') == '1' || dry_run {
		line := command_line(if qs.len > 0 { qs } else { 'qs' }, args)
		return ok_result(cmd, 'Dry run: would invoke ${line}', {
			'dry_run':      'true'
			'command_line': line
		})
	}
	if qs.len == 0 {
		return fail_result(cmd, 'qs (Quickshell) binary not found on PATH')
	}
	rep := run_exec(ExecSpec{
		prog:        qs
		args:        args
		timeout_sec: 10
	})
	if !rep.ok {
		return fail_result(cmd, 'quickshell IPC failed: ${rep.output}')
	}
	return ok_result(cmd, 'Opened Hornero Apps.', {
		'command_line': rep.command_line
	})
}
