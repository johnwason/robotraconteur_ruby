# frozen_string_literal: true

require "robotraconteur"

# A simulated Reynard the Robot: a robot that drives on a plane and has a
# three-joint arm. A plain Ruby object serving experimental.reynard_the_robot.Reynard.
class ReynardSim
  UPDATE_PERIOD = 0.02
  InvalidArgument = RobotRaconteur::InvalidArgumentException

  attr_reader :new_message

  def initialize
    @mutex = Mutex.new
    @start = now
    @robot_pos = [0.0, 0.0]
    @robot_vel = [0.0, 0.0]
    @robot_end = nil
    @arm_pos = [0.0, 0.0, 0.0]
    @arm_vel = [0.0, 0.0, 0.0]
    @arm_end = nil
    @color = [0.929, 0.49, 0.192]
    @running = true
    @thread = Thread.new { run }
  end

  def close
    @running = false
    @thread.join
  end

  # -- injected by the service skel when registered

  # event new_message
  attr_writer :new_message

  # wire state [readonly]: the skel passes a WireBroadcaster
  def state=(broadcaster)
    st, = step(now, 0)
    broadcaster.out_value = st # so clients can peek before the first update
    @mutex.synchronize { @state = broadcaster }
  end

  # -- members

  def teleport(x, y)
    finite!(x, y)
    @mutex.synchronize { @robot_pos = [x, y] }
    nil
  end

  def setf_arm_position(q1, q2, q3)
    finite!(q1, q2, q3)
    @mutex.synchronize do
      @arm_pos = [q1, q2, q3]
      @arm_vel = [0.0, 0.0, 0.0]
    end
    nil
  end

  def getf_arm_position
    @mutex.synchronize { Numo::DFloat.cast(@arm_pos) }
  end

  def robot_position
    @mutex.synchronize { Numo::DFloat.cast(@robot_pos) }
  end

  def drive_robot(vel_x, vel_y, timeout, wait)
    finite!(vel_x, vel_y, timeout)
    raise InvalidArgument, "wait requires a timeout" if wait && timeout <= 0

    end_t = @mutex.synchronize do
      @robot_vel = [vel_x, vel_y]
      @robot_end = motion_end(timeout)
    end
    sleep(end_t - now + UPDATE_PERIOD) if wait
    nil
  end

  def drive_arm(q1, q2, q3, timeout, wait)
    finite!(q1, q2, q3, timeout)
    raise InvalidArgument, "wait requires a timeout" if wait && timeout <= 0

    end_t = @mutex.synchronize do
      @arm_vel = [q1, q2, q3]
      @arm_end = motion_end(timeout)
    end
    sleep(end_t - now + UPDATE_PERIOD) if wait
    nil
  end

  def say(message)
    @new_message&.fire(message)
    nil
  end

  def color
    @mutex.synchronize { Numo::DFloat.cast(@color) }
  end

  def color=(c)
    c = c.to_a
    raise InvalidArgument, "color must have 3 elements" unless c.size == 3

    finite!(*c)
    raise InvalidArgument, "color elements must be between 0 and 1" unless c.all? { |v| v.between?(0, 1) }

    @mutex.synchronize { @color = c.map(&:to_f) }
  end

  private

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  def finite!(*v)
    raise InvalidArgument, "value must be finite" unless v.all? { |x| x.to_f.finite? }
  end

  def motion_end(timeout)
    timeout <= 0 ? nil : now + timeout
  end

  def run
    last = now
    while @running
      sleep UPDATE_PERIOD
      t = now
      st, b = step(t, t - last)
      last = t
      begin
        b.out_value = st if b
      rescue StandardError => e
        warn "Reynard state update failed: #{e.message}"
      end
    end
  end

  def step(t, dt)
    @mutex.synchronize do
      if @robot_end && t > @robot_end
        @robot_vel = [0.0, 0.0]
        @robot_end = nil
      end
      if @arm_end && t > @arm_end
        @arm_vel = [0.0, 0.0, 0.0]
        @arm_end = nil
      end
      @robot_pos = @robot_pos.zip(@robot_vel).map { |p, v| p + (v * dt) }
      @arm_pos = @arm_pos.zip(@arm_vel).map { |p, v| p + (v * dt) }
      st = RobotRaconteur::RRN.new_structure("experimental.reynard_the_robot.ReynardState",
                                             time: t - @start, robot_position: @robot_pos.dup,
                                             arm_position: @arm_pos.dup, robot_velocity: @robot_vel.dup,
                                             arm_velocity: @arm_vel.dup)
      [st, @state]
    end
  end
end
