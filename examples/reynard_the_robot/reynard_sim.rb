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
    @last = @start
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
    st, = step
    broadcaster.out_value = st # so clients can peek before the first update
    @mutex.synchronize { @state = broadcaster }
  end

  # -- members

  def teleport(x, y)
    finite!(x, y)
    @mutex.synchronize do
      advance(now)
      @robot_pos = [x, y]
    end
    nil
  end

  def setf_arm_position(q1, q2, q3)
    finite!(q1, q2, q3)
    @mutex.synchronize do
      advance(now)
      @arm_pos = [q1, q2, q3]
      @arm_vel = [0.0, 0.0, 0.0]
    end
    nil
  end

  def getf_arm_position
    @mutex.synchronize do
      advance(now)
      Numo::DFloat.cast(@arm_pos)
    end
  end

  def robot_position
    @mutex.synchronize do
      advance(now)
      Numo::DFloat.cast(@robot_pos)
    end
  end

  def drive_robot(vel_x, vel_y, timeout, wait)
    finite!(vel_x, vel_y, timeout)
    raise InvalidArgument, "wait requires a timeout" if wait && timeout <= 0

    end_t = @mutex.synchronize do
      advance(now)
      @robot_vel = [vel_x, vel_y]
      @robot_end = motion_end(timeout)
    end
    sleep_until(end_t) if wait
    nil
  end

  def drive_arm(q1, q2, q3, timeout, wait)
    finite!(q1, q2, q3, timeout)
    raise InvalidArgument, "wait requires a timeout" if wait && timeout <= 0

    end_t = @mutex.synchronize do
      advance(now)
      @arm_vel = [q1, q2, q3]
      @arm_end = motion_end(timeout)
    end
    sleep_until(end_t) if wait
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

  def sleep_until(t)
    while (left = t - now).positive?
      sleep left
    end
  end

  def run
    while @running
      sleep UPDATE_PERIOD
      st, b = step
      begin
        b.out_value = st if b
      rescue StandardError => e
        warn "Reynard state update failed: #{e.message}"
      end
    end
  end

  # Moves the simulation from @last to t; a motion stops exactly at its end
  # time, however late this runs. Called with @mutex held, before every read
  # and every change, so commands and getters see the state at the current time.
  def advance(t)
    dt = t - @last
    return unless dt.positive?

    @robot_pos = move(@robot_pos, @robot_vel, dt, @robot_end, t)
    if @robot_end && t >= @robot_end
      @robot_vel = [0.0, 0.0]
      @robot_end = nil
    end
    @arm_pos = move(@arm_pos, @arm_vel, dt, @arm_end, t)
    if @arm_end && t >= @arm_end
      @arm_vel = [0.0, 0.0, 0.0]
      @arm_end = nil
    end
    @last = t
  end

  def move(pos, vel, dt, finish, t)
    dt -= t - finish if finish && t > finish
    dt = 0.0 if dt.negative?
    pos.zip(vel).map { |p, v| p + (v * dt) }
  end

  def step
    @mutex.synchronize do
      t = now
      advance(t)
      st = RobotRaconteur::RRN.new_structure("experimental.reynard_the_robot.ReynardState",
                                             time: t - @start, robot_position: @robot_pos.dup,
                                             arm_position: @arm_pos.dup, robot_velocity: @robot_vel.dup,
                                             arm_velocity: @arm_vel.dup)
      [st, @state]
    end
  end
end
