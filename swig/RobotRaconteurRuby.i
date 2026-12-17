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

// Windows (MinGW Ruby): ruby.h pulls in ruby/win32.h, which redefines socket
// and file functions (send, close, connect, ...) as macros. Include the core,
// with Boost.Asio and Winsock, before SWIG's runtime includes ruby.h.
%begin %{
#if defined(_WIN32)
#include <RobotRaconteur.h>
#include "RobotRaconteurWrapped.h"
#include <RobotRaconteur/RobotRaconteurServiceIndex_stubskel.h>
#include <boost/lexical_cast.hpp>
#include <boost/foreach.hpp>
#include <boost/atomic.hpp>
// MinGW's sys/time.h (already included above) and ruby/win32.h declare
// gettimeofday with different signatures: let Ruby's declaration name an
// unused symbol. The wrapper never calls gettimeofday.
#define gettimeofday rrrb_ruby_win32_gettimeofday
#include <ruby.h>
#undef gettimeofday
#endif
%}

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
%include "RubyThreadPool.i"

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
// Subscription calls that wait for connections, values or packets, or
// that close connections: the core calls Ruby directors meanwhile.
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceSubscription::GetDefaultClientWait)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceSubscription::TryGetDefaultClientWait)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceSubscription::Close)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceSubscription::UpdateServiceURL)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceSubscription::UpdateServiceByType)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceSubscription::ReleaseClient)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedSubObjectSubscription::GetDefaultClient)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedSubObjectSubscription::TryGetDefaultClient)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedSubObjectSubscription::GetDefaultClientWait)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedSubObjectSubscription::TryGetDefaultClientWait)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedSubObjectSubscription::Close)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceInfo2Subscription::Close)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedWireSubscription::WaitInValueValid)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedWireSubscription::Close)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedPipeSubscription::TryReceivePacketWait)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedPipeSubscription::Close)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceSubscriptionManager::AddSubscription)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceSubscriptionManager::RemoveSubscription)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceSubscriptionManager::EnableSubscription)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceSubscriptionManager::DisableSubscription)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceSubscriptionManager::GetSubscription)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceSubscriptionManager::Close)
RRRB_RELEASE_GVL_FOR(RobotRaconteur::WrappedServiceSubscriptionManager::WrappedServiceSubscriptionManager)
%include "Subscription.i"

%include "Logging.i"
%include "RubyLogging.i"
%include "NodeDirectories.i"

%nodefaultctor RobotRaconteur::RobotRaconteurNode;
%include "RobotRaconteurNode.i"
%include "NodeSetup.i"
// JSON codec (WrappedJsonCodec; lib/robotraconteur/json_codec.rb). Its
// boost::string_ref parameters use the Ruby typemaps in RubyTypemaps.i.
%include "Json.i"
%include "BroadcastDownsampler.i"

%include "RubyNodeSupport.i"
%include "RRRubyTestSupport.i"

%include "RubyObjectHeap.i"
