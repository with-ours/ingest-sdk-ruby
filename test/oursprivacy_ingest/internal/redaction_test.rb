# frozen_string_literal: true

require_relative "../test_helper"

class OursprivacyIngest::Test::RedactionTest < Minitest::Test
  FIELD = "token"
  SECRET = "SENTINEL_SECRET_DO_NOT_LOG"

  class Login < OursprivacyIngest::Internal::Type::BaseModel
    required :user, String
    required :password, String
    optional :nested, -> { Login }
  end

  def login
    Login.new(user: "still_visible", password: SECRET, nested: {user: "nested", password: SECRET})
  end

  def test_printing_a_model_hides_secrets_at_any_depth
    {inspect: login.inspect, to_s: login.to_s, interpolated: "login: #{login}"}.each do |name, output|
      refute_includes(output, SECRET, name)
      assert_includes(output, "still_visible", name)
      assert_includes(output, "***", name)
    end
  end

  def test_data_and_serialization_keep_the_secret
    assert_equal(SECRET, login.password)
    assert_includes(login.to_json, SECRET)
    assert_includes(login.deep_to_h.to_s, SECRET)
  end

  def test_status_error_message_hides_echoed_secrets
    error = OursprivacyIngest::Errors::APIStatusError.new(
      url: URI("https://example.test/x"),
      status: 400,
      headers: {},
      body: {password: SECRET, code: "still_visible"},
      request: nil,
      response: nil
    )

    refute_includes(error.message, SECRET)
    refute_includes(error.inspect, SECRET)
    assert_includes(error.message, "still_visible")
    assert_equal(SECRET, error.body[:password])
  end

  def status_error(body: nil, url: "https://example.test/x", **options)
    OursprivacyIngest::Errors::APIStatusError.for(
      url: URI(url),
      status: 400,
      headers: {"x" => FIELD},
      body: body,
      request: nil,
      response: nil,
      **options
    )
  end

  def test_status_error_message_shows_a_text_body_without_its_secrets
    text = "still_visible: #{FIELD}=#{SECRET}"
    [StringIO.new(text), StringIO.new(text.b), text].each do |body|
      error = status_error(body: body)

      [error.message, error.inspect, error.full_message(highlight: false)].each do |output|
        refute_includes(output, SECRET)
        assert_includes(output, "still_visible: #{FIELD}=***")
      end
      assert_same(body, error.body)
      assert_equal(text, body.is_a?(StringIO) ? body.read : body)
    end
  end

  def test_status_error_message_shows_text_in_any_encoding
    assert_includes(status_error(body: StringIO.new("caf\u00e9".b)).message, "caf\u00e9")
    assert_includes(status_error(body: StringIO.new("\xff\xfe ok".b)).message, "ok")
    utf16 = "ok #{FIELD}=#{SECRET}".encode(Encoding::UTF_16LE)
    assert_includes(status_error(body: StringIO.new(utf16)).message, "ok #{FIELD}=***")
  end

  def test_status_error_message_hides_secrets_in_strings_queries_and_a_given_message
    error = status_error(body: {error: "bad #{FIELD}=#{SECRET}"}, url: "https://example.test/x?#{FIELD}=#{SECRET}&a=1")

    refute_includes(error.message, SECRET)
    assert_includes(error.message, "https://example.test/x?#{FIELD}=***&a=1")
    assert_includes(error.message, "bad #{FIELD}=***")
    assert_includes(error.body.fetch(:error), SECRET)
    assert_includes(error.url.to_s, SECRET)

    assert_equal("bad #{FIELD}=***", status_error(message: "bad #{FIELD}=#{SECRET}").message)
  end

  def test_printing_a_model_hides_secrets_in_its_strings
    model = Login.new(user: "https://example.test/x?#{FIELD}=#{SECRET}", password: "x")

    [model.to_s, model.inspect].each do |output|
      refute_includes(output, SECRET)
      assert_includes(output, "https://example.test/x?#{FIELD}=***")
    end
    assert_includes(model.user, SECRET)
  end

  def test_value_matches_any_spelling_of_a_name
    assert_equal(
      {"PassWord" => "***", list: [{pass_word: "***"}], text: "password"},
      OursprivacyIngest::Internal::Redact.value(
        {"PassWord" => "x", list: [{pass_word: ["y"]}], text: "password"}
      )
    )
  end
end
