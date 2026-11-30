module hornero_core

import os
import time
import x.json2

pub const wallpaper_discover_default_limit = 20
pub const wallpaper_discover_max_limit = 50
pub const wallpaper_discover_timeout_sec = 10
pub const wallpaper_discover_max_bytes = 4 * 1024 * 1024 // 4 MiB JSON response cap
pub const wallpaper_download_max_bytes = 25 * 1024 * 1024 // 25 MiB image cap
pub const wallpaper_download_timeout_sec = 30
pub const wallpaper_download_allowed_hosts = ['upload.wikimedia.org', 'w.wallhaven.cc',
	'th.wallhaven.cc']

const wallpaper_user_agent = 'HorneroOS-horneroctl/0.2 (+https://github.com/HorneroOS/hornero)'

pub struct WallpaperDiscoverOptions {
pub:
	query     string
	source    string = 'wikimedia' // wikimedia | wallhaven
	limit     int    = wallpaper_discover_default_limit
	min_width int
	color     string
	dry_run   bool
}

pub struct WallpaperDiscoverItem {
pub:
	id         string
	title      string
	thumb_url  string
	image_url  string
	source_url string
	author     string
	license    string
	width      int
	height     int
	source     string
}

pub struct WallpaperDownloadOptions {
pub:
	url     string
	name    string
	dest    string
	dry_run bool
	yes     bool
}

// resolve_discovered_wallpapers_dir returns the canonical user directory for
// downloaded remote wallpapers (`$XDG_DATA_HOME/hornero/wallpapers/discovered`).
pub fn resolve_discovered_wallpapers_dir() string {
	return os.join_path(resolve_wallpapers_dir(), 'discovered')
}

// url_query_encode percent-encodes a query component per RFC 3986 unreserved rules.
pub fn url_query_encode(s string) string {
	hex := '0123456789ABCDEF'
	mut out := []u8{cap: s.len * 3}
	for b in s.bytes() {
		if (b >= `A` && b <= `Z`) || (b >= `a` && b <= `z`) || (b >= `0` && b <= `9`)
			|| b in [`-`, `_`, `.`, `~`] {
			out << b
		} else {
			out << `%`
			out << hex[b >> 4]
			out << hex[b & 0x0f]
		}
	}
	return out.bytestr()
}

// normalize_hex_color validates and normalizes an optional #RRGGBB / RRGGBB hex color.
pub fn normalize_hex_color(raw string) !string {
	t := raw.trim_space()
	if t.len == 0 {
		return ''
	}
	hex := if t.starts_with('#') { t[1..] } else { t }.to_lower()
	if hex.len != 6 {
		return error('invalid --color value "${raw}" (expected 6 hex digits like ff5500 or #ff5500)')
	}
	for b in hex.bytes() {
		if !((b >= `0` && b <= `9`) || (b >= `a` && b <= `f`)) {
			return error('invalid --color value "${raw}" (expected 6 hex digits like ff5500 or #ff5500)')
		}
	}
	return hex
}

fn clamp_discover_limit(limit int) int {
	if limit <= 0 {
		return wallpaper_discover_default_limit
	}
	if limit > wallpaper_discover_max_limit {
		return wallpaper_discover_max_limit
	}
	return limit
}

// build_wikimedia_discover_url builds a privacy-respecting, no-key Wikimedia
// Commons API query URL.
pub fn build_wikimedia_discover_url(opts WallpaperDiscoverOptions) string {
	limit := clamp_discover_limit(opts.limit)
	q := url_query_encode(opts.query.trim_space())
	return 'https://commons.wikimedia.org/w/api.php?action=query&generator=search&gsrsearch=${q}&gsrnamespace=6&gsrlimit=${limit}&prop=imageinfo&iiprop=url%7Csize%7Cmime%7Cextmetadata&iiurlwidth=640&format=json'
}

// build_wallhaven_discover_url builds a Wallhaven public SFW API search URL
// with purity=100 strictly enforced.
pub fn build_wallhaven_discover_url(opts WallpaperDiscoverOptions) !string {
	q := url_query_encode(opts.query.trim_space())
	mut url := 'https://wallhaven.cc/api/v1/search?q=${q}&purity=100'
	if opts.min_width > 0 {
		url += '&atleast=${opts.min_width}x1'
	}
	clean_color := normalize_hex_color(opts.color)!
	if clean_color.len == 6 {
		url += '&colors=${clean_color}'
	}
	return url
}

fn wp_json_str(m map[string]json2.Any, key string) string {
	v := m[key] or { return '' }
	if v is json2.Null {
		return ''
	}
	return v.str()
}

fn wp_json_int(m map[string]json2.Any, key string) int {
	v := m[key] or { return 0 }
	if v is json2.Null {
		return 0
	}
	return v.int()
}

fn wp_json_child(m map[string]json2.Any, key string) map[string]json2.Any {
	v := m[key] or { return map[string]json2.Any{} }
	if v is map[string]json2.Any {
		return v as map[string]json2.Any
	}
	return map[string]json2.Any{}
}

// strip_html_tags strips basic HTML markup and collapses whitespace for
// Wikimedia attribution metadata fields.
fn strip_html_tags(raw string) string {
	mut buf := []u8{cap: raw.len}
	mut in_tag := false
	for b in raw.bytes() {
		if b == `<` {
			in_tag = true
			continue
		}
		if b == `>` {
			in_tag = false
			buf << ` `
			continue
		}
		if !in_tag {
			buf << b
		}
	}
	mut text := buf.bytestr()
	text = text.replace('&amp;', '&')
		.replace('&lt;', '<')
		.replace('&gt;', '>')
		.replace('&quot;', '"')
		.replace('&#39;', "'")
		.replace('&nbsp;', ' ')
	return text.fields().join(' ').trim_space()
}

fn wp_is_supported_image_mime_or_url(mime string, url string) bool {
	if mime.len > 0 {
		return mime in ['image/jpeg', 'image/png', 'image/webp']
	}
	lower := url.to_lower().all_before('?').all_before('#')
	return lower.ends_with('.jpg') || lower.ends_with('.jpeg') || lower.ends_with('.png')
		|| lower.ends_with('.webp')
}

struct WikimediaIndexedItem {
	index int
	item  WallpaperDiscoverItem
}

fn parse_wikimedia_page(page map[string]json2.Any, min_width int) ?WikimediaIndexedItem {
	ii_any := page['imageinfo'] or { return none }
	if ii_any !is []json2.Any {
		return none
	}
	ii_arr := ii_any.as_array()
	if ii_arr.len == 0 {
		return none
	}
	info := agent_usage_map(ii_arr[0])
	image_url := wp_json_str(info, 'url').trim_space()
	if !image_url.starts_with('https://') {
		return none
	}
	mime := wp_json_str(info, 'mime').to_lower()
	if !wp_is_supported_image_mime_or_url(mime, image_url) {
		return none
	}
	width := wp_json_int(info, 'width')
	height := wp_json_int(info, 'height')
	if min_width > 0 && width < min_width {
		return none
	}
	pageid := wp_json_str(page, 'pageid').trim_space()
	raw_title := wp_json_str(page, 'title').trim_space()
	mut title := if raw_title.starts_with('File:') { raw_title[5..] } else { raw_title }
	title = title.replace('_', ' ').trim_space()
	id := if pageid.len > 0 { pageid } else { raw_title }
	if title.len == 0 {
		title = 'Wikimedia ${id}'
	}
	raw_thumb := wp_json_str(info, 'thumburl').trim_space()
	thumb_url := if raw_thumb.starts_with('https://') { raw_thumb } else { image_url }
	raw_source := wp_json_str(info, 'descriptionurl').trim_space()
	source_url := if raw_source.starts_with('https://') {
		raw_source
	} else {
		'https://commons.wikimedia.org/?curid=${id}'
	}
	extmeta := wp_json_child(info, 'extmetadata')
	artist_raw := wp_json_str(wp_json_child(extmeta, 'Artist'), 'value')
	mut author := strip_html_tags(artist_raw)
	if author.len == 0 {
		author = 'Unknown'
	}
	lic_short := strip_html_tags(wp_json_str(wp_json_child(extmeta, 'LicenseShortName'),
		'value'))
	lic_long := strip_html_tags(wp_json_str(wp_json_child(extmeta, 'License'), 'value'))
	license := if lic_short.len > 0 {
		lic_short
	} else if lic_long.len > 0 {
		lic_long
	} else {
		'Unknown'
	}
	return WikimediaIndexedItem{
		index: wp_json_int(page, 'index')
		item:  WallpaperDiscoverItem{
			id:         id
			title:      title
			thumb_url:  thumb_url
			image_url:  image_url
			source_url: source_url
			author:     author
			license:    license
			width:      width
			height:     height
			source:     'wikimedia'
		}
	}
}

// parse_wikimedia_discover_json decodes a Wikimedia Commons API response into
// normalized WallpaperDiscoverItem entries.
pub fn parse_wikimedia_discover_json(raw string, min_width int, limit int) ![]WallpaperDiscoverItem {
	decoded := json2.decode[json2.Any](raw) or {
		return error('invalid Wikimedia API JSON: ${err.msg()}')
	}
	if decoded !is map[string]json2.Any {
		return error('unexpected Wikimedia API response: expected JSON object')
	}
	root := decoded.as_map()
	if 'error' in root {
		err_obj := wp_json_child(root, 'error')
		info := wp_json_str(err_obj, 'info')
		return error('Wikimedia API error: ${if info.len > 0 { info } else { 'unknown error' }}')
	}
	if 'query' !in root {
		return []WallpaperDiscoverItem{}
	}
	query_obj := wp_json_child(root, 'query')
	pages_any := query_obj['pages'] or { return []WallpaperDiscoverItem{} }
	mut indexed := []WikimediaIndexedItem{}
	if pages_any is map[string]json2.Any {
		for _, page_any in pages_any.as_map() {
			if item := parse_wikimedia_page(agent_usage_map(page_any), min_width) {
				indexed << item
			}
		}
	} else if pages_any is []json2.Any {
		for page_any in pages_any.as_array() {
			if item := parse_wikimedia_page(agent_usage_map(page_any), min_width) {
				indexed << item
			}
		}
	}
	indexed.sort_with_compare(fn (a &WikimediaIndexedItem, b &WikimediaIndexedItem) int {
		if a.index != b.index {
			return if a.index < b.index { -1 } else { 1 }
		}
		return if a.item.id < b.item.id {
			-1
		} else if a.item.id > b.item.id {
			1
		} else {
			0
		}
	})
	cap := clamp_discover_limit(limit)
	mut out := []WallpaperDiscoverItem{}
	for entry in indexed {
		out << entry.item
		if out.len >= cap {
			break
		}
	}
	return out
}

fn parse_resolution_pair(res string) (int, int) {
	parts := res.to_lower().split('x')
	if parts.len != 2 {
		return 0, 0
	}
	return parts[0].trim_space().int(), parts[1].trim_space().int()
}

// parse_wallhaven_discover_json decodes a Wallhaven public API response into
// normalized WallpaperDiscoverItem entries, strictly filtering to SFW items.
pub fn parse_wallhaven_discover_json(raw string, min_width int, limit int) ![]WallpaperDiscoverItem {
	decoded := json2.decode[json2.Any](raw) or {
		return error('invalid Wallhaven API JSON: ${err.msg()}')
	}
	if decoded !is map[string]json2.Any {
		return error('unexpected Wallhaven API response: expected JSON object')
	}
	root := decoded.as_map()
	if 'error' in root {
		return error('Wallhaven API error: ${wp_json_str(root, 'error')}')
	}
	data_any := root['data'] or { return error('unexpected Wallhaven API response: missing data array') }
	if data_any !is []json2.Any {
		return error('unexpected Wallhaven API response: data is not an array')
	}
	cap := clamp_discover_limit(limit)
	mut out := []WallpaperDiscoverItem{}
	for entry_any in data_any.as_array() {
		entry := agent_usage_map(entry_any)
		// Strictly enforce SFW purity even if a fixture or upstream response includes non-SFW.
		purity := wp_json_str(entry, 'purity').to_lower()
		if purity != 'sfw' {
			continue
		}
		image_url := wp_json_str(entry, 'path').trim_space()
		if !image_url.starts_with('https://') {
			continue
		}
		file_type := wp_json_str(entry, 'file_type').to_lower()
		if !wp_is_supported_image_mime_or_url(file_type, image_url) {
			continue
		}
		mut width := wp_json_int(entry, 'dimension_x')
		mut height := wp_json_int(entry, 'dimension_y')
		res := wp_json_str(entry, 'resolution').trim_space()
		if (width <= 0 || height <= 0) && res.len > 0 {
			rw, rh := parse_resolution_pair(res)
			if width <= 0 {
				width = rw
			}
			if height <= 0 {
				height = rh
			}
		}
		if min_width > 0 && width < min_width {
			continue
		}
		id := wp_json_str(entry, 'id').trim_space()
		if id.len == 0 {
			continue
		}
		thumbs := wp_json_child(entry, 'thumbs')
		mut thumb_url := wp_json_str(thumbs, 'large').trim_space()
		if !thumb_url.starts_with('https://') {
			thumb_url = wp_json_str(thumbs, 'original').trim_space()
		}
		if !thumb_url.starts_with('https://') {
			thumb_url = wp_json_str(thumbs, 'small').trim_space()
		}
		if !thumb_url.starts_with('https://') {
			thumb_url = image_url
		}
		mut source_url := wp_json_str(entry, 'url').trim_space()
		if !source_url.starts_with('https://') {
			source_url = wp_json_str(entry, 'short_url').trim_space()
		}
		if !source_url.starts_with('https://') {
			source_url = 'https://wallhaven.cc/w/${id}'
		}
		title := if res.len > 0 { 'Wallhaven ${id} (${res})' } else { 'Wallhaven ${id}' }
		out << WallpaperDiscoverItem{
			id:         id
			title:      title
			thumb_url:  thumb_url
			image_url:  image_url
			source_url: source_url
			author:     'Wallhaven'
			license:    'Unknown'
			width:      width
			height:     height
			source:     'wallhaven'
		}
		if out.len >= cap {
			break
		}
	}
	return out
}

// validate_wallpaper_download_url enforces HTTPS-only URLs on the strict
// wallpaper CDN host allowlist (`upload.wikimedia.org`, `w.wallhaven.cc`, `th.wallhaven.cc`).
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

fn format_discover_human(source string, query string, items []WallpaperDiscoverItem) string {
	if items.len == 0 {
		return 'No matching wallpapers found on ${source} for "${query}".'
	}
	mut lines := ['Found ${items.len} wallpaper(s) on ${source} for "${query}":']
	for idx, it in items {
		dims := if it.width > 0 && it.height > 0 { '${it.width}x${it.height}' } else { 'unknown' }
		lines << '  [${idx + 1}] ${it.title} (${dims}, ${it.license}, by ${it.author})'
		lines << '      image: ${it.image_url}'
	}
	return lines.join('\n')
}

// wallpaper_discover_report implements `horneroctl wallpaper discover` (read-only,
// optional, zero-API-key remote discovery via Wikimedia Commons or Wallhaven SFW).
pub fn wallpaper_discover_report(opts WallpaperDiscoverOptions) CommandResult {
	cmd := 'wallpaper discover'
	q := opts.query.trim_space()
	if q.len == 0 {
		return fail_result(cmd, 'missing search query.\nExample: horneroctl wallpaper discover "mountain landscape" --json')
	}
	source := if opts.source.len > 0 { opts.source.to_lower() } else { 'wikimedia' }
	if source !in ['wikimedia', 'wallhaven'] {
		return fail_result(cmd, 'unsupported --source "${opts.source}" (expected wikimedia|wallhaven)')
	}
	limit := clamp_discover_limit(opts.limit)
	_ := normalize_hex_color(opts.color) or { return fail_result(cmd, err.msg()) }
	if source != 'wallhaven' && opts.color.trim_space().len > 0 {
		return fail_result(cmd, '--color filter is only supported with --source wallhaven')
	}
	api_url := if source == 'wallhaven' {
		build_wallhaven_discover_url(opts) or { return fail_result(cmd, err.msg()) }
	} else {
		build_wikimedia_discover_url(opts)
	}
	curl := resolve_curl_bin()
	if curl.len == 0 && !opts.dry_run {
		return fail_result(cmd, 'curl binary not found; cannot query ${source} API')
	}
	prog := if curl.len > 0 { curl } else { 'curl' }
	args := ['--disable', '-fsSL', '--proto', '=https', '--proto-redir', '=https', '--max-redirs',
		'3', '--connect-timeout', '5', '--max-time', wallpaper_discover_timeout_sec.str(),
		'--max-filesize', wallpaper_discover_max_bytes.str(), '-A', wallpaper_user_agent, api_url]
	rep := run_exec(ExecSpec{
		prog:        prog
		args:        args
		dry_run:     opts.dry_run
		timeout_sec: wallpaper_discover_timeout_sec
	})
	if opts.dry_run {
		return ok_result(cmd, 'Dry run: would query ${source} via ${rep.command_line}', {
			'schemaVersion': '1'
			'dry_run':       'true'
			'source':        source
			'query':         q
			'limit':         limit.str()
			'url':           api_url
			'command_line':  rep.command_line
		})
	}
	if !rep.ok {
		return fail_result(cmd, 'wallpaper discover failed (${source}): ${rep.output}')
	}
	if rep.output.len > wallpaper_discover_max_bytes {
		return fail_result(cmd, 'wallpaper discover response exceeds 4 MiB limit (${rep.output.len} bytes)')
	}
	items := if source == 'wallhaven' {
		parse_wallhaven_discover_json(rep.output, opts.min_width, limit) or {
			return fail_result(cmd, err.msg())
		}
	} else {
		parse_wikimedia_discover_json(rep.output, opts.min_width, limit) or {
			return fail_result(cmd, err.msg())
		}
	}
	return ok_result(cmd, format_discover_human(source, q, items), {
		'schemaVersion': '1'
		'source':        source
		'query':         q
		'count':         items.len.str()
		'results':       json2.encode(items, escape_unicode: true)
	})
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
