# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2026, by Samuel Williams.

require "protocol/http/methods"
require "protocol/websocket/headers"

module Async
	module WebSocket
		# Validates a client's opening handshake, as described by RFC 6455 (HTTP/1) and RFC 8441 (HTTP/2).
		module Handshake
			include ::Protocol::WebSocket::Headers
			
			# The version of the WebSocket protocol which is supported, as sent in `Sec-WebSocket-Version`.
			SUPPORTED_VERSION = "13"
			
			# The length in bytes of a decoded `Sec-WebSocket-Key`.
			KEY_LENGTH = 16
			
			# The HTTP version which is too old for an opening handshake, which requires HTTP/1.1 or higher.
			HTTP10 = "HTTP/1.0"
			
			# Whether the request is a valid HTTP/1 opening handshake: an HTTP/1.1 `GET` request with a valid `Sec-WebSocket-Key` and the supported version, as RFC 6455 §4.2.1 requires.
			#
			# @parameter request [Protocol::HTTP::Request] The opening handshake.
			# @returns [Boolean] Whether the handshake is valid.
			def self.valid_upgrade?(request)
				request.method == ::Protocol::HTTP::Methods::GET and request.version != HTTP10 and valid_key?(request) and supported_version?(request)
			end
			
			# Whether the request is a valid HTTP/2 opening handshake: an extended `CONNECT` request with the supported version, as RFC 8441 §4 and §5 require. A `GET` request is an HTTP/1 opening handshake proxied over HTTP/2, so it must also be valid as described by RFC 6455 §4.2.1.
			#
			# @parameter request [Protocol::HTTP::Request] The opening handshake.
			# @returns [Boolean] Whether the handshake is valid.
			def self.valid_connect?(request)
				case request.method
				when ::Protocol::HTTP::Methods::CONNECT
					# A key isn't needed, but if one is given, it must be valid, as it's used to compute `Sec-WebSocket-Accept`:
					return false if request.headers.include?(SEC_WEBSOCKET_KEY) and !valid_key?(request)
				when ::Protocol::HTTP::Methods::GET
					return false unless valid_key?(request)
				else
					return false
				end
				
				return supported_version?(request)
			end
			
			# Whether the request has a single `Sec-WebSocket-Key`, which is a base64-encoded 16-byte value, as RFC 6455 §4.2.1 and §11.3.1 require.
			#
			# @parameter request [Protocol::HTTP::Request] The opening handshake.
			# @returns [Boolean] Whether the key is valid.
			def self.valid_key?(request)
				return false unless key = field(request, SEC_WEBSOCKET_KEY)
				
				# Strict base64, which rejects missing padding, whitespace, commas and other characters:
				return key.unpack1("m0").bytesize == KEY_LENGTH
			rescue ArgumentError
				return false
			end
			
			# Whether the request asks for exactly the supported version of the WebSocket protocol, given once, as RFC 6455 §4.2.1 and §11.3.5 require.
			#
			# @parameter request [Protocol::HTTP::Request] The opening handshake.
			# @returns [Boolean] Whether the version is supported.
			def self.supported_version?(request)
				field(request, SEC_WEBSOCKET_VERSION) == SUPPORTED_VERSION
			end
			
			# The value of a header which must be given exactly once, as it was received rather than split into a list, so that a repeated field, or a list with an empty element, isn't mistaken for a single value.
			#
			# @parameter request [Protocol::HTTP::Request] The opening handshake.
			# @parameter name [String] The lowercase name of the header.
			# @returns [String | Nil] The value, or `nil` if the header is missing or given more than once.
			def self.field(request, name)
				values = request.headers.fields.filter_map do |key, value|
					value if key.downcase == name
				end
				
				return values.first if values.size == 1
			end
			
			# Prepare the headers of a refusal. Negotiated extensions are removed, as the connection won't be established. If the request asked only for unsupported versions, the supported one is named, as described by RFC 6455 §4.2.2. A 426 Upgrade Required response would need an `Upgrade` header, which HTTP/2 forbids, so the refusal is 400 Bad Request, as in the example in §4.4.
			#
			# @parameter request [Protocol::HTTP::Request] The opening handshake.
			# @parameter headers [Protocol::HTTP::Headers] The headers of the refusal, which are modified.
			# @returns [Protocol::HTTP::Headers] The headers of the refusal.
			def self.refusal_headers(request, headers)
				headers.delete(SEC_WEBSOCKET_EXTENSIONS)
				
				if versions = request.headers[SEC_WEBSOCKET_VERSION] and !versions.include?(SUPPORTED_VERSION)
					headers.add(SEC_WEBSOCKET_VERSION, SUPPORTED_VERSION)
				end
				
				return headers
			end
		end
	end
end
