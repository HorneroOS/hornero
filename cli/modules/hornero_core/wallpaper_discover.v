module hornero_core

import crypto.sha256
import os
import os.filelock
import time
import x.json2

pub const wallpaper_discover_default_limit = 20
pub const wallpaper_discover_max_limit = 50
pub const wallpaper_discover_timeout_sec = 10
pub const wallpaper_discover_max_bytes = 4 * 1024 * 1024 // 4 MiB JSON response cap
pub const wallpaper_download_max_bytes = 25 * 1024 * 1024 // 25 MiB image cap
pub const wallpaper_download_timeout_sec = 30
pub const wallpaper_thumb_max_bytes = 4 * 1024 * 1024 // 4 MiB thumbnail cap
pub const wallpaper_thumb_timeout_sec = 10
pub const wallpaper_met_max_objects = 8
pub const wallpaper_met_all_max_objects = 4
pub const wallpaper_http_max_retries = 2
pub const wallpaper_discover_cache_ttl_sec = i64(300)
pub const wallpaper_discover_cache_max_entries = 64
pub const wallpaper_discover_cache_max_bytes = u64(8 * 1024 * 1024)
pub const wallpaper_thumb_cache_max_entries = 256
pub const wallpaper_thumb_cache_max_bytes = u64(64 * 1024 * 1024)
pub const wallpaper_discover_max_page = 1000
pub const wallpaper_discover_max_offset = 10000
pub const wallpaper_download_allowed_hosts = ['upload.wikimedia.org', 'w.wallhaven.cc',
	'th.wallhaven.cc', 'www.artic.edu', 'images-assets.nasa.gov', 'images.metmuseum.org']

const wallpaper_user_agent = 'HorneroOS-horneroctl/0.2 (+https://github.com/HorneroOS/hornero)'

pub struct WallpaperDiscoverOptions {
pub:
	query     string
	source    string = 'wikimedia' // wikimedia | wallhaven | aic | nasa | met | all
	limit     int    = wallpaper_discover_default_limit
	min_width int
	color     string
	page      int = 1
	offset    int
	no_cache  bool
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

pub struct WallpaperThumbOptions {
pub:
	url     string
	dry_run bool
}

// resolve_discovered_wallpapers_dir returns the canonical user directory for
// downloaded remote wallpapers (`$XDG_DATA_HOME/hornero/wallpapers/discovered`).
pub fn resolve_discovered_wallpapers_dir() string {
	return os.join_path(resolve_wallpapers_dir(), 'discovered')
}

// resolve_wallpaper_discover_cache_dir returns the bounded discovery cache directory
// (`$XDG_CACHE_HOME/hornero/wallpaper-discover`, overridable via HORNERO_WALLPAPER_CACHE_DIR).
pub fn resolve_wallpaper_discover_cache_dir() string {
	env := os.getenv('HORNERO_WALLPAPER_CACHE_DIR')
	if env.len > 0 {
		return env
	}
	return os.join_path(resolve_paths().cache_dir, 'hornero', 'wallpaper-discover')
}

// resolve_wallpaper_thumb_cache_dir returns the bounded thumbnail cache directory
// (`$XDG_CACHE_HOME/hornero/wallpaper-thumbs`, overridable via HORNERO_WALLPAPER_THUMB_CACHE_DIR).
pub fn resolve_wallpaper_thumb_cache_dir() string {
	env := os.getenv('HORNERO_WALLPAPER_THUMB_CACHE_DIR')
	if env.len > 0 {
		return env
	}
	return os.join_path(resolve_paths().cache_dir, 'hornero', 'wallpaper-thumbs')
}

fn wallpaper_offline() bool {
	return os.getenv('HORNERO_WALLPAPER_OFFLINE') == '1'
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

// effective_discover_pagination resolves (page, offset) while enforcing bounds
// and mutual exclusion when both non-default values are supplied.
pub fn effective_discover_pagination(opts WallpaperDiscoverOptions) !(int, int) {
	if opts.page < 0 || opts.page > wallpaper_discover_max_page {
		return error('--page must be between 1 and ${wallpaper_discover_max_page} (got ${opts.page})')
	}
	if opts.offset < 0 || opts.offset > wallpaper_discover_max_offset {
		return error('--offset must be between 0 and ${wallpaper_discover_max_offset} (got ${opts.offset})')
	}
	if opts.page > 1 && opts.offset > 0 {
		return error('--page and --offset are mutually exclusive')
	}
	limit := clamp_discover_limit(opts.limit)
	if opts.offset > 0 {
		return (opts.offset / limit) + 1, opts.offset
	}
	page := if opts.page >= 1 { opts.page } else { 1 }
	return page, (page - 1) * limit
}

// build_wikimedia_discover_url builds a privacy-respecting, no-key Wikimedia
// Commons API query URL.
pub fn build_wikimedia_discover_url(opts WallpaperDiscoverOptions) string {
	limit := clamp_discover_limit(opts.limit)
	_, offset := effective_discover_pagination(opts) or { 1, 0 }
	q := url_query_encode(opts.query.trim_space())
	return 'https://commons.wikimedia.org/w/api.php?action=query&generator=search&gsrsearch=${q}&gsrnamespace=6&gsrlimit=${limit}&gsroffset=${offset}&prop=imageinfo&iiprop=url%7Csize%7Cmime%7Cextmetadata&iiurlwidth=640&format=json'
}

// build_wallhaven_discover_url builds a Wallhaven public SFW API search URL
// with purity=100 strictly enforced.
pub fn build_wallhaven_discover_url(opts WallpaperDiscoverOptions) !string {
	page, _ := effective_discover_pagination(opts)!
	q := url_query_encode(opts.query.trim_space())
	mut url := 'https://wallhaven.cc/api/v1/search?q=${q}&purity=100&page=${page}'
	if opts.min_width > 0 {
		url += '&atleast=${opts.min_width}x1'
	}
	clean_color := normalize_hex_color(opts.color)!
	if clean_color.len == 6 {
		url += '&colors=${clean_color}'
	}
	return url
}

// build_aic_discover_url builds an Art Institute of Chicago public-domain search URL.
pub fn build_aic_discover_url(opts WallpaperDiscoverOptions) string {
	limit := clamp_discover_limit(opts.limit)
	page, _ := effective_discover_pagination(opts) or { 1, 0 }
	q := url_query_encode(opts.query.trim_space())
	return 'https://api.artic.edu/api/v1/artworks/search?q=${q}&query[term][is_public_domain]=true&fields=id,title,artist_display,image_id,thumbnail,is_public_domain&limit=${limit}&page=${page}'
}

// build_nasa_discover_url builds a NASA Image and Video Library search URL.
pub fn build_nasa_discover_url(opts WallpaperDiscoverOptions) string {
	limit := clamp_discover_limit(opts.limit)
	page, _ := effective_discover_pagination(opts) or { 1, 0 }
	q := url_query_encode(opts.query.trim_space())
	return 'https://images-api.nasa.gov/search?q=${q}&media_type=image&page=${page}&page_size=${limit}'
}

// build_met_search_url builds a Metropolitan Museum of Art v1.1 public-domain search URL.
// Note: v1/search was retired (410 Gone); v1.1/search is required.
pub fn build_met_search_url(opts WallpaperDiscoverOptions) string {
	raw_limit := clamp_discover_limit(opts.limit)
	capped_limit := if raw_limit > wallpaper_met_max_objects {
		wallpaper_met_max_objects
	} else {
		raw_limit
	}
	_, offset := effective_discover_pagination(opts) or { 1, 0 }
	q := url_query_encode(opts.query.trim_space())
	return 'https://collectionapi.metmuseum.org/public/collection/v1.1/search?q=${q}&isPublicDomain=true&hasImages=true&offset=${offset}&limit=${capped_limit}'
}

// build_met_object_url builds a Metropolitan Museum of Art object detail URL.
pub fn build_met_object_url(object_id int) string {
	return 'https://collectionapi.metmuseum.org/public/collection/v1/objects/${object_id}'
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

fn wp_json_bool(m map[string]json2.Any, key string) bool {
	v := m[key] or { return false }
	if v is bool {
		return v
	}
	return false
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
	if min_width > 0 && width > 0 && width < min_width {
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
		if min_width > 0 && width > 0 && width < min_width {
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

fn is_safe_aic_image_id(id string) bool {
	if id.len == 0 || id.len > 128 {
		return false
	}
	for b in id.bytes() {
		if !(b.is_alnum() || b in [`_`, `-`]) {
			return false
		}
	}
	return true
}

// parse_aic_discover_json decodes an Art Institute of Chicago artworks search
// response, strictly verifying is_public_domain == true and safe IIIF image_id.
pub fn parse_aic_discover_json(raw string, min_width int, limit int) ![]WallpaperDiscoverItem {
	decoded := json2.decode[json2.Any](raw) or {
		return error('invalid AIC API JSON: ${err.msg()}')
	}
	if decoded !is map[string]json2.Any {
		return error('unexpected AIC API response: expected JSON object')
	}
	root := decoded.as_map()
	if 'error' in root {
		return error('AIC API error: ${wp_json_str(root, 'error')}')
	}
	data_any := root['data'] or { return []WallpaperDiscoverItem{} }
	if data_any is json2.Null {
		return []WallpaperDiscoverItem{}
	}
	if data_any !is []json2.Any {
		return error('unexpected AIC API response: data is not an array')
	}
	cap := clamp_discover_limit(limit)
	mut out := []WallpaperDiscoverItem{}
	for entry_any in data_any.as_array() {
		entry := agent_usage_map(entry_any)
		if !wp_json_bool(entry, 'is_public_domain') {
			continue
		}
		image_id := wp_json_str(entry, 'image_id').trim_space()
		if !is_safe_aic_image_id(image_id) {
			continue
		}
		id := wp_json_str(entry, 'id').trim_space()
		if id.len == 0 {
			continue
		}
		image_url := 'https://www.artic.edu/iiif/2/${image_id}/full/1686,/0/default.jpg'
		thumb_url := 'https://www.artic.edu/iiif/2/${image_id}/full/640,/0/default.jpg'
		thumb_obj := wp_json_child(entry, 'thumbnail')
		tw := wp_json_int(thumb_obj, 'width')
		th := wp_json_int(thumb_obj, 'height')
		mut width := 0
		mut height := 0
		if tw > 0 && th > 0 {
			if tw >= 1686 {
				width = 1686
				height = int(i64(th) * 1686 / i64(tw))
			} else {
				width = tw
				height = th
			}
		}
		if min_width > 0 && width > 0 && width < min_width {
			continue
		}
		raw_title := wp_json_str(entry, 'title').fields().join(' ').trim_space()
		title := if raw_title.len > 0 { raw_title } else { 'AIC Artwork ${id}' }
		raw_artist := wp_json_str(entry, 'artist_display').fields().join(' ').trim_space()
		author := if raw_artist.len > 0 { raw_artist } else { 'Art Institute of Chicago' }
		out << WallpaperDiscoverItem{
			id:         id
			title:      title
			thumb_url:  thumb_url
			image_url:  image_url
			source_url: 'https://www.artic.edu/artworks/${url_query_encode(id)}'
			author:     author
			license:    'CC0 1.0'
			width:      width
			height:     height
			source:     'aic'
		}
		if out.len >= cap {
			break
		}
	}
	return out
}

fn is_safe_nasa_id(id string) bool {
	if id.len == 0 || id.len > 200 {
		return false
	}
	if id.contains('..') || id.contains('/') || id.contains('\\') || id.contains('?')
		|| id.contains('#') {
		return false
	}
	for b in id.bytes() {
		if b < 0x20 || b == 0x7f {
			return false
		}
	}
	return true
}

fn normalize_nasa_asset_url(raw string) string {
	t := raw.trim_space()
	prefix := 'http://images-assets.nasa.gov/'
	if t.starts_with(prefix) {
		return 'https://images-assets.nasa.gov/' + t[prefix.len..]
	}
	return t
}

// parse_nasa_discover_json decodes a NASA Image & Video Library response,
// verifying media_type == 'image', safe nasa_id, and images-assets.nasa.gov URLs.
pub fn parse_nasa_discover_json(raw string, min_width int, limit int) ![]WallpaperDiscoverItem {
	decoded := json2.decode[json2.Any](raw) or {
		return error('invalid NASA API JSON: ${err.msg()}')
	}
	if decoded !is map[string]json2.Any {
		return error('unexpected NASA API response: expected JSON object')
	}
	root := decoded.as_map()
	if 'reason' in root && 'collection' !in root {
		return error('NASA API error: ${wp_json_str(root, 'reason')}')
	}
	collection := wp_json_child(root, 'collection')
	items_any := collection['items'] or { return []WallpaperDiscoverItem{} }
	if items_any is json2.Null {
		return []WallpaperDiscoverItem{}
	}
	if items_any !is []json2.Any {
		return error('unexpected NASA API response: collection.items is not an array')
	}
	cap := clamp_discover_limit(limit)
	mut out := []WallpaperDiscoverItem{}
	for entry_any in items_any.as_array() {
		entry := agent_usage_map(entry_any)
		data_any := entry['data'] or { continue }
		if data_any !is []json2.Any {
			continue
		}
		data_arr := data_any.as_array()
		if data_arr.len == 0 {
			continue
		}
		meta := agent_usage_map(data_arr[0])
		if wp_json_str(meta, 'media_type').to_lower() != 'image' {
			continue
		}
		nasa_id := wp_json_str(meta, 'nasa_id').trim_space()
		if !is_safe_nasa_id(nasa_id) {
			continue
		}
		enc_id := url_query_encode(nasa_id)
		mut preview_href := ''
		if links_any := entry['links'] {
			if links_any is []json2.Any {
				for l_any in links_any.as_array() {
					link := agent_usage_map(l_any)
					rel := wp_json_str(link, 'rel').to_lower()
					render := wp_json_str(link, 'render').to_lower()
					if rel != 'preview' && render != 'image' {
						continue
					}
					norm := normalize_nasa_asset_url(wp_json_str(link, 'href'))
					clean_href, host := validate_wallpaper_download_url(norm) or { continue }
					if host == 'images-assets.nasa.gov' {
						preview_href = clean_href
						break
					}
				}
			}
		}
		mut image_url := 'https://images-assets.nasa.gov/image/${enc_id}/${enc_id}~large.jpg'
		mut thumb_url := 'https://images-assets.nasa.gov/image/${enc_id}/${enc_id}~thumb.jpg'
		if preview_href.len > 0 {
			thumb_url = preview_href
			if preview_href.ends_with('~thumb.jpg') {
				prefix := preview_href[..preview_href.len - '~thumb.jpg'.len]
				image_url = '${prefix}~large.jpg'
			}
		}
		// NASA /search omits pixel width/height; min_width only filters known dimensions.
		raw_title := wp_json_str(meta, 'title').fields().join(' ').trim_space()
		title := if raw_title.len > 0 { raw_title } else { 'NASA ${nasa_id}' }
		secondary := wp_json_str(meta, 'secondary_creator').fields().join(' ').trim_space()
		center := wp_json_str(meta, 'center').fields().join(' ').trim_space()
		author := if secondary.len > 0 && center.len > 0 {
			'${secondary} (NASA/${center})'
		} else if secondary.len > 0 {
			secondary
		} else if center.len > 0 {
			'NASA / ${center}'
		} else {
			'NASA'
		}
		out << WallpaperDiscoverItem{
			id:         nasa_id
			title:      title
			thumb_url:  thumb_url
			image_url:  image_url
			source_url: 'https://images.nasa.gov/details/${enc_id}'
			author:     author
			license:    'Public Domain (NASA)'
			width:      0
			height:     0
			source:     'nasa'
		}
		if out.len >= cap {
			break
		}
	}
	return out
}

// parse_met_search_json extracts capped positive object IDs from a Met v1.1 search response.
pub fn parse_met_search_json(raw string, limit int) ![]int {
	decoded := json2.decode[json2.Any](raw) or {
		return error('invalid Met search JSON: ${err.msg()}')
	}
	if decoded !is map[string]json2.Any {
		return error('unexpected Met search response: expected JSON object')
	}
	root := decoded.as_map()
	if 'message' in root && 'objectIDs' !in root && 'total' !in root {
		return error('Met API error: ${wp_json_str(root, 'message')}')
	}
	ids_any := root['objectIDs'] or { return []int{} }
	if ids_any is json2.Null {
		return []int{}
	}
	if ids_any !is []json2.Any {
		return error('unexpected Met search response: objectIDs is not an array')
	}
	cap := if limit > 0 && limit < wallpaper_met_max_objects {
		limit
	} else {
		wallpaper_met_max_objects
	}
	mut ids := []int{}
	for id_any in ids_any.as_array() {
		if id_any is json2.Null {
			continue
		}
		oid := id_any.int()
		if oid <= 0 {
			continue
		}
		ids << oid
		if ids.len >= cap {
			break
		}
	}
	return ids
}

// parse_met_object_json decodes one Met /objects/<id> payload, strictly verifying
// isPublicDomain == true and images.metmuseum.org HTTPS URLs.
pub fn parse_met_object_json(raw string) ?WallpaperDiscoverItem {
	decoded := json2.decode[json2.Any](raw) or { return none }
	if decoded !is map[string]json2.Any {
		return none
	}
	obj := decoded.as_map()
	if !wp_json_bool(obj, 'isPublicDomain') {
		return none
	}
	id := wp_json_int(obj, 'objectID')
	if id <= 0 {
		return none
	}
	raw_image := wp_json_str(obj, 'primaryImage').trim_space()
	image_url, host := validate_wallpaper_download_url(raw_image) or { return none }
	if host != 'images.metmuseum.org' || !wp_is_supported_image_mime_or_url('', image_url) {
		return none
	}
	mut thumb_url := image_url
	raw_thumb := wp_json_str(obj, 'primaryImageSmall').trim_space()
	if clean_thumb, thost := validate_wallpaper_download_url(raw_thumb) {
		if thost == 'images.metmuseum.org' {
			thumb_url = clean_thumb
		}
	}
	raw_title := wp_json_str(obj, 'title').fields().join(' ').trim_space()
	title := if raw_title.len > 0 { raw_title } else { 'The Met #${id}' }
	artist := wp_json_str(obj, 'artistDisplayName').fields().join(' ').trim_space()
	dept := wp_json_str(obj, 'department').fields().join(' ').trim_space()
	author := if artist.len > 0 {
		artist
	} else if dept.len > 0 {
		'The Met (${dept})'
	} else {
		'The Metropolitan Museum of Art'
	}
	raw_obj_url := wp_json_str(obj, 'objectURL').trim_space()
	source_url := if raw_obj_url.starts_with('https://') {
		raw_obj_url
	} else {
		'https://www.metmuseum.org/art/collection/search/${id}'
	}
	return WallpaperDiscoverItem{
		id:         id.str()
		title:      title
		thumb_url:  thumb_url
		image_url:  image_url
		source_url: source_url
		author:     author
		license:    'CC0 1.0'
		width:      0
		height:     0
		source:     'met'
	}
}

// interleave_discover_items round-robins items across multiple providers up to limit.
pub fn interleave_discover_items(lists [][]WallpaperDiscoverItem, limit int) []WallpaperDiscoverItem {
	cap := clamp_discover_limit(limit)
	mut out := []WallpaperDiscoverItem{}
	mut round := 0
	for out.len < cap {
		mut added := false
		for list in lists {
			if round < list.len {
				out << list[round]
				added = true
				if out.len >= cap {
					break
				}
			}
		}
		if !added {
			break
		}
		round++
	}
	return out
}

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
