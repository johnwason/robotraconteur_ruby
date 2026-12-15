// RubyTypemaps.i - Ruby typemaps for Robot Raconteur types. Conversions to
// idiomatic Ruby values (Time, Numo arrays, structures) happen in the Ruby
// runtime (lib/robotraconteur); at this level values cross as plain Ruby
// integers, strings and SWIG proxies.

// Raw Ruby objects pass through unchanged.
%typemap(in) VALUE "$1 = $input;"
%typemap(out) VALUE "$result = $1;"

// boost::posix_time::ptime <-> Integer microseconds since the Unix epoch (UTC).
// Special values (not_a_date_time, +/- infinity) map to INT64_MIN/INT64_MAX.
%{
static inline int64_t rrrb_ptime_to_us(const boost::posix_time::ptime& t)
{
    if (t.is_not_a_date_time() || t.is_neg_infinity()) return INT64_MIN;
    if (t.is_pos_infinity()) return INT64_MAX;
    return (t - boost::posix_time::ptime(boost::gregorian::date(1970, 1, 1))).total_microseconds();
}
static inline boost::posix_time::ptime rrrb_us_to_ptime(int64_t us)
{
    if (us == INT64_MIN) return boost::posix_time::ptime(boost::posix_time::not_a_date_time);
    if (us == INT64_MAX) return boost::posix_time::ptime(boost::posix_time::pos_infin);
    return boost::posix_time::ptime(boost::gregorian::date(1970, 1, 1)) + boost::posix_time::microseconds(us);
}
%}

%typemap(in) boost::posix_time::ptime %{ $1 = rrrb_us_to_ptime(NUM2LL($input)); %}
%typemap(in) const boost::posix_time::ptime& (boost::posix_time::ptime temp)
%{ temp = rrrb_us_to_ptime(NUM2LL($input)); $1 = &temp; %}
%typemap(out) boost::posix_time::ptime %{ $result = LL2NUM(rrrb_ptime_to_us($1)); %}
%typemap(out) const boost::posix_time::ptime& %{ $result = LL2NUM(rrrb_ptime_to_us(*$1)); %}
%typemap(directorin) boost::posix_time::ptime, const boost::posix_time::ptime& %{ $input = LL2NUM(rrrb_ptime_to_us($1)); %}
%typemap(directorout) boost::posix_time::ptime %{ $result = rrrb_us_to_ptime(NUM2LL($input)); %}
%typemap(typecheck, precedence=SWIG_TYPECHECK_INT64) boost::posix_time::ptime, const boost::posix_time::ptime&
%{ $1 = RB_INTEGER_TYPE_P($input) ? 1 : 0; %}

// boost::posix_time::time_duration <-> Integer milliseconds (as the C# and Go
// bindings; RR timeouts are milliseconds, RR_TIMEOUT_INFINITE = -1).
%typemap(in) boost::posix_time::time_duration %{ $1 = boost::posix_time::milliseconds(NUM2LL($input)); %}
%typemap(in) const boost::posix_time::time_duration& (boost::posix_time::time_duration temp)
%{ temp = boost::posix_time::milliseconds(NUM2LL($input)); $1 = &temp; %}
%typemap(out) boost::posix_time::time_duration %{ $result = LL2NUM($1.total_milliseconds()); %}
%typemap(out) const boost::posix_time::time_duration& %{ $result = LL2NUM($1->total_milliseconds()); %}
%typemap(directorin) boost::posix_time::time_duration, const boost::posix_time::time_duration&
%{ $input = LL2NUM($1.total_milliseconds()); %}
%typemap(directorout) boost::posix_time::time_duration %{ $result = boost::posix_time::milliseconds(NUM2LL($input)); %}
%typemap(typecheck, precedence=SWIG_TYPECHECK_INT64) boost::posix_time::time_duration, const boost::posix_time::time_duration&
%{ $1 = RB_INTEGER_TYPE_P($input) ? 1 : 0; %}

// boost::array<uint8_t,16> (NodeID bytes) -> binary String
%typemap(out) boost::array<uint8_t,16> %{ $result = rb_str_new((const char*)&$1[0], 16); %}

// RobotRaconteur::MessageStringPtr <-> String (port of PythonTypemaps.i; the
// UTL string fragments are shared by the Python and Ruby modules).
namespace RobotRaconteur
{
	%naturalvar MessageStringPtr;
	class MessageStringPtr;

	%apply std::string { RobotRaconteur::MessageStringPtr }
	%apply const std::string& { const RobotRaconteur::MessageStringPtr& }

	%fragment(SWIG_AsVal_frag(MessageStringPtr),"header", fragment=SWIG_AsVal_frag(std::string)) {
		SWIGINTERN int
		SWIG_AsVal_dec(MessageStringPtr)(SWIG_Object obj, RobotRaconteur::MessageStringPtr *val)
		{
			std::string temp1;
			int res = SWIG_AsVal(std::string)(obj, &temp1);
			if (!SWIG_IsOK(res))
			{
				return res;
			}
			*val = temp1;
			return res;
		}
	}

	%fragment(SWIG_From_frag(MessageStringPtr),"header",fragment=SWIG_From_frag(std::string)) {
		SWIGINTERNINLINE SWIG_Object
		SWIG_From_dec(MessageStringPtr)  (const RobotRaconteur::MessageStringPtr& m)
		{
			return SWIG_From_std_string(m.str().to_string());
		}
	}

	%fragment(SWIG_AsPtr_frag(MessageStringPtr),"header",fragment=SWIG_AsVal_frag(std::string)) {
		SWIGINTERN int
		SWIG_AsPtr_dec(MessageStringPtr)(SWIG_Object obj, RobotRaconteur::MessageStringPtr **val)
		{
			std::string temp1;
			int res = SWIG_AsVal(std::string)(obj, &temp1);
			if (!SWIG_IsOK(res))
			{
				return res;
			}
			*val = new MessageStringPtr(temp1);
			return SWIG_NEWOBJ;
		}
	}

	// cSpell: ignore asptrfromn
	%typemaps_asptrfromn(%checkcode(STDSTRING),MessageStringPtr)
}

// boost::string_ref (IsStringName and friends) from a Ruby String
namespace boost
{
	class string_ref;
	%typemap(in) string_ref (std::string temp) %{ temp = SWIG_RB2STR($input); $1 = boost::string_ref(temp); %}
	%typemap(in) const string_ref& (std::string temp, boost::string_ref temp2)
	%{ temp = SWIG_RB2STR($input); temp2 = boost::string_ref(temp); $1 = &temp2; %}
	%typemap(typecheck, precedence=SWIG_TYPECHECK_STRING) string_ref, const string_ref& %{ $1 = RB_TYPE_P($input, T_STRING) ? 1 : 0; %}
}
%{
#define SWIG_RB2STR(x) std::string(StringValuePtr(x), RSTRING_LEN(x))
%}

%{
#include <boost/filesystem/path.hpp>
%}

namespace boost
{
namespace filesystem
{
%rename(FilesystemPath) path;
class path
{
public:
path(const std::string& s);
std::string string();
};
}
}
