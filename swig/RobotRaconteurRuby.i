// RobotRaconteurRuby.i - SWIG Ruby module for Robot Raconteur.
//
// Uses the shared SWIG interface files from robotraconteur/SWIG (on the
// include path, unmodified), as the C#, Java, Python and Go bindings do.
// Ruby specific behaviour:
//   * rr_intrusive_ptr_ruby.i  - boost::intrusive_ptr as shared_ptr with an intrusive deleter
//   * RubyTypemaps.i           - time, string and filesystem typemaps
//   * RubyExceptionTypemaps.i  - C++ exceptions -> Ruby exceptions, GVL release,
//                                upcall dispatcher (rrrb_support.h)
//   * RubyArraySupport.i       - RRBaseArray <-> binary String (Numo arrays in Ruby)
// The idiomatic Ruby API lives in lib/robotraconteur; this module
// (RobotRaconteur::Native) is internal.

%module(directors="1") "RobotRaconteur::Native"

#pragma SWIG nowarn=473
#pragma SWIG nowarn=801

%{
#include <RobotRaconteur.h>
#include "RobotRaconteurWrapped.h"
#include <boost/lexical_cast.hpp>
#include <RobotRaconteur/RobotRaconteurServiceIndex_stubskel.h>
#include <boost/foreach.hpp>
#include <boost/atomic.hpp>
using namespace RobotRaconteur;
using namespace std;
%}

// CommonInclude.i equivalent (with the Ruby intrusive_ptr support)
%include <boost_shared_ptr.i>
%include <std_string.i>
%include <std_vector.i>
%include <std_map.i>
%include <stdint.i>
%include <attribute.i>
%include "typemaps.i"

%include "rr_intrusive_ptr_ruby.i"
%fragment("RRRB_IntrusiveTraits");
%define %rr_intrusive_ptr( TYPE )
%intrusive_ptr( TYPE )
%enddef

// Per-language macro contract used by the shared .i files
%define RR_PUBLIC_OVERRIDE_METHOD(a)
%enddef
%define RR_PUBLIC_VIRTUAL_METHOD(a)
%enddef
%define RR_PROPERTY(a)
%enddef
%define RR_MAKE_METHOD_PRIVATE(a)
%enddef
%define RR_RELEASE_GIL()
RRRB_EXCEPTION_RELEASE_GVL()
%enddef
%define RR_KEEP_GIL()
RRRB_EXCEPTION_KEEP_GVL()
%enddef
%define RR_DIRECTOR_SHARED_PTR_RETURN_DEFAULT(TYPE)
%enddef
%define RR_DIRECTOR_SHARED_PTR_RETURN_RESET(TYPE)
%enddef

%include "RubyExceptionTypemaps.i"
%include "RubyTypemaps.i"

%include "RobotRaconteurConstants.i"
%include "DataTypes.i"

%include "ServiceDefinition.i"
%include "NodeID.i"
%include "Message.i"
%include "RubyArraySupport.i"
%include "AsyncHandlerDirector.i"

%include "Transport.i"
%include "TcpTransport.i"
%include "LocalTransport.i"
%include "HardwareTransport.i"
%include "IntraTransport.i"

%include "TimerRuby.i"
%include "TimeSpecRuby.i"
%include "TypedPacket.i"

%include "PipeMember.i"
%include "WireMember.i"
%include "MemoryMember.i"
%include "Generator.i"

%include "Client.i"
%include "Service.i"
%include "ServiceSecurity.i"

%rename(WrappedNodeInfo2) NodeInfo2;
%include "Discovery.i"
%include "Subscription.i"

%include "Logging.i"
%include "NodeDirectories.i"

%nodefaultctor RobotRaconteur::RobotRaconteurNode;
%include "RobotRaconteurNode.i"
%include "NodeSetup.i"
%include "BroadcastDownsampler.i"

%include "RubyNodeSupport.i"
%include "RRRubyTestSupport.i"

namespace RobotRaconteur {

%feature("director") RRNativeObjectHeapSupport;

class RRNativeObjectHeapSupport
	{
	public:
		static void Set_Support(RRNativeObjectHeapSupport* s);
		virtual void DeleteObject_i(int32_t id)=0;
		static void DeleteObject(int32_t id);
		virtual ~RRNativeObjectHeapSupport();
	};
};
