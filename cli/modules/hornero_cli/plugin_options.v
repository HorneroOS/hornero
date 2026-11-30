module hornero_cli

pub struct PluginCmdOptions {
pub:
	leaf              string
	value             string
	dry_run           bool
	yes               bool
	offline           bool
	edition           string
	name              string
	author            string
	desc              string
	license           string
	dir               string
	expected_revision string
	// plugin action <list|check|run> positionals (hornero#408).
	action_plugin string
	action_name   string
	action_arg    string
}

pub fn parse_plugin(args []string) !PluginCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl plugin list')
	}
	leaf := args[0]
	if leaf !in ['install', 'install-local', 'remove', 'list', 'validate', 'new', 'enable', 'disable',
		'trust', 'catalog', 'community', 'action', 'composition'] {
		return error('unknown plugin subcommand: ${leaf}.\nRun: horneroctl plugin --help')
	}
	mut value := ''
	mut action_plugin := ''
	mut action_name := ''
	mut action_arg := ''
	mut name := ''
	mut author := ''
	mut desc := ''
	mut license := ''
	mut dir := ''
	mut edition := ''
	mut expected_revision := ''
	mut dry_run := false
	mut yes := false
	mut offline := false
	mut i := 1
	for i < args.len {
		arg := args[i]
		if arg == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if arg == '--yes' {
			yes = true
			i++
			continue
		}
		if arg == '--offline' {
			if leaf != 'catalog' {
				return error('--offline is only valid with plugin catalog.\nExample: horneroctl plugin catalog --offline --json')
			}
			offline = true
			i++
			continue
		}
		if arg == '--edition' {
			if leaf != 'composition' {
				return error('--edition is only valid with plugin composition.\nExample: horneroctl plugin composition --edition desktop --json')
			}
			if i + 1 >= args.len || args[i + 1].starts_with('-') {
				return error('missing value for --edition.\nExample: horneroctl plugin composition --edition desktop --json')
			}
			edition = args[i + 1]
			i += 2
			continue
		}
		if arg.starts_with('--edition=') {
			if leaf != 'composition' {
				return error('--edition is only valid with plugin composition.\nExample: horneroctl plugin composition --edition desktop --json')
			}
			edition = arg.all_after('=')
			if edition.len == 0 {
				return error('missing value for --edition.\nExample: horneroctl plugin composition --edition desktop --json')
			}
			i++
			continue
		}
		if arg == '--revision' {
			if i + 1 >= args.len || args[i + 1].starts_with('--') {
				return error('missing value for --revision.\nExample: horneroctl plugin catalog install hornero-pomodoro --revision <catalogue-commit> --yes')
			}
			expected_revision = args[i + 1]
			i += 2
			continue
		}
		if arg in ['--name', '--author', '--description', '--license', '--dir'] {
			if i + 1 >= args.len || args[i + 1].starts_with('--') {
				return error('missing value for ${arg}.\nExample: horneroctl plugin new example-clock --name "Example Clock" --author "Your Name" --description "A clock widget" --license MIT --dir ./example-clock --dry-run')
			}
			option_value := args[i + 1]
			match arg {
				'--name' { name = option_value }
				'--author' { author = option_value }
				'--description' { desc = option_value }
				'--license' { license = option_value }
				'--dir' { dir = option_value }
				else {}
			}
			i += 2
			continue
		}
		if arg.starts_with('-') {
			return error('unknown flag: ${arg}.\nExample: horneroctl plugin install https://github.com/example/plugin.git --dry-run')
		}
		if value.len > 0 {
			if leaf == 'catalog' && name.len == 0 {
				// plugin catalog install <id>: second positional is the id.
				name = arg
				i++
				continue
			}
			if leaf == 'action' {
				// plugin action <list|check|run> <plugin> [action] [arg]
				if action_plugin.len == 0 {
					action_plugin = arg
					i++
					continue
				}
				if action_name.len == 0 {
					action_name = arg
					i++
					continue
				}
				if action_arg.len == 0 {
					action_arg = arg
					i++
					continue
				}
			}
			return error('unexpected argument: ${arg}.\nRun: horneroctl plugin --help')
		}
		value = arg
		i++
	}
	if leaf == 'new' {
		if value.len == 0 {
			return error('missing plugin id.\nExample: horneroctl plugin new example-clock --name "Example Clock" --author "Your Name" --description "A clock widget" --license MIT --dir ./example-clock --dry-run')
		}
		if name.trim_space().len == 0 || author.trim_space().len == 0 || desc.trim_space().len == 0 || license.len == 0 || dir.len == 0 {
			return error('plugin new requires --name, --author, --description, --license, and --dir.\nExample: horneroctl plugin new example-clock --name "Example Clock" --author "Your Name" --description "A clock widget" --license MIT --dir ./example-clock --dry-run')
		}
		if license != 'MIT' {
			return error('plugin new currently generates the MIT license text only; create other license files manually and validate the package.')
		}
		if dry_run == yes {
			return error('plugin new requires exactly one of --dry-run or --yes.')
		}
	} else if leaf != 'catalog' && (name.len > 0 || author.len > 0 || desc.len > 0 || license.len > 0 || dir.len > 0) {
		return error('plugin metadata flags are only valid with plugin new.\nRun: horneroctl plugin new --help')
	}
	if leaf == 'list' && (value.len > 0 || dry_run || yes) {
		return error('plugin list takes no arguments.\nExample: horneroctl plugin list --json')
	}
	if leaf == 'composition' {
		if value.len > 0 || dry_run || yes {
			return error('plugin composition is read-only and accepts only --edition.\nExample: horneroctl plugin composition --edition desktop --json')
		}
		if edition.len > 0 && edition !in ['desktop', 'studio', 'gaming', 'server', 'agents'] {
			return error('unknown edition: ${edition}.\nValid editions: desktop, studio, gaming, server, agents.\nExample: horneroctl plugin composition --edition desktop --json')
		}
	}
	if expected_revision.len > 0 && (leaf != 'catalog' || value !in ['install', 'update']) {
		return error('--revision is only valid with plugin catalog install/update')
	}
	if offline && (leaf != 'catalog' || value.len > 0) {
		return error('--offline is only valid with plugin catalog.\nExample: horneroctl plugin catalog --offline --json')
	}
	if leaf == 'community' && (value != 'list' || dry_run || yes) {
		return error('plugin community supports only the read/list command.\nExample: horneroctl plugin community list --json')
	}
	if leaf in ['install', 'install-local', 'remove', 'validate'] && value.len == 0 {
		return error('missing value.\nExample: horneroctl plugin ${leaf} <source-or-id>')
	}
	if leaf in ['validate', 'list'] && (dry_run || yes) {
		return error('plugin ${leaf} is read-only and takes no mutation flags.\nExample: horneroctl plugin ${leaf}')
	}
	if leaf == 'action' {
		if value !in ['list', 'check', 'run'] {
			return error('plugin action needs list, check, or run.\nExample: horneroctl plugin action list')
		}
		if name.len > 0 || author.len > 0 || desc.len > 0 || license.len > 0 || dir.len > 0 {
			return error('plugin metadata flags are only valid with plugin new.\nRun: horneroctl plugin new --help')
		}
		if value == 'list' && (action_name.len > 0 || action_arg.len > 0 || dry_run || yes) {
			return error('plugin action list is read-only.\nExample: horneroctl plugin action list example-clock')
		}
		if value == 'check' && (dry_run || yes) {
			return error('plugin action check only simulates a policy decision and takes no mutation flags.\nExample: horneroctl plugin action check example-clock system_info')
		}
		if value in ['check', 'run'] && (action_plugin.len == 0 || action_name.len == 0) {
			return error('plugin action ${value} needs a plugin id and an action name.\nExample: horneroctl plugin action ${value} example-clock system_info')
		}
		if value == 'run' && dry_run && yes {
			return error('plugin action run accepts at most one of --dry-run or --yes.\nExample: horneroctl plugin action run example-clock system_info')
		}
	}
	return PluginCmdOptions{
		leaf:              leaf
		value:             value
		dry_run:           dry_run
		yes:               yes
		offline:           offline
		edition:           edition
		name:              name
		author:            author
		desc:              desc
		license:           license
		dir:               dir
		expected_revision: expected_revision
		action_plugin:     action_plugin
		action_name:       action_name
		action_arg:        action_arg
	}
}
