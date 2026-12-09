module hornero_core

import os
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
