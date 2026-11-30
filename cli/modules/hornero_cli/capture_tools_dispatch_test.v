module hornero_cli

import os
import time

fn test_capture_tools_help_parser_and_dispatch() {
	assert command_help('capture').contains('capture ocr')
	assert command_help('capture').contains('capture color')
	assert command_help('capture ocr').contains('Examples:')
	assert command_help('capture ocr-langs').contains('Examples:')
	assert command_help('capture color').contains('Examples:')

	assert dispatch(['horneroctl', 'capture', 'ocr', '--help']) == 0
	assert dispatch(['horneroctl', 'capture', 'ocr-langs', '--help']) == 0
	assert dispatch(['horneroctl', 'capture', 'color', '--help']) == 0

	assert dispatch(['horneroctl', 'capture', 'ocr', '--lang']) == 2
	assert dispatch(['horneroctl', 'capture', 'ocr', '--format', 'hex']) == 2
	assert dispatch(['horneroctl', 'capture', 'ocr-langs', 'bogus']) == 2
	assert dispatch(['horneroctl', 'capture', 'ocr-langs', 'list', '--yes']) == 2
	assert dispatch(['horneroctl', 'capture', 'color', '--format', 'hsl']) == 2
	assert dispatch(['horneroctl', 'capture', 'color', '--region']) == 2

	o_ocr := parse_capture_cmd(['ocr', '--lang', 'eng+spa', '--region', '--dry-run']) or {
		panic(err)
	}
	assert o_ocr.group == 'ocr' && o_ocr.lang == 'eng+spa' && o_ocr.region && o_ocr.dry_run
	o_col := parse_capture_cmd(['color', '--format=rgb', '--dry-run']) or { panic(err) }
	assert o_col.group == 'color' && o_col.format == 'rgb' && o_col.dry_run

	root := os.join_path(os.temp_dir(), 'hornero-captools-dt-${os.getpid()}-${time.now().unix_milli()}')
	os.mkdir_all(root) or { panic(err) }
	saved_data := os.getenv('XDG_DATA_HOME')
	saved_dirs := os.getenv('HORNERO_TESSDATA_DIRS')
	os.setenv('XDG_DATA_HOME', '${root}/data', true)
	os.setenv('HORNERO_TESSDATA_DIRS', '${root}/data/hornero/tessdata', true)
	defer {
		if saved_data.len == 0 {
			os.unsetenv('XDG_DATA_HOME')
		} else {
			os.setenv('XDG_DATA_HOME', saved_data, true)
		}
		if saved_dirs.len == 0 {
			os.unsetenv('HORNERO_TESSDATA_DIRS')
		} else {
			os.setenv('HORNERO_TESSDATA_DIRS', saved_dirs, true)
		}
		os.rmdir_all(root) or {}
	}
	assert dispatch(['horneroctl', 'capture', 'ocr-langs', 'list', '--json']) == 0
	assert dispatch(['horneroctl', 'capture', 'ocr-langs', 'dir', '--json']) == 0
	assert dispatch(['horneroctl', 'capture', 'ocr', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'capture', 'ocr']) == 1
	assert dispatch(['horneroctl', 'capture', 'color', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'capture', 'color']) == 1
}
