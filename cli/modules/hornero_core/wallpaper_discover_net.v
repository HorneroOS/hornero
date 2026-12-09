module hornero_core

import crypto.sha256
import os
import os.filelock
import time
import x.json2

// validate_wallpaper_download_url enforces HTTPS-only URLs on the strict
// wallpaper CDN host allowlist.
pub fn validate_wallpaper_download_url(raw_url string) !(string, string) {
	clean := raw_url.trim_space()
	if clean.len == 0 {
		return error('missing wallpaper URL.\nExample: horneroctl wallpaper download https://w.wallhaven.cc/full/8o/wallhaven-8o29wy.jpg --dry-run')
	}
	for b in clean.bytes() {
		if b <= 0x20 || b == 0x7f {
			return error('invalid URL: whitespace and control characters are not allowed')
		}
	}
	if !clean.starts_with('https://') {
		return error('refusing non-HTTPS URL (only https:// is allowed): ${clean}')
	}
	rest := clean[8..]
	mut auth_end := rest.len
	for sep in [`/`, `?`, `#`] {
		idx := rest.index_u8(sep)
		if idx >= 0 && idx < auth_end {
			auth_end = idx
		}
	}
	authority := rest[..auth_end]
	if authority.len == 0 {
		return error('invalid HTTPS URL: missing host')
	}
	if authority.contains('@') || authority.contains(':') {
		return error('refusing URL with userinfo or explicit port in host: ${authority}')
	}
	host := authority.to_lower()
	if host !in wallpaper_download_allowed_hosts {
		return error('host "${host}" is not in the allowed wallpaper download allowlist (${wallpaper_download_allowed_hosts.join(', ')})')
	}
	path_part := rest[auth_end..]
	if !path_part.starts_with('/') || path_part.len <= 1 {
		return error('invalid wallpaper URL: missing image path')
	}
	return clean, host
}

// validate_wallpaper_slug rejects path separators, traversal, hidden names, and unsafe bytes.
pub fn validate_wallpaper_slug(raw_name string) !string {
	slug := raw_name.trim_space()
	if slug.len == 0 {
		return error('wallpaper --name must not be empty')
	}
	if slug.len > 120 {
		return error('wallpaper --name is too long (max 120 chars)')
	}
	if slug.contains('/') || slug.contains('\\') || slug.contains('..') || slug.starts_with('.') {
		return error('invalid wallpaper --name (path traversal or hidden name rejected): ${raw_name}')
	}
	for b in slug.bytes() {
		if !(b.is_alnum() || b in [`-`, `_`, `.`]) {
			return error('invalid character in wallpaper --name (allowed: A-Z, a-z, 0-9, -, _, .): ${raw_name}')
		}
	}
	return slug
}

// validate_wallpaper_dest_dir rejects traversal (`..`), backslashes, control chars, and symlinks.
pub fn validate_wallpaper_dest_dir(raw_dest string) !string {
	dest := if raw_dest.trim_space().len > 0 {
		raw_dest.trim_space()
	} else {
		resolve_discovered_wallpapers_dir()
	}
	for b in dest.bytes() {
		if b < 0x20 || b == 0x7f {
			return error('invalid --dest path: control characters are not allowed')
		}
	}
	if dest.contains('\\') {
		return error('invalid --dest path (backslashes rejected): ${dest}')
	}
	for seg in dest.split('/') {
		if seg == '..' {
			return error('path traversal rejected in --dest: ${dest}')
		}
	}
	if os.is_link(dest) {
		return error('refusing symlink destination directory: ${dest}')
	}
	if dest.len > 1 && dest.ends_with('/') {
		return dest.trim_right('/')
	}
	return dest
}

fn derive_slug_from_url(clean_url string) string {
	path_only := clean_url[8..].all_before('?').all_before('#')
	base := os.base(path_only).trim_space()
	mut out := []u8{cap: base.len}
	for b in base.bytes() {
		if b.is_alnum() || b in [`-`, `_`, `.`] {
			out << b
		} else {
			out << `-`
		}
	}
	mut slug := out.bytestr().trim_left('.')
	for slug.contains('..') {
		slug = slug.replace('..', '.')
	}
	if slug.len > 100 {
		slug = slug[..100]
	}
	if slug.len == 0 {
		return 'wallpaper'
	}
	return slug
}

fn wallpaper_guess_ext_from_url(clean_url string) string {
	lower := clean_url.to_lower().all_before('?').all_before('#')
	if lower.ends_with('.png') {
		return 'png'
	}
	if lower.ends_with('.webp') {
		return 'webp'
	}
	return 'jpg'
}

fn wallpaper_apply_ext(slug string, ext string) string {
	lower := slug.to_lower()
	mut stem := slug
	for suffix in ['.png', '.jpg', '.jpeg', '.webp'] {
		if lower.ends_with(suffix) {
			stem = slug[..slug.len - suffix.len]
			break
		}
	}
	if stem.len == 0 {
		stem = 'wallpaper'
	}
	if ext == 'jpg' && lower.ends_with('.jpeg') {
		return '${stem}.jpeg'
	}
	return '${stem}.${ext}'
}

// detect_wallpaper_image_ext inspects leading magic bytes and allows only PNG, JPEG, and WebP.
pub fn detect_wallpaper_image_ext(bytes []u8) !string {
	if bytes.len >= 8 && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4e
		&& bytes[3] == 0x47 && bytes[4] == 0x0d && bytes[5] == 0x0a && bytes[6] == 0x1a
		&& bytes[7] == 0x0a {
		return 'png'
	}
	if bytes.len >= 3 && bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff {
		return 'jpg'
	}
	if bytes.len >= 12 && bytes[0] == 0x52 && bytes[1] == 0x49 && bytes[2] == 0x46
		&& bytes[3] == 0x46 && bytes[8] == 0x57 && bytes[9] == 0x45 && bytes[10] == 0x42
		&& bytes[11] == 0x50 {
		return 'webp'
	}
	return error('downloaded file is not a valid PNG, JPEG, or WebP image')
}

fn read_header_bytes(path string, count int) ![]u8 {
	mut f := os.open(path) or { return error('cannot read downloaded file: ${err.msg()}') }
	defer {
		f.close()
	}
	return f.read_bytes(count)
}

fn wp_int_min(a int, b int) int {
	return if a < b { a } else { b }
}

fn wp_int_max(a int, b int) int {
	return if a > b { a } else { b }
}

fn wallpaper_discover_deadline_budget_ms() i64 {
	raw := os.getenv('HORNERO_WALLPAPER_DISCOVER_DEADLINE_MS').trim_space()
	if raw.len > 0 {
		mut all_digits := true
		for b in raw.bytes() {
			if !b.is_digit() {
				all_digits = false
				break
			}
		}
		if all_digits {
			v := raw.i64()
			if v >= 50 && v <= 30000 {
				return v
			}
		}
	}
	return i64(wallpaper_discover_timeout_sec) * 1000
}

fn wallpaper_retry_ms_override() int {
	raw := os.getenv('HORNERO_WALLPAPER_RETRY_MS').trim_space()
	if raw.len == 0 {
		return -1
	}
	for b in raw.bytes() {
		if !b.is_digit() {
			return -1
		}
	}
	v := raw.int()
	if v < 0 {
		return 0
	}
	if v > 5000 {
		return 5000
	}
	return v
}

fn parse_http_status_from_headers(hdr_raw string) int {
	mut status := 0
	for line in hdr_raw.split_into_lines() {
		t := line.trim_space()
		if !t.starts_with('HTTP/') {
			continue
		}
		fields := t.fields()
		if fields.len >= 2 {
			code := fields[1].int()
			if code >= 100 && code <= 599 {
				status = code
			}
		}
	}
	return status
}

fn parse_retry_after_sec(hdr_raw string) int {
	for line in hdr_raw.split_into_lines() {
		t := line.trim_space()
		if t.to_lower().starts_with('retry-after:') {
			val := t[12..].trim_space()
			if val.len == 0 {
				continue
			}
			mut digits := true
			for b in val.bytes() {
				if !b.is_digit() {
					digits = false
					break
				}
			}
			if !digits {
				continue
			}
			sec := val.int()
			if sec < 1 {
				return 1
			}
			if sec > 5 {
				return 5
			}
			return sec
		}
	}
	return 0
}

fn split_curl_status_body(raw string) (string, int) {
	marker := '__HORNERO_HTTP_STATUS__:'
	if raw.starts_with(marker) {
		code_str := raw[marker.len..].trim_space()
		code := code_str.int()
		return '', if code > 0 { code } else { -1 }
	}
	needle := '\n${marker}'
	idx := raw.last_index(needle) or { return raw, -1 }
	body := raw[..idx].trim_right('\r\n')
	code_str := raw[idx + needle.len..].trim_space()
	code := code_str.int()
	return body, if code > 0 { code } else { -1 }
}

fn build_wallpaper_http_get_args(url string, rem_sec int, max_bytes int, hdr_path string) []string {
	return ['--disable', '-sS', '--proto', '=https', '--proto-redir', '=https', '--max-redirs',
		'3', '--connect-timeout', '5', '--max-time', rem_sec.str(), '--max-filesize', max_bytes.str(),
		'-A', wallpaper_user_agent, '-H', 'Accept: application/json', '-D', hdr_path, '-w',
		'\n__HORNERO_HTTP_STATUS__:%{http_code}', url]
}

fn wallpaper_http_get(source string, url string, deadline_ms i64, max_bytes int) !string {
	curl := resolve_curl_bin()
	if curl.len == 0 {
		return error('curl binary not found; cannot query ${source} API')
	}
	for attempt := 0; attempt <= wallpaper_http_max_retries; attempt++ {
		rem_ms := deadline_ms - time.now().unix_milli()
		if rem_ms < 250 {
			return error('${source} discover timed out (10s deadline exceeded)')
		}
		mut rem_sec := int((rem_ms + 999) / 1000)
		if rem_sec < 1 {
			rem_sec = 1
		}
		if rem_sec > wallpaper_discover_timeout_sec {
			rem_sec = wallpaper_discover_timeout_sec
		}
		tmp_dir := os.join_path(os.temp_dir(), 'hornero-wp-http-${os.getpid()}-${time.now().unix_nano()}')
		os.mkdir_all(tmp_dir) or {
			return error('cannot create HTTP header staging dir: ${err.msg()}')
		}
		os.chmod(tmp_dir, 0o700) or {}
		hdr_path := os.join_path(tmp_dir, 'headers.txt')
		args := build_wallpaper_http_get_args(url, rem_sec, max_bytes, hdr_path)
		rep := run_exec(ExecSpec{
			prog:        curl
			args:        args
			dry_run:     false
			timeout_sec: rem_sec
		})
		hdr_raw := os.read_file(hdr_path) or { '' }
		os.rmdir_all(tmp_dir) or {}
		body, mut status := split_curl_status_body(rep.output)
		if status <= 0 {
			hdr_status := parse_http_status_from_headers(hdr_raw)
			if hdr_status > 0 {
				status = hdr_status
			}
		}
		if !rep.ok && status <= 0 {
			return error('wallpaper discover failed (${source}): ${rep.output}')
		}
		if status <= 0 && rep.ok {
			status = 200
		}
		if body.len > max_bytes {
			return error('wallpaper discover response exceeds 4 MiB limit (${body.len} bytes)')
		}
		if status >= 200 && status < 300 {
			return body
		}
		if status == 429 || status == 503 {
			ra_sec := parse_retry_after_sec(hdr_raw)
			default_wait_ms := if attempt == 0 { 500 } else { 1500 }
			budget_wait_ms := if ra_sec > 0 { ra_sec * 1000 } else { default_wait_ms }
			display_sec := if ra_sec > 0 { ra_sec } else { (budget_wait_ms + 999) / 1000 }
			rate_msg := if status == 429 {
				'rate-limited by ${source} (HTTP 429; retry after ${display_sec}s)'
			} else {
				'${source} service unavailable (HTTP 503; retry after ${display_sec}s)'
			}
			if attempt >= wallpaper_http_max_retries {
				return error(rate_msg)
			}
			now_ms := time.now().unix_milli()
			if now_ms + i64(budget_wait_ms) + 1000 >= deadline_ms {
				return error(rate_msg)
			}
			override_ms := wallpaper_retry_ms_override()
			sleep_ms := if override_ms >= 0 { override_ms } else { budget_wait_ms }
			if sleep_ms > 0 {
				time.sleep(sleep_ms * time.millisecond)
			}
			continue
		}
		if status == 410 {
			return error('${source} API endpoint retired (HTTP 410 Gone)')
		}
		if status >= 400 && status < 500 {
			return error('${source} API request failed (HTTP ${status})')
		}
		return error('${source} API error (HTTP ${status})')
	}
	return error('wallpaper discover failed (${source}): exhausted retries')
}

struct WallpaperCacheEntryInfo {
	path  string
	mtime i64
	size  u64
}

fn wallpaper_discover_cache_key(source string, q string, limit int, min_width int, clean_color string, page int, offset int) string {
	return sha256.hexhash('${source}|${q.to_lower()}|${limit}|${min_width}|${clean_color}|${page}|${offset}')
}

fn wallpaper_discover_cache_read(key string) ?[]WallpaperDiscoverItem {
	dir := resolve_wallpaper_discover_cache_dir()
	if os.is_link(dir) || !os.is_dir(dir) {
		return none
	}
	path := os.join_path(dir, '${key}.json')
	if !os.is_file(path) || os.is_link(path) {
		return none
	}
	raw := os.read_file(path) or { return none }
	decoded := json2.decode[json2.Any](raw) or { return none }
	if decoded !is map[string]json2.Any {
		return none
	}
	root := decoded.as_map()
	fetched_at := agent_usage_i64(root, 'fetchedAtUnix')
	now := time.now().unix()
	if fetched_at <= 0 || now < fetched_at || (now - fetched_at) >= wallpaper_discover_cache_ttl_sec {
		return none
	}
	items_any := root['items'] or { return none }
	if items_any !is []json2.Any {
		return none
	}
	mut items := []WallpaperDiscoverItem{}
	for entry_any in items_any.as_array() {
		m := agent_usage_map(entry_any)
		items << WallpaperDiscoverItem{
			id:         wp_json_str(m, 'id')
			title:      wp_json_str(m, 'title')
			thumb_url:  wp_json_str(m, 'thumb_url')
			image_url:  wp_json_str(m, 'image_url')
			source_url: wp_json_str(m, 'source_url')
			author:     wp_json_str(m, 'author')
			license:    wp_json_str(m, 'license')
			width:      wp_json_int(m, 'width')
			height:     wp_json_int(m, 'height')
			source:     wp_json_str(m, 'source')
		}
	}
	os.utime(path, int(now), int(now)) or {}
	return items
}

fn wallpaper_acquire_dir_lock(dir string, lock_name string) !filelock.FileLock {
	lock_path := os.join_path(dir, lock_name)
	if os.is_link(lock_path) {
		return error('refusing symlink lock file: ${lock_path}')
	}
	if !os.exists(lock_path) {
		os.write_file(lock_path, '') or {
			return error('cannot create cache lock file ${lock_path}: ${err.msg()}')
		}
	}
	if !os.is_file(lock_path) || os.is_link(lock_path) {
		return error('cache lock path is not a regular file: ${lock_path}')
	}
	os.chmod(lock_path, 0o600) or {}
	mut lock_file := filelock.new_file(lock_path, filelock.LockOptions{})
	if !lock_file.wait_acquire(5 * time.second) {
		return error('timed out waiting for cache lock ${lock_path}')
	}
	return lock_file
}

fn wallpaper_discover_cache_write(key string, items []WallpaperDiscoverItem) {
	dir := resolve_wallpaper_discover_cache_dir()
	if os.is_link(dir) {
		return
	}
	os.mkdir_all(dir) or { return }
	os.chmod(dir, 0o700) or {}
	if os.is_link(dir) {
		return
	}
	mut lock_file := wallpaper_acquire_dir_lock(dir, '.cache.lock') or { return }
	defer {
		lock_file.release()
	}
	now := time.now().unix()
	payload := '{"fetchedAtUnix":${now},"items":${json2.encode(items, escape_unicode: true)}}'
	if u64(payload.len) > wallpaper_discover_cache_max_bytes {
		return
	}
	path := os.join_path(dir, '${key}.json')
	tmp := os.join_path(dir, '.tmp-${os.getpid()}-${time.now().unix_nano()}')
	os.write_file(tmp, payload) or { return }
	os.chmod(tmp, 0o600) or {}
	os.mv(tmp, path) or {
		os.rm(tmp) or {}
		return
	}
	// Prune expired entries first, then enforce max entries and max total bytes by mtime ascending.
	names := os.ls(dir) or { return }
	mut entries := []WallpaperCacheEntryInfo{}
	mut total_bytes := u64(0)
	for name in names {
		if name.starts_with('.') || !name.ends_with('.json') {
			continue
		}
		ep := os.join_path(dir, name)
		if os.is_link(ep) || !os.is_file(ep) {
			continue
		}
		st := os.stat(ep) or { continue }
		if ep != path && i64(st.mtime) > 0 && now >= i64(st.mtime)
			&& (now - i64(st.mtime)) >= wallpaper_discover_cache_ttl_sec {
			os.rm(ep) or {}
			continue
		}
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
		if count <= wallpaper_discover_cache_max_entries
			&& total_bytes <= wallpaper_discover_cache_max_bytes {
			break
		}
		if e.path == path && count > 1 {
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

fn discover_met_items(opts WallpaperDiscoverOptions, deadline_ms i64, max_objects int) ![]WallpaperDiscoverItem {
	capped_opts := WallpaperDiscoverOptions{
		query:     opts.query
		source:    'met'
		limit:     wp_int_min(clamp_discover_limit(opts.limit), max_objects)
		min_width: opts.min_width
		page:      opts.page
		offset:    opts.offset
	}
	search_url := build_met_search_url(capped_opts)
	search_raw := wallpaper_http_get('met', search_url, deadline_ms, wallpaper_discover_max_bytes)!
	ids := parse_met_search_json(search_raw, max_objects)!
	mut items := []WallpaperDiscoverItem{}
	mut last_err := ''
	for oid in ids {
		if deadline_ms - time.now().unix_milli() < 500 {
			break
		}
		obj_url := build_met_object_url(oid)
		obj_raw := wallpaper_http_get('met', obj_url, deadline_ms, wallpaper_discover_max_bytes) or {
			last_err = err.msg()
			if last_err.contains('HTTP 429') || last_err.contains('deadline')
				|| last_err.contains('timed out') {
				break
			}
			continue
		}
		if item := parse_met_object_json(obj_raw) {
			items << item
		}
	}
	if items.len == 0 && last_err.len > 0 {
		return error(last_err)
	}
	return items
}

fn discover_single_source(source string, opts WallpaperDiscoverOptions, deadline_ms i64, met_cap int) ![]WallpaperDiscoverItem {
	match source {
		'wikimedia' {
			url := build_wikimedia_discover_url(opts)
			raw := wallpaper_http_get('wikimedia', url, deadline_ms, wallpaper_discover_max_bytes)!
			return parse_wikimedia_discover_json(raw, opts.min_width, opts.limit)
		}
		'wallhaven' {
			url := build_wallhaven_discover_url(opts)!
			raw := wallpaper_http_get('wallhaven', url, deadline_ms, wallpaper_discover_max_bytes)!
			return parse_wallhaven_discover_json(raw, opts.min_width, opts.limit)
		}
		'aic' {
			url := build_aic_discover_url(opts)
			raw := wallpaper_http_get('aic', url, deadline_ms, wallpaper_discover_max_bytes)!
			return parse_aic_discover_json(raw, opts.min_width, opts.limit)
		}
		'nasa' {
			url := build_nasa_discover_url(opts)
			raw := wallpaper_http_get('nasa', url, deadline_ms, wallpaper_discover_max_bytes)!
			return parse_nasa_discover_json(raw, opts.min_width, opts.limit)
		}
		'met' {
			return discover_met_items(opts, deadline_ms, met_cap)
		}
		else {
			return error('unsupported source "${source}"')
		}
	}
}
