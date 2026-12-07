# frozen_string_literal: true

require_relative "../../test_helper"

class OursprivacyIngest::Test::PrimitiveModelTest < Minitest::Test
  A = OursprivacyIngest::Internal::Type::ArrayOf[-> { Integer }]
  H = OursprivacyIngest::Internal::Type::HashOf[-> { Integer }, nil?: true]

  module E
    extend OursprivacyIngest::Internal::Type::Enum
  end

  module U
    extend OursprivacyIngest::Internal::Type::Union
  end

  class B < OursprivacyIngest::Internal::Type::BaseModel
    optional :a, Integer
    optional :b, B
  end

  def test_typing
    converters = [
      OursprivacyIngest::Internal::Type::Unknown,
      OursprivacyIngest::Internal::Type::Boolean,
      A,
      H,
      E,
      U,
      B
    ]

    converters.each do |conv|
      assert_pattern do
        conv => OursprivacyIngest::Internal::Type::Converter
      end
    end
  end

  def test_coerce
    cases = {
      [OursprivacyIngest::Internal::Type::Unknown, :a] => [{yes: 1}, :a],
      [NilClass, :a] => [{maybe: 1}, nil],
      [NilClass, nil] => [{yes: 1}, nil],
      [OursprivacyIngest::Internal::Type::Boolean, true] => [{yes: 1}, true],
      [OursprivacyIngest::Internal::Type::Boolean, "true"] => [{no: 1}, "true"],
      [Integer, 1] => [{yes: 1}, 1],
      [Integer, 1.0] => [{maybe: 1}, 1],
      [Integer, "1"] => [{maybe: 1}, 1],
      [Integer, "one"] => [{no: 1}, "one"],
      [Float, 1] => [{yes: 1}, 1.0],
      [Float, "1"] => [{maybe: 1}, 1.0],
      [Float, :one] => [{no: 1}, :one],
      [String, :str] => [{yes: 1}, "str"],
      [String, "str"] => [{yes: 1}, "str"],
      [String, 1] => [{maybe: 1}, "1"],
      [:a, "a"] => [{yes: 1}, :a],
      [Date, "1990-09-19"] => [{yes: 1}, Date.new(1990, 9, 19)],
      [Date, Date.new(1990, 9, 19)] => [{yes: 1}, Date.new(1990, 9, 19)],
      [Date, "one"] => [{no: 1}, "one"],
      [Time, "1990-09-19"] => [{yes: 1}, Time.new(1990, 9, 19)],
      [Time, Time.new(1990, 9, 19)] => [{yes: 1}, Time.new(1990, 9, 19)],
      [Time, "one"] => [{no: 1}, "one"]
    }

    cases.each do |lhs, rhs|
      target, input = lhs
      exactness, expect = rhs
      state = OursprivacyIngest::Internal::Type::Converter.new_coerce_state
      assert_pattern do
        OursprivacyIngest::Internal::Type::Converter.coerce(target, input, state: state) => ^expect
        state.fetch(:exactness).filter { _2.nonzero? }.to_h => ^exactness
      end
    end
  end

  def test_dump
    cases = {
      [
        OursprivacyIngest::Internal::Type::Unknown,
        B.new(a: "one", b: B.new(a: 1.0))
      ] => {a: "one", b: {a: 1}},
      [A, B.new(a: "one", b: B.new(a: 1.0))] => {a: "one", b: {a: 1}},
      [H, B.new(a: "one", b: B.new(a: 1.0))] => {a: "one", b: {a: 1}},
      [E, B.new(a: "one", b: B.new(a: 1.0))] => {a: "one", b: {a: 1}},
      [U, B.new(a: "one", b: B.new(a: 1.0))] => {a: "one", b: {a: 1}},
      [B, B.new(a: "one", b: B.new(a: 1.0))] => {a: "one", b: {a: 1}},
      [String, B.new(a: "one", b: B.new(a: 1.0))] => {a: "one", b: {a: 1}},
      [:b, B.new(a: "one", b: B.new(a: 1.0))] => {a: "one", b: {a: 1}},
      [nil, B.new(a: "one", b: B.new(a: 1.0))] => {a: "one", b: {a: 1}},
      [OursprivacyIngest::Internal::Type::Boolean, true] => true,
      [OursprivacyIngest::Internal::Type::Boolean, "true"] => "true",
      [Integer, "1"] => "1",
      [Float, 1] => 1,
      [String, "one"] => "one",
      [String, :one] => :one,
      [:a, :b] => :b,
      [:a, "a"] => "a",
      [String, StringIO.new("one")] => "one",
      [String, Pathname(__FILE__)] => OursprivacyIngest::FilePart
    }

    cases.each do
      target, input = _1
      expect = _2
      assert_pattern do
        OursprivacyIngest::Internal::Type::Converter.dump(target, input) => ^expect
      end
    end
  end

  def test_coerce_errors
    cases = {
      [Integer, "one"] => ArgumentError,
      [Float, "one"] => ArgumentError,
      [String, Time] => TypeError,
      [Date, "one"] => ArgumentError,
      [Time, "one"] => ArgumentError
    }

    cases.each do |testcase, expect|
      target, input = testcase
      state = OursprivacyIngest::Internal::Type::Converter.new_coerce_state
      OursprivacyIngest::Internal::Type::Converter.coerce(target, input, state: state)
      assert_pattern do
        state => {error: ^expect}
      end
    end
  end

  def test_dump_retry
    types = [
      OursprivacyIngest::Internal::Type::Unknown,
      OursprivacyIngest::Internal::Type::Boolean,
      A,
      H,
      E,
      U,
      B
    ]
    Pathname(__FILE__).open do |fd|
      cases = [
        fd,
        [fd],
        {a: fd},
        {a: {b: fd}}
      ]
      types.product(cases).each do |target, input|
        state = {can_retry: true}
        OursprivacyIngest::Internal::Type::Converter.dump(target, input, state: state)

        assert_pattern do
          state => {can_retry: false}
        end
      end
    end
  end
end

class OursprivacyIngest::Test::EnumModelTest < Minitest::Test
  class E0
    include OursprivacyIngest::Internal::Type::Enum

    attr_reader :values

    def initialize(*values) = (@values = values)
  end

  module E1
    extend OursprivacyIngest::Internal::Type::Enum

    TRUE = true
  end

  module E2
    extend OursprivacyIngest::Internal::Type::Enum

    ONE = 1
    TWO = 2
  end

  module E3
    extend OursprivacyIngest::Internal::Type::Enum

    ONE = 1.0
    TWO = 2.0
  end

  module E4
    extend OursprivacyIngest::Internal::Type::Enum

    ONE = :one
    TWO = :two
  end

  def test_coerce
    cases = {
      [E0.new, "one"] => [{no: 1}, "one"],
      [E0.new(:one), "one"] => [{yes: 1}, :one],
      [E0.new(:two), "one"] => [{maybe: 1}, "one"],

      [E1, true] => [{yes: 1}, true],
      [E1, false] => [{no: 1}, false],
      [E1, :true] => [{no: 1}, :true],

      [E2, 1] => [{yes: 1}, 1],
      [E2, 1.0] => [{yes: 1}, 1],
      [E2, 1.2] => [{no: 1}, 1.2],
      [E2, "1"] => [{no: 1}, "1"],

      [E3, 1.0] => [{yes: 1}, 1.0],
      [E3, 1] => [{yes: 1}, 1.0],
      [E3, "one"] => [{no: 1}, "one"],

      [E4, :one] => [{yes: 1}, :one],
      [E4, "one"] => [{yes: 1}, :one],
      [E4, "1"] => [{maybe: 1}, "1"],
      [E4, :"1"] => [{maybe: 1}, :"1"],
      [E4, 1] => [{no: 1}, 1]
    }

    cases.each do |lhs, rhs|
      target, input = lhs
      exactness, expect = rhs
      state = OursprivacyIngest::Internal::Type::Converter.new_coerce_state
      assert_pattern do
        OursprivacyIngest::Internal::Type::Converter.coerce(target, input, state: state) => ^expect
        state.fetch(:exactness).filter { _2.nonzero? }.to_h => ^exactness
      end
    end
  end

  def test_dump
    cases = {
      [E1, true] => true,
      [E1, "true"] => "true",

      [E2, 1.0] => 1.0,
      [E2, 3] => 3,
      [E2, "1.0"] => "1.0",

      [E3, 1.0] => 1.0,
      [E3, 3] => 3,
      [E3, "1.0"] => "1.0",

      [E4, :one] => :one,
      [E4, "one"] => "one",
      [E4, "1.0"] => "1.0"
    }

    cases.each do
      target, input = _1
      expect = _2
      assert_pattern do
        OursprivacyIngest::Internal::Type::Converter.dump(target, input) => ^expect
      end
    end
  end
end

class OursprivacyIngest::Test::CollectionModelTest < Minitest::Test
  module NullableScalar
    extend OursprivacyIngest::Internal::Type::Union

    variant String
    variant Float
    variant OursprivacyIngest::Internal::Type::Boolean
  end

  def test_nullable_items_in_inline_type_spec
    [
      OursprivacyIngest::Internal::Type::ArrayOf,
      OursprivacyIngest::Internal::Type::HashOf
    ].each do |container|
      input = container == OursprivacyIngest::Internal::Type::ArrayOf ? [nil, false, 0, ""] : {a: nil, b: false, c: 0, d: ""}
      target = container[union: NullableScalar, nil?: true]
      state = OursprivacyIngest::Internal::Type::Converter.new_coerce_state
      assert_equal(input, OursprivacyIngest::Internal::Type::Converter.coerce(target, input, state: state))
      assert_nil(state[:error])
      assert_equal(0, state[:exactness][:no])

      # Explicit options override an inline type spec, including false.
      target = container[{union: NullableScalar, nil?: true}, {nil?: false}]
      state = OursprivacyIngest::Internal::Type::Converter.new_coerce_state
      OursprivacyIngest::Internal::Type::Converter.coerce(target, input, state: state)
      assert_instance_of(ArgumentError, state[:error])
      assert_equal(1, state[:exactness][:no])
    end
  end

  A1 = OursprivacyIngest::Internal::Type::ArrayOf[-> { Integer }]
  H1 = OursprivacyIngest::Internal::Type::HashOf[Integer]

  A2 = OursprivacyIngest::Internal::Type::ArrayOf[H1]
  H2 = OursprivacyIngest::Internal::Type::HashOf[-> { A1 }]

  A3 = OursprivacyIngest::Internal::Type::ArrayOf[Integer, nil?: true]
  H3 = OursprivacyIngest::Internal::Type::HashOf[Integer, nil?: true]

  def test_coerce
    cases = {
      [A1, []] => [{yes: 1}, []],
      [A1, {}] => [{no: 1}, {}],
      [A1, [1, 2.0]] => [{yes: 2, maybe: 1}, [1, 2]],
      [A1, ["1", 2.0]] => [{yes: 1, maybe: 2}, [1, 2]],
      [H1, {}] => [{yes: 1}, {}],
      [H1, []] => [{no: 1}, []],
      [H1, {a: 1, b: 2}] => [{yes: 3}, {a: 1, b: 2}],
      [H1, {"a" => 1, "b" => 2}] => [{yes: 3}, {a: 1, b: 2}],
      [H1, {[] => 1}] => [{yes: 2, no: 1}, {[] => 1}],
      [H1, {a: 1.5}] => [{yes: 1, maybe: 1}, {a: 1}],

      [A2, [{}, {"a" => 1}]] => [{yes: 4}, [{}, {a: 1}]],
      [A2, [{"a" => "1"}]] => [{yes: 2, maybe: 1}, [{a: 1}]],
      [H2, {a: [1, 2]}] => [{yes: 4}, {a: [1, 2]}],
      [H2, {"a" => ["1", 2]}] => [{yes: 3, maybe: 1}, {a: [1, 2]}],
      [H2, {"a" => ["one", 2]}] => [{yes: 3, no: 1}, {a: ["one", 2]}],

      [A3, [nil, 1]] => [{yes: 3}, [nil, 1]],
      [A3, [nil, "1"]] => [{yes: 2, maybe: 1}, [nil, 1]],
      [H3, {a: nil, b: "1"}] => [{yes: 2, maybe: 1}, {a: nil, b: 1}],
      [H3, {a: nil}] => [{yes: 2}, {a: nil}]
    }

    cases.each do |lhs, rhs|
      target, input = lhs
      exactness, expect = rhs
      state = OursprivacyIngest::Internal::Type::Converter.new_coerce_state
      assert_pattern do
        OursprivacyIngest::Internal::Type::Converter.coerce(target, input, state: state) => ^expect
        state.fetch(:exactness).filter { _2.nonzero? }.to_h => ^exactness
      end
    end
  end
end

class OursprivacyIngest::Test::BaseModelTest < Minitest::Test
  class M1 < OursprivacyIngest::Internal::Type::BaseModel
    required :a, Integer
  end

  class M2 < M1
    required :a, Time
    required :b, Integer, nil?: true
    optional :c, String
  end

  class M3 < OursprivacyIngest::Internal::Type::BaseModel
    optional :c, const: :c
    required :d, const: :d
  end

  class M4 < M1
    request_only do
      required :a, Integer
      optional :b, String
    end

    response_only do
      required :c, Integer
      optional :d, String
    end
  end

  class M5 < OursprivacyIngest::Internal::Type::BaseModel
    request_only do
      required :c, const: :c
    end

    response_only do
      required :d, const: :d
    end
  end

  class M6 < M1
    required :a, OursprivacyIngest::Internal::Type::ArrayOf[M6]
    optional :b, M6
  end

  def test_coerce
    cases = {
      [M1, {}] => [{yes: 1, no: 1}, {}],
      [M1, :m1] => [{no: 1}, :m1],

      [M2, {}] => [{yes: 2, no: 1, maybe: 1}, {}],
      [M2, {a: "1990-09-19", b: nil}] => [{yes: 4}, {a: "1990-09-19", b: nil}],
      [M2, {a: "1990-09-19", b: "1"}] => [{yes: 3, maybe: 1}, {a: "1990-09-19", b: "1"}],
      [M2, {a: "1990-09-19"}] => [{yes: 3, maybe: 1}, {a: "1990-09-19"}],
      [M2, {a: "1990-09-19", c: nil}] => [{yes: 2, maybe: 2}, {a: "1990-09-19", c: nil}],

      [M3, {c: "c", d: "d"}] => [{yes: 3}, {c: :c, d: :d}],
      [M3, {c: "d", d: "c"}] => [{yes: 1, maybe: 2}, {c: "d", d: "c"}],

      [M4, {c: 2}] => [{yes: 5}, {c: 2}],
      [M4, {a: "1", c: 2}] => [{yes: 4, maybe: 1}, {a: "1", c: 2}],
      [M4, {b: nil, c: 2}] => [{yes: 4, maybe: 1}, {b: nil, c: 2}],

      [M5, {}] => [{yes: 3}, {}],
      [M5, {c: "c"}] => [{yes: 3}, {c: :c}],
      [M5, {d: "d"}] => [{yes: 3}, {d: :d}],
      [M5, {d: nil}] => [{yes: 2, no: 1}, {d: nil}],

      [M6, {a: [{a: []}]}] => [{yes: 6}, -> { _1 in {a: [M6]} }],
      [M6, {b: {a: []}}] => [{yes: 4, no: 1}, -> { _1 in {b: M6} }]
    }

    cases.each do |lhs, rhs|
      target, input = lhs
      exactness, expect = rhs
      state = OursprivacyIngest::Internal::Type::Converter.new_coerce_state
      assert_pattern do
        coerced = OursprivacyIngest::Internal::Type::Converter.coerce(target, input, state: state)
        assert_equal(coerced, coerced)
        if coerced.is_a?(OursprivacyIngest::Internal::Type::BaseModel)
          coerced.to_h => ^expect
        else
          coerced => ^expect
        end
        state.fetch(:exactness).filter { _2.nonzero? }.to_h => ^exactness
      end
    end
  end

  def test_dump
    cases = {
      [M3, M3.new] => {d: :d},
      [M3, {}] => {d: :d},
      [M3, {d: 1}] => {d: 1},

      [M4, M4.new(a: 1, b: "b", c: 2, d: "d")] => {a: 1, b: "b"},
      [M4, {a: 1, b: "b", c: 2, d: "d"}] => {a: 1, b: "b"},

      [M5, M5.new] => {c: :c},
      [M5, {}] => {c: :c},
      [M5, {c: 1}] => {c: 1}
    }

    cases.each do
      target, input = _1
      expect = _2
      assert_pattern do
        OursprivacyIngest::Internal::Type::Converter.dump(target, input) => ^expect
      end
    end
  end

  def test_accessors
    cases = {
      M2.new({a: "1990-09-19", b: "1"}) => [{a: "1990-09-19", b: "1"}, {a: Time.new(1990, 9, 19), b: 1}],
      M2.new(a: "one", b: "one") => [{a: "one", b: "one"}, {a: ArgumentError, b: ArgumentError}],
      M2.new(a: nil, b: 2.0) => [{a: nil, b: 2.0}, {a: TypeError}],
      M2.new(a: nil, b: 2.2) => [{a: nil, b: 2.2}, {a: TypeError, b: 2}],

      M3.new => [{}, {d: :d}],
      M3.new(d: 1) => [{d: 1}, {d: ArgumentError}],

      M5.new => [{}, {c: :c, d: :d}]
    }

    cases.each do
      target = _1
      data, attributes = _2

      assert_pattern do
        target.to_h => ^data
      end

      attributes.each do |accessor, expect|
        case expect
        in Class if expect <= StandardError
          tap do
            target.public_send(accessor)
            flunk
          rescue OursprivacyIngest::Errors::ConversionError => e
            assert_kind_of(expect, e.cause)
          end
        else
          assert_pattern { target.public_send(accessor) => ^expect }
        end
      end
    end
  end

  def test_inplace_modification
    m1 = M6.new(a: [])
    m1.a << M6.new(a: [])

    m2 = M6.new(b: M6.new(a: []))
    m2.b.a << M6.new(a: [])

    m3 = M6.new(a: [])
    m4 = M6.new(b: m3)
    m3.a << M6.new(a: [])

    assert_pattern do
      m1 => {a: [{a: []}]}
      m2 => {b: {a: [{a: []}]}}
      m4 => {b: {a: [{a: []}]}}
    end
  end
end

class OursprivacyIngest::Test::UnionTest < Minitest::Test
  def test_scalar_union_branch_errors_are_isolated
    variants = [String, Float, OursprivacyIngest::Internal::Type::Boolean]
    variants.permutation.each do |order|
      [false, true, 0, "", "1.25"].each do |input|
        state = OursprivacyIngest::Internal::Type::Converter.new_coerce_state
        result = OursprivacyIngest::Internal::Type::Converter.coerce(U0.new(*order), input, state: state)
        assert_equal(input, result)
        assert_instance_of(input.is_a?(Numeric) ? Float : input.class, result)
        assert_nil(state[:error])
        assert_equal({yes: 1, no: 0, maybe: 0}, state[:exactness])
        assert_equal(true, state[:strictness])
      end
    end
  end

  def test_scalar_union_rejects_invalid_values
    union = U0.new(String, Float, OursprivacyIngest::Internal::Type::Boolean)
    [nil, [], {}].each do |input|
      state = OursprivacyIngest::Internal::Type::Converter.new_coerce_state
      result = OursprivacyIngest::Internal::Type::Converter.coerce(union, input, state: state)
      # Minitest 6 rejects assert_same with an expected nil.
      if input.nil?
        assert_nil(result)
      else
        assert_same(input, result)
      end
      assert_instance_of(ArgumentError, state[:error])
      assert_equal({yes: 0, no: 1, maybe: 0}, state[:exactness])
    end
  end

  def test_approximate_union_keeps_selected_branch_error
    [[Float, Integer], [Integer, Float]].each do |order|
      state = OursprivacyIngest::Internal::Type::Converter.new_coerce_state
      result = OursprivacyIngest::Internal::Type::Converter.coerce(U0.new(*order), "1.25", state: state)
      assert_equal(1.25, result)
      assert_nil(state[:error])
      assert_equal({yes: 0, no: 0, maybe: 1}, state[:exactness])
    end

    # The best approximate branch has an invalid member; retain its actual error.
    target = U0.new(OursprivacyIngest::Internal::Type::ArrayOf[Float], Date)
    state = OursprivacyIngest::Internal::Type::Converter.new_coerce_state
    result = OursprivacyIngest::Internal::Type::Converter.coerce(target, ["1.25", false], state: state)
    assert_equal([1.25, false], result)
    assert_instance_of(TypeError, state[:error])
    assert_match(/Float/, state[:error].message)
  end

  def test_nested_union_map_accessors
    union = U0.new(String, Float, OursprivacyIngest::Internal::Type::Boolean)
    map = OursprivacyIngest::Internal::Type::HashOf[union, nil?: true]
    model = Class.new(OursprivacyIngest::Internal::Type::BaseModel) do
      required :properties, OursprivacyIngest::Internal::Type::HashOf[map]
    end
    model.define_singleton_method(:name) { "NestedUnionMapModel" }
    values = {flags: {off: false, on: true, zero: 0, empty: "", numeric: "1.25", absent: nil}}
    assert_equal(values, model.new(properties: values).properties)

    [{flags: {invalid: [], valid: false}}, {flags: {valid: false, invalid: []}}].each do |invalid|
      assert_raises(OursprivacyIngest::Errors::ConversionError) { model.new(properties: invalid).properties }
    end
  end

  def test_discriminated_union_preserves_strictness
    state = OursprivacyIngest::Internal::Type::Converter.new_coerce_state
    OursprivacyIngest::Internal::Type::Converter.coerce(U2, {type: :a}, state: state)
    assert_equal(true, state[:strictness])
  end

  class U0
    include OursprivacyIngest::Internal::Type::Union

    def initialize(*variants) = variants.each { variant(_1) }
  end

  module U1
    extend OursprivacyIngest::Internal::Type::Union

    variant const: :a
    variant const: 2
  end

  class M1 < OursprivacyIngest::Internal::Type::BaseModel
    required :t, const: :a, api_name: :type
    optional :c, String
  end

  class M2 < OursprivacyIngest::Internal::Type::BaseModel
    required :type, const: :b
    optional :c, String
  end

  module U2
    extend OursprivacyIngest::Internal::Type::Union

    discriminator :type

    variant :a, M1
    variant :b, M2
  end

  module U3
    extend OursprivacyIngest::Internal::Type::Union

    discriminator :type

    variant :a, M1
    variant String
  end

  module U4
    extend OursprivacyIngest::Internal::Type::Union

    discriminator :type

    variant String
    variant :a, M1
  end

  class M3 < OursprivacyIngest::Internal::Type::BaseModel
    optional :recur, -> { U5 }
    required :a, Integer
  end

  class M4 < OursprivacyIngest::Internal::Type::BaseModel
    optional :recur, -> { U5 }
    required :a, OursprivacyIngest::Internal::Type::ArrayOf[-> { U5 }]
  end

  class M5 < OursprivacyIngest::Internal::Type::BaseModel
    optional :recur, -> { U5 }
    required :b, OursprivacyIngest::Internal::Type::ArrayOf[-> { U5 }]
  end

  module U5
    extend OursprivacyIngest::Internal::Type::Union

    variant -> { M3 }
    variant -> { M4 }
  end

  module U6
    extend OursprivacyIngest::Internal::Type::Union

    variant -> { M3 }
    variant -> { M5 }
  end

  def test_accessors
    model = M3.new(recur: [])
    tap do
      model.recur
      flunk
    rescue OursprivacyIngest::Errors::ConversionError => e
      assert_kind_of(ArgumentError, e.cause)
    end
  end

  def test_coerce
    cases = {
      [U0, :""] => [{no: 1}, 0, :""],

      [U0.new(Integer, Float), "one"] => [{no: 1}, 2, "one"],
      [U0.new(Integer, Float), 1.0] => [{yes: 1}, 2, 1.0],
      [U0.new({const: :a}), "a"] => [{yes: 1}, 1, :a],
      [U0.new({const: :a}), "2"] => [{maybe: 1}, 1, "2"],

      [U1, "a"] => [{yes: 1}, 1, :a],
      [U1, "2"] => [{maybe: 1}, 2, "2"],
      [U1, :b] => [{maybe: 1}, 2, :b],

      [U2, {type: :a}] => [{yes: 3}, 0, {t: :a}],
      [U2, {type: "b"}] => [{yes: 3}, 0, {type: :b}],

      [U3, "one"] => [{yes: 1}, 2, "one"],
      [U4, "one"] => [{yes: 1}, 1, "one"],

      [U5, {a: []}] => [{yes: 3}, 2, {a: []}],
      [U6, {b: []}] => [{yes: 3}, 2, {b: []}],

      [U5, {a: [{a: []}]}] => [{yes: 6}, 4, {a: [M4.new(a: [])]}],
      [U5, {a: [{a: [{a: []}]}]}] => [{yes: 9}, 6, {a: [M4.new(a: [M4.new(a: [])])]}]
    }

    cases.each do |lhs, rhs|
      target, input = lhs
      exactness, branched, expect = rhs
      state = OursprivacyIngest::Internal::Type::Converter.new_coerce_state
      assert_pattern do
        coerced = OursprivacyIngest::Internal::Type::Converter.coerce(target, input, state: state)
        assert_equal(coerced, coerced)
        if coerced.is_a?(OursprivacyIngest::Internal::Type::BaseModel)
          coerced.to_h => ^expect
        else
          coerced => ^expect
        end
        state.fetch(:exactness).filter { _2.nonzero? }.to_h => ^exactness
        state => {branched: ^branched}
      end
    end
  end
end

class OursprivacyIngest::Test::BaseModelQoLTest < Minitest::Test
  class E0
    include OursprivacyIngest::Internal::Type::Enum

    attr_reader :values

    def initialize(*values) = (@values = values)
  end

  module E1
    extend OursprivacyIngest::Internal::Type::Enum

    A = 1
  end

  module E2
    extend OursprivacyIngest::Internal::Type::Enum

    A = 1
  end

  module E3
    extend OursprivacyIngest::Internal::Type::Enum

    A = 2
    B = 3
  end

  class U0
    include OursprivacyIngest::Internal::Type::Union

    def initialize(*variants) = variants.each { variant(_1) }
  end

  module U1
    extend OursprivacyIngest::Internal::Type::Union

    variant String
    variant Integer
  end

  module U2
    extend OursprivacyIngest::Internal::Type::Union

    variant String
    variant Integer
  end

  class M1 < OursprivacyIngest::Internal::Type::BaseModel
    required :a, Integer
  end

  class M2 < OursprivacyIngest::Internal::Type::BaseModel
    required :a, Integer, nil?: true
  end

  class M3 < M2
    required :a, Integer
  end

  def test_equality
    cases = {
      [OursprivacyIngest::Internal::Type::Unknown, OursprivacyIngest::Internal::Type::Unknown] => true,
      [OursprivacyIngest::Internal::Type::Boolean, OursprivacyIngest::Internal::Type::Boolean] => true,
      [OursprivacyIngest::Internal::Type::Unknown, OursprivacyIngest::Internal::Type::Boolean] => false,
      [E0.new(:a, :b), E0.new(:a, :b)] => true,
      [E0.new(:a, :b), E0.new(:b, :a)] => true,
      [E0.new(:a, :b), E0.new(:b, :c)] => false,
      [E1, E2] => true,
      [E1, E3] => false,
      [U0.new(String, Integer), U0.new(String, Integer)] => true,
      [U0.new(String, Integer), U0.new(Integer, String)] => false,
      [U0.new(String, Float), U0.new(String, Integer)] => false,
      [U1, U2] => true,
      [M1, M2] => false,
      [M1, M3] => true,
      [M1.new(a: 1), M1.new(a: 1)] => true
    }

    cases.each do
      if _2
        assert_equal(*_1)
        assert_equal(*_1.map(&:hash))
      else
        refute_equal(*_1)
        refute_equal(*_1.map(&:hash))
      end
    end
  end
end

class OursprivacyIngest::Test::MetaInfoTest < Minitest::Test
  A1 = OursprivacyIngest::Internal::Type::ArrayOf[Integer, nil?: true, doc: "dog"]
  H1 = OursprivacyIngest::Internal::Type::HashOf[-> { String }, nil?: true, doc: "dawg"]

  class M1 < OursprivacyIngest::Internal::Type::BaseModel
    required :a, Integer, doc: "dog"
    optional :b, -> { String }, nil?: true, doc: "dawg"
  end

  module U1
    extend OursprivacyIngest::Internal::Type::Union

    variant -> { Integer }, const: 2, doc: "dog"
    variant -> { String }, doc: "dawg"
  end

  def test_meta_retrieval
    m1 = A1.instance_variable_get(:@meta)
    m2 = H1.instance_variable_get(:@meta)
    assert_equal({doc: "dog"}, m1)
    assert_equal({doc: "dawg"}, m2)

    ma, mb = M1.fields.fetch_values(:a, :b)
    assert_equal({doc: "dog"}, ma.fetch(:meta))
    assert_equal({doc: "dawg"}, mb.fetch(:meta))

    ua, ub = U1.send(:known_variants).map(&:last)
    assert_equal({doc: "dog"}, ua)
    assert_equal({doc: "dawg"}, ub)
  end
end
