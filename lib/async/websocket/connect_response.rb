# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2019-2026, by Samuel Williams.

require "protocol/http/response"
require "async/http/body/hijack"

require_relative "handshake"

module Async
	module WebSocket
		# The response from the server back to the client for negotiating HTTP/2 WebSockets.
		#
		# A request which isn't a valid extended CONNECT request, as described by RFC 8441 §4 and §5, is refused with 400 Bad Request. An HTTP/1 opening handshake proxied over HTTP/2 must be valid as described by RFC 6455 §4.2.1. If no version it asks for is 13, the refusal names the supported version.
		class ConnectResponse < ::Protocol::HTTP::Response
			include ::Protocol::WebSocket::Headers
			
			# Accept or refuse the opening handshake.
			#
			# @parameter request [Protocol::HTTP::Request] The opening handshake.
			# @parameter headers [Protocol::HTTP::Headers | Nil] Additional headers for the response.
			# @parameter protocol [String | Nil] The selected subprotocol, if any.
			# @yields {|stream| ...} The block which handles the connection, if accepted.
			def initialize(request, headers = nil, protocol: nil, &block)
				headers = ::Protocol::HTTP::Headers[headers]
				
				if !Handshake.valid_connect?(request)
					super(request.version, 400, Handshake.refusal_headers(request, headers))
				else
					if protocol
						headers.add(SEC_WEBSOCKET_PROTOCOL, protocol)
					end
					
					# For compatibility with HTTP/1 websockets proxied over HTTP/2, we process the accept nounce here:
					if accept_nounce = request.headers[SEC_WEBSOCKET_KEY]&.first
						headers.add(SEC_WEBSOCKET_ACCEPT, Nounce.accept_digest(accept_nounce))
					end
					
					body = Async::HTTP::Body::Hijack.wrap(request, &block)
					
					super(request.version, 200, headers, body)
				end
			end
		end
	end
end
