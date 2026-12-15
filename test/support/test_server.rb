# frozen_string_literal: true

require "robotraconteur"
require_relative "test_vectors"
require_relative "services/service_test"
require_relative "services/service_test2"
require_relative "services/service_test3"

# Registration of the Ruby test services, as TestServerNodeConfig of the
# Python and C++ tests (service_test_util.py, service_test_utils.cpp).
module RRTest
  TEST_SERVICE_TYPES = %w[TestService2 TestService1 TestService3 TestService4 TestService5]
                       .map { |s| "com.robotraconteur.testing.#{s}" }.freeze

  # Password file of RobotRaconteurTestService_auth
  TEST_AUTH_DATA = "testuser1 0b91dec4fe98266a03b136b59219d0d6 objectlock\n" \
                   "testuser2 841c4221c2e7e0cefbc0392a35222512 objectlock\n" \
                   "testsuperuser 503ed776c50169f681ad7bbc14198b68 objectlock,objectlockoverride"

  # Registers the test robdefs (com.robotraconteur.testing.TestService1..5)
  # with node, unless already registered
  def self.register_test_service_types(node = RobotRaconteur::RRN)
    missing = TEST_SERVICE_TYPES.reject { |t| node.service_type_registered?(t) }
    node.register_service_types_from_files(missing, [ROBDEF_DIR]) unless missing.empty?
  end

  # Registers the test services on node: RobotRaconteurTestService,
  # RobotRaconteurTestService_auth, RobotRaconteurTestService2 (with the
  # nolock_test object locked by user "server") and
  # RobotRaconteurTestService3. tcp_transport (or nil) is used by
  # testroot.func3. Returns the service objects by service name.
  def self.register_test_services(tcp_transport = nil, node: RobotRaconteur::RRN)
    register_test_service_types(node)

    t2 = ServiceTest1::TestRoot.new(tcp_transport)
    t2_c = node.register_service("RobotRaconteurTestService", "com.robotraconteur.testing.TestService1.testroot", t2)
    t2_c.attributes = {
      "test" => RobotRaconteur::VarValue.new("This is a test attribute", "string"),
      "test2" => RobotRaconteur::VarValue.new(42, "int32")
    }

    t3 = ServiceTest1::TestRoot.new(tcp_transport)
    p = RobotRaconteur::PasswordFileUserAuthenticator.new(TEST_AUTH_DATA)
    policies = { "requirevaliduser" => "true", "allowobjectlock" => "true" }
    s = RobotRaconteur::ServiceSecurityPolicy.new(p, policies)
    node.register_service("RobotRaconteurTestService_auth", "com.robotraconteur.testing.TestService1.testroot", t3, s)

    t4 = ServiceTest2::TestRoot3.new
    c = node.register_service("RobotRaconteurTestService2", "com.robotraconteur.testing.TestService3.testroot3", t4)
    c.request_object_lock("RobotRaconteurTestService2.nolock_test", "server")

    t5 = ServiceTest3::AsyncTestRoot.new
    node.register_service("RobotRaconteurTestService3", "com.robotraconteur.testing.TestService5.asynctestroot", t5)

    {
      "RobotRaconteurTestService" => t2,
      "RobotRaconteurTestService_auth" => t3,
      "RobotRaconteurTestService2" => t4,
      "RobotRaconteurTestService3" => t5
    }
  end
end
