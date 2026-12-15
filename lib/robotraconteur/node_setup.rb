# frozen_string_literal: true

module RobotRaconteur
  # Node setup flags (RobotRaconteurNodeSetupFlags)
  module NodeSetupFlags
    Native.constants.grep(/\ARobotRaconteurNodeSetupFlags_/).each do |c|
      const_set(c.to_s.delete_prefix("RobotRaconteurNodeSetupFlags_"), Native.const_get(c))
    end
  end

  # Configures the node's transports and options, from flags and optional
  # command line options (--robotraconteur-*). Use the block form, or call
  # close when done, which shuts the node down:
  #
  #   RobotRaconteur::ClientNodeSetup.new(argv: ARGV) do
  #     c = RobotRaconteur::RRN.connect_service(url)
  #   end
  class RobotRaconteurNodeSetup
    attr_reader :native

    def initialize(node_name, tcp_port, flags, allowed_overrides: nil, argv: nil, node: RobotRaconteurNode.s)
      @node = node
      @native = if allowed_overrides || argv
                  args = Native::Vectorstring.new
                  (argv || []).each { |a| args << a.to_s }
                  Native::WrappedRobotRaconteurNodeSetup.new(node.native, node_name || "", tcp_port, flags,
                                                              allowed_overrides || 0, args)
                else
                  Native::WrappedRobotRaconteurNodeSetup.new(node.native, node_name || "", tcp_port, flags)
                end
      return unless block_given?

      begin
        yield self
      ensure
        close
      end
    end

    def tcp_transport
      @native.GetTcpTransport
    end

    def local_transport
      @native.GetLocalTransport
    end

    def intra_transport
      @native.GetIntraTransport
    end

    def hardware_transport
      @native.GetHardwareTransport
    end

    def command_line_config
      @native.GetCommandLineConfig
    end

    # Shuts the node down
    def close
      return if @closed

      @closed = true
      @native.ReleaseNode
    end
  end

  # Setup for a client: TCP, local and intra transports, discovery listening
  class ClientNodeSetup < RobotRaconteurNodeSetup
    def initialize(node_name: nil, argv: nil, flags: NodeSetupFlags::CLIENT_DEFAULT,
                   allowed_overrides: NodeSetupFlags::CLIENT_DEFAULT_ALLOWED_OVERRIDE, node: RobotRaconteurNode.s, &block)
      super(node_name || "", 0, flags, allowed_overrides: allowed_overrides, argv: argv, node: node, &block)
    end
  end

  # Setup for a service: TCP server on tcp_port, local and intra servers,
  # announce
  class ServerNodeSetup < RobotRaconteurNodeSetup
    def initialize(node_name, tcp_port = 0, argv: nil, flags: NodeSetupFlags::SERVER_DEFAULT,
                   allowed_overrides: NodeSetupFlags::SERVER_DEFAULT_ALLOWED_OVERRIDE, node: RobotRaconteurNode.s, &block)
      super(node_name, tcp_port, flags, allowed_overrides: allowed_overrides, argv: argv, node: node, &block)
    end
  end

  # ServerNodeSetup requiring TLS
  class SecureServerNodeSetup < RobotRaconteurNodeSetup
    def initialize(node_name, tcp_port = 0, argv: nil, flags: NodeSetupFlags::SECURE_SERVER_DEFAULT,
                   allowed_overrides: NodeSetupFlags::SECURE_SERVER_DEFAULT_ALLOWED_OVERRIDE,
                   node: RobotRaconteurNode.s, &block)
      super(node_name, tcp_port, flags, allowed_overrides: allowed_overrides, argv: argv, node: node, &block)
    end
  end
end
