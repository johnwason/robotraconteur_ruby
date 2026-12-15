# frozen_string_literal: true

module RobotRaconteur
  # Identifies a service of a subscription: node and service name
  ServiceSubscriptionClientID = Struct.new(:node_id, :service_name) do
    def self.from_native(id)
      new(id.NodeID, id.ServiceName)
    end
  end

  # A node accepted by a ServiceSubscriptionFilter (any field may be nil)
  ServiceSubscriptionFilterNode = Struct.new(:node_id, :node_name, :username, :credentials)

  # Selects the services a subscription by type connects to.
  #
  # attributes: Hash of attribute name to a String, Regexp,
  # Native::ServiceSubscriptionFilterAttribute, Array of those (any matches),
  # or Native::ServiceSubscriptionFilterAttributeGroup.
  # predicate: callable (ServiceInfo2) -> bool
  class ServiceSubscriptionFilter
    OR = Native::ServiceSubscriptionFilterAttributeGroupOperation_OR
    AND = Native::ServiceSubscriptionFilterAttributeGroupOperation_AND
    NOR = Native::ServiceSubscriptionFilterAttributeGroupOperation_NOR
    NAND = Native::ServiceSubscriptionFilterAttributeGroupOperation_NAND

    attr_accessor :nodes, :service_names, :transport_schemes, :attributes, :attributes_match_operation,
                  :predicate, :max_connections

    def initialize(nodes: [], service_names: [], transport_schemes: [], attributes: {},
                   attributes_match_operation: AND, predicate: nil, max_connections: 1_000_000)
      @nodes = nodes
      @service_names = service_names
      @transport_schemes = transport_schemes
      @attributes = attributes
      @attributes_match_operation = attributes_match_operation
      @predicate = predicate
      @max_connections = max_connections
    end

    def to_native(node)
      f = Native::WrappedServiceSubscriptionFilter.new
      nodes = Native::Vectorptr_wrappedservicesubscriptionnode.new
      @nodes.each do |n|
        fn = Native::WrappedServiceSubscriptionFilterNode.new
        fn.NodeID = n.node_id.is_a?(String) ? Native::NodeID.new(n.node_id) : n.node_id if n.node_id
        fn.NodeName = n.node_name if n.node_name
        fn.Username = n.username if n.username
        fn.Credentials = node.send(:pack_credentials, n.credentials) if n.credentials
        nodes << fn
      end
      f.Nodes = nodes
      f.ServiceNames = RobotRaconteur.string_vector(@service_names)
      f.TransportSchemes = RobotRaconteur.string_vector(@transport_schemes)
      attrs = Native::Map_subscriptionattributegroup.new
      @attributes.each { |k, v| attrs[k.to_s] = ServiceSubscriptionFilter.attribute_group(v) }
      f.Attributes = attrs
      f.AttributesMatchOperation = @attributes_match_operation
      f.MaxConnections = @max_connections
      if @predicate
        d = SubscriptionFilterPredicateDirectorImpl.new(@predicate, node)
        f.SetRRPredicateDirector(d, OBJECT_HEAP.add(d))
      end
      f
    end

    def self.attribute(v)
      case v
      when Native::ServiceSubscriptionFilterAttribute then v
      when Regexp then Native.CreateServiceSubscriptionFilterAttributeRegex(v.source)
      else Native::ServiceSubscriptionFilterAttribute.new(v.to_s)
      end
    end

    def self.attribute_group(v)
      return v if v.is_a?(Native::ServiceSubscriptionFilterAttributeGroup)

      attrs = Native::Vector_subscriptionattribute.new
      Array(v).each { |a| attrs << attribute(a) }
      Native::ServiceSubscriptionFilterAttributeGroup.new(OR, attrs)
    end
  end

  def self.string_vector(a)
    v = Native::Vectorstring.new
    Array(a).each { |s| v << s.to_s }
    v
  end

  class SubscriptionFilterPredicateDirectorImpl < Native::WrappedServiceSubscriptionFilterPredicateDirector
    def initialize(predicate, node)
      super()
      @predicate = predicate
      @node = node
    end

    def Predicate(info) # rubocop:disable Naming/MethodName
      @predicate.call(ServiceInfo2.from_native(info, @node)) ? true : false
    rescue Exception => e # rubocop:disable Lint/RescueException
      RobotRaconteur.log_exception(e, "subscription filter predicate")
      false
    end
  end

  # Values carried by subscription packets (WrappedService_typed_packet)
  module TypedPacket
    module_function

    def unpack(tp, node)
      return nil if tp.nil? || tp.packet.nil?

      td = tp.type
      svc = begin
        td.GetMember.GetServiceEntry.GetServiceDefinition.Name
      rescue StandardError
        nil
      end
      ti = TypeInfo.from_swig(td, svc)
      ctx = tp.stub ? ServiceStub.wrap(tp.stub, node).rr_type_context : node.type_context
      Pack.unpack(tp.packet, ti, ctx)
    end

    def pack(value, td, stub, node)
      svc = begin
        td.GetMember.GetServiceEntry.GetServiceDefinition.Name
      rescue StandardError
        nil
      end
      ti = TypeInfo.from_swig(td, svc)
      ctx = stub ? ServiceStub.wrap(stub, node).rr_type_context : node.type_context
      Pack.pack("value", value, ti, ctx)
    end
  end

  # -------------------------------------------------- ServiceInfo2Subscription

  class ServiceInfo2SubscriptionDirectorImpl < Native::WrappedServiceInfo2SubscriptionDirector
    def initialize(sub)
      super()
      @sub = sub
    end

    def ServiceDetected(_s, id, info) # rubocop:disable Naming/MethodName
      @sub.service_detected.fire(@sub, ServiceSubscriptionClientID.from_native(id),
                                 ServiceInfo2.from_native(info, @sub.node))
    end

    def ServiceLost(_s, id, info) # rubocop:disable Naming/MethodName
      @sub.service_lost.fire(@sub, ServiceSubscriptionClientID.from_native(id),
                             ServiceInfo2.from_native(info, @sub.node))
    end
  end

  # Tracks the services of given types found by discovery, without connecting
  class ServiceInfo2Subscription
    attr_reader :native, :node
    # Fired with (subscription, client_id, service_info2)
    attr_reader :service_detected, :service_lost

    def initialize(native, node)
      @native = native
      @node = node
      @service_detected = EventHook.new
      @service_lost = EventHook.new
      d = ServiceInfo2SubscriptionDirectorImpl.new(self)
      native.SetRRDirector(d, OBJECT_HEAP.add(d))
    end

    # Hash of ServiceSubscriptionClientID to ServiceInfo2
    def detected_service_info2
      h = {}
      m = @native.GetDetectedServiceInfo2
      Native.WrappedServiceInfo2SubscriptionServicesToVector(m).each do |id|
        h[ServiceSubscriptionClientID.from_native(id)] = ServiceInfo2.from_native(m[id], @node)
      end
      h
    end

    def close
      @native.Close
    end
  end

  # ------------------------------------------------------ ServiceSubscription

  class ServiceSubscriptionDirectorImpl < Native::WrappedServiceSubscriptionDirector
    def initialize(sub)
      super()
      @sub = sub
    end

    def ClientConnected(_s, id, stub) # rubocop:disable Naming/MethodName
      return if @sub.client_connected.handler_count.zero?

      @sub.client_connected.fire(@sub, ServiceSubscriptionClientID.from_native(id), @sub.wrap_stub(stub))
    end

    def ClientDisconnected(_s, id, stub) # rubocop:disable Naming/MethodName
      return if @sub.client_disconnected.handler_count.zero?

      @sub.client_disconnected.fire(@sub, ServiceSubscriptionClientID.from_native(id), @sub.wrap_stub(stub))
    end

    def ClientConnectFailed(_s, id, url, error) # rubocop:disable Naming/MethodName
      return if @sub.client_connect_failed.handler_count.zero?

      @sub.client_connect_failed.fire(@sub, ServiceSubscriptionClientID.from_native(id), url.to_a,
                                      ErrorUtil.error_info_to_exception(error))
    end
  end

  # Default-client accessors shared by ServiceSubscription and
  # SubObjectSubscription
  module DefaultClientAccess
    def default_client
      wrap_stub(@native.GetDefaultClient)
    end

    # [true, client] or [false, nil]
    def try_get_default_client
      r = @native.TryGetDefaultClient
      r.res ? [true, wrap_stub(r.client)] : [false, nil]
    end

    # Waits for a client (timeout in seconds)
    def get_default_client_wait(timeout = -1)
      wrap_stub(@native.GetDefaultClientWait(RobotRaconteur.timeout_ms(timeout)))
    end

    def try_get_default_client_wait(timeout = -1)
      r = @native.TryGetDefaultClientWait(RobotRaconteur.timeout_ms(timeout))
      r.res ? [true, wrap_stub(r.client)] : [false, nil]
    end

    # The block gets (client, err)
    def async_get_default_client(timeout = -1, &handler)
      sub = self
      d = AsyncStubReturnDirectorImpl.new(handler) { |s| sub.wrap_stub(s) }
      RobotRaconteur.async_call(d) do |dd, id|
        @native.AsyncGetDefaultClient(RobotRaconteur.timeout_ms(timeout), dd, id)
      end
    end

    def wrap_stub(native_stub)
      ServiceStub.wrap(native_stub, @node)
    end

    def close
      @native.Close
    end
  end

  # Keeps connections to the services matching a type (or to urls) and
  # reconnects them.
  class ServiceSubscription
    include DefaultClientAccess

    attr_reader :native, :node
    # Fired with (subscription, client_id, client)
    attr_reader :client_connected, :client_disconnected
    # Fired with (subscription, client_id, urls, error)
    attr_reader :client_connect_failed

    def initialize(native, node)
      @native = native
      @node = node
      @client_connected = EventHook.new
      @client_disconnected = EventHook.new
      @client_connect_failed = EventHook.new
      d = ServiceSubscriptionDirectorImpl.new(self)
      native.SetRRDirector(d, OBJECT_HEAP.add(d))
    end

    # Hash of ServiceSubscriptionClientID to client
    def connected_clients
      h = {}
      m = @native.GetConnectedClients
      Native.WrappedServiceSubscriptionClientsToVector(m).each do |id|
        h[ServiceSubscriptionClientID.from_native(id)] = wrap_stub(m[id])
      end
      h
    end

    def claim_client(client)
      @native.ClaimClient(client.rr_native_stub)
    end

    def release_client(client)
      @native.ReleaseClient(client.rr_native_stub)
    end

    # Seconds between connection attempts
    def connect_retry_delay
      @native.GetConnectRetryDelay / 1000.0
    end

    def connect_retry_delay=(secs)
      @native.SetConnectRetryDelay((secs * 1000).round)
    end

    def subscribe_wire(member_name, service_path = nil)
      WireSubscription.new(@native.SubscribeWire(member_name, service_path || ""), @node)
    end

    def subscribe_pipe(member_name, service_path = nil, max_recv_packets = -1)
      PipeSubscription.new(@native.SubscribePipe(member_name, service_path || "", max_recv_packets), @node)
    end

    def subscribe_sub_object(service_path, objecttype = "")
      SubObjectSubscription.new(@native.SubscribeSubObject(service_path, objecttype || ""), @node)
    end

    def service_url
      @native.GetServiceURL.to_a
    end

    def update_service_url(url, username = nil, credentials = nil, objecttype = nil, close_connected: false)
      creds = @node.send(:pack_credentials, credentials)
      u = url.is_a?(String) ? url : RobotRaconteur.string_vector(url)
      @native.UpdateServiceURL(u, username || "", creds, objecttype || "", close_connected)
    end

    def update_service_by_type(service_types, filter = nil)
      f = filter&.to_native(@node)
      types = RobotRaconteur.string_vector(service_types)
      f ? @native.UpdateServiceByType(types, f) : @native.UpdateServiceByType(types)
    end
  end

  # A sub-object of a subscription's default client
  class SubObjectSubscription
    include DefaultClientAccess

    attr_reader :native, :node

    def initialize(native, node)
      @native = native
      @node = node
    end
  end

  # --------------------------------------------------------- WireSubscription

  class WireSubscriptionDirectorImpl < Native::WrappedWireSubscriptionDirector
    def initialize(sub)
      super()
      @sub = sub
    end

    def WireValueChanged(_s, value, time) # rubocop:disable Naming/MethodName
      hook = @sub.wire_value_changed
      return if hook.handler_count.zero?

      hook.fire(@sub, TypedPacket.unpack(value, @sub.node), time)
    rescue Exception => e # rubocop:disable Lint/RescueException
      RobotRaconteur.log_exception(e, "wire subscription value changed")
    end
  end

  # The latest in value of a wire across a subscription's clients
  class WireSubscription
    attr_reader :native, :node
    # Fired with (subscription, value, time)
    attr_reader :wire_value_changed

    def initialize(native, node)
      @native = native
      @node = node
      @wire_value_changed = EventHook.new
      d = WireSubscriptionDirectorImpl.new(self)
      native.SetRRDirector(d, OBJECT_HEAP.add(d))
    end

    def in_value
      TypedPacket.unpack(@native.GetInValue, @node)
    end

    # [value, time]
    def in_value_with_time
      ts = Native::TimeSpec.new
      v = @native.GetInValue(ts)
      [TypedPacket.unpack(v, @node), ts]
    end

    # [true, value, time] or [false, nil, nil]
    def try_get_in_value
      tp = Native::WrappedService_typed_packet.new
      ts = Native::TimeSpec.new
      @native.TryGetInValue(tp, ts) ? [true, TypedPacket.unpack(tp, @node), ts] : [false, nil, nil]
    end

    def wait_in_value_valid(timeout = -1)
      @native.WaitInValueValid(RobotRaconteur.timeout_ms(timeout))
    end

    def ignore_in_value
      @native.GetIgnoreInValue
    end

    def ignore_in_value=(v)
      @native.SetIgnoreInValue(v)
    end

    def in_value_lifespan
      ms = @native.GetInValueLifespan
      ms.negative? ? -1 : ms / 1000.0
    end

    def in_value_lifespan=(secs)
      @native.SetInValueLifespan(RobotRaconteur.timeout_ms(secs))
    end

    def active_wire_connection_count
      @native.GetActiveWireConnectionCount
    end

    # Sets the out value of every connected wire
    def set_out_value_all(value)
      # The iterator holds the subscription lock until released
      it = Native::RRRBWireSubscriptionSendIterator.new(@native)
      begin
        it.SetOutValue(TypedPacket.pack(value, it.GetType, it.GetStub, @node)) while it.Next
      ensure
        it.Release
      end
    end

    def close
      @native.Close
    end
  end

  # --------------------------------------------------------- PipeSubscription

  class PipeSubscriptionDirectorImpl < Native::WrappedPipeSubscriptionDirector
    def initialize(sub)
      super()
      @sub = sub
    end

    def PipePacketReceived(_s) # rubocop:disable Naming/MethodName
      @sub.pipe_packet_received.fire(@sub)
    end
  end

  # Packets received from a pipe of all a subscription's clients
  class PipeSubscription
    attr_reader :native, :node
    # Fired with (subscription)
    attr_reader :pipe_packet_received

    def initialize(native, node)
      @native = native
      @node = node
      @pipe_packet_received = EventHook.new
      d = PipeSubscriptionDirectorImpl.new(self)
      native.SetRRDirector(d, OBJECT_HEAP.add(d))
    end

    def receive_packet
      TypedPacket.unpack(@native.ReceivePacket, @node)
    end

    # [true, packet] or [false, nil]
    def try_receive_packet
      tp = Native::WrappedService_typed_packet.new
      @native.TryReceivePacket(tp) ? [true, TypedPacket.unpack(tp, @node)] : [false, nil]
    end

    def try_receive_packet_wait(timeout = -1, peek = false)
      tp = Native::WrappedService_typed_packet.new
      if @native.TryReceivePacketWait(tp, RobotRaconteur.timeout_ms(timeout), peek)
        [true, TypedPacket.unpack(tp, @node)]
      else
        [false, nil]
      end
    end

    def available
      @native.Available
    end

    def active_pipe_endpoint_count
      @native.GetActivePipeEndpointCount
    end

    def ignore_received
      @native.GetIgnoreReceived
    end

    def ignore_received=(v)
      @native.SetIgnoreReceived(v)
    end

    # Sends a packet on every connected pipe endpoint
    def async_send_packet_all(packet)
      # The iterator holds the subscription lock until released
      it = Native::RRRBPipeSubscriptionSendIterator.new(@native)
      begin
        it.AsyncSendPacket(TypedPacket.pack(packet, it.GetType, it.GetStub, @node)) while it.Next
      ensure
        it.Release
      end
    end

    def close
      @native.Close
    end
  end

  # ------------------------------------------------ ServiceSubscriptionManager

  # Settings of one subscription of a ServiceSubscriptionManager
  ServiceSubscriptionManagerDetails = Struct.new(:name, :connection_method, :urls, :url_username,
                                                 :url_credentials, :service_types, :filter, :enabled,
                                                 keyword_init: true) do
    def to_native(node)
      d = Native::WrappedServiceSubscriptionManagerDetails.new
      d.Name = name.to_s
      d.ConnectionMethod = connection_method || ServiceSubscriptionManagerDetails::METHOD_DEFAULT
      d.Urls = RobotRaconteur.string_vector(urls || [])
      d.UrlUsername = url_username || ""
      d.UrlCredentials = node.send(:pack_credentials, url_credentials) if url_credentials
      d.ServiceTypes = RobotRaconteur.string_vector(service_types || [])
      d.Filter = filter.to_native(node) if filter
      d.Enabled = enabled.nil? ? true : enabled
      d
    end

    def self.from_native(d)
      new(name: d.Name, connection_method: d.ConnectionMethod, urls: d.Urls.to_a, url_username: d.UrlUsername,
          service_types: d.ServiceTypes.to_a, enabled: d.Enabled)
    end
  end

  class ServiceSubscriptionManagerDetails
    METHOD_DEFAULT = Native::ServiceSubscriptionManager_CONNECTION_METHOD_DEFAULT
    METHOD_URL = Native::ServiceSubscriptionManager_CONNECTION_METHOD_URL
    METHOD_TYPE = Native::ServiceSubscriptionManager_CONNECTION_METHOD_TYPE
  end

  # Manages named subscriptions, enabled and disabled at run time
  class ServiceSubscriptionManager
    attr_reader :native, :node

    def initialize(details = [], node: RobotRaconteurNode.s)
      @node = node
      v = Native::Vector_wrappedservicesubscriptionmanagerdetails.new
      details.each { |d| v << d.to_native(node) }
      @native = Native::WrappedServiceSubscriptionManager.new(v, node.native)
      @subscriptions = {}
    end

    def add_subscription(details)
      @native.AddSubscription(details.to_native(@node))
    end

    def remove_subscription(name, close: true)
      @subscriptions.delete(name)
      @native.RemoveSubscription(name, close)
    end

    def enable_subscription(name)
      @native.EnableSubscription(name)
    end

    def disable_subscription(name, close: true)
      @native.DisableSubscription(name, close)
    end

    def get_subscription(name, force_create: true)
      s = @native.GetSubscription(name, force_create)
      return nil if s.nil?

      cur = @subscriptions[name]
      return cur if cur && cur.native == s

      @subscriptions[name] = ServiceSubscription.new(s, @node)
    end

    def connected?(name)
      @native.IsConnected(name)
    end

    def enabled?(name)
      @native.IsEnabled(name)
    end

    def subscription_names
      @native.GetSubscriptionNames.to_a
    end

    def subscription_details
      @native.GetSubscriptionDetails.to_a.map { |d| ServiceSubscriptionManagerDetails.from_native(d) }
    end

    def close(close_subscriptions: true)
      @native.Close(close_subscriptions)
    end
  end
end
