module hornero_cli

import hornero_core

pub const security_subcommands = ['status', 'probe', 'eac-check', 'plan']
pub const boot_subcommands = ['status', 'entries', 'eac-plan']

pub fn parse_security_cmd(args []string) !hornero_core.SecurityOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl security status')
	}
	sub := args[0]
	if sub !in security_subcommands {
		return error('unknown security subcommand: ${sub}.\nRun: horneroctl security --help')
	}
	mut mode := 'eac'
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
		if a == '--mode' {
			if sub != 'plan' {
				return error('--mode belongs to security plan.\nExample: horneroctl security plan --mode eac')
			}
			if i + 1 >= args.len || args[i + 1].starts_with('-') {
				return error('missing value for --mode.\nExample: horneroctl security plan --mode eac')
			}
			mode = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--mode=') {
			if sub != 'plan' {
				return error('--mode belongs to security plan.\nExample: horneroctl security plan --mode eac')
			}
			mode = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl security ${sub} --help')
		}
		return error('unexpected argument: ${a}.\nRun: horneroctl security --help')
	}
	return hornero_core.SecurityOptions{
		action:  sub
		mode:    mode
		dry_run: dry_run
		yes:     yes
	}
}

pub fn parse_boot_cmd(args []string) !hornero_core.BootOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl boot status')
	}
	sub := args[0]
	if sub !in boot_subcommands {
		return error('unknown boot subcommand: ${sub}.\nRun: horneroctl boot --help')
	}
	mut dry_run := false
	mut yes := false
	for a in args[1..] {
		if a == '--dry-run' {
			dry_run = true
			continue
		}
		if a == '--yes' {
			yes = true
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl boot ${sub} --help')
		}
		return error('unexpected argument: ${a}.\nRun: horneroctl boot --help')
	}
	return hornero_core.BootOptions{
		action:  sub
		dry_run: dry_run
		yes:     yes
	}
}
