# frozen_string_literal: true

module OursprivacyIngest
  module Internal
    # @api private
    module Redact
      PLACEHOLDER = "***"

      # @type [Array<String>]
      #
      # Field names in lower case, without underscores or hyphens.
      SENSITIVE_FIELDS = %w[accesstoken apikey clientsecret password refreshtoken token].freeze

      # @type [Array<String>]
      #
      # The header names that aren't field names, in the same form.
      SENSITIVE_HEADERS = %w[authorization cookie setcookie xapikey].freeze

      # How many levels of JSON inside JSON strings are read. Each level can double the
      # escapes, so a deeper one is replaced instead.
      MAX_STRING_DEPTH = 4

      # How many levels of hashes and arrays are copied. A deeper one is replaced
      # instead.
      MAX_VALUE_DEPTH = 100

      # How many times over a text is scanned for quoted and bracketed values. Only text
      # built to be slow needs more, and all of it after that point is replaced.
      MAX_VALUE_SCANS = 8

      # @type [Regexp]
      NAME = /[A-Za-z0-9_-]/

      # @type [Regexp]
      NOT_NAME = /[^A-Za-z0-9_-]/

      # @type [Regexp]
      NOT_BRACKET = /[^\[\]]/

      # @type [Regexp]
      NOT_BACKSLASH = /[^\\]/

      # @type [Regexp]
      NOT_BLANK = /[^ \t]/

      # @type [Regexp]
      NOT_SPACE = /[^ \t\r\n]/

      # @type [Regexp]
      NOT_SEPARATOR = /[^:=]/

      # @type [Regexp]
      JSON_VALUE_STOP = /[", \t\r\n{}\[\]]/

      # @type [Regexp]
      JSON_NESTED_STOP = /["{}\[\]]/

      # @type [Regexp]
      WORD_STOP = /[ \t\r\n&<"]/

      # @type [Regexp]
      LINE_STOP = /[\r\n]/

      # @type [Regexp]
      INVALID_ESCAPE = %r{\\[^"/bfnrtu]}

      class << self
        # @api private
        #
        # Returns a copy of an error body or a model's data with sensitive values
        # replaced, for error messages and string representations only. Each Hash and
        # Array is copied once, and one that holds itself is replaced.
        #
        # @param input [Object]
        # @param depth [Integer]
        # @param copies [Hash{Object=>Object}]
        #
        # @return [Object]
        def value(input, depth: 0, copies: {}.compare_by_identity)
          case input
          in String
            text(input, depth: 1)
          in Hash | Array if depth > MAX_VALUE_DEPTH
            PLACEHOLDER
          in Hash | Array if copies.key?(input)
            copies.fetch(input)
          in Hash
            copies[input] = PLACEHOLDER
            copies[input] = input.to_h do |key, item|
              name = key.is_a?(String) || key.is_a?(Symbol) ? text(key.to_s, depth: 1) : key
              name = name.to_sym if key.is_a?(Symbol)
              [name, sensitive?(key.to_s) ? PLACEHOLDER : value(item, depth: depth.succ, copies: copies)]
            end
          in Array
            copies[input] = PLACEHOLDER
            copies[input] = input.map { value(_1, depth: depth.succ, copies: copies) }
          else
            input
          end
        end

        # @api private
        #
        # Returns what an error message shows of a response body. `input` can still be
        # read afterward.
        #
        # @param input [Object]
        #
        # @return [Object]
        def body(input)
          content = input.is_a?(StringIO) ? input.string : input
          return value(content) unless content.is_a?(String)

          utf8 = content.encoding == Encoding::BINARY ? content.dup.force_encoding(Encoding::UTF_8) : content
          text(utf8.valid_encoding? ? utf8 : content)
        end

        # @api private
        #
        # Returns text with sensitive values replaced: in JSON, the values of sensitive
        # fields at any depth, and in any text, including the strings of a JSON body, the
        # values of `key=value` and `key: value` pairs.
        #
        # @param input [String]
        # @param depth [Integer]
        #
        # @return [String]
        def text(input, depth: 0)
          content = if input.encoding.ascii_compatible?
            input
          else
            input.encode(
              Encoding::UTF_8,
              invalid: :replace,
              undef: :replace
            )
          end
          return content unless may_hold_secret?(content)

          redact_bytes(content.b, depth: depth).force_encoding(content.encoding)
        rescue EncodingError, JSON::JSONError
          PLACEHOLDER
        end

        # @api private
        #
        # Returns a URL with the values of sensitive query parameters replaced.
        #
        # @param input [String]
        #
        # @return [String]
        def url(input)
          head, hash, fragment = input.partition("#")
          path, mark, query = head.partition("?")
          params = query.split("&", -1).map do |param|
            key, _, value = param.partition("=")
            !value.empty? && sensitive_param?(key, value) ? "#{key}=#{PLACEHOLDER}" : param
          end
          [path, mark, params.join("&"), hash, fragment].join
        end

        # @api private
        #
        # @param name [String]
        #
        # @return [String]
        private def normalize(name)
          name.dup.force_encoding(Encoding::UTF_8).scrub.downcase.delete("_-")
        end

        # @api private
        #
        # @param name [String]
        #
        # @return [Boolean]
        private def sensitive_header?(name) = SENSITIVE_HEADERS.include?(normalize(name))

        # @api private
        #
        # @param name [String]
        #
        # @return [Boolean]
        private def sensitive?(name) = SENSITIVE_FIELDS.include?(normalize(name)) || sensitive_header?(name)

        # @api private
        #
        # Most text has no sensitive name, or an escape that could hide one, and is only
        # read once.
        #
        # @param text [String]
        #
        # @return [Boolean]
        private def may_hold_secret?(text)
          name = normalize(text)
          name.include?("\\") || [*SENSITIVE_FIELDS, *SENSITIVE_HEADERS].any? { name.include?(_1) }
        end

        # @api private
        #
        # Every method from here on reads binary text, whose bytes can be looked up by
        # position in constant time.
        #
        # @param text [String]
        # @param depth [Integer]
        #
        # @return [String]
        private def redact_bytes(text, depth:)
          redacted = redact_fields(text)
          return redact_pairs(redacted) unless json?(redacted)

          depth > MAX_STRING_DEPTH ? PLACEHOLDER.b : redact_strings(redacted, depth: depth.succ)
        rescue JSON::NestingError
          # The parser stops at its own limit, so the strings in this text can't be read.
          PLACEHOLDER.b
        end

        # @api private
        #
        # @param text [String]
        #
        # @return [Boolean]
        private def json?(text)
          start = text.index(NOT_SPACE)
          return false unless start && '"{['.include?(text[start])
          # Ruby's parser accepts escapes that JSON doesn't have.
          return false if text.gsub("\\\\", "").match?(INVALID_ESCAPE)

          parse_json(text)
          true
        rescue JSON::NestingError
          raise
        rescue JSON::ParserError, EncodingError, ArgumentError
          false
        end

        # @api private
        #
        # @param text [String]
        #
        # @return [Object]
        private def parse_json(text) = JSON.parse(text, allow_duplicate_key: true)

        # @api private
        #
        # Returns where `stop` first matches at or after `start`, or the end of the text.
        #
        # @param text [String]
        # @param stop [Regexp]
        # @param start [Integer]
        #
        # @return [Integer]
        private def skip(text, stop, start) = text.index(stop, start) || text.bytesize

        # @api private
        #
        # Returns how many backslashes end at `stop`, without looking before `start`.
        #
        # @param text [String]
        # @param start [Integer]
        # @param stop [Integer]
        #
        # @return [Integer]
        private def count_backslashes(text, start, stop)
          index = stop
          index -= 1 while index > start && text.getbyte(index - 1) == 92
          stop - index
        end

        # @api private
        #
        # Returns the quote that closes the JSON string whose text starts at `start`.
        #
        # @param text [String]
        # @param start [Integer]
        #
        # @return [Integer, nil]
        private def closing_quote(text, start)
          index = text.index('"', start)
          index = text.index('"', index + 1) while index && count_backslashes(text, start, index).odd?
          index
        end

        # @api private
        #
        # Returns where the JSON value at `start` ends.
        #
        # @param text [String]
        # @param start [Integer]
        #
        # @return [Integer]
        private def json_value_end(text, start)
          depth = 0
          index = start
          while (index = text.index(depth.zero? ? JSON_VALUE_STOP : JSON_NESTED_STOP, index))
            case text[index]
            in '"'
              index = closing_quote(text, index + 1)
              return text.bytesize if index.nil?
              return index + 1 if depth.zero?
            in "{" | "["
              depth += 1
            in "}" | "]"
              return index if depth.zero?
              depth -= 1
              return index + 1 if depth.zero?
            else
              return index
            end
            index += 1
          end
          text.bytesize
        end

        # @api private
        #
        # Returns where a quoted value that starts at `start` ends. The quote that opened
        # it had `depth` backslashes before it, as it has when the text is itself an
        # escaped string.
        #
        # @param text [String]
        # @param start [Integer]
        # @param quote [String]
        # @param depth [Integer]
        #
        # @return [Integer]
        private def quoted_value_end(text, start, quote:, depth:)
          index = start - 1
          while (index = text.index(quote, index + 1))
            slashes = count_backslashes(text, start, index)
            if slashes <= depth || ((slashes - depth) % (2 * (depth + 1))).zero?
              return index - [slashes, depth].min
            end
          end
          text.bytesize
        end

        # @api private
        #
        # Replaces the values of sensitive JSON fields, in text that may not be valid
        # JSON.
        #
        # @param text [String]
        #
        # @return [String]
        private def redact_fields(text)
          out = String.new
          kept = 0
          open = text.index('"')
          while open && (close = closing_quote(text, open + 1))
            colon = skip(text, NOT_SPACE, close + 1)
            unless text[colon] == ":"
              open = close
              next
            end
            start = stop = skip(text, NOT_SPACE, colon + 1)
            if sensitive_key?(text.byteslice((open + 1)...close))
              stop = json_value_end(text, start)
              out << text.byteslice(kept...start) << '"' << PLACEHOLDER << '"'
              kept = stop
            end
            open = text.index('"', stop)
          end
          kept.zero? ? text : out << text.byteslice(kept..)
        end

        # @api private
        #
        # @param key [String]
        #
        # @return [Boolean]
        private def sensitive_key?(key)
          sensitive?(key.include?("\\") ? parse_json("\"#{key}\"") : key)
        rescue JSON::ParserError, EncodingError, ArgumentError
          sensitive?(key)
        end

        # @api private
        #
        # Redacts each string in valid JSON, which may itself hold JSON, and keeps the
        # rest as it is.
        #
        # @param json [String]
        # @param depth [Integer]
        #
        # @return [String]
        private def redact_strings(json, depth:)
          out = String.new
          kept = 0
          stop = 0
          while (open = json.index('"', stop))
            # Ruby's parser may allow comments, which may hold pairs, or quotes that aren't a string's.
            return redact_pairs(json) if json.byteslice(stop...open).include?("/")

            stop = closing_quote(json, open + 1) + 1
            literal = json.byteslice(open...stop)
            next unless may_hold_secret?(literal)

            text = parse_json(literal).b
            redacted = redact_bytes(text, depth: depth)
            next if redacted == text

            out << json.byteslice(kept...open) << JSON.generate(redacted.force_encoding(Encoding::UTF_8).scrub).b
            kept = stop
          end
          return redact_pairs(json) if json.byteslice(stop..).include?("/")

          kept.zero? ? json : out << json.byteslice(kept..)
        end

        # @api private
        #
        # Replaces the values of `key=value` and `key: value` pairs in text that isn't
        # JSON.
        #
        # @param text [String]
        #
        # @return [String]
        private def redact_pairs(text)
          out = String.new
          kept = 0
          ends = {word: 0, line: 0, scanned: 0}
          index = 0
          while kept < text.bytesize && (from = text.index(NAME, index))
            index = name_end = skip(text, NOT_NAME, from)
            start = pair_value_start(text, name_end)
            next if start.nil?

            index = start
            name = text.byteslice(from...name_end)
            escaped = from.positive? && text[from - 1] == "\\"
            next unless sensitive?(name) || (escaped && sensitive_escaped?(name))

            line = sensitive_header?(name) ||
                   (text.byteslice(name_end...start).include?(":") && starts_line?(text, from))
            start, stop = pair_value(text, start, line: line, ends: ends)
            next if stop <= start || stop <= kept

            # A value that starts inside the previous one extends it.
            out << text.byteslice(kept...start) << PLACEHOLDER if start >= kept
            kept = stop
          end
          kept.zero? ? text : out << text.byteslice(kept..)
        end

        # @api private
        #
        # Returns where the value after a name that ends at `index` starts, or nil when
        # the name has no separator.
        #
        # @param text [String]
        # @param index [Integer]
        #
        # @return [Integer, nil]
        private def pair_value_start(text, index)
          index = skip(text, NOT_BRACKET, index)
          quote = skip(text, NOT_BACKSLASH, index)
          index = quote + 1 if ['"', "'"].include?(text[quote])
          index = skip(text, NOT_BLANK, index)
          return unless [":", "="].include?(text[index])

          index = skip(text, NOT_SEPARATOR, index)
          index += 1 if text[index] == ">"
          skip(text, NOT_BLANK, index)
        end

        # @api private
        #
        # Reports whether a name is sensitive without the rest of the escape it starts
        # with, as in `\ntoken`.
        #
        # @param name [String]
        #
        # @return [Boolean]
        private def sensitive_escaped?(name)
          start = 0
          start += 5 while name.byteslice(start, 5).casecmp?("u005c")
          [start, start + 1, start + 5].any? { sensitive?(name.byteslice(_1..).to_s) }
        end

        # @api private
        #
        # Reports whether only blanks separate `index` from the start of its line.
        #
        # @param text [String]
        # @param index [Integer]
        #
        # @return [Boolean]
        private def starts_line?(text, index)
          before = index.zero? ? nil : text.rindex(NOT_BLANK, index - 1)
          before.nil? || ["\r", "\n"].include?(text[before])
        end

        # @api private
        #
        # Returns where the value at `start` starts and ends. A quoted value ends at its
        # closing quote. A bare value runs to the end of the line when the name is a
        # header's or starts the line, as a header does, and otherwise to the next space
        # or separator, so that the rest of a sentence is kept.
        #
        # `ends` holds where the last bare values ended, which is also the end of one that
        # starts inside them, and how much text was scanned for quoted and bracketed
        # values.
        #
        # @param text [String]
        # @param start [Integer]
        # @param line [Boolean]
        # @param ends [Hash{Symbol=>Integer}]
        #
        # @return [Array<Integer>]
        private def pair_value(text, start, line:, ends:)
          quote = skip(text, NOT_BACKSLASH, start)
          quoted = ['"', "'"].include?(text[quote])
          if quoted || ["{", "["].include?(text[start])
            from = quoted ? quote + 1 : start
            return [from, text.bytesize] if ends.fetch(:scanned) > MAX_VALUE_SCANS * text.bytesize

            stop =
              if quoted
                quoted_value_end(text, from, quote: text[quote], depth: quote - start)
              else
                json_value_end(text, from)
              end
            ends[:scanned] += stop - from
            return [from, stop]
          end

          from = line ? start : skip_auth_scheme(text, start)
          key, pattern = line ? [:line, LINE_STOP] : [:word, WORD_STOP]
          ends[key] = skip(text, pattern, from) if from >= ends.fetch(key)
          [start, ends.fetch(key)]
        end

        # @api private
        #
        # @param text [String]
        # @param start [Integer]
        #
        # @return [Integer]
        private def skip_auth_scheme(text, start)
          scheme = %w[basic bearer].find { text.byteslice(start, _1.bytesize).to_s.casecmp?(_1) }
          return start if scheme.nil?

          stop = start + scheme.bytesize
          from = skip(text, NOT_BLANK, stop)
          from > stop ? from : start
        end

        # @api private
        #
        # Reports whether a query parameter's value holds a secret, or any part of a name
        # like `user[token]` does.
        #
        # @param key [String]
        # @param value [String]
        #
        # @return [Boolean]
        private def sensitive_param?(key, value)
          content = decode_param(value)
          decode_param(key).split(/[\[\].]/).any? { sensitive?(_1) } || text(content) != content
        end

        # @api private
        #
        # @param text [String]
        #
        # @return [String]
        private def decode_param(text)
          URI.decode_www_form_component(text).scrub
        rescue ArgumentError
          text
        end
      end
    end
  end
end
