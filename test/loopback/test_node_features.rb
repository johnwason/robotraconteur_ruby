# frozen_string_literal: true

require_relative "../test_helper"
require "digest"

# Subscriptions, security, timers and logging against a Ruby service
module FeaturesTest
  PORT = 22_343
  SVC = "com.robotraconteur.rrtest.features"
  ROBDEF = <<~ROBDEF
    service com.robotraconteur.rrtest.features
    stdver 0.10

    object Sub
      property string name
    end

    object Root
      property double d1
      function string whoami()
      pipe double[] p1 [readonly]
      wire double w1 [readonly]
      wire double w2 [writeonly]
      objref Sub sub
    end
  ROBDEF

  class Sub
    def name = "subobj"
  end

  class Root
    attr_accessor :d1, :p1, :w1, :w2

    def initialize
      @d1 = 3.5
      @sub = Sub.new
    end

    def whoami
      u = RobotRaconteur::ServerEndpoint.current_authenticated_user
      u ? "#{u.username}:#{u.privileges.join(',')}" : "anonymous"
    end

    def get_sub = @sub
  end

  RubyAuth = Struct.new(:calls) do
    def authenticate_user(username, credentials, _ctx)
      self.calls += 1
      return nil unless username == "rubyuser" && credentials["password"]&.data == "rubypass"

      [%w[objectlock], []]
    end
  end

  def self.start
    return if @started

    @setup = RobotRaconteur::ServerNodeSetup.new(
      "ruby_features_test", PORT,
      flags: RobotRaconteur::NodeSetupFlags::ENABLE_TCP_TRANSPORT |
             RobotRaconteur::NodeSetupFlags::TCP_TRANSPORT_START_SERVER |
             RobotRaconteur::NodeSetupFlags::TCP_TRANSPORT_LISTEN_LOCALHOST |
             RobotRaconteur::NodeSetupFlags::ENABLE_INTRA_TRANSPORT |
             RobotRaconteur::NodeSetupFlags::INTRA_TRANSPORT_START_SERVER
    )
    rrn = RobotRaconteur::RRN
    rrn.register_service_type(ROBDEF)
    @root = Root.new
    ctx = rrn.register_service("features", "#{SVC}.Root", @root)
    ctx.attributes = { "location" => "lab1", "serial" => "1234" }

    md5 = Digest::MD5.hexdigest("filepass")
    pw = RobotRaconteur::PasswordFileUserAuthenticator.new("fileuser #{md5} objectlock,other\n")
    policy = RobotRaconteur::ServiceSecurityPolicy.new(pw, "requirevaliduser" => "true")
    rrn.register_service("secure_file", "#{SVC}.Root", Root.new, policy)

    @ruby_auth = RubyAuth.new(0)
    policy2 = RobotRaconteur::ServiceSecurityPolicy.new(RobotRaconteur::UserAuthenticator.new(@ruby_auth),
                                                        "requirevaliduser" => "true")
    rrn.register_service("secure_ruby", "#{SVC}.Root", Root.new, policy2)
    @started = true
    Minitest.after_run { @setup.close }
  end

  class << self
    attr_reader :root, :ruby_auth
  end

  def self.url(name = "features")
    "rr+tcp://localhost:#{PORT}?service=#{name}"
  end

  def self.wait_until(timeout = 5)
    t = Time.now
    until yield
      raise "timed out" if Time.now - t > timeout

      sleep 0.01
    end
  end
end

class TestNodeFeatures < Minitest::Test
  include RobotRaconteur

  def setup
    FeaturesTest.start
  end

  def test_service_subscription
    sub = RRN.subscribe_service(FeaturesTest.url)
    connected = Queue.new
    sub.client_connected.connect { |_s, id, c| connected << [id, c] }
    c = sub.get_default_client_wait(5)
    assert_in_delta 3.5, c.d1
    FeaturesTest.wait_until { sub.connected_clients.size == 1 }
    id, client = sub.connected_clients.first
    assert_equal "features", id.service_name
    assert_equal RRN.node_id, id.node_id
    assert_same c, client
    ok, c2 = sub.try_get_default_client
    assert ok
    assert_same c, c2

    q = Queue.new
    sub.async_get_default_client(5) { |cl, err| q << [cl, err] }
    cl, err = Timeout.timeout(5) { q.pop }
    assert_nil err
    assert_same c, cl

    so = sub.subscribe_sub_object("*.sub")
    assert_equal "subobj", so.get_default_client_wait(5).name
    sub.connect_retry_delay = 0.5
    assert_in_delta 0.5, sub.connect_retry_delay
    assert_equal [FeaturesTest.url], sub.service_url
  ensure
    sub&.close
  end

  def test_wire_and_pipe_subscriptions
    sub = RRN.subscribe_service(FeaturesTest.url)
    w = sub.subscribe_wire("w1")
    w2 = sub.subscribe_wire("w2")
    p = sub.subscribe_pipe("p1")
    changed = Queue.new
    w.wire_value_changed.connect { |_s, v, _t| changed << v }
    sub.get_default_client_wait(5)
    FeaturesTest.wait_until { w.active_wire_connection_count == 1 && p.active_pipe_endpoint_count == 1 }
    FeaturesTest.wait_until { w2.active_wire_connection_count == 1 }

    FeaturesTest.root.w1.out_value = 12.5
    assert w.wait_in_value_valid(5)
    assert_in_delta 12.5, w.in_value
    assert_in_delta 12.5, Timeout.timeout(5) { changed.pop }
    ok, v, = w.try_get_in_value
    assert ok
    assert_in_delta 12.5, v

    w2.set_out_value_all(4.25)
    FeaturesTest.wait_until do
      FeaturesTest.root.w2.in_value
    rescue RobotRaconteur::RobotRaconteurException
      false
    end
    assert_in_delta 4.25, FeaturesTest.root.w2.in_value[0]

    FeaturesTest.root.p1.send_packet(Numo::DFloat[1, 2, 3])
    ok, pkt = p.try_receive_packet_wait(5)
    assert ok
    assert_equal [1.0, 2.0, 3.0], pkt.to_a
    assert_equal 0, p.available
  ensure
    sub&.close
  end

  def test_subscription_manager
    d = ServiceSubscriptionManagerDetails.new(name: "s1", urls: [FeaturesTest.url],
                                              connection_method: ServiceSubscriptionManagerDetails::METHOD_URL)
    m = ServiceSubscriptionManager.new([d])
    assert_equal ["s1"], m.subscription_names
    s = m.get_subscription("s1")
    assert_in_delta 3.5, s.get_default_client_wait(5).d1
    assert m.enabled?("s1")
    assert m.connected?("s1")
    m.disable_subscription("s1")
    refute m.enabled?("s1")
  ensure
    m&.close
  end

  def test_password_file_security
    assert_raises(RobotRaconteurException) { RRN.connect_service(FeaturesTest.url("secure_file")) }
    assert_raises(AuthenticationException) do
      RRN.connect_service(FeaturesTest.url("secure_file"), "fileuser", { "password" => "bad" })
    end
    c = RRN.connect_service(FeaturesTest.url("secure_file"), "fileuser", { "password" => "filepass" })
    assert_equal "fileuser:objectlock,other", c.whoami
    RRN.disconnect_service(c)
  end

  def test_ruby_authenticator
    n = FeaturesTest.ruby_auth.calls
    assert_raises(AuthenticationException) do
      RRN.connect_service(FeaturesTest.url("secure_ruby"), "rubyuser", { "password" => "nope" })
    end
    c = RRN.connect_service(FeaturesTest.url("secure_ruby"), "rubyuser", { "password" => "rubypass" })
    assert_equal "rubyuser:objectlock", c.whoami
    assert_operator FeaturesTest.ruby_auth.calls, :>=, n + 2
    RRN.disconnect_service(c)
  end

  def test_timers
    q = Queue.new
    t = RRN.create_timer(0.02) { |ev| q << ev }
    t.start
    assert t.running?
    evs = Timeout.timeout(5) { Array.new(3) { q.pop } }
    t.stop
    assert(evs.none?(&:stopped))
    assert_kind_of Time, evs[0].current_real
    assert_in_delta 0.02, t.period

    one = Queue.new
    t1 = RRN.create_timer(0.01, true) { |ev| one << ev }
    t1.start
    refute Timeout.timeout(5) { one.pop }.stopped

    r = RRN.create_rate(100)
    t0 = Time.now
    5.times { r.sleep }
    assert_operator Time.now - t0, :>=, 0.03

    ev = RRN.create_auto_reset_event
    refute ev.wait(0.01)
    Thread.new { sleep 0.02; ev.set }
    assert ev.wait(5)

    pq = Queue.new
    RRN.post_to_thread_pool { pq << Thread.current.name }
    assert_equal "rr-pool", Timeout.timeout(5) { pq.pop }
  end

  # Next record from q with the message (records of the node's own activity
  # may come in between)
  def pop_record(q, message)
    Timeout.timeout(5) do
      loop do
        r = q.pop
        return r if r.message == message
      end
    end
  end

  def test_logging
    old = RRN.log_level
    records = Queue.new
    handler = UserLogRecordHandler.new { |r| records << r }
    RRN.log_record_handler = handler
    RRN.log_level = LogLevel::INFO
    assert RRN.log_level_enabled?(LogLevel::WARNING)
    refute RRN.log_level_enabled?(LogLevel::DEBUG)
    RRN.log_message(LogLevel::WARNING, "hello from ruby")
    r = pop_record(records, "hello from ruby")
    assert_equal LogLevel::WARNING, r.level
    assert_kind_of Time, r.time
    RRN.log_record(message: "custom", level: LogLevel::ERROR, member: "m1")
    r = pop_record(records, "custom")
    assert_equal ["m1", LogLevel::ERROR, LogComponent::USER], [r.member, r.level, r.component]
    RRN.log_message(LogLevel::DEBUG, "filtered")
    RRN.log_message(LogLevel::WARNING, "marker")
    pop_record(records, "marker")

    path = File.join(Dir.tmpdir, "rr_ruby_log_#{Process.pid}.txt")
    RRN.log_record_handler = FileLogRecordHandler.new(path)
    RRN.log_message(LogLevel::ERROR, "to file")
    RRN.log_record_handler = nil
    assert_includes File.read(path), "to file"
    seen = []
    seen << records.pop until records.empty?
    refute_includes seen.map(&:message), "filtered"
    assert_equal 0, handler.dropped_count
  ensure
    RRN.log_record_handler = nil
    RRN.log_level = old if old
    if path && File.exist?(path)
      # The native file handler closes its file when it is destroyed (GC).
      # Windows cannot delete a file that is still open: best effort there.
      GC.start
      begin
        File.delete(path)
      rescue Errno::EACCES
        nil
      end
    end
  end

  def test_discovery
    found = RRN.find_service_by_type("#{FeaturesTest::SVC}.Root", ["rr+intra"])
    names = found.map(&:name).sort
    assert_equal %w[features secure_file secure_ruby], names
    f = found.find { |i| i.name == "features" }
    assert_equal "lab1", f.attributes["location"].data
    assert_equal "ruby_features_test", f.node_name
    assert_equal RRN.node_id, f.node_id

    q = Queue.new
    RRN.async_find_service_by_type("#{FeaturesTest::SVC}.Root", ["rr+intra"]) { |r| q << r }
    assert_equal 3, Timeout.timeout(10) { q.pop }.size

    nodes = RRN.find_node_by_name("ruby_features_test", ["rr+intra"])
    assert_equal [RRN.node_id], nodes.map(&:node_id)
    assert_equal 1, RRN.find_node_by_id(RRN.node_id, ["rr+intra"]).size
    assert_includes RRN.detected_nodes, RRN.node_id
    ok, info = RRN.try_get_detected_node_cache_info(RRN.node_id)
    assert ok
    assert_equal "ruby_features_test", info.node_name
  end

  def test_subscribe_by_type_with_filter
    filter = ServiceSubscriptionFilter.new(service_names: %w[features secure_file], transport_schemes: ["rr+intra"],
                                           attributes: { "location" => [/lab\d/] },
                                           predicate: ->(i) { i.attributes["serial"]&.data == "1234" })
    sub = RRN.subscribe_service_by_type(["#{FeaturesTest::SVC}.Root"], filter)
    c = sub.get_default_client_wait(5)
    assert_in_delta 3.5, c.d1
    sleep 0.2
    assert_equal ["features"], sub.connected_clients.keys.map(&:service_name)

    info = RRN.subscribe_service_info2(["#{FeaturesTest::SVC}.Root"],
                                       ServiceSubscriptionFilter.new(transport_schemes: ["rr+intra"]))
    FeaturesTest.wait_until { info.detected_service_info2.size == 3 }
    assert_equal %w[features secure_file secure_ruby], info.detected_service_info2.keys.map(&:service_name).sort
  ensure
    sub&.close
    info&.close
  end

  def test_node_id_hash_key
    a = Native::NodeID.new(RRN.node_id.to_s)
    h = { RRN.node_id => 1 }
    assert_equal 1, h[a]
    assert_equal RRN.node_id.to_s, a.to_s
  end
end
