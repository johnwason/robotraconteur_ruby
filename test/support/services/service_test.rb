# frozen_string_literal: true

require "monitor"
require "robotraconteur"
require_relative "../test_vectors"
require_relative "../multidim_util"
require_relative "service_check"

# Port of the Python test service com.robotraconteur.testing.TestService1
# (test/python/RobotRaconteurTest/ServiceTest.py of the core): testroot_impl
# and its sub-objects, with the same values and behavior.
module RRTest
  module ServiceTest1
    TS1 = "com.robotraconteur.testing.TestService1"
    TS2 = "com.robotraconteur.testing.TestService2"

    module Util
      include ServiceCheck

      def tv(name, type = "double")
        RRTest.get_test_vector(name, type)
      end

      # numpy array(get_test_vector(name)).reshape(dims, order="F")
      def tv_md(name, type = "double", cls = Numo::DFloat)
        RRTest::MultiDim.from_column_major(tv(name, type), tv("#{name}.dims", "uint32"), cls)
      end

      def ca(actual, desired)
        assert_allclose(actual, desired)
      end
    end

    class TestRoot
      include Util

      attr_reader :m1, :m2, :m3, :tcptransport
      attr_accessor :ev1, :ev2, :cb1, :cb2, :cb3, :cb_meaning_of_life, :cb_errtest

      def initialize(tcptransport)
        @o1 = Sub1.new
        @o2 = {}
        @o2_lock = Monitor.new
        @o3 = {}
        @o3_lock = Monitor.new
        @o4 = {}
        @o4_lock = Monitor.new
        @o5 = Sub1.new
        @o6 = Sub1.new

        @packet_sent = false
        @p1_lock = Monitor.new
        @ack_recv = false
        @packetnum = nil
        @p1 = nil

        @p2 = nil
        @p2_lock = Monitor.new

        @ev1 = RobotRaconteur::EventHook.new

        @m1 = RobotRaconteur::ArrayMemory.new(Numo::DFloat.cast(tv("ts1.m1.initial")))
        @m2 = RobotRaconteur::MultiDimArrayMemory.new(Numo::DFloat.zeros(10, 10, 10, 10, 10))
        @m3 = RobotRaconteur::MultiDimArrayMemory.new(Numo::UInt8.zeros(1024, 1024))

        @broadcastpipe = nil
        @broadcastwire = nil
        @tcptransport = tcptransport
        @timers = []
      end

      def rr_service_object_init(_ctx, _service_path)
        @node = RobotRaconteur::RRN
        @teststruct1_type = @node.get_structure_type("#{TS1}.teststruct1")
        @teststruct2_type = @node.get_structure_type("#{TS1}.teststruct2")
        @ostruct2_type = @node.get_structure_type("#{TS2}.ostruct2")

        t = @node.create_timer(0.025) do |_ev|
          100.times { |i| @broadcastpipe.async_send_packet(i.to_f) {} }
        rescue StandardError
          nil
        end
        t.start
        t2 = @node.create_timer(0.025) do |_ev|
          100.times { |i| @wirebroadcaster.out_value = i.to_f }
        rescue StandardError
          nil
        end
        t2.start
        @timers << t << t2
      end

      # -- properties

      def d1 = 12.345
      def d1=(v)
        check(v == 3.456)
      end

      def d2 = tv("ts1.d2.to_client")
      def d2=(v)
        ca(v, tv("ts1.d2.to_service"))
      end

      def d3 = tv("ts1.d3.to_client")
      def d3=(v)
        ca(v, tv("ts1.d3.to_service"))
      end

      def d4 = tv("ts1.d4.to_client")
      def d4=(v)
        ca(v, tv("ts1.d4.to_service"))
      end

      def d5 = tv_md("ts1.d5.to_client")
      def d5=(v)
        ca(v, tv_md("ts1.d5.to_service"))
      end

      def d6 = tv_md("ts1.d6.to_client")
      def d6=(v)
        ca(v, tv_md("ts1.d6.to_service"))
      end

      def s1 = 7.8573
      def s1=(_v); end

      def s2 = tv("ts1.s2.to_client", "single")
      def s2=(_v); end

      def i8_1 = -66
      def i8_1=(v)
        check(v == 45)
      end

      def i8_2 = tv("ts1.i8_2.to_client", "int8")
      def i8_2=(v)
        assert_array_equal(v, tv("ts1.i8_2.to_service", "int8"))
      end

      def u8_1 = 222
      def u8_1=(v)
        check(v == 232)
      end

      def u8_2 = tv("ts1.u8_2.to_client", "uint8")
      def u8_2=(v)
        assert_array_equal(v, tv("ts1.u8_2.to_service", "uint8"))
      end

      def u8_3 = tv_md("ts1.u8_3.to_client", "uint8", Numo::UInt8)
      def u8_3=(v)
        exp = tv_md("ts1.u8_3.to_service", "uint8", Numo::UInt8)
        check(v.shape == exp.shape)
        assert_array_equal(v, exp)
      end

      def i16_1 = -13_428
      def i16_1=(v)
        check(v == 2387)
      end

      def i16_2 = tv("ts1.i16_2.to_client", "int16")
      def i16_2=(v)
        assert_array_equal(v, tv("ts1.i16_2.to_service", "int16"))
      end

      def u16_1 = 60_981
      def u16_1=(v)
        check(v == 54_732)
      end

      def u16_2 = tv("ts1.u16_2.to_client", "uint16")
      def u16_2=(v)
        assert_array_equal(v, tv("ts1.u16_2.to_service", "uint16"))
      end

      def i32_1 = 898_734
      def i32_1=(v)
        check(v == -9_837_284)
      end

      def i32_2 = tv("ts1.i32_2.to_client", "int32")
      def i32_2=(v)
        assert_array_equal(v, tv("ts1.i32_2.to_service", "int32"))
      end

      I32_HUGE_LEN = 2_621_440

      def i32_huge = Numo::Int32.new(I32_HUGE_LEN).seq
      def i32_huge=(v)
        check(v.size == I32_HUGE_LEN)
        check(Numo::Int32.cast(v).eq(-Numo::Int32.new(I32_HUGE_LEN).seq).all?)
      end

      def u32_1 = 547_919_123
      def u32_1=(v)
        check(v == 1_550_099_195)
      end

      def u32_2 = tv("ts1.u32_2.to_client", "uint32")
      def u32_2=(v)
        assert_array_equal(v, tv("ts1.u32_2.to_service", "uint32"))
      end

      def i64_1 = -1_357_833_931_563_696_072
      def i64_1=(v)
        check(v == 8_621_740_821_050_813_024)
      end

      def i64_2 = tv("ts1.i64_2.to_client", "int64")
      def i64_2=(v)
        assert_array_equal(v, tv("ts1.i64_2.to_service", "int64"))
      end

      def u64_1 = 13_389_861_970_863_644_378
      def u64_1=(v)
        check(v == 1_465_640_522_145_789_825)
      end

      def u64_2 = tv("ts1.u64_2.to_client", "uint64")
      def u64_2=(v)
        assert_array_equal(v, tv("ts1.u64_2.to_service", "uint64"))
      end

      def str1 = "Hello Client!"
      def str1=(v)
        check(v == "Hello Server!")
      end

      def teststruct2(mydat)
        @teststruct2_type.new(mydat: mydat)
      end

      def struct1
        s1 = @teststruct1_type.new
        s1.dat1 = tv("ts1.struct1.dat1.to_client")
        s1.str2 = "Hello world!"
        s1.vec3 = { 1 => "Hello Client!", 2 => "Hello Client, again", 4372 => "This is yet another test string" }
        s1.dict4 = { "teststring1" => "Hello Client!", "teststring2" => "Hello Client, again",
                     "anotherstr" => "This is yet another test string" }
        s1.list5 = ["Hello Client!", "Hello Client, again", "This is yet another test string"]
        s1.struct1 = teststruct2(tv("ts1.struct1.struct1_mydat.to_client"))
        s1_dstruct2_1 = teststruct2(tv("ts1.struct1.dstruct2_1.to_client"))
        s1_dstruct2_2 = teststruct2(tv("ts1.struct1.dstruct2_3.to_client"))
        s1.dstruct2 = { "test1" => s1_dstruct2_1, "anothertest" => s1_dstruct2_2 }
        s1.lstruct3 = [s1_dstruct2_1, s1_dstruct2_2]
        s1.multidimarray = tv_md("ts1.struct1.multidimarray.to_client")
        s1.var3 = RobotRaconteur::VarValue.new("This is a vartype string", "string")
        s1
      end

      def struct1=(value)
        ca(value.dat1, tv("ts1.struct1.dat1.to_service"))
        check(value.str2 == "Hello world 2!")
        check(value.vec3.size == 4)
        check(value.vec3[10] == "Hello Server!")
        check(value.vec3[11] == "Hello Server, again")
        check(value.vec3[46_372] == "Test string!")
        check(value.vec3[46_373] == "Test string again")
        check(value.dict4.size == 2)
        check(value.dict4["cteststring1"] == "Hello Server!")
        check(value.dict4["cteststring2"] == "Hello Server, again")
        ca(value.struct1.mydat, tv("ts1.struct1.struct1_mydat.to_service"))
        check(value.dstruct2.size == 2)
        ca(value.dstruct2["ctest1"].mydat, tv("ts1.struct1.dstruct2_1.to_service"))
        ca(value.dstruct2["anothertest"].mydat, tv("ts1.struct1.dstruct2_2.to_service"))
        check(value.lstruct3.size == 2)
        ca(value.lstruct3[0].mydat, tv("ts1.struct1.dstruct2_1.to_service"))
        ca(value.lstruct3[1].mydat, tv("ts1.struct1.dstruct2_2.to_service"))
        ca(value.multidimarray, tv_md("ts1.struct1.multidimarray.to_service"))
        ca(value.var3.data, tv("ts1.struct1.var3.to_service"))
      end

      def struct2 = teststruct2(tv("ts1.struct2.to_client"))
      def struct2=(value)
        ca(value.mydat, tv("ts1.struct2.to_service"))
      end

      def struct3 = @ostruct2_type.new(a1: tv("ts1.struct3.to_client"))
      def struct3=(value)
        ca(value.a1, tv("ts1.struct3.to_service"))
      end

      def is_d1 = { 9285 => 1.643392e-01, 74_822 => 1.537133e+09, 4 => 1.369505e-03 }
      def is_d1=(value)
        check(value.size == 3)
        check(value[928] == 4.074501e-07)
        check(value[394_820] == -4.535303e+05)
        check(value[623] == -2.956241e-20)
      end

      def is_d2 = { "testval1" => -1.079664e+16, "testval2" => 2.224846e+00 }
      def is_d2=(value)
        check(value.size == 2)
        check(value["testval3"] == 5.242474e+10)
        check(value["testval4"] == 2.208636e+08)
      end

      def is_d3 = { 12 => tv("ts1.is_d3.to_client.a"), 832 => tv("ts1.is_d3.to_client.b") }
      def is_d3=(value)
        check(value.size == 2)
        ca(value[47], tv("ts1.is_d3.to_service.a"))
        ca(value[324], tv("ts1.is_d3.to_service.b"))
      end

      def is_d4 = { "testval1" => tv("ts1.is_d4.to_client.a"), "testval2" => tv("ts1.is_d4.to_client.b") }
      def is_d4=(value)
        check(value.size == 2)
        ca(value["testval3"], tv("ts1.is_d4.to_service.a"))
        ca(value["testval4"], tv("ts1.is_d4.to_service.b"))
      end

      def is_d5 = { 564 => tv_md("ts1.is_d5.to_client") }
      def is_d5=(value)
        check(value.size == 1)
        ca(value[328], tv_md("ts1.is_d5.to_service"))
      end

      def is_d6 = { "testval1" => tv_md("ts1.is_d6.to_client") }
      def is_d6=(value)
        # (the Python service returns, instead of raising, for a wrong count)
        return if value.size != 1

        ca(value["testval2"], tv_md("ts1.is_d6.to_service"))
      end

      def is_str1 = { 23 => "Hello server" }
      def is_str1=(value)
        check(value.size == 1)
        check(value[24] == "Hello client")
      end

      def is_str2 = { "testval1" => "Hello server" }
      def is_str2=(value)
        check(value.size == 1)
        check(value["testval2"] == "Hello client")
      end

      def is_struct1 = { 748 => teststruct2(tv("ts1.is_struct1.to_client")) }
      def is_struct1=(value)
        check(value.size == 1)
        ca(value[372].mydat, tv("ts1.is_struct1.to_service"))
      end

      def is_struct2 = { "testval1" => teststruct2(tv("ts1.is_struct2.to_client")) }
      def is_struct2=(value)
        check(value.size == 1)
        ca(value["testval2"].mydat, tv("ts1.is_struct2.to_service"))
      end

      def list_d1 = [1.643392e-01, 1.537133e+09, 1.369505e-03]
      def list_d1=(value)
        check(value.size == 3)
        check(value[0] == 4.074501e-07)
        check(value[1] == -4.535303e+05)
        check(value[2] == -2.956241e-20)
      end

      def list_d3 = [tv("ts1.is_d3.to_client.a"), tv("ts1.is_d3.to_client.b")]
      def list_d3=(value)
        check(value.size == 2)
        ca(value[0], tv("ts1.is_d3.to_service.a"))
        ca(value[1], tv("ts1.is_d3.to_service.b"))
      end

      def list_d5 = [tv_md("ts1.is_d5.to_client")]
      def list_d5=(value)
        check(value.size == 1)
        ca(value[0], tv_md("ts1.is_d5.to_service"))
      end

      def list_str1 = ["Hello server"]
      def list_str1=(value)
        check(value.size == 1)
        check(value[0] == "Hello client")
      end

      def list_struct1 = [teststruct2(tv("ts1.is_struct1.to_client"))]
      def list_struct1=(value)
        check(value.size == 1)
        ca(value[0].mydat, tv("ts1.is_struct1.to_service"))
      end

      # (not a member of testroot; kept as in the Python service)
      def is_struct3 = @ostruct2_type.new(a1: tv("ts1.struct3.to_client"))
      def is_struct3=(value)
        ca(value.a1, tv("ts1.struct3.to_service"))
      end

      def var_num = RobotRaconteur::VarValue.new(Numo::Int32.cast(tv("ts1.var_num.to_client", "int32")), "int32[]")
      def var_num=(value)
        assert_array_equal(value.data, tv("ts1.var_num.to_service", "int32"))
      end

      def var_str = RobotRaconteur::VarValue.new("Hello Client!", "string")
      def var_str=(value)
        check(value.data == "Hello Server!")
      end

      def var_struct
        RobotRaconteur::VarValue.new(teststruct2(tv("ts1.var_struct.to_client")), "#{TS1}.teststruct2")
      end

      def var_struct=(value)
        ca(value.data.mydat, tv("ts1.var_struct.to_service"))
      end

      def var_vector = RobotRaconteur::VarValue.new({ 10 => "Hello Client!" }, "string{int32}")
      def var_vector=(value)
        check(value.data.size == 1)
        check(value.data[11].data == "Hello Server!")
      end

      def var_dictionary = RobotRaconteur::VarValue.new({ "test1" => "Hello Client!" }, "string{string}")
      def var_dictionary=(value)
        check(value.data.size == 1)
        check(value.data["test2"].data == "Hello Server!")
      end

      def var_list = RobotRaconteur::VarValue.new(["Hello Client!"], "string{list}")
      def var_list=(value)
        check(value.data.size == 1)
        check(value.data[0].data == "Hello Server!")
      end

      def var_multidimarray = RobotRaconteur::VarValue.new(tv_md("ts1.var_multidimarray.to_client"), "double[*]")
      def var_multidimarray=(value)
        ca(value.data, tv_md("ts1.var_multidimarray.to_service"))
      end

      # The Python service raises a plain Exception, which the Python binding
      # sends as an UnknownError. The C++ client expects a RemoteError (a C++
      # std::exception), so raise one explicitly as the Go test service does.
      def errtest
        raise RobotRaconteur::RobotRaconteurRemoteException.new("std::runtime_error", "This is a test")
      end

      def errtest=(_value)
        raise RobotRaconteur::RobotRaconteurRemoteException.new("std::runtime_error", "This is a test")
      end

      def nulltest = nil
      def nulltest=(value)
        check(value.nil?)
      end

      # -- functions

      def func1
        t = @node.create_timer(1, true) do |_ev|
          @ev1.fire
        rescue StandardError => e
          RobotRaconteur.log_exception(e, "func1 timer")
        end
        t.start
        nil
      end

      def func2(d1, d2)
        t = @node.create_timer(1, true) do |_ev|
          @ev2.fire(d1, teststruct2([d2]))
        rescue StandardError => e
          RobotRaconteur.log_exception(e, "func2 timer")
        end
        t.start
        nil
      end

      def func3(d1, d2)
        # The Python service prints the authenticated user and the TLS state
        begin
          RobotRaconteur::ServerEndpoint.current_authenticated_user
        rescue StandardError
          nil
        end
        @node.now_utc
        if @tcptransport
          ep = RobotRaconteur::ServerEndpoint.current_endpoint
          if @tcptransport.IsTransportConnectionSecure(ep) && @tcptransport.IsSecurePeerIdentityVerified(ep)
            @tcptransport.GetSecurePeerIdentity(ep)
          end
        end
        d1 + d2
      end

      def meaning_of_life = 42

      def func_errtest
        raise RobotRaconteur::RobotRaconteurRemoteException.new("std::runtime_error", "This is a test")
      end

      def func_errtest1
        raise RobotRaconteur::DataTypeException, "This is a test 1"
      end

      def func_errtest2
        raise RobotRaconteur.remote_exception_class("#{TS1}.testexception1").new("This is a test 2")
      end

      def func_errtest3
        raise RobotRaconteur.remote_exception_class("#{TS2}.testexception3").new("This is a test 3")
      end

      # -- objrefs

      def get_o1 = [@o1, "#{TS1}.sub1"]

      def get_o2(ind)
        iind = Integer(ind)
        @o2_lock.synchronize do
          @o2[iind] ||= Sub1.new.tap { |o| o.i_ind = iind }
          [@o2[iind], "#{TS1}.sub1"]
        end
      end

      def get_o3(ind)
        iind = Integer(ind)
        @o3_lock.synchronize do
          @o3[iind] ||= Sub1.new.tap { |o| o.i_ind = iind }
          [@o3[iind], "#{TS1}.sub1"]
        end
      end

      def get_o4(ind)
        iind = ind.to_s
        @o4_lock.synchronize do
          @o4[iind] ||= Sub1.new.tap { |o| o.s_ind = iind }
          [@o4[iind], "#{TS1}.sub1"]
        end
      end

      def get_o5 = [@o5, "#{TS1}.sub1"]

      def get_o6
        case @o6
        when Sub1 then [@o6, "#{TS1}.sub1"]
        when Sub2 then [@o6, "#{TS1}.sub2"]
        when SubObj then [@o6, "#{TS2}.subobj"]
        end
      end

      def o6_op(op)
        # Replace the object before releasing the path, as the C++ test service does: a request that resolves o6
        # between the release and the replacement would cache the old object again
        @o6 = case op
              when 0 then Sub1.new
              when 1 then Sub2.new
              when 2 then SubObj.new
              else raise RobotRaconteur::InvalidArgumentException, "Unknown op number"
              end
        begin
          RobotRaconteur::ServerContext.current.release_service_path(
            "#{RobotRaconteur::ServerContext.current_service_path}.o6"
          )
        rescue RobotRaconteur::ServiceException
          nil # o6 was not requested yet
        rescue StandardError => e
          RobotRaconteur.log_exception(e, "o6_op")
        end
        nil
      end

      # -- pipes

      attr_reader :p1, :p2

      def p1=(value)
        @p1 = value
        value.pipe_connect_callback = method(:p1_connect_callback)
      end

      def p1_connect_callback(p)
        p.request_packet_ack = true
        p.packet_received_event.connect(method(:p1_packet_received))
        p.packet_ack_received_event.connect(method(:p1_packet_ack_received))
      end

      def p1_packet_received(p)
        @node.post_to_thread_pool do
          sleep 0.5
          @p1_lock.synchronize do
            while p.available.positive?
              dat = p.receive_packet
              pnum = p.send_packet(dat)
              unless @packet_sent
                @packetnum = pnum
                @packet_sent = true
              end
            end
          end
        rescue StandardError
          nil
        end
      end

      def p1_packet_ack_received(_p, packetnum)
        @ack_recv = true if packetnum == @packetnum
      end

      def p2=(value)
        @p2 = value
        value.pipe_connect_callback = method(:p2_connect_callback)
      end

      def p2_connect_callback(p)
        p.packet_received_event.connect(method(:p2_packet_received))
      end

      def p2_packet_received(p)
        sleep 0.5
        @p2_lock.synchronize do
          while p.available.positive?
            dat = p.receive_packet
            p.send_packet(dat)
          end
        end
      rescue StandardError
        nil
      end

      def pipe_check_error
        check(@ack_recv, "pipe packet ack not received")
        nil
      end

      # -- callbacks

      def test_callbacks
        ep = RobotRaconteur::ServerEndpoint.current_endpoint
        cb1.get_client_function(ep).call
        cb2.get_client_function(ep).call(739.2, 0.392)
        res = cb3.get_client_function(ep).call(34, 45)
        check(res == (34 + 45 + 3.14))
        check(cb_meaning_of_life.get_client_function(ep).call == 42)
        raised = false
        begin
          cb_errtest.get_client_function(ep).call
        rescue StandardError
          raised = true
        end
        check(raised, "cb_errtest did not raise")
        nil
      end

      attr_reader :broadcastpipe

      def broadcastpipe=(value)
        check(@broadcastpipe.nil?, "Pipe already set")
        @broadcastpipe = RobotRaconteur::PipeBroadcaster.new(value, 3)
        check(@broadcastpipe.max_backlog == 3)
        @broadcastpipe.max_backlog = 3
      end

      # -- wires

      attr_reader :w1, :w2, :w3

      def w1=(value)
        @w1 = value
        value.wire_connect_callback = method(:w1_connect_callback)
      end

      def w1_connect_callback(w)
        w.wire_value_changed.connect(method(:w1_value_changed))
      end

      def w1_value_changed(w, _value, _time)
        w.out_value = w.in_value
      rescue RobotRaconteur::InvalidOperationException
        nil # the client closed the connection
      end

      def w2=(value)
        @w2 = value
        value.wire_connect_callback = method(:w2_connect_callback)
      end

      def w2_connect_callback(w)
        w.wire_value_changed.connect(method(:w2_value_changed))
      end

      def w2_value_changed(w, _value, _time)
        w.out_value = w.in_value
      rescue RobotRaconteur::InvalidOperationException
        nil # the client closed the connection
      end

      def w3=(value)
        @w3 = value
        value.wire_connect_callback = method(:w3_connect_callback)
      end

      def w3_connect_callback(w)
        w.wire_value_changed.connect(method(:w3_value_changed))
      end

      def w3_value_changed(w, _value, _time)
        w.out_value = w.in_value
      rescue RobotRaconteur::InvalidOperationException
        nil # the client closed the connection
      end

      attr_reader :broadcastwire

      def broadcastwire=(value)
        check(@broadcastwire.nil?, "Value already set")
        @broadcastwire = value
        @wirebroadcaster = RobotRaconteur::WireBroadcaster.new(value)
      end
    end

    class Sub1
      attr_accessor :d1, :d2, :s_ind, :i_ind

      def initialize
        @d1 = nil
        @d2 = nil
        @s_ind = ""
        @i_ind = 0

        @o2_1 = Sub2.new
        @o2_2 = {}
        @o2_2_lock = Monitor.new
        @o2_3 = {}
        @o2_3_lock = Monitor.new

        @lock = RobotRaconteur::ServiceMonitorLock.new
      end

      # timeout in milliseconds (-1 for none); raises RequestTimeoutException on timeout
      def rr_monitor_enter(timeout)
        @lock.enter(timeout)
      end

      def rr_monitor_exit
        @lock.exit
      end

      def get_o2_1 = [@o2_1, "#{TS1}.sub2"]

      def get_o2_2(ind)
        iind = Integer(ind)
        @o2_2_lock.synchronize do
          @o2_2[iind] ||= Sub2.new.tap { |o| o.i_ind = iind }
          [@o2_2[iind], "#{TS1}.sub2"]
        end
      end

      def get_o2_3(ind)
        iind = ind.to_s
        @o2_3_lock.synchronize do
          @o2_3[iind] ||= Sub2.new.tap { |o| o.s_ind = iind }
          [@o2_3[iind], "#{TS1}.sub2"]
        end
      end
    end

    class Sub2
      attr_accessor :s_ind, :i_ind, :data

      def initialize
        @s_ind = ""
        @i_ind = 0
        @data = ""
        @o3_1 = {}
        @o3_1_lock = Monitor.new
      end

      def get_o3_1(ind)
        iind = ind.to_s
        @o3_1_lock.synchronize do
          @o3_1[iind] ||= Sub3.new.tap { |o| o.ind = iind }
          [@o3_1[iind], "#{TS1}.sub3"]
        end
      end

      # (the Python service prints the context and path)
      def rr_service_object_init(_context, _service_path); end
    end

    class Sub3
      attr_accessor :ind, :data2, :data3

      def initialize
        @ind = ""
        @data2 = ""
        @data3 = 0.0
      end

      def add(d) = d + 42
    end

    class SubObj
      def add_val(v) = v + 1
    end
  end
end
