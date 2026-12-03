module hornero_cli

import hornero_core

pub const kernel_subcommands = ['list', 'status', 'recommend', 'plan', 'install', 'switch', 'remove',
	'migrate']

pub fn parse_kernel_cmd(args []string) !hornero_core.KernelOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl kernel list')
	}
	sub := args[0]
	if sub !in kernel_subcommands {
		return error('unknown kernel subcommand: ${sub}.\nRun: horneroctl kernel --help')
	}
	mut plan_op := ''
	mut target := ''
	mut mode := ''
	mut next_boot := false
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
		if a == '--next-boot' {
			if sub !in ['switch', 'plan'] {
				return error('--next-boot belongs to kernel switch or plan.\nExample: horneroctl kernel switch linux-lts --next-boot --dry-run')
			}
			next_boot = true
			i++
			continue
		}
		if a == '--mode' {
			if sub != 'recommend' {
				return error('--mode belongs to kernel recommend.\nExample: horneroctl kernel recommend --mode gaming')
			}
			if i + 1 >= args.len || args[i + 1].starts_with('-') {
				return error('missing value for --mode.\nExample: horneroctl kernel recommend --mode gaming')
			}
			mode = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--mode=') {
			if sub != 'recommend' {
				return error('--mode belongs to kernel recommend.\nExample: horneroctl kernel recommend --mode gaming')
			}
			mode = a.all_after('=')
			i++
			continue
		}
		if a == '--target' {
			if sub != 'migrate' {
				return error('--target belongs to kernel migrate.\nExample: horneroctl kernel migrate --target linux-cachyos --dry-run')
			}
			if i + 1 >= args.len || args[i + 1].starts_with('-') {
				return error('missing value for --target.\nExample: horneroctl kernel migrate --target linux-cachyos --dry-run')
			}
			target = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--target=') {
			if sub != 'migrate' {
				return error('--target belongs to kernel migrate.\nExample: horneroctl kernel migrate --target linux-cachyos --dry-run')
			}
			target = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl kernel ${sub} --help')
		}
		if sub == 'plan' && plan_op.len == 0 {
			plan_op = a
			i++
			continue
		}
		if sub in ['plan', 'install', 'switch', 'remove'] && target.len == 0 {
			target = a
			i++
			continue
		}
		return error('unexpected argument: ${a}.\nRun: horneroctl kernel --help')
	}
	if sub in ['list', 'status'] && (dry_run || yes) {
		return error('kernel ${sub} is read-only and takes no --dry-run/--yes.\nExample: horneroctl kernel ${sub} --json')
	}
	if sub == 'recommend' && (dry_run || yes) {
		return error('kernel recommend is read-only and takes no --dry-run/--yes.\nExample: horneroctl kernel recommend --mode gaming')
	}
	if sub == 'plan' && (plan_op.len == 0 || target.len == 0) {
		return error('kernel plan requires <install|switch|remove> <kernel-id>.\nExample: horneroctl kernel plan install linux-lts')
	}
	if sub in ['install', 'switch', 'remove'] && target.len == 0 {
		return error('kernel ${sub} requires a kernel id.\nExample: horneroctl kernel ${sub} linux-lts --dry-run')
	}
	return hornero_core.KernelOptions{
		action:    sub
		plan_op:   plan_op
		target:    target
		mode:      mode
		next_boot: next_boot
		dry_run:   dry_run
		yes:       yes
	}
}
