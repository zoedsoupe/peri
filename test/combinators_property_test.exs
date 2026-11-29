defmodule Peri.CombinatorsPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Peri.Property.SchemaGenerators, as: Gen

  property "Peri.walk/2 identity law" do
    check all(schema <- Gen.map_schema(2), max_runs: 50) do
      assert Peri.walk(schema, &{:cont, &1}) == schema
    end
  end

  property "Peri.walk/2 stripping :required is monotonic" do
    check all(schema <- Gen.map_schema(1), max_runs: 50) do
      relaxed =
        Peri.walk(schema, fn
          {:required, t} -> {:cont, t}
          {:required, t, _} -> {:cont, t}
          other -> {:cont, other}
        end)

      assert {:ok, _} = Peri.validate_schema(relaxed)

      sample = valid_sample(schema)
      assert {:ok, _} = Peri.validate(relaxed, sample)

      # {:literal, v} always checks exact equality even when not wrapped in :required
      unless has_non_nil_literal?(relaxed) do
        assert {:ok, _} = Peri.validate(relaxed, %{})
      end
    end
  end

  property "Peri.walk/2 dropping top-level fields matches Peri.except/2" do
    check all(
            schema <- Gen.map_schema(0),
            drop_keys <- Gen.unique_field_keys(0, 3),
            max_runs: 50
          ) do
      walked =
        Peri.walk(schema, fn
          {:field, key, _} = field ->
            if key in drop_keys, do: :drop, else: {:cont, field}

          other ->
            {:cont, other}
        end)

      assert {:ok, walked} == Peri.except(schema, drop_keys)
    end
  end

  property "select/2 and except/2 partition a map schema" do
    check all(
            schema <- Gen.map_schema(1),
            keys <- Gen.unique_field_keys(0, 4),
            max_runs: 50
          ) do
      assert {:ok, selected} = Peri.select(schema, keys)
      assert {:ok, excepted} = Peri.except(schema, keys)
      assert {:ok, ^schema} = Peri.merge(selected, excepted)
    end
  end

  property "merge/2, select/2, and except/2 identity laws" do
    check all(schema <- Gen.map_schema(1), max_runs: 50) do
      assert Peri.merge(schema, %{}) == {:ok, schema}
      assert Peri.merge(%{}, schema) == {:ok, schema}
      assert Peri.except(schema, []) == {:ok, schema}
      assert Peri.select(schema, Map.keys(schema)) == {:ok, schema}
    end
  end

  property "merge/2 is associative" do
    check all(
            a <- Gen.map_schema(1),
            b <- Gen.map_schema(1),
            c <- Gen.map_schema(1),
            max_runs: 50
          ) do
      assert {:ok, bc} = Peri.merge(b, c)
      assert {:ok, left} = Peri.merge(a, bc)

      assert {:ok, ab} = Peri.merge(a, b)
      assert {:ok, right} = Peri.merge(ab, c)

      assert left == right
    end
  end

  property "select/2 and except/2 preserve validity" do
    check all(
            schema <- Gen.map_schema(1),
            keys <- Gen.unique_field_keys(0, 3),
            max_runs: 50
          ) do
      sample = valid_sample(schema)

      assert {:ok, selected} = Peri.select(schema, keys)
      assert {:ok, _} = Peri.validate(selected, sample)

      assert {:ok, excepted} = Peri.except(schema, keys)
      assert {:ok, _} = Peri.validate(excepted, sample)
    end
  end

  defp has_non_nil_literal?(schema) when is_map(schema) do
    Enum.any?(schema, fn {_k, v} -> non_nil_literal?(v) end)
  end

  defp non_nil_literal?({:literal, lit}) when not is_nil(lit), do: true
  defp non_nil_literal?({:meta, inner, _}), do: non_nil_literal?(inner)
  defp non_nil_literal?({:schema, inner}), do: non_nil_literal?(inner)
  defp non_nil_literal?({:schema, inner, _}), do: non_nil_literal?(inner)
  defp non_nil_literal?(_), do: false

  defp valid_sample(schema) do
    assert {:ok, generator} = Peri.generate(schema)
    [sample | _] = Enum.take(generator, 1)
    assert {:ok, _} = Peri.validate(schema, sample)
    sample
  end
end
