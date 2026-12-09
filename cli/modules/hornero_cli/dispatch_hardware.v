module hornero_cli

import hornero_core

fn run_hardware(args []string, mode hornero_core.RenderMode) int {
	if args.len == 0 {
		return render_error(hornero_core.err_usage('hardware.usage', 'missing subcommand.\nExample: horneroctl hardware brightness status'),
			mode)
	}
	group := args[0]
	if group !in ['brightness', 'battery', 'mic', 'keyboard', 'network', 'bluetooth', 'rollcall'] {
		return render_error(hornero_core.err_usage('hardware.usage', 'unknown hardware group: ${group}.\nRun: horneroctl hardware --help'),
			mode)
	}
	if wants_help(args) {
		print_human(command_help('hardware ' + group))
		return 0
	}
	match group {
		'brightness' {
			return run_hardware_brightness(args[1..], mode)
		}
		'battery' {
			return run_hardware_battery(args[1..], mode)
		}
		'mic' {
			return run_hardware_mic(args[1..], mode)
		}
		'keyboard' {
			return run_hardware_keyboard(args[1..], mode)
		}
		'bluetooth' {
			return run_hardware_bluetooth(args[1..], mode)
		}
		'rollcall' {
			return run_hardware_rollcall(args[1..], mode)
		}
		else {
			return run_hardware_network(args[1..], mode)
		}
	}
}

fn run_hardware_rollcall(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hardware_rollcall(args) or {
		return render_error(hornero_core.err_usage('hardware.rollcall.usage', err.msg()),
			mode)
	}
	return render(hornero_core.hardware_rollcall_result(hornero_core.RollcallOptions{
		categories: opts.categories
		list_only:  opts.list_only
		markdown:   opts.markdown
		json_mode:  opts.json_mode || mode == .json
	}), mode)
}

fn run_bluetooth(args []string, mode hornero_core.RenderMode) int {
	return run_hardware_bluetooth(args, mode)
}

fn run_hardware_bluetooth(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hardware_bluetooth(args) or {
		return render_error(hornero_core.err_usage('hardware.bluetooth.usage', err.msg()),
			mode)
	}
	match opts.leaf {
		'doctor' {
			return render(hornero_core.bluetooth_doctor_result(), mode)
		}
		'status' {
			return render(hornero_core.bluetooth_status_report(hornero_core.BluetoothStatusOptions{
				dry_run: opts.dry_run
			}), mode)
		}
		'devices' {
			return render(hornero_core.bluetooth_devices_report(hornero_core.BluetoothDevicesOptions{
				dry_run: opts.dry_run
			}), mode)
		}
		'power' {
			return render(hornero_core.bluetooth_power_report(hornero_core.BluetoothPowerOptions{
				action:  opts.action
				dry_run: opts.dry_run
				yes:     opts.yes
			}), mode)
		}
		'agent-respond' {
			return render(hornero_core.bluetooth_agent_respond_report(hornero_core.BluetoothAgentRespondOptions{
				id:      opts.request_id
				action:  opts.action
				pin:     opts.pin
				dry_run: opts.dry_run
				yes:     opts.yes
			}), mode)
		}
		else {
			return render(hornero_core.bluetooth_restart_report(hornero_core.BluetoothRestartOptions{
				dry_run: opts.dry_run
				yes:     opts.yes
			}), mode)
		}
	}
}

fn run_hardware_brightness(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hardware_brightness(args) or {
		return render_error(hornero_core.err_usage('hardware.brightness.usage', err.msg()),
			mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.brightness_status_report(hornero_core.BrightnessStatusOptions{
			display: opts.display
			dry_run: opts.dry_run
		}), mode)
	}
	if opts.temp {
		amount := if opts.leaf == 'set' { opts.value } else { opts.step }
		return render(hornero_core.brightness_temp_report(hornero_core.BrightnessTempOptions{
			op:      opts.leaf
			value:   amount
			display: opts.display
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.leaf == 'set' {
		return render(hornero_core.brightness_set_report(hornero_core.BrightnessSetOptions{
			value:   opts.value
			display: opts.display
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	return render(hornero_core.brightness_adjust_report(hornero_core.BrightnessAdjustOptions{
		dir:     opts.leaf
		step:    opts.step
		display: opts.display
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_hardware_battery(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hardware_battery(args) or {
		return render_error(hornero_core.err_usage('hardware.battery.usage', err.msg()),
			mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.battery_status_report(hornero_core.BatteryStatusOptions{
			dry_run: opts.dry_run
		}), mode)
	}
	return render(hornero_core.battery_monitor_report(hornero_core.BatteryMonitorOptions{
		low:      opts.low
		crit:     opts.crit
		interval: opts.interval
		daemon:   opts.daemon
		dry_run:  opts.dry_run
		yes:      opts.yes
	}), mode)
}

fn run_hardware_mic(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hardware_mic(args) or {
		return render_error(hornero_core.err_usage('hardware.mic.usage', err.msg()), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.mic_status_report(hornero_core.MicStatusOptions{
			dry_run: opts.dry_run
		}), mode)
	}
	return render(hornero_core.mic_toggle_report(hornero_core.MicToggleOptions{
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_hardware_keyboard(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hardware_keyboard(args) or {
		return render_error(hornero_core.err_usage('hardware.keyboard.usage', err.msg()),
			mode)
	}
	if opts.leaf == 'keymap' {
		return render(hornero_core.keyboard_keymap_result(), mode)
	}
	if opts.leaf == 'settings' {
		return render(hornero_core.keyboard_settings_report(hornero_core.KeyboardSettingsOptions{
			dry_run: opts.dry_run
		}), mode)
	}
	if opts.leaf == 'keys' {
		return render(hornero_core.keyboard_keys_report(hornero_core.KeyboardKeysOptions{
			category: opts.category
			search:   opts.search
			dry_run:  opts.dry_run
		}), mode)
	}
	if opts.leaf == 'rebind' {
		if opts.rebind_action == 'status' {
			return render(hornero_core.keyboard_rebind_status_report(), mode)
		}
		if opts.rebind_action == 'list' {
			return render(hornero_core.keyboard_rebind_list_report(), mode)
		}
		if opts.rebind_action == 'undo' {
			return render(hornero_core.keyboard_rebind_undo_report(opts.dry_run, opts.yes),
				mode)
		}
		if opts.rebind_action == 'reset' {
			return render(hornero_core.keyboard_rebind_reset_report(opts.dry_run,
				opts.yes), mode)
		}
		return render(hornero_core.keyboard_rebind_set_report(hornero_core.RebindSetOptions{
			old_combo: opts.old_combo
			new_combo: opts.new_combo
			swap:      opts.swap
			dry_run:   opts.dry_run
			yes:       opts.yes
		}), mode)
	}
	if opts.layout_list {
		return render(hornero_core.keyboard_layout_list_report(opts.dry_run), mode)
	}
	if opts.layout_restore {
		return render(hornero_core.keyboard_layout_restore_report(opts.dry_run,
			opts.yes), mode)
	}
	if opts.layout_set.len > 0 {
		return render(hornero_core.keyboard_layout_set_report(hornero_core.LayoutSetOptions{
			layouts: opts.layout_set
			variant: opts.layout_variant
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	mode_name := if opts.get {
		'get'
	} else if opts.current {
		'current'
	} else {
		'toggle'
	}
	return render(hornero_core.keyboard_layout_report(hornero_core.KeyboardLayoutOptions{
		mode:    mode_name
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_hardware_network(args []string, mode hornero_core.RenderMode) int {
	opts := parse_hardware_network(args) or {
		return render_error(hornero_core.err_usage('hardware.network.usage', err.msg()),
			mode)
	}
	return render(hornero_core.network_status_report(hornero_core.NetworkStatusOptions{
		timeout: opts.timeout
		dry_run: opts.dry_run
	}), mode)
}

fn run_welcome(args []string, mode hornero_core.RenderMode) int {
	opts := parse_welcome(args) or {
		return render_error(hornero_core.err_usage('welcome.usage', err.msg()), mode)
	}
	match opts.leaf {
		'status' {
			return render(hornero_core.welcome_status_report(), mode)
		}
		'set-show-on-login' {
			value := hornero_core.welcome_parse_cli_bool(opts.value) or {
				return render_error(hornero_core.err_usage('welcome.usage', 'invalid value: ${opts.value} (use true|false).\nExample: horneroctl welcome set-show-on-login false --dry-run'),
					mode)
			}
			return render(hornero_core.welcome_set_show_report(hornero_core.WelcomeSetOptions{
				value:   value
				dry_run: opts.dry_run
				yes:     opts.yes
			}), mode)
		}
		'mark-seen' {
			return render(hornero_core.welcome_mark_seen_report(hornero_core.WelcomeSeenOptions{
				revision: opts.revision
				dry_run:  opts.dry_run
				yes:      opts.yes
			}), mode)
		}
		'open' {
			return render(hornero_core.welcome_open_report(hornero_core.WelcomeOpenOptions{
				page:    opts.value
				dry_run: opts.dry_run
			}), mode)
		}
		'reset' {
			return render(hornero_core.welcome_reset_report(opts.dry_run, opts.yes), mode)
		}
		'preview-tx' {
			p := opts.preview_tx
			return render(hornero_core.welcome_preview_tx_report(hornero_core.WelcomePreviewTxOptions{
				action:          p.action
				payload:         p.payload
				theme_id:        p.theme_id
				theme_mode:      p.theme_mode
				wallpaper_path:  p.wallpaper_path
				layout_preset:   p.layout_preset
				chromatic:       p.chromatic
				personality:     p.personality
				experience_mode: p.experience_mode
				tx_id:           p.tx_id
				dry_run:         p.dry_run
				yes:             p.yes
			}), mode)
		}
		else {
			return render_error(hornero_core.err_usage('welcome.usage', 'unknown welcome leaf.\nExample: horneroctl welcome status'),
				mode)
		}
	}
}

fn run_mode(args []string, mode hornero_core.RenderMode) int {
	opts := parse_mode(args) or {
		return render_error(hornero_core.err_usage('mode.usage', err.msg()), mode)
	}
	return render(hornero_core.mode_report(hornero_core.ModeOptions{
		action:  opts.action
		mode:    opts.mode
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_wallpaper(args []string, mode hornero_core.RenderMode) int {
	opts := parse_wallpaper_cmd(args) or {
		return render_error(hornero_core.err_usage('wallpaper.usage', err.msg()), mode)
	}
	match opts.action {
		'discover' {
			return render(hornero_core.wallpaper_discover_report(hornero_core.WallpaperDiscoverOptions{
				query:     opts.query
				source:    opts.source
				limit:     opts.limit
				min_width: opts.min_width
				color:     opts.color
				page:      opts.page
				offset:    opts.offset
				no_cache:  opts.no_cache
				dry_run:   opts.dry_run
			}), mode)
		}
		'download' {
			return render(hornero_core.wallpaper_download_report(hornero_core.WallpaperDownloadOptions{
				url:     opts.path
				name:    opts.name
				dest:    opts.dest
				dry_run: opts.dry_run
				yes:     opts.yes
			}), mode)
		}
		'thumb' {
			return render(hornero_core.wallpaper_thumb_report(hornero_core.WallpaperThumbOptions{
				url:     opts.path
				dry_run: opts.dry_run
			}), mode)
		}
		else {
			return render(hornero_core.wallpaper_report(hornero_core.WallpaperOptions{
				action:  opts.action
				path:    opts.path
				dry_run: opts.dry_run
				yes:     opts.yes
			}), mode)
		}
	}
}

fn run_audio(args []string, mode hornero_core.RenderMode) int {
	opts := parse_audio_cmd(args) or {
		return render_error(hornero_core.err_usage('audio.usage', err.msg()), mode)
	}
	return render(hornero_core.audio_eq_report(hornero_core.AudioEqOptions{
		action:  opts.action
		preset:  opts.preset
		band:    opts.band
		gain_db: opts.gain_db
		balance: opts.balance
		mono:    opts.mono
		force:   opts.force
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_capture(args []string, mode hornero_core.RenderMode) int {
	opts := parse_capture_cmd(args) or {
		return render_error(hornero_core.err_usage('capture.usage', err.msg()), mode)
	}
	match opts.group {
		'status' {
			return render(hornero_core.capture_status_report(), mode)
		}
		'ocr' {
			return render(hornero_core.capture_ocr_report(hornero_core.CaptureOcrOptions{
				lang:    opts.lang
				file:    opts.file
				region:  opts.region
				dry_run: opts.dry_run
				yes:     opts.yes
			}), mode)
		}
		'ocr-langs' {
			return render(hornero_core.capture_ocr_langs_report(hornero_core.CaptureOcrLangsOptions{
				action: opts.leaf
			}), mode)
		}
		'color' {
			return render(hornero_core.capture_color_report(hornero_core.CaptureColorOptions{
				format:  opts.format
				dry_run: opts.dry_run
				yes:     opts.yes
			}), mode)
		}
		'screenshot' {
			if opts.fullscreen && opts.region {
				return render_error(hornero_core.err_usage('capture.usage',
					'--fullscreen and --region are alternatives.\nExample: horneroctl capture screenshot --fullscreen --dry-run'), mode)
			}
			return render(hornero_core.screenshot_report(hornero_core.ScreenshotOptions{
				region:  opts.region
				output:  opts.output
				dry_run: opts.dry_run
				yes:     opts.yes
			}), mode)
		}
		'record' {
			match opts.leaf {
				'start' {
					return render(hornero_core.record_start_report(hornero_core.RecordStartOptions{
						region:  opts.region
						sound:   opts.sound
						fps:     opts.fps
						dry_run: opts.dry_run
						yes:     opts.yes
					}), mode)
				}
				'stop' {
					return render(hornero_core.record_stop_report(hornero_core.RecordStopOptions{
						dry_run: opts.dry_run
						yes:     opts.yes
					}), mode)
				}
				else {
					return render(hornero_core.record_pause_report(hornero_core.RecordPauseOptions{
						dry_run: opts.dry_run
						yes:     opts.yes
					}), mode)
				}
			}
		}
		else {
			return render(hornero_core.clipboard_report(hornero_core.ClipboardOptions{
				backend: opts.backend
				dry_run: opts.dry_run
			}), mode)
		}
	}
}

fn run_apps(args []string, mode hornero_core.RenderMode) int {
	if args.len > 0 && args[0] in apps_verbs {
		if wants_help(args) {
			print_human(command_help('apps ' + args[0]))
			return 0
		}
	}
	opts := parse_apps_cmd(args) or {
		return render_error(hornero_core.err_usage('apps.usage', err.msg()), mode)
	}
	match opts.verb {
		'files' {
			fopts := parse_apps_files(opts.rest) or {
				return render_error(hornero_core.err_usage('apps.files.usage', err.msg()),
					mode)
			}
			return render(hornero_core.files_report(hornero_core.FilesOptions{
				path:    fopts.path
				info:    fopts.info
				dry_run: fopts.dry_run
			}), mode)
		}
		'terminal-file' {
			topts := parse_apps_terminal_file(opts.rest) or {
				return render_error(hornero_core.err_usage('apps.terminal-file.usage',
					err.msg()), mode)
			}
			return render(hornero_core.terminal_file_report(hornero_core.TerminalFileOptions{
				path:         topts.path
				selected:     topts.selected
				last_dir:     topts.last_dir
				new_window:   topts.new_window
				cheatsheet:   topts.cheatsheet
				fix_previews: topts.fix_previews
				dry_run:      topts.dry_run
			}), mode)
		}
		'git-status' {
			gopts := parse_apps_git_status(opts.rest) or {
				return render_error(hornero_core.err_usage('apps.git-status.usage', err.msg()),
					mode)
			}
			return render(hornero_core.git_status_report(hornero_core.GitStatusOptions{
				leaf:       gopts.leaf
				branch:     gopts.branch
				repository: gopts.repository
				interval:   gopts.interval
				async:      gopts.async
				verbose:    gopts.verbose
				dry_run:    gopts.dry_run
				yes:        gopts.yes
			}), mode)
		}
		'audit' {
			aopts := parse_apps_audit(opts.rest) or {
				return render_error(hornero_core.err_usage('apps.audit.usage', err.msg()),
					mode)
			}
			return render(hornero_core.audit_report(hornero_core.AuditOptions{
				check:   aopts.check
				mode:    aopts.mode
				yes:     aopts.yes
				dry_run: aopts.dry_run
			}), mode)
		}
		'launch' {
			lopts := parse_apps_launch(opts.rest) or {
				return render_error(hornero_core.err_usage('apps.launch.usage', err.msg()),
					mode)
			}
			return render(hornero_core.launch_report(hornero_core.LaunchOptions{
				backend: lopts.backend
				list:    lopts.list
				dry_run: lopts.dry_run
			}), mode)
		}
		'toggle' {
			topts := parse_apps_toggle(opts.rest) or {
				return render_error(hornero_core.err_usage('apps.toggle.usage', err.msg()),
					mode)
			}
			return render(hornero_core.toggle_report(hornero_core.ToggleOptions{
				component: topts.component
				dry_run:   topts.dry_run
				yes:       topts.yes
			}), mode)
		}
		'switcher' {
			sopts := parse_apps_switcher(opts.rest) or {
				return render_error(hornero_core.err_usage('apps.switcher.usage', err.msg()),
					mode)
			}
			return render(hornero_core.switcher_report(hornero_core.SwitcherOptions{
				leaf:    sopts.leaf
				arg:     sopts.arg
				dry_run: sopts.dry_run
				yes:     sopts.yes
			}), mode)
		}
		'webapp' {
			wopts := parse_apps_webapp(opts.rest) or {
				return render_error(hornero_core.err_usage('apps.webapp.usage', err.msg()),
					mode)
			}
			match wopts.leaf {
				'add' {
					entry := hornero_core.webapp_add(hornero_core.WebAppSpec{
						id:      wopts.id
						name:    wopts.name
						url:     wopts.url
						icon:    wopts.icon
						browser: wopts.browser
					}) or {
						return render(hornero_core.fail_result('apps webapp add', err.msg()),
							mode)
					}
					return render(hornero_core.ok_result('apps webapp add', 'created ${entry.file_path}',
						{
							'id':        entry.id
							'file_path': entry.file_path
							'wm_class':  entry.wm_class
						}), mode)
				}
				'remove' {
					removed := hornero_core.webapp_remove(wopts.id) or {
						return render(hornero_core.fail_result('apps webapp remove', err.msg()),
							mode)
					}
					return render(hornero_core.ok_result('apps webapp remove', 'removed ${removed}',
						{
							'id':        wopts.id
							'file_path': removed
						}), mode)
				}
				else {
					items := hornero_core.webapp_list()
					mut lines := []string{}
					for item in items {
						lines << '${item.id}\t${item.name}\t${item.wm_class}'
					}
					msg := if lines.len > 0 { lines.join('\n') } else { 'no webapps installed' }
					return render(hornero_core.ok_result('apps webapp list', msg, {
						'count': items.len.str()
					}), mode)
				}
			}
		}
		'tui' {
			topts := parse_apps_tui(opts.rest) or {
				return render_error(hornero_core.err_usage('apps.tui.usage', err.msg()),
					mode)
			}
			match topts.leaf {
				'add' {
					entry := hornero_core.tui_app_add(hornero_core.TuiAppSpec{
						id:       topts.id
						name:     topts.name
						command:  topts.command
						icon:     topts.icon
						terminal: topts.terminal
					}) or {
						return render(hornero_core.fail_result('apps tui add', err.msg()),
							mode)
					}
					return render(hornero_core.ok_result('apps tui add', 'created ${entry.file_path}',
						{
							'id':        entry.id
							'file_path': entry.file_path
							'wm_class':  entry.wm_class
						}), mode)
				}
				'remove' {
					removed := hornero_core.tui_app_remove(topts.id) or {
						return render(hornero_core.fail_result('apps tui remove', err.msg()),
							mode)
					}
					return render(hornero_core.ok_result('apps tui remove', 'removed ${removed}',
						{
							'id':        topts.id
							'file_path': removed
						}), mode)
				}
				else {
					items := hornero_core.tui_app_list()
					mut lines := []string{}
					for item in items {
						lines << '${item.id}\t${item.name}\t${item.wm_class}'
					}
					msg := if lines.len > 0 { lines.join('\n') } else { 'no tui apps installed' }
					return render(hornero_core.ok_result('apps tui list', msg, {
						'count': items.len.str()
					}), mode)
				}
			}
		}
		else {
			popts := parse_apps_performance(opts.rest) or {
				return render_error(hornero_core.err_usage('apps.performance.usage', err.msg()),
					mode)
			}
			return render(hornero_core.performance_report(hornero_core.PerformanceOptions{
				leaf:    popts.leaf
				sub:     popts.sub
				profile: popts.profile
				dry_run: popts.dry_run
				yes:     popts.yes
			}), mode)
		}
	}
}

fn run_kernel(args []string, mode hornero_core.RenderMode) int {
	if args.len >= 2 && wants_help(args) {
		nested := command_help('kernel ' + args[0])
		if nested.len > 0 {
			print_human(nested)
			return 0
		}
	}
	opts := parse_kernel_cmd(args) or {
		return render_error(hornero_core.err_usage('kernel.usage', err.msg()), mode)
	}
	return match opts.action {
		'list' { render(hornero_core.kernel_list_report(), mode) }
		'status' { render(hornero_core.kernel_status_report(), mode) }
		'recommend' { render(hornero_core.kernel_recommend_report(opts.mode), mode) }
		'plan' { render(hornero_core.kernel_plan_report(opts), mode) }
		'install' { render(hornero_core.kernel_install_report(opts), mode) }
		'switch' { render(hornero_core.kernel_switch_report(opts), mode) }
		'remove' { render(hornero_core.kernel_remove_report(opts), mode) }
		else { render(hornero_core.kernel_migrate_report(opts), mode) }
	}
}

fn run_repo(args []string, mode hornero_core.RenderMode) int {
	if args.len >= 2 && wants_help(args) {
		nested := command_help('repo ' + args[0])
		if nested.len > 0 {
			print_human(nested)
			return 0
		}
	}
	opts := parse_repo_cmd(args) or {
		return render_error(hornero_core.err_usage('repo.usage', err.msg()), mode)
	}
	return match opts.action {
		'status' { render(hornero_core.repo_status_report(), mode) }
		'plan' { render(hornero_core.repo_plan_report(opts), mode) }
		'apply' { render(hornero_core.repo_apply_report(opts), mode) }
		else { render(hornero_core.repo_remove_provider_report(opts), mode) }
	}
}

fn run_perf(args []string, mode hornero_core.RenderMode) int {
	if args.len >= 2 && wants_help(args) {
		nested := command_help('perf ' + args[0])
		if nested.len > 0 {
			print_human(nested)
			return 0
		}
	}
	opts := parse_perf_cmd(args) or {
		return render_error(hornero_core.err_usage('perf.usage', err.msg()), mode)
	}
	return match opts.action {
		'status' { render(hornero_core.perf_status_report(), mode) }
		'list' { render(hornero_core.perf_list_report(), mode) }
		'set' { render(hornero_core.perf_set_report(opts), mode) }
		else { render(hornero_core.perf_scheduler_report(opts), mode) }
	}
}

fn run_security(args []string, mode hornero_core.RenderMode) int {
	if args.len >= 2 && wants_help(args) {
		nested := command_help('security ' + args[0])
		if nested.len > 0 {
			print_human(nested)
			return 0
		}
	}
	opts := parse_security_cmd(args) or {
		return render_error(hornero_core.err_usage('security.usage', err.msg()), mode)
	}
	return match opts.action {
		'status', 'probe' { render(hornero_core.security_status_report(), mode) }
		'eac-check' { render(hornero_core.security_eac_check_report(), mode) }
		else { render(hornero_core.security_plan_report(opts), mode) }
	}
}

fn run_boot(args []string, mode hornero_core.RenderMode) int {
	if args.len >= 2 && wants_help(args) {
		nested := command_help('boot ' + args[0])
		if nested.len > 0 {
			print_human(nested)
			return 0
		}
	}
	opts := parse_boot_cmd(args) or {
		return render_error(hornero_core.err_usage('boot.usage', err.msg()), mode)
	}
	return match opts.action {
		'status' { render(hornero_core.boot_status_report(), mode) }
		'entries' { render(hornero_core.boot_entries_report(), mode) }
		else { render(hornero_core.boot_eac_plan_report(opts), mode) }
	}
}
