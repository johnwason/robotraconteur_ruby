# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../support/test_server"
require_relative "../support/clienttests/service_test_client"
require_relative "../support/clienttests/service_test_client2"
require_relative "../support/clienttests/service_test_client3"

# Runs the upstream C++ client test programs (robotraconteur_test_service,
# robotraconteur_test_service2, robotraconteur_test_service3) against the
# Ruby port of the test services hosted in this process. The C++ programs
# use the external server given by ROBOTRACONTEUR_TEST_SERVER_URL: they
# connect to <url>?service=RobotRaconteurTestService (and _auth, 2, 3).
module CrosscheckTest
  PORT = 22_233
  SERVER_URL = "rr+tcp://localhost:#{PORT}"
  PROGRAM_TIMEOUT = 300
  ARGS = %w[--robotraconteur-discovery-listening-enable=false --robotraconteur-discovery-announce-enable=false].freeze

  def self.bin_dir
    File.expand_path(ENV.fetch("RR_TEST_BIN") { File.expand_path("../../build/rr/test/out_reldebug/bin", __dir__) })
  end

  def self.program(name)
    File.join(bin_dir, name)
  end

  def self.start
    return if @started
    abort "crosscheck fixture failed before: #{@error.full_message}" if @failed

    @failed = true
    begin
      flags = RobotRaconteur::NodeSetupFlags
      @setup = RobotRaconteur::ServerNodeSetup.new(
        "ruby_crosscheck_test", PORT,
        flags: flags::ENABLE_TCP_TRANSPORT | flags::TCP_TRANSPORT_START_SERVER |
               flags::TCP_TRANSPORT_LISTEN_LOCALHOST | flags::ENABLE_INTRA_TRANSPORT |
               flags::INTRA_TRANSPORT_START_SERVER
      )
      @roots = RRTest.register_test_services(@setup.tcp_transport)
    rescue Exception => e # rubocop:disable Lint/RescueException
      @error = e
      raise
    end
    @started = true
    @failed = false
    Minitest.after_run { @setup.close }
  end

  # Runs a C++ test program; returns [exit status (nil on timeout), output]
  def self.run_program(name, timeout = PROGRAM_TIMEOUT)
    env = { "ROBOTRACONTEUR_TEST_SERVER_URL" => SERVER_URL }
    rd, wr = IO.pipe
    pid = Process.spawn(env, program(name), *ARGS, out: wr, err: wr, in: File::NULL, pgroup: true)
    wr.close
    out = +""
    reader = Thread.new { out << rd.read }
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
    status = nil
    loop do
      _, status = Process.wait2(pid, Process::WNOHANG)
      break if status
      if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        begin
          Process.kill("KILL", -pid)
        rescue Errno::ESRCH
          nil
        end
        Process.wait(pid)
        status = nil
        out << "\n*** #{name} killed after #{timeout} s ***\n"
        break
      end
      sleep 0.2
    end
    reader.join(10)
    rd.close
    [status, out]
  end
end

class TestCrosscheck < Minitest::Test
  def setup
    skip "C++ test programs not built in #{CrosscheckTest.bin_dir}" unless File.executable?(
      CrosscheckTest.program("robotraconteur_test_service")
    )
    CrosscheckTest.start
  end

  def run_cpp(name)
    status, out = CrosscheckTest.run_program(name)
    puts out if ENV["RR_CROSSCHECK_VERBOSE"]
    assert status&.success?, "#{name} failed (#{status.inspect}):\n#{out}"
  end

  # ServiceTestClient (TestService1/2) against testroot
  def test_ts1_robotraconteur_test_service
    run_cpp("robotraconteur_test_service")
  end

  # ServiceTestClient2 (TestService3) against testroot3
  def test_ts3_robotraconteur_test_service2
    run_cpp("robotraconteur_test_service2")
  end

  # ServiceTestClient3 (TestService5) against the asynchronous asynctestroot
  def test_ts5_robotraconteur_test_service3
    run_cpp("robotraconteur_test_service3")
  end
end

# The Ruby ports of the client tests against the Ruby test services (Ruby on
# both ends, over TCP)
class TestRubyClientsRubyServices < Minitest::Test
  def setup
    CrosscheckTest.start
  end

  def url(service) = "#{CrosscheckTest::SERVER_URL}?service=#{service}"

  def test_service_test_client
    Timeout.timeout(300) do
      RRTest::ServiceTestClient.new.run_full_test(url("RobotRaconteurTestService"),
                                                  url("RobotRaconteurTestService_auth"))
    end
  end

  def test_service_test_client2
    Timeout.timeout(300) { RRTest::ServiceTestClient2.new.run_full_test(url("RobotRaconteurTestService2")) }
  end

  def test_service_test_client3
    Timeout.timeout(120) { RRTest::ServiceTestClient3.new.run_full_test(url("RobotRaconteurTestService3")) }
  end
end
