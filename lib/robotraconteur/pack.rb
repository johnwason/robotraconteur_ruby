# frozen_string_literal: true

module RobotRaconteur
  # A value of robdef type varvalue: data plus its robdef type string
  # ("double[]", "string", "com.example.S{list}", ...).
  class VarValue
    attr_accessor :data, :datatype

    def initialize(data, datatype)
      @data = data
      @datatype = datatype
    end

    def ==(other)
      other.is_a?(VarValue) && other.datatype == @datatype && Pack.values_equal?(other.data, @data)
    end

    def inspect
      "#<RobotRaconteur::VarValue #{@datatype} #{@data.inspect}>"
    end
  end

  # Multi-dimensional array of pods (robdef pod[*]): dims and the pods in
  # column-major order, as in the other bindings.
  class PodMultiDimArray
    attr_accessor :dims, :array

    def initialize(dims, array)
      @dims = dims.to_a
      @array = array
    end

    def [](*idx)
      @array[Pack.column_major_index(@dims, idx)]
    end

    def []=(*idx, value)
      @array[Pack.column_major_index(@dims, idx)] = value
    end

    def ==(other)
      other.is_a?(PodMultiDimArray) && other.dims == @dims && other.array == @array
    end
  end

  # Packing and unpacking of Ruby values to and from message elements, driven
  # by the robdef types (TypeInfo). Wire formats match the C++, C#, Java,
  # Python and Go bindings.
  module Pack
    DT = DataTypes
    N = Native

    NUMO = {
      DT::DOUBLE => Numo::DFloat, DT::SINGLE => Numo::SFloat, DT::INT8 => Numo::Int8, DT::UINT8 => Numo::UInt8,
      DT::INT16 => Numo::Int16, DT::UINT16 => Numo::UInt16, DT::INT32 => Numo::Int32, DT::UINT32 => Numo::UInt32,
      DT::INT64 => Numo::Int64, DT::UINT64 => Numo::UInt64, DT::CDOUBLE => Numo::DComplex,
      DT::CSINGLE => Numo::SComplex, DT::BOOL => Numo::Bit
    }.freeze
    RR_OF_NUMO = NUMO.invert.freeze

    PACK_DIRECTIVE = {
      DT::DOUBLE => "E", DT::SINGLE => "e", DT::INT8 => "c", DT::UINT8 => "C", DT::INT16 => "s<",
      DT::UINT16 => "S<", DT::INT32 => "l<", DT::UINT32 => "L<", DT::INT64 => "q<", DT::UINT64 => "Q<",
      DT::CDOUBLE => "E2", DT::CSINGLE => "e2", DT::BOOL => "C"
    }.freeze

    INT_RANGE = {
      DT::INT8 => (-128..127), DT::UINT8 => (0..255), DT::INT16 => (-32_768..32_767), DT::UINT16 => (0..65_535),
      DT::INT32 => (-2**31..(2**31) - 1), DT::UINT32 => (0..(2**32) - 1), DT::INT64 => (-2**63..(2**63) - 1),
      DT::UINT64 => (0..(2**64) - 1)
    }.freeze

    VARVALUE_TYPE = TypeInfo.new(name: "value", type: DT::VARVALUE)

    module_function

    def numo_class(rrtype)
      NUMO.fetch(rrtype) { raise DataTypeException, "not a numeric type: #{rrtype}" }
    end

    # Robot Raconteur type of a Numo array
    def rr_type_of_numo(a)
      RR_OF_NUMO.fetch(a.class) { raise DataTypeException, "unsupported Numo array type #{a.class}" }
    end

    def column_major_index(dims, idx)
      raise ArgumentError, "expected #{dims.size} indices" unless idx.size == dims.size

      i = 0
      stride = 1
      dims.each_with_index do |d, k|
        raise IndexError, "index out of range" unless idx[k].between?(0, d - 1)

        i += idx[k] * stride
        stride *= d
      end
      i
    end

    def values_equal?(a, b)
      na = a.is_a?(Numo::NArray)
      nb = b.is_a?(Numo::NArray)
      if na && nb
        return false unless a.shape == b.shape

        return a.size.zero? || a.eq(b).all?
      end
      return a.to_a == b.to_a if (na && b.is_a?(Array)) || (nb && a.is_a?(Array))

      a == b
    end

    # ---------------------------------------------------------------------
    # Numeric data <-> binary strings

    # Binary data (little endian) for numeric value v of type rrtype: a Numo
    # array, Ruby Array, or scalar.
    def numeric_binary(v, rrtype)
      if rrtype == DT::BOOL
        a = if v.is_a?(Numo::NArray)
              Numo::UInt8.cast(v.is_a?(Numo::Bit) ? v : v.ne(0))
            else
              Numo::UInt8.cast(Array(v).flatten.map { |x| bool_value(x) ? 1 : 0 })
            end
        return a.to_binary
      end
      cls = NUMO[rrtype]
      a = if v.is_a?(cls)
            v
          elsif v.is_a?(Numo::NArray)
            check_numo_cast(v, rrtype)
            cls.cast(v)
          else
            arr = v.is_a?(Array) ? v.flatten : [v]
            check_ruby_numbers(arr, rrtype)
            cls.cast(arr)
          end
      a.to_binary
    end

    def check_numo_cast(v, rrtype)
      return unless INT_RANGE.key?(rrtype) && (v.is_a?(Numo::DFloat) || v.is_a?(Numo::SFloat) ||
                                               v.is_a?(Numo::DComplex) || v.is_a?(Numo::SComplex))

      raise DataTypeException, "cannot pack a floating point array as #{DT::NAMES[rrtype]}"
    end

    def check_ruby_numbers(arr, rrtype)
      if (range = INT_RANGE[rrtype])
        arr.each do |x|
          raise DataTypeException, "expected an Integer for #{DT::NAMES[rrtype]}, got #{x.class}" unless x.is_a?(Integer)
          raise DataTypeException, "value #{x} out of range for #{DT::NAMES[rrtype]}" unless range.cover?(x)
        end
      elsif rrtype == DT::CDOUBLE || rrtype == DT::CSINGLE
        arr.each { |x| raise DataTypeException, "expected a number, got #{x.class}" unless x.is_a?(Numeric) }
      else
        arr.each do |x|
          raise DataTypeException, "expected a Float for #{DT::NAMES[rrtype]}, got #{x.class}" unless x.is_a?(Numeric) && !x.is_a?(Complex)
        end
      end
    end

    def bool_value(x)
      case x
      when true, false then x
      when Numeric then x != 0
      else raise DataTypeException, "expected true or false, got #{x.class}"
      end
    end

    def binary_scalar(bin, rrtype)
      case rrtype
      when DT::BOOL
        raise DataTypeException, "expected a scalar" unless bin.bytesize == 1

        bin.getbyte(0) != 0
      when DT::CDOUBLE, DT::CSINGLE
        a = bin.unpack(PACK_DIRECTIVE[rrtype])
        raise DataTypeException, "expected a scalar" unless bin.bytesize == (rrtype == DT::CDOUBLE ? 16 : 8)

        Complex(a[0], a[1])
      else
        size = N.rrrb_array_element_size(rrtype)
        raise DataTypeException, "expected a scalar" unless bin.bytesize == size

        bin.unpack1(PACK_DIRECTIVE[rrtype])
      end
    end

    def binary_numo(bin, rrtype, shape = nil)
      if bin.empty?
        cls = rrtype == DT::BOOL ? Numo::Bit : numo_class(rrtype)
        return cls.zeros(*(shape || [0]))
      end
      if rrtype == DT::BOOL
        a = Numo::UInt8.from_binary(bin).ne(0)
        return shape ? a.reshape(*shape) : a
      end
      shape ? NUMO[rrtype].from_binary(bin, shape) : NUMO[rrtype].from_binary(bin)
    end

    # ---------------------------------------------------------------------
    # Elements

    def new_element(name, data)
      if name.is_a?(Integer)
        N.rrrb_new_numbered_element(name, data)
      else
        N.rrrb_new_element(name.to_s, data)
      end
    end

    def null_element(name)
      new_element(name, nil)
    end

    def array_element(name, bin, rrtype)
      if name.is_a?(Integer)
        N.rrrb_new_numbered_element(name, N.rrrb_binary_to_array(bin, rrtype))
      else
        N.rrrb_new_array_element(name.to_s, bin, rrtype)
      end
    end

    def nested_element(name, type, type_name, elements)
      if name.is_a?(Integer)
        N.rrrb_new_numbered_nested_element(name, type, type_name.to_s, elements)
      else
        N.rrrb_new_nested_element(name.to_s, type, type_name.to_s, elements)
      end
    end

    def element_list(elements)
      v = N::Vectorptr_messageelement.new
      elements.each { |e| v.push(e) }
      v
    end

    def nested(el, expected_type)
      return nil if el.ElementType == DT::VOID

      unless el.ElementType == expected_type
        raise DataTypeMismatchException,
              "expected #{type_label(expected_type)} for #{el.ElementName}, got #{type_label(el.ElementType)}"
      end
      N.rrrb_element_nested(el)
    end

    def type_label(t)
      DT.constants.find { |c| DT.const_get(c) == t }&.to_s&.downcase || t.to_s
    end

    def find_element(elements, name)
      elements.each { |e| return e if e.ElementName == name }
      raise MessageElementNotFoundException, "element #{name} not found"
    end

    def elements_by_name(elements)
      h = {}
      elements.each { |e| h[e.ElementName] = e }
      h
    end

    # ---------------------------------------------------------------------
    # Generic pack/unpack

    # Packs value as an element named name (String, or Integer for a numbered
    # element) according to type ti in context ctx (a TypeContext).
    def pack(name, value, ti, ctx)
      if ti.container?
        pack_container(name, value, ti, ctx)
      elsif ti.type == DT::VOID
        null_element(name)
      elsif ti.varvalue?
        pack_varvalue(name, value, ctx)
      elsif ti.numeric?
        pack_numeric(name, value, ti)
      elsif ti.type == DT::STRING
        pack_string(name, value)
      elsif ti.namedtype?
        pack_named(name, value, ti, ctx)
      else
        raise DataTypeException, "cannot pack type #{ti}"
      end
    end

    def unpack(el, ti, ctx)
      if ti.container?
        unpack_container(el, ti, ctx)
      elsif ti.type == DT::VOID
        nil
      elsif ti.varvalue?
        unpack_varvalue(el, ctx)
      elsif ti.numeric?
        unpack_numeric(el, ti)
      elsif ti.type == DT::STRING
        unpack_string(el)
      elsif ti.namedtype?
        unpack_named(el, ti, ctx)
      else
        raise DataTypeException, "cannot unpack type #{ti}"
      end
    end

    # ---- strings

    def pack_string(name, value)
      raise NullValueException, "string must not be nil" if value.nil?
      raise DataTypeException, "expected a String, got #{value.class}" unless value.is_a?(String) || value.is_a?(Symbol)

      s = value.to_s
      s = s.encode(Encoding::UTF_8) unless s.encoding == Encoding::UTF_8 || s.encoding == Encoding::BINARY
      array_element(name, s.b, DT::STRING)
    end

    def unpack_string(el)
      raise NullValueException, "null string" if el.ElementType == DT::VOID
      raise DataTypeMismatchException, "expected a string for #{el.ElementName}" unless el.ElementType == DT::STRING

      N.rrrb_element_binary(el).force_encoding(Encoding::UTF_8)
    end

    # ---- numbers

    def pack_numeric(name, value, ti)
      raise NullValueException, "#{DT::NAMES[ti.type]} value must not be nil" if value.nil?

      t = ti.type
      if ti.array_type == ArrayTypes::NONE
        if value.is_a?(Numo::NArray) || value.is_a?(Array)
          raise DataTypeException, "expected a scalar #{DT::NAMES[t]}" unless value.size == 1

          return array_element(name, numeric_binary(value, t), t)
        end
        return array_element(name, numeric_binary(value, t), t)
      end
      if ti.multidim?
        return pack_multidim(name, value, ti)
      end

      bin = numeric_binary(value, t)
      check_array_length(bin.bytesize / N.rrrb_array_element_size(t), ti)
      array_element(name, bin, t)
    end

    def check_array_length(n, ti)
      c = ti.array_length.empty? ? 0 : ti.array_length[0]
      return if c.zero?

      if ti.array_var_length
        raise DataTypeException, "array #{ti.name} too long (#{n} > #{c})" if n > c
      elsif n != c
        raise DataTypeException, "array #{ti.name} must have length #{c} (got #{n})"
      end
    end

    def unpack_numeric(el, ti)
      t = ti.type
      if ti.multidim?
        return unpack_multidim(el, ti)
      end
      raise NullValueException, "null #{DT::NAMES[t]} value" if el.ElementType == DT::VOID
      unless el.ElementType == t
        raise DataTypeMismatchException,
              "expected #{DT::NAMES[t]} for #{el.ElementName}, got #{type_label(el.ElementType)}"
      end

      bin = N.rrrb_element_binary(el)
      return binary_scalar(bin, t) if ti.array_type == ArrayTypes::NONE

      a = binary_numo(bin, t)
      check_array_length(a.size, ti)
      a
    end

    # Numo array (shape = dims) <-> RR multidimarray (column-major)
    def numo_to_column_major(a)
      a.ndim > 1 ? a.transpose.to_binary : a.to_binary
    end

    def pack_multidim(name, value, ti)
      raise NullValueException, "multidimarray must not be nil" if value.nil?

      t = ti.type
      a = value.is_a?(Numo::NArray) ? value : numo_class(t).cast(value)
      a = numo_class(t).cast(a) unless a.is_a?(numo_class(t)) || t == DT::BOOL
      dims = a.shape
      dims = [1] if dims.empty?
      check_multidim_dims(dims, ti)
      bin = if t == DT::BOOL
              numeric_binary(a.ndim > 1 ? a.transpose.dup : a, t)
            else
              numo_to_column_major(a)
            end
      nested_element(name, DT::MULTIDIMARRAY, "",
                     element_list([array_element("dims", dims.pack("L<*"), DT::UINT32),
                                   array_element("array", bin, t)]))
    end

    def check_multidim_dims(dims, ti)
      return if ti.array_var_length || ti.array_length.empty?
      return if dims == ti.array_length

      raise DataTypeException, "multidimarray #{ti.name} must have dimensions #{ti.array_length.inspect}"
    end

    def unpack_multidim(el, ti)
      l = nested(el, DT::MULTIDIMARRAY)
      raise NullValueException, "null multidimarray" if l.nil?

      unpack_multidim_list(l, ti.type, ti)
    end

    def unpack_multidim_list(l, t, ti = nil)
      els = elements_by_name(l.Elements)
      dims = N.rrrb_element_binary(els.fetch("dims") { raise DataTypeException, "invalid multidimarray" }).unpack("L<*")
      ael = els.fetch("array") { raise DataTypeException, "invalid multidimarray" }
      t ||= ael.ElementType
      raise DataTypeMismatchException, "multidimarray type mismatch" unless ael.ElementType == t

      bin = N.rrrb_element_binary(ael)
      count = dims.reduce(1, :*)
      raise DataTypeException, "multidimarray dims do not match array length" unless count * N.rrrb_array_element_size(t) == bin.bytesize

      check_multidim_dims(dims, ti) if ti
      a = binary_numo(bin, t, dims.reverse)
      dims.size > 1 ? a.transpose : a
    end

    # ---- containers

    def pack_container(name, value, ti, ctx)
      return null_element(name) if value.nil?

      inner = ti.remove_container
      case ti.container_type
      when ContainerTypes::MAP_INT32
        raise DataTypeException, "expected a Hash for #{ti.name}" unless value.is_a?(Hash)

        els = value.map do |k, v|
          raise DataTypeException, "map keys must be Integer" unless k.is_a?(Integer)

          pack(k, v, inner, ctx)
        end
        nested_element(name, DT::VECTOR, "", element_list(els))
      when ContainerTypes::MAP_STRING
        raise DataTypeException, "expected a Hash for #{ti.name}" unless value.is_a?(Hash)

        els = value.map { |k, v| pack(k.to_s, v, inner, ctx) }
        nested_element(name, DT::DICTIONARY, "", element_list(els))
      when ContainerTypes::LIST
        raise DataTypeException, "expected an Array for #{ti.name}" unless value.respond_to?(:each_with_index)

        els = value.each_with_index.map { |v, i| pack(i, v, inner, ctx) }
        nested_element(name, DT::LIST, "", element_list(els))
      else
        raise DataTypeException, "invalid container type"
      end
    end

    def unpack_container(el, ti, ctx)
      inner = ti.remove_container
      case ti.container_type
      when ContainerTypes::MAP_INT32
        l = nested(el, DT::VECTOR)
        return nil if l.nil?

        h = {}
        l.Elements.each { |e| h[N.rrrb_element_number(e)] = unpack(e, inner, ctx) }
        h
      when ContainerTypes::MAP_STRING
        l = nested(el, DT::DICTIONARY)
        return nil if l.nil?

        h = {}
        l.Elements.each { |e| h[e.ElementName] = unpack(e, inner, ctx) }
        h
      when ContainerTypes::LIST
        l = nested(el, DT::LIST)
        return nil if l.nil?

        l.Elements.each_with_index.map do |e, i|
          raise DataTypeException, "invalid list format" unless N.rrrb_element_number(e) == i

          unpack(e, inner, ctx)
        end
      else
        raise DataTypeException, "invalid container type"
      end
    end

    # ---- named types

    def pack_named(name, value, ti, ctx)
      entry = ctx.resolve(ti)
      case entry.kind
      when :structure
        raise DataTypeException, "structure #{ti.name} cannot be an array" if ti.array_type != ArrayTypes::NONE

        pack_structure(name, value, entry, ctx)
      when :enum
        raise DataTypeException, "enum #{ti.name} cannot be an array" if ti.array_type != ArrayTypes::NONE

        pack_enum(name, value, entry)
      when :pod
        pack_pod_value(name, value, ti, entry, ctx)
      when :namedarray
        pack_namedarray_value(name, value, ti, entry)
      else
        raise DataTypeException, "cannot pack #{entry.qualified_name} (#{entry.kind})"
      end
    end

    def unpack_named(el, ti, ctx)
      entry = ctx.resolve(ti)
      case entry.kind
      when :structure then unpack_structure(el, entry, ctx)
      when :enum then unpack_enum(el)
      when :pod then unpack_pod_value(el, ti, entry, ctx)
      when :namedarray then unpack_namedarray_value(el, ti, entry)
      else raise DataTypeException, "cannot unpack #{entry.qualified_name} (#{entry.kind})"
      end
    end

    def pack_enum(name, value, entry)
      raise NullValueException, "enum value must not be nil" if value.nil?

      v = if value.is_a?(Symbol) || value.is_a?(String)
            entry.values.fetch(value.to_s) { raise InvalidArgumentException, "unknown #{entry.qualified_name} value #{value}" }
          else
            Integer(value)
          end
      array_element(name, [v].pack("l<"), DT::INT32)
    end

    def unpack_enum(el)
      raise NullValueException, "null enum value" if el.ElementType == DT::VOID
      raise DataTypeMismatchException, "expected an enum (int32) value" unless el.ElementType == DT::INT32

      binary_scalar(N.rrrb_element_binary(el), DT::INT32)
    end

    # Field value of a structure, pod or namedarray value given as an object or Hash
    def field_value(obj, name)
      if obj.is_a?(Hash)
        return obj[name] if obj.key?(name)

        return obj[name.to_sym]
      end
      obj.public_send(name)
    end

    def check_rr_type(value, entry)
      return unless value.respond_to?(:rr_type) && !value.is_a?(Hash)

      t = value.rr_type
      return if t == entry.qualified_name

      raise DataTypeMismatchException, "expected #{entry.qualified_name}, got #{t}"
    end

    # -- structures

    def pack_structure(name, value, entry, ctx)
      return null_element(name) if value.nil?

      check_rr_type(value, entry)
      els = entry.fields.map { |f| pack(f.name, field_value(value, f.name), f.type, ctx) }
      nested_element(name, DT::STRUCTURE, entry.qualified_name, element_list(els))
    end

    def unpack_structure(el, entry, ctx)
      l = nested(el, DT::STRUCTURE)
      return nil if l.nil?

      unpack_structure_list(l, entry, ctx)
    end

    def unpack_structure_list(l, entry, ctx)
      unless l.TypeName == entry.qualified_name
        raise DataTypeMismatchException, "expected #{entry.qualified_name}, got #{l.TypeName}"
      end

      els = elements_by_name(l.Elements)
      obj = entry.value_class.allocate
      entry.fields.each do |f|
        e = els.fetch(f.name) { raise MessageElementNotFoundException, "field #{f.name} not found" }
        obj.instance_variable_set(:"@#{f.name}", unpack(e, f.type, ctx))
      end
      obj
    end

    # -- pods

    def pack_pod_value(name, value, ti, entry, ctx)
      raise NullValueException, "pod value must not be nil" if value.nil?

      case ti.array_type
      when ArrayTypes::NONE
        nested_element(name, DT::POD_ARRAY, entry.qualified_name, element_list([pack_pod(0, value, entry, ctx)]))
      when ArrayTypes::ARRAY
        arr = value.is_a?(Array) ? value : [value]
        check_array_length(arr.size, ti)
        pack_pod_array(name, arr, entry, ctx)
      else
        pack_pod_multidim(name, value, ti, entry, ctx)
      end
    end

    def pack_pod_array(name, arr, entry, ctx)
      els = arr.each_with_index.map { |v, i| pack_pod(i, v, entry, ctx) }
      nested_element(name, DT::POD_ARRAY, entry.qualified_name, element_list(els))
    end

    def pack_pod_multidim(name, value, ti, entry, ctx)
      raise DataTypeException, "expected a PodMultiDimArray" unless value.is_a?(PodMultiDimArray)

      check_multidim_dims(value.dims, ti)
      raise DataTypeException, "pod multidimarray dims do not match array length" unless value.dims.reduce(1, :*) == value.array.size

      nested_element(name, DT::POD_MULTIDIMARRAY, entry.qualified_name,
                     element_list([array_element("dims", value.dims.pack("L<*"), DT::UINT32),
                                   pack_pod_array("array", value.array, entry, ctx)]))
    end

    # One pod as a numbered element of a pod array
    def pack_pod(index, value, entry, ctx)
      check_rr_type(value, entry)
      els = entry.fields.map { |f| pack_pod_field(f, field_value(value, f.name), ctx) }
      nested_element(index, DT::POD, "", element_list(els))
    end

    def pack_pod_field(f, v, ctx)
      t = f.type
      if t.numeric?
        if t.multidim?
          a = v.is_a?(Numo::NArray) ? v : numo_class(t.type).cast(v)
          raise DataTypeException, "pod field #{f.name} must have dimensions #{t.array_length.inspect}" unless a.shape == t.array_length

          return array_element(f.name, t.type == DT::BOOL ? numeric_binary(a.ndim > 1 ? a.transpose.dup : a, t.type) : numo_to_column_major(a), t.type)
        end
        return pack_numeric(f.name, v, t)
      end
      raise DataTypeException, "invalid pod field type #{t}" unless t.namedtype?

      e = ctx.resolve(t)
      case e.kind
      when :pod
        arr = if t.array_type == ArrayTypes::NONE then [v]
              elsif v.is_a?(PodMultiDimArray) then v.array
              else v
              end
        raise NullValueException, "pod field #{f.name} must not be nil" if arr.nil?

        check_pod_field_count(arr.size, f) if t.array_type != ArrayTypes::NONE
        pack_pod_array(f.name, arr, e, ctx)
      when :namedarray
        return pack_namedarray_value(f.name, v, t, e) unless t.multidim?

        # fixed multidim namedarray fields of pods are flat namedarray arrays (column-major), as in the C++ PodStub
        raise NullValueException, "pod field #{f.name} must not be nil" if v.nil?

        data = e.namedarray_layout.array_data(v, e)
        check_pod_field_count(data.size / e.namedarray_layout.count, f)
        pack_namedarray_data(f.name, data, e)
      when :enum
        pack_enum(f.name, v, e)
      else
        raise DataTypeException, "invalid pod field type #{t}"
      end
    end

    def unpack_pod_value(el, ti, entry, ctx)
      case ti.array_type
      when ArrayTypes::NONE
        a = unpack_pod_array_el(el, entry, ctx)
        raise DataTypeException, "pod scalar must have length one" unless a.size == 1

        a[0]
      when ArrayTypes::ARRAY
        a = unpack_pod_array_el(el, entry, ctx)
        check_array_length(a.size, ti)
        a
      else
        l = nested(el, DT::POD_MULTIDIMARRAY)
        raise NullValueException, "null pod multidimarray" if l.nil?

        r = unpack_pod_multidim_list(l, entry, ctx)
        check_multidim_dims(r.dims, ti)
        r
      end
    end

    def unpack_pod_array_el(el, entry, ctx)
      l = nested(el, DT::POD_ARRAY)
      raise NullValueException, "null pod array" if l.nil?

      unpack_pod_array_list(l, entry, ctx)
    end

    def unpack_pod_array_list(l, entry, ctx)
      raise DataTypeMismatchException, "expected #{entry.qualified_name}, got #{l.TypeName}" unless l.TypeName == entry.qualified_name

      l.Elements.each_with_index.map do |e, i|
        raise DataTypeException, "invalid pod array format" unless N.rrrb_element_number(e) == i

        pl = nested(e, DT::POD)
        raise NullValueException, "null pod" if pl.nil?

        unpack_pod(pl, entry, ctx)
      end
    end

    def unpack_pod_multidim_list(l, entry, ctx)
      raise DataTypeMismatchException, "expected #{entry.qualified_name}, got #{l.TypeName}" unless l.TypeName == entry.qualified_name

      els = elements_by_name(l.Elements)
      dims = N.rrrb_element_binary(els.fetch("dims")).unpack("L<*")
      arr = unpack_pod_array_el(els.fetch("array"), entry, ctx)
      raise DataTypeException, "pod multidimarray dims do not match array length" unless dims.reduce(1, :*) == arr.size

      PodMultiDimArray.new(dims, arr)
    end

    def unpack_pod(pl, entry, ctx)
      els = elements_by_name(pl.Elements)
      obj = entry.value_class.allocate
      entry.fields.each do |f|
        e = els.fetch(f.name) { raise MessageElementNotFoundException, "pod field #{f.name} not found" }
        obj.instance_variable_set(:"@#{f.name}", unpack_pod_field(f, e, ctx))
      end
      obj
    end

    def unpack_pod_field(f, e, ctx)
      t = f.type
      if t.numeric?
        if t.multidim?
          raise DataTypeMismatchException, "pod field #{f.name} type mismatch" unless e.ElementType == t.type

          bin = N.rrrb_element_binary(e)
          a = binary_numo(bin, t.type, t.array_length.reverse)
          raise DataTypeException, "pod field #{f.name} has the wrong size" unless a.size == t.element_count

          return t.array_length.size > 1 ? a.transpose : a
        end
        return unpack_numeric(e, t)
      end
      en = ctx.resolve(t)
      case en.kind
      when :pod
        a = unpack_pod_array_el(e, en, ctx)
        if t.array_type == ArrayTypes::NONE
          raise DataTypeException, "pod field #{f.name} must have length one" unless a.size == 1

          return a[0]
        end
        check_pod_field_count(a.size, f)
        t.multidim? ? PodMultiDimArray.new(t.array_length.dup, a) : a
      when :namedarray
        return unpack_namedarray_value(e, t, en) unless t.multidim?

        layout = en.namedarray_layout
        data = unpack_namedarray_data(e, en)
        n = data.size / layout.count
        check_pod_field_count(n, f)
        NamedArrayArray.new(en.value_class, layout.rows(data), t.array_length.dup)
      when :enum
        unpack_enum(e)
      else
        raise DataTypeException, "invalid pod field type #{t}"
      end
    end

    # Element count check of a pod or namedarray array field of a pod
    # (fixed multidim fields are flat arrays of all their elements)
    def check_pod_field_count(n, f)
      t = f.type
      return check_array_length(n, t) unless t.multidim?
      return if n == t.element_count

      raise DataTypeException, "pod field #{f.name} must have #{t.element_count} elements (got #{n})"
    end

    # -- namedarrays

    def pack_namedarray_value(name, value, ti, entry)
      raise NullValueException, "namedarray value must not be nil" if value.nil?

      layout = entry.namedarray_layout
      case ti.array_type
      when ArrayTypes::NONE
        data = layout.value_data(value, entry)
        raise DataTypeException, "namedarray scalar must have one element" unless data.size == layout.count

        nested_element(name, DT::NAMEDARRAY_ARRAY, entry.qualified_name,
                       element_list([array_element("array", layout.binary(data), layout.type)]))
      when ArrayTypes::ARRAY
        data = layout.array_data(value, entry)
        check_array_length(data.size / layout.count, ti)
        pack_namedarray_data(name, data, entry)
      else
        raise DataTypeException, "expected a NamedArrayArray" unless value.is_a?(NamedArrayArray)

        dims = value.dims
        check_multidim_dims(dims, ti)
        nested_element(name, DT::NAMEDARRAY_MULTIDIMARRAY, entry.qualified_name,
                       element_list([array_element("dims", dims.pack("L<*"), DT::UINT32),
                                     pack_namedarray_data("array", layout.array_data(value, entry), entry)]))
      end
    end

    def pack_namedarray_data(name, data, entry)
      layout = entry.namedarray_layout
      nested_element(name, DT::NAMEDARRAY_ARRAY, entry.qualified_name,
                     element_list([array_element("array", layout.binary(data), layout.type)]))
    end

    def unpack_namedarray_value(el, ti, entry)
      layout = entry.namedarray_layout
      case ti.array_type
      when ArrayTypes::NONE
        data = unpack_namedarray_data(el, entry)
        raise DataTypeException, "namedarray scalar must have length one" unless data.size == layout.count

        entry.value_class.from_data(data)
      when ArrayTypes::ARRAY
        data = unpack_namedarray_data(el, entry)
        check_array_length(data.size / layout.count, ti)
        NamedArrayArray.new(entry.value_class, layout.rows(data))
      else
        l = nested(el, DT::NAMEDARRAY_MULTIDIMARRAY)
        raise NullValueException, "null namedarray multidimarray" if l.nil?

        r = unpack_namedarray_multidim_list(l, entry)
        check_multidim_dims(r.dims, ti)
        r
      end
    end

    def unpack_namedarray_data(el, entry)
      l = nested(el, DT::NAMEDARRAY_ARRAY)
      raise NullValueException, "null namedarray array" if l.nil?

      unpack_namedarray_list_data(l, entry)
    end

    def unpack_namedarray_list_data(l, entry)
      raise DataTypeMismatchException, "expected #{entry.qualified_name}, got #{l.TypeName}" unless l.TypeName == entry.qualified_name

      layout = entry.namedarray_layout
      ael = find_element(l.Elements, "array")
      raise DataTypeMismatchException, "namedarray element type mismatch" unless ael.ElementType == layout.type

      data = binary_numo(N.rrrb_element_binary(ael), layout.type)
      raise DataTypeException, "invalid namedarray length" unless (data.size % layout.count).zero?

      data
    end

    def unpack_namedarray_multidim_list(l, entry)
      raise DataTypeMismatchException, "expected #{entry.qualified_name}, got #{l.TypeName}" unless l.TypeName == entry.qualified_name

      layout = entry.namedarray_layout
      els = elements_by_name(l.Elements)
      dims = N.rrrb_element_binary(els.fetch("dims")).unpack("L<*")
      data = unpack_namedarray_data(els.fetch("array"), entry)
      n = data.size / layout.count
      raise DataTypeException, "namedarray multidimarray dims do not match array length" unless dims.reduce(1, :*) == n

      NamedArrayArray.new(entry.value_class, layout.rows(data), dims)
    end

    # ---------------------------------------------------------------------
    # varvalue

    def pack_varvalue(name, value, ctx = nil)
      return null_element(name) if value.nil?

      if value.is_a?(VarValue)
        return null_element(name) if value.data.nil?

        ti = TypeInfo.from_type_string(value.datatype)
        return pack(name, value.data, ti, ctx || RobotRaconteur.node_type_context)
      end
      ti = infer_varvalue_type(value)
      pack(name, value, ti, ctx || RobotRaconteur.node_type_context)
    end

    # robdef type of a plain Ruby value packed as varvalue
    def infer_varvalue_type(v)
      ts = case v
           when String then "string"
           when Numo::NArray
             base = DT::NAMES[rr_type_of_numo(v)]
             v.ndim > 1 ? "#{base}[*]" : "#{base}[]"
           when Float then "double[]"
           when Integer then "int32[]"
           when Complex then "cdouble[]"
           when true, false then "bool[]"
           when Structure then v.rr_type
           when Pod then "#{v.rr_type}[]"
           when NamedArrayValue then "#{v.rr_type}[]"
           when NamedArrayArray then v.dims ? "#{v.rr_type}[*]" : "#{v.rr_type}[]"
           when PodMultiDimArray
             raise DataTypeException, "empty pod multidimarray needs a VarValue" if v.array.empty?

             "#{v.array[0].rr_type}[*]"
           when Hash
             if v.keys.all? { |k| k.is_a?(Integer) } && !v.empty?
               "varvalue{int32}"
             else
               "varvalue{string}"
             end
           when Array
             if !v.empty? && v.all? { |x| x.is_a?(Pod) }
               "#{v[0].rr_type}[]"
             else
               "varvalue{list}"
             end
           else
             raise DataTypeException, "cannot pack #{v.class} as varvalue; use RobotRaconteur::VarValue"
           end
      TypeInfo.from_type_string(ts)
    end

    # Unpacks a varvalue element to a VarValue (nil for a null element).
    def unpack_varvalue(el, ctx = nil)
      ctx ||= RobotRaconteur.node_type_context
      et = el.ElementType
      return nil if et == DT::VOID

      if DT.numeric?(et)
        return VarValue.new(binary_numo(N.rrrb_element_binary(el), et), "#{DT::NAMES[et]}[]")
      end

      case et
      when DT::STRING
        VarValue.new(unpack_string(el), "string")
      when DT::MULTIDIMARRAY
        l = N.rrrb_element_nested(el)
        a = unpack_multidim_list(l, nil)
        VarValue.new(a, "#{DT::NAMES[rr_type_of_numo(a)]}[*]")
      when DT::STRUCTURE
        l = N.rrrb_element_nested(el)
        entry = ctx.resolve(l.TypeName)
        VarValue.new(unpack_structure_list(l, entry, ctx), l.TypeName)
      when DT::POD_ARRAY
        l = N.rrrb_element_nested(el)
        entry = ctx.resolve(l.TypeName)
        VarValue.new(unpack_pod_array_list(l, entry, ctx), "#{l.TypeName}[]")
      when DT::POD_MULTIDIMARRAY
        l = N.rrrb_element_nested(el)
        entry = ctx.resolve(l.TypeName)
        VarValue.new(unpack_pod_multidim_list(l, entry, ctx), "#{l.TypeName}[*]")
      when DT::NAMEDARRAY_ARRAY
        l = N.rrrb_element_nested(el)
        entry = ctx.resolve(l.TypeName)
        data = unpack_namedarray_list_data(l, entry)
        VarValue.new(NamedArrayArray.new(entry.value_class, entry.namedarray_layout.rows(data)),
                     "#{l.TypeName}[]")
      when DT::NAMEDARRAY_MULTIDIMARRAY
        l = N.rrrb_element_nested(el)
        entry = ctx.resolve(l.TypeName)
        VarValue.new(unpack_namedarray_multidim_list(l, entry), "#{l.TypeName}[*]")
      when DT::VECTOR
        VarValue.new(unpack_container(el, VARVALUE_TYPE.with(container_type: ContainerTypes::MAP_INT32), ctx),
                     "varvalue{int32}")
      when DT::DICTIONARY
        VarValue.new(unpack_container(el, VARVALUE_TYPE.with(container_type: ContainerTypes::MAP_STRING), ctx),
                     "varvalue{string}")
      when DT::LIST
        VarValue.new(unpack_container(el, VARVALUE_TYPE.with(container_type: ContainerTypes::LIST), ctx),
                     "varvalue{list}")
      else
        raise DataTypeException, "invalid varvalue data type #{type_label(et)}"
      end
    end
  end
end
