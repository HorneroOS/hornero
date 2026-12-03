module hornero_cli

import hornero_core

pub const perf_subcommands = ['status', 'list', 'set', 'scheduler']

pub fn parse_perf_cmd(args []string) !hornero_core.PerfOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl perf status')
	}
	sub := args[0]
	if sub !in perf_subcommands {
		return error('unknown perf subcommand: ${sub}.\nRun: horneroctl perf --help')
	}
	mut profile := ''
	mut sched_op := ''
	mut scheduler := ''
	mut dry_run := false
	mut yes := false
	mut i := 1
	for i < args.len {
		a := args[i]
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
		if a == '--scheduler' {
			if sub != 'scheduler' {
				return error('--scheduler belongs to perf scheduler.\nExample: horneroctl perf scheduler set --scheduler scx_lavd --dry-run')
			}
			if i + 1 >= args.len || args[i + 1].starts_with('-') {
				return error('missing value for --scheduler.\nExample: horneroctl perf scheduler set scx_lavd --dry-run')
			}
			scheduler = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--scheduler=') {
			if sub != 'scheduler' {
				return error('--scheduler belongs to perf scheduler.\nExample: horneroctl perf scheduler set scx_lavd --dry-run')
			}
			scheduler = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl perf ${sub} --help')
		}
		if sub == 'set' && profile.len == 0 {
			profile = a
			i++
			continue
		}
		if sub == 'scheduler' && sched_op.len == 0 {
			sched_op = a
			i++
			continue
		}
		if sub == 'scheduler' && sched_op == 'set' && scheduler.len == 0 {
			scheduler = a
			i++
			continue
		}
		return error('unexpected argument: ${a}.\nRun: horneroctl perf --help')
	}
	if sub in ['status', 'list'] && (dry_run || yes) {
		return error('perf ${sub} is read-only and takes no --dry-run/--yes.\nExample: horneroctl perf ${sub} --json')
	}
	if sub == 'set' && profile.len == 0 {
		return error('perf set requires a profile id.\nExample: horneroctl perf set gaming --dry-run')
	}
	if sub == 'scheduler' {
		if sched_op.len == 0 {
			sched_op = 'status'
		}
		if sched_op !in ['list', 'status', 'set', 'disable'] {
			return error('unknown scheduler subcommand: ${sched_op} (use list|status|set|disable).\nExample: horneroctl perf scheduler status')
		}
		if sched_op == 'set' && scheduler.len == 0 {
			return error('perf scheduler set requires a scheduler name.\nExample: horneroctl perf scheduler set scx_lavd --dry-run')
		}
	}
	return hornero_core.PerfOptions{
		action:    sub
		profile:   profile
		sched_op:  sched_op
		scheduler: scheduler
		dry_run:   dry_run
		yes:       yes
	}
}
