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
