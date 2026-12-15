# frozen_string_literal: true

require_relative "../test_helper"

module LoopbackTest
  PORT = 22_341
  SVC = "com.robotraconteur.rrtest.loopback"
  ROBDEF = <<~ROBDEF
    service com.robotraconteur.rrtest.loopback
    stdver 0.10

    exception TestError

    struct S1
      field double a
      field string b
    end

    namedarray NA
      field double x
      field double y
    end

    object Sub
      property string name
      function double add(double a, double b)
    end

    object Root
      property double d1
      property double[] da
      property S1 s1
      property NA na
      property int32 ro [readonly]
      property double slow
      function double add(double a, double b)
      function void void_func()
      function S1 make_s1(double a, string b)
      function void throw_err(string msg)
      function void throw_arg()
      function double delayed_add(double a, double b)
      event ev1(double a, string b)
      callback double cb1(double a)
      callback void cb2(string s)
      function void fire_ev(double a, string b)
      function double call_cb(double a)
      objref Sub sub
      objref Sub{int32} subs
      objref Sub{string} named_subs
    end
  ROBDEF

  class Sub
    attr_accessor :name

    def initialize(name)
      @name = name
    end

    def add(a, b)
      a + b + 1000
    end
  end

  class Root
    attr_accessor :d1, :da, :s1, :na, :ev1, :cb1, :cb2, :void_called
    attr_reader :ro

    def initialize
      @d1 = 1.5
      @da = Numo::DFloat[1, 2, 3]
      @ro = 42
      @sub = Sub.new("main")
      @subs = Hash.new { |h, k| h[k] = Sub.new("sub#{k}") }
      @void_called = 0
    end

    def add(a, b)
      a + b
    end

    def void_func
      @void_called += 1
      nil
    end

    def make_s1(a, b)
      RobotRaconteur::RRN.new_structure("#{SVC}.S1", a: a, b: b)
    end

    def throw_err(msg)
      raise RobotRaconteur.remote_exception_class("#{SVC}.TestError").new(msg)
    end

    def throw_arg
      raise ArgumentError, "bad argument"
    end

    # served asynchronously: the result is sent from another thread
    def async_delayed_add(a, b, handler)
      Thread.new { sleep 0.01; handler.call(a + b, nil) }
    end

    def async_get_slow(handler)
      Thread.new { handler.call(7.25, nil) }
    end

    def async_set_slow(v, handler)
      @slow = v
      handler.call(nil)
    end

    def fire_ev(a, b)
      @ev1.fire(a, b)
    end

    def call_cb(a)
      ep = RobotRaconteur::ServerEndpoint.current_endpoint
      @cb1.get_client_function(ep).call(a)
    end

    def get_sub
      @sub
    end

    def get_subs(i)
      @subs[i]
    end

    def get_named_subs(k)
      Sub.new("named_#{k}")
    end
  end

  def self.start
    return if @started
    abort "loopback fixture failed before" if @failed

    @failed = true
    @setup = RobotRaconteur::ServerNodeSetup.new(
      "ruby_loopback_test", PORT,
      flags: RobotRaconteur::NodeSetupFlags::ENABLE_TCP_TRANSPORT |
             RobotRaconteur::NodeSetupFlags::TCP_TRANSPORT_START_SERVER |
             RobotRaconteur::NodeSetupFlags::TCP_TRANSPORT_LISTEN_LOCALHOST
    )
    RobotRaconteur::RRN.register_service_type(ROBDEF)
    @root = Root.new
    @ctx = RobotRaconteur::RRN.register_service("ruby_test", "#{SVC}.Root", @root)
    @started = true
    @failed = false
    Minitest.after_run { @setup.close }
  end

  class << self
    attr_reader :root
  end

  def self.url
    "rr+tcp://localhost:#{PORT}?service=ruby_test"
  end
end

class TestLoopback < Minitest::Test
  include RobotRaconteur

  def setup
    LoopbackTest.start
    @c = RRN.connect_service(LoopbackTest.url)
  end

  def teardown
    RRN.disconnect_service(@c) if @c
  end

  def test_properties
    assert_in_delta 1.5, @c.d1
    @c.d1 = 2.25
    assert_in_delta 2.25, @c.d1
    assert_in_delta 2.25, LoopbackTest.root.d1
    assert_equal [1.0, 2.0, 3.0], @c.da.to_a
    @c.da = [4, 5]
    assert_instance_of Numo::DFloat, LoopbackTest.root.da
    assert_equal [4.0, 5.0], @c.da.to_a
    assert_equal 42, @c.ro
    refute_respond_to @c, :ro=
    @c.s1 = RRN.new_structure("#{LoopbackTest::SVC}.S1", @c, a: 1.0, b: "x")
    assert_equal "x", @c.s1.b
    na = RRN.new_structure("#{LoopbackTest::SVC}.NA", @c, x: 1, y: 2)
    @c.na = na
    assert_equal 2.0, @c.na.y
    @c.slow = 3.0
    assert_in_delta 7.25, @c.slow
  ensure
    LoopbackTest.root.d1 = 1.5
    LoopbackTest.root.da = Numo::DFloat[1, 2, 3]
  end

  def test_functions
    assert_in_delta 5.0, @c.add(2, 3)
    n = LoopbackTest.root.void_called
    assert_nil @c.void_func
    assert_equal n + 1, LoopbackTest.root.void_called
    s = @c.make_s1(1.5, "hi")
    assert_equal "hi", s.b
    assert_equal "#{LoopbackTest::SVC}.S1", s.rr_type
    assert_in_delta 7.0, @c.delayed_add(3, 4)
    assert_raises(ArgumentError) { @c.add(1) }
  end

  def test_errors
    e = assert_raises(RobotRaconteurRemoteException) { @c.throw_err("boom") }
    assert_equal "#{LoopbackTest::SVC}.TestError", e.error_name
    assert_equal "boom", e.error_message
    assert_kind_of RobotRaconteur.remote_exception_class("#{LoopbackTest::SVC}.TestError"), e
    e2 = assert_raises(InvalidArgumentException) { @c.throw_arg }
    assert_equal "bad argument", e2.error_message
    assert_raises(DataTypeException) { @c.add("x", 1) }
  end

  def test_events
    q = Queue.new
    h = @c.ev1.connect { |a, b| q << [a, b] }
    @c.fire_ev(1.25, "e")
    assert_equal [1.25, "e"], Timeout.timeout(5) { q.pop }
    @c.ev1.disconnect(h)
  end

  def test_callbacks
    @c.cb1.function = ->(a) { a * 2 }
    assert_in_delta 6.0, @c.call_cb(3)
    @c.cb1.function = ->(_a) { raise ArgumentError, "cb failed" }
    assert_raises(InvalidArgumentException) { @c.call_cb(3) }
  end

  def test_objrefs
    s = @c.get_sub
    assert_equal "main", s.name
    assert_in_delta 1003.0, s.add(1, 2)
    assert_same s, @c.get_sub
    assert_equal "sub5", @c.get_subs(5).name
    assert_equal "named_k", @c.get_named_subs("k").name
    assert_equal "#{LoopbackTest::SVC}.Sub", s.rr_type
  end

  def test_async
    q = Queue.new
    @c.async_add(1, 2) { |r, e| q << [r, e] }
    assert_equal [3.0, nil], Timeout.timeout(5) { q.pop }
    @c.async_void_func { |e| q << e }
    assert_nil Timeout.timeout(5) { q.pop }
    @c.async_get_d1 { |v, e| q << [v, e] }
    assert_equal [1.5, nil], Timeout.timeout(5) { q.pop }
    @c.async_set_d1(1.5) { |e| q << e }
    assert_nil Timeout.timeout(5) { q.pop }
    @c.async_throw_err("x") { |e| q << e }
    assert_kind_of RobotRaconteurRemoteException, Timeout.timeout(5) { q.pop }
    @c.async_get_sub { |s, e| q << [s, e] }
    s, e = Timeout.timeout(5) { q.pop }
    assert_nil e
    assert_equal "main", s.name
    RRN.async_connect_service(LoopbackTest.url) { |c2, err| q << [c2, err] }
    c2, err = Timeout.timeout(5) { q.pop }
    assert_nil err
    assert_in_delta 3.0, c2.add(1, 2)
    RRN.disconnect_service(c2)
  end

  def test_threads
    threads = 8.times.map do |i|
      Thread.new do
        c = RRN.connect_service(LoopbackTest.url)
        50.times { |j| raise "bad" unless c.add(i, j) == i + j }
        RRN.disconnect_service(c)
      end
    end
    threads.each(&:join)
  end

  def test_node_info
    assert_equal "ruby_loopback_test", RRN.node_name
    assert_includes RRN.registered_service_types, LoopbackTest::SVC
    assert_equal "#{LoopbackTest::SVC}.Root", RRN.object_type(@c)
  end
end
