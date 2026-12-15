# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/test_vectors"

# Pod fields that are fixed multidim pod / namedarray arrays are packed as
# flat arrays (as the C++ PodStub does), and variable length pod / namedarray
# fields of pods default to empty arrays.
class TestPodFields < Minitest::Test
  include RobotRaconteur
  TS3 = "com.robotraconteur.testing.TestService3"

  def setup
    names = %w[TestService1 TestService2 TestService3].map { |s| "com.robotraconteur.testing.#{s}" }
    RRTestHelper.register(names.map { |n| File.read(File.join(RRTest::ROBDEF_DIR, "#{n}.robdef")) })
    @ctx = RobotRaconteur.node_type_context
    @ti = TypeInfo.from_type_string("#{TS3}.testpod1")
  end

  def pod_field(el, name)
    pod = Native.rrrb_element_nested(Native.rrrb_element_nested(el).Elements.to_a[0])
    pod.Elements.to_a.find { |e| e.ElementName == name }
  end

  def test_defaults_round_trip
    p1 = RRN.new_structure("#{TS3}.testpod1")
    assert_equal [], p1.s3
    assert_equal 0, p1.t3.size
    assert_equal [2, 4], p1.s4.dims
    assert_equal [2, 4], p1.t4.dims
    el = Pack.pack("v", p1, @ti, @ctx)
    v = Pack.unpack(el, @ti, @ctx)
    assert_equal p1, v
  end

  def test_multidim_fields_are_flat
    p1 = RRN.new_structure("#{TS3}.testpod1")
    pod2 = RRN.get_pod_type("#{TS3}.testpod2")
    p1.s4 = PodMultiDimArray.new([2, 4], Array.new(8) { |i| pod2.new(i1: i) })
    p1.t4.data[true, 0] = Numo::DFloat.new(8).seq
    el = Pack.pack("v", p1, @ti, @ctx)
    assert_equal DataTypes::POD_ARRAY, pod_field(el, "s4").ElementType
    assert_equal DataTypes::NAMEDARRAY_ARRAY, pod_field(el, "t4").ElementType
    v = Pack.unpack(el, @ti, @ctx)
    assert_equal (0...8).to_a, v.s4.array.map(&:i1)
    assert_equal (0...8).map(&:to_f), v.t4.data[true, 0].to_a
    assert_equal [2, 4], v.t4.dims
    p1.s4 = PodMultiDimArray.new([2, 3], Array.new(6) { pod2.new })
    assert_raises(DataTypeException) { Pack.pack("v", p1, @ti, @ctx) }
  end
end
