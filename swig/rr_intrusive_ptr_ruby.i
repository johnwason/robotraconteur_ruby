// rr_intrusive_ptr_ruby.i
//
// boost::intrusive_ptr support for the SWIG Ruby module. Port of the Python
// binding's RobotRaconteurPython/rr_intrusive_ptr.i (Copyright Wason
// Technology, LLC, Apache 2.0) to SWIG Ruby's swig_ruby_owntype ownership
// API. Intrusive pointers are held by Ruby as boost::shared_ptr<T> whose
// deleter calls intrusive_ptr_release (SWIG_intrusive_deleter), so the same
// Ruby proxy classes serve %shared_ptr and %rr_intrusive_ptr types.

// Users can provide their own SWIG_INTRUSIVE_PTR_TYPEMAPS or SWIG_INTRUSIVE_PTR_TYPEMAPS_NO_WRAP macros before including this file to change the
// visibility of the constructor and getCPtr method if desired to public if using multiple modules.
#ifndef SWIG_INTRUSIVE_PTR_TYPEMAPS_NO_WRAP
#define SWIG_INTRUSIVE_PTR_TYPEMAPS_NO_WRAP(CONST, TYPE...) SWIG_INTRUSIVE_PTR_TYPEMAPS_NO_WRAP_IMPLEMENTATION(protected, protected, CONST, TYPE)
#endif
#ifndef SWIG_INTRUSIVE_PTR_TYPEMAPS
#define SWIG_INTRUSIVE_PTR_TYPEMAPS(CONST, TYPE...) SWIG_INTRUSIVE_PTR_TYPEMAPS_IMPLEMENTATION(protected, protected, CONST, TYPE)
#endif

%include <intrusive_ptr.i>

// Language specific macro implementing all the customizations for handling the smart pointer
%define SWIG_INTRUSIVE_PTR_TYPEMAPS_IMPLEMENTATION(PTRCTOR_VISIBILITY, CPTR_VISIBILITY, CONST, TYPE...)

%naturalvar TYPE;
%naturalvar SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE >;
%feature("unref") TYPE
  %{(void)arg1;
    delete reinterpret_cast< SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > * >(self);%}

%typemap(in) SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > (void* argp, int res = 0, swig_ruby_owntype newmem) %{

  newmem.datafree = 0; newmem.own = 0;
  res = SWIG_ConvertPtrAndOwn($input, &argp, $descriptor(SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > *), %convertptr_flags, &newmem);
  if (!SWIG_IsOK(res)) {
    %argument_fail(res, "$type", $symname, $argnum);
  }
  if (argp) $1 = SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE >(%reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE >*)->get(),true);
  if (newmem.own & SWIG_CAST_NEW_MEMORY) delete %reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE >*);
%}
%typemap(in) SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > & (void* argp, int res = 0, $*1_ltype tempnull, $*1_ltype temp, swig_ruby_owntype newmem) %{

  newmem.datafree = 0; newmem.own = 0;
  res = SWIG_ConvertPtrAndOwn($input, &argp, $descriptor(SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > *), %convertptr_flags, &newmem);
  if (!SWIG_IsOK(res)) {
    %argument_fail(res, "$type", $symname, $argnum);
  }
  if (argp) {
	temp = SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE >(%reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE >*)->get(),true);
	if (newmem.own & SWIG_CAST_NEW_MEMORY) delete %reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE >*);
	$1 = &temp;
  }
  else {
	$1 = &tempnull;
  }
%}
%typemap(in) SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > * (void* argp, int res = 0, $*1_ltype tempnull, $*1_ltype temp, swig_ruby_owntype newmem) %{

  newmem.datafree = 0; newmem.own = 0;
  res = SWIG_ConvertPtrAndOwn($input, &argp, $descriptor(SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > *), %convertptr_flags, &newmem);
  if (!SWIG_IsOK(res)) {
    %argument_fail(res, "$type", $symname, $argnum);
  }
  if (argp) {
	temp = SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE >(%reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE >*)->get(),true);
	if (newmem.own & SWIG_CAST_NEW_MEMORY) delete %reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE >*);
	$1 = &temp;
  }
  else {
	$1 = &tempnull;
  }
%}
%typemap(out, fragment="SWIG_intrusive_deleter") SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > (SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *smartresult = 0) %{

  if(*(&$1)) {
	  intrusive_ptr_add_ref((&result)->get());
	  smartresult = new SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE >((&$1)->get(),SWIG_intrusive_deleter< CONST TYPE >());
  }

  %set_output(SWIG_NewPointerObj(%as_voidptr(smartresult), $descriptor(SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > *), SWIG_POINTER_OWN));
%}
%typemap(out, fragment="SWIG_intrusive_deleter") SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > & (SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *smartresult = 0) %{

  if(*($1)) {
	  intrusive_ptr_add_ref(result->get());
	  smartresult = new SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE >($1->get(),SWIG_intrusive_deleter< CONST TYPE >());
  }
  %set_output(SWIG_NewPointerObj(%as_voidptr(smartresult), $descriptor(SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > *), SWIG_POINTER_OWN));
%}
%typemap(out, fragment="SWIG_intrusive_deleter") SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > * (SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *smartresult = 0) %{

  if ($1 && *$1) {
	  intrusive_ptr_add_ref(result->get());
	  smartresult = new SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE >($1->get(),SWIG_intrusive_deleter< CONST TYPE >());
  }
  if ($owner) delete $1;
  %set_output(SWIG_NewPointerObj(%as_voidptr(smartresult), $descriptor(SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > *), SWIG_POINTER_OWN));
%}

/*%typemap(in) SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > swigSharedPtrUpcast ($&1_type smartarg) %{
  smartarg = *($&1_ltype*)&$input;
  if (smartarg) $1 = *smartarg;
%}
%typemap(out) SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > ANY_TYPE_SWIGSharedPtrUpcast %{
  *($&1_ltype*)&$result = $1 ? new $1_ltype($1) : 0;
%}*/

/*%typemap(memberin) SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > & %{
  delete &($1);
  if ($self) {
    SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > * temp = new SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE >(*$input);
    $1 = *temp;
  }
%}*/

%typemap(in) CONST TYPE * (void  *argp = 0, int res = 0, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > tempshared, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *smartarg = 0, swig_ruby_owntype newmem) {

  newmem.datafree = 0; newmem.own = 0;
  res = SWIG_ConvertPtrAndOwn($input, &argp, $descriptor(SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > *), SHARED_PTR_DISOWN | %convertptr_flags, &newmem);
  if (!SWIG_IsOK(res)) {
    %argument_fail(res, "$type", $symname, $argnum);
  }
  if (newmem.own & SWIG_CAST_NEW_MEMORY) {
    tempshared = *%reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *);
    delete %reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *);
    $1 = %const_cast(tempshared.get(), $1_ltype);
  } else {
    smartarg = %reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *);
    $1 = %const_cast((smartarg ? smartarg->get() : 0), $1_ltype);
  }
}

%typemap(typecheck, precedence=SWIG_TYPECHECK_POINTER, equivalent="TYPE *", noblock=1)

                      SWIG_SHARED_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE >,
                      SWIG_SHARED_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > &,
                      SWIG_SHARED_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > *,
                      SWIG_SHARED_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > *& {
  int res = SWIG_ConvertPtr($input, 0, $descriptor(SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > *), 0);
  $1 = SWIG_CheckState(res);
}

%typemap(directorin, fragment="SWIG_intrusive_deleter") SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > (SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *smartarg = 0) %{

  if(*(&$1)) {
	  intrusive_ptr_add_ref((&$1)->get());
	  smartarg = new SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE >((&$1)->get(),SWIG_intrusive_deleter< CONST TYPE >());
  }
  $input = SWIG_NewPointerObj(%as_voidptr(smartarg), $descriptor(SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > *), SWIG_POINTER_OWN);
%}

%typemap(directorin) std::vector< SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > > const %{

  $input = SWIG_NewPointerObj(%as_voidptr($1), $1_descriptor, 0);
%}

%typemap(directorin) std::vector< SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > > & %{

  $input = SWIG_NewPointerObj(%as_voidptr($1), $1_descriptor, 0);
%}

%typemap(directorout) SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE > (void* argp, int swig_res = 0, swig_ruby_owntype newmem) %{

  newmem.datafree = 0; newmem.own = 0;
  swig_res = SWIG_ConvertPtrAndOwn($input, &argp, $descriptor(SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > *), %convertptr_flags, &newmem);
  if (!SWIG_IsOK(swig_res)) {
    %dirout_fail(swig_res, "$type");
  }
  if (argp) $result = SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE >(%reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE >*)->get(),true);
  if (newmem.own & SWIG_CAST_NEW_MEMORY) delete %reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE >*);
%}

%typemap(in) CONST TYPE * (void  *argp = 0, int res = 0, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > tempshared, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *smartarg = 0, swig_ruby_owntype newmem) %{

  newmem.datafree = 0; newmem.own = 0;
  res = SWIG_ConvertPtrAndOwn($input, &argp, $descriptor(SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > *), SHARED_PTR_DISOWN | %convertptr_flags, &newmem);
  if (!SWIG_IsOK(res)) {
    %argument_fail(res, "$type", $symname, $argnum);
  }
  if (newmem.own & SWIG_CAST_NEW_MEMORY) {
    tempshared = *%reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *);
    delete %reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *);
    $1 = %const_cast(tempshared.get(), $1_ltype);
  } else {
    smartarg = %reinterpret_cast(argp, SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *);
    $1 = %const_cast((smartarg ? smartarg->get() : 0), $1_ltype);
  }
%}

%typemap(out, fragment="SWIG_null_deleter") CONST TYPE * {
if ($owner) {
  if ($1) {
	  intrusive_ptr_add_ref($1);
  }
  SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *smartresult = $1 ? new SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE >($1, SWIG_intrusive_deleter< CONST TYPE >()) : 0;
  %set_output(SWIG_NewPointerObj(%as_voidptr(smartresult), $descriptor(SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > *), $owner | SWIG_POINTER_OWN));
} else {
	SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE > *smartresult = $1 ? new SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE >($1 SWIG_NO_NULL_DELETER_0) : 0;
  %set_output(SWIG_NewPointerObj(%as_voidptr(smartresult), $descriptor(SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< TYPE > *), $owner | SWIG_POINTER_OWN));
}
}

%template() SWIG_SHARED_PTR_QNAMESPACE::shared_ptr< CONST TYPE >;
%template() SWIG_INTRUSIVE_PTR_QNAMESPACE::intrusive_ptr< CONST TYPE >;

%enddef

// Element conversion for std::vector/std::map of intrusive_ptr (used by
// %template containers, e.g. vectorptr_messageelement): an element is
// exposed to Ruby as the shared_ptr wrapper of the pointee, as the typemaps
// above do. The SWIG type of the shared_ptr is looked up from the
// intrusive_ptr's type name, so this works for every %rr_intrusive_ptr type.
%fragment("RRRB_IntrusiveTraits", "header", fragment="StdTraits", fragment="SWIG_intrusive_deleter") {
#include <string>
namespace swig {
  template <class T> swig_type_info* rrrb_intrusive_shared_type() {
    static swig_type_info* info = 0;
    if (!info) {
      std::string n = swig::type_name<boost::intrusive_ptr<T> >();
      std::string::size_type p = n.find("intrusive_ptr");
      if (p != std::string::npos) n.replace(p, 13, "shared_ptr");
      n += " *";
      info = SWIG_TypeQuery(n.c_str());
    }
    return info;
  }

  template <class T> struct traits_from<boost::intrusive_ptr<T> > {
    static VALUE from(const boost::intrusive_ptr<T>& v) {
      swig_type_info* ti = rrrb_intrusive_shared_type<T>();
      if (!ti) rb_raise(rb_eTypeError, "no SWIG type for %s", swig::type_name<boost::intrusive_ptr<T> >());
      boost::shared_ptr<T>* sp = 0;
      if (v) {
        intrusive_ptr_add_ref(v.get());
        sp = new boost::shared_ptr<T>(v.get(), SWIG_intrusive_deleter<T>());
      }
      return SWIG_NewPointerObj(SWIG_as_voidptr(sp), ti, SWIG_POINTER_OWN);
    }
  };

  template <class T> struct traits_asptr<boost::intrusive_ptr<T> > {
    static int asptr(VALUE obj, boost::intrusive_ptr<T>** val) {
      swig_type_info* ti = rrrb_intrusive_shared_type<T>();
      if (!ti) return SWIG_ERROR;
      if (NIL_P(obj)) {
        if (val) *val = new boost::intrusive_ptr<T>();
        return SWIG_NEWOBJ;
      }
      void* argp = 0;
      swig_ruby_owntype newmem;
      newmem.datafree = 0;
      newmem.own = 0;
      int res = SWIG_ConvertPtrAndOwn(obj, &argp, ti, 0, &newmem);
      if (!SWIG_IsOK(res)) return res;
      boost::shared_ptr<T>* sp = reinterpret_cast<boost::shared_ptr<T>*>(argp);
      if (val) *val = new boost::intrusive_ptr<T>(sp ? sp->get() : 0, true);
      if (newmem.own & SWIG_CAST_NEW_MEMORY) delete sp;
      return val ? SWIG_NEWOBJ : SWIG_OK;
    }
  };
}
}
