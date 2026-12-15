# frozen_string_literal: true

module RobotRaconteur
  # Shared behavior of structure and pod values: plain field attributes,
  # defaults from the robdef, value equality.
  module FieldValue
    module ClassMethods
      attr_reader :rr_type, :rr_fields, :entry

      def inspect
        "#<RobotRaconteur #{entry.kind} #{rr_type}>"
      end

      def to_s
        inspect
      end
    end

    def self.included(base)
      base.extend(ClassMethods)
    end

    def initialize(**fields)
      e = self.class.entry
      self.class.rr_fields.each { |f| instance_variable_set(:"@#{f.name}", ValueClasses.default_field(f, e)) }
      fields.each { |k, v| public_send(:"#{k}=", v) }
    end

    def rr_type
      self.class.rr_type
    end

    def to_h
      self.class.rr_fields.to_h { |f| [f.name.to_sym, instance_variable_get(:"@#{f.name}")] }
    end

    def ==(other)
      other.class == self.class &&
        self.class.rr_fields.all? do |f|
          Pack.values_equal?(instance_variable_get(:"@#{f.name}"), other.instance_variable_get(:"@#{f.name}"))
        end
    end

    def inspect
      "#<#{rr_type} #{to_h.map { |k, v| "#{k}=#{v.inspect}" }.join(', ')}>"
    end
  end

  # Base class of the Ruby classes created for robdef structures. Fields are
  # plain attributes; create values with RobotRaconteurNode#new_structure.
  class Structure
    include FieldValue
  end

  # Base class of the Ruby classes created for robdef pods.
  class Pod
    include FieldValue
  end

  # Element type and layout of a namedarray type
  class NamedArrayLayout
    Field = Struct.new(:name, :offset, :count, :kind, :shape, :entry)

    attr_reader :type, :count, :fields

    def initialize(entry)
      @entry = entry
      @fields = []
      @type = nil
      offset = 0
      entry.fields.each do |f|
        t = f.type
        if t.numeric?
          set_type(t.type)
          n = t.array_type == ArrayTypes::NONE ? 1 : t.element_count
          kind = if t.array_type == ArrayTypes::NONE then :scalar
                 elsif t.multidim? && t.array_length.size > 1 then :multidim
                 else :array
                 end
          @fields << Field.new(f.name, offset, n, kind, t.array_length, nil)
          offset += n
        elsif t.namedtype?
          ne = entry.service.context.resolve(t)
          raise ServiceDefinitionException, "invalid namedarray field #{f.name}" unless ne.kind == :namedarray

          nl = ne.namedarray_layout
          set_type(nl.type)
          if t.array_type == ArrayTypes::NONE
            @fields << Field.new(f.name, offset, nl.count, :namedarray, nil, ne)
            offset += nl.count
          else
            n = t.element_count
            @fields << Field.new(f.name, offset, nl.count * n, :namedarray_array, [n], ne)
            offset += nl.count * n
          end
        else
          raise ServiceDefinitionException, "invalid namedarray field #{f.name}"
        end
      end
      @count = offset
      @by_name = @fields.to_h { |x| [x.name, x] }
    end

    def set_type(t)
      if @type && @type != t
        raise ServiceDefinitionException, "namedarray #{@entry.qualified_name} fields must all have the same numeric type"
      end

      @type = t
    end

    def field(name)
      @by_name.fetch(name.to_s) { raise KeyError, "#{@entry.qualified_name} has no field #{name}" }
    end

    def numo_class
      Pack.numo_class(@type)
    end

    def zeros(n = nil)
      n ? numo_class.zeros(n, @count) : numo_class.zeros(@count)
    end

    def binary(data)
      Pack.numeric_binary(data, @type)
    end

    # Flat data as an [n, count] array of rows (Numo cannot reshape empty arrays)
    def rows(data)
      n = data.size / @count
      n.zero? ? zeros(0) : data.reshape(n, @count)
    end

    # Data as a flat array
    def flat(data)
      data.size.zero? ? numo_class.zeros(0) : data.reshape(data.size)
    end

    # Flat Numo data (length count) for a namedarray value
    def value_data(v, entry)
      case v
      when NamedArrayValue
        check_type(v, entry)
        v.to_numo
      when NamedArrayArray
        check_type(v, entry)
        raise DataTypeException, "expected a single namedarray value" unless v.size == 1

        v.data.reshape(@count)
      when Numo::NArray
        numo_class.cast(v).reshape(@count)
      when Array
        numo_class.cast(v).reshape(@count)
      else
        entry.value_class.new(**v.to_h.transform_keys(&:to_sym)).to_numo
      end
    end

    # Flat Numo data (length n*count) for a namedarray array
    def array_data(v, entry)
      case v
      when NamedArrayArray
        check_type(v, entry)
        flat(v.data)
      when NamedArrayValue
        check_type(v, entry)
        v.to_numo
      when Numo::NArray
        a = numo_class.cast(v)
        raise DataTypeException, "namedarray data must be a multiple of #{@count} elements" unless (a.size % @count).zero?

        flat(a)
      when Array
        return numo_class.zeros(0) if v.empty?

        Numo::NArray.concatenate(v.map { |x| value_data(x, entry) }) # rubocop:disable Style/MapIntoArray
      else
        raise DataTypeException, "invalid namedarray array value #{v.class}"
      end
    end

    def check_type(v, entry)
      return if v.rr_type == entry.qualified_name

      raise DataTypeMismatchException, "expected #{entry.qualified_name}, got #{v.rr_type}"
    end
  end

  # Base class of the Ruby classes created for robdef namedarrays. A value
  # is backed by a flat Numo array of the namedarray's element type (to_numo);
  # field accessors read and write that array.
  class NamedArrayValue
    class << self
      attr_reader :rr_type, :layout

      def from_data(data)
        obj = allocate
        obj.instance_variable_set(:@data, data)
        obj
      end

      def zeros
        from_data(layout.zeros)
      end

      def inspect
        "#<RobotRaconteur namedarray #{rr_type}>"
      end
      alias_method :to_s, :inspect
    end

    def initialize(**fields)
      @data = self.class.layout.zeros
      fields.each { |k, v| public_send(:"#{k}=", v) }
    end

    def rr_type
      self.class.rr_type
    end

    def to_numo
      @data
    end

    def to_h
      self.class.layout.fields.to_h { |f| [f.name.to_sym, public_send(f.name)] }
    end

    def ==(other)
      other.is_a?(NamedArrayValue) && other.rr_type == rr_type && Pack.values_equal?(other.to_numo, @data)
    end

    def inspect
      "#<#{rr_type} #{to_h.map { |k, v| "#{k}=#{v.inspect}" }.join(', ')}>"
    end
  end

  # Array (robdef T[]) or multi-dimensional array (T[*]) of namedarray
  # values: data is a Numo array of shape [n, element count], one row per
  # value (in column-major order of dims for T[*]).
  class NamedArrayArray
    include Enumerable

    attr_reader :value_class, :data, :dims

    def initialize(value_class, data, dims = nil)
      @value_class = value_class
      @data = data
      @dims = dims&.to_a
    end

    # n zero values (or a multi-dimensional array with dims)
    def self.zeros(value_class, n_or_dims)
      dims = n_or_dims.is_a?(Array) ? n_or_dims : nil
      n = dims ? dims.reduce(1, :*) : n_or_dims
      new(value_class, value_class.layout.zeros(n), dims)
    end

    def rr_type
      @value_class.rr_type
    end

    def size
      @data.shape[0]
    end
    alias length size

    def [](*idx)
      @value_class.from_data(@data[row(idx), true])
    end

    def []=(*idx, value)
      @data[row(idx), true] = @value_class.layout.value_data(value, @value_class.entry)
    end

    def each
      return to_enum(:each) unless block_given?

      size.times { |i| yield @value_class.from_data(@data[i, true]) }
    end

    # Numo view of one field over all values ([n] for scalar fields)
    def field(name)
      f = @value_class.layout.field(name)
      f.count == 1 ? @data[true, f.offset] : @data[true, f.offset...(f.offset + f.count)]
    end

    def ==(other)
      other.is_a?(NamedArrayArray) && other.rr_type == rr_type && other.dims == @dims &&
        Pack.values_equal?(other.data, @data)
    end

    def inspect
      "#<RobotRaconteur::NamedArrayArray #{rr_type}#{@dims ? @dims.inspect : "[#{size}]"}>"
    end

    def method_missing(name, *args)
      return field(name) if args.empty? && @value_class.layout.fields.any? { |f| f.name == name.to_s }

      super
    end

    def respond_to_missing?(name, include_private = false)
      @value_class.layout.fields.any? { |f| f.name == name.to_s } || super
    end

    private

    def row(idx)
      if idx.size == 1 && @dims.nil?
        i = idx[0]
        raise IndexError, "index #{i} out of range" unless i.between?(-size, size - 1)

        return i
      end
      raise ArgumentError, "multi-dimensional index needs dims" if @dims.nil?

      Pack.column_major_index(@dims, idx)
    end
  end

  # Creates the Ruby classes for structures, pods and namedarrays
  module ValueClasses
    module_function

    def create(entry)
      case entry.kind
      when :structure then create_structure(entry, Structure)
      when :pod then create_structure(entry, Pod)
      when :namedarray then create_namedarray(entry)
      else raise ServiceDefinitionException, "#{entry.qualified_name} is not a value type"
      end
    end

    def create_structure(entry, base)
      fields = entry.fields
      qname = entry.qualified_name
      cls = Class.new(base)
      cls.instance_variable_set(:@rr_type, qname)
      cls.instance_variable_set(:@rr_fields, fields)
      cls.instance_variable_set(:@entry, entry)
      fields.each { |f| cls.send(:attr_accessor, f.name) }
      cls
    end

    def create_namedarray(entry)
      layout = entry.namedarray_layout
      cls = Class.new(NamedArrayValue)
      cls.instance_variable_set(:@rr_type, entry.qualified_name)
      cls.instance_variable_set(:@layout, layout)
      cls.instance_variable_set(:@entry, entry)
      cls.singleton_class.send(:attr_reader, :entry)
      layout.fields.each { |f| define_namedarray_field(cls, f) }
      cls
    end

    def define_namedarray_field(cls, f)
      off = f.offset
      n = f.count
      range = off...(off + n)
      case f.kind
      when :scalar
        cls.define_method(f.name) { @data[off] }
        cls.define_method(:"#{f.name}=") { |v| @data[off] = v }
      when :array
        cls.define_method(f.name) { @data[range] }
        cls.define_method(:"#{f.name}=") do |v|
          a = self.class.layout.numo_class.cast(v)
          raise DataTypeException, "#{f.name} must have #{n} elements" unless a.size == n

          @data[range] = a.reshape(n)
        end
      when :multidim
        shape = f.shape
        cls.define_method(f.name) { @data[range].reshape(*shape.reverse).transpose }
        cls.define_method(:"#{f.name}=") do |v|
          a = self.class.layout.numo_class.cast(v)
          raise DataTypeException, "#{f.name} must have shape #{shape.inspect}" unless a.shape == shape

          @data[range] = a.transpose.reshape(n)
        end
      when :namedarray
        ne = f.entry
        cls.define_method(f.name) { ne.value_class.from_data(@data[range]) }
        cls.define_method(:"#{f.name}=") { |v| @data[range] = ne.namedarray_layout.value_data(v, ne) }
      when :namedarray_array
        ne = f.entry
        cnt = f.shape[0]
        cls.define_method(f.name) do
          NamedArrayArray.new(ne.value_class, @data[range].reshape(cnt, ne.namedarray_layout.count))
        end
        cls.define_method(:"#{f.name}=") { |v| @data[range] = ne.namedarray_layout.array_data(v, ne) }
      end
    end

    # Default value of a structure or pod field: numbers are zero,
    # fixed-size arrays are zero arrays, strings are "", pods and
    # namedarrays are zero values, structures and containers are nil.
    def default_field(f, entry)
      t = f.type
      return nil if t.container?
      return default_numeric(t) if t.numeric?
      return "" if t.type == DataTypes::STRING
      return nil unless t.namedtype?

      ne = entry.service.context.resolve(t)
      # fields of pods cannot be null: variable length arrays start empty
      in_pod = entry.kind == :pod
      case ne.kind
      when :enum then 0
      when :pod
        return [] if in_pod && t.array_var_length

        default_named(t) { ne.value_class.new }
      when :namedarray
        nc = ne.value_class
        if t.array_type == ArrayTypes::NONE then nc.zeros
        elsif t.array_var_length then in_pod ? NamedArrayArray.zeros(nc, 0) : nil
        elsif t.multidim? then NamedArrayArray.zeros(nc, t.array_length.dup)
        else NamedArrayArray.zeros(nc, t.element_count)
        end
      end
    end

    def default_numeric(t)
      return zero_scalar(t.type) if t.array_type == ArrayTypes::NONE

      cls = Pack.numo_class(t.type)
      if t.multidim?
        t.array_var_length || t.array_length.empty? ? nil : cls.zeros(*t.array_length)
      else
        cls.zeros(t.array_var_length ? 0 : t.element_count)
      end
    end

    def default_named(t)
      return yield if t.array_type == ArrayTypes::NONE
      return nil if t.array_var_length
      return PodMultiDimArray.new(t.array_length.dup, Array.new(t.element_count) { yield }) if t.multidim?

      Array.new(t.element_count) { yield }
    end

    def zero_scalar(t)
      case t
      when DataTypes::DOUBLE, DataTypes::SINGLE then 0.0
      when DataTypes::CDOUBLE, DataTypes::CSINGLE then Complex(0.0, 0.0)
      when DataTypes::BOOL then false
      else 0
      end
    end
  end
end
