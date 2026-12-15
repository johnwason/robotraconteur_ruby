# frozen_string_literal: true

require "robotraconteur"
require "numo/narray"
require_relative "client_assert"
require_relative "../lfsr"
require_relative "../multidim_util"
require_relative "../test_vectors"

# Port of the core's test/python/RobotRaconteurTest/ServiceTestClient.py:
# client tests of com.robotraconteur.testing.TestService1 (testroot), run
# against a service such as the C++ robotraconteur_test_server.
module RRTest
  class ServiceTestClient
    include ClientAssert

    RRN = RobotRaconteur::RobotRaconteurNode.s
    RR = RobotRaconteur
    TS1 = "com.robotraconteur.testing.TestService1"
    TS2 = "com.robotraconteur.testing.TestService2"

    def initialize(verbose: ENV.fetch("RRTEST_VERBOSE", "") != "")
      @packetnum = 0
      @ack_recv = false
      @verbose = verbose
    end

    def log(msg)
      puts msg if @verbose
    end

    def tv(name, type) = RRTest.get_test_vector(name, type)

    # Column-major test vector name with its ".dims" vector, as a Numo array
    def tv_md(name, type = "double", cls = Numo::DFloat)
      RRTest::MultiDim.from_column_major(tv(name, type), tv("#{name}.dims", "uint32"), cls)
    end

    def run_full_test(url, authurl)
      connect_service(url)
      test_properties
      test_functions
      test_events
      test_obj_refs
      test_pipes
      test_callbacks
      test_wires
      test_memories
      disconnect_service
      test_authentication(authurl)
      test_object_lock(authurl)
      test_monitor_lock(url)
      test_async(authurl)
    end

    def connect_service(url)
      @r = RRN.connect_service(url) do |_c, event_type, p|
        log("Client event: #{event_type} param: #{p.inspect}")
      end
      attributes = RRN.service_attributes(@r)
      log(attributes.inspect)
    end

    def disconnect_service
      RRN.disconnect_service(@r)
    end

    def test_properties
      r = @r
      r.d1 = 3.456
      check_equal(12.345, r.d1, "d1")
      r.d2 = tv("ts1.d2.to_service", "double")
      check_close(r.d2, tv("ts1.d2.to_client", "double"), "d2")
      r.d3 = tv("ts1.d3.to_service", "double")
      check_close(r.d3, tv("ts1.d3.to_client", "double"), "d3")
      r.d4 = tv("ts1.d4.to_service", "double")
      check_close(r.d4, tv("ts1.d4.to_client", "double"), "d4")
      r.d5 = tv_md("ts1.d5.to_service")
      check_close(r.d5, tv_md("ts1.d5.to_client"), "d5")
      r.d6 = tv_md("ts1.d6.to_service")
      check_close(r.d6, tv_md("ts1.d6.to_client"), "d6")

      r.s1 = 3847.9283
      _val = r.s1
      check_close(r.s1, 7.8573, "s1")
      r.s2 = tv("ts1.s2.to_service", "single")
      # check_close(r.s2, tv("ts1.s2.to_client", "single")) is commented out in the Python test
      r.i8_1 = 45
      check_equal(-66, r.i8_1, "i8_1")
      r.i8_2 = tv("ts1.i8_2.to_service", "int8")
      check_array_equal(r.i8_2, tv("ts1.i8_2.to_client", "int8"), "i8_2")
      r.u8_1 = 232
      check_equal(222, r.u8_1, "u8_1")
      r.u8_2 = tv("ts1.u8_2.to_service", "uint8")
      check_array_equal(r.u8_2, tv("ts1.u8_2.to_client", "uint8"), "u8_2")
      r.u8_3 = tv_md("ts1.u8_3.to_service", "uint8", Numo::UInt8)
      check_array_equal(r.u8_3, tv_md("ts1.u8_3.to_client", "uint8", Numo::UInt8), "u8_3")

      r.i16_1 = 2387
      check_equal(-13_428, r.i16_1, "i16_1")
      r.i16_2 = tv("ts1.i16_2.to_service", "int16")
      check_array_equal(r.i16_2, tv("ts1.i16_2.to_client", "int16"), "i16_2")
      r.u16_1 = 54_732
      check_equal(60_981, r.u16_1, "u16_1")
      r.u16_2 = tv("ts1.u16_2.to_service", "uint16")
      check_array_equal(r.u16_2, tv("ts1.u16_2.to_client", "uint16"), "u16_2")
      r.i32_1 = -9_837_284
      check_equal(898_734, r.i32_1, "i32_1")
      r.i32_2 = tv("ts1.i32_2.to_service", "int32")
      check_array_equal(r.i32_2, tv("ts1.i32_2.to_client", "int32"), "i32_2")

      # (the i32_huge test is commented out in the Python test)

      r.u32_1 = 1_550_099_195
      check_equal(547_919_123, r.u32_1, "u32_1")
      r.u32_2 = tv("ts1.u32_2.to_service", "uint32")
      check_array_equal(r.u32_2, tv("ts1.u32_2.to_client", "uint32"), "u32_2")
      r.i64_1 = 8_621_740_821_050_813_024
      check_equal(-1_357_833_931_563_696_072, r.i64_1, "i64_1")
      r.i64_2 = tv("ts1.i64_2.to_service", "int64")
      check_array_equal(r.i64_2, tv("ts1.i64_2.to_client", "int64"), "i64_2")
      r.u64_1 = 1_465_640_522_145_789_825
      check_equal(13_389_861_970_863_644_378, r.u64_1, "u64_1")
      r.u64_2 = tv("ts1.u64_2.to_service", "uint64")
      check_array_equal(r.u64_2, Numo::UInt64.cast(tv("ts1.u64_2.to_client", "uint64")), "u64_2")
      r.str1 = "Hello Server!"
      check_equal("Hello Client!", r.str1, "str1")

      # More complex stuff in the testing of properties
      s1 = r.struct1
      check_close(s1.dat1, tv("ts1.struct1.dat1.to_client", "double"), "struct1.dat1")
      check_equal("Hello world!", s1.str2, "struct1.str2")
      check_equal(3, s1.vec3.size, "struct1.vec3 size")
      check_equal("Hello Client!", s1.vec3[1], "struct1.vec3[1]")
      check_equal("Hello Client, again", s1.vec3[2], "struct1.vec3[2]")
      check_equal("This is yet another test string", s1.vec3[4372], "struct1.vec3[4372]")
      check_equal(3, s1.dict4.size, "struct1.dict4 size")
      check_equal("Hello Client!", s1.dict4["teststring1"], "struct1.dict4[teststring1]")
      check_equal("Hello Client, again", s1.dict4["teststring2"], "struct1.dict4[teststring2]")
      check_equal("This is yet another test string", s1.dict4["anotherstr"], "struct1.dict4[anotherstr]")
      check_close(s1.struct1.mydat, tv("ts1.struct1.struct1_mydat.to_client", "double"), "struct1.struct1.mydat")
      check_equal(2, s1.dstruct2.size, "struct1.dstruct2 size")
      check_close(s1.dstruct2["test1"].mydat, tv("ts1.struct1.dstruct2_1.to_client", "double"), "struct1.dstruct2[test1]")
      check_close(s1.dstruct2["anothertest"].mydat, tv("ts1.struct1.dstruct2_3.to_client", "double"),
                  "struct1.dstruct2[anothertest]")
      check_close(s1.multidimarray, tv_md("ts1.struct1.multidimarray.to_client"), "struct1.multidimarray")
      check_equal("This is a vartype string", s1.var3.data, "struct1.var3")
      log(s1.inspect)
      s2 = RRN.new_structure("#{TS1}.teststruct1", r)
      s2.dat1 = tv("ts1.struct1.dat1.to_service", "double")
      s2.str2 = "Hello world 2!"
      s2.vec3 = { 10 => "Hello Server!", 11 => "Hello Server, again", 46_372 => "Test string!",
                  46_373 => "Test string again" }
      s2.dict4 = { "cteststring1" => "Hello Server!", "cteststring2" => "Hello Server, again" }
      s2.list5 = ["Hello Server!", "Hello Server, again"]
      s2.struct1 = RRN.new_structure("#{TS1}.teststruct2", r)
      s2.struct1.mydat = tv("ts1.struct1.struct1_mydat.to_service", "double")
      s2_ds2_1 = RRN.new_structure("#{TS1}.teststruct2", r)
      s2_ds2_1.mydat = tv("ts1.struct1.dstruct2_1.to_service", "double")
      s2_ds2_2 = RRN.new_structure("#{TS1}.teststruct2", r)
      s2_ds2_2.mydat = tv("ts1.struct1.dstruct2_2.to_service", "double")
      s2.dstruct2 = { "ctest1" => s2_ds2_1, "anothertest" => s2_ds2_2 }
      s2_ls3_1 = RRN.new_structure("#{TS1}.teststruct2", r)
      s2_ls3_1.mydat = tv("ts1.struct1.dstruct2_1.to_service", "double")
      s2_ls3_2 = RRN.new_structure("#{TS1}.teststruct2", r)
      s2_ls3_2.mydat = tv("ts1.struct1.dstruct2_2.to_service", "double")
      s2.lstruct3 = [s2_ls3_1, s2_ls3_2]
      s2.multidimarray = tv_md("ts1.struct1.multidimarray.to_service")
      s2.var3 = RR::VarValue.new(tv("ts1.struct1.var3.to_service", "double"), "double[]")
      r.struct1 = s2
      s3 = RRN.new_structure("#{TS1}.teststruct2", r)
      s3.mydat = tv("ts1.struct2.to_service", "double")
      r.struct2 = s3
      s4 = r.struct2
      check_close(s4.mydat, tv("ts1.struct2.to_client", "double"), "struct2")

      is_d1_1 = r.is_d1
      check_equal(3, is_d1_1.size, "is_d1 size")
      check_equal(1.643392e-01, is_d1_1[9285], "is_d1[9285]")
      check_equal(1.537133e+09, is_d1_1[74_822], "is_d1[74822]")
      check_equal(1.369505e-03, is_d1_1[4], "is_d1[4]")
      r.is_d1 = { 928 => 4.074501e-07, 394_820 => -4.535303e+05, 623 => -2.956241e-20 }
      is_d2_1 = r.is_d2
      check_equal(2, is_d2_1.size, "is_d2 size")
      check_equal(-1.079664e+16, is_d2_1["testval1"], "is_d2[testval1]")
      check_equal(2.224846e+00, is_d2_1["testval2"], "is_d2[testval2]")
      r.is_d2 = { "testval3" => 5.242474e+10, "testval4" => 2.208636e+08 }
      is_d3_1 = r.is_d3
      check_equal(2, is_d3_1.size, "is_d3 size")
      check_close(is_d3_1[12], tv("ts1.is_d3.to_client.a", "double"), "is_d3[12]")
      check_close(is_d3_1[832], tv("ts1.is_d3.to_client.b", "double"), "is_d3[832]")
      r.is_d3 = { 47 => tv("ts1.is_d3.to_service.a", "double"), 324 => tv("ts1.is_d3.to_service.b", "double") }
      is_d4_1 = r.is_d4
      check_equal(2, is_d4_1.size, "is_d4 size")
      check_close(is_d4_1["testval1"], tv("ts1.is_d4.to_client.a", "double"), "is_d4[testval1]")
      check_close(is_d4_1["testval2"], tv("ts1.is_d4.to_client.b", "double"), "is_d4[testval2]")
      r.is_d4 = { "testval3" => tv("ts1.is_d4.to_service.a", "double"),
                  "testval4" => tv("ts1.is_d4.to_service.b", "double") }
      is_d5_1 = r.is_d5
      check_equal(1, is_d5_1.size, "is_d5 size")
      check_close(is_d5_1[564], tv_md("ts1.is_d5.to_client"), "is_d5[564]")
      r.is_d5 = { 328 => tv_md("ts1.is_d5.to_service") }
      is_d6_1 = r.is_d6
      check_equal(1, is_d6_1.size, "is_d6 size")
      check_close(is_d6_1["testval1"], tv_md("ts1.is_d6.to_client"), "is_d6[testval1]")
      r.is_d6 = { "testval2" => tv_md("ts1.is_d6.to_service") }
      is_str1_1 = r.is_str1
      check_equal(1, is_str1_1.size, "is_str1 size")
      check_equal("Hello server", is_str1_1[23], "is_str1[23]")
      r.is_str1 = { 24 => "Hello client" }
      is_str2_1 = r.is_str2
      check_equal(1, is_str2_1.size, "is_str2 size")
      check_equal("Hello server", is_str2_1["testval1"], "is_str2[testval1]")
      r.is_str2 = { "testval2" => "Hello client" }
      is_struct1_1 = r.is_struct1
      check_close(is_struct1_1[748].mydat, tv("ts1.is_struct1.to_client", "double"), "is_struct1[748]")
      is_struct1_2_1 = RRN.new_structure("#{TS1}.teststruct2", r)
      is_struct1_2_1.mydat = tv("ts1.is_struct1.to_service", "double")
      r.is_struct1 = { 372 => is_struct1_2_1 }
      is_struct2_1 = r.is_struct2
      check_close(is_struct2_1["testval1"].mydat, tv("ts1.is_struct2.to_client", "double"), "is_struct2[testval1]")
      is_struct2_2_1 = RRN.new_structure("#{TS1}.teststruct2", r)
      is_struct2_2_1.mydat = tv("ts1.is_struct2.to_service", "double")
      r.is_struct2 = { "testval2" => is_struct2_2_1 }

      list_d1_1 = r.list_d1
      check_equal(3, list_d1_1.size, "list_d1 size")
      check_equal(1.643392e-01, list_d1_1[0], "list_d1[0]")
      check_equal(1.537133e+09, list_d1_1[1], "list_d1[1]")
      check_equal(1.369505e-03, list_d1_1[2], "list_d1[2]")
      r.list_d1 = [4.074501e-07, -4.535303e+05, -2.956241e-20]

      check_close(r.struct3.a1, tv("ts1.struct3.to_client", "double"), "struct3")
      struct3_1 = RRN.new_structure("#{TS2}.ostruct2", r)
      struct3_1.a1 = tv("ts1.struct3.to_service", "double")
      r.struct3 = struct3_1

      list_d3_1 = r.list_d3
      check_equal(2, list_d3_1.size, "list_d3 size")
      check_close(list_d3_1[0], tv("ts1.is_d3.to_client.a", "double"), "list_d3[0]")
      check_close(list_d3_1[1], tv("ts1.is_d3.to_client.b", "double"), "list_d3[1]")
      r.list_d3 = [tv("ts1.is_d3.to_service.a", "double"), tv("ts1.is_d3.to_service.b", "double")]

      list_d5_1 = r.list_d5
      check_equal(1, list_d5_1.size, "list_d5 size")
      check_close(list_d5_1[0], tv_md("ts1.is_d5.to_client"), "list_d5[0]")
      r.list_d5 = [tv_md("ts1.is_d5.to_service")]

      list_struct2_1 = r.list_struct1
      check_close(list_struct2_1[0].mydat, tv("ts1.is_struct1.to_client", "double"), "list_struct1[0]")
      list_struct2_2_1 = RRN.new_structure("#{TS1}.teststruct2", r)
      list_struct2_2_1.mydat = tv("ts1.is_struct1.to_service", "double")
      r.list_struct1 = [list_struct2_2_1]

      # varvalue types
      check_array_equal(r.var_num.data, tv("ts1.var_num.to_client", "int32"), "var_num")
      r.var_num = RR::VarValue.new(tv("ts1.var_num.to_service", "int32"), "int32[]")
      check_equal("Hello Client!", r.var_str.data, "var_str")
      r.var_str = RR::VarValue.new("Hello Server!", "string")
      check_close(r.var_struct.data.mydat, tv("ts1.var_struct.to_client", "double"), "var_struct")
      var_struct_1 = RRN.new_structure("#{TS1}.teststruct2", r)
      var_struct_1.mydat = tv("ts1.var_struct.to_service", "double")
      r.var_struct = RR::VarValue.new(var_struct_1, "#{TS1}.teststruct2")
      check_equal("Hello Client!", r.var_vector.data[10].data, "var_vector")
      r.var_vector = RR::VarValue.new({ 11 => RR::VarValue.new("Hello Server!", "string") }, "varvalue{int32}")
      check_equal("Hello Client!", r.var_dictionary.data["test1"].data, "var_dictionary")
      r.var_dictionary = RR::VarValue.new({ "test2" => RR::VarValue.new("Hello Server!", "string") },
                                          "varvalue{string}")
      check_equal("Hello Client!", r.var_list.data[0].data, "var_list")
      r.var_list = RR::VarValue.new([RR::VarValue.new("Hello Server!", "string")], "varvalue{list}")
      var_a_1 = r.var_multidimarray.data
      check_close(var_a_1, tv_md("ts1.var_multidimarray.to_client"), "var_multidimarray")
      r.var_multidimarray = RR::VarValue.new(tv_md("ts1.var_multidimarray.to_service"), "double[*]")

      # Test error passing
      check_raises(StandardError, "errtest set") { r.errtest = 1 }
      check_raises(StandardError, "errtest get") { r.errtest }

      check(r.nulltest.nil?, "nulltest must be nil")
      r.nulltest = nil
    end

    def test_functions
      r = @r
      r.func1
      r.func2(10, 20.34)
      check_equal(5.45, r.func3(2, 3.45), "func3")
      check_equal(42, r.meaning_of_life, "meaning_of_life")

      check_raises(StandardError, "func_errtest") { r.func_errtest }
      check_raises(RR::DataTypeException, "func_errtest1") { r.func_errtest1 }

      e1 = RRN.get_exception_type("#{TS1}.testexception1", r)
      e3 = RRN.get_exception_type("#{TS2}.testexception3", r)

      # (the Python test does not catch the service definition exception types either: TODO there)
      ex2 = check_raises(StandardError, "func_errtest2") { r.func_errtest2 }
      ex3 = check_raises(StandardError, "func_errtest3") { r.func_errtest3 }
      log("func_errtest2: #{ex2.class} #{e1}; func_errtest3: #{ex3.class} #{e3}")
    end

    def test_events
      r = @r
      @ev1_event = TestEvent.new
      @ev2_event = TestEvent.new
      h1 = r.ev1.connect { ev1_cb }
      h2 = r.ev2.connect { |d, s| ev2_cb(d, s) }
      begin
        r.func1
        r.func2(27.3, 98.23)
        check(@ev1_event.wait(2), "ev1 not received")
        check(@ev2_event.wait(2), "ev2 not received")
      ensure
        r.ev1.disconnect(h1)
        r.ev2.disconnect(h2)
      end
    end

    def ev1_cb
      @ev1_event.set
    end

    def ev2_cb(d, s)
      @ev2_event.set if d == 27.3 && s.mydat[0] == 98.23
    end

    def test_obj_refs
      r = @r
      o1 = r.get_o1
      o2_10 = r.get_o2(10)
      o2_34 = r.get_o2(34)
      o3_1 = r.get_o3(1)
      o4_myind = r.get_o4("myind")
      o4_specialind = r.get_o4("ind!@\#$%^&*().<>     ")
      o2_10_o2_1_32 = o2_10.get_o2_2(32)
      o2_10_o2_1_32_o3_ind1 = o2_10_o2_1_32.get_o3_1("ind1")
      o2_10_o2_1_32_o3_ind2 = o2_10_o2_1_32.get_o3_1("ind2")
      o1.d1 = tv("ts1.client.o_d1a", "double")
      o2_10.d1 = tv("ts1.client.o_d1b", "double")
      o2_34.d1 = tv("ts1.client.o_d1c", "double")
      o3_1.d1 = tv("ts1.client.o_d1d", "double")
      o4_myind.d1 = tv("ts1.client.o_d1e", "double")
      o4_specialind.d1 = tv("ts1.client.o_d1f", "double")
      o2_10_o2_1_32.data = "Hello world!"
      o2_10_o2_1_32_o3_ind1.data2 = "Test string 1"
      o2_10_o2_1_32_o3_ind2.data2 = "Test string 2"
      r.o6_op(0)
      sleep 0.1
      o6_1 = r.get_o6
      o6_1_1 = o6_1.get_o2_1
      o6_1.d1 = [0.0]
      o6_1_1.data = "Hello world!"
      r.o6_op(1)
      sleep 0.1
      check_raises(StandardError, "o6_1.d1 after o6_op(1)") { o6_1.d1 = [0.0] }
      check_raises(StandardError, "o6_1_1.data after o6_op(1)") { o6_1_1.data = "Hello world!" }

      o6_2 = r.get_o6
      o6_2.data = "Hello world!"
      r.o6_op(2)
      sleep 0.1
      check_raises(StandardError, "o6_2.data after o6_op(2)") { o6_2.data = "Hello world!" }
      o6_3 = r.get_o6
      o6_3.add_val(2)
    end

    def test_pipes
      r = @r
      @pipe_ack_lock = Mutex.new
      @ee1 = TestEvent.new
      @ee2 = TestEvent.new
      @ee3 = TestEvent.new
      e1 = r.p1.connect(-1)
      e2 = r.p1.connect(3432)
      e3 = r.p2.connect(-1)

      e1.request_packet_ack = true
      e1.packet_received_event.connect { |_p| @ee1.set }
      e1.packet_ack_received_event.connect { |_p, packetnum| ee1_ack_cb(packetnum) }
      e2.packet_received_event.connect { |_p| @ee2.set }
      e3.packet_received_event.connect { |_p| @ee3.set }
      @pipe_ack_lock.synchronize { @packetnum = e1.send_packet([1, 2, 3, 4]) }
      e1.send_packet([5, 6, 7, 8])
      e1.send_packet(tv("ts1.client.d3", "double"))
      e2.send_packet([3.21])
      e2.send_packet([4.72])
      e2.send_packet([72.34])
      s1 = RRN.new_structure("#{TS1}.teststruct2", r)
      s1.mydat = [738.29]
      s2 = RRN.new_structure("#{TS1}.teststruct2", r)
      s2.mydat = [89.83]
      e3.send_packet(s1)
      e3.send_packet(s2)
      check(@ee1.wait(5), "pipe e1 packet not received")
      check(@ee2.wait(5), "pipe e2 packet not received")
      check(@ee3.wait(5), "pipe e3 packet not received")

      check_close(e1.receive_packet, [1, 2, 3, 4], "e1 packet 1")
      check_close(e1.receive_packet_wait(1), [5, 6, 7, 8], "e1 packet 2")
      check_close(e1.receive_packet_wait(1), tv("ts1.client.d3", "double"), "e1 packet 3")
      check_close(e2.receive_packet, [3.21], "e2 packet 1")
      check_close(e2.receive_packet_wait(1), [4.72], "e2 packet 2")
      check_close(e2.receive_packet_wait(1), [72.34], "e2 packet 3")
      check_close(e3.receive_packet.mydat, [738.29], "e3 packet 1")
      check_close(e3.receive_packet_wait(1).mydat, [89.83], "e3 packet 2")
      sleep 0.5
      # (the Python test does not check that the ack was received)
      r.pipe_check_error

      check_equal(RR::Native::MemberDefinition_Direction_both, r.p1.direction, "p1 direction")
      check_equal(RR::Native::MemberDefinition_Direction_both, e1.direction, "e1 direction")

      e1.close
      e2.close
      e3.close
    end

    def ee1_ack_cb(packetnum)
      @pipe_ack_lock.synchronize { @ack_recv = true if packetnum == @packetnum }
    end

    def test_callbacks
      r = @r
      @cb1_called = false
      @cb2_called = false
      @cb3_called = false
      @cb4_called = false
      @cb5_called = false
      r.cb1.function = -> { @cb1_called = true }
      r.cb2.function = lambda do |d1, d2|
        check(d1 == 739.2 && d2 == 0.392, "cb2 arguments #{d1}, #{d2}")
        @cb2_called = true
      end
      r.cb3.function = lambda do |d1, d2|
        @cb3_called = true
        d1 + d2 + 3.14
      end
      r.cb_meaning_of_life.function = lambda do
        @cb4_called = true
        42
      end
      r.cb_errtest.function = lambda do
        @cb5_called = true
        raise "This is a test"
      end
      r.test_callbacks
      check(@cb1_called, "cb1 not called")
      check(@cb2_called, "cb2 not called")
      check(@cb3_called, "cb3 not called")
      check(@cb4_called, "cb_meaning_of_life not called")
      check(@cb5_called, "cb_errtest not called")
    end

    def test_wires
      r = @r
      @w1_called = false
      @w2_called = false
      @w3_called = false
      w1 = r.w1.connect
      w2 = r.w2.connect
      w3 = r.w3.connect

      w1.in_value_lifespan = 10

      w1.wire_value_changed.connect { |_c, _value, _t| @w1_called = true }
      w2.wire_value_changed.connect { |_c, _value, _t| @w2_called = true }
      w3.wire_value_changed.connect { |_c, _value, _t| @w3_called = true }
      w1.out_value = [0]
      s1 = RRN.new_structure("#{TS1}.teststruct2", r)
      s1.mydat = [0]
      w2.out_value = s1
      w3.out_value = Numo::Int32.zeros(1, 1)
      w1.out_value = tv("ts1.client.d1", "double")
      s2 = RRN.new_structure("#{TS1}.teststruct2", r)
      s2.mydat = tv("ts1.client.d2", "double")
      w2.out_value = s2
      w3.out_value = tv_md("ts1.client.i3", "int32", Numo::Int32)
      sleep 0.5
      check_close(w1.in_value, tv("ts1.client.d1", "double"), "w1 in value")
      check_close(w2.in_value.mydat, tv("ts1.client.d2", "double"), "w2 in value")
      check_array_equal(w3.in_value, tv_md("ts1.client.i3", "int32", Numo::Int32), "w3 in value")
      check(@w1_called, "w1 value changed not called")
      check(@w2_called, "w2 value changed not called")
      check(@w3_called, "w3 value changed not called")

      res, in1_2, _in1_2_ts = w1.try_get_in_value
      check(res, "w1 try_get_in_value")
      check_close(in1_2, tv("ts1.client.d1", "double"), "w1 try_get_in_value")

      res, out1_2, _out1_2_ts = w1.try_get_out_value
      check(res, "w1 try_get_out_value")
      check_close(out1_2, tv("ts1.client.d1", "double"), "w1 try_get_out_value")

      check_equal(RR::Native::MemberDefinition_Direction_both, r.w1.direction, "w1 direction")
      check_equal(RR::Native::MemberDefinition_Direction_both, w1.direction, "w1 connection direction")

      w1.in_value_lifespan = 0.001
      sleep 0.01
      check_raises(StandardError, "w1 in value after lifespan") { w1.in_value }

      w1.close
      w2.close
      w3.close
    end

    def test_memories
      test_m1
      test_m2
      test_m3
    end

    def test_m1
      r = @r
      check_equal(100, r.m1.length, "m1 length")
      m1_1 = [0] * 11
      r.m1.read(10, m1_1, 1, 10)
      check_close(m1_1, tv("ts1.client.m1_1a", "double"), "m1 read 1")
      m1_2 = tv("ts1.client.m1_2a", "double")
      r.m1.write(20, m1_2, 2, 8)
      m1_3 = [0] * 100
      r.m1.read(0, m1_3, 0, 100)
      m1_4 = tv("ts1.m1.initial", "double")
      m1_4[20, 8] = m1_2[2, 8]
      check_close(m1_3, m1_4, "m1 read 2")
    end

    def test_m2
      r = @r
      md = RRTest::MultiDim
      rng = RRTest::LFSRSeqGen.new(1234, "multidimarray_test_double")
      check_equal(5, r.m2.dim_count, "m2 dim_count")
      check_close(r.m2.dimensions, [10, 10, 10, 10, 10], "m2 dimensions")
      m1 = md.fill_double(rng, [10, 10, 10, 10, 10])
      m2 = md.fill_double(rng, [2, 8, 8, 2, 2])
      m2_1 = md.sub(m2, [0, 2, 0, 0, 0], [1, 5, 5, 2, 1])
      m3 = m1.dup
      md.set_sub(m3, [2, 2, 3, 3, 4], m2_1)
      m4 = md.sub(m3, [4, 2, 2, 8, 0], [2, 2, 1, 1, 10])
      m5 = Numo::DFloat.zeros(4, 4, 4, 4, 10)
      md.set_sub(m5, [2, 1, 2, 1, 0], m4)

      r.m2.write([0, 0, 0, 0, 0], m1, [0, 0, 0, 0, 0], m1.shape)
      m1_2 = Numo::DFloat.zeros(10, 10, 10, 10, 10)
      r.m2.read([0, 0, 0, 0, 0], m1_2, [0, 0, 0, 0, 0], m1.shape)
      check_close(m1, m1_2, "m2 read 1")
      r.m2.write([2, 2, 3, 3, 4], m2, [0, 2, 0, 0, 0], [1, 5, 5, 2, 1])
      m2_2 = Numo::DFloat.zeros(10, 10, 10, 10, 10)
      r.m2.read([0, 0, 0, 0, 0], m2_2, [0, 0, 0, 0, 0], m1.shape)
      check_close(m2_2, m3, "m2 read 2")
      m6 = Numo::DFloat.zeros(2, 2, 1, 1, 10)
      r.m2.read([4, 2, 2, 8, 0], m6, [0, 0, 0, 0, 0], [2, 2, 1, 1, 10])
      check_close(m4, m6, "m2 read 3")
      m7 = Numo::DFloat.zeros(4, 4, 4, 4, 10)
      r.m2.read([4, 2, 2, 8, 0], m7, [2, 1, 2, 1, 0], [2, 2, 1, 1, 10])
      check_close(m5, m7, "m2 read 4")
    end

    def test_m3
      r = @r
      md = RRTest::MultiDim
      rng = RRTest::LFSRSeqGen.new(1234, "multidimarray_test_byte")
      m1 = md.fill_uint8(rng, [1024, 1024])
      m2 = md.fill_uint8(rng, [450, 450])
      m2_1 = md.sub(m2, [20, 25], [200, 200])
      m3 = m1.dup
      md.set_sub(m3, [50, 100], m2_1)
      m4 = md.sub(m3, [65, 800], [200, 200])
      m5 = Numo::UInt8.zeros(512, 512)
      md.set_sub(m5, [100, 230], m4)

      r.m3.write([0, 0], m1, [0, 0], [1024, 1024])
      m1_2 = Numo::UInt8.zeros(1024, 1024)
      r.m3.read([0, 0], m1_2, [0, 0], [1024, 1024])
      check_array_equal(m1, m1_2, "m3 read 1")
      r.m3.write([50, 100], m2, [20, 25], [200, 200])
      m2_2 = Numo::UInt8.zeros(1024, 1024)
      r.m3.read([0, 0], m2_2, [0, 0], [1024, 1024])
      check_array_equal(m3, m2_2, "m3 read 2")
      m6 = Numo::UInt8.zeros(200, 200)
      r.m3.read([65, 800], m6, [0, 0], [200, 200])
      check_array_equal(m4, m6, "m3 read 3")
      m7 = Numo::UInt8.zeros(512, 512)
      r.m3.read([65, 800], m7, [100, 230], [200, 200])
      check_array_equal(m5, m7, "m3 read 4")
    end

    def password(p) = { "password" => RR::VarValue.new(p, "string") }

    def test_authentication(url)
      # Test two different logins
      cred1 = password("testpass1")
      r1 = RRN.connect_service(url, "testuser1", cred1)
      r1.func3(2.2, 3.3)
      RRN.disconnect_service(r1)

      cred2 = password("testpass2")
      r2 = RRN.connect_service(url, "testuser2", cred2)
      r2.func3(2.2, 3.3)
      RRN.disconnect_service(r2)

      # Check an invalid password
      r3 = nil
      check_raises(StandardError, "connect with an invalid password") do
        r3 = RRN.connect_service(url, "testuser2", cred1)
        r3.func3(2.2, 3.3)
      end
      begin
        RRN.disconnect_service(r3) unless r3.nil?
      rescue StandardError
        nil
      end

      # Check no password
      r4 = nil
      check_raises(StandardError, "connect without a password") do
        r4 = RRN.connect_service(url)
        r4.func3(2.2, 3.3)
      end
      begin
        RRN.disconnect_service(r4) unless r4.nil?
      rescue StandardError
        nil
      end
    end

    # Messages > 512 KiB must be allowed once the client has authenticated on
    # a requirevaliduser service (test_authenticated_large_transfer of
    # test_service.py)
    def test_authenticated_large_transfer(url)
      r1 = RRN.connect_service(url, "testuser1", password("testpass1"))
      begin
        r1.func3(2.2, 3.3)
        # ~800 KB argument; the server setter rejects the value, which is fine
        # as long as the connection is not dropped for an unauthorized large transfer
        begin
          r1.d2 = Numo::DFloat.zeros(100_000)
        rescue RR::ConnectionException
          raise
        rescue StandardError
          nil
        end
        r1.func3(2.2, 3.3)
      ensure
        begin
          RRN.disconnect_service(r1)
        rescue StandardError
          nil
        end
      end
    end

    def test_object_lock(url)
      lock_user = RR::RobotRaconteurNode::LOCK_USER
      lock_client = RR::RobotRaconteurNode::LOCK_CLIENT
      # Log in twice
      cred1 = password("testpass1")
      r1 = RRN.connect_service(url, "testuser1", cred1)
      # Log in again with "testuser1" username
      cred2 = password("testpass2")
      r2 = RRN.connect_service(url, "testuser1", cred1)
      r1_o = r1.get_o1
      r1_o_o2 = r1_o.get_o2_1
      r2_o = r2.get_o1
      r2_o_o2 = r2_o.get_o2_1
      r3 = RRN.connect_service(url, "testuser2", cred2)
      r3_o = r3.get_o1
      r3_o_o2 = r3_o.get_o2_1
      # Make sure all the objects work
      r1.func3(2.2, 3.3)
      r1_o.d1 = [1.0]
      r1_o_o2.data = "Hello world"
      r2.func3(2.2, 3.3)
      r2_o.d1 = [1.0]
      r2_o_o2.data = "Hello world"
      r3.func3(2.2, 3.3)
      r3_o.d1 = [1.0]
      r3_o_o2.data = "Hello world"
      # Lock the object by username
      RRN.request_object_lock(r1_o, lock_user)
      # Check that all users that should access the objects can
      r1.func3(2.2, 3.3)
      r1_o.d1 = [1.0]
      r1_o_o2.data = "Hello world"
      r2.func3(2.2, 3.3)
      r2_o.d1 = [1.0]
      r2_o_o2.data = "Hello world"
      r3.func3(2.2, 3.3)
      # Check that objects that shouldn't be able to access the objects can't
      check_raises(StandardError, "r3_o.d1 user locked") { r3_o.d1 = [1.0] }
      check_raises(StandardError, "r3_o_o2.data user locked") { r3_o_o2.data = "Hello world" }

      # Unlock and recheck all
      RRN.release_object_lock(r1_o)
      r1.func3(2.2, 3.3)
      r1_o.d1 = [1.0]
      r1_o_o2.data = "Hello world"
      r2.func3(2.2, 3.3)
      r2_o.d1 = [1.0]
      r2_o_o2.data = "Hello world"
      r3.func3(2.2, 3.3)
      r3_o.d1 = [1.0]
      r3_o_o2.data = "Hello world"
      # Relock, test that the lock is active, and then close the connection. The lock should release. The
      # second session is closed first, and should not release the lock.
      RRN.request_object_lock(r1_o, lock_user)
      check_raises(StandardError, "r3_o.d1 relocked") { r3_o.d1 = [1.0] }
      r2_o.d1 = [1.0]
      RRN.disconnect_service(r2)
      # Object still should be locked
      check_raises(StandardError, "r3_o.d1 still locked") { r3_o.d1 = [1.0] }

      # Now close the session and lock should be released
      RRN.disconnect_service(r1)
      r3_o.d1 = [1.0]
      # Reconnect the first two test sessions
      r1 = RRN.connect_service(url, "testuser1", cred1)
      r2 = RRN.connect_service(url, "testuser2", cred2)
      r1_o = r1.get_o1
      _r1_o_o2 = r1_o.get_o2_1
      r2_o = r2.get_o1
      _r2_o_o2 = r2_o.get_o2_1
      # Test the exclusive client lock
      RRN.request_object_lock(r1_o, lock_client)
      r1_o.d1 = [1.0]
      check_raises(StandardError, "r2_o.d1 client locked") { r2_o.d1 = [1.0] }
      check_raises(StandardError, "r3_o.d1 client locked") { r3_o.d1 = [1.0] }

      # Test the lock override by testsuperpass
      cred5 = password("superpass1")
      r5 = RRN.connect_service(url, "testsuperuser", cred5)
      r5_o = r5.get_o1
      RRN.release_object_lock(r5_o)
      # Make sure the lock is released
      r2_o.d1 = [1.0]
      r3_o.d1 = [1.0]
      # Close all connections
      RRN.disconnect_service(r1)
      RRN.disconnect_service(r2)
      RRN.disconnect_service(r3)
      RRN.disconnect_service(r5)
    end

    def test_monitor_lock(url)
      # The monitor lock acquires an exclusive lock to a single thread on the client.
      # This lock is for a single thread, and works for all clients and the service if
      # it is checking for monitor locks.
      r1 = RRN.connect_service(url)
      r2 = RRN.connect_service(url)
      r1_o = r1.get_o1
      r1_o_o2 = r1_o.get_o2_1
      r2_o = r2.get_o1
      r2_o_o2 = r2_o.get_o2_1
      # Make sure everything works
      r1.func3(2.2, 3.3)
      r1_o.d1 = [1.0]
      r1_o_o2.data = "Hello world"
      r2.func3(2.2, 3.3)
      r2_o.d1 = [1.0]
      r2_o_o2.data = "Hello world"
      # Make sure that locks work as expected
      t1 = false
      t2 = false
      e1 = TestEvent.new
      f1_done = TestEvent.new
      threaderr = nil

      f1 = lambda do
        begin
          r2.func3(2.2, 3.3)
          r2_o_o2.data = "Hello world"

          e1.set
          RRN.monitor_enter(r2_o)
          check(!t1, "t1 set while the monitor lock was held by the other client")
          t2 = true

          r2_o.d1 = [0.0]
          RRN.monitor_exit(r2_o)
        rescue Exception => e # rubocop:disable Lint/RescueException
          threaderr = e
        end
        f1_done.set
      end

      RRN.monitor(r1_o) do
        RRN.post_to_thread_pool(&f1)
        t1 = true

        sleep 0.01
        r1.func3(2.2, 3.3)
        r1_o.d1 = [0.0]
        check(!t2, "t2 set while the monitor lock was held")
        t1 = false
      end

      sleep 0.5
      check(f1_done.wait(10), "monitor lock thread did not finish")
      raise threaderr if threaderr

      RRN.disconnect_service(r1)
      RRN.disconnect_service(r2)
    end

    def test_async(url)
      async_wait = TestEvent.new
      async_err = [nil]

      err = lambda do |e|
        async_err[0] = e
        async_wait.set
        log("async error: #{e.inspect}")
      end
      # Runs a step of the chain: reports errors raised in it
      step = lambda do |&blk|
        blk.call
      rescue Exception => e # rubocop:disable Lint/RescueException
        err.call(e)
      end

      cred1 = password("testpass1")
      RRN.async_connect_service(url, "testuser1", cred1) do |r, e0|
        next err.call(e0) if e0

        step.call do
          r.async_get_d2 do |value, e2|
            next err.call(e2) if e2

            step.call do
              check_close(value, tv("ts1.d2.to_client", "double"), "async d2")
              r.async_set_d2(tv("ts1.d2.to_service", "double")) do |e3|
                next err.call(e3) if e3

                step.call do
                  r.async_func1 do |e4|
                    next err.call(e4) if e4

                    step.call do
                      r.async_func3(2, 3.45) do |ret, e5|
                        next err.call(e5) if e5

                        step.call do
                          check_equal(5.45, ret, "async func3")
                          r.async_func_errtest do |e6|
                            step.call do
                              check(!e6.nil?, "async func_errtest must fail")
                              r.async_get_o1 do |o1, e7|
                                next err.call(e7) if e7

                                step.call do
                                  check(!o1.nil?, "async o1 is nil")
                                  o1.d1 = 10.2
                                  _dd = o1.d1
                                  async_pipe_chain(r, err, step, async_wait)
                                end
                              end
                            end
                          end
                        end
                      end
                    end
                  end
                end
              end
            end
          end
        end
      end

      check(async_wait.wait(60), "async test timed out")
      raise async_err[0] if async_err[0]
    end

    private

    # Second half of test_async (TestAsync8..TestAsync15)
    def async_pipe_chain(r, err, step, async_wait)
      r.p1.async_connect(-1) do |e1, e8|
        next err.call(e8) if e8

        step.call do
          e1.async_send_packet([1, 2, 3, 4]) do |_pnum, e9|
            next err.call(e9) if e9

            step.call do
              e1.async_close do |e10|
                next err.call(e10) if e10

                step.call do
                  r.w1.async_connect do |w1, e11|
                    next err.call(e11) if e11

                    step.call do
                      w1.out_value = 0.0
                      w1.async_close do |e12|
                        next err.call(e12) if e12

                        step.call do
                          RRN.async_request_object_lock(r, RR::RobotRaconteurNode::LOCK_CLIENT) do |res, e13|
                            next err.call(e13) if e13
                            next err.call(RuntimeError.new("lock result #{res}")) unless res == "OK"

                            step.call do
                              RRN.async_release_object_lock(r) do |res2, e14|
                                next err.call(e14) if e14
                                next err.call(RuntimeError.new("unlock result #{res2}")) unless res2 == "OK"

                                step.call do
                                  RRN.async_disconnect_service(r) { async_wait.set }
                                end
                              end
                            end
                          end
                        end
                      end
                    end
                  end
                end
              end
            end
          end
        end
      end
    end
  end
end
