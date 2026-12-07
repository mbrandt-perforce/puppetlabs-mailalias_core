# Issue #53: Postfix acceptance matrix

Source: `provision.yaml`, using its `puppet8` and `puppet9` groups with exact
agents **8.22.3** and **9.1.4** respectively. The `default` group repeats Debian
12 and does not add another pair. All **33 platform/agent pairs** were attempted
serially with `MAILALIAS_POSTFIX_ACCEPTANCE=1`.

## Outcome

**32 passed; 1 blocked by a Postfix package prerequisite.**

The 32 successful pairs each passed all five acceptance examples, including the
real Postfix database refresh regression: **160 passing examples**. On RHEL 7,
the four existing examples passed, but the regression could not reach its database
assertions because Postfix installation failed. This is not a verified provider
failure or a passing regression; RHEL 7 database refresh remains unverified.

| Docker image | Puppet 8.22.3 | Puppet 9.1.4 |
|---|---|---|
| `litmusimage/debian:12` | Passed | — |
| `litmusimage/debian:13` | Passed | Passed |
| `litmusimage/ubuntu:18.04` | Passed | — |
| `litmusimage/ubuntu:20.04` | Passed | — |
| `litmusimage/ubuntu:22.04` | Passed | Passed |
| `litmusimage/ubuntu:24.04` | Passed on retry | Passed |
| `litmusimage/ubuntu:26.04` | — | Passed |
| `litmusimage/redhat:7` | Blocked: Postfix unavailable | — |
| `litmusimage/redhat:8` | Passed | Passed |
| `litmusimage/redhat:9` | Passed | Passed |
| `litmusimage/almalinux:8` | Passed | Passed |
| `litmusimage/almalinux:9` | Passed | Passed |
| `litmusimage/rockylinux:8` | Passed | Passed |
| `litmusimage/rockylinux:9` | Passed | Passed |
| `litmusimage/oraclelinux:7` | Passed | — |
| `litmusimage/oraclelinux:8` | Passed | Passed |
| `litmusimage/scientificlinux:7` | Passed | — |
| `litmusimage/amazonlinux:2` | Passed | — |
| `litmusimage/amazonlinux:2023` | Passed | Passed |
| `litmusimage/fedora:36` | Passed | — |
| `litmusimage/sles:15` | Passed | Passed |

## Qualifications

- Ubuntu 24.04 / Puppet 8 initially failed provisioning with `Unknown error
  executing apt-key` against the security repository. An unchanged retry passed;
  signature verification was not bypassed.
- RHEL 7's `yum install -y postfix` reported `No package postfix available` and
  that the system was not receiving updates without a subscription. No alternate
  distribution repositories or unsigned packages were introduced. The raw runner
  marks this as an acceptance failure because it occurs in the spec's setup hook;
  inspection establishes it as a package prerequisite blocker, not a failed
  database assertion.
- The existing container-only SSH PAM/PATH workaround was enabled for RHEL-family
  images. No agent versions were substituted.
- The regression now supports apt, dnf, yum, and zypper. It uses Postfix's configured
  `default_database_type` for its isolated database, rather than assuming `hash`.
- All containers were removed after each attempt, including the retry.
- This tests Postfix with custom target paths. It does not provide real-tool
  acceptance coverage for the `newaliases` fallback or default `/etc/aliases`.

## Re-run

```sh
MAILALIAS_POSTFIX_ACCEPTANCE=1 python3 scripts/acceptance_matrix.py \
  provision.yaml --container-ssh-workaround \
  --results /tmp/mailalias-issue-53-all-platforms
```

The runner reads image lists directly from the YAML using PDK's Ruby YAML library;
its exact agent versions match the current group comments. The command returns
nonzero while any pair fails or is blocked. Add `--image` and `--puppet` to retry
one pair, and use a separate results directory to preserve the original evidence.

Local execution evidence:

- `/tmp/mailalias-issue-53-all-platforms/`: original 33-pair results and logs.
- `/tmp/mailalias-issue-53-all-platforms-retry-ubuntu/`: successful Ubuntu retry.

These local artifacts are not committed fixtures.
