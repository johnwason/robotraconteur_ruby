# frozen_string_literal: true

require "robotraconteur/robotraconteur_native"

module RobotRaconteur
  # Keeps Ruby objects that C++ refers to by id (directors) alive. C++ holds
  # the id; when the core releases the director it calls
  # RRNativeObjectHeapSupport::DeleteObject(id) and the object can be
  # collected (the C#, Java and Go bindings work the same way). The heap is
  # kept in C++ (RubyObjectHeap.i), so releasing never runs Ruby code.
  module ObjectHeap
    module_function

    # Stores obj and returns its id (never 0, which means "no object").
    def add(obj)
      Native.rrrb_heap_add(obj)
    end

    def delete(id)
      Native.rrrb_heap_delete(id)
    end

    def [](id)
      Native.rrrb_heap_get(id)
    end

    def count
      Native.rrrb_heap_count
    end
  end

  OBJECT_HEAP = ObjectHeap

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

  # at_exit handlers run in reverse order, so this one can run before
  # minitest/autorun's, which runs the tests: then shut down after them.
  # ($! is nil when no other exit handler has called exit yet.)
  at_exit do
    if $!.nil? && defined?(Minitest) && Minitest.class_variable_defined?(:@@installed_at_exit) &&
       Minitest.class_variable_get(:@@installed_at_exit)
      Minitest.after_run { RobotRaconteur.shutdown_native }
    else
      RobotRaconteur.shutdown_native
    end
  end
end
