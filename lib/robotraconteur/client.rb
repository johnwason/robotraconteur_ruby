# frozen_string_literal: true

require "weakref"

module RobotRaconteur
  # Timeout in seconds (Numeric, negative for none) to the milliseconds the
  # native calls take.
  def self.timeout_ms(timeout)
    return -1 if timeout.nil? || timeout.negative?

    (timeout * 1000).round
  end

  # Runs a native call that takes (Director*, int32_t id): stores the director
  # in the object heap for the duration of the call.
  def self.async_call(director)
    id = OBJECT_HEAP.add(director)
    begin
      yield director, id
    rescue Exception # rubocop:disable Lint/RescueException
      OBJECT_HEAP.delete(id)
      raise
    end
    nil
  end

  # Calls an async handler, reporting the exceptions it raises.
  def self.call_handler(handler, *args)
    handler.call(*args)
  rescue Exception => e # rubocop:disable Lint/RescueException
    log_exception(e, "async handler")
  end

  # Handler of an async request returning a message element
  class AsyncRequestDirectorImpl < Native::AsyncRequestDirector
    # void: handler takes (err); otherwise (value, err), value unpacked as type
    def initialize(handler, type, ctx, void: false)
      super()
      @handler = handler
      @type = type
      @ctx = ctx
      @void = void
    end

    def handler(m, error_info)
      if error_info.error_code != 0
        err = ErrorUtil.error_info_to_exception(error_info)
        return RobotRaconteur.call_handler(@handler, err) if @void

        return RobotRaconteur.call_handler(@handler, nil, err)
      end
      return RobotRaconteur.call_handler(@handler, nil) if @void

      begin
        v = @type.nil? || @type.void? ? nil : Pack.unpack(m, @type, @ctx)
      rescue Exception => e # rubocop:disable Lint/RescueException
        return RobotRaconteur.call_handler(@handler, nil, e)
      end
      RobotRaconteur.call_handler(@handler, v, nil)
    end
  end

  # Handler of an async call returning a stub (connect, objref)
  class AsyncStubReturnDirectorImpl < Native::AsyncStubReturnDirector
    def initialize(handler, &wrap)
      super()
      @handler = handler
      @wrap = wrap
    end

    def handler(stub, error_info)
      if error_info.error_code != 0
        return RobotRaconteur.call_handler(@handler, nil, ErrorUtil.error_info_to_exception(error_info))
      end

      begin
        s = @wrap.call(stub)
      rescue Exception => e # rubocop:disable Lint/RescueException
        return RobotRaconteur.call_handler(@handler, nil, e)
      end
      RobotRaconteur.call_handler(@handler, s, nil)
    end
  end

  class AsyncVoidReturnDirectorImpl < Native::AsyncVoidReturnDirector
    def initialize(handler)
      super()
      @handler = handler
    end

    def handler(error_info)
      err = error_info.error_code == 0 ? nil : ErrorUtil.error_info_to_exception(error_info)
      RobotRaconteur.call_handler(@handler, err)
    end
  end

  class AsyncVoidNoErrReturnDirectorImpl < Native::AsyncVoidNoErrReturnDirector
    def initialize(handler)
      super()
      @handler = handler
    end

    def handler
      RobotRaconteur.call_handler(@handler)
    end
  end

  class AsyncStringReturnDirectorImpl < Native::AsyncStringReturnDirector
    def initialize(handler)
      super()
      @handler = handler
    end

    def handler(ret, error_info)
      if error_info.error_code != 0
        return RobotRaconteur.call_handler(@handler, nil, ErrorUtil.error_info_to_exception(error_info))
      end

      RobotRaconteur.call_handler(@handler, ret, nil)
    end
  end

  class AsyncUInt32ReturnDirectorImpl < Native::AsyncUInt32ReturnDirector
    def initialize(handler)
      super()
      @handler = handler
    end

    def handler(ret, error_info)
      if error_info.error_code != 0
        return RobotRaconteur.call_handler(@handler, nil, ErrorUtil.error_info_to_exception(error_info))
      end

      RobotRaconteur.call_handler(@handler, ret, nil)
    end
  end

  # Receives events and callback calls for a client stub
  class StubDirector < Native::WrappedServiceStubDirector
    def initialize(stub)
      super()
      @stub = stub
    end

    def DispatchEvent(name, args) # rubocop:disable Naming/MethodName
      @stub.__send__(:rr_dispatch_event, name, args)
    rescue Exception => e # rubocop:disable Lint/RescueException
      RobotRaconteur.log_exception(e, "event #{name}")
    end

    def CallbackCall(name, args) # rubocop:disable Naming/MethodName
      @stub.__send__(:rr_callback_call, name, args)
    end
  end

  # Base class of client stubs. A subclass is created for each object type
  # of a connection, with methods for its members:
  #
  #   property p:   p, p=, async_get_p(timeout = -1) { |v, err| },
  #                 async_set_p(v, timeout = -1) { |err| }
  #   function f:   f(*args), async_f(*args, timeout = -1) { |ret, err| }
  #                 ({ |err| } for void functions)
  #   event e:      e (an EventHook: e.connect { |*args| })
  #   callback c:   c (a CallbackClient: c.function = ->(*args) { })
  #   objref o:     get_o(index = nil), async_get_o(index = nil, timeout = -1) { |stub, err| }
  #
  # Timeouts are in seconds.
  class ServiceStub
    attr_reader :rr_native_stub, :rr_type_context, :rr_node

    def initialize(native, node, ctx)
      @rr_native_stub = native
      @rr_node = node
      @rr_type_context = ctx
      @rr_events = {}
      @rr_callbacks = {}
      @rr_members = {}
      self.class.rr_entry.members.each do |m|
        case m.kind
        when :event then @rr_events[m.name] = EventHook.new
        when :callback then @rr_callbacks[m.name] = CallbackClient.new
        end
      end
    end

    class << self
      attr_reader :rr_entry

      def rr_type
        rr_entry.qualified_name
      end
    end

    def rr_type
      self.class.rr_type
    end

    def inspect
      "#<#{self.class.name || 'RobotRaconteur::ServiceStub'} #{rr_type}>"
    end

    private

    def rr_member(name)
      self.class.rr_entry.member(name) or raise MemberNotFoundException, "member #{name} not found"
    end

    def rr_pack_args(m, args, async: false)
      params = m.params.reject { |p| p.container_type == ContainerTypes::GENERATOR }
      unless args.size == params.size
        raise ArgumentError,
              "#{m.name}#{async ? ' (async)' : ''}: wrong number of arguments (given #{args.size}, expected #{params.size})"
      end

      Pack.element_list(params.each_with_index.map { |p, i| Pack.pack(p.name, args[i], p, @rr_type_context) })
    end

    def rr_get_property(m)
      Pack.unpack(@rr_native_stub.PropertyGet(m.name), m.type, @rr_type_context)
    end

    def rr_set_property(m, value)
      @rr_native_stub.PropertySet(m.name, Pack.pack("value", value, m.type, @rr_type_context))
      value
    end

    def rr_call_function(m, args)
      ret = @rr_native_stub.FunctionCall(m.name, rr_pack_args(m, args))
      m.return_type.void? ? nil : Pack.unpack(ret, m.return_type, @rr_type_context)
    end

    def rr_call_generator(m, args)
      gen = @rr_native_stub.GeneratorFunctionCall(m.name, rr_pack_args(m, args))
      GeneratorClient.new(gen, m, @rr_type_context, @rr_node)
    end

    # Splits trailing timeout from async arguments
    def rr_async_args(m, args)
      n = m.params.count { |p| p.container_type != ContainerTypes::GENERATOR }
      timeout = args.size > n ? args.pop : -1
      [args, RobotRaconteur.timeout_ms(timeout)]
    end

    def rr_async_get_property(m, timeout, handler)
      raise ArgumentError, "a handler block is required" unless handler

      d = AsyncRequestDirectorImpl.new(handler, m.type, @rr_type_context)
      RobotRaconteur.async_call(d) do |dd, id|
        @rr_native_stub.async_PropertyGet(m.name, RobotRaconteur.timeout_ms(timeout), dd, id)
      end
    end

    def rr_async_set_property(m, value, timeout, handler)
      raise ArgumentError, "a handler block is required" unless handler

      el = Pack.pack("value", value, m.type, @rr_type_context)
      d = AsyncRequestDirectorImpl.new(handler, nil, @rr_type_context, void: true)
      RobotRaconteur.async_call(d) do |dd, id|
        @rr_native_stub.async_PropertySet(m.name, el, RobotRaconteur.timeout_ms(timeout), dd, id)
      end
    end

    def rr_async_call_function(m, args, handler)
      raise ArgumentError, "a handler block is required" unless handler

      args, timeout = rr_async_args(m, args)
      els = rr_pack_args(m, args, async: true)
      if m.generator?
        d = AsyncGeneratorClientReturnDirectorImpl.new(handler, m, @rr_type_context, @rr_node)
        RobotRaconteur.async_call(d) do |dd, id|
          @rr_native_stub.async_GeneratorFunctionCall(m.name, els, timeout, dd, id)
        end
      else
        d = AsyncRequestDirectorImpl.new(handler, m.return_type, @rr_type_context, void: m.return_type.void?)
        RobotRaconteur.async_call(d) { |dd, id| @rr_native_stub.async_FunctionCall(m.name, els, timeout, dd, id) }
      end
    end

    def rr_objref(m, index)
      native = if m.indexed?
                 raise ArgumentError, "#{m.name} needs an index" if index.nil?

                 @rr_native_stub.FindObjRef(m.name, index.to_s)
               else
                 raise ArgumentError, "#{m.name} takes no index" unless index.nil?

                 @rr_native_stub.FindObjRef(m.name)
               end
      ServiceStub.wrap(native, @rr_node, @rr_type_context)
    end

    def rr_async_objref(m, index, timeout, handler)
      raise ArgumentError, "a handler block is required" unless handler

      node = @rr_node
      ctx = @rr_type_context
      d = AsyncStubReturnDirectorImpl.new(handler) { |s| ServiceStub.wrap(s, node, ctx) }
      t = RobotRaconteur.timeout_ms(timeout)
      RobotRaconteur.async_call(d) do |dd, id|
        if m.indexed?
          @rr_native_stub.async_FindObjRef(m.name, index.to_s, t, dd, id)
        else
          @rr_native_stub.async_FindObjRef(m.name, t, dd, id)
        end
      end
    end

    def rr_unpack_params(params, args)
      els = Pack.elements_by_name(args)
      params.map do |p|
        e = els.fetch(p.name) { raise MessageElementNotFoundException, "argument #{p.name} not found" }
        Pack.unpack(e, p, @rr_type_context)
      end
    end

    def rr_dispatch_event(name, args)
      m = rr_member(name)
      hook = @rr_events[name]
      return if hook.nil? || hook.handler_count.zero?

      hook.fire(*rr_unpack_params(m.params, args))
    end

    def rr_callback_call(name, args)
      m = rr_member(name)
      f = @rr_callbacks[name]&.function
      raise InvalidOperationException, "callback #{name} has no function" if f.nil?

      ret = f.call(*rr_unpack_params(m.params, args))
      return Pack.null_element("return") if m.return_type.void? || ret.nil?

      Pack.pack("return", ret, m.return_type, @rr_type_context)
    end

    def rr_pipe(m)
      @rr_members[m.name] ||= Pipe.new(@rr_native_stub.GetPipe(m.name), m, @rr_type_context, self)
    end

    def rr_wire(m)
      @rr_members[m.name] ||= Wire.new(@rr_native_stub.GetWire(m.name), m, @rr_type_context, self)
    end

    def rr_memory(m)
      @rr_members[m.name] ||= MemoryClient.create(@rr_native_stub, m, @rr_type_context)
    end

    public

    # Ruby stub per C++ stub address (weak, so a stub nobody holds is
    # collected). A Hash of WeakRef, not ObjectSpace::WeakMap: WeakMap compares
    # keys by identity, and an address is a Bignum (a new object each time)
    # where it does not fit a Fixnum, as on Windows. A live Ruby stub holds its
    # C++ stub, so the address is not reused while the entry is alive.
    STUBS = {}
    STUBS_MUTEX = Mutex.new
    private_constant :STUBS, :STUBS_MUTEX

    # The Ruby stub of a native stub (created on first use). Without ctx the
    # stub gets a type context of its own connection's pulled types.
    def self.wrap(native, node, ctx = nil)
      return nil if native.nil?

      key = Native.rrrb_stub_address(native)
      STUBS_MUTEX.synchronize do
        s = live_stub(key)
        return s if s

        ot = native.RR_objecttype
        ctx ||= TypeContext.new(node.native, native)
        entry = ctx.resolve("#{ot.GetServiceDefinition.Name}.#{ot.Name}")
        s = stub_class(entry).new(native, node, ctx)
        d = StubDirector.new(s)
        native.SetRRDirector(d, OBJECT_HEAP.add(d))
        prune_stubs if (STUBS.size % 256).zero?
        STUBS[key] = WeakRef.new(s)
        s
      end
    end

    def self.live_stub(key)
      ref = STUBS[key]
      return nil unless ref

      ref.__getobj__
    rescue WeakRef::RefError
      STUBS.delete(key)
      nil
    end

    def self.prune_stubs
      STUBS.delete_if { |_, ref| !ref.weakref_alive? }
    end
    private_class_method :live_stub, :prune_stubs

    # Stub class of an object type (one per type and type context)
    def self.stub_class(entry)
      entry.instance_variable_get(:@rr_stub_class) || entry.instance_variable_set(:@rr_stub_class, build_class(entry))
    end

    def self.build_class(entry)
      cls = Class.new(ServiceStub)
      cls.instance_variable_set(:@rr_entry, entry)
      entry.members.each { |m| define_member(cls, m) }
      cls
    end

    def self.define_member(cls, m)
      n = m.name
      case m.kind
      when :property
        cls.define_method(n) { rr_get_property(m) } unless m.writeonly?
        cls.define_method(:"#{n}=") { |v| rr_set_property(m, v) } unless m.readonly?
        cls.define_method(:"async_get_#{n}") { |timeout = -1, &h| rr_async_get_property(m, timeout, h) }
        cls.define_method(:"async_set_#{n}") { |v, timeout = -1, &h| rr_async_set_property(m, v, timeout, h) }
      when :function
        if m.generator?
          cls.define_method(n) { |*args| rr_call_generator(m, args) }
        else
          cls.define_method(n) { |*args| rr_call_function(m, args) }
        end
        cls.define_method(:"async_#{n}") { |*args, &h| rr_async_call_function(m, args, h) }
      when :event
        cls.define_method(n) { @rr_events[n] }
      when :callback
        cls.define_method(n) { @rr_callbacks[n] }
      when :objref
        cls.define_method(:"get_#{n}") { |index = nil| rr_objref(m, index) }
        if m.indexed?
          cls.define_method(:"async_get_#{n}") { |index, timeout = -1, &h| rr_async_objref(m, index, timeout, h) }
        else
          cls.define_method(:"async_get_#{n}") { |timeout = -1, &h| rr_async_objref(m, nil, timeout, h) }
        end
      when :pipe
        cls.define_method(n) { rr_pipe(m) }
      when :wire
        cls.define_method(n) { rr_wire(m) }
      when :memory
        cls.define_method(n) { rr_memory(m) }
      end
    end
  end
end
