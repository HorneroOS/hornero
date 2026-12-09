module hornero_cli

import hornero_core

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
