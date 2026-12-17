# frozen_string_literal: true

# Robot Raconteur for Ruby.
#
#   require "robotraconteur"
#   RRN = RobotRaconteur::RobotRaconteurNode.s
#
# See README.md for the API.

require "numo/narray"

require "robotraconteur/version"
require "robotraconteur/native"
require "robotraconteur/errors"
require "robotraconteur/types"
require "robotraconteur/pack"
require "robotraconteur/values"
require "robotraconteur/events"
require "robotraconteur/client"
require "robotraconteur/pipes_wires"
require "robotraconteur/generators"
require "robotraconteur/memory"
require "robotraconteur/service"
require "robotraconteur/node"
require "robotraconteur/node_setup"
require "robotraconteur/json_codec"
require "robotraconteur/discovery"
require "robotraconteur/subscriptions"
require "robotraconteur/security"
require "robotraconteur/timers"
require "robotraconteur/logging"

module RobotRaconteur
  @node_type_context_mutex = Mutex.new

  # TypeContext of the node's own registered service types
  def self.node_type_context
    @node_type_context_mutex.synchronize do
      @node_type_context ||= TypeContext.new(Native::RobotRaconteurNode._get_s)
    end
  end
end

module RobotRaconteur
  # The node singleton (RobotRaconteurNode.s)
  RRN = RobotRaconteurNode.s
end
