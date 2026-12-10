module hornero_cli

import hornero_core

fn run_shell(args []string, mode hornero_core.RenderMode) int {
	if args.len > 0 && args[0] == 'lock-process' {
		if wants_help(args) {
			print_human(command_help('shell lock-process'))
			return 0
		}
		return run_shell_lock_process(args[1..], mode)
	}
	if args.len > 0 && args[0] == 'preset' {
		if wants_help(args) {
			print_human(command_help('shell preset'))
			return 0
		}
		return run_shell_preset(args[1..], mode)
	}
	opts := parse_shell_cmd(args) or {
		return render_error(hornero_core.err_usage('shell.usage', err.msg()), mode)
	}
	if opts.sub == 'status' {
		return render(hornero_core.shell_status(), mode)
	}
	if opts.sub == 'start' {
		return render(hornero_core.shell_start_report(hornero_core.ShellStartOptions{
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.sub == 'stop' {
		return render(hornero_core.shell_stop_report(hornero_core.ShellStopOptions{
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.sub == 'restart' {
		return render(hornero_core.shell_restart_report(hornero_core.ShellRestartOptions{
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.sub == 'logs' {
		return render(hornero_core.shell_logs_report(hornero_core.ShellLogsOptions{
			lines:   opts.lines
			dry_run: opts.dry_run
		}), mode)
	}
	return render(hornero_core.ipc_report(hornero_core.IpcOptions{
		passthrough: opts.passthrough
		dry_run:     opts.dry_run
	}), mode)
}

fn run_shell_lock_process(args []string, mode hornero_core.RenderMode) int {
	opts := parse_shell_lock_process(args) or {
		return render_error(hornero_core.err_usage('shell.lock-process.usage', err.msg()), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.shell_lock_process_status(), mode)
	}
	if opts.leaf == 'enable' {
		return render(hornero_core.shell_lock_process_enable(hornero_core.ShellLockProcessOptions{
			leaf:    opts.leaf
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	return render(hornero_core.shell_lock_process_disable(hornero_core.ShellLockProcessOptions{
		leaf:    opts.leaf
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_shell_preset(args []string, mode hornero_core.RenderMode) int {
	opts := parse_shell_preset(args) or {
		return render_error(hornero_core.err_usage('shell.preset.usage', err.msg()), mode)
	}
	if opts.leaf == 'current' {
		return render(hornero_core.preset_current_report(), mode)
	}
	if opts.leaf == 'apply' {
		// A typed unknown name is a usage error; recovery fallbacks are not
		// appropriate for explicit user input and must never hide a typo.
		if uerr := hornero_core.preset_unknown_name_error(opts.name) {
			return render_error(uerr, mode)
		}
		return render(hornero_core.preset_apply_report(hornero_core.PresetApplyOptions{
			name:    opts.name
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.full {
		return render(hornero_core.preset_list_full_report(), mode)
	}
	return render(hornero_core.preset_list_report(), mode)
}

fn run_appearance(args []string, mode hornero_core.RenderMode) int {
	if args.len > 0
		&& args[0] in ['theme', 'scheme', 'colors', 'night-mode', 'gtk', 'hyprlock', 'hyprland',
			'chromatic', 'personality', 'fonts'] {
		if wants_help(args) {
			print_human(command_help('appearance ' + args[0]))
			return 0
		}
		if args[0] == 'chromatic' {
			return run_appearance_chromatic(args[1..], mode)
		}
		if args[0] == 'theme' {
			return run_appearance_theme(args[1..], mode)
		}
		if args[0] == 'personality' {
			return run_appearance_personality(args[1..], mode)
		}
		if args[0] == 'fonts' {
			return run_appearance_fonts(args[1..], mode)
		}
		if args[0] == 'colors' {
			return run_appearance_colors(args[1..], mode)
		}
		if args[0] == 'night-mode' {
			return run_appearance_night_mode(args[1..], mode)
		}
		if args[0] == 'gtk' {
			return run_appearance_gtk(args[1..], mode)
		}
		if args[0] == 'hyprlock' {
			return run_appearance_hyprlock(args[1..], mode)
		}
		if args[0] == 'hyprland' {
			return run_appearance_hyprland(args[1..], mode)
		}
		return run_appearance_scheme(args[1..], mode)
	}
	opts := parse_appearance_cmd(args) or {
		return render_error(hornero_core.err_usage('appearance.usage', err.msg()), mode)
	}
	return render(hornero_core.appearance_report(hornero_core.AppearanceOptions{
		action:  opts.sub
		value:   opts.value
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_appearance_chromatic(args []string, mode hornero_core.RenderMode) int {
	if args.len >= 2 && args[0] == 'templates' && wants_help(args) {
		print(command_help('appearance chromatic'))
		return 0
	}
	opts := parse_chromatic(args) or {
		return render_error(hornero_core.err_usage('appearance.chromatic.usage', err.msg()),
			mode)
	}
	deps := hornero_core.default_chromatic_backends()
	reply := match opts.verb {
		'status' { hornero_core.chromatic_status(opts) }
		'analyze' { hornero_core.chromatic_analyze(opts) }
		'preview' { hornero_core.chromatic_preview(opts) }
		'apply' { hornero_core.chromatic_apply(opts, deps) }
		'follow' { hornero_core.chromatic_follow(opts, deps) }
		'rollback' { hornero_core.chromatic_rollback(opts, deps) }
		'history' { hornero_core.chromatic_history(opts) }
		'save' { hornero_core.chromatic_save(opts) }
		'export' { hornero_core.chromatic_export(opts) }
		'import' { hornero_core.chromatic_import(opts) }
		'variants' { hornero_core.chromatic_variants(opts) }
		'off' { hornero_core.chromatic_off(opts, deps) }
		'doctor' { hornero_core.chromatic_doctor(opts) }
		'list' { hornero_core.chromatic_list(opts) }
		'rename' { hornero_core.chromatic_rename(opts) }
		'delete' { hornero_core.chromatic_delete(opts) }
		else {
			match opts.sub {
				'render' { hornero_core.chromatic_templates_render(opts) }
				'check' { hornero_core.chromatic_templates_check(opts) }
				else { hornero_core.chromatic_templates_list(opts) }
			}
		}
	}
	return render_chromatic(reply, mode)
}

// render_chromatic prints one ChromaticReply and returns its exit code.
fn render_chromatic(r hornero_core.ChromaticReply, mode hornero_core.RenderMode) int {
	match mode {
		.json {
			println(r.json)
		}
		.human {
			if r.ok {
				println(r.message)
			} else {
				eprintln('${r.code}: ${r.message}')
			}
		}
		.quiet {}
	}
	return if r.ok { 0 } else { 1 }
}

fn run_appearance_theme(args []string, mode hornero_core.RenderMode) int {
	opts := parse_appearance_theme(args) or {
		return render_error(hornero_core.err_usage('appearance.theme.usage', err.msg()),
			mode)
	}
	if opts.leaf == 'list' {
		if opts.full {
			return render(hornero_core.theme_list_full_report(), mode)
		}
		return render(hornero_core.themes_list_report(), mode)
	}
	if opts.leaf == 'show' {
		return render(hornero_core.theme_show_report(opts.id), mode)
	}
	if opts.leaf == 'get' {
		return render(hornero_core.theme_get_report(hornero_core.ThemeGetOptions{
			dry_run: opts.dry_run
		}), mode)
	}
	if opts.leaf == 'set' {
		return render(hornero_core.theme_set_report(hornero_core.ThemeSetOptions{
			id:      opts.id
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	return render(hornero_core.theme_apply_report(hornero_core.ThemeApplyOptions{
		id:        opts.id
		wallpaper: opts.wallpaper
		dry_run:   opts.dry_run
		yes:       opts.yes
	}), mode)
}

fn run_appearance_personality(args []string, mode hornero_core.RenderMode) int {
	opts := parse_appearance_personality(args) or {
		return render_error(hornero_core.err_usage('appearance.personality.usage', err.msg()),
			mode)
	}
	return render(hornero_core.appearance_personality_report(hornero_core.AppearancePersonalityOptions{
		action:     opts.leaf
		id:         opts.id
		shell_only: opts.shell_only
		dry_run:    opts.dry_run
		yes:        opts.yes
	}), mode)
}

fn run_appearance_fonts(args []string, mode hornero_core.RenderMode) int {
	opts := parse_appearance_fonts(args) or {
		return render_error(hornero_core.err_usage('appearance.fonts.usage', err.msg()), mode)
	}
	return render(hornero_core.appearance_fonts_report(hornero_core.AppearanceFontsOptions{
		action:  opts.leaf
		sans:    opts.sans
		mono:    opts.mono
		size:    opts.size
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_appearance_colors(args []string, mode hornero_core.RenderMode) int {
	opts := parse_appearance_colors(args) or {
		return render_error(hornero_core.err_usage('appearance.colors.usage', err.msg()),
			mode)
	}
	return render(hornero_core.colors_report(hornero_core.ColorsOptions{
		action:  opts.leaf
		value:   opts.value
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_appearance_gtk(args []string, mode hornero_core.RenderMode) int {
	opts := parse_appearance_gtk(args) or {
		return render_error(hornero_core.err_usage('appearance.gtk.usage', err.msg()),
			mode)
	}
	match opts.leaf {
		'list' {
			return render(hornero_core.gtk_list_report(false), mode)
		}
		'icons' {
			return render(hornero_core.gtk_list_report(true), mode)
		}
		'current' {
			return render(hornero_core.gtk_current_report(), mode)
		}
		'current-icon' {
			return render(hornero_core.gtk_current_icon_report(), mode)
		}
		'current-color-scheme' {
			return render(hornero_core.gtk_current_policy_report(), mode)
		}
		'info' {
			return render(hornero_core.gtk_info_report(opts.value), mode)
		}
		'select' {
			return render(hornero_core.gtk_select_report(hornero_core.GtkSelectOptions{
				dry_run: opts.dry_run
				yes:     opts.yes
			}, hornero_core.gtk_stdin_choice), mode)
		}
		'apply' {
			if !opts.yes && !opts.dry_run {
				return render_error(hornero_core.err_usage('appearance.gtk.usage', 'refusing to apply without --yes (preview with --dry-run).\nExample: horneroctl appearance gtk apply Orchis-Dark --dry-run'),
					mode)
			}
			icon := if opts.extra.len > 0 { opts.extra[0] } else { '' }
			policy := if opts.extra.len > 1 { opts.extra[1] } else { '' }
			return render(hornero_core.apply_gtk_theme_native(opts.value, icon, policy,
				opts.dry_run), mode)
		}
		'set-icons' {
			if !opts.yes && !opts.dry_run {
				return render_error(hornero_core.err_usage('appearance.gtk.usage', 'refusing to apply without --yes (preview with --dry-run).\nExample: horneroctl appearance gtk set-icons Papirus-Dark --dry-run'),
					mode)
			}
			return render(hornero_core.appearance_set_icons_native(opts.value, opts.dry_run),
				mode)
		}
		'color-scheme' {
			if !opts.yes && !opts.dry_run {
				return render_error(hornero_core.err_usage('appearance.gtk.usage', 'refusing to apply without --yes (preview with --dry-run).\nExample: horneroctl appearance gtk color-scheme prefer-light --dry-run'),
					mode)
			}
			return render(hornero_core.apply_gtk_color_scheme_native(opts.value, opts.dry_run),
				mode)
		}
		'sync-color-scheme' {
			if !opts.yes && !opts.dry_run {
				return render_error(hornero_core.err_usage('appearance.gtk.usage', 'refusing to sync without --yes (preview with --dry-run).\nExample: horneroctl appearance gtk sync-color-scheme --dry-run'),
					mode)
			}
			return render(hornero_core.sync_gtk_color_scheme_native(opts.dry_run), mode)
		}
		'theme' {
			if !opts.yes && !opts.dry_run {
				return render_error(hornero_core.err_usage('appearance.gtk.usage', 'refusing to apply without --yes (preview with --dry-run).\nExample: horneroctl appearance gtk theme hornero-signal-night --dry-run'),
					mode)
			}
			return render(hornero_core.theme_pack_gtk_apply(opts.value, opts.dry_run),
				mode)
		}
		'auto' {
			if !opts.yes && !opts.dry_run {
				return render_error(hornero_core.err_usage('appearance.gtk.usage', 'refusing to apply without --yes (preview with --dry-run).\nExample: horneroctl appearance gtk auto --dry-run'),
					mode)
			}
			return render(hornero_core.theme_pack_gtk_apply('', opts.dry_run), mode)
		}
		else {
			return render_error(hornero_core.err_usage('appearance.gtk.usage', 'unknown gtk subcommand: ${opts.leaf}.\nRun: horneroctl appearance gtk --help'),
				mode)
		}
	}
}

fn run_appearance_hyprlock(args []string, mode hornero_core.RenderMode) int {
	opts := parse_appearance_hyprlock(args) or {
		return render_error(hornero_core.err_usage('appearance.hyprlock.usage', err.msg()),
			mode)
	}
	if !opts.yes && !opts.dry_run {
		return render_error(hornero_core.err_usage('appearance.hyprlock.usage', 'refusing to regenerate without --yes (preview with --dry-run).\nExample: horneroctl appearance hyprlock --dry-run'),
			mode)
	}
	return render(hornero_core.regenerate_hyprlock_native(opts.wallpaper, opts.dry_run),
		mode)
}

fn run_appearance_hyprland(args []string, mode hornero_core.RenderMode) int {
	opts := parse_appearance_hyprland(args) or {
		return render_error(hornero_core.err_usage('appearance.hyprland.usage', err.msg()),
			mode)
	}
	if !opts.yes && !opts.dry_run {
		return render_error(hornero_core.err_usage('appearance.hyprland.usage', 'refusing to regenerate without --yes (preview with --dry-run).\nExample: horneroctl appearance hyprland --dry-run'),
			mode)
	}
	return render(hornero_core.regenerate_hyprland_native(opts.dry_run), mode)
}

fn run_appearance_night_mode(args []string, mode hornero_core.RenderMode) int {
	opts := parse_appearance_night_mode(args) or {
		return render_error(hornero_core.err_usage('appearance.night-mode.usage', err.msg()),
			mode)
	}
	return render(hornero_core.night_mode_report(hornero_core.NightModeOptions{
		action:          opts.leaf
		dry_run:         opts.dry_run
		yes:             opts.yes
		temperature:     opts.temperature
		day_temp:        opts.day_temp
		night_temp:      opts.night_temp
		schedule:        opts.schedule
		from_min:        opts.from_min
		to_min:          opts.to_min
		has_coords:      opts.has_coords
		lat:             opts.lat
		lon:             opts.lon
		scheduled:       opts.scheduled
		override_action: opts.override_action
	}), mode)
}

fn run_appearance_scheme(args []string, mode hornero_core.RenderMode) int {
	opts := parse_appearance_scheme(args) or {
		return render_error(hornero_core.err_usage('appearance.scheme.usage', err.msg()),
			mode)
	}
	if opts.leaf == 'current' {
		return render(hornero_core.scheme_current_report(), mode)
	}
	return render(hornero_core.scheme_status_report(), mode)
}

fn run_config(args []string, mode hornero_core.RenderMode) int {
	if args.len == 0 {
		return render_error(hornero_core.err_usage('config.usage', 'missing subcommand.\nExample: horneroctl config validate'),
			mode)
	}
	if args[0] == 'snapshot' {
		if wants_help(args) {
			print_human(command_help('config snapshot'))
			return 0
		}
		return run_config_snapshot(args[1..], mode)
	}
	if args[0] == 'default-apps' {
		if wants_help(args) {
			print_human(command_help('config default-apps'))
			return 0
		}
		return run_config_default_apps(args[1..], mode)
	}
	if args[0] == 'refresh-hypr' {
		if wants_help(args) {
			print_human(command_help('config refresh-hypr'))
			return 0
		}
		return run_config_refresh_hypr(args[1..], mode)
	}
	if args[0] == 'materialize' {
		if wants_help(args) {
			print_human(command_help('config materialize'))
			return 0
		}
		return run_config_materialize(args[1..], mode)
	}
	if args[0] == 'export' {
		if wants_help(args) {
			print(command_help('config export'))
			return 0
		}
		return run_config_export(args[1..], mode)
	}
	if args[0] == 'import' {
		if wants_help(args) {
			print(command_help('config import'))
			return 0
		}
		return run_config_import(args[1..], mode)
	}
	if args[0] == 'gui' {
		if wants_help(args) {
			print_human(command_help('config gui'))
			return 0
		}
		return run_config_gui(args[1..], mode)
	}
	match args[0] {
		'paths' {
			return render(hornero_core.config_paths_report(), mode)
		}
		'show' {
			if args.len > 2 {
				return render_error(hornero_core.err_usage('config.usage', 'too many arguments.\nExample: horneroctl config show bar.position'),
					mode)
			}
			if args.len == 2 && args[1].starts_with('-') {
				return render_error(hornero_core.err_usage('config.usage', 'unknown flag: ${args[1]}.\nExample: horneroctl config show bar.position'),
					mode)
			}
			key := if args.len == 2 { args[1] } else { '' }
			return render(hornero_core.config_show_report(key), mode)
		}
		'validate' {
			return render(hornero_core.config_validate_report(), mode)
		}
		else {
			return render_error(hornero_core.err_user('config.unknown', 'unknown config subcommand: ${args[0]}.\nRun: horneroctl config --help'),
				mode)
		}
	}
}

fn run_config_snapshot(args []string, mode hornero_core.RenderMode) int {
	opts := parse_config_snapshot(args) or {
		return render_error(hornero_core.err_usage('config.snapshot.usage', err.msg()),
			mode)
	}
	if opts.leaf == 'list' {
		return render(hornero_core.snapshot_list_report(), mode)
	}
	if opts.leaf == 'create' {
		return render(hornero_core.snapshot_create_report(hornero_core.SnapshotCreateOptions{
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	return render(hornero_core.snapshot_restore_report(hornero_core.SnapshotRestoreOptions{
		id:      opts.id
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

// parse_look_pack_flags reads `--file/--factory/--name <value>` pairs and the
// common --dry-run/--yes flags; positionals are returned separately.
fn parse_look_pack_flags(args []string) !([]string, map[string]string, bool, bool) {
	mut positional := []string{}
	mut vals := map[string]string{}
	mut dry_run := false
	mut yes := false
	mut i := 0
	for i < args.len {
		a := args[i]
		if a in ['--file', '--factory', '--name'] {
			if i + 1 >= args.len {
				return error('${a} needs a value.\nExample: horneroctl config export --file look.json')
			}
			vals[a[2..]] = args[i + 1]
			i += 2
			continue
		}
		if a == '--dry-run' {
			dry_run = true
		} else if a == '--yes' {
			yes = true
		} else if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl config export --file look.json')
		} else {
			positional << a
		}
		i++
	}
	return positional, vals, dry_run, yes
}

fn run_config_export(args []string, mode hornero_core.RenderMode) int {
	positional, vals, dry_run, yes := parse_look_pack_flags(args) or {
		return render_error(hornero_core.err_usage('config.export.usage', err.msg()), mode)
	}
	if positional.len > 0 || dry_run || yes {
		return render_error(hornero_core.err_usage('config.export.usage', 'unexpected argument.\nExample: horneroctl config export --file look.json'),
			mode)
	}
	return render(hornero_core.config_look_export_report(hornero_core.LookPackExportOptions{
		file:    vals['file']
		factory: vals['factory']
		name:    vals['name']
	}), mode)
}

fn run_config_import(args []string, mode hornero_core.RenderMode) int {
	positional, vals, dry_run, yes := parse_look_pack_flags(args) or {
		return render_error(hornero_core.err_usage('config.import.usage', err.msg()), mode)
	}
	if positional.len != 1 || 'file' in vals || 'name' in vals {
		return render_error(hornero_core.err_usage('config.import.usage', 'expected exactly one look pack file.\nExample: horneroctl config import look.json --dry-run'),
			mode)
	}
	return render(hornero_core.config_look_import_report(hornero_core.LookPackImportOptions{
		file:    positional[0]
		factory: vals['factory']
		dry_run: dry_run
		yes:     yes
	}), mode)
}

fn run_config_default_apps(args []string, mode hornero_core.RenderMode) int {
	opts := parse_default_apps_cmd(args) or {
		return render_error(hornero_core.err_usage('default-apps.usage', err.msg()), mode)
	}
	if opts.leaf == 'set' {
		return render(hornero_core.default_apps_set_report(hornero_core.DefaultAppsSetOptions{
			mime:    opts.mime
			app:     opts.app
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	return render(hornero_core.default_apps_list_report(hornero_core.DefaultAppsListOptions{
		dry_run: opts.dry_run
	}), mode)
}

fn run_config_refresh_hypr(args []string, mode hornero_core.RenderMode) int {
	opts := parse_refresh_hypr_cmd(args) or {
		return render_error(hornero_core.err_usage('config.refresh-hypr.usage', err.msg()),
			mode)
	}
	return render(hornero_core.config_refresh_hypr_report(hornero_core.ConfigRefreshHyprOptions{
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_config_materialize(args []string, mode hornero_core.RenderMode) int {
	opts := parse_materialize_cmd(args) or {
		return render_error(hornero_core.err_usage('config.materialize.usage', err.msg()),
			mode)
	}
	return render(hornero_core.materialize_report(hornero_core.MaterializeOptions{
		dest:    opts.dest
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_config_gui(args []string, mode hornero_core.RenderMode) int {
	opts := parse_gui_cmd(args) or {
		return render_error(hornero_core.err_usage('config.gui.usage', err.msg()), mode)
	}
	return render(hornero_core.settings_gui_report(hornero_core.SettingsGuiOptions{
		pane:    opts.pane
		dry_run: opts.dry_run
	}), mode)
}

fn run_hypr(args []string, mode hornero_core.RenderMode) int {
	if args.len > 0 && args[0] in ['animations', 'layout', 'monitors', 'workspace', 'plugins',
		'windows', 'input', 'cursor'] {
		if wants_help(args) {
			print_human(command_help('hypr ' + args[0]))
			return 0
		}
		match args[0] {
			'animations' {
				return run_hypr_animations(args[1..], mode)
			}
			'layout' {
				return run_hypr_layout(args[1..], mode)
			}
			'windows' {
				return run_hypr_windows(args[1..], mode)
			}
			'cursor' {
				return run_hypr_cursor(args[1..], mode)
			}
			'input' {
				return run_hypr_input(args[1..], mode)
			}
			'monitors' {
				return run_hypr_monitors(args[1..], mode)
			}
			'workspace' {
				return run_hypr_workspace(args[1..], mode)
			}
			else {
				return run_hypr_plugins(args[1..], mode)
			}
		}
	}
	if args.len == 0 {
		return render_error(hornero_core.err_usage('hypr.usage', 'missing subcommand.\nExample: horneroctl hypr animations list'),
			mode)
	}
	if wants_help(args) {
		print_human(command_help('hypr'))
		return 0
	}
	return render_error(hornero_core.err_usage('hypr.usage', 'unknown hypr subcommand: ${args[0]}.\nRun: horneroctl hypr --help'),
		mode)
}

fn run_hypr_animations(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hypr_animations(args) or {
		return render_error(hornero_core.err_usage('hypr.animations.usage', err.msg()),
			mode)
	}
	mut profile := opts.profile
	if opts.leaf == 'next' {
		profile = hornero_core.animation_next_profile()
	} else if opts.leaf == 'restore' {
		profile = hornero_core.animation_current_profile()
	}
	match opts.leaf {
		'list' {
			return render(hornero_core.animation_list_report(), mode)
		}
		'current' {
			return render(hornero_core.animation_current_report(), mode)
		}
		else {
			return render(hornero_core.animation_apply_report(hornero_core.AnimationApplyOptions{
				profile:   profile
				dry_run:   opts.dry_run
				yes:       opts.yes
				ephemeral: opts.ephemeral
			}), mode)
		}
	}
}

fn run_hypr_layout(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hypr_layout(args) or {
		return render_error(hornero_core.err_usage('hypr.layout.usage', err.msg()), mode)
	}
	if opts.leaf == 'current' {
		return render(hornero_core.layout_current_report(), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.layout_status_report(), mode)
	}
	mut layout := opts.layout
	if opts.leaf == 'toggle' {
		layout = hornero_core.layout_toggle_value(hornero_core.layout_current_value())
	} else if opts.leaf == 'restore' {
		layout = hornero_core.layout_restore_value()
	}
	return render(hornero_core.layout_apply_report(hornero_core.LayoutApplyOptions{
		layout:    layout
		dry_run:   opts.dry_run
		yes:       opts.yes
		ephemeral: opts.ephemeral
	}), mode)
}

fn run_hypr_monitors(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hypr_monitors(args) or {
		return render_error(hornero_core.err_usage('hypr.monitors.usage', err.msg()),
			mode)
	}
	if opts.leaf == 'list' {
		return render(hornero_core.monitors_list_report(), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.monitors_status_report(), mode)
	}
	return render(hornero_core.monitors_set_report(hornero_core.MonitorsSetOptions{
		mode:    opts.mode
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_hypr_cursor(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hypr_cursor(args) or {
		return render_error(hornero_core.err_usage('hypr.cursor.usage', err.msg()), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.cursor_status_report(), mode)
	}
	if opts.leaf == 'restore' {
		return render(hornero_core.cursor_restore_report(opts.dry_run, opts.yes), mode)
	}
	return render(hornero_core.cursor_set_report(opts.size, opts.dry_run, opts.yes),
		mode)
}

fn run_hypr_windows(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hypr_windows(args) or {
		return render_error(hornero_core.err_usage('hypr.windows.usage', err.msg()), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.windows_status_report(), mode)
	}
	if opts.leaf == 'rules' {
		if opts.rules_action == 'list' {
			return render(hornero_core.windows_rules_list_report(), mode)
		}
		if opts.rules_action == 'add' {
			return render(hornero_core.windows_rules_add_report(hornero_core.WindowsRulesAddOptions{
				match_kind: opts.rule_match
				pattern:    opts.rule_pattern
				effect:     opts.rule_effect
				dry_run:    opts.dry_run
				yes:        opts.yes
			}), mode)
		}
		return render(hornero_core.windows_rules_remove_report(opts.rule_name,
			opts.dry_run, opts.yes), mode)
	}
	mut settings := hornero_core.windows_restore_value()
	if opts.leaf == 'set' {
		// Fill omitted flags from the live/persisted geometry so a
		// single-slider change never resets the other values.
		settings = hornero_core.windows_current_value()
		if opts.gaps_in >= 0 {
			settings.gaps_in = opts.gaps_in
		}
		if opts.gaps_out >= 0 {
			settings.gaps_out = opts.gaps_out
		}
		if opts.border >= 0 {
			settings.border_size = opts.border
		}
		if opts.rounding >= 0 {
			settings.rounding = opts.rounding
		}
		if opts.rounding_power >= 0.0 {
			settings.rounding_power = opts.rounding_power
		}
		if opts.follow_mouse >= 0 {
			settings.follow_mouse = opts.follow_mouse
		}
		if opts.blur >= 0 {
			settings.blur_enabled = opts.blur == 1
		}
		if opts.blur_size >= 0 {
			settings.blur_size = opts.blur_size
		}
		if opts.blur_passes >= 0 {
			settings.blur_passes = opts.blur_passes
		}
		if opts.shadow >= 0 {
			settings.shadow_enabled = opts.shadow == 1
		}
		if opts.shadow_range >= 0 {
			settings.shadow_range = opts.shadow_range
		}
		if opts.active_opacity >= 0.0 {
			settings.active_opacity = opts.active_opacity
		}
		if opts.inactive_opacity >= 0.0 {
			settings.inactive_opacity = opts.inactive_opacity
		}
	}
	return render(hornero_core.windows_apply_report(hornero_core.WindowsApplyOptions{
		settings:  settings
		dry_run:   opts.dry_run
		yes:       opts.yes
		ephemeral: opts.ephemeral
	}), mode)
}

fn run_hypr_input(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hypr_input(args) or {
		return render_error(hornero_core.err_usage('hypr.input.usage', err.msg()), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.input_status_report(), mode)
	}
	mut settings := hornero_core.input_restore_value()
	if opts.leaf == 'set' {
		settings = hornero_core.input_current_value()
		if opts.sensitivity != 999 {
			settings.sensitivity = opts.sensitivity
		}
		if opts.accel_profile.len > 0 {
			settings.accel_profile = opts.accel_profile
		}
		if opts.repeat_rate >= 0 {
			settings.repeat_rate = opts.repeat_rate
		}
		if opts.repeat_delay >= 0 {
			settings.repeat_delay = opts.repeat_delay
		}
		if opts.natural_scroll >= 0 {
			settings.natural_scroll = opts.natural_scroll == 1
		}
		if opts.tap_to_click >= 0 {
			settings.tap_to_click = opts.tap_to_click == 1
		}
	}
	return render(hornero_core.input_apply_report(hornero_core.InputApplyOptions{
		settings:  settings
		dry_run:   opts.dry_run
		yes:       opts.yes
		ephemeral: opts.ephemeral
	}), mode)
}

fn run_hypr_workspace(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hypr_workspace(args) or {
		return render_error(hornero_core.err_usage('hypr.workspace.usage', err.msg()),
			mode)
	}
	return render(hornero_core.workspace_cycle_report(hornero_core.WorkspaceCycleOptions{
		direction: opts.leaf
		dry_run:   opts.dry_run
		yes:       opts.yes
	}), mode)
}

fn run_hypr_plugins(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hypr_plugins(args) or {
		return render_error(hornero_core.err_usage('hypr.plugins.usage', err.msg()), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.plugins_status_report(), mode)
	}
	if opts.leaf == 'install' {
		return render(hornero_core.plugins_install_report(hornero_core.PluginsInstallOptions{
			force:     opts.force
			no_update: opts.no_update
			dry_run:   opts.dry_run
			yes:       opts.yes
		}), mode)
	}
	return render(hornero_core.plugins_list_report(), mode)
}

fn run_displays(args []string, mode hornero_core.RenderMode) int {
	opts := parse_displays_cmd(args) or {
		return render_error(hornero_core.err_usage('displays.usage', err.msg()), mode)
	}
	return match opts.action {
		'status' {
			render(hornero_core.displays_status_report(), mode)
		}
		'persist' {
			render(hornero_core.displays_persist_report(hornero_core.DisplaysPersistOptions{
				spec_json: opts.spec_json
				spec_file: opts.spec_file
				dry_run:   opts.dry_run
				yes:       opts.yes
			}), mode)
		}
		else {
			match opts.profile_sub {
				'list' {
					render(hornero_core.displays_profile_list_report(), mode)
				}
				'show' {
					render(hornero_core.displays_profile_show_report(opts.id), mode)
				}
				'save' {
					render(hornero_core.displays_profile_save_report(hornero_core.DisplaysProfileSaveOptions{
						id:        opts.id
						name:      opts.name
						spec_json: opts.spec_json
						spec_file: opts.spec_file
						dry_run:   opts.dry_run
						yes:       opts.yes
					}), mode)
				}
				'apply' {
					render(hornero_core.displays_profile_apply_report(hornero_core.DisplaysProfileApplyOptions{
						id:      opts.id
						persist: opts.persist
						dry_run: opts.dry_run
						yes:     opts.yes
					}), mode)
				}
				'match' {
					render(hornero_core.displays_profile_match_report(), mode)
				}
				else {
					render(hornero_core.displays_profile_delete_report(hornero_core.DisplaysProfileDeleteOptions{
						id:      opts.id
						dry_run: opts.dry_run
						yes:     opts.yes
					}), mode)
				}
			}
		}
	}
}

fn run_nest(args []string, mode hornero_core.RenderMode) int {
	opts := parse_nest(args) or {
		return render_error(hornero_core.err_usage('nest.usage', err.msg()), mode)
	}
	return match opts.leaf {
		'list' {
			render(hornero_core.nest_list_report(), mode)
		}
		'show' {
			render(hornero_core.nest_show_report(opts.target), mode)
		}
		'export' {
			render(hornero_core.nest_export_report(hornero_core.NestExportOptions{
				file:        opts.target
				id:          opts.id
				name:        opts.name
				author:      opts.author
				description: opts.description
				dry_run:     opts.dry_run
				yes:         opts.yes
			}), mode)
		}
		else {
			render(hornero_core.nest_apply_report(hornero_core.NestApplyOptions{
				target:  opts.target
				dry_run: opts.dry_run
				yes:     opts.yes
			}), mode)
		}
	}
}
