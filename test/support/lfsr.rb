# frozen_string_literal: true

require "numo/narray"

# Port of the Robot Raconteur test LFSR sequence generator
# (test/python/RobotRaconteurTest/lfsr.py of the core): the C++, Python, Go
# and Ruby test programs generate the same values from the same seed and key.
module RRTest
  module LFSR
    CHARS = " !\"\#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~"
    M32 = 0xFFFFFFFF

    module_function

    def next_state(l)
      bit = ((l >> 0) ^ (l >> 1) ^ (l >> 21) ^ (l >> 31)) & 1
      ((l >> 1) | (bit << 31)) & M32
    end

    def init_key(seed, key)
      128.times { seed = next_state(seed) }
      h = next_state(seed)
      key.each_byte do |b|
        h = (h + b) & M32
        h = (h + ((h << 10) & M32)) & M32
        h ^= (h >> 6)
      end
      h = (h + ((h << 3) & M32)) & M32
      h ^= (h >> 11)
      h = (h + ((h << 15) & M32)) & M32
      128.times { h = next_state(h) }
      next_state(h)
    end
  end

  # LFSRSeqGen of lfsr.py. Scalars are Ruby numbers, arrays are Numo arrays.
  class LFSRSeqGen
    attr_accessor :lfsr

    def initialize(seed, key = nil)
      @lfsr = key.nil? ? seed : LFSR.init_key(seed, key)
    end

    def next32
      @lfsr = LFSR.next_state(@lfsr)
    end

    def next64
      a = next32
      b = next32
      (a << 32) | b
    end

    def typed32(fmt) = [next32].pack("L<").unpack1(fmt)
    def typed64(fmt) = [next64].pack("Q<").unpack1(fmt)

    def next_int8 = typed32("c")
    def next_uint8 = typed32("C")
    def next_int16 = typed32("s<")
    def next_uint16 = typed32("S<")
    def next_int32 = typed32("l<")
    def next_uint32 = typed32("L<")
    def next_int64 = typed64("q<")
    def next_uint64 = typed64("Q<")
    def next_float = typed32("e")
    def next_double = typed64("E")
    def next_bool = (typed32("L<") & 1) != 0

    def next_cfloat
      re = next_float
      Complex(re, next_float)
    end

    def next_cdouble
      re = next_double
      Complex(re, next_double)
    end

    def next_char
      l = next32
      LFSR::CHARS[l % LFSR::CHARS.size]
    end

    def next_len(max_len)
      l = next32
      max_len < 32 ? l % max_len : 8 + (l % (max_len - 8))
    end

    def next_dist(min, max)
      raise ArgumentError unless max > min

      (next32 % ((max - min) + 1)) + min
    end

    def next_string(len)
      Array.new(len) { next_char }.join
    end

    def next_string_var_len(max_len)
      next_string(next_len(max_len))
    end

    ARRAY_TYPES = {
      int8: Numo::Int8, uint8: Numo::UInt8, int16: Numo::Int16, uint16: Numo::UInt16,
      int32: Numo::Int32, uint32: Numo::UInt32, int64: Numo::Int64, uint64: Numo::UInt64,
      float: Numo::SFloat, double: Numo::DFloat, bool: Numo::Bit,
      cfloat: Numo::SComplex, cdouble: Numo::DComplex
    }.freeze

    ARRAY_TYPES.each do |name, cls|
      define_method(:"next_#{name}_array") do |len|
        a = cls.zeros(len)
        len.times { |i| a[i] = name == :bool ? (send(:"next_#{name}") ? 1 : 0) : send(:"next_#{name}") }
        a
      end
      define_method(:"next_#{name}_array_var_len") do |max_len|
        send(:"next_#{name}_array", next_len(max_len))
      end
    end
  end
end
