// RubyArraySupport.i - fast helpers for the Ruby packing code
// (lib/robotraconteur/pack.rb).
//
// Arrays cross as binary Ruby Strings: the Ruby runtime turns them into Numo
// arrays with Numo::<Type>.from_binary (and back with NArray#to_binary), one
// memcpy per direction; the extension never depends on Numo's C headers.
// The element helpers combine several SWIG calls into one.

%inline %{
// Contents of a (numeric, string or bool) array as a binary String.
VALUE rrrb_array_to_binary(const boost::intrusive_ptr<RobotRaconteur::RRBaseArray>& a)
{
    if (!a)
        return Qnil;
    size_t n = a->size() * a->ElementSize();
    return rb_str_new(static_cast<const char*>(a->void_ptr()), (long)n);
}

// New array of the given element type holding the bytes of str. The byte
// count must be a multiple of the element size.
boost::intrusive_ptr<RobotRaconteur::RRBaseArray> rrrb_binary_to_array(VALUE str, RobotRaconteur::DataTypes type)
{
    if (!RB_TYPE_P(str, T_STRING))
        throw RobotRaconteur::DataTypeException("expected a binary String");
    size_t esize = RobotRaconteur::RRArrayElementSize(type);
    size_t nbytes = (size_t)RSTRING_LEN(str);
    if (esize == 0 || nbytes % esize != 0)
        throw RobotRaconteur::DataTypeException("binary data size is not a multiple of the element size");
    boost::intrusive_ptr<RobotRaconteur::RRBaseArray> a = RobotRaconteur::AllocateRRArrayByType(type, nbytes / esize);
    if (nbytes)
        memcpy(a->void_ptr(), RSTRING_PTR(str), nbytes);
    return a;
}

size_t rrrb_array_element_size(RobotRaconteur::DataTypes type) { return RobotRaconteur::RRArrayElementSize(type); }

boost::intrusive_ptr<RobotRaconteur::MessageElement> rrrb_new_element(
    const std::string& name, const boost::intrusive_ptr<RobotRaconteur::MessageElementData>& data)
{
    return RobotRaconteur::CreateMessageElement(name, data);
}

boost::intrusive_ptr<RobotRaconteur::MessageElement> rrrb_new_numbered_element(
    int32_t number, const boost::intrusive_ptr<RobotRaconteur::MessageElementData>& data)
{
    boost::intrusive_ptr<RobotRaconteur::MessageElement> el = RobotRaconteur::CreateMessageElement("", data);
    RobotRaconteur::MessageElement_SetElementNumber(el, number);
    return el;
}

// Element holding an array of the given type made from the bytes of str.
boost::intrusive_ptr<RobotRaconteur::MessageElement> rrrb_new_array_element(const std::string& name, VALUE str,
                                                                            RobotRaconteur::DataTypes type)
{
    return RobotRaconteur::CreateMessageElement(name, rrrb_binary_to_array(str, type));
}

boost::intrusive_ptr<RobotRaconteur::MessageElement> rrrb_new_nested_element(
    const std::string& name, RobotRaconteur::DataTypes type, const std::string& type_name,
    const std::vector<boost::intrusive_ptr<RobotRaconteur::MessageElement> >& elements)
{
    return RobotRaconteur::CreateMessageElement(
        name, RobotRaconteur::CreateMessageElementNestedElementList(type, type_name, elements));
}

boost::intrusive_ptr<RobotRaconteur::MessageElement> rrrb_new_numbered_nested_element(
    int32_t number, RobotRaconteur::DataTypes type, const std::string& type_name,
    const std::vector<boost::intrusive_ptr<RobotRaconteur::MessageElement> >& elements)
{
    boost::intrusive_ptr<RobotRaconteur::MessageElement> el = RobotRaconteur::CreateMessageElement(
        "", RobotRaconteur::CreateMessageElementNestedElementList(type, type_name, elements));
    RobotRaconteur::MessageElement_SetElementNumber(el, number);
    return el;
}

// Number of a numbered element (list, int32 map and array entries).
int32_t rrrb_element_number(const boost::intrusive_ptr<RobotRaconteur::MessageElement>& el)
{
    int32_t n = 0;
    if (!RobotRaconteur::MessageElement_GetElementNumber(el, n))
        throw RobotRaconteur::DataTypeException("message element has no number");
    return n;
}

// Copies the bytes of str into the existing array a (memory reads fill a
// buffer the core allocated). str must have exactly the array's byte size.
void rrrb_array_copy_from_binary(const boost::intrusive_ptr<RobotRaconteur::RRBaseArray>& a, VALUE str)
{
    if (!a)
        throw RobotRaconteur::NullValueException("null array");
    if (!RB_TYPE_P(str, T_STRING))
        throw RobotRaconteur::DataTypeException("expected a binary String");
    size_t n = a->size() * a->ElementSize();
    if (static_cast<size_t>(RSTRING_LEN(str)) != n)
        throw RobotRaconteur::DataTypeException("array data has the wrong size");
    if (n > 0)
        memcpy(a->void_ptr(), RSTRING_PTR(str), n);
}

// The element's data (for calls taking MessageElementData)
boost::intrusive_ptr<RobotRaconteur::MessageElementData> rrrb_element_data(
    const boost::intrusive_ptr<RobotRaconteur::MessageElement>& el)
{
    return el->GetData();
}

// The element's array data as a binary String, or nil when it is not an array.
VALUE rrrb_element_binary(const boost::intrusive_ptr<RobotRaconteur::MessageElement>& el)
{
    boost::intrusive_ptr<RobotRaconteur::RRBaseArray> a =
        boost::dynamic_pointer_cast<RobotRaconteur::RRBaseArray>(el->GetData());
    return rrrb_array_to_binary(a);
}

boost::intrusive_ptr<RobotRaconteur::MessageElementNestedElementList> rrrb_element_nested(
    const boost::intrusive_ptr<RobotRaconteur::MessageElement>& el)
{
    return boost::dynamic_pointer_cast<RobotRaconteur::MessageElementNestedElementList>(el->GetData());
}

boost::intrusive_ptr<RobotRaconteur::RRBaseArray> rrrb_element_array(
    const boost::intrusive_ptr<RobotRaconteur::MessageElement>& el)
{
    return boost::dynamic_pointer_cast<RobotRaconteur::RRBaseArray>(el->GetData());
}
%}
