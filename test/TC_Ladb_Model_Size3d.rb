require 'testup/testcase'

require_relative '../src/ladb_opencutlist/ruby/model/geom/size3d'

class TC_Ladb_Model_Size3d < TestUp::TestCase

  def test_hash_consistent_with_tolerant_equality

    # Widths of a part and its mirrored copy, read on a real model : equal
    # within SketchUp's tolerance, different as raw floats
    a = Ladb::OpenCutList::Size3d.new(93.26771653543301, 22.638158516275297, 0.62992125984322911)
    b = Ladb::OpenCutList::Size3d.new(93.26771653543301, 22.638158516275301, 0.62992125984322911)

    assert(a.eql?(b), 'sizes should be eql')
    assert_equal(a.hash, b.hash, 'eql sizes should share their hash')
    assert_equal(1, [ a, b ].group_by { |size| size }.size, 'group_by should merge eql sizes')
    assert_equal(1, { a => true, b => true }.size, 'Hash should merge eql keys')

  end

  def test_hash_includes_thickness

    a = Ladb::OpenCutList::Size3d.new(10, 5, 1)
    b = Ladb::OpenCutList::Size3d.new(10, 5, 2)

    assert(!a.eql?(b), 'sizes should differ')
    assert(a.hash != b.hash, 'thickness should take part in the hash')

  end

  def test_hash_distinguishes_axes_order

    a = Ladb::OpenCutList::Size3d.new(10, 5, 1)
    b = Ladb::OpenCutList::Size3d.new(5, 10, 1)

    assert(a.hash != b.hash, 'length and width should not commute in the hash')

  end

end
