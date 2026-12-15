# frozen_string_literal: true

module RobotRaconteur
  # Base class of all Robot Raconteur errors. Matches the RobotRaconteurException
  # of the C++, C#, Java and Python bindings.
  class RobotRaconteurException < StandardError
    attr_reader :error_code, :error_name, :error_message, :error_subname
    attr_accessor :error_param

    def initialize(code = ErrorCode::UnknownError, name = nil, message = nil, sub_name: nil, param: nil)
      @error_code = code
      @error_name = name.to_s
      @error_message = message.to_s
      @error_subname = sub_name.to_s
      @error_param = param
      super(@error_name.empty? ? @error_message : "#{@error_name} #{@error_message}")
    end
  end
end

require "robotraconteur/errors_gen"

module RobotRaconteur
  # Service defined exceptions (`exception` in a robdef) are subclasses of
  # RobotRaconteurRemoteException, created on first use and named by their
  # fully qualified robdef name. Rescue them with
  #   rescue RobotRaconteur.remote_exception_class("com.example.MyError")
  # or compare #error_name.
  @remote_exception_classes = {}
  @remote_exception_mutex = Mutex.new

  def self.remote_exception_class(qualified_name)
    @remote_exception_mutex.synchronize do
      @remote_exception_classes[qualified_name] ||= begin
        name = qualified_name
        Class.new(RobotRaconteurRemoteException) do
          define_method(:initialize) do |message = nil, sub_name: nil, param: nil|
            super(name, message, sub_name: sub_name, param: param)
          end
          define_singleton_method(:rr_type) { name }
          define_singleton_method(:name) { name }
          define_singleton_method(:to_s) { name }
          define_singleton_method(:inspect) { "#<RobotRaconteur exception #{name}>" }
        end
      end
    end
  end

  # Ruby exceptions raised by service code map to these Robot Raconteur errors
  # when they are sent to a client (anything else is UnknownError).
  # (StopIteration is an IndexError and KeyError an IndexError, so they come first.)
  RUBY_ERROR_CODES = [
    [StopIteration, ErrorCode::StopIteration, "RobotRaconteur.StopIteration"],
    [ArgumentError, ErrorCode::InvalidArgument, "RobotRaconteur.InvalidArgument"],
    [KeyError, ErrorCode::KeyNotFound, "RobotRaconteur.KeyNotFound"],
    [IndexError, ErrorCode::OutOfRange, "RobotRaconteur.OutOfRange"],
    [RangeError, ErrorCode::OutOfRange, "RobotRaconteur.OutOfRange"],
    [NotImplementedError, ErrorCode::NotImplementedError, "RobotRaconteur.NotImplementedError"],
    [TypeError, ErrorCode::DataTypeError, "RobotRaconteur.DataTypeError"]
  ].freeze

  module ErrorUtil
    module_function

    # Exception object for a native HandlerErrorInfo
    def error_info_to_exception(info, param = nil)
      code = info.error_code
      name = info.errorname
      msg = info.errormessage
      sub = info.errorsubname
      if param.nil? && info.param_
        begin
          param = Pack.unpack_varvalue(info.param_)
        rescue StandardError
          param = nil
        end
      end
      make_exception(code, name, msg, sub, param)
    end

    def make_exception(code, name, msg, sub = nil, param = nil)
      sub = nil if sub == ""
      if code == ErrorCode::RemoteError
        cls = RobotRaconteur.remote_exception_class(name)
        return cls.new(msg, sub_name: sub, param: param)
      end
      cls = BUILTIN_ERRORS_BY_CODE[code]
      if cls.nil?
        RobotRaconteurException.new(code, name, msg, sub_name: sub, param: param)
      elsif cls == UnknownException
        UnknownException.new(name, msg, sub_name: sub, param: param)
      elsif cls == RobotRaconteurRemoteException
        RobotRaconteurRemoteException.new(name, msg, sub_name: sub, param: param)
      else
        e = cls.new(msg, sub_name: sub, param: param)
        # keep a non-standard name sent by a peer
        e.instance_variable_set(:@error_name, name) if name && !name.empty? && name != e.error_name
        e
      end
    end

    # [code, name, message, subname, param] for a Ruby exception
    def exception_to_error_fields(exc)
      if exc.is_a?(RobotRaconteurException)
        return [exc.error_code, exc.error_name, exc.error_message, exc.error_subname, exc.error_param]
      end

      RUBY_ERROR_CODES.each do |cls, code, name|
        return [code, name, exc.message, "", nil] if exc.is_a?(cls)
      end
      [ErrorCode::UnknownError, exc.class.name.to_s, exc.message, "", nil]
    end

    def exception_to_error_info(exc)
      code, name, msg, sub, param = exception_to_error_fields(exc)
      info = Native::HandlerErrorInfo.new
      info.error_code = code
      info.errorname = name.to_s
      info.errormessage = msg.to_s
      info.errorsubname = sub.to_s
      unless param.nil?
        begin
          info.param_ = Pack.pack_varvalue("value", param)
        rescue StandardError
          nil
        end
      end
      info
    end

    # Raises the exception for a native HandlerErrorInfo if it holds an error
    def raise_if_error(info)
      return if info.nil? || info.error_code.zero?

      raise error_info_to_exception(info)
    end
  end

  # Called by the native extension (RubyExceptionTypemaps.i)
  def self._native_error_info_to_exception(info)
    ErrorUtil.error_info_to_exception(info)
  end

  # Called by the native extension (RubyExceptionTypemaps.i)
  def self._native_exception_to_error_info(exc)
    ErrorUtil.exception_to_error_info(exc)
  end
end
