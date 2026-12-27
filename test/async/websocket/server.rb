# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2019-2026, by Samuel Williams.

require "protocol/http/middleware/builder"

require "async/websocket/client"
require "async/websocket/server"
require "async/websocket/adapters/http"

require "sus/fixtures/async/http/server_context"

ServerExamples = Sus::Shared("a websocket server") do
	it "can establish connection" do
		connection = websocket_client.connect(endpoint.authority, "/server")
		
		connection.send_text("Hello World!")
		message = connection.read
		expect(message.to_str).to be == "Hello World!"
		
		connection.shutdown
	ensure
		connection.close
	end
	
	it "can establish connection with block" do
		websocket_client.connect(endpoint.authority, "/server") do |connection|
			connection.send_text("Hello World!")
			message = connection.read
			expect(message.to_str).to be == "Hello World!"
			
			connection.shutdown
		end
	end
	
	it "can open client and establish client with block" do
		Async::WebSocket::Client.open(client_endpoint) do |client|
			client.connect(endpoint.authority, "/server") do |connection|
				connection.send_text("Hello World!")
				message = connection.read
				expect(message.to_str).to be == "Hello World!"
				
				connection.shutdown
			end
		end
	end
	
	with "headers" do
		let(:headers) {{"foo" => "bar"}}
		
		let(:app) do
			Protocol::HTTP::Middleware.for do |request|
				Async::WebSocket::Adapters::HTTP.open(request) do |connection|
					message = Protocol::WebSocket::TextMessage.generate(request.headers.fields)
					message.send(connection)
					
					connection.close
				end or Protocol::HTTP::Response[404, {}, []]
			end
		end
		
		it "can send headers" do
			connection = websocket_client.connect(endpoint.authority, "/headers", headers: headers)
			
			begin
				message = connection.read
				
				expect(message.to_h).to have_keys(*headers.keys)
				expect(connection.read).to be_nil
				expect(connection).to be(:closed?)
			ensure
				connection.close
			end
		end
	end
	
	with "server middleware" do
		let(:app) do
			Protocol::HTTP::Middleware.build do
				use Async::WebSocket::Server, protocols: ["echo", "baz"] do |connection|
					connection.send_text("protocol: #{connection.protocol}")
					connection.close
				end
			end
		end
		
		it "can establish connection with explicit protocol" do
			connection = websocket_client.connect(endpoint.authority, "/server", protocols: ["echo", "foo", "bar"])
			
			# The negotiated protocol:
			expect(connection.protocol).to be == "echo"
			
			begin
				expect(connection.read).to be == "protocol: echo"
				expect(connection.read).to be_nil
				expect(connection).to be(:closed?)
			ensure
				connection.close
			end
		end
	end
end

describe Async::WebSocket::Server do
	include Sus::Fixtures::Async::HTTP::ServerContext
	
	let(:websocket_client) {Async::WebSocket::Client.open(client_endpoint)}
	
	let(:app) do
		Protocol::HTTP::Middleware.for do |request|
			Async::WebSocket::Adapters::HTTP.open(request) do |connection|
				while message = connection.read
					connection.write(message)
				end
			end or Protocol::HTTP::Response[404, {}, []]
		end
	end
	
	with "http/1" do
		let(:protocol) {Async::HTTP::Protocol::HTTP1}
		it_behaves_like ServerExamples 
		
		it "fails with bad request if missing nounce" do
			request = Protocol::HTTP::Request["GET", "/", {
				"upgrade" => "websocket",
				"connection" => "upgrade",
			}]
			
			response = client.call(request)
			
			expect(response).to be(:bad_request?)
		end
		
		with "invalid opening handshake" do
			let(:handshake_headers) do
				{
					"upgrade" => "websocket",
					"connection" => "upgrade",
					"sec-websocket-key" => "dGhlIHNhbXBsZSBub25jZQ==",
					"sec-websocket-version" => "13",
				}
			end
			
			def handshake(method = "GET", headers = {})
				# Each value in an array is sent as a separate field:
				fields = handshake_headers.merge(headers).compact.flat_map do |key, value|
					Array(value).map{|item| [key, item]}
				end
				
				request = Protocol::HTTP::Request[method, "/", fields]
				
				return client.call(request)
			end
			
			it "accepts a valid opening handshake" do
				response = handshake
				
				expect(response.status).to be == 101
			ensure
				response&.close
			end
			
			it "fails with bad request if the method is not GET" do
				response = handshake("POST")
				
				expect(response).to be(:bad_request?)
			ensure
				response&.close
			end
			
			it "fails with bad request if the nounce is not 16 bytes" do
				response = handshake("GET", {"sec-websocket-key" => "dGhlIHNhbXBsZQ=="})
				
				expect(response).to be(:bad_request?)
			ensure
				response&.close
			end
			
			it "fails with bad request if the nounce is not base64" do
				response = handshake("GET", {"sec-websocket-key" => "!" * 24})
				
				expect(response).to be(:bad_request?)
			ensure
				response&.close
			end
			
			it "fails with bad request if there is more than one nounce" do
				response = handshake("GET", {"sec-websocket-key" => ["dGhlIHNhbXBsZSBub25jZQ==", "dGhlIHNhbXBsZSBub25jZQ=="]})
				
				expect(response).to be(:bad_request?)
			ensure
				response&.close
			end
			
			it "fails with bad request if there is an empty nounce as well as a valid one" do
				response = handshake("GET", {"sec-websocket-key" => ["dGhlIHNhbXBsZSBub25jZQ==", ""]})
				
				expect(response).to be(:bad_request?)
			ensure
				response&.close
			end
			
			it "fails with bad request if the version is missing" do
				response = handshake("GET", {"sec-websocket-version" => nil})
				
				expect(response).to be(:bad_request?)
				expect(response.headers).not.to have_keys("sec-websocket-version")
			ensure
				response&.close
			end
			
			it "fails with bad request naming the supported version if the version is not supported" do
				response = handshake("GET", {"sec-websocket-version" => "8"})
				
				expect(response).to be(:bad_request?)
				expect(response.headers["sec-websocket-version"]).to be == ["13"]
			ensure
				response&.close
			end
			
			it "fails with bad request if the version is given more than once" do
				response = handshake("GET", {"sec-websocket-version" => ["13", "13"]})
				
				expect(response).to be(:bad_request?)
				expect(response.headers).not.to have_keys("sec-websocket-version")
			ensure
				response&.close
			end
			
			it "fails with bad request without negotiating extensions" do
				response = handshake("GET", {"sec-websocket-version" => "8", "sec-websocket-extensions" => "permessage-deflate"})
				
				expect(response).to be(:bad_request?)
				expect(response.headers).not.to have_keys("sec-websocket-extensions")
			ensure
				response&.close
			end
		end
		
		let(:timeout) {nil}
		
		with "broken server" do
			let(:app) do
				Protocol::HTTP::Middleware.for do |request|
					response = Async::WebSocket::Adapters::HTTP.open(request) do |connection|
						while message = connection.read
							connection.write(message)
						end
					end
					
					if response
						response.tap do
							response.headers.set("sec-websocket-accept", "2badsheep")
						end
					else
						Protocol::HTTP::Response[404, {}, []]
					end
				end
			end
			
			it "fails with protocol error if nounce doesn't match" do
				expect do
					websocket_client.connect(endpoint.authority, "/server"){}
				end.to raise_exception(Protocol::WebSocket::ProtocolError)
			end
		end
	end
	
	with "http/2" do
		let(:protocol) {Async::HTTP::Protocol::HTTP2}
		it_behaves_like ServerExamples
		
		with "invalid opening handshake" do
			def handshake(method, headers)
				request = Protocol::HTTP::Request.new(client_endpoint.scheme, endpoint.authority, method, "/", nil, Protocol::HTTP::Headers[headers], nil, "websocket")
				
				return client.call(request)
			end
			
			it "fails with bad request if the version is missing" do
				response = handshake("CONNECT", {})
				
				expect(response).to be(:bad_request?)
				expect(response.headers).not.to have_keys("sec-websocket-version")
			ensure
				response&.close
			end
			
			it "fails with bad request naming the supported version if the version is not supported" do
				response = handshake("CONNECT", {"sec-websocket-version" => "8"})
				
				expect(response).to be(:bad_request?)
				expect(response.headers["sec-websocket-version"]).to be == ["13"]
			ensure
				response&.close
			end
			
			it "fails with bad request if the method is not CONNECT or GET" do
				response = handshake("POST", {"sec-websocket-key" => "dGhlIHNhbXBsZSBub25jZQ==", "sec-websocket-version" => "13"})
				
				expect(response).to be(:bad_request?)
			ensure
				response&.close
			end
			
			it "fails with bad request if the nounce is not valid" do
				response = handshake("CONNECT", {"sec-websocket-key" => "!!!!", "sec-websocket-version" => "13"})
				
				expect(response).to be(:bad_request?)
				expect(response.headers).not.to have_keys("sec-websocket-accept")
			ensure
				response&.close
			end
			
			with "proxied http/1 opening handshake" do
				it "accepts a valid opening handshake" do
					response = handshake("GET", {"sec-websocket-key" => "dGhlIHNhbXBsZSBub25jZQ==", "sec-websocket-version" => "13"})
					
					expect(response.status).to be == 200
					expect(response.headers["sec-websocket-accept"]).to be == ["s3pPLMBiTxaQ9kYGzzhZRbK+xOo="]
				ensure
					response&.close
				end
				
				it "fails with bad request if the nounce is missing" do
					response = handshake("GET", {"sec-websocket-version" => "13"})
					
					expect(response).to be(:bad_request?)
				ensure
					response&.close
				end
				
				it "fails with bad request if there is more than one nounce" do
					response = handshake("GET", {"sec-websocket-key" => "dGhlIHNhbXBsZSBub25jZQ==, dGhlIHNhbXBsZSBub25jZQ==", "sec-websocket-version" => "13"})
					
					expect(response).to be(:bad_request?)
					expect(response.headers).not.to have_keys("sec-websocket-accept")
				ensure
					response&.close
				end
			end
		end
	end
end
