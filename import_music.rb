#!/usr/bin/env ruby

#
# File: import_music.rb
# Author: eweb
# Copyright eweb, 2018-2026
# Contents:
#
# Date:          Author:  Comments:
#  2nd Apr 2018  eweb     #0008 adding music
# 19th Jul 2018  eweb     #0008 iTunes on Transcend drive
#  2nd Sep 2018  eweb     #0008 sleep between moves
#  1st Feb 2019  eweb     #0008 iTunes not on Transcend
#  7th Nov 2019  eweb     #0008 use unzip
# 23rd Jul 2020  eweb     #0008 Music has moved
#  5th Sep 2020  eweb     #0008 output music items
#  5th Sep 2020  eweb     #0007 turned onto a class
#  8th Dec 2020  eweb     #0008 typo
#  4th Feb 2023  eweb     #0008 brew unzip to correctly handle characters
# 17th Apr 2023  eweb     #0007 rubocop
# 17th Jan 2026  eweb     #0008 get lyrics
#  4th Dec 2026  eweb     #0008 set disc tags from trailing ZIP CD numbers
#

class ImportMusic
  def itunes_dir
    @itunes_dir ||= determine_itunes_dir
  end

  def determine_itunes_dir
    dir = '/Volumes/Transcend/Music/iTunes'
    return dir if Dir.exist?(dir)

    "#{Dir.home}/Music/iTunes"
  end

  def own_dir
    "#{Dir.home}/Music/Own"
  end

  def downloads
    "#{Dir.home}/Downloads"
  end

  def auto_add_dir
    "#{itunes_dir}/iTunes Media/Automatically Add to Music.localized/"
  end

  def shell(cmd)
    puts cmd
    system(cmd)
  end

  def import
    Dir.mkdir("#{own_dir}/temp") unless Dir.exist?("#{own_dir}/temp")
    Dir.chdir("#{own_dir}/temp") do
      zips = Dir["#{downloads}/*\\ -\\ *.zip"]
      return puts 'no music zips found' if zips.empty?

      puts zips
      shell("mv #{downloads}/*\\ -\\ *.zip .")
      Dir['*.zip'].map do |z|
        b = File.basename(z, '.zip')
        raise "Failed to extract #{z}" unless shell("#{unzip} \"#{z}\" -d \"#{b}\"")

        add_disc_number(b)
        add_accounts_data(z, b)
      end
      shell('mv *.zip ..')
      shell('get_lyrics .')
      Dir['*'].each do |f|
        shell("mv \"#{f}\" \"#{auto_add_dir}\"")
        sleep(5)
      end
    end

    output_accounts_data
  end

  def unzip
    "#{`brew --prefix unzip`.chomp}/bin/unzip"
  end

  # For example, "Artist - Album CD2.zip" supplies disc 2, not track 2.
  def disc_number(dir)
    match = File.basename(dir).match(/(?:\b|_)CD[\s_-]*(\d+)\s*[\])]?\z/i)
    return unless match

    number = match[1].to_i
    raise "Invalid CD number in #{dir}" if number == 0

    number
  end

  def add_disc_number(dir)
    number = disc_number(dir)
    return unless number

    require 'taglib'

    Dir.glob('**/*.[mM][pP]3', base: dir).each do |relative_path|
      path = File.join(dir, relative_path)
      puts "Setting disc #{number}: #{path}"
      TagLib::MPEG::File.open(path) do |file|
        tag = file.id3v2_tag(true)
        tag.remove_frames('TPOS')
        frame = TagLib::ID3v2::TextIdentificationFrame.new('TPOS', TagLib::String::UTF8)
        frame.text = number.to_s
        tag.add_frame(frame)
        raise "Failed to save disc number: #{path}" unless file.save
      end
    end
  end

  def output_accounts_data
    return unless accounts_data.size > 1

    puts accounts_data
  end

  def accounts_data
    @accounts_data ||= ['I 6']
  end

  def add_accounts_data(z, dir)
    b = File.basename(z)
    return unless b =~ /(.+) - (.+).zip/

    accounts_data << music_item($1, $2, dir)
  end

  def music_item(artist, album, dir)
    c = song_count(dir)
    amount = if c == 0
               '0.00~'
             else
               format('%0.02f=', 0.08 * c)
             end
    %(M "#{album}" "#{artist}" "mp3va" "" #{date} 0000-00-00 0000-00-00 0000-00-00 "MP3" "Downloaded" #{amount} "mp3va")
  end

  def date
    Time.now.strftime('%Y-%m-%d')
  end

  def song_count(dir)
    glob = Dir["#{dir}/*.mp3"]
    # puts "#{dir}: #{glob.size}"
    # puts glob
    glob.size
  end
end

if $PROGRAM_NAME == __FILE__
  ImportMusic.new.import
end
