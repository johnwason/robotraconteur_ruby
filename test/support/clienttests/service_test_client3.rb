# frozen_string_literal: true

require "robotraconteur"
require_relative "client_assert"

# Port of the core's test/python/RobotRaconteurTest/ServiceTestClient3.py:
# client tests of com.robotraconteur.testing.TestService5 (asynctestroot).
module RRTest
  class ServiceTestClient3
    include ClientAssert

    RRN = RobotRaconteur::RobotRaconteurNode.s
    RR = RobotRaconteur

    def run_full_test(url)
      connect_service(url)

      test_properties

      test_functions

      disconnect_service
    end

    def connect_service(url)
      @r = RRN.connect_service(url)
    end

    def disconnect_service
      RRN.disconnect_service(@r)
    end

    def test_properties
      _ = @r.d1
      @r.d1 = 3.0819

      begin
        _ = @r.err
      rescue RR::InvalidArgumentException => e
        check_equal("Test message 1", e.error_message, "err message")
      else
        fail!("reading err did not raise")
      end

      check_raises(RR::InvalidOperationException, "err=") { @r.err = 100 }
    end

    def test_functions
      @r.f1
      @r.f2(247)

      res = @r.f3(1, 2)
      check_equal(3, res, "f3")

      check_raises(RR::InvalidOperationException, "err_func") { @r.err_func }

      asynctestexp = RRN.get_exception_type("com.robotraconteur.testing.TestService5.asynctestexp", @r)
      begin
        @r.err_func2
      rescue asynctestexp
        nil
      else
        fail!("err_func2 did not raise")
      end
    end
  end
end
