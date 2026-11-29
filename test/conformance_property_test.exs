defmodule Peri.ConformancePropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Peri.Property.SchemaGenerators, as: Gen

  property "JSON Schema round-trip preserves acceptance on generated valid samples" do
    check all(schema <- Gen.json_compatible_map_schema(1), max_runs: 50) do
      assert {:ok, roundtripped} =
               schema |> Peri.to_json_schema() |> Peri.from_json_schema(keys: :atoms)

      assert {:ok, gen} = Peri.generate(schema)

      for sample <- Enum.take(gen, 3) do
        assert Peri.conforms?(schema, sample) == true
        assert Peri.conforms?(roundtripped, sample) == true
      end
    end
  end

  property "JSON Schema round-trip preserves rejection on mutated invalid samples" do
    check all(schema <- Gen.json_compatible_map_schema(1), max_runs: 50) do
      assert {:ok, roundtripped} =
               schema |> Peri.to_json_schema() |> Peri.from_json_schema(keys: :atoms)

      assert {:ok, gen} = Peri.generate(schema)
      sample = Enum.take(gen, 1) |> hd()

      for {key, {:required, _}} <- schema do
        missing = Map.delete(sample, key)

        assert Peri.conforms?(schema, missing) == false
        assert Peri.conforms?(roundtripped, missing) == false
      end

      for {key, type} <- schema do
        case Gen.invalid_value_for(type) do
          {:ok, bad} ->
            mutated = Map.put(sample, key, bad)

            assert Peri.conforms?(schema, mutated) == false
            assert Peri.conforms?(roundtripped, mutated) == false

          :none ->
            :ok
        end
      end
    end
  end

  property "Ecto changeset parity on generated valid samples" do
    check all(schema <- Gen.ecto_compatible_map_schema(1), max_runs: 40) do
      assert {:ok, gen} = Peri.generate(schema)

      for sample <- Enum.take(gen, 3) do
        assert Peri.conforms?(schema, sample) == true
        assert Peri.to_changeset!(schema, sample).valid? == true
      end
    end
  end

  property "Ecto changeset parity on mutated invalid samples" do
    check all(schema <- Gen.ecto_compatible_map_schema(1), max_runs: 40) do
      assert {:ok, gen} = Peri.generate(schema)
      sample = Enum.take(gen, 1) |> hd()

      for {key, {:required, _}} <- schema do
        missing = Map.delete(sample, key)

        assert Peri.conforms?(schema, missing) == false
        assert Peri.to_changeset!(schema, missing).valid? == false
      end

      for {key, type} <- schema do
        case Gen.invalid_value_for(type) do
          {:ok, bad} ->
            mutated = Map.put(sample, key, bad)

            assert Peri.conforms?(schema, mutated) == false
            assert Peri.to_changeset!(schema, mutated).valid? == false

          :none ->
            :ok
        end
      end
    end
  end
end
