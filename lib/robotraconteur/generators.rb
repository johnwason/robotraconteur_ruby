# frozen_string_literal: true

module RobotRaconteur
  # Generator types of a generator function: [return type or nil, parameter
  # type or nil] with the generator container removed.
  def self.generator_types(member)
    rt = member.return_type
    ret = rt.nil? || rt.void? ? nil : rt.remove_container
    last = member.params.last
    param = last && last.container_type == ContainerTypes::GENERATOR ? last.remove_container : nil
    [ret, param]
  end

  # Client side of a generator function call. Without a parameter type it
  # is Enumerable (each calls next until the service stops).
  class GeneratorClient
    include Enumerable

    attr_reader :native

    def initialize(native, member, ctx, node)
      @native = native
      @ctx = ctx
      @node = node
      @return_type, @param_type = RobotRaconteur.generator_types(member)
    end

    # The next value (raises StopIterationException when done)
    def next(param = nil)
      rr_unpack(@native.Next(rr_pack(param)))
    end

    # [true, value], or [false, nil] when the generator is done
    def try_next(param = nil)
      r = @native.TryNext(rr_pack(param))
      r.res ? [true, rr_unpack(r.value)] : [false, nil]
    end

    # The block gets (value, err), or (err) for generators returning nothing
    def async_next(param = nil, timeout = -1, &handler)
      raise ArgumentError, "a handler block is required" unless handler

      d = AsyncRequestDirectorImpl.new(handler, @return_type, @ctx, void: @return_type.nil?)
      el = rr_pack(param)
      RobotRaconteur.async_call(d) { |dd, id| @native.AsyncNext(el, RobotRaconteur.timeout_ms(timeout), dd, id) }
    end

    def abort
      @native.Abort
    end

    def async_abort(timeout = -1, &handler)
      d = AsyncVoidReturnDirectorImpl.new(handler || ->(_e) {})
      RobotRaconteur.async_call(d) { |dd, id| @native.AsyncAbort(RobotRaconteur.timeout_ms(timeout), dd, id) }
    end

    def close
      @native.Close
    end

    def async_close(timeout = -1, &handler)
      d = AsyncVoidReturnDirectorImpl.new(handler || ->(_e) {})
      RobotRaconteur.async_call(d) { |dd, id| @native.AsyncClose(RobotRaconteur.timeout_ms(timeout), dd, id) }
    end

    # All remaining values
    def next_all
      @native.NextAll.to_a.map { |e| rr_unpack(e) }
    end

    def each
      return to_enum(:each) unless block_given?
      raise InvalidOperationException, "generator takes a parameter: use next(param)" if @param_type

      loop do
        ok, v = try_next
        break unless ok

        yield v
      end
      self
    end

    private

    def rr_pack(param)
      if @param_type.nil?
        raise ArgumentError, "generator takes no parameter" unless param.nil?

        return nil
      end
      Pack.pack("parameter", param, @param_type, @ctx)
    end

    def rr_unpack(el)
      @return_type.nil? ? nil : Pack.unpack(el, @return_type, @ctx)
    end
  end

  class AsyncGeneratorClientReturnDirectorImpl < Native::AsyncGeneratorClientReturnDirector
    def initialize(handler, member, ctx, node)
      super()
      @handler = handler
      @member = member
      @ctx = ctx
      @node = node
    end

    def handler(gen, error_info)
      if error_info.error_code != 0
        return RobotRaconteur.call_handler(@handler, nil, ErrorUtil.error_info_to_exception(error_info))
      end

      RobotRaconteur.call_handler(@handler, GeneratorClient.new(gen, @member, @ctx, @node), nil)
    end
  end

  # Serves the object a generator function returned. The object provides
  # next (next(param) for generators with a parameter), and optionally abort
  # and close; or async_next(handler) / async_next(param, handler),
  # async_abort(handler), async_close(handler). Raising StopIteration ends
  # the generator, so an Enumerator works as is. Anything else that
  # responds to each (an Array, an Enumerable) is served by its enumerator.
  class GeneratorServerDirectorImpl < Native::WrappedGeneratorServerDirector
    def initialize(gen, member, ctx)
      super()
      @return_type, @param_type = RobotRaconteur.generator_types(member)
      @ctx = ctx
      @gen = if gen.is_a?(Array)
               ArrayGenerator.new(gen)
             elsif gen.is_a?(Enumerator) || (!gen.respond_to?(:next) && !gen.respond_to?(:async_next) &&
                                             gen.respond_to?(:each))
               EnumGenerator.new(gen)
             elsif gen.respond_to?(:next) || gen.respond_to?(:async_next)
               gen
             else
               raise TypeError, "#{member.name} must return a generator (an object with next, or an Enumerable)"
             end
    end

    def Next(m, async_adapter) # rubocop:disable Naming/MethodName
      args = @param_type ? [Pack.unpack(m, @param_type, @ctx)] : []
      if @gen.respond_to?(:async_next)
        async_adapter.MakeAsync
        @gen.async_next(*args, lambda { |ret = nil, err = nil|
          ret, err = nil, ret if @return_type.nil?
          end_value(async_adapter, ret, err)
        })
        return nil
      end
      pack_return(@gen.next(*args))
    end

    def Abort(async_adapter) # rubocop:disable Naming/MethodName
      call_optional(:abort, async_adapter)
    end

    def Close(async_adapter) # rubocop:disable Naming/MethodName
      call_optional(:close, async_adapter)
    end

    private

    def call_optional(name, async_adapter)
      if @gen.respond_to?(:"async_#{name}")
        async_adapter.MakeAsync
        @gen.public_send(:"async_#{name}", lambda { |err = nil|
          async_adapter.End(err ? ErrorUtil.exception_to_error_info(err) : Native::HandlerErrorInfo.new)
        })
      elsif @gen.respond_to?(name)
        @gen.public_send(name)
      end
      nil
    end

    def pack_return(ret)
      return Pack.null_element("return") if @return_type.nil? || ret.nil?

      Pack.pack("return", ret, @return_type, @ctx)
    end

    def end_value(adapter, ret, err)
      raise err if err

      adapter.End(pack_return(ret), Native::HandlerErrorInfo.new)
    rescue Exception => e # rubocop:disable Lint/RescueException
      adapter.End(ErrorUtil.exception_to_error_info(e))
    end
  end

  # Serves an Array as a generator
  class ArrayGenerator
    def initialize(array)
      @array = array
      @index = 0
      @mutex = Mutex.new
    end

    def next
      @mutex.synchronize do
        raise StopIteration if @index >= @array.size

        @index += 1
        @array[@index - 1]
      end
    end

    def abort
      @mutex.synchronize { @index = @array.size }
      raise OperationAbortedException, "generator aborted"
    end

    def close
      @mutex.synchronize { @index = @array.size }
    end
  end

  # Serves an Enumerable (Enumerator, Range, lazy enumerator) as a generator.
  # Generator requests run on any thread, and external enumeration
  # (Enumerator#next) cannot move between threads, so the values are produced
  # by a thread of their own, one value ahead of the requests.
  class EnumGenerator
    DONE = Object.new.freeze

    def initialize(enum)
      @enum = enum
      @queue = SizedQueue.new(1)
      @thread = nil
      @mutex = Mutex.new
      @finished = false
    end

    def next
      start
      raise StopIteration if @finished

      v = @queue.pop
      if v.equal?(DONE)
        @finished = true
        raise StopIteration
      end
      raise v.error if v.is_a?(Failure)

      v
    end

    def abort
      close
      raise OperationAbortedException, "generator aborted"
    end

    def close
      @finished = true
      t = @mutex.synchronize { @thread }
      t&.kill
    end

    Failure = Struct.new(:error)

    private

    def start
      @mutex.synchronize do
        return if @thread

        q = @queue
        enum = @enum
        @thread = Thread.new do
          enum.each { |v| q.push(v) }
          q.push(DONE)
        rescue Exception => e # rubocop:disable Lint/RescueException
          q.push(Failure.new(e))
        end
        @thread.name = "rr-generator"
        @thread.report_on_exception = false
      end
    end
  end

  module GeneratorServer
    module_function

    # Director for skel.RegisterGeneratorServer (the core releases it)
    def director(gen, member, ctx)
      d = GeneratorServerDirectorImpl.new(gen, member, ctx)
      d.objectheapid = OBJECT_HEAP.add(d)
      d
    end
  end
end
