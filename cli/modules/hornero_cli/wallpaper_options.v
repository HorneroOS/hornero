module hornero_cli

import hornero_core

// Wallpaper option parser: `wallpaper <set|current|discover|download|thumb>`.
// Error strings always carry a correct Example (exit-2 contract).

// WallpaperCmdOptions covers `wallpaper set|current|discover|download|thumb`.
pub struct WallpaperCmdOptions {
pub:
	action    string // set | current | discover | download | thumb
	path      string // set target, current candidate, or download/thumb URL
	query     string // discover search query
	source    string = 'wikimedia'
	limit     int    = hornero_core.wallpaper_discover_default_limit
	min_width int
	color     string
	page      int = 1
	offset    int
	no_cache  bool
	name      string // download --name <slug>
	dest      string // download --dest <dir>
	dry_run   bool
	yes       bool
}

fn wallpaper_flag_example(action string) string {
	return match action {
		'discover' { 'horneroctl wallpaper discover "mountain landscape" --json' }
		'download' {
			'horneroctl wallpaper download https://w.wallhaven.cc/full/8o/wallhaven-8o29wy.jpg --dry-run'
		}
		'thumb' {
			'horneroctl wallpaper thumb https://www.artic.edu/iiif/2/12345/full/640,/0/default.jpg --dry-run'
		}
		'current' { 'horneroctl wallpaper current' }
		else { 'horneroctl wallpaper set ~/wall.jpg --dry-run' }
	}
}

fn wallpaper_consume_flag_val(args []string, i int, flag string, ex string) !(string, int) {
	a := args[i]
	if a.starts_with('${flag}=') {
		v := a.all_after('=')
		if v.len == 0 {
			return error('missing value for ${flag}.\nExample: ${ex}')
		}
		return v, i + 1
	}
	if i + 1 >= args.len || args[i + 1].starts_with('-') || args[i + 1].len == 0 {
		return error('missing value for ${flag}.\nExample: ${ex}')
	}
	return args[i + 1], i + 2
}

fn parse_positive_int_strict(raw string, flag string, max_val int, ex string) !int {
	if raw.len == 0 {
		return error('invalid value for ${flag}: empty.\nExample: ${ex}')
	}
	for b in raw.bytes() {
		if !b.is_digit() {
			return error('invalid value for ${flag}: ${raw}.\nExample: ${ex}')
		}
	}
	val := raw.int()
	if val < 1 || val > max_val {
		return error('${flag} must be between 1 and ${max_val} (got ${raw}).\nExample: ${ex}')
	}
	return val
}

fn parse_nonneg_int_strict(raw string, flag string, max_val int, ex string) !int {
	if raw.len == 0 {
		return error('invalid value for ${flag}: empty.\nExample: ${ex}')
	}
	for b in raw.bytes() {
		if !b.is_digit() {
			return error('invalid value for ${flag}: ${raw}.\nExample: ${ex}')
		}
	}
	val := raw.int()
	if val < 0 || val > max_val {
		return error('${flag} must be between 0 and ${max_val} (got ${raw}).\nExample: ${ex}')
	}
	return val
}

// parse_wallpaper_cmd parses `wallpaper <set|current|discover|download|thumb>` arguments.
pub fn parse_wallpaper_cmd(args []string) !WallpaperCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl wallpaper current')
	}
	action := args[0]
	if action !in ['set', 'current', 'discover', 'download', 'thumb'] {
		return error('unknown wallpaper subcommand: ${action}.\nRun: horneroctl wallpaper --help')
	}
	ex := wallpaper_flag_example(action)
	mut positionals := []string{}
	mut source := 'wikimedia'
	mut limit := hornero_core.wallpaper_discover_default_limit
	mut min_width := 0
	mut color := ''
	mut page := 1
	mut offset := 0
	mut has_page := false
	mut has_offset := false
	mut no_cache := false
	mut name := ''
	mut dest := ''
	mut dry_run := false
	mut yes := false
	mut i := 1
	for i < args.len {
		a := args[i]
		if a == '--dry-run' {
			if action == 'current' {
				return error('wallpaper current takes no flags.\nExample: horneroctl wallpaper current')
			}
			dry_run = true
			i++
			continue
		}
		if a == '--yes' {
			if action == 'current' {
				return error('wallpaper current takes no flags.\nExample: horneroctl wallpaper current')
			}
			if action in ['discover', 'thumb'] {
				return error('unknown flag: --yes.\nExample: ${ex}')
			}
			yes = true
			i++
			continue
		}
		if a == '--no-cache' {
			if action != 'discover' {
				return error('unknown flag: --no-cache.\nExample: ${ex}')
			}
			no_cache = true
			i++
			continue
		}
		if a == '--source' || a.starts_with('--source=') {
			if action != 'discover' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			val, next_i := wallpaper_consume_flag_val(args, i, '--source', ex)!
			norm_src := val.to_lower()
			if norm_src !in ['wikimedia', 'wallhaven', 'aic', 'nasa', 'met', 'all'] {
				return error('invalid --source "${val}" (expected wikimedia|wallhaven|aic|nasa|met|all).\nExample: ${ex}')
			}
			source = norm_src
			i = next_i
			continue
		}
		if a == '--limit' || a.starts_with('--limit=') {
			if action != 'discover' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			val, next_i := wallpaper_consume_flag_val(args, i, '--limit', ex)!
			limit = parse_positive_int_strict(val, '--limit', hornero_core.wallpaper_discover_max_limit,
				ex)!
			i = next_i
			continue
		}
		if a == '--min-width' || a.starts_with('--min-width=') {
			if action != 'discover' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			val, next_i := wallpaper_consume_flag_val(args, i, '--min-width', ex)!
			min_width = parse_positive_int_strict(val, '--min-width', 16384, ex)!
			i = next_i
			continue
		}
		if a == '--color' || a.starts_with('--color=') {
			if action != 'discover' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			val, next_i := wallpaper_consume_flag_val(args, i, '--color', ex)!
			color = hornero_core.normalize_hex_color(val) or {
				return error('${err.msg()}.\nExample: ${ex}')
			}
			i = next_i
			continue
		}
		if a == '--page' || a.starts_with('--page=') {
			if action != 'discover' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			val, next_i := wallpaper_consume_flag_val(args, i, '--page', ex)!
			page = parse_positive_int_strict(val, '--page', hornero_core.wallpaper_discover_max_page,
				ex)!
			has_page = true
			i = next_i
			continue
		}
		if a == '--offset' || a.starts_with('--offset=') {
			if action != 'discover' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			val, next_i := wallpaper_consume_flag_val(args, i, '--offset', ex)!
			offset = parse_nonneg_int_strict(val, '--offset', hornero_core.wallpaper_discover_max_offset,
				ex)!
			has_offset = true
			i = next_i
			continue
		}
		if a == '--name' || a.starts_with('--name=') {
			if action != 'download' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			val, next_i := wallpaper_consume_flag_val(args, i, '--name', ex)!
			name = val
			i = next_i
			continue
		}
		if a == '--dest' || a.starts_with('--dest=') {
			if action != 'download' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			val, next_i := wallpaper_consume_flag_val(args, i, '--dest', ex)!
			dest = val
			i = next_i
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: ${ex}')
		}
		positionals << a
		i++
	}
	match action {
		'set' {
			if positionals.len == 0 || positionals[0].len == 0 {
				return error('missing wallpaper path.\nExample: horneroctl wallpaper set ~/wall.jpg --dry-run')
			}
			if positionals.len > 1 {
				return error('unexpected argument: ${positionals[1]}.\nRun: horneroctl wallpaper --help')
			}
			return WallpaperCmdOptions{
				action:  action
				path:    positionals[0]
				dry_run: dry_run
				yes:     yes
			}
		}
		'current' {
			if positionals.len > 1 {
				return error('unexpected argument: ${positionals[1]}.\nRun: horneroctl wallpaper --help')
			}
			return WallpaperCmdOptions{
				action: action
				path:   if positionals.len == 1 { positionals[0] } else { '' }
			}
		}
		'discover' {
			query := positionals.join(' ').trim_space()
			if query.len == 0 {
				return error('missing search query.\nExample: ${ex}')
			}
			if has_page && has_offset {
				return error('--page and --offset are mutually exclusive.\nExample: ${ex}')
			}
			if source != 'wallhaven' && color.len > 0 {
				return error('--color filter is only supported with --source wallhaven.\nExample: horneroctl wallpaper discover "abstract" --source wallhaven --color ${color} --json')
			}
			return WallpaperCmdOptions{
				action:    action
				query:     query
				source:    source
				limit:     limit
				min_width: min_width
				color:     color
				page:      page
				offset:    offset
				no_cache:  no_cache
				dry_run:   dry_run
			}
		}
		'download' {
			if positionals.len == 0 {
				return error('missing wallpaper URL.\nExample: ${ex}')
			}
			if positionals.len > 1 {
				return error('unexpected argument: ${positionals[1]}.\nRun: horneroctl wallpaper --help')
			}
			return WallpaperCmdOptions{
				action:  action
				path:    positionals[0]
				name:    name
				dest:    dest
				dry_run: dry_run
				yes:     yes
			}
		}
		'thumb' {
			if positionals.len == 0 {
				return error('missing thumbnail URL.\nExample: ${ex}')
			}
			if positionals.len > 1 {
				return error('unexpected argument: ${positionals[1]}.\nRun: horneroctl wallpaper --help')
			}
			return WallpaperCmdOptions{
				action:  action
				path:    positionals[0]
				dry_run: dry_run
			}
		}
		else {
			return error('unknown wallpaper subcommand: ${action}.\nRun: horneroctl wallpaper --help')
		}
	}
}
