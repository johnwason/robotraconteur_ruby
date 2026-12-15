// rrrb_support.h - native support code for the Robot Raconteur Ruby bindings.
//
// Ruby's global VM lock (GVL) rules:
//   * Ruby objects may only be touched by a Ruby thread holding the GVL.
//   * Long or blocking C++ calls must release the GVL so other Ruby threads
//     run (RR_RELEASE_GIL() in the shared SWIG files -> rrrb::without_gvl).
//   * C++ exceptions must never unwind through Ruby frames, and Ruby
//     exceptions (longjmp) must never unwind through C++ frames.
//
// Calls from Ruby into C++ (wrapped functions): the C++ call runs inside a
// try block; a caught exception is stored in a CallError and raised as a Ruby
// exception only after all C++ work is done (RubyExceptionTypemaps.i).
//
// Calls from C++ into Ruby (director upcalls, swig/postprocess_ruby.py wraps
// every SwigDirector method in rrrb::call_with_gvl):
//   * Ruby thread holding the GVL: run directly.
//   * Ruby thread that released the GVL through rrrb::without_gvl: reacquire
//     with rb_thread_call_with_gvl.
//   * Any other thread (the core's thread pool, transports): hand the call to
//     a Ruby dispatcher thread and wait for it. The dispatcher keeps one idle
//     worker in reserve, so a callback that itself makes a blocking call that
//     needs another callback cannot deadlock the pool.
//   Ruby exceptions raised by the upcall are caught with rb_protect and
//   rethrown on the calling thread as RobotRaconteur exceptions.
#pragma once

#include <ruby.h>
#include <ruby/thread.h>

#include <RobotRaconteur.h>

#include <boost/optional.hpp>
#include <condition_variable>
#include <deque>
#include <exception>
#include <functional>
#include <mutex>
#include <unordered_map>
#include <string>

namespace rrrb
{

// ---------------------------------------------------------------------------
// Errors captured from C++ calls

struct CallError
{
    bool pending;
    RobotRaconteur::HandlerErrorInfo info;
    CallError() : pending(false) {}
    void set(const RobotRaconteur::HandlerErrorInfo& i)
    {
        info = i;
        pending = true;
    }
    void set(uint32_t code, const std::string& name, const std::string& message)
    {
        set(RobotRaconteur::HandlerErrorInfo(code, name, message));
    }
};

#define RRRB_CATCH_INTO(err)                                                                                           \
    catch (RobotRaconteur::RobotRaconteurException & rrrb_e)                                                           \
    {                                                                                                                  \
        (err).set(RobotRaconteur::HandlerErrorInfo(rrrb_e));                                                           \
    }                                                                                                                  \
    catch (std::exception & rrrb_e)                                                                                    \
    {                                                                                                                  \
        (err).set(RobotRaconteur::MessageErrorType_UnknownError, "std::exception", rrrb_e.what());                    \
    }                                                                                                                  \
    catch (...)                                                                                                        \
    {                                                                                                                  \
        (err).set(RobotRaconteur::MessageErrorType_UnknownError, "unknown", "Unknown C++ exception");                 \
    }

// Throws the RobotRaconteurException described by info (C++ side).
inline void throw_error_info(const RobotRaconteur::HandlerErrorInfo& info)
{
    RR_INTRUSIVE_PTR<RobotRaconteur::MessageEntry> m = RobotRaconteur::CreateMessageEntry();
    info.ToMessageEntry(m);
    RobotRaconteur::RobotRaconteurExceptionUtil::ThrowMessageEntryException(m);
}

// Defined in RubyExceptionTypemaps.i (they need the SWIG type table). Both
// need the GVL and never raise.
// Builds the Ruby exception object for info (raise it with rb_exc_raise once
// no C++ objects with destructors are live in the calling frame).
VALUE error_info_to_ruby(const RobotRaconteur::HandlerErrorInfo& info);
// Converts the Ruby exception exc to a HandlerErrorInfo.
RobotRaconteur::HandlerErrorInfo ruby_exception_to_error_info(VALUE exc);

// ---------------------------------------------------------------------------
// GVL state of the current thread

// Depth of rrrb::without_gvl regions on this thread. A Ruby thread with
// depth 0 holds the GVL whenever it runs native code of this extension.
inline int& gvl_released_depth()
{
    static thread_local int depth = 0;
    return depth;
}

template <typename F>
void* without_gvl_tramp(void* p)
{
    (*static_cast<F*>(p))();
    return NULL;
}

// Runs f (which must not touch Ruby objects or throw) with the GVL released.
// Not interruptible: Robot Raconteur calls are bounded by their timeouts.
template <typename F>
void without_gvl(F& f)
{
    int& depth = gvl_released_depth();
    depth++;
    rb_thread_call_without_gvl(&without_gvl_tramp<F>, &f, NULL, NULL);
    depth--;
}

// ---------------------------------------------------------------------------
// Upcalls (C++ -> Ruby)

// One upcall: body runs holding the GVL under rb_protect.
struct Upcall
{
    std::function<void()>* body;
    std::exception_ptr cxx_error; // C++ exception thrown by body
    CallError ruby_error;         // Ruby exception raised by body
    bool done;
    Upcall(std::function<void()>* b) : body(b), done(false) {}
};

VALUE upcall_protected(VALUE arg);
// Runs u.body; the GVL must be held by the calling Ruby thread.
void run_upcall_holding_gvl(Upcall& u);

class Dispatcher
{
  public:
    static Dispatcher& instance();
    // Foreign thread: queue u and block until a worker has run it.
    void post_and_wait(Upcall& u);
    // Ruby: start the minimum number of workers (holds the GVL).
    void start(int min_workers);
    // Ruby: stop all workers; later foreign upcalls fail.
    void stop();
    int worker_count();
    int queued_count();

  private:
    Dispatcher() : idle_(0), workers_(0), min_workers_(2), stopping_(false), stopped_(true) {}
    static VALUE worker_main(void* arg);
    static void* wait_job_nogvl(void* arg);
    static void wait_job_ubf(void* arg);
    void spawn_worker_holding_gvl();

    std::mutex mutex_;
    std::condition_variable cv_;
    std::condition_variable done_cv_;
    std::deque<Upcall*> queue_;
    int idle_;
    int workers_;
    int min_workers_;
    bool stopping_;
    bool stopped_;
};

void* call_with_gvl_tramp(void* arg);

// Runs body holding the GVL, from any thread. C++ exceptions thrown by body
// are rethrown here; Ruby exceptions become RobotRaconteur exceptions.
inline void run_with_gvl(std::function<void()>& body)
{
    Upcall u(&body);
    if (!ruby_native_thread_p())
    {
        Dispatcher::instance().post_and_wait(u);
    }
    else if (gvl_released_depth() > 0)
    {
        rb_thread_call_with_gvl(&call_with_gvl_tramp, &u);
    }
    else
    {
        run_upcall_holding_gvl(u);
    }
    if (u.cxx_error)
        std::rethrow_exception(u.cxx_error);
    if (u.ruby_error.pending)
        throw_error_info(u.ruby_error.info);
}

template <typename R>
struct CallWithGvl
{
    template <typename F>
    static R call(F f)
    {
        boost::optional<R> result;
        std::function<void()> body = [&]() { result = f(); };
        run_with_gvl(body);
        return *result;
    }
};

template <>
struct CallWithGvl<void>
{
    template <typename F>
    static void call(F f)
    {
        std::function<void()> body = [&]() { f(); };
        run_with_gvl(body);
    }
};

} // namespace rrrb

// swig/postprocess_ruby.py rewrites each director method as
//   RET SwigDirector_X::m(ARGS) { return rrrb::CallWithGvl<RET>::call([&]() -> RET { BODY }); }
