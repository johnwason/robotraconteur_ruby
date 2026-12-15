# frozen_string_literal: true

require_relative "../test_helper"

module MembersTest
  PORT = 22_342
  SVC = "com.robotraconteur.rrtest.members"
  ROBDEF = <<~ROBDEF
    service com.robotraconteur.rrtest.members
    stdver 0.10

    pod P1
      field double a
      field int32[2] b
    end

    namedarray NA
      field double x
      field double y
    end

    object Root
      pipe double[] p1
      pipe double p_ro [readonly]
      wire double[] w1
      wire int32 w_ro [readonly]
      wire string w_wo [writeonly]
      memory double[] m1
      memory int32[*] m2
      memory P1[] m3
      memory NA[] m4
      memory NA[*] m5
      memory P1[*] m6
      function double{generator} gen1(int32 n)
      function double{generator} gen2(double{generator} x)
      function void gen3(double{generator} x)
      function void broadcast(double v)
      function void update_w_ro(int32 v)
      function string read_w_wo()
    end
  ROBDEF

  class Root
    attr_accessor :p1, :p_ro, :w1, :w_ro, :w_wo
    attr_reader :m1, :m2, :m3, :m4, :m5, :m6, :p1_received

    def initialize
      @m1 = RobotRaconteur::ArrayMemory.new(Numo::DFloat.new(100).seq)
      @m2 = RobotRaconteur::MultiDimArrayMemory.new(Numo::Int32.new(10, 12).seq)
      @p1_received = Queue.new
    end

    def init_named(node)
      p1 = node.get_pod_type("#{SVC}.P1")
      @m3 = RobotRaconteur::PodArrayMemory.new(Array.new(10) { |i| p1.new(a: i, b: [i, i * 2]) })
      na = node.get_namedarray_type("#{SVC}.NA")
      arr = RobotRaconteur::NamedArrayArray.zeros(na, 20)
      arr.data[true, 0] = Numo::DFloat.new(20).seq
      @m4 = RobotRaconteur::NamedArrayMemory.new(arr)
      md = RobotRaconteur::NamedArrayArray.zeros(na, [4, 5])
      md.data[true, 1] = Numo::DFloat.new(20).seq
      @m5 = RobotRaconteur::NamedMultiDimArrayMemory.new(md)
      @m6 = RobotRaconteur::PodMultiDimArrayMemory.new(
        RobotRaconteur::PodMultiDimArray.new([3, 2], Array.new(6) { |i| p1.new(a: i * 10) })
      )
    end

    def rr_service_object_init(_ctx, _path)
      q = @p1_received
      @p1.pipe_connect_callback = lambda do |ep|
        ep.packet_received_event.connect do |e|
          while e.available.positive?
            pk = e.receive_packet
            q << pk
            e.send_packet(pk * 2)
          end
        end
      end
      @w1.wire_connect_callback = lambda do |c|
        c.wire_value_changed.connect { |conn, v, _t| conn.out_value = v + 1 }
      end
    end

    def gen1(n)
      (0...n).map(&:to_f)
    end

    # generator with a parameter: next(x) returns 2x until 3 calls
    class Doubler
      def initialize
        @n = 0
      end

      def next(x)
        @n += 1
        raise StopIteration if @n > 3

        x * 2
      end

      def close; end
    end

    def gen2
      Doubler.new
    end

    # void generator taking a parameter: records the values sent
    class Sink
      attr_reader :got

      def initialize
        @got = []
      end

      def next(x)
        @got << x
        nil
      end
    end

    def gen3
      @sink = Sink.new
    end

    attr_reader :sink

    def broadcast(v)
      @p_ro.send_packet(v)
    end

    def update_w_ro(v)
      @w_ro.out_value = v
    end

    def read_w_wo
      @w_wo.in_value[0]
    end
  end

  def self.start
    return if @started
    abort "fixture failed before: #{@error.full_message}" if @failed

    @failed = true
    begin
      start_service
    rescue Exception => e # rubocop:disable Lint/RescueException
      @error = e
      raise
    end
  end

  def self.start_service
    @setup = RobotRaconteur::ServerNodeSetup.new(
      "ruby_members_test", PORT,
      flags: RobotRaconteur::NodeSetupFlags::ENABLE_TCP_TRANSPORT |
             RobotRaconteur::NodeSetupFlags::TCP_TRANSPORT_START_SERVER |
             RobotRaconteur::NodeSetupFlags::TCP_TRANSPORT_LISTEN_LOCALHOST
    )
    RobotRaconteur::RRN.register_service_type(ROBDEF)
    @root = Root.new
    @root.init_named(RobotRaconteur::RRN)
    RobotRaconteur::RRN.register_service("members", "#{SVC}.Root", @root)
    @started = true
    @failed = false
    Minitest.after_run { @setup.close }
  end

  class << self
    attr_reader :root
  end

  def self.url
    "rr+tcp://localhost:#{PORT}?service=members"
  end
end

class TestMembers < Minitest::Test
  include RobotRaconteur

  def setup
    MembersTest.start
    @c = RRN.connect_service(MembersTest.url)
  end

  def teardown
    RRN.disconnect_service(@c) if @c
  end

  def wait(q, secs = 5)
    Timeout.timeout(secs) { q.pop }
  end

  def test_pipe
    ep = @c.p1.connect(-1)
    q = Queue.new
    ep.packet_received_event.connect { |e| q << e.receive_packet while e.available.positive? }
    ep.send_packet([1, 2, 3])
    assert_equal [1.0, 2.0, 3.0], wait(MembersTest.root.p1_received).to_a
    assert_equal [2.0, 4.0, 6.0], wait(q).to_a
    ep.close
  end

  def test_pipe_broadcaster
    assert_kind_of PipeBroadcaster, MembersTest.root.p_ro
    ep = @c.p_ro.connect
    sleep 0.1
    @c.broadcast(3.5)
    assert_in_delta 3.5, ep.receive_packet_wait(5)
    ep.close
  end

  def test_wire
    c = @c.w1.connect
    q = Queue.new
    c.wire_value_changed.connect { |_conn, v, _ts| q << v }
    c.out_value = [1, 2]
    assert_equal [2.0, 3.0], wait(q).to_a
    assert c.wait_in_value_valid(5)
    assert_equal [2.0, 3.0], c.in_value.to_a
    ok, v, ts = c.try_get_in_value
    assert ok
    assert_equal [2.0, 3.0], v.to_a
    assert_kind_of Native::TimeSpec, ts
    c.close
  end

  def test_wire_broadcaster_and_receiver
    assert_kind_of WireBroadcaster, MembersTest.root.w_ro
    assert_kind_of WireUnicastReceiver, MembersTest.root.w_wo
    @c.update_w_ro(17)
    v, _ts = @c.w_ro.peek_in_value
    assert_equal 17, v
    @c.w_wo.poke_out_value("hello")
    assert_equal "hello", @c.read_w_wo
  end

  def test_array_memory
    m = @c.m1
    assert_equal 100, m.length
    assert_equal [10.0, 11.0, 12.0], m.read(10, 3).to_a
    buf = Numo::DFloat.zeros(5)
    m.read(20, buf, 1, 3)
    assert_equal [0.0, 20.0, 21.0, 22.0, 0.0], buf.to_a
    m.write(50, Numo::DFloat[-1, -2, -3], 1, 2)
    assert_equal [-2.0, -3.0], m.read(50, 2).to_a
    assert_raises(OutOfRangeException) { m.read(99, 5) }
  end

  def test_multidim_memory
    m = @c.m2
    assert_equal [10, 12], m.dimensions
    expected = Numo::Int32.new(10, 12).seq[2...5, 3...7]
    r = m.read([2, 3], [3, 4])
    assert_equal [3, 4], r.shape
    assert_equal expected.to_a, r.to_a
    m.write([0, 0], Numo::Int32[[100, 101], [102, 103]])
    assert_equal [[100, 101], [102, 103]], m.read([0, 0], [2, 2]).to_a
  end

  def test_pod_memory
    m = @c.m3
    assert_equal 10, m.length
    r = m.read(2, 3)
    assert_equal [2.0, 3.0, 4.0], r.map(&:a)
    assert_equal [3, 6], r[1].b.to_a
    p1 = RRN.get_pod_type("#{MembersTest::SVC}.P1", @c)
    m.write(0, [p1.new(a: 42)])
    assert_in_delta 42.0, m.read(0, 1)[0].a
    m6 = @c.m6
    assert_equal [3, 2], m6.dimensions
    r6 = m6.read([1, 0], [2, 2])
    assert_equal [10.0, 20.0, 40.0, 50.0], r6.array.map(&:a)
  end

  def test_namedarray_memory
    m = @c.m4
    assert_equal 20, m.length
    r = m.read(5, 3)
    assert_equal [5.0, 6.0, 7.0], r.x.to_a
    na = RRN.get_namedarray_type("#{MembersTest::SVC}.NA", @c)
    m.write(0, [na.new(x: 9, y: 8)])
    assert_equal 8.0, m.read(0, 1)[0].y
    m5 = @c.m5
    assert_equal [4, 5], m5.dimensions
    r5 = m5.read([1, 1], [2, 2])
    assert_equal [2, 2], r5.dims
    assert_equal [5.0, 6.0, 9.0, 10.0], r5.y.to_a
  end

  def test_generators
    g = @c.gen1(4)
    assert_equal [0.0, 1.0, 2.0, 3.0], g.to_a
    assert_raises(RobotRaconteurException) { g.next } # the service dropped the finished generator
    g2 = @c.gen2
    assert_in_delta 5.0, g2.next(2.5)
    assert_in_delta 2.0, g2.next(1)
    g2.close
    g3 = @c.gen3
    assert_nil g3.next(1.5)
    assert_nil g3.next(2.5)
    assert_equal [1.5, 2.5], MembersTest.root.sink.got
    q = Queue.new
    @c.async_gen1(2) { |gen, err| q << [gen, err] }
    gen, err = wait(q)
    assert_nil err
    gen.async_next { |v, e| q << [v, e] }
    assert_equal [0.0, nil], wait(q)
    assert_equal [true, 1.0], gen.try_next
    assert_equal [false, nil], gen.try_next
  end
end
