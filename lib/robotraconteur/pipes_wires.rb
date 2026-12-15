# frozen_string_literal: true

module RobotRaconteur
  # Helpers for members that pack values of the member's type
  module MemberValues
    private

    def rr_pack_value(value)
      Pack.pack("value", value, @type, @ctx)
    end

    def rr_unpack_value(el)
      Pack.unpack(el, @type, @ctx)
    end

    def rr_heap_director(director)
      [director, OBJECT_HEAP.add(director)]
    end
  end

  # ------------------------------------------------------------------ pipes

  class PipeEndpointDirectorImpl < Native::WrappedPipeEndpointDirector
    def initialize(endpoint)
      super()
      @endpoint = endpoint
    end

    def PipeEndpointClosedCallback # rubocop:disable Naming/MethodName
      cb = @endpoint.pipe_endpoint_closed_callback
      cb&.call(@endpoint)
    rescue Exception => e # rubocop:disable Lint/RescueException
      RobotRaconteur.log_exception(e, "pipe endpoint closed callback")
    end

    def PacketReceivedEvent # rubocop:disable Naming/MethodName
      @endpoint.packet_received_event.fire(@endpoint)
    end

    def PacketAckReceivedEvent(packetnum) # rubocop:disable Naming/MethodName
      @endpoint.packet_ack_received_event.fire(@endpoint, packetnum)
    end
  end

  # One connected end of a pipe. Packets are values of the pipe's type.
  class PipeEndpoint
    include MemberValues

    attr_reader :native, :packet_received_event, :packet_ack_received_event
    # Called with (endpoint) when the endpoint is closed
    attr_accessor :pipe_endpoint_closed_callback

    def initialize(native, type, ctx)
      @native = native
      @type = type
      @ctx = ctx
      @packet_received_event = EventHook.new
      @packet_ack_received_event = EventHook.new
      @pipe_endpoint_closed_callback = nil
      native.SetRRDirector(*rr_heap_director(PipeEndpointDirectorImpl.new(self)))
    end

    def index
      @native.GetIndex
    end

    def endpoint
      @native.GetEndpoint
    end

    def available
      @native.Available
    end

    def unreliable?
      @native.IsUnreliable
    end

    def direction
      @native.Direction
    end

    def request_packet_ack
      @native.GetRequestPacketAck
    end

    def request_packet_ack=(v)
      @native.SetRequestPacketAck(v)
    end

    def ignore_received
      @native.GetIgnoreReceived
    end

    def ignore_received=(v)
      @native.SetIgnoreReceived(v)
    end

    # Sends a packet; returns its packet number
    def send_packet(packet)
      @native.SendPacket(rr_pack_value(packet))
    end

    # Sends without blocking; the block gets (packet_number, err)
    def async_send_packet(packet, &handler)
      d = AsyncUInt32ReturnDirectorImpl.new(handler || ->(_n, _e) {})
      RobotRaconteur.async_call(d) { |dd, id| @native.AsyncSendPacket(rr_pack_value(packet), dd, id) }
    end

    def receive_packet
      rr_unpack_value(@native.ReceivePacket)
    end

    def peek_next_packet
      rr_unpack_value(@native.PeekNextPacket)
    end

    # Waits for a packet (timeout in seconds, negative to wait forever)
    def receive_packet_wait(timeout = -1)
      rr_unpack_value(@native.ReceivePacketWait(RobotRaconteur.timeout_ms(timeout)))
    end

    def peek_next_packet_wait(timeout = -1)
      rr_unpack_value(@native.PeekNextPacketWait(RobotRaconteur.timeout_ms(timeout)))
    end

    # [true, packet], or [false, nil] on timeout
    def try_receive_packet_wait(timeout = -1, peek = false)
      r = @native.TryReceivePacketWait(RobotRaconteur.timeout_ms(timeout), peek)
      r.res ? [true, rr_unpack_value(r.packet)] : [false, nil]
    end

    def close
      @native.Close
    end

    def async_close(timeout = 2, &handler)
      d = AsyncVoidReturnDirectorImpl.new(handler || ->(_e) {})
      RobotRaconteur.async_call(d) { |dd, id| @native.AsyncClose(RobotRaconteur.timeout_ms(timeout), dd, id) }
    end
  end

  class AsyncPipeEndpointReturnDirectorImpl < Native::AsyncPipeEndpointReturnDirector
    def initialize(handler, type, ctx)
      super()
      @handler = handler
      @type = type
      @ctx = ctx
    end

    def handler(ep, error_info)
      if error_info.error_code != 0
        return RobotRaconteur.call_handler(@handler, nil, ErrorUtil.error_info_to_exception(error_info))
      end

      RobotRaconteur.call_handler(@handler, PipeEndpoint.new(ep, @type, @ctx), nil)
    end
  end

  class PipeServerConnectDirectorImpl < Native::WrappedPipeServerConnectDirector
    def initialize(callback, type, ctx)
      super()
      @callback = callback
      @type = type
      @ctx = ctx
    end

    def PipeConnectCallback(ep) # rubocop:disable Naming/MethodName
      @callback.call(PipeEndpoint.new(ep, @type, @ctx))
    end
  end

  # A pipe member. On a client, connect opens an endpoint; on a service,
  # set pipe_connect_callback to receive endpoints clients connect.
  class Pipe
    attr_reader :native

    def initialize(native, member, ctx, stub)
      @native = native
      @member = member
      @type = member.type
      @ctx = ctx
      @stub = stub
      @connect_callback = nil
    end

    def member_name
      @native.GetMemberName
    end

    def direction
      @native.Direction
    end

    # Connects an endpoint (index -1 for any free index)
    def connect(index = -1)
      PipeEndpoint.new(@native.Connect(index), @type, @ctx)
    end

    def async_connect(index = -1, timeout = -1, &handler)
      raise ArgumentError, "a handler block is required" unless handler

      d = AsyncPipeEndpointReturnDirectorImpl.new(handler, @type, @ctx)
      RobotRaconteur.async_call(d) { |dd, id| @native.AsyncConnect(index, RobotRaconteur.timeout_ms(timeout), dd, id) }
    end

    attr_reader :pipe_connect_callback

    # Service: called with each PipeEndpoint a client connects
    def pipe_connect_callback=(callback)
      @connect_callback = callback
      d = PipeServerConnectDirectorImpl.new(callback, @type, @ctx)
      @native.SetWrappedPipeConnectCallback(d, OBJECT_HEAP.add(d))
    end

    # @private
    def type_info
      [@type, @ctx]
    end
  end

  class PipeBroadcasterPredicateDirectorImpl < Native::WrappedPipeBroadcasterPredicateDirector
    def initialize(predicate)
      super()
      @predicate = predicate
    end

    def Predicate(client_endpoint, index) # rubocop:disable Naming/MethodName
      @predicate.call(client_endpoint, index) ? true : false
    end
  end

  # Sends packets to every client connected to a (readonly) service pipe.
  class PipeBroadcaster
    include MemberValues

    attr_reader :pipe, :native

    def initialize(pipe, maximum_backlog = -1)
      @pipe = pipe
      @type, @ctx = pipe.type_info
      @native = Native::WrappedPipeBroadcaster.new
      @native.Init(pipe.native, maximum_backlog)
    end

    def send_packet(packet)
      @native.SendPacket(rr_pack_value(packet))
    end

    def async_send_packet(packet, &handler)
      d = AsyncVoidNoErrReturnDirectorImpl.new(handler || -> {})
      RobotRaconteur.async_call(d) { |dd, id| @native.AsyncSendPacket(rr_pack_value(packet), dd, id) }
    end

    def active_pipe_endpoint_count
      @native.GetActivePipeEndpointCount
    end

    # Callable (client_endpoint, index) -> bool choosing who receives packets
    def predicate=(predicate)
      d = PipeBroadcasterPredicateDirectorImpl.new(predicate)
      @native.SetPredicateDirector(d, OBJECT_HEAP.add(d))
    end

    def max_backlog
      @native.GetMaxBacklog
    end

    def max_backlog=(n)
      @native.SetMaxBacklog(n)
    end
  end

  # ------------------------------------------------------------------ wires

  class WireConnectionDirectorImpl < Native::WrappedWireConnectionDirector
    def initialize(connection)
      super()
      @connection = connection
    end

    def WireValueChanged(value, time) # rubocop:disable Naming/MethodName
      hook = @connection.wire_value_changed
      return if hook.handler_count.zero?

      hook.fire(@connection, @connection.send(:rr_unpack_value, value), time)
    rescue Exception => e # rubocop:disable Lint/RescueException
      RobotRaconteur.log_exception(e, "wire value changed")
    end

    def WireConnectionClosedCallback # rubocop:disable Naming/MethodName
      cb = @connection.wire_connection_closed_callback
      cb&.call(@connection)
    rescue Exception => e # rubocop:disable Lint/RescueException
      RobotRaconteur.log_exception(e, "wire connection closed callback")
    end
  end

  # A connected wire. in_value is the latest value from the other end;
  # set out_value to send. Lifespans are in seconds (negative: forever).
  class WireConnection
    include MemberValues

    attr_reader :native
    # Fired with (connection, value, time) when a new in value arrives
    attr_reader :wire_value_changed
    # Called with (connection) when the connection closes
    attr_accessor :wire_connection_closed_callback

    def initialize(native, type, ctx)
      @native = native
      @type = type
      @ctx = ctx
      @wire_value_changed = EventHook.new
      @wire_connection_closed_callback = nil
      native.SetRRDirector(*rr_heap_director(WireConnectionDirectorImpl.new(self)))
    end

    def endpoint
      @native.GetEndpoint
    end

    def direction
      @native.Direction
    end

    def in_value
      rr_unpack_value(@native.GetInValue)
    end

    def out_value
      rr_unpack_value(@native.GetOutValue)
    end

    def out_value=(value)
      @native.SetOutValue(rr_pack_value(value))
    end

    def last_value_received_time
      @native.GetLastValueReceivedTime
    end

    def last_value_sent_time
      @native.GetLastValueSentTime
    end

    def in_value_valid?
      @native.GetInValueValid
    end

    def out_value_valid?
      @native.GetOutValueValid
    end

    # [true, value, time] or [false, nil, nil]
    def try_get_in_value
      r = @native.TryGetInValue
      r.res ? [true, rr_unpack_value(r.value), r.ts] : [false, nil, nil]
    end

    def try_get_out_value
      r = @native.TryGetOutValue
      r.res ? [true, rr_unpack_value(r.value), r.ts] : [false, nil, nil]
    end

    def wait_in_value_valid(timeout = -1)
      @native.WaitInValueValid(RobotRaconteur.timeout_ms(timeout))
    end

    def wait_out_value_valid(timeout = -1)
      @native.WaitOutValueValid(RobotRaconteur.timeout_ms(timeout))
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

    def out_value_lifespan
      ms = @native.GetOutValueLifespan
      ms.negative? ? -1 : ms / 1000.0
    end

    def out_value_lifespan=(secs)
      @native.SetOutValueLifespan(RobotRaconteur.timeout_ms(secs))
    end

    def close
      @native.Close
    end

    def async_close(timeout = 2, &handler)
      d = AsyncVoidReturnDirectorImpl.new(handler || ->(_e) {})
      RobotRaconteur.async_call(d) { |dd, id| @native.AsyncClose(RobotRaconteur.timeout_ms(timeout), dd, id) }
    end
  end

  class AsyncWireConnectionReturnDirectorImpl < Native::AsyncWireConnectionReturnDirector
    def initialize(handler, type, ctx)
      super()
      @handler = handler
      @type = type
      @ctx = ctx
    end

    def handler(c, error_info)
      if error_info.error_code != 0
        return RobotRaconteur.call_handler(@handler, nil, ErrorUtil.error_info_to_exception(error_info))
      end

      RobotRaconteur.call_handler(@handler, WireConnection.new(c, @type, @ctx), nil)
    end
  end

  class AsyncWirePeekReturnDirectorImpl < Native::AsyncWirePeekReturnDirector
    def initialize(handler, type, ctx)
      super()
      @handler = handler
      @type = type
      @ctx = ctx
    end

    def handler(value, ts, error_info)
      if error_info.error_code != 0
        return RobotRaconteur.call_handler(@handler, nil, nil, ErrorUtil.error_info_to_exception(error_info))
      end

      begin
        v = Pack.unpack(value, @type, @ctx)
      rescue Exception => e # rubocop:disable Lint/RescueException
        return RobotRaconteur.call_handler(@handler, nil, nil, e)
      end
      RobotRaconteur.call_handler(@handler, v, ts, nil)
    end
  end

  class WireServerConnectDirectorImpl < Native::WrappedWireServerConnectDirector
    def initialize(callback, type, ctx)
      super()
      @callback = callback
      @type = type
      @ctx = ctx
    end

    def WireConnectCallback(c) # rubocop:disable Naming/MethodName
      @callback.call(WireConnection.new(c, @type, @ctx))
    end
  end

  class WireServerPeekValueDirectorImpl < Native::WrappedWireServerPeekValueDirector
    def initialize(callback, type, ctx)
      super()
      @callback = callback
      @type = type
      @ctx = ctx
    end

    def PeekValue(ep) # rubocop:disable Naming/MethodName
      Pack.pack("value", @callback.call(ep), @type, @ctx)
    end
  end

  class WireServerPokeValueDirectorImpl < Native::WrappedWireServerPokeValueDirector
    def initialize(callback, type, ctx)
      super()
      @callback = callback
      @type = type
      @ctx = ctx
    end

    def PokeValue(value, ts, ep) # rubocop:disable Naming/MethodName
      @callback.call(Pack.unpack(value, @type, @ctx), ts, ep)
      nil
    end
  end

  # A wire member. On a client: connect, or peek/poke values without a
  # connection. On a service: set the callbacks.
  class Wire
    include MemberValues

    attr_reader :native, :wire_connect_callback, :peek_in_value_callback, :peek_out_value_callback,
                :poke_out_value_callback

    def initialize(native, member, ctx, stub)
      @native = native
      @member = member
      @type = member.type
      @ctx = ctx
      @stub = stub
    end

    def member_name
      @native.GetMemberName
    end

    def direction
      @native.Direction
    end

    def connect
      WireConnection.new(@native.Connect, @type, @ctx)
    end

    def async_connect(timeout = -1, &handler)
      raise ArgumentError, "a handler block is required" unless handler

      d = AsyncWireConnectionReturnDirectorImpl.new(handler, @type, @ctx)
      RobotRaconteur.async_call(d) { |dd, id| @native.AsyncConnect(RobotRaconteur.timeout_ms(timeout), dd, id) }
    end

    # [value, time]
    def peek_in_value
      ts = Native::TimeSpec.new
      v = @native.PeekInValue(ts)
      [rr_unpack_value(v), ts]
    end

    def peek_out_value
      ts = Native::TimeSpec.new
      v = @native.PeekOutValue(ts)
      [rr_unpack_value(v), ts]
    end

    def poke_out_value(value)
      @native.PokeOutValue(rr_pack_value(value))
    end

    # The block gets (value, time, err)
    def async_peek_in_value(timeout = -1, &handler)
      d = AsyncWirePeekReturnDirectorImpl.new(handler, @type, @ctx)
      RobotRaconteur.async_call(d) { |dd, id| @native.AsyncPeekInValue(RobotRaconteur.timeout_ms(timeout), dd, id) }
    end

    def async_peek_out_value(timeout = -1, &handler)
      d = AsyncWirePeekReturnDirectorImpl.new(handler, @type, @ctx)
      RobotRaconteur.async_call(d) { |dd, id| @native.AsyncPeekOutValue(RobotRaconteur.timeout_ms(timeout), dd, id) }
    end

    # The block gets (err)
    def async_poke_out_value(value, timeout = -1, &handler)
      el = rr_pack_value(value)
      d = AsyncVoidReturnDirectorImpl.new(handler || ->(_e) {})
      RobotRaconteur.async_call(d) do |dd, id|
        @native.AsyncPokeOutValue(el, RobotRaconteur.timeout_ms(timeout), dd, id)
      end
    end

    # Service: called with each WireConnection a client connects
    def wire_connect_callback=(callback)
      @wire_connect_callback = callback
      d = WireServerConnectDirectorImpl.new(callback, @type, @ctx)
      @native.SetWrappedWireConnectCallback(d, OBJECT_HEAP.add(d))
    end

    # Service: callable (endpoint) -> value
    def peek_in_value_callback=(callback)
      @peek_in_value_callback = callback
      d = WireServerPeekValueDirectorImpl.new(callback, @type, @ctx)
      @native.SetPeekInValueCallback(d, OBJECT_HEAP.add(d))
    end

    def peek_out_value_callback=(callback)
      @peek_out_value_callback = callback
      d = WireServerPeekValueDirectorImpl.new(callback, @type, @ctx)
      @native.SetPeekOutValueCallback(d, OBJECT_HEAP.add(d))
    end

    # Service: callable (value, time, endpoint)
    def poke_out_value_callback=(callback)
      @poke_out_value_callback = callback
      d = WireServerPokeValueDirectorImpl.new(callback, @type, @ctx)
      @native.SetPokeOutValueCallback(d, OBJECT_HEAP.add(d))
    end

    # @private
    def type_info
      [@type, @ctx]
    end
  end

  class WireBroadcasterPredicateDirectorImpl < Native::WrappedWireBroadcasterPredicateDirector
    def initialize(predicate)
      super()
      @predicate = predicate
    end

    def Predicate(client_endpoint) # rubocop:disable Naming/MethodName
      @predicate.call(client_endpoint) ? true : false
    end
  end

  # Sends the out value to every client connected to a (readonly) service wire.
  class WireBroadcaster
    include MemberValues

    attr_reader :wire, :native

    def initialize(wire)
      @wire = wire
      @type, @ctx = wire.type_info
      @native = Native::WrappedWireBroadcaster.new
      @native.Init(wire.native)
    end

    def out_value=(value)
      @native.SetOutValue(rr_pack_value(value))
    end

    def active_wire_connection_count
      @native.GetActiveWireConnectionCount
    end

    # Callable (client_endpoint) -> bool
    def predicate=(predicate)
      d = WireBroadcasterPredicateDirectorImpl.new(predicate)
      @native.SetPredicateDirector(d, OBJECT_HEAP.add(d))
    end

    def out_value_lifespan
      ms = @native.GetOutValueLifespan
      ms.negative? ? -1 : ms / 1000.0
    end

    def out_value_lifespan=(secs)
      @native.SetOutValueLifespan(RobotRaconteur.timeout_ms(secs))
    end

    # Callable (endpoint) -> value for clients peeking the in value
    def peek_in_value_callback=(callback)
      d = WireServerPeekValueDirectorImpl.new(callback, @type, @ctx)
      @native.SetPeekInValueCallback(d, OBJECT_HEAP.add(d))
    end
  end

  # Receives the value written by the client of a (writeonly) service wire.
  class WireUnicastReceiver
    include MemberValues

    attr_reader :wire, :native
    # Fired with (value, time, endpoint)
    attr_reader :in_value_changed

    def initialize(wire)
      @wire = wire
      @type, @ctx = wire.type_info
      @native = Native::WrappedWireUnicastReceiver.new
      @native.Init(wire.native)
      @in_value_changed = EventHook.new
      hook = @in_value_changed
      d = WireServerPokeValueDirectorImpl.new(->(v, ts, ep) { hook.fire(v, ts, ep) }, @type, @ctx)
      @native.AddInValueChangedListener(d, OBJECT_HEAP.add(d))
    end

    # [value, time, endpoint]
    def in_value
      ts = Native::TimeSpec.new
      v, ep = @native.GetInValue(ts)
      [rr_unpack_value(v), ts, ep]
    end

    def in_value_lifespan
      ms = @native.GetInValueLifespan
      ms.negative? ? -1 : ms / 1000.0
    end

    def in_value_lifespan=(secs)
      @native.SetInValueLifespan(RobotRaconteur.timeout_ms(secs))
    end
  end

  # Sends wire values and pipe packets to each client at its own rate
  # (BroadcastDownsampler of the core).
  class BroadcastDownsampler
    attr_reader :native

    def initialize(context, default_downsample = 0)
      @native = Native::BroadcastDownsampler.new
      @native.Init(context.respond_to?(:native) ? context.native : context, default_downsample)
    end

    def get_client_downsample(ep)
      @native.GetClientDownsample(ep)
    end

    def set_client_downsample(ep, downsample)
      @native.SetClientDownsample(ep, downsample)
    end

    def begin_step
      @native.BeginStep
    end

    def end_step
      @native.EndStep
    end

    # Runs the block between begin_step and end_step
    def step
      begin_step
      begin
        yield
      ensure
        end_step
      end
    end

    def add_pipe_broadcaster(broadcaster)
      @native.AddPipeBroadcaster(broadcaster.native)
    end

    def add_wire_broadcaster(broadcaster)
      @native.AddWireBroadcaster(broadcaster.native)
    end
  end
end
