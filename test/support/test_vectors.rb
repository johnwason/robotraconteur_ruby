# frozen_string_literal: true

# Reader of the core's test vector blob (test/data/test_vectors.bin, see
# test/data/TEST_VECTORS_FORMAT.md): port of testvectors.py.
module RRTest
  RR_SOURCE_DIR = ENV.fetch("RR_SOURCE_DIR") { File.expand_path("../../../robotraconteur", __dir__) }
  ROBDEF_DIR = File.join(RR_SOURCE_DIR, "test", "robdef")

  module TestVectors
    FORMATS = {
      "double" => [1, "E"], "single" => [2, "e"], "int8" => [3, "c"], "uint8" => [4, "C"],
      "int16" => [5, "s<"], "uint16" => [6, "S<"], "int32" => [7, "l<"], "uint32" => [8, "L<"],
      "int64" => [9, "q<"], "uint64" => [10, "Q<"]
    }.freeze
    BLOB_PATH = File.join(RR_SOURCE_DIR, "test", "data", "test_vectors.bin")

    module_function

    def blob
      @blob ||= File.binread(BLOB_PATH)
    end

    # The named vector as an Array; type_name must match the stored type
    def get(name, type_name)
      b = blob
      magic, version, entry_size, entry_count, file_size = b.unpack("a8L<L<L<L<")
      raise "Invalid test vector blob" unless magic == "RRTVECTS" && version == 1 && entry_size == 64 &&
                                              file_size == b.bytesize

      code, fmt = FORMATS.fetch(type_name)
      entry_count.times do |i|
        raw, c, count, offset = b.unpack("a48L<L<L<", offset: 24 + (64 * i))
        next unless raw.split("\0", 2)[0] == name
        raise "Test vector type mismatch: #{name}" unless c == code

        return b.unpack("#{fmt}#{count}", offset: offset)
      end
      raise KeyError, "Test vector not found: #{name}"
    end
  end

  def self.get_test_vector(name, type_name) = TestVectors.get(name, type_name)
end
