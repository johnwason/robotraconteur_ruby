# frozen_string_literal: true

require_relative "../test_helper"
require "stringio"
require_relative "../../examples/reynard_the_robot/reynard_sim"
require_relative "../../examples/reynard_the_robot/reynard_client"

# Runs the Reynard the Robot example client against the example service
class TestReynardExample < Minitest::Test
  PORT = 22_361
  F = RobotRaconteur::NodeSetupFlags

  def self.start
    return if @started

    @setup = RobotRaconteur::ServerNodeSetup.new(
      "experimental.reynard_the_robot", PORT,
      flags: F::ENABLE_TCP_TRANSPORT | F::TCP_TRANSPORT_START_SERVER | F::TCP_TRANSPORT_LISTEN_LOCALHOST
    )
    RobotRaconteur::RRN.register_service_type_from_file(
      File.expand_path("../../examples/reynard_the_robot/experimental.reynard_the_robot.robdef", __dir__)
    )
    @robot = ReynardSim.new
    RobotRaconteur::RRN.register_service("reynard", "experimental.reynard_the_robot.Reynard", @robot)
    @started = true
    Minitest.after_run do
      @robot.close
      @setup.close
    end
  end

  class << self
    attr_reader :robot
  end

  def setup
    self.class.start
  end

  def test_client
    out = StringIO.new
    ReynardClient.run("rr+tcp://localhost:#{PORT}?service=reynard", out)
    lines = out.string.lines.map(&:chomp)
    assert_equal "[0.0, 0.0]", lines[0]
    assert_equal "[0.0, 0.0, 0.0]", lines[1]
    assert_equal "[1.0, 0.0, 0.0]", lines[2]
    assert_match(/\Aexpected error: .*between 0 and 1/, lines[3])
    assert_equal "Hello, World From Ruby!", lines[4]

    pos = self.class.robot.robot_position.to_a
    assert_in_delta 0.1 + 0.5, pos[0], 0.1
    assert_in_delta(-0.2 - 0.2, pos[1], 0.1)
    arm = self.class.robot.getf_arm_position.to_a
    assert_in_delta ReynardClient.deg(100 + 15), arm[0], 0.05
    assert_in_delta ReynardClient.deg(-30 - 45), arm[1], 0.05
    assert_in_delta ReynardClient.deg(-70 - 22.5), arm[2], 0.05
    assert_equal [0.929, 0.49, 0.192], self.class.robot.color.to_a
  end

  def test_state_wire
    c = RobotRaconteur::RRN.connect_service("rr+tcp://localhost:#{PORT}?service=reynard")
    w = c.state.connect
    assert w.wait_in_value_valid(2)
    t0 = w.in_value.time
    sleep 0.1
    assert_operator w.in_value.time, :>, t0
    assert_raises(RobotRaconteur::InvalidArgumentException) { c.drive_robot(1, 0, -1, true) }
    w.close
  ensure
    RobotRaconteur::RRN.disconnect_service(c) if c
  end
end
