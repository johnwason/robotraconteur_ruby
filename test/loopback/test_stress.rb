# frozen_string_literal: true

require_relative "../test_helper"

# Repeated connects and many concurrent calls and events: no deadlock, and the
# native object heap (directors held for C++) returns to its size.
module StressTest
  PORT = 22_344
  SVC = "com.robotraconteur.rrtest.stress"
  ROBDEF = <<~ROBDEF
    service com.robotraconteur.rrtest.stress
    stdver 0.10

    object Root
      function double add(double a, double b)
      function void fire(int32 n)
      function double call_back(double x)
      event ev(int32 i)
      callback double cb(double x)
      wire double w [readonly]
    end
  ROBDEF

  class Root
    attr_accessor :ev, :cb, :w

    def add(a, b) = a + b

    def fire(n)
      n.times { |i| @ev.fire(i) }
    end

    def call_back(x)
      @cb.get_client_function(RobotRaconteur::ServerEndpoint.current_endpoint).call(x)
    end
  end

  def self.start
    return if @started

    f = RobotRaconteur::NodeSetupFlags
    @setup = RobotRaconteur::ServerNodeSetup.new(
      "ruby_stress_test", PORT,
      flags: f::ENABLE_TCP_TRANSPORT | f::TCP_TRANSPORT_START_SERVER | f::TCP_TRANSPORT_LISTEN_LOCALHOST
    )
    RobotRaconteur::RRN.register_service_type(ROBDEF)
    @root = Root.new
    RobotRaconteur::RRN.register_service("stress", "#{SVC}.Root", @root)
    @started = true
    Minitest.after_run { @setup.close }
  end

  class << self
    attr_reader :root
  end

  URL = "rr+tcp://localhost:#{PORT}?service=stress"
end

class TestStress < Minitest::Test
  include RobotRaconteur

  def setup
    StressTest.start
  end

  def connect_use_disconnect
    c = RRN.connect_service(StressTest::URL)
    got = Queue.new
    c.ev.connect { |i| got << i }
    c.cb.function = ->(x) { x * 2 }
    assert_in_delta 3.0, c.add(1, 2)
    assert_in_delta 8.0, c.call_back(4)
    wc = c.w.connect
    q = Queue.new
    c.async_add(2, 3) { |v, err| q << [v, err] }
    assert_equal [5.0, nil], Timeout.timeout(5) { q.pop }
    c.fire(3)
    # events are dispatched on pool threads: order is not guaranteed
    assert_equal [0, 1, 2], Timeout.timeout(5) { Array.new(3) { got.pop } }.sort
    wc.close
    RRN.disconnect_service(c)
  end

  def test_repeated_connect_disconnect
    connect_use_disconnect
    GC.start
    sleep 0.2
    base = RobotRaconteur.native_object_count
    30.times { connect_use_disconnect }
    t = Time.now
    loop do
      GC.start
      count = RobotRaconteur.native_object_count
      break if count <= base + 2

      flunk "native object heap grew from #{base} to #{count}" if Time.now - t > 5
      sleep 0.1
    end
  end

  def test_concurrent_calls_and_events
    c = RRN.connect_service(StressTest::URL)
    received = Queue.new
    c.ev.connect { |i| received << i }
    c.cb.function = ->(x) { x + 1 }
    errors = Queue.new
    threads = Array.new(6) do |k|
      Thread.new do
        100.times do |i|
          errors << "add #{k}/#{i}" unless c.add(k, i) == k + i
          errors << "cb #{k}/#{i}" unless c.call_back(i) == i + 1
        end
      rescue StandardError => e
        errors << e
      end
    end
    firer = Thread.new { 10.times { c.fire(100) } }
    Timeout.timeout(60) do
      threads.each(&:join)
      firer.join
    end
    assert_empty Array.new(errors.size) { errors.pop }
    Timeout.timeout(10) { 1000.times { received.pop } }
  ensure
    RRN.disconnect_service(c) if c
  end
end
