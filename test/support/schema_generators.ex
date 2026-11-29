defmodule Peri.Property.SchemaGenerators do
  @moduledoc """
  Shared StreamData generators for Peri schema property tests.
  """

  @field_keys [:a, :b, :c, :d, :e, :f, :g, :h]

  def field_key, do: StreamData.member_of(@field_keys)

  def unique_field_keys(min_length \\ 1, max_length \\ 4) do
    StreamData.list_of(field_key(), min_length: min_length, max_length: max_length)
    |> StreamData.map(&Enum.uniq/1)
  end

  def primitive_type do
    StreamData.member_of([
      :string,
      :integer,
      :float,
      :boolean,
      :atom,
      :date,
      :time,
      :datetime,
      :naive_datetime,
      :duration,
      :pid,
      :any,
      :map,
      :list
    ])
  end

  def constrained_integer do
    StreamData.one_of([
      StreamData.bind(StreamData.integer(-50..50), fn min ->
        StreamData.map(StreamData.integer(min..(min + 50)), fn max ->
          {:integer, [gte: min, lte: max]}
        end)
      end),
      StreamData.bind(StreamData.integer(-50..50), fn min ->
        StreamData.map(StreamData.integer(2..50), fn distance ->
          {:integer, [gt: min, lt: min + distance]}
        end)
      end),
      StreamData.bind(StreamData.integer(-50..50), fn min ->
        StreamData.map(StreamData.integer(min..(min + 50)), fn max ->
          {:integer, [range: {min, max}]}
        end)
      end),
      StreamData.map(StreamData.member_of([2, 3, 5, 10]), fn step ->
        {:integer, [multiple_of: step, gte: -50, lte: 50]}
      end),
      StreamData.map(StreamData.integer(-20..20), fn value ->
        {:integer, [eq: value]}
      end)
    ])
  end

  def constrained_string do
    StreamData.one_of([
      StreamData.bind(StreamData.integer(0..5), fn min ->
        StreamData.map(StreamData.integer(min..(min + 8)), fn max ->
          {:string, [min: min, max: max]}
        end)
      end),
      StreamData.map(
        StreamData.string(:alphanumeric, min_length: 1, max_length: 8),
        fn value -> {:string, [eq: value]} end
      )
    ])
  end

  def enum_type do
    strings =
      StreamData.uniq_list_of(
        StreamData.string(:alphanumeric, min_length: 2, max_length: 8),
        min_length: 2,
        max_length: 4
      )

    atoms =
      StreamData.member_of([
        [:alpha, :beta],
        [:alpha, :beta, :gamma],
        [:beta, :gamma, :delta],
        [:alpha, :beta, :gamma, :delta]
      ])

    StreamData.one_of([
      StreamData.map(strings, &{:enum, &1}),
      StreamData.map(atoms, &{:enum, &1})
    ])
  end

  def literal_type do
    StreamData.one_of([
      StreamData.map(StreamData.integer(-100..100), &{:literal, &1}),
      StreamData.map(
        StreamData.string(:alphanumeric, min_length: 1, max_length: 8),
        &{:literal, &1}
      ),
      StreamData.map(StreamData.boolean(), &{:literal, &1}),
      StreamData.map(StreamData.member_of([:ok, :pending, :done]), &{:literal, &1})
    ])
  end

  def schema_type(max_depth \\ 2)

  def schema_type(depth) when depth <= 0 do
    leaf_type()
  end

  def schema_type(depth) do
    child = schema_type(depth - 1)
    leaf = leaf_type()

    StreamData.one_of([
      leaf,
      StreamData.map(child, &{:list, &1}),
      constrained_list_type(),
      tuple_type(child),
      StreamData.map(child, &{:map, :string, &1}),
      either_type(child),
      oneof_type(child),
      StreamData.map(child, &{:meta, &1, [description: "generated"]}),
      map_schema(depth - 1),
      StreamData.map(map_schema(depth - 1), &{:schema, &1, {:additional_keys, :integer}})
    ])
  end

  def map_schema(max_depth \\ 2) do
    schema_map(schema_type(max_depth))
  end

  def json_compatible_map_schema(max_depth \\ 2) do
    types = [
      StreamData.constant(:string),
      constrained_string(),
      StreamData.constant(:integer),
      json_integer_type(),
      StreamData.constant(:boolean),
      json_enum_type(),
      json_literal_type(),
      StreamData.map(
        StreamData.member_of([:string, :integer, :boolean]),
        &{:list, &1}
      ),
      json_constrained_integer_list_type()
    ]

    types =
      if max_depth > 0 do
        [json_compatible_map_schema(max_depth - 1) | types]
      else
        types
      end

    schema_map(StreamData.one_of(types))
  end

  def ecto_compatible_map_schema(max_depth \\ 2) do
    types = [
      ecto_string_type(),
      StreamData.constant(:integer),
      ecto_integer_type(),
      StreamData.constant(:boolean),
      json_enum_type(),
      StreamData.constant({:list, :integer})
    ]

    types =
      if max_depth > 0 do
        [ecto_compatible_map_schema(max_depth - 1) | types]
      else
        types
      end

    schema_map(StreamData.one_of(types))
  end

  def invalid_value_for(type) do
    if accepts_any?(type) do
      :none
    else
      {:ok, make_ref()}
    end
  end

  defp leaf_type do
    StreamData.one_of([
      primitive_type(),
      constrained_integer(),
      constrained_string(),
      enum_type(),
      literal_type()
    ])
  end

  defp constrained_list_type do
    bounds =
      StreamData.bind(StreamData.integer(0..2), fn min ->
        StreamData.map(StreamData.integer(min..(min + 3)), &{min, &1})
      end)

    StreamData.tuple({leaf_type(), bounds})
    |> StreamData.map(fn {leaf, {min, max}} ->
      {:list, leaf, [min: min, max: max]}
    end)
  end

  defp tuple_type(child) do
    StreamData.tuple({child, child})
    |> StreamData.map(fn {first, second} -> {:tuple, [first, second]} end)
  end

  defp either_type(child) do
    StreamData.tuple({child, child})
    |> StreamData.map(&{:either, &1})
  end

  defp oneof_type(child) do
    StreamData.fixed_list([child, child, child])
    |> StreamData.map(&{:oneof, &1})
  end

  defp schema_map(type_generator) do
    keys = unique_field_keys(1, 4)
    value_generator = optional_or_required(type_generator)

    StreamData.bind(keys, fn keys ->
      StreamData.map(
        StreamData.list_of(value_generator, length: length(keys)),
        fn values -> keys |> Enum.zip(values) |> Map.new() end
      )
    end)
  end

  defp optional_or_required(type_generator) do
    StreamData.bind(type_generator, fn type ->
      StreamData.map(StreamData.boolean(), fn
        true -> {:required, type}
        false -> type
      end)
    end)
  end

  defp json_integer_type do
    StreamData.bind(StreamData.integer(-50..50), fn min ->
      StreamData.map(StreamData.integer(min..(min + 50)), fn max ->
        {:integer, [gte: min, lte: max]}
      end)
    end)
  end

  defp json_constrained_integer_list_type do
    StreamData.bind(StreamData.integer(0..2), fn min ->
      StreamData.map(StreamData.integer(min..(min + 3)), fn max ->
        {:list, :integer, [min: min, max: max]}
      end)
    end)
  end

  defp json_enum_type do
    StreamData.map(json_distinct_strings(), &{:enum, &1})
  end

  defp json_literal_type do
    StreamData.one_of([
      StreamData.map(
        StreamData.string(:alphanumeric, min_length: 1, max_length: 8),
        &{:literal, &1}
      ),
      StreamData.map(StreamData.integer(-100..100), &{:literal, &1}),
      StreamData.map(StreamData.boolean(), &{:literal, &1})
    ])
  end

  defp json_distinct_strings do
    StreamData.uniq_list_of(
      StreamData.string(:alphanumeric, min_length: 1, max_length: 8),
      min_length: 2,
      max_length: 4
    )
  end

  defp ecto_string_type do
    StreamData.bind(StreamData.integer(1..4), fn min ->
      StreamData.map(StreamData.integer(min..(min + 6)), fn max ->
        {:string, [min: min, max: max]}
      end)
    end)
  end

  defp ecto_integer_type do
    StreamData.bind(StreamData.integer(-50..50), fn min ->
      StreamData.map(StreamData.integer(min..(min + 50)), fn max ->
        {:integer, [gte: min, lte: max]}
      end)
    end)
  end

  defp accepts_any?({:required, type}), do: accepts_any?(type)
  defp accepts_any?({:required, type, _opts}), do: accepts_any?(type)
  defp accepts_any?({:meta, type, _opts}), do: accepts_any?(type)
  defp accepts_any?(:any), do: true

  defp accepts_any?({:either, {first, second}}) do
    accepts_any?(first) or accepts_any?(second)
  end

  defp accepts_any?({:oneof, types}) when is_list(types) do
    Enum.any?(types, &accepts_any?/1)
  end

  defp accepts_any?(_type), do: false
end
