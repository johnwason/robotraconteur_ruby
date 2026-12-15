# frozen_string_literal: true

require "robotraconteur/robotraconteur_native"

module RobotRaconteur
  # Keeps Ruby objects that C++ refers to (directors) alive. C++ holds an
  # integer id; when the core releases the director it calls
  # RRNativeObjectHeapSupport::DeleteObject(id) and the object can be
  # collected (the C#, Java and Go bindings work the same way).
  class ObjectHeap < Native::RRNativeObjectHeapSupport
    def initialize
      super()
      @objects = {}
      @next_id = 0
      @mutex = Mutex.new
    end

    # Stores obj and returns its id (never 0, which means "no object").
    def add(obj)
      @mutex.synchronize do
        loop do
          @next_id = (@next_id % 0x7ffffffe) + 1
          break unless @objects.key?(@next_id)
        end
        @objects[@next_id] = obj
        @next_id
      end
    end

    def delete(id)
      @mutex.synchronize { @objects.delete(id) }
    end

    # Called by C++ (RRNativeObjectHeapSupport::DeleteObject)
    def DeleteObject_i(id) # rubocop:disable Naming/MethodName
      delete(id)
      nil
    end

    def count
      @mutex.synchronize { @objects.size }
    end
  end

  OBJECT_HEAP = ObjectHeap.new
  Native::RRNativeObjectHeapSupport.Set_Support(OBJECT_HEAP)

  # Number of Ruby objects currently referenced by native code (directors).
  # Useful for leak tests.
  def self.native_object_count
    OBJECT_HEAP.count
  end

  # Stores a director in the object heap and returns [director, id] as the
  # wrapped functions taking (Director*, int32_t id) expect.
  def self.heap_add(director)
    [director, OBJECT_HEAP.add(director)]
  end

  # Ruby threads that run callbacks coming from Robot Raconteur's own threads.
  Native.rrrb_dispatcher_start(2)

  @shutdown_done = false
  # Shuts down the node (releasing all native callbacks) and stops the
  # callback threads. Runs automatically at exit.
  def self.shutdown_native
    return if @shutdown_done

    @shutdown_done = true
    begin
      Native::RobotRaconteurNode._get_s.Shutdown
    rescue StandardError
      nil
    end
    Native.rrrb_dispatcher_stop
  end

  at_exit { RobotRaconteur.shutdown_native }
end
