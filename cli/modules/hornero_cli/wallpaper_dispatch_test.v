module hornero_cli

import os

// Wallpaper dispatch fixtures reuse the /tmp tree the core tests build;
// each test sets the overrides it needs and unsets them afterwards.
fn wp_dispatch_setup() {
	base := '/tmp/hx-wallpaper-dtest'
	os.rmdir_all(base) or {}
	os.mkdir_all(base + '/state/hornero/wallpaper') or { assert false }
	os.mkdir_all(base + '/cache') or { assert false }
	os.write_file(base + '/wall.jpg', 'fake-image') or { assert false }
	os.write_file(base + '/state/hornero/wallpaper/path', base + '/wall.jpg\n') or { assert false }
	os.setenv('HORNERO_WALLPAPER_POINTER_FILE', base + '/state/hornero/wallpaper/path',
		true)
	os.setenv('XDG_STATE_HOME', base + '/state', true)
	os.setenv('XDG_CACHE_HOME', base + '/cache', true)
	os.setenv('XDG_CONFIG_HOME', base + '/config', true)
	os.setenv('HORNERO_SHELL_RUNNING', '0', true)
}

fn wp_dispatch_teardown() {
	os.unsetenv('HORNERO_WALLPAPER_POINTER_FILE')
	os.unsetenv('XDG_STATE_HOME')
	os.unsetenv('XDG_CACHE_HOME')
	os.unsetenv('XDG_CONFIG_HOME')
	os.unsetenv('HORNERO_SHELL_RUNNING')
}

fn test_dispatch_wallpaper_current() {
	wp_dispatch_setup()
	assert dispatch(['horneroctl', 'wallpaper', 'current']) == 0
	assert dispatch(['horneroctl', 'wallpaper', 'current', '--json']) == 0
	assert dispatch(['horneroctl', '--json', 'wallpaper', 'current']) == 0
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'current']) == 0
	assert dispatch(['horneroctl', 'wallpaper', 'current', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'wallpaper', 'current', 'extra', 'args']) == 2
	wp_dispatch_teardown()
}

fn test_dispatch_wallpaper_set() {
	wp_dispatch_setup()
	assert dispatch(['horneroctl', 'wallpaper', 'set', '/tmp/hx-wallpaper-dtest/wall.jpg', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'wallpaper', 'set', '/tmp/hx-wallpaper-dtest/wall.jpg']) == 1
	assert dispatch(['horneroctl', 'wallpaper', 'set', '/tmp/hx-wallpaper-dtest/missing.jpg',
		'--dry-run']) == 1
	assert dispatch(['horneroctl', 'wallpaper', 'set']) == 2
	assert dispatch(['horneroctl', 'wallpaper', 'set', '/tmp/hx-wallpaper-dtest/wall.jpg', '--bogus']) == 2
	wp_dispatch_teardown()
}

fn test_dispatch_wallpaper_reload_is_removed() {
	wp_dispatch_setup()
	assert dispatch(['horneroctl', 'wallpaper', 'reload', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'wallpaper', 'reload', '--yes']) == 2
	wp_dispatch_teardown()
}

fn test_dispatch_wallpaper_usage() {
	wp_dispatch_setup()
	assert dispatch(['horneroctl', 'wallpaper']) == 2
	assert dispatch(['horneroctl', 'wallpaper', 'bogus']) == 2
	assert dispatch(['horneroctl', 'wallpaper', '--help']) == 0
	assert dispatch(['horneroctl', 'help', 'wallpaper']) == 0
	wp_dispatch_teardown()
}

fn test_wallpaper_help_has_examples() {
	h := command_help('wallpaper')
	assert h.contains('Examples:')
	assert h.contains('never changes a colour')
	assert !h.contains('reload')
}

fn test_wallpaper_dry_run_needs_no_backend() {
	// Hermetic: nonexistent backends; dry-run previews must still pass.
	wp_dispatch_setup()
	assert dispatch(['horneroctl', 'wallpaper', 'set', '/tmp/hx-wallpaper-dtest/wall.jpg', '--dry-run']) == 0
	wp_dispatch_teardown()
}

fn test_wallpaper_json_and_quiet_modes() {
	wp_dispatch_setup()
	assert dispatch(['horneroctl', '--json', 'wallpaper', 'current']) == 0
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'current']) == 0
	assert dispatch(['horneroctl', '--json', 'wallpaper', 'set', '/tmp/hx-wallpaper-dtest/wall.jpg',
		'--dry-run']) == 0
	wp_dispatch_teardown()
}

fn test_wallpaper_cc0_pagination_and_thumb_dispatch() {
	wp_dispatch_setup()
	defer {
		os.unsetenv('HORNERO_CURL_BIN')
		os.unsetenv('HORNERO_WALLPAPER_OFFLINE')
		os.unsetenv('HORNERO_WALLPAPER_THUMB_CACHE_DIR')
		wp_dispatch_teardown()
	}

	// Option parsing for CC0 sources, pagination, --no-cache, and thumb
	aic_opts := parse_wallpaper_cmd(['discover', 'starry', 'night', '--source', 'AIC', '--page',
		'2', '--limit', '12', '--no-cache', '--dry-run']) or { panic(err) }
	assert aic_opts.source == 'aic'
	assert aic_opts.page == 2
	assert aic_opts.limit == 12
	assert aic_opts.no_cache
	assert aic_opts.dry_run

	off_opts := parse_wallpaper_cmd(['discover', 'cosmos', '--source=nasa', '--offset=15']) or {
		panic(err)
	}
	assert off_opts.source == 'nasa'
	assert off_opts.offset == 15

	all_opts := parse_wallpaper_cmd(['discover', 'andes', '--source', 'all']) or { panic(err) }
	assert all_opts.source == 'all'

	thumb_opts := parse_wallpaper_cmd(['thumb',
		'https://www.artic.edu/iiif/2/12345/full/640,/0/default.jpg', '--dry-run']) or {
		panic(err)
	}
	assert thumb_opts.action == 'thumb'
	assert thumb_opts.dry_run

	// Reject mutually exclusive --page + --offset, out-of-range bounds, --color on non-wallhaven, --yes on thumb
	for bad_cmd in [
		['discover', 'forest', '--page', '2', '--offset', '10'],
		['discover', 'forest', '--page', '0'],
		['discover', 'forest', '--offset', '-1'],
		['discover', 'forest', '--source', 'aic', '--color', '1e1e2e'],
		['discover', 'forest', '--source', 'all', '--color', '1e1e2e'],
		['thumb'],
		['thumb', 'https://www.artic.edu/iiif/2/1/full/640,/0/default.jpg', '--yes'],
		['thumb', 'https://www.artic.edu/iiif/2/1/full/640,/0/default.jpg', 'extra'],
	] {
		if _ := parse_wallpaper_cmd(bad_cmd) {
			assert false, 'expected parse error for ${bad_cmd}'
		}
	}

	// Help coverage for new sources and thumb
	assert command_help('wallpaper').contains('thumb')
	assert command_help('wallpaper discover').contains('aic')
	assert command_help('wallpaper discover').contains('--page')
	assert command_help('wallpaper thumb').contains('Examples:')
	assert dispatch(['horneroctl', 'wallpaper', 'thumb', '--help']) == 0

	// Offline dry-run and validation exit codes with nonexistent curl
	os.setenv('HORNERO_CURL_BIN', '/nonexistent-curl-hornero-test', true)
	os.setenv('HORNERO_WALLPAPER_OFFLINE', '1', true)
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'discover', 'forest', '--page', '2',
		'--offset', '10']) == 2
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'discover', 'forest', '--source', 'aic',
		'--color', 'ff5500']) == 2
	assert dispatch(['horneroctl', '--json', 'wallpaper', 'discover', 'forest', '--source', 'aic',
		'--page', '2', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--json', 'wallpaper', 'discover', 'forest', '--source', 'met',
		'--offset', '8', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--json', 'wallpaper', 'discover', 'forest', '--source', 'all',
		'--dry-run']) == 0
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'discover', 'forest', '--source', 'nasa']) == 1
	assert dispatch(['horneroctl', '--json', 'wallpaper', 'thumb',
		'https://www.artic.edu/iiif/2/abc/full/640,/0/default.jpg', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'thumb', 'https://evil.com/a.jpg']) == 1
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'thumb',
		'https://www.artic.edu/iiif/2/abc/full/640,/0/default.jpg']) == 1
}
