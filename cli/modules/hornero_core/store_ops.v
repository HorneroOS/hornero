module hornero_core

import os
import x.json2

fn store_guided_install_result(cmd string, app StoreApp, src StoreSource, dry_run bool) CommandResult {
	mut guidance := ''
	if app.id == 'hermes-agent' {
		guidance = 'Hornero Javi/Hermes Assistant is managed natively via `horneroctl assistant setup --dry-run` (then `--yes`).'
	} else if src.backend == 'vendor_repo' {
		guidance = 'Vendor-signed repository (${src.remote}) required for `${src.package_id}`. Review vendor documentation at ${app.homepage} and GPG fingerprint before enabling the pacman repository; HorneroOS never pipes curl directly to shell.'
	} else {
		guidance = 'Guided upstream install for `${app.name}` (`${src.package_id}`): ${src.recommended_reason} Docs: ${app.support_url}. HorneroOS never pipes curl to shell blindly.'
	}
	if !dry_run {
		record_store_audit('install-guided', app.id, src.backend, true, src.package_id)
	}
	return ok_result(cmd, guidance, {
		'id':           app.id
		'backend':      src.backend
		'package_id':   src.package_id
		'guided':       'true'
		'dry_run':      dry_run.str()
		'homepage':     app.homepage
		'support_url':  app.support_url
		'command_line': guidance
	})
}

pub fn store_install_result(opts StoreInstallOptions) CommandResult {
	cmd := 'store install'
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	app := find_catalog_app(cat, opts.id) or {
		return fail_result(cmd, 'application not found in catalog: ${opts.id}')
	}
	src := select_source(app, opts.source) or { return fail_result(cmd, err.msg()) }
	pol := load_store_policy()
	allowed, reason := evaluate_store_policy(app, src, pol, opts.accept_proprietary, opts.allow_aur)
	if !allowed {
		return fail_result_data(cmd, 'blocked by policy: ${reason}', {
			'id':             app.id
			'backend':        src.backend
			'policy_blocked': 'true'
			'policy_reason':  reason
		})
	}
	if !opts.yes && !opts.dry_run {
		return fail_result(cmd, 'refusing to install "${app.id}" without --yes (preview with --dry-run).\nExample: horneroctl store install ${app.id} --dry-run')
	}

	if src.backend == 'guided' || src.backend == 'vendor_repo' {
		return store_guided_install_result(cmd, app, src, opts.dry_run)
	}

	if src.backend == 'webapp' {
		if opts.dry_run {
			return ok_result(cmd, 'Dry run: would register WebApp "${app.name}" (${src.package_id}).',
				{
					'dry_run':    'true'
					'id':         app.id
					'backend':    'webapp'
					'package_id': src.package_id
				})
		}
		entry := webapp_add(WebAppSpec{
			id:   app.id
			name: app.name
			url:  src.package_id
			icon: app.icon
		}) or {
			record_store_audit('install', app.id, 'webapp', false, err.msg())
			return fail_result(cmd, err.msg())
		}
		record_store_audit('install', app.id, 'webapp', true, entry.file_path)
		return ok_result(cmd, 'Installed WebApp "${app.name}" -> ${entry.file_path}', {
			'id':        app.id
			'backend':   'webapp'
			'file_path': entry.file_path
			'wm_class':  entry.wm_class
		})
	}

	if src.backend == 'flatpak' {
		fp := resolve_flatpak_bin()
		if fp.len == 0 && !opts.dry_run {
			return fail_result(cmd, 'flatpak binary not found; install flatpak first')
		}
		scope := if opts.scope == 'system' { 'system' } else { 'user' }
		mut prog := if fp.len > 0 { fp } else { 'flatpak' }
		mut args := ['install', '--${scope}', '-y', 'flathub', src.package_id]
		example_cmd := 'horneroctl store install ${app.id} --yes'
		if scope == 'system' {
			pkexec, elev_err := resolve_pkexec_for_exec(cmd, 'store install', example_cmd,
				opts.dry_run)
			if err_res := elev_err {
				return err_res
			}
			prog, args = build_privileged_exec(pkexec, prog, args)
		}
		rep := run_exec(ExecSpec{
			prog:        prog
			args:        args
			dry_run:     opts.dry_run
			timeout_sec: 300
		})
		if opts.dry_run {
			return ok_result(cmd, 'Dry run: would run ${rep.command_line}', {
				'dry_run':      'true'
				'id':           app.id
				'backend':      'flatpak'
				'package_id':   src.package_id
				'command_line': rep.command_line
			})
		}
		record_store_audit('install', app.id, 'flatpak', rep.ok, rep.command_line)
		if !rep.ok {
			if scope == 'system' {
				if elev_fail := pkexec_failure_result(cmd, example_cmd, rep) {
					return elev_fail
				}
			}
			return fail_result(cmd, 'flatpak install failed (exit ${rep.exit_code}): ${rep.output}')
		}
		return ok_result(cmd, 'Installed ${app.name} (${src.package_id}) via Flatpak (${scope}).', {
			'id':           app.id
			'backend':      'flatpak'
			'package_id':   src.package_id
			'command_line': rep.command_line
		})
	}

	if src.backend == 'arch_native' {
		lock_path := resolve_pacman_lock_path()
		if !opts.dry_run && os.exists(lock_path) {
			return fail_result(cmd, 'pacman database is locked (${lock_path} exists); wait for the active transaction to finish and never delete the lock')
		}
		example_cmd := 'horneroctl store install ${app.id} --yes'
		pkexec, elev_err := resolve_pkexec_for_exec(cmd, 'store install', example_cmd,
			opts.dry_run)
		if err_res := elev_err {
			return err_res
		}
		pacman := pacman_or_fail('store install', opts.dry_run) or {
			return fail_result(cmd, err.msg())
		}
		exec_prog, exec_args := build_privileged_exec(pkexec, pacman, ['-S', '--needed', '--noconfirm',
			src.package_id])
		rep := run_exec(ExecSpec{
			prog:        exec_prog
			args:        exec_args
			dry_run:     opts.dry_run
			timeout_sec: 300
		})
		if opts.dry_run {
			return ok_result(cmd, 'Dry run: would run ${rep.command_line}', {
				'dry_run':      'true'
				'id':           app.id
				'backend':      'arch_native'
				'package_id':   src.package_id
				'command_line': rep.command_line
			})
		}
		record_store_audit('install', app.id, 'arch_native', rep.ok, rep.command_line)
		if !rep.ok {
			if elev_fail := pkexec_failure_result(cmd, example_cmd, rep) {
				return elev_fail
			}
			return fail_result(cmd, 'pacman install failed (exit ${rep.exit_code}): ${rep.output}')
		}
		return ok_result(cmd, 'Installed ${app.name} (${src.package_id}) via pacman.', {
			'id':           app.id
			'backend':      'arch_native'
			'package_id':   src.package_id
			'command_line': rep.command_line
		})
	}

	if src.backend == 'aur' {
		if os.geteuid() == 0 {
			return fail_result(cmd, 'refusing to run AUR helper as root; run as your normal user')
		}
		helper := resolve_aur_helper_bin()
		if helper.len == 0 {
			return fail_result(cmd, 'no AUR helper (yay/paru) found; inspect PKGBUILD at https://aur.archlinux.org/packages/${src.package_id} and build manually with makepkg')
		}
		rep := run_exec(ExecSpec{
			prog:        helper
			args:        ['-S', '--needed', '--noconfirm', src.package_id]
			dry_run:     opts.dry_run
			timeout_sec: 600
		})
		if opts.dry_run {
			return ok_result(cmd, 'Dry run: would run ${rep.command_line} (as non-root user)', {
				'dry_run':      'true'
				'id':           app.id
				'backend':      'aur'
				'package_id':   src.package_id
				'command_line': rep.command_line
			})
		}
		record_store_audit('install', app.id, 'aur', rep.ok, rep.command_line)
		if !rep.ok {
			return fail_result(cmd, 'AUR install failed (exit ${rep.exit_code}): ${rep.output}')
		}
		return ok_result(cmd, 'Installed ${app.name} (${src.package_id}) from AUR.', {
			'id':           app.id
			'backend':      'aur'
			'package_id':   src.package_id
			'command_line': rep.command_line
		})
	}

	if src.backend == 'appimage' {
		return store_appimage_install(app.id, app.name, src.package_id, app.icon, '', opts.dry_run,
			opts.yes)
	}

	return fail_result(cmd, 'backend "${src.backend}" is not installable directly')
}

pub fn store_webapp_list_result() CommandResult {
	items := webapp_list()
	mut lines := []string{}
	for item in items {
		lines << '${item.id}\t${item.name}\t${item.wm_class}${if item.profile_dir.len > 0 {
			'\tprofile=' + item.profile_dir
		} else {
			''
		}}'
	}
	if items.len == 0 {
		lines << 'No Hornero-managed WebApps installed.'
	}
	return ok_result('store webapp list', lines.join('\n'), {
		'count':   items.len.str()
		'webapps': json2.encode(items, escape_unicode: true)
	})
}

pub fn store_webapp_add_result(spec WebAppSpec, dry_run bool, yes bool) CommandResult {
	cmd := 'store webapp add'
	if !yes && !dry_run {
		return fail_result(cmd, 'refusing to create WebApp without --yes (preview with --dry-run).\nExample: horneroctl store webapp add github --name GitHub --url https://github.com --dry-run')
	}
	if dry_run {
		safe_id := validate_app_id(spec.id) or { return fail_result(cmd, err.msg()) }
		return ok_result(cmd, 'Dry run: would create WebApp "${spec.name}" (${spec.url}) for id "${safe_id}".',
			{
				'dry_run':     'true'
				'id':          safe_id
				'url':         spec.url
				'profile_dir': spec.profile_dir
			})
	}
	entry := webapp_add(spec) or { return fail_result(cmd, err.msg()) }
	record_store_audit('webapp-add', entry.id, 'webapp', true, entry.file_path)
	return ok_result(cmd, 'Created WebApp ${entry.file_path}', {
		'id':          entry.id
		'file_path':   entry.file_path
		'wm_class':    entry.wm_class
		'profile_dir': entry.profile_dir
	})
}

pub fn store_webapp_remove_result(id string, dry_run bool, yes bool) CommandResult {
	cmd := 'store webapp remove'
	if !yes && !dry_run {
		return fail_result(cmd, 'refusing to remove WebApp without --yes (preview with --dry-run).\nExample: horneroctl store webapp remove ${id} --dry-run')
	}
	if dry_run {
		safe_id := validate_app_id(id) or { return fail_result(cmd, err.msg()) }
		return ok_result(cmd, 'Dry run: would remove WebApp "${safe_id}" (user browser profiles preserved).',
			{
				'dry_run': 'true'
				'id':      safe_id
			})
	}
	removed := webapp_remove(id) or { return fail_result(cmd, err.msg()) }
	record_store_audit('webapp-remove', id, 'webapp', true, removed)
	return ok_result(cmd, 'Removed WebApp ${removed}', {
		'id':        id
		'file_path': removed
	})
}

pub fn store_remove_result(opts StoreRemoveOptions) CommandResult {
	cmd := 'store remove'
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	app := find_catalog_app(cat, opts.id) or {
		return fail_result(cmd, 'application not found in catalog: ${opts.id}')
	}
	snap := detect_installed_snapshot()
	_, detected_via := app_install_status(app, snap)
	target_backend := if opts.source.len > 0 {
		opts.source
	} else if detected_via.len > 0 {
		detected_via
	} else {
		app.recommended_source
	}
	src := select_source(app, target_backend) or { return fail_result(cmd, err.msg()) }
	if !opts.yes && !opts.dry_run {
		return fail_result(cmd, 'refusing to remove "${app.id}" without --yes (preview with --dry-run).\nExample: horneroctl store remove ${app.id} --dry-run')
	}

	if src.backend == 'webapp' {
		if opts.dry_run {
			return ok_result(cmd, 'Dry run: would remove WebApp "${app.id}" (user browser profiles preserved).',
				{
					'dry_run': 'true'
					'id':      app.id
					'backend': 'webapp'
				})
		}
		removed := webapp_remove(app.id) or {
			record_store_audit('remove', app.id, 'webapp', false, err.msg())
			return fail_result(cmd, err.msg())
		}
		record_store_audit('remove', app.id, 'webapp', true, removed)
		return ok_result(cmd, 'Removed WebApp ${removed} (user config preserved).', {
			'id':        app.id
			'backend':   'webapp'
			'file_path': removed
		})
	}

	if src.backend == 'appimage' {
		return store_appimage_remove_result(app.id, opts.dry_run, opts.yes)
	}

	if src.backend == 'flatpak' {
		fp := resolve_flatpak_bin()
		if fp.len == 0 && !opts.dry_run {
			return fail_result(cmd, 'flatpak binary not found')
		}
		rep := run_exec(ExecSpec{
			prog:        if fp.len > 0 { fp } else { 'flatpak' }
			args:        ['uninstall', '-y', src.package_id]
			dry_run:     opts.dry_run
			timeout_sec: 120
		})
		if opts.dry_run {
			return ok_result(cmd, 'Dry run: would run ${rep.command_line} (user data preserved).',
				{
					'dry_run':      'true'
					'id':           app.id
					'backend':      'flatpak'
					'package_id':   src.package_id
					'command_line': rep.command_line
				})
		}
		record_store_audit('remove', app.id, 'flatpak', rep.ok, rep.command_line)
		if !rep.ok {
			return fail_result(cmd, 'flatpak uninstall failed: ${rep.output}')
		}
		return ok_result(cmd, 'Removed ${app.name} (${src.package_id}) via Flatpak (user data preserved).', {
			'id':           app.id
			'backend':      'flatpak'
			'package_id':   src.package_id
			'command_line': rep.command_line
		})
	}

	if src.backend in ['arch_native', 'vendor_repo', 'aur'] {
		lock_path := resolve_pacman_lock_path()
		if !opts.dry_run && os.exists(lock_path) {
			return fail_result(cmd, 'pacman database is locked (${lock_path} exists)')
		}
		example_cmd := 'horneroctl store remove ${app.id} --yes'
		pkexec, elev_err := resolve_pkexec_for_exec(cmd, 'store remove', example_cmd,
			opts.dry_run)
		if err_res := elev_err {
			return err_res
		}
		pacman := pacman_or_fail('store remove', opts.dry_run) or {
			return fail_result(cmd, err.msg())
		}
		exec_prog, exec_args := build_privileged_exec(pkexec, pacman, ['-R', '--noconfirm',
			src.package_id])
		rep := run_exec(ExecSpec{
			prog:        exec_prog
			args:        exec_args
			dry_run:     opts.dry_run
			timeout_sec: 120
		})
		if opts.dry_run {
			return ok_result(cmd, 'Dry run: would run ${rep.command_line} (user config preserved).',
				{
					'dry_run':      'true'
					'id':           app.id
					'backend':      src.backend
					'package_id':   src.package_id
					'command_line': rep.command_line
				})
		}
		record_store_audit('remove', app.id, src.backend, rep.ok, rep.command_line)
		if !rep.ok {
			if elev_fail := pkexec_failure_result(cmd, example_cmd, rep) {
				return elev_fail
			}
			return fail_result(cmd, 'pacman remove failed: ${rep.output}')
		}
		return ok_result(cmd, 'Removed ${app.name} (${src.package_id}) (user config preserved).', {
			'id':           app.id
			'backend':      src.backend
			'package_id':   src.package_id
			'command_line': rep.command_line
		})
	}

	return fail_result(cmd, 'cannot automatically remove guided app "${app.id}"')
}

pub fn store_update_result(opts StoreUpdateOptions) CommandResult {
	cmd := 'store update'
	if !opts.yes && !opts.dry_run {
		return fail_result(cmd, 'refusing to update packages without --yes (preview with --dry-run).\nExample: horneroctl store update --all --dry-run')
	}
	needs_native := (opts.all || opts.backend == 'arch_native') && opts.backend != 'flatpak'
	if needs_native && !opts.dry_run {
		blocker := upgrade_preflight_blocker()
		if blocker.len > 0 {
			return fail_result(cmd, 'preflight refused: ${blocker}')
		}
	}
	mut commands := []string{}
	// Update Flatpak (per-app or all)
	if opts.backend.len == 0 || opts.backend == 'flatpak' {
		mut fp_args := ['update', '-y']
		if opts.id.len > 0 {
			cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
			app := find_catalog_app(cat, opts.id) or {
				return fail_result(cmd, 'application not found in catalog: ${opts.id}')
			}
			src := select_source(app, 'flatpak') or { return fail_result(cmd, err.msg()) }
			fp_args << src.package_id
		}
		fp := resolve_flatpak_bin()
		if fp.len > 0 || opts.dry_run || opts.backend == 'flatpak' {
			prog := if fp.len > 0 { fp } else { 'flatpak' }
			rep := run_exec(ExecSpec{
				prog:        prog
				args:        fp_args
				dry_run:     opts.dry_run
				timeout_sec: 300
			})
			commands << rep.command_line
			if !opts.dry_run {
				record_store_audit('update', opts.id, 'flatpak', rep.ok, rep.command_line)
				if !rep.ok {
					return fail_result(cmd, 'flatpak update failed: ${rep.output}')
				}
			}
		}
	}
	// Native system update (NEVER partial upgrade; always full `pkexec pacman -Syu`)
	if needs_native {
		example_cmd := if opts.all {
			'horneroctl store update --all --yes'
		} else {
			'horneroctl store update --backend arch_native --yes'
		}
		pkexec, elev_err := resolve_pkexec_for_exec(cmd, 'store update', example_cmd,
			opts.dry_run)
		if err_res := elev_err {
			return err_res
		}
		pacman := pacman_or_fail('store update', opts.dry_run) or {
			return fail_result(cmd, err.msg())
		}
		exec_prog, exec_args := build_privileged_exec(pkexec, pacman, ['-Syu', '--noconfirm'])
		rep := run_exec(ExecSpec{
			prog:        exec_prog
			args:        exec_args
			dry_run:     opts.dry_run
			timeout_sec: 600
		})
		commands << rep.command_line
		if !opts.dry_run {
			record_store_audit('update', '', 'arch_native', rep.ok, rep.command_line)
			if !rep.ok {
				if elev_fail := pkexec_failure_result(cmd, example_cmd, rep) {
					return elev_fail
				}
				return fail_result(cmd, 'pacman system update failed: ${rep.output}')
			}
		}
	}
	if opts.dry_run {
		return ok_result(cmd, 'Dry run: would run ${commands.join('; ')}', {
			'dry_run':      'true'
			'command_line': commands.join('; ')
		})
	}
	return ok_result(cmd, 'Completed update (${commands.join('; ')}).', {
		'command_line': commands.join('; ')
	})
}

pub fn store_launch_result(id string, dry_run bool) CommandResult {
	cmd := 'store launch'
	cat := load_app_catalog() or { return fail_result(cmd, err.msg()) }
	app := find_catalog_app(cat, id) or {
		return fail_result(cmd, 'application not found in catalog: ${id}')
	}
	snap := detect_installed_snapshot()
	installed, via := app_install_status(app, snap)
	if !installed && !dry_run {
		return fail_result(cmd, '"${app.id}" does not appear to be installed')
	}
	effective_via := if via.len > 0 { via } else { app.recommended_source }
	mut prog := ''
	mut args := []string{}
	match effective_via {
		'flatpak' {
			src := select_source(app, 'flatpak') or { return fail_result(cmd, err.msg()) }
			fp := resolve_flatpak_bin()
			prog = if fp.len > 0 { fp } else { 'flatpak' }
			args = ['run', src.package_id]
		}
		'webapp' {
			gl := resolve_gtk_launch_bin()
			prog = if gl.len > 0 { gl } else { 'gtk-launch' }
			args = ['hornero-webapp-${app.id}']
		}
		'appimage' {
			prog = os.join_path(resolve_store_appimages_dir(), '${app.id}.AppImage')
		}
		else {
			gl := resolve_gtk_launch_bin()
			src := select_source(app, effective_via) or { return fail_result(cmd, err.msg()) }
			if gl.len > 0 || dry_run {
				prog = if gl.len > 0 { gl } else { 'gtk-launch' }
				args = [src.package_id]
			} else {
				prog = src.package_id
			}
		}
	}
	line := command_line(prog, args)
	if dry_run {
		return ok_result(cmd, 'Dry run: would launch ${line}', {
			'dry_run':      'true'
			'id':           app.id
			'backend':      effective_via
			'command_line': line
		})
	}
	mut proc := os.new_process(prog)
	proc.set_args(args)
	proc.run()
	return ok_result(cmd, 'Launched ${app.name} (${line}).', {
		'id':           app.id
		'backend':      effective_via
		'command_line': line
	})
}
