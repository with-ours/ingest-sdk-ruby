# frozen_string_literal: true

require_relative "../test_helper"

class OursprivacyIngest::Test::RedactTest < Minitest::Test
  FIELD = "token"
  SECRET = "SENTINEL_SECRET_DO_NOT_LOG"
  Redact = OursprivacyIngest::Internal::Redact

  def test_text_redacts_pairs
    {
      "Unauthorized: #{FIELD}=#{SECRET}" => "Unauthorized: #{FIELD}=***",
      "a=1&#{FIELD}=#{SECRET}&b=2" => "a=1&#{FIELD}=***&b=2",
      "Headers: #{FIELD}: #{SECRET} rejected" => "Headers: #{FIELD}: *** rejected",
      "- #{FIELD}: #{SECRET}" => "- #{FIELD}: ***",
      "{ #{FIELD}: #{SECRET} }" => "{ #{FIELD}: *** }",
      "{\"#{FIELD}\": \"#{SECRET} unterminated" => "{\"#{FIELD}\": \"***\"",
      "'#{FIELD}': 'two #{SECRET}', 'b': 1" => "'#{FIELD}': '***', 'b': 1",
      "#{FIELD}=\"two \\\" #{SECRET}\" kept" => "#{FIELD}=\"***\" kept",
      "\\\"#{FIELD}\\\":\\\"two #{SECRET}\\\",\\\"b\\\":1" => "\\\"#{FIELD}\\\":\\\"***\\\",\\\"b\\\":1",
      "\"#{FIELD}\"=>\"#{SECRET}\"" => "\"#{FIELD}\"=>\"***\"",
      "x\\n#{FIELD}=#{SECRET}" => "x\\n#{FIELD}=***",
      "x?a=1\\u0026#{FIELD}=#{SECRET}" => "x?a=1\\u0026#{FIELD}=***",
      "x?a=1\\u005cu0026#{FIELD}=#{SECRET}" => "x?a=1\\u005cu0026#{FIELD}=***",
      "ok\n  #{FIELD}: two #{SECRET}\nkept" => "ok\n  #{FIELD}: ***\nkept",
      "sent Authorization: Bearer #{SECRET}\r\nkept" => "sent Authorization: ***\r\nkept",
      "sent Cookie: a=b; c=#{SECRET}" => "sent Cookie: ***",
      "X-Api-Key: #{SECRET}" => "X-Api-Key: ***",
      "bad #{FIELD}: Bearer #{SECRET} kept" => "bad #{FIELD}: *** kept",
      "#{FIELD}=password=#{SECRET}" => "#{FIELD}=***",
      "bad #{FIELD}: password = #{SECRET}" => "bad #{FIELD}: *** = ***",
      "bad #{FIELD}: {a #{SECRET}} kept" => "bad #{FIELD}: *** kept",
      # Only the next word of a sentence is taken for a value.
      "Invalid #{FIELD}: the key was revoked" => "Invalid #{FIELD}: *** key was revoked",
      "caf\u00e9 #{FIELD}=#{SECRET}\u00e9 caf\u00e9" => "caf\u00e9 #{FIELD}=*** caf\u00e9"
    }.each { |text, expected| assert_equal(expected, Redact.text(text)) }
  end

  def test_text_redacts_json_and_the_strings_in_it
    {
      "{\"error\":\"bad #{FIELD}=#{SECRET}\",\"b\":\"<i>\"}" => "{\"error\":\"bad #{FIELD}=***\",\"b\":\"<i>\"}",
      "{\"error\":\"a\\n#{FIELD}: two #{SECRET}\\n<b>\"}" => "{\"error\":\"a\\n#{FIELD}: ***\\n<b>\"}",
      "{\"error\":\"{\\\"#{FIELD}\\\":\\\"#{SECRET}\\\"}\"}" => "{\"error\":\"{\\\"#{FIELD}\\\":\\\"***\\\"}\"}",
      "\"bad #{FIELD}=#{SECRET}\"" => "\"bad #{FIELD}=***\"",
      # Escapes in a field name are read, and the rest of the body is kept as it was sent.
      "{\"\\u0070assword\":\"#{SECRET}\", \"id\": 12345678901234567890}" =>
        "{\"\\u0070assword\":\"***\", \"id\": 12345678901234567890}",
      "{\"a\": [{\"#{FIELD}\" : [\"#{SECRET}\", {\"b\": \"}\"}]}, 1e3]}" => "{\"a\": [{\"#{FIELD}\" : \"***\"}, 1e3]}"
    }.each { |text, expected| assert_equal(expected, Redact.text(text)) }

    # A slash in a string isn't a comment.
    assert_equal(
      "{\"a\":\"b/c\",\"d\":\"#{FIELD}=***\"}",
      Redact.text("{\"a\":\"b/c\",\"d\":\"#{FIELD}=#{SECRET}\"}")
    )
  end

  # Ruby's parser accepts comments in some versions. They may hold pairs, or quotes that aren't a string's.
  def test_text_redacts_comments_in_json
    {
      "{/* \" */\"a\":\"#{FIELD}=#{SECRET}\"}" => "{/* \" */\"a\":\"#{FIELD}=***\"}",
      "{\"error\":\"x\"} /* #{FIELD}=#{SECRET} */" => "{\"error\":\"x\"} /* #{FIELD}=*** */",
      "{\"error\":\"x\"} // \"#{FIELD}=#{SECRET}" => "{\"error\":\"x\"} // \"#{FIELD}=***",
      # No strings.
      "[1] // #{FIELD}=#{SECRET}\n" => "[1] // #{FIELD}=***\n",
      "{\"a\":1 /* #{FIELD}=#{SECRET} */}" => "{\"a\":1 /* #{FIELD}=*** */}"
    }.each { |text, expected| assert_equal(expected, Redact.text(text)) }
  end

  # Ruby's parser stops at 100 levels, so the strings in JSON nested deeper can't be read.
  def test_text_replaces_json_nested_too_deep
    nest = ->(levels) { "#{'[' * levels}\"\\u0022#{FIELD}\\u0022:\\u0022#{SECRET}\\u0022\"#{']' * levels}" }
    refute_includes(Redact.text(nest.call(100)), SECRET)
    assert_equal("***", Redact.text(nest.call(101)))
    assert_equal("***", Redact.text(nest.call(100_000)))
    assert_equal(
      "{\"a\":\"***\",\"b\":\"still_visible\"}",
      Redact.text(JSON.generate({a: nest.call(101), b: "still_visible"}))
    )
  end

  def test_text_keeps_the_rest
    [
      "",
      "not json",
      "Invalid #{FIELD}",
      "The #{FIELD} has expired. Create another one: see the docs.",
      "x_#{FIELD}=kept other-#{FIELD}: kept #{FIELD}s=kept",
      "#{FIELD}=&a=1",
      "{\"error\":\"missing #{FIELD}:\",\"b\":\"kept\"}",
      "{\"event\": \"x\", \"id\": 12345678901234567890}",
      "<html>\r\n<h1>502: Bad Gateway</h1>\r\n</html>"
    ].each { assert_equal(_1, Redact.text(_1)) }
  end

  def test_text_reads_any_bytes
    redacted = Redact.text("\xff\xfe #{FIELD}=#{SECRET}\xff \xc3".b)
    assert_equal("\xff\xfe #{FIELD}=*** \xc3".b, redacted)
    assert_equal(Encoding::BINARY, redacted.encoding)

    invalid = "{\"a\xff\":\"#{FIELD}=#{SECRET}\xff\"}"
    assert_equal(Encoding::UTF_8, Redact.text(invalid).encoding)
    refute_includes(Redact.text(invalid).b, SECRET)
    refute_includes(Redact.text("{\"a\":\"\\ud800 #{FIELD}=#{SECRET}\"}").b, SECRET)
    refute_includes(Redact.text("#{FIELD}=#{SECRET}".force_encoding("UTF-16")).b, SECRET.byteslice(0, 2))
  end

  def test_text_is_not_changed_in_place
    text = "#{FIELD}=#{SECRET}".freeze
    assert_equal("#{FIELD}=***", Redact.text(text))
    assert_equal("#{FIELD}=#{SECRET}", text)
  end

  # A body may echo text that repeats a name, so the time must stay linear in its size.
  def test_text_reads_repeated_names_in_linear_time
    [
      "#{FIELD}:[",
      "#{FIELD}=",
      "#{FIELD}: ",
      "cookie:a ",
      "#{FIELD}: [a ",
      "\"#{FIELD}\":[",
      "#{FIELD}:'\"",
      "#{FIELD}:\\",
      "\\\"",
      "\"\" ",
      "\\u005c",
      "\"#{FIELD}"
    ].each do |repeated|
      text = (repeated * (1 << 15)) + ("]" * (1 << 15))
      [text, JSON.generate({message: text}), "{\"message\":\"#{text}\"}"].each do |body|
        redacted = assert_fast(repeated) { Redact.text(body) }
        assert_operator(redacted.bytesize, :<=, 2 * body.bytesize)
      end
    end
  end

  def test_text_reads_values_quoted_at_different_depths_in_linear_time
    text = (1..2000).map { "#{FIELD}:#{'\\' * _1}\"" }.join
    redacted = assert_fast("quotes at growing depth") { Redact.text(text) }
    assert_operator(redacted.bytesize, :<, text.bytesize)
  end

  # Text in a JSON string may be JSON too. Each level can double the escapes, so the depth has a limit,
  # past which a string that holds JSON is replaced.
  def test_text_limits_the_json_read_inside_strings
    [
      ["\"", "\""],
      ["{\"a\":\"", "\"}"],
      # Not JSON until the bare value is replaced.
      ["{\"#{FIELD}\":x,\"a\":\"", "\"}"]
    ].each do |before, after|
      body = "#{FIELD}=#{SECRET} \""
      16.times do
        body = before + body.gsub(/["\\]/, "\"" => "\\u0022", "\\" => "\\u005c") + after
        redacted = Redact.text(body)
        refute_includes(redacted, SECRET)
        assert_includes(redacted, "***")
        assert_operator(redacted.bytesize, :<, 10 * body.bytesize)
      end
    end
  end

  def test_value_redacts_a_copy_at_any_depth
    time = Time.at(0)
    body = {
      :event => "still_visible",
      FIELD => SECRET,
      :nested => [{FIELD.to_sym => [SECRET, {a: SECRET}]}, "#{FIELD}=#{SECRET}", 1, nil],
      :"#{FIELD}=#{SECRET}" => time
    }
    original = Marshal.load(Marshal.dump(body))

    assert_equal(
      {
        :event => "still_visible",
        FIELD => "***",
        :nested => [{FIELD.to_sym => "***"}, "#{FIELD}=***", 1, nil],
        :"#{FIELD}=***" => time
      },
      Redact.value(body)
    )
    assert_equal(original, body)
  end

  def test_value_copies_each_object_once
    shared = {event: "still_visible", FIELD => SECRET}
    copy = Redact.value([shared, {a: shared}])
    assert_same(copy.fetch(0), copy.fetch(1).fetch(:a))

    parent = {event: "still_visible"}
    parent[:children] = [{parent: parent}, {parent: parent}]
    assert_equal({event: "still_visible", children: [{parent: "***"}, {parent: "***"}]}, Redact.value(parent))
  end

  def test_value_replaces_what_is_nested_too_deep
    body = {FIELD => SECRET}
    50_000.times { body = [body] }
    redacted = Redact.value(body).to_s
    refute_includes(redacted, SECRET)
    assert_includes(redacted, "***")
  end

  def test_url_redacts_the_query
    {
      "a=1&#{FIELD}=#{SECRET}&b=%20" => "a=1&#{FIELD}=***&b=%20",
      "user%5B#{FIELD}%5D=#{SECRET}" => "user%5B#{FIELD}%5D=***",
      "next=%2Fx%3F#{FIELD}%3D#{SECRET}" => "next=***",
      "#{FIELD}=#{SECRET}##{FIELD}" => "#{FIELD}=***##{FIELD}",
      "#{FIELD}=%#{SECRET}" => "#{FIELD}=***",
      "%ff=%ff&#{FIELD}=&a&" => "%ff=%ff&#{FIELD}=&a&",
      "" => ""
    }.each do |query, expected|
      assert_equal("https://example.test/x?#{expected}", Redact.url("https://example.test/x?#{query}"))
    end
    ["", "/x", "https://example.test/#{FIELD}=a#?#{FIELD}=b"].each { assert_equal(_1, Redact.url(_1)) }
  end

  # Counts this thread's own time, because tests run in parallel.
  private def assert_fast(name)
    start = Process.clock_gettime(Process::CLOCK_THREAD_CPUTIME_ID)
    result = yield
    seconds = Process.clock_gettime(Process::CLOCK_THREAD_CPUTIME_ID) - start
    assert_operator(seconds, :<, 3, "#{name.inspect} took #{seconds} seconds")
    result
  end
end
