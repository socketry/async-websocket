# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2015-2026, by Samuel Williams.
# Copyright, 2019, by Simon Crocker.

require "async/websocket"
require "async/websocket/client"
require "async/websocket/adapters/rack"
require "async/websocket/rack_application"

describe Async::WebSocket::Adapters::Rack do
	it "can determine whether a rack env is a websocket request" do
		expect(Async::WebSocket::Adapters::Rack.websocket?(Rack::MockRequest.env_for("/"))).to be == false
		expect(Async::WebSocket::Adapters::Rack.websocket?(Rack::MockRequest.env_for("/", "HTTP_CONNECTION" => "upgrade", "HTTP_UPGRADE" => "websocket"))).to be == true
	end
	
	with "invalid opening handshake" do
		let(:env) do
			Rack::MockRequest.env_for("/",
				"SERVER_PROTOCOL" => "HTTP/1.1",
				"HTTP_CONNECTION" => "upgrade",
				"HTTP_UPGRADE" => "websocket",
				"HTTP_SEC_WEBSOCKET_KEY" => "dGhlIHNhbXBsZSBub25jZQ==",
				"HTTP_SEC_WEBSOCKET_VERSION" => "13",
			)
		end
		
		it "fails with bad request naming the supported version if the version is not supported" do
			env["HTTP_SEC_WEBSOCKET_VERSION"] = "8"
			env["HTTP_SEC_WEBSOCKET_EXTENSIONS"] = "permessage-deflate"
			
			status, headers, body = Async::WebSocket::Adapters::Rack.open(env){}
			
			expect(status).to be == 400
			expect(headers["sec-websocket-version"]).to be == ["13"]
			expect(headers).not.to have_keys("sec-websocket-extensions")
			expect(body).to be == []
		end
		
		it "fails with bad request for HTTP/1.0" do
			env["SERVER_PROTOCOL"] = "HTTP/1.0"
			
			status, _headers, _body = Async::WebSocket::Adapters::Rack.open(env){}
			
			expect(status).to be == 400
		end
	end
	
	with "rack application" do
		include Async::WebSocket::RackApplication
		
		it "can make non-websocket connection to server" do
			response = client.get("/")
			
			expect(response).to be(:success?)
			expect(response.read).to be == "Hello World"
			
			client.close
		end
		
		let(:message) do
			Protocol::WebSocket::TextMessage.generate({text: "Hello World"})
		end
		
		it "can make websocket connection to server" do
			Async::WebSocket::Client.connect(client_endpoint) do |connection|
				connection.write(message)
				
				expect(connection.read).to be == message
				
				connection.close
			end
		end
		
		it "should use mask over insecure connection" do
			expect(endpoint).not.to be(:secure?)
			
			Async::WebSocket::Client.connect(client_endpoint) do |connection|
				expect(connection.mask).not.to be_nil
			end
		end
		
		it "should negotiate protocol" do
			Async::WebSocket::Client.connect(client_endpoint, protocols: ["ws"]) do |connection|
				expect(connection.protocol).to be == "ws"
			end
		end
	end
end
