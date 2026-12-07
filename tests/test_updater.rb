# encoding: UTF-8
# v2.20 – Bộ cập nhật: sao lưu trước khi cài, khôi phục bản trước (kể cả gói 2.19.0 chính thức đi kèm).
# Chạy ngoài SketchUp với API giả lập tối thiểu; thư mục sao lưu là thư mục tạm.
require_relative 'test_helper'
require 'tmpdir'
require 'fileutils'
require 'digest'

$LOADED_FEATURES << 'sketchup.rb' unless $LOADED_FEATURES.include?('sketchup.rb')
module Sketchup
  @prefs = {}
  @installed = []
  class << self
    attr_reader :installed

    def read_default(sec, key, default = nil)
      @prefs.fetch([sec, key], default)
    end

    def write_default(sec, key, val)
      @prefs[[sec, key]] = val
    end

    def install_from_archive(path, _decompress = true)
      @installed << [path, Digest::SHA256.file(path).hexdigest]
    end

    def status_text=(_t); end
  end
end unless defined?(Sketchup) && Sketchup.respond_to?(:install_from_archive)

module UI
  @answers = []
  class << self
    attr_accessor :answers, :shown

    def messagebox(msg, _type = nil)
      (@shown ||= []) << msg
      6 # IDYES
    end

    def inputbox(_p, d, _l, _t)
      @answers.shift || d
    end
  end
end unless defined?(UI) && UI.respond_to?(:inputbox)
MB_YESNO = 4 unless defined?(MB_YESNO)
IDYES = 6 unless defined?(IDYES)

module MTDesign
  module LayoutTools
    VERSION = '2.20.0' unless const_defined?(:VERSION)
  end
end
load File.expand_path('../src/mt_layout_tools/updater.rb', __dir__)

class TestUpdater < Minitest::Test
  UP = MTDesign::LayoutTools::Updater

  def setup
    @tmp = Dir.mktmpdir('mtupd')
    @old = ENV['APPDATA']
    ENV['APPDATA'] = @tmp
  end

  def teardown
    ENV['APPDATA'] = @old
    FileUtils.rm_rf(@tmp)
  end

  def test_goi_2_19_0_chinh_thuc_di_kem
    b = UP.bundled
    assert_equal ['2.19.0'], b.map { |x| x[:version] }
    assert_equal 'b4ca2658e6c353981536b797810444ad52b4244ccaceece19f6f93bc264fa211', Digest::SHA256.file(b[0][:rbz]).hexdigest,
                 'đúng SHA-256 bản 2.19.0 đã phát hành trên main'
  end

  def test_sao_luu_truoc_khi_cai_giu_3_ban
    dst = UP.backup_current
    assert File.directory?(File.join(dst, 'mt_layout_tools'))
    assert File.exist?(File.join(dst, 'mt_layout_tools', 'updater.rb'))
    assert File.exist?(File.join(dst, 'mt_layout_tools.rb')), 'kèm file nạp'
    assert_equal '2.20.0', UP.list_backups[0][:version]
    4.times { |i| d = UP.backup_current; File.write(File.join(d, 'backup.json'), JSON.generate('version' => '2.20.0', 'time' => i + 10)) }
    UP.backup_current
    assert_operator UP.list_backups.length, :<=, UP::KEEP_BACKUPS
    assert UP.backup_root.start_with?(@tmp), 'sao lưu ngoài thư mục Plugins (SketchUp không nạp nhầm)'
  end

  def test_khoi_phuc_ve_2_19_0_qua_goi_di_kem
    UI.answers = ['2.19.0 (gói chính thức đi kèm)']
    n = Sketchup.installed.length
    UP.restore
    path, sha = Sketchup.installed[n]
    assert_match(/mt_layout_tools_2\.19\.0\.rbz\z/, path)
    assert_equal 'b4ca2658e6c353981536b797810444ad52b4244ccaceece19f6f93bc264fa211', sha
    assert_equal '2.20.0', Sketchup.read_default('MTDesign_LayoutTools', 'skip_version'), 'không tự nhắc lại bản vừa gỡ'
    assert_equal '2.20.0', UP.list_backups[0][:version], 'bản đang dùng được sao lưu trước khi khôi phục'
    assert File.exist?(UP.bundled[0][:rbz]), 'gói đi kèm không bị xoá'
  end

  def test_khong_con_kenh_thu_nghiem
    src = File.read(File.expand_path('../src/mt_layout_tools/updater.rb', __dir__), encoding: 'UTF-8')
    refute_match(/beta|channel/i, src)
    assert_match(/BRANCH\s+= 'main'/, src)
  end
end
