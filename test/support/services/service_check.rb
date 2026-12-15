# frozen_string_literal: true

require "numo/narray"

# Checks used by the Ruby test services, as the asserts of the Python test
# services (assert, numpy.testing.assert_allclose / assert_array_equal). A
# failed check raises, which the service sends to the client as an error.
module RRTest
  class ServiceCheckError < RuntimeError; end

  module ServiceCheck
    module_function

    def check(cond, msg = "service check failed")
      raise ServiceCheckError, msg unless cond
    end

    def to_numo(v)
      case v
      when Numo::Bit then Numo::Int32.cast(v)
      when Numo::NArray then v
      when Complex then Numo::DComplex[v]
      when Numeric then Numo::DFloat[v]
      when true, false then Numo::Int32[v ? 1 : 0]
      when Array
        a = v.flatten.map { |x| x == true ? 1 : (x == false ? 0 : x) }
        a.any? { |x| x.is_a?(Complex) } ? Numo::DComplex.cast(a) : Numo::DFloat.cast(a)
      else
        raise ServiceCheckError, "not an array: #{v.class}"
      end
    end

    def shape_of(a)
      a.ndim > 1 ? a.shape : [a.size]
    end

    # numpy.testing.assert_allclose(actual, desired) (rtol 1e-7)
    def assert_allclose(actual, desired, rtol: 1e-7, msg: nil)
      check(!actual.nil?, msg || "value is nil")
      a = to_numo(actual)
      d = to_numo(desired)
      check(shape_of(a) == shape_of(d), msg || "shape mismatch #{shape_of(a)} != #{shape_of(d)}")
      return if a.size.zero?

      a = Numo::DComplex.cast(a) if d.is_a?(Numo::DComplex) || d.is_a?(Numo::SComplex)
      d = Numo::DComplex.cast(d) if a.is_a?(Numo::DComplex) || a.is_a?(Numo::SComplex)
      a = a.flatten
      d = d.flatten
      ok = ((a - d).abs <= d.abs * rtol).all?
      check(ok, msg || "values not close")
    end

    # numpy.testing.assert_array_equal
    def assert_array_equal(actual, desired, msg: nil)
      check(!actual.nil?, msg || "value is nil")
      a = actual.is_a?(Numo::NArray) ? actual.to_a.flatten : Array(actual).flatten
      d = desired.is_a?(Numo::NArray) ? desired.to_a.flatten : Array(desired).flatten
      check(a == d, msg || "arrays not equal")
    end
  end
end
