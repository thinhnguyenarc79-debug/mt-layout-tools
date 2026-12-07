require 'sketchup.rb'
require 'json'
require 'digest'
require 'tmpdir'
require 'fileutils'

module MTDesign
  module LayoutTools
    # Nút "Cập nhật": đọc version.json trên GitHub, so phiên bản, tải .rbz, kiểm SHA-256, cài đè, nạp lại code.
    module Updater
      REPO        = 'thinhnguyenarc79-debug/mt-layout-tools'.freeze
      BRANCH      = 'main'.freeze
      RAW_BASE    = "https://raw.githubusercontent.com/#{REPO}/#{BRANCH}".freeze
      API_BASE    = "https://api.github.com/repos/#{REPO}/contents".freeze
      RAW_ACCEPT  = { 'Accept' => 'application/vnd.github.raw' }.freeze
      MANIFEST    = "#{RAW_BASE}/version.json".freeze
      PREF_KEY    = 'MTDesign_LayoutTools'.freeze
      CHECK_EVERY = 24 * 60 * 60 # giây
      # v2.20: kênh THỬ NGHIỆM – nhánh riêng 'beta' trong cùng kho (cùng tên file version.json / dist/*.rbz).
      # Mặc định mọi máy ở kênh chính (main); chỉ máy bật kênh thử nghiệm mới nhận bản chưa phát hành.
      BETA_BRANCH = 'beta'.freeze
      KEEP_BACKUPS = 3

      @busy = false
      @request = nil # giữ tham chiếu để request không bị GC giữa chừng

      class << self
        def channel
          Sketchup.read_default(PREF_KEY, 'channel', 'main').to_s == 'beta' ? 'beta' : 'main'
        end

        def branch
          channel == 'beta' ? BETA_BRANCH : BRANCH
        end

        # Bật/tắt kênh thử nghiệm (hỏi xác nhận). Tắt -> lần Cập nhật sau chỉ nhận bản chính thức.
        def toggle_channel
          if channel == 'beta'
            Sketchup.write_default(PREF_KEY, 'channel', 'main')
            UI.messagebox("Đã về KÊNH CHÍNH THỨC.\nBấm Cập nhật để nhận bản chính thức mới nhất " \
                          '(nếu bản đang dùng là bản thử, có thể dùng "Khôi phục bản trước" để về bản cũ).')
          else
            msg = "Bật KÊNH THỬ NGHIỆM?\n\nNút Cập nhật sẽ nhận các bản đang thử, CHƯA phát hành chính thức.\n" \
                  'Trước mỗi lần cài, bản đang dùng được sao lưu và có thể khôi phục.'
            return unless UI.messagebox(msg, MB_YESNO) == IDYES

            Sketchup.write_default(PREF_KEY, 'channel', 'beta')
            UI.messagebox('Đã bật kênh thử nghiệm. Bấm Cập nhật để nhận bản thử mới nhất.')
          end
          panel_refresh
        end

        # ---- sao lưu / khôi phục ----
        def backup_root
          base = ENV['APPDATA'].to_s.empty? ? Dir.home : ENV['APPDATA']
          File.join(base, 'MTDesign', 'LayoutTools', 'backup')
        end

        def plugin_dir
          File.dirname(__FILE__)
        end

        def loader_file
          File.join(File.dirname(plugin_dir), 'mt_layout_tools.rb')
        end

        # Sao lưu bản đang dùng (thư mục mt_layout_tools + file nạp) trước khi cài đè. Giữ KEEP_BACKUPS bản gần nhất.
        def backup_current
          dst = File.join(backup_root, "#{VERSION}_#{Time.now.strftime('%Y%m%d-%H%M%S')}")
          FileUtils.mkdir_p(dst)
          FileUtils.cp_r(plugin_dir, dst)
          FileUtils.cp(loader_file, dst) if File.exist?(loader_file)
          File.write(File.join(dst, 'backup.json'), JSON.generate('version' => VERSION, 'time' => Time.now.to_i))
          list_backups.drop(KEEP_BACKUPS).each { |b| FileUtils.rm_rf(b[:dir]) }
          dst
        end

        def list_backups
          Dir.glob(File.join(backup_root, '*', 'backup.json')).filter_map do |f|
            info = JSON.parse(File.read(f)) rescue nil
            next unless info && File.directory?(File.join(File.dirname(f), 'mt_layout_tools'))

            { dir: File.dirname(f), version: info['version'].to_s, time: info['time'].to_i }
          end.sort_by { |b| -b[:time] }
        end

        # Khôi phục 1 bản đã sao lưu (chọn trong danh sách). Bản đang dùng cũng được sao lưu trước.
        def restore
          bs = list_backups.reject { |b| b[:version] == VERSION }
          if bs.empty?
            UI.messagebox('Chưa có bản sao lưu nào khác bản đang dùng.')
            return
          end
          labels = bs.map { |b| "#{b[:version]} (#{Time.at(b[:time]).strftime('%d/%m/%Y %H:%M')})" }
          r = UI.inputbox(['Khôi phục về bản'], [labels[0]], [labels.join('|')], 'MT Layout Tools – Khôi phục bản trước')
          return unless r

          b = bs[labels.index(r[0]) || 0]
          return unless UI.messagebox("Khôi phục về #{b[:version]}? (bản #{VERSION} đang dùng sẽ được sao lưu)", MB_YESNO) == IDYES

          backup_current
          src = File.join(b[:dir], 'mt_layout_tools')
          FileUtils.rm_rf(Dir.glob(File.join(plugin_dir, '*')))
          FileUtils.cp_r(File.join(src, '.'), plugin_dir)
          lf = File.join(b[:dir], 'mt_layout_tools.rb')
          FileUtils.cp(lf, loader_file) if File.exist?(lf)
          Sketchup.write_default(PREF_KEY, 'channel', 'main')
          Sketchup.write_default(PREF_KEY, 'skip_version', VERSION) # không tự nhắc lại bản vừa gỡ
          UI.messagebox("Đã khôi phục #{b[:version]} và về kênh chính thức.\nHãy KHỞI ĐỘNG LẠI SketchUp để dùng bản này.")
        rescue StandardError => e
          UI.messagebox("Khôi phục thất bại: #{e.message}")
        end

        def due_for_auto_check?
          last = Sketchup.read_default(PREF_KEY, 'last_check', 0).to_i
          Time.now.to_i - last >= CHECK_EVERY
        end

        # silent: true  -> chỉ báo khi có bản mới (dùng lúc khởi động)
        # silent: false -> luôn báo kết quả (dùng khi bấm nút)
        def check(silent: false)
          return if @busy
          @busy = true
          Sketchup.status_text = 'MT Layout Tools: đang kiểm tra cập nhật...'
          fetch_fresh('version.json') do |ok, body, err|
            @busy = false
            Sketchup.status_text = ''
            Sketchup.write_default(PREF_KEY, 'last_check', Time.now.to_i) if ok
            panel_status('')
            if ok
              handle_manifest(body, silent)
            elsif !silent
              UI.messagebox("Không kiểm tra được cập nhật.\n#{err}")
            end
          end
        rescue StandardError => e
          @busy = false
          UI.messagebox("Lỗi kiểm tra cập nhật: #{e.message}") unless silent
        end

        private

        def handle_manifest(body, silent)
          info = JSON.parse(body)
          latest = info['version'].to_s
          # bản người dùng vừa gỡ bằng "Khôi phục": không tự nhắc khi kiểm tra ngầm (bấm Cập nhật vẫn được hỏi)
          if silent && latest == Sketchup.read_default(PREF_KEY, 'skip_version', '').to_s
            return
          end

          if newer?(latest, VERSION)
            notes = info['notes'].to_s.strip
            kind = channel == 'beta' ? 'BẢN THỬ NGHIỆM' : 'Có bản mới'
            msg = "#{kind}: #{latest} (đang dùng #{VERSION}).\n"
            msg << "\n#{notes}\n" unless notes.empty?
            msg << "\nCập nhật ngay?"
            download_and_install(info) if UI.messagebox(msg, MB_YESNO) == IDYES
          elsif !silent
            UI.messagebox("Bạn đang dùng bản mới nhất (#{VERSION})#{channel == 'beta' ? ' – kênh thử nghiệm' : ''}.")
          end
        rescue JSON::ParserError => e
          UI.messagebox("File version.json không hợp lệ: #{e.message}") unless silent
        end

        def panel_status(text)
          LayoutTools::Panel.set_status(text) if LayoutTools.const_defined?(:Panel, false)
        rescue StandardError
          nil
        end

        def panel_refresh
          return unless LayoutTools.const_defined?(:Panel, false)
          LayoutTools::Panel.refresh_version
        rescue StandardError
          nil
        end

        def newer?(a, b)
          Gem::Version.new(a) > Gem::Version.new(b)
        rescue ArgumentError
          false
        end

        def download_and_install(info)
          path = info['rbz_path'].to_s
          path = 'dist/mt_layout_tools.rbz' if path.empty?
          Sketchup.status_text = 'MT Layout Tools: đang tải bản cập nhật...'
          fetch_fresh(path) do |ok, body, err|
            Sketchup.status_text = ''
            unless ok
              UI.messagebox("Tải bản cập nhật thất bại.\n#{err}")
              next
            end
            install(body, info)
          end
        rescue StandardError => e
          UI.messagebox("Lỗi cập nhật: #{e.message}")
        end

        def install(data, info)
          data = data.to_s.dup.force_encoding(Encoding::BINARY)
          unless data.start_with?("PK".b)
            UI.messagebox('File tải về không phải gói .rbz hợp lệ.')
            return
          end
          expected = info['sha256'].to_s.downcase
          if !expected.empty? && Digest::SHA256.hexdigest(data) != expected
            UI.messagebox('Mã kiểm tra SHA-256 không khớp. Đã hủy cập nhật.')
            return
          end

          path = File.join(Dir.tmpdir, "mt_layout_tools_#{info['version']}.rbz")
          File.open(path, 'wb') { |f| f.write(data) }
          begin
            backup_current # sao lưu bản đang dùng để "Khôi phục bản trước" được
          rescue StandardError => e
            return unless UI.messagebox("Không sao lưu được bản đang dùng (#{e.message}). Vẫn cài?", MB_YESNO) == IDYES
          end
          Sketchup.write_default(PREF_KEY, 'skip_version', '')

          begin
            Sketchup.install_from_archive(path, false)
          rescue ArgumentError
            Sketchup.install_from_archive(path) # bản SketchUp cũ không có tham số thứ 2
          end
          File.delete(path) rescue nil

          LayoutTools.remove_obsolete if LayoutTools.respond_to?(:remove_obsolete)
          reload_code
          panel_refresh
          UI.messagebox("Đã cập nhật lên #{info['version']}.\n" \
                        'Chức năng đã áp dụng ngay. Nếu bản mới có thêm nút/menu, ' \
                        'khởi động lại SketchUp để hiện đủ.')
        rescue Interrupt
          # người dùng hủy hộp thoại cài đặt
        end

        # Nạp lại các file .rb để code mới chạy ngay, không cần mở lại SketchUp.
        def reload_code
          dir = File.dirname(__FILE__)
          LayoutTools.send(:remove_const, :VERSION) if LayoutTools.const_defined?(:VERSION, false)
          skip = defined?(LayoutTools::OBSOLETE_DIRS) ? LayoutTools::OBSOLETE_DIRS : []
          Dir.glob(File.join(dir, '**', '*.rb')).sort.each do |f|
            next if skip.any? { |d| f.start_with?(File.join(dir, d) + '/') }

            begin
              load f
            rescue StandardError, ScriptError => e
              puts "MT Layout Tools: lỗi nạp lại #{f}: #{e.message}"
            end
          end
        end

        # Lấy file mới nhất trong kho: ưu tiên GitHub API (không bị cache ~5 phút như raw),
        # lỗi (vd. vượt giới hạn 60 lượt/giờ) thì dùng link raw.
        def fetch_fresh(rel_path, &block)
          br = branch
          http_get("#{API_BASE}/#{rel_path}?ref=#{br}", 5, RAW_ACCEPT) do |ok, body, err|
            if ok
              block.call(true, body, nil)
            else
              http_get("https://raw.githubusercontent.com/#{REPO}/#{br}/#{rel_path}?t=#{Time.now.to_i}", 5, {}, &block)
            end
          end
        end

        # GET bất đồng bộ bằng Sketchup::Http (không treo giao diện). Tự theo chuyển hướng 3xx.
        def http_get(url, redirects = 5, extra_headers = {}, &block)
          req = Sketchup::Http::Request.new(url, Sketchup::Http::GET)
          req.headers = { 'User-Agent' => "MTLayoutTools/#{VERSION}", 'Cache-Control' => 'no-cache' }.merge(extra_headers)
          @request = req
          req.start do |_r, res|
            code = res.status_code.to_i
            if (300..399).cover?(code) && redirects > 0 && res.headers['Location']
              http_get(res.headers['Location'], redirects - 1, extra_headers, &block)
            elsif code == 200
              block.call(true, res.body, nil)
            else
              block.call(false, nil, "HTTP #{code}")
            end
          end
        rescue StandardError => e
          block.call(false, nil, e.message)
        end
      end
    end
  end
end
