module hornero_core

import os
import x.json2

pub fn profile_revert_result(opts ProfileRevertOptions) CommandResult {
	cmd := 'profile revert'
	target := if opts.to.len > 0 { opts.to } else { 'previous' }
	if target !in ['previous', 'baseline'] {
		return fail_result(cmd, 'invalid --to target "${target}" (expected: previous or baseline).\nExample: horneroctl profile revert --to previous --dry-run')
	}
	if !opts.yes && !opts.dry_run {
		return fail_result(cmd, 'reverting to "${target}" requires --yes (preview with --dry-run).\nExample: horneroctl profile revert --to ${target} --dry-run')
	}
	dir := resolve_profile_dir_for_id(target)
	p := read_profile_from_dir(dir) or {
		return fail_result(cmd, 'no ${target} snapshot available to revert to.')
	}
	if opts.dry_run {
		live := capture_live_system_state()
		changes, will_restart_pw, hw_missing, missing_apps := compute_profile_diff(p,
			dir, live, p.domains)
		return ok_result(cmd, 'Dry run: would revert to "${target}" (${changes.len} change(s), restart_pipewire=${will_restart_pw && !opts.no_restart_pipewire}). Nothing was changed.',
			{
				'dry_run':               'true'
				'id':                    target
				'changes_count':         '${changes.len}'
				'changes':               json2.encode(changes, escape_unicode: true)
				'will_restart_pipewire': (will_restart_pw && !opts.no_restart_pipewire).str()
				'hardware_missing':      json2.encode(hw_missing, escape_unicode: true)
				'missing_apps':          json2.encode(missing_apps, escape_unicode: true)
			})
	}
	return apply_loaded_profile(p, dir, p.domains, opts.no_restart_pipewire, false, 'revert')
}

pub fn profile_delete_result(id string, dry_run bool, yes bool) CommandResult {
	cmd := 'profile delete'
	if !valid_profile_id(id) {
		return fail_result(cmd, 'invalid profile id: ${id}.\nExample: horneroctl profile delete music-prod --dry-run')
	}
	if id == 'baseline' || id == 'previous' {
		return fail_result(cmd, 'refusing to delete protected snapshot "${id}".')
	}
	if !yes && !dry_run {
		return fail_result(cmd, 'deleting profile "${id}" requires --yes (preview with --dry-run).\nExample: horneroctl profile delete ${id} --dry-run')
	}
	dir := resolve_profile_dir_for_id(id)
	if !os.is_file(os.join_path(dir, 'profile.json')) {
		return fail_result(cmd, 'profile not found: ${id}.\nRun: horneroctl profile list')
	}
	if dry_run {
		return ok_result(cmd, 'Dry run: would delete profile "${id}" at ${dir}. Nothing was removed.',
			{
				'dry_run': 'true'
				'id':      id
				'path':    dir
			})
	}
	os.rmdir_all(dir) or {
		return fail_result(cmd, 'cannot delete ${dir}: ${err.msg()}')
	}
	if read_active_profile_id() == id {
		os.rm(profile_active_file()) or {}
	}
	return ok_result(cmd, 'Deleted profile "${id}".', {
		'id':   id
		'path': dir
	})
}

pub fn profile_launch_apps_result(id string, app_filter string, dry_run bool, yes bool) CommandResult {
	cmd := 'profile launch-apps'
	if !valid_profile_id(id) {
		return fail_result(cmd, 'invalid profile id: ${id}.\nExample: horneroctl profile launch-apps music-prod --dry-run')
	}
	if !yes && !dry_run {
		return fail_result(cmd, 'launching companion apps for "${id}" requires --yes (preview with --dry-run).\nExample: horneroctl profile launch-apps ${id} --dry-run')
	}
	dir := resolve_profile_dir_for_id(id)
	p := read_profile_from_dir(dir) or {
		return fail_result(cmd, 'profile not found: ${id}.\nRun: horneroctl profile list')
	}
	live_apps, _, _ := evaluate_profile_apps(p.apps, profile_running_proc_names())
	mut targets := []ProfileAppLive{}
	if app_filter.len > 0 {
		for a in live_apps {
			if a.id == app_filter {
				targets << a
				break
			}
		}
		if targets.len == 0 {
			return fail_result(cmd, 'app "${app_filter}" is not in profile "${id}".')
		}
	} else {
		targets = live_apps.clone()
	}
	mut commands := []string{}
	mut to_launch := []ProfileAppLive{}
	mut skipped_apps := []string{}
	for a in targets {
		if a.running {
			skipped_apps << '${a.id} (already running)'
			continue
		}
		if !a.installed {
			skipped_apps << '${a.id} (not installed)'
			continue
		}
		prog, args := build_detached_launch_cmd(a.exec)
		commands << command_line(prog, args)
		to_launch << a
	}
	if dry_run {
		mut app_ids := []string{}
		for a in to_launch {
			app_ids << a.id
		}
		return ok_result(cmd, 'Dry run: would launch ${to_launch.len} app(s): ${if commands.len > 0 {
			commands.join('; ')
		} else {
			'(none)'
		}}.',
			{
				'dry_run':  'true'
				'id':       id
				'apps':     json2.encode(app_ids, escape_unicode: true)
				'commands': json2.encode(commands, escape_unicode: true)
				'skipped':  json2.encode(skipped_apps, escape_unicode: true)
			})
	}
	mut launched := []string{}
	mut exec_cmds := []string{}
	mut warnings := []string{}
	for a in to_launch {
		ok, cmd_line, warn := launch_app_detached(a)
		if cmd_line.len > 0 {
			exec_cmds << cmd_line
		}
		if ok {
			launched << a.id
		} else if warn.len > 0 {
			warnings << warn
		}
	}
	mut msg := 'Launched ${launched.len} app(s) for profile "${id}"'
	if launched.len > 0 {
		msg += ': ${launched.join(', ')}'
	}
	if skipped_apps.len > 0 {
		msg += '. Skipped: ${skipped_apps.join(', ')}'
	}
	if warnings.len > 0 {
		msg += '. Warnings: ${warnings.join('; ')}'
	}
	return ok_result(cmd, msg, {
		'id':       id
		'launched': json2.encode(launched, escape_unicode: true)
		'skipped':  json2.encode(skipped_apps, escape_unicode: true)
		'commands': json2.encode(exec_cmds, escape_unicode: true)
		'warnings': json2.encode(warnings, escape_unicode: true)
	})
}

pub fn profile_export_result(id string, file string, portable bool, dry_run bool, yes bool) CommandResult {
	cmd := 'profile export'
	if !valid_profile_id(id) {
		return fail_result(cmd, 'invalid profile id: ${id}.\nExample: horneroctl profile export music-prod ./music-prod.json --dry-run')
	}
	if file.len == 0 {
		return fail_result(cmd, 'missing output file path.\nExample: horneroctl profile export ${id} ./${id}.json --dry-run')
	}
	if !yes && !dry_run {
		return fail_result(cmd, 'exporting profile "${id}" to ${file} requires --yes (preview with --dry-run).\nExample: horneroctl profile export ${id} ${file} --dry-run')
	}
	dir := resolve_profile_dir_for_id(id)
	mut p := read_profile_from_dir(dir) or {
		return fail_result(cmd, 'profile not found: ${id}.\nRun: horneroctl profile list')
	}
	if portable {
		p.hostname = ''
	}
	pw_files := read_profile_dropin_files(dir, false, p.audio.pipewire_dropins)
	jack_files := read_profile_dropin_files(dir, true, p.audio.jack_dropins)
	if dry_run {
		return ok_result(cmd, 'Dry run: would export profile "${id}" (portable=${portable}, ${pw_files.len + jack_files.len} embedded drop-in(s)) to ${file}. Nothing was written.',
			{
				'dry_run':  'true'
				'id':       id
				'file':     file
				'portable': portable.str()
			})
	}
	bundle := WorkspaceProfileBundle{
		api_version:           profile_api_version
		kind:                  profile_bundle_kind
		portable:              portable
		profile:               p
		pipewire_dropin_files: pw_files
		jack_dropin_files:     jack_files
	}
	write_file_atomic(file, json2.encode(bundle, escape_unicode: true) + '\n') or {
		return fail_result(cmd, 'cannot write ${file}: ${err.msg()}')
	}
	return ok_result(cmd, 'Exported profile "${id}" to ${file} (portable=${portable}).', {
		'id':       id
		'file':     file
		'portable': portable.str()
	})
}

fn valid_dropin_filename(name string) bool {
	return name.len > 5 && name.ends_with('.conf') && !name.contains('/') && !name.contains('..')
		&& !name.contains('\x00')
}

pub fn profile_import_result(file string, new_id string, dry_run bool, yes bool) CommandResult {
	cmd := 'profile import'
	if file.len == 0 {
		return fail_result(cmd, 'missing bundle file path.\nExample: horneroctl profile import ./music-prod.json --dry-run')
	}
	if !os.is_file(file) {
		return fail_result(cmd, 'bundle file not found: ${file}')
	}
	raw := os.read_file(file) or {
		return fail_result(cmd, 'cannot read ${file}: ${err.msg()}')
	}
	bundle := json2.decode[WorkspaceProfileBundle](raw) or {
		return fail_result(cmd, 'invalid profile bundle JSON in ${file}: ${err.msg()}')
	}
	if bundle.api_version != profile_api_version || bundle.kind != profile_bundle_kind {
		return fail_result(cmd, 'unsupported bundle api_version/kind in ${file} (expected ${profile_api_version} / ${profile_bundle_kind})')
	}
	target_id := if new_id.len > 0 { new_id } else { bundle.profile.id }
	if !valid_profile_id(target_id) {
		return fail_result(cmd, 'invalid profile id "${target_id}".\nExample: horneroctl profile import ${file} --id my-profile --yes')
	}
	if target_id in profile_reserved_ids {
		return fail_result(cmd, '"${target_id}" is a reserved snapshot name; pass --id <new-id>.')
	}
	for fname, _ in bundle.pipewire_dropin_files {
		if !valid_dropin_filename(fname) {
			return fail_result(cmd, 'unsafe PipeWire drop-in filename in bundle: ${fname}')
		}
	}
	for fname, _ in bundle.jack_dropin_files {
		if !valid_dropin_filename(fname) {
			return fail_result(cmd, 'unsafe JACK drop-in filename in bundle: ${fname}')
		}
	}
	if !yes && !dry_run {
		return fail_result(cmd, 'importing profile "${target_id}" requires --yes (preview with --dry-run).\nExample: horneroctl profile import ${file} --dry-run')
	}
	target_dir := resolve_profile_dir_for_id(target_id)
	if dry_run {
		return ok_result(cmd, 'Dry run: would import profile "${target_id}" into ${target_dir}. Nothing was written.',
			{
				'dry_run': 'true'
				'id':      target_id
				'path':    target_dir
				'file':    file
			})
	}
	mut p := bundle.profile
	p.id = target_id
	if p.name.len == 0 {
		p.name = target_id
	}
	if p.domains.len == 0 {
		p.domains = profile_all_domains.clone()
	}
	p.updated_at = profile_iso_now()
	if p.created_at.len == 0 {
		p.created_at = p.updated_at
	}
	write_profile_dir(target_dir, p, bundle.pipewire_dropin_files, bundle.jack_dropin_files) or {
		return fail_result(cmd, 'cannot materialize imported profile "${target_id}": ${err.msg()}')
	}
	return ok_result(cmd, 'Imported profile "${target_id}" into ${target_dir}.', {
		'id':   target_id
		'path': target_dir
		'file': file
	})
}
