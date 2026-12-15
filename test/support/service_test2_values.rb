# frozen_string_literal: true

require "numo/narray"
require_relative "test_vectors"
require_relative "multidim_util"

# Port of the ServiceTest2_* value fill/verify helpers of the core's
# test/python/RobotRaconteurTest/ServiceTest2.py (TestService3 pods,
# namedarrays and teststruct3). Used by the client tests and the services.
#
# Ruby representations (see lib/robotraconteur/values.rb):
#   testpod1/testpod2 value      a Pod object (Python: 1-element pod array)
#   pod[] / pod[N-]              Array of pods
#   pod[*] / pod[M,N] value      RobotRaconteur::PodMultiDimArray
#   transform value              NamedArrayValue
#   transform[] / transform[*]   NamedArrayArray (dims set for [*])
#
# node is a RobotRaconteurNode, obj a client stub (pulled types) or nil (the
# node's registered types).
module RRTest
  module ServiceTest2Values
    TS3 = "com.robotraconteur.testing.TestService3"

    class SeqGen
      DOUBLE_CONSTANTS = RRTest.get_test_vector("seq.double_constants", "double").freeze
      UINT32_CONSTANTS = RRTest.get_test_vector("seq.uint32_constants", "uint32").freeze

      def initialize(seed)
        @counter = seed % 7823
        @step = (seed % 17) + 7
      end

      def get_double
        @counter += @step
        DOUBLE_CONSTANTS[@counter % DOUBLE_CONSTANTS.size]
      end

      def get_uint32
        @counter += @step
        UINT32_CONSTANTS[@counter % UINT32_CONSTANTS.size]
      end

      def get_int8
        @counter += @step
        (@counter % 0xFF) - 128
      end
    end

    class VerifyError < StandardError; end

    module_function

    def check(cond, msg)
      raise VerifyError, msg unless cond
    end

    def flat_values(a)
      a.is_a?(Numo::NArray) ? a.to_a.flatten : Array(a).flatten
    end

    # -- numeric arrays

    def create_double_array(gen, len)
      Numo::DFloat.cast(Array.new(len) { gen.get_double })
    end

    # a: Numo array (any shape, compared in column-major order) or Array
    def verify_double_array(gen, a, len)
      v = a.is_a?(Numo::NArray) && a.ndim > 1 ? a.transpose.to_a.flatten : flat_values(a)
      check(v.size == len, "double array length #{v.size} != #{len}")
      v.each { |d| check(gen.get_double == d, "double array value mismatch") }
    end

    def create_uint32_array(gen, len)
      Array.new(len) { gen.get_uint32 }
    end

    def verify_uint32_array(gen, a, len)
      v = flat_values(a)
      check(v.size == len, "uint32 array length #{v.size} != #{len}")
      v.each { |d| check(gen.get_uint32 == d, "uint32 array value mismatch") }
    end

    def create_int8_array(gen, len)
      Numo::Int8.cast(Array.new(len) { gen.get_int8 })
    end

    def verify_int8_array(gen, a, len)
      v = flat_values(a)
      check(v.size == len, "int8 array length #{v.size} != #{len}")
      v.each { |d| check(gen.get_int8 == d, "int8 array value mismatch") }
    end

    # -- pods

    def fill_testpod1(node, seed, obj)
      gen = SeqGen.new(seed)
      s = node.new_structure("#{TS3}.testpod1", obj)
      s.d1 = gen.get_double
      s.d2 = create_double_array(gen, 6)
      s.d3 = create_double_array(gen, gen.get_uint32 % 6)
      s.d4 = RRTest::MultiDim.from_column_major(create_double_array(gen, 9), [3, 3])
      s.s1 = fill_testpod2(node, gen.get_uint32, obj)
      s.s2 = create_testpod2_array(node, gen, 8, obj)
      s.s3 = create_testpod2_array(node, gen, gen.get_uint32 % 9, obj)
      s.s4 = RobotRaconteur::PodMultiDimArray.new([2, 4], create_testpod2_array(node, gen, 8, obj))
      s.t1 = fill_transform(node, gen.get_uint32, obj)
      s.t2 = create_transform_array_gen(node, gen, 4, obj)
      t3_len = gen.get_uint32 % 15
      s.t3 = create_transform_array_gen(node, gen, t3_len, obj)
      t4 = create_transform_array_gen(node, gen, 8, obj)
      s.t4 = RobotRaconteur::NamedArrayArray.new(t4.value_class, t4.data, [2, 4])
      s
    end

    # transform array whose elements are filled from seeds drawn from gen
    def create_transform_array_gen(node, gen, len, obj)
      cls = node.get_namedarray_type("#{TS3}.transform", obj)
      a = RobotRaconteur::NamedArrayArray.zeros(cls, len)
      len.times { |i| a[i] = fill_transform(node, gen.get_uint32, obj) }
      a
    end

    def verify_testpod1(s, seed)
      check(!s.nil?, "testpod1 is nil")
      gen = SeqGen.new(seed)
      check(s.d1 == gen.get_double, "testpod1.d1 mismatch")
      verify_double_array(gen, s.d2, 6)
      verify_double_array(gen, s.d3, gen.get_uint32 % 6)
      verify_double_array(gen, s.d4, 9)
      verify_testpod2(s.s1, gen.get_uint32)
      verify_testpod2_array(gen, s.s2, 8)
      verify_testpod2_array(gen, s.s3, gen.get_uint32 % 9)
      check(!s.s4.is_a?(RobotRaconteur::PodMultiDimArray) || s.s4.dims == [2, 4], "testpod1.s4 dims")
      verify_testpod2_array(gen, s.s4, 8)
      verify_transform(s.t1, gen.get_uint32)
      4.times { |i| verify_transform(s.t2[i], gen.get_uint32) }
      t3_len = gen.get_uint32 % 15
      check(s.t3.size == t3_len, "testpod1.t3 length #{s.t3.size} != #{t3_len}")
      t3_len.times { |i| verify_transform(s.t3[i], gen.get_uint32) }
      check(s.t4.size == 8 && (s.t4.dims.nil? || s.t4.dims == [2, 4]), "testpod1.t4 size")
      s.t4.each { |x| verify_transform(x, gen.get_uint32) }
    end

    def fill_testpod2(node, seed, obj)
      gen = SeqGen.new(seed)
      s = node.new_structure("#{TS3}.testpod2", obj)
      s.i1 = gen.get_int8
      s.i2 = create_int8_array(gen, 15)
      s.i3 = create_int8_array(gen, gen.get_uint32 % 15)
      s
    end

    def verify_testpod2(s, seed)
      check(!s.nil?, "testpod2 is nil")
      gen = SeqGen.new(seed)
      check(s.i1 == gen.get_int8, "testpod2.i1 mismatch")
      verify_int8_array(gen, s.i2, 15)
      verify_int8_array(gen, s.i3, gen.get_uint32 % 15)
    end

    def create_testpod1_array(node, len, seed, obj)
      gen = SeqGen.new(seed)
      Array.new(len) { fill_testpod1(node, gen.get_uint32, obj) }
    end

    def verify_testpod1_array(v, len, seed)
      gen = SeqGen.new(seed)
      check(v.size == len, "testpod1 array length #{v.size} != #{len}")
      len.times { |i| verify_testpod1(v[i], gen.get_uint32) }
    end

    def create_testpod2_array(node, gen, len, obj)
      Array.new(len) { fill_testpod2(node, gen.get_uint32, obj) }
    end

    def verify_testpod2_array(gen, v, len)
      v = v.array if v.is_a?(RobotRaconteur::PodMultiDimArray)
      check(v.size == len, "testpod2 array length #{v.size} != #{len}")
      len.times { |i| verify_testpod2(v[i], gen.get_uint32) }
    end

    def create_testpod1_multidimarray(node, m, n, seed, obj)
      gen = SeqGen.new(seed)
      RobotRaconteur::PodMultiDimArray.new([m, n], Array.new(m * n) { fill_testpod1(node, gen.get_uint32, obj) })
    end

    def verify_testpod1_multidimarray(v, m, n, seed)
      check(v.is_a?(RobotRaconteur::PodMultiDimArray), "expected a PodMultiDimArray, got #{v.class}")
      check(v.dims == [m, n], "pod multidimarray dims #{v.dims.inspect} != #{[m, n].inspect}")
      verify_testpod1_array(v.array, m * n, seed)
    end

    # -- teststruct3

    def fill_teststruct3(node, seed, obj)
      vv = RobotRaconteur::VarValue
      o = node.new_structure("#{TS3}.teststruct3", obj)
      gen = SeqGen.new(seed)
      o.s1 = fill_testpod1(node, gen.get_uint32, obj)
      s2_seed = gen.get_uint32
      o.s2 = create_testpod1_array(node, s2_seed % 17, s2_seed, obj)
      o.s3 = create_testpod1_array(node, 11, gen.get_uint32, obj)
      s4_seed = gen.get_uint32
      o.s4 = create_testpod1_array(node, s4_seed % 16, s4_seed, obj)
      o.s5 = create_testpod1_multidimarray(node, 3, 3, gen.get_uint32, obj)
      s6_seed = gen.get_uint32
      o.s6 = create_testpod1_multidimarray(node, s6_seed % 6, s6_seed % 3, s6_seed, obj)
      o.s7 = [fill_testpod1(node, gen.get_uint32, obj)]
      o.s8 = [create_testpod1_array(node, 2, gen.get_uint32, obj),
              create_testpod1_array(node, 4, gen.get_uint32, obj)]
      o.s9 = [create_testpod1_multidimarray(node, 2, 3, gen.get_uint32, obj),
              create_testpod1_multidimarray(node, 4, 5, gen.get_uint32, obj)]
      s10 = fill_testpod1(node, gen.get_uint32, obj)
      o.s10 = vv.new(s10, "#{TS3}.testpod1[]")
      o.s11 = vv.new(create_testpod1_array(node, 3, gen.get_uint32, obj), "#{TS3}.testpod1[]")
      o.s12 = vv.new(create_testpod1_multidimarray(node, 2, 2, gen.get_uint32, obj), "#{TS3}.testpod1[*]")
      s13 = fill_testpod1(node, gen.get_uint32, obj)
      o.s13 = vv.new([s13], "#{TS3}.testpod1[]{list}")
      s14 = vv.new([], "#{TS3}.testpod1[]{list}")
      s14.data << create_testpod1_array(node, 3, gen.get_uint32, obj)
      s14.data << create_testpod1_array(node, 5, gen.get_uint32, obj)
      o.s14 = s14
      s15 = vv.new([], "#{TS3}.testpod1[*]{list}")
      s15.data << create_testpod1_multidimarray(node, 7, 2, gen.get_uint32, obj)
      s15.data << create_testpod1_multidimarray(node, 5, 1, gen.get_uint32, obj)
      o.s15 = s15

      o.t1 = fill_transform(node, gen.get_uint32, obj)
      o.t2 = create_transform_array(node, 4, gen.get_uint32, obj)
      o.t3 = create_transform_multidimarray(node, 2, 4, gen.get_uint32, obj)
      o.t4 = vv.new(create_transform_array(node, 10, gen.get_uint32, obj), "#{TS3}.transform[]")
      o.t5 = vv.new(create_transform_multidimarray(node, 6, 5, gen.get_uint32, obj), "#{TS3}.transform[*]")
      o.t6 = [fill_transform(node, gen.get_uint32, obj)]
      o.t7 = [create_transform_array(node, 4, gen.get_uint32, obj),
              create_transform_array(node, 4, gen.get_uint32, obj)]
      o.t8 = [create_transform_multidimarray(node, 2, 4, gen.get_uint32, obj),
              create_transform_multidimarray(node, 2, 4, gen.get_uint32, obj)]
      o.t9 = vv.new([fill_transform(node, gen.get_uint32, obj)], "#{TS3}.transform{list}")
      o.t10 = vv.new([create_transform_array(node, 3, gen.get_uint32, obj),
                      create_transform_array(node, 5, gen.get_uint32, obj)], "#{TS3}.transform[]{list}")
      o.t11 = vv.new([create_transform_multidimarray(node, 7, 2, gen.get_uint32, obj),
                      create_transform_multidimarray(node, 5, 1, gen.get_uint32, obj)], "#{TS3}.transform[*]{list}")
      o
    end

    def verify_teststruct3(v, seed)
      check(!v.nil?, "teststruct3 is nil")
      gen = SeqGen.new(seed)

      verify_testpod1(v.s1, gen.get_uint32)
      s2_seed = gen.get_uint32
      verify_testpod1_array(v.s2, s2_seed % 17, s2_seed)
      verify_testpod1_array(v.s3, 11, gen.get_uint32)
      s4_seed = gen.get_uint32
      verify_testpod1_array(v.s4, s4_seed % 16, s4_seed)
      verify_testpod1_multidimarray(v.s5, 3, 3, gen.get_uint32)
      s6_seed = gen.get_uint32
      verify_testpod1_multidimarray(v.s6, s6_seed % 6, s6_seed % 3, s6_seed)

      check(!v.s7.nil? && v.s7.size == 1, "teststruct3.s7")
      verify_testpod1(v.s7[0], gen.get_uint32)

      check(!v.s8.nil? && v.s8.size == 2, "teststruct3.s8")
      verify_testpod1_array(v.s8[0], 2, gen.get_uint32)
      verify_testpod1_array(v.s8[1], 4, gen.get_uint32)

      check(!v.s9.nil? && v.s9.size == 2, "teststruct3.s9")
      verify_testpod1_multidimarray(v.s9[0], 2, 3, gen.get_uint32)
      verify_testpod1_multidimarray(v.s9[1], 4, 5, gen.get_uint32)

      verify_testpod1(v.s10.data[0], gen.get_uint32)
      verify_testpod1_array(v.s11.data, 3, gen.get_uint32)
      verify_testpod1_multidimarray(v.s12.data, 2, 2, gen.get_uint32)

      check(!v.s13.nil?, "teststruct3.s13")
      verify_testpod1(v.s13.data[0].data[0], gen.get_uint32)

      check(!v.s14.nil?, "teststruct3.s14")
      v14 = v.s14.data
      check(v14.size == 2, "teststruct3.s14 length")
      verify_testpod1_array(v14[0].data, 3, gen.get_uint32)
      verify_testpod1_array(v14[1].data, 5, gen.get_uint32)

      check(!v.s15.nil?, "teststruct3.s15")
      v15 = v.s15.data
      check(v15.size == 2, "teststruct3.s15 length")
      verify_testpod1_multidimarray(v15[0].data, 7, 2, gen.get_uint32)
      verify_testpod1_multidimarray(v15[1].data, 5, 1, gen.get_uint32)

      verify_transform(v.t1, gen.get_uint32)
      verify_transform_array(v.t2, 4, gen.get_uint32)
      verify_transform_multidimarray(v.t3, 2, 4, gen.get_uint32)

      verify_transform_array(v.t4.data, 10, gen.get_uint32)
      verify_transform_multidimarray(v.t5.data, 6, 5, gen.get_uint32)

      check(v.t6.size == 1, "teststruct3.t6 length")
      verify_transform(v.t6[0], gen.get_uint32)

      check(v.t7.size == 2, "teststruct3.t7 length")
      verify_transform_array(v.t7[0], 4, gen.get_uint32)
      verify_transform_array(v.t7[1], 4, gen.get_uint32)

      check(v.t8.size == 2, "teststruct3.t8 length")
      verify_transform_multidimarray(v.t8[0], 2, 4, gen.get_uint32)
      verify_transform_multidimarray(v.t8[1], 2, 4, gen.get_uint32)

      t9 = v.t9.data
      check(t9.size == 1, "teststruct3.t9 length")
      verify_transform(t9[0].data[0], gen.get_uint32)

      t10 = v.t10.data
      check(t10.size == 2, "teststruct3.t10 length")
      verify_transform_array(t10[0].data, 3, gen.get_uint32)
      verify_transform_array(t10[1].data, 5, gen.get_uint32)

      t11 = v.t11.data
      check(t11.size == 2, "teststruct3.t11 length")
      verify_transform_multidimarray(t11[0].data, 7, 2, gen.get_uint32)
      verify_transform_multidimarray(t11[1].data, 5, 1, gen.get_uint32)
    end

    # -- namedarrays

    def fill_transform(node, seed, obj)
      gen = SeqGen.new(seed)
      cls = node.get_namedarray_type("#{TS3}.transform", obj)
      cls.from_data(Numo::DFloat.cast(Array.new(7) { gen.get_double }))
    end

    # s: a transform value (or a one element transform array)
    def verify_transform(s, seed)
      gen = SeqGen.new(seed)
      d = case s
          when RobotRaconteur::NamedArrayValue then s.to_numo
          when RobotRaconteur::NamedArrayArray then s.data
          else s
          end
      v = flat_values(d)
      expected = Array.new(7) { gen.get_double }
      check(v.size == 7, "transform has #{v.size} values")
      v.zip(expected).each do |x, y|
        check(x == y || (x - y).abs <= 1e-7 * y.abs, "transform value #{x} != #{y}")
      end
    end

    def create_transform_array(node, len, seed, obj)
      gen = SeqGen.new(seed)
      create_transform_array_gen(node, gen, len, obj)
    end

    def verify_transform_array(v, len, seed)
      gen = SeqGen.new(seed)
      check(v.size == len, "transform array length #{v.size} != #{len}")
      len.times { |i| verify_transform(v[i], gen.get_uint32) }
    end

    def create_transform_multidimarray(node, m, n, seed, obj)
      a = create_transform_array(node, m * n, seed, obj)
      RobotRaconteur::NamedArrayArray.new(a.value_class, a.data, [m, n])
    end

    def verify_transform_multidimarray(v, m, n, seed)
      check(v.is_a?(RobotRaconteur::NamedArrayArray), "expected a NamedArrayArray, got #{v.class}")
      check(v.dims == [m, n], "namedarray multidimarray dims #{v.dims.inspect} != #{[m, n].inspect}")
      gen = SeqGen.new(seed)
      v.each.to_a.each { |x| verify_transform(x, gen.get_uint32) }
      check(v.size == m * n, "namedarray multidimarray size")
    end
  end
end
