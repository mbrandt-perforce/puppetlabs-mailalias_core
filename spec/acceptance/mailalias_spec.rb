# frozen_string_literal: true

require 'spec_helper_acceptance'

describe 'mailalias' do
  let(:target) { '/tmp/mailalias-litmus-aliases' }

  before(:each) do
    if ENV['PUPPET_VERSION']
      version = run_shell('puppet --version').stdout.strip
      raise "Expected Puppet #{ENV.fetch('PUPPET_VERSION')}, got #{version}" unless version == ENV.fetch('PUPPET_VERSION')
    end
    run_shell("printf 'existing: foo,bar,baz\\n' > #{target}")
  end

  after(:each) do
    run_shell("rm -f #{target}")
  end

  it 'creates an alias idempotently' do
    apply_manifest("mailalias { 'created': ensure => present, recipient => ['foo', 'bar', 'baz'], target => '#{target}' }", catch_failures: true)
    apply_manifest("mailalias { 'created': ensure => present, recipient => ['foo', 'bar', 'baz'], target => '#{target}' }", catch_changes: true)
    expect(run_shell("cat #{target}").stdout).to match(%r{^created:\s*foo,bar,baz$})
  end

  it 'modifies an existing alias idempotently' do
    apply_manifest("mailalias { 'existing': ensure => present, recipient => ['foo', 'bar', 'baz', 'blarvitz'], target => '#{target}' }", catch_failures: true)
    apply_manifest("mailalias { 'existing': ensure => present, recipient => ['foo', 'bar', 'baz', 'blarvitz'], target => '#{target}' }", catch_changes: true)
    expect(run_shell("cat #{target}").stdout).to match(%r{^existing:\s*foo,bar,baz,blarvitz$})
  end

  it 'queries an existing alias' do
    result = run_shell("puppet resource mailalias existing target=#{target}")
    expect(result.stdout).to match(%r{ensure\s*=> 'present'})
    expect(result.stdout).to include(target)
  end

  it 'deletes an alias idempotently' do
    apply_manifest("mailalias { 'existing': ensure => absent, target => '#{target}' }", catch_failures: true)
    apply_manifest("mailalias { 'existing': ensure => absent, target => '#{target}' }", catch_changes: true)
    expect(run_shell("cat #{target}").stdout).not_to match(%r{^existing:})
  end
end
