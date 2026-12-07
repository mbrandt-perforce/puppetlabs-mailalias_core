# frozen_string_literal: true

require 'spec_helper_acceptance'

describe 'mailalias Postfix database refresh (issue #53)' do
  let(:directory) { run_shell('mktemp -d /tmp/mailalias-postfix-XXXXXX').stdout.strip }
  let(:target) { "#{directory}/aliases" }
  let(:database_type) { run_shell('postconf -h default_database_type').stdout.strip }
  let(:database) { "#{database_type}:#{target}" }

  before(:all) do
    skip 'Set MAILALIAS_POSTFIX_ACCEPTANCE=1 on a disposable target to run this regression' unless ENV['MAILALIAS_POSTFIX_ACCEPTANCE'] == '1'

    run_shell(<<~SHELL)
      if command -v apt-get >/dev/null 2>&1; then
        apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y postfix
      elif command -v dnf >/dev/null 2>&1; then
        dnf install -y postfix
      elif command -v yum >/dev/null 2>&1; then
        yum install -y postfix
      elif command -v zypper >/dev/null 2>&1; then
        zypper --non-interactive install postfix
      else
        echo 'No supported package manager for installing Postfix' >&2
        exit 1
      fi
    SHELL
  end

  before(:each) do
    if ENV['PUPPET_VERSION']
      version = run_shell('puppet --version').stdout.strip
      raise "Expected Puppet #{ENV.fetch('PUPPET_VERSION')}, got #{version}" unless version == ENV.fetch('PUPPET_VERSION')
    end

    run_shell("printf 'existing: root\\n' > #{target}")
    run_shell("postalias #{database}")
  end

  after(:each) do
    run_shell("rm -rf #{directory}")
  end

  # Check the baseline and source as well as the database to exclude setup failures.
  it 'refreshes the compiled database after modifying an alias' do # rubocop:disable RSpec/MultipleExpectations
    expect(run_shell("postalias -q existing #{database}").stdout.strip).to eq('root')

    manifest = "mailalias { 'existing': ensure => present, recipient => 'nobody', target => '#{target}' }"
    apply_manifest(manifest, catch_failures: true)
    apply_manifest(manifest, catch_changes: true)

    expect(run_shell("cat #{target}").stdout).to match(%r{^existing:\s*nobody$})
    # Query the real database, not its timestamp: no explicit rebuild is performed
    # after Puppet changes the source, because that is the missing behavior.
    expect(run_shell("postalias -q existing #{database}").stdout.strip).to eq('nobody')
  end
end
