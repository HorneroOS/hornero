module hornero_core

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
	assert compositor_capabilities(.unknown).len == 0
	if _ := compositor_focus_window_argv(.sway, '1') {
		assert false, 'sway focus must stay not-implemented'
	}
}
