# frozen_string_literal: true

module RobotRaconteur
  # Lock taken by clients with RobotRaconteurNode#monitor_enter. It is not
  # owned by a thread: a client's enter and exit requests can run on
  # different threads.
  class ServiceMonitorLock
    def initialize
      @mutex = Mutex.new
      @cond = ConditionVariable.new
      @locked = false
    end

    # timeout in milliseconds, negative for none
    def enter(timeout)
      deadline = timeout.negative? ? nil : Process.clock_gettime(Process::CLOCK_MONOTONIC) + (timeout / 1000.0)
      @mutex.synchronize do
        while @locked
          if deadline
            left = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
            raise RobotRaconteur::RequestTimeoutException, "monitor lock timed out" if left <= 0

            @cond.wait(@mutex, left)
          else
            @cond.wait(@mutex)
          end
        end
        @locked = true
      end
    end

    def exit
      @mutex.synchronize do
        @locked = false
        @cond.signal
      end
    end
  end

  # Connects a Ruby service object to the core's service skeleton. The object
  # is duck-typed against its robdef object type:
  #
  #   property p:   p and p= (or async_get_p(&h) / async_set_p(v, &h),
  #                 calling h.(value, err) / h.(err))
  #   function f:   f(*args) (or async_f(*args, h)); generator functions
  #                 return a generator (see GeneratorServer)
  #   event e:      the skeleton sets e to an EventHook (unless the object
  #                 already has one); call e.fire(*args) to send it
  #   callback c:   the skeleton sets c to a CallbackServer
  #   objref o:     get_o(index) (or get_o for no index) returns the object,
  #                 or [object, "qualified.Type"] for a derived type
  #   pipe/wire:    the skeleton sets the member to a Pipe/Wire, or to a
  #                 PipeBroadcaster / WireBroadcaster / WireUnicastReceiver
  #                 for readonly/writeonly members
  #   memory m:     m returns an ArrayMemory or MultiDimArrayMemory (or pod /
  #                 namedarray memory)
  #
  # Members are set with obj.<name>= when the object has that setter,
  # otherwise as an instance variable with a singleton reader.
  # Optional: rr_service_object_init(context, service_path),
  # rr_monitor_enter(timeout_ms) / rr_monitor_exit.
  class ServiceSkelDirector < Native::WrappedServiceSkelDirector

    def initialize(obj, type, node)
      super()
      @obj = obj
      @type = type
      @node = node
      @event_connections = []
    end

    def self.register(obj, type, node)
      d = new(obj, type, node)
      Native::WrappedRRObject.new(type, d, OBJECT_HEAP.add(d))
    end

    def ctx
      @node.type_context
    end

    def Init(skel) # rubocop:disable Naming/MethodName
      @skel = skel
      @entry = ctx.resolve(@type)
      @entry.members.each { |m| init_member(m) }
      return unless @obj.respond_to?(:rr_service_object_init)

      @obj.rr_service_object_init(ServerContext.wrap(skel.GetContext), skel.GetServicePath)
    end

    def _CallGetProperty(name, async_adapter) # rubocop:disable Naming/MethodName
      m = member(name)
      if @obj.respond_to?(:"async_get_#{name}")
        async_adapter.MakeAsync
        @obj.public_send(:"async_get_#{name}", lambda { |ret, err = nil|
          async_end_value(async_adapter, "value", m.type) { raise err if err; ret }
        })
        return nil
      end
      pack_return("value", @obj.public_send(name), m.type)
    end

    def _CallSetProperty(name, el, async_adapter) # rubocop:disable Naming/MethodName
      m = member(name)
      v = Pack.unpack(el, m.type, ctx)
      if @obj.respond_to?(:"async_set_#{name}")
        async_adapter.MakeAsync
        @obj.public_send(:"async_set_#{name}", v, ->(err = nil) { async_end_void(async_adapter, err) })
        return
      end
      @obj.public_send(:"#{name}=", v)
      nil
    end

    def _CallFunction(name, args, async_adapter) # rubocop:disable Naming/MethodName
      m = member(name)
      params = m.params.reject { |p| p.container_type == ContainerTypes::GENERATOR }
      els = Pack.elements_by_name(args)
      a = params.map do |p|
        e = els.fetch(p.name) { raise MessageElementNotFoundException, "argument #{p.name} not found" }
        Pack.unpack(e, p, ctx)
      end
      if !m.generator? && @obj.respond_to?(:"async_#{name}")
        async_adapter.MakeAsync
        if m.return_type.void?
          @obj.public_send(:"async_#{name}", *a, ->(err = nil) { async_end_void(async_adapter, err) })
        else
          @obj.public_send(:"async_#{name}", *a, lambda { |ret, err = nil|
            async_end_value(async_adapter, "return", m.return_type) { raise err if err; ret }
          })
        end
        return nil
      end
      ret = @obj.public_send(name, *a)
      if m.generator?
        gen = GeneratorServer.director(ret, m, ctx)
        index = @skel.RegisterGeneratorServer(name, gen)
        return Pack.pack("index", index, TypeInfo.new(name: "index", type: DataTypes::INT32), ctx)
      end
      return Pack.null_element("return") if m.return_type.void?

      pack_return("return", ret, m.return_type)
    end

    def _GetSubObj(name, index) # rubocop:disable Naming/MethodName
      m = member(name)
      getter = :"get_#{name}"
      r = if m.indexed?
            i = m.objref_container_type == ContainerTypes::MAP_STRING ? index : Integer(index)
            @obj.public_send(getter, i)
          else
            @obj.public_send(getter)
          end
      sub, type = r.is_a?(Array) && r.size == 2 && r[1].is_a?(String) ? r : [r, nil]
      raise ObjectNotFoundException, "object #{name}[#{index}] not found" if sub.nil?

      type ||= ctx.resolve(m.object_type, @entry.service.name).qualified_name
      type = @entry.service.qualify(type) unless type.include?(".")
      ServiceSkelDirector.register(sub, type, @node)
    end

    def _GetArrayMemory(name) # rubocop:disable Naming/MethodName
      MemoryServer.director(:array, @obj.public_send(name), member(name), ctx)
    end

    def _GetMultiDimArrayMemory(name) # rubocop:disable Naming/MethodName
      MemoryServer.director(:multidim, @obj.public_send(name), member(name), ctx)
    end

    def _GetPodArrayMemory(name) # rubocop:disable Naming/MethodName
      MemoryServer.director(:pod_array, @obj.public_send(name), member(name), ctx)
    end

    def _GetPodMultiDimArrayMemory(name) # rubocop:disable Naming/MethodName
      MemoryServer.director(:pod_multidim, @obj.public_send(name), member(name), ctx)
    end

    def _GetNamedArrayMemory(name) # rubocop:disable Naming/MethodName
      MemoryServer.director(:namedarray_array, @obj.public_send(name), member(name), ctx)
    end

    def _GetNamedMultiDimArrayMemory(name) # rubocop:disable Naming/MethodName
      MemoryServer.director(:namedarray_multidim, @obj.public_send(name), member(name), ctx)
    end

    # Monitor locks work on objects that implement rr_monitor_enter(timeout)
    # and rr_monitor_exit (e.g. delegating to a ServiceMonitorLock), as in
    # the Python and C++ bindings; other objects refuse them.
    def MonitorEnter(timeout) # rubocop:disable Naming/MethodName
      return @obj.rr_monitor_enter(timeout) if @obj.respond_to?(:rr_monitor_enter)

      raise InvalidOperationException, "Object does not support monitor locks"
    end

    def MonitorExit # rubocop:disable Naming/MethodName
      return @obj.rr_monitor_exit if @obj.respond_to?(:rr_monitor_exit)

      raise InvalidOperationException, "Object does not support monitor locks"
    end

    def ReleaseCastObject # rubocop:disable Naming/MethodName
      @event_connections.each { |hook, h| hook.disconnect(h) }
      @event_connections.clear
      @obj = nil
      @skel = nil
    end

    private

    def member(name)
      @entry.member(name) or raise MemberNotFoundException, "member #{name} not found"
    end

    def pack_return(name, value, type)
      return Pack.null_element(name) if value.nil?

      Pack.pack(name, value, type, ctx)
    end

    def async_end_value(adapter, name, type)
      el = pack_return(name, yield, type)
      adapter.End(el, Native::HandlerErrorInfo.new)
    rescue Exception => e # rubocop:disable Lint/RescueException
      adapter.End(ErrorUtil.exception_to_error_info(e))
    end

    def async_end_void(adapter, err)
      adapter.End(err ? ErrorUtil.exception_to_error_info(err) : Native::HandlerErrorInfo.new)
    end

    def obj_member(name)
      @obj.respond_to?(name) ? @obj.public_send(name) : nil
    end

    def set_obj_member(name, value)
      if @obj.respond_to?(:"#{name}=")
        @obj.public_send(:"#{name}=", value)
      else
        @obj.instance_variable_set(:"@#{name}", value)
        @obj.singleton_class.send(:attr_reader, name) unless @obj.respond_to?(name)
      end
    end

    def init_member(m)
      case m.kind
      when :event then init_event(m)
      when :callback then init_callback(m)
      when :pipe then init_pipe(m)
      when :wire then init_wire(m)
      end
    end

    def init_event(m)
      hook = obj_member(m.name)
      unless hook.is_a?(EventHook)
        hook = EventHook.new
        set_obj_member(m.name, hook)
      end
      skel = @skel
      node_ctx = ctx
      name = m.name
      params = m.params
      h = hook.connect do |*args|
        unless args.size == params.size
          raise ArgumentError, "event #{name}: wrong number of arguments (given #{args.size}, expected #{params.size})"
        end

        els = params.each_with_index.map { |p, i| Pack.pack(p.name, args[i], p, node_ctx) }
        skel.WrappedDispatchEvent(name, Pack.element_list(els))
      end
      @event_connections << [hook, h]
    end

    def init_callback(m)
      skel = @skel
      node_ctx = ctx
      cs = CallbackServer.new do |endpoint, *args|
        unless args.size == m.params.size
          raise ArgumentError,
                "callback #{m.name}: wrong number of arguments (given #{args.size}, expected #{m.params.size})"
        end

        els = m.params.each_with_index.map { |p, i| Pack.pack(p.name, args[i], p, node_ctx) }
        ret = skel.WrappedCallbackCall(m.name, endpoint, Pack.element_list(els))
        m.return_type.void? ? nil : Pack.unpack(ret, m.return_type, node_ctx)
      end
      set_obj_member(m.name, cs)
    end

    def init_pipe(m)
      pipe = Pipe.new(@skel.GetPipe(m.name), m, ctx, nil)
      cur = obj_member(m.name)
      value = if cur.is_a?(PipeBroadcaster) || (cur.nil? && m.readonly?)
                PipeBroadcaster.new(pipe)
              else
                pipe
              end
      set_obj_member(m.name, value)
    end

    def init_wire(m)
      wire = Wire.new(@skel.GetWire(m.name), m, ctx, nil)
      cur = obj_member(m.name)
      value = if cur.is_a?(WireBroadcaster) || (cur.nil? && m.readonly?)
                WireBroadcaster.new(wire)
              elsif cur.is_a?(WireUnicastReceiver) || (cur.nil? && m.writeonly?)
                WireUnicastReceiver.new(wire)
              else
                wire
              end
      set_obj_member(m.name, value)
    end
  end

  # The service a request runs in (RobotRaconteurNode#register_service
  # returns one too).
  class ServerContext
    attr_reader :native

    def self.wrap(native)
      native && new(native)
    end

    def self.current
      wrap(Native::ServerContext.GetCurrentServerContext)
    end

    def self.current_service_path
      Native::ServerContext.GetCurrentServicePath
    end

    def initialize(native)
      @native = native
    end

    def release_service_path(path, endpoints = nil)
      if endpoints
        v = Native::Vectoruint32.new
        endpoints.each { |e| v << e }
        @native.ReleaseServicePath(path, v)
      else
        @native._ReleaseServicePath(path)
      end
    end

    def kick_user(username)
      @native.KickUser(username)
    end

    def request_object_lock(path, username)
      @native.RequestObjectLock(path, username)
    end

    def release_object_lock(path, username, override = false)
      @native.ReleaseObjectLock(path, username, override)
    end

    def object_lock_username(path)
      @native.GetObjectLockUsername(path)
    end

    # Service attributes (Hash of String to VarValue, as robdef varvalue{string})
    def attributes=(attrs)
      t = TypeInfo.new(name: "value", type: DataTypes::VARVALUE, container_type: ContainerTypes::MAP_STRING)
      @native.SetServiceAttributes(Pack.pack("value", attrs, t, RobotRaconteur.node_type_context))
    end

    # Calls the block with (context, event_code, endpoint) for client
    # connect/disconnect and service close events.
    def add_server_service_listener(&block)
      d = ServerServiceListenerDirectorImpl.new(self, block)
      d.objectheapid = OBJECT_HEAP.add(d)
      @native.AddServerServiceListener(d)
    end
  end

  class ServerServiceListenerDirectorImpl < Native::ServerServiceListenerDirector
    def initialize(ctx, block)
      super()
      @ctx = ctx
      @block = block
    end

    def Callback(code, endpoint) # rubocop:disable Naming/MethodName
      @block.call(@ctx, code, endpoint)
    rescue Exception => e # rubocop:disable Lint/RescueException
      RobotRaconteur.log_exception(e, "server service listener")
    end
  end

  # The client connection a service request comes from
  module ServerEndpoint
    module_function

    def current_endpoint
      Native::ServerEndpoint.GetCurrentEndpoint
    end

    def current_remote_node_id
      Native::ServerEndpoint.GetCurrentRemoteNodeID
    end

    def current_remote_node_name
      Native::ServerEndpoint.GetCurrentRemoteNodeName
    end

    # The AuthenticatedUser of the current request's client (nil if none)
    def current_authenticated_user
      u = Native::ServerEndpoint.GetCurrentAuthenticatedUser
      u && AuthenticatedUser.new(u)
    end
  end
end
