# frozen_string_literal: true

module RobotRaconteur
  module Native
    # NodeIDs compare by value and work as Hash keys
    class NodeID
      def to_s
        ToString()
      end

      def eql?(other)
        other.is_a?(NodeID) && self == other
      end

      def hash
        ToString().hash
      end

      def inspect
        "#<NodeID #{ToString()}>"
      end
    end
  end

  # A service found by discovery or a subscription
  ServiceInfo2 = Struct.new(:name, :root_object_type, :root_object_implements, :connection_url, :attributes,
                            :node_id, :node_name) do
    def self.from_native(i, node = RobotRaconteurNode.s)
      attrs = {}
      if i.Attributes
        begin
          t = TypeInfo.new(name: "value", type: DataTypes::VARVALUE, container_type: ContainerTypes::MAP_STRING)
          attrs = Pack.unpack(i.Attributes, t, node.type_context) || {}
        rescue StandardError => e
          RobotRaconteur.log_exception(e, "service attributes")
        end
      end
      new(i.Name, i.RootObjectType, i.RootObjectImplements.to_a, i.ConnectionURL.to_a, attrs, i.NodeID, i.NodeName)
    end
  end

  # A node found by discovery
  NodeInfo2 = Struct.new(:node_id, :node_name, :connection_url) do
    def self.from_native(i)
      new(i.NodeID, i.NodeName, i.ConnectionURL.to_a)
    end
  end

  class AsyncServiceInfo2VectorReturnDirectorImpl < Native::AsyncServiceInfo2VectorReturnDirector
    def initialize(handler, node)
      super()
      @handler = handler
      @node = node
    end

    def handler(ret)
      RobotRaconteur.call_handler(@handler, ret.to_a.map { |i| ServiceInfo2.from_native(i, @node) })
    end
  end

  class AsyncNodeInfo2VectorReturnDirectorImpl < Native::AsyncNodeInfo2VectorReturnDirector
    def initialize(handler)
      super()
      @handler = handler
    end

    def handler(ret)
      RobotRaconteur.call_handler(@handler, ret.to_a.map { |i| NodeInfo2.from_native(i) })
    end
  end

  DEFAULT_TRANSPORT_SCHEMES = %w[rr+local rr+tcp rrs+tcp rr+intra].freeze

  # Discovery and subscriptions
  class RobotRaconteurNode
    def self.node_id_arg(id)
      id.is_a?(Native::NodeID) ? id : Native::NodeID.new(id.to_s)
    end

    # Array of ServiceInfo2 of the services of a type on the detected nodes
    def find_service_by_type(service_type, transport_schemes = DEFAULT_TRANSPORT_SCHEMES)
      Native.WrappedFindServiceByType(native, service_type, RobotRaconteur.string_vector(transport_schemes))
            .to_a.map { |i| ServiceInfo2.from_native(i, self) }
    end

    # The block gets the Array of ServiceInfo2
    def async_find_service_by_type(service_type, transport_schemes = DEFAULT_TRANSPORT_SCHEMES, timeout: 5, &handler)
      d = AsyncServiceInfo2VectorReturnDirectorImpl.new(handler, self)
      RobotRaconteur.async_call(d) do |dd, id|
        Native.AsyncWrappedFindServiceByType(native, service_type, RobotRaconteur.string_vector(transport_schemes),
                                             RobotRaconteur.timeout_ms(timeout), dd, id)
      end
    end

    def find_node_by_id(node_id, transport_schemes = DEFAULT_TRANSPORT_SCHEMES)
      Native.WrappedFindNodeByID(native, self.class.node_id_arg(node_id), RobotRaconteur.string_vector(transport_schemes))
            .to_a.map { |i| NodeInfo2.from_native(i) }
    end

    def find_node_by_name(name, transport_schemes = DEFAULT_TRANSPORT_SCHEMES)
      Native.WrappedFindNodeByName(native, name, RobotRaconteur.string_vector(transport_schemes))
            .to_a.map { |i| NodeInfo2.from_native(i) }
    end

    def async_find_node_by_id(node_id, transport_schemes = DEFAULT_TRANSPORT_SCHEMES, timeout: 5, &handler)
      d = AsyncNodeInfo2VectorReturnDirectorImpl.new(handler)
      RobotRaconteur.async_call(d) do |dd, id|
        Native.AsyncWrappedFindNodeByID(native, self.class.node_id_arg(node_id),
                                        RobotRaconteur.string_vector(transport_schemes),
                                        RobotRaconteur.timeout_ms(timeout), dd, id)
      end
    end

    def async_find_node_by_name(name, transport_schemes = DEFAULT_TRANSPORT_SCHEMES, timeout: 5, &handler)
      d = AsyncNodeInfo2VectorReturnDirectorImpl.new(handler)
      RobotRaconteur.async_call(d) do |dd, id|
        Native.AsyncWrappedFindNodeByName(native, name, RobotRaconteur.string_vector(transport_schemes),
                                          RobotRaconteur.timeout_ms(timeout), dd, id)
      end
    end

    def update_detected_nodes(transport_schemes = DEFAULT_TRANSPORT_SCHEMES)
      Native.WrappedUpdateDetectedNodes(native, RobotRaconteur.string_vector(transport_schemes))
    end

    def async_update_detected_nodes(transport_schemes = DEFAULT_TRANSPORT_SCHEMES, timeout: 5, &handler)
      d = AsyncVoidNoErrReturnDirectorImpl.new(handler)
      RobotRaconteur.async_call(d) do |dd, id|
        Native.AsyncWrappedUpdateDetectedNodes(native, RobotRaconteur.string_vector(transport_schemes),
                                               RobotRaconteur.timeout_ms(timeout), dd, id)
      end
    end

    # Array of NodeID of the detected nodes
    def detected_nodes
      Native.WrappedGetDetectedNodes(native).to_a.map { |s| Native::NodeID.new(s) }
    end

    # NodeInfo2 from the detected node cache (raises if not found)
    def detected_node_cache_info(node_id)
      NodeInfo2.from_native(Native.WrappedGetDetectedNodeCacheInfo(native, self.class.node_id_arg(node_id)))
    end

    # [true, NodeInfo2] or [false, nil]
    def try_get_detected_node_cache_info(node_id)
      i = Native::WrappedNodeInfo2.new
      if Native.WrappedTryGetDetectedNodeCacheInfo(native, self.class.node_id_arg(node_id), i)
        [true, NodeInfo2.from_native(i)]
      else
        [false, nil]
      end
    end

    # -- subscriptions

    # Connects to and keeps connected the services of the given types
    def subscribe_service_by_type(service_types, filter = nil)
      f = filter&.to_native(self)
      types = RobotRaconteur.string_vector(service_types)
      s = f ? Native.WrappedSubscribeServiceByType(native, types, f) : Native.WrappedSubscribeServiceByType(native, types)
      ServiceSubscription.new(s, self)
    end

    # Tracks the services of the given types without connecting
    def subscribe_service_info2(service_types, filter = nil)
      f = filter&.to_native(self)
      types = RobotRaconteur.string_vector(service_types)
      s = f ? Native.WrappedSubscribeServiceInfo2(native, types, f) : Native.WrappedSubscribeServiceInfo2(native, types)
      ServiceInfo2Subscription.new(s, self)
    end

    # Connects to and keeps connected a service by url (String or Array)
    def subscribe_service(url, username = nil, credentials = nil, objecttype = nil)
      creds = pack_credentials(credentials)
      s = Native.WrappedSubscribeService(native, url_arg(url), username || "", creds, objecttype || "")
      ServiceSubscription.new(s, self)
    end
  end
end
