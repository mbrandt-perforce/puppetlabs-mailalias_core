# Issue #53: stale Postfix aliases database

Issue: https://github.com/puppetlabs/puppetlabs-mailalias_core/issues/53

`spec/acceptance/postfix_database_spec.rb` covers automatic database refresh.
It failed against the original provider and passes with the fix.

The test installs real Postfix tools on a disposable target. It creates an
isolated aliases source under a unique `/tmp` directory, builds a database using
Postfix's configured `default_database_type` with `postalias`, and confirms that `existing` resolves to `root`. Puppet then
changes the recipient to `nobody`, without an explicit rebuild exec. The test
checks source-file contents and Puppet idempotence before requiring the compiled
database lookup to return `nobody`.

This reproduces the underlying stale database, not the literal syslog warning.
It does not send mail or modify `/etc/aliases`. The temporary source and database
are removed after the test.

## Run

The regression is opt-in because it installs Postfix using the target's package
manager (apt, dnf, yum, or zypper). Run it only against a disposable target;
ordinary acceptance runs leave it pending. With Docker and Puppet Core package access configured:

```sh
pdk bundle exec rake spec_prep
pdk bundle exec rake 'litmus:provision[docker,litmusimage/debian:12]'
PUPPET_VERSION=8.22.3 pdk bundle exec rake 'litmus:install_agent[puppetcore8]'
pdk bundle exec rake litmus:install_module
MAILALIAS_POSTFIX_ACCEPTANCE=1 PUPPET_VERSION=8.22.3 \
  pdk bundle exec rake litmus:acceptance:parallel
pdk bundle exec rake litmus:tear_down
```

Always run teardown, including when acceptance returns nonzero.

Alternatively, the existing serial matrix runner performs cleanup automatically:

```sh
MAILALIAS_POSTFIX_ACCEPTANCE=1 python3 scripts/acceptance_matrix.py \
  /home/ubuntu/workspace/agent-tests/puppet/agent-platforms.md \
  --image litmusimage/debian:12 --puppet 8.22.3 \
  --results /tmp/mailalias-issue-53
```

## Before the fix

On Debian 12 with exact Puppet agent **8.22.3**:

- Four existing acceptance examples passed.
- The new regression failed at the final database lookup:

  ```text
  expected: "nobody"
       got: "root"
  ```

- Baseline database lookup, modified source assertion, and idempotence check passed.
- Acceptance returned nonzero as expected; container teardown succeeded.

The result was reproduced twice. Final-version logs:
`/tmp/mailalias-issue-53-final/`. Ruby lint and `git diff --check` also passed.
These are execution evidence, not committed fixtures.

## Fix and verification

The provider overrides ParsedFile's per-target flush hook, writing the source
before rebuilding. It prefers `postalias <target>`, falls back to `newaliases`
only for `/etc/aliases`, and warns while preserving source-file management if no
suitable tool is available. Commands use Puppet's command execution helpers,
without shell interpolation. Rebuild failures propagate as errors.

On the same Debian 12 / Puppet **8.22.3** combination, all **5 acceptance examples
passed**, including the real Postfix database lookup. Container teardown succeeded.
Logs: `/tmp/mailalias-issue-53-fix/`.

`pdk test unit`: **18 examples, 0 failures**. The ten new provider tests cover
command selection, unavailable tools, write-before-rebuild ordering, command and
write failures, unchanged targets, and batching across multiple targets.
Ruby lint passed for the changed provider and test files.

The real-tool acceptance test covers an explicit isolated `target`. Subsequent
[platform verification](issue-53-platform-results.md) passed 32 of the 33 pairs
in `provision.yaml`; RHEL 7 was blocked by unavailable Postfix packages. Default
`/etc/aliases` and other mail systems have not been acceptance tested by this
reproduction; the `newaliases` fallback is unit-tested only.
Unchanged sources do not trigger a rebuild, including after a previous rebuild
failure or when a database was already stale.
