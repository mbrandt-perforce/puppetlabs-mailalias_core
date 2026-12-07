# mailalias

[![Modules Status](https://github.com/puppetlabs/puppetlabs-mailalias_core/workflows/%5BDaily%5D%20Unit%20Tests%20with%20nightly%20Puppet%20gem/badge.svg?branch=main)](https://github.com/puppetlabs/puppetlabs-mailalias_core/actions)
[![Modules Status](https://github.com/puppetlabs/puppetlabs-mailalias_core/workflows/Static%20Code%20Analysis/badge.svg?branch=main)](https://github.com/puppetlabs/puppetlabs-mailalias_core/actions) 
[![Modules Status](https://github.com/puppetlabs/puppetlabs-mailalias_core/workflows/Unit%20Tests%20with%20nightly%20Puppet%20gem/badge.svg?branch=main)](https://github.com/puppetlabs/puppetlabs-mailalias_core/actions) 
[![Modules Status](https://github.com/puppetlabs/puppetlabs-mailalias_core/workflows/Unit%20Tests%20with%20released%20Puppet%20gem/badge.svg?branch=main)](https://github.com/puppetlabs/puppetlabs-mailalias_core/actions)

> This module is maintained by Puppet, but we have no plans for future feature development. We will keep it working with current versions of Puppet, but new feature development will come from community contributions. It does not qualify for Puppet Support plans.
>
> [tier:maintenance-mode]


#### Table of Contents

1. [Description](#description)
2. [Usage - Configuration options and additional functionality](#usage)
3. [Reference - An under-the-hood peek at what the module is doing and how](#reference)
4. [Limitations - OS compatibility, etc.](#limitations)
5. [Development - Guide for contributing to the module](#development)

<a id="description"></a>
## Description

The mailalias module is used to manage entries in the local alias database.

### Beginning with mailalias
To manage a mail alias, add the mailalias type to a class:
```puppet
mailalias { 'ftp':
  ensure    => present,
  recipient => 'root',
}
```
This example will redirect mail for the ftp account to root's mailbox.

<a id="usage"></a>
## Usage
The mailalias module is used to manage entries in `/etc/aliases`, which creates an email alias in the local alias database.

For details on usage, please see REFERENCE.md for the reference documentation.

#### file
A file containing the alias’s contents. The file and the recipient entries are mutually exclusive.
```puppet
mailalias { 'usenet':
  ensure => present,
  file   => '/tmp/foo/usenet-alias',
}
```
This will result in an entry such as `usenet: :include: /tmp/foo/usenet-alias`

#### recipient
Where email should be sent. Multiple values should be specified as an array. The file and the recipient entries are mutually exclusive.
```puppet
mailalias { 'ftp':
  ensure    => present,
  recipient => 'root',
}
```
This will result in an entry such as  `ftp: root`

#### target
The file in which to store the aliases. Only used by those providers that write to disk.
```puppet
mailalias { 'ftp':
  ensure    => present,
  recipient => 'root',
  target    => `/etc/mail/aliases`
}
```
This will ensure the entry exists in the file specified, such as:
```sh-session
$ cat /etc/mail/aliases
ftp: root
```

### Rebuilding the aliases database

After writing a changed aliases source, the `aliases` provider runs `postalias`
with that target path when available. If `postalias` is unavailable, it falls back
to `newaliases` only for `/etc/aliases`. Rebuilds occur once per changed target;
unchanged runs do not rebuild databases.

Install the appropriate mail tools before managing aliases. If no suitable command
is available, Puppet writes the source and warns that it cannot rebuild the database.
Custom targets require `postalias` for automatic rebuilding. A rebuild command
failure fails the resource update; the source has already been written, so repair
the database manually after resolving the command failure. This behavior does not
repair databases that were already stale when the source needs no changes.

<a id="reference"></a>
## Reference

This module is documented using Puppet Strings.

For a quick primer on how Strings works, please see [this blog post](https://puppet.com/blog/using-puppet-strings-generate-great-documentation-puppet-modules) or the [README.md](https://github.com/puppetlabs/puppet-strings/blob/master/README.md) for Puppet Strings.

To generate documentation locally, run
```
bundle install
bundle exec puppet strings generate ./lib/**/*.rb
```
This command will create a browsable `\_index.html` file in the `doc` directory. The references available here are all generated from YARD-style comments embedded in the code base. When any development happens on this module, the impacted documentation should also be updated.

<a id="limitations"></a>
## Limitations

This module is only supported on platforms that have `sendmail` available.

<a id="development"></a>
## Development

Puppet Labs modules on the Puppet Forge are open projects, and community contributions are essential for keeping them great. We can't access the huge number of platforms and myriad of hardware, software, and deployment configurations that Puppet is intended to serve.

We want to keep it as easy as possible to contribute changes so that our modules work in your environment. There are a few guidelines that we need contributors to follow so that we can have a chance of keeping on top of things.

For more information, see our [module contribution guide.](https://docs.puppetlabs.com/forge/contributing.html)

### Local validation

This module uses PDK 4.0.1 and its matching templates:

```sh
pdk update --template-ref 4.0.1
pdk validate
pdk test unit
```

### Litmus acceptance tests

See [prototype verification results](docs/acceptance-results.md) for the recorded
platform matrix and remaining infrastructure blockers.

Acceptance tests cover creating, modifying, querying, and deleting aliases, including
idempotence. They use an isolated file in `/tmp`, not the system aliases database.
An opt-in [Postfix regression for issue #53](docs/issue-53-reproduction.md) checks
compiled database freshness using real Postfix tools. It should only be enabled
on a disposable target. See the [Postfix platform results](docs/issue-53-platform-results.md)
for verification across `provision.yaml`.
Docker and access to the requested Puppet Core agent packages are required. Export
`PUPPET_FORGE_TOKEN` through your environment; never put credentials in configuration
files or command-line arguments.

Prepare fixtures, then run one OS and exact agent version:

```sh
pdk bundle exec rake spec_prep
pdk bundle exec rake 'litmus:provision[docker,litmusimage/debian:12]'
PUPPET_VERSION=8.22.3 pdk bundle exec rake 'litmus:install_agent[puppetcore8]'
pdk bundle exec rake litmus:install_module
PUPPET_VERSION=8.22.3 pdk bundle exec rake litmus:acceptance:parallel
pdk bundle exec rake litmus:tear_down
```

Always tear down the target, including after a failure. Despite the acceptance task's
name, these commands provision only one target. The tests check `PUPPET_VERSION`
against the installed agent when that environment variable is set.

For all platform/agent pairs in `provision.yaml`, including the Postfix regression:

```sh
MAILALIAS_POSTFIX_ACCEPTANCE=1 python3 scripts/acceptance_matrix.py \
  provision.yaml --container-ssh-workaround --results /tmp/mailalias-postfix-acceptance
```

The YAML groups select Puppet 8.22.3 and 9.1.4, matching their current comments.
Postfix installation supports apt, dnf, yum, and zypper; unavailable packages are
prerequisite blockers, not successful regression tests.

For the full checked platform matrix from the external document, use Python 3 and
the serial runner:

```sh
python3 scripts/acceptance_matrix.py /path/to/agent-platforms.md --list
python3 scripts/acceptance_matrix.py /path/to/agent-platforms.md --results /tmp/mailalias-acceptance --container-ssh-workaround
```

For Markdown input, the runner reads only ✅ entries and exact Puppet versions
from the document's table.
It refuses a nonempty Litmus inventory, locks against concurrent matrix runs, and
tears down each target before starting the next. Do not run other Litmus commands
against this checkout while the runner is active. Results and per-pair logs are
written to the results directory. Provisioning/package installation blockers are
reported separately from acceptance failures; any unsuccessful pair produces a
nonzero final exit status. Cleanup failure stops the matrix immediately. Each stage
has a 600-second timeout, adjustable with `--stage-timeout`.

The optional `--container-ssh-workaround` disables PAM for SSH only inside newly
created RHEL-family test containers. This works around image PAM authentication
failures in Docker, extending the provision module's existing EL7 workaround.
It also exposes the installed Puppet executable through `/usr/local/bin` inside
those containers, since disabling PAM bypasses `/etc/environment` on some images.
It does not alter host SSH settings or the module under test. Results record when
this workaround was used. Omit the option to test unmodified image SSH behavior.
