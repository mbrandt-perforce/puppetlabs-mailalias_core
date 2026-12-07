# frozen_string_literal: true

require 'spec_helper'

require 'puppet/type/mailalias'
require 'puppet/provider/mailalias/aliases'

describe Puppet::Type.type(:mailalias).provider(:aliases) do
  let(:target) { '/tmp/mailalias test;aliases' }
  let(:file) { instance_double(Puppet::Util::FileType.filetype(:flat)) }

  before(:each) do
    described_class.clear
    allow(described_class).to receive_messages(target_object: file, to_file: 'aliases contents')
    allow(file).to receive(:write)
    allow(described_class).to receive(:command).with(:postalias).and_return(nil)
    allow(described_class).to receive(:command).with(:newaliases).and_return(nil)
    allow(Puppet).to receive(:warning)
  end

  after(:each) do
    described_class.clear
  end

  describe '.flush_target' do
    it 'writes the source before rebuilding the exact target with postalias' do
      allow(described_class).to receive(:command).with(:postalias).and_return('/usr/sbin/postalias')
      expect(file).to receive(:write).with('aliases contents').ordered
      expect(described_class).to receive(:postalias).with(target).ordered
      described_class.flush_target(target)
    end

    it 'prefers postalias over newaliases for the system target' do
      allow(described_class).to receive(:command).with(:postalias).and_return('/usr/sbin/postalias')
      allow(described_class).to receive(:command).with(:newaliases).and_return('/usr/sbin/newaliases')
      expect(described_class).to receive(:postalias).with('/etc/aliases')
      expect(described_class).not_to receive(:newaliases)
      described_class.flush_target('/etc/aliases')
    end

    it 'falls back to newaliases for the system target' do
      allow(described_class).to receive(:command).with(:newaliases).and_return('/usr/bin/newaliases')
      expect(described_class).to receive(:newaliases).with(no_args)
      described_class.flush_target('/etc/aliases')
    end

    it 'does not run newaliases for a custom target' do
      allow(described_class).to receive(:command).with(:newaliases).and_return('/usr/bin/newaliases')
      expect(described_class).not_to receive(:newaliases)
      expect(Puppet).to receive(:warning).with(%r{Cannot rebuild mail aliases database})
      described_class.flush_target(target)
    end

    it 'warns but still writes the source when no rebuild tool is available' do
      expect(file).to receive(:write).with('aliases contents')
      expect(Puppet).to receive(:warning).with(%r{Cannot rebuild mail aliases database for /etc/aliases})
      described_class.flush_target('/etc/aliases')
    end

    it 'does not rebuild when writing the source fails' do
      allow(described_class).to receive(:command).with(:postalias).and_return('/usr/sbin/postalias')
      allow(file).to receive(:write).and_raise(Puppet::Error, 'write failed')
      expect(described_class).not_to receive(:postalias)
      expect { described_class.flush_target(target) }.to raise_error(Puppet::Error, 'write failed')
    end

    it 'propagates a postalias failure rather than falling back' do
      allow(described_class).to receive(:command).with(:postalias).and_return('/usr/sbin/postalias')
      allow(described_class).to receive(:postalias).with(target).and_raise(Puppet::ExecutionFailure, 'rebuild failed')
      expect(described_class).not_to receive(:newaliases)
      expect { described_class.flush_target(target) }.to raise_error(Puppet::ExecutionFailure, 'rebuild failed')
    end

    it 'propagates a newaliases failure' do
      allow(described_class).to receive(:command).with(:newaliases).and_return('/usr/bin/newaliases')
      allow(described_class).to receive(:newaliases).and_raise(Puppet::ExecutionFailure, 'rebuild failed')
      expect { described_class.flush_target('/etc/aliases') }.to raise_error(Puppet::ExecutionFailure, 'rebuild failed')
    end
  end

  describe '.flush' do
    let(:record) { { on_disk: true, target: target } }

    before(:each) do
      allow(described_class).to receive(:command).with(:postalias).and_return('/usr/sbin/postalias')
    end

    it 'does not rebuild an unchanged target' do
      expect(described_class).not_to receive(:postalias)
      described_class.flush(record)
    end

    it 'rebuilds each changed target once even with multiple resource flushes' do
      other_target = '/tmp/mailalias-other'
      described_class.modified(target)
      described_class.modified(target)
      described_class.modified(other_target)
      expect(described_class).to receive(:postalias).with(target).once
      expect(described_class).to receive(:postalias).with(other_target).once
      described_class.flush(record)
      described_class.flush(record)
    end
  end
end
