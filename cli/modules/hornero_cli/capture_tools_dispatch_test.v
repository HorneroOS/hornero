module hornero_cli

import os
import time

fn test_capture_tools_help_parser_and_dispatch() {
	assert command_help('capture').contains('capture ocr')
	assert command_help('capture').contains('--file')
	assert command_help('capture').contains('capture color')
	assert command_help('capture ocr').contains('--file')
	assert command_help('capture ocr').contains('Examples:')
	assert command_help('capture ocr-langs').contains('Examples:')
	assert command_help('capture color').contains('Examples:')

	assert dispatch(['horneroctl', 'capture', 'ocr', '--help']) == 0
	assert dispatch(['horneroctl', 'capture', 'ocr-langs', '--help']) == 0
	assert dispatch(['horneroctl', 'capture', 'color', '--help']) == 0

	assert dispatch(['horneroctl', 'capture', 'ocr', '--lang']) == 2
	assert dispatch(['horneroctl', 'capture', 'ocr', '--file']) == 2
	assert dispatch(['horneroctl', 'capture', 'ocr', '--file=']) == 2
	assert dispatch(['horneroctl', 'capture', 'ocr', '--file', '/tmp/a.png', '--region']) == 2
	assert dispatch(['horneroctl', 'capture', 'color', '--file', '/tmp/a.png']) == 2
	assert dispatch(['horneroctl', 'capture', 'ocr', '--format', 'hex']) == 2
	assert dispatch(['horneroctl', 'capture', 'ocr-langs', 'bogus']) == 2
	assert dispatch(['horneroctl', 'capture', 'ocr-langs', 'list', '--yes']) == 2
	assert dispatch(['horneroctl', 'capture', 'color', '--format', 'hsl']) == 2
	assert dispatch(['horneroctl', 'capture', 'color', '--region']) == 2

	o_ocr := parse_capture_cmd(['ocr', '--lang', 'eng+spa', '--region', '--dry-run']) or {
		panic(err)
	}
	assert o_ocr.group == 'ocr' && o_ocr.lang == 'eng+spa' && o_ocr.region && o_ocr.dry_run
	o_ocr_file := parse_capture_cmd(['ocr', '--file=/tmp/test.png', '--lang', 'eng', '--yes']) or {
		panic(err)
	}
	assert o_ocr_file.group == 'ocr' && o_ocr_file.file == '/tmp/test.png' && o_ocr_file.lang == 'eng'
		&& o_ocr_file.yes
	o_col := parse_capture_cmd(['color', '--format=rgb', '--dry-run']) or { panic(err) }
	assert o_col.group == 'color' && o_col.format == 'rgb' && o_col.dry_run

	root := os.join_path(os.temp_dir(), 'hornero-captools-dt-${os.getpid()}-${time.now().unix_milli()}')
	os.mkdir_all(root) or { panic(err) }
	saved_data := os.getenv('XDG_DATA_HOME')
	saved_dirs := os.getenv('HORNERO_TESSDATA_DIRS')
	saved_tess := os.getenv('HORNERO_TESSERACT_BIN')
	saved_grim := os.getenv('HORNERO_GRIM_BIN')
	saved_slurp := os.getenv('HORNERO_SLURP_BIN')
	saved_wl_copy := os.getenv('HORNERO_WL_COPY_BIN')
	saved_hypr := os.getenv('HORNERO_HYPRPICKER_BIN')
	saved_clip := os.getenv('HORNERO_TEST_CLIPBOARD_OUT')
	os.setenv('XDG_DATA_HOME', '${root}/data', true)
	os.setenv('HORNERO_TESSDATA_DIRS', '${root}/data/hornero/tessdata', true)
	defer {
		for k, v in {
			'XDG_DATA_HOME':              saved_data
			'HORNERO_TESSDATA_DIRS':      saved_dirs
			'HORNERO_TESSERACT_BIN':      saved_tess
			'HORNERO_GRIM_BIN':           saved_grim
			'HORNERO_SLURP_BIN':          saved_slurp
			'HORNERO_WL_COPY_BIN':        saved_wl_copy
			'HORNERO_HYPRPICKER_BIN':     saved_hypr
			'HORNERO_TEST_CLIPBOARD_OUT': saved_clip
		} {
			if v.len == 0 {
				os.unsetenv(k)
			} else {
				os.setenv(k, v, true)
			}
		}
		os.rmdir_all(root) or {}
	}
	assert dispatch(['horneroctl', 'capture', 'ocr-langs', 'list', '--json']) == 0
	assert dispatch(['horneroctl', 'capture', 'ocr-langs', 'dir', '--json']) == 0
	assert dispatch(['horneroctl', 'capture', 'ocr', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'capture', 'ocr']) == 1
	assert dispatch(['horneroctl', 'capture', 'color', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'capture', 'color']) == 1

	// End-to-end dispatch for ocr --file without grim/slurp and color hyprpicker->grim+slurp fallback.
	tess_dir := '${root}/data/hornero/tessdata'
	os.mkdir_all('${root}/bin') or { panic(err) }
	os.mkdir_all(tess_dir) or { panic(err) }
	os.write_file('${tess_dir}/eng.traineddata', 'eng') or { panic(err) }
	fake_tess := '${root}/bin/tesseract'
	fake_wl := '${root}/bin/wl-copy'
	fake_hypr := '${root}/bin/hyprpicker'
	fake_slurp := '${root}/bin/slurp'
	fake_grim := '${root}/bin/grim'
	os.write_file(fake_tess, '#!/bin/sh\nprintf "Dispatch OCR\\n" > "\$2.txt"\n') or { panic(err) }
	os.write_file(fake_wl, '#!/bin/sh\nprintf "%s" "\$2" > "\$HORNERO_TEST_CLIPBOARD_OUT"\n') or {
		panic(err)
	}
	os.write_file(fake_hypr, '#!/bin/sh\nexit 1\n') or { panic(err) }
	os.write_file(fake_slurp, '#!/bin/sh\necho "1,2 1x1"\n') or { panic(err) }
	os.write_file(fake_grim, '#!/usr/bin/env python3\nimport sys\nopen(sys.argv[-1], "wb").write(b"P6\\n1 1\\n255\\n\\x12\\x34\\x56")\n') or {
		panic(err)
	}
	for b in [fake_tess, fake_wl, fake_hypr, fake_slurp, fake_grim] {
		os.chmod(b, 0o755) or { panic(err) }
	}
	img_path := '${root}/input.png'
	os.write_file(img_path, 'PNG') or { panic(err) }
	os.setenv('HORNERO_TESSERACT_BIN', fake_tess, true)
	os.setenv('HORNERO_WL_COPY_BIN', fake_wl, true)
	os.setenv('HORNERO_GRIM_BIN', '/nonexistent-grim', true)
	os.setenv('HORNERO_SLURP_BIN', '/nonexistent-slurp', true)
	os.setenv('HORNERO_TEST_CLIPBOARD_OUT', '${root}/clip.txt', true)
	assert dispatch(['horneroctl', 'capture', 'ocr', '--file', img_path, '--lang', 'eng', '--yes',
		'--json']) == 0
	assert os.is_file(img_path)
	assert (os.read_file('${root}/clip.txt') or { '' }) == 'Dispatch OCR'

	os.setenv('HORNERO_HYPRPICKER_BIN', fake_hypr, true)
	os.setenv('HORNERO_SLURP_BIN', fake_slurp, true)
	os.setenv('HORNERO_GRIM_BIN', fake_grim, true)
	assert dispatch(['horneroctl', 'capture', 'color', '--format', 'hex', '--yes', '--json']) == 0
	assert (os.read_file('${root}/clip.txt') or { '' }) == '#123456'
}
