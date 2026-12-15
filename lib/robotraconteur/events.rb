# frozen_string_literal: true

module RobotRaconteur
  # Reports an exception raised by user code that runs in a callback, where
  # there is no caller to raise it to (event handlers, async handlers).
  def self.log_exception(exc, context = nil)
    msg = +"Robot Raconteur: exception in #{context || 'callback'}: #{exc.class}: #{exc.message}"
    bt = exc.backtrace
    msg << "\n  " << bt.first(10).join("\n  ") if bt
    warn msg
  rescue StandardError
    nil
  end

  # A robdef event: handlers connected with connect are called with the event
  # arguments when the event fires. On a client, events fire on a callback
  # thread; on a service object, fire sends the event to the clients.
  class EventHook
    def initialize
      @handlers = {}
      @next_handle = 0
      @mutex = Mutex.new
    end

    # Connects a handler (a callable or a block). Returns a handle for disconnect.
    def connect(callable = nil, &block)
      h = callable || block
      raise ArgumentError, "connect needs a callable or a block" unless h.respond_to?(:call)

      @mutex.synchronize do
        @next_handle += 1
        @handlers[@next_handle] = h
        @next_handle
      end
    end

    def disconnect(handle)
      @mutex.synchronize { !@handlers.delete(handle).nil? }
    end

    def handler_count
      @mutex.synchronize { @handlers.size }
    end

    # Calls every handler with args. Exceptions raised by a handler are
    # logged and do not stop the other handlers.
    def fire(*args)
      handlers = @mutex.synchronize { @handlers.values }
      handlers.each do |h|
        h.call(*args)
      rescue Exception => e # rubocop:disable Lint/RescueException
        RobotRaconteur.log_exception(e, "event handler")
      end
      nil
    end
  end

  # A robdef callback on the client side: set function to the callable the
  # service calls.
  class CallbackClient
    attr_accessor :function

    def initialize
      @function = nil
    end
  end

  # A robdef callback on the service side: get_client_function(endpoint)
  # returns a callable that calls the callback of the client connected on
  # endpoint (see ServerEndpoint.current_endpoint).
  class CallbackServer
    def initialize(&func)
      @func = func
    end

    def get_client_function(endpoint)
      f = @func
      ->(*args) { f.call(endpoint, *args) }
    end
  end
end
