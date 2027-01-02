require 'rspec'
require 'tmpdir'
require 'fileutils'
require 'taglib'
require_relative 'import_music'

RSpec.describe ImportMusic do
  subject(:importer) { described_class.new }

  describe '#disc_number' do
    it 'reads trailing CD numbers in common filename formats' do
      ['CD2', 'CD 02', 'cd-2', 'CD_2', '(CD2)', '[CD2]', '_CD2'].each do |suffix|
        expect(importer.disc_number("Artist - Album #{suffix}")).to eq(2)
      end
      expect(importer.disc_number('Artist - Album CD12')).to eq(12)
    end

    it 'leaves albums without a trailing CD number alone' do
      ['Artist - Album', 'Artist - CD2 Album', 'Artist - Album 2026'].each do |name|
        expect(importer.disc_number(name)).to be_nil
      end
    end

    it 'rejects disc zero rather than importing misleading metadata' do
      expect { importer.disc_number('Artist - Album CD0') }.to raise_error(/Invalid CD number/)
    end
  end

  describe '#add_disc_number' do
    around do |example|
      Dir.mktmpdir('import_music') do |dir|
        @temp_dir = dir
        example.run
      end
    end

    def create_mp3(path)
      FileUtils.mkdir_p(File.dirname(path))
      # Two MPEG-1 Layer III frames provide a small, local tagging fixture.
      File.binwrite(path, ("\xff\xfb\x90\x00".b + ("\x00".b * 413)) * 2)
      TagLib::MPEG::File.open(path) do |file|
        tag = file.id3v2_tag(true)
        tag.artist = 'Artist'
        tag.album = 'Album'
        tag.title = 'Song'
        tag.track = 1
        frame = TagLib::ID3v2::TextIdentificationFrame.new('TPOS', TagLib::String::UTF8)
        frame.text = '9'
        tag.add_frame(frame)
        raise 'Failed to create fixture tags' unless file.save
      end
    end

    it 'sets distinct discs across archives, including nested MP3s, preserving song tags' do
      [1, 2].each do |number|
        suffix = number == 1 ? 'CD1' : '[CD2]'
        dir = "#{@temp_dir}/Artist - Album #{suffix}"
        path = "#{dir}/nested/01 Song.MP3"
        create_mp3(path)

        importer.add_disc_number(dir)

        TagLib::MPEG::File.open(path) do |file|
          tag = file.id3v2_tag
          expect(tag.frame_list('TPOS').map(&:to_string)).to eq([number.to_s])
          expect([tag.artist, tag.album, tag.title, tag.track]).to eq(['Artist', 'Album', 'Song', 1])
        end
      end
    end

    it 'does not rewrite tags for an archive without a CD suffix' do
      dir = "#{@temp_dir}/Artist - Album"
      path = "#{dir}/01 Song.mp3"
      create_mp3(path)
      original = File.binread(path)

      importer.add_disc_number(dir)

      expect(File.binread(path)).to eq(original)
    end

    it 'stops if the updated tags cannot be saved' do
      dir = "#{@temp_dir}/Artist - Album CD2"
      path = "#{dir}/01 Song.mp3"
      create_mp3(path)
      allow_any_instance_of(TagLib::MPEG::File).to receive(:save).and_return(false)

      expect { importer.add_disc_number(dir) }.to raise_error(/Failed to save disc number/)
    end
  end
end
