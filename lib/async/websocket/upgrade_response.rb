# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2019-2026, by Samuel Williams.
# Copyright, 2023, by Thomas Morgan.

require "async/http/body/hijack"
require "protocol/http/response"
require "protocol/websocket/headers"

require_relative "handshake"

module Async
	module WebSocket
		# The response from the server back to the client for negotiating HTTP/1.x WebSockets.
		#
		# A request which isn't a valid opening handshake, as described by RFC 6455 §4.2.1, is refused with 400 Bad Request. If no version it asks for is 13, the refusal names the supported version, as described by §4.2.2 and §4.4.
		class UpgradeResponse < ::Protocol::HTTP::Response
			include ::Protocol::WebSocket::Headers
			
			# Accept or refuse the opening handshake.
			#
			# @parameter request [Protocol::HTTP::Request] The opening handshake.
			# @parameter headers [Protocol::HTTP::Headers | Nil] Additional headers for the response.
			# @parameter protocol [String | Nil] The selected subprotocol, if any.
			# @yields {|stream| ...} The block which handles the connection, if accepted.
			def initialize(request, headers = nil, protocol: nil, &block)
				headers = ::Protocol::HTTP::Headers[headers]
				
				if !Handshake.valid_upgrade?(request)
					super(request.version, 400, Handshake.refusal_headers(request, headers))
				else
					accept_nounce = request.headers[SEC_WEBSOCKET_KEY].first
					headers.add(SEC_WEBSOCKET_ACCEPT, Nounce.accept_digest(accept_nounce))
					
					if protocol
						headers.add(SEC_WEBSOCKET_PROTOCOL, protocol)
					end
					
					body = Async::HTTP::Body::Hijack.wrap(request, &block)
					
					super(request.version, 101, headers, body, PROTOCOL)
				end
			end
		end
	end
end
