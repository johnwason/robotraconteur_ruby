# frozen_string_literal: true

module RobotRaconteur
  # Data type codes (DataTypes), from the native module.
  module DataTypes
    Native.constants.each do |c|
      s = c.to_s
      next unless s.start_with?("DataTypes_")

      v = Native.const_get(c)
      next unless v.is_a?(Integer)

      const_set(s.sub("DataTypes_", "").sub(/_t\z/, "").upcase, v)
    end

    NUMERIC = [DOUBLE, SINGLE, INT8, UINT8, INT16, UINT16, INT32, UINT32, INT64, UINT64,
               CDOUBLE, CSINGLE, BOOL].freeze

    NAMES = {
      DOUBLE => "double", SINGLE => "single", INT8 => "int8", UINT8 => "uint8", INT16 => "int16",
      UINT16 => "uint16", INT32 => "int32", UINT32 => "uint32", INT64 => "int64", UINT64 => "uint64",
      CDOUBLE => "cdouble", CSINGLE => "csingle", BOOL => "bool", STRING => "string", VOID => "void",
      VARVALUE => "varvalue"
    }.freeze

    def self.numeric?(t)
      NUMERIC.include?(t)
    end
  end

  module ArrayTypes
    NONE = Native::DataTypes_ArrayTypes_none
    ARRAY = Native::DataTypes_ArrayTypes_array
    MULTIDIM = Native::DataTypes_ArrayTypes_multidimarray
  end

  module ContainerTypes
    NONE = Native::DataTypes_ContainerTypes_none
    LIST = Native::DataTypes_ContainerTypes_list
    MAP_INT32 = Native::DataTypes_ContainerTypes_map_int32
    MAP_STRING = Native::DataTypes_ContainerTypes_map_string
    GENERATOR = Native::DataTypes_ContainerTypes_generator
  end

  # A robdef type (TypeDefinition), as plain Ruby data. service_name is the
  # service definition the type appears in (to resolve unqualified names).
  class TypeInfo
    attr_reader :name, :type, :type_string, :array_type, :array_var_length, :array_length,
                :container_type, :service_name

    def initialize(name:, type:, type_string: "", array_type: ArrayTypes::NONE, array_var_length: false,
                   array_length: [], container_type: ContainerTypes::NONE, service_name: nil)
      @name = name
      @type = type
      @type_string = type_string
      @array_type = array_type
      @array_var_length = array_var_length
      @array_length = array_length.freeze
      @container_type = container_type
      @service_name = service_name
      freeze
    end

    def self.from_swig(td, service_name = nil)
      return nil if td.nil?

      new(name: td.Name, type: td.Type, type_string: td.TypeString, array_type: td.ArrayType,
          array_var_length: td.ArrayVarLength, array_length: td.ArrayLength.to_a,
          container_type: td.ContainerType, service_name: service_name)
    end

    # Parses a robdef type declaration such as "double[] value" or
    # "com.example.S{list} value".
    def self.parse(decl, service_name = nil)
      td = Native::TypeDefinition.new
      td.FromString(decl)
      from_swig(td, service_name)
    end

    # A type made from a varvalue type string ("double[]", "string{list}", ...)
    def self.from_type_string(type_string, name = "value")
      parse("#{type_string} #{name}")
    end

    def with(**kw)
      h = { name: @name, type: @type, type_string: @type_string, array_type: @array_type,
            array_var_length: @array_var_length, array_length: @array_length,
            container_type: @container_type, service_name: @service_name }
      TypeInfo.new(**h.merge(kw))
    end

    def remove_container
      with(container_type: ContainerTypes::NONE)
    end

    def remove_array
      with(array_type: ArrayTypes::NONE, array_var_length: false, array_length: [])
    end

    def void?
      @type == DataTypes::VOID && @container_type == ContainerTypes::NONE
    end

    def numeric?
      DataTypes.numeric?(@type)
    end

    def namedtype?
      @type == DataTypes::NAMEDTYPE
    end

    def varvalue?
      @type == DataTypes::VARVALUE
    end

    def container?
      @container_type != ContainerTypes::NONE
    end

    def array?
      @array_type == ArrayTypes::ARRAY
    end

    def multidim?
      @array_type == ArrayTypes::MULTIDIM
    end

    def element_count
      @array_length.reduce(1, :*)
    end

    # robdef spelling ("double[3]", "string{list}", "com.x.S")
    def to_s
      s = @type == DataTypes::NAMEDTYPE ? @type_string : (DataTypes::NAMES[@type] || @type.to_s)
      if array?
        s += if @array_length.empty? || @array_length[0].zero?
               "[]"
             else
               "[#{@array_length[0]}#{@array_var_length ? '-' : ''}]"
             end
      elsif multidim?
        s += @array_length.empty? || @array_var_length ? "[*]" : "[#{@array_length.join(',')}]"
      end
      case @container_type
      when ContainerTypes::LIST then s += "{list}"
      when ContainerTypes::MAP_INT32 then s += "{int32}"
      when ContainerTypes::MAP_STRING then s += "{string}"
      when ContainerTypes::GENERATOR then s += "{generator}"
      end
      s
    end
  end

  # A member of an object type, or a field of a structure, pod or namedarray.
  class MemberInfo
    attr_reader :kind, :name, :type, :params, :return_type, :modifiers, :object_type,
                :objref_array_type, :objref_container_type, :swig

    def initialize(kind:, name:, swig:, type: nil, params: [], return_type: nil, modifiers: [],
                   object_type: nil, objref_array_type: nil, objref_container_type: nil)
      @kind = kind
      @name = name
      @type = type
      @params = params
      @return_type = return_type
      @modifiers = modifiers
      @object_type = object_type
      @objref_array_type = objref_array_type
      @objref_container_type = objref_container_type
      @swig = swig
    end

    def readonly?
      @modifiers.include?("readonly")
    end

    def writeonly?
      @modifiers.include?("writeonly")
    end

    def generator?
      @kind == :function &&
        ((@return_type && @return_type.container_type == ContainerTypes::GENERATOR) ||
         (!@params.empty? && @params.last.container_type == ContainerTypes::GENERATOR))
    end

    # objref with an index (array or map)
    def indexed?
      @kind == :objref &&
        (@objref_array_type != ArrayTypes::NONE || @objref_container_type != ContainerTypes::NONE)
    end
  end

  # A structure, pod, namedarray or object type of a service definition.
  class EntryInfo
    attr_reader :kind, :name, :qualified_name, :members, :service, :swig, :constants, :implements

    def initialize(kind, swig, service)
      @kind = kind
      @swig = swig
      @service = service
      @name = swig.Name
      @qualified_name = "#{service.name}.#{@name}"
      @implements = swig.Implements.to_a
      @members = swig.Members.to_a.map { |m| ServiceInfo.member_info(m, service.name) }
      @members_by_name = @members.to_h { |m| [m.name, m] }
      @constants = swig.Constants.to_a
      @value_class = nil
      @mutex = Mutex.new
    end

    def member(name)
      @members_by_name[name]
    end

    def fields
      @members
    end

    # Ruby class for values of this structure, pod or namedarray type
    def value_class
      @mutex.synchronize { @value_class ||= ValueClasses.create(self) }
    end

    # Element type and count of a namedarray
    def namedarray_layout
      @namedarray_layout ||= NamedArrayLayout.new(self)
    end
  end

  class EnumInfo
    attr_reader :name, :qualified_name, :values

    def initialize(swig, service)
      @name = swig.Name
      @qualified_name = "#{service.name}.#{@name}"
      @values = swig.Values.to_a.to_h { |v| [v.Name, v.Value] }.freeze
    end

    def kind
      :enum
    end
  end

  # Ruby view of a ServiceDefinition
  class ServiceInfo
    attr_reader :name, :swig, :entries, :enums, :usings, :exceptions, :imports, :def_string

    def initialize(swig, context)
      @swig = swig
      @context = context
      @name = swig.Name
      @imports = swig.Imports.to_a
      @usings = swig.Using.to_a.to_h { |u| [u.UnqualifiedName, u.QualifiedName] }
      @entries = {}
      [[swig.Structures, :structure], [swig.Pods, :pod], [swig.NamedArrays, :namedarray],
       [swig.Objects, :object]].each do |list, kind|
        list.to_a.each { |e| @entries[e.Name] = EntryInfo.new(kind, e, self) }
      end
      @enums = swig.Enums.to_a.to_h { |e| [e.Name, EnumInfo.new(e, self)] }
      @exceptions = swig.Exceptions.to_a.map { |e| "#{@name}.#{e.Name}" }
      @def_string = swig.ToString
    end

    attr_reader :context

    def entry(name)
      @entries[name] || @enums[name]
    end

    # Qualified name of a (possibly unqualified) type name used in this service
    def qualify(type_string)
      return type_string if type_string.include?(".")

      @usings[type_string] || "#{@name}.#{type_string}"
    end

    # Numeric value of the constants of the service, as Ruby values
    def constants
      @constants ||= ServiceInfo.constants_hash(@swig.Constants.to_a, self)
    end

    def self.constants_hash(consts, service)
      h = {}
      consts.each do |c|
        t = TypeInfo.from_swig(c.Type, service.name)
        h[c.Name] = parse_constant(c, t, consts)
      end
      service.enums.each_value { |e| h[e.name] = e.values }
      h
    end

    def self.parse_constant(c, t, consts)
      v = c.Value
      if t.type == DataTypes::STRING
        c.ValueToString
      elsif t.numeric? && t.array?
        v.strip.delete_prefix("{").delete_suffix("}").split(",").map { |x| parse_number(x.strip, t.type) }
          .then { |a| Pack.numo_class(t.type).cast(a) }
      elsif t.numeric?
        parse_number(v.strip, t.type)
      elsif t.namedtype?
        # struct constant: field name -> referenced constant
        c.ValueToStructFields.to_a.to_h do |f|
          ref = consts.find { |x| x.Name == f.ConstantRefName }
          [f.Name, ref ? parse_constant(ref, TypeInfo.from_swig(ref.Type), consts) : nil]
        end
      else
        v
      end
    end

    def self.parse_number(s, type)
      case type
      when DataTypes::DOUBLE, DataTypes::SINGLE then Float(s)
      when DataTypes::BOOL then !(s == "0" || s == "false")
      else
        s.match?(/\A[-+]?0x/i) ? Integer(s, 16) : Integer(s)
      end
    end

    def self.member_info(m, service_name)
      mods = m.Modifiers.to_a
      if (p = Native::MemberDefinitionUtil.ToProperty(m))
        MemberInfo.new(kind: :property, name: p.Name, type: TypeInfo.from_swig(p.Type, service_name),
                       modifiers: mods, swig: p)
      elsif (f = Native::MemberDefinitionUtil.ToFunction(m))
        MemberInfo.new(kind: :function, name: f.Name, return_type: TypeInfo.from_swig(f.ReturnType, service_name),
                       params: f.Parameters.to_a.map { |x| TypeInfo.from_swig(x, service_name) },
                       modifiers: mods, swig: f)
      elsif (e = Native::MemberDefinitionUtil.ToEvent(m))
        MemberInfo.new(kind: :event, name: e.Name,
                       params: e.Parameters.to_a.map { |x| TypeInfo.from_swig(x, service_name) },
                       modifiers: mods, swig: e)
      elsif (o = Native::MemberDefinitionUtil.ToObjRef(m))
        MemberInfo.new(kind: :objref, name: o.Name, object_type: o.ObjectType, objref_array_type: o.ArrayType,
                       objref_container_type: o.ContainerType, modifiers: mods, swig: o)
      elsif (pi = Native::MemberDefinitionUtil.ToPipe(m))
        MemberInfo.new(kind: :pipe, name: pi.Name, type: TypeInfo.from_swig(pi.Type, service_name),
                       modifiers: mods, swig: pi)
      elsif (cb = Native::MemberDefinitionUtil.ToCallback(m))
        MemberInfo.new(kind: :callback, name: cb.Name, return_type: TypeInfo.from_swig(cb.ReturnType, service_name),
                       params: cb.Parameters.to_a.map { |x| TypeInfo.from_swig(x, service_name) },
                       modifiers: mods, swig: cb)
      elsif (w = Native::MemberDefinitionUtil.ToWire(m))
        MemberInfo.new(kind: :wire, name: w.Name, type: TypeInfo.from_swig(w.Type, service_name),
                       modifiers: mods, swig: w)
      elsif (me = Native::MemberDefinitionUtil.ToMemory(m))
        MemberInfo.new(kind: :memory, name: me.Name, type: TypeInfo.from_swig(me.Type, service_name),
                       modifiers: mods, swig: me)
      else
        raise ServiceDefinitionException, "unknown member type of #{m.Name}"
      end
    end
  end

  # The service definitions visible in one place: the types registered in the
  # node (services, and clients using local types), or the types pulled from a
  # service by a client connection.
  class TypeContext
    attr_reader :node

    # node: native RobotRaconteurNode; stub: native WrappedServiceStub of a
    # client connection (pulled types), or nil for the node's own types.
    def initialize(node, stub = nil)
      @node = node
      @stub = stub
      @services = {}
      @mutex = Mutex.new
    end

    def client?
      !@stub.nil?
    end

    def service(name)
      s = @mutex.synchronize { @services[name] }
      return s if s

      swig = if @stub
               begin
                 @node.GetPulledServiceType(@stub, name)
               rescue RobotRaconteurException
                 @node.GetServiceType(name)
               end
             else
               @node.GetServiceType(name)
             end
      s = ServiceInfo.new(swig, self)
      @mutex.synchronize { @services[name] ||= s }
    end

    # Resolves a named type (TypeInfo with type NAMEDTYPE, or a type string
    # and the service it is used in) to its EntryInfo or EnumInfo.
    def resolve(type_or_string, service_name = nil)
      if type_or_string.is_a?(TypeInfo)
        ts = type_or_string.type_string
        service_name ||= type_or_string.service_name
      else
        ts = type_or_string
      end
      qualified = if ts.include?(".") || service_name.nil?
                    ts
                  else
                    service(service_name).qualify(ts)
                  end
      svc, _, short = qualified.rpartition(".")
      raise ServiceDefinitionException, "unqualified type name #{ts}" if svc.empty?

      e = service(svc).entry(short)
      raise ServiceDefinitionException, "unknown type #{qualified}" if e.nil?

      e
    end

    def resolve_entry(qualified)
      resolve(qualified)
    end

    def value_class(qualified)
      resolve(qualified).value_class
    end

    # Invalidates cached definitions (after registering new service types)
    def clear
      @mutex.synchronize { @services.clear }
    end
  end
end
