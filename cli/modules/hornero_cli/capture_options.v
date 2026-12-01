module hornero_cli

// Capture option parser: `capture <screenshot|record|clipboard|status> ...`.
// Error strings always carry a correct Example (exit-2 contract).
// screenshot and record leaves mutate (files, recorder processes) and
// take --dry-run/--yes; clipboard only opens read views and takes
// --dry-run (no --yes, like `welcome open`); status is read-only and
// takes no flags at all.

// CaptureCmdOptions covers the whole capture group. group selects the
// capture surface; leaf is the record or ocr-langs action, else ''.
pub struct CaptureCmdOptions {
pub:
	group      string // screenshot | record | clipboard | status | ocr | ocr-langs | color
	leaf       string // record or ocr-langs action, else ''
	region     bool
	fullscreen bool
	sound      bool
	sr         bool
	fps        int    // record start fps, default 30
	output     string // screenshot --output
	backend    string // clipboard --backend, default auto
	lang       string = 'eng' // ocr --lang
	file       string // ocr --file
	format     string = 'hex' // color --format (hex | rgb)
	dry_run    bool
	yes        bool
}

fn capture_opt_example(group string, leaf string) string {
	if group == 'status' {
		return 'horneroctl capture status'
	}
	if group == 'ocr-langs' {
		return 'horneroctl capture ocr-langs list'
	}
	if group == 'record' && leaf.len > 0 {
		return 'horneroctl capture record ${leaf} --dry-run'
	}
	if group.len > 0 {
		return 'horneroctl capture ${group} --dry-run'
	}
	return 'horneroctl capture screenshot --dry-run'
}

// parse_capture_cmd parses `capture <screenshot|record|clipboard|status|ocr|ocr-langs|color>` args.
pub fn parse_capture_cmd(args []string) !CaptureCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl capture screenshot --dry-run')
	}
	group := args[0]
	if group !in ['screenshot', 'record', 'clipboard', 'status', 'ocr', 'ocr-langs', 'color'] {
		return error('unknown capture subcommand: ${group}.\nRun: horneroctl capture --help')
	}
	mut leaf := ''
	mut rest := args[1..].clone()
	if group == 'record' {
		if rest.len == 0 {
			return error('missing record action.\nExample: horneroctl capture record start --dry-run')
		}
		if rest[0] !in ['start', 'stop', 'pause'] {
			return error('unknown record action: ${rest[0]}.\nRun: horneroctl capture --help')
		}
		leaf = rest[0]
		rest = rest[1..].clone()
	} else if group == 'ocr-langs' {
		if rest.len == 0 {
			leaf = 'list'
		} else if rest[0] in ['list', 'dir'] {
			leaf = rest[0]
			rest = rest[1..].clone()
		} else if rest[0].starts_with('-') {
			leaf = 'list'
		} else {
			return error('unknown ocr-langs action: ${rest[0]}.\nExample: horneroctl capture ocr-langs list')
		}
	}
	mut region := false
	mut fullscreen := false
	mut sound := false
	mut sr := false
	mut fps := 30
	mut fps_seen := false
	mut output := ''
	mut backend := 'auto'
	mut lang := 'eng'
	mut file := ''
	mut format := 'hex'
	mut dry_run := false
	mut yes := false
	ex := capture_opt_example(group, leaf)
	mut i := 0
	for i < rest.len {
		a := rest[i]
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
		if a == '--fullscreen' {
			if group != 'screenshot' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			fullscreen = true
			i++
			continue
		}
		if a == '--region' {
			if group in ['screenshot', 'ocr'] {
				region = true
				i++
				continue
			}
			if group == 'record' && leaf == 'start' {
				region = true
				i++
				continue
			}
			return error('unknown flag: ${a}.\nExample: ${ex}')
		}
		if a == '--lang' {
			if group != 'ocr' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			if i + 1 >= rest.len || rest[i + 1].starts_with('-') {
				return error('missing value for --lang.\nExample: horneroctl capture ocr --lang eng+spa --dry-run')
			}
			lang = rest[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--lang=') {
			if group != 'ocr' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			lang = a.all_after('=')
			if lang.len == 0 {
				return error('missing value for --lang.\nExample: horneroctl capture ocr --lang eng+spa --dry-run')
			}
			i++
			continue
		}
		if a == '--file' {
			if group != 'ocr' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			if i + 1 >= rest.len || rest[i + 1].len == 0 || rest[i + 1].starts_with('-') {
				return error('missing value for --file.\nExample: horneroctl capture ocr --file /tmp/capture.png --yes')
			}
			file = rest[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--file=') {
			if group != 'ocr' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			file = a.all_after('=')
			if file.len == 0 {
				return error('missing value for --file.\nExample: horneroctl capture ocr --file /tmp/capture.png --yes')
			}
			i++
			continue
		}
		if a == '--format' {
			if group != 'color' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			if i + 1 >= rest.len || rest[i + 1].starts_with('-') {
				return error('missing value for --format.\nExample: horneroctl capture color --format hex --dry-run')
			}
			format = rest[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--format=') {
			if group != 'color' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			format = a.all_after('=')
			if format.len == 0 {
				return error('missing value for --format.\nExample: horneroctl capture color --format hex --dry-run')
			}
			i++
			continue
		}
		if a == '--sound' {
			if group == 'record' && leaf == 'start' {
				sound = true
				i++
				continue
			}
			return error('unknown flag: ${a}.\nExample: ${ex}')
		}
		if a == '--sr' {
			if group == 'record' && leaf == 'start' {
				sr = true
				i++
				continue
			}
			return error('unknown flag: ${a}.\nExample: ${ex}')
		}
		if a == '--fps' {
			if group != 'record' || leaf != 'start' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			if i + 1 >= rest.len || rest[i + 1].starts_with('-') {
				return error('missing value for --fps.\nExample: horneroctl capture record start --fps 60 --dry-run')
			}
			fps = rest[i + 1].int()
			if fps <= 0 {
				return error('invalid --fps value: ${rest[i + 1]} (positive integer).\nExample: horneroctl capture record start --fps 60 --dry-run')
			}
			fps_seen = true
			i += 2
			continue
		}
		if a.starts_with('--fps=') {
			if group != 'record' || leaf != 'start' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			fps = a.all_after('=').int()
			if fps <= 0 {
				return error('invalid --fps value: ${a.all_after('=')} (positive integer).\nExample: horneroctl capture record start --fps 60 --dry-run')
			}
			fps_seen = true
			i++
			continue
		}
		if a == '--output' {
			if group != 'screenshot' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			if i + 1 >= rest.len || rest[i + 1].starts_with('-') {
				return error('missing value for --output.\nExample: horneroctl capture screenshot --output ~/shot.png --dry-run')
			}
			output = rest[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--output=') {
			if group != 'screenshot' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			output = a.all_after('=')
			if output.len == 0 {
				return error('missing value for --output.\nExample: horneroctl capture screenshot --output ~/shot.png --dry-run')
			}
			i++
			continue
		}
		if a == '--backend' {
			if group != 'clipboard' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			if i + 1 >= rest.len || rest[i + 1].starts_with('-') {
				return error('missing value for --backend.\nExample: horneroctl capture clipboard --backend copyq --dry-run')
			}
			backend = rest[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--backend=') {
			if group != 'clipboard' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			backend = a.all_after('=')
			if backend.len == 0 {
				return error('missing value for --backend.\nExample: horneroctl capture clipboard --backend copyq --dry-run')
			}
			i++
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: ${ex}')
		}
		return error('unexpected argument: ${a}.\nRun: horneroctl capture --help')
	}
	if group == 'screenshot' && (sound || sr || fps_seen) {
		return error('unexpected recording flag for screenshot.\nExample: horneroctl capture screenshot --dry-run')
	}
	if group == 'record' && leaf != 'start' && (region || sound || sr || fps_seen) {
		return error('record ${leaf} takes no recording flags.\nExample: horneroctl capture record ${leaf} --dry-run')
	}
	if group == 'record' && output.len > 0 {
		return error('unexpected argument: ${output}.\nRun: horneroctl capture --help')
	}
	if group == 'clipboard' && (region || fullscreen || sound || sr || fps_seen || output.len > 0) {
		return error('clipboard takes only --backend.\nExample: horneroctl capture clipboard --backend copyq --dry-run')
	}
	if backend !in ['auto', 'copyq', 'cliphist', 'minimal'] {
		return error('unknown backend: ${backend}.\nValid values: auto copyq cliphist minimal.\nExample: horneroctl capture clipboard --backend copyq --dry-run')
	}
	if group == 'clipboard' && yes {
		return error('capture clipboard needs no --yes (it only opens read views).\nExample: horneroctl capture clipboard --dry-run')
	}
	if group == 'status' && (yes || dry_run) {
		return error('capture status is read-only and takes no flags.\nExample: horneroctl capture status')
	}
	if group == 'ocr-langs' && (yes || dry_run) {
		return error('capture ocr-langs is read-only and takes no mutation flags.\nExample: horneroctl capture ocr-langs list')
	}
	if group == 'color' && format !in ['hex', 'rgb'] {
		return error('unknown color format: ${format}.\nValid values: hex rgb.\nExample: horneroctl capture color --format hex --dry-run')
	}
	if group == 'ocr' && file.len > 0 && region {
		return error('--file and --region cannot be used together.\nExample: horneroctl capture ocr --file /tmp/capture.png --yes')
	}
	if sr {
		region = true
		sound = true
	}
	return CaptureCmdOptions{
		group:      group
		leaf:       leaf
		region:     region
		fullscreen: fullscreen
		sound:      sound
		sr:         sr
		fps:        fps
		output:     output
		backend:    backend
		lang:       lang
		file:       file
		format:     format
		dry_run:    dry_run
		yes:        yes
	}
}
