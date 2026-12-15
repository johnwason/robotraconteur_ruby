# frozen_string_literal: true

module RobotRaconteur
  # A user signed in to a service
  class AuthenticatedUser
    attr_reader :native

    def initialize(native)
      @native = native
    end

    def username = @native.GetUsername
    def privileges = @native.GetPrivileges.to_a
    def properties = @native.GetProperties.to_a
    def login_time = RobotRaconteur.time_from_us(@native.GetLoginTime)
    def last_access_time = RobotRaconteur.time_from_us(@native.GetLastAccessTime)
  end

  # Users from a password file. Each line is "username password_md5_hex
  # privileges", privileges comma separated (see the Robot Raconteur
  # documentation).
  class PasswordFileUserAuthenticator
    attr_reader :native

    # data: the file contents (or, with file: true, its path)
    def initialize(data, require_verified_client: false, file: false)
      data = File.read(data) if file
      @native = Native::PasswordFileUserAuthenticator.new(data, require_verified_client)
    end
  end

  class UserAuthenticatorDirectorImpl < Native::WrappedUserAuthenticatorDirector
    def initialize(authenticator, node)
      super()
      @authenticator = authenticator
      @node = node
    end

    def AuthenticateUser(username, credentials, context) # rubocop:disable Naming/MethodName
      t = TypeInfo.new(name: "credentials", type: DataTypes::VARVALUE, container_type: ContainerTypes::MAP_STRING)
      creds = Pack.unpack(credentials, t, @node.type_context) || {}
      user = @authenticator.authenticate_user(username, creds, ServerContext.wrap(context))
      raise AuthenticationException, "Invalid username or credentials" if user.nil? || user == false

      case user
      when Native::AuthenticatedUser then user
      when AuthenticatedUser then user.native
      else
        # [privileges] or [privileges, properties]
        privs, props = user == true ? [[], []] : Array(user)
        Native::AuthenticatedUser.new(username, RobotRaconteur.string_vector(privs || []),
                                      RobotRaconteur.string_vector(props || []), context)
      end
    end
  end

  # Wraps a Ruby authenticator: an object with
  # authenticate_user(username, credentials_hash, server_context) returning
  # the user's privileges as an Array, [privileges, properties], an
  # AuthenticatedUser, or nil/false (or raising) to refuse.
  class UserAuthenticator
    attr_reader :native

    def initialize(authenticator = nil, node: RobotRaconteurNode.s, &block)
      authenticator ||= Struct.new(:blk) { def authenticate_user(*a) = blk.call(*a) }.new(block)
      @native = Native::WrappedUserAuthenticator.new
      d = UserAuthenticatorDirectorImpl.new(authenticator, node)
      @native.SetRRDirector(d, OBJECT_HEAP.add(d))
    end
  end

  # Authentication policy of a service: pass to register_service.
  # policies: e.g. {"requirevaliduser" => "true", "allowobjectlock" => "true"}
  class ServiceSecurityPolicy
    attr_reader :native, :authenticator

    def initialize(authenticator, policies = {})
      @authenticator = authenticator
      auth = authenticator.respond_to?(:native) ? authenticator.native : authenticator
      m = Native::Map_strstr.new
      policies.each { |k, v| m[k.to_s] = v.to_s }
      @native = Native::ServiceSecurityPolicy.new(auth, m)
    end
  end
end
