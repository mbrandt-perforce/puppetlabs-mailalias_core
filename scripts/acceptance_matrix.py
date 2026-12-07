#!/usr/bin/env python3
"""Run platform/agent pairs from provision.yaml or agent-platforms.md serially."""

import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
INVENTORY = ROOT / 'spec/fixtures/litmus_inventory.yaml'


def matrix(document):
    if document.suffix in ('.yaml', '.yml'):
        # Use the existing PDK Ruby/YAML dependency instead of requiring PyYAML.
        script = '''
require 'yaml'
require 'json'
config = YAML.safe_load_file(ARGV.fetch(0))
versions = { 'puppet8' => '8.22.3', 'puppet9' => '9.1.4' }
pairs = versions.flat_map do |group, version|
  config.fetch(group).fetch('images').map { |image| { image: image, puppet: version } }
end
puts JSON.generate(pairs.uniq)
'''
        return json.loads(subprocess.check_output(
            ['pdk', 'bundle', 'exec', 'ruby', '-e', script, str(document.resolve())],
            text=True, cwd=ROOT))

    text = document.read_text()
    header = next(line for line in text.splitlines() if line.startswith('| Operating system |'))
    versions = re.findall(r'\*\*(\d+\.\d+\.\d+)\*\*', header)
    if len(versions) != 2:
        raise ValueError('Expected two exact Puppet versions in the table header')
    pairs = []
    for line in text.splitlines():
        if not line.startswith('|') or '`litmusimage/' not in line:
            continue
        cells = [cell.strip() for cell in line.strip('|').split('|')]
        repository = cells[3].strip('`')
        for version, cell in zip(versions, cells[1:3]):
            for release in re.findall(r'✅\s*([\d.]+)', cell):
                pairs.append({'image': f'{repository}:{release}', 'puppet': version})
    if not pairs:
        raise ValueError('No checked platform/agent pairs found')
    return pairs


def inventory_empty():
    if not INVENTORY.exists():
        return True
    # Litmus writes empty target lists inline; refuse unknown/nonempty inventories.
    text = INVENTORY.read_text()
    targets = re.findall(r'^\s*targets:(.*)$', text, re.MULTILINE)
    return bool(targets) and all(value.strip() == '[]' for value in targets)


def containers(image=None):
    command = ['docker', 'ps', '-aq', '--no-trunc']
    if image:
        command.extend(['--filter', f'ancestor={image}'])
    return set(subprocess.check_output(command, text=True).split())


def configure_container_ssh(container, log):
    # Match the provision module's EL7 PAM workaround for newer EL containers.
    command = """{ test -f /etc/redhat-release || test -f /etc/system-release; } && test -f /run/sshd.pid || exit 0
sed -i 's/^UsePAM .*/UsePAM no/' /etc/ssh/sshd_config
if test -d /etc/ssh/sshd_config.d; then
  printf 'UsePAM no\\n' > /etc/ssh/sshd_config.d/00-litmus.conf
fi
# With PAM disabled, /etc/environment is not read for non-login SSH commands.
mkdir -p /usr/local/bin
ln -sf /opt/puppetlabs/bin/puppet /usr/local/bin/puppet
kill -HUP $(cat /run/sshd.pid)
"""
    return subprocess.run(['docker', 'exec', container, 'sh', '-c', command],
                          stdout=log, stderr=subprocess.STDOUT).returncode


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('platforms', type=Path)
    parser.add_argument('--results', type=Path, default=Path('/tmp/mailalias-acceptance'))
    parser.add_argument('--list', action='store_true', help='Print matrix without provisioning')
    parser.add_argument('--image', help='Run only this exact image from the matrix')
    parser.add_argument('--puppet', help='Run only this exact agent version from the matrix')
    parser.add_argument('--limit', type=int, help='Run only the first N pairs for a smoke test')
    parser.add_argument('--stage-timeout', type=int, default=600, help='Seconds allowed per Litmus stage (default: 600)')
    parser.add_argument('--container-ssh-workaround', action='store_true',
                        help='Disable SSH PAM in disposable RHEL-family containers')
    args = parser.parse_args()
    pairs = [pair for pair in matrix(args.platforms)
             if (not args.image or pair['image'] == args.image)
             and (not args.puppet or pair['puppet'] == args.puppet)]
    if not pairs:
        parser.error('No platform/agent pairs match the filters')
    if args.limit:
        pairs = pairs[:args.limit]
    if args.list:
        print(json.dumps(pairs, indent=2))
        return 0

    os.chdir(ROOT)
    args.results.mkdir(parents=True, exist_ok=True)
    with (ROOT / 'spec/fixtures/modules/.acceptance-matrix.lock').open('w') as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if not inventory_empty():
            raise RuntimeError('Refusing to use a nonempty or unknown Litmus inventory')
        results = []
        for index, pair in enumerate(pairs, 1):
            label = f"{pair['image'].replace('/', '-').replace(':', '-')}-puppet-{pair['puppet']}"
            env = dict(os.environ, PUPPET_VERSION=pair['puppet'])
            result = dict(pair, status='blocked', stage='provision')
            print(f'[{index}/{len(pairs)}] {label}', flush=True)
            previous_containers = containers()
            with (args.results / f'{label}.log').open('w') as log:
                def rake(task):
                    log.write(f'\n=== {task} ===\n')
                    log.flush()
                    process = subprocess.Popen(['pdk', 'bundle', 'exec', 'rake', task],
                                               env=env, stdout=log, stderr=subprocess.STDOUT,
                                               start_new_session=True)
                    try:
                        deadline = time.monotonic() + args.stage_timeout
                        configured = set()
                        while process.poll() is None:
                            if args.container_ssh_workaround and task.startswith('litmus:provision['):
                                for container in containers(pair['image']) - previous_containers - configured:
                                    # Retry until provisioning has started sshd.
                                    ready = subprocess.run(['docker', 'exec', container, 'sh', '-c', '{ test -f /etc/redhat-release || test -f /etc/system-release; } && test -f /run/sshd.pid'],
                                                           stdout=log, stderr=subprocess.STDOUT).returncode == 0
                                    if ready and configure_container_ssh(container, log) == 0:
                                        configured.add(container)
                                        result['container_ssh_workaround'] = True
                            if time.monotonic() >= deadline:
                                raise subprocess.TimeoutExpired(process.args, args.stage_timeout)
                            time.sleep(2)
                        return process.returncode
                    except subprocess.TimeoutExpired:
                        log.write(f'\nStage timed out after {args.stage_timeout} seconds\n')
                        os.killpg(process.pid, signal.SIGTERM)
                        try:
                            process.wait(timeout=10)
                        except subprocess.TimeoutExpired:
                            os.killpg(process.pid, signal.SIGKILL)
                            process.wait()
                        return 124

                try:
                    stages = [
                        ('provision', f"litmus:provision[docker,{pair['image']}]"),
                        ('install_agent', f"litmus:install_agent[puppetcore{pair['puppet'].split('.')[0]}]"),
                        ('install_module', 'litmus:install_module'),
                        # This task sees exactly ONE target, never a multi-OS inventory.
                        ('acceptance', 'litmus:acceptance:parallel'),
                    ]
                    for stage, task in stages:
                        result['stage'] = stage
                        code = rake(task)
                        if code:
                            result['exit_code'] = code
                            result['status'] = 'failed' if stage == 'acceptance' else 'blocked'
                            break
                    else:
                        result['status'] = 'passed'
                finally:
                    cleanup = rake('litmus:tear_down')
                    # Provisioning can fail before Litmus records its new container.
                    # Remove only containers of this image created during this pair.
                    for container in containers(pair['image']) - previous_containers:
                        code = subprocess.run(['docker', 'rm', '-f', container],
                                              stdout=log, stderr=subprocess.STDOUT).returncode
                        cleanup = cleanup or code
                    result['cleanup_exit_code'] = cleanup
                    results.append(result)
                    (args.results / 'results.json').write_text(json.dumps(results, indent=2) + '\n')
                print(f"  {result['status']} ({result['stage']})", flush=True)
                if cleanup or not inventory_empty():
                    raise RuntimeError('Cleanup failed; stopping before provisioning another target')
    return int(any(result['status'] != 'passed' for result in results))


if __name__ == '__main__':
    sys.exit(main())
