# frozen_string_literal: true

require "minitest/autorun"
require "robotraconteur"
require "timeout"

module RRTestHelper
  # Registers robdef text with the node once per process
  def self.register(defs_text)
    @registered ||= {}
    key = defs_text.hash
    return if @registered[key]

    defs = RobotRaconteur::Native::Vectorptr_servicedefinition.new
    Array(defs_text).each do |t|
      d = RobotRaconteur::Native::ServiceDefinition.new
      d.FromString(t)
      defs << d
    end
    RobotRaconteur::Native.rrrb_register_service_types(RobotRaconteur::Native::RobotRaconteurNode._get_s, defs)
    RobotRaconteur.node_type_context.clear
    @registered[key] = true
  end
end
