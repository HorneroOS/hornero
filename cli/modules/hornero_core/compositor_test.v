module hornero_core

import os
import time

fn test_detect_compositor_from_env() {
	assert detect_compositor_from_env('abc123', '', '') == .hyprland
	assert detect_compositor_from_env('', '/run/user/1000/niri.sock', '') == .niri
	assert detect_compositor_from_env('', '', 'Hyprland') == .hyprland
	assert detect_compositor_from_env('', '', 'niri') == .niri
	assert detect_compositor_from_env('', '', 'GNOME') == .unknown
	assert detect_compositor_from_env('', '', '') == .unknown
	assert CompositorKind.hyprland.str() == 'hyprland'
	assert CompositorKind.niri.str() == 'niri'
	assert CompositorKind.unknown.str() == 'unknown'
}

fn test_parse_hypr_monitors_json() {
	raw := '[{"name":"eDP-1","width":1920,"height":1080,"scale":1.5,"focused":true},{"name":"DP-1","width":2560,"height":1440,"scale":1.0,"focused":false}]'
	mons := parse_hypr_monitors_json(raw) or { panic(err) }
	assert mons.len == 2
	assert mons[0].name == 'eDP-1'
	assert mons[0].width == 1920
	assert mons[0].height == 1080
	assert mons[0].scale == 1.5
	assert mons[0].focused == true
	assert mons[1].name == 'DP-1'
	assert mons[1].focused == false
}

fn test_parse_niri_outputs_json() {
	raw := '{"eDP-1":{"name":"eDP-1","logical":{"width":1920,"height":1080,"scale":1.25},"focused":true}}'
	mons := parse_niri_outputs_json(raw) or { panic(err) }
	assert mons.len == 1
	assert mons[0].name == 'eDP-1'
	assert mons[0].width == 1920
	assert mons[0].height == 1080
	assert mons[0].scale == 1.25
	assert mons[0].focused == true
}

fn test_parse_hypr_windows_json() {
	raw := '[{"address":"0x1234","title":"Kitty","class":"kitty","workspace":{"id":1,"name":"1"},"focusHistoryID":0}]'
	wins := parse_hypr_windows_json(raw) or { panic(err) }
	assert wins.len == 1
	assert wins[0].id == '0x1234'
	assert wins[0].title == 'Kitty'
	assert wins[0].app_id == 'kitty'
	assert wins[0].workspace == '1'
	assert wins[0].focused == true
}

fn test_parse_niri_windows_json() {
	raw := '[{"id":42,"title":"Editor","app_id":"code","workspace_id":2,"is_focused":true}]'
	wins := parse_niri_windows_json(raw) or { panic(err) }
	assert wins.len == 1
	assert wins[0].id == '42'
	assert wins[0].title == 'Editor'
	assert wins[0].app_id == 'code'
	assert wins[0].workspace == '2'
	assert wins[0].focused == true
}

fn test_compositor_focus_window_argv() {
	h_argv := compositor_focus_window_argv(.hyprland, '0xdeadbeef') or { panic(err) }
	assert h_argv.len == 4
	assert h_argv[1] == 'dispatch'
	assert h_argv[2] == 'focuswindow'
	assert h_argv[3] == 'address:0xdeadbeef'

	n_argv := compositor_focus_window_argv(.niri, '42') or { panic(err) }
	assert n_argv.len == 6
	assert n_argv[1] == 'msg'
	assert n_argv[2] == 'action'
	assert n_argv[3] == 'focus-window'
	assert n_argv[4] == '--id'
	assert n_argv[5] == '42'

	if _ := compositor_focus_window_argv(.unknown, '42') {
		assert false, 'expected error for unknown compositor'
	}
	if _ := compositor_focus_window_argv(.hyprland, '   ') {
		assert false, 'expected error for empty window id'
	}
	if _ := compositor_focus_window_argv(.hyprland, 'window:1;evil') {
		assert false, 'expected error for non-hex Hyprland window id'
	}
	if _ := compositor_focus_window_argv(.niri, '0xdeadbeef') {
		assert false, 'expected error for non-numeric Niri window id'
	}
	if _ := compositor_focus_window_argv(.niri, '42;evil') {
		assert false, 'expected error for injection-shaped Niri window id'
	}
	h_list := compositor_list_windows_argv(.hyprland) or { panic(err) }
	assert h_list[1..] == ['clients', '-j']
	n_list := compositor_list_windows_argv(.niri) or { panic(err) }
	assert n_list[1..] == ['msg', '--json', 'windows']
	if _ := compositor_list_windows_argv(.sway) {
		assert false, 'sway window listing must stay not-implemented'
	}
}

fn test_compositor_kind_names_and_comm() {
	assert compositor_kind_from_comm('Hyprland') == .hyprland
	assert compositor_kind_from_comm('niri') == .niri
	assert compositor_kind_from_comm('mango') == .mango
	assert compositor_kind_from_comm('sway') == .sway
	assert compositor_kind_from_comm('scroll') == .scroll
	assert compositor_kind_from_comm('miracle-wm') == .miracle
	assert compositor_kind_from_comm('labwc') == .labwc
	assert compositor_kind_from_comm('gnome-shell') == .unknown
	assert CompositorKind.mango.str() == 'mango'
	assert CompositorKind.scroll.str() == 'scroll'
	assert CompositorKind.miracle.str() == 'miracle'
	assert CompositorKind.labwc.str() == 'labwc'
}

fn test_parse_proc_net_unix_inode() {
	content := 'Num       RefCount Protocol Flags    Type St Inode Path\n 123: 00000002 00000000 00010000 0001 01 4242 /run/user/1000/wayland-0\n 124: 00000002 00000000 00010000 0001 03 9999 /run/user/1000/other\n'
	assert parse_proc_net_unix_inode(content, '/run/user/1000/wayland-0') == '4242'
	assert parse_proc_net_unix_inode(content, '/run/user/1000/missing') == ''
	assert pid_for_socket_inode({
		100: ['socket:[111]']
		200: ['socket:[4242]', 'pipe:[7]']
	}, '4242') == 200
	assert pid_for_socket_inode({
		100: ['socket:[111]']
	}, '4242') == 0
}

fn test_detect_from_verified_env_priority_and_staleness() {
	// Live mango wins over live niri (strict priority).
	both := detect_from_verified_env(CompositorEnv{
		mango_sig:   '/run/mango.sock'
		niri_socket: '/run/niri.sock'
	}, ['/run/mango.sock', '/run/niri.sock'], {})
	assert both.kind == .mango && both.env_fallback
	// Stale niri (not live) must not hijack; desktop hint is last resort.
	stale := detect_from_verified_env(CompositorEnv{
		niri_socket:     '/run/stale.sock'
		current_desktop: 'Hyprland'
	}, [], {})
	assert stale.kind == .hyprland && stale.source == 'env:XDG_CURRENT_DESKTOP'
	// Scroll via SWAYSOCK + desktop disambiguation, and via SCROLLSOCK.
	scroll_sway := detect_from_verified_env(CompositorEnv{
		swaysock:        '/run/sway.sock'
		current_desktop: 'scroll'
	}, ['/run/sway.sock'], {})
	assert scroll_sway.kind == .scroll
	scroll_direct := detect_from_verified_env(CompositorEnv{
		scrollsock: '/run/scroll.sock'
		swaysock:   '/run/sway.sock'
	}, ['/run/scroll.sock', '/run/sway.sock'], {})
	assert scroll_direct.kind == .scroll && scroll_direct.source == 'env:SCROLLSOCK'
	// Miracle via I3SOCK + desktop, labwc via verified pid, hypr via socket file.
	miracle := detect_from_verified_env(CompositorEnv{
		i3sock:          '/run/i3.sock'
		current_desktop: 'miracle'
	}, ['/run/i3.sock'], {})
	assert miracle.kind == .miracle
	labwc := detect_from_verified_env(CompositorEnv{ labwc_pid: '777' }, [], {
		'777': 'labwc'
	})
	assert labwc.kind == .labwc && labwc.pid == 777
	labwc_bad := detect_from_verified_env(CompositorEnv{ labwc_pid: '777' }, [], {
		'777': 'sway'
	})
	assert labwc_bad.kind == .unknown
	hypr := detect_from_verified_env(CompositorEnv{
		hypr_sig:        'sig1'
		xdg_runtime_dir: '/run/user/1000'
	}, ['/run/user/1000/hypr/sig1/.socket.sock'], {})
	assert hypr.kind == .hyprland
	no_det := detect_from_verified_env(CompositorEnv{}, [], {})
	assert no_det.kind == .unknown && no_det.source == 'none'
}

fn test_compositor_detect_result_honest_wlr() {
	res := compositor_detect_result_for(CompositorDetection{
		kind:         .sway
		socket:       '/run/sway.sock'
		source:       'env:SWAYSOCK'
		env_fallback: true
	})
	assert res.ok
	assert res.data['backend'] == 'sway'
	assert res.data['env_fallback'] == 'true'
	assert res.data['wlr_output_management'] == 'not-implemented'
	assert res.data['wlr_screencopy'] == 'not-implemented'
	assert res.data['capabilities'] == 'detection'
	assert compositor_capabilities(.hyprland).contains('windows')
	assert compositor_capabilities(.hyprland).contains('screencast')
	assert compositor_capabilities(.niri).contains('screencast')
	assert !compositor_capabilities(.sway).contains('screencast')
	assert compositor_capabilities(.unknown).len == 0
	if _ := compositor_focus_window_argv(.sway, '1') {
		assert false, 'sway focus must stay not-implemented'
	}
}

fn test_compositor_backend_parity_hyprland_and_niri() {
	root := os.join_path(os.temp_dir(), 'hx-compositor-parity-${os.getpid()}-${time.now().unix_nano()}')
	bin_dir := os.join_path(root, 'bin')
	os.mkdir_all(bin_dir) or { assert false }
	saved_hypr := os.getenv('HORNERO_HYPRCTL_BIN')
	saved_niri := os.getenv('HORNERO_NIRI_BIN')
	defer {
		if saved_hypr.len == 0 {
			os.unsetenv('HORNERO_HYPRCTL_BIN')
		} else {
			os.setenv('HORNERO_HYPRCTL_BIN', saved_hypr, true)
		}
		if saved_niri.len == 0 {
			os.unsetenv('HORNERO_NIRI_BIN')
		} else {
			os.setenv('HORNERO_NIRI_BIN', saved_niri, true)
		}
		os.rmdir_all(root) or {}
	}

	calls_log := os.join_path(root, 'calls.log')
	hypr_bin := os.join_path(bin_dir, 'hyprctl')
	niri_bin := os.join_path(bin_dir, 'niri')
	os.write_file(hypr_bin, '#!/bin/sh
echo "hyprctl:\$*" >> "${calls_log}"
case "\$1" in
  monitors) echo \'[{"name":"eDP-1","width":1920,"height":1080,"scale":1.5,"focused":true}]\' ;;
  clients) echo \'[{"address":"0x1a2b","title":"Terminal","class":"kitty","workspace":{"id":1,"name":"1"},"focusHistoryID":0}]\' ;;
  activeworkspace) echo \'{"id":1,"name":"1","monitor":"eDP-1"}\' ;;
  dispatch) exit 0 ;;
  *) exit 1 ;;
esac
') or { assert false }
	os.write_file(niri_bin, '#!/bin/sh
echo "niri:\$*" >> "${calls_log}"
case "\$*" in
  "msg --json outputs") echo \'{"eDP-1":{"name":"eDP-1","logical":{"width":1920,"height":1080,"scale":1.5},"focused":true}}\' ;;
  "msg --json windows") echo \'[{"id":42,"title":"Terminal","app_id":"kitty","workspace_id":1,"is_focused":true}]\' ;;
  "msg --json workspaces") echo \'[{"id":1,"idx":1,"name":"1","output":"eDP-1","is_focused":true,"is_active":true}]\' ;;
  "msg action focus-window --id 42") exit 0 ;;
  *) exit 1 ;;
esac
') or { assert false }
	os.chmod(hypr_bin, 0o755) or { assert false }
	os.chmod(niri_bin, 0o755) or { assert false }
	os.setenv('HORNERO_HYPRCTL_BIN', hypr_bin, true)
	os.setenv('HORNERO_NIRI_BIN', niri_bin, true)

	hb := compositor_backend(.hyprland)
	nb := compositor_backend(.niri)
	assert hb.kind() == .hyprland
	assert nb.kind() == .niri
	assert hb.capabilities() == nb.capabilities()

	hm := hb.list_monitors() or { panic(err) }
	nm := nb.list_monitors() or { panic(err) }
	assert hm == nm
	assert hm.len == 1 && hm[0].name == 'eDP-1' && hm[0].width == 1920 && hm[0].scale == 1.5

	hw := hb.list_windows() or { panic(err) }
	nw := nb.list_windows() or { panic(err) }
	assert hw.len == 1 && nw.len == 1
	assert hw[0].title == nw[0].title && hw[0].app_id == nw[0].app_id && hw[0].workspace == nw[0].workspace && hw[0].focused == nw[0].focused

	hws := hb.active_workspace() or { panic(err) }
	nws := nb.active_workspace() or { panic(err) }
	assert hws == nws
	assert hws.name == '1' && hws.output == 'eDP-1' && hws.focused

	hb.focus_window('0x1a2b') or { panic(err) }
	nb.focus_window('42') or { panic(err) }
	logged := os.read_file(calls_log) or { '' }
	assert logged.contains('hyprctl:dispatch focuswindow address:0x1a2b')
	assert logged.contains('niri:msg action focus-window --id 42')

	sb := compositor_backend(.sway)
	if _ := sb.list_windows() {
		assert false, 'sway backend must return unsupported error'
	} else {
		assert err.msg().contains('not implemented')
		assert !err.msg().contains('hyprctl')
	}
	if _ := sb.active_workspace() {
		assert false, 'sway active_workspace must return unsupported error'
	}

	// Multi-output Niri workspaces: prefer uniquely focused workspace and handle null name.
	multi := parse_niri_workspaces_json('[{"id":1,"idx":1,"name":"unfocused","output":"DP-1","is_active":true,"is_focused":false},{"id":2,"idx":2,"name":null,"output":"eDP-1","is_active":true,"is_focused":true}]') or {
		panic(err)
	}
	assert multi.id == '2' && multi.name == '2' && multi.output == 'eDP-1' && multi.focused
}
