module hornero_core

import os
import x.json2

fn wp_disc_setup() string {
	base := '/tmp/hx-wallpaper-discover-test'
	os.rmdir_all(base) or {}
	os.mkdir_all(base + '/data') or { assert false }
	os.mkdir_all(base + '/state/hornero/wallpaper') or { assert false }
	os.mkdir_all(base + '/config') or { assert false }
	os.mkdir_all(base + '/bin') or { assert false }
	os.setenv('XDG_DATA_HOME', base + '/data', true)
	os.setenv('XDG_STATE_HOME', base + '/state', true)
	os.setenv('XDG_CONFIG_HOME', base + '/config', true)
	os.unsetenv('HORNERO_WALLPAPERS_DIR')
	os.unsetenv('HORNERO_CURL_BIN')
	os.unsetenv('HORNERO_CHROMATIC_BIN')
	return base
}

fn wp_disc_teardown() {
	for k in ['XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_CONFIG_HOME', 'HORNERO_WALLPAPERS_DIR',
		'HORNERO_WALLPAPER_POINTER_FILE', 'HORNERO_CURL_BIN', 'HORNERO_CHROMATIC_BIN'] {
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
