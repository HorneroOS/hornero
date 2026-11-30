module hornero_core

import os
import x.json2

fn wp_disc_setup() string {
	base := '/tmp/hx-wallpaper-discover-test'
	os.rmdir_all(base) or {}
	os.mkdir_all(base + '/data') or { assert false }
	os.mkdir_all(base + '/state/hornero/wallpaper') or { assert false }
	os.mkdir_all(base + '/cache') or { assert false }
	os.mkdir_all(base + '/config') or { assert false }
	os.mkdir_all(base + '/bin') or { assert false }
	os.setenv('XDG_DATA_HOME', base + '/data', true)
	os.setenv('XDG_STATE_HOME', base + '/state', true)
	os.setenv('XDG_CACHE_HOME', base + '/cache', true)
	os.setenv('XDG_CONFIG_HOME', base + '/config', true)
	os.unsetenv('HORNERO_WALLPAPERS_DIR')
	os.unsetenv('HORNERO_CURL_BIN')
	os.unsetenv('HORNERO_CHROMATIC_BIN')
	os.unsetenv('HORNERO_WALLPAPER_CACHE_DIR')
	os.unsetenv('HORNERO_WALLPAPER_THUMB_CACHE_DIR')
	os.unsetenv('HORNERO_WALLPAPER_OFFLINE')
	os.unsetenv('HORNERO_WALLPAPER_RETRY_MS')
	os.unsetenv('HORNERO_WALLPAPER_DISCOVER_DEADLINE_MS')
	return base
}

fn wp_disc_teardown() {
	for k in ['XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME', 'XDG_CONFIG_HOME',
		'HORNERO_WALLPAPERS_DIR', 'HORNERO_WALLPAPER_POINTER_FILE', 'HORNERO_CURL_BIN',
		'HORNERO_CHROMATIC_BIN', 'HORNERO_WALLPAPER_CACHE_DIR', 'HORNERO_WALLPAPER_THUMB_CACHE_DIR',
		'HORNERO_WALLPAPER_OFFLINE', 'HORNERO_WALLPAPER_RETRY_MS',
		'HORNERO_WALLPAPER_DISCOVER_DEADLINE_MS'] {
		os.unsetenv(k)
	}
	os.rmdir_all('/tmp/hx-wallpaper-discover-test') or {}
}

fn wp_write_stub_curl(bin_dir string, name string, body string) string {
	p := os.join_path(bin_dir, name)
	os.write_file(p, body) or { assert false }
	os.chmod(p, 0o755) or { assert false }
	return p
}

fn test_discover_url_builders_wikimedia_and_wallhaven() {
	wm := build_wikimedia_discover_url(WallpaperDiscoverOptions{
		query:  'andes sunset'
		source: 'wikimedia'
		limit:  15
	})
	assert wm.starts_with('https://commons.wikimedia.org/w/api.php?')
	assert wm.contains('generator=search')
	assert wm.contains('gsrsearch=andes%20sunset')
	assert wm.contains('gsrnamespace=6')
	assert wm.contains('gsrlimit=15')
	assert wm.contains('iiurlwidth=640')

	wh := build_wallhaven_discover_url(WallpaperDiscoverOptions{
		query:     'dark mountain'
		source:    'wallhaven'
		min_width: 1920
		color:     '#1E1E2E'
	}) or {
		assert false, err.msg()
		return
	}
	assert wh.starts_with('https://wallhaven.cc/api/v1/search?')
	assert wh.contains('q=dark%20mountain')
	assert wh.contains('purity=100')
	assert wh.contains('atleast=1920x1')
	assert wh.contains('colors=1e1e2e')
}

fn test_parse_wikimedia_discover_json_fixture() {
	fixture := '{
  "batchcomplete": "",
  "query": {
    "pages": {
      "202": {
        "pageid": 202,
        "ns": 6,
        "title": "File:Patagonia_Peaks.jpg",
        "index": 2,
        "imageinfo": [
          {
            "url": "https://upload.wikimedia.org/wikipedia/commons/2/22/Patagonia_Peaks.jpg",
            "thumburl": "https://upload.wikimedia.org/wikipedia/commons/thumb/2/22/Patagonia_Peaks.jpg/640px-Patagonia_Peaks.jpg",
            "descriptionurl": "https://commons.wikimedia.org/wiki/File:Patagonia_Peaks.jpg",
            "width": 3840,
            "height": 2160,
            "mime": "image/jpeg",
            "extmetadata": {
              "Artist": { "value": "<a href=\\"https://commons.wikimedia.org/wiki/User:Jane\\">Jane &amp; Co</a>" },
              "LicenseShortName": { "value": "CC BY-SA 4.0" }
            }
          }
        ]
      },
      "101": {
        "pageid": 101,
        "ns": 6,
        "title": "File:Andes_Dawn.png",
        "index": 1,
        "imageinfo": [
          {
            "url": "https://upload.wikimedia.org/wikipedia/commons/1/11/Andes_Dawn.png",
            "thumburl": "https://upload.wikimedia.org/wikipedia/commons/thumb/1/11/Andes_Dawn.png/640px-Andes_Dawn.png",
            "descriptionurl": "https://commons.wikimedia.org/wiki/File:Andes_Dawn.png",
            "width": 2560,
            "height": 1440,
            "mime": "image/png",
            "extmetadata": {
              "Artist": { "value": "<span>Carlos</span>" },
              "LicenseShortName": { "value": "CC0" }
            }
          }
        ]
      },
      "303": {
        "pageid": 303,
        "ns": 6,
        "title": "File:Small_Thumb.jpg",
        "index": 3,
        "imageinfo": [
          {
            "url": "https://upload.wikimedia.org/wikipedia/commons/3/33/Small_Thumb.jpg",
            "width": 800,
            "height": 600,
            "mime": "image/jpeg"
          }
        ]
      },
      "404": {
        "pageid": 404,
        "ns": 6,
        "title": "File:Vector_Logo.svg",
        "index": 4,
        "imageinfo": [
          {
            "url": "https://upload.wikimedia.org/wikipedia/commons/4/44/Vector_Logo.svg",
            "width": 4000,
            "height": 3000,
            "mime": "image/svg+xml"
          }
        ]
      }
    }
  }
}'
	items := parse_wikimedia_discover_json(fixture, 1920, 10) or {
		assert false, err.msg()
		return
	}
	assert items.len == 2
	// Ordered by Wikimedia search `index` ascending: 101 first, then 202.
	assert items[0].id == '101'
	assert items[0].title == 'Andes Dawn.png'
	assert items[0].author == 'Carlos'
	assert items[0].license == 'CC0'
	assert items[0].width == 2560
	assert items[0].height == 1440
	assert items[0].source == 'wikimedia'
	assert items[0].thumb_url.contains('640px-Andes_Dawn.png')

	assert items[1].id == '202'
	assert items[1].title == 'Patagonia Peaks.jpg'
	assert items[1].author == 'Jane & Co'
	assert items[1].license == 'CC BY-SA 4.0'
	assert items[1].image_url == 'https://upload.wikimedia.org/wikipedia/commons/2/22/Patagonia_Peaks.jpg'
	assert items[1].source_url == 'https://commons.wikimedia.org/wiki/File:Patagonia_Peaks.jpg'

	// formatversion=2 array pages + limit=1
	arr_fixture := '{"query":{"pages":[{"pageid":77,"title":"File:Cloud_Sea.webp","index":1,"imageinfo":[{"url":"https://upload.wikimedia.org/wikipedia/commons/7/77/Cloud_Sea.webp","width":1920,"height":1080,"mime":"image/webp"}]}]}}'
	arr_items := parse_wikimedia_discover_json(arr_fixture, 0, 1) or {
		assert false, err.msg()
		return
	}
	assert arr_items.len == 1
	assert arr_items[0].id == '77'
	assert arr_items[0].author == 'Unknown'
	assert arr_items[0].license == 'Unknown'

	// Empty Wikimedia search returns empty slice without error
	empty := parse_wikimedia_discover_json('{"batchcomplete":""}', 0, 10) or {
		assert false, err.msg()
		return
	}
	assert empty.len == 0

	// Malformed JSON errors cleanly
	if _ := parse_wikimedia_discover_json('{not json', 0, 10) {
		assert false, 'malformed JSON must fail'
	}
}

fn test_parse_wallhaven_discover_json_fixture() {
	fixture := '{
  "data": [
    {
      "id": "8o29wy",
      "url": "https://wallhaven.cc/w/8o29wy",
      "short_url": "https://whvn.cc/8o29wy",
      "purity": "sfw",
      "dimension_x": 3840,
      "dimension_y": 2160,
      "resolution": "3840x2160",
      "file_type": "image/jpeg",
      "colors": ["#1e1e2e", "#89b4fa"],
      "path": "https://w.wallhaven.cc/full/8o/wallhaven-8o29wy.jpg",
      "thumbs": {
        "large": "https://th.wallhaven.cc/lg/8o/8o29wy.jpg",
        "original": "https://th.wallhaven.cc/orig/8o/8o29wy.jpg",
        "small": "https://th.wallhaven.cc/small/8o/8o29wy.jpg"
      }
    },
    {
      "id": "badnsfw",
      "url": "https://wallhaven.cc/w/badnsfw",
      "purity": "nsfw",
      "dimension_x": 3840,
      "dimension_y": 2160,
      "file_type": "image/png",
      "path": "https://w.wallhaven.cc/full/ba/wallhaven-badnsfw.png",
      "thumbs": { "large": "https://th.wallhaven.cc/lg/ba/badnsfw.png" }
    },
    {
      "id": "badsketchy",
      "url": "https://wallhaven.cc/w/badsketchy",
      "purity": "sketchy",
      "dimension_x": 3840,
      "dimension_y": 2160,
      "file_type": "image/png",
      "path": "https://w.wallhaven.cc/full/bs/wallhaven-badsketchy.png",
      "thumbs": { "large": "https://th.wallhaven.cc/lg/bs/badsketchy.png" }
    },
    {
      "id": "smallone",
      "url": "https://wallhaven.cc/w/smallone",
      "purity": "sfw",
      "dimension_x": 1280,
      "dimension_y": 720,
      "file_type": "image/jpeg",
      "path": "https://w.wallhaven.cc/full/sm/wallhaven-smallone.jpg",
      "thumbs": { "large": "https://th.wallhaven.cc/lg/sm/smallone.jpg" }
    },
    {
      "id": "resonly",
      "url": "https://wallhaven.cc/w/resonly",
      "purity": "sfw",
      "resolution": "2560x1440",
      "file_type": "image/png",
      "path": "https://w.wallhaven.cc/full/re/wallhaven-resonly.png",
      "thumbs": { "small": "https://th.wallhaven.cc/small/re/resonly.png" }
    }
  ]
}'
	items := parse_wallhaven_discover_json(fixture, 1920, 10) or {
		assert false, err.msg()
		return
	}
	assert items.len == 2
	assert items[0].id == '8o29wy'
	assert items[0].title == 'Wallhaven 8o29wy (3840x2160)'
	assert items[0].thumb_url == 'https://th.wallhaven.cc/lg/8o/8o29wy.jpg'
	assert items[0].image_url == 'https://w.wallhaven.cc/full/8o/wallhaven-8o29wy.jpg'
	assert items[0].source_url == 'https://wallhaven.cc/w/8o29wy'
	assert items[0].author == 'Wallhaven'
	assert items[0].license == 'Unknown'
	assert items[0].width == 3840
	assert items[0].height == 2160
	assert items[0].source == 'wallhaven'

	assert items[1].id == 'resonly'
	assert items[1].width == 2560
	assert items[1].height == 1440
	assert items[1].thumb_url == 'https://th.wallhaven.cc/small/re/resonly.png'

	// Limit cap works
	limited := parse_wallhaven_discover_json(fixture, 1920, 1) or {
		assert false, err.msg()
		return
	}
	assert limited.len == 1
}

fn test_download_url_validation_https_and_allowlist() {
	for good in [
		'https://upload.wikimedia.org/wikipedia/commons/a/ab/Test.jpg',
		'https://w.wallhaven.cc/full/8o/wallhaven-8o29wy.jpg',
		'https://th.wallhaven.cc/lg/8o/8o29wy.jpg',
	] {
		u, h := validate_wallpaper_download_url(good) or {
			assert false, 'expected ${good} to pass: ${err.msg()}'
			return
		}
		assert u == good
		assert h.len > 0
	}

	for bad in [
		'',
		'http://upload.wikimedia.org/a.jpg',
		'file:///etc/passwd',
		'ftp://w.wallhaven.cc/a.jpg',
		'https://evil.com/wall.jpg',
		'https://upload.wikimedia.org.evil.com/wall.jpg',
		'https://commons.wikimedia.org/wiki/File:Test.jpg',
		'https://wallhaven.cc/w/8o29wy',
		'https://user@upload.wikimedia.org/a.jpg',
		'https://upload.wikimedia.org:8443/a.jpg',
		'https://upload.wikimedia.org/',
		'https://w.wallhaven.cc/bad url.jpg',
	] {
		if _, _ := validate_wallpaper_download_url(bad) {
			assert false, 'expected ${bad} to be rejected'
		}
	}
}

fn test_download_path_traversal_rejection() {
	base := wp_disc_setup()
	defer {
		wp_disc_teardown()
	}

	// Slug checks
	assert (validate_wallpaper_slug('andes-sunset_01') or { '' }) == 'andes-sunset_01'
	for bad_name in ['', '../escape', 'a/b', 'a\\b', '.hidden', '..', 'bad space', 'a..b'] {
		if _ := validate_wallpaper_slug(bad_name) {
			assert false, 'expected slug "${bad_name}" to be rejected'
		}
	}

	// Default dest points to $XDG_DATA_HOME/hornero/wallpapers/discovered
	def_dest := validate_wallpaper_dest_dir('') or {
		assert false, err.msg()
		return
	}
	assert def_dest == base + '/data/hornero/wallpapers/discovered'

	// Dest traversal & symlink rejection
	for bad_dest in ['../outside', '/tmp/../etc', 'foo\\bar'] {
		if _ := validate_wallpaper_dest_dir(bad_dest) {
			assert false, 'expected dest "${bad_dest}" to be rejected'
		}
	}
	link_dest := base + '/link-dest'
	os.symlink(base + '/data', link_dest) or { assert false }
	if _ := validate_wallpaper_dest_dir(link_dest) {
		assert false, 'expected symlink dest to be rejected'
	}
}

fn test_download_magic_byte_detection() {
	png_hdr := [u8(0x89), 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00]
	assert (detect_wallpaper_image_ext(png_hdr) or { '' }) == 'png'

	jpg_hdr := [u8(0xff), 0xd8, 0xff, 0xe0, 0x00, 0x10]
	assert (detect_wallpaper_image_ext(jpg_hdr) or { '' }) == 'jpg'

	webp_hdr := [u8(0x52), 0x49, 0x46, 0x46, 0x24, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50]
	assert (detect_wallpaper_image_ext(webp_hdr) or { '' }) == 'webp'

	for bad in [
		'<html>not an image</html>'.bytes(),
		'<svg xmlns="http://www.w3.org/2000/svg"></svg>'.bytes(),
		[u8(0x52), 0x49, 0x46, 0x46, 0x00, 0x00, 0x00, 0x00, 0x41, 0x56, 0x49, 0x20],
		[u8(0x89), 0x50, 0x4e],
		[]u8{},
	] {
		if _ := detect_wallpaper_image_ext(bad) {
			assert false, 'expected non-image bytes to be rejected'
		}
	}
}

fn test_discover_and_download_offline_stub_and_local_offline_safety() {
	base := wp_disc_setup()
	defer {
		wp_disc_teardown()
	}

	// Nonexistent curl proves dry-run never executes network and local set/current never touch network
	os.setenv('HORNERO_CURL_BIN', '/nonexistent-curl-hornero-test', true)
	os.write_file(base + '/local.jpg', 'local-bytes') or { assert false }
	os.setenv('HORNERO_WALLPAPER_POINTER_FILE', base + '/state/hornero/wallpaper/path', true)
	set_r := wallpaper_report(WallpaperOptions{
		action: 'set'
		path:   base + '/local.jpg'
		yes:    true
	})
	assert set_r.ok, set_r.message
	cur_r := wallpaper_report(WallpaperOptions{ action: 'current' })
	assert cur_r.ok && cur_r.message == base + '/local.jpg'

	dr_disc := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:   'andes'
		source:  'wallhaven'
		dry_run: true
	})
	assert dr_disc.ok, dr_disc.message
	assert dr_disc.data['dry_run'] == 'true'
	assert dr_disc.data['url'].contains('purity=100')

	// Stub curl returning Wallhaven JSON fixture
	stub_disc := wp_write_stub_curl(base + '/bin', 'curl-disc.sh', '#!/bin/sh\ncat <<\'EOF\'\n{"data":[{"id":"wh1","url":"https://wallhaven.cc/w/wh1","purity":"sfw","dimension_x":1920,"dimension_y":1080,"resolution":"1920x1080","file_type":"image/jpeg","path":"https://w.wallhaven.cc/full/wh/wallhaven-wh1.jpg","thumbs":{"large":"https://th.wallhaven.cc/lg/wh/wh1.jpg"}}]}\nEOF\n')
	os.setenv('HORNERO_CURL_BIN', stub_disc, true)
	disc_r := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:  'andes'
		source: 'wallhaven'
	})
	assert disc_r.ok, disc_r.message
	assert disc_r.data['count'] == '1'
	parsed := json2.decode[json2.Any](disc_r.data['results']) or {
		assert false, err.msg()
		return
	}
	arr := parsed.as_array()
	assert arr.len == 1
	item := agent_usage_map(arr[0])
	assert wp_json_str(item, 'id') == 'wh1'
	assert wp_json_str(item, 'source') == 'wallhaven'
	assert wp_json_str(item, 'image_url') == 'https://w.wallhaven.cc/full/wh/wallhaven-wh1.jpg'

	// Download requires --yes unless --dry-run
	no_yes := wallpaper_download_report(WallpaperDownloadOptions{
		url: 'https://w.wallhaven.cc/full/wh/wallhaven-wh1.jpg'
	})
	assert !no_yes.ok
	assert no_yes.message.contains('--yes')

	os.setenv('HORNERO_CURL_BIN', '/nonexistent-curl-hornero-test', true)
	dr_dl := wallpaper_download_report(WallpaperDownloadOptions{
		url:     'https://w.wallhaven.cc/full/wh/wallhaven-wh1.jpg'
		name:    'andes-peak'
		dry_run: true
	})
	assert dr_dl.ok, dr_dl.message
	assert dr_dl.data['path'] == base + '/data/hornero/wallpapers/discovered/andes-peak.jpg'
	assert !os.exists(base + '/data/hornero/wallpapers/discovered')

	// Stub curl writing valid PNG magic bytes -> saved to discovered/andes-peak.png
	stub_png := wp_write_stub_curl(base + '/bin', 'curl-png.sh', '#!/bin/sh\nout=""\nwhile [ "\$#" -gt 0 ]; do\n  if [ "\$1" = "-o" ]; then out="\$2"; shift 2; continue; fi\n  shift\ndone\nprintf "\\211PNG\\r\\n\\032\\nFAKEPNG" > "\$out"\n')
	os.setenv('HORNERO_CURL_BIN', stub_png, true)
	dl_ok := wallpaper_download_report(WallpaperDownloadOptions{
		url:  'https://upload.wikimedia.org/wikipedia/commons/1/11/Andes.png'
		name: 'andes-peak'
		yes:  true
	})
	assert dl_ok.ok, dl_ok.message
	expected_path := base + '/data/hornero/wallpapers/discovered/andes-peak.png'
	assert dl_ok.data['path'] == expected_path
	assert dl_ok.data['format'] == 'png'
	assert os.is_file(expected_path)

	// Stub curl writing HTML -> rejected by magic-byte check, no file left behind
	stub_html := wp_write_stub_curl(base + '/bin', 'curl-html.sh', '#!/bin/sh\nout=""\nwhile [ "\$#" -gt 0 ]; do\n  if [ "\$1" = "-o" ]; then out="\$2"; shift 2; continue; fi\n  shift\ndone\nprintf "<html>oops</html>" > "\$out"\n')
	os.setenv('HORNERO_CURL_BIN', stub_html, true)
	dl_bad_magic := wallpaper_download_report(WallpaperDownloadOptions{
		url:  'https://w.wallhaven.cc/full/wh/wallhaven-wh1.jpg'
		name: 'bad-html'
		yes:  true
	})
	assert !dl_bad_magic.ok
	assert dl_bad_magic.message.contains('PNG, JPEG, or WebP')
	assert !os.exists(base + '/data/hornero/wallpapers/discovered/bad-html.jpg')

	// Stub curl writing > 25 MiB -> rejected by max-size cap, no file left behind
	stub_big := wp_write_stub_curl(base + '/bin', 'curl-big.sh', '#!/bin/sh\nout=""\nwhile [ "\$#" -gt 0 ]; do\n  if [ "\$1" = "-o" ]; then out="\$2"; shift 2; continue; fi\n  shift\ndone\ntruncate -s 26214401 "\$out"\n')
	os.setenv('HORNERO_CURL_BIN', stub_big, true)
	dl_too_big := wallpaper_download_report(WallpaperDownloadOptions{
		url:  'https://w.wallhaven.cc/full/wh/wallhaven-wh1.jpg'
		name: 'too-big'
		yes:  true
	})
	assert !dl_too_big.ok
	assert dl_too_big.message.contains('25 MiB')
	assert !os.exists(base + '/data/hornero/wallpapers/discovered/too-big.jpg')
}

fn test_discover_url_builders_cc0_and_pagination() {
	wm_p2 := build_wikimedia_discover_url(WallpaperDiscoverOptions{
		query:  'patagonia'
		source: 'wikimedia'
		limit:  10
		page:   2
	})
	assert wm_p2.contains('gsroffset=10')

	wm_off := build_wikimedia_discover_url(WallpaperDiscoverOptions{
		query:  'patagonia'
		source: 'wikimedia'
		limit:  10
		offset: 25
	})
	assert wm_off.contains('gsroffset=25')

	wh_p3 := build_wallhaven_discover_url(WallpaperDiscoverOptions{
		query:  'nebula'
		source: 'wallhaven'
		page:   3
	}) or {
		assert false, err.msg()
		return
	}
	assert wh_p3.contains('purity=100')
	assert wh_p3.contains('page=3')

	aic_url := build_aic_discover_url(WallpaperDiscoverOptions{
		query: 'starry night'
		limit: 12
		page:  2
	})
	assert aic_url.starts_with('https://api.artic.edu/api/v1/artworks/search?')
	assert aic_url.contains('query[term][is_public_domain]=true')
	assert aic_url.contains('limit=12')
	assert aic_url.contains('page=2')

	nasa_url := build_nasa_discover_url(WallpaperDiscoverOptions{
		query: 'james webb'
		limit: 8
		page:  3
	})
	assert nasa_url.starts_with('https://images-api.nasa.gov/search?')
	assert nasa_url.contains('media_type=image')
	assert nasa_url.contains('page=3')
	assert nasa_url.contains('page_size=8')

	met_url := build_met_search_url(WallpaperDiscoverOptions{
		query:  'landscape'
		limit:  25
		offset: 16
	})
	assert met_url.starts_with('https://collectionapi.metmuseum.org/public/collection/v1.1/search?')
	assert met_url.contains('isPublicDomain=true')
	assert met_url.contains('hasImages=true')
	assert met_url.contains('offset=16')
	assert met_url.contains('limit=8')

	if _, _ := effective_discover_pagination(WallpaperDiscoverOptions{
		query:  'x'
		page:   2
		offset: 10
	}) {
		assert false, 'expected mutual exclusion between page and offset'
	}
}

fn test_parse_aic_nasa_met_and_cc0_allowlist() {
	// Allowlist includes www.artic.edu, images-assets.nasa.gov, images.metmuseum.org
	for good in [
		'https://www.artic.edu/iiif/2/abc-123_45/full/1686,/0/default.jpg',
		'https://images-assets.nasa.gov/image/PIA23645/PIA23645~large.jpg',
		'https://images.metmuseum.org/CRDImages/ep/original/DP-14936-001.jpg',
	] {
		u, _ := validate_wallpaper_download_url(good) or {
			assert false, 'expected ${good} to pass: ${err.msg()}'
			return
		}
		assert u == good
	}
	if _, _ := validate_wallpaper_download_url('https://evil.artic.edu/a.jpg') {
		assert false, 'evil subdomain must be rejected'
	}

	// AIC fixture: filters is_public_domain == false, null image_id, unsafe image_id
	aic_fixture := '{
  "data": [
    {
      "id": 27992,
      "title": "A Sunday\\non La Grande Jatte",
      "artist_display": "Georges Seurat\\nFrench, 1859-1891",
      "image_id": "2d484387-2509-5e8e-2c43-22f9981972eb",
      "is_public_domain": true,
      "thumbnail": { "width": 3000, "height": 2000 }
    },
    {
      "id": 99991,
      "title": "Copyrighted Work",
      "artist_display": "Modern Artist",
      "image_id": "11111111-1111-1111-1111-111111111111",
      "is_public_domain": false,
      "thumbnail": { "width": 2000, "height": 1000 }
    },
    {
      "id": 99992,
      "title": "No Digitized Image",
      "image_id": null,
      "is_public_domain": true
    },
    {
      "id": 99993,
      "title": "Path Injection Attempt",
      "image_id": "../secret",
      "is_public_domain": true
    }
  ]
}'
	aic_items := parse_aic_discover_json(aic_fixture, 0, 10) or {
		assert false, err.msg()
		return
	}
	assert aic_items.len == 1
	assert aic_items[0].id == '27992'
	assert aic_items[0].title == 'A Sunday on La Grande Jatte'
	assert aic_items[0].author == 'Georges Seurat French, 1859-1891'
	assert aic_items[0].license == 'CC0 1.0'
	assert aic_items[0].source == 'aic'
	assert aic_items[0].width == 1686
	assert aic_items[0].height == 1124
	assert aic_items[0].image_url == 'https://www.artic.edu/iiif/2/2d484387-2509-5e8e-2c43-22f9981972eb/full/1686,/0/default.jpg'
	assert aic_items[0].thumb_url == 'https://www.artic.edu/iiif/2/2d484387-2509-5e8e-2c43-22f9981972eb/full/640,/0/default.jpg'
	assert aic_items[0].source_url == 'https://www.artic.edu/artworks/27992'

	// NASA fixture: enforces media_type == image, safe nasa_id, http->https upgrade ONLY for exact host, ~large.jpg (never ~orig), min_width keeps dimensionless items
	nasa_fixture := '{
  "collection": {
    "items": [
      {
        "data": [{
          "nasa_id": "PIA23645",
          "title": "Carina Cliffs",
          "media_type": "image",
          "center": "GSFC",
          "secondary_creator": "NASA, ESA, CSA, STScI"
        }],
        "links": [{
          "rel": "preview",
          "render": "image",
          "href": "http://images-assets.nasa.gov/image/PIA23645/PIA23645~thumb.jpg"
        }]
      },
      {
        "data": [{
          "nasa_id": "VID001",
          "title": "Launch Video",
          "media_type": "video"
        }]
      },
      {
        "data": [{
          "nasa_id": "../bad/id",
          "title": "Traversal",
          "media_type": "image"
        }]
      }
    ]
  }
}'
	nasa_items := parse_nasa_discover_json(nasa_fixture, 1920, 10) or {
		assert false, err.msg()
		return
	}
	assert nasa_items.len == 1
	assert nasa_items[0].id == 'PIA23645'
	assert nasa_items[0].thumb_url == 'https://images-assets.nasa.gov/image/PIA23645/PIA23645~thumb.jpg'
	assert nasa_items[0].image_url == 'https://images-assets.nasa.gov/image/PIA23645/PIA23645~large.jpg'
	assert !nasa_items[0].image_url.contains('~orig')
	assert nasa_items[0].author == 'NASA, ESA, CSA, STScI (NASA/GSFC)'
	assert nasa_items[0].license == 'Public Domain (NASA)'
	assert nasa_items[0].source_url == 'https://images.nasa.gov/details/PIA23645'
	assert nasa_items[0].source == 'nasa'

	// Met search + object fixtures
	met_ids := parse_met_search_json('{"total":12,"objectIDs":[1,2,3,4,5,6,7,8,9,10,11,12]}',
		20) or {
		assert false, err.msg()
		return
	}
	assert met_ids.len == 8

	met_empty := parse_met_search_json('{"total":0,"objectIDs":null}', 10) or {
		assert false, err.msg()
		return
	}
	assert met_empty.len == 0

	met_ok := parse_met_object_json('{"objectID":436535,"isPublicDomain":true,"title":"Wheat Field with Cypresses","artistDisplayName":"Vincent van Gogh","department":"European Paintings","primaryImage":"https://images.metmuseum.org/CRDImages/ep/original/DT1567.jpg","primaryImageSmall":"https://images.metmuseum.org/CRDImages/ep/web-large/DT1567.jpg","objectURL":"https://www.metmuseum.org/art/collection/search/436535"}') or {
		assert false, 'expected valid Met object'
		return
	}
	assert met_ok.id == '436535'
	assert met_ok.author == 'Vincent van Gogh'
	assert met_ok.license == 'CC0 1.0'
	assert met_ok.source == 'met'
	if _ := parse_met_object_json('{"objectID":100,"isPublicDomain":false,"primaryImage":"https://images.metmuseum.org/a.jpg"}') {
		assert false, 'non-public-domain Met object must be rejected'
	}
}

fn test_http_429_retry_after_and_410_fail_fast() {
	base := wp_disc_setup()
	defer {
		wp_disc_teardown()
	}
	os.setenv('HORNERO_WALLPAPER_RETRY_MS', '5', true)

	// 1) Stub returns HTTP 429 + Retry-After: 1 on attempt 1, then HTTP 200 on attempt 2
	count_file := base + '/retry-count.txt'
	stub_retry := wp_write_stub_curl(base + '/bin', 'curl-retry.sh', '#!/bin/sh
hdr=""
while [ "\$#" -gt 0 ]; do
  if [ "\$1" = "-D" ]; then hdr="\$2"; shift 2; continue; fi
  shift
done
c=0
if [ -f "${count_file}" ]; then c=\$(cat "${count_file}"); fi
c=\$((c + 1))
echo "\$c" > "${count_file}"
if [ "\$c" -eq 1 ]; then
  printf "HTTP/2 429\\r\\nRetry-After: 1\\r\\n\\r\\n" > "\$hdr"
  printf "rate limited\\n__HORNERO_HTTP_STATUS__:429\\n"
  exit 0
fi
printf "HTTP/2 200\\r\\n\\r\\n" > "\$hdr"
printf "{\\"data\\":[{\\"id\\":10,\\"title\\":\\"Lake\\",\\"artist_display\\":\\"Artist\\",\\"image_id\\":\\"img-10\\",\\"is_public_domain\\":true}]}\\n__HORNERO_HTTP_STATUS__:200\\n"
')
	os.setenv('HORNERO_CURL_BIN', stub_retry, true)
	r_ok := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:    'lake'
		source:   'aic'
		no_cache: true
	})
	assert r_ok.ok, r_ok.message
	assert r_ok.data['count'] == '1'
	assert (os.read_file(count_file) or { '' }).trim_space() == '2'

	// 2) Exhausted 429 -> max 2 retries (3 total attempts) and actionable rate-limited error
	fail_count := base + '/fail-429-count.txt'
	stub_429 := wp_write_stub_curl(base + '/bin', 'curl-429.sh', '#!/bin/sh
hdr=""
while [ "\$#" -gt 0 ]; do
  if [ "\$1" = "-D" ]; then hdr="\$2"; shift 2; continue; fi
  shift
done
c=0
if [ -f "${fail_count}" ]; then c=\$(cat "${fail_count}"); fi
c=\$((c + 1))
echo "\$c" > "${fail_count}"
printf "HTTP/2 429\\r\\nRetry-After: 2\\r\\n\\r\\n" > "\$hdr"
printf "too many requests\\n__HORNERO_HTTP_STATUS__:429\\n"
')
	os.setenv('HORNERO_CURL_BIN', stub_429, true)
	r_429 := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:    'lake'
		source:   'aic'
		no_cache: true
	})
	assert !r_429.ok
	assert r_429.message == 'rate-limited by aic (HTTP 429; retry after 2s)', r_429.message
	assert (os.read_file(fail_count) or { '' }).trim_space() == '3'

	// 3) Deadline guard aborts immediately without sleeping when Retry-After exceeds remaining budget
	os.setenv('HORNERO_WALLPAPER_DISCOVER_DEADLINE_MS', '1500', true)
	dl_count := base + '/dl-429-count.txt'
	stub_429_big := wp_write_stub_curl(base + '/bin', 'curl-429-big.sh', '#!/bin/sh
hdr=""
while [ "\$#" -gt 0 ]; do
  if [ "\$1" = "-D" ]; then hdr="\$2"; shift 2; continue; fi
  shift
done
c=0
if [ -f "${dl_count}" ]; then c=\$(cat "${dl_count}"); fi
c=\$((c + 1))
echo "\$c" > "${dl_count}"
printf "HTTP/2 429\\r\\nRetry-After: 5\\r\\n\\r\\n" > "\$hdr"
printf "too many\\n__HORNERO_HTTP_STATUS__:429\\n"
')
	os.setenv('HORNERO_CURL_BIN', stub_429_big, true)
	r_guard := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:    'lake'
		source:   'aic'
		no_cache: true
	})
	assert !r_guard.ok
	assert r_guard.message == 'rate-limited by aic (HTTP 429; retry after 5s)'
	assert (os.read_file(dl_count) or { '' }).trim_space() == '1'
	os.unsetenv('HORNERO_WALLPAPER_DISCOVER_DEADLINE_MS')

	// 4) 410 Gone fails immediately with zero retries
	gone_count := base + '/gone-count.txt'
	stub_410 := wp_write_stub_curl(base + '/bin', 'curl-410.sh', '#!/bin/sh
hdr=""
while [ "\$#" -gt 0 ]; do
  if [ "\$1" = "-D" ]; then hdr="\$2"; shift 2; continue; fi
  shift
done
c=0
if [ -f "${gone_count}" ]; then c=\$(cat "${gone_count}"); fi
c=\$((c + 1))
echo "\$c" > "${gone_count}"
printf "HTTP/2 410\\r\\n\\r\\n" > "\$hdr"
printf "retired\\n__HORNERO_HTTP_STATUS__:410\\n"
')
	os.setenv('HORNERO_CURL_BIN', stub_410, true)
	r_410 := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:    'lake'
		source:   'met'
		no_cache: true
	})
	assert !r_410.ok
	assert r_410.message.contains('410 Gone')
	assert (os.read_file(gone_count) or { '' }).trim_space() == '1'
}

fn test_discover_met_fanout_cap_and_all_interleave_and_partial_resilience() {
	base := wp_disc_setup()
	defer {
		wp_disc_teardown()
	}
	met_obj_calls := base + '/met-obj-calls.txt'
	stub_multi := wp_write_stub_curl(base + '/bin', 'curl-multi.sh', '#!/bin/sh
hdr=""
url=""
for a in "\$@"; do url="\$a"; done
while [ "\$#" -gt 0 ]; do
  if [ "\$1" = "-D" ]; then hdr="\$2"; shift 2; continue; fi
  shift
done
if [ -n "\$hdr" ]; then printf "HTTP/2 200\\r\\n\\r\\n" > "\$hdr"; fi
case "\$url" in
  *api.artic.edu*)
    printf "{\\"data\\":[{\\"id\\":1,\\"title\\":\\"AIC One\\",\\"artist_display\\":\\"A1\\",\\"image_id\\":\\"aic1\\",\\"is_public_domain\\":true},{\\"id\\":2,\\"title\\":\\"AIC Two\\",\\"artist_display\\":\\"A2\\",\\"image_id\\":\\"aic2\\",\\"is_public_domain\\":true}]}\\n__HORNERO_HTTP_STATUS__:200\\n"
    ;;
  *images-api.nasa.gov*)
    printf "{\\"collection\\":{\\"items\\":[{\\"data\\":[{\\"nasa_id\\":\\"N1\\",\\"title\\":\\"NASA One\\",\\"media_type\\":\\"image\\"}],\\"links\\":[{\\"rel\\":\\"preview\\",\\"href\\":\\"https://images-assets.nasa.gov/image/N1/N1~thumb.jpg\\"}]}]}}\\n__HORNERO_HTTP_STATUS__:200\\n"
    ;;
  *commons.wikimedia.org*)
    printf "{\\"query\\":{\\"pages\\":{\\"501\\":{\\"pageid\\":501,\\"title\\":\\"File:WM_One.jpg\\",\\"index\\":1,\\"imageinfo\\":[{\\"url\\":\\"https://upload.wikimedia.org/wikipedia/commons/5/50/WM_One.jpg\\",\\"width\\":1920,\\"height\\":1080,\\"mime\\":\\"image/jpeg\\"}]}}}}\\n__HORNERO_HTTP_STATUS__:200\\n"
    ;;
  *collectionapi.metmuseum.org/public/collection/v1.1/search*)
    printf "{\\"total\\":12,\\"objectIDs\\":[101,102,103,104,105,106,107,108,109,110,111,112]}\\n__HORNERO_HTTP_STATUS__:200\\n"
    ;;
  *collectionapi.metmuseum.org/public/collection/v1/objects/*)
    echo "\$url" >> "${met_obj_calls}"
    oid=\${url##*/}
    printf "{\\"objectID\\":\${oid},\\"isPublicDomain\\":true,\\"title\\":\\"Met \${oid}\\",\\"artistDisplayName\\":\\"Met Artist\\",\\"primaryImage\\":\\"https://images.metmuseum.org/CRDImages/ep/original/M\${oid}.jpg\\"}\\n__HORNERO_HTTP_STATUS__:200\\n"
    ;;
esac
')
	os.setenv('HORNERO_CURL_BIN', stub_multi, true)

	// 1) Standalone Met strictly caps object fan-out at 8 even when search returns 12 IDs
	met_res := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:    'sunflowers'
		source:   'met'
		limit:    20
		no_cache: true
	})
	assert met_res.ok, met_res.message
	assert met_res.data['count'] == '8'
	met_lines := (os.read_file(met_obj_calls) or { '' }).trim_space().split_into_lines()
	assert met_lines.len == 8

	// 2) `all` mode interleaves round-robin across aic, nasa, wikimedia, met (met capped <= 4)
	os.rm(met_obj_calls) or {}
	all_res := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:    'sunflowers'
		source:   'all'
		limit:    8
		no_cache: true
	})
	assert all_res.ok, all_res.message
	assert all_res.data['source'] == 'all'
	all_arr := (json2.decode[json2.Any](all_res.data['results']) or {
		assert false, err.msg()
		return
	}).as_array()
	assert all_arr.len >= 5
	// First 4 items round-robin across the 4 providers in order: aic, nasa, wikimedia, met
	assert wp_json_str(agent_usage_map(all_arr[0]), 'source') == 'aic'
	assert wp_json_str(agent_usage_map(all_arr[1]), 'source') == 'nasa'
	assert wp_json_str(agent_usage_map(all_arr[2]), 'source') == 'wikimedia'
	assert wp_json_str(agent_usage_map(all_arr[3]), 'source') == 'met'

	// 3) Partial resilience: Met fails 410 while aic/nasa/wikimedia succeed -> warnings surfaced
	stub_partial := wp_write_stub_curl(base + '/bin', 'curl-partial.sh', '#!/bin/sh
hdr=""
url=""
for a in "\$@"; do url="\$a"; done
while [ "\$#" -gt 0 ]; do
  if [ "\$1" = "-D" ]; then hdr="\$2"; shift 2; continue; fi
  shift
done
case "\$url" in
  *collectionapi.metmuseum.org*)
    if [ -n "\$hdr" ]; then printf "HTTP/2 410\\r\\n\\r\\n" > "\$hdr"; fi
    printf "retired\\n__HORNERO_HTTP_STATUS__:410\\n"
    ;;
  *api.artic.edu*)
    if [ -n "\$hdr" ]; then printf "HTTP/2 200\\r\\n\\r\\n" > "\$hdr"; fi
    printf "{\\"data\\":[{\\"id\\":1,\\"title\\":\\"AIC One\\",\\"artist_display\\":\\"A1\\",\\"image_id\\":\\"aic1\\",\\"is_public_domain\\":true}]}\\n__HORNERO_HTTP_STATUS__:200\\n"
    ;;
  *images-api.nasa.gov*)
    if [ -n "\$hdr" ]; then printf "HTTP/2 200\\r\\n\\r\\n" > "\$hdr"; fi
    printf "{\\"collection\\":{\\"items\\":[]}}\\n__HORNERO_HTTP_STATUS__:200\\n"
    ;;
  *commons.wikimedia.org*)
    if [ -n "\$hdr" ]; then printf "HTTP/2 200\\r\\n\\r\\n" > "\$hdr"; fi
    printf "{\\"batchcomplete\\":\\"\\"}\\n__HORNERO_HTTP_STATUS__:200\\n"
    ;;
esac
')
	os.setenv('HORNERO_CURL_BIN', stub_partial, true)
	part_res := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:    'partial'
		source:   'all'
		limit:    8
		no_cache: true
	})
	assert part_res.ok, part_res.message
	assert part_res.data['count'] == '1'
	assert part_res.data['warnings'].contains('met:')
}

fn test_discover_bounded_cache_eviction_and_offline_mode() {
	base := wp_disc_setup()
	defer {
		wp_disc_teardown()
	}
	cache_dir := base + '/custom-disc-cache'
	os.setenv('HORNERO_WALLPAPER_CACHE_DIR', cache_dir, true)

	stub_aic := wp_write_stub_curl(base + '/bin', 'curl-aic.sh', '#!/bin/sh
cat <<\'EOF\'
{"data":[{"id":7,"title":"Horizon","artist_display":"Painter","image_id":"img7","is_public_domain":true}]}
EOF
')
	os.setenv('HORNERO_CURL_BIN', stub_aic, true)
	first := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:  'horizon'
		source: 'aic'
		page:   2
	})
	assert first.ok, first.message
	assert first.data['cached'] == 'false'
	assert first.data['page'] == '2'
	assert os.is_dir(cache_dir)

	// Cache hit works offline with HORNERO_CURL_BIN=/nonexistent and HORNERO_WALLPAPER_OFFLINE=1
	os.setenv('HORNERO_CURL_BIN', '/nonexistent-curl-hornero-test', true)
	os.setenv('HORNERO_WALLPAPER_OFFLINE', '1', true)
	second := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:  'horizon'
		source: 'aic'
		page:   2
	})
	assert second.ok, second.message
	assert second.data['cached'] == 'true'
	assert second.data['count'] == '1'

	// --no-cache bypasses cache read and blocks in offline mode
	no_cache_off := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:    'horizon'
		source:   'aic'
		page:     2
		no_cache: true
	})
	assert !no_cache_off.ok
	assert no_cache_off.message.contains('HORNERO_WALLPAPER_OFFLINE=1')

	// --dry-run and errors never write cache entries
	os.unsetenv('HORNERO_WALLPAPER_OFFLINE')
	before_files := (os.ls(cache_dir) or { []string{} }).filter(!it.starts_with('.'))
	dr := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:   'never-cached'
		source:  'aic'
		dry_run: true
	})
	assert dr.ok
	err_res := wallpaper_discover_report(WallpaperDiscoverOptions{
		query:  'never-cached-err'
		source: 'aic'
	})
	assert !err_res.ok
	after_files := (os.ls(cache_dir) or { []string{} }).filter(!it.starts_with('.'))
	assert after_files.len == before_files.len

	// Bounded eviction: writing 70 entries keeps <= 64 .json files
	for idx in 0 .. 70 {
		wallpaper_discover_cache_write('k-${idx:03}', [
			WallpaperDiscoverItem{
				id:        '${idx}'
				title:     'T${idx}'
				image_url: 'https://www.artic.edu/iiif/2/a/full/1686,/0/default.jpg'
				source:    'aic'
			},
		])
	}
	json_files := (os.ls(cache_dir) or { []string{} }).filter(!it.starts_with('.')
		&& it.ends_with('.json'))
	assert json_files.len <= wallpaper_discover_cache_max_entries
}

fn test_wallpaper_thumb_cache_hit_4mib_and_magic_bytes() {
	base := wp_disc_setup()
	defer {
		wp_disc_teardown()
	}
	thumb_dir := base + '/thumb-cache'
	os.setenv('HORNERO_WALLPAPER_THUMB_CACHE_DIR', thumb_dir, true)

	// Dry run needs zero network
	os.setenv('HORNERO_CURL_BIN', '/nonexistent-curl-hornero-test', true)
	thumb_url := 'https://www.artic.edu/iiif/2/abc123/full/640,/0/default.jpg'
	dr := wallpaper_thumb_report(WallpaperThumbOptions{
		url:     thumb_url
		dry_run: true
	})
	assert dr.ok, dr.message
	assert dr.data['dry_run'] == 'true'
	assert dr.data['cache_dir'] == thumb_dir
	assert !dr.data['command_line'].contains(' -L')

	// Stub writes valid JPEG bytes and verifies -L is NOT passed to curl
	args_log := base + '/thumb-curl-args.txt'
	stub_jpg := wp_write_stub_curl(base + '/bin', 'curl-thumb-jpg.sh', '#!/bin/sh
echo "\$@" > "${args_log}"
out=""
while [ "\$#" -gt 0 ]; do
  if [ "\$1" = "-o" ]; then out="\$2"; shift 2; continue; fi
  shift
done
printf "\\377\\330\\377\\340FAKEJPEG" > "\$out"
')
	os.setenv('HORNERO_CURL_BIN', stub_jpg, true)
	miss := wallpaper_thumb_report(WallpaperThumbOptions{
		url: thumb_url
	})
	assert miss.ok, miss.message
	assert miss.data['cached'] == 'false'
	assert miss.data['format'] == 'jpg'
	assert os.is_file(miss.data['path'])
	logged_args := os.read_file(args_log) or { '' }
	assert !logged_args.contains(' -L ')

	// Cache hit works offline with zero network calls
	os.setenv('HORNERO_CURL_BIN', '/nonexistent-curl-hornero-test', true)
	os.setenv('HORNERO_WALLPAPER_OFFLINE', '1', true)
	hit := wallpaper_thumb_report(WallpaperThumbOptions{
		url: thumb_url
	})
	assert hit.ok, hit.message
	assert hit.data['cached'] == 'true'
	assert hit.data['path'] == miss.data['path']

	// Offline miss fails cleanly
	os.unsetenv('HORNERO_WALLPAPER_OFFLINE')
	// Reject HTML payload and > 4 MiB payload on new URLs
	stub_html := wp_write_stub_curl(base + '/bin', 'curl-thumb-html.sh', '#!/bin/sh
out=""
while [ "\$#" -gt 0 ]; do
  if [ "\$1" = "-o" ]; then out="\$2"; shift 2; continue; fi
  shift
done
printf "<html>404</html>" > "\$out"
')
	os.setenv('HORNERO_CURL_BIN', stub_html, true)
	bad_magic := wallpaper_thumb_report(WallpaperThumbOptions{
		url: 'https://www.artic.edu/iiif/2/bad1/full/640,/0/default.jpg'
	})
	assert !bad_magic.ok
	assert bad_magic.message.contains('PNG, JPEG, or WebP')

	stub_big := wp_write_stub_curl(base + '/bin', 'curl-thumb-big.sh', '#!/bin/sh
out=""
while [ "\$#" -gt 0 ]; do
  if [ "\$1" = "-o" ]; then out="\$2"; shift 2; continue; fi
  shift
done
truncate -s 4194305 "\$out"
')
	os.setenv('HORNERO_CURL_BIN', stub_big, true)
	too_big := wallpaper_thumb_report(WallpaperThumbOptions{
		url: 'https://www.artic.edu/iiif/2/big1/full/640,/0/default.jpg'
	})
	assert !too_big.ok
	assert too_big.message.contains('4 MiB')
}
