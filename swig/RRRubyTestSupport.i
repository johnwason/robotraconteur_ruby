// RRRubyTestSupport.i - small native helpers used by the binding's own tests
// to exercise the error and threading paths. Not part of the public API.
// They run with the GVL released, like the blocking core calls.
RRRB_EXCEPTION_RELEASE_GVL()
%inline %{
namespace rrrb_test {
// Throws a RobotRaconteur exception of the given error code.
void ThrowError(uint32_t code, const std::string& name, const std::string& message)
{
    rrrb::throw_error_info(RobotRaconteur::HandlerErrorInfo(code, name, message));
}
void ThrowStd(const std::string& message) { throw std::runtime_error(message); }
int32_t ReturnOrThrow(int32_t v) { if (v < 0) throw RobotRaconteur::InvalidArgumentException("negative"); return v * 2; }
// Calls the director through DIRECTOR_CALL2 like the wrapped RR code does and
// returns "" on success or "<errorname>: <message>" of the rethrown exception.
std::string CallVoidDirector(RobotRaconteur::AsyncVoidReturnDirector* d)
{
    try
    {
        RobotRaconteur::HandlerErrorInfo err;
        DIRECTOR_CALL2(d->handler(err));
        return "";
    }
    catch (RobotRaconteur::RobotRaconteurException& e)
    {
        return e.Error + ": " + e.Message;
    }
}
// Calls the director count times from each of nthreads native (non-Ruby)
// threads at once, with the GVL released. Returns the number of failed calls.
int32_t CallVoidDirectorFromThreads(RobotRaconteur::AsyncVoidReturnDirector* d, int32_t nthreads, int32_t count)
{
    boost::atomic<int32_t> failures(0);
    std::vector<boost::shared_ptr<boost::thread> > threads;
    for (int32_t i = 0; i < nthreads; i++)
    {
        threads.push_back(boost::make_shared<boost::thread>([&]() {
            for (int32_t j = 0; j < count; j++)
            {
                try
                {
                    RobotRaconteur::HandlerErrorInfo err;
                    DIRECTOR_CALL2(d->handler(err));
                }
                catch (std::exception&)
                {
                    failures++;
                }
            }
        }));
    }
    for (size_t i = 0; i < threads.size(); i++)
        threads[i]->join();
    return failures;
}
}
%}
RRRB_EXCEPTION_KEEP_GVL()
