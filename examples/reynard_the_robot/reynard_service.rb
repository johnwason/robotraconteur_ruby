# frozen_string_literal: true

# Reynard the Robot service:
#   ruby reynard_service.rb [port]     (default port 29200)
require "robotraconteur"
require_relative "reynard_sim"

RR = RobotRaconteur
port = (ARGV[0] || 29_200).to_i

RR::ServerNodeSetup.new("experimental.reynard_the_robot", port) do
  RR::RRN.register_service_type_from_file(File.join(__dir__, "experimental.reynard_the_robot.robdef"))
  robot = ReynardSim.new
  RR::RRN.register_service("reynard", "experimental.reynard_the_robot.Reynard", robot)

  puts "Reynard the Robot service started on rr+tcp://localhost:#{port}?service=reynard"
  puts "Press Ctrl-C to quit"
  begin
    sleep
  rescue Interrupt
    nil
  ensure
    robot.close
  end
end
