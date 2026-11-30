# encoding: UTF-8
# v2.19.0 – Xóa / ẩn DIM hàng loạt theo chuỗi (trái / phải / chuỗi đang chọn), khôi phục, dựng lại không hiện lại.
require_relative 'test_helper'
require_relative 'test_manual_dim'

module BK
  module_function

  # Mặt cắt nhà 4 tầng (mm thật, v hướng xuống): mái, sàn các tầng (dày 120), nền; 3 trục tường.
  def house
    levels = [0, 900, 1020, 4320, 4440, 7740, 7860, 11_160, 11_280, 14_580, 14_700]
    {
      key: 'sec:A', name: 'MẶT CẮT A-A', w: 9000.0, h: 14_700.0, dims: true, dim_mode: :section,
      lines: [], fills: [], notes: [], stats: {}, part_breaks: [[220, 4500, 4720, 8780], levels]
    }
  end

  def draw(page = {}, view = house)
    cv = AL::Canvas.new(:svg, 841, 594)
    key = view[:key]
    opts = page.merge('dim_over' => (page['dim_over'] || {})[key] || {},
                      'chain_off' => (page['dim_chain_off'] || {})[key] || {})
    r = AL::DimensionEngine.draw(cv, view, 50.0, 200.0, 120.0, opts)
    [r['segs'], cv.svg]
  end

  def visible(segs, chain)
    segs.select { |d| d['chain'] == chain && !d['hidden'] && !d['deleted'] }
  end
end

class TestDimBulk < Minitest::Test
  def test_mat_cat_nhieu_tang_co_du_chuoi
    segs, = BK.draw
    assert_operator BK.visible(segs, 'left').length, :>=, 1
    assert_operator BK.visible(segs, 'right').length, :>=, 9, 'chuỗi phải đo từng tầng / sàn'
    assert_operator BK.visible(segs, 'top1').length, :>=, 3
  end

  # Mục tiêu: "Ẩn toàn bộ DIM bên phải" -> mọi DIM tự động phía phải biến mất, chuỗi khác giữ nguyên
  def test_an_toan_bo_ben_phai
    base, = BK.draw
    segs, svg = BK.draw('dim_chain_off' => { 'sec:A' => { 'right' => 'hidden' } })
    assert_empty BK.visible(segs, 'right')
    assert(segs.select { |d| d['chain'] == 'right' }.all? { |d| d['hidden'] && d['bulk'] == 'hidden' && !d['user_modified'] })
    %w[left top1 top2].each { |c| assert_equal BK.visible(base, c).length, BK.visible(segs, c).length, c }
    refute_match(/data-chain="right"[^>]*>\s*<g class="dim"/m, svg)
    ids = base.select { |d| d['chain'] == 'right' }.map { |d| d['id'] }
    svg.scan(/<g class="dim" data-key="sec:A" data-id="([^"]+)"/).flatten.each { |id| refute_includes ids, id }
  end

  def test_xoa_ben_trai_khong_dong_ben_phai
    segs, = BK.draw('dim_chain_off' => { 'sec:A' => { 'left' => 'deleted' } })
    assert(segs.select { |d| d['chain'] == 'left' }.all? { |d| d['deleted'] })
    refute_empty BK.visible(segs, 'right')
  end

  # Dựng lại / model đổi (thêm tầng -> đoạn mới) vẫn ẩn: lưu theo chuỗi, không theo từng đoạn
  def test_model_doi_doan_moi_van_an
    v = BK.house
    v[:part_breaks] = [v[:part_breaks][0], v[:part_breaks][1] + [2000, 2120]]
    segs, = BK.draw({ 'dim_chain_off' => { 'sec:A' => { 'right' => 'hidden' } } }, v)
    assert_empty BK.visible(segs, 'right')
  end

  # Đoạn đang khóa giữ nguyên; đoạn đã tách / dời vẫn thuộc chuỗi phải (không theo vị trí màn hình)
  def test_khoa_giu_nguyen_doan_tach_van_an
    base, = BK.draw
    ids = base.select { |d| d['chain'] == 'right' }.map { |d| d['id'] }
    over = { 'sec:A' => { ids[0] => { 'locked' => true }, ids[1] => { 'off' => -60.0 } } }
    segs, = BK.draw('dim_over' => over, 'dim_chain_off' => { 'sec:A' => { 'right' => 'hidden' } })
    vis = BK.visible(segs, 'right').map { |d| d['id'] }
    assert_equal [ids[0]], vis
    d1 = segs.find { |d| d['id'] == ids[1] }
    assert d1['hidden']
    assert d1['user_modified'], 'chỉnh sửa riêng của đoạn được giữ để khôi phục'
  end

  def test_lam_sach_du_lieu
    c = AL::DimEdit.clean_chain_off('sec:A' => { 'right' => 'hidden', 'bottom' => 'hidden', 'left' => 'xx' }, 'bad key!' => {})
    assert_equal({ 'sec:A' => { 'right' => 'hidden' } }, c)
    pg = AL::ProjectStore.clean_page('id' => 'p1', 'dim_chain_off' => { 'front' => { 'left' => 'deleted' } },
                                     'dim_trash' => { 'front' => [{ 'id' => 'm1', 'a' => [0, 0], 'b' => [0, 100], 'axis' => 'v', 'side' => 'r', 'bulk' => 'bk1' }] })
    assert_equal({ 'front' => { 'left' => 'deleted' } }, pg['dim_chain_off'])
    assert_equal 'bk1', pg['dim_trash']['front'][0]['bulk']
  end

  # Toàn trang thật (PageBuild): chuỗi phải mặt đứng ẩn; DIM thủ công không bị đụng; hình khác không ảnh hưởng
  def test_trang_that_khong_dung_dim_thu_cong
    md = { 'front' => [{ 'id' => 'f1', 'a' => [1200, 0], 'b' => [1200, 2000], 'axis' => 'v', 'side' => 'r', 'off' => 20 }] }
    pb, = MD.run(md, 'dim_chain_off' => { 'front' => { 'right' => 'hidden' } })
    i = MD.info(pb)
    right = i['dims']['front'].select { |d| d['origin'] == 'auto' && d['chain'] == 'right' }
    refute_empty right
    assert(right.all? { |d| d['hidden'] })
    man = i['dims']['front'].find { |d| d['origin'] == 'manual' }
    refute man['hidden'], 'DIM thủ công vẫn hiện'
    assert_includes pb.outputs[0][0], 'data-id="f1"'
  end
end
