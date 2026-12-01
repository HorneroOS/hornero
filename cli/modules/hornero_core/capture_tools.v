module hornero_core

import os
import time
import x.json2

// Local Tesseract OCR (`capture ocr`, `capture ocr-langs`) and
// compositor color picker (`capture color`), kept separate from
// `capture.v` so screenshot/recorder changes never conflict.

const capture_ocr_max_file_bytes = u64(32 * 1024 * 1024)

pub struct CaptureOcrOptions {
pub:
	lang    string = 'eng'
	file    string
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
	prefix := os.getenv('TESSDATA_PREFIX').trim_right('/')
	mut dirs := []string{}
	for cand in [capture_user_tessdata_dir(), prefix, '/usr/share/tessdata'] {
		if cand.len > 0 && cand !in dirs {
			dirs << cand
		}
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
	os.mkdir(stage, os.MkdirParams{ mode: 0o700 }) or {
		return error('cannot stage tessdata directory: ${err.msg()}')
	}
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
	mut dirs_json := []json2.Any{}
	for d in dirs {
		dirs_json << json2.Any(d)
	}
	encoded_dirs := json2.encode(dirs_json, escape_unicode: true)
	if opts.action == 'dir' {
		return ok_result('capture ocr-langs dir', 'User tessdata directory: ${user_dir}\nSearch directories: ${dirs.join(', ')}', {
			'user_dir':   user_dir
			'system_dir': '/usr/share/tessdata'
			'dirs':       encoded_dirs
		})
	}
	langs, locations := capture_discover_tessdata_langs()
	mut langs_json := []json2.Any{}
	mut loc_json := map[string]json2.Any{}
	for l in langs {
		langs_json << json2.Any(l)
		loc_json[l] = json2.Any(locations[l])
	}
	tess_bin := resolve_tesseract_bin()
	tess_present := tess_bin.len > 0 && capture_backend_present(tess_bin)
	msg := if langs.len > 0 {
		'Installed OCR languages (${langs.len}): ${langs.join(', ')}'
	} else {
		'No Tesseract traineddata found in: ${dirs.join(', ')}. Place *.traineddata in ${user_dir} or install tesseract-data-eng.'
	}
	return ok_result('capture ocr-langs list', msg, {
		'languages':         json2.encode(langs_json, escape_unicode: true)
		'locations':         json2.encode(loc_json, escape_unicode: true)
		'user_dir':          user_dir
		'dirs':              encoded_dirs
		'tesseract':         tess_bin
		'tesseract_present': tess_present.str()
		'count':             langs.len.str()
	})
}

fn capture_validate_ocr_file_syntax(raw_path string) !string {
	if raw_path.len == 0 {
		return error('OCR input file path must not be empty')
	}
	if raw_path.contains('\0') {
		return error('OCR input path must not contain NUL bytes')
	}
	if raw_path.starts_with('file://') {
		return error('OCR input path must be a local path, not a file:// URI: ${raw_path}')
	}
	if raw_path.split('/').any(it == '..') {
		return error('OCR input path must not contain ".." traversal segments: ${raw_path}')
	}
	if os.is_link(raw_path) {
		return error('OCR input path must not be a symbolic link: ${raw_path}')
	}
	return raw_path
}

pub fn capture_validate_ocr_file(raw_path string) !string {
	capture_validate_ocr_file_syntax(raw_path)!
	canonical := os.real_path(raw_path)
	if canonical.len == 0 || !os.exists(canonical) || os.is_dir(canonical) || os.is_link(canonical)
		|| !os.is_file(canonical) {
		return error('OCR input file does not exist or is not a regular file: ${raw_path}')
	}
	sz := os.file_size(canonical)
	if sz == 0 {
		return error('OCR input file is empty: ${canonical}')
	}
	if sz > capture_ocr_max_file_bytes {
		return error('OCR input file exceeds 32 MiB limit (${sz} bytes): ${canonical}')
	}
	return canonical
}

pub fn capture_ocr_report(opts CaptureOcrOptions) CommandResult {
	if opts.file.len > 0 && opts.region {
		return fail_result('capture ocr', '--file and --region cannot be used together')
	}
	lang := if opts.lang.len > 0 { opts.lang } else { 'eng' }
	if !capture_valid_ocr_lang_spec(lang) {
		return fail_result('capture ocr', 'invalid OCR language specification "${lang}". Use codes like eng or eng+spa.')
	}
	if !opts.yes && !opts.dry_run {
		return fail_result('capture ocr', 'refusing to capture screen and write clipboard without --yes (preview with --dry-run).\nExample: horneroctl capture ocr --region --dry-run')
	}
	mut validated_file := ''
	if opts.file.len > 0 {
		validated_file = if opts.dry_run {
			capture_validate_ocr_file_syntax(opts.file) or {
				return fail_result('capture ocr', err.msg())
			}
		} else {
			capture_validate_ocr_file(opts.file) or {
				return fail_result('capture ocr', err.msg())
			}
		}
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
	grim_bin := if opts.file.len == 0 {
		capture_backend_or_placeholder(resolve_grim_bin(), 'grim', 'HORNERO_GRIM_BIN',
			opts.dry_run, 'horneroctl capture ocr --dry-run') or {
			return fail_result('capture ocr', err.msg())
		}
	} else {
		''
	}
	slurp_bin := if opts.file.len == 0 && opts.region {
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
		copy_cmd := command_line(wl_copy_bin, ['--', '<recognized-text>'])
		if opts.file.len > 0 {
			tess_cmd := command_line(tess_bin, [validated_file, '<out_base>', '-l', lang])
			return ok_result('capture ocr', 'would run: ${tess_cmd} -> ${copy_cmd}', {
				'dry_run':   'true'
				'lang':      lang
				'region':    'false'
				'file':      validated_file
				'tesseract': tess_bin
				'wl_copy':   wl_copy_bin
			})
		}
		grim_cmd := if opts.region {
			'${command_line(slurp_bin, [])} | ${command_line(grim_bin, ['-g', '<region>', '<tmp.png>'])}'
		} else {
			command_line(grim_bin, ['<tmp.png>'])
		}
		tess_cmd := command_line(tess_bin, ['<tmp.png>', '<out_base>', '-l', lang])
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
	out_base := os.join_path(priv_dir, 'ocr_out')
	out_txt := '${out_base}.txt'
	mut input_png := validated_file
	if opts.file.len == 0 {
		tmp_png := os.join_path(priv_dir, 'capture.png')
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
		input_png = tmp_png
	}

	// Write OCR output to out_base (.txt) so Tesseract stderr diagnostics
	// (such as "Estimating resolution as ...") never pollute recognized text.
	tess_rep := run_exec(ExecSpec{
		prog:        tess_bin
		args:        [input_png, out_base, '-l', lang, '--tessdata-dir', tessdata_dir]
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
	mut result_data := {
		'lang':         lang
		'region':       opts.region.str()
		'tessdata_dir': tessdata_dir
		'text':         recognized
		'chars':        recognized.len.str()
		'clipboard':    'wl-copy'
	}
	if opts.file.len > 0 {
		result_data['file'] = input_png
	}
	return ok_result('capture ocr', 'recognized ${recognized.len} character(s) (${lang}) and copied to clipboard',
		result_data)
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

fn is_hex_string(s string) bool {
	if s.len == 0 {
		return false
	}
	for c in s.bytes() {
		if !((c >= `0` && c <= `9`) || (c >= `a` && c <= `f`) || (c >= `A` && c <= `F`)) {
			return false
		}
	}
	return true
}

fn is_uint8_string(s string) bool {
	if s.len == 0 || s.len > 3 {
		return false
	}
	for c in s.bytes() {
		if !c.is_digit() {
			return false
		}
	}
	v := s.int()
	return v >= 0 && v <= 255
}

fn normalize_hyprpicker_color(raw string, format string) !string {
	s := raw.trim_space()
	if s.len == 0 {
		return error('hyprpicker returned an empty color')
	}
	if format == 'hex' {
		clean := if s.starts_with('#') { s[1..] } else { s }
		if clean.len == 6 && is_hex_string(clean) {
			return '#${clean.to_lower()}'
		}
		return error('hyprpicker returned unparseable hex color: ${s}')
	}
	if format == 'rgb' {
		if s.starts_with('rgb(') && s.ends_with(')') {
			inner := s[4..s.len - 1]
			parts := inner.split(',').map(it.trim_space())
			if parts.len == 3 && parts.all(is_uint8_string(it)) {
				return 'rgb(${parts[0]}, ${parts[1]}, ${parts[2]})'
			}
			return error('hyprpicker returned unparseable rgb color: ${s}')
		}
		parts := s.fields()
		if parts.len == 3 && parts.all(is_uint8_string(it)) {
			return 'rgb(${parts[0]}, ${parts[1]}, ${parts[2]})'
		}
		return error('hyprpicker returned unparseable rgb color: ${s}')
	}
	return error('unknown color format "${format}"')
}

fn capture_color_screencopy(slurp_bin string, grim_bin string, fmt string) !string {
	slurp_rep := run_exec(ExecSpec{
		prog:        slurp_bin
		args:        ['-p']
		timeout_sec: screenshot_timeout_sec()
	})
	if !slurp_rep.ok {
		return error('pixel selection cancelled or failed (slurp exit ${slurp_rep.exit_code})')
	}
	geom := slurp_rep.output.trim_space()
	if geom.len == 0 {
		return error('slurp -p returned an empty coordinate')
	}
	priv_color_dir := os.join_path(os.temp_dir(), 'hornero-color-${os.getpid()}-${time.now().unix_milli()}')
	os.mkdir(priv_color_dir, os.MkdirParams{ mode: 0o700 }) or {
		return error('cannot create private color temp directory: ${err.msg()}')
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
		return error('grim pixel capture failed (exit ${grim_rep.exit_code}): ${grim_rep.output}')
	}
	bytes := os.read_bytes(tmp_ppm) or {
		return error('cannot read captured PPM pixel: ${err.msg()}')
	}
	r, g, b := extract_ppm_pixel_rgb(bytes) or {
		return error('cannot parse captured PPM pixel: ${err.msg()}')
	}
	return format_rgb_color(r, g, b, fmt)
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
	mut hypr_err := ''
	if use_hyprpicker {
		rep := run_exec(ExecSpec{
			prog:        hyprpicker_bin
			args:        ['-f', fmt, '-n']
			timeout_sec: screenshot_timeout_sec()
		})
		if rep.ok {
			if normalized := normalize_hyprpicker_color(rep.output, fmt) {
				backend = 'hyprpicker'
				color_value = normalized
			} else {
				hypr_err = err.msg()
			}
		} else {
			hypr_err = 'hyprpicker cancelled or failed (exit ${rep.exit_code}): ${rep.output}'
			// Do not re-prompt with slurp if hyprpicker timed out.
			if rep.exit_code == 124 || rep.exit_code == 137 {
				return fail_result('capture color', hypr_err)
			}
		}
	}
	if color_value.len == 0 {
		slurp_bin := resolve_slurp_bin()
		grim_bin := resolve_grim_bin()
		slurp_ok := slurp_bin.len > 0 && capture_backend_present(slurp_bin)
		grim_ok := grim_bin.len > 0 && capture_backend_present(grim_bin)
		if !slurp_ok || !grim_ok {
			if hypr_err.len > 0 {
				return fail_result('capture color', '${hypr_err} (screencopy fallback unavailable: install slurp and grim)')
			}
			if !slurp_ok {
				return fail_result('capture color', 'neither hyprpicker nor slurp is available')
			}
			return fail_result('capture color', 'neither hyprpicker nor grim is available')
		}
		backend = 'grim+slurp'
		color_value = capture_color_screencopy(slurp_bin, grim_bin, fmt) or {
			return fail_result('capture color', err.msg())
		}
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
