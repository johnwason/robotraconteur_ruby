# frozen_string_literal: true

module RobotRaconteur
  module LogLevel
    TRACE = Native::RobotRaconteur_LogLevel_Trace
    DEBUG = Native::RobotRaconteur_LogLevel_Debug
    INFO = Native::RobotRaconteur_LogLevel_Info
    WARNING = Native::RobotRaconteur_LogLevel_Warning
    ERROR = Native::RobotRaconteur_LogLevel_Error
    FATAL = Native::RobotRaconteur_LogLevel_Fatal
    DISABLE = Native::RobotRaconteur_LogLevel_Disable
  end

  module LogComponent
    Native.constants.grep(/\ARobotRaconteur_LogComponent_/).each do |c|
      const_set(c.to_s.delete_prefix("RobotRaconteur_LogComponent_").upcase, Native.const_get(c))
    end
  end

  # A log record (the fields of RRLogRecord). Time is a Ruby Time.
  LogRecord = Struct.new(:level, :component, :component_name, :component_object_id, :endpoint, :service_path,
                         :member, :message, :time, :source_file, :source_line, :thread_id, :fiber_id,
                         keyword_init: true) do
    def self.from_native(r)
      new(level: r.Level, component: r.Component, component_name: r.ComponentName,
          component_object_id: r.ComponentObjectID, endpoint: r.Endpoint, service_path: r.ServicePath,
          member: r.Member, message: r.Message, time: RobotRaconteur.time_from_us(r.Time),
          source_file: r.SourceFile, source_line: r.SourceLine, thread_id: r.ThreadID, fiber_id: r.FiberID)
    end

    def to_native
      r = Native::RRLogRecord.new
      r.Level = level || LogLevel::INFO
      r.Component = component || LogComponent::USER
      r.ComponentName = component_name.to_s
      r.ComponentObjectID = component_object_id.to_s
      r.Endpoint = endpoint || 0
      r.ServicePath = service_path.to_s
      r.Member = member.to_s
      r.Message = message.to_s
      r.Time = ((time || Time.now).to_r * 1_000_000).to_i
      r.SourceFile = source_file.to_s
      r.SourceLine = source_line || 0
      r.ThreadID = thread_id.to_s
      r.FiberID = fiber_id.to_s
      r
    end
  end

  # Writes log records to a file
  class FileLogRecordHandler
    attr_reader :native

    def initialize(filename = nil, append: true)
      @native = Native::FileLogRecordHandler.new
      open_file(filename, append: append) if filename
    end

    def open_file(filename, append: true)
      @native.OpenFile(filename, append)
    end
  end

  # Calls the block with each LogRecord, on a Ruby thread of its own
  # ("rr-log"). Records are queued by the node (up to max_queue, the rest are
  # dropped and counted), so logging never waits for Ruby code.
  class UserLogRecordHandler
    attr_reader :native

    def initialize(max_queue: 10_000, &handler)
      raise ArgumentError, "a handler block is required" unless handler

      @native = Native::RRRBQueuedLogRecordHandler.new(max_queue)
      @handler = handler
      @thread = Thread.new { run }
      @thread.name = "rr-log"
    end

    def dropped_count
      @native.GetDroppedCount
    end

    # Stops delivering records (those already queued are delivered first)
    def close(timeout = 5)
      @native.Close
      @thread.join(timeout) unless Thread.current == @thread
    end

    private

    def run
      r = Native::RRLogRecord.new
      until @native.IsClosed
        next unless @native.WaitRecord(r, 200)

        begin
          @handler.call(LogRecord.from_native(r))
        rescue Exception => e # rubocop:disable Lint/RescueException
          warn "Robot Raconteur log handler raised #{e.class}: #{e.message}"
        end
      end
    end
  end

  class RobotRaconteurNode
    def log_level
      native.GetLogLevel
    end

    def log_level=(level)
      level.is_a?(String) ? native.SetLogLevelFromString(level) : native.SetLogLevel(level)
    end

    def set_log_level_from_env(env_variable_name = "ROBOTRACONTEUR_LOG_LEVEL")
      native.SetLogLevelFromEnvVariable(env_variable_name)
    end

    def log_level_enabled?(level)
      native.CompareLogLevel(level)
    end

    def log_message(level, message)
      native.LogMessage(level, message.to_s)
    end

    # record: a LogRecord or a Hash of its fields
    def log_record(record)
      record = LogRecord.new(**record) if record.is_a?(Hash)
      r = record.to_native
      r.SetNode(native)
      native.LogRecord(r)
    end

    # handler: FileLogRecordHandler, UserLogRecordHandler, or nil to use the
    # default (stderr)
    def log_record_handler=(handler)
      old = @log_record_handler
      @log_record_handler = handler
      native.SetLogRecordHandler(handler&.native)
      old.close if old.is_a?(UserLogRecordHandler) && !old.equal?(handler)
    end

    attr_reader :log_record_handler
  end
end
