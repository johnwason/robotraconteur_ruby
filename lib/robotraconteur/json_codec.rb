# frozen_string_literal: true

module RobotRaconteur
  # Encodes and decodes values as JSON, using the Robot Raconteur JSON Encoding
  # Standard (the core's JsonCodec; Python: RobotRaconteur.JsonCodec).
  #
  # A value is packed as RobotRaconteurNode#pack_message_element packs it, and
  # the packed element is encoded with the core codec. Decoding is the reverse.
  # Types are type strings, with named types fully qualified, for example
  # "double[]" or "experimental.my_service.MyStruct{list}".
  #
  # Service definitions are found in the "$robotraconteur-robdef" of a decoded
  # document, the definitions added with #add_service_definition, and the
  # service types registered with the node. Named types must also be
  # registered with the node, or pulled by the client given as client:, to be
  # packed and unpacked.
  #
  #   codec = RobotRaconteur::JsonCodec.new
  #   json = codec.encode_value(Numo::DFloat[1, 2], "double[]")   # => "[1.0,2.0]"
  #   codec.decode_value(json, "double[]")                       # => Numo::DFloat[1, 2]
  #   doc = codec.encode_document(s, "experimental.my_service.MyStruct")
  #   value, type = codec.decode_document(doc)
  class JsonCodec
    # The RobotRaconteurNode used to pack and unpack values
    attr_reader :node
    # The Native::WrappedJsonCodec (the core codec, on packed MessageElements)
    attr_reader :native

    # node: the node (default RobotRaconteurNode.s). client: a client object
    # reference (ServiceStub); its pulled service types are added to the codec
    # and used to pack and unpack values.
    def initialize(node: RobotRaconteurNode.s, client: nil)
      @node = node
      @client = client
      @native = Native::WrappedJsonCodec.new(node.native)
      return unless client

      stub = client.rr_native_stub
      node.native.GetPulledServiceTypes(stub).to_a.each do |name|
        @native.AddServiceDefinition(node.native.GetPulledServiceType(stub, name))
      end
    end

    # Adds a service definition used to find types: robdef text or a
    # Native::ServiceDefinition. A definition with the same name as an
    # existing one replaces it.
    def add_service_definition(defn)
      if defn.is_a?(String)
        d = Native::ServiceDefinition.new
        d.FromString(defn)
        defn = d
      end
      @native.AddServiceDefinition(defn)
      nil
    end

    # Write numeric arrays as "$b64value". Default false. Base64 is always
    # accepted when decoding.
    def use_base64
      @native.GetUseBase64
    end

    def use_base64=(value)
      @native.SetUseBase64(value ? true : false)
    end

    # Write arrays with more elements than this as "$b64value", and shorter
    # arrays in plain form. Counts elements, not bytes. Negative (the default,
    # -1) disables the threshold. No effect when use_base64 is true.
    def base64_array_length_threshold
      @native.GetBase64ArrayLengthThreshold
    end

    def base64_array_length_threshold=(value)
      @native.SetBase64ArrayLengthThreshold(Integer(value))
    end

    # Output formatting: negative (the default, -1) writes compact output on
    # one line, 0 one element per line with no indentation, and a positive
    # value indents each level by that many spaces.
    def indent
      @native.GetIndent
    end

    def indent=(value)
      @native.SetIndent(Integer(value))
    end

    # Write "$robotraconteur-robdef" with the service definitions a document
    # uses. Default false.
    def embed_service_definitions
      @native.GetEmbedServiceDefinitions
    end

    def embed_service_definitions=(value)
      @native.SetEmbedServiceDefinitions(value ? true : false)
    end

    # Encodes a value as JSON, without the document root. For values whose
    # type the reader knows.
    def encode_value(value, type)
      @native.EncodeValue(pack(value, type), type)
    end

    # Decodes a JSON value (plain form or envelope) of a known type, without
    # the document root.
    def decode_value(json, type)
      check_type(type)
      unpack(@native.DecodeValue(check_json(json), type), type)
    end

    # Encodes a value as a JSON document. The document root states the type,
    # so #decode_document does not need it.
    def encode_document(value, type)
      @native.EncodeDocument(pack(value, type), type)
    end

    # Decodes a JSON document to [value, type string], unpacking the value
    # with the type of the document root "$type".
    def decode_document(json)
      doc = @native.DecodeDocument(check_json(json))
      [unpack(doc.value, doc.type), doc.type]
    end

    # Messages, message entries and message elements (Native::Message,
    # Native::MessageEntry, Native::MessageElement) to and from JSON.

    def encode_message(m) = @native.EncodeMessage(m)
    def decode_message(json) = @native.DecodeMessage(check_json(json))
    def encode_message_entry(m) = @native.EncodeMessageEntry(m)
    def decode_message_entry(json) = @native.DecodeMessageEntry(check_json(json))
    def encode_message_element(m) = @native.EncodeMessageElement(m)
    def decode_message_element(json) = @native.DecodeMessageElement(check_json(json))

    private

    def check_type(type)
      raise TypeError, "type must be a type string" unless type.is_a?(String)
    end

    def check_json(json)
      raise TypeError, "JSON must be a String" unless json.is_a?(String)

      json
    end

    def pack(value, type)
      check_type(type)
      @node.pack_message_element(value, type, @client)
    end

    def unpack(element, type)
      @node.unpack_message_element(element, type, @client)
    end
  end
end
