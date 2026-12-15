# frozen_string_literal: true

module RobotRaconteur
  # Calls a block with (stub, event_code, param) for client connection events
  # (Native::ClientServiceListenerEventType_*).
  class ClientServiceListenerDirectorImpl < Native::ClientServiceListenerDirector
    def initialize(block)
      super()
      @block = block
      @stub = nil
    end

    attr_writer :stub

    def Callback(code) # rubocop:disable Naming/MethodName
      @block.call(@stub, code, nil)
    rescue Exception => e # rubocop:disable Lint/RescueException
      RobotRaconteur.log_exception(e, "client service listener")
    end

    def Callback2(code, param) # rubocop:disable Naming/MethodName
      @block.call(@stub, code, param)
    rescue Exception => e # rubocop:disable Lint/RescueException
      RobotRaconteur.log_exception(e, "client service listener")
    end
  end

  # A Robot Raconteur node: RobotRaconteurNode.s is the process's node.
  class RobotRaconteurNode
    LOCK_USER = Native::RobotRaconteurObjectLockFlags_USER_LOCK
    LOCK_CLIENT = Native::RobotRaconteurObjectLockFlags_CLIENT_LOCK

    @s_mutex = Mutex.new

    # The node singleton
    def self.s
      @s_mutex.synchronize { @s ||= new(Native::RobotRaconteurNode._get_s) }
    end

    attr_reader :native

    def initialize(native)
      @native = native
    end

    # TypeContext of the node's registered service types
    def type_context
      # (SWIG returns a new wrapper object for each _get_s call, so compare with the singleton wrapper)
      equal?(RobotRaconteurNode.s) ? RobotRaconteur.node_type_context : (@type_context ||= TypeContext.new(native))
    end

    # -- service types

    # Registers a service definition (robdef text, or a Native::ServiceDefinition)
    def register_service_type(defn)
      register_service_types([defn])
    end

    # Registers service definitions together, so they can refer to each other.
    def register_service_types(defs)
      v = Native::Vectorptr_servicedefinition.new
      defs.each do |d|
        if d.is_a?(String)
          sd = Native::ServiceDefinition.new
          sd.FromString(d)
          d = sd
        end
        v << d
      end
      Native.rrrb_register_service_types(native, v)
      type_context.clear
      nil
    end

    # Registers a robdef file (".robdef" is appended when missing). Relative
    # names are looked up in dirs, then in ROBOTRACONTEUR_ROBDEF_PATH.
    def register_service_type_from_file(name, dirs = [])
      register_service_types_from_files([name], dirs)
    end

    def register_service_types_from_files(names, dirs = [])
      register_service_types(names.map { |n| File.read(find_robdef(n, dirs), encoding: "UTF-8") })
    end

    def find_robdef(name, dirs)
      n = name.end_with?(".robdef") ? name : "#{name}.robdef"
      return n if File.exist?(n)

      paths = dirs + ENV.fetch("ROBOTRACONTEUR_ROBDEF_PATH", "").split(File::PATH_SEPARATOR).reject(&:empty?)
      paths.each do |d|
        f = File.join(d, n)
        return f if File.exist?(f)
      end
      raise SystemResourceException, "service definition file #{n} not found"
    end
    private :find_robdef

    def registered_service_types
      native.GetRegisteredServiceTypes.to_a
    end

    def service_type_registered?(name)
      native.IsServiceTypeRegistered(name)
    end

    # The ServiceInfo of a registered service type, or of one pulled by a
    # client connection (client: a stub of the connection)
    def service_type(name, client = nil)
      ctx_for(client).service(name)
    end

    def service_type_definition(name, client = nil)
      service_type(name, client).def_string
    end

    def pulled_service_types(client)
      native.GetPulledServiceTypes(client.rr_native_stub).to_a
    end

    def unregister_service_type(name)
      native.UnregisterServiceType(name)
      type_context.clear
    end

    # -- values

    # A new structure (or pod / namedarray) value of a qualified type
    def new_structure(type, client = nil, **fields)
      ctx_for(client).value_class(type).new(**fields)
    end

    # The class of a structure, pod or namedarray type
    def get_structure_type(type, client = nil)
      ctx_for(client).value_class(type)
    end
    alias get_pod_type get_structure_type
    alias get_namedarray_type get_structure_type

    # A NamedArrayArray of n zero values (or dims for a multidim array)
    def new_namedarray_array(type, n_or_dims, client = nil)
      NamedArrayArray.zeros(ctx_for(client).value_class(type), n_or_dims)
    end

    # An array of n zero pods
    def new_pod_array(type, n, client = nil)
      cls = ctx_for(client).value_class(type)
      Array.new(n) { cls.new }
    end

    # The constants (and enums) of a service type as a Hash
    def get_constants(service_name, client = nil)
      ctx_for(client).service(service_name).constants
    end

    # Values of a robdef enum as a Hash of name to Integer
    def get_enum(type, client = nil)
      ctx_for(client).resolve(type).values
    end

    # The exception class of a robdef exception type (see
    # RobotRaconteur.remote_exception_class), for rescue
    def get_exception_type(type, client = nil)
      ctx_for(client).service(type.rpartition(".")[0])
      RobotRaconteur.remote_exception_class(type)
    end

    # Packs a value of a robdef type ("double[]", "com.example.S", ...) as a
    # Native::MessageElement, using the types of the node or of a client
    def pack_message_element(value, type, client = nil, name: "value")
      Pack.pack(name, value, TypeInfo.from_type_string(type, name), ctx_for(client))
    end

    # Unpacks a Native::MessageElement holding a value of a robdef type
    def unpack_message_element(element, type, client = nil)
      Pack.unpack(element, TypeInfo.from_type_string(type), ctx_for(client))
    end

    # The Numo array ([n, element count], or [element count] for a single
    # value) of the numbers of a namedarray value or array
    def namedarray_to_array(value)
      case value
      when NamedArrayArray then value.data.dup
      when NamedArrayValue then value.to_numo.dup
      else raise DataTypeException, "expected a namedarray value or NamedArrayArray"
      end
    end

    # A NamedArrayArray (or a value, for a one dimensional array) from a Numo
    # array of numbers ([n, element count]). type: a namedarray class or
    # qualified type name.
    def array_to_namedarray(array, type, client = nil)
      cls = type.is_a?(Class) ? type : ctx_for(client).value_class(type)
      layout = cls.layout
      a = layout.numo_class.cast(array)
      return cls.from_data(a.dup) if a.ndim == 1 && a.size == layout.count
      raise DataTypeException, "array must have #{layout.count} columns" unless a.ndim == 2 && a.shape[1] == layout.count

      NamedArrayArray.new(cls, a.dup)
    end

    def ctx_for(client)
      client ? client.rr_type_context : type_context
    end
    private :ctx_for

    # -- client

    # Connects to a service (url: String or Array of candidate urls). The
    # optional block is a client listener, called with (stub, code, param).
    # credentials: Hash of String to VarValue (or plain values).
    def connect_service(url, username = nil, credentials = nil, objecttype: "", &listener)
      urls = url_arg(url)
      creds = pack_credentials(credentials)
      l = listener && ClientServiceListenerDirectorImpl.new(listener)
      l.objectheapid = OBJECT_HEAP.add(l) if l
      native_stub = native.ConnectService(urls, username || "", creds, l, objecttype || "")
      stub = ServiceStub.wrap(native_stub, self, TypeContext.new(native, native_stub))
      l.stub = stub if l
      stub
    end

    # Connects without blocking: the block is called with (stub, err).
    def async_connect_service(url, username = nil, credentials = nil, objecttype: "", timeout: -1, listener: nil, &handler)
      raise ArgumentError, "a handler block is required" unless handler

      urls = url_arg(url)
      creds = pack_credentials(credentials)
      l = listener && ClientServiceListenerDirectorImpl.new(listener)
      l.objectheapid = OBJECT_HEAP.add(l) if l
      node = self
      d = AsyncStubReturnDirectorImpl.new(handler) do |s|
        stub = ServiceStub.wrap(s, node, TypeContext.new(node.native, s))
        l.stub = stub if l
        stub
      end
      RobotRaconteur.async_call(d) do |dd, id|
        native.AsyncConnectService(urls, username || "", creds, l, objecttype || "", RobotRaconteur.timeout_ms(timeout),
                                   dd, id)
      end
    end

    def disconnect_service(stub)
      native.DisconnectService(stub.rr_native_stub)
    end

    # Disconnects without blocking; the block is called when done.
    def async_disconnect_service(stub, &handler)
      d = AsyncVoidNoErrReturnDirectorImpl.new(handler || -> {})
      RobotRaconteur.async_call(d) { |dd, id| native.AsyncDisconnectService(stub.rr_native_stub, dd, id) }
    end

    def find_object_type(stub, path, index = nil)
      index ? native.FindObjectType(stub.rr_native_stub, path, index.to_s) : native.FindObjectType(stub.rr_native_stub, path)
    end

    def service_attributes(stub)
      t = TypeInfo.new(name: "value", type: DataTypes::VARVALUE, container_type: ContainerTypes::MAP_STRING)
      Pack.unpack(native.GetServiceAttributes(stub.rr_native_stub), t, stub.rr_type_context)
    end

    def service_node_id(stub)
      native.GetServiceNodeID(stub.rr_native_stub)
    end

    def service_node_name(stub)
      native.GetServiceNodeName(stub.rr_native_stub)
    end

    def service_name(stub)
      native.GetServiceName(stub.rr_native_stub)
    end

    def object_service_path(stub)
      native.GetObjectServicePath(stub.rr_native_stub)
    end

    def object_type(stub)
      native.GetObjectType(stub.rr_native_stub)
    end

    # flags: LOCK_USER or LOCK_CLIENT
    def request_object_lock(stub, flags = LOCK_USER)
      native.RequestObjectLock(stub.rr_native_stub, flags)
    end

    def release_object_lock(stub)
      native.ReleaseObjectLock(stub.rr_native_stub)
    end

    def async_request_object_lock(stub, flags = LOCK_USER, timeout: -1, &handler)
      d = AsyncStringReturnDirectorImpl.new(handler)
      RobotRaconteur.async_call(d) do |dd, id|
        native.AsyncRequestObjectLock(stub.rr_native_stub, flags, RobotRaconteur.timeout_ms(timeout), dd, id)
      end
    end

    def async_release_object_lock(stub, timeout: -1, &handler)
      d = AsyncStringReturnDirectorImpl.new(handler)
      RobotRaconteur.async_call(d) do |dd, id|
        native.AsyncReleaseObjectLock(stub.rr_native_stub, RobotRaconteur.timeout_ms(timeout), dd, id)
      end
    end

    # timeout in seconds
    def monitor_enter(stub, timeout = -1)
      native.MonitorEnter(stub.rr_native_stub, RobotRaconteur.timeout_ms(timeout))
    end

    def monitor_exit(stub)
      native.MonitorExit(stub.rr_native_stub)
    end

    # Holds the service object's monitor lock while the block runs
    def monitor(stub, timeout = -1)
      monitor_enter(stub, timeout)
      begin
        yield
      ensure
        monitor_exit(stub)
      end
    end

    # -- service

    # Registers a service object of the qualified object type. Returns its
    # ServerContext.
    def register_service(name, type, obj, security = nil)
      raise ArgumentError, "service object type must be qualified" unless type.include?(".")

      rrobj = ServiceSkelDirector.register(obj, type, self)
      service_def = type.rpartition(".")[0]
      sec = security.respond_to?(:native) ? security.native : security
      ctx = if sec
              native.RegisterService(name, service_def, rrobj, sec)
            else
              native.RegisterService(name, service_def, rrobj)
            end
      ServerContext.wrap(ctx)
    end

    def close_service(name)
      native.CloseService(name)
    end

    def register_transport(transport)
      native.RegisterTransport(transport.respond_to?(:native) ? transport.native : transport)
    end

    # -- node

    def node_id
      native.NodeID
    end

    def node_id=(id)
      native.SetNodeID(id.is_a?(String) ? Native::NodeID.new(id) : id)
    end

    def node_name
      native.NodeName
    end

    def node_name=(name)
      native.SetNodeName(name)
    end

    # Timeouts are in seconds
    def request_timeout
      native.GetRequestTimeout / 1000.0
    end

    def request_timeout=(secs)
      native.SetRequestTimeout(RobotRaconteur.timeout_ms(secs))
    end

    def transport_inactivity_timeout
      native.GetTransportInactivityTimeout / 1000.0
    end

    def transport_inactivity_timeout=(secs)
      native.SetTransportInactivityTimeout(RobotRaconteur.timeout_ms(secs))
    end

    def endpoint_inactivity_timeout
      native.GetEndpointInactivityTimeout / 1000.0
    end

    def endpoint_inactivity_timeout=(secs)
      native.SetEndpointInactivityTimeout(RobotRaconteur.timeout_ms(secs))
    end

    def memory_max_transfer_size
      native.GetMemoryMaxTransferSize
    end

    def memory_max_transfer_size=(n)
      native.SetMemoryMaxTransferSize(n)
    end

    def thread_pool_count
      native.GetThreadPoolCount
    end

    def thread_pool_count=(n)
      native.SetThreadPoolCount(n)
    end

    def robot_raconteur_version
      native.GetRobotRaconteurVersion
    end

    # Current time (UTC) as a Time
    def now_utc
      RobotRaconteur.time_from_us(native.NowUTC)
    end

    def now_node_time
      RobotRaconteur.time_from_us(native.NowNodeTime)
    end

    def now_time_spec
      native.NowTimeSpec
    end

    def node_sync_time_utc
      RobotRaconteur.time_from_us(native.NodeSyncTimeUTC)
    end

    def node_sync_time_spec
      native.NodeSyncTimeSpec
    end

    def shutdown
      native.Shutdown
    end

    private

    def url_arg(url)
      return url if url.is_a?(String)

      v = Native::Vectorstring.new
      url.each { |u| v << u }
      v
    end

    def pack_credentials(credentials)
      return nil if credentials.nil?

      t = TypeInfo.new(name: "credentials", type: DataTypes::VARVALUE, container_type: ContainerTypes::MAP_STRING)
      creds = credentials.to_h { |k, v| [k.to_s, v] }
      Native.rrrb_element_data(Pack.pack("credentials", creds, t, type_context))
    end
  end

  # Ruby Time from microseconds since the epoch (the native time typemap)
  def self.time_from_us(us)
    Time.at(us / 1_000_000, us % 1_000_000, :usec, in: "UTC")
  end


end
