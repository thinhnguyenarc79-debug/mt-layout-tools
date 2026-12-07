# encoding: UTF-8
# v2.20 – Vật liệu trong suốt (Material#alpha): kính không còn là mặt xám đặc; thấy cấu kiện phía sau kính.
# Model giả lập ngoài SketchUp: tủ 1200 x 600 x 2000, ngăn kéo bên trong, cánh kính phía trước.
require_relative 'test_helper'
require_relative 'test_parts' unless defined?(PX)

module GL
  module_function

  MATS = {
    'Gỗ' => { 'name' => 'Gỗ', 'color' => '#8B6B4A' },
    'Trắng' => { 'name' => 'Trắng', 'color' => '#F0F0F0' },
    'Nhôm' => { 'name' => 'Nhôm', 'color' => '#2B2B2B' },
    'Kính trong' => { 'name' => 'Kính trong', 'color' => '#DDEEF2', 'alpha' => 0.2 },
    'Kính xám khói' => { 'name' => 'Kính xám khói', 'color' => '#4A4F55', 'alpha' => 0.5 },
    'Kính trà' => { 'name' => 'Kính trà', 'color' => '#7A4E2A', 'alpha' => 0.45 },
    'VL 12' => { 'name' => 'VL 12', 'color' => '#2E86C1', 'alpha' => 0.35 }, # kính màu, tên KHÔNG có chữ "kính"
    'Kính giả' => { 'name' => 'Kính giả', 'color' => '#5A5A5A' }            # tên "Kính" nhưng alpha = 1 -> đặc
  }.freeze

  # Mặt phẳng y = const, quay pháp tuyến mặt trước về -Y (normal = -1) hoặc +Y; tam giác [a,b,c,mkey,VL trước,VL sau].
  def pane(cap, x0, x1, z0, z1, y, front, back = nil, normal = -1)
    a = [x0, y, z0]
    b = [x1, y, z0]
    c = [x1, y, z1]
    d = [x0, y, z1]
    t1 = [a, b, c]
    t2 = [a, c, d]
    if normal.positive?
      t1 = [a, c, b]
      t2 = [a, d, c]
    end
    cap.triangles << [*t1, front || back, front || back, back || front]
    cap.triangles << [*t2, front || back, front || back, back || front]
    [[a, b], [b, c], [c, d], [d, a]].each { |e| cap.edges << e }
    cap
  end

  # door: vật liệu cánh (nil = không cánh); layers: số lớp kính
  def cabinet(door, layers = 1)
    cap = Fake.capture('Tủ kính')
    MATS.each { |k, v| cap.materials[k] = v.dup }
    Fake.box(cap, 0, 0, 0, 18, 600, 2000, 'Gỗ')
    Fake.box(cap, 1182, 0, 0, 1200, 600, 2000, 'Gỗ')
    Fake.box(cap, 18, 0, 1982, 1182, 600, 2000, 'Gỗ')
    Fake.box(cap, 18, 0, 0, 1182, 600, 18, 'Gỗ')
    Fake.box(cap, 18, 582, 18, 1182, 600, 1982, 'Gỗ')
    Fake.box(cap, 100, 50, 100, 1100, 550, 300, 'Trắng') # ngăn kéo: mép trên mặt hộc ở z = 300
    Fake.box(cap, 0, -40, 0, 20, -20, 2000, 'Nhôm')      # khung nhôm trái
    if door
      layers.times { |k| pane(cap, 20, 1200, 0, 2000, -30 + k * 6, door) }
    end
    cap
  end

  def project(cap, key = 'front')
    AL::Geometry.project(cap, key)
  end

  # nét ngang ở cao độ z (mặt đứng: v = -z - t) phủ đoạn u 100..1100 – nằm ở :lines hoặc (sau kính) :vlines
  def drawer_segs(v, z = 300, list = nil)
    t = -2000.0
    y = -z - t
    (list || (v[:lines] + Array(v[:vlines]))).select { |a, b| (a[1] - y).abs < 0.5 && (b[1] - y).abs < 0.5 }
  end

  def drawer_line?(v, z = 300, list = nil)
    s = drawer_segs(v, z, list)
    !s.empty? && s.map { |a, b| [a[0], b[0]].min }.min <= 101 && s.map { |a, b| [a[0], b[0]].max }.max >= 1099
  end

  def fills_of(v, hex)
    v[:fills].each_index.select { |i| v[:fills][i][1].start_with?(hex) }
  end
end

class TestGlass < Minitest::Test
  # ---- 1. Nhìn thấy cấu kiện sau kính (mọi loại kính), giữ màu + alpha thật ----
  def test_cac_loai_kinh_deu_thay_ngan_keo_phia_sau
    { 'Kính trong' => '#DDEEF233', 'Kính xám khói' => '#4A4F5580', 'Kính trà' => '#7A4E2A73', 'VL 12' => '#2E86C159' }.each do |mat, col|
      v = GL.project(GL.cabinet(mat))
      assert GL.drawer_line?(v), "#{mat}: nét ngăn kéo sau kính phải hiện"
      refute GL.drawer_line?(v, 300, v[:lines]), "#{mat}: nét sau kính KHÔNG vẽ như nét thường"
      veils = GL.drawer_segs(v, 300, v[:vlines]).map { |_, _, vl| vl }.uniq
      assert_equal 1, veils.length
      assert_equal col[0, 7], veils[0][0, 7], "#{mat}: nét phủ màu kính"
      assert_equal col[7, 2], veils[0][7, 2], "#{mat}: độ phủ = alpha kính (1 lớp)"
      g = GL.fills_of(v, col)
      refute_empty g, "#{mat}: mảng kính giữ màu + alpha #{col}"
      dr = GL.fills_of(v, '#F0F0F0')
      refute_empty dr, "#{mat}: mặt ngăn kéo vẫn được tô"
      assert_operator g.min, :>, dr.max, "#{mat}: kính vẽ SAU ngăn kéo (sau -> trước) để trộn alpha đúng"
    end
  end

  # ---- 2. Cánh đặc / vật liệu tên "Kính" nhưng alpha = 1: che như cũ (không đoán theo tên) ----
  def test_canh_dac_va_ten_kinh_gia_van_che
    %w[Gỗ Kính\ giả].each do |mat|
      v = GL.project(GL.cabinet(mat))
      refute GL.drawer_line?(v), "#{mat}: cánh đặc che ngăn kéo"
      assert(v[:fills].none? { |_, c| c.length == 9 }, "#{mat}: không mảng tô trong suốt nào")
      assert_empty v[:vlines], 'model không có VL trong suốt -> không nét phủ kính nào'
    end
  end

  # ---- 3. Khung nhôm, thùng tủ giữ nguyên màu và độ đậm ----
  def test_giu_mau_khung_nhom_thung_tu
    v = GL.project(GL.cabinet('Kính trong'))
    refute_empty GL.fills_of(v, '#2B2B2B')
    # khung nhôm nằm TRƯỚC kính: nét khung vẫn là nét thường (không phủ màu kính)
    frame = v[:lines].select { |a, b| (a[0] - 0).abs < 0.5 && (b[0] - 0).abs < 0.5 }
    refute_empty frame
    assert(v[:vlines].none? { |a, b, _| (a[0] - 0).abs < 0.5 && (b[0] - 0).abs < 0.5 })
    assert(v[:fills].select { |_, c| c.start_with?('#2B2B2B') || c.start_with?('#8B6B4A') }.all? { |_, c| c.length == 7 }, 'đặc, không alpha')
  end

  # ---- 4. Nhiều lớp kính ----
  def test_nhieu_lop_kinh
    v = GL.project(GL.cabinet('Kính xám khói', 3))
    assert GL.drawer_line?(v)
    assert_operator GL.fills_of(v, '#4A4F5580').length, :>=, 3 * 2, 'cả 3 lớp kính đều được tô'
    veil = GL.drawer_segs(v, 300, v[:vlines])[0][2]
    assert_equal 'DF', veil[7, 2], '3 lớp alpha 0.5 -> phủ 1-0.5^3 = 87.5%'
    one = GL.drawer_segs(GL.project(GL.cabinet('Kính xám khói')), 300, nil).find { |s| s[2] }[2]
    ink = AL::Sheet::INK
    c3 = AL::Sheet.through_glass(ink, veil)
    c1 = AL::Sheet.through_glass(ink, one)
    lum = ->(h) { h[1, 2].to_i(16) + h[3, 2].to_i(16) + h[5, 2].to_i(16) }
    assert_operator (lum.call(c3) - lum.call('#4A4F55')).abs, :<, (lum.call(c1) - lum.call('#4A4F55')).abs, 'nhiều lớp: nét càng ngả về màu kính'
    refute_equal ink, c1, 'nét sau kính không đậm như mực thường'
  end

  # Kính KHÔNG làm hiện nét đã bị cấu kiện đặc che: tấm gỗ đặc đặt trước kính che nửa trái ngăn kéo
  def test_kinh_khong_lam_hien_net_bi_che
    cap = GL.cabinet('Kính trong')
    Fake.box(cap, 0, -80, 0, 600, -60, 2000, 'Gỗ')
    v = GL.project(cap)
    segs = GL.drawer_segs(v)
    refute_empty segs
    assert(segs.all? { |a, b| [a[0], b[0]].min >= 600 - 0.5 }, 'phần sau tấm gỗ đặc vẫn bị che, kể cả khi có kính')
  end

  # ---- 5. Trục đo, mặt bằng, mặt bên: cùng cơ chế ----
  def test_cac_hinh_chieu_khac
    v = GL.project(GL.cabinet('Kính trong'), 'iso')
    refute_empty GL.fills_of(v, '#')
    assert(v[:fills].any? { |_, c, g| c.length == 9 && g && g.length == 9 }, 'trục đo: màu đổ bóng + đơn sắc đều giữ alpha')
    wood = GL.project(GL.cabinet('Gỗ'), 'iso')
    refute_empty v[:vlines], 'trục đo: thấy nét sau kính (phủ màu kính)'
    assert_empty wood[:vlines]
    %w[left top].each do |k|
      refute_nil GL.project(GL.cabinet('Kính trong'), k)[:lines]
    end
  end

  # ---- 6. Không tự DIM cấu kiện chỉ vì kính trong suốt: mốc DIM giống hệt cánh đặc ----
  def test_moc_dim_khong_doi
    g = GL.project(GL.cabinet('Kính trong'))
    w = GL.project(GL.cabinet('Kính giả'))
    g[:dims] = w[:dims] = true
    assert_equal AL::DimensionEngine.view_breaks(w, 0), AL::DimensionEngine.view_breaks(g, 0)
    refute_empty g[:vlines]
  end

  def test_sheet_ve_net_sau_kinh_nhat_hon
    v = GL.project(GL.cabinet('Kính xám khói'))
    cv = AL::Canvas.new(:svg, 420, 297)
    AL::Sheet.send(:draw_vlines, cv, v, ->(p) { [10 + p[0] / 20.0, 10 + p[1] / 20.0] }, 0.25)
    col = AL::Sheet.through_glass(AL::Sheet::INK, v[:vlines][0][2])
    assert_includes cv.svg, col
    refute_includes cv.svg, %(stroke="#{AL::Sheet::INK}")
  end

  # ---- 7. Mặt trước / mặt sau ----
  def test_vat_lieu_mat_truoc_mat_sau
    # mặt có pháp tuyến quay vào trong (+Y): người xem mặt đứng thấy MẶT SAU -> dùng VL mặt sau (kính)
    cap = GL.cabinet(nil)
    GL.pane(cap, 20, 1200, 0, 2000, -30, 'Gỗ', 'Kính trong', 1)
    v = GL.project(cap)
    assert GL.drawer_line?(v), 'mặt sau là kính, quay về người xem'
    # ngược lại: mặt trước gỗ quay về người xem, mặt sau kính -> che
    cap = GL.cabinet(nil)
    GL.pane(cap, 20, 1200, 0, 2000, -30, 'Gỗ', 'Kính trong', -1)
    refute GL.drawer_line?(GL.project(cap))
    # nhìn từ phía sau tủ: thấy mặt sau (kính) -> không tô đặc
    v = GL.project(cap, 'back')
    refute_empty GL.fills_of(v, '#DDEEF233')
  end

  # ---- 8. PDF / SVG: alpha thật, không viền đậm giả ----
  def test_svg_pdf_co_alpha
    v = GL.project(GL.cabinet('Kính trà'))
    items = v[:fills].map { |pts, c| [pts, c] }
    svg = AL::Canvas.local_fills(:svg, items, 20.0)
    assert_match(/fill="#7A4E2A" fill-opacity="0\.451" stroke="none"/, svg)
    assert_match(/fill="#F0F0F0" stroke="#F0F0F0"/, svg, 'mảng đặc giữ nguyên cách vẽ cũ')
    pdf_body = AL::Canvas.local_fills(:pdf, items, 20.0)
    assert_match(%r{q /GA115 gs 0\.4784 0\.3059 0\.1647 rg .* f Q}, pdf_body)
    cv = AL::Canvas.new(:pdf, 420, 297)
    cv.placed_fills(pdf_body, 20, 20, 20.0)
    cv.polys([[[0, 0], [10, 0], [10, 10]]], '#2E86C159')
    content = cv.instance_variable_get(:@out).join("\n")
    pdf = AL::Pdf.pdf_file(content, [1190.55, 841.89])
    assert_match(%r{/ExtGState << /GA115 << /Type /ExtGState /ca 0\.45098 /CA 0\.45098 >> /GA89 << /Type /ExtGState /ca 0\.34902 /CA 0\.34902 >> >>}, pdf.b)
    assert pdf.start_with?('%PDF-1.4')
  end

  def test_rgba
    assert_equal ['#112233', nil], AL::Canvas.rgba('#112233')
    assert_equal ['#112233', '0.502'], AL::Canvas.rgba('#11223380')
    assert_equal ['#112233', nil], AL::Canvas.rgba('#112233FF')
  end

  # ---- 9. Mặt cắt: GIỮ quy ước hatch hiện có (không bỏ hatch chỉ vì alpha < 1) ----
  def test_mat_cat_giu_quy_uoc_hatch
    lp = [[[0, 0], [100, 0], [100, 10], [0, 10]]]
    refute_empty AL::SectionEngine.hatch_by_material(lp, ['VL 12']), 'alpha < 1 nhưng không phải kính theo quy ước -> vẫn hatch'
    assert_empty AL::SectionEngine.hatch_by_material(lp, ['Kính trong']), 'quy ước tiết diện kính giữ nguyên'
  end

  def test_mat_cat_thay_sau_kinh_va_tiet_dien_kinh
    mk = lambda do |mat|
      cap = GL.cabinet(nil)
      Fake.box(cap, 18, 0, 1200, 1182, 582, 1206, mat) # đợt kính dày 6 nằm trên ngăn kéo
      AL::SectionEngine.project(cap, { 'label' => 'A', 'axis' => 'z', 'pos' => 1203, 'dir' => -1 }) # cắt ngang qua đợt, nhìn xuống
    end
    g = mk.call('Kính trong')
    w = mk.call('Kính giả')
    refute_empty g[:vlines], 'mặt cắt: thấy ngăn kéo dưới đợt kính (phủ màu kính)'
    assert_empty w[:vlines]
    refute_nil g[:cut][:loop_mats].index('Kính trong')
    refute g[:cut].key?(:loop_clear), 'mặt cắt không thêm quy tắc hatch mới'
    refute_empty g[:fills].select { |_, c| c.length == 9 }
  end

  def test_chi_tiet_phong_to_giu_alpha_va_moc_dim
    src = GL.project(GL.cabinet('Kính trong'))
    src[:key] = 'front'
    det = { 'n' => 1, 'src' => 'front', 'rect' => [50, 1600, 600, 1950], 'scale' => 5 }
    dv = AL::DetailEngine.build(src, det)
    refute_empty dv[:vlines], 'chi tiết giữ nét sau kính kèm màu kính'
    assert(dv[:vlines].all? { |a, b, vl| vl.length == 9 && [a, b].flatten.all? { |x| x > -0.01 } })
    assert(src[:fills].any? { |tri, c| c.length == 9 && AL::DetailEngine.overlaps?(tri, det['rect']) }, 'mảng kính trong vùng chi tiết')
  end
end

# ---- Extractor (API SketchUp giả lập): đọc Material#alpha, kế thừa Group/Component lồng nhau, mirror ----
module GX
  module_function

  IN = 1.0 / 25.4
  Mat = Struct.new(:display_name, :rgb, :alpha) do
    def color
      PX::Col.new(*rgb)
    end
  end

  # mặt đứng y = 0 (mm), pháp tuyến mặt trước = n_y (-1: quay ra trước)
  def face(front, back, ny = -1)
    pts = [[0, 0, 0], [500, 0, 0], [500, 0, 800], [0, 0, 800]].map { |p| X::P.new(*p.map { |v| v * IN }) }
    f = Sketchup::Face.allocate
    poly = ny.negative? ? [1, 2, 3, 4] : [1, 4, 3, 2]
    f.define_singleton_method(:mesh) { |_| PX::Mesh.new(pts, [poly]) }
    f.define_singleton_method(:material) { front }
    f.define_singleton_method(:back_material) { back }
    f.define_singleton_method(:normal) { X::P.new(0, ny.to_f, 0) }
    f.define_singleton_method(:hidden?) { false }
    f.define_singleton_method(:layer) { X::L.new('Untagged') }
    f
  end

  def group(ents, mat = nil, t = X.tr(0, 0, 0))
    g = X.inst(X::Def.new('Cụm', ents + [X.edge([0, 0, 0], [0, 0, 800 * IN])]), t)
    g.define_singleton_method(:material) { mat }
    g
  end

  def capture(root)
    PX.extractor.capture(PX.model, root, [], '-Y', nil, {})
  end

  def visible(cap, key = 'front')
    pr = AL::Geometry::Projector.new(cap, key)
    pr.send(:vis_key, cap.triangles[0])
  end

  GLASS = Mat.new('Kính 5ly', [200, 230, 240], 0.25)
  WOOD = Mat.new('Gỗ sồi', [139, 107, 74], 1.0)
  FAKE = Mat.new('Kính mờ (đặc)', [90, 90, 90], 1.0)
end

class TestGlassExtractor < Minitest::Test
  def test_doc_alpha_khong_theo_ten
    ex = AL::Extractor.new
    k = ex.material_key(GX::GLASS)
    assert_equal 0.25, ex.materials[k]['alpha']
    k2 = ex.material_key(GX::FAKE)
    refute ex.materials[k2].key?('alpha'), 'tên có "Kính" nhưng alpha = 1 -> đặc'
    k3 = ex.material_key(GX::Mat.new('VL 7', [10, 20, 30], 0.6))
    assert_equal 0.6, ex.materials[k3]['alpha'], 'tên không có "kính" nhưng alpha < 1 -> trong suốt'
    assert_equal '#0A141E', ex.materials[k3]['color']
  end

  # texture PNG có kênh alpha: lấy alpha trung bình; JPG không đọc ảnh
  Rep = Struct.new(:width, :height, :bits_per_pixel, :data, :row_padding)
  Tex = Struct.new(:filename, :image_width, :rep) { def image_rep; rep; end }

  def tex_mat(name, file, alphas, mat_alpha = 1.0)
    w = alphas.length
    data = alphas.map { |a| [200, 100, 50, a].pack('C4') }.join
    m = GX::Mat.new(name, [120, 140, 160], mat_alpha)
    t = Tex.new(file, w, Rep.new(w, 1, 32, data, 0))
    m.define_singleton_method(:texture) { t }
    m
  end

  def test_texture_png_co_alpha
    ex = AL::Extractor.new
    k = ex.material_key(tex_mat('Lưới PNG', 'luoi.png', [255, 0, 255, 0]))
    assert_in_delta 0.5, ex.materials[k]['alpha'], 0.01
    assert_equal '#788CA0', ex.materials[k]['color'], 'giữ màu vật liệu (màu trung bình SketchUp trả về)'
    k = ex.material_key(tex_mat('Kính hoa', 'hoa.png', [128, 128], 0.5))
    assert_in_delta 0.25, ex.materials[k]['alpha'], 0.01, 'alpha vật liệu × alpha texture'
    k = ex.material_key(tex_mat('Gỗ JPG', 'go.jpg', [0, 0]))
    refute ex.materials[k].key?('alpha'), 'JPG không có kênh alpha -> đặc, không đọc ảnh'
    k = ex.material_key(tex_mat('PNG đặc', 'dac.png', [255, 255]))
    refute ex.materials[k].key?('alpha')
  end

  def test_gan_truc_tiep_vao_face
    cap = GX.capture(GX.group([GX.face(GX::GLASS, nil)]))
    assert_equal 'Kính 5ly', GX.visible(cap)
    assert_equal 0.25, cap.materials['Kính 5ly']['alpha']
  end

  def test_gan_vao_group_va_long_nhau
    cap = GX.capture(GX.group([GX.group([GX.face(nil, nil)])], GX::GLASS))
    assert_equal 'Kính 5ly', GX.visible(cap), 'mặt mặc định kế thừa VL của Group cha (2 cấp)'
    cap = GX.capture(GX.group([GX.group([GX.face(nil, nil)], GX::WOOD)], GX::GLASS))
    assert_equal 'Gỗ sồi', GX.visible(cap), 'Group gần nhất có VL thì dùng VL đó'
  end

  def test_mat_truoc_mat_sau_va_ke_thua
    # mặt trước kính quay ra, mặt sau mặc định trong Group gỗ: nhìn từ trước -> kính, từ sau -> gỗ (kế thừa)
    cap = GX.capture(GX.group([GX.face(GX::GLASS, nil)], GX::WOOD))
    assert_equal 'Kính 5ly', GX.visible(cap, 'front')
    assert_equal 'Gỗ sồi', GX.visible(cap, 'back')
    # mặt bị lật (pháp tuyến quay vào trong), chỉ sơn mặt sau là kính: mặt đứng thấy mặt sau -> kính
    cap = GX.capture(GX.group([GX.face(nil, GX::GLASS, 1)]))
    assert_equal 'Kính 5ly', GX.visible(cap, 'front')
  end

  def test_component_mirror_giu_dung_mat
    mir = X::T.new([-1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1].map(&:to_f))
    cap = GX.capture(GX.group([GX.group([GX.face(GX::GLASS, GX::WOOD)], nil, mir)]))
    assert_equal 'Kính 5ly', GX.visible(cap, 'front'), 'mirror theo X: mặt trước vẫn quay ra trước'
    assert_equal 'Gỗ sồi', GX.visible(cap, 'back')
  end
end
