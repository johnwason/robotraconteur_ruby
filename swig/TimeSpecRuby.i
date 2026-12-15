// TimeSpec (port of RobotRaconteurNET/TimeSpecNET.i). SWIG Ruby maps the
// comparison and arithmetic operators to Ruby operators; != is derived from ==.
namespace RobotRaconteur
{

class TimeSpec
{
public:
	int64_t seconds;
	int32_t nanoseconds;

	TimeSpec();

	TimeSpec(int64_t seconds, int32_t nanoseconds);

	bool operator == (const TimeSpec &t2);

	TimeSpec operator - (const TimeSpec &t2);

	TimeSpec operator + (const TimeSpec &t2);

	bool operator > (const TimeSpec &t2);

	bool operator >= (const TimeSpec &t2);

	bool operator < (const TimeSpec &t2);

	bool operator <= (const TimeSpec &t2);

	void cleanup_nanosecs();

};

}
