# frozen_string_literal: true

require "robotraconteur"

# Port of the Python test service com.robotraconteur.testing.TestService5
# (test/python/RobotRaconteurTest/ServiceTest3.py of the core): an object
# served asynchronously. Handlers are called from the thread pool:
# handler.(value, err) for values, handler.(err) for void members.
module RRTest
  module ServiceTest3
    TS5 = "com.robotraconteur.testing.TestService5"

    class AsyncTestRoot
      def rr_service_object_init(_ctx, _service_path)
        @node = RobotRaconteur::RRN
      end

      def post(&block)
        @node.post_to_thread_pool(&block)
      end

      def async_get_d1(handler)
        post { handler.call(8.5515, nil) }
      end

      def async_set_d1(value, handler)
        if value != 3.0819
          post { handler.call(RobotRaconteur::InvalidArgumentException.new("")) }
          return
        end
        post { handler.call(nil) }
      end

      def async_get_err(handler)
        post { handler.call(nil, RobotRaconteur::InvalidArgumentException.new("Test message 1")) }
      end

      def async_set_err(_val, handler)
        post { handler.call(RobotRaconteur::InvalidOperationException.new("")) }
      end

      def async_f1(handler)
        post { handler.call(nil) }
      end

      def async_f2(a, handler)
        if a != 247
          post { handler.call(RobotRaconteur::InvalidArgumentException.new("")) }
          return
        end
        post { handler.call(nil) }
      end

      def async_f3(a, b, handler)
        res = (a + b).to_i
        post { handler.call(res, nil) }
      end

      def async_err_func(handler)
        post { handler.call(RobotRaconteur::InvalidOperationException.new("")) }
      end

      def async_err_func2(handler)
        asynctestexp = RobotRaconteur.remote_exception_class("#{TS5}.asynctestexp")
        post { handler.call(nil, asynctestexp.new("")) }
      end
    end
  end
end
