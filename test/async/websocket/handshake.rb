# frozen_string_literal: true

# Released under the MIT License.
# Copyright, 2026, by Samuel Williams.

require "async/websocket/handshake"
require "protocol/http/request"
require "protocol/http/headers"

describe Async::WebSocket::Handshake do
	def request(headers, method = "GET")
		Protocol::HTTP::Request[method, "/", headers]
	end
	
	let(:key) {"dGhlIHNhbXBsZSBub25jZQ=="}
	
	with ".valid_upgrade?" do
		it "accepts a GET request with a valid key and version" do
			expect(subject.valid_upgrade?(request("sec-websocket-key" => key, "sec-websocket-version" => "13"))).to be == true
		end
		
		it "rejects other methods" do
			expect(subject.valid_upgrade?(request({"sec-websocket-key" => key, "sec-websocket-version" => "13"}, "POST"))).to be == false
		end
		
		it "rejects HTTP/1.0" do
			request = Protocol::HTTP::Request.new("http", "localhost", "GET", "/", "HTTP/1.0", Protocol::HTTP::Headers[{"sec-websocket-key" => key, "sec-websocket-version" => "13"}])
			
			expect(subject.valid_upgrade?(request)).to be == false
		end
		
		it "rejects a missing key or version" do
			expect(subject.valid_upgrade?(request("sec-websocket-version" => "13"))).to be == false
			expect(subject.valid_upgrade?(request("sec-websocket-key" => key))).to be == false
		end
	end
	
	with ".valid_connect?" do
		it "accepts a CONNECT request with the supported version" do
			expect(subject.valid_connect?(request({"sec-websocket-version" => "13"}, "CONNECT"))).to be == true
			expect(subject.valid_connect?(request({"sec-websocket-key" => key, "sec-websocket-version" => "13"}, "CONNECT"))).to be == true
		end
		
		it "rejects a CONNECT request with an invalid key or version" do
			expect(subject.valid_connect?(request({"sec-websocket-key" => "!!!!", "sec-websocket-version" => "13"}, "CONNECT"))).to be == false
			expect(subject.valid_connect?(request({}, "CONNECT"))).to be == false
		end
		
		it "accepts a valid proxied GET request" do
			expect(subject.valid_connect?(request("sec-websocket-key" => key, "sec-websocket-version" => "13"))).to be == true
		end
		
		it "rejects a proxied GET request without a key" do
			expect(subject.valid_connect?(request("sec-websocket-version" => "13"))).to be == false
		end
		
		it "rejects other methods" do
			expect(subject.valid_connect?(request({"sec-websocket-key" => key, "sec-websocket-version" => "13"}, "POST"))).to be == false
		end
	end
	
	with ".valid_key?" do
		it "accepts a base64-encoded 16-byte key" do
			expect(subject.valid_key?(request("sec-websocket-key" => "dGhlIHNhbXBsZSBub25jZQ=="))).to be == true
		end
		
		it "rejects a missing key" do
			expect(subject.valid_key?(request({}))).to be == false
		end
		
		it "rejects a key which isn't 16 bytes" do
			expect(subject.valid_key?(request("sec-websocket-key" => "dGhlIHNhbXBsZQ=="))).to be == false
			expect(subject.valid_key?(request("sec-websocket-key" => "dGhlIHNhbXBsZSBub25jZSE="))).to be == false
		end
		
		it "rejects a key which isn't strict base64" do
			expect(subject.valid_key?(request("sec-websocket-key" => "dGhlIHNhbXBsZSBub25jZQ"))).to be == false
			expect(subject.valid_key?(request("sec-websocket-key" => "dGhlIHNhbXBsZSBub25jZQ==\n"))).to be == false
			expect(subject.valid_key?(request("sec-websocket-key" => "!" * 24))).to be == false
		end
		
		it "rejects more than one key" do
			expect(subject.valid_key?(request("sec-websocket-key" => "dGhlIHNhbXBsZSBub25jZQ==, dGhlIHNhbXBsZSBub25jZQ=="))).to be == false
			expect(subject.valid_key?(request([["sec-websocket-key", "dGhlIHNhbXBsZSBub25jZQ=="], ["sec-websocket-key", "dGhlIHNhbXBsZSBub25jZQ=="]]))).to be == false
		end
		
		it "rejects a list with an empty element" do
			expect(subject.valid_key?(request("sec-websocket-key" => "dGhlIHNhbXBsZSBub25jZQ==,"))).to be == false
			expect(subject.valid_key?(request([["sec-websocket-key", "dGhlIHNhbXBsZSBub25jZQ=="], ["sec-websocket-key", ""]]))).to be == false
		end
	end
	
	with ".supported_version?" do
		it "accepts version 13" do
			expect(subject.supported_version?(request("sec-websocket-version" => "13"))).to be == true
		end
		
		it "rejects a missing version" do
			expect(subject.supported_version?(request({}))).to be == false
		end
		
		it "rejects other versions" do
			expect(subject.supported_version?(request("sec-websocket-version" => "8"))).to be == false
			expect(subject.supported_version?(request("sec-websocket-version" => "13, 8"))).to be == false
		end
		
		it "rejects a repeated version or a list with an empty element" do
			expect(subject.supported_version?(request([["sec-websocket-version", "13"], ["sec-websocket-version", "13"]]))).to be == false
			expect(subject.supported_version?(request("sec-websocket-version" => "13,"))).to be == false
		end
	end
	
	with ".refusal_headers" do
		it "names the supported version if it wasn't requested" do
			headers = subject.refusal_headers(request("sec-websocket-version" => "8, 7"), Protocol::HTTP::Headers.new)
			
			expect(headers["sec-websocket-version"]).to be == ["13"]
		end
		
		it "doesn't name the supported version if the version is missing or includes it" do
			expect(subject.refusal_headers(request({}), Protocol::HTTP::Headers.new)).not.to have_keys("sec-websocket-version")
			expect(subject.refusal_headers(request("sec-websocket-version" => "13, 13"), Protocol::HTTP::Headers.new)).not.to have_keys("sec-websocket-version")
		end
		
		it "removes negotiated extensions" do
			headers = subject.refusal_headers(request({}), Protocol::HTTP::Headers[{"sec-websocket-extensions" => "permessage-deflate", "x-other" => "1"}])
			
			expect(headers).not.to have_keys("sec-websocket-extensions")
			expect(headers["x-other"]).to be == ["1"]
		end
	end
end
