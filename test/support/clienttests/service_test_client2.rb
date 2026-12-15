# frozen_string_literal: true

require "robotraconteur"
require "numo/narray"
require_relative "client_assert"
require_relative "../multidim_util"
require_relative "../test_vectors"
require_relative "../service_test2_values"

# Port of the core's test/python/RobotRaconteurTest/ServiceTestClient2.py:
# client tests of com.robotraconteur.testing.TestService3 (testroot3).
module RRTest
  class ServiceTestClient2
    include ClientAssert

    RRN = RobotRaconteur::RobotRaconteurNode.s
    RR = RobotRaconteur
    TS3 = "com.robotraconteur.testing.TestService3"
    V = RRTest::ServiceTest2Values

    def initialize(verbose: ENV.fetch("RRTEST_VERBOSE", "") != "")
      @verbose = verbose
    end

    def log(msg)
      puts msg if @verbose
    end

    def tv(name, type) = RRTest.get_test_vector(name, type)

    # Numo complex array from interleaved (re, im) values
    def complex_array(v, cls)
      a = v.each_slice(2).map { |re, im| Complex(re, im) }
      cls.cast(a)
    end

    def complex_md(name, type, cls)
      RRTest::MultiDim.from_column_major(complex_array(tv(name, type), cls), tv("#{name}.dims", "uint32"), cls)
    end

    # (The Python RunFullTest calls TestPod and TestBool, which do not exist;
    # the Python tests run TestPods and TestBools.)
    def run_full_test(url)
      connect_service(url)

      test_wire_peek_poke
      async_test_wire_peek_poke
      test_enums
      test_pods
      test_generators
      test_memories

      test_named_arrays
      test_named_array_memories

      test_complex
      test_complex_memories

      test_no_lock

      test_bools
      test_bool_memories

      test_exception_params

      disconnect_service
    end

    def connect_service(url)
      RRN.request_timeout = 30
      @r = RRN.connect_service(url)
    end

    def disconnect_service
      RRN.disconnect_service(@r)
    end

    def test_wire_peek_poke
      v, _ts = @r.peekwire.peek_in_value
      check_equal(56_295_674, v, "peekwire")

      @r.pokewire.poke_out_value(75_738_265)
      v2, _ts2 = @r.pokewire.peek_out_value
      check_equal(75_738_265, v2, "pokewire")

      w = @r.pokewire.connect
      3.times { w.out_value = 8_638_356 }

      sleep 0.1
      v3, _ts3 = @r.pokewire.peek_out_value
      check_equal(8_638_356, v3, "pokewire after connect")
    end

    def async_test_wire_peek_poke
      async_wait = TestEvent.new
      async_err = [nil]
      err = lambda do |e|
        async_err[0] = e
        async_wait.set
        log("async error: #{e.inspect}")
      end

      @r.peekwire.async_peek_in_value do |val, _ts, e1|
        next err.call(e1) if e1
        next err.call(RuntimeError.new("peekwire value #{val}")) unless val == 56_295_674

        @r.pokewire.async_poke_out_value(75_738_261) do |e2|
          next err.call(e2) if e2

          @r.pokewire.async_peek_out_value do |val3, _ts3, e3|
            next err.call(e3) if e3
            next err.call(RuntimeError.new("pokewire value #{val3}")) unless val3 == 75_738_261

            async_wait.set
          end
        rescue Exception => e # rubocop:disable Lint/RescueException
          err.call(e)
        end
      rescue Exception => e # rubocop:disable Lint/RescueException
        err.call(e)
      end

      # (the wait is commented out in the Python test; the Ruby port checks it)
      check(async_wait.wait(5), "async wire peek/poke timed out")
      raise async_err[0] if async_err[0]
    end

    def test_enums
      c = RRN.get_constants(TS3, @r)

      check_equal(c["testenum1"]["anothervalue"], @r.testenum1_prop, "testenum1_prop")
      @r.testenum1_prop = c["testenum1"]["hexval1"]
    end

    def test_pods
      s1 = V.fill_testpod1(RRN, 563_921_043, @r)
      V.verify_testpod1(s1, 563_921_043)

      s1_m = RRN.pack_message_element(s1, "#{TS3}.testpod1", @r)
      s1_m.UpdateData
      s1_1 = RRN.unpack_message_element(s1_m, "#{TS3}.testpod1", @r)
      V.verify_testpod1(s1_1, 563_921_043)

      s3 = V.fill_teststruct3(RRN, 858_362, @r)
      s3_m = RRN.pack_message_element(s3, "#{TS3}.teststruct3", @r)
      s3_m.UpdateData
      s3_1 = RRN.unpack_message_element(s3_m, "#{TS3}.teststruct3", @r)
      V.verify_teststruct3(s3_1, 858_362)

      p1 = @r.testpod1_prop
      V.verify_testpod1(p1, 563_921_043)

      p2 = V.fill_testpod1(RRN, 85_932_659, @r)
      @r.testpod1_prop = p2

      f1 = @r.testpod1_func2
      V.verify_testpod1(f1, 95_836_295)

      f2 = V.fill_testpod1(RRN, 29_546_592, @r)
      @r.testpod1_func1(f2)

      # (verifying teststruct3_prop with seed 16483675 is commented out in the Python test)
      @r.teststruct3_prop = V.fill_teststruct3(RRN, 858_362, @r)
    end

    def test_generators
      check_equal((0...16).to_a, @r.gen_func1.next_all, "gen_func1 next_all")
      check_equal((0...16).to_a, @r.gen_func1.to_a, "gen_func1 list")

      g = @r.gen_func4
      3.times { g.next([]) }
      b = g.next([2, 3, 4])
      log(b.to_a.inspect)
      g.abort
      begin
        g.next([])
      rescue RR::OperationAbortedException
        nil
      end

      g2 = @r.gen_func4
      g2.next([2, 3, 4])
      g2.close
      begin
        g2.next([])
      rescue RR::StopIterationException
        nil
      end
      check_equal((0...16).map { |i| [i] }, @r.gen_func2("gen_func2_a_param").next_all.map(&:to_a), "gen_func2")

      g3 = @r.gen_func4
      3.times { check(g3.try_next([])[0], "gen_func4 try_next") }
      res, b = g3.try_next([2, 3, 4])
      check(res, "gen_func4 try_next [2,3,4]")
      log(b.to_a.inspect)
      g3.abort
      begin
        g3.try_next([])
      rescue RR::OperationAbortedException
        nil
      end

      g4 = @r.gen_func4
      check(g4.try_next([2, 3, 4])[0], "g4 try_next")
      g4.close
      check(!g4.try_next([])[0], "g4 try_next after close")
    end

    def test_memories
      test_m1
      test_m2
    end

    def test_m1
      o1 = Array.new(32) { |i| V.fill_testpod2(RRN, 59_174 + i, @r) }
      check_equal(1024, @r.pod_m1.length, "pod_m1 length")
      @r.pod_m1.write(52, o1, 3, 17)
      o2 = RRN.new_pod_array("#{TS3}.testpod2", 32, @r)
      @r.pod_m1.read(53, o2, 2, 16)

      (2...16).each { |i| V.verify_testpod2(o2[i], 59_174 + i + 2) }
    end

    def test_m2
      s1_1 = Array.new(9) { |i| V.fill_testpod2(RRN, 75_721 + i, @r) }

      s = RR::PodMultiDimArray.new([3, 3], s1_1)
      @r.pod_m2.write([0, 0], s, [0, 0], [3, 3])

      cls = RRN.get_pod_type("#{TS3}.testpod2", @r)
      s2 = RR::PodMultiDimArray.new([3, 3], Array.new(9) { cls.new })
      @r.pod_m2.read([0, 0], s2, [0, 0], [3, 3])

      s2_1 = s2.array
      9.times { |i| V.verify_testpod2(s2_1[i], 75_721 + i) }
    end

    def test_named_arrays
      @r.testnamedarray1 = V.fill_transform(RRN, 3_956_378, @r).translation
      a1_2 = V.fill_transform(RRN, 74_637, @r)
      a1_2.translation = @r.testnamedarray1
      V.verify_transform(a1_2, 74_637)

      @r.testnamedarray2 = V.fill_transform(RRN, 827_635, @r)
      V.verify_transform(@r.testnamedarray2, 1294)

      @r.testnamedarray3 = V.create_transform_array(RRN, 6, 19_274, @r)
      V.verify_transform_array(@r.testnamedarray3, 8, 837_512)

      @r.testnamedarray4 = V.create_transform_multidimarray(RRN, 5, 2, 6385, @r)
      V.verify_transform_multidimarray(@r.testnamedarray4, 7, 2, 66_134)

      @r.testnamedarray5 = V.create_transform_multidimarray(RRN, 3, 2, 7732, @r)
      V.verify_transform_multidimarray(@r.testnamedarray5, 3, 2, 773_142)

      a1 = V.create_transform_array(RRN, 6, 174, @r)
      a2 = RRN.namedarray_to_array(a1)
      check_equal([6, 7], a2.shape, "namedarray_to_array shape")
      a3 = RRN.array_to_namedarray(a2, a1.value_class)
      check(a1 == a3, "array_to_namedarray(namedarray_to_array(a)) != a")
    end

    def test_named_array_memories
      test_named_array_m1
      test_named_array_m2
    end

    def test_named_array_m1
      s = RRN.new_namedarray_array("#{TS3}.transform", 32, @r)
      32.times { |i| s[i] = V.fill_transform(RRN, 79_174 + i, @r) }
      check_equal(512, @r.namedarray_m1.length, "namedarray_m1 length")
      @r.namedarray_m1.write(23, s, 3, 21)

      s2 = RRN.new_namedarray_array("#{TS3}.transform", 32, @r)
      @r.namedarray_m1.read(24, s2, 2, 18)

      (2...16).each { |i| V.verify_transform(s2[i], 79_174 + i + 2) }
    end

    def test_named_array_m2
      s = RRN.new_namedarray_array("#{TS3}.transform", [3, 3], @r)
      9.times { |i| s.data[i, true] = V.fill_transform(RRN, 15_721 + i, @r).to_numo }
      @r.namedarray_m2.write([0, 0], s, [0, 0], [3, 3])

      s2 = RRN.new_namedarray_array("#{TS3}.transform", [3, 3], @r)
      @r.namedarray_m2.read([0, 0], s2, [0, 0], [3, 3])
      s2_1 = s2.each.to_a
      9.times { |i| V.verify_transform(s2_1[i], 15_721 + i) }
    end

    def test_complex
      check_equal(Complex(5.708705e+01, -2.328294e-03), @r.c1, "c1")
      @r.c1 = Complex(5.708705e+01, -2.328294e-03)

      c2_1_1 = complex_array(tv("ts3.c2.to_client", "double"), Numo::DComplex)
      check_close(@r.c2, c2_1_1, "c2")
      @r.c2 = complex_array(tv("ts3.c2.to_service", "double"), Numo::DComplex)

      c3_1_2 = complex_md("ts3.c3.to_client", "double", Numo::DComplex)
      check_close(c3_1_2, @r.c3, "c3")
      @r.c3 = complex_md("ts3.c3.to_service", "double", Numo::DComplex)

      c5_1_1 = complex_array(tv("ts3.c5.to_client", "double"), Numo::DComplex)
      check_close(c5_1_1, @r.c5[0], "c5")
      @r.c5 = [complex_array(tv("ts3.c5.to_service", "double"), Numo::DComplex)]

      check_close(@r.c7, Complex(-5.527021e-18, -9.848457e+03), "c7")
      @r.c7 = Complex(9.303345e-12, -3.865684e-05)

      c8_1_1 = complex_array(tv("ts3.c8.to_client", "single"), Numo::SComplex)
      check_close(c8_1_1, @r.c8, "c8")
      @r.c8 = complex_array(tv("ts3.c8.to_service", "single"), Numo::SComplex)

      c9_1_1 = complex_md("ts3.c9.to_client", "single", Numo::SComplex)
      check_close(c9_1_1, @r.c9, "c9")
      @r.c9 = complex_md("ts3.c9.to_service", "single", Numo::SComplex)
    end

    def test_complex_memories
      c_m1_1 = complex_array(tv("ts3.client.c_m1_1", "double"), Numo::DComplex)
      @r.c_m1.write(10, c_m1_1, 0, 8)
      c_m1_3 = Numo::DComplex.zeros(8)
      @r.c_m1.read(10, c_m1_3, 0, 8)
      check_close(c_m1_1[0...8], c_m1_3, "c_m1")

      c_m2_3 = complex_md("ts3.client.c_m2_2", "double", Numo::DComplex)
      @r.c_m2.write([0, 0], c_m2_3, [0, 0], [3, 3])
      c_m2_4 = Numo::DComplex.zeros(3, 3)
      @r.c_m2.read([0, 0], c_m2_4, [0, 0], [3, 3])
      check_close(c_m2_3, c_m2_4, "c_m2")
    end

    def test_no_lock
      o5 = @r.get_nolock_test
      locked = RR::ObjectLockedException

      check_raises(locked, "o5.p1") { o5.p1 }

      _a = o5.p2
      o5.p2 = 0
      _a = o5.p3
      check_raises(locked, "o5.p3=") { o5.p3 = 0 }

      check_raises(locked, "o5.f1") { o5.f1 }

      o5.f2

      check_raises(locked, "o5.q1 connect") { o5.q1.connect(-1).close }
      o5.q2.connect(-1).close

      check_raises(locked, "o5.w1 connect") { o5.w1.connect.close }

      o5.w2.connect.close

      check_raises(locked, "o5.m1 length") { o5.m1.length }

      b1 = Numo::Int32.zeros(100)

      _a = o5.m2.length
      o5.m2.read(0, b1, 0, 10)
      o5.m2.write(0, b1, 0, 10)

      _a = o5.m3.length
      o5.m3.read(0, b1, 0, 10)
      check_raises(locked, "o5.m3 write") { o5.m3.write(0, b1, 0, 10) }
    end

    def bits(a) = Numo::Bit.cast(a.map { |x| x ? 1 : 0 })

    def bits_md(a, dims) = RRTest::MultiDim.from_column_major(bits(a), dims, Numo::Bit)

    def test_bools
      @r.b1 = true
      check(@r.b1 == true, "b1")

      @r.b2 = [true, false, false, true, true, true, false, true]
      check_close(@r.b2, [true, false, true, true, false, true, false], "b2")

      @r.b3 = bits([true, false]).reshape(2, 1)
      check_close(@r.b3, bits_md([false, true, true, false], [2, 2]), "b3")

      @r.b4 = [true]
      check(@r.b4[0] == true, "b4")

      @r.b5 = [bits([true, false])]
      check_close(@r.b5[0], [false, true, false, false], "b5")

      @r.b6 = [bits([true, false]).reshape(2, 1)]
      check_close(@r.b6[0], bits_md([false, true, true, false], [2, 2]), "b6")
    end

    def test_bool_memories
      v1_1 = bits([true, false, false, true, true, false, false, false, true, true])
      @r.c_m5.write(100, v1_1, 1, 8)
      v1_2 = Numo::Bit.zeros(10)
      @r.c_m5.read(99, v1_2, 0, 10)
      check_close(v1_1[1...9], v1_2[1...9], "c_m5")

      v2_1 = RRTest::MultiDim.from_column_major(v1_1, [2, 5], Numo::Bit)
      @r.c_m6.write([0, 0], v2_1, [0, 0], [2, 5])
      v2_2 = Numo::Bit.zeros(2, 5)
      @r.c_m6.read([0, 0], v2_2, [0, 0], [2, 5])
      check_close(v2_1, v2_2, "c_m6")
    end

    def test_exception_params
      exp1_caught = false
      begin
        @r.test_exception_params1
      rescue StandardError => e
        exp1_caught = true
        check_equal("RobotRaconteur.InvalidOperation", e.error_name, "exception 1 name")
        check_equal("test error", e.error_message, "exception 1 message")
        check_equal("my_error", e.error_subname, "exception 1 subname")
        check_equal(2, e.error_param.data.size, "exception 1 param size")
        check_equal(10, e.error_param.data["param1"].data[0], "exception 1 param1")
        check_equal("20", e.error_param.data["param2"].data, "exception 1 param2")
      end
      check(exp1_caught, "test_exception_params1 did not raise")

      exp2_caught = false
      begin
        @r.test_exception_params2
      rescue StandardError => e
        exp2_caught = true
        check_equal("#{TS3}.test_exception4", e.error_name, "exception 2 name")
        check_equal("test error2", e.error_message, "exception 2 message")
        check_equal("my_error2", e.error_subname, "exception 2 subname")
        check_equal(2, e.error_param.data.size, "exception 2 param size")
        check_equal(30, e.error_param.data["param1"].data[0], "exception 2 param1")
        check_equal("40", e.error_param.data["param2"].data, "exception 2 param2")
      end
      check(exp2_caught, "test_exception_params2 did not raise")
    end
  end
end
