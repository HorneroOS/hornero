module hornero_core

import os
import time
import x.json2

fn capture_tools_test_root(suffix string) string {
	root := os.join_path(os.temp_dir(), 'hornero-capture-tools-${os.getpid()}-${time.now().unix_milli()}-${suffix}')
	os.mkdir_all(root) or { panic(err) }
	return root
}

fn capture_tools_test_setup(root string) map[string]string {
	keys := ['XDG_DATA_HOME', 'HORNERO_USER_TESSDATA_DIR', 'HORNERO_TESSDATA_DIRS', 'TESSDATA_PREFIX',
		'HORNERO_TESSERACT_BIN', 'HORNERO_GRIM_BIN', 'HORNERO_SLURP_BIN', 'HORNERO_WL_COPY_BIN',
		'HORNERO_HYPRPICKER_BIN', 'HORNERO_TEST_CLIPBOARD_OUT']
	mut saved := map[string]string{}
	for k in keys {
		saved[k] = os.getenv(k)
		os.unsetenv(k)
	}
	os.setenv('XDG_DATA_HOME', '${root}/data', true)
	os.setenv('HORNERO_TEST_CLIPBOARD_OUT', '${root}/clipboard.txt', true)
	return saved
}

fn capture_tools_test_restore(saved map[string]string) {
	for k, v in saved {
		if v.len == 0 {
			os.unsetenv(k)
		} else {
			os.setenv(k, v, true)
		}
	}
}

fn capture_tools_write_exec(path string, body string) {
	os.mkdir_all(os.dir(path)) or { panic(err) }
	os.write_file(path, body) or { panic(err) }
	os.chmod(path, 0o755) or { panic(err) }
}

fn test_capture_ocr_langs_list_and_dir() {
	root := capture_tools_test_root('langs')
	saved := capture_tools_test_setup(root)
	defer {
		capture_tools_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	sys_tess := '${root}/sys-tessdata'
	user_tess := '${root}/data/hornero/tessdata'
	os.mkdir_all(sys_tess) or { panic(err) }
	os.mkdir_all(user_tess) or { panic(err) }
	os.write_file('${sys_tess}/eng.traineddata', 'eng') or { panic(err) }
	os.write_file('${user_tess}/spa.traineddata', 'spa') or { panic(err) }
	os.setenv('HORNERO_TESSDATA_DIRS', '${user_tess}:${sys_tess}', true)

	listed := capture_ocr_langs_report(CaptureOcrLangsOptions{ action: 'list' })
	assert listed.ok, listed.message
	assert listed.data['count'] == '2'
	langs := json2.decode[[]string](listed.data['languages']) or { panic(err) }
	assert langs == ['eng', 'spa']

	dirs := capture_ocr_langs_report(CaptureOcrLangsOptions{ action: 'dir' })
	assert dirs.ok
	assert dirs.data['user_dir'] == user_tess
	assert dirs.data['system_dir'] == '/usr/share/tessdata'
}

fn test_capture_ocr_dry_run_missing_tesseract_and_real_roundtrip() {
	root := capture_tools_test_root('ocr')
	saved := capture_tools_test_setup(root)
	defer {
		capture_tools_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	// Dry-run works even with missing binaries.
	os.setenv('HORNERO_TESSERACT_BIN', '/nonexistent-tesseract', true)
	os.setenv('HORNERO_GRIM_BIN', '/nonexistent-grim', true)
	os.setenv('HORNERO_SLURP_BIN', '/nonexistent-slurp', true)
	os.setenv('HORNERO_WL_COPY_BIN', '/nonexistent-wl-copy', true)

	dry := capture_ocr_report(CaptureOcrOptions{
		lang:    'eng+spa'
		region:  true
		dry_run: true
	})
	assert dry.ok, dry.message
	assert dry.data['dry_run'] == 'true'
	assert dry.data['lang'] == 'eng+spa'

	// Missing tesseract reports actionable guidance.
	missing_bin := capture_ocr_report(CaptureOcrOptions{
		lang: 'eng'
		yes:  true
	})
	assert !missing_bin.ok
	assert missing_bin.message.contains('pacman -S tesseract')

	// Full offline OCR round-trip with fake bins + multi-dir tessdata.
	sys_tess := '${root}/sys-tessdata'
	user_tess := '${root}/data/hornero/tessdata'
	os.mkdir_all(sys_tess) or { panic(err) }
	os.mkdir_all(user_tess) or { panic(err) }
	os.write_file('${sys_tess}/eng.traineddata', 'eng') or { panic(err) }
	os.write_file('${user_tess}/spa.traineddata', 'spa') or { panic(err) }
	os.setenv('HORNERO_TESSDATA_DIRS', '${user_tess}:${sys_tess}', true)

	fake_slurp := '${root}/bin/slurp'
	fake_grim := '${root}/bin/grim'
	fake_tess := '${root}/bin/tesseract'
	fake_wl_copy := '${root}/bin/wl-copy'
	capture_tools_write_exec(fake_slurp, '#!/bin/sh\necho "10,20 100x40"\n')
	capture_tools_write_exec(fake_grim, '#!/bin/sh\nout=""\nfor a in "\$@"; do out="\$a"; done\nprintf "PNG" > "\$out"\n')
	capture_tools_write_exec(fake_tess, '#!/bin/sh\nif [ "\$1" = "" ] || [ ! -f "\$1" ]; then exit 1; fi\necho "Estimating resolution as 150" >&2\nprintf "Hello Hornero OCR\\n" > "\$2.txt"\n')
	capture_tools_write_exec(fake_wl_copy, '#!/bin/sh\nprintf "%s" "\$2" > "\$HORNERO_TEST_CLIPBOARD_OUT"\n')
	os.setenv('HORNERO_SLURP_BIN', fake_slurp, true)
	os.setenv('HORNERO_GRIM_BIN', fake_grim, true)
	os.setenv('HORNERO_TESSERACT_BIN', fake_tess, true)
	os.setenv('HORNERO_WL_COPY_BIN', fake_wl_copy, true)

	// Request missing language fails cleanly.
	missing_lang := capture_ocr_report(CaptureOcrOptions{
		lang: 'jpn'
		yes:  true
	})
	assert !missing_lang.ok
	assert missing_lang.message.contains('missing Tesseract traineddata')

	// Successful multi-lang region OCR copies recognized text to fake wl-copy.
	ok := capture_ocr_report(CaptureOcrOptions{
		lang:   'eng+spa'
		region: true
		yes:    true
	})
	assert ok.ok, ok.message
	assert ok.data['text'] == 'Hello Hornero OCR'
	assert ok.data['clipboard'] == 'wl-copy'
	assert (os.read_file('${root}/clipboard.txt') or { '' }) == 'Hello Hornero OCR'
}

fn test_capture_color_hyprpicker_and_screencopy_fallback() {
	root := capture_tools_test_root('color')
	saved := capture_tools_test_setup(root)
	defer {
		capture_tools_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	fake_wl_copy := '${root}/bin/wl-copy'
	fake_hypr := '${root}/bin/hyprpicker'
	fake_slurp := '${root}/bin/slurp'
	fake_grim := '${root}/bin/grim'
	capture_tools_write_exec(fake_wl_copy, '#!/bin/sh\nprintf "%s" "\$2" > "\$HORNERO_TEST_CLIPBOARD_OUT"\n')
	capture_tools_write_exec(fake_hypr, '#!/bin/sh\necho "#FF8800"\n')
	capture_tools_write_exec(fake_slurp, '#!/bin/sh\necho "50,60 1x1"\n')
	// Write a valid 1x1 P6 PPM pixel: RGB (18, 52, 86) -> #123456 / rgb(18, 52, 86).
	capture_tools_write_exec(fake_grim, '#!/usr/bin/env python3\nimport sys\nout = sys.argv[-1]\nopen(out, "wb").write(b"P6\\n1 1\\n255\\n\\x12\\x34\\x56")\n')

	os.setenv('HORNERO_WL_COPY_BIN', fake_wl_copy, true)
	os.setenv('HORNERO_HYPRPICKER_BIN', fake_hypr, true)

	// Hyprpicker primary path.
	hp := capture_color_report(CaptureColorOptions{
		format: 'hex'
		yes:    true
	})
	assert hp.ok, hp.message
	assert hp.data['backend'] == 'hyprpicker'
	assert hp.data['color'] == '#ff8800'
	assert (os.read_file('${root}/clipboard.txt') or { '' }) == '#ff8800'

	// Screencopy fallback when hyprpicker is unavailable.
	os.setenv('HORNERO_HYPRPICKER_BIN', '/nonexistent-hyprpicker', true)
	os.setenv('HORNERO_SLURP_BIN', fake_slurp, true)
	os.setenv('HORNERO_GRIM_BIN', fake_grim, true)

	fb_hex := capture_color_report(CaptureColorOptions{
		format: 'hex'
		yes:    true
	})
	assert fb_hex.ok, fb_hex.message
	assert fb_hex.data['backend'] == 'grim+slurp'
	assert fb_hex.data['color'] == '#123456'
	assert (os.read_file('${root}/clipboard.txt') or { '' }) == '#123456'

	fb_rgb := capture_color_report(CaptureColorOptions{
		format: 'rgb'
		yes:    true
	})
	assert fb_rgb.ok, fb_rgb.message
	assert fb_rgb.data['color'] == 'rgb(18, 52, 86)'
	assert (os.read_file('${root}/clipboard.txt') or { '' }) == 'rgb(18, 52, 86)'

	// Runtime fallback when hyprpicker exits non-zero (e.g. under Niri).
	fail_hypr := '${root}/bin/hyprpicker-fail'
	capture_tools_write_exec(fail_hypr, '#!/bin/sh\necho "not running hyprland" >&2\nexit 1\n')
	os.setenv('HORNERO_HYPRPICKER_BIN', fail_hypr, true)

	nz_hex := capture_color_report(CaptureColorOptions{
		format: 'hex'
		yes:    true
	})
	assert nz_hex.ok, nz_hex.message
	assert nz_hex.data['backend'] == 'grim+slurp'
	assert nz_hex.data['color'] == '#123456'

	nz_rgb := capture_color_report(CaptureColorOptions{
		format: 'rgb'
		yes:    true
	})
	assert nz_rgb.ok, nz_rgb.message
	assert nz_rgb.data['backend'] == 'grim+slurp'
	assert nz_rgb.data['color'] == 'rgb(18, 52, 86)'

	// Runtime fallback when hyprpicker returns unparseable output.
	garbage_hypr := '${root}/bin/hyprpicker-garbage'
	capture_tools_write_exec(garbage_hypr, '#!/bin/sh\necho "not-a-color"\n')
	os.setenv('HORNERO_HYPRPICKER_BIN', garbage_hypr, true)
	gb_hex := capture_color_report(CaptureColorOptions{
		format: 'hex'
		yes:    true
	})
	assert gb_hex.ok, gb_hex.message
	assert gb_hex.data['backend'] == 'grim+slurp'
	assert gb_hex.data['color'] == '#123456'

	// Timeout exit code (124) does not re-prompt with slurp.
	timeout_hypr := '${root}/bin/hyprpicker-timeout'
	capture_tools_write_exec(timeout_hypr, '#!/bin/sh\nexit 124\n')
	os.setenv('HORNERO_HYPRPICKER_BIN', timeout_hypr, true)
	to_res := capture_color_report(CaptureColorOptions{
		format: 'hex'
		yes:    true
	})
	assert !to_res.ok
	assert to_res.message.contains('exit 124')
}

fn test_capture_ocr_file_mode_and_safety_rejections() {
	root := capture_tools_test_root('ocr-file')
	saved := capture_tools_test_setup(root)
	defer {
		capture_tools_test_restore(saved)
		os.rmdir_all(root) or {}
	}

	user_tess := '${root}/data/hornero/tessdata'
	prefix_tess := '${root}/prefix-tess'
	os.mkdir_all(user_tess) or { panic(err) }
	os.mkdir_all(prefix_tess) or { panic(err) }
	os.write_file('${user_tess}/eng.traineddata', 'eng') or { panic(err) }
	os.write_file('${prefix_tess}/fra.traineddata', 'fra') or { panic(err) }
	os.setenv('TESSDATA_PREFIX', '${prefix_tess}/', true)

	// TESSDATA_PREFIX priority sits between user tessdata dir and /usr/share/tessdata.
	dirs := capture_tessdata_dirs()
	assert dirs.len >= 3
	assert dirs[0] == user_tess
	assert dirs[1] == prefix_tess
	assert dirs[2] == '/usr/share/tessdata'

	fake_tess := '${root}/bin/tesseract'
	fake_wl_copy := '${root}/bin/wl-copy'
	capture_tools_write_exec(fake_tess, '#!/bin/sh\nif [ "\$1" = "" ] || [ ! -f "\$1" ]; then exit 1; fi\nprintf "File OCR OK\\n" > "\$2.txt"\n')
	capture_tools_write_exec(fake_wl_copy, '#!/bin/sh\nprintf "%s" "\$2" > "\$HORNERO_TEST_CLIPBOARD_OUT"\n')
	os.setenv('HORNERO_TESSERACT_BIN', fake_tess, true)
	os.setenv('HORNERO_WL_COPY_BIN', fake_wl_copy, true)
	os.setenv('HORNERO_GRIM_BIN', '/nonexistent-grim', true)
	os.setenv('HORNERO_SLURP_BIN', '/nonexistent-slurp', true)

	// ocr-langs list reports tesseract_present=true when tesseract exists, and includes TESSDATA_PREFIX langs.
	os.setenv('HORNERO_TESSDATA_DIRS', '${user_tess}:${prefix_tess}', true)
	listed := capture_ocr_langs_report(CaptureOcrLangsOptions{ action: 'list' })
	assert listed.ok, listed.message
	assert listed.data['tesseract_present'] == 'true'
	assert listed.data['tesseract'] == fake_tess
	langs := json2.decode[[]string](listed.data['languages']) or { panic(err) }
	assert 'eng' in langs
	assert 'fra' in langs

	// Staged multi-dir tessdata directory uses 0700 permissions.
	_, locations := capture_discover_tessdata_langs()
	staged_dir, staged_cleanup := capture_prepare_tessdata_dir('eng+fra', locations) or {
		panic(err)
	}
	assert staged_cleanup
	assert (os.stat(staged_dir) or { panic(err) }).mode & 0o777 == 0o700
	os.rmdir_all(staged_dir) or {}

	// Happy path with --file succeeds without grim/slurp and preserves the input file.
	input_png := '${root}/shot.png'
	os.write_file(input_png, 'PNGDATA') or { panic(err) }
	dry := capture_ocr_report(CaptureOcrOptions{
		file:    input_png
		lang:    'eng'
		dry_run: true
	})
	assert dry.ok, dry.message
	assert dry.data['file'] == input_png

	ok := capture_ocr_report(CaptureOcrOptions{
		file: input_png
		lang: 'eng'
		yes:  true
	})
	assert ok.ok, ok.message
	assert ok.data['text'] == 'File OCR OK'
	assert ok.data['file'] == os.real_path(input_png)
	assert os.is_file(input_png)
	assert (os.read_file('${root}/clipboard.txt') or { '' }) == 'File OCR OK'

	// tesseract_present=false when binary is missing.
	os.setenv('HORNERO_TESSERACT_BIN', '/nonexistent-tesseract', true)
	listed_missing := capture_ocr_langs_report(CaptureOcrLangsOptions{ action: 'list' })
	assert listed_missing.ok
	assert listed_missing.data['tesseract_present'] == 'false'

	// Safety rejections.
	conflict := capture_ocr_report(CaptureOcrOptions{
		file:   input_png
		region: true
		yes:    true
	})
	assert !conflict.ok
	assert conflict.message.contains('cannot be used together')

	trav := capture_ocr_report(CaptureOcrOptions{
		file: '${root}/../shot.png'
		yes:  true
	})
	assert !trav.ok
	assert trav.message.contains('traversal')

	sym_path := '${root}/link.png'
	os.symlink(input_png, sym_path) or { panic(err) }
	sym_res := capture_ocr_report(CaptureOcrOptions{
		file: sym_path
		yes:  true
	})
	assert !sym_res.ok
	assert sym_res.message.contains('symbolic link')

	dir_res := capture_ocr_report(CaptureOcrOptions{
		file: root
		yes:  true
	})
	assert !dir_res.ok

	missing_res := capture_ocr_report(CaptureOcrOptions{
		file: '${root}/does-not-exist.png'
		yes:  true
	})
	assert !missing_res.ok

	empty_path := '${root}/empty.png'
	os.write_file(empty_path, '') or { panic(err) }
	empty_res := capture_ocr_report(CaptureOcrOptions{
		file: empty_path
		yes:  true
	})
	assert !empty_res.ok
	assert empty_res.message.contains('empty')

	uri_res := capture_ocr_report(CaptureOcrOptions{
		file: 'file://${input_png}'
		yes:  true
	})
	assert !uri_res.ok
	assert uri_res.message.contains('file://')

	nul_res := capture_ocr_report(CaptureOcrOptions{
		file: '${root}/bad\0.png'
		yes:  true
	})
	assert !nul_res.ok
	assert nul_res.message.contains('NUL')

	big_path := '${root}/oversized.png'
	mut bf := os.create(big_path) or { panic(err) }
	bf.seek(33 * 1024 * 1024, .start) or { panic(err) }
	bf.write([u8(1)]) or { panic(err) }
	bf.close()
	big_res := capture_ocr_report(CaptureOcrOptions{
		file: big_path
		yes:  true
	})
	assert !big_res.ok
	assert big_res.message.contains('32 MiB')
}
