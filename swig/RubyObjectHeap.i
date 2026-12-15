// RubyObjectHeap.i - keeps the Ruby objects that C++ refers to by id
// (directors) alive.
//
// The core releases a director by calling
// RRNativeObjectHeapSupport::DeleteObject(id) from any thread, and also from
// destructors that run while Ruby frees objects (GC sweep, VM teardown).
// Ruby code must not run there, so the heap is a C++ map of VALUEs, marked
// through a GC-registered anchor object, and deleting only erases the entry.

%{
namespace rrrb
{
class RubyObjectHeap : public RobotRaconteur::RRNativeObjectHeapSupport
{
  public:
    static RubyObjectHeap& instance()
    {
        static RubyObjectHeap* heap = new RubyObjectHeap(); // never destroyed
        return *heap;
    }

    // Holding the GVL
    int32_t add(VALUE obj)
    {
        std::lock_guard<std::mutex> lock(mutex_);
        do
        {
            next_id_ = (next_id_ % 0x7ffffffe) + 1;
        } while (objects_.count(next_id_));
        objects_[next_id_] = obj;
        return next_id_;
    }

    // Any thread, GVL or not, also during GC
    virtual void DeleteObject_i(int32_t id)
    {
        std::lock_guard<std::mutex> lock(mutex_);
        objects_.erase(id);
    }

    VALUE get(int32_t id)
    {
        std::lock_guard<std::mutex> lock(mutex_);
        std::unordered_map<int32_t, VALUE>::iterator e = objects_.find(id);
        return e == objects_.end() ? Qnil : e->second;
    }

    size_t count()
    {
        std::lock_guard<std::mutex> lock(mutex_);
        return objects_.size();
    }

    static void mark(void* p)
    {
        RubyObjectHeap* h = static_cast<RubyObjectHeap*>(p);
        std::lock_guard<std::mutex> lock(h->mutex_);
        for (std::unordered_map<int32_t, VALUE>::iterator e = h->objects_.begin(); e != h->objects_.end(); ++e)
            rb_gc_mark(e->second);
    }

    void install()
    {
        static const rb_data_type_t type = {
            "RobotRaconteur::ObjectHeapAnchor", {&RubyObjectHeap::mark, NULL, NULL}, NULL, NULL, 0};
        anchor_ = TypedData_Wrap_Struct(rb_cObject, &type, this);
        rb_gc_register_address(&anchor_);
        RobotRaconteur::RRNativeObjectHeapSupport::Set_Support(this);
    }

  private:
    RubyObjectHeap() : next_id_(0), anchor_(Qnil) {}
    std::mutex mutex_;
    std::unordered_map<int32_t, VALUE> objects_;
    int32_t next_id_;
    VALUE anchor_;
};
} // namespace rrrb
%}

%init %{
  rrrb::RubyObjectHeap::instance().install();
%}

%inline %{
// Stores obj in the object heap; returns its id (never 0)
int32_t rrrb_heap_add(VALUE obj) { return rrrb::RubyObjectHeap::instance().add(obj); }
void rrrb_heap_delete(int32_t id) { rrrb::RubyObjectHeap::instance().DeleteObject_i(id); }
VALUE rrrb_heap_get(int32_t id) { return rrrb::RubyObjectHeap::instance().get(id); }
size_t rrrb_heap_count() { return rrrb::RubyObjectHeap::instance().count(); }
// Stops releasing objects (at shutdown)
void rrrb_heap_detach() { RobotRaconteur::RRNativeObjectHeapSupport::Set_Support(NULL); }
%}
