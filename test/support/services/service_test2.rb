# frozen_string_literal: true

require "robotraconteur"
require_relative "../test_vectors"
require_relative "../multidim_util"
require_relative "../service_test2_values"
require_relative "service_check"

# Port of the Python test service com.robotraconteur.testing.TestService3
# (test/python/RobotRaconteurTest/ServiceTest2.py of the core): testroot3_impl.
module RRTest
  module ServiceTest2
    TS3 = "com.robotraconteur.testing.TestService3"

    # The ServiceTest2_* fill and verify functions of the Python service, for
    # the node's registered types (see ../service_test2_values.rb, shared
    # with the client tests)
    module Values
      module_function

      V = RRTest::ServiceTest2Values

      def node = RobotRaconteur::RRN
      def fill_testpod1(seed) = V.fill_testpod1(node, seed, nil)
      def verify_testpod1(s, seed) = V.verify_testpod1(s, seed)
      def fill_teststruct3(seed) = V.fill_teststruct3(node, seed, nil)
      def verify_teststruct3(v, seed) = V.verify_teststruct3(v, seed)
      def fill_transform(seed) = V.fill_transform(node, seed, nil)
      def verify_transform(s, seed) = V.verify_transform(s, seed)
      def create_transform_array(len, seed) = V.create_transform_array(node, len, seed, nil)
      def verify_transform_array(v, len, seed) = V.verify_transform_array(v, len, seed)
      def create_transform_multidimarray(m, n, seed) = V.create_transform_multidimarray(node, m, n, seed, nil)
      def verify_transform_multidimarray(v, m, n, seed) = V.verify_transform_multidimarray(v, m, n, seed)
    end

    # testroot3_impl
    class TestRoot3
      include ServiceCheck

      attr_reader :c_m1, :c_m2, :c_m5, :c_m6, :pod_m1, :pod_m2, :namedarray_m1, :namedarray_m2

      def initialize
        @peekwire = nil
        @pokewire = nil
        @peekwire_b = nil
        @pokewire_r = nil
        @timer = nil
        @o5 = Obj5.new

        @c_m1 = RobotRaconteur::ArrayMemory.new(Numo::DComplex.zeros(100))
        @c_m2 = RobotRaconteur::MultiDimArrayMemory.new(Numo::DComplex.zeros(3, 3))
        @c_m5 = RobotRaconteur::ArrayMemory.new(Numo::Bit.zeros(512))
        @c_m6 = RobotRaconteur::MultiDimArrayMemory.new(Numo::Bit.zeros(10, 10))
      end

      def rr_service_object_init(_ctx, _service_path)
        @node = RobotRaconteur::RRN
        @testenum1 = @node.get_enum("#{TS3}.testenum1")
        pod2 = @node.get_pod_type("#{TS3}.testpod2")
        @pod_m1 = RobotRaconteur::PodArrayMemory.new(Array.new(1024) { pod2.new })
        @pod_m2 = RobotRaconteur::PodMultiDimArrayMemory.new(
          RobotRaconteur::PodMultiDimArray.new([3, 3], Array.new(9) { pod2.new })
        )
        transform = @node.get_namedarray_type("#{TS3}.transform")
        @namedarray_m1 = RobotRaconteur::NamedArrayMemory.new(RobotRaconteur::NamedArrayArray.zeros(transform, 512))
        @namedarray_m2 = RobotRaconteur::NamedMultiDimArrayMemory.new(
          RobotRaconteur::NamedArrayArray.zeros(transform, [10, 10])
        )
        @timer = @node.create_timer(0.1) { |ev| timer_handler(ev) }
        @timer.start
      end

      attr_reader :peekwire

      # readonly wire: the skeleton passes a WireBroadcaster
      def peekwire=(v)
        @peekwire = v
        @peekwire_b = v.is_a?(RobotRaconteur::WireBroadcaster) ? v : RobotRaconteur::WireBroadcaster.new(v)
        @peekwire_b.out_value = 56_295_674
      end

      def timer_handler(_ev)
        @peekwire_b.out_value = 56_295_674
      end

      attr_reader :pokewire

      # writeonly wire: the skeleton passes a WireUnicastReceiver
      def pokewire=(v)
        @pokewire = v
        @pokewire_r = v.is_a?(RobotRaconteur::WireUnicastReceiver) ? v : RobotRaconteur::WireUnicastReceiver.new(v)
        # (the Python service prints the values)
        @pokewire_r.in_value_changed.connect { |_val, _ts, _ep| nil }
      end

      def testenum1_prop = @testenum1["anothervalue"]
      def testenum1_prop=(value)
        check(value == @testenum1["hexval1"])
      end

      def testpod1_prop = Values.fill_testpod1(563_921_043)
      def testpod1_prop=(value)
        Values.verify_testpod1(value, 85_932_659)
      end

      def testpod1_func1(s)
        Values.verify_testpod1(s, 29_546_592)
        nil
      end

      def testpod1_func2 = Values.fill_testpod1(95_836_295)

      def teststruct3_prop = Values.fill_teststruct3(16_483_675)
      def teststruct3_prop=(value)
        Values.verify_teststruct3(value, 858_362)
      end

      def gen_func1 = (0...16).map(&:to_f)

      def gen_func2(name)
        check(name == "gen_func2_a_param")
        Array.new(16) { |i| Numo::UInt8[i] }
      end

      def gen_func4 = Func4Gen.new

      def get_o4 = [Obj4.new, "#{TS3}.obj4"]

      def testnamedarray1 = Values.fill_transform(74_637).translation
      def testnamedarray1=(value)
        a1 = Values.fill_transform(3_956_378)
        a1.translation = value
        Values.verify_transform(a1, 3_956_378)
      end

      def testnamedarray2 = Values.fill_transform(1294)
      def testnamedarray2=(value)
        Values.verify_transform(value, 827_635)
      end

      def testnamedarray3 = Values.create_transform_array(8, 837_512)
      def testnamedarray3=(value)
        Values.verify_transform_array(value, 6, 19_274)
      end

      def testnamedarray4 = Values.create_transform_multidimarray(7, 2, 66_134)
      def testnamedarray4=(value)
        Values.verify_transform_multidimarray(value, 5, 2, 6385)
      end

      def testnamedarray5 = Values.create_transform_multidimarray(3, 2, 773_142)
      def testnamedarray5=(value)
        Values.verify_transform_multidimarray(value, 3, 2, 7732)
      end

      def self.complex_vector(v, cls)
        cls.cast(v.each_slice(2).map { |re, im| Complex(re, im) })
      end

      def tv(name, type = "double") = RRTest.get_test_vector(name, type)
      def cvec(name) = self.class.complex_vector(tv(name), Numo::DComplex)
      def fvec(name) = self.class.complex_vector(tv(name, "single"), Numo::SComplex)

      def cmd(name, cls, vec)
        RRTest::MultiDim.from_column_major(vec, tv("#{name}.dims", "uint32"), cls)
      end

      def c1 = Complex(5.708705e+01, -2.328294e-03)
      def c1=(value)
        assert_allclose(Complex(5.708705e+01, -2.328294e-03), value)
      end

      def c2 = cvec("ts3.c2.to_client")
      def c2=(value)
        assert_allclose(cvec("ts3.c2.to_service"), value)
      end

      def c3 = cmd("ts3.c3.to_client", Numo::DComplex, cvec("ts3.c3.to_client"))
      def c3=(value)
        assert_allclose(cmd("ts3.c3.to_service", Numo::DComplex, cvec("ts3.c3.to_service")), value)
      end

      def c5 = [cvec("ts3.c5.to_client")]
      def c5=(value)
        assert_allclose(cvec("ts3.c5.to_service"), value[0])
      end

      def c7 = Complex(-5.527021e-18, -9.848457e+03)
      def c7=(value)
        # single precision value: compared with a single precision tolerance
        assert_allclose(Complex(9.303345e-12, -3.865684e-05), value, rtol: 1e-6)
      end

      def c8 = fvec("ts3.c8.to_client")
      def c8=(value)
        assert_allclose(fvec("ts3.c8.to_service"), value)
      end

      def c9 = cmd("ts3.c9.to_client", Numo::SComplex, fvec("ts3.c9.to_client"))
      def c9=(value)
        assert_allclose(cmd("ts3.c9.to_service", Numo::SComplex, fvec("ts3.c9.to_service")), value)
      end

      def get_nolock_test = [@o5, "#{TS3}.obj5"]

      def b1 = true
      def b1=(value)
        check(value == true)
      end

      def b2 = Numo::Bit[1, 0, 1, 1, 0, 1, 0]
      def b2=(value)
        assert_allclose(value, [true, false, false, true, true, true, false, true])
      end

      def b3 = RRTest::MultiDim.from_column_major(Numo::Bit[0, 1, 1, 0], [2, 2])
      def b3=(value)
        assert_allclose(value, Numo::Int32[1, 0].reshape(2, 1))
      end

      def b4 = [true]
      def b4=(value)
        check(bool_of(value[0]) == true)
      end

      def b5 = [Numo::Bit[0, 1, 0, 0]]
      def b5=(value)
        assert_allclose(value[0], [true, false])
      end

      def b6 = [RRTest::MultiDim.from_column_major(Numo::Bit[0, 1, 1, 0], [2, 2])]
      def b6=(value)
        assert_allclose(value[0], Numo::Int32[1, 0].reshape(2, 1))
      end

      def bool_of(v)
        v = v[0] if v.is_a?(Numo::NArray) || v.is_a?(Array)
        v == true || v == 1
      end

      def exception_params(p1, p2)
        RobotRaconteur::VarValue.new({ "param1" => RobotRaconteur::VarValue.new(p1, "int32"),
                                       "param2" => RobotRaconteur::VarValue.new(p2, "string") }, "varvalue{string}")
      end

      def test_exception_params1
        raise RobotRaconteur::InvalidOperationException.new("test error", sub_name: "my_error",
                                                                          param: exception_params(10, "20"))
      end

      def test_exception_params2
        e4 = RobotRaconteur.remote_exception_class("#{TS3}.test_exception4")
        raise e4.new("test error2", sub_name: "my_error2", param: exception_params(30, "40"))
      end
    end

    # func4_gen
    class Func4Gen
      def initialize
        @j = 0
        @aborted = false
      end

      def next(v)
        raise RobotRaconteur::OperationAbortedException, "generator aborted" if @aborted
        raise RobotRaconteur::StopIterationException, "" if @j >= 8

        a = Numo::UInt8.cast(v) + @j
        @j += 1
        a
      end

      def abort
        @aborted = true
      end

      def close
        @j = 1000
      end
    end

    class Obj4
      attr_accessor :s_ind, :i_ind, :data

      def initialize
        @s_ind = ""
        @i_ind = 0
        @data = ""
      end
    end

    class Obj5
      attr_reader :m1, :m2, :m3
      attr_accessor :p1, :p2, :p3, :q1, :q2, :w1, :w2

      def initialize
        @m1 = RobotRaconteur::ArrayMemory.new(Numo::Int32.zeros(100))
        @m2 = RobotRaconteur::ArrayMemory.new(Numo::Int32.zeros(100))
        @m3 = RobotRaconteur::ArrayMemory.new(Numo::Int32.zeros(100))
        @p1 = 0.0
        @p2 = 0.0
        @p3 = 0.0
        @q1 = nil
        @q2 = nil
        @w1 = nil
        @w2 = nil
      end

      def f1 = 10
      def f2 = 11
    end
  end
end
