# frozen_string_literal: true

# Runs the ported Python client tests (test/support/clienttests) against the
# upstream C++ test server (robotraconteur_test_server, $RR_TEST_BIN), as
# test_service.py, test_service2.py and test_service3.py of the core do.

require_relative "../test_helper"
require "socket"
require "json"
require_relative "../support/clienttests/service_test_client"
require_relative "../support/clienttests/service_test_client2"
require_relative "../support/clienttests/service_test_client3"

module InteropServer
  PORT = 22_222
  BIN = File.join(ENV.fetch("RR_TEST_BIN", ""), "robotraconteur_test_server")
  # No discovery, and TCP on localhost only: the tests must not reach the network
  ARGS = ["--robotraconteur-discovery-listening-enable=false", "--robotraconteur-discovery-announce-enable=false",
          "--robotraconteur-tcp-listen-localhost=true"].freeze
  STARTED_LINE = "Server started, press enter to quit"

  class << self
    attr_reader :skip_reason

    def url(service)
      "rr+tcp://localhost:#{PORT}?service=#{service}"
    end

    def running?
      !@pid.nil? && @skip_reason.nil?
    end

    def start
      unless File.executable?(BIN)
        @skip_reason = "C++ test server not built (#{BIN})"
        return
      end
      @stdin_r, @stdin_w = IO.pipe
      out_r, out_w = IO.pipe
      @pid = Process.spawn(BIN, *ARGS, in: @stdin_r, out: out_w, err: $stderr)
      @stdin_r.close
      out_w.close
      started = Queue.new
      @reader = Thread.new do
        out_r.each_line do |l|
          started << true if l.chomp == STARTED_LINE
          warn "[server] #{l}" if ENV["RRTEST_VERBOSE"]
        end
      rescue IOError
        nil
      end
      ok = begin
        Timeout.timeout(30) { started.pop }
      rescue Timeout::Error
        false
      end
      raise "C++ test server did not start" unless ok

      wait_port
      setup_client_node
    end

    def wait_port
      100.times do
        TCPSocket.new("127.0.0.1", PORT).close
        return
      rescue SystemCallError
        sleep 0.05
      end
      raise "C++ test server port #{PORT} does not accept connections"
    end

    def setup_client_node
      f = RobotRaconteur::NodeSetupFlags
      @setup = RobotRaconteur::ClientNodeSetup.new(
        flags: f::ENABLE_TCP_TRANSPORT | f::ENABLE_INTRA_TRANSPORT, allowed_overrides: 0
      )
    end

    def stop
      @setup&.close
      @setup = nil
      return if @pid.nil?

      begin
        @stdin_w.write("\n")
        @stdin_w.flush
      rescue IOError, SystemCallError
        nil
      end
      deadline = Time.now + 10
      loop do
        break if Process.wait(@pid, Process::WNOHANG)

        if Time.now > deadline
          warn "C++ test server did not exit, killing it"
          Process.kill("KILL", @pid)
          Process.wait(@pid)
          break
        end
        sleep 0.05
      end
      @pid = nil
      @reader&.join(2)
    end
  end
end

begin
  InteropServer.start
rescue StandardError
  InteropServer.stop
  raise
end
Minitest.after_run { InteropServer.stop }

# Tests run in name order, as the Python tests do in file order
class TestInterop < Minitest::Test
  def self.test_order = :alpha

  def setup
    skip InteropServer.skip_reason if InteropServer.skip_reason
    RRTest::ClientAssert.take_count
  end

  def teardown
    self.assertions += RRTest::ClientAssert.take_count
  end

  def run_with_timeout(secs = 120, &)
    Timeout.timeout(secs, &)
  end

  # -- test_service.py (ServiceTestClient, TestService1)

  URL1 = InteropServer.url("RobotRaconteurTestService")
  URL1_AUTH = InteropServer.url("RobotRaconteurTestService_auth")

  def member_test1
    c = RRTest::ServiceTestClient.new
    c.connect_service(URL1)
    begin
      run_with_timeout { yield c }
    ensure
      c.disconnect_service
    end
  end

  def test_ts1_01_properties = member_test1(&:test_properties)
  def test_ts1_02_functions = member_test1(&:test_functions)
  def test_ts1_03_events = member_test1(&:test_events)
  def test_ts1_04_objrefs = member_test1(&:test_obj_refs)
  def test_ts1_05_pipes = member_test1(&:test_pipes)
  def test_ts1_06_callbacks = member_test1(&:test_callbacks)
  def test_ts1_07_wires = member_test1(&:test_wires)
  def test_ts1_08_memories = member_test1(&:test_memories)

  def test_ts1_09_authentication
    run_with_timeout { RRTest::ServiceTestClient.new.test_authentication(URL1_AUTH) }
  end

  def test_ts1_10_object_lock
    run_with_timeout { RRTest::ServiceTestClient.new.test_object_lock(URL1_AUTH) }
  end

  def test_ts1_11_monitor_lock
    run_with_timeout { RRTest::ServiceTestClient.new.test_monitor_lock(URL1) }
  end

  def test_ts1_12_async
    run_with_timeout { RRTest::ServiceTestClient.new.test_async(URL1_AUTH) }
  end

  def test_ts1_13_authenticated_large_transfer
    run_with_timeout { RRTest::ServiceTestClient.new.test_authenticated_large_transfer(URL1_AUTH) }
  end

  def test_ts1_14_run_full_test
    run_with_timeout(300) { RRTest::ServiceTestClient.new.run_full_test(URL1, URL1_AUTH) }
  end

  # JsonCodec with client: (test_json_client_pulled_types of the core's
  # test_json_codec.py). The C++ server's TestService1 types are only pulled
  # by the client here: test_ts3_99 registers them locally, and runs last.
  def test_ts1_15_json_pulled_types
    typ = "com.robotraconteur.testing.TestService1.teststruct2"
    node = RobotRaconteur::RRN
    refute node.service_type_registered?("com.robotraconteur.testing.TestService1")
    c = node.connect_service(URL1)
    begin
      s = node.new_structure(typ, c)
      s.mydat = Numo::DFloat[1.5, 2.5]
      assert_raises(RobotRaconteur::RobotRaconteurException) { RobotRaconteur::JsonCodec.new.encode_value(s, typ) }

      codec = RobotRaconteur::JsonCodec.new(client: c)
      j = codec.encode_value(s, typ)
      assert_equal [1.5, 2.5], codec.decode_value(j, typ).mydat.to_a
      codec.embed_service_definitions = true
      doc = codec.encode_document(s, typ)
      robdefs = JSON.parse(doc)["$robotraconteur-robdef"]
      assert(robdefs.any? { |d| d.include?("com.robotraconteur.testing.TestService1") })
      s3, t3 = codec.decode_document(doc)
      assert_equal typ, t3
      assert_equal [1.5, 2.5], s3.mydat.to_a
    ensure
      node.disconnect_service(c)
    end
  end

  # -- test_service2.py (ServiceTestClient2, TestService3)

  URL2 = InteropServer.url("RobotRaconteurTestService2")

  def member_test2
    c = RRTest::ServiceTestClient2.new
    c.connect_service(URL2)
    begin
      run_with_timeout { yield c }
    ensure
      c.disconnect_service
    end
  end

  def test_ts2_01_wire_peek_poke = member_test2(&:test_wire_peek_poke)
  def test_ts2_02_async_wire_peek_poke = member_test2(&:async_test_wire_peek_poke)
  def test_ts2_03_enums = member_test2(&:test_enums)
  def test_ts2_04_pods = member_test2(&:test_pods)
  def test_ts2_05_memories = member_test2(&:test_memories)
  def test_ts2_06_generators = member_test2(&:test_generators)
  def test_ts2_07_named_arrays = member_test2(&:test_named_arrays)
  def test_ts2_08_named_array_memories = member_test2(&:test_named_array_memories)
  def test_ts2_09_complex = member_test2(&:test_complex)
  def test_ts2_10_complex_memories = member_test2(&:test_complex_memories)
  def test_ts2_11_nolock = member_test2(&:test_no_lock)
  def test_ts2_12_bools = member_test2(&:test_bools)
  def test_ts2_13_bool_memories = member_test2(&:test_bool_memories)
  def test_ts2_14_exception_params = member_test2(&:test_exception_params)

  def test_ts2_15_run_full_test
    run_with_timeout(300) { RRTest::ServiceTestClient2.new.run_full_test(URL2) }
  end

  # test_servicetest2_types of test_service2.py: teststruct3 pack/unpack with
  # locally registered types (the Python test uses a separate node; the Ruby
  # binding has only the node singleton, so the types are registered on it).
  # Runs last, after the clients.
  def test_ts3_99_servicetest2_types
    names = %w[TestService2 TestService1 TestService3 TestService5].map { |n| "com.robotraconteur.testing.#{n}" }
    node = RobotRaconteur::RRN
    node.register_service_types_from_files(names, [RRTest::ROBDEF_DIR])
    v = RRTest::ServiceTest2Values
    s1 = v.fill_teststruct3(node, 1000, nil)
    s1_m = node.pack_message_element(s1, "com.robotraconteur.testing.TestService3.teststruct3")
    s1_m.UpdateData
    s1_1 = node.unpack_message_element(s1_m, "com.robotraconteur.testing.TestService3.teststruct3")
    v.verify_teststruct3(s1_1, 1000)
  end

  # -- test_service3.py (ServiceTestClient3, TestService5)

  URL3 = InteropServer.url("RobotRaconteurTestService3")

  def member_test3
    c = RRTest::ServiceTestClient3.new
    c.connect_service(URL3)
    begin
      run_with_timeout { yield c }
    ensure
      c.disconnect_service
    end
  end

  def test_ts3_01_properties = member_test3(&:test_properties)
  def test_ts3_02_functions = member_test3(&:test_functions)

  def test_ts3_03_run_full_test
    run_with_timeout { RRTest::ServiceTestClient3.new.run_full_test(URL3) }
  end
end
