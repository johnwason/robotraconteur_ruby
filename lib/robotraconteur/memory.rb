# frozen_string_literal: true

module RobotRaconteur
  # Index helpers for memories
  module MemoryUtil
    module_function

    def check_range(pos, count, length, what)
      return if pos >= 0 && count >= 0 && pos + count <= length

      raise OutOfRangeException, "#{what} range #{pos}+#{count} is outside 0...#{length}"
    end

    # Numo index ranges for an n-D block
    def ranges(pos, count, dims, what)
      unless pos.size == dims.size && count.size == dims.size
        raise InvalidArgumentException, "#{what} needs #{dims.size} dimensions"
      end

      pos.each_with_index.map do |p, i|
        check_range(p, count[i], dims[i], what)
        p...(p + count[i])
      end
    end

    # Calls the block with (index into a, index into b) for every element of
    # an n-D block, both column-major
    def each_block_index(a_dims, a_pos, b_dims, b_pos, count)
      total = count.reduce(1, :*)
      idx = Array.new(count.size, 0)
      total.times do
        ai = Pack.column_major_index(a_dims, idx.each_with_index.map { |x, k| x + a_pos[k] })
        bi = Pack.column_major_index(b_dims, idx.each_with_index.map { |x, k| x + b_pos[k] })
        yield ai, bi
        k = 0
        while k < count.size
          idx[k] += 1
          break if idx[k] < count[k]

          idx[k] = 0
          k += 1
        end
      end
    end

    def column_major_binary(a, rrtype)
      Pack.numeric_binary(a.ndim > 1 ? a.transpose : a, rrtype)
    end

    def u64(v)
      v.to_a.map(&:to_i)
    end
  end

  # ------------------------------------------------------------- service

  # A service memory over a 1-D Numo array (robdef T[] memory)
  class ArrayMemory
    attr_accessor :array

    def initialize(array)
      @array = array
    end

    def length
      @array.size
    end

    # Copies memory[memorypos, count] into buffer[bufferpos, count]
    def read(memorypos, buffer, bufferpos, count)
      MemoryUtil.check_range(memorypos, count, length, "memory")
      MemoryUtil.check_range(bufferpos, count, buffer.size, "buffer")
      buffer[bufferpos...(bufferpos + count)] = @array[memorypos...(memorypos + count)] if count.positive?
    end

    def write(memorypos, buffer, bufferpos, count)
      MemoryUtil.check_range(memorypos, count, length, "memory")
      MemoryUtil.check_range(bufferpos, count, buffer.size, "buffer")
      @array[memorypos...(memorypos + count)] = buffer[bufferpos...(bufferpos + count)] if count.positive?
    end
  end

  # A service memory over an n-D Numo array (robdef T[*] memory)
  class MultiDimArrayMemory
    attr_accessor :array

    def initialize(array)
      @array = array
    end

    def dimensions
      @array.shape
    end

    def dim_count
      @array.ndim
    end

    def read(memorypos, buffer, bufferpos, count)
      m = MemoryUtil.ranges(memorypos, count, dimensions, "memory")
      b = MemoryUtil.ranges(bufferpos, count, buffer.shape, "buffer")
      buffer[*b] = @array[*m] if count.all?(&:positive?)
    end

    def write(memorypos, buffer, bufferpos, count)
      m = MemoryUtil.ranges(memorypos, count, dimensions, "memory")
      b = MemoryUtil.ranges(bufferpos, count, buffer.shape, "buffer")
      @array[*m] = buffer[*b] if count.all?(&:positive?)
    end
  end

  # A service memory over a Ruby Array of pods (robdef pod[] memory)
  class PodArrayMemory
    attr_accessor :array

    def initialize(array)
      @array = array
    end

    def length
      @array.size
    end

    def read(memorypos, buffer, bufferpos, count)
      MemoryUtil.check_range(memorypos, count, length, "memory")
      MemoryUtil.check_range(bufferpos, count, buffer.size, "buffer")
      count.times { |i| buffer[bufferpos + i] = @array[memorypos + i] }
    end

    def write(memorypos, buffer, bufferpos, count)
      MemoryUtil.check_range(memorypos, count, length, "memory")
      MemoryUtil.check_range(bufferpos, count, buffer.size, "buffer")
      count.times { |i| @array[memorypos + i] = buffer[bufferpos + i] }
    end
  end

  # A service memory over a PodMultiDimArray (robdef pod[*] memory)
  class PodMultiDimArrayMemory
    attr_accessor :array

    def initialize(array)
      @array = array
    end

    def dimensions
      @array.dims
    end

    def dim_count
      @array.dims.size
    end

    def read(memorypos, buffer, bufferpos, count)
      MemoryUtil.ranges(memorypos, count, dimensions, "memory")
      MemoryUtil.ranges(bufferpos, count, buffer.dims, "buffer")
      MemoryUtil.each_block_index(dimensions, memorypos, buffer.dims, bufferpos, count) do |mi, bi|
        buffer.array[bi] = @array.array[mi]
      end
    end

    def write(memorypos, buffer, bufferpos, count)
      MemoryUtil.ranges(memorypos, count, dimensions, "memory")
      MemoryUtil.ranges(bufferpos, count, buffer.dims, "buffer")
      MemoryUtil.each_block_index(dimensions, memorypos, buffer.dims, bufferpos, count) do |mi, bi|
        @array.array[mi] = buffer.array[bi]
      end
    end
  end

  # A service memory over a NamedArrayArray (robdef namedarray[] memory)
  class NamedArrayMemory
    attr_accessor :array

    def initialize(array)
      @array = array
    end

    def length
      @array.size
    end

    def read(memorypos, buffer, bufferpos, count)
      MemoryUtil.check_range(memorypos, count, length, "memory")
      MemoryUtil.check_range(bufferpos, count, buffer.size, "buffer")
      return unless count.positive?

      buffer.data[bufferpos...(bufferpos + count), true] = @array.data[memorypos...(memorypos + count), true]
    end

    def write(memorypos, buffer, bufferpos, count)
      MemoryUtil.check_range(memorypos, count, length, "memory")
      MemoryUtil.check_range(bufferpos, count, buffer.size, "buffer")
      return unless count.positive?

      @array.data[memorypos...(memorypos + count), true] = buffer.data[bufferpos...(bufferpos + count), true]
    end
  end

  # A service memory over a multi-dimensional NamedArrayArray (robdef
  # namedarray[*] memory)
  class NamedMultiDimArrayMemory
    attr_accessor :array

    def initialize(array)
      @array = array
    end

    def dimensions
      @array.dims
    end

    def dim_count
      @array.dims.size
    end

    def read(memorypos, buffer, bufferpos, count)
      MemoryUtil.ranges(memorypos, count, dimensions, "memory")
      MemoryUtil.ranges(bufferpos, count, buffer.dims, "buffer")
      MemoryUtil.each_block_index(dimensions, memorypos, buffer.dims, bufferpos, count) do |mi, bi|
        buffer.data[bi, true] = @array.data[mi, true]
      end
    end

    def write(memorypos, buffer, bufferpos, count)
      MemoryUtil.ranges(memorypos, count, dimensions, "memory")
      MemoryUtil.ranges(bufferpos, count, buffer.dims, "buffer")
      MemoryUtil.each_block_index(dimensions, memorypos, buffer.dims, bufferpos, count) do |mi, bi|
        @array.data[mi, true] = buffer.data[bi, true]
      end
    end
  end

  # Directors that serve a service memory object to the core
  class ArrayMemoryDirectorImpl < Native::WrappedArrayMemoryDirector
    def initialize(mem)
      super()
      @mem = mem
    end

    def Length # rubocop:disable Naming/MethodName
      @mem.length
    end

    def Read(memorypos, buffer, bufferpos, count) # rubocop:disable Naming/MethodName
      t = buffer.GetTypeID
      tmp = t == DataTypes::BOOL ? Numo::Bit.zeros(count) : Pack.numo_class(t).zeros(count)
      @mem.read(memorypos, tmp, 0, count)
      raise InvalidOperationException, "unexpected memory buffer" unless bufferpos.zero? && buffer.size == count

      Native.rrrb_array_copy_from_binary(buffer, Pack.numeric_binary(tmp, t))
      nil
    end

    def Write(memorypos, buffer, bufferpos, count) # rubocop:disable Naming/MethodName
      data = Pack.binary_numo(Native.rrrb_array_to_binary(buffer), buffer.GetTypeID)
      @mem.write(memorypos, data, bufferpos, count)
      nil
    end
  end

  class MultiDimArrayMemoryDirectorImpl < Native::WrappedMultiDimArrayMemoryDirector
    def initialize(mem)
      super()
      @mem = mem
    end

    def Dimensions # rubocop:disable Naming/MethodName
      MemoryUtil.u64(@mem.dimensions)
    end

    def DimCount # rubocop:disable Naming/MethodName
      @mem.dim_count
    end

    def Read(p) # rubocop:disable Naming/MethodName
      count = MemoryUtil.u64(p.count)
      arr = p.buffer.Array
      t = arr.GetTypeID
      tmp = t == DataTypes::BOOL ? Numo::Bit.zeros(*count) : Pack.numo_class(t).zeros(*count)
      @mem.read(MemoryUtil.u64(p.memorypos), tmp, Array.new(count.size, 0), count)
      Native.rrrb_array_copy_from_binary(arr, MemoryUtil.column_major_binary(tmp, t))
      nil
    end

    def Write(p) # rubocop:disable Naming/MethodName
      count = MemoryUtil.u64(p.count)
      arr = p.buffer.Array
      data = Pack.binary_numo(Native.rrrb_array_to_binary(arr), arr.GetTypeID, count.reverse)
      data = data.transpose if count.size > 1
      @mem.write(MemoryUtil.u64(p.memorypos), data, MemoryUtil.u64(p.bufferpos), count)
      nil
    end
  end

  class PodArrayMemoryDirectorImpl < Native::WrappedPodArrayMemoryDirector
    def initialize(mem, entry, ctx)
      super()
      @mem = mem
      @entry = entry
      @ctx = ctx
    end

    def Length # rubocop:disable Naming/MethodName
      @mem.length
    end

    def Read(memorypos, bufferpos, count) # rubocop:disable Naming/MethodName, Lint/UnusedMethodArgument
      cls = @entry.value_class
      tmp = Array.new(count) { cls.new }
      @mem.read(memorypos, tmp, 0, count)
      Pack.nested(Pack.pack_pod_array("value", tmp, @entry, @ctx), DataTypes::POD_ARRAY)
    end

    def Write(memorypos, buffer, bufferpos, count) # rubocop:disable Naming/MethodName
      @mem.write(memorypos, Pack.unpack_pod_array_list(buffer, @entry, @ctx), bufferpos, count)
      nil
    end
  end

  class PodMultiDimArrayMemoryDirectorImpl < Native::WrappedPodMultiDimArrayMemoryDirector
    def initialize(mem, type, entry, ctx)
      super()
      @mem = mem
      @type = type
      @entry = entry
      @ctx = ctx
    end

    def Dimensions # rubocop:disable Naming/MethodName
      MemoryUtil.u64(@mem.dimensions)
    end

    def DimCount # rubocop:disable Naming/MethodName
      @mem.dim_count
    end

    def Read(memorypos, bufferpos, count) # rubocop:disable Naming/MethodName, Lint/UnusedMethodArgument
      count = MemoryUtil.u64(count)
      cls = @entry.value_class
      tmp = PodMultiDimArray.new(count, Array.new(count.reduce(1, :*)) { cls.new })
      @mem.read(MemoryUtil.u64(memorypos), tmp, Array.new(count.size, 0), count)
      Pack.nested(Pack.pack_pod_multidim("value", tmp, @type, @entry, @ctx), DataTypes::POD_MULTIDIMARRAY)
    end

    def Write(memorypos, buffer, bufferpos, count) # rubocop:disable Naming/MethodName
      data = Pack.unpack_pod_multidim_list(buffer, @entry, @ctx)
      @mem.write(MemoryUtil.u64(memorypos), data, MemoryUtil.u64(bufferpos), MemoryUtil.u64(count))
      nil
    end
  end

  class NamedArrayMemoryDirectorImpl < Native::WrappedNamedArrayMemoryDirector
    def initialize(mem, entry, ctx)
      super()
      @mem = mem
      @entry = entry
      @ctx = ctx
    end

    def Length # rubocop:disable Naming/MethodName
      @mem.length
    end

    def Read(memorypos, bufferpos, count) # rubocop:disable Naming/MethodName, Lint/UnusedMethodArgument
      tmp = NamedArrayArray.zeros(@entry.value_class, count)
      @mem.read(memorypos, tmp, 0, count)
      Pack.nested(Pack.pack_namedarray_data("value", tmp.data.reshape(tmp.data.size), @entry),
                  DataTypes::NAMEDARRAY_ARRAY)
    end

    def Write(memorypos, buffer, bufferpos, count) # rubocop:disable Naming/MethodName
      data = Pack.unpack_namedarray_list_data(buffer, @entry)
      n = @entry.namedarray_layout.count
      @mem.write(memorypos, NamedArrayArray.new(@entry.value_class, data.reshape(data.size / n, n)), bufferpos, count)
      nil
    end
  end

  class NamedMultiDimArrayMemoryDirectorImpl < Native::WrappedNamedMultiDimArrayMemoryDirector
    def initialize(mem, type, entry, ctx)
      super()
      @mem = mem
      @type = type
      @entry = entry
      @ctx = ctx
    end

    def Dimensions # rubocop:disable Naming/MethodName
      MemoryUtil.u64(@mem.dimensions)
    end

    def DimCount # rubocop:disable Naming/MethodName
      @mem.dim_count
    end

    def Read(memorypos, bufferpos, count) # rubocop:disable Naming/MethodName, Lint/UnusedMethodArgument
      count = MemoryUtil.u64(count)
      tmp = NamedArrayArray.zeros(@entry.value_class, count)
      @mem.read(MemoryUtil.u64(memorypos), tmp, Array.new(count.size, 0), count)
      Pack.nested(Pack.pack_namedarray_value("value", tmp, @type, @entry), DataTypes::NAMEDARRAY_MULTIDIMARRAY)
    end

    def Write(memorypos, buffer, bufferpos, count) # rubocop:disable Naming/MethodName
      data = Pack.unpack_namedarray_multidim_list(buffer, @entry)
      @mem.write(MemoryUtil.u64(memorypos), data, MemoryUtil.u64(bufferpos), MemoryUtil.u64(count))
      nil
    end
  end

  module MemoryServer
    module_function

    # Director for a service memory member (released by the core)
    def director(kind, mem, member, ctx)
      raise MemberNotFoundException, "memory #{member.name} is not set" if mem.nil?

      t = member.type
      d = case kind
          when :array then ArrayMemoryDirectorImpl.new(mem)
          when :multidim then MultiDimArrayMemoryDirectorImpl.new(mem)
          when :pod_array then PodArrayMemoryDirectorImpl.new(mem, ctx.resolve(t), ctx)
          when :pod_multidim then PodMultiDimArrayMemoryDirectorImpl.new(mem, t, ctx.resolve(t), ctx)
          when :namedarray_array then NamedArrayMemoryDirectorImpl.new(mem, ctx.resolve(t), ctx)
          when :namedarray_multidim then NamedMultiDimArrayMemoryDirectorImpl.new(mem, t, ctx.resolve(t), ctx)
          end
      d.objectheapid = OBJECT_HEAP.add(d)
      d
    end
  end

  # -------------------------------------------------------------- client

  # Client of a T[] memory. read(memorypos, count) returns a new array;
  # read(memorypos, buffer, bufferpos, count) fills buffer.
  class ArrayMemoryClient
    attr_reader :native

    def initialize(native, type)
      @native = native
      @type = type
    end

    def length
      @native.Length
    end

    def direction
      Native::WrappedArrayMemoryClientUtil.Direction(@native)
    end

    def read(memorypos, *args)
      if args.size == 1
        count = args[0]
        return rr_read(memorypos, count)
      end
      buffer, bufferpos, count = args
      MemoryUtil.check_range(bufferpos, count, buffer.size, "buffer")
      if count.positive?
        data = rr_read(memorypos, count)
        # a Ruby Array buffer gets Ruby values (Array#[]= with a Numo array would insert one element)
        buffer[bufferpos...(bufferpos + count)] = buffer.is_a?(Array) ? data.to_a : data
      end
      buffer
    end

    def write(memorypos, buffer, bufferpos = 0, count = nil)
      t = @type.type
      a = buffer.is_a?(Numo::NArray) ? buffer : Pack.numo_class(t).cast(buffer)
      count ||= a.size - bufferpos
      rr = Native.rrrb_binary_to_array(Pack.numeric_binary(a, t), t)
      Native::WrappedArrayMemoryClientUtil.Write(@native, memorypos, rr, bufferpos, count)
    end

    private

    def rr_read(memorypos, count)
      a = Native::WrappedArrayMemoryClientUtil.Read(@native, memorypos, count)
      Pack.binary_numo(Native.rrrb_array_to_binary(a), a.GetTypeID)
    end
  end

  # Client of a T[*] memory
  class MultiDimArrayMemoryClient
    attr_reader :native

    def initialize(native, type)
      @native = native
      @type = type
    end

    def dimensions
      MemoryUtil.u64(@native.Dimensions)
    end

    def dim_count
      @native.DimCount
    end

    def direction
      Native::WrappedMultiDimArrayMemoryClientUtil.Direction(@native)
    end

    def read(memorypos, *args)
      return rr_read(memorypos, args[0]) if args.size == 1

      buffer, bufferpos, count = args
      b = MemoryUtil.ranges(bufferpos, count, buffer.shape, "buffer")
      buffer[*b] = rr_read(memorypos, count) if count.all?(&:positive?)
      buffer
    end

    def write(memorypos, buffer, bufferpos = nil, count = nil)
      t = @type.type
      a = buffer.is_a?(Numo::NArray) ? buffer : Pack.numo_class(t).cast(buffer)
      bufferpos ||= Array.new(a.ndim, 0)
      count ||= a.shape
      md = Native::RRMultiDimArrayUntyped.new
      md.Dims = Native.rrrb_binary_to_array(a.shape.pack("L<*"), DataTypes::UINT32)
      md.Array = Native.rrrb_binary_to_array(MemoryUtil.column_major_binary(a, t), t)
      Native::WrappedMultiDimArrayMemoryClientUtil.Write(@native, MemoryUtil.u64(memorypos), md,
                                                          MemoryUtil.u64(bufferpos), MemoryUtil.u64(count))
    end

    private

    def rr_read(memorypos, count)
      md = Native::WrappedMultiDimArrayMemoryClientUtil.Read(@native, MemoryUtil.u64(memorypos), MemoryUtil.u64(count))
      dims = Native.rrrb_array_to_binary(md.Dims).unpack("L<*")
      a = Pack.binary_numo(Native.rrrb_array_to_binary(md.Array), md.Array.GetTypeID, dims.reverse)
      dims.size > 1 ? a.transpose : a
    end
  end

  # Buffers the core reads into / writes from for pod and namedarray memories
  class PodArrayMemoryClientBufferImpl < Native::WrappedPodArrayMemoryClientBuffer
    def initialize(buffer, entry, ctx)
      super()
      @buffer = buffer
      @entry = entry
      @ctx = ctx
    end

    def UnpackReadResult(res, bufferpos, count) # rubocop:disable Naming/MethodName
      a = Pack.unpack_pod_array_list(res, @entry, @ctx)
      count.times { |i| @buffer[bufferpos + i] = a[i] }
      nil
    end

    def PackWriteRequest(bufferpos, count) # rubocop:disable Naming/MethodName
      Pack.nested(Pack.pack_pod_array("value", @buffer[bufferpos, count], @entry, @ctx), DataTypes::POD_ARRAY)
    end

    def GetBufferLength # rubocop:disable Naming/MethodName
      @buffer.size
    end
  end

  class PodMultiDimArrayMemoryClientBufferImpl < Native::WrappedPodMultiDimArrayMemoryClientBuffer
    def initialize(buffer, type, entry, ctx)
      super()
      @buffer = buffer
      @type = type
      @entry = entry
      @ctx = ctx
    end

    def UnpackReadResult(res, bufferpos, count) # rubocop:disable Naming/MethodName
      a = Pack.unpack_pod_multidim_list(res, @entry, @ctx)
      count = MemoryUtil.u64(count)
      MemoryUtil.each_block_index(@buffer.dims, MemoryUtil.u64(bufferpos), a.dims, Array.new(count.size, 0),
                                  count) do |bi, ai|
        @buffer.array[bi] = a.array[ai]
      end
      nil
    end

    def PackWriteRequest(bufferpos, count) # rubocop:disable Naming/MethodName
      count = MemoryUtil.u64(count)
      cls = @entry.value_class
      tmp = PodMultiDimArray.new(count, Array.new(count.reduce(1, :*)) { cls.new })
      MemoryUtil.each_block_index(@buffer.dims, MemoryUtil.u64(bufferpos), count, Array.new(count.size, 0),
                                  count) do |bi, ti|
        tmp.array[ti] = @buffer.array[bi]
      end
      Pack.nested(Pack.pack_pod_multidim("value", tmp, @type, @entry, @ctx), DataTypes::POD_MULTIDIMARRAY)
    end
  end

  class NamedArrayMemoryClientBufferImpl < Native::WrappedNamedArrayMemoryClientBuffer
    def initialize(buffer, entry)
      super()
      @buffer = buffer
      @entry = entry
    end

    def UnpackReadResult(res, bufferpos, count) # rubocop:disable Naming/MethodName
      data = Pack.unpack_namedarray_list_data(res, @entry)
      n = @entry.namedarray_layout.count
      @buffer.data[bufferpos...(bufferpos + count), true] = data.reshape(count, n) if count.positive?
      nil
    end

    def PackWriteRequest(bufferpos, count) # rubocop:disable Naming/MethodName
      rows = @buffer.data[bufferpos...(bufferpos + count), true]
      Pack.nested(Pack.pack_namedarray_data("value", rows.reshape(rows.size), @entry), DataTypes::NAMEDARRAY_ARRAY)
    end

    def GetBufferLength # rubocop:disable Naming/MethodName
      @buffer.size
    end
  end

  class NamedMultiDimArrayMemoryClientBufferImpl < Native::WrappedNamedMultiDimArrayMemoryClientBuffer
    def initialize(buffer, type, entry)
      super()
      @buffer = buffer
      @type = type
      @entry = entry
    end

    def UnpackReadResult(res, bufferpos, count) # rubocop:disable Naming/MethodName
      a = Pack.unpack_namedarray_multidim_list(res, @entry)
      count = MemoryUtil.u64(count)
      MemoryUtil.each_block_index(@buffer.dims, MemoryUtil.u64(bufferpos), a.dims, Array.new(count.size, 0),
                                  count) do |bi, ai|
        @buffer.data[bi, true] = a.data[ai, true]
      end
      nil
    end

    def PackWriteRequest(bufferpos, count) # rubocop:disable Naming/MethodName
      count = MemoryUtil.u64(count)
      tmp = NamedArrayArray.zeros(@entry.value_class, count)
      MemoryUtil.each_block_index(@buffer.dims, MemoryUtil.u64(bufferpos), count, Array.new(count.size, 0),
                                  count) do |bi, ti|
        tmp.data[ti, true] = @buffer.data[bi, true]
      end
      Pack.nested(Pack.pack_namedarray_value("value", tmp, @type, @entry), DataTypes::NAMEDARRAY_MULTIDIMARRAY)
    end
  end

  # Client of a pod[] or namedarray[] memory
  class NamedTypeArrayMemoryClient
    attr_reader :native

    def initialize(native, type, entry, ctx)
      @native = native
      @type = type
      @entry = entry
      @ctx = ctx
    end

    def length
      @native.Length
    end

    def direction
      @native.Direction
    end

    # read(memorypos, count) returns a new buffer; read(memorypos, buffer,
    # bufferpos, count) fills buffer
    def read(memorypos, *args)
      if args.size == 1
        count = args[0]
        buffer = new_buffer(count)
        rr_read(memorypos, buffer, 0, count)
        return buffer
      end
      rr_read(memorypos, *args)
      args[0]
    end

    def write(memorypos, buffer, bufferpos = 0, count = nil)
      if @entry.kind == :namedarray && !buffer.is_a?(NamedArrayArray)
        layout = @entry.namedarray_layout
        data = layout.array_data(buffer, @entry)
        buffer = NamedArrayArray.new(@entry.value_class, data.reshape(data.size / layout.count, layout.count))
      end
      count ||= buffer.size - bufferpos
      @native.Write(memorypos, buffer_director(buffer), bufferpos, count)
    end

    private

    def rr_read(memorypos, buffer, bufferpos, count)
      @native.Read(memorypos, buffer_director(buffer), bufferpos, count)
    end

    def new_buffer(count)
      if @entry.kind == :pod
        cls = @entry.value_class
        Array.new(count) { cls.new }
      else
        NamedArrayArray.zeros(@entry.value_class, count)
      end
    end

    def buffer_director(buffer)
      if @entry.kind == :pod
        PodArrayMemoryClientBufferImpl.new(buffer, @entry, @ctx)
      else
        NamedArrayMemoryClientBufferImpl.new(buffer, @entry)
      end
    end
  end

  # Client of a pod[*] or namedarray[*] memory
  class NamedTypeMultiDimArrayMemoryClient
    attr_reader :native

    def initialize(native, type, entry, ctx)
      @native = native
      @type = type
      @entry = entry
      @ctx = ctx
    end

    def dimensions
      MemoryUtil.u64(@native.Dimensions)
    end

    def dim_count
      @native.DimCount
    end

    def direction
      @native.Direction
    end

    def read(memorypos, *args)
      if args.size == 1
        count = MemoryUtil.u64(args[0])
        buffer = new_buffer(count)
        rr_read(memorypos, buffer, Array.new(count.size, 0), count)
        return buffer
      end
      rr_read(memorypos, *args)
      args[0]
    end

    def write(memorypos, buffer, bufferpos = nil, count = nil)
      dims = buffer.dims
      bufferpos ||= Array.new(dims.size, 0)
      count ||= dims
      @native.Write(MemoryUtil.u64(memorypos), buffer_director(buffer), MemoryUtil.u64(bufferpos),
                    MemoryUtil.u64(count))
    end

    private

    def rr_read(memorypos, buffer, bufferpos, count)
      @native.Read(MemoryUtil.u64(memorypos), buffer_director(buffer), MemoryUtil.u64(bufferpos),
                   MemoryUtil.u64(count))
    end

    def new_buffer(count)
      if @entry.kind == :pod
        cls = @entry.value_class
        PodMultiDimArray.new(count, Array.new(count.reduce(1, :*)) { cls.new })
      else
        NamedArrayArray.zeros(@entry.value_class, count)
      end
    end

    def buffer_director(buffer)
      if @entry.kind == :pod
        PodMultiDimArrayMemoryClientBufferImpl.new(buffer, @type, @entry, @ctx)
      else
        NamedMultiDimArrayMemoryClientBufferImpl.new(buffer, @type, @entry)
      end
    end
  end

  module MemoryClient
    module_function

    def create(stub, member, ctx)
      t = member.type
      if t.numeric?
        return ArrayMemoryClient.new(stub.GetArrayMemory(member.name), t) if t.array?

        return MultiDimArrayMemoryClient.new(stub.GetMultiDimArrayMemory(member.name), t)
      end
      entry = ctx.resolve(t)
      case entry.kind
      when :pod
        if t.array?
          NamedTypeArrayMemoryClient.new(stub.GetPodArrayMemory(member.name), t, entry, ctx)
        else
          NamedTypeMultiDimArrayMemoryClient.new(stub.GetPodMultiDimArrayMemory(member.name), t, entry, ctx)
        end
      when :namedarray
        if t.array?
          NamedTypeArrayMemoryClient.new(stub.GetNamedArrayMemory(member.name), t, entry, ctx)
        else
          NamedTypeMultiDimArrayMemoryClient.new(stub.GetNamedMultiDimArrayMemory(member.name), t, entry, ctx)
        end
      else
        raise ServiceDefinitionException, "invalid memory type #{t}"
      end
    end
  end
end
