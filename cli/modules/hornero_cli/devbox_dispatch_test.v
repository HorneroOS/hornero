module hornero_cli

import os
import time

fn setup_devbox_dispatch_env(tag string) string {
	root := '/tmp/hx-devbox-dispatch-${tag}-${os.getpid()}-${time.now().unix_nano()}'
	bin_dir := os.join_path(root, 'bin')
	ws := os.join_path(root, 'ws')
	os.mkdir_all(bin_dir) or { panic(err) }
	os.mkdir_all(ws) or { panic(err) }

	podman_bin := os.join_path(bin_dir, 'podman')
	script := '#!/bin/sh
cmd="$1"
shift
case "$cmd" in
  info)
    echo \'{"host":{"security":{"rootless":true}},"version":{"Version":"5.3.1"}}\'
    exit 0
    ;;
  ps)
    echo \'[{"Id":"abc123","Names":["box1"],"Image":"archlinux:latest","Status":"Up","State":"running","Labels":{"io.hornero.devbox":"true","io.hornero.devbox.workspace":"/tmp/ws"}}]\'
    exit 0
    ;;
  inspect)
    if [ "$1" = "box1" ]; then
      echo \'[{"Id":"abc123","Name":"/box1","ImageName":"archlinux:latest","State":{"Status":"running","Running":true},"Config":{"Image":"archlinux:latest","Labels":{"io.hornero.devbox":"true","io.hornero.devbox.workspace":"/tmp/ws"}},"Mounts":[]}]\'
      exit 0
    fi
    if [ "$1" = "unlabeled" ]; then
      echo \'[{"Id":"u1","Name":"/unlabeled","ImageName":"alpine:latest","State":{"Status":"running","Running":true},"Config":{"Image":"alpine:latest","Labels":{}},"Mounts":[]}]\'
      exit 0
    fi
    exit 125
    ;;
  run|exec|rm)
    exit 0
    ;;
esac
exit 1
'
	os.write_file(podman_bin, script) or { panic(err) }
	os.chmod(podman_bin, 0o755) or { panic(err) }

	subuid := os.join_path(root, 'subuid')
	subgid := os.join_path(root, 'subgid')
	os.write_file(subuid, 'tester:100000:65536\n') or { panic(err) }
	os.write_file(subgid, 'tester:100000:65536\n') or { panic(err) }

	os.setenv('HORNERO_PODMAN_BIN', podman_bin, true)
	os.setenv('HORNERO_DISTROBOX_BIN', '/nonexistent-distrobox-dtest', true)
	os.setenv('HORNERO_SUBUID_FILE', subuid, true)
	os.setenv('HORNERO_SUBGID_FILE', subgid, true)
	os.setenv('HORNERO_DEVBOX_USER', 'tester', true)
	os.setenv('HORNERO_DEVBOX_SHIM_DIR', os.join_path(root, 'shims'), true)
	os.setenv('HORNERO_DOCKER_SOCK_PATH', os.join_path(root, 'no-docker.sock'), true)
	os.unsetenv('DOCKER_HOST')
	os.unsetenv('CONTAINER_HOST')
	return root
}

fn teardown_devbox_dispatch_env(root string) {
	for k in ['HORNERO_PODMAN_BIN', 'HORNERO_DISTROBOX_BIN', 'HORNERO_SUBUID_FILE',
		'HORNERO_SUBGID_FILE', 'HORNERO_DEVBOX_USER', 'HORNERO_DEVBOX_SHIM_DIR',
		'HORNERO_DOCKER_SOCK_PATH', 'DOCKER_HOST', 'CONTAINER_HOST'] {
		os.unsetenv(k)
	}
	if os.exists(root) {
		os.rmdir_all(root) or {}
	}
}

fn test_devbox_help_and_completions() {
	assert root_help().contains('devbox')
	assert bash_completion().contains('devbox')
	assert zsh_completion().contains('devbox')
	assert fish_completion().contains('-a devbox ')

	for topic in ['devbox', 'devbox doctor', 'devbox list', 'devbox status', 'devbox create',
		'devbox enter', 'devbox remove'] {
		h := command_help(topic)
		assert h.contains('Examples:'), '${topic} help missing Examples:'
	}

	assert dispatch(['horneroctl', 'devbox', '--help']) == 0
	assert dispatch(['horneroctl', 'devbox', 'doctor', '--help']) == 0
	assert dispatch(['horneroctl', 'devbox', 'list', '--help']) == 0
	assert dispatch(['horneroctl', 'devbox', 'status', '--help']) == 0
	assert dispatch(['horneroctl', 'devbox', 'create', '--help']) == 0
	assert dispatch(['horneroctl', 'devbox', 'enter', '--help']) == 0
	assert dispatch(['horneroctl', 'devbox', 'remove', '--help']) == 0
	assert dispatch(['horneroctl', 'help', 'devbox']) == 0
}

fn test_devbox_usage_errors_exit_two() {
	assert dispatch(['horneroctl', 'devbox']) == 2
	assert dispatch(['horneroctl', 'devbox', 'bogus']) == 2
	assert dispatch(['horneroctl', 'devbox', 'doctor', '--bogus']) == 2
	assert dispatch(['horneroctl', 'devbox', 'list', 'extra']) == 2
	assert dispatch(['horneroctl', 'devbox', 'status']) == 2
	assert dispatch(['horneroctl', 'devbox', 'status', 'box1', 'extra']) == 2
	assert dispatch(['horneroctl', 'devbox', 'create', 'box1']) == 2
	assert dispatch(['horneroctl', 'devbox', 'create', '--image', 'archlinux:latest']) == 2
	assert dispatch(['horneroctl', 'devbox', 'create', 'box1', '--image', 'archlinux:latest', '--bogus']) == 2
	assert dispatch(['horneroctl', 'devbox', 'enter']) == 2
	assert dispatch(['horneroctl', 'devbox', 'enter', 'box1', '--yes']) == 2
	assert dispatch(['horneroctl', 'devbox', 'remove']) == 2
	assert dispatch(['horneroctl', 'devbox', 'remove', 'box1', '--bogus']) == 2
}

fn test_devbox_dispatch_reads_dry_runs_and_guards() {
	root := setup_devbox_dispatch_env('all')
	defer {
		teardown_devbox_dispatch_env(root)
	}
	ws := os.join_path(root, 'ws')

	assert dispatch(['horneroctl', '--json', 'devbox', 'doctor']) == 0
	assert dispatch(['horneroctl', '--json', 'devbox', 'list']) == 0
	assert dispatch(['horneroctl', '--json', 'devbox', 'status', 'box1']) == 0
	assert dispatch(['horneroctl', '--quiet', 'devbox', 'status', 'unlabeled']) == 1

	// Create defaults to dry-run without --yes, executes with --yes.
	assert dispatch(['horneroctl', '--json', 'devbox', 'create', 'box1', '--image', 'archlinux:latest',
		'--workspace', ws]) == 0
	assert dispatch(['horneroctl', '--json', 'devbox', 'create', 'box1', '--image', 'archlinux:latest',
		'--workspace', ws, '--init-packages', 'git,neovim', '--yes']) == 0

	// Forbidden privilege / docker.sock rejections exit 1 cleanly.
	assert dispatch(['horneroctl', '--quiet', 'devbox', 'create', 'box1', '--image', 'archlinux:latest',
		'--workspace', ws, '--privileged']) == 1
	assert dispatch(['horneroctl', '--quiet', 'devbox', 'create', 'box1', '--image', 'archlinux:latest',
		'-v', '/var/run/docker.sock:/var/run/docker.sock']) == 1
	assert dispatch(['horneroctl', '--quiet', 'devbox', 'create', 'bad/name', '--image',
		'archlinux:latest', '--dry-run']) == 1

	// Enter dry-run & attached.
	assert dispatch(['horneroctl', '--json', 'devbox', 'enter', 'box1', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--json', 'devbox', 'enter', 'box1']) == 0
	assert dispatch(['horneroctl', '--quiet', 'devbox', 'enter', 'unlabeled']) == 1

	// Remove defaults to dry-run, refuses unlabeled on --yes, removes labeled on --yes.
	assert dispatch(['horneroctl', '--json', 'devbox', 'remove', 'unlabeled']) == 0
	assert dispatch(['horneroctl', '--quiet', 'devbox', 'remove', 'unlabeled', '--yes']) == 1
	assert dispatch(['horneroctl', '--json', 'devbox', 'remove', 'box1', '--yes']) == 0
}
