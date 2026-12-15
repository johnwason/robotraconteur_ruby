# frozen_string_literal: true

require_relative "../test_helper"

class TestPack < Minitest::Test
  include RobotRaconteur
  SVC = "com.robotraconteur.rrtest.pack"
  ROBDEF = <<~ROBDEF
    service com.robotraconteur.rrtest.pack
    stdver 0.10

    enum Color
      red = 1,
      green,
      blue = -5
    end

    struct S2
      field string name
    end

    struct S1
      field double d
      field double[] da
      field double[3,2] dm
      field string s
      field int32{list} il
      field string{string} sm
      field varvalue v
      field S2 s2
      field Color c
    end

    pod P1
      field double a
      field uint8[4] b
      field int32[2,2] m
      field NA1 n
    end

    pod P2
      field P1 p
      field P1[2] pa
    end

    namedarray NA1
      field double x
      field double y
      field double[2] z
    end

    namedarray NA2
      field NA1 n
      field double w
    end

    object O1
      property double p
    end
  ROBDEF

  def setup
    RRTestHelper.register(ROBDEF)
    @ctx = RobotRaconteur.node_type_context
  end

  def ti(decl)
    TypeInfo.parse(decl, SVC)
  end

  def roundtrip(decl, value)
    t = ti(decl)
    el = Pack.pack("value", value, t, @ctx)
    Pack.unpack(el, t, @ctx)
  end

  NUMERIC = {
    "double" => [Numo::DFloat, 1.5], "single" => [Numo::SFloat, 2.5], "int8" => [Numo::Int8, -100],
    "uint8" => [Numo::UInt8, 200], "int16" => [Numo::Int16, -30_000], "uint16" => [Numo::UInt16, 60_000],
    "int32" => [Numo::Int32, -2_000_000_000], "uint32" => [Numo::UInt32, 4_000_000_000],
    "int64" => [Numo::Int64, -(2**62)], "uint64" => [Numo::UInt64, 2**63],
    "cdouble" => [Numo::DComplex, Complex(1.5, -2.5)], "csingle" => [Numo::SComplex, Complex(0.5, 0.25)]
  }.freeze

  def test_numeric_scalars
    NUMERIC.each do |t, (_, v)|
      assert_equal v, roundtrip("#{t} value", v), t
    end
    assert_equal true, roundtrip("bool value", true)
    assert_equal false, roundtrip("bool value", false)
  end

  def test_numeric_arrays
    NUMERIC.each do |t, (cls, v)|
      a = cls.cast([v, v, v])
      r = roundtrip("#{t}[] value", a)
      assert_instance_of cls, r, t
      assert_equal a.to_a, r.to_a, t
      r2 = roundtrip("#{t}[] value", [v, v])
      assert_instance_of cls, r2, t
      assert_equal 2, r2.size
    end
    b = Numo::Bit.cast([1, 0, 1, 1])
    assert_equal [1, 0, 1, 1], roundtrip("bool[] value", b).to_a
    assert_equal 0, roundtrip("double[] value", Numo::DFloat[]).size
  end

  def test_fixed_arrays
    assert_equal [1.0, 2.0, 3.0], roundtrip("double[3] value", [1, 2, 3]).to_a
    assert_equal [1.0, 2.0], roundtrip("double[3-] value", [1, 2]).to_a
    assert_raises(DataTypeException) { roundtrip("double[3] value", [1, 2]) }
    assert_raises(DataTypeException) { roundtrip("double[3-] value", [1, 2, 3, 4]) }
  end

  def test_numeric_range
    assert_raises(DataTypeException) { roundtrip("uint8 value", 256) }
    assert_raises(DataTypeException) { roundtrip("int8[] value", [1, -129]) }
  end

  def test_multidim
    a = Numo::DFloat.new(3, 4, 2).seq
    r = roundtrip("double[*] value", a)
    assert_equal [3, 4, 2], r.shape
    assert_equal a.to_a, r.to_a
    m = Numo::Int32.new(3, 2).seq
    r = roundtrip("int32[3,2] value", m)
    assert_equal m.to_a, r.to_a
    assert_raises(DataTypeException) { roundtrip("int32[3,2] value", Numo::Int32.new(2, 3).seq) }
    c = Numo::DComplex.new(2, 2).seq * Complex(1, 1)
    assert_equal c.to_a, roundtrip("cdouble[*] value", c).to_a
  end

  def test_multidim_column_major_wire
    # Element [i,j] of a 2x3 array is at i + 2*j on the wire
    a = Numo::Int32[[0, 2, 4], [1, 3, 5]]
    el = Pack.pack("value", a, ti("int32[*] value"), @ctx)
    els = Pack.elements_by_name(Pack.nested(el, DataTypes::MULTIDIMARRAY).Elements)
    bin = Native.rrrb_element_binary(els["array"])
    assert_equal [0, 1, 2, 3, 4, 5], bin.unpack("l<*")
  end

  def test_strings
    assert_equal "hello ☃", roundtrip("string value", "hello ☃")
    assert_equal Encoding::UTF_8, roundtrip("string value", "abc").encoding
    assert_equal ["a", "b"], roundtrip("string{list} value", ["a", "b"])
  end

  def test_containers
    assert_equal({ 1 => 2.0, 5 => 3.0 }, roundtrip("double{int32} value", { 1 => 2.0, 5 => 3.0 }))
    assert_equal({ "a" => "x" }, roundtrip("string{string} value", { "a" => "x" }))
    r = roundtrip("double[]{list} value", [[1, 2], Numo::DFloat[3]])
    assert_equal [[1.0, 2.0], [3.0]], r.map(&:to_a)
    assert_nil roundtrip("double{list} value", nil)
  end

  def test_enum
    assert_equal 2, roundtrip("Color value", 2)
    assert_equal(-5, roundtrip("Color value", -5))
  end

  def test_structure
    cls = @ctx.value_class("#{SVC}.S1")
    s = cls.new
    assert_equal 0.0, s.d
    assert_equal [3, 2], s.dm.shape
    assert_equal "", s.s
    assert_nil s.s2
    s.d = 1.25
    s.da = [1, 2, 3]
    s.dm = Numo::DFloat.new(3, 2).seq
    s.s = "str"
    s.il = [1, 2]
    s.sm = { "k" => "v" }
    s.v = VarValue.new("vv", "string")
    s2 = @ctx.value_class("#{SVC}.S2").new(name: "inner")
    s.s2 = s2
    s.c = 1
    r = roundtrip("S1 value", s)
    assert_instance_of cls, r
    assert_equal 1.25, r.d
    assert_equal [1.0, 2.0, 3.0], r.da.to_a
    assert_equal s.dm.to_a, r.dm.to_a
    assert_equal({ "k" => "v" }, r.sm)
    assert_equal VarValue.new("vv", "string"), r.v
    assert_equal "inner", r.s2.name
    assert_equal s, r
    assert_nil roundtrip("S1 value", nil)
    assert_equal [s, nil], roundtrip("S1{list} value", [s, nil])
  end

  def test_pod
    p1c = @ctx.value_class("#{SVC}.P1")
    p = p1c.new
    assert_equal 0.0, p.a
    assert_equal [0, 0, 0, 0], p.b.to_a
    assert_equal [2, 2], p.m.shape
    p.a = 3.5
    p.b = [1, 2, 3, 4]
    p.m = Numo::Int32[[1, 2], [3, 4]]
    p.n.x = 7
    r = roundtrip("P1 value", p)
    assert_equal p, r
    assert_equal 7.0, r.n.x
    arr = [p, p1c.new]
    ra = roundtrip("P1[] value", arr)
    assert_equal 2, ra.size
    assert_equal p, ra[0]
    md = PodMultiDimArray.new([2, 1], arr)
    rm = roundtrip("P1[*] value", md)
    assert_equal md, rm
    p2 = @ctx.value_class("#{SVC}.P2").new
    p2.pa[1].a = 9
    r2 = roundtrip("P2 value", p2)
    assert_equal 9.0, r2.pa[1].a
    assert_raises(DataTypeException) { roundtrip("P1[1] value", arr) }
  end

  def test_namedarray
    na1 = @ctx.value_class("#{SVC}.NA1")
    v = na1.new(x: 1, y: 2, z: [3, 4])
    assert_equal [1.0, 2.0, 3.0, 4.0], v.to_numo.to_a
    r = roundtrip("NA1 value", v)
    assert_equal v, r
    assert_equal 2.0, r.y
    na2 = @ctx.value_class("#{SVC}.NA2")
    w = na2.new(w: 5)
    w.n = v
    assert_equal [1.0, 2.0, 3.0, 4.0, 5.0], w.to_numo.to_a
    assert_equal w, roundtrip("NA2 value", w)

    arr = NamedArrayArray.zeros(na1, 3)
    arr[1] = v
    arr.data[2, 0] = 9
    ra = roundtrip("NA1[] value", arr)
    assert_equal arr, ra
    assert_equal [0.0, 1.0, 9.0], ra.field(:x).to_a
    assert_equal [0.0, 1.0, 9.0], ra.x.to_a
    assert_equal 2.0, ra[1].y
    assert_equal [v, v], roundtrip("NA1[] value", [v, v]).to_a
    md = NamedArrayArray.zeros(na1, [2, 2])
    md[1, 1] = v
    rm = roundtrip("NA1[*] value", md)
    assert_equal [2, 2], rm.dims
    assert_equal v, rm[1, 1]
  end

  def test_varvalue
    vals = [
      VarValue.new(Numo::DFloat[1.5], "double[]"), VarValue.new(Numo::Int16[1, 2], "int16[]"),
      VarValue.new("s", "string"), VarValue.new(Numo::DFloat.new(2, 3).seq, "double[*]"),
      VarValue.new({ "a" => VarValue.new(Numo::Int32[1], "int32[]") }, "varvalue{string}"),
      VarValue.new(nil, "varvalue")
    ]
    vals.each do |v|
      r = roundtrip("varvalue value", v)
      if v.data.nil?
        assert_nil r
      else
        assert_equal v, r, v.inspect
      end
    end
    # inferred from the Numo dtype and Ruby class
    { Numo::UInt32[1, 2] => "uint32[]", Numo::SComplex[1] => "csingle[]", "x" => "string",
      2.5 => "double[]", Numo::Int8.new(2, 2).seq => "int8[*]" }.each do |v, t|
      assert_equal t, roundtrip("varvalue value", v).datatype, t
    end
    na = @ctx.value_class("#{SVC}.NA1").new(x: 1)
    assert_equal na, roundtrip("varvalue value", na).data[0]
    p = @ctx.value_class("#{SVC}.P1").new(a: 2)
    assert_equal [p], roundtrip("varvalue value", p).data
    s = @ctx.value_class("#{SVC}.S2").new(name: "z")
    assert_equal s, roundtrip("varvalue value", s).data
  end
end
