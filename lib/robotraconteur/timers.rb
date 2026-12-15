# frozen_string_literal: true

module RobotRaconteur
  # Passed to a timer handler. Times are Ruby Times (UTC).
  TimerEvent = Struct.new(:stopped, :last_expected, :last_real, :current_expected, :current_real) do
    def self.from_native(e)
      new(e.stopped, RobotRaconteur.time_from_us(e.last_expected), RobotRaconteur.time_from_us(e.last_real),
          RobotRaconteur.time_from_us(e.current_expected), RobotRaconteur.time_from_us(e.current_real))
    end
  end

  class AsyncTimerEventReturnDirectorImpl < Native::AsyncTimerEventReturnDirector
    def initialize(handler)
      super()
      @handler = handler
    end

    def handler(ev, error_info)
      return if error_info.error_code != 0

      RobotRaconteur.call_handler(@handler, TimerEvent.from_native(ev))
    end
  end

  # A timer of the node: the handler gets a TimerEvent. Periods in seconds.
  class Timer
    attr_reader :native

    def initialize(native)
      @native = native
    end

    def start = @native.Start
    def stop = @native.Stop
    def try_stop = @native.TryStop
    def running? = @native.IsRunning
    def period = @native.GetPeriod / 1000.0

    def period=(secs)
      @native.SetPeriod((secs * 1000).round)
    end
  end

  # Sleeps to keep a loop at a frequency (Hz)
  class Rate
    attr_reader :native

    def initialize(native)
      @native = native
    end

    def sleep
      @native.Sleep
    end
  end

  # An event that resets itself when a wait returns
  class AutoResetEvent
    attr_reader :native

    def initialize(native = Native::AutoResetEvent.new)
      @native = native
    end

    def set = @native.Set
    def reset = @native.Reset

    # timeout in seconds (nil to wait forever); true when set
    def wait(timeout = nil)
      return (@native.WaitOne; true) if timeout.nil? || timeout.negative?

      @native.WaitOne((timeout * 1000).round)
    end
  end

  class RobotRaconteurNode
    # A timer calling the block with a TimerEvent every period seconds (once
    # if oneshot). Call start on it.
    def create_timer(period, oneshot = false, &handler)
      raise ArgumentError, "a handler block is required" unless handler

      d = AsyncTimerEventReturnDirectorImpl.new(handler)
      id = OBJECT_HEAP.add(d)
      begin
        Timer.new(native.CreateTimer((period * 1000).round, oneshot, d, id))
      rescue Exception # rubocop:disable Lint/RescueException
        OBJECT_HEAP.delete(id)
        raise
      end
    end

    def create_rate(frequency)
      Rate.new(native.CreateRate(frequency.to_f))
    end

    def create_auto_reset_event
      AutoResetEvent.new(native.CreateAutoResetEvent)
    end

    # Runs the block on the node's thread pool
    def post_to_thread_pool(&block)
      raise ArgumentError, "a block is required" unless block

      d = AsyncVoidNoErrReturnDirectorImpl.new(block)
      RobotRaconteur.async_call(d) { |dd, id| native.PostToThreadPool(dd, id) }
    end
  end
end
