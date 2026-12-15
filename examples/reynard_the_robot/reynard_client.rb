# frozen_string_literal: true

# Reynard the Robot client:
#   ruby reynard_client.rb [url]     (default rr+tcp://localhost:29200?service=reynard)
require "robotraconteur"

module ReynardClient
  RR = RobotRaconteur

  def self.deg(d) = d * Math::PI / 180

  # Drives the robot through a short demo, printing to out
  def self.run(url, out = $stdout)
    c = RR::RRN.connect_service(url)
    begin
      c.new_message.connect { |msg| out.puts msg }

      state, = c.state.peek_in_value
      out.puts state.robot_position.to_a.inspect
      out.puts state.arm_position.to_a.inspect

      c.teleport(0.1, -0.2)
      c.drive_robot(0.5, -0.2, -1, false)
      sleep 1
      c.drive_robot(0, 0, -1, false)

      c.setf_arm_position(deg(100), deg(-30), deg(-70))
      c.drive_arm(deg(10), deg(-30), deg(-15), 1.5, true)

      c.color = [1.0, 0.0, 0.0]
      out.puts c.color.to_a.inspect
      sleep 1
      c.color = [0.929, 0.49, 0.192]

      begin
        c.color = [2.0, 0.0, 0.0]
      rescue RR::RobotRaconteurException => e
        out.puts "expected error: #{e.message}"
      end

      c.say("Hello, World From Ruby!")
      sleep 0.1
    ensure
      RR::RRN.disconnect_service(c)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  url = ARGV[0] || "rr+tcp://localhost:29200?service=reynard"
  RobotRaconteur::ClientNodeSetup.new do
    ReynardClient.run(url)
  end
end
