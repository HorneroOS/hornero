module hornero_core

import os
import time

fn with_displays_xdg(tmp string, body fn ()) {
	keys := ['XDG_CONFIG_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME', 'HYPRLAND_INSTANCE_SIGNATURE',
		'NIRI_SOCKET', 'XDG_CURRENT_DESKTOP', 'HORNERO_HYPRCTL_BIN', 'HORNERO_NIRI_BIN',
		'HORNERO_XRANDR_BIN', 'HORNERO_HYPR_MONITORS_LUA_FILE', 'HORNERO_HYPR_MONITORS_CONF_FILE',
		'HORNERO_NIRI_OUTPUTS_KDL_FILE', 'HORNERO_DISPLAY_PROFILES_FILE']
	mut saved := map[string]string{}
	for k in keys {
		saved[k] = os.getenv(k)
		os.unsetenv(k)
	}
	os.mkdir_all(tmp) or {}
	os.setenv('XDG_CONFIG_HOME', os.join_path(tmp, 'config'), true)
	os.setenv('XDG_STATE_HOME', os.join_path(tmp, 'state'), true)
	os.setenv('XDG_CACHE_HOME', os.join_path(tmp, 'cache'), true)
	body()
	for k, v in saved {
		if v.len == 0 {
			os.unsetenv(k)
		} else {
			os.setenv(k, v, true)
		}
	}
}

fn test_displays_parse_hypr_monitors_all_json() {
	raw := '[{"name":"eDP-1","description":"Built-in Display","width":1920,"height":1080,"refreshRate":60.0,"x":0,"y":0,"scale":1.25,"transform":0,"vrr":false,"currentFormat":"XRGB8888","colorManagementPreset":"srgb","sdrBrightness":1.0,"sdrSaturation":1.0,"availableModes":["1920x1080@60.00Hz"],"disabled":false,"focused":true},{"name":"DP-1","description":"OLED","width":2560,"height":1440,"refreshRate":143.997,"x":1920,"y":0,"scale":1.0,"transform":1,"vrr":true,"currentFormat":"XRGB2101010","colorManagementPreset":"hdr","sdrBrightness":1.3,"sdrSaturation":1.1,"availableModes":["2560x1440@144.00Hz"],"disabled":false,"focused":false},{"name":"HDMI-A-1","width":1920,"height":1080,"refreshRate":60,"x":0,"y":0,"scale":1,"transform":0,"disabled":true}]'
	outs := displays_parse_hypr_monitors_all_json(raw) or { panic(err) }
	assert outs.len == 3
	assert outs[0].name == 'eDP-1' && outs[0].scale == 1.25 && outs[0].vrr == 0 && !outs[0].hdr
	assert outs[1].name == 'DP-1' && outs[1].vrr == 1 && outs[1].vrr_supported
	assert outs[1].hdr && outs[1].hdr_supported && outs[1].bitdepth == 10
	assert outs[1].cm == 'hdr' && outs[1].transform == 1
	assert outs[2].disabled
	assert displays_topology_key(outs) == 'DP-1+HDMI-A-1+eDP-1'
}

fn test_displays_parse_niri_outputs_json_and_honest_hdr() {
	raw := '{"eDP-1":{"name":"eDP-1","make":"BOE","model":"0x095F","modes":[{"width":1920,"height":1080,"refresh_rate":60000,"is_preferred":true}],"current_mode":0,"logical":{"x":0,"y":0,"width":1920,"height":1080,"scale":1.0,"transform":"Normal"},"vrr_supported":false,"vrr_enabled":false},"DP-1":{"name":"DP-1","make":"LG","model":"27GP850","modes":[{"width":2560,"height":1440,"refresh_rate":143997,"is_preferred":true}],"current_mode":0,"logical":{"x":1920,"y":0,"width":2560,"height":1440,"scale":1.0,"transform":"90"},"vrr_supported":true,"vrr_enabled":true},"HDMI-A-1":{"name":"HDMI-A-1","modes":[{"width":1920,"height":1080,"refresh_rate":60000}],"current_mode":null,"logical":null,"vrr_supported":false,"vrr_enabled":false}}'
	outs := displays_parse_niri_outputs_json(raw) or { panic(err) }
	assert outs.len == 3
	// Sorted keys: DP-1, HDMI-A-1, eDP-1
	assert outs[0].name == 'DP-1' && outs[0].transform == 1
	assert outs[0].vrr_supported && outs[0].vrr == 1
	assert !outs[0].hdr_supported // Honest: false unless explicitly reported
	assert outs[1].name == 'HDMI-A-1' && outs[1].disabled
	assert outs[2].name == 'eDP-1' && outs[2].description == 'BOE 0x095F'
}

fn test_displays_persist_hypr_lua_and_conf_dropins() {
	tmp := os.join_path(os.temp_dir(), 'hornero-disp-hypr-${os.getpid()}-${time.now().unix_milli()}')
	defer { os.rmdir_all(tmp) or {} }
	with_displays_xdg(tmp, fn [tmp] () {
		os.setenv('HYPRLAND_INSTANCE_SIGNATURE', 'test-sig', true)
		hypr_dir := os.join_path(tmp, 'config', 'hypr')
		os.mkdir_all(hypr_dir) or { panic(err) }
		os.write_file(os.join_path(hypr_dir, 'hyprland.lua'), 'load_user("monitors-user.lua")\n') or {
			panic(err)
		}

		bin_dir := os.join_path(tmp, 'bin')
		os.mkdir_all(bin_dir) or { panic(err) }
		hypr_bin := os.join_path(bin_dir, 'hyprctl')
		os.write_file(hypr_bin, '#!/bin/sh\necho \'[{"name":"eDP-1","width":1920,"height":1080,"refreshRate":60,"x":0,"y":0,"scale":1,"transform":0,"vrr":true,"colorManagementPreset":"hdr","currentFormat":"XRGB2101010","sdrBrightness":1.2,"sdrSaturation":1.0}]\'\n') or {
			panic(err)
		}
		os.chmod(hypr_bin, 0o755) or { panic(err) }
		os.setenv('HORNERO_HYPRCTL_BIN', hypr_bin, true)

		st := displays_status_report()
		assert st.ok, st.message
		assert st.data['compositor'] == 'hyprland'
		assert st.data['configFormat'] == 'hypr-lua'
		assert st.data['dropinPath'].ends_with('hyprland.lua.d/monitors-user.lua')
		assert st.data['dropinIncluded'] == 'true'

		// Persist writes to hyprland.lua.d/monitors-user.lua (NOT ~/.config/hypr/monitors-user.lua).
		pr := displays_persist_report(DisplaysPersistOptions{
			yes: true
		})
		assert pr.ok, pr.message
		lua_dropin := resolve_hypr_monitors_lua_file()
		assert lua_dropin.ends_with('hyprland.lua.d/monitors-user.lua')
		assert os.is_file(lua_dropin)
		assert !os.is_file(os.join_path(hypr_dir, 'monitors-user.lua'))
		lua_txt := os.read_file(lua_dropin) or { '' }
		assert lua_txt.contains('hl.monitor(')
		assert lua_txt.contains('vrr=1')
		assert lua_txt.contains('bitdepth=10')

		// Removing hyprland.lua switches format to hypr-conf and writes hyprland.conf.d/monitors-user.conf.
		os.rm(os.join_path(hypr_dir, 'hyprland.lua')) or {}
		pr_conf := displays_persist_report(DisplaysPersistOptions{
			yes: true
		})
		assert pr_conf.ok, pr_conf.message
		assert pr_conf.data['configFormat'] == 'hypr-conf'
		conf_txt := os.read_file(resolve_hypr_monitors_conf_file()) or { '' }
		assert conf_txt.contains('monitor = eDP-1,')
	})
}

fn test_displays_persist_niri_non_destructive_config_kdl() {
	tmp := os.join_path(os.temp_dir(), 'hornero-disp-niri-${os.getpid()}-${time.now().unix_milli()}')
	defer { os.rmdir_all(tmp) or {} }
	with_displays_xdg(tmp, fn [tmp] () {
		os.setenv('NIRI_SOCKET', '/tmp/fake-niri.sock', true)
		niri_dir := os.join_path(tmp, 'config', 'niri')
		os.mkdir_all(niri_dir) or { panic(err) }
		orig_kdl := '// user config\ninput {\n    keyboard {}\n}\n'
		cfg_kdl := os.join_path(niri_dir, 'config.kdl')
		os.write_file(cfg_kdl, orig_kdl) or { panic(err) }

		bin_dir := os.join_path(tmp, 'bin')
		os.mkdir_all(bin_dir) or { panic(err) }
		niri_bin := os.join_path(bin_dir, 'niri')
		os.write_file(niri_bin, '#!/bin/sh\necho \'{"DP-1":{"name":"DP-1","modes":[{"width":2560,"height":1440,"refresh_rate":120000}],"current_mode":0,"logical":{"x":0,"y":0,"width":2560,"height":1440,"scale":1.0,"transform":"Normal"},"vrr_supported":true,"vrr_enabled":true}}\'\n') or {
			panic(err)
		}
		os.chmod(niri_bin, 0o755) or { panic(err) }
		os.setenv('HORNERO_NIRI_BIN', niri_bin, true)

		pr := displays_persist_report(DisplaysPersistOptions{
			yes: true
		})
		assert pr.ok, pr.message
		assert pr.data['configFormat'] == 'niri-kdl'
		assert pr.data['dropinIncluded'] == 'false'
		assert pr.message.contains('outputs-user.kdl')
		// Never mutate config.kdl!
		assert (os.read_file(cfg_kdl) or { '' }) == orig_kdl

		kdl_out := os.read_file(resolve_niri_outputs_kdl_file()) or { '' }
		assert kdl_out.contains('output "DP-1"')
		assert kdl_out.contains('variable-refresh-rate')

		// When user adds include "outputs-user.kdl", dropinIncluded reports true.
		os.write_file(cfg_kdl, orig_kdl + 'include "outputs-user.kdl"\n') or { panic(err) }
		st := displays_status_report()
		assert st.data['dropinIncluded'] == 'true'
	})
}

fn test_displays_profiles_lifecycle_and_primary_xrandr() {
	tmp := os.join_path(os.temp_dir(), 'hornero-disp-prof-${os.getpid()}-${time.now().unix_milli()}')
	defer { os.rmdir_all(tmp) or {} }
	with_displays_xdg(tmp, fn [tmp] () {
		assert is_valid_display_profile_id('desk-dual_1')
		assert !is_valid_display_profile_id('../escape')
		assert !is_valid_display_profile_id('has space')
		assert !is_valid_display_profile_id('')

		os.setenv('HYPRLAND_INSTANCE_SIGNATURE', 'test-sig', true)
		bin_dir := os.join_path(tmp, 'bin')
		os.mkdir_all(bin_dir) or { panic(err) }
		calls_log := os.join_path(tmp, 'calls.log')
		hypr_bin := os.join_path(bin_dir, 'hyprctl')
		os.write_file(hypr_bin, '#!/bin/sh\necho "hyprctl \$*" >> "${calls_log}"\nif [ "\$1" = "monitors" ]; then echo \'[{"name":"eDP-1","width":1920,"height":1080,"refreshRate":60,"x":0,"y":0,"scale":1,"transform":0},{"name":"DP-1","width":2560,"height":1440,"refreshRate":144,"x":1920,"y":0,"scale":1,"transform":0}]\'; fi\n') or {
			panic(err)
		}
		os.chmod(hypr_bin, 0o755) or { panic(err) }
		xr_bin := os.join_path(bin_dir, 'xrandr')
		os.write_file(xr_bin, '#!/bin/sh\necho "xrandr \$*" >> "${calls_log}"\n') or { panic(err) }
		os.chmod(xr_bin, 0o755) or { panic(err) }
		os.setenv('HORNERO_HYPRCTL_BIN', hypr_bin, true)
		os.setenv('HORNERO_XRANDR_BIN', xr_bin, true)

		spec := '[{"name":"eDP-1","width":1920,"height":1080,"refresh":60,"x":0,"y":0,"scale":1},{"name":"DP-1","width":2560,"height":1440,"refresh":144,"x":1920,"y":0,"scale":1,"primary":true,"vrr":1}]'
		save_res := displays_profile_save_report(DisplaysProfileSaveOptions{
			id:        'desk'
			name:      'Desk Dual'
			spec_json: spec
			yes:       true
		})
		assert save_res.ok, save_res.message
		assert save_res.data['topologyKey'] == 'DP-1+eDP-1'

		list_res := displays_profile_list_report()
		assert list_res.ok && list_res.data['count'] == '1'
		assert list_res.data['matchedProfile'] == 'desk'

		match_res := displays_profile_match_report()
		assert match_res.ok && match_res.data['matchedProfile'] == 'desk'

		show_res := displays_profile_show_report('desk')
		assert show_res.ok && show_res.data['profileId'] == 'desk'

		// Dry-run apply does not execute or mutate activeProfile.
		os.rm(calls_log) or {}
		apply_dry := displays_profile_apply_report(DisplaysProfileApplyOptions{
			id:      'desk'
			persist: true
			dry_run: true
		})
		assert apply_dry.ok && apply_dry.data['dry_run'] == 'true'
		assert !os.is_file(calls_log)
		assert read_display_profiles_store().active_profile == ''

		// Real apply with --persist runs hyprctl, xrandr --primary, updates activeProfile, and writes drop-in.
		apply_res := displays_profile_apply_report(DisplaysProfileApplyOptions{
			id:      'desk'
			persist: true
			yes:     true
		})
		assert apply_res.ok, apply_res.message
		assert apply_res.data['activeProfile'] == 'desk'
		assert os.is_file(resolve_hypr_monitors_conf_file())
		logged := os.read_file(calls_log) or { '' }
		assert logged.contains('hyprctl keyword monitor')
		assert logged.contains('xrandr --output DP-1 --primary')

		del_res := displays_profile_delete_report(DisplaysProfileDeleteOptions{
			id:  'desk'
			yes: true
		})
		assert del_res.ok && del_res.data['activeProfile'] == ''
	})
}
