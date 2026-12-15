// RubyThreadPool.i - the node's thread pool runs on Ruby threads.
//
// Upcalls from a pool thread then run on that same thread (taking the GVL
// back with rb_thread_call_with_gvl) instead of being handed to a dispatcher
// thread. This keeps the core's thread-specific request context
// (ServerEndpoint::GetCurrentEndpoint, ServerContext::GetCurrentServerContext,
// the current authenticated user) valid in Ruby service code, and avoids a
// thread switch per upcall.

%{
namespace rrrb
{
class RubyThreadPool : public RobotRaconteur::ThreadPool
{
  public:
    RubyThreadPool(const boost::shared_ptr<RobotRaconteur::RobotRaconteurNode>& node)
        : RobotRaconteur::ThreadPool(node), running_(0)
    {}

    virtual void Shutdown()
    {
        {
            boost::mutex::scoped_lock lock(queue_mutex);
            {
                boost::mutex::scoped_lock lock2(keepgoing_lock);
                keepgoing = false;
            }
            _work.reset();
        }
        _io_context.stop();

        // A pool thread can shut the node down from a callback: it does not
        // wait for itself.
        int self = in_pool_thread() ? 1 : 0;
        auto wait = [this, self]() {
            std::unique_lock<std::mutex> lock(mutex_);
            cv_.wait(lock, [this, self]() { return running_ <= self; });
        };
        if (ruby_native_thread_p() && gvl_released_depth() == 0)
            without_gvl(wait);
        else
            wait();

        boost::mutex::scoped_lock lock(queue_mutex);
        threads.clear();
    }

  protected:
    struct Start
    {
        boost::shared_ptr<RubyThreadPool> pool;
    };

    static bool& in_pool_thread()
    {
        static thread_local bool v = false;
        return v;
    }

    static void* run_nogvl(void* p)
    {
        RubyThreadPool* pool = static_cast<RubyThreadPool*>(p);
        in_pool_thread() = true;
        try
        {
            pool->thread_function();
        }
        catch (...)
        {}
        in_pool_thread() = false;
        return NULL;
    }

    static VALUE thread_main(void* p)
    {
        Start* s = static_cast<Start*>(p);
        boost::shared_ptr<RubyThreadPool> pool = s->pool;
        delete s;
        int& depth = gvl_released_depth();
        depth++;
        rb_thread_call_without_gvl(&RubyThreadPool::run_nogvl, pool.get(), NULL, NULL);
        depth--;
        {
            std::lock_guard<std::mutex> lock(pool->mutex_);
            pool->running_--;
        }
        pool->cv_.notify_all();
        return Qnil;
    }

    virtual void start_new_thread()
    {
        boost::shared_ptr<RubyThreadPool> self = boost::dynamic_pointer_cast<RubyThreadPool>(shared_from_this());
        {
            std::lock_guard<std::mutex> lock(mutex_);
            running_++;
        }
        std::function<void()> body = [self]() {
            Start* s = new Start();
            s->pool = self;
            VALUE th = rb_thread_create(&RubyThreadPool::thread_main, s);
            rb_funcall(th, rb_intern("name="), 1, rb_str_new_cstr("rr-pool"));
            rb_funcall(th, rb_intern("report_on_exception="), 1, Qfalse);
        };
        try
        {
            run_with_gvl(body);
        }
        catch (...)
        {
            {
                std::lock_guard<std::mutex> lock(mutex_);
                running_--;
            }
            cv_.notify_all();
            throw;
        }
    }

    std::mutex mutex_;
    std::condition_variable cv_;
    int running_;
};

class RubyThreadPoolFactory : public RobotRaconteur::ThreadPoolFactory
{
  public:
    virtual boost::shared_ptr<RobotRaconteur::ThreadPool> NewThreadPool(
        const boost::shared_ptr<RobotRaconteur::RobotRaconteurNode>& node)
    {
        return boost::make_shared<RubyThreadPool>(node);
    }
};
} // namespace rrrb
%}

%init %{
  try
  {
    RobotRaconteur::RobotRaconteurNode::s()->SetThreadPoolFactory(boost::make_shared<rrrb::RubyThreadPoolFactory>());
  }
  catch (std::exception& e)
  {
    rb_raise(rb_eRuntimeError, "Robot Raconteur thread pool setup failed: %s", e.what());
  }
%}
