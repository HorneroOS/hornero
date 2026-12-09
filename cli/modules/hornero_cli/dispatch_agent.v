module hornero_cli

import hornero_core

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
