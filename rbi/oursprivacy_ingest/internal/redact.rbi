# typed: strong

module OursprivacyIngest
  module Internal
    # @api private
    module Redact
      PLACEHOLDER = "***"

      # Field names in lower case, without underscores or hyphens.
      SENSITIVE_FIELDS =
        T.let(
          %w[
            accesstoken
            apikey
            clientsecret
            password
            refreshtoken
            token
          ].freeze,
          T::Array[String]
        )

      # The header names that aren't field names, in the same form.
      SENSITIVE_HEADERS =
        T.let(
          %w[authorization cookie setcookie xapikey].freeze,
          T::Array[String]
        )

      # How many levels of JSON inside JSON strings are read. Each level can double the
      # escapes, so a deeper one is replaced instead.
      MAX_STRING_DEPTH = 4

      # How many levels of hashes and arrays are copied. A deeper one is replaced
      # instead.
      MAX_VALUE_DEPTH = 100

      # How many times over a text is scanned for quoted and bracketed values. Only text
      # built to be slow needs more, and all of it after that point is replaced.
      MAX_VALUE_SCANS = 8

      NAME = T.let(/[A-Za-z0-9_-]/, Regexp)

      NOT_NAME = T.let(/[^A-Za-z0-9_-]/, Regexp)

      NOT_BRACKET = T.let(/[^\[\]]/, Regexp)

      NOT_BACKSLASH = T.let(/[^\\]/, Regexp)

      NOT_BLANK = T.let(/[^ \t]/, Regexp)

      NOT_SPACE = T.let(/[^ \t\r\n]/, Regexp)

      NOT_SEPARATOR = T.let(/[^:=]/, Regexp)

      JSON_VALUE_STOP = T.let(/[", \t\r\n{}\[\]]/, Regexp)

      JSON_NESTED_STOP = T.let(/["{}\[\]]/, Regexp)

      WORD_STOP = T.let(/[ \t\r\n&<"]/, Regexp)

      LINE_STOP = T.let(/[\r\n]/, Regexp)

      INVALID_ESCAPE = T.let(%r{\\[^"/bfnrtu]}, Regexp)

      class << self
        # @api private
        #
        # Returns a copy of an error body or a model's data with sensitive values
        # replaced, for error messages and string representations only. Each Hash and
        # Array is copied once, and one that holds itself is replaced.
        sig do
          params(
            input: T.anything,
            depth: Integer,
            copies: T::Hash[T.anything, T.anything]
          ).returns(T.anything)
        end
        def value(input, depth: 0, copies: {}.compare_by_identity)
        end

        # @api private
        #
        # Returns what an error message shows of a response body. `input` can still be
        # read afterward.
        sig { params(input: T.anything).returns(T.anything) }
        def body(input)
        end

        # @api private
        #
        # Returns text with sensitive values replaced: in JSON, the values of sensitive
        # fields at any depth, and in any text, including the strings of a JSON body, the
        # values of `key=value` and `key: value` pairs.
        sig { params(input: String, depth: Integer).returns(String) }
        def text(input, depth: 0)
        end

        # @api private
        #
        # Returns a URL with the values of sensitive query parameters replaced.
        sig { params(input: String).returns(String) }
        def url(input)
        end

        # @api private
        sig { params(name: String).returns(String) }
        private def normalize(name)
        end

        # @api private
        sig { params(name: String).returns(T::Boolean) }
        private def sensitive_header?(name)
        end

        # @api private
        sig { params(name: String).returns(T::Boolean) }
        private def sensitive?(name)
        end

        # @api private
        #
        # Most text has no sensitive name, or an escape that could hide one, and is only
        # read once.
        sig { params(text: String).returns(T::Boolean) }
        private def may_hold_secret?(text)
        end

        # @api private
        #
        # Every method from here on reads binary text, whose bytes can be looked up by
        # position in constant time.
        sig { params(text: String, depth: Integer).returns(String) }
        private def redact_bytes(text, depth:)
        end

        # @api private
        sig { params(text: String).returns(T::Boolean) }
        private def json?(text)
        end

        # @api private
        sig { params(text: String).returns(T.anything) }
        private def parse_json(text)
        end

        # @api private
        #
        # Returns where `stop` first matches at or after `start`, or the end of the text.
        sig do
          params(text: String, stop: Regexp, start: Integer).returns(Integer)
        end
        private def skip(text, stop, start)
        end

        # @api private
        #
        # Returns how many backslashes end at `stop`, without looking before `start`.
        sig do
          params(text: String, start: Integer, stop: Integer).returns(Integer)
        end
        private def count_backslashes(text, start, stop)
        end

        # @api private
        #
        # Returns the quote that closes the JSON string whose text starts at `start`.
        sig { params(text: String, start: Integer).returns(T.nilable(Integer)) }
        private def closing_quote(text, start)
        end

        # @api private
        #
        # Returns where the JSON value at `start` ends.
        sig { params(text: String, start: Integer).returns(Integer) }
        private def json_value_end(text, start)
        end

        # @api private
        #
        # Returns where a quoted value that starts at `start` ends. The quote that opened
        # it had `depth` backslashes before it, as it has when the text is itself an
        # escaped string.
        sig do
          params(
            text: String,
            start: Integer,
            quote: String,
            depth: Integer
          ).returns(Integer)
        end
        private def quoted_value_end(text, start, quote:, depth:)
        end

        # @api private
        #
        # Replaces the values of sensitive JSON fields, in text that may not be valid
        # JSON.
        sig { params(text: String).returns(String) }
        private def redact_fields(text)
        end

        # @api private
        sig { params(key: String).returns(T::Boolean) }
        private def sensitive_key?(key)
        end

        # @api private
        #
        # Redacts each string in valid JSON, which may itself hold JSON, and keeps the
        # rest as it is.
        sig { params(json: String, depth: Integer).returns(String) }
        private def redact_strings(json, depth:)
        end

        # @api private
        #
        # Replaces the values of `key=value` and `key: value` pairs in text that isn't
        # JSON.
        sig { params(text: String).returns(String) }
        private def redact_pairs(text)
        end

        # @api private
        #
        # Returns where the value after a name that ends at `index` starts, or nil when
        # the name has no separator.
        sig { params(text: String, index: Integer).returns(T.nilable(Integer)) }
        private def pair_value_start(text, index)
        end

        # @api private
        #
        # Reports whether a name is sensitive without the rest of the escape it starts
        # with, as in `\ntoken`.
        sig { params(name: String).returns(T::Boolean) }
        private def sensitive_escaped?(name)
        end

        # @api private
        #
        # Reports whether only blanks separate `index` from the start of its line.
        sig { params(text: String, index: Integer).returns(T::Boolean) }
        private def starts_line?(text, index)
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
        sig do
          params(
            text: String,
            start: Integer,
            line: T::Boolean,
            ends: T::Hash[Symbol, Integer]
          ).returns(T::Array[Integer])
        end
        private def pair_value(text, start, line:, ends:)
        end

        # @api private
        sig { params(text: String, start: Integer).returns(Integer) }
        private def skip_auth_scheme(text, start)
        end

        # @api private
        #
        # Reports whether a query parameter's value holds a secret, or any part of a name
        # like `user[token]` does.
        sig { params(key: String, value: String).returns(T::Boolean) }
        private def sensitive_param?(key, value)
        end

        # @api private
        sig { params(text: String).returns(String) }
        private def decode_param(text)
        end
      end
    end
  end
end
