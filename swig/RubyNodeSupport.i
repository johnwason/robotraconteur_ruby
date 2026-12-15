// RubyNodeSupport.i - node setup done when the extension loads, and helpers
// the Python binding gets from #ifdef SWIGPYTHON sections of the shared files.

%init %{
  try
  {
    // Client stubs are created at run time from the service definitions
    // pulled from the service (as in the Python binding).
    RobotRaconteur::RobotRaconteurNode::s()->SetDynamicServiceFactory(
        RR_MAKE_SHARED<RobotRaconteur::WrappedDynamicServiceFactory>());
  }
  catch (std::exception& e)
  {
    rb_raise(rb_eRuntimeError, "Robot Raconteur initialization failed: %s", e.what());
  }
%}

%inline %{
// Parses and verifies service definitions together with the types already
// registered in the node, then registers them (RegisterServiceTypes of the
// Python binding).
void rrrb_register_service_types(const boost::shared_ptr<RobotRaconteur::RobotRaconteurNode>& node,
                                 const std::vector<boost::shared_ptr<RobotRaconteur::ServiceDefinition> >& defs)
{
    std::vector<boost::shared_ptr<RobotRaconteur::ServiceDefinition> > all;
    std::vector<std::string> names = node->GetRegisteredServiceTypes();
    for (std::vector<std::string>::iterator e = names.begin(); e != names.end(); ++e)
    {
        bool replaced = false;
        for (size_t i = 0; i < defs.size(); i++)
            if (defs[i]->Name == *e)
                replaced = true;
        if (!replaced)
            all.push_back(node->GetServiceType(*e)->ServiceDef());
    }
    all.insert(all.end(), defs.begin(), defs.end());
    RobotRaconteur::VerifyServiceDefinitions(all);
    for (size_t i = 0; i < defs.size(); i++)
        node->RegisterServiceType(boost::make_shared<RobotRaconteur::WrappedServiceFactory>(defs[i]));
}

// Address of a stub's C++ object: the key that maps it to its Ruby stub
// (the Python binding stores the Python stub in the C++ stub instead).
uint64_t rrrb_stub_address(const boost::shared_ptr<RobotRaconteur::WrappedServiceStub>& s)
{
    return static_cast<uint64_t>(reinterpret_cast<uintptr_t>(s.get()));
}

// Verifies a set of service definitions (raises ServiceDefinitionException).
void rrrb_verify_service_definitions(const std::vector<boost::shared_ptr<RobotRaconteur::ServiceDefinition> >& defs)
{
    RobotRaconteur::VerifyServiceDefinitions(defs);
}
%}

// Subscription send iterators hold the subscription lock from construction to
// destruction. Ruby frees objects only at GC, so these wrappers end the
// iteration explicitly with Release (from an ensure). The constructors take the
// lock with the GVL released: a pool thread may hold it waiting for the GVL.
RRRB_RELEASE_GVL_FOR(RRRBWireSubscriptionSendIterator::RRRBWireSubscriptionSendIterator)
RRRB_RELEASE_GVL_FOR(RRRBPipeSubscriptionSendIterator::RRRBPipeSubscriptionSendIterator)
%inline %{
class RRRBWireSubscriptionSendIterator
{
    boost::scoped_ptr<RobotRaconteur::WrappedWireSubscription_send_iterator> it;
    void check()
    {
        if (!it)
            throw RobotRaconteur::InvalidOperationException("Send iterator released");
    }

  public:
    RRRBWireSubscriptionSendIterator(const boost::shared_ptr<RobotRaconteur::WrappedWireSubscription>& sub)
        : it(new RobotRaconteur::WrappedWireSubscription_send_iterator(sub))
    {}
    boost::shared_ptr<RobotRaconteur::WrappedWireConnection> Next()
    {
        check();
        return it->Next();
    }
    void SetOutValue(const boost::intrusive_ptr<RobotRaconteur::MessageElement>& value)
    {
        check();
        it->SetOutValue(value);
    }
    boost::shared_ptr<RobotRaconteur::TypeDefinition> GetType()
    {
        check();
        return it->GetType();
    }
    boost::shared_ptr<RobotRaconteur::WrappedServiceStub> GetStub()
    {
        check();
        return it->GetStub();
    }
    void Release() { it.reset(); }
};

class RRRBPipeSubscriptionSendIterator
{
    boost::scoped_ptr<RobotRaconteur::WrappedPipeSubscription_send_iterator> it;
    void check()
    {
        if (!it)
            throw RobotRaconteur::InvalidOperationException("Send iterator released");
    }

  public:
    RRRBPipeSubscriptionSendIterator(const boost::shared_ptr<RobotRaconteur::WrappedPipeSubscription>& sub)
        : it(new RobotRaconteur::WrappedPipeSubscription_send_iterator(sub))
    {}
    boost::shared_ptr<RobotRaconteur::WrappedPipeEndpoint> Next()
    {
        check();
        return it->Next();
    }
    void AsyncSendPacket(const boost::intrusive_ptr<RobotRaconteur::MessageElement>& value)
    {
        check();
        it->AsyncSendPacket(value);
    }
    boost::shared_ptr<RobotRaconteur::TypeDefinition> GetType()
    {
        check();
        return it->GetType();
    }
    boost::shared_ptr<RobotRaconteur::WrappedServiceStub> GetStub()
    {
        check();
        return it->GetStub();
    }
    void Release() { it.reset(); }
};
%}
