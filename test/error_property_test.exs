defmodule Peri.ErrorPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Peri.Property.SchemaGenerators, as: Gen

  @valid_codes [
    nil,
    :required,
    :type,
    :literal,
    :enum,
    :either,
    :oneof,
    :tuple_size,
    :tuple_element,
    :coercion,
    :ref,
    :multi_dispatch,
    :dependent,
    :custom,
    :eq,
    :neq,
    :gt,
    :gte,
    :lt,
    :lte,
    :range,
    :multiple_of,
    :regex,
    :min,
    :max,
    :unique
  ]

  property "validation failures always produce well-formed Peri.Error structs" do
    check all(schema <- Gen.map_schema(1), max_runs: 50) do
      assert {:ok, sample_generator} = Peri.generate(schema)
      [sample] = Enum.take(sample_generator, 1)
      assert {:ok, _validated} = Peri.validate(schema, sample)

      schema
      |> mutations(sample)
      |> Enum.each(fn input ->
        case Peri.validate(schema, input) do
          {:error, errors} ->
            assert is_list(errors) and errors != []
            assert_well_formed_errors(errors)

          {:ok, _validated} ->
            :ok
        end
      end)
    end
  end

  property "Peri.Error.humanize/1, error_to_map/1, and JSON encoding never raise on any validation error" do
    check all(
            schema <- Gen.map_schema(1),
            input <- StreamData.term(),
            max_runs: 75
          ) do
      case Peri.validate(schema, input) do
        {:error, errors} ->
          humanized = Peri.Error.humanize(errors)
          assert is_map(humanized) or is_list(humanized)
          assert Enum.all?(List.wrap(errors), &is_map(Peri.Error.error_to_map(&1)))
          assert is_binary(JSON.encode!(errors))
          assert is_binary(Jason.encode!(errors))

        {:ok, _validated} ->
          :ok
      end
    end
  end

  property "list element errors include the integer index in their path" do
    check all(
            prefix <- StreamData.list_of(StreamData.integer(), max_length: 5),
            suffix <- StreamData.list_of(StreamData.integer(), max_length: 5),
            max_runs: 50
          ) do
      list = prefix ++ ["not_an_int"] ++ suffix
      idx = length(prefix)

      assert {:error, errors} =
               Peri.validate(%{items: {:list, :integer}}, %{items: list})

      assert Enum.any?(leaf_errors(errors), fn error ->
               error.path == [:items, idx] and content_index(error.content) == idx
             end)
    end
  end

  defp mutations(schema, sample) do
    required_key_drops =
      for {key, type} <- schema, required_type?(type) do
        Map.delete(sample, key)
      end

    invalid_field_replacements =
      for {key, type} <- schema do
        Map.put(sample, key, Gen.invalid_value_for(type))
      end

    required_key_drops ++ invalid_field_replacements
  end

  defp required_type?({:required, _type}), do: true
  defp required_type?({:required, _type, _opts}), do: true
  defp required_type?(_type), do: false

  defp assert_well_formed_errors(errors) do
    Enum.each(errors, fn error ->
      assert %Peri.Error{} = error
      assert is_binary(error.message) and byte_size(error.message) > 0
      assert error.code in @valid_codes
      assert is_nil(error.path) or is_list(error.path)
      assert is_nil(error.errors) or is_list(error.errors)

      if is_list(error.errors) do
        assert_well_formed_errors(error.errors)
      end
    end)
  end

  defp leaf_errors(errors) when is_list(errors) do
    Enum.flat_map(errors, &leaf_errors/1)
  end

  defp leaf_errors(%Peri.Error{errors: [_ | _] = nested}) do
    leaf_errors(nested)
  end

  defp leaf_errors(%Peri.Error{} = error), do: [error]

  defp content_index(content) when is_map(content), do: Map.get(content, :index)
  defp content_index(content) when is_list(content), do: Keyword.get(content, :index)
  defp content_index(_content), do: nil
end
