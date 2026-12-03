module hornero_cli

import hornero_core
import os

// Deferred groups (locked in docs/cli-architecture.md, no verified backend yet,
// so no leaves here): device (monitors/compositor needs a pinned IPC path
// first), system, and setup (installer-owned namespace). The hardware surfaces (brightness, battery, mic, keyboard, network) ship
// under `hardware` instead, delegating to the same backend CLIs.
// Batch 1 ships
// `package check|updates`, `backup list|schedule`, and `config snapshot`;
// batch 2 ships `config default-apps list`, `config materialize`, and
// `config gui`. R1 (lifecycle +
// privileged) adds `shell start|stop|restart|logs`, `package
// upgrade|deps`, `backup create|restore`, `config default-apps set`,
// and `hypr plugins install`. Still deferred: `shell config` (needs a
// pinned merge backend), backup cron
// install (interactive by design), and the horneroctl config default-apps
// gui/info/type modes (interactive).
// Each future leaf needs the same treatment as below: a verified backend,
// core result + dispatch + help with Examples + unit tests, and
// --json/--quiet/--dry-run semantics per cli/AGENTS.md.
const known_commands = ['version', 'doctor', 'compositor', 'shell', 'appearance', 'config', 'package',
	'update', 'backup', 'power', 'lock', 'hypr', 'displays', 'plugin', 'hardware', 'audio', 'completion',
	'welcome', 'mode', 'wallpaper', 'capture', 'apps', 'store', 'system', 'assistant', 'studio',
	'gaming', 'bluetooth', 'recovery', 'kernel', 'repo', 'perf', 'security', 'boot', 'agent', 'github',
	'profile', 'nest', 'playground', 'presenter', 'help']

// dispatch is the testable entry point: it returns the process exit code and
// never calls exit() itself. cmd/agent entry maps the return to exit(code).
pub fn dispatch(args []string) int {
	mut argv := []string{}
	if args.len > 1 {
		argv = args[1..].clone()
	}
	mode, rest := split_globals(argv)
	// --json/--quiet never get Signal styling, not even on help text.
	if mode != .human {
		os.setenv(style_plain_env, '1', true)
	}
	defer {
		os.unsetenv(style_plain_env)
	}
	if rest.len == 0 {
		print_human(root_help())
		return 0
	}
	first := rest[0]
	if first in ['-h', '--help', 'help'] {
		if rest.len >= 2 {
			mut h := if rest.len >= 3 { command_help(rest[1] + ' ' + rest[2]) } else { '' }
			if h.len == 0 {
				h = command_help(rest[1])
			}
			if h.len == 0 {
				eprintln_human("Unknown command: ${rest[1]}\nRun 'horneroctl help' for usage.")
				return 1
			}
			print_human(h)
			return 0
		}
		print_human(root_help())
		return 0
	}
	if first in ['-V', '--version', 'version'] {
		extra := rest[1..].filter(it !in ['--json', '--quiet', '-h', '--help'])
		if extra.len > 0 {
			return render_error(hornero_core.err_usage('version.usage', 'unexpected argument: ${extra[0]}.\nExample: horneroctl version'), mode)
		}
		if wants_help(rest) {
			print_human(command_help('version'))
			return 0
		}
		return render(hornero_core.version_result(), mode)
	}
	if first !in known_commands {
		if first.starts_with('-') {
			return render_error(hornero_core.err_usage('flag.unknown', "unknown flag: ${first}.\nRun 'horneroctl --help' for usage."),
				mode)
		}
		if mode == .json {
			return render_error(hornero_core.err_usage('${first}.unknown', "unknown command: ${first}.\nRun 'horneroctl help' for usage."), mode)
		}
		eprintln_human("Unknown command: ${first}\nRun 'horneroctl help' for usage.")
		return 2
	}
	if wants_help(rest) {
		// Prefer the nested help (`config snapshot --help` prints the
		// snapshot text the path safety tests inspect); fall back
		// to the group help when no nested text exists, preserving the
		// old output for leaf paths like `power lock --help`.
		if rest.len > 2 {
			nested := command_help(first + ' ' + rest[1])
			if nested.len > 0 {
				print_human(nested)
				return 0
			}
		}
		print_human(command_help(first))
		return 0
	}
	return match first {
		'doctor' {
			run_doctor_cmd(rest[1..], mode)
		}
		'compositor' {
			run_compositor_cmd(rest[1..], mode)
		}
		'shell' {
			run_shell(rest[1..], mode)
		}
		'appearance' {
			run_appearance(rest[1..], mode)
		}
		'config' {
			run_config(rest[1..], mode)
		}
		'package' {
			run_package(rest[1..], mode)
		}
		'update' {
			run_update_cmd(rest[1..], mode)
		}
		'backup' {
			run_backup(rest[1..], mode)
		}
		'power' {
			run_power(rest[1..], mode)
		}
		'lock' {
			run_lock(rest[1..], mode)
		}
		'hypr' {
			run_hypr(rest[1..], mode)
		}
		'displays' {
			run_displays(rest[1..], mode)
		}
		'plugin' {
			run_plugin(rest[1..], mode)
		}
		'hardware' {
			run_hardware(rest[1..], mode)
		}
		'audio' {
			run_audio(rest[1..], mode)
		}
		'bluetooth' {
			run_bluetooth(rest[1..], mode)
		}
		'completion' {
			run_completion(rest[1..], mode)
		}
		'welcome' {
			run_welcome(rest[1..], mode)
		}
		'wallpaper' {
			run_wallpaper(rest[1..], mode)
		}
		'capture' {
			run_capture(rest[1..], mode)
		}
		'apps' {
			run_apps(rest[1..], mode)
		}
		'store' {
			run_store(rest[1..], mode)
		}
		'system' {
			run_system(rest[1..], mode)
		}
		'studio' {
			run_studio(rest[1..], mode)
		}
		'gaming' {
			run_gaming(rest[1..], mode)
		}
		'mode' {
			run_mode(rest[1..], mode)
		}
		'recovery' {
			run_recovery(rest[1..], mode)
		}
		'kernel' {
			run_kernel(rest[1..], mode)
		}
		'repo' {
			run_repo(rest[1..], mode)
		}
		'perf' {
			run_perf(rest[1..], mode)
		}
		'security' {
			run_security(rest[1..], mode)
		}
		'boot' {
			run_boot(rest[1..], mode)
		}
		'assistant' {
			run_assistant(rest[1..], mode)
		}
		'agent' {
			run_agent(rest[1..], mode)
		}
		'github' {
			run_github(rest[1..], mode)
		}
		'profile' {
			run_profile(rest[1..], mode)
		}
		'nest' {
			run_nest(rest[1..], mode)
		}
		'playground' {
			run_playground(rest[1..], mode)
		}
		'presenter' {
			run_presenter(rest[1..], mode)
		}
		'help' {
			print_human(root_help())
			0
		}
		else {
			render_error(hornero_core.err_user('command.unknown', 'Unknown command: ${first}'),
				mode)
		}
	}
}

fn run_plugin(args []string, mode hornero_core.RenderMode) int {
	opts := parse_plugin(args) or {
		return render_error(hornero_core.err_usage('plugin.usage', err.msg()), mode)
	}
	if opts.leaf == 'action' {
		return match opts.value {
			'list' {
				render(hornero_core.plugin_broker_list_report(opts.action_plugin), mode)
			}
			'check' {
				render(hornero_core.plugin_broker_check_report(opts.action_plugin,
					opts.action_name, opts.action_arg), mode)
			}
			else {
				render(hornero_core.plugin_broker_exec_report(opts.action_plugin,
					opts.action_name, opts.action_arg, opts.yes, opts.dry_run), mode)
			}
		}
	}
	if opts.leaf == 'list' {
		return render(hornero_core.community_plugin_list_report(), mode)
	}
	if opts.leaf == 'composition' {
		return render(hornero_core.community_plugin_composition_report(opts.edition), mode)
	}
	if opts.leaf == 'community' {
		return render(hornero_core.community_plugin_registry_list_report(), mode)
	}
	if opts.leaf == 'enable' {
		return render(hornero_core.community_plugin_enable_report(hornero_core.CommunityPluginOptions{
			value:   opts.value
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.leaf == 'disable' {
		return render(hornero_core.community_plugin_disable_report(hornero_core.CommunityPluginOptions{
			value:   opts.value
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.leaf == 'trust' {
		return render(hornero_core.community_plugin_trust_report(hornero_core.CommunityPluginOptions{
			value:   opts.value
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.leaf == 'validate' {
		return render(hornero_core.community_plugin_validate_report(hornero_core.CommunityPluginOptions{
			value: opts.value
		}), mode)
	}
	if opts.leaf == 'new' {
		return render(hornero_core.community_plugin_new_report(hornero_core.CommunityPluginOptions{
			value:   opts.value
			dry_run: opts.dry_run
			yes:     opts.yes
		}, opts.name, opts.author, opts.desc, opts.license, opts.dir), mode)
	}
	if opts.leaf == 'catalog' {
		if opts.value == 'install' {
			return render(hornero_core.community_plugin_catalog_install_report(opts.name, hornero_core.CommunityPluginOptions{
				dry_run:           opts.dry_run
				yes:               opts.yes
				expected_revision: opts.expected_revision
			}), mode)
		}
		if opts.value == 'update' {
			return render(hornero_core.community_plugin_catalog_update_report(opts.name, hornero_core.CommunityPluginOptions{
				dry_run:           opts.dry_run
				yes:               opts.yes
				expected_revision: opts.expected_revision
			}), mode)
		}
		if opts.value == 'rollback' {
			return render(hornero_core.community_plugin_catalog_rollback_report(opts.name, hornero_core.CommunityPluginOptions{
				dry_run: opts.dry_run
				yes:     opts.yes
			}), mode)
		}
		return render(hornero_core.community_plugin_catalog_report_with_options(hornero_core.CommunityPluginOptions{
			offline: opts.offline
		}), mode)
	}
	if opts.leaf == 'install' {
		return render(hornero_core.community_plugin_install_report(hornero_core.CommunityPluginOptions{
			value:   opts.value
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.leaf == 'install-local' {
		return render(hornero_core.community_plugin_install_local_report(hornero_core.CommunityPluginOptions{
			value:   opts.value
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	return render(hornero_core.community_plugin_remove_report(hornero_core.CommunityPluginOptions{
		value:   opts.value
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_assistant(args []string, mode hornero_core.RenderMode) int {
	opts := parse_assistant(args) or {
		return render_error(hornero_core.err_usage('assistant.usage', err.msg()), mode)
	}
	return match opts.leaf {
		'status' { render(hornero_core.assistant_status_report(), mode) }
		'health' { render(hornero_core.assistant_health_report(), mode) }
		'enable' { render(hornero_core.assistant_enable_report(opts.dry_run, opts.yes), mode) }
		'disable' { render(hornero_core.assistant_disable_report(opts.dry_run, opts.yes), mode) }
		'tools' { render(hornero_core.assistant_broker_tools_report(), mode) }
		'shell-proposal' {
			render(hornero_core.assistant_shell_proposal_result(opts.command), mode)
		}
		'delegate' {
			render(hornero_core.assistant_delegate_result(opts.arg1, opts.workspace,
				opts.arg2), mode)
		}
		'tool' {
			render(hornero_core.assistant_broker_exec_report(opts.arg1, opts.arg2, 'agent',
				opts.yes, opts.dry_run), mode)
		}
		'knowledge' {
			if opts.arg1 == 'vault' {
				if opts.arg2 == 'generate' {
					render(hornero_core.assistant_knowledge_vault_generate_report(opts.dry_run,
						opts.yes), mode)
				} else {
					render(hornero_core.assistant_knowledge_vault_status_report(), mode)
				}
			} else {
				render(hornero_core.assistant_knowledge_report(), mode)
			}
		}
		'ask' {
			if opts.stream {
				render(hornero_core.assistant_ask_stream_report_traced_mode(opts.value, opts.attach, opts.session, opts.mode, fn [mode] (txt string) {
					emit_stream_delta(txt, mode)
				}, fn [mode] (kind string, txt string) {
					emit_stream_trace(kind, txt, mode)
				}), mode)
			} else {
				render(hornero_core.assistant_ask_report_attached_session_mode(opts.value, opts.attach, opts.session, opts.mode), mode)
			}
		}
		'sessions' {
			match opts.arg1 {
				'new' {
					render(hornero_core.assistant_sessions_new_report_mode(opts.arg2, opts.mode), mode)
				}
				'use' { render(hornero_core.assistant_sessions_use_report(opts.arg2), mode) }
				else { render(hornero_core.assistant_sessions_list_report(), mode) }
			}
		}
		'model' {
			match opts.arg1 {
				'set' {
					render(hornero_core.assistant_model_set_report(opts.arg2, '', opts.dry_run,
						opts.yes), mode)
				}
				'show' { render(hornero_core.assistant_model_show_report(), mode) }
				else { render(hornero_core.assistant_models_report(), mode) }
			}
		}
		'usage' { render(hornero_core.assistant_usage_report(), mode) }
		'approve' {
			run_assistant_approve(opts, mode)
		}
		'events' {
			if opts.stream {
				render(hornero_core.assistant_events_stream_report_traced(opts.value, fn [mode] (txt string) {
					emit_stream_delta(txt, mode)
				}, fn [mode] (kind string, txt string) {
					emit_stream_trace(kind, txt, mode)
				}), mode)
			} else {
				render(hornero_core.assistant_events_report_opts(opts.value, opts.enforce), mode)
			}
		}
		'clarify' {
			render(hornero_core.assistant_clarify_report(opts.arg1, opts.arg2), mode)
		}
		'log' { render(hornero_core.assistant_log_report_filtered(opts.filter), mode) }
		'policy' {
			match opts.arg1 {
				'preset' {
					render(hornero_core.assistant_policy_preset_report(opts.arg2, opts.dry_run,
						opts.yes), mode)
				}
				'check' {
					render(hornero_core.assistant_policy_check_report('javi.main',
						if opts.parts.len > 1 { opts.parts[1] } else { '' },
						if opts.parts.len > 2 { opts.parts[2..].join(' ') } else { '' },
						hornero_core.assistant_workspace_active().root), mode)
				}
				'revoke-all' {
					render(hornero_core.assistant_policy_revoke_all_report(opts.yes), mode)
				}
				else { render(hornero_core.assistant_policy_show_report(), mode) }
			}
		}
		'profile' {
			render(hornero_core.assistant_profile_report(opts.arg1 == 'fix', opts.dry_run,
				opts.yes), mode)
		}
		'prompt' {
			match opts.arg1 {
				'set-text' {
					render(hornero_core.assistant_prompt_set_report(opts.arg2, opts.dry_run,
						opts.yes), mode)
				}
				'set' {
					render(hornero_core.assistant_prompt_set_file_report(opts.arg2, opts.dry_run,
						opts.yes), mode)
				}
				'history' { render(hornero_core.assistant_prompt_history_report(), mode) }
				'rollback' {
					render(hornero_core.assistant_prompt_rollback_report(opts.arg2, opts.yes), mode)
				}
				else { render(hornero_core.assistant_prompt_show_report(), mode) }
			}
		}
		'workspace' {
			match opts.arg1 {
				'create' {
					render(hornero_core.assistant_workspace_create_report(opts.arg2, opts.dry_run,
						opts.yes), mode)
				}
				'use' {
					render(hornero_core.assistant_workspace_use_report(opts.arg2, opts.yes), mode)
				}
				'reveal' { render(hornero_core.assistant_workspace_reveal_report(), mode) }
				else { render(hornero_core.assistant_workspace_list_report(), mode) }
			}
		}
		'setup' {
			if opts.adopt_dotfiles {
				render(hornero_core.assistant_setup_adopt_dotfiles_report(opts.dry_run,
					opts.yes), mode)
			} else {
				render(hornero_core.assistant_setup_report(opts.dry_run, opts.yes,
					opts.remove), mode)
			}
		}
		'gateway' {
			match opts.arg1 {
				'start' {
					render(hornero_core.assistant_gateway_start_report(opts.dry_run,
						opts.yes), mode)
				}
				'stop' {
					render(hornero_core.assistant_gateway_stop_report(opts.dry_run,
						opts.yes), mode)
				}
				else { render(hornero_core.assistant_gateway_status_report(), mode) }
			}
		}
		else { render(hornero_core.assistant_stop_report(opts.value), mode) }
	}
}

// run_agent: read-only registry commands plus `default set` (explicit
// --yes), `config apply` (explicit --yes), and `launch`, which is a
// dry-run proposal only — it never executes an agent and never adds an
// auto-approval flag.
fn run_github(args []string, mode hornero_core.RenderMode) int {
	opts := parse_github_cmd(args) or {
		return render_error(hornero_core.err_usage('github', err.msg()), mode)
	}
	if opts.clear {
		return render(hornero_core.github_clear_cache_result(), mode)
	}
	return match opts.verb {
		'status' { render(hornero_core.github_status_result(opts.options), mode) }
		'stats' { render(hornero_core.github_stats_result(opts.options), mode) }
		'inbox' { render(hornero_core.github_inbox_result(opts.options), mode) }
		'refresh' { render(hornero_core.github_refresh_result(opts.options), mode) }
		'export' {
			render(hornero_core.github_export_result(opts.options, opts.format, opts.public,
				opts.output), mode)
		}
		else {
			render_error(hornero_core.err_usage('github', 'unknown github subcommand.\nExample: horneroctl github status --json'),
				mode)
		}
	}
}

fn run_store(args []string, mode hornero_core.RenderMode) int {
	opts := parse_store_cmd(args) or {
		return render_error(hornero_core.err_usage('store.usage', err.msg()), mode)
	}
	return match opts.verb {
		'search' {
			render(hornero_core.store_search_result(hornero_core.StoreSearchOptions{
				query:            opts.query
				category:         opts.category
				backend:          opts.backend
				verified_only:    opts.verified_only
				open_source_only: opts.open_source_only
			}), mode)
		}
		'list' {
			render(hornero_core.store_list_result(hornero_core.StoreListOptions{
				category:   opts.category
				collection: opts.collection
				profile:    opts.profile
				featured:   opts.featured
				limit:      opts.limit
			}), mode)
		}
		'show' {
			render(hornero_core.store_show_result(opts.id), mode)
		}
		'categories' {
			render(hornero_core.store_categories_result(), mode)
		}
		'collections' {
			render(hornero_core.store_collections_result(), mode)
		}
		'profiles' {
			render(hornero_core.store_profiles_result(), mode)
		}
		'profile-show' {
			render(hornero_core.store_profile_show_result(opts.id), mode)
		}
		'installed' {
			render(hornero_core.store_installed_result(opts.backend), mode)
		}
		'install' {
			render(hornero_core.store_install_result(hornero_core.StoreInstallOptions{
				id:                 opts.id
				source:             opts.source
				scope:              opts.scope
				accept_proprietary: opts.accept_proprietary
				allow_aur:          opts.allow_aur
				dry_run:            opts.dry_run
				yes:                opts.yes
			}), mode)
		}
		'remove' {
			render(hornero_core.store_remove_result(hornero_core.StoreRemoveOptions{
				id:      opts.id
				source:  opts.source
				dry_run: opts.dry_run
				yes:     opts.yes
			}), mode)
		}
		'update' {
			render(hornero_core.store_update_result(hornero_core.StoreUpdateOptions{
				id:      opts.id
				all:     opts.all
				backend: opts.backend
				dry_run: opts.dry_run
				yes:     opts.yes
			}), mode)
		}
		'launch' {
			render(hornero_core.store_launch_result(opts.id, opts.dry_run), mode)
		}
		'sources' {
			render(hornero_core.store_sources_result(), mode)
		}
		'permissions' {
			render(hornero_core.store_permissions_result(opts.id, opts.open_flatseal, opts.dry_run),
				mode)
		}
		'appimage' {
			match opts.action {
				'list' {
					render(hornero_core.store_appimage_list_result(), mode)
				}
				'import' {
					render(hornero_core.store_appimage_import_result(opts.file, opts.id, opts.name,
						opts.icon, opts.sha256, opts.dry_run, opts.yes), mode)
				}
				else {
					render(hornero_core.store_appimage_remove_result(opts.id, opts.dry_run, opts.yes),
						mode)
				}
			}
		}
		'webapp' {
			match opts.action {
				'list' {
					render(hornero_core.store_webapp_list_result(), mode)
				}
				'add' {
					render(hornero_core.store_webapp_add_result(hornero_core.WebAppSpec{
						id:          opts.id
						name:        opts.name
						url:         opts.url
						icon:        opts.icon
						browser:     opts.browser
						profile_dir: opts.profile_dir
					}, opts.dry_run, opts.yes), mode)
				}
				else {
					render(hornero_core.store_webapp_remove_result(opts.id, opts.dry_run, opts.yes),
						mode)
				}
			}
		}
		'policy' {
			match opts.action {
				'show' {
					render(hornero_core.store_policy_show_result(), mode)
				}
				'set' {
					render(hornero_core.store_policy_set_result(hornero_core.StorePolicySetOptions{
						has_verified_only:    opts.has_verified_only
						verified_only:        opts.verified_val
						has_open_source_only: opts.has_oss_only
						open_source_only:     opts.oss_val
						aur_policy:           opts.aur_policy
						proprietary_policy:   opts.proprietary_policy
						has_allowed_sources:  opts.has_allowed_srcs
						allowed_sources:      opts.allowed_sources
						dry_run:              opts.dry_run
						yes:                  opts.yes
					}), mode)
				}
				else {
					render(hornero_core.store_policy_reset_result(opts.dry_run, opts.yes), mode)
				}
			}
		}
		'manifest' {
			match opts.action {
				'export' {
					render(hornero_core.store_manifest_export_result(opts.file, opts.dry_run,
						opts.yes), mode)
				}
				'import' {
					render(hornero_core.store_manifest_import_result(opts.file), mode)
				}
				else {
					render(hornero_core.store_manifest_apply_result(opts.file, opts.accept_proprietary,
						opts.allow_aur, opts.dry_run, opts.yes), mode)
				}
			}
		}
		'queue' {
			match opts.action {
				'list' {
					render(hornero_core.store_queue_list_result(), mode)
				}
				'add' {
					render(hornero_core.store_queue_add_result(opts.id, opts.source, opts.dry_run,
						opts.yes), mode)
				}
				'remove' {
					render(hornero_core.store_queue_remove_result(opts.id, opts.dry_run, opts.yes),
						mode)
				}
				'clear' {
					render(hornero_core.store_queue_clear_result(opts.dry_run, opts.yes), mode)
				}
				else {
					render(hornero_core.store_queue_run_result(opts.accept_proprietary, opts.allow_aur,
						opts.dry_run, opts.yes), mode)
				}
			}
		}
		'gui' {
			render(hornero_core.store_gui_result(opts.id, opts.dry_run), mode)
		}
		'doctor' {
			render(hornero_core.store_doctor_result(), mode)
		}
		else {
			render_error(hornero_core.err_usage('store.usage',
				'unknown store subcommand.\nExample: horneroctl store categories --json'), mode)
		}
	}
}

fn run_profile(args []string, mode hornero_core.RenderMode) int {
	opts := parse_profile_cmd(args) or {
		return render_error(hornero_core.err_usage('profile.usage', err.msg()), mode)
	}
	return match opts.verb {
		'list' {
			render(hornero_core.profile_list_result(), mode)
		}
		'show' {
			render(hornero_core.profile_show_result(opts.id), mode)
		}
		'capture' {
			render(hornero_core.profile_capture_result(hornero_core.ProfileCaptureOptions{
				id:          opts.id
				name:        opts.name
				description: opts.description
				domains:     opts.domains
				apps:        opts.apps
				no_apps:     opts.no_apps
				activate:    opts.activate
				dry_run:     opts.dry_run
				yes:         opts.yes
			}), mode)
		}
		'diff' {
			render(hornero_core.profile_diff_result(opts.id), mode)
		}
		'apply' {
			render(hornero_core.profile_apply_result(hornero_core.ProfileApplyOptions{
				id:                  opts.id
				domains:             opts.domains
				no_restart_pipewire: opts.no_restart_pipewire
				launch_apps:         opts.launch_apps
				dry_run:             opts.dry_run
				yes:                 opts.yes
			}), mode)
		}
		'revert' {
			render(hornero_core.profile_revert_result(hornero_core.ProfileRevertOptions{
				to:                  opts.to
				no_restart_pipewire: opts.no_restart_pipewire
				dry_run:             opts.dry_run
				yes:                 opts.yes
			}), mode)
		}
		'delete' {
			render(hornero_core.profile_delete_result(opts.id, opts.dry_run, opts.yes), mode)
		}
		'launch-apps' {
			render(hornero_core.profile_launch_apps_result(opts.id, opts.app_filter,
				opts.dry_run, opts.yes), mode)
		}
		'export' {
			render(hornero_core.profile_export_result(opts.id, opts.file, opts.portable,
				opts.dry_run, opts.yes), mode)
		}
		'import' {
			render(hornero_core.profile_import_result(opts.file, opts.id, opts.dry_run,
				opts.yes), mode)
		}
		else {
			render_error(hornero_core.err_usage('profile.usage',
				'unknown profile subcommand.\nExample: horneroctl profile list --json'), mode)
		}
	}
}

fn run_agent(args []string, mode hornero_core.RenderMode) int {
	if args.len == 0 {
		return render_error(hornero_core.err_usage('agent.usage',
			'expected a subcommand: list, status, doctor, usage, default, launch, run, config.\nExample: horneroctl agent list --json'),
			mode)
	}
	match args[0] {
		'list' {
			if args.len > 1 {
				return render_error(hornero_core.err_usage('agent.usage',
					'unexpected argument: ${args[1]}.\nExample: horneroctl agent list'), mode)
			}
			return render(hornero_core.agent_list_result(), mode)
		}
		'status' {
			if args.len > 2 {
				return render_error(hornero_core.err_usage('agent.usage',
					'unexpected argument: ${args[2]}.\nExample: horneroctl agent status codex'), mode)
			}
			id := if args.len == 2 { args[1] } else { '' }
			return render(hornero_core.agent_status_result(id), mode)
		}
		'doctor' {
			if args.len > 1 {
				return render_error(hornero_core.err_usage('agent.usage',
					'unexpected argument: ${args[1]}.\nExample: horneroctl agent doctor'), mode)
			}
			return render(hornero_core.agent_doctor_result(), mode)
		}
		'default' {
			if args.len == 1 || args[1] == 'show' {
				return render(hornero_core.agent_default_show_result(), mode)
			}
			if args[1] == 'set' {
				if args.len < 3 {
					return render_error(hornero_core.err_usage('agent.usage',
						'expected an agent id.\nExample: horneroctl agent default set codex --yes'),
						mode)
				}
				mut dry_run := false
				mut yes := false
				for a in args[3..] {
					if a == '--dry-run' {
						dry_run = true
					} else if a == '--yes' {
						yes = true
					} else {
						return render_error(hornero_core.err_usage('agent.usage',
							'unexpected argument: ${a}.\nExample: horneroctl agent default set codex --yes'),
							mode)
					}
				}
				return render(hornero_core.agent_default_set_result(args[2], dry_run, yes), mode)
			}
			return render_error(hornero_core.err_usage('agent.usage',
				'expected show or set.\nExample: horneroctl agent default show'), mode)
		}
		'launch' {
			if args.len != 2 {
				return render_error(hornero_core.err_usage('agent.usage',
					'expected exactly one agent id.\nExample: horneroctl agent launch codex'), mode)
			}
			return render(hornero_core.agent_launch_result(args[1]), mode)
		}
		'run' {
			opts := parse_agent_run(args[1..]) or {
				return render_error(hornero_core.err_usage('agent.usage', err.msg()), mode)
			}
			return render(hornero_core.agent_run_result(hornero_core.AgentRunOptions{
				id:             opts.id
				sandbox:        opts.sandbox
				workspace:      opts.workspace
				no_net:         opts.no_net
				allow_git_auth: opts.allow_git_auth
				dry_run:        opts.dry_run
				extra_args:     opts.passthrough
			}), mode)
		}
		'usage' {
			mut id := ''
			mut force := false
			for a in args[1..] {
				if a == '--force-refresh' {
					force = true
				} else if id.len == 0 {
					id = a
				} else {
					return render_error(hornero_core.err_usage('agent.usage',
						'unexpected argument: ${a}.\nExample: horneroctl agent usage codex --json'),
						mode)
				}
			}
			if id.len > 0 {
				hornero_core.agent_by_id(id) or {
					return render_error(hornero_core.err_usage('agent.usage',
						'unknown agent id: ${id}.\nExample: horneroctl agent usage codex --json'),
						mode)
				}
			}
			return render(hornero_core.agent_usage_result_opts(id, force), mode)
		}
		'config' {
			action := if args.len >= 2 { args[1] } else { 'status' }
			if action !in ['status', 'check', 'apply'] {
				return render_error(hornero_core.err_usage('agent.usage',
					'unknown agent config action: ${action} (expected: status, check, apply).\nExample: horneroctl agent config status'),
					mode)
			}
			mut only_agent := ''
			mut dry_run := false
			mut yes := false
			mut i := 2
			for i < args.len {
				a := args[i]
				if a == '--agent' {
					if i + 1 >= args.len {
						return render_error(hornero_core.err_usage('agent.usage',
							'--agent needs an id.\nExample: horneroctl agent config status --agent codex'),
							mode)
					}
					only_agent = args[i + 1]
					i += 2
					continue
				}
				if a == '--dry-run' {
					dry_run = true
					i++
					continue
				}
				if a == '--yes' {
					yes = true
					i++
					continue
				}
				return render_error(hornero_core.err_usage('agent.usage',
					'unexpected argument: ${a}.\nExample: horneroctl agent config apply --dry-run'), mode)
			}
			if only_agent.len > 0 {
				hornero_core.agent_by_id(only_agent) or {
					return render_error(hornero_core.err_usage('agent.usage',
						'unknown agent id: ${only_agent}.\nExample: horneroctl agent config status --agent codex'),
						mode)
				}
			}
			return match action {
				'status' { render(hornero_core.agent_config_status_result(only_agent), mode) }
				'check' { render(hornero_core.agent_config_check_result(only_agent), mode) }
				else {
					render(hornero_core.agent_config_apply_result(only_agent, dry_run, yes), mode)
				}
			}
		}
		else {
			return render_error(hornero_core.err_usage('agent.usage',
				'unknown subcommand: ${args[0]} (expected: list, status, doctor, usage, default, launch, run, config).\nExample: horneroctl agent list'),
				mode)
		}
	}
}

fn run_recovery(args []string, mode hornero_core.RenderMode) int {
	if args.len == 0 {
		return render_error(hornero_core.err_usage('recovery.usage',
			'expected a subcommand: doctor.\nExample: horneroctl recovery doctor --json'),
			mode)
	}
	match args[0] {
		'doctor' {
			if args.len > 1 {
				return render_error(hornero_core.err_usage('recovery.usage',
					'unexpected argument: ${args[1]}.\nExample: horneroctl recovery doctor'), mode)
			}
			return render(hornero_core.recovery_doctor_result(), mode)
		}
		else {
			return render_error(hornero_core.err_usage('recovery.usage',
				'unknown subcommand: ${args[0]} (expected: doctor).\nExample: horneroctl recovery doctor'),
				mode)
		}
	}
}

fn run_gaming(args []string, mode hornero_core.RenderMode) int {
	if args.len == 0 {
		return render_error(hornero_core.err_usage('gaming.usage',
			'expected a subcommand: doctor, selection, launch-options.\nExample: horneroctl gaming doctor --json'),
			mode)
	}
	match args[0] {
		'doctor' {
			if args.len > 1 {
				return render_error(hornero_core.err_usage('gaming.usage',
					'unexpected argument: ${args[1]}.\nExample: horneroctl gaming doctor'), mode)
			}
			return render(hornero_core.gaming_doctor_result(), mode)
		}
		'launch-options' {
			mut req := hornero_core.LaunchOptionsRequest{}
			mut gm := false
			mut mh := false
			mut gs := false
			mut w := 0
			mut h := 0
			mut r := 0
			mut fs := false
			mut i := 1
			for i < args.len {
				match args[i] {
					'--gamemode' {
						gm = true
						i++
					}
					'--mangohud' {
						mh = true
						i++
					}
					'--gamescope' {
						gs = true
						i++
					}
					'--fullscreen' {
						fs = true
						i++
					}
					'--width', '--height', '--refresh' {
						if i + 1 >= args.len || args[i + 1].int() <= 0 {
							return render_error(hornero_core.err_usage('gaming.usage',
								'${args[i]} needs a positive integer.\nExample: horneroctl gaming launch-options --gamescope --width 2560 --height 1440 --refresh 144'),
								mode)
						}
						v := args[i + 1].int()
						if args[i] == '--width' {
							w = v
						} else if args[i] == '--height' {
							h = v
						} else {
							r = v
						}
						i += 2
					}
					else {
						return render_error(hornero_core.err_usage('gaming.usage',
							'unexpected argument: ${args[i]}.\nExample: horneroctl gaming launch-options --gamemode --mangohud'),
							mode)
					}
				}
			}
			if !gm && !mh && !gs {
				gm = true
			}
			req = hornero_core.LaunchOptionsRequest{
				gamemode:   gm
				mangohud:   mh
				gamescope:  gs
				width:      w
				height:     h
				refresh:    r
				fullscreen: fs
			}
			return render(hornero_core.gaming_launch_options_result(req), mode)
		}
		'selection' {
			if args.len == 1 || args[1] == 'show' {
				return render(hornero_core.gaming_selection_result(), mode)
			}
			if args[1] == 'set' {
				mut specializations := []string{}
				mut applications := []string{}
				mut dry_run := false
				mut i := 2
				for i < args.len {
					if args[i] == '--specialization' && i + 1 < args.len {
						specializations << args[i + 1]
						i += 2
					} else if args[i] == '--application' && i + 1 < args.len {
						applications << args[i + 1]
						i += 2
					} else if args[i] == '--dry-run' {
						dry_run = true
						i++
					} else {
						return render_error(hornero_core.err_usage('gaming.usage',
							'unexpected argument: ${args[i]}.\nExample: horneroctl gaming selection set --specialization desktop-gaming --application steam'),
							mode)
					}
				}
				if specializations.len == 0 && applications.len == 0 {
					return render_error(hornero_core.err_usage('gaming.usage',
						'selection set needs at least one --specialization or --application'),
						mode)
				}
				return render(hornero_core.gaming_selection_set_result(specializations,
					applications, dry_run), mode)
			}
			return render_error(hornero_core.err_usage('gaming.usage',
				'expected show or set.\nExample: horneroctl gaming selection show'), mode)
		}
		else {
			return render_error(hornero_core.err_usage('gaming.usage',
				'unknown gaming subcommand: ${args[0]}.\nExample: horneroctl gaming doctor'), mode)
		}
	}
}

fn run_studio(args []string, mode hornero_core.RenderMode) int {
	if args.len == 0 {
		return render_error(hornero_core.err_usage('studio.usage',
			'expected a subcommand: doctor, selection, jobs, mode, audio, routing.\nExample: horneroctl studio doctor --json'),
			mode)
	}
	match args[0] {
		'doctor' {
			if args.len > 1 {
				return render_error(hornero_core.err_usage('studio.usage',
					'unexpected argument: ${args[1]}.\nExample: horneroctl studio doctor'), mode)
			}
			return render(hornero_core.studio_doctor_result(), mode)
		}
		'mode' {
			if args.len == 1 || args[1] == 'show' {
				return render(hornero_core.studio_mode_show_result(), mode)
			}
			match args[1] {
				'audio' {
					if args.len < 3 {
						return render_error(hornero_core.err_usage('studio.usage',
							'expected an audio mode id.\nExample: horneroctl studio mode audio low-latency --yes'),
							mode)
					}
					return render(hornero_core.studio_audio_mode_set_result(args[2],
						'--yes' in args), mode)
				}
				'performance' {
					mut timeout := 0
					mut i := 2
					for i < args.len {
						if args[i] == '--timeout-minutes' && i + 1 < args.len {
							timeout = args[i + 1].int()
							i += 2
						} else if args[i] == '--yes' {
							i++
						} else {
							return render_error(hornero_core.err_usage('studio.usage',
								'unexpected argument: ${args[i]}.\nExample: horneroctl studio mode performance --yes [--timeout-minutes 120]'),
								mode)
						}
					}
					return render(hornero_core.studio_performance_set_result('--yes' in args,
						timeout), mode)
				}
				'restore' {
					return render(hornero_core.studio_mode_restore_result(), mode)
				}
				else {
					return render_error(hornero_core.err_usage('studio.usage',
						'unknown studio mode subcommand: ${args[1]}.\nExample: horneroctl studio mode audio low-latency --yes'),
						mode)
				}
			}
		}
		'audio' {
			if args.len == 1 || args[1] == 'status' {
				return render(hornero_core.studio_audio_status_result(), mode)
			}
			match args[1] {
				'apply' {
					for a in args[2..] {
						if a !in ['--yes', '--dry-run'] {
							return render_error(hornero_core.err_usage('studio.usage',
								'unexpected argument: ${a}.\nExample: horneroctl studio audio apply --yes'),
								mode)
						}
					}
					return render(hornero_core.studio_audio_apply_result('--yes' in args,
						'--dry-run' in args), mode)
				}
				'revert' {
					return render(hornero_core.studio_audio_revert_result(), mode)
				}
				else {
					return render_error(hornero_core.err_usage('studio.usage',
						'unknown studio audio subcommand: ${args[1]}.\nExample: horneroctl studio audio status'),
						mode)
				}
			}
		}
		'routing' {
			return run_studio_routing(args[1..], mode)
		}
		'jobs' {
			if args.len == 1 {
				return render(hornero_core.studio_jobs_list_result(), mode)
			}
			match args[1] {
				'list' {
					return render(hornero_core.studio_jobs_list_result(), mode)
				}
				'status', 'cancel', 'log', 'run' {
					if args.len < 3 {
						return render_error(hornero_core.err_usage('studio.usage',
							'expected a job id.\nExample: horneroctl studio jobs ${args[1]} <job-id>'), mode)
					}
					return render(match args[1] {
						'status' { hornero_core.studio_job_status_result(args[2]) }
						'cancel' { hornero_core.studio_job_cancel_result(args[2]) }
						'log' { hornero_core.studio_job_log_result(args[2]) }
						else { hornero_core.studio_job_run_result(args[2], '--yes' in args) }
					}, mode)
				}
				'submit' {
					mut adapter := ''
					mut input := ''
					mut output := ''
					mut execute := false
					mut yes := false
					mut i := 2
					for i < args.len {
						if args[i] == '--adapter' && i + 1 < args.len {
							adapter = args[i + 1]
							i += 2
						} else if args[i] == '--input' && i + 1 < args.len {
							input = args[i + 1]
							i += 2
						} else if args[i] == '--output' && i + 1 < args.len {
							output = args[i + 1]
							i += 2
						} else if args[i] == '--execute' {
							execute = true
							i++
						} else if args[i] == '--yes' {
							yes = true
							i++
						} else {
							return render_error(hornero_core.err_usage('studio.usage',
								'unexpected argument: ${args[i]}.\nExample: horneroctl studio jobs submit --adapter ffmpeg-export --input in.mov --output out.mp4'),
								mode)
						}
					}
					return render(hornero_core.studio_job_submit_result(adapter, input,
						output, execute, yes), mode)
				}
				else {
					return render_error(hornero_core.err_usage('studio.usage',
						'unknown studio jobs subcommand: ${args[1]}.\nExample: horneroctl studio jobs list'), mode)
				}
			}
		}
		'app' {
			if args.len == 3 && args[1] == 'show' {
				return render(hornero_core.studio_app_status_result(args[2]), mode)
			}
			return render_error(hornero_core.err_usage('studio.usage',
				'expected show <application-id>.\nExample: horneroctl studio app show artcraft-launcher'),
				mode)
		}
		'selection' {
			if args.len == 1 || args[1] == 'show' {
				return render(hornero_core.studio_selection_result(), mode)
			}
			if args[1] == 'set' {
				mut specializations := []string{}
				mut applications := []string{}
				mut dry_run := false
				mut i := 2
				for i < args.len {
					if args[i] == '--specialization' && i + 1 < args.len {
						specializations << args[i + 1]
						i += 2
					} else if args[i] == '--application' && i + 1 < args.len {
						applications << args[i + 1]
						i += 2
					} else if args[i] == '--dry-run' {
						dry_run = true
						i++
					} else {
						return render_error(hornero_core.err_usage('studio.usage',
							'unexpected argument: ${args[i]}.\nExample: horneroctl studio selection set --specialization audio-music-production --application krita'),
							mode)
					}
				}
				if specializations.len == 0 && applications.len == 0 {
					return render_error(hornero_core.err_usage('studio.usage',
						'selection set needs at least one --specialization or --application'),
						mode)
				}
				return render(hornero_core.studio_selection_set_result(specializations,
					applications, dry_run), mode)
			}
			return render_error(hornero_core.err_usage('studio.usage',
				'expected show or set.\nExample: horneroctl studio selection show'), mode)
		}
		else {
			return render_error(hornero_core.err_usage('studio.usage',
				'unknown studio subcommand: ${args[0]}.\nExample: horneroctl studio doctor'), mode)
		}
	}
}

fn run_studio_routing(args []string, mode hornero_core.RenderMode) int {
	if args.len == 0 || args[0] == 'status' {
		if args.len > 1 {
			return render_error(hornero_core.err_usage('studio.usage',
				'unexpected argument: ${args[1]}.\nExample: horneroctl studio routing status --json'),
				mode)
		}
		return render(hornero_core.studio_routing_status_result(), mode)
	}
	sub := args[0]
	match sub {
		'enable', 'disable' {
			mut kit := ''
			mut no_restart := false
			mut dry_run := false
			mut yes := false
			for a in args[1..] {
				match a {
					'--no-restart' {
						no_restart = true
					}
					'--dry-run' {
						dry_run = true
					}
					'--yes' {
						yes = true
					}
					else {
						if a.starts_with('-') {
							return render_error(hornero_core.err_usage('studio.usage',
								'unknown flag for studio routing ${sub}: ${a}.\nExample: horneroctl studio routing ${sub} live-call --dry-run'),
								mode)
						}
						if kit.len > 0 {
							return render_error(hornero_core.err_usage('studio.usage',
								'unexpected argument: ${a}.\nExample: horneroctl studio routing ${sub} live-call --dry-run'),
								mode)
						}
						kit = a
					}
				}
			}
			if kit.len == 0 {
				return render_error(hornero_core.err_usage('studio.usage',
					'expected a routing kit id (live-call, browser-backing, reaper-low-latency).\nExample: horneroctl studio routing ${sub} live-call --dry-run'),
					mode)
			}
			if sub == 'enable' {
				return render(hornero_core.studio_routing_enable_result(kit, no_restart,
					dry_run, yes), mode)
			}
			return render(hornero_core.studio_routing_disable_result(kit, no_restart,
				dry_run, yes), mode)
		}
		'move-stream' {
			mut dry_run := false
			mut yes := false
			mut pos := []string{}
			for a in args[1..] {
				if a == '--dry-run' {
					dry_run = true
				} else if a == '--yes' {
					yes = true
				} else if a.starts_with('-') {
					return render_error(hornero_core.err_usage('studio.usage',
						'unknown flag for studio routing move-stream: ${a}.\nExample: horneroctl studio routing move-stream 42 discord_call --dry-run'),
						mode)
				} else {
					pos << a
				}
			}
			if pos.len != 2 {
				return render_error(hornero_core.err_usage('studio.usage',
					'expected <stream-id> <sink-name>.\nExample: horneroctl studio routing move-stream 42 discord_call --dry-run'),
					mode)
			}
			return render(hornero_core.studio_routing_move_stream_result(pos[0], pos[1],
				dry_run, yes), mode)
		}
		'fix-volume' {
			mut dry_run := false
			mut yes := false
			mut pos := []string{}
			for a in args[1..] {
				if a == '--dry-run' {
					dry_run = true
				} else if a == '--yes' {
					yes = true
				} else if a.starts_with('-') {
					return render_error(hornero_core.err_usage('studio.usage',
						'unknown flag for studio routing fix-volume: ${a}.\nExample: horneroctl studio routing fix-volume 42 100 --dry-run'),
						mode)
				} else {
					pos << a
				}
			}
			if pos.len < 1 || pos.len > 2 {
				return render_error(hornero_core.err_usage('studio.usage',
					'expected <stream-id> [percent].\nExample: horneroctl studio routing fix-volume 42 100 --dry-run'),
					mode)
			}
			mut pct := 100
			if pos.len == 2 {
				raw_pct := pos[1]
				stripped := if raw_pct.starts_with('-') { raw_pct[1..] } else { raw_pct }
				if stripped.len == 0 || !stripped.bytes().all(it.is_digit()) {
					return render_error(hornero_core.err_usage('studio.usage',
						'volume percent must be an integer: ${raw_pct}.\nExample: horneroctl studio routing fix-volume 42 100 --dry-run'),
						mode)
				}
				pct = raw_pct.int()
			}
			return render(hornero_core.studio_routing_fix_volume_result(pos[0], pct, dry_run,
				yes), mode)
		}
		else {
			return render_error(hornero_core.err_usage('studio.usage',
				'unknown studio routing subcommand: ${sub} (expected: status, enable, disable, move-stream, fix-volume).\nExample: horneroctl studio routing status --json'),
				mode)
		}
	}
}

fn run_system(args []string, mode hornero_core.RenderMode) int {
	if args.len == 0 || args[0] != 'info' {
		return render_error(hornero_core.err_usage('system.usage', 'expected info.\nExample: horneroctl system info --json'),
			mode)
	}
	if args.len > 1 {
		return render_error(hornero_core.err_usage('system.usage', 'unexpected argument: ${args[1]}.\nExample: horneroctl system info'),
			mode)
	}
	return render(hornero_core.system_profile_result(), mode)
}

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
			'chromatic', 'personality'] {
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
		action:  opts.leaf
		id:      opts.id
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

fn run_compositor_cmd(args []string, mode hornero_core.RenderMode) int {
	leaf := parse_compositor_cmd(args) or {
		return render_error(hornero_core.err_usage('compositor.usage', err.msg()), mode)
	}
	if leaf == 'rules' {
		opts := parse_compositor_rules_cmd(args[1..]) or {
			return render_error(hornero_core.err_usage('compositor.usage', err.msg()), mode)
		}
		// No explicit --compositor: use detected backend when known.
		mut comp := opts.compositor
		if args.len < 2 || !args.join(' ').contains('--compositor') {
			det := hornero_core.detect_compositor_detailed()
			if det.kind != .unknown {
				comp = det.backend()
			}
		}
		return render(hornero_core.compositor_rules_result(hornero_core.CompositorRulesOptions{
			action:     opts.action
			compositor: comp
			file:       opts.file
			matcher:    opts.matcher
			effect:     opts.effect
			index:      opts.index
			dry_run:    opts.dry_run
			yes:        opts.yes
		}), mode)
	}
	if leaf == 'keybinds' {
		opts := parse_compositor_keybinds_cmd(args[1..]) or {
			return render_error(hornero_core.err_usage('compositor.usage', err.msg()), mode)
		}
		mut comp2 := opts.compositor
		if !args.join(' ').contains('--compositor') {
			det := hornero_core.detect_compositor_detailed()
			if det.kind != .unknown {
				comp2 = det.backend()
			}
		}
		return render(hornero_core.compositor_keybinds_result(hornero_core.CompositorKeybindsOptions{
			action:     opts.action
			compositor: comp2
			file:       opts.file
			combo:      opts.combo
			command:    opts.command
			index:      opts.index
			dry_run:    opts.dry_run
			yes:        opts.yes
		}), mode)
	}
	return render(hornero_core.compositor_detect_result(), mode)
}

fn run_doctor_cmd(args []string, mode hornero_core.RenderMode) int {
	opts := parse_doctor_cmd(args) or {
		return render_error(hornero_core.err_usage('doctor.usage', err.msg()), mode)
	}
	return render(hornero_core.doctor_cmd_result(opts), mode)
}

fn run_update_cmd(args []string, mode hornero_core.RenderMode) int {
	opts := parse_update_cmd(args) or {
		return render_error(hornero_core.err_usage('update.usage', err.msg()), mode)
	}
	return render(hornero_core.update_report(opts), mode)
}

fn run_package(args []string, mode hornero_core.RenderMode) int {
	opts := parse_package_cmd(args) or {
		return render_error(hornero_core.err_usage('package.usage', err.msg()), mode)
	}
	if opts.leaf == 'history' {
		return render(hornero_core.package_history_report(), mode)
	}
	if opts.leaf == 'upgrade' {
		return render(hornero_core.package_upgrade_report(hornero_core.PackageUpgradeOptions{
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.leaf == 'repair' {
		return render(hornero_core.package_repair_report(hornero_core.PackageUpgradeOptions{
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.leaf == 'deps' {
		deps := hornero_core.PackageDepsOptions{
			optional:   opts.optional
			install:    opts.install
			dry_run:    opts.dry_run
			yes:        opts.yes
			compositor: opts.compositor
		}
		if opts.install {
			return render(hornero_core.package_deps_install_report(deps), mode)
		}
		return render(hornero_core.package_deps_check_report(deps), mode)
	}
	check := hornero_core.PackageCheckOptions{
		dry_run: opts.dry_run
	}
	if opts.leaf == 'updates' {
		return render(hornero_core.package_updates_report(check), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.package_status_report(check), mode)
	}
	return render(hornero_core.package_check_report(check), mode)
}

fn run_backup(args []string, mode hornero_core.RenderMode) int {
	opts := parse_backup_cmd(args) or {
		return render_error(hornero_core.err_usage('backup.usage', err.msg()), mode)
	}
	if opts.leaf == 'schedule' {
		return render(hornero_core.backup_schedule_report(), mode)
	}
	if opts.leaf == 'create' {
		return render(hornero_core.backup_create_report(hornero_core.BackupCreateOptions{
			name:    opts.id
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	if opts.leaf == 'restore' {
		return render(hornero_core.backup_restore_report(hornero_core.BackupRestoreOptions{
			id:      opts.id
			dry_run: opts.dry_run
			yes:     opts.yes
		}), mode)
	}
	return render(hornero_core.backup_list_report(), mode)
}

fn run_power(args []string, mode hornero_core.RenderMode) int {
	opts := parse_power_cmd(args) or {
		return render_error(hornero_core.err_usage('power.usage', err.msg()), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.power_status_report(), mode)
	}
	return render(hornero_core.power_action_report(hornero_core.PowerActionOptions{
		action:  opts.leaf
		dry_run: opts.dry_run
		yes:     opts.yes
	}), mode)
}

fn run_lock(args []string, mode hornero_core.RenderMode) int {
	opts := parse_lock_cmd(args) or {
		return render_error(hornero_core.err_usage('lock.usage', err.msg()), mode)
	}
	if opts.leaf == 'status' {
		return render(hornero_core.lock_status_report(), mode)
	}
	if opts.leaf == 'update' {
		return render(hornero_core.lock_update_report(hornero_core.LockUpdateOptions{
			wallpaper: opts.path
			dim:       opts.dim
			blur:      opts.blur
			pixel:     opts.pixel
			dry_run:   opts.dry_run
			yes:       opts.yes
		}), mode)
	}
	return render(hornero_core.lock_now_report(hornero_core.LockNowOptions{
		dry_run: opts.dry_run
		yes:     opts.yes
		effect:  opts.effect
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
		// single-slider change never resets the other three values.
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
		if opts.follow_mouse >= 0 {
			settings.follow_mouse = opts.follow_mouse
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

fn run_completion(args []string, mode hornero_core.RenderMode) int {
	if args.len == 0 {
		return render_error(hornero_core.err_usage('completion.usage', 'missing shell.\nExample: horneroctl completion bash'),
			mode)
	}
	match args[0] {
		'bash' {
			print(bash_completion())
			return 0
		}
		'zsh' {
			print(zsh_completion())
			return 0
		}
		'fish' {
			print(fish_completion())
			return 0
		}
		else {
			return render_error(hornero_core.err_user('completion.unknown', 'unknown shell: ${args[0]} (bash, zsh, fish).\nExample: horneroctl completion bash'),
				mode)
		}
	}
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
