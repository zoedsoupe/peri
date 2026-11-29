defmodule Peri.GenerationPropertyTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Peri.Property.SchemaGenerators, as: Gen

  property "every generated map schema passes Peri.validate_schema/1" do
    check all(schema <- Gen.map_schema(2), max_runs: 50) do
      assert {:ok, _validated_schema} = Peri.validate_schema(schema)
    end
  end

  property "generated map schemas produce samples that validate against themselves" do
    check all(schema <- Gen.map_schema(1), max_runs: 50) do
      assert {:ok, gen} = Peri.generate(schema)

      for sample <- Enum.take(gen, 5) do
        assert {:ok, _} = Peri.validate(schema, sample)
      end
    end
  end

  property "generated standalone schema types produce validating samples" do
    check all(type <- Gen.schema_type(1), max_runs: 50) do
      assert {:ok, gen} = Peri.generate(type)

      for sample <- Enum.take(gen, 5) do
        assert {:ok, _} = Peri.validate(type, sample)
      end
    end
  end

  property "mutating a generated valid sample causes validation to fail" do
    check all(schema <- Gen.map_schema(1), max_runs: 50) do
      assert {:ok, gen} = Peri.generate(schema)
      [sample] = Enum.take(gen, 1)

      for {key, {:required, _type}} <- schema do
        assert {:error, _} = Peri.validate(schema, Map.delete(sample, key))
      end

      for {key, type} <- schema do
        case Gen.invalid_value_for(type) do
          {:ok, bad} ->
            assert {:error, _} = Peri.validate(schema, Map.put(sample, key, bad))

          :none ->
            :ok
        end
      end
    end
  end

  property "unique list constraints generate unique lists within bounds that validate" do
    check all(
            min <- StreamData.integer(0..3),
            max <- StreamData.integer(min..(min + 4)),
            max_runs: 50
          ) do
      schema = {:list, :integer, [min: min, max: max, unique: true]}

      assert {:ok, gen} = Peri.generate(schema)

      for sample <- gen |> StreamData.scale(&max(&1, 20)) |> Enum.take(5) do
        assert length(sample) in min..max
        assert length(Enum.uniq(sample)) == length(sample)
        assert {:ok, _} = Peri.validate(schema, sample)
      end
    end
  end
end
