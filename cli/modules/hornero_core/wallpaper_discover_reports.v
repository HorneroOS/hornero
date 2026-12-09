module hornero_core

import crypto.sha256
import os
import time
import x.json2

fn format_discover_human(source string, query string, items []WallpaperDiscoverItem, warnings []string) string {
	if items.len == 0 {
		mut msg := 'No matching wallpapers found on ${source} for "${query}".'
		if warnings.len > 0 {
			msg += '\nWarnings: ' + warnings.join('; ')
		}
		return msg
	}
	mut lines := ['Found ${items.len} wallpaper(s) on ${source} for "${query}":']
	mut has_wallhaven := false
	for idx, it in items {
		if it.source == 'wallhaven' {
			has_wallhaven = true
		}
		dims := if it.width > 0 && it.height > 0 { '${it.width}x${it.height}' } else { 'unknown' }
		lines << '  [${idx + 1}] ${it.title} (${dims}, ${it.license}, by ${it.author})'
		lines << '      image: ${it.image_url}'
	}
	if has_wallhaven {
		lines << '  Note: Wallhaven search omits per-uploader license metadata; verify uploader terms at source_url.'
	}
	if warnings.len > 0 {
		lines << '  Warnings: ' + warnings.join('; ')
	}
	return lines.join('\n')
}

// wallpaper_discover_report implements `horneroctl wallpaper discover` (read-only,
// optional, zero-API-key remote discovery via Wikimedia, Wallhaven SFW, AIC, NASA, Met, or all).
pub fn wallpaper_discover_report(opts WallpaperDiscoverOptions) CommandResult {
	cmd := 'wallpaper discover'
	q := opts.query.trim_space()
	if q.len == 0 {
		return fail_result(cmd, 'missing search query.\nExample: horneroctl wallpaper discover "mountain landscape" --json')
	}
	source := if opts.source.trim_space().len > 0 {
		opts.source.trim_space().to_lower()
	} else {
		'wikimedia'
	}
	if source !in ['wikimedia', 'wallhaven', 'aic', 'nasa', 'met', 'all'] {
		return fail_result(cmd, 'unsupported --source "${opts.source}" (expected wikimedia|wallhaven|aic|nasa|met|all)')
	}
	page, offset := effective_discover_pagination(opts) or { return fail_result(cmd, err.msg()) }
	limit := clamp_discover_limit(opts.limit)
	clean_color := normalize_hex_color(opts.color) or { return fail_result(cmd, err.msg()) }
	if source != 'wallhaven' && clean_color.len > 0 {
		return fail_result(cmd, '--color filter is only supported with --source wallhaven')
	}
	if opts.dry_run {
		preview_url := match source {
			'wallhaven' {
				build_wallhaven_discover_url(opts) or { return fail_result(cmd, err.msg()) }
			}
			'aic' {
				build_aic_discover_url(opts)
			}
			'nasa' {
				build_nasa_discover_url(opts)
			}
			'met' {
				build_met_search_url(opts)
			}
			'all' {
				build_aic_discover_url(opts)
			}
			else {
				build_wikimedia_discover_url(opts)
			}
		}
		prog := if resolve_curl_bin().len > 0 { resolve_curl_bin() } else { 'curl' }
		args := build_wallpaper_http_get_args(preview_url, wallpaper_discover_timeout_sec,
			wallpaper_discover_max_bytes, '<headers.tmp>')
		rep := run_exec(ExecSpec{
			prog:        prog
			args:        args
			dry_run:     true
			timeout_sec: wallpaper_discover_timeout_sec
		})
		return ok_result(cmd, 'Dry run: would query ${source} via ${rep.command_line}', {
			'schemaVersion': '1'
			'dry_run':       'true'
			'source':        source
			'query':         q
			'page':          page.str()
			'offset':        offset.str()
			'limit':         limit.str()
			'cached':        'false'
			'url':           preview_url
			'command_line':  rep.command_line
		})
	}
	cache_key := wallpaper_discover_cache_key(source, q, limit, opts.min_width, clean_color,
		page, offset)
	if !opts.no_cache {
		if cached_items := wallpaper_discover_cache_read(cache_key) {
			return ok_result(cmd, format_discover_human(source, q, cached_items, []), {
				'schemaVersion': '1'
				'source':        source
				'query':         q
				'page':          page.str()
				'offset':        offset.str()
				'limit':         limit.str()
				'cached':        'true'
				'count':         cached_items.len.str()
				'results':       json2.encode(cached_items, escape_unicode: true)
			})
		}
	}
	if wallpaper_offline() {
		return fail_result(cmd, 'wallpaper discover blocked in offline mode (HORNERO_WALLPAPER_OFFLINE=1)')
	}
	deadline_ms := time.now().unix_milli() + wallpaper_discover_deadline_budget_ms()
	mut items := []WallpaperDiscoverItem{}
	mut warnings := []string{}
	if source == 'all' {
		providers := ['aic', 'nasa', 'wikimedia', 'met']
		per_source := wp_int_max(1, (limit + providers.len - 1) / providers.len)
		mut per_lists := [][]WallpaperDiscoverItem{}
		mut succeeded := 0
		for p in providers {
			rem_ms := deadline_ms - time.now().unix_milli()
			if p == 'met' && rem_ms < 1500 {
				warnings << 'met skipped: insufficient remaining deadline budget'
				continue
			}
			p_limit := if p == 'met' {
				wp_int_min(per_source, wallpaper_met_all_max_objects)
			} else {
				per_source
			}
			sub_opts := WallpaperDiscoverOptions{
				query:     q
				source:    p
				limit:     p_limit
				min_width: opts.min_width
				page:      page
				offset:    offset
			}
			sub_items := discover_single_source(p, sub_opts, deadline_ms, wallpaper_met_all_max_objects) or {
				warnings << '${p}: ${err.msg()}'
				continue
			}
			succeeded++
			if sub_items.len > 0 {
				per_lists << sub_items
			}
		}
		if succeeded == 0 {
			return fail_result(cmd, 'wallpaper discover failed for all sources: ' + warnings.join('; '))
		}
		items = interleave_discover_items(per_lists, limit)
	} else {
		items = discover_single_source(source, opts, deadline_ms, wallpaper_met_max_objects) or {
			return fail_result(cmd, err.msg())
		}
	}
	if warnings.len == 0 {
		wallpaper_discover_cache_write(cache_key, items)
	}
	mut data := {
		'schemaVersion': '1'
		'source':        source
		'query':         q
		'page':          page.str()
		'offset':        offset.str()
		'limit':         limit.str()
		'cached':        'false'
		'count':         items.len.str()
		'results':       json2.encode(items, escape_unicode: true)
	}
	if warnings.len > 0 {
		data['warnings'] = json2.encode(warnings, escape_unicode: true)
	}
	return ok_result(cmd, format_discover_human(source, q, items, warnings), data)
}

// wallpaper_download_report implements `horneroctl wallpaper download` with strict
// HTTPS-only host allowlisting, 25 MiB size cap, magic-byte check, and atomic write.
pub fn wallpaper_download_report(opts WallpaperDownloadOptions) CommandResult {
	cmd := 'wallpaper download'
	clean_url, host := validate_wallpaper_download_url(opts.url) or {
		return fail_result(cmd, err.msg())
	}
	slug := if opts.name.trim_space().len > 0 {
		validate_wallpaper_slug(opts.name) or { return fail_result(cmd, err.msg()) }
	} else {
		derive_slug_from_url(clean_url)
	}
	dest_dir := validate_wallpaper_dest_dir(opts.dest) or {
		return fail_result(cmd, err.msg())
	}
	if !opts.yes && !opts.dry_run {
		return fail_result(cmd, 'refusing to download without --yes (preview with --dry-run).\nExample: horneroctl wallpaper download ${clean_url} --dry-run')
	}
	curl := resolve_curl_bin()
	if curl.len == 0 && !opts.dry_run {
		return fail_result(cmd, 'curl binary not found; cannot download wallpaper')
	}
	prog := if curl.len > 0 { curl } else { 'curl' }
	stage_dir := os.join_path(dest_dir, '.hornero-dl-${os.getpid()}-${time.now().unix_nano()}')
	stage_path := os.join_path(stage_dir, 'payload.tmp')
	// Do not follow HTTP redirects automatically (-L omitted) so every request
	// stays strictly on the validated allowlisted host.
	args := ['--disable', '-fsS', '--proto', '=https', '--connect-timeout', '5', '--max-time',
		wallpaper_download_timeout_sec.str(), '--max-filesize', wallpaper_download_max_bytes.str(),
		'-A', wallpaper_user_agent, '-o', stage_path, clean_url]
	if opts.dry_run {
		preview_name := wallpaper_apply_ext(slug, wallpaper_guess_ext_from_url(clean_url))
		preview_path := os.join_path(dest_dir, preview_name)
		rep := run_exec(ExecSpec{
			prog:        prog
			args:        args
			dry_run:     true
			timeout_sec: wallpaper_download_timeout_sec
		})
		return ok_result(cmd, 'Dry run: would download ${clean_url} to ${preview_path}', {
			'schemaVersion': '1'
			'dry_run':       'true'
			'url':           clean_url
			'host':          host
			'dest_dir':      dest_dir
			'path':          preview_path
			'max_bytes':     wallpaper_download_max_bytes.str()
			'command_line':  rep.command_line
		})
	}
	if wallpaper_offline() {
		return fail_result(cmd, 'wallpaper download blocked in offline mode (HORNERO_WALLPAPER_OFFLINE=1)')
	}
	os.mkdir_all(dest_dir) or {
		return fail_result(cmd, 'cannot create destination directory ${dest_dir}: ${err.msg()}')
	}
	if os.is_link(dest_dir) {
		return fail_result(cmd, 'refusing symlink destination directory: ${dest_dir}')
	}
	os.mkdir(stage_dir) or {
		return fail_result(cmd, 'cannot create exclusive staging directory ${stage_dir}: ${err.msg()}')
	}
	os.chmod(stage_dir, 0o700) or {}
	defer {
		os.rmdir_all(stage_dir) or {}
	}
	rep := run_exec(ExecSpec{
		prog:        prog
		args:        args
		dry_run:     false
		timeout_sec: wallpaper_download_timeout_sec
	})
	if !rep.ok {
		return fail_result(cmd, 'wallpaper download failed: ${rep.output}')
	}
	if !os.is_file(stage_path) || os.is_link(stage_path) {
		return fail_result(cmd, 'download did not produce a regular file')
	}
	fsize := os.file_size(stage_path)
	if fsize == 0 {
		return fail_result(cmd, 'downloaded file is empty')
	}
	if fsize > u64(wallpaper_download_max_bytes) {
		return fail_result(cmd, 'downloaded file exceeds 25 MiB limit (${fsize} bytes)')
	}
	header := read_header_bytes(stage_path, 16) or { return fail_result(cmd, err.msg()) }
	ext := detect_wallpaper_image_ext(header) or { return fail_result(cmd, err.msg()) }
	final_name := wallpaper_apply_ext(slug, ext)
	final_path := os.join_path(dest_dir, final_name)
	if os.is_link(final_path) {
		return fail_result(cmd, 'refusing to overwrite symbolic link: ${final_path}')
	}
	if os.is_dir(final_path) {
		return fail_result(cmd, 'refusing to overwrite directory: ${final_path}')
	}
	os.mv(stage_path, final_path) or {
		return fail_result(cmd, 'cannot finalize downloaded wallpaper ${final_path}: ${err.msg()}')
	}
	return ok_result(cmd, 'Downloaded wallpaper to ${final_path}', {
		'schemaVersion': '1'
		'path':          final_path
		'url':           clean_url
		'host':          host
		'format':        ext
		'bytes':         fsize.str()
	})
}

fn find_cached_thumb_path(cache_dir string, key string) ?(string, string, u64) {
	if os.is_link(cache_dir) || !os.is_dir(cache_dir) {
		return none
	}
	for suffix in ['jpg', 'jpeg', 'png', 'webp'] {
		p := os.join_path(cache_dir, '${key}.${suffix}')
		if !os.is_file(p) || os.is_link(p) {
			continue
		}
		sz := os.file_size(p)
		if sz == 0 || sz > u64(wallpaper_thumb_max_bytes) {
			continue
		}
		header := read_header_bytes(p, 16) or { continue }
		ext := detect_wallpaper_image_ext(header) or { continue }
		now := time.now().unix()
		os.utime(p, int(now), int(now)) or {}
		return p, ext, sz
	}
	return none
}

fn evict_wallpaper_thumb_cache(cache_dir string, keep_path string) {
	names := os.ls(cache_dir) or { return }
	mut entries := []WallpaperCacheEntryInfo{}
	mut total_bytes := u64(0)
	for name in names {
		if name.starts_with('.') {
			continue
		}
		ep := os.join_path(cache_dir, name)
		if os.is_link(ep) || !os.is_file(ep) {
			continue
		}
		st := os.stat(ep) or { continue }
		sz := os.file_size(ep)
		total_bytes += sz
		entries << WallpaperCacheEntryInfo{
			path:  ep
			mtime: i64(st.mtime)
			size:  sz
		}
	}
	entries.sort_with_compare(fn (a &WallpaperCacheEntryInfo, b &WallpaperCacheEntryInfo) int {
		if a.mtime != b.mtime {
			return if a.mtime < b.mtime { -1 } else { 1 }
		}
		return if a.path < b.path {
			-1
		} else if a.path > b.path {
			1
		} else {
			0
		}
	})
	mut count := entries.len
	for e in entries {
		if count <= wallpaper_thumb_cache_max_entries
			&& total_bytes <= wallpaper_thumb_cache_max_bytes {
			break
		}
		if e.path == keep_path && count > 1 {
			continue
		}
		os.rm(e.path) or { continue }
		count--
		if total_bytes >= e.size {
			total_bytes -= e.size
		} else {
			total_bytes = 0
		}
	}
}

// wallpaper_thumb_report implements `horneroctl wallpaper thumb <url>`, safely
// caching thumbnails under `$XDG_CACHE_HOME/hornero/wallpaper-thumbs/` (4 MiB / 10s / no -L / magic-byte verified).
pub fn wallpaper_thumb_report(opts WallpaperThumbOptions) CommandResult {
	cmd := 'wallpaper thumb'
	clean_url, host := validate_wallpaper_download_url(opts.url) or {
		return fail_result(cmd, err.msg())
	}
	cache_dir := validate_wallpaper_dest_dir(resolve_wallpaper_thumb_cache_dir()) or {
		return fail_result(cmd, err.msg())
	}
	key := sha256.hexhash(clean_url)
	if hit_path, ext, fsize := find_cached_thumb_path(cache_dir, key) {
		return ok_result(cmd, 'Cached thumbnail at ${hit_path}', {
			'schemaVersion': '1'
			'path':          hit_path
			'url':           clean_url
			'host':          host
			'format':        ext
			'bytes':         fsize.str()
			'cached':        'true'
		})
	}
	curl := resolve_curl_bin()
	prog := if curl.len > 0 { curl } else { 'curl' }
	stage_dir := os.join_path(cache_dir, '.hornero-thumb-${os.getpid()}-${time.now().unix_nano()}')
	stage_path := os.join_path(stage_dir, 'thumb.tmp')
	// Do not follow redirects automatically (-L omitted) to stay on the allowlisted host.
	args := ['--disable', '-fsS', '--proto', '=https', '--connect-timeout', '5', '--max-time',
		wallpaper_thumb_timeout_sec.str(), '--max-filesize', wallpaper_thumb_max_bytes.str(), '-A',
		wallpaper_user_agent, '-o', stage_path, clean_url]
	if opts.dry_run {
		preview_path := os.join_path(cache_dir, '${key}.${wallpaper_guess_ext_from_url(clean_url)}')
		rep := run_exec(ExecSpec{
			prog:        prog
			args:        args
			dry_run:     true
			timeout_sec: wallpaper_thumb_timeout_sec
		})
		return ok_result(cmd, 'Dry run: would cache thumbnail ${clean_url} to ${preview_path}', {
			'schemaVersion': '1'
			'dry_run':       'true'
			'url':           clean_url
			'host':          host
			'cache_dir':     cache_dir
			'path':          preview_path
			'max_bytes':     wallpaper_thumb_max_bytes.str()
			'cached':        'false'
			'command_line':  rep.command_line
		})
	}
	if wallpaper_offline() {
		return fail_result(cmd, 'wallpaper thumb blocked in offline mode (HORNERO_WALLPAPER_OFFLINE=1)')
	}
	if curl.len == 0 {
		return fail_result(cmd, 'curl binary not found; cannot download thumbnail')
	}
	os.mkdir_all(cache_dir) or {
		return fail_result(cmd, 'cannot create thumbnail cache directory ${cache_dir}: ${err.msg()}')
	}
	if os.is_link(cache_dir) {
		return fail_result(cmd, 'refusing symlink thumbnail cache directory: ${cache_dir}')
	}
	os.chmod(cache_dir, 0o700) or {}
	os.mkdir(stage_dir) or {
		return fail_result(cmd, 'cannot create thumbnail staging directory ${stage_dir}: ${err.msg()}')
	}
	os.chmod(stage_dir, 0o700) or {}
	defer {
		os.rmdir_all(stage_dir) or {}
	}
	rep := run_exec(ExecSpec{
		prog:        prog
		args:        args
		dry_run:     false
		timeout_sec: wallpaper_thumb_timeout_sec
	})
	if !rep.ok {
		return fail_result(cmd, 'wallpaper thumb download failed: ${rep.output}')
	}
	if !os.is_file(stage_path) || os.is_link(stage_path) {
		return fail_result(cmd, 'thumbnail download did not produce a regular file')
	}
	fsize := os.file_size(stage_path)
	if fsize == 0 {
		return fail_result(cmd, 'downloaded thumbnail is empty')
	}
	if fsize > u64(wallpaper_thumb_max_bytes) {
		return fail_result(cmd, 'downloaded thumbnail exceeds 4 MiB limit (${fsize} bytes)')
	}
	header := read_header_bytes(stage_path, 16) or { return fail_result(cmd, err.msg()) }
	ext := detect_wallpaper_image_ext(header) or { return fail_result(cmd, err.msg()) }
	final_path := os.join_path(cache_dir, '${key}.${ext}')
	if os.is_link(final_path) || os.is_dir(final_path) {
		return fail_result(cmd, 'refusing unsafe thumbnail cache target: ${final_path}')
	}
	mut lock_file := wallpaper_acquire_dir_lock(cache_dir, '.thumb.lock') or {
		return fail_result(cmd, 'cannot lock thumbnail cache directory: ${err.msg()}')
	}
	defer {
		lock_file.release()
	}
	os.chmod(stage_path, 0o600) or {}
	os.mv(stage_path, final_path) or {
		return fail_result(cmd, 'cannot finalize cached thumbnail ${final_path}: ${err.msg()}')
	}
	evict_wallpaper_thumb_cache(cache_dir, final_path)
	return ok_result(cmd, 'Cached thumbnail at ${final_path}', {
		'schemaVersion': '1'
		'path':          final_path
		'url':           clean_url
		'host':          host
		'format':        ext
		'bytes':         fsize.str()
		'cached':        'false'
	})
}
