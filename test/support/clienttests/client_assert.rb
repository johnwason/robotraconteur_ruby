# frozen_string_literal: true

require "numo/narray"

# Small assertion helpers for the ported client tests. They raise
# RRTest::ClientTestFailure with a useful message, so the client tests run
# from minitest or from a plain Ruby program.
module RRTest
  class ClientTestFailure < StandardError; end

  # threading.Event equivalent
  class TestEvent
    def initialize
      @mutex = Mutex.new
      @cv = ConditionVariable.new
      @set = false
    end

    def set
      @mutex.synchronize do
        @set = true
        @cv.broadcast
      end
    end

    def set?
      @mutex.synchronize { @set }
    end

    # Waits up to timeout seconds (nil: forever). Returns whether it is set.
    def wait(timeout = nil)
      deadline = timeout && (Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout)
      @mutex.synchronize do
        until @set
          if deadline
            rem = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
            break if rem <= 0

            @cv.wait(@mutex, rem)
          else
            @cv.wait(@mutex)
          end
        end
        @set
      end
    end
  end

  module ClientAssert
    @count = 0
    @count_mutex = Mutex.new

    # Number of checks run since the last call (for test runners' counts)
    def self.take_count
      @count_mutex.synchronize { @count.tap { @count = 0 } }
    end

    def self.counted
      @count_mutex.synchronize { @count += 1 }
    end

    module_function

    def fail!(msg)
      raise ClientTestFailure, msg
    end

    def check(cond, msg = "check failed")
      ClientAssert.counted
      fail!(msg) unless cond
    end

    def check_equal(expected, actual, what = "value")
      ClientAssert.counted
      eq = if expected.is_a?(Numo::NArray) || actual.is_a?(Numo::NArray)
             arrays_equal?(expected, actual)
           else
             expected == actual
           end
      fail!("#{what}: expected #{expected.inspect}, got #{actual.inspect}") unless eq
    end

    # Runs the block and checks it raises cls (StandardError by default:
    # pytest.raises(Exception)). Returns the exception.
    def check_raises(cls = StandardError, what = "block")
      ClientAssert.counted
      begin
        yield
      rescue cls => e
        return e
      rescue Exception => e # rubocop:disable Lint/RescueException
        fail!("#{what}: expected #{cls}, got #{e.class}: #{e.message}")
      end
      fail!("#{what}: expected #{cls} to be raised")
    end

    # Flat Ruby Array of the values of a Numo array, Array or scalar, and its shape
    def flat(v)
      case v
      when Numo::Bit then [v.to_a.flatten.map { |x| x == 1 }, v.shape]
      when Numo::NArray then [v.to_a.flatten, v.shape]
      when Array then [v.flatten, nil]
      else [[v], nil]
      end
    end

    def arrays_equal?(a, b)
      fa, sa = flat(a)
      fb, sb = flat(b)
      return false if sa && sb && sa != sb
      return false unless fa.size == fb.size

      fa.zip(fb).all? { |x, y| x == y }
    end

    # numpy.testing.assert_array_equal
    def check_array_equal(actual, expected, what = "array")
      ClientAssert.counted
      fa, sa = flat(actual)
      fb, sb = flat(expected)
      fail!("#{what}: shape #{sa.inspect} != #{sb.inspect}") if sa && sb && sa != sb
      fail!("#{what}: size #{fa.size} != #{fb.size}") unless fa.size == fb.size
      fa.each_with_index do |x, i|
        y = fb[i]
        y = (y == 1) if (x == true || x == false) && y.is_a?(Integer)
        fail!("#{what}: element #{i}: #{x.inspect} != #{y.inspect}") unless x == y
      end
      true
    end

    # numpy.testing.assert_allclose (rtol 1e-7, atol 0)
    def check_close(actual, expected, what = "value", rtol: 1e-7, atol: 0.0)
      ClientAssert.counted
      fa, sa = flat(actual)
      fb, sb = flat(expected)
      fail!("#{what}: shape #{sa.inspect} != #{sb.inspect}") if sa && sb && sa != sb
      fail!("#{what}: size #{fa.size} != #{fb.size} (#{actual.inspect})") unless fa.size == fb.size
      fa.each_with_index do |x, i|
        y = fb[i]
        x = x ? 1 : 0 if x == true || x == false
        y = y ? 1 : 0 if y == true || y == false
        next if x == y
        next if (x - y).abs <= atol + (rtol * y.abs)
        next if x.is_a?(Float) && y.is_a?(Float) && x.nan? && y.nan?

        fail!("#{what}: element #{i}: #{x.inspect} not close to #{y.inspect}")
      end
      true
    end
  end
end
