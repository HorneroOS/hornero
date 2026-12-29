module hornero_core

import os
import time
import x.json2

struct DevboxTestFixture {
	root       string
	bin_dir    string
	podman_bin string
	distro_bin string
	subuid     string
	subgid     string
	shim_dir   string
	workspace  string
	log_file   string
}

fn setup_devbox_fixture(tag string, podman_script string) DevboxTestFixture {
	root := '/tmp/hx-devbox-test-${tag}-${os.getpid()}-${time.now().unix_nano()}'
	bin_dir := os.join_path(root, 'bin')
	shim_dir := os.join_path(root, 'local_bin')
	workspace := os.join_path(root, 'workspace')
	os.mkdir_all(bin_dir) or { panic(err) }
	os.mkdir_all(shim_dir) or { panic(err) }
	os.mkdir_all(workspace) or { panic(err) }

	podman_bin := os.join_path(bin_dir, 'podman')
	os.write_file(podman_bin, podman_script) or { panic(err) }
	os.chmod(podman_bin, 0o755) or { panic(err) }

	distro_bin := os.join_path(bin_dir, 'distrobox')
	os.write_file(distro_bin, '#!/bin/sh\nexit 0\n') or { panic(err) }
	os.chmod(distro_bin, 0o755) or { panic(err) }

	subuid := os.join_path(root, 'subuid')
	subgid := os.join_path(root, 'subgid')
	os.write_file(subuid, 'tester:100000:65536\n') or { panic(err) }
	os.write_file(subgid, 'tester:100000:65536\n') or { panic(err) }

	log_file := os.join_path(root, 'podman-calls.log')

	os.setenv('HORNERO_PODMAN_BIN', podman_bin, true)
	os.setenv('HORNERO_DISTROBOX_BIN', distro_bin, true)
	os.setenv('HORNERO_SUBUID_FILE', subuid, true)
	os.setenv('HORNERO_SUBGID_FILE', subgid, true)
	os.setenv('HORNERO_DEVBOX_USER', 'tester', true)
	os.setenv('HORNERO_DEVBOX_SHIM_DIR', shim_dir, true)
	os.setenv('HORNERO_DEVBOX_LOG', log_file, true)
	os.setenv('HORNERO_DOCKER_SOCK_PATH', os.join_path(root, 'nonexistent-docker.sock'), true)
	os.unsetenv('DOCKER_HOST')
	os.unsetenv('CONTAINER_HOST')

	return DevboxTestFixture{
		root:       root
		bin_dir:    bin_dir
		podman_bin: podman_bin
		distro_bin: distro_bin
		subuid:     subuid
		subgid:     subgid
		shim_dir:   shim_dir
		workspace:  workspace
		log_file:   log_file
	}
}

fn teardown_devbox_fixture(f DevboxTestFixture) {
	for k in ['HORNERO_PODMAN_BIN', 'HORNERO_DISTROBOX_BIN', 'HORNERO_SUBUID_FILE',
		'HORNERO_SUBGID_FILE', 'HORNERO_DEVBOX_USER', 'HORNERO_DEVBOX_SHIM_DIR', 'HORNERO_DEVBOX_LOG',
		'HORNERO_DOCKER_SOCK_PATH', 'DOCKER_HOST', 'CONTAINER_HOST'] {
		os.unsetenv(k)
	}
	if os.exists(f.root) {
		os.rmdir_all(f.root) or {}
	}
}

fn fake_podman_script_standard() string {
	return '#!/bin/sh
if [ -n "$HORNERO_DEVBOX_LOG" ]; then
  printf "%s\\n" "$*" >> "$HORNERO_DEVBOX_LOG"
fi
cmd="$1"
shift
case "$cmd" in
  info)
    cat <<\'JSON\'
{"host":{"security":{"rootless":true}},"version":{"Version":"5.3.1"}}
JSON
    exit 0
    ;;
  ps)
    cat <<\'JSON\'
[
  {"Id":"abc123def456","Names":["dev-rust"],"Image":"archlinux:latest","Status":"Up 2 hours","State":"running","Labels":{"io.hornero.devbox":"true","io.hornero.devbox.workspace":"/tmp/proj-rust"}},
  {"Id":"unlabeled999","Names":["other-user-box"],"Image":"ubuntu:24.04","Status":"Up 1 hour","State":"running","Labels":{"owner":"manual"}},
  {"Id":"def789ghi012","Names":["/dev-go"],"Image":"fedora:41","Status":"Exited (0) 3 days ago","State":"exited","Labels":{"io.hornero.devbox":"true","io.hornero.devbox.workspace":"/tmp/proj-go"}}
]
JSON
    exit 0
    ;;
  inspect)
    name="$1"
    case "$name" in
      dev-rust)
        cat <<\'JSON\'
[{"Id":"abc123def456","Name":"/dev-rust","ImageName":"archlinux:latest","State":{"Status":"running","Running":true},"Config":{"Image":"archlinux:latest","Labels":{"io.hornero.devbox":"true","io.hornero.devbox.workspace":"/tmp/proj-rust","io.hornero.devbox.shims":"cargo"}},"Mounts":[{"Source":"/tmp/proj-rust","Destination":"/tmp/proj-rust","Mode":"rw","RW":true}]}]
JSON
        exit 0
        ;;
      dev-stopped)
        cat <<\'JSON\'
[{"Id":"stop123","Name":"/dev-stopped","ImageName":"archlinux:latest","State":{"Status":"exited","Running":false},"Config":{"Image":"archlinux:latest","Labels":{"io.hornero.devbox":"true","io.hornero.devbox.workspace":"/tmp/proj-stop"}},"Mounts":[]}]
JSON
        exit 0
        ;;
      unlabeled-box)
        cat <<\'JSON\'
[{"Id":"unlabeled999","Name":"/unlabeled-box","ImageName":"ubuntu:24.04","State":{"Status":"running","Running":true},"Config":{"Image":"ubuntu:24.04","Labels":{"custom":"yes"}},"Mounts":[]}]
JSON
        exit 0
        ;;
      *)
        echo "Error: no such container $name" >&2
        exit 125
        ;;
    esac
    ;;
  run)
    echo "abc123created"
    exit 0
    ;;
  exec)
    echo "exec-ok:$*"
    exit 0
    ;;
  rm)
    echo "$*"
    exit 0
    ;;
esac
exit 1
'
}

fn test_devbox_validation_names_images_workspaces_and_packages() {
	for good in ['a', 'devbox1', 'my_dev.box-2', 'HorneroBox99'] {
		assert (validate_devbox_name(good) or { '' }) == good
	}
	for bad in ['', '-leading-dash', '.dot', '_under', 'has space', 'bad/slash', 'bad;cmd', 'bad\nline',
		'bad\0null', 'a..b', 'x'.repeat(65)] {
		if _ := validate_devbox_name(bad) {
			assert false, 'expected invalid name to be rejected: ${bad}'
		}
	}

	for good_img in ['archlinux:latest', 'ghcr.io/horneroos/dev:v1.2',
		'docker.io/library/alpine@sha256:0123456789abcdef'] {
		assert (validate_devbox_image(good_img) or { '' }) == good_img
	}
	for bad_img in ['', '--privileged', '-v', 'alpine --privileged', 'alpine;id', 'alpine\nlatest',
		'alpine\0tag', '/var/run/docker.sock', 'docker.sock:latest', '../bad:img'] {
		if _ := validate_devbox_image(bad_img) {
			assert false, 'expected invalid image to be rejected: ${bad_img}'
		}
	}

	for bad_ws in ['', '/', '/var/run/docker.sock', '/run/docker.sock', '/tmp/docker.sock',
		'/tmp/has:colon', '/tmp/ctrl\nchar', '/tmp/ctrl\0null'] {
		if _ := validate_devbox_workspace(bad_ws) {
			assert false, 'expected invalid workspace to be rejected: ${bad_ws}'
		}
	}

	pkgs := parse_devbox_init_packages_csv('git, neovim, git, gcc-libs, python+3') or {
		assert false, err.msg()
		return
	}
	assert pkgs == ['git', 'neovim', 'gcc-libs', 'python+3']

	for bad_csv in ['', 'git,,neovim', '--privileged', '-y', 'git;id', 'git\nneovim'] {
		if _ := parse_devbox_init_packages_csv(bad_csv) {
			assert false, 'expected invalid init-packages to fail: ${bad_csv}'
		}
	}
}

fn test_devbox_doctor_all_healthy_and_missing_optional_distrobox() {
	f := setup_devbox_fixture('doctor-ok', fake_podman_script_standard())
	defer {
		teardown_devbox_fixture(f)
	}

	res := devbox_doctor_result()
	assert res.ok
	assert res.command == 'devbox doctor'
	assert res.data['podman'] == 'ok'
	assert res.data['subuid'] == 'ok'
	assert res.data['subgid'] == 'ok'
	assert res.data['distrobox'] == 'ok'
	assert res.data['docker-socket-passthrough'] == 'ok'
	assert res.data['rootless'] == 'true'
	assert res.data['failed'] == '0'
	assert res.data['warnings'] == '0'
	assert (res.payload['checks'] or { json2.Any('') }) is []json2.Any

	// Optional distrobox missing -> warns only, still ok: true.
	os.setenv('HORNERO_DISTROBOX_BIN', '/nonexistent-distrobox', true)
	warn_res := devbox_doctor_result()
	assert warn_res.ok
	assert warn_res.data['distrobox'] == 'warn'
	assert warn_res.data['warnings'] == '1'
}

fn test_devbox_doctor_failures_rootful_subid_and_docker_sock() {
	rootful_script := '#!/bin/sh
echo \'{"host":{"security":{"rootless":false}},"version":{"Version":"5.3.1"}}\'
exit 0
'
	f := setup_devbox_fixture('doctor-fail', rootful_script)
	defer {
		teardown_devbox_fixture(f)
	}
	os.write_file(f.subuid, 'otheruser:100000:65536\n') or { panic(err) }
	os.rm(f.subgid) or {}
	os.setenv('DOCKER_HOST', 'unix:///var/run/docker.sock', true)

	res := devbox_doctor_result()
	assert !res.ok
	assert res.data['podman'] == 'fail'
	assert res.data['subuid'] == 'fail'
	assert res.data['subgid'] == 'fail'
	assert res.data['docker-socket-passthrough'] == 'fail'
	assert res.data['rootless'] == 'false'
}

fn test_devbox_list_filters_hornero_labeled_only() {
	f := setup_devbox_fixture('list', fake_podman_script_standard())
	defer {
		teardown_devbox_fixture(f)
	}

	res := devbox_list_result()
	assert res.ok
	assert res.command == 'devbox list'
	assert res.data['count'] == '2'
	arr := (res.payload['devboxes'] or { json2.Any('') }).as_array()
	assert arr.len == 2
	first := arr[0].as_map()
	second := arr[1].as_map()
	assert j_str(first, 'name') == 'dev-rust'
	assert j_str(first, 'image') == 'archlinux:latest'
	assert j_str(first, 'workspace') == '/tmp/proj-rust'
	assert j_str(second, 'name') == 'dev-go'
	assert j_str(second, 'workspace') == '/tmp/proj-go'

	// Empty ps output -> count 0, ok: true.
	empty_script := '#!/bin/sh\necho "[]"\nexit 0\n'
	os.write_file(f.podman_bin, empty_script) or { panic(err) }
	empty_res := devbox_list_result()
	assert empty_res.ok
	assert empty_res.data['count'] == '0'
}

fn test_devbox_status_inspects_labeled_and_shims_refuses_unlabeled() {
	f := setup_devbox_fixture('status', fake_podman_script_standard())
	defer {
		teardown_devbox_fixture(f)
	}

	os.write_file(os.join_path(f.shim_dir, 'nvim'), '#!/bin/sh\n# hornero-devbox-shim: dev-rust\nexec podman exec -it dev-rust nvim "$@"\n') or {
		panic(err)
	}
	os.write_file(os.join_path(f.shim_dir, 'unrelated'), '#!/bin/sh\necho hi\n') or { panic(err) }

	res := devbox_status_result('dev-rust')
	assert res.ok
	assert res.command == 'devbox status'
	assert res.data['name'] == 'dev-rust'
	assert res.data['state'] == 'running'
	assert res.data['image'] == 'archlinux:latest'
	assert res.data['workspace'] == '/tmp/proj-rust'
	shims := json2.decode[[]string](res.data['shims']) or {
		assert false, err.msg()
		return
	}
	assert shims == ['cargo', 'nvim']

	// Unlabeled container must be refused.
	unlabeled := devbox_status_result('unlabeled-box')
	assert !unlabeled.ok
	assert unlabeled.message.contains('io.hornero.devbox=true')

	// Invalid name rejected before calling podman.
	bad_name := devbox_status_result('../escape')
	assert !bad_name.ok
}

fn test_devbox_create_defaults_to_dry_run_rejects_unsafe_and_executes_with_yes() {
	f := setup_devbox_fixture('create', fake_podman_script_standard())
	defer {
		teardown_devbox_fixture(f)
	}

	// Default (neither --dry-run nor --yes) must NOT execute, even with nonexistent podman.
	os.setenv('HORNERO_PODMAN_BIN', '/nonexistent-podman-dryrun', true)
	def_res := devbox_create_result(DevboxCreateOptions{
		name:          'mybox'
		image:         'archlinux:latest'
		workspace:     f.workspace
		init_packages: ['git', 'neovim']
	})
	assert def_res.ok
	assert def_res.data['dry_run'] == 'true'
	assert def_res.data['executed'] == 'false'
	argv := json2.decode[[]string](def_res.data['argv_json']) or {
		assert false, err.msg()
		return
	}
	assert 'io.hornero.devbox=true' in argv
	assert '--userns=keep-id' in argv
	assert 'no-new-privileges:true' in argv
	assert '${f.workspace}:${f.workspace}:rw' in argv
	init_argv := json2.decode[[]string](def_res.data['init_argv_json']) or {
		assert false, err.msg()
		return
	}
	assert init_argv == ['podman', 'exec', 'mybox', 'pacman', '-S', '--noconfirm', '--needed',
		'git', 'neovim']

	// Security rejections even under dry-run.
	assert !devbox_create_result(DevboxCreateOptions{
		name:       'mybox'
		image:      'archlinux:latest'
		workspace:  f.workspace
		privileged: true
		dry_run:    true
	}).ok
	assert !devbox_create_result(DevboxCreateOptions{
		name:         'mybox'
		image:        'archlinux:latest'
		workspace:    f.workspace
		extra_mounts: ['/var/run/docker.sock:/var/run/docker.sock']
		dry_run:      true
	}).ok
	assert !devbox_create_result(DevboxCreateOptions{
		name:      'mybox'
		image:     'archlinux:latest'
		workspace: '/var/run/docker.sock'
		dry_run:   true
	}).ok
	assert !devbox_create_result(DevboxCreateOptions{
		name:      'mybox'
		image:     '--privileged'
		workspace: f.workspace
		dry_run:   true
	}).ok
	assert !devbox_create_result(DevboxCreateOptions{
		name:      'bad\nname'
		image:     'archlinux:latest'
		workspace: f.workspace
		dry_run:   true
	}).ok

	// Explicit --yes executes podman run + init-packages exec.
	os.setenv('HORNERO_PODMAN_BIN', f.podman_bin, true)
	yes_res := devbox_create_result(DevboxCreateOptions{
		name:          'mybox'
		image:         'alpine:3.21'
		workspace:     f.workspace
		init_packages: ['git', 'curl']
		yes:           true
	})
	assert yes_res.ok
	assert yes_res.data['dry_run'] == 'false'
	assert yes_res.data['executed'] == 'true'
	log_txt := os.read_file(f.log_file) or { '' }
	assert log_txt.contains('run -d --name mybox --label io.hornero.devbox=true')
	assert log_txt.contains('exec mybox apk add --no-cache git curl')
}

fn test_devbox_enter_dry_run_label_guard_and_attach() {
	f := setup_devbox_fixture('enter', fake_podman_script_standard())
	defer {
		teardown_devbox_fixture(f)
	}

	// Dry-run succeeds even when podman binary does not exist.
	os.setenv('HORNERO_PODMAN_BIN', '/nonexistent-podman-enter', true)
	dry := devbox_enter_result('dev-rust', true)
	assert dry.ok
	assert dry.data['dry_run'] == 'true'
	assert dry.data['executed'] == 'false'
	assert dry.data['command_line'] == 'podman exec -it dev-rust sh'

	os.setenv('HORNERO_PODMAN_BIN', f.podman_bin, true)
	// Unlabeled container must be refused before exec.
	unlabeled := devbox_enter_result('unlabeled-box', false)
	assert !unlabeled.ok
	assert unlabeled.message.contains('io.hornero.devbox=true')

	// Stopped devbox must be refused before exec.
	stopped := devbox_enter_result('dev-stopped', false)
	assert !stopped.ok
	assert stopped.message.contains('not running')

	log_before := os.read_file(f.log_file) or { '' }
	assert !log_before.contains('exec -it')

	// Running Hornero-labeled devbox attaches via podman exec -it.
	attached := devbox_enter_result('dev-rust', false)
	assert attached.ok
	assert attached.data['executed'] == 'true'
	log_after := os.read_file(f.log_file) or { '' }
	assert log_after.contains('exec -it dev-rust sh')
}

fn test_devbox_remove_defaults_dry_run_and_refuses_unlabeled() {
	f := setup_devbox_fixture('remove', fake_podman_script_standard())
	defer {
		teardown_devbox_fixture(f)
	}

	// Default (no --yes) must NOT execute even with nonexistent podman.
	os.setenv('HORNERO_PODMAN_BIN', '/nonexistent-podman-rm', true)
	dry := devbox_remove_result('dev-rust', false, false)
	assert dry.ok
	assert dry.data['dry_run'] == 'true'
	assert dry.data['executed'] == 'false'
	assert dry.data['requires_label'] == 'io.hornero.devbox=true'
	assert dry.data['command_line'] == 'podman rm -f dev-rust'

	// Explicit --yes on unlabeled container must REFUSE and never call `podman rm`.
	os.setenv('HORNERO_PODMAN_BIN', f.podman_bin, true)
	unlabeled := devbox_remove_result('unlabeled-box', false, true)
	assert !unlabeled.ok
	assert unlabeled.message.contains('io.hornero.devbox=true')
	log_unlabeled := os.read_file(f.log_file) or { '' }
	assert log_unlabeled.contains('inspect unlabeled-box')
	assert !log_unlabeled.contains('rm -f unlabeled-box')

	// Explicit --yes on Hornero-labeled container inspects then removes.
	removed := devbox_remove_result('dev-rust', false, true)
	assert removed.ok
	assert removed.data['executed'] == 'true'
	log_removed := os.read_file(f.log_file) or { '' }
	assert log_removed.contains('inspect dev-rust')
	assert log_removed.contains('rm -f dev-rust')
}
