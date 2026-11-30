module hornero_core

import os
import time
import x.json2

// Local Tesseract OCR (`capture ocr`, `capture ocr-langs`) and
// compositor color picker (`capture color`), kept separate from
// `capture.v` so screenshot/recorder changes never conflict.

pub struct CaptureOcrOptions {
pub:
	lang    string = 'eng'
	region  bool
	dry_run bool
	yes     bool
}

pub struct CaptureOcrLangsOptions {
pub:
	action string = 'list' // list | dir
}

pub struct CaptureColorOptions {
pub:
	format  string = 'hex' // hex | rgb
	dry_run bool
	yes     bool
}

pub fn resolve_tesseract_bin() string {
	return leaf_bin('HORNERO_TESSERACT_BIN', 'tesseract')
}

pub fn resolve_grim_bin() string {
	return leaf_bin('HORNERO_GRIM_BIN', 'grim')
}

pub fn resolve_slurp_bin() string {
	return leaf_bin('HORNERO_SLURP_BIN', 'slurp')
}

pub fn resolve_wl_copy_bin() string {
	return leaf_bin('HORNERO_WL_COPY_BIN', 'wl-copy')
}

pub fn resolve_hyprpicker_bin() string {
	return leaf_bin('HORNERO_HYPRPICKER_BIN', 'hyprpicker')
}

pub fn capture_user_tessdata_dir() string {
	override := os.getenv('HORNERO_USER_TESSDATA_DIR')
	if override.len > 0 {
		return override
	}
	return os.join_path(resolve_paths().data_dir, 'hornero', 'tessdata')
}

pub fn capture_tessdata_dirs() []string {
	override := os.getenv('HORNERO_TESSDATA_DIRS')
	if override.len > 0 {
		mut out := []string{}
		for d in override.split(':') {
			if d.len > 0 && d !in out {
				out << d
			}
		}
		return out
	}
	mut dirs := [capture_user_tessdata_dir(), '/usr/share/tessdata']
	prefix := os.getenv('TESSDATA_PREFIX')
	if prefix.len > 0 && prefix !in dirs {
		dirs << prefix
	}
	return dirs
}

pub fn capture_valid_ocr_lang_spec(spec string) bool {
	if spec.len == 0 || spec.len > 64 {
		return false
	}
	for part in spec.split('+') {
		if part.len == 0 {
			return false
		}
		for c in part.bytes() {
			if !(c.is_alnum() || c == `_`) {
				return false
			}
		}
	}
	return true
}

fn capture_discover_tessdata_langs() ([]string, map[string]string) {
	mut langs := []string{}
	mut locations := map[string]string{}
	for dir in capture_tessdata_dirs() {
		if !os.is_dir(dir) || os.is_link(dir) {
			continue
		}
		entries := os.ls(dir) or { continue }
		for entry in entries.sorted() {
			if !entry.ends_with('.traineddata') {
				continue
			}
			full := os.join_path(dir, entry)
			if os.is_link(full) || !os.is_file(full) {
				continue
			}
			code := entry[..entry.len - '.traineddata'.len]
			if code.len > 0 && code !in langs {
				langs << code
				locations[code] = dir
			}
		}
	}
	langs.sort()
	return langs, locations
}

fn capture_prepare_tessdata_dir(lang_spec string, locations map[string]string) !(string, bool) {
	parts := lang_spec.split('+')
	mut missing := []string{}
	mut dirs := []string{}
	for p in parts {
		if p !in locations {
			missing << p
		} else {
			d := locations[p]
			if d !in dirs {
				dirs << d
			}
		}
	}
	if missing.len > 0 {
		return error('missing Tesseract traineddata for language(s): ${missing.join(', ')}. Install e.g. `sudo pacman -S tesseract-data-${missing[0]}` or place `<lang>.traineddata` in ${capture_user_tessdata_dir()}. Inspect installed languages with: horneroctl capture ocr-langs list')
	}
	if dirs.len == 1 {
		return dirs[0], false
	}
	// Requested multi-language combination spans both user and system tessdata dirs:
	// stage copies in a private temp directory so tesseract sees all of them in one --tessdata-dir.
	stage := os.join_path(os.temp_dir(), 'hornero-tessdata-${os.getpid()}-${time.now().unix_milli()}')
	os.mkdir_all(stage) or { return error('cannot stage tessdata directory: ${err.msg()}') }
	for p in parts {
		src := os.join_path(locations[p], '${p}.traineddata')
		dst := os.join_path(stage, '${p}.traineddata')
		os.cp(src, dst) or {
			os.rmdir_all(stage) or {}
			return error('cannot copy traineddata ${src}: ${err.msg()}')
		}
	}
	return stage, true
}

pub fn capture_ocr_langs_report(opts CaptureOcrLangsOptions) CommandResult {
	user_dir := capture_user_tessdata_dir()
	dirs := capture_tessdata_dirs()
	if opts.action == 'dir' {
		mut dirs_json := []json2.Any{}
		for d in dirs {
			dirs_json << json2.Any(d)
		}
		return ok_result('capture ocr-langs dir', 'User tessdata directory: ${user_dir}\nSearch directories: ${dirs.join(', ')}', {
			'user_dir':   user_dir
			'system_dir': '/usr/share/tessdata'
			'dirs':       json2.encode(dirs_json, escape_unicode: true)
		})
	}
	langs, locations := capture_discover_tessdata_langs()
	mut langs_json := []json2.Any{}
	mut loc_json := map[string]json2.Any{}
	for l in langs {
		langs_json << json2.Any(l)
		loc_json[l] = json2.Any(locations[l])
	}
	msg := if langs.len > 0 {
		'Installed OCR languages (${langs.len}): ${langs.join(', ')}'
	} else {
		'No Tesseract traineddata found in: ${dirs.join(', ')}. Place *.traineddata in ${user_dir} or install tesseract-data-eng.'
	}
	return ok_result('capture ocr-langs list', msg, {
		'languages': json2.encode(langs_json, escape_unicode: true)
		'locations': json2.encode(loc_json, escape_unicode: true)
		'user_dir':  user_dir
		'count':     langs.len.str()
	})
}

pub fn capture_ocr_report(opts CaptureOcrOptions) CommandResult {
	lang := if opts.lang.len > 0 { opts.lang } else { 'eng' }
	if !capture_valid_ocr_lang_spec(lang) {
		return fail_result('capture ocr', 'invalid OCR language specification "${lang}". Use codes like eng or eng+spa.')
	}
	if !opts.yes && !opts.dry_run {
		return fail_result('capture ocr', 'refusing to capture screen and write clipboard without --yes (preview with --dry-run).\nExample: horneroctl capture ocr --region --dry-run')
	}

	tess_bin := if opts.dry_run {
		b := resolve_tesseract_bin()
		if b.len > 0 { b } else { 'tesseract' }
	} else {
		b := resolve_tesseract_bin()
		if b.len == 0 || !capture_backend_present(b) {
			return fail_result('capture ocr', 'tesseract is not installed on PATH. Install it first: `sudo pacman -S tesseract tesseract-data-eng` (or set HORNERO_TESSERACT_BIN).')
		}
		b
	}
	grim_bin := capture_backend_or_placeholder(resolve_grim_bin(), 'grim', 'HORNERO_GRIM_BIN',
		opts.dry_run, 'horneroctl capture ocr --dry-run') or {
		return fail_result('capture ocr', err.msg())
	}
	slurp_bin := if opts.region {
		capture_backend_or_placeholder(resolve_slurp_bin(), 'slurp', 'HORNERO_SLURP_BIN',
			opts.dry_run, 'horneroctl capture ocr --region --dry-run') or {
			return fail_result('capture ocr', err.msg())
		}
	} else {
		''
	}
	wl_copy_bin := capture_backend_or_placeholder(resolve_wl_copy_bin(), 'wl-copy',
		'HORNERO_WL_COPY_BIN', opts.dry_run, 'horneroctl capture ocr --dry-run') or {
		return fail_result('capture ocr', err.msg())
	}

	if opts.dry_run {
		grim_cmd := if opts.region {
			'${command_line(slurp_bin, [])} | ${command_line(grim_bin, ['-g', '<region>', '<tmp.png>'])}'
		} else {
			command_line(grim_bin, ['<tmp.png>'])
		}
		tess_cmd := command_line(tess_bin, ['<tmp.png>', '<out_base>', '-l', lang])
		copy_cmd := command_line(wl_copy_bin, ['--', '<recognized-text>'])
		return ok_result('capture ocr', 'would run: ${grim_cmd} -> ${tess_cmd} -> ${copy_cmd}', {
			'dry_run':   'true'
			'lang':      lang
			'region':    opts.region.str()
			'tesseract': tess_bin
			'grim':      grim_bin
			'wl_copy':   wl_copy_bin
		})
	}

	_, locations := capture_discover_tessdata_langs()
	tessdata_dir, cleanup_tessdata := capture_prepare_tessdata_dir(lang, locations) or {
		return fail_result('capture ocr', err.msg())
	}
	defer {
		if cleanup_tessdata && tessdata_dir.len > 0 {
			os.rmdir_all(tessdata_dir) or {}
		}
	}

	priv_dir := os.join_path(os.temp_dir(), 'hornero-ocr-${os.getpid()}-${time.now().unix_milli()}')
	os.mkdir(priv_dir, os.MkdirParams{ mode: 0o700 }) or {
		return fail_result('capture ocr', 'cannot create private OCR temp directory: ${err.msg()}')
	}
	defer {
		os.rmdir_all(priv_dir) or {}
	}
	tmp_png := os.join_path(priv_dir, 'capture.png')
	out_base := os.join_path(priv_dir, 'ocr_out')
	out_txt := '${out_base}.txt'
	mut grim_args := []string{}
	if opts.region {
		slurp_rep := run_exec(ExecSpec{
			prog:        slurp_bin
			args:        []
			timeout_sec: screenshot_timeout_sec()
		})
		if !slurp_rep.ok {
			return fail_result('capture ocr', 'region selection cancelled or failed (slurp exit ${slurp_rep.exit_code})')
		}
		geom := slurp_rep.output.trim_space()
		if geom.len == 0 {
			return fail_result('capture ocr', 'slurp returned an empty region')
		}
		grim_args << '-g'
		grim_args << geom
	}
	grim_args << tmp_png
	grim_rep := run_exec(ExecSpec{
		prog:        grim_bin
		args:        grim_args
		timeout_sec: screenshot_timeout_sec()
	})
	if !grim_rep.ok || !os.is_file(tmp_png) {
		return fail_result('capture ocr', 'grim screenshot failed (exit ${grim_rep.exit_code}): ${grim_rep.output}')
	}

	// Write OCR output to out_base (.txt) so Tesseract stderr diagnostics
	// (such as "Estimating resolution as ...") never pollute recognized text.
	tess_rep := run_exec(ExecSpec{
		prog:        tess_bin
		args:        [tmp_png, out_base, '-l', lang, '--tessdata-dir', tessdata_dir]
		timeout_sec: 30
	})
	if !tess_rep.ok {
		return fail_result('capture ocr', 'tesseract OCR failed (exit ${tess_rep.exit_code}): ${tess_rep.output}')
	}
	raw_text := os.read_file(out_txt) or {
		return fail_result('capture ocr', 'tesseract produced no output file at ${out_txt}')
	}
	recognized := raw_text.replace('\0', '').trim_space()
	if recognized.len == 0 {
		return fail_result('capture ocr', 'tesseract recognized no text in the captured image')
	}
	copy_rep := run_exec(ExecSpec{
		prog:        wl_copy_bin
		args:        ['--', recognized]
		timeout_sec: 10
	})
	if !copy_rep.ok {
		return fail_result('capture ocr', 'wl-copy failed (exit ${copy_rep.exit_code}): ${copy_rep.output}')
	}
	return ok_result('capture ocr', 'recognized ${recognized.len} character(s) (${lang}) and copied to clipboard', {
		'lang':         lang
		'region':       opts.region.str()
		'tessdata_dir': tessdata_dir
		'text':         recognized
		'chars':        recognized.len.str()
		'clipboard':    'wl-copy'
	})
}

// extract_ppm_pixel_rgb parses a binary P6 PPM image (produced by `grim -t ppm`)
// and returns the (R, G, B) components of the first pixel.
pub fn extract_ppm_pixel_rgb(bytes []u8) !(u8, u8, u8) {
	mut idx := 0
	mut tokens := []string{}
	for idx < bytes.len && tokens.len < 4 {
		// Skip whitespace
		for idx < bytes.len && bytes[idx] in [` `, `\t`, `\r`, `\n`] {
			idx++
		}
		if idx >= bytes.len {
			break
		}
		// Skip comment lines starting with '#'
		if bytes[idx] == `#` {
			for idx < bytes.len && bytes[idx] != `\n` {
				idx++
			}
			continue
		}
		start := idx
		for idx < bytes.len && bytes[idx] !in [` `, `\t`, `\r`, `\n`, `#`] {
			idx++
		}
		tokens << bytes[start..idx].bytestr()
	}
	if tokens.len < 4 || tokens[0] != 'P6' {
		return error('expected binary P6 PPM image')
	}
	maxval := tokens[3].int()
	if maxval <= 0 || maxval > 255 {
		return error('unsupported PPM maxval ${tokens[3]}')
	}
	// Exactly one whitespace byte separates maxval from raw RGB bytes.
	if idx >= bytes.len {
		return error('truncated PPM pixel data')
	}
	idx++
	if idx + 3 > bytes.len {
		return error('PPM image has fewer than 3 pixel bytes')
	}
	return bytes[idx], bytes[idx + 1], bytes[idx + 2]
}

fn format_rgb_color(r u8, g u8, b u8, format string) string {
	if format == 'rgb' {
		return 'rgb(${r}, ${g}, ${b})'
	}
	return '#${r:02x}${g:02x}${b:02x}'
}

fn normalize_hyprpicker_color(raw string, format string) !string {
	s := raw.trim_space()
	if s.len == 0 {
		return error('hyprpicker returned an empty color')
	}
	if format == 'hex' {
		clean := if s.starts_with('#') { s[1..] } else { s }
		if clean.len == 6 {
			return '#${clean.to_lower()}'
		}
	}
	if format == 'rgb' {
		if s.starts_with('rgb(') && s.ends_with(')') {
			return s
		}
		parts := s.fields()
		if parts.len == 3 {
			return 'rgb(${parts[0]}, ${parts[1]}, ${parts[2]})'
		}
	}
	return s
}

pub fn capture_color_report(opts CaptureColorOptions) CommandResult {
	fmt := if opts.format.len > 0 { opts.format } else { 'hex' }
	if fmt !in ['hex', 'rgb'] {
		return fail_result('capture color', 'unknown color format "${fmt}"; expected hex or rgb')
	}
	if !opts.yes && !opts.dry_run {
		return fail_result('capture color', 'refusing to pick screen color without --yes (preview with --dry-run).\nExample: horneroctl capture color --format hex --dry-run')
	}
	hyprpicker_bin := resolve_hyprpicker_bin()
	use_hyprpicker := hyprpicker_bin.len > 0 && capture_backend_present(hyprpicker_bin)
	wl_copy_bin := capture_backend_or_placeholder(resolve_wl_copy_bin(), 'wl-copy',
		'HORNERO_WL_COPY_BIN', opts.dry_run, 'horneroctl capture color --dry-run') or {
		return fail_result('capture color', err.msg())
	}

	if opts.dry_run {
		if use_hyprpicker {
			cmd := command_line(hyprpicker_bin, ['-f', fmt, '-n'])
			return ok_result('capture color', 'would run: ${cmd} -> ${command_line(wl_copy_bin, [
				'--',
				'<color>',
			])}', {
				'dry_run': 'true'
				'format':  fmt
				'backend': 'hyprpicker'
			})
		}
		slurp_bin := capture_backend_or_placeholder(resolve_slurp_bin(), 'slurp', 'HORNERO_SLURP_BIN',
			true, 'horneroctl capture color --dry-run') or { 'slurp' }
		grim_bin := capture_backend_or_placeholder(resolve_grim_bin(), 'grim', 'HORNERO_GRIM_BIN',
			true, 'horneroctl capture color --dry-run') or { 'grim' }
		return ok_result('capture color', 'would run screencopy fallback: ${command_line(slurp_bin, ['-p'])} -> ${command_line(grim_bin, [
			'-g',
			'<pixel>',
			'-t',
			'ppm',
			'<tmp.ppm>',
		])} -> ${command_line(wl_copy_bin, ['--', '<color>'])}', {
			'dry_run': 'true'
			'format':  fmt
			'backend': 'grim+slurp'
		})
	}

	mut color_value := ''
	mut backend := ''
	if use_hyprpicker {
		backend = 'hyprpicker'
		rep := run_exec(ExecSpec{
			prog:        hyprpicker_bin
			args:        ['-f', fmt, '-n']
			timeout_sec: screenshot_timeout_sec()
		})
		if !rep.ok {
			return fail_result('capture color', 'hyprpicker cancelled or failed (exit ${rep.exit_code}): ${rep.output}')
		}
		color_value = normalize_hyprpicker_color(rep.output, fmt) or {
			return fail_result('capture color', err.msg())
		}
	} else {
		backend = 'grim+slurp'
		slurp_bin := capture_backend_or_placeholder(resolve_slurp_bin(), 'slurp', 'HORNERO_SLURP_BIN',
			false, 'horneroctl capture color --dry-run') or {
			return fail_result('capture color', 'neither hyprpicker nor slurp is available: ${err.msg()}')
		}
		grim_bin := capture_backend_or_placeholder(resolve_grim_bin(), 'grim', 'HORNERO_GRIM_BIN',
			false, 'horneroctl capture color --dry-run') or {
			return fail_result('capture color', 'neither hyprpicker nor grim is available: ${err.msg()}')
		}
		slurp_rep := run_exec(ExecSpec{
			prog:        slurp_bin
			args:        ['-p']
			timeout_sec: screenshot_timeout_sec()
		})
		if !slurp_rep.ok {
			return fail_result('capture color', 'pixel selection cancelled or failed (slurp exit ${slurp_rep.exit_code})')
		}
		geom := slurp_rep.output.trim_space()
		if geom.len == 0 {
			return fail_result('capture color', 'slurp -p returned an empty coordinate')
		}
		priv_color_dir := os.join_path(os.temp_dir(), 'hornero-color-${os.getpid()}-${time.now().unix_milli()}')
		os.mkdir(priv_color_dir, os.MkdirParams{ mode: 0o700 }) or {
			return fail_result('capture color', 'cannot create private color temp directory: ${err.msg()}')
		}
		defer {
			os.rmdir_all(priv_color_dir) or {}
		}
		tmp_ppm := os.join_path(priv_color_dir, 'pixel.ppm')
		grim_rep := run_exec(ExecSpec{
			prog:        grim_bin
			args:        ['-g', geom, '-t', 'ppm', tmp_ppm]
			timeout_sec: screenshot_timeout_sec()
		})
		if !grim_rep.ok || !os.is_file(tmp_ppm) {
			return fail_result('capture color', 'grim pixel capture failed (exit ${grim_rep.exit_code}): ${grim_rep.output}')
		}
		bytes := os.read_bytes(tmp_ppm) or {
			return fail_result('capture color', 'cannot read captured PPM pixel: ${err.msg()}')
		}
		r, g, b := extract_ppm_pixel_rgb(bytes) or {
			return fail_result('capture color', 'cannot parse captured PPM pixel: ${err.msg()}')
		}
		color_value = format_rgb_color(r, g, b, fmt)
	}

	copy_rep := run_exec(ExecSpec{
		prog:        wl_copy_bin
		args:        ['--', color_value]
		timeout_sec: 10
	})
	if !copy_rep.ok {
		return fail_result('capture color', 'wl-copy failed (exit ${copy_rep.exit_code}): ${copy_rep.output}')
	}
	return ok_result('capture color', 'picked ${color_value} (${backend}) and copied to clipboard', {
		'color':     color_value
		'format':    fmt
		'backend':   backend
		'clipboard': 'wl-copy'
	})
}
