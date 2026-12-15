// RubyLogging.i - log records for Ruby handlers, queued.
//
// The node calls its log record handler while holding its log lock, from any
// thread. A handler that ran Ruby code there would need the GVL under that
// lock, and deadlock with a Ruby thread that holds the GVL and logs (any core
// call can log). This handler only queues the record; a Ruby thread takes
// records with WaitRecord (GVL released) and calls the Ruby handler.

%shared_ptr(RRRBQueuedLogRecordHandler)
RRRB_RELEASE_GVL_FOR(RRRBQueuedLogRecordHandler::WaitRecord)

%inline %{
class RRRBQueuedLogRecordHandler : public RobotRaconteur::LogRecordHandler
{
    boost::mutex lock;
    boost::condition_variable cv;
    std::deque<RobotRaconteur::RRLogRecord> records;
    size_t max_queue;
    uint64_t dropped;
    bool closed;

  public:
    RRRBQueuedLogRecordHandler(size_t max_queue = 10000) : max_queue(max_queue), dropped(0), closed(false) {}

    virtual void HandleLogRecord(const RobotRaconteur::RRLogRecord& record)
    {
        boost::mutex::scoped_lock l(lock);
        if (closed)
            return;
        if (records.size() >= max_queue)
        {
            dropped++;
            return;
        }
        records.push_back(record);
        cv.notify_one();
    }

    // Takes the next record into out; false on timeout (ms) or when closed
    // and empty
    bool WaitRecord(RobotRaconteur::RRLogRecord& out, int32_t timeout)
    {
        boost::mutex::scoped_lock l(lock);
        boost::posix_time::ptime end =
            boost::posix_time::microsec_clock::universal_time() + boost::posix_time::milliseconds(timeout);
        while (records.empty() && !closed)
        {
            if (!cv.timed_wait(l, end))
                break;
        }
        if (records.empty())
            return false;
        out = records.front();
        records.pop_front();
        return true;
    }

    void Close()
    {
        boost::mutex::scoped_lock l(lock);
        closed = true;
        cv.notify_all();
    }

    bool IsClosed()
    {
        boost::mutex::scoped_lock l(lock);
        return closed && records.empty();
    }

    uint64_t GetDroppedCount()
    {
        boost::mutex::scoped_lock l(lock);
        return dropped;
    }
};
%}
