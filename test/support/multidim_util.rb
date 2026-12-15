# frozen_string_literal: true

require "numo/narray"

# Helpers of multidim_array_util.py. Multidimensional arrays are Numo arrays
# whose shape is the Robot Raconteur dims; RR data is column-major.
module RRTest
  module MultiDim
    module_function

    # Numo array with shape dims from column-major flat data (Array or Numo),
    # as numpy reshape(dims, order="F")
    def from_column_major(flat, dims, cls = Numo::DFloat)
      a = flat.is_a?(Numo::NArray) ? flat : cls.cast(flat)
      return a.reshape(*dims) if dims.size <= 1

      a.reshape(*dims.reverse).transpose.dup
    end

    def fill_double(seqgen, dims)
      from_column_major(seqgen.next_double_array(dims.inject(1, :*)), dims)
    end

    def fill_uint8(seqgen, dims)
      from_column_major(seqgen.next_uint8_array(dims.inject(1, :*)), dims)
    end

    def sub(source, pos, count)
      source[*pos.zip(count).map { |s, c| s...(s + c) }]
    end

    def set_sub(dest, pos, source)
      dest[*pos.zip(source.shape).map { |s, c| s...(s + c) }] = source
    end
  end
end
