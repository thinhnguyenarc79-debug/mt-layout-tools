# encoding: UTF-8
module MTDesign
  module LayoutTools
    module AutoLayout
      # Bề mặt vẽ 2D dùng chung cho PDF (in) và SVG (xem/biên tập). Đơn vị: mm trên giấy, trục y hướng xuống.
      class Canvas
        K = Pdf::MM_TO_PT
        attr_reader :fmt

        def initialize(fmt, paper_w, paper_h)
          @fmt = fmt
          @pw = paper_w
          @ph = paper_h
          @out = fmt == :pdf ? ['1 J 1 j'] : []
        end

        # ---- tiện ích ----
        def n(v)
          Pdf.number(v.round(3))
        end

        def pt(p)
          [p[0] * K, (@ph - p[1]) * K]
        end

        def xy(p)
          Pdf.xy(pt(p))
        end

        def rgb(c)
          Pdf.rgb(c).map { |v| Pdf.number(v) }.join(' ')
        end

        def esc(t)
          t.to_s.gsub('&', '&amp;').gsub('<', '&lt;').gsub('>', '&gt;').gsub('"', '&quot;')
        end

        def text_w(s, size)
          Pdf.font_run(s.to_s)[1] * size
        end

        # ---- nét ----
        # dash: nil (liền) hoặc mảng mm, vd [2, 1] nét đứt, [6, 1, 1, 1] gạch chấm.
        def line(a, b, w, color, dash = nil)
          if @fmt == :svg
            da = dash ? %( stroke-dasharray="#{dash.map { |d| n(d) }.join(' ')}") : ''
            @out << %(<path d="M#{n(a[0])} #{n(a[1])}L#{n(b[0])} #{n(b[1])}" stroke="#{color}" stroke-width="#{n(w)}"#{da}/>)
          else
            d = dash ? "[#{dash.map { |v| Pdf.number(v * K) }.join(' ')}] 0 d " : ''
            @out << "#{Pdf.number(w * K)} w #{d}#{rgb(color)} RG #{xy(a)} m #{xy(b)} l S#{dash ? ' [] 0 d' : ''}"
          end
        end

        # Đường gấp khúc mở (nhiều đoạn nối nhau) – gọn hơn nhiều so với từng đoạn riêng.
        def polyline(points, w, color, dash = nil)
          return if points.length < 2

          if @fmt == :svg
            da = dash ? %( stroke-dasharray="#{dash.map { |d| n(d) }.join(' ')}") : ''
            @out << %(<path d="M#{points.map { |p| "#{n(p[0])} #{n(p[1])}" }.join('L')}" fill="none" stroke="#{color}" stroke-width="#{n(w)}"#{da}/>)
          else
            d = dash ? "[#{dash.map { |v| Pdf.number(v * K) }.join(' ')}] 0 d " : ''
            @out << "#{Pdf.number(w * K)} w #{d}#{rgb(color)} RG #{xy(points[0])} m " +
                    points[1..-1].map { |p| "#{xy(p)} l" }.join(' ') + ' S' + (dash ? ' [] 0 d' : '')
          end
        end

        def poly(points, color)
          hex, al = Canvas.rgba(color)
          if @fmt == :svg
            d = "M#{points.map { |p| "#{n(p[0])} #{n(p[1])}" }.join('L')}Z"
            @out << (al ? %(<path d="#{d}" fill="#{hex}" fill-opacity="#{al}" stroke="none"/>) : %(<path d="#{d}" fill="#{hex}" stroke="#{hex}" stroke-width="0.08"/>))
          else
            path = "#{xy(points[0])} m " + points[1..-1].map { |p| "#{xy(p)} l" }.join(' ') + ' h'
            @out << (al ? "q #{Canvas.gs(al)} gs #{rgb(hex)} rg #{path} f Q" : "#{rgb(hex)} rg #{rgb(hex)} RG #{Pdf.number(0.08 * K)} w #{path} B")
          end
        end

        # v2.20: màu mảng tô có thể kèm độ trong suốt dạng #RRGGBBAA (vật liệu Material#alpha < 1).
        # Trả [#RRGGBB, alpha 0..1 (chuỗi gọn) | nil nếu đặc]. Mảng trong suốt vẽ KHÔNG viền (viền chồng lên nền
        # trong suốt sẽ thành đường đậm giả) – SVG fill-opacity, PDF ExtGState /ca.
        def self.rgba(color)
          c = color.to_s
          return [c, nil] unless c.length == 9 && c.start_with?('#')

          a = c[7, 2].to_i(16)
          return [c[0, 7], nil] if a >= 255

          [c[0, 7], format('%.3f', a / 255.0).sub(/0+\z/, '').sub(/\.\z/, '')]
        end

        # Tên trạng thái đồ hoạ PDF cho alpha (1/255 bậc): /GA<0..254>. Pdf.pdf_pages khai báo đúng các tên đã dùng.
        def self.gs(al)
          "/GA#{(al.to_f * 255).round.clamp(0, 254)}"
        end

        # Nhiều đa giác CÙNG MÀU liền nhau trong thứ tự vẽ -> 1 phần tử (v2.16). Kết quả hiển thị y hệt vẽ từng cái:
        # mỗi đa giác được đưa về cùng chiều quay nên quy tắc tô nonzero cho phép hợp (không thủng lỗ chỗ chồng nhau),
        # viền cùng màu 0.08 mm giữ nguyên. Giảm hàng chục nghìn phần tử SVG -> vài trăm: zoom/pan nhẹ hơn nhiều.
        def polys(list, color)
          return if list.empty?

          hex, al = Canvas.rgba(color)
          # mảng trong suốt: mỗi đa giác 1 path (gộp nonzero sẽ mất phần chồng nhiều lớp kính)
          groups = al ? list.map { |pts| [pts] } : list.each_slice(1500).to_a
          groups.each do |chunk|
            rings = chunk.map { |pts| Canvas.ccw(pts) }
            if @fmt == :svg
              d = rings.map { |pts| "M#{pts.map { |p| "#{n(p[0])} #{n(p[1])}" }.join('L')}Z" }.join
              @out << (al ? %(<path d="#{d}" fill="#{hex}" fill-opacity="#{al}" stroke="none"/>) : %(<path d="#{d}" fill="#{hex}" stroke="#{hex}" stroke-width="0.08"/>))
            else
              path = rings.map { |pts| "#{xy(pts[0])} m " + pts[1..-1].map { |p| "#{xy(p)} l" }.join(' ') + ' h' }.join(' ')
              @out << (al ? "q #{Canvas.gs(al)} gs #{rgb(hex)} rg #{path} f Q" : "#{rgb(hex)} rg #{rgb(hex)} RG #{Pdf.number(0.08 * K)} w #{path} B")
            end
          end
        end

        # Mảng tô của 1 hình viết theo TOẠ ĐỘ CỤC BỘ của hình (mm thật) bên trong 1 phép biến đổi (vị trí + tỉ lệ):
        # chuỗi kết quả không phụ thuộc chỗ đặt hình trên giấy -> lưu cache theo hình, lần dựng sau (dời hình, chuyển tờ,
        # sửa DIM/chữ...) chỉ ghép lại, không định dạng lại hàng chục nghìn đa giác (v2.17).
        # items: [[điểm cục bộ[], màu], ...] theo thứ tự vẽ. Trả về [đầu, thân, đuôi] để ghép với vị trí mới.
        def self.local_fills(fmt, items, s)
          sw = 0.08 * s # viền 0.08 mm giấy, đổi ra đơn vị cục bộ
          body = []
          run = []
          col = nil
          flush = lambda do
            next if run.empty?

            hex, al = rgba(col)
            (al ? run.map { |pts| [pts] } : run.each_slice(1500)).each do |chunk|
              if fmt == :svg
                d = chunk.map { |pts| 'M' + ccw(pts).map { |p| "#{f2(p[0])} #{f2(p[1])}" }.join('L') + 'Z' }.join
                body << (al ? %(<path d="#{d}" fill="#{hex}" fill-opacity="#{al}" stroke="none"/>) : %(<path d="#{d}" fill="#{hex}" stroke="#{hex}" stroke-width="#{f2(sw)}"/>))
              else
                c = Pdf.rgb(hex).map { |x| x.round(4) }.join(' ')
                path = chunk.map { |pts| q = ccw(pts); "#{f2(q[0][0])} #{f2(q[0][1])} m " + q[1..-1].map { |p| "#{f2(p[0])} #{f2(p[1])} l" }.join(' ') + ' h' }.join(' ')
                body << (al ? "q #{gs(al)} gs #{c} rg #{path} f Q" : "#{c} rg #{c} RG #{f2(sw)} w #{path} B")
              end
            end
            run = []
          end
          items.each do |pts, c|
            flush.call if c != col
            col = c
            run << pts
          end
          flush.call
          body.join(fmt == :svg ? '' : "\n")
        end

        # Số 2 chữ số thập phân, nhanh (mm thật: 0.01 mm – nhỏ hơn mọi sai số in ấn ở mọi tỉ lệ bản vẽ).
        def self.f2(x)
          i = (x * 100).round
          neg = i.negative?
          i = -i if neg
          q, r = i.divmod(100)
          t = if r.zero? then q.to_s
              elsif (r % 10).zero? then "#{q}.#{r / 10}"
              else "#{q}.#{r < 10 ? '0' : ''}#{r}"
              end
          neg && i.positive? ? "-#{t}" : t
        end

        # Đặt mảng tô cục bộ đã cache vào đúng chỗ: (ox, oy) góc hình trên giấy, s tỉ lệ (1:s).
        def placed_fills(frag, ox, oy, s)
          return if frag.nil? || frag.empty?

          if @fmt == :svg
            @out << %(<g transform="translate(#{n(ox)} #{n(oy)}) scale(#{Pdf.number(1.0 / s)})">#{frag}</g>)
          else
            a = K / s
            @out << "q #{Pdf.number(a)} 0 0 #{Pdf.number(-a)} #{Pdf.number(ox * K)} #{Pdf.number((@ph - oy) * K)} cm\n#{frag}\nQ"
          end
        end

        # Đa giác theo chiều quay thống nhất (diện tích có dấu >= 0 trong hệ giấy).
        def self.ccw(pts)
          a = 0.0
          pts.each_with_index { |p, i| q = pts[(i + 1) % pts.length]; a += p[0] * q[1] - q[0] * p[1] }
          a.negative? ? pts.reverse : pts
        end

        # Gom các đa giác liền nhau cùng màu (giữ đúng thứ tự vẽ sau -> trước) rồi vẽ theo lô.
        def fill_runs(items)
          run = []
          col = nil
          items.each do |pts, c|
            if c != col && !run.empty?
              polys(run, col)
              run = []
            end
            col = c
            run << pts
          end
          polys(run, col) unless run.empty?
        end

        def circle(c, r, fill, stroke, wt = 0.2)
          if @fmt == :svg
            @out << %(<circle cx="#{n(c[0])}" cy="#{n(c[1])}" r="#{n(r)}" fill="#{fill || 'none'}") +
                    (stroke ? %( stroke="#{stroke}" stroke-width="#{n(wt)}") : '') + '/>'
            return
          end
          k = 0.5523 * r
          x, y = c
          path = "#{xy([x + r, y])} m #{xy([x + r, y + k])} #{xy([x + k, y + r])} #{xy([x, y + r])} c " \
                 "#{xy([x - k, y + r])} #{xy([x - r, y + k])} #{xy([x - r, y])} c " \
                 "#{xy([x - r, y - k])} #{xy([x - k, y - r])} #{xy([x, y - r])} c " \
                 "#{xy([x + k, y - r])} #{xy([x + r, y - k])} #{xy([x + r, y])} c h"
          op = fill && stroke ? 'B' : (fill ? 'f' : 'S')
          @out << "#{fill ? "#{rgb(fill)} rg " : ''}#{stroke ? "#{rgb(stroke)} RG #{Pdf.number(wt * K)} w " : ''}#{path} #{op}"
        end

        def rect(x, y, w, h, fill, stroke, wt = 0.2)
          if @fmt == :svg
            @out << %(<rect x="#{n(x)}" y="#{n(y)}" width="#{n(w)}" height="#{n(h)}" fill="#{fill || 'none'}") +
                    (stroke ? %( stroke="#{stroke}" stroke-width="#{n(wt)}") : '') + '/>'
            return
          end
          r = "#{xy([x, y + h])} #{Pdf.number(w * K)} #{Pdf.number(h * K)} re"
          @out << if fill && stroke
                    "#{rgb(fill)} rg #{rgb(stroke)} RG #{Pdf.number(wt * K)} w #{r} B"
                  elsif fill
                    "#{rgb(fill)} rg #{r} f"
                  else
                    "#{rgb(stroke)} RG #{Pdf.number(wt * K)} w #{r} S"
                  end
        end

        # size: chiều cao chữ (mm); angle: độ, ngược chiều kim đồng hồ.
        # bold: chữ đậm (SVG font-weight; PDF tô + viền mảnh cùng màu vì chỉ nhúng 1 font Noto Sans).
        def text(s, cx, cy, size, angle, color, bold = false)
          return if s.to_s.empty?

          if @fmt == :svg
            rot = angle.zero? ? '' : %( transform="rotate(#{n(-angle)} #{n(cx)} #{n(cy)})")
            bw = bold ? ' font-weight="bold"' : ''
            @out << %(<text x="#{n(cx)}" y="#{n(cy + size * 0.36)}" font-size="#{n(size)}" fill="#{color}" text-anchor="middle"#{bw}#{rot}>#{esc(s)}</text>)
          else
            @out << Pdf.text_command(s.to_s, pt([cx, cy]), size * K, angle, color, false, bold)
          end
        end

        def text_left(s, x, cy, size, color, bold = false)
          text(s, x + text_w(s, size) / 2, cy, size, 0, color, bold)
        end

        def fit(s, size, max_w)
          s = s.to_s
          s = s[0..-3].rstrip + '…' while text_w(s, size) > max_w && s.length > 3
          s
        end

        def wrap(s, size, max_w)
          lines = []
          cur = ''
          s.to_s.split(/\s+/).each do |wd|
            trial = cur.empty? ? wd : "#{cur} #{wd}"
            if text_w(trial, size) <= max_w || cur.empty?
              cur = trial
            else
              lines << cur
              cur = wd
            end
          end
          lines << cur unless cur.empty?
          lines.map { |ln| fit(ln, size, max_w) }
        end

        # ---- nhóm & vùng cắt ----
        # id clipPath DUY NHẤT trong cả tờ (v2.17.1). Lỗi cũ: id = "c" + độ dài bộ đệm; mỗi hình (kể cả từng chi tiết)
        # được vẽ trên 1 canvas con rồi ghép lại nên các chi tiết trùng id ("c1"): trình duyệt dùng clipPath đầu tiên
        # (vùng của CHI TIẾT 1) cho mọi chi tiết -> CHI TIẾT 2, 3... bị cắt mất toàn bộ hình học, chỉ còn khung + DIM.
        @clip_seq = 0
        def self.clip_id
          @clip_seq = (@clip_seq || 0) + 1
          "mtclip#{@clip_seq.to_s(36)}"
        end

        def clip(x, y, w, h)
          if @fmt == :pdf
            @out << "q #{xy([x, y + h])} #{Pdf.number(w * K)} #{Pdf.number(h * K)} re W n"
            yield
            @out << 'Q'
          else
            id = Canvas.clip_id
            @out << %(<clipPath id="#{id}"><rect x="#{n(x)}" y="#{n(y)}" width="#{n(w)}" height="#{n(h)}"/></clipPath><g clip-path="url(##{id})">)
            yield
            @out << '</g>'
          end
        end

        # Cắt theo elip nội tiếp khung (hình tròn khi w = h) – chi tiết trích tròn/elip chỉ hiện phần bên trong.
        def clip_ellipse(x, y, w, h)
          cx = x + w / 2.0
          cy = y + h / 2.0
          rx = w / 2.0
          ry = h / 2.0
          if @fmt == :pdf
            k = 0.5523
            pts = [[cx + rx, cy], [cx + rx, cy - ry * k], [cx + rx * k, cy - ry], [cx, cy - ry], [cx - rx * k, cy - ry], [cx - rx, cy - ry * k],
                   [cx - rx, cy], [cx - rx, cy + ry * k], [cx - rx * k, cy + ry], [cx, cy + ry], [cx + rx * k, cy + ry], [cx + rx, cy + ry * k],
                   [cx + rx, cy]]
            path = "#{xy(pts[0])} m " + (0...4).map { |i| "#{xy(pts[1 + 3 * i])} #{xy(pts[2 + 3 * i])} #{xy(pts[3 + 3 * i])} c" }.join(' ')
            @out << "q #{path} h W n"
            yield
            @out << 'Q'
          else
            id = Canvas.clip_id
            @out << %(<clipPath id="#{id}"><ellipse cx="#{n(cx)}" cy="#{n(cy)}" rx="#{n(rx)}" ry="#{n(ry)}"/></clipPath><g clip-path="url(##{id})">)
            yield
            @out << '</g>'
          end
        end

        # Nhóm có thuộc tính (chỉ SVG) để giao diện chọn/kéo từng hình chiếu.
        def group(attrs = {})
          @out << '<g' + attrs.map { |k, v| %( #{k}="#{esc(v)}") }.join + '>' if @fmt == :svg
          yield
          @out << '</g>' if @fmt == :svg
        end

        def content
          @out.join("\n") + "\n"
        end

        # Mảnh nội dung vẽ riêng (để dựng từng hình ở bước riêng rồi ghép lại).
        def parts
          @fmt == :pdf ? @out[1..-1] : @out
        end

        def raw(parts)
          @out.concat(parts)
        end

        def svg
          %(<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 #{n(@pw)} #{n(@ph)}" width="#{n(@pw)}mm" height="#{n(@ph)}mm" ) +
            %(stroke-linecap="round" stroke-linejoin="round" font-family="MTNoto, 'Noto Sans', 'Segoe UI', Arial">) +
            %(<rect width="#{n(@pw)}" height="#{n(@ph)}" fill="#fff"/>) + @out.join + '</svg>'
        end
      end
    end
  end
end
