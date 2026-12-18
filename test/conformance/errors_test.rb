# frozen_string_literal: true

require "socket"
require_relative "../oursprivacy_ingest/test_helper"

class OursprivacyIngest::Test::ConformanceErrorsTest < Minitest::Test
  # GC-E5 an HTML 502 raises the server error and keeps its body
  def test_gce05_an_html_502_raises_the_server_error_and_keeps_its_body
    assert_status_error(
      respond: {
        status: 502,
        headers: {"Content-Type" => "text/html"},
        body: "<html>\r\n<head><title>502 Bad Gateway</title></head>\r\n<body><h1>502 Bad Gateway</h1></body>\r\n</html>\r\n"
      },
      method: :get,
      error_class: OursprivacyIngest::Errors::InternalServerError,
      status: 502,
      body: nil,
      raw_body: "<html>\r\n<head><title>502 Bad Gateway</title></head>\r\n<body><h1>502 Bad Gateway</h1></body>\r\n</html>\r\n",
      message_excludes: []
    )
  end

  # GC-E5 an empty 500 raises the server error
  def test_gce05_an_empty_500_raises_the_server_error
    assert_status_error(
      respond: {
        status: 500,
        headers: {},
        body: ""
      },
      method: :get,
      error_class: OursprivacyIngest::Errors::InternalServerError,
      status: 500,
      body: nil,
      raw_body: "",
      message_excludes: []
    )
  end

  # GC-E5 a plain-text 401 raises the authentication error without printing its body
  def test_gce05_a_plain_text_401_raises_the_authentication_error_without_printing_its_body
    assert_status_error(
      respond: {
        status: 401,
        headers: {"Content-Type" => "text/plain"},
        body: "Unauthorized: token=SENTINEL_SECRET_DO_NOT_LOG"
      },
      method: :get,
      error_class: OursprivacyIngest::Errors::AuthenticationError,
      status: 401,
      body: nil,
      raw_body: "Unauthorized: token=SENTINEL_SECRET_DO_NOT_LOG",
      message_excludes: ["SENTINEL_SECRET_DO_NOT_LOG"]
    )
  end

  # GC-E7 a JSON 400 raises the bad request error with its parsed and raw body
  def test_gce07_a_json_400_raises_the_bad_request_error_with_its_parsed_and_raw_body
    assert_status_error(
      respond: {
        status: 400,
        headers: {"Content-Type" => "application/json"},
        body: "{\"error\":\"Invalid event\",\"details\":\"name is required\"}"
      },
      method: :get,
      error_class: OursprivacyIngest::Errors::BadRequestError,
      status: 400,
      body: {error: "Invalid event", details: "name is required"},
      raw_body: "{\"error\":\"Invalid event\",\"details\":\"name is required\"}",
      message_excludes: []
    )
  end

  private def assert_status_error(
    respond:,
    method:,
    error_class:,
    status:,
    body:,
    raw_body:,
    message_excludes:
  )
    error = serve(respond) do |server|
      client = OursprivacyIngest::Client.new(base_url: "http://127.0.0.1:#{server.addr[1]}", max_retries: 0)
      assert_raises(error_class) { client.request(method: method, path: "conformance") }
    end
    outputs = [error.message, error.to_s, error.inspect, error.full_message(highlight: false)]

    assert_equal(status, error.status)
    if body.nil?
      # A body that isn't JSON can be read from the error, and its message shows the text.
      content = error.body.is_a?(StringIO) ? error.body.read : error.body
      assert_equal(raw_body, content)
      assert_includes(error.message, raw_body.inspect) if message_excludes.empty?
    else
      assert_equal(body, error.body)
    end
    message_excludes.product(outputs) { |text, output| refute_includes(output, text) }
  end

  # Answers one request on a free loopback port.
  private def serve(respond)
    server = TCPServer.new("127.0.0.1", 0)
    responder = Thread.new do
      socket = server.accept
      nil until [nil, "\r\n"].include?(socket.gets)
      headers = {
        **respond.fetch(:headers),
        "Content-Length" => respond.fetch(:body).bytesize,
        "Connection" => "close"
      }
      socket.write("HTTP/1.1 #{respond.fetch(:status)} Conformance\r\n")
      socket.write(*headers.map { |name, value| "#{name}: #{value}\r\n" }, "\r\n", respond.fetch(:body))
      socket.close
    end
    yield(server)
  ensure
    responder&.kill
    server&.close
  end
end
