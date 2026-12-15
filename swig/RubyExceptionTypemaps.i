// RubyExceptionTypemaps.i
//
// C++ exceptions -> Ruby exceptions, GVL release for blocking calls, and the
// upcall dispatcher (see rrrb_support.h for the rules).
//
// Every wrapped call runs inside try/catch. A caught exception is converted to
// a Ruby exception object (RobotRaconteur._native_error_info_to_exception in
// lib/robotraconteur/errors.rb) after the C++ call finished, and raised with
// rb_exc_raise once the C++ temporaries of that block are destroyed.
//
// RR_RELEASE_GIL() / RR_KEEP_GIL() (used by the shared core SWIG files around
// blocking calls) switch between the GVL releasing and the plain wrapper.

//Allow all STL errors to fall through to the catch all handler
%typemap(throws) std::bad_exception     "throw _e;"
%typemap(throws) std::domain_error      "throw _e;"
%typemap(throws) std::exception         "throw _e;"
%typemap(throws) std::invalid_argument  "throw _e;"
%typemap(throws) std::length_error      "throw _e;"
%typemap(throws) std::logic_error       "throw _e;"
%typemap(throws) std::out_of_range      "throw _e;"
%typemap(throws) std::overflow_error    "throw _e;"
%typemap(throws) std::range_error       "throw _e;"
%typemap(throws) std::runtime_error     "throw _e;"
%typemap(throws) std::underflow_error   "throw _e;"

// Ruby exceptions raised by director methods are thrown as C++
// Swig::DirectorMethodException and converted by rrrb::upcall_protected.
%feature("director:except") {
  if ($error != Qnil) {
    throw Swig::DirectorMethodException($error);
  }
}

%{
#include "rrrb_support.h"
%}

%define RRRB_EXCEPTION_KEEP_GVL()
%exception {
  VALUE rrrb_exc = Qnil;
  {
    rrrb::CallError rrrb_err;
    try {
      $action
    }
    RRRB_CATCH_INTO(rrrb_err)
    if (rrrb_err.pending) rrrb_exc = rrrb::error_info_to_ruby(rrrb_err.info);
  }
  if (!NIL_P(rrrb_exc)) rb_exc_raise(rrrb_exc);
}
%enddef

// Releases the GVL for one method, where the shared .i files do not
%define RRRB_RELEASE_GVL_FOR(NAME)
%exception NAME {
  VALUE rrrb_exc = Qnil;
  {
    rrrb::CallError rrrb_err;
    auto rrrb_call = [&]() {
      try {
        $action
      }
      RRRB_CATCH_INTO(rrrb_err)
    };
    rrrb::without_gvl(rrrb_call);
    if (rrrb_err.pending) rrrb_exc = rrrb::error_info_to_ruby(rrrb_err.info);
  }
  if (!NIL_P(rrrb_exc)) rb_exc_raise(rrrb_exc);
}
%enddef

%define RRRB_EXCEPTION_RELEASE_GVL()
%exception {
  VALUE rrrb_exc = Qnil;
  {
    rrrb::CallError rrrb_err;
    auto rrrb_call = [&]() {
      try {
        $action
      }
      RRRB_CATCH_INTO(rrrb_err)
    };
    rrrb::without_gvl(rrrb_call);
    if (rrrb_err.pending) rrrb_exc = rrrb::error_info_to_ruby(rrrb_err.info);
  }
  if (!NIL_P(rrrb_exc)) rb_exc_raise(rrrb_exc);
}
%enddef

RRRB_EXCEPTION_KEEP_GVL()

%{
namespace rrrb
{

static VALUE rrrb_robotraconteur_module()
{
    ID id = rb_intern("RobotRaconteur");
    if (!rb_const_defined(rb_cObject, id))
        return Qnil;
    return rb_const_get(rb_cObject, id);
}

struct FuncallArgs
{
    VALUE recv;
    ID mid;
    int argc;
    VALUE argv[2];
};

static VALUE rrrb_funcall_protected(VALUE p)
{
    FuncallArgs* a = reinterpret_cast<FuncallArgs*>(p);
    return rb_funcallv(a->recv, a->mid, a->argc, a->argv);
}

// Calls RobotRaconteur.<name>(args) if defined, under rb_protect. Returns
// Qundef when the helper is missing or raised.
static VALUE rrrb_call_helper(const char* name, int argc, VALUE a0, VALUE a1)
{
    VALUE mod = rrrb_robotraconteur_module();
    if (NIL_P(mod))
        return Qundef;
    ID mid = rb_intern(name);
    if (!rb_respond_to(mod, mid))
        return Qundef;
    FuncallArgs a;
    a.recv = mod;
    a.mid = mid;
    a.argc = argc;
    a.argv[0] = a0;
    a.argv[1] = a1;
    int state = 0;
    VALUE ret = rb_protect(&rrrb_funcall_protected, reinterpret_cast<VALUE>(&a), &state);
    if (state)
    {
        rb_set_errinfo(Qnil);
        return Qundef;
    }
    return ret;
}

VALUE error_info_to_ruby(const RobotRaconteur::HandlerErrorInfo& info)
{
    VALUE info_obj = SWIG_NewPointerObj(new RobotRaconteur::HandlerErrorInfo(info),
                                        SWIGTYPE_p_RobotRaconteur__HandlerErrorInfo, SWIG_POINTER_OWN);
    VALUE exc = rrrb_call_helper("_native_error_info_to_exception", 1, info_obj, Qnil);
    if (exc != Qundef && rb_obj_is_kind_of(exc, rb_eException))
        return exc;
    std::string msg = info.errorname + ": " + info.errormessage;
    return rb_exc_new(rb_eRuntimeError, msg.data(), (long)msg.size());
}

static std::string rrrb_value_to_string(VALUE v)
{
    if (!RB_TYPE_P(v, T_STRING))
        return std::string();
    return std::string(RSTRING_PTR(v), RSTRING_LEN(v));
}

struct ToSProtected
{
    VALUE v;
};
static VALUE rrrb_inspect_protected(VALUE p)
{
    VALUE v = reinterpret_cast<ToSProtected*>(p)->v;
    VALUE cls = rb_class_name(rb_obj_class(v));
    VALUE msg = rb_funcall(v, rb_intern("message"), 0);
    return rb_ary_new_from_args(2, cls, rb_obj_as_string(msg));
}

RobotRaconteur::HandlerErrorInfo ruby_exception_to_error_info(VALUE exc)
{
    VALUE r = rrrb_call_helper("_native_exception_to_error_info", 1, exc, Qnil);
    if (r != Qundef)
    {
        void* argp = 0;
        int res = SWIG_ConvertPtr(r, &argp, SWIGTYPE_p_RobotRaconteur__HandlerErrorInfo, 0);
        if (SWIG_IsOK(res) && argp)
            return *reinterpret_cast<RobotRaconteur::HandlerErrorInfo*>(argp);
    }
    ToSProtected p;
    p.v = exc;
    int state = 0;
    VALUE a = rb_protect(&rrrb_inspect_protected, reinterpret_cast<VALUE>(&p), &state);
    if (state)
    {
        rb_set_errinfo(Qnil);
        return RobotRaconteur::HandlerErrorInfo(RobotRaconteur::MessageErrorType_UnknownError, "RubyError",
                                                "Ruby exception");
    }
    return RobotRaconteur::HandlerErrorInfo(RobotRaconteur::MessageErrorType_UnknownError,
                                            rrrb_value_to_string(rb_ary_entry(a, 0)),
                                            rrrb_value_to_string(rb_ary_entry(a, 1)));
}

// ---------------------------------------------------------------------------
// Upcalls

VALUE upcall_protected(VALUE arg)
{
    Upcall* u = reinterpret_cast<Upcall*>(arg);
    try
    {
        (*u->body)();
    }
    catch (Swig::DirectorException& e)
    {
        VALUE err = e.getError();
        if (rb_obj_is_kind_of(err, rb_eException))
            u->ruby_error.set(ruby_exception_to_error_info(err));
        else
            u->ruby_error.set(RobotRaconteur::MessageErrorType_UnknownError, "RubyError", e.getMessage());
    }
    catch (...)
    {
        u->cxx_error = std::current_exception();
    }
    return Qnil;
}

void run_upcall_holding_gvl(Upcall& u)
{
    int& depth = gvl_released_depth();
    int saved = depth;
    depth = 0;
    int state = 0;
    rb_protect(&upcall_protected, reinterpret_cast<VALUE>(&u), &state);
    if (state)
    {
        VALUE err = rb_errinfo();
        rb_set_errinfo(Qnil);
        if (rb_obj_is_kind_of(err, rb_eException))
            u.ruby_error.set(ruby_exception_to_error_info(err));
        else
            u.ruby_error.set(RobotRaconteur::MessageErrorType_UnknownError, "RubyError",
                             "Ruby non-local exit in callback");
    }
    depth = saved;
}

void* call_with_gvl_tramp(void* arg)
{
    run_upcall_holding_gvl(*reinterpret_cast<Upcall*>(arg));
    return NULL;
}

// ---------------------------------------------------------------------------
// Dispatcher

static const int RRRB_MAX_WORKERS = 256;
static const int RRRB_IDLE_EXIT_SECONDS = 30;

Dispatcher& Dispatcher::instance()
{
    // Never destroyed: foreign threads may still post during process exit.
    static Dispatcher* d = new Dispatcher();
    return *d;
}

void Dispatcher::post_and_wait(Upcall& u)
{
    std::unique_lock<std::mutex> lock(mutex_);
    if (stopped_ || stopping_)
        throw RobotRaconteur::InvalidOperationException("Ruby callback dispatcher is not running");
    queue_.push_back(&u);
    cv_.notify_one();
    done_cv_.wait(lock, [&]() { return u.done; });
}

struct WaitJobArgs
{
    Dispatcher* d;
    Upcall* job;
    bool exit;
    bool interrupted;
};

// Returns (in args) the next job, or exit=true when this worker should end.
void* Dispatcher::wait_job_nogvl(void* arg)
{
    WaitJobArgs* w = reinterpret_cast<WaitJobArgs*>(arg);
    Dispatcher* d = w->d;
    std::unique_lock<std::mutex> lock(d->mutex_);
    while (true)
    {
        if (d->stopping_ || w->interrupted)
        {
            d->idle_--;
            d->workers_--;
            w->exit = true;
            d->done_cv_.notify_all();
            return NULL;
        }
        if (!d->queue_.empty())
        {
            w->job = d->queue_.front();
            d->queue_.pop_front();
            d->idle_--;
            return NULL;
        }
        if (d->cv_.wait_for(lock, std::chrono::seconds(RRRB_IDLE_EXIT_SECONDS)) == std::cv_status::timeout &&
            d->queue_.empty() && d->workers_ > d->min_workers_ && d->idle_ > 1)
        {
            d->idle_--;
            d->workers_--;
            w->exit = true;
            return NULL;
        }
    }
}

void Dispatcher::wait_job_ubf(void* arg)
{
    WaitJobArgs* w = reinterpret_cast<WaitJobArgs*>(arg);
    std::lock_guard<std::mutex> lock(w->d->mutex_);
    w->interrupted = true;
    w->d->cv_.notify_all();
}

VALUE Dispatcher::worker_main(void* arg)
{
    Dispatcher* d = reinterpret_cast<Dispatcher*>(arg);
    while (true)
    {
        WaitJobArgs w;
        w.d = d;
        w.job = NULL;
        w.exit = false;
        w.interrupted = false;
        rb_thread_call_without_gvl(&Dispatcher::wait_job_nogvl, &w, &Dispatcher::wait_job_ubf, &w);
        if (w.exit)
            break;
        if (!w.job)
            continue;
        bool spawn = false;
        {
            std::lock_guard<std::mutex> lock(d->mutex_);
            // Keep an idle worker in reserve for nested upcalls.
            if (d->idle_ == 0 && d->workers_ < RRRB_MAX_WORKERS && !d->stopping_)
            {
                d->workers_++;
                d->idle_++;
                spawn = true;
            }
        }
        if (spawn)
            d->spawn_worker_holding_gvl();
        run_upcall_holding_gvl(*w.job);
        {
            std::lock_guard<std::mutex> lock(d->mutex_);
            w.job->done = true;
            d->idle_++;
        }
        d->done_cv_.notify_all();
    }
    return Qnil;
}

// workers_ and idle_ are already counted for the new worker.
void Dispatcher::spawn_worker_holding_gvl()
{
    VALUE th = rb_thread_create(&Dispatcher::worker_main, this);
    rb_funcall(th, rb_intern("name="), 1, rb_str_new_cstr("rr-callback"));
    rb_funcall(th, rb_intern("report_on_exception="), 1, Qfalse);
}

void Dispatcher::start(int min_workers)
{
    int n = 0;
    {
        std::lock_guard<std::mutex> lock(mutex_);
        min_workers_ = min_workers < 1 ? 1 : min_workers;
        stopping_ = false;
        stopped_ = false;
        if (workers_ < min_workers_)
        {
            n = min_workers_ - workers_;
            workers_ += n;
            idle_ += n;
        }
    }
    for (int i = 0; i < n; i++)
        spawn_worker_holding_gvl();
}

void Dispatcher::stop()
{
    std::lock_guard<std::mutex> lock(mutex_);
    stopping_ = true;
    stopped_ = true;
    while (!queue_.empty())
    {
        Upcall* u = queue_.front();
        queue_.pop_front();
        u->cxx_error = std::make_exception_ptr(
            RobotRaconteur::InvalidOperationException("Ruby callback dispatcher stopped"));
        u->done = true;
    }
    cv_.notify_all();
    done_cv_.notify_all();
}

int Dispatcher::worker_count()
{
    std::lock_guard<std::mutex> lock(mutex_);
    return workers_;
}

int Dispatcher::queued_count()
{
    std::lock_guard<std::mutex> lock(mutex_);
    return (int)queue_.size();
}

} // namespace rrrb
%}

// Ruby-visible controls (module functions of the native module).
%exception rrrb_dispatcher_start;
%exception rrrb_dispatcher_stop;
%exception rrrb_dispatcher_worker_count;
%exception rrrb_dispatcher_queued_count;
%inline %{
void rrrb_dispatcher_start(int min_workers) { rrrb::Dispatcher::instance().start(min_workers); }
void rrrb_dispatcher_stop() { rrrb::Dispatcher::instance().stop(); }
int rrrb_dispatcher_worker_count() { return rrrb::Dispatcher::instance().worker_count(); }
int rrrb_dispatcher_queued_count() { return rrrb::Dispatcher::instance().queued_count(); }
%}
RRRB_EXCEPTION_KEEP_GVL()

// RRDirectorExceptionHelper: lets Ruby director implementations report an
// error with a full HandlerErrorInfo (rethrown by DIRECTOR_CALL).
%exception rrrb_director_set_error;
%inline %{
void rrrb_director_set_error(const RobotRaconteur::HandlerErrorInfo& err)
{
    boost::intrusive_ptr<RobotRaconteur::MessageEntry> m = RobotRaconteur::CreateMessageEntry();
    err.ToMessageEntry(m);
    RobotRaconteur::RRDirectorExceptionHelper::SetError(m, err.errormessage);
}
%}
RRRB_EXCEPTION_KEEP_GVL()
