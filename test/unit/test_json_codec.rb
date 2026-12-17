# frozen_string_literal: true

require_relative "../test_helper"
require "json"

# JsonCodec: port of the core's test/python/RobotRaconteurTest/test_json_codec.py.
# The pulled-types test (a codec for a client) is in test/interop, against the
# C++ test server: the Ruby binding has only the node singleton.
class TestJsonCodec < Minitest::Test
  include RobotRaconteur
  NS = "experimental.json_rb_test"
  ROBDEF = <<~ROBDEF
    service experimental.json_rb_test
    stdver 0.10

    enum testenum
        a = 1,
        b = 5
    end

    namedarray vec3
        field double x
        field double y
        field double z
    end

    pod testpod
        field double a
        field int32[3] b
        field vec3 v
    end

    struct teststruct
        field string s
        field double[] d
        field int32 i
        field testenum e
        field vec3 v
        field testpod p
        field varvalue vv
        field teststruct{list} children
        field string{int32} m
    end

    object testobj
        property double p
    end
  ROBDEF

  def setup
    RRTestHelper.register(ROBDEF)
  end

  def node = RobotRaconteurNode.s

  # Encodes value as a plain value and as a document; returns [json, value
  # decoded from the plain value, value decoded from the document]
  def roundtrip(value, type)
    codec = JsonCodec.new
    j = codec.encode_value(value, type)
    JSON.parse(j, quirks_mode: true)
    v2 = codec.decode_value(j, type)
    doc = codec.encode_document(value, type)
    assert_equal type, JSON.parse(doc)["$type"]
    v3, t3 = codec.decode_document(doc)
    assert_equal type, t3
    [j, v2, v3]
  end

  def test_json_numbers
    j, v2, v3 = roundtrip(1.5, "double")
    assert_equal "1.5", j
    assert_equal [1.5, 1.5], [v2, v3]

    a = Numo::Int32[1, 2, 3]
    j, v2, v3 = roundtrip(a, "int32[]")
    assert_equal "[1,2,3]", j
    assert_kind_of Numo::Int32, v2
    assert_equal [1, 2, 3], v2.to_a
    assert_equal [1, 2, 3], v3.to_a

    _, v2, = roundtrip(Numo::DFloat[1.0, 2.5], "double[2]")
    assert_equal [1.0, 2.5], v2.to_a

    c = Numo::DComplex[Complex(1, 2), Complex(3, -4)]
    _, v2, = roundtrip(c, "cdouble[]")
    assert_equal c.to_a, v2.to_a

    _, v2, = roundtrip(true, "bool")
    assert_equal true, v2

    _, v2, = roundtrip(-(2**63), "int64")
    assert_equal(-(2**63), v2)

    m = Numo::DFloat.new(2, 3).seq
    _, v2, v3 = roundtrip(m, "double[*]")
    assert_equal [2, 3], v2.shape
    assert_equal m.to_a, v2.to_a
    assert_equal m.to_a, v3.to_a
  end

  def test_json_strings_containers
    # Non-ASCII text, as UTF-8 JSON
    s = "hello é 日本"
    j, v2, = roundtrip(s, "string")
    assert_equal s, v2
    assert_equal Encoding::UTF_8, j.encoding
    assert_equal Encoding::UTF_8, v2.encoding

    _, v2, = roundtrip(%w[a b], "string{list}")
    assert_equal %w[a b], v2

    _, v2, = roundtrip({ 1 => "a", 5 => "b" }, "string{int32}")
    assert_equal({ 1 => "a", 5 => "b" }, v2)

    _, v2, = roundtrip({ "k" => Numo::DFloat[1.0] }, "double[]{string}")
    assert_equal [1.0], v2["k"].to_a

    _, v2, v3 = roundtrip(nil, "string{list}")
    assert_nil v2
    assert_nil v3
  end

  def test_json_named_types
    _, v2, = roundtrip(5, "#{NS}.testenum")
    assert_equal 5, v2

    va = node.new_namedarray_array("#{NS}.vec3", 2)
    va[1] = node.new_structure("#{NS}.vec3", x: 2.0)
    _, v2, = roundtrip(va, "#{NS}.vec3[]")
    assert_equal 2.0, v2[1].x

    p = node.new_structure("#{NS}.testpod")
    p.a = 3.0
    p.b = [1, 2, 3]
    _, v2, = roundtrip(p, "#{NS}.testpod")
    assert_equal 3.0, v2.a
    assert_equal [1, 2, 3], v2.b.to_a

    s = new_teststruct("abc")
    s.d = Numo::DFloat[1.0, 2.0]
    s.i = 7
    s.e = 5
    s.vv = VarValue.new(Numo::UInt8[4, 5], "uint8[]")
    s.children = [new_teststruct("child")]
    s.m = { 2 => "two" }
    _, v2, v3 = roundtrip(s, "#{NS}.teststruct")
    [v2, v3].each do |v|
      assert_equal "abc", v.s
      assert_equal [1.0, 2.0], v.d.to_a
      assert_equal 7, v.i
      assert_equal 5, v.e
      assert_equal "uint8[]", v.vv.datatype
      assert_equal [4, 5], v.vv.data.to_a
      assert_equal "child", v.children[0].s
      assert_nil v.children[0].vv
      assert_equal({ 2 => "two" }, v.m)
    end
  end

  def new_teststruct(str)
    s = node.new_structure("#{NS}.teststruct")
    s.s = str
    s.d = Numo::DFloat[]
    s.i = 0
    s.e = 1
    s.v = node.new_structure("#{NS}.vec3")
    s.p = node.new_structure("#{NS}.testpod")
    s
  end

  def test_json_varvalue
    # The root type must be concrete: a varvalue is encoded with the type of its data
    vv = VarValue.new(Numo::DFloat[1.0, 2.0], "double[]")
    assert_raises(InvalidArgumentException) { JsonCodec.new.encode_value(vv, "varvalue") }
    _, v2, = roundtrip(vv.data, vv.datatype)
    assert_equal [1.0, 2.0], v2.to_a

    # varvalue fields of structures are encoded with their type
    s = new_teststruct("x")
    s.vv = VarValue.new("x", "string")
    _, v2, = roundtrip(s, "#{NS}.teststruct")
    assert_equal "string", v2.vv.datatype
    assert_equal "x", v2.vv.data
  end

  def test_json_options
    a = Numo::DFloat[1.0, 2.0, 3.0]
    codec = JsonCodec.new
    assert_same node, codec.node
    refute codec.use_base64
    assert_equal(-1, codec.base64_array_length_threshold)
    assert_equal(-1, codec.indent)
    refute codec.embed_service_definitions

    codec.use_base64 = true
    assert codec.use_base64
    j = codec.encode_value(a, "double[]")
    assert_includes j, "$b64value"
    assert_equal a.to_a, codec.decode_value(j, "double[]").to_a
    codec.use_base64 = false
    codec.base64_array_length_threshold = 2
    assert_equal 2, codec.base64_array_length_threshold
    assert_includes codec.encode_value(a, "double[]"), "$b64value"
    codec.base64_array_length_threshold = 3
    refute_includes codec.encode_value(a, "double[]"), "$b64value"
    codec.indent = 2
    assert_equal 2, codec.indent
    assert_includes codec.encode_document(a, "double[]"), "\n"
    codec.indent = -1

    refute JSON.parse(codec.encode_document(5, "#{NS}.testenum")).key?("$robotraconteur-robdef")
    codec.embed_service_definitions = true
    assert codec.embed_service_definitions
    assert JSON.parse(codec.encode_document(5, "#{NS}.testenum")).key?("$robotraconteur-robdef")

    # A definition added to the codec, as text or ServiceDefinition
    codec.add_service_definition("service experimental.json_rb_only\nstdver 0.10\n" \
                                 "struct s2\n    field double x\nend\n")
    d = Native::ServiceDefinition.new
    d.FromString("service experimental.json_rb_only2\nstdver 0.10\n")
    codec.add_service_definition(d)
    el = codec.decode_message_element(
      codec.encode_message_element(node.pack_message_element(Numo::DFloat[1.0], "double[]"))
    )
    assert_equal "value", el.ElementName
  end

  def test_json_wrapped_codec
    codec = Native::WrappedJsonCodec.new(node.native)
    el = node.pack_message_element(Numo::DFloat[1.0, 2.0], "double[]")
    assert_equal "[1.0,2.0]", codec.EncodeValue(el, "double[]")
    el2 = codec.DecodeValue("[1.0,2.0]", "double[]", "myname")
    assert_equal "myname", el2.ElementName
    doc = codec.DecodeDocument(codec.EncodeDocument(el, "double[]"))
    assert_equal "double[]", doc.type
    assert_equal "value", doc.value.ElementName

    j = codec.EncodeMessageElement(el)
    el3 = codec.DecodeMessageElement(j)
    assert_equal j, codec.EncodeMessageElement(el3)

    codec.SetIndent(0)
    assert_equal 0, codec.GetIndent
  end

  def test_json_errors
    codec = JsonCodec.new
    assert_raises(InvalidArgumentException) { codec.decode_value("[1,", "double[]") }
    assert_raises(InvalidArgumentException) { codec.decode_value('"abc"', "double[]") }
    # Python raises ServiceDefinitionException; the Ruby packer's type lookup
    # raises ServiceException for an unknown service type
    assert_raises(ServiceException) { codec.encode_value(1, "experimental.not_registered.S") }
    assert_raises(TypeError) { codec.decode_value(1, "double") }
    assert_raises(TypeError) { codec.encode_value(1, :double) }
    assert_raises(TypeError) { codec.decode_document(nil) }
  end
end
