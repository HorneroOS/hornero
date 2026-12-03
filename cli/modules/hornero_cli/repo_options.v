module hornero_cli

import hornero_core

pub const repo_subcommands = ['status', 'plan', 'apply', 'remove-provider']

pub fn parse_repo_cmd(args []string) !hornero_core.RepoOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl repo status')
	}
	sub := args[0]
	if sub !in repo_subcommands {
		return error('unknown repo subcommand: ${sub}.\nRun: horneroctl repo --help')
	}
	mut target := ''
	mut isa := 'auto'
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
		if a == '--isa' {
			if sub !in ['plan', 'apply'] {
				return error('--isa belongs to repo plan or apply.\nExample: horneroctl repo plan level1 --isa v3')
			}
			if i + 1 >= args.len || args[i + 1].starts_with('-') {
				return error('missing value for --isa.\nExample: horneroctl repo plan level1 --isa v3')
			}
			isa = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--isa=') {
			if sub !in ['plan', 'apply'] {
				return error('--isa belongs to repo plan or apply.\nExample: horneroctl repo plan level1 --isa v3')
			}
			isa = a.all_after('=')
			i++
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl repo ${sub} --help')
		}
		if sub in ['plan', 'apply', 'remove-provider'] && target.len == 0 {
			target = a
			i++
			continue
		}
		return error('unexpected argument: ${a}.\nRun: horneroctl repo --help')
	}
	if sub == 'status' && (dry_run || yes) {
		return error('repo status is read-only and takes no --dry-run/--yes.\nExample: horneroctl repo status --json')
	}
	if sub in ['plan', 'apply'] && target.len == 0 {
		return error('repo ${sub} requires a level (level1|level2|level3${if sub == 'plan' {
			'|disable'
		} else {
			''
		}}).\nExample: horneroctl repo ${sub} level1 --dry-run')
	}
	if sub == 'remove-provider' && target.len == 0 {
		return error('repo remove-provider requires a provider name.\nExample: horneroctl repo remove-provider cachyos --dry-run')
	}
	return hornero_core.RepoOptions{
		action:  sub
		target:  target
		isa:     isa
		dry_run: dry_run
		yes:     yes
	}
}
